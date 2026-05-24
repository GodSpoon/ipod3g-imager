# iPod 3G Piezo Debug Guide

## What Changed

We've added **three independent debug channels** so you can see exactly what's happening:

1. **LCD screen output** during `piezo_init()` — shows register values for 2 seconds on boot
2. **`logf()` ring buffer** — captures a detailed execution trace
3. **File dump** — writes register state to `/piezo_debug.txt` on the iPod disk

## Test Images

| Image | Size | Description |
|-------|------|-------------|
| `rockbox-testB-emptyinit.ipod` | 587,020 B | Empty `piezo_init()`, isolates `BASETHREADS=17` |
| `rockbox-testC.ipod` | 587,692 B | Fixed driver, no debug overhead |
| `rockbox-testD-debug.ipod` | 591,708 B | Fixed driver + full debug output |

## How to Flash

```bash
./flash-test.sh D     # debug build
# OR
./flash-test.sh C     # clean fixed build (no debug delay)
# OR
./flash-test.sh B     # empty init baseline
```

## Debug Channel 1: LCD Screen

During boot, the screen will show this for **2 seconds** (the init thread pauses so you can read it):

```
PIEZO INIT
MUX1 xxxxxxxx
MUX2 xxxxxxxx
LCR xx MCR xx
LSR xx FCR xx
```

**What to look for:**
- If you **don't see this screen at all**, the device crashed before `piezo_init()` or the LCD wasn't initialized yet.
- If you see it and then the device crashes, the crash is happening AFTER piezo init (likely in the thread or scheduler).
- Note down the hex values — they show the actual hardware state after `piezo_hw_init()`.

## Debug Channel 2: logf Ring Buffer

`logf` is a 16KB circular buffer that captures a detailed trace. Every key event in `piezo.c` is logged:

- `PIEZO: init start`
- `PIEZO: hw_init start`
- `PIEZO: GPIO_MUX1=0x... MUX2=0x...`
- `PIEZO: init done`
- `PIEZO: thread start`
- `PIEZO: evt BEEP data=0x...`
- `PIEZO: evt TICK data=0x... dur=...`
- `PIEZO: stop`

### Viewing the log (if device boots)

1. Navigate to **System > Debug > Show Log File**
2. Use scroll wheel to browse the log entries
3. Look for `PIEZO:` entries

### Dumping the log to disk (if device boots)

1. Navigate to **System > Debug > Dump Log File**
2. This creates `/logf_dump.txt` on the iPod disk
3. Connect iPod to computer and read the file

### Viewing the log on crash

If the device crashes, the panic screen automatically calls `logf_panic_dump()`, which prints the most recent log entries directly on the panic screen. This means even if the device crashes, you may see the last few `PIEZO:` log lines on the panic screen below the PC address.

## Debug Channel 3: `/piezo_debug.txt`

After `piezo_init()` runs, it attempts to write `/piezo_debug.txt` to the root of the iPod disk. This file contains a snapshot of the UART registers:

```
=== Piezo Debug Dump ===
GPIO_MUX1: 0x........
GPIO_MUX2: 0x........
SER1_LCR:  0x..
SER1_MCR:  0x..
SER1_LSR:  0x..
SER1_FCR:  0x..
SER1_DLL:  0x..
SER1_DLM:  0x..
```

**Important caveat:** The filesystem may not be mounted during early init, so this file might not be created. If it is created, you can read it by mounting the iPod on your computer. If it's not there, rely on the LCD output and logf buffer instead.

## Test Procedure

### Step 1: Flash Test D (debug build)

```bash
./flash-test.sh D
```

### Step 2: Boot and observe

1. Eject iPod from macOS
2. Disconnect USB
3. Power on
4. **Watch the screen carefully** — do you see the "PIEZO INIT" screen?
5. Does it boot to the main menu?

### Step 3: Report what you see

Fill in this checklist:

- [ ] I see "PIEZO INIT" on screen during boot
- [ ] The hex values shown are: MUX1=`______` MUX2=`______` LCR=`__` MCR=`__` LSR=`__` FCR=`__`
- [ ] Device boots to main menu (Y/N)
- [ ] If crash: panic screen shows PC=`________` and error=`________________`
- [ ] If crash: panic screen shows any `PIEZO:` log lines below the PC

### Step 4: Test keyclick

If it boots:
1. Settings > General Settings > Keyclick
2. Enable **Hardware Keyclick**
3. Press buttons
4. Do you hear clicks? (Y/N)

### Step 5: Dump log

If it boots:
1. System > Debug > Show Log File
2. Note the last few `PIEZO:` entries
3. System > Debug > Dump Log File
4. Reconnect to computer and read `/logf_dump.txt`

### Step 6: Check for debug file

Mount the iPod on your computer and check if `/piezo_debug.txt` exists.

## Interpreting Results

| Observation | Meaning |
|-------------|---------|
| No "PIEZO INIT" screen, immediate crash | Crash happens before `piezo_init()` — not piezo related |
| "PIEZO INIT" shown, then crash | `piezo_hw_init()` or `create_thread()` succeeded, crash is later |
| Boots fine, no clicks | UART config is wrong (divisor, mux, or burst pattern) |
| Boots fine, clicks work | Driver is functional, maybe just needs tuning |
| logf shows `create_thread FAILED` | Out of thread slots — `BASETHREADS=17` is broken |

## Next Steps Based on Results

- **If Test D crashes during init** → Check if Test B boots. If Test B boots, the GPIO/UART writes in `piezo_hw_init()` are causing the crash.
- **If Test D boots but no clicks** → The UART config needs tuning. We'll adjust the baud rate divisor and burst pattern.
- **If Test D boots and clicks** → Success! Flash Test C (no debug overhead) for daily use.

## Files Modified for Debug

- `firmware/target/arm/ipod/piezo.c` — added `logf()`, LCD output, file dump
- `firmware/export/config/ipod3g.h` — added `#define ROCKBOX_HAS_LOGF`

## Cleaning Up

Once piezo is working, you can remove the debug overhead:
1. Remove `#define ROCKBOX_HAS_LOGF` from `ipod3g.h`
2. Remove `#define LOGF_ENABLE` from `piezo.c`
3. Remove the `piezo_debug_lcd_show()` and `piezo_debug_dump()` calls from `piezo_init()`
4. Remove the `logf()` calls from `piezo.c`
5. Rebuild with `make clean && make`

Or simply use Test C (`rockbox-testC.ipod`) which is the clean fixed build without debug.

---

*Built on 2026-05-24. Test image: `rockbox-testD-debug.ipod` (591,708 B).*
