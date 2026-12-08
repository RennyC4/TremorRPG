#!/usr/bin/env python3
"""Tremor RPG: Padded Shoulders (pauldrons), skinned to the player rigs.

Builds models/shoulders0.glb (male, from player_m.glb) and models/shoulders0_f.glb (female, from
player_f.glb). Same scheme as the greaves and boots (dev/tools/greaves/make_greaves.py, whose GLB / ray
helpers this script imports): each output is a copy of the body file with only the mesh, material and
texture swapped, so nodes, skin, inverse bind matrices and animations are the body's and the bone list
matches the wearer.

How the mesh is made, per shoulder:
  - a patch over the shoulder cap, laid out in (s, theta) around the upper arm's axis: s along the arm
    from the Arm joint (negative = towards the neck), theta round the arm (0 = up, + = front, - = back);
  - it starts PAULDRON_IN from the neck (outside the Bandit Hood's mantle) and runs PAULDRON_LEN of the
    upper arm past the joint; front / back it reaches +-70 degrees at the neck end, +-112 on the arm, the
    outer corners rounded; where the Padded Armor vest is under it (the inner part), it only covers where
    the vest is at most ARMOR_MAX thick, so it never floats far off the shoulder without the vest;
  - each vertex = ray from the axis to the *nearest* body triangle and the nearest vest triangle: it
    sits OFFSET above the higher of the two, plus the relief: a domed, quilted cap and two quilted lames
    below it, each tucked under the rolled edge of the one above, a rolled hem along the neck edge and
    a leather binding down the front and back edges;
  - a skirt all round the edge turns down to 4 mm above the skin (the vest hides it where worn), so the
    pad looks solid from any side;
  - skin weights come from the hit body triangle (barycentric), smoothed over the patch, top 4;
  - texture (1024x1024 JPEG): uv = (column, row) of the patch; every feature is painted from the same
    (s, theta) fields the relief uses, so the paint sits on the shapes.

Run: python3 make_shoulders.py <models dir in> <models dir out> [preview dir]
The input dir needs player_m.glb, player_f.glb, armor0.glb and armor0_f.glb.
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

# inner edge: this far from the neck sideways. The Bandit Hood's mantle reaches ~0.156 m from the
# head's centre line (0.935 scale on the female rig), so the pad starts outside it.
PAULDRON_IN = {'male': 0.172, 'female': 0.140}
PAULDRON_LEN = 0.48   # outer edge (top middle): this fraction of the upper arm past the Arm joint
ROW = 0.004           # row spacing along the arm
NCOL = 73             # columns front to back
TH_IN = math.radians(70)    # front reach at the neck end
TH_IN_BACK = math.radians(35)  # back reach at the neck end: clear of the Tattered Cape's collar
TH_ARM = math.radians(112)  # ... and over the arm (the armpit stays open)
CORNER = 0.30         # outer corners rounded: the edge comes up this fraction of the length at the sides
ARMOR_MAX = 0.042     # only cover the vest where it's at most this thick (no floating without it)
OFFSET = 0.008        # gap between skin (or vest) and padding
LIP_OFF = 0.004       # the skirt round the edge stops this far above the skin
DOME_H = 0.022        # the cap's dome
FLARE = 0.020         # the lames flare out from the arm towards the outer edge (a bell, not a sleeve)
LAME1 = 0.54          # lame edges, fractions of the length from the neck end
LAME2 = 0.78
STEP = 0.0045         # each lame starts this far under the rolled edge of the one above
ROLL = 0.0035         # rolled edge at the bottom of the cap and each lame
ROLL_W = 0.009        # its width along the arm
PUFF = 0.0040         # quilt pillow height
QUILT_TH = math.radians(26)  # quilt channel width round the arm
HEM_W = 0.016         # rolled hem along the neck edge
BIND_W = math.radians(7)     # leather binding down the front and back edges
WEIGHT_SMOOTH = 30    # weight smoothing passes over the patch

UV_MARGIN = 0.5       # texture: half a texel row / column of hem colour round the patch


class Design:
    """Where things are, in (s along the arm, theta round it). Shared by relief and paint."""

    def __init__(self, s_in, s_out):
        self.s_in = s_in
        self.s_out = s_out
        self.L = s_out - s_in
        self.s_b1 = s_in + LAME1 * self.L
        self.s_b2 = s_in + LAME2 * self.L
        self.s_dome = s_in + 0.28 * self.L

    def th_lim(self, s, back=False):
        """front (or back) reach at s, before the vest limit"""
        a = np.clip((np.asarray(s) - self.s_in) / (0.45 * self.L), 0, 1)
        a = a * a * (3 - 2 * a)
        t0 = TH_IN_BACK if back else TH_IN
        return t0 + (TH_ARM - t0) * a

    def s_end(self, v):
        """outer edge at v (-1 back .. 1 front): rounded corners"""
        return self.s_out - CORNER * self.L * np.asarray(v) ** 2

    def regions(self, s, th, v):
        s = np.asarray(s, dtype=np.float64)
        th = np.asarray(th, dtype=np.float64)
        v = np.asarray(v, dtype=np.float64)
        r = {}
        # which part: 0 cap, 1 middle lame, 2 bottom lame
        part = np.where(s < self.s_b1, 0, np.where(s < self.s_b2, 1, 2))
        r['part'] = part
        top = np.where(part == 0, self.s_in, np.where(part == 1, self.s_b1, self.s_b2))
        bot = np.where(part == 0, self.s_b1, np.where(part == 1, self.s_b2, self.s_end(v)))
        r['f'] = (s - top) / np.maximum(bot - top, 1e-6)     # 0 .. 1 down the part
        r['to_bot'] = bot - s                                 # meters to the part's lower edge
        r['from_top'] = s - top
        r['hem'] = np.clip(1 - (s - self.s_in) / HEM_W, 0, 1) * (s >= self.s_in - 1e-6)
        r['bind'] = np.clip(1 - (1 - np.abs(v)) * (self.th_lim(s, back=False) * (v >= 0) + self.th_lim(s, back=True) * (v < 0)) / BIND_W, 0, 1)
        # quilt cells: channels round the arm, rows along it (2 on the cap, 1 on each lame)
        r['qa'] = th / QUILT_TH + 0.5
        nrow = np.where(part == 0, 2.0, 1.0)
        r['qt'] = r['f'] * nrow
        ds = (s - self.s_dome) / (0.48 * self.L)
        dt = th / math.radians(105)
        r['dome'] = np.sqrt(np.clip(1 - ds ** 2 - dt ** 2, 0, 1))
        return r

    def relief(self, s, th, v):
        """height over the base offset: base shape (dome, flare, lame steps) + surface detail on top"""
        r = self.regions(s, th, v)
        fa = r['qa'] % 1.0
        ft = r['qt'] % 1.0
        pillow = (np.sin(math.pi * fa) ** 0.6) * (np.sin(math.pi * ft) ** 0.6) * PUFF
        a = np.clip((s - self.s_in) / self.L, 0, 1)
        flare = FLARE * np.clip((a - 0.35) / 0.65, 0, 1) ** 1.5
        base = DOME_H * r['dome'] + flare
        # lames 1, 2: tucked under the roll above, rising over their first 30%
        rise = np.clip(r['from_top'] / (0.30 * (self.s_b2 - self.s_b1)), 0, 1)
        rise = rise * rise * (3 - 2 * rise)
        base = np.where(r['part'] > 0, base - STEP * (1 - rise), base)
        # rolled edge at the bottom of each part: quilting pressed flat under it
        rb = np.clip(1 - r['to_bot'] / ROLL_W, 0, 1)
        roll = ROLL * np.sin(math.pi * 0.5 * rb) * (rb > 0)
        detail = np.where(rb > 0, pillow * 0.15 + roll, pillow)
        # rolled hem along the neck edge
        m = r['hem']
        hem = 0.004 * np.sin(math.pi * np.clip(m, 0, 1)) + 0.002 * (m > 0)
        detail = np.where(m > 0, hem, detail)
        # binding down the front and back edges: flat leather
        b = r['bind']
        detail = detail * (1 - b) + 0.0015 * b
        return np.maximum(base + detail, -STEP)


# ------------------------------------------------------------------ geometry

def arm_frame(jpos, side):
    pre = 'Left' if side > 0 else 'Right'
    A = jpos[pre + 'Arm']
    E = jpos[pre + 'ForeArm']
    d = (E - A) / np.linalg.norm(E - A)
    up = np.array([0.0, 1.0, 0.0])
    up = up - d * (up @ d)
    up /= np.linalg.norm(up)
    fw = np.array([0.0, 0.0, 1.0])
    fw = fw - d * (fw @ d) - up * (fw @ up)
    fw /= np.linalg.norm(fw)
    return A, E, d, up, fw


def tri_set(P, F, side, xmin, ymin):
    tc = P[F].mean(1)
    sel = np.nonzero((tc[:, 0] * side > xmin) & (tc[:, 1] > ymin))[0]
    V0 = P[F[sel, 0]]
    return sel, V0, P[F[sel, 1]] - V0, P[F[sel, 2]] - V0


def cast_grid(O, D, tris):
    """nearest hit for each ray (O, D: nrow x ncol x 3)"""
    sel, V0, E1, E2 = tris
    nr, nc = O.shape[:2]
    R = np.full((nr, nc), np.nan)
    T = np.full((nr, nc), -1)
    U = np.zeros((nr, nc))
    Vb = np.zeros((nr, nc))
    for i in range(nr):
        near = np.linalg.norm(V0 - O[i, 0], axis=1) < 0.35
        idx = np.nonzero(near)[0]
        dist, ti, bu, bv = mg.ray_tri_nearest(O[i], D[i], V0[idx], E1[idx], E2[idx])
        ok = np.isfinite(dist) & (dist < 0.30)
        R[i, ok] = dist[ok]
        T[i, ok] = sel[idx[ti[ok]]]
        U[i, ok] = bu[ok]
        Vb[i, ok] = bv[ok]
    return R, T, U, Vb


def ray_tri_farthest(orig, dirs, V0, E1, E2, dmax):
    """farthest positive hit per ray closer than dmax (per ray): the vest's outer layer (straps, flaps)"""
    n = len(dirs)
    best = np.full(n, -np.inf)
    for s in range(0, len(V0), 4096):
        v0 = V0[s:s + 4096]
        e1 = E1[s:s + 4096]
        e2 = E2[s:s + 4096]
        p = np.cross(dirs[:, None, :], e2[None])
        det = np.einsum('nmk,mk->nm', p, e1)
        ok = np.abs(det) > 1e-12
        inv = np.where(ok, 1.0 / np.where(ok, det, 1), 0)
        tv = orig[:, None, :] - v0[None]
        u = np.einsum('nmk,nmk->nm', tv, p) * inv
        q = np.cross(tv, e1[None])
        v = np.einsum('nk,nmk->nm', dirs, q) * inv
        d = np.einsum('mk,nmk->nm', e2, q) * inv
        hit = ok & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (d > 1e-5) & (d < dmax[:, None])
        d = np.where(hit, d, -np.inf)
        best = np.maximum(best, d.max(1))
    return np.where(np.isfinite(best), best, np.nan)


