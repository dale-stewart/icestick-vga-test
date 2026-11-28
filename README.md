# iCEstick VGA Test

A Verilog VGA test-pattern demo for the Lattice iCEstick (iCE40-HX1K), driving
a Digilent PmodVGA board. It outputs 640×480 @ 60 Hz video with 4 bits per
colour channel (4,096 colours) and a choice of three test patterns.

Built with the open-source Yosys / nextpnr / IceStorm toolchain.

## Design

| File          | Purpose |
|---------------|---------|
| `vga.v`       | Top level (`vga`): PLL, sync counters, sync outputs, LEDs, pattern select and cycling |
| `gradients.v` | `gradients` pattern: 16-step red, green, blue and grey ramps |
| `colors.v`    | `colors` pattern: all 4,096 colours on one screen |
| `colorbars.v` | `colorbars` pattern: vertical colour bars |
| `vga.pcf`     | Pin constraints |
| `Makefile`    | Build, program and run the simulation tests |
| `sim/`        | Self-checking simulation testbenches (see Simulation tests) |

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

`rgb` is 12 bits, 4 per channel:

| Bits        | Channel |
|-------------|---------|
| `rgb[11:8]` | Red     |
| `rgb[7:4]`  | Green   |
| `rgb[3:0]`  | Blue    |

### Test patterns

All three patterns run at once, and the `PATTERN` parameter in `vga.v`
chooses which one reaches the output:

| `PATTERN` | Shows                                   | Colour depth       | LED |
|-----------|-----------------------------------------|--------------------|-----|
| 0         | `colors` only                           | 4 bits per channel | D1  |
| 1         | `colorbars` only                        | 2 bits per channel | D2  |
| 2         | `gradients` only                        | 4 bits per channel | D3  |
| 3         | Cycles 0 → 1 → 2 → 0 … (default)        | —                  | D1–D3 follow the pattern |

When cycling, each pattern stays on for `SECONDS_PER_PATTERN` seconds
(default 5). The frame rate is about 60.3 Hz, so 5 seconds is 300 frames.
Patterns change only at the end of a frame, so the picture never tears
mid-screen.

- **`gradients`** splits the screen into four 120-line bands: red, green, blue
  and grey. Each band is a 16-step ramp from off to full brightness, 32 pixels
  per step, with a 64-pixel black margin on each side. Every step should look
  different. Uneven or repeated steps mean a colour bit is missing or two bits
  are swapped.
- **`colors`** shows every one of the 4,096 colours. The screen is a grid of
  128 × 32 cells, each 5 pixels wide and 15 lines tall, grouped into 16 tiles
  of 16 × 16 cells (80 × 240 pixels), 8 across and 2 down. Each tile has one
  red level: 0–7 left to right along the top, 8–15 along the bottom. Within a
  tile, blue increases left to right and green increases top to bottom. The
  divisions by 5 and 15 use exact multiply-and-shift (`x * 205 >> 10`,
  `y * 547 >> 13`), which costs only adders.
- **`colorbars`** shows eight 80-pixel bars: white, yellow, cyan, green,
  magenta, red, blue, black.

`colorbars` produces 6-bit colour (`[5:4]` red, `[3:2]` green, `[1:0]`
blue). `vga.v` repeats each 2-bit value to fill 4 bits (`11` → `1111`,
`10` → `1010`, `01` → `0101`), so full-scale colours reach full brightness.

### Reset and LEDs

- The counters' reset, `clr`, is tied low inside the design rather than
  connected to a pin, so it can't float. The iCE40's registers start at 0
  after configuration, so the counters need no external reset.
- LEDs D1–D3 show the pattern on screen: D1 = `colors`, D2 = `colorbars`,
  D3 = `gradients`. D4 is held off. D5 lights when the PLL has locked.

## Connections: iCEstick → PmodVGA

The PmodVGA has two 12-pin connectors (J1 and J2) and 4 bits per channel. The
iCEstick's single Pmod header (J2) carries the upper two bits of each channel
and the syncs. Its 10-pin side header J3 carries the lower two bits.

### Upper bits and syncs: iCEstick Pmod header J2

