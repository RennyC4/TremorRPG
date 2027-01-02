"""Sculpts big creatures and saves them as skinned, animated GLB models (2026-12-27). Used by ogre.py, dragon.py and spirit.py.
Metres, y up, facing +z, the creature's left is +x. pip install numpy pillow scipy scikit-image
  Clay     smooth clay-like bodies out of capsules and ellipsoids, each belonging to a bone; mesh() makes the skin with its bone weights
  Rig      bones, clips (poses with inverse kinematics), and save(): unwraps everything, paints it with a function of the place, writes the file"""
import math, os, sys
import numpy as np
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H + '/../monsters']
from glbkit import *
from PIL import Image
unit = lambda v: np.asarray(v, float) / (np.linalg.norm(v) + 1e-12)
def rot(x=0, y=0, z=0):                                                     # degrees; first z, then x, then y
    x, y, z = np.radians([x, y, z]); cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
    return np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]) @ np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]) @ np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
def quat(M):
    K = np.array([[M[0, 0] - M[1, 1] - M[2, 2], 0, 0, 0], [M[0, 1] + M[1, 0], M[1, 1] - M[0, 0] - M[2, 2], 0, 0], [M[0, 2] + M[2, 0], M[1, 2] + M[2, 1], M[2, 2] - M[0, 0] - M[1, 1], 0], [M[2, 1] - M[1, 2], M[0, 2] - M[2, 0], M[1, 0] - M[0, 1], M[0, 0] + M[1, 1] + M[2, 2]]]) / 3
    w, v = np.linalg.eigh(K); return v[:, np.argmax(w)]
def ease(t): t = min(max(t, 0), 1); return t * t * (3 - 2 * t)
def keys(t, *K):
    """value at t from (time, value) pairs, eased; values may be tuples"""
    if t <= K[0][0]: return np.array(K[0][1], float)
    for (a, u), (b, v) in zip(K, K[1:]):
        if t <= b: q = ease((t - a) / (b - a)); return np.array(u, float) * (1 - q) + np.array(v, float) * q
    return np.array(K[-1][1], float)

