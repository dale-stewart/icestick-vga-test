# iCEstick VGA Test

A Verilog VGA test-pattern demo for the Lattice iCEstick (iCE40-HX1K), driving
a Digilent PmodVGA board. It outputs 640×480, 800×600, 1024×768 or
1280×1024 video at 60 Hz, with 4 bits per colour channel (4,096 colours) and
four test patterns, one of them a picture held in the FPGA's block RAM.

Built with the open-source Yosys / nextpnr / IceStorm toolchain.

## Design

| File          | Purpose |
|---------------|---------|
| `vga.v`       | Top level (`vga`): PLL, counters, output pipeline, LEDs, pattern select and cycling |
| `vga_timing.vh` | Video timing for each resolution |
| `gradients.v` | `gradients` pattern: 16-step red, green, blue and grey ramps |
| `colors.v`    | `colors` pattern: all 4,096 colours on one screen |
| `colorbars.v` | `colorbars` pattern: vertical colour bars |
| `image.v`     | `image` pattern: an 80 × 64 picture from block RAM |
| `image.png`   | The picture for the `image` pattern |
| `image.hex`   | `image.png` converted to memory contents (generated, but committed) |
| `tools/img2hex.py` | Converts an image to `image.hex` |
| `vga.pcf`     | Pin constraints |
| `Makefile`    | Build, program and run the simulation tests |
| `sim/`        | Self-checking simulation testbenches (see Simulation tests) |

### Resolution

The `RESOLUTION` parameter in `vga.v` picks the video mode:

| `RESOLUTION` | Mode | Pixel clock (standard) | Frame rate | Syncs |
|---|---|---|---|---|
| 0 | 640×480 (VGA) | 25.125 MHz (25.175) | 60.3 Hz | active low |
| 1 | 800×600 (SVGA) | 39.75 MHz (40) | 59.9 Hz | active high |
| 2 | 1024×768 (XGA) | 65.25 MHz (65) | 60.2 Hz | active low |
| 3 (default) | 1280×1024 (SXGA) | 108 MHz (108) | 60.0 Hz | active high |

SVGA, XGA and SXGA use the VESA 60 Hz timings. Use a lower resolution for a
monitor that can't do SXGA, or if the wiring struggles at 108 MHz (soft or
ghosted edges on the colour bars are the usual sign).

### Pixel clock

The iCEstick's 12 MHz oscillator (pin 21) feeds an `SB_PLL40_CORE`:

    12 MHz × (DIVF+1) / ((DIVR+1) × 2^DIVQ)

    640×480:   12 × 67 / (2 × 16) = 25.125 MHz   (DIVR 1, DIVF 66, DIVQ 4)
    800×600:   12 × 53 / (1 × 16) = 39.75 MHz    (DIVR 0, DIVF 52, DIVQ 4)
    1024×768:  12 × 87 / (1 × 16) = 65.25 MHz    (DIVR 0, DIVF 86, DIVQ 4)
    1280×1024: 12 × 72 / (1 × 8)  = 108 MHz      (DIVR 0, DIVF 71, DIVQ 3)

These are the closest the PLL can get to each standard clock (found with
`icepll`). Only 108 MHz is exact; the others are within 0.6%, and the frame
rate moves by the same amount, which monitors accept. The PLL's `LOCK`
output drives LED D5.

### Timing

`hc` and `vc` count pixels and lines from the start of the sync pulse.
`vga_timing.vh` holds the numbers for every mode:

| | 640×480 | 800×600 | 1024×768 | 1280×1024 |
|---|---|---|---|---|
| Pixels per line | 800 | 1,056 | 1,344 | 1,688 |
| hsync pulse (`hc`) | 0–95 | 0–127 | 0–135 | 0–111 |
| Active pixels (`hc`) | 144–783 | 216–1015 | 296–1319 | 360–1639 |
| Lines per frame | 521 | 628 | 806 | 1,066 |
| vsync pulse (`vc`) | 0–1 | 0–3 | 0–5 | 0–2 |
| Active lines (`vc`) | 31–510 | 27–626 | 35–802 | 41–1064 |

Outside the active area the output is black.

Two more counters, `x` and `y`, step alongside `hc` and `vc` and give the
position within the active area (`x = hc − 360` at SXGA, wrapping modulo
2048). They are 0 at the first active pixel and line, and at least the
active width or height outside the active area. The patterns use `x` and `y`
directly, so they need no subtraction.

