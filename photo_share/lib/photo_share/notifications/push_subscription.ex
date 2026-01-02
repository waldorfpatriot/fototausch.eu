defmodule PhotoShare.Notifications.PushSubscription do
  @moduledoc """
  Schema representing a Web Push subscription for album notifications.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias PhotoShare.Albums.Album

  @type t :: %__MODULE__{
          id: integer() | nil,
          album_id: integer(),
          endpoint: String.t(),
          p256dh_key: String.t(),
          auth_key: String.t(),
          user_agent: String.t() | nil,
          album: Album.t() | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "push_subscriptions" do
    field :endpoint, :string
    field :p256dh_key, :string
    field :auth_key, :string
    field :user_agent, :string

    belongs_to :album, Album

    timestamps(type: :utc_datetime)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(subscription, attrs) do
    subscription
    |> cast(attrs, [:album_id, :endpoint, :p256dh_key, :auth_key, :user_agent])
    |> validate_required([:album_id, :endpoint, :p256dh_key, :auth_key])
    |> validate_length(:endpoint, max: 2000)
    |> unique_constraint([:album_id, :endpoint])
    |> foreign_key_constraint(:album_id)
  end
end

