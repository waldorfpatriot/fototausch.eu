# 📸 PhotoShare

A privacy-focused photo sharing app built with Phoenix LiveView. Create shareable albums, upload photos, and collaborate with friends and family — no accounts required.

## ✨ Features

### No Sign-Up Required
Just create an album and share the link. Recipients can view and contribute without creating accounts.

### Visual Collaboration
- Each contributor picks a display name
- Names are automatically assigned unique colors
- Photos show uploader's colored dot in the corner (always visible)
- Filter photos by contributor with one click
- Album name displayed in header and browser title

### Quality-First Uploads
- Drag & drop or file picker (mobile-friendly)
- Multi-file upload with progress indicators
- Up to 200 MB per file, 50 files per batch
- Preserves EXIF metadata (date, location, camera info)
- Supports JPEG, PNG, HEIC/HEIF, WebP

### Sorting & Filtering
- **Sort by upload date**: Most recent uploads first
- **Sort by date taken**: Uses EXIF data when available
- **Sort by name**: Alphabetical ordering
- **Filter by uploader**: Click any contributor to filter their photos

### Smart Downloads
- Download all photos as ZIP
- Download only others' photos (exclude your own)
- Download only your photos
- Individual photo download from lightbox

### Push Notifications
- Subscribe to album updates with one click (🔔 button)
- Get notified when new photos are synced to the album
- Works on desktop and mobile browsers
- No account or email required

### Privacy & Security
- Optional password protection (Argon2 hashing)
- Optional album expiration
- No tracking or analytics
- No third-party scripts

### Mobile Optimized
- Responsive design with large touch targets
- Native share sheet integration
- Swipe gestures in lightbox
- Clear iOS download instructions

### Performance Optimized
- **Web-optimized previews**: Lightbox shows 1920px WebP previews instead of full originals
- **Lazy generation**: Previews generated on-demand and cached
- **Background processing**: Preview images pre-generated via Oban during server idle time
- **Fast uploads**: Icon-based file list avoids reading large files for thumbnails

### Automatic Storage Management
- **Scheduled sync**: Photos automatically synced to Hetzner Storage Box every 10 minutes
- **Smart cleanup**: Local originals deleted when storage exceeds 5GB (oldest synced first)
- **On-demand fetching**: Deleted originals fetched from Hetzner when downloading
- **Configurable thresholds**: Set max/target storage size in config

## 🛠 Tech Stack

