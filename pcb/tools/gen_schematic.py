#!/usr/bin/env python3
"""Write the adaptor schematic, icestick-pmodvga.kicad_sch.

Usage (from pcb/): python3 tools/gen_schematic.py

Five connectors joined by net labels: J1-J3 plug into the iCEstick's J1-J3,
J4 and J5 take the PmodVGA's J1 and J2. The pin assignments match the
hand-wired connections in the top-level README, so the FPGA design needs no
changes. Symbols are copied from KiCad's library; footprints are in
icestick-pmodvga.pretty (see gen_footprints.py).
"""
import re
import subprocess
import uuid

PROJECT = "icestick-pmodvga"
SYMLIB = "/app/extensions/Library/symbols"
NS = uuid.UUID("6f1d2c3e-6a59-4c55-9d1e-3b7f0e1a2c44")
ROOT = uuid.uuid5(NS, "root")

DIGIKEY_SSW = ("https://mm.digikey.com/Volume0/opasdata/d220001/medias/docus/6129/"
               "ssw-1xx-xx-xxx-x-xx-xxx-xx-mkt.pdf")
TSW_DATASHEET = "https://suddendocs.samtec.com/catalog_english/tsw_th.pdf"

PARTS = {
    "1x10": dict(lib="Connector_Generic:Conn_01x10", fp=f"{PROJECT}:iCEstick_1x10_Mate",
                 mpn="TSW-110-07-G-S", digikey="612-TSW-110-07-G-S-ND", mouser="200-TSW11007GS",
                 datasheet=TSW_DATASHEET,
                 descr="1x10 2.54 mm male header, gold, through hole"),
    "2x6": dict(lib="Connector_Generic:Conn_02x06_Top_Bottom", fp=f"{PROJECT}:iCEstick_Pmod_Mate",
                mpn="TSW-106-07-G-D", digikey="612-TSW-106-07-G-D-ND", mouser="200-TSW10607GD",
                datasheet=TSW_DATASHEET,
                descr="2x6 2.54 mm male header, gold, through hole"),
    "socket": dict(lib="Connector_Generic:Conn_02x06_Top_Bottom", fp=f"{PROJECT}:PmodVGA_Socket_RA",
                   mpn="SSW-106-02-G-D-RA", digikey="612-SSW-106-02-G-D-RA-ND",
                   mouser="200-SSW10602GDRA", datasheet=DIGIKEY_SSW,
                   descr="2x6 2.54 mm right-angle socket, gold, through hole"),
}

# (reference, part, value, position, {pin: net}); "" = no connection
CONNECTORS = [
    ("J1", "1x10", "iCEstick J1", (50.8, 55.88),
     {1: "+3V3", 2: "GND"}),
    ("J3", "1x10", "iCEstick J3", (50.8, 101.6),
     {1: "+3V3", 2: "GND", 3: "R1", 4: "R0", 5: "G1", 6: "G0", 7: "B1", 8: "B0"}),
    ("J2", "2x6", "iCEstick J2 (Pmod)", (63.5, 139.7),
     {1: "B2", 2: "B3", 3: "G2", 4: "G3", 5: "GND", 6: "+3V3",
      7: "R2", 8: "R3", 9: "HSYNC", 10: "VSYNC", 11: "GND", 12: "+3V3"}),
    ("J4", "socket", "PmodVGA J1", (180.34, 63.5),
     {1: "R0", 2: "R1", 3: "R2", 4: "R3", 5: "GND", 6: "+3V3",
      7: "B0", 8: "B1", 9: "B2", 10: "B3", 11: "GND", 12: "+3V3"}),
    ("J5", "socket", "PmodVGA J2", (180.34, 111.76),
     {1: "G0", 2: "G1", 3: "G2", 4: "G3", 5: "GND", 6: "+3V3",
      7: "HSYNC", 8: "VSYNC", 11: "GND", 12: "+3V3"}),
]

NOTES = [
    ((30.48, 30.48), "J1-J3: male headers on the underside, plugging into the iCEstick's\n"
                     "J1-J3 sockets. J1 carries only power and ground; it holds the\n"
                     "adaptor level."),
    ((152.4, 30.48), "J4, J5: right-angle sockets for the PmodVGA's J1 and J2,\n"
                     "so the PmodVGA lies flat beside the adaptor."),
    ((152.4, 137.16), "Same connections as the hand-wired adaptor in the\n"
                      "top-level README: no FPGA changes needed."),
]

STUB = 5.08     # wire length from a pin to its label
POWER_STUB = 7.62   # longer for power symbols, to clear the labels next to them


def uid(*names):
    return str(uuid.uuid5(NS, "/".join(names)))