def cast_far(O, D, tris, Rb, reach):
    """farthest vest hit per ray, at most `reach` beyond the body"""
    sel, V0, E1, E2 = tris
    nr, nc = O.shape[:2]
    R = np.full((nr, nc), np.nan)
    for i in range(nr):
        near = np.linalg.norm(V0 - O[i, 0], axis=1) < 0.35
        idx = np.nonzero(near)[0]
        rb = np.where(np.isfinite(Rb[i]), Rb[i], 0.0)
        R[i] = ray_tri_farthest(O[i], D[i], V0[idx], E1[idx], E2[idx], rb + reach)
    return R


def fill_nan(R):
    R = R.copy()
    for _ in range(400):
        m = np.isnan(R)
        if not m.any():
            break
        acc = np.zeros_like(R)
        cnt = np.zeros_like(R)
        for di, dj in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            sh = np.roll(R, (di, dj), axis=(0, 1))
            if di == 1:
                sh[0] = np.nan
            if di == -1:
                sh[-1] = np.nan
            if dj == 1:
                sh[:, 0] = np.nan
            if dj == -1:
                sh[:, -1] = np.nan
            g = ~np.isnan(sh)
            acc[g] += sh[g]
            cnt[g] += 1
        upd = m & (cnt > 0)
        R[upd] = acc[upd] / cnt[upd]
    return R


