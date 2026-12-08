#!/usr/bin/env python3
"""Tremor RPG: Padded Boots, skinned to the player rigs.

Builds models/boots0.glb (male, from player_m.glb) and models/boots0_f.glb (female, from player_f.glb).
Same scheme as the greaves (dev/tools/greaves/make_greaves.py, whose GLB / ray helpers this script
imports): each output is a copy of the body file with only the mesh, material and texture swapped, so
nodes, skin, inverse bind matrices and animations are the body's and the bone list matches the wearer.

How the mesh is made, per foot:
  - a tube along a bent axis: down the shin from 20 cm above the ankle joint, round the heel in a
    smooth curve, then forward through the middle of the foot (centres measured from the body mesh);
    64 segments around, a ring every 5 mm, and a domed cap of rings fanning out over the toe;
  - the axis frame is carried along without twisting, so "front" (theta 0) runs down the shin and over
    the instep, "back" (theta pi) down the calf, round the heel and along the sole;
  - each vertex = ray from the axis to the *nearest* body triangle, pushed out 6 mm (3 mm under the
    sole, so the boot doesn't sink into the ground) plus the relief: quilted pillows on the shaft and
    instep, a buckled ankle strap, smooth leather toe cap and heel counter, a welted sole all round,
    a rolled hem at the top;
  - the shaft goes up to 28 cm above the ankle (covers the male body's own boot top).
    From 17.5 cm above the ankle up it is a smooth, thinner leather cuff, so with greaves worn (they end
    19 cm above the ankle) the cuff goes up inside them;
  - skin weights come from the hit triangle (barycentric), smoothed over the tube, top 4 influences.
    Bones: both Legs, Feet and ToeBases (the toes bend with the body's toes). From 15 to 18 cm above the
    ankle up they blend into the greaves' own weights (nearest greaves vertices, read from the greaves
    model next to the body model): the greaves' weights are smoothed more than the body's, so with
    the body's weights the cuff came out through the greaves by up to 12 mm when the knee bends;
  - texture (1024x1024 JPEG): uv = (around, along the tube rows); every feature is painted from the same
    (t, theta, height) fields the relief uses, so the paint sits on the shapes.

Run: python3 make_boots.py <models dir in> <models dir out> [preview dir]
The input dir needs player_m.glb, player_f.glb, greaves0.glb and greaves0_f.glb.
Needs numpy, scipy, Pillow (matplotlib for the preview). Imports ../greaves/make_greaves.py.
"""
import io
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'greaves'))
import make_greaves as mg  # noqa: E402  (GLB io, ray casting, joint positions, top4, fbm)

# ------------------------------------------------------------------ design (meters, in body mesh space)

NSEG = 64            # segments around the foot
RING = 0.005         # ring spacing along the axis
NCAP = 12            # rings in the toe cap fan
BOOT_TOP = 0.28      # top of the shaft above the ankle joint, along the shin (covers the male body's own
                     # boot, which reaches 0.28; the greaves end 0.19 m above the ankle)
GREAVES_W0 = 0.15    # above the ankle: from here up the skin weights blend into the greaves' weights,
GREAVES_W1 = 0.18    # all greaves weights from here up (the part inside the greaves moves with them)
CUFF_BOTTOM = 0.175  # above the ankle: from here up a smooth, thinner cuff that fits inside the greaves
OFFSET_CUFF = 0.0035 # gap between skin and cuff
OFFSET = 0.006       # gap between skin and padding
OFFSET_SOLE = 0.003  # under the foot
QUILT_COLS = 8       # quilt channels around the shaft
QUILT_ROW = 0.040    # quilt pillow height along the axis
PUFF = 0.0042        # pillow height
HEM = 0.018          # rolled hem width at the top
STRAP_W = 0.024      # ankle strap width
SOLE_H = 0.016       # sole band height above the lowest point of the foot
WELT = 0.0035        # how far the sole edge stands out
LEATHER = 0.0028     # toe cap / heel counter thickness over the base
HEEL_LEATHER = 0.0045  # the heel counter is thicker (the body's heel corners move a lot when the ankle bends)
WEIGHT_SMOOTH = 8    # weight smoothing passes over the grid (more let the heel drift from the body's heel)

# theta: 0 = front (shin, then top of the foot), +pi/2 = the outside, -pi/2 = inside, pi = back / sole
SEAM = -0.75 * math.pi  # texture seam at the back of the inner ankle


