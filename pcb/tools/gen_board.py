#!/usr/bin/env python3
"""Lay out and route the adaptor board, icestick-pmodvga.kicad_pcb.

Usage (from pcb/, with KiCad's own Python, which has the pcbnew module):

    flatpak run --command=python3 org.kicad.KiCad tools/gen_board.py [--router builtin]

Reads the netlist from the schematic, places the five connectors at the
positions measured from the iCEstick and PmodVGA (the constants below),
routes the board, fills both sides with GND, adds GND stitching vias and
saves the board. Run DRC afterwards:

    kicad-cli pcb drc --schematic-parity icestick-pmodvga.kicad_pcb

Two routers:
  freerouting  (default) Freerouting's command-line build
               (https://freerouting.app), downloaded into build/ on first
               use and checked against its published SHA-256. The board goes
               out as a Specctra DSN file and the routes come back as a
               session (SES) file.
  builtin      a small two-layer maze router, below; needs nothing outside
               this repository

It also writes the routing rules into the project file as net classes, so
KiCad and Freerouting use the same widths as the built-in router.

Coordinates are in mm, KiCad style (y increases downwards), seen from the top
of the adaptor, with the iCEstick's USB end to the left.
"""
import argparse
import hashlib
import heapq
import json
import math
import os
import random
import re
import subprocess
import tarfile
import urllib.request

import pcbnew

PROJECT = "icestick-pmodvga"
PCB = f"{PROJECT}.kicad_pcb"
LIBDIR = f"{PROJECT}.pretty"

# ---- Measured geometry --------------------------------------------------
# iCEstick, top view, USB end to the left. J1 runs along the top edge, J3
# along the bottom, both with pin 1 at the right (IrDA) end and pins 2-10
# running left. J2 (Pmod) sits between them: pins 1-6 in the column nearer
# the IrDA end, pin 1 nearest J3; pins 7-12 in the next column, 7 beside 1.
X0, Y0 = 150.0, 100.0       # iCEstick J1 pin 1
ROW_SPACING = 21.8          # J1 to J3, centre to centre
J2_INSET = 5.8              # J2's pin 1-6 column, left of the J1/J3 pin 1 column
YC = Y0 + ROW_SPACING / 2   # J2 is centred between J1 and J3
STICK_END = X0 + 1.7        # the iCEstick's IrDA end (for the silkscreen outline)
STICK_WIDTH = 25.4

# PmodVGA, plugged in edge-on from the right: J1 above J2, pin 1 of each at
# the top of its upper row (pins 1-6), pins 7-12 in the lower row.
PMOD_SPACING = 22.0         # PmodVGA J1 pin 1 to J2 pin 1
XS = X0 + 2.54              # sockets' upper-row (pins 1-6) column
YP = YC - (PMOD_SPACING + 12.7) / 2     # PmodVGA J1 pin 1; the pair is centred on the stick

P = 2.54


def targets():
    t = {"J1": {}, "J3": {}, "J2": {}, "J4": {}, "J5": {}}
    for k in range(1, 11):
        t["J1"][k] = (X0 - (k - 1) * P, Y0)
        t["J3"][k] = (X0 - (k - 1) * P, Y0 + ROW_SPACING)
    for k in range(1, 7):
        y = YC + 2.5 * P - (k - 1) * P
        t["J2"][k] = (X0 - J2_INSET, y)
        t["J2"][k + 6] = (X0 - J2_INSET - P, y)
        for ref, y1 in (("J4", YP), ("J5", YP + PMOD_SPACING)):
            t[ref][k] = (XS, y1 + (k - 1) * P)
            t[ref][k + 6] = (XS + P, y1 + (k - 1) * P)
    return t


# Board outline: from just left of J1/J3 pin 10 to the sockets' fronts, so
# nothing sticks out to meet the PmodVGA's board edge.
XMIN = X0 - 9 * P - 2.5
XMAX = XS + 12.57
YMIN = YP - P / 2 - 2.2
YMAX = YP + PMOD_SPACING + 5 * P + P / 2 + 2.2
CORNER = 2.0

# ---- Routing rules ------------------------------------------------------
GRID = 0.127
CLEARANCE = 0.2
SIGNAL_WIDTH = 0.25
POWER_WIDTH = 0.4
VIA_SIZE, VIA_DRILL = 0.6, 0.3
EDGE_CLEARANCE = 0.5
VIA_COST = 60               # in grid steps (about 7.6 mm of track)
TURN_COST = 8

# Freerouting's native command-line build: needs no Java, so it runs inside
# KiCad's Flatpak too
FREEROUTING_VERSION = "2.6.0"
FREEROUTING_URL = ("https://github.com/freerouting/freerouting/releases/download/"
                   f"v{FREEROUTING_VERSION}/freerouting-cli-{FREEROUTING_VERSION}-linux-x64.tar.gz")
