#!/usr/bin/env python3
"""Tremor RPG: Padded Gloves (gauntlets: hand + forearm), skinned to the player rigs.

Builds models/gloves0.glb (male, from player_m.glb) and models/gloves0_f.glb (female, from player_f.glb).
Same scheme as the greaves, boots and shoulders (dev/tools/greaves/make_greaves.py, whose GLB / ray helpers
this script imports): each output is a copy of the body file with only the mesh, material and texture
swapped, so nodes, skin, inverse bind matrices and animations are the body's and the bone list matches
the wearer.

Two parts per arm:
  - the GLOVE: a shell over the body's own hand mesh (fingers and thumb included), from HAND_CUT before the
    wrist joint to the finger tips. Every body vertex is pushed out along its (position-welded) normal by
    HAND_OFF, plus a raised knuckle band on the back of the hand; each triangle is split in four (midpoints
    bulged out along the normals where the surface is convex, never in). The shell vertices carry the body
    vertices' own skin weights (interpolated at the midpoints), so the fingers bend exactly like the hand.
    Under the cuff the shell sinks back onto the skin towards its open end (SINK_*), so a twisting wrist
    can't push the end out through the cuff.
    Texture: every body triangle gets its own little cell in the lower part of the texture; each texel is
    painted from the 3D point it maps to (leather grain, diamond quilting on the back of the hand, knuckle
    band, a palm patch, darker finger tips), so the pattern is continuous over the cells' edges.
  - the CUFF: a padded tube round the forearm, from CUFF_LEN of the forearm before the wrist to CUFF_PAST
    beyond it (over the glove's open end). Rays from the forearm axis find the nearest body triangle and the
    glove; the cuff sits CUFF_OFF above the body and SHELL_GAP above the glove, flares out towards the
    elbow, with quilted pillows, a buckled wrist strap, a rolled hem at the elbow end, a leather binding at
    the wrist end, and lips turning in at both ends. Weights: barycentric from the hit body triangle,
    smoothed along the tube (CUFF_W_SMOOTH passes: fewer made the cuff worse at a twisting wrist).
    The elbow end stops at CUFF_LEN of the forearm so the elbow can bend. Texture: the top part of the
    image, (around, along) like the greaves.

Run: python3 make_gloves.py <models dir in> <models dir out> [preview dir]
The input dir needs player_m.glb and player_f.glb. Needs numpy, scipy, Pillow (matplotlib for the preview).
Imports ../greaves/make_greaves.py and ../shoulders/make_shoulders.py. check_gloves.py checks the result
in every animation.
"""
import heapq
import io
import math
import os
import sys

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'greaves'))
sys.path.insert(0, os.path.join(HERE, '..', 'shoulders'))
import make_greaves as mg  # noqa: E402  (GLB io, ray casting, joint positions, top4, fbm)
import make_shoulders as ms  # noqa: E402  (load_body, fill_nan)

# ------------------------------------------------------------------ design (meters, in body mesh space)

HAND_CUT = 0.035      # the glove shell starts this far before the wrist joint (inside the cuff)
HAND_OFF = 0.0030     # glove leather above the skin
KNUCKLE_H = 0.0015    # raised knuckle band on the back of the hand
KNUCKLE_W = 0.0095    # its half width along the hand
PHONG = 0.75          # midpoint bulge (convex edges only)
SINK_A0 = -0.016      # the shell's offset goes down to SINK_OFF from SINK_A1 to SINK_A0 (before the wrist)
SINK_A1 = -0.004
SINK_OFF = -0.0005
TIP_CAP = 0.011       # darker leather this far (over the surface) from each finger tip

CUFF_LEN = 0.72       # cuff top: this fraction of the forearm before the wrist (elbow stays free)
CUFF_PAST = 0.010     # cuff bottom: this far past the wrist joint, over the glove's open end
CUFF_OFF = 0.0070     # cuff above the body
SHELL_GAP = 0.0045    # ... and above the glove shell
FLARE = 0.0060        # extra radius at the elbow end (gauntlet flare)
NSEG = 64             # segments round the forearm
RING = 0.005          # ring spacing along it
QUILT_COLS = 12       # quilt channels round the cuff
QUILT_ROWS = 3        # pillow rows between the hem and the strap
PUFF = 0.0035         # pillow height
HEM = 0.014           # rolled hem at the elbow end
BIND = 0.010          # leather binding at the wrist end
STRAP_POS = 0.125     # wrist strap centre: this fraction of the forearm before the wrist
STRAP_W = 0.020       # strap width
LIP_IN = 0.006        # the lips turn in this far along the axis
CUFF_W_SMOOTH = 100   # weight smoothing passes along the cuff
SEAM = math.pi        # cuff texture seam: under the forearm (theta 0 = up / back of the wrist)

TEX = 2048            # texture size
CUFF_V = 0.375        # the cuff uses the top CUFF_V of the texture, the glove cells the rest
ATLAS_Y0 = 784        # first texel row of the glove cells

LEATHER = np.array([0.36, 0.21, 0.115])   # glove leather
PADDING = np.array([0.50, 0.30, 0.18])    # quilted padding (same as the greaves, boots, shoulders)
DARK = np.array([0.26, 0.15, 0.085])      # straps, bands, binding
THREAD = np.array([0.76, 0.64, 0.47])
METAL = (205, 196, 172)