def foot_centre(P, side, zc, ylim, half=0.012):
    """middle of the body's foot slab at forward position zc (x, y), only this foot's side"""
    s = P[(np.abs(P[:, 2] - zc) < half) & (P[:, 1] < ylim) & (P[:, 0] * side > 0.02)]
    if len(s) < 3:
        return None
    return np.array([(s[:, 0].min() + s[:, 0].max()) * 0.5, (s[:, 1].min() + s[:, 1].max()) * 0.5, zc])


def bezier(p0, p1, p2, p3, n):
    t = np.linspace(0, 1, n)[:, None]
    return (1 - t) ** 3 * p0 + 3 * (1 - t) ** 2 * t * p1 + 3 * (1 - t) * t ** 2 * p2 + t ** 3 * p3


def resample(poly, step):
    seg = np.linalg.norm(np.diff(poly, axis=0), axis=1)
    s = np.concatenate([[0], np.cumsum(seg)])
    n = int(math.ceil(s[-1] / step)) + 1
    si = np.linspace(0, s[-1], n)
    out = np.stack([np.interp(si, s, poly[:, k]) for k in range(3)], 1)
    return out, si


def axis_curve(P, side, jpos):
    """the bent axis (points every RING, arc length t), plus where the bend and the foot start"""
    pre = 'Left' if side > 0 else 'Right'
    K = jpos[pre + 'Leg']
    A = jpos[pre + 'Foot']
    d2 = (A - K) / np.linalg.norm(A - K)          # down the shin
    foot = P[(P[:, 0] * side > 0.02) & (P[:, 1] < A[1] + 0.06)]
    ground = foot[:, 1].min()
    z_tip = foot[:, 2].max()
    top = BOOT_TOP
    p0 = A - d2 * top
    p1 = A - d2 * 0.035
    p2 = foot_centre(P, side, A[2] + 0.06, A[1] + 0.06)
    p3 = foot_centre(P, side, z_tip - 0.03, A[1] + 0.06)
    u23 = (p3 - p2) / np.linalg.norm(p3 - p2)
    L = 0.45 * np.linalg.norm(p2 - p1)
    shaft = np.linspace(p0, p1, 50)
    bend = bezier(p1, p1 + d2 * L, p2 - u23 * L, p2, 60)
    front = np.linspace(p2, p3, 30)
    poly = np.concatenate([shaft, bend[1:], front[1:]])
    C, t = resample(poly, RING)
    t_bend = top - 0.035
    seg = np.linalg.norm(np.diff(bend, axis=0), axis=1).sum()
    t_foot = t_bend + seg
    # tangents: central differences, lightly smoothed
    D = np.gradient(C, axis=0)
    D = ndimage.gaussian_filter1d(D, 1.5, axis=0, mode='nearest')
    D /= np.linalg.norm(D, axis=1, keepdims=True)
    return {'C': C, 't': t, 'D': D, 't_bend': t_bend, 't_foot': t_foot, 'ground': ground,
            'z_tip': z_tip, 'A': A, 'd2': d2, 't_cuff': top - CUFF_BOTTOM}


def transport_frame(D, side):
    """rotation minimising frame: f (theta 0) starts at the front of the shin, o points outside"""
    n = len(D)
    f = np.zeros_like(D)
    fwd = np.array([0.0, 0.0, 1.0])
    f0 = fwd - (D[0] @ fwd) * D[0]
    f[0] = f0 / np.linalg.norm(f0)
    for i in range(1, n):
        v = np.cross(D[i - 1], D[i])
        s = np.linalg.norm(v)
        c = D[i - 1] @ D[i]
        if s < 1e-9:
            f[i] = f[i - 1]
        else:
            k = v / s
            a = math.atan2(s, c)
            x = f[i - 1]
            f[i] = x * math.cos(a) + np.cross(k, x) * math.sin(a) + k * (k @ x) * (1 - math.cos(a))
        f[i] -= (f[i] @ D[i]) * D[i]
        f[i] /= np.linalg.norm(f[i])
    o = np.cross(D, f)
    sgn = 1.0 if o[0, 0] * side > 0 else -1.0
    return f, o * sgn


