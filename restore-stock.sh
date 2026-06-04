#!/bin/bash
# Restore stock Apple firmware to iPod 3G
set -e

PATCHER="rockbox-src/rbutil/ipodpatcher/ipodpatcher"
BACKUP="$HOME/SPOON_GIT/original_boot_partition.bin"

echo "=== iPod 3G Stock Firmware Restore ==="
echo ""

if [ ! -x "$PATCHER" ]; then
    echo "ERROR: ipodpatcher not found at $PATCHER"
    exit 1
fi

if [ ! -f "$BACKUP" ]; then
    echo "ERROR: Original boot partition backup not found at $BACKUP"
    exit 1
fi

echo "Looking for iPod device..."
DISK=$(diskutil list 2>/dev/null | grep "IPOD" | awk '{print $NF}' | sed 's/s[0-9]*$//' | head -1)

if [ -z "$DISK" ]; then
    echo ""
    echo "ERROR: No iPod detected."
    echo ""
    echo "To put the iPod in Disk Mode:"
    echo "  1. Toggle Hold on and off"
    echo "  2. Hold Menu + Select for ~5s to reset"
    echo "  3. IMMEDIATELY hold Play/Pause + Select until 'Disk Mode' appears"
    echo "  4. Connect USB cable"
    echo ""
    exit 1
fi

echo "Found iPod at /dev/$DISK"
echo "Flashing original boot partition from $BACKUP..."
echo ""

sudo "$PATCHER" "/dev/$DISK" -w "$BACKUP"

echo ""
echo "=== Done ==="
echo ""
echo "Next steps:"
echo "  1. Eject the iPod from macOS (Finder or diskutil)"
echo "  2. Disconnect USB"
echo "  3. Toggle Hold on/off"
echo "  4. Reset with Menu + Select if needed"
echo "  5. The first boot may still show Rockbox — power cycle fully"
echo "     (unplug, let sit, reset again) to force the boot ROM to re-read OSOS"
echo ""
echo "If you want a completely clean factory restore (wiping all data):"
echo "  Use Finder > iPod > Restore"
