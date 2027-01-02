#!/usr/bin/env python3
"""
Tremor RPG ground clutter: bakes the two textures the grass shader reads.

    textures/tremor_grass_height.png   terrain heights (exact copy of the engine's terrain mesh)
    textures/tremor_grass_mask.png     where grass grows, how lit the ground is, grass vs grass2

Run it again whenever the terrain of maps/world.hmp is edited (heights, texture painting, holes)
or a set_prop building / rock is added or moved, then restart the game (or vid_reload).

    cd data/dev/tools/grass
    python grass_bake.py

Needs Python 3 with numpy and Pillow (pip install numpy pillow).

What it reads (paths are relative to the data folder):
    maps/world.hmp + maps/world/block_*.hms      loose files if they exist, otherwise from world.pk3
    area_ents/*/*.ent                            set_prop entities (bsps/*.bsp) placed by the server
    bsps/*.bsp                                   to keep grass out of buildings, rocks and bridges
    grass_strokes.txt                            CSAddon Grass + / Grass - override strokes (optional).
                                                 The editor writes data/data/grass_strokes.txt (QC fopen
                                                 sandbox); that shadow wins over the committed
                                                 data/grass_strokes.txt - copy shadow over it to commit.
                                                 Strokes apply over the terrain-derived mask (after
                                                 slope/water/hole exclusion, before prop exclusion)
                                                 and are NOT consumed: they are a permanent override
                                                 layer. Undo = opposite stroke, or delete line + rebake.

Texture layout (must match HEIGHT_BASE in glsl/tremor_grass, tremor_rocks, tremor_water and terrain.glsl):
    height: 1536 x 1024, texel (i, j) = terrain vertex at world (-32768 + 64 i, -32768 + 64 j)
            R*256+G = (height + 2048) * 8      B = 64 * (quad split 00-11) + 128 * (quad is a hole)
    mask:   3072 x 2048, texel (i, j) = world point (-32768 + 32 i, -32768 + 32 j)
            R = grass amount 0..1 (grass textures, minus steep slopes, water, holes and buildings)
            G = ground brightness (the terrain's own light level and painted shading)
            B = share of grass2 in the grass (0 = all "grass", 1 = all "grass2")
"""

import os, sys, re, glob, struct, zipfile, argparse, math
import numpy as np
from PIL import Image

# ---------------------------------------------------------------- layout (keep in sync with the GLSL)
GRID_ORIGIN = -32768.0
HMAP_W, HMAP_H, HMAP_STEP = 1536, 1024, 64.0      # x -32768 .. 65536 since the Duskmarch (2026-12-28), y -32768 .. 32768
MASK_W, MASK_H, MASK_STEP = 3072, 2048, 32.0
HEIGHT_BASE, HEIGHT_SCALE = -2048.0, 8.0     # covers -2048 .. 6143 (2026-12-25, was -4096 .. 4095: too low for the mountains)

# ---------------------------------------------------------------- what grows grass
GRASS_TEXTURES = ("grass", "grass2", "tr_duskgrass")    # terrain texture names that get grass (case-insensitive)
GRASS2_TEXTURE = "grass2"               # tinted with tremor_grass_tint2 instead of tremor_grass_tint
DIRT_TEXTURE = "dirt"                   # paths / worn ground: grass is excluded where dirt dominates,
DIRT_GRASS_FULL, DIRT_GRASS_NONE = 0.35, 0.55   # even if the splat still carries a grass weight
                                        # (path splat is ~0.64 dirt / 0.38 grass, and the shader's
                                        # smoothstep(0.15, 0.45, amount) would keep ~84% of tufts)
SLOPE_FULL, SLOPE_NONE = 0.80, 0.66     # surface normal z: full grass above SLOPE_FULL, none below SLOPE_NONE
WATER_MARGIN_NONE, WATER_MARGIN_FULL = 1.0, 6.0   # height above the water: none below +1, full from +6
PROP_CLEAR_BELOW, PROP_CLEAR_ABOVE = -4.0, 1024.0 # no grass where a BSP prop is solid between these heights above the ground
                                                  # (below 0: a floor whose top is flush with or just under the terrain;
                                                  #  1024: a tall hall's roof still counts, e.g. the town1 tavern at ~500)

# ---------------------------------------------------------------- FTE terrain constants (gl_terrain.h)
SECTHEIGHTSIZE, SECTTEXSIZE, SECTIONSPERBLOCK = 17, 64, 16
V1_SIZE = 17708                 # sizeof(dsection_v1_t)
TSF_HASCOLOURS = 1 << 1