class Design:
    """Where things are, in (t along the axis, theta around, height above the ground). Shared by relief and paint."""

    def __init__(self, ax):
        self.t_bend = ax['t_bend']
        self.t_cuff = ax['t_cuff']
        self.t_foot = ax['t_foot']
        self.t_end = ax['t'][-1]
        self.t_strap = self.t_bend + 0.30 * (self.t_foot - self.t_bend)   # across the ankle, diagonally
        self.t_toecap = self.t_foot + 0.010                                 # toe cap edge, on the top
        self.heel_t0 = self.t_bend - 0.025
        self.heel_t1 = self.t_foot + 0.035

    def regions(self, t, th, h, cap):
        """t (axis length, cap rows: t_end + fan angle in radians * 0.02), th, h = height of the base surface"""
        r = {}
        thw = np.angle(np.exp(1j * th))
        r['thw'] = thw
        r['hem_top'] = np.clip(1 - t / HEM, 0, 1)
        r['cuff_d'] = (self.t_cuff - t) / 0.004    # > 0 on the cuff
        r['strap_d'] = np.abs(t - self.t_strap) / (STRAP_W * 0.5)
        # toe cap: a curved edge across the top of the foot (further back at the sides), and the whole fan
        edge = self.t_toecap + 0.018 * (1 - np.cos(thw)) * 0.5 * (np.abs(thw) < math.pi * 0.62) \
            + 1.0 * (np.abs(thw) >= math.pi * 0.62)
        r['toe_d'] = (t - edge) / 0.004            # > 0 on the toe cap
        r['toe_d'] = np.where(cap, 10.0, r['toe_d'])
        # heel counter: round the back of the heel, narrow at the top (round the Achilles tendon),
        # reaching the sides lower down; the top corners are rounded off
        s = np.clip((t - self.heel_t0) / (self.heel_t1 - self.heel_t0), 0, 1)
        a = math.pi * (0.86 - 0.36 * np.sin(s * math.pi / 2))
        hb_d = np.minimum.reduce([(np.abs(thw) - a) / 0.12, (t - self.heel_t0) / 0.006,
                                  (self.heel_t1 - t) / 0.006])
        r['heel_d'] = np.where((t > self.heel_t0) & (t < self.heel_t1), hb_d, -1.0)   # > 0 on the heel counter
        r['sole_d'] = (SOLE_H - h) / 0.003          # > 0 on the sole band
        u = (th - SEAM) / (2 * math.pi) % 1.0
        r['u'] = u
        r['qa'] = u * QUILT_COLS
        r['qt'] = t / QUILT_ROW
        return r

    def relief(self, t, th, h, cap):
        r = self.regions(t, th, h, cap)
        fa = r['qa'] % 1.0
        ft = r['qt'] % 1.0
        pillow = (np.sin(math.pi * fa) ** 0.55) * (np.sin(math.pi * ft) ** 0.55) * PUFF
        # padding fades out where the foot gets flat (the instep keeps it)
        hgt = pillow
        # leather parts: smooth, a little proud
        toe = np.clip(r['toe_d'], 0, 1)
        heel = np.clip(r['heel_d'], 0, 1)
        leather = np.maximum(toe, heel)
        hgt = hgt * (1 - leather) + (LEATHER * toe + HEEL_LEATHER * heel) / np.maximum(toe + heel, 1e-6) * leather
        # cuff: smooth and thin (it goes up inside the greaves)
        cuff = np.clip(r['cuff_d'], 0, 1)
        hgt = hgt * (1 - cuff) + 0.0012 * cuff
        # ankle strap pressed over everything
        s_in = r['strap_d'] < 1
        s_near = np.clip(1.6 - r['strap_d'], 0, 1)
        hgt = hgt * (1 - s_near) + 0.0040 * s_in
        # sole: the welt stands out, the band above it is smooth
        sole = np.clip(r['sole_d'], 0, 1)
        hgt = hgt * (1 - sole) + (LEATHER + WELT * np.sin(math.pi * np.clip(r['sole_d'] / 4.0, 0, 1)) ** 0.5) * sole
        # rolled top hem
        m = r['hem_top']
        roll = 0.0022 * np.sin(math.pi * np.clip(m, 0, 1)) + 0.0012 * (m > 0)
        hgt = hgt * (1 - (m > 0)) + roll * (m > 0)
        return hgt


# ------------------------------------------------------------------ geometry

