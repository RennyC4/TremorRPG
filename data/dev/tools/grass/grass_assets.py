#!/usr/bin/env python3
"""
Tremor RPG ground clutter: builds the grass field model and the blade texture.

    models/tremor_grass.iqm             the field of grass tufts that cl_grass.qc draws around the camera
    models/tremor_grass_far.iqm         the far ring (GRASS_RADIUS .. FAR_RADIUS), every other tuft only;
                                        only drawn when tremor_grass_distance is above GRASS_RADIUS
    textures/tremor_grass_blades.png    an atlas of ATLAS_COLS x ATLAS_ROWS grass clumps, CELL pixels each
                                        (alpha tested); see VARIANTS

Only needs running again to change the look of the tufts (size, spacing, blades). Terrain edits need
grass_bake.py instead. Python 3 with numpy and Pillow.

The field is a repeating pattern: one GRASS_TILE x GRASS_TILE tile of jittered tufts, repeated out to
GRASS_RADIUS around a GRASS_TILE square. cl_grass.qc moves it in steps of GRASS_TILE, so every tuft keeps
its place in the world. The vertex shader (glsl/tremor_grass.glsl) puts each tuft on the terrain, hides
the ones that aren't on grass, and shrinks them into the ground towards the edge of the draw distance.

Every tuft uses one clump of the atlas (its variant), with that variant's width and height. The variant is
picked with its own random numbers (VARIANT_SEED), so the tufts' positions, turns and sizes are the same as
before variants existed (2026-12-07); only the clump drawn on them changed.

Vertex data (the shader depends on this):
    position   tuft anchor + blade offset (x y), height above the ground (z); model units, 1/16 steps
    colour     r g = tuft anchor x y (model units), b = 0 at the blade's foot .. 1 at its tip, a = random 0..1
    texcoord   into tremor_grass_blades.png (the tuft's clump)
"""

import os, struct, math, argparse
import numpy as np
from PIL import Image, ImageDraw

GRASS_TILE = 256          # pattern size; must match GRASS_TILE in cl_grass.qc
GRASS_RADIUS = 1280       # the near field's reach; must match GRASS_NEARDIST in tremor_grass.glsl and cl_grass.qc
FAR_RADIUS = 4096         # the far ring's reach = furthest a tuft can be drawn; must match GRASS_MAXDIST in
                          # tremor_grass.glsl and GRASS_FARDIST in cl_grass.qc (and the Settings slider's max)
FAR_EVERY = 2             # the far ring keeps the tufts in every FAR_EVERY-th row and column of the tile
                          # (1/4 of them); the shader picks the same ones (grass_lodkeep in tremor_grass.glsl)
TUFTS_PER_SIDE = 10       # 10 x 10 tufts per tile (one per ~25.6 units)
TUFT_WIDTH = 30.0         # width of each crossed quad (times the variant's width)
TUFT_HEIGHT = 24.0        # height of a tuft at scale 1 (times the variant's height; the shader varies it 0.65 .. 1.35)
QUADS_PER_TUFT = 3
SINK = 1.5                # quad foot this far below the ground so no gap shows on slopes
SEED = 4242               # tuft positions / turns / sizes (don't change: the field would move)
VARIANT_SEED = 4243       # which clump each tuft uses

# ---- blade texture atlas ----
CELL = 512                # pixels per clump (was 128 before 2026-12-07)
ATLAS_COLS = 4
ATLAS_ROWS = 2            # 4 x 2 cells of 512 = 2048 x 1024 (cl_grass.qc already requires gl_max_size >= 2048)
PAD = 12                  # empty border inside each cell, so mip levels don't mix neighbouring clumps
SUPERSAMPLE = 4           # clumps are drawn this much bigger and scaled down (smooth edges)

