# 📸 Private Photo Sharing - Project Plan

## Overview

A Phoenix-based photo sharing application that allows users to create shareable albums, upload photos, and collaborate with friends and family. No accounts required - just create, share, and collect memories.

---

## Core Features

### 1. Album Creation
- Generate a unique, memorable URL slug (e.g., `/album/summer-sunset-2024`)
- Optional password protection (Argon2 hashing)
- Set album expiration (optional: 7 days, 30 days, 1 year, never)

### 2. Photo Upload
- Drag & drop or file picker (mobile-friendly)
- Multi-file upload with progress indicators
- **Quality reminder modal** before upload:
  > "For best results, please upload in original quality and keep photo metadata (EXIF) intact. This preserves date, location, and camera info."
- Support for JPEG, PNG, HEIC/HEIF, WebP
- Preserve EXIF metadata (important for photo organization)
- Generate thumbnails (300px) for gallery view
- Store original files untouched

### 3. User Identification
- Before uploading, prompt for optional name
- Name stored in browser localStorage for convenience
- Each unique name gets assigned a color from a palette
- Colors persist per album (stored in database)

### 4. Gallery View
- Responsive grid of thumbnails
- Each photo bordered/tagged with uploader's color
- Uploader name displayed on hover/tap
- Click to view full-size photo
- Lightbox with swipe navigation

### 5. Download Options
When clicking download, show modal with options:
- **Download all photos** (ZIP)
- **Download others' photos only** (excludes your uploads)
- **Download my photos only**
- Individual photo download from lightbox

### 6. Sharing
- Copy link button with optional password info
- Native share API integration (works great on mobile)
- "Share via WhatsApp/Telegram/Mail" quick actions

---

## Technical Architecture

### Tech Stack
- **Phoenix 1.7+** with LiveView
- **PostgreSQL** for database
- **Tailwind CSS** for styling
- **Alpine.js** (optional, for small interactions)
- **Image processing**: `Image` (Elixir wrapper for libvips) or `Mogrify` (ImageMagick)
- **File storage**: Local disk initially, S3-compatible later

### OTP Supervision Tree

The application follows OTP principles with a clear supervision hierarchy:

```
PhotoShare.Application (one_for_one)
├── PhotoShareWeb.Telemetry
├── PhotoShare.Repo (Ecto connection pool)
├── {DNSCluster, query: dns_cluster_query}
├── {Phoenix.PubSub, name: PhotoShare.PubSub}
├── {Finch, name: PhotoShare.Finch}
├── PhotoShare.Media.SftpPoolSupervisor (future)
│   └── :poolboy workers for SFTP connections
├── {Oban, oban_config()} (future, for background jobs)
├── PhotoShare.Cache.CleanupScheduler (future, periodic cleanup)
└── PhotoShareWeb.Endpoint
```

**Supervision Strategy**: `one_for_one` - if a child crashes, only that child is restarted.

**Key Design Decisions**:
- **Repo**: Uses connection pooling (default 10 connections)
- **PubSub**: Enables real-time updates across LiveView processes
- **Finch**: HTTP client for external API calls (emails, etc.)
- **SFTP Pool** (future): Maintains persistent connections to Storage Box
- **Oban** (future): Handles async file sync, cleanup jobs

### Process Boundaries

| Concern | Process Type | Lifecycle | Notes |
|---------|-------------|-----------|-------|
| HTTP Requests | Cowboy worker | Short-lived (~ms) | One per request |
| LiveView Session | `Phoenix.LiveView` | Long-lived (session) | Holds socket assigns, subscribes to PubSub |
| Database Queries | Ecto pool worker | Pooled | Checkout → query → checkin |
| File Upload | LiveView process | During upload | Chunks handled by same LV process |
| Thumbnail Gen | Inline in LV | Sync, blocking | Could move to Task.async for large files |
| SFTP Operations | Poolboy worker | Pooled | (Future) Persistent SSH connections |
| Background Jobs | Oban worker | Supervised | (Future) Retriable, isolated |
| PubSub Broadcast | Async message | Fire-and-forget | Non-blocking notification |

### Error Handling Philosophy

Follow the Elixir "let it crash" philosophy with appropriate boundaries:

#### 1. Transient Failures (Let Supervisor Restart)
```elixir
# SFTP connection drops, database timeouts
# → Supervisor restarts the worker, retries automatically
```

#### 2. Expected Errors (Return Tagged Tuples)
```elixir
# Pattern: {:ok, result} | {:error, reason}
case Albums.create_album(attrs) do
  {:ok, album} -> handle_success(album)
  {:error, changeset} -> handle_validation_error(changeset)
end
```

#### 3. Business Logic Errors (Ecto Changesets)
```elixir
# Validation errors flow through changesets
def changeset(photo, attrs) do
  photo
  |> cast(attrs, [:uuid, :content_type, :file_size])
  |> validate_required([:uuid, :content_type])
  |> validate_content_type()  # Custom validation
end
```

