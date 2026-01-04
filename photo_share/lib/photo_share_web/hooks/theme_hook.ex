defmodule PhotoShareWeb.Hooks.ThemeHook do
  @moduledoc """
  On mount hook for LiveView to handle theme state.
  """
  
  import Phoenix.Component

  def on_mount(:default, _params, session, socket) do
    theme = PhotoShareWeb.Theme.get_theme(session)
    {:cont, assign(socket, :theme, theme)}
  end
end

