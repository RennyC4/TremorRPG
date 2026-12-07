#!/usr/bin/env python3
"""Tremor RPG: Padded Greaves, skinned to the player rigs.

Builds models/greaves0.glb (male, from player_m.glb) and models/greaves0_f.glb (female, from
player_f.glb). Each output is a copy of the body file with only the mesh, material and texture
swapped: nodes, skin, inverse bind matrices and animations are the body's, so the bone list matches
the wearer exactly (same scheme as armor0 / armor0_f, see the padded-armor-skinning project doc).

How the mesh is made, per leg:
  - a tube along the leg bones (UpLeg -> Leg -> Foot), 64 segments around, a ring every 7 mm;
  - each tube vertex is a ray from the bone axis to the *nearest* body triangle (so tunic flaps and
    the other leg are ignored), pushed out 1 cm plus the padding relief: quilted pillows, a domed
    leather knee cop, two strap bands with buckles on the outside, rolled hems at both ends;
  - the top edge is cut on a slant (high on the hip, low at the groin), the bottom ends 19 cm above
    the ankle (over the female boot shaft, at the top of the male boot);
  - skin weights come from the hit triangle's vertices (barycentric), then are smoothed over the tube
    and cut to the top 4 influences;
  - texture (1024x1024 JPEG) is painted in the same (around, along) space as the relief, so stitches
    sit in the relief's creases.

Run: python3 make_greaves.py <models dir in> <models dir out> [preview dir]
Needs numpy, scipy, Pillow.
"""
import copy
import io
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

# ------------------------------------------------------------------ GLB io

CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
CT_INV = {np.dtype(v): k for k, v in CT.items()}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT2': 4, 'MAT3': 9, 'MAT4': 16}
NC_INV = {1: 'SCALAR', 2: 'VEC2', 3: 'VEC3', 4: 'VEC4', 16: 'MAT4'}


def glb_load(path):
    b = open(path, 'rb').read()
    assert b[:4] == b'glTF', path
    off = 12
    js = None
    binc = b''
    while off < len(b):
        ln, typ = struct.unpack('<II', b[off:off + 8])
        d = b[off + 8:off + 8 + ln]
        if typ == 0x4E4F534A:
            js = json.loads(d)
        elif typ == 0x004E4942:
            binc = d
        off += 8 + ln
    return js, binc


def acc_raw(js, binc, i):
    """Accessor data, raw component type (no normalisation)."""
    a = js['accessors'][i]
    bv = js['bufferViews'][a['bufferView']]
    n = NC[a['type']]
    dt = np.dtype(CT[a['componentType']])
    off = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    isz = dt.itemsize * n
    stride = bv.get('byteStride', 0) or isz
    cnt = a['count']
    raw = np.frombuffer(binc, dtype=np.uint8, count=stride * (cnt - 1) + isz, offset=off)
    rows = np.lib.stride_tricks.as_strided(raw, (cnt, isz), (stride, 1)).copy()
    return rows.view(dt).reshape(cnt, n)


def acc_f(js, binc, i):
    a = js['accessors'][i]
    arr = acc_raw(js, binc, i)
    if a.get('normalized'):
        arr = arr.astype(np.float32) / np.iinfo(arr.dtype).max
    return arr


def tex_image(js, binc, mat=0):
    t = js['materials'][mat]['pbrMetallicRoughness']['baseColorTexture']['index']
    im = js['images'][js['textures'][t]['source']]
    bv = js['bufferViews'][im['bufferView']]
    o = bv.get('byteOffset', 0)
    return Image.open(io.BytesIO(binc[o:o + bv['byteLength']])).convert('RGB')


class GlbWriter:
    def __init__(self):
        self.bin = bytearray()
        self.views = []
        self.accs = []

    def view(self, data, target=None):
        while len(self.bin) % 4:
            self.bin.append(0)
        v = {'buffer': 0, 'byteOffset': len(self.bin), 'byteLength': len(data)}
        if target:
            v['target'] = target
        self.bin += data
        self.views.append(v)
        return len(self.views) - 1

    def acc(self, arr, target=None, minmax=False, normalized=False):
        arr = np.ascontiguousarray(arr)
        if arr.ndim == 1:
            arr = arr[:, None]
        a = {'bufferView': self.view(arr.tobytes(), target),
             'componentType': CT_INV[arr.dtype], 'count': int(arr.shape[0]),
             'type': NC_INV[arr.shape[1]]}
        if normalized:
            a['normalized'] = True
        if minmax:
            a['min'] = [float(x) for x in arr.min(0)]
            a['max'] = [float(x) for x in arr.max(0)]
        self.accs.append(a)
        return len(self.accs) - 1


