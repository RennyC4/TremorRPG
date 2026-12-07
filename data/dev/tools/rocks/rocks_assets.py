#!/usr/bin/env python3
"""
Tremor RPG ground clutter: builds the field of stones that cl_rocks.qc draws around the camera.

    models/tremor_rocks.iqm     stones, pebbles and gravel; a pattern that repeats every ROCK_TILE units

Only needs running again to change the stones themselves (sizes, how many, how far). Terrain edits need
rocks_bake.py (and grass_bake.py) instead. Python 3 with numpy.

Like the grass, it's a repeating tile, moved in steps of ROCK_TILE so every stone keeps its place in the world.
The vertex shader (glsl/tremor_rocks.glsl) puts every stone on the terrain, hides the ones that aren't on stony
ground (textures/tremor_rocks_mask.png), and sinks them into the ground towards the edge of their reach.

Stones come in four classes; smaller ones are only in the model out to a shorter distance:
    0 gravel   tiny 4-sided chips in little scatters     out to REACH[0]
    1 pebble   5-sided, two rings                        out to REACH[1]
    2 stone    7-sided, two rings                        out to REACH[2]
    3 rock     9-sided, three rings, few of them         out to REACH[3]

Every stone is a low dome: a ring sunk below the ground, one or two rings above it and a top point, with
irregular radii and its own smooth normals. No texture: the shader colours it.

Vertex data (the shader depends on this):
    position   model units (x y), height above the ground at rest (z); 1/16 steps
    colour     r g = the stone's centre x y (model units), b = class 0..3, a = 0 at the sunk ring .. 1 at the top
    texcoord   the vertex normal's x y (its z is >= 0: sqrt(1 - x*x - y*y))
"""

import os, struct, math, argparse
import numpy as np

ROCK_TILE = 256           # pattern size; must match ROCK_TILE in cl_rocks.qc
CELL = 32                 # 8 x 8 cells per tile
SEED = 5151
# how far each class reaches (from the camera's ROCK_TILE square); the largest must match ROCK_MAXDIST in
# tremor_rocks.glsl, and the others ROCK_REACH0..2
REACH = (448.0, 640.0, 1024.0, 1536.0)
SINK = (0.35, 0.6, 1.0, 2.0)          # the bottom ring sits this far below the ground (per class)

# per class: sides, rings above the ground as (height fraction, radius fraction), radius range, height / radius
CLASSES = [
    dict(name="gravel", sides=4, rings=[], rmin=0.55, rmax=1.25, hmin=0.50, hmax=0.90),
    dict(name="pebble", sides=5, rings=[(0.50, 0.90)], rmin=1.2, rmax=2.5, hmin=0.50, hmax=0.85),
    dict(name="stone",  sides=7, rings=[(0.45, 0.92)], rmin=2.4, rmax=4.8, hmin=0.50, hmax=0.80),
    dict(name="rock",   sides=9, rings=[(0.40, 0.95), (0.78, 0.62)], rmin=6.0, rmax=12.0, hmin=0.50, hmax=0.80),
]


def q16(v):
    """quantise to 1/16 unit so (snapped origin + vertex) is exact in float: stones never shift when the field moves"""
    return np.round(np.asarray(v, np.float64) * 16.0) / 16.0


def build_tile():
    """one ROCK_TILE x ROCK_TILE tile of stones: list of (class, x, y, radius, height, angle, aspect, seed)"""
    rng = np.random.default_rng(SEED)
    out = []
    n = ROCK_TILE // CELL
    for j in range(n):
        for i in range(n):
            x0, y0 = i * CELL, j * CELL
            taken = []          # (x, y, r) of this cell's stones, so they don't overlap much

            def place(cls, margin):
                c = CLASSES[cls]
                r = rng.uniform(c["rmin"], c["rmax"])
                for _ in range(12):
                    x = x0 + rng.uniform(margin, CELL - margin)
                    y = y0 + rng.uniform(margin, CELL - margin)
                    if all((x - tx) ** 2 + (y - ty) ** 2 > (r + tr) ** 2 for (tx, ty, tr) in taken):
                        break
                taken.append((x, y, r))
                h = r * rng.uniform(c["hmin"], c["hmax"])
                out.append((cls, x, y, r, h, rng.uniform(0, 2 * math.pi), rng.uniform(0.7, 1.0),
                            int(rng.integers(0, 2 ** 31))))

            # a big rock in one cell of every 2 x 2 (the shader shows only some)
            if i % 2 == 0 and j % 2 == 0:
                cls = 3
                c = CLASSES[cls]
                r = rng.uniform(c["rmin"], c["rmax"])
                # anywhere in the 2 x 2 block, kept a radius from its edge
                x = x0 + rng.uniform(r, 2 * CELL - r)
                y = y0 + rng.uniform(r, 2 * CELL - r)
                h = r * rng.uniform(c["hmin"], c["hmax"])
                out.append((cls, x, y, r, h, rng.uniform(0, 2 * math.pi), rng.uniform(0.65, 1.0),
                            int(rng.integers(0, 2 ** 31))))
            place(2, 5.0)
            place(1, 3.0)
            place(1, 3.0)
            # a scatter of gravel around one point of the cell
            cx, cy = x0 + rng.uniform(6, CELL - 6), y0 + rng.uniform(6, CELL - 6)
            for _ in range(4):
                c = CLASSES[0]
                r = rng.uniform(c["rmin"], c["rmax"])
                x = min(max(cx + rng.normal(0, 4.0), x0 + 1.5), x0 + CELL - 1.5)
                y = min(max(cy + rng.normal(0, 4.0), y0 + 1.5), y0 + CELL - 1.5)
                h = r * rng.uniform(c["hmin"], c["hmax"])
                out.append((0, x, y, r, h, rng.uniform(0, 2 * math.pi), rng.uniform(0.6, 1.0),
                            int(rng.integers(0, 2 ** 31))))
    return out