def build_foot(side, body, jpos, nj):
    P, F, JW = body['P'], body['F'], body['JW']
    ax = axis_curve(P, side, jpos)
    C, T1, D = ax['C'], ax['t'], ax['D']
    f, o = transport_frame(D, side)
    design = Design(ax)

    th = SEAM + np.linspace(0, 2 * math.pi, NSEG + 1)   # seam column duplicated
    ncol = NSEG + 1
    nt = len(C)
    # tube rings: origin on the axis, directions round it
    O = np.repeat(C[:, None, :], ncol, 1)
    dirs = np.cos(th)[None, :, None] * f[:, None, :] + np.sin(th)[None, :, None] * o[:, None, :]
    # toe cap fan: from the last ring's directions towards the axis direction, origin at the axis end
    ang = np.linspace(math.pi / 2, 0, NCAP + 1)[1:]
    cdirs = (np.cos(ang)[:, None, None] * D[-1][None, None, :]
             + np.sin(ang)[:, None, None] * dirs[-1][None, :, :])
    cdirs /= np.linalg.norm(cdirs, axis=-1, keepdims=True)
    dirs = np.concatenate([dirs, cdirs], 0)
    O = np.concatenate([O, np.repeat(C[-1][None, None, :], NCAP, 0).repeat(ncol, 1)], 0)
    Tt = np.concatenate([T1, T1[-1] + (math.pi / 2 - ang) * 0.02])           # pseudo length in the fan
    cap = np.concatenate([np.zeros(nt, bool), np.ones(NCAP, bool)])
    rows = len(Tt)
    Tg = np.repeat(Tt[:, None], ncol, 1)
    capg = np.repeat(cap[:, None], ncol, 1)

    # candidate body triangles: this foot's side, below the top of the shaft
    tc = P[F].mean(1)
    yhi = C[0][1] + 0.08
    cand = (tc[:, 1] < yhi) & (tc[:, 0] * side > 0.0) & (np.abs(tc[:, 0]) < 0.32)
    tri = np.nonzero(cand)[0]
    V0 = P[F[tri, 0]]
    E1 = P[F[tri, 1]] - V0
    E2 = P[F[tri, 2]] - V0
    tcen = tc[tri]

    R = np.full((rows, ncol), np.nan)
    hit_tri = np.full((rows, ncol), -1)
    hit_u = np.zeros((rows, ncol))
    hit_v = np.zeros((rows, ncol))
    for i in range(rows):
        near = np.linalg.norm(tcen - O[i, 0], axis=1) < 0.16
        idx = np.nonzero(near)[0]
        dist, ti, bu, bv = mg.ray_tri_nearest(O[i], dirs[i], V0[idx], E1[idx], E2[idx])
        ok = np.isfinite(dist) & (dist < 0.14)
        R[i, ok] = dist[ok]
        hit_tri[i, ok] = tri[idx[ti[ok]]]
        hit_u[i, ok] = bu[ok]
        hit_v[i, ok] = bv[ok]
    miss = np.isnan(R)
    if miss.any():
        filled = R.copy()
        for _ in range(300):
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
    # smooth (the body mesh is low poly), never sink more than 0.5 mm into it (the heel corners of
    # the female body poked through when it was 2 mm)
    Rw = np.concatenate([R[:, :-1]] * 3, axis=1)
    Rs = ndimage.gaussian_filter(Rw, sigma=(1.3, 1.1), mode='nearest')[:, NSEG:2 * NSEG]
    Rs = np.concatenate([Rs, Rs[:, :1]], axis=1)
    Rs = np.maximum(Rs, R - 0.0005)
    # the pole of the toe fan is one point
    Rs[-1, :] = Rs[-1, :].mean()

    # base surface, height above the ground (for the sole), offset thinner under the foot
    base = O + dirs * Rs[..., None]
    h = base[..., 1] - ax['ground']
    down = np.clip((-dirs[..., 1] - 0.35) / 0.4, 0, 1)
    off = OFFSET * (1 - down) + OFFSET_SOLE * down
    cuffw = np.clip((ax['t_cuff'] - Tg) / 0.010, 0, 1)         # thinner gap in the cuff, eased over 1 cm
    off = off * (1 - cuffw) + OFFSET_CUFF * cuffw
    hgt = design.relief(Tg, th[None, :] + 0 * Tg, h, capg)
    rad = Rs + off + hgt
    V = O + dirs * rad[..., None]

    # folded lip at the top (the inside of the hem)
    lip = C[0] + dirs[0] * (Rs[0] + off[0] * 0.25)[:, None] - D[0] * 0.005
    V = np.concatenate([lip[None], V], 0)
    T_ = np.concatenate([Tt[:1] - 0.005, Tt])
    h_ = np.concatenate([h[:1], h], 0)
    cap_ = np.concatenate([[False], cap])

    # weights: barycentric from the hit triangle, then diffused over the grid
    Wg = np.zeros((rows, ncol, nj))
    valid = hit_tri >= 0
    ii, jj = np.nonzero(valid)
    tri_v = F[hit_tri[ii, jj]]
    bu = hit_u[ii, jj][:, None]
    bv = hit_v[ii, jj][:, None]
    Wg[ii, jj] = JW[tri_v[:, 0]] * (1 - bu - bv) + JW[tri_v[:, 1]] * bu + JW[tri_v[:, 2]] * bv
    known = valid.copy()
    for it in range(WEIGHT_SMOOTH):
        Wn = Wg.copy()
        acc = np.zeros_like(Wg)
        cnt = np.zeros((rows, ncol))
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
    Wg[-1, :] = Wg[-1, :].mean(0)          # pole
    Wg = np.concatenate([Wg[:1], Wg], 0)

    # uv: u around, v = row (all fields for the paint are sampled on the same grid)
    nr = V.shape[0]
    u = np.linspace(0, 1, ncol)[None, :].repeat(nr, 0)
    v = (np.arange(nr)[:, None] + 0.5 + 0 * u) / nr

    idx = np.arange(nr * ncol).reshape(nr, ncol)
    a = idx[:-1, :-1].ravel()
    b = idx[:-1, 1:].ravel()
    c = idx[1:, :-1].ravel()
    d = idx[1:, 1:].ravel()
    Fq = np.concatenate([np.stack([a, c, b], 1), np.stack([b, c, d], 1)])
    Vf = V.reshape(-1, 3)
    # drop the zero area triangles at the pole of the toe fan
    area = np.linalg.norm(np.cross(Vf[Fq[:, 1]] - Vf[Fq[:, 0]], Vf[Fq[:, 2]] - Vf[Fq[:, 0]]), axis=1)
    Fq = Fq[area > 1e-12]
    # outward winding check (shaft rows)
    Og = np.concatenate([O[:1], O], 0).reshape(-1, 3)
    n = np.cross(Vf[Fq[:, 1]] - Vf[Fq[:, 0]], Vf[Fq[:, 2]] - Vf[Fq[:, 0]])
    outdir = Vf[Fq[:, 0]] - Og[Fq[:, 0]]
    if (np.einsum('ij,ij->i', n, outdir) < 0).mean() > 0.5:
        Fq = Fq[:, [0, 2, 1]]

    # fold check: consecutive tube rings must keep going along the axis
    Vt = V[1:nt + 1]
    step = np.einsum('ijk,ik->ij', Vt[1:] - Vt[:-1], D[:-1])
    folds = int((step <= 0).sum())

    grid = {'t': np.concatenate([T_[:, None]] * ncol, 1), 'th': np.repeat(th[None, :], nr, 0),
            'h': h_, 'cap': np.repeat(cap_[:, None], ncol, 1)}
    return {'V': Vf, 'UV': np.stack([u.ravel(), v.ravel()], 1), 'W': Wg.reshape(-1, nj), 'F': Fq,
            'grid_shape': (nr, ncol), 'fields': grid, 'design': design, 'ax': ax,
            'miss': int(miss.sum()), 'n': int(miss.size), 'folds': folds}


