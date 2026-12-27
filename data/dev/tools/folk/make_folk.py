#!/usr/bin/env python3
"""Generic townsfolk: folk_m1..3.glb and folk_f1..3.glb, made from the two player bodies.
  m1 labourer (straw hat, leather apron)   m2 townsman (knee length coat, felt cap)   m3 old hand (vest, long sleeves, beard)
  f1 housewife (long skirt, white apron)   f2 market woman (long skirt, headscarf)     f3 farm girl (tunic, straw hat)
Each has skin and hair colour like a player and one garment that takes a dye (blue channel of the masks, see
glsl/tremor_body.glsl CLOTHDYE; the colours are in the glsl, cl_townfolk.qc picks). Clips: Stand, Walk, Sit.
Writes models/folk_*.glb, textures/tremor_folk_mask_*.png, scripts/tremor_folk.shader.
Run: python3 make_folk.py <data dir>       (needs numpy, scipy, Pillow)"""
import os, sys, copy
import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
for d in ('monsters', 'tiers', 'anim', 'greaves'): sys.path.insert(0, os.path.join(HERE, '..', d))
import glbkit
from make_helmets import Head, head_points, BODIES, CX
from make_tiers import raster
import make_clips as mc
from make_clips import V, X, Y, Z, keys

SIZE = 1024
smooth = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))

# ---------------------------------------------------------------- clips
def stand(h, arm):
    def f(u):
        w = 2 * np.pi * u; br = np.sin(2 * w); sh = np.sin(w)                 # breath, weight from one leg to the other
        def side(s):
            return dict(clav=Z(-3 + .8 * br), hand=V(.075, -arm * .955, .07 + .01 * np.sin(w + s)), pole=V(.35, 0, -1), palm=V(-1, 0, -.25), wrist=8.,
                        foot=V(.13 - .018 * sh * s, .087, .03 * s), knee=V(.22, 0, 1), fworld=True, flat=1., point=0., turn=14.)
        return dict(hips=V(.018 * sh, h - .018 + .002 * br, -.012), tilt=X(1.) @ Z(-1.3 * sh) @ Y(2.5 * np.sin(w + .7)), spine=X(.3 + .5 * br) @ Z(.7 * sh),
                    neck=X(1.) @ Y(5 * np.sin(w + .4) + 3 * np.sin(2 * w)), L=side(1), R=side(-1))
    return f

STRIDE = 1.35                                                                # metres a cycle: cl_townfolk.qc TF_STRIDE (x 30 units)
def walk(h, arm, st=.60):
    A = STRIDE * st / 2
    z = keys({.0: A, st * .5: 0, st: -A, st + .13: -A * .55, .86: A * .75, .95: A * 1.04})
    lift = keys({.0: .0, .10: 0, st * .62: 0, st: .055, st + .12: .115, .84: .065, .95: .022})
    pt = keys({.0: -14, .08: 0, st * .62: 0, st: 34, st + .12: 30, .84: -4, .95: -16})
    def f(u):
        w = 2 * np.pi * u
        def leg(p):
            q = (u + p) % 1.0
            zz = A - 2 * A * q / st if q <= st else z(q)[0]                   # the planted foot goes back at an even speed: no sliding
            return dict(foot=V(.095, .087 + lift(q)[0], zz - .02), knee=V(.10, 0, 1), fworld=True, flat=1., point=pt(q)[0], turn=7.)
        def swing(p):
            c = np.cos(w + 2 * np.pi * p)                                     # hand back when the leg on that side is in front
            return dict(clav=Z(-3.), hand=V(.075, -arm * (.93 - .03 * c), .06 - .17 * c), pole=V(.35, 0, -1), palm=V(-1, 0, -.2), wrist=8.)
        L, R = {**swing(0), **leg(0)}, {**swing(.5), **leg(.5)}
        yaw = 5 * np.cos(w)
        return dict(hips=V(.018 * np.sin(w + .6), h - .036 + .016 * np.cos(2 * w - 1.9), 0), tilt=X(3.) @ Y(-yaw) @ Z(-1.5 * np.sin(w + .6)),
                    spine=X(.2) @ Y(yaw * .62) @ Z(.8 * np.sin(w + .6)), neck=X(-.8) @ Y(-yaw * .42), L=L, R=R)
    return f

