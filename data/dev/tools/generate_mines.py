#!/usr/bin/env python3
"""
Tremor RPG - Elderfen Mines rework generator (v3).

Emits a Valve 220 .map: starter-dungeon loop, geometry only.
Compile: qbsp -leaktest -wrbrushes -noallowupgrade -wadpath <repo>/data/dev/bsps
         vis, light -extra -soft   (ericw-tools)

Contract preserved exactly:
  info_player_start origin 208 3680 -24, angle 0, no spawnloc
  trigger_changelevel map world.hmp spawnloc 1, brush 64..128/3520..3776/-48..116
  trigger_zone Elderfen Mines / music 4 / pvp 2 (brush enlarged to dungeon)

V3 audits (fail loudly, Jeremy v2 feedback):
  - connectivity: every space reaches entrance via openings; door width/
    headroom/step checks per opening
  - detail exclusion: no two detail groups overlap (rock-in-cart class);
    floor-standing detail never intersects doorway approaches or the
    marked walk routes (cart blocking a doorway class)
  - alignment: structural coords on 16u grid, fixed detail on 8u grid,
    scatter snapped to 8u, texture offsets zero (world-aligned)
"""
import math
import random
import os
import sys

rng = random.Random(20261215)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "mines.map")

# ---------------------------------------------------------------- textures
ROCK = "px_rock05"
ROCK2 = "rock_1b"
MUDS = ["forest-mud0", "forest-mud1", "forest-mud2", "forest-mud3",
        "dlv_ground1a"]
WOOD = "dlv_wood1a"
WOOD2 = "dlv_wood3a"
WOODF = "dlv_wood2a"
METAL = "dlv_metalgen2"
BLACK = "cix000"
WATER = "*water7_3"
TRIG = "trigger"

SCALE = {ROCK: 1/3.0, ROCK2: 0.5, WOOD: 1.0, WOOD2: 1.0, WOODF: 1.0,
         METAL: 1.0, BLACK: 1.0, WATER: 0.5, TRIG: 1.0}
for m in MUDS:
    SCALE[m] = 0.5

# ---------------------------------------------------------------- brush core
def vsub(a, b): return (a[0]-b[0], a[1]-b[1], a[2]-b[2])
def vcross(a, b):
    return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def vdot(a, b): return a[0]*b[0] + a[1]*b[1] + a[2]*b[2]
def vlen(a): return math.sqrt(vdot(a, a))
def vnorm(a):
    l = vlen(a) or 1.0
    return (a[0]/l, a[1]/l, a[2]/l)

def face_normal(loop):
    n = (0.0, 0.0, 0.0)
    for i in range(len(loop)):
        p, q = loop[i], loop[(i+1) % len(loop)]
        n = (n[0] + (p[1]-q[1])*(p[2]+q[2]),
             n[1] + (p[2]-q[2])*(p[0]+q[0]),
             n[2] + (p[0]-q[0])*(p[1]+q[1]))
    return vnorm(n)

class Brush:
    def __init__(self, faces):
        self.faces = faces

def box(x1, y1, z1, x2, y2, z2, tex, tex_top=None, tex_bottom=None):
    tt = tex_top or tex
    tb = tex_bottom or tex
    faces = [
        ([(x1,y1,z1),(x1,y2,z1),(x1,y2,z2),(x1,y1,z2)], tex),
        ([(x2,y2,z1),(x2,y1,z1),(x2,y1,z2),(x2,y2,z2)], tex),
        ([(x2,y1,z1),(x1,y1,z1),(x1,y1,z2),(x2,y1,z2)], tex),
        ([(x1,y2,z1),(x2,y2,z1),(x2,y2,z2),(x1,y2,z2)], tex),
        ([(x1,y2,z1),(x1,y1,z1),(x2,y1,z1),(x2,y2,z1)], tb),
        ([(x1,y1,z2),(x2,y1,z2),(x2,y2,z2),(x1,y2,z2)], tt),
    ]
    return Brush(faces)

def prism_z(poly, z1, z2, tex, tex_top=None, tex_bottom=None):
    n = len(poly)
    zb = z1 if isinstance(z1, list) else [z1]*n
    zt = z2 if isinstance(z2, list) else [z2]*n
    bot = [(poly[i][0], poly[i][1], zb[i]) for i in range(n)]
    top = [(poly[i][0], poly[i][1], zt[i]) for i in range(n)]
    faces = [(list(reversed(bot)), tex_bottom or tex),
             (top, tex_top or tex)]
    for i in range(n):
        j = (i+1) % n
        faces.append(([(poly[i][0],poly[i][1],zb[i]),
                       (poly[j][0],poly[j][1],zb[j]),
                       (poly[j][0],poly[j][1],zt[j]),
                       (poly[i][0],poly[i][1],zt[i])], tex))
    return Brush(faces)

def prism_axis(poly2d, axis, a1, a2, tex):
    def pt(p, a):
        if axis == 'x': return (a, p[0], p[1])
        if axis == 'y': return (p[0], a, p[1])
        raise ValueError(axis)
    n = len(poly2d)
    lo = [pt(p, a1) for p in poly2d]
    hi = [pt(p, a2) for p in poly2d]
    faces = [(list(reversed(lo)), tex), (hi, tex)]
    for i in range(n):
        j = (i+1) % n
        faces.append(([lo[i], lo[j], hi[j], hi[i]], tex))
    cen = tuple(sum(p[k] for p in lo+hi)/len(lo+hi) for k in range(3))
    fixed = []
    for loop, t in faces:
        fc = tuple(sum(p[k] for p in loop)/len(loop) for k in range(3))
        if vdot(face_normal(loop), vsub(fc, cen)) < 0:
            loop = list(reversed(loop))
        fixed.append((loop, t))
    return Brush(fixed)

def frustum(cx, cy, z_base, z_tip, r_base, r_tip, sides, tex, phase=0.0):
    bot, top = [], []
    for i in range(sides):
        a = phase + 2*math.pi*i/sides
        bot.append((cx + r_base*math.cos(a), cy + r_base*math.sin(a), z_base))
        top.append((cx + r_tip*math.cos(a), cy + r_tip*math.sin(a), z_tip))
    if z_tip > z_base:
        faces = [(list(reversed(bot)), tex), (top, tex)]
        for i in range(sides):
            j = (i+1) % sides
            faces.append(([bot[i], bot[j], top[j], top[i]], tex))
    else:
        faces = [(bot, tex), (list(reversed(top)), tex)]
        for i in range(sides):
            j = (i+1) % sides
            faces.append(([top[i], top[j], bot[j], bot[i]], tex))
    cen = (cx, cy, (z_base+z_tip)/2)
    fixed = []
    for loop, t in faces:
        fc = tuple(sum(p[k] for p in loop)/len(loop) for k in range(3))
        if vdot(face_normal(loop), vsub(fc, cen)) < 0:
            loop = list(reversed(loop))
        fixed.append((loop, t))
    return Brush(fixed)

def rotated_box(cx, cy, cz, dx, dy, dz, yaw_deg, tex, pitch_deg=0.0):
    yaw = math.radians(yaw_deg); pitch = math.radians(pitch_deg)
    pts = {}
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                x, y, z = sx*dx/2, sy*dy/2, sz*dz/2
                y, z = y*math.cos(pitch)-z*math.sin(pitch), \
                       y*math.sin(pitch)+z*math.cos(pitch)
                x, y = x*math.cos(yaw)-y*math.sin(yaw), \
                       x*math.sin(yaw)+y*math.cos(yaw)
                pts[(sx, sy, sz)] = (cx+x, cy+y, cz+z)
    def quad(a, b, c, d):
        return ([pts[a], pts[b], pts[c], pts[d]], tex)
    faces = [
        quad((-1,-1,-1), (-1,1,-1), (-1,1,1), (-1,-1,1)),
        quad((1,1,-1), (1,-1,-1), (1,-1,1), (1,1,1)),
        quad((1,-1,-1), (-1,-1,-1), (-1,-1,1), (1,-1,1)),
        quad((-1,1,-1), (1,1,-1), (1,1,1), (-1,1,1)),
        quad((-1,1,-1), (-1,-1,-1), (1,-1,-1), (1,1,-1)),
        quad((-1,-1,1), (1,-1,1), (1,1,1), (-1,1,1)),
    ]
    fixed = []
    for loop, t in faces:
        fc = tuple(sum(p[k] for p in loop)/len(loop) for k in range(3))
        if vdot(face_normal(loop), vsub(fc, (cx, cy, cz))) < 0:
            loop = list(reversed(loop))
        fixed.append((loop, t))
    return Brush(fixed)

# ------------------------------------------------------------ map emission
def tex_axes(normal, tex):
    """Valve 220 axes, zero offsets: world-aligned texture everywhere."""
    s = SCALE.get(tex, 1.0)
    n = normal
    if abs(n[2]) > 0.7:
        u = (1, 0, 0); v = (0, -1, 0) if n[2] > 0 else (0, 1, 0)
    elif abs(n[0]) > abs(n[1]):
        u = (0, 1, 0) if n[0] > 0 else (0, -1, 0); v = (0, 0, -1)
    else:
        u = (-1, 0, 0) if n[1] > 0 else (1, 0, 0); v = (0, 0, -1)
    def proj(a):
        d = vdot(a, n)
        a = (a[0]-d*n[0], a[1]-d*n[1], a[2]-d*n[2])
        return vnorm(a)
    u = proj(u)
    v = vnorm(vcross(n, u))
    if v[2] > 0 and abs(n[2]) <= 0.7:
        v = (-v[0], -v[1], -v[2]); u = (-u[0], -u[1], -u[2])
    return (u[0]*s, u[1]*s, u[2]*s, 0), (v[0]*s, v[1]*s, v[2]*s, 0)

def fmt(x):
    if abs(x - round(x)) < 1e-6:
        return str(int(round(x)))
    return ("%.4f" % x).rstrip('0').rstrip('.')

