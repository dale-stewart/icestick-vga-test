# iCEstick VGA Test

A Verilog VGA test-pattern demo for the Lattice iCEstick (iCE40-HX1K), driving
a Digilent PmodVGA board. It outputs 640×480 @ 60 Hz video showing an 8×8 grid
of all 64 colours available with 2 bits per channel.

Built with the open-source Yosys / nextpnr / IceStorm toolchain.

## Design

| File          | Purpose |
|---------------|---------|
| `vga.v`       | Top level (`vga`): PLL, sync counters, sync outputs, LEDs |
| `colors.v`    | `colors` pattern: 8×8 grid of all 64 colours (the one in use) |
| `colorbars.v` | `colorbars` pattern: vertical colour bars (alternative, not instantiated) |
| `vga.pcf`     | Pin constraints |
| `Makefile`    | Build and program |

### Pixel clock

The iCEstick's 12 MHz oscillator (pin 21) feeds an `SB_PLL40_CORE`:

    12 MHz × (DIVF+1) / ((DIVR+1) × 2^DIVQ) = 12 × 67 / (2 × 16) = 25.125 MHz

This is close enough to the standard 25.175 MHz VGA pixel clock for monitors
to lock on. The PLL's `LOCK` output drives LED D5.

### Timing

`hc` (0–799) and `vc` (0–520) count pixels and lines on every pixel clock.

| | Total | Sync pulse | Active video |
|---|---|---|---|
| Horizontal | 800 pixels | `hc` 0–95 (96) | `hc` 144–783 (640) |
| Vertical   | 521 lines  | `vc` 0–1 (2)   | `vc` 31–510 (480) |

Both syncs are active low. Outside the active area the pattern outputs black.

### Colour encoding

`rgb` is 6 bits, 2 per channel:

| Bits       | Channel |
|------------|---------|
| `rgb[5:4]` | Red     |
| `rgb[3:2]` | Green   |
| `rgb[1:0]` | Blue    |

In `colors.v` each grid cell is 80×60 pixels, and the cell at `(row, col)` gets
colour `(row << 3) | col`. So row selects red and the green MSB, column selects
the green LSB and blue, and the 64 cells cover every combination.

To show the colour bars instead, instantiate `colorbars` in place of `colors`
at the bottom of `vga.v`. (`colorbars.v` still declares `rgb` as a plain
`output`; change it to `output reg` as was done in `colors.v` to avoid a yosys
warning.)

### Reset and LEDs

- `clr` (pin 119, on the iCEstick's J1 side header) is an active-high
  asynchronous reset for the counters. Keep it low, or tied to ground, for
  normal operation.
- LEDs D1–D4 are held off. D5 lights when the PLL has locked.

## Connections: iCEstick → PmodVGA

The iCEstick has one 12-pin Pmod header (J2) and the PmodVGA has two (J1 and
J2), so a custom cable splits the eight signals across both PmodVGA
connectors.

The PmodVGA has 4 bits per channel. Only the **upper two bits** of each
channel (R3/R2, G3/G2, B3/B2) are connected. The lower two bits (R1/R0, G1/G0,
B1/B0) are left unconnected.

| iCEstick J2 pin | FPGA pin | Signal  | PmodVGA connector | PmodVGA pin | PmodVGA signal |
|-----------------|----------|---------|-------------------|-------------|----------------|
| 1               | 78       | rgb[0]  | J1                | 9           | B2             |
| 2               | 79       | rgb[1]  | J1                | 10          | B3             |
| 3               | 80       | rgb[2]  | J2                | 3           | G2             |
| 4               | 81       | rgb[3]  | J2                | 4           | G3             |
| 7               | 87       | rgb[4]  | J1                | 3           | R2             |
| 8               | 88       | rgb[5]  | J1                | 4           | R3             |
| 9               | 90       | hsync   | J2                | 7           | HS             |
| 10              | 91       | vsync   | J2                | 8           | VS             |
| 5, 11           | —        | GND     | J1 and J2         | 5, 11       | GND            |
| 6, 12           | —        | 3.3 V   | J1 and J2         | 6, 12       | VCC            |

PmodVGA pins not listed (J1 1, 2, 7, 8 = R0, R1, B0, B1; J2 1, 2 = G0, G1;
J2 9, 10 = not connected) are left unconnected.

Pmod pin 1 is the square pad. Pins 1–6 form one row and pins 7–12 the other.
Ground must reach both PmodVGA connectors.

## Building and programming

Requires `yosys`, `nextpnr-ice40` and the IceStorm tools (`icepack`,
`iceprog`).

    make          # synthesise, place and route, pack, and program the flash
    make clean    # remove vga.json, vga.txt and vga.bin

### USB permissions (Linux)

If `iceprog` reports `Can't find iCE FTDI USB device` while `lsusb` shows
`0403:6010`, your user can't write to the USB device. Add a udev rule:

    echo 'ATTRS{idVendor}=="0403", ATTRS{idProduct}=="6010", MODE="0660", GROUP="plugdev", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/53-lattice-ftdi.rules
    sudo udevadm control --reload-rules && sudo udevadm trigger

Then unplug and replug the iCEstick.

On macOS you may need to unload any loaded FTDI driver kexts.

## Credits

The sync generator is adapted from the NERP demo `vga640x480.v`.