#### 4. Unexpected Errors (Log, Crash, Restart)
```elixir
# Don't rescue everything - let it crash with good logging
# Supervisor ensures the system self-heals
```

#### 5. User-Facing Errors (Graceful Degradation)
```elixir
# In LiveView - show flash, log details
def handle_event("save_photos", _params, socket) do
  case process_uploads(socket) do
    {:ok, count} -> 
      {:noreply, put_flash(socket, :info, "#{count} photos uploaded!")}
    {:error, reason} ->
      Logger.error("Upload failed: #{inspect(reason)}")
      {:noreply, put_flash(socket, :error, "Upload failed. Please try again.")}
  end
end
```

### Telemetry & Observability

Instrument key operations using Telemetry for metrics and debugging:

#### Events to Emit

```elixir
# Photo uploads
:telemetry.execute(
  [:photo_share, :upload, :start],
  %{system_time: System.system_time()},
  %{album_id: album_id, file_size: size, content_type: type}
)

:telemetry.execute(
  [:photo_share, :upload, :stop],
  %{duration: duration},
  %{album_id: album_id, photo_id: photo_id, success: true}
)

# Thumbnail generation
:telemetry.execute(
  [:photo_share, :thumbnail, :generate],
  %{duration: duration},
  %{photo_id: photo_id, source_size: size}
)

# SFTP operations (future)
:telemetry.execute(
  [:photo_share, :sftp, :upload],
  %{duration: duration, bytes: size},
  %{remote_path: path, success: true}
)

# Album operations
:telemetry.execute(
  [:photo_share, :album, :create],
  %{},
  %{slug: slug, password_protected: has_password}
)
```

#### Metrics to Track

| Metric | Type | Description |
|--------|------|-------------|
| `photo_share.upload.duration` | Histogram | Upload processing time |
| `photo_share.upload.size` | Histogram | File sizes uploaded |
| `photo_share.upload.count` | Counter | Total uploads |
| `photo_share.thumbnail.duration` | Histogram | Thumbnail generation time |
| `photo_share.album.count` | Counter | Albums created |
| `photo_share.storage.bytes` | Gauge | Total storage used |
| `photo_share.sftp.pool.checkouts` | Counter | SFTP connection usage |

#### LiveDashboard Integration

The app includes Phoenix LiveDashboard at `/dev/dashboard` for development:
- Real-time metrics visualization
- Process inspection
- ETS table viewer
- Request logging

### Functional Programming Patterns Used

#### 1. Pipeline Operator (`|>`)
```elixir
photos
|> Enum.map(& &1.file_size)
|> Enum.sum()
|> format_file_size()
```

#### 2. Pattern Matching in Function Heads
```elixir
def extension(%Photo{content_type: "image/jpeg"}), do: "jpg"
def extension(%Photo{content_type: "image/png"}), do: "png"
def extension(_), do: "jpg"
```

#### 3. `with` for Happy Path
```elixir
with {:ok, album} <- fetch_album(slug),
     :ok <- check_not_expired(album),
     :ok <- check_authenticated(album, session) do
  setup_album(album, socket)
else
  {:error, :not_found} -> redirect_home(socket, "Album not found")
  {:error, :expired} -> redirect_home(socket, "Album expired")
end
```

#### 4. Tagged Tuples for Results
```elixir
@spec save_original(album_id(), uuid(), extension(), path()) ::
        {:ok, %{path: path(), size: non_neg_integer()}} | {:error, term()}
```

#### 5. Immutable State in LiveView
```elixir
# All state changes return new socket, never mutate
socket
|> assign(:photos, photos)
|> assign(:uploaders, uploaders)
|> put_flash(:info, "Upload complete!")
```

### Database Schema

```elixir
# Albums table
create table(:albums) do
  add :slug, :string, null: false           # URL-friendly identifier
  add :password_hash, :string               # Optional Argon2 hash
  add :expires_at, :utc_datetime            # Optional expiration
  add :created_at, :utc_datetime
  add :updated_at, :utc_datetime
end
create unique_index(:albums, [:slug])

# Uploaders table (per album)
create table(:uploaders) do
  add :album_id, references(:albums, on_delete: :delete_all)
  add :name, :string, null: false
  add :color, :string, null: false          # Hex color code
  add :created_at, :utc_datetime
end
create unique_index(:uploaders, [:album_id, :name])

# Photos table
create table(:photos) do
  add :album_id, references(:albums, on_delete: :delete_all)
  add :uploader_id, references(:uploaders, on_delete: :nilify_all)
  add :uuid, :uuid, null: false             # For file storage
  add :original_filename, :string
  add :content_type, :string
  add :file_size, :bigint
  add :width, :integer
  add :height, :integer
  add :taken_at, :utc_datetime              # From EXIF
  add :created_at, :utc_datetime
end
create index(:photos, [:album_id])
```

### File Storage Structure