def vest_limit(design, A, d, up, fw, body_tris, armor_tris, side):
    """front / back reach per s where the vest under the pad is no thicker than ARMOR_MAX"""
    ss = np.linspace(design.s_in, design.s_out, 48)
    ths = np.radians(np.arange(0, 131, 2.0))
    lim_f = np.full(len(ss), TH_ARM)
    lim_b = np.full(len(ss), TH_ARM)
    for sign, lim in ((1, lim_f), (-1, lim_b)):
        th = sign * ths
        O = (A + d * ss[:, None])[:, None, :].repeat(len(th), 1)
        D = (np.cos(th)[:, None] * up + np.sin(th)[:, None] * fw)[None].repeat(len(ss), 0)
        Rb, _, _, _ = cast_grid(O, D, body_tris)
        Ra = cast_far(O, D, armor_tris, Rb, 0.08)
        thick = np.where(np.isfinite(Ra) & np.isfinite(Rb), Ra - Rb, 0.0)
        for i in range(len(ss)):
            bad = np.nonzero(thick[i] > ARMOR_MAX)[0]
            if len(bad):
                lim[i] = max(ths[bad[0]] - math.radians(6), math.radians(40))
    # smooth along s, never wider than measured
    lf = np.minimum(ndimage.gaussian_filter1d(lim_f, 2.0, mode='nearest'), lim_f)
    lb = np.minimum(ndimage.gaussian_filter1d(lim_b, 2.0, mode='nearest'), lim_b)
    return ss, lf, lb


