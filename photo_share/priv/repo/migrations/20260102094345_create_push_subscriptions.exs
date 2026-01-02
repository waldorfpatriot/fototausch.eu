defmodule PhotoShare.Repo.Migrations.CreatePushSubscriptions do
  use Ecto.Migration

  def change do
    create table(:push_subscriptions) do
      add :album_id, references(:albums, on_delete: :delete_all), null: false
      add :endpoint, :text, null: false
      add :p256dh_key, :text, null: false
      add :auth_key, :text, null: false
      add :user_agent, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:push_subscriptions, [:album_id, :endpoint])
    create index(:push_subscriptions, [:album_id])
  end
end
