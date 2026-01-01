defmodule PhotoShare.Media.Storage do
  @moduledoc """
  Handles file storage for photos - saving, retrieving, and deleting files.
  """

  require Logger

  @type path :: String.t()
  @type uuid :: String.t()
  @type extension :: String.t()
  @type album_id :: integer()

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
  Deletes a photo's files (original and thumbnail).
  Returns :ok on success, {:error, reason} if any deletion fails (except for missing files).
  """
  @spec delete_photo_files(album_id(), uuid(), extension()) :: :ok | {:error, term()}
  def delete_photo_files(album_id, uuid, extension) do
    original = original_path(album_id, uuid, extension)
    thumbnail = thumbnail_path(album_id, uuid)

    with :ok <- delete_file(original),
         :ok <- delete_file(thumbnail) do
      :ok
    end
  end

  @doc """
  Deletes all files for an album.
  """
  @spec delete_album_files(album_id()) :: :ok | {:error, term()}
  def delete_album_files(album_id) do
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

  # Private helpers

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
end
