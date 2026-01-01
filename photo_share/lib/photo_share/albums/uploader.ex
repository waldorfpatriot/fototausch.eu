defmodule PhotoShare.Albums.Uploader do
  @moduledoc """
  Schema representing a person who uploads photos to an album.
  Each uploader has a unique color for visual distinction in the gallery.
  """

  use Ecto.Schema
  import Ecto.Changeset

  # Pre-defined color palette for visual distinction
  @colors [
    "#E63946",  # Red
    "#2A9D8F",  # Teal
    "#E9C46A",  # Yellow
    "#264653",  # Dark Blue
    "#F4A261",  # Orange
    "#8338EC",  # Purple
    "#06D6A0",  # Mint
    "#118AB2",  # Ocean
    "#EF476F",  # Pink
    "#FFD166",  # Gold
    "#073B4C",  # Navy
    "#7209B7",  # Violet
    "#3A86FF",  # Sky Blue
    "#FB5607",  # Tangerine
    "#8AC926",  # Lime
    "#1982C4",  # Blue
    "#6A4C93",  # Grape
    "#FF006E",  # Magenta
    "#FFBE0B",  # Amber
    "#3D405B"   # Slate
  ]

  @type t :: %__MODULE__{
          id: integer() | nil,
          name: String.t() | nil,
          color: String.t() | nil,
          album_id: integer() | nil,
          album: PhotoShare.Albums.Album.t() | Ecto.Association.NotLoaded.t(),
          photos: [PhotoShare.Albums.Photo.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "uploaders" do
    field :name, :string
    field :color, :string

    belongs_to :album, PhotoShare.Albums.Album
    has_many :photos, PhotoShare.Albums.Photo

    timestamps(type: :utc_datetime)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(uploader, attrs) do
    uploader
    |> cast(attrs, [:name, :album_id])
    |> validate_required([:name, :album_id])
    |> unique_constraint([:album_id, :name])
    |> maybe_assign_color()
  end

  @spec maybe_assign_color(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  defp maybe_assign_color(changeset) do
    case get_field(changeset, :color) do
      nil ->
        # Assign a color based on the name hash for consistency
        name = get_field(changeset, :name) || ""
        color_index = :erlang.phash2(name, length(@colors))
        put_change(changeset, :color, Enum.at(@colors, color_index))

      _ ->
        changeset
    end
  end

  @doc """
  Returns the list of available colors.
  """
  @spec colors() :: [String.t()]
  def colors, do: @colors
end
