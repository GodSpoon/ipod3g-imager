#!/bin/bash
# Setup iPod 3G for Rockbox + Apple OS dual-boot via MBR (Winpod)
# Creates custom MBR, writes Apple firmware, formats FAT32, installs iPodLoader2
# Device name: DINOSPOON

set -e

IPOD_NAME="DINOSPOON"
PATCHER="rockbox-src/rbutil/ipodpatcher/ipodpatcher"
LOADER="../ipodloader2/loader.bin"
ROCKBOX_ZIP="rockbox-build/rockbox.zip"
LOADER_CFG="loader.cfg"
FIRMWARE="Firmware-2.2.3"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

find_ipod() {
	local found_disk=""
	found_disk=$(diskutil list 2>/dev/null | grep -i "IPOD" | awk '{print $NF}' | sed 's/s[0-9]*$//' | head -1)
	if [ -z "$found_disk" ]; then
		for d in $(diskutil list 2>/dev/null | grep "^/dev/disk" | awk '{print $1}' | sed 's/://'); do
			if diskutil info "$d" 2>/dev/null | grep -q "Media Type:.*iPod"; then
				found_disk=$(echo "$d" | sed 's|/dev/||')
				break
			fi
		done
	fi
	echo "$found_disk"
}

validate_ipod_disk() {
	local disk="$1"
	local dev_path="/dev/$disk"

	if ! diskutil info "$dev_path" 2>/dev/null | grep -q "Removable Media:.*Removable"; then
		echo "ERROR: $dev_path is not removable media. Aborting."
		exit 1
	fi

	if [ "$disk" = "disk0" ]; then
		echo "ERROR: $dev_path is disk0 (boot disk). Aborting."
		exit 1
	fi
}

echo "=== iPod 3G Rockbox + iPodLoader2 Setup ==="
echo ""

for f in "$PATCHER" "$LOADER" "$ROCKBOX_ZIP" "$LOADER_CFG" "$FIRMWARE"; do
	if [ ! -f "$f" ]; then
		echo "ERROR: $f not found"
		exit 1
	fi
done

echo "Looking for iPod device..."
DISK=$(find_ipod)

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

DISK_SIZE=$(diskutil info "/dev/$DISK" 2>/dev/null | grep "Disk Size" | awk -F': ' '{print $2}')
TOTAL_SECTORS=$(diskutil info "/dev/$DISK" 2>/dev/null | grep "Total Size" | awk '{print $5}' | tr -d '()')
echo "Found iPod at /dev/$DISK ($DISK_SIZE, $TOTAL_SECTORS sectors)"
echo ""
read -p "WARNING: This will WIPE ALL DATA on /dev/$DISK. Type YES to continue: " CONFIRM
if [ "$CONFIRM" != "YES" ]; then
	echo "Aborted."
	exit 1
fi

validate_ipod_disk "$DISK"

# =============================================================================
# PHASE 1: Create MBR, write firmware
# =============================================================================
echo ""
echo "Step 1: Creating custom MBR for /dev/$DISK..."
python3 -c "
import struct, sys

total = int('$TOTAL_SECTORS')
fw_start = 63
fw_size = 62504
data_start = fw_start + fw_size
data_size = total - data_start

mbr = bytearray(512)

# Boot code from mbr_bootsector.bin
with open('$SCRIPT_DIR/mbr_bootsector.bin', 'rb') as f:
    orig = f.read()
mbr[0:446] = orig[0:446]

# Entry 1: Firmware (Empty, type 0x00)
off = 0x1BE
mbr[off+0] = 0x00
mbr[off+1] = 0x01
mbr[off+2] = 0x01
mbr[off+3] = 0x00
mbr[off+4] = 0x00
mbr[off+5] = 0xFE
mbr[off+6] = 0x3F
mbr[off+7] = 0x04
mbr[off+8:off+12] = struct.pack('<I', fw_start)
mbr[off+12:off+16] = struct.pack('<I', fw_size)

# Entry 2: Data (FAT32, type 0x0B)
off = 0x1CE
mbr[off+0] = 0x00
mbr[off+1] = 0x00
mbr[off+2] = 0xC1
mbr[off+3] = 0x05
mbr[off+4] = 0x0B
mbr[off+5] = 0xFE
mbr[off+6] = 0xFF
mbr[off+7] = 0xFF
mbr[off+8:off+12] = struct.pack('<I', data_start)
mbr[off+12:off+16] = struct.pack('<I', data_size)

