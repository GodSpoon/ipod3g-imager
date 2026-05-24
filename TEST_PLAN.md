# iPod 3G Piezo Testing Plan

## Goal
Systematically identify the cause of the boot crash when `HAVE_HARDWARE_CLICK` is enabled for iPod 3G.

## Current State
- Unmodified Rockbox builds and boots on iPod 3G (verified after bootloader reflash)
- With our changes (`HAVE_HARDWARE_CLICK` + PP5002 piezo driver), boot crashes with:
  - `Data abort at 0005CDD8 (0)` in `inherit_priority()` (scheduler)
- Crash is NOT in `piezo_hw_init()` or `piezo_hw_tick()` directly
- IRAM layout verified: `stackend = 0x4000aff0`, well within `0x4000c000` limit. No overflow.

## Test Builds Prepared

All builds are in `rockbox-build/`:

| Build | Size | `piezo_init()` behavior | Purpose |
|-------|------|------------------------|---------|
| `rockbox-test1.ipod` | 587,020 B | No-op (returns immediately) | Isolate `BASETHREADS=17` effect |
| `rockbox-test2.ipod` | 587,708 B | Creates thread + queue, skips `piezo_hw_init()` | Isolate thread creation vs HW init |
| `rockbox-test3.ipod` | 587,756 B | Full implementation (thread + queue + HW init) | Final feature test |
| `/tmp/rockbox-backup.ipod` | 3,433,472 B | Original firmware | Baseline / safety |

## Flashing Procedure

```bash
# Connect iPod via USB, then run:
./flash-test.sh 1    # Test 1: no-op piezo_init
# OR
./flash-test.sh 2    # Test 2: thread creation only
# OR
./flash-test.sh 3    # Test 3: full implementation
# OR
./flash-test.sh backup  # Restore original firmware
```

Then eject the iPod and boot.

## Test Matrix

### Test 1: No-op piezo_init (ISOLATE BASETHREADS vs THREAD CREATION)
- `HAVE_HARDWARE_CLICK` = ON
- `piezo.c` compiled in
- `BASETHREADS = 17`
- `piezo_init()` does nothing (no thread created, no HW init)
- **If crashes**: `BASETHREADS=17` is the root cause (thread table expansion breaks scheduler)
- **If boots**: Problem is in thread creation or hardware init, not the table size

### Test 2: Thread creation only (ISOLATE THREAD CREATION vs HW INIT)
- `HAVE_HARDWARE_CLICK` = ON
- `piezo_init()` creates thread + queue, but skips `piezo_hw_init()`
- **If crashes**: Thread creation causes it (priority inheritance bug with new thread)
- **If boots**: `piezo_hw_init()` GPIO writes cause it

### Test 3: Full implementation
- All piezo code enabled
- **Expected**: If previous tests pass, this should work

## Known Crash Analysis

### Crash 1: `Data abort at 0005CDD8 (0)`
- PC: `0x0005CDD8` = inside `inherit_priority()` in `firmware/kernel/thread.c`
- SP: `0x4000A748` = valid (within main stack at `0x40008FF0`–`0x4000AFF0`)
- Instruction: `ldr r3, [r1, r0, lsl #2]` where `r1 = r4 + 0x90`
- `r4` = `blt` (blocker thread pointer). Crash means `blt` points to invalid memory.
- This suggests scheduler state corruption, not direct piezo register access.

### Crash 2: `Data abort at 00050998 (0)`
- PC: `0x00050998` = inside scroll/LCD update code
- Need to verify which build produced this crash

## Simulator Testing (Future)
- SDL simulator for iPod 3G can validate settings UI and keyclick integration
- Cannot test scheduler/hardware paths (simulator uses host threads)
- macOS build blocked by missing `endian.h` (needs `<machine/endian.h>` wrapper)