```
uploads/
├── albums/
│   └── {album_id}/
│       ├── originals/
│       │   └── {photo_uuid}.{ext}
│       └── thumbnails/
│           └── {photo_uuid}_thumb.webp
```

### Routes

```elixir
# lib/photo_share_web/router.ex
scope "/", PhotoShareWeb do
  pipe_through :browser

  live "/", HomeLive                        # Create new album
  live "/album/:slug", AlbumLive            # Main album view
  live "/album/:slug/auth", AlbumAuthLive   # Password entry
  
  # API-like routes for file operations
  post "/album/:slug/upload", UploadController, :create
  get "/album/:slug/photos/:uuid", PhotoController, :show
  get "/album/:slug/photos/:uuid/thumb", PhotoController, :thumbnail
  get "/album/:slug/download", DownloadController, :create
end
```

### LiveView Pages

#### HomeLive (`/`)
- Hero section explaining the service
- "Create Album" button
- Optional: password field, expiration dropdown
- Generates slug and redirects to album

#### AlbumAuthLive (`/album/:slug/auth`)
- Simple password entry form
- Sets session/cookie on success
- Redirects to album view

#### AlbumLive (`/album/:slug`)
Main album interface with:
- **Header**: Album title, share button, participant count
- **Upload Zone**: Drag & drop area + file picker
- **Gallery Grid**: Thumbnails with colored borders
- **Action Bar**: Upload button, Download button
- **Lightbox**: Full-screen photo viewer

---

## UI/UX Design

### Color Palette for Uploaders
Pre-defined palette of 20 distinct, accessible colors:

```elixir
@uploader_colors [
  "#E63946", # Red
  "#2A9D8F", # Teal
  "#E9C46A", # Yellow
  "#264653", # Dark Blue
  "#F4A261", # Orange
  "#8338EC", # Purple
  "#06D6A0", # Mint
  "#118AB2", # Ocean
  "#EF476F", # Pink
  "#FFD166", # Gold
  "#073B4C", # Navy
  "#7209B7", # Violet
  "#3A86FF", # Sky Blue
  "#FB5607", # Tangerine
  "#8AC926", # Lime
  "#1982C4", # Blue
  "#6A4C93", # Grape
  "#FF006E", # Magenta
  "#FFBE0B", # Amber
  "#3D405B", # Slate
]
```

### Mobile-First Design
- Large touch targets (48px minimum)
- Bottom action bar on mobile
- Swipe gestures in lightbox
- Native share sheet integration

### Upload Flow
1. User taps "Upload" button
2. **Quality Reminder Modal** appears:
   ```
   ┌─────────────────────────────────────┐
   │  📸 Upload Your Best Quality        │
   │                                     │
   │  For the best memories:             │
   │  • Upload original/high quality     │
   │  • Keep "Include Location" on       │
   │  • Don't compress photos            │
   │                                     │
   │  Your name: [_______________]       │
   │                                     │
   │  [Select Photos]  [Cancel]          │
   └─────────────────────────────────────┘
   ```
3. File picker opens
4. Upload progress shown
5. Photos appear in gallery with user's color

---

## iPhone/iOS Photo Import - Research Findings

### The Challenge
There's **no magic format** that auto-imports multiple photos into the iOS Photos app from a browser download. iOS security prevents this.

### Best Solutions

#### Option 1: Individual Photo Save (Best UX for small sets)
- Open photo in full view
- Long-press → "Add to Photos"
- Works one at a time

#### Option 2: ZIP Download + Files App (Best for bulk)
1. Download ZIP file
2. Open in Files app
3. Extract
4. Select all → Share → "Save X Images"

**We'll help users with clear instructions:**
```
┌─────────────────────────────────────┐
│  📥 Download Complete!              │
│                                     │
│  To save to Photos:                 │
│  1. Open the Files app              │
│  2. Go to Downloads                 │
│  3. Tap the ZIP file to extract     │
│  4. Select photos → Share           │
│  5. Tap "Save Images"               │
│                                     │
│  [Open Files App]  [Done]           │
└─────────────────────────────────────┘
```

#### Option 3: Web Share API (for individual photos)
```javascript
// Share a photo directly to other apps including Photos
navigator.share({
  files: [file],
  title: 'Photo from Album'
});
```
This opens the iOS share sheet where users can "Save Image"

### Our Implementation
1. **ZIP download** for bulk (with instructions modal)
2. **Individual download** buttons in lightbox
3. **Share button** per photo using Web Share API
4. **HEIC preservation** - don't convert, iOS handles it natively

---

## Implementation Phases

### Phase 1: MVP (Week 1-2)
- [x] Phoenix project setup with LiveView
- [x] Database schema and migrations
- [x] Album creation with slug generation
- [x] Basic file upload (single + multi)
- [x] Thumbnail generation
- [x] Gallery view with thumbnails
- [x] Basic download (all as ZIP)
- [x] Typespecs on public functions
- [x] Proper error handling with `with` expressions