def brush_text(brush, idx):
    lines = ["// brush %d" % idx, "{"]
    allpts = [p for loop, _ in brush.faces for p in loop]
    cen = tuple(sum(p[k] for p in allpts)/len(allpts) for k in range(3))
    for loop, tex in brush.faces:
        fc = tuple(sum(p[k] for p in loop)/len(loop) for k in range(3))
        n = face_normal(loop)
        if vdot(n, vsub(fc, cen)) < 0:
            n = (-n[0], -n[1], -n[2])
        p0, p1, p2 = loop[0], loop[1], loop[2]
        cr = vcross(vsub(p1, p0), vsub(p2, p0))
        if vdot(cr, vsub(fc, cen)) > 0:
            p1, p2 = p2, p1
        ua, va = tex_axes(n, tex)
        lines.append(
            "( %s %s %s ) ( %s %s %s ) ( %s %s %s ) %s "
            "[ %s %s %s %s ] [ %s %s %s %s ] 0 1 1" % (
                fmt(p0[0]), fmt(p0[1]), fmt(p0[2]),
                fmt(p1[0]), fmt(p1[1]), fmt(p1[2]),
                fmt(p2[0]), fmt(p2[1]), fmt(p2[2]), tex,
                fmt(ua[0]), fmt(ua[1]), fmt(ua[2]), fmt(ua[3]),
                fmt(va[0]), fmt(va[1]), fmt(va[2]), fmt(va[3])))
    lines.append("}")
    return lines

class Entity:
    def __init__(self, keys, brushes=None):
        self.keys = keys
        self.brushes = brushes or []

def emit(entities, path):
    out = ["// Game: Quake", "// Format: Valve"]
    for ei, ent in enumerate(entities):
        out.append("// entity %d" % ei)
        out.append("{")
        for k, v in ent.keys:
            out.append('"%s" "%s"' % (k, v))
        for bi, b in enumerate(ent.brushes):
            out.extend(brush_text(b, bi))
        out.append("}")
    with open(path, "w") as f:
        f.write("\n".join(out) + "\n")

def snap(v, g=8):
    return round(v / g) * g

# ------------------------------------------------------------- space model
class Space:
    def __init__(self, name, x1, x2, y1, y2, floor, ceil, vault_axis='x',
                 floor2=None, ramp_axis=None, label=None):
        self.name = name; self.x1, self.x2 = x1, x2
        self.y1, self.y2 = y1, y2
        self.floor = floor; self.floor2 = floor if floor2 is None else floor2
        self.ceil = ceil
        self.vault_axis = vault_axis
        self.ramp_axis = ramp_axis
        self.openings = []
        self.label = label or name
        self.floor_hole = None
        self.basin = None   # (x1, y1, x2, y2, basin_floor, water_top)
    def floor_at(self, x, y):
        if self.basin:
            bx1, by1, bx2, by2, basin_floor, _ = self.basin
            if bx1 <= x <= bx2 and by1 <= y <= by2:
                return basin_floor
        if self.ramp_axis == 'x':
            t = (x - self.x1) / max(1, self.x2 - self.x1)
        elif self.ramp_axis == 'y':
            t = (y - self.y1) / max(1, self.y2 - self.y1)
        else:
            return self.floor
        t = max(0.0, min(1.0, t))
        return self.floor + t * (self.floor2 - self.floor)
    def ceil_at(self, x, y):
        if self.vault_axis == 'x':
            t = abs((x - (self.x1+self.x2)/2) / max(1, (self.x2-self.x1)/2))
        else:
            t = abs((y - (self.y1+self.y2)/2) / max(1, (self.y2-self.y1)/2))
        return self.ceil - 72 * t * t

WALL_T = 64
world = []
decor = []

# ------------------------------------------- detail registry + path audits
# bbox = (x1,y1,z1,x2,y2,z2). stand=True: occupies floor space, must keep
# clear of doorway approaches and walk routes.
REGISTRY = []   # (bbox, group, kind, stand)
PATHS = []      # (bbox, label)
EXEMPT_PAIRS = {frozenset(("rail", "sleeper")), frozenset(("rail", "cart")),
                frozenset(("sleeper", "cart")), frozenset(("patch", "patch")),
                frozenset(("rail",)), frozenset(("sleeper",))}

def overlaps(a, b, eps=1.0):
    return (a[0] < b[3]-eps and b[0] < a[3]-eps and
            a[1] < b[4]-eps and b[1] < a[4]-eps and
            a[2] < b[5]-eps and b[2] < a[5]-eps)

def register(bbox, group, kind, stand=True):
    REGISTRY.append((bbox, group, kind, stand))

def collides(bbox, group, kind, stand):
    """Return clash description or None (used by scatter rejection)."""
    if kind == "patch":
        return None
    for (bb, g, k, st) in REGISTRY:
        if g == group or k == "patch":
            continue
        if frozenset((kind, k)) in EXEMPT_PAIRS:
            continue
        if overlaps(bbox, bb):
            return "%s/%s overlaps %s/%s" % (group, kind, g, k)
    if stand:
        for (pb, label) in PATHS:
            if overlaps(bbox, pb):
                return "%s/%s blocks path %s" % (group, kind, label)
    return None

def D(brush, bbox, group, kind="decor", stand=True):
    decor.append(brush)
    register(bbox, group, kind, stand)

def Dbox(x1, y1, z1, x2, y2, z2, tex, group, kind="decor", stand=True,
         tex_top=None):
    D(box(x1, y1, z1, x2, y2, z2, tex, tex_top=tex_top),
      (x1, y1, z1, x2, y2, z2), group, kind, stand)

def Dfrustum(cx, cy, z_base, z_tip, r_base, r_tip, sides, tex, group,
             kind="decor", stand=True, phase=0.2):
    r = max(r_base, r_tip)
    D(frustum(cx, cy, z_base, z_tip, r_base, r_tip, sides, tex, phase),
      (cx-r, cy-r, min(z_base, z_tip), cx+r, cy+r, max(z_base, z_tip)),
      group, kind, stand)

def Drot(cx, cy, cz, dx, dy, dz, yaw, tex, group, kind="decor", stand=True,
         pitch=0.0):
    hd = math.hypot(dx, dy) / 2
    D(rotated_box(cx, cy, cz, dx, dy, dz, yaw, tex, pitch_deg=pitch),
      (cx-hd, cy-hd, cz-dz/2-8, cx+hd, cy+hd, cz+dz/2+8), group, kind, stand)

def audit_all():
    problems = []
    for i in range(len(REGISTRY)):
        bb, g, k, st = REGISTRY[i]
        if k == "patch":
            continue
        for j in range(i+1, len(REGISTRY)):
            bb2, g2, k2, st2 = REGISTRY[j]
            if g == g2 or k2 == "patch":
                continue
            if frozenset((k, k2)) in EXEMPT_PAIRS:
                continue
            if overlaps(bb, bb2):
                problems.append("OVERLAP %s/%s %s vs %s/%s %s" %
                                (g, k, bb, g2, k2, bb2))
        if st:
            for (pb, label) in PATHS:
                if overlaps(bb, pb):
                    problems.append("PATH BLOCK %s/%s %s in %s %s" %
                                    (g, k, bb, label, pb))
    return problems

# ------------------------------------------------------------ space builder
def add_wall_run(space, side, a_start, a_end, z_bot, z_top_fn, jitter=True):
    length = a_end - a_start
    if length <= 0:
        return
    nseg = max(1, int(round(length / 192.0)))
    bounds = [a_start + snap(i * length / nseg, 16) for i in range(nseg+1)]
    bounds[0] = a_start; bounds[-1] = a_end
    offs = [0.0]
    for i in range(1, nseg):
        offs.append(rng.choice([0, 8, 16, 24]) if jitter else 0)
    offs.append(0.0)
    for i in range(nseg):
        a0 = bounds[i] - (16 if i > 0 else 0)
        a1 = bounds[i+1] + (16 if i < nseg-1 else 0)
        o0 = offs[i]; o1 = offs[i+1]
        zt = max(z_top_fn(bounds[i]), z_top_fn(bounds[i+1])) + 112
        if side == 'W':
            poly = [(space.x1+o0, a0), (space.x1+o1, a1),
                    (space.x1-WALL_T, a1), (space.x1-WALL_T, a0)]
        elif side == 'E':
            poly = [(space.x2-o1, a1), (space.x2-o0, a0),
                    (space.x2+WALL_T, a0), (space.x2+WALL_T, a1)]
        elif side == 'S':
            poly = [(a1, space.y1+o1), (a0, space.y1+o0),
                    (a0, space.y1-WALL_T), (a1, space.y1-WALL_T)]
        else:
            poly = [(a0, space.y2-o0), (a1, space.y2-o1),
                    (a1, space.y2+WALL_T), (a0, space.y2+WALL_T)]
        area = sum(poly[k][0]*poly[(k+1) % 4][1] - poly[(k+1) % 4][0]*poly[k][1]
                   for k in range(4))
        if area < 0:
            poly = list(reversed(poly))
        world.append(prism_z(poly, z_bot, zt, ROCK))

