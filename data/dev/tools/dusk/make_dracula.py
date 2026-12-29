#!/usr/bin/env python3
"""Count Dracula in both shapes, his coffin and his throne (2026-12-28).  python3 -B make_dracula.py [names ...] [--out dir] [--quick]
  dracula_count   2.25 m, from Stoker's book: aquiline nose, high forehead, iron grey hair, long moustache, coat of about 1600, a cape of 45 bones
  dracula_beast   what is under the skin, 6 m high     dracula_coffin, dracula_throne   furniture
Built with the workshop drac_workshop.py (clay, light mesh, painted picture, bones, cloth). New here: Face, a real head as clay that can be sculpted on.
The specular picture: FTE's light pass reads the roughness picture as a specular COLOUR, so it is kept near black and multiplied by 8 for the base pass (save_)."""
import json, math, os, struct, sys
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import drac_workshop as mc
from drac_workshop import *
from scipy import ndimage

# ------------------------------------------------------------------------------------------------ Face: the head of a body the game has, as clay
class Face:
    """distance field D of a head in its own metres (player_m: eyes at y 1.635, nose towards +z). Tools: cap ell tube groove push"""
    def __init__(s, G, name=None, lo=(-.125, 1.455, -.15), hi=(.125, 1.80, .165), h=.0011, bone='Head'):
        v, f, n, uv, im, W = G.fit(name); u, inv = np.unique(np.round(v, 5), axis=0, return_inverse=True); F = inv.ravel()[f]; F = F[np.linalg.norm(facen(u, F), axis=1) > 1e-12]; lo, hi = np.array(lo, float), np.array(hi, float); c = u[F].mean(1); F0 = f[np.linalg.norm(facen(v, f), axis=1) > 1e-12]; ok = ((c > lo - .02) & (c < hi + .02)).all(1); F = F[ok]
        nn = vertn(u, F); s.hi = Hi(u, F, nn, None, None, .0011); s.src = Hi(v, f[((v[f].mean(1) > lo - .02) & (v[f].mean(1) < hi + .02)).all(1)], n, uv, im, .0014); s.lo = lo; s.h = h; N = np.ceil((hi - lo) / h).astype(int) + 1; m = np.zeros(N, bool); I = np.round((s.hi.X - lo) / h).astype(int); I = I[((I >= 0) & (I < N)).all(1)]; m[tuple(I.T)] = True
        band = ndimage.binary_dilation(m, iterations=9); D = np.full(N, .02, 'f4'); lab, k = ndimage.label(~band); out = lab[0, -1, 0]; D[(lab > 0) & (lab != out)] = -.02; J = np.argwhere(band)
        for q in range(0, len(J), 600000):
            j = J[q:q + 600000]; X = lo + j * h; d, i = s.hi.t.query(X, k=5); sg = ((X[:, None] - s.hi.X[i]) * s.hi.N[i]).sum(-1).mean(1); D[tuple(j.T)] = np.where(sg < 0, -1, 1) * d[:, 0]
        s.D = ndimage.gaussian_filter(D, 1.5); s.hi = None
    def _w(s, a, b, m): a = np.clip(((np.minimum(a, b) - m - s.lo) / s.h).astype(int), 0, s.D.shape); b_ = np.clip(((np.maximum(a * 0 + 0, 0)) + (np.asarray(b) + m - s.lo) / s.h).astype(int) + 2, 0, s.D.shape); return a, b_
    def _do(s, lo, hi, k, fn, o):
        a = np.clip(((lo - k - .012 - s.lo) / s.h).astype(int), 0, s.D.shape); b = np.clip(((hi + k + .012 - s.lo) / s.h).astype(int) + 2, 0, s.D.shape); w = tuple(slice(*q) for q in zip(a, b))
        if (b <= a).any(): return
        X = np.stack(np.meshgrid(*[s.lo[i] + np.arange(a[i], b[i]) * s.h for i in range(3)], indexing='ij'), -1).astype('f4'); q = fn(X); d = s.D[w]
        if o == 'groove': s.D[w] = d + q; return
        if o == 'cut': q = -q
        e = np.maximum(k - np.abs(d - q), 0) / k; s.D[w] = np.maximum(d, q) + e * e * k * .25 if o == 'cut' else np.minimum(d, q) - e * e * k * .25
    def _sides(s, P, both): return [P, P * [-1, 1, 1]] if both else [P]
    def ell(s, c, r, k=.01, o='add', both=True, R=np.eye(3)):
        r = np.array(r, float) * np.ones(3)
        for m in ((1, -1) if both else (1,)):
            C = np.array(c, float) * [m, 1, 1]; Q = np.diag([m, 1, 1.]) @ R @ np.diag([m, 1, 1.])
            def f(X): q = (X - C) @ Q; l = np.linalg.norm(q / r, axis=-1); g = np.linalg.norm(q / r / r, axis=-1); return l * (l - 1) / (g + 1e-9)
            s._do(C - r.max(), C + r.max(), k, f, o)
        return s
    @staticmethod
    def _line(X, P, r):
        best = np.full(X.shape[:-1], 9., 'f4')
        for a, b, ra, rb in zip(P, P[1:], r, r[1:]): e = b - a; t = np.clip(((X - a) @ e) / (e @ e + 1e-12), 0, 1); best = np.minimum(best, np.linalg.norm(X - a - t[..., None] * e, axis=-1) - (ra + (rb - ra) * t))
        return best
    def tube(s, P, r, k=.006, o='add', both=True, n=9):
        P = spline(P, n) if len(P) > 2 else np.array(P, float); r = np.interp(np.linspace(0, 1, len(P)), np.linspace(0, 1, np.size(r)), np.atleast_1d(r))
        for Q in s._sides(P, both): s._do(Q.min(0) - r.max(), Q.max(0) + r.max(), k, lambda X: s._line(X, Q, r), o)
        return s
    def groove(s, P, w, deep, both=True, n=9):
        """a wrinkle (deep > 0) or a vein, a fold (deep < 0) along points near the skin"""
        P = spline(P, n) if len(P) > 2 else np.array(P, float)
        for Q in s._sides(P, both):
            Q = s.snap(Q); z = np.zeros(len(Q)); T = lambda X: np.min([np.linalg.norm(X - a - np.clip(((X - a) @ (b - a)) / ((b - a) @ (b - a) + 1e-12), 0, 1)[..., None] * (b - a), axis=-1) + .8 * w * (i in (0, len(Q) - 2)) for i, (a, b) in enumerate(zip(Q, Q[1:]))], 0); s._do(Q.min(0) - 2 * w, Q.max(0) + 2 * w, w, lambda X: deep * np.exp(-(T(X) / w) ** 2), 'groove')
        return s
    def push(s, c, r, d, both=True):
        """moves the clay round c by d"""
        r = np.array(r, float) * np.ones(3)
        for m in ((1, -1) if both else (1,)):
            C, d_ = np.array(c, float) * [m, 1, 1], np.array(d, float) * [m, 1, 1]; a = np.clip(((C - r - s.lo) / s.h).astype(int), 0, s.D.shape); b = np.clip(((C + r - s.lo) / s.h).astype(int) + 2, 0, s.D.shape); X = np.stack(np.meshgrid(*[s.lo[i] + np.arange(a[i], b[i]) * s.h for i in range(3)], indexing='ij'), -1); q = np.clip(1 - (((X - C) / r) ** 2).sum(-1), 0, 1) ** 2; s.D[tuple(slice(*z) for z in zip(a, b))] = s.at((X - d_ * q[..., None]).reshape(-1, 3)).reshape(q.shape)
        return s
    def bend(s, fn):
        """fn(X) = where the clay that is now at X came from"""
        n = s.D.shape; o = np.empty_like(s.D)
        for i in range(n[0]): X = np.stack(np.meshgrid([s.lo[0] + i * s.h], s.lo[1] + np.arange(n[1]) * s.h, s.lo[2] + np.arange(n[2]) * s.h, indexing='ij'), -1).reshape(-1, 3); o[i] = s.at(fn(X)).reshape(n[1:])
        s.D = o; return s
    def at(s, X): return mc._tri(s.D, f64(s.lo), s.h, f64(X)).astype(float)
    def snap(s, P):
        P = np.array(P, float)
        for _ in range(8): g = np.stack([s.at(P + e) - s.at(P - e) for e in np.eye(3) * .002], 1); P = P - s.at(P)[:, None] * nrm(g)
        return P
    def grid(s, k=1., a=(0, 0, 0), b=(0, 0, 0)):
        """into the creature's own metres: k times bigger, place a goes to place b"""
        a, b = np.array(a, float), np.array(b, float); return Grid((s.D * k).astype('f4'), (s.lo - a) * k + b, s.h * k)
def cols(p, nu, nt, width): st = p.st.reshape(nt, nu, 2).copy(); st[..., 0] = np.linspace(0, width, nu); p.st = st.reshape(-1, 2); p.hem = st[-1, :, 1]; return p
def fromgrid(G, g, tris, W, part, focus=(), dens=1., below=None, crease=80):
    from skimage.measure import marching_cubes
    v, f, _, _ = marching_cubes(g.D, 0); v = v * g.h + g.lo; f = f[:, ::-1]; q = facen(v, f)
    if (q * g.grad(v[f].mean(1))).sum() < 0: f = f[:, ::-1]
    n = len(v); from scipy.sparse.csgraph import connected_components; lab = connected_components(coo_matrix((np.ones(len(f) * 2), (np.r_[f[:, 0], f[:, 1]], np.r_[f[:, 1], f[:, 2]])), (n, n)), directed=False)[1]; big = np.bincount(lab).argmax(); f = f[lab[f[:, 0]] == big]
    if below is not None: f = f[(v[f][:, :, 1] > below).all(1)]
    v, f = reduce_(v, f, tris, focus); return Piece(v, f, W(v) if callable(W) else W, part, hi=g, dens=dens, crease=crease)
# ------------------------------------------------------------------------------------------------ hair and beards: locks of clay, painted along
class Locks:
    def __init__(s, bone, part): s.C = Clay(bone, part, .004); s.P = []; s.T = []
    def add(s, P, r, flat=.5, side=(1, 0, 0), k=.004, n=9, bone=None):
        P = spline(P, n); r = np.interp(np.linspace(0, 1, n), np.linspace(0, 1, len(r)), r)
        for a, b, ra, rb in zip(P, P[1:], r, r[1:]): s.C.cap(a, b, ra, rb, k=k, sx=1., sz=flat, side=side, bone=bone(0.5 * (a + b)) if callable(bone) else bone)
        t = nrm(np.gradient(P, axis=0)); s.P.append(P); s.T.append(t); return s
    def both(s, P, r, **q): s.add(P, r, **q); q['side'] = np.array(q.get('side', (1, 0, 0)), float) * MIR; return s.add(np.array(P, float) * MIR, r, **q)
    def flow(s, X): t = cKDTree(np.concatenate(s.P)); d, i = t.query(X, k=4); w = 1 / (d + .004) ** 2; return nrm((np.concatenate(s.T)[i] * w[..., None]).sum(1))
def strandv(L, X, f, seed=0, wave=5.):
    """hairs that run along each lock: 0..1, f = how many go round it"""
    if not hasattr(L, 'den'):
        A = []
        for i, P in enumerate(L.P):
            q = spline(P, 48); T = nrm(np.gradient(q, axis=0)); u = np.cross(T[0], [0, 0, 1.] if abs(T[0][2]) < .9 else [1., 0, 0]); U_ = []
            for t in T: u = unit(u - t * (u @ t)); U_.append(u)
            A.append(np.concatenate([q, T, np.array(U_), np.full((48, 1), i), np.linspace(0, 1, 48)[:, None]], 1))
        L.den = np.concatenate(A); L.dt = cKDTree(L.den[:, :3])
    i = L.dt.query(X)[1]; D = L.den[i]; d = X - D[:, :3]; W = np.cross(D[:, 3:6], D[:, 6:9]); al = (d * D[:, 3:6]).sum(1); a = np.arctan2((d * W).sum(1), (d * D[:, 6:9]).sum(1)); r = f / 6.28; q = np.stack([np.cos(a) * r, np.sin(a) * r + D[:, 9] * 17.3, (D[:, 10] + al * .5) * wave + D[:, 9] * 3.1], 1); return np.clip((fbm(q, 1., seed, 3) - .5) * 1.7 + .5, 0, 1)
def p_hair(s, flow, dark, mid, light, seed=0, scale=700, streak=.5):
    a = strandv(flow, s.X, 60, seed); b = strandv(flow, s.X, 18, seed + 3); t = np.clip(.44 + (a - .5) * 1.0 + (b - .5) * 1.0 * streak * 2 - .35 * s.cc, 0, 1); s.col = ramp(t, (0, dark), (.5, mid), (1, light)); s.hgt = (a - .5) * .0007 + (b - .5) * .0018; s.t = t; s.rough = np.full(s.n, .6)
# ------------------------------------------------------------------------------------------------ a man's bones, with fingers
def even(p, k=.8): p.hi.D = ndimage.gaussian_filter(p.hi.D, k); return p
def armcheck(G, body, loose=.0, r=(.045, .03)):
    """how deep forearms and hands go into the trunk, per clip. body: (bone, centre, radii)"""
    out = {}
    for cn, (secs, PS) in G.clips.items():
        worst = (0, 0, '')
        for f, p in enumerate(PS):
            for q in ('Left', 'Right'):
                a, w = p.at(q + 'ForeArm'), p.at(q + 'Hand'); D, _ = p.world(q + 'Hand'); h = w + D @ (unit(G.p(q + 'Hand') - G.p(q + 'ForeArm')) * G.hd[4] * .6)
                for b, c, rad in body:
                    Db, pb = p.world(b); c = np.array(c, float); rad = np.array(rad, float)
                    for u in np.linspace(0, 1, 9):
                        X = a + (w - a) * u * 1.5 if u < .667 else w + (h - w) * (u - .667) * 3; rr = r[0] if u < .667 else r[1]; L = (X - pb) @ Db + G.p(b) - c; l = np.linalg.norm(L / (rad + rr)); d = (1 - l) * float(np.min(rad + rr))
                        if d > worst[0]: worst = (d, f / (len(PS) - 1), q + ' ' + b)
        if worst[0] > .015: out[cn] = f'{worst[0] * 100:.0f} cm at {worst[1]:.2f} {worst[2]}'
    return out
def man(P, hand=.20, jaw=None):
    """P: places of the left side (hips spine spine1 spine2 neck head shoulder arm fore wrist thigh knee ankle toe)"""
    G = Rig(); G.plain = True; b = G.bone; b('Root', None, (0, 0, 0)); b('Hips', 'Root', P['hips']); b('Spine', 'Hips', P['spine']); b('Spine1', 'Spine', P['spine1']); b('Spine2', 'Spine1', P['spine2']); b('Neck', 'Spine2', P['neck']); b('Head', 'Neck', P['head'])
    if jaw is not None: b('Jaw', 'Head', jaw)
    G.pair('Shoulder', 'Spine2', P['shoulder']); G.pair('Arm', 'Shoulder', P['arm']); G.pair('ForeArm', 'Arm', P['fore']); G.pair('Hand', 'ForeArm', P['wrist']); G.pair('UpLeg', 'Hips', P['thigh']); G.pair('Leg', 'UpLeg', P['knee']); G.pair('Foot', 'Leg', P['ankle']); G.pair('ToeBase', 'Foot', P['toe'])
    a, w = G.p('LeftForeArm'), G.p('LeftHand'); d = unit(w - a); pl = unit(V(d[1], -d[0], 0)); s_ = V(0, 0, 1); G.hd = (w, d, pl, s_, hand)
    for i in range(4): u = (1.5 - i) / 1.5; r = w + d * hand * (.50 - .035 * abs(u - .33)) + s_ * u * .125 * hand; L = hand * (.44, .49, .46, .37)[i]; f = unit(d + s_ * .10 * u); G.pair(f'F{i}a', 'Hand', r); G.pair(f'F{i}b', f'F{i}a', r + f * L * .48)
    r = w + d * hand * .16 + s_ * .13 * hand + pl * .03 * hand; g = unit(d * .75 + s_ * .62 + pl * .25); G.pair('Tha', 'Hand', r); G.pair('Thb', 'Tha', r + g * hand * .27); return G
def finehand(G, C, part='skin', thick=1., bony=.0):
    """five fingers with joints in clay (left; mirror it). -> where the nails sit [(bone, points, radius)]"""
    w, d, pl, s_, h = G.hd; r0 = .052 * h * thick; M = np.stack([s_, d, pl], 1); C.ell(w + d * h * .29, V(.235 * thick ** .5, .27, .085 * thick) * h, 'LeftHand', part, k=.012, R=M); C.cap(w - d * h * .12, w + d * h * .15, h * .12 * thick, h * .15 * thick ** .5, 'LeftHand', part, k=.012, sz=.72, side=s_); N = []
    for i in range(4):
        a, b = G.p(f'LeftF{i}a'), G.p(f'LeftF{i}b'); f = unit(b - a); L = np.linalg.norm(b - a); r = r0 * (1, 1.04, .98, .86)[i]; C.cap(w + d * h * .2 + s_ * ((a - w) @ s_) * .7 - pl * .012 * h, a, r * .8, r * 1.12, 'LeftHand', part, k=.010); C.ell(a - pl * r * .25, V(1, 1, 1) * r * (1.18 + bony), 'LeftHand', part, k=.005); C.cap(a, b, r * (1 - bony * .4), r * (.95 - bony * .5), f'LeftF{i}a', part, k=.004); f2 = unit(f + pl * .10); f3 = unit(f + pl * .28); c = b + f2 * L * .62; e = c + f3 * L * .46; C.ell(b, V(1, 1, 1) * r * (1.06 + bony * .6), f'LeftF{i}b', part, k=.003); C.cap(b, c, r * (.93 - bony * .4), r * .86, f'LeftF{i}b', part, k=.003); C.cap(c, e, r * .88, r * .70, f'LeftF{i}b', part, k=.003); N.append((f'LeftF{i}b', e, f3, r * .66))
    a, b = G.p('LeftTha'), G.p('LeftThb'); f = unit(b - a); r = r0 * 1.16; C.cap(a - f * h * .08, b, r * 1.5, r * 1.02, 'LeftTha', part, k=.014); e = b + unit(f + d * .35) * h * .20; C.cap(b, e, r * 1.0, r * .74, 'LeftThb', part, k=.004); N.append(('LeftThb', e, unit(f + d * .4), r * .7)); G.nails = N; return N
def nails_(G, L, long_=.02, part='nail'):
    pl = G.hd[2]; return both(G, [(b, [e - f * r * .9 - pl * r * .45, e + f * long_ * .35 - pl * r * .45, e + f * long_ * .8 - pl * r * .2, e + f * long_ * 1.1 + pl * r * .4], r * .78) for b, e, f, r in L], part, 5, flat=.35)
def fingers(p, side, c, spread=0.):
    """c: how far index, middle, ring, little finger and thumb are bent, 0 straight .. 1 fist"""
    m = 1 if side == 'Left' else -1
    for i in range(4): p.rot(f'{side}F{i}a', x=-(1.5 - i) * spread * 6, z=-m * 78 * c[i]); p.rot(f'{side}F{i}b', z=-m * 95 * c[i])
    ax = G_ax(p.r, m); p.d[p.r.ix[side + 'Tha']] = axrot(ax, m * 42 * c[4]); p.d[p.r.ix[side + 'Thb']] = axrot(ax, m * 50 * c[4])
def G_ax(G, m): w, d, pl, s_, h = G.hd; a = unit(np.cross(unit(d * .75 + s_ * .62), pl)); return a * [m, 1, 1] * (1 if m > 0 else 1) if m > 0 else a * [-1, 1, 1]
def blendW(G, C, soft=.03):
    def W(v):
        B, w = C.weights(v, soft); o = np.zeros((len(v), len(G.names)))
        for i, b in enumerate(B): o[:, G.ix[b]] += w[:, i]
        return o
    return W
def surf(C, x, y, z0=.4, sgn=1):
    """depth of the clay's front (sgn 1) or back at x, y"""
    P = np.stack([np.full(160, x), np.full(160, y), np.linspace(z0, 0, 160) * sgn], 1); d = C.d(P); i = np.argmax(d < 0); return P[i, 2] if (d < 0).any() else 0.
def lathe(prof, n=16, c=(0, 0, 0), R=np.eye(3)):
    a = -np.arange(n) * 2 * np.pi / n; P = np.array([[(r * math.sin(q), y, r * math.cos(q)) for q in a] for r, y in prof][::-1]); q = sheet(P, True); f = q[1]; fn = facen(q[0], f); m = q[0][f].mean(1); return (q[0] @ np.asarray(R).T + np.array(c), f, q[2])
