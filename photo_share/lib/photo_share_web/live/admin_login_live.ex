defmodule PhotoShareWeb.AdminLoginLive do
  @moduledoc """
  LiveView for admin login - authenticates access to the admin panel.
  """

  use PhotoShareWeb, :live_view

  alias PhotoShareWeb.Theme.Colors
  alias PhotoShareWeb.Live.ThemeHandler

  @impl true
  def mount(_params, session, socket) do
    # If already authenticated, redirect to admin
    if session["admin_authenticated"] do
      {:ok, push_navigate(socket, to: ~p"/admin")}
    else
      theme = PhotoShareWeb.Theme.get_theme(session)
      colors = Colors.get_colors(nil, theme)

      # Subscribe to color and theme changes when connected
      socket = if connected?(socket) do
        Colors.subscribe()
        ThemeHandler.subscribe()
        # Request theme sync from localStorage (for live navigation)
        ThemeHandler.request_theme_sync(socket)
      else
        socket
      end

      {:ok,
       socket
       |> assign(:page_title, gettext("Admin Login"))
       |> assign(:password, "")
       |> assign(:error, nil)
       |> assign(:theme, theme)
       |> assign(:colors, colors)}
    end
  end

  @impl true
  def handle_info({:colors_updated, theme, colors}, socket) do
    if socket.assigns[:theme] == theme do
      {:noreply, assign(socket, :colors, colors)}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:theme_changed, new_theme}, socket) do
    colors = Colors.get_colors(nil, new_theme)

    {:noreply,
     socket
     |> assign(:theme, new_theme)
     |> assign(:colors, colors)
     |> Phoenix.LiveView.push_event("theme_changed", %{theme: to_string(new_theme)})}
  end

  @impl true
  def handle_event("toggle_theme", _params, socket) do
    socket = PhotoShareWeb.Live.ThemeHandler.handle_toggle_theme(socket)
    # Reload colors for the new theme
    colors = Colors.get_colors(nil, socket.assigns.theme)
    {:noreply, assign(socket, :colors, colors)}
  end

  @impl true
  def handle_event("sync_theme", %{"theme" => theme}, socket) do
    {:noreply, ThemeHandler.handle_sync_theme(socket, theme)}
  end

  @impl true
  def handle_event("login", %{"password" => password}, socket) do
    admin_password = Application.get_env(:photo_share, :admin_password)

    cond do
      is_nil(admin_password) or admin_password == "" ->
        {:noreply, assign(socket, :error, gettext("Admin access is not configured"))}

      Plug.Crypto.secure_compare(password, admin_password) ->
        # Authentication successful - redirect with session update
        {:noreply,
         socket
         |> push_event("admin_authenticated", %{})
         |> push_navigate(to: ~p"/admin")}

      true ->
        {:noreply, assign(socket, :error, gettext("Incorrect password"))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <style>
      :root {
        --bg-primary: <%= @colors.bg_primary %>;
        --bg-secondary: <%= @colors.bg_secondary %>;
        --bg-tertiary: <%= @colors.bg_tertiary %>;
        --text-primary: <%= @colors.text_primary %>;
        --text-secondary: <%= @colors.text_secondary %>;
        --text-muted: <%= @colors.text_muted %>;
        --accent-primary: <%= @colors.accent_primary %>;
        --accent-secondary: <%= @colors.accent_secondary %>;
        --border-color: <%= @colors.border_color %>;
        --surface: <%= @colors.surface %>;
        --surface-hover: <%= @colors.surface_hover %>;
        --surface-elevated: <%= @colors.surface_elevated %>;
        --text-on-accent: <%= @colors.text_on_accent %>;
        --icon-default: <%= @colors.icon_default %>;
        --icon-hover: <%= @colors.icon_hover %>;
        --brand-primary: <%= @colors.brand_primary %>;
        --brand-secondary: <%= @colors.brand_secondary %>;
      }
    </style>
    <div class="min-h-screen bg-theme-primary flex items-center justify-center p-4">
      <!-- Burger Menu -->
      <div class="fixed top-4 right-4 z-50">
        <.burger_menu current_page={:admin_login} theme={@theme} />
      </div>

      <!-- Decorative background -->
      <div class="fixed inset-0 overflow-hidden pointer-events-none">
        <div class="absolute top-0 left-1/4 w-96 h-96 rounded-full mix-blend-multiply filter blur-3xl opacity-10" style={"background-color: #{@colors.brand_primary};"}></div>
        <div class="absolute bottom-0 right-1/4 w-96 h-96 rounded-full mix-blend-multiply filter blur-3xl opacity-10" style={"background-color: #{@colors.brand_secondary};"}></div>
      </div>

      <div class="relative z-10 w-full max-w-md">
        <div class="text-center mb-8">
          <div class="inline-flex items-center justify-center w-16 h-16 mb-4 rounded-2xl shadow-2xl" style={"background: linear-gradient(to bottom right, #{@colors.brand_primary}, #{@colors.brand_secondary}); box-shadow: 0 25px 50px -12px #{@colors.brand_primary}40;"}>
            <svg xmlns="http://www.w3.org/2000/svg" class="w-8 h-8 text-white" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
              <path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75L11.25 15 15 9.75m-3-7.036A11.959 11.959 0 013.598 6 11.99 11.99 0 003 9.749c0 5.592 3.824 10.29 9 11.623 5.176-1.332 9-6.03 9-11.622 0-1.31-.21-2.571-.598-3.751h-.152c-3.196 0-6.1-1.248-8.25-3.285z" />
            </svg>
          </div>
          <h1 class="text-2xl font-bold text-theme-primary mb-2"><%= gettext("Admin Access") %></h1>
          <p class="text-theme-muted"><%= gettext("Enter the admin password to continue") %></p>
        </div>

        <div class="backdrop-blur-xl bg-surface rounded-3xl p-8 shadow-2xl border border-theme">
          <form phx-submit="login" class="space-y-6">
            <div>
              <label for="password" class="block text-sm font-medium text-theme-secondary mb-2">
                <%= gettext("Password") %>
              </label>
              <input
                type="password"
                id="password"
                name="password"
                value={@password}
                placeholder={gettext("Enter admin password")}
                autofocus
                class={"w-full px-4 py-3 bg-surface border rounded-xl text-theme-primary placeholder-slate-500 focus:outline-none focus:ring-2 focus:border-transparent transition-all #{if @error, do: "border-red-500", else: "border-theme"}"}
                style={"--tw-ring-color: #{@colors.brand_primary};"}
              />
              <%= if @error do %>
                <p class="mt-2 text-sm text-red-400"><%= @error %></p>
              <% end %>
            </div>

            <button
              type="submit"
              class="w-full py-4 px-6 text-white font-semibold rounded-xl shadow-lg hover:scale-[1.02] active:scale-[0.98] transition-all duration-200"
              style={"background: linear-gradient(to right, #{@colors.brand_primary}, #{@colors.brand_secondary}); box-shadow: 0 10px 15px -3px #{@colors.brand_primary}40;"}
            >
              <%= gettext("Login") %>
            </button>
          </form>
        </div>

        <div class="text-center mt-6">
          <a href="/" class="text-theme-muted hover:text-theme-primary transition-colors">
            ← <%= gettext("Back to home") %>
          </a>
        </div>
      </div>
    </div>
    """
  end
end
