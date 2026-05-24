# iPod 3rd Generation — Device Profile & Troubleshooting Notes

**Device:** iPod 3rd Generation (2003)  
**Capacity:** 15GB  
**Back:** Chrome  
**Front:** Touch wheel + 4 touch buttons under display  
**SoC:** PortalPlayer PP5002 (not PP5020/PP5022)  
**Storage:** CF card adapter (flash mod, >127GB triggers LBA48 + 4K alignment)  
**Host:** macOS (Apple Silicon)  
**Date Setup:** 2026-05-24

---

## 1. Bootloader

**iPodLoader2 v2.9.0d** (built from source: `crozone/ipodloader2`)

- Source cloned to: `~/SPOON_GIT/ipodloader2`
- Built with: `arm-none-eabi-gcc` 16.1.0 (via Homebrew)
- Build command: `make` (produces `loader.bin` ~56KB)
- Installed via: custom-built `ipodpatcher` (Rockbox source, compiled natively for Apple Silicon)
- Install command: `sudo ipodpatcher /dev/disk4 -ab loader.bin`
- Original firmware backup: `~/SPOON_GIT/original_boot_partition.bin`

### Known Boot Quirk
After installing or updating the bootloader, the **first reboot may still boot Apple OS**. The PP5002 boot ROM caches the firmware image. A **full power cycle** (unplug, let sit, reset again) forces the ROM to re-read the modified OSOS from flash. This is expected behavior on the 3G.

---

## 2. Firmware/Software Stack

| Menu Entry | What It Boots |
|-----------|---------------|
| Apple OS | `ramimg` — stock firmware already loaded in RAM by the boot ROM |
| Rockbox | `(hd0,1)/.rockbox/rockbox.ipod` — existing Rockbox install |
| ZeroSlackr | `(hd0,1)/boot/vmlinux` — iPod Linux with loop-mounted ext3 rootfs |
| Disk Mode | `diskmode` — Apple's emergency disk mode |
| Sleep | `standby` — powers down |

### Rockbox
- Already installed on device before bootloader swap
- Boot path: `/.rockbox/rockbox.ipod` on FAT32 data partition
- **Known Issue:** Clickwheel/keypress sounds do NOT work (see Section 5)

### ZeroSlackr (iPod Linux)
- Distribution: `ZeroSlackr-SVN-snapshot-2008-08-11.7z`
- Downloaded from: SourceForge
- Kernel: `/boot/vmlinux`
- Rootfs: `/boot/userland.ext3` (loop-mounted via `root=/dev/hda2 rootfstype=vfat rw quiet`)
- Apps installed: iBoy (GB/GBC), igpSP (GBA), iAtari800, iDarcNES, iGameGear, iPodMAME
- Apps path on iPod: `/ZeroSlackr/opt/Emulators`
- Boot argument `autoexec=` can skip ZeroLauncher and boot directly into emulators to save RAM

---

## 3. Hardware Differences vs Later iPods

The 3G uses **PP5002**, which differs significantly from PP5020 (4G/Photo/Mini) and PP5022 (Video/Nano):

| Feature | PP5002 (3G) | PP5020 (4G–5G) | PP5022 (Video/Nano) |
|--------|-------------|----------------|---------------------|
| SDRAM base | `0x28000000` | `0x10000000` | `0x10000000` |
| IRAM (Fast RAM) size | 96KB (`0x18000`) | 96KB (`0x18000`) | 128KB (`0x20000`) |
| LCD base | `0x70008A0C` (different init) | `0x70008A0C` | `0x70008A0C` |
| IDE base | `IPOD_PP5002_IDE_PRIMARY_BASE` | `IPOD_PP5020_IDE_PRIMARY_BASE` | same as PP5020 |
| Piezo/beep | **None** — uses serial/I2C | `0x7000a000` piezo register | same as PP5020 |
| sysinfo pointer | `0x40017f1c` | `0x40017f1c` | `0x4001ff1c` |
| hw_ver value | `< 0x4` | `0x4`–`0xB` | `0xC` |

### Key Code Paths in iPodLoader2

