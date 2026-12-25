#!/usr/bin/env python3
"""Tremor RPG: cloth models for the CSQC cloth simulation (client/cl_cloth.qc).

  python3 make_cloth.py <models in> <models out> [preview dir]

Builds two skinned GLBs whose cloth bones are moved every frame by cl_cloth.qc:

  helmet0.glb  Bandit Hood. The old static hood mesh (helmet0.glb in <models in>, kept untouched as the
               source) with its node transform baked into the vertices and a skin added:
                 HoodRoot          rigid part (crown, face opening)
                 HoodRing0..7      8 bones round the mantle that falls over the neck and shoulders
                 HoodPeak          the floppy point at the back of the hood
               Weights: rigid above the chin line, blending into the ring bones (by angle round the hood
               and height) below it, and into HoodPeak towards the tip of the point.

  cape0.glb    Tattered Cape. A generated cloth sheet in the player's model space (made against
               player_m.glb's bind pose), hanging from a collar over the shoulders to just above the knees,
               with a ragged bottom edge (geometry) and holes / frayed edges (alpha-tested texture).
                 CapeRoot                                  model origin
                 CapeRef_Neck / _Spine2 / _LeftArm / _RightArm   unweighted markers at the body's bind
                                                           positions of those bones, so the game can map the
                                                           cape's rest shape onto the wearer's upper body
                                                           without knowing the engine's glTF unit scale
                 Cloth_<row>_<col>                         CAPE_ROWS x CAPE_COLS particles, row 0 = collar
               Each vertex is bilinearly weighted to the 4 particles around it.

Both have every bone directly under the root (cl_cloth.qc sets bones in model space) and a 2-key "Rest"
animation holding the bind pose, so a model drawn without a skeleton object (the paper doll) shows the rest
pose. Needs numpy and Pillow.
"""
import io
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

CAPE_ROWS = 7     # particle rows (row 0 = collar, pinned)  -- must match CLOTH_CAPE_ROWS in cl_cloth.qc
CAPE_COLS = 5     # particle columns                        -- must match CLOTH_CAPE_COLS
# where the particle rows sit down the cape (0 = collar, 1 = bottom): closer together at the top, so the
# cloth follows the curve over the shoulder blades instead of cutting through it
CAPE_ROW_V = (0.0, 0.08, 0.19, 0.34, 0.53, 0.75, 1.0)
MESH_U = 17       # cape mesh columns
MESH_V = 25       # cape mesh rows
HOOD_RING = 8     # mantle bones                            -- must match CLOTH_HOOD_RING


# ------------------------------------------------------------------ glb io

CT = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}


def glb_load(path):
    f = open(path, 'rb').read()
    jl = struct.unpack('<I', f[12:16])[0]
    j = json.loads(f[20:20 + jl])
    off = 20 + jl
    bl = struct.unpack('<I', f[off:off + 4])[0]
    return j, f[off + 8:off + 8 + bl]


def glb_acc(j, b, i):
    a = j['accessors'][i]
    bv = j['bufferViews'][a['bufferView']]
    o = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    dt = CT[a['componentType']]
    n = NC[a['type']]
    arr = np.frombuffer(b, dt, count=a['count'] * n, offset=o)
    return arr.reshape(a['count'], n) if n > 1 else arr


def glb_image(j, b, tex_index):
    img = j['images'][j['textures'][tex_index]['source']]
    bv = j['bufferViews'][img['bufferView']]
    o = bv.get('byteOffset', 0)
    return b[o:o + bv['byteLength']], img.get('mimeType', 'image/png')