def save_(G, pieces, paint, name, size=2048, out=None, loops=None, grow_=None, **q):
    """mc.save, then the roughness picture made fit for FTE's light pass and file extras"""
    for p in pieces: w = np.atleast_2d(p.W); p.W = np.pad(w, ((0, 0), (0, len(G.names) - w.shape[1]))) if len(w) == len(p.v) else np.tile(np.pad(w[0], (0, len(G.names) - w.shape[1])), (len(p.v), 1))
    path = mc.save(G, pieces, paint, name, size, out=out, grow=grow_ or 1., **q); from PIL import Image; import io
    d = open(path, 'rb').read(); n = struct.unpack('<I', d[12:16])[0]; j = json.loads(d[20:20 + n]); B = d[28 + n:]; m = j['materials'][0]; k = j['textures'][m['pbrMetallicRoughness']['metallicRoughnessTexture']['index']]['source']; v = j['bufferViews'][j['images'][k]['bufferView']]; o = v.get('byteOffset', 0); im = np.asarray(Image.open(io.BytesIO(B[o:o + v['byteLength']])).convert('RGB')).astype(float) / 255; r, g, b = im[..., 0], im[..., 1], im[..., 2]
    shine = np.clip((.75 - g) * 1.6, 0, 1); sp = np.stack([.04 + shine * (.55 + .45 * b), np.clip(g / 8, .06, .125) + shine * b * .28, .03 + shine * .30 * (1 - b)], -1); f = io.BytesIO(); Image.fromarray((np.clip(sp, 0, 1) * 255).astype('u1')).save(f, 'JPEG', quality=88); raw = f.getvalue(); g_ = Glb(path); q = g_.view(raw); g_.j['images'][k]['bufferView'] = q; g_.j['materials'][0]['pbrMetallicRoughness'].update(metallicFactor=8, roughnessFactor=0); g_.save(path); return path
# ================================================================================================ the Count
HK = 1.13; HP = V(0, 1.528, -.033)                                           # player_m's head: how much bigger, where it turns
def count_rig():
    return man(dict(hips=(0, 1.29, 0), spine=(0, 1.40, -.01), spine1=(0, 1.53, -.02), spine2=(0, 1.67, -.03), neck=(0, 1.845, -.045), head=(0, 1.935, -.03), shoulder=(.085, 1.825, -.04), arm=(.220, 1.79, -.04), fore=(.450, 1.531, -.04), wrist=(.660, 1.295, -.04), thigh=(.088, 1.235, 0), knee=(.098, .665, .012), ankle=(.095, .115, -.03), toe=(.105, .03, .115)), .215)
def count_face(F):
    """player_m's skull -> a gaunt old nobleman"""
    F.bend(lambda X: np.stack([X[:, 0] / (1 - .10 * sm(1.60, 1.52, X[:, 1]) - .03 * sm(1.66, 1.75, X[:, 1])), np.where(X[:, 1] > 1.66, 1.66 + (X[:, 1] - 1.66) / 1.10, X[:, 1]), X[:, 2]], 1))
    F.push((.056, 1.578, .052), (.030, .034, .034), (-.0065, 0, -.003)); F.push((.066, 1.668, .048), .030, (-.006, 0, -.002)); F.ell((.0535, 1.6095, .056), (.019, .0085, .020), .020, R=rot(z=-14, y=35))      # hollow cheeks, temples, cheekbones
    F.push((0, 1.530, .080), (.040, .026, .03), (0, -.004, .005), False); F.ell((0, 1.523, .082), (.017, .011, .011), .014, both=False)
    F.tube([(0, 1.648, .090), (0, 1.634, .1015), (0, 1.619, .1115), (0, 1.603, .1175), (0, 1.590, .1165)], [.0055, .0062, .0066, .0070, .0070], .010, both=False); F.ell((.0125, 1.5945, .1005), (.0055, .0080, .0105), .006, R=rot(x=-18)); F.ell((.0078, 1.5865, .1075), (.0034, .0030, .0068), .003, 'cut')      # the eagle's nose
    F.tube([(.009, 1.6515, .0945), (.024, 1.6575, .0915), (.042, 1.6595, .080), (.054, 1.652, .066)], [.0050, .0062, .0056, .0030], .010)                                                               # brow
    F.push((.034, 1.645, .092), (.024, .012, .02), (0, .001, -.0045))
    e = V(.0345, 1.6345, .0725); F.ell(e + [0, 0, .012], (.0145, .0050, .012), .003, 'cut', R=rot(z=3)); a = lambda u, v, r=.0152: e + [u, v, math.sqrt(max(r * r - u * u * .72 - v * v, 1e-6))]                                                    # almond eyes under heavy lids
    F.tube([a(-.0140, -.0020), a(-.007, .0028), a(.001, .0042), a(.009, .0034), a(.0150, .0004)], [.0014, .0021, .0024, .0023, .0015], .0025); F.tube([a(-.0140, -.0024), a(-.006, -.0046), a(.003, -.0054), a(.010, -.0040), a(.0150, -.0002)], [.0012, .0016, .0017, .0016, .0012], .0025)
    g = F.groove; g([(.020, 1.6235, .088), (.032, 1.6190, .089), (.046, 1.6225, .078)], .0024, .0016); g([(.022, 1.6170, .088), (.034, 1.6110, .086), (.045, 1.6130, .078)], .0024, .0010); g([(.016, 1.6010, .098), (.0255, 1.585, .092), (.0315, 1.566, .085), (.033, 1.548, .078)], .0026, .0024); g([(.0045, 1.646, .098), (.0062, 1.662, .097), (.0050, 1.676, .096)], .0018, .0015); g([(.012, 1.652, .096), (.011, 1.665, .096)], .0016, .0008)
    for y, w in ((1.688, .038), (1.700, .043), (1.713, .040)): g([(-w, y - .004, .075), (-w * .5, y + .001, .09), (0, y - .002, .094), (w * .5, y + .002, .09), (w, y - .003, .075)], .0017, .0011, False, 13)
    for dy, dx in ((.004, .012), (-.002, .015), (-.008, .012)): g([(.0535, 1.636 + dy * .5, .066), (.0535 + dx, 1.636 + dy * 1.7, .052)], .0013, .0009)
    g([(.0245, 1.5560, .088), (.029, 1.5480, .083)], .0022, .0014); F.ell((0, 1.5505, .0965), (.017, .0038, .006), .006, both=False); F.ell((.007, 1.5635, .0985), (.0085, .0030, .005), .006); g([(-.024, 1.5572, .088), (-.012, 1.5572, .099), (0, 1.5568, .102), (.012, 1.5572, .099), (.024, 1.5572, .088)], .0016, .0030, False, 11); g([(.060, 1.690, .052), (.066, 1.674, .040), (.064, 1.660, .038), (.070, 1.646, .026)], .0016, -.0011)
    F.tube([(.0785, 1.640, -.012), (.0850, 1.668, -.020), (.0895, 1.692, -.033), (.0900, 1.707, -.043)], [.0040, .0052, .0040, .0012], .006); F.ell((.0830, 1.668, -.010), (.0026, .014, .007), .003, 'cut', R=rot(x=-25))                                        # pointed ears
    F.tube([(.032, 1.505, -.015), (.026, 1.480, .010), (.018, 1.460, .025)], [.006, .007, .006], .012); return F
def count_mesh(quick=False):
    base = Rig.of('player_m'); G = count_rig(); hp = G.p('Head'); H = lambda q: (np.array(q, float) - HP) * HK + hp; P = []
    # ---- head
    F = count_face(Face(base)); g = F.grid(HK, HP, hp); Fsrc = F.src; Fsrc.t = cKDTree((Fsrc.X - HP) * HK + hp)
    def Wh(v): t = sm(1.885, 1.965, v[:, 1] + .35 * v[:, 2]); W = np.zeros((len(v), len(G.names))); W[:, G.ix['Head']] = t; W[:, G.ix['Neck']] = (1 - t) * sm(1.80, 1.87, v[:, 1]); W[:, G.ix['Spine2']] = 1 - W.sum(1); return W
    q = fromgrid(G, g, 3900, Wh, 'face', [(H((0, 1.605, .09)), .085, 2.2), (H((.034, 1.635, .085)), .028, 1.6), (H((-.034, 1.635, .085)), .028, 1.6)], 2.3, below=1.885); q.src_ = Fsrc; P.append(q); G.H = H
    for m in (1, -1): b = ico_(2); P.append(rigid(G, (b[0] * .0150 * HK + H((m * .0345, 1.6345, .0725)), b[1]), 'Head', 'eye', 4.))
    for m in (1, -1): P.append(rigid(G, tube([H((m * .0118, 1.5605, .0975)), H((m * .0118, 1.555, .0998)), H((m * .0115, 1.5495, .0990))], [.0027, .0021, .0004], 6), 'Head', 'tooth', 2.))
    # ---- hair: from the widow's peak back over the skull and down to the shoulders
    R = np.random.default_rng(7); L = Locks('Head', 'hair'); on = lambda x, y, z, up: H(F.snap([(x, y, z)])[0] + up * unit(V(x, max(y - 1.66, .0) * 1.1 + .01, z + .02)))
    L.C.ell(H((0, 1.683, -.030)), V(.0905, .098, .108) * HK, k=.004); L.C.ell(H((0, 1.645, -.055)), V(.082, .090, .078) * HK, k=.02); L.C.plane(H((0, 1.722, .072)), rot(x=-20) @ V(0, -.35, 1), .010); L.C.plane(H((.070, 1.67, .024)), V(.55, -.35, 1), .008); L.C.plane(H((-.070, 1.67, .024)), V(-.55, -.35, 1), .008)
    for i, x in enumerate(np.linspace(-.80, .80, 11)):                          # the top, combed back
        a = abs(x); z0 = .086 - .030 * min(1, a * 2.2) + .004 * (a > .7); p0 = on(x * .064, 1.742 - .045 * a * a, z0, .001); L.add([p0, on(x * .072, 1.768 - .030 * a, .035, .010), on(x * .080, 1.765 - .035 * a, -.035, .012), on(x * .080, 1.70, -.115, .012), H((x * .078, 1.62, -.140)), H((x * .085, 1.555, -.130 + .01 * a))], [.0065, .0125, .0150, .0155, .0145, .010], .5, side=(1, 0, 0), n=11)
    sp = lambda c: 'Neck' if c[1] < 1.955 else 'Head'
    for m in (1, -1):                                                       # the sides, behind the ears, down to the shoulders
        for k, (z, dz) in enumerate(((-.020, 0), (-.045, .0), (-.070, -.005), (-.095, -.010))): L.add([on(m * .078, 1.728, .012 - .03 * k, .003), on(m * .092, 1.700, -.030 - .025 * k, .010), H((m * (.096 - .008 * k), 1.655, -.045 - .023 * k)), H((m * (.101 - .010 * k), 1.590, -.050 - .023 * k)), H((m * (.108 - .014 * k), 1.525, -.045 - .025 * k)), H((m * (.128 - .022 * k), 1.462, -.035 - .028 * k)), H((m * (.140 - .024 * k), 1.425 + .008 * (k % 2), -.012 - .034 * k))], [.004, .010, .0145, .0155, .0150, .0115, .003], .55, side=(0, .2, 1), bone=sp, n=13)
        for zz, xx in ((0, 0), (-.016, .008)): L.add([on(m * .074, 1.722 + zz, .016 + zz, -.004), on(m * .082, 1.708, .000 + zz, .004), H((m * (.091 + xx), 1.685, -.020 + zz)), H((m * (.104 + xx), 1.630, -.036 + zz)), H((m * (.110 + xx), 1.560, -.026 + zz)), H((m * (.120 + xx), 1.500, .002 + zz)), H((m * (.128 + xx), 1.446 + zz, .030 + zz))], [.004, .0075, .0105, .0125, .0130, .0105, .002], .6, side=(0, .3, 1), bone=sp, n=14)
    for x in np.linspace(-1, 1, 7): L.add([H((x * .055, 1.69, -.135)), H((x * .070, 1.60, -.150)), H((x * .078, 1.52, -.145)), H((x * .090, 1.445, -.128)), H((x * .098, 1.405 + .012 * R.random(), -.120))], [.010, .017, .018, .014, .003], .55, bone=sp, n=10)
    q = clay(G, L.C, .0024, 3700, .02, 4, dens=1.35); P.append(even(q)); G.locks = {'hair': L}
    # ---- moustache, brows
    M_ = Locks('Head', 'brow')                                              # heavy brows that rise outwards
    for dy, r, z_ in ((0, .0031, 0), (.0026, .0024, -.0012)): q = [F.snap([(x, 1.6525 + dy + h_, .094 - .5 * max(0, x - .02))])[0] + [0, 0, .0008 + z_] for x, h_ in ((.0065, .0), (.016, .0032), (.028, .0072), (.040, .0088), (.050, .0055), (.0565, .0005))]; M_.both([H(x) for x in q], np.array([.75, 1.1, 1.1, .95, .6, .06]) * r * HK, flat=.8, side=(0, 1, 0), k=.002, n=12)
    P.append(clay(G, M_.C, .0014, 420, .02, 0, dens=2.4)); G.locks['brow'] = M_
    # ---- coat, trousers, boots
    C = Clay('Spine2', 'coat', .03); C.ell((0, 1.695, -.025), (.172, .185, .112), 'Spine2'); C.ell((0, 1.735, -.05), (.165, .12, .095), 'Spine2'); C.ell((0, 1.50, -.012), (.140, .15, .102), 'Spine1', k=.06); C.ell((0, 1.385, -.004), (.133, .10, .100), 'Spine', k=.05); C.ell((0, 1.275, 0), (.150, .105, .115), 'Hips', k=.05); C.cap((0, 1.80, -.045), (0, 1.88, -.045), .085, .070, 'Neck', k=.03); i0 = len(C.o)
    A, E, Wr = G.p('LeftArm'), G.p('LeftForeArm'), G.p('LeftHand'); C.cap((.05, 1.815, -.04), A + [-.01, -.004, 0], .066, .070, 'LeftShoulder', k=.05); C.cap(A, E, .064, .050, 'LeftArm', k=.03); C.cap(E, Wr, .050, .036, 'LeftForeArm', k=.02); f = unit(Wr - E); C.cap(E + f * .165, Wr - f * .012, .046, .058, 'LeftForeArm', 'cuff', k=.004); C.cap(Wr + f * .004, Wr + f * .03, .060, .060, 'LeftForeArm', 'cuff', k=.001, o=CUT)
    ua = unit(E - A)
    for k in range(5): c = A + ua * (.004 + .022 * k) + V(.004, .008, 0) * (1 - k / 4); rr = (.083, .087, .086, .081, .074)[k]; C.ell(c, (rr, .0125, rr * .94), 'LeftArm', 'puff' if k % 2 else 'coat', k=.004, R=np.stack([unit(V(-ua[1], ua[0], 0)), ua, V(0, 0, 1)], 1))
    C.cap(G.p('LeftUpLeg') + [.004, .03, 0], G.p('LeftLeg'), .088, .056, 'LeftUpLeg', 'pants', k=.03); C.cap(G.p('LeftLeg') + [0, -.02, 0], G.p('LeftFoot') + [0, .03, 0], .058, .040, 'LeftLeg', 'boot', k=.02); C.ell(G.p('LeftLeg') + [.004, -.16, -.014], (.055, .13, .058), 'LeftLeg', 'boot', k=.03); C.ring(G.p('LeftLeg') + [0, -.035, 0], (.064, .066), .008, .045, 'LeftLeg', 'cuffb', k=.004, slope=.18)
    ft, to = G.p('LeftFoot'), G.p('LeftToeBase'); C.cap(ft + [0, -.02, -.01], ft + [0, -.062, -.030], .040, .036, 'LeftFoot', 'boot', k=.02); C.cap(ft + [0, -.045, 0], to + [0, .018, 0], .040, .034, 'LeftFoot', 'boot', k=.03, sz=.9); C.cap(to + [0, .016, .0], to + [.006, .014, .125], .036, .010, 'LeftToeBase', 'boot', k=.02); C.box(ft + [0, -.092, -.034], (.024, .022, .026), 'LeftFoot', 'boot', k=.006, r=.006)
    C.mirror(i0); C.plane((0, .004, 0), (0, -1, 0), .004, 'boot'); base_ = Clay(); base_.o = [dict(o) for o in C.o]
    C.ring((0, 1.905, -.045), (.074, .077), .007, .040, 'Neck', 'coat', k=.006); C.ring((0, 1.946, -.045), (.075, .078), .009, .005, 'Neck', 'gold', k=.002)
    C.ring((0, 1.338, -.002), (.137, .107), .013, .044, 'Spine', 'sash', k=.004); G.front = lambda x, y: surf(base_, x, y)
    for x in (-.0075, .0075): C.poly([(x, y, surf(base_, x, y) + .001) for y in np.linspace(1.855, 1.392, 9)], [.0032] * 9, bone='Spine2', part='gold', k=.001)
    for i, y in enumerate(np.linspace(1.822, 1.412, 9)):                    # frogging: a braid, a loop at its end, a toggle in the middle
        wd = .118 - .066 * (i / 8) ** .9; b = 'Spine2' if y > 1.62 else 'Spine1'; xs = np.linspace(.012, wd, 6)
        for m in (1, -1):
            for dy in (.0055, -.0055): C.poly([(m * x, y + dy + .012 * (x / wd) ** 2, surf(base_, m * x, y + .012 * (x / wd) ** 2) + .0012) for x in xs], [.0034] * 6, bone=b, part='gold', k=.001)
            e_ = V(m * (wd + .011), y + .013, 0); e_[2] = surf(base_, e_[0], e_[1]) + .001
            for a_, q_ in ((0, .0085), (90, .0075), (-90, .0075)): C.ell(e_ + V(m * math.cos(math.radians(a_)) * .006, math.sin(math.radians(a_)) * .010, 0), (q_, q_, .0045), b, 'gold', k=.001)
        C.cap((-.013, y, surf(base_, 0, y) + .005), (.013, y, surf(base_, 0, y) + .005), .0055, .0055, b, 'gold', k=.001)
    P.append(clay(G, C, .0034, 5600, .022, 5, dens=1.0, focus=[((0, 1.65, .09), .22, 1.35)])); even(P[-1], .6); G.coat = C
    # ---- hands, nails, ring, lace
    F.D = None; C = Clay("LeftHand", "hand", .01); N = finehand(G, C, 'hand', .86, .10); C.mirror(); P.append(clay(G, C, .0023, 2300, .006, 1, dens=1.75)); P += nails_(G, N, .026)
    for m, s_ in ((1, 'Left'), (-1, 'Right')):
        w = Wr * [m, 1, 1]; d = f * [m, 1, 1]; u = unit(np.cross(d, [0, 0, 1.])); n = 20; r = []
        for t, rr in ((-.02, .034), (0, .046), (.018, .058), (.026, .054)): r.append([w + d * t + (rr + .006 * math.cos(k * math.pi) * (t > -.01)) * (math.cos(a) * u + math.sin(a) * V(0, 0, 1)) for k, a in enumerate(-m * np.arange(n) * 2 * np.pi / n)])
        P.append(rigid(G, sheet(np.array(r), True), s_ + 'ForeArm', 'lace', 1.1, back=True))
    a, b = G.p('RightF2a'), G.p('RightF2b'); c = a * .55 + b * .45; d = unit(b - a); u = unit(np.cross(d, [0, 0, 1.])); q = [c + .0125 * (math.cos(t) * u + math.sin(t) * V(0, 0, 1)) for t in np.linspace(0, 2 * np.pi, 11)[:-1]]; o = -G.hd[2] * [-1, 1, 1]; P.append(rigid(G, sheet(np.array([[x + d * dx * (1.6 if (x - c) @ o > .004 else 1) + (x - c) * .12 * e for x in q] for dx, e in ((-.004, 0), (-.003, 1), (.003, 1), (.004, 0))]), True), 'RightF2a', 'gold', 2., back=True)); b = ico_(1); P.append(rigid(G, (b[0] * [.0085, .0085, .0085] + c + o * .0145, b[1]), 'RightF2a', 'gem', 2.))
    # ---- the coat's skirts: open in front, crimson inside
    sk = [f'K{i}_' for i in range(9)]; ang = np.radians(np.linspace(14, 346, 9)); rad = lambda t: (.146 + .185 * t ** .8, .118 + .20 * t ** .8); Y = lambda t: 1.322 - .92 * t
    def pl(u, t, g=1., ex=0.): a_ = np.interp(u, range(9), ang); rx, rz = rad(t); w = 1 + g * .10 * t * math.cos(u * 2 * math.pi) * (.5 + .5 * math.sin(math.pi * u / 8)); return V(math.sin(a_) * (rx * w + ex), Y(t) - .02 * t * math.cos(u * 2 * math.pi), math.cos(a_) * (rz * w + ex))
    body = []
    for a_, b_, r in (('LeftUpLeg', 'LeftLeg', .088), ('LeftLeg', 'LeftFoot', .062), ('RightUpLeg', 'RightLeg', .088), ('RightLeg', 'RightFoot', .062)): G.cap(a_, b_, r); body.append(len(G.caps) - 1)
    for i, n_ in enumerate(sk): G.chain(n_, 'Hips', [pl(i, t, 0) for t in np.linspace(0, 1, 4)], .06, 1., 1.6, .012, body, (math.sin(ang[i]), 0, math.cos(ang[i])))
    for i in range(8): G.tie(sk[i], sk[i + 1])
    # cloth() counts its columns by chain
    P.append(cols(cloth(G, sk, 3, (33, 8), lambda u, t: pl(u, t / 3), 'skirt', .85, top='Hips', back=False), 33, 8, 1.7)); P.append(cloth(G, sk[::-1], 3, (33, 8), lambda u, t: pl(8 - u, t / 3, ex=-.006), 'skirtin', .5, top='Hips', back=False))
    for m, l in ((1, .40), (1.6, .34)):                                     # ends of the sash
        x = -.095 * m * .8; z = G.front(x, 1.33); w_ = np.zeros(len(G.names)); w_[G.ix['K7_0']] = .7; w_[G.ix['Hips']] = .3; q = sheet(np.array([[(x + s_ * (.018 + .010 * t) - .01 * t, 1.335 - l * t, z + .022 + .075 * t - .010 * abs(s_) + .006 * math.sin(s_ * 5 + m)) for s_ in np.linspace(-1, 1, 4)] for t in np.linspace(0, 1, 6)])); P.append(Piece(q[0], q[1], np.tile(w_, (len(q[0]), 1)), 'sashend', st=q[2], back=True, crease=80, dens=.8))
    # ---- the cape: eleven strings of five bones behind the shoulders, black outside, blood red inside
    NC, NL = 11, 5; cp = [f'C{i}_' for i in range(NC)]; an = np.radians(np.linspace(100, -100, NC)); G.cape = (cp, NL)
    def cg(u, t, fold=1., ex=0.):                                           # t 0..1 down
        a_ = np.interp(u, range(NC), an); rx, rz = .205 + .26 * t ** .85, .105 + .36 * t ** .9; w = 1 + fold * .115 * sm(0, .35, t) * math.cos(u * 2 * math.pi * 1.5); y = 1.852 - .02 * (1 - math.cos(a_)) - 1.80 * t; hem = .07 * sm(.80, 1, t) * math.cos(u * 2 * math.pi) if fold else 0; return V(math.sin(a_) * (rx * w - ex), y + .03 - hem, -.030 - math.cos(a_) * (rz * w - ex))
    for a_, b_, r in (('Spine2', 'Hips', .13), ('LeftArm', 'LeftForeArm', .068), ('LeftForeArm', 'LeftHand', .066), ('RightArm', 'RightForeArm', .068), ('RightForeArm', 'RightHand', .066)): G.cap(a_, b_, r)
    G.cap('Hips', 'LeftLeg', .16); G.cap('Hips', 'RightLeg', .16); G.cap('LeftLeg', 'LeftFoot', .11); G.cap('RightLeg', 'RightFoot', .11); allc = list(range(4, len(G.caps)))
    for i, n_ in enumerate(cp): G.chain(n_, 'Spine2', [cg(i, t, 0) for t in np.linspace(0, 1, NL + 1)], .030, 1.5, 2.2, .02, allc)
    for i in range(NC - 1): G.tie(cp[i], cp[i + 1])
    nu, nt = 51, 12; P.append(cols(cloth(G, cp, NL, (nu, nt), lambda u, t: cg(u, t / NL), 'cape', .62, top='Spine2', back=False), nu, nt, 2.2)); P.append(cols(cloth(G, cp[::-1], NL, (nu, nt), lambda u, t: cg(NC - 1 - u, t / NL, ex=.010), 'capein', .50, top='Spine2', back=False), nu, nt, 2.2)); G.cg = cg
    def yo(u, t, ex=0.): a_ = np.interp(u, range(NC), an); b_ = cg(u, 0); n_ = V(math.sin(a_) * .092, 1.878, -.045 - math.cos(a_) * .092); return n_ * (1 - t) + b_ * t + V(0, .014 * math.sin(math.pi * t) + ex, 0)
    P.append(hung(G, sheet(np.array([[yo(u, t) for u in np.linspace(0, NC - 1, 31)] for t in np.linspace(0, 1, 4)])), one(G, 'Spine2'), 'cape', .7, back=True))
    def co(u, t, ex=0.):                                                    # the collar: stands like two wings behind the head
        a_ = math.radians(118 * (1 - 2 * u)); s_ = abs(1 - 2 * u); hgt = .215 + .085 * math.exp(-((s_ - .56) / .20) ** 2) - .13 * sm(.70, 1, s_); r = .094 + (.085 + .035 * math.exp(-((s_ - .56) / .3) ** 2)) * t ** 1.2; r -= ex; return V(math.sin(a_) * r * 1.03, 1.868 + hgt * t - .03 * s_ * (1 - t), -.045 - math.cos(a_) * r)
    U_ = np.linspace(0, 1, 29); P.append(hung(G, sheet(np.array([[co(u, t) for u in U_] for t in np.linspace(1, 0, 6)])), one(G, 'Spine2'), 'collar', 1.0, back=False)); P.append(hung(G, sheet(np.array([[co(u, t, .006) for u in U_[::-1]] for t in np.linspace(1, 0, 6)])), one(G, 'Spine2'), 'collarin', 1.2, back=False)); q = np.array([co(u, 1.0, .003) for u in U_]); P.append(rigid(G, tube(q, .0042, 5), 'Spine2', 'gold', 1.2))
    # ---- chain and medal
    a_ = cg(0, 0) + [-.035, .012, .045]; mid = V(0, 1.745, G.front(0, 1.745) + .014); q = spline([a_, (a_ + mid) / 2 + [.015, -.035, .035], mid, ((a_ + mid) / 2 + [.015, -.035, .035]) * MIR, a_ * MIR], 25); q[:, 2] = np.maximum(q[:, 2], [G.front(x, y) + .009 for x, y, _ in q]); P.append(rigid(G, tube(q, .0048 + .0016 * np.cos(np.arange(25) * math.pi), 6), 'Spine2', 'gold', 1.3))
    for m in (1, -1): b = ico_(2); P.append(rigid(G, (b[0] * [.024, .024, .012] + a_ * [m, 1, 1] + [0, 0, -.004], b[1]), 'Spine2', 'gold', 1.4)); b = ico_(1); P.append(rigid(G, (b[0] * .0095 + a_ * [m, 1, 1] + [0, 0, .009], b[1]), 'Spine2', 'gem', 1.5))
    C = Clay('Spine2', 'gold', .002); o = mid + [0, -.034, .001]; t = np.linspace(.15, 2 * np.pi + .9, 22); C.poly([o + V(math.sin(x) * (.027 - .0012 * i * .5), -math.cos(x) * (.027 - .0006 * i), .002 * math.sin(3 * x)) for i, x in enumerate(t)], np.linspace(.0072, .0018, 22)); C.ell(o + [.006, -.031, .004], (.010, .007, .006)); C.cap(o + [0, .008, 0], o + [.017, .020, 0], .004, .001); C.cap(o + [0, .008, 0], o + [-.017, .020, 0], .004, .001); C.cap(o + [0, .010, 0], o + [0, -.016, 0], .0035, .0035); P.append(clay(G, C, .0016, 520, .02, 0, dens=1.6))   # a dragon that bites its tail
    # ---- the goblet: stands on the floor in the resting pose, hidden in his chest unless he drinks
    G.bone('Goblet', 'Root', (.6, .10, .7)); go = V(.6, 0, .7); P.append(rigid(G, lathe([(.034, 0), (.033, .006), (.010, .014), (.007, .045), (.013, .060), (.008, .072), (.026, .090), (.036, .115), (.037, .150), (.034, .150), (.031, .118), (0.001, .108)], 14, go), 'Goblet', 'cup', 1.2, back=False)); return G, P
