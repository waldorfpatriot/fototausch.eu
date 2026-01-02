defmodule PhotoShare.Media.Storage do
  @moduledoc """
  Handles file storage for photos - saving, retrieving, and deleting files.

  Supports three storage modes:
  - `:local` - Files stored only on local disk (default)
  - `:remote` - Files stored only on Hetzner Storage Box
  - `:hybrid` - Files stored locally with async sync to Storage Box

  In hybrid mode:
  1. Files are saved locally first (fast, synchronous)
  2. A background job syncs files to the Storage Box (async)
  3. Local files serve as a cache

  In remote mode:
  1. Files are saved to Storage Box immediately
  2. A local cache is maintained for fast reads
  """

  require Logger

  alias PhotoShare.Media.RemoteStorage

  @type path :: String.t()
  @type uuid :: String.t()
  @type extension :: String.t()
  @type album_id :: integer()

  # Cache directory for remote/hybrid mode
  @cache_subdir ".cache"

  @doc """
  Returns the base upload directory path.
  Uses the project root in development, app_dir in production.
  """
  @spec upload_dir() :: path()
  def upload_dir do
    case Application.get_env(:photo_share, :upload_path) do
      nil ->
        # Default: use priv/static/uploads relative to the project
        priv_dir = :code.priv_dir(:photo_share) |> to_string()
        Path.join(priv_dir, "static/uploads")

      path ->
        path
    end
  end

  @doc """
  Returns the path for an album's files.
  """
  @spec album_dir(album_id()) :: path()
  def album_dir(album_id) do
    Path.join(upload_dir(), "albums/#{album_id}")
  end

  @doc """
  Returns the path for original photos.
  """
  @spec originals_dir(album_id()) :: path()
  def originals_dir(album_id) do
    Path.join(album_dir(album_id), "originals")
  end

  @doc """
  Returns the path for thumbnails.
  """
  @spec thumbnails_dir(album_id()) :: path()
  def thumbnails_dir(album_id) do
    Path.join(album_dir(album_id), "thumbnails")
  end

  @doc """
  Returns the path for preview images.
  """
  @spec previews_dir(album_id()) :: path()
  def previews_dir(album_id) do
    Path.join(album_dir(album_id), "previews")
  end

  @doc """
  Saves an uploaded file to storage.
  Returns {:ok, %{path: path, size: size}} or {:error, reason}
  """
  @spec save_original(album_id(), uuid(), extension(), path()) ::
          {:ok, %{path: path(), size: non_neg_integer()}} | {:error, term()}
  def save_original(album_id, uuid, extension, source_path) do
    dest_dir = originals_dir(album_id)
    filename = "#{uuid}.#{extension}"
    dest_path = Path.join(dest_dir, filename)

    with :ok <- File.mkdir_p(dest_dir),
         :ok <- File.cp(source_path, dest_path),
         {:ok, %{size: size}} <- File.stat(dest_path) do
      {:ok, %{path: dest_path, size: size}}
    else
      {:error, reason} = error ->
        Logger.error("Failed to save original photo: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Saves a thumbnail.
  """
  @spec save_thumbnail(album_id(), uuid(), binary()) :: {:ok, path()} | {:error, term()}
  def save_thumbnail(album_id, uuid, binary) do
    dest_dir = thumbnails_dir(album_id)
    filename = "#{uuid}_thumb.webp"
    dest_path = Path.join(dest_dir, filename)

    with :ok <- File.mkdir_p(dest_dir),
         :ok <- File.write(dest_path, binary) do
      {:ok, dest_path}
    else
      {:error, reason} = error ->
        Logger.error("Failed to save thumbnail: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Saves a preview image.
  """
  @spec save_preview(album_id(), uuid(), binary()) :: {:ok, path()} | {:error, term()}
  def save_preview(album_id, uuid, binary) do
    dest_dir = previews_dir(album_id)
    filename = "#{uuid}_preview.webp"
    dest_path = Path.join(dest_dir, filename)

    with :ok <- File.mkdir_p(dest_dir),
         :ok <- File.write(dest_path, binary) do
      {:ok, dest_path}
    else
      {:error, reason} = error ->
        Logger.error("Failed to save preview: #{inspect(reason)}")
        error
    end
  end

  @doc """
  Gets the path to an original file.
  """
  @spec original_path(album_id(), uuid(), extension()) :: path()
  def original_path(album_id, uuid, extension) do
    Path.join(originals_dir(album_id), "#{uuid}.#{extension}")
  end

  @doc """
  Gets the path to a thumbnail.
  """
  @spec thumbnail_path(album_id(), uuid()) :: path()
  def thumbnail_path(album_id, uuid) do
    Path.join(thumbnails_dir(album_id), "#{uuid}_thumb.webp")
  end

  @doc """
  Gets the path to a preview image.
  """
  @spec preview_path(album_id(), uuid()) :: path()
  def preview_path(album_id, uuid) do
    Path.join(previews_dir(album_id), "#{uuid}_preview.webp")
  end

  @doc """
  Checks if a file exists.
  """
  @spec file_exists?(path()) :: boolean()
  def file_exists?(path) do
    File.exists?(path)
  end

  @doc """
  Reads a file.
  """
  @spec read_file(path()) :: {:ok, binary()} | {:error, File.posix()}
  def read_file(path) do
    File.read(path)
  end

  @doc """
  Deletes a photo's files (original, thumbnail, and preview).
  Returns :ok on success, {:error, reason} if any deletion fails (except for missing files).
  """
  @spec delete_photo_files(album_id(), uuid(), extension()) :: :ok | {:error, term()}
  def delete_photo_files(album_id, uuid, extension) do
    original = original_path(album_id, uuid, extension)
    thumbnail = thumbnail_path(album_id, uuid)
    preview = preview_path(album_id, uuid)

    with :ok <- delete_file(original),
         :ok <- delete_file(thumbnail),
         :ok <- delete_file(preview) do
      :ok
    end
  end

  @doc """
  Deletes all files for an album (local and remote).
  """
  @spec delete_album_files(album_id()) :: :ok | {:error, term()}
  def delete_album_files(album_id) do
    # Delete local files
    local_result = delete_local_album_files(album_id)

    # Delete remote files if enabled
    remote_result = if remote_enabled?() do
      RemoteStorage.delete_dir(RemoteStorage.album_path(album_id))
    else
      :ok
    end

    case {local_result, remote_result} do
      {:ok, :ok} -> :ok
      {{:error, reason}, _} -> {:error, reason}
      {_, {:error, reason}} -> {:error, reason}
    end
  end

  @doc """
  Deletes local album files only.
  """
  @spec delete_local_album_files(album_id()) :: :ok | {:error, term()}
  def delete_local_album_files(album_id) do
    path = album_dir(album_id)

    case File.rm_rf(path) do
      {:ok, _files} ->
        Logger.info("Deleted album files at #{path}")
        :ok

      {:error, reason, file} ->
        Logger.error("Failed to delete album files: #{inspect(reason)} at #{file}")
        {:error, reason}
    end
  end

  # ============================================================================
  # Storage Mode & Configuration
  # ============================================================================

  @doc """
  Returns the current storage mode.
  """
  @spec storage_mode() :: :local | :remote | :hybrid
  def storage_mode do
    Application.get_env(:photo_share, :storage, [])
    |> Keyword.get(:mode, :local)
  end

  @doc """
  Returns true if remote storage is enabled (hybrid or remote mode).
  """
  @spec remote_enabled?() :: boolean()
  def remote_enabled? do
    storage_mode() in [:hybrid, :remote]
  end

  @doc """
  Returns true if local storage is enabled (local or hybrid mode).
  """
  @spec local_enabled?() :: boolean()
  def local_enabled? do
    storage_mode() in [:local, :hybrid]
  end

  @doc """
  Returns the cache directory path.
  """
  @spec cache_dir() :: path()
  def cache_dir do
    Path.join(upload_dir(), @cache_subdir)
  end

  @doc """
  Returns the cache path for an album.
  """
  @spec cache_album_dir(album_id()) :: path()
  def cache_album_dir(album_id) do
    Path.join(cache_dir(), "albums/#{album_id}")
  end

  # ============================================================================
  # Hybrid Mode: Read with Fallback
  # ============================================================================

  @doc """
  Reads a file, checking local cache first, then remote storage.
  Returns {:ok, binary} or {:error, reason}.
  """
  @spec read_file_with_fallback(path(), path() | nil) :: {:ok, binary()} | {:error, term()}
  def read_file_with_fallback(local_path, remote_path \\ nil) do
    # Try local first
    case File.read(local_path) do
      {:ok, content} ->
        {:ok, content}

      {:error, :enoent} when not is_nil(remote_path) ->
        # Only fetch from remote if remote storage is enabled
        if remote_enabled?() do
          fetch_and_cache(remote_path, local_path)
        else
          {:error, :enoent}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Gets a file, fetching from remote if not cached locally.
  Caches the file locally after fetching.
  """
  @spec fetch_and_cache(path(), path()) :: {:ok, binary()} | {:error, term()}
  def fetch_and_cache(remote_path, local_path) do
    case RemoteStorage.read(remote_path) do
      {:ok, content} ->
        # Cache locally (don't fail if caching fails)
        case File.mkdir_p(Path.dirname(local_path)) do
          :ok ->
            File.write(local_path, content)
          _ ->
            :ok
        end
        {:ok, content}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # ============================================================================
  # Cache Management
  # ============================================================================

  @doc """
  Clears old cached files based on TTL.
  Files older than the TTL (in hours) are deleted.
  """
  @spec cleanup_cache(non_neg_integer()) :: {:ok, non_neg_integer()}
  def cleanup_cache(ttl_hours \\ 1) do
    cache_path = cache_dir()

    if File.exists?(cache_path) do
      now = DateTime.utc_now()
      cutoff = DateTime.add(now, -ttl_hours * 3600, :second)

      deleted_count = cleanup_directory(cache_path, cutoff)
      Logger.info("Cache cleanup: deleted #{deleted_count} old files")
      {:ok, deleted_count}
    else
      {:ok, 0}
    end
  end

  # ============================================================================
  # Private Helpers
  # ============================================================================

  @spec delete_file(path()) :: :ok | {:error, term()}
  defp delete_file(path) do
    case File.rm(path) do
      :ok ->
        :ok

      {:error, :enoent} ->
        # File already gone, that's fine
        :ok

      {:error, reason} = error ->
        Logger.warning("Failed to delete file #{path}: #{inspect(reason)}")
        error
    end
  end

  defp cleanup_directory(path, cutoff) do
    case File.ls(path) do
      {:ok, entries} ->
        Enum.reduce(entries, 0, fn entry, count ->
          full_path = Path.join(path, entry)

          case File.stat(full_path) do
            {:ok, %{type: :directory}} ->
              count + cleanup_directory(full_path, cutoff)

            {:ok, %{type: :regular, mtime: mtime}} ->
              mtime_datetime = mtime |> NaiveDateTime.from_erl!() |> DateTime.from_naive!("Etc/UTC")
              if DateTime.compare(mtime_datetime, cutoff) == :lt do
                File.rm(full_path)
                count + 1
              else
                count
              end

            _ ->
              count
          end
        end)

      {:error, _} ->
        0
    end
  end
end
