defmodule PhotoShare.Repo.Migrations.CreatePhotos do
  use Ecto.Migration

  def change do
    create table(:photos) do
      add :album_id, references(:albums, on_delete: :delete_all), null: false
      add :uploader_id, references(:uploaders, on_delete: :nilify_all)
      add :uuid, :uuid, null: false
      add :original_filename, :string, null: false
      add :content_type, :string, null: false
      add :file_size, :bigint, null: false
      add :width, :integer
      add :height, :integer
      add :taken_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create index(:photos, [:album_id])
    create index(:photos, [:uploader_id])
    create unique_index(:photos, [:uuid])
  end
end
