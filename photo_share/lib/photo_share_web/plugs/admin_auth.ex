defmodule PhotoShareWeb.Plugs.AdminAuth do
  @moduledoc """
  Plug to protect admin routes with password authentication.
  
  The admin password is read from the :admin_password config key.
  If no password is configured, admin access is denied entirely.
  """

  import Plug.Conn
  import Phoenix.Controller

  def init(opts), do: opts

  def call(conn, _opts) do
    if admin_authenticated?(conn) do
      conn
    else
      conn
      |> redirect(to: "/admin/login")
      |> halt()
    end
  end

  @doc """
  Check if the current session is authenticated as admin.
  """
  @spec admin_authenticated?(Plug.Conn.t()) :: boolean()
  def admin_authenticated?(conn) do
    get_session(conn, :admin_authenticated) == true
  end

  @doc """
  Mark the current session as admin authenticated.
  """
  @spec authenticate_admin(Plug.Conn.t()) :: Plug.Conn.t()
  def authenticate_admin(conn) do
    conn
    |> configure_session(renew: true)
    |> put_session(:admin_authenticated, true)
  end

  @doc """
  Remove admin authentication from the session.
  """
  @spec logout_admin(Plug.Conn.t()) :: Plug.Conn.t()
  def logout_admin(conn) do
    conn
    |> delete_session(:admin_authenticated)
  end
end