FREEROUTING_SHA256 = "dafccebde17577c6752e755eaba40504a6b37df03842b57be8b1bc9d17132445"
FREEROUTING_DIR = f"build/freerouting-cli-{FREEROUTING_VERSION}"

mm = pcbnew.FromMM
keep = []                   # stop Python freeing items KiCad now owns


def V(x, y):
    return pcbnew.VECTOR2I(mm(x), mm(y))


def sexpr(text):
    """Parse an s-expression into nested lists of strings."""
    tokens = re.findall(r'\(|\)|"(?:[^"\\]|\\.)*"|[^\s()]+', text)
    stack = [[]]
    for t in tokens:
        if t == "(":
            stack.append([])
        elif t == ")":
            done = stack.pop()
            stack[-1].append(done)
        else:
            stack[-1].append(t[1:-1] if t.startswith('"') else t)
    return stack[0][0]


def find(node, key):
    return [c for c in node if isinstance(c, list) and c and c[0] == key]


def first(node, key):
    return find(node, key)[0]


def parse_netlist():
    subprocess.run(["kicad-cli", "sch", "export", "netlist", "--format", "kicadsexpr",
                    "-o", "build/net.net", f"{PROJECT}.kicad_sch"], check=True,
                   stdout=subprocess.DEVNULL)
    root = sexpr(open("build/net.net").read())
    comps = {}
    for c in find(first(root, "components"), "comp"):
        fields = {}
        for fl in find(c, "fields"):
            for f in find(fl, "field"):
                fields[first(f, "name")[1]] = f[2] if len(f) > 2 else ""
        comps[first(c, "ref")[1]] = {
            "value": first(c, "value")[1],
            "footprint": first(c, "footprint")[1],
            "uuid": first(c, "tstamps")[1],
            "fields": fields,
        }
    nets = {}
    for n in find(first(root, "nets"), "net"):
        nets[first(n, "name")[1]] = [(first(d, "ref")[1], int(first(d, "pin")[1]))
                                    for d in find(n, "node")]
    return comps, nets


def place(fp, want, back):
    """Turn (and for the bottom side, flip) fp so its pads land on want."""
    if back:
        fp.Flip(fp.GetPosition(), pcbnew.FLIP_DIRECTION_LEFT_RIGHT)
    for rot in (0, 90, 180, 270):
        fp.SetOrientationDegrees(rot)
        pad1 = fp.FindPadByNumber("1")
        off = pad1.GetPosition() - fp.GetPosition()
        fp.SetPosition(V(*want[1]) - off)
        if all(abs(pcbnew.ToMM(p.GetPosition().x) - want[int(p.GetNumber())][0]) < 1e-3 and
               abs(pcbnew.ToMM(p.GetPosition().y) - want[int(p.GetNumber())][1]) < 1e-3
               for p in fp.Pads()):
            return rot
    raise SystemExit(f"{fp.GetReference()}: no orientation puts the pads where they belong")


def write_net_classes():
    """Put the routing rules in the project file as net classes.

    Default (signals) and Power (+3V3, GND), from the constants above, so
    KiCad's DRC and interactive router, and Freerouting, use the same widths
    as this script.
    """
    path = f"{PROJECT}.kicad_pro"
    with open(path) as f:
        pro = json.load(f)
    ns = pro.setdefault("net_settings", {})
    classes = ns.get("classes") or [{"name": "Default"}]
    default = next(c for c in classes if c["name"] == "Default")
    default.update(track_width=SIGNAL_WIDTH, clearance=CLEARANCE,
                   via_diameter=VIA_SIZE, via_drill=VIA_DRILL)
    power = dict(default, name="Power", track_width=POWER_WIDTH, priority=0)
    ns["classes"] = [default, power]
    ns["netclass_patterns"] = [{"netclass": "Power", "pattern": n} for n in ("+3V3", "GND")]
    ns["netclass_assignments"] = {}
    with open(path, "w") as f:
        json.dump(pro, f, indent=2)
        f.write("\n")