## Analysis Tools Used
- `arm-none-eabi-objdump -d` for disassembly
- `arm-none-eabi-nm` for symbol addresses and IRAM layout
- Map file for memory layout verification
- `firmware/target/arm/pp/app-pp.lds` for IRAM bounds (`IRAMSIZE = 0xc000`)
- iPodLinux `hardware.c` for PP5002 UART1/piezo register definitions

## Code Changes Applied
1. `firmware/export/pp5002.h`: Added UART1 registers (`SER1_*`) and GPIO mux (`GPIO_MUX1/2`)
2. `firmware/export/config/ipod3g.h`: Added `#define HAVE_HARDWARE_CLICK`
3. `firmware/SOURCES`: Removed `#ifndef IPOD_1G2G` guard around `piezo.c`
4. `firmware/target/arm/ipod/piezo.c`: Added PP5002 conditional path using UART1 for piezo drive

## Revert Instructions
```bash
cd rockbox-src
git checkout -- firmware/SOURCES firmware/export/config/ipod3g.h firmware/export/pp5002.h firmware/target/arm/ipod/piezo.c
```

## Next Steps
1. Run Test 1 on hardware and report result
2. Based on result, run Test 2 or Test 3
3. If Test 1 crashes, investigate `BASETHREADS` / `MAXTHREADS` scheduler bug
4. If Test 2 crashes, investigate thread creation / priority inheritance
5. If Test 3 crashes, investigate `piezo_hw_init()` GPIO mux register side effects
6. Once all tests pass, restore full implementation and do final validation

## Files for Reference
- `IPOD3G_PIEZO_RESEARCH_PLAN.md` - Full hardware register research
- `TEST_PLAN.md` - This document
- `flash-test.sh` - Convenient flashing script
- `rockbox-build/rockbox-test{1,2,3}.ipod` - Test firmware images
- `/tmp/rockbox-backup.ipod` - Original firmware backup
- `rockbox-src/firmware/target/arm/ipod/piezo.c` - Driver source (with test variations)
- `rockbox-src/firmware/export/pp5002.h` - PP5002 register definitions
- `rockbox-src/firmware/export/config/ipod3g.h` - Target config
- `rockbox-src/firmware/SOURCES` - Build file list
- `rockbox-src/firmware/kernel/thread.c` - Scheduler (crash location)
- `rockbox-src/firmware/kernel/thread-internal.h` - Thread struct definitions
- `rockbox-src/firmware/kernel/thread-common.c` - Thread table allocation
- `rockbox-src/firmware/kernel/include/thread.h` - `BASETHREADS` definition
- `rockbox-src/firmware/target/arm/pp/app-pp.lds` - Linker script with IRAM layout
- `rockbox-src/apps/main.c` - Boot sequence with `piezo_init()` call
- `rockbox-src/apps/misc.c` - `keyclick_click()` integration
- `rockbox-src/apps/menus/settings_menu.c` - Settings UI integration
- `rockbox-src/rbutil/ipodpatcher/ipodpatcher` - Flashing tool

## Build Environment
```bash
# macOS ARM cross-compiler
brew install arm-none-eabi-gcc

# Configure (run from build directory)
mkdir build-ipod3g && cd build-ipod3g
../rockbox-src/tools/configure --target=ipod3g --type=n --compiler-prefix=arm-none-eabi-
make -j$(sysctl -n hw.ncpu)
```

## iPod 3G Hardware Summary
- SoC: PortalPlayer PP5002
- Touch wheel (NOT click wheel) - separate buttons + quadrature on GPIOA
- Piezo buzzer driven by UART1 TX (NOT PWM like PP5020)
- GPIO mux for UART1 piezo: `GPIO_MUX1 &= ~(1<<12)`, `GPIO_MUX1 |= (1<<8)|(1<<4)`, `GPIO_MUX2 = 0x801c`
- UART1 base: `0xc0006040` (16550-compatible, reg shift 2)
- IRAM: 48 KB (`0x40000000`–`0x4000c000`)
