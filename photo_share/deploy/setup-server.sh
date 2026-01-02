#!/bin/bash
# =============================================================================
# PhotoShare - Server Setup Script
# =============================================================================
# Run this ONCE on a fresh Debian 13 (trixie) server to install all dependencies.
# Usage: ssh root@82.165.153.24 'bash -s' < deploy/setup-server.sh
# =============================================================================

set -e

echo "=========================================="
echo "  PhotoShare Server Setup"
echo "=========================================="

# -----------------------------------------------------------------------------
# 1. Update System
# -----------------------------------------------------------------------------
echo ""
echo "[1/8] Updating system packages..."
apt-get update -y
apt-get upgrade -y

# -----------------------------------------------------------------------------
# 2. Install Erlang & Elixir
# -----------------------------------------------------------------------------
echo ""
echo "[2/8] Installing Erlang and Elixir..."
apt-get install -y erlang elixir

# Verify installation
echo "Elixir version:"
elixir --version

# Install Hex and Rebar locally for root (will be done again for app user)
mix local.hex --force
mix local.rebar --force

# -----------------------------------------------------------------------------
# 3. Install PostgreSQL
# -----------------------------------------------------------------------------
echo ""
echo "[3/8] Installing PostgreSQL..."
apt-get install -y postgresql postgresql-contrib

# Start and enable PostgreSQL
systemctl start postgresql
systemctl enable postgresql

# Create database user and database
echo "Creating PostgreSQL user and database..."
sudo -u postgres psql -c "CREATE USER photo_share WITH PASSWORD 'photo_share_prod_password' CREATEDB;" 2>/dev/null || echo "User may already exist"
sudo -u postgres psql -c "CREATE DATABASE photo_share_prod OWNER photo_share;" 2>/dev/null || echo "Database may already exist"
sudo -u postgres psql -c "GRANT ALL PRIVILEGES ON DATABASE photo_share_prod TO photo_share;"

echo "PostgreSQL setup complete!"

# -----------------------------------------------------------------------------
# 4. Install libvips (for image processing)
# -----------------------------------------------------------------------------
echo ""
echo "[4/8] Installing libvips..."
apt-get install -y libvips-dev libvips-tools

# Verify
echo "libvips version:"
vips --version

# -----------------------------------------------------------------------------
# 5. Install Build Dependencies
# -----------------------------------------------------------------------------
echo ""
echo "[5/8] Installing build dependencies..."
apt-get install -y \
    build-essential \
    git \
    curl \
    inotify-tools \
    rsync

# -----------------------------------------------------------------------------
# 6. Create Application User & Directory
# -----------------------------------------------------------------------------
echo ""
echo "[6/8] Setting up application user and directories..."

# Create a dedicated user for running the app
if ! id "photo_share" &>/dev/null; then
    useradd --system --create-home --shell /bin/bash photo_share
    echo "Created user: photo_share"
else
    echo "User photo_share already exists"
fi

# Create app directory
mkdir -p /opt/photo_share
chown -R photo_share:photo_share /opt/photo_share

# Create uploads directory
mkdir -p /opt/photo_share/priv/static/uploads
chown -R photo_share:photo_share /opt/photo_share/priv

# Create log directory
mkdir -p /var/log/photo_share
chown -R photo_share:photo_share /var/log/photo_share

# Setup SSH keys directory for Storage Box
mkdir -p /home/photo_share/.ssh
chown -R photo_share:photo_share /home/photo_share/.ssh
chmod 700 /home/photo_share/.ssh

# Install hex/rebar for the photo_share user
sudo -u photo_share bash -c 'cd ~ && mix local.hex --force && mix local.rebar --force'

# -----------------------------------------------------------------------------
# 7. Setup Systemd Service
# -----------------------------------------------------------------------------
echo ""
echo "[7/8] Setting up systemd service..."

cat > /etc/systemd/system/photo_share.service << 'EOF'
[Unit]
Description=PhotoShare Phoenix Application
After=network.target postgresql.service
Requires=postgresql.service

[Service]
Type=simple
User=photo_share
Group=photo_share
WorkingDirectory=/opt/photo_share

