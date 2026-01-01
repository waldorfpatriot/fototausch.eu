defmodule PhotoShareWeb.DownloadController do
  @moduledoc """
  Handles downloading photos from albums as ZIP archives.
  """

  use PhotoShareWeb, :controller

  require Logger

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Photo
  alias PhotoShare.Media.Storage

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

  # Pattern matching on filter params with safe integer parsing
  @spec get_photos_for_download(integer(), map()) :: [Photo.t()]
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

    entries =
      photos
      |> Enum.with_index(1)
      |> Enum.map(&build_zip_entry/1)
      |> Enum.filter(&file_exists?/1)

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

  @spec build_zip_entry({Photo.t(), pos_integer()}) :: {String.t(), String.t()}
  defp build_zip_entry({photo, index}) do
    extension = Photo.extension(photo)
    source_path = Storage.original_path(photo.album_id, photo.uuid, extension)
    zip_filename = generate_zip_filename(photo, index)
    {zip_filename, source_path}
  end

  @spec file_exists?({String.t(), String.t()}) :: boolean()
  defp file_exists?({_name, path}), do: Storage.file_exists?(path)

  @spec build_zip_binary([{String.t(), String.t()}]) :: {:ok, binary()} | {:error, term()}
  defp build_zip_binary(entries) do
    try do
      zip_binary =
        entries
        |> Enum.map(fn {name, path} ->
          Zstream.entry(name, File.stream!(path, [], 2048))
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