def build_shoulder(side, body, armor, design, jpos, nj, xin):
    P, F, JW = body['P'], body['F'], body['JW']
    A, E, d, up, fw = arm_frame(jpos, side)
    body_tris = tri_set(P, F, side, xin - 0.10, A[1] - 0.25)
    armor_tris = tri_set(armor['P'], armor['F'], side, xin - 0.10, A[1] - 0.25)

    ss, lf, lb = vest_limit(design, A, d, up, fw, body_tris, armor_tris, side)

    # grid: rows from the neck edge to the (rounded) outer edge, columns back (-1) to front (+1)
    nrow = design.nrow
    u = np.linspace(0, 1, nrow)
    v = np.linspace(-1, 1, NCOL)
    S = design.s_in + u[:, None] * (design.s_end(v)[None, :] - design.s_in)
    lim_front = np.minimum(design.th_lim(S), np.interp(S, ss, lf))
    lim_back = np.minimum(design.th_lim(S, back=True), np.interp(S, ss, lb))
    TH = np.where(v[None, :] >= 0, v[None, :] * lim_front, v[None, :] * lim_back)
    Vn = np.broadcast_to(v[None, :], S.shape)

    O = A + d * S[..., None]
    D = np.cos(TH)[..., None] * up + np.sin(TH)[..., None] * fw
    Rb, Tb, Ub, Vb = cast_grid(O, D, body_tris)
    miss = int(np.isnan(Rb).sum())
    Rb = fill_nan(Rb)
    Ra = cast_far(O, D, armor_tris, Rb, ARMOR_MAX + 0.010)
    vest = np.isfinite(Ra) & (Ra - Rb < ARMOR_MAX + 0.004) & (Ra > Rb - 0.01)
    R = np.where(vest, np.maximum(Rb, Ra), Rb)
    # smooth (the meshes are low poly): never lower than the body / vest
    Rs = ndimage.gaussian_filter(R, sigma=(1.5, 1.5), mode='nearest')
    Rs = np.maximum(Rs, R)

    H = design.relief(S, TH, Vn)
    V = O + D * (Rs + OFFSET + H)[..., None]

    # skirt: a ring of vertices round the patch, at the same (s, theta) as the edge, 4 mm off the skin
    def skirt(i, j):
        return O[i, j] + D[i, j] * np.asarray(Rb[i, j] + LIP_OFF)[..., None]
    nr, nc = S.shape
    G = np.zeros((nr + 2, nc + 2, 3))
    G[1:-1, 1:-1] = V
    G[0, 1:-1] = skirt(0, slice(None))
    G[-1, 1:-1] = skirt(-1, slice(None))
    G[1:-1, 0] = skirt(slice(None), 0)
    G[1:-1, -1] = skirt(slice(None), -1)
    G[0, 0] = skirt(0, 0)
    G[0, -1] = skirt(0, -1)
    G[-1, 0] = skirt(-1, 0)
    G[-1, -1] = skirt(-1, -1)

    # weights: barycentric from the hit body triangle, smoothed over the patch
    Wg = np.zeros((nr, nc, nj))
    valid = Tb >= 0
    ii, jj = np.nonzero(valid)
    tv = F[Tb[ii, jj]]
    bu = Ub[ii, jj][:, None]
    bv = Vb[ii, jj][:, None]
    Wg[ii, jj] = JW[tv[:, 0]] * (1 - bu - bv) + JW[tv[:, 1]] * bu + JW[tv[:, 2]] * bv
    known = valid.copy()
    for _ in range(WEIGHT_SMOOTH):
        acc = np.zeros_like(Wg)
        cnt = np.zeros((nr, nc))
        for di, dj in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            sh = np.roll(Wg, (di, dj), axis=(0, 1))
            k = np.roll(known, (di, dj), axis=(0, 1))
            if di == 1:
                k[0] = False
            if di == -1:
                k[-1] = False
            if dj == 1:
                k[:, 0] = False
            if dj == -1:
                k[:, -1] = False
            acc[k] += sh[k]
            cnt[k] += 1
        avg = np.where(cnt[..., None] > 0, acc / np.maximum(cnt, 1)[..., None], 0)
        Wn = Wg.copy()
        Wn[~known] = avg[~known]
        sm = known & (cnt > 0)
        Wn[sm] = 0.6 * Wg[sm] + 0.4 * avg[sm]
        known = known | (cnt > 0)
        Wg = Wn
    WG = np.pad(Wg, ((1, 1), (1, 1), (0, 0)), mode='edge')

    # uv: the patch's (column, row), the skirt ring on the edge texels
    gu = (np.arange(nc + 2) - 0.5).clip(0, nc - 1)
    gv = (np.arange(nr + 2) - 0.5).clip(0, nr - 1)
    UVu = (gu + UV_MARGIN) / (nc - 1 + 2 * UV_MARGIN)
    UVv = (gv + UV_MARGIN) / (nr - 1 + 2 * UV_MARGIN)
    UV = np.stack(np.meshgrid(UVu, UVv), -1)

    # faces
    rows, cols = nr + 2, nc + 2
    idx = np.arange(rows * cols).reshape(rows, cols)
    a = idx[:-1, :-1].ravel()
    b = idx[:-1, 1:].ravel()
    c = idx[1:, :-1].ravel()
    e = idx[1:, 1:].ravel()
    Fq = np.concatenate([np.stack([a, c, b], 1), np.stack([b, c, e], 1)])
    Vf = G.reshape(-1, 3)
    # outward winding, judged on the inner patch
    n = np.cross(Vf[Fq[:, 1]] - Vf[Fq[:, 0]], Vf[Fq[:, 2]] - Vf[Fq[:, 0]])
    Of = np.pad(O, ((1, 1), (1, 1), (0, 0)), mode='edge').reshape(-1, 3)
    outdir = Vf[Fq[:, 0]] - Of[Fq[:, 0]]
    inner = np.zeros((rows, cols), bool)
    inner[2:-2, 2:-2] = True
    fin = inner.ravel()[Fq[:, 0]]
    if (np.einsum('ij,ij->i', n[fin], outdir[fin]) < 0).mean() > 0.5:
        Fq = Fq[:, [0, 2, 1]]

    is_skirt = np.ones((rows, cols), bool)
    is_skirt[1:-1, 1:-1] = False
    return {'V': Vf, 'UV': UV.reshape(-1, 2), 'W': WG.reshape(-1, nj), 'F': Fq, 'grid': (rows, cols),
            'skirt': is_skirt.ravel(), 'S': S, 'TH': TH, 'v': Vn, 'H': H, 'miss': miss, 'n': int(Rb.size),
            'lim': (np.degrees(lim_front.max(1)).round(0), np.degrees(lim_back.max(1)).round(0))}


