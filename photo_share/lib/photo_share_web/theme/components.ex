defmodule PhotoShareWeb.Theme.Components do
  @moduledoc """
  Reusable themed components with server-rendered inline styles.

  These components use inline styles from the colors map passed via assigns,
  eliminating the need for CSS classes that require !important overrides.
  """

  use Phoenix.Component
  use Gettext, backend: PhotoShareWeb.Gettext

  # ============================================================================
  # Theme Button
  # ============================================================================

  @doc """
  A themed button that uses inline styles for accent colors.
  When active, uses the accent_primary color from the colors map.

  ## Examples

      <.theme_button colors={@colors} active={@active_tab == :albums}>
        Alben (<%= @album_count %>)
      </.theme_button>
  """
  attr :colors, :map, required: true
  attr :active, :boolean, default: false
  attr :class, :string, default: ""
  attr :rest, :global, include: ~w(phx-click phx-value-tab disabled)
  slot :inner_block, required: true

  def theme_button(assigns) do
    ~H"""
    <button
      class={"px-4 py-2 rounded-lg font-medium transition-colors #{@class}"}
      style={button_style(@colors, @active)}
      {@rest}
    >
      <%= render_slot(@inner_block) %>
    </button>
    """
  end

  defp button_style(colors, true) do
    "background-color: #{colors.accent_primary}; color: #{colors.text_on_accent};"
  end

  defp button_style(colors, false) do
    "background-color: #{colors.surface}; color: #{colors.text_muted};"
  end

  # ============================================================================
  # Stat Card
  # ============================================================================

  @doc """
  A stat card with computed gradient background from the colors map.
  Replaces the CSS color-mix() classes that cause browser caching issues.

  ## Examples

      <.stat_card colors={@colors} variant={1}>
        <:icon>
          <svg>...</svg>
        </:icon>
        <:label>Alben gesamt</:label>
        <:value><%= @album_count %></:value>
      </.stat_card>
  """
  attr :colors, :map, required: true
  attr :variant, :integer, values: [1, 2, 3], required: true
  attr :class, :string, default: ""
  slot :icon, required: true
  slot :label, required: true
  slot :value, required: true

  def stat_card(assigns) do
    {card_style, icon_style, icon_color} =
      case assigns.variant do
        1 -> {assigns.colors.stat_card_1_style, assigns.colors.stat_card_icon_1_style, assigns.colors.card_accent_1}
        2 -> {assigns.colors.stat_card_2_style, assigns.colors.stat_card_icon_2_style, assigns.colors.card_accent_2}
        3 -> {assigns.colors.stat_card_3_style, assigns.colors.stat_card_icon_3_style, assigns.colors.card_accent_3}
      end

    assigns =
      assigns
      |> assign(:card_style, card_style)
      |> assign(:icon_style, icon_style)
      |> assign(:icon_color, icon_color)

    ~H"""
    <div class={"p-6 rounded-2xl border #{@class}"} style={@card_style}>
      <div class="flex items-center gap-4">
        <div class="w-12 h-12 rounded-xl flex items-center justify-center" style={@icon_style}>
          <span style={"color: #{@icon_color};"}>
            <%= render_slot(@icon) %>
          </span>
        </div>
        <div>
          <p class="text-sm text-theme-muted"><%= render_slot(@label) %></p>
          <p class="text-2xl font-bold text-theme-primary"><%= render_slot(@value) %></p>
        </div>
      </div>
    </div>
    """
  end

  # ============================================================================
  # Color Picker
  # ============================================================================

  @doc """
  A color picker button that sends events to LiveView.
  Uses phx-change to send color updates to the server.

  ## Examples

      <.color_picker
        colors={@colors}
        color_key={:accent_primary}
        label="Primär"
        var_name="--accent-primary"
      />
  """
  attr :colors, :map, required: true
  attr :color_key, :atom, required: true
  attr :label, :string, required: true
  attr :var_name, :string, required: true
  attr :preview_type, :atom, default: :background, values: [:background, :text, :border]

  def color_picker(assigns) do
    current_color = Map.get(assigns.colors, assigns.color_key, "#000000")
    # Ensure we have a valid hex color for the input
    current_color = normalize_color(current_color)
    key_string = Atom.to_string(assigns.color_key)
    assigns = assigns
      |> assign(:current_color, current_color)
      |> assign(:key_string, key_string)

    ~H"""
    <form phx-change="set_color" class="p-3 rounded-lg bg-surface border border-theme hover:border-indigo-500/50 hover:bg-surface-hover transition-all group">
      <input type="hidden" name="key" value={@key_string} />
      <div class="flex items-center gap-3">
        <div class="relative">
          <%= case @preview_type do %>
            <% :text -> %>
              <div
                class="w-10 h-10 rounded flex items-center justify-center border-2 border-theme bg-surface group-hover:border-indigo-400 transition-colors"
                style={"color: #{@current_color};"}
              >
                <span class="text-lg font-bold">A</span>
              </div>
            <% :border -> %>
              <div
                class="w-10 h-10 rounded bg-surface border-4 group-hover:border-indigo-400 transition-colors"
                style={"border-color: #{@current_color};"}
              >
              </div>
            <% _ -> %>
              <div
                class="w-10 h-10 rounded border-2 border-theme group-hover:border-indigo-400 transition-colors"
                style={"background-color: #{@current_color};"}
              >
              </div>
          <% end %>
          <input
            type="color"
            value={@current_color}
            name="value"
            class="absolute inset-0 w-full h-full opacity-0 cursor-pointer"
          />
        </div>
        <div class="flex-1 min-w-0">
          <p class="text-xs font-medium text-theme-primary truncate"><%= @label %></p>
          <p class="text-xs text-theme-muted font-mono"><%= @var_name %></p>
        </div>
      </div>
    </form>
    """
  end

  # Normalize color to hex format for the color input
  defp normalize_color("#" <> _ = color), do: color

  defp normalize_color("rgba(" <> rest) do
    # Extract RGB from rgba and convert to hex
    case Regex.run(~r/(\d+),\s*(\d+),\s*(\d+)/, rest) do
      [_, r, g, b] ->
        PhotoShareWeb.Theme.Colors.rgb_to_hex({
          String.to_integer(r),
          String.to_integer(g),
          String.to_integer(b)
        })

      _ ->
        "#000000"
    end
  end

  defp normalize_color(_), do: "#000000"

  # ============================================================================
  # Color Picker Section
  # ============================================================================

  @doc """
  A section header for grouping color pickers.
  """
  attr :title, :string, required: true
  slot :icon, required: true
  slot :inner_block, required: true

  def color_section(assigns) do
    ~H"""
    <div>
      <h3 class="text-sm font-semibold text-theme-primary mb-3 flex items-center gap-2">
        <%= render_slot(@icon) %>
        <%= @title %>
      </h3>
      <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
        <%= render_slot(@inner_block) %>
      </div>
    </div>
    """
  end

  # ============================================================================
  # Theme Selection Card
  # ============================================================================

  @doc """
  A card for selecting between themes (dark/creme).
  """
  attr :theme, :atom, required: true
  attr :current_theme, :atom, required: true
  attr :colors, :map, required: true
  attr :rest, :global, include: ~w(phx-click)

  def theme_card(assigns) do
    is_selected = assigns.theme == assigns.current_theme

    {icon_bg, icon_color, title, subtitle, swatches} =
      case assigns.theme do
        :dark ->
          {
            "from-slate-800 to-slate-900",
            "text-theme-muted",
            gettext("Dunkel"),
            gettext("Standard-Theme"),
            ["bg-slate-900", "bg-slate-800", "bg-purple-500", "bg-pink-500"]
          }

        :creme ->
          {
            "from-amber-50 to-amber-100",
            "text-amber-600",
            gettext("Creme"),
            gettext("Helles Theme"),
            ["bg-amber-50", "bg-amber-100", "bg-red-600", "bg-red-700"]
          }
      end

    assigns =
      assigns
      |> assign(:is_selected, is_selected)
      |> assign(:icon_bg, icon_bg)
      |> assign(:icon_color, icon_color)
      |> assign(:title, title)
      |> assign(:subtitle, subtitle)
      |> assign(:swatches, swatches)

    ~H"""
    <button
      class={"p-6 rounded-xl border-2 transition-all text-left #{if @is_selected, do: "border-indigo-500 bg-indigo-500/10", else: "border-theme bg-surface hover:border-theme"}"}
      style={if @is_selected, do: "border-color: #{@colors.accent_primary};", else: ""}
      {@rest}
    >
      <div class="flex items-center gap-4 mb-3">
        <div class={"w-12 h-12 rounded-lg bg-gradient-to-br #{@icon_bg} flex items-center justify-center"}>
          <%= if @theme == :dark do %>
            <svg xmlns="http://www.w3.org/2000/svg" class={"w-6 h-6 #{@icon_color}"} fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
              <path stroke-linecap="round" stroke-linejoin="round" d="M21.752 15.002A9.718 9.718 0 0118 15.75c-5.385 0-9.75-4.365-9.75-9.75 0-1.33.266-2.597.748-3.752A9.753 9.753 0 003 11.25C3 16.635 7.365 21 12.75 21a9.753 9.753 0 009.002-5.998z" />
            </svg>
          <% else %>
            <svg xmlns="http://www.w3.org/2000/svg" class={"w-6 h-6 #{@icon_color}"} fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
              <path stroke-linecap="round" stroke-linejoin="round" d="M12 3v2.25m6.364.386l-1.591 1.591M21 12h-2.25m-.386 6.364l-1.591-1.591M12 18.75V21m-4.773-4.227l-1.591 1.591M5.25 12H3m4.227-4.773L5.636 5.636M15.75 12a3.75 3.75 0 11-7.5 0 3.75 3.75 0 017.5 0z" />
            </svg>
          <% end %>
        </div>
        <div class="flex-1">
          <h3 class="text-theme-primary font-semibold"><%= @title %></h3>
          <p class="text-sm text-theme-muted"><%= @subtitle %></p>
        </div>
        <%= if @is_selected do %>
          <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" style={"color: #{@colors.accent_primary};"} fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75L11.25 15 15 9.75M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
          </svg>
        <% end %>
      </div>
      <div class="flex gap-1">
        <%= for swatch <- @swatches do %>
          <div class={"w-4 h-4 rounded #{swatch}"}></div>
        <% end %>
      </div>
    </button>
    """
  end
end
