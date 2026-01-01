defmodule PhotoShare.Repo.Migrations.CreateAlbums do
  use Ecto.Migration

  def change do
    create table(:albums) do
      add :slug, :string, null: false
      add :password_hash, :string
      add :expires_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:albums, [:slug])
  end
end