def outline(board):
    r = CORNER
    pts = [((XMIN + r, YMIN), (XMAX - r, YMIN)), ((XMAX, YMIN + r), (XMAX, YMAX - r)),
           ((XMAX - r, YMAX), (XMIN + r, YMAX)), ((XMIN, YMAX - r), (XMIN, YMIN + r))]
    for a, b in pts:
        s = pcbnew.PCB_SHAPE(board)
        s.SetShape(pcbnew.SHAPE_T_SEGMENT)
        s.SetStart(V(*a))
        s.SetEnd(V(*b))
        s.SetLayer(pcbnew.Edge_Cuts)
        s.SetWidth(mm(0.05))
        board.Add(s)
        keep.append(s)
    k = r * (1 - 1 / math.sqrt(2))
    for (sx, sy), (mx, my), (ex, ey) in [
            ((XMIN, YMIN + r), (XMIN + k, YMIN + k), (XMIN + r, YMIN)),
            ((XMAX - r, YMIN), (XMAX - k, YMIN + k), (XMAX, YMIN + r)),
            ((XMAX, YMAX - r), (XMAX - k, YMAX - k), (XMAX - r, YMAX)),
            ((XMIN + r, YMAX), (XMIN + k, YMAX - k), (XMIN, YMAX - r))]:
        s = pcbnew.PCB_SHAPE(board)
        s.SetShape(pcbnew.SHAPE_T_ARC)
        s.SetArcGeometry(V(sx, sy), V(mx, my), V(ex, ey))
        s.SetLayer(pcbnew.Edge_Cuts)
        s.SetWidth(mm(0.05))
        board.Add(s)
        keep.append(s)


# ---- Maze router --------------------------------------------------------
NX = int(round((XMAX - XMIN) / GRID)) + 1
NY = int(round((YMAX - YMIN) / GRID)) + 1
FREE, BLOCKED = 0, -1


def cell_xy(i, j):
    return XMIN + i * GRID, YMIN + j * GRID


class Grid:
    """Per layer and per track width: which net (if any) a track centre may not enter."""

    def __init__(self):
        # owner[width][layer] = list of net codes; 0 free, -1 blocked for all
        self.owner = {w: [[FREE] * (NX * NY) for _ in range(2)]
                      for w in (SIGNAL_WIDTH, POWER_WIDTH)}
        # no_via[cell]: too close to a pad's hole for a via
        self.no_via = bytearray(NX * NY)
        # copper[layer][cell] = net code whose tracks or vias cover the cell centre
        self.copper = [[FREE] * (NX * NY) for _ in range(2)]
        for w in self.owner:
            m = EDGE_CLEARANCE + w / 2
            for j in range(NY):
                for i in range(NX):
                    x, y = cell_xy(i, j)
                    if self._outside(x, y, m):
                        for layer in range(2):
                            self.owner[w][layer][j * NX + i] = BLOCKED

    @staticmethod
    def _outside(x, y, m):
        """True if (x, y) is within m of the board edge (or outside it)."""
        r = CORNER
        cx = min(max(x, XMIN + r), XMAX - r)
        cy = min(max(y, YMIN + r), YMAX - r)
        return math.hypot(x - cx, y - cy) > r - m

    def mark(self, layer, dist, net, extent, routed=False):
        """Record copper of net whose distance function is dist(x, y) (<= 0 inside)."""
        x0, y0, x1, y1 = extent
        for w, owner in self.owner.items():
            keepout = CLEARANCE + w / 2
            i0 = max(0, int((x0 - keepout - XMIN) / GRID))
            i1 = min(NX - 1, int((x1 + keepout - XMIN) / GRID) + 1)
            j0 = max(0, int((y0 - keepout - YMIN) / GRID))
            j1 = min(NY - 1, int((y1 + keepout - YMIN) / GRID) + 1)
            for j in range(j0, j1 + 1):
                for i in range(i0, i1 + 1):
                    x, y = cell_xy(i, j)
                    d = dist(x, y)
                    k = j * NX + i
                    if d < keepout - 1e-6:
                        cur = owner[layer][k]
                        if cur == FREE:
                            owner[layer][k] = net
                        elif cur != net:
                            owner[layer][k] = BLOCKED
                    if routed and w == SIGNAL_WIDTH and d <= 0:
                        if self.copper[layer][k] == FREE:
                            self.copper[layer][k] = net

    def mark_circle(self, layers, cx, cy, r, net, routed=False):
        for layer in layers:
            self.mark(layer, lambda x, y: math.hypot(x - cx, y - cy) - r, net,
                      (cx - r, cy - r, cx + r, cy + r), routed)

    def mark_rect(self, layers, cx, cy, hw, hh, net):
        def dist(x, y):
            dx, dy = abs(x - cx) - hw, abs(y - cy) - hh
            return math.hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0)
        for layer in layers:
            self.mark(layer, dist, net, (cx - hw, cy - hh, cx + hw, cy + hh))

    def mark_segment(self, layer, a, b, width, net, routed=True):
        (ax, ay), (bx, by) = a, b
        L2 = (bx - ax) ** 2 + (by - ay) ** 2

        def dist(x, y):
            t = 0 if L2 == 0 else max(0, min(1, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / L2))
            return math.hypot(x - (ax + t * (bx - ax)), y - (ay + t * (by - ay))) - width / 2
        self.mark(layer, dist, net, (min(ax, bx) - width / 2, min(ay, by) - width / 2,
                                     max(ax, bx) + width / 2, max(ay, by) + width / 2), routed)


