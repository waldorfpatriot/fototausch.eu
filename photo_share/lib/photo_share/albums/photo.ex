defmodule PhotoShare.Albums.Photo do
  @moduledoc """
  Schema representing a photo in an album.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias PhotoShare.Media.ContentType

  @type t :: %__MODULE__{
          id: integer() | nil,
          uuid: Ecto.UUID.t() | nil,
          original_filename: String.t() | nil,
          content_type: String.t() | nil,
          file_size: integer() | nil,
          width: integer() | nil,
          height: integer() | nil,
          taken_at: DateTime.t() | nil,
          storage_type: String.t() | nil,
          remote_path: String.t() | nil,
          synced_at: DateTime.t() | nil,
          album_id: integer() | nil,
          uploader_id: integer() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "photos" do
    field :uuid, Ecto.UUID
    field :original_filename, :string
    field :content_type, :string
    field :file_size, :integer
    field :width, :integer
    field :height, :integer
    field :taken_at, :utc_datetime

    # Storage Box integration fields
    field :storage_type, :string, default: "local"  # "local" | "remote" | "both"
    field :remote_path, :string
    field :synced_at, :utc_datetime

    belongs_to :album, PhotoShare.Albums.Album
    belongs_to :uploader, PhotoShare.Albums.Uploader

    timestamps(type: :utc_datetime)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(photo, attrs) do
    photo
    |> cast(attrs, [
      :uuid, :original_filename, :content_type, :file_size,
      :width, :height, :taken_at, :album_id, :uploader_id,
      :storage_type, :remote_path, :synced_at
    ])
    |> validate_required([:uuid, :original_filename, :content_type, :file_size, :album_id])
    |> unique_constraint(:uuid)
    |> validate_content_type()
    |> validate_inclusion(:storage_type, ["local", "remote", "both"])
  end

  defp validate_content_type(changeset) do
    validate_change(changeset, :content_type, fn :content_type, content_type ->
      if ContentType.allowed?(content_type) do
        []
      else
        [content_type: "is not a supported image format"]
      end
    end)
  end

  @doc """
  Returns the file extension based on content type.

  ## Examples

      iex> extension(%Photo{content_type: "image/png"})
      "png"
  """
  @spec extension(t()) :: String.t()
  def extension(%__MODULE__{content_type: content_type}) do
    ContentType.extension(content_type)
  end
end