RED = ((66, 6, 10), (140, 16, 22), (206, 44, 42)); BLACK = ((20, 20, 27), (46, 46, 58), (92, 92, 112))
def p_gold(s, seed=0, k=1.): n = fbm(s.X, 120, seed, 3); t = np.clip(.45 + (n - .5) * .7 + .5 * s.cv - .5 * s.cc + .25 * s.N[:, 1], 0, 1); s.col = ramp(t, (0, (84, 48, 14)), (.5, (186, 134, 50)), (1, (255, 224, 142))); s.rough = np.full(s.n, .30); s.metal = np.full(s.n, .9); s.glow = s.col * .10 * k
def p_velvet(s, C, seed=0, gleam=.35):
    X = s.X; n = fbm(X * [1, .4, 1], 14, seed, 4); m = fbm(X, 130, seed + 2, 2); t = np.clip(.40 + (n - .5) * 1.1 + (m - .5) * .25 + .55 * s.cv - .5 * s.cc + gleam * (s.N[:, 1] * .5), 0, 1); s.col = ramp(t, (0, C[0]), (.5, C[1]), (1, C[2])); s.hgt = (fbm(X * [1, .25, 1], 34, seed + 5, 3) - .5) * .006 + (m - .5) * .0004; s.rough = np.full(s.n, .8)
def damask(X, a, k=1., seed=0):
    """a woven pattern of thorny leaves, 1 where the thread shines; a = place along the cloth"""
    u, v = a * 9 * k, X[:, 1] * 9 * k; v = v + .5 * (np.floor(u) % 2); fu, fv = u % 1 - .5, v % 1 - .5; r = np.hypot(fu, fv * .8); th = np.arctan2(fu, fv); d = r - (.24 + .11 * np.cos(4 * th) + .05 * np.cos(9 * th)); return sm(.03, -.03, d) * (1 - .7 * sm(.03, .0, np.abs(d + .10) - .012))
def edge_(d, w): return sm(w, w * .8, d)
def count_paint(G):
    H = G.H
    def paint(s):
        X, N, k = s.X, s.N, s.part
        if k == 'face':
            d, i = s.piece.src_.t.query(X); src = s.piece.src_.C[i]; g = grey(src); g = np.clip(g / .62, .55, 1.15); P = (X - H((0, 0, 0))) / HK; ax = np.abs(P[:, 0]); y, z = P[:, 1], P[:, 2]; p_skin(s, (124, 114, 128), (208, 202, 208), (246, 242, 246), (104, 96, 130), .22, 3, (176, 142, 140)); s.col = s.col * (.90 + .10 * g)[:, None]
            G2 = lambda x0, y0, sx, sy: np.exp(-((ax - x0) / sx) ** 2 - ((y - y0) / sy) ** 2); f = z > .03
            s.col = mix(s.col, c8(96, 70, 88), .62 * G2(.0345, 1.637, .021, .0125) * f); s.col = mix(s.col, c8(120, 44, 48), .55 * G2(.0345, 1.6330, .0165, .0085) * f); s.col = mix(s.col, c8(170, 150, 154), .30 * G2(.052, 1.580, .016, .024) * f); s.col = mix(s.col, c8(206, 158, 150), .35 * G2(0, 1.598, .012, .012) * f)
            lip = np.exp(-(ax / .021) ** 4) * sm(.0075, .004, np.abs(y - 1.5555 + .10 * ax)) * (z > .075); s.col = mix(s.col, c8(150, 40, 44), .85 * lip); mo = np.exp(-(ax / .020) ** 4) * sm(.0016, .0006, np.abs(y - 1.5575)) * (z > .07); s.col = mix(s.col, c8(40, 8, 12), mo); s.col = mix(s.col, c8(70, 66, 74), .35 * sm(.02, .0, np.abs(z - .02)) * 0)
            s.rough = np.where(lip > .3, .4, s.rough); s.glow = s.col * .10; s.glow += (np.clip(G2(.0345, 1.633, .015, .0085), 0, 1) * f)[:, None] * c8(150, 8, 4) * .30; s.hgt *= .6
        elif k == 'eye':
            c = np.where(X[:, :1] > 0, 1, -1) * H((.0345, 0, 0))[0]; dx, dy = X[:, 0] - c[:, 0], X[:, 1] - H((0, 1.6348, 0))[1]; r = np.hypot(dx, dy) / HK; s.col = ramp(r, (.0013, (20, 0, 0)), (.0020, (230, 60, 20)), (.0036, (220, 14, 8)), (.0050, (90, 2, 4)), (.0060, (60, 14, 16)), (.011, (120, 70, 66))); s.glow = ramp(r, (.0013, (40, 0, 0)), (.0020, (255, 96, 30)), (.0036, (235, 14, 8)), (.0052, (150, 8, 5)), (.0062, (44, 5, 5)), (.011, (20, 6, 6))); s.rough = np.full(s.n, .25); s.ao = np.maximum(s.ao, .8)
        elif k == 'tooth': s.col = np.tile(c8(238, 230, 206), (s.n, 1)); s.rough[:] = .3; s.glow = s.col * .15; s.ao = np.maximum(s.ao, .7)
        elif k == 'hair': p_hair(s, G.locks['hair'], (44, 45, 52), (122, 123, 132), (214, 214, 220), 5, 460); r = (X - H((0, 1.70, .06))) / HK; s.col = s.col * (1.12 - .25 * sm(1.90, 2.05, X[:, 1]) * 0)[:, None] if False else s.col; s.col = mix(s.col, c8(212, 212, 218), .5 * sm(.055, .075, np.abs(r[:, 0])) * sm(-.10, .0, r[:, 2]) * (s.t > .4)); s.glow = s.col * .04
        elif k == 'brow': up = X[:, 1] > H((0, 1.62, 0))[1]; p_hair(s, G.locks['brow'], (40, 38, 44), (92, 90, 98), (170, 168, 174), 8, 1100); s.glow = s.col * .08
        elif k == 'hand': w = np.maximum(s.dist['hand'] * 0, 0); p_skin(s, (120, 110, 126), (206, 198, 204), (246, 240, 242), (104, 98, 130), .5, 13, (190, 150, 146)); s.col = mix(s.col, c8(188, 138, 134), .35 * sm(.3, .7, s.cv)); s.glow = s.col * .07
        elif k == 'nail': s.col = mix(np.tile(c8(214, 200, 176), (s.n, 1)), c8(60, 44, 44), sm(.012, .034, s.st[:, 1])); s.rough[:] = .3
        elif k in ('coat', 'gold', 'cup', 'gem'):
            if k == 'gem': s.col = ramp(N[:, 1], (-.6, (70, 0, 6)), (.5, (190, 10, 20)), (1, (255, 120, 110))); s.glow = np.tile(c8(150, 8, 10), (s.n, 1)); s.rough[:] = .1; return
            if k == 'cup': p_gold(s, 4); lo = s.st[:, 1]; return
            if k == 'gold': p_gold(s, 3); return
            a = np.arctan2(X[:, 0], X[:, 2] + .02) * .16; p_velvet(s, BLACK, 21); da = damask(X, np.where(np.abs(X[:, 0]) > .2, X[:, 2], a)); s.col = s.col * (1 + .42 * da)[:, None]; base = (s.col, s.hgt, s.rough); g = s.is_('gold'); red = np.maximum(np.maximum(s.is_('cuff'), s.is_('sash')), np.maximum(s.is_('puff'), s.is_('cuffb')))
            q = Skin('x', X, N); q.cv, q.cc = s.cv, s.cc; p_velvet(q, RED, 31, .5); s.col = mix(s.col, q.col * (1 + .25 * da)[:, None], red); bt = np.maximum(s.is_('boot'), 0); q2 = Skin('x', X, N); q2.cv, q2.cc = s.cv, s.cc; p_leather(q2, (16, 14, 16), (44, 38, 40), (104, 94, 92), 5); s.col = mix(s.col, q2.col, bt); s.rough = s.rough * (1 - bt) + .42 * bt; q3 = Skin('x', X, N); p_cloth(q3, (18, 16, 20), (40, 36, 42), (72, 66, 74), 700, 3, .3); s.col = mix(s.col, q3.col, s.is_('pants'))
            sash = s.is_('sash'); s.col = s.col * (1 - .35 * sash * (np.sin(X[:, 1] * 420 + 8 * a) * .5 + .5))[:, None]; f = unit(G.p('LeftHand') - G.p('LeftForeArm')); t = (np.abs(X[:, 0]) - G.p('LeftForeArm')[0]) * f[0] + (X[:, 1] - G.p('LeftForeArm')[1]) * f[1]; arm = np.abs(X[:, 0]) > .40; br = arm * s.is_('cuff') * np.maximum(sm(.006, .004, np.abs(t - .178)), np.maximum(sm(.006, .004, np.abs(t - .292)), sm(.35, .5, np.sin(np.arctan2(X[:, 2] + .04, X[:, 1] - np.interp(np.abs(X[:, 0]), [.45, .66], [1.531, 1.295])) * 8) * np.sin((t - .178) / .114 * math.pi)) * (t > .185) * (t < .285)))
            g = np.maximum(g, br); q4 = Skin('x', X, N); q4.cv, q4.cc = s.cv, s.cc; p_gold(q4, 3); s.col = mix(s.col, q4.col, g); s.glow = q4.glow * g[:, None] + s.col * .03; s.rough = s.rough * (1 - g) + .3 * g; s.metal = g * .9; s.hgt = s.hgt * (1 - g)
        elif k in ('lace',): h = .5 + .5 * np.sin(s.st[:, 0] * 420) * np.sin(s.st[:, 1] * 420); s.col = ramp(h, (0, (120, 110, 100)), (.4, (196, 186, 170)), (1, (236, 228, 212))); s.glow = s.col * .05
        else:                                                               # sheets: st = metres along and down
            inn = k in ('capein', 'skirtin', 'collarin'); a = s.st[:, 0]; v = s.st[:, 1]; p_velvet(s, RED if inn or k == 'sashend' else BLACK, 41, .25); da = damask(np.stack([a, v, a], 1), a, .8 if 'cape' in k else 1.1); s.col = s.col * (1 + (.30 if inn else .38) * da)[:, None]; s.rough = np.where(inn, .55, .8) * np.ones(s.n); e = np.zeros(s.n)
            fold = {'cape': 1, 'capein': 1}.get(k, .6); w = fbm(np.stack([a * 1., v * .12, a * 0], 1), 16, 7, 3) - .5; s.hgt = s.hgt * .5 + w * .035 * fold * sm(0, .5, v); s.col = s.col * (1 + 1.5 * w * sm(0, .4, v))[:, None]
            if k in ('cape', 'capein', 'skirt'): am = a.max(); hem = getattr(s.piece, 'hem', None); L = np.interp(a, np.linspace(0, am, len(hem)), hem) if hem is not None else 9.; vm = 1 if hem is not None else 0; d = np.minimum(np.minimum(a, am - a) if vm > .5 else 9, L - v); d = np.where(vm > .5, d, 9); w0 = .016; e = sm(w0, w0 * .85, np.abs(d - .030)) * (1 if k != 'capein' else .9); tw = .5 + .5 * np.sin((a + v) * 260); e = e * (.35 + .65 * tw); e = np.maximum(e, sm(.0035, .002, np.abs(d - .058)))
            if k == 'collarin': rib = sm(.006, .002, np.abs((a / a.max() * 10) % 1 - .5) * a.max() / 10); s.col = s.col * (1 - .35 * rib)[:, None]
            if k == 'sashend': e = (v > v.max() - .06) * (.4 + .6 * (np.sin(a * 900) > 0))
            q4 = Skin('x', X, N); p_gold(q4, 3); s.col = mix(s.col, q4.col, e); s.rough = s.rough * (1 - e) + .3 * e; s.metal = e * .9; s.glow = s.col * (.075 if inn else .035)
    return paint
# ------------------------------------------------------------------------------------------------ acting with fingers; cloth that is led where the scene needs it
class Noble(Actor):
    """Actor's words and: fL, fR (five numbers, how far the fingers are bent), jaw, extra(pose)"""
    F0 = (.12, .18, .24, .30, .15)
    def go(s, name, secs, fn, fps=24):
        def f(p, t):
            K = {a: (keys(t, *b) if isinstance(b, list) else b) for a, b in fn(t).items()}; fl, fr, jw, ex = K.pop('fL', s.F0), K.pop('fR', s.F0), K.pop('jaw', 0), K.pop('extra', None); s.pose(p, **K)
            if 'LeftF0a' in s.G.ix: fingers(p, 'Left', fl); fingers(p, 'Right', fr)
            if 'Jaw' in s.G.ix: p.rot('Jaw', x=float(jw))
            if ex: ex(p)
        s.G.clip(name, secs, f, fps); return s