def vertex_normals(V, F):
    N = np.zeros_like(V)
    fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    for k in range(3):
        np.add.at(N, F[:, k], fn)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
    return N


# ------------------------------------------------------------------ texture

def paint_texture(sh, design, size=1024, seed=23):
    """painted in uv = (column, row) of the patch; (s, theta) come from the patch's own fields"""
    S, TH, Vn = sh['S'], sh['TH'], sh['v']
    nr, nc = S.shape
    H = W = size
    # texel -> patch (row, column), the same mapping the uvs use
    cu = (np.arange(W) + 0.5) / W * (nc - 1 + 2 * UV_MARGIN) - UV_MARGIN
    cv = (np.arange(H) + 0.5) / H * (nr - 1 + 2 * UV_MARGIN) - UV_MARGIN
    CU, CV = np.meshgrid(cu, cv)
    coords = [np.clip(CV, 0, nr - 1), np.clip(CU, 0, nc - 1)]
    s = ndimage.map_coordinates(S, coords, order=1, mode='nearest')
    th = ndimage.map_coordinates(TH, coords, order=1, mode='nearest')
    v = ndimage.map_coordinates(Vn, coords, order=1, mode='nearest')
    edge = (CU < 0) | (CU > nc - 1) | (CV < 0) | (CV > nr - 1)
    r = design.regions(s, th, v)

    grain = mg.fbm((H, W), seed, 6, 6)
    fine = mg.fbm((H, W), seed + 1, 3, 96)
    mottle = mg.fbm((H, W), seed + 2, 4, 4)
    thread = np.array([0.76, 0.64, 0.47])
    metal = np.array([0.80, 0.77, 0.67])

    # quilted padding (same warm brown as the greaves and boots), the cap a touch lighter
    base = np.array([0.50, 0.30, 0.18])
    fa = r['qa'] % 1.0
    ft = r['qt'] % 1.0
    pill = (np.sin(math.pi * fa) ** 0.6) * (np.sin(math.pi * ft) ** 0.6)
    col = base[None, None] * (0.80 + 0.30 * pill[..., None])
    col *= np.where(r['part'] == 0, 1.04, np.where(r['part'] == 1, 0.97, 0.92))[..., None]
    col *= (1 + 0.10 * grain + 0.05 * fine + 0.08 * mottle)[..., None]
    col *= (0.88 + 0.16 * r['dome'])[..., None]      # the dome catches more light
    # creases + stitches between pillows (pixel distances to the cell border)
    # texels per radian round the arm / per meter along it, from the patch's own spacing
    g_th = ndimage.map_coordinates(np.gradient(TH, axis=1), coords, order=1, mode='nearest')
    g_s = ndimage.map_coordinates(np.gradient(S, axis=0), coords, order=1, mode='nearest')
    tpr = (W / (nc - 1 + 2 * UV_MARGIN)) / np.maximum(np.abs(g_th), 1e-4)
    tpm = (H / (nr - 1 + 2 * UV_MARGIN)) / np.maximum(np.abs(g_s), 1e-5)
    part_len = np.where(r['part'] == 0, (design.s_b1 - design.s_in) / 2,
                        np.where(r['part'] == 1, design.s_b2 - design.s_b1, design.s_out - design.s_b2))
    da = np.minimum(fa, 1 - fa) * QUILT_TH * tpr
    dt = np.minimum(ft, 1 - ft) * part_len * tpm
    crease = np.minimum(da, dt)
    col *= (0.55 + 0.45 * np.clip(crease / 6.0, 0, 1))[..., None]
    dash_a = ((s / 0.008) % 1.0) < 0.6
    dash_t = ((th / 0.05) % 1.0) < 0.6
    st = ((da < 1.4) & dash_a) | ((dt < 1.4) & dash_t)
    col = np.where(st[..., None], thread * (0.85 + 0.15 * fine[..., None]), col)

    # shadow just under each roll (where the lame tucks under)
    under = (r['part'] > 0) & (r['from_top'] < 0.010)
    sh_f = np.clip(r['from_top'] / 0.010, 0, 1)
    col = np.where(under[..., None], col * (0.45 + 0.55 * sh_f)[..., None], col)

    # rolled edges: dark leather with a stitch line
    rb = np.clip(1 - r['to_bot'] / ROLL_W, 0, 1)
    roll = rb > 0
    lc = np.array([0.30, 0.17, 0.10]) * (0.70 + 0.45 * np.sin(math.pi * 0.5 * rb))[..., None]
    lc *= (1 + 0.12 * grain + 0.05 * fine)[..., None]
    col = np.where(roll[..., None], lc, col)
    rs = roll & (np.abs(rb - 0.35) < 0.07) & (((th / 0.035) % 1.0) < 0.55)
    col = np.where(rs[..., None], thread * 0.8, col)

    # leather binding down the front and back edges
    b = r['bind'] > 0.02
    bc = np.array([0.27, 0.155, 0.09]) * (1 + 0.14 * grain + 0.05 * fine)[..., None]
    col = np.where(b[..., None], bc, col)
    bs = b & (np.abs(r['bind'] - 0.55) < 0.10) & (((s / 0.007) % 1.0) < 0.55)
    col = np.where(bs[..., None], thread * 0.8, col)

    # rolled hem along the neck edge
    m = r['hem']
    hm = m > 0
    hc = np.array([0.30, 0.17, 0.10]) * (0.75 + 0.35 * np.sin(math.pi * np.clip(m, 0, 1)))[..., None]
    hc *= (1 + 0.12 * grain)[..., None]
    col = np.where(hm[..., None], hc, col)
    hs = hm & (np.abs(m - 0.25) < 0.05) & (((th / 0.035) % 1.0) < 0.55)
    col = np.where(hs[..., None], thread * 0.8, col)

    # skirt texels (outside the patch): plain dark leather
    col = np.where(edge[..., None], np.array([0.22, 0.13, 0.08]) * (1 + 0.1 * grain)[..., None], col)

    # rivets: a row along the cap's roll, front and back of the top, and down the middle of each lame's roll
    rv = np.zeros((H, W), bool)
    rvh = np.zeros((H, W))
    rad_s = 0.0042
    rad_t = 0.0042
    arm_r = 0.05   # ~ radius to turn arc length into angle
    for s0 in (design.s_b1 - ROLL_W * 0.45, design.s_b2 - ROLL_W * 0.45):
        for t0 in np.radians([-60, -20, 20, 60]):
            dd = np.sqrt(((s - s0) / rad_s) ** 2 + ((th - t0) * arm_r / rad_t) ** 2)
            hit = dd < 1
            rv |= hit
            rvh = np.maximum(rvh, np.sqrt(np.clip(1 - dd ** 2, 0, 1)) * hit)
    rc = metal * (0.45 + 0.65 * rvh)[..., None]
    col = np.where(rv[..., None], rc, col)
    ring = (~rv) & ndimage.binary_dilation(rv, iterations=2)
    col = np.where(ring[..., None], col * 0.45, col)

    img = Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8))
    img = img.filter(ImageFilter.SMOOTH)
    return img