def build_space(sp):
    if sp.floor_hole:
        hx1, hy1, hx2, hy2 = sp.floor_hole
        aprons = [(sp.x1-WALL_T, sp.y1-WALL_T, hx1, sp.y2+WALL_T),
                  (hx2, sp.y1-WALL_T, sp.x2+WALL_T, sp.y2+WALL_T),
                  (hx1, sp.y1-WALL_T, hx2, hy1),
                  (hx1, hy2, hx2, sp.y2+WALL_T)]
        for (ax1, ay1, ax2, ay2) in aprons:
            world.append(box(ax1, ay1, sp.floor-64, ax2, ay2, sp.floor,
                             ROCK, tex_top="forest-mud0"))
    elif sp.ramp_axis is None:
        world.append(box(sp.x1-WALL_T, sp.y1-WALL_T, sp.floor-64,
                         sp.x2+WALL_T, sp.y2+WALL_T, sp.floor,
                         ROCK, tex_top="forest-mud0"))
    else:
        if sp.ramp_axis == 'x':
            poly = [(sp.x1-WALL_T, sp.floor-64), (sp.x2+WALL_T, sp.floor2-64),
                    (sp.x2+WALL_T, sp.floor2), (sp.x1-WALL_T, sp.floor)]
            world.append(prism_axis(poly, 'y', sp.y1-WALL_T, sp.y2+WALL_T,
                                    "forest-mud0"))
        else:
            poly = [(sp.y1-WALL_T, sp.floor-64), (sp.y2+WALL_T, sp.floor2-64),
                    (sp.y2+WALL_T, sp.floor2), (sp.y1-WALL_T, sp.floor)]
            world.append(prism_axis(poly, 'x', sp.x1-WALL_T, sp.x2+WALL_T,
                                    "forest-mud0"))
    prof = [-72, -40, -12, 0, -12, -40, -72]
    nstrip = len(prof) - 1
    if sp.vault_axis == 'x':
        lo, hi = sp.x1 - WALL_T, sp.x2 + WALL_T
        edges = [lo + snap(i*(hi-lo)/nstrip, 16) for i in range(nstrip+1)]
        edges[0] = lo; edges[-1] = hi
        for i in range(nstrip):
            xa, xb = edges[i], edges[i+1] + 8
            poly = [(xa, sp.ceil+prof[i]), (xb, sp.ceil+prof[i+1]),
                    (xb, sp.ceil+96), (xa, sp.ceil+96)]
            world.append(prism_axis(poly, 'y', sp.y1-WALL_T, sp.y2+WALL_T,
                                    ROCK))
    else:
        lo, hi = sp.y1 - WALL_T, sp.y2 + WALL_T
        edges = [lo + snap(i*(hi-lo)/nstrip, 16) for i in range(nstrip+1)]
        edges[0] = lo; edges[-1] = hi
        for i in range(nstrip):
            ya, yb = edges[i], edges[i+1] + 8
            poly = [(ya, sp.ceil+prof[i]), (yb, sp.ceil+prof[i+1]),
                    (yb, sp.ceil+96), (ya, sp.ceil+96)]
            world.append(prism_axis(poly, 'x', sp.x1-WALL_T, sp.x2+WALL_T,
                                    ROCK))
    sides = {'W': (sp.y1-WALL_T, sp.y2+WALL_T),
             'E': (sp.y1-WALL_T, sp.y2+WALL_T),
             'S': (sp.x1-WALL_T, sp.x2+WALL_T),
             'N': (sp.x1-WALL_T, sp.x2+WALL_T)}
    for side, (lo, hi) in sides.items():
        ops = sorted([o for o in sp.openings if o[0] == side],
                     key=lambda o: o[1])
        cur = lo
        def top_fn(a, side=side):
            if side in 'WE':
                return sp.ceil_at(sp.x1 if side == 'W' else sp.x2, a)
            return sp.ceil_at(a, sp.y1 if side == 'S' else sp.y2)
        for (_, oa1, oa2, lintel) in ops:
            if oa1 > cur:
                add_wall_run(sp, side, cur, oa1, -384, top_fn)
            add_wall_run(sp, side, oa1, oa2, lintel, top_fn, jitter=False)
            cur = max(cur, oa2)
        if cur < hi:
            add_wall_run(sp, side, cur, hi, -384, top_fn)

# ------------------------------------------------------------------- layout
# V3: bigger again (corridors 256), two new spaces (ore cavern, chief's
# antechamber), cart on a siding clear of every path. All rects abut on a
# 32u grid; no overlapping interiors. Entrance NW, loop clockwise,
# shortcut west side. Spawn/exit contract unchanged.
ENT  = Space("entrance", 128, 896, 3456, 3968, -48, 288, vault_axis='y',
             label="Entrance chamber")
COR1 = Space("gallery_corridor", 896, 1728, 3552, 3808, -48, 224,
             vault_axis='y', floor2=-96, ramp_axis='x',
             label="Entry gallery (rails)")
MAIN = Space("main_gallery", 1728, 2560, 3200, 4032, -96, 320,
             vault_axis='x', label="Main gallery + cart siding")
COR2 = Space("south_corridor", 1920, 2176, 2624, 3200, -128, 192,
             vault_axis='x', floor2=-96, ramp_axis='y',
             label="South corridor")
POOL = Space("pool_chamber", 1408, 2560, 1792, 2624, -128, 288,
             vault_axis='y', label="Flooded pool chamber")
STUB = Space("collapsed_stub", 2560, 2880, 2048, 2304, -128, 192,
             vault_axis='y', label="Collapsed tunnel (future expansion)")
COR3 = Space("west_corridor", 896, 1408, 2048, 2304, -128, 192,
             vault_axis='y', label="West corridor")
SIDE = Space("side_gallery", 384, 896, 1536, 2304, -128, 256,
             vault_axis='x', label="Side gallery")
ORE  = Space("ore_cavern", 896, 1408, 1472, 2048, -144, 224,
             vault_axis='x', label="Ore cavern (new)")
NOOK = Space("loot_nook", 640, 896, 1088, 1536, -128, 192,
             vault_axis='x', label="Dead-end nook (future loot)")
COR4 = Space("deep_corridor", 384, 640, 896, 1536, -176, 160,
             vault_axis='x', floor2=-128, ramp_axis='y',
             label="Deep corridor")
ANTE = Space("antechamber", 384, 1152, 512, 896, -176, 256,
             vault_axis='y', label="Chief's antechamber (new)")
PAY  = Space("payoff", 128, 1664, -256, 512, -176, 320,
             vault_axis='y', label="Payoff chamber (future goblins)")
SHORT = Space("shortcut", 128, 384, 512, 3456, -176, 224,
              vault_axis='x', floor2=-48, ramp_axis='y',
              label="Shortcut (rubble choke)")
SPACES = [ENT, COR1, MAIN, COR2, POOL, STUB, COR3, SIDE, ORE, NOOK, COR4,
          ANTE, PAY, SHORT]
POOL.floor_hole = (1536, 1984, 2112, 2432)
# Basin floor is 40 below the banks (-128); water top -140. floor_at()
# returns the basin floor inside the hole so scattered floor detail anchors
# to the basin floor, not the bank (v3 bug: stalagmites floating at -128,
# 12 above the water surface -- Jeremy in game).
POOL.basin = (1536, 1984, 2112, 2432, -168, -140)
# All water bodies, for the anchoring audit: (name, x1, y1, x2, y2,
# floor, water_top). Ore dip is a shallow sheet over the cavern floor.
WATER_BODIES = [
    ("pool basin", 1536, 1984, 2112, 2432, -168, -140),
    ("ore dip", 1024, 1536, 1280, 1664, -144, -138),
]

ENT.openings  = [('E', 3552, 3808, 160), ('S', 128, 384, 160),
                 ('W', 3520, 3776, 160)]          # W = exit portal
COR1.openings = [('W', 3552, 3808, 160), ('E', 3552, 3808, 160)]
MAIN.openings = [('W', 3552, 3808, 160), ('S', 1920, 2176, 96)]
COR2.openings = [('N', 1920, 2176, 96), ('S', 1920, 2176, 96)]
POOL.openings = [('N', 1920, 2176, 96), ('W', 2048, 2304, 96),
                 ('W', 1824, 1984, 64), ('E', 2048, 2304, 96)]
STUB.openings = [('W', 2048, 2304, 96)]
COR3.openings = [('E', 2048, 2304, 96), ('W', 2048, 2304, 96)]
SIDE.openings = [('E', 2048, 2304, 96), ('E', 1664, 1920, 64),
                 ('S', 384, 640, 64), ('S', 672, 864, 64)]
ORE.openings  = [('W', 1664, 1920, 64), ('E', 1824, 1984, 64)]
NOOK.openings = [('N', 672, 864, 64)]
COR4.openings = [('N', 384, 640, 64), ('S', 384, 640, 32)]
ANTE.openings = [('N', 384, 640, 32), ('S', 640, 960, 64)]
PAY.openings  = [('N', 640, 960, 64), ('N', 128, 384, 96)]
SHORT.openings = [('S', 128, 384, 96), ('N', 128, 384, 160)]

for sp in SPACES:
    build_space(sp)

world.append(box(0, -384, -448, 3008, 4160, -288, ROCK))  # bottom shell

# ------------------------------------------------- paths (audit volumes)
# Doorway approaches: opening width, 192 deep into the space, floor..+112.
for sp in SPACES:
    if sp.name == "collapsed_stub":
        continue  # deliberately rubble-choked, not a walk route
    for (side, a1, a2, lintel) in sp.openings:
        a1, a2 = a1+32, a2-32   # required clear width = opening - 64
        if side == 'W':
            f = sp.floor_at(sp.x1, (a1+a2)/2)
            PATHS.append(((sp.x1, a1, f-8, sp.x1+128, a2, f+112),
                          "%s door W" % sp.name))
        elif side == 'E':
            f = sp.floor_at(sp.x2, (a1+a2)/2)
            PATHS.append(((sp.x2-128, a1, f-8, sp.x2, a2, f+112),
                          "%s door E" % sp.name))
        elif side == 'S':
            f = sp.floor_at((a1+a2)/2, sp.y1)
            PATHS.append(((a1, sp.y1, f-8, a2, sp.y1+128, f+112),
                          "%s door S" % sp.name))
        else:
            f = sp.floor_at((a1+a2)/2, sp.y2)
            PATHS.append(((a1, sp.y2-128, f-8, a2, sp.y2, f+112),
                          "%s door N" % sp.name))
# Marked walk routes (160 wide strips along the intended loop)
ROUTES = [
    ((128, 3520, -64, 448, 3776, 64), "route spawn<->exit"),
    ((384, 3600, -64, 2048, 3760, 64), "route entrance->main"),
    ((1968, 3200, -144, 2128, 3760, 32), "route main->south door"),
    ((1968, 2432, -144, 2128, 3200, 0), "route south corr->pool N bank"),
    ((1408, 2080, -144, 1536, 2240, -16), "route pool W bank->west corr"),
    ((640, 2080, -144, 1408, 2240, -16), "route west corr->side"),
    ((672, 1696, -160, 1408, 1888, -32), "route side->ore->pool"),
    ((448, 896, -192, 576, 1536, -16), "route side->deep->ante"),
    ((672, 512, -192, 928, 896, -64), "route ante->payoff"),
    ((224, 512, -192, 352, 3456, 64), "route payoff->shortcut->entrance"),
]
PATHS.extend(ROUTES)

# ------------------------------------------------------------- entrance/exit
# Exit tunnel extension (Jeremy 2026-12-15): the portal used to end in a flat
# black slab 64u behind the trigger, which read as fake. The tunnel now
# continues WEST and DOWN past the trigger_changelevel (brush/keys unchanged,
# x64..128): 768u of descending tunnel, floor -48 at the portal to -208 at
# the far end, ceiling following it down (headroom ~208 throughout), timber
# sets + rails continuing, lights dimming to a dark rock end wall. Walking
# out crosses the trigger and transfers long before the end; if the trigger
# were somehow missed the floor continues and the ramp walks back up.
# Interior x-640..128, y3488..3808 (320 wide, centre 3648).
world.append(box(96, 3456, -384, 160, 3488, 384, ROCK))  # cheeks
world.append(box(96, 3808, -384, 160, 3968, 384, ROCK))
world.append(box(96, 3488, 160, 160, 3808, 384, ROCK))   # header
# tunnel floor ramp + ceiling slab (prisms along y)
world.append(prism_axis([(128, -48), (-640, -208), (-640, -384),
                         (128, -384)], 'y', 3360, 3936, "forest-mud0"))