**`ipodhw.c:502-513`** — PP5002 initialization:
```c
} else if( hw_ver < 0x4 ) { /* 3G / 2G / 1G */
    ipod.lcd_base      = IPOD_PP5002_LCD_BASE;
    ipod.lcd_busy_mask = 0x8000;
    ipod.lcd_width     = 160;
    ipod.lcd_height    = 128;
    ipod.lcd_type      = 0;
    ipod.lcd_format    = IPOD_LCD_FORMAT_2BPP;
    ipod.usec_timer    = IPOD_PP5002_USEC_TIMER;
    ipod.ide_base      = IPOD_PP5002_IDE_PRIMARY_BASE;
    ipod.ide_control   = IPOD_PP5002_IDE_PRIMARY_CONTROL;
    ipod.mem_base      = 0x28000000;
    ipod.mem_size      = 0x02000000;
}
```

**`ipodhw.c:250-271`** — Beep function (CRITICAL for clickwheel sound issue):
```c
void ipod_beep(int duration_ms, int period) {
  if (ipod.hw_ver >= 4) {
    // PP5020/PP5022: uses 0x7000a000 piezo register
    outl(0x80000000 | 0x800000 | (period & 0xffff), 0x7000a000);
    // ... timing delay ...
    outl(0x0, 0x7000a000);  /* piezo off */
  } else {
    // !!! still missing -- need to write to serial port
  }
}
```

**`keypad.c:618-622`** — GPIO interrupt disable for PP5002:
```c
if( ipod_hw_ver < 4 ) {
    outb(0x00, IPOD_PP5002_GPIOA_INT_EN);
} else {
    outb(0x00, IPOD_PP5002_GPIOA_INT_EN);
    outb(0x00, IPOD_PP5002_GPIOB_INT_EN);
}
```

**`startup.s:68-90`** — CPU detection at boot:
```asm
_start:
    ldr     r0, =0xff000000
    and     r8, pc, r0          ; r8 = SDRAM base (0x28000000 = PP5002)
    cmp     r8, #PP5002_SDRAM  ; Z flag set if PP5002
```

---

## 4. CF Card / Flash Adapter

The ATA driver (`ata2.c`) auto-detects flash mods:

- Drive size > 127GB → enables **4K alignment** (`alignment_log2 = 3`)
- This means reads are aligned to 8-block (4096 byte) boundaries
- Overspill is cached in an 8KB LRU cache (16 × 512 byte blocks)
- LBA48 is auto-enabled for drives > 137GB

The 3G's PP5002 IDE controller uses different PIO base addresses than PP5020, handled in `ata_init()` via `ipod->ide_base` / `ipod->ide_control`.

---

## 5. Clickwheel Sound Issue — Developer Notes

### Problem Statement
Rockbox firmware produces **no clickwheel/keypress sound feedback** on this iPod 3G. The same Rockbox build works correctly on 4G/5G models.

### Root Cause (Confirmed)
The iPod 3G does **not** have a piezoelectric buzzer. Instead, audio feedback (clicks/beeps) is generated via the **PCF50605 Power Management Unit (PMU)** through a **serial/I2C interface**.

In `ipodhw.c`, the `ipod_beep()` function explicitly has a **stub for PP5002**:
```c
} else {
    // !!! still missing -- need to write to serial port
}
```

The iPodLinux wiki confirms this:
> "1G, 2G and 3G models can't make beeps nor clicks via their piezo buzzer. Reason is just lazyness. Perhaps one day someone will make the effort to add the code (serial comms) to the loader."

### What Needs to Be Implemented

1. **I2C communication to PCF50605** — The PMU is on the I2C bus at address `0x08` (same as later models, but different register map for beep).

2. **PCF50605 register for beep/click** — The PCF50605 has an `OOC` (On/Off Control) register or similar that controls a tone generator. The exact register and bit pattern need to be determined from:
   - PCF50605 datasheet (NXP/Philips)
   - Original Apple firmware reverse engineering
   - Linux kernel `pcf50605` driver for iPod

3. **iPodLoader2 `ipodhw.c` modification** — Implement the missing `else` branch in `ipod_beep()` for `hw_ver < 4`.

4. **Rockbox beep driver** — Rockbox has its own beep/click driver (`firmware/drivers/piezo.c` or similar) that likely only implements the `0x7000a000` piezo register path. It needs a PP5002 serial path added.

