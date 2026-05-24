#!/bin/bash
# Flash test build to iPod 3G
# Usage: ./flash-test.sh [B|C|D|1|2|3|backup]

set -e

TEST_NUM="$1"
PATCHER="rockbox-src/rbutil/ipodpatcher/ipodpatcher"

case "$TEST_NUM" in
    B)
        FW="rockbox-build/rockbox-testB-emptyinit.ipod"
        echo "Flashing TEST B: HAVE_HARDWARE_CLICK ON, piezo_init() empty"
        echo "  Purpose: isolate BASETHREADS=17 / settings struct effect"
        ;;
    C)
        FW="rockbox-build/rockbox-testC.ipod"
        echo "Flashing TEST C: full fixed implementation (no spin-wait hang)"
        echo "  Purpose: verify piezo works with safe hw_stop()"
        ;;
    D)
        FW="rockbox-build/rockbox-testD-debug.ipod"
        echo "Flashing TEST D: full fixed + debug output (LCD + logf + file)"
        echo "  Purpose: see exactly what's happening during init and beeps"
        ;;
    E)
        FW="rockbox-build/rockbox-testE-dblburst.ipod"
        echo "Flashing TEST E: double burst (32 bytes total) for longer click"
        echo "  Purpose: longer audible tone if UART is working but too brief"
        ;;
    1)
        FW="rockbox-build/rockbox-test1.ipod"
        echo "Flashing TEST 1: no-op piezo_init (isolates BASETHREADS=17)"
        ;;
    2)
        FW="rockbox-build/rockbox-test2.ipod"
        echo "Flashing TEST 2: thread creation only, no HW init"
        ;;
    3)
        FW="rockbox-build/rockbox-test3.ipod"
        echo "Flashing TEST 3: full piezo implementation (OLD, has hang bug)"
        ;;
    backup)
        FW="/tmp/rockbox-backup.ipod"
        echo "Flashing BACKUP firmware"
        ;;
    *)
        echo "Usage: $0 [B|C|D|1|2|3|backup]"
        echo ""
        echo "  B      - Test B: empty piezo_init, HAVE_HARDWARE_CLICK enabled"
        echo "  C      - Test C: full fixed implementation (safe)"
        echo "  D      - Test D: full fixed + debug output"
        echo "  E      - Test E: double burst for longer click"
        echo "  1/2/3  - Old test builds from previous session"
        echo "  backup - Original unmodified Rockbox firmware"
        exit 1
        ;;
esac

echo ""
echo "Looking for iPod device..."
DISK=$(diskutil list 2>/dev/null | grep "IPOD" | awk '{print $NF}' | sed 's/s[0-9]*$//' | head -1)

if [ -z "$DISK" ]; then
    echo "ERROR: iPod not found. Make sure it's connected via USB."
    exit 1
fi

echo "Found iPod at /dev/$DISK"
echo "Flashing $FW..."
sudo "$PATCHER" "/dev/$DISK" -wf "$FW"
echo "Done. Eject iPod and test."

echo ""
echo "=== TEST PROTOCOL ==="
echo "1. Eject the iPod from macOS (Finder or diskutil)"
echo "2. Disconnect USB cable"
echo "3. Power on the iPod and observe boot behavior"
echo "4. Report EXACTLY what you see:"
echo "   - Boots to Rockbox main menu? (Y/N)"
echo "   - Any error message on screen? (copy text if possible)"
echo "   - If crash: note PC address, error type, any other info"
echo "   - If Test D: do you see 'PIEZO INIT' and register values on screen?"
echo "5. If it boots, try Settings > General Settings > Keyclick"
echo "   and enable 'Hardware Keyclick', then press buttons"
echo "   to see if piezo clicks."
echo ""

case "$TEST_NUM" in
    B)
        echo "EXPECTED for Test B: Should boot normally (same as stock)."
        echo "If it crashes, the problem is BASETHREADS=17 or settings size."
        ;;
    C)
        echo "EXPECTED for Test C: Should boot normally."
        echo "If it crashes, problem is in piezo_hw_init() GPIO/UART writes."
        echo "If it boots but no click sound, the piezo isn't audible or"
        echo "the UART config needs tuning."
        ;;
    D)
        echo "EXPECTED for Test D:"
        echo "  - Boots to main menu"
        echo "  - After boot: System > Debug > Show Log File shows PIEZO trace"
        echo "  - If crash: panic screen may show last logf entries"
        ;;
    E)
        echo "EXPECTED for Test E:"
        echo "  - Same as D but with 32-byte UART burst instead of 16"
        echo "  - Click should be ~2x longer if UART is working"
        ;;
esac

echo ""
echo "After testing, run: ./flash-test.sh backup"
echo "to restore the safe original firmware before next test."