# The clumps. weight = share of tufts using it; w / h = tuft width / height multipliers.
#   kind     how the blades are drawn (see draw_clump)
#   bright   average brightness of the clump's visible texels (the shader doubles it, so ~0.5 = neutral)
VARIANTS = [
    dict(name="classic",  weight=0.20, w=1.00, h=1.00, kind="classic", bright=0.53),
    dict(name="sparse",   weight=0.15, w=1.00, h=1.05, kind="sparse",  bright=0.52),
    dict(name="tall",     weight=0.12, w=0.85, h=1.30, kind="tall",    bright=0.53),
    dict(name="turf",     weight=0.16, w=1.10, h=0.60, kind="turf",    bright=0.50),
    dict(name="broad",    weight=0.10, w=1.00, h=0.95, kind="broad",   bright=0.50),
    dict(name="seeds",    weight=0.07, w=0.80, h=1.35, kind="seeds",   bright=0.58),
    dict(name="arching",  weight=0.12, w=1.25, h=0.85, kind="arching", bright=0.52),
    dict(name="dry",      weight=0.08, w=1.00, h=0.95, kind="dry",     bright=0.60),
]
assert len(VARIANTS) == ATLAS_COLS * ATLAS_ROWS
assert abs(sum(v["weight"] for v in VARIANTS) - 1.0) < 1e-9

GREEN = (1.0, 1.0, 0.93)    # blade colour before the shader's tint (roughly grey: the tint gives the hue)
STRAW = (1.0, 0.92, 0.66)   # dry blades and seed heads: yellower after tinting


def q16(v):
    """quantise to 1/16 unit so (snapped origin + vertex) is exact in float: tufts never shift when the field moves"""
    return np.round(np.asarray(v, np.float64) * 16.0) / 16.0


def share_out(n, rng):
    """n variant numbers in VARIANTS' proportions (largest remainder, so the counts are exact), shuffled"""
    w = np.array([v["weight"] for v in VARIANTS]) * n
    counts = np.floor(w).astype(int)
    for k in np.argsort(-(w - counts), kind="stable")[: n - counts.sum()]:
        counts[k] += 1
    out = np.repeat(np.arange(len(VARIANTS)), counts)
    rng.shuffle(out)
    return list(out)


def tile_variants():
    """which clump each tuft of the tile uses, {(i, j): variant}. The tufts the far ring keeps get their own
    exact share of every clump, and so do the rest, so both the near field and the far ring have the mix."""
    vrng = np.random.default_rng(VARIANT_SEED)
    kept = [(i, j) for j in range(TUFTS_PER_SIDE) for i in range(TUFTS_PER_SIDE)
            if i % FAR_EVERY == 0 and j % FAR_EVERY == 0]
    rest = [(i, j) for j in range(TUFTS_PER_SIDE) for i in range(TUFTS_PER_SIDE)
            if not (i % FAR_EVERY == 0 and j % FAR_EVERY == 0)]
    out = dict(zip(kept, share_out(len(kept), vrng)))
    out.update(zip(rest, share_out(len(rest), vrng)))
    return out


def build_field(rmin=-1.0, rmax=GRASS_RADIUS, every=1):
    """tufts whose distance from the camera's GRASS_TILE square is in (rmin, rmax], only those in every
    every-th row and column of the tile. The tile itself is always the same (same random numbers), so the
    near field and the far ring share their tufts exactly and never overlap."""
    rng = np.random.default_rng(SEED)
    variants = tile_variants()
    cell = GRASS_TILE / TUFTS_PER_SIDE
    # one tile of tufts
    tile = []
    for j in range(TUFTS_PER_SIDE):
        for i in range(TUFTS_PER_SIDE):
            x = (i + 0.5 + rng.uniform(-0.42, 0.42)) * cell
            y = (j + 0.5 + rng.uniform(-0.42, 0.42)) * cell
            rot = rng.uniform(0, math.pi)
            rnd = rng.uniform(0, 1)
            rng.integers(0, 2)          # was the 2-clump choice; still drawn so the numbers after it don't change
            wsc = rng.uniform(0.85, 1.15)
            lean = rng.uniform(0, 2 * math.pi)
            var = int(variants[(i, j)])
            t = (x, y, rot, rnd, var, wsc, lean)
            if i % every == 0 and j % every == 0:   # tested after the random numbers, so the tile stays the same
                tile.append(t)
    # repeat it over every tile that can hold a tuft within rmax of a camera in [0,TILE)^2
    n = int(math.ceil(rmax / GRASS_TILE)) + 1
    tufts = []
    for ty in range(-n, n + 1):
        for tx in range(-n, n + 1):
            for (x, y, rot, rnd, var, wsc, lean) in tile:
                ax, ay = tx * GRASS_TILE + x, ty * GRASS_TILE + y
                dx = max(0.0 - ax, 0.0, ax - GRASS_TILE)
                dy = max(0.0 - ay, 0.0, ay - GRASS_TILE)
                d2 = dx * dx + dy * dy
                if d2 <= rmax * rmax and (rmin < 0 or d2 > rmin * rmin):
                    tufts.append((ax, ay, rot, rnd, var, wsc, lean))
    return tufts