class Clay:
    def __init__(s): s.P = []
    def cap(s, a, b, ra, rb, bone, k=.35, cut=False): s.P.append(('c', np.array(a, float), np.array(b, float), ra, rb, bone, k, cut))
    def ell(s, c, r, bone, k=.35, R=None, cut=False): s.P.append(('e', np.array(c, float), np.array(r, float), np.eye(3) if R is None else R, None, bone, k, cut))
    def loft(s, P, bones, k=.1, n=6):
        """a body along a curve: rows of (x, y, z, rx, rf, rb): half width, and how far it reaches to the front / top and to the back / underside. The curve runs mostly in the
        y-z plane; front is the curve's direction turned from -y to +z. bones: a name, or [(name, from, to)] in rows"""
        from scipy.interpolate import PchipInterpolator
        P = np.array(P, float); t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P[:, 1:3], axis=0), axis=1))]; u = np.concatenate([np.linspace(a, b, n, endpoint=False) for a, b in zip(t, t[1:])] + [t[-1:]]); Q = PchipInterpolator(t, P)(u)
        s.P.append(('l', Q, u, None, None, bones if isinstance(bones, str) else [(b, t[int(i)] + (t[min(int(i) + 1, len(t) - 1)] - t[int(i)]) * (i % 1), t[int(j)] + (t[min(int(j) + 1, len(t) - 1)] - t[int(j)]) * (j % 1)) for b, i, j in bones], k, False))
    def mirror(s, i0=0):
        """copies everything since i0 to the other side; bone names .L <-> .R"""
        m = np.array([-1, 1, 1.])
        for p in s.P[i0:]:
            sw = lambda b: b.replace('.L', '.#').replace('.R', '.L').replace('.#', '.R')
            if p[0] == 'l': s.P.append(('l', p[1] * [-1, 1, 1, 1, 1, 1], p[2], None, None, sw(p[5]) if isinstance(p[5], str) else [(sw(b), i, j) for b, i, j in p[5]], p[6], p[7])); continue
            b = sw(p[5])
            s.P.append((p[0], p[1] * m, p[2] * m if p[0] == 'c' else p[2], p[3] if p[0] == 'c' else np.diag(m) @ p[3] @ np.diag(m), p[4], b, p[6], p[7]))
    @staticmethod
    def along(p, X):
        """place along the curve, distance to the skin"""
        Q, u = p[1], p[2]; sh = X.shape[:-1]; X = X.reshape(-1, 3); D = np.empty(len(X)); U = np.empty(len(X)); A = Q[:-1, 1:3]; B = Q[1:, 1:3] - A; BB = (B * B).sum(1); T = np.gradient(Q[:, 1:3], u, axis=0); T /= np.linalg.norm(T, axis=1, keepdims=True)
        for i in range(0, len(X), 20000):
            x = X[i:i + 20000]; d = x[:, None, 1:3] - A; t = np.clip((d * B).sum(-1) / BB, 0, 1); e = ((d - t[..., None] * B) ** 2).sum(-1); j = e.argmin(1); r = np.arange(len(x)); t = t[r, j][:, None]; q = Q[j] * (1 - t) + Q[j + 1] * t; g = T[j] * (1 - t) + T[j + 1] * t; g /= np.linalg.norm(g, axis=1, keepdims=True)
            v = x[:, 1:3] - q[:, 1:3]; h = v[:, 0] * g[:, 1] - v[:, 1] * g[:, 0]; l = (v * g).sum(1); end = ((j == 0) & (t[:, 0] <= 0)) | ((j == len(A) - 1) & (t[:, 0] >= 1)); rr = np.stack([q[:, 3], np.where(h > 0, q[:, 4], q[:, 5]), (q[:, 3] + q[:, 4] + q[:, 5]) / 4], 1)
            w = np.stack([x[:, 0] - q[:, 0], h, l * end], 1) / rr; n = np.linalg.norm(w, axis=1); m = np.linalg.norm(w / rr, axis=1); D[i:i + 20000] = np.where(m > 1e-6, n * (n - 1) / (m + 1e-9), -rr.min(1)); U[i:i + 20000] = u[j] + t[:, 0] * (u[j + 1] - u[j])
        return U.reshape(sh), D.reshape(sh)
    @staticmethod
    def one(p, X):
        if p[0] == 'l': return Clay.along(p, X)[1]
        if p[0] == 'c':
            a, b, ra, rb = p[1:5]; ab = b - a; t = np.clip(((X - a) @ ab) / (ab @ ab + 1e-9), 0, 1); return np.linalg.norm(X - a - t[..., None] * ab, axis=-1) - (ra + (rb - ra) * t)
        q = (X - p[1]) @ p[3] / p[2]; l = np.linalg.norm(q, axis=-1); g = np.linalg.norm(q / p[2], axis=-1); return l * (l - 1) / (g + 1e-9)
    @staticmethod
    def box(p):
        if p[0] == 'l': r = p[1][:, 3:].max(); return p[1][:, :3].min(0) - r, p[1][:, :3].max(0) + r
        if p[0] == 'c': r = max(p[3], p[4]); return np.minimum(p[1], p[2]) - r, np.maximum(p[1], p[2]) + r
        r = p[2].max(); return p[1] - r, p[1] + r
    def field(s, X):
        d = np.full(X.shape[:-1], 1e3)
        for p in s.P:
            q = s.one(p, X); k = p[6]
            if p[7]: q = -q; h = np.clip(k - np.abs(d - q), 0, None) / k; d = np.maximum(d, q) + h * h * k * .25
            else: h = np.clip(k - np.abs(d - q), 0, None) / k; d = np.minimum(d, q) - h * h * k * .25
        return d
    def grid(s, h):
        lo = np.min([s.box(p)[0] for p in s.P], 0) - 3 * h; hi = np.max([s.box(p)[1] for p in s.P], 0) + 3 * h; n = np.ceil((hi - lo) / h).astype(int) + 1; D = np.full(n, 9., 'f4'); ax = [lo[i] + np.arange(n[i]) * h for i in range(3)]
        for p in s.P:
            a, b = s.box(p); m = p[6] * 1.2 + 2 * h; i0 = np.maximum(((a - m - lo) / h).astype(int), 0); i1 = np.minimum(((b + m - lo) / h).astype(int) + 2, n); W = tuple(slice(u, v) for u, v in zip(i0, i1))
            X = np.stack(np.meshgrid(*[ax[i][W[i]] for i in range(3)], indexing='ij'), -1); q = s.one(p, X); d = D[W]; k = p[6]
            if p[7]: q = -q; e = np.clip(k - np.abs(d - q), 0, None) / k; D[W] = np.maximum(d, q) + e * e * k * .25
            else: e = np.clip(k - np.abs(d - q), 0, None) / k; D[W] = np.minimum(d, q) - e * e * k * .25
        return D, lo
    def mesh(s, h, tris, bump=None, keep=None):
        from skimage.measure import marching_cubes
        from meshkit import simplify
        D, lo = s.grid(h)
        if bump:                                                            # bump(X) in metres pushes the skin out: muscles' wrinkles, scales
            near = np.abs(D) < .5; I = np.argwhere(near); D[near] -= bump(lo + I * h).astype('f4')
        v, f, _, _ = marching_cubes(D, 0); v = v * h + lo; f = f[:, ::-1]
        v, f = simplify(v, f, tris, keep)
        n = np.zeros_like(v); fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
        if (fn * (v[f].mean(1) - v.mean(0))).sum() < 0: f = f[:, ::-1]; fn = -fn
        for k in range(3): np.add.at(n, f[:, k], fn)
        return v, f, n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-12)
    def weights(s, v, soft=.45):
        """per vertex {bone: weight} from the distance to each bone's own clay"""
        names = sorted({b for p in s.P if not p[7] for b in ([p[5]] if isinstance(p[5], str) else [q[0] for q in p[5]])}); D = np.full((len(v), len(names)), 1e3)
        for p in s.P:
            if not p[7] and not isinstance(p[5], str):
                u, d = s.along(p, v)
                for b, a, e in p[5]: i = names.index(b); D[:, i] = np.minimum(D[:, i], d + np.clip(np.maximum(a - u, u - e), 0, None))
            elif not p[7]: i = names.index(p[5]); D[:, i] = np.minimum(D[:, i], s.one(p, v))
        w = np.exp(-(D - D.min(1, keepdims=True)) / soft * 3); return names, w

