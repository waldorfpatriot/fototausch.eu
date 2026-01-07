defmodule PhotoShareWeb.AdminLive do
  @moduledoc """
  LiveView for admin page - manage all albums, view storage stats, sync status.
  """

  use PhotoShareWeb, :live_view

  alias PhotoShare.Albums
  alias PhotoShare.Media.{Storage, RemoteStorage}
  alias PhotoShare.Workers.StorageSyncWorker
  alias PhotoShareWeb.Theme.Colors
  alias PhotoShareWeb.Live.ThemeHandler

  # Import themed components
  import PhotoShareWeb.Theme.Components

  @impl true
  def mount(_params, session, socket) do
    theme = PhotoShareWeb.Theme.get_theme(session)
    session_id = get_session_id(session)
    colors = Colors.get_colors(nil, theme)

    albums = Albums.list_albums_with_stats()
    total_storage = Albums.total_storage_used()
    photos_with_sync = Albums.list_all_photos_with_sync()

    # Check storage box connection status asynchronously and subscribe to updates
    socket =
      if connected?(socket) do
        send(self(), :check_storage_connection)
        Colors.subscribe()
        ThemeHandler.subscribe()
        socket
        |> assign(:connection_status, :checking)
        # Request theme sync from localStorage (for live navigation)
        |> ThemeHandler.request_theme_sync()
      else
        assign(socket, :connection_status, :unknown)
      end

    {:ok,
     socket
     |> assign(:page_title, gettext("Alben verwalten"))
     |> assign(:albums, albums)
     |> assign(:total_storage, total_storage)
     |> assign(:album_count, length(albums))
     |> assign(:confirm_delete, nil)
     |> assign(:confirm_delete_photo, nil)
     |> assign(:storage_mode, Storage.storage_mode())
     |> assign(:synced_count, Albums.count_synced_photos())
     |> assign(:unsynced_count, Albums.count_unsynced_photos())
     |> assign(:photos_with_sync, photos_with_sync)
     |> assign(:active_tab, :albums)
     |> assign(:available_themes, PhotoShareWeb.Theme.available_themes())
     |> assign(:theme, theme)
     |> assign(:session_id, session_id)
     |> assign(:colors, colors)}
  end

  # Generate or retrieve session ID for color customizations
  defp get_session_id(session) do
    Map.get(session, "live_socket_id") || Map.get(session, "_csrf_token") || generate_session_id()
  end

  defp generate_session_id do
    :crypto.strong_rand_bytes(16) |> Base.url_encode64()
  end

  @impl true
  def handle_info(:check_storage_connection, socket) do
    status = if Storage.remote_enabled?() do
      case RemoteStorage.check_connection() do
        {:ok, :connected} -> :connected
        {:error, _reason} -> :disconnected
      end
    else
      :disabled
    end

    {:noreply, assign(socket, :connection_status, status)}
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
  def handle_event("switch_tab", %{"tab" => tab}, socket) do
    {:noreply, assign(socket, :active_tab, String.to_existing_atom(tab))}
  end

  @impl true
  def handle_event("refresh_status", _params, socket) do
    send(self(), :check_storage_connection)

    {:noreply,
     socket
     |> assign(:connection_status, :checking)
     |> assign(:synced_count, Albums.count_synced_photos())
     |> assign(:unsynced_count, Albums.count_unsynced_photos())
     |> assign(:photos_with_sync, Albums.list_all_photos_with_sync())
     |> put_flash(:info, gettext("Sync-Status wird aktualisiert..."))}
  end

  @impl true
  def handle_event("start_sync", _params, socket) do
    case StorageSyncWorker.enqueue_unsynced() do
      {:ok, count} when count > 0 ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Synchronisierung von %{count} Fotos zur Storage Box gestartet", count: count))}

      {:ok, 0} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Alle Fotos sind bereits synchronisiert!"))}

      {:error, reason} ->
        {:noreply,
         socket
         |> put_flash(:error, gettext("Sync konnte nicht gestartet werden: %{reason}", reason: inspect(reason)))}
    end
  end

  @impl true
  def handle_event("confirm_delete", %{"id" => id}, socket) do
    {:noreply, assign(socket, :confirm_delete, String.to_integer(id))}
  end

  @impl true
  def handle_event("cancel_delete", _params, socket) do
    {:noreply, assign(socket, :confirm_delete, nil)}
  end

  @impl true
  def handle_event("delete_album", %{"id" => id}, socket) do
    album_id = String.to_integer(id)

    case Albums.get_album(album_id) do
      nil ->
        {:noreply, put_flash(socket, :error, gettext("Album nicht gefunden"))}

      album ->
        case Albums.delete_album(album) do
          {:ok, _} ->
            albums = Albums.list_albums_with_stats()
            total_storage = Albums.total_storage_used()

            {:noreply,
             socket
             |> assign(:albums, albums)
             |> assign(:total_storage, total_storage)
             |> assign(:album_count, length(albums))
             |> assign(:confirm_delete, nil)
             |> assign(:synced_count, Albums.count_synced_photos())
             |> assign(:unsynced_count, Albums.count_unsynced_photos())
             |> assign(:photos_with_sync, Albums.list_all_photos_with_sync())
             |> put_flash(:info, gettext("Album erfolgreich gelöscht"))}

          {:error, _} ->
            {:noreply,
             socket
             |> assign(:confirm_delete, nil)
             |> put_flash(:error, gettext("Album konnte nicht gelöscht werden"))}
        end
    end
  end

  @impl true
  def handle_event("copy_link", _params, socket) do
    {:noreply, put_flash(socket, :info, gettext("Link in die Zwischenablage kopiert!"))}
  end

  @impl true
  def handle_event("confirm_delete_photo", %{"uuid" => uuid}, socket) do
    {:noreply, assign(socket, :confirm_delete_photo, uuid)}
  end

  @impl true
  def handle_event("cancel_delete_photo", _params, socket) do
    {:noreply, assign(socket, :confirm_delete_photo, nil)}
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
  def handle_event("set_color", %{"key" => key, "value" => value}, socket) do
    theme = socket.assigns.theme

    # Convert key to atom safely
    color_key =
      try do
        String.to_existing_atom(key)
      rescue
        ArgumentError -> String.to_atom(key)
      end

    # Update in ETS cache (broadcasts to all subscribers via PubSub)
    Colors.set_color(nil, theme, color_key, value)

    # Get fresh colors with computed styles
    colors = Colors.get_colors(nil, theme)

    {:noreply, assign(socket, :colors, colors)}
  end

  @impl true
  def handle_event("reset_colors", _params, socket) do
    theme = socket.assigns.theme

    # Clear custom colors from ETS (broadcasts to all subscribers via PubSub)
    Colors.reset_colors(nil, theme)

    # Get default colors
    colors = Colors.get_colors(nil, theme)

    {:noreply, assign(socket, :colors, colors)}
  end

  @impl true
  def handle_event("delete_photo", %{"uuid" => uuid}, socket) do
    case Albums.get_photo_by_uuid(uuid) do
      nil ->
        {:noreply,
         socket
         |> assign(:confirm_delete_photo, nil)
         |> put_flash(:error, gettext("Foto nicht gefunden"))}

      photo ->
        case Albums.delete_photo_with_files(photo) do
          {:ok, _} ->
            photos_with_sync = Albums.list_all_photos_with_sync()
            albums = Albums.list_albums_with_stats()

            {:noreply,
             socket
             |> assign(:photos_with_sync, photos_with_sync)
             |> assign(:albums, albums)
             |> assign(:total_storage, Albums.total_storage_used())
             |> assign(:synced_count, Albums.count_synced_photos())
             |> assign(:unsynced_count, Albums.count_unsynced_photos())
             |> assign(:confirm_delete_photo, nil)
             |> put_flash(:info, gettext("Foto erfolgreich gelöscht"))}

          {:error, _} ->
            {:noreply,
             socket
             |> assign(:confirm_delete_photo, nil)
             |> put_flash(:error, gettext("Foto konnte nicht gelöscht werden"))}
        end
    end
  end

  @spec format_file_size(non_neg_integer() | nil) :: String.t()
  defp format_file_size(nil), do: "0 B"
  defp format_file_size(bytes) when is_integer(bytes) and bytes < 1024, do: "#{bytes} B"
  defp format_file_size(bytes) when is_integer(bytes) and bytes < 1_048_576, do: "#{Float.round(bytes / 1024, 1)} KB"
  defp format_file_size(bytes) when is_integer(bytes) and bytes < 1_073_741_824, do: "#{Float.round(bytes / 1_048_576, 1)} MB"
  defp format_file_size(bytes) when is_integer(bytes), do: "#{Float.round(bytes / 1_073_741_824, 2)} GB"
  # Handle Decimal or other types by converting to integer first
  defp format_file_size(bytes), do: format_file_size(to_integer(bytes))

  defp to_integer(nil), do: 0
  defp to_integer(val) when is_integer(val), do: val
  defp to_integer(%Decimal{} = val), do: Decimal.to_integer(val)
  defp to_integer(val), do: trunc(val)

  @spec format_date(DateTime.t()) :: String.t()
  defp format_date(datetime) do
    # Use German month names
    month_names = %{
      1 => gettext("Jan"), 2 => gettext("Feb"), 3 => gettext("Mär"), 4 => gettext("Apr"),
      5 => gettext("Mai"), 6 => gettext("Jun"), 7 => gettext("Jul"), 8 => gettext("Aug"),
      9 => gettext("Sep"), 10 => gettext("Okt"), 11 => gettext("Nov"), 12 => gettext("Dez")
    }
    month = Map.get(month_names, datetime.month, "#{datetime.month}")
    "#{month} #{datetime.day}, #{datetime.year}"
  end

  @spec format_relative_time(DateTime.t()) :: String.t()
  defp format_relative_time(datetime) do
    diff = DateTime.diff(DateTime.utc_now(), datetime, :second)

    cond do
      diff < 60 -> gettext("gerade eben")
      diff < 3600 -> gettext("vor %{count} Min", count: div(diff, 60))
      diff < 86400 -> gettext("vor %{count} Std", count: div(diff, 3600))
      diff < 604_800 -> gettext("vor %{count} Tag(en)", count: div(diff, 86400))
      true -> format_date(datetime)
    end
  end

  defp storage_mode_label(:local), do: gettext("Nur Lokal")
  defp storage_mode_label(:hybrid), do: gettext("Hybrid (Lokal + Remote)")
  defp storage_mode_label(:remote), do: gettext("Nur Remote")
  defp storage_mode_label(_), do: gettext("Unbekannt")

  defp sync_status_badge("both"), do: {gettext("Synchronisiert"), "bg-emerald-500/20 text-emerald-400 border-emerald-500/30"}
  defp sync_status_badge("remote"), do: {gettext("Remote"), "bg-blue-500/20 text-blue-400 border-blue-500/30"}
  defp sync_status_badge("local"), do: {gettext("Lokal"), "bg-amber-500/20 text-amber-400 border-amber-500/30"}
  defp sync_status_badge(_), do: {gettext("Ausstehend"), "bg-theme-muted/20 text-theme-muted border-theme"}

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
        --card-accent-1: <%= @colors.card_accent_1 %>;
        --card-accent-2: <%= @colors.card_accent_2 %>;
        --card-accent-3: <%= @colors.card_accent_3 %>;
        --border-color: <%= @colors.border_color %>;
        --shadow-color: <%= @colors.shadow_color %>;
        --surface: <%= @colors.surface %>;
        --surface-hover: <%= @colors.surface_hover %>;
        --surface-active: <%= @colors.surface_active %>;
        --surface-elevated: <%= @colors.surface_elevated %>;
        --interactive-bg: <%= @colors.interactive_bg %>;
        --interactive-hover: <%= @colors.interactive_hover %>;
        --interactive-border: <%= @colors.interactive_border %>;
        --text-on-accent: <%= @colors.text_on_accent %>;
        --icon-default: <%= @colors.icon_default %>;
        --icon-hover: <%= @colors.icon_hover %>;
        --success: <%= @colors.success %>;
        --warning: <%= @colors.warning %>;
        --error: <%= @colors.error %>;
        --info: <%= @colors.info %>;
        --brand-primary: <%= @colors.brand_primary %>;
        --brand-secondary: <%= @colors.brand_secondary %>;
      }
    </style>
    <div class="min-h-screen bg-theme-primary">
      <!-- Decorative background -->
      <div class="fixed inset-0 overflow-hidden pointer-events-none">
        <div class="absolute top-0 left-1/4 w-96 h-96 bg-indigo-600 rounded-full mix-blend-multiply filter blur-3xl opacity-10"></div>
        <div class="absolute bottom-0 right-1/4 w-96 h-96 bg-violet-600 rounded-full mix-blend-multiply filter blur-3xl opacity-10"></div>
      </div>

      <!-- Flash Messages -->
      <%= if info = Phoenix.Flash.get(@flash, :info) do %>
        <div
          id="admin-flash-info"
          class="fixed top-4 right-4 z-50 max-w-sm p-4 rounded-xl bg-emerald-500/90 backdrop-blur-sm text-theme-primary shadow-lg"
          phx-click="lv:clear-flash"
          phx-value-key="info"
        >
          <div class="flex items-center gap-3">
            <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5 flex-shrink-0" fill="none" viewBox="0 0 24 24" stroke="currentColor">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M5 13l4 4L19 7" />
            </svg>
            <span><%= info %></span>
          </div>
        </div>
      <% end %>

      <%= if error = Phoenix.Flash.get(@flash, :error) do %>
        <div
          id="admin-flash-error"
          class="fixed top-4 right-4 z-50 max-w-sm p-4 rounded-xl bg-red-500/90 backdrop-blur-sm text-theme-primary shadow-lg"
          phx-click="lv:clear-flash"
          phx-value-key="error"
        >
          <div class="flex items-center gap-3">
            <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5 flex-shrink-0" fill="none" viewBox="0 0 24 24" stroke="currentColor">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 9v2m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-3L13.732 4c-.77-1.333-2.694-1.333-3.464 0L3.34 16c-.77 1.333.192 3 1.732 3z" />
            </svg>
            <span><%= error %></span>
          </div>
        </div>
      <% end %>

      <div class="relative z-10">
        <!-- Header -->
        <header class="border-b border-theme bg-theme-secondary/50 backdrop-blur-xl">
          <div class="max-w-7xl mx-auto px-6 py-5 flex items-center justify-between">
            <h1 class="text-xl font-semibold text-theme-primary tracking-tight"><%= gettext("Albumverwaltung") %></h1>
            <div class="flex items-center gap-3">
              <a
                href="/admin/logout"
                data-method="delete"
                data-csrf={Phoenix.Controller.get_csrf_token()}
                class="px-3 py-2 text-sm font-medium text-theme-muted hover:text-theme-primary bg-surface hover:bg-surface-hover rounded-lg transition-colors"
              >
                <%= gettext("Abmelden") %>
              </a>
              <.burger_menu current_page={:admin} theme={@theme} />
            </div>
          </div>
        </header>

        <main class="max-w-7xl mx-auto px-6 py-8">
          <!-- Storage Box Status Card -->
          <div class="mb-8 p-6 rounded-2xl bg-gradient-to-br from-cyan-500/10 to-teal-500/5 border border-cyan-500/20">
            <div class="flex items-center justify-between mb-4">
              <div class="flex items-center gap-3">
                <div class="w-10 h-10 rounded-xl bg-cyan-500/20 flex items-center justify-center">
                  <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5 text-cyan-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M5.25 14.25h13.5m-13.5 0a3 3 0 01-3-3m3 3a3 3 0 100 6h13.5a3 3 0 100-6m-16.5-3a3 3 0 013-3h13.5a3 3 0 013 3m-19.5 0a4.5 4.5 0 01.9-2.7L5.737 5.1a3.375 3.375 0 012.7-1.35h7.126c1.062 0 2.062.5 2.7 1.35l2.587 3.45a4.5 4.5 0 01.9 2.7m0 0a3 3 0 01-3 3m0 3h.008v.008h-.008v-.008zm0-6h.008v.008h-.008v-.008zm-3 6h.008v.008h-.008v-.008zm0-6h.008v.008h-.008v-.008z" />
                  </svg>
                </div>
                <div>
                  <h2 class="text-lg font-semibold text-theme-primary"><%= gettext("Hetzner Storage Box") %></h2>
                  <p class="text-sm text-theme-muted"><%= gettext("Modus:") %> <%= storage_mode_label(@storage_mode) %></p>
                </div>
              </div>
              <div class="flex items-center gap-2">
                <%= if @unsynced_count > 0 and @connection_status == :connected do %>
                  <button
                    phx-click="start_sync"
                    class="px-3 py-2 rounded-lg bg-emerald-500/20 hover:bg-emerald-500/30 text-emerald-400 hover:text-emerald-300 transition-colors text-sm font-medium flex items-center gap-2"
                    title={gettext("Nicht synchronisierte Fotos synchronisieren")}
                  >
                    <svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                      <path stroke-linecap="round" stroke-linejoin="round" d="M3 16.5v2.25A2.25 2.25 0 005.25 21h13.5A2.25 2.25 0 0021 18.75V16.5m-13.5-9L12 3m0 0l4.5 4.5M12 3v13.5" />
                    </svg>
                    <%= gettext("Alle synchronisieren") %>
                  </button>
                <% end %>
                <button
                  phx-click="refresh_status"
                  class="p-2 rounded-lg bg-surface hover:bg-surface-hover text-theme-muted hover:text-theme-primary transition-colors"
                  title={gettext("Status aktualisieren")}
                >
                  <svg xmlns="http://www.w3.org/2000/svg" class={"w-5 h-5 #{if @connection_status == :checking, do: "animate-spin"}"} fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M16.023 9.348h4.992v-.001M2.985 19.644v-4.992m0 0h4.992m-4.993 0l3.181 3.183a8.25 8.25 0 0013.803-3.7M4.031 9.865a8.25 8.25 0 0113.803-3.7l3.181 3.182m0-4.991v4.99" />
                  </svg>
                </button>
              </div>
            </div>

            <div class="grid grid-cols-1 sm:grid-cols-4 gap-4">
              <!-- Connection Status -->
              <div class="p-4 rounded-xl bg-surface border border-theme">
                <p class="text-xs text-theme-muted uppercase tracking-wider mb-1"><%= gettext("Verbindung") %></p>
                <div class="flex items-center gap-2">
                  <%= case @connection_status do %>
                    <% :connected -> %>
                      <span class="w-2 h-2 rounded-full bg-emerald-400 animate-pulse"></span>
                      <span class="text-emerald-400 font-medium"><%= gettext("Verbunden") %></span>
                    <% :disconnected -> %>
                      <span class="w-2 h-2 rounded-full bg-red-400"></span>
                      <span class="text-red-400 font-medium"><%= gettext("Getrennt") %></span>
                    <% :disabled -> %>
                      <span class="w-2 h-2 rounded-full bg-theme-muted"></span>
                      <span class="text-theme-muted font-medium"><%= gettext("Deaktiviert") %></span>
                    <% :checking -> %>
                      <span class="w-2 h-2 rounded-full bg-amber-400 animate-pulse"></span>
                      <span class="text-amber-400 font-medium"><%= gettext("Prüfe...") %></span>
                    <% _ -> %>
                      <span class="w-2 h-2 rounded-full bg-theme-muted"></span>
                      <span class="text-theme-muted font-medium"><%= gettext("Unbekannt") %></span>
                  <% end %>
                </div>
              </div>

              <!-- Synced Files -->
              <div class="p-4 rounded-xl bg-surface border border-theme">
                <p class="text-xs text-theme-muted uppercase tracking-wider mb-1"><%= gettext("Synchronisiert") %></p>
                <p class="text-xl font-bold text-emerald-400"><%= @synced_count %></p>
              </div>

              <!-- Pending Sync -->
              <div class="p-4 rounded-xl bg-surface border border-theme">
                <p class="text-xs text-theme-muted uppercase tracking-wider mb-1"><%= gettext("Ausstehend") %></p>
                <p class="text-xl font-bold text-amber-400"><%= @unsynced_count %></p>
              </div>

              <!-- Sync Progress -->
              <div class="p-4 rounded-xl bg-surface border border-theme">
                <p class="text-xs text-theme-muted uppercase tracking-wider mb-1"><%= gettext("Fortschritt") %></p>
                <% total = @synced_count + @unsynced_count %>
                <% percentage = if total > 0, do: round(@synced_count / total * 100), else: 100 %>
                <div class="flex items-center gap-2">
                  <div class="flex-1 h-2 bg-theme-tertiary rounded-full overflow-hidden">
                    <div class="h-full bg-gradient-to-r from-emerald-500 to-teal-500 transition-all duration-500" style={"width: #{percentage}%"}></div>
                  </div>
                  <span class="text-sm font-medium text-theme-primary"><%= percentage %>%</span>
                </div>
              </div>
            </div>
          </div>

          <!-- Tabs -->
          <div class="flex gap-2 mb-6">
            <.theme_button colors={@colors} active={@active_tab == :albums} phx-click="switch_tab" phx-value-tab="albums">
              Alben (<%= @album_count %>)
            </.theme_button>
            <.theme_button colors={@colors} active={@active_tab == :files} phx-click="switch_tab" phx-value-tab="files">
              <%= gettext("Dateien") %> (<%= length(@photos_with_sync) %>)
            </.theme_button>
            <.theme_button colors={@colors} active={@active_tab == :theme} phx-click="switch_tab" phx-value-tab="theme">
              <%= gettext("Theme") %>
            </.theme_button>
          </div>

          <!-- Stats Cards -->
          <div class="grid grid-cols-1 sm:grid-cols-3 gap-4 mb-8">
            <.stat_card colors={@colors} variant={1}>
              <:icon>
                <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 15.75l5.159-5.159a2.25 2.25 0 013.182 0l5.159 5.159m-1.5-1.5l1.409-1.409a2.25 2.25 0 013.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 001.5-1.5V6a1.5 1.5 0 00-1.5-1.5H3.75A1.5 1.5 0 002.25 6v12a1.5 1.5 0 001.5 1.5zm10.5-11.25h.008v.008h-.008V8.25zm.375 0a.375.375 0 11-.75 0 .375.375 0 01.75 0z" />
                </svg>
              </:icon>
              <:label><%= gettext("Alben gesamt") %></:label>
              <:value><%= @album_count %></:value>
            </.stat_card>

            <.stat_card colors={@colors} variant={2}>
              <:icon>
                <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 15.75l5.159-5.159a2.25 2.25 0 013.182 0l5.159 5.159m-1.5-1.5l1.409-1.409a2.25 2.25 0 013.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 001.5-1.5V6a1.5 1.5 0 00-1.5-1.5H3.75A1.5 1.5 0 002.25 6v12a1.5 1.5 0 001.5 1.5zm10.5-11.25h.008v.008h-.008V8.25zm.375 0a.375.375 0 11-.75 0 .375.375 0 01.75 0z" />
                </svg>
              </:icon>
              <:label><%= gettext("Fotos gesamt") %></:label>
              <:value><%= @albums |> Enum.map(& &1.photo_count) |> Enum.sum() %></:value>
            </.stat_card>

            <.stat_card colors={@colors} variant={3}>
              <:icon>
                <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M20.25 6.375c0 2.278-3.694 4.125-8.25 4.125S3.75 8.653 3.75 6.375m16.5 0c0-2.278-3.694-4.125-8.25-4.125S3.75 4.097 3.75 6.375m16.5 0v11.25c0 2.278-3.694 4.125-8.25 4.125s-8.25-1.847-8.25-4.125V6.375m16.5 0v3.75m-16.5-3.75v3.75m16.5 0v3.75C20.25 16.153 16.556 18 12 18s-8.25-1.847-8.25-4.125v-3.75m16.5 0c0 2.278-3.694 4.125-8.25 4.125s-8.25-1.847-8.25-4.125" />
                </svg>
              </:icon>
              <:label><%= gettext("Speicher belegt") %></:label>
              <:value><%= format_file_size(@total_storage) %></:value>
            </.stat_card>
          </div>

          <%= if @active_tab == :albums do %>
          <!-- Albums List -->
          <%= if length(@albums) == 0 do %>
            <div class="flex flex-col items-center justify-center py-20 text-center">
              <div class="w-20 h-20 mb-6 rounded-2xl bg-surface flex items-center justify-center">
                <svg xmlns="http://www.w3.org/2000/svg" class="w-10 h-10 text-theme-muted" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 15.75l5.159-5.159a2.25 2.25 0 013.182 0l5.159 5.159m-1.5-1.5l1.409-1.409a2.25 2.25 0 013.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 001.5-1.5V6a1.5 1.5 0 00-1.5-1.5H3.75A1.5 1.5 0 002.25 6v12a1.5 1.5 0 001.5 1.5zm10.5-11.25h.008v.008h-.008V8.25zm.375 0a.375.375 0 11-.75 0 .375.375 0 01.75 0z" />
                </svg>
              </div>
              <h2 class="text-xl font-semibold text-theme-primary mb-2"><%= gettext("Noch keine Alben") %></h2>
              <p class="text-theme-muted mb-6"><%= gettext("Erstelle dein erstes Album, um loszulegen!") %></p>
              <a
                href="/"
                class="px-6 py-3 bg-gradient-to-r from-indigo-500 to-violet-500 text-theme-primary font-semibold rounded-xl hover:shadow-lg transition-all"
              >
                <%= gettext("Album erstellen") %>
              </a>
            </div>
          <% else %>
            <div class="space-y-3">
              <%= for %{album: album, photo_count: photo_count, total_size: total_size} <- @albums do %>
                <div class="group relative p-5 rounded-2xl bg-surface hover:bg-surface-hover border border-theme hover:border-theme transition-all">
                  <%= if @confirm_delete == album.id do %>
                    <!-- Delete Confirmation -->
                    <div class="flex items-center justify-between">
                      <div class="flex items-center gap-4">
                        <div class="w-10 h-10 rounded-xl bg-red-500/20 flex items-center justify-center">
                          <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5 text-red-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                            <path stroke-linecap="round" stroke-linejoin="round" d="M12 9v3.75m-9.303 3.376c-.866 1.5.217 3.374 1.948 3.374h14.71c1.73 0 2.813-1.874 1.948-3.374L13.949 3.378c-.866-1.5-3.032-1.5-3.898 0L2.697 16.126zM12 15.75h.007v.008H12v-.008z" />
                          </svg>
                        </div>
                        <div>
                          <p class="text-theme-primary font-medium"><%= gettext("Dieses Album löschen?") %></p>
                          <p class="text-sm text-theme-muted"><%= gettext("Dies löscht dauerhaft %{count} Fotos (%{size})", count: photo_count, size: format_file_size(total_size)) %></p>
                        </div>
                      </div>
                      <div class="flex items-center gap-2">
                        <button
                          phx-click="cancel_delete"
                          class="px-4 py-2 text-sm font-medium text-theme-secondary hover:text-theme-primary bg-surface hover:bg-surface-hover rounded-lg transition-colors"
                        >
                          <%= gettext("Abbrechen") %>
                        </button>
                        <button
                          phx-click="delete_album"
                          phx-value-id={album.id}
                          class="px-4 py-2 text-sm font-medium text-theme-primary bg-red-500 hover:bg-red-600 rounded-lg transition-colors"
                        >
                          <%= gettext("Löschen") %>
                        </button>
                      </div>
                    </div>
                  <% else %>
                    <!-- Album Row -->
                    <div class="flex items-center justify-between gap-4">
                      <a href={~p"/album/#{album.slug}"} class="flex-1 min-w-0 flex items-center gap-4 hover:opacity-80 transition-opacity">
                        <div class="w-10 h-10 rounded-xl bg-gradient-to-br from-indigo-500/20 to-violet-500/20 flex items-center justify-center flex-shrink-0">
                          <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5 text-indigo-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                            <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 15.75l5.159-5.159a2.25 2.25 0 013.182 0l5.159 5.159m-1.5-1.5l1.409-1.409a2.25 2.25 0 013.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 001.5-1.5V6a1.5 1.5 0 00-1.5-1.5H3.75A1.5 1.5 0 002.25 6v12a1.5 1.5 0 001.5 1.5zm10.5-11.25h.008v.008h-.008V8.25zm.375 0a.375.375 0 11-.75 0 .375.375 0 01.75 0z" />
                          </svg>
                        </div>
                        <div class="min-w-0">
                          <div class="flex items-center gap-2">
                            <p class="text-theme-primary font-medium truncate"><%= album.slug %></p>
                            <%= if album.password_hash do %>
                              <span class="flex-shrink-0 px-2 py-0.5 text-xs font-medium text-amber-400 bg-amber-500/10 rounded-md">
                                🔒 <%= gettext("Geschützt") %>
                              </span>
                            <% end %>
                          </div>
                          <div class="flex items-center gap-3 text-sm text-theme-muted">
                            <span><%= ngettext("%{count} Foto", "%{count} Fotos", photo_count, count: photo_count) %></span>
                            <span>•</span>
                            <span><%= format_file_size(total_size) %></span>
                            <span>•</span>
                            <span><%= format_relative_time(album.inserted_at) %></span>
                          </div>
                        </div>
                      </a>

                      <div class="flex items-center gap-2 opacity-0 group-hover:opacity-100 transition-opacity">
                        <!-- Copy Link Button -->
                        <button
                          phx-click="copy_link"
                          phx-hook="CopyToClipboard"
                          id={"copy-link-#{album.id}"}
                          data-clipboard-text={url(~p"/album/#{album.slug}")}
                          class="p-2 rounded-lg bg-surface hover:bg-surface-hover text-theme-muted hover:text-theme-primary transition-colors"
                          title={gettext("Link kopieren")}
                        >
                          <svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                            <path stroke-linecap="round" stroke-linejoin="round" d="M13.19 8.688a4.5 4.5 0 011.242 7.244l-4.5 4.5a4.5 4.5 0 01-6.364-6.364l1.757-1.757m13.35-.622l1.757-1.757a4.5 4.5 0 00-6.364-6.364l-4.5 4.5a4.5 4.5 0 001.242 7.244" />
                          </svg>
                        </button>

                        <!-- Open in new tab -->
                        <a
                          href={~p"/album/#{album.slug}"}
                          target="_blank"
                          class="p-2 rounded-lg bg-surface hover:bg-surface-hover text-theme-muted hover:text-theme-primary transition-colors"
                          title={gettext("Album öffnen")}
                        >
                          <svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                            <path stroke-linecap="round" stroke-linejoin="round" d="M13.5 6H5.25A2.25 2.25 0 003 8.25v10.5A2.25 2.25 0 005.25 21h10.5A2.25 2.25 0 0018 18.75V10.5m-10.5 6L21 3m0 0h-5.25M21 3v5.25" />
                          </svg>
                        </a>

                        <!-- Delete Button -->
                        <button
                          phx-click="confirm_delete"
                          phx-value-id={album.id}
                          class="p-2 rounded-lg bg-surface hover:bg-red-500/20 text-theme-muted hover:text-red-400 transition-colors"
                          title={gettext("Album löschen")}
                        >
                          <svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                            <path stroke-linecap="round" stroke-linejoin="round" d="M14.74 9l-.346 9m-4.788 0L9.26 9m9.968-3.21c.342.052.682.107 1.022.166m-1.022-.165L18.16 19.673a2.25 2.25 0 01-2.244 2.077H8.084a2.25 2.25 0 01-2.244-2.077L4.772 5.79m14.456 0a48.108 48.108 0 00-3.478-.397m-12 .562c.34-.059.68-.114 1.022-.165m0 0a48.11 48.11 0 013.478-.397m7.5 0v-.916c0-1.18-.91-2.164-2.09-2.201a51.964 51.964 0 00-3.32 0c-1.18.037-2.09 1.022-2.09 2.201v.916m7.5 0a48.667 48.667 0 00-7.5 0" />
                          </svg>
                        </button>
                      </div>
                    </div>
                  <% end %>
                </div>
              <% end %>
            </div>
            <% end %>
          <% end %>
          
          <%= if @active_tab == :files do %>
            <!-- Files List with Sync Status -->
            <%= if length(@photos_with_sync) == 0 do %>
              <div class="flex flex-col items-center justify-center py-20 text-center">
                <div class="w-20 h-20 mb-6 rounded-2xl bg-surface flex items-center justify-center">
                  <svg xmlns="http://www.w3.org/2000/svg" class="w-10 h-10 text-theme-muted" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M19.5 14.25v-2.625a3.375 3.375 0 00-3.375-3.375h-1.5A1.125 1.125 0 0113.5 7.125v-1.5a3.375 3.375 0 00-3.375-3.375H8.25m2.25 0H5.625c-.621 0-1.125.504-1.125 1.125v17.25c0 .621.504 1.125 1.125 1.125h12.75c.621 0 1.125-.504 1.125-1.125V11.25a9 9 0 00-9-9z" />
                  </svg>
                </div>
                <h2 class="text-xl font-semibold text-theme-primary mb-2"><%= gettext("Noch keine Dateien") %></h2>
                <p class="text-theme-muted"><%= gettext("Lade einige Fotos hoch, um sie hier zu sehen.") %></p>
              </div>
            <% else %>
              <div class="overflow-hidden rounded-2xl border border-theme">
                <table class="w-full">
                  <thead class="bg-surface">
                    <tr>
                      <th class="px-6 py-4 text-left text-xs font-semibold text-theme-muted uppercase tracking-wider"><%= gettext("Datei") %></th>
                      <th class="px-6 py-4 text-left text-xs font-semibold text-theme-muted uppercase tracking-wider"><%= gettext("Album") %></th>
                      <th class="px-6 py-4 text-left text-xs font-semibold text-theme-muted uppercase tracking-wider"><%= gettext("Größe") %></th>
                      <th class="px-6 py-4 text-left text-xs font-semibold text-theme-muted uppercase tracking-wider"><%= gettext("Sync-Status") %></th>
                      <th class="px-6 py-4 text-left text-xs font-semibold text-theme-muted uppercase tracking-wider"><%= gettext("Synchronisiert") %></th>
                      <th class="px-6 py-4 text-right text-xs font-semibold text-theme-muted uppercase tracking-wider"><%= gettext("Aktionen") %></th>
                    </tr>
                  </thead>
                  <tbody class="divide-y divide-white/5">
                    <%= for photo <- @photos_with_sync do %>
                      <% {label, classes} = sync_status_badge(photo.storage_type) %>
                      <tr class="hover:bg-surface transition-colors">
                        <td class="px-6 py-4">
                          <div class="flex items-center gap-3">
                            <div class="w-10 h-10 rounded-lg bg-gradient-to-br from-slate-700 to-slate-800 flex items-center justify-center overflow-hidden flex-shrink-0">
                              <img
                                src={~p"/photos/#{photo.uuid}/thumb"}
                                alt={photo.original_filename}
                                class="w-full h-full object-cover"
                                loading="lazy"
                              />
                            </div>
                            <div class="min-w-0">
                              <p class="text-sm text-theme-primary font-medium truncate max-w-[200px]" title={photo.original_filename}>
                                <%= photo.original_filename %>
                              </p>
                              <p class="text-xs text-theme-muted font-mono truncate"><%= String.slice(photo.uuid, 0..7) %>...</p>
                            </div>
                          </div>
                        </td>
                        <td class="px-6 py-4">
                          <%= if photo.album do %>
                            <a href={~p"/album/#{photo.album.slug}"} class="text-sm text-indigo-400 hover:text-indigo-300 transition-colors">
                              <%= photo.album.slug %>
                            </a>
                          <% else %>
                            <span class="text-sm text-theme-muted">—</span>
                          <% end %>
                        </td>
                        <td class="px-6 py-4">
                          <span class="text-sm text-theme-secondary"><%= format_file_size(photo.file_size) %></span>
                        </td>
                        <td class="px-6 py-4">
                          <span class={"inline-flex items-center px-2.5 py-1 text-xs font-medium rounded-full border #{classes}"}>
                            <%= label %>
                          </span>
                        </td>
                        <td class="px-6 py-4">
                          <%= if photo.synced_at do %>
                            <span class="text-sm text-theme-muted" title={format_date(photo.synced_at)}>
                              <%= format_relative_time(photo.synced_at) %>
                            </span>
                          <% else %>
                            <span class="text-sm text-theme-muted">—</span>
                          <% end %>
                        </td>
                        <td class="px-6 py-4 text-right">
                          <%= if @confirm_delete_photo == photo.uuid do %>
                            <div class="flex items-center justify-end gap-2">
                              <button
                                phx-click="cancel_delete_photo"
                                class="px-3 py-1.5 text-xs font-medium text-theme-secondary hover:text-theme-primary bg-surface hover:bg-surface-hover rounded-lg transition-colors"
                              >
                                <%= gettext("Abbrechen") %>
                              </button>
                              <button
                                phx-click="delete_photo"
                                phx-value-uuid={photo.uuid}
                                class="px-3 py-1.5 text-xs font-medium text-theme-primary bg-red-500 hover:bg-red-600 rounded-lg transition-colors"
                              >
                                <%= gettext("Löschen") %>
                              </button>
                            </div>
                          <% else %>
                            <button
                              phx-click="confirm_delete_photo"
                              phx-value-uuid={photo.uuid}
                              class="p-2 rounded-lg bg-surface hover:bg-red-500/20 text-theme-muted hover:text-red-400 transition-colors"
                              title={gettext("Foto löschen")}
                            >
                              <svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                                <path stroke-linecap="round" stroke-linejoin="round" d="M14.74 9l-.346 9m-4.788 0L9.26 9m9.968-3.21c.342.052.682.107 1.022.166m-1.022-.165L18.16 19.673a2.25 2.25 0 01-2.244 2.077H8.084a2.25 2.25 0 01-2.244-2.077L4.772 5.79m14.456 0a48.108 48.108 0 00-3.478-.397m-12 .562c.34-.059.68-.114 1.022-.165m0 0a48.11 48.11 0 013.478-.397m7.5 0v-.916c0-1.18-.91-2.164-2.09-2.201a51.964 51.964 0 00-3.32 0c-1.18.037-2.09 1.022-2.09 2.201v.916m7.5 0a48.667 48.667 0 00-7.5 0" />
                              </svg>
                            </button>
                          <% end %>
                        </td>
                      </tr>
                    <% end %>
                  </tbody>
                </table>
              </div>
            <% end %>
          <% end %>
          
          <%= if @active_tab == :theme do %>
            <!-- Theme Settings -->
            <div class="space-y-6">
              <!-- Theme Selection -->
              <div class="p-6 rounded-2xl bg-gradient-to-br from-indigo-500/10 to-indigo-500/5 border border-indigo-500/20">
                <h2 class="text-lg font-semibold text-theme-primary mb-4"><%= gettext("Theme-Einstellungen") %></h2>
                <p class="text-sm text-theme-muted mb-6"><%= gettext("Wähle ein Theme für die gesamte Anwendung. Die Einstellung wird in deiner Session gespeichert.") %></p>

                <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                  <.theme_card theme={:dark} current_theme={@theme} colors={@colors} phx-click="toggle_theme" />
                  <.theme_card theme={:creme} current_theme={@theme} colors={@colors} phx-click="toggle_theme" />
                </div>

                <div class="mt-6 p-4 rounded-xl bg-surface border border-theme">
                  <div class="flex items-start gap-3">
                    <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5 text-theme-muted flex-shrink-0 mt-0.5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                      <path stroke-linecap="round" stroke-linejoin="round" d="M11.25 11.25l.041-.02a.75.75 0 011.063.852l-.708 2.836a.75.75 0 001.063.853l.041-.021M21 12a9 9 0 11-18 0 9 9 0 0118 0zm-9-3.75h.008v.008H12V8.25z" />
                    </svg>
                    <div>
                      <p class="text-sm text-theme-secondary font-medium mb-1"><%= gettext("Hinweis") %></p>
                      <p class="text-sm text-theme-muted"><%= gettext("Die Theme-Einstellung wird in deiner Browser-Session gespeichert und bleibt erhalten, bis du den Browser schließt oder dich abmeldest.") %></p>
                    </div>
                  </div>
                </div>
              </div>

              <!-- Theme Colors Overview -->
              <div class="p-6 rounded-2xl" style={"background: linear-gradient(to bottom right, #{@colors.brand_primary}1a, #{@colors.brand_primary}0d); border: 1px solid #{@colors.brand_primary}33;"}>
                <div class="flex items-center justify-between mb-4">
                  <div>
                    <h2 class="text-lg font-semibold text-theme-primary"><%= gettext("Theme-Farben") %></h2>
                    <p class="text-sm text-theme-muted mt-1"><%= gettext("Alle konfigurierbaren Farben des aktuellen Themes.") %></p>
                    <p class="text-xs text-theme-muted mt-1"><%= gettext("Änderungen werden automatisch gespeichert.") %></p>
                  </div>
                  <button
                    phx-click="reset_colors"
                    class="px-4 py-2 rounded-lg bg-red-500/20 hover:bg-red-500/30 border border-red-500/30 text-red-400 text-sm font-medium transition-all flex items-center gap-2"
                    title={gettext("Alle Farben auf Standard zurücksetzen")}
                  >
                    <svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                      <path stroke-linecap="round" stroke-linejoin="round" d="M16.023 9.348h4.992v-.001M2.985 19.644v-4.992m0 0h4.992m-4.993 0l3.181 3.183a8.25 8.25 0 0013.803-3.7M4.031 9.865a8.25 8.25 0 0113.803-3.7l3.181 3.182m0-4.991v4.99" />
                    </svg>
                    <%= gettext("Zurücksetzen") %>
                  </button>
                </div>

                <div class="space-y-6">
                  <!-- Background Colors -->
                  <.color_section title={gettext("Hintergrundfarben")}>
                    <:icon><svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M9 4.5v15m6-15v15m-10.875 0h15.75c.621 0 1.125-.504 1.125-1.125V5.625c0-.621-.504-1.125-1.125-1.125H4.125C3.504 4.5 3 5.004 3 5.625v12.75c0 .621.504 1.125 1.125 1.125z" /></svg></:icon>
                    <.color_picker colors={@colors} color_key={:bg_primary} label={gettext("Primär")} var_name="--bg-primary" />
                    <.color_picker colors={@colors} color_key={:bg_secondary} label={gettext("Sekundär")} var_name="--bg-secondary" />
                    <.color_picker colors={@colors} color_key={:bg_tertiary} label={gettext("Tertiär")} var_name="--bg-tertiary" />
                  </.color_section>

                  <!-- Text Colors -->
                  <.color_section title={gettext("Textfarben")}>
                    <:icon><svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M3.75 6.75h16.5M3.75 12h16.5m-16.5 5.25H12" /></svg></:icon>
                    <.color_picker colors={@colors} color_key={:text_primary} label={gettext("Primär")} var_name="--text-primary" preview_type={:text} />
                    <.color_picker colors={@colors} color_key={:text_secondary} label={gettext("Sekundär")} var_name="--text-secondary" preview_type={:text} />
                    <.color_picker colors={@colors} color_key={:text_muted} label={gettext("Gedämpft")} var_name="--text-muted" preview_type={:text} />
                  </.color_section>

                  <!-- Accent Colors -->
                  <div>
                    <h3 class="text-sm font-semibold text-theme-primary mb-3 flex items-center gap-2">
                      <svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M9.813 15.904L9 18.75l-.813-2.846a4.5 4.5 0 00-3.09-3.09L2.25 12l2.846-.813a4.5 4.5 0 003.09-3.09L9 5.25l.813 2.846a4.5 4.5 0 003.09 3.09L15.75 12l-2.846.813a4.5 4.5 0 00-3.09 3.09zM18.259 8.715L18 9.75l-.259-1.035a3.375 3.375 0 00-2.455-2.456L14.25 6l1.036-.259a3.375 3.375 0 002.455-2.456L18 2.25l.259 1.035a3.375 3.375 0 002.456 2.456L21.75 6l-1.035.259a3.375 3.375 0 00-2.456 2.456zM16.894 20.567L16.5 21.75l-.394-1.183a2.25 2.25 0 00-1.423-1.423L13.5 18.75l1.183-.394a2.25 2.25 0 001.423-1.423l.394-1.183.394 1.183a2.25 2.25 0 001.423 1.423l1.183.394-1.183.394a2.25 2.25 0 00-1.423 1.423z" /></svg>
                      <%= gettext("Akzentfarben") %>
                    </h3>
                    <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                      <.color_picker colors={@colors} color_key={:accent_primary} label={gettext("Primär")} var_name="--accent-primary" />
                      <.color_picker colors={@colors} color_key={:accent_secondary} label={gettext("Sekundär")} var_name="--accent-secondary" />
                    </div>
                  </div>

                  <!-- Brand Colors -->
                  <.color_section title={gettext("Markenfarben")}>
                    <:icon><svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M9.53 16.122a3 3 0 00-5.78 1.128 2.25 2.25 0 01-2.4 2.245 4.5 4.5 0 008.4-2.245c0-.399-.078-.78-.22-1.128zm0 0a15.998 15.998 0 003.388-1.62m-5.043-.025a15.994 15.994 0 011.622-3.395m3.42 3.42a15.995 15.995 0 004.764-4.648l3.876-5.814a1.151 1.151 0 00-1.597-1.597L14.146 6.32a15.996 15.996 0 00-4.649 4.764m3.42 3.42a6.776 6.776 0 00-3.42-3.42" /></svg></:icon>
                    <.color_picker colors={@colors} color_key={:brand_primary} label={gettext("Primär")} var_name="--brand-primary" />
                    <.color_picker colors={@colors} color_key={:brand_secondary} label={gettext("Sekundär")} var_name="--brand-secondary" />
                  </.color_section>

                  <!-- Card Accent Colors -->
                  <.color_section title={gettext("Karten-Akzentfarben")}>
                    <:icon><svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M3.75 6A2.25 2.25 0 016 3.75h2.25A2.25 2.25 0 0110.5 6v2.25a2.25 2.25 0 01-2.25 2.25H6a2.25 2.25 0 01-2.25-2.25V6zM3.75 15.75A2.25 2.25 0 016 13.5h2.25a2.25 2.25 0 012.25 2.25V18a2.25 2.25 0 01-2.25 2.25H6A2.25 2.25 0 013.75 18v-2.25zM13.5 6a2.25 2.25 0 012.25-2.25H18A2.25 2.25 0 0120.25 6v2.25A2.25 2.25 0 0118 10.5h-2.25a2.25 2.25 0 01-2.25-2.25V6zM13.5 15.75a2.25 2.25 0 012.25-2.25H18a2.25 2.25 0 012.25 2.25V18A2.25 2.25 0 0118 20.25h-2.25A2.25 2.25 0 0113.5 18v-2.25z" /></svg></:icon>
                    <.color_picker colors={@colors} color_key={:card_accent_1} label={gettext("Karte 1")} var_name="--card-accent-1" />
                    <.color_picker colors={@colors} color_key={:card_accent_2} label={gettext("Karte 2")} var_name="--card-accent-2" />
                    <.color_picker colors={@colors} color_key={:card_accent_3} label={gettext("Karte 3")} var_name="--card-accent-3" />
                  </.color_section>
                </div>
              </div>
            </div>
          <% end %>
        </main>
      </div>
    </div>
    """
  end
end
