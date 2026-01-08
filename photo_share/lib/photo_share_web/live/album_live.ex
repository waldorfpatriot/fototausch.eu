defmodule PhotoShareWeb.AlbumLive do
  @moduledoc """
  LiveView for viewing and uploading photos to an album.
  """

  use PhotoShareWeb, :live_view

  require Logger

  alias PhotoShare.Albums
  alias PhotoShare.Albums.{Album, Photo}
  alias PhotoShare.Media.ContentType
  alias PhotoShareWeb.Theme.Colors
  alias PhotoShareWeb.Live.ThemeHandler

  # Upload configuration
  @max_entries 50
  @max_file_size 200 * 1024 * 1024  # 200MB

  @impl true
  def mount(%{"slug" => slug}, session, socket) do
    with {:ok, album} <- fetch_album(slug),
         :ok <- check_not_expired(album) do
      mount_album(album, session, socket)
    else
      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("Album nicht gefunden"))
         |> push_navigate(to: ~p"/")}

      {:error, :expired} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("Dieses Album ist abgelaufen"))
         |> push_navigate(to: ~p"/")}
    end
  end

  @spec fetch_album(String.t()) :: {:ok, Album.t()} | {:error, :not_found}
  defp fetch_album(slug) do
    case Albums.get_album_by_slug(slug) do
      nil -> {:error, :not_found}
      album -> {:ok, album}
    end
  end

  @spec check_not_expired(Album.t()) :: :ok | {:error, :expired}
  defp check_not_expired(album) do
    if Album.expired?(album), do: {:error, :expired}, else: :ok
  end

  # Pattern matching for authentication check instead of nested if/else
  @spec mount_album(Album.t(), map(), Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  defp mount_album(album, session, socket) do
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

    socket = socket
      |> assign(:theme, theme)
      |> assign(:colors, colors)

    case {Album.password_protected?(album), authenticated?(album, session)} do
      {true, false} ->
        {:ok, push_navigate(socket, to: ~p"/album/#{album.slug}/auth")}

      _ ->
        setup_album(album, socket)
    end
  end

  @spec authenticated?(Album.t(), map()) :: boolean()
  defp authenticated?(album, session) do
    authenticated_slugs = Map.get(session, "authenticated_albums", [])
    album.slug in authenticated_slugs
  end

  @spec setup_album(Album.t(), Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  defp setup_album(album, socket) do
    photos = Albums.list_photos(album.id)
    uploaders = Albums.list_uploaders(album.id)

    socket =
      socket
      |> assign(:page_title, format_album_name(album.slug))
      |> assign(:album, album)
      |> assign(:photos, photos)
      |> assign(:filtered_photos, photos)
      |> assign(:uploaders, uploaders)
      |> assign(:uploader_name, "")
      |> assign(:current_uploader_id, nil)
      |> assign(:filter_uploader_id, nil)
      |> assign(:sort_by, :upload_date)
      |> assign(:sort_direction, :desc)
      |> assign(:show_upload_modal, false)
      |> assign(:show_download_modal, false)
      |> assign(:show_quality_reminder, false)
      |> assign(:show_lightbox, false)
      |> assign(:lightbox_photo, nil)
      |> assign(:uploading, false)
      |> assign(:upload_progress, 0)
      |> assign(:selection_mode, false)
      |> assign(:selected_photos, MapSet.new())
      |> allow_upload(:photos,
          accept: ~w(.jpg .jpeg .png .gif .webp .heic .heif image/jpeg image/png image/gif image/webp image/heic image/heif),
          max_entries: @max_entries,
          max_file_size: @max_file_size,
          chunk_timeout: 60_000,
          auto_upload: false,
          progress: &handle_progress/3,
          external: &presign_upload/2
        )

    if connected?(socket) do
      # Subscribe to album updates for real-time sync
      Phoenix.PubSub.subscribe(PhotoShare.PubSub, "album:#{album.id}")
    end

    {:ok, socket}
  end

  # Handle upload progress - track which file is currently uploading
  defp handle_progress(:photos, entry, socket) do
    if entry.done? do
      Logger.debug("Upload complete: #{entry.client_name}")
      # Notify JavaScript that this entry finished uploading
      {:noreply, push_event(socket, "entry_uploaded", %{ref: entry.ref, name: entry.client_name})}
    else
      Logger.debug("Upload progress: #{entry.client_name} - #{entry.progress}%")
      {:noreply, socket}
    end
  end

  # Generate presigned upload URL for external upload
  # This allows JavaScript to control when each file is uploaded (sequential upload)
  defp presign_upload(entry, socket) do
    album = socket.assigns.album
    uploader_name = socket.assigns.uploader_name

    # Generate a unique upload key for this file
    upload_key = Ecto.UUID.generate()
    extension = ContentType.extension(entry.client_type)

    # The upload URL that JavaScript will POST to
    upload_url = "/api/upload/#{album.slug}"

    # Metadata to pass to the JavaScript uploader
    meta = %{
      uploader: "SequentialUploader",
      key: upload_key,
      extension: extension,
      album_id: album.id,
      uploader_name: uploader_name,
      url: upload_url
    }

    {:ok, meta, socket}
  end

  @impl true
  def handle_event("open_upload_modal", _params, socket) do
    # Skip quality reminder if we have a cached uploader name
    if socket.assigns[:cached_uploader_name] do
      socket =
        socket
        |> assign(:uploader_name, socket.assigns.cached_uploader_name)
        |> assign(:show_upload_modal, true)
      {:noreply, socket}
    else
      {:noreply, assign(socket, :show_quality_reminder, true)}
    end
  end

  @impl true
  def handle_event("load_cached_uploader", %{"name" => name}, socket) do
    {:noreply, assign(socket, :cached_uploader_name, name)}
  end

  @impl true
  def handle_event("update_uploader_name", %{"uploader_name" => name}, socket) do
    {:noreply, assign(socket, :uploader_name, name)}
  end

  @impl true
  def handle_event("confirm_quality_reminder", params, socket) do
    name = params["uploader_name"] || ""
    remember = params["remember_me"] == "true"

    socket =
      socket
      |> assign(:uploader_name, name)
      |> assign(:show_quality_reminder, false)
      |> assign(:show_upload_modal, true)

    # Cache the name if checkbox is checked and name is provided
    socket =
      if remember && String.trim(name) != "" do
        socket
        |> assign(:cached_uploader_name, name)
        |> push_event("cache_uploader_name", %{name: name})
      else
        socket
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event("close_upload_modal", _params, socket) do
    {:noreply,
     socket
     |> assign(:show_upload_modal, false)
     |> assign(:show_quality_reminder, false)}
  end

  @impl true
  def handle_event("validate", _params, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_event("cancel-upload", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :photos, ref)}
  end

  @impl true
  def handle_event("save_photos", _params, socket) do
    album = socket.assigns.album
    uploader_name = socket.assigns.uploader_name

    # With external uploads, files are already uploaded by UploadController
    # Just consume entries to mark them complete and count successful uploads
    upload_results =
      consume_uploaded_entries(socket, :photos, fn _meta, entry ->
        # Files were already uploaded externally - just return the entry info
        {:ok, entry.client_name}
      end)

    success_count = length(upload_results)

    # Get or update current uploader for download filtering
    uploader = case Albums.get_or_create_uploader(album.id, uploader_name) do
      {:ok, u} -> u
      _ -> nil
    end

    # Refresh photos list (photos were created by UploadController)
    photos = Albums.list_photos(album.id)
    uploaders = Albums.list_uploaders(album.id)
    filtered = apply_filters(photos, socket.assigns.filter_uploader_id, socket.assigns.sort_by, socket.assigns.sort_direction)

    flash_message = ngettext(
      "%{count} Foto erfolgreich hochgeladen!",
      "%{count} Fotos erfolgreich hochgeladen!",
      success_count,
      count: success_count
    )

    {:noreply,
     socket
     |> assign(:photos, photos)
     |> assign(:uploaders, uploaders)
     |> assign(:filtered_photos, filtered)
     |> assign(:current_uploader_id, uploader && uploader.id)
     |> assign(:show_upload_modal, false)
     |> put_flash(:info, flash_message)}
  end

  @impl true
  def handle_event("open_download_modal", _params, socket) do
    {:noreply, assign(socket, :show_download_modal, true)}
  end

  @impl true
  def handle_event("close_download_modal", _params, socket) do
    {:noreply, assign(socket, :show_download_modal, false)}
  end

  @impl true
  def handle_event("open_lightbox", %{"uuid" => uuid}, socket) do
    photo = Enum.find(socket.assigns.photos, &(&1.uuid == uuid))
    {:noreply,
     socket
     |> assign(:show_lightbox, true)
     |> assign(:lightbox_photo, photo)}
  end

  @impl true
  def handle_event("close_lightbox", _params, socket) do
    {:noreply,
     socket
     |> assign(:show_lightbox, false)
     |> assign(:lightbox_photo, nil)}
  end

  @impl true
  def handle_event("next_photo", _params, socket) do
    navigate_photo(socket, 1)
  end

  @impl true
  def handle_event("prev_photo", _params, socket) do
    navigate_photo(socket, -1)
  end

  @impl true
  def handle_event("copy_link", _params, socket) do
    {:noreply, put_flash(socket, :info, gettext("Link in die Zwischenablage kopiert!"))}
  end

  @impl true
  def handle_event("filter_by_uploader", %{"id" => id_str}, socket) do
    filter_id = if id_str == "", do: nil, else: String.to_integer(id_str)

    # Toggle filter off if clicking same uploader
    filter_id =
      if filter_id == socket.assigns.filter_uploader_id, do: nil, else: filter_id

    filtered = apply_filters(socket.assigns.photos, filter_id, socket.assigns.sort_by, socket.assigns.sort_direction)

    {:noreply,
     socket
     |> assign(:filter_uploader_id, filter_id)
     |> assign(:filtered_photos, filtered)}
  end

  @impl true
  def handle_event("sort_photos", %{"sort" => sort_by}, socket) do
    sort_by = String.to_existing_atom(sort_by)
    filtered = apply_filters(socket.assigns.photos, socket.assigns.filter_uploader_id, sort_by, socket.assigns.sort_direction)

    {:noreply,
     socket
     |> assign(:sort_by, sort_by)
     |> assign(:filtered_photos, filtered)}
  end

  @impl true
  def handle_event("toggle_sort_direction", _params, socket) do
    new_direction = if socket.assigns.sort_direction == :desc, do: :asc, else: :desc
    filtered = apply_filters(socket.assigns.photos, socket.assigns.filter_uploader_id, socket.assigns.sort_by, new_direction)

    {:noreply,
     socket
     |> assign(:sort_direction, new_direction)
     |> assign(:filtered_photos, filtered)}
  end

  # Push Notification Events
  @impl true
  def handle_event("push_subscribed", _params, socket) do
    {:noreply, put_flash(socket, :info, gettext("Du wirst benachrichtigt, wenn neue Fotos hinzugefügt werden!"))}
  end

  @impl true
  def handle_event("push_unsubscribed", _params, socket) do
    {:noreply, put_flash(socket, :info, gettext("Benachrichtigungen deaktiviert"))}
  end

  @impl true
  def handle_event("push_error", %{"error" => error}, socket) do
    {:noreply, put_flash(socket, :error, error)}
  end

  @impl true
  def handle_event("push_status_checked", _params, socket) do
    # No-op, status is managed client-side
    {:noreply, socket}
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
  def handle_event("toggle_selection_mode", _params, socket) do
    new_mode = !socket.assigns.selection_mode
    {:noreply,
     socket
     |> assign(:selection_mode, new_mode)
     |> assign(:selected_photos, if(new_mode, do: MapSet.new(), else: MapSet.new()))}
  end

  @impl true
  def handle_event("toggle_photo_selection", %{"uuid" => uuid}, socket) do
    selected = socket.assigns.selected_photos

    new_selected =
      if MapSet.member?(selected, uuid) do
        MapSet.delete(selected, uuid)
      else
        MapSet.put(selected, uuid)
      end

    {:noreply, assign(socket, :selected_photos, new_selected)}
  end

  @impl true
  def handle_event("select_all_photos", _params, socket) do
    uuids = Enum.map(socket.assigns.filtered_photos, & &1.uuid) |> MapSet.new()
    {:noreply, assign(socket, :selected_photos, uuids)}
  end

  @impl true
  def handle_event("deselect_all_photos", _params, socket) do
    {:noreply, assign(socket, :selected_photos, MapSet.new())}
  end

  # ===========================================================================
  # handle_info callbacks
  # ===========================================================================

  @impl true
  def handle_info(:photos_updated, socket) do
    photos = Albums.list_photos(socket.assigns.album.id)
    uploaders = Albums.list_uploaders(socket.assigns.album.id)
    filtered = apply_filters(photos, socket.assigns.filter_uploader_id, socket.assigns.sort_by, socket.assigns.sort_direction)
    {:noreply, assign(socket, photos: photos, uploaders: uploaders, filtered_photos: filtered)}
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
    Logger.debug("[AlbumLive] Received theme_changed: #{new_theme}")
    colors = Colors.get_colors(nil, new_theme)

    {:noreply,
     socket
     |> assign(:theme, new_theme)
     |> assign(:colors, colors)
     |> Phoenix.LiveView.push_event("theme_changed", %{theme: to_string(new_theme)})}
  end

  # ===========================================================================
  # Private Helpers
  # ===========================================================================

  @spec navigate_photo(Phoenix.LiveView.Socket.t(), integer()) :: {:noreply, Phoenix.LiveView.Socket.t()}
  defp navigate_photo(socket, direction) do
    photos = socket.assigns.filtered_photos
    current = socket.assigns.lightbox_photo
    current_index = Enum.find_index(photos, &(&1.uuid == current.uuid))
    new_index = rem(current_index + direction + length(photos), length(photos))
    new_photo = Enum.at(photos, new_index)
    {:noreply, assign(socket, :lightbox_photo, new_photo)}
  end

  @spec apply_filters([Photo.t()], integer() | nil, atom(), atom()) :: [Photo.t()]
  defp apply_filters(photos, filter_uploader_id, sort_by, sort_direction) do
    photos
    |> filter_by_uploader(filter_uploader_id)
    |> sort_photos(sort_by, sort_direction)
  end

  defp filter_by_uploader(photos, nil), do: photos
  defp filter_by_uploader(photos, uploader_id) do
    Enum.filter(photos, &(&1.uploader_id == uploader_id))
  end

  defp sort_photos(photos, :upload_date, direction) do
    Enum.sort_by(photos, & &1.inserted_at, {direction, DateTime})
  end

  defp sort_photos(photos, :creation_date, direction) do
    Enum.sort_by(photos, fn photo ->
      photo.taken_at || photo.inserted_at
    end, {direction, DateTime})
  end

  defp sort_photos(photos, :name, direction) do
    sorter = if direction == :asc, do: :asc, else: :desc
    Enum.sort_by(photos, & &1.original_filename, sorter)
  end

  @spec upload_error_to_string(atom()) :: String.t()
  defp upload_error_to_string(:too_large), do: gettext("Datei zu groß (max. 200MB)")
  defp upload_error_to_string(:not_accepted), do: gettext("Ungültiger Dateityp")
  defp upload_error_to_string(:too_many_files), do: gettext("Zu viele Dateien")
  defp upload_error_to_string(:external_client_failure), do: gettext("Upload fehlgeschlagen")
  defp upload_error_to_string(_), do: gettext("Upload-Fehler – bitte erneut versuchen")

  @spec format_file_size(non_neg_integer()) :: String.t()
  defp format_file_size(bytes) when bytes < 1024, do: "#{bytes} B"
  defp format_file_size(bytes) when bytes < 1_048_576, do: "#{Float.round(bytes / 1024, 1)} KB"
  defp format_file_size(bytes), do: "#{Float.round(bytes / 1_048_576, 1)} MB"

  @spec total_size([Photo.t()]) :: String.t()
  defp total_size(photos) do
    photos
    |> Enum.map(& &1.file_size)
    |> Enum.sum()
    |> format_file_size()
  end

  @spec format_album_name(String.t()) :: String.t()
  defp format_album_name(slug) do
    slug
    |> String.split("-")
    |> Enum.map(&String.capitalize/1)
    |> Enum.join(" ")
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
    <div id="album-container" phx-hook="CacheUploaderName" class="min-h-screen bg-theme-primary">
      <!-- Header -->
      <header class="sticky top-0 z-40 backdrop-blur-xl bg-theme-secondary/80 border-b border-theme">
        <div class="max-w-7xl mx-auto px-4 py-4 flex items-center justify-between">
          <div class="flex items-center gap-4">
            <a href="/" class="flex items-center gap-2 text-theme-primary transition-colors" style={"--hover-color: #{@colors.brand_primary};"} onmouseover="this.style.color=this.style.getPropertyValue('--hover-color')" onmouseout="this.style.color=''">
              <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 15.75l5.159-5.159a2.25 2.25 0 013.182 0l5.159 5.159m-1.5-1.5l1.409-1.409a2.25 2.25 0 013.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 001.5-1.5V6a1.5 1.5 0 00-1.5-1.5H3.75A1.5 1.5 0 002.25 6v12a1.5 1.5 0 001.5 1.5zm10.5-11.25h.008v.008h-.008V8.25zm.375 0a.375.375 0 11-.75 0 .375.375 0 01.75 0z" />
              </svg>
            </a>
            <div class="hidden sm:block">
              <h1 class="text-lg font-semibold text-theme-primary"><%= format_album_name(@album.slug) %></h1>
            </div>
          </div>

          <div class="flex items-center gap-3">
            <!-- Copy Link Button -->
            <button
              phx-click="copy_link"
              phx-hook="CopyToClipboard"
              id="copy-link-btn"
              data-clipboard-text={url(~p"/album/#{@album.slug}")}
              class="p-2 rounded-lg bg-surface-hover hover:bg-surface-active text-theme-primary transition-colors"
              title={gettext("Link kopieren")}
            >
              <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                <path stroke-linecap="round" stroke-linejoin="round" d="M13.19 8.688a4.5 4.5 0 011.242 7.244l-4.5 4.5a4.5 4.5 0 01-6.364-6.364l1.757-1.757m13.35-.622l1.757-1.757a4.5 4.5 0 00-6.364-6.364l-4.5 4.5a4.5 4.5 0 001.242 7.244" />
              </svg>
            </button>

            <!-- Subscribe to Notifications Button -->
            <button
              phx-hook="PushSubscription"
              id="push-subscribe-btn"
              data-album-id={@album.id}
              data-subscribed="false"
              class="relative p-2 rounded-lg bg-surface-hover hover:bg-surface-active text-theme-primary transition-all"
              title={gettext("Benachrichtigungen abonnieren")}
            >
              <!-- Bell Icon -->
              <svg data-bell xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                <path stroke-linecap="round" stroke-linejoin="round" d="M14.857 17.082a23.848 23.848 0 005.454-1.31A8.967 8.967 0 0118 9.75v-.7V9A6 6 0 006 9v.75a8.967 8.967 0 01-2.312 6.022c1.733.64 3.56 1.085 5.455 1.31m5.714 0a24.255 24.255 0 01-5.714 0m5.714 0a3 3 0 11-5.714 0" />
              </svg>
              <!-- Check Badge (shown when subscribed) -->
              <div data-check class="hidden absolute -top-1 -right-1 w-4 h-4 bg-green-500 rounded-full flex items-center justify-center">
                <svg xmlns="http://www.w3.org/2000/svg" class="w-3 h-3 text-theme-primary" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="3">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M5 13l4 4L19 7" />
                </svg>
              </div>
            </button>

            <!-- Stats -->
            <div class="hidden sm:flex items-center gap-4 text-sm text-theme-muted">
              <span><%= ngettext("%{count} Foto", "%{count} Fotos", length(@photos), count: length(@photos)) %></span>
              <span><%= total_size(@photos) %></span>
            </div>

            <!-- Burger Menu -->
            <.burger_menu theme={@theme} />
          </div>
        </div>
      </header>

      <main class="max-w-7xl mx-auto px-4 py-8">
        <!-- Selection Mode Bar -->
        <%= if @selection_mode do %>
          <div class="mb-4 p-4 rounded-xl flex items-center justify-between" style={"background-color: #{@colors.brand_primary}20; border: 1px solid #{@colors.brand_primary}30;"}>
            <div class="flex items-center gap-4">
              <span class="text-theme-primary font-medium">
                <%= ngettext("%{count} Foto ausgewählt", "%{count} Fotos ausgewählt", MapSet.size(@selected_photos), count: MapSet.size(@selected_photos)) %>
              </span>
              <button
                phx-click="select_all_photos"
                class="text-sm transition-colors"
                style={"color: #{@colors.brand_primary}cc;"}
              >
                <%= gettext("Alle auswählen") %>
              </button>
              <button
                phx-click="deselect_all_photos"
                class="text-sm transition-colors"
                style={"color: #{@colors.brand_primary}cc;"}
              >
                <%= gettext("Alle abwählen") %>
              </button>
            </div>
            <div class="flex items-center gap-3">
              <%= if MapSet.size(@selected_photos) > 0 do %>
                <a
                  href={~p"/album/#{@album.slug}/download?uuids=#{Enum.join(MapSet.to_list(@selected_photos), ",")}"}
                  class="px-4 py-2 text-white font-medium rounded-lg hover:shadow-lg transition-all"
                  style={"background: linear-gradient(to right, #{@colors.brand_primary}, #{@colors.brand_secondary});"}
                >
                  <%= gettext("Ausgewählte herunterladen") %>
                </a>
              <% end %>
              <button
                phx-click="toggle_selection_mode"
                class="px-4 py-2 bg-surface-hover text-theme-primary rounded-lg hover:bg-surface-active transition-colors"
              >
                <%= gettext("Abbrechen") %>
              </button>
            </div>
          </div>
        <% end %>

        <!-- Filters and Sort Controls -->
        <div class="mb-6 flex flex-wrap items-center justify-between gap-4">
          <!-- Uploader Filters -->
          <div class="flex flex-wrap items-center gap-2">
            <%= if length(@uploaders) > 0 do %>
              <span class="text-sm text-theme-muted mr-1"><%= gettext("Filter:") %></span>
              <button
                phx-click="filter_by_uploader"
                phx-value-id=""
                class={"flex items-center gap-2 px-3 py-1.5 rounded-full transition-all cursor-pointer #{if @filter_uploader_id == nil, do: "ring-1", else: "bg-surface hover:bg-surface-hover"}"}
                style={if @filter_uploader_id == nil, do: "background-color: #{@colors.brand_primary}30; --tw-ring-color: #{@colors.brand_primary};", else: ""}
              >
                <span class="text-sm text-theme-secondary"><%= gettext("Alle") %></span>
              </button>
              <%= for uploader <- @uploaders do %>
                <button
                  phx-click="filter_by_uploader"
                  phx-value-id={uploader.id}
                  class={"flex items-center gap-2 px-3 py-1.5 rounded-full transition-all cursor-pointer #{if @filter_uploader_id == uploader.id, do: "ring-1", else: "bg-surface hover:bg-surface-hover"}"}
                  style={if @filter_uploader_id == uploader.id, do: "background-color: #{@colors.brand_primary}30; --tw-ring-color: #{@colors.brand_primary};", else: ""}
                >
                  <div class="w-3 h-3 rounded-full" style={"background-color: #{uploader.color}"}></div>
                  <span class="text-sm text-theme-secondary"><%= uploader.name %></span>
                </button>
              <% end %>
            <% end %>
          </div>

          <!-- Sort Options -->
          <div class="flex items-center gap-2">
            <span class="text-sm text-theme-muted"><%= gettext("Sortierung:") %></span>
            <div class="flex rounded-lg bg-surface p-0.5">
              <button
                phx-click="sort_photos"
                phx-value-sort="upload_date"
                class={"px-3 py-1.5 text-sm rounded-md transition-all #{if @sort_by == :upload_date, do: "text-white", else: "text-theme-muted hover:text-theme-primary"}"}
                style={if @sort_by == :upload_date, do: "background-color: #{@colors.brand_primary};", else: ""}
              >
                <%= gettext("Hochgeladen") %>
              </button>
              <button
                phx-click="sort_photos"
                phx-value-sort="creation_date"
                class={"px-3 py-1.5 text-sm rounded-md transition-all #{if @sort_by == :creation_date, do: "text-white", else: "text-theme-muted hover:text-theme-primary"}"}
                style={if @sort_by == :creation_date, do: "background-color: #{@colors.brand_primary};", else: ""}
              >
                <%= gettext("Aufgenommen") %>
              </button>
              <button
                phx-click="sort_photos"
                phx-value-sort="name"
                class={"px-3 py-1.5 text-sm rounded-md transition-all #{if @sort_by == :name, do: "text-white", else: "text-theme-muted hover:text-theme-primary"}"}
                style={if @sort_by == :name, do: "background-color: #{@colors.brand_primary};", else: ""}
              >
                <%= gettext("Name") %>
              </button>
            </div>
            <!-- Sort Direction Toggle -->
            <button
              phx-click="toggle_sort_direction"
              class="p-1.5 rounded-lg bg-surface hover:bg-surface-hover text-theme-muted hover:text-theme-primary transition-all"
              title={if @sort_direction == :desc, do: gettext("Neueste zuerst"), else: gettext("Älteste zuerst")}
            >
              <%= if @sort_direction == :desc do %>
                <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M3 4.5h14.25M3 9h9.75M3 13.5h5.25m5.25-.75L17.25 9m0 0L21 12.75M17.25 9v12" />
                </svg>
              <% else %>
                <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M3 4.5h14.25M3 9h9.75M3 13.5h9.75m4.5-4.5v12m0 0l-3.75-3.75M17.25 21L21 17.25" />
                </svg>
              <% end %>
            </button>
            <!-- Selection Mode Toggle -->
            <%= if length(@filtered_photos) > 0 do %>
              <button
                phx-click="toggle_selection_mode"
                class={"px-3 py-1.5 text-sm rounded-lg transition-all #{if @selection_mode, do: "text-white", else: "bg-surface text-theme-muted hover:text-theme-primary hover:bg-surface-hover"}"}
                style={if @selection_mode, do: "background-color: #{@colors.brand_primary};", else: ""}
              >
                <%= if @selection_mode do %>
                  <%= gettext("Auswahl beenden") %>
                <% else %>
                  <%= gettext("Auswählen") %>
                <% end %>
              </button>
            <% end %>
          </div>
        </div>

        <!-- Photo Gallery -->
        <%= if length(@photos) == 0 do %>
          <div class="flex flex-col items-center justify-center py-20 text-center">
            <div class="w-24 h-24 mb-6 rounded-2xl bg-surface flex items-center justify-center">
              <svg xmlns="http://www.w3.org/2000/svg" class="w-12 h-12 text-theme-muted" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1">
                <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 15.75l5.159-5.159a2.25 2.25 0 013.182 0l5.159 5.159m-1.5-1.5l1.409-1.409a2.25 2.25 0 013.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 001.5-1.5V6a1.5 1.5 0 00-1.5-1.5H3.75A1.5 1.5 0 002.25 6v12a1.5 1.5 0 001.5 1.5zm10.5-11.25h.008v.008h-.008V8.25zm.375 0a.375.375 0 11-.75 0 .375.375 0 01.75 0z" />
              </svg>
            </div>
            <h2 class="text-xl font-semibold text-theme-primary mb-2"><%= gettext("Noch keine Fotos") %></h2>
            <p class="text-theme-muted mb-6"><%= gettext("Sei der Erste, der Fotos zu diesem Album hinzufügt!") %></p>
            <button
              phx-click="open_upload_modal"
              class="px-6 py-3 text-white font-semibold rounded-xl shadow-lg hover:scale-[1.02] active:scale-[0.98] transition-all"
              style={"background: linear-gradient(to right, #{@colors.brand_primary}, #{@colors.brand_secondary}); box-shadow: 0 10px 15px -3px #{@colors.brand_primary}40;"}
            >
              <%= gettext("Fotos hochladen") %>
            </button>
          </div>
        <% else %>
          <%= if length(@filtered_photos) == 0 do %>
            <div class="flex flex-col items-center justify-center py-20 text-center">
              <p class="text-theme-muted"><%= gettext("Keine Fotos entsprechen dem aktuellen Filter") %></p>
              <button
                phx-click="filter_by_uploader"
                phx-value-id=""
                class="mt-4 px-4 py-2 text-sm bg-surface-hover text-theme-primary rounded-lg hover:bg-surface-active transition-colors"
              >
                <%= gettext("Filter zurücksetzen") %>
              </button>
            </div>
          <% else %>
            <div class="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5 gap-3">
              <%= for photo <- @filtered_photos do %>
                <div
                  phx-click={if @selection_mode, do: "toggle_photo_selection", else: "open_lightbox"}
                  phx-value-uuid={photo.uuid}
                  class={"group relative aspect-square rounded-xl overflow-hidden cursor-pointer bg-surface transition-all #{if @selection_mode, do: "", else: "hover:ring-2"}"}
                  style={cond do
                    @selection_mode and MapSet.member?(@selected_photos, photo.uuid) -> "box-shadow: 0 0 0 2px #{@colors.brand_primary};"
                    !@selection_mode -> "--tw-ring-color: #{@colors.brand_primary};"
                    true -> ""
                  end}
                >
                  <img
                    src={~p"/photos/#{photo.uuid}/thumb"}
                    alt={photo.original_filename}
                    class={"w-full h-full object-cover transition-transform duration-300 #{if @selection_mode, do: "", else: "group-hover:scale-105"}"}
                    loading="lazy"
                  />
                  <!-- Selection checkbox -->
                  <%= if @selection_mode do %>
                    <div class="absolute top-2 right-2 z-10">
                      <div
                        class={"w-6 h-6 rounded-full flex items-center justify-center transition-all #{if MapSet.member?(@selected_photos, photo.uuid), do: "", else: "bg-black/50 backdrop-blur-sm"}"}
                        style={if MapSet.member?(@selected_photos, photo.uuid), do: "background-color: #{@colors.brand_primary};", else: ""}
                      >
                        <%= if MapSet.member?(@selected_photos, photo.uuid) do %>
                          <svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4 text-theme-primary" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="3">
                            <path stroke-linecap="round" stroke-linejoin="round" d="M5 13l4 4L19 7" />
                          </svg>
                        <% end %>
                      </div>
                    </div>
                  <% end %>
                  <!-- Uploader badge: dot always visible, name on hover -->
                  <%= if photo.uploader do %>
                    <div class="absolute top-2 left-2 flex items-center gap-1.5 pl-1.5 pr-1.5 group-hover:pr-2 py-1 rounded-full bg-black/50 backdrop-blur-sm transition-all">
                      <div
                        class="w-2.5 h-2.5 rounded-full flex-shrink-0"
                        style={"background-color: #{photo.uploader.color}"}
                      ></div>
                      <span class="text-xs text-theme-primary font-medium truncate max-w-0 group-hover:max-w-[80px] overflow-hidden transition-all duration-200"><%= photo.uploader.name %></span>
                    </div>
                  <% end %>
                </div>
              <% end %>
            </div>
          <% end %>
        <% end %>
      </main>

      <!-- Floating Action Buttons -->
      <div class="fixed bottom-6 right-6 flex flex-col gap-3">
        <%= if length(@photos) > 0 do %>
          <button
            phx-click="open_download_modal"
            class="w-14 h-14 rounded-full bg-surface-hover backdrop-blur-xl border border-theme text-theme-primary shadow-xl hover:bg-surface-active transition-all flex items-center justify-center"
            title={gettext("Herunterladen")}
          >
            <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
              <path stroke-linecap="round" stroke-linejoin="round" d="M3 16.5v2.25A2.25 2.25 0 005.25 21h13.5A2.25 2.25 0 0021 18.75V16.5M16.5 12L12 16.5m0 0L7.5 12m4.5 4.5V3" />
            </svg>
          </button>
        <% end %>
        <button
          phx-click="open_upload_modal"
          class="w-14 h-14 rounded-full text-white shadow-xl hover:scale-110 transition-all flex items-center justify-center"
          style={"background: linear-gradient(to right, #{@colors.brand_primary}, #{@colors.brand_secondary}); box-shadow: 0 25px 50px -12px #{@colors.brand_primary}40;"}
          title={gettext("Hochladen")}
        >
          <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
          </svg>
        </button>
      </div>

      <!-- Quality Reminder Modal -->
      <%= if @show_quality_reminder do %>
        <div class="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 backdrop-blur-sm">
          <div class="w-full max-w-md bg-surface-elevated rounded-2xl shadow-2xl border border-theme overflow-hidden">
            <div class="p-6">
              <div class="flex items-center gap-3 mb-4">
                <div class="w-12 h-12 rounded-xl bg-gradient-to-br from-amber-500 to-orange-500 flex items-center justify-center">
                  <span class="text-2xl">📸</span>
                </div>
                <h3 class="text-xl font-semibold text-theme-primary"><%= gettext("Beste Qualität hochladen") %></h3>
              </div>

              <div class="space-y-3 mb-6">
                <div class="flex items-start gap-3 text-theme-secondary">
                  <span class="text-green-400">✓</span>
                  <span><%= gettext("Original-/Hochqualitätsfotos hochladen") %></span>
                </div>
                <div class="flex items-start gap-3 text-theme-secondary">
                  <span class="text-green-400">✓</span>
                  <span><%= gettext("„Standort einschließen\" aktiviert lassen, falls das Teilen des Standorts OK ist") %></span>
                </div>
                <div class="flex items-start gap-3 text-theme-secondary">
                  <span class="text-green-400">✓</span>
                  <span><%= gettext("Fotos vor dem Hochladen nicht komprimieren") %></span>
                </div>
              </div>

              <form phx-submit="confirm_quality_reminder" phx-change="update_uploader_name" class="space-y-4">
                <div>
                  <label for="uploader_name" class="block text-sm font-medium text-theme-secondary mb-2">
                    <%= gettext("Dein Name") %> <span class="text-theme-muted">(<%= gettext("optional") %>)</span>
                  </label>
                  <input
                    type="text"
                    id="uploader_name"
                    name="uploader_name"
                    value={@uploader_name}
                    placeholder={gettext("z.B. Max")}
                    class="w-full px-4 py-3 bg-surface border border-theme rounded-xl text-theme-primary placeholder-slate-500 focus:outline-none focus:ring-2"
                    style={"--tw-ring-color: #{@colors.brand_primary};"}
                  />
                </div>

                <%= if String.trim(@uploader_name) != "" do %>
                  <label class="flex items-center gap-3 cursor-pointer group">
                    <input
                      type="checkbox"
                      name="remember_me"
                      value="true"
                      class="w-4 h-4 rounded border-theme bg-surface focus:ring-offset-0"
                      style={"color: #{@colors.brand_primary}; --tw-ring-color: #{@colors.brand_primary};"}
                    />
                    <span class="text-sm text-theme-muted group-hover:text-theme-secondary transition-colors">
                      <%= gettext("Verstanden, nicht mehr anzeigen") %>
                    </span>
                  </label>
                <% end %>

                <div class="flex gap-3">
                  <button
                    type="button"
                    phx-click="close_upload_modal"
                    class="flex-1 py-3 px-4 bg-surface-hover text-theme-primary font-medium rounded-xl hover:bg-surface-active transition-colors"
                  >
                    <%= gettext("Abbrechen") %>
                  </button>
                  <button
                    type="submit"
                    class="flex-1 py-3 px-4 text-white font-semibold rounded-xl hover:shadow-lg transition-all"
                    style={"background: linear-gradient(to right, #{@colors.brand_primary}, #{@colors.brand_secondary});"}
                  >
                    <%= gettext("Weiter") %>
                  </button>
                </div>
              </form>
            </div>
          </div>
        </div>
      <% end %>

      <!-- Upload Modal -->
      <%= if @show_upload_modal do %>
        <div class="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 backdrop-blur-sm">
          <div class="w-full max-w-lg bg-surface-elevated rounded-2xl shadow-2xl border border-theme overflow-hidden">
            <div class="p-6">
              <div class="flex items-center justify-between mb-6">
                <h3 class="text-xl font-semibold text-theme-primary"><%= gettext("Fotos hochladen") %></h3>
                <button phx-click="close_upload_modal" class="text-theme-muted hover:text-theme-primary">
                  <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
                  </svg>
                </button>
              </div>

              <form phx-submit="save_photos" phx-change="validate" id="upload-form" phx-hook="SequentialUpload">
                <div
                  phx-drop-target={@uploads.photos.ref}
                  class="relative border-2 border-dashed border-theme rounded-xl p-8 text-center transition-colors hover:border-brand-primary"
                  style={"--brand-primary-hover: #{@colors.brand_primary};"}
                >
                  <svg xmlns="http://www.w3.org/2000/svg" class="w-12 h-12 mx-auto mb-4 text-theme-muted" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1" d="M3 16.5v2.25A2.25 2.25 0 005.25 21h13.5A2.25 2.25 0 0021 18.75V16.5m-13.5-9L12 3m0 0l4.5 4.5M12 3v13.5" />
                  </svg>
                  <p class="text-theme-muted mb-4"><%= gettext("Fotos hier reinziehen oder") %></p>
                  <div class="relative inline-block">
                    <.live_file_input upload={@uploads.photos} class="absolute inset-0 w-full h-full opacity-0 cursor-pointer z-10" />
                    <span class="inline-block px-6 py-3 bg-surface-hover text-theme-primary font-medium rounded-xl hover:bg-surface-active transition-colors">
                      <%= gettext("Dateien auswählen") %>
                    </span>
                  </div>
                  <p class="text-xs text-theme-muted mt-4"><%= gettext("JPEG, PNG, GIF, WebP, HEIC • Max. 200MB pro Datei") %></p>
                </div>

                <!-- Sequential upload progress indicator -->
                <div id="sequential-progress" class="hidden mt-4 p-3 rounded-lg bg-surface border border-theme">
                  <div class="flex items-center gap-3">
                    <svg class="w-5 h-5 animate-spin" style={"color: #{@colors.brand_primary};"} xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24">
                      <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                      <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
                    </svg>
                    <span class="text-sm text-theme-secondary" data-progress-text><%= gettext("Hochladen...") %></span>
                  </div>
                </div>

                <!-- Upload entries list -->
                <%= if length(@uploads.photos.entries) > 0 do %>
                  <% valid_entries = Enum.filter(@uploads.photos.entries, & &1.valid?) %>
                  <div class="mt-4 space-y-2 max-h-48 overflow-y-auto">
                    <%= for entry <- @uploads.photos.entries do %>
                      <% entry_errors = upload_errors(@uploads.photos, entry) %>
                      <div
                        data-entry-ref={entry.ref}
                        class={"flex items-center gap-3 p-2 rounded-lg #{if entry.valid?, do: "bg-surface", else: "bg-red-500/20 border border-red-500/30"}"}
                      >
                        <div class="w-10 h-10 rounded bg-surface-hover flex items-center justify-center overflow-hidden">
                          <%= if entry.valid? do %>
                            <%= if entry.progress > 0 and entry.progress < 100 do %>
                              <!-- Uploading spinner -->
                              <svg class="w-5 h-5 animate-spin" style={"color: #{@colors.brand_primary};"} xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24">
                                <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                                <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
                              </svg>
                            <% else %>
                              <!-- Waiting icon -->
                              <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" style={"color: #{@colors.brand_primary};"} fill="none" viewBox="0 0 24 24" stroke="currentColor">
                                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M2.25 15.75l5.159-5.159a2.25 2.25 0 013.182 0l5.159 5.159m-1.5-1.5l1.409-1.409a2.25 2.25 0 013.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 001.5-1.5V6a1.5 1.5 0 00-1.5-1.5H3.75A1.5 1.5 0 002.25 6v12a1.5 1.5 0 001.5 1.5zm10.5-11.25h.008v.008h-.008V8.25zm.375 0a.375.375 0 11-.75 0 .375.375 0 01.75 0z" />
                              </svg>
                            <% end %>
                          <% else %>
                            <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5 text-red-400" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 9v2m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-3L13.732 4c-.77-1.333-2.694-1.333-3.464 0L3.34 16c-.77 1.333.192 3 1.732 3z" />
                            </svg>
                          <% end %>
                        </div>
                        <div class="flex-1 min-w-0">
                          <p class="text-sm text-theme-primary truncate"><%= entry.client_name %></p>
                          <%= if entry.valid? do %>
                            <div class="w-full h-1 bg-surface-hover rounded-full mt-1 overflow-hidden">
                              <div class="h-full transition-all" style={"width: #{entry.progress}%; background-color: #{@colors.brand_primary};"}></div>
                            </div>
                          <% else %>
                            <p class="text-xs text-red-400 mt-1">
                              <%= for error <- entry_errors do %>
                                <%= upload_error_to_string(error) %>
                              <% end %>
                              <%= if Enum.empty?(entry_errors), do: gettext("Ungültige Datei") %>
                            </p>
                          <% end %>
                        </div>
                        <button
                          type="button"
                          phx-click="cancel-upload"
                          phx-value-ref={entry.ref}
                          class="text-theme-muted hover:text-red-400"
                        >
                          <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
                          </svg>
                        </button>
                      </div>
                    <% end %>
                  </div>

                  <%= if length(valid_entries) > 0 do %>
                    <button
                      type="submit"
                      id="upload-submit-btn"
                      class="w-full mt-4 py-3 px-4 text-white font-semibold rounded-xl hover:shadow-lg transition-all"
                      style={"background: linear-gradient(to right, #{@colors.brand_primary}, #{@colors.brand_secondary});"}
                    >
                      <%= ngettext("%{count} Foto hochladen", "%{count} Fotos hochladen", length(valid_entries), count: length(valid_entries)) %>
                    </button>
                  <% else %>
                    <p class="mt-4 text-sm text-red-400 text-center"><%= gettext("Entferne Einträge mit Fehlern, um fortzufahren") %></p>
                  <% end %>
                <% end %>
              </form>
            </div>
          </div>
        </div>
      <% end %>

      <!-- Download Modal -->
      <%= if @show_download_modal do %>
        <div class="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 backdrop-blur-sm">
          <div class="w-full max-w-md bg-surface-elevated rounded-2xl shadow-2xl border border-theme overflow-hidden">
            <div class="p-6">
              <div class="flex items-center justify-between mb-6">
                <h3 class="text-xl font-semibold text-theme-primary"><%= gettext("Fotos herunterladen") %></h3>
                <button phx-click="close_download_modal" class="text-theme-muted hover:text-theme-primary">
                  <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
                  </svg>
                </button>
              </div>

              <div class="space-y-3">
                <a
                  href={~p"/album/#{@album.slug}/download?filter=all"}
                  class="flex items-center gap-4 p-4 rounded-xl bg-surface hover:bg-surface-hover transition-colors"
                >
                  <div class="w-10 h-10 rounded-lg flex items-center justify-center" style={"background-color: #{@colors.brand_primary}20;"}>
                    <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" style={"color: #{@colors.brand_primary};"} fill="none" viewBox="0 0 24 24" stroke="currentColor">
                      <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M3 16.5v2.25A2.25 2.25 0 005.25 21h13.5A2.25 2.25 0 0021 18.75V16.5M16.5 12L12 16.5m0 0L7.5 12m4.5 4.5V3" />
                    </svg>
                  </div>
                  <div class="flex-1">
                    <div class="text-theme-primary font-medium"><%= gettext("Alle Fotos") %></div>
                    <div class="text-sm text-theme-muted"><%= ngettext("%{count} Foto", "%{count} Fotos", length(@photos), count: length(@photos)) %> • <%= total_size(@photos) %></div>
                  </div>
                </a>

                <%= if @current_uploader_id do %>
                  <a
                    href={~p"/album/#{@album.slug}/download?filter=others&uploader_id=#{@current_uploader_id}"}
                    class="flex items-center gap-4 p-4 rounded-xl bg-surface hover:bg-surface-hover transition-colors"
                  >
                    <div class="w-10 h-10 rounded-lg bg-cyan-500/20 flex items-center justify-center">
                      <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5 text-cyan-400" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                        <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M15 19.128a9.38 9.38 0 002.625.372 9.337 9.337 0 004.121-.952 4.125 4.125 0 00-7.533-2.493M15 19.128v-.003c0-1.113-.285-2.16-.786-3.07M15 19.128v.106A12.318 12.318 0 018.624 21c-2.331 0-4.512-.645-6.374-1.766l-.001-.109a6.375 6.375 0 0111.964-3.07M12 6.375a3.375 3.375 0 11-6.75 0 3.375 3.375 0 016.75 0zm8.25 2.25a2.625 2.625 0 11-5.25 0 2.625 2.625 0 015.25 0z" />
                      </svg>
                    </div>
                    <div class="flex-1">
                      <div class="text-theme-primary font-medium"><%= gettext("Nur Fotos von anderen") %></div>
                      <div class="text-sm text-theme-muted"><%= gettext("Ohne deine Uploads") %></div>
                    </div>
                  </a>

                  <a
                    href={~p"/album/#{@album.slug}/download?filter=mine&uploader_id=#{@current_uploader_id}"}
                    class="flex items-center gap-4 p-4 rounded-xl bg-surface hover:bg-surface-hover transition-colors"
                  >
                    <div class="w-10 h-10 rounded-lg flex items-center justify-center" style={"background-color: #{@colors.brand_secondary}20;"}>
                      <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" style={"color: #{@colors.brand_secondary};"} fill="none" viewBox="0 0 24 24" stroke="currentColor">
                        <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M15.75 6a3.75 3.75 0 11-7.5 0 3.75 3.75 0 017.5 0zM4.501 20.118a7.5 7.5 0 0114.998 0A17.933 17.933 0 0112 21.75c-2.676 0-5.216-.584-7.499-1.632z" />
                      </svg>
                    </div>
                    <div class="flex-1">
                      <div class="text-theme-primary font-medium"><%= gettext("Nur meine Fotos") %></div>
                      <div class="text-sm text-theme-muted"><%= gettext("Nur deine Uploads") %></div>
                    </div>
                  </a>
                <% end %>
              </div>

              <!-- iOS Instructions -->
              <div class="mt-6 p-4 rounded-xl bg-amber-500/10 border border-amber-500/20">
                <div class="flex items-start gap-3">
                  <span class="text-xl">📱</span>
                  <div class="text-sm text-amber-200">
                    <p class="font-medium mb-1"><%= gettext("iPhone-Nutzer:") %></p>
                    <p class="text-amber-300/80"><%= gettext("Nach dem Download: Dateien-App öffnen → Downloads → auf die ZIP tippen → Fotos auswählen → Teilen → Bilder sichern") %></p>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
      <% end %>

      <!-- Lightbox -->
      <%= if @show_lightbox && @lightbox_photo do %>
        <div
          class="fixed inset-0 z-50 bg-black/95 flex items-center justify-center"
          phx-window-keydown="close_lightbox"
          phx-key="Escape"
        >
          <!-- Close button -->
          <button
            phx-click="close_lightbox"
            class="absolute top-4 right-4 z-20 p-2 rounded-full bg-surface-hover text-theme-primary hover:bg-surface-active transition-colors"
          >
            <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
            </svg>
          </button>

          <!-- Navigation buttons -->
          <%= if length(@photos) > 1 do %>
            <button
              phx-click="prev_photo"
              class="absolute left-4 top-1/2 -translate-y-1/2 z-20 p-3 rounded-full bg-surface-hover text-theme-primary hover:bg-surface-active transition-colors"
            >
              <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M15 19l-7-7 7-7" />
              </svg>
            </button>
            <button
              phx-click="next_photo"
              class="absolute right-4 top-1/2 -translate-y-1/2 z-20 p-3 rounded-full bg-surface-hover text-theme-primary hover:bg-surface-active transition-colors"
            >
              <svg xmlns="http://www.w3.org/2000/svg" class="w-6 h-6" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 5l7 7-7 7" />
              </svg>
            </button>
          <% end %>

          <!-- Photo with progressive loading -->
          <div
            id={"lightbox-image-#{@lightbox_photo.uuid}"}
            phx-hook="ProgressiveImage"
            class="absolute inset-0 flex items-center justify-center z-10"
            style="top: 0; bottom: 80px; left: 60px; right: 60px;"
          >
            <!-- Blurred thumbnail placeholder (shown immediately) -->
            <img
              src={~p"/photos/#{@lightbox_photo.uuid}/thumb"}
              alt=""
              class="max-w-full max-h-full object-contain transition-opacity duration-300"
              style="filter: blur(20px); transform: scale(1.05);"
              data-placeholder="true"
            />
            <!-- High-quality preview (loads on top) -->
            <img
              src={~p"/photos/#{@lightbox_photo.uuid}/preview"}
              alt={@lightbox_photo.original_filename}
              class="absolute inset-0 max-w-full max-h-full object-contain opacity-0 transition-opacity duration-500 m-auto"
              data-preview="true"
            />
          </div>

          <!-- Photo info -->
          <div class="absolute bottom-0 left-0 right-0 z-20 p-4 bg-gradient-to-t from-black/80 to-transparent">
            <div class="max-w-7xl mx-auto flex items-center justify-between">
              <div>
                <%= if @lightbox_photo.uploader do %>
                  <div class="flex items-center gap-2 mb-1">
                    <div class="w-3 h-3 rounded-full" style={"background-color: #{@lightbox_photo.uploader.color}"}></div>
                    <span class="text-theme-primary font-medium"><%= @lightbox_photo.uploader.name %></span>
                  </div>
                <% end %>
                <p class="text-sm text-theme-muted"><%= @lightbox_photo.original_filename %></p>
              </div>
              <a
                href={~p"/photos/#{@lightbox_photo.uuid}?download=true"}
                class="px-4 py-2 bg-surface-hover text-theme-primary rounded-lg hover:bg-surface-active transition-colors flex items-center gap-2"
              >
                <svg xmlns="http://www.w3.org/2000/svg" class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M4 16v1a3 3 0 003 3h10a3 3 0 003-3v-1m-4-4l-4 4m0 0l-4-4m4 4V4" />
                </svg>
                <%= gettext("Herunterladen") %>
              </a>
            </div>
          </div>
        </div>
      <% end %>
    </div>
    """
  end
end