class Pose:
    def __init__(s, rig): s.r = rig; s.L = {}; s.T = {}
    def rot(s, b, x=0, y=0, z=0): s.L[b] = rot(x, y, z) @ s.L.get(b, np.eye(3)); return s
    def move(s, b, x=0, y=0, z=0): s.T[b] = s.T.get(b, np.zeros(3)) + np.array([x, y, z], float); return s
    def world(s, b):
        n, p, o = s.r.B[s.r.ix[b]]; R = s.L.get(b, np.eye(3)); t = s.T.get(b, np.zeros(3))
        if p is None: return R, np.array(o) + t
        Rp, Tp = s.world(p); return Rp @ R, Tp + Rp @ (np.array(o) - np.array(s.r.pos(p)) + t)
    def at(s, b, off=(0, 0, 0)): R, T = s.world(b); return T + R @ np.array(off, float)
    def ik(s, a, b, c, target, pole, end=None):
        """a - b - c reaches target (place of c), bending towards the direction pole; end: turn of c in the world"""
        P = [np.array(s.r.pos(q)) for q in (a, b, c)]; d1, d2 = P[1] - P[0], P[2] - P[1]; l1, l2 = np.linalg.norm(d1), np.linalg.norm(d2); par = s.r.B[s.r.ix[a]][1]; Rp, _ = s.world(par); A = s.at(a)
        t = np.array(target, float) - A; L = min(np.linalg.norm(t), (l1 + l2) * .999); L = max(L, abs(l1 - l2) * 1.02 + .01); t = unit(t); pole = unit(pole); q = unit(pole - t * (pole @ t)); ca = np.clip((l1 * l1 + L * L - l2 * l2) / (2 * l1 * L), -1, 1); e = t * ca + q * math.sqrt(1 - ca * ca)
        E = A + e * l1; g = unit(A + t * L - E)
        rest = P[2] - P[0]; rp = P[1] - P[0] - rest * ((P[1] - P[0]) @ rest) / (rest @ rest); rp = unit(rp) if np.linalg.norm(rp) > 1e-3 else pole
        F = lambda d, u: (lambda d, u: np.stack([d, u, np.cross(d, u)], 1))(unit(d), unit(u - unit(d) * (u @ unit(d))))
        nr = np.cross(unit(rest), rp); nw = np.cross(t, q); Ra = F(e, nw) @ F(d1, nr).T; Rb = F(g, nw) @ F(d2, nr).T
        s.L[a] = Rp.T @ Ra; s.L[b] = Ra.T @ Rb
        if end is not None: s.L[c] = Rb.T @ end
        return s

