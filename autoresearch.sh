#!/bin/bash
# Autoresearch script for iPod 3G Piezo Driver
# Builds, flashes, and verifies firmware on real hardware

set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$PROJECT_DIR/rockbox-build"
SRC_DIR="$PROJECT_DIR/rockbox-src"
PATCHER="$SRC_DIR/rbutil/ipodpatcher/ipodpatcher"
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

# Step 2: Find iPod device
find_ipod() {
    local disk
    disk=$(diskutil list 2>/dev/null | grep -i "IPOD" | awk '{print $NF}' | sed 's/s[0-9]*$//' | head -1)
    if [ -z "$disk" ]; then
        log_error "iPod not found on USB"
        echo "METRIC ipod_found=0"
        return 1
    fi
    log_info "Found iPod at /dev/$disk"
    echo "METRIC ipod_found=1"
    echo "IPOD_DISK=$disk"
    return 0
}

# Step 3: Flash firmware
flash_firmware() {
    local disk="$1"
    local flash_method=""
    local flash_result=0
    
    log_info "Attempting to flash firmware..."
    
    
    # Note: Do NOT unmount here. ipodpatcher handles unmounting internally
    # via ipod_reopen_rw() when it needs write access.
    # Try ipodpatcher first
    if [ -x "$PATCHER" ]; then
        log_info "Trying ipodpatcher..."
        if sudo "$PATCHER" "/dev/$disk" -wf "$FW_IMAGE" > "$PROJECT_DIR/flash.log" 2>&1; then
            log_info "Flash succeeded via ipodpatcher"
            flash_method="ipodpatcher"
            flash_result=1
        else
            log_warn "ipodpatcher failed, checking error..."
            if grep -q "Bad boot sector signature" "$PROJECT_DIR/flash.log"; then
                log_warn "Boot sector signature mismatch - trying direct write"
                flash_method="direct"
            else
                log_warn "ipodpatcher error: $(tail -3 "$PROJECT_DIR/flash.log")"
                flash_method="direct"
            fi
        fi
    fi
    
    # Fallback: direct dd write to firmware partition (sector 63)
    if [ "$flash_method" = "direct" ] && [ -f "$PROJECT_DIR/mbr_bootsector.bin" ]; then
        log_info "Attempting direct write to firmware partition offset..."
        # The firmware partition starts at sector 63 (offset 32256)
        # Write the .ipod file there
        if sudo dd if="$FW_IMAGE" of="/dev/$disk" bs=512 seek=63 conv=notrunc > "$PROJECT_DIR/dd.log" 2>&1; then
            log_info "Direct write succeeded"
            flash_result=1
        else
            log_error "Direct write failed: $(tail -3 "$PROJECT_DIR/dd.log")"
            flash_result=0
        fi
    fi
    
    if [ "$flash_result" -eq 1 ]; then
        echo "METRIC flash_success=1"
        echo "METRIC flash_method=$flash_method"
    else
        echo "METRIC flash_success=0"
        echo "METRIC flash_method=none"
    fi
    
    return $((1 - flash_result))
}

# Step 4: Verify iPod still alive after flash
verify_ipod() {
    local disk="$1"
    log_info "Verifying iPod is still accessible..."
    
    # Wait a moment for the iPod to process
    sleep 2
    
    # Check if disk still exists
    if ! diskutil list "$disk" >/dev/null 2>&1; then
        log_error "iPod disk disappeared after flash"
        echo "METRIC disk_alive=0"
        return 1
    fi
    
    log_info "iPod disk still accessible"
    echo "METRIC disk_alive=1"
    return 0
}

# Step 5: Check for debug output files (after user boots)
check_debug_files() {
    log_info "Checking for debug output files..."
    
    # Try to mount the data partition
    local mount_point=""
    mount_point=$(mount | grep "disk6s2" | awk '{print $3}' | head -1)
    
    if [ -z "$mount_point" ]; then
        diskutil mount disk6s2 >/dev/null 2>&1 || true
        sleep 1
        mount_point=$(mount | grep "disk6s2" | awk '{print $3}' | head -1)
    fi
    
    if [ -n "$mount_point" ] && [ -f "$mount_point/piezo_debug.txt" ]; then
        log_info "Found piezo_debug.txt"
        cp "$mount_point/piezo_debug.txt" "$PROJECT_DIR/piezo_debug_last.txt"
        echo "METRIC debug_file_found=1"
    else
        echo "METRIC debug_file_found=0"
    fi
    
    if [ -n "$mount_point" ] && [ -f "$mount_point/logf_dump.txt" ]; then
        log_info "Found logf_dump.txt"
        cp "$mount_point/logf_dump.txt" "$PROJECT_DIR/logf_dump_last.txt"
        echo "METRIC logf_dump_found=1"
    else
        echo "METRIC logf_dump_found=0"
    fi
}

# Main execution
main() {
    echo "========================================"
    echo "iPod 3G Piezo Autoresearch Run"
    echo "Time: $(date)"
    echo "========================================"
    
    # Clear old logs
    > "$PROJECT_DIR/build.log"
    > "$PROJECT_DIR/flash.log"
    > "$PROJECT_DIR/dd.log"
    
    # Step 1: Build
    if ! build_firmware; then
        echo "ASI build_error=\"Build failed - see build.log\""
        echo "METRIC overall_success=0"
        exit 1
    fi
    
    # Step 2: Find iPod
    local ipod_disk
    if ! ipod_info=$(find_ipod); then
        echo "ASI flash_error=\"iPod not found\""
        echo "METRIC overall_success=0"
        exit 1
    fi
    ipod_disk=$(echo "$ipod_info" | grep "^IPOD_DISK=" | cut -d= -f2)
    
    if [ -z "$ipod_disk" ]; then
        log_error "Could not determine iPod disk"
        echo "METRIC overall_success=0"
        exit 1
    fi
    
    # Step 3: Flash
    if ! flash_firmware "$ipod_disk"; then
        echo "ASI flash_error=\"Flash failed\""
        echo "METRIC overall_success=0"
        exit 1
    fi
    
    # Step 4: Verify disk alive
    if ! verify_ipod "$ipod_disk"; then
        echo "ASI verify_error=\"Disk not accessible after flash\""
        echo "METRIC overall_success=0"
        exit 1
    fi
    
    # Step 5: Check for debug files (if mounted)
    check_debug_files
    
    log_info "Autoresearch run completed successfully"
    echo "METRIC overall_success=1"
    echo "ASI fw_path=\"$FW_IMAGE\""
    
    exit 0
}

main "$@"