- **[Phoenix 1.7+](https://www.phoenixframework.org/)** with LiveView
- **[PostgreSQL](https://www.postgresql.org/)** for database
- **[Tailwind CSS](https://tailwindcss.com/)** for styling
- **[libvips](https://www.libvips.org/)** for image processing (via Image library)
- **[Oban](https://getoban.pro/)** for background jobs
- **Hetzner Storage Box** for file storage (SFTP)

## 🚀 Getting Started

### Prerequisites

- Elixir 1.14+
- PostgreSQL 14+
- libvips (for image processing)

```bash
# macOS
brew install libvips

# Ubuntu/Debian
sudo apt-get install libvips-dev
```

### Installation

```bash
# Clone the repository
git clone <repo-url>
cd photo_share

# Install dependencies
mix deps.get

# Create and migrate database
mix ecto.setup

# Install Node.js dependencies
cd assets && npm install && cd ..

# Start the server
mix phx.server
```

Visit [`localhost:4000`](http://localhost:4000) to create your first album.

### Environment Variables

For development, sensible defaults are used. For production, set these:

```bash
# Required (generate secrets with: mix phx.gen.secret)
SECRET_KEY_BASE=<generate with: mix phx.gen.secret>
DATABASE_URL=ecto://photo_share:password@localhost:5432/photo_share_prod
PHX_HOST=fototausch.eu
ADMIN_PASSWORD=<your admin password>

# Signing salts (generate with: mix phx.gen.secret 32)
LIVE_VIEW_SIGNING_SALT=<generate with: mix phx.gen.secret 32>
SESSION_SIGNING_SALT=<generate with: mix phx.gen.secret 32>

# Storage Box (Hetzner)
# STORAGE_MODE can be: local | remote | hybrid
STORAGE_MODE=hybrid
STORAGE_BOX_HOST=u525698.your-storagebox.de
STORAGE_BOX_USER=u525698
STORAGE_BOX_KEY_PATH=~/.ssh/hetzner_storage_box

# Storage Cleanup (optional, defaults shown)
# CLEANUP_MAX_SIZE_GB=5      # Start cleanup when uploads exceed this
# CLEANUP_TARGET_SIZE_GB=3   # Delete until below this size

# Push Notifications (optional)
# Generate with: mix run -e 'WebPushEncryption.Gen.vapid_key() |> IO.inspect()'
VAPID_PUBLIC_KEY=<your vapid public key>
VAPID_PRIVATE_KEY=<your vapid private key>
VAPID_SUBJECT=mailto:jonathan@kutscher.club
```

## 📖 Usage

### Creating an Album

1. Visit the home page
2. Enter an album name (optional) — this becomes the URL (e.g., `silvester-2025` → `/album/silvester-2025`)
   - Use the 🔄 button to generate a random name like `sunny-beach`
   - Leave empty for an auto-generated random slug
3. Optionally set a password
4. Click "Create Album" and share the link

### Uploading Photos

1. Open an album link
2. Click "Upload" or drag & drop files
3. Enter your display name (optional)
4. Photos appear instantly for all viewers

### Downloading Photos

Click the download button and choose:
- **All photos** — Everything in the album
- **Others' photos** — Exclude your uploads
- **My photos** — Only your uploads

## 🔧 Admin Panel

Access the admin panel at `/admin` to:
- View all albums and storage statistics
- Monitor sync status with remote storage
- Delete albums and their files
- **Delete individual photos** from the Files tab (with confirmation)
- **Customize theme** with Dark/Creme themes
- **View all theme colors** including backgrounds, text, accents, borders, shadows, and scrollbar colors

Requires `ADMIN_PASSWORD` environment variable.

## 📁 Project Structure

```
photo_share/
├── lib/
│   ├── photo_share/           # Business logic
│   │   ├── albums/            # Album, Photo, Uploader schemas
│   │   ├── media/             # Storage, thumbnails, previews
│   │   └── workers/           # Oban background jobs
│   └── photo_share_web/       # Web layer
│       ├── live/              # LiveView pages
│       └── controllers/       # Photo/download endpoints
├── priv/
│   └── static/uploads/        # Local file storage
└── assets/                    # CSS, JS
```

## 🚢 Deployment

### Production Server

| Setting | Value |
|---------|-------|
| Server | `root@82.165.153.194` (IPv6: `2a02:2479:94:1b00::1`) |
| SSH Alias | `photo-share-prod` |
| Domain | `fototausch.eu` |
| Storage Box | `u525698.your-storagebox.de` |
| App Location | `/opt/photo_share` |

### SSH Config (Required)

Add this to your `~/.ssh/config`:

```
Host photo-share-prod
    HostName 82.165.153.194
    User root
    IdentityFile ~/.ssh/photo_share_prod
```

### First-Time Server Setup

Run the setup script on a fresh Debian 13 server:

```bash
cd photo_share
ssh photo-share-prod 'bash -s' < deploy/setup-server.sh
```

This installs:
- Erlang & Elixir
- PostgreSQL (creates `photo_share` user and database)
- libvips (for image processing)
- Nginx configuration
- Systemd service

### Configure Environment

1. **Generate secrets** locally:
   ```bash
   mix phx.gen.secret        # SECRET_KEY_BASE
   mix phx.gen.secret 32     # LIVE_VIEW_SIGNING_SALT
   ```

2. **Create environment file** on server:
   ```bash
   ssh photo-share-prod 'nano /opt/photo_share/.env'
   ```
   Use `deploy/env.example` as a template.

3. **Copy SSH key** for Storage Box:
   ```bash
   scp ~/.ssh/hetzner_storage_box photo-share-prod:/home/photo_share/.ssh/
   ssh photo-share-prod 'chown photo_share:photo_share /home/photo_share/.ssh/hetzner_storage_box && chmod 600 /home/photo_share/.ssh/hetzner_storage_box'
   ```

4. **Get SSL certificate**:
   ```bash
   ssh photo-share-prod 'certbot --nginx -d fototausch.eu'
   ```

### Deploy Application

From your local machine:

```bash
cd photo_share
chmod +x deploy/deploy.sh
./deploy/deploy.sh
```

This will:
1. Build a production release locally
2. Upload to the server
3. Run database migrations
4. Restart the service

### Managing the Service

```bash
# Check status
ssh photo-share-prod 'systemctl status photo_share'

# View logs
ssh photo-share-prod 'journalctl -u photo_share -f'
ssh photo-share-prod 'tail -f /var/log/photo_share/*.log'

# Restart
ssh photo-share-prod 'systemctl restart photo_share'

# Stop
ssh photo-share-prod 'systemctl stop photo_share'
```

### Deployment Files

| File | Purpose |
|------|---------|
| `deploy/setup-server.sh` | One-time server setup script |
| `deploy/deploy.sh` | Build and deploy release |
| `deploy/env.example` | Environment variable template |

### Enabling Push Notifications (Optional)

To enable Web Push notifications on the production server:

1. **Generate VAPID keys** (on server or locally):
```bash
cd /opt/photo_share
./bin/photo_share eval ':crypto.generate_key(:ecdh, :prime256v1) |> then(fn {pub, priv} -> IO.puts("VAPID_PUBLIC_KEY=#{Base.url_encode64(pub, padding: false)}"); IO.puts("VAPID_PRIVATE_KEY=#{Base.url_encode64(priv, padding: false)}") end)'
```

2. **Add to `/opt/photo_share/.env`**:
```bash
VAPID_PUBLIC_KEY=<generated public key>
VAPID_PRIVATE_KEY=<generated private key>
VAPID_SUBJECT=mailto:jonathan@kutscher.club
```

3. **Restart the service**:
```bash
systemctl restart photo_share
```

> ⚠️ **Never commit actual secrets to the repository.** The values in this README are examples/defaults only.

## 🤝 Contributing

Contributions are welcome! Please read the project plan in `PLAN.md` for technical details and roadmap.

## 📄 License

[Add your license here]