At 108 MHz a pixel lasts only 9.26 ns, so the logic is pipelined to fit:

1. The counters feed the patterns.
2. Each pattern's colour, and the sync pulse flags, are registered.
3. The selected pattern and the syncs are registered again and drive the
   pins.

Colour and syncs are delayed by the same 2 pixels, which the monitor can't
see. Registering the outputs also makes every colour and sync bit change on
the same clock edge, which keeps colour edges clean.

The build tells nextpnr to meet 108 MHz, and it stops with an error if the
design is too slow.

### Colour encoding

`rgb` is 12 bits, 4 per channel:

| Bits        | Channel |
|-------------|---------|
| `rgb[11:8]` | Red     |
| `rgb[7:4]`  | Green   |
| `rgb[3:0]`  | Blue    |

### Test patterns

All four patterns run at once, and the `PATTERN` parameter in `vga.v`
chooses which one reaches the output:

| `PATTERN` | Shows                                   | Colour depth       | LED |
|-----------|-----------------------------------------|--------------------|-----|
| 0         | `colors` only                           | 4 bits per channel | D1  |
| 1         | `colorbars` only                        | 4 bits per channel | D2  |
| 2         | `gradients` only                        | 4 bits per channel | D3  |
| 3         | `image` only                            | 4 bits per channel | D4  |
| 4         | Cycles 0 → 1 → 2 → 3 → 0 … (default)    | —                  | D1–D4 follow the pattern |

When cycling, each pattern stays on for `SECONDS_PER_PATTERN` seconds
(default 5). Every mode runs at about 60 Hz, so 5 seconds is 300 frames.
Patterns change only at the end of a frame, so the picture never tears
mid-screen.

Each pattern scales to the resolution:

| | 640×480 | 800×600 | 1024×768 | 1280×1024 |
|---|---|---|---|---|
| `colors` cell size | 5 × 15 | 6 × 18 | 8 × 24 | 10 × 32 |
| `colors` border | none | 16 px each side, 12 lines top and bottom | none | none |
| `gradients` step width | 32 | 32 | 32 | 64 |
| `gradients` side margins | 64 | 144 | 256 | 128 |
| `gradients` band height | 120 | 150 | 192 | 256 |
| `colorbars` bar width | 80 | 100 | 128 | 160 |
| `image` tile size | 7 × 7 | 9 × 9 | 12 × 12 | 16 × 16 |
| `image` border | 40 px each side, 16 lines top and bottom | 40 px each side, 12 lines top and bottom | 32 px each side | none |

- **`gradients`** splits the screen into four equal bands: red, green, blue
  and grey. Each band is a 16-step ramp from off to full brightness, centred
  with a black margin on each side. The step width is the largest power of
  two no more than a twentieth of the screen width, so each step is a simple
  shift of `x`. Every step should look different. Uneven or repeated steps
  mean a colour bit is missing or two bits are swapped.
- **`colors`** shows every one of the 4,096 colours as a grid of 128 × 32
  cells, using the largest whole-pixel cell that fits. If the screen isn't
  an exact multiple, as at 800×600, the grid is centred with a black border.
  The cells form 16 tiles of 16 × 16 cells, 8 across and 2 down. Each tile
  has one red level: 0–7 left to right along the top, 8–15 along the bottom.
  Within a tile, blue increases left to right and green increases top to
  bottom. The cell column and row come from small counters that step with
  `x` and `y`; dividing `x` and `y` instead would be too slow at 108 MHz.
- **`colorbars`** shows eight equal bars: white, yellow, cyan, green,
  magenta, red, blue, black.
- **`image`** shows an 80 × 64 picture of 12-bit pixels, each drawn as a
  square tile: the largest that fits, so the picture keeps its shape,
  centred with a black border where needed. At 1280×1024 the 16 × 16 tiles
  fill the screen exactly.

### Image memory

The `image` pattern's 80 × 64 × 12 bits = 61,440 bits sit in the HX1K's
block RAM, which has 16 blocks of 4 Kbit (65,536 bits). Yosys sets up 15 of
them as 1024 × 4 bits: three side by side for the 12-bit width, and five
deep for the 5,120 pixels. The contents come from `image.hex` and are loaded
when the FPGA is configured, so they are part of `vga.bin`.

As in `colors`, the RAM address comes from counters that step with `x` and
`y`: one moves on a pixel every tile width, and one moves on a row (80
words) every tile height. The RAM read is registered, so it takes the place
of the first output register stage, and the picture lines up with the other
patterns.

