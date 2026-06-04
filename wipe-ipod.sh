#!/bin/bash
# Wipe and restore stock Apple firmware to iPod 3G (APM / Macpod)
# For Rockbox dual-boot, use setup-rockbox.sh instead
# Based on: https://biosrhythm.com/?p=2851
# WARNING: This will DESTROY ALL DATA on the target disk.

set -e

FIRMWARE="Firmware-2.2.3"
IPOD_NAME="dinospoon"

if [ ! -f "$FIRMWARE" ]; then
	echo "ERROR: Firmware file '$FIRMWARE' not found in current directory."
	echo "Download it from https://www.felixbruns.de/iPod/firmware/ (3G 2.2.3)"
	exit 1
fi

echo "=== iPod 3G Stock Apple OS Restore ==="
echo ""
echo "Looking for iPod device..."
DISK=$(diskutil list 2>/dev/null | grep -i "IPOD" | awk '{print $NF}' | sed 's/s[0-9]*$//' | head -1)

if [ -z "$DISK" ]; then
	echo ""
	echo "ERROR: No iPod detected."
	echo ""
	echo "To put the iPod in Disk Mode:"
	echo "  1. Toggle Hold on and off"
	echo "  2. Hold Menu + Select for ~5s to reset"
	echo "  3. IMMEDIATELY hold Play/Pause + Select until 'Disk Mode' appears"
	echo "  4. Connect USB cable (if not already connected)"
	echo ""
	exit 1
fi

DISK_SIZE=$(diskutil info "/dev/$DISK" 2>/dev/null | grep "Disk Size" | awk -F': ' '{print $2}')
echo "Found iPod at /dev/$DISK ($DISK_SIZE)"
echo ""
read -p "WARNING: This will WIPE ALL DATA on /dev/$DISK. Type YES to continue: " CONFIRM
if [ "$CONFIRM" != "YES" ]; then
	echo "Aborted."
	exit 1
fi

echo ""
echo "Step 1: Creating Apple Partition Map..."
diskutil partitionDisk "/dev/$DISK" APM HFS+ Blank 100%

echo ""
echo "Step 2: Unmounting disk for pdisk..."
diskutil unmountDisk "/dev/$DISK"

echo ""
echo "Step 3: Repartitioning with pdisk (firmware + data)..."
printf 'p\nd2\np\nC 2p 32m firmware Apple_MDFW\nC 3p 3p %s Apple_HFS\np\nw\ny\nq\n' "$IPOD_NAME" | sudo pdisk "/dev/$DISK"

echo ""
echo "Step 4: Formatting data partition as HFS+..."
diskutil unmountDisk "/dev/${DISK}s3" 2>/dev/null || true
sudo newfs_hfs -v "$IPOD_NAME" "/dev/${DISK}s3"

echo ""
echo "Step 5: Writing firmware to firmware partition..."
sudo dd if=/dev/zero of="/dev/${DISK}s2" bs=1m count=32
sudo dd if="$FIRMWARE" of="/dev/${DISK}s2"

echo ""
echo "Step 6: Ejecting..."
diskutil eject "/dev/$DISK"

echo ""
echo "=== Done ==="
echo ""
echo "Next steps:"
echo "  1. Disconnect USB cable"
echo "  2. Make sure iPod is in sleep mode (or just power it off)"
echo "  3. Press any button to power on"
echo "  4. You should see Apple logo with progress bar as firmware unpacks"
echo "  5. Then language selector should appear"
echo ""
echo "IMPORTANT NOTE FOR FLASH-MODDED iPODS:"
echo "  Stock Apple firmware 2.2.3 does NOT support LBA48 (>127GB) or 4K-aligned"
echo "  flash media. If your CF/SD adapter is >127GB, the Apple OS may show"
echo "  incorrect capacity (or fail to mount) even with correct partitioning."
echo "  Rockbox handles flash mods properly and is the recommended firmware"
echo "  for large CF/SD adapters. Use setup-rockbox.sh for Rockbox install."
echo ""
echo "NOTE: The iPod 3G requires a FireWire cable to charge."
echo "      It will NOT charge over USB."