### Historical References
- PCF50605 is the PMU used in 1G–3G iPods
- The I2C base address on PP5002 differs from PP5020 (see `ipodhw.c:ipod_i2c_init` for differences)
- On PP5002: `ipod_i2c_base = 0x...` (to be determined from `ipodhw.c` I2C init)

### Files to Investigate

| File | Location | Relevance |
|------|----------|-----------|
| `ipodhw.c` | `ipodloader2/ipodhw.c:250-271` | Stub beep function for PP5002 |
| `keypad.c` | `ipodloader2/keypad.c` | Input handling, may have click hooks |
| `ipodhw.c` | `ipodloader2/ipodhw.c:208-232` | I2C init (`ipod_i2c_init`) |
| Rockbox `piezo.c` | Rockbox firmware tree | Rockbox beep driver |
| PCF50605 datasheet | NXP/Philips | PMU register map |
| Apple OS disassembly | Firmware reverse engineering | How Apple generates clicks on 3G |

---

## 6. Directory Layout on Device

```
/Volumes/IPOD/ (FAT32 data partition)
├── loader.cfg          ← iPodLoader2 config
├── .rockbox/
│   └── rockbox.ipod    ← Rockbox firmware
├── boot/
│   ├── vmlinux         ← ZeroSlackr Linux kernel
│   ├── userland.ext3   ← loop-mounted rootfs
│   └── boot.pzm        ← boot tune
├── etc/                ← ZeroSlackr system files
├── bin/                ← ZeroSlackr binaries
├── dev/                ← ZeroSlackr device files
└── ZeroSlackr/         ← ZeroSlackr apps/opt tree
    └── opt/
        └── Emulators/  ← iBoy, igpSP, etc.
```

---

## 7. Build Environment

- **Host OS:** macOS 25.4.0, Apple M5 Pro (arm64)
- **Cross compiler:** `arm-none-eabi-gcc` 16.1.0 (Homebrew)
- **Native compiler:** Apple Clang (for ipodpatcher)
- **Archive tool:** `p7zip` 17.06 (for ZeroSlackr .7z)

### Build Commands
```bash
# iPodLoader2
cd ~/SPOON_GIT/ipodloader2
make                    # produces loader.bin

# ipodpatcher (needed for Apple Silicon)
cd ~/SPOON_GIT/rockbox-source/utils/ipodpatcher
clang -O2 -Wall -DVERSION=\"dev\" -o ipodpatcher \
  main.c ipodpatcher.c fat32format.c arc4.c \
  ipodio-posix.c ipodpatcher-aupd.c \
  -framework CoreFoundation -framework IOKit
```

---

## 8. loader.cfg (Current)

```
backlight = 1
timeout = 5
default = 2
disable_boot_tune = 1

Apple OS @ ramimg
Rockbox @ (hd0,1)/.rockbox/rockbox.ipod
ZeroSlackr @ (hd0,1)/boot/vmlinux root=/dev/hda2 rootfstype=vfat rw quiet
Disk Mode @ diskmode
Sleep @ standby
```

Note: `default = 2` means Rockbox auto-boots after 5 seconds. Change to `3` for ZeroSlackr default.

---

## 9. Recovery Procedures

### Restore original firmware
```bash
# Put iPod in Disk Mode first
sudo ipodpatcher /dev/disk4 -w original_boot_partition.bin
```

### Factory restore (nuclear option)
Restore via iTunes/Finder. Wipes all data but returns to factory state.

### Fix bad loader.cfg
If the config is broken and you can't boot anything:
1. Reset iPod
2. Immediately hold **Play/Pause + Select** → Disk Mode
3. Edit or replace `loader.cfg` on the FAT32 partition

---

## 10. Relevant Source Code Repositories

| Repo | Path | Purpose |
|------|------|---------|
| `crozone/ipodloader2` | `~/SPOON_GIT/ipodloader2` | Bootloader (has PP5002 beep stub) |
| `Rockbox/rockbox` | `~/SPOON_GIT/rockbox-source` | ipodpatcher + Rockbox firmware |
| Project ZeroSlackr | SourceForge | iPod Linux distribution |

---

*Document generated: 2026-05-24*  
*For developer use — troubleshooting clickwheel sound on iPod 3G (PP5002)*