def build_glb(body_js, body_bin, P, N, UV, J, W, F, jpeg, out_path):
    """Body file with the mesh, material and image replaced. Unused data is dropped."""
    js = copy.deepcopy(body_js)
    w = GlbWriter()
    remap = {}

    def keep(i):
        if i not in remap:
            a = body_js['accessors'][i]
            arr = acc_raw(body_js, body_bin, i)
            k = w.acc(arr, normalized=a.get('normalized', False))
            for key in ('min', 'max'):
                if key in a:
                    w.accs[k][key] = a[key]
            remap[i] = k
        return remap[i]

    for sk in js.get('skins', []):
        if 'inverseBindMatrices' in sk:
            sk['inverseBindMatrices'] = keep(sk['inverseBindMatrices'])
    for an in js.get('animations', []):
        for s in an['samplers']:
            s['input'] = keep(s['input'])
            s['output'] = keep(s['output'])

    prim = {'attributes': {
        'POSITION': w.acc(P.astype(np.float32), 34962, minmax=True),
        'NORMAL': w.acc(N.astype(np.float32), 34962),
        'TEXCOORD_0': w.acc(UV.astype(np.float32), 34962),
        'JOINTS_0': w.acc(J.astype(np.uint8), 34962),
        'WEIGHTS_0': w.acc(W.astype(np.float32), 34962)},
        'indices': w.acc(F.reshape(-1).astype(np.uint32), 34963),
        'material': 0, 'mode': 4}
    js['meshes'] = [{'name': 'PaddedGreaves', 'primitives': [prim]}]
    mesh_node = [i for i, n in enumerate(js['nodes']) if 'mesh' in n]
    assert len(mesh_node) == 1
    js['nodes'][mesh_node[0]]['mesh'] = 0

    mat = copy.deepcopy(body_js['materials'][0])
    mat['name'] = 'padded_greaves'
    mat['pbrMetallicRoughness'] = {'baseColorTexture': {'index': 0}, 'metallicFactor': 0, 'roughnessFactor': 0}
    mat['doubleSided'] = True
    js['materials'] = [mat]
    js['images'] = [{'name': 'padded_greaves', 'mimeType': 'image/jpeg', 'bufferView': w.view(jpeg)}]
    js['textures'] = [{'source': 0, 'sampler': 0}]
    if not js.get('samplers'):
        js['samplers'] = [{'magFilter': 9729, 'minFilter': 9987}]
    js['samplers'] = js['samplers'][:1]

    js['accessors'] = w.accs
    js['bufferViews'] = w.views
    while len(w.bin) % 4:
        w.bin.append(0)
    js['buffers'] = [{'byteLength': len(w.bin)}]

    jb = json.dumps(js, separators=(',', ':')).encode()
    while len(jb) % 4:
        jb += b' '
    total = 12 + 8 + len(jb) + 8 + len(w.bin)
    with open(out_path, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, total))
        f.write(struct.pack('<II', len(jb), 0x4E4F534A))
        f.write(jb)
        f.write(struct.pack('<II', len(w.bin), 0x004E4942))
        f.write(w.bin)


# ------------------------------------------------------------------ design (meters, in body mesh space)

NSEG = 64            # segments around a leg
RING = 0.007         # ring spacing along the leg
OFFSET = 0.010       # gap between skin and padding
QUILT_COLS = 10      # quilt channels around the leg
QUILT_ROW = 0.062    # quilt pillow height along the leg
PUFF = 0.0055        # pillow height
HEM = 0.022          # rolled hem width
STRAP_W = 0.030      # strap width
KNEE_T = 0.075       # knee cop half height (along the leg)
KNEE_A = 0.95        # knee cop half width (radians around)
KNEE_H = 0.011       # knee cop dome height
ANKLE_GAP = 0.19     # greaves end this far above the ankle joint

# theta: 0 = front (+z), +pi/2 = the outside of the leg, -pi/2 = inside (groin side), pi = back
SEAM = -0.75 * math.pi  # texture seam at the back of the inner thigh


