#!/bin/bash
# =============================================================================
# PhotoShare - Remote Build Script
# =============================================================================
# This script runs ON THE SERVER to build and deploy the release.
# It is uploaded by deploy.sh and executed via ssh.
# =============================================================================

set -e

APP_NAME="photo_share"
DEPLOY_DIR="/opt/photo_share"
BUILD_DIR="/tmp/photo_share_build"
SOURCE_TAR="/tmp/photo_share-source.tar.gz"

echo "Preparing build directory..."
rm -rf $BUILD_DIR
mkdir -p $BUILD_DIR
tar -xzf $SOURCE_TAR -C $BUILD_DIR
cd $BUILD_DIR/photo_share

echo "Installing dependencies..."
export MIX_ENV=prod
mix local.hex --force
mix local.rebar --force
mix deps.get --only prod

echo "Compiling application..."
mix compile

echo "Building assets..."
mix assets.deploy

echo "Creating release..."
mix release --overwrite

echo "Build complete!"

# -----------------------------------------------------------------------------
# Deploy
# -----------------------------------------------------------------------------
echo ""
echo "Deploying..."

echo "Stopping service..."
systemctl stop $APP_NAME 2>/dev/null || echo "Service was not running"

echo "Backing up current release..."
if [ -d "$DEPLOY_DIR/bin" ]; then
    BACKUP_DIR="$DEPLOY_DIR.backup.$(date +%Y%m%d_%H%M%S)"
    cp -r "$DEPLOY_DIR" "$BACKUP_DIR"
    echo "Backup created at: $BACKUP_DIR"
    # Keep only last 3 backups
    ls -dt /opt/photo_share.backup.* 2>/dev/null | tail -n +4 | xargs rm -rf 2>/dev/null || true
fi

echo "Preserving .env and uploads..."
mkdir -p /tmp/photo_share_preserve
cp -f $DEPLOY_DIR/.env /tmp/photo_share_preserve/.env 2>/dev/null || true
# Find and preserve uploads from the photo_share app's priv directory (inside lib/photo_share-VERSION/)
UPLOADS_DIR=$(find $DEPLOY_DIR/lib -path "*/photo_share-*/priv/static/uploads" -type d 2>/dev/null | head -1)
if [ -n "$UPLOADS_DIR" ] && [ -d "$UPLOADS_DIR" ]; then
    cp -rf "$UPLOADS_DIR" /tmp/photo_share_preserve/uploads 2>/dev/null || true
    echo "Preserved uploads from: $UPLOADS_DIR"
fi

echo "Installing new release..."
rm -rf $DEPLOY_DIR/*
cp -r $BUILD_DIR/photo_share/_build/prod/rel/photo_share/* $DEPLOY_DIR/

echo "Restoring .env and uploads..."
cp -f /tmp/photo_share_preserve/.env $DEPLOY_DIR/.env 2>/dev/null || echo "No .env to restore"
# Restore uploads to the photo_share app's priv directory (specifically, not other deps)
NEW_UPLOADS_DIR=$(find $DEPLOY_DIR/lib -path "*/photo_share-*/priv/static" -type d 2>/dev/null | head -1)/uploads
if [ -d "/tmp/photo_share_preserve/uploads" ]; then
    mkdir -p "$NEW_UPLOADS_DIR"
    cp -rf /tmp/photo_share_preserve/uploads/* "$NEW_UPLOADS_DIR/" 2>/dev/null || echo "No uploads to restore"
    echo "Restored uploads to: $NEW_UPLOADS_DIR"
else
    echo "No uploads to restore"
fi
rm -rf /tmp/photo_share_preserve

echo "Setting ownership..."
chown -R photo_share:photo_share $DEPLOY_DIR

echo "Running migrations..."
# Load environment variables before running migrations
set -a
source $DEPLOY_DIR/.env
set +a
sudo -E -u photo_share $DEPLOY_DIR/bin/photo_share eval "PhotoShare.Release.migrate()"

echo "Starting service..."
systemctl start $APP_NAME

echo "Checking service status..."
sleep 3
systemctl status $APP_NAME --no-pager || true

# Cleanup
rm -rf $BUILD_DIR
rm -f $SOURCE_TAR
rm -f /tmp/remote-build.sh

echo ""
echo "Deployment complete!"