### Phase 2: Core Features (Week 3)
- [x] Password protection
- [x] Uploader names and colors
- [x] Quality reminder modal
- [x] Download options (filter by uploader)
- [x] Lightbox viewer
- [x] Shared ContentType module (DRY)
- [x] Pattern matching in function heads (idiomatic)

### Phase 3: Polish (Week 4)
- [x] Mobile optimization
- [ ] Share functionality
- [x] iOS download instructions
- [ ] Album expiration cleanup job
- [x] Real-time updates (LiveView PubSub)
- [x] Admin page with album management
- [x] Burger menu navigation

### Phase 4: Production Ready (Week 5)
- [ ] Rate limiting (Hammer or PlugAttack)
- [x] File size limits (50MB enforced)
- [ ] Storage cleanup (expired albums via Oban)
- [x] Error handling with logging
- [ ] Telemetry instrumentation
- [ ] Health check endpoint

### Phase 5: OTP Hardening (Week 6)
- [ ] SFTP connection pool (Poolboy)
- [ ] Background sync worker (Oban)
- [ ] Graceful shutdown handling
- [ ] Circuit breaker for external services
- [ ] Structured logging (Logger metadata)

---

## Security Considerations

1. **Password Protection**
   - Argon2 hashing for album passwords
   - Rate limiting on password attempts
   - Session-based authentication (not URL params)

2. **File Upload Security**
   - Validate MIME types server-side
   - Limit file sizes (50MB per photo, 500MB per upload batch)
   - Sanitize filenames
   - Store outside web root

3. **Privacy**
   - No user accounts = no tracking
   - Optional expiration for auto-deletion
   - No analytics/third-party scripts

4. **Rate Limiting**
   - Max 100 uploads per album per hour
   - Max 10 album creations per IP per hour

---

## Testing Patterns

### Test Organization

```
test/
├── photo_share/
│   ├── albums_test.exs           # Context tests
│   ├── albums/
│   │   ├── album_test.exs        # Schema tests
│   │   ├── photo_test.exs
│   │   └── uploader_test.exs
│   └── media/
│       ├── storage_test.exs
│       ├── thumbnail_test.exs
│       └── content_type_test.exs
├── photo_share_web/
│   ├── live/
│   │   ├── home_live_test.exs
│   │   ├── album_live_test.exs
│   │   └── admin_live_test.exs
│   └── controllers/
│       ├── photo_controller_test.exs
│       └── download_controller_test.exs
└── support/
    ├── fixtures/                  # Test images
    ├── conn_case.ex
    ├── data_case.ex
    └── factory.ex                 # ExMachina factories
```

### Testing Philosophy

#### 1. Context Tests (Unit)
Test business logic in isolation:

```elixir
defmodule PhotoShare.AlbumsTest do
  use PhotoShare.DataCase, async: true

  describe "create_album/1" do
    test "creates album with generated slug" do
      assert {:ok, album} = Albums.create_album(%{})
      assert album.slug =~ ~r/^[a-z]+-[a-z]+-[a-f0-9]{4}$/
    end

    test "hashes password when provided" do
      assert {:ok, album} = Albums.create_album(%{password: "secret"})
      assert album.password_hash != nil
      assert Album.verify_password(album, "secret")
    end
  end
end
```

#### 2. Schema Tests (Validation)
Test changesets and validations:

```elixir
defmodule PhotoShare.Albums.PhotoTest do
  use PhotoShare.DataCase, async: true

  describe "changeset/2" do
    test "validates required fields" do
      changeset = Photo.changeset(%Photo{}, %{})
      refute changeset.valid?
      assert "can't be blank" in errors_on(changeset).uuid
    end

    test "validates content type" do
      changeset = Photo.changeset(%Photo{}, %{content_type: "application/pdf"})
      assert "is not a supported image format" in errors_on(changeset).content_type
    end
  end
end
```

#### 3. LiveView Tests (Integration)
Test user interactions:

```elixir
defmodule PhotoShareWeb.AlbumLiveTest do
  use PhotoShareWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  describe "album view" do
    test "displays photos in gallery", %{conn: conn} do
      album = insert(:album)
      photo = insert(:photo, album: album)

      {:ok, view, _html} = live(conn, ~p"/album/#{album.slug}")

      assert has_element?(view, "[data-photo-uuid='#{photo.uuid}']")
    end

    test "opens lightbox on photo click", %{conn: conn} do
      album = insert(:album)
      photo = insert(:photo, album: album)

      {:ok, view, _html} = live(conn, ~p"/album/#{album.slug}")

      view |> element("[data-photo-uuid='#{photo.uuid}']") |> render_click()

      assert has_element?(view, "#lightbox")
    end
  end
end
```

#### 4. Controller Tests (HTTP)
Test file serving and downloads:

```elixir
defmodule PhotoShareWeb.PhotoControllerTest do
  use PhotoShareWeb.ConnCase, async: true

  describe "GET /photos/:uuid" do
    test "serves photo file", %{conn: conn} do
      photo = insert(:photo)
      create_test_file(photo)

      conn = get(conn, ~p"/photos/#{photo.uuid}")

      assert conn.status == 200
      assert get_resp_header(conn, "content-type") == ["image/jpeg"]
    end

    test "returns 404 for missing photo", %{conn: conn} do
      conn = get(conn, ~p"/photos/#{Ecto.UUID.generate()}")
      assert conn.status == 404
    end
  end
end
```

### Test Factories (ExMachina)

```elixir
defmodule PhotoShare.Factory do
  use ExMachina.Ecto, repo: PhotoShare.Repo

  def album_factory do
    %PhotoShare.Albums.Album{
      slug: sequence(:slug, &"test-album-#{&1}"),
      password_hash: nil,
      expires_at: nil
    }
  end

  def photo_factory do
    %PhotoShare.Albums.Photo{
      uuid: Ecto.UUID.generate(),
      original_filename: sequence(:filename, &"photo_#{&1}.jpg"),
      content_type: "image/jpeg",
      file_size: 1_000_000,
      width: 1920,
      height: 1080,
      album: build(:album)
    }
  end

  def uploader_factory do
    %PhotoShare.Albums.Uploader{
      name: sequence(:name, &"User #{&1}"),
      color: "#E63946",
      album: build(:album)
    }
  end
end
```

### Property-Based Testing (Optional)

```elixir
defmodule PhotoShare.Media.ContentTypeTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  property "extension always returns a valid string" do
    check all mime <- string(:alphanumeric) do
      ext = ContentType.extension(mime)
      assert is_binary(ext)
      assert String.length(ext) > 0
    end
  end
end
```

### Test Coverage Goals

| Module | Target | Notes |
|--------|--------|-------|
| Contexts (`Albums`) | 90%+ | Critical business logic |
| Schemas | 80%+ | Validations, helper functions |
| LiveViews | 70%+ | Key user interactions |
| Controllers | 80%+ | All endpoints |
| Media modules | 70%+ | File operations, error cases |

---

## File Structure

```
photo_share/
├── lib/
│   ├── photo_share/
│   │   ├── albums/
│   │   │   ├── album.ex
│   │   │   ├── uploader.ex
│   │   │   └── photo.ex
│   │   ├── media/
│   │   │   ├── storage.ex
│   │   │   ├── thumbnail.ex
│   │   │   └── metadata.ex
│   │   └── repo.ex
│   └── photo_share_web/
│       ├── live/
│       │   ├── home_live.ex
│       │   ├── album_live.ex
│       │   └── components/
│       │       ├── gallery.ex
│       │       ├── upload_zone.ex
│       │       └── lightbox.ex
│       ├── controllers/
│       │   ├── photo_controller.ex
│       │   └── download_controller.ex
│       └── router.ex
├── priv/
│   └── static/
│       └── uploads/  # Symlink or served separately
└── assets/
    └── css/
        └── app.css
```

---

## Quick Commands to Get Started

```bash
# Create new Phoenix project
mix phx.new photo_share --database postgres --live

cd photo_share

# Add dependencies to mix.exs:
# {:image, "~> 0.42"} - for image processing
# {:slugify, "~> 1.3"} - for URL slugs
# {:argon2_elixir, "~> 4.0"} - for password hashing

# Install dependencies
mix deps.get

# Create database
mix ecto.create

# Generate migrations
mix ecto.gen.migration create_albums
mix ecto.gen.migration create_uploaders
mix ecto.gen.migration create_photos

# Run migrations
mix ecto.migrate

# Start server
mix phx.server
```

---

## Questions to Decide

1. ~~**Storage**: Local disk vs S3/Cloudflare R2?~~ → **Decided: Hetzner Storage Box via SFTP**
2. **Max album size**: 1GB? 5GB? Unlimited?
3. **Expiration policy**: Keep forever vs auto-delete after X days?
4. **Domain name**: What URL will this be hosted at?
5. **HEIC handling**: Convert to JPEG for compatibility or keep original?

---

## Hetzner Storage Box Integration Plan

### Overview

Move photo storage from local disk to **Hetzner Storage Box** for:
- ✅ Cost-effective storage (1TB for ~€3.81/month)
- ✅ Offsite backup / data durability
- ✅ Snapshots for data protection
- ✅ Scalable (up to 20TB on BX41)

### Hetzner Storage Box Details

| Feature | Value |
|---------|-------|
| Protocols | SFTP, SCP, FTP, WebDAV, SMB/CIFS, rsync, BorgBackup |
| Recommended | **SFTP** (secure, well-supported in Erlang/Elixir) |
| Access Host | `uXXXXXX.your-storagebox.de` |
| Port | 22 (SFTP), 23 (SSH) |
| Auth | Username + password or SSH keys |