class Design:
    """Where things are, in (t along the leg from the hip joint, theta around). Shared by relief and paint."""

    def __init__(self, thigh, shin):
        self.thigh = thigh
        self.t_out = 0.07 * thigh      # top edge on the hip side
        self.t_in = 0.24 * thigh       # top edge at the groin
        self.t_bot = thigh + shin - ANKLE_GAP
        self.t_knee = thigh + 0.004
        self.strap1 = 0.55 * thigh                  # mid thigh
        self.strap2 = thigh + 0.42 * (self.t_bot - thigh)  # calf
        self.t_min = self.t_out
        self.t_max = self.t_bot

    def t_top(self, th):
        mid = 0.5 * (self.t_out + self.t_in)
        amp = 0.5 * (self.t_in - self.t_out)
        return mid - amp * np.sin(th)

    def regions(self, t, th):
        """dict of masks / coordinates for the relief and paint"""
        th = np.asarray(th, dtype=np.float64)
        t = np.asarray(t, dtype=np.float64)
        top = self.t_top(th)
        r = {}
        r['hem_top'] = np.clip(1 - (t - top) / HEM, 0, 1) * (t >= top - 1e-6)
        r['hem_bot'] = np.clip(1 - (self.t_bot - t) / HEM, 0, 1)
        d1 = np.abs(t - self.strap1) / (STRAP_W * 0.5)
        d2 = np.abs(t - self.strap2) / (STRAP_W * 0.5)
        r['strap_d'] = np.minimum(d1, d2)   # < 1 inside a strap
        thw = np.angle(np.exp(1j * th))     # wrapped to -pi..pi
        kd = np.sqrt(((t - self.t_knee) / KNEE_T) ** 2 + (thw / KNEE_A) ** 2)
        r['knee_d'] = kd                     # < 1 on the knee cop
        # quilt cells (around, along), measured from the knee so the pattern frames the knee cop
        u = (th - SEAM) / (2 * math.pi) % 1.0
        qa = u * QUILT_COLS
        qt = (t - self.t_knee) / QUILT_ROW
        r['qa'] = qa
        r['qt'] = qt
        r['u'] = u
        r['thw'] = thw
        return r

    def relief(self, t, th):
        r = self.regions(t, th)
        fa = r['qa'] % 1.0
        ft = r['qt'] % 1.0
        pillow = (np.sin(math.pi * fa) ** 0.55) * (np.sin(math.pi * ft) ** 0.55) * PUFF
        flat = np.zeros_like(pillow)
        # straps sit on top of the padding and press it flat under them
        s_in = r['strap_d'] < 1
        s_near = np.clip(1.6 - r['strap_d'], 0, 1)
        h = pillow * (1 - s_near) + 0.0045 * s_in
        # knee cop: leather dome
        k = r['knee_d']
        dome = KNEE_H * np.sqrt(np.clip(1 - k ** 2, 0, 1)) + 0.003 * (k < 1)
        kb = np.clip((1.15 - k) / 0.15, 0, 1)
        h = h * (1 - kb) + np.maximum(dome, h * (1 - kb)) * kb
        # rolled hems
        for key in ('hem_top', 'hem_bot'):
            m = r[key]
            roll = 0.004 * np.sin(math.pi * np.clip(m, 0, 1)) + 0.002 * (m > 0)
            h = h * (1 - (m > 0)) + roll * (m > 0)
        return h + flat


# ------------------------------------------------------------------ geometry

def joint_positions(js, binc):
    sk = js['skins'][0]
    ibm = acc_f(js, binc, sk['inverseBindMatrices']).reshape(-1, 4, 4)
    names = [js['nodes'][j]['name'].split(':')[-1] for j in sk['joints']]
    pos = {}
    for i, n in enumerate(names):
        m = np.linalg.inv(ibm[i].T)
        pos[n] = m[:3, 3].astype(np.float64)
    return names, pos


def ray_tri_nearest(orig, dirs, V0, E1, E2):
    """nearest positive hit per ray. returns dist (inf = miss), tri index, barycentric (u, v)"""
    n = len(dirs)
    best = np.full(n, np.inf)
    bi = np.full(n, -1)
    bu = np.zeros(n)
    bv = np.zeros(n)
    if len(V0) == 0:
        return best, bi, bu, bv
    for s in range(0, len(V0), 4096):
        v0 = V0[s:s + 4096]
        e1 = E1[s:s + 4096]
        e2 = E2[s:s + 4096]
        p = np.cross(dirs[:, None, :], e2[None])           # n, m, 3
        det = np.einsum('nmk,mk->nm', p, e1)
        ok = np.abs(det) > 1e-12
        inv = np.where(ok, 1.0 / np.where(ok, det, 1), 0)
        tv = orig[:, None, :] - v0[None]
        u = np.einsum('nmk,nmk->nm', tv, p) * inv
        q = np.cross(tv, e1[None])
        v = np.einsum('nk,nmk->nm', dirs, q) * inv
        d = np.einsum('mk,nmk->nm', e2, q) * inv
        hit = ok & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (d > 1e-5)
        d = np.where(hit, d, np.inf)
        j = np.argmin(d, axis=1)
        dj = d[np.arange(n), j]
        better = dj < best
        best[better] = dj[better]
        bi[better] = j[better] + s
        bu[better] = u[np.arange(n), j][better]
        bv[better] = v[np.arange(n), j][better]
    return best, bi, bu, bv