# ------------------------------------------------------------------ helpers

def arm_axis(jpos, side):
    """forearm frame: E elbow, H wrist, d along (elbow -> wrist), up, fw = d x up (mirrored on the right arm)"""
    pre = 'Left' if side > 0 else 'Right'
    E = jpos[pre + 'ForeArm']
    H = jpos[pre + 'Hand']
    L = np.linalg.norm(H - E)
    d = (H - E) / L
    up = np.array([0.0, 1.0, 0.0])
    up = up - d * (up @ d)
    up /= np.linalg.norm(up)
    fw = np.cross(d, up)
    return E, H, L, d, up, fw


def weld(P):
    key = np.round(P * 1e6).astype(np.int64)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    return first, inv.ravel()


def face_normals(V, F):
    return np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])


def welded_normals(V, F):
    """smooth normals shared by every vertex at the same position"""
    first, inv = weld(V)
    N = np.zeros((len(first), 3))
    fn = face_normals(V, F)
    for k in range(3):
        np.add.at(N, inv[F[:, k]], fn)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
    return N[inv]


def dijkstra(nv, edges, lens, sources):
    adj = [[] for _ in range(nv)]
    for (a, b), l in zip(edges, lens):
        adj[a].append((b, l))
        adj[b].append((a, l))
    dist = np.full(nv, np.inf)
    h = []
    for s in sources:
        dist[s] = 0.0
        h.append((0.0, s))
    heapq.heapify(h)
    while h:
        dd, v = heapq.heappop(h)
        if dd > dist[v]:
            continue
        for w, l in adj[v]:
            nd = dd + l
            if nd < dist[w]:
                dist[w] = nd
                heapq.heappush(h, (nd, w))
    return dist


def noise3(p, scale, seed):
    """value noise in 3D (p in meters, scale = cell size in meters), -1..1"""
    q = p / scale
    i = np.floor(q).astype(np.int64)
    f = q - i
    f = f * f * (3 - 2 * f)

    def h(ix, iy, iz):
        n = (ix * 73856093) ^ (iy * 19349663) ^ (iz * 83492791) ^ (seed * 2654435761)
        n = (n ^ (n >> 13)) * 1274126177
        n = n ^ (n >> 16)
        return ((n & 0xffff) / 32767.5) - 1.0
    out = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (f[..., 0] if dx else 1 - f[..., 0]) * (f[..., 1] if dy else 1 - f[..., 1]) * \
                    (f[..., 2] if dz else 1 - f[..., 2])
                out = out + w * h(i[..., 0] + dx, i[..., 1] + dy, i[..., 2] + dz)
    return out


# ------------------------------------------------------------------ the glove (hand shell)

