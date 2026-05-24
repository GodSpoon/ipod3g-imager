# iPod 3rd Generation Rockbox Driver Research & Implementation Plan

## Hardware Clarification

The **iPod 3rd Generation (2003)** is NOT an "iPod Classic 3G" — the Classic line began with the 6th generation. The 3G iPod features:
- **PortalPlayer PP5002** SoC (dual ARM7 @ 90 MHz)
- **Touch wheel** with separate capacitive touch sensing (not the integrated "Click Wheel" of 4G+)
- **Four physical buttons** above the wheel (Menu, Back, Play/Pause, Forward)
- **Piezo electric buzzer** (part OWMB 757526s) for audible click feedback
- Dock Connector (first iPod with it), FireWire+USB

## Click Wheel / Touch Wheel Status

### Current Rockbox Implementation
- Driver: `firmware/target/arm/ipod/button-1g-3g.c`
- The 3G touch wheel uses **GPIOA quadrature encoding** (bits 6-7) for scroll direction
- Buttons use GPIOA bits 0-4 (active low)
- Hold switch on GPIOA bit 5 (active low on 3G)
- Already has `HAVE_SCROLLWHEEL`, `HAVE_WHEEL_ACCELERATION`, `HAVE_WHEEL_POSITION`
- **Assessment: FUNCTIONAL** — no known major driver gaps

### Hardware Interface
```c
GPIOA_ENABLE = 0xff;      // All inputs
GPIOA_INT_LEV = ~state;   // Toggle interrupt level
GPIOA_INT_CLR = source;   // Ack interrupts

// Hold switch (3G active low)
!(GPIOA_INPUT_VAL & 0x20) -> hold engaged

// Scroll wheel (quadrature on bits 6-7)
(state & 0xc0) >> 6 -> wheel position
```

## Piezo Transducer Status

### Hardware
- **Part**: OWMB 757526s (4 pins, 2 active, 2 dummy)
- **Drive method on PP5002**: UART1 TX pin, AC-coupled to piezo
- **Drive method on PP5020+**: Dedicated PWM peripheral at 0x7000a000

### Current Rockbox Gap
1. `firmware/SOURCES` explicitly excludes `piezo.c` for `IPOD_3G` and `IPOD_1G2G`
2. `firmware/export/config/ipod3g.h` does NOT define `HAVE_HARDWARE_CLICK`
3. `piezo.c` only implements PP5020 PWM register access (`0x7000a000`)
4. PP5002 UART1 base address (`0xc0006040`) is not defined in `pp5002.h`

### iPodLinux Reference
From `arch/armnommu/mach-ipod/hardware.c`:
```c
void ipod_serial_init(void) {
    // Enable ttyS1 (piezo) on PP5002
    if (hw_ver <= 0x3) {
        outl(inl(0xcf004040) & ~(1<<12), 0xcf004040);
    }
    if (hw_ver == 0x3) {
        outl(inl(0xcf004040) | (1<<8) | (1<<4), 0xcf004040);
        outl(0x801c, 0xcf004048);
    }
}
```

From `include/asm-armnommu/arch-ipod/serial.h`:
```c
#define PP5002_IPOD_SER1_BASE   0xc0006040   // UART1 for piezo
#define BASE_BAUD               (24576000 / 16)
#define iomem_reg_shift: 2
```

### How UART1 Drives the Piezo
The piezo is AC-coupled to the UART1 TX pin. To produce a tone:
1. Configure UART1 baud rate divisor for target frequency
2. Enable UART1 TX
3. Write bytes to THR to create square wave transitions
4. Each bit transition creates a mechanical "click" or tone burst

For a short click (like stock iPod OS), a brief burst at ~2-4 kHz is sufficient.

## Implementation Plan

### Files to Modify

1. **`firmware/export/pp5002.h`**
   - Add PP5002 UART1 register definitions (`SER1_BASE`, `SER1_THR`, `SER1_LCR`, `SER1_LSR`, etc.)
   - Add GPIO mux registers used for UART1 pin routing (`0xcf004040`, `0xcf004048`)

2. **`firmware/target/arm/ipod/piezo.c`**
   - Add `#ifdef CONFIG_CPU == PP5002` hardware path
   - Implement `pp5002_piezo_hw_init()` — configure UART1 pins and enable
   - Implement `pp5002_piezo_hw_tick(freq, duration)` — set baud divisor, send pattern
   - Implement `pp5002_piezo_hw_stop()` — disable UART1 / stop transmission
   - Keep existing PP5020 PWM path intact

3. **`firmware/export/config/ipod3g.h`**
   - Add `#define HAVE_HARDWARE_CLICK`

4. **`firmware/SOURCES`**
   - Remove the `#ifndef IPOD_3G` guard around `target/arm/ipod/piezo.c`
   - Replace with CPU-based guard: include piezo.c for all `CPU_PP` iPods

5. **`apps/main.c`** (verify)
   - `piezo_init()` already guarded by `#ifdef HAVE_HARDWARE_CLICK` — no change needed

### Build System

```bash
# Install cross compiler (macOS)
brew install arm-none-eabi-gcc

# Configure build
mkdir -p build-ipod3g && cd build-ipod3g
../rockbox-src/tools/configure --target=ipod3g --type=n --compiler-prefix=arm-none-eabi-

# Build
make -j$(sysctl -n hw.ncpu)

# Output: rockbox.ipod (firmware binary)
```

### Testing Workflow

Since we cannot unit-test embedded firmware without hardware:

1. **Compile verification** — build must succeed with zero errors
2. **Simulator build** — `../tools/configure --target=ipod3g --type=s` for UI testing (piezo won't function in sim)
3. **Physical device test** (requires iPod 3G):
   - Install Rockbox build with piezo enabled
   - Navigate to Settings > System > Keyclick > "Hardware Keyclick"
   - Verify audible click on button press and scroll
   - Compare tone/timbre to stock iPod OS

### Risk Areas

1. **UART1 baud rate accuracy** — PP5002 uses 24 MHz UART clock. The divisor math must be verified on real hardware.
2. **GPIO mux conflicts** — `0xcf004040` / `0xcf004048` may affect other peripherals. Changes must match stock OS init exactly.
3. **Power consumption** — UART1 must be powered down when not clicking to preserve battery.
4. **Volume level** — The piezo is AC-coupled; drive strength and duty cycle affect loudness. May need tuning.

## Next Steps

1. Apply register definitions to `pp5002.h`
2. Implement PP5002 UART1 piezo backend in `piezo.c`
3. Enable `HAVE_HARDWARE_CLICK` in `ipod3g.h`
4. Fix `firmware/SOURCES` inclusion
5. Build and verify compilation
6. Flash to physical iPod 3G and iterate on timing/volume
