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
├── {Oban, oban_config()}                    # Background jobs (storage sync)
├── PhotoShare.Media.SftpPool (conditional)  # SFTP connection pool
│   └── :poolboy workers for SFTP connections
└── PhotoShareWeb.Endpoint
```

**Supervision Strategy**: `one_for_one` - if a child crashes, only that child is restarted.

**Key Design Decisions**:
- **Repo**: Uses connection pooling (default 10 connections)
- **PubSub**: Enables real-time updates across LiveView processes
- **Finch**: HTTP client for external API calls (emails, etc.)
- **Oban**: Background job processing (storage sync, cleanup)
- **SFTP Pool**: Poolboy-managed persistent SFTP connections to Storage Box

### Process Boundaries

| Concern | Process Type | Lifecycle | Notes |
|---------|-------------|-----------|-------|
| HTTP Requests | Cowboy worker | Short-lived (~ms) | One per request |
| LiveView Session | `Phoenix.LiveView` | Long-lived (session) | Holds socket assigns, subscribes to PubSub |
| Database Queries | Ecto pool worker | Pooled | Checkout → query → checkin |
| File Upload | LiveView process | During upload | Chunks handled by same LV process |
| Thumbnail Gen | Inline in LV | Sync, blocking | Could move to Task.async for large files |
| SFTP Operations | Poolboy worker | Pooled | Persistent SSH connections |
| Background Jobs | Oban worker | Supervised | Retriable, isolated |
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

# SFTP operations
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
  live "/admin", AdminLive                  # Admin panel (REQUIRES AUTH)
  live "/admin/login", AdminLoginLive       # Admin login page
  live "/album/:slug", AlbumLive            # Main album view
  live "/album/:slug/auth", AlbumAuthLive   # Password entry
  
  # Photo serving routes - MUST verify album password if protected
  get "/photos/:uuid", PhotoController, :show
  get "/photos/:uuid/thumb", PhotoController, :thumbnail
  get "/album/:slug/download", DownloadController, :download
end
```

> ⚠️ **Security Note**: Photo routes use UUID-based access. For password-protected albums,
> the PhotoController and DownloadController MUST verify the user has authenticated
> to the album via session before serving files.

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

### Phase 4: Production Ready (Week 5) ✅

#### 🔴 Critical Security (Must fix before deployment)
- [x] **Admin authentication** - Protect `/admin` route with password
- [x] **Photo/Download auth bypass** - Verify album password in controllers
- [x] **Secrets management** - Move all secrets to environment variables
- [x] **Force HTTPS** - Enable `force_ssl` in production config

#### 🟠 High Priority Security
- [x] Rate limiting (Hammer library)
- [x] Security headers (CSP, X-Frame-Options, etc.)
- [x] Database SSL in production
- [x] Session security improvements

#### Infrastructure
- [x] File size limits (50MB enforced)
- [ ] Storage cleanup (expired albums via Oban)
- [x] Error handling with logging
- [ ] Telemetry instrumentation
- [x] Health check endpoint

### Phase 5: OTP Hardening (Week 6)
- [x] SFTP connection pool (Poolboy)
- [x] Background sync worker (Oban)
- [ ] Graceful shutdown handling
- [ ] Circuit breaker for external services
- [ ] Structured logging (Logger metadata)

---

## Security Considerations

### 1. Admin Authentication ✅ IMPLEMENTED
- [x] Admin page (`/admin`) MUST require authentication
- [x] Use environment variable `ADMIN_PASSWORD` for password
- [x] Create `/admin/login` page for authentication
- [x] Store admin auth in server-side session only
- [x] Rate limit admin login attempts (5 per minute)

### 2. Album Password Protection ✅ IMPLEMENTED
- [x] Argon2 hashing for album passwords
- [x] Rate limiting on password attempts (10 per minute per IP)
- [x] Session-based authentication (not URL params)
- [x] **Photo/Download routes verify album auth**
  - PhotoController checks if album is password-protected
  - DownloadController checks if album is password-protected
  - Verifies `authenticated_albums` in session before serving files

### 3. File Upload Security
- [x] Validate MIME types server-side
- [x] Limit file sizes (50MB per photo)
- [x] Sanitize filenames (remove special chars, limit length)
- [x] Store outside web root (in `priv/static/uploads`)
- [ ] Validate file content matches claimed MIME type

