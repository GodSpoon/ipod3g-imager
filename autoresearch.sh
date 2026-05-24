#!/bin/bash
# Autoresearch script for iPod 3G Piezo Driver
# Builds firmware and copies to iPod data partition (/.rockbox/rockbox.ipod)

set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$PROJECT_DIR/rockbox-build"
SRC_DIR="$PROJECT_DIR/rockbox-src"
FW_IMAGE="$BUILD_DIR/rockbox.ipod"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Step 1: Build firmware
build_firmware() {
    log_info "Building firmware..."
    cd "$BUILD_DIR"
    if ! make -j$(sysctl -n hw.ncpu 2>/dev/null || echo 4) >> "$PROJECT_DIR/build.log" 2>&1; then
        log_error "Build failed"
        echo "METRIC build_success=0"
        return 1
    fi
    
    if [ ! -f "$FW_IMAGE" ]; then
        log_error "Build succeeded but $FW_IMAGE not found"
        echo "METRIC build_success=0"
        return 1
    fi
    
    FW_SIZE=$(stat -f%z "$FW_IMAGE" 2>/dev/null || stat -c%s "$FW_IMAGE" 2>/dev/null || echo 0)
    log_info "Build succeeded: $FW_IMAGE ($FW_SIZE bytes)"
    echo "METRIC build_success=1"
    echo "METRIC fw_size=$FW_SIZE"
    return 0
}

# Step 2: Find iPod data partition
find_ipod_data() {
    local part
    # Look for the FAT32 partition on the iPod disk
    part=$(diskutil list 2>/dev/null | grep -i "IPOD" | awk '{print $NF}' | head -1)
    if [ -z "$part" ]; then
        log_error "iPod not found on USB"
        echo "METRIC ipod_found=0"
        return 1
    fi
    log_info "Found iPod data partition at /dev/$part"
    echo "METRIC ipod_found=1"
    echo "IPOD_PART=$part"
    return 0
}

# Step 3: Copy firmware to iPod data partition
copy_firmware() {
    local part="$1"
    local mount_point=""
    local copy_result=0
    
    log_info "Copying firmware to iPod data partition..."
    
    # Check if already mounted
    mount_point=$(mount | grep "/dev/$part " | awk '{print $3}' | head -1)
    
    # Mount if not already
    if [ -z "$mount_point" ]; then
        log_info "Mounting /dev/$part..."
        if ! diskutil mount "$part" >/dev/null 2>&1; then
            log_error "Failed to mount /dev/$part"
            echo "METRIC flash_success=0"
            return 1
        fi
        # Wait for mount
        sleep 1
        mount_point=$(mount | grep "/dev/$part " | awk '{print $3}' | head -1)
    fi
    
    if [ -z "$mount_point" ]; then
        log_error "Could not determine mount point for /dev/$part"
        echo "METRIC flash_success=0"
        return 1
    fi
    
    log_info "iPod mounted at $mount_point"
    
    # Verify .rockbox directory exists
    if [ ! -d "$mount_point/.rockbox" ]; then
        log_error "No .rockbox directory found on iPod - is Rockbox installed?"
        echo "METRIC flash_success=0"
        return 1
    fi
    
    # Backup existing firmware
    if [ -f "$mount_point/.rockbox/rockbox.ipod" ]; then
        cp "$mount_point/.rockbox/rockbox.ipod" "$mount_point/.rockbox/rockbox.ipod.bak"
        log_info "Backed up existing firmware"
    fi
    
    # Copy new firmware
    if cp "$FW_IMAGE" "$mount_point/.rockbox/rockbox.ipod"; then
        log_info "Firmware copied successfully"
        copy_result=1
        
        # Also copy codecs and plugins if they exist
        if [ -d "$BUILD_DIR/lib/rbcodec/codecs" ]; then
            log_info "Copying codecs..."
            cp "$BUILD_DIR"/lib/rbcodec/codecs/*.codec "$mount_point/.rockbox/codecs/" 2>/dev/null || true
        fi
        
        if [ -d "$BUILD_DIR/apps/plugins" ]; then
            log_info "Copying plugins..."
            cp "$BUILD_DIR"/apps/plugins/*.rock "$mount_point/.rockbox/rocks/" 2>/dev/null || true
        fi
        
        # Sync to ensure writes complete
        sync
    else
        log_error "Failed to copy firmware"
        copy_result=0
    fi
    
    # Unmount
    log_info "Unmounting iPod..."
    diskutil unmount "$mount_point" >/dev/null 2>&1 || true
    
    if [ "$copy_result" -eq 1 ]; then
        echo "METRIC flash_success=1"
        echo "METRIC flash_method=copy"
    else
        echo "METRIC flash_success=0"
        echo "METRIC flash_method=none"
    fi
    
    return $((1 - copy_result))
}

# Step 4: Verify iPod still alive after copy
verify_ipod() {
    local part="$1"
    log_info "Verifying iPod is still accessible..."
    
    # Wait a moment
    sleep 2
    
    # Check if partition still exists
    if ! diskutil list "$part" >/dev/null 2>&1; then
        log_error "iPod partition disappeared after copy"
        echo "METRIC disk_alive=0"
        return 1
    fi
    
    log_info "iPod still accessible"
    echo "METRIC disk_alive=1"
    return 0
}

# Main execution
main() {
    echo "========================================"
    echo "iPod 3G Piezo Autoresearch Run"
    echo "Time: $(date)"
    echo "========================================"
    
    # Clear old logs
    > "$PROJECT_DIR/build.log"
    
    # Step 1: Build
    if ! build_firmware; then
        echo "ASI build_error=\"Build failed - see build.log\""
        echo "METRIC overall_success=0"
        exit 1
    fi
    
    # Step 2: Find iPod
    local ipod_part
    if ! ipod_info=$(find_ipod_data); then
        echo "ASI flash_error=\"iPod not found\""
        echo "METRIC overall_success=0"
        exit 1
    fi
    ipod_part=$(echo "$ipod_info" | grep "^IPOD_PART=" | cut -d= -f2)
    
    if [ -z "$ipod_part" ]; then
        log_error "Could not determine iPod partition"
        echo "METRIC overall_success=0"
        exit 1
    fi
    
    # Step 3: Copy firmware
    if ! copy_firmware "$ipod_part"; then
        echo "ASI flash_error=\"Copy failed\""
        echo "METRIC overall_success=0"
        exit 1
    fi
    
    # Step 4: Verify
    if ! verify_ipod "$ipod_part"; then
        echo "ASI verify_error=\"Disk not accessible after copy\""
        echo "METRIC overall_success=0"
        exit 1
    fi
    
    log_info "Autoresearch run completed successfully"
    echo "METRIC overall_success=1"
    echo "ASI fw_path=\"$FW_IMAGE\""
    
    exit 0
}

main "$@"
