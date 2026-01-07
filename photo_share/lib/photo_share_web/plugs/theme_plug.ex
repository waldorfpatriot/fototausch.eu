defmodule PhotoShareWeb.Plugs.ThemePlug do
  @moduledoc """
  Plug that reads the theme from cookie and puts it in session.
  This ensures LiveViews get the correct theme on mount.
  """

  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    theme = case conn.cookies["theme"] do
      "creme" -> "creme"
      "dark" -> "dark"
      _ -> "dark"
    end

    # Put theme in session so LiveViews can read it
    conn
    |> put_session("theme", theme)
  end
end