# ---------------------------------------------------------------- cloth atlas for everything that is added: 4 squares
#   (0,0) cloth that takes the dye (grey), (1,0) straw, (0,1) linen, (1,1) leather;  a strip of the straw square is beard
def atlas():
    n = 512; h = n // 2; r = np.random.default_rng(5); out = np.zeros((n, n, 3)); y, x = np.mgrid[0:h, 0:h] / h
    def nz(sy, sx, seed):
        a = ndimage.gaussian_filter(np.random.default_rng(seed).standard_normal((h, h)), (sy, sx), mode='wrap'); return a / a.std()
    weave = 1 + .05 * np.sin(x * 2 * np.pi * 64) * np.sin(y * 2 * np.pi * 64) + .035 * nz(1, 1, 1) + .05 * nz(14, 9, 2)
    fold = 1 + .10 * nz(60, 7, 3)
    out[:h, :h] = 128 * (weave * fold)[..., None]
    st = 1 + .16 * nz(.8, 9, 4) + .10 * np.sin(y * 2 * np.pi * 26 + .6 * nz(12, 12, 5)); out[:h, h:] = np.array([192, 162, 104]) * st[..., None]
    out[h:, :h] = np.array([214, 206, 190]) * (weave * (1 + .06 * nz(60, 7, 6)))[..., None]
    out[h:, h:] = np.array([104, 70, 44]) * (1 + .07 * nz(2, 2, 7) + .10 * nz(22, 22, 8))[..., None]
    k = h // 4                                                              # beard: strands, as dark as the painted hair
    out[h - k:h, h:] = (np.array([13, 12, 11]) * (1 + .45 * nz(9, .8, 9))[..., None])[:k]
    m = np.zeros((n, n, 3), 'u1'); m[:h, :h, 2] = 255; m[h - k:h, h:, 1] = 255
    return Image.fromarray(out.clip(0, 255).astype('u1')), Image.fromarray(m)
CELL = {'dye': (0, 0, .5, .5), 'straw': (.5, 0, 1, .36), 'linen': (0, .5, .5, 1), 'leather': (.5, .5, 1, 1), 'beard': (.5, .385, 1, .49)}
def cell(mat, uv):
    a, b, c, d = CELL[mat]; t = np.abs((uv + 1) % 2 - 1)                      # mirrored repeat inside its square
    return np.stack([a + .012 + t[..., 0] * (c - a - .024), b + .012 + t[..., 1] * (d - b - .024)], -1)

