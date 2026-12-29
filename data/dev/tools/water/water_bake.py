#!/usr/bin/env python3
"""
Tremor RPG water: bakes the shoreline texture the high quality water shader reads (Water Detail = High).

    textures/tremor_water_shore.png    distance from every point of the water plane to the nearest shore

Run it again whenever the terrain of maps/world.hmp is edited (heights, holes, new sections),
then restart the game (or vid_reload). Run grass_bake.py too: the water shader also reads its height texture.

    cd data/dev/tools/water
    python water_bake.py

Needs Python 3 with numpy, Pillow and scipy (pip install numpy pillow scipy).
It uses the terrain reader of ../grass/grass_bake.py, so keep both folders.

Texture layout (must match the SHORE_* defines in glsl/tremor_water.glsl):
    SHORE_W x SHORE_H texels, texel (i, j) = world point (SHORE_ORIGIN_X + 32 i, SHORE_ORIGIN_Y + 32 j)
    R = G = B = signed horizontal distance to the waterline, in units:  value = distance / 2 + 32
            > 0 in the water (up to 446 units, further is clamped), < 0 on land (down to -64)
    Outside the texture the shader sees the edge texels, which are all open water (no foam).
"""

import os, sys, argparse
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "grass"))
import grass_bake as gb   # DataFS, parse_entities, load_sections (the engine's terrain format)

try:
    from scipy.ndimage import distance_transform_edt
except ImportError:
    sys.exit("this tool needs scipy:  pip install scipy")

# ---------------------------------------------------------------- layout (keep in sync with the GLSL)
SHORE_ORIGIN_X, SHORE_ORIGIN_Y = -32768.0, -28672.0    # whole world (2026-12-25)
SHORE_W, SHORE_H = 3072, 1920      # to x 65536 since the Duskmarch (2026-12-28)
SHORE_STEP = 32.0
SHORE_MIN, SHORE_MAX = -64.0, 446.0     # distance range stored (2 units per step, 0 = 32)
FINE = 2                                # samples per texel side used to find the waterline (16 units apart)
SECT = 1024.0                           # section size
QUAD = 64.0                             # terrain quad size (16 per section)


def section_samples(s, n):
    """terrain heights of section s at n x n points (spacing 1024/n, starting at the section's corner),
    using the engine's triangle split (same rule as grass_bake.py / tremor_grass.glsl)"""
    h = s.heights.astype(np.float64)                       # [y][x], 17 x 17
    d1 = np.abs(s.heights[:-1, :-1] - s.heights[1:, 1:])   # float32 like the engine
    d2 = np.abs(s.heights[:-1, 1:] - s.heights[1:, :-1])
    diag = d1 < d2                                         # [qy][qx] split 00-11
    u = np.arange(n) * (SECT / n) / QUAD                   # quad coordinates 0 .. <16
    qi = np.floor(u).astype(np.int64)
    f = u - qi
    QX, QY = np.meshgrid(qi, qi)
    FX, FY = np.meshgrid(f, f)
    return gb.tri_interp(h[QY, QX], h[QY, QX + 1], h[QY + 1, QX], h[QY + 1, QX + 1], FX, FY, diag[QY, QX])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", default=os.path.normpath(os.path.join(HERE, "..", "..", "..")), help="the game's data folder")
    ap.add_argument("--map", default="world")
    ap.add_argument("--out", default=None, help="output folder (default: <data>/textures)")
    ap.add_argument("--preview", default=None, help="also write a small preview png here")
    args = ap.parse_args()

    fs = gb.DataFS(args.data)
    hmp, where = fs.read("maps/%s.hmp" % args.map)
    if hmp is None:
        sys.exit("maps/%s.hmp not found (data folder: %s)" % (args.map, args.data))
    print("map: maps/%s.hmp (%s)" % (args.map, where))
    ws = gb.parse_entities(hmp.decode("latin1"))[0]
    if float(ws.get("_segmentsize", 1024)) != SECT:
        sys.exit("_segmentsize is not 1024, the water shader assumes 1024")
    water_z = float(ws.get("_defaultwaterheight", 4))
    default_h = float(ws.get("_defaultgroundheight", 0))
    if water_z != 4.0:
        print("WARNING: _defaultwaterheight is %g; change WATER_PLANE_Z in cl_water.qc to match" % water_z)

    sections, blocknames = gb.load_sections(fs, args.map, SECT)
    print("terrain: %d sections in %d block files" % (len(sections), len(blocknames)))

    # fine height grid over the whole texture area; missing sections are flat default ground (under water)
    step = SHORE_STEP / FINE
    nx, ny = SHORE_W * FINE, SHORE_H * FINE
    per = int(SECT / step)                                  # fine samples per section side
    hgt = np.full((ny, nx), default_h, np.float32)          # [j][i]
    for (rx, ry), s in sections.items():
        x0, y0 = rx * SECT, ry * SECT
        fi = (x0 - SHORE_ORIGIN_X) / step
        fj = (y0 - SHORE_ORIGIN_Y) / step
        if fi != int(fi) or fj != int(fj):
            sys.exit("SHORE_ORIGIN must be a multiple of %g" % step)
        fi, fj = int(fi), int(fj)
        # keep at least one texel of open water around the terrain, so the clamped edge has no shore
        if fi < FINE or fj < FINE or fi + per > nx - FINE or fj + per > ny - FINE:
            sys.exit("section %d %d (world %g %g) is outside the shore texture; move SHORE_ORIGIN / grow SHORE_W, "
                     "SHORE_H here and in glsl/tremor_water.glsl" % (rx, ry, x0, y0))
        hgt[fj:fj + per, fi:fi + per] = section_samples(s, per)

    wet = hgt < water_z
    print("water: %.1f%% of the area" % (100.0 * wet.mean()))
    # distance (in samples) from each wet sample to the nearest dry one and the other way round;
    # the waterline lies between the two, so take half a sample off
    dwet = distance_transform_edt(wet)
    ddry = distance_transform_edt(~wet)
    sd = np.where(wet, dwet - 0.5, -(ddry - 0.5)) * step
    del dwet, ddry

    sd = sd[::FINE, ::FINE]                                  # the texel points themselves
    assert sd.shape == (SHORE_H, SHORE_W)
    v = np.clip(np.round(np.clip(sd, SHORE_MIN, SHORE_MAX) / 2.0 + 32.0), 0, 255).astype(np.uint8)
    border = np.concatenate([v[0], v[-1], v[:, 0], v[:, -1]])
    if border.min() != 255:
        sys.exit("the edge of the shore texture isn't open water; grow the texture area")

    outdir = args.out or os.path.join(args.data, "textures")
    os.makedirs(outdir, exist_ok=True)
    out = os.path.join(outdir, "tremor_water_shore.png")
    Image.fromarray(np.dstack([v, v, v]), "RGB").save(out, optimize=True)
    print("wrote %s (%d x %d)" % (out, SHORE_W, SHORE_H))

    if args.preview:
        # flipped so north is up; blue = water by distance from shore, brown = land
        p = np.zeros((SHORE_H, SHORE_W, 3), np.uint8)
        t = np.clip(sd / 200.0, 0, 1)
        p[..., 0] = np.where(sd > 0, 40 + 200 * (1 - t), 110)
        p[..., 1] = np.where(sd > 0, 90 + 160 * (1 - t), 85)
        p[..., 2] = np.where(sd > 0, 255, 60)
        Image.fromarray(p[::-1]).resize((SHORE_W // 2, SHORE_H // 2)).save(args.preview)
        print("wrote", args.preview)


if __name__ == "__main__":
    main()