def read_lib(name):
    return subprocess.run(["flatpak", "run", "--command=cat", "org.kicad.KiCad",
                           f"{SYMLIB}/{name}.kicad_sym"],
                          check=True, capture_output=True, text=True).stdout


def block(text, start):
    depth = 0
    for i in range(start, len(text)):
        if text[i] == "(":
            depth += 1
        elif text[i] == ")":
            depth -= 1
            if depth == 0:
                return text[start:i + 1]
    raise ValueError("unbalanced")


def lib_symbol(libs, lib_id):
    lib, name = lib_id.split(":")
    if lib not in libs:
        libs[lib] = read_lib(lib)
    text = block(libs[lib], libs[lib].index(f'(symbol "{name}"'))
    assert "(extends" not in text, lib_id
    return text.replace(f'(symbol "{name}"', f'(symbol "{lib_id}"', 1)


def pins_of(symbol_text):
    """{pin number: (x, y, angle)} in symbol coordinates (y up)."""
    return {int(m.group(4)): (float(m.group(1)), float(m.group(2)), int(m.group(3)))
            for m in re.finditer(r'\(pin \w+ \w+\s+\(at ([-\d.]+) ([-\d.]+) (\d+)\)'
                                 r'[\s\S]*?\(number "(\d+)"', symbol_text)}


def prop(name, value, at, hide=False, angle=0, justify=None):
    j = f"\n\t\t\t\t(justify {justify})" if justify else ""
    h = "\n\t\t\t(hide yes)" if hide else ""
    return (f'\t\t(property "{name}" "{value}"\n\t\t\t(at {at[0]:g} {at[1]:g} {angle}){h}\n'
            f'\t\t\t(show_name no)\n\t\t\t(do_not_autoplace no)\n'
            f'\t\t\t(effects\n\t\t\t\t(font\n\t\t\t\t\t(size 1.27 1.27)\n\t\t\t\t){j}\n\t\t\t)\n\t\t)\n')


def symbol(lib_id, ref, value, at, pins, angle=0, extra=None, power=False,
           ref_at=None, value_at=None, value_justify=None):
    x, y = at
    props = [prop("Reference", ref, ref_at or (x, y - 2.54), hide=power),
             # KiCad turns field text with the symbol; counter a quarter turn
             # so the text stays level
             prop("Value", value, value_at or (x, y + 3.81), justify=value_justify,
                  angle=90 if angle in (90, 270) else 0)]
    for k, v in (extra or {}).items():
        props.append(prop(k, v, at, hide=True))
    pin_text = "".join(f'\t\t(pin "{n}"\n\t\t\t(uuid "{uid(ref, "pin", str(n))}")\n\t\t)\n'
                       for n in pins)
    return (f'\t(symbol\n\t\t(lib_id "{lib_id}")\n\t\t(at {x:g} {y:g} {angle})\n\t\t(unit 1)\n'
            f'\t\t(body_style 1)\n\t\t(exclude_from_sim no)\n\t\t(in_bom {"no" if power else "yes"})\n'
            f'\t\t(on_board {"no" if power else "yes"})\n\t\t(in_pos_files {"no" if power else "yes"})\n'
            f'\t\t(dnp no)\n\t\t(uuid "{uid(ref)}")\n' + "".join(props) + pin_text +
            f'\t\t(instances\n\t\t\t(project "{PROJECT}"\n\t\t\t\t(path "/{ROOT}"\n'
            f'\t\t\t\t\t(reference "{ref}")\n\t\t\t\t\t(unit 1)\n\t\t\t\t)\n\t\t\t)\n\t\t)\n\t)\n')


def wire(a, b):
    return (f'\t(wire\n\t\t(pts\n\t\t\t(xy {a[0]:g} {a[1]:g}) (xy {b[0]:g} {b[1]:g})\n\t\t)\n'
            f'\t\t(stroke\n\t\t\t(width 0)\n\t\t\t(type default)\n\t\t)\n'
            f'\t\t(uuid "{uid("wire", str(a), str(b))}")\n\t)\n')


def label(name, at, left):
    angle, just = (180, "right bottom") if left else (0, "left bottom")
    return (f'\t(label "{name}"\n\t\t(at {at[0]:g} {at[1]:g} {angle})\n'
            f'\t\t(effects\n\t\t\t(font\n\t\t\t\t(size 1.27 1.27)\n\t\t\t)\n\t\t\t(justify {just})\n\t\t)\n'
            f'\t\t(uuid "{uid("label", name, str(at))}")\n\t)\n')


def no_connect(at):
    return f'\t(no_connect\n\t\t(at {at[0]:g} {at[1]:g})\n\t\t(uuid "{uid("nc", str(at))}")\n\t)\n'