def cell_uv(var):
    """texture coordinates of a clump's drawable area: (left, right, top, bottom)"""
    aw, ah = CELL * ATLAS_COLS, CELL * ATLAS_ROWS
    col, row = var % ATLAS_COLS, var // ATLAS_COLS
    return ((col * CELL + PAD) / aw, ((col + 1) * CELL - PAD) / aw,
            (row * CELL + PAD) / ah, ((row + 1) * CELL - PAD) / ah)


def build_mesh(tufts):
    pos, tc, col, tris = [], [], [], []
    for (ax, ay, rot, rnd, var, wsc, lean) in tufts:
        a = q16([ax, ay])
        v = VARIANTS[var]
        ul, ur, vt, vb = cell_uv(var)
        hgt = TUFT_HEIGHT * v["h"]
        half = TUFT_WIDTH * wsc * v["w"] * 0.5
        lx, ly = math.cos(lean) * 1.5 * v["h"], math.sin(lean) * 1.5 * v["h"]   # a slight baked lean of the tips
        for k in range(QUADS_PER_TUFT):
            ang = rot + k * math.pi / QUADS_PER_TUFT
            dx, dy = math.cos(ang) * half, math.sin(ang) * half
            base = len(pos)
            corners = [(-dx, -dy, -SINK, 0.0, ul, vb),
                       (+dx, +dy, -SINK, 0.0, ur, vb),
                       (+dx + lx, +dy + ly, hgt, 1.0, ur, vt),
                       (-dx + lx, -dy + ly, hgt, 1.0, ul, vt)]
            for (ox, oy, z, h, s, t) in corners:
                p = q16([a[0] + ox, a[1] + oy, z])
                pos.append(p)
                tc.append((s, t))
                col.append((a[0], a[1], h, rnd))
            tris.append((base, base + 1, base + 2))
            tris.append((base, base + 2, base + 3))
    return (np.array(pos, np.float32), np.array(tc, np.float32), np.array(col, np.float32),
            np.array(tris, np.uint32))


