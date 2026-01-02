defmodule PhotoShare.Workers.PreviewGenerationWorker do
  @moduledoc """
  Background worker to generate preview images for photos.
  Uses Oban for reliable job processing with retries.

  This worker handles:
  - Generating web-optimized preview images (1920px max dimension)
  - Running during server idle time (lower priority than storage sync)

  Jobs are enqueued after successful photo uploads. If a preview is
  requested before the background job runs, lazy generation handles it.
  """

  use Oban.Worker,
    queue: :preview_generation,
    max_attempts: 3,
    priority: 2  # Lower priority than storage_sync (priority 1)

  require Logger

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Photo
  alias PhotoShare.Media.{Storage, Thumbnail}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"photo_id" => photo_id}}) do
    case Albums.get_photo(photo_id) do
      nil ->
        Logger.warning("PreviewGenerationWorker: Photo #{photo_id} not found, skipping")
        :ok

      photo ->
        generate_preview(photo)
    end
  end

  @doc """
  Enqueue a preview generation job for a photo.
  """
  @spec enqueue(Photo.t() | integer()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(%Photo{id: photo_id}), do: enqueue(photo_id)

  def enqueue(photo_id) when is_integer(photo_id) do
    %{photo_id: photo_id}
    |> new()
    |> Oban.insert()
  end

  @doc """
  Enqueue preview generation jobs for all photos without previews.
  Useful for backfilling existing photos.
  """
  @spec enqueue_missing() :: {:ok, non_neg_integer()}
  def enqueue_missing do
    photos = Albums.list_photos_without_previews()

    jobs =
      photos
      |> Enum.map(fn photo -> new(%{photo_id: photo.id}) end)

    case Oban.insert_all(jobs) do
      inserted when is_list(inserted) ->
        Logger.info("PreviewGenerationWorker: Enqueued #{length(inserted)} photos for preview generation")
        {:ok, length(inserted)}

      {:error, reason} ->
        Logger.error("PreviewGenerationWorker: Failed to enqueue jobs: #{inspect(reason)}")
        {:error, reason}
    end
  end

  # Private functions

  defp generate_preview(%Photo{} = photo) do
    preview_path = Storage.preview_path(photo.album_id, photo.uuid)

    # Skip if preview already exists (e.g., from lazy generation)
    if Storage.file_exists?(preview_path) do
      Logger.debug("PreviewGenerationWorker: Preview already exists for #{photo.uuid}")
      :ok
    else
      do_generate_preview(photo)
    end
  end

  defp do_generate_preview(%Photo{} = photo) do
    extension = Photo.extension(photo)
    original_path = Storage.original_path(photo.album_id, photo.uuid, extension)

    if Storage.file_exists?(original_path) do
      case Thumbnail.generate_preview(original_path) do
        {:ok, preview_binary} ->
          case Storage.save_preview(photo.album_id, photo.uuid, preview_binary) do
            {:ok, _path} ->
              Logger.info("PreviewGenerationWorker: Generated preview for #{photo.uuid}")
              :ok

            {:error, reason} ->
              Logger.error("PreviewGenerationWorker: Failed to save preview for #{photo.uuid}: #{inspect(reason)}")
              {:error, reason}
          end

        {:error, reason} ->
          Logger.error("PreviewGenerationWorker: Failed to generate preview for #{photo.uuid}: #{inspect(reason)}")
          {:error, reason}
      end
    else
      Logger.warning("PreviewGenerationWorker: Original file not found for #{photo.uuid}")
      {:error, :file_not_found}
    end
  end
end

