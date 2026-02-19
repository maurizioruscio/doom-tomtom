#!/bin/bash
#
# apply_patches.sh — Apply all necessary patches for DOOM on TomTom
#
# Usage:
#   cd OpenTom
#   bash /path/to/doom-tomtom/scripts/apply_patches.sh
#
# This script:
#   1. Patches the kernel config (VT, fbcon, USB, disable gadget)
#   2. Patches SDL to handle TomTom's framebuffer driver
#   3. Patches the initramfs rc script for correct paths
#   4. Rebuilds everything

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"

# Check we're in the OpenTom directory
if [ ! -f "Makefile" ] || [ ! -d "kernel" ]; then
    echo "ERROR: Run this script from the OpenTom root directory."
    echo "Usage: cd OpenTom && bash $0"
    exit 1
fi

echo "=== DOOM on TomTom — Patch Script ==="
echo ""

# -----------------------------------------------
# 1. Kernel config
# -----------------------------------------------
echo "[1/4] Patching kernel config..."

cd kernel

# Backup
cp .config .config.bak.doom

# Enable VT and Framebuffer Console
sed -i 's/# CONFIG_VT is not set/CONFIG_VT=y/' .config

# Add new options (append, oldconfig will sort them)
grep -q "CONFIG_VT_CONSOLE" .config || echo "CONFIG_VT_CONSOLE=y" >> .config
grep -q "CONFIG_HW_CONSOLE" .config || echo "CONFIG_HW_CONSOLE=y" >> .config
grep -q "CONFIG_FRAMEBUFFER_CONSOLE" .config || echo "CONFIG_FRAMEBUFFER_CONSOLE=y" >> .config
grep -q "^CONFIG_FONTS=" .config || echo "CONFIG_FONTS=y" >> .config
grep -q "CONFIG_FONT_8x8" .config || echo "CONFIG_FONT_8x8=y" >> .config
grep -q "CONFIG_FONT_8x16" .config || echo "CONFIG_FONT_8x16=y" >> .config

# Disable VGA console (causes x86 build errors on ARM)
sed -i 's/CONFIG_VGA_CONSOLE=y/# CONFIG_VGA_CONSOLE is not set/' .config

# USB OHCI and HID as built-in
sed -i 's/CONFIG_USB_OHCI_HCD=m/CONFIG_USB_OHCI_HCD=y/' .config
sed -i 's/CONFIG_USB_HID=m/CONFIG_USB_HID=y/' .config

# Disable broken USB Gadget
sed -i 's/CONFIG_USB_GADGET=y/# CONFIG_USB_GADGET is not set/' .config
sed -i 's/CONFIG_USB_GADGET_S3C_HS=y/# CONFIG_USB_GADGET_S3C_HS is not set/' .config
sed -i 's/CONFIG_USB_GADGET_S3C_FS=y/# CONFIG_USB_GADGET_S3C_FS is not set/' .config
sed -i 's/CONFIG_USB_ETH=m/# CONFIG_USB_ETH is not set/' .config
sed -i 's/CONFIG_USB_ETH=y/# CONFIG_USB_ETH is not set/' .config
sed -i 's/CONFIG_USB_ETH_RNDIS=y/# CONFIG_USB_ETH_RNDIS is not set/' .config
sed -i 's/CONFIG_USB_GADGET_DEBUG_FILES=y/# CONFIG_USB_GADGET_DEBUG_FILES is not set/' .config
sed -i 's/CONFIG_USB_GADGET_DUALSPEED=y/# CONFIG_USB_GADGET_DUALSPEED is not set/' .config

echo "  Kernel config patched. Running oldconfig..."
linux32 make oldconfig < /dev/null

cd ..
echo "  Done."

# -----------------------------------------------
# 2. SDL fbcon patch
# -----------------------------------------------
echo "[2/4] Patching SDL for TomTom framebuffer..."

SDL_FILE="build/SDL-1.2.15/src/video/fbcon/SDL_fbvideo.c"

if [ ! -f "$SDL_FILE" ]; then
    echo "  SDL source not found. Run 'linux32 make' first to extract sources."
    exit 1
fi

# Check if already patched
if grep -q "TomTom S3C24XX LCD driver" "$SDL_FILE"; then
    echo "  SDL already patched, skipping."
else
    cp "$SDL_FILE" "${SDL_FILE}.bak.doom"

    python3 << 'PYEOF'
import sys

with open("build/SDL-1.2.15/src/video/fbcon/SDL_fbvideo.c", "r") as f:
    lines = f.readlines()

patched = False
for i, line in enumerate(lines):
    if ('SDL_SetError("Couldn\'t set console screen info")' in line and
        i > 1050 and i < 1070):
        # Replace SDL_SetError line
        lines[i] = '\t\t\t\tioctl(console_fd, FBIOGET_VSCREENINFO, &vinfo); /* TomTom S3C24XX LCD driver rejects changes - fallback */\n'
        # Replace return(NULL) on next line
        if i + 1 < len(lines) and 'return(NULL)' in lines[i + 1]:
            lines[i + 1] = '\t\t\t\t/* patched: continue with current fb config */\n'
        patched = True
        break

if patched:
    with open("build/SDL-1.2.15/src/video/fbcon/SDL_fbvideo.c", "w") as f:
        f.writelines(lines)
    print("  SDL patched successfully.")
else:
    print("  WARNING: Could not find patch target in SDL source.")
    sys.exit(1)
PYEOF
fi

# -----------------------------------------------
# 3. Initramfs rc path fix
# -----------------------------------------------
echo "[3/4] Fixing initramfs rc path..."

RC_FILE="initramfs/etc/rc"
if grep -q "DIST=/mnt/flash/opentom" "$RC_FILE"; then
    sed -i 's|DIST=/mnt/flash/opentom|DIST=/mnt/sdcard/opentom|g' "$RC_FILE"
    echo "  Changed DIST from /mnt/flash to /mnt/sdcard."
elif grep -q "DIST=/mnt/sdcard/opentom" "$RC_FILE"; then
    echo "  Already patched, skipping."
else
    echo "  WARNING: Could not find DIST path in rc script."
fi

# -----------------------------------------------
# 4. Recompile SDL
# -----------------------------------------------
echo "[4/4] Recompiling SDL with fbcon support..."

cd build/SDL-1.2.15
make clean 2>/dev/null || true
./configure --prefix=$ARM_APPROOT --host=arm-linux \
    --disable-joystick --disable-cdrom --disable-alsa --disable-esd \
    --disable-pulseaudio --disable-arts --disable-nas --disable-diskaudio \
    --disable-mintaudio --disable-nasm --disable-altivec --disable-ipod \
    --disable-video-x11 --disable-video-opengl --disable-osmesa-shared \
    --disable-screensaver --disable-directx \
    --enable-video-fbcon \
    --enable-video-nanox --enable-nanox-share-memory > /dev/null
make -j$(nproc) > /dev/null
make install > /dev/null
cd ../..

echo ""
echo "=== All patches applied! ==="
echo ""
echo "Next steps:"
echo "  1. Rebuild PrBoom:  cd build/prboom-2.5.0 && make clean && make && arm-linux-strip src/prboom"
echo "  2. Rebuild ttsystem: linux32 make ttsystem"
echo "  3. Deploy to TomTom (see README.md)"
