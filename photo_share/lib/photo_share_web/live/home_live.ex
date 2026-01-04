defmodule PhotoShareWeb.HomeLive do
  @moduledoc """
  LiveView for the home page where users can create new albums.
  """

  use PhotoShareWeb, :live_view

  alias PhotoShare.Albums

  @impl true
  def mount(_params, session, socket) do
    theme = PhotoShareWeb.Theme.get_theme(session)
    {:ok,
     socket
     |> assign(:page_title, gettext("Album erstellen"))
     |> assign(:name, "")
     |> assign(:password, "")
     |> assign(:creating, false)
     |> assign(:theme, theme)}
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
    {:noreply, PhotoShareWeb.Live.ThemeHandler.handle_toggle_theme(socket)}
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
    <div class="min-h-screen bg-theme-primary">
      <!-- Decorative background elements -->
      <div class="fixed inset-0 overflow-hidden pointer-events-none">
        <div class="absolute -top-40 -right-40 w-80 h-80 bg-purple-500 rounded-full mix-blend-multiply filter blur-3xl opacity-20 animate-blob"></div>
        <div class="absolute -bottom-40 -left-40 w-80 h-80 bg-cyan-500 rounded-full mix-blend-multiply filter blur-3xl opacity-20 animate-blob animation-delay-2000"></div>
        <div class="absolute top-1/2 left-1/2 transform -translate-x-1/2 -translate-y-1/2 w-80 h-80 bg-pink-500 rounded-full mix-blend-multiply filter blur-3xl opacity-10 animate-blob animation-delay-4000"></div>
      </div>

      <!-- Burger Menu -->
      <div class="fixed top-4 right-4 z-50">
        <.burger_menu current_page={:home} theme={@theme} />
      </div>

      <div class="relative z-10 flex flex-col items-center justify-center min-h-screen px-4 py-12">
        <!-- Logo / Title -->
        <div class="text-center mb-12">
          <div class="inline-flex items-center justify-center w-20 h-20 mb-6 rounded-2xl bg-gradient-to-br from-purple-500 to-pink-500 shadow-2xl shadow-purple-500/25">
            <svg xmlns="http://www.w3.org/2000/svg" class="w-10 h-10 text-white" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
              <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 15.75l5.159-5.159a2.25 2.25 0 013.182 0l5.159 5.159m-1.5-1.5l1.409-1.409a2.25 2.25 0 013.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 001.5-1.5V6a1.5 1.5 0 00-1.5-1.5H3.75A1.5 1.5 0 002.25 6v12a1.5 1.5 0 001.5 1.5zm10.5-11.25h.008v.008h-.008V8.25zm.375 0a.375.375 0 11-.75 0 .375.375 0 01.75 0z" />
            </svg>
          </div>
          <h1 class="text-4xl md:text-5xl font-bold text-white mb-3 tracking-tight">
            Foto<span class="text-transparent bg-clip-text bg-gradient-to-r from-purple-400 to-pink-400">tausch</span>
          </h1>
          <p class="text-lg text-slate-400 max-w-md mx-auto">
            <%= gettext("Teile Fotos mit Freunden & Familie. Kein Account nötig.") %>
          </p>
        </div>

        <!-- Create Album Card -->
        <div class="w-full max-w-md">
          <div class="backdrop-blur-xl bg-white/10 rounded-3xl p-8 shadow-2xl border border-white/10">
            <form phx-submit="create_album" class="space-y-6">
              <!-- Album name field -->
              <div>
                <label for="name" class="block text-sm font-medium text-slate-300 mb-2">
                  <%= gettext("Albumname") %> <span class="text-slate-500">(<%= gettext("optional") %>)</span>
                </label>
                <div class="flex gap-2">
                  <input
                    type="text"
                    id="name"
                    name="name"
                    value={@name}
                    placeholder="e.g. silvester-2025"
                    class="flex-1 px-4 py-3 bg-white/5 border border-white/10 rounded-xl text-white placeholder-slate-500 focus:outline-none focus:ring-2 focus:ring-purple-500 focus:border-transparent transition-all"
                  />
                  <button
                    type="button"
                    phx-click="generate_random"
                    class="px-4 py-3 bg-white/5 border border-white/10 rounded-xl text-slate-300 hover:bg-white/10 hover:text-white focus:outline-none focus:ring-2 focus:ring-purple-500 transition-all"
                    title={gettext("Zufälligen Namen generieren")}
                  >
                    <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                      <path stroke-linecap="round" stroke-linejoin="round" d="M4 4v5h.582m15.356 2A8.001 8.001 0 004.582 9m0 0H9m11 11v-5h-.581m0 0a8.003 8.003 0 01-15.357-2m15.357 2H15" />
                    </svg>
                  </button>
                </div>
                <p class="mt-1.5 text-xs text-slate-500">
                  <%= gettext("Leer lassen für einen zufälligen Namen oder den 🔄 Button nutzen") %>
                </p>
              </div>

              <!-- Password field (optional) -->
              <div>
                <label for="password" class="block text-sm font-medium text-slate-300 mb-2">
                  <%= gettext("Passwortschutz") %> <span class="text-slate-500">(<%= gettext("optional") %>)</span>
                </label>
                <input
                  type="password"
                  id="password"
                  name="password"
                  value={@password}
                  placeholder={gettext("Leer lassen für öffentliches Album")}
                  class="w-full px-4 py-3 bg-white/5 border border-white/10 rounded-xl text-white placeholder-slate-500 focus:outline-none focus:ring-2 focus:ring-purple-500 focus:border-transparent transition-all"
                />
              </div>

              <!-- Create button -->
              <button
                type="submit"
                disabled={@creating}
                class="w-full py-4 px-6 bg-gradient-to-r from-purple-500 to-pink-500 text-white font-semibold rounded-xl shadow-lg shadow-purple-500/25 hover:shadow-purple-500/40 hover:scale-[1.02] active:scale-[0.98] transition-all duration-200 disabled:opacity-50 disabled:cursor-not-allowed disabled:hover:scale-100"
              >
                <%= if @creating do %>
                  <span class="inline-flex items-center">
                    <svg class="animate-spin -ml-1 mr-3 h-5 w-5 text-white" xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24">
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
            <div class="p-4 rounded-2xl bg-white/5 backdrop-blur">
              <div class="text-2xl mb-2">📱</div>
              <div class="text-sm text-slate-400"><%= gettext("Auf jedem Gerät") %></div>
            </div>
            <div class="p-4 rounded-2xl bg-white/5 backdrop-blur">
              <div class="text-2xl mb-2">🔒</div>
              <div class="text-sm text-slate-400"><%= gettext("Optionaler Passwortschutz") %></div>
            </div>
            <div class="p-4 rounded-2xl bg-white/5 backdrop-blur">
              <div class="text-2xl mb-2">👥</div>
              <div class="text-sm text-slate-400"><%= gettext("Jeder kann hochladen") %></div>
            </div>
            <div class="p-4 rounded-2xl bg-white/5 backdrop-blur">
              <div class="text-2xl mb-2">📦</div>
              <div class="text-sm text-slate-400"><%= gettext("Als ZIP herunterladen") %></div>
            </div>
          </div>
        </div>

        <!-- Footer -->
        <div class="mt-12 text-center text-slate-500 text-sm">
          <%= gettext("Kein Tracking. Keine Accounts. Einfach teilen.") %>
        </div>
      </div>
    </div>
    """
  end
end