def vertex_normals(V, F, grid_list):
    N = np.zeros_like(V)
    fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    for k in range(3):
        np.add.at(N, F[:, k], fn)
    off = 0
    for rows, ncol in grid_list:
        g = N[off:off + rows * ncol].reshape(rows, ncol, 3)
        s = g[:, 0] + g[:, -1]          # weld the seam columns
        g[:, 0] = s
        g[:, -1] = s
        g[-1, :] = g[-1, :].sum(0)      # and the toe pole
        N[off:off + rows * ncol] = g.reshape(-1, 3)
        off += rows * ncol
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
    return N


# ------------------------------------------------------------------ texture

def paint_texture(foot, size=1024, seed=11):
    """painted in uv = (around, row) space; the fields of one foot (both feet share the layout)"""
    rows, ncol = foot['grid_shape']
    fl = foot['fields']
    design = foot['design']
    H = W = size
    vv = (np.arange(H) + 0.5) / H * rows - 0.5        # row coordinate
    uu = (np.arange(W) + 0.5) / W * (ncol - 1)        # column coordinate
    UU, VV = np.meshgrid(uu, vv)
    coords = [np.clip(VV, 0, rows - 1), UU]
    t = ndimage.map_coordinates(fl['t'], coords, order=1, mode='nearest')
    h = ndimage.map_coordinates(fl['h'], coords, order=1, mode='nearest')
    capf = ndimage.map_coordinates(fl['cap'].astype(float), coords, order=1, mode='nearest') > 0.5
    U = UU / (ncol - 1)
    th = SEAM + U * 2 * math.pi
    r = design.regions(t, th, h, capf)

    grain = mg.fbm((H, W), seed, 6, 6)
    fine = mg.fbm((H, W), seed + 1, 3, 96)
    mottle = mg.fbm((H, W), seed + 2, 4, 4)
    thread = np.array([0.76, 0.64, 0.47])
    px_row = H / rows                                   # pixels per tube row

    # quilted padding (same warm brown as the greaves)
    base = np.array([0.50, 0.30, 0.18])
    fa = r['qa'] % 1.0
    ft = r['qt'] % 1.0
    pill = (np.sin(math.pi * fa) ** 0.55) * (np.sin(math.pi * ft) ** 0.55)
    col = base[None, None] * (0.80 + 0.30 * pill[..., None])
    col *= (1 + 0.10 * grain + 0.05 * fine + 0.08 * mottle)[..., None]
    px_a = W / QUILT_COLS
    px_t = px_row * QUILT_ROW / RING
    da = np.minimum(fa, 1 - fa) * px_a
    dt = np.minimum(ft, 1 - ft) * px_t
    crease = np.minimum(da, dt)
    col *= (0.55 + 0.45 * np.clip(crease / 6.0, 0, 1))[..., None]
    dash_a = ((t / 0.008) % 1.0) < 0.6
    dash_t = ((U * W / 9.0) % 1.0) < 0.6
    st = ((da < 1.4) & dash_a) | ((dt < 1.4) & dash_t)
    col = np.where(st[..., None], thread * (0.85 + 0.15 * fine[..., None]), col)

    # smooth leather: toe cap and heel counter, stitched edges
    lcol = np.array([0.40, 0.23, 0.12]) * (1 + 0.12 * grain + 0.05 * fine + 0.06 * mottle)[..., None]
    for key in ('toe_d', 'heel_d'):
        dd = r[key]
        on = dd > 0
        col = np.where(on[..., None], lcol, col)
        sh = (dd <= 0) & (dd > -1.2) & (dd > -50)
        col = np.where(sh[..., None], col * (0.62 + 0.38 * np.clip(-dd / 1.2, 0, 1))[..., None], col)
        stl = on & (dd > 0.9) & (dd < 1.6) & (((U * W / 7.0) % 1.0) < 0.55)
        if key == 'heel_d':
            stl = on & (dd > 0.9) & (dd < 1.6) & ((((U * W + VV * px_row) / 7.0) % 1.0) < 0.55)
        col = np.where(stl[..., None], thread * 0.8, col)
    # cuff: smooth leather with a stitched seam where the quilting starts
    cd = r['cuff_d']
    con = cd > 0
    ccol = np.array([0.36, 0.21, 0.11]) * (1 + 0.12 * grain + 0.05 * fine + 0.06 * mottle)[..., None]
    col = np.where(con[..., None], ccol, col)
    cst = con & (cd > 0.8) & (cd < 1.5) & (((U * W / 7.0) % 1.0) < 0.55)
    col = np.where(cst[..., None], thread * 0.8, col)
    csh = (cd <= 0) & (cd > -1.0)
    col = np.where(csh[..., None], col * (0.62 + 0.38 * np.clip(-cd, 0, 1))[..., None], col)
    # a little shine on the toe
    toe_on = r['toe_d'] > 0
    col = np.where(toe_on[..., None], col * (1 + 0.18 * np.clip(np.cos(r['thw']), 0, 1))[..., None], col)

    # ankle strap: dark leather, stitched edges, buckle on the outside
    sd = r['strap_d']
    strap = sd < 1
    sc = np.array([0.26, 0.15, 0.085]) * (1 + 0.15 * grain + 0.06 * fine)[..., None]
    sc *= (0.75 + 0.25 * np.sqrt(np.clip(1 - sd ** 2, 0, 1)))[..., None]
    edge = strap & (sd > 0.70) & (sd < 0.82) & (((U * W / 7.0) % 1.0) < 0.55)
    col = np.where(strap[..., None], sc, col)
    col = np.where(edge[..., None], thread * 0.8, col)
    sh = (sd >= 1) & (sd < 1.35)
    col = np.where(sh[..., None], col * (0.6 + 0.4 * ((sd - 1) / 0.35))[..., None], col)

    # sole: very dark, a lighter welt line with stitches
    sdd = r['sole_d']
    sole = sdd > 0
    solec = np.array([0.15, 0.10, 0.07]) * (1 + 0.10 * grain + 0.05 * fine)[..., None]
    col = np.where(sole[..., None], solec, col)
    welt = sole & (sdd < 1.0)
    col = np.where(welt[..., None], np.array([0.30, 0.19, 0.11]) * (1 + 0.1 * fine)[..., None], col)
    wst = sole & (sdd > 1.1) & (sdd < 1.6) & (((U * W / 6.0) % 1.0) < 0.5)
    col = np.where(wst[..., None], thread * 0.7, col)
    above = (sdd <= 0) & (sdd > -1.0)
    col = np.where(above[..., None], col * (0.6 + 0.4 * np.clip(-sdd, 0, 1))[..., None], col)

    # rolled hem at the top
    m = r['hem_top']
    hm = m > 0
    hc = np.array([0.30, 0.17, 0.10]) * (0.75 + 0.35 * np.sin(math.pi * np.clip(m, 0, 1)))[..., None]
    hc *= (1 + 0.12 * grain)[..., None]
    col = np.where(hm[..., None], hc, col)
    hs = hm & (np.abs(m - 0.25) < 0.06) & (((U * W / 7.0) % 1.0) < 0.55)
    col = np.where(hs[..., None], thread * 0.8, col)

    img = Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    # buckle on the outside of the strap (theta = +pi/2). Rows are not evenly spaced in t near the
    # bend, so find the strap's row from the fields.
    u_out = ((math.pi / 2 - SEAM) / (2 * math.pi)) % 1.0
    col_out = u_out * (ncol - 1)
    tcol = fl['t'][:, int(round(col_out))]
    rr = np.interp(design.t_strap, tcol[1:], np.arange(1, len(tcol)))   # rows increase with t
    cy = (rr + 0.5) / rows * H
    cx = u_out * W
    hh = STRAP_W / RING * px_row * 0.62
    ww = hh * 0.85
    metal = (205, 196, 172)
    dark = (60, 50, 40)
    d.rectangle([cx, cy - hh * 0.55, cx + ww * 2.6, cy + hh * 0.55], fill=(58, 33, 18))
    d.rectangle([cx + ww * 2.6 - 3, cy - hh * 0.55, cx + ww * 2.6, cy + hh * 0.55], fill=(40, 22, 12))
    for hx in (cx + ww * 1.5, cx + ww * 2.1):
        d.ellipse([hx - 2.5, cy - 2.5, hx + 2.5, cy + 2.5], fill=(25, 14, 8))
    d.rectangle([cx - ww, cy - hh, cx + ww, cy + hh], outline=dark, width=6)
    d.rectangle([cx - ww, cy - hh, cx + ww, cy + hh], outline=metal, width=4)
    d.line([cx - ww * 0.1, cy - hh, cx - ww * 0.1, cy + hh], fill=metal, width=3)
    d.line([cx - ww * 0.1, cy, cx + ww * 1.1, cy], fill=(180, 170, 150), width=3)
    d.line([cx - ww + 2, cy - hh + 2, cx + ww - 2, cy - hh + 2], fill=(240, 236, 220), width=1)
    img = img.filter(ImageFilter.SMOOTH)
    return img