class Rig:
    def __init__(s): s.B = []; s.ix = {}; s.parts = []; s.clips = []
    def bone(s, n, parent, pos): s.ix[n] = len(s.B); s.B.append((n, parent, tuple(map(float, pos)))); return n
    def pair(s, n, parent, pos): s.bone(n + '.L', parent, pos); s.bone(n + '.R', parent.replace('.L', '.R'), (-pos[0], pos[1], pos[2]))
    def pos(s, n): return s.B[s.ix[n]][2]
    def skin(s, v, f, names, w, part, n=None): 
        W = np.zeros((len(v), len(s.B)))
        for i, b in enumerate(names): W[:, s.ix[b]] = w[:, i]
        s.parts.append((np.asarray(v, float), np.asarray(f), W, part, n))
    def put(s, vf, bone, part, mirror=False, smooth=False):
        """a rigid piece; bone may be a list of (bone, weights per vertex)"""
        v, f = np.asarray(vf[0], float), np.asarray(vf[1]); L = [(bone, np.ones(len(v)))] if isinstance(bone, str) else bone
        for side in range(1 + mirror):
            W = np.zeros((len(v), len(s.B)))
            for b, w in L: W[:, s.ix[b.replace('.L', '.#').replace('.R', '.L').replace('.#', '.R') if side else b]] += w
            q, g = (v * [-1, 1, 1], f[:, ::-1]) if side else (v, f); n = None
            if smooth: n = np.zeros_like(q); fn = np.cross(q[g[:, 1]] - q[g[:, 0]], q[g[:, 2]] - q[g[:, 0]]); [np.add.at(n, g[:, k], fn) for k in range(3)]; n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
            s.parts.append((q, g, W, part, n))
    def clip(s, name, secs, fn, fps=15):
        """fn(pose, t) with t = 0..1 sets the pose"""
        n = max(2, int(round(secs * fps)) + 1); s.clips.append((name, secs, [s._pose(fn, i / (n - 1)) for i in range(n)]))
    def _pose(s, fn, t): p = Pose(s); fn(p, t); return p
    def save(s, path, paint, size=1024, glow=None, q=88, rough=.8, name='giant', pad=2, mats=None, dens=None):
        """paint(part, X, N) -> colours 0..1 at places X with normals N; glow the same for light of its own. mats: {part name: material name} get a surface of their own"""
        from meshkit import unwrap
        V = []; F = []; W = []; N = []; T = []; o = 0; flatpart = []
        for v, f, w, part, n in s.parts: V.append(v); F.append(f + o); W.append(w); T += [part] * len(f); flatpart += [n is None] * len(f); N.append(np.zeros_like(v) if n is None else n); o += len(v)
        V, F, W, N = np.concatenate(V), np.concatenate(F).astype('u4'), np.concatenate(W), np.concatenate(N); T = np.array(T); fl = np.array(flatpart); ar = np.linalg.norm(np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]), axis=1); ok = ar > 1e-9; F, T, fl = F[ok], T[ok], fl[ok]
        kd = {t: i for i, t in enumerate(sorted(set(T)))}; ff, uv, cc, sc = s._uv if getattr(s, '_uv', None) else unwrap(V, F, size, pad, dens, tone=np.array([kd[t] for t in T])); s._uv = (ff, uv, cc, sc); print(f'{name}: atlas {size}, {cc} pieces, {sc:.0f} texels a metre, {len(F)} triangles')
        # ---- paint
        IM = np.zeros((size, size, 3)); GL = np.zeros((size, size, 3)); PX = np.zeros((size, size, 3)); PN = np.zeros((size, size, 3)); PT = np.full((size, size), -1); fN = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); fN /= np.linalg.norm(fN, axis=1, keepdims=True); kinds = sorted(set(T)); KT = np.array([kinds.index(t) for t in T])
        for i in range(len(ff)):
            p = uv[ff[i]] * size - .5; x0, y0 = np.floor(p.min(0) - .6).astype(int); x1, y1 = np.ceil(p.max(0) + .6).astype(int); x0, y0 = max(x0, 0), max(y0, 0); x1, y1 = min(x1, size - 1), min(y1, size - 1); d = (p[1, 0] - p[0, 0]) * (p[2, 1] - p[0, 1]) - (p[2, 0] - p[0, 0]) * (p[1, 1] - p[0, 1])
            if abs(d) < 1e-9 or x1 < x0 or y1 < y0: continue
            Y, X = np.mgrid[y0:y1 + 1, x0:x1 + 1]; b1 = ((X - p[0, 0]) * (p[2, 1] - p[0, 1]) - (p[2, 0] - p[0, 0]) * (Y - p[0, 1])) / d; b2 = ((p[1, 0] - p[0, 0]) * (Y - p[0, 1]) - (X - p[0, 0]) * (p[1, 1] - p[0, 1])) / d; b0 = 1 - b1 - b2; e = -.75 / math.sqrt(abs(d) + 1e-9); m = (b0 >= e) & (b1 >= e) & (b2 >= e)
            m &= (PT[y0:y1 + 1, x0:x1 + 1] < 0) | ((b0 >= 0) & (b1 >= 0) & (b2 >= 0))
            if not m.any(): continue
            B = np.stack([b0, b1, b2], -1)[m]; t = F[i]; yy, xx = np.nonzero(m); PX[yy + y0, xx + x0] = B @ V[t]; PN[yy + y0, xx + x0] = fN[i] if fl[i] else B @ N[t]; PT[yy + y0, xx + x0] = KT[i]
        PN /= np.linalg.norm(PN, axis=-1, keepdims=True) + 1e-9
        for k, part in enumerate(kinds):
            m = PT == k
            if m.any():
                IM[m] = np.clip(paint(part, PX[m], PN[m]), 0, 1)
                if glow: GL[m] = np.clip(glow(part, PX[m], PN[m]), 0, 1)
        have = PT >= 0
        for _ in range(6):                                                  # bleed over the seams
            for ax in (0, 1):
                for sh in (1, -1):
                    r = np.roll(have, sh, ax) & ~have; IM[r] = np.roll(IM, sh, ax)[r]; GL[r] = np.roll(GL, sh, ax)[r]; have |= r
        IM[~have] = IM[have].mean(0) if have.any() else 0; s.im = IM
        # ---- file
        g = Glb(); j = g.j; tex = g.texture(Image.fromarray((IM * 255).astype('u1')), 'skin', q); j['nodes'] = []; j['meshes'] = [{'name': name, 'primitives': []}]
        for n, p, o in s.B: b = np.array(o) - (np.array(s.pos(p)) if p else 0); j['nodes'].append({'name': n, 'translation': b.tolist(), 'rotation': [0, 0, 0, 1]})
        for i, (n, p, o) in enumerate(s.B):
            if p: j['nodes'][s.ix[p]].setdefault('children', []).append(i)
        inv = np.stack([np.block([[np.eye(3), -np.array(o)[:, None]], [np.zeros((1, 3)), 1]]).T for _, _, o in s.B]).astype('f4').reshape(-1, 16)
        j['skins'] = [{'joints': list(range(len(s.B))), 'inverseBindMatrices': g.add(inv, 'MAT4', None), 'name': 'rig'}]; mats = mats or {}; groups = {}
        for i, t in enumerate(T): groups.setdefault(mats.get(t, 'skin'), []).append(i)
        gt = g.texture(Image.fromarray((GL * 255).astype('u1')), 'glow', q) if glow else None
        for mn, I in groups.items():
            I = np.array(I); idx = {}; P_ = []; out = np.zeros((len(I), 3), int)
            for a, i in enumerate(I):
                for c in range(3):
                    key = (i, c) if fl[i] else (-1, int(ff[i, c]))
                    if key not in idx: idx[key] = len(P_); P_.append((ff[i, c], F[i, c], i))
                    out[a, c] = idx[key]
            P_ = np.array(P_); vv = V[P_[:, 1]]; nn = np.where(fl[P_[:, 2]][:, None], fN[P_[:, 2]], N[P_[:, 1]]); uu = uv[P_[:, 0]]; ww = W[P_[:, 1]]; ww = np.pad(ww, ((0, 0), (0, max(0, 4 - ww.shape[1])))); top = np.argsort(-ww, 1)[:, :4]; tw = np.take_along_axis(ww, top, 1); tw[tw < .04 * tw[:, :1]] = 0; tw /= tw.sum(1, keepdims=True); top[tw == 0] = 0
            mi = g.material(tex, mn, rough)
            if glow: j['materials'][mi]['emissiveTexture'] = {'index': gt}; j['materials'][mi]['emissiveFactor'] = [1, 1, 1]
            assert len(vv) < 65536; j['meshes'][0]['primitives'].append({'attributes': {'POSITION': g.add(vv.astype('f4'), 'VEC3'), 'NORMAL': g.add(nn.astype('f4'), 'VEC3'), 'TEXCOORD_0': g.add(uu.astype('f4'), 'VEC2'), 'JOINTS_0': g.add(top.astype('u1'), 'VEC4'), 'WEIGHTS_0': g.add(tw.astype('f4'), 'VEC4')}, 'indices': g.add(out.reshape(-1, 1).astype('u2'), 'SCALAR', 34963), 'material': mi, 'mode': 4})
        j['nodes'].append({'name': name, 'mesh': 0, 'skin': 0}); j['scenes'] = [{'nodes': [i for i, b in enumerate(s.B) if b[1] is None] + [len(s.B)]}]; j['scene'] = 0; j['animations'] = []
        for cn, secs, PS in s.clips:
            t = g.add(np.linspace(0, secs, len(PS)).astype('f4')[:, None], 'SCALAR', None); an = {'name': cn, 'channels': [], 'samplers': []}; j['accessors'][t]['min'] = [0.]; j['accessors'][t]['max'] = [secs]
            for i, (b, p, o) in enumerate(s.B):
                R = [quat(q.L.get(b, np.eye(3))) for q in PS]
                for a in range(1, len(R)):
                    if R[a] @ R[a - 1] < 0: R[a] = -R[a]
                R = np.array(R); base = np.array(j['nodes'][i]['translation']); Tt = np.array([base + q.T.get(b, 0) for q in PS]); still = np.abs(R - R[0]).max() < 1e-5
                an['samplers'].append({'input': t if not still else g.add(np.array([[0.], [secs]], 'f4'), 'SCALAR', None), 'output': g.add((R if not still else R[[0, 0]]).astype('f4'), 'VEC4', None), 'interpolation': 'LINEAR'}); an['channels'].append({'sampler': len(an['samplers']) - 1, 'target': {'node': i, 'path': 'rotation'}})
                if any(b in q.T for q in PS): an['samplers'].append({'input': t, 'output': g.add(Tt.astype('f4'), 'VEC3', None), 'interpolation': 'LINEAR'}); an['channels'].append({'sampler': len(an['samplers']) - 1, 'target': {'node': i, 'path': 'translation'}})
            j['animations'].append(an)
        for a in j['accessors']: 
            if j['bufferViews'][a['bufferView']].get('target', 1) is None: j['bufferViews'][a['bufferView']].pop('target')
        g.save(path); print(f'  {os.path.basename(path)}: {len(V)} points, {len(s.B)} bones, {len(s.clips)} clips, {os.path.getsize(path) // 1024} KB'); return g