def quat_to_mat(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


class GlbWriter:
    def __init__(self):
        self.j = {'asset': {'version': '2.0', 'generator': 'Tremor make_cloth.py'},
                  'buffers': [], 'bufferViews': [], 'accessors': []}
        self.bin = bytearray()

    def view(self, data, target=None):
        while len(self.bin) % 4:
            self.bin += b'\0'
        v = {'buffer': 0, 'byteOffset': len(self.bin), 'byteLength': len(data)}
        if target:
            v['target'] = target
        self.bin += data
        self.j['bufferViews'].append(v)
        return len(self.j['bufferViews']) - 1

    def acc(self, arr, ctype, atype, target=None, minmax=False):
        arr = np.ascontiguousarray(arr, dtype={5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}[ctype])
        a = {'bufferView': self.view(arr.tobytes(), target), 'componentType': ctype,
             'count': int(arr.shape[0]), 'type': atype}
        if minmax:
            a['min'] = [float(v) for v in arr.reshape(arr.shape[0], -1).min(0)]
            a['max'] = [float(v) for v in arr.reshape(arr.shape[0], -1).max(0)]
        self.j['accessors'].append(a)
        return len(self.j['accessors']) - 1

    def save(self, path):
        while len(self.bin) % 4:
            self.bin += b'\0'
        self.j['buffers'] = [{'byteLength': len(self.bin)}]
        js = json.dumps(self.j, separators=(',', ':')).encode()
        while len(js) % 4:
            js += b' '
        total = 12 + 8 + len(js) + 8 + len(self.bin)
        with open(path, 'wb') as f:
            f.write(struct.pack('<III', 0x46546C67, 2, total))
            f.write(struct.pack('<II', len(js), 0x4E4F534A))
            f.write(js)
            f.write(struct.pack('<II', len(self.bin), 0x004E4942))
            f.write(self.bin)


def write_skinned(path, pos, nrm, uv, faces, joints, weights, bones, material, images):
    """bones: list of (name, position) -- bone 0 is the root at the origin, every other bone its child.
    material: glTF material dict whose texture indices refer to `images` (list of (bytes, mime))."""
    w = GlbWriter()
    j = w.j
    # nodes: bones first (0 = root), then the mesh
    nodes = []
    for i, (name, p) in enumerate(bones):
        n = {'name': name}
        if i > 0:
            n['translation'] = [float(v) for v in p]
        nodes.append(n)
    nodes[0]['children'] = list(range(1, len(bones)))
    mesh_node = len(nodes)
    nodes.append({'name': 'Mesh_0', 'mesh': 0, 'skin': 0})
    j['nodes'] = nodes
    j['scenes'] = [{'name': 'Scene', 'nodes': [0, mesh_node]}]
    j['scene'] = 0

    ibm = np.zeros((len(bones), 4, 4), np.float32)
    for i, (_, p) in enumerate(bones):
        m = np.eye(4, dtype=np.float32)
        m[:3, 3] = -np.asarray(p if i > 0 else (0, 0, 0))
        ibm[i] = m.T  # column major
    j['skins'] = [{'name': 'Armature', 'joints': list(range(len(bones))), 'skeleton': 0,
                   'inverseBindMatrices': w.acc(ibm.reshape(len(bones), 16), 5126, 'MAT4')}]

    attrs = {'POSITION': w.acc(pos, 5126, 'VEC3', 34962, True),
             'NORMAL': w.acc(nrm, 5126, 'VEC3', 34962),
             'TEXCOORD_0': w.acc(uv, 5126, 'VEC2', 34962),
             'JOINTS_0': w.acc(joints, 5121 if len(bones) < 256 else 5123, 'VEC4', 34962),
             'WEIGHTS_0': w.acc(weights, 5126, 'VEC4', 34962)}
    idx_type = 5123 if pos.shape[0] < 65536 else 5125
    j['meshes'] = [{'name': 'Mesh_0', 'primitives': [{'attributes': attrs, 'material': 0,
                                                       'indices': w.acc(faces.reshape(-1), idx_type, 'SCALAR', 34963)}]}]
    j['materials'] = [material]
    j['samplers'] = [{'magFilter': 9729, 'minFilter': 9987, 'wrapS': 10497, 'wrapT': 10497}]
    j['images'] = []
    j['textures'] = []
    for data, mime in images:
        j['images'].append({'bufferView': w.view(data), 'mimeType': mime})
        j['textures'].append({'sampler': 0, 'source': len(j['images']) - 1})

    # "Rest": every bone held at its bind position (2 keys so the clip has a length). Not the root: its
    # transform is left to the engine (which may hang its glTF axis conversion on it)
    times = w.acc(np.array([[0.0], [1 / 30]], np.float32), 5126, 'SCALAR', minmax=True)
    chans, samps = [], []
    for i, (_, p) in enumerate(bones):
        if i == 0:
            continue
        t = np.array([p, p], np.float32)
        samps.append({'input': times, 'output': w.acc(t, 5126, 'VEC3'), 'interpolation': 'LINEAR'})
        chans.append({'sampler': len(samps) - 1, 'target': {'node': i, 'path': 'translation'}})
        samps.append({'input': times, 'output': w.acc(np.array([[0, 0, 0, 1], [0, 0, 0, 1]], np.float32), 5126, 'VEC4'),
                      'interpolation': 'LINEAR'})
        chans.append({'sampler': len(samps) - 1, 'target': {'node': i, 'path': 'rotation'}})
    j['animations'] = [{'name': 'Rest', 'channels': chans, 'samplers': samps}]
    w.save(path)


def smoothstep(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


# glTF (x left, y up, z forward for the body) <-> engine model space (x forward, y left, z up)
def to_engine(p):
    p = np.asarray(p)
    return np.stack([p[..., 2], p[..., 0], p[..., 1]], -1)


def from_engine(q):
    q = np.asarray(q)
    return np.stack([q[..., 1], q[..., 2], q[..., 0]], -1)


# ------------------------------------------------------------------ hood

def build_hood(src, dst):
    j, b = glb_load(src)
    if j.get('skins'):
        raise SystemExit('%s is already skinned: run this on the original static hood' % src)
    prim = j['meshes'][0]['primitives'][0]
    P = glb_acc(j, b, prim['attributes']['POSITION']).astype(np.float64)
    N = glb_acc(j, b, prim['attributes']['NORMAL']).astype(np.float64)
    UV = glb_acc(j, b, prim['attributes']['TEXCOORD_0']).astype(np.float32)
    F = glb_acc(j, b, prim['indices']).astype(np.uint32).reshape(-1, 3)

    node = j['nodes'][0]
    R = quat_to_mat(node.get('rotation', [0, 0, 0, 1]))
    S = np.array(node.get('scale', [1, 1, 1]))
    T = np.array(node.get('translation', [0, 0, 0]))
    W = (R @ (P * S).T).T + T                        # baked node transform (a skinned mesh ignores it)
    NW = (R @ (N / S).T).T
    NW /= np.linalg.norm(NW, axis=1, keepdims=True) + 1e-12

    Q = to_engine(W)                                  # analysis in the hood's engine model space: z up
    x, y, z = Q[:, 0], Q[:, 1], Q[:, 2]               # (the face opening looks along -y, the point is at +y)

    # Mantle: everything below the chin line, bones round it at z = -0.11
    cy = 0.055
    ring_z = -0.11
    ang = np.arctan2(y - cy, x)                       # angle round the hood's vertical axis
    rad = np.hypot(x, y - cy)
    sl = np.abs(z - ring_z) < 0.025
    ring = []
    for k in range(HOOD_RING):
        a = 2 * math.pi * k / HOOD_RING
        d = np.abs((ang[sl] - a + math.pi) % (2 * math.pi) - math.pi)
        rr = np.percentile(rad[sl][d < math.pi / HOOD_RING], 85)
        ring.append((rr * math.cos(a), cy + rr * math.sin(a), ring_z))
    peak = (0.0, 0.215, 0.205)

    t_m = smoothstep((-0.03 - z) / 0.11)             # 0 at the chin line, 1 at the hem
    f = (ang % (2 * math.pi)) / (2 * math.pi / HOOD_RING)
    k0 = np.floor(f).astype(int) % HOOD_RING
    k1 = (k0 + 1) % HOOD_RING
    fr = f - np.floor(f)
    t_p = smoothstep((y - 0.18) / 0.06) * smoothstep((z - 0.17) / 0.05) * 0.8  # only the tip of the point, never all of it
    t_p = np.minimum(t_p, 1 - t_m)

    joints = np.stack([np.zeros_like(k0), 1 + k0, 1 + k1, np.full_like(k0, 1 + HOOD_RING)], 1)
    weights = np.stack([1 - t_m - t_p, t_m * (1 - fr), t_m * fr, t_p], 1)
    weights /= weights.sum(1, keepdims=True)

    bones = [('HoodRoot', (0, 0, 0))]
    bones += [('HoodRing%d' % k, from_engine(p)) for k, p in enumerate(ring)]
    bones += [('HoodPeak', from_engine(peak))]

    mat = json.loads(json.dumps(j['materials'][0]))
    # keep the original textures, renumbered in our own order
    old_tex = []
    for key in ('normalTexture',):
        if key in mat:
            old_tex.append(mat[key]['index'])
    bc = mat.get('pbrMetallicRoughness', {}).get('baseColorTexture')
    if bc:
        old_tex.append(bc['index'])
    images = []
    remap = {}
    for t in old_tex:
        if t not in remap:
            remap[t] = len(images)
            images.append(glb_image(j, b, t))
    if 'normalTexture' in mat:
        mat['normalTexture']['index'] = remap[mat['normalTexture']['index']]
    if bc:
        bc['index'] = remap[bc['index']]

    write_skinned(dst, W.astype(np.float32), NW.astype(np.float32), UV, F, joints.astype(np.uint8),
                  weights.astype(np.float32), bones, mat, images)
    print('hood: %d verts, %d tris, %d bones, mantle verts %d, peak verts %d -> %s'
          % (len(W), len(F), len(bones), int((t_m > 0.01).sum()), int((t_p > 0.01).sum()), dst))
    return dict(W=W, F=F, NW=NW, UV=UV, joints=joints, weights=weights, bones=bones, Q=Q, t_m=t_m, t_p=t_p)


# ------------------------------------------------------------------ cape

# Body bind positions (player_m.glb, glTF metres), read from the file in build_cape
REF_BONES = ('mixamorig:Neck', 'mixamorig:Spine2', 'mixamorig:LeftArm', 'mixamorig:RightArm')


def node_globals(j):
    nodes = j['nodes']
    par = {}
    for i, n in enumerate(nodes):
        for c in n.get('children', []):
            par[c] = i
    G = {}

    def g(i):
        if i in G:
            return G[i]
        n = nodes[i]
        M = np.eye(4)
        if 'matrix' in n:
            M = np.array(n['matrix']).reshape(4, 4).T
        else:
            M[:3, :3] = quat_to_mat(n.get('rotation', [0, 0, 0, 1])) * np.array(n.get('scale', [1, 1, 1]))
            M[:3, 3] = n.get('translation', [0, 0, 0])
        if i in par:
            M = g(par[i]) @ M
        G[i] = M
        return M
    for i in range(len(nodes)):
        g(i)
    return G


def cape_shape(u, v):
    """Rest position (glTF metres, player space: x left, y up, z forward) for u in [-1, 1] across the cape
    (u = -1 on the wearer's right) and v in [0, 1] from the collar down."""
    u = np.asarray(u, float)
    v = np.asarray(v, float)
    # collar: an arc round the back of the neck, resting on the shoulders
    th = u * math.radians(72)
    cx = 0.19 * np.sin(th)
    cz = -0.12 - 0.06 * np.cos(th)               # round the back of the neck and the back of the shoulders
    cyy = 1.505 - 0.012 * np.abs(np.sin(th))      # on top of the padded shoulders
    # hanging part: wider, clear of the shoulder blades, wrapping a little round the sides
    hw = 0.215 + 0.09 * v
    hx = hw * u
    hz = -0.245 - 0.01 * v + 0.05 * (1 - np.cos(u * math.pi / 2))   # clear of the shoulder blades; sides stay behind the arms
    hy = 1.49 - 0.86 * v                         # to just above the knees
    s = smoothstep(v / 0.18)
    x = cx + (hx - cx) * s
    y = cyy + (hy - cyy) * s
    z = cz + (hz - cz) * s
    return np.stack([x, y, z], -1)


def cape_texture(w=512, h=1024, seed=7):
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)

    def noise(scale, octaves=4):
        acc = np.zeros((h, w), np.float32)
        amp = 1.0
        tot = 0
        for o in range(octaves):
            gs = (max(2, int(w / scale * 2 ** o)), max(2, int(h / scale * 2 ** o)))
            small = rng.random((gs[1], gs[0])).astype(np.float32)
            big = np.array(Image.fromarray((small * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC), np.float32) / 255
            acc += big * amp
            tot += amp
            amp *= 0.5
        return acc / tot

    base = np.array([150, 52, 40], np.float32)         # faded madder-red wool (brighter: the first one read as black in game)
    n1 = noise(96)
    n2 = noise(24, 3)
    col = base[None, None, :] * (0.78 + 0.45 * n1[..., None]) * (0.9 + 0.2 * n2[..., None])
    # weave
    weave = 0.93 + 0.07 * (np.sin(xx * 1.9) * np.sin(yy * 1.9))
    col *= weave[..., None]
    # vertical folds / sun-faded streaks
    streak = 0.92 + 0.12 * np.sin(xx / w * math.pi * 7 + n1 * 3)
    col *= streak[..., None]
    # grime and wear: darker and browner towards the bottom
    v = yy / h
    grime = smoothstep((v - 0.45) / 0.55)
    dirt = np.array([60, 46, 34], np.float32)
    col = col * (1 - 0.35 * grime[..., None]) + dirt * (0.35 * grime[..., None]) * (0.8 + 0.6 * n2[..., None])
    # collar hem: a darker folded band with running stitches
    hem = (yy < 46).astype(np.float32)
    col *= (1 - 0.35 * hem[..., None])
    col[40:46, :, :] *= 0.6
    for sx in range(6, w, 18):
        col[22:26, sx:sx + 9, :] = [150, 128, 96]
    # side hems
    col[:, :10, :] *= 0.75
    col[:, -10:, :] *= 0.75

    img = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), 'RGB')
    d = ImageDraw.Draw(img)
    # a crude patch, stitched on
    px, py = int(w * 0.58), int(h * 0.36)
    d.polygon([(px, py), (px + 92, py + 6), (px + 88, py + 104), (px - 4, py + 98)], fill=(84, 70, 52))
    for k in range(0, 92, 10):
        d.line([(px + k, py + 2), (px + k + 4, py + 10)], fill=(170, 150, 110), width=2)
        d.line([(px + k, py + 96), (px + k + 4, py + 104)], fill=(170, 150, 110), width=2)
    for k in range(0, 96, 10):
        d.line([(px - 2, py + k), (px + 6, py + k + 4)], fill=(170, 150, 110), width=2)
        d.line([(px + 84, py + k), (px + 92, py + k + 4)], fill=(170, 150, 110), width=2)
    # a long mended tear
    tx = int(w * 0.27)
    pts = [(tx + int(8 * math.sin(k * 0.7)), int(h * 0.18) + k * 9) for k in range(28)]
    d.line(pts, fill=(40, 22, 18), width=3)
    for (x0, y0) in pts[::2]:
        d.line([(x0 - 7, y0 - 3), (x0 + 7, y0 + 3)], fill=(150, 130, 96), width=2)
    rgb = np.array(img, np.float32)

    # alpha: holes (more of them low down and at the edges) and a frayed, ragged bottom
    alpha = np.ones((h, w), np.float32)
    for _ in range(14):
        vy = rng.beta(2.6, 1.4)
        cx_ = rng.random() * w
        if rng.random() < 0.35:
            cx_ = rng.choice([rng.random() * 40, w - rng.random() * 40])
        cy_ = vy * h
        if cy_ < 90:
            continue
        rx = 4 + rng.random() * 10 * (0.5 + vy)
        ry = rx * (1.2 + rng.random() * 1.6)
        rim = np.hypot((xx - cx_) / rx, (yy - cy_) / ry) + (noise(8, 2) - 0.5) * 0.9
        alpha *= np.clip((rim - 1) * 4, 0, 1)
        # scorched / frayed rim round the hole
        rgb *= (0.8 + 0.2 * np.clip((rim - 1) * 2.5, 0, 1))[..., None]
    fray = noise(10, 3)
    bottom = smoothstep((v - 0.9) / 0.10)
    alpha *= np.clip(1 - (bottom * 1.25 - fray * 0.55), 0, 1) > 0.5
    # frayed side edges
    edge = np.minimum(xx, w - 1 - xx) / 14
    alpha *= np.clip(edge + fray * 1.2 - 0.35, 0, 1) > 0.25
    alpha[:60, :] = 1                                  # the collar is whole
    a8 = (np.clip(alpha, 0, 1) * 255).astype(np.uint8)
    # loose threads darken the edge of every cut
    blur = np.array(Image.fromarray(a8).filter(ImageFilter.GaussianBlur(3)), np.float32) / 255
    rgb *= (0.8 + 0.2 * blur)[..., None]
    out = np.dstack([np.clip(rgb, 0, 255).astype(np.uint8), a8])
    return Image.fromarray(out, 'RGBA')