# ------------------------------------------------------------------ output

def build_glb(body_js, body_bin, P, N, UV, J, W, F, jpeg, out_path):
    """the greaves' writer, with the boots' names"""
    import json
    import struct
    import copy
    js = copy.deepcopy(body_js)
    w = mg.GlbWriter()
    remap = {}

    def keep(i):
        if i not in remap:
            a = body_js['accessors'][i]
            arr = mg.acc_raw(body_js, body_bin, i)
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
    js['meshes'] = [{'name': 'PaddedBoots', 'primitives': [prim]}]
    mesh_node = [i for i, n in enumerate(js['nodes']) if 'mesh' in n]
    assert len(mesh_node) == 1
    js['nodes'][mesh_node[0]]['mesh'] = 0

    mat = copy.deepcopy(body_js['materials'][0])
    mat['name'] = 'padded_boots'
    mat['pbrMetallicRoughness'] = {'baseColorTexture': {'index': 0}, 'metallicFactor': 0, 'roughnessFactor': 0}
    mat['doubleSided'] = True
    js['materials'] = [mat]
    js['images'] = [{'name': 'padded_boots', 'mimeType': 'image/jpeg', 'bufferView': w.view(jpeg)}]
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
    with open(out_path, 'wb') as fo:
        fo.write(struct.pack('<III', 0x46546C67, 2, total))
        fo.write(struct.pack('<II', len(jb), 0x4E4F534A))
        fo.write(jb)
        fo.write(struct.pack('<II', len(w.bin), 0x004E4942))
        fo.write(w.bin)