# ------------------------------------------------------------------ main

def load_body(path):
    js, binc = mg.glb_load(path)
    prim = js['meshes'][0]['primitives'][0]
    P = mg.acc_f(js, binc, prim['attributes']['POSITION']).astype(np.float64)
    F = mg.acc_raw(js, binc, prim['indices']).reshape(-1, 3).astype(np.int64)
    UV = mg.acc_f(js, binc, prim['attributes']['TEXCOORD_0']).astype(np.float64)
    J = mg.acc_raw(js, binc, prim['attributes']['JOINTS_0']).astype(np.int64)
    Wt = mg.acc_f(js, binc, prim['attributes']['WEIGHTS_0']).astype(np.float64)
    return js, binc, P, F, UV, J, Wt


def build_glb(body_js, body_bin, P, N, UV, J, W, F, jpeg, out_path):
    """the greaves' writer, with the shoulders' names"""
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
    js['meshes'] = [{'name': 'PaddedShoulders', 'primitives': [prim]}]
    mesh_node = [i for i, n in enumerate(js['nodes']) if 'mesh' in n]
    assert len(mesh_node) == 1
    js['nodes'][mesh_node[0]]['mesh'] = 0

    mat = copy.deepcopy(body_js['materials'][0])
    mat['name'] = 'padded_shoulders'
    mat['pbrMetallicRoughness'] = {'baseColorTexture': {'index': 0}, 'metallicFactor': 0, 'roughnessFactor': 0}
    mat['doubleSided'] = True
    js['materials'] = [mat]
    js['images'] = [{'name': 'padded_shoulders', 'mimeType': 'image/jpeg', 'bufferView': w.view(jpeg)}]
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