mbr[0x1FE] = 0x55
mbr[0x1FF] = 0xAA

with open('/tmp/ipod_mbr.bin', 'wb') as f:
    f.write(mbr)

print(f'Firmware: start={fw_start}, size={fw_size} ({fw_size*512/1024/1024:.1f} MB)')
print(f'Data: start={data_start}, size={data_size} ({data_size*512/(1024**3):.1f} GB)')
"

echo ""
echo "Step 2: Unmounting and writing MBR + firmware..."
diskutil unmountDisk force "/dev/$DISK" 2>/dev/null || true

# Write MBR
sudo dd if=/tmp/ipod_mbr.bin of="/dev/$DISK" bs=512 count=1 conv=notrunc 2>/dev/null

# Write Apple firmware to firmware partition (sector 63)
sudo dd if="$FIRMWARE" of="/dev/$DISK" bs=512 seek=63 2>/dev/null

echo ""
echo "Step 3: Ejecting iPod to rescan partition table..."
diskutil eject "/dev/$DISK"

# =============================================================================
# PHASE 2: Wait for replug
# =============================================================================
echo ""
echo "========================================"
echo "IMPORTANT: Please REPLUG the iPod now."
echo "========================================"
echo ""
echo "Instructions:"
echo "  1. Unplug the USB cable from the iPod"
echo "  2. Wait 3 seconds"
echo "  3. Plug the USB cable back in"
echo "  4. The iPod should still be in Disk Mode"
echo ""
read -p "Press ENTER once the iPod is plugged back in..."

# Wait for device to reappear
echo ""
echo "Waiting for iPod to reappear..."
NEW_DISK=""
for _ in {1..60}; do
	NEW_DISK=$(find_ipod)
	if [ -n "$NEW_DISK" ]; then
		break
	fi
	sleep 1
	echo -n "."
done

if [ -z "$NEW_DISK" ]; then
	echo ""
	echo "ERROR: iPod did not reappear within 60 seconds."
	exit 1
fi

DISK="$NEW_DISK"
echo ""
echo "Found iPod at /dev/$DISK"

# =============================================================================
# PHASE 3: Format FAT32, copy files, install bootloader
# =============================================================================
echo ""
echo "Step 4: Formatting data partition as FAT32..."
diskutil eraseVolume MS-DOS "$IPOD_NAME" "/dev/${DISK}s2" 2>/dev/null || {
	echo "ERROR: Failed to format data partition"
	exit 1
}

# Wait for mount
MOUNT_POINT=""
for _ in {1..30}; do
	MOUNT_POINT=$(mount | grep -E "/dev/${DISK}s[0-9]+ " | awk '{print $3}' | head -1)
	if [ -n "$MOUNT_POINT" ]; then
		break
	fi
	sleep 1
done

if [ -z "$MOUNT_POINT" ]; then
	echo "ERROR: Could not find mount point"
	exit 1
fi

echo "Mounted at: $MOUNT_POINT"

echo ""
echo "Step 5: Extracting Rockbox..."
unzip -qo "$ROCKBOX_ZIP" -d "$MOUNT_POINT/"

echo ""
echo "Step 6: Copying loader.cfg..."
cp "$LOADER_CFG" "$MOUNT_POINT/loader.cfg"

echo ""
echo "Step 7: Syncing..."
sync

echo ""
echo "Step 8: Installing iPodLoader2 bootloader..."
sudo "$PATCHER" "/dev/$DISK" -ab "$LOADER"

echo ""
echo "Step 9: Ejecting..."
diskutil eject "/dev/$DISK"

# =============================================================================
echo ""
echo "=== DONE ==="
echo ""
echo "Next steps:"
echo "  1. Disconnect USB cable"
echo "  2. Perform a FULL POWER CYCLE (PP5002 boot ROM caches OSOS):"
echo "     - Unplug, wait a few seconds"
echo "     - Hard reset with Menu + Select (~6 seconds)"
echo "     - First boot may still show Apple OS; power cycle again if needed"
echo "  3. Select 'Rockbox' from the iPodLoader2 menu"
echo ""
echo "Recovery if something goes wrong:"
echo "  - Hard reset (Menu+Select) then Play/Pause+Select = Disk Mode"
echo "  - Then re-run this script"
echo ""
echo "NOTE: The iPod 3G requires a FireWire cable to charge."
echo "      It will NOT charge over USB."
