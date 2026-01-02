defmodule PhotoShare.Repo.Migrations.CreateUploaders do
  use Ecto.Migration

  def change do
    create table(:uploaders) do
      add :album_id, references(:albums, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :color, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:uploaders, [:album_id])
    create unique_index(:uploaders, [:album_id, :name])
  end
end