def build_cape(body_path, dst, tex_preview=None, seed=11, tex=None, name='TatteredCape', length=None):
    """tex / name / length: other capes on the same bones (make_capes.py); the defaults are the Tattered Cape."""
    jb, _ = glb_load(body_path)
    G = node_globals(jb)
    names = {n.get('name'): i for i, n in enumerate(jb['nodes'])}
    refs = {k: G[names[k]][:3, 3] for k in REF_BONES}

    rng = np.random.default_rng(seed)
    # particles
    pu = np.linspace(-1, 1, CAPE_COLS)
    pv = np.array(CAPE_ROW_V)
    PU, PV = np.meshgrid(pu, pv)
    part = cape_shape(PU, PV)                                  # (rows, cols, 3)

    # mesh: every column has its own length, so the bottom edge is ragged
    mu = np.linspace(-1, 1, MESH_U)
    if length is None:
        length = np.ones(MESH_U)
        for i in range(MESH_U):
            length[i] = 1 - (0.05 + 0.11 * rng.random()) * (1 if i % 2 else 0.35)
        length[0] = min(length[0], 0.9)
        length[-1] = min(length[-1], 0.88)
    verts, uvs, js, ws = [], [], [], []
    for r in range(MESH_V):
        for c in range(MESH_U):
            u = mu[c]
            v = r / (MESH_V - 1) * length[c]
            verts.append(cape_shape(u, v))
            uvs.append(((u + 1) / 2, v))
            fu = (u + 1) / 2 * (CAPE_COLS - 1)
            c0 = min(int(fu), CAPE_COLS - 2)
            r0 = min(int(np.searchsorted(pv, v, side='right')) - 1, CAPE_ROWS - 2)
            a = fu - c0
            bb = (v - pv[r0]) / (pv[r0 + 1] - pv[r0])
            ids = [(r0, c0), (r0, c0 + 1), (r0 + 1, c0), (r0 + 1, c0 + 1)]
            wt = [(1 - a) * (1 - bb), a * (1 - bb), (1 - a) * bb, a * bb]
            js.append([5 + rr * CAPE_COLS + cc for rr, cc in ids])
            ws.append(wt)
    V = np.array(verts)
    faces = []
    for r in range(MESH_V - 1):
        for c in range(MESH_U - 1):
            i0 = r * MESH_U + c
            faces.append((i0, i0 + MESH_U, i0 + 1))
            faces.append((i0 + 1, i0 + MESH_U, i0 + MESH_U + 1))
    F = np.array(faces, np.uint32)
    # normals (facing out, away from the back)
    Nm = np.zeros_like(V)
    tri = V[F]
    fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    for k in range(3):
        np.add.at(Nm, F[:, k], fn)
    Nm /= np.linalg.norm(Nm, axis=1, keepdims=True) + 1e-12
    if Nm[:, 2].mean() > 0:            # should point backwards (-z)
        F = F[:, ::-1].copy()
        Nm = -Nm

    bones = [('CapeRoot', (0, 0, 0))]
    bones += [('CapeRef_' + k.split(':')[1], refs[k]) for k in REF_BONES]
    for r in range(CAPE_ROWS):
        for c in range(CAPE_COLS):
            bones.append(('Cloth_%d_%d' % (r, c), part[r, c]))

    if tex is None:
        tex = cape_texture()
    if tex_preview:
        tex.save(tex_preview)
    buf = io.BytesIO()
    tex.save(buf, 'PNG', optimize=True)
    mat = {'name': name, 'doubleSided': True, 'alphaMode': 'MASK', 'alphaCutoff': 0.5,
           'pbrMetallicRoughness': {'baseColorTexture': {'index': 0}, 'metallicFactor': 0, 'roughnessFactor': 0.95}}
    write_skinned(dst, V.astype(np.float32), Nm.astype(np.float32), np.array(uvs, np.float32), F,
                  np.array(js, np.uint8), np.array(ws, np.float32), bones, mat, [(buf.getvalue(), 'image/png')])
    print('cape: %d verts, %d tris, %d bones -> %s' % (len(V), len(F), len(bones), dst))
    return dict(V=V, F=F, N=Nm, UV=np.array(uvs), part=part, refs=refs, tex=tex)


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)
    src, out = sys.argv[1], sys.argv[2]
    prev = sys.argv[3] if len(sys.argv) > 3 else None
    os.makedirs(out, exist_ok=True)
    if prev:
        os.makedirs(prev, exist_ok=True)
    build_hood(os.path.join(src, 'helmet0.glb'), os.path.join(out, 'helmet0.glb'))
    build_cape(os.path.join(src, 'player_m.glb'), os.path.join(out, 'cape0.glb'),
               os.path.join(prev, 'cape_texture.png') if prev else None)


if __name__ == '__main__':
    main()