world.append(prism_axis([(128, 160), (-640, 32), (-640, 384),
                         (128, 384)], 'y', 3360, 3936, ROCK))
# segmented side walls, slight inward jog mid-tunnel for rock feel
for (wx1, wx2, jog) in ((-640, -384, 0), (-384, -128, 16), (-128, 128, 0)):
    world.append(box(wx1, 3360, -384, wx2, 3488+jog, 384, ROCK))
    world.append(box(wx1, 3808-jog, -384, wx2, 3936, 384, ROCK))
# far end: rock wall with a dark inset, deep in shadow
world.append(box(-704, 3360, -384, -640, 3936, 384, ROCK))
world.append(box(-656, 3552, -208, -640, 3744, 32, BLACK))
# rubble + ore chunks along tunnel sides, clear of the rail line (y3680)
for i, (rx, ry, rz, yaw) in enumerate([(-192, 3560, -104, 20),
                                       (-448, 3560, -160, -15),
                                       (-256, 3776, -120, 35),
                                       (-512, 3776, -176, 10)]):
    Drot(rx, ry, rz, 72, 56, 36, yaw, ROCK2, "exit_tunnel_rubble_%d" % i,
         "rubble")
for i, (rx, ry, rz, yaw) in enumerate([(-320, 3560, -136, 25),
                                       (-576, 3560, -192, -20)]):
    Drot(rx, ry, rz, 48, 40, 32, yaw, ROCK2, "exit_tunnel_ore_%d" % i, "ore")
for py in (3488, 3776):                                   # timber posts
    Dbox(128, py, -48, 160, py+32, 160, WOOD, "portal", "timber")
Dbox(160, 3488, 128, 192, 3808, 160, WOOD2, "portal", "timber", stand=False)
Dbox(144, 3488, 160, 208, 3808, 176, WOOD2, "portal", "timber", stand=False)
# diagonal braces post->lintel, both sides of the portal
Drot(144, 3544, 104, 24, 128, 16, 0, WOOD, "portal", "timber",
     stand=False, pitch=45)
Drot(144, 3752, 104, 24, 128, 16, 0, WOOD, "portal", "timber",
     stand=False, pitch=-45)
# flat threshold slab at floor level in front of portal (walk-over)
Dbox(192, 3520, -64, 384, 3776, -48, ROCK2, "threshold", "patch",
     stand=False)

# mud variation patches (walk-over, exempt)
for sp in SPACES:
    if sp.ramp_axis is not None:
        continue
    for _ in range(12):
        pw = snap(rng.uniform(128, 320), 32); pd = snap(rng.uniform(128, 320), 32)
        px = snap(rng.uniform(sp.x1+32, max(sp.x1+33, sp.x2-32-pw)), 16)
        py = snap(rng.uniform(sp.y1+32, max(sp.y1+33, sp.y2-32-pd)), 16)
        if sp.floor_hole:
            hx1, hy1, hx2, hy2 = sp.floor_hole
            if px < hx2 and px+pw > hx1 and py < hy2 and py+pd > hy1:
                continue
        Dbox(px, py, sp.floor, px+pw, py+pd, sp.floor+2, rng.choice(MUDS),
             "mudpatch", "patch", stand=False)

# ------------------------------------------------------------------- timber
def timber_set(cx, cy, floor, ceil_z, axis, half_span, group):
    post = 28
    if axis == 'x':
        for s in (-1, 1):
            Dbox(cx-post/2, cy+s*half_span-post/2, floor,
                 cx+post/2, cy+s*half_span+post/2, ceil_z, WOOD, group,
                 "timber")
        Dbox(cx-post/2, cy-half_span-post/2, ceil_z-32,
             cx+post/2, cy+half_span+post/2, ceil_z, WOOD2, group, "timber",
             stand=False)
    else:
        for s in (-1, 1):
            Dbox(cx+s*half_span-post/2, cy-post/2, floor,
                 cx+s*half_span+post/2, cy+post/2, ceil_z, WOOD, group,
                 "timber")
        Dbox(cx-half_span-post/2, cy-post/2, ceil_z-32,
             cx+half_span+post/2, cy+post/2, ceil_z, WOOD2, group, "timber",
             stand=False)

# corridor sets: 256-wide corridors, posts span 112 (196 clear between)
for i, x in enumerate((1216, 1472)):
    timber_set(x, 3680, COR1.floor_at(x, 3680), 160, 'x', 112, "timber_cor1_%d" % i)
for i, y in enumerate((2816, 3072)):
    timber_set(2048, y, COR2.floor_at(2048, y), 96, 'y', 112, "timber_cor2_%d" % i)
for i, x in enumerate((1024, 1280)):
    timber_set(x, 2176, -128, 96, 'x', 112, "timber_cor3_%d" % i)
for i, y in enumerate((1024, 1280)):
    timber_set(512, y, COR4.floor_at(512, y), 32, 'y', 112, "timber_cor4_%d" % i)
for i, y in enumerate((1024, 1792, 2560, 3072)):
    timber_set(256, y, SHORT.floor_at(256, y),
               min(SHORT.floor_at(256, y)+224, 160), 'y', 112,
               "timber_short_%d" % i)
# exit tunnel sets: posts at the tunnel walls, lintels follow ceiling down
for i, (tx, tfloor, tceil) in enumerate(((-96, -112, 128),
                                         (-352, -160, 80),
                                         (-608, -208, 48))):
    timber_set(tx, 3648, tfloor, tceil, 'x', 144, "timber_exit_%d" % i)
# doorway frames (posts clear of the 256 opening: span 144)
timber_set(896, 3680, -48, 160, 'x', 144, "frame_ent_e")
timber_set(1728, 3680, -96, 160, 'x', 144, "frame_main_w")
timber_set(2048, 3200, -96, 96, 'y', 144, "frame_main_s")
timber_set(1408, 2176, -128, 96, 'x', 144, "frame_pool_w")
timber_set(896, 2176, -128, 96, 'x', 144, "frame_side_e")
timber_set(512, 1536, -128, 64, 'y', 144, "frame_side_s")
timber_set(800, 704, -176, 64, 'y', 176, "frame_ante_s")  # grand door 320
timber_set(256, 512, -176, 96, 'y', 144, "frame_pay_nw")

# -------------------------------------------------------------------- rails
def rails_x(x1, x2, cy, floor_fn, group):
    x = x1
    while x < x2:
        f0 = floor_fn(x); f1 = floor_fn(min(x+128, x2))
        for s in (-24, 24):
            poly = [(x, f0+2), (min(x+128, x2), f1+2),
                    (min(x+128, x2), f1+8), (x, f0+8)]
            D(prism_axis(poly, 'y', cy+s-4, cy+s+4, METAL),
              (x, cy+s-4, f0, min(x+128, x2), cy+s+4, f1+8), group, "rail",
              stand=False)
        x += 128
    x = x1 + 16
    while x < x2:
        f = floor_fn(x)
        Dbox(x-10, cy-44, f, x+10, cy+44, f+4, WOODF, group, "sleeper",
             stand=False)
        x += 64

def rails_y(y1, y2, cx, floor_fn, group):
    y = y1
    while y < y2:
        f0 = floor_fn(y); f1 = floor_fn(min(y+128, y2))
        for s in (-24, 24):
            poly = [(y, f0+2), (min(y+128, y2), f1+2),
                    (min(y+128, y2), f1+8), (y, f0+8)]
            D(prism_axis(poly, 'x', cx+s-4, cx+s+4, METAL),
              (cx+s-4, y, f0, cx+s+4, min(y+128, y2), f1+8), group, "rail",
              stand=False)
        y += 128
    y = y1 + 16
    while y < y2:
        f = floor_fn(y)
        Dbox(cx-44, y-10, f, cx+44, y+10, f+4, WOODF, group, "sleeper",
             stand=False)
        y += 64

# main line: entrance -> main gallery junction (2048,3680) -> south to pool
rails_x(-608, 2048, 3680, lambda x: (-48 - (128-x)*160/768.0) if x < 128
        else -48 if x < 896 else
        COR1.floor_at(x, 3680) if x < 1728 else -96, "rails_main")
rails_y(2624, 3680, 2048, lambda y: -128 if y < 2624 else
        COR2.floor_at(2048, y) if y < 3200 else -96, "rails_south")
# siding spur east along y3328; cart parked here, clear of every path
rails_x(2048, 2496, 3328, lambda x: -96, "rails_siding")
# buffer stop at siding end
Dbox(2496, 3296, -96, 2528, 3360, -32, WOOD, "buffer", "timber")
Dbox(2464, 3312, -64, 2496, 3344, -32, WOOD2, "buffer", "timber")

# mine cart on the siding (2304,3328), long axis east-west.
# BBox x2224..2384 y3280..3376: south doorway is x1920..2176, route strip
# x1968..2128 -- cart clears both by >90u. Audit enforces this.
cx, cy, cf = 2304, 3328, -96
Dbox(cx-68, cy-48, cf+24, cx+68, cy+48, cf+34, WOODF, "cart", "cart")
for sy in (-1, 1):
    Dbox(cx-68, cy+sy*48-7, cf+34, cx+68, cy+sy*48+7, cf+84, WOOD,
         "cart", "cart")
for sx in (-1, 1):
    Dbox(cx+sx*68-7, cy-48, cf+34, cx+sx*68+7, cy+48, cf+84, WOOD,
         "cart", "cart")
Drot(cx, cy, cf+88, 96, 68, 28, 15, ROCK2, "cart", "cart")  # ore load
for sy in (-24, 24):
    for sx in (-48, 48):
        poly = [(cy+sy+17*math.cos(a), cf+17+17*math.sin(a))
                for a in [i*math.pi/4 for i in range(8)]]
        D(prism_axis(poly, 'y', cx+sx-7, cx+sx+7, METAL),
          (cx+sx-7, cy+sy-17, cf, cx+sx+7, cy+sy+17, cf+34), "cart", "cart")

# crates + barrels, main gallery NW corner and pool NE bank (clear of paths)
for i, (bx, by, bz, s) in enumerate([(1856, 3904, -96, 64),
                                     (1928, 3904, -96, 64),
                                     (1892, 3904, -32, 56),
                                     (1856, 3824, -96, 48)]):
    Dbox(bx-s/2, by-s/2, bz, bx+s/2, by+s/2, bz+s, WOODF,
         "crates_main", "crate")
