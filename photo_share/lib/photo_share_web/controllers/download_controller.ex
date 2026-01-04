defmodule PhotoShareWeb.DownloadController do
  @moduledoc """
  Handles downloading photos from albums as ZIP archives.
  Supports fetching from Hetzner Storage Box when local files are not available.
  """

  use PhotoShareWeb, :controller

  require Logger

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Photo
  alias PhotoShare.Media.{Storage, RemoteStorage}

  @spec download(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def download(conn, %{"slug" => slug} = params) do
    with {:ok, album} <- fetch_album(slug),
         photos when photos != [] <- get_photos_for_download(album.id, params) do
      stream_zip(conn, album.slug, photos)
    else
      {:error, :not_found} ->
        conn
        |> put_status(:not_found)
        |> text("Album not found")

      [] ->
        conn
        |> put_status(:not_found)
        |> text("No photos to download")
    end
  end

  @spec fetch_album(String.t()) :: {:ok, Albums.Album.t()} | {:error, :not_found}
  defp fetch_album(slug) do
    case Albums.get_album_by_slug(slug) do
      nil -> {:error, :not_found}
      album -> {:ok, album}
    end
  end

  # Get photos for download based on filter or UUIDs
  # Pattern matching on filter params with safe integer parsing
  @spec get_photos_for_download(integer(), map()) :: [Photo.t()]
  defp get_photos_for_download(album_id, %{"uuids" => uuids_str}) when is_binary(uuids_str) do
    uuids = String.split(uuids_str, ",", trim: true)
    if uuids == [], do: [], else: Albums.get_photos_by_uuids(album_id, uuids)
  end

  defp get_photos_for_download(album_id, %{"filter" => "others", "uploader_id" => uploader_id})
       when is_binary(uploader_id) and uploader_id != "" do
    case safe_parse_integer(uploader_id) do
      {:ok, id} -> Albums.list_photos(album_id, exclude_uploader_id: id)
      :error ->
        Logger.warning("Invalid uploader_id for download filter: #{uploader_id}")
        Albums.list_photos(album_id)
    end
  end

  defp get_photos_for_download(album_id, %{"filter" => "mine", "uploader_id" => uploader_id})
       when is_binary(uploader_id) and uploader_id != "" do
    case safe_parse_integer(uploader_id) do
      {:ok, id} -> Albums.list_photos(album_id, only_uploader_id: id)
      :error ->
        Logger.warning("Invalid uploader_id for download filter: #{uploader_id}")
        []
    end
  end

  defp get_photos_for_download(_album_id, %{"filter" => "mine"}) do
    # "mine" without uploader_id means no photos
    Logger.debug("Download filter 'mine' requested without uploader_id")
    []
  end

  defp get_photos_for_download(album_id, _params) do
    Albums.list_photos(album_id)
  end

  # Safe integer parsing that returns tagged tuple instead of crashing
  @spec safe_parse_integer(String.t()) :: {:ok, integer()} | :error
  defp safe_parse_integer(str) when is_binary(str) do
    case Integer.parse(str) do
      {int, ""} -> {:ok, int}
      _ -> :error
    end
  end

  defp safe_parse_integer(_), do: :error

  @spec stream_zip(Plug.Conn.t(), String.t(), [Photo.t()]) :: Plug.Conn.t()
  defp stream_zip(conn, album_slug, photos) do
    filename = "#{album_slug}-photos.zip"

    # Fetch file contents (local or remote) for each photo
    entries =
      photos
      |> Enum.with_index(1)
      |> Enum.map(&prepare_zip_entry/1)
      |> Enum.filter(&match?({:ok, _}, &1))
      |> Enum.map(fn {:ok, entry} -> entry end)

    if entries == [] do
      conn
      |> put_status(:not_found)
      |> text("No photos available for download")
    else
      case build_zip_binary(entries) do
        {:ok, zip_binary} ->
          conn
          |> put_resp_content_type("application/zip")
          |> put_resp_header("content-disposition", ~s(attachment; filename="#{filename}"))
          |> put_resp_header("content-length", Integer.to_string(byte_size(zip_binary)))
          |> send_resp(200, zip_binary)

        {:error, reason} ->
          Logger.error("Failed to build ZIP archive: #{inspect(reason)}")

          conn
          |> put_status(:internal_server_error)
          |> text("Failed to create download archive")
      end
    end
  end

  # Prepare a zip entry by fetching file content (local or remote)
  @spec prepare_zip_entry({Photo.t(), pos_integer()}) :: {:ok, {String.t(), binary()}} | {:error, term()}
  defp prepare_zip_entry({photo, index}) do
    extension = Photo.extension(photo)
    local_path = Storage.original_path(photo.album_id, photo.uuid, extension)
    zip_filename = generate_zip_filename(photo, index)

    case get_file_content(photo, local_path) do
      {:ok, content} ->
        {:ok, {zip_filename, content}}

      {:error, reason} ->
        Logger.warning("Failed to get content for photo #{photo.uuid}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  # Get file content: try local first, then remote if available
  @spec get_file_content(Photo.t(), String.t()) :: {:ok, binary()} | {:error, term()}
  defp get_file_content(photo, local_path) do
    case File.read(local_path) do
      {:ok, content} ->
        {:ok, content}

      {:error, :enoent} ->
        # Local file missing, try to fetch from remote
        fetch_from_remote(photo)

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Fetch from remote storage if photo is synced
  @spec fetch_from_remote(Photo.t()) :: {:ok, binary()} | {:error, term()}
  defp fetch_from_remote(photo) do
    if Storage.remote_enabled?() and photo.synced_at do
      extension = Photo.extension(photo)
      remote_path = RemoteStorage.original_remote_path(photo.album_id, photo.uuid, extension)

      Logger.info("Fetching photo #{photo.uuid} from remote storage")

      case RemoteStorage.read(remote_path) do
        {:ok, content} ->
          # Optionally cache locally for future requests
          cache_locally(photo, content)
          {:ok, content}

        {:error, reason} ->
          Logger.error("Failed to fetch from remote: #{inspect(reason)}")
          {:error, {:remote_fetch_failed, reason}}
      end
    else
      {:error, :not_synced}
    end
  end

  # Cache fetched content locally (best effort, don't fail if caching fails)
  defp cache_locally(photo, content) do
    extension = Photo.extension(photo)
    local_path = Storage.original_path(photo.album_id, photo.uuid, extension)

    with :ok <- File.mkdir_p(Path.dirname(local_path)),
         :ok <- File.write(local_path, content) do
      Logger.debug("Cached photo #{photo.uuid} locally")
    else
      {:error, reason} ->
        Logger.warning("Failed to cache photo locally: #{inspect(reason)}")
    end
  end

  @spec build_zip_binary([{String.t(), binary()}]) :: {:ok, binary()} | {:error, term()}
  defp build_zip_binary(entries) do
    try do
      zip_binary =
        entries
        |> Enum.map(fn {name, content} ->
          Zstream.entry(name, [content])
        end)
        |> Zstream.zip()
        |> Enum.to_list()
        |> IO.iodata_to_binary()

      {:ok, zip_binary}
    rescue
      e ->
        Logger.error("ZIP creation failed: #{Exception.message(e)}")
        {:error, e}
    end
  end

  @spec generate_zip_filename(Photo.t(), pos_integer()) :: String.t()
  defp generate_zip_filename(photo, index) do
    base_name =
      photo.original_filename
      |> String.replace(~r/[^\w\s\-\.]/, "_")
      |> String.slice(0, 100)

    prefix = if photo.uploader, do: "#{photo.uploader.name}_", else: ""
    extension = Photo.extension(photo)
    name_without_ext = Path.rootname(base_name)

    "#{prefix}#{String.pad_leading(Integer.to_string(index), 3, "0")}_#{name_without_ext}.#{extension}"
  end
end
