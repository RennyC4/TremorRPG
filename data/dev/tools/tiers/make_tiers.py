#!/usr/bin/env python3
"""Iron / Steel / Mithril / Sunstone / Aether body armor, derived from the finished padded pieces.

Keeps each padded GLB's skin, weights, skeleton and animations. Smooths the quilting out of the mesh
and paints a new texture in 3D (plates, rolled trim, rivets, straps) in the tier helmets' colours.
Run: python3 make_tiers.py <models dir> [tier ...]     (needs numpy, scipy, Pillow)
"""
import io, os, sys, copy, json, struct
import numpy as np
from PIL import Image
from scipy import ndimage, sparse
from scipy.spatial import cKDTree
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'greaves'))
from make_greaves import glb_load, acc_f, acc_raw, tex_image

# base plate, strap/lining, trim, inlay, roughness (colours match helmet_<tier>.glb)
TIERS = {
    'iron':     ((94, 94, 101),   (52, 46, 44),  (132, 134, 140), None,           0.62),
    'steel':    ((138, 156, 180), (62, 70, 88),  (205, 172, 100), None,           0.45),
    'mithril':  ((172, 202, 230), (88, 122, 158), (226, 242, 252), (80, 215, 245), 0.40),
    'sunstone': ((184, 128, 66),  (100, 62, 34), (240, 196, 108), (255, 140, 30), 0.45),
    'titan':    ((86, 84, 92),    (38, 30, 30),  (196, 108, 60), (255, 112, 30), 0.50),   # the Titan's Forge, level 50: black iron, copper, molten seams
    'aether':   ((226, 224, 238), (74, 62, 112), (232, 190, 92), (176, 96, 255), 0.36),   # Aetherion, level 60: marble white, gold, violet crystal
}
# piece: band axis, band spacing (m), trim width (m), smoothing passes
PIECES = {'armor': (1, .078, .016, 6), 'greaves': (1, .095, .016, 8), 'boots': (1, .062, .010, 4),
          'shoulders': (0, .050, .012, 4), 'gloves': (0, .048, .008, 0)}
SIZE = 1024

def weld(P):
    _, inv = np.unique(np.round(P / 2e-4).astype(np.int64), axis=0, return_inverse=True)
    return inv.reshape(-1)

def vnormals(P, F, inv):
    fn = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]])
    N = np.zeros((inv.max() + 1, 3))
    for k in range(3):
        np.add.at(N, inv[F[:, k]], fn)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
    return N[inv]

def smooth(P, F, inv, passes):
    """Taubin smoothing on the welded mesh; never sinks a vertex more than 2 mm."""
    if not passes:
        return P
    n = inv.max() + 1
    cnt = np.bincount(inv, minlength=n)[:, None]
    Q = np.stack([np.bincount(inv, P[:, i], n) for i in range(3)], 1) / cnt
    G = inv[F]
    e = np.concatenate([G[:, [0, 1]], G[:, [1, 2]], G[:, [2, 0]]])
    A = sparse.coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), (n, n))
    A = ((A + A.T) > 0).astype(float)
    deg = np.asarray(A.sum(1)) + 1e-9
    X = Q.copy()
    for _ in range(passes):
        for lam in (0.55, -0.57):
            X += lam * (A @ X / deg - X)
    d = X[inv] - P
    N = vnormals(P, F, inv)
    along = (d * N).sum(1, keepdims=True)
    return P + d + N * np.maximum(-0.002 - along, 0)

def raster(UV, F, size):
    """Per texel: triangle index and barycentrics."""
    tri = -np.ones((size, size), np.int64)
    bary = np.zeros((size, size, 3))
    px = UV * size - 0.5
    for t, f in enumerate(F):
        a, b, c = px[f]
        lo = np.maximum(np.floor(np.minimum(np.minimum(a, b), c)).astype(int), 0)
        hi = np.minimum(np.ceil(np.maximum(np.maximum(a, b), c)).astype(int), size - 1)
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-9 or (hi < lo).any():
            continue
        x, y = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1))
        u = ((b[1] - c[1]) * (x - c[0]) + (c[0] - b[0]) * (y - c[1])) / den
        v = ((c[1] - a[1]) * (x - c[0]) + (a[0] - c[0]) * (y - c[1])) / den
        w = 1 - u - v
        m = (u >= -0.02) & (v >= -0.02) & (w >= -0.02)
        tri[y[m], x[m]] = t
        bary[y[m], x[m]] = np.stack([u[m], v[m], w[m]], 1)
    return tri, bary