### Architecture Decision: SFTP via Erlang's `:ssh` Module

**Why SFTP over WebDAV/S3:**
- Erlang/OTP has a robust built-in `:ssh` and `:ssh_sftp` module
- No external dependencies needed
- Secure by default (SSH)
- Hetzner Storage Box works great with SFTP

**The implementation pattern:**
1. **Write-through**: Photos uploaded → processed locally → pushed to Storage Box
2. **Read-through with caching**: Thumbnails/originals fetched from Storage Box → cached locally
3. **Async uploads**: Don't block the user while pushing to remote storage

### Directory Structure on Storage Box

```
/home/
├── albums/
│   └── {album_id}/
│       ├── originals/
│       │   └── {photo_uuid}.{ext}
│       └── thumbnails/
│           └── {photo_uuid}_thumb.webp
```

### Implementation Tasks

#### Phase 1: SFTP Client Module 
Create `PhotoShare.Media.RemoteStorage` module:

```elixir
defmodule PhotoShare.Media.RemoteStorage do
  @moduledoc """
  SFTP client for Hetzner Storage Box.
  Uses Erlang's :ssh_sftp for file operations.
  """
  
  # Configuration (from runtime.exs)
  # config :photo_share, :storage_box,
  #   host: "u525698.your-storagebox.de",
  #   port: 22,
  #   username: "u525698",
  #   use SSH keys
  
  @doc "Upload a file to the Storage Box"
  def upload(local_path, remote_path)
  
  @doc "Download a file from the Storage Box"  
  def download(remote_path, local_path)
  
  @doc "Check if a file exists"
  def exists?(remote_path)
  
  @doc "Delete a file"
  def delete(remote_path)
  
  @doc "Delete a directory recursively"
  def delete_dir(remote_path)
  
  @doc "Create directory (with parents)"
  def mkdir_p(remote_path)
  
  @doc "List files in directory"
  def list_dir(remote_path)
end
```

#### Phase 2: Connection Pool
Use a connection pool to avoid opening/closing SFTP connections for each operation:

```elixir
# Add to deps:
# {:poolboy, "~> 1.5"}

defmodule PhotoShare.Media.SftpPool do
  @moduledoc """
  Connection pool for SFTP connections to Storage Box.
  Maintains a pool of 5-10 persistent connections.
  """
  
  # Checkout a connection, run operation, checkin
  def with_connection(fun)
end
```

#### Phase 3: Hybrid Storage Strategy

```elixir
defmodule PhotoShare.Media.Storage do
  @moduledoc """
  Hybrid storage: local cache + remote Storage Box.
  
  UPLOAD FLOW:
  1. Save to local temp directory
  2. Process (generate thumbnail, extract EXIF)
  3. Push original + thumbnail to Storage Box (async)
  4. Store remote paths in database
  5. Keep local copy as cache (with TTL)
  
  DOWNLOAD FLOW:
  1. Check local cache
  2. If not cached, fetch from Storage Box
  3. Cache locally for subsequent requests
  """
  
  # Local cache directory (cleared periodically)
  @cache_dir "priv/static/uploads/.cache"
  
  # Cache TTL (keep files for 1 hour after last access)
  @cache_ttl_hours 1
end
```

#### Phase 4: Configuration

```elixir
# config/runtime.exs
config :photo_share, :storage,
  # :local | :remote | :hybrid
  mode: System.get_env("STORAGE_MODE", "local") |> String.to_atom(),
  
  # Hetzner Storage Box settings
  storage_box: [
    host: System.get_env("STORAGE_BOX_HOST"),
    port: System.get_env("STORAGE_BOX_PORT", "22") |> String.to_integer(),
    username: System.get_env("STORAGE_BOX_USER"),
    password: System.get_env("STORAGE_BOX_PASSWORD"),
    base_path: System.get_env("STORAGE_BOX_BASE_PATH", "/home")
  ],
  
  # Local cache settings (for hybrid mode)
  cache: [
    enabled: true,
    path: "priv/static/uploads/.cache",
    max_size_gb: 10,
    ttl_hours: 1
  ]
```

#### Phase 5: Database Changes

Add `storage_type` to photos table to track where files are stored:

```elixir
# Migration: add_storage_fields_to_photos
alter table(:photos) do
  add :storage_type, :string, default: "local"  # "local" | "remote" | "both"
  add :remote_path, :string                      # Path on Storage Box
  add :synced_at, :utc_datetime                  # When synced to remote
end
```

#### Phase 6: Background Sync Worker

```elixir
defmodule PhotoShare.Workers.StorageSyncWorker do
  @moduledoc """
  Background worker to sync local files to Storage Box.
  Uses Oban for job processing.
  """
  use Oban.Worker
  
  # Enqueue after successful upload:
  # Oban.insert(StorageSyncWorker.new(%{photo_id: photo.id}))
  
  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"photo_id" => photo_id}}) do
    photo = Photos.get_photo!(photo_id)
    
    with :ok <- upload_original(photo),
         :ok <- upload_thumbnail(photo),
         {:ok, _photo} <- Photos.mark_synced(photo) do
      :ok
    end
  end
end
```

