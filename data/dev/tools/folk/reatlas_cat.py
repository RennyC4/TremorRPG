#!/usr/bin/env python3
"""models/cat.glb: new unwrap + rebaked coat (2026-12-26).

The bought model's texture was an automatic atlas of thousands of islands a few texels wide with no padding, so from any
distance (mipmaps) and at every edge, white fur bled into brown: hard white specks that looked like PBR sparkle.
The mesh is a soup of loose little triangles (fur), so there is nothing to unwrap. Instead every triangle is projected from
the side it faces, left and right half apart: 12 pictures of the cat. Neighbours in the picture are neighbours on the cat, so
mixing texels is harmless. The old coat is baked into that, gaps filled from what surrounds them.
The loose triangles also leave cracks, and the pale far side showed through them as more specks. So a closed body goes
underneath, just below the fur, with the same skinning and the same coat.
Needs: numpy scipy opencv scikit-image fast-simplification.   python3 reatlas_cat.py <in.glb> <out.glb>
"""
import io, json, struct, sys
import cv2, numpy as np
from PIL import Image

SIZE = 1024
src, dst = sys.argv[1:3]
d = open(src, 'rb').read()
n = struct.unpack('<I', d[12:16])[0]
j = json.loads(d[20:20 + n]); blob = d[28 + n:]
CT = {5120: 'i1', 5121: 'u1', 5122: '<i2', 5123: '<u2', 5125: '<u4', 5126: '<f4'}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}

def acc(i):
    a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]
    t = np.dtype(CT[a['componentType']]); c = NC[a['type']]
    o = v.get('byteOffset', 0) + a.get('byteOffset', 0); st = v.get('byteStride', t.itemsize * c)
    raw = np.frombuffer(blob, 'u1', count=st * (a['count'] - 1) + t.itemsize * c, offset=o)
    idx = np.arange(a['count'])[:, None] * st + np.arange(t.itemsize * c)
    return raw[idx].copy().view(t).reshape(a['count'], c)

assert len(j['meshes']) == 1 and len(j['meshes'][0]['primitives']) == 1
pr = j['meshes'][0]['primitives'][0]; at = pr['attributes']
P, N, T = acc(at['POSITION']), acc(at['NORMAL']), acc(at['TEXCOORD_0'])
J, W = acc(at['JOINTS_0']), acc(at['WEIGHTS_0'])
F = acc(pr['indices']).reshape(-1, 3).astype(int)
v = j['bufferViews'][j['images'][0]['bufferView']]
tex = np.array(Image.open(io.BytesIO(blob[v.get('byteOffset', 0):][:v['byteLength']])).convert('RGB'))
print('in: verts %d tris %d tex %s' % (len(P), len(F), tex.shape))

# loose triangles each lit their own way glitter as well: every normal becomes the mean of the fur around it
from scipy.spatial import cKDTree
_, nv = cKDTree(P).query(P, 40)
for _ in range(2):
    M = N[nv]; keep = (M * N[:, None]).sum(-1, keepdims=True) > -0.2
    N = (M * keep).sum(1); N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
N = N.astype('<f4')

