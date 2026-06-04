# iPod 3rd Generation — Device Profile & Setup Guide

**Device:** iPod 3rd Generation (2003)  
**Name:** dinospoon  
**Capacity:** 15GB original / 128GB CF flash mod  
**Back:** Chrome  
**Front:** Touch wheel + 4 touch buttons under display  
**SoC:** PortalPlayer PP5002 (not PP5020/PP5022)  
**Storage:** CF card adapter (flash mod, >127GB triggers LBA48 + 4K alignment)  
**Host:** macOS (Apple Silicon)  
**Date Setup:** 2026-06-04

---

## Quick Start

To set up Rockbox + iPodLoader2 dual-boot:

```bash
cd ~/SPOON_GIT/ipod3g
bash setup-rockbox.sh
```

Follow the prompts. The script will:
1. Create a custom MBR partition table
2. Write Apple firmware to the firmware partition
3. Format the data partition as FAT32 (named "DINOSPOON")
4. Install iPodLoader2 bootloader
5. Copy Rockbox + loader.cfg

**After the script completes:**
- Disconnect USB
- **Full power cycle** (critical for PP5002): unplug, wait a few seconds, hard reset with Menu+Select
- The first boot may still show Apple OS (boot ROM caches OSOS)
- Power cycle again if needed to see the iPodLoader2 menu
- Select "Rockbox" from the menu

---

## Scripts

| Script | Purpose |
|--------|---------|
| `setup-rockbox.sh` | **Full setup** — partitions, formats FAT32, installs iPodLoader2 + Rockbox |
| `update-rockbox.sh` | **Quick update** — re-flashes Rockbox + loader without wiping data |
| `wipe-ipod.sh` | **Stock restore** — restores pure Apple OS (HFS+, no Rockbox) |
| `flash-test.sh` | Flash test Rockbox builds for piezo click experiments |

---

## Bootloader

**iPodLoader2 v2.9.0d** (built from source: `crozone/ipodloader2`)

- Source cloned to: `~/SPOON_GIT/ipodloader2`
- Built with: `arm-none-eabi-gcc` 16.1.0 (via Homebrew)
- Build command: `make` (produces `loader.bin` ~57KB)
- Installed via: `ipodpatcher` (Rockbox source, compiled natively for Apple Silicon)
- Install command: `sudo ipodpatcher /dev/diskX -ab loader.bin`

### Known Boot Quirk
After installing or updating the bootloader, the **first reboot may still boot Apple OS**. The PP5002 boot ROM caches the firmware image. A **full power cycle** (unplug, let sit, reset again) forces the ROM to re-read the modified OSOS from flash. This is expected behavior on the 3G.

---

## Firmware/Software Stack

| Menu Entry | What It Boots |
|-----------|---------------|
| Apple OS | `ramimg` — stock firmware already loaded in RAM by the boot ROM |
| Rockbox | `[fat]/.rockbox/rockbox.ipod` — Rockbox from FAT32 data partition |
| Disk Mode | `diskmode` — Apple's emergency disk mode |
| Sleep | `standby` — powers down |

### Rockbox
- Boot path: `/.rockbox/rockbox.ipod` on FAT32 data partition
- Built from: `~/SPOON_GIT/rockbox-src` (custom build with PP5002 piezo experiments)
- **Note:** Clickwheel/keypress sounds do NOT work on 3G (see Section 5)

---

## Partition Layout (Winpod / MBR)

The device uses an **MBR ("Winpod")** partition scheme — this is **required** for Rockbox:

```
/dev/diskX:
  Partition 0 (type 0x00): Firmware/OSOS — 32MB, contains Apple firmware + iPodLoader2
  Partition 1 (type 0x0B): FAT32 data — ~119GB, contains .rockbox/, music, loader.cfg
```

**Why MBR?** Rockbox's on-device `disk.c` only parses MBR (0xAA55 signature). APM ("Macpod") breaks Rockbox file access entirely. The PP5002 boot ROM supports both APM and MBR, so Apple OS still boots fine.

---

## Hardware Differences vs Later iPods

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

---

## Clickwheel Sound Issue — Developer Notes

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

### What Needs to Be Implemented
1. **I2C communication to PCF50605** — The PMU is on the I2C bus at address `0x08`
2. **PCF50605 register for beep/click** — The exact register and bit pattern need to be determined
3. **iPodLoader2 `ipodhw.c` modification** — Implement the missing `else` branch
4. **Rockbox beep driver** — Add PP5002 serial path to `firmware/target/arm/ipod/piezo.c`

See `IPOD3G_PIEZO_RESEARCH_PLAN.md` and `DEBUG_GUIDE.md` for detailed investigation notes.

---

## Directory Layout on Device

```
/Volumes/DINOSPOON/ (FAT32 data partition)
├── loader.cfg          ← iPodLoader2 config
├── .rockbox/
│   └── rockbox.ipod    ← Rockbox firmware
│   └── codecs/         ← Audio codecs
│   └── rocks/          ← Plugins
│   └── themes/         ← UI themes
│   └── fonts/          ← Fonts
```

---

## Build Environment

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
make                    # produces ipodpatcher

# Rockbox
cd ~/SPOON_GIT/ipod3g/rockbox-build
make zip                # produces rockbox.zip
```

---

## Recovery Procedures

### Bootloader reinstall (no data loss)
```bash
cd ~/SPOON_GIT/ipod3g
./update-rockbox.sh
```

### Full Rockbox re-setup (wipes data)
```bash
cd ~/SPOON_GIT/ipod3g
./setup-rockbox.sh
```

### Restore original Apple firmware only
```bash
cd ~/SPOON_GIT/ipod3g
./wipe-ipod.sh
```

### Fix bad loader.cfg
If the config is broken and you can't boot anything:
1. Reset iPod
2. Immediately hold **Play/Pause + Select** → Disk Mode
3. Edit or replace `loader.cfg` on the FAT32 partition

---

## Relevant Source Code Repositories

| Repo | Path | Purpose |
|------|------|---------|
| `crozone/ipodloader2` | `~/SPOON_GIT/ipodloader2` | Bootloader (has PP5002 beep stub) |
| `Rockbox/rockbox` | `~/SPOON_GIT/rockbox-source` | ipodpatcher + Rockbox firmware |

---

*Document updated: 2026-06-04*  
*For developer use — troubleshooting iPod 3G (PP5002) with Rockbox*
