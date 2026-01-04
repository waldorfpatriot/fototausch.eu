defmodule PhotoShareWeb.AlbumAuthLive do
  @moduledoc """
  LiveView for authenticating access to a password-protected album.
  Uses server-side session for secure authentication storage.
  """

  use PhotoShareWeb, :live_view

  alias PhotoShare.Albums
  alias PhotoShare.Albums.Album

  @impl true
  def mount(%{"slug" => slug}, session, socket) do
    with {:ok, album} <- fetch_album(slug),
         true <- Album.password_protected?(album) do
      # Check if already authenticated via session
      authenticated_albums = Map.get(session, "authenticated_albums", [])

      if album.slug in authenticated_albums do
        # Already authenticated, redirect to album
        {:ok, push_navigate(socket, to: ~p"/album/#{album.slug}")}
      else
        theme = PhotoShareWeb.Theme.get_theme(session)
        {:ok,
         socket
         |> assign(:page_title, gettext("Passwort eingeben"))
         |> assign(:album, album)
         |> assign(:password, "")
         |> assign(:error, nil)
         |> assign(:theme, theme)}
      end
    else
      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("Album nicht gefunden"))
         |> push_navigate(to: ~p"/")}

      false ->
        # Album is not password protected, redirect to album
        album = Albums.get_album_by_slug(slug)
        {:ok, push_navigate(socket, to: ~p"/album/#{album.slug}")}
    end
  end

  @spec fetch_album(String.t()) :: {:ok, Album.t()} | {:error, :not_found}
  defp fetch_album(slug) do
    case Albums.get_album_by_slug(slug) do
      nil -> {:error, :not_found}
      album -> {:ok, album}
    end
  end

  @impl true
  def handle_event("toggle_theme", _params, socket) do
    {:noreply, PhotoShareWeb.Live.ThemeHandler.handle_toggle_theme(socket)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="min-h-screen bg-theme-primary flex items-center justify-center p-4">
      <!-- Burger Menu -->
      <div class="fixed top-4 right-4 z-50">
        <.burger_menu current_page={:album_auth} theme={@theme} />
      </div>

      <div class="w-full max-w-md">
        <div class="text-center mb-8">
          <div class="inline-flex items-center justify-center w-16 h-16 mb-4 rounded-2xl bg-gradient-to-br from-purple-500 to-pink-500 shadow-2xl shadow-purple-500/25">
            <svg xmlns="http://www.w3.org/2000/svg" class="w-8 h-8 text-white" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
              <path stroke-linecap="round" stroke-linejoin="round" d="M16.5 10.5V6.75a4.5 4.5 0 10-9 0v3.75m-.75 11.25h10.5a2.25 2.25 0 002.25-2.25v-6.75a2.25 2.25 0 00-2.25-2.25H6.75a2.25 2.25 0 00-2.25 2.25v6.75a2.25 2.25 0 002.25 2.25z" />
            </svg>
          </div>
          <h1 class="text-2xl font-bold text-white mb-2"><%= gettext("Geschütztes Album") %></h1>
          <p class="text-slate-400"><%= gettext("Gib das Passwort ein, um dieses Album anzuzeigen") %></p>
        </div>

        <div class="backdrop-blur-xl bg-white/10 rounded-3xl p-8 shadow-2xl border border-white/10">
          <!-- Use a regular form that posts to the session controller -->
          <form action={~p"/album/#{@album.slug}/authenticate"} method="post" class="space-y-6">
            <input type="hidden" name="_csrf_token" value={Phoenix.Controller.get_csrf_token()} />
            
            <div>
              <label for="password" class="block text-sm font-medium text-slate-300 mb-2">
                <%= gettext("Passwort") %>
              </label>
              <input
                type="password"
                id="password"
                name="password"
                value={@password}
                placeholder={gettext("Album-Passwort eingeben")}
                autofocus
                class={"w-full px-4 py-3 bg-white/5 border rounded-xl text-white placeholder-slate-500 focus:outline-none focus:ring-2 focus:ring-purple-500 focus:border-transparent transition-all #{if @error, do: "border-red-500", else: "border-white/10"}"}
              />
              <%= if @error do %>
                <p class="mt-2 text-sm text-red-400"><%= @error %></p>
              <% end %>
            </div>

            <button
              type="submit"
              class="w-full py-4 px-6 bg-gradient-to-r from-purple-500 to-pink-500 text-white font-semibold rounded-xl shadow-lg shadow-purple-500/25 hover:shadow-purple-500/40 hover:scale-[1.02] active:scale-[0.98] transition-all duration-200"
            >
              <%= gettext("Album entsperren") %>
            </button>
          </form>
        </div>

        <div class="text-center mt-6">
          <a href="/" class="text-slate-400 hover:text-white transition-colors">
            ← <%= gettext("Zurück zur Startseite") %>
          </a>
        </div>
      </div>
    </div>
    """
  end
end
