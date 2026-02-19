# 🎮 DOOM on TomTom One 3rd Edition

Running DOOM (PrBoom 2.5.0) on a TomTom One 3rd Edition GPS navigator — because *Can it run DOOM?*

![Status: Working](https://img.shields.io/badge/status-working-brightgreen)
![Device: TomTom One 3rd Edition](https://img.shields.io/badge/device-TomTom%20One%203rd%20Ed-blue)
![License: GPL](https://img.shields.io/badge/license-GPL-orange)

## Hardware

| Spec | Detail |
|------|--------|
| **Model** | TomTom One 3rd Edition (4N01.000) |
| **CPU** | Samsung S3C2443 — ARM920T @ 380MHz |
| **RAM** | 32MB |
| **Display** | 320×240 16bpp TFT touchscreen |
| **Storage** | 1GB internal flash (VFAT) |
| **SD Card** | ❌ None (no slot on this model) |
| **USB** | Mini-USB (device mode only, no host) |

## What This Project Does

This project replaces the TomTom's navigation firmware with a custom Linux distribution ([OpenTom](https://github.com/DennisdeBest/OpenTom)) and runs DOOM via PrBoom, rendered directly to the framebuffer.

Getting it to work required:

- **Kernel modifications** — enabling Virtual Terminal, Framebuffer Console, and USB Host Controller (OHCI + HID built-in)
- **SDL 1.2.15 recompilation** — adding the `fbcon` video backend (originally compiled with Nano-X only)
- **SDL source patch** — the TomTom's LCD driver rejects `FBIOPUT_VSCREENINFO` ioctl calls, so SDL was patched to gracefully fall back to the current framebuffer configuration
- **PrBoom 2.5.0 cross-compilation** — for ARM with the patched SDL
- **Custom boot scripts** — launching PrBoom on a virtual terminal with the correct environment

## Prerequisites

- A **TomTom One 3rd Edition** (4N01.xxx) — other TomTom models may work with minor adjustments
- A Linux PC (tested on Ubuntu 24.04)
- USB cable for the TomTom
- ~2GB free disk space for the build environment

> ⚠️ **IMPORTANT**: Back up your TomTom's internal storage before proceeding! Connect it via USB and copy everything from the `INTERNAL` volume.

## Build Instructions

### 1. Install Dependencies

```bash
sudo dpkg --add-architecture i386
sudo apt update
sudo apt install autoconf chrpath fluid imagemagick libglib2.0-dev libtool \
  subversion xsltproc gawk dh-autoreconf pkg-config libc6:i386 \
  libncurses5:i386 libstdc++6:i386 cmake build-essential
```

### 2. Clone and Build OpenTom

```bash
git clone https://github.com/DennisdeBest/OpenTom.git
cd OpenTom
source get_cross_env.sh
linux32 make
```

This compiles the cross-toolchain (GCC 3.3.4), kernel, and base system. It will take a while.

### 3. Apply Kernel Configuration Changes

The stock OpenTom kernel has Virtual Terminal support disabled. Apply the following changes to `kernel/.config`:

```bash
cd kernel

# Enable Virtual Terminal and Framebuffer Console
sed -i 's/# CONFIG_VT is not set/CONFIG_VT=y/' .config
echo "CONFIG_VT_CONSOLE=y" >> .config
echo "CONFIG_HW_CONSOLE=y" >> .config
echo "CONFIG_FRAMEBUFFER_CONSOLE=y" >> .config
echo "CONFIG_FONTS=y" >> .config
echo "CONFIG_FONT_8x8=y" >> .config
echo "CONFIG_FONT_8x16=y" >> .config

# Disable VGA console (ARM doesn't have one)
sed -i 's/CONFIG_VGA_CONSOLE=y/# CONFIG_VGA_CONSOLE is not set/' .config

# Build USB Host Controller and HID as built-in (not modules)
sed -i 's/CONFIG_USB_OHCI_HCD=m/CONFIG_USB_OHCI_HCD=y/' .config
sed -i 's/CONFIG_USB_HID=m/CONFIG_USB_HID=y/' .config

# Disable USB Gadget (broken on this SoC variant)
sed -i 's/CONFIG_USB_GADGET=y/# CONFIG_USB_GADGET is not set/' .config

linux32 make oldconfig
```

A pre-made kernel config is also available in this repo: [`configs/kernel_config`](configs/kernel_config).

### 4. Recompile SDL with Framebuffer Support

The stock OpenTom SDL is compiled with `--disable-video-fbcon`. We need to rebuild it:

```bash
cd build/SDL-1.2.15
make clean
./configure --prefix=$ARM_APPROOT --host=arm-linux \
  --disable-joystick --disable-cdrom --disable-alsa --disable-esd \
  --disable-pulseaudio --disable-arts --disable-nas --disable-diskaudio \
  --disable-mintaudio --disable-nasm --disable-altivec --disable-ipod \
  --disable-video-x11 --disable-video-opengl --disable-osmesa-shared \
  --disable-screensaver --disable-directx \
  --enable-video-fbcon \
  --enable-video-nanox --enable-nanox-share-memory
make && make install
```

### 5. Patch SDL for TomTom Framebuffer

The TomTom's `s3c24xx-lcd` framebuffer driver rejects attempts to change screen parameters via `FBIOPUT_VSCREENINFO`. SDL needs to be patched to handle this gracefully.

Apply the patch:

```bash
cd build/SDL-1.2.15
patch -p1 < ../../path/to/patches/sdl-fbcon-tomtom.patch
make && make install
```

Or manually edit `src/video/fbcon/SDL_fbvideo.c` — find the block around line 1058:

```c
// BEFORE (original):
if ( ioctl(console_fd, FBIOPUT_VSCREENINFO, &vinfo) < 0 ) {
    SDL_SetError("Couldn't set console screen info");
    return(NULL);
}

// AFTER (patched):
if ( ioctl(console_fd, FBIOPUT_VSCREENINFO, &vinfo) < 0 ) {
    ioctl(console_fd, FBIOGET_VSCREENINFO, &vinfo);
}
```

See [`patches/sdl-fbcon-tomtom.patch`](patches/sdl-fbcon-tomtom.patch) for the exact patch.

### 6. Cross-Compile PrBoom

```bash
cd build/prboom-2.5.0
make clean && make
arm-linux-strip src/prboom
```

### 7. Rebuild ttsystem

```bash
cd ~/OpenTom
linux32 make ttsystem
```

The resulting `build/ttsystem` should be approximately 2.1MB (larger than the stock ~2.0MB due to the added VT and framebuffer console support).

## Deployment

### File Structure on TomTom Internal Flash

```
INTERNAL/
├── ttsystem                          # Custom kernel + initramfs
└── opentom/
    ├── start.sh                      # Boot script
    ├── bin/
    │   └── prboom                    # PrBoom binary (ARM)
    ├── lib/
    │   ├── libSDL-1.2.so.0          # Patched SDL (copy of .0.11.4)
    │   ├── libSDL-1.2.so.0.11.4     # Patched SDL
    │   ├── libSDL_mixer-1.2.so.0
    │   ├── libSDL_net-1.2.so.0
    │   └── ...                       # Other shared libraries
    ├── share/
    │   └── doom/
    │       ├── doom1.wad             # DOOM shareware WAD
    │       └── prboom.wad            # PrBoom data WAD
    └── logs/                         # Debug logs (created at runtime)
```

### Step-by-Step Deployment

1. **Free up space** on the TomTom by deleting map files and TTS data:
   ```bash
   # Delete map data (~287MB) and Loquendo TTS (~65MB)
   rm -rf /media/YOUR_MOUNT/Italia/
   rm -rf /media/YOUR_MOUNT/LoquendoTTS/
   ```

2. **Copy the boot image**:
   ```bash
   cp build/ttsystem /media/YOUR_MOUNT/ttsystem
   ```

3. **Create the opentom directory structure** and copy files:
   ```bash
   mkdir -p /media/YOUR_MOUNT/opentom/{bin,lib,share/doom,logs}
   cp opentom_dist/bin/prboom /media/YOUR_MOUNT/opentom/bin/
   cp arm-sysroot/usr/lib/libSDL-1.2.so.0.11.4 /media/YOUR_MOUNT/opentom/lib/libSDL-1.2.so.0
   # Copy other required libraries from opentom_dist/lib/
   ```

4. **Copy the WAD files**:
   ```bash
   cp doom1.wad /media/YOUR_MOUNT/opentom/share/doom/
   cp prboom.wad /media/YOUR_MOUNT/opentom/share/doom/
   ```
   
   Get `doom1.wad` (shareware) from [Doomworld](https://www.doomworld.com/classicdoom/info/shareware.php) or your own DOOM installation. `prboom.wad` comes with PrBoom source.

5. **Install the boot script**:
   ```bash
   cp scripts/start.sh /media/YOUR_MOUNT/opentom/start.sh
   ```

6. **Important — VFAT symlink issue**: VFAT doesn't support symlinks. Make sure `libSDL-1.2.so.0` is an actual copy of the patched library (473KB), not the old version (243KB). If both files exist, the linker loads the wrong one.

7. **Sync and unmount**:
   ```bash
   sync
   sudo umount /media/YOUR_MOUNT
   ```

## Boot Script

The boot script ([`scripts/start.sh`](scripts/start.sh)) sets up the environment and launches PrBoom on a virtual terminal:

```bash
#! /bin/sh
export DIST=/mnt/sdcard/opentom
export HOME=$DIST
export LD_LIBRARY_PATH=$DIST/lib
export PATH=$PATH:$DIST/bin
export SDL_VIDEODRIVER=fbcon
export SDL_FBDEV=/dev/fb
export SDL_NOMOUSE=1
export TERM=linux

mount -o remount,rw /mnt/sdcard

cd /dev
ln -s fb fb0 2>/dev/null

cd $DIST/share/doom
sh -c 'exec 0</dev/tty1 1>/dev/tty1 2>/dev/tty1; exec /mnt/sdcard/opentom/bin/prboom -iwad doom1.wad -width 320 -height 240 -nosound'

sync
poweroff -f
```

### Key Details

- The internal flash mounts at `/mnt/sdcard` (not `/mnt/flash` — that's the NGFFS config partition)
- The initramfs `rc` script must reference `/mnt/sdcard/opentom` as `DIST` — edit `initramfs/etc/rc` accordingly
- `SDL_FBDEV=/dev/fb` because the TomTom's framebuffer device is `/dev/fb`, not `/dev/fb0` — we create a symlink `fb0 → fb`
- PrBoom must be launched with stdin/stdout redirected to `/dev/tty1` for SDL's fbcon driver to acquire a controlling VT
- `-nosound` is required as there's no ALSA/OSS audio configured

## Initramfs Modification

The OpenTom initramfs `rc` script needs one critical change — the `DIST` path:

```bash
# In initramfs/etc/rc, change:
DIST=/mnt/flash/opentom
# To:
DIST=/mnt/sdcard/opentom
```

This is because on the TomTom One 3rd Edition (without SD card), the internal VFAT flash is mounted at `/mnt/sdcard` by the `mount_storage` function, not at `/mnt/flash` (which is the NGFFS config partition).

## Troubleshooting

### "No available video device"
SDL was not compiled with fbcon support, or the wrong `libSDL-1.2.so.0` is being loaded. Check:
```bash
strings opentom/lib/libSDL-1.2.so.0 | grep fbcon
# Should output: FBCON_bootstrap, fbcon, etc.
```

### "Unable to open a console terminal"
The kernel doesn't have VT support. Verify `CONFIG_VT=y` and `CONFIG_FRAMEBUFFER_CONSOLE=y` in the kernel config, rebuild the kernel and `ttsystem`.

### "Couldn't set console screen info" / "could not set console screen info"
The SDL framebuffer patch hasn't been applied. The TomTom's LCD driver refuses `FBIOPUT_VSCREENINFO`. Apply the patch from `patches/sdl-fbcon-tomtom.patch`.

### "Couldn't set 640x480 video mode"
PrBoom defaults to 640x480 if no resolution is specified. Always pass `-width 320 -height 240`.

### DOOM starts but no input
The TomTom One 3rd Edition does **not** support USB Host mode. The mini-USB port is device-only. A USB keyboard via OTG adapter will not work. Touchscreen input mapping is a future development goal.

### Filesystem corruption / dirty bit warnings
Always `sync` before unmounting. If you see "Volume was not properly unmounted" warnings:
```bash
sudo fsck.vfat -a /dev/sdX
```

### ttsystem won't compile (USB gadget errors)
The S3C USB gadget drivers have undefined symbols for this SoC variant. Disable them:
```bash
sed -i 's/CONFIG_USB_GADGET=y/# CONFIG_USB_GADGET is not set/' kernel/.config
```

## Current Limitations

- **No input control** — The TomTom One 3rd Edition lacks USB Host support, so external keyboards don't work. The touchscreen is recognized (`event0`) but not yet mapped to DOOM controls. DOOM runs in demo mode.
- **No audio** — Sound is disabled (`-nosound`). The hardware has audio capability but the ALSA/OSS drivers are not configured.
- **No networking** — The USB gadget ethernet drivers don't compile for this SoC variant, so telnet access is not available.
- **Date/time** — The RTC resets to January 2000 on each boot (battery-dependent).

## Future Work

- [ ] Touchscreen-to-keyboard mapping (divide screen into control zones)
- [ ] Audio support via ALSA/OSS
- [ ] Full DOOM (non-shareware) WAD support
- [ ] Other games (Quake? ScummVM is already in OpenTom)
- [ ] Bluetooth keyboard input (the device has Bluetooth hardware)

## Technical Deep Dive

For those interested in the full debugging journey, here's what we encountered:

1. **Boot failure** — OpenTom's `rc` script had wrong paths for devices without SD card slots
2. **SDL Nano-X dependency** — Stock SDL only supported Nano-X, which crashed due to touchscreen driver incompatibility
3. **Missing VT subsystem** — `CONFIG_VT` was disabled in the stock kernel, causing SDL fbcon to fail with "Unable to open a console terminal"
4. **VGA console compilation error** — Enabling VT pulled in `vgacon.c` which references x86 PCI memory; fixed by disabling `CONFIG_VGA_CONSOLE`
5. **Framebuffer ioctl rejection** — The `s3c24xx-lcd` driver's `fb_set_par` rejects all parameter changes; SDL patched to fall back to `FBIOGET_VSCREENINFO`
6. **VFAT library confusion** — Two versions of `libSDL` with different sizes; VFAT can't do symlinks, so the linker loaded the old (smaller) one
7. **USB gadget compilation failures** — Both HS and FS gadget drivers reference undefined SoC registers; disabled entirely
8. **USB host limitation** — Despite OHCI initializing correctly in the kernel, `usbhost` reports `0` — the hardware doesn't route USB host signals to the external port

## Credits

- [OpenTom Project](https://github.com/DennisdeBest/OpenTom) — The Linux distribution for TomTom devices
- [PrBoom](https://prboom.sourceforge.net/) — Open source DOOM engine
- [id Software](https://www.idsoftware.com/) — For creating DOOM and releasing the source code
- [Raúl Balanzá](https://github.com/raulbalanza/OpenTom) — OpenTom source updates

## License

The kernel patches and build scripts in this repository are released under the GPL v2, consistent with the Linux kernel and OpenTom licensing. DOOM shareware WAD is freely distributable. PrBoom is released under the GPL.
