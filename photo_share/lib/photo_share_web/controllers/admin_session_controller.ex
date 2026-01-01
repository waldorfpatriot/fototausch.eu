defmodule PhotoShareWeb.AdminSessionController do
  @moduledoc """
  Controller for admin session management.
  Handles login and logout for the admin panel.
  """

  use PhotoShareWeb, :controller

  alias PhotoShareWeb.Plugs.AdminAuth

  @doc """
  Handle admin login form submission.
  """
  def create(conn, %{"password" => password}) do
    admin_password = Application.get_env(:photo_share, :admin_password)

    cond do
      is_nil(admin_password) or admin_password == "" ->
        conn
        |> put_flash(:error, "Admin access is not configured")
        |> redirect(to: ~p"/admin/login")

      Plug.Crypto.secure_compare(password, admin_password) ->
        conn
        |> AdminAuth.authenticate_admin()
        |> put_flash(:info, "Welcome to admin panel")
        |> redirect(to: ~p"/admin")

      true ->
        conn
        |> put_flash(:error, "Incorrect password")
        |> redirect(to: ~p"/admin/login")
    end
  end

  @doc """
  Handle admin logout.
  """
  def delete(conn, _params) do
    conn
    |> AdminAuth.logout_admin()
    |> put_flash(:info, "Logged out successfully")
    |> redirect(to: ~p"/")
  end
end