def geometry(P, F, inv, axis, spacing):
    """Open-rim sample points and rivet points (just under each plate seam)."""
    G = inv[F]
    e = np.concatenate([G[:, [0, 1]], G[:, [1, 2]], G[:, [2, 0]]])
    raw = np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]])
    _, idx, c = np.unique(np.sort(e, 1), axis=0, return_index=True, return_counts=True)
    rim = raw[idx[c == 1]]
    t = np.linspace(0, 1, 6)[None, :, None]
    rim_pts = (P[rim[:, :1]] * (1 - t) + P[rim[:, 1:]] * t).reshape(-1, 3)
    coord = np.abs(P[:, axis]) if axis == 0 else P[:, axis]
    a, b = raw[:, 0], raw[:, 1]
    hits = []
    for level in np.arange(np.floor(coord.min() / spacing), coord.max() / spacing + 1) * spacing - 0.012:
        m = (coord[a] - level) * (coord[b] - level) < 0
        k = ((level - coord[a[m]]) / (coord[b[m]] - coord[a[m]]))[:, None]
        hits.extend(P[a[m]] + (P[b[m]] - P[a[m]]) * k)
    keep = []
    if hits:
        H = np.array(hits)
        T, dead = cKDTree(H), np.zeros(len(H), bool)
        for i in range(len(H)):
            if not dead[i]:
                keep.append(H[i])
                dead[T.query_ball_point(H[i], 0.042)] = True
    return rim_pts, np.array(keep) if keep else np.zeros((0, 3))

def paint(tier, piece, pos, nrm, lum, rim_pts, rivets):
    base, strap, trim, inlay, _ = TIERS[tier]
    axis, spacing, rimw, _ = PIECES[piece]
    rng = np.random.default_rng(11)
    n = len(pos)
    coord = np.abs(pos[:, 0]) if axis == 0 else pos[:, 1]
    f = np.mod(coord, spacing)                       # distance above the seam below
    col = np.tile(np.array(base, float), (n, 1))
    dark = lum < 0.62                                # original straps and soles
    col[dark] = strap
    shade = 0.80 + 0.22 * np.clip(nrm[:, 1], -1, 1) + 0.10 * np.abs(nrm[:, 2])
    shade += 0.20 * np.exp(-((np.abs(nrm[:, 0]) - 0.45) ** 2) / 0.015)      # baked sheen
    shade *= 0.90 + 0.16 * f / spacing               # each lame catches light at its top edge
    shade[(f < 0.005) & ~dark] *= 0.50               # seam shadow
    shade[(f > spacing - 0.006) & ~dark] *= 1.25     # edge highlight
    grain = ndimage.gaussian_filter(rng.standard_normal((64, 64, 64)), 0.8, mode='wrap')
    q = np.mod((pos * [260, 700, 260]).astype(int), 64)
    shade *= 1 + 0.07 * grain[q[:, 0], q[:, 1], q[:, 2]] / grain.std()
    if inlay:
        line = (np.abs(f - spacing * 0.5) < 0.0022) & (nrm[:, 2] > 0.55) & ~dark
        if piece in ('armor', 'greaves'):
            col[line] = inlay
            shade[line] = 1.05
    if piece == 'armor':
        ridge = (np.abs(pos[:, 0]) < 0.006) & (nrm[:, 2] > 0.3)
        col[ridge] = trim
    if len(rim_pts):
        d = cKDTree(rim_pts).query(pos)[0]
        col[d < rimw] = trim
        shade[(d >= rimw) & (d < rimw + 0.004)] *= 0.55
    if len(rivets):
        d = cKDTree(rivets).query(pos)[0]
        col[d < 0.0062] = trim
        shade[d < 0.0062] = 0.75 + 0.6 * (1 - d[d < 0.0062] / 0.0062)
        shade[(d >= 0.0062) & (d < 0.0085)] *= 0.6
    return np.clip(col * shade[:, None], 0, 255)