def build_leg(side, body, design, jpos, nj):
    P, F, JW = body['P'], body['F'], body['JW']
    pre = 'Left' if side > 0 else 'Right'
    H = jpos[pre + 'UpLeg']
    K = jpos[pre + 'Leg']
    A = jpos[pre + 'Foot']
    d1 = (K - H) / np.linalg.norm(K - H)
    d2 = (A - K) / np.linalg.norm(A - K)
    thigh = np.linalg.norm(K - H)

    def centre(t):
        t = np.asarray(t, dtype=np.float64)[..., None]
        c = np.where(t <= thigh, H + d1 * t, K + d2 * (t - thigh))
        # smooth tangent round the knee
        b = np.clip((t - (thigh - 0.05)) / 0.10, 0, 1)
        d = d1 * (1 - b) + d2 * b
        d = d / np.linalg.norm(d, axis=-1, keepdims=True)
        return c, d

    # candidate body triangles: this leg's side, between the boot and the waist
    tc = P[F].mean(1)
    ylo = A[1] + ANKLE_GAP - 0.08
    yhi = H[1] + 0.14
    cand = (tc[:, 1] > ylo) & (tc[:, 1] < yhi) & (tc[:, 0] * side > -0.004) & (np.abs(tc[:, 0]) < 0.32)
    tri = np.nonzero(cand)[0]
    V0 = P[F[tri, 0]]
    E1 = P[F[tri, 1]] - V0
    E2 = P[F[tri, 2]] - V0

    # grid: rows go from the slanted top edge down to the bottom
    th = SEAM + np.linspace(0, 2 * math.pi, NSEG + 1)          # seam column duplicated
    top = design.t_top(th)
    nrow = int(math.ceil((design.t_bot - design.t_in) / RING)) + 1
    nrow = max(nrow, int(math.ceil((design.t_bot - design.t_out) / RING)) + 1)
    s = np.linspace(0, 1, nrow)
    T = top[None, :] * (1 - s[:, None]) + design.t_bot * s[:, None]   # nrow x ncol

    ncol = NSEG + 1
    C, D = centre(T)
    fwd = np.array([0.0, 0.0, 1.0])
    f = fwd - (D @ fwd)[..., None] * D
    f /= np.linalg.norm(f, axis=-1, keepdims=True)
    o = np.cross(D, f)                       # for the left leg this points to +x (outside)
    if (o[..., 0].mean() * side) < 0:
        o = -o
    dirs = np.cos(th)[None, :, None] * f + np.sin(th)[None, :, None] * o

    R = np.full(T.shape, np.nan)
    hit_tri = np.full(T.shape, -1)
    hit_u = np.zeros(T.shape)
    hit_v = np.zeros(T.shape)
    for i in range(nrow):
        # only triangles near this ring
        near = np.abs((V0 - C[i, 0]) @ D[i, 0]) < 0.09
        idx = np.nonzero(near)[0]
        dist, ti, bu, bv = ray_tri_nearest(C[i], dirs[i], V0[idx], E1[idx], E2[idx])
        ok = np.isfinite(dist) & (dist < 0.16)
        R[i, ok] = dist[ok]
        hit_tri[i, ok] = tri[idx[ti[ok]]]
        hit_u[i, ok] = bu[ok]
        hit_v[i, ok] = bv[ok]
    miss = np.isnan(R)
    # fill misses from neighbours (around first, then along)
    if miss.any():
        filled = R.copy()
        for _ in range(200):
            m = np.isnan(filled)
            if not m.any():
                break
            acc = np.zeros_like(filled)
            cnt = np.zeros_like(filled)
            for di, dj in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                sh = np.roll(filled, (di, dj), axis=(0, 1))
                if di == 1:
                    sh[0] = np.nan
                if di == -1:
                    sh[-1] = np.nan
                g = ~np.isnan(sh)
                acc[g] += sh[g]
                cnt[g] += 1
            upd = m & (cnt > 0)
            filled[upd] = acc[upd] / cnt[upd]
        R = filled
    # smooth (the body mesh is low poly), never sink more than 2 mm into it
    Rw = np.concatenate([R[:, :-1]] * 3, axis=1)
    Rs = ndimage.gaussian_filter(Rw, sigma=(1.2, 1.0), mode='nearest')[:, NSEG:2 * NSEG]
    Rs = np.concatenate([Rs, Rs[:, :1]], axis=1)
    Rs = np.maximum(Rs, R - 0.002)

    # the top of the thigh: never closer to the axis than the body allows, cap bulges from tunic flaps
    H_ = design.relief(T, th[None, :] + 0 * T)
    rad = Rs + OFFSET + H_
    V = C + dirs * rad[..., None]

    # folded lips at both ends (the inside of the hems)
    lip_top = C[0] + dirs[0] * (Rs[0] + OFFSET * 0.25)[:, None] + D[0] * 0.006
    lip_bot = C[-1] + dirs[-1] * (Rs[-1] + OFFSET * 0.25)[:, None] - D[-1] * 0.006
    V = np.concatenate([lip_top[None], V, lip_bot[None]], axis=0)
    T_ = np.concatenate([T[:1] + 0.006, T, T[-1:] - 0.006], axis=0)

    # weights: barycentric from the hit triangle, then diffused over the grid
    Wg = np.zeros(T.shape + (nj,))
    valid = hit_tri >= 0
    ii, jj = np.nonzero(valid)
    tri_v = F[hit_tri[ii, jj]]
    bu = hit_u[ii, jj][:, None]
    bv = hit_v[ii, jj][:, None]
    Wg[ii, jj] = JW[tri_v[:, 0]] * (1 - bu - bv) + JW[tri_v[:, 1]] * bu + JW[tri_v[:, 2]] * bv
    known = valid.copy()
    for it in range(40):
        Wn = Wg.copy()
        acc = np.zeros_like(Wg)
        cnt = np.zeros(T.shape)
        for di, dj in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            sh = np.roll(Wg, (di, dj), axis=(0, 1))
            k = np.roll(known, (di, dj), axis=(0, 1))
            if di == 1:
                k[0] = False
            if di == -1:
                k[-1] = False
            acc[k] += sh[k]
            cnt[k] += 1
        avg = np.where(cnt[..., None] > 0, acc / np.maximum(cnt, 1)[..., None], 0)
        # unknown: take the neighbour average; known: light smoothing
        Wn[~known] = avg[~known]
        sm = known & (cnt > 0)
        Wn[sm] = 0.6 * Wg[sm] + 0.4 * avg[sm]
        known = known | (cnt > 0)
        Wg = Wn
    Wg[:, -1] = Wg[:, 0]
    Wg = np.concatenate([Wg[:1], Wg, Wg[-1:]], axis=0)

    # uv: u around (seam at the back of the inner thigh), v along the leg
    u = np.linspace(0, 1, ncol)[None, :].repeat(V.shape[0], 0)
    v = (T_ - design.t_min) / (design.t_max - design.t_min)
    if side < 0:
        pass  # theta already mirrored through `o`, the texture reads the same on both legs

    rows = V.shape[0]
    idx = np.arange(rows * ncol).reshape(rows, ncol)
    a = idx[:-1, :-1].ravel()
    b = idx[:-1, 1:].ravel()
    c = idx[1:, :-1].ravel()
    d = idx[1:, 1:].ravel()
    Fq = np.concatenate([np.stack([a, c, b], 1), np.stack([b, c, d], 1)])
    Vf = V.reshape(-1, 3)
    # outward winding check
    n = np.cross(Vf[Fq[:, 1]] - Vf[Fq[:, 0]], Vf[Fq[:, 2]] - Vf[Fq[:, 0]])
    cen = C.reshape(-1, 3).mean(0)
    mid_rows = slice(len(Fq) // 4, 3 * len(Fq) // 4)
    outdir = Vf[Fq[:, 0]] - np.concatenate([C[:1], C, C[-1:]]).reshape(-1, 3)[Fq[:, 0]]
    if (np.einsum('ij,ij->i', n[mid_rows], outdir[mid_rows]) < 0).mean() > 0.5:
        Fq = Fq[:, [0, 2, 1]]
    return {'V': Vf, 'UV': np.stack([u.ravel(), v.ravel()], 1), 'W': Wg.reshape(-1, nj), 'F': Fq,
            'T': T, 'th': th, 'grid': (rows, ncol), 'miss': int(miss.sum()), 'n': int(miss.size)}


def vertex_normals(V, F, grid_list):
    N = np.zeros_like(V)
    fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    for k in range(3):
        np.add.at(N, F[:, k], fn)
    # weld the seam columns
    off = 0
    for rows, ncol in grid_list:
        for r in range(rows):
            a = off + r * ncol
            b = a + ncol - 1
            s = N[a] + N[b]
            N[a] = s
            N[b] = s
        off += rows * ncol
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
    return N


def top4(W):
    idx = np.argsort(-W, axis=1)[:, :4]
    w = np.take_along_axis(W, idx, 1)
    w = np.clip(w, 0, None)
    w[w < 0.01] = 0
    s = w.sum(1, keepdims=True)
    w = np.where(s > 0, w / np.maximum(s, 1e-9), np.array([1, 0, 0, 0]))
    idx = np.where(w > 0, idx, 0)
    return idx.astype(np.uint8), w.astype(np.float32)


# ------------------------------------------------------------------ texture

def fbm(shape, seed, octaves=5, base=8):
    rng = np.random.default_rng(seed)
    h, w = shape
    out = np.zeros(shape)
    amp = 1.0
    tot = 0
    for o in range(octaves):
        n = base * 2 ** o
        g = rng.standard_normal((n, n))
        g = np.concatenate([g, g[:, :1]], 1)
        g = np.concatenate([g, g[:1]], 0)
        z = ndimage.zoom(g, ((h + 1) / (n + 1), (w + 1) / (n + 1)), order=3)[:h, :w]
        out += z * amp
        tot += amp
        amp *= 0.5
    return out / tot


def paint_texture(design, size=1024, seed=7):
    H = W = size
    v = (np.arange(H) + 0.5) / H
    u = (np.arange(W) + 0.5) / W
    U, Vv = np.meshgrid(u, v)
    th = SEAM + U * 2 * math.pi
    t = design.t_min + Vv * (design.t_max - design.t_min)
    r = design.regions(t, th)

    grain = fbm((H, W), seed, 6, 6)
    fine = fbm((H, W), seed + 1, 3, 96)
    mottle = fbm((H, W), seed + 2, 4, 4)

    # quilted padding (warm brown leather, like the padded armor)
    base = np.array([0.50, 0.30, 0.18])
    fa = r['qa'] % 1.0
    ft = r['qt'] % 1.0
    pill = (np.sin(math.pi * fa) ** 0.55) * (np.sin(math.pi * ft) ** 0.55)
    col = base[None, None] * (0.80 + 0.30 * pill[..., None])
    col *= (1 + 0.10 * grain + 0.05 * fine + 0.08 * mottle)[..., None]
    # top light on each pillow
    col *= (1 + 0.10 * np.clip(np.cos(math.pi * ft) * np.sin(math.pi * fa), -1, 1) * -1)[..., None] * 0 + 1
    # creases + stitches between pillows (pixel distance to the cell border)
    px_a = W / QUILT_COLS
    px_t = H * QUILT_ROW / (design.t_max - design.t_min)
    da = np.minimum(fa, 1 - fa) * px_a
    dt = np.minimum(ft, 1 - ft) * px_t
    crease = np.minimum(da, dt)
    col *= (0.55 + 0.45 * np.clip(crease / 6.0, 0, 1))[..., None]
    thread = np.array([0.76, 0.64, 0.47])
    dash_a = ((t / 0.009) % 1.0) < 0.6     # dashes along vertical stitch lines
    dash_t = ((U * W / 9.0) % 1.0) < 0.6   # dashes along horizontal stitch lines
    st = ((da < 1.4) & dash_a) | ((dt < 1.4) & dash_t)
    col = np.where(st[..., None], thread * (0.85 + 0.15 * fine[..., None]), col)

    # straps: dark leather, stitched edges, buckle on the outside
    sd = r['strap_d']
    strap = sd < 1
    sc = np.array([0.26, 0.15, 0.085]) * (1 + 0.15 * grain + 0.06 * fine)[..., None]
    sc *= (0.75 + 0.25 * np.sqrt(np.clip(1 - sd ** 2, 0, 1)))[..., None]
    edge = strap & (sd > 0.72) & (sd < 0.82) & (((U * W / 7.0) % 1.0) < 0.55)
    col = np.where(strap[..., None], sc, col)
    col = np.where(edge[..., None], thread * 0.8, col)
    # shadow under the strap
    sh = (sd >= 1) & (sd < 1.35)
    col = np.where(sh[..., None], col * (0.6 + 0.4 * ((sd - 1) / 0.35))[..., None], col)

    # knee cop: smoother leather, rim stitches, rivets
    k = r['knee_d']
    kc = k < 1
    kcol = np.array([0.42, 0.24, 0.13]) * (1 + 0.12 * grain + 0.05 * fine)[..., None]
    kcol *= (0.80 + 0.35 * np.sqrt(np.clip(1 - k ** 2, 0, 1)))[..., None]
    col = np.where(kc[..., None], kcol, col)
    rim = kc & (k > 0.86) & (k < 0.92) & ((np.arctan2((t - design.t_knee) / KNEE_T, r['thw'] / KNEE_A) * 14 / math.pi % 1.0) < 0.55)
    col = np.where(rim[..., None], thread * 0.85, col)
    ksh = (k >= 1) & (k < 1.18)
    col = np.where(ksh[..., None], col * (0.55 + 0.45 * (k - 1) / 0.18)[..., None], col)

    # rolled hems
    for key in ('hem_top', 'hem_bot'):
        m = r[key]
        hm = m > 0
        hc = np.array([0.30, 0.17, 0.10]) * (0.75 + 0.35 * np.sin(math.pi * np.clip(m, 0, 1)))[..., None]
        hc *= (1 + 0.12 * grain)[..., None]
        col = np.where(hm[..., None], hc, col)
        hs = hm & (np.abs(m - 0.25) < 0.05) & (((U * W / 7.0) % 1.0) < 0.55)
        col = np.where(hs[..., None], thread * 0.8, col)

    img = Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8))
    d = ImageDraw.Draw(img)

    # buckles: outside of each strap (theta = +pi/2)
    u_out = ((math.pi / 2 - SEAM) / (2 * math.pi)) % 1.0
    for ts in (design.strap1, design.strap2):
        cy = (ts - design.t_min) / (design.t_max - design.t_min) * H
        cx = u_out * W
        hh = STRAP_W / (design.t_max - design.t_min) * H * 0.62
        ww = hh * 0.85
        metal = (205, 196, 172)
        dark = (60, 50, 40)
        # strap tongue running past the buckle
        d.rectangle([cx, cy - hh * 0.55, cx + ww * 2.6, cy + hh * 0.55], fill=(58, 33, 18))
        d.rectangle([cx + ww * 2.6 - 3, cy - hh * 0.55, cx + ww * 2.6, cy + hh * 0.55], fill=(40, 22, 12))
        for hx in (cx + ww * 1.5, cx + ww * 2.1):
            d.ellipse([hx - 2.5, cy - 2.5, hx + 2.5, cy + 2.5], fill=(25, 14, 8))
        # frame
        d.rectangle([cx - ww, cy - hh, cx + ww, cy + hh], outline=dark, width=6)
        d.rectangle([cx - ww, cy - hh, cx + ww, cy + hh], outline=metal, width=4)
        d.line([cx - ww * 0.1, cy - hh, cx - ww * 0.1, cy + hh], fill=metal, width=3)
        d.line([cx - ww * 0.1, cy, cx + ww * 1.1, cy], fill=(180, 170, 150), width=3)
        d.line([cx - ww + 2, cy - hh + 2, cx + ww - 2, cy - hh + 2], fill=(240, 236, 220), width=1)
    # knee cop rivets
    kcy = (design.t_knee - design.t_min) / (design.t_max - design.t_min) * H
    u_front = ((0 - SEAM) / (2 * math.pi)) % 1.0
    kh = KNEE_T / (design.t_max - design.t_min) * H
    kw = KNEE_A / (2 * math.pi) * W
    for ang in np.linspace(0, 2 * math.pi, 8, endpoint=False) + math.pi / 8:
        x = u_front * W + math.cos(ang) * kw * 0.74
        y = kcy + math.sin(ang) * kh * 0.74
        d.ellipse([x - 4, y - 4, x + 4, y + 4], fill=(70, 60, 48))
        d.ellipse([x - 3, y - 3, x + 2, y + 2], fill=(215, 206, 182))
        d.point([(x - 1.5, y - 1.5)], fill=(255, 255, 240))
    img = img.filter(ImageFilter.SMOOTH)
    return img