class Folk:
    def __init__(s, data, b):
        s.b = b; s.body = mc.Body(f'{data}/models/player_{b}.glb'); g = s.g = s.body.g; j = g.j
        nd = next(x for x in j['nodes'] if 'skin' in x); s.pr = j['meshes'][nd['mesh']]['primitives'][0]; A = s.pr['attributes']
        s.P = g.get(A['POSITION']).astype(float); s.N = g.get(A['NORMAL']).astype(float); s.UV = g.get(A['TEXCOORD_0']).astype(float)
        s.J = g.get(A['JOINTS_0']).astype(int); s.W = g.get(A['WEIGHTS_0']).astype(float); s.W /= s.W.sum(1, keepdims=True)
        s.F = g.get(s.pr['indices']).reshape(-1, 3).astype(int)
        s.names = [j['nodes'][k]['name'].split(':')[-1] for k in j['skins'][0]['joints']]; s.q = {n: i for i, n in enumerate(s.names)}
        s.dom = s.J[np.arange(len(s.J)), s.W.argmax(1)]
        s.tree = cKDTree(s.P)
        i = s.body.id; s.head = s.body.p0[i['Head']]; s.hips = s.body.p0[i['Hips']][1]
        s.arm = np.linalg.norm(s.body.p0[i['LeftForeArm']] - s.body.p0[i['LeftArm']]) + np.linalg.norm(s.body.p0[i['LeftHand']] - s.body.p0[i['LeftForeArm']])
        s.skull = Head(head_points(f'{data}/models', *BODIES['' if b == 'm' else '_f']))
        s.tex = np.asarray(g.image(0).resize((SIZE, SIZE), Image.LANCZOS)).astype(float)
        s.mask = np.asarray(Image.open(f'{data}/textures/tremor_body_mask_{b}.png').convert('RGB').resize((SIZE, SIZE), Image.LANCZOS)).astype(float)
        tri, bary = raster(s.UV, s.F, SIZE); m = tri >= 0
        near = ndimage.distance_transform_edt(~m, return_distances=False, return_indices=True)       # bleed past the islands
        T = tri[near[0], near[1]]; B = bary[near[0], near[1]]
        s.tp = (s.P[s.F[T]] * B[..., None]).sum(2); s.tn = (s.N[s.F[T]] * B[..., None]).sum(2)
        s.tb = s.dom[s.F[T][..., 0]]                                         # bone
        s.parts = []; s.hide = np.zeros(len(s.F), bool)
        s.g.j['materials'][0]['name'] = 'Body'

    # ---- painting the body
    def zone(s, *bones): return np.isin(s.tb, [s.q[b] for b in bones])
    def light(s, m, blur=24):
        """Brightness of the painted cloth against its surroundings: folds stay, the colour goes."""
        l = s.tex @ [.299, .587, .114]; w = ndimage.gaussian_filter(m.astype(float), blur) + 1e-3
        return np.clip(l / (ndimage.gaussian_filter(l * m, blur) / w + 1), .5, 1.6)
    def paint(s, m, colour, dye=False, gain=.8):
        m = m & True; l = s.light(m) ** gain; w = ndimage.gaussian_filter(m.astype(float), .8)[..., None]
        s.tex = s.tex * (1 - w) + np.clip(np.array(colour, float) * l[..., None], 0, 255) * w
        s.mask = s.mask * (1 - w) + np.array([0, 0, 255. if dye else 0]) * w

    # ---- garments
    def add(s, mat, G, out, uv, J, W, wrap=False):
        n, m = G.shape[:2]
        i = np.arange(n * m).reshape(n, m); a, b, c, d = i[:-1, :-1], i[1:, :-1], i[1:, 1:], i[:-1, 1:]
        F = np.concatenate([np.stack([a, b, c], -1).reshape(-1, 3), np.stack([a, c, d], -1).reshape(-1, 3)])
        P = G.reshape(-1, 3); fn = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]); o = np.broadcast_to(out, G.shape).reshape(-1, 3)
        if (fn * o[F].mean(1)).sum() < 0: F = F[:, ::-1]; fn = -fn
        N = np.zeros_like(P); [np.add.at(N, F[:, k], fn) for k in range(3)]
        if wrap: N = N.reshape(n, m, 3); N[0] = N[-1] = N[0] + N[-1]; N = N.reshape(-1, 3)
        N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
        s.parts.append((P, N, cell(mat, uv.reshape(-1, 2)), F, J.reshape(-1, 4), W.reshape(-1, 4)))
    def rigid(s, shape, bone='Head'):
        J = np.zeros((*shape, 4), int); J[..., 0] = s.q[bone]; W = np.zeros((*shape, 4)); W[..., 0] = 1; return J, W
    def legs(s, G, top, hem, k=.75):
        """Skirts: the hips at the top, towards the hem more and more the thigh on that side."""
        x, y = G[..., 0], G[..., 1]; f = smooth(top, top - .30, y) * k; low = smooth(.52, .20, y) * .35 * f
        l = smooth(-.11, .11, x); J = np.zeros((*x.shape, 4), int); W = np.zeros((*x.shape, 4))
        for i, (b, w) in enumerate((('Hips', 1 - f), ('LeftUpLeg', f * l), ('RightUpLeg', f * (1 - l)))): J[..., i] = s.q[b]; W[..., i] = w
        return J, W
    def around(s, y, a, reach=.055):
        """How far out the body goes at height y, seen from its axis, for every bearing a (0 = front, + = left)."""
        m = (np.abs(s.P[:, 1] - y) < reach) & (np.abs(s.P[:, 0]) < .24) & ~np.isin(s.dom, [s.q[b] for b in s.names if 'Hand' in b or 'Arm' in b])
        d = s.P[m][:, [0, 2]]; an = np.arctan2(d[:, 0], d[:, 1]); r = np.hypot(*d.T)
        return np.array([(r * np.cos(np.clip(np.angle(np.exp(1j * (an - k))) * 1.0, -1.5, 1.5))).max() for k in a])
    def skirt(s, mat, top, hem, flare, folds=9, amp=.018, lift=.010, tile=(6, 3), k=.75, waist=None):
        a = np.linspace(0, 2 * np.pi, 65); v = np.linspace(0, 1, 18); G = np.zeros((65, 18, 3)); r_ = 0
        ph = np.random.default_rng(folds).uniform(0, 6.28, 3)
        for i, t in enumerate(v):
            y = top + (hem - top) * t; r = s.around(max(y, .45), a, .018 + .037 * min(1, t * 5)) + lift
            r = ndimage.gaussian_filter1d(r[:-1], 2.2, mode='wrap'); r = np.r_[r, r[0]]
            r = np.maximum(r, r_ if i else 0) + (flare * (1 / 17) if i else 0); r_ = r                  # never narrower further down
            w = amp * smooth(0, .7, t); q = r + w * (np.cos(a * folds + ph[0]) + .5 * np.cos(a * (folds + 4) + ph[1]))
            G[:, i] = np.stack([np.sin(a) * q, np.full(65, y) + .006 * np.cos(a * folds + 1) * t, np.cos(a) * q], -1)
        out = np.stack([np.sin(a), 0 * a, np.cos(a)], -1)[:, None]; uv = np.stack(np.meshgrid(a / 6.2832 * tile[0], v * tile[1], indexing='ij'), -1)
        J, W = s.legs(G, top, hem, k); s.add(mat, G, out, uv, J, W, True)
        s.add(mat, G[:, -3:] * [.985, 1, .985], -out, uv[:, -3:], J[:, -3:], W[:, -3:], True)               # the inside of the hem
        return G
    def cover(s, y0, y1, front=False):
        """Leave out the parts of the legs a skirt (or, front only, an apron) hides."""
        c = s.P[s.F].mean(1); m = (c[:, 1] < y1) & (c[:, 1] > y0) & (np.abs(c[:, 0]) < .22)
        s.hide |= m & ((s.N[s.F].mean(1)[:, 2] > .55) & (np.abs(c[:, 0]) < .135) if front else True)
    def apron(s, mat, top, hem, w0, w1, G=None, strap=True):
        n, m = 15, 26; u = np.linspace(-1, 1, n); v = np.linspace(0, 1, m); A = np.zeros((n, m, 3)); body = s.dom
        src = s.P[~np.isin(body, [s.q[b] for b in s.names if 'Arm' in b or 'Hand' in b or b in ('Head', 'Neck')])]
        if G is not None: src = np.concatenate([src, np.concatenate([(G[:-1] * (1 - t) + G[1:] * t).reshape(-1, 3) for t in (0, .33, .66)])])
        for j, t in enumerate(v):
            y = top + (hem - top) * t; w = w0 + (w1 - w0) * smooth(.12, .42, t)
            for i, k in enumerate(u):
                x = k * w; q = src[(np.abs(src[:, 0] - x) < .032) & (np.abs(src[:, 1] - y) < .035)]; A[i, j] = (x, y, q[:, 2].max() if len(q) else 0)
        z = ndimage.maximum_filter(A[..., 2], (3, 3)); z = ndimage.gaussian_filter(z, (1.6, 1.8), mode='nearest')
        low = smooth(s.hips - .05, s.hips - .25, A[..., 1]); z = z * (1 - low) + np.maximum(z, z.max(0) - .035 * np.abs(u[:, None]) ** 2) * low
        A[..., 2] = z + .012 + .004 * np.sin(u * 7)[:, None] * low
        near = s.tree.query(A.reshape(-1, 3) - [0, 0, .012])[1]; Jb, Wb = s.J[near].reshape(n, m, 4), s.W[near].reshape(n, m, 4)
        Jl, Wl = s.legs(A, s.hips - .02, hem, .75); up = A[..., 1] > s.hips - .03
        J = np.where(up[..., None], Jb, Jl); W = np.where(up[..., None], Wb, Wl)
        uv = np.stack(np.meshgrid((u + 1) * .5, v * 1.6, indexing='ij'), -1)
        s.add(mat, A, V(0, 0, 1), uv, J, W); s.add(mat, A - [0, 0, .006], V(0, 0, -1), uv, J, W)
        y = s.hips + .055; a = np.linspace(0, 2 * np.pi, 49)                                                # the string round the waist
        r = ndimage.gaussian_filter1d(s.around(y, a[:-1], .03), 1.5, mode='wrap'); r = np.r_[r, r[0]] + .013
        T = np.stack([np.stack([np.sin(a) * r, np.full(49, y + d), np.cos(a) * r], -1) for d in (.013, -.013)], 1)
        nr = s.tree.query(T.reshape(-1, 3))[1]; s.add(mat, T, np.stack([np.sin(a), 0 * a, np.cos(a)], -1)[:, None], np.stack(np.meshgrid(a, [0, .1], indexing='ij'), -1), s.J[nr].reshape(49, 2, 4), s.W[nr].reshape(49, 2, 4), True)
    def onhead(s, H): return np.stack([H[..., 2], H[..., 1], H[..., 0]], -1) + s.head
    def hat(s, mat, tilt=0.):
        """Straw hat: brim and crown turned round the skull."""
        a = np.linspace(0, 2 * np.pi, 49); el = np.radians(34); base = s.skull.point(a, np.full(49, el), .004); y0 = base[:, 1].mean()
        c = V(CX - .012, 0, 0); r = np.hypot(base[:, 0] - c[0], base[:, 2]); r = ndimage.gaussian_filter1d(np.maximum(r[:-1], r.mean() * .97), 4, mode='wrap'); r = np.r_[r, r[0]]
        d = np.stack([np.cos(a), 0 * a, np.sin(a)], -1); top = s.skull.point(np.array(0.), np.array(np.pi / 2), 0)[1] + .018
        rings = [(1.0, 0, .115), (1.0, .003, .108), (1.0, .003, .075), (1.0, .0, .035), (1.0, 0, 0), (.99, .30, 0), (.95, .70, 0), (.86, .93, 0), (.55, 1.03, 0), (.02, 1.0, 0)]
        G = []
        for k, f, o in rings:
            drop = -.022 * (o / .115) ** 1.5; w = .010 * np.sin(2 * a + 1.) * (o / .115)
            G.append(c + d * (r * k + o)[:, None] + np.stack([0 * a, y0 + (top - y0) * f + drop + w, 0 * a], -1))
        G = np.stack(G, 1); R = mc.rot((0, 0, 1), tilt); m0 = V(CX, y0, 0); G = (G - m0) @ R.T + m0; G = s.onhead(G); J, W = s.rigid(G.shape[:2])
        o = np.stack([d[:, 2], 0 * a, d[:, 0]], -1)[:, None] * .6 + V(0, 1, 0)
        uv = np.stack(np.meshgrid(a / 6.2832 * 6, np.linspace(0, 2.4, len(rings)), indexing='ij'), -1); s.add(mat, G, o, uv, J, W, True)
        s.add(mat, G[:, :5] - [0, .005, 0], V(0, -1, 0), uv[:, :5], J[:, :5], W[:, :5], True)
        B = s.onhead(np.stack([(c + d * (r * 1.0 + .004)[:, None] + V(0, y0 + h, 0) - m0) @ R.T + m0 for h in (.004, .026)], 1))
        s.add('leather', B, o * [1, 0, 1], uv[:, :2] * .5, *s.rigid(B.shape[:2]), True)
    def cap(s, mat, slouch=1.):
        """A soft felt cap with a rolled edge, hanging over one side."""
        a = np.linspace(0, 2 * np.pi, 49); e0 = np.radians(30 + 7 * np.cos(a)); G = []
        for t in np.linspace(0, 1, 12):
            puff = .030 * np.sin(np.pi * min(1, t * 1.25)) ** .8 * slouch
            q = s.skull.point(a, e0 + (np.pi / 2 - e0) * t, .010 + puff); q = q + V(-.004, -.012, .030) * slouch * np.sin(np.pi * t * .9) * smooth(-.6, .8, np.sin(a))[:, None]; G.append(q)
        G = s.onhead(np.stack(G, 1)); o = G - s.onhead(V(CX, .08, 0)); uv = np.stack(np.meshgrid(a / 6.2832 * 4, np.linspace(0, 1.5, 12), indexing='ij'), -1)
        s.add(mat, G, o, uv, *s.rigid(G.shape[:2]), True)
        th = np.linspace(0, 2 * np.pi, 9); c = s.skull.point(a, e0, .009); n = c - V(CX, .08, 0); n /= np.linalg.norm(n, axis=1, keepdims=True); up = V(0, 1, 0)
        T = s.onhead(c[:, None] + .011 * (np.cos(th)[None, :, None] * n[:, None] + np.sin(th)[None, :, None] * up)); s.add(mat, T, T - s.onhead(c)[:, None], np.stack(np.meshgrid(a * 2, th * .1, indexing='ij'), -1), *s.rigid(T.shape[:2]), True)
    def scarf(s, mat):
        """Kerchief over the hair, tied at the back of the neck."""
        a = np.linspace(0, 2 * np.pi, 57); back = smooth(.2, -.75, np.cos(a)); e0 = np.radians(38 - 58 * back - 13 * smooth(.3, .95, np.abs(np.sin(a))) * (1 - back)); G = []
        for t in np.linspace(0, 1, 15): G.append(s.skull.point(a, e0 + (np.pi / 2 - e0) * t, .007 + .005 * np.sin(a * 5 + 3 * t) * (1 - t) * (.3 + back)))
        G = s.onhead(np.stack(G, 1)); o = G - s.onhead(V(CX, .08, 0)); uv = np.stack(np.meshgrid(a / 6.2832 * 4, np.linspace(0, 2, 15), indexing='ij'), -1)
        s.add(mat, G, o, uv, *s.rigid(G.shape[:2]), True)
        k = G[28, 0]                                                                                      # the two ends below the knot
        for sx in (-1, 1):
            t = np.linspace(0, 1, 7); w = .016 + .020 * t; c = k + np.stack([sx * .030 * t, -.115 * t + .01, -.018 * np.sin(t * 2.2) - .004], -1)
            E = np.stack([c - w[:, None] * V(1, 0, 0), c + V(0, 0, -.008), c + w[:, None] * V(1, 0, 0)], 1); u = np.stack(np.meshgrid(t, [0, .2, .4], indexing='ij'), -1)
            s.add(mat, E, V(0, 0, -1), u, *s.rigid(E.shape[:2])); s.add(mat, E + [0, 0, .003], V(0, 0, 1), u, *s.rigid(E.shape[:2]))
    def beard(s, full=1.):
        """A shell over the jaw that comes out of the skin, so it has no hard edge."""
        c = s.P - s.head; f = (s.dom == s.q['Head']) | (s.dom == s.q['Neck'])
        y, z, x = c[:, 1], c[:, 2], np.abs(c[:, 0])
        mouth = .021                                                        # height of the mouth above the head bone (male)
        w = smooth(mouth + .022, mouth - .004, y - x * .46) * smooth(.044, .070, z + x * .42) * smooth(-.062, -.036, y) * f
        w *= 1 - .93 * np.exp(-((y - mouth) / .0075) ** 2 - (x / .024) ** 2) * (z > .06)                  # leave the lips free
        nose = np.exp(-((y - mouth - .033) / .012) ** 2 - (x / .016) ** 2); w *= 1 - nose
        sel = (w[s.F] > .02).any(1); ids = np.unique(s.F[sel]); m = {k: i for i, k in enumerate(ids)}; F = np.vectorize(m.get)(s.F[sel])
        q = w[ids]; n = s.N[ids] * .8 + V(0, -.45, .15) * q[:, None]; P = s.P[ids] - s.N[ids] * .003 + n * ((.002 + .013 * full * smooth(.1, 1, q)) * smooth(0, .25, q))[:, None]
        P[:, 1] -= .022 * full * smooth(.35, 1, q) * smooth(.010, -.030, c[ids, 1])
        uv = np.stack([c[ids, 0] * 9 + .5, c[ids, 1] * 7 + .5], -1); N = s.N[ids]; s.parts.append((P, N, cell('beard', uv), F, s.J[ids], s.W[ids]))

    # ---- output
    def save(s, name, data, atl):
        g = s.g; j = g.j; b = s.body
        b.add('Stand', stand(s.hips, s.arm), 6.0, 60, True); b.add('Walk', walk(s.hips, s.arm), 1.0, 30, True)
        j['animations'] = [a for n in ('Stand', 'Walk', 'Sit') for a in j['animations'] if a['name'] == n]
        F = s.F[~s.hide]; used = np.unique(F); re = -np.ones(len(s.P), int); re[used] = np.arange(len(used))
        prims = [(s.P[used], s.N[used], s.UV[used], re[F], s.J[used], s.W[used])]
        off = 0; acc = [[], [], [], [], [], []]
        for P, N, UV, F_, J, W in s.parts:
            for l, a in zip(acc, (P, N, UV, F_ + off, J, W)): l.append(a)
            off += len(P)
        prims.append(tuple(np.concatenate(a) for a in acc))
        # materials: 0 the body, 1 everything that was added
        j['materials'] = [j['materials'][0], copy.deepcopy(j['materials'][0])]; j['images'] = []; j['textures'] = []; j['samplers'] = []
        g.texture(Image.fromarray(s.tex.clip(0, 255).astype('u1')), name, 88); g.texture(atl, 'folk_cloth', 88)
        for i, n in enumerate(('Body', 'Cloth')): j['materials'][i]['name'] = n; j['materials'][i]['pbrMetallicRoughness']['baseColorTexture'] = {'index': i}
        nd = next(x for x in j['nodes'] if 'skin' in x); out = []
        for i, (P, N, UV, F_, J, W) in enumerate(prims):
            W = W / W.sum(1, keepdims=True)
            out.append({'attributes': {'POSITION': g.add(P.astype(np.float32), 'VEC3'), 'NORMAL': g.add(N.astype(np.float32), 'VEC3'), 'TEXCOORD_0': g.add(UV.astype(np.float32), 'VEC2'),
                                       'JOINTS_0': g.add(J.astype(np.uint8), 'VEC4'), 'WEIGHTS_0': g.add(W.astype(np.float32), 'VEC4')}, 'indices': g.add(F_.astype(np.uint32).reshape(-1, 1), 'SCALAR', 34963), 'material': i})
        j['meshes'][nd['mesh']]['primitives'] = out
        live = {j['skins'][0]['inverseBindMatrices']} | {v for p in out for v in (*p['attributes'].values(), p['indices'])} | {v for a in j['animations'] for q in a['samplers'] for v in (q['input'], q['output'])}
        g.drop_accessors(set(range(len(j['accessors']))) - live); g.save(f'{data}/models/{name}.glb')
        Image.fromarray(s.mask.clip(0, 255).astype('u1')).save(f'{data}/textures/tremor_folk_mask_{name[5:]}.png')
        print(name, sum(len(p[3]) for p in prims), 'tris', os.path.getsize(f'{data}/models/{name}.glb') // 1024, 'KB', flush=True)

GREY = (128, 128, 128)
def make(data, name, atl):
    b = name[5]; s = Folk(data, b); x, y, z = np.abs(s.tp[..., 0]), s.tp[..., 1], s.tp[..., 2]; skin = s.mask[..., 0] > 128; hair = s.mask[..., 1] > 128; bare = skin | hair
    arms = s.zone('LeftArm', 'RightArm', 'LeftForeArm', 'RightForeArm'); body = s.zone('Hips', 'Spine', 'Spine1', 'Spine2', 'LeftShoulder', 'RightShoulder', 'LeftUpLeg', 'RightUpLeg', 'Neck', 'LeftArm', 'RightArm')
    sat = (s.tex.max(-1) - s.tex.min(-1)) / (s.tex.max(-1) + 1)
    if b == 'm':
        tunic = body & ~bare & (y > .78) & (y < 1.58) & (x < .30) & (sat > .45); trousers = ~bare & (y < .92) & (y > .47) & (sat < .33) & (s.tex.mean(-1) > 70); boots = ~bare & (y < .50) & (sat > .4)
        sleeve = arms & (x > .27) & (x < .655) & (y > 1.2)
        if name == 'folk_m1':
            s.paint(tunic, GREY, True); s.paint(trousers, (92, 80, 62)); s.paint(boots, (70, 52, 38)); s.apron('leather', 1.27, .50, .115, .165); s.cover(.54, .80, True); s.hat('straw', 3)
        if name == 'folk_m2':
            s.paint(tunic, GREY, True); s.paint((arms | body) & (x > .19) & (x < .655) & (y > 1.2), GREY, True, .4); s.paint(trousers, (74, 70, 72)); s.paint(boots, (44, 36, 32)); s.skirt('dye', .905, .50, .035, 7, .007, .012, (5, 2)); s.cover(.54, .86); s.cap('dye')
        if name == 'folk_m3':
            s.paint(tunic, GREY, True); s.paint(sleeve, (206, 198, 180), False, .4); s.paint(trousers, (88, 90, 78)); s.paint(boots, (86, 66, 48)); s.beard()
    else:
        blouse = ~bare & (y > 1.02) & (y < 1.5) & (sat < .25) & (s.tex.mean(-1) > 95); trousers = ~bare & (y < 1.04) & (y > .40) & (sat < .42); boots = ~bare & (y < .47) & (sat > .3); bodice = ~bare & (y > .98) & (y < 1.35) & (sat > .4) & ~arms
        if name == 'folk_f1':
            s.paint(bodice, (84, 56, 40)); G = s.skirt('dye', 1.085, .13, .11, 11, .014); s.cover(.30, 1.0); s.apron('linen', 1.03, .30, .10, .15, G)
        if name == 'folk_f2':
            s.paint(blouse, GREY, True); s.paint(bodice, (58, 46, 44)); s.skirt('leather', 1.085, .11, .13, 9, .018); s.cover(.30, 1.0); s.scarf('linen')
        if name == 'folk_f3':
            s.paint(blouse & ~arms & (x < .17), GREY, True); s.paint(trousers, (112, 96, 74)); s.skirt('dye', 1.085, .60, .07, 8, .010, .010, (5, 2)); s.cover(.66, 1.0); s.hat('straw', -2)
    s.save(name, data, atl)

SHADER = """models/%(n)s.glb/0/%(mat)s
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE%(f)s
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/%(mask)s
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE%(f)s
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/%(mask)s
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}
"""
NAMES = [f'folk_{b}{i}' for b in 'mf' for i in (1, 2, 3)]
if __name__ == '__main__':
    data = sys.argv[1]; atl, am = atlas(); am.save(f'{data}/textures/tremor_folk_mask_cloth.png')
    for n in sys.argv[2:] or NAMES: make(data, n, atl)
    t = "// Townsfolk (written by dev/tools/folk/make_folk.py): skin and hair colour like the players (tremor_body.shader), and a dye for one garment.\n// .glowmod: x = skin index + 1, y = hair index + 1, z = dye index + 1\n\n"
    for n in NAMES:
        f = '#FEMALE' if n[5] == 'f' else ''
        t += SHADER % dict(n=n, mat='Body', f=f, mask=f'tremor_folk_mask_{n[5:]}') + '\n' + SHADER % dict(n=n, mat='Cloth', f=f, mask='tremor_folk_mask_cloth') + '\n'
    open(f'{data}/scripts/tremor_folk.shader', 'w', newline='\n').write(t)
