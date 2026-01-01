defmodule PhotoShareWeb.AlbumSessionController do
  @moduledoc """
  Controller for album authentication session management.
  Handles storing album authentication in server-side sessions.
  """

  use PhotoShareWeb, :controller

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Album

  @doc """
  Authenticate access to a password-protected album.
  """
  def create(conn, %{"slug" => slug, "password" => password}) do
    case Albums.get_album_by_slug(slug) do
      nil ->
        conn
        |> put_flash(:error, "Album not found")
        |> redirect(to: ~p"/")

      album ->
        if Album.verify_password(album, password) do
          authenticated_albums = get_session(conn, "authenticated_albums") || []

          conn
          |> configure_session(renew: true)
          |> put_session("authenticated_albums", Enum.uniq([slug | authenticated_albums]))
          |> redirect(to: ~p"/album/#{slug}")
        else
          conn
          |> put_flash(:error, "Incorrect password")
          |> redirect(to: ~p"/album/#{slug}/auth")
        end
    end
  end
end

