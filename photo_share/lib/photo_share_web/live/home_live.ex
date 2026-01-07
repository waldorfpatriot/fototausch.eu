defmodule PhotoShareWeb.HomeLive do
  @moduledoc """
  LiveView for the home page where users can create new albums.
  """

  use PhotoShareWeb, :live_view

  alias PhotoShare.Albums
  alias PhotoShareWeb.Theme.Colors
  alias PhotoShareWeb.Live.ThemeHandler

  @impl true
  def mount(_params, session, socket) do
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
     |> assign(:page_title, gettext("Album erstellen"))
     |> assign(:name, "")
     |> assign(:password, "")
     |> assign(:creating, false)
     |> assign(:theme, theme)
     |> assign(:colors, colors)}
  end

  @impl true
  def handle_info({:colors_updated, theme, colors}, socket) do
    if socket.assigns.theme == theme do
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
  def handle_event("create_album", %{"name" => name, "password" => password}, socket) do
    socket = assign(socket, :creating, true)

    attrs =
      %{}
      |> maybe_put(:name, name)
      |> maybe_put(:password, password)

    case Albums.create_album(attrs) do
      {:ok, album} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Album erstellt!"))
         |> push_navigate(to: ~p"/album/#{album.slug}")}

      {:error, changeset} ->
        error_message = format_error(changeset)

        {:noreply,
         socket
         |> assign(:creating, false)
         |> put_flash(:error, error_message)}
    end
  end

  @impl true
  def handle_event("generate_random", _params, socket) do
    random_name = Albums.generate_random_name()
    {:noreply, assign(socket, :name, random_name)}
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

  defp maybe_put(map, _key, ""), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp format_error(changeset) do
    case Keyword.get(changeset.errors, :slug) do
      {msg, _} ->
        if String.contains?(msg, "taken") do
          gettext("Dieser Albumname ist bereits vergeben. Bitte wähle einen anderen Namen.")
        else
          gettext("Album konnte nicht erstellt werden. Bitte versuche es erneut.")
        end

      _ ->
        gettext("Album konnte nicht erstellt werden. Bitte versuche es erneut.")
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
    <div class="min-h-screen bg-theme-primary">
      <!-- Decorative background elements -->
      <div class="fixed inset-0 overflow-hidden pointer-events-none">
        <div class="absolute -top-40 -right-40 w-80 h-80 rounded-full mix-blend-multiply filter blur-3xl opacity-20 animate-blob" style={"background-color: #{@colors.brand_primary};"}></div>
        <div class="absolute -bottom-40 -left-40 w-80 h-80 rounded-full mix-blend-multiply filter blur-3xl opacity-20 animate-blob animation-delay-2000" style={"background-color: #{@colors.accent_secondary};"}></div>
        <div class="absolute top-1/2 left-1/2 transform -translate-x-1/2 -translate-y-1/2 w-80 h-80 rounded-full mix-blend-multiply filter blur-3xl opacity-10 animate-blob animation-delay-4000" style={"background-color: #{@colors.brand_secondary};"}></div>
      </div>

      <!-- Burger Menu -->
      <div class="fixed top-4 right-4 z-50">
        <.burger_menu current_page={:home} theme={@theme} />
      </div>

      <div class="relative z-10 flex flex-col items-center justify-center min-h-screen px-4 py-12">
        <!-- Logo / Title -->
        <div class="text-center mb-12">
          <div class="inline-flex items-center justify-center w-20 h-20 mb-6 rounded-2xl shadow-2xl" style={"background: linear-gradient(to bottom right, #{@colors.brand_primary}, #{@colors.brand_secondary}); box-shadow: 0 25px 50px -12px #{@colors.brand_primary}40;"}>
            <svg xmlns="http://www.w3.org/2000/svg" class="w-10 h-10 text-white" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
              <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 15.75l5.159-5.159a2.25 2.25 0 013.182 0l5.159 5.159m-1.5-1.5l1.409-1.409a2.25 2.25 0 013.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 001.5-1.5V6a1.5 1.5 0 00-1.5-1.5H3.75A1.5 1.5 0 002.25 6v12a1.5 1.5 0 001.5 1.5zm10.5-11.25h.008v.008h-.008V8.25zm.375 0a.375.375 0 11-.75 0 .375.375 0 01.75 0z" />
            </svg>
          </div>
          <h1 class="text-4xl md:text-5xl font-bold text-theme-primary mb-3 tracking-tight">
            Foto<span class="text-transparent bg-clip-text" style={"background: linear-gradient(to right, #{@colors.brand_primary}, #{@colors.brand_secondary}); -webkit-background-clip: text;"}>tausch</span>
          </h1>
          <p class="text-lg text-theme-muted max-w-md mx-auto">
            <%= gettext("Teile Fotos mit Freunden & Familie. Kein Account nötig.") %>
          </p>
        </div>

        <!-- Create Album Card -->
        <div class="w-full max-w-md">
          <div class="backdrop-blur-xl bg-surface-hover rounded-3xl p-8 shadow-2xl border border-theme">
            <form phx-submit="create_album" class="space-y-6">
              <!-- Album name field -->
              <div>
                <label for="name" class="block text-sm font-medium text-theme-secondary mb-2">
                  <%= gettext("Albumname") %> <span class="text-theme-muted">(<%= gettext("optional") %>)</span>
                </label>
                <div class="flex gap-2">
                  <input
                    type="text"
                    id="name"
                    name="name"
                    value={@name}
                    placeholder="e.g. silvester-2025"
                    class="flex-1 px-4 py-3 bg-surface border border-theme rounded-xl text-theme-primary placeholder-slate-500 focus:outline-none focus:ring-2 focus:ring-purple-500 focus:border-transparent transition-all"
                  />
                  <button
                    type="button"
                    phx-click="generate_random"
                    class="px-4 py-3 bg-surface border border-theme rounded-xl text-theme-secondary hover:bg-surface-hover hover:text-theme-primary focus:outline-none focus:ring-2 focus:ring-purple-500 transition-all"
                    title={gettext("Zufälligen Namen generieren")}
                  >
                    <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                      <path stroke-linecap="round" stroke-linejoin="round" d="M4 4v5h.582m15.356 2A8.001 8.001 0 004.582 9m0 0H9m11 11v-5h-.581m0 0a8.003 8.003 0 01-15.357-2m15.357 2H15" />
                    </svg>
                  </button>
                </div>
                <p class="mt-1.5 text-xs text-theme-muted">
                  <%= gettext("Leer lassen für einen zufälligen Namen oder den 🔄 Button nutzen") %>
                </p>
              </div>

              <!-- Password field (optional) -->
              <div>
                <label for="password" class="block text-sm font-medium text-theme-secondary mb-2">
                  <%= gettext("Passwortschutz") %> <span class="text-theme-muted">(<%= gettext("optional") %>)</span>
                </label>
                <input
                  type="password"
                  id="password"
                  name="password"
                  value={@password}
                  placeholder={gettext("Leer lassen für öffentliches Album")}
                  class="w-full px-4 py-3 bg-surface border border-theme rounded-xl text-theme-primary placeholder-slate-500 focus:outline-none focus:ring-2 focus:ring-purple-500 focus:border-transparent transition-all"
                />
              </div>

              <!-- Create button -->
              <button
                type="submit"
                disabled={@creating}
                class="w-full py-4 px-6 text-white font-semibold rounded-xl shadow-lg hover:scale-[1.02] active:scale-[0.98] transition-all duration-200 disabled:opacity-50 disabled:cursor-not-allowed disabled:hover:scale-100"
                style={"background: linear-gradient(to right, #{@colors.brand_primary}, #{@colors.brand_secondary}); box-shadow: 0 10px 15px -3px #{@colors.brand_primary}40;"}
              >
                <%= if @creating do %>
                  <span class="inline-flex items-center">
                    <svg class="animate-spin -ml-1 mr-3 h-5 w-5 text-theme-primary" xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24">
                      <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                      <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
                    </svg>
                    <%= gettext("Wird erstellt...") %>
                  </span>
                <% else %>
                  <%= gettext("Album erstellen") %>
                <% end %>
              </button>
            </form>
          </div>

          <!-- Features list -->
          <div class="mt-8 grid grid-cols-2 gap-4 text-center">
            <div class="p-4 rounded-2xl bg-surface backdrop-blur">
              <div class="text-2xl mb-2">📱</div>
              <div class="text-sm text-theme-muted"><%= gettext("Auf jedem Gerät") %></div>
            </div>
            <div class="p-4 rounded-2xl bg-surface backdrop-blur">
              <div class="text-2xl mb-2">🔒</div>
              <div class="text-sm text-theme-muted"><%= gettext("Optionaler Passwortschutz") %></div>
            </div>
            <div class="p-4 rounded-2xl bg-surface backdrop-blur">
              <div class="text-2xl mb-2">👥</div>
              <div class="text-sm text-theme-muted"><%= gettext("Jeder kann hochladen") %></div>
            </div>
            <div class="p-4 rounded-2xl bg-surface backdrop-blur">
              <div class="text-2xl mb-2">📦</div>
              <div class="text-sm text-theme-muted"><%= gettext("Als ZIP herunterladen") %></div>
            </div>
          </div>
        </div>

        <!-- Footer -->
        <div class="mt-12 text-center text-theme-muted text-sm">
          <%= gettext("Kein Tracking. Keine Accounts. Einfach teilen.") %>
        </div>
      </div>
    </div>
    """
  end
end
