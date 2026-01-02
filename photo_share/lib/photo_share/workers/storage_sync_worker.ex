defmodule PhotoShare.Workers.StorageSyncWorker do
  @moduledoc """
  Background worker to sync photos to the Hetzner Storage Box.
  Uses Oban for reliable job processing with retries.

  This worker handles:
  - Uploading original photos to remote storage
  - Uploading thumbnails to remote storage
  - Marking photos as synced in the database

  Jobs are enqueued after successful local uploads when running in hybrid mode.
  """

  use Oban.Worker,
    queue: :storage_sync,
    max_attempts: 5,
    priority: 1

  require Logger

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Photo
  alias PhotoShare.Media.{Storage, RemoteStorage}
  alias PhotoShare.Workers.PushNotificationWorker

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"photo_id" => photo_id}}) do
    case Albums.get_photo(photo_id) do
      nil ->
        Logger.warning("StorageSyncWorker: Photo #{photo_id} not found, skipping")
        :ok

      photo ->
        sync_photo(photo)
    end
  end

  @doc """
  Enqueue a sync job for a photo.
  Only enqueues if storage mode is :hybrid or :remote.
  """
  @spec enqueue(Photo.t() | integer()) :: {:ok, Oban.Job.t()} | {:error, term()} | :skip
  def enqueue(%Photo{id: photo_id}), do: enqueue(photo_id)

  def enqueue(photo_id) when is_integer(photo_id) do
    if Storage.remote_enabled?() do
      %{photo_id: photo_id}
      |> new()
      |> Oban.insert()
    else
      :skip
    end
  end

  @doc """
  Enqueue sync jobs for all unsynced photos.
  Useful for backfilling existing photos to remote storage.
  """
  @spec enqueue_unsynced() :: {:ok, non_neg_integer()}
  def enqueue_unsynced do
    photos = Albums.list_unsynced_photos()

    jobs =
      photos
      |> Enum.map(fn photo -> new(%{photo_id: photo.id}) end)

    case Oban.insert_all(jobs) do
      inserted when is_list(inserted) ->
        Logger.info("StorageSyncWorker: Enqueued #{length(inserted)} photos for sync")
        {:ok, length(inserted)}

      {:error, reason} ->
        Logger.error("StorageSyncWorker: Failed to enqueue jobs: #{inspect(reason)}")
        {:error, reason}
    end
  end

  # Private functions

  defp sync_photo(%Photo{} = photo) do
    Logger.info("StorageSyncWorker: Syncing photo #{photo.id} (#{photo.uuid})")

    with :ok <- upload_original(photo),
         :ok <- upload_thumbnail(photo),
         {:ok, _photo} <- mark_synced(photo) do
      Logger.info("StorageSyncWorker: Successfully synced photo #{photo.id}")

      # Trigger push notification for the album (debounced by PushNotificationWorker)
      PushNotificationWorker.enqueue(photo.album_id, 1)

      :ok
    else
      {:error, reason} ->
        Logger.error("StorageSyncWorker: Failed to sync photo #{photo.id}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp upload_original(%Photo{} = photo) do
    album_id = photo.album_id
    extension = Photo.extension(photo)
    local_path = Storage.original_path(album_id, photo.uuid, extension)
    remote_path = RemoteStorage.original_remote_path(album_id, photo.uuid, extension)

    case File.exists?(local_path) do
      true ->
        RemoteStorage.upload(local_path, remote_path)

      false ->
        Logger.warning("StorageSyncWorker: Original file not found: #{local_path}")
        {:error, :file_not_found}
    end
  end

  defp upload_thumbnail(%Photo{} = photo) do
    album_id = photo.album_id
    local_path = Storage.thumbnail_path(album_id, photo.uuid)
    remote_path = RemoteStorage.thumbnail_remote_path(album_id, photo.uuid)

    case File.exists?(local_path) do
      true ->
        RemoteStorage.upload(local_path, remote_path)

      false ->
        # Thumbnails might not exist for all photos (e.g., failed generation)
        Logger.warning("StorageSyncWorker: Thumbnail file not found: #{local_path}")
        :ok
    end
  end

  defp mark_synced(%Photo{} = photo) do
    extension = Photo.extension(photo)
    remote_path = RemoteStorage.original_remote_path(photo.album_id, photo.uuid, extension)

    Albums.mark_photo_synced(photo, remote_path)
  end
end

