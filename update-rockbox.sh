#!/bin/bash
# Quick update: reflash Rockbox firmware + iPodLoader2 without wiping data
# Use this after modifying/building new Rockbox or loader binaries

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

PATCHER="rockbox-src/rbutil/ipodpatcher/ipodpatcher"
LOADER="../ipodloader2/loader.bin"
ROCKBOX_FW="rockbox-build/rockbox.ipod"
LOADER_CFG="loader.cfg"

echo "=== Quick Rockbox + iPodLoader2 Update ==="
echo ""

for f in "$PATCHER" "$LOADER" "$ROCKBOX_FW" "$LOADER_CFG"; do
	if [ ! -f "$f" ]; then
		echo "ERROR: $f not found"
		exit 1
	fi
done

echo "Looking for iPod device..."
DISK=$(diskutil list 2>/dev/null | grep -i "IPOD" | awk '{print $NF}' | sed 's/s[0-9]*$//' | head -1)

if [ -z "$DISK" ]; then
	# Fallback: check diskutil info for Media Type = iPod
	for d in $(diskutil list 2>/dev/null | grep "^/dev/disk" | awk '{print $1}' | sed 's/://'); do
		if diskutil info "$d" 2>/dev/null | grep -q "Media Type:.*iPod"; then
			DISK=$(echo "$d" | sed 's|/dev/||')
			break
		fi
	done
fi

if [ -z "$DISK" ]; then
	echo "ERROR: iPod not found. Make sure it's connected via USB in Disk Mode."
	exit 1
fi

echo "Found iPod at /dev/$DISK"

# Mount data partition if not already mounted
MOUNT_POINT=$(mount | grep "/dev/${DISK}s2 " | awk '{print $3}')

if [ -z "$MOUNT_POINT" ]; then
	echo "Mounting data partition..."
	diskutil mountDisk "/dev/$DISK"
	for _ in {1..30}; do
		MOUNT_POINT=$(mount | grep "/dev/${DISK}s2 " | awk '{print $3}')
		[ -n "$MOUNT_POINT" ] && break
		sleep 1
	done
fi

if [ -n "$MOUNT_POINT" ]; then
	echo "Data partition mounted at: $MOUNT_POINT"

	echo ""
	echo "Step 1: Updating Rockbox firmware..."
	cp "$ROCKBOX_FW" "$MOUNT_POINT/.rockbox/rockbox.ipod"

	echo ""
	echo "Step 2: Updating loader.cfg..."
	cp "$LOADER_CFG" "$MOUNT_POINT/loader.cfg"

	echo ""
	echo "Step 3: Syncing..."
	sync

	echo ""
	echo "Step 4: Unmounting..."
	diskutil unmountDisk "/dev/$DISK"
else
	echo "WARNING: Could not mount data partition. Skipping file copy."
fi

echo ""
echo "Step 5: Updating iPodLoader2 bootloader..."
sudo "$PATCHER" "/dev/$DISK" -ab "$LOADER"

echo ""
echo "Step 6: Ejecting..."
diskutil eject "/dev/$DISK"

echo ""
echo "=== Done ==="
echo ""
echo "Remember: PP5002 boot ROM caches OSOS."
echo "If you don't see the new bootloader, do a full power cycle:"
echo "  - Unplug, wait a few seconds, then hard reset (Menu + Select)"