DIRS = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]


def route(grid, net, width, sources, goal_cells):
    """A* from source cells to any goal cell over two layers. Returns [(layer, i, j)]."""
    owner = grid.owner[width]

    def ok(layer, i, j):
        if not (0 <= i < NX and 0 <= j < NY):
            return False
        o = owner[layer][j * NX + i]
        return o == FREE or o == net

    def via_ok(i, j):
        if grid.no_via[j * NX + i]:
            return False
        r = int(math.ceil((VIA_SIZE / 2 - width / 2) / GRID))
        return all(ok(layer, i + di, j + dj) for layer in (0, 1)
                   for di in range(-r, r + 1) for dj in range(-r, r + 1))

    gi = [g[1] for g in goal_cells]
    gj = [g[2] for g in goal_cells]
    gx0, gx1, gy0, gy1 = min(gi), max(gi), min(gj), max(gj)

    def h(i, j):
        dx = max(gx0 - i, 0, i - gx1)
        dy = max(gy0 - j, 0, j - gy1)
        return max(dx, dy) + (math.sqrt(2) - 1) * min(dx, dy)

    goals = set(goal_cells)
    best = {}
    heap = []
    for s in sources:
        state = (s[0], s[1], s[2], -1)
        best[state] = 0
        heapq.heappush(heap, (h(s[1], s[2]), 0, state, None))
    parent = {}
    while heap:
        f, g, state, prev = heapq.heappop(heap)
        if best.get(state, 1e18) < g:
            continue
        parent[state] = prev
        layer, i, j, d = state
        if (layer, i, j) in goals:
            path = []
            while state is not None:
                path.append(state[:3])
                state = parent[state]
            return path[::-1]
        for nd, (di, dj) in enumerate(DIRS):
            ni, nj = i + di, j + dj
            if not ok(layer, ni, nj):
                continue
            if di and dj and not (ok(layer, i + di, j) and ok(layer, i, j + dj)):
                continue        # don't cut a corner past an obstacle
            ng = g + (math.sqrt(2) if di and dj else 1) + (TURN_COST if d not in (-1, nd) else 0)
            ns = (layer, ni, nj, nd)
            if ng < best.get(ns, 1e18):
                best[ns] = ng
                heapq.heappush(heap, (ng + h(ni, nj), ng, ns, state))
        if via_ok(i, j):
            ns = (1 - layer, i, j, -1)
            ng = g + VIA_COST
            if ng < best.get(ns, 1e18):
                best[ns] = ng
                heapq.heappush(heap, (ng + h(i, j), ng, ns, state))
    return None


def pad_cells(grid, pad_xy, r, layers):
    x, y = pad_xy
    out = []
    rc = int(r / GRID) + 1
    ci, cj = int(round((x - XMIN) / GRID)), int(round((y - YMIN) / GRID))
    for di in range(-rc, rc + 1):
        for dj in range(-rc, rc + 1):
            i, j = ci + di, cj + dj
            cx, cy = cell_xy(i, j)
            if math.hypot(cx - x, cy - y) <= r and 0 <= i < NX and 0 <= j < NY:
                out += [(layer, i, j) for layer in layers]
    return out


def simplify(path):
    """Cell path -> list of (layer, [points]) runs, keeping only corners."""
    runs = []
    cur_layer, pts = path[0][0], [path[0][1:]]
    for (layer, i, j) in path[1:]:
        if layer != cur_layer:
            runs.append((cur_layer, pts))
            cur_layer, pts = layer, [(i, j)]
            continue
        if len(pts) >= 2:
            (ai, aj), (bi, bj) = pts[-2], pts[-1]
            sign = lambda v: (v > 0) - (v < 0)
            if (sign(bi - ai), sign(bj - aj)) == (sign(i - bi), sign(j - bj)):
                pts[-1] = (i, j)
                continue
        pts.append((i, j))
    runs.append((cur_layer, pts))
    return runs


def anchor(end, layer, done, tracks, vias, net):
    """Where a route that stopped at end should join existing copper.

    KiCad only counts a track as connected if its end lies on a pad, a via
    or another track's centre line, so finish at the pad or via centre, or at
    the nearest point on the track.
    """
    for d in done:
        if math.dist(end, d[3]) <= d[4]:
            return d[3]
    for x, y, n in vias:
        if n == net and math.dist(end, (x, y)) <= VIA_SIZE / 2:
            return (x, y)
    best, best_d = None, 1e9
    for t_layer, (ax, ay), (bx, by), width, n in tracks:
        if n != net or t_layer != layer:
            continue
        L2 = (bx - ax) ** 2 + (by - ay) ** 2
        t = 0 if L2 == 0 else max(0, min(1, ((end[0] - ax) * (bx - ax) + (end[1] - ay) * (by - ay)) / L2))
        q = (ax + t * (bx - ax), ay + t * (by - ay))
        if math.dist(end, q) < best_d:
            best, best_d = q, math.dist(end, q)
    if best is None or best_d > POWER_WIDTH:
        raise RuntimeError(f"route for {net} ends at {end}, away from its copper")
    return best