# ------------------------------------------------------------------ preview (bind pose, flat shaded)

def preview(body, legs_V, legs_F, legs_UV, tex, path, title):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    from matplotlib.collections import PolyCollection
    P, F, BUV, BT = body['P'], body['F'], body['UV'], body['tex']
    T = np.asarray(tex).astype(np.float32) / 255
    bt = np.asarray(BT).astype(np.float32) / 255

    def fcol(img, Fi, UV):
        uv = UV[Fi].mean(1)
        h, w, _ = img.shape
        x = np.clip((uv[:, 0] % 1) * w, 0, w - 1).astype(int)
        y = np.clip((uv[:, 1] % 1) * h, 0, h - 1).astype(int)
        return img[y, x]

    Vall = np.concatenate([P, legs_V])
    Fall = np.concatenate([F, legs_F + len(P)])
    Call = np.concatenate([fcol(bt, F, BUV), fcol(T, legs_F, legs_UV)])
    sel = Vall[Fall].mean(1)[:, 1] < 1.25
    Fs, Cs = Fall[sel], Call[sel]
    fig, axs = plt.subplots(1, 4, figsize=(20, 8))
    L = np.array([0.3, 0.5, 0.8])
    L /= np.linalg.norm(L)
    for ax, (name, M) in zip(axs, [('front', np.eye(3)),
                                   ('outside', np.array([[0, 0, -1], [0, 1, 0], [1, 0, 0]])),
                                   ('back', np.diag([-1, 1, -1])),
                                   ('3/4', None)]):
        if M is None:
            a = math.radians(35)
            M = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])
        X = Vall @ M.T
        tri = X[Fs][:, :, :2]
        n = np.cross(X[Fs[:, 1]] - X[Fs[:, 0]], X[Fs[:, 2]] - X[Fs[:, 0]])
        n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
        lam = 0.35 + 0.65 * np.abs(n @ L)
        o = np.argsort(X[Fs][:, :, 2].mean(1))
        ax.add_collection(PolyCollection(tri[o], facecolors=np.clip(Cs[o] * lam[o, None], 0, 1), edgecolors='none', antialiased=False))
        ax.set_aspect('equal')
        ax.autoscale_view()
        ax.axis('off')
        ax.set_title(name)
    fig.suptitle(title)
    plt.tight_layout()
    plt.savefig(path, dpi=70)
    plt.close(fig)


