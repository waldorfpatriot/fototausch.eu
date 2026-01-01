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
         path <- Storage.original_path(photo.album_id, photo.uuid, extension),
         :ok <- verify_file_exists(path) do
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
         {:ok, path, content_type} <- resolve_thumbnail_path(photo) do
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

  @spec verify_file_exists(String.t()) :: :ok | {:error, :file_missing}
  defp verify_file_exists(path) do
    if Storage.file_exists?(path), do: :ok, else: {:error, :file_missing}
  end

  @spec resolve_thumbnail_path(Photo.t()) :: {:ok, String.t(), String.t()} | {:error, :file_missing}
  defp resolve_thumbnail_path(photo) do
    thumb_path = Storage.thumbnail_path(photo.album_id, photo.uuid)

    cond do
      Storage.file_exists?(thumb_path) ->
        {:ok, thumb_path, "image/webp"}

      original_exists?(photo) ->
        extension = Photo.extension(photo)
        original_path = Storage.original_path(photo.album_id, photo.uuid, extension)
        {:ok, original_path, photo.content_type}

      true ->
        {:error, :file_missing}
    end
  end

  @spec original_exists?(Photo.t()) :: boolean()
  defp original_exists?(photo) do
    extension = Photo.extension(photo)
    path = Storage.original_path(photo.album_id, photo.uuid, extension)
    Storage.file_exists?(path)
  end

  @spec sanitize_filename(String.t()) :: String.t()
  defp sanitize_filename(filename) do
    filename
    |> String.replace(~r/[^\w\s\-\.\(\)]/, "_")
    |> String.replace(~r/\s+/, "_")
    |> String.slice(0, 200)
  end
end