def pad_grid(code, pads):
    """A fresh grid with every pad marked, and vias kept off them."""
    grid = Grid()
    for _, _, net, (x, y), r, square in pads:
        # keep vias off pads: pad, via and a hole-to-hole gap
        reach = r + VIA_SIZE / 2 + 0.25
        rc = int(reach / GRID) + 1
        ci, cj = int(round((x - XMIN) / GRID)), int(round((y - YMIN) / GRID))
        for di in range(-rc, rc + 1):
            for dj in range(-rc, rc + 1):
                if 0 <= ci + di < NX and 0 <= cj + dj < NY and math.hypot(di, dj) * GRID <= reach:
                    grid.no_via[(cj + dj) * NX + ci + di] = 1
        if square:
            grid.mark_rect((0, 1), x, y, r, r, code[net])
        else:
            grid.mark_circle((0, 1), x, y, r, code[net])
    return grid


def freerouting_cli():
    """Path to Freerouting's command-line program, downloading it if needed."""
    exe = os.path.join(FREEROUTING_DIR, "freerouting-cli")
    if os.path.exists(exe):
        return exe
    os.makedirs(FREEROUTING_DIR, exist_ok=True)
    archive = os.path.join(FREEROUTING_DIR, os.path.basename(FREEROUTING_URL))
    print(f"downloading {FREEROUTING_URL}")
    urllib.request.urlretrieve(FREEROUTING_URL, archive)
    with open(archive, "rb") as f:
        digest = hashlib.sha256(f.read()).hexdigest()
    if digest != FREEROUTING_SHA256:
        os.remove(archive)
        raise SystemExit(f"{archive}: SHA-256 {digest}, expected {FREEROUTING_SHA256}")
    with tarfile.open(archive) as t:
        t.extract("freerouting-cli", FREEROUTING_DIR, filter="data")
    os.chmod(exe, 0o755)
    os.remove(archive)
    return exe


def freeroute(board):
    """Route board with Freerouting. Returns (tracks, vias) as route_all does.

    The board goes out before the GND fills are added, so Freerouting routes
    GND with tracks like any other net. (Given a plane it leaves the GND pins
    to the fill, and here the signals wall J2's GND pins off from it.)
    """
    exe = freerouting_cli()
    dsn, ses = f"build/{PROJECT}.dsn", f"build/{PROJECT}.ses"
    if os.path.exists(ses):
        os.remove(ses)
    if not pcbnew.ExportSpecctraDSN(board, dsn):
        raise SystemExit(f"could not write {dsn}")
    subprocess.run([exe, "--gui.enabled=false",
                    "--usage_and_diagnostic_data.disable_analytics=true",
                    "--user_data_path=" + os.path.abspath("build/freerouting-data"),
                    "--logging.console.level=WARN",
                    "-de", dsn, "-do", ses], check=True)
    if not os.path.exists(ses) or not pcbnew.ImportSpecctraSES(board, ses):
        raise SystemExit(f"Freerouting gave no usable {ses}")
    tracks, vias = [], []
    for t in board.GetTracks():
        if t.GetClass() == "PCB_VIA":
            p = t.GetPosition()
            vias.append((pcbnew.ToMM(p.x), pcbnew.ToMM(p.y), t.GetNetname()))
        else:
            a, b = t.GetStart(), t.GetEnd()
            tracks.append((0 if t.GetLayer() == pcbnew.F_Cu else 1,
                           (pcbnew.ToMM(a.x), pcbnew.ToMM(a.y)), (pcbnew.ToMM(b.x), pcbnew.ToMM(b.y)),
                           pcbnew.ToMM(t.GetWidth()), t.GetNetname()))
    return tracks, vias