# ------------------------------------------------------------------ main

def make(src, dst, tag, prev_dir):
    js, binc = glb_load(src)
    prim = js['meshes'][0]['primitives'][0]
    P = acc_f(js, binc, prim['attributes']['POSITION']).astype(np.float64)
    F = acc_raw(js, binc, prim['indices']).reshape(-1, 3).astype(np.int64)
    UV = acc_f(js, binc, prim['attributes']['TEXCOORD_0']).astype(np.float64)
    J = acc_raw(js, binc, prim['attributes']['JOINTS_0']).astype(np.int64)
    Wt = acc_f(js, binc, prim['attributes']['WEIGHTS_0']).astype(np.float64)
    names, jpos = joint_positions(js, binc)
    nj = len(names)
    JW = np.zeros((len(P), nj))
    for k in range(4):
        np.add.at(JW, (np.arange(len(P)), J[:, k]), Wt[:, k])
    body = {'P': P, 'F': F, 'JW': JW, 'UV': UV, 'tex': tex_image(js, binc)}

    thigh = np.mean([np.linalg.norm(jpos[s + 'Leg'] - jpos[s + 'UpLeg']) for s in ('Left', 'Right')])
    shin = np.mean([np.linalg.norm(jpos[s + 'Foot'] - jpos[s + 'Leg']) for s in ('Left', 'Right')])
    design = Design(thigh, shin)

    Vs, Fs, UVs, Ws, grids = [], [], [], [], []
    off = 0
    for side in (1, -1):
        leg = build_leg(side, body, design, jpos, nj)
        print(f'  {tag} leg {side:+d}: {len(leg["V"])} verts, {len(leg["F"])} tris, rays missed {leg["miss"]}/{leg["n"]}')
        Vs.append(leg['V'])
        Fs.append(leg['F'] + off)
        UVs.append(leg['UV'])
        Ws.append(leg['W'])
        grids.append(leg['grid'])
        off += len(leg['V'])
    V = np.concatenate(Vs)
    Fm = np.concatenate(Fs)
    UVm = np.concatenate(UVs)
    Wm = np.concatenate(Ws)
    N = vertex_normals(V, Fm, grids)
    Jm, Wm4 = top4(Wm)

    tex = paint_texture(design)
    buf = io.BytesIO()
    tex.save(buf, 'JPEG', quality=90)
    build_glb(js, binc, V, N, UVm, Jm, Wm4, Fm, buf.getvalue(), dst)
    used = sorted(set(names[j] for j in np.unique(Jm[Wm4 > 0])))
    print(f'  {tag}: {len(V)} verts, {len(Fm)} tris, bones used: {", ".join(used)} -> {dst} ({os.path.getsize(dst)} bytes)')
    if prev_dir:
        tex.save(os.path.join(prev_dir, f'greaves_tex_{tag}.png'))
        preview(body, V, Fm, UVm, tex, os.path.join(prev_dir, f'greaves_preview_{tag}.png'), f'Padded Greaves ({tag})')
    return V, Fm, Jm, Wm4


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else '../../../models'
    dst = sys.argv[2] if len(sys.argv) > 2 else src
    prev = sys.argv[3] if len(sys.argv) > 3 else None
    if prev:
        os.makedirs(prev, exist_ok=True)
    make(os.path.join(src, 'player_m.glb'), os.path.join(dst, 'greaves0.glb'), 'male', prev)
    make(os.path.join(src, 'player_f.glb'), os.path.join(dst, 'greaves0_f.glb'), 'female', prev)


if __name__ == '__main__':
    main()
