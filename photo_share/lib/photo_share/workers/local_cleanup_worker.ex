defmodule PhotoShare.Workers.LocalCleanupWorker do
  @moduledoc """
  Cron worker that cleans up local files when storage exceeds a size limit.

  This worker:
  - Monitors the size of the uploads directory
  - When size exceeds threshold (default 5GB), deletes oldest synced originals
  - Keeps thumbnails locally (small, frequently accessed)
  - Files are fetched on-demand from Hetzner when needed

  Runs every hour to manage local disk space.
  Configured via Oban's cron plugin in config.exs.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 1

  require Logger

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Photo
  alias PhotoShare.Media.Storage

  # Default: start cleanup when uploads exceed 5GB, delete until under 3GB
  @default_max_size_gb 5
  @default_target_size_gb 3

  @impl Oban.Worker
  def perform(_job) do
    if Storage.remote_enabled?() and cleanup_enabled?() do
      check_and_cleanup()
    else
      Logger.debug("LocalCleanupWorker: Cleanup not enabled or remote storage disabled")
      :ok
    end
  end

  @doc """
  Returns whether cleanup is enabled.
  """
  @spec cleanup_enabled?() :: boolean()
  def cleanup_enabled? do
    get_cleanup_config(:enabled, true)
  end

  @doc """
  Checks storage size and runs cleanup if needed.
  Returns {:ok, stats} with cleanup statistics.
  """
  @spec check_and_cleanup() :: {:ok, map()} | {:error, term()}
  def check_and_cleanup do
    upload_dir = Storage.upload_dir()
    max_size_bytes = get_cleanup_config(:max_size_gb, @default_max_size_gb) * 1024 * 1024 * 1024

    current_size = get_directory_size(upload_dir)

    if current_size >= max_size_bytes do
      Logger.info("LocalCleanupWorker: Storage at #{format_bytes(current_size)}, exceeds #{format_bytes(max_size_bytes)}, starting cleanup...")
      run_cleanup(current_size)
    else
      Logger.debug("LocalCleanupWorker: Storage at #{format_bytes(current_size)}, below threshold #{format_bytes(max_size_bytes)}")
      {:ok, %{current_size_bytes: current_size, cleaned: false, originals_deleted: 0}}
    end
  end

  @doc """
  Runs cleanup to bring storage below target size.
  Deletes oldest synced originals first.
  """
  @spec run_cleanup(non_neg_integer()) :: {:ok, map()}
  def run_cleanup(current_size) do
    target_size_bytes = get_cleanup_config(:target_size_gb, @default_target_size_gb) * 1024 * 1024 * 1024

    # Get all synced photos, ordered by sync date (oldest first)
    synced_photos = Albums.list_synced_photos_oldest_first()

    {deleted_count, freed_bytes} = delete_until_target(synced_photos, current_size, target_size_bytes, 0, 0)

    # Also cleanup the cache directory
    {:ok, cache_deleted} = Storage.cleanup_cache(1)

    final_size = current_size - freed_bytes

    stats = %{
      current_size_bytes: final_size,
      cleaned: deleted_count > 0,
      originals_deleted: deleted_count,
      bytes_freed: freed_bytes,
      cache_deleted: cache_deleted
    }

    Logger.info("LocalCleanupWorker: Cleanup complete - freed #{format_bytes(freed_bytes)}, deleted #{deleted_count} originals, now at #{format_bytes(final_size)}")
    {:ok, stats}
  end

  @doc """
  Forces cleanup regardless of storage size.
  Useful for admin panel "free up space" button.
  """
  @spec force_cleanup(non_neg_integer()) :: {:ok, map()}
  def force_cleanup(count \\ 100) do
    synced_photos =
      Albums.list_synced_photos_oldest_first()
      |> Enum.take(count)

    {deleted_count, freed_bytes} = delete_originals(synced_photos)

    {:ok, %{
      originals_deleted: deleted_count,
      bytes_freed: freed_bytes
    }}
  end

  @doc """
  Gets the current size of the uploads directory.
  """
  @spec get_current_storage_size() :: non_neg_integer()
  def get_current_storage_size do
    get_directory_size(Storage.upload_dir())
  end

  # Delete originals until we reach target size
  defp delete_until_target([], _current, _target, deleted, freed) do
    {deleted, freed}
  end

  defp delete_until_target(_photos, current, target, deleted, freed) when current <= target do
    {deleted, freed}
  end

  defp delete_until_target([photo | rest], current, target, deleted, freed) do
    extension = Photo.extension(photo)
    path = Storage.original_path(photo.album_id, photo.uuid, extension)

    case delete_original(path) do
      {:ok, size} ->
        delete_until_target(rest, current - size, target, deleted + 1, freed + size)

      :skip ->
        delete_until_target(rest, current, target, deleted, freed)
    end
  end

  # Delete a list of originals, return count and bytes freed
  defp delete_originals(photos) do
    Enum.reduce(photos, {0, 0}, fn photo, {count, bytes} ->
      extension = Photo.extension(photo)
      path = Storage.original_path(photo.album_id, photo.uuid, extension)

      case delete_original(path) do
        {:ok, size} -> {count + 1, bytes + size}
        :skip -> {count, bytes}
      end
    end)
  end

  # Delete a single original file
  defp delete_original(path) do
    if Storage.file_exists?(path) do
      case File.stat(path) do
        {:ok, %{size: size}} ->
          case File.rm(path) do
            :ok ->
              Logger.debug("LocalCleanupWorker: Deleted #{path} (#{format_bytes(size)})")
              {:ok, size}

            {:error, reason} ->
              Logger.warning("LocalCleanupWorker: Failed to delete #{path}: #{inspect(reason)}")
              :skip
          end

        _ ->
          :skip
      end
    else
      :skip
    end
  end

  # Calculate total size of a directory recursively
  defp get_directory_size(path) do
    case File.ls(path) do
      {:ok, entries} ->
        Enum.reduce(entries, 0, fn entry, acc ->
          full_path = Path.join(path, entry)

          case File.stat(full_path) do
            {:ok, %{type: :directory}} ->
              acc + get_directory_size(full_path)

            {:ok, %{type: :regular, size: size}} ->
              acc + size

            _ ->
              acc
          end
        end)

      {:error, _} ->
        0
    end
  end

  defp format_bytes(bytes) when bytes < 1024, do: "#{bytes} B"
  defp format_bytes(bytes) when bytes < 1024 * 1024, do: "#{Float.round(bytes / 1024, 1)} KB"
  defp format_bytes(bytes) when bytes < 1024 * 1024 * 1024, do: "#{Float.round(bytes / 1024 / 1024, 1)} MB"
  defp format_bytes(bytes), do: "#{Float.round(bytes / 1024 / 1024 / 1024, 2)} GB"

  defp get_cleanup_config(key, default) do
    Application.get_env(:photo_share, :storage, [])
    |> Keyword.get(:cleanup, [])
    |> Keyword.get(key, default)
  end
end