def route_all(code, pads, order):
    """Route nets in order on a fresh grid; GND last, best effort.

    Returns (grid, tracks, vias, GND pads not reached), or None if a net in
    order can't be routed.
    """
    grid = pad_grid(code, pads)
    tracks, vias, failed_gnd = [], [], []

    # Each 2x6 connector has GND on pins 5 and 11 and 3.3 V on 6 and 12, side
    # by side: join each pair first, before signals can pass between them.
    # Each pair then counts as one pad: connecting either connects both.
    at = {(ref, num): (xy, net) for ref, num, net, xy, _, _ in pads}
    partner = {}
    for ref in ("J2", "J4", "J5"):
        for a_pin, b_pin in ((5, 11), (6, 12)):
            (a, net), (b, _) = at[(ref, a_pin)], at[(ref, b_pin)]
            tracks.append((0, a, b, POWER_WIDTH, net))
            grid.mark_segment(0, a, b, POWER_WIDTH, code[net], routed=False)
            partner[(ref, a_pin)] = (ref, b_pin)
            partner[(ref, b_pin)] = (ref, a_pin)
    by_pin = {(pp[0], pp[1]): pp for pp in pads}

    for name in order + ["GND"]:
        width = POWER_WIDTH if name in ("+3V3", "GND") else SIGNAL_WIDTH
        k = code[name]
        net_pads = sorted((pp for pp in pads if pp[2] == name), key=lambda pp: pp[3])
        # connect the pads one at a time, each to everything already connected
        done = [net_pads[0]]
        if (net_pads[0][0], net_pads[0][1]) in partner:
            done.append(by_pin[partner[(net_pads[0][0], net_pads[0][1])]])
        for target in net_pads[1:]:
            if target in done:
                continue
            src = pad_cells(grid, target[3], target[4] - 0.1, (0, 1))
            goal = set()
            for d in done:
                goal.update(pad_cells(grid, d[3], d[4] - 0.1, (0, 1)))
            for layer in (0, 1):
                for idx, owner in enumerate(grid.copper[layer]):
                    if owner == k:
                        goal.add((layer, idx % NX, idx // NX))
            path = route(grid, k, width, src, list(goal))
            if path is None:
                if name == "GND":
                    failed_gnd.append(f"{target[0]}-{target[1]}")
                    continue
                return None
            runs = simplify(path)
            for n, (layer, pts) in enumerate(runs):
                xy = [cell_xy(i, j) for i, j in pts]
                if n == 0:
                    xy = [target[3]] + xy       # from the pad centre
                if n == len(runs) - 1:
                    xy = xy + [anchor(xy[-1], layer, done, tracks, vias, name)]
                for a, b in zip(xy, xy[1:]):
                    if math.dist(a, b) > 1e-6:
                        tracks.append((layer, a, b, width, name))
                        grid.mark_segment(layer, a, b, width, k)
                if n < len(runs) - 1:
                    vias.append((xy[-1][0], xy[-1][1], name))
                    grid.mark_circle((0, 1), xy[-1][0], xy[-1][1], VIA_SIZE / 2, k, routed=True)
            done.append(target)
            if (target[0], target[1]) in partner:
                done.append(by_pin[partner[(target[0], target[1])]])
    return grid, tracks, vias, failed_gnd


def main():
    ap = argparse.ArgumentParser(description="Lay out and route the adaptor board.")
    ap.add_argument("--router", choices=("freerouting", "builtin"), default="freerouting",
                    help="which router to use (default: freerouting)")
    args = ap.parse_args()

    comps, nets = parse_netlist()
    write_net_classes()             # before NewBoard, which reads the project file
    board = pcbnew.NewBoard(PCB)
    ds = board.GetDesignSettings()

    netinfo = {}
    for name in nets:
        n = pcbnew.NETINFO_ITEM(board, name)
        board.Add(n)
        keep.append(n)
        netinfo[name] = n
    pin_net = {(r, p): name for name, nodes in nets.items() for r, p in nodes}

    want = targets()
    for ref, c in comps.items():
        lib, name = c["footprint"].split(":")
        fp = pcbnew.FootprintLoad(LIBDIR, name)
        keep.append(fp)
        fp.SetFPID(pcbnew.LIB_ID(lib, name))
        fp.SetReference(ref)
        fp.SetValue(c["value"])
        fp.SetPath(pcbnew.KIID_PATH(f"/{c['uuid']}"))
        for k in ("Manufacturer", "MPN", "DigiKey", "Mouser", "Datasheet", "Description"):
            if k in c["fields"]:
                fp.SetField(k, c["fields"][k])
        for f in fp.GetFields():
            if f.GetName() not in ("Reference", "Value"):
                f.SetVisible(False)
        board.Add(fp)
        rot = place(fp, want[ref], back=name.startswith("iCEstick"))
        for p in fp.Pads():
            p.SetNet(netinfo[pin_net[(ref, int(p.GetNumber()))]])
        print(f"{ref} {name}: {'bottom' if name.startswith('iCEstick') else 'top'}, {rot} degrees")

    outline(board)

    # ---- routing ----
    board.SynchronizeNetsAndNetClasses(True)    # apply the net classes' patterns
    code = {name: i + 1 for i, name in enumerate(nets)}
    pads = []
    for fp in board.GetFootprints():
        for p in fp.Pads():
            x, y = pcbnew.ToMM(p.GetPosition().x), pcbnew.ToMM(p.GetPosition().y)
            pads.append((fp.GetReference(), int(p.GetNumber()), p.GetNetname(), (x, y),
                         pcbnew.ToMM(p.GetSize(pcbnew.F_Cu).x) / 2,
                         p.GetShape(pcbnew.F_Cu) == pcbnew.PAD_SHAPE_RECT))

    if args.router == "freerouting":
        tracks, vias = freeroute(board)
        print(f"Freerouting routed the board: {len(tracks)} track segments, {len(vias)} vias")
        # the stitching vias below need a grid of what's on the board
        grid = pad_grid(code, pads)
        for layer, a, b, width, net in tracks:
            grid.mark_segment(layer, a, b, width, code[net])
        for x, y, net in vias:
            grid.mark_circle((0, 1), x, y, VIA_SIZE / 2, code[net], routed=True)
    else:
        signal_nets = sorted((n for n in nets if n.startswith("/")),
                             key=lambda n: -math.dist(*[pp[3] for pp in pads if pp[2] == n]))
        rng = random.Random(1)
        for attempt in range(200):
            order = ["+3V3"] + signal_nets
            result = route_all(code, pads, order)
            if result:
                break
            rng.shuffle(signal_nets)
        else:
            raise SystemExit("could not route the board")
        grid, tracks, vias, failed_gnd = result
        print(f"routed every net (attempt {attempt + 1})")
        if failed_gnd:
            print("GND pads left to the fill:", ", ".join(failed_gnd))

    def add_track(layer, a, b, width, net):
        t = pcbnew.PCB_TRACK(board)
        t.SetStart(V(*a))
        t.SetEnd(V(*b))
        t.SetWidth(mm(width))
        t.SetLayer(pcbnew.F_Cu if layer == 0 else pcbnew.B_Cu)
        t.SetNet(netinfo[net])
        board.Add(t)
        keep.append(t)

    def add_via(x, y, net):
        v = pcbnew.PCB_VIA(board)
        v.SetPosition(V(x, y))
        v.SetLayerPair(pcbnew.F_Cu, pcbnew.B_Cu)
        v.SetWidth(mm(VIA_SIZE))
        v.SetDrill(mm(VIA_DRILL))
        v.SetNet(netinfo[net])
        board.Add(v)
        keep.append(v)

    if args.router == "builtin":    # Freerouting's routes are on the board already
        for t in tracks:
            add_track(*t)
        for v in vias:
            add_via(*v)
    signal_vias = len(vias)

    # ---- silkscreen ----
    text_boxes = []

    def silk(txt, x, y, size=1.0, layer=pcbnew.F_SilkS, bold=False, vertical=False):
        t = pcbnew.PCB_TEXT(board)
        t.SetText(txt)
        t.SetPosition(V(x, y))
        if vertical:
            t.SetTextAngleDegrees(90)
        t.SetLayer(layer)
        t.SetTextSize(V(size, size))
        t.SetTextThickness(mm(size * (0.2 if bold else 0.15)))
        if layer == pcbnew.B_SilkS:
            t.SetMirrored(True)
        board.Add(t)
        keep.append(t)
        w, h = 0.6 * size * len(txt), size
        if vertical:
            w, h = h, w
        text_boxes.append((x - w / 2, y - h / 2, x + w / 2, y + h / 2))

    lx = (XMIN + X0 - J2_INSET - P) / 2 - 0.5
    silk("iCEstick", lx, YC - 3.2, 1.2, bold=True)
    silk("to PmodVGA", lx, YC - 1.2, 1.2, bold=True)
    silk("Rev A", lx, YC + 1.2, 0.9)
    silk("<- USB end", lx, YC + 3.4, 0.9)
    # PmodVGA labels in the gap between the two sockets
    gap = (YP + 5 * P + YP + PMOD_SPACING) / 2
    silk("PmodVGA J1 ^", XS + 6.5, gap - 1.0, 0.9)
    silk("PmodVGA J2 v", XS + 6.5, gap + 1.0, 0.9)
    # underside: which iCEstick socket each header goes into
    silk("J1: iCEstick J1", X0 - 4.5 * P, Y0 - 2.4, 0.9, layer=pcbnew.B_SilkS)
    silk("J3: iCEstick J3", X0 - 4.5 * P, Y0 + ROW_SPACING + 2.4, 0.9, layer=pcbnew.B_SilkS)
    silk("J2: iCEstick J2", X0 - J2_INSET - P - 2.4, YC, 0.9, layer=pcbnew.B_SilkS, vertical=True)
    for fp in board.GetFootprints():
        fp.Reference().SetVisible(False)    # the labels above say more

    # ---- fit-check drawing (Dwgs.User, not manufactured) ----
    def line(a, b, layer=pcbnew.Dwgs_User, width=0.1):
        sh = pcbnew.PCB_SHAPE(board)
        sh.SetShape(pcbnew.SHAPE_T_SEGMENT)
        sh.SetStart(V(*a))
        sh.SetEnd(V(*b))
        sh.SetLayer(layer)
        sh.SetWidth(mm(width))
        board.Add(sh)
        keep.append(sh)

    def note(txt, x, y, size=1.2):
        t = pcbnew.PCB_TEXT(board)
        t.SetText(txt)
        t.SetPosition(V(x, y))
        t.SetLayer(pcbnew.Dwgs_User)
        t.SetTextSize(V(size, size))
        t.SetTextThickness(mm(size * 0.12))
        t.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_LEFT)
        board.Add(t)
        keep.append(t)

    # a crosshair on every pin that goes into the iCEstick
    for ref in ("J1", "J2", "J3"):
        for x, y in want[ref].values():
            line((x - 0.9, y), (x + 0.9, y))
            line((x, y - 0.9), (x, y + 0.9))
    # ticks beyond the edge where the PmodVGA's pins go into the sockets
    for ref in ("J4", "J5"):
        for k in range(1, 7):
            y = want[ref][k][1]
            line((XMAX + 0.5, y), (XMAX + 4.0, y))
    # scale bar
    sy = YMAX + 8
    line((XMIN, sy), (XMIN + 30, sy), width=0.2)
    for x in (XMIN, XMIN + 30):
        line((x, sy - 1.5), (x, sy + 1.5), width=0.2)
    note("30 mm: measure this to check the print is full size", XMIN, sy + 3)
    note("Crosshairs: iCEstick J1, J2, J3 pin centres (top view, USB end to the left)", XMIN, sy + 6)
    note("Ticks right of the edge: PmodVGA J1 (upper) and J2 (lower) pins", XMIN, sy + 9)

    # ---- ground fill on both sides ----
    inset = 0.0
    for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
        z = pcbnew.ZONE(board)
        z.SetLayer(layer)
        z.SetNet(netinfo["GND"])
        z.SetPadConnection(pcbnew.ZONE_CONNECTION_FULL)
        z.SetLocalClearance(mm(0.3))
        z.SetMinThickness(mm(0.25))
        z.SetThermalReliefGap(mm(0.4))
        z.SetThermalReliefSpokeWidth(mm(0.4))
        o = z.Outline()
        o.NewOutline()
        for x, y in ((XMIN + inset, YMIN + inset), (XMAX - inset, YMIN + inset),
                     (XMAX - inset, YMAX - inset), (XMIN + inset, YMAX - inset)):
            o.Append(mm(x), mm(y))
        board.Add(z)
        keep.append(z)

    # GND stitching vias wherever both layers are clear, on a coarse grid
    stitch = []
    gcode = code["GND"]
    r = int(math.ceil((VIA_SIZE / 2 + 0.6) / GRID))
    step = int(6.0 / GRID)
    for j in range(r, NY - r, step):
        for i in range(r, NX - r, step):
            x, y = cell_xy(i, j)
            if any(x0 - 1 <= x <= x1 + 1 and y0 - 1 <= y <= y1 + 1 for x0, y0, x1, y1 in text_boxes):
                continue
            if all(grid.owner[POWER_WIDTH][layer][(j + dj) * NX + i + di] in (FREE, gcode)
                   for layer in (0, 1) for di in range(-r, r + 1) for dj in range(-r, r + 1)):
                stitch.append(cell_xy(i, j))
    for x, y in stitch:
        add_via(x, y, "GND")


    board.Save(PCB)
    # Page size and title block: not reachable from KiCad 10's Python API,
    # so set them in the saved file
    text = open(PCB).read()
    text = re.sub(r'\(paper "[^"]*"\)', '(paper "USLetter")\n\t(title_block\n'
                  '\t\t(title "iCEstick to PmodVGA Adaptor")\n\t\t(date "2026-11-28")\n'
                  '\t\t(rev "Rev A")\n\t)', text, count=1)
    with open(PCB, "w") as f:
        f.write(text)
    # Fill the GND zones with kicad-cli, as KiCad itself does. Filled from
    # this script, the fill ignores the copper-to-edge clearance and runs
    # right up to the board edge, and board houses use the saved fill as it is.
    subprocess.run(["kicad-cli", "pcb", "drc", "--refill-zones", "--save-board",
                    "-o", "build/fill-drc.rpt", PCB], check=True, stdout=subprocess.DEVNULL)
    print(f"saved {PCB}: {signal_vias} vias on tracks, {len(stitch)} GND stitching vias")


if __name__ == "__main__":
    main()
