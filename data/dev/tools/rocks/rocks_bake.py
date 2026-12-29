#!/usr/bin/env python3
"""
Tremor RPG ground clutter: bakes the mask the rock/pebble shader reads.

    textures/tremor_rocks_mask.png     where stones and gravel lie, how lit the ground is, sand vs soil

The heights come from textures/tremor_grass_height.png, which grass_bake.py makes (the rocks share it).
So after editing the terrain of maps/world.hmp (heights, texture painting, holes) or adding / moving a
set_prop building, run BOTH bakes, then restart the game:

    cd data/dev/tools/grass
    python grass_bake.py
    cd ../rocks
    python rocks_bake.py

Needs Python 3 with numpy and Pillow, and grass_bake.py next door (../grass): the terrain and BSP readers
are shared, so both masks always agree with the terrain the same way.

Mask layout (must match glsl/tremor_rocks.glsl), 3072 x 2048, texel (i, j) = world (-32768 + 32 i, -32768 + 32 j):
    R = how many stones 0..1 (from the terrain textures in ROCK_TEXTURES, far fewer where the ground is also
        painted grass, none on steep slopes, water, holes or in buildings; a small boost where barren ground
        meets grass)
    G = ground brightness (the terrain's own light level and painted shading; the same as the grass mask's G)
    B = stone colour 0..1: 0 grey (soil), 0.5 warm brown (red rock), 1 pale (sand); the average of STONE_HUE
        over the stony textures there
"""

import os, sys, argparse
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "grass"))
import grass_bake as gb      # noqa: E402  (DataFS, parse_entities, load_sections, BSP29, tri_interp, layout)

# ---------------------------------------------------------------- what gets stones
# terrain texture name -> how many stones it gets (0..1). Names not listed get none.
ROCK_TEXTURES = {
    "dirt":   1.00,
    "cliff":  1.00,     # flat ground painted with rock: rocky
    "cliff2": 0.95,
    "sand":   0.55,     # beaches and dunes: scattered pebbles, not a stony field
    "sand3":  0.55,
    "tr_duskmud": 0.55, "tr_duskrock": 0.95, "tr_duskroad": 0.40,     # the Duskmarch (terrain/dusk_paint.py)
}
# stone colour (B of the mask): 0 = grey stones (soil), 0.5 = warm brown stones (red / orange rock),
# 1 = pale sandy stones. Names not listed count as 0.
STONE_HUE = {
    "sand":   1.0,
    "sand3":  1.0,
    "cliff":  0.5,
    "cliff2": 0.5,
}
EDGE_BOOST = 0.08        # a few extra stones where barren ground meets grass (was 0.35 until 2026-12-07)
EDGE_RADIUS = 1          # in mask texels (32 units): how far the edge boost spreads (was 2)
# fewer stones on grassy ground: the stone amount is multiplied by 1 - GRASS_CUT * smoothstep(GRASS_CUT_FROM,
# GRASS_CUT_FULL, how much of the ground is painted grass). Mostly-grass ground keeps 1 - GRASS_CUT of its stones.
GRASS_CUT = 0.9
GRASS_CUT_FROM, GRASS_CUT_FULL = 0.15, 0.6
SLOPE_FULL, SLOPE_NONE = 0.74, 0.55     # surface normal z: full stones above SLOPE_FULL, none below SLOPE_NONE
WATER_MARGIN_NONE, WATER_MARGIN_FULL = 0.5, 3.0   # height above the water: none below +0.5, full from +3
PROP_CLEAR_BELOW, PROP_CLEAR_ABOVE = -4.0, 1024.0 # none where a BSP prop is solid between these heights above the
                                                  # ground (the same as grass_bake.py: floors flush with the terrain,
                                                  # tall halls like the town1 tavern)


