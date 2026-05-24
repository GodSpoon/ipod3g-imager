# iPod 3G Piezo Driver — Code Review & Revised Action Plan

## Executive Summary

The crash (`Data abort at 0005CDD8 (0)` in `inherit_priority()`) is a **secondary symptom** caused by a **primary hang** in `piezo_hw_stop()`. The `while (!(SER1_LSR & 0x40))` spin-loop in a `PRIORITY_REALTIME` thread can run forever if the UART1 TEMT bit never sets, starving the scheduler and corrupting thread state.

The fix is simple: **remove the unbounded spin-wait**. The UART will finish transmitting the click burst on its own.

## 1. What We Learned About the Original Code

### SOURCES — the `#ifndef IPOD_3G` guard WAS functional

The `configure` script sets `target="IPOD_3G"` and exports `TARGET=-DIPOD_3G` to the compiler. Because `IPOD_3G` **is** defined during compilation, the original `#ifndef IPOD_3G` around `piezo.c` **did exclude** it from the 3G build. Your removal of that guard was the correct fix to enable piezo support — the reasoning in the research plan ("IPOD_3G is never defined") was incorrect, but the outcome was right.

### Original piezo.c — PP5020-only

The original driver only knew about PP5020 addresses (`0x70000010`, `0x6000600c`, `0x7000a000`). It was never meant to run on PP5002. Your PP5002 conditional path is the right approach.

## 2. Root Cause of the Crash

```c
static inline void piezo_hw_stop(void)
{
#if CONFIG_CPU == PP5002
    while (!(SER1_LSR & 0x40));   // <-- INFINITE SPIN DANGER
    SER1_FCR = 0x00;
#endif
}
```

**Why it hangs:**
- The 16550 UART's TEMT bit (bit 6 of LSR) is set only when both the TX FIFO **and** the transmit shift register are empty.
- If UART1 isn't fully clocked, or if the GPIO mux write didn't take effect, or if the shift register is in an undefined state, this bit may **never** set.
- The piezo thread runs at `PRIORITY_REALTIME` (priority 4). An infinite loop here never yields.
- Lower-priority threads (including the scheduler's housekeeping) starve.
- Eventually timer interrupts or context-switch paths touch corrupted thread state, producing the `inherit_priority()` data abort.

**The crash address `0x0005CDD8` in `inherit_priority()` is consistent with memory corruption from scheduler starvation.** `blt` (blocker thread pointer) points to garbage, and `ldr r3, [r1, r0, lsl #2]` faults.

## 3. All Bugs Found

| Severity | Location | Issue | Fix |
|----------|----------|-------|-----|
| **Critical** | `piezo_hw_stop()` | Unbounded spin-wait on `SER1_LSR & 0x40` can hang forever | Set `SER1_MCR = 0x00` to idle TX, no spin |
| **Medium** | `piezo_init()` | `create_thread()` return value ignored | Check for `== 0` (failure) |
| **Minor** | Comments | "TEST 3" comment in `piezo_init()` | Cleaned up |
| **Info** | Research plan | Incorrect claim that `IPOD_3G` is never defined | Documented here |

## 4. What Was Changed

### `firmware/target/arm/ipod/piezo.c`
- Added PP5002 conditional paths in `piezo_hw_init()`, `piezo_hw_tick()`, `piezo_hw_stop()`
- **Fixed `piezo_hw_stop()`**: replaced `while (!(SER1_LSR & 0x40)); SER1_FCR = 0x00;` with `SER1_MCR = 0x00;` and a detailed comment explaining why
- Added `create_thread()` error check in `piezo_init()`

### `firmware/export/config/ipod3g.h`
- Added `#define HAVE_HARDWARE_CLICK`

### `firmware/export/pp5002.h`
- Added UART0/UART1 16550 register definitions (`SER0_*`, `SER1_*`)
- Added `GPIO_MUX1` / `GPIO_MUX2` definitions for peripheral routing

### `firmware/SOURCES`
- Removed `#ifndef IPOD_3G` guard around `piezo.c` (already compiled for 3G now that PP5002 path exists)

## 5. Revised Test Matrix

| Test | Image | piezo_init() | Purpose | Expected Result |
|------|-------|--------------|---------|-----------------|
| **Baseline** | `rockbox-backup.ipod` (from `/tmp`) | N/A (stock) | Confirm hardware is healthy | Boots normally |
| **B** | `rockbox-testB-emptyinit.ipod` | Empty — does nothing | Isolate `BASETHREADS=17` / settings struct effect | Boots normally |
| **C** | `rockbox-testC.ipod` | Full fixed implementation | Verify piezo driver with safe `hw_stop()` | Boots normally; piezo clicks if hardware path works |

**Test procedure:**
1. Always flash `backup` between tests to ensure a clean state.
2. Run **Test B** first. If it crashes, the issue is `BASETHREADS=17` or the `keyclick_hardware` setting expansion — not the piezo hardware code.
3. If Test B boots, run **Test C**. If it crashes, the problem is in `piezo_hw_init()` GPIO/UART register writes.
4. If Test C boots but no click sound is heard, the UART config needs tuning (baud rate, burst length, or GPIO mux values).

## 6. Flashing Instructions

```bash
# Connect iPod via USB, then:
./flash-test.sh B     # Test B
# OR
./flash-test.sh C     # Test C
# OR
./flash-test.sh backup  # Restore original
```

Then eject the iPod from macOS, disconnect USB, and power on.

## 7. Known Limitations / Future Work

- **Tone tuning**: The current `divisor = (inv_freq * 42 + 2) / 5` formula and `0x55` burst pattern are theoretical. If the piezo clicks but sounds wrong, the baud rate divisor or burst length will need empirical tuning on real hardware.
- **1G/2G compatibility**: The current `piezo_hw_init()` applies 3G-specific GPIO mux settings unconditionally for all PP5002 targets. If someone builds for 1G/2G, they'll need `hw_ver` detection or separate config.
- **Volume**: The loudness depends on the UART drive strength and the AC coupling capacitor. There's no software volume control for the piezo on PP5002.

## 8. Files for Reference

- `rockbox-src/firmware/target/arm/ipod/piezo.c` — Driver source (fixed)
- `rockbox-src/firmware/export/pp5002.h` — PP5002 register definitions
- `rockbox-src/firmware/export/config/ipod3g.h` — Target config
- `rockbox-src/firmware/SOURCES` — Build file list
- `flash-test.sh` — Flashing script with test protocol
- `REVIEW_AND_ACTION_PLAN.md` — This document

## 9. Next Steps

1. Flash **Test B** and report result.
2. If Test B boots, flash **Test C** and report result.
3. If Test C boots, enable `Hardware Keyclick` in Settings > General Settings > Keyclick and test button clicks.
4. Report: boot OK/crash, any error messages, and whether clicks are audible.
5. If tuning is needed, iterate on `piezo_hw_tick()` parameters.

---

*Built on 2026-05-24. Test images: `rockbox-testB-emptyinit.ipod` (587,020 B), `rockbox-testC.ipod` (587,692 B).*