| iCEstick J2 pin | FPGA pin | Signal   | PmodVGA connector | PmodVGA pin | PmodVGA signal |
|-----------------|----------|----------|-------------------|-------------|----------------|
| 1               | 78       | rgb[2]   | J1                | 9           | B2             |
| 2               | 79       | rgb[3]   | J1                | 10          | B3             |
| 3               | 80       | rgb[6]   | J2                | 3           | G2             |
| 4               | 81       | rgb[7]   | J2                | 4           | G3             |
| 7               | 87       | rgb[10]  | J1                | 3           | R2             |
| 8               | 88       | rgb[11]  | J1                | 4           | R3             |
| 9               | 90       | hsync    | J2                | 7           | HS             |
| 10              | 91       | vsync    | J2                | 8           | VS             |
| 5, 11           | —        | GND      | J1 and J2         | 5, 11       | GND            |
| 6, 12           | —        | 3.3 V    | J1 and J2         | 6, 12       | VCC            |

Pmod pin 1 is the square pad. Pins 1–6 form one row and pins 7–12 the other.
Ground must reach both PmodVGA connectors.

### Lower bits: iCEstick side header J3

J3 is a single row of 10 pins. Pins 1 and 2 are power and ground, and pins
3–10 are FPGA I/O bank 2.

| iCEstick J3 pin | FPGA pin (I/O name) | Signal  | PmodVGA connector | PmodVGA pin | PmodVGA signal |
|-----------------|---------------------|---------|-------------------|-------------|----------------|
| 1               | —                   | 3.3 V   | —                 | —           | not connected  |
| 2               | —                   | GND     | —                 | —           | not connected  |
| 3               | 62 (PIO2_17)        | rgb[9]  | J1                | 2           | R1             |
| 4               | 61 (PIO2_16)        | rgb[8]  | J1                | 1           | R0             |
| 5               | 60 (PIO2_15)        | rgb[5]  | J2                | 2           | G1             |
| 6               | 56 (PIO2_14)        | rgb[4]  | J2                | 1           | G0             |
| 7               | 48 (PIO2_13)        | rgb[1]  | J1                | 8           | B1             |
| 8               | 47 (PIO2_12)        | rgb[0]  | J1                | 7           | B0             |
| 9               | 45 (PIO2_11)        | unused  | —                 | —           | —              |
| 10              | 44 (PIO2_10)        | unused  | —                 | —           | —              |

The six lower-bit wires all come from J3 pins 3–8, which are next to each
other. J3's 3.3 V and GND pins don't need to be connected: the PmodVGA
already gets power and ground through the Pmod cable.

The J3 pin numbers follow the iCEstick user manual. Check which end is pin 1
against the board's silkscreen before wiring.

PmodVGA J2 pins 9 and 10 are not connected.

## Building and programming

Requires `yosys`, `nextpnr-ice40` and the IceStorm tools (`icepack`,
`iceprog`).

    make          # synthesise, place and route, pack, and program the flash
    make clean    # remove vga.json, vga.txt, vga.bin and the simulation build

To show one pattern instead of cycling, or to change the cycle time, edit
`parameter PATTERN` or `parameter SECONDS_PER_PATTERN` in `vga.v` and run
`make` again.

## Simulation tests

Requires Icarus Verilog (`iverilog`, `vvp`).

    make test           # run all tests (about 20 seconds)
    make test-colors    # run one test: colors, colorbars, gradients or vga

Each test is a self-checking testbench in `sim/`. It prints `PASS`, or
shows the first few mismatches and stops `make` with an error.

| Test             | Checks |
|------------------|--------|
| `tb_colors.v`    | Every pixel of a frame has the right colour, all 4,096 colours appear, and blanking is black |
| `tb_colorbars.v` | Every pixel of a frame is the right bar colour, and blanking is black |
| `tb_gradients.v` | Every pixel of a frame matches the ramps, each band reaches all 16 levels, and blanking is black |
| `tb_vga.v`       | The whole design over 7 frames: hsync and vsync timing, the pattern cycle (shortened to 2 frames per pattern), switching only at frame boundaries, the 2-to-4-bit colour-bar scaling, and the LEDs |

`tb_vga.v` replaces the iCE40 PLL with `sim/sb_pll40_core_stub.v`, which
passes the clock straight through. The PLL's frequency isn't simulated; the
testbench drives the clock at the pixel rate directly.

Compiled tests go in `sim/build/`, which git ignores.

### USB permissions (Linux)

If `iceprog` reports `Can't find iCE FTDI USB device` while `lsusb` shows
`0403:6010`, your user can't write to the USB device. Add a udev rule:

    echo 'ATTRS{idVendor}=="0403", ATTRS{idProduct}=="6010", MODE="0660", GROUP="plugdev", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/53-lattice-ftdi.rules
    sudo udevadm control --reload-rules && sudo udevadm trigger

Then unplug and replug the iCEstick.

On macOS you may need to unload any loaded FTDI driver kexts.

## Credits

The sync generator is adapted from the NERP demo `vga640x480.v`.
