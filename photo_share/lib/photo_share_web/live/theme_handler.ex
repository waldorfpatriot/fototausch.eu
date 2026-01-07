defmodule PhotoShareWeb.Live.ThemeHandler do
  @moduledoc """
  Shared event handler for theme toggling.

  Broadcasts theme changes to all LiveViews via PubSub.
  Theme is also persisted via JavaScript localStorage.
  """

  require Logger

  @pubsub PhotoShare.PubSub
  @topic "theme:mode"

  @doc """
  Subscribe to theme mode changes.
  Call this in LiveView mount/3 to receive theme updates across all pages.
  """
  def subscribe do
    Logger.debug("[ThemeHandler] Subscribing to #{@topic}")
    Phoenix.PubSub.subscribe(@pubsub, @topic)
  end

  @doc """
  Sync theme from localStorage on mount.
  Call this in LiveView mount/3 after connected?(socket) check.
  Pushes an event to JS to request the current localStorage theme.
  """
  def request_theme_sync(socket) do
    Phoenix.LiveView.push_event(socket, "request_theme", %{})
  end

  @doc """
  Handle sync_theme event from JavaScript.
  Updates the socket with the correct theme and colors.
  """
  def handle_sync_theme(socket, theme_string) do
    alias PhotoShareWeb.Theme.Colors

    theme = case theme_string do
      "creme" -> :creme
      "dark" -> :dark
      _ -> socket.assigns[:theme] || :dark
    end

    colors = Colors.get_colors(nil, theme)

    socket
    |> Phoenix.Component.assign(:theme, theme)
    |> Phoenix.Component.assign(:colors, colors)
  end

  @doc """
  Handles the toggle_theme event.
  Broadcasts the change to all subscribed LiveViews.
  """
  def handle_toggle_theme(socket) do
    current_theme = socket.assigns[:theme] || :dark
    new_theme = if current_theme == :dark, do: :creme, else: :dark

    Logger.debug("[ThemeHandler] Toggling theme from #{current_theme} to #{new_theme}")
    Logger.debug("[ThemeHandler] Broadcasting to #{@topic}")

    # Broadcast to all LiveViews
    Phoenix.PubSub.broadcast(@pubsub, @topic, {:theme_changed, new_theme})

    socket
    |> Phoenix.Component.assign(:theme, new_theme)
    |> Phoenix.LiveView.push_event("theme_changed", %{theme: to_string(new_theme)})
  end
end

