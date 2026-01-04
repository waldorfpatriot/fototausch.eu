defmodule PhotoShareWeb.AdminLoginLive do
  @moduledoc """
  LiveView for admin login - authenticates access to the admin panel.
  """

  use PhotoShareWeb, :live_view

  @impl true
  def mount(_params, session, socket) do
    # If already authenticated, redirect to admin
    if session["admin_authenticated"] do
      {:ok, push_navigate(socket, to: ~p"/admin")}
    else
      {:ok,
       socket
       |> assign(:page_title, gettext("Admin Login"))
       |> assign(:password, "")
       |> assign(:error, nil)}
    end
  end

  @impl true
  def handle_event("toggle_theme", _params, socket) do
    {:noreply, PhotoShareWeb.Live.ThemeHandler.handle_toggle_theme(socket)}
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
    <div class="min-h-screen bg-theme-primary flex items-center justify-center p-4">
      <!-- Decorative background -->
      <div class="fixed inset-0 overflow-hidden pointer-events-none">
        <div class="absolute top-0 left-1/4 w-96 h-96 bg-red-600 rounded-full mix-blend-multiply filter blur-3xl opacity-10"></div>
        <div class="absolute bottom-0 right-1/4 w-96 h-96 bg-orange-600 rounded-full mix-blend-multiply filter blur-3xl opacity-10"></div>
      </div>

      <div class="relative z-10 w-full max-w-md">
        <div class="text-center mb-8">
          <div class="inline-flex items-center justify-center w-16 h-16 mb-4 rounded-2xl bg-gradient-to-br from-red-500 to-orange-500 shadow-2xl shadow-red-500/25">
            <svg xmlns="http://www.w3.org/2000/svg" class="w-8 h-8 text-white" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
              <path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75L11.25 15 15 9.75m-3-7.036A11.959 11.959 0 013.598 6 11.99 11.99 0 003 9.749c0 5.592 3.824 10.29 9 11.623 5.176-1.332 9-6.03 9-11.622 0-1.31-.21-2.571-.598-3.751h-.152c-3.196 0-6.1-1.248-8.25-3.285z" />
            </svg>
          </div>
          <h1 class="text-2xl font-bold text-white mb-2"><%= gettext("Admin Access") %></h1>
          <p class="text-slate-400"><%= gettext("Enter the admin password to continue") %></p>
        </div>

        <div class="backdrop-blur-xl bg-white/5 rounded-3xl p-8 shadow-2xl border border-white/10">
          <form phx-submit="login" class="space-y-6">
            <div>
              <label for="password" class="block text-sm font-medium text-slate-300 mb-2">
                <%= gettext("Password") %>
              </label>
              <input
                type="password"
                id="password"
                name="password"
                value={@password}
                placeholder={gettext("Enter admin password")}
                autofocus
                class={"w-full px-4 py-3 bg-white/5 border rounded-xl text-white placeholder-slate-500 focus:outline-none focus:ring-2 focus:ring-red-500 focus:border-transparent transition-all #{if @error, do: "border-red-500", else: "border-white/10"}"}
              />
              <%= if @error do %>
                <p class="mt-2 text-sm text-red-400"><%= @error %></p>
              <% end %>
            </div>

            <button
              type="submit"
              class="w-full py-4 px-6 bg-gradient-to-r from-red-500 to-orange-500 text-white font-semibold rounded-xl shadow-lg shadow-red-500/25 hover:shadow-red-500/40 hover:scale-[1.02] active:scale-[0.98] transition-all duration-200"
            >
              <%= gettext("Login") %>
            </button>
          </form>
        </div>

        <div class="text-center mt-6">
          <a href="/" class="text-slate-400 hover:text-white transition-colors">
            ← <%= gettext("Back to home") %>
          </a>
        </div>
      </div>
    </div>
    """
  end
end