def blend_greaves_weights(V, W, greaves_path, jpos, nj):
    """from GREAVES_W0 to GREAVES_W1 above the ankle, blend into the greaves' weights (same skeleton)"""
    from scipy.spatial import cKDTree
    gjs, gbin = mg.glb_load(greaves_path)
    gp = gjs['meshes'][0]['primitives'][0]
    GP = mg.acc_f(gjs, gbin, gp['attributes']['POSITION']).astype(np.float64)
    GJ = mg.acc_raw(gjs, gbin, gp['attributes']['JOINTS_0']).astype(np.int64)
    GW = mg.acc_f(gjs, gbin, gp['attributes']['WEIGHTS_0']).astype(np.float64)
    gnames = [gjs['nodes'][j]['name'] for j in gjs['skins'][0]['joints']]
    assert len(gnames) == nj, 'greaves model has a different skeleton'
    GWf = np.zeros((len(GP), nj))
    for k in range(4):
        np.add.at(GWf, (np.arange(len(GP)), GJ[:, k]), GW[:, k])
    hgt = np.zeros(len(V))
    for pre, side in (('Left', 1), ('Right', -1)):
        A = jpos[pre + 'Foot']
        K = jpos[pre + 'Leg']
        d = (K - A) / np.linalg.norm(K - A)
        m = V[:, 0] * side > 0
        hgt[m] = (V[m] - A) @ d
    b = np.clip((hgt - GREAVES_W0) / (GREAVES_W1 - GREAVES_W0), 0, 1)
    b = b * b * (3 - 2 * b)
    sel = b > 0
    tr = cKDTree(GP)
    dist, idx = tr.query(V[sel], k=4)
    iw = 1.0 / np.maximum(dist, 1e-4)
    iw /= iw.sum(1, keepdims=True)
    Wg = np.einsum('nk,nkj->nj', iw, GWf[idx])
    out = W.copy()
    out[sel] = W[sel] * (1 - b[sel, None]) + Wg * b[sel, None]
    return out