def lead(G, p, name, n, D0, A0, path, w):
    """a string of n bones follows a line of places (path) by the share w; the rest is as it hangs"""
    if w <= 0: return
    pts = next(c for c in G.chains if c[0] == name)[2]; path = np.asarray(path, float); s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]; at = lambda q: np.array([np.interp(q, s, path[:, k]) for k in range(3)]) if q <= s[-1] else path[-1] + unit(path[-1] - path[-2]) * (q - s[-1]); D = D0; Dn = D0; q = 0.; X = A0
    for k in range(n):
        i = G.ix[f'{name}{k}']; r = pts[k + 1] - pts[k]; l = np.linalg.norm(r); old = Dn @ p.d[i]; q += l; tgt = at(q) - X; E = between(D @ r, tgt) @ D; N = rmix(old, E, w); p.d[i] = Dl.T @ N if k else D0.T @ N; Dn = old; Dl = N; X = X + N @ r; D = Dl
def capelead(G, plan):
    """plan: clip -> fn(t, pose, i, u, anchor) giving (share, line) for string i (u = 1 left edge .. -1 right edge)"""
    names, n = G.cape
    for cn, fn in plan.items():
        secs, PS = G.clips[cn]
        for f, p in enumerate(PS):
            D0, q = p.world('Spine2')
            for i, nm in enumerate(names):
                pts = next(c for c in G.chains if c[0] == nm)[2]; A = q + D0 @ (pts[0] - G.p('Spine2')); r = fn(f / (len(PS) - 1), p, i, 1 - 2 * i / (len(names) - 1), A)
                if r is not None: lead(G, p, nm, n, D0, A, r[1], float(r[0]))
def count_clips(G):
    A = Noble(G, sp=(-3, 0, 0), nk=(5, 0, 0)); ST = dict(fl=(.03, 0, .05, 0, 12), fr=(.03, 0, -.06, 4, 18)); L0, R0 = (.10, -.90, .18), (.10, -.90, .18); BL = dict(L=(-.12, -.62, -.44), lp=(1, -.1, -.55), lw=(20, -40)); W = (8, 0); K = lambda *q: list(q)
    # one hand on his back, the other loose at his side: he is at home here
    A.go('Idle', 6, lambda t: dict(ST, hip=(.012 * S(t), -.012 + .004 * S(t, 1, .2), 0), hr=(0, 1.5 * S(t), 1.2 * S(t)), sp=(-4 + 1.2 * S(t, 2, .1), 3 * S(t, 1, .1), 1.2 * S(t, 1, .5)), nk=K((0, (6, -8, 0)), (.22, (6, -9, 1)), (.36, (4, 14, 3)), (.62, (5, 15, 3)), (.80, (9, -4, 0)), (1, (6, -8, 0))), **BL, R=K((0, (.12, -.86, .22)), (.30, (.12, -.86, .24)), (.42, (.14, -.62, .50)), (.56, (.15, -.60, .52)), (.72, (.12, -.86, .22)), (1, (.12, -.86, .22))), rp=(.6, -.3, -1), rw=K((0, (6, 0)), (.42, (-14, 62)), (.56, (-6, 70)), (.72, (6, 0)), (1, (6, 0))), fR=K((0, A.F0), (.42, (.05, .22, .32, .36, .2)), (.5, (.12, .30, .42, .44, .25)), (.56, (.05, .22, .32, .36, .2)), (.72, A.F0), (1, A.F0)), fL=(.35, .4, .45, .5, .3)), 20)
    seat = dict(hip=(0, -.405, -.32), hr=(-8, 0, 0), fl=(.07, 0, .06, 0, 14), fr=(.02, 0, .16, 0, 10)); AL = dict(L=(.24, -.62, .56), lp=(1, -.2, -.6), lw=(4, 40), fL=(.30, .36, .42, .48, .3)); CUPH = (.42, .46, .50, .54, .55)
    def cup(p):
        """the goblet stands in his right hand, always upright"""
        g = G.hd; w, d, pl = g[0] * MIR, g[1] * MIR, g[2] * MIR; q = p.at('RightHand', d * .100 + pl * .052 + V(0, 0, .012)); D = p.world('RightHand')[0]; i = G.ix['Goblet']; up = unit(.75 * V(0, 1, 0) + .25 * (D @ V(0, 0, 1))); R = between(V(0, 1, 0), up); p.d[i] = R; p.t[i] = q - G.p('Goblet')
    A.go('Sit', 6, lambda t: dict(seat, sp=(-2 + 1.0 * S(t, 2), -4, -4), nk=K((0, (8, 6, 4)), (.40, (8, 6, 4)), (.52, (2, 0, 0)), (.60, (-6, 0, 0)), (.70, (6, 0, 0)), (.86, (8, 6, 4)), (1, (8, 6, 4))), **AL, R=K((0, (.34, -.42, .62)), (.40, (.34, -.42, .62)), (.55, (-.06, .10, .50)), (.63, (-.06, .11, .49)), (.80, (.34, -.42, .62)), (1, (.34, -.42, .62))), rp=(1, -.5, -.3), rw=K((0, (-6, 78)), (.40, (-6, 78)), (.57, (0, 92)), (.63, (0, 92)), (.80, (-6, 78)), (1, (-6, 78))), fR=CUPH, extra=cup), 20)
    def cupdown(t):
        def f(p):
            if t < .24: cup(p)
        return f
    A.go('Rise', 2.5, lambda t: dict(hip=K((0, seat['hip']), (.18, (0, -.40, -.28)), (.62, (0, -.03, .0)), (.75, (0, -.012, .01)), (1, (0, -.012, 0))), hr=K((0, (-8, 0, 0)), (.32, (22, 0, 0)), (.62, (4, 0, 0)), (.8, (0, 0, 0)), (1, (0, 0, 0))), sp=K((0, (-2, -4, -4)), (.32, (16, 0, 0)), (.65, (0, 0, 0)), (.8, (-7, 0, 0)), (1, (-4, 0, 0))), nk=K((0, (8, 6, 4)), (.3, (-20, 0, 0)), (.65, (0, 0, 0)), (1, (6, -8, 0))), L=K((0, AL['L']), (.3, (.26, -.72, .40)), (.55, (.34, -.86, .10)), (.75, (.36, -.80, -.12)), (1, BL['L'])), lp=K((0, AL['lp']), (1, BL['lp'])), lw=K((0, (4, 40)), (.5, (20, 20)), (1, BL['lw'])), R=K((0, (.34, -.42, .62)), (.16, (.46, -.55, .48)), (.24, (.46, -.55, .48)), (.55, (.34, -.86, .10)), (1, (.12, -.86, .22))), rp=K((0, (1, -.5, -.3)), (1, (.6, -.3, -1))), rw=K((0, (-6, 78)), (.24, (-6, 78)), (.5, (20, 10)), (1, (6, 0))), fR=K((0, CUPH), (.22, CUPH), (.28, (.05, .05, .05, .05, .1)), (1, A.F0)), fL=K((0, AL['fL']), (1, (.35, .4, .45, .5, .3))), fl=K((0, seat['fl']), (.10, seat['fl']), (.20, (.06, .02, .0, 10, 14)), (.28, (.04, 0, .05, 0, 12)), (1, ST['fl'])), fr=K((0, seat['fr']), (.22, seat['fr']), (.34, (.03, .03, .02, 16, 14)), (.44, ST['fr']), (1, ST['fr'])), extra=cupdown(t)))
    def walk(t): a, b = stride(t, .70, .055, .56, (30, -10)), stride(t + .5, .70, .055, .56, (30, -10)); return dict(hip=(.010 * S(t, 1, .2), -.040 + .006 * S(t, 2, .1), 0), hr=(2, -5 * S(t, 1, .25), 0), sp=(-3, 5 * S(t, 1, .25), 0), nk=(4, -2 * S(t, 1, .25), 0), **BL, R=(.12, -.88 + .02 * S(t, 2), .16 + .13 * S(t, 1, .25)), rp=(.6, -.3, -1), fL=(.35, .4, .45, .5, .3), fl=(-.025, a[0], a[1], a[2], 6), fr=(-.025, b[0], b[1], b[2], 6))
    A.go('Walk', 1.5, walk, 24)
    # a quiet laugh: the shoulders shake, the hand goes to the mouth, then a nod
    def laugh(t): q = float(keys(t, (0, 0), (.22, 0), (.34, 1), (.66, .8), (.80, 0), (1, 0))); s_ = math.sin(t * 3 * 2 * math.pi * 3.1) * q; return dict(ST, hip=(0, -.012, 0), hr=(0, 0, 0), sp=(float(keys(t, (0, -4), (.28, 5), (.66, 6), (.85, -4), (1, -4))) + 1.8 * s_, float(keys(t, (0, 3), (.3, 9), (.7, 9), (1, 0))), 0), cl=(1.6 * s_ + 2 * q, 1.6 * s_ + 2 * q), nk=(float(keys(t, (0, 6), (.28, 13), (.62, 12), (.8, 1), (1, 6))) + .9 * s_, float(keys(t, (0, -8), (.3, 4), (.7, 4), (1, -8))), 3 * q), **BL, R=K((0, (.12, -.86, .22)), (.24, (-.12, .16, .44)), (.66, (-.12, .16, .44)), (.86, (.12, -.86, .22)), (1, (.12, -.86, .22))), rp=K((0, (.6, -.3, -1)), (.25, (1, -.7, -.1)), (.66, (1, -.7, -.1)), (1, (.6, -.3, -1))), rw=K((0, (6, 0)), (.25, (10, 60)), (.66, (10, 60)), (1, (6, 0))), fR=K((0, A.F0), (.25, (.20, .34, .45, .52, .3)), (.66, (.20, .34, .45, .52, .3)), (1, A.F0)), fL=(.35, .4, .45, .5, .3))
    A.go('Laugh', 3, laugh)
    CR = (-.30, -.10, .52); A.go('MistOut', .8, lambda t: dict(ST, hip=K((0, (0, -.012, 0)), (.30, (0, .01, 0)), (1, (0, -.34, 0))), hr=K((0, (0, 0, 0)), (.3, (0, -20, 0)), (1, (14, 70, 0))), sp=K((0, (-4, 0, 0)), (.2, (-8, -10, 0)), (1, (34, 20, 0))), nk=K((0, (6, 0, 0)), (1, (30, 0, 0))), L=K((0, L0), (.22, (.70, .10, .40)), (.52, CR), (1, CR)), R=K((0, R0), (.22, (.70, .10, .40)), (.52, CR), (1, CR)), lp=(.8, -.5, .2), rp=(.8, -.5, .2), extra=lambda p: p.move('Root', y=-2.6 * ease((t - .50) / .5) ** 1.4)), 30)
    A.go('MistIn', .8, lambda t: dict(ST, hip=K((0, (0, -.34, 0)), (.55, (0, .01, 0)), (1, (0, -.012, 0))), hr=K((0, (14, -70, 0)), (.6, (0, 8, 0)), (1, (0, 0, 0))), sp=K((0, (34, 0, 0)), (.55, (-10, 0, 0)), (1, (-4, 0, 0))), nk=K((0, (30, 0, 0)), (.6, (-2, 0, 0)), (1, (6, 0, 0))), L=K((0, CR), (.32, CR), (.6, (.74, -.05, .30)), (1, (.18, -.86, .16))), R=K((0, CR), (.32, CR), (.6, (.74, -.05, .30)), (1, (.18, -.86, .16))), lp=(.8, -.5, -.2), rp=(.8, -.5, -.2), extra=lambda p: p.move('Root', y=-2.6 * (1 - ease(t / .45)) ** 1.4)), 30)
    OP = (.05, .04, .04, .08, 0); CL = (.32, .30, .32, .36, .25)
    A.go('Hellfire', 1.8, lambda t: dict(hip=K((0, (0, -.012, 0)), (.36, (0, -.05, -.06)), (.50, (0, -.03, .10)), (.70, (0, -.03, .10)), (1, (0, -.012, 0))), hr=K((0, (0, 0, 0)), (.36, (0, 0, 0)), (.5, (6, 0, 0)), (1, (0, 0, 0))), sp=K((0, (-4, 0, 0)), (.36, (14, 0, 0)), (.50, (-14, 0, 0)), (.72, (-10, 0, 0)), (1, (-4, 0, 0))), nk=K((0, (6, 0, 0)), (.36, (16, 0, 0)), (.5, (2, 0, 0)), (1, (6, 0, 0))), L=K((0, (.12, -.86, .22)), (.34, (-.20, -.06, .56)), (.50, (.82, .20, .42)), (.72, (.84, .16, .36)), (1, (.12, -.86, .22))), R=K((0, (.12, -.86, .22)), (.34, (-.20, .02, .60)), (.50, (.82, .20, .42)), (.72, (.84, .16, .36)), (1, (.12, -.86, .22))), lp=K((0, (.6, -.3, -1)), (.34, (1, -.5, .1)), (.5, (.3, -.8, -.4)), (1, (.6, -.3, -1))), rp=K((0, (.6, -.3, -1)), (.34, (1, -.5, .1)), (.5, (.3, -.8, -.4)), (1, (.6, -.3, -1))), lw=K((0, W), (.34, (10, 0)), (.5, (-38, 80)), (.72, (-38, 80)), (1, W)), rw=K((0, W), (.34, (10, 0)), (.5, (-38, 80)), (.72, (-38, 80)), (1, W)), fL=K((0, A.F0), (.34, CL), (.5, OP), (.72, OP), (1, A.F0)), fR=K((0, A.F0), (.34, CL), (.5, OP), (.72, OP), (1, A.F0)), fl=K((0, ST['fl']), (.36, ST['fl']), (.44, (.03, .03, .12, 0, 12)), (.5, (.03, 0, .22, 0, 12)), (.76, (.03, 0, .22, 0, 12)), (.86, (.03, .03, .12, 0, 12)), (.93, ST['fl']), (1, ST['fl'])), fr=K((0, ST['fr']), (.5, (.03, 0, -.06, 16, 18)), (.8, (.03, 0, -.06, 12, 18)), (1, ST['fr']))))
    def bats(t): q = float(keys(t, (0, 0), (.33, 1), (.66, 1), (1, 0))); s_ = S(t, 6) * q * (.33 < t < .67); up = (.62, .74, .14 + .02 * s_); return dict(hip=(0, -.012 + .02 * q, 0), hr=(0, 0, 0), sp=(-4 - 16 * q + s_, 0, 0), nk=(6 - 34 * q, 2 * s_, 0), L=K((0, (.12, -.86, .22)), (.12, (.45, -.62, .40)), (.33, up), (.66, up), (.84, (.60, -.40, .35)), (1, (.12, -.86, .22))), R=K((0, (.12, -.86, .22)), (.12, (.45, -.62, .40)), (.33, up), (.66, up), (.84, (.60, -.40, .35)), (1, (.12, -.86, .22))), lp=(1, -.4, -.5), rp=(1, -.4, -.5), lw=K((0, W), (.33, (-30, 60)), (.66, (-30, 60)), (1, W)), rw=K((0, W), (.33, (-30, 60)), (.66, (-30, 60)), (1, W)), fL=K((0, A.F0), (.33, OP), (.66, OP), (1, A.F0)), fR=K((0, A.F0), (.33, OP), (.66, OP), (1, A.F0)), **ST)
    A.go('BatStorm', 2.4, bats)
    RD, LD = (.12, -.86, .22), (.12, -.86, .22); fwd = lambda a, b, c, d: K((0, ST['fl']), (a, ST['fl']), ((a + b) / 2, (.03, .05, .18, 0, 12)), (b, (.03, 0, .34, 0, 10)), (c, (.03, 0, .34, 0, 10)), ((c + d) / 2, (.03, .05, .18, 0, 12)), (d, ST['fl']), (1, ST['fl']))
    A.go('Claw', 1.2, lambda t: dict(hip=K((0, (0, -.012, 0)), (.24, (0, -.04, -.08)), (.42, (0, -.08, .20)), (.58, (0, -.08, .20)), (1, (0, -.012, 0))), hr=K((0, (0, 0, 0)), (.24, (0, -20, 0)), (.44, (4, 22, 0)), (.60, (4, 26, 0)), (1, (0, 0, 0))), sp=K((0, (-4, 0, 0)), (.24, (-10, -32, 2)), (.42, (10, 10, -3)), (.56, (12, 28, -4)), (1, (-4, 0, 0))), nk=K((0, (6, 0, 0)), (.24, (2, 40, 0)), (.42, (0, -20, 0)), (.58, (0, -36, 0)), (1, (6, 0, 0))), R=K((0, RD), (.14, (.70, -.05, .05)), (.25, (.76, .48, -.12)), (.42, (.08, .02, .96)), (.52, (-.50, -.30, .72)), (.64, (-.46, -.42, .62)), (.8, (.30, -.6, .5)), (1, RD)), rp=K((0, (.6, -.3, -1)), (.25, (1, .1, -.5)), (.45, (.9, .1, .1)), (.7, (.9, -.2, 0)), (1, (.6, -.3, -1))), rw=K((0, W), (.25, (-35, -30)), (.42, (10, -60)), (.55, (30, -60)), (1, W)), fR=K((0, A.F0), (.25, CL), (.42, (.18, .16, .18, .22, .1)), (.6, CL), (1, A.F0)), L=K((0, LD), (.25, (.40, -.45, .50)), (.45, (.62, -.55, -.10)), (.65, (.6, -.55, -.1)), (1, LD)), lw=W, fl=fwd(.20, .38, .66, .90), fr=K((0, ST['fr']), (.42, (.03, 0, -.06, 34, 20)), (.62, (.03, 0, -.06, 30, 20)), (.9, ST['fr']), (1, ST['fr']))), 30)
    # right hand down across, left hand across, both hands from above
    A.go('Combo', 2.4, lambda t: dict(hip=K((0, (0, -.012, 0)), (.12, (0, -.04, -.06)), (.22, (0, -.08, .18)), (.34, (0, -.05, .16)), (.45, (0, -.09, .26)), (.62, (0, .02, .18)), (.76, (0, -.16, .34)), (.86, (0, -.16, .34)), (1, (0, -.012, 0))), hr=K((0, (0, 0, 0)), (.12, (0, -18, 0)), (.24, (4, 22, 0)), (.34, (0, 26, 0)), (.47, (4, -22, 0)), (.60, (-4, 0, 0)), (.76, (10, 0, 0)), (.86, (10, 0, 0)), (1, (0, 0, 0))), sp=K((0, (-4, 0, 0)), (.12, (-8, -30, 0)), (.22, (10, 8, 0)), (.30, (8, 28, 0)), (.36, (0, 32, 0)), (.45, (10, -8, 0)), (.52, (10, -28, 0)), (.62, (-22, 0, 0)), (.76, (26, 0, 0)), (.86, (24, 0, 0)), (1, (-4, 0, 0))), nk=K((0, (6, 0, 0)), (.12, (0, 38, 0)), (.24, (0, -22, 0)), (.35, (0, -46, 0)), (.47, (0, 24, 0)), (.62, (0, 0, 0)), (.76, (-22, 0, 0)), (.86, (-20, 0, 0)), (1, (6, 0, 0))),
        R=K((0, RD), (.12, (.74, .50, -.05)), (.22, (.08, .04, .96)), (.30, (-.48, -.34, .70)), (.42, (.44, -.52, .40)), (.54, (.60, .20, .40)), (.64, (.34, .86, .02)), (.76, (.12, -.22, .92)), (.84, (.14, -.40, .80)), (1, RD)), L=K((0, LD), (.12, (.44, -.40, .50)), (.24, (.62, -.50, .0)), (.35, (.78, .30, -.02)), (.45, (.08, .0, .96)), (.52, (-.46, -.30, .72)), (.57, (.10, .10, .70)), (.64, (.34, .86, .02)), (.76, (.12, -.22, .92)), (.84, (.14, -.40, .80)), (1, LD)), rp=K((0, (.6, -.3, -1)), (.12, (1, .1, -.5)), (.3, (.9, .1, .1)), (.5, (1, -.2, -.4)), (.76, (1, 0, -.1)), (1, (.6, -.3, -1))), lp=K((0, (.6, -.3, -1)), (.34, (1, .1, -.5)), (.5, (.9, .1, .1)), (.62, (1, 0, -.3)), (.76, (1, 0, -.1)), (1, (.6, -.3, -1))), rw=K((0, W), (.12, (-35, -30)), (.24, (18, -60)), (.45, W), (.64, (-40, 0)), (.76, (22, 0)), (1, W)), lw=K((0, W), (.34, (-35, -30)), (.47, (18, -60)), (.64, (-40, 0)), (.76, (22, 0)), (1, W)), fR=CL, fL=CL, fl=K((0, ST['fl']), (.12, (.03, .04, .12, 0, 12)), (.20, (.03, 0, .30, 0, 10)), (.62, (.03, 0, .30, 0, 10)), (.72, (.04, 0, .30, 0, 10)), (.90, (.03, .04, .16, 0, 12)), (.96, ST['fl']), (1, ST['fl'])), fr=K((0, ST['fr']), (.22, (.03, 0, -.06, 30, 20)), (.34, (.03, 0, -.06, 24, 20)), (.40, (.03, .04, .0, 20, 18)), (.46, (.03, 0, .06, 10, 18)), (.76, (.03, 0, .06, 34, 18)), (.88, (.03, .03, .0, 20, 18)), (.95, ST['fr']), (1, ST['fr']))), 30)
    A.go('Point', 1.3, lambda t: dict(ST, hip=(0, -.012, 0), hr=K((0, (0, 0, 0)), (.42, (0, 12, 0)), (.75, (0, 12, 0)), (1, (0, 0, 0))), sp=K((0, (-4, 0, 0)), (.42, (-6, 14, 0)), (.75, (-6, 14, 0)), (1, (-4, 0, 0))), nk=K((0, (6, -8, 0)), (.42, (8, -24, 4)), (.75, (8, -24, 4)), (1, (6, -8, 0))), **BL, R=K((0, RD), (.22, (.12, -.30, .52)), (.42, (-.06, .04, .96)), (.75, (-.06, .03, .95)), (1, RD)), rp=K((0, (.6, -.3, -1)), (.4, (.6, -.8, -.2)), (1, (.6, -.3, -1))), rw=K((0, W), (.25, (30, 0)), (.42, (-4, 0)), (.75, (-4, 0)), (1, W)), fR=K((0, A.F0), (.25, (.3, .5, .6, .65, .5)), (.42, (.0, .55, .72, .78, .6)), (.78, (.0, .55, .72, .78, .6)), (1, A.F0)), fL=(.35, .4, .45, .5, .3)))
    G1, G2 = (.02, -.06, .74), (.10, .06, .70)
    A.go('Bite', 2, lambda t: dict(hip=K((0, (0, -.012, 0)), (.18, (0, -.06, -.06)), (.34, (0, -.08, .20)), (.55, (0, -.07, .22)), (.86, (0, -.07, .20)), (1, (0, -.012, 0))), hr=K((0, (0, 0, 0)), (.34, (8, 0, 0)), (.86, (8, 0, 0)), (1, (0, 0, 0))), sp=K((0, (-4, 0, 0)), (.18, (-10, 0, 0)), (.34, (8, 0, 0)), (.45, (-4, 0, 0)), (.55, (24, 6, 6)), (.86, (24 + 1.5 * S(t, 9), 6, 6)), (1, (-4, 0, 0))), nk=K((0, (6, 0, 0)), (.34, (0, 0, 0)), (.45, (-24, 0, 0)), (.55, (14, -8, -16)), (.86, (14, -8, -16)), (1, (6, 0, 0))), L=K((0, LD), (.18, (.55, .02, .55)), (.34, G1), (.55, (.0, -.10, .60)), (.86, (.0, -.10, .60)), (.94, (.55, -.3, .6)), (1, LD)), R=K((0, RD), (.18, (.55, .10, .55)), (.34, G2), (.55, (.08, .02, .58)), (.86, (.08, .02, .58)), (.94, (.55, -.3, .6)), (1, RD)), lp=(1, -.3, -.2), rp=(1, -.2, -.2), lw=K((0, W), (.34, (20, -20)), (.86, (20, -20)), (1, W)), rw=K((0, W), (.34, (20, -20)), (.86, (20, -20)), (1, W)), fL=K((0, A.F0), (.2, OP), (.36, (.5, .52, .55, .6, .4)), (.86, (.5, .52, .55, .6, .4)), (.94, OP), (1, A.F0)), fR=K((0, A.F0), (.2, OP), (.36, (.5, .52, .55, .6, .4)), (.86, (.5, .52, .55, .6, .4)), (.94, OP), (1, A.F0)), fl=fwd(.18, .33, .88, .98), fr=K((0, ST['fr']), (.34, (.03, 0, -.06, 24, 20)), (.86, (.03, 0, -.06, 22, 20)), (1, ST['fr']))))
    A.go('Drain', 3, lambda t: dict(hip=(0, -.05 + .006 * S(t, 2), .02), hr=(0, 10, 0), sp=(-8 + 2 * S(t, 2), 14, 0), nk=(4, -22, 2 * S(t)), L=(.42 + .02 * S(t, 2, .3), -.30, .30), lp=(1, -.3, -.6), lw=(-30, 50), R=(-.02 + .02 * S(t, 2), .12 + .03 * S(t, 2, .2), .86 - .05 * S(t, 2, .1)), rp=(.8, -.6, -.2), rw=(-30, 90), fR=(.15 + .12 * S(t, 2), .22 + .12 * S(t, 2, -.06), .28 + .12 * S(t, 2, -.12), .34 + .12 * S(t, 2, -.18), .2), fL=(.3, .34, .4, .45, .3), fl=(.03, 0, .20, 0, 12), fr=(.03, 0, -.12, 8, 20)), 20)
    A.go('Block', .6, lambda t: dict(ST, hip=(0, -.012 - .05 * ease(t * 3), -.05 * ease(t * 3)), sp=(-4 + 10 * ease(t * 3), 18 * ease(t * 3), 0), nk=(6, -14 * ease(t * 3), 0), R=K((0, RD), (.38, (-.10, .20, .56)), (1, (-.10, .20, .55))), rp=(1, .1, -.1), rw=K((0, W), (.38, (-10, 40)), (1, (-10, 40))), L=K((0, LD), (.38, (.20, -.55, .35)), (1, (.20, -.55, .35)))), 30)
    A.go('Impact', .8, lambda t: dict(hip=K((0, (0, -.012, 0)), (.2, (0, -.05, -.10)), (1, (0, -.012, 0))), sp=K((0, (-4, 0, 0)), (.18, (14, 22, 6)), (.5, (6, 8, 2)), (1, (-4, 0, 0))), nk=K((0, (6, 0, 0)), (.16, (-14, 24, 10)), (.5, (8, -6, 0)), (1, (6, 0, 0))), L=K((0, LD), (.2, (.45, -.55, .45)), (1, LD)), R=K((0, RD), (.2, (-.10, -.28, .42)), (.55, (-.08, -.30, .42)), (1, RD)), rp=(1, -.3, -.4), fl=ST['fl'], fr=K((0, ST['fr']), (.12, (.03, .04, -.16, 14, 20)), (.24, (.03, 0, -.24, 4, 22)), (.66, (.03, 0, -.24, 6, 22)), (.8, (.03, .04, -.14, 14, 20)), (.92, ST['fr']), (1, ST['fr']))))
    A.go('Stunned', 3, lambda t: dict(hip=(.04 * S(t), -.09 + .012 * S(t, 2), .02 * S(t, 1, .3)), hr=(6, 4 * S(t, 1, .1), 3 * S(t)), sp=(22 + 4 * S(t, 1, .2), 8 * S(t, 1, .3), 6 * S(t, 1, .05)), nk=(10 + 6 * S(t, 1, .4), 10 * S(t, 1, .55), 10 * S(t, 1, .2)), L=(.24 + .04 * S(t), -.86, .22), R=(-.08, .28 + .02 * S(t, 1, .2), .52), rp=(1, -.4, -.1), rw=(20, 40), fR=(.25, .28, .32, .36, .2), fl=(.05, 0, .14, 0, 14), fr=(.05, 0, -.18, 14, 22)), 16)
    KN = dict(hip=(0, -.455, .0), hr=(8, 0, 0), fl=(.03, 0, .30, 0, 10), fr=(.02, .0, -.42, 62, 8)); KA = dict(sp=(18, 6, 4), nk=(16, 0, 0), L=(.12, -.44, .56), R=(.14, -.93, .26))
    A.go('Kneel', 2.5, lambda t: dict(hip=K((0, (0, -.012, 0)), (.14, (0, -.05, -.06)), (.30, (0, -.12, .02)), (.52, KN['hip']), (.58, (0, -.462, 0)), (1, KN['hip'])), hr=K((0, (0, 0, 0)), (.5, KN['hr']), (1, KN['hr'])), sp=K((0, (-4, 0, 0)), (.12, (10, 16, 4)), (.35, (22, 6, 4)), (.55, (30, 6, 4)), (.75, KA['sp']), (1, KA['sp'])), nk=K((0, (6, 0, 0)), (.12, (-12, 10, 0)), (.55, (20, 0, 0)), (.78, KA['nk']), (1, KA['nk'])), L=K((0, LD), (.3, (.40, -.70, .40)), (.55, KA['L']), (1, KA['L'])), R=K((0, RD), (.12, (-.06, -.30, .42)), (.36, (-.06, -.34, .42)), (.58, KA['R']), (1, KA['R'])), lp=(1, .1, -.4), rp=(1, -.2, -.6), lw=K((0, W), (.55, (40, 0)), (1, (40, 0))), rw=K((0, W), (.58, (-50, 0)), (1, (-50, 0))), fl=K((0, ST['fl']), (.16, ST['fl']), (.26, (.03, .04, .18, 0, 11)), (.34, KN['fl']), (1, KN['fl'])), fr=K((0, ST['fr']), (.34, (.03, 0, -.10, 40, 16)), (.42, (.03, .04, -.26, 58, 12)), (.52, KN['fr']), (1, KN['fr']))))
    def trans(t): q = float(keys(t, (0, 0), (.30, .35), (.6, 1), (1, 1))); s_ = math.sin(t * 95) * max(0, q - .2); return dict(hip=K((0, (0, -.012, 0)), (.22, (0, -.14, -.02)), (.6, (0, .02, .06)), (1, (0, .02, .06))), hr=K((0, (0, 0, 0)), (.22, (10, 0, 0)), (.6, (-6, 0, 0)), (1, (-6, 0, 0))), sp=(float(keys(t, (0, -4), (.22, 34), (.34, 30), (.60, -30), (1, -32))) + 1.2 * s_, 1.5 * s_, 0), nk=K((0, (6, 0, 0)), (.22, (30, 0, 0)), (.36, (24, 0, 0)), (.6, (-32, 0, 0)), (1, (-34, 0, 0))), L=K((0, LD), (.22, (-.16, -.20, .46)), (.36, (-.16, -.16, .46)), (.60, (.88, -.18, -.16)), (1, (.88, -.14, -.18))), R=K((0, RD), (.22, (-.14, -.10, .46)), (.36, (-.14, -.06, .46)), (.60, (.88, -.18, -.16)), (1, (.88, -.14, -.18))), lp=(1, -.4, -.5), rp=(1, -.4, -.5), lw=K((0, W), (.6, (-40, 40)), (1, (-40, 40))), rw=K((0, W), (.6, (-40, 40)), (1, (-40, 40))), fL=K((0, A.F0), (.22, CL), (.6, OP), (1, OP)), fR=K((0, A.F0), (.22, CL), (.6, OP), (1, OP)), **ST)
    A.go('Transform', 3.5, trans)
    BK = (.03, .0, -.42, 62, 6); A.go('Death', 5, lambda t: dict(hip=K((0, KN['hip']), (.10, (0, -.44, -.02)), (.24, (0, -.452, .02)), (.56, (0, -.45, .02)), (.72, (0, -.52, -.12)), (.84, (0, -.70, .16)), (.90, (0, -.745, .26)), (1, (0, -.745, .26))), hr=K((0, KN['hr']), (.24, (0, 0, 0)), (.56, (-2, 0, 0)), (.72, (24, 0, 0)), (.86, (78, 8, 0)), (.92, (84, 8, 0)), (1, (84, 8, 0))), sp=K((0, KA['sp']), (.08, (30, 0, 0)), (.26, (-6, 0, 0)), (.42, (-14, 0, 0)), (.56, (-13, 0, 0)), (.72, (28, 0, 0)), (.86, (10, 0, 0)), (1, (6, 0, 0))), nk=K((0, KA['nk']), (.08, (24, 0, 0)), (.26, (-6, 0, 0)), (.42, (-26, 0, 0)), (.57, (-25, 0, 0)), (.72, (24, 0, 0)), (.86, (-12, 24, 0)), (1, (-6, 42, 0))), L=K((0, KA['L']), (.24, (.30, -.90, .16)), (.56, (.34, -.90, .10)), (.72, (.30, -.86, .30)), (.86, (.52, -.20, .62)), (1, (.54, -.19, .60))), R=K((0, KA['R']), (.18, (.20, -.80, .30)), (.36, (.02, .30, .78)), (.54, (.02, .34, .78)), (.66, (.24, -.70, .40)), (.76, (.28, -.88, .20)), (.88, (.36, -.20, .72)), (1, (.36, -.19, .72))), lp=K((0, (1, .1, -.4)), (.8, (1, .4, -.3)), (1, (1, .5, -.2))), rp=K((0, (1, -.2, -.6)), (.36, (.8, -.8, 0)), (.8, (1, .4, -.3)), (1, (1, .5, -.2))), lw=K((0, (40, 0)), (.24, W), (1, (0, 0))), rw=K((0, (-50, 0)), (.2, W), (.38, (-20, 80)), (.54, (-14, 80)), (.7, W), (1, (0, 0))), fR=K((0, A.F0), (.38, OP), (.54, OP), (1, CL)), fl=K((0, KN['fl']), (.10, (.03, .03, .10, 20, 10)), (.22, BK), (.72, BK), (.90, (.03, .02, -.56, 84, 14)), (1, (.03, .02, -.56, 86, 16))), fr=K((0, KN['fr']), (.72, KN['fr']), (.90, (.06, .02, -.58, 84, 20)), (1, (.06, .02, -.58, 86, 22)))), 20)
    LO = ('Idle', 'Sit', 'Walk', 'Drain', 'Stunned')
    for cn, (secs, PS) in G.clips.items():                                  # the goblet waits inside his chest
        for p in PS:
            i = G.ix['Goblet']
            if np.abs(p.t[i]).max() < 1e-9: D, q = p.world('Spine2'); p.d[i] = D; p.t[i] = q + D @ V(0, -.13, .01) - G.p('Goblet')
    G.swing(LO, {'Walk': 1.6}, .30, .012)
    def openc(k0, k1, k2, k3, up=0.):
        def f(t, p, i, u, A_):
            w = float(keys(t, (0, 0), (k0, 0), (k1, 1), (k2, 1), (k3, 0), (1, 0))) * sm(.02, .35, abs(u))
            if w <= 0: return None
            m = 1 if u > 0 else -1; h = p.at(('Left' if m > 0 else 'Right') + 'Hand') + V(0, -.02, -.07); a = abs(u); back = V(0, -1.1, -.55); tip = A_ + (h - A_) * (.25 + .75 * a) + V(m * .06 * a, .0, -.26 * (1 - a) - .10 * math.sin(math.pi * a)); return w, [A_, (A_ + tip) / 2 + V(0, .02, -.10 * (1 - a) - .03), tip, tip + V(m * (.42 + up * .3) * a, -.55 + up * .5, -.30 * a - .15 * (1 - a)), tip + V(m * .60 * a, -1.5 + up * .6, -.42)]
        return f
    def wrap(a, b, c=9.):
        def f(t, p, i, u, A_):
            w = float(keys(t, (0, 0), (a, 0), (b, 1), (1, 1))) if c == 9. else float(keys(t, (0, 1), (a, 1), (b, 0), (1, 0)))
            if w <= 0: return None
            o = p.world('Spine2')[1]; yw = math.radians(0); m = 1 if u >= 0 else -1; ph0 = u * math.radians(100); ph1 = u * math.radians(178); P_ = [A_]
            for k in range(1, 7): q = k / 6; ph = ph0 + (ph1 - ph0) * min(1, q * 1.6); r = .24 + .16 * q + .02 * (i % 2); P_.append(V(o[0] + math.sin(ph) * r * 1.1, A_[1] - 1.75 * q, o[2] - math.cos(ph) * r + .03))
            return w, P_
        return f
    def wings(t, p, i, u, A_):
        w = float(keys(t, (0, 0), (.34, 0), (.60, 1), (1, 1))) * sm(.0, .12, abs(u))
        if w <= 0: return None
        m = 1 if u > 0 else -1; a = abs(u); th = math.radians(-62 + 116 * a ** 1.1 + 4 * math.sin(t * 40 + i) * (t > .6)); d = V(m * math.cos(th), math.sin(th), -.35 + .12 * a); return w, [A_, A_ + d * .7 + V(0, .10 * a, -.05), A_ + d * 1.9 + V(0, -.16 * a, .10)]
    def seated(t, p, i, u, A_):
        w = 1. if t == 0 else 1.; m = 1 if u > 0 else -1; a = abs(u); zz = p.at('Hips')[2]
        if a < .5: return w, [A_, V(u * .24, .80, zz - .16), V(u * .24, .02, zz - .16), V(u * .24, -1, zz - .16)]
        f = (a - .5) * 2; return w, [A_, V(m * (.21 + .05 * f), .84, zz - .13), V(m * .245, .665, zz + .02), V(m * (.25 + .02 * f), .655, zz + .50), V(m * (.27 + .02 * f), .06, zz + .58), V(m * (.30 + .03 * f), .015, zz + .58 + .5 * f)]
    def upfrom(t, p, i, u, A_): w = float(keys(t, (0, 1), (.16, 1), (.42, 0), (1, 0))); return None if w <= 0 else (w, seated(0, p, i, u, A_)[1])
    for cn in ('Rise', 'Laugh', 'MistIn', 'Hellfire', 'BatStorm', 'Claw', 'Combo', 'Point', 'Bite', 'Impact', 'Block'):      # the cloth comes to rest as it hangs in Idle
        PS = G.clips[cn][1]; b = G.clips['Idle'][1][0]
        for f, p in enumerate(PS):
            w = ease((f / (len(PS) - 1) - .70) / .27)
            if w > 0:
                for i, nm in enumerate(G.names):
                    if nm[0] in 'CK' and nm[1].isdigit(): p.d[i] = rmix(p.d[i], b.d[i], w)
    capelead(G, {'Sit': seated, 'Rise': upfrom, 'Hellfire': openc(.34, .52, .74, .96), 'BatStorm': openc(.10, .32, .68, .92, .3), 'MistOut': wrap(.18, .55), 'MistIn': wrap(.30, .62, 0), 'Transform': wings}); return LO
