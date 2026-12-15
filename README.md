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
| `sim/`        | Self-checking simulation testbenches and the video harness (see Simulation tests) |
| `pcb/`        | KiCad design for an adaptor board (see Adaptor PCB) |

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

- The design has no reset. The iCE40's registers start at their initial
  values when the FPGA is configured, so the counters begin at the top-left
  of the frame.
- LEDs D1–D4 show the pattern on screen: D1 = `colors`, D2 = `colorbars`,
  D3 = `gradients`, D4 = `image`. D5 lights when the PLL has locked.

## Connections: iCEstick → PmodVGA

The PmodVGA has two 12-pin connectors (J1 and J2) and 4 bits per channel. The
iCEstick's single Pmod header (J2) carries the upper two bits of each channel
and the syncs. Its 10-pin side header J3 carries the lower two bits.

These tables are for wiring by hand. The [adaptor PCB](#adaptor-pcb) makes
the same connections on a board.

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

## Adaptor PCB

`pcb/` holds a small two-layer board, designed in KiCad 10, that replaces the
hand wiring. It plugs onto the iCEstick's J1, J2 and J3 sockets and takes the
PmodVGA in two right-angle sockets, so the PmodVGA lies flat beside the
stick in the same plane as the adaptor. It makes the same connections as the
tables above, so the FPGA design doesn't change.

![3D render of the adaptor board](pcb/docs/board-3d.png)

### Circuit

<img src="pcb/docs/schematic.png" alt="Schematic: iCEstick J1, J2 and J3 headers joined by net labels to the PmodVGA J1 and J2 sockets" width="720">

- **J1, J2 and J3** are male headers on the underside. They plug into the
  iCEstick's sockets of the same names. J1 carries only 3.3 V and ground;
  it is there to hold the adaptor level.
- **J4 and J5** are right-angle sockets for the PmodVGA's J1 and J2.
- The 3.3 V and ground pins of all five connectors are joined, as they are
  when wired by hand.

### Board

<img src="pcb/docs/board-top.png" alt="Top view of the adaptor board" width="400"> <img src="pcb/docs/board-bottom.png" alt="Underside of the adaptor board, showing the J1, J2 and J3 headers" width="400">

Top (left) and underside (right). The underside view is mirrored, as if the
board were flipped over.

| | |
|---|---|
| Size | 40.5 × 41.6 mm, 2 mm corner radius |
| Layers | 2, with GND fill on both sides joined by stitching vias |
| Tracks | 0.25 mm signals, 0.4 mm 3.3 V and ground, 0.2 mm clearance |
| iCEstick headers | 1.2 mm holes (KiCad's standard is 1.0 mm), so the pins can line up with the sockets while they're soldered |
| Orientation | Seen from the top: USB end of the iCEstick to the left, PmodVGA to the right, PmodVGA J1 above J2 |

### Fit

The connector positions come from measurements of one iCEstick and one
PmodVGA, not from published drawings:

| Dimension | Value used |
|---|---|
| iCEstick J1 to J3, pin centre to pin centre | 21.8 mm |
| iCEstick J2 pins 1–6, in from the J1/J3 pin 1 column | 5.8 mm, centred between J1 and J3 |
| PmodVGA J1 pin 1 to J2 pin 1 | 22.0 mm |

The first measurements disagreed by up to about 0.5 mm, more than the pins
can take up, so these were checked with a 1:1 print of
`pcb/docs/fit-check.pdf`. It matched the iCEstick and the PmodVGA in
November 2026, before any boards were made.

To repeat the check, for example with another iCEstick or after changing
the design, print the PDF at 100% (actual size) and check:

1. The 30 mm scale bar measures 30 mm. If it doesn't, the printer scaled the
   page.
2. With the drawing laid over the iCEstick, USB end to the left, each
   crosshair sits over a socket hole of J1, J2 and J3.
3. Held against the drawing's right edge, the PmodVGA's pins line up with
   the ticks, J1's upper row with the upper six ticks and J2's with the lower
   six.

If anything is off, change the measurements at the top of
`pcb/tools/gen_board.py` and regenerate the board (see Regenerating the
design below).

### Parts

| Ref | Part | Manufacturer | MPN | DigiKey | Mouser |
|---|---|---|---|---|---|
| J1, J3 | 1×10 male header, 2.54 mm | Samtec | TSW-110-07-G-S | 612-TSW-110-07-G-S-ND | 200-TSW11007GS |
| J2 | 2×6 male header, 2.54 mm | Samtec | TSW-106-07-G-D | 612-TSW-106-07-G-D-ND | 200-TSW10607GD |
| J4, J5 | 2×6 right-angle socket, 2.54 mm | Samtec | SSW-106-02-G-D-RA | 612-SSW-106-02-G-D-RA-ND | 200-SSW10602GDRA |

#### Cost

What three adaptors actually cost, ordered on 2026-11-28 (shipped to the
US):

| Item | Cost |
|---|---|
| 3 PCBs, OSH Park 2-layer, free shipping | $13.05 |
| Connectors for 3 boards, Mouser: 6 × TSW-110-07-G-S, 3 × TSW-106-07-G-D, 6 × SSW-106-02-G-D-RA | $22.71 |
| Mouser economy shipping | $5.99 |
| Mouser tariff | $2.50 |
| Mouser estimated sales tax | $2.44 |
| **Total** | **$46.69** |
| **Per board** | **$15.56** |

DigiKey would have charged $26.76 for the same connectors, and had only 21
of the right-angle sockets in stock. Neither distributor has a price break
below 10 pieces.

The estimates below are for other quantities.

Prices from the DigiKey and Mouser APIs on 2026-11-28, excluding shipping,
tax and the PCB:

| Ref | Qty | DigiKey each (1 / 10 boards) | Mouser each (1 / 10 boards) |
|---|---|---|---|
| J1, J3 | 2 | $0.99 / $0.84 | $0.84 / $0.84 |
| J2 | 1 | $1.16 / $0.99 | $0.99 / $0.99 |
| J4, J5 | 2 | $2.89 / $2.46 | $2.45 / $2.45 |
| **Total, 1 board** | | **$8.92** | **$7.57** |
| **Total, 10 boards** | | **$75.84** | **$75.70** |

- The two right-angle sockets are about two thirds of the cost.
- Mouser is cheaper for a single board; for ten, the two are within a few
  cents.
- DigiKey had only 21 right-angle sockets in stock, enough for ten boards;
  Mouser had 3,175.
- The ten-board totals price J4 and J5 as separate lines of 10, so buying
  all 20 sockets together may reach a cheaper price break.

OSH Park's 2-layer service charges $5 per square inch for a set of three
boards, with free shipping (prices from docs.oshpark.com, 2026-11-28). The
board is 40.5 × 41.6 mm, 2.61 sq in. OSH Park's quote for the uploaded
board, 1.59 × 1.64 in, was $13.05 for three:

| Order | PCBs | Connectors (Mouser) | Total | Per board |
|---|---|---|---|---|
| 1 board (3 PCBs, one set) | $13.05 | $7.57 | $20.62 | $20.62 |
| 10 boards (12 PCBs, four sets) | $52.20 | $75.70 | $127.90 | $12.79 |

- Super Swift (ships in 5 business days) costs twice as much: $26.12 a set.
- After Dark (black board, clear mask) and 2 oz / 0.8 mm cost the same as
  the standard service but take 12–21 days.
- Medium Run ($1 per sq in) needs at least 100 sq in in multiples of 10 boards, so 40 boards
  ($104.48, $2.61 each).

`pcb/tools/costed_bom.py` exports the BOM from the schematic and prices it
with live DigiKey and Mouser data, as in the hello-pcb project:

    cd pcb && python3 tools/costed_bom.py --boards 1,10

It writes `pcb/build/icestick-pmodvga-bom.csv` and
`pcb/build/icestick-pmodvga-bom-costed.csv`, and needs API credentials in
`~/.config/distributor-api.env` (`MOUSER_API_KEY`, `DIGIKEY_CLIENT_ID`,
`DIGIKEY_CLIENT_SECRET`).

### Assembly

1. Solder the right-angle sockets J4 and J5 on the top, at the board's edge.
2. Plug the long ends of the three male headers into the iCEstick's J1, J2
   and J3. Set the adaptor on the short ends, top side up, with the headers'
   plastic against its underside. Then solder the pins from the top.
   Soldering them while they're plugged in lines them up with the sockets.
3. Plug the PmodVGA into J4 and J5, components up, with its J1 in the upper
   socket.

### Ordering boards

Upload `pcb/icestick-pmodvga.kicad_pcb` to [OSH Park](https://oshpark.com/).
OSH Park makes the board from the file as saved and doesn't refill the copper
zones, so the GND fills in the file must be up to date. `gen_board.py`
refills them with `kicad-cli` before it finishes. After editing the board in
KiCad, press **B** to refill them before saving. The DRC command below
checks the fills as saved, so run it without `--refill-zones`, which would
check fresh fills instead.

OSH Park lists the blank paste layers and non-plated drill file as notes.
That's expected: every part is through-hole and every hole is plated.

### Regenerating the design

The footprints, schematic and board are made by scripts in `pcb/tools/`, so
new measurements are a quick change. Regenerating overwrites the KiCad
files, including any edits made in KiCad.

    cd pcb
    python3 tools/gen_footprints.py      # icestick-pmodvga.pretty/, from KiCad's library
    python3 tools/gen_schematic.py       # icestick-pmodvga.kicad_sch
    flatpak run --command=python3 org.kicad.KiCad tools/gen_board.py    # icestick-pmodvga.kicad_pcb
    kicad-cli sch erc icestick-pmodvga.kicad_sch
    kicad-cli pcb drc --schematic-parity icestick-pmodvga.kicad_pcb

`gen_board.py` needs KiCad's own Python (here the Flatpak's), which has the
`pcbnew` module. It places each connector so every pad lands on its measured
position, then routes the board with
[Freerouting](https://freerouting.app/). It also writes the routing rules into the project file as two net classes:
Default for the signals (0.25 mm tracks) and Power for +3V3 and GND
(0.4 mm), both with 0.2 mm clearance and 0.6/0.3 mm vias.

The first run downloads Freerouting's command-line build, which needs no
Java, into `pcb/build/` and checks it against its published SHA-256. The
script sends the board to Freerouting as a Specctra DSN file, with analytics
turned off, and reads the routes back from the session (SES) file. GND goes
out as an ordinary net rather than a plane, so Freerouting routes it with
tracks. Given a plane, it leaves the GND pins to the copper fill, and the
signals wall J2's GND pins off from it. Freerouting can't add stitching
vias, so `gen_board.py` adds them after routing.

`gen_board.py` also has a small built-in two-layer maze router, which needs
nothing outside this repository:

    flatpak run --command=python3 org.kicad.KiCad tools/gen_board.py --router builtin

Both routers pass DRC. Freerouting's board was the better of the two, with
2 vias on its tracks against 9, 471 mm of track against 570, and the
bottom GND fill in 2 pieces against 5.

| File | Contents |
|---|---|
| `pcb/icestick-pmodvga.kicad_pro` | KiCad project |
| `pcb/icestick-pmodvga.kicad_sch` | Schematic, with distributor part numbers on each symbol |
| `pcb/icestick-pmodvga.kicad_pcb` | Board layout |
| `pcb/icestick-pmodvga.pretty/` | The adaptor's footprints |
| `pcb/tools/` | Generator scripts and the BOM pricing script |
| `pcb/docs/` | Schematic image, board renders and the fit-check drawing |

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

### Video

`make video` simulates the whole design and records what a monitor would
show as `vga-sxga.mp4`: three trips round the four patterns, 3,600 frames
(60 seconds at 60 fps) at 1280×1024. It needs Verilator and ffmpeg, and
takes about 4 minutes.

    make video                     # vga-sxga.mp4, 1280x1024
    make video-xga                 # vga-xga.mp4; also video-vga and video-svga
    make video VIDEO_CYCLES=1      # one trip round the patterns (1,200 frames)
    make video VIDEO_FRAMES=301    # an exact number of frames

`sim/video_monitor.cpp` drives the design built by Verilator, with the
pass-through PLL stub, and acts as the monitor. It uses only the output pins:
it finds each line and frame from the hsync and vsync pulses, using the VESA
timing written out in the file (as in `tb_vga.v`), and keeps the active area
of every frame. So the video includes the 2-pixel output delay and the
pattern changes at frame boundaries. Each 4-bit colour level becomes 8 bits
(× 17), and ffmpeg encodes the frames as H.264 (CRF 16, 4:2:0 colour, which
slightly softens colour at sharp edges such as between the bars).

The design runs as it is in `vga.v`, apart from `RESOLUTION`, so the video
follows `PATTERN` and `SECONDS_PER_PATTERN`. The frame count assumes the
default 300 frames per pattern; set `VIDEO_FRAMES` if you change that. Git
ignores the videos, and `make clean` deletes them.

### USB permissions (Linux)

If `iceprog` reports `Can't find iCE FTDI USB device` while `lsusb` shows
`0403:6010`, your user can't write to the USB device. Add a udev rule:

    echo 'ATTRS{idVendor}=="0403", ATTRS{idProduct}=="6010", MODE="0660", GROUP="plugdev", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/53-lattice-ftdi.rules
    sudo udevadm control --reload-rules && sudo udevadm trigger

Then unplug and replug the iCEstick.

On macOS you may need to unload any loaded FTDI driver kexts.

## Credits

This repository began as a fork of
[SubProto/icestick-vga-test](https://github.com/SubProto/icestick-vga-test),
a 640×480 colour-bar demo for the iCEstick, which was itself adapted from
Ste Kulov's VGA controller for the NERP FPGA workshop at
[Pumping Station: One](https://pumpingstationone.org/) in 2013. Thanks to
both for the starting point. All of that code has since been rewritten.

## License

This project, both the Verilog design and the adaptor PCB with their
scripts, is licensed under the
[CERN Open Hardware Licence Version 2 – Permissive](https://ohwr.org/cern_ohl_p_v2.txt)
(SPDX: `CERN-OHL-P-2.0`). You may use, modify, share and make hardware from
it, including commercially. The full text is in [LICENSE](LICENSE).