def build_field(tile):
    """the tile repeated over every tile that can hold a stone within its class's reach of a camera in [0,TILE)^2"""
    n = int(math.ceil(max(REACH) / ROCK_TILE)) + 1
    out = []
    for ty in range(-n, n + 1):
        for tx in range(-n, n + 1):
            for (cls, x, y, r, h, ang, asp, sd) in tile:
                ax, ay = tx * ROCK_TILE + x, ty * ROCK_TILE + y
                dx = max(0.0 - ax, 0.0, ax - ROCK_TILE)
                dy = max(0.0 - ay, 0.0, ay - ROCK_TILE)
                if dx * dx + dy * dy <= REACH[cls] ** 2:
                    out.append((cls, ax, ay, r, h, ang, asp, sd))
    # big ones first: they're the most visible, so they come first in the draw
    out.sort(key=lambda s: -s[0])
    return out


def stone_mesh(cls, r, h, ang, asp, sd):
    """vertices (local x y z, height fraction) and triangles of one stone, centred on 0 0"""
    c = CLASSES[cls]
    rng = np.random.default_rng(sd)
    sides = c["sides"]
    base_ang = rng.uniform(0, 2 * math.pi)
    # irregular outline: one radius per side, shared by all rings (so it reads as one rock with facets)
    rad = rng.uniform(0.72, 1.18, sides)
    angs = base_ang + (np.arange(sides) + rng.uniform(-0.3, 0.3, sides)) * 2 * math.pi / sides
    ca, sa = math.cos(ang), math.sin(ang)
    rings = [(-SINK[cls] / max(h, 1e-3), 1.0)] + list(c["rings"])
    verts = []
    for (hf, rf) in rings:
        z = hf * h
        jit = rng.uniform(0.85, 1.12, sides) if hf > 0 else np.ones(sides)
        zj = rng.uniform(-0.12, 0.12, sides) * h if hf > 0 else np.zeros(sides)   # uneven rings: chipped faces
        for k in range(sides):
            lx = math.cos(angs[k]) * r * rad[k] * rf * jit[k]
            ly = math.sin(angs[k]) * r * rad[k] * rf * jit[k] * asp
            verts.append((lx * ca - ly * sa, lx * sa + ly * ca, z + zj[k], max(hf, 0.0)))
    # the top point, off centre (stones lean)
    tx, ty = rng.uniform(-0.25, 0.25) * r, rng.uniform(-0.25, 0.25) * r
    verts.append((tx, ty, h, 1.0))
    tris = []
    nr = len(rings)
    for ring in range(nr - 1):
        for k in range(sides):
            a, b = ring * sides + k, ring * sides + (k + 1) % sides
            tris.append((a, b, b + sides))
            tris.append((a, b + sides, a + sides))
    top = nr * sides
    last = (nr - 1) * sides
    for k in range(sides):
        tris.append((last + k, last + (k + 1) % sides, top))
    v = np.array(verts, np.float64)
    t = np.array(tris, np.int64)
    # counter-clockwise seen from outside: check the first side triangle points away from the centre
    p = v[:, :3]
    n0 = np.cross(p[t[0, 1]] - p[t[0, 0]], p[t[0, 2]] - p[t[0, 0]])
    mid = p[t[0]].mean(axis=0)
    if np.dot(n0[:2], mid[:2]) < 0:
        t = t[:, ::-1]
    # smooth normals (area weighted), then keep them pointing upwards a little (the shader rebuilds z >= 0)
    nrm = np.zeros_like(p)
    fn = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]])
    for k in range(3):
        np.add.at(nrm, t[:, k], fn)
    nrm[:, 2] = np.maximum(nrm[:, 2], 0.05 * np.linalg.norm(nrm, axis=1))
    nrm /= np.linalg.norm(nrm, axis=1)[:, None]
    return v, t, nrm