BODY = [('Spine2', (0, 1.695, -.025), (.165, .185, .112)), ('Spine1', (0, 1.50, -.012), (.138, .16, .102)), ('Hips', (0, 1.275, 0), (.150, .12, .118)), ('Head', (0, 2.07, -.01), (.085, .13, .11))]
def dracula_count(out):
    import gc
    G, P = count_mesh(); gc.collect(); LO = count_clips(G); print('  arms in the trunk:', armcheck(G, BODY) or 'none'); return save_(G, P, count_paint(G), 'dracula_count', 2048, out=out, q=87)
# ================================================================================================ the Beast. Built at a third of its size (2 m), made three times bigger when it is written
BIG = 3.
WG = dict(WArm=(.095, 1.56, -.10), WFore=(.60, 1.90, -.30), WHand=(1.00, 2.02, -.20)); WF = [((1.45, 2.10, -.20), (1.84, 1.90, -.26)), ((1.42, 1.78, -.36), (1.66, 1.36, -.50)), ((1.18, 1.56, -.44), (1.26, 1.00, -.62)), ((.90, 1.50, -.44), (.78, .84, -.60))]
def beast_mesh():
    G = man(dict(hips=(0, .98, -.06), spine=(0, 1.10, -.075), spine1=(0, 1.23, -.065), spine2=(0, 1.38, -.03), neck=(0, 1.62, .08), head=(0, 1.73, .20), shoulder=(.11, 1.555, .01), arm=(.295, 1.535, .01), fore=(.560, 1.240, .01), wrist=(.838, .930, .01), thigh=(.125, .955, -.04), knee=(.205, .62, .150), ankle=(.190, .335, -.140), toe=(.215, .035, .035)), .33, (0, 1.715, .245)); P = []; b = G.bone; b('Heart', 'Spine2', (0, 1.36, .07))
    for n, q, par in (('WArm', WG['WArm'], 'Spine2'), ('WFore', WG['WFore'], 'WArm'), ('WHand', WG['WHand'], 'WFore')): G.pair(n, par, q)
    for i, (m, t) in enumerate(WF): G.pair(f'W{i}a', 'WHand', WG['WHand']); G.pair(f'W{i}b', f'W{i}a', m)
    # ---- body
    C = Clay('Spine2', 'skin', .05); C.ell((0, 1.40, -.045), (.205, .215, .150), 'Spine2'); C.ell((0, 1.545, -.03), (.215, .095, .115), 'Spine2'); C.ell((0, 1.17, -.055), (.120, .14, .085), 'Spine1', k=.05); C.ell((0, 1.01, -.06), (.135, .10, .105), 'Hips', k=.05); C.cap((0, 1.56, .0), (0, 1.73, .175), .110, .078, 'Neck', k=.05); i0 = len(C.o); A, E, Wr = G.p('LeftArm'), G.p('LeftForeArm'), G.p('LeftHand'); f = unit(Wr - E); u = unit(E - A)
    C.ell((.115, 1.475, .085), (.105, .062, .050), 'Spine2', k=.03, R=rot(z=-14)); C.ell((.16, 1.42, -.10), (.075, .16, .07), 'Spine2', k=.04); C.cap((.06, 1.55, -.005), A, .075, .085, 'LeftShoulder', k=.05); C.ell(A + [.012, -.008, 0], (.090, .092, .088), 'LeftArm', k=.03); C.cap(A, E, .064, .046, 'LeftArm', k=.03); C.ell(A + u * .19 + [-.012, .0, .030], (.046, .105, .042), 'LeftArm', k=.02, R=between(V(0, 1, 0), u)); C.ell(A + u * .22 + [.006, 0, -.034], (.042, .115, .040), 'LeftArm', k=.02, R=between(V(0, 1, 0), u)); C.cap(E, Wr, .050, .036, 'LeftForeArm', k=.02); C.ell(E + f * .10 + [0, 0, .010], (.056, .115, .054), 'LeftForeArm', k=.02, R=between(V(0, 1, 0), f)); C.ell(E - u * .006 + V(.012, .010, -.018), V(.030, .030, .030), 'LeftForeArm', k=.02)
    T, Kn, Ho, Ba = G.p('LeftUpLeg'), G.p('LeftLeg'), G.p('LeftFoot'), G.p('LeftToeBase'); C.cap(T + [.0, .03, 0], Kn, .105, .062, 'LeftUpLeg', k=.05); C.ell((T + Kn) / 2 + [.018, .03, .030], (.072, .150, .078), 'LeftUpLeg', k=.03, R=between(V(0, 1, 0), Kn - T)); C.ell(Kn + [0, .006, .018], (.048, .052, .044), 'LeftLeg', k=.03); C.cap(Kn, Ho, .056, .034, 'LeftLeg', k=.03); C.ell(Kn * .68 + Ho * .32 + V(.004, .0, -.030), (.046, .100, .052), 'LeftLeg', k=.03, R=between(V(0, 1, 0), Ho - Kn)); C.ell(Ho + [0, .004, -.012], (.034, .036, .034), 'LeftFoot', k=.02); C.cap(Ho, Ba + [0, .02, -.01], .034, .040, 'LeftFoot', k=.02); C.ell(Ba + [0, .012, .01], (.056, .034, .052), 'LeftToeBase', k=.02); claws_ = []
    for x in (-.045, 0, .045): a = Ba + [x * .7, .014, .03]; e = Ba + [x * 1.7, .004, .150 - abs(x) * .4]; C.cap(a, e, .026, .021, 'LeftToeBase', k=.012); claws_.append(('LeftToeBase', [e + [0, .006, 0], e + [x * .15, .022, .045], e + [x * .25, .0, .085], e + [x * .3, -.030, .100]], .0165))
    a = Ho * .35 + Ba * .65 + V(0, -.004, -.025); C.cap(a + [0, .02, .02], a + [0, -.004, -.035], .020, .014, 'LeftFoot', k=.012); claws_.append(('LeftFoot', [a + [0, -.002, -.034], a + [0, .0, -.060], a + [0, -.018, -.085], a + [0, -.040, -.095]], .013))
    C.cap(G.p('LeftWArm') + [-.02, -.05, .03], G.p('LeftWArm') + [.03, .02, -.01], .065, .050, 'Spine2', k=.04); C.cap(G.p('LeftWArm'), G.p('LeftWFore'), .052, .030, 'LeftWArm', k=.03); C.cap(G.p('LeftWFore'), G.p('LeftWHand'), .032, .024, 'LeftWFore', k=.015); C.ell(G.p('LeftWFore'), V(.036, .036, .036), 'LeftWFore', k=.015); C.ell(G.p('LeftWHand'), V(.032, .032, .030), 'LeftWHand', k=.01); C.mirror(i0)
    C.ell((0, 1.355, .105), (.112, .158, .115), None, 'pit', k=.02, o=CUT); i1 = len(C.o)      # the hole in his chest: the ribs stand in front of a fire
    for k in range(5):
        y = 1.485 - .062 * k; w_ = (.118, .132, .134, .122, .100)[k]; q = spline([(w_ + .035, y + .035, -.02), (w_ + .030, y + .022, .060), (w_ * .80, y - .004, .118), (w_ * .40, y - .026, .138), (.012, y - .034, .142)], 9); r = np.interp(np.linspace(0, 1, 9), [0, .5, 1], [.0175, .0150, .0105])
        for a, b_, ra, rb in zip(q, q[1:], r, r[1:]): C.cap(a, b_, ra, rb, 'Spine2', 'rib', k=.006)
    C.mirror(i1); C.poly([(0, 1.485, .138), (0, 1.36, .146), (.006, 1.235, .128)], [.016, .012, .007], bone='Spine2', part='rib', k=.008)
    for x in (-.030, .030): C.poly([(x, 1.225, .040), (x * 1.3, 1.13, .034), (x * 1.2, 1.045, .044)], [.018, .026, .016], bone='Spine1', k=.02)
    q = clay(G, C, .0072, 7400, .05, 6, dens=1., focus=[((0, 1.37, .10), .20, 1.6)]); P.append(even(q, .6)); G.body = C
    for k in range(14):                                                     # spikes down the spine
        t = k / 13; pt = spline([(0, 1.70, .07), (0, 1.60, -.10), (0, 1.42, -.195), (0, 1.20, -.145), (0, 1.03, -.165)], 14)[k]; n_ = unit(V(0, .35 - .5 * t, -1)); bn = 'Neck' if k < 2 else 'Spine2' if k < 8 else 'Spine1' if k < 11 else 'Hips'; h = .085 * math.sin(math.pi * (t * .8 + .15)) + .02; P.append(rigid(G, tube([pt - n_ * .02, pt + n_ * h * .5, pt + n_ * h + V(0, -h * .5, 0)], [.022, .015, .001], 5, .6), bn, 'horn', .9))
    # ---- head: a skull that still has the Count's nose, four eyes, ears of a bat
    C = Clay('Head', 'skin', .02); H = lambda x, y, z: np.array(G.p('Head')) + V(x, y, z); G.H = H; C.ell(H(0, .055, .010), (.082, .080, .108)); C.cap(H(0, .030, .085), H(0, -.002, .165), .056, .034, k=.03); C.cap(H(0, .075, .090), H(0, .010, .190), .020, .016, k=.02); C.ell(H(0, .008, .192), (.020, .016, .014), k=.012); C.cap(H(0, -.055, .02), H(0, -.052, .150), .050, .026, 'Jaw', k=.02); C.ell(H(0, -.058, .165), (.024, .018, .018), 'Jaw', k=.012); i0 = len(C.o)
    C.cap(H(.010, .085, .100), H(.070, .098, .062), .017, .015, k=.015); C.ell(H(.058, .030, .070), (.028, .020, .040), k=.02, R=rot(y=30, z=-15)); C.ell(H(.050, -.040, .020), (.030, .045, .040), 'Jaw', k=.02); C.ell(H(.033, .063, .108), (.021, .0125, .020), o=CUT, k=.006, R=rot(z=22)); C.ell(H(.060, .088, .080), (.0145, .0085, .018), o=CUT, k=.005, R=rot(z=28)); C.ell(H(.010, .006, .204), (.0065, .006, .010), o=CUT, k=.003)
    C.cap(H(.010, .0690, .125), H(.050, .0830, .100), .0105, .0110, k=.006); C.cap(H(.050, .0980, .084), H(.076, .1000, .056), .0095, .0080, k=.006); C.cap(H(.016, .0430, .122), H(.048, .0400, .098), .0075, .0090, k=.008)      # angry lids over the eyes, bags under them
    ear = spline([H(.070, .060, -.010), H(.120, .115, -.035), H(.165, .190, -.075), H(.185, .275, -.120)], 7)
    for a, b_, ra, rb in zip(ear, ear[1:], (.026, .036, .038, .032, .022, .012), (.036, .038, .032, .022, .012, .003)): C.cap(a, b_, ra, rb, k=.01, sx=1., sz=.30, side=(.65, -.2, .7))
    C.ell(H(.118, .115, -.018), (.020, .050, .014), o=CUT, k=.008, R=rot(z=-38, y=-25)); C.mirror(i0); C.ell(H(0, -.026, .115), (.044, .0165, .090), 'Jaw', 'maw', k=.010, o=CUT, R=rot(x=8)); q = clay(G, C, .0044, 4300, .010, 2, dens=1.7, focus=[(H(0, .04, .12), .10, 1.4)]); P.append(even(q)); G.head = C
    for m in (1, -1):
        for x, y, z, r in ((.0325, .0600, .0985, .0135), (.0590, .0850, .0735, .0092)): b_ = ico_(2); P.append(rigid(G, (b_[0] * r + H(m * x, y, z), b_[1]), 'Head', 'eye', 2.))
        for x, z, l, r in ((.030, .158, .058, .0080), (.013, .180, .024, .0050), (.038, .128, .026, .0055), (.042, .102, .022, .0050), (.043, .078, .018, .0045)): P.append(rigid(G, tube([H(m * x, -.004, z), H(m * x * 1.05, -.004 - l * .55, z + .004), H(m * x, -.004 - l, z - .002)], [r, r * .75, .0006], 5), 'Head', 'tooth', 1.6))
        for x, z, l, r in ((.022, .160, .040, .0065), (.031, .132, .022, .0050), (.035, .106, .018, .0045)): P.append(rigid(G, tube([H(m * x, -.052, z), H(m * x * 1.08, -.052 + l * .55, z + .004), H(m * x * 1.05, -.052 + l, z)], [r, r * .75, .0006], 5), 'Jaw', 'tooth', 1.6))
        for pts, r, n in (([(.045, .115, .035), (.075, .185, .000), (.090, .265, -.065), (.075, .330, -.150), (.050, .350, -.225)], .0290, 17), ([(.072, .085, .000), (.130, .095, -.030), (.180, .060, -.055), (.195, .005, -.040)], .0190, 12)): q = spline([H(m * a, b_, c) for a, b_, c in pts], n); rr = r * (1 - np.linspace(0, 1, n) ** 1.5) * (1 + .16 * (np.arange(n) % 2)) + .0012; P.append(rigid(G, tube(q, rr, 7), 'Head', 'horn', 1.2))
    L = Locks('Head', 'hair')                                               # what is left of his hair
    for m in (1, -1):
        for k in range(6): a = k / 5; L.add([H(m * (.012 + .055 * a), .125 - .040 * a, -.02 - .02 * a), H(m * (.020 + .075 * a), .115 - .07 * a, -.10), H(m * (.030 + .100 * a), .02 - .08 * a, -.165), H(m * (.035 + .125 * a), -.11 - .06 * a, -.185 + .02 * a), H(m * (.045 + .150 * a), -.25 - .05 * (k % 2), -.150 + .05 * a)], [.012, .021, .021, .015, .002], .5, bone=lambda c: 'Head' if c[1] > 1.70 else 'Neck', n=9)
    P.append(even(clay(G, L.C, .005, 1000, .04, 4, dens=1.))); G.locks = {'hair': L}
    # ---- hands, claws, the ring
    C = Clay('LeftHand', 'skin', .01); N = finehand(G, C, 'hand', 1.22, .16); C.mirror(); q = clay(G, C, .0045, 2200, .010, 1, dens=1.2); P.append(even(q, .6)); P += both(G, [(b_, [e - f_ * r, e + f_ * .040 - G.hd[2] * .006, e + f_ * .085 + G.hd[2] * .010, e + f_ * .120 + G.hd[2] * .045], r * 1.25) for b_, e, f_, r in N], 'claw', 6); P += both(G, claws_, 'claw', 6)
    a, b_ = G.p('RightF2a'), G.p('RightF2b'); c = a * .5 + b_ * .5; d = unit(b_ - a); u = unit(np.cross(d, [0, 0, 1.])); q = [c + .0265 * (math.cos(t) * u + math.sin(t) * V(0, 0, 1)) for t in np.linspace(0, 2 * np.pi, 13)]; P.append(rigid(G, tube(q, .0065, 5), 'RightF2a', 'gold', 1.5)); o = -G.hd[2] * MIR; g = ico_(1); P.append(rigid(G, (g[0] * .015 + c + o * .031, g[1]), 'RightF2a', 'gem', 1.5))
    g = ico_(3); q = g[0] * [.050, .062, .044]; q = q * (1 + .16 * np.sin(q[:, 0] * 60 + 1) * np.cos(q[:, 1] * 45))[:, None]; q[:, 0] += .10 * q[:, 1]; P.append(rigid(G, (q + G.p('Heart'), g[1][:900]) if 0 else (q + G.p('Heart'), g[1]), 'Heart', 'heart', 1.4))
    for x, y, z in ((.012, .055, .0), (-.022, .050, -.01), (.035, .035, -.02)): s0 = G.p('Heart') + V(x, y, z); P.append(rigid(G, tube([s0, s0 + V(x * .8, .045, -.02), s0 + V(x * 2.4, .080, -.07)], [.014, .012, .010], 6), 'Heart', 'heart', 1.))
    # ---- wings: finger bones, skin between them with holes and torn edges
    n0 = len(G.names); lines = []
    for i, (m_, t) in enumerate(WF): w0, m_, t = map(np.array, (WG['WHand'], m_, t)); q = spline([w0, m_ + V(0, .02, 0) * (i == 0), t], 9); P += both(G, [(f'LeftW{i}a', q[:5], .0195), (f'LeftW{i}b', q[4:], .0120)], 'horn', 5, .8, 1.); lines.append((q, [(f'W{i}a', f'W{i}b')]))
    P += both(G, [('LeftWHand', [V(*WG['WHand']), V(1.03, 2.10, -.16), V(1.06, 2.17, -.10), V(1.04, 2.19, -.03)], .021)], 'claw', 6)
    rg = np.random.default_rng(11); lead_ = spline([WG['WArm'], WG['WFore'], WG['WHand']], 9); root = spline([(.09, 1.52, -.12), (.10, 1.30, -.17), (.10, 1.17, -.15)], 9)
    def wfin(i): return [(f'LeftW{i}a', 1)] * 4 + [(f'LeftW{i}a', .5)] + [(f'LeftW{i}b', 1)] * 4
    def membrane(A_, WA, B_, WB, nv, sag, scal, seed):
        nu = len(A_); X = np.zeros((nu, nv, 3)); W = np.zeros((nu, nv, len(G.names)))
        def wt(L, r):
            o = np.zeros(len(G.names)); b_, x = L[r]; o[G.ix[b_]] = x
            if x < 1: o[G.ix[L[r + 1][0]]] += 1 - x
            return o
        for r in range(nu):
            t = r / (nu - 1)
            for k in range(nv): s = k / (nv - 1); e = 4 * s * (1 - s); p = A_[r] * (1 - s) + B_[r] * s; base = A_[0] * (1 - s) + B_[0] * s; tear = scal * (1 + .9 * (fbm(np.array([[s * 9 + seed, seed, 0.]]), 1., seed, 2)[0] - .5) * 2) if 0 < k < nv - 1 else 0; p = p + (base - p) * tear * e ** .5 * t ** 3 + V(0, 0, -sag * e * math.sin(math.pi * min(t, .8))); X[r, k] = p; W[r, k] = wt(WA, r) * (1 - s) + wt(WB, r) * s
        q = sheet(X); c = q[0][q[1]].mean(1); uv = q[2][q[1]].mean(1); T = np.repeat(np.linspace(0, 1, nu), nv)[q[1]].mean(1); hole = fbm(c, 7.5, seed + 3, 2) > .74 - .07 * T; hole &= (T > .45); F = q[1][~hole]; p1 = Piece(q[0], F, W.reshape(-1, len(G.names)), 'wing', st=q[2], back=True, dens=.62, crease=85); W2 = np.zeros_like(p1.W)
        for i, n_ in enumerate(G.names): W2[:, G.ix[swap(n_)]] = p1.W[:, i]
        st2 = q[2]; return [p1, Piece(q[0] * MIR, F[:, ::-1], W2, 'wing', st=st2, back=True, dens=.62, crease=85)]
    Ls = [lines[i][0] for i in range(4)]
    for i in range(3): P += membrane(Ls[i], wfin(i), Ls[i + 1], wfin(i + 1), 7, .05, (.24, .26, .28)[i], 5 + i)
    P += membrane(Ls[3], wfin(3), np.array([lead_[4] * (1 - t) + V(.40, 1.13, -.38) * t for t in np.linspace(0, 1, 9)]), [('LeftWArm', 1)] * 9, 7, .06, .20, 9); P += membrane(np.array([lead_[4] * (1 - t) + V(.40, 1.13, -.38) * t for t in np.linspace(0, 1, 9)]), [('LeftWArm', 1)] * 9, root, [('Spine2', 1)] * 5 + [('Spine1', 1)] * 4, 6, .03, .42, 13)
    # ---- what is left of the coat: sash, rags with the gold hem, a piece of the collar; the tail
    q = [V(math.sin(a) * .150, 1.055 + .012 * math.sin(3 * a), -.06 + math.cos(a) * .118) for a in np.linspace(0, 2 * np.pi, 21)]; P.append(rigid(G, tube(q, .024, 6, .45, (0, 1, 0)), 'Hips', 'sash', .8)); leg = []
    for a_, b_, r in (('LeftUpLeg', 'LeftLeg', .105), ('LeftLeg', 'LeftFoot', .06), ('RightUpLeg', 'RightLeg', .105), ('RightLeg', 'RightFoot', .06)): G.cap(a_, b_, r); leg.append(len(G.caps) - 1)
    for i, (a0, a1, l) in enumerate(((-26, 14, .50), (62, 104, .40), (128, 176, .58), (-176, -132, .46), (-100, -60, .34))):
        ph = np.radians((a0 + a1) / 2); at_ = lambda a, t: V(math.sin(a) * (.156 + .10 * t), 1.045 - l * t, -.06 + math.cos(a) * (.125 + .12 * t)); nm = f'K{i}_'; G.chain(nm, 'Hips', [at_(ph, t) for t in (0, .33, .67, 1)], .06, .5, 1.6, .012, leg, (math.sin(ph), 0, math.cos(ph))); nn = 8; X = np.array([[at_(np.radians(a0 + (a1 - a0) * s), t * (1 - .28 * (k % 2) * t - .20 * rg.random() * (t > .9))) + V(0, 0, .010 * math.sin(k * 2.1) * t) for k, s in enumerate(np.linspace(0, 1, 7))] for t in np.linspace(0, 1, nn)]); q = sheet(X); W = np.zeros((nn * 7, len(G.names)))
        for r in range(nn):
            t = r / (nn - 1) * 3; k = min(int(t), 2); e = t - k; x = (e - .6) / .8 if e > .6 and k < 2 else 0; W[r * 7:r * 7 + 7, G.ix[f'{nm}{k}']] = 1 - x
            if x: W[r * 7:r * 7 + 7, G.ix[f'{nm}{k + 1}']] = x
        P.append(Piece(q[0], q[1], W, 'rag', st=q[2], back=True, crease=80, dens=.9))
    X = np.array([[V(math.sin(a) * r, y + .02 * math.sin(a * 5), -.02 - math.cos(a) * r * .9) for a in np.radians(np.linspace(-150, 20, 14))] for r, y in ((.235, 1.80), (.205, 1.72), (.170, 1.635), (.185, 1.575))]); q = sheet(X); w_ = one(G, 'Spine2'); P.append(Piece(q[0], q[1], w_, 'collar', st=q[2], back=True, crease=80, dens=.9)); q = X[0]; P.append(rigid(G, tube(q, .0075, 5), 'Spine2', 'gold', .8))
    tp = [(0, 1.02, -.13), (0, .90, -.26), (0, .72, -.36), (0, .52, -.45), (0, .34, -.57), (0, .20, -.72), (0, .12, -.90), (0, .08, -1.08)]; G.chain('T', 'Hips', tp, .16, .35, 2.4, .035, []); q = spline(tp, 22); v, f_, st = tube(q, np.interp(np.linspace(0, 1, 22), [0, .3, 1], [.066, .040, .010]), 8); W = np.zeros((len(v), len(G.names))); d_, i_ = cKDTree(q).query(v); t = i_ / 21 * 7
    for k in range(7): W[:, G.ix[f'T{k}']] = np.clip(1.3 - np.abs(t - k - .5), 0, 1)
    P.append(Piece(v, f_, W / W.sum(1, keepdims=True), 'tail', st=st)); e = V(*tp[-1]); P.append(rigid(G, tube([e + [0, 0, .02], e + [0, .004, -.05], e + [0, .004, -.10], e + [0, .010, -.19]], [.008, .045, .030, .001], 6, .28, (1, 0, 0)), 'T6', 'horn', 1.)); return G, P
