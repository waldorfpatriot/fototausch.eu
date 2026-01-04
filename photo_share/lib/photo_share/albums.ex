defmodule PhotoShare.Albums do
  @moduledoc """
  The Albums context - handles all album, uploader, and photo operations.
  """

  import Ecto.Query, warn: false

  alias PhotoShare.Repo
  alias PhotoShare.Albums.{Album, Uploader, Photo}
  alias PhotoShare.Media.Storage

  # ============================================================================
  # Albums
  # ============================================================================

  @doc """
  Lists all albums with preloaded associations.
  """
  @spec list_albums() :: [Album.t()]
  def list_albums do
    Album
    |> order_by([a], desc: a.inserted_at)
    |> Repo.all()
    |> Repo.preload([:photos, :uploaders])
  end

  @doc """
  Lists all albums with stats (photo count, total size).
  """
  @spec list_albums_with_stats() :: [%{album: Album.t(), photo_count: integer(), total_size: integer()}]
  def list_albums_with_stats do
    Album
    |> order_by([a], desc: a.inserted_at)
    |> Repo.all()
    |> Enum.map(fn album ->
      photo_count = count_photos(album.id)
      total_size = total_file_size(album.id)
      %{album: album, photo_count: photo_count, total_size: total_size}
    end)
  end

  @doc """
  Gets the total storage used by all albums.
  """
  @spec total_storage_used() :: non_neg_integer()
  def total_storage_used do
    (Photo |> Repo.aggregate(:sum, :file_size)) || 0
  end

  @doc """
  Creates a new album with a generated or custom slug.

  If `name` is provided in attrs, it will be slugified and used as the slug.
  Otherwise, a random memorable slug is generated.
  """
  @spec create_album(map()) :: {:ok, Album.t()} | {:error, Ecto.Changeset.t()}
  def create_album(attrs \\ %{}) do
    {name, attrs} = Map.pop(attrs, :name)
    slug = name_to_slug(name)

    %Album{}
    |> Album.changeset(Map.put(attrs, :slug, slug))
    |> Repo.insert()
  end

  @spec name_to_slug(String.t() | nil) :: String.t()
  defp name_to_slug(nil), do: generate_slug()
  defp name_to_slug(""), do: generate_slug()

  defp name_to_slug(name) do
    name
    |> Slug.slugify()
    |> ensure_unique_slug()
  end

  @spec ensure_unique_slug(String.t()) :: String.t()
  defp ensure_unique_slug(slug) do
    case get_album_by_slug(slug) do
      nil -> slug
      _ -> slug <> "-" <> random_suffix()
    end
  end

  @spec random_suffix() :: String.t()
  defp random_suffix do
    :crypto.strong_rand_bytes(2) |> Base.encode16(case: :lower)
  end

  @doc """
  Deletes an album and all its associated data (photos, uploaders, files).
  """
  @spec delete_album(Album.t()) :: {:ok, Album.t()} | {:error, term()}
  def delete_album(%Album{} = album) do
    # Delete files from storage
    Storage.delete_album_files(album.id)

    # Delete album (cascade will delete photos and uploaders)
    Repo.delete(album)
  end

  @doc """
  Gets an album by ID.
  """
  @spec get_album(integer()) :: Album.t() | nil
  def get_album(id) do
    Repo.get(Album, id)
  end

  @doc """
  Gets an album by slug.
  """
  @spec get_album_by_slug(String.t()) :: Album.t() | nil
  def get_album_by_slug(slug) do
    Repo.get_by(Album, slug: slug)
  end

  @doc """
  Gets an album by slug with photos and uploaders preloaded.
  Raises if not found.
  """
  @spec get_album_by_slug!(String.t()) :: Album.t()
  def get_album_by_slug!(slug) do
    Album
    |> Repo.get_by!(slug: slug)
    |> Repo.preload([:uploaders, photos: :uploader])
  end

  @doc """
  Generates a unique URL-friendly slug.
  """
  @spec generate_slug() :: String.t()
  def generate_slug do
    # Generate a memorable slug like "sunset-beach-4f7a"
    adjective = Enum.random(adjectives())
    noun = Enum.random(nouns())
    suffix = :crypto.strong_rand_bytes(2) |> Base.encode16(case: :lower)

    "#{adjective}-#{noun}-#{suffix}"
  end

  @doc """
  Generates a random human-readable name for display (without the random suffix).
  """
  @spec generate_random_name() :: String.t()
  def generate_random_name do
    adjective = Enum.random(adjectives())
    noun = Enum.random(nouns())
    "#{adjective}-#{noun}"
  end

  defp adjectives, do: ~w(happy sunny bright calm cool fresh golden silver crystal velvet)
  defp nouns, do: ~w(sunset beach forest mountain river garden meadow valley ocean breeze)

  # ============================================================================
  # Uploaders
  # ============================================================================

  @doc """
  Gets or creates an uploader for the given album and name.
  Returns {:ok, uploader} or {:ok, nil} if name is empty.
  """
  @spec get_or_create_uploader(integer(), String.t() | nil) :: {:ok, Uploader.t() | nil} | {:error, Ecto.Changeset.t()}
  def get_or_create_uploader(album_id, name) when is_binary(name) and name != "" do
    name = String.trim(name)

    case Repo.get_by(Uploader, album_id: album_id, name: name) do
      nil ->
        %Uploader{}
        |> Uploader.changeset(%{album_id: album_id, name: name})
        |> Repo.insert()

      uploader ->
        {:ok, uploader}
    end
  end

  def get_or_create_uploader(_album_id, _name), do: {:ok, nil}

  @doc """
  Lists all uploaders for an album.
  """
  @spec list_uploaders(integer()) :: [Uploader.t()]
  def list_uploaders(album_id) do
    Uploader
    |> where([u], u.album_id == ^album_id)
    |> order_by([u], asc: u.inserted_at)
    |> Repo.all()
  end

  # ============================================================================
  # Photos
  # ============================================================================

  @doc """
  Creates a photo record.
  """
  @spec create_photo(map()) :: {:ok, Photo.t()} | {:error, Ecto.Changeset.t()}
  def create_photo(attrs) do
    %Photo{}
    |> Photo.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Gets a photo by UUID.
  """
  @spec get_photo_by_uuid(String.t()) :: Photo.t() | nil
  def get_photo_by_uuid(uuid) do
    Photo
    |> Repo.get_by(uuid: uuid)
    |> Repo.preload(:uploader)
  end

  @doc """
  Gets photos by a list of UUIDs for an album.
  """
  @spec get_photos_by_uuids(integer(), [String.t()]) :: [Photo.t()]
  def get_photos_by_uuids(album_id, uuids) when is_list(uuids) do
    Photo
    |> where([p], p.album_id == ^album_id and p.uuid in ^uuids)
    |> order_by([p], asc: p.inserted_at)
    |> preload(:uploader)
    |> Repo.all()
  end

  @doc """
  Lists all photos for an album.
  """
  @spec list_photos(integer()) :: [Photo.t()]
  def list_photos(album_id) do
    Photo
    |> where([p], p.album_id == ^album_id)
    |> order_by([p], asc: p.inserted_at)
    |> preload(:uploader)
    |> Repo.all()
  end

  @doc """
  Lists photos for an album, optionally filtering by uploader.

  ## Options

    * `:exclude_uploader_id` - Excludes photos from this uploader
    * `:only_uploader_id` - Only includes photos from this uploader
  """
  @spec list_photos(integer(), keyword()) :: [Photo.t()]
  def list_photos(album_id, exclude_uploader_id: uploader_id) when not is_nil(uploader_id) do
    Photo
    |> where([p], p.album_id == ^album_id and p.uploader_id != ^uploader_id)
    |> order_by([p], asc: p.inserted_at)
    |> preload(:uploader)
    |> Repo.all()
  end

  def list_photos(album_id, only_uploader_id: uploader_id) when not is_nil(uploader_id) do
    Photo
    |> where([p], p.album_id == ^album_id and p.uploader_id == ^uploader_id)
    |> order_by([p], asc: p.inserted_at)
    |> preload(:uploader)
    |> Repo.all()
  end

  def list_photos(album_id, _opts), do: list_photos(album_id)

  @doc """
  Counts photos in an album.
  """
  @spec count_photos(integer()) :: non_neg_integer()
  def count_photos(album_id) do
    Photo
    |> where([p], p.album_id == ^album_id)
    |> Repo.aggregate(:count)
  end

  @doc """
  Calculates total file size of photos in an album.
  """
  @spec total_file_size(integer()) :: non_neg_integer()
  def total_file_size(album_id) do
    result =
      Photo
      |> where([p], p.album_id == ^album_id)
      |> Repo.aggregate(:sum, :file_size)

    result || 0
  end

  @doc """
  Deletes a photo record only (without files).
  """
  @spec delete_photo(Photo.t()) :: {:ok, Photo.t()} | {:error, Ecto.Changeset.t()}
  def delete_photo(%Photo{} = photo) do
    Repo.delete(photo)
  end

  @doc """
  Deletes a photo and all its associated files (local and remote).
  """
  @spec delete_photo_with_files(Photo.t()) :: {:ok, Photo.t()} | {:error, term()}
  def delete_photo_with_files(%Photo{} = photo) do
    alias PhotoShare.Media.RemoteStorage

    extension = Photo.extension(photo)

    # Delete local files (original, thumbnail, preview)
    Storage.delete_photo_files(photo.album_id, photo.uuid, extension)

    # Delete remote files if synced (original and thumbnail)
    if photo.storage_type in ["remote", "both"] do
      # Delete original
      if photo.remote_path do
        RemoteStorage.delete(photo.remote_path)
      end

      # Delete thumbnail (follows same naming convention as sync worker)
      thumbnail_remote_path = RemoteStorage.thumbnail_remote_path(photo.album_id, photo.uuid)
      RemoteStorage.delete(thumbnail_remote_path)
    end

    # Delete database record
    delete_photo(photo)
  end

  # ============================================================================
  # Storage Sync
  # ============================================================================

  @doc """
  Gets a photo by ID.
  """
  @spec get_photo(integer()) :: Photo.t() | nil
  def get_photo(id) do
    Photo
    |> Repo.get(id)
    |> Repo.preload(:uploader)
  end

  @doc """
  Marks a photo as synced to remote storage.
  """
  @spec mark_photo_synced(Photo.t(), String.t()) :: {:ok, Photo.t()} | {:error, Ecto.Changeset.t()}
  def mark_photo_synced(%Photo{} = photo, remote_path) do
    photo
    |> Photo.changeset(%{
      storage_type: "both",
      remote_path: remote_path,
      synced_at: DateTime.utc_now() |> DateTime.truncate(:second)
    })
    |> Repo.update()
  end

  @doc """
  Lists all photos that haven't been synced to remote storage.
  """
  @spec list_unsynced_photos() :: [Photo.t()]
  def list_unsynced_photos do
    Photo
    |> where([p], p.storage_type == "local" or is_nil(p.synced_at))
    |> order_by([p], asc: p.inserted_at)
    |> Repo.all()
  end

  @doc """
  Lists unsynced photos for a specific album.
  """
  @spec list_unsynced_photos(integer()) :: [Photo.t()]
  def list_unsynced_photos(album_id) do
    Photo
    |> where([p], p.album_id == ^album_id)
    |> where([p], p.storage_type == "local" or is_nil(p.synced_at))
    |> order_by([p], asc: p.inserted_at)
    |> Repo.all()
  end

  @doc """
  Counts unsynced photos.
  """
  @spec count_unsynced_photos() :: non_neg_integer()
  def count_unsynced_photos do
    Photo
    |> where([p], p.storage_type == "local" or is_nil(p.synced_at))
    |> Repo.aggregate(:count)
  end

  @doc """
  Counts synced photos (storage_type = "both" or "remote").
  """
  @spec count_synced_photos() :: non_neg_integer()
  def count_synced_photos do
    Photo
    |> where([p], p.storage_type in ["both", "remote"] and not is_nil(p.synced_at))
    |> Repo.aggregate(:count)
  end

  @doc """
  Lists photos that have been synced to remote storage before a given datetime.
  Used for cleanup of local files after sync.
  """
  @spec list_synced_photos_before(DateTime.t()) :: [Photo.t()]
  def list_synced_photos_before(cutoff) do
    Photo
    |> where([p], p.storage_type in ["both", "remote"])
    |> where([p], not is_nil(p.synced_at))
    |> where([p], p.synced_at < ^cutoff)
    |> order_by([p], asc: p.synced_at)
    |> Repo.all()
  end

  @doc """
  Lists all synced photos, ordered by sync date (oldest first).
  Used for cleanup when disk space runs low.
  """
  @spec list_synced_photos_oldest_first() :: [Photo.t()]
  def list_synced_photos_oldest_first do
    Photo
    |> where([p], p.storage_type in ["both", "remote"])
    |> where([p], not is_nil(p.synced_at))
    |> order_by([p], asc: p.synced_at)
    |> Repo.all()
  end

  @doc """
  Lists all photos with sync status information.
  Returns photos with preloaded album and uploader.
  """
  @spec list_all_photos_with_sync() :: [Photo.t()]
  def list_all_photos_with_sync do
    Photo
    |> order_by([p], [desc: p.inserted_at])
    |> preload([:uploader, :album])
    |> Repo.all()
  end

  @doc """
  Gets the total count of all photos.
  """
  @spec count_all_photos() :: non_neg_integer()
  def count_all_photos do
    Repo.aggregate(Photo, :count)
  end

  # ============================================================================
  # Preview Generation
  # ============================================================================

  @doc """
  Lists all photos that don't have a preview image generated yet.
  Checks the filesystem to determine if preview exists.
  """
  @spec list_photos_without_previews() :: [Photo.t()]
  def list_photos_without_previews do
    Photo
    |> order_by([p], asc: p.inserted_at)
    |> Repo.all()
    |> Enum.reject(fn photo ->
      preview_path = Storage.preview_path(photo.album_id, photo.uuid)
      Storage.file_exists?(preview_path)
    end)
  end
end
