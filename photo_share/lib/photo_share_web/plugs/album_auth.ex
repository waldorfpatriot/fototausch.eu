defmodule PhotoShareWeb.Plugs.AlbumAuth do
  @moduledoc """
  Plug to verify album authentication for photo and download routes.
  
  This plug ensures that password-protected albums require authentication
  before serving photos or downloads.
  """

  import Plug.Conn
  import Phoenix.Controller

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Album

  def init(opts), do: opts

  @doc """
  Check if the request is authorized to access the album's photos.
  
  For photo routes, we need to look up the album from the photo UUID.
  For download routes, we have the album slug directly.
  """
  def call(%{path_params: %{"uuid" => uuid}} = conn, _opts) do
    verify_photo_access(conn, uuid)
  end

  def call(%{path_params: %{"slug" => slug}} = conn, _opts) do
    verify_album_access(conn, slug)
  end

  def call(conn, _opts), do: conn

  defp verify_photo_access(conn, uuid) do
    case Albums.get_photo_by_uuid(uuid) do
      nil ->
        # Photo not found - let the controller handle 404
        conn

      photo ->
        album = Albums.get_album(photo.album_id)
        check_album_auth(conn, album)
    end
  end

  defp verify_album_access(conn, slug) do
    case Albums.get_album_by_slug(slug) do
      nil ->
        # Album not found - let the controller handle 404
        conn

      album ->
        check_album_auth(conn, album)
    end
  end

  defp check_album_auth(conn, album) do
    if Album.password_protected?(album) do
      authenticated_albums = get_session(conn, "authenticated_albums") || []

      if album.slug in authenticated_albums do
        conn
      else
        conn
        |> put_status(:forbidden)
        |> put_view(html: PhotoShareWeb.ErrorHTML)
        |> render("403.html", %{message: "This album is password protected"})
        |> halt()
      end
    else
      conn
    end
  end
end

