#!/bin/bash
# =============================================================================
# PhotoShare - Deployment Script
# =============================================================================
# Uploads source code and builds the release ON THE SERVER.
# This is necessary because Erlang releases contain platform-specific binaries.
# Usage: ./deploy/deploy.sh
# =============================================================================

set -e

# Configuration
SERVER="photo-share-prod"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=========================================="
echo "  PhotoShare Deployment"
echo "=========================================="

# -----------------------------------------------------------------------------
# Pre-flight checks
# -----------------------------------------------------------------------------
echo ""
echo "[1/5] Pre-flight checks..."

# Check we're in the right directory
if [ ! -f "mix.exs" ]; then
    echo "Error: Run this script from the photo_share directory"
    exit 1
fi

# Check SSH connection
echo "Testing SSH connection..."
if ! ssh -q -o BatchMode=yes -o ConnectTimeout=5 $SERVER "exit" 2>/dev/null; then
    echo "Error: Cannot connect to $SERVER"
    exit 1
fi
echo "SSH connection OK"

# -----------------------------------------------------------------------------
# Package Source Code
# -----------------------------------------------------------------------------
echo ""
echo "[2/5] Packaging source code..."

SOURCE_TAR="photo_share-source.tar.gz"

# Create a clean tarball of source (excluding build artifacts)
tar --exclude='_build' \
    --exclude='deps' \
    --exclude='node_modules' \
    --exclude='.git' \
    --exclude='*.tar.gz' \
    --exclude='priv/static/uploads/*' \
    -czf "$SOURCE_TAR" \
    -C .. \
    photo_share

echo "Source packaged: $SOURCE_TAR"
ls -lh "$SOURCE_TAR"

# -----------------------------------------------------------------------------
# Upload to Server
# -----------------------------------------------------------------------------
echo ""
echo "[3/5] Uploading source and build script to server..."

scp "$SOURCE_TAR" "$SERVER:/tmp/"
scp "$SCRIPT_DIR/remote-build.sh" "$SERVER:/tmp/"
rm -f "$SOURCE_TAR"

echo "Upload complete!"

# -----------------------------------------------------------------------------
# Build on Server
# -----------------------------------------------------------------------------
echo ""
echo "[4/5] Building and deploying on server..."

ssh -t $SERVER "chmod +x /tmp/remote-build.sh && /tmp/remote-build.sh"

# -----------------------------------------------------------------------------
# Summary
# -----------------------------------------------------------------------------
echo ""
echo "=========================================="
echo "  Deployment Complete!"
echo "=========================================="
echo ""
echo "The application should now be running at:"
echo "  https://fotos.kutscher.club"
echo ""
echo "Check logs with:"
echo "  ssh $SERVER 'journalctl -u photo_share -f'"
echo "  ssh $SERVER 'tail -f /var/log/photo_share/*.log'"
echo ""
