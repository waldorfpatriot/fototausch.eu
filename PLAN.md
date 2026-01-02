# 📸 PhotoShare - Development Plan

> Internal development documentation. For user-facing docs, see [README.md](README.md).

---

## Table of Contents

- [Implementation Status](#implementation-status)
- [Technical Architecture](#technical-architecture)
- [Database Schema](#database-schema)
- [Routes & Pages](#routes--pages)
- [Security](#security)
- [Testing](#testing)
- [Storage Integration](#storage-integration)
- [Known Issues](#known-issues)
- [Changelog](#changelog)

---

## Implementation Status

### Phase 1: MVP ✅
- [x] Phoenix project setup with LiveView
- [x] Database schema and migrations
- [x] Album creation with slug generation
- [x] Basic file upload (single + multi)
- [x] Thumbnail generation
- [x] Gallery view with thumbnails
- [x] Basic download (all as ZIP)
- [x] Typespecs on public functions
- [x] Proper error handling with `with` expressions

### Phase 2: Core Features ✅
- [x] Password protection
- [x] Uploader names and colors
- [x] Quality reminder modal
- [x] Download options (filter by uploader)
- [x] Lightbox viewer
- [x] Shared ContentType module (DRY)
- [x] Pattern matching in function heads

### Phase 3: Polish ✅
- [x] Mobile optimization
- [x] iOS download instructions
- [x] Real-time updates (LiveView PubSub)
- [x] Admin page with album management
- [x] Burger menu navigation
- [ ] Share functionality
- [ ] Album expiration cleanup job

### Phase 4: Production Ready ✅
- [x] Admin authentication
- [x] Photo/Download auth bypass fix
- [x] Secrets management
- [x] Force HTTPS
- [x] Rate limiting (Hammer)
- [x] Security headers (CSP, X-Frame-Options)
- [x] Database SSL
- [x] Session security
- [x] File size limits (50MB)
- [x] Health check endpoint
- [ ] Storage cleanup (expired albums via Oban)
- [ ] Telemetry instrumentation

### Phase 5: OTP Hardening
- [x] SFTP connection pool (Poolboy)
- [x] Background sync worker (Oban)
- [ ] Graceful shutdown handling
- [ ] Circuit breaker for external services
- [ ] Structured logging (Logger metadata)

---

## Technical Architecture

### OTP Supervision Tree

```
PhotoShare.Application (one_for_one)
├── PhotoShareWeb.Telemetry
├── PhotoShare.Repo (Ecto connection pool)
├── {DNSCluster, query: dns_cluster_query}
├── {Phoenix.PubSub, name: PhotoShare.PubSub}
├── {Finch, name: PhotoShare.Finch}
├── {Oban, oban_config()}
├── PhotoShare.Media.SftpPool (conditional)
│   └── :poolboy workers for SFTP connections
└── PhotoShareWeb.Endpoint
```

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

1. **Transient Failures** → Supervisor restarts worker
2. **Expected Errors** → Return `{:ok, result} | {:error, reason}`
3. **Business Logic Errors** → Ecto Changesets
4. **Unexpected Errors** → Log, crash, restart
5. **User-Facing Errors** → Flash messages, graceful degradation

### Functional Patterns Used

- Pipeline operator (`|>`)
- Pattern matching in function heads
- `with` for happy path
- Tagged tuples for results
- Immutable state in LiveView

---

## Database Schema

```elixir
# Albums table
create table(:albums) do
  add :slug, :string, null: false
  add :password_hash, :string
  add :expires_at, :utc_datetime
  timestamps()
end
create unique_index(:albums, [:slug])

# Uploaders table
create table(:uploaders) do
  add :album_id, references(:albums, on_delete: :delete_all)
  add :name, :string, null: false
  add :color, :string, null: false
  timestamps()
end
create unique_index(:uploaders, [:album_id, :name])

# Photos table
create table(:photos) do
  add :album_id, references(:albums, on_delete: :delete_all)
  add :uploader_id, references(:uploaders, on_delete: :nilify_all)
  add :uuid, :uuid, null: false
  add :original_filename, :string
  add :content_type, :string
  add :file_size, :bigint
  add :width, :integer
  add :height, :integer
  add :taken_at, :utc_datetime
  add :storage_type, :string, default: "local"  # local | remote | both
  add :remote_path, :string
  add :synced_at, :utc_datetime
  timestamps()
end
create index(:photos, [:album_id])
```

---

## Routes & Pages

```elixir
scope "/", PhotoShareWeb do
  pipe_through :browser

  live "/", HomeLive                        # Create new album
  live "/admin", AdminLive                  # Admin panel (REQUIRES AUTH)
  live "/admin/login", AdminLoginLive       # Admin login
  live "/album/:slug", AlbumLive            # Main album view
  live "/album/:slug/auth", AlbumAuthLive   # Password entry
  
  # Photo serving (verify album password if protected)
  get "/photos/:uuid", PhotoController, :show
  get "/photos/:uuid/thumb", PhotoController, :thumbnail
  get "/album/:slug/download", DownloadController, :download
  
  # Health check
  get "/api/health", HealthController, :index
end
```

### LiveView Pages

| Route | Component | Purpose |
|-------|-----------|---------|
| `/` | `HomeLive` | Album creation form |
| `/admin` | `AdminLive` | Album management, sync status |
| `/admin/login` | `AdminLoginLive` | Admin authentication |
| `/album/:slug` | `AlbumLive` | Gallery, upload, lightbox |
| `/album/:slug/auth` | `AlbumAuthLive` | Password entry for protected albums |

---

## Security

### Implemented Protections

| Category | Implementation |
|----------|----------------|
| Admin Auth | Password via `ADMIN_PASSWORD` env var, session-based |
| Album Passwords | Argon2 hashing, server-side session verification |
| Rate Limiting | Hammer library with IP-based buckets |
| Security Headers | CSP, X-Frame-Options, X-Content-Type-Options, Referrer-Policy |
| HTTPS | `force_ssl: [hsts: true]` in production |
| Database | SSL enabled, parameterized queries (Ecto) |
| Sessions | Server-side only, secure cookies in production |
| File Uploads | MIME validation, 50MB limit, sanitized filenames |

### Rate Limits

| Action | Limit |
|--------|-------|
| Admin login | 5 attempts/minute |
| Album password | 10 attempts/minute per album |
| Downloads | 50/hour per IP |
| Album creation | 10/hour per IP |

### Required Environment Variables (Production)

```bash
SECRET_KEY_BASE=<64+ char random string>
DATABASE_URL=ecto://user:pass@host:5432/photo_share_prod
PHX_HOST=your-domain.com
ADMIN_PASSWORD=<strong password>
LIVE_VIEW_SIGNING_SALT=<32+ char string>
SESSION_SIGNING_SALT=<32+ char string>
```

---

## Testing

### Test Structure

```
test/
├── photo_share/
│   ├── albums_test.exs           # Context tests
│   ├── albums/                   # Schema tests
│   └── media/                    # Storage, thumbnails
├── photo_share_web/
│   ├── live/                     # LiveView tests
│   └── controllers/              # Controller tests
└── support/
    ├── fixtures/                 # Test images
    └── factory.ex                # ExMachina factories
```

### Coverage Targets

| Module | Target |
|--------|--------|
| Contexts | 90%+ |
| Schemas | 80%+ |
| LiveViews | 70%+ |
| Controllers | 80%+ |

---

## Storage Integration

### Hetzner Storage Box (SFTP)

| Setting | Value |
|---------|-------|
| Host | `u525698.your-storagebox.de` |
| Port | 22 |
| Auth | SSH key (`~/.ssh/hetzner_storage_box`) |
| Mode | `hybrid` (local + async sync) |

### Storage Modes

| Mode | Behavior |
|------|----------|
| `local` | Files on local disk only |
| `hybrid` | Local + async sync to Storage Box |
| `remote` | Primary on Storage Box, local cache |

### Directory Structure

```
/home/albums/{album_id}/
├── originals/
│   └── {photo_uuid}.{ext}
└── thumbnails/
    └── {photo_uuid}_thumb.webp
```

### Modules

| Module | Purpose |
|--------|---------|
| `PhotoShare.Media.RemoteStorage` | SFTP client |
| `PhotoShare.Media.SftpPool` | Poolboy connection pool |
| `PhotoShare.Workers.StorageSyncWorker` | Oban async uploads |
| `PhotoShare.Media.Storage` | Hybrid storage logic |

---

## Known Issues

### UI Bugs

- [ ] **Duplicate flash messages on sync refresh**: Both `#flash-info` and `#admin-flash-info` show overlapping messages
- [ ] **Admin view: Connection pending blocks interactions**: UI should remain interactive during async connection check

### TODO

- [ ] Share functionality (Web Share API)
- [ ] Album expiration cleanup job (Oban scheduled)
- [ ] Telemetry instrumentation
- [ ] Graceful shutdown handling
- [ ] Circuit breaker for SFTP
- [ ] Backfill script for existing photos
- [ ] Cache cleanup scheduled task

---

## Changelog

### 2026-01-01: Phase 4 Security Implementation

**Critical Security Fixes:**
- Admin authentication system (`AdminLoginLive`, `AdminAuth` plug)
- Album password enforcement in photo/download controllers
- Secrets moved to environment variables
- HTTPS enforcement enabled

**High Priority:**
- Rate limiting with Hammer
- Security headers plug
- Database SSL
- Session security improvements

**Infrastructure:**
- Health check endpoint at `/api/health`
- Custom error pages (403, 404, 500)

### 2026-01-01: Admin Dashboard

- Storage Box sync status display
- Tabbed interface (Albums | Files)
- Real-time connection status
- Album management with delete

### 2026-01-01: Bug Fixes

- Fixed duplicate element IDs causing console errors
- Fixed `createObjectURL` TypeError for invalid uploads
- Added "Remember Me" feature for uploader names

---

## Design Decisions

### Uploader Color Palette

20 distinct, accessible colors assigned to uploaders:

```elixir
@uploader_colors [
  "#E63946", "#2A9D8F", "#E9C46A", "#264653", "#F4A261",
  "#8338EC", "#06D6A0", "#118AB2", "#EF476F", "#FFD166",
  "#073B4C", "#7209B7", "#3A86FF", "#FB5607", "#8AC926",
  "#1982C4", "#6A4C93", "#FF006E", "#FFBE0B", "#3D405B"
]
```

### iOS Photo Import

No magic format for auto-import. Solutions:
1. Individual photo save (long-press → "Add to Photos")
2. ZIP download + Files app extraction
3. Web Share API for share sheet

### Open Questions

- Max album size: 1GB? 5GB? Unlimited?
- Expiration policy: Keep forever vs auto-delete?
- HEIC handling: Convert to JPEG or keep original?