for i, (bx, by) in enumerate([(2496, 2496), (2432, 2496), (2464, 2432)]):
    Dfrustum(bx, by, -128, -64, 28, 24, 8, WOOD, "barrels_pool", "barrel")
Dfrustum(768, 3840, -48, 16, 28, 24, 8, WOOD, "barrel_ent", "barrel")
Dbox(640, 3808, -48, 704, 3872, 16, WOODF, "crate_ent", "crate")

# --------------------------------------------------------------------- pool
# basin x1536..2112 y1984..2432, basin floor -168, water top -140
Dbox(1536, 1984, -232, 2112, 2432, -168, ROCK, "pool_basin", "structure",
     tex_top="dlv_ground1a")
for (bx1, by1, bx2, by2) in [(1504, 1952, 1536, 2464), (2112, 1952, 2144, 2464),
                             (1504, 1952, 2144, 1984), (1504, 2432, 2144, 2464)]:
    Dbox(bx1, by1, -168, bx2, by2, -144, ROCK2, "pool_rim", "structure")
for i, (sx, sz) in enumerate([(1440, -144), (1472, -152)]):   # west steps
    Dbox(sx, 2112, -168, sx+32, 2240, sz, ROCK2, "pool_steps_w", "structure")
for i, (sx, sz) in enumerate([(2144, -152), (2176, -144)]):   # east steps
    Dbox(sx, 2112, -168, sx+32, 2240, sz, ROCK2, "pool_steps_e", "structure")
Dbox(1536, 1984, -168, 2112, 2432, -140, WATER, "pool_water", "patch",
     stand=False)
# ore cavern shallow flooded dip (walk-over water sheet)
Dbox(1024, 1536, -146, 1280, 1664, -138, WATER, "ore_water", "patch",
     stand=False)

# ------------------------------------------------------------------ pillars
PILLARS = [
    (1856, 3360, -96, 224, 48), (2368, 3680, -96, 224, 48),
    (2368, 3904, -96, 224, 48),
    (1600, 2496, -128, 192, 40), (2304, 2496, -128, 192, 40),
    (1728, 1856, -128, 192, 40), (2304, 1920, -128, 192, 40),
    (608, 1792, -128, 160, 40), (576, 2176, -128, 160, 36),
    (1024, 1984, -144, 128, 36), (1152, 1600, -144, 128, 36),
    (512, 320, -176, 224, 56), (1216, 320, -176, 224, 56),
    (1536, 320, -176, 224, 56), (512, -64, -176, 224, 56),
    (1216, -64, -176, 224, 56), (1536, -64, -176, 224, 56),
    (448, 704, -176, 160, 40), (1152, 704, -176, 160, 40),
]
for i, (px, py, fl, ce, r) in enumerate(PILLARS):
    g = "pillar_%d" % i
    # extend into the vault: nominal tops stopped up to ~60u short of the
    # actual ceiling surface (Jeremy in game, floating rock)
    _sp = [sp for sp in SPACES if sp.x1 <= px <= sp.x2 and sp.y1 <= py <= sp.y2]
    if _sp:
        ce = max(ce, _sp[0].ceil_at(px, py) + 32)
    Dfrustum(px, py, fl, ce, r, r*0.8, 8, ROCK2, g, "pillar")
    Dfrustum(px, py, fl, fl+48, r+24, r+4, 8, ROCK2, g, "pillar")

# ------------------------------------------------------- stalactites/mites
def scatter(sp, count, fn, margin=128):
    placed = 0
    for _ in range(count * 12):
        if placed >= count:
            break
        x = snap(rng.uniform(sp.x1+margin, sp.x2-margin))
        y = snap(rng.uniform(sp.y1+margin, sp.y2-margin))
        if fn(sp, x, y):
            placed += 1
    return placed

def stalactite(sp, x, y):
    # Base extends 32 INTO the ceiling vault, tip keeps its visible length
    # below the nominal ceiling. (Was ceil_at - up to 24: a deliberate gap
    # that read as floating stalactites in game, Jeremy 2026-12-15. The
    # rng.choice is kept, unused, to preserve the scatter sequence.)
    rng.choice([0, 8, 16, 24])
    cz = sp.ceil_at(x, y) + 32
    ln = snap(rng.uniform(48, 112), 8)
    if cz - 32 - ln < sp.floor_at(x, y) + 144:  # keep head clearance
        return False
    r = snap(rng.uniform(16, 32), 8)
    bb = (x-r, y-r, cz-32-ln, x+r, y+r, cz)
    if collides(bb, "stalactite", "stalactite", False):
        return False
    Dfrustum(x, y, cz, cz-32-ln, r, 2, 6, ROCK, "stalactite_%d_%d" % (x, y),
             "stalactite", stand=False, phase=rng.uniform(0, 3))
    return True

def stalagmite(sp, x, y):
    fz = sp.floor_at(x, y)   # basin floor inside the pool hole, bank else
    h = snap(rng.uniform(28, 72), 8)
    if fz < sp.floor:
        # In the basin: extend the column down to the basin floor, keeping
        # the same tip height above the banks/water as a bank stalagmite.
        h += sp.floor - fz
    r = snap(rng.uniform(18, 36), 8)
    bb = (x-r, y-r, fz, x+r, y+r, fz+h)
    if collides(bb, "stalagmite", "stalagmite", True):
        return False
    Dfrustum(x, y, fz, fz+h, r, 3, 6, ROCK2, "stalagmite_%d_%d" % (x, y),
             "stalagmite", phase=rng.uniform(0, 3))
    return True

# ------------------------------------------------- ledges, buttresses, ore
def wall_ledge(x1, y1, x2, y2, floor, h, group):
    Dbox(x1, y1, floor, x2, y2, floor+h, ROCK2, group, "ledge")
wall_ledge(1728, 3200, 1856, 3240, -96, 36, "ledge_main_s1")
wall_ledge(2240, 3200, 2560, 3240, -96, 36, "ledge_main_s2")
wall_ledge(2520, 3456, 2560, 4032, -96, 28, "ledge_main_e")
wall_ledge(1408, 2584, 1856, 2624, -128, 44, "ledge_pool_n1")
wall_ledge(2240, 2584, 2560, 2624, -128, 44, "ledge_pool_n2")
wall_ledge(384, 1536, 416, 1792, -128, 36, "ledge_side_w")
wall_ledge(128, -256, 576, -216, -176, 44, "ledge_pay_s")
wall_ledge(1152, -256, 1624, -216, -176, 44, "ledge_pay_s2")
wall_ledge(1624, -256, 1664, 512, -176, 36, "ledge_pay_e")
wall_ledge(1152, 1472, 1408, 1512, -144, 36, "ledge_ore_s")

def buttress(cx, cy, floor, top, group):
    Drot(cx, cy, (floor+top)/2, 112, 44, top-floor, 0, ROCK, group,
         "buttress")
for i, (bx, by, fl, tp) in enumerate([
        (1856, 4032-36, -96, 224), (2176, 4032-36, -96, 224),
        (1856, 1792+36, -128, 192), (2432, 1792+36, -128, 192),
        (448, 2304-36, -128, 176),
        (512, 512-36, -176, 224), (1024, 512-36, -176, 224),
        (1408, 512-36, -176, 224), (1024, 896-36, -176, 160)]):
    buttress(bx, by, fl, tp, "buttress_%d" % i)

def ore_chunk(cx, cy, cz, yaw, group):
    Drot(cx, cy, cz, 64, 28, 84, yaw, ROCK2, group, "ore",
         pitch=rng.uniform(-12, 12))
    Drot(cx+24, cy+12, cz-36, 42, 24, 52, yaw+30, ROCK2, group, "ore")
for i, (ox, oy, oz, yaw) in enumerate([
        (2560-16, 3520, 16, 90), (1728+16, 3904, 8, 90),
        (640, 2304-16, -32, 0), (896-16, 1280, -64, 90),
        (640, -256+16, -48, 0), (1088, -256+16, -48, 0),
        (1664-16, 128, -48, 90), (2560-16, 2432, -32, 90),
        (912, 1984, -64, 90), (1216, 2048-16, -64, 0),
        (1408-16, 1568, -64, 90)]):
    ore_chunk(ox, oy, oz, yaw, "ore_%d" % i)

# payoff dais (chief spot) + steps; side bench + steps; ante braziers
world.append(box(640, -224, -176, 1088, 32, -144, ROCK,
                 tex_top="dlv_ground1a"))
register((640, -224, -176, 1088, 32, -144), "dais", "structure")
# Steps ascend TOWARD the dais: inner (y32..64) top -144 flush with the
# dais top, outer (y64..96) top -160, floor -176. (Was -160+i*16, which
# put the tall step farthest from the dais -- backwards stairs, Jeremy
# screenshot 2026-12-15.)
for i in range(2):
    world.append(box(768, 32+i*32, -176, 960, 64+i*32, -144-i*16, ROCK2))
    register((768, 32+i*32, -176, 960, 64+i*32, -144-i*16),
             "dais_steps", "structure")
world.append(box(384, 1792, -128, 512, 2176, -96, ROCK,
                 tex_top="dlv_ground1a"))
register((384, 1792, -128, 512, 2176, -96), "bench", "structure")
# Steps ascend TOWARD the bench: inner (x512..544) top -96 flush with the
# bench top, outer (x544..576) top -112, floor -128. (Was -112+i*16 --
# backwards stairs, same fix as dais_steps above.)
for i in range(2):
    world.append(box(512+i*32, 1920, -128, 544+i*32, 2048, -96-i*16, ROCK2))
    register((512+i*32, 1920, -128, 544+i*32, 2048, -96-i*16),
             "bench_steps", "structure")
for i, (bx, by) in enumerate([(576, 608), (992, 608)]):
    Dfrustum(bx, by, -176, -112, 36, 44, 8, METAL, "brazier_%d" % i,
             "brazier")
    Dfrustum(bx, by, -112, -96, 40, 16, 8, ROCK2, "brazier_%d" % i,
             "brazier")
# broken second cart, tipped in ore cavern SE corner (clear of routes)
Drot(992, 1568, -104, 120, 80, 56, 35, WOODF, "cart_broken", "cart",
     pitch=18)
Drot(928, 1600, -128, 40, 40, 32, 70, ROCK2, "cart_broken", "rubble")

