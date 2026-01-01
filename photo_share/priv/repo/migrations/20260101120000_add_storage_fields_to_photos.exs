defmodule PhotoShare.Repo.Migrations.AddStorageFieldsToPhotos do
  use Ecto.Migration

  def change do
    alter table(:photos) do
      # Storage location: "local" | "remote" | "both"
      add :storage_type, :string, default: "local"
      # Full path on the Storage Box (e.g., "/home/albums/1/originals/uuid.png")
      add :remote_path, :string
      # When the file was synced to remote storage
      add :synced_at, :utc_datetime
    end

    # Index for finding unsynced photos
    create index(:photos, [:storage_type])
    create index(:photos, [:synced_at])
  end
end