def build(src, dst, tier, piece):
    js, binc = glb_load(src)
    assert len(js['meshes']) == 1 and len(js['meshes'][0]['primitives']) == 1, src
    pr = js['meshes'][0]['primitives'][0]
    at = pr['attributes']
    P = acc_f(js, binc, at['POSITION']).astype(float)
    UV = np.clip(acc_f(js, binc, at['TEXCOORD_0']).astype(float), 0.0, 1.0)
    F = acc_raw(js, binc, pr['indices']).reshape(-1, 3).astype(np.int64)
    axis, spacing, _, passes = PIECES[piece]
    inv = weld(P)
    P2 = smooth(P, F, inv, passes)
    N = vnormals(P2, F, inv)
    tri, bary = raster(UV, F, SIZE)
    m = tri >= 0
    V = F[tri[m]]
    w = bary[m][:, :, None]
    pos = (P2[V] * w).sum(1)
    nrm = (N[V] * w).sum(1)
    old = np.asarray(tex_image(js, binc).resize((SIZE, SIZE)), float) @ [.299, .587, .114]
    lum = old[m] / np.median(old[m])
    img = np.zeros((SIZE, SIZE, 3))
    img[m] = paint(tier, piece, pos, nrm, lum, *geometry(P2, F, inv, axis, spacing))
    near = ndimage.distance_transform_edt(~m, return_distances=False, return_indices=True)
    img = img[near[0], near[1]]                      # bleed past the UV islands
    bio = io.BytesIO()
    Image.fromarray(img.astype(np.uint8)).save(bio, 'JPEG', quality=90)

    # rewrite the binary chunk: new positions, normals and image, everything else untouched
    views = [bytearray(binc[v.get('byteOffset', 0):v.get('byteOffset', 0) + v['byteLength']]) for v in js['bufferViews']]
    for name, data in (('POSITION', P2), ('NORMAL', N)):
        a = js['accessors'][at[name]]
        assert a['componentType'] == 5126, src
        v = a['bufferView']
        stride = js['bufferViews'][v].get('byteStride', 0) or 12
        off = a.get('byteOffset', 0)
        for i, row in enumerate(data.astype(np.float32)):
            views[v][off + i * stride:off + i * stride + 12] = row.tobytes()
        if name == 'POSITION':
            a['min'], a['max'] = data.min(0).tolist(), data.max(0).tolist()
    mat = js['materials'][pr.get('material', 0)]
    tex = mat['pbrMetallicRoughness']['baseColorTexture']['index']
    image = js['images'][js['textures'][tex]['source']]
    image['mimeType'], image['name'] = 'image/jpeg', f'{piece}_{tier}'
    views[image['bufferView']] = bytearray(bio.getvalue())
    mat['name'] = f'{tier}_{piece}'
    mat['pbrMetallicRoughness'].update(metallicFactor=0, roughnessFactor=TIERS[tier][4])
    out = bytearray()
    for bv, data in zip(js['bufferViews'], views):
        out += b'\0' * (-len(out) % 4)
        bv['byteOffset'], bv['byteLength'] = len(out), len(data)
        out += data
    out += b'\0' * (-len(out) % 4)
    js['buffers'][0]['byteLength'] = len(out)
    j = json.dumps(js, separators=(',', ':')).encode()
    j += b' ' * (-len(j) % 4)
    with open(dst, 'wb') as fh:
        fh.write(struct.pack('<4sII', b'glTF', 2, 28 + len(j) + len(out)))
        fh.write(struct.pack('<I4s', len(j), b'JSON') + j + struct.pack('<I4s', len(out), b'BIN\0') + out)

if __name__ == '__main__':
    d = sys.argv[1]
    for piece in PIECES:
        for sfx in ('', '_f'):
            for tier in sys.argv[2:] or TIERS:
                build(f'{d}/{piece}0{sfx}.glb', f'{d}/{piece}_{tier}{sfx}.glb', tier, piece)
            print(piece + sfx, 'done', flush=True)