### File Operations Comparison

| Operation | Local Storage | Hetzner Storage Box |
|-----------|---------------|---------------------|
| Save original | `File.cp/2` | `:ssh_sftp.write_file/3` |
| Save thumbnail | `File.write/2` | `:ssh_sftp.write_file/3` |
| Read file | `File.read/1` | `:ssh_sftp.read_file/2` |
| Delete file | `File.rm/1` | `:ssh_sftp.delete/2` |
| Delete album | `File.rm_rf/1` | Recursive SFTP delete |
| Check exists | `File.exists?/1` | `:ssh_sftp.read_file_info/2` |

### Erlang SFTP Example (Idiomatic Elixir)

```elixir
defmodule PhotoShare.Media.RemoteStorage do
  @moduledoc """
  SFTP client for Hetzner Storage Box using Erlang's :ssh module.
  Follows Elixir patterns: with expressions, tagged tuples, proper cleanup.
  """

  require Logger

  @type connection :: {pid(), pid()}  # {ssh_conn, sftp_channel}

  @spec connect() :: {:ok, connection()} | {:error, term()}
  def connect do
    config = Application.get_env(:photo_share, :storage_box)
    
    with {:ok, conn} <- start_ssh_connection(config),
         {:ok, channel} <- start_sftp_channel(conn) do
      {:ok, {conn, channel}}
    else
      {:error, reason} = error ->
        Logger.error("Failed to connect to Storage Box: #{inspect(reason)}")
        error
    end
  end

  @spec upload(String.t(), String.t()) :: :ok | {:error, term()}
  def upload(local_path, remote_path) do
    with {:ok, {conn, channel}} <- connect(),
         {:ok, content} <- File.read(local_path),
         :ok <- ensure_remote_dir(channel, remote_path),
         :ok <- write_remote_file(channel, remote_path, content) do
      cleanup(conn, channel)
      :ok
    else
      {:error, reason} = error ->
        Logger.error("Upload failed for #{local_path}: #{inspect(reason)}")
        error
    end
  end

  # Private helpers with clear responsibilities

  defp start_ssh_connection(config) do
    host = config[:host] |> to_charlist()
    port = config[:port] || 22
    user = config[:username] |> to_charlist()
    pass = config[:password] |> to_charlist()

    :ssh.connect(host, port, [
      user: user,
      password: pass,
      silently_accept_hosts: true,
      user_interaction: false,
      connect_timeout: 10_000
    ])
  end

  defp start_sftp_channel(conn) do
    case :ssh_sftp.start_channel(conn) do
      {:ok, channel} -> {:ok, channel}
      {:error, reason} ->
        :ssh.close(conn)
        {:error, {:sftp_channel_failed, reason}}
    end
  end

  defp ensure_remote_dir(channel, remote_path) do
    remote_dir = Path.dirname(remote_path)
    mkdir_p(channel, remote_dir)
    :ok
  end

  defp write_remote_file(channel, remote_path, content) do
    case :ssh_sftp.write_file(channel, to_charlist(remote_path), content) do
      :ok -> :ok
      {:error, reason} -> {:error, {:write_failed, reason}}
    end
  end

  defp mkdir_p(channel, path) do
    path
    |> Path.split()
    |> Enum.reduce("", fn part, acc ->
      current = Path.join(acc, part)
      # Ignore errors - directory might already exist
      :ssh_sftp.make_dir(channel, to_charlist(current))
      current
    end)
  end

  defp cleanup(conn, channel) do
    :ssh_sftp.stop_channel(channel)
    :ssh.close(conn)
  end
end
```

**Key Elixir Patterns Used:**
- `with` for happy-path chaining
- Tagged tuples `{:ok, _}` / `{:error, _}` for results
- `@spec` for documentation and Dialyzer
- Logger for observability
- Small, focused private functions

### Migration Strategy

1. **Phase A: Dual-write** (new uploads go to both local + remote)
2. **Phase B: Backfill** (migrate existing photos to Storage Box)
3. **Phase C: Primary remote** (serve from Storage Box, local as cache only)
4. **Phase D: Cleanup** (remove local-only storage code)

### Environment Variables

```bash
# .env or fly.io secrets
STORAGE_MODE=hybrid                           # local | remote | hybrid
STORAGE_BOX_HOST=uXXXXXX.your-storagebox.de
STORAGE_BOX_PORT=22
STORAGE_BOX_USER=uXXXXXX
STORAGE_BOX_PASSWORD=your-password
STORAGE_BOX_BASE_PATH=/home
```

### Cost Estimate