def make(src, armor_path, dst, tag, prev_dir):
    js, binc, P, F, UV, J, Wt = load_body(src)
    names, jpos = mg.joint_positions(js, binc)
    nj = len(names)
    JW = np.zeros((len(P), nj))
    for k in range(4):
        np.add.at(JW, (np.arange(len(P)), J[:, k]), Wt[:, k])
    body = {'P': P, 'F': F, 'JW': JW, 'UV': UV, 'tex': mg.tex_image(js, binc)}
    ajs, abin, AP, AF, AUV, _, _ = load_body(armor_path)
    anames = [ajs['nodes'][j]['name'] for j in ajs['skins'][0]['joints']]
    assert anames == [js['nodes'][j]['name'] for j in js['skins'][0]['joints']], 'vest has a different skeleton'
    armor = {'P': AP, 'F': AF}

    upper = np.mean([np.linalg.norm(jpos[p + 'ForeArm'] - jpos[p + 'Arm']) for p in ('Left', 'Right')])
    # both shoulders get the same number of rows (one texture for both)
    s_ins = []
    for side in (1, -1):
        A, _, d, _, _ = arm_frame(jpos, side)
        s_ins.append(((jpos['Neck'][0] + side * PAULDRON_IN[tag]) - A[0]) / d[0])
    nrow = int(math.ceil((PAULDRON_LEN * upper - np.mean(s_ins)) / ROW)) + 1
    out = []
    for side in (1, -1):
        A, _, d, _, _ = arm_frame(jpos, side)
        neck_x = jpos['Neck'][0]
        xin = (neck_x + side * PAULDRON_IN[tag]) * side      # lateral position of the inner edge (abs)
        s_in = ((neck_x + side * PAULDRON_IN[tag]) - A[0]) / d[0]
        design = Design(s_in, PAULDRON_LEN * upper)
        design.nrow = nrow
        sh = build_shoulder(side, body, armor, design, jpos, nj, xin)
        sh['design'] = design
        print(f'  {tag} shoulder {side:+d}: s {s_in:+.3f} .. {design.s_out:+.3f}, {len(sh["V"])} verts, '
              f'{len(sh["F"])} tris, body rays missed {sh["miss"]}/{sh["n"]}')
        print(f'      front reach by row (deg): {sh["lim"][0][::6]}')
        print(f'      back reach by row (deg):  {sh["lim"][1][::6]}')
        out.append(sh)

    V = np.concatenate([o['V'] for o in out])
    off = len(out[0]['V'])
    Fm = np.concatenate([out[0]['F'], out[1]['F'] + off])
    UVm = np.concatenate([o['UV'] for o in out])
    Wm = np.concatenate([o['W'] for o in out])
    N = vertex_normals(V, Fm)
    Jm, Wm4 = mg.top4(Wm)

    # one texture for both: the right shoulder's patch has the same rows / columns as the left's
    assert out[0]['S'].shape == out[1]['S'].shape
    tex = paint_texture(out[0], out[0]['design'])
    buf = io.BytesIO()
    tex.save(buf, 'JPEG', quality=90)
    build_glb(js, binc, V, N, UVm, Jm, Wm4, Fm, buf.getvalue(), dst)
    used = sorted(set(names[j] for j in np.unique(Jm[Wm4 > 0])))
    print(f'  {tag}: {len(V)} verts, {len(Fm)} tris, bones used: {", ".join(used)} -> {dst} ({os.path.getsize(dst)} bytes)')
    if prev_dir:
        tex.save(os.path.join(prev_dir, f'shoulders_tex_{tag}.png'))
    skirt = np.concatenate([o['skirt'] for o in out])
    return {'V': V, 'F': Fm, 'UV': UVm, 'J': Jm, 'W': Wm4, 'skirt': skirt, 'tex': tex, 'body': body, 'parts': out}


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else '../../../models'
    dst = sys.argv[2] if len(sys.argv) > 2 else src
    prev = sys.argv[3] if len(sys.argv) > 3 else None
    if prev:
        os.makedirs(prev, exist_ok=True)
    make(os.path.join(src, 'player_m.glb'), os.path.join(src, 'armor0.glb'), os.path.join(dst, 'shoulders0.glb'), 'male', prev)
    make(os.path.join(src, 'player_f.glb'), os.path.join(src, 'armor0_f.glb'), os.path.join(dst, 'shoulders0_f.glb'), 'female', prev)


if __name__ == '__main__':
    main()