# ================================================================= file access (loose files win over world.pk3)
class DataFS:
    def __init__(self, datadir):
        self.datadir = datadir
        self.pk3s = []  # terrain split across world.pk3, world2.pk3, ... (any *.pk3 auto-loads)
        for p in sorted(glob.glob(os.path.join(datadir, "world*.pk3"))):
            zf = zipfile.ZipFile(p)
            self.pk3s.append((os.path.basename(p), zf, {n.lower(): n for n in zf.namelist()}))
        self.pk3 = self.pk3s[0][1] if self.pk3s else None

    def read(self, name):
        loose = os.path.join(self.datadir, *name.split("/"))
        if os.path.isfile(loose):
            with open(loose, "rb") as f:
                return f.read(), "loose"
        for pkname, zf, names in self.pk3s:
            if name.lower() in names:
                return zf.read(names[name.lower()]), pkname
        return None, None

    def list(self, pattern):
        """names (data-relative, '/' separated) matching a glob pattern, from both places"""
        out = set()
        for p in glob.glob(os.path.join(self.datadir, *pattern.split("/"))):
            out.add(os.path.relpath(p, self.datadir).replace("\\", "/"))
        rx = re.compile("^" + re.escape(pattern).replace("\\*", "[^/]*") + "$", re.I)
        for pkname, zf, names in self.pk3s:
            for n in zf.namelist():
                if rx.match(n):
                    out.add(n)
        return sorted(out)


# ================================================================= entities
def parse_entities(text):
    ents = []
    tok = re.findall(r'"[^"]*"|//[^\n]*|/\*.*?\*/|[{}]|[^\s{}"]+', text, re.S)
    tok = [t for t in tok if not t.startswith("//") and not t.startswith("/*")]
    i = 0
    while i < len(tok):
        if tok[i] == "{":
            e = {}
            i += 1
            while i < len(tok) and tok[i] != "}":
                k = tok[i].strip('"')
                v = tok[i + 1].strip('"') if i + 1 < len(tok) else ""
                e[k.lower()] = v
                i += 2
            ents.append(e)
        i += 1
    return ents


def vec(s, default=(0.0, 0.0, 0.0)):
    try:
        v = [float(x) for x in s.split()]
        return tuple(v[:3]) if len(v) >= 3 else default
    except Exception:
        return default


# ================================================================= terrain sections (engine: Terr_ReadV1)
class Section:
    pass


def blockcoord(h):
    v = int(h, 16)
    return v - 0x100 if v >= 0x80 else v


def read_section_v2(d, o, fmt, s):
    """formats 2 (deltas), 3 (+ dug caves) and 4 (+ displacement layers), as Terr_ReadV2 / Terr_SaveV2 in gl_heightmap.c.
    Quads opened by a cave are reported as s.open (bool [16][16]); the displacement layers are skipped."""
    p = [o]

    def al():
        p[0] = o + ((p[0] - o + 3) & ~3)

    def i32():
        al(); v, = struct.unpack_from("<i", d, p[0]); p[0] += 4
        return v

    def floats(n):
        al(); v = np.frombuffer(d, "<f4", n, p[0]); p[0] += 4 * n
        return v

    def string():
        e = d.index(b"\0", p[0]); v = d[p[0]:e].decode("latin1"); p[0] = e + 1
        return v
    s.flags = i32()
    n = SECTHEIGHTSIZE * SECTHEIGHTSIZE
    h = floats(n) if s.flags & 4 else np.repeat(floats(1), n)
    s.heights = h.reshape(SECTHEIGHTSIZE, SECTHEIGHTSIZE).astype(np.float32)
    s.holes = list(d[p[0]:p[0] + 8]); p[0] += 8
    for _ in range(i32()):                  # water layers
        fl = i32(); i32()
        if fl & 1:
            string()
        if fl & 2:
            p[0] += 8
        floats(81 if fl & 4 else 1)
    s.open = None
    if fmt >= 3 and s.flags & 16:           # caves: 16 x 16 x 128 cells of 64 units, bit = hollow, layer 64 starts at z 0
        cave = np.unpackbits(np.frombuffer(d, np.uint8, 4096, p[0]), bitorder="little").reshape(128, 16, 16); p[0] += 4096
        mid = (s.heights[:-1, :-1] + s.heights[:-1, 1:] + s.heights[1:, :-1] + s.heights[1:, 1:]) * 0.25
        k = np.clip(np.floor(mid / 64.0).astype(int) + 64, 0, 127)
        s.open = np.take_along_axis(cave, k[None], 0)[0] > 0
    if fmt >= 4 and s.flags & 32:
        for _ in range(bin(i32() & 255).count("1")):
            floats(n * 3)
    s.colours = floats(n * 4).reshape(SECTHEIGHTSIZE, SECTHEIGHTSIZE, 4).astype(np.float64) if s.flags & 2 else None
    s.texname = [string().strip().lower() for _ in range(4)]
    mix = np.zeros((SECTTEXSIZE * SECTTEXSIZE, 4), np.uint8); mix[:, 3] = 255
    for j in range(4):
        if (s.flags & 8) if j == 3 else s.texname[2 - j]:
            mix[:, j] = np.cumsum(np.frombuffer(d, np.uint8, SECTTEXSIZE * SECTTEXSIZE, p[0]), dtype=np.uint8)
            p[0] += SECTTEXSIZE * SECTTEXSIZE
    mix = mix.reshape(SECTTEXSIZE, SECTTEXSIZE, 4)
    w = np.zeros((4, SECTTEXSIZE, SECTTEXSIZE))
    for t in range(3):
        w[t] = mix[:, :, 2 - t] / 255.0
    w[3] = 1.0 - (w[0] + w[1] + w[2])
    s.weights = w
    s.light = mix[:, :, 3] / 255.0