| Plan | Storage | Monthly Cost | Per GB |
|------|---------|--------------|--------|
| BX11 | 1 TB | €3.81 | €0.0037 |
| BX21 | 5 TB | €10.35 | €0.0021 |
| BX31 | 10 TB | €18.91 | €0.0019 |
| BX41 | 20 TB | €36.43 | €0.0018 |

For a photo sharing app, **BX11 (1TB)** is a great starting point at ~€4/month.

### Dependencies to Add

```elixir
# mix.exs
defp deps do
  [
    # ... existing deps ...
    {:oban, "~> 2.17"},      # Background job processing
    {:poolboy, "~> 1.5"},    # Connection pooling
  ]
end
```

### Implementation Checklist

- [ ] Order Hetzner Storage Box (BX11 recommended to start)
- [ ] Enable SFTP access in Hetzner Robot panel
- [ ] Set up SSH key or note password
- [ ] Create `PhotoShare.Media.RemoteStorage` module
- [ ] Create `PhotoShare.Media.SftpPool` connection pool
- [ ] Add Oban for background job processing
- [ ] Create `StorageSyncWorker` for async uploads
- [ ] Add migration for `storage_type`, `remote_path`, `synced_at` fields
- [ ] Update `Storage` module with hybrid mode
- [ ] Add local cache cleanup task
- [ ] Add configuration in `runtime.exs`
- [ ] Create backfill script for existing photos
- [ ] Add monitoring/alerting for sync failures
- [ ] Test download/serve from Storage Box
- [ ] Update delete flows to remove from Storage Box

---

## Changelog / Recent Updates

### 2026-01-01: Admin Page & Navigation

#### Added: Album Management Page (`/admin`)
- **Stats Dashboard**: Shows total albums, total photos, and storage used
- **Album List**: Each album displays slug, photo count, file size, and relative time since creation
- **Actions per Album**:
  - Copy link button (copies album URL to clipboard)
  - Open in new tab button
  - Delete button with confirmation dialog
- **Password Badge**: Albums with passwords show a 🔒 indicator

#### Added: Burger Menu Navigation
- Hamburger menu icon in top-right corner of all pages
- Menu items: "Create Album" and "Album Management"
- Current page is highlighted in purple
- Click-away and Escape key to close
- Available on Home, Admin, and Album pages

#### File Storage Location
Photo files are stored at:
```
photo_share/priv/static/uploads/albums/{album_id}/
├── originals/
│   └── {photo_uuid}.{ext}
└── thumbnails/
    └── {photo_uuid}_thumb.webp
```

**Important**: When deleting an album through the admin page, all associated files are also permanently deleted from disk via `File.rm_rf/1`.

---

### 2026-01-01: Bug Fixes & UX Improvements

#### Fixed: Duplicate Element IDs Causing Console Errors
- **Issue**: "Multiple IDs detected: flash-info" warnings flooding the console
- **Cause**: The `app.html.heex` layout renders `<.flash_group />` which creates `flash-info` and `flash-error` IDs. The `album_live.ex` had custom flash elements with the same IDs.
- **Fix**: Renamed custom flash IDs to `album-flash-info` and `album-flash-error` in `album_live.ex`

#### Fixed: `createObjectURL` TypeError Causing Slowdowns
- **Issue**: "Uncaught TypeError: Failed to execute 'createObjectURL' on 'URL'" errors
- **Cause**: `.live_img_preview` was called for ALL upload entries, including invalid ones with `too_large` errors. Invalid entries don't have usable file data.
- **Fix**: Conditionally render `.live_img_preview` only for valid entries. Invalid entries now show an error icon instead.

#### Added: "Remember Me" Feature for Uploader Names
- **Feature**: Checkbox in quality reminder modal: "I understand, don't show this again"
- **Behavior**: 
  - When checked with a name provided, the name is cached in `localStorage`
  - On subsequent visits, the quality reminder modal is automatically skipped
  - User goes directly to the upload modal with their cached name
- **UX Detail**: Checkbox only appears when a name is entered (no point caching empty names)

**Files Changed:**
- `photo_share/lib/photo_share_web/live/album_live.ex`
  - Added `phx-hook="CacheUploaderName"` to main container
  - Added `handle_event("load_cached_uploader", ...)` to receive cached name
  - Added `handle_event("update_uploader_name", ...)` to track name input changes
  - Modified `handle_event("open_upload_modal", ...)` to skip reminder if cached
  - Modified `handle_event("confirm_quality_reminder", ...)` to handle checkbox
  - Added conditional checkbox render based on name input
  - Fixed image preview for invalid entries

- `photo_share/assets/js/app.js`
  - Added `CacheUploaderName` hook for localStorage integration

---

## Summary

This plan creates a **privacy-focused, no-account-needed** photo sharing service. Key differentiators:

- ✅ No sign-up required
- ✅ Optional password protection
- ✅ Visual color-coding of contributors
- ✅ Quality-first approach with reminders
- ✅ Smart download options
- ✅ Mobile-optimized with clear iOS instructions

Ready to start building! 🚀