# -------------------------------------------------------------------- rubble
def rubble_pile(cx, cy, floor, count, group, spread=64):
    placed = 0
    for _ in range(count * 10):
        if placed >= count:
            break
        x = snap(cx + rng.uniform(-spread, spread))
        y = snap(cy + rng.uniform(-spread, spread))
        s = snap(rng.uniform(18, 44), 8)
        hd = math.hypot(s, s) / 2
        bb = (x-hd, y-hd, floor-16, x+hd, y+hd, floor+s+16)
        if collides(bb, group, "rubble", True):
            continue
        Drot(x, y, floor + s*0.3, s, s*rng.uniform(0.6, 1), s*0.7,
             rng.uniform(0, 180), ROCK2, group, "rubble",
             pitch=rng.uniform(-18, 18))
        placed += 1

rubble_pile(608, 3520, -48, 10, "rubble_ent", spread=40)
rubble_pile(2272, 3520, -96, 10, "rubble_main_se", spread=40)
rubble_pile(672, 1152, -128, 10, "rubble_nook", spread=32)
rubble_pile(256, -128, -176, 14, "rubble_pay_sw", spread=56)
rubble_pile(1472, 448, -176, 12, "rubble_pay_ne", spread=32)
# collapsed stub choke + end wall + broken timbers
world.append(box(2816, 2048, -256, 2880, 2304, 256, ROCK))
register((2816, 2048, -256, 2880, 2304, 256), "rubble_stub", "structure")
for i in range(32):
    x = snap(rng.uniform(2624, 2784)); y = snap(rng.uniform(2080, 2272))
    s = snap(rng.uniform(28, 60), 8)
    Drot(x, y, -128 + rng.uniform(10, 84), s, s, s*0.8, rng.uniform(0, 180),
         ROCK2, "rubble_stub", "rubble", pitch=rng.uniform(-25, 25))
Drot(2592, 2112, -32, 28, 28, 200, 0, WOOD, "rubble_stub", "timber",
     pitch=28)
Drot(2592, 2208, -44, 28, 28, 180, 0, WOOD, "rubble_stub", "timber",
     pitch=-35)
# shortcut choke y~2176: rubble west side only, >=160 clear east (route
# strip x160..352 audited; rubble kept x<=208 incl. bbox)
for i in range(18):
    x = snap(rng.uniform(144, 176)); y = snap(rng.uniform(2096, 2256))
    s = snap(rng.uniform(22, 44), 8)
    Drot(x, y, SHORT.floor_at(x, y) + rng.uniform(8, 56), s, s, s*0.8,
         rng.uniform(0, 180), ROCK2, "rubble_choke", "rubble",
         pitch=rng.uniform(-20, 20))
Drot(176, 2176, SHORT.floor_at(176, 2176)+104, 28, 28, 220, 0, WOOD,
     "rubble_choke", "timber", pitch=32)


for sp, n in [(ENT, 6), (COR1, 6), (MAIN, 12), (COR2, 5), (POOL, 12),
              (COR3, 4), (SIDE, 8), (ORE, 8), (NOOK, 4), (COR4, 4),
              (ANTE, 6), (PAY, 20), (SHORT, 10)]:
    scatter(sp, n, stalactite)
for sp, n in [(MAIN, 4), (POOL, 5), (SIDE, 4), (ORE, 4), (PAY, 8),
              (SHORT, 4)]:
    scatter(sp, n, stalagmite, margin=160)


# ------------------------------------------------------------------ entities
# Self-contained dungeon (Jeremy 2026-12-15): ALL gameplay entities live in
# the .map, no external .ent loading. Goblin set_monster blocks go here once
# layout is final: SPAWNS = [("set_monster", (x, y, z), {"level": "3", ...}),
# ...]. Origins are audited against room bounds/floors below.
# Goblin spawns (2026-12-15): embedded set_monster entities, derived against
# v3 room bounds. Entrance / entry gallery / shortcut EMPTY (spawn safety +
# escape route). Origin z = floor + 32 (set_monster movetofloor settles it).
# Levels 9-14 + Chief 16 (Jeremy rebalance 2026-12-15, weakest = 9).
# Stats from goblin build (bandit level bands, dungeon overrides: sight
# 1020 melee / 1380 archer (3x, Jeremy 2026-12-15), respawn 720 / chief 3600 (once an hour, Jeremy 2026-12-15),
# patrol ai_move_dist,
# combat leash ai_leash_dist). Angles face likely player approach
# (yaw 0=E, 90=N, 180=W, 270=S; idealangles_y randomises idle facing).
_GOB = {
    # (level, weapon): hp, exp, exp_min, gold, gold_min, atk_min, atk_max,
    #                  atk_speed, atk_len, atk_type, dodge
    # Rebalance 2026-12-15 (Jeremy): weakest goblin level 9, scaling with
    # dungeon depth to Chief 16. Bandit reference bands (monsters.ent):
    # L6 hp55 atk28-36, L7-9 sword hp72 atk31-43 exp72-100 gold22-30,
    # L8/10 dagger hp73 atk27-36 @1.5, L11 club hp88 atk34-49 exp83-110
    # gold39-45. Goblins sit ~10% above same-level bandits (dungeon,
    # group/zerg pulls, shared dungeon), archers ~15% lower HP.
    # Dagger atk_speed 0.8 -> 0.9 so its DPS premium over club stays
    # bounded at these attack powers.
    (9, "Broken Sword"): (80, 115, 80, 32, 18, 31, 43, "2", "64", "1", "0.1"),
    (9, "Rusty Dagger"): (80, 115, 80, 32, 18, 20, 27, "0.9", "55", "2", "0.25"),
    (9, "Wood Club"):    (80, 115, 80, 32, 18, 33, 45, "2", "64", "3", "0.2"),
    (10, "Wood Club"):   (88, 126, 88, 36, 21, 36, 48, "2", "64", "3", "0.2"),
    (10, "Rusty Dagger"):(88, 126, 88, 36, 21, 22, 29, "0.9", "55", "2", "0.25"),
    (10, "Scrap Arrow"): (75, 126, 88, 36, 21, 32, 44, "2", "64", "4", "0.3"),
    (11, "Wood Club"):   (96, 138, 96, 42, 25, 38, 52, "2", "64", "3", "0.2"),
    (11, "Rusty Dagger"):(96, 138, 96, 42, 25, 23, 31, "0.9", "55", "2", "0.25"),
    (12, "Wood Club"):   (105, 150, 105, 47, 29, 41, 55, "2", "64", "3", "0.2"),
    (12, "Rusty Dagger"):(105, 150, 105, 47, 29, 25, 33, "0.9", "55", "2", "0.25"),
    (12, "Scrap Arrow"): (89, 150, 105, 47, 29, 37, 50, "2", "64", "4", "0.3"),
    (13, "Wood Club"):   (114, 163, 114, 52, 33, 44, 59, "2", "64", "3", "0.2"),
    (13, "Rusty Dagger"):(114, 163, 114, 52, 33, 27, 36, "0.9", "55", "2", "0.25"),
    (14, "Wood Club"):   (124, 176, 124, 58, 38, 47, 63, "2", "64", "3", "0.2"),
    (14, "Rusty Dagger"):(124, 176, 124, 58, 38, 29, 38, "0.9", "55", "2", "0.25"),
    (14, "Scrap Arrow"): (105, 176, 124, 58, 38, 43, 57, "2", "64", "4", "0.3"),
}
def goblin(level, weapon, org, yaw, patrol, leash=320):
    hp, exp, expmin, gold, goldmin, amin, amax, aspd, alen, atype, dodge = \
        _GOB[(level, weapon)]
    keys = {
        "model": "models/goblin_m.glb",
        "angles": "0 %d 0" % yaw,
        "displayname": "Goblin",
        "monster_id": "goblin",
        "max_health": str(hp), "level": str(level),
        "exp": str(exp), "exp_min": str(expmin),
        "gold": str(gold), "gold_min": str(goldmin),
        "attack_power_min": str(amin), "attack_power_max": str(amax),
        "respawn_finished": "720", "speed": "18", # 18/think = 180 u/s, player 225 (was 25 = 250, faster than player; Jeremy 2026-12-15)
        "noise": "monsters/goblin_sight1.wav", "noise1": "monsters/goblin_attack1.wav",
        "noise2": "monsters/goblin_pain1.wav", "noise3": "monsters/goblin_death1.wav",
        "attack_speed": aspd, "attack_length": alen, "turn_speed": "30",
        "canbackstab": "1", "gender": "Male",
        "ai_move_dist": str(patrol), "ai_leash_dist": str(leash),
        "main_hand": weapon, "attack_type": atype,
        "sight_range": "1380" if atype == "4" else "1020",
        "dodge_chance": dodge, "loottable": "goblin",
    }
    if atype == "4":
        keys["off_hand"] = "Short Bow"
    return ("set_monster", org, keys)