def build_hand(side, body, jpos, cells):
    """shell over the body's hand. `cells` hands out the texture cells (shared by both hands)"""
    P, F, JW, N = body['P'], body['F'], body['JW'], body['N']
    E, H, L, d, up, fw = arm_axis(jpos, side)
    pre = 'Left' if side > 0 else 'Right'
    s = (P - E) @ d - L                      # along the forearm axis, from the wrist joint
    tri = np.nonzero(np.all(s[F] > -HAND_CUT, axis=1) & np.all(P[F][:, :, 0] * side > 0.15, axis=1))[0]
    Fb = F[tri]

    # welded topology of the selected part (the body splits vertices at uv seams)
    first, winv = weld(P)
    Fw = winv[Fb]
    used = np.unique(Fw)
    loc = -np.ones(len(first), np.int64)
    loc[used] = np.arange(len(used))
    Fl = loc[Fw]
    rep = first[used]                          # one body vertex per welded position
    Pv = P[rep]
    Nv = N[rep]
    # weights: average over the body vertices at the same position
    Wv = np.zeros((len(used), JW.shape[1]))
    cnt = np.zeros(len(used))
    lv = loc[winv]
    ok = lv >= 0
    np.add.at(Wv, lv[ok], JW[ok])
    np.add.at(cnt, lv[ok], 1)
    Wv /= cnt[:, None]

    # hand coordinates: a along the forearm axis from the wrist, b thumb side (+z, both hands), c up
    a = (Pv - H) @ d
    b = (Pv - H)[:, 2]
    a_k = (jpos[pre + 'HandIndex1'] - H) @ d          # knuckles

    # geodesic distance from the cut, finger tips = farthest point within 25 mm, tip caps
    edges = set()
    for t in Fl:
        for i, j in ((0, 1), (1, 2), (2, 0)):
            edges.add((min(t[i], t[j]), max(t[i], t[j])))
    edges = np.array(sorted(edges))
    lens = np.linalg.norm(Pv[edges[:, 0]] - Pv[edges[:, 1]], axis=1)
    ecount = {}
    for t in Fl:
        for i, j in ((0, 1), (1, 2), (2, 0)):
            e = (min(t[i], t[j]), max(t[i], t[j]))
            ecount[e] = ecount.get(e, 0) + 1
    border = sorted(set(v for e, c in ecount.items() if c == 1 for v in e if a[v] < -0.010))
    g = dijkstra(len(Pv), edges, lens, border)
    g = np.where(np.isfinite(g), g, 0.0)
    # a tip: no vertex within TIP_NEIGH over the surface is farther from the cut (one per finger and thumb)
    nbr = [[] for _ in range(len(Pv))]
    for (x, y), l in zip(edges, lens):
        nbr[x].append((y, l))
        nbr[y].append((x, l))
    tips = []
    for v in np.nonzero(g > 0.06)[0]:
        if any(g[w] > g[v] for w, _ in nbr[v]):
            continue
        if is_tip(nbr, g, v):
            tips.append(int(v))
    gd = dijkstra(len(Pv), edges, lens, tips) if tips else np.full(len(Pv), np.inf)
    gd = np.where(np.isfinite(gd), gd, 1.0)

    # attributes per vertex: knuckle band, back of the hand, palm, cap
    ny = Nv @ up
    band = np.clip(1 - np.abs(a - a_k) / KNUCKLE_W, 0, 1)
    back = np.clip((ny - 0.10) / 0.30, 0, 1)
    knuckle = np.sin(0.5 * math.pi * band) ** 0.7 * back
    # under the cuff the shell sinks back to the skin towards its open end, so the end can't come out of
    # the cuff when the wrist twists (it's hidden there anyway)
    sink = np.clip((a - SINK_A0) / (SINK_A1 - SINK_A0), 0, 1)
    off = SINK_OFF + (HAND_OFF - SINK_OFF) * sink + KNUCKLE_H * knuckle
    Q = Pv + Nv * off[:, None]

    # split each triangle in four; midpoints bulge out on convex edges (same position from both sides)
    def mid(i, j):
        m = 0.5 * (Q[i] + Q[j])
        pi_ = m - ((m - Q[i]) @ Nv[i]) * Nv[i]
        pj_ = m - ((m - Q[j]) @ Nv[j]) * Nv[j]
        dlt = PHONG * (0.5 * (pi_ + pj_) - m)
        nav = Nv[i] + Nv[j]
        if dlt @ nav < 0:
            dlt = 0 * dlt
        return m + dlt

    hb_c = np.median(b[(a > 0.01) & (a < a_k - 0.01)])     # middle of the palm, sideways
    hw = np.percentile(np.abs(b[(a > 0.01) & (a < a_k - 0.01)] - hb_c), 90)
    attrs = np.stack([a, b - hb_c, ny, gd, knuckle, np.where(np.isfinite(g), g, 0)], 1)   # painted per texel

    Vout, UVout, Wout, Fout, Aout, Pflat = [], [], [], [], [], []
    mids = {}
    for k, (i, j, l) in enumerate(Fl):
        uv3 = cells.take()                           # three texel positions
        key = lambda x, y: (min(x, y), max(x, y))
        for e in ((i, j), (j, l), (l, i)):
            if key(*e) not in mids:
                mids[key(*e)] = mid(*e)
        mij, mjl, mli = mids[key(i, j)], mids[key(j, l)], mids[key(l, i)]
        pos = [Q[i], Q[j], Q[l], mij, mjl, mli]
        bary = np.array([[1, 0, 0], [0, 1, 0], [0, 0, 1], [.5, .5, 0], [0, .5, .5], [.5, 0, .5]])
        wts = bary @ Wv[[i, j, l]]
        uvs = bary @ uv3
        base = len(Vout)
        Vout += pos
        UVout += list(uvs)
        Wout += list(wts)
        Fout += [[base + 0, base + 3, base + 5], [base + 3, base + 1, base + 4],
                 [base + 5, base + 4, base + 2], [base + 3, base + 4, base + 5]]
        cells.paint.append((uv3, Q[[i, j, l]], attrs[[i, j, l]], Nv[[i, j, l]]))
    V = np.array(Vout)
    Fo = np.array(Fout)
    # winding: outward (along the body normals)
    fn = face_normals(V, Fo)
    nref = np.repeat(np.array([Nv[t].mean(0) for t in Fl]), 4, axis=0)
    if (np.einsum('ij,ij->i', fn, nref) < 0).mean() > 0.5:
        Fo = Fo[:, [0, 2, 1]]
    info = {'tris': len(tri), 'tips': len(tips), 'a_k': a_k, 'palm_b': hb_c, 'palm_hw': hw,
            'border': len(border)}
    return {'V': V, 'UV': np.array(UVout), 'W': np.array(Wout), 'F': Fo, 'info': info,
            'src_tri': tri, 'Q': Q, 'Fl': Fl, 'Nv': Nv, 'Wv': Wv, 'a': a, 'rep': rep}


TIP_NEIGH = 0.025


def is_tip(nbr, g, v):
    """no vertex within TIP_NEIGH (over the surface) of v is farther from the cut than v"""
    dist = {v: 0.0}
    h = [(0.0, v)]
    while h:
        dd, x = heapq.heappop(h)
        if dd > dist[x]:
            continue
        if g[x] > g[v]:
            return False
        for y, l in nbr[x]:
            nd = dd + l
            if nd <= TIP_NEIGH and nd < dist.get(y, np.inf):
                dist[y] = nd
                heapq.heappush(h, (nd, y))
    return True