# Environment file (create this with your secrets)
EnvironmentFile=/opt/photo_share/.env

# Run the release
ExecStart=/opt/photo_share/bin/photo_share start
ExecStop=/opt/photo_share/bin/photo_share stop
ExecReload=/opt/photo_share/bin/photo_share restart

# Restart policy
Restart=on-failure
RestartSec=5

# Limits
LimitNOFILE=65536

# Logging
StandardOutput=append:/var/log/photo_share/stdout.log
StandardError=append:/var/log/photo_share/stderr.log

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
echo "Systemd service installed!"

# -----------------------------------------------------------------------------
# 8. Setup Nginx (already installed, just add config)
# -----------------------------------------------------------------------------
echo ""
echo "[8/8] Setting up Nginx configuration..."

cat > /etc/nginx/sites-available/fotos.kutscher.club << 'EOF'
# PhotoShare - fotos.kutscher.club
# HTTP -> HTTPS redirect handled by certbot

upstream photo_share {
    server 127.0.0.1:4000;
}

server {
    listen 80;
    listen [::]:80;
    server_name fotos.kutscher.club;
    
    # Let's Encrypt challenge
    location /.well-known/acme-challenge/ {
        root /var/www/html;
    }
    
    # Redirect all HTTP to HTTPS
    location / {
        return 301 https://$server_name$request_uri;
    }
}

server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name fotos.kutscher.club;
    
    # SSL configuration (will be added by certbot)
    # ssl_certificate /etc/letsencrypt/live/fotos.kutscher.club/fullchain.pem;
    # ssl_certificate_key /etc/letsencrypt/live/fotos.kutscher.club/privkey.pem;
    
    # Security headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    
    # Client upload limit (for photos)
    client_max_body_size 200M;
    
    # Timeouts for uploads (increased for large files on slow connections)
    client_body_timeout 300s;
    proxy_read_timeout 300s;
    proxy_send_timeout 300s;
    
    # Gzip
    gzip on;
    gzip_types text/plain text/css application/json application/javascript text/xml application/xml;
    
    # Static files (served by Phoenix but can cache here)
    location /assets/ {
        proxy_pass http://photo_share;
        proxy_cache_valid 200 1y;
        add_header Cache-Control "public, max-age=31536000, immutable";
    }
    
    # WebSocket for LiveView
    location /live/websocket {
        proxy_pass http://photo_share;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        
        # WebSocket specific
        proxy_read_timeout 86400s;
        proxy_send_timeout 86400s;
    }
    
    # All other requests
    location / {
        proxy_pass http://photo_share;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        
        # Buffering for large uploads
        proxy_request_buffering off;
        proxy_buffering off;
    }
}
EOF

# Enable the site
ln -sf /etc/nginx/sites-available/fotos.kutscher.club /etc/nginx/sites-enabled/

# Test nginx config
nginx -t

# Reload nginx
systemctl reload nginx
echo "Nginx configured!"

# -----------------------------------------------------------------------------
# Summary
# -----------------------------------------------------------------------------
echo ""
echo "=========================================="
echo "  Setup Complete!"
echo "=========================================="
echo ""
echo "Next steps:"
echo ""
echo "1. Create the environment file on the server:"
echo "   /opt/photo_share/.env"
echo "   (See deploy/env.example for template)"
echo ""
echo "2. Copy the SSH key for Storage Box:"
echo "   scp ~/.ssh/hetzner_storage_box root@82.165.153.24:/home/photo_share/.ssh/"
echo "   ssh root@82.165.153.24 'chown photo_share:photo_share /home/photo_share/.ssh/hetzner_storage_box && chmod 600 /home/photo_share/.ssh/hetzner_storage_box'"
echo ""
echo "3. Get SSL certificate:"
echo "   certbot --nginx -d fotos.kutscher.club"
echo ""
echo "4. Deploy the application:"
echo "   ./deploy/deploy.sh"
echo ""
echo "5. Start the service:"
echo "   systemctl enable photo_share"
echo "   systemctl start photo_share"
echo ""

