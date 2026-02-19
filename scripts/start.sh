#! /bin/sh
#
# start.sh — DOOM on TomTom One 3rd Edition
# Place this file at: INTERNAL/opentom/start.sh
#
# This script is called by the OpenTom initramfs rc script after boot.
# It sets up the environment and launches PrBoom on the framebuffer.

export DIST=/mnt/sdcard/opentom
export HOME=$DIST
export LD_LIBRARY_PATH=$DIST/lib
export PATH=$PATH:$DIST/bin
export SDL_VIDEODRIVER=fbcon
export SDL_FBDEV=/dev/fb
export SDL_NOMOUSE=1
export TERM=linux

# Remount flash read-write for logging
mount -o remount,rw /mnt/sdcard

# Create log directory
mkdir -p $DIST/logs

LOG=$DIST/logs/debug.log
echo "=== DOOM ON TOMTOM ===" > $LOG
date >> $LOG

# Create fb0 symlink (SDL expects /dev/fb0, TomTom has /dev/fb)
cd /dev
ln -s fb fb0 2>/dev/null

# Set framebuffer to native resolution with double buffer
fbset -g 320 240 320 480 16 2>>$LOG

# Log system info
echo "=== FRAMEBUFFER ===" >> $LOG
fbset >> $LOG 2>&1

echo "=== INPUT DEVICES ===" >> $LOG
cat /proc/bus/input/devices >> $LOG 2>&1

# Launch DOOM on tty1
# PrBoom needs a controlling VT for SDL's fbcon driver.
# We redirect stdin/stdout/stderr to /dev/tty1.
echo "=== LAUNCHING DOOM ===" >> $LOG
cd $DIST/share/doom
sh -c 'exec 0</dev/tty1 1>/dev/tty1 2>/dev/tty1; exec /mnt/sdcard/opentom/bin/prboom -iwad doom1.wad -width 320 -height 240 -nosound'
echo "doom exit: $?" >> $LOG

# Clean shutdown when DOOM exits
sync
mount -o remount,ro /mnt/sdcard
poweroff -f