def smooth01(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def spread(a, r):
    """max over a (2r+1)^2 square, edges clamped"""
    out = a.copy()
    p = np.pad(a, r, mode="edge")
    n0, n1 = a.shape
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            out = np.maximum(out, p[r + dy:r + dy + n0, r + dx:r + dx + n1])
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", default=os.path.normpath(os.path.join(HERE, "..", "..", "..")), help="the game's data folder")
    ap.add_argument("--map", default="world")
    ap.add_argument("--out", default=None, help="output folder (default: <data>/textures)")
    ap.add_argument("--preview", default=None, help="also write a small preview png of the stone mask here")
    args = ap.parse_args()

    MASK_W, MASK_H, MASK_STEP, GRID_ORIGIN = gb.MASK_W, gb.MASK_H, gb.MASK_STEP, gb.GRID_ORIGIN
    SECTTEXSIZE = gb.SECTTEXSIZE

    fs = gb.DataFS(args.data)
    hmp, where = fs.read("maps/%s.hmp" % args.map)
    if hmp is None:
        sys.exit("maps/%s.hmp not found (data folder: %s)" % (args.map, args.data))
    print("map: maps/%s.hmp (%s)" % (args.map, where))
    ents = gb.parse_entities(hmp.decode("latin1"))
    ws = ents[0]
    sectionsize = float(ws.get("_segmentsize", 1024))
    if sectionsize != 1024:
        sys.exit("_segmentsize is %g, the rock shader assumes 1024" % sectionsize)
    water_z = float(ws.get("_defaultwaterheight", 4))
    default_h = float(ws.get("_defaultgroundheight", 0))

    sections, blocknames = gb.load_sections(fs, args.map, sectionsize)
    print("terrain: %d sections in %d block files" % (len(sections), len(blocknames)))
    alltex = sorted({t for s in sections.values() for t in s.texname if t})
    print("terrain textures:", ", ".join(alltex))
    rock = {k.lower(): v for k, v in ROCK_TEXTURES.items()}
    hue = {k.lower(): v for k, v in STONE_HUE.items()}
    found = [t for t in alltex if t in rock]
    if not found:
        sys.exit("none of the stony textures %s are used by the terrain" % (sorted(rock),))
    print("stones lie on:", ", ".join("%s (%g)" % (t, rock[t]) for t in found))
    grassnames = {g.lower() for g in gb.GRASS_TEXTURES}

    X, Y = np.meshgrid(GRID_ORIGIN + MASK_STEP * np.arange(MASK_W), GRID_ORIGIN + MASK_STEP * np.arange(MASK_H))
    R = np.zeros((MASK_H, MASK_W))
    GRASS = np.zeros((MASK_H, MASK_W))
    G = np.ones((MASK_H, MASK_W))
    B = np.zeros((MASK_H, MASK_W))
    STONY = np.zeros((MASK_H, MASK_W))        # weight of the stony textures, before the multipliers
    H = np.full((MASK_H, MASK_W), default_h)
    NZ = np.ones((MASK_H, MASK_W))
    HOLE = np.zeros((MASK_H, MASK_W), bool)
    TERR = np.zeros((MASK_H, MASK_W), bool)     # samples on the terrain at all
    per = int(sectionsize / MASK_STEP)
    mfirst = int((0 - GRID_ORIGIN) / MASK_STEP)
    lf = np.arange(per) * MASK_STEP / sectionsize
    FX, FY = np.meshgrid(lf, lf)
    for (rx, ry), s in sections.items():
        mi, mj = mfirst + rx * per, mfirst + ry * per
        if mi < 0 or mj < 0 or mi + per > MASK_W or mj + per > MASK_H:
            sys.exit("section %d %d is outside the area the mask covers (+-32768)" % (rx, ry))
        sl = (slice(mj, mj + per), slice(mi, mi + per))
        # the same sampling as grass_bake.py
        tx, ty = FX * (SECTTEXSIZE - 1), FY * (SECTTEXSIZE - 1)
        x0 = np.minimum(np.floor(tx).astype(int), SECTTEXSIZE - 2); y0 = np.minimum(np.floor(ty).astype(int), SECTTEXSIZE - 2)
        ax, ay = tx - x0, ty - y0

        def bil(a):
            return (a[y0, x0] * (1 - ax) * (1 - ay) + a[y0, x0 + 1] * ax * (1 - ay) +
                    a[y0 + 1, x0] * (1 - ax) * ay + a[y0 + 1, x0 + 1] * ax * ay)
        rw = np.zeros_like(FX); sw = np.zeros_like(FX); bw = np.zeros_like(FX); gw = np.zeros_like(FX)
        for t in range(4):
            name = s.texname[t]
            wt = np.clip(bil(s.weights[t]), 0, 1)
            if name in rock:
                rw += wt * rock[name]
                bw += wt
                sw += wt * hue.get(name, 0.0)
            if name in grassnames:
                gw += wt
        light = bil(s.light)
        gx, gy = FX * 16, FY * 16
        qx = np.minimum(np.floor(gx).astype(int), 15); qy = np.minimum(np.floor(gy).astype(int), 15)
        fx, fy = gx - qx, gy - qy
        h = s.heights.astype(np.float64)
        h00, h10, h01, h11 = h[qy, qx], h[qy, qx + 1], h[qy + 1, qx], h[qy + 1, qx + 1]
        dg = np.abs(s.heights[qy, qx] - s.heights[qy + 1, qx + 1]) < np.abs(s.heights[qy, qx + 1] - s.heights[qy + 1, qx])
        hh = gb.tri_interp(h00, h10, h01, h11, fx, fy, dg)
        upper_a = fx >= fy
        gxa = np.where(upper_a, h10 - h00, h11 - h01); gya = np.where(upper_a, h11 - h10, h01 - h00)
        lower_b = fx + fy <= 1.0
        gxb = np.where(lower_b, h10 - h00, h11 - h01); gyb = np.where(lower_b, h01 - h00, h11 - h10)
        dhx = np.where(dg, gxa, gxb) / 64.0; dhy = np.where(dg, gya, gyb) / 64.0
        nz = 1.0 / np.sqrt(1.0 + dhx * dhx + dhy * dhy)
        if s.colours is not None:
            c = s.colours[:, :, :3].mean(axis=2)
            shade = gb.tri_interp(c[qy, qx], c[qy, qx + 1], c[qy + 1, qx], c[qy + 1, qx + 1], fx, fy, dg)
        else:
            shade = 1.0
        hl = np.zeros_like(FX, bool)
        for vy in range(16):
            for vx in range(16):
                if s.holes[vy >> 1] & (1 << (vx >> 1)):
                    hl |= (qx == vx) & (qy == vy)
        R[sl] = np.clip(rw, 0, 1)
        GRASS[sl] = np.clip(gw, 0, 1)
        B[sl] = np.where(bw > 1e-4, np.clip(sw / np.maximum(bw, 1e-4), 0, 1), 0)
        STONY[sl] = bw
        G[sl] = np.clip(light * shade, 0, 1)
        H[sl] = hh
        NZ[sl] = nz
        HOLE[sl] = hl
        TERR[sl] = True

    # stones spill a little way into the grass along the edges of barren ground (the grass hides most of them)
    barren = (R > 0.3).astype(np.float64)
    near = spread(barren, EDGE_RADIUS)
    R = np.maximum(R, near * EDGE_BOOST * (GRASS > 0.3))
    # the stone colour spreads with them, so edge stones match the ground they came from
    Bs = np.where(R > 0, B, 0)
    B = np.where((STONY <= 1e-4) & (near > 0), spread(Bs, EDGE_RADIUS), B)

    R *= 1.0 - GRASS_CUT * smooth01(GRASS_CUT_FROM, GRASS_CUT_FULL, GRASS)
    R *= smooth01(SLOPE_NONE, SLOPE_FULL, NZ)
    R *= smooth01(water_z + WATER_MARGIN_NONE, water_z + WATER_MARGIN_FULL, H)
    R[HOLE] = 0
    R[~TERR] = 0

    # ------------------------------------------------------------ buildings, rocks, bridges (BSP set_props)
    # (the same test as grass_bake.py)
    props = [(e, "maps/%s.hmp" % args.map) for e in ents[1:]]
    for name in fs.list("area_ents/*/*.ent"):
        d, _ = fs.read(name)
        props += [(e, name) for e in gb.parse_entities(d.decode("latin1"))]
    bspcache = {}
    for e, src in props:
        model = e.get("model", "")
        if not model.lower().endswith(".bsp"):
            continue
        if model not in bspcache:
            d, _ = fs.read(model)
            if d is None:
                print("  warning: %s (from %s) not found, stones won't avoid it" % (model, src))
                bspcache[model] = None
                continue
            bspcache[model] = gb.BSP29(d)
        b = bspcache[model]
        if b is None:
            continue
        org = np.array(gb.vec(e.get("origin", "0 0 0")))
        if "angles" in e:
            yaw = gb.vec(e["angles"])[1]
        else:
            yaw = float(e.get("angle", 0) or 0)
        cy, sy = np.cos(np.radians(yaw)), np.sin(np.radians(yaw))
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
                blocked |= c != -1
                if 16 <= dz <= 72:
                    low |= c == -2
                elif dz > 72:
                    roof |= c == -2
        # indoors = room to stand, and something solid overhead
        blk = gb.grow_indoors(blocked.reshape(j1 - j0, i1 - i0), (roof & ~low).reshape(j1 - j0, i1 - i0))
        n = int((blk & (R[j0:j1, i0:i1] > 0)).sum())
        R[j0:j1, i0:i1][blk] = 0
        if n:
            print("  %-22s at %-20s yaw %4g: %d stone samples removed" % (model, e.get("origin", ""), yaw, n))

    mimg = np.zeros((MASK_H, MASK_W, 3), np.uint8)
    mimg[:, :, 0] = np.round(np.clip(R, 0, 1) * 255)
    mimg[:, :, 1] = np.round(np.clip(G, 0, 1) * 255)
    mimg[:, :, 2] = np.round(np.clip(B, 0, 1) * 255)

    outdir = args.out or os.path.join(args.data, "textures")
    os.makedirs(outdir, exist_ok=True)
    mp = os.path.join(outdir, "tremor_rocks_mask.png")
    Image.fromarray(mimg, "RGB").save(mp, optimize=True)
    area = (R > 0.3).sum() * MASK_STEP * MASK_STEP
    print("stony area: %.1f million square units (%.0f%% of the terrain)" % (area / 1e6, 100.0 * area / (len(sections) * sectionsize ** 2)))
    print("wrote", mp)

    if args.preview:
        js = [mfirst + k[1] * per for k in sections]; is_ = [mfirst + k[0] * per for k in sections]
        j0, j1, i0, i1 = min(js), max(js) + per, min(is_), max(is_) + per
        prev = np.zeros((j1 - j0, i1 - i0, 3), np.uint8)
        r = mimg[j0:j1, i0:i1, 0].astype(int); b = mimg[j0:j1, i0:i1, 2].astype(int)
        wet = H[j0:j1, i0:i1] < water_z
        prev[:, :, 0] = np.clip(r * (155 + b * 100 // 255) // 255 + wet * 20, 0, 255)
        prev[:, :, 1] = np.clip(r * (120 + b * 80 // 255) // 255 + (GRASS[j0:j1, i0:i1] * 70).astype(int), 0, 255)
        prev[:, :, 2] = np.clip(r * 90 // 255 + wet * 150, 0, 255)
        Image.fromarray(prev[::-1], "RGB").save(args.preview)     # north up
        print("wrote", args.preview)


if __name__ == "__main__":
    main()