def load_sections(fs, mapname, sectionsize):
    sections = {}
    names = fs.list("maps/%s/block_*_*.hms" % mapname)
    if not names:
        sys.exit("no terrain blocks found for maps/%s" % mapname)
    for name in names:
        m = re.search(r"block_([0-9a-f]+)_([0-9a-f]+)\.hms$", name, re.I)
        bx, by = blockcoord(m.group(1)), blockcoord(m.group(2))
        d, where = fs.read(name)
        magic, ver = struct.unpack_from("<4sI", d, 0)
        if magic != b"HMMS" or not (ver & 0x80000000):
            sys.exit("%s: not a terrain block file" % name)
        fmt = ver & 0x7fffffff
        if fmt > 4:
            sys.exit("%s: section format %d, this tool reads formats 1 to 4" % (name, fmt))
        offs = struct.unpack_from("<256I", d, 8)
        for k, o in enumerate(offs):
            if not o:
                continue
            s = Section()
            s.rx = bx * SECTIONSPERBLOCK + k % SECTIONSPERBLOCK
            s.ry = by * SECTIONSPERBLOCK + k // SECTIONSPERBLOCK
            if fmt >= 2:
                read_section_v2(d, o, fmt, s)
                sections[(s.rx, s.ry)] = s
                continue
            p = o
            s.flags, = struct.unpack_from("<I", d, p); p += 4
            s.texname = [d[p + 32 * t:p + 32 * t + 32].split(b"\0")[0].decode("latin1").strip().lower() for t in range(4)]
            p += 128
            mix = np.frombuffer(d, np.uint8, SECTTEXSIZE * SECTTEXSIZE * 4, p).reshape(SECTTEXSIZE, SECTTEXSIZE, 4)
            p += SECTTEXSIZE * SECTTEXSIZE * 4
            s.heights = np.frombuffer(d, "<f4", SECTHEIGHTSIZE * SECTHEIGHTSIZE, p).reshape(SECTHEIGHTSIZE, SECTHEIGHTSIZE).astype(np.float32)
            p += SECTHEIGHTSIZE * SECTHEIGHTSIZE * 4
            holes16, = struct.unpack_from("<H", d, p)
            s.holes = [0] * 8
            for q in range(64):
                x, y = q & 7, q >> 3
                if holes16 & ((1 << (x >> 1)) << ((y >> 1) << 2)):
                    s.holes[y] |= 1 << x
            if s.flags & TSF_HASCOLOURS:
                c = np.frombuffer(d, "<f4", SECTHEIGHTSIZE * SECTHEIGHTSIZE * 4, o + V1_SIZE)
                s.colours = c.reshape(SECTHEIGHTSIZE, SECTHEIGHTSIZE, 4).astype(np.float64)
            else:
                s.colours = None
            # mix map is BGRA (PTI_BGRA8); terrain.glsl: m.r -> tex0, m.g -> tex1, m.b -> tex2, rest -> tex3, m.a = light
            w = np.zeros((4, SECTTEXSIZE, SECTTEXSIZE))
            w[0] = mix[:, :, 2] / 255.0
            w[1] = mix[:, :, 1] / 255.0
            w[2] = mix[:, :, 0] / 255.0
            w[3] = 1.0 - (w[0] + w[1] + w[2])     # terrain.glsl doesn't clamp this either
            s.weights = w
            s.light = mix[:, :, 3] / 255.0
            sections[(s.rx, s.ry)] = s
    return sections, names