class Cells:
    """hands out texture cells: two triangles per square cell, a gutter round each"""

    def __init__(self, ntri, x0, y0, w, h):
        ncell = (ntri + 1) // 2
        cs = min(w, h)
        while (w // cs) * (h // cs) < ncell:
            cs -= 1
        self.cs = cs
        self.cols = w // cs
        self.x0, self.y0 = x0, y0
        self.n = 0
        self.paint = []
        self.g = 1.5      # gutter round the outside
        self.dg = 2.0     # gap across the diagonal

    def take(self):
        k = self.n // 2
        half = self.n % 2
        self.n += 1
        cx = self.x0 + (k % self.cols) * self.cs
        cy = self.y0 + (k // self.cols) * self.cs
        g, dg, cs = self.g, self.dg, self.cs
        if half == 0:
            t = [(g, g), (cs - g - dg, g), (g, cs - g - dg)]
        else:
            t = [(cs - g, cs - g), (g + dg, cs - g), (cs - g, g + dg)]
        return np.array([[cx + x, cy + y] for x, y in t], dtype=np.float64)


# ------------------------------------------------------------------ the cuff

class CuffDesign:
    """(t along the cuff from its elbow end, theta round it: 0 = up / back of the wrist)"""

    def __init__(self, L):
        self.L = L
        self.t_len = CUFF_LEN * L + CUFF_PAST
        self.t_strap = CUFF_LEN * L - STRAP_POS * L
        self.t_quilt0 = HEM
        self.t_quilt1 = self.t_strap - STRAP_W * 0.5
        self.qrow = (self.t_quilt1 - self.t_quilt0) / QUILT_ROWS

    def regions(self, t, th):
        t = np.asarray(t, dtype=np.float64)
        th = np.asarray(th, dtype=np.float64)
        r = {}
        r['hem'] = np.clip(1 - t / HEM, 0, 1) * (t >= -1e-9)
        r['bind'] = np.clip(1 - (self.t_len - t) / BIND, 0, 1)
        r['strap_d'] = np.abs(t - self.t_strap) / (STRAP_W * 0.5)
        u = ((th - SEAM) / (2 * math.pi)) % 1.0
        r['u'] = u
        r['qa'] = u * QUILT_COLS
        r['qt'] = np.where(t < self.t_quilt1, (t - self.t_quilt0) / self.qrow,
                           (t - (self.t_strap + STRAP_W * 0.5)) / max(self.t_len - BIND - self.t_strap - STRAP_W * 0.5, 1e-3))
        r['thw'] = np.angle(np.exp(1j * th))
        return r

    def relief(self, t, th):
        r = self.regions(t, th)
        fa = r['qa'] % 1.0
        ft = np.clip(r['qt'], 0, None) % 1.0
        pillow = (np.sin(math.pi * fa) ** 0.55) * (np.sin(math.pi * ft) ** 0.55) * PUFF
        s_in = r['strap_d'] < 1
        s_near = np.clip(1.6 - r['strap_d'], 0, 1)
        h = pillow * (1 - s_near) + 0.0040 * s_in
        for key, hh in (('hem', 0.0040), ('bind', 0.0020)):
            m = r[key]
            roll = hh * np.sin(math.pi * np.clip(m, 0, 1)) + 0.0015 * (m > 0)
            h = h * (1 - (m > 0)) + roll * (m > 0)
        return h


def build_cuff(side, body, hand, design, jpos, nj):
    P, F, JW = body['P'], body['F'], body['JW']
    E, H, L, d, up, fw = arm_axis(jpos, side)
    s0 = L - CUFF_LEN * L                       # cuff top, from the elbow joint
    nrow = int(math.ceil(design.t_len / RING)) + 1
    tt = np.linspace(0, design.t_len, nrow)
    th = SEAM + np.linspace(0, 2 * math.pi, NSEG + 1)
    ncol = NSEG + 1
    T = np.repeat(tt[:, None], ncol, 1)
    C = E + d * (s0 + T)[..., None]
    dirs = (np.cos(th)[:, None] * up + np.sin(th)[:, None] * fw)[None].repeat(nrow, 0)

    # body triangles of this arm near the forearm
    tc = P[F].mean(1)
    sb = (tc - E) @ d
    cand = np.nonzero((tc[:, 0] * side > 0.15) & (sb > s0 - 0.06) & (sb < L + CUFF_PAST + 0.06))[0]
    bt = (cand, P[F[cand, 0]], P[F[cand, 1]] - P[F[cand, 0]], P[F[cand, 2]] - P[F[cand, 0]])
    Rb, Tb, Ub, Vb = ms.cast_grid(C, dirs, bt)
    miss = int(np.isnan(Rb).sum())
    Rb = ms.fill_nan(Rb)

    # the glove shell (flat triangles of its subdivided mesh)
    HV, HF = hand['V'], hand['F']
    hs = np.arange(len(HF))
    ht = (hs, HV[HF[:, 0]], HV[HF[:, 1]] - HV[HF[:, 0]], HV[HF[:, 2]] - HV[HF[:, 0]])
    Rh, _, _, _ = ms.cast_grid(C, dirs, ht)

    # smooth the body radius round and along (low poly body), never sink more than 2 mm into it
    Rw = np.concatenate([Rb[:, :-1]] * 3, axis=1)
    Rs = ndimage.gaussian_filter(Rw, sigma=(1.2, 1.0), mode='nearest')[:, NSEG:2 * NSEG]
    Rs = np.concatenate([Rs, Rs[:, :1]], axis=1)
    Rs = np.maximum(Rs, Rb - 0.002)
    inner = np.where(np.isfinite(Rh), np.maximum(Rs + CUFF_OFF, Rh + SHELL_GAP), Rs + CUFF_OFF)
    # no dips: the glove ends inside the cuff, keep the radius from shrinking where the shell starts
    inner = np.maximum(inner, ndimage.maximum_filter1d(inner, 3, axis=0, mode='nearest'))
    flare = FLARE * np.clip(1 - T / (design.t_len * 0.75), 0, 1) ** 1.6
    rad = inner + flare + design.relief(T, th[None, :] + 0 * T)
    V = C + dirs * rad[..., None]

    # lips turning in at both ends: down to the body at the top, onto the glove at the bottom
    r_top = Rs[0] + 0.003
    r_bot = np.where(np.isfinite(Rh[-1]), Rh[-1] + 0.0015, Rs[-1] + 0.003)
    lip_top = C[0] + dirs[0] * r_top[:, None] + d * LIP_IN
    lip_bot = C[-1] + dirs[-1] * r_bot[:, None] - d * LIP_IN
    V = np.concatenate([lip_top[None], V, lip_bot[None]], axis=0)
    T_ = np.concatenate([T[:1] + LIP_IN, T, T[-1:] - LIP_IN], axis=0)

    # weights: barycentric from the hit body triangle, then diffused along the tube (as the greaves)
    Wg = np.zeros(T.shape + (nj,))
    valid = Tb >= 0
    ii, jj = np.nonzero(valid)
    tv = F[Tb[ii, jj]]
    bu = Ub[ii, jj][:, None]
    bv = Vb[ii, jj][:, None]
    Wg[ii, jj] = JW[tv[:, 0]] * (1 - bu - bv) + JW[tv[:, 1]] * bu + JW[tv[:, 2]] * bv
    known = valid.copy()
    for _ in range(CUFF_W_SMOOTH):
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
        Wn[~known] = avg[~known]
        sm = known & (cnt > 0)
        Wn[sm] = 0.6 * Wg[sm] + 0.4 * avg[sm]
        known = known | (cnt > 0)
        Wg = Wn
    Wg[:, -1] = Wg[:, 0]
    Wg = np.concatenate([Wg[:1], Wg, Wg[-1:]], axis=0)

    # uv: u round (seam under the forearm), v along, in the top CUFF_V of the texture
    rows = V.shape[0]
    u = np.linspace(0, 1, ncol)[None, :].repeat(rows, 0)
    v = np.clip(T_ / design.t_len, 0, 1) * CUFF_V
    idx = np.arange(rows * ncol).reshape(rows, ncol)
    a_ = idx[:-1, :-1].ravel()
    b_ = idx[:-1, 1:].ravel()
    c_ = idx[1:, :-1].ravel()
    d_ = idx[1:, 1:].ravel()
    Fq = np.concatenate([np.stack([a_, c_, b_], 1), np.stack([b_, c_, d_], 1)])
    Vf = V.reshape(-1, 3)
    fn = face_normals(Vf, Fq)
    Cc = np.concatenate([C[:1], C, C[-1:]]).reshape(-1, 3)
    outdir = Vf[Fq[:, 0]] - Cc[Fq[:, 0]]
    mid_ = slice(len(Fq) // 4, 3 * len(Fq) // 4)
    if (np.einsum('ij,ij->i', fn[mid_], outdir[mid_]) < 0).mean() > 0.5:
        Fq = Fq[:, [0, 2, 1]]
    return {'V': Vf, 'UV': np.stack([u.ravel(), v.ravel()], 1), 'W': Wg.reshape(-1, nj), 'F': Fq,
            'miss': miss, 'n': int(Rb.size), 's0': s0, 's1': L + CUFF_PAST, 'rad': rad, 'Rb': Rb, 'Rh': Rh,
            'grid': (rows, ncol)}


# ------------------------------------------------------------------ texture

def paint_cuff(design, img):
    """the top CUFF_V of the texture, (around, along) like the greaves"""
    Hh = int(round(TEX * CUFF_V))
    W = TEX
    v = (np.arange(Hh) + 0.5) / Hh
    u = (np.arange(W) + 0.5) / W
    U, Vv = np.meshgrid(u, v)
    th = SEAM + U * 2 * math.pi
    t = Vv * design.t_len
    r = design.regions(t, th)
    grain = mg.fbm((Hh, W), 31, 6, 6)
    fine = mg.fbm((Hh, W), 32, 3, 96)
    mottle = mg.fbm((Hh, W), 33, 4, 4)

    fa = r['qa'] % 1.0
    ft = np.clip(r['qt'], 0, None) % 1.0
    pill = (np.sin(math.pi * fa) ** 0.55) * (np.sin(math.pi * ft) ** 0.55)
    col = PADDING[None, None] * (0.80 + 0.30 * pill[..., None])
    col *= (1 + 0.10 * grain + 0.05 * fine + 0.08 * mottle)[..., None]
    px_a = W / QUILT_COLS
    px_t = np.where(t < design.t_quilt1, design.qrow, design.t_len) / design.t_len * Hh
    da = np.minimum(fa, 1 - fa) * px_a
    dt = np.minimum(ft, 1 - ft) * px_t
    crease = np.minimum(da, dt)
    col *= (0.55 + 0.45 * np.clip(crease / 7.0, 0, 1))[..., None]
    dash_a = ((t / 0.006) % 1.0) < 0.6
    dash_t = ((U * W / 11.0) % 1.0) < 0.6
    st = ((da < 1.8) & dash_a) | ((dt < 1.8) & dash_t)
    col = np.where(st[..., None], THREAD * (0.85 + 0.15 * fine[..., None]), col)

    # wrist strap: dark leather, stitched edges, shadow round it
    sd = r['strap_d']
    strap = sd < 1
    sc = DARK * (1 + 0.15 * grain + 0.06 * fine)[..., None]
    sc *= (0.75 + 0.25 * np.sqrt(np.clip(1 - sd ** 2, 0, 1)))[..., None]
    edge = strap & (sd > 0.70) & (sd < 0.82) & (((U * W / 9.0) % 1.0) < 0.55)
    col = np.where(strap[..., None], sc, col)
    col = np.where(edge[..., None], THREAD * 0.8, col)
    sh = (sd >= 1) & (sd < 1.35)
    col = np.where(sh[..., None], col * (0.6 + 0.4 * ((sd - 1) / 0.35))[..., None], col)

    # rolled hem (elbow end) and binding (wrist end)
    for key in ('hem', 'bind'):
        m = r[key]
        hm = m > 0
        hc = np.array([0.30, 0.17, 0.10]) * (0.75 + 0.35 * np.sin(math.pi * np.clip(m, 0, 1)))[..., None]
        hc *= (1 + 0.12 * grain)[..., None]
        col = np.where(hm[..., None], hc, col)
        hs = hm & (np.abs(m - 0.30) < 0.06) & (((U * W / 9.0) % 1.0) < 0.55)
        col = np.where(hs[..., None], THREAD * 0.8, col)

    im = Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8))
    from PIL import ImageDraw
    dr = ImageDraw.Draw(im)
    # buckle on the back of the wrist (theta 0), strap tongue running past it
    cx = ((0 - SEAM) / (2 * math.pi)) % 1.0 * W
    cy = design.t_strap / design.t_len * Hh
    hh = STRAP_W / design.t_len * Hh * 0.62
    ww = hh * 0.85
    dr.rectangle([cx, cy - hh * 0.55, cx + ww * 2.8, cy + hh * 0.55], fill=(58, 33, 18))
    dr.rectangle([cx + ww * 2.8 - 4, cy - hh * 0.55, cx + ww * 2.8, cy + hh * 0.55], fill=(40, 22, 12))
    for hx in (cx + ww * 1.6, cx + ww * 2.2):
        dr.ellipse([hx - 3.5, cy - 3.5, hx + 3.5, cy + 3.5], fill=(25, 14, 8))
    dr.rectangle([cx - ww, cy - hh, cx + ww, cy + hh], outline=(60, 50, 40), width=10)
    dr.rectangle([cx - ww, cy - hh, cx + ww, cy + hh], outline=METAL, width=7)
    dr.line([cx - ww * 0.1, cy - hh, cx - ww * 0.1, cy + hh], fill=METAL, width=5)
    dr.line([cx - ww * 0.1, cy, cx + ww * 1.1, cy], fill=(180, 170, 150), width=5)
    dr.line([cx - ww + 3, cy - hh + 3, cx + ww - 3, cy - hh + 3], fill=(240, 236, 220), width=2)
    img.paste(im, (0, 0))


def paint_glove(cells, info, img):
    """every glove cell: the texel's 3D point -> leather, quilting, knuckle band, palm patch, finger tips"""
    arr = np.asarray(img).astype(np.float64) / 255.0
    arr = arr.copy()
    cs = cells.cs
    for (uv3, Q3, A3, N3), inf in zip(cells.paint, info):
        x0 = int(math.floor(uv3[:, 0].min() - 2))
        y0 = int(math.floor(uv3[:, 1].min() - 2))
        x1 = int(math.ceil(uv3[:, 0].max() + 2))
        y1 = int(math.ceil(uv3[:, 1].max() + 2))
        # the half of the cell this triangle owns (texels on the other side belong to its partner)
        cx = (x0 + x1) * 0.5
        X, Y = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
        # barycentric (extrapolated outside: the gutter continues the triangle's pattern)
        p0, p1, p2 = uv3
        m = np.array([[p1[0] - p0[0], p2[0] - p0[0]], [p1[1] - p0[1], p2[1] - p0[1]]])
        mi = np.linalg.inv(m)
        rel = np.stack([X - p0[0], Y - p0[1]], -1)
        l12 = rel @ mi.T
        lam = np.concatenate([1 - l12.sum(-1, keepdims=True), l12], -1)
        lam = np.clip(lam, -0.6, 1.6)
        # which texels: inside the triangle grown by the gutter, on this triangle's side of the diagonal
        cellx = math.floor((p0[0] - cells.x0) / cs) * cs + cells.x0
        celly = math.floor((p0[1] - cells.y0) / cs) * cs + cells.y0
        lu = X - cellx
        lv = Y - celly
        first = (p0[0] - cellx) < cs * 0.5
        own = (lu + lv < cs) if first else (lu + lv >= cs)
        inside_cell = (lu >= 0) & (lu < cs) & (lv >= 0) & (lv < cs)
        sel = own & inside_cell
        if not sel.any():
            continue
        L_ = lam[sel]
        pnt = L_ @ Q3
        at = L_ @ A3
        nrm = L_ @ N3
        col = glove_colour(pnt, at, nrm, inf)
        ys = (Y[sel] - 0.5).astype(int)
        xs = (X[sel] - 0.5).astype(int)
        okp = (ys >= 0) & (ys < TEX) & (xs >= 0) & (xs < TEX)
        arr[ys[okp], xs[okp]] = col[okp]
    return Image.fromarray((np.clip(arr, 0, 1) * 255).astype(np.uint8))


def glove_colour(p, at, n, inf):
    a, bl, ny, gd, knuckle, g = at.T
    a_k = inf['a_k']
    hw = inf['palm_hw']
    grain = noise3(p, 0.006, 1) * 0.6 + noise3(p, 0.0018, 2) * 0.4
    mott = noise3(p, 0.025, 3)
    col = LEATHER[None] * (1 + 0.10 * grain + 0.07 * mott)[:, None]

    # back of the hand: diamond quilting between the wrist and the knuckle band
    back = np.clip((ny - 0.15) / 0.30, 0, 1)
    qz = (a > 0.004) & (a < a_k - KNUCKLE_W - 0.002) & (back > 0.3)
    qa = a / 0.016
    qb = bl / 0.016
    du = (qa + qb) % 1.0
    dv = (qa - qb) % 1.0
    pill = np.sin(math.pi * du) ** 0.6 * np.sin(math.pi * dv) ** 0.6
    crease = np.minimum(np.minimum(du, 1 - du), np.minimum(dv, 1 - dv)) * 0.016   # meters to the crease
    qcol = PADDING[None] * 0.92 * (0.82 + 0.28 * pill)[:, None] * (1 + 0.08 * grain + 0.06 * mott)[:, None]
    qcol *= (0.55 + 0.45 * np.clip(crease / 0.0016, 0, 1))[:, None]
    stitch_q = (crease < 0.00045) & (((a + bl) / 0.0035 % 1.0) < 0.6)
    qcol = np.where(stitch_q[:, None], THREAD[None] * 0.85, qcol)
    wq = (qz * back)[:, None]
    col = col * (1 - wq) + qcol * wq

    # knuckle band (raised in the mesh): dark leather, stitched along both edges
    band = (np.abs(a - a_k) < KNUCKLE_W) & (back > 0.2)
    kc = DARK[None] * (0.85 + 0.35 * knuckle)[:, None] * (1 + 0.12 * grain)[:, None]
    col = np.where(band[:, None], kc, col)
    ke = band & (np.abs(np.abs(a - a_k) - (KNUCKLE_W - 0.0018)) < 0.0005) & ((bl / 0.0035 % 1.0) < 0.6)
    col = np.where(ke[:, None], THREAD[None] * 0.8, col)

    # palm patch: a darker reinforcing panel with a stitched border
    palm = np.clip((-ny - 0.35) / 0.25, 0, 1)
    pa0, pa1 = 0.006, a_k - 0.004
    pd = np.maximum(np.abs(a - 0.5 * (pa0 + pa1)) / (0.5 * (pa1 - pa0)), np.abs(bl) / (hw * 0.95))
    inpatch = (pd < 1) & (palm > 0.5)
    pc = LEATHER[None] * 0.78 * (1 + 0.14 * grain)[:, None]
    col = np.where(inpatch[:, None], pc, col)
    pst = inpatch & (pd > 0.90) & (pd < 0.935) & ((((a + bl) / 0.0035) % 1.0) < 0.6)
    col = np.where(pst[:, None], THREAD[None] * 0.75, col)

    # finger tips: darker caps with a stitched seam
    cap = gd < TIP_CAP
    cc = DARK[None] * 1.1 * (1 + 0.12 * grain)[:, None]
    col = np.where(cap[:, None], cc, col)
    cst = (np.abs(gd - (TIP_CAP - 0.0015)) < 0.00045) & ((g / 0.0035 % 1.0 + bl / 0.0035 % 1.0) % 1.0 < 0.6)
    col = np.where(cst[:, None], THREAD[None] * 0.8, col)
    return col


# ------------------------------------------------------------------ main

def build_glb(body_js, body_bin, P, N, UV, J, W, F, jpeg, out_path):
    """the shoulders' writer (the greaves' one), with the gloves' names"""
    ms.build_glb(body_js, body_bin, P, N, UV, J, W, F, jpeg, out_path)
    js, binc = mg.glb_load(out_path)
    js['meshes'][0]['name'] = 'PaddedGloves'
    js['materials'][0]['name'] = 'padded_gloves'
    js['images'][0]['name'] = 'padded_gloves'
    import json
    import struct
    jb = json.dumps(js, separators=(',', ':')).encode()
    while len(jb) % 4:
        jb += b' '
    total = 12 + 8 + len(jb) + 8 + len(binc)
    with open(out_path, 'wb') as fo:
        fo.write(struct.pack('<III', 0x46546C67, 2, total))
        fo.write(struct.pack('<II', len(jb), 0x4E4F534A))
        fo.write(jb)
        fo.write(struct.pack('<II', len(binc), 0x004E4942))
        fo.write(binc)


def make(src, dst, tag, prev_dir):
    js, binc, P, F, UV, J, Wt = ms.load_body(src)
    names, jpos = mg.joint_positions(js, binc)
    nj = len(names)
    JW = np.zeros((len(P), nj))
    for k in range(4):
        np.add.at(JW, (np.arange(len(P)), J[:, k]), Wt[:, k])
    N = welded_normals(P, F)
    body = {'P': P, 'F': F, 'JW': JW, 'N': N, 'UV': UV, 'tex': mg.tex_image(js, binc)}

    # count the glove triangles first (texture cells for both hands)
    ntri = 0
    for side in (1, -1):
        E, H, L, d, up, fw = arm_axis(jpos, side)
        s = (P - E) @ d - L
        ntri += int((np.all(s[F] > -HAND_CUT, axis=1) & np.all(P[F][:, :, 0] * side > 0.15, axis=1)).sum())
    cells = Cells(ntri, 0, ATLAS_Y0, TEX, TEX - ATLAS_Y0)

    Ls = [arm_axis(jpos, s)[2] for s in (1, -1)]
    design = CuffDesign(float(np.mean(Ls)))
    parts = []
    tri_info = []
    for side in (1, -1):
        n0 = len(cells.paint)
        hand = build_hand(side, body, jpos, cells)
        tri_info += [hand['info']] * (len(cells.paint) - n0)
        E, H, L, d, up, fw = arm_axis(jpos, side)
        dsg = CuffDesign(L)
        cuff = build_cuff(side, body, hand, dsg, jpos, nj)
        i = hand['info']
        print(f'  {tag} arm {side:+d}: glove {len(hand["V"])} verts / {len(hand["F"])} tris from {i["tris"]} body tris, '
              f'{i["tips"]} finger tips, knuckles at {i["a_k"]:.3f}; cuff {len(cuff["V"])} verts, '
              f's {cuff["s0"]:.3f}..{cuff["s1"]:.3f} of {L:.3f}, rays missed {cuff["miss"]}/{cuff["n"]}')
        parts.append((hand, cuff))

    Vs, Fs, UVs, Ws = [], [], [], []
    off = 0
    kinds = []
    for hand, cuff in parts:
        for part, kind in ((hand, 0), (cuff, 1)):
            uv = part['UV'] / TEX if kind == 0 else part['UV']
            Vs.append(part['V'])
            Fs.append(part['F'] + off)
            UVs.append(uv)
            Ws.append(part['W'])
            kinds.append(np.full(len(part['V']), kind))
            off += len(part['V'])
    V = np.concatenate(Vs)
    Fm = np.concatenate(Fs)
    UVm = np.concatenate(UVs)
    Wm = np.concatenate(Ws)
    Nm = welded_normals(V, Fm)
    Jm, Wm4 = mg.top4(Wm)

    img = Image.new('RGB', (TEX, TEX), tuple(int(c * 255) for c in LEATHER))
    paint_cuff(design, img)
    img = paint_glove(cells, tri_info, img)
    img = img.filter(ImageFilter.SMOOTH)
    buf = io.BytesIO()
    img.save(buf, 'JPEG', quality=88)
    build_glb(js, binc, V, Nm, UVm, Jm, Wm4, Fm, buf.getvalue(), dst)
    used = sorted(set(names[j] for j in np.unique(Jm[Wm4 > 0])))
    print(f'  {tag}: {len(V)} verts, {len(Fm)} tris, texture cells {cells.cs} texels, bones used: {", ".join(used)}'
          f' -> {dst} ({os.path.getsize(dst)} bytes)')
    if prev_dir:
        img.save(os.path.join(prev_dir, f'gloves_tex_{tag}.png'))
    return {'V': V, 'F': Fm, 'UV': UVm, 'J': Jm, 'W': Wm4, 'N': Nm, 'tex': img, 'body': body, 'parts': parts,
            'kind': np.concatenate(kinds), 'names': names, 'jpos': jpos}


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else '../../../models'
    dst = sys.argv[2] if len(sys.argv) > 2 else src
    prev = sys.argv[3] if len(sys.argv) > 3 else None
    if prev:
        os.makedirs(prev, exist_ok=True)
    make(os.path.join(src, 'player_m.glb'), os.path.join(dst, 'gloves0.glb'), 'male', prev)
    make(os.path.join(src, 'player_f.glb'), os.path.join(dst, 'gloves0_f.glb'), 'female', prev)


if __name__ == '__main__':
    main()