def beast_paint(G):
    H = G.H; hc = G.p('Heart')
    def flesh(s, seed):
        X, N = s.X, s.N; p_skin(s, (30, 25, 33), (98, 86, 100), (184, 166, 172), (58, 40, 62), .6, seed, (78, 60, 78)); a, b, _ = cells(X, 34, 3); s.hgt += (np.clip((b - a) * 2.2, 0, 1) - .5) * .0022; s.col = s.col * (.82 + .22 * np.clip((b - a) * 3, 0, 1))[:, None]; d = np.linalg.norm((X - hc) * [1, .8, 1], axis=1); v = ridge(X, 7.5, seed + 21, .013, 3, .05); g = v * np.clip(1.1 - d / .46, 0, 1); s.col = mix(s.col, c8(255, 90, 40), g * .7); s.glow = ramp(g, (0, (0, 0, 0)), (.35, (110, 8, 4)), (1, (255, 80, 24))) + s.col * .035
    def paint(s):
        X, N, k = s.X, s.N, s.part
        if k in ('skin', 'hand'):
            flesh(s, 7)
            if 'rib' in s.lab: r = s.is_('rib'); q = Skin('x', X, N); q.cv, q.cc = s.cv, s.cc; p_bone(q, (70, 48, 42), (176, 150, 122), (232, 214, 184), 5); s.col = mix(s.col, q.col, r); pit = np.clip(s.is_('pit') * 1.0, 0, 1) * (np.linalg.norm((X - V(0, 1.355, .105)) / [.112, .158, .115], axis=1) < 1.16); n = fbm(X, 26, 3, 3); s.col = mix(s.col, c8(120, 14, 10), pit * (1 - r)); s.glow = np.maximum(s.glow * (1 - r)[:, None], (pit * (1 - r) * (.45 + .8 * n))[:, None] * c8(255, 62, 16)); back_ = r * np.clip(-N[:, 2] * .8 + .35, 0, 1) * np.clip(1.5 - np.linalg.norm(X - hc, axis=1) / .13, 0, 1); s.glow = np.maximum(s.glow, back_[:, None] * c8(255, 70, 18))
            if 'maw' in s.lab: m = s.is_('maw'); s.col = mix(s.col, c8(110, 16, 18), m); th = m * sm(H(0, 0, .185)[2], H(0, 0, .06)[2], X[:, 2]); s.glow = np.maximum(s.glow, th[:, None] * c8(255, 84, 22)); e = np.min([np.linalg.norm(X * [1, 1, 1] - H(m_ * x, y, z), axis=1) / r for m_ in (1, -1) for x, y, z, r in ((.0335, .0625, .104, .034), (.0600, .0875, .0775, .024))], 0); s.glow += np.clip(1 - e, 0, 1)[:, None] * c8(255, 30, 10) * .8
        elif k == 'tail': flesh(s, 9)
        elif k == 'eye': c = [H(m_ * x, y, z) for m_ in (1, -1) for x, y, z in ((.0325, .0600, .0985), (.0590, .0850, .0735))]; d = np.array([np.linalg.norm(X - q, axis=1) for q in c]).argmin(0); u = X - np.array(c)[d]; sl = sm(.0022, .0010, np.abs(u[:, 0]) + .10 * np.abs(u[:, 1])) * (N[:, 2] > 0); s.col = mix(ramp(np.clip(N[:, 2], 0, 1), (.2, (120, 4, 4)), (.7, (235, 34, 10)), (1, (255, 120, 40))), c8(50, 0, 0), sl); s.glow = s.col.copy(); s.ao[:] = 1
        elif k == 'tooth': p_bone(s, (90, 60, 48), (206, 186, 150), (246, 236, 210), 3); s.glow = s.col * .08
        elif k == 'horn': p_horn(s, (18, 14, 16), (60, 50, 50), (150, 130, 112), 4); s.col = s.col * (.8 + .25 * np.sin(s.st[:, 1] * 260))[:, None]
        elif k == 'claw': p_horn(s, (12, 10, 12), (40, 32, 34), (120, 100, 90), 6)
        elif k == 'heart': n = ridge(X, 24, 5, .07, 2, .02); q = fbm(X, 40, 8, 3); s.col = mix(ramp(q, (.2, (150, 14, 8)), (.6, (240, 60, 20)), (.9, (255, 160, 60))), c8(255, 230, 160), n); s.glow = s.col * (.75 + .25 * n)[:, None]; s.ao[:] = 1
        elif k == 'gold': p_gold(s, 3)
        elif k == 'gem': s.col = np.tile(c8(200, 12, 20), (s.n, 1)); s.glow = np.tile(c8(200, 14, 14), (s.n, 1))
        elif k == 'hair': p_hair(s, G.locks['hair'], (34, 34, 40), (104, 104, 114), (196, 196, 204), 5)
        elif k == 'wing': n = fbm(X, 5, 3, 4); a, b, _ = cells(X * [1, .6, 1], 9, 8); v = np.maximum(np.clip(1 - (b - a) * 11, 0, 1), ridge(X, 9, 4, .03, 3, .05) * .8); s.col = mix(ramp(np.clip(n * 1.3 - .15, 0, 1), (0, (40, 10, 16)), (.5, (112, 28, 32)), (1, (190, 74, 58))), c8(44, 12, 22), v * .7); s.hgt = v * .003; s.rough = np.full(s.n, .6); s.glow = s.col * (.16 + .10 * (1 - v))[:, None]
        else:                                                               # sash, rags, collar
            red = k == 'sash'; p_velvet(s, RED if red else BLACK, 41, .3); s.glow = s.col * .05
            if k == 'rag': v = s.st[:, 1]; e = sm(.012, .008, np.abs(v - v.max() * .70)) * (.4 + .6 * (np.sin(s.st[:, 0] * 200) > 0)); q = Skin('x', X, N); p_gold(q, 3); s.col = mix(s.col, q.col * .8, e); s.col = np.where((N @ np.array([0, 0, 1.]) * np.sign(X[:, 2] + .06) < -.1)[:, None], s.col, s.col)
            if k == 'collar': inn = (N * (X - V(0, 1.7, -.02))).sum(1) < 0; q = Skin('x', X, N); q.cv, q.cc = s.cv, s.cc; p_velvet(q, RED, 31, .4); s.col = np.where(inn[:, None], q.col, s.col)
    return paint