def make(src, dst, greaves_path, tag, prev_dir):
    js, binc = mg.glb_load(src)
    prim = js['meshes'][0]['primitives'][0]
    P = mg.acc_f(js, binc, prim['attributes']['POSITION']).astype(np.float64)
    F = mg.acc_raw(js, binc, prim['indices']).reshape(-1, 3).astype(np.int64)
    UV = mg.acc_f(js, binc, prim['attributes']['TEXCOORD_0']).astype(np.float64)
    J = mg.acc_raw(js, binc, prim['attributes']['JOINTS_0']).astype(np.int64)
    Wt = mg.acc_f(js, binc, prim['attributes']['WEIGHTS_0']).astype(np.float64)
    names, jpos = mg.joint_positions(js, binc)
    nj = len(names)
    JW = np.zeros((len(P), nj))
    for k in range(4):
        np.add.at(JW, (np.arange(len(P)), J[:, k]), Wt[:, k])
    body = {'P': P, 'F': F, 'JW': JW, 'UV': UV, 'tex': mg.tex_image(js, binc)}

    Vs, Fs, UVs, Ws, grids, feet = [], [], [], [], [], []
    off = 0
    for side in (1, -1):
        ft = build_foot(side, body, jpos, nj)
        print(f'  {tag} foot {side:+d}: {len(ft["V"])} verts, {len(ft["F"])} tris, rays missed {ft["miss"]}/{ft["n"]}, folds {ft["folds"]}')
        Vs.append(ft['V'])
        Fs.append(ft['F'] + off)
        UVs.append(ft['UV'])
        Ws.append(ft['W'])
        grids.append(ft['grid_shape'])
        feet.append(ft)
        off += len(ft['V'])
    V = np.concatenate(Vs)
    Fm = np.concatenate(Fs)
    UVm = np.concatenate(UVs)
    Wm = np.concatenate(Ws)
    Wm = blend_greaves_weights(V, Wm, greaves_path, jpos, nj)
    N = vertex_normals(V, Fm, grids)
    Jm, Wm4 = mg.top4(Wm)

    tex = paint_texture(feet[0])
    buf = io.BytesIO()
    tex.save(buf, 'JPEG', quality=90)
    build_glb(js, binc, V, N, UVm, Jm, Wm4, Fm, buf.getvalue(), dst)
    used = sorted(set(names[j] for j in np.unique(Jm[Wm4 > 0])))
    print(f'  {tag}: {len(V)} verts, {len(Fm)} tris, bones used: {", ".join(used)} -> {dst} ({os.path.getsize(dst)} bytes)')
    if prev_dir:
        tex.save(os.path.join(prev_dir, f'boots_tex_{tag}.png'))
        mg.preview(body, V, Fm, UVm, tex, os.path.join(prev_dir, f'boots_preview_{tag}.png'), f'Padded Boots ({tag})')
    return feet


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else '../../../models'
    dst = sys.argv[2] if len(sys.argv) > 2 else src
    prev = sys.argv[3] if len(sys.argv) > 3 else None
    if prev:
        os.makedirs(prev, exist_ok=True)
    make(os.path.join(src, 'player_m.glb'), os.path.join(dst, 'boots0.glb'), os.path.join(src, 'greaves0.glb'), 'male', prev)
    make(os.path.join(src, 'player_f.glb'), os.path.join(dst, 'boots0_f.glb'), os.path.join(src, 'greaves0_f.glb'), 'female', prev)


if __name__ == '__main__':
    main()