To show a different picture, replace `image.png` (or set `IMAGE` in the
`Makefile`) and run `make`. Any format Pillow can read works. It is scaled
and centre-cropped to 80 × 64 (5:4) and each channel is rounded to 4 bits.
`image.hex` is committed, so a build only needs Python 3 and Pillow when the
image changes. The included picture is a sunset over a lake, drawn for this
project; it has smooth sky gradients and small details that show up
mistakes in the address counters.

### Reset and LEDs

- The counters' reset, `clr`, is tied low inside the design rather than
  connected to a pin, so it can't float. The iCE40's registers start at 0
  after configuration, so the counters need no external reset.
- LEDs D1–D4 show the pattern on screen: D1 = `colors`, D2 = `colorbars`,
  D3 = `gradients`, D4 = `image`. D5 lights when the PLL has locked.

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
`iceprog`). Changing the picture also needs Python 3 with Pillow.

    make          # synthesise, place and route, pack, and program the flash
    make clean    # remove vga.json, vga.txt, vga.bin and the simulation build

To change resolution, show one pattern instead of cycling, or change the
cycle time, edit `parameter RESOLUTION`, `parameter PATTERN` or
`parameter SECONDS_PER_PATTERN` in `vga.v` and run `make` again.

## Simulation tests

Requires Verilator 5 (with a C++ compiler), or Icarus Verilog (`iverilog`,
`vvp`) with `SIM=icarus`.

    make -j test              # run every test at every resolution, in parallel (about 8 seconds)
    make test-colors          # one test at every resolution: colors, colorbars, gradients, image or vga
    make run-colors-xga       # one test at one resolution: vga, svga, xga or sxga
    make -j test SIM=icarus   # the same tests with Icarus Verilog (about 3 minutes)

Each test is a self-checking testbench in `sim/`, run at all four
resolutions (20 runs in all). It prints `PASS`, or shows the first few
mismatches and stops `make` with an error.

Verilator is the default: it compiles each testbench into a program, which
runs about 50 times faster than Icarus Verilog's interpreter. Unlike Icarus,
it has no unknown (X) values, so it can't spot a signal that is never set;
run the tests with `SIM=icarus` now and then as a second opinion. Verilator's
lint and style warnings (mostly mixed widths in comparisons with constants)
are turned off; any other warning stops the build. The testbenches work the
same in both simulators.

| Test             | Checks |
|------------------|--------|
| `tb_colors.v`    | Every pixel of a frame has the right colour, all 4,096 colours appear, and blanking is black |
| `tb_colorbars.v` | Every pixel of a frame is the right bar colour, and blanking is black |
| `tb_gradients.v` | Every pixel of a frame matches the ramps, each band reaches all 16 levels, and blanking is black |
| `tb_image.v`     | `image.hex` is complete, every pixel shows the right memory word as a square tile, the picture is centred, all 5,120 words appear, the 1-clock RAM delay, and the border and blanking are black |
| `tb_vga.v`       | The whole design over 9 frames: PLL settings, hsync and vsync timing and polarity, the picture sitting exactly in the active area (colour-bar and image frames are checked against the testbench's own models), the 2-pixel output delay, the pattern cycle (shortened to 2 frames per pattern), switching only at frame boundaries, and the LEDs |

`tb_vga.v` writes out each mode's timing from the VESA numbers itself,
rather than reading `vga_timing.vh`, so a mistake in that file can't hide
itself. It replaces the iCE40 PLL with `sim/sb_pll40_core_stub.v`, which
passes the clock straight through. It checks the PLL settings by working out
the frequency they produce, but doesn't simulate the PLL itself.

Compiled tests go in `sim/build/verilator/` or `sim/build/icarus/`, which
git ignores.

### USB permissions (Linux)

If `iceprog` reports `Can't find iCE FTDI USB device` while `lsusb` shows
`0403:6010`, your user can't write to the USB device. Add a udev rule:

    echo 'ATTRS{idVendor}=="0403", ATTRS{idProduct}=="6010", MODE="0660", GROUP="plugdev", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/53-lattice-ftdi.rules
    sudo udevadm control --reload-rules && sudo udevadm trigger

Then unplug and replug the iCEstick.

On macOS you may need to unload any loaded FTDI driver kexts.

## Credits

The sync generator is adapted from the NERP demo `vga640x480.v`.