def beast_clips(G):
    A = Noble(G, sp=(10, 0, 0), nk=(-6, 0, 0)); K = lambda *q: list(q); FL, FR = (.05, 0, .10, 0, 14), (.05, 0, -.14, 0, 20); ST = dict(fl=FL, fr=FR); L0 = (.46, -.66, .42); E = (.9, .0, -.7); F0 = (.18, .22, .26, .30, .2); CL = (.42, .42, .44, .48, .3); FI = (.80, .82, .84, .86, .7); OP = (.04, .04, .06, .1, 0); W = (14, 0); B = dict(ST, L=L0, R=L0, lp=E, rp=E, lw=W, rw=W, fL=F0, fR=F0)
    def aimb(p, b, rest, d, up): F = lambda a, u: (lambda a, u: np.stack([a, u, np.cross(a, u)], 1))(unit(a), unit(np.asarray(u, float) - unit(a) * (np.asarray(u, float) @ unit(a)))); p.face(b, F(d, up) @ F(rest, (0, 1, .1)).T)
    FOLD = dict(WArm=(.30, .45, -.84), WFore=(.22, .80, -.45), WHand=0, f=[(.10, -.93, -.36), (.05, -.92, -.40), (0, -.90, -.44), (-.04, -.87, -.48)])
    def wing(p, fold, a0=0., a1=None, a2=None, sweep=0., yaw=0., pitch=0.):
        """fold 0 spread .. 1 shut behind the back; a0 a1 a2 the beat in degrees for arm, forearm, fingers; sweep: to the front"""
        a1 = a0 if a1 is None else a1; a2 = a1 if a2 is None else a2; BY = rot(y=yaw, x=pitch); q = ease(fold)
        for s, m in (('Left', 1), ('Right', -1)):
            mm = V(m, 1, 1)
            def go(b, a, c, fd, ang, up=(0, 1, .15)): r = np.array(c) - a; d = unit(rot(y=-sweep) @ rot(z=ang) @ unit(r) * (1 - q) + unit(np.array(fd, float)) * q); u = unit(rot(z=ang) @ np.array(up, float) * (1 - q) + V(.9, .3, .2) * q); aimb(p, s + b, r * mm, BY @ (d * mm), BY @ (u * mm))
            go('WArm', WG['WArm'], WG['WFore'], FOLD['WArm'], a0); go('WFore', WG['WFore'], WG['WHand'], FOLD['WFore'], a1); p.face(s + 'WHand', BY @ np.eye(3))
            for i, (md, tp) in enumerate(WF): go(f'W{i}a', WG['WHand'], md, FOLD['f'][i], a2); go(f'W{i}b', md, tp, np.array(FOLD['f'][i]) + [-.02, -.06, 0], a2 * 1.25)
    beat = lambda t, k=1.: (30 * k * S(t, 1, .25), 28 * k * S(t, 1, .17) - 3, 34 * k * S(t, 1, .07) - 3)
    wg = lambda *a, **q: (lambda p: wing(p, *a, **q)); br = lambda t, k=1: 1.5 * S(t, k)
    A.go('Idle', 4, lambda t: dict(B, hip=(.012 * S(t), -.03 + .008 * S(t, 1, .2), 0), sp=(12 + 2.2 * S(t, 1, .1), 3 * S(t, 1, .3), 0), nk=(-8 + 2.5 * S(t, 1, .4), 12 * S(t, 1, .15), 3 * S(t, 1, .6)), L=(.46, -.66 + .02 * S(t), .42), R=(.46, -.66 + .02 * S(t, 1, .1), .42), fL=np.array(F0) + .06 * S(t, 2), fR=np.array(F0) + .06 * S(t, 2, .3), jaw=2 + 3 * max(0, S(t, 1, .1)), extra=wg(.62 + .04 * S(t), 6 * S(t, 1, .1), 5 * S(t), 4 * S(t))), 20)
    def walk(t): a, b = stride(t, .62, .13, .60, (22, -10)), stride(t + .5, .62, .13, .60, (22, -10)); return dict(B, hip=(.045 * S(t, 1, .2), -.06 + .022 * S(t, 2, .1), 0), hr=(4, -7 * S(t, 1, .25), 3 * S(t, 1, .2)), sp=(15, 10 * S(t, 1, .25), -3 * S(t, 1, .2)), nk=(-12, -5 * S(t, 1, .25), 0), L=(.44, -.68, .36 - .24 * S(t, 1, .25)), R=(.44, -.68, .36 + .24 * S(t, 1, .25)), jaw=3 + 2 * S(t, 2), fl=(.03, a[0], a[1], a[2], 12), fr=(.03, b[0], b[1], b[2], 12), extra=wg(.60, 5 * S(t, 2), 4 * S(t, 2, .1), 3 * S(t, 2, .15)))
    A.go('Walk', 2, walk)
    air = dict(fl=(.04, .16, -.34, 34, 8), fr=(.05, .10, -.44, 40, 10)); HH = 1.0
    def hover(t, h=HH): return dict(B, **{**air, 'hip': (0, h / A.k + .10 * S(t, 1, .62) - .02, 0), 'fl': (.04, h / A.k + .24 + .10 * S(t, 1, .62), -.30, 40, 8), 'fr': (.05, h / A.k + .14 + .10 * S(t, 1, .60), -.40, 46, 10), 'hr': (14, 0, 0), 'sp': (6 + 4 * S(t, 1, .6), 0, 0), 'nk': (-20, 6 * S(t), 0), 'L': (.62, -.55, .30), 'R': (.62, -.55, .30), 'extra': wg(0, *beat(t), sweep=4 + 8 * S(t, 1, .1)), 'jaw': 6})
    A.go('Hover', 1.2, hover, 24)
    LH = .45                                                                # leap: up, over, down on his feet
    def leap(t):
        h = float(keys(t, (0, 0), (.20, 0), (.42, 1), (.66, .9), (.86, 0), (1, 0))) * LH / A.k; c = float(keys(t, (0, 0), (.14, 1), (.26, 0), (.80, 0), (.88, 1), (1, .1))); a = float(keys(t, (0, 0), (.12, 0), (.26, 1), (.76, 1), (.92, .2), (1, 0))); tk = float(keys(t, (0, 0), (.22, 0), (.36, 1), (.68, 1), (.84, 0), (1, 0))); bt = beat(.25 + (t - .20) * 2.2, 1.3); return dict(B, hip=(0, -.03 - .20 * c + h, -.02 * c), hr=(10 * tk, 0, 0), sp=(12 + 20 * c - 8 * tk, 0, 0), nk=(-8 - 14 * c - 8 * tk, 0, 0), L=(.46 + .2 * a, -.66 - .1 * c, .42 - .5 * c + .1 * a), R=(.46 + .2 * a, -.66 - .1 * c, .42 - .5 * c + .1 * a), fl=(.05, h + .10 * tk, .10 - .34 * tk, 40 * tk, 14), fr=(.05, h + .04 * tk, -.14 - .30 * tk, 46 * tk, 20), jaw=4 + 12 * a, extra=lambda p: wing(p, .62 * (1 - a), bt[0] * a + 30 * c * (t < .3), bt[1] * a, bt[2] * a))
    A.go('Leap', 1.6, leap)
    def dive(t):
        h = float(keys(t, (0, 2.2), (.34, 2.2), (1, 0))) if t < .34 else max(0., 2.2 * (1 - ((t - .34) / .26) ** 1.7)) if t < .6 else 0.; h /= A.k; q = float(keys(t, (0, 1), (.42, 1), (.60, 0), (1, 0))); c = float(keys(t, (0, 0), (.58, 0), (.63, 1), (.76, .85), (1, 0))); w = float(keys(t, (0, .75), (.5, .75), (.60, 0), (.72, .1), (1, .62))); return dict(B, hip=(0, -.03 + h - .30 * c, 0), hr=(40 * q, 0, 0), sp=(12 - 4 * q + 28 * c, 0, 0), nk=(-8 - 24 * q - 14 * c, 0, 0), L=K((0, (.40, -.3, .85)), (.55, (.40, -.45, .80)), (.61, (.42, -.98, .36)), (.78, (.42, -.98, .34)), (1, L0)), R=K((0, (.40, -.3, .85)), (.55, (.40, -.45, .80)), (.61, (.42, -.98, .36)), (.78, (.42, -.98, .34)), (1, L0)), lw=K((0, W), (.6, (-40, 0)), (.78, (-40, 0)), (1, W)), rw=K((0, W), (.6, (-40, 0)), (.78, (-40, 0)), (1, W)), fl=(.05 + .06 * c, h + .10 * q, .10 - .30 * q + .06 * c, 40 * q, 14), fr=(.05 + .06 * c, h + .04 * q, -.14 - .30 * q, 46 * q, 20), jaw=K((0, 10), (.5, 24), (.64, 10), (1, 3)), fL=OP, fR=OP, extra=lambda p: wing(p, w, 20 * c + 25 * q * (t > .45), 14 * c, 8 * c))
    A.go('Dive', 2.2, dive, 30)
    A.go('Slam', 2.2, lambda t: dict(B, hip=K((0, (0, -.03, 0)), (.34, (0, .06, -.08)), (.55, (0, -.24, .12)), (.74, (0, -.24, .12)), (1, (0, -.03, 0))), sp=K((0, (12, 0, 0)), (.36, (-20, 0, 0)), (.55, (46, 0, 0)), (.74, (44, 0, 0)), (1, (12, 0, 0))), nk=K((0, (-8, 0, 0)), (.36, (0, 0, 0)), (.55, (-44, 0, 0)), (.74, (-40, 0, 0)), (1, (-8, 0, 0))), L=K((0, L0), (.16, (.62, .10, .50)), (.38, (.30, .90, .10)), (.47, (.20, .62, .70)), (.55, (.14, -.62, .74)), (.74, (.14, -.62, .74)), (1, L0)), R=K((0, L0), (.16, (.62, .10, .50)), (.38, (.30, .90, .10)), (.47, (.20, .62, .70)), (.55, (.14, -.62, .74)), (.74, (.14, -.62, .74)), (1, L0)), lp=K((0, E), (.38, (1, .1, .2)), (.6, (1, .2, -.3)), (1, E)), rp=K((0, E), (.38, (1, .1, .2)), (.6, (1, .2, -.3)), (1, E)), lw=(8, 0), rw=(8, 0), fL=K((0, F0), (.3, FI), (.8, FI), (1, F0)), fR=K((0, F0), (.3, FI), (.8, FI), (1, F0)), fl=K((0, FL), (.5, (.08, 0, .18, 0, 14)), (.78, (.08, 0, .18, 0, 14)), (1, FL)), jaw=K((0, 3), (.34, 24), (.55, 10), (1, 3)), extra=lambda p: wing(p, *keys(t, (0, (.62, 0)), (.36, (.05, 30)), (.55, (.25, -26)), (.74, (.3, -20)), (1, (.62, 0))))))
    A.go('Sweep', 2, lambda t: dict(B, hip=K((0, (0, -.03, 0)), (.30, (0, -.07, -.06)), (.45, (0, -.15, .10)), (.62, (0, -.15, .10)), (1, (0, -.03, 0))), hr=K((0, (0, 0, 0)), (.30, (0, -18, 0)), (.45, (2, 8, 0)), (.62, (2, 26, 0)), (1, (0, 0, 0))), sp=K((0, (12, 0, 0)), (.30, (6, -38, 4)), (.45, (26, 6, 0)), (.60, (26, 40, -4)), (1, (12, 0, 0))), nk=K((0, (-8, 0, 0)), (.30, (-8, 46, 0)), (.45, (-20, -10, 0)), (.60, (-18, -46, 0)), (1, (-8, 0, 0))), R=K((0, L0), (.18, (.85, -.05, .10)), (.30, (.88, .36, -.20)), (.45, (.12, -.42, .88)), (.56, (-.44, -.42, .74)), (.68, (-.40, -.50, .66)), (.84, (.40, -.5, .6)), (1, L0)), rp=K((0, E), (.30, (1, .2, -.6)), (.45, (.8, .5, -.1)), (.7, (.8, .4, 0)), (1, E)), rw=K((0, W), (.30, (-40, -40)), (.45, (16, -60)), (.58, (34, -60)), (1, W)), fR=CL, L=K((0, L0), (.30, (.55, -.45, .55)), (.5, (.80, -.45, -.15)), (1, L0)), fl=K((0, FL), (.34, FL), (.44, (.07, 0, .26, 0, 12)), (.70, (.07, 0, .26, 0, 12)), (.88, FL), (1, FL)), jaw=K((0, 3), (.3, 20), (.6, 14), (1, 3)), extra=lambda p: wing(p, *keys(t, (0, (.62, 0)), (.3, (.30, 16)), (.5, (.35, -8)), (1, (.62, 0))))), 30)
    def gust(t):
        a = np.array(keys(t, (0, 0), (.14, 0), (.30, 34), (.38, -34), (.50, 46), (.60, -44), (.70, 30), (.78, -30), (.92, 0), (1, 0))); sw = float(keys(t, (0, 0), (.30, -14), (.38, 40), (.50, -20), (.60, 56), (.70, -10), (.78, 40), (.92, 0), (1, 0))); lag = lambda d: float(keys(t - d, (0, 0), (.14, 0), (.30, 34), (.38, -34), (.50, 46), (.60, -44), (.70, 30), (.78, -30), (.92, 0), (1, 0))); f_ = float(keys(t, (0, .62), (.20, 0), (.82, 0), (1, .62))); q = float(keys(t, (0, 0), (.2, 1), (.82, 1), (1, 0))); return dict(B, hip=(0, -.03 - .08 * q, -.02 * q), sp=(12 + 8 * q - .20 * float(a), 0, 0), nk=(-8 - 8 * q, 0, 0), L=(.46 + .12 * q, -.66 - .12 * q, .42 - .30 * q), R=(.46 + .12 * q, -.66 - .12 * q, .42 - .30 * q), fL=CL, fR=CL, fl=(.05 + .04 * q, 0, .10 + .10 * q, 0, 14), fr=(.05 + .04 * q, 0, -.14 - .04 * q, 6 * q, 22), jaw=3 + 16 * q, extra=wg(f_, float(a), lag(.012), lag(.026), sweep=sw))
    A.go('WingGust', 2.4, gust, 30)
    def breath(t): q = float(keys(t, (0, 0), (.22, -1), (.28, 1), (.85, 1), (1, 0))); y = float(keys(t, (0, 0), (.22, 26), (.30, 32), (.83, -32), (1, 0))); u = max(q, 0); v = max(-q, 0); s_ = S(t, 26) * (q > .5) * .5; return dict(B, hip=(0, -.03 - .10 * u + .03 * v, .05 * u - .05 * v), hr=(0, y * .15, 0), sp=(12 + 14 * u - 24 * v + s_, y * .5, 0), nk=(-8 - 14 * u - 6 * v + s_, y * .6, 0), L=(.50 + .12 * u, -.62 - .1 * u, .40 - .3 * u - .2 * v), R=(.50 + .12 * u, -.62 - .1 * u, .40 - .3 * u - .2 * v), fL=CL, fR=CL, fl=(.07, 0, .16, 0, 14), fr=(.07, 0, -.16, 6, 22), jaw=3 + 10 * v + 34 * u, extra=wg(.62 - .35 * abs(q), 14 * v - 4 * u))
    A.go('Breath', 3.6, breath, 24)
    A.go('Stomp', 1.6, lambda t: dict(B, hip=K((0, (0, -.03, 0)), (.34, (.10, .01, -.05)), (.46, (.06, .0, .02)), (.50, (0, -.13, .06)), (.66, (0, -.12, .05)), (1, (0, -.03, 0))), hr=K((0, (0, 0, 0)), (.36, (-6, 0, -8)), (.50, (6, 0, 2)), (1, (0, 0, 0))), sp=K((0, (12, 0, 0)), (.36, (0, -8, 6)), (.50, (30, 0, 0)), (.66, (28, 0, 0)), (1, (12, 0, 0))), nk=K((0, (-8, 0, 0)), (.36, (4, 0, 0)), (.5, (-22, 0, 0)), (1, (-8, 0, 0))), L=K((0, L0), (.36, (.74, -.10, .30)), (.5, (.60, -.60, .30)), (1, L0)), R=K((0, L0), (.36, (.74, -.10, .30)), (.5, (.60, -.60, .30)), (1, L0)), fL=CL, fR=CL, fr=K((0, FR), (.14, (.05, .10, .0, 20, 18)), (.36, (.05, .50, .20, 4, 14)), (.44, (.05, .48, .24, -6, 14)), (.50, (.05, 0, .22, 0, 14)), (.72, (.05, 0, .22, 0, 14)), (.86, (.05, .06, .02, 14, 18)), (1, FR)), fl=(.05, 0, .02, 0, 14), jaw=K((0, 3), (.36, 20), (.5, 10), (1, 3)), extra=lambda p: wing(p, *keys(t, (0, (.62, 0)), (.36, (.15, 24)), (.5, (.35, -16)), (1, (.62, 0))))), 30)
    def roar(t): q = float(keys(t, (0, 0), (.18, -1), (.30, -1), (.36, 1), (.80, 1), (1, 0))); u = max(q, 0); v = max(-q, 0); s_ = S(t, 24) * u; return dict(B, hip=(0, -.03 + .03 * u - .10 * v, 0), sp=(12 - 34 * u + 22 * v + s_, 1.2 * s_, 0), nk=(-8 - 16 * u + 18 * v + s_, 0, 1.5 * s_), L=(.46 + .32 * u - .4 * v, -.66 + .42 * u + .14 * v, .42 - .20 * u + .12 * v), R=(.46 + .32 * u - .4 * v, -.66 + .42 * u + .14 * v, .42 - .20 * u + .12 * v), lp=(1, -.3 * u, -.7), rp=(1, -.3 * u, -.7), lw=(14 - 40 * u, 50 * u), rw=(14 - 40 * u, 50 * u), fL=K((0, F0), (.3, FI), (.36, OP), (.8, OP), (1, F0)), fR=K((0, F0), (.3, FI), (.36, OP), (.8, OP), (1, F0)), fl=(.07, 0, .12, 0, 14), fr=(.07, 0, -.16, 0, 20), jaw=3 + 38 * u, extra=wg(.62 * (1 - u) + .1 * v, 16 * u + 1.5 * s_, 12 * u, 6 * u + 2 * s_))
    A.go('Roar', 3, roar)
    A.go('Grab', 2.6, lambda t: dict(B, hip=K((0, (0, -.03, 0)), (.20, (0, -.06, -.08)), (.35, (0, -.22, .16)), (.50, (0, .0, 0)), (.72, (0, -.04, -.06)), (.85, (0, -.10, .12)), (1, (0, -.03, 0))), hr=K((0, (0, 0, 0)), (.72, (0, -18, 0)), (.85, (2, 14, 0)), (1, (0, 0, 0))), sp=K((0, (12, 0, 0)), (.20, (0, -20, 0)), (.35, (40, 10, 0)), (.52, (-8, 0, 0)), (.72, (-6, -30, 0)), (.85, (24, 20, 0)), (1, (12, 0, 0))), nk=K((0, (-8, 0, 0)), (.35, (-34, 0, 0)), (.52, (4, -8, 0)), (.72, (0, 24, 0)), (.85, (-20, -10, 0)), (1, (-8, 0, 0))), R=K((0, L0), (.20, (.70, -.05, .25)), (.35, (.10, -.52, .82)), (.52, (.08, .02, .72)), (.62, (.08, .06, .70)), (.74, (.62, .45, -.15)), (.85, (.10, .16, .95)), (1, L0)), rp=K((0, E), (.35, (1, .3, -.3)), (.52, (1, -.3, -.3)), (.74, (1, .0, -.4)), (1, E)), fR=K((0, F0), (.28, OP), (.36, (.62, .64, .66, .7, .6)), (.83, (.62, .64, .66, .7, .6)), (.88, OP), (1, F0)), L=K((0, L0), (.35, (.70, -.4, .1)), (1, L0)), fl=K((0, FL), (.32, (.07, 0, .26, 0, 12)), (.44, (.07, 0, .26, 0, 12)), (.58, FL), (.76, FL), (.85, (.07, 0, .24, 0, 12)), (1, FL)), jaw=K((0, 3), (.3, 22), (.5, 16), (.62, 26), (.85, 20), (1, 3)), extra=lambda p: wing(p, *keys(t, (0, (.62, 0)), (.35, (.30, 10)), (.6, (.45, 6)), (.85, (.25, 14)), (1, (.62, 0))))))
    A.go('Stunned', 3, lambda t: dict(B, hip=(.02 * S(t), -.30 + .012 * S(t, 2), .02), hr=(-6, 0, 3 * S(t)), sp=(-4 + 5 * S(t, 2, .1), 5 * S(t, 1, .3), 4 * S(t)), nk=(26 + 7 * S(t, 2, .2), 14 * S(t, 1, .1), 12 * S(t, 1, .3)), L=(.52, -.80, -.10), R=(.52, -.80, -.10), lw=(-30, 0), rw=(-30, 0), lp=(1, .1, -.6), rp=(1, .1, -.6), fL=F0, fR=F0, fl=(.12, 0, .22, 0, 22), fr=(.08, .0, -.30, 40, 18), jaw=14 + 5 * S(t, 2), extra=wg(.12, -20 + 3 * S(t), -28 + 3 * S(t, 1, .1), -32)), 20)
    A.go('Death', 6, lambda t: dict(B, hip=K((0, (0, -.03, 0)), (.10, (0, -.02, -.06)), (.30, (0, -.10, .0)), (.44, (0, -.40, .0)), (.58, (0, -.40, .0)), (.72, (0, -.66, .22)), (1, (0, -.67, .24))), hr=K((0, (0, 0, 0)), (.44, (0, 0, 0)), (.72, (62, 8, 0)), (1, (66, 8, 0))), sp=K((0, (12, 0, 0)), (.10, (-24, 0, 0)), (.24, (-26, 6, 0)), (.44, (30, 0, 0)), (.56, (-14, 0, 0)), (.72, (16, 0, 0)), (1, (8, 0, 0))), nk=K((0, (-8, 0, 0)), (.10, (-26, 0, 0)), (.24, (-28, 8, 0)), (.44, (18, 0, 0)), (.56, (-30, 0, 0)), (.72, (-10, 10, 0)), (1, (4, 26, 0))), L=K((0, L0), (.12, (-.02, -.12, .50)), (.28, (-.02, -.10, .48)), (.44, (.48, -.86, .20)), (.56, (.50, -.80, .24)), (.72, (.62, -.34, .66)), (1, (.64, -.36, .62))), R=K((0, L0), (.12, (.02, -.26, .52)), (.28, (.02, -.24, .50)), (.44, (.48, -.86, .20)), (.56, (.60, .10, .70)), (.72, (.50, -.30, .76)), (1, (.52, -.34, .74))), lp=K((0, E), (.2, (1, -.2, -.1)), (.44, E), (1, (1, .4, -.3))), rp=K((0, E), (.2, (1, -.2, -.1)), (.44, E), (1, (1, .4, -.3))), lw=K((0, W), (.44, (-20, 0)), (1, (0, 0))), rw=K((0, W), (.44, (-20, 0)), (1, (0, 0))), fL=CL, fR=K((0, CL), (.56, OP), (1, CL)), fl=K((0, FL), (.34, FL), (.46, (.10, 0, .10, 10, 20)), (.72, (.12, 0, -.30, 56, 24)), (1, (.12, 0, -.32, 60, 24))), fr=K((0, FR), (.30, FR), (.44, (.08, 0, -.36, 50, 20)), (.72, (.12, 0, -.50, 64, 26)), (1, (.12, 0, -.52, 66, 26))), jaw=K((0, 3), (.1, 38), (.3, 34), (.44, 12), (.56, 34), (.72, 14), (1, 10)), extra=lambda p: wing(p, *keys(t, (0, (.62, 0, 0, 0)), (.10, (0, 34, 28, 20)), (.26, (0, 26, 30, 26)), (.44, (.30, -14, -18, -18)), (.56, (.05, 22, 18, 12)), (.74, (.10, -26, -34, -38)), (1, (.12, -30, -38, -44))))), 20)
    G.swing(('Idle', 'Walk', 'Hover', 'Stunned'), {'Walk': 1.}, .25, .004)