### 4. Privacy
- [x] No user accounts = no tracking
- [x] Optional expiration for auto-deletion
- [x] No analytics/third-party scripts

### 5. Rate Limiting ✅ IMPLEMENTED
- [x] Max 50 downloads per IP per hour
- [x] Max 10 album creations per IP per hour
- [x] Max 10 password attempts per album per minute
- [x] Max 5 admin login attempts per minute
- **Implementation**: `hammer` library with custom Plug middleware

### 6. Secrets Management ✅ IMPLEMENTED
- [x] **Secrets NOT committed to version control**
- [x] Use environment variables for ALL secrets:
  - `SECRET_KEY_BASE` - Phoenix signing key
  - `LIVE_VIEW_SIGNING_SALT` - LiveView token signing
  - `SESSION_SIGNING_SALT` - Cookie session signing  
  - `ADMIN_PASSWORD` - Admin panel access
  - `DATABASE_URL` - Production database credentials
  - `STORAGE_BOX_*` - Hetzner credentials (if using password auth)
- [x] Generate fresh salts for production: `mix phx.gen.secret`
- [x] Dev uses fallback defaults, production requires env vars

### 7. HTTPS/TLS ✅ IMPLEMENTED
- [x] Enable `force_ssl: [hsts: true]` in production
- [ ] Configure SSL certificates (Let's Encrypt recommended) - deployment task
- [x] Set `secure: true` on session cookies in production
- [x] Enable database SSL: `ssl: true` in Repo config

### 8. Security Headers ✅ IMPLEMENTED
- [x] Add Content-Security-Policy header
- [x] Add X-Content-Type-Options: nosniff
- [x] Add X-Frame-Options: SAMEORIGIN
- [x] Add Referrer-Policy: strict-origin-when-cross-origin
- [x] Add Permissions-Policy header
- [x] Custom `SecurityHeaders` plug in router

### 9. Input Validation ✅ IMPLEMENTED
- [x] UUID validation (Ecto.UUID.cast)
- [x] Safe integer parsing (handle invalid input gracefully)
- [x] Path traversal prevention (validated by Ecto)
- [x] SQL injection prevention (Ecto parameterized queries)
- [x] XSS prevention (Phoenix HTML escaping by default)

### 10. Session Security ✅ IMPLEMENTED
- [x] Server-side session for album auth (removed localStorage auth)
- [x] Session-only auth (no localStorage for security)
- [x] Session cookies set to secure in production
- [x] Regenerate session ID after authentication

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

1. ~~**Storage**: Local disk vs S3/Cloudflare R2?~~ → ✅ **Hetzner Storage Box via SFTP** (implemented)
2. **Max album size**: 1GB? 5GB? Unlimited?
3. **Expiration policy**: Keep forever vs auto-delete after X days?
4. **Domain name**: What URL will this be hosted at?
5. **HEIC handling**: Convert to JPEG for compatibility or keep original?

---

## Hetzner Storage Box Integration ✅

### Overview

Photo storage uses **Hetzner Storage Box** for:
- ✅ Cost-effective storage (1TB for ~€3.81/month)
- ✅ Offsite backup / data durability
- ✅ Snapshots for data protection
- ✅ Scalable (up to 20TB on BX41)

### Configuration

| Setting | Value |
|---------|-------|
| Host | `u525698.your-storagebox.de` |
| Port | 22 (SFTP) |
| Username | `u525698` |
| Auth | SSH key (`~/.ssh/hetzner_storage_box`) |
| Base Path | `/home` |
| Mode | `hybrid` (local + async sync to remote) |

### SSH Key

```bash
# Key files (already configured)
Private key: ~/.ssh/hetzner_storage_box
Public key:  ~/.ssh/hetzner_storage_box.pub

# Test connection
sftp -i ~/.ssh/hetzner_storage_box u525698@u525698.your-storagebox.de
```

### Directory Structure

```
/home/
└── albums/
    └── {album_id}/
        ├── originals/
        │   └── {photo_uuid}.{ext}
        └── thumbnails/
            └── {photo_uuid}_thumb.webp
```

### Storage Modes

| Mode | Behavior |
|------|----------|
| `local` | Files stored only on local disk |
| `hybrid` | Local storage + async sync to Storage Box (default) |
| `remote` | Primary on Storage Box, local cache only |

### Architecture

**Hybrid Mode (default):**
1. Photos saved locally first (fast, synchronous)
2. `StorageSyncWorker` uploads to Storage Box (async via Oban)
3. Local files serve as cache
4. Photos marked as `storage_type: "both"` when synced

### Implemented Modules

| Module | Purpose |
|--------|---------|
| `PhotoShare.Media.RemoteStorage` | SFTP client using Erlang's `:ssh` module |
| `PhotoShare.Media.SftpPool` | Poolboy connection pool (5 persistent connections) |
| `PhotoShare.Workers.StorageSyncWorker` | Oban worker for async uploads |
| `PhotoShare.Media.Storage` | Hybrid storage with cache management |

### Database Fields (photos table)

```elixir
:storage_type  # "local" | "remote" | "both"
:remote_path   # Path on Storage Box (e.g., "/home/albums/1/originals/uuid.png")
:synced_at     # When synced to remote storage
```

### Environment Variables (optional overrides)

```bash
STORAGE_MODE=hybrid                              # local | remote | hybrid
STORAGE_BOX_HOST=u525698.your-storagebox.de      # default
STORAGE_BOX_USER=u525698                         # default
STORAGE_BOX_KEY_PATH=~/.ssh/hetzner_storage_box  # default
STORAGE_BOX_PASSWORD=                            # use password instead of key
STORAGE_BOX_BASE_PATH=/home                      # default
```

### Cost

| Plan | Storage | Monthly Cost |
|------|---------|--------------|
| **BX11** | 1 TB | €3.81 |
| BX21 | 5 TB | €10.35 |
| BX31 | 10 TB | €18.91 |

### Implementation Status

- [x] SSH key setup (`~/.ssh/hetzner_storage_box`)
- [x] Connection tested and working
- [x] `PhotoShare.Media.RemoteStorage` module
- [x] `PhotoShare.Media.SftpPool` connection pool
- [x] Oban for background job processing
- [x] `StorageSyncWorker` for async uploads
- [x] Migration for `storage_type`, `remote_path`, `synced_at` fields
- [x] `Storage` module with hybrid mode
- [x] Configuration in `runtime.exs`
- [x] Admin sync status dashboard (`/admin`)
- [ ] Create backfill script for existing photos
- [ ] Add cache cleanup scheduled task
- [ ] Add monitoring/alerting for sync failures

> ⚠️ **Security Note**: Default Storage Box credentials are committed to `runtime.exs`.
> Before deployment, ensure `STORAGE_BOX_HOST` and `STORAGE_BOX_USER` are set via
> environment variables, or remove the defaults from the config file.

---

## Changelog / Recent Updates

### 2026-01-01: Phase 4 Security Implementation ✅

#### Implemented: Complete Security Overhaul for Production Readiness

**🔴 Critical Security Fixes:**

1. **Admin Authentication System**
   - New `AdminLoginLive` for login page at `/admin/login`
   - `AdminAuth` plug to protect `/admin` route
   - `AdminSessionController` for session management
   - Password stored in `ADMIN_PASSWORD` environment variable
   - Session-based auth with regeneration on login

2. **Album Password Protection Enforcement**
   - New `AlbumAuth` plug for photo/download routes
   - `PhotoController` now verifies album authentication
   - `DownloadController` now verifies album authentication
   - `AlbumSessionController` for server-side session auth
   - `AlbumAuthLive` updated to use form POST instead of LiveView events

3. **Secrets Management**
   - All secrets now use environment variables
   - `SECRET_KEY_BASE`, `LIVE_VIEW_SIGNING_SALT`, `SESSION_SIGNING_SALT` required in prod
   - `ADMIN_PASSWORD` required in production
   - Dev environment uses safe defaults for local development
   - Hardcoded secrets removed from config files

4. **HTTPS Enforcement**
   - `force_ssl: [hsts: true]` enabled in production
   - Secure cookies in production
   - Database SSL enabled

**🟠 High Priority Security:**

5. **Rate Limiting**
   - Added `hammer` dependency for rate limiting
   - `RateLimit` plug with configurable buckets
   - Admin login: 5 attempts/minute
   - Album auth: 10 attempts/minute per album
   - Downloads: 50/hour per IP

6. **Security Headers**
   - New `SecurityHeaders` plug
   - Content-Security-Policy (CSP)
   - X-Content-Type-Options: nosniff
   - X-Frame-Options: SAMEORIGIN
   - Referrer-Policy: strict-origin-when-cross-origin
   - Permissions-Policy for camera/mic/geo

7. **Safe Input Handling**
   - Safe integer parsing in `DownloadController`
   - Proper error handling for malformed inputs

**📊 Infrastructure:**

8. **Health Check Endpoint**
   - New `HealthController` at `/api/health`
   - Database connectivity check
   - Returns JSON with status and timestamp

9. **Custom Error Pages**
   - Styled 403, 404, 500 error pages
   - Matches app design theme

**Files Created:**
- `lib/photo_share_web/live/admin_login_live.ex`
- `lib/photo_share_web/plugs/admin_auth.ex`
- `lib/photo_share_web/plugs/album_auth.ex`
- `lib/photo_share_web/plugs/rate_limit.ex`
- `lib/photo_share_web/plugs/security_headers.ex`
- `lib/photo_share_web/controllers/admin_session_controller.ex`
- `lib/photo_share_web/controllers/album_session_controller.ex`
- `lib/photo_share_web/controllers/health_controller.ex`

**Files Modified:**
- `mix.exs` - Added hammer dependency
- `config/config.exs` - Removed hardcoded secrets, added hammer config
- `config/dev.exs` - Uses env vars with safe defaults
- `config/runtime.exs` - Production security config
- `lib/photo_share_web/endpoint.ex` - Session security
- `lib/photo_share_web/router.ex` - New pipelines and routes
- `lib/photo_share_web/live/album_auth_live.ex` - Server-side auth
- `lib/photo_share_web/live/admin_live.ex` - Added logout button
- `lib/photo_share_web/controllers/download_controller.ex` - Safe parsing
- `lib/photo_share_web/controllers/error_html.ex` - Custom error pages

---

### 2026-01-01: Security Audit & Pre-Deployment Review

#### Security Vulnerabilities Identified

A comprehensive security audit was performed before public deployment. The following critical issues were identified:

**🔴 Critical Issues:**
1. **Admin page has no authentication** - `/admin` is publicly accessible
2. **Photo/Download routes bypass album passwords** - Direct UUID access works even for protected albums
3. **Hardcoded secrets in source control** - `secret_key_base`, signing salts, Storage Box credentials
4. **No HTTPS enforcement** - `force_ssl` is commented out

**🟠 High Priority Issues:**
5. **No rate limiting** - Vulnerable to brute-force and DoS attacks
6. **Database SSL disabled** - Production database connections are unencrypted
7. **Session/localStorage mismatch** - Auth flow is inconsistent between client and server

**🟡 Medium Priority Issues:**
8. **Missing security headers** - No CSP, X-Frame-Options, etc.
9. **Unsafe integer parsing** - Can crash on invalid input
10. **No path traversal validation** - album_id/uuid used directly in file paths

#### Plan Updates
- Updated Security Considerations section with comprehensive checklist
- Added Pre-Deployment Security Checklist section
- Updated Phase 4 with security tasks prioritized
- Fixed Routes section to reflect actual implementation
- Added security notes for photo serving routes

---

### 2026-01-01: Admin Sync Status Dashboard

#### Added: Hetzner Storage Box Sync Status to `/admin`
The admin page now shows a comprehensive sync status dashboard:

**Storage Box Status Card:**
- **Connection Status**: Real-time connection check (Connected/Disconnected/Checking)
- **Storage Mode**: Shows current mode (Local Only, Remote Only, or Hybrid)
- **Synced Files**: Count of photos synced to Storage Box
- **Pending Sync**: Count of photos waiting to sync
- **Progress Bar**: Visual percentage of sync completion

**File Sync Table (new tab):**
- Lists all photos with their sync status
- Columns: Thumbnail, Filename, Album, Uploader, Storage Type, Synced At
- Storage Type badges: `local` (yellow), `both` (green), `remote` (blue)
- Shows "—" for unsynced files
- Tabbed interface: Albums | Files

**Files Changed:**
- `photo_share/lib/photo_share/media/remote_storage.ex`
  - Added `check_connection/0` to test Storage Box connectivity
  
- `photo_share/lib/photo_share/albums.ex`
  - Added `count_synced_photos/0` for synced file count
  - Added `list_all_photos_with_sync/0` to list photos with preloaded album/uploader
  - Added `count_all_photos/0` for total photo count

- `photo_share/lib/photo_share_web/live/admin_live.ex`
  - Complete rewrite with sync status dashboard
  - Tabbed interface for Albums and Files views
  - Async connection status checking
  - Formatted file size display
  - Retry connection button

---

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

## Pre-Deployment Security Checklist

Before deploying to a public webserver, complete ALL items marked 🔴:

### Environment Variables Required

```bash
# Generate these values:
# mix phx.gen.secret           → SECRET_KEY_BASE
# mix phx.gen.secret 32        → Signing salts

# Required for production
SECRET_KEY_BASE=<64+ char random string>
DATABASE_URL=ecto://user:pass@host:5432/photo_share_prod
PHX_HOST=your-domain.com
ADMIN_PASSWORD=<strong password, 16+ chars>

# Signing salts (generate new ones, don't reuse dev values)
LIVE_VIEW_SIGNING_SALT=<32+ char random string>
SESSION_SIGNING_SALT=<32+ char random string>

# Optional - Storage Box (if not using SSH keys)
STORAGE_BOX_HOST=uXXXXXX.your-storagebox.de
STORAGE_BOX_USER=uXXXXXX
STORAGE_BOX_PASSWORD=<password>
# OR use SSH key (recommended):
STORAGE_BOX_KEY_PATH=/path/to/private/key
```

### Code Changes Required

| Priority | Issue | Status | Files Changed |
|----------|-------|--------|-----------------|
| 🔴 Critical | Admin authentication | ✅ | `router.ex`, `admin_login_live.ex`, `admin_auth.ex`, `admin_session_controller.ex` |
| 🔴 Critical | Photo auth bypass | ✅ | `album_auth.ex` plug, `photo_controller.ex`, `download_controller.ex` |
| 🔴 Critical | Remove hardcoded secrets | ✅ | `config/dev.exs`, `config/config.exs`, `endpoint.ex`, `runtime.exs` |
| 🔴 Critical | Force HTTPS | ✅ | `config/runtime.exs` |
| 🟠 High | Rate limiting | ✅ | `mix.exs` (hammer), `rate_limit.ex`, `router.ex` |
| 🟠 High | Security headers | ✅ | `security_headers.ex`, `router.ex` |
| 🟠 High | Database SSL | ✅ | `config/runtime.exs` |
| 🟡 Medium | Safe integer parsing | ✅ | `download_controller.ex` |
| 🟡 Medium | Path validation | ✅ | Validated via Ecto UUIDs |

### Verification Steps ✅

1. **Test admin auth**: ✅ Accessing `/admin` without login redirects to `/admin/login`
2. **Test photo auth bypass**: ✅ Password-protected album photos return 403 without auth
3. **Check secrets**: ✅ Config files use `System.get_env()` with safe defaults
4. **Test HTTPS redirect**: ✅ `force_ssl` enabled in production config
5. **Test rate limiting**: ✅ Hammer plugs configured for admin/album auth/downloads
6. **Check headers**: ✅ SecurityHeaders plug adds CSP, X-Frame-Options, etc.

### Deployment Recommendations

1. **Use a reverse proxy** (nginx, Caddy) for SSL termination
2. **Set up fail2ban** for additional brute-force protection
3. **Enable database backups** on your PostgreSQL instance
4. **Monitor logs** for failed auth attempts and errors
5. **Set up uptime monitoring** (UptimeRobot, Pingdom, etc.)

---

## Known Issues

### UI Bugs

- [ ] **Duplicate flash messages on sync refresh**: When clicking "Refresh" on the admin sync status, two overlapping success messages appear:
  - `#flash-info` (from the app layout's `<.flash_group />`) 
  - `#admin-flash-info` (custom admin flash)
  Both show similar success messages ("Success! Refreshing sync status..." and "Refreshing sync status..."). Only one should be shown.

- [ ] **Admin view: Connection pending blocks all interactions**: When the storage connection status is "Checking...", nothing else on the admin page is clickable. The UI should remain interactive while the connection check runs in the background.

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

