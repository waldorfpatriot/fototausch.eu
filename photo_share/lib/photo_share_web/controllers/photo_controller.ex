defmodule PhotoShareWeb.PhotoController do
  @moduledoc """
  Serves individual photos and thumbnails.
  """

  use PhotoShareWeb, :controller

  require Logger

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Photo
  alias PhotoShare.Media.Storage

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, params) do
    with {:ok, photo} <- fetch_photo(params),
         extension <- Photo.extension(photo),
         local_path <- Storage.original_path(photo.album_id, photo.uuid, extension),
         {:ok, path} <- ensure_file_available(photo, local_path, :original) do
      disposition = if params["download"] == "true", do: "attachment", else: "inline"
      safe_filename = sanitize_filename(photo.original_filename)

      conn
      |> put_resp_content_type(photo.content_type)
      |> put_resp_header("content-disposition", ~s(#{disposition}; filename="#{safe_filename}"))
      |> send_file(200, path)
    else
      {:error, :not_found} ->
        conn
        |> put_status(:not_found)
        |> text("Photo not found")

      {:error, :file_missing} ->
        Logger.warning("Photo file missing for UUID: #{params["uuid"]}")

        conn
        |> put_status(:not_found)
        |> text("Photo file not found")
    end
  end

  @spec thumbnail(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def thumbnail(conn, params) do
    with {:ok, photo} <- fetch_photo(params),
         {:ok, path, content_type} <- resolve_thumbnail_with_fallback(photo) do
      conn
      |> put_resp_content_type(content_type)
      |> send_file(200, path)
    else
      {:error, :not_found} ->
        conn
        |> put_status(:not_found)
        |> text("Photo not found")

      {:error, :file_missing} ->
        Logger.warning("Thumbnail and original missing for UUID: #{params["uuid"]}")

        conn
        |> put_status(:not_found)
        |> text("Photo file not found")
    end
  end

  # Private helpers

  @spec fetch_photo(map()) :: {:ok, Photo.t()} | {:error, :not_found}
  defp fetch_photo(%{"uuid" => uuid}) do
    case Albums.get_photo_by_uuid(uuid) do
      nil -> {:error, :not_found}
      photo -> {:ok, photo}
    end
  end

  @spec ensure_file_available(Photo.t(), String.t(), :original | :thumbnail) ::
          {:ok, String.t()} | {:error, :file_missing}
  defp ensure_file_available(photo, local_path, type) do
    if Storage.file_exists?(local_path) do
      {:ok, local_path}
    else
      # Try to fetch from remote storage
      fetch_from_remote(photo, local_path, type)
    end
  end

  @spec fetch_from_remote(Photo.t(), String.t(), :original | :thumbnail) ::
          {:ok, String.t()} | {:error, :file_missing}
  defp fetch_from_remote(photo, local_path, type) do
    if Storage.remote_enabled?() do
      remote_path = build_remote_path(photo, type)

      case Storage.fetch_and_cache(remote_path, local_path) do
        {:ok, _content} ->
          Logger.debug("Fetched #{type} from remote storage: #{photo.uuid}")
          {:ok, local_path}

        {:error, reason} ->
          Logger.warning("Failed to fetch #{type} from remote: #{inspect(reason)}")
          {:error, :file_missing}
      end
    else
      {:error, :file_missing}
    end
  end

  @spec build_remote_path(Photo.t(), :original | :thumbnail) :: String.t()
  defp build_remote_path(photo, :original) do
    extension = Photo.extension(photo)
    "albums/#{photo.album_id}/originals/#{photo.uuid}.#{extension}"
  end

  defp build_remote_path(photo, :thumbnail) do
    "albums/#{photo.album_id}/thumbnails/#{photo.uuid}_thumb.webp"
  end

  @spec resolve_thumbnail_with_fallback(Photo.t()) ::
          {:ok, String.t(), String.t()} | {:error, :file_missing}
  defp resolve_thumbnail_with_fallback(photo) do
    thumb_path = Storage.thumbnail_path(photo.album_id, photo.uuid)

    # Try thumbnail first
    case ensure_file_available(photo, thumb_path, :thumbnail) do
      {:ok, path} ->
        {:ok, path, "image/webp"}

      {:error, :file_missing} ->
        # Fall back to original
        extension = Photo.extension(photo)
        original_path = Storage.original_path(photo.album_id, photo.uuid, extension)

        case ensure_file_available(photo, original_path, :original) do
          {:ok, path} -> {:ok, path, photo.content_type}
          {:error, :file_missing} -> {:error, :file_missing}
        end
    end
  end

  @spec sanitize_filename(String.t()) :: String.t()
  defp sanitize_filename(filename) do
    filename
    |> String.replace(~r/[^\w\s\-\.\(\)]/, "_")
    |> String.replace(~r/\s+/, "_")
    |> String.slice(0, 200)
  end
end
