defmodule PhotoShare.Albums.Album do
  @moduledoc """
  Schema representing a photo album.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{
          id: integer() | nil,
          slug: String.t() | nil,
          password_hash: String.t() | nil,
          password: String.t() | nil,
          expires_at: DateTime.t() | nil,
          uploaders: [PhotoShare.Albums.Uploader.t()] | Ecto.Association.NotLoaded.t(),
          photos: [PhotoShare.Albums.Photo.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "albums" do
    field :slug, :string
    field :password_hash, :string
    field :expires_at, :utc_datetime

    # Virtual field for password input
    field :password, :string, virtual: true

    has_many :uploaders, PhotoShare.Albums.Uploader
    has_many :photos, PhotoShare.Albums.Photo

    timestamps(type: :utc_datetime)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(album, attrs) do
    album
    |> cast(attrs, [:slug, :password, :expires_at])
    |> validate_required([:slug])
    |> unique_constraint(:slug)
    |> maybe_hash_password()
  end

  @spec maybe_hash_password(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  defp maybe_hash_password(changeset) do
    case get_change(changeset, :password) do
      nil -> changeset
      "" -> changeset
      password -> put_change(changeset, :password_hash, Argon2.hash_pwd_salt(password))
    end
  end

  @doc """
  Verifies a password against the stored hash.
  Returns true if no password is set or if the password matches.
  """
  @spec verify_password(t(), String.t()) :: boolean()
  def verify_password(%__MODULE__{password_hash: nil}, _password), do: true

  def verify_password(%__MODULE__{password_hash: hash}, password) do
    Argon2.verify_pass(password, hash)
  end

  @doc """
  Returns true if the album is password protected.
  """
  @spec password_protected?(t()) :: boolean()
  def password_protected?(%__MODULE__{password_hash: nil}), do: false
  def password_protected?(%__MODULE__{}), do: true

  @doc """
  Returns true if the album has expired.
  """
  @spec expired?(t()) :: boolean()
  def expired?(%__MODULE__{expires_at: nil}), do: false

  def expired?(%__MODULE__{expires_at: expires_at}) do
    DateTime.compare(DateTime.utc_now(), expires_at) == :gt
  end
end