# ================================================================= BSP29 / BSP2 (props), hull 0 point contents
class BSP29:
    def __init__(self, data):
        ver, = struct.unpack_from("<i", data, 0)
        bsp2 = data[:4] == b"BSP2"  # same lump table, 32 bit nodes / leafs
        if ver != 29 and not bsp2:
            raise ValueError("BSP version %d (only 29 and BSP2 handled)" % ver)
        lumps = [struct.unpack_from("<ii", data, 4 + 8 * i) for i in range(15)]

        def lump(i, fmt, size):
            ofs, ln = lumps[i]
            return [struct.unpack_from(fmt, data, ofs + k * size) for k in range(ln // size)]
        planes = lump(1, "<ffffi", 20)
        nodes = lump(5, "<iii6fII", 44) if bsp2 else lump(5, "<ihh6hHH", 24)
        leafs = lump(10, "<ii6fII4B", 44) if bsp2 else lump(10, "<ii6hHH4B", 28)
        m = lump(14, "<9f4i3i", 64)[0]
        self.mins, self.maxs, self.headnode = np.array(m[0:3]), np.array(m[3:6]), m[9]
        self.pn = np.array([p[0:3] for p in planes])
        self.pd = np.array([p[3] for p in planes])
        self.nplane = np.array([n[0] for n in nodes], np.int64)
        self.nc0 = np.array([n[1] for n in nodes], np.int64)
        self.nc1 = np.array([n[2] for n in nodes], np.int64)
        self.lcont = np.array([l[0] for l in leafs], np.int64)

    def contents(self, pts):
        node = np.full(len(pts), self.headnode, np.int64)
        act = node >= 0
        while act.any():
            idx = np.nonzero(act)[0]
            nd = node[idx]
            pl = self.nplane[nd]
            dist = np.einsum("ij,ij->i", pts[idx], self.pn[pl]) - self.pd[pl]
            node[idx] = np.where(dist >= 0, self.nc0[nd], self.nc1[nd])
            act = node >= 0
        return self.lcont[-1 - node]


# ================================================================= terrain sampling (engine triangle rule)
def tri_interp(f00, f10, f01, f11, fx, fy, diag):
    """value inside a terrain quad, the way the engine splits it (Terr_RebuildMesh, !STRICTEDGES).
    diag True: split 00-11, else split 10-01. fx, fy in [0,1]. Works on arrays (f* may have a trailing axis)."""
    fx = np.asarray(fx); fy = np.asarray(fy)
    if np.ndim(f00) > np.ndim(fx):
        fx = fx[..., None]; fy = fy[..., None]; diag = np.asarray(diag)[..., None]
    a = np.where(fx >= fy, f00 + fx * (f10 - f00) + fy * (f11 - f10), f00 + fy * (f01 - f00) + fx * (f11 - f01))
    b = np.where(fx + fy <= 1.0, f00 + fx * (f10 - f00) + fy * (f01 - f00),
                 f11 + (1.0 - fx) * (f01 - f11) + (1.0 - fy) * (f10 - f11))
    return np.where(diag, a, b)


def grow_indoors(blk, indoors):
    """also clear the samples right next to a room (32 units). The shaders blend between samples, so the grass outside a
    wall used to run on through it: tufts stood along the walls inside Elderfen's starter house (2026-12-25)"""
    p = np.pad(indoors, 1)
    g = blk.copy()
    for a in range(3):
        for b in range(3):
            g |= p[a:a + blk.shape[0], b:b + blk.shape[1]]
    return g


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    here = os.path.dirname(os.path.abspath(__file__))
    ap.add_argument("--data", default=os.path.normpath(os.path.join(here, "..", "..", "..")), help="the game's data folder")
    ap.add_argument("--map", default="world")
    ap.add_argument("--out", default=None, help="output folder (default: <data>/textures)")
    ap.add_argument("--preview", default=None, help="also write a small preview png of the grass mask here")
    ap.add_argument("--strokes", default=None, help="grass override stroke file (default: <data>/data/grass_strokes.txt shadow, else <data>/grass_strokes.txt)")
    ap.add_argument("--no-strokes", action="store_true", help="ignore grass override strokes")
    args = ap.parse_args()

    fs = DataFS(args.data)
    hmp, where = fs.read("maps/%s.hmp" % args.map)
    if hmp is None:
        sys.exit("maps/%s.hmp not found (data folder: %s)" % (args.map, args.data))
    print("map: maps/%s.hmp (%s)" % (args.map, where))
    ents = parse_entities(hmp.decode("latin1"))
    ws = ents[0]
    sectionsize = float(ws.get("_segmentsize", 1024))
    if sectionsize != 1024:
        sys.exit("_segmentsize is %g, the grass shader assumes 1024" % sectionsize)
    water_z = float(ws.get("_defaultwaterheight", 4))
    default_h = float(ws.get("_defaultgroundheight", 0))

    sections, blocknames = load_sections(fs, args.map, sectionsize)
    print("terrain: %d sections in %d block files" % (len(sections), len(blocknames)))
    alltex = sorted({t for s in sections.values() for t in s.texname if t})
    print("terrain textures:", ", ".join(alltex))
    grass_names = {g.lower() for g in GRASS_TEXTURES}
    found = [t for t in alltex if t in grass_names]
    if not found:
        sys.exit("none of the grass textures %s are used by the terrain" % (GRASS_TEXTURES,))
    print("grass grows on:", ", ".join(found))

    # ------------------------------------------------------------ heights + quad flags on the global vertex grid
    hgt = np.full((HMAP_H, HMAP_W), default_h, np.float32)        # [j][i]
    diag = np.zeros((HMAP_H, HMAP_W), bool)                       # quad (i, j) split 00-11
    hole = np.zeros((HMAP_H, HMAP_W), bool)
    first = int((0 - GRID_ORIGIN) / HMAP_STEP)                          # grid index of world 0
    for (rx, ry), s in sections.items():
        gi, gj = first + rx * 16, first + ry * 16
        if gi < 0 or gj < 0 or gi + 16 > HMAP_W or gj + 16 > HMAP_H:
            sys.exit("section %d %d is outside the area the grass textures cover (x to 65536, y +-32768)" % (rx, ry))
        hgt[gj:gj + 17, gi:gi + 17] = s.heights[:HMAP_H - gj, :HMAP_W - gi]   # (the last row and column of the world's far edge have no texel)
        h = s.heights
        d1 = np.abs(h[:-1, :-1] - h[1:, 1:])     # |h00 - h11|, float32 like the engine
        d2 = np.abs(h[:-1, 1:] - h[1:, :-1])     # |h10 - h01|
        diag[gj:gj + 16, gi:gi + 16] = d1 < d2
        for vy in range(16):
            for vx in range(16):
                if s.holes[vy >> 1] & (1 << (vx >> 1)) or (getattr(s, "open", None) is not None and s.open[vy, vx]):
                    hole[gj + vy, gi + vx] = True

    q = np.round((hgt.astype(np.float64) - HEIGHT_BASE) * HEIGHT_SCALE)
    if q.min() < 0 or q.max() > 65535:
        sys.exit("terrain heights %.1f .. %.1f don't fit the height texture (%.0f .. %.0f)" %
                 (hgt.min(), hgt.max(), HEIGHT_BASE, HEIGHT_BASE + 65535 / HEIGHT_SCALE))
    q = q.astype(np.int64)
    himg = np.zeros((HMAP_H, HMAP_W, 3), np.uint8)
    himg[:, :, 0] = q >> 8
    himg[:, :, 1] = q & 255
    himg[:, :, 2] = diag * 64 + hole * 128

    # ------------------------------------------------------------ mask samples
    X, Y = np.meshgrid(GRID_ORIGIN + MASK_STEP * np.arange(MASK_W), GRID_ORIGIN + MASK_STEP * np.arange(MASK_H))   # [j][i]
    R = np.zeros((MASK_H, MASK_W))
    G = np.ones((MASK_H, MASK_W))
    B = np.zeros((MASK_H, MASK_W))
    H = np.full((MASK_H, MASK_W), default_h)
    NZ = np.ones((MASK_H, MASK_W))
    HOLE = np.zeros((MASK_H, MASK_W), bool)
    per = int(sectionsize / MASK_STEP)     # 32 samples per section side
    mfirst = int((0 - GRID_ORIGIN) / MASK_STEP)
    lf = np.arange(per) * MASK_STEP / sectionsize                    # local fractions 0 .. 31/32
    FX, FY = np.meshgrid(lf, lf)
    for (rx, ry), s in sections.items():
        mi, mj = mfirst + rx * per, mfirst + ry * per
        sl = (slice(mj, mj + per), slice(mi, mi + per))
        # texture weights + light: bilinear over the 64x64 mix map, texel k at local fraction k/63
        tx, ty = FX * (SECTTEXSIZE - 1), FY * (SECTTEXSIZE - 1)
        x0 = np.minimum(np.floor(tx).astype(int), SECTTEXSIZE - 2); y0 = np.minimum(np.floor(ty).astype(int), SECTTEXSIZE - 2)
        ax, ay = tx - x0, ty - y0

        def bil(a):
            return (a[y0, x0] * (1 - ax) * (1 - ay) + a[y0, x0 + 1] * ax * (1 - ay) +
                    a[y0 + 1, x0] * (1 - ax) * ay + a[y0 + 1, x0 + 1] * ax * ay)
        gw = np.zeros_like(FX); g2 = np.zeros_like(FX); dw = np.zeros_like(FX)
        for t in range(4):
            name = s.texname[t]
            if name in grass_names:
                wt = bil(s.weights[t])
                gw += wt
                if name == GRASS2_TEXTURE:
                    g2 += wt
            elif name == DIRT_TEXTURE:
                dw += bil(s.weights[t])
        # no grass on dirt paths / worn ground, however much grass weight
        # the splat blend still carries there
        dt = np.clip((dw - DIRT_GRASS_FULL) / (DIRT_GRASS_NONE - DIRT_GRASS_FULL), 0, 1)
        keep = 1.0 - dt * dt * (3 - 2 * dt)
        gw = gw * keep
        g2 = g2 * keep      # B = g2/gw share must not inflate where dirt thins the grass
        light = bil(s.light)
        # heights / normal / colours: the triangle the sample is in
        gx, gy = FX * 16, FY * 16
        qx = np.minimum(np.floor(gx).astype(int), 15); qy = np.minimum(np.floor(gy).astype(int), 15)
        fx, fy = gx - qx, gy - qy
        h = s.heights.astype(np.float64)
        h00, h10, h01, h11 = h[qy, qx], h[qy, qx + 1], h[qy + 1, qx], h[qy + 1, qx + 1]
        dg = np.abs(s.heights[qy, qx] - s.heights[qy + 1, qx + 1]) < np.abs(s.heights[qy, qx + 1] - s.heights[qy + 1, qx])
        hh = tri_interp(h00, h10, h01, h11, fx, fy, dg)
        # gradient of the triangle (per 64-unit quad)
        upper_a = fx >= fy          # diag 00-11: lower-right tri when fx >= fy
        gxa = np.where(upper_a, h10 - h00, h11 - h01); gya = np.where(upper_a, h11 - h10, h01 - h00)
        lower_b = fx + fy <= 1.0
        gxb = np.where(lower_b, h10 - h00, h11 - h01); gyb = np.where(lower_b, h01 - h00, h11 - h10)
        dhx = np.where(dg, gxa, gxb) / 64.0; dhy = np.where(dg, gya, gyb) / 64.0
        nz = 1.0 / np.sqrt(1.0 + dhx * dhx + dhy * dhy)
        if s.colours is not None:
            c = s.colours[:, :, :3].mean(axis=2)
            shade = tri_interp(c[qy, qx], c[qy, qx + 1], c[qy + 1, qx], c[qy + 1, qx + 1], fx, fy, dg)
        else:
            shade = 1.0
        hl = np.zeros_like(FX, bool)
        for vy in range(16):
            for vx in range(16):
                if s.holes[vy >> 1] & (1 << (vx >> 1)) or (getattr(s, "open", None) is not None and s.open[vy, vx]):
                    hl |= (qx == vx) & (qy == vy)
        R[sl] = np.clip(gw, 0, 1)
        B[sl] = np.where(gw > 1e-4, np.clip(g2 / np.maximum(gw, 1e-4), 0, 1), 0)
        G[sl] = np.clip(light * shade, 0, 1)
        H[sl] = hh
        NZ[sl] = nz
        HOLE[sl] = hl

    def smooth01(e0, e1, x):
        t = np.clip((x - e0) / (e1 - e0), 0, 1)
        return t * t * (3 - 2 * t)
    R *= smooth01(SLOPE_NONE, SLOPE_FULL, NZ)
    R *= smooth01(water_z + WATER_MARGIN_NONE, water_z + WATER_MARGIN_FULL, H)
    R[HOLE] = 0

    # ------------------------------------------------------------ CSAddon grass override strokes
    # Grass + / Grass - in the terrain editor: grass decoupled from terrain
    # texture. Applied after slope/water/hole exclusion (explicit strokes
    # still cannot grow grass in water, holes or on cliffs) and before prop
    # exclusion below (nor under buildings). Falloff matches the editor's
    # live preview in glsl/tremor_grass.glsl: full to 55% radius, smooth to 0.
    strokes = []
    strokesrc = None
    if not args.no_strokes:
        if args.strokes:
            candidates = [args.strokes]
        else:
            candidates = [os.path.join(args.data, "data", "grass_strokes.txt"),
                          os.path.join(args.data, "grass_strokes.txt")]
        existing = [c for c in candidates if os.path.isfile(c)]
        if args.strokes and not existing:
            sys.exit("stroke file not found: %s" % args.strokes)
        if existing:
            strokesrc = existing[0]
            if len(existing) > 1:
                with open(existing[0], "rb") as f:
                    a = f.read()
                with open(existing[1], "rb") as f:
                    b = f.read()
                if a != b:
                    print("warning: %s differs from %s - using the editor shadow;"
                          " copy it over the committed file to ship these strokes"
                          % (existing[0], existing[1]))
            with open(strokesrc) as f:
                for ln, line in enumerate(f, 1):
                    line = line.split("#", 1)[0].split()
                    if not line:
                        continue
                    try:
                        mode = line[0].lower()
                        x, y, rad, strength, share = (float(v) for v in line[1:6])
                    except Exception:
                        print("  warning: %s:%d: bad stroke line skipped" % (strokesrc, ln))
                        continue
                    # NaN/inf pass every comparison below and then crash
                    # the slice maths; the editor caps radius at 2048
                    if (mode not in ("add", "remove") or rad <= 0 or rad > 2048
                            or not all(math.isfinite(v) for v in (x, y, rad, strength, share))
                            or abs(x) > 65536 or abs(y) > 65536):
                        print("  warning: %s:%d: bad stroke skipped" % (strokesrc, ln))
                        continue
                    strokes.append((mode, x, y, rad,
                                    min(max(strength, 0.0), 1.0),
                                    min(max(share, 0.0), 1.0)))
    for mode, x, y, rad, strength, share in strokes:
        i0 = max(0, int(np.floor((x - rad - GRID_ORIGIN) / MASK_STEP)))
        i1 = min(MASK_W, int(np.ceil((x + rad - GRID_ORIGIN) / MASK_STEP)) + 1)
        j0 = max(0, int(np.floor((y - rad - GRID_ORIGIN) / MASK_STEP)))
        j1 = min(MASK_H, int(np.ceil((y + rad - GRID_ORIGIN) / MASK_STEP)) + 1)
        if i0 >= i1 or j0 >= j1:
            continue
        d = np.sqrt((X[j0:j1, i0:i1] - x) ** 2 + (Y[j0:j1, i0:i1] - y) ** 2)
        fall = 1.0 - smooth01(0.55, 1.0, d / rad)
        sub = R[j0:j1, i0:i1]
        if mode == "add":
            target = strength * fall
            # explicit add still respects water/holes/steep ground
            target = np.where((H[j0:j1, i0:i1] > water_z + WATER_MARGIN_NONE)
                              & ~HOLE[j0:j1, i0:i1]
                              & (NZ[j0:j1, i0:i1] > SLOPE_NONE), target, 0)
            grown = target > sub
            if grown.any():
                subb = B[j0:j1, i0:i1]
                subb[grown] = (subb[grown] * sub[grown]
                               + share * (target[grown] - sub[grown])) / target[grown]
                sub[grown] = target[grown]
        else:
            sub *= 1.0 - fall * strength
    if strokes:
        print("grass strokes: %d applied from %s" % (len(strokes), strokesrc))

    # ------------------------------------------------------------ buildings, rocks, bridges (BSP set_props)
    props = [(e, "maps/%s.hmp" % args.map) for e in ents[1:]]
    for name in fs.list("area_ents/*/*.ent"):
        d, _ = fs.read(name)
        props += [(e, name) for e in parse_entities(d.decode("latin1"))]
    bspcache = {}
    blocked_total = 0
    for e, src in props:
        model = e.get("model", "")
        if not model.lower().endswith(".bsp"):
            continue
        if model not in bspcache:
            d, _ = fs.read(model)
            if d is None:
                print("  warning: %s (from %s) not found, grass won't avoid it" % (model, src))
                bspcache[model] = None
                continue
            try:
                bspcache[model] = BSP29(d)
            except ValueError as ex:
                print("  warning: %s: %s, grass won't avoid it" % (model, ex))
                bspcache[model] = None
                continue
        b = bspcache[model]
        if b is None:
            continue
        org = np.array(vec(e.get("origin", "0 0 0")))
        if "angles" in e:
            yaw = vec(e["angles"])[1]
        else:
            yaw = float(e.get("angle", 0) or 0)
        cy, sy = np.cos(np.radians(yaw)), np.sin(np.radians(yaw))
        # world-space xy bounds of the rotated model box
        cx = [b.mins[0], b.maxs[0]]; cyy = [b.mins[1], b.maxs[1]]
        wx = [org[0] + x * cy - y * sy for x in cx for y in cyy]
        wy = [org[1] + x * sy + y * cy for x in cx for y in cyy]
        i0 = max(0, int(np.floor((min(wx) - GRID_ORIGIN) / MASK_STEP)) - 1); i1 = min(MASK_W, int(np.ceil((max(wx) - GRID_ORIGIN) / MASK_STEP)) + 2)
        j0 = max(0, int(np.floor((min(wy) - GRID_ORIGIN) / MASK_STEP)) - 1); j1 = min(MASK_H, int(np.ceil((max(wy) - GRID_ORIGIN) / MASK_STEP)) + 2)
        if i0 >= i1 or j0 >= j1:
            continue
        px = X[j0:j1, i0:i1].ravel(); py = Y[j0:j1, i0:i1].ravel(); ph = H[j0:j1, i0:i1].ravel()
        zs = np.concatenate([np.arange(PROP_CLEAR_BELOW, 64.0, 2.0), np.arange(64.0, PROP_CLEAR_ABOVE + 0.1, 8.0)])
        blocked = np.zeros(len(px), bool)
        low = np.zeros(len(px), bool); roof = np.zeros(len(px), bool)
        for dz in zs:
            dx, dy, dzw = px - org[0], py - org[1], ph + dz - org[2]
            lx = dx * cy + dy * sy
            ly = -dx * sy + dy * cy
            pts = np.stack([lx, ly, dzw], axis=1)
            inside = ((lx >= b.mins[0]) & (lx <= b.maxs[0]) & (ly >= b.mins[1]) & (ly <= b.maxs[1]) &
                      (dzw >= b.mins[2]) & (dzw <= b.maxs[2]))
            if inside.any():
                c = np.full(len(px), -1)
                c[inside] = b.contents(pts[inside])
                blocked |= c != -1          # solid, water, slime, lava, sky: no grass
                if 16 <= dz <= 72:
                    low |= c == -2
                elif dz > 72:
                    roof |= c == -2
        # indoors = room to stand, and something solid overhead
        blk = grow_indoors(blocked.reshape(j1 - j0, i1 - i0), (roof & ~low).reshape(j1 - j0, i1 - i0))
        n = int((blk & (R[j0:j1, i0:i1] > 0)).sum())
        R[j0:j1, i0:i1][blk] = 0
        blocked_total += n
        print("  %-22s at %-20s yaw %4g: %d grass samples removed" % (model, e.get("origin", ""), yaw, n))

    mimg = np.zeros((MASK_H, MASK_W, 3), np.uint8)
    mimg[:, :, 0] = np.round(np.clip(R, 0, 1) * 255)
    mimg[:, :, 1] = np.round(np.clip(G, 0, 1) * 255)
    mimg[:, :, 2] = np.round(np.clip(B, 0, 1) * 255)

    outdir = args.out or os.path.join(args.data, "textures")
    os.makedirs(outdir, exist_ok=True)
    hp = os.path.join(outdir, "tremor_grass_height.png")
    mp = os.path.join(outdir, "tremor_grass_mask.png")
    # write both to temp files first, then replace: a crash mid-save
    # must not leave a new height texture beside a stale mask
    Image.fromarray(himg, "RGB").save(hp + ".tmp.png", optimize=True)
    Image.fromarray(mimg, "RGB").save(mp + ".tmp.png", optimize=True)
    os.replace(hp + ".tmp.png", hp)
    os.replace(mp + ".tmp.png", mp)
    area = (R > 0.5).sum() * MASK_STEP * MASK_STEP
    print("grassy area: %.1f million square units (%.0f%% of the terrain)" % (area / 1e6, 100.0 * area / (len(sections) * sectionsize ** 2)))
    print("wrote", hp)
    print("wrote", mp)

    if args.preview:
        js = [mfirst + s[1] * per for s in sections]; is_ = [mfirst + s[0] * per for s in sections]
        j0, j1, i0, i1 = min(js), max(js) + per, min(is_), max(is_) + per
        crop = mimg[j0:j1, i0:i1].copy()
        prev = np.zeros(crop.shape, np.uint8)
        prev[:, :, 1] = crop[:, :, 0]
        prev[:, :, 0] = (H[j0:j1, i0:i1] < water_z) * 90
        prev[:, :, 2] = (H[j0:j1, i0:i1] < water_z) * 160
        Image.fromarray(prev[::-1], "RGB").save(args.preview)     # north up
        print("wrote", args.preview)


if __name__ == "__main__":
    main()