SPAWNS = [
    # main gallery (floor -96): clear of cart siding y3328 / south doorway
    goblin(9, "Broken Sword", (2048, 3904, -64), 180, 128),
    goblin(9, "Broken Sword", (2432, 3520, -64), 180, 128),
    goblin(9, "Rusty Dagger", (1856, 3520, -64), 180, 96),
    # south corridor ramp (floor -110 at y2944)
    goblin(9, "Wood Club", (2048, 2944, -78), 90, 64),
    # pool chamber (floor -128): south bank club, east bank dagger,
    # south-east bank archer shooting over the basin
    goblin(10, "Wood Club", (1600, 1888, -96), 90, 96),
    goblin(10, "Rusty Dagger", (2368, 2176, -96), 180, 96),
    goblin(10, "Scrap Arrow", (2176, 1856, -96), 135, 64),
    # ore cavern (floor -144, new space)
    goblin(11, "Wood Club", (1216, 1920, -112), 180, 96),
    goblin(11, "Rusty Dagger", (1056, 1792, -112), 180, 96),
    # side gallery (floor -128, bench top -96)
    goblin(11, "Wood Club", (704, 2176, -96), 0, 128),
    goblin(11, "Rusty Dagger", (640, 1600, -96), 45, 128),
    goblin(12, "Scrap Arrow", (448, 1984, -64), 0, 64),
    # loot nook (floor -128)
    goblin(12, "Wood Club", (768, 1280, -96), 90, 96),
    # deep corridor ramp (floor -152 at y1216)
    goblin(12, "Rusty Dagger", (512, 1216, -120), 90, 64),
    # chief's antechamber guards (floor -176, new space)
    goblin(12, "Wood Club", (672, 800, -144), 135, 96),
    goblin(13, "Rusty Dagger", (928, 768, -144), 135, 96),
    # payoff wave A, north half (floor -176)
    goblin(13, "Wood Club", (416, 192, -144), 45, 128),
    goblin(13, "Rusty Dagger", (864, 320, -144), 90, 128),
    goblin(13, "Wood Club", (1088, 384, -144), 135, 128),
    # payoff wave B, south half (sight now 1020/1380: waves WILL chain-aggro,
    # Jeremy asked for 3x sight 2026-12-15; spacing kept as-is)
    goblin(14, "Rusty Dagger", (448, -160, -144), 90, 128),
    goblin(14, "Wood Club", (1408, -160, -144), 135, 128),
    goblin(14, "Scrap Arrow", (1152, -160, -144), 90, 64),
    # Goblin Chief on the dais (top -144)
    ("set_monster", (864, -96, -112), {
        "model": "models/goblin_chief_m.glb", "angles": "0 90 0",
        "displayname": "Goblin Chief", "monster_id": "goblin_chief",
        "max_health": "240", "level": "16",
        "exp": "320", "exp_min": "220", "gold": "140", "gold_min": "90",
        "attack_power_min": "48", "attack_power_max": "64",
        "respawn_finished": "3600", "speed": "17", # chief 170 u/s, slightly slower than regular goblins
        "noise": "monsters/goblin_chief_sight1.wav", "noise1": "monsters/goblin_chief_attack1.wav",
        "noise2": "monsters/goblin_chief_pain1.wav", "noise3": "monsters/goblin_chief_death1.wav",
        "attack_speed": "1.4", "attack_length": "64", "turn_speed": "30",
        "canbackstab": "1", "gender": "Male",
        "ai_move_dist": "64", "ai_leash_dist": "384",
        "main_hand": "Wood Club", "off_hand": "Broken Buckler",
        "blockvalue": "4", "block_chance": "0.25", "attack_type": "3",
        "sight_range": "1020", "dodge_chance": "0.15",
        "loottable": "goblin_chief",
        "spell_name": "thorn", "spell_cooldown": "10", "spell_range": "460",
        "spell_cast_time": "1.6", "spell_power_min": "16", "spell_power_max": "24",
    }),
]
CHESTS = [
    # loot nook south end (floor -128), facing north toward the approach
    ("set_chest", (768, 1152, -128), {
        "angles": "0 90 0", "loottable": "chest_mines",
        "respawn_finished": "900", "gold": "150", "gold_min": "75",
    }),
]
LIGHTS = [
    ((-160, 3648, 32), 150, 2, 1, "1 0.42 0.16"),   # exit tunnel, dimming
    ((-480, 3648, -64), 70, 2, 1, "1 0.42 0.16"),   # exit tunnel far end
    ((224, 3680, 96), 500, 2, None, None),
    ((640, 3680, 64), 280, 2, None, None),
    ((1280, 3680, 80), 200, 2, 1, "1 0.42 0.16"),
    ((1856, 3680, 96), 300, 2, 1, "1 0.42 0.16"),
    ((2304, 3680, 96), 260, 2, 1, "1 0.42 0.16"),
    ((2304, 3328, 32), 160, 2, 1, "1 0.42 0.16"),   # cart siding
    ((2048, 2944, 32), 160, 2, 1, "1 0.42 0.16"),
    ((1824, 2208, 64), 220, 2, None, "0.45 0.62 0.8"),  # pool cool fill
    ((1152, 2176, 16), 150, 2, 1, "1 0.42 0.16"),
    ((640, 1920, 64), 260, 2, 1, "1 0.42 0.16"),
    ((1152, 1792, 32), 200, 2, 1, "1 0.42 0.16"),   # ore cavern
    ((768, 1280, 16), 130, 2, 1, "1 0.42 0.16"),
    ((512, 1216, -16), 140, 2, 1, "1 0.42 0.16"),
    ((768, 704, 32), 260, 2, 1, "1 0.42 0.16"),     # antechamber
    ((576, 608, -64), 180, 2, 1, "1 0.35 0.12"),    # brazier W
    ((992, 608, -64), 180, 2, 1, "1 0.35 0.12"),   # brazier E
    ((512, 128, 32), 340, 2, 1, "1 0.42 0.16"),
    ((1280, 128, 32), 340, 2, 1, "1 0.42 0.16"),
    ((864, -96, 32), 300, 2, 1, "1 0.42 0.16"),     # dais
    ((864, 384, 32), 240, 2, 1, "1 0.42 0.16"),
    ((256, 2176, 16), 140, 2, 1, "1 0.42 0.16"),
    ((256, 3072, 96), 140, 2, 1, "1 0.42 0.16"),
]

def build_entities():
    ents = []
    ents.append(Entity([
        ("mapversion", "220"),
        ("wad", "colours.wad;fence_tex.wad;misc.wad;str_delven.wad;taov.wad"),
        ("classname", "worldspawn"),
        ("message", "Elderfen Mines"),
        ("worldtype", "0"),
        ("sounds", "0"),
        ("light", "6"),
        ("_minlight_color", "72 56 40"),
        ("_dirt", "1"),
        ("_bounce", "2"),
        ("_bouncescale", "0.5"),
    ], world))
    ents.append(Entity([("classname", "func_detail"), ("_phong", "1")], decor))
    ents.append(Entity([("classname", "info_player_start"),
                        ("angle", "0"), ("origin", "208 3680 -24")]))

    for (org, lev, wait, style, color) in LIGHTS:
        keys = [("classname", "light"), ("light", str(lev)),
                ("origin", "%d %d %d" % org), ("wait", str(wait))]
        if style is not None:
            keys.append(("style", str(style)))
            keys.append(("spawnflags", "1"))
        if color:
            keys.append(("color", color))
        ents.append(Entity(keys))
    for (classname, org, keys) in SPAWNS + CHESTS:
        ek = [("classname", classname),
              ("origin", "%d %d %d" % org)]
        ek.extend(sorted(keys.items()))
        ents.append(Entity(ek))
    ents.append(Entity(
        [("classname", "trigger_changelevel"), ("map", "world.hmp"),
         ("spawnloc", "1")],
        [box(64, 3520, -48, 128, 3776, 116, TRIG)]))
    ents.append(Entity(
        [("classname", "trigger_zone"), ("zonename", "Elderfen Mines"),
         ("music", "4"), ("pvp", "2")],
        [box(-704, -320, -320, 2944, 4096, 448, TRIG)]))
    return ents

# ------------------------------------------------------------------- audits
def connectivity_audit():
    """Graph from matching openings between abutting spaces + door checks."""
    by_name = {sp.name: sp for sp in SPACES}
    adj = {sp.name: set() for sp in SPACES}
    rows = []
    problems = []
    # index openings by wall plane coordinate + span
    def wall_key(sp, side, a1, a2):
        if side == 'W': return ('x', sp.x1, a1, a2)
        if side == 'E': return ('x', sp.x2, a1, a2)
        if side == 'S': return ('y', sp.y1, a1, a2)
        return ('y', sp.y2, a1, a2)
    index = {}
    for sp in SPACES:
        for (side, a1, a2, lintel) in sp.openings:
            index.setdefault(wall_key(sp, side, a1, a2), []).append(
                (sp, side, lintel))
    for key, lst in index.items():
        if len(lst) == 2:
            (s1, _, _), (s2, _, _) = lst
            adj[s1.name].add(s2.name)
            adj[s2.name].add(s1.name)
        elif len(lst) == 1 and lst[0][0].name == "entrance" and \
                lst[0][1] == 'W':
            pass  # exit portal, contract
        else:
            problems.append("UNMATCHED OPENING %s %s" %
                            (key, [(s.name, sd) for s, sd, _ in lst]))
    # BFS from entrance
    seen = {"entrance"}
    queue = ["entrance"]
    parent = {"entrance": None}
    while queue:
        cur = queue.pop(0)
        for nb in sorted(adj[cur]):
            if nb not in seen:
                seen.add(nb); parent[nb] = cur; queue.append(nb)
    for sp in SPACES:
        if sp.name not in seen:
            problems.append("UNREACHABLE %s" % sp.name)
    # door checks + rows
    for sp in SPACES:
        for (side, a1, a2, lintel) in sp.openings:
            mid = (a1 + a2) / 2
            if side == 'W': f = sp.floor_at(sp.x1, mid)
            elif side == 'E': f = sp.floor_at(sp.x2, mid)
            elif side == 'S': f = sp.floor_at(mid, sp.y1)
            else: f = sp.floor_at(mid, sp.y2)
            width = a2 - a1
            head = lintel - f
            if width < 128:
                problems.append("NARROW DOOR %s %s w=%d" % (sp.name, side, width))
            if head < 96:
                problems.append("LOW DOOR %s %s head=%d" % (sp.name, side, head))
    for sp in SPACES:
        path = []
        cur = sp.name
        while cur:
            path.append(cur)
            cur = parent.get(cur)
        rows.append((sp.name, " -> ".join(path),
                     sorted(adj[sp.name])))
    return rows, problems

def alignment_audit():
    problems = []
    for sp in SPACES:
        for v in (sp.x1, sp.x2, sp.y1, sp.y2, sp.floor, sp.floor2, sp.ceil):
            if v % 16 != 0:
                problems.append("OFF-GRID space %s coord %s" % (sp.name, v))
        for (side, a1, a2, lintel) in sp.openings:
            for v in (a1, a2, lintel):
                if v % 16 != 0:
                    problems.append("OFF-GRID opening %s %s %s" %
                                    (sp.name, side, v))
    return problems


def water_audit():
    """Floor-standing detail intersecting a water body must reach that
    body's floor (pool stalagmites anchored to bank height floated above
    the water in v3). Exact-bbox kinds only: rotated kinds (cart/rubble/
    ore/buttress) carry padded approximate bboxes -- the broken ore cart's
    true bottom is -143 vs cavern floor -144, checked manually.
    Stalactites hang from the ceiling and are exempt (stand=False)."""
    problems = []
    exact = {"stalagmite", "pillar", "barrel", "crate", "timber",
             "ledge", "brazier"}
    for (name, x1, y1, x2, y2, floor, water_top) in WATER_BODIES:
        for (bb, g, k, st) in REGISTRY:
            if not st or k not in exact:
                continue
            if bb[0] < x2 and bb[3] > x1 and bb[1] < y2 and bb[4] > y1:
                if bb[2] > floor + 1:
                    problems.append(
                        "FLOATING %s/%s base z=%s above %s floor %d "
                        "(water top %d) bbox %s" %
                        (g, k, bb[2], name, floor, water_top, bb))
    return problems