def write_iqm(path, pos, tc, col, tris, material="tremor_grass", maxverts=48000):
    """static IQM v2 (no joints), split into meshes of <= maxverts vertices (16-bit index builds).
    Two extra unindexed vertices at z = +-16384 make the model's bounding box tall, so the engine
    never frustum-culls the field (the shader moves every vertex to the terrain height)."""
    nv = len(pos)
    vpt = 12                                    # verts per tuft
    assert nv % vpt == 0
    meshes = []
    start = 0
    while start < nv:
        end = min(nv, start + (maxverts // vpt) * vpt)
        meshes.append((start, end))
        start = end
    extra = np.array([[0, 0, -16384], [0, 0, 16384]], np.float32)
    pos = np.concatenate([pos, extra])
    tc = np.concatenate([tc, np.zeros((2, 2), np.float32)])
    col = np.concatenate([col, np.zeros((2, 4), np.float32)])
    nrm = np.tile(np.array([[0, 0, 1]], np.float32), (len(pos), 1))
    tan = np.tile(np.array([[1, 0, 0, 1]], np.float32), (len(pos), 1))
    s, e = meshes[-1]
    meshes[-1] = (s, e + 2)                     # the bounds vertices belong to the last mesh, no triangles use them

    text = b"\0" + b"grass\0" + material.encode() + b"\0"
    name_ofs, mat_ofs = 1, 1 + len(b"grass\0")
    hdr_size = 16 + 27 * 4
    ofs_text = hdr_size
    ofs_meshes = ofs_text + len(text)
    ofs_meshes = (ofs_meshes + 3) & ~3
    mesh_blob = b""
    for (s, e) in meshes:
        t0 = int(np.searchsorted(tris[:, 0], s))
        t1 = int(np.searchsorted(tris[:, 0], min(e, nv)))
        mesh_blob += struct.pack("<6I", name_ofs, mat_ofs, s, e - s, t0, t1 - t0)
    ofs_va = ofs_meshes + len(mesh_blob)
    arrays = [(0, 7, 3, pos), (1, 7, 2, tc), (2, 7, 3, nrm), (3, 7, 4, tan), (6, 7, 4, col)]  # type, IQM_FLOAT, size
    va_blob = b""
    data_blob = b""
    data_ofs = ofs_va + 20 * len(arrays)
    for (typ, fmt, size, arr) in arrays:
        va_blob += struct.pack("<5I", typ, 0, fmt, size, data_ofs + len(data_blob))
        data_blob += np.ascontiguousarray(arr, "<f4").tobytes()
    ofs_tris = data_ofs + len(data_blob)
    tri_blob = np.ascontiguousarray(tris, "<u4").tobytes()
    filesize = ofs_tris + len(tri_blob)
    hdr = b"INTERQUAKEMODEL\0" + struct.pack("<27I",
        2, filesize, 0,
        len(text), ofs_text,
        len(meshes), ofs_meshes,
        len(arrays), len(pos), ofs_va,
        len(tris), ofs_tris, 0,
        0, 0,  0, 0,  0, 0,
        0, 0, 0, 0,
        0, 0,  0, 0)
    pad = b"\0" * (ofs_meshes - (ofs_text + len(text)))
    blob = hdr + text + pad + mesh_blob + va_blob + data_blob + tri_blob
    assert len(blob) == filesize
    with open(path, "wb") as f:
        f.write(blob)
    return meshes


# ---------------------------------------------------------------------------------------------------------------
# blade texture

def blade_curve(x0, y0, length, ang0, curl, steps):
    """centre line of a blade from its foot (x0, y0), y down. The angle from straight up starts at ang0 and
    turns by curl towards the tip (more of it near the tip), so blades can lean, bend or arch over."""
    pts, dirs = [(x0, y0)], []
    x, y = x0, y0
    seg = length / steps
    for i in range(steps):
        s = (i + 0.5) / steps
        a = ang0 + curl * s ** 1.6
        x += math.sin(a) * seg
        y -= math.cos(a) * seg
        pts.append((x, y))
        dirs.append(a)
    dirs.append(dirs[-1])
    return pts, dirs


def mix3(a, b, t):
    return tuple(a[k] + (b[k] - a[k]) * t for k in range(3))


def draw_blade(dr, da, pts, dirs, w0, shade, col_foot, col_tip, leaf=False):
    """filled tapering blade along pts; darker at the foot, one half a little darker (looks rounded / folded).
    leaf: narrow at the foot, widest about a third of the way up (broad leaves)"""
    n = len(pts) - 1
    left, right, mid = [], [], []
    for i, ((x, y), a) in enumerate(zip(pts, dirs)):
        t = i / n
        w = w0 * (1 - t) ** 0.9 + 0.3 * SUPERSAMPLE * (1 - t)
        if leaf:
            w *= 0.35 + 0.65 * min(1.0, t / 0.3) ** 0.7
        nx, ny = math.cos(a), math.sin(a)          # perpendicular to the blade
        left.append((x - nx * w, y - ny * w))
        right.append((x + nx * w, y + ny * w))
        mid.append((x, y))
    da.polygon(left + right[::-1], fill=255)
    for i in range(n):
        t = (i + 0.5) / n
        lum = shade * (0.42 + 0.58 * t ** 0.8)
        c = mix3(col_foot, col_tip, t)
        fill = tuple(int(255 * min(1.0, lum * c[k])) for k in range(3))
        dr.polygon([left[i], left[i + 1], right[i + 1], right[i]], fill=fill)
        fill2 = tuple(int(v * 0.82) for v in fill)
        dr.polygon([mid[i], mid[i + 1], right[i + 1], right[i]], fill=fill2)


def draw_seedhead(dr, da, pts, dirs, size, shade, rng):
    """a slim head of spikelets: little ovals on the stalk's top part, one per node, alternating sides,
    pointing up along the stalk"""
    n = len(pts) - 1
    first = int(n * 0.68)
    side = 1 if rng.uniform() < 0.5 else -1
    head = mix3(GREEN, STRAW, 0.65)
    for i in range(first, n + 1, 2):
        side = -side
        x, y = pts[i]
        a = dirs[i] + side * rng.uniform(0.18, 0.32)
        ln = size * rng.uniform(0.85, 1.1) * (1.0 - 0.45 * (i - first) / max(1, n - first))
        wd = ln * 0.22
        cx, cy = x + math.sin(a) * ln * 0.45, y - math.cos(a) * ln * 0.45
        poly = []
        for q in range(16):
            th = q / 16 * 2 * math.pi
            ex, ey = math.cos(th) * wd, math.sin(th) * ln * 0.5     # across, along the spikelet
            # along = (sin a, -cos a), across = (cos a, sin a)  (y down)
            poly.append((cx + ex * math.cos(a) + ey * math.sin(a),
                         cy + ex * math.sin(a) - ey * math.cos(a)))
        da.polygon(poly, fill=255)
        lum = shade * rng.uniform(0.80, 1.0)
        dr.polygon(poly, fill=tuple(int(255 * min(1.0, lum * head[j])) for j in range(3)))


def clump_blades(kind, rng):
    """the blades of one clump: list of (length, x, ang0, curl, width, shade, foot colour, tip colour, seeds, leaf)
    in cell fractions (x: 0 = left, 1 = right of the drawable area; length 1 = its height)"""
    out = []

    def add(n, lmin, lmax, amax, cmax, wmin, wmax, xmin=0.12, xmax=0.88, smin=0.80, smax=1.0,
            dryfrac=0.0, seeds=False, leaf=False):
        for _ in range(n):
            ang0 = rng.uniform(-amax, amax)
            curl = rng.uniform(-cmax, cmax)
            if abs(curl) < cmax * 0.3:
                curl = math.copysign(cmax * 0.3, curl if curl != 0 else 1.0)
            dry = rng.uniform() < dryfrac
            tip = mix3(GREEN, STRAW, rng.uniform(0.5, 0.9)) if dry else GREEN
            out.append([rng.uniform(lmin, lmax), rng.uniform(xmin, xmax), ang0, curl,
                        rng.uniform(wmin, wmax), rng.uniform(smin, smax), GREEN, tip, seeds, leaf])

    if kind == "classic":           # the old left clump, a little fuller
        add(16, 0.55, 0.97, 0.22, 0.45, 0.022, 0.040, dryfrac=0.12)
    elif kind == "sparse":          # fewer, longer blades
        add(13, 0.60, 0.97, 0.25, 0.55, 0.020, 0.036, xmin=0.15, xmax=0.85, dryfrac=0.10)
    elif kind == "tall":            # long thin upright blades
        add(17, 0.70, 0.98, 0.12, 0.30, 0.014, 0.026, xmin=0.25, xmax=0.75)
        add(6, 0.35, 0.60, 0.30, 0.50, 0.016, 0.026, xmin=0.20, xmax=0.80)
    elif kind == "turf":            # many short blades fanning out
        add(34, 0.40, 0.88, 0.32, 0.35, 0.020, 0.034, xmin=0.10, xmax=0.90, smin=0.75)
    elif kind == "broad":           # a few wide leaves
        add(10, 0.55, 0.95, 0.30, 0.60, 0.045, 0.065, xmin=0.22, xmax=0.78, leaf=True)
    elif kind == "seeds":           # thin stalks with seed heads, a few blades round the foot
        add(7, 0.80, 0.97, 0.12, 0.22, 0.006, 0.009, xmin=0.30, xmax=0.70, seeds=True)
        add(14, 0.30, 0.60, 0.35, 0.60, 0.018, 0.030, xmin=0.20, xmax=0.80)
    elif kind == "arching":         # long blades curving over and drooping
        for _ in range(16):
            side = 1.0 if rng.uniform() < 0.5 else -1.0
            x = rng.uniform(0.38, 0.62)
            out.append([rng.uniform(0.70, 1.0), x, side * rng.uniform(0.05, 0.35), side * rng.uniform(1.1, 2.0),
                        rng.uniform(0.020, 0.032), rng.uniform(0.80, 1.0), GREEN, GREEN, False, False])
        add(8, 0.40, 0.70, 0.20, 0.40, 0.020, 0.030, xmin=0.35, xmax=0.65)
    elif kind == "dry":             # sun-bleached, with some short broken blades
        add(15, 0.50, 0.95, 0.28, 0.55, 0.020, 0.036, dryfrac=1.0)
        add(6, 0.20, 0.40, 0.40, 0.30, 0.022, 0.036, dryfrac=1.0)
        for b in out:
            b[6] = mix3(GREEN, STRAW, 0.55)
    else:
        raise ValueError(kind)
    return out


def draw_clump(kind, rng):
    """one clump, drawn SUPERSAMPLE times bigger; returns (rgb, alpha) images of the drawable area"""
    ss = SUPERSAMPLE
    size = (CELL - 2 * PAD) * ss
    rgb = Image.new("RGB", (size, size), (0, 0, 0))
    alpha = Image.new("L", (size, size), 0)
    dr, da = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)
    margin = 3 * ss
    blades = clump_blades(kind, rng)
    blades.sort(key=lambda b: -b[0])                # tall ones behind
    for (ln, x, ang0, curl, w, shade, cfoot, ctip, seeds, leaf) in blades:
        steps = 48
        # shrink a blade that would leave the cell (arching blades can)
        for _ in range(40):
            pts, dirs = blade_curve(x * size, size + 2 * ss, ln * size, ang0, curl, steps)
            head = 0.075 * size if seeds else 0.0
            if all(margin + head <= px <= size - margin - head and py >= margin + head for (px, py) in pts):
                break
            ln *= 0.93
        else:
            continue
        draw_blade(dr, da, pts, dirs, w * size, shade, cfoot, ctip, leaf)
        if seeds:
            draw_seedhead(dr, da, pts, dirs, 0.05 * size, shade, rng)
    rgb = rgb.resize((CELL - 2 * PAD, CELL - 2 * PAD), Image.LANCZOS)
    alpha = alpha.resize((CELL - 2 * PAD, CELL - 2 * PAD), Image.LANCZOS)
    return rgb, alpha


def box_blur(img, r):
    """3 passes of a box blur (~ gaussian) along both axes, edges clamped; img is h x w (x c)"""
    for _ in range(3):
        for ax in (0, 1):
            n = img.shape[ax]
            padw = [(0, 0)] * img.ndim
            padw[ax] = (r + 1, r)
            p = np.pad(img, padw, mode="edge")
            cs = np.cumsum(p, axis=ax, dtype=np.float64)
            hi = np.take(cs, np.arange(2 * r + 1, 2 * r + 1 + n), axis=ax)
            lo = np.take(cs, np.arange(0, n), axis=ax)
            img = ((hi - lo) / (2 * r + 1)).astype(np.float32)
    return img


def bleed(c, a):
    """spread colour into transparent texels so filtering at blade edges doesn't pull in black"""
    acc = c * a[..., None]
    done = a >= 0.5                              # texels that keep their own colour
    for r in (1, 2, 4, 8, 16, 32, 64):
        bc = box_blur(acc, r)
        bw = box_blur(a, r)
        take = (~done) & (bw > 1e-3)
        c = np.where(take[..., None], bc / np.maximum(bw[..., None], 1e-3), c)
        done |= take
    mean = c[a >= 0.5].mean(axis=0) if (a >= 0.5).any() else np.array([128.0, 128.0, 128.0])
    c = np.where(done[..., None], c, mean)
    return c


def build_blades(path, seed=SEED):
    """the clump atlas; rgb = brightness (the shader tints it), alpha = coverage. Each cell's visible texels are
    scaled to its variant's 'bright', so every clump comes out about as light as the old texture did."""
    rng = np.random.default_rng(seed)
    W, H = CELL * ATLAS_COLS, CELL * ATLAS_ROWS
    out = np.zeros((H, W, 4), np.uint8)
    stats = []
    inner = CELL - 2 * PAD
    for var, v in enumerate(VARIANTS):
        rgb, alpha = draw_clump(v["kind"], rng)
        a = np.asarray(alpha).astype(np.float32) / 255.0
        c = np.asarray(rgb).astype(np.float32)
        vis = a >= 0.5
        lum = c[vis].mean() / 255.0
        c = c * (v["bright"] / lum)
        c = bleed(np.clip(c, 0, 255), a)
        cell = np.zeros((CELL, CELL, 4), np.float32)
        cell[..., :3] = c.mean(axis=(0, 1))     # the transparent border gets the clump's average colour
        cell[PAD:PAD + inner, PAD:PAD + inner, :3] = c
        cell[PAD:PAD + inner, PAD:PAD + inner, 3] = a * 255
        col, row = var % ATLAS_COLS, var // ATLAS_COLS
        out[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL] = np.clip(np.round(cell), 0, 255).astype(np.uint8)
        stats.append((v["name"], vis.mean(), c[vis].mean() / 255.0))
    Image.fromarray(out, "RGBA").save(path, optimize=True)
    return stats


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default=os.path.normpath(os.path.join(here, "..", "..", "..")))
    args = ap.parse_args()
    tufts = build_field()
    pos, tc, col, tris = build_mesh(tufts)
    far = build_field(GRASS_RADIUS, FAR_RADIUS, FAR_EVERY)
    fpos, ftc, fcol, ftris = build_mesh(far)
    mp = os.path.join(args.data, "models", "tremor_grass.iqm")
    fp = os.path.join(args.data, "models", "tremor_grass_far.iqm")
    tp = os.path.join(args.data, "textures", "tremor_grass_blades.png")
    os.makedirs(os.path.dirname(mp), exist_ok=True)
    os.makedirs(os.path.dirname(tp), exist_ok=True)
    meshes = write_iqm(mp, pos, tc, col, tris)
    fmeshes = write_iqm(fp, fpos, ftc, fcol, ftris)
    stats = build_blades(tp)
    print("%d tufts, %d vertices, %d triangles in %d meshes" % (len(tufts), len(pos), len(tris), len(meshes)))
    print("wrote", mp)
    print("far: %d tufts, %d vertices, %d triangles in %d meshes" % (len(far), len(fpos), len(ftris), len(fmeshes)))
    print("wrote", fp)
    for (name, cover, bright) in stats:
        print("  clump %-8s coverage %.2f  brightness %.2f" % (name, cover, bright))
    print("wrote", tp)


if __name__ == "__main__":
    main()
