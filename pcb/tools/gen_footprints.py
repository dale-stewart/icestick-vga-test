#!/usr/bin/env python3
"""Make the adaptor's footprints from KiCad's standard 2.54 mm headers.

Usage (from pcb/): python3 tools/gen_footprints.py

Copies three footprints from KiCad's library into icestick-pmodvga.pretty/:

  iCEstick_1x10_Mate     1x10 header for iCEstick J1 and J3
  iCEstick_Pmod_Mate     2x6 header for iCEstick J2
  PmodVGA_Socket_RA      2x6 right-angle socket for the PmodVGA

The iCEstick headers get 1.2 mm holes (KiCad's are 1.0 mm), so the pins can
float slightly and line up with the iCEstick's sockets while being soldered.
The 2x6 footprints are renumbered from KiCad's odd/even numbering to Pmod
numbering (pins 1-6 in one row, 7-12 in the other), for the way the board
places them: the header on the bottom side, the socket on top turned 180
degrees (see gen_board.py). Pmod pin 1 gets the square pad.
"""
import re
import subprocess

LIB = "/app/extensions/Library/footprints"
OUT = "icestick-pmodvga.pretty"


def lib_footprint(lib, name):
    # KiCad is a Flatpak here; read the library file from inside it
    return subprocess.run(["flatpak", "run", "--command=cat", "org.kicad.KiCad",
                           f"{LIB}/{lib}.pretty/{name}.kicad_mod"],
                          check=True, capture_output=True, text=True).stdout


def pmod_number(n):
    """KiCad odd/even pad number -> Pmod pin number, for the placed orientation.

    Pad 2r+1 (odd column, row r) -> pin 6-r; pad 2r+2 (even column) -> pin 12-r.
    """
    r = (n - 1) // 2
    return 6 - r if n % 2 else 12 - r


def convert(text, name, descr, renumber=None, drill=None, size=None):
    text = re.sub(r'^\(footprint "[^"]+"', f'(footprint "{name}"', text)
    text = re.sub(r'\(descr "[^"]*"\)', f'(descr "{descr}")', text, count=1)
    text = re.sub(r'(\(property "Value" )"[^"]+"', rf'\1"{name}"', text, count=1)

    def pad(m):
        num, shape, body = m.group(1), m.group(2), m.group(3)
        new = renumber(int(num)) if renumber else int(num)
        shape = "rect" if new == 1 else "circle"
        if drill:
            body = re.sub(r'\(drill [\d.]+\)', f'(drill {drill})', body)
        if size:
            body = re.sub(r'\(size [\d.]+ [\d.]+\)', f'(size {size} {size})', body)
        return f'(pad "{new}" thru_hole {shape}{body}'

    text = re.sub(r'\(pad "(\d+)" thru_hole (\w+)(\s+\(at[\s\S]*?\n\t\))', pad, text)
    if renumber:
        text = move_pin1_marker(text)
    if name == "PmodVGA_Socket_RA":
        # the board edge is flush with the socket's front (x = -12.57): keep
        # the silkscreen just inside it
        text = re.sub(r'\((start|end) -12\.63 ', r'(\1 -12.2 ', text)
    return text


def silk_line_ys(block):
    return [float(y) for y in re.findall(r'\((?:start|end) [-\d.]+ ([-\d.]+)\)', block)]


def move_pin1_marker(text):
    """Swap KiCad's pin-1 silk marks (at pad 1's old place) for a "1" at the new pin 1."""
    def keep(m):
        block = m.group(0)
        if '"F.SilkS"' not in block:
            return block
        xs = [float(x) for x in re.findall(r'\((?:start|end) ([-\d.]+) [-\d.]+\)', block)]
        ys = silk_line_ys(block)
        # the corner mark beside the old pad 1, or the hatching on the
        # socket body's first row
        corner = all(y <= 0 for y in ys) and all(-1.5 <= x <= 1.2 for x in xs)
        hatch = max(ys) < 1.2 and min(ys) > -1.3 and min(xs) < -12
        if corner or hatch:
            return ""
        return block
    text = re.sub(r'\t\(fp_line\n[\s\S]*?\n\t\)\n', keep, text)
    # pin 1 is at local (0, 12.7) in both 2x6 footprints; put the "1" just
    # past it along its row, clear of the other pads
    marker = """\t(fp_text user "1"
\t\t(at 0 14.85 0)
\t\t(layer "F.SilkS")
\t\t(effects
\t\t\t(font
\t\t\t\t(size 0.8 0.8)
\t\t\t\t(thickness 0.12)
\t\t\t)
\t\t)
\t)
"""
    i = text.index("\t(pad ")
    return text[:i] + marker + text[i:]


def main():
    jobs = [
        ("Connector_PinHeader_2.54mm", "PinHeader_1x10_P2.54mm_Vertical", "iCEstick_1x10_Mate",
         "1x10 2.54 mm male header for iCEstick J1/J3, 1.2 mm holes", None),
        ("Connector_PinHeader_2.54mm", "PinHeader_2x06_P2.54mm_Vertical", "iCEstick_Pmod_Mate",
         "2x6 2.54 mm male header for iCEstick J2, bottom side, Pmod numbering, 1.2 mm holes", pmod_number),
        ("Connector_PinSocket_2.54mm", "PinSocket_2x06_P2.54mm_Horizontal", "PmodVGA_Socket_RA",
         "2x6 2.54 mm right-angle socket for a Pmod, turned 180 degrees, Pmod numbering", pmod_number),
    ]
    import os
    os.makedirs(OUT, exist_ok=True)
    for lib, src, name, descr, renum in jobs:
        header = name.startswith("iCEstick")
        text = convert(lib_footprint(lib, src), name, descr, renum,
                       drill="1.2" if header else None, size="1.8" if header else None)
        with open(f"{OUT}/{name}.kicad_mod", "w") as f:
            f.write(text)
        print("wrote", f"{OUT}/{name}.kicad_mod")


if __name__ == "__main__":
    main()
