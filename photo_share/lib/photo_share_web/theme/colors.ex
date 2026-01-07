defmodule PhotoShareWeb.Theme.Colors do
  @moduledoc """
  Server-side theme color management.

  Stores custom colors globally in ETS (shared across all sessions).
  Persists colors to a JSON file for survival across server restarts.
  Computes all derived colors (gradients, opacity variants) server-side.
  Uses PubSub to notify all LiveViews when colors change.
  """

  use GenServer

  require Logger

  @table :theme_colors
  @pubsub PhotoShare.PubSub
  @topic "theme:colors"
  @persistence_file "priv/theme_colors.json"

  # Default colors for each theme - single source of truth
  @defaults %{
    dark: %{
      # Base colors
      bg_primary: "#0f172a",
      bg_secondary: "#1e293b",
      bg_tertiary: "#334155",
      text_primary: "#ffffff",
      text_secondary: "#cbd5e1",
      text_muted: "#94a3b8",
      accent_primary: "#a855f7",
      accent_secondary: "#ec4899",
      card_accent_1: "#6366f1",
      card_accent_2: "#8b5cf6",
      card_accent_3: "#d946ef",
      border_color: "rgba(255, 255, 255, 0.1)",
      shadow_color: "rgba(0, 0, 0, 0.3)",
      scrollbar_track: "rgba(255, 255, 255, 0.05)",
      scrollbar_thumb: "rgba(255, 255, 255, 0.2)",
      # Surface colors (for cards, modals, overlays)
      surface: "rgba(255, 255, 255, 0.05)",
      surface_hover: "rgba(255, 255, 255, 0.1)",
      surface_active: "rgba(255, 255, 255, 0.15)",
      surface_elevated: "#1e293b",
      # Interactive element colors
      interactive_bg: "rgba(255, 255, 255, 0.05)",
      interactive_hover: "rgba(255, 255, 255, 0.1)",
      interactive_border: "rgba(255, 255, 255, 0.1)",
      # Text on accent backgrounds
      text_on_accent: "#ffffff",
      # Icon colors
      icon_default: "#94a3b8",
      icon_hover: "#ffffff",
      # Status colors (these stay consistent across themes)
      success: "#10b981",
      warning: "#f59e0b",
      error: "#ef4444",
      info: "#3b82f6",
      # Brand colors (for logo, main buttons, gradients)
      brand_primary: "#a855f7",
      brand_secondary: "#ec4899"
    },
    creme: %{
      # Base colors
      bg_primary: "#FFF8F0",
      bg_secondary: "#F5EDE0",
      bg_tertiary: "#F0E6D6",
      text_primary: "#1F2937",
      text_secondary: "#4B5563",
      text_muted: "#6B7280",
      accent_primary: "#DC2626",
      accent_secondary: "#B91C1C",
      card_accent_1: "#4f46e5",
      card_accent_2: "#7c3aed",
      card_accent_3: "#c026d3",
      border_color: "rgba(31, 41, 55, 0.1)",
      shadow_color: "rgba(0, 0, 0, 0.1)",
      scrollbar_track: "rgba(0, 0, 0, 0.05)",
      scrollbar_thumb: "rgba(0, 0, 0, 0.2)",
      # Surface colors (for cards, modals, overlays)
      surface: "rgba(0, 0, 0, 0.03)",
      surface_hover: "rgba(0, 0, 0, 0.06)",
      surface_active: "rgba(0, 0, 0, 0.09)",
      surface_elevated: "#ffffff",
      # Interactive element colors
      interactive_bg: "rgba(0, 0, 0, 0.03)",
      interactive_hover: "rgba(0, 0, 0, 0.06)",
      interactive_border: "rgba(31, 41, 55, 0.15)",
      # Text on accent backgrounds
      text_on_accent: "#ffffff",
      # Icon colors
      icon_default: "#6B7280",
      icon_hover: "#1F2937",
      # Status colors (these stay consistent across themes)
      success: "#10b981",
      warning: "#f59e0b",
      error: "#ef4444",
      info: "#3b82f6",
      # Brand colors (for logo, main buttons, gradients)
      brand_primary: "#9333ea",
      brand_secondary: "#db2777"
    }
  }

  # --- Client API ---

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Subscribe to color change notifications.
  Call this in LiveView mount/3 to receive color updates.
  """
  def subscribe do
    Phoenix.PubSub.subscribe(@pubsub, @topic)
  end

  @doc """
  Get all colors for a theme with custom overrides applied.
  Returns a map with both raw colors and computed style strings.
  Colors are now global (shared across all sessions).
  """
  def get_colors(_session_id, theme) when theme in [:dark, :creme] do
    base = @defaults[theme]
    custom = get_custom_colors(theme)
    colors = Map.merge(base, custom)

    # Add computed style strings for elements that need them
    add_computed_styles(colors)
  end

  def get_colors(_session_id, _theme), do: get_colors(nil, :dark)

  @doc "Set a custom color (global, shared across all sessions)"
  def set_color(_session_id, theme, key, value) when is_atom(key) and is_binary(value) do
    current = get_custom_colors(theme)
    updated = Map.put(current, key, value)
    :ets.insert(@table, {theme, updated})

    # Persist to file
    persist_colors()

    # Broadcast to all subscribers
    colors = get_colors(nil, theme)
    Phoenix.PubSub.broadcast(@pubsub, @topic, {:colors_updated, theme, colors})
    :ok
  end

  def set_color(_session_id, _theme, _key, _value), do: {:error, :invalid_args}

  @doc "Reset all custom colors for a theme (global)"
  def reset_colors(_session_id, theme) do
    :ets.delete(@table, theme)

    # Persist to file
    persist_colors()

    # Broadcast reset to all subscribers
    colors = get_colors(nil, theme)
    Phoenix.PubSub.broadcast(@pubsub, @topic, {:colors_updated, theme, colors})
    :ok
  end

  @doc "Get default colors for a theme (no customizations)"
  def defaults(theme) when theme in [:dark, :creme], do: @defaults[theme]
  def defaults(_), do: @defaults[:dark]

  @doc "Get all available color keys"
  def color_keys, do: Map.keys(@defaults[:dark])

  @doc "Generate CSS variable declarations for a theme (for use in <style> tags)"
  def css_variables(theme) when theme in [:dark, :creme] do
    colors = @defaults[theme]

    """
    --bg-primary: #{colors.bg_primary};
    --bg-secondary: #{colors.bg_secondary};
    --bg-tertiary: #{colors.bg_tertiary};
    --text-primary: #{colors.text_primary};
    --text-secondary: #{colors.text_secondary};
    --text-muted: #{colors.text_muted};
    --accent-primary: #{colors.accent_primary};
    --accent-secondary: #{colors.accent_secondary};
    --card-accent-1: #{colors.card_accent_1};
    --card-accent-2: #{colors.card_accent_2};
    --card-accent-3: #{colors.card_accent_3};
    --border-color: #{colors.border_color};
    --shadow-color: #{colors.shadow_color};
    --scrollbar-track: #{colors.scrollbar_track};
    --scrollbar-thumb: #{colors.scrollbar_thumb};
    --surface: #{colors.surface};
    --surface-hover: #{colors.surface_hover};
    --surface-active: #{colors.surface_active};
    --surface-elevated: #{colors.surface_elevated};
    --interactive-bg: #{colors.interactive_bg};
    --interactive-hover: #{colors.interactive_hover};
    --interactive-border: #{colors.interactive_border};
    --text-on-accent: #{colors.text_on_accent};
    --icon-default: #{colors.icon_default};
    --icon-hover: #{colors.icon_hover};
    --success: #{colors.success};
    --warning: #{colors.warning};
    --error: #{colors.error};
    --info: #{colors.info};
    --brand-primary: #{colors.brand_primary};
    --brand-secondary: #{colors.brand_secondary};
    """
  end

  def css_variables(_), do: css_variables(:dark)

  # --- Server Callbacks ---

  @impl true
  def init(_opts) do
    table = :ets.new(@table, [:named_table, :public, read_concurrency: true])

    # Load persisted colors from file on startup
    load_persisted_colors()

    {:ok, %{table: table}}
  end

  # --- Private Functions ---

  defp get_custom_colors(theme) do
    case :ets.lookup(@table, theme) do
      [{^theme, colors}] -> colors
      [] -> %{}
    end
  end

  defp add_computed_styles(colors) do
    colors
    # Stat card backgrounds (gradient + border)
    |> Map.put(:stat_card_1_style, stat_card_style(colors.card_accent_1))
    |> Map.put(:stat_card_2_style, stat_card_style(colors.card_accent_2))
    |> Map.put(:stat_card_3_style, stat_card_style(colors.card_accent_3))
    # Stat card icon backgrounds
    |> Map.put(:stat_card_icon_1_style, stat_card_icon_style(colors.card_accent_1))
    |> Map.put(:stat_card_icon_2_style, stat_card_icon_style(colors.card_accent_2))
    |> Map.put(:stat_card_icon_3_style, stat_card_icon_style(colors.card_accent_3))
    # Accent background styles
    |> Map.put(:accent_primary_bg, "background-color: #{colors.accent_primary};")
    |> Map.put(:accent_secondary_bg, "background-color: #{colors.accent_secondary};")
  end

  defp stat_card_style(hex_color) do
    case hex_to_rgb(hex_color) do
      {:ok, {r, g, b}} ->
        "background: linear-gradient(to bottom right, rgba(#{r}, #{g}, #{b}, 0.1), rgba(#{r}, #{g}, #{b}, 0.05)); border-color: rgba(#{r}, #{g}, #{b}, 0.2);"

      :error ->
        ""
    end
  end

  defp stat_card_icon_style(hex_color) do
    case hex_to_rgb(hex_color) do
      {:ok, {r, g, b}} ->
        "background-color: rgba(#{r}, #{g}, #{b}, 0.2);"

      :error ->
        ""
    end
  end

  @doc """
  Convert hex color to RGB tuple.
  Returns {:ok, {r, g, b}} or :error
  """
  def hex_to_rgb("#" <> hex) when byte_size(hex) == 6 do
    with {r, ""} <- Integer.parse(String.slice(hex, 0, 2), 16),
         {g, ""} <- Integer.parse(String.slice(hex, 2, 2), 16),
         {b, ""} <- Integer.parse(String.slice(hex, 4, 2), 16) do
      {:ok, {r, g, b}}
    else
      _ -> :error
    end
  end

  def hex_to_rgb(_), do: :error

  @doc """
  Convert RGB tuple to hex string.
  """
  def rgb_to_hex({r, g, b}) when r in 0..255 and g in 0..255 and b in 0..255 do
    r_hex = r |> Integer.to_string(16) |> String.pad_leading(2, "0")
    g_hex = g |> Integer.to_string(16) |> String.pad_leading(2, "0")
    b_hex = b |> Integer.to_string(16) |> String.pad_leading(2, "0")
    "##{r_hex}#{g_hex}#{b_hex}"
  end

  # --- Persistence Functions ---

  defp persistence_path do
    Application.app_dir(:photo_share, @persistence_file)
  end

  defp load_persisted_colors do
    path = persistence_path()

    case File.read(path) do
      {:ok, content} ->
        case Jason.decode(content) do
          {:ok, data} ->
            # Load dark theme colors
            if dark_colors = data["dark"] do
              colors = for {k, v} <- dark_colors, into: %{}, do: {String.to_existing_atom(k), v}
              :ets.insert(@table, {:dark, colors})
            end

            # Load creme theme colors
            if creme_colors = data["creme"] do
              colors = for {k, v} <- creme_colors, into: %{}, do: {String.to_existing_atom(k), v}
              :ets.insert(@table, {:creme, colors})
            end

            Logger.info("Loaded persisted theme colors from #{path}")

          {:error, reason} ->
            Logger.warning("Failed to parse theme colors file: #{inspect(reason)}")
        end

      {:error, :enoent} ->
        Logger.info("No persisted theme colors found, using defaults")

      {:error, reason} ->
        Logger.warning("Failed to read theme colors file: #{inspect(reason)}")
    end
  end

  defp persist_colors do
    path = persistence_path()

    # Collect colors from ETS
    dark_colors =
      case :ets.lookup(@table, :dark) do
        [{:dark, colors}] -> colors |> stringify_keys()
        [] -> %{}
      end

    creme_colors =
      case :ets.lookup(@table, :creme) do
        [{:creme, colors}] -> colors |> stringify_keys()
        [] -> %{}
      end

    data = %{"dark" => dark_colors, "creme" => creme_colors}

    # Ensure directory exists
    path |> Path.dirname() |> File.mkdir_p!()

    case File.write(path, Jason.encode!(data, pretty: true)) do
      :ok ->
        Logger.debug("Persisted theme colors to #{path}")
        :ok

      {:error, reason} ->
        Logger.error("Failed to persist theme colors: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp stringify_keys(map) do
    for {k, v} <- map, into: %{}, do: {Atom.to_string(k), v}
  end
end
