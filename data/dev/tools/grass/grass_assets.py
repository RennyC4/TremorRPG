#!/usr/bin/env python3
"""
Tremor RPG ground clutter: builds the grass field model and the blade texture.

    models/tremor_grass.iqm             the field of grass tufts that cl_grass.qc draws around the camera
    models/tremor_grass_far.iqm         the far ring (GRASS_RADIUS .. FAR_RADIUS), every other tuft only;
                                        only drawn when tremor_grass_distance is above GRASS_RADIUS
    textures/tremor_grass_blades.png    two clumps of grass blades (alpha tested)

Only needs running again to change the look of the tufts (size, spacing, blades). Terrain edits need
grass_bake.py instead. Python 3 with numpy and Pillow.

The field is a repeating pattern: one GRASS_TILE x GRASS_TILE tile of jittered tufts, repeated out to
GRASS_RADIUS around a GRASS_TILE square. cl_grass.qc moves it in steps of GRASS_TILE, so every tuft keeps
its place in the world. The vertex shader (glsl/tremor_grass.glsl) puts each tuft on the terrain, hides
the ones that aren't on grass, and shrinks them into the ground towards the edge of the draw distance.

Vertex data (the shader depends on this):
    position   tuft anchor + blade offset (x y), height above the ground (z); model units, 1/16 steps
    colour     r g = tuft anchor x y (model units), b = 0 at the blade's foot .. 1 at its tip, a = random 0..1
    texcoord   into tremor_grass_blades.png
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
TUFT_WIDTH = 30.0         # width of each crossed quad
TUFT_HEIGHT = 24.0        # height of a tuft at scale 1 (the shader varies it 0.65 .. 1.35)
QUADS_PER_TUFT = 3
SINK = 1.5                # quad foot this far below the ground so no gap shows on slopes
SEED = 4242


def q16(v):
    """quantise to 1/16 unit so (snapped origin + vertex) is exact in float: tufts never shift when the field moves"""
    return np.round(np.asarray(v, np.float64) * 16.0) / 16.0


def build_field(rmin=-1.0, rmax=GRASS_RADIUS, every=1):
    """tufts whose distance from the camera's GRASS_TILE square is in (rmin, rmax], only those in every
    every-th row and column of the tile. The tile itself is always the same (same random numbers), so the
    near field and the far ring share their tufts exactly and never overlap."""
    rng = np.random.default_rng(SEED)
    cell = GRASS_TILE / TUFTS_PER_SIDE
    # one tile of tufts
    tile = []
    for j in range(TUFTS_PER_SIDE):
        for i in range(TUFTS_PER_SIDE):
            x = (i + 0.5 + rng.uniform(-0.42, 0.42)) * cell
            y = (j + 0.5 + rng.uniform(-0.42, 0.42)) * cell
            t = (x, y, rng.uniform(0, math.pi), rng.uniform(0, 1), rng.integers(0, 2),
                 rng.uniform(0.85, 1.15), rng.uniform(0, 2 * math.pi))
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


def build_mesh(tufts):
    pos, tc, col, tris = [], [], [], []
    for (ax, ay, rot, rnd, var, wsc, lean) in tufts:
        a = q16([ax, ay])
        u0 = 0.5 * var
        lx, ly = math.cos(lean) * 1.5, math.sin(lean) * 1.5        # a slight baked lean of the tips
        for k in range(QUADS_PER_TUFT):
            ang = rot + k * math.pi / QUADS_PER_TUFT
            dx, dy = math.cos(ang) * TUFT_WIDTH * wsc * 0.5, math.sin(ang) * TUFT_WIDTH * wsc * 0.5
            base = len(pos)
            corners = [(-dx, -dy, -SINK, 0.0, u0 + 0.004, 0.996),
                       (+dx, +dy, -SINK, 0.0, u0 + 0.496, 0.996),
                       (+dx + lx, +dy + ly, TUFT_HEIGHT, 1.0, u0 + 0.496, 0.004),
                       (-dx + lx, -dy + ly, TUFT_HEIGHT, 1.0, u0 + 0.004, 0.004)]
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


def build_blades(path, size=128, ss=4, seed=SEED):
    """two 128x128 clumps side by side; rgb = brightness (the shader tints it), alpha = coverage"""
    rng = np.random.default_rng(seed)
    W, H = size * 2 * ss, size * ss
    rgb = Image.new("RGB", (W, H), (0, 0, 0))
    alpha = Image.new("L", (W, H), 0)
    dr, da = ImageDraw.Draw(rgb), ImageDraw.Draw(alpha)
    for v in range(2):
        blades = []
        for b in range(15 if v == 0 else 12):
            x0 = (v * size + size * rng.uniform(0.12, 0.88)) * ss
            hgt = size * rng.uniform(0.55, 0.97) * ss
            bend = size * rng.uniform(-0.22, 0.22) * ss
            w0 = size * rng.uniform(0.022, 0.04) * ss
            shade = rng.uniform(0.80, 1.0)
            blades.append((hgt, x0, bend, w0, shade))
        blades.sort(key=lambda b: -b[0])           # tall ones behind
        for (hgt, x0, bend, w0, shade) in blades:
            left, right = [], []
            steps = 14
            for i in range(steps + 1):
                t = i / steps
                y = H - t * hgt
                x = x0 + bend * t * t
                w = w0 * (1 - t) ** 0.9 + 0.3 * ss * (1 - t)
                left.append((x - w, y)); right.append((x + w, y))
            poly = left + right[::-1]
            da.polygon(poly, fill=255)
            # brightness: darker at the foot, lighter towards the tip; one side a little darker (fake roundness)
            for i in range(steps):
                t = (i + 0.5) / steps
                lum = shade * (0.42 + 0.58 * t ** 0.8)
                seg = [left[i], left[i + 1], right[i + 1], right[i]]
                c = int(255 * min(1.0, lum))
                dr.polygon(seg, fill=(c, c, int(c * 0.93)))
                mid = [((left[i][0] + right[i][0]) / 2, left[i][1]), ((left[i + 1][0] + right[i + 1][0]) / 2, left[i + 1][1]),
                       right[i + 1], right[i]]
                c2 = int(c * 0.82)
                dr.polygon(mid, fill=(c2, c2, int(c2 * 0.93)))
    rgb = rgb.resize((size * 2, size), Image.LANCZOS)
    alpha = alpha.resize((size * 2, size), Image.LANCZOS)
    # spread colour into transparent texels so filtering at blade edges doesn't pull in black
    a = np.asarray(alpha).astype(np.float32) / 255.0
    c = np.asarray(rgb).astype(np.float32)
    def blur(img, r):       # wrapping box blur, 3 passes ~ gaussian (numpy only)
        for _ in range(3):
            for ax in (0, 1):
                acc_ = np.zeros_like(img)
                for d in range(-r, r + 1):
                    acc_ += np.roll(img, d, axis=ax)
                img = acc_ / (2 * r + 1)
        return img
    acc = c * a[..., None]
    done = a >= 0.5                              # texels that keep their own colour
    for r in (1, 2, 4, 8, 16):
        bc = blur(acc, r)
        bw = blur(a, r)
        take = (~done) & (bw > 1e-3)
        c = np.where(take[..., None], bc / np.maximum(bw[..., None], 1e-3), c)
        done |= take
    out = np.dstack([np.clip(c, 0, 255), a * 255]).astype(np.uint8)
    Image.fromarray(out, "RGBA").save(path, optimize=True)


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
    build_blades(tp)
    print("%d tufts, %d vertices, %d triangles in %d meshes" % (len(tufts), len(pos), len(tris), len(meshes)))
    print("wrote", mp)
    print("far: %d tufts, %d vertices, %d triangles in %d meshes" % (len(far), len(fpos), len(ftris), len(fmeshes)))
    print("wrote", fp)
    print("wrote", tp)


if __name__ == "__main__":
    main()
