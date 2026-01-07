defmodule PhotoShareWeb.Theme do
  @moduledoc """
  Context module for theme management.

  Handles theme storage and retrieval from session or cookies.
  """

  @themes [:dark, :creme]

  @doc """
  Gets the current theme from session, defaults to :dark.
  """
  def get_theme(session) when is_map(session) do
    case Map.get(session, "theme") do
      :dark -> :dark
      :creme -> :creme
      "dark" -> :dark
      "creme" -> :creme
      _ -> :dark
    end
  end

  def get_theme(_), do: :dark

  @doc """
  Gets the current theme from cookies (set by JavaScript).
  This is preferred over session for cross-tab sync.
  """
  def get_theme_from_cookies(conn) do
    case conn.cookies["theme"] do
      "creme" -> :creme
      "dark" -> :dark
      _ -> :dark
    end
  end

  @doc """
  Sets the theme in session.
  """
  def set_theme(session, theme) when theme in @themes do
    Map.put(session, "theme", theme)
  end

  def set_theme(session, _), do: session

  @doc """
  Toggles between dark and creme themes.
  """
  def toggle(session) do
    current = get_theme(session)
    new_theme = if current == :dark, do: :creme, else: :dark
    set_theme(session, new_theme)
  end

  @doc """
  Returns list of available themes.
  """
  def available_themes, do: @themes
end

