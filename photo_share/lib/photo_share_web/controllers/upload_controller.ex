defmodule PhotoShareWeb.UploadController do
  @moduledoc """
  Controller for handling external file uploads.
  This allows JavaScript to upload files one at a time (sequential upload).
  """

  use PhotoShareWeb, :controller

  require Logger

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Album
  alias PhotoShare.Media.{Storage, Thumbnail, ContentType}
  alias PhotoShare.Workers.PreviewGenerationWorker

  @max_file_size 200 * 1024 * 1024  # 200MB

  @doc """
  Handles file upload from the sequential uploader.
  Accepts multipart form data with a single file.
  """
  def create(conn, %{"slug" => slug} = params) do
    with {:ok, album} <- get_album(slug),
         :ok <- check_album_auth(conn, album),
         {:ok, file} <- get_uploaded_file(params),
         :ok <- validate_content_type(file),
         :ok <- validate_file_size(file),
         :ok <- validate_uuid(params["key"]),
         {:ok, result} <- process_upload(album, file, params) do
      json(conn, %{
        status: "ok",
        uuid: result.uuid,
        filename: result.filename
      })
    else
      {:error, :not_found} ->
        conn
        |> put_status(:not_found)
        |> json(%{status: "error", message: "Album not found"})

      {:error, :no_file} ->
        conn
        |> put_status(:bad_request)
        |> json(%{status: "error", message: "No file provided"})

      {:error, :file_too_large} ->
        conn
        |> put_status(:request_entity_too_large)
        |> json(%{status: "error", message: "File too large (max 200MB)"})

      {:error, :unauthorized} ->
        conn
        |> put_status(:forbidden)
        |> json(%{status: "error", message: "Album authentication required"})

      {:error, :invalid_content_type} ->
        conn
        |> put_status(:unsupported_media_type)
        |> json(%{status: "error", message: "Invalid file type. Allowed: JPEG, PNG, GIF, WebP, HEIC"})

      {:error, :invalid_uuid} ->
        conn
        |> put_status(:bad_request)
        |> json(%{status: "error", message: "Invalid upload key format"})

      {:error, reason} ->
        Logger.error("Upload failed: #{inspect(reason)}")
        conn
        |> put_status(:internal_server_error)
        |> json(%{status: "error", message: "Upload failed"})
    end
  end

  defp get_album(slug) do
    case Albums.get_album_by_slug(slug) do
      nil -> {:error, :not_found}
      album -> {:ok, album}
    end
  end

  defp get_uploaded_file(%{"file" => %Plug.Upload{} = upload}), do: {:ok, upload}
  defp get_uploaded_file(_), do: {:error, :no_file}

  # Check if user is authenticated for password-protected albums
  defp check_album_auth(conn, album) do
    if Album.password_protected?(album) do
      authenticated_albums = Plug.Conn.get_session(conn, "authenticated_albums") || []

      if album.slug in authenticated_albums do
        :ok
      else
        {:error, :unauthorized}
      end
    else
      :ok
    end
  end

  # Validate content type is an allowed image type
  defp validate_content_type(%Plug.Upload{content_type: content_type}) do
    if ContentType.allowed?(content_type) do
      :ok
    else
      {:error, :invalid_content_type}
    end
  end

  # Validate UUID format if provided
  defp validate_uuid(nil), do: :ok
  defp validate_uuid(key) do
    case Ecto.UUID.cast(key) do
      {:ok, _} -> :ok
      :error -> {:error, :invalid_uuid}
    end
  end

  defp validate_file_size(%Plug.Upload{path: path}) do
    case File.stat(path) do
      {:ok, %{size: size}} when size <= @max_file_size -> :ok
      {:ok, _} -> {:error, :file_too_large}
      {:error, reason} -> {:error, reason}
    end
  end

  defp process_upload(album, %Plug.Upload{} = upload, params) do
    uuid = params["key"] || Ecto.UUID.generate()
    uploader_name = params["uploader_name"] || ""

    # Determine content type and extension
    content_type = upload.content_type || "application/octet-stream"
    extension = ContentType.extension(content_type)

    # Get or create uploader
    {:ok, uploader} = Albums.get_or_create_uploader(album.id, uploader_name)

    # Save the original file
    with {:ok, %{size: file_size}} <- Storage.save_original(album.id, uuid, extension, upload.path),
         :ok <- generate_thumbnail(album.id, uuid, upload.path),
         {:ok, dimensions} <- Thumbnail.get_dimensions(upload.path),
         {:ok, exif} <- Thumbnail.get_exif_data(upload.path) do

      photo_attrs = %{
        uuid: uuid,
        original_filename: upload.filename,
        content_type: content_type,
        file_size: file_size,
        width: dimensions.width,
        height: dimensions.height,
        taken_at: exif[:taken_at],
        album_id: album.id,
        uploader_id: uploader && uploader.id
      }

      case Albums.create_photo(photo_attrs) do
        {:ok, photo} ->
          # Enqueue background preview generation
          PreviewGenerationWorker.enqueue(photo)

          # Broadcast update to other viewers
          Phoenix.PubSub.broadcast(PhotoShare.PubSub, "album:#{album.id}", :photos_updated)

          {:ok, %{uuid: uuid, filename: upload.filename}}

        {:error, changeset} ->
          Logger.error("Failed to create photo record: #{inspect(changeset.errors)}")
          {:error, :database_error}
      end
    end
  end

  defp generate_thumbnail(album_id, uuid, path) do
    case Thumbnail.generate(path) do
      {:ok, thumb_binary} ->
        case Storage.save_thumbnail(album_id, uuid, thumb_binary) do
          {:ok, _path} -> :ok
          {:error, reason} ->
            Logger.warning("Failed to save thumbnail: #{inspect(reason)}")
            :ok  # Continue without thumbnail
        end

      {:error, reason} ->
        Logger.warning("Failed to generate thumbnail: #{inspect(reason)}")
        :ok  # Continue without thumbnail
    end
  end
end