def text(at, body):
    body = body.replace("\n", "\\n")
    return (f'\t(text "{body}"\n\t\t(exclude_from_sim no)\n\t\t(at {at[0]:g} {at[1]:g} 0)\n'
            f'\t\t(effects\n\t\t\t(font\n\t\t\t\t(size 1.27 1.27)\n\t\t\t)\n'
            f'\t\t\t(justify left bottom)\n\t\t)\n\t\t(uuid "{uid("text", body)}")\n\t)\n')


def main():
    libs = {}
    lib_ids = sorted({p["lib"] for p in PARTS.values()} |
                     {"power:+3V3", "power:GND", "power:PWR_FLAG"})
    lib_text = {i: lib_symbol(libs, i) for i in lib_ids}
    items = []
    pwr = 0

    def power_symbol(net, at, pointing_left):
        nonlocal pwr
        pwr += 1
        # +3V3 points up and GND down by default; turn them to face away
        # from the pin, with the name level beside them like a net label
        if net == "GND":
            angle = 270 if pointing_left else 90
        else:
            angle = 90 if pointing_left else 270
        dx = -3.3 if pointing_left else 3.3
        items.append(symbol(f"power:{net}", f"#PWR{pwr:02d}", net, at, [1], angle, power=True,
                            value_at=(round(at[0] + dx, 2), at[1]),
                            # the turned text's justification flips at 90 degrees
                            value_justify="right" if pointing_left == (angle == 270) else "left"))

    for ref, part, value, (x, y), nets in CONNECTORS:
        p = PARTS[part]
        pins = pins_of(lib_text[p["lib"]])
        # reference above the body and value below it, centred on the body
        xs = sorted({px for px, _, _ in pins.values()})
        cx = round(x + (xs[0] + xs[-1]) / 2, 2) if len(xs) > 1 else round(x, 2)
        top = y - max(py for _, py, _ in pins.values())
        bottom = y - min(py for _, py, _ in pins.values())
        items.append(symbol(p["lib"], ref, value, (x, y), sorted(pins),
                            ref_at=(cx, round(top - 3.81, 2)), value_at=(cx, round(bottom + 3.81, 2)),
                            extra={
            "Footprint": p["fp"], "Datasheet": p["datasheet"], "Description": p["descr"],
            "Manufacturer": "Samtec", "MPN": p["mpn"], "DigiKey": p["digikey"], "Mouser": p["mouser"]}))
        for n, (px, py, ang) in pins.items():
            at = (round(x + px, 2), round(y - py, 2))
            net = nets.get(n, "")
            if not net:
                items.append(no_connect(at))
                continue
            left = ang == 0         # pin on the symbol's left, pointing right
            stub = POWER_STUB if net in ("+3V3", "GND") else STUB
            end = (round(at[0] - stub, 2) if left else round(at[0] + stub, 2), at[1])
            items.append(wire(at, end))
            if net in ("+3V3", "GND"):
                power_symbol(net, end, left)
            else:
                items.append(label(net, end, left))

    # power flags: the supply comes in through connector pins, which ERC
    # treats as passive
    for i, (net, at) in enumerate([("+3V3", (25.4, 175.26)), ("GND", (40.64, 175.26))]):
        items.append(symbol("power:PWR_FLAG", f"#FLG{i + 1:02d}", "PWR_FLAG", at, [1], power=True))
        items.append(wire(at, (at[0], at[1] + 2.54)))
        pwr += 1
        items.append(symbol(f"power:{net}", f"#PWR{pwr:02d}", net, (at[0], at[1] + 2.54),
                            [1], 180 if net == "+3V3" else 0, power=True))

    for at, body in NOTES:
        items.append(text(at, body))

    out = (f'(kicad_sch\n\t(version 20260306)\n\t(generator "eeschema")\n\t(generator_version "10.0")\n'
           f'\t(uuid "{ROOT}")\n\t(paper "USLetter")\n'
           f'\t(title_block\n\t\t(title "iCEstick to PmodVGA Adaptor")\n\t\t(date "2026-11-28")\n'
           f'\t\t(rev "Rev A")\n\t)\n\t(lib_symbols\n' +
           "".join("\t\t" + lib_text[i].replace("\n", "\n\t\t") + "\n" for i in lib_ids) +
           "\t)\n" + "".join(items) +
           '\t(sheet_instances\n\t\t(path "/"\n\t\t\t(page "1")\n\t\t)\n\t)\n'
           '\t(embedded_fonts no)\n)\n')
    with open(f"{PROJECT}.kicad_sch", "w") as f:
        f.write(out)
    print(f"wrote {PROJECT}.kicad_sch")


if __name__ == "__main__":
    main()