def ceiling_audit():
    """Ceiling detail (stalactites, pillars) must extend INTO the vault at
    its XY: group top >= ceil_at(centre) + 16. Nominal-height anchoring
    left visible gaps where the vault is higher (Jeremy in game)."""
    problems = []
    tops = {}
    for (bb, g, k, st) in REGISTRY:
        if k not in ("stalactite", "pillar"):
            continue
        cx, cy = (bb[0]+bb[3])/2, (bb[1]+bb[4])/2
        if g not in tops or bb[5] > tops[g][0]:
            tops[g] = (bb[5], cx, cy, k)
    for g, (top, cx, cy, k) in sorted(tops.items()):
        inside = [sp for sp in SPACES
                  if sp.x1 <= cx <= sp.x2 and sp.y1 <= cy <= sp.y2]
        if not inside:
            continue
        need = inside[0].ceil_at(cx, cy) + 16
        if top < need:
            problems.append(
                "CEILING GAP %s/%s top z=%.0f below vault %.0f at (%d,%d)"
                % (g, k, top, need, cx, cy))
    return problems

def spawn_audit():
    """Goblin origins: room/floor, detail overlap, doorway approaches,
    spacing, forbidden rooms, pool basin."""
    problems = []
    forbidden = {"entrance", "gallery_corridor", "shortcut",
                 "collapsed_stub"}
    orgs = []
    for (classname, org, keys) in SPAWNS:
        inside = [sp for sp in SPACES
                  if sp.x1 <= org[0] <= sp.x2 and sp.y1 <= org[1] <= sp.y2]
        if not inside:
            problems.append("SPAWN outside rooms %s" % (org,))
            continue
        sp = inside[0]
        if sp.name in forbidden:
            problems.append("SPAWN in forbidden room %s %s" % (sp.name, org))
        fl = org[2] - 32
        bb = (org[0]-16, org[1]-16, fl, org[0]+16, org[1]+16, fl+56)
        if sp.floor_hole:
            hx1, hy1, hx2, hy2 = sp.floor_hole
            if bb[0] < hx2 and bb[3] > hx1 and bb[1] < hy2 and bb[4] > hy1:
                problems.append("SPAWN in pool basin %s" % (org,))
        for (db, g, k, st) in REGISTRY:
            if k in ("patch", "rail", "sleeper"):
                continue
            if db[5] <= fl + 4:
                continue  # standing surface (dais/bench/steps) under feet
            if overlaps(bb, db):
                problems.append("SPAWN %s overlaps detail %s/%s %s"
                                % (org, g, k, db))
        for (pb, label) in PATHS:
            if " door " in label and overlaps(bb, pb):
                problems.append("SPAWN %s blocks %s" % (org, label))
        for other in orgs:
            if math.hypot(org[0]-other[0], org[1]-other[1]) < 64:
                problems.append("SPAWN too close %s %s" % (org, other))
        orgs.append(org)
    return problems

# ------------------------------------------------------------------- diagram
def diagram(path):
    from PIL import Image, ImageDraw, ImageFont
    S = 0.26
    X0, Y1 = -768, 4096  # include exit tunnel extension west of portal
    W = int((3008 - X0) * S) + 40
    H = int((Y1 - (-384)) * S) + 80
    img = Image.new("RGB", (W, H), (18, 16, 14))
    d = ImageDraw.Draw(img)
    try:
        font = ImageFont.truetype(
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 17)
        small = ImageFont.truetype(
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 13)
    except Exception:
        font = small = ImageFont.load_default()
    def P(x, y):
        return (20 + (x-X0)*S, 40 + (Y1-y)*S)
    d.text((20, 8), "Elderfen Mines v3 + goblins - top-down (N up)",
           fill=(240, 220, 180), font=font)
    d.polygon([(W-40, 12), (W-30, 34), (W-50, 34)], fill=(240, 220, 180))
    d.text((W-46, 36), "N", fill=(240, 220, 180), font=small)
    cols = {"entrance": (90, 70, 40), "payoff": (110, 50, 40),
            "pool_chamber": (40, 70, 100), "collapsed_stub": (60, 60, 60),
            "ore_cavern": (80, 60, 90), "antechamber": (100, 60, 50)}
    jobs = []
    for sp in SPACES:
        x1, y1 = P(sp.x1, sp.y2); x2, y2 = P(sp.x2, sp.y1)
        d.rectangle([x1, y1, x2, y2], fill=cols.get(sp.name, (70, 62, 52)),
                    outline=(200, 180, 140), width=2)
        jobs.append((sp, x1, y1, x2, y2))
    for sp, x1, y1, x2, y2 in jobs:
        tw = d.textlength(sp.label, font=small)
        if x2-x1 > tw + 8 and y2-y1 > 34:
            d.text(((x1+x2-tw)/2, (y1+y2)/2-16), sp.label,
                   fill=(245, 235, 210), font=small)
            dims = "%dx%d  floor %d" % (sp.x2-sp.x1, sp.y2-sp.y1, sp.floor)
            tw2 = d.textlength(dims, font=small)
            d.text(((x1+x2-tw2)/2, (y1+y2)/2+2), dims,
                   fill=(200, 190, 165), font=small)
    x1, y1 = P(1536, 2432); x2, y2 = P(2112, 1984)
    d.rectangle([x1, y1, x2, y2], fill=(30, 90, 140), outline=(120, 200, 255))
    d.text((x1+6, y1+4), "pool", fill=(200, 235, 255), font=small)
    d.line([P(448, 3680), P(2048, 3680), P(2048, 2624)],
           fill=(220, 180, 90), width=3)
    d.line([P(2048, 3328), P(2496, 3328)], fill=(220, 180, 90), width=3)
    d.text(P(1000, 3760), "rails", fill=(220, 180, 90), font=small)
    cx1, cy1 = P(2224, 3376); cx2, cy2 = P(2384, 3280)
    d.rectangle([cx1, cy1, cx2, cy2], fill=(160, 110, 50),
                outline=(255, 220, 150), width=2)
    d.text((cx1-8, cy2+4), "cart (siding)", fill=(255, 220, 150), font=small)
    sx, sy = P(208, 3680)
    d.ellipse([sx-6, sy-6, sx+6, sy+6], fill=(120, 255, 120))
    d.text((sx+10, sy+10), "spawn ->E", fill=(120, 255, 120), font=small)
    ex, ey = P(96, 3680)
    d.rectangle([ex-5, ey-14, ex+5, ey+14], fill=(255, 90, 90))
    d.text((ex+10, ey+16), "exit portal", fill=(255, 140, 140), font=small)

    for (cn, org, keys) in SPAWNS:
        gx, gy = P(org[0], org[1])
        chief = keys.get("monster_id") == "goblin_chief"
        r = 11 if chief else 8
        d.ellipse([gx-r, gy-r, gx+r, gy+r],
                  fill=(255, 60, 60) if chief else (200, 40, 40),
                  outline=(255, 220, 220), width=2)
        lab = "CHIEF" if chief else "L" + keys.get("level", "?")
        d.text((gx+r+2, gy-7), lab, fill=(255, 255, 255), font=small,
               stroke_width=2, stroke_fill=(0, 0, 0))
    for (org, lev, wait, style, color) in LIGHTS:
        lx, ly = P(org[0], org[1])
        d.ellipse([lx-3, ly-3, lx+3, ly+3], fill=(255, 190, 80))
    d.text((20, H-24), "red = goblin spawns (level)   orange = torch lights   green = spawn   "
           "red = exit trigger   brown = cart", fill=(200, 190, 165),
           font=small)
    img.save(path)

if __name__ == "__main__":
    for (classname, org, keys) in SPAWNS:
        inside = [sp for sp in SPACES
                  if sp.x1 <= org[0] <= sp.x2 and sp.y1 <= org[1] <= sp.y2]
        assert inside, "SPAWN outside all rooms: %s %s" % (classname, org)
        fl = inside[0].floor_at(org[0], org[1])
        assert abs(org[2] - fl) <= 64, \
            "SPAWN z off floor: %s %s floor %s" % (classname, org, fl)
    rows, cprob = connectivity_audit()
    aprob = alignment_audit()
    dprob = audit_all()
    wprob = water_audit()
    sprob = spawn_audit()
    ceilprob = ceiling_audit()
    audit_path = os.path.join(os.path.dirname(OUT), "audit-v3.txt")
    with open(audit_path, "w") as f:
        f.write("CONNECTIVITY (room -> path to entrance)\n")
        for name, path, nbrs in rows:
            f.write("%-18s neighbours=%s\n  exit path: %s\n" %
                    (name, ",".join(nbrs), path))
        f.write("\nROOM BOUNDS\n")
        for sp in SPACES:
            f.write("%-18s x %d..%d  y %d..%d  floor %d..%d  ceil crown %d\n"
                    % (sp.name, sp.x1, sp.x2, sp.y1, sp.y2,
                       min(sp.floor, sp.floor2), max(sp.floor, sp.floor2),
                       sp.ceil))
        f.write("\nSPAWNS: %d set_monster\n" % len(SPAWNS))
        for (cn, org, keys) in SPAWNS:
            f.write("  %s L%s %s origin %s\n" % (keys.get("displayname"), keys.get("level"), keys.get("main_hand"), org))
        f.write("\nPROBLEMS: %d\n" % (len(cprob) + len(aprob) + len(dprob) + len(wprob) + len(sprob) + len(ceilprob)))
        for p in cprob + aprob + dprob + wprob + sprob + ceilprob:
            f.write(p + "\n")
    problems = cprob + aprob + dprob + wprob + sprob + ceilprob
    if problems:
        print("AUDIT FAILED (%d):" % len(problems))
        for p in problems[:40]:
            print(" ", p)
        sys.exit(1)
    print("audits clean: connectivity, alignment, detail exclusion, paths, water anchoring, ceiling anchoring, spawns (%d)" % len(SPAWNS))
    ents = build_entities()
    emit(ents, OUT)
    diagram(os.path.join(os.path.dirname(OUT), "layout.png"))
    total = sum(len(e.brushes) for e in ents)
    print("entities:", len(ents), "brushes:", total,
          "(world %d + decor %d + triggers 2)" % (len(world), len(decor)))
    print("wrote", OUT)