# ---- 3D noise for painting (the same at every seam)
_G = np.random.default_rng(5).random((64, 64, 64)).astype('f4')
def n3(X, scale=1., seed=0, oct=4):
    out = 0; amp = 1; tot = 0
    for o in range(oct):
        P = X * scale * 2 ** o + seed * 7.31 + o * 3.7; I = np.floor(P).astype(int); f = P - I; f = f * f * (3 - 2 * f); r = 0
        for a in (0, 1):
            for b in (0, 1):
                for c in (0, 1): r = r + _G[(I[..., 0] + a) % 64, (I[..., 1] + b) % 64, (I[..., 2] + c) % 64] * (f[..., 0] if a else 1 - f[..., 0]) * (f[..., 1] if b else 1 - f[..., 1]) * (f[..., 2] if c else 1 - f[..., 2])
        out = out + amp * r; tot += amp; amp *= .55
    return out / tot
def cells3(X, scale=1., seed=0):
    """scales: distance to the nearest and the second nearest of random points, and a number per cell"""
    P = X * scale + seed * 5.17; I = np.floor(P).astype(int); d1 = np.full(P.shape[:-1], 9.); d2 = d1.copy(); ident = np.zeros(P.shape[:-1])
    for a in (-1, 0, 1):
        for b in (-1, 0, 1):
            for c in (-1, 0, 1):
                J = I + [a, b, c]; h = lambda q: _G[(J[..., 0] + q * 11) % 64, (J[..., 1] + q * 5) % 64, (J[..., 2] + q * 23) % 64]; C = J + np.stack([h(1), h(2), h(3)], -1); d = np.linalg.norm(P - C, axis=-1); m = d < d1
                d2 = np.where(m, d1, np.minimum(d2, d)); ident = np.where(m, h(4), ident); d1 = np.where(m, d, d1)
    return d1, d2, ident
def ao(clay, X, N, r=(.25, .6, 1.2)):
    """how open the place is: 1 free, 0 in a deep fold"""
    o = 1.
    for q in r: o = o - np.clip(q - clay.field(X + N * q), 0, None) / q / len(r) * .95
    return np.clip(o, 0, 1)
def sheet(P):
    """grid of points -> triangles seen from both sides (thin cloth, membranes): material must be doubleSided"""
    P = np.asarray(P, float); a, b = P.shape[:2]; f = []
    for i in range(a - 1):
        for k in range(b - 1): u = i * b + k; f += [[u, u + 1, u + b + 1], [u, u + b + 1, u + b]]
    return P.reshape(-1, 3), np.array(f)
def contact(g, path, shots, size=330, box=None, cols=6):
    """shots: (clip, t, yaw, pitch)"""
    ims = [render(g, size, y, p, c, t, box=box) for c, t, y, p in shots]; rows = (len(ims) + cols - 1) // cols; S = Image.new('RGB', (size * min(cols, len(ims)), size * rows))
    for i, im in enumerate(ims): S.paste(im, (size * (i % cols), size * (i // cols)))
    S.save(path)