# the closed body under the fur
from scipy import ndimage as nd
from skimage.measure import marching_cubes
import fast_simplification
H = 0.0045 * np.ptp(P, 0).max() / 0.6
rng = np.random.default_rng(1); bc = rng.dirichlet([1, 1, 1], (len(F), 60))
pts = np.einsum('fsk,fkc->fsc', bc, P[F].astype(float)).reshape(-1, 3)
o = P.min(0) - 8 * H; dim = np.ceil(np.ptp(P, 0) / H).astype(int) + 16
sol = np.zeros(dim, bool); sol[tuple(((pts - o) / H).astype(int).T)] = True
sol = nd.binary_dilation(sol, iterations=4)     # close the cracks first, or the inside leaks out and stays hollow
sol = nd.binary_fill_holes(sol)
sol = nd.binary_erosion(sol, iterations=4)
print('solid %d voxels' % sol.sum())
sd = nd.distance_transform_edt(sol) - nd.distance_transform_edt(~sol)
bv, bf, _, _ = marching_cubes(nd.gaussian_filter(sd, 0.8), 1.3)       # a good voxel inside
bv = bv * H + o + H * .5
bv, bf = fast_simplification.simplify(bv.astype('f4'), bf.astype('i4'), target_count=5000)
fnb = np.cross(bv[bf[:, 1]] - bv[bf[:, 0]], bv[bf[:, 2]] - bv[bf[:, 0]])
bn = np.zeros_like(bv); [np.add.at(bn, bf[:, k], fnb) for k in range(3)]
bn /= np.maximum(np.linalg.norm(bn, axis=1, keepdims=True), 1e-9)
_, near = cKDTree(P).query(bv)
if (bn * N[near]).sum() < 0: bn = -bn; bf = bf[:, ::-1]
nfur = len(F)
F = np.concatenate([F, bf + len(P)]); P = np.concatenate([P, bv.astype(P.dtype)]); N = np.concatenate([N, bn.astype(N.dtype)])
J = np.concatenate([J, J[near]]); W = np.concatenate([W, W[near]])
print('body under the fur: verts %d tris %d' % (len(bv), len(bf)))