BBODY = [('Spine2', (0, 1.40, -.045), (.19, .20, .145)), ('Spine1', (0, 1.17, -.055), (.115, .14, .08)), ('Hips', (0, 1.01, -.06), (.13, .10, .10)), ('Head', (0, 1.78, .24), (.08, .08, .13))]
def dracula_beast(out):
    import gc
    G, P = beast_mesh(); gc.collect(); beast_clips(G); print('  arms in the trunk (a third of the size):', armcheck(G, BBODY, r=(.045, .035)) or 'none', flush=True); return save_(G, P, beast_paint(G), 'dracula_beast', 2048, out=out, q=86, grow_=BIG)
# ================================================================================================ furniture
def crest():
    """the house's crest out of the tapestry of the castle (textures/tr_dragonban.jpg): colour and where it is gold"""
    im = np.asarray(Image.open(os.path.join(MODELS, '..', 'textures', 'tr_dragonban.jpg')).convert('RGB').resize((840, 840), Image.LANCZOS)).astype(float) / 255; im = im[70:545, 110:730]; g = ndimage.gaussian_filter(np.clip((im[..., 0] - im[..., 2] - .16) * 6, 0, 1) * np.clip((im[..., 1] - .24) * 8, 0, 1), 1.2); wing = ndimage.gaussian_filter(((im.max(2) - im.min(2)) < .10).astype(float), 1.5)
    def f(u, v): y = np.clip(((1 - v) / 2 * (im.shape[0] - 1)).astype(int), 0, im.shape[0] - 1); x = np.clip(((u + 1) / 2 * (im.shape[1] - 1)).astype(int), 0, im.shape[1] - 1); ok = (np.abs(u) < 1) & (np.abs(v) < 1); return im[y, x], np.clip(g[y, x], 0, 1) * ok, np.clip(wing[y, x], 0, 1) * ok
    return f
def still(name, C, h, tris, paint, out, extra=(), size=1024, soft=.02):
    G = Rig(); G.plain = True; G.bone('Root', None, (0, 0, 0)); p = clay(G, C, h, tris, soft, 0, crease=48); print('  ', p.v.min(0).round(2), p.v.max(0).round(2)); return save_(G, [p] + [rigid(G, q, 'Root', part) for part, q in extra], paint, name, size, out=out)
def ebony(s, seed=0, along=(0, 1, 0)): p_wood(s, (22, 16, 18), (58, 42, 42), (116, 90, 80), seed, along); s.rough = np.full(s.n, .4)
def dracula_coffin(out):
    """closed; 2.5 m long (head at +z), 0.98 m wide, 0.74 m high, stands on the floor, middle at the origin"""
    C = Clay('Root', 'wood', .01); hw = lambda z, g=0.: np.interp(z, [-1.25, .62, 1.25], [.30, .47, .33]) + g
    def six(y0, y1, g, part, k=.006, taper=0.):
        c = Clay('Root', part, k); c.box((0, (y0 + y1) / 2, 0), (.6, (y1 - y0) / 2, 1.25 + g), k=k, r=.006)
        for m in (1, -1):
            for a, b in ((-1.25, .62), (.62, 1.25)): d = V(0, 0, b - a) + V(m * (hw(b) - hw(a)), 0, 0); n = unit(V(m * d[2], taper * 1.0, -m * d[0])); c.plane((m * (hw(a) + g), y0, a), n, .004, part)
        return c
    parts = [six(.0, .07, .035, 'wood'), six(.07, .47, -.015, 'wood'), six(.455, .50, .030, 'gold'), six(.50, .60, .012, 'wood', taper=.35), six(.60, .66, -.055, 'wood', taper=.5), six(.66, .690, -.115, 'velvet')]
    for i, c in enumerate(parts):
        if i: C.do(mc.PUSH); C.join(c); C.do(mc.POPU, .003)
        else: C.join(c)
    for m in (1, -1):
        for z in (-.75, -.05, .75):
            x = hw(z) - .008; C.box((m * x, .30, z), (.012, .045, .10), part='gold', k=.004); C.poly([(m * (x + .012), .30, z - .075), (m * (x + .055), .265, z - .055), (m * (x + .060), .255, z), (m * (x + .055), .265, z + .055), (m * (x + .012), .30, z + .075)], [.012] * 5, part='gold', k=.004)
        for z in (-1.22, .62, 1.22): x = hw(z) + .005; C.box((m * x, .26, z), (.022, .20, .022), part='gold', k=.004)
        for z in np.linspace(-1.05, 1.1, 8): C.ell((m * (hw(z) - .045), .612, z), (.012, .012, .012), part='gold', k=.002)
    cr = crest()
    def paint(s):
        X, N = s.X, s.N; ebony(s, 5, (0, 0, 1)); q = Skin('x', X, N); q.cv, q.cc = s.cv, s.cc; p_velvet(q, RED, 31, .4); v = s.is_('velvet') * (N[:, 1] > .5); s.col = mix(s.col, q.col, v); g = s.is_('gold'); _, a, w = cr(X[:, 0] / .30, (X[:, 2] - .42) / .32); top = (N[:, 1] > .8) * (X[:, 1] > .66); g = np.maximum(g, a * top); s.col = mix(s.col, c8(24, 22, 30), w * top * v); ln = np.minimum(np.abs(np.abs(X[:, 0]) - np.interp(X[:, 2], [-1.25, .62, 1.25], [.155, .325, .185])), np.abs(np.abs(X[:, 2]) - 1.105)); g = np.maximum(g, sm(.007, .004, ln) * top); cx = np.minimum(np.maximum(np.abs(X[:, 0]) - .016, np.abs(X[:, 2] + .52) - .30), np.maximum(np.abs(X[:, 2] + .36) - .016, np.abs(X[:, 0]) - .09)); q2 = Skin('x', X, N); q2.cv, q2.cc = s.cv, s.cc; p_gold(q2, 3); s.col = mix(s.col, q2.col, g); s.hgt += a * top * .004; s.rough = s.rough * (1 - g) + .3 * g; s.metal = g * .9; s.glow = s.col * .03
    return still('dracula_coffin', C, .0065, 3600, paint, out, size=2048)
def dracula_throne(out):
    """3.4 m high; seat 0.60 m high between z 0.08 and 0.62, faces +z; arms 0.79 m. The Count's 'Sit' fits when his origin is 0.70 m (22 units) in front of this origin, on the same floor"""
    C = Clay('Root', 'wood', .01); C.box((0, .05, .16), (.62, .05, .47), k=.004, r=.012); C.box((0, .12, .15), (.56, .03, .45), part='gold', k=.004, r=.008); C.box((0, .34, .33), (.42, .22, .27), k=.006, r=.012); C.box((0, .575, .345), (.315, .035, .275), part='velvet', k=.01, r=.030)
    C.box((0, 1.40, -.02), (.40, 1.30, .075), k=.006, r=.010); C.box((0, 1.50, .070), (.29, .82, .022), part='velvet', k=.008, r=.018)
    for m in (1, -1):
        C.box((m * .40, .44, .34), (.055, .33, .27), k=.004, r=.010); C.box((m * .39, .775, .36), (.075, .022, .32), k=.006, r=.018); C.ell((m * .39, .745, .675), (.062, .062, .062), part='gold', k=.010); [C.cap((m * .39 + x, .765, .69), (m * .39 + x * 1.2, .705, .735), .014, .005, part='gold', k=.004) for x in (-.035, 0, .035)]
        C.box((m * .47, 1.42, -.02), (.070, 1.36, .10), k=.004, r=.012); C.cone((m * .47, 2.86, -.02), .092, .080, .05, part='gold', k=.004); C.cone((m * .47, 3.10, -.02), .066, .004, .22, k=.003); C.ell((m * .47, 3.33, -.02), (.026, .036, .026), part='gold', k=.004)
        for y in (.86, 1.40, 1.94, 2.48): C.box((m * .47, y, -.02), (.080, .020, .110), part='gold', k=.003, r=.006)
        for k in range(4): a = 3.18 - .10 * k; C.cap((m * .47, a - .22, .03 + .010 * k), (m * .47, a - .19, .085 + .012 * k), .018, .004, part='gold', k=.004)
        C.poly([(m * .40, 2.45, .01), (m * .34, 2.80, .01), (m * .20, 3.08, .01), (0, 3.28, .01)], [.050, .046, .042, .038], part='gold', k=.006); C.poly([(m * .42, 2.62, -.02), (m * .60, 2.80, -.03), (m * .74, 3.08, -.05), (m * .70, 3.30, -.07)], [.040, .034, .022, .004], k=.02, sz=.5)
        C.poly([(m * .30, 2.42, .04), (m * .25, 2.62, .04), (m * .13, 2.80, .04), (0, 2.92, .04)], [.018] * 4, part='gold', k=.004)
    for a, b, c in ((2.45, 2.85, .30), (2.75, 3.10, .17)): C.box((0, (a + b) / 2, -.02), (c, (b - a) / 2, .06), k=.03, r=.01)
    C.cap((0, 3.24, -.01), (0, 3.36, -.01), .036, .010, part='gold', k=.01); C.ell((0, 2.62, .055), (.060, .078, .030), part='gem', k=.004); C.ring((0, 2.62, .050), (.085, .085), .012, .012, part='gold', k=.004, R=rot(x=90)); cr = crest()
    def paint(s):
        X, N = s.X, s.N; ebony(s, 5); q = Skin('x', X, N); q.cv, q.cc = s.cv, s.cc; p_velvet(q, RED, 31, .4); v = s.is_('velvet'); s.col = mix(s.col, q.col * (1 + .25 * damask(X, X[:, 0], .5))[:, None], v); f = (N[:, 2] > .6) * (X[:, 2] > .05) * v; _, a, w = cr(X[:, 0] / .27, (X[:, 1] - 1.86) / .30); g = np.maximum(s.is_('gold'), a * f); s.col = mix(s.col, c8(24, 22, 30), w * f); e = np.minimum(.29 - np.abs(X[:, 0]), .82 - np.abs(X[:, 1] - 1.50)); g = np.maximum(g, f * sm(.35, .6, np.sin(np.where(.29 - np.abs(X[:, 0]) < .82 - np.abs(X[:, 1] - 1.5), X[:, 1], X[:, 0]) * 130)) * sm(.010, .006, np.abs(e - .022))); wood = s.is_('wood'); pan = sm(.0055, .003, np.abs(((X[:, 1] * 3.7) % 1 - .5) / 3.7 * 1.)) * (np.abs(X[:, 0]) > .41) * (X[:, 1] > .9) * wood; s.hgt -= pan * .004; s.col = s.col * (1 - .4 * pan)[:, None]; q2 = Skin('x', X, N); q2.cv, q2.cc = s.cv, s.cc; p_gold(q2, 3); s.col = mix(s.col, q2.col, g); s.hgt += a * f * .004; s.rough = s.rough * (1 - g) + .3 * g; s.metal = g * .9; gm = s.is_('gem'); s.col = mix(s.col, c8(200, 14, 22), gm); s.glow = s.col * .03 + gm[:, None] * c8(170, 10, 12)
    return still('dracula_throne', C, .0085, 5200, paint, out, size=2048)
if __name__ == '__main__':
    a = sys.argv[1:]; out = MODELS
    if '--out' in a: i = a.index('--out'); out = a[i + 1]; del a[i:i + 2]
    for n in a or ('dracula_count', 'dracula_beast', 'dracula_coffin', 'dracula_throne'): globals()[n](out)
