#!/bin/bash
#
# deploy.sh — Deploy DOOM to TomTom internal flash
#
# Usage:
#   cd OpenTom
#   bash /path/to/doom-tomtom/scripts/deploy.sh /dev/sdX
#
# Where /dev/sdX is the TomTom's USB mass storage device.
# Check with 'lsblk' after connecting the TomTom.

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"

if [ -z "$1" ]; then
    echo "Usage: $0 /dev/sdX"
    echo ""
    echo "Find the device with: lsblk | grep sd"
    echo "Or: sudo dmesg | tail -10"
    exit 1
fi

DEVICE="$1"
MOUNT_POINT="/tmp/tomtom_mount"

# Check we're in OpenTom directory
if [ ! -f "build/ttsystem" ]; then
    echo "ERROR: build/ttsystem not found."
    echo "Run this script from the OpenTom root directory after building."
    exit 1
fi

if [ ! -f "build/prboom-2.5.0/src/prboom" ]; then
    echo "ERROR: prboom binary not found."
    echo "Build PrBoom first: cd build/prboom-2.5.0 && make"
    exit 1
fi

# Check for doom1.wad
DOOM_WAD=""
for path in "build/prboom-2.5.0/doom1.wad" "doom1.wad" "$REPO_DIR/wads/doom1.wad"; do
    if [ -f "$path" ]; then
        DOOM_WAD="$path"
        break
    fi
done

if [ -z "$DOOM_WAD" ]; then
    echo "WARNING: doom1.wad not found. You'll need to copy it manually."
    echo "Download the shareware WAD from: https://www.doomworld.com/classicdoom/info/shareware.php"
fi

PRBOOM_WAD=""
for path in "build/prboom-2.5.0/data/prboom.wad" "opentom_dist/share/doom/prboom.wad" "$REPO_DIR/wads/prboom.wad"; do
    if [ -f "$path" ]; then
        PRBOOM_WAD="$path"
        break
    fi
done

echo "=== DOOM on TomTom — Deployment ==="
echo ""
echo "Device: $DEVICE"
echo "ttsystem: build/ttsystem ($(stat -c%s build/ttsystem) bytes)"
echo "prboom: build/prboom-2.5.0/src/prboom"
echo "doom1.wad: ${DOOM_WAD:-NOT FOUND}"
echo ""

# Filesystem check
echo "Running filesystem check..."
sudo fsck.vfat -a "$DEVICE" 2>/dev/null || true

# Mount
mkdir -p "$MOUNT_POINT"
sudo mount "$DEVICE" "$MOUNT_POINT"
echo "Mounted at $MOUNT_POINT"

# Create directory structure
echo "Creating directory structure..."
mkdir -p "$MOUNT_POINT/opentom/bin"
mkdir -p "$MOUNT_POINT/opentom/lib"
mkdir -p "$MOUNT_POINT/opentom/share/doom"
mkdir -p "$MOUNT_POINT/opentom/logs"

# Copy ttsystem
echo "Copying ttsystem..."
sudo cp build/ttsystem "$MOUNT_POINT/ttsystem"

# Copy prboom binary
echo "Copying prboom..."
sudo cp build/prboom-2.5.0/src/prboom "$MOUNT_POINT/opentom/bin/"

# Copy patched SDL (as the correct filename — no symlinks on VFAT!)
echo "Copying SDL library..."
sudo cp arm-sysroot/usr/lib/libSDL-1.2.so.0.11.4 "$MOUNT_POINT/opentom/lib/libSDL-1.2.so.0"

# Copy other required libraries from opentom_dist
echo "Copying libraries..."
for lib in libSDL_mixer-1.2.so.0 libSDL_net-1.2.so.0 libSDL_image-1.2.so.0 libSDL_ttf-2.0.so.0; do
    if [ -f "opentom_dist/lib/$lib" ]; then
        sudo cp "opentom_dist/lib/$lib" "$MOUNT_POINT/opentom/lib/"
    fi
done

# Copy WADs
if [ -n "$DOOM_WAD" ]; then
    echo "Copying doom1.wad..."
    sudo cp "$DOOM_WAD" "$MOUNT_POINT/opentom/share/doom/"
fi

if [ -n "$PRBOOM_WAD" ]; then
    echo "Copying prboom.wad..."
    sudo cp "$PRBOOM_WAD" "$MOUNT_POINT/opentom/share/doom/"
fi

# Copy start script
echo "Copying start.sh..."
sudo cp "$REPO_DIR/scripts/start.sh" "$MOUNT_POINT/opentom/start.sh"

# Show results
echo ""
echo "=== Deployed files ==="
ls -lR "$MOUNT_POINT/opentom/" 2>/dev/null | head -30
echo ""
echo "ttsystem: $(ls -l "$MOUNT_POINT/ttsystem" | awk '{print $5}') bytes"

# Sync and unmount
echo ""
echo "Syncing..."
sync
sudo umount "$MOUNT_POINT"

echo ""
echo "=== Deployment complete! ==="
echo "Disconnect the TomTom and power it on."
echo "DOOM should appear after the boot sequence."
