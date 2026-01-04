defmodule PhotoShareWeb.Live.ThemeHandler do
  @moduledoc """
  Shared event handler for theme toggling.
  
  Note: Theme is persisted via JavaScript localStorage since LiveView
  cannot modify the session after mount.
  """

  @doc """
  Handles the toggle_theme event.
  """
  def handle_toggle_theme(socket) do
    current_theme = socket.assigns[:theme] || :creme
    new_theme = if current_theme == :dark, do: :creme, else: :dark

    socket
    |> Phoenix.Component.assign(:theme, new_theme)
    |> Phoenix.LiveView.push_event("theme_changed", %{theme: to_string(new_theme)})
  end
end