# which of the 12 pictures: main direction of the smoothed normal x half of the body
fn = N[F].sum(1); fc = P[F].mean(1)
from scipy.spatial import cKDTree
tree = cKDTree(fc); _, nb = tree.query(fc, 12)
fn = fn[nb].sum(1); fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-9)
side_axis = int(np.argmin(np.abs(P.max(0) + P.min(0)) / np.ptp(P, 0) + np.ptp(P, 0) / np.ptp(P, 0).max()))
ax = np.abs(fn).argmax(1); sg = fn[np.arange(len(F)), ax] > 0
half = fc[:, side_axis] > np.median(P[:, side_axis])
cell = ax * 4 + sg * 2 + half
print('mirror axis', side_axis, 'cells', np.bincount(cell, minlength=12))
CW, CH, PAD = SIZE // 4, SIZE // 3, 10
corner = cell.repeat(3); vid = F.ravel()
uniq, inv = np.unique(np.stack([vid, corner], 1), axis=0, return_inverse=True); inv = inv.ravel()
vmap = uniq[:, 0]; vc = uniq[:, 1]; nf = inv.reshape(-1, 3)
nuv = np.zeros((len(vmap), 2))
for c in range(12):
    m = vc == c
    if not m.any(): continue
    a2 = [k for k in range(3) if k != c // 4]
    q = P[vmap[m]][:, a2]
    if np.ptp(q[:, 0]) > np.ptp(q[:, 1]): q = q[:, ::-1]           # long side upright, like the cell
    fur = vmap[m] < P.shape[0] - len(bv)
    q0, q1 = q[fur].min(0), q[fur].max(0)
    q = np.clip((q - q0) / np.maximum(q1 - q0, 1e-9), 0, 1)     # fills its cell
    nuv[m] = ([(c % 4) * CW + PAD, (c // 4) * CH + PAD] + q * [CW - 2 * PAD, CH - 2 * PAD]) / SIZE

# bake: for every texel of the new atlas the old texel at the same spot of the same triangle 
acc_rgb = np.zeros((SIZE, SIZE, 3)); cov = np.zeros((SIZE, SIZE))
th, tw = tex.shape[:2]
for k, tri in enumerate(nf[:nfur]):  # the body has no coat of its own
    a, b, c = nuv[tri] * SIZE
    lo = np.floor(np.minimum(np.minimum(a, b), c)).astype(int) - 1; hi = np.ceil(np.maximum(np.maximum(a, b), c)).astype(int) + 1
    lo = np.maximum(lo, 0); hi = np.minimum(hi, SIZE)
    xs, ys = np.meshgrid(np.arange(lo[0], hi[0]), np.arange(lo[1], hi[1]))
    den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
    if abs(den) < 1e-9: continue
    px, py = xs + .5, ys + .5
    l0 = ((b[1] - c[1]) * (px - c[0]) + (c[0] - b[0]) * (py - c[1])) / den
    l1 = ((c[1] - a[1]) * (px - c[0]) + (a[0] - c[0]) * (py - c[1])) / den
    L = np.stack([l0, l1, 1 - l0 - l1], -1); m = L.min(-1) > -0.25
    if not m.any(): continue
    # stay well inside the old triangle: its edge texels are mixed with foreign fur
    L = np.clip(L[m], 0.12, 1); L /= L.sum(-1, keepdims=True)
    uv = L @ T[F[k]]
    r = tex[np.clip((uv[:, 1] * th).astype(int), 0, th - 1), np.clip((uv[:, 0] * tw).astype(int), 0, tw - 1)]
    acc_rgb[ys[m], xs[m]] += r; cov[ys[m], xs[m]] += 1
has = cov > 0
img = np.zeros_like(acc_rgb, 'u1'); img[has] = (acc_rgb[has] / cov[has][:, None]).round()
print('coverage %.0f%%' % (has.mean() * 100))

def dilate(im, has):
    from scipy.ndimage import distance_transform_edt
    i = distance_transform_edt(~has, return_distances=False, return_indices=True)
    return im[i[0], i[1]]
img = dilate(img, has)
# single stray texels (the old atlas' mixed edges) go, the fur's own pattern stays
img = cv2.medianBlur(img, 7)
img = cv2.bilateralFilter(img, 5, 22, 2)
img = dilate(img, has)
png = io.BytesIO(); Image.fromarray(img).save(png, 'PNG'); Image.fromarray(img).save('/tmp/cat/atlas.png')

# write: every other buffer view stays as it was
views, out = [], bytearray()
def put(data, **kw):
    while len(out) % 4: out.append(0)
    views.append(dict(buffer=0, byteOffset=len(out), byteLength=len(data), **kw)); out.extend(data); return len(views) - 1
drop = {j['accessors'][i]['bufferView'] for i in list(at.values()) + [pr['indices']]} | {j['images'][0]['bufferView']}
keep_used = {a['bufferView'] for i, a in enumerate(j['accessors']) if i not in list(at.values()) + [pr['indices']]}
remap = {}
for i, v in enumerate(j['bufferViews']):
    if i in drop and i not in keep_used: continue
    remap[i] = put(blob[v.get('byteOffset', 0):][:v['byteLength']], **{k: x for k, x in v.items() if k not in ('buffer', 'byteOffset', 'byteLength')})
mine = list(at.values()) + [pr['indices']]
for i, a in enumerate(j['accessors']):
    if i not in mine: a['bufferView'] = remap[a['bufferView']]
def setacc(i, arr, target):
    a = j['accessors'][i]; a['bufferView'] = put(arr.tobytes(), target=target); a.pop('byteOffset', None); a['count'] = arr.shape[0]
    if 'min' in a: a['min'] = arr.min(0).astype(float).tolist(); a['max'] = arr.max(0).astype(float).tolist()
old = vmap
setacc(at['POSITION'], P[old], 34962); setacc(at['NORMAL'], N[old].astype('<f4'), 34962)
setacc(at['TEXCOORD_0'], nuv.astype('<f4'), 34962); j['accessors'][at['TEXCOORD_0']]['componentType'] = 5126; j['accessors'][at['TEXCOORD_0']].pop('normalized', None)
setacc(at['JOINTS_0'], J[old], 34962); setacc(at['WEIGHTS_0'], W[old], 34962)
i = pr['indices']; big = len(vmap) > 65535
setacc(i, nf.reshape(-1, 1).astype('<u4' if big else '<u2'), 34963); j['accessors'][i]['componentType'] = 5125 if big else 5123
j['images'][0]['bufferView'] = put(png.getvalue()); j['images'][0]['mimeType'] = 'image/png'
j['bufferViews'] = views; j['buffers'] = [{'byteLength': len(out)}]
while len(out) % 4: out.append(0)
j['buffers'][0]['byteLength'] = len(out)
js = json.dumps(j, separators=(',', ':')).encode(); js += b' ' * (-len(js) % 4)
open(dst, 'wb').write(struct.pack('<4sII', b'glTF', 2, 12 + 8 + len(js) + 8 + len(out)) + struct.pack('<I4s', len(js), b'JSON') + js + struct.pack('<I4s', len(out), b'BIN\0') + bytes(out))