def build_mesh(stones):
    pos, col, tc, nrm_all, tris = [], [], [], [], []
    spans = []          # (first vertex, vertex count, first tri, tri count) per stone
    for (cls, ax, ay, r, h, ang, asp, sd) in stones:
        a = q16([ax, ay])
        v, t, n = stone_mesh(cls, r, h, ang, asp, sd)
        base = len(pos)
        spans.append((base, len(v), len(tris), len(t)))
        for k in range(len(v)):
            pos.append(q16([a[0] + v[k, 0], a[1] + v[k, 1], v[k, 2]]))
            col.append((a[0], a[1], float(cls), v[k, 3]))
            tc.append((n[k, 0], n[k, 1]))
            nrm_all.append(n[k])
        for tri in t:
            tris.append(tuple(int(x) + base for x in tri))
    return (np.array(pos, np.float32), np.array(tc, np.float32), np.array(col, np.float32),
            np.array(nrm_all, np.float32), np.array(tris, np.uint32), spans)


def write_iqm(path, pos, tc, col, nrm, tris, spans, material="tremor_rocks", maxverts=48000):
    """static IQM v2 (no joints), split into meshes of <= maxverts vertices at stone boundaries (16-bit index
    builds). Two extra unindexed vertices at z = +-16384 make the bounding box tall, so the engine never
    frustum-culls the field (the shader moves every vertex to the terrain)."""
    meshes = []           # (first vertex, count, first tri, count)
    cur = None
    for (v0, vn, t0, tn) in spans:
        if cur is None or cur[1] + vn > maxverts:
            if cur is not None:
                meshes.append(tuple(cur))
            cur = [v0, 0, t0, 0]
        cur[1] += vn
        cur[3] += tn
    meshes.append(tuple(cur))
    nv = len(pos)
    extra = np.array([[0, 0, -16384], [0, 0, 16384]], np.float32)
    pos = np.concatenate([pos, extra])
    tc = np.concatenate([tc, np.zeros((2, 2), np.float32)])
    col = np.concatenate([col, np.zeros((2, 4), np.float32)])
    nrm = np.concatenate([nrm, np.array([[0, 0, 1], [0, 0, 1]], np.float32)])
    tan = np.tile(np.array([[1, 0, 0, 1]], np.float32), (len(pos), 1))
    v0, vn, t0, tn = meshes[-1]
    meshes[-1] = (v0, vn + 2, t0, tn)      # the bounds vertices belong to the last mesh, no triangles use them
    assert meshes[-1][0] + meshes[-1][1] == nv + 2
    for (v0, vn, t0, tn) in meshes:
        assert vn <= maxverts + 2
        tt = tris[t0:t0 + tn]
        assert tt.min() >= v0 and tt.max() < v0 + vn

    text = b"\0" + b"rocks\0" + material.encode() + b"\0"
    name_ofs, mat_ofs = 1, 1 + len(b"rocks\0")
    hdr_size = 16 + 27 * 4
    ofs_text = hdr_size
    ofs_meshes = (ofs_text + len(text) + 3) & ~3
    mesh_blob = b"".join(struct.pack("<6I", name_ofs, mat_ofs, v0, vn, t0, tn) for (v0, vn, t0, tn) in meshes)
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


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default=os.path.normpath(os.path.join(here, "..", "..", "..")))
    args = ap.parse_args()
    tile = build_tile()
    stones = build_field(tile)
    pos, tc, col, nrm, tris, spans = build_mesh(stones)
    mp = os.path.join(args.data, "models", "tremor_rocks.iqm")
    os.makedirs(os.path.dirname(mp), exist_ok=True)
    meshes = write_iqm(mp, pos, tc, col, nrm, tris, spans)
    for k, c in enumerate(CLASSES):
        print("  %-7s %4d per tile, %6d in the model (out to %g)" % (
            c["name"], sum(1 for s in tile if s[0] == k), sum(1 for s in stones if s[0] == k), REACH[k]))
    print("%d stones, %d vertices, %d triangles in %d meshes" % (len(stones), len(pos), len(tris), len(meshes)))
    print("wrote", mp)


if __name__ == "__main__":
    main()
