#!/usr/bin/env python3
"""The ordinary monsters of the Duskmarch (2025-12-28).  python3 -B make_creatures.py [models dir] [names ...] [--preview dir] [--check]
Every creature is one function. What happens to it:
  sculpt   Clay: a list of soft shapes (capsules, ellipsoids, boxes, rings, cuts), each belonging to a bone and to a part for the painter
           skin of a few hundred thousand triangles -> a light mesh of a few thousand. Bodies the game already has can be taken over, too (Take)
  bake     everything is unwrapped into one picture and painted by functions of the place (paint_*): colour, normal map with the fine detail that
           the light mesh has lost, one small picture for roughness / metal, one for what shines by itself. One material = one draw call
  move     Rig: own bones and clips with inverse kinematics, or the bones and clips of player_m / player_f / skeleton_m with changes on top;
           capes, skirts, hair are chains of bones that are simulated over each clip and baked into it
Metres, y up, facing +z, the creature's left is +x, feet at y 0. Needs numpy scipy numba Pillow scikit-image fast-simplification xatlas.
Always the same result: every random number comes from a fixed seed."""
import io, json, math, os, sys, time
sys.dont_write_bytecode = True
os.environ.setdefault('NUMBA_CACHE_DIR', '/tmp/tremor_numba'); os.environ.setdefault('NUMBA_NUM_THREADS', '2')
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [os.path.join(HERE, '..', 'monsters')]
try: import resource; resource.setrlimit(resource.RLIMIT_DATA, (1900 << 20, 1900 << 20))                          # other people work on this machine, too
except Exception: pass
import numpy as np
from numba import njit
from PIL import Image
from scipy import ndimage
from scipy.sparse import coo_matrix, diags
from scipy.spatial import cKDTree
from glbkit import Glb, trs
MODELS = os.path.normpath(os.path.join(HERE, '..', '..', '..', 'models'))
V = lambda *a: np.array(a, float)
unit = lambda v: np.asarray(v, float) / (np.linalg.norm(v) + 1e-12)
nrm = lambda v: v / (np.linalg.norm(v, axis=-1, keepdims=True) + 1e-12)
c8 = lambda *q: np.array(q, float) / 255.
MIR = np.array([-1., 1, 1])
def rot(x=0, y=0, z=0):
    """degrees; first z, then x, then y"""
    x, y, z = math.radians(x), math.radians(y), math.radians(z); cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
    return np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]) @ np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]) @ np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
def axrot(a, deg):
    a = unit(a); t = math.radians(deg); K = np.array([[0, -a[2], a[1]], [a[2], 0, -a[0]], [-a[1], a[0], 0]]); return np.eye(3) + math.sin(t) * K + (1 - math.cos(t)) * K @ K
def between(a, b):
    """shortest turn from direction a to direction b"""
    a, b = unit(a), unit(b); c = float(a @ b); v = np.cross(a, b); s = np.linalg.norm(v)
    if s < 1e-8: return np.eye(3) if c > 0 else axrot(np.cross(a, [1, 0, 0] if abs(a[0]) < .9 else [0, 1, 0]), 180)
    return axrot(v, math.degrees(math.atan2(s, c)))
def look(d, up=(0, 1, 0)):
    """turn whose z axis looks along d"""
    d = unit(d); x = np.cross(up, d); x = unit(x) if np.linalg.norm(x) > 1e-6 else V(1, 0, 0); return np.stack([x, np.cross(d, x), d], 1)
def quats(M):
    """n x 3 x 3 -> n x 4 (xyzw), neighbours on the same side"""
    M = np.asarray(M); q = np.empty((len(M), 4)); t = M[:, 0, 0] + M[:, 1, 1] + M[:, 2, 2]
    K = np.empty((len(M), 4, 4)); a = M
    K[:, 0] = np.stack([a[:, 0, 0] - a[:, 1, 1] - a[:, 2, 2], a[:, 0, 1] + a[:, 1, 0], a[:, 0, 2] + a[:, 2, 0], a[:, 2, 1] - a[:, 1, 2]], 1)
    K[:, 1] = np.stack([a[:, 0, 1] + a[:, 1, 0], a[:, 1, 1] - a[:, 0, 0] - a[:, 2, 2], a[:, 1, 2] + a[:, 2, 1], a[:, 0, 2] - a[:, 2, 0]], 1)
    K[:, 2] = np.stack([a[:, 0, 2] + a[:, 2, 0], a[:, 1, 2] + a[:, 2, 1], a[:, 2, 2] - a[:, 0, 0] - a[:, 1, 1], a[:, 1, 0] - a[:, 0, 1]], 1)
    K[:, 3] = np.stack([a[:, 2, 1] - a[:, 1, 2], a[:, 0, 2] - a[:, 2, 0], a[:, 1, 0] - a[:, 0, 1], t], 1)
    w, v = np.linalg.eigh(K); q = v[:, :, 3].copy(); q[0] *= 1 if q[0, 3] >= 0 else -1
    for i in range(1, len(q)):
        if q[i] @ q[i - 1] < 0: q[i] = -q[i]
    return q
def qmat(q):
    x, y, z, w = np.moveaxis(np.asarray(q, float), -1, 0)
    return np.stack([np.stack([1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], -1), np.stack([2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], -1), np.stack([2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)], -1)], -2)
def ortho(M): u, _, vt = np.linalg.svd(M); return u @ vt
def rmix(A, B, w):
    """a share w of the way from turn A to turn B"""
    if w <= 0: return A
    if w >= 1: return B
    q = quats(np.stack([A, B])); d = min(1., max(-1., float(q[0] @ q[1]))); th = math.acos(d)
    if th < 1e-5: return B
    return qmat((q[0] * math.sin((1 - w) * th) + q[1] * math.sin(w * th)) / math.sin(th))
ease = lambda t: (lambda t: t * t * (3 - 2 * t))(min(max(t, 0.), 1.))
sm = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((np.asarray(x, float) - a) / (b - a), 0, 1))
S = lambda t, k=1, o=0.: math.sin(2 * math.pi * (t * k + o))
def keys(t, *K):
    """value at t from (time, value) pairs, eased in between; values may be tuples"""
    if t <= K[0][0]: return np.array(K[0][1], float)
    for (a, u), (b, v) in zip(K, K[1:]):
        if t <= b: q = ease((t - a) / (b - a + 1e-9)); return np.array(u, float) * (1 - q) + np.array(v, float) * q
    return np.array(K[-1][1], float)
def spline(P, n):
    """n points on a smooth curve through P (Catmull-Rom), evenly spread"""
    P = np.asarray(P, float); Q = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]]); o = []
    for i in range(1, len(Q) - 2):
        t = np.linspace(0, 1, 16, endpoint=False)[:, None]; a, b, c, d = Q[i - 1:i + 3]; o.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3))
    o = np.vstack(o + [P[-1:]]); s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(o[:, :3], axis=0), axis=1))]; u = np.linspace(0, s[-1], n); return np.stack([np.interp(u, s, o[:, k]) for k in range(o.shape[1])], 1)

# ------------------------------------------------------------------------------------------------ noise in space (no seams on the skin)
@njit(cache=True)
def _h(i, j, k, s):
    n = (i * 73856093) ^ (j * 19349663) ^ (k * 83492791) ^ (s * 2654435761); n &= 0xffffffff
    n = ((n >> 16) ^ n) * 0x45d9f3b & 0xffffffff; n = ((n >> 16) ^ n) * 0x45d9f3b & 0xffffffff; n = (n >> 16) ^ n
    return (n & 0xffffff) / 16777216.
@njit(cache=True)
def _vn(x, y, z, s):
    i = math.floor(x); j = math.floor(y); k = math.floor(z); a = x - i; b = y - j; c = z - k; i = int(i); j = int(j); k = int(k)
    a = a * a * a * (a * (a * 6 - 15) + 10); b = b * b * b * (b * (b * 6 - 15) + 10); c = c * c * c * (c * (c * 6 - 15) + 10)
    p = _h(i, j, k, s) * (1 - a) + _h(i + 1, j, k, s) * a; q = _h(i, j + 1, k, s) * (1 - a) + _h(i + 1, j + 1, k, s) * a
    r = _h(i, j, k + 1, s) * (1 - a) + _h(i + 1, j, k + 1, s) * a; t = _h(i, j + 1, k + 1, s) * (1 - a) + _h(i + 1, j + 1, k + 1, s) * a
    return (p * (1 - b) + q * b) * (1 - c) + (r * (1 - b) + t * b) * c
@njit(cache=True)
def _fbm(P, f, s, o):
    out = np.empty(len(P), np.float32)
    for i in range(len(P)):
        v = 0.; a = 1.; t = 0.; q = f
        for k in range(o): v += a * _vn(P[i, 0] * q + 17.3 * k, P[i, 1] * q + 5.1 * k, P[i, 2] * q + 9.7 * k, s + k); t += a; a *= .55; q *= 2.03
        out[i] = v / t
    return out
def fbm(X, scale, seed=0, oct=4):
    """clouds, 0..1, mean .5; scale = blobs per metre"""
    return _fbm(np.ascontiguousarray(X, np.float64), float(scale), seed, oct).astype(float)
@njit(cache=True)
def _cells(P, f, s):
    n = len(P); d1 = np.empty(n, np.float32); d2 = np.empty(n, np.float32); idc = np.empty(n, np.float32)
    for m in range(n):
        x, y, z = P[m, 0] * f, P[m, 1] * f, P[m, 2] * f; i = int(math.floor(x)); j = int(math.floor(y)); k = int(math.floor(z)); a = 9.; b = 9.; c = 0.
        for u in range(i - 1, i + 2):
            for v in range(j - 1, j + 2):
                for w in range(k - 1, k + 2):
                    d = math.sqrt((u + _h(u, v, w, s) - x) ** 2 + (v + _h(u, v, w, s + 1) - y) ** 2 + (w + _h(u, v, w, s + 2) - z) ** 2)
                    if d < a: b = a; a = d; c = _h(u, v, w, s + 3)
                    elif d < b: b = d
        d1[m] = a; d2[m] = b; idc[m] = c
    return d1, d2, idc
def cells(X, scale, seed=0):
    """distance to the nearest and second nearest of random points, and a number per cell"""
    a, b, c = _cells(np.ascontiguousarray(X, np.float64), float(scale), seed); return a.astype(float), b.astype(float), c.astype(float)
def ridge(X, scale, seed=0, w=.05, oct=3, warp=.0):
    """thin winding lines (cracks, veins): 1 on the line"""
    if warp: X = X + warp * np.stack([fbm(X, scale * 2, seed + k + 40, 2) - .5 for k in range(3)], -1)
    return np.clip(1 - np.abs(fbm(X, scale, seed, oct) - .5) / w, 0, 1)
@njit(cache=True)
def _strand(P, D, f, s, L, n):
    """white noise drawn out along the direction D of each place: hair, fur, wood"""
    out = np.empty(len(P), np.float32)
    for i in range(len(P)):
        v = 0.
        for k in range(n):
            t = (k / (n - 1) - .5) * L; v += _vn((P[i, 0] + D[i, 0] * t) * f, (P[i, 1] + D[i, 1] * t) * f, (P[i, 2] + D[i, 2] * t) * f, s)
        out[i] = v / n
    return out
def strands(X, D, scale, seed=0, length=.03, n=10):
    """0..1 with mean .5: scale = hairs per metre, D = where they point"""
    v = _strand(np.ascontiguousarray(X, np.float64), np.ascontiguousarray(nrm(D), np.float64), float(scale), seed, float(length), n).astype(float); return np.clip((v - .5) * math.sqrt(n) * .62 + .5, 0, 1)
def ramp(x, *stops):
    """colours 0..255 along x: (place, (r, g, b)), ..."""
    x = np.asarray(x); xs = [s[0] for s in stops]; return np.stack([np.interp(x, xs, [s[1][k] / 255. for s in stops]) for k in range(3)], -1)
def mix(a, b, m): m = np.clip(m, 0, 1); m = m[..., None] if np.ndim(m) == 1 else m; return a * (1 - m) + b * m

# ------------------------------------------------------------------------------------------------ Clay
# an op is (what, shape, bone, part) with 20 numbers: turn to its own axes 0-8, place 9-11, softness 12, spare 13, sizes 14-19
U, CUT, AND, ONION, GROW, PUSH, POPU, POPC, POPI, NOISE = range(10)
@njit(cache=True)
def _shape(t, q, i, x, y, z):
    dx = x - q[i, 9]; dy = y - q[i, 10]; dz = z - q[i, 11]
    X = q[i, 0] * dx + q[i, 1] * dy + q[i, 2] * dz; Y = q[i, 3] * dx + q[i, 4] * dy + q[i, 5] * dz; Z = q[i, 6] * dx + q[i, 7] * dy + q[i, 8] * dz
    a = q[i, 14]; b = q[i, 15]; c = q[i, 16]; d = q[i, 17]; e = q[i, 18]; f = q[i, 19]
    if t == 0:                                                              # capsule along y: length, radius at both ends, squash x z
        u = min(max(Y, 0.), a); r = b + (c - b) * (u / a if a > 0 else 0.); ex = X / d; ez = Z / e; ey = Y - u; l = math.sqrt(ex * ex + ey * ey + ez * ez)
        if l < 1e-9: return -r * min(d, e)
        return (l - r) / max(math.sqrt((ex / d) ** 2 + ey * ey + (ez / e) ** 2) / l, 1e-6)
    if t == 1:                                                              # ellipsoid
        ex = X / a; ey = Y / b; ez = Z / c; l = math.sqrt(ex * ex + ey * ey + ez * ez); g = math.sqrt((ex / a) ** 2 + (ey / b) ** 2 + (ez / c) ** 2)
        return l * (l - 1) / g if l > 1e-9 else -min(a, min(b, c))
    if t == 2:                                                              # box: half sizes, rounding, x z size at the top against the bottom
        s = min(max((Y + b) / (2 * b), 0.), 1.); u = abs(X) - (a * (1 + (e - 1) * s) - d); v = abs(Y) - (b - d); w = abs(Z) - (c * (1 + (f - 1) * s) - d)
        return math.sqrt(max(u, 0.) ** 2 + max(v, 0.) ** 2 + max(w, 0.) ** 2) + min(max(u, max(v, w)), 0.) - d
    if t == 3:                                                              # ring round y: radii x z, half thickness, half height, rounding (< 0: round section), slope outwards per height
        l = math.sqrt(X * X + Z * Z); k = min(a, b) if l < 1e-9 else 1 / math.sqrt((X / l / a) ** 2 + (Z / l / b) ** 2); u = l - k - f * Y
        if e >= 0:
            u = abs(u) - (c - e); v = abs(Y) - (d - e); return math.sqrt(max(u, 0.) ** 2 + max(v, 0.) ** 2) + min(max(u, v), 0.) - e
        m = math.sqrt((u / c) ** 2 + (Y / d) ** 2); return m * (m - 1) / max(math.sqrt((u / c / c) ** 2 + (Y / d / d) ** 2), 1e-6) if m > 1e-9 else -min(c, d)
    if t == 4:                                                              # cone / cylinder along y: radius bottom, top, half height, rounding, squash x z
        s = min(max((Y + c) / (2 * c), 0.), 1.); u = (math.sqrt((X / e) ** 2 + (Z / f) ** 2) - (a + (b - a) * s - d)) * min(e, f); v = abs(Y) - (c - d)
        return math.sqrt(max(u, 0.) ** 2 + max(v, 0.) ** 2) + min(max(u, v), 0.) - d
    return Y                                                                # half space under its own y
@njit(cache=True)
def _eval(op, q, act, na, x, y, z):
    d = 1e3; w = -1; S0 = 1e3; S1 = 1e3; w0 = -1; w1 = -1; sp = 0
    for m in range(na):
        i = act[m]; o = op[i, 0]; k = q[i, 12]
        if o == ONION: d = abs(d) - k; continue
        if o == GROW: d -= k; continue
        if o == PUSH:
            if sp == 0: S0 = d; w0 = w
            else: S1 = d; w1 = w
            sp += 1; d = 1e3; w = -1; continue
        if o == NOISE:
            if abs(d) < .06: d -= q[i, 14] * (_vn(x * q[i, 15], y * q[i, 15], z * q[i, 15], int(q[i, 16])) + .5 * _vn(x * q[i, 15] * 2.1, y * q[i, 15] * 2.1, z * q[i, 15] * 2.1, int(q[i, 16]) + 1) - .75)
            continue
        if o >= POPU:
            f = d; wf = w; sp -= 1
            if sp == 0: d = S0; w = w0
            else: d = S1; w = w1
            o -= POPU
        else: f = _shape(op[i, 1], q, i, x, y, z); wf = i
        if o == 0:
            h = max(k - abs(d - f), 0.) / k if k > 0 else 0.
            if f < d: w = wf
            d = min(d, f) - h * h * k * .25
        else:
            if o == 1: f = -f
            h = max(k - abs(d - f), 0.) / k if k > 0 else 0.
            if f > d: w = wf
            d = max(d, f) + h * h * k * .25
    return d, w
@njit(cache=True)
def _points(op, q, P):
    n = len(P); D = np.empty(n, np.float32); W = np.empty(n, np.int32); act = np.arange(len(op))
    for i in range(n): D[i], W[i] = _eval(op, q, act, len(op), P[i, 0], P[i, 1], P[i, 2])
    return D, W
@njit(cache=True)
def _group(op, q, lab, nl, P):
    """distance of every place to the nearest shape of each group (bone or part)"""
    D = np.full((len(P), nl), 1e3, np.float32)
    for i in range(len(P)):
        for m in range(len(op)):
            if op[m, 0] <= CUT and lab[m] >= 0:
                f = _shape(op[m, 1], q, m, P[i, 0], P[i, 1], P[i, 2])
                if op[m, 0] == CUT: f = abs(f)
                if f < D[i, lab[m]]: D[i, lab[m]] = f
    return D
@njit(cache=True)
def _grid(op, q, bb, lo, h, n0, n1, n2, reach):
    D = np.empty((n0, n1, n2), np.float32); B = 8; allact = np.arange(len(op)); act = np.empty(len(op), np.int64); half = B * h * .5 * 1.7321
    for a in range(0, n0, B):
        for b in range(0, n1, B):
            for c in range(0, n2, B):
                x = lo[0] + (a + B * .5) * h; y = lo[1] + (b + B * .5) * h; z = lo[2] + (c + B * .5) * h; d, w = _eval(op, q, allact, len(op), x, y, z); near = abs(d) < half * 1.6 + reach
                if near:
                    na = 0
                    for i in range(len(op)):
                        if op[i, 0] == U or op[i, 0] == CUT:
                            m = half + bb[i, 6]
                            if x + m < bb[i, 0] or x - m > bb[i, 3] or y + m < bb[i, 1] or y - m > bb[i, 4] or z + m < bb[i, 2] or z - m > bb[i, 5]: continue
                        act[na] = i; na += 1
                for i in range(a, min(a + B, n0)):
                    for j in range(b, min(b + B, n1)):
                        for k in range(c, min(c + B, n2)):
                            if near: d, w = _eval(op, q, act, na, lo[0] + i * h, lo[1] + j * h, lo[2] + k * h)
                            D[i, j, k] = min(max(d, -.3), .3)
    return D
@njit(cache=True)
def _tri(D, lo, h, P):
    """the grid between its points"""
    o = np.empty(len(P), np.float32); n = D.shape
    for m in range(len(P)):
        x = (P[m, 0] - lo[0]) / h; y = (P[m, 1] - lo[1]) / h; z = (P[m, 2] - lo[2]) / h; i = int(min(max(x, 0.), n[0] - 2.001)); j = int(min(max(y, 0.), n[1] - 2.001)); k = int(min(max(z, 0.), n[2] - 2.001)); a = min(max(x - i, 0.), 1.); b = min(max(y - j, 0.), 1.); c = min(max(z - k, 0.), 1.)
        o[m] = (((D[i, j, k] * (1 - a) + D[i + 1, j, k] * a) * (1 - b) + (D[i, j + 1, k] * (1 - a) + D[i + 1, j + 1, k] * a) * b) * (1 - c) + ((D[i, j, k + 1] * (1 - a) + D[i + 1, j, k + 1] * a) * (1 - b) + (D[i, j + 1, k + 1] * (1 - a) + D[i + 1, j + 1, k + 1] * a) * b) * c)
    return o
f64 = lambda a: np.ascontiguousarray(a, np.float64)
class Grid:
    def __init__(s, D, lo, h): s.D, s.lo, s.h = D, f64(lo), h
    def at(s, P): return _tri(s.D, s.lo, s.h, f64(P)).astype(float)
    def grad(s, P, e=None): e = e or s.h; return nrm(np.stack([s.at(P + v) - s.at(P - v) for v in np.eye(3) * e], 1))

def swap(b): return b.replace('Left', '#').replace('Right', 'Left').replace('#', 'Right') if b and ('Left' in b or 'Right' in b) else (b[:-2] + ('.R' if b[-1] == 'L' else '.L') if b and b[-2:] in ('.L', '.R') else b)
class Clay:
    """soft shapes joined one after the other. k: how softly it runs into what is there already"""
    def __init__(s, bone=None, part='skin', k=.02): s.o = []; s.bone, s.part, s.k = bone, part, k; s._p = None
    def _add(s, o, shape, c, R, prm, half, bone=None, part=None, k=None):
        s._p = None; s.o.append(dict(o=o, s=shape, c=np.array(c, float), R=np.array(R, float), p=list(prm) + [0.] * (6 - len(prm)), half=half, b=bone or s.bone, w=part or s.part, k=s.k if k is None else k)); return s
    def cap(s, a, b, ra, rb=None, bone=None, part=None, k=None, sx=1., sz=1., side=(1, 0, 0), o=U):
        a, b = np.array(a, float), np.array(b, float); rb = ra if rb is None else rb; L = np.linalg.norm(b - a); y = unit(b - a) if L > 1e-9 else V(0, 1, 0); x = np.array(side, float) - y * (y @ np.array(side, float)); x = unit(x) if np.linalg.norm(x) > 1e-3 else unit(np.cross(y, [0, 0, 1.])); m = max(ra, rb)
        return s._add(o, 0, a, np.stack([x, y, np.cross(x, y)]), (max(L, 1e-6), ra, rb, sx, sz), ((-m * sx, -ra, -m * sz), (m * sx, L + rb, m * sz)), bone, part, k)
    def poly(s, pts, rad, **q):
        for a, b, ra, rb in zip(pts, pts[1:], rad, rad[1:]): s.cap(a, b, ra, rb, **q)
        return s
    def ell(s, c, r, bone=None, part=None, k=None, R=None, o=U): r = np.array(r, float); return s._add(o, 1, c, np.eye(3) if R is None else R.T, r, (-r, r), bone, part, k)
    def box(s, c, h, bone=None, part=None, k=None, R=None, r=.01, top=(1, 1), o=U): h = np.array(h, float); m = h * [max(1, top[0]), 1, max(1, top[1])]; return s._add(o, 2, c, np.eye(3) if R is None else R.T, (*h, min(r, h.min()), *top), (-m, m), bone, part, k)
    def ring(s, c, r, t, h, bone=None, part=None, k=None, R=None, r_=.002, slope=0., o=U): m = V(max(r) + t + abs(slope) * h, h, max(r) + t + abs(slope) * h); return s._add(o, 3, c, np.eye(3) if R is None else R.T, (r[0], r[1], t, h, min(r_, t, h), slope), (-m, m), bone, part, k)
    def cone(s, c, r0, r1, h, bone=None, part=None, k=None, R=None, r=.002, sx=1., sz=1., o=U): m = V(max(r0, r1) * sx, h, max(r0, r1) * sz); return s._add(o, 4, c, np.eye(3) if R is None else R.T, (r0, r1, h, r, sx, sz), (-m, m), bone, part, k)
    def plane(s, p, n, k=.0, part=None, o=AND):
        """keeps what is behind the plane (n points to what goes away)"""
        y = unit(n); x = unit(np.cross(y, [0, 0, 1.] if abs(y[2]) < .9 else [1., 0, 0])); return s._add(o, 5, p, np.stack([x, y, np.cross(x, y)]), (), None, None, part, k)
    def do(s, o, k=0., prm=()): return s._add(o, 0, (0, 0, 0), np.eye(3), prm, None, k=k)
    def push(s): return s.do(PUSH)
    def shell(s, t): return s.do(ONION, t)
    def grow(s, t): return s.do(GROW, t)
    def noise(s, amp, f, seed=0): return s.do(NOISE, 0, (amp, f, seed))
    def join(s, other): s._p = None; s.o += [dict(q) for q in other.o]; return s
    def mirror(s, i0=0):
        s._p = None
        for q in s.o[i0:]:
            n = dict(q); n['c'] = q['c'] * MIR; n['R'] = q['R'] * MIR; n['b'] = swap(q['b']); s.o.append(n)
        return s
    def prog(s):
        if s._p is None:
            s.bones = sorted({q['b'] for q in s.o if q['b'] and q['o'] == U}); s.parts = sorted({q['w'] for q in s.o if q['s'] <= 4 and q['o'] <= AND and q['half'] is not None}); n = len(s.o); op = np.zeros((n, 2), np.int64); q = np.zeros((n, 20)); bb = np.zeros((n, 7)); lb = np.full(n, -1); lp = np.full(n, -1)
            for i, u in enumerate(s.o):
                op[i] = u['o'], u['s']; q[i, :9] = u['R'].ravel(); q[i, 9:12] = u['c']; q[i, 12] = u['k']; q[i, 14:] = u['p']
                if u['half'] is not None:
                    a, b = u['half']; C = np.array([[(a, b)[x][0], (a, b)[y][1], (a, b)[z][2]] for x in (0, 1) for y in (0, 1) for z in (0, 1)]) @ u['R'] + u['c']; bb[i, :3] = C.min(0); bb[i, 3:6] = C.max(0); bb[i, 6] = u['k'] + .012; lp[i] = s.parts.index(u['w'])
                    if u['o'] == U and u['b']: lb[i] = s.bones.index(u['b'])
            s._p = (op, q, bb, lb, lp)
        return s._p
    def d(s, P): op, q = s.prog()[:2]; return _points(op, q, f64(P))[0].astype(float)
    def box_(s): op, q, bb, _, _ = s.prog(); m = np.array([u['o'] == U for u in s.o]); return bb[m, :3].min(0), bb[m, 3:6].max(0)
    def grid(s, h, bump=None, pad=.012):
        op, q, bb, _, _ = s.prog(); lo, hi = s.box_(); lo = lo - pad - 3 * h; hi = hi + pad + 3 * h; n = np.ceil((hi - lo) / h).astype(int) + 1; D = _grid(op, q, bb, f64(lo), h, *map(int, n), .02 + 3 * h)
        if bump: I = np.argwhere(np.abs(D) < 4 * h + .012); D[tuple(I.T)] -= np.asarray(bump(lo + I * h), 'f4')
        return Grid(D, lo, h)
    def weights(s, v, soft):
        op, q, _, lb, _ = s.prog(); D = _group(op, q, lb, len(s.bones), f64(v)).astype(float); w = np.exp(-(D - D.min(1, keepdims=True)) / soft); return s.bones, w / w.sum(1, keepdims=True)
    def labels(s, v, soft=.003):
        """soft share of every part at a place, and the distance to each"""
        op, q, _, _, lp = s.prog(); D = _group(op, q, lp, len(s.parts), f64(v)).astype(float); w = np.exp(-(D - D.min(1, keepdims=True)) / soft); return dict(zip(s.parts, (w / w.sum(1, keepdims=True)).T)), dict(zip(s.parts, D.T))

# ------------------------------------------------------------------------------------------------ pieces: the light meshes that make up a creature
def smoothw(f, W, n):
    """lets the weights run along the skin"""
    m = len(W); e = np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]); A = coo_matrix((np.ones(2 * len(e)), (np.r_[e[:, 0], e[:, 1]], np.r_[e[:, 1], e[:, 0]])), (m, m)).tocsr(); A.data[:] = 1; A = diags(1 / np.maximum(np.asarray(A.sum(1)).ravel(), 1)) @ A
    for _ in range(n): W = .5 * W + .5 * (A @ W)
    return W
def facen(v, f): return np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
def vertn(v, f):
    n = np.zeros_like(v); fn = facen(v, f)
    for k in range(3): np.add.at(n, f[:, k], fn)
    return nrm(n)
def reduce_(v, f, tris, focus=()):
    """fewer triangles; focus: (centre, radius, factor) places that keep more of them"""
    import fast_simplification
    v = np.asarray(v, float); P = v.copy(); sc = np.ones(len(v))
    for c, r, k in focus: w = sm(r * 1.35, r * .8, np.linalg.norm(v - c, axis=1)); P = P + (w * (k - 1))[:, None] * (v - c); sc = sc * (1 + w * (k - 1))
    if len(f) > tris:
        o = P.mean(0); Q, F = fast_simplification.simplify((P - o).astype('f4'), f.astype('i4'), target_count=int(tris), agg=5); Q = Q.astype(float) + o; F = F.astype(int)
        if len(focus): i = cKDTree(P).query(Q)[1]; q = v[i] + (Q - P[i]) / sc[i][:, None]
        else: q = Q
    else: q, F = v, f
    ar = np.linalg.norm(facen(q, F), axis=1); F = F[ar > 1e-10]; u, inv = np.unique(F, return_inverse=True); return q[u], inv.reshape(-1, 3)
def sheet(P, close=False):
    """grid of points (rows x columns x 3) -> points, triangles, place on the sheet in metres. Seen from the side where rows go down and columns to the right"""
    P = np.asarray(P, float); a, b = P.shape[:2]; n = b if close else b - 1; f = []
    for i in range(a - 1):
        for k in range(n): u = i * b + k; w = i * b + (k + 1) % b; f += [[u, u + b, w + b], [u, w + b, w]]
    t = np.zeros((a, b)); t[1:] = np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=2), 0); s = np.zeros((a, b)); s[:, 1:] = np.cumsum(np.linalg.norm(np.diff(P, axis=1), axis=2), 1); return P.reshape(-1, 3), np.array(f), np.stack([s.ravel(), t.ravel()], 1)
def tube(P, rad, sides=6, flat=1., side=None, tip=False):
    """a hose through points; flat: how thick it is across `side`. The last ring may be a point (tip)"""
    P = np.asarray(P, float); n = len(P); rad = np.broadcast_to(rad, n); R = []; u = None
    for i in range(n):
        d = unit(P[min(i + 1, n - 1)] - P[max(i - 1, 0)]); u = (np.array(side, float) if side is not None else np.cross(d, [0, 0, 1.] if abs(d[2]) < .9 else [1., 0, 0])) if u is None else u; u = unit(u - d * (u @ d)); w = np.cross(d, u); a = -np.arange(sides) * 2 * np.pi / sides; R.append(P[i] + rad[i] * (np.cos(a)[:, None] * u + flat * np.sin(a)[:, None] * w))
    v, f, st = sheet(np.array(R), True); m = len(v); v = np.vstack([v, P[:1], P[-1:]]); st = np.vstack([st, st[:1], st[-1:]]); f = f.tolist()
    for k in range(sides): f.append([(k + 1) % sides, k, m][::-1]); f.append([(n - 1) * sides + k, (n - 1) * sides + (k + 1) % sides, m + 1][::-1])
    f = np.array(f); fn = facen(v, f)
    if (fn * (v[f].mean(1) - P[np.argmin(((v[f].mean(1)[:, None] - P[None]) ** 2).sum(-1), 1)])).sum() < 0: f = f[:, ::-1]
    return v, f, st
def merge(L):
    v = []; f = []; t = []; o = 0
    for q in L: v.append(q[0]); f.append(np.asarray(q[1]) + o); t.append(q[2] if len(q) > 2 else np.zeros((len(q[0]), 2))); o += len(q[0])
    return np.concatenate(v), np.concatenate(f), np.concatenate(t)
class Hi:
    """what a taken over mesh looked like in full: colour and normal at dense points"""
    def __init__(s, v, f, n, uv=None, img=None, step=.0016, seed=1):
        ar = np.linalg.norm(facen(v, f), axis=1) / 2; step = max(step, math.sqrt(ar.sum() / 1.2e6)); r = np.random.default_rng(seed); k = np.maximum(1, np.round(ar / step ** 2)).astype(int); T = np.repeat(np.arange(len(f)), k); a, b = r.random(len(T)), r.random(len(T)); m = a + b > 1; a[m], b[m] = 1 - a[m], 1 - b[m]; B = np.stack([1 - a - b, a, b], 1); at = lambda q: (q[f[T]] * B[..., None]).sum(1)
        s.X = at(v); s.N = nrm(at(n)); s.C = None; s.t = cKDTree(s.X)
        if img is not None: h, w = img.shape[:2]; q = at(uv); s.C = img[np.clip((q[:, 1] % 1 * h).astype(int), 0, h - 1), np.clip((q[:, 0] % 1 * w).astype(int), 0, w - 1)] / 255.
class Piece:
    def __init__(s, v, f, W, part, hi=None, st=None, n=None, back=False, dens=1., crease=62, tint=None): s.v, s.f, s.W, s.part, s.hi, s.st, s.n, s.back, s.dens, s.crease, s.tint = np.asarray(v, float), np.asarray(f, int), W, part, hi, st, n, back, dens, crease, tint
def ico_(sub):
    """a ball of triangles, radius 1"""
    t = (1 + 5 ** .5) / 2; v = nrm(np.array([[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t], [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]], float)); f = np.array([[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]])
    for _ in range(sub):
        e = np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), 1); u, i = np.unique(e, axis=0, return_inverse=True); i = i.ravel() + len(v); n = len(f); v = np.vstack([v, nrm(v[u].mean(1))]); a, b, c = i[:n], i[n:2 * n], i[2 * n:]; f = np.concatenate([np.stack([f[:, 0], a, c], 1), np.stack([f[:, 1], b, a], 1), np.stack([f[:, 2], c, b], 1), np.stack([a, b, c], 1)])
    return v, f

# ------------------------------------------------------------------------------------------------ bones and clips
# a pose is, for every bone, a turn d away from the resting pose (seen from its parent) and a shift t; so all bones behave as if they lay straight in the world,
# also those of player_m, whose own axes (B) only matter when the file is written (weapons hang on the axes of RightHand / LeftHand, cl_player.qc)
MIX = 'Hips Spine Spine1 Spine2 Neck Head LeftShoulder LeftArm LeftForeArm LeftHand LeftUpLeg LeftLeg LeftFoot LeftToeBase RightShoulder RightArm RightForeArm RightHand RightUpLeg RightLeg RightFoot RightToeBase'.split()
@njit(cache=True)
def _between(a0, a1, a2, b0, b1, b2, D, O):
    """O = shortest turn a -> b, times D"""
    la = math.sqrt(a0 * a0 + a1 * a1 + a2 * a2) + 1e-12; lb = math.sqrt(b0 * b0 + b1 * b1 + b2 * b2) + 1e-12; a0 /= la; a1 /= la; a2 /= la; b0 /= lb; b1 /= lb; b2 /= lb
    c = a0 * b0 + a1 * b1 + a2 * b2; x = a1 * b2 - a2 * b1; y = a2 * b0 - a0 * b2; z = a0 * b1 - a1 * b0; k = 1 / max(1 + c, 1e-4)
    M = ((c + k * x * x, k * x * y - z, k * x * z + y), (k * x * y + z, c + k * y * y, k * y * z - x), (k * x * z - y, k * y * z + x, c + k * z * z))
    for i in range(3):
        for j in range(3): O[i, j] = M[i][0] * D[0, j] + M[i][1] * D[1, j] + M[i][2] * D[2, j]
@njit(cache=True)
def _cloth(A, DA, start, rest, prm, outv, pairs, plen, C0, C1, Cr, cmask, wind, dt, sub, rounds, loop, ground):
    """A, DA: place and turn of what every chain hangs on, per frame. start: first point of each chain. rest: vector to the next point in the resting pose.
    prm per chain: stiffness, weight (gravity), drag, thickness. Gives the turn of every link per frame"""
    nf = len(A); nc = len(start) - 1; npt = start[-1]; P = np.zeros((npt, 3)); Q = np.zeros((npt, 3)); OUT = np.zeros((nf, npt, 3, 3)); D = np.zeros((3, 3)); E = np.zeros((3, 3)); a = np.zeros(3); Da = np.zeros((3, 3)); g = np.zeros(3)
    for c in range(nc):                                                    # start in the resting shape
        s = start[c]; P[s] = A[0, c]
        for i in range(s, start[c + 1] - 1): P[i + 1] = P[i] + DA[0, c] @ rest[i]
    Q[:] = P; total = rounds * (nf - 1) if loop else (nf - 1) + 30
    for st in range(total + 1):
        if loop: f0 = st % (nf - 1); f1 = f0 + 1
        else: f0 = max(0, min(st - 30, nf - 1)); f1 = min(f0 + 1, nf - 1) if st >= 30 else 0
        keep = st - (rounds - 1) * (nf - 1) if loop else st - 30
        if 0 <= keep < nf:                                                  # write down the shape at this frame
            for c in range(nc):
                D[:] = DA[f0, c]
                for i in range(start[c], start[c + 1] - 1):
                    r = D @ rest[i]; e = P[i + 1] - P[i]; _between(r[0], r[1], r[2], e[0], e[1], e[2], D, E); OUT[keep, i] = E; D[:] = E
        for u in range(sub):
            w = (u + 1.) / sub; ph = 2 * math.pi * ((f0 + w) / (nf - 1))
            for c in range(nc):
                s = start[c]; a = A[f0, c] * (1 - w) + A[f1, c] * w; Da = DA[f0, c] * (1 - w) + DA[f1, c] * w; P[s] = a; Q[s] = a; D[:] = Da
                for i in range(s, start[c + 1] - 1):
                    j = i + 1; vel = P[j] - Q[j]; Q[j] = P[j]; k = float(i - s + 1)
                    wx = wind[0] + wind[3] * math.sin(ph + c * 1.7 - k * .5); wy = wind[1] + .5 * wind[3] * math.sin(ph * 2 + c * .9 - k * .7); wz = wind[2] * (1 + .25 * math.sin(2 * ph + c * 2.1 - k * .8)) + wind[3] * math.sin(ph + c * 2.9 + 1. - k * .5)
                    dg = prm[c, 2]; g[0] = dg * wx; g[1] = dg * wy - 9.8 * prm[c, 1]; g[2] = dg * wz; P[j] = P[j] + vel * (1 - min(.9, dg * dt + .012)) + g * dt * dt
                    r = D @ rest[i]; P[j] = P[j] + (P[i] + r - P[j]) * prm[c, 0]
                    ow = Da @ outv[c]; radial = ow @ ow > .1; far = 0.
                    for m in range(len(Cr)):
                        if cmask[c] >> m & 1:
                            if radial:                                      # skirts: whatever leg stands further out than the cloth carries the cloth
                                p0 = C0[f0, m] * (1 - w) + C0[f1, m] * w; ab = C1[f0, m] * (1 - w) + C1[f1, m] * w - p0; R = Cr[m] + prm[c, 3]
                                for h in range(26):
                                    x = .52 - h * .02; q = P[j] + ow * x - p0; t = min(max((q @ ab) / (ab @ ab + 1e-9), 0.), 1.); q = q - ab * t
                                    if q @ q < R * R: far = max(far, x + .01); break
                                continue
                            p0 = C0[f0, m] * (1 - w) + C0[f1, m] * w; p1 = C1[f0, m] * (1 - w) + C1[f1, m] * w; ab = p1 - p0; q = P[j] - p0; t = min(max((q @ ab) / (ab @ ab + 1e-9), 0.), 1.); q = q - ab * t; l = math.sqrt(q @ q); R = Cr[m] + prm[c, 3]
                            if l < R and l > 1e-9: P[j] = P[j] + q * ((R - l) / l)
                    if far > 0: P[j] = P[j] + ow * far; Q[j] = Q[j] + ow * far * .85
                    if P[j, 1] < ground + prm[c, 3]: P[j, 1] = ground + prm[c, 3]; Q[j, 0] += (P[j, 0] - Q[j, 0]) * .5; Q[j, 2] += (P[j, 2] - Q[j, 2]) * .5
                    e = P[j] - P[i]; l = math.sqrt(e @ e) + 1e-12; L = math.sqrt(rest[i] @ rest[i]); P[j] = P[i] + e * (L / l); e = P[j] - P[i]; _between(r[0], r[1], r[2], e[0], e[1], e[2], D, E); D[:] = E
            for m in range(len(pairs)):                                     # neighbours stay together
                i, j = pairs[m]; e = P[j] - P[i]; l = math.sqrt(e @ e) + 1e-12
                if l > plen[m] * 1.12 or l < plen[m] * .7: e = e * ((l - plen[m]) / l * .3); P[i] = P[i] + e; P[j] = P[j] - e
    return OUT

class Pose:
    def __init__(s, rig, d=None, t=None): n = len(rig.names); s.r = rig; s.d = np.tile(np.eye(3), (n, 1, 1)) if d is None else d.copy(); s.t = np.zeros((n, 3)) if t is None else t.copy()
    def copy(s): return Pose(s.r, s.d, s.t)
    def world(s, b):
        i = s.r.ix[b] if isinstance(b, str) else b; D = np.eye(3); p = np.zeros(3); L = []
        while i >= 0: L.append(i); i = s.r.par[i]; assert len(L) < 99
        for i in L[::-1]: q = s.r.par[i]; p = p + D @ (s.r.pos[i] - (s.r.pos[q] if q >= 0 else 0) + s.t[i]); D = D @ s.d[i]
        return D, p
    def at(s, b, off=(0, 0, 0)): D, p = s.world(b); return p + D @ np.array(off, float)
    def rot(s, b, x=0, y=0, z=0): i = s.r.ix[b]; s.d[i] = rot(x, y, z) @ s.d[i]; return s
    def turn(s, b, R):
        """turn a bone and all that hangs on it, in the world"""
        i = s.r.ix[b]; q = s.r.par[i]; Dp = s.world(q)[0] if q >= 0 else np.eye(3); s.d[i] = Dp.T @ R @ Dp @ s.d[i]; return s
    def face(s, b, D): i = s.r.ix[b]; q = s.r.par[i]; s.d[i] = (s.world(q)[0].T if q >= 0 else np.eye(3)) @ D; return s
    def move(s, b, x=0, y=0, z=0): s.t[s.r.ix[b]] += V(x, y, z); return s
    def toward(s, o, w):
        """goes a share w towards another pose"""
        for i in range(len(s.d)): s.d[i] = rmix(s.d[i], o.d[i], w)
        s.t = s.t * (1 - w) + o.t * w; return s
    def ik(s, a, b, c, target, pole, end=None):
        """a - b - c reaches target (the place of c), bent towards pole. end: turn of c in the world, None = goes along, 'keep' = as it was"""
        r = s.r; P = [r.pos[r.ix[q]] for q in (a, b, c)]; d1, d2 = P[1] - P[0], P[2] - P[1]; l1, l2 = np.linalg.norm(d1), np.linalg.norm(d2); q = r.par[r.ix[a]]; Rp, _ = s.world(q); A = s.at(a); keep = s.world(c)[0] if isinstance(end, str) else end
        t = np.array(target, float) - A; L = min(np.linalg.norm(t), (l1 + l2) * .998); L = max(L, abs(l1 - l2) * 1.02 + .005); t = unit(t); pole = unit(pole); n = pole - t * (pole @ t); n = unit(n) if np.linalg.norm(n) > 1e-4 else unit(np.cross(t, [1, 0, .01])); ca = np.clip((l1 * l1 + L * L - l2 * l2) / (2 * l1 * L), -1, 1); e = t * ca + n * math.sqrt(1 - ca * ca); g = unit(t * L - e * l1)
        rest = P[2] - P[0]; rp = d1 - rest * ((d1 @ rest) / (rest @ rest)); hint = r.bend.get(a); rp = unit(rp) if hint is None else unit(np.array(hint, float) - rest * ((np.array(hint, float) @ rest) / (rest @ rest)))
        F = lambda d, u: (lambda d, u: np.stack([d, u, np.cross(d, u)], 1))(unit(d), unit(u - unit(d) * (u @ unit(d)))); nr = np.cross(unit(rest), rp); nw = np.cross(t, n); Ra = F(e, nw) @ F(d1, nr).T; Rb = F(g, nw) @ F(d2, nr).T
        s.d[r.ix[a]] = Rp.T @ Ra; s.d[r.ix[b]] = Ra.T @ Rb
        if keep is not None: s.d[r.ix[c]] = Rb.T @ keep
        return s

class Rig:
    def __init__(s): s.names = []; s.par = []; s.pos = []; s.B = []; s.ix = {}; s.clips = {}; s.src = {}; s.bend = {}; s.chains = []; s.caps = []; s.pairs = []; s.anim = {}
    def bone(s, n, parent, pos, B=None): s.ix[n] = len(s.names); s.names.append(n); s.par.append(s.ix[parent] if parent else -1); s.pos.append(np.array(pos, float)); s.B.append(np.eye(3) if B is None else B); return n
    def pair(s, n, parent, pos):
        """n without side: LeftArm / RightArm out of 'Arm'"""
        s.bone('Left' + n, parent if parent in s.ix else 'Left' + parent, pos); s.bone('Right' + n, parent if parent in s.ix else 'Right' + parent, np.array(pos) * MIR)
    def p(s, n): return s.pos[s.ix[n]]
    @classmethod
    def of(cls, name, keep=None, arms=48., bind=None, fps=24):
        """the bones and clips of a body the game has. arms: degrees the arms hang down in the pose we sculpt in"""
        s = cls(); g = Glb(f'{MODELS}/{name}.glb'); j = g.j; N = j['nodes']; sk = j['skins'][0]; nm = lambda i: N[i].get('name', '').split(':')[-1]; par = {c: i for i, n in enumerate(N) for c in n.get('children', [])}; keep = keep or MIX; J = {nm(i): i for i in sk['joints']}
        I = g.get(sk['inverseBindMatrices']).astype(float).reshape(-1, 4, 4).transpose(0, 2, 1); W0 = {nm(i): np.linalg.inv(I[k]) for k, i in enumerate(sk['joints'])}; s.g, s.J = g, J; order = []
        def up(i, ok):
            i = par.get(i)
            while i is not None and nm(i) not in ok: i = par.get(i)
            return nm(i) if i is not None else 'Root'
        def walk(i): order.append(i); [walk(c) for c in N[i].get('children', [])]
        for r in j['scenes'][0]['nodes']: walk(r)
        F = cls(); F.bone('Root', None, (0, 0, 0))                          # all of its bones: bend the resting pose
        for i in order:
            if nm(i) in J and nm(i) != 'Root': M = W0[nm(i)]; F.bone(nm(i), up(i, J), M[:3, 3], nrm(M[:3, :3].T).T)
        T = Pose(F)
        if arms:
            for q, m in (('Left', -1), ('Right', 1)): T.turn(q + 'Arm', rot(z=m * arms))
        if bind: bind(T)
        s.D0 = {n: (*T.world(n), F.p(n)) for n in F.names}; s.up = {n: n if n in keep else up(J[n], keep) for n in J}
        for i, n in enumerate(F.names):
            if n == 'Root' or n in keep: D, q, _ = s.D0[n]; s.bone(n, None if n == 'Root' else up(J[n], keep), q, D @ F.B[i])
        sl = lambda t, T_, O: (lambda k: (lambda w: (lambda a, b: nrm(a * (1 - w) + np.where((a * b).sum(1, keepdims=True) < 0, -b, b) * w))(O[k - 1], O[k]))(np.clip((t - T_[k - 1]) / np.maximum(T_[k] - T_[k - 1], 1e-9), 0, 1)[:, None]))(np.clip(np.searchsorted(T_, t), 1, len(T_) - 1))
        li = lambda t, T_, O: np.stack([np.interp(t, T_, O[:, k]) for k in range(3)], 1)
        s.read = {}
        for a in j.get('animations', []): s.read[a['name']] = a
        def load(cn):
            a = s.read[cn]; tr = {}; end = 0; beg = 9.
            for c in a['channels']: sa = a['samplers'][c['sampler']]; t_ = g.get(sa['input'])[:, 0].astype(float); end = max(end, t_[-1]); beg = min(beg, t_[0]); tr[c['target']['node'], c['target']['path']] = (t_, g.get(sa['output']).astype(float))
            n = max(2, int(round((end - beg) * fps)) + 1); t = np.linspace(beg, end, n); WM = {}
            for i in order:
                q = N[i]; R = sl(t, *tr[i, 'rotation']) if (i, 'rotation') in tr else np.tile(q.get('rotation', [0, 0, 0, 1.]), (n, 1)); X = li(t, *tr[i, 'translation']) if (i, 'translation') in tr else np.tile(q.get('translation', [0, 0, 0.]), (n, 1)); Z = li(t, *tr[i, 'scale']) if (i, 'scale') in tr else np.tile(q.get('scale', [1., 1, 1]), (n, 1))
                M = np.tile(np.eye(4), (n, 1, 1)); M[:, :3, :3] = qmat(R) * Z[:, None]; M[:, :3, 3] = X; WM[i] = WM[par[i]] @ M if i in par else M
            nb = len(s.names); D = np.tile(np.eye(3), (n, nb, 1, 1)); P = np.zeros((n, nb, 3)); d = D.copy(); tt = np.zeros((n, nb, 3))
            for i, b in enumerate(s.names):
                if i == 0 or b not in J: continue
                M = WM[J[b]]; R = M[:, :3, :3]; R = R / np.linalg.norm(R, axis=1, keepdims=True); D[:, i] = R @ s.B[i].T; P[:, i] = M[:, :3, 3]; q = s.par[i]; d[:, i] = D[:, q].transpose(0, 2, 1) @ D[:, i]
                if b == 'Hips': tt[:, i] = P[:, i] - s.pos[i]
            return end - beg, d, tt
        s.load = load; return s
    def fit(s, name=None):
        """the skin of a body or of a hair piece made for it, bent into our resting pose: points, triangles, normals, uv, picture, weights"""
        g = Glb(f'{MODELS}/{name}.glb') if name else s.g; j = g.j; sk = j['skins'][0]; nm = [j['nodes'][i].get('name', '').split(':')[-1] for i in sk['joints']]; o = 0; R = [[] for _ in range(5)]
        for q in j['meshes'][0]['primitives']:
            A = q['attributes']; v = g.get(A['POSITION']).astype(float); J = g.get(A['JOINTS_0']).astype(int); w = g.get(A['WEIGHTS_0']).astype(float); w /= w.sum(1, keepdims=True); W = np.zeros((len(v), len(nm))); np.put_along_axis(W, J, 0, 1)
            for k in range(4): np.add.at(W, (np.arange(len(v)), J[:, k]), w[:, k])
            for a, b in zip(R, (v, g.get(p_) .astype(float) if (p_ := A['NORMAL']) is not None else 0, g.get(A['TEXCOORD_0']).astype(float) if 'TEXCOORD_0' in A else v[:, :2] * 0, W, g.get(q['indices']).reshape(-1, 3).astype(int) + o)): a.append(b)
            o += len(v)
        v, n, uv, W, f = map(np.concatenate, R); V2 = np.zeros_like(v); N2 = np.zeros_like(v); out = np.zeros((len(v), len(s.names)))
        for k, b in enumerate(nm):
            if W[:, k].max() <= 0: continue
            D, q, p0 = s.D0[b]; V2 += W[:, k:k + 1] * ((v - p0) @ D.T + q); N2 += W[:, k:k + 1] * (n @ D.T); out[:, s.ix[s.up.get(b, b)]] += W[:, k]
        im = np.asarray(g.image(j['textures'][j['materials'][0]['pbrMetallicRoughness']['baseColorTexture']['index']]['source'])).astype(float) if j.get('images') else None
        return V2, f, nrm(N2), uv, im, out
    def take(s, name, src=None, fn=None, secs=None, warp=None, frames=None, fps=24):
        """a clip of the body it was made from; fn(pose, t) changes it, warp(t) plays it at another pace"""
        src = src or name
        if src not in s.src: s.src[src] = s.load(src)
        L, d, t = s.src[src]
        if name in ('Run', 'Walk', 'Idle', 'Stunned') and np.abs(d[-1] - d[0]).max() > .04: L += L / (len(d) - 1); d = np.concatenate([d, d[:1]]); t = np.concatenate([t, t[:1]])      # the step back to the first frame
        secs = secs or L; n = frames or max(2, int(round(secs * fps)) + 1); out = []
        for i in range(n):
            u = i / (n - 1); w = (warp(u) if warp else u) * (len(d) - 1); k = min(int(w), len(d) - 2); w -= k; p = Pose(s, d[k], t[k])
            if w > 1e-6:
                for b in range(1, len(s.names)):
                    if b < d.shape[1]: p.d[b] = ortho(d[k][b] * (1 - w) + d[k + 1][b] * w)
                p.t = t[k] * (1 - w) + t[k + 1] * w
            m = len(s.names)
            if len(p.d) < m: p.d = np.concatenate([p.d, np.tile(np.eye(3), (m - len(p.d), 1, 1))]); p.t = np.concatenate([p.t, np.zeros((m - len(p.t), 3))])
            if fn: fn(p, u)
            out.append(p)
        s.clips[name] = (secs, out); return s
    def clip(s, name, secs, fn, fps=24, base=None):
        n = max(3, int(round(secs * fps)) + 1); out = []
        for i in range(n): p = Pose(s) if base is None else base.copy(); fn(p, i / (n - 1)); out.append(p)
        s.clips[name] = (secs, out); return s
    def chain(s, name, parent, pts, stiff=.03, weight=1., drag=1.2, thick=.02, hit=None, out=(0, 0, 0)):
        """a string of bones that swings by itself: capes, skirts, hair. hit: which caps it bumps into"""
        for k, q in enumerate(pts[:-1]): s.bone(f'{name}{k}', f'{name}{k-1}' if k else parent, q)
        s.chains.append((name, parent, np.array(pts, float), (stiff, weight, drag, thick), hit, np.array(out, float))); return [f'{name}{k}' for k in range(len(pts) - 1)]
    def cap(s, a, b, r, oa=(0, 0, 0), ob=(0, 0, 0)): s.caps.append((a, b, r, np.array(oa, float), np.array(ob, float)))
    def tie(s, a, b): s.pairs.append((a, b))
    def swing(s, loops=(), speed={}, breeze=.25, ground=.0):
        """lets the chains swing through every clip"""
        if not s.chains: return
        start = np.r_[0, np.cumsum([len(c[2]) for c in s.chains])]; rest = np.concatenate([np.vstack([np.diff(c[2], axis=0), [[0, 0, 0]]]) for c in s.chains]); prm = np.array([c[3] for c in s.chains], float); cm = np.array([(1 << len(s.caps)) - 1 if c[4] is None else sum(1 << k for k in c[4]) for c in s.chains], np.int64); nm = [c[0] for c in s.chains]; pr = []; pl = []; X = np.concatenate([c[2] for c in s.chains])
        for a, b in s.pairs:
            i, j = nm.index(a), nm.index(b)
            for k in range(1, min(len(s.chains[i][2]), len(s.chains[j][2]))): pr.append((start[i] + k, start[j] + k)); pl.append(np.linalg.norm(X[start[i] + k] - X[start[j] + k]))
        pr = np.array(pr, np.int64).reshape(-1, 2); pl = np.array(pl, float)
        for cn, (secs, PS) in s.clips.items():
            nf = len(PS); A = np.zeros((nf, len(nm), 3)); DA = np.zeros((nf, len(nm), 3, 3)); C0 = np.zeros((nf, len(s.caps), 3)); C1 = C0.copy()
            for f, p in enumerate(PS):
                for c, (n, par, pts, *_) in enumerate(s.chains): D, q = p.world(par); DA[f, c] = D; A[f, c] = q + D @ (pts[0] - s.p(par))
                for m, (a, b, r, oa, ob) in enumerate(s.caps): C0[f, m] = p.at(a, oa); C1[f, m] = p.at(b, ob)
            v = speed.get(cn, 0.); lp = cn in loops; dt = secs / (nf - 1); sub = max(2, int(round(dt * 150))); O = _cloth(A, DA, start, rest, prm, np.array([c[5] for c in s.chains]), pr, pl, C0, C1, np.array([c[2] for c in s.caps], float), cm, V(0, 0, -v, breeze), dt / sub, sub, max(3, int(math.ceil(4.5 / secs))) if lp else 1, lp, ground)
            if lp:                                                          # the last frame is the first one again
                for f in range(nf): w = max(0., (f / (nf - 1) - .6) / .4); O[f] = O[f] * (1 - w) + (O[f] + O[0] - O[-1]) * w if f < nf - 1 else O[0]
            for f, p in enumerate(PS):
                for c, (n, par, pts, *_) in enumerate(s.chains):
                    D = DA[f, c]
                    for k in range(len(pts) - 1): E = ortho(O[f, start[c] + k]); p.d[s.ix[f'{n}{k}']] = D.T @ E; D = E

# ------------------------------------------------------------------------------------------------ painting and writing
@njit(cache=True)
def _raster(uv, F, S_):
    T = np.full((S_, S_), -1, np.int32); B = np.zeros((S_, S_, 3), np.float32)
    for ps in range(2):
        e = 1.2 if ps else 0.
        for i in range(len(F)):
            a = uv[F[i, 0]] * S_ - .5; b = uv[F[i, 1]] * S_ - .5; c = uv[F[i, 2]] * S_ - .5; d = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
            if abs(d) < 1e-9: continue
            m = -e / math.sqrt(abs(d)); x0 = max(0, int(min(a[0], b[0], c[0]) - 1)); x1 = min(S_ - 1, int(max(a[0], b[0], c[0]) + 2)); y0 = max(0, int(min(a[1], b[1], c[1]) - 1)); y1 = min(S_ - 1, int(max(a[1], b[1], c[1]) + 2))
            for y in range(y0, y1 + 1):
                for x in range(x0, x1 + 1):
                    if ps and T[y, x] >= 0: continue
                    u = ((x - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (y - a[1])) / d; v = ((b[0] - a[0]) * (y - a[1]) - (x - a[0]) * (b[1] - a[1])) / d; w = 1 - u - v
                    if u >= m and v >= m and w >= m: T[y, x] = i; B[y, x, 0] = w; B[y, x, 1] = u; B[y, x, 2] = v
    return T, B
@njit(cache=True)
def _shade(Q, F, S_, X, bias):
    """1 where the place X can be seen from far out along the third axis"""
    Z = np.full((S_, S_), -1e9, np.float32)
    for i in range(len(F)):
        a = Q[F[i, 0]]; b = Q[F[i, 1]]; c = Q[F[i, 2]]; d = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
        if abs(d) < 1e-9: continue
        for y in range(max(0, int(min(a[1], b[1], c[1]))), min(S_ - 1, int(max(a[1], b[1], c[1])) + 1) + 1):
            for x in range(max(0, int(min(a[0], b[0], c[0]))), min(S_ - 1, int(max(a[0], b[0], c[0])) + 1) + 1):
                u = ((x - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (y - a[1])) / d; v = ((b[0] - a[0]) * (y - a[1]) - (x - a[0]) * (b[1] - a[1])) / d
                if u >= -.01 and v >= -.01 and u + v <= 1.01:
                    z = a[2] + u * (b[2] - a[2]) + v * (c[2] - a[2])
                    if z > Z[y, x]: Z[y, x] = z
    o = np.empty(len(X), np.float32)
    for i in range(len(X)): x = min(max(int(X[i, 0] + .5), 0), S_ - 1); y = min(max(int(X[i, 1] + .5), 0), S_ - 1); o[i] = 1. if X[i, 2] > Z[y, x] - bias else 0.
    return o
def skylight(v, f, X, N, n=72, size=360):
    n = n // FAST
    """how much of the sky a place sees; the sky is brighter than the ground"""
    c = (v.max(0) + v.min(0)) / 2; r = np.linalg.norm(v - c, axis=1).max() * 1.02; k = size / (2 * r); num = np.zeros(len(X)); den = np.zeros(len(X)); f = np.ascontiguousarray(f, np.int64)
    for i in range(n):
        y = 1 - 2 * (i + .5) / n; a = i * 2.39996; d = V(math.sqrt(1 - y * y) * math.cos(a), y, math.sqrt(1 - y * y) * math.sin(a)); u = unit(np.cross(d, [0, 0, 1.] if abs(d[2]) < .9 else [1., 0, 0])); M = np.stack([u, np.cross(d, u), d], 1)
        if y < -.75: continue
        w = np.clip(N @ d, 0, 1) * (.62 + .38 * y); Q = (v - c) @ M; Q[:, :2] = (Q[:, :2] + r) * k; Y = (X + N * .004 - c) @ M; Y[:, :2] = (Y[:, :2] + r) * k; num += w * _shade(f64(Q), f, size, f64(Y), 2.2 / k); den += w
    return num / np.maximum(den, 1e-6)
def corner_normals(v, f, deg):
    """normal per corner of every triangle: soft, except over edges sharper than deg"""
    fn = facen(v, f); un = nrm(fn); cs = math.cos(math.radians(deg)); L = [[] for _ in range(len(v))]; out = np.empty((len(f), 3, 3))
    for i, t in enumerate(f): L[t[0]].append(i); L[t[1]].append(i); L[t[2]].append(i)
    for i, t in enumerate(f):
        for k in range(3): q = np.array(L[t[k]]); m = un[q] @ un[i] >= cs; out[i, k] = fn[q[m]].sum(0)
    return nrm(out)
class Skin:
    """what the painter gets and what he gives back (n places each)"""
    def __init__(s, part, X, N): n = len(X); s.part = part; s.X, s.N = X, N; s.n = n; s.ao = np.ones(n); s.cv = np.zeros(n); s.cc = np.zeros(n); s.st = None; s.src = None; s.lab = {}; s.col = np.full((n, 3), .5); s.hgt = np.zeros(n); s.glow = np.zeros((n, 3)); s.rough = np.full(n, .85); s.metal = np.zeros(n)
    def is_(s, k): return s.lab.get(k, np.zeros(s.n))
FAST = int(os.environ.get('FAST', 1))                                        # 2: half size pictures, for a quick look
def save(G, pieces, paint, name, size=1024, nsize=None, dark=.34, out=None, q=88, grow=1.):
    import xatlas
    t0 = time.time(); size = size // FAST; nsize = nsize or min(size, 1024); at = xatlas.Atlas()
    for p in pieces:
        if p.W.shape[-1] < len(G.names): p.W = np.concatenate([p.W, np.zeros(p.W.shape[:-1] + (len(G.names) - p.W.shape[-1],))], -1)
        at.add_mesh((p.v * p.dens).astype('f4'), p.f.astype('u4'))
    po = xatlas.PackOptions(); po.resolution = size; po.padding = 3; po.bilinear = True; co = xatlas.ChartOptions(); co.max_iterations = 1; co.max_cost = 3.; at.generate(chart_options=co, pack_options=po); wh = max(at.width, at.height)
    Vv = []; Nn = []; Uu = []; Ff = []; Ww = []; own = []; o = 0; nb = len(G.names)
    for k, p in enumerate(pieces):
        vm, ff, uv = at[k]; uv = uv * [at.width / wh, at.height / wh]; cn = corner_normals(p.v, p.f, p.crease) if p.n is None else None; idx = {}; L = []; F = np.empty((len(ff), 3), int); of = {}
        if cn is not None:                                                  # xatlas keeps the order of the triangles
            for i, t in enumerate(ff):
                for c in range(3):
                    n = cn[i, c]; key = (int(t[c]), *np.round(n * 8).astype(int))
                    if key not in idx: idx[key] = len(L); L.append((t[c], n))
                    F[i, c] = idx[key]
            a = np.array([x[0] for x in L]); n = np.array([x[1] for x in L])
        else: a = np.arange(len(vm)); n = nrm(p.n[vm]); F = ff.astype(int)
        W = p.W[vm[a]] if p.W.ndim == 2 else np.tile(p.W, (len(a), 1)); Vv.append(p.v[vm[a]]); Nn.append(n); Uu.append(uv[a]); Ww.append(W); Ff.append(F + o); own += [k] * len(F); o += len(a); p._st = p.st[vm[a]] if p.st is not None else np.zeros((len(a), 2)); p._r = (o - len(a), o)
    Vv, Nn, Uu, Ff, Ww = np.concatenate(Vv), np.concatenate(Nn), np.concatenate(Uu), np.concatenate(Ff), np.concatenate(Ww); own = np.array(own); ST = np.concatenate([p._st for p in pieces])
    I = Ff[:, ::-1]; v0, v1, v2 = Vv[I[:, 0]], Vv[I[:, 1]], Vv[I[:, 2]]; c0, c1, c2 = Uu[I[:, 0]], Uu[I[:, 1]], Uu[I[:, 2]]; d1 = v1 - v0; d2 = v2 - v0; Sx = (c1 - c0)[:, 1:2] * d2 - (c2 - c0)[:, 1:2] * d1; Tx = (c1 - c0)[:, :1] * d2 - (c2 - c0)[:, :1] * d1; bad = (np.cross(Tx, Sx) * np.cross(d2, d1)).sum(1) < 0; Sx[bad] *= -1; Tx[bad] *= -1    # Mod_AccumulateTextureVectors
    s_ = np.zeros_like(Vv); t_ = np.zeros_like(Vv)
    for k in range(3): np.add.at(s_, I[:, k], Sx); np.add.at(t_, I[:, k], Tx)
    s_ = nrm(s_ - Nn * (s_ * Nn).sum(1, keepdims=True)); t_ = nrm(t_ - Nn * (t_ * Nn).sum(1, keepdims=True))
    T, B = _raster(f64(Uu), np.ascontiguousarray(Ff), size); yy, xx = np.nonzero(T >= 0); tri = T[yy, xx]; b = B[yy, xx][..., None]; del B; at_ = lambda q: np.concatenate([(q[Ff[tri[i:i + 300000]]] * b[i:i + 300000]).sum(1) for i in range(0, len(tri), 300000)]); X = at_(Vv); N = nrm(at_(Nn)); st = at_(ST); who = own[tri]; X0 = X.astype('f4'); H = N.copy()
    grids = {}; cv = np.zeros(len(X)); cc = np.zeros(len(X)); src = np.zeros((len(X), 3)); near = np.ones(len(X))
    for k, p in enumerate(pieces):                                          # onto the fine shape
        m = np.nonzero(who == k)[0]
        if not len(m) or p.hi is None: continue
        if isinstance(p.hi, Hi):
            d, i = p.hi.t.query(X[m], k=6); w = 1 / (d + 3e-4) ** 2; w *= (np.einsum('nkj,nj->nk', p.hi.N[i], N[m]) > .1) + 1e-6; w /= w.sum(1, keepdims=True); H[m] = nrm((p.hi.N[i] * w[..., None]).sum(1)); src[m] = (p.hi.C[i] * w[..., None]).sum(1) if p.hi.C is not None else 0
        else:
            g = p.hi; x = X[m]; n = N[m]; t = np.zeros(len(m))
            for _ in range(5): t = np.clip(t - g.at(x + n * t[:, None]) * .9, -.016, .016)
            ok = np.abs(g.at(x + n * t[:, None])) < .0035; x = x + n * np.where(ok, t, 0)[:, None]; X[m] = x; h = g.grad(x, g.h * .8); h = np.where(((h * n).sum(1) > .15)[:, None], h, n); H[m] = h
            for r, a in ((.006, .5), (.014, .5)): cv[m] += a * np.clip((g.at(x - h * r) + r) / r, 0, 1); cc[m] += a * np.clip((r - g.at(x + h * r)) / r, 0, 1)
            if getattr(p, 'thin', False) or isinstance(getattr(p, 'clay', None), Clay) and any(o_['o'] == ONION for o_ in p.clay.o): cv[m] = .12      # a thin shell is no edge
            for r in (.02, .05): near[m] -= .3 * np.clip((r - g.at(x + h * r)) / r, 0, 1)
    print(f'  mesh {time.time() - t0:.0f} s', flush=True); ao = np.clip(skylight(Vv, Ff, X, H) * near, 0, 1); IM = np.zeros((size, size, 3), 'f4'); GL = np.zeros((size, size, 3), 'f4'); HG = np.zeros((size, size), 'f4'); RM = np.zeros((size, size, 3), 'f4')
    lab = np.array([p.part for p in pieces]); parts = sorted(set(lab))
    for k, p in enumerate(pieces):
        m = np.nonzero(who == k)[0]
        if not len(m): continue
        s = Skin(p.part, X[m], H[m]); s.ao, s.cv, s.cc, s.st, s.src, s.piece = ao[m], cv[m], cc[m], st[m], src[m], p
        if isinstance(getattr(p, 'clay', None), Clay): s.lab, s.dist = p.clay.labels(X[m])
        paint(s); y, x = yy[m], xx[m]; IM[y, x] = np.clip(s.col * (dark + (1.08 - dark) * s.ao)[:, None], 0, 1); GL[y, x] = np.clip(s.glow, 0, 1); HG[y, x] = s.hgt; RM[y, x, 1] = np.clip(s.rough, .05, 1); RM[y, x, 2] = np.clip(s.metal, 0, 1)
    have = T >= 0; near_ = ndimage.distance_transform_edt(~have, return_distances=False, return_indices=True); fill = lambda A: A[near_[0], near_[1]]; HF = fill(HG)
    # fine relief: slope of the painted height along the picture's axes, turned into the frame of the surface
    del cv, cc, near, src, st; P3 = np.zeros((size, size, 3), 'f4'); P3[yy, xx] = X0; del X0, X; P3 = fill(P3); du = (np.roll(P3, -1, 1) - np.roll(P3, 1, 1)) / 2; dv = (np.roll(P3, -1, 0) - np.roll(P3, 1, 0)) / 2; lu = np.linalg.norm(du, axis=2); lv = np.linalg.norm(dv, axis=2); med = np.median(lu[have]); hu = (np.roll(HF, -1, 1) - np.roll(HF, 1, 1)) / 2; hv = (np.roll(HF, -1, 0) - np.roll(HF, 1, 0)) / 2
    good = (lu < 3 * med) & (lv < 3 * med) & (lu > 1e-6) & (lv > 1e-6); hu = np.where(good, hu, 0); hv = np.where(good, hv, 0); g = (du * (hu / np.maximum(lu, 1e-6) ** 2)[..., None] + dv * (hv / np.maximum(lv, 1e-6) ** 2)[..., None])[yy, xx]; g -= H * (g * H).sum(1, keepdims=True); l = np.linalg.norm(g, axis=1, keepdims=True); g *= np.minimum(1, 1.6 / np.maximum(l, 1e-6)); Hn = nrm(H - g)
    del P3, du, dv, hu, hv, lu, lv, g, H; m3 = np.zeros((len(tri), 3), 'f4')
    for i in range(0, len(tri), 200000):
        q_ = slice(i, i + 200000); w3 = lambda q: (q[Ff[tri[q_]]] * b[q_]).sum(1); m3[q_] = np.linalg.solve(np.stack([w3(s_), w3(t_), N[q_]], 2) + np.eye(3) * 1e-6, Hn[q_][..., None])[..., 0]
    m3[:, 2] = np.maximum(m3[:, 2], .12); m3 = nrm(m3); NM = np.zeros((size, size, 3), 'f4'); NM[yy, xx] = m3 * .5 + .5; NM = fill(NM); img = lambda A, z=None: (lambda i: i if z is None or z == size else i.resize((z, z), Image.BOX))(Image.fromarray((np.clip(A, 0, 1) * 255 + .5).astype('u1')))
    # ---- file
    G_ = Glb(); j = G_.j
    def tex(im, nm, q, sub=2):
        f = io.BytesIO(); im.save(f, 'JPEG', quality=q, subsampling=sub); j.setdefault('images', []).append({'name': nm, 'mimeType': 'image/jpeg', 'bufferView': G_.view(f.getvalue())}); j.setdefault('samplers', [{'magFilter': 9729, 'minFilter': 9987, 'wrapS': 10497, 'wrapT': 10497}]); j.setdefault('textures', []).append({'source': len(j['images']) - 1, 'sampler': 0}); return {'index': len(j['textures']) - 1}
    mat = {'name': name, 'doubleSided': False, 'pbrMetallicRoughness': {'baseColorTexture': tex(img(fill(IM)), 'skin', q), 'metallicFactor': 1, 'roughnessFactor': 1}}; mat['normalTexture'] = tex(img(NM, nsize), 'normal', 90, 0); mat['pbrMetallicRoughness']['metallicRoughnessTexture'] = tex(img(fill(RM), 256), 'rough_metal', 85)
    if GL.max() > .02: mat['emissiveTexture'] = tex(img(fill(GL), size // 2), 'glow', 90); mat['emissiveFactor'] = [1, 1, 1]
    j['materials'] = [mat]; vv, nn, uu, ww, ff = [Vv], [Nn], [Uu], [Ww], [Ff]; o = len(Vv)
    for k, p in enumerate(pieces):                                          # thin things seen from behind
        if p.back: a, b_ = p._r; vv.append(Vv[a:b_] - Nn[a:b_] * .0015); nn.append(-Nn[a:b_]); uu.append(Uu[a:b_]); ww.append(Ww[a:b_]); ff.append(Ff[own == k][:, ::-1] - a + o); o += b_ - a
    vv, nn, uu, ww, ff = map(np.concatenate, (vv, nn, uu, ww, ff)); top = np.argsort(-ww, 1, kind='stable')[:, :4]; tw = np.take_along_axis(ww, top, 1); tw[tw < .03 * tw[:, :1]] = 0; tw /= tw.sum(1, keepdims=True); top[tw == 0] = 0; assert len(vv) < 65536
    if grow != 1: vv = vv * grow; G.pos = [q_ * grow for q_ in G.pos]; [setattr(p_, 't', p_.t * grow) for _, PS in G.clips.values() for p_ in PS]
    pre = lambda n: ('mixamorig:' + n) if n in MIX and not getattr(G, 'plain', False) else n; j['nodes'] = []
    for i, n in enumerate(G.names):
        q = G.par[i]; Bp = G.B[q] if q >= 0 else np.eye(3); r = quats((Bp.T @ G.B[i])[None])[0]; t = Bp.T @ (G.pos[i] - (G.pos[q] if q >= 0 else 0)); j['nodes'].append({'name': pre(n), 'translation': [round(float(x), 6) for x in t], 'rotation': [round(float(x), 7) for x in r]})
    for i, q in enumerate(G.par):
        if q >= 0: j['nodes'][q].setdefault('children', []).append(i)
    j['nodes'].append({'name': name, 'mesh': 0, 'skin': 0}); j['scenes'] = [{'nodes': [i for i, q in enumerate(G.par) if q < 0] + [nb]}]; j['scene'] = 0
    inv = []
    for i in range(nb): M = np.eye(4); M[:3, :3] = G.B[i]; M[:3, 3] = G.pos[i]; inv.append(np.linalg.inv(M).T.ravel())
    j['skins'] = [{'joints': list(range(nb)), 'inverseBindMatrices': G_.add(np.array(inv, 'f4'), 'MAT4', None), 'name': 'rig'}]
    j['meshes'] = [{'name': name, 'primitives': [{'attributes': {'POSITION': G_.add(vv.astype('f4'), 'VEC3'), 'NORMAL': G_.add(nn.astype('f4'), 'VEC3'), 'TEXCOORD_0': G_.add(uu.astype('f4'), 'VEC2'), 'JOINTS_0': G_.add(top.astype('u1'), 'VEC4'), 'WEIGHTS_0': G_.add(tw.astype('f4'), 'VEC4')}, 'indices': G_.add(ff.reshape(-1, 1).astype('u2'), 'SCALAR', 34963), 'material': 0, 'mode': 4}]}]
    j['animations'] = []
    for cn, (secs, PS) in G.clips.items():
        n = len(PS); t = G_.add(np.linspace(0, secs, n).astype('f4')[:, None], 'SCALAR', None); j['accessors'][t].update(min=[0.], max=[float(np.float32(secs))]); two = None; an = {'name': cn, 'channels': [], 'samplers': []}; d = np.array([p.d for p in PS]); tt = np.array([p.t for p in PS])
        def ch(i, path, A, kind):
            nonlocal two
            if np.abs(A - A[0]).max() < 2e-4:                               # does not move in this clip
                rest = j['nodes'][i][path]
                if min(np.abs(A[0] - rest).max(), np.abs(A[0] + rest).max() if path == 'rotation' else 9) < 2e-4: return
                if two is None: two = G_.add(np.array([[0.], [secs]], 'f4'), 'SCALAR', None); j['accessors'][two].update(min=[0.], max=[float(np.float32(secs))])
                T_, A = two, A[[0, 0]]
            else: T_ = t
            an['samplers'].append({'input': T_, 'output': G_.add(A.astype('f4'), kind, None), 'interpolation': 'LINEAR'}); an['channels'].append({'sampler': len(an['samplers']) - 1, 'target': {'node': i, 'path': path}})
        for i in range(nb):
            q = G.par[i]; Bp = G.B[q] if q >= 0 else np.eye(3); ch(i, 'rotation', quats(Bp.T @ d[:, i] @ G.B[i]), 'VEC4'); base = G.pos[i] - (G.pos[q] if q >= 0 else 0)
            if np.abs(tt[:, i]).max() > 1e-5: ch(i, 'translation', (tt[:, i] + base) @ Bp, 'VEC3')
        j['animations'].append(an)
    for v in j['bufferViews']:
        if v.get('target', 1) is None: v.pop('target')
    path = f'{out or MODELS}/{name}.glb'; G_.save(path); G.model = G_; print(f'{name}: {len(ff)} triangles, {len(vv)} points, {nb} bones, {len(G.clips)} clips, {len(pieces)} pieces, picture {size}, {os.path.getsize(path) // 1024} KB, {time.time() - t0:.0f} s', flush=True); return path

# ------------------------------------------------------------------------------------------------ helpers for the creatures
def one(G, *b):
    """weights: all on one bone, or shares (bone, share, bone, share ...)"""
    W = np.zeros(len(G.names))
    if len(b) == 1: W[G.ix[b[0]]] = 1
    else:
        for n, w in zip(b[::2], b[1::2]): W[G.ix[n]] = w
    return W
def like(P, v, W, k=6):
    """weights of points taken from the nearest places of another skin"""
    d, i = cKDTree(P).query(v, k=k); w = 1 / (d + 2e-3) ** 2; w /= w.sum(1, keepdims=True); return (W[i] * w[..., None]).sum(1)
def clay(G, C, h, tris, soft=.03, run=6, bump=None, focus=(), part=None, dens=1., crease=62, fix=None):
    """a piece out of clay: fine skin, light mesh, weights"""
    from skimage.measure import marching_cubes
    g = C.grid(h, bump); v, f, _, _ = marching_cubes(g.D, 0); v = v * h + g.lo; f = f[:, ::-1]; q = facen(v, f)
    if (q * g.grad(v[f].mean(1))).sum() < 0: f = f[:, ::-1]
    v, f = reduce_(v, f, tris, focus); B, w = C.weights(v, soft); W = np.zeros((len(v), len(G.names)))
    for i, b in enumerate(B): W[:, G.ix[b]] += w[:, i]
    W = smoothw(f, W, run) if run else W
    if fix: W = fix(v, W)
    p = Piece(v, f, W, part or C.part, hi=g, dens=dens, crease=crease); p.clay = C; return p
def taken(G, tris, name=None, keep=None, shape=None, part='body', focus=(), dens=1., step=.0016, crease=75):
    """a body or hair the game has: keep(v, W) which points stay, shape(v, n) moves them"""
    v, f, n, uv, im, W = G.fit(name)
    if keep is not None: m = keep(v, W); f = f[m[f].all(1)]
    if shape is not None: v = shape(v, n)
    u, inv = np.unique(np.round(v, 5), axis=0, return_inverse=True); F = inv.ravel()[f]; nn = vertn(u, F); F = F[np.linalg.norm(facen(u, F), axis=1) > 1e-12]; hi = Hi(v, f, nn[inv.ravel()], uv, im, step); q, F = reduce_(u, F, tris, focus); return Piece(q, F, like(v, q, W), part, hi=hi, dens=dens, crease=crease)
def shellof(G, name, inside, off, part, tris=None, rim=.006, shape=None, back=False, dens=1.):
    """clothes cut out of the body's own skin: inside(v) > 0 is covered, off(v) metres further out"""
    v, f, n, uv, im, W = G.fit(name); u, inv = np.unique(np.round(v, 5), axis=0, return_inverse=True); F = inv.ravel()[f]; F = F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])]; w = np.zeros((len(u), W.shape[1])); w[inv.ravel()] = W; F = F[(inside(u[F].mean(1)) > 0)]
    N = vertn(u, np.unique(inv.ravel()[f], axis=0)); k = np.unique(F); N[k] = nrm(N[k]); o = off(u) if callable(off) else np.full(len(u), off); v2 = u + N * o[:, None]
    if shape is not None: v2 = shape(v2, N)
    e = np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]); s = set(map(tuple, e)); B = [(a, b) for a, b in e if (b, a) not in s]; m = len(u); R = []
    for a, b in B: R += [[b, a, a + m], [b, a + m, b + m]]                 # the edge turns inwards
    V_ = np.vstack([v2, u + N * (o - rim)[:, None]]); F2 = np.vstack([F, np.array(R)]); w = np.vstack([w, w]); q, idx = np.unique(F2, return_inverse=True); V_, w, F2 = V_[q], w[q], idx.reshape(-1, 3)
    if tris and tris < len(F2): a, b = reduce_(V_, F2, tris); w = like(V_, a, w); V_, F2 = a, b
    return Piece(V_, F2, w, part, back=back, dens=dens, crease=70)
def rigid(G, q, b, part, dens=1., crease=70, back=False): return Piece(q[0], q[1], one(G, b) if isinstance(b, str) else b, part, st=q[2] if len(q) > 2 else None, dens=dens, crease=crease, back=back)
def hung(G, q, L, part, dens=1., back=True, n=None):
    """a sheet on chains. L: (chain, sideways 0..1) and per point t = how far down (in links); given as arrays"""
    return Piece(q[0], q[1], L, part, st=q[2], dens=dens, back=back, crease=80, n=n)
def claws(G, tips, part='claw', sides=5):
    """tips: (bone, from, over, to, radius)"""
    L = []
    for b, a, m, e, r in tips: L.append(rigid(G, tube([a, (np.array(a) + m) / 2 + 0, m, e], [r, r * .95, r * .6, r * .06], sides), b, part, dens=1.6))
    return L
def drape(chains, u):
    """for a point at sideways place u (0..n-1, the chains) and link place t: [(bone, share)]"""
    raise NotImplementedError
def cloth(G, names, links, rows, grid, part, dens=1., top=None, close=False, back=True):
    """a sheet whose columns lie between chains. grid(u, t): place for u = 0..len(names)-1 (chains) and t = 0..links; rows = (nu, nt); top = bone that holds its upper edge"""
    nu, nt = rows; Uu = np.linspace(0, len(names) - (0 if close else 1), nu + (1 if close else 0))[:nu]; T = np.linspace(0, links, nt); P = np.array([[grid(u, t) for u in Uu] for t in T]); q = sheet(P, close); W = np.zeros((nu * nt, len(G.names))); n = len(names)
    for i, t in enumerate(T):
        for k, u in enumerate(Uu):
            a = int(math.floor(u)); fu = u - a; m = i * nu + k
            for c, wc in ((a % n if close else min(a, n - 1), 1 - fu), ((a + 1) % n if close else min(a + 1, n - 1), fu)):
                if wc <= 1e-6: continue
                l = min(int(t), links - 1); e = t - l
                L = [(l, 1.)]
                if e > .5 and l < links - 1: x = (e - .5); L = [(l, 1 - x), (l + 1, x)]
                elif e < .5 and l > 0: x = (.5 - e); L = [(l, 1 - x), (l - 1, x)]
                elif e < .5 and l == 0 and top: x = min(1, (.5 - e) * 2); L = [(l, 1 - x), (None, x)]
                for b, x in L: W[m, G.ix[top if b is None else f'{names[c]}{b}']] += wc * x
    return Piece(q[0], q[1], W, part, st=q[2], dens=dens, back=back, crease=85)
# ---- painters. Every one fills s.col, s.hgt (metres), s.rough, s.metal, s.glow for places s.X with normals s.N
def grey(c): return c @ np.array([.3, .59, .11])
def p_skin(s, dark, mid, light, veins=(60, 58, 78), vein=.35, seed=0, blotch=(96, 74, 78)):
    X = s.X; n = fbm(X, 14, seed, 4); m = fbm(X, 70, seed + 3, 3); t = np.clip(.5 + (n - .5) * 1.7 + (m - .5) * .6 + .35 * s.cv - .5 * s.cc, 0, 1); s.col = ramp(t, (0, dark), (.5, mid), (1, light)); v = ridge(X, 26, seed + 7, .035, 2, .01) * sm(.45, .6, fbm(X, 9, seed + 9, 2)); s.col = mix(s.col, c8(*veins), v * vein); s.col = mix(s.col, c8(*blotch), sm(.58, .75, fbm(X, 11, seed + 13, 3)) * .4)
    s.hgt = (m - .5) * .0009 + v * .0006 - s.cc * .0004 + (fbm(X, 420, seed + 5, 2) - .5) * .0005; s.rough = np.clip(.62 + (n - .5) * .3, .4, .9)
def p_cloth(s, dark, mid, light, weave=900, seed=0, dirt=.5, folds=1., low=.0):
    X = s.X; n = fbm(X, 9, seed, 4); m = fbm(X * [1, .35, 1], 60, seed + 2, 3); w = np.sin(X[:, 0] * weave + X[:, 2] * weave * .8) * np.sin(X[:, 1] * weave) if weave else 0; t = np.clip(.48 + (n - .5) * 1.1 + (m - .5) * .9 * folds + .5 * s.cv - .5 * s.cc + .05 * w, 0, 1); s.col = ramp(t, (0, dark), (.5, mid), (1, light)); s.col = s.col * (1 - dirt * .6 * sm(.45, .75, fbm(X, 6, seed + 5, 4)))[:, None]; s.col = s.col * (1 - low * sm(.55, .05, X[:, 1]))[:, None]; s.hgt = (m - .5) * .004 * folds + .00018 * w; s.rough = np.full(s.n, .95)
def p_steel(s, dark, mid, light, seed=0, wear=.6, rust=0., scratch=1., rough=.42, metal=.4):
    X = s.X; n = fbm(X, 22, seed, 4); m = fbm(X, 160, seed + 1, 3); sc = strands(X, np.tile([.3, 1, .2], (s.n, 1)), 900, seed + 2, .02, 8); t = np.clip(.42 + (n - .5) * .9 + (m - .5) * .35 + (sc - .5) * .35 * scratch - .5 * s.cc, 0, 1); s.col = ramp(t, (0, dark), (.5, mid), (1, light)); e = np.clip(s.cv * 2.2 - .35 + (m - .5) * 1.2, 0, 1) * wear; s.col = mix(s.col, c8(*light) * 1.12, e); s.rough = np.clip(rough + (n - .5) * .3 - .1 * e, .2, .95); s.metal = np.full(s.n, metal); s.hgt = (sc - .5) * .0004 * scratch + (m - .5) * .0004 - sm(.70, .76, fbm(X, 45, seed + 8, 2)) * .0012
    if rust: r = np.clip(sm(.5 - .25 * rust, .72 - .2 * rust, fbm(X, 13, seed + 4, 5) + .35 * s.cc - .2 * s.cv), 0, 1); s.col = mix(s.col, ramp(np.clip(m * 1.3 - .15, 0, 1), (0, (28, 17, 12)), (.5, (70, 41, 27)), (1, (116, 72, 45))), r); s.rough = s.rough * (1 - r) + .95 * r; s.metal = s.metal * (1 - r * .9); s.hgt += r * (m - .5) * .0016
def p_bone(s, dark=(58, 48, 34), mid=(150, 132, 98), light=(214, 198, 160), seed=0):
    X = s.X; n = fbm(X, 18, seed, 4); m = fbm(X, 150, seed + 1, 3); c = ridge(X, 30, seed + 5, .02, 3); t = np.clip(.55 + (n - .5) * 1.2 + (m - .5) * .4 + .4 * s.cv - .9 * s.cc - .5 * c, 0, 1); s.col = ramp(t, (0, dark), (.5, mid), (1, light)); s.hgt = (m - .5) * .0008 - c * .0008; s.rough = np.full(s.n, .75)
def p_horn(s, dark=(16, 14, 14), mid=(48, 42, 38), light=(128, 112, 92), seed=0, along=None):
    X = s.X; n = fbm(X, 60, seed, 3); t = np.clip(.45 + (n - .5) * 1.2 + (0 if s.st is None else .22 * np.sin(s.st[:, 1] * 520)), 0, 1); s.col = ramp(t, (0, dark), (.5, mid), (1, light)); s.rough = np.full(s.n, .45); s.hgt = (n - .5) * .0006
def p_leather(s, dark=(22, 14, 9), mid=(64, 42, 27), light=(118, 84, 54), seed=0):
    X = s.X; n = fbm(X, 16, seed, 4); m = fbm(X, 110, seed + 1, 3); a, b, _ = cells(X, 170, seed); w = np.clip((b - a) * 3, 0, 1); t = np.clip(.42 + (n - .5) * 1.1 + (m - .5) * .5 + .7 * s.cv - .5 * s.cc, 0, 1); s.col = ramp(t, (0, dark), (.5, mid), (1, light)) * (.82 + .18 * w)[:, None]; s.hgt = (w - .5) * .0005; s.rough = np.clip(.6 + (n - .5) * .4, .4, .9)
def p_wood(s, dark=(30, 21, 14), mid=(82, 60, 40), light=(140, 110, 78), seed=0, along=(0, 1, 0)):
    g = strands(s.X, np.tile(np.array(along, float), (s.n, 1)), 420, seed, .06, 10); n = fbm(s.X, 20, seed + 1, 3); t = np.clip(.5 + (g - .5) * 1.4 + (n - .5) * .6 + .4 * s.cv, 0, 1); s.col = ramp(t, (0, dark), (.5, mid), (1, light)); s.hgt = (g - .5) * .003; s.rough = np.full(s.n, .9)
def p_fur(s, D, dark, mid, light, seed=0, scale=420, length=.035, deep=1., spread=.5):
    """D: where the hair lies, one direction per place"""
    X = s.X; D = nrm(D - s.N * (D * s.N).sum(1, keepdims=True) * .9); a = strands(X, D, scale, seed, length, 10); b = strands(X, D, scale * .32, seed + 5, length * 2.2, 10); n = fbm(X, 9, seed + 2, 3); t = np.clip(.46 + (a - .5) * 1.0 + (b - .5) * 1.1 + (n - .5) * spread * 1.6 + .25 * s.cv - .3 * s.cc, 0, 1); s.col = ramp(t, (0, dark), (.5, mid), (1, light)); s.hgt = ((a - .5) * .0028 + (b - .5) * .0065) * deep; s.rough = np.full(s.n, .8); s.t = t
def glowat(s, m, col, k=1.): s.glow = np.maximum(s.glow, np.clip(m, 0, 1)[:, None] * c8(*col) * k)
def blood(s, m, seed=0, col=(74, 8, 10)): m = np.clip(m, 0, 1); s.col = mix(s.col, c8(*col) * (.7 + .6 * fbm(s.X, 60, seed, 2))[:, None], m); s.rough = s.rough * (1 - .55 * m)
def ball_(X, c, r): return np.linalg.norm((X - c) / r, axis=1)
def tufts(G, body, spots, part='tuft', dens=1., bend=.35):
    """locks of hair: (place, direction, length, width). They take normals and weights of the skin under them, so they read as fur, not as spikes"""
    vn = vertn(body.v, body.f); t = cKDTree(body.v); V_ = []; F = []; N = []; W = []; ST = []; o = 0
    for p, d, L, w in spots:
        i = t.query(p)[1]; n = vn[i]; d = unit(d); x = unit(np.cross(d, n)); q = np.array(p) - d * L * .12 - n * w * .15; g = V(0, -1, 0) * L * bend
        P = [q + x * w * .7, q - x * w * .7, q + d * L * .5 + x * w * .55 + n * w * .25 + g * .2, q + d * L * .5 - x * w * .55 + n * w * .25 + g * .2, q + d * L + g]; V_ += P; N += [n, n, nrm(n + d * .3), nrm(n + d * .3), nrm(n + d * .6)]; W += [body.W[i]] * 5; ST += [(0, 0), (w, 0), (0, L * .5), (w, L * .5), (w / 2, L)]; T = [[0, 2, 3], [0, 3, 1], [2, 4, 3]]; fn = np.cross(P[2] - P[0], P[3] - P[0]); F += [[o + a for a in (k if fn @ n > 0 else k[::-1])] for k in T]; o += 5
    return Piece(np.array(V_), np.array(F), np.array(W), part, st=np.array(ST), n=np.array(N), back=True, dens=dens)
def ontop(G, P, names, bone, at=.004, down=()):
    """keeps the skin above the floor in these clips; in the clips `down` it also comes down to the floor in the last third"""
    v = np.concatenate([p.v for p in P]); W = np.concatenate([p.W if p.W.ndim == 2 else np.tile(p.W, (len(p.v), 1)) for p in P]); k = np.arange(0, len(v), max(1, len(v) // 2500)); v, W = v[k], W[k]; i = G.ix[bone]
    for c in names:
        PS = G.clips[c][1]; up = []
        for f, p in enumerate(PS):
            y = np.zeros(len(v))
            for b in range(len(G.names)):
                if W[:, b].max() > 0: D, q = p.world(b); y += W[:, b] * ((v - G.pos[b]) @ D[1] + q[1])
            m = np.sort(y)[2]; m = float(np.quantile(y, .035)) if c in down and f > len(PS) * .66 else m; up.append(max(0, at - m) if not (c in down and f > len(PS) * .66) else at - m)
        if c in down: up = np.array(up); up[int(len(PS) * .66) + 1:] = up[-1] if len(up) else 0
        for p, u in zip(PS, up): p.t[i] += G.pose_up(p, i, u) if hasattr(G, 'pose_up') else V(0, u, 0)

# ------------------------------------------------------------------------------------------------ acting: poses given by hands, feet and spine, the same words for every two-legged monster
class Actor:
    """hands: (outwards, up, forward) from the shoulder in arm lengths. feet: (outwards, up, forward) from their resting place in metres, pitch (heel up), turn outwards. spine, neck, hips: (nod forward, turn left, lean to its right)"""
    def __init__(s, G, legs=None, **base):
        s.G = G; s.A = {q: np.linalg.norm(G.p(q + 'ForeArm') - G.p(q + 'Arm')) + np.linalg.norm(G.p(q + 'Hand') - G.p(q + 'ForeArm')) for q in ('Left', 'Right')}; s.legs = legs or s.human_leg; s.feet = 'LeftFoot' in G.ix
        for q in ('Left', 'Right'): G.bend[q + 'Arm'] = (0, 0, -1); G.bend[q + 'UpLeg'] = (0, 0, 1)
        s.k = (abs(G.p('LeftUpLeg')[1] - G.p('LeftFoot')[1]) / .846) if s.feet else 1.
        s.base = dict(hip=(0, 0, 0), hr=(0, 0, 0), sp=(0, 0, 0), nk=(0, 0, 0), L=(.18, -.9, .15), R=(.18, -.9, .15), lp=(.5, -.2, -1), rp=(.5, -.2, -1), lw=(20, 0), rw=(20, 0), fl=(0, 0, 0, 0, 8), fr=(0, 0, 0, 0, 8), cl=(0, 0), gl=None, gr=None, more=None); s.base.update(base)
    def human_leg(s, p, q, m, f):
        """the ball of the foot stays where it is told, the heel lifts by pitch"""
        G = s.G; an, ba = G.p(q + 'Foot'), G.p(q + 'ToeBase'); D = rot(y=m * f[4]) @ rot(x=f[3]); g = V(ba[0], max(ba[1], .0), ba[2]) + V(m * f[0], f[1], f[2]) * s.k; t = g + D @ (an - ba) + V(0, 0, 0); hp = p.world('Hips')[0]; p.ik(q + 'UpLeg', q + 'Leg', q + 'Foot', t, rot(y=m * (f[4] * .7 + 6)) @ V(0, .1, 1), D)
        p.rot(q + 'ToeBase', x=-max(0, f[3]) * .85)
    def pose(s, p, **K):
        G = s.G; k = dict(s.base); k.update(K); p.move('Hips', *(np.array(k['hip'], float) * s.k)); p.turn('Hips', rot(*k['hr'])); sp = np.array(k['sp'], float); nk = np.array(k['nk'], float)
        for b, w in (('Spine', .3), ('Spine1', .35), ('Spine2', .35)): b in G.ix and p.rot(b, *(sp * w))
        p.rot('Neck', *(nk * .45)); p.rot('Head', *(nk * .55))
        if s.feet: [s.legs(p, q, m, k[f]) for q, m, f in (('Left', 1, 'fl'), ('Right', -1, 'fr'))]
        Y = rot(y=k['hr'][1] + sp[1])                                       # hands turn with the chest, but don't nod with it
        for q, m, h, o, w, c in (('Left', 1, 'L', 'lp', 'lw', 0), ('Right', -1, 'R', 'rp', 'rw', 1)):
            g = k['g' + h.lower()]
            if g is not None:                                               # a hand on the ground: place of the wrist in the world, fingers up by so many degrees, turned outwards
                g = np.array(g, float); Yh = rot(y=k['hr'][1] * .6); r = unit(G.p(q + 'Hand') - G.p(q + 'ForeArm')); pr = unit(V(m * r[1], -abs(r[0]), 0)) if m > 0 else unit(V(-abs(r[1]) * -1, -abs(r[0]), 0)); pr = unit(pr - r * (pr @ r)); d = Yh @ rot(y=m * (g[4] if len(g) > 4 else 8)) @ rot(x=-g[3]) @ V(0, 0, 1); pl = unit(V(0, -1, 0) - d * -d[1]); fr = lambda a, b: np.stack([a, b, np.cross(a, b)], 1); q + 'Shoulder' in G.ix and p.rot(q + 'Shoulder', z=m * k['cl'][c]); p.ik(q + 'Arm', q + 'ForeArm', q + 'Hand', V(m * g[0], g[1], g[2]), Y @ (V(*k[o]) * [m, 1, 1]), fr(d, pl) @ fr(r, pr).T); continue
            if k[h] is None: continue
            q + 'Shoulder' in G.ix and p.rot(q + 'Shoulder', z=m * k['cl'][c]); a = V(*k[h]) * [m, 1, 1]; A = s.A[q]; l = np.linalg.norm(a); a = a * (min(l, .985) / max(l, 1e-6)); p.ik(q + 'Arm', q + 'ForeArm', q + 'Hand', p.at(q + 'Arm') + Y @ a * A, Y @ (V(*k[o]) * [m, 1, 1])); ax = unit(G.p(q + 'Hand') - G.p(q + 'ForeArm')); tw = m * k[w][1]; i = G.ix[q + 'ForeArm']; p.d[i] = p.d[i] @ axrot(ax, tw * .5); p.d[G.ix[q + 'Hand']] = axrot(ax, tw * .5) @ rot(z=-m * k[w][0])
        if k['more']: k['more'](p)
        return p
    def go(s, name, secs, fn, fps=24):
        """fn(t) gives the words for this moment; tables of keys are read here"""
        def f(p, t): K = fn(t); K = {a: (keys(t, *b) if isinstance(b, list) else b) for a, b in K.items()}; s.pose(p, **K)
        s.G.clip(name, secs, f, fps); return s
def stride(u, step, lift, g=.5, heel=(38, -12)):
    """where a foot is in a gait: on the ground for the share g of the time, going back evenly. -> up, forward, pitch"""
    u %= 1
    if u < g: q = u / g; return 0., (.5 - q) * step, heel[1] * max(0, 1 - q / .18) + heel[0] * ease((q - .62) / .38)
    q = (u - g) / (1 - g); return lift * math.sin(math.pi * q) ** .9, (-.5 + ease(q)) * step, heel[0] * (1 + .5 * math.sin(math.pi * min(1, q * 1.6))) * (1 - ease((q - .35) / .5)) + heel[1] * ease((q - .6) / .4)
def twitch(t, *at):
    """short jerks at given moments"""
    return sum(a * math.exp(-((t - c) / w) ** 2) for c, w, a in at)
def claw_clips(G, A, S_=None, wild=1., names='Slash Stab Smash Punch Block Dodge Impact Stunned Death Lunge', step=.45, low=-.12, hunch=16, face='down', roar=0.):
    """a monster that fights with its bare claws. Blows land where the server counts them: Slash .25, Stab .05, Smash .4, Punch .5; Lunge leaps from .30 to .63"""
    st = dict(fl=(.05, 0, .16, 0, 14), fr=(.07, 0, -.20, 14, 26)); h = hunch; do = lambda n: n in names.split(); jaw = lambda *k: (lambda p, q: p.rot('Jaw', x=float(q))) if 'Jaw' in G.ix else None; base = dict(sp=(h, 0, 0), nk=(-h * .8, 0, 0), hip=(0, low, 0), **st)
    def J(t, *k):                                                           # the jaw, if it has one
        if 'Jaw' not in G.ix: return None
        a = float(keys(t, *k)); return lambda p: p.rot('Jaw', x=a)
    g_l, g_r = (.42, -.28, .55), (.42, -.32, .50)                           # hands on guard
    if do('Slash'): A.go('Slash', 1.5, lambda t: dict(base, hip=[(0, (0, low, 0)), (.14, (-.05, low - .05, -.10)), (.25, (.03, low - .10, .20)), (.40, (.05, low - .12, .24)), (.75, (0, low, .05)), (1, (0, low, 0))], hr=[(0, (4, 0, 0)), (.14, (0, -28, 0)), (.27, (10, 22, 0)), (.42, (10, 34, 0)), (1, (4, 0, 0))], sp=[(0, (h, 0, 0)), (.14, (h - 14, -34, 4)), (.25, (h + 12, 16, -4)), (.40, (h + 14, 38, -6)), (.8, (h, 4, 0)), (1, (h, 0, 0))], nk=[(0, (-h * .8, 0, 0)), (.14, (-h * .6, 40, 0)), (.27, (-h * 1.1, -26, 6)), (.42, (-h, -40, 0)), (1, (-h * .8, 0, 0))],
        R=[(0, g_r), (.08, (.75, .10, .10)), (.15, (.78, .52, -.10)), (.25, (.05, .02, .95)), (.34, (-.62, -.32, .60)), (.48, (-.55, -.45, .42)), (1, g_r)], rp=[(0, (.6, -.6, -.5)), (.15, (1, .2, -.5)), (.3, (.9, .1, .2)), (1, (.6, -.6, -.5))], rw=[(0, (25, 0)), (.15, (-38, -30)), (.25, (18, -60)), (.4, (48, -60)), (1, (25, 0))], L=[(0, g_l), (.15, (.35, -.15, .62)), (.3, (.75, -.35, -.25)), (.5, (.7, -.4, -.2)), (1, g_l)],
        fl=[(0, st['fl']), (.12, (.05, .06, .20, 0, 12)), (.24, (.05, 0, .16 + step, 0, 10)), (.62, (.05, 0, .16 + step, 0, 10)), (.76, (.05, .05, .25, 0, 12)), (.86, st['fl']), (1, st['fl'])], fr=[(0, st['fr']), (.26, (.07, 0, -.20, 40, 26)), (.6, (.07, 0, -.20, 36, 26)), (.85, st['fr']), (1, st['fr'])], more=J(t, (0, 6), (.14, 16), (.25, 34), (.45, 24), (1, 6))))
    if do('Stab'): A.go('Stab', 1.3, lambda t: dict(base, hip=[(0, (0, low, .05)), (.08, (0, low - .06, .22)), (.2, (0, low - .08, .24)), (.55, (0, low, 0)), (1, (0, low, .05))], sp=[(0, (h, -14, 0)), (.08, (h + 12, 26, 0)), (.22, (h + 10, 28, 0)), (.55, (h, -8, 0)), (1, (h, -14, 0))], nk=[(0, (-h * .8, 10, 0)), (.08, (-h, -24, 0)), (.55, (-h * .8, 6, 0)), (1, (-h * .8, 10, 0))], R=[(0, (.35, -.10, .35)), (.07, (.02, .06, .98)), (.2, (.0, 0, .94)), (.5, (.45, -.2, .15)), (1, (.35, -.10, .35))], rw=[(0, (0, -40)), (.08, (-14, -50)), (.22, (40, -50)), (1, (0, -40))], L=g_l, fl=[(0, st['fl']), (.07, (.05, 0, .30, 0, 10)), (.5, (.05, 0, .30, 0, 10)), (.65, (.05, .05, .22, 0, 12)), (.8, st['fl']), (1, st['fl'])], more=J(t, (0, 14), (.08, 32), (.3, 14), (1, 14))))
    if do('Smash'): A.go('Smash', 1.3, lambda t: dict(base, hip=[(0, (0, low, 0)), (.24, (0, low + .13, -.10)), (.4, (0, low - .22, .26)), (.58, (0, low - .22, .26)), (1, (0, low, 0))], sp=[(0, (h, 0, 0)), (.26, (h - 34, 0, 0)), (.41, (h + 34, 0, 0)), (.58, (h + 32, 0, 0)), (1, (h, 0, 0))], nk=[(0, (-h * .8, 0, 0)), (.26, (-h * .3, 0, 0)), (.41, (-h * 1.7, 0, 0)), (.6, (-h * 1.6, 0, 0)), (1, (-h * .8, 0, 0))], L=[(0, g_l), (.14, (.7, .3, .3)), (.27, (.42, .86, -.08)), (.40, (.16, -.10, .92)), (.5, (.12, -.62, .62)), (.6, (.14, -.62, .6)), (1, g_l)], R=[(0, g_r), (.14, (.7, .3, .3)), (.27, (.42, .86, -.08)), (.40, (.16, -.10, .92)), (.5, (.12, -.62, .62)), (.6, (.14, -.62, .6)), (1, g_r)], lp=[(0, (.6, -.6, -.5)), (.27, (1, .2, .2)), (.42, (1, .1, -.2)), (1, (.6, -.6, -.5))], rp=[(0, (.6, -.6, -.5)), (.27, (1, .2, .2)), (.42, (1, .1, -.2)), (1, (.6, -.6, -.5))], lw=[(0, (25, 0)), (.27, (-45, 0)), (.42, (30, 0)), (.55, (40, 0)), (1, (25, 0))], rw=[(0, (25, 0)), (.27, (-45, 0)), (.42, (30, 0)), (.55, (40, 0)), (1, (25, 0))],
        fl=[(0, st['fl']), (.22, (.08, .05, .20, 0, 14)), (.38, (.08, 0, .20 + step * .8, 0, 12)), (.66, (.08, 0, .20 + step * .8, 0, 12)), (.8, (.05, .05, .25, 0, 12)), (.9, st['fl']), (1, st['fl'])], fr=[(0, st['fr']), (.4, (.07, 0, -.20, 38, 26)), (.66, (.07, 0, -.20, 34, 26)), (.9, st['fr']), (1, st['fr'])], more=J(t, (0, 6), (.26, 26), (.42, 34), (.6, 22), (1, 6))))
    if do('Punch'): A.go('Punch', 1.5, lambda t: dict(base, hip=[(0, (0, low, 0)), (.30, (0, low - .10, -.16)), (.5, (0, low - .06, .34)), (.62, (0, low - .08, .34)), (1, (0, low, 0))], sp=[(0, (h, 0, 0)), (.3, (h - 6, -10, 0)), (.5, (h + 22, 6, 0)), (.64, (h + 20, 14, 6)), (1, (h, 0, 0))], nk=[(0, (-h * .8, 0, 0)), (.3, (-h * .4, 6, 0)), (.44, (-h * 1.9, 0, 0)), (.52, (-h * .5, -6, -14)), (.64, (-h * .6, -26, -12)), (1, (-h * .8, 0, 0))], L=[(0, g_l), (.3, (.85, .12, .20)), (.46, (.12, .02, .80)), (.62, (.10, -.12, .60)), (1, g_l)], R=[(0, g_r), (.3, (.85, .20, .10)), (.48, (.12, .05, .80)), (.62, (.10, -.12, .60)), (1, g_r)], lw=[(0, (25, 0)), (.3, (-30, 10)), (.5, (40, 30)), (.65, (45, 30)), (1, (25, 0))], rw=[(0, (25, 0)), (.3, (-30, 10)), (.5, (40, 30)), (.65, (45, 30)), (1, (25, 0))], lp=[(0, (.6, -.6, -.5)), (.3, (1, -.3, -.3)), (.5, (1, .1, -.2)), (1, (.6, -.6, -.5))], rp=[(0, (.6, -.6, -.5)), (.3, (1, -.3, -.3)), (.5, (1, .1, -.2)), (1, (.6, -.6, -.5))],
        fl=[(0, st['fl']), (.34, (.05, .07, .20, 0, 12)), (.47, (.05, 0, .16 + step, 0, 10)), (.7, (.05, 0, .16 + step, 0, 10)), (.82, (.05, .05, .25, 0, 12)), (.92, st['fl']), (1, st['fl'])], fr=[(0, st['fr']), (.5, (.07, 0, -.20, 42, 26)), (.7, (.07, 0, -.20, 38, 26)), (.92, st['fr']), (1, st['fr'])], more=J(t, (0, 6), (.28, 22), (.44, 40), (.52, 4), (.66, 6), (.8, 16), (1, 6))))
    if do('Block'): A.go('Block', .6, lambda t: dict(base, hip=(0, low - .06 * ease(t * 3), -.10 * ease(t * 3)), sp=(h + 8 * ease(t * 3), 14 * ease(t * 3), 0), nk=(-h * .5, -10 * ease(t * 3), 0), L=[(0, g_l), (.4, (-.18, .10, .52)), (1, (-.18, .10, .50))], R=[(0, g_r), (.4, (-.05, .22, .50)), (1, (-.05, .22, .48))], lw=[(0, (25, 0)), (.4, (-20, 40)), (1, (-20, 40))], rw=[(0, (25, 0)), (.4, (-20, 40)), (1, (-20, 40))]))
    if do('Dodge'): A.go('Dodge', .8, lambda t: dict(base, hip=[(0, (0, low, 0)), (.18, (0, low - .22, 0)), (.42, (0, low + .10, 0)), (.7, (0, low - .20, 0)), (1, (0, low, 0))], hr=[(0, (4, 0, 0)), (.4, (10, 0, -12)), (.7, (8, 0, 8)), (1, (4, 0, 0))], sp=[(0, (h, 0, 0)), (.4, (h + 16, 20, -10)), (.75, (h + 18, 0, 4)), (1, (h, 0, 0))], L=[(0, g_l), (.4, (.75, -.1, .35)), (.75, (.5, -.75, .3)), (1, g_l)], R=[(0, g_r), (.4, (.75, .1, .15)), (.75, (.5, -.75, .3)), (1, g_r)], fl=[(0, st['fl']), (.2, (.05, 0, .16, 20, 14)), (.45, (.05, .22, .10, 40, 14)), (.68, (.10, 0, .16, 0, 14)), (1, st['fl'])], fr=[(0, st['fr']), (.2, (.07, 0, -.20, 30, 26)), (.45, (.07, .26, -.22, 55, 20)), (.68, (.12, 0, -.20, 10, 26)), (1, st['fr'])]))
    if do('Impact'): A.go('Impact', .8, lambda t: dict(base, hip=[(0, (0, low, 0)), (.2, (0, low - .06, -.14)), (.5, (0, low - .05, -.10)), (1, (0, low, 0))], sp=[(0, (h, 0, 0)), (.18, (h - 26, 26, 8)), (.5, (h - 4, 10, 4)), (1, (h, 0, 0))], nk=[(0, (-h * .8, 0, 0)), (.16, (-h * .8 - 26, 24, 14)), (.5, (-h * .4, 0, -6)), (1, (-h * .8, 0, 0))], L=[(0, g_l), (.2, (.8, -.1, .3)), (.55, (.5, -.4, .35)), (1, g_l)], R=[(0, g_r), (.2, (.75, .05, -.1)), (.55, (.5, -.4, .3)), (1, g_r)], fr=[(0, st['fr']), (.16, (.07, .05, -.28, 20, 26)), (.28, (.07, 0, -.38, 10, 26)), (.62, (.07, 0, -.38, 10, 26)), (.78, (.07, .05, -.28, 20, 26)), (.92, st['fr']), (1, st['fr'])], more=J(t, (0, 6), (.15, 34), (.6, 12), (1, 6))))
    if do('Stunned'): A.go('Stunned', 2.8, lambda t: dict(base, hip=(.05 * S(t), low - .10 + .025 * S(t, 2, .1), .03 * S(t, 1, .3)), hr=(6, 6 * S(t, 1, .1), 4 * S(t)), sp=(h + 20 + 5 * S(t, 1, .2), 10 * S(t, 1, .35), 8 * S(t, 1, .05)), nk=(8 + 8 * S(t, 1, .45), 12 * S(t, 1, .6), 16 * S(t, 1, .2)), L=(.14 + .05 * S(t, 1, .3), -.95, .22 + .10 * S(t, 1, .2)), R=(.16 + .05 * S(t, 1, .1), -.95, .20 + .10 * S(t, 1, .5)), lw=(10, 0), rw=(10, 0), more=J(t, (0, 14), (.5, 20), (1, 14))), 16)
    if do('Death'): A.go('Death', 2.6, lambda t: dict(base, hip=[(0, (0, low, 0)), (.12, (0, low + .02, -.12)), (.34, (0, -.40, .02)), (.42, (0, -.42, .04)), (.62, (0, -.80, .34)), (.68, (0, -.775, .36)), (1, (0, -.80, .36))], hr=[(0, (4, 0, 0)), (.12, (-8, 12, 0)), (.36, (4, 0, 0)), (.62, (84, 6, 0)), (1, (86, 6, 0))], sp=[(0, (h, 0, 0)), (.12, (h - 32, 22, 0)), (.36, (h + 14, -4, 4)), (.62, (6, 0, 0)), (1, (2, 0, 0))], nk=[(0, (-h * .8, 0, 0)), (.12, (-34, 10, 0)), (.36, (22, 0, 8)), (.6, (-30, 20, 0)), (.7, (-16, 44, 0)), (1, (-14, 48, 0))], L=[(0, g_l), (.12, (.8, .2, .1)), (.36, (.35, -.88, .1)), (.55, (.45, -.35, .6)), (.64, (.62, -.16, .55)), (1, (.62, -.17, .52))], R=[(0, g_r), (.12, (.7, .3, -.1)), (.36, (.3, -.9, 0)), (.55, (.35, -.4, .55)), (.64, (.45, -.17, -.62)), (1, (.45, -.18, -.62))], lp=[(0, (.6, -.6, -.5)), (.5, (1, .4, -.4)), (1, (1, .4, -.2))], rp=[(0, (.6, -.6, -.5)), (.5, (1, .4, -.4)), (1, (1, .6, .2))], lw=[(0, (25, 0)), (.6, (0, 0)), (1, (4, 0))], rw=[(0, (25, 0)), (.6, (0, 0)), (1, (4, 0))],
        fl=[(0, st['fl']), (.14, (.05, .03, .0, 10, 14)), (.34, (.05, .02, -.42, 64, 10)), (.44, (.05, .02, -.44, 74, 8)), (.62, (.07, .04, -.46, 82, 14)), (1, (.07, .03, -.46, 84, 16))], fr=[(0, st['fr']), (.34, (.07, .02, -.50, 64, 14)), (.44, (.07, .02, -.52, 74, 14)), (.62, (.10, .04, -.54, 82, 24)), (1, (.10, .03, -.54, 84, 26))], more=J(t, (0, 6), (.1, 38), (.4, 26), (1, 20))))
    if do('Lunge'): A.go('Lunge', 1.5, lambda t: dict(base, hip=[(0, (0, low, 0)), (.22, (0, low - .24, -.16)), (.29, (0, low - .22, -.10)), (.38, (0, low + .06, .20)), (.52, (0, low + .04, .22)), (.64, (0, low - .24, .10)), (.76, (0, low - .18, .05)), (1, (0, low, 0))], hr=[(0, (4, 0, 0)), (.25, (14, 0, 0)), (.38, (38, 0, 0)), (.54, (20, 0, 0)), (.66, (14, 0, 0)), (1, (4, 0, 0))], sp=[(0, (h, 0, 0)), (.25, (h + 24, 0, 0)), (.38, (h - 6, 0, 0)), (.54, (h + 14, 0, 0)), (.66, (h + 24, 0, 0)), (1, (h, 0, 0))], nk=[(0, (-h * .8, 0, 0)), (.25, (-h - 26, 0, 0)), (.4, (-h - 30, 0, 0)), (.54, (-h - 4, 0, 0)), (.68, (-h - 20, 0, 0)), (1, (-h * .8, 0, 0))], L=[(0, g_l), (.25, (.5, -.75, -.35)), (.38, (.35, .30, .86)), (.52, (.25, .12, .90)), (.62, (.22, -.5, .7)), (.76, (.4, -.7, .4)), (1, g_l)], R=[(0, g_r), (.25, (.5, -.75, -.35)), (.38, (.35, .38, .82)), (.52, (.25, .16, .90)), (.62, (.22, -.5, .7)), (.76, (.4, -.7, .4)), (1, g_r)], lw=[(0, (25, 0)), (.38, (-30, 0)), (.54, (20, 0)), (.62, (45, 0)), (1, (25, 0))], rw=[(0, (25, 0)), (.38, (-30, 0)), (.54, (20, 0)), (.62, (45, 0)), (1, (25, 0))],
        fl=[(0, st['fl']), (.27, (.05, 0, .16, 8, 14)), (.33, (.05, .02, .02, 50, 12)), (.42, (.05, .26, -.34, 70, 8)), (.54, (.05, .20, .22, 10, 8)), (.62, (.06, 0, .34, 0, 12)), (.8, (.05, 0, .30, 0, 14)), (.9, (.05, .04, .22, 0, 14)), (1, st['fl'])], fr=[(0, st['fr']), (.27, (.07, 0, -.20, 24, 26)), (.33, (.07, .02, -.32, 58, 20)), (.42, (.07, .30, -.56, 78, 12)), (.54, (.07, .16, -.24, 36, 16)), (.62, (.07, 0, -.20, 24, 26)), (1, st['fr'])], more=J(t, (0, 6), (.2, 24), (.36, 42), (.52, 40), (.58, 4), (.75, 16), (1, 6))))

def gallop(A, G, name, secs, step, lift, body, hand, fr=(0, .10), hr_=(.46, .58), gf=.34, gh=.32, sp=(0, 14), nk=0, sway=.02, jaw=(8, 10), fps=30, hx=.0):
    """on all fours: hind feet at phases fr, hands at hr_. body = (height change, pitch of the hips, how much it rocks), hand = (outwards, wrist height, forward of the middle of the step, step)"""
    def f(t):
        a, b = stride(t + fr[0], step, lift, gf, (46, -4)), stride(t + fr[1], step, lift, gf, (46, -4)); c, d = stride(t + hr_[0], hand[3], lift * .8, gh, (0, 0)), stride(t + hr_[1], hand[3], lift * .8, gh, (0, 0)); w = S(t, 1, .02)
        up = lambda q, r: -70 * math.sin(math.pi * np.clip(q[0] / (lift * .8), 0, 1) * .5) + 22 * (q[0] <= 0) * ease((-q[1] / hand[3] + .1) * 1.6)
        return dict(hip=(sway * S(t, 1, .25), body[0] + body[3] * S(t, 1, .30), hx), hr=(body[1] + body[2] * w, 0, 3 * S(t, 1, .2)), sp=(sp[0] + sp[1] * S(t, 1, .52), 3 * S(t, 1, .2), 0), nk=(nk - body[2] * .8 * w - sp[1] * .5 * S(t, 1, .52), 3 * S(t, 1, .1), 0), gl=(hand[0], hand[1] + c[0], hand[2] + c[1], up(c, 0)), gr=(hand[0], hand[1] + d[0], hand[2] + d[1], up(d, 0)), lp=(.35, .2, -1), rp=(.35, .2, -1), fl=(.02, a[0], a[1], a[2], 4), fr=(.02, b[0], b[1], b[2], 4), more=(lambda p: p.rot('Jaw', x=jaw[0] + jaw[1] * S(t, 1, .3))) if 'Jaw' in G.ix else None)
    A.go(name, secs, f, fps)
def hand_(C, G, q, sz, w=1., curl=24, spread=11, nail=.05, part='skin', thumb=True, n=4, bone=None):
    """a clawed hand in clay on the left arm (mirror it), and its claws as pieces' data: [(from, along, down)]"""
    a, b = G.p(q + 'ForeArm'), G.p(q + 'Hand'); d = unit(b - a); pl = unit(V(d[1], -d[0], 0)); s_ = np.cross(d, pl); s_ = s_ if s_[2] > 0 else -s_; bn = bone or q + 'Hand'; o = b + d * sz * .42; M = np.stack([s_, d, pl], 1); C.ell(o, V(.36 * w, .50, .17) * sz, bn, part, k=.02, R=M); tips = []
    for i in range(n):
        u = (i - (n - 1) / 2) / max(1, (n - 1) / 2); r = .078 * sz * w; f = unit(d + s_ * math.tan(math.radians(spread)) * u * -1 * -1); x = b + d * sz * (.80 - .06 * u * u) + s_ * u * .27 * sz * w; L = sz * (.50 - .09 * u * u); g1 = unit(axrot(s_, curl * (1 if (np.cross(s_, d) @ pl) > 0 else -1)) @ f); g2 = unit(axrot(s_, curl * 2.1 * (1 if (np.cross(s_, d) @ pl) > 0 else -1)) @ f); y = x + g1 * L; z = y + g2 * L * .8
        C.cap(x - d * sz * .15, y, r * 1.1, r * .95, bn, part, k=.008); C.ell(y, V(1, 1, 1) * r * 1.12, bn, part, k=.004); C.cap(y, z, r * .95, r * .72, bn, part, k=.006); tips.append((z - g2 * r, g2, pl, r * .8))
    if thumb: x = b + d * sz * .22 + s_ * .30 * sz * w; g1 = unit(s_ * .75 + d * .75 + pl * .35); y = x + g1 * sz * .36; g2 = unit(s_ * .25 + d * .9 + pl * .6); z = y + g2 * sz * .28; r = .088 * sz * w; C.cap(x, y, r * 1.2, r, bn, part, k=.012); C.cap(y, z, r, r * .72, bn, part, k=.006); tips.append((z - g2 * r, g2, pl, r * .8))
    return [(bn, [z, z + g * nail * .4 + p_ * nail * .02, z + g * nail * .78 + p_ * nail * .16, z + g * nail + p_ * nail * .42], r) for z, g, p_, r in tips]
def both(G, L, part='claw', sides=5, dens=1.6, flat=.8):
    """tubes on the left bone and mirrored on the right one: (bone, points, radius)"""
    o = []
    for b, P_, r in L:
        P_ = np.array(P_); rr = r * np.array([1, .86, .5, .05]) if len(P_) == 4 else r * np.linspace(1, .05, len(P_)); o.append(rigid(G, tube(P_, rr, sides, flat), b, part, dens))
        if swap(b) != b: o.append(rigid(G, tube(P_ * MIR, rr, sides, flat), swap(b), part, dens))
    return o

# ================================================================================================ the creatures
ALL = {}
def creature(f): ALL[f.__name__] = f; return f
LOOPS = ('Idle', 'Walk', 'Run', 'Stunned', 'Perch')
def curl(deg_l, deg_r, thumb=.4):
    """bends the fingers in the resting pose"""
    def f(T):
        for q, m, a in (('Left', -1, deg_l), ('Right', 1, deg_r)):
            for n in T.r.names:
                if n.startswith(q + 'Hand') and n != q + 'Hand': k = thumb if 'Thumb' in n else 1.; T.rot(n, z=m * a * k * (1.15 if n[-1] == '2' else 1))
    return f
TIPS = {'m': [((.893, 1.386, -.097), .0065), ((.913, 1.386, -.083), .0072), ((.926, 1.387, -.058), .0078), ((.917, 1.387, -.041), .0075), ((.851, 1.332, .006), .0085)], 'f': [((.730, 1.397, -.071), .0055), ((.748, 1.397, -.049), .006), ((.761, 1.396, -.027), .0065), ((.756, 1.397, -.005), .0062), ((.658, 1.355, .022), .007)]}
def nails(G, sex, length, part='claw', sides=5):
    """claws on the finger tips of player_m / player_f; places are given in his T-pose and go along with the bent fingers"""
    L = []
    for q, m in (('Left', 1), ('Right', -1)):
        for k, (t, r) in enumerate(TIPS[sex]):
            b = q + 'HandIndex3' if k < 4 or q + 'HandThumb3' not in G.D0 else q + 'HandThumb3'
            if sex == 'f' and k < 4: b = q + 'Hand' + ('Pinky3', 'Ring3', 'Middle3', 'Index3')[k]
            if k == 4 and sex == 'm': b = q + 'Hand'
            D, o, p0 = G.D0[b]; t = np.array(t) * [m, 1, 1]; d = (V(m, -.05, 0) if k < 4 else unit(V(m * .55, -.75, .35))); w = lambda x: D @ (x - p0) + o; a = t - d * .012; L.append(rigid(G, tube([w(a), w(t + d * length * .35), w(t + d * length * .75 + V(0, -length * .12, 0)), w(t + d * length + V(0, -length * .34, 0))], [r, r * .85, r * .5, r * .06], sides, .8), q + 'Hand', part, dens=1.6))
    return L
EYE = {'m': (.0355, 1.6332, .0805), 'f': (.0310, 1.5740, .0880)}
MOUTH = {'m': (0, 1.559, .098), 'f': (0, 1.5153, .1054)}
def undead_face(s, sex, eye=(255, 40, 16), power=1., sunk=.75, lips=(92, 26, 30), r=1.):
    """dark eye holes with something red in them, for the faces of player_m / player_f"""
    X = s.X; e = V(*EYE[sex]); a = X * [1, 1, 1]; a = np.stack([np.abs(X[:, 0]) - e[0], X[:, 1] - e[1], X[:, 2] - e[2]], 1); fr = sm(.0, .03, X[:, 2] - e[2] + .035); d = np.linalg.norm(a / [1.25, 1., 1.6], axis=1); s.col = mix(s.col, c8(30, 14, 18), sunk * sm(.030, .008, d) * fr); s.col = mix(s.col, c8(24, 6, 8), .9 * sm(.0125, .0085, np.linalg.norm(a / [1.35, .72, 3], axis=1)) * fr); i = np.linalg.norm(a[:, :2] / [1.1, 1.], axis=1); g = sm(.0074 * r, .0048 * r, i) * fr; s.col = mix(s.col, c8(*eye), g); glowat(s, g * (1 - .55 * sm(.0026, .0014, i)) + .16 * sm(.017, .005, i) * fr, eye, power); m = V(*MOUTH[sex]); q = np.linalg.norm((X - m) / [.027, .0085, .03], axis=1); s.col = mix(s.col, c8(*lips), .8 * sm(1.1, .7, q)); s.col = mix(s.col, c8(14, 4, 6), sm(.0022, .0010, np.abs(X[:, 1] - m[1] - .0015)) * sm(.026, .020, np.abs(X[:, 0])) * (X[:, 2] > m[2] - .035))
def bites(s, c, seed=3):
    """two holes in the side of the neck, bruised, a dry trickle under them"""
    X = s.X; c = V(*c); d = np.linalg.norm(X - c, axis=1); s.col = mix(s.col, c8(70, 26, 44), .7 * sm(.045, .008, d + .012 * fbm(X, 90, seed, 2))); v = ridge(X, 38, seed, .05, 2, .01) * sm(.085, .02, d); s.col = mix(s.col, c8(52, 18, 48), v * .8)
    for o in (.0095, -.0095): h = np.linalg.norm(X - c - [o * .3, 0, o], axis=1); s.col = mix(s.col, c8(30, 2, 4), sm(.0058, .003, h)); s.hgt -= .0015 * sm(.006, .002, h); t = (np.abs(X[:, 2] - c[2] - o - .004 * np.sin(X[:, 1] * 90)) < .0028) & (X[:, 1] < c[1]) & (X[:, 1] > c[1] - .075) & (d < .10); blood(s, t * .85, seed)
def rags(X, y0, amp, f=28, seed=0): return y0 + amp * ((fbm(X * [1, .15, 1], f, seed, 2) - .5) * 2.6 + .5 * (fbm(X * [1, .1, 1], f * 2.7, seed + 1, 1) - .5))
def thrall_clips(G, sex):
    A = Actor(G, sp=(20, 0, 0), nk=(-16, 0, 0)); low = -.09; lift = lambda t: .012 * S(t)
    A.go('Idle', 4., lambda t: (lambda j, k: dict(hip=(.03 * S(t, 1, .1), low + .012 * S(t, 2) - .015 * abs(j), .01 * S(t, 1, .3)), hr=(3, 4 * S(t, 1, .1), 3 * S(t, 1, .1)), sp=(24 + 2.5 * S(t, 2, .1), 6 * S(t, 1, .15) + 12 * j, 5 * S(t, 1, .1) - 6 * k), nk=(-20 + 10 * k, 14 * S(t, 1, .4) + 26 * k, 20 + 5 * S(t, 1, .2) - 34 * j), L=(.06 + .03 * S(t, 2, .2) + .10 * k, -.82 + .04 * S(t, 1, .4), .30 + .08 * j), R=(.05 + .03 * S(t, 2, .6), -.70 + .05 * S(t, 1, .1) + .10 * j, .46 + .06 * k), lp=(.45, -.2, -1), rp=(.45, -.2, -1), lw=(28 + 14 * S(t, 3, .2), -20), rw=(28 + 14 * S(t, 3, .6), -20), cl=(8 + 5 * k, 10 + 5 * j), fl=(.04, 0, .10, 0, 10), fr=(.06, 0, -.12, 8, 24)))(twitch(t, (.30, .018, 1), (.345, .016, -.6)), twitch(t, (.66, .02, 1), (.71, .016, -.5), (.75, .014, .4))))
    def gait(step, lft, g, lean, reach, bob, h, tw):
        def f(t):
            u = t + .035 * S(t, 2, .1); a, b = stride(u + .25, step, lft, g), stride(u + .75, step, lft, g); j = twitch(t, (.35, .04, 1), (.83, .035, -.7)); return dict(hip=(.018 * S(u, 1, .25), h + bob * S(u, 2, .12), .02), hr=(6, 9 * S(u, 1, .02), 4 * S(u, 1, .25)), sp=(lean + 4 * S(u, 2, .2), -14 * S(u, 1, .02), 5 * S(u) + 6 * j), nk=(-lean * .95 + 4 * S(u, 2, .4), 8 * S(u, 1, .02), 16 - 20 * j), L=(reach[0] + .06 * S(u, 1, .3), reach[1] + .12 * S(u, 1, .1) + .1 * j, reach[2] + .16 * S(u, 1, .02)), R=(reach[0] + .06 * S(u, 1, .8), reach[1] + .12 * S(u, 1, .6), reach[2] - .16 * S(u, 1, .02)), lp=(1, -.3, -.5), rp=(1, -.3, -.5), lw=(-8 + 22 * S(u, 2, .3), -20), rw=(-8 + 22 * S(u, 2, .8), -20), cl=(10, 10), fl=(.02, a[0], a[1], a[2], 6), fr=(.03, b[0], b[1], b[2], 10))
        return f
    A.go('Run', .58, gait(1.05 if sex == 'm' else .86, .20, .42, 34, (.16, -.10, .78), .035, -.13, 1), 30); A.go('Walk', 1.1, gait(.52, .09, .62, 26, (.22, -.62, .45), .014, -.09, 1)); claw_clips(G, A, hunch=22, low=low, step=.42)
    A.go('CastTarget', 1.1, lambda t: dict(hip=(0, low, 0), sp=[(0, (20, 0, 0)), (.4, (-6, 0, 0)), (.6, (26, 0, 0)), (1, (20, 0, 0))], nk=[(0, (-16, 0, 10)), (.4, (-20, 0, 0)), (.6, (-28, 0, 0)), (1, (-16, 0, 10))], L=[(0, (.3, -.6, .4)), (.4, (.6, .5, .2)), (.6, (.15, .1, .95)), (1, (.3, -.6, .4))], R=[(0, (.3, -.6, .4)), (.4, (.6, .5, .2)), (.6, (.15, .1, .95)), (1, (.3, -.6, .4))], fl=(.04, 0, .12, 0, 10), fr=(.06, 0, -.16, 10, 24)))
@creature
def vamp_thrall_m(out):
    """a villager somebody drinks from: sheepskin vest, torn shirt, one shoe left, eyes like embers"""
    G = Rig.of('player_m', bind=curl(24, 30)); EX = EYE['m']
    G.chain('Tail', 'Hips', [(0, .985, -.13), (0, .86, -.165), (0, .70, -.18)], .05, 1, 1.2, .01, [0, 1]); G.chain('Sash', 'Hips', [(.13, .96, .09), (.15, .80, .115), (.155, .62, .12)], .03, 1, 1.4, .01, [0, 1])
    for q in ('Left', 'Right'): G.cap(q + 'UpLeg', q + 'Leg', .085)
    def shape(v, n):
        v = v.copy(); ax = np.abs(v[:, 0]); hd = v[:, 1] > 1.50; g = np.exp(-((ax - .058) / .022) ** 2 - ((v[:, 1] - 1.578) / .026) ** 2 - ((v[:, 2] - .055) / .05) ** 2) * hd; e = np.exp(-((ax - EX[0]) / .018) ** 2 - ((v[:, 1] - EX[1]) / .012) ** 2) * (v[:, 2] > .04); t = np.exp(-((ax - .078) / .02) ** 2 - ((v[:, 1] - 1.655) / .03) ** 2 - ((v[:, 2] - .04) / .05) ** 2) * hd; c = np.exp(-((ax - .057) / .014) ** 2 - ((v[:, 1] - 1.605) / .010) ** 2) * (v[:, 2] > .03) * hd
        v = v - n * (g * .013 + e * .0065 + t * .006 - c * .004)[:, None]; b = sm(.72, .95, v[:, 1]) * sm(1.35, 1.1, v[:, 1]) * (ax < .22); v = v - n * (b * .012)[:, None]; return v
    P = [taken(G, 5200, shape=shape, focus=[(V(0, 1.62, .04), .16, 2.0)], dens=1.)]; P[0].part = 'body'
    H = taken(G, 1500, 'hair_tousled_m', part='hair', dens=.9, shape=lambda v, n: v + V(0, -.10, -.10) * (sm(1.70, 1.52, v[:, 1]) * (.55 + .9 * fbm(v, 60, 5, 2)))[:, None] * (v[:, 2] < .05)[:, None]); P.append(H)
    front = lambda X: (np.abs(X[:, 0] + .01) > .035 + .10 * sm(1.18, .95, X[:, 1]) + .02 * (fbm(X, 30, 9, 2) - .5)) | (X[:, 2] < 0)
    P.append(shellof(G, None, lambda X: np.where((X[:, 1] > rags(X, .90, .05, 22, 4)) & (X[:, 1] < 1.455) & (np.abs(X[:, 0]) < .185 + .02 * (fbm(X, 40, 2, 2) - .5)) & front(X), 1, -1), lambda v: .016 + .010 * fbm(v, 26, 6, 3), 'vest', 1500, .017))
    P.append(cloth(G, ['Tail'], 2, (7, 9), lambda u, t: V(0, 0, 0), 'shirt') if 0 else None); P.pop()
    fl = lambda ch, x0, z0, w, y0, l, s_, seed: (lambda R: hung(G, sheet(np.array([[(x0 + (u * w) * (1 + .15 * t), y0 - l * t * (1 - (.22 * R[k] if t > .9 else 0)) + .006 * math.sin(u * 7), z0 + s_ * (.035 * t + .02 * t * t - .05 * (u * w / .16) ** 2) + s_ * .010 * math.sin(u * 8 + 2 * t)) for k, u in (list(enumerate(np.linspace(-1, 1, 9))) if s_ < 0 else list(enumerate(np.linspace(-1, 1, 9))))] for t in np.linspace(0, 1, 8)])[:, ::(-1 if s_ < 0 else 1)]), None, 'shirt'))(np.random.RandomState(seed).rand(9))
    def share(p, ch, y0, l, top='Hips'): t = np.clip((y0 - p.v[:, 1]) / l, 0, 1) * 2; W = np.zeros((len(p.v), len(G.names))); a = np.clip(t - .5, 0, 1); W[:, G.ix[ch + '0']] = 1 - a; W[:, G.ix[ch + '1']] = a; k = np.clip(1 - t * 2.5, 0, 1); W *= (1 - k)[:, None]; W[:, G.ix[top]] += k; p.W = W; return p
    P.append(share(fl('Tail', 0, -.128, .15, .985, .30, -1, 3), 'Tail', .985, .30)); P.append(share(fl('Sash', .135, .088, .042, .965, .36, 1, 5), 'Sash', .965, .36)); P[-1].part = 'sash'
    P += nails(G, 'm', .034)
    for x in (.0135, -.0135): P.append(rigid(G, tube([(x, 1.5625, .0985), (x, 1.5575, .1003), (x * .95, 1.5495, .1008)], [.0030, .0026, .0004], 4), 'Head', 'fang', dens=2))
    thrall_clips(G, 'm'); G.swing(LOOPS, {'Run': 5., 'Walk': 1.2})
    def paint(s):
        X, N = s.X, s.N; y = X[:, 1]; n = fbm(X, 12, 1, 4)
        if s.part == 'body':
            lum = grey(s.src); r, g, b = s.src.T; W = like(P[0].v, X, P[0].W, 3); arm = W[:, G.ix['LeftForeArm']] + W[:, G.ix['LeftHand']] + W[:, G.ix['RightForeArm']] + W[:, G.ix['RightHand']]; head = W[:, G.ix['Head']] + W[:, G.ix['Neck']]; ar = W[:, G.ix['LeftArm']] + W[:, G.ix['RightArm']]
            skin = np.maximum(sm(.35, .6, head) * sm(1.455, 1.475, y + .25 * (s.X[:, 2] < -.03) * -.08), sm(.45, .6, arm)); tornarm = ar * sm(.50, .53, n + .15 * (X[:, 0] > 0)); foot = sm(.50, .47, y + .03 * (n - .5)) * (X[:, 0] < 0); chest = sm(.055, .035, np.abs(X[:, 0] + .006) + .25 * np.maximum(0, 1.40 - y) - .02 * n) * (X[:, 2] > 0) * sm(1.18, 1.24, y); knee = np.maximum(sm(.075, .05, np.linalg.norm((X - G.p('LeftLeg') - [.01, .02, .05]) / [1, 1.3, 1.6], axis=1) + .05 * n), sm(.06, .045, np.linalg.norm((X - G.p('RightUpLeg') - [-.03, -.20, .06]) / [.8, 1.6, 1.6], axis=1) + .05 * n)); belly = sm(.06, .05, np.linalg.norm((X - V(-.10, 1.08, .10)) / [1, 1.3, 2], axis=1) + .06 * n); sk = np.clip(np.maximum.reduce([skin, tornarm, foot, chest, knee, belly]), 0, 1)
            legs = sm(.97, .93, y) * (1 - sk); wrap = (y < .50) * (X[:, 0] > 0); cl = Skin('c', X, N); cl.cv, cl.cc = s.cv, s.cc; p_cloth(cl, (34, 30, 28), (104, 97, 86), (168, 160, 142), 850, 3, .9); c2 = Skin('t', X, N); p_cloth(c2, (20, 18, 18), (62, 54, 47), (110, 98, 84), 700, 8, .9); s.col = mix(cl.col, c2.col, sm(.955, .935, y) * (y > .0)); s.hgt = cl.hgt * .7; shade = np.clip(lum * 1.35 + .25, .55, 1.25); s.col *= shade[:, None]
            band = (y * 17 + np.arctan2(X[:, 2], X[:, 0] - .095) / (2 * np.pi) * 1.0) % 1; w = wrap.astype(float) * sm(.47, .455, y + .02 * n); s.col = mix(s.col, ramp(n, (.3, (70, 62, 52)), (.7, (134, 122, 102))) * (.55 + .45 * sm(0, .22, band) * sm(1, .9, band))[:, None], w); s.hgt = np.where(w > .5, .003 * sm(0, .25, band) * sm(1.0, .93, band), s.hgt); sh = (y < .085) * (X[:, 0] > 0); s.col = mix(s.col, ramp(n, (.3, (26, 17, 11)), (.7, (74, 50, 32))), sh); belt = sm(.026, .020, np.abs(y - .985 + .0 * X[:, 0])) * (1 - sk * 0) * (np.abs(X[:, 0]) < .2); s.col = mix(s.col, ramp(n, (.3, (24, 14, 10)), (.7, (78, 48, 30))), belt)
            k = Skin('s', X, N); k.cv, k.cc = s.cv, s.cc; p_skin(k, (62, 62, 70), (126, 128, 132), (176, 178, 176), (64, 56, 88), .6, 2, (92, 74, 84)); lk = np.where(head > .4, lum / .66, lum / .74); k.col = k.col * np.clip(.30 + .74 * lk, .38, 1.18)[:, None]; e = np.clip(4 * sk * (1 - sk), 0, 1) * (1 - skin); s.col = mix(s.col, k.col, sk); s.col = mix(s.col, c8(18, 12, 12), e * .8); s.hgt = np.where(sk > .5, k.hgt - .002 * (1 - skin), s.hgt); s.rough = np.where(sk > .5, k.rough, .95)
            m = sm(.25, .7, arm) * sm(.55, .05, np.minimum(np.linalg.norm(X - G.p('LeftHand') - V(.10, -.12, 0), axis=1), np.linalg.norm(X - G.p('RightHand') - V(-.10, -.12, 0), axis=1)) * 3); s.col *= (1 - .55 * m)[:, None]; undead_face(s, 'm', lips=(74, 34, 40)); bites(s, (.0585, 1.482, -.004))
            t = sm(.030, .012, np.abs(X[:, 0] + .004 * np.sin(y * 60))) * (y < 1.556) * (y > 1.505) * (X[:, 2] > .06) * sm(.5, .62, fbm(X * [1, .2, 1], 160, 4, 2)); blood(s, t * .8); blood(s, .85 * sm(.60, .72, fbm(X, 13, 31, 4)) * sm(1.05, 1.25, y) * sm(1.47, 1.42, y) * (X[:, 2] > 0) * (1 - sk * .3)); s.col *= (1 - .45 * sm(.25, .0, y))[:, None]
        elif s.part == 'vest': p_leather(s, (30, 22, 17), (84, 66, 50), (140, 116, 90), 4); f = np.clip(sm(.024, .004, np.abs(np.abs(X[:, 0] + .01) - .05 - .10 * sm(1.18, .95, y))) * (X[:, 2] > 0) + sm(.98, .93, y + .05 * n) + sm(.155, .175, np.abs(X[:, 0])) + sm(1.425, 1.445, y), 0, 1); k = Skin('w', X, N); k.cv, k.cc = s.cv, s.cc; p_fur(k, N * .3 + V(0, -1, .1), (44, 40, 36), (118, 110, 98), (176, 168, 150), 5, 240, .02, 1.2); s.col = mix(s.col, k.col, f); s.hgt = s.hgt * (1 - f) + k.hgt * f; st = sm(.0022, .001, np.abs((y * 1.0 + X[:, 0] * .4) % .055 - .027)) * (1 - f); s.col = mix(s.col, c8(120, 40, 34), st * .7 * sm(1.1, 1.2, y)); blood(s, .8 * sm(.60, .70, fbm(X, 11, 37, 4)) * (X[:, 2] > 0))
        elif s.part == 'hair': p_fur(s, V(0, -1, -.35) + N * .1, (10, 9, 10), (34, 31, 32), (92, 88, 88), 6, 520, .04)
        elif s.part in ('shirt', 'sash'): p_cloth(s, *(((34, 30, 28), (100, 93, 82), (160, 152, 136)) if s.part == 'shirt' else ((26, 8, 9), (66, 20, 20), (104, 44, 36))), 850, 3, .9); s.col *= (1 - .5 * sm(.80, .60, y))[:, None]
        elif s.part == 'claw': p_horn(s, (20, 14, 14), (60, 48, 42), (120, 104, 86)); s.col *= .8
        elif s.part == 'fang': s.col[:] = c8(214, 204, 176); s.rough[:] = .35
    return save(G, P, paint, 'vamp_thrall_m', 2048, 1024, out=out)

def skirt(G, name, n, radii, ys, zoff, parent='Hips', **k):
    """n strings of bones round the hips; radii (x, z) and heights per link end. -> place on the skirt for (string number, link)"""
    def at(u, t, fold=0., m=2, out=0.):
        a = 2 * math.pi * u / n; T = np.arange(len(ys)); rx, rz = np.interp(t, T, [r[0] for r in radii]), np.interp(t, T, [r[1] for r in radii]); w = fold * t / (len(ys) - 1) * math.cos(a * n * m / 1.) + out; return V((rx + w) * math.sin(a), np.interp(t, T, ys), (rz + w) * math.cos(a) + np.interp(t, T, zoff))
    for i in range(n): G.chain(f'{name}{i}_', parent, [at(i, t) for t in range(len(ys))], out=(math.sin(2 * math.pi * i / n), 0, math.cos(2 * math.pi * i / n)), **k)
    for i in range(n): G.tie(f'{name}{i}_', f'{name}{(i + 1) % n}_')
    return at
@creature
def vamp_thrall_f(out):
    """the same thing happened to her: head scarf, apron, a skirt that has seen the graveyard"""
    keep = MIX; G = Rig.of('player_f', keep=keep, bind=curl(22, 28)); EX = EYE['f']; ys = [.965, .74, .50, .24]; at = skirt(G, 'Sk', 8, [(.137, .114), (.215, .20), (.27, .262), (.305, .30)], ys, [-.005, -.01, -.015, -.02], stiff=.02, weight=1., drag=1.1, thick=.012)
    for q in ('Left', 'Right'): G.cap(q + 'UpLeg', q + 'Leg', .118); G.cap(q + 'Leg', q + 'Foot', .08)
    for q, x in (('L', .055), ('R', -.055)): G.chain('Knot' + q, 'Head', [(x * .3, 1.50, -.105), (x, 1.43, -.135), (x * 1.4, 1.35, -.14)], .05, .7, 1.6, .008, [])
    def shape(v, n):
        v = v.copy(); ax = np.abs(v[:, 0]); hd = v[:, 1] > 1.47; g = np.exp(-((ax - .050) / .018) ** 2 - ((v[:, 1] - 1.527) / .020) ** 2 - ((v[:, 2] - .06) / .045) ** 2) * hd; e = np.exp(-((ax - EX[0]) / .015) ** 2 - ((v[:, 1] - EX[1]) / .011) ** 2) * (v[:, 2] > .05); return v - n * (g * .010 + e * .005)[:, None]
    P = [taken(G, 5400, shape=shape, focus=[(V(0, 1.57, .04), .15, 2.0)])]
    P.append(taken(G, 1500, 'hair_long_f_h', part='hair', dens=.8, shape=lambda v, n: v + n * .012 * (fbm(v * [1, .2, 1], 70, 3, 2) - .5)[:, None]))
    scarf = lambda X: (X[:, 1] > np.where(X[:, 2] > .02, 1.612 + .05 * (np.abs(X[:, 0]) < .03) * 0 - .9 * np.maximum(0, np.abs(X[:, 0]) - .055), 1.52 - .25 * (X[:, 2] + .03) * 0)) & (X[:, 1] > 1.50)
    P.append(shellof(G, None, lambda X: np.where(scarf(X), 1, -1), lambda v: .013 + .010 * sm(.02, -.08, v[:, 2]) + .004 * fbm(v * [1, .4, 1], 40, 3, 2), 'scarf', 900, .014))
    for i, (q, x) in enumerate((('L', .055), ('R', -.055))): R_ = np.random.RandomState(4 + i); P.append(cloth(G, [f'Knot{q}'] * 2, 2, (4, 6), lambda u, t, x=x: V(x * .3 + (x * .7) * t * .8 + (.5 - u) * (.030 + .018 * t), 1.50 - .075 * t, -.112 - .018 * t - .006 * math.cos(u * 3)), 'scarf', top='Head'))
    r1 = np.random.RandomState(6).rand(64); P.append(cloth(G, [f'Sk{i}_' for i in range(8)], 3, (28, 9), lambda u, t: at(u, t - (.28 * r1[int(u * 28 / 8 + .5) % 28] if t > 2.95 else 0), .016, 2 / 1.), 'skirt', top='Hips', close=True)); r2 = np.random.RandomState(9).rand(16)
    P.append(cloth(G, [f'Sk{i}_' for i in (7, 0, 1)], 3, (8, 8), lambda u, t: at(u - 1, (t * .84 - (.35 * r2[int(u * 4)] if t > 2.95 else 0)), .012, 2 / 1., .014 + .004 * math.cos(u * 9)) * [.92 - .05 * t * 0, 1, 1], 'apron', top='Hips'))
    P += nails(G, 'f', .036)
    for x in (.011, -.011): P.append(rigid(G, tube([(x, 1.5175, .1050), (x, 1.5135, .1068), (x * .95, 1.5055, .1070)], [.0026, .0022, .0004], 4), 'Head', 'fang', dens=2))
    thrall_clips(G, 'f'); G.swing(LOOPS, {'Run': 5., 'Walk': 1.2})
    def paint(s):
        X, N = s.X, s.N; y = X[:, 1]; n = fbm(X, 12, 1, 4)
        if s.part == 'body':
            lum = grey(s.src); W = like(P[0].v, X, P[0].W, 3); g = lambda *b: sum(W[:, G.ix[q]] for q in b); arm = g('LeftForeArm', 'LeftHand', 'RightForeArm', 'RightHand'); hand = g('LeftHand', 'RightHand'); hd = g('Head', 'Neck'); ar = g('LeftArm', 'RightArm'); sat = s.src.max(1) - s.src.min(1)
            blouse = sm(.62, .78, lum) * sm(.16, .10, sat); neck = sm(1.30, 1.34, y) * (1 - blouse) * (ar < .5) * sm(1.0, .5, arm * 3); torn = np.maximum(sm(.52, .55, n + .10 * (X[:, 0] < 0)) * np.clip(ar + arm, 0, 1), sm(.62, .66, n) * (y > 1.0) * (y < 1.3)); sk = np.clip(np.maximum.reduce([sm(.35, .6, hd), neck * (y > 1.30), sm(.3, .6, hand), torn, sm(.55, .5, y)]), 0, 1); c = Skin('c', X, N); p_cloth(c, (38, 34, 32), (118, 108, 94), (180, 170, 150), 900, 4, .9); belt = sm(.30, .22, lum) * (y > .92) * (y < 1.12) * (np.abs(X[:, 0]) < .16); s.col = c.col * np.clip(lum * .9 + .25, .4, 1.2)[:, None]; s.hgt = c.hgt * .7; s.rough = c.rough; s.col = mix(s.col, ramp(n, (.3, (24, 15, 11)), (.7, (80, 52, 34))), np.maximum(belt, sm(.42, .30, lum) * (y > 1.0) * (hd < .3) * (1 - np.clip(ar + arm, 0, 1)) * (sat > .12)))
            k = Skin('s', X, N); p_skin(k, (66, 64, 74), (134, 134, 140), (186, 186, 186), (64, 54, 90), .6, 7, (96, 74, 88)); k.col = k.col * np.clip(.28 + .80 * lum / .74, .4, 1.15)[:, None]; k.col = mix(k.col, k.col * [.42, .36, .34], sm(.42, .1, y) * .75); e = np.clip(4 * sk * (1 - sk), 0, 1) * (y > .6); d = Skin('d', X, N); p_cloth(d, (18, 18, 22), (50, 48, 58), (92, 88, 98), 800, 6, 1.); s.col = mix(s.col, d.col, sm(.95, .92, y)); s.col = mix(s.col, k.col, sk); s.col = mix(s.col, c8(20, 12, 13), e * .6 * (hd < .3)); s.hgt = np.where(sk > .5, k.hgt, s.hgt); s.rough = np.where(sk > .5, k.rough, .95); undead_face(s, 'f', lips=(96, 24, 32)); bites(s, (.0465, 1.435, .004)); t = sm(.022, .010, np.abs(X[:, 0] - .006 + .004 * np.sin(y * 60))) * (y < 1.513) * (y > 1.46) * (X[:, 2] > .06) * sm(.5, .62, fbm(X * [1, .2, 1], 160, 4, 2)); blood(s, t * .85); blood(s, .85 * sm(.58, .70, fbm(X, 14, 33, 4)) * sm(1.05, 1.2, y) * (y < 1.42) * (X[:, 2] > 0))
        elif s.part == 'hair': p_fur(s, V(0, -1, -.1) + N * .05, (9, 8, 9), (38, 32, 30), (98, 90, 84), 6, 520, .05)
        elif s.part == 'scarf':
            p_cloth(s, (24, 7, 9), (72, 20, 22), (118, 46, 40), 900, 5, .8); a, b, i = cells(X, 34, 3); f = sm(.26, .2, a) * (i > .45); s.col = mix(s.col, c8(176, 150, 96), f * .55); s.col = mix(s.col, c8(30, 44, 34), sm(.12, .08, a) * (i > .45) * .8)
        elif s.part == 'skirt': p_cloth(s, (18, 18, 22), (50, 48, 58), (92, 88, 98), 800, 6, 1.); v = 3 - np.interp(y, ys[::-1], range(4)); s.col = mix(s.col, c8(112, 30, 30), sm(.010, .006, np.abs(y - .335)) * .8 + sm(.006, .003, np.abs(y - .36)) * .7); s.col = mix(s.col, c8(48, 40, 30), .75 * sm(.42, .20, y + .10 * (n - .5)))
        elif s.part == 'apron': p_cloth(s, (48, 44, 38), (134, 124, 106), (188, 180, 158), 900, 8, 1.); s.col = mix(s.col, c8(118, 32, 30), .7 * sm(.006, .003, np.abs((X[:, 0] * 40 % 1 - .5) * .025 + ((y * 22) % 1 - .5) * .03 * np.sign((X[:, 0] * 40 % 1) - .5))) * sm(.02, .015, np.abs(y - .46))); blood(s, .9 * sm(.54, .66, fbm(X, 10, 41, 4)) * sm(.95, .8, y)); s.col = mix(s.col, c8(60, 50, 38), .6 * sm(.55, .35, y + .1 * (n - .5)))
        elif s.part == 'claw': p_horn(s, (20, 14, 14), (60, 48, 42), (120, 104, 86)); s.col *= .8
        elif s.part == 'fang': s.col[:] = c8(214, 204, 176); s.rough[:] = .35
    return save(G, P, paint, 'vamp_thrall_f', 2048, 1024, out=out)
@creature
def ghoul_m(out):
    """Grave Ghoul: eats what is buried. Long arms, a mouth too wide, runs on hands and feet"""
    G = Rig(); B = G.bone; B('Root', None, (0, 0, 0)); B('Hips', 'Root', (0, .84, -.03)); B('Spine', 'Hips', (0, .92, -.035)); B('Spine1', 'Spine', (0, 1.03, -.045)); B('Spine2', 'Spine1', (0, 1.16, -.05)); B('Neck', 'Spine2', (0, 1.325, .005)); B('Head', 'Neck', (0, 1.40, .075)); B('Jaw', 'Head', (0, 1.415, .095))
    G.pair('Shoulder', 'Spine2', (.055, 1.29, -.01)); G.pair('Arm', 'Shoulder', (.185, 1.275, -.03)); G.pair('ForeArm', 'Arm', (.405, .985, -.055)); G.pair('Hand', 'ForeArm', (.605, .715, -.01)); G.pair('UpLeg', 'Hips', (.085, .82, -.03)); G.pair('Leg', 'UpLeg', (.12, .455, .025)); G.pair('Foot', 'Leg', (.115, .085, -.055)); G.pair('ToeBase', 'Foot', (.13, .02, .075))
    G.chain('RagF', 'Hips', [(0, .83, .09), (0, .68, .125), (0, .50, .13)], .03, 1, 1.4, .012, None, (0, 0, 1)); G.chain('RagB', 'Hips', [(0, .84, -.125), (0, .68, -.16), (0, .47, -.17)], .03, 1, 1.4, .012, None, (0, 0, -1))
    for q in ('Left', 'Right'): G.cap(q + 'UpLeg', q + 'Leg', .07)
    C = Clay(k=.03)
    C.ell((0, .845, -.03), (.115, .095, .085), 'Hips', k=.03).ell((0, .955, -.02), (.085, .085, .062), 'Spine', k=.04).ell((0, 1.05, -.035), (.108, .10, .08), 'Spine1', k=.05).ell((0, 1.17, -.045), (.150, .145, .108), 'Spine2', k=.05).ell((0, 1.275, -.055), (.135, .075, .085), 'Spine2', k=.05)
    C.poly([(0, 1.29, -.03), (0, 1.345, .02), (0, 1.40, .06)], [.062, .046, .044], bone='Neck', k=.03)
    C.ell((0, 1.475, .075), (.078, .082, .098), 'Head', k=.02).ell((0, 1.445, .135), (.060, .050, .055), 'Head', k=.03).ell((0, 1.487, .150), (.066, .016, .030), 'Head', k=.018)                       # skull, face, brow
    i = len(C.o)
    C.cap((.036, 1.438, .152), (.062, 1.445, .095), .018, .015, 'Head', k=.015); C.ell((.030, 1.462, .172), (.021, .0165, .022), 'Head', 'socket', k=.010, o=CUT); C.ell((.0085, 1.432, .196), (.0055, .013, .012), 'Head', 'socket', k=.005, o=CUT)                                                        # cheek bone, eye hole, nose slit
    C.poly([(.070, 1.475, .055), (.105, 1.505, .022), (.128, 1.548, -.012)], [.017, .012, .003], bone='Head', part='ear', k=.012, sx=1.4, sz=.55, side=(0, .5, .8)); C.ell((.100, 1.498, .036), (.018, .022, .008), 'Head', 'ear', k=.006, o=CUT, R=rot(y=35, z=-40))
    C.cap((.02, 1.30, .012), (.165, 1.300, -.02), .013, .014, 'LeftShoulder', k=.018); C.ell((.105, 1.225, -.125), (.052, .075, .020), 'LeftShoulder', k=.022, R=rot(z=12, y=-18)); C.ell((.062, 1.195, .038), (.062, .045, .022), 'Spine2', k=.03)          # collar bone, shoulder blade, chest
    C.ell((.185, 1.272, -.032), (.044, .046, .044), 'LeftArm', k=.03); C.cap((.19, 1.26, -.032), (.400, .992, -.055), .037, .027, 'LeftArm', k=.02); C.ell((.275, 1.165, -.025), (.030, .070, .032), 'LeftArm', k=.02, R=rot(z=38)); C.ell((.405, .985, -.060), (.028, .030, .030), 'LeftForeArm', k=.01)
    C.cap((.408, .980, -.055), (.600, .722, -.012), .030, .0185, 'LeftForeArm', k=.012); C.ell((.455, .925, -.045), (.030, .072, .034), 'LeftForeArm', k=.018, R=rot(z=36)); H_ = hand_(C, G, 'Left', .150, .92, 26, 13, .062)
    C.ell((.082, .845, .035), (.030, .040, .024), 'Hips', k=.02); C.cap((.088, .815, -.03), (.120, .465, .020), .066, .038, 'LeftUpLeg', k=.035); C.ell((.105, .665, .018), (.044, .115, .042), 'LeftUpLeg', k=.025); C.ell((.120, .455, .035), (.034, .036, .032), 'LeftLeg', k=.010)
    C.cap((.120, .440, .015), (.115, .100, -.050), .036, .022, 'LeftLeg', k=.014); C.ell((.122, .335, -.028), (.032, .085, .034), 'LeftLeg', k=.02); C.cap((.115, .062, -.080), (.130, .032, .060), .030, .024, 'LeftFoot', k=.02); C.ell((.126, .050, -.01), (.032, .034, .060), 'LeftFoot', k=.02)
    for k, x in enumerate((.094, .121, .147, .170)): C.cap((.118 + (x - .13) * .7, .026, .062), (x + (x - .13) * .25, .017, .140 - .012 * abs(k - 1)), .0165, .0125, 'LeftToeBase', k=.008)
    C.mirror(i); sp = spline([(0, .86, -.105), (0, .97, -.082), (0, 1.07, -.112), (0, 1.18, -.150), (0, 1.28, -.128), (0, 1.35, -.045)], 15)
    for k, q in enumerate(sp): C.ell(q, (.013, .011, .016), 'Hips' if q[1] < .90 else 'Spine' if q[1] < .99 else 'Spine1' if q[1] < 1.10 else 'Spine2' if q[1] < 1.31 else 'Neck', k=.010)
    def bump(X):                                                            # ribs under thin skin, sinews
        y = X[:, 1]; a = np.abs(X[:, 0]); r = np.sin((y + .28 * a * np.sign(X[:, 2] + .045) - .06 * (X[:, 2])) * 2 * np.pi / .034); m = sm(1.00, 1.05, y) * sm(1.27, 1.22, y) * sm(.012, .035, a) * (a < .16); return .0050 * r * m + .0045 * (fbm(X * [1, .35, 1], 46, 3, 3) - .5) * 2 * (1 - m * .5)
    P = [clay(G, C, .0045, 6200, .020, 5, bump, focus=[(V(0, 1.46, .11), .13, 2.1)], dens=1.)]
    J = Clay('Jaw', 'jaw', .02); J.poly([(.062, 1.425, .085), (.046, 1.388, .135), (0, 1.374, .172)], [.014, .016, .017], k=.012).poly([(-.062, 1.425, .085), (-.046, 1.388, .135), (0, 1.374, .172)], [.014, .016, .017], k=.012).ell((0, 1.388, .115), (.044, .014, .050), k=.015); J.ell((0, 1.412, .130), (.036, .018, .050), part='mouth', k=.008, o=CUT); P.append(clay(G, J, .003, 500, dens=2.2, run=0))
    P += both(G, H_); R = np.random.RandomState(2)
    for sx in (1, -1):
        P.append(rigid(G, (lambda b: (b[0] * [.0100, .0072, .008] @ rot(z=-14 * sx).T + [sx * .030, 1.462, .1555], b[1]))(ico_(2)), 'Head', 'eye', 1.6, 180))
        for k in range(6):
            z = .185 - .017 * k; x = .008 + .0105 * k ** .82; l = .017 + .010 * (k in (1, 2)) + R.rand() * .004; P.append(rigid(G, tube([(sx * x, 1.414, z), (sx * x * 1.02, 1.414 - l, z + .003)], [.0042, .0005], 4), 'Head', 'tooth', 2)); z -= .010; P.append(rigid(G, tube([(sx * x * 1.02, 1.392, z), (sx * x, 1.392 + l * 1.05, z + .001)], [.0040, .0005], 4), 'Jaw', 'tooth', 2))
    for k, x in enumerate((.094, .121, .147, .170)): P += both(G, [('LeftToeBase', [(x + (x - .13) * .25, .021, .143 - .012 * abs(k - 1)), (x + (x - .13) * .3, .022, .160 - .012 * abs(k - 1)), (x + (x - .13) * .35, .012, .178 - .012 * abs(k - 1))], .0095)])
    for nm, s_, z0, r0 in (('RagF', 1, .085, 3), ('RagB', -1, -.118, 7)):
        r = np.random.RandomState(r0).rand(9); w = .075 if s_ > 0 else .095; P.append(cloth(G, [nm] * 2, 2, (7, 7), lambda u, t: V(s_ * (u - .5) * 2 * w * (1 + .16 * t) + 0, .855 - .175 * (t - (.40 * r[int(u * 6 + .5)] if t > 1.95 else 0)), z0 + s_ * (.022 * t - .055 * ((u - .5) * 2) ** 2 + .008 * math.sin(u * 13 + t))), 'rag', top='Hips'))
    q = Clay('Hips', 'rope', .005); q.ring((0, .862, -.018), (.112, .100), .009, .011, R=rot(x=4), r_=-1); P.append(clay(G, q, .0045, 220, run=0))
    A = Actor(G, sp=(38, 0, 0), nk=(-46, 0, 0), hip=(0, -.20, -.02)); st = dict(fl=(.07, 0, .10, 0, 22), fr=(.09, 0, -.12, 16, 30)); jw = lambda a, b=0, k=1: None
    def idle(t): sn = twitch(t, (.28, .03, 1), (.34, .03, 1), (.40, .03, 1)); return dict(st, hip=(.02 * S(t), -.21 + .010 * S(t, 2), -.02), hr=(12, 0, 0), sp=(40 + 3 * S(t, 2, .1), 8 * S(t, 1, .1), 3 * S(t)), nk=(-44 + 6 * S(t, 1, .3) - 9 * sn, 26 * S(t, 1, .08), 12 * S(t, 1, .3)), L=(.10, -.88 + .02 * S(t, 2), .30 + .05 * S(t, 1, .3)), R=(.16, -.70 + .05 * S(t, 1, .2), .48 + .05 * S(t, 1, .5)), lp=(.8, .1, -.8), rp=(.8, .1, -.8), lw=(14, 0), rw=(26 + 12 * S(t, 4, .2), -20), more=lambda p: p.rot('Jaw', x=9 + 5 * S(t, 2, .2) + 6 * sn))
    A.go('Idle', 3.6, idle); gallop(A, G, 'Run', .46, 1.15, .20, (-.20, 48, 9, .045), (.17, .055, .46, 1.05), sp=(16, 16), nk=-58, hx=-.16)
    def walk(t): a, b = stride(t + .25, .50, .09, .62), stride(t + .75, .50, .09, .62); return dict(hip=(.02 * S(t, 1, .25), -.21 + .012 * S(t, 2, .1), -.02), hr=(14, 7 * S(t), 3 * S(t, 1, .25)), sp=(42 + 3 * S(t, 2, .2), -10 * S(t), 0), nk=(-48, 5 * S(t), 5 * S(t, 1, .3)), L=(.14, -.84, .28 + .20 * S(t)), R=(.14, -.84, .28 - .20 * S(t)), lp=(.8, .1, -.8), rp=(.8, .1, -.8), fl=(.05, a[0], a[1], a[2], 14), fr=(.05, b[0], b[1], b[2], 14), more=lambda p: p.rot('Jaw', x=10))
    A.go('Walk', 1., walk); claw_clips(G, A, hunch=32, low=-.20, step=.45); G.swing(LOOPS, {'Run': 6., 'Walk': 1.2})
    def paint(s):
        X, N = s.X, s.N; y = X[:, 1]; n = fbm(X, 11, 1, 4)
        if s.part in ('skin', 'jaw'):
            p_skin(s, (44, 46, 44), (122, 122, 108), (186, 180, 156), (66, 50, 72), .75, 3, (104, 70, 66)); s.col = mix(s.col, c8(82, 50, 52), .45 * sm(.55, .7, fbm(X, 9, 21, 4))); d = np.minimum(np.linalg.norm(X - G.p('LeftHand') - V(.08, -.10, 0), axis=1), np.linalg.norm(X - G.p('RightHand') - V(-.08, -.10, 0), axis=1)); s.col = mix(s.col, c8(38, 26, 22), .85 * sm(.30, .06, d + .10 * (n - .5))); s.col = mix(s.col, c8(48, 38, 30), .7 * sm(.30, .02, y + .1 * (n - .5))); blood(s, .8 * sm(.10, .055, np.linalg.norm((X - [0, 1.39, .16]) / [1, .8, 1.2], axis=1) + .05 * (n - .5)) * (y < 1.425), 5, (62, 10, 10)); blood(s, .75 * sm(.60, .72, fbm(X * [1, .5, 1], 15, 44, 4)) * (X[:, 2] > 0) * sm(1.0, 1.15, y) * (y < 1.33), 6, (58, 12, 12)); so = np.maximum(s.is_('socket'), s.is_('mouth')); s.col = mix(s.col, c8(26, 10, 12), so * .92); s.col = mix(s.col, c8(150, 92, 84), s.is_('ear') * .3); s.hgt += .0010 * (strands(X, N * .2 + V(.2, -1, 0), 260, 4, .05, 8) - .5); e = V(.030, 1.462, .165); q = np.linalg.norm((np.stack([np.abs(X[:, 0]), y, X[:, 2]], 1) - e), axis=1); s.col = mix(s.col, c8(26, 14, 16), .7 * sm(.038, .018, q) * (s.part == 'skin')); glowat(s, sm(.024, .010, q) * .18, (190, 210, 70))
            if s.part == 'jaw': s.col = mix(s.col, c8(34, 8, 10), sm(.2, .6, N[:, 1]) * .8)
        elif s.part == 'eye': f = N[:, 2]; s.col = ramp(f, (.2, (60, 50, 20)), (.7, (170, 176, 70)), (1, (236, 240, 150))); glowat(s, sm(.3, .9, f), (206, 224, 90)); s.rough[:] = .2
        elif s.part == 'tooth': s.col = ramp(np.clip(s.st[:, 1] * 50, 0, 1), (0, (74, 44, 28)), (1, (196, 178, 130))); s.rough[:] = .4
        elif s.part == 'claw': p_horn(s, (14, 11, 11), (46, 37, 32), (104, 88, 70))
        elif s.part == 'rag': p_cloth(s, (24, 22, 22), (76, 70, 64), (124, 116, 104), 850, 3, 1.)
        elif s.part == 'rope': p_cloth(s, (44, 34, 22), (104, 82, 54), (150, 122, 84), 0, 3, .8); w = np.sin((np.arctan2(X[:, 0], X[:, 2]) * 16 + y * 260)); s.col *= (.7 + .3 * w)[:, None]; s.hgt = .0014 * w
    return save(G, P, paint, 'ghoul_m', 2048, 1024, out=out, dark=.30)
@creature
def wolf_dusk(out):
    """Dread Wolf: the wolf of the old world after too many nights here. Black, starved, scarred"""
    g = Glb(MODELS + '/wolf.glb'); J = [g.j['nodes'][i]['name'] for i in g.j['skins'][0]['joints']]; G = Rig.of('wolf', keep=[n for n in J if not n.startswith('Socket') and n != 'Motion'], arms=0, fps=30); G.plain = True; E_ = V(.0547, .7513, .6825)
    def shape(v, n):
        v = v.copy(); x, y, z = v.T; tr = (y > .34) & (np.abs(x) < .16); wa = np.exp(-((z + .08) / .15) ** 2) * tr; v[:, 1] += wa * .055 * sm(.60, .42, y); v[:, 0] *= 1 - .20 * wa * sm(.36, .55, y); hu = np.exp(-((z - .25) / .13) ** 2) * sm(.58, .68, y) * (np.abs(x) < .09); v[:, 1] += .035 * hu; sp = np.exp(-(x / .028) ** 2) * sm(.60, .64, y) * sm(.30, .1, z) * sm(-.42, -.3, z); v[:, 1] += .012 * sp
        rib = np.sin((z + .35 * (y - .5)) * 2 * np.pi / .042) * np.exp(-((z - .06) / .13) ** 2) * sm(.40, .46, y) * sm(.62, .56, y) * (np.abs(x) > .07) * (np.abs(x) < .16); v += n * (rib * .004)[:, None]; hd = (z > .56) & (y > .60); br = np.exp(-((np.abs(x) - .046) / .016) ** 2 - ((y - .772) / .012) ** 2 - ((z - .672) / .025) ** 2) * hd; v += n * (br * .010)[:, None]; e = np.exp(-((np.abs(x) - .052) / .010) ** 2 - ((y - .75) / .008) ** 2) * hd * (z > .65); v -= n * (e * .004)[:, None]; leg = (y < .36) & (y > .06); v[:, 0] -= np.sign(x) * leg * .004; return v
    P = [taken(G, 5400, shape=shape, focus=[(V(0, .72, .70), .17, 1.8)], step=.003)]; b = P[0]; R = np.random.RandomState(5); L = []; top = lambda z: np.interp(z, [-.42, -.2, .1, .22, .33, .41, .5], [.612, .634, .650, .695, .735, .745, .785])
    for k in range(230):
        if k < 105: a = R.uniform(-2.5, 2.5); z = R.uniform(.17, .50); p = (math.sin(a) * (.125 - (z - .22) * .1), top(z) - .13 + math.cos(a) * .130, z); d = (math.sin(a) * .7, math.cos(a) * .45 - .25, -1.0); l, w = R.uniform(.09, .15), R.uniform(.022, .036)
        elif k < 165: z = R.uniform(-.40, .22); p = (R.uniform(-.03, .03), top(z), z); d = (R.uniform(-.3, .3), .38, -1); l, w = R.uniform(.06, .12), R.uniform(.018, .028)
        elif k < 195: t = R.rand(); q = np.array([np.interp(t, [0, .25, .5, .75, 1], c) for c in ((0, 0, 0, 0, 0), (.644, .589, .497, .396, .304), (-.405, -.492, -.547, -.58, -.596))]); a = R.uniform(0, 6.28); u = V(math.cos(a), math.sin(a) * .4, math.sin(a)); p = q + u * .045; d = u * .5 + V(0, -.8, -.35); l, w = R.uniform(.08, .13), R.uniform(.02, .032)
        elif k < 215: s_ = R.choice([-1, 1]); y = R.uniform(.38, .50); p = (s_ * .105, y, .30 - (y - .45) * .3 + R.uniform(-.05, .02)); d = (s_ * .3, -.8, -.7); l, w = R.uniform(.06, .10), R.uniform(.018, .026)
        else: s_ = R.choice([-1, 1]); p = (s_ * R.uniform(.03, .10), R.uniform(.40, .44), R.uniform(-.02, .22)); d = (s_ * .15, -1, -.6); l, w = R.uniform(.06, .11), R.uniform(.018, .028)
        L.append((p, d, l, w))
    P.append(tufts(G, b, L, bend=.22)); fx = lambda a, b_, c, r, bn, q=0: P.extend(both(G, [], 'tooth')) or [P.append(rigid(G, tube([(m * a[0], a[1], a[2]), (m * b_[0], b_[1], b_[2]), (m * c[0], c[1], c[2])], [r, r * .8, r * .08], 5), bn, 'tooth', 2)) for m in (1, -1)]
    fx((.021, .690, .800), (.0235, .674, .805), (.022, .655, .800), .0056, 'Head'); fx((.028, .690, .770), (.030, .681, .772), (.029, .671, .770), .004, 'Head'); fx((.033, .689, .74), (.0345, .681, .741), (.034, .673, .74), .004, 'Head'); fx((.008, .690, .826), (.008, .683, .828), (.008, .676, .827), .003, 'Head')
    low = lambda a: (lambda p, t: p.rot('Neck1', x=a * .6).rot('Neck2', x=a * .5).rot('Head', x=-a * .9))
    for c in ('Idle', 'Walk', 'Run', 'Death', 'Impact', 'Stunned', 'Punch', 'Slash', 'Stab', 'Smash', 'Block', 'Dodge', 'Lunge'): G.take(c, fn=low({'Idle': 16, 'Walk': 16, 'Run': 8}.get(c, 0)), fps=20 if c in ('Idle', 'Block', 'Stunned') else 30)
    lay = lambda X: nrm(np.stack([X[:, 0] * 1.5, -.45 - 1.6 * sm(.46, .34, X[:, 1]) + 0 * X[:, 0], -1.0 * sm(.05, .4, X[:, 1])], 1) + np.where((X[:, 2] > .60)[:, None], V(0, .15, -.6), 0))
    def paint(s):
        X, N = s.X, s.N; y, z, ax = X[:, 1], X[:, 2], np.abs(X[:, 0]); n = fbm(X, 7, 3, 4)
        if s.part in ('body', 'tuft'):
            lum = grey(s.src) if s.part == 'body' else None; p_fur(s, lay(X), (5, 6, 9), (30, 32, 39), (104, 108, 118), 4, 300, .035, .8, .7); s.col = mix(s.col, s.col * .45 + c8(20, 16, 14), .7 * sm(.42, .62, fbm(X, 13, 8, 3)) * sm(.65, .4, y)); s.col = mix(s.col, c8(118, 116, 118), .30 * sm(.25, .8, -N[:, 1]) * (y > .36) + .22 * sm(.50, .62, n) * sm(.6, .7, y))
            if s.part == 'body':
                mz = (z > .60); s.col *= np.where(mz, np.clip(lum * .9 + .45, .5, 1.25), 1)[:, None]; dk = sm(.16, .08, lum) * (z > .60); s.col = mix(s.col, c8(10, 9, 10), dk); s.rough = np.where(dk > .5, .35, s.rough); bare = sm(.58, .68, fbm(X, 6.5, 17, 3)) * sm(.30, .45, y) * (z < .5); k = Skin('s', X, N); p_skin(k, (46, 38, 40), (92, 78, 78), (130, 112, 108), (60, 36, 44), .4, 5); s.col = mix(s.col, k.col, bare * .75); s.hgt *= (1 - .8 * bare)
                for a, b_, w in (((.055, .775, .700), (.030, .700, .775), .0028), ((.145, .60, .33), (.10, .47, .22), .004), ((.13, .56, .37), (.09, .44, .26), .0035), ((.11, .62, -.05), (.12, .50, -.16), .004), ((-.13, .55, -.24), (-.10, .40, -.20), .004), ((-.048, .79, .665), (-.060, .70, .72), .0025)):
                    a, b_ = np.array(a), np.array(b_); d = b_ - a; t = np.clip((X - a) @ d / (d @ d), 0, 1); q = np.linalg.norm(X - a - t[:, None] * d, axis=1) * (1 + .0 * t); q = np.where((X[:, 0] * a[0] > 0), np.linalg.norm((X - a - t[:, None] * d) * [.35, 1, 1], axis=1), 9); m = sm(w * 1.6, w * .7, q + .0015 * (fbm(X, 90, 3, 2) - .5)); s.col = mix(s.col, c8(188, 160, 154), m * .85); s.hgt -= .002 * m
                e = np.linalg.norm((np.stack([ax, y, z], 1) - E_) / [1.6, 1, 1.4], axis=1); s.col = mix(s.col, c8(14, 4, 5), sm(.020, .011, e)); m = sm(.0085, .0060, e); s.col = mix(s.col, c8(255, 54, 20), m); glowat(s, m * (1 - .6 * sm(.0028, .0016, np.abs(z - E_[2] - .0005) + .4 * np.abs(y - E_[1]))), (255, 50, 18)); glowat(s, .14 * sm(.024, .008, e), (255, 40, 16)); lip = sm(.006, .002, np.abs(y - .688)) * (z > .69) * (z < .82); s.col = mix(s.col, c8(60, 16, 18), lip * .8); s.col = mix(s.col, c8(26, 24, 26), .6 * sm(.12, .03, y))
        elif s.part == 'tooth': s.col = ramp(np.clip(s.st[:, 1] * 40, 0, 1), (0, (92, 64, 40)), (1, (214, 200, 160))); s.rough[:] = .35
    return save(G, P, paint, 'wolf_dusk', 1024, 1024, out=out, dark=.30)
@creature
def bat_dusk(out):
    """Blood Bat, nearly two metres on the wing. The server walks it over the ground; its body hangs 1.35 m above that"""
    G = Rig(); B = G.bone; Y = 1.36; B('Root', None, (0, 0, 0)); B('Body', 'Root', (0, Y, 0)); B('Chest', 'Body', (0, Y, .04)); B('Neck', 'Chest', (0, Y + .02, .13)); B('Head', 'Neck', (0, Y + .045, .185)); B('Jaw', 'Head', (0, Y + .030, .205)); B('Tail', 'Body', (0, Y - .01, -.13))
    SH, EL, WR = (.075, Y + .035, .05), (.30, Y + .12, -.04), (.50, Y + .10, .13); FT = [((.72, Y + .10, .135), (.94, Y + .05, .03)), ((.68, Y + .09, -.03), (.86, Y + .02, -.23)), ((.555, Y + .08, -.09), (.63, Y + .0, -.36)), ((.44, Y + .07, -.08), (.40, Y - .01, -.38))]
    P2 = lambda n, p, q: (B(n + '.L', p + '.L' if p + '.L' in G.ix else p, q), B(n + '.R', p + '.R' if p + '.R' in G.ix else p, np.array(q) * MIR)); P2('WArm', 'Chest', SH); P2('WFore', 'WArm', EL); P2('Leg', 'Body', (.045, Y - .02, -.12))
    for k, (m, t) in enumerate(FT): P2(f'F{k + 1}a', 'WFore', WR); P2(f'F{k + 1}b', f'F{k + 1}a', m)
    C = Clay('Body', k=.03); C.ell((0, Y - .005, -.05), (.070, .066, .115), 'Body').ell((0, Y - .005, .055), (.092, .088, .100), 'Chest', k=.04).ell((0, Y - .030, .06), (.066, .070, .080), 'Chest').cap((0, Y + .01, .10), (0, Y + .035, .17), .062, .052, 'Neck').ell((0, Y + .058, .205), (.060, .055, .062), 'Head').ell((0, Y + .042, .252), (.034, .026, .034), 'Head', k=.02).ell((0, Y + .058, .277), (.017, .021, .010), 'Head', 'nose', k=.008); i = len(C.o)
    C.ell((.030, Y + .072, .248), (.014, .012, .016), 'Head', 'socket', k=.006, o=CUT); C.ell((.0075, Y + .053, .285), (.0045, .007, .006), 'Head', 'socket', k=.003, o=CUT); C.cap((.016, Y + .088, .245), (.040, Y + .084, .222), .010, .009, 'Head', k=.010); C.poly([(.032, Y + .095, .195), (.052, Y + .150, .185), (.070, Y + .205, .170)], [.026, .027, .004], bone='Head', part='ear', k=.012, sx=1., sz=.36, side=(.8, .2, .5)); C.poly([(.036, Y + .100, .207), (.054, Y + .150, .199), (.067, Y + .190, .185)], [.017, .018, .003], bone='Head', part='earin', k=.004, sx=1., sz=.30, side=(.8, .2, .5), o=CUT)
    C.ell((.07, Y + .025, .05), (.040, .034, .045), 'WArm.L', k=.03); C.cap(SH, EL, .026, .015, 'WArm.L', k=.02); C.ell((.13, Y + .055, .03), (.05, .022, .024), 'WArm.L', k=.02, R=rot(z=20, y=18)); C.cap(EL, WR, .0155, .011, 'WFore.L', k=.012); C.ell((.36, Y + .115, .012), (.050, .015, .016), 'WFore.L', k=.012, R=rot(y=-40)); C.cap((.045, Y - .02, -.12), (.070, Y - .045, -.19), .020, .010, 'Leg.L', k=.02); C.cap((.070, Y - .045, -.19), (.075, Y - .050, -.225), .010, .009, 'Leg.L', k=.01); C.mirror(i); C.ell((0, Y + .028, .245), (.026, .010, .036), 'Head', 'mouth', k=.006, o=CUT)
    P = [clay(G, C, .0032, 3400, .014, 5, lambda X: .004 * (fbm(X * [1, 1, .5], 90, 3, 2) - .5), focus=[(V(0, Y + .07, .22), .11, 2.0)], part='body')]
    J = Clay('Jaw', 'jaw', .01); J.ell((0, Y + .018, .235), (.030, .010, .036)); J.ell((0, Y + .030, .240), (.022, .010, .030), part='mouth', k=.004, o=CUT); P.append(clay(G, J, .0022, 260, dens=2, run=0))
    for m in (1, -1):
        P.append(rigid(G, (ico_(1)[0] * [.0085, .0065, .008] + [m * .030, Y + .072, .2430], ico_(1)[1]), 'Head', 'eye', 1.6, 180))
        for x, z, l, r in ((.010, .268, .026, .0036), (.017, .256, .012, .0024), (.021, .243, .010, .0024)): P.append(rigid(G, tube([(m * x, Y + .034, z), (m * x * 1.05, Y + .034 - l * .6, z + .002), (m * x, Y + .034 - l, z - .001)], [r, r * .8, .0004], 4), 'Head', 'tooth', 2))
        P.append(rigid(G, tube([(m * .012, Y + .022, .262), (m * .012, Y + .038, .265)], [.0028, .0004], 4), 'Jaw', 'tooth', 2)); W_ = '.L' if m > 0 else '.R'
        for k, x in enumerate((-.012, 0, .012)): P.append(rigid(G, tube([(m * (.075 + x), Y - .050, -.225), (m * (.077 + x * 1.5), Y - .055, -.250), (m * (.077 + x * 1.6), Y - .072, -.262)], [.006, .005, .0006], 4), 'Leg' + W_, 'claw'))
        P.append(rigid(G, tube([np.array(WR) * [m, 1, 1], np.array(WR) * [m, 1, 1] + [m * .004, .028, .030], np.array(WR) * [m, 1, 1] + [m * .006, .022, .058]], [.009, .007, .0006], 5), 'WFore' + W_, 'claw'))
        for k, (a, b) in enumerate(FT):
            a, b, w = np.array(a) * [m, 1, 1], np.array(b) * [m, 1, 1], np.array(WR) * [m, 1, 1]; P.append(rigid(G, tube([w, (w + a) / 2 + [0, .008, 0], a], [.0095, .007, .0075], 5), f'F{k + 1}a' + W_, 'finger')); P.append(rigid(G, tube([a, (a + b) / 2 + [0, .004, 0], b], [.0075, .005, .0012], 5), f'F{k + 1}b' + W_, 'finger'))
        def line(Q):
            def f(u): q = u * 2; a = min(int(q), 1); r = q - a; X = np.array(Q[a][0]) * (1 - r) + np.array(Q[a + 1][0]) * r; b0 = Q[a + 1][1]; W = np.zeros(len(G.names)); bl = (max(0, r - .75) * 2 if a == 0 else max(0, .25 - r) * 2); o = Q[2][1] if a == 0 else Q[1][1]; W[G.ix[b0 + W_ if b0 + W_ in G.ix else b0]] += 1 - bl; W[G.ix[o + W_ if o + W_ in G.ix else o]] += bl; return X, W
            return f
        E_ = [line([(WR, 'WFore'), (a, f'F{k + 1}a'), (b, f'F{k + 1}b')]) for k, (a, b) in enumerate(FT)]; HP = V(.055, Y - .03, -.16); inner = line([(EL, 'WArm'), (V(.24, Y + .035, -.13), 'WArm'), (V(.19, Y - .02, -.26), 'Body')]); body = line([(V(.075, Y + .035, .03), 'Chest'), (V(.070, Y + .01, -.06), 'Body'), (HP, 'Body')]); front = (line([(WR, 'WFore'), ((np.array(WR) + EL) / 2, 'WFore'), (EL, 'WArm')]), line([(WR, 'WFore'), (V(.29, Y + .065, .10), 'WFore'), (V(.075, Y + .05, .09), 'WArm')]))
        for A_, B_, nu, nv, sag, sc in ((E_[0], E_[1], 7, 5, -.02, .22), (E_[1], E_[2], 7, 5, -.025, .24), (E_[2], E_[3], 7, 4, -.025, .26), (E_[3], inner, 7, 5, -.02, .16), (inner, body, 6, 4, -.012, .10), (front[0], front[1], 5, 3, -.008, .0)):
            X = np.zeros((nu, nv, 3)); W = []
            for r in range(nu):
                for c in range(nv):
                    u, t = r / (nu - 1), c / (nv - 1); x1, w1 = A_(u); x2, w2 = B_(u); e = 4 * t * (1 - t); x = x1 * (1 - t) + x2 * t; x0 = A_(0)[0] * (1 - t) + B_(0)[0] * t; x = x + (x0 - x) * sc * e * u ** 2.2; x[1] += sag * e * math.sin(math.pi * min(u, .8)); X[r, c] = x * [m, 1, 1]; W.append(w1 * (1 - t) + w2 * t)
            q = sheet(X); up = facen(q[0], q[1])[:, 1].sum() > 0; P.append(Piece(q[0], q[1] if up else q[1][:, ::-1], np.array(W), 'wing', st=q[2], back=True, crease=85, dens=.8))
    R = np.random.RandomState(4); b = P[0]; L = []
    for k in range(90): a = R.uniform(0, 6.28); z = R.uniform(-.10, .15); r = np.interp(z, [-.12, .05, .16], [.066, .090, .058]); L.append(((math.sin(a) * r, Y + math.cos(a) * r, z), (math.sin(a) * .5, math.cos(a) * .5, -1), R.uniform(.035, .065), R.uniform(.012, .020)))
    P.append(tufts(G, b, L, bend=.15))
    def fly(p, t, k=1., pitch=0, y=0, z=0, amp=48, mid=8, head=0, jaw=6, fold=0., roll=0, yaw=0, turn=0, leg=0, bob=.075, x=0, wing=None):
        """k flaps per clip; fold 0 spread .. 1 wrapped round the body"""
        c = lambda o: math.cos(2 * math.pi * (t * k + o)); p.move('Body', x, y - bob * c(.02), z); p.turn('Body', rot(pitch, yaw, roll)); p.rot('Neck', x=-pitch * .35 + head * .5, y=turn * .4); p.rot('Head', x=-pitch * .45 + head * .5, y=turn * .6); p.rot('Jaw', x=jaw)
        for m, s_ in ((1, '.L'), (-1, '.R')):
            a, b_, f = (mid + amp * c(0), amp * .55 * c(-.10) + 4, amp * .50 * c(-.20)) if wing is None else wing; up = max(0, math.sin(2 * math.pi * (t * k - .0))) if wing is None else 0; cl = .0 + .30 * up * (1 - fold) + fold
            p.rot('WArm' + s_, z=m * (a - 10 * fold), y=m * (38 * cl), x=-12 * c(.25) * (1 - fold)); p.rot('WFore' + s_, z=m * b_, y=-m * (74 * cl))
            for q in range(4): p.rot(f'F{q + 1}a' + s_, z=m * f, y=m * (20 + 26 * q * .55) * cl * 1.5); p.rot(f'F{q + 1}b' + s_, z=m * f * .8)
            p.rot('Leg' + s_, x=20 * S(t, 1, .2) * .5 + leg)
    ky = lambda t, *K: float(keys(t, *K)); clip = lambda n, s, f, fps=24: G.clip(n, s, f, fps)
    clip('Idle', 2., lambda p, t: fly(p, t, 4, -46 + 4 * S(t), .02 * S(t), .02 * S(t, 1, .2), 46, 10, 6 * S(t, 1, .3), 7 + 4 * S(t, 2), turn=16 * S(t, 1, .1), roll=4 * S(t, 1, .2), leg=30), 30)
    clip('Run', .36, lambda p, t: fly(p, t, 1, 4, 0, 0, 58, 6, 0, 5, leg=-10), 34); clip('Walk', .6, lambda p, t: fly(p, t, 1, -18, 0, 0, 50, 8, 0, 6, leg=10), 30)
    clip('Slash', 1.4, lambda p, t: fly(p, t, 3, ky(t, (0, -46), (.12, -62), (.24, 26), (.40, 10), (.7, -52), (1, -46)), ky(t, (0, 0), (.12, .14), (.25, -.36), (.4, -.30), (.75, .06), (1, 0)), ky(t, (0, 0), (.12, -.16), (.25, .48), (.4, .40), (.75, -.05), (1, 0)), 48, 10, ky(t, (0, 0), (.12, 18), (.24, -26), (.4, 10), (1, 0)), ky(t, (0, 7), (.10, 30), (.21, 46), (.26, 4), (.36, 8), (1, 7)), leg=30), 30)
    clip('Stab', 1.1, lambda p, t: fly(p, t, 3, ky(t, (0, -20), (.07, 16), (.25, 6), (.6, -50), (1, -20)), ky(t, (0, -.06), (.07, -.24), (.25, -.2), (.6, .02), (1, -.06)), ky(t, (0, .10), (.07, .40), (.25, .32), (.6, -.05), (1, .10)), 46, 10, 0, ky(t, (0, 40), (.08, 4), (.5, 16), (1, 40)), leg=30), 30)
    clip('Punch', 1.4, lambda p, t: fly(p, t, 4, ky(t, (0, -46), (.32, -66), (.50, 24), (.62, 8), (.85, -50), (1, -46)), ky(t, (0, 0), (.32, .22), (.50, -.38), (.62, -.30), (.88, .05), (1, 0)), ky(t, (0, 0), (.32, -.22), (.50, .48), (.62, .40), (.88, -.05), (1, 0)), 48, 10, ky(t, (0, 0), (.32, 20), (.48, -26), (.62, 8), (1, 0)), ky(t, (0, 7), (.28, 26), (.46, 46), (.51, 4), (.6, 8), (1, 7)), leg=30), 30)
    clip('Smash', 1.3, lambda p, t: fly(p, t, 2, ky(t, (0, -46), (.25, -74), (.40, -6), (.6, -20), (1, -46)), ky(t, (0, 0), (.25, .28), (.4, -.30), (.6, -.24), (1, 0)), ky(t, (0, 0), (.25, -.12), (.4, .34), (.6, .28), (1, 0)), 62, 6, 0, ky(t, (0, 7), (.25, 40), (.42, 42), (.6, 8), (1, 7)), leg=ky(t, (0, 30), (.4, 110), (.6, 90), (1, 30))), 30)
    clip('Lunge', 1.5, lambda p, t: fly(p, t, 4 if t < 0 else 4, ky(t, (0, -46), (.26, -72), (.36, 8), (.52, 22), (.64, -10), (.8, -56), (1, -46)), ky(t, (0, 0), (.26, .20), (.38, -.10), (.52, -.34), (.66, -.16), (1, 0)), ky(t, (0, 0), (.26, -.20), (.45, .20), (.55, .32), (.7, .1), (1, 0)), ky(t, (0, 48), (.3, 54), (.36, 20), (.55, 20), (.62, 50), (1, 48)), ky(t, (0, 10), (.34, 16), (.40, 24), (.56, 20), (.66, 10), (1, 10)), 0, ky(t, (0, 7), (.22, 36), (.40, 46), (.52, 44), (.57, 3), (.7, 10), (1, 7)), leg=20), 30)
    clip('Block', .6, lambda p, t: fly(p, t, 0, ky(t, (0, -46), (.4, -64), (1, -62)), ky(t, (0, 0), (.4, .05), (1, 0)), ky(t, (0, 0), (.4, -.1), (1, -.1)), wing=(ky(t, (0, 40), (.4, -10), (1, -12)), ky(t, (0, 20), (.4, -46), (1, -48)), ky(t, (0, 10), (.4, -30), (1, -32))), jaw=20, leg=30))
    clip('Dodge', .8, lambda p, t: fly(p, t, 2, -10, .22 * math.sin(math.pi * t), 0, 30, 30, 0, 14, .35 * math.sin(math.pi * t), roll=-360 * ease(t), leg=0), 30)
    clip('Impact', .7, lambda p, t: fly(p, t, 2, ky(t, (0, -46), (.25, -96), (.6, -30), (1, -46)), ky(t, (0, 0), (.25, .06), (.6, -.14), (1, 0)), ky(t, (0, 0), (.3, -.32), (1, 0)), 50, 20, ky(t, (0, 0), (.2, -40), (1, 0)), ky(t, (0, 7), (.2, 44), (1, 7)), roll=ky(t, (0, 0), (.3, 26), (.65, -14), (1, 0)), leg=40), 30)
    clip('Stunned', 2.4, lambda p, t: fly(p, t, 6, -58 + 8 * S(t, 1, .2), -.38 + .05 * S(t, 2), .05 * S(t, 1, .3), 34, 18, 34 + 10 * S(t, 1, .4), 20, roll=16 * S(t), turn=20 * S(t, 1, .3), leg=40, x=.06 * S(t)), 24); clip('CastTarget', 1.1, lambda p, t: fly(p, t, 3, ky(t, (0, -46), (.35, -76), (.55, -20), (1, -46)), ky(t, (0, 0), (.35, .12), (1, 0)), 0, 46, 10, 0, ky(t, (0, 7), (.35, 30), (.5, 50), (.8, 44), (1, 7)), leg=30), 30)
    def death(p, t):
        f = ky(t, (0, 0), (.12, -.10), (.46, 1), (1, 1)); f = max(0, f) ** 1.7 + min(0, f); b_ = .07 * math.sin(math.pi * np.clip((t - .46) / .14, 0, 1)); w = 1 - ease((t - .10) / .25); fl_ = math.cos(2 * math.pi * t * 9) * 40 * w; fly(p, 0, 0, ky(t, (0, -46), (.12, -90), (.30, 40), (.46, 172), (1, 180)), .08 * (t < .2) * 0 - 1.265 * f + b_, .10 * t, roll=ky(t, (0, 0), (.3, 50), (.46, 6), (1, 4)), yaw=ky(t, (0, 0), (.46, 60), (1, 62)), wing=(ky(t, (0, 10), (.3, 50), (.46, 24), (.56, -4), (1, -7)) + fl_, ky(t, (0, 0), (.3, 30), (.46, 10), (.58, -10), (1, -12)), ky(t, (0, 0), (.3, 26), (.46, 12), (.6, -4), (1, -5))), fold=ky(t, (0, 0), (.3, .55), (.5, .15), (1, .22)), jaw=ky(t, (0, 7), (.1, 46), (.5, 24), (1, 20)), leg=60, bob=0, head=ky(t, (0, 0), (.4, 30), (.55, -46), (1, -40)), turn=ky(t, (0, 0), (.6, 30), (1, 34)))
    clip('Death', 1.9, death, 30); ontop(G, P, list(G.clips), 'Body', down=('Death',))
    def paint(s):
        X, N = s.X, s.N; y, z = X[:, 1] - Y, X[:, 2]; n = fbm(X, 20, 3, 4)
        if s.part in ('body', 'tuft', 'jaw'):
            p_fur(s, np.stack([X[:, 0] * 2, y * 2 - .2, np.full(s.n, -1.)], 1), (14, 8, 9), (58, 34, 32), (138, 92, 74), 4, 520, .022, .7, .8)
            if s.part != 'tuft':
                k = Skin('s', X, N); k.cv, k.cc = s.cv, s.cc; p_skin(k, (34, 18, 20), (92, 58, 56), (146, 106, 96), (110, 24, 30), .7, 5); w = np.clip(sm(.065, .10, np.abs(X[:, 0])) * (z < .16) + sm(.225, .245, z) + s.is_('ear') + s.is_('earin') + sm(-.135, -.155, z) + (s.part == 'jaw'), 0, 1); s.col = mix(s.col, k.col, w); s.hgt = s.hgt * (1 - w) + k.hgt * w; s.col = mix(s.col, c8(150, 66, 62), s.is_('earin') * .75); s.col = mix(s.col, c8(66, 32, 34), s.is_('nose') * .6); s.col = mix(s.col, c8(28, 6, 8), .9 * np.maximum(s.is_('mouth'), s.is_('socket'))); e = np.linalg.norm(np.stack([np.abs(X[:, 0]) - .030, y - .072, z - .248], 1), axis=1); s.col = mix(s.col, c8(20, 8, 10), .8 * sm(.022, .012, e)); glowat(s, .22 * sm(.020, .009, e), (255, 40, 20)); blood(s, .8 * sm(.045, .02, np.linalg.norm(X - V(0, Y + .02, .255), axis=1) + .02 * (n - .5)), 3)
        elif s.part == 'wing': v = ridge(X, 16, 5, .030, 3, .02); v2 = ridge(X, 38, 8, .05, 2); t = np.clip(n * .9 + .25 * (np.abs(X[:, 0]) - .3), 0, 1); s.col = ramp(t, (0, (22, 11, 14)), (.5, (58, 25, 27)), (1, (104, 48, 42))); s.col = mix(s.col, c8(30, 8, 12), np.maximum(v * .8, v2 * .35)); glowat(s, (.02 + .07 * v) * sm(.1, .3, np.abs(X[:, 0])), (200, 26, 20)); s.hgt = v * .0016 + (fbm(X, 120, 3, 3) - .5) * .0014; s.rough[:] = .6
        elif s.part == 'finger': p_skin(s, (24, 13, 14), (70, 42, 38), (120, 82, 70), seed=4); s.rough[:] = .5
        elif s.part == 'eye': f = N[:, 2]; s.col = ramp(f, (.1, (120, 10, 6)), (.9, (255, 80, 30))); glowat(s, sm(-.1, .7, f), (255, 56, 22)); s.rough[:] = .2
        elif s.part == 'tooth': s.col[:] = c8(222, 212, 184); s.rough[:] = .3
        elif s.part == 'claw': p_horn(s)
    return save(G, P, paint, 'bat_dusk', 1024, 1024, out=out, dark=.36)
def werewolf(out, name='werewolf_m', old=False, grow=1.):
    """a man once: wolf's head, mane, legs of a beast, what is left of his trousers"""
    G = Rig(); B = G.bone; B('Root', None, (0, 0, 0)); B('Hips', 'Root', (0, 1.10, -.02)); B('Spine', 'Hips', (0, 1.22, -.02)); B('Spine1', 'Spine', (0, 1.38, -.02)); B('Spine2', 'Spine1', (0, 1.56, -.03)); B('Neck', 'Spine2', (0, 1.80, .03)); B('Head', 'Neck', (0, 1.93, .12)); B('Jaw', 'Head', (0, 1.915, .165))
    G.pair('Shoulder', 'Spine2', (.08, 1.75, .0)); G.pair('Arm', 'Shoulder', (.27, 1.73, -.03)); G.pair('ForeArm', 'Arm', (.525, 1.42, -.06)); G.pair('Hand', 'ForeArm', (.745, 1.10, .0)); G.pair('UpLeg', 'Hips', (.115, 1.07, -.02)); G.pair('Leg', 'UpLeg', (.165, .70, .13)); G.pair('Foot', 'Leg', (.155, .36, -.17)); G.pair('ToeBase', 'Foot', (.165, .055, .0))
    G.chain('Tail', 'Hips', [(0, 1.12, -.15), (0, 1.02, -.27), (0, .86, -.34), (0, .68, -.36)], .10, .6, .9, .02, [])
    if old:
        for i, x in enumerate((-.17, .0, .17)): G.chain(f'Ck{i}_', 'Spine2', [(x, 1.74, -.20), (x * 1.3, 1.42, -.28), (x * 1.45, 1.05, -.33), (x * 1.5, .66, -.36)], .02, 1, 1., .02, None, (0, 0, -1)); i and G.tie(f'Ck{i-1}_', f'Ck{i}_')
        G.cap('Spine1', 'Hips', .13); [G.cap(q + 'UpLeg', q + 'Leg', .11) for q in ('Left', 'Right')]
    C = Clay(k=.05); C.ell((0, 1.11, -.02), (.155, .125, .125), 'Hips').ell((0, 1.27, -.01), (.138, .13, .108), 'Spine').ell((0, 1.42, -.01), (.175, .14, .135), 'Spine1').ell((0, 1.60, -.02), (.235, .175, .170), 'Spine2', k=.07).ell((0, 1.72, -.08), (.215, .115, .135), 'Spine2', k=.06); C.poly([(0, 1.72, -.03), (0, 1.84, .04), (0, 1.94, .10)], [.135, .115, .095], bone='Neck')
    C.ell((0, 1.985, .130), (.088, .080, .105), 'Head', k=.03).cap((0, 1.968, .19), (0, 1.940, .345), .060, .036, 'Head', k=.035, sx=1.02, sz=.95).ell((0, 1.958, .368), (.021, .017, .020), 'Head', 'nose', k=.010); i = len(C.o)
    C.cap((.020, 2.012, .205), (.060, 2.028, .165), .016, .016, 'Head', k=.018); C.ell((.044, 1.995, .207), (.019, .012, .020), 'Head', 'socket', k=.008, o=CUT); C.ell((.062, 1.945, .150), (.036, .036, .055), 'Head', k=.03); C.ell((.0095, 1.955, .386), (.006, .005, .008), 'Head', 'socket', k=.003, o=CUT)
    C.poly([(.055, 2.045, .10), (.078, 2.115, .075), (.092, 2.185, .055)], [.032, .026, .003], bone='Head', part='ear', k=.018, sx=1, sz=.42, side=(.9, .1, .3)); C.poly([(.059, 2.050, .118), (.080, 2.112, .093), (.090, 2.160, .072)], [.019, .016, .002], bone='Head', part='earin', k=.004, sx=1, sz=.36, side=(.9, .1, .3), o=CUT)
    C.ell((.105, 1.655, .085), (.115, .085, .062), 'Spine2', k=.03); C.ell((.045, 1.36, .092), (.040, .090, .026), 'Spine1', k=.02); C.ell((.13, 1.62, -.14), (.085, .12, .045), 'LeftShoulder', k=.04, R=rot(z=10)); C.cap((.05, 1.80, -.03), (.23, 1.755, -.04), .070, .070, 'LeftShoulder')
    C.ell((.285, 1.725, -.03), (.098, .100, .098), 'LeftArm', k=.05); C.cap((.29, 1.70, -.03), (.52, 1.425, -.06), .080, .053, 'LeftArm', k=.03); C.ell((.40, 1.585, -.012), (.060, .100, .058), 'LeftArm', k=.03, R=rot(z=39)); C.cap((.525, 1.42, -.06), (.74, 1.105, -.002), .058, .034, 'LeftForeArm', k=.02); C.ell((.585, 1.335, -.045), (.062, .105, .062), 'LeftForeArm', k=.03, R=rot(z=34)); H_ = hand_(C, G, 'Left', .205, 1.12, 24, 13, .085)
    C.cap((.120, 1.05, -.02), (.165, .71, .115), .128, .070, 'LeftUpLeg', k=.06); C.ell((.145, .90, .06), (.080, .150, .080), 'LeftUpLeg', k=.03); C.cap((.165, .70, .115), (.155, .37, -.155), .066, .034, 'LeftLeg', k=.03); C.ell((.165, .58, -.01), (.050, .115, .065), 'LeftLeg', k=.03, R=rot(x=38)); C.cap((.155, .36, -.165), (.165, .075, -.01), .036, .034, 'LeftFoot', k=.02); C.ell((.165, .060, .035), (.062, .042, .075), 'LeftToeBase', k=.025)
    for x in (.118, .150, .182, .212): C.cap((.165 + (x - .165) * .7, .040, .06), (x, .026, .125 - 4 * (x - .165) ** 2), .024, .019, 'LeftToeBase', k=.010)
    C.mirror(i); C.poly([(0, 1.12, -.13), (0, 1.02, -.27), (0, .86, -.34), (0, .70, -.36)], [.030, .038, .040, .012], bone='Tail1', k=.03); C.o[-3]['b'] = 'Tail0'; C.o[-1]['b'] = 'Tail2'; C.ell((0, 1.930, .27), (.040, .018, .110), 'Head', 'mouth', k=.006, o=CUT)
    fur = lambda X: .010 * (strands(X, V(0, -1, -.35) + 0 * X, 60, 3, .10, 8) - .5) * sm(.0, .03, np.linalg.norm((X - V(0, 1.96, .33)) / [1, 1, 1.2], axis=1) - .10)
    P = [clay(G, C, .0062, 6400, .032, 6, fur, focus=[(V(0, 1.99, .20), .20, 1.9)], part='body')]
    J = Clay('Jaw', 'jaw', .015); J.cap((.0, 1.912, .175), (0, 1.900, .325), .040, .021, sx=1, sz=.6, side=(1, 0, 0)); J.ell((0, 1.925, .25), (.026, .016, .10), part='mouth', k=.005, o=CUT); P.append(clay(G, J, .0035, 420, dens=1.7, run=0)); P.append(rigid(G, tube([(0, 1.905, .19), (0, 1.915, .25), (0, 1.914, .315)], [.019, .019, .006], 6, .35, (1, 0, 0)), 'Jaw', 'tongue', 1.4)); P += both(G, H_)
    for k, x in enumerate((.118, .150, .182, .212)): z = .125 - 4 * (x - .165) ** 2; P += both(G, [('LeftToeBase', [(x, .032, z + .008), (x * 1.01, .036, z + .035), (x * 1.02, .010, z + .062)], .014)])
    for m in (1, -1):
        P.append(rigid(G, (ico_(2)[0] * [.0115, .0095, .010] + [m * .043, 1.993, .199], ico_(2)[1]), 'Head', 'eye', 1.6, 180)); jx = lambda z: np.interp(z, [.18, .26, .34], [.046, .036, .022])
        for z, l, r in ((.345, .040, .0066), (.318, .017, .004), (.300, .015, .004), (.280, .017, .0045), (.258, .019, .005), (.236, .018, .005)): x = m * jx(z); P.append(rigid(G, tube([(x, 1.934, z), (x * 1.06, 1.934 - l * .55, z + .003), (x * 1.02, 1.934 - l, z - .002)], [r, r * .8, r * .1], 5), 'Head', 'tooth', 1.8)); l *= .85; P.append(rigid(G, tube([(x * .93, 1.910, z - .012), (x * .97, 1.910 + l, z - .010)], [r * .9, r * .1], 5), 'Jaw', 'tooth', 1.8))
    T = Clay(part='pants', k=.05); T.ell((0, 1.10, -.02), (.168, .110, .138), 'Hips'); i = len(T.o); T.cap((.120, 1.05, -.02), (.165, .71, .115), .134, .086, 'LeftUpLeg', k=.06); T.ell((.145, .90, .06), (.086, .156, .088), 'LeftUpLeg', k=.03); T.mirror(i); T.shell(.004); T.plane((0, 1.175, 0), (0, 1, 0)); T.noise(.004, 16, 3); N0 = np.random.RandomState(3)
    for sx in (1, -1):
        for k in range(9): a = k * .7; T.cone((sx * .165 + .115 * math.cos(a), .655 + .02 * (sx > 0), .10 + .115 * math.sin(a)), .035, .004, N0.uniform(.06, .13), o=CUT, k=.005)
    T.box((0, .60, .05), (.5, .055, .5), o=CUT); T.ell((.20, .86, .16), (.040, .060, .05), o=CUT, k=.01); T.ell((-.13, .95, -.13), (.035, .07, .05), o=CUT, k=.01); P.append(clay(G, T, .0055, 1500, .03, 4, crease=60)); q = Clay('Hips', 'rope', .005); q.ring((0, 1.165, -.02), (.160, .132), .013, .013, r_=-1); P.append(clay(G, q, .006, 260, run=0))
    b = P[0]; R = np.random.RandomState(8); L = []
    for k in range(330):
        if k < 150: a = R.uniform(-2.7, 2.7); u = R.rand(); c = V(0, 1.70 + .24 * u, -.04 + .13 * u); r = .20 - .10 * u; p = c + V(math.sin(a) * r * 1.05, .02, -math.cos(a) * r); d = (math.sin(a) * .55, -.75, -math.cos(a) * .55 - .15); l, w = R.uniform(.12, .21), R.uniform(.030, .048)
        elif k < 200: y = R.uniform(1.18, 1.72); p = (R.uniform(-.06, .06), y, -.17); d = (R.uniform(-.4, .4), -.9, -.55); l, w = R.uniform(.10, .17), R.uniform(.028, .04)
        elif k < 250: m = R.choice([-1, 1]); u = R.rand(); p = (m * (.55 + .16 * u), 1.40 - .25 * u, -.09); d = (m * .1, -1, -.7); l, w = R.uniform(.08, .14), R.uniform(.024, .034)
        elif k < 285: u = R.rand(); q_ = [np.interp(u, [0, .35, .7, 1], c) for c in ((0, 0, 0, 0), (1.12, 1.02, .86, .70), (-.14, -.27, -.34, -.36))]; a = R.uniform(0, 6.28); n_ = V(math.cos(a), .2, math.sin(a)); p = np.array(q_) + n_ * .035; d = n_ * .5 + V(0, -1, -.2); l, w = R.uniform(.09, .15), R.uniform(.026, .036)
        else: m = R.choice([-1, 1]); y = R.uniform(.42, .66); p = (m * .16, y, -.10 + (y - .42) * .5); d = (m * .15, -1, -.5); l, w = R.uniform(.07, .12), R.uniform(.02, .03)
        L.append((p, d, l, w))
    if old:
        for k in range(120): a = R.uniform(-2.9, 2.9); u = R.rand(); c = V(0, 1.74 + .18 * u, -.05 + .13 * u); r = .23 - .10 * u; L.append((c + V(math.sin(a) * r * 1.1, .02, -math.cos(a) * r), (math.sin(a) * .8, -.3, -math.cos(a) * .8), R.uniform(.18, .28), R.uniform(.035, .055)))
        rr = np.random.RandomState(12).rand(12); P.append(cloth(G, ['Ck2_', 'Ck1_', 'Ck0_'], 3, (12, 11), lambda u, t: V((1 - u) * (.20 + .055 * t), np.interp(t, range(4), [1.80, 1.44, 1.06, .66]) + (.40 * rr[int(u * 5.5 + .5)] ** 1.6 if t > 2.95 else 0), np.interp(t, range(4), [-.205, -.295, -.345, -.375]) + .05 * (1 - u) ** 2 + .014 * math.sin(u * 9 + t)), 'cloak', top='Spine2'))
        for a, d, l in ((V(.13, 1.62, -.17), V(.35, .55, -1), .42), (V(-.05, 1.50, -.16), V(-.25, .30, -1), .34), (V(-.20, 1.68, -.12), V(-.7, .5, -.8), .24)): d = unit(d); P.append(rigid(G, tube([a, a + d * l * .5, a + d * l], [.0085] * 3, 5), 'Spine2', 'shaft')); [P.append(Piece(np.array([a + d * (l - .10), a + d * (l - .01), a + d * (l + .0) + w * .035, a + d * (l - .07) + w * .035]), np.array([[0, 1, 2], [0, 2, 3]]), one(G, 'Spine2'), 'feather', back=True)) for w in (unit(np.cross(d, [0, 1, 0])), -unit(np.cross(d, [0, 1, 0])))]
        P += [rigid(G, tube([(m_ * .10, 1.70, .16 - .02), (m_ * .055, 1.64, .19), (0, 1.62, .195)], .008, 5), 'Spine2', 'rope') for m_ in (1, -1)]; P += [rigid(G, tube([(x_, 1.625, .195), (x_ * 1.1, 1.585, .205), (x_, 1.55, .20)], [.010, .009, .001], 5), 'Spine2', 'tooth') for x_ in (-.045, -.015, .015, .045)]
    P.append(tufts(G, b, L, bend=.18)); A = Actor(G, sp=(30, 0, 0), nk=(-34, 0, 0), hip=(0, -.10, -.03)); st = dict(fl=(.06, 0, .12, 0, 12), fr=(.08, 0, -.16, 6, 22))
    A.go('Idle', 3.6, lambda t: dict(st, hip=(.02 * S(t), -.10 + .014 * S(t, 2), -.03), hr=(4, 0, 0), sp=(30 + 4 * S(t, 2, .1), 5 * S(t, 1, .1), 2 * S(t)), nk=(-34 - 3 * S(t, 2, .15), 16 * S(t, 1, .4), 5 * S(t, 1, .2)), L=(.34, -.78 + .03 * S(t, 2, .1), .28), R=(.36, -.74 + .03 * S(t, 2, .2), .34), lp=(.8, .0, -.8), rp=(.8, .0, -.8), lw=(18 + 8 * S(t, 2, .3), 0), rw=(18 + 8 * S(t, 2, .6), 0), cl=(4 * S(t, 2, .1), 4 * S(t, 2, .1)), more=lambda p: p.rot('Jaw', x=12 + 6 * S(t, 2, .1))), 20)
    gallop(A, G, 'Run', .46, 1.75, .28, (-.32, 52, 10, .06), (.22, .075, .62, 1.6), sp=(14, 18), nk=-58, hx=-.24, jaw=(12, 10))
    def walk(t): a, b_ = stride(t + .25, .80, .13, .60), stride(t + .75, .80, .13, .60); return dict(hip=(.025 * S(t, 1, .25), -.10 + .018 * S(t, 2, .1), -.02), hr=(6, 9 * S(t), 3 * S(t, 1, .25)), sp=(30, -14 * S(t), 0), nk=(-34, 5 * S(t), 0), L=(.32, -.80, .18 + .26 * S(t)), R=(.32, -.80, .18 - .26 * S(t)), fl=(.03, a[0], a[1], a[2] * .7, 8), fr=(.03, b_[0], b_[1], b_[2] * .7, 8), more=lambda p: p.rot('Jaw', x=10))
    A.go('Walk', 1., walk); claw_clips(G, A, hunch=26, low=-.10, step=.55)
    A.go('Howl', 2.5, lambda t: dict(st, hip=[(0, (0, -.10, -.03)), (.18, (0, -.18, -.02)), (.36, (0, -.02, .02)), (.80, (0, -.02, .02)), (1, (0, -.10, -.03))], sp=[(0, (30, 0, 0)), (.18, (44, 0, 0)), (.36, (-16, 0, 0)), (.80, (-14, 0, 0)), (1, (30, 0, 0))], nk=[(0, (-34, 0, 0)), (.18, (-10, 0, 0)), (.36, (-62, 0, 0)), (.80, (-58, 4, 0)), (1, (-34, 0, 0))], L=[(0, (.34, -.78, .28)), (.18, (.2, -.8, .4)), (.36, (.72, -.52, -.05)), (.80, (.70, -.50, -.02)), (1, (.34, -.78, .28))], R=[(0, (.36, -.74, .34)), (.18, (.2, -.8, .4)), (.36, (.72, -.52, -.05)), (.80, (.70, -.50, -.02)), (1, (.36, -.74, .34))], lp=(.8, 0, -.8), rp=(.8, 0, -.8), lw=[(0, (18, 0)), (.36, (-14, 0)), (.8, (-10, 0)), (1, (18, 0))], rw=[(0, (18, 0)), (.36, (-14, 0)), (.8, (-10, 0)), (1, (18, 0))], more=lambda p: (p.rot('Jaw', x=float(keys(t, (0, 12), (.24, 6), (.38, 36), (.78, 32), (1, 12))) + 3 * S(t, 12) * (.36 < t < .8)))))
    G.swing(LOOPS, {'Run': 7., 'Walk': 1.4}); ontop(G, P, list(G.clips), 'Hips', down=('Death',)); Fd = lambda X: nrm(np.where((X[:, 2] > .16)[:, None] & (X[:, 1] > 1.86)[:, None], V(0, .1, -1), V(0, -1, -.3)) + np.stack([np.sign(X[:, 0]) * .25 * (np.abs(X[:, 0]) > .2), 0 * X[:, 0], 0 * X[:, 0]], 1))
    def paint(s):
        X, N = s.X, s.N; y, z, ax = X[:, 1], X[:, 2], np.abs(X[:, 0]); n = fbm(X, 6, 3, 4)
        if s.part in ('body', 'tuft', 'jaw'):
            p_fur(s, Fd(X), *(((9, 8, 9), (50, 43, 39), (134, 120, 106)) if not old else ((24, 25, 29), (98, 99, 104), (196, 196, 194))), 4, 230, .05, .9, .7); s.col = mix(s.col, s.col * .55, sm(.05, -.12, z) * .6)
            if s.part != 'tuft':
                k = Skin('s', X, N); k.cv, k.cc = s.cv, s.cc; p_skin(k, (40, 33, 32), (92, 76, 70), (140, 118, 106), (56, 32, 36), .4, 5); w = np.clip(.75 * sm(.03, .09, z) * sm(1.20, 1.28, y) * sm(1.76, 1.68, y) * sm(.20, .12, ax) + s.is_('nose') + .9 * s.is_('earin') + sm(.10, .05, np.minimum(np.linalg.norm(X - G.p('LeftHand') - V(.10, -.14, 0), axis=1), np.linalg.norm(X - G.p('RightHand') - V(-.10, -.14, 0), axis=1)) - .06) * .8 + sm(.09, .05, y) * .6 + .5 * sm(.27, .34, z) * (y > 1.86), 0, 1); s.col = mix(s.col, k.col, w); s.hgt = s.hgt * (1 - w) + k.hgt * w; s.col = mix(s.col, c8(12, 10, 11), s.is_('nose')); s.rough = np.where(s.is_('nose') > .5, .3, s.rough); s.col = mix(s.col, c8(40, 8, 10), np.maximum(s.is_('mouth'), 0) * .95); s.col = mix(s.col, c8(12, 5, 6), s.is_('socket') * .95); e = np.linalg.norm(np.stack([ax - .044, y - 1.994, z - .203], 1), axis=1); glowat(s, .20 * sm(.036, .014, e), (255, 120, 20)); s.col = mix(s.col, c8(22, 8, 9), .9 * sm(.010, .004, np.abs(y - 1.932)) * (z > .20) * (ax > .015))
                for a, b_, w in (((.02, 1.66, .16), (.17, 1.50, .13), .005), ((.05, 1.70, .16), (.20, 1.55, .13), .005), ((-.15, 1.44, .10), (-.02, 1.34, .12), .005)) + (((.03, 2.045, .19), (.062, 1.955, .20), .0035), ((-.19, 1.70, .10), (.02, 1.45, .13), .007), ((-.16, 1.73, .10), (.05, 1.48, .13), .007)) * old: a, b_ = np.array(a), np.array(b_); d = b_ - a; t = np.clip((X - a) @ d / (d @ d), 0, 1); q = np.linalg.norm(X - a - t[:, None] * d, axis=1); m = sm(.05, .04, q) * 0 + sm(w * 1.5, w * .6, np.linalg.norm((X - a - t[:, None] * d) * [1, 1, .15], axis=1)) * (z > 0); s.col = mix(s.col, c8(176, 134, 124), m * .8)
        elif s.part == 'eye': f = N[:, 2]; s.col = ramp(f, (.1, (120, 50, 6)), (.9, (255, 180, 50))); pu = sm(.96, .985, f); glowat(s, sm(-.1, .7, f) * (1 - pu), (255, 140, 26)); s.col = mix(s.col, c8(20, 6, 2), pu); s.rough[:] = .2
        elif s.part == 'cloak': p_cloth(s, (18, 22, 16), (52, 58, 40), (98, 102, 74), 700, 5, 1.); blood(s, .5 * sm(.55, .7, fbm(X, 7, 9, 3)), 3, (44, 14, 14))
        elif s.part == 'shaft': p_wood(s)
        elif s.part == 'feather': s.col[:] = c8(120, 30, 26)
        elif s.part == 'tooth': s.col = ramp(np.clip(s.st[:, 1] * 32, 0, 1), (0, (104, 74, 46)), (1, (222, 208, 172))); s.rough[:] = .3
        elif s.part == 'tongue': s.col[:] = c8(134, 44, 46); s.rough[:] = .3
        elif s.part == 'claw': p_horn(s, (10, 9, 10), (34, 30, 29), (96, 86, 74))
        elif s.part == 'pants': p_cloth(s, (17, 15, 15), (50, 41, 35), (92, 77, 62), 700, 3, 1.); s.col = mix(s.col, c8(120, 98, 70), .5 * sm(.005, .002, np.abs(np.abs(X[:, 0]) - .205)) * (np.sin(y * 420) > 0)); s.col = mix(s.col, c8(26, 20, 16), .6 * sm(.80, .66, y))
        elif s.part == 'rope': p_cloth(s, (50, 38, 24), (112, 90, 60), (160, 132, 92), 0, 3, .8); w = np.sin((np.arctan2(X[:, 0], X[:, 2]) * 20 + y * 260)); s.col *= (.7 + .3 * w)[:, None]; s.hgt = .0016 * w
    return save(G, P, paint, name, 2048, 1024, out=out, dark=.28, grow=grow)
@creature
def werewolf_m(out): return werewolf(out)
@creature
def werewolf_alpha_m(out):
    """Ulfgrim, the Old Howl: grey, huge, arrows of three generations of hunters in his back and one of their cloaks round his neck"""
    return werewolf(out, 'werewolf_alpha_m', True, 1.32)
def float_clips(G):
    """for those who don't walk: everything done with arms, spine and a long robe"""
    A = Actor(G, sp=(8, 0, 0), nk=(4, 0, 0)); y0 = lambda t, k=1: .035 * S(t, k); jw = lambda a: (lambda p: p.rot('Jaw', x=float(a))) if 'Jaw' in G.ix else None
    g_ = dict(L=(.20, -.62, .52), R=(.20, -.55, .58), lp=(.7, -.4, -.7), rp=(.7, -.4, -.7), lw=(20, 20), rw=(20, 20)); K = lambda t, *k: float(keys(t, *k))
    A.go('Idle', 4., lambda t: dict(hip=(.03 * S(t, 1, .2), y0(t), .02 * S(t, 1, .4)), sp=(10 + 3 * S(t, 1, .1), 5 * S(t, 1, .3), 3 * S(t)), nk=(8 + 4 * S(t, 1, .35), 14 * S(t, 1, .15), 9 * S(t, 1, .5)), L=(.18, -.66 + .06 * S(t, 1, .1), .48 + .05 * S(t, 1, .3)), R=(.18, -.58 + .06 * S(t, 1, .6), .55 + .05 * S(t, 1, .8)), lp=(.7, -.4, -.7), rp=(.7, -.4, -.7), lw=(20 + 12 * S(t, 1, .4), 20), rw=(20 + 12 * S(t, 1, .9), 20), more=jw(24 + 8 * S(t, 1, .2))), 16)
    A.go('Run', 1.2, lambda t: dict(hip=(.02 * S(t), y0(t) - .02, 0), hr=(20, 0, 3 * S(t)), sp=(20, 4 * S(t, 1, .3), 0), nk=(-30, 0, 5 * S(t, 1, .2)), L=(.16, -.10 + .06 * S(t, 1, .2), .88), R=(.16, -.02 + .06 * S(t, 1, .7), .90), lp=(1, -.4, -.3), rp=(1, -.4, -.3), lw=(-6 + 14 * S(t, 1, .4), 20), rw=(-6 + 14 * S(t, 1, .9), 20), more=jw(26 + 4 * S(t, 2))), 20); A.go('Walk', 2., lambda t: dict(g_, hip=(.02 * S(t), y0(t), 0), hr=(9, 0, 3 * S(t)), sp=(10, 4 * S(t, 1, .3), 0), nk=(-4, 0, 6 * S(t, 1, .2)), more=jw(10)), 16)
    A.go('Slash', 1.5, lambda t: dict(hip=[(0, (0, 0, 0)), (.15, (0, .08, -.10)), (.26, (0, -.06, .26)), (.45, (0, -.04, .24)), (1, (0, 0, 0))], sp=[(0, (8, 0, 0)), (.15, (-10, -36, 0)), (.26, (24, 18, 0)), (.42, (22, 40, 0)), (1, (8, 0, 0))], nk=[(0, (4, 0, 0)), (.15, (-8, 34, 0)), (.26, (-16, -14, 0)), (.42, (-8, -32, 0)), (1, (4, 0, 0))], R=[(0, g_['R']), (.15, (.75, .50, -.10)), (.25, (.05, .02, .95)), (.36, (-.6, -.3, .6)), (.5, (-.5, -.45, .45)), (1, g_['R'])], rw=[(0, (20, 20)), (.15, (-34, 0)), (.26, (10, -50)), (.4, (34, -50)), (1, (20, 20))], L=[(0, g_['L']), (.2, (.5, -.3, .3)), (.4, (.8, -.2, -.3)), (1, g_['L'])], more=jw(K(t, (0, 8), (.15, 24), (.27, 40), (.6, 16), (1, 8)))))
    A.go('Stab', 1.2, lambda t: dict(g_, hip=[(0, (0, 0, .05)), (.08, (0, 0, .13)), (.25, (0, 0, .12)), (.6, (0, 0, 0)), (1, (0, 0, .05))], sp=[(0, (8, -14, 0)), (.07, (22, 24, 0)), (.25, (20, 24, 0)), (1, (8, -14, 0))], R=[(0, (.3, -.1, .45)), (.06, (0, .04, .98)), (.22, (0, 0, .95)), (.6, (.4, -.3, .3)), (1, (.3, -.1, .45))], rw=(-6, 20), more=jw(26)))
    A.go('Punch', 1.5, lambda t: dict(hip=[(0, (0, 0, 0)), (.32, (0, .12, -.16)), (.5, (0, -.04, .34)), (.64, (0, -.04, .30)), (1, (0, 0, 0))], sp=[(0, (8, 0, 0)), (.32, (-16, 0, 0)), (.5, (28, 0, 0)), (.64, (26, 0, 0)), (1, (8, 0, 0))], nk=[(0, (4, 0, 0)), (.32, (-14, 0, 0)), (.5, (-28, 0, 0)), (1, (4, 0, 0))], L=[(0, g_['L']), (.32, (.85, .3, .15)), (.5, (.08, .04, .92)), (.64, (.08, -.1, .75)), (1, g_['L'])], R=[(0, g_['R']), (.32, (.85, .36, .1)), (.5, (.08, .08, .92)), (.64, (.08, -.05, .75)), (1, g_['R'])], lp=(1, -.3, -.3), rp=(1, -.3, -.3), lw=[(0, (20, 20)), (.32, (-30, 0)), (.52, (34, 10)), (1, (20, 20))], rw=[(0, (20, 20)), (.32, (-30, 0)), (.52, (34, 10)), (1, (20, 20))], more=jw(K(t, (0, 8), (.3, 24), (.48, 46), (.7, 30), (1, 8)))))
    A.go('Smash', 1.3, lambda t: dict(hip=[(0, (0, 0, 0)), (.26, (0, .22, -.08)), (.4, (0, -.14, .22)), (.6, (0, -.12, .20)), (1, (0, 0, 0))], sp=[(0, (8, 0, 0)), (.26, (-22, 0, 0)), (.4, (40, 0, 0)), (.6, (36, 0, 0)), (1, (8, 0, 0))], nk=[(0, (4, 0, 0)), (.26, (-10, 0, 0)), (.4, (-30, 0, 0)), (1, (4, 0, 0))], L=[(0, g_['L']), (.26, (.4, .88, 0)), (.4, (.12, -.1, .94)), (.54, (.1, -.6, .65)), (1, g_['L'])], R=[(0, g_['R']), (.26, (.4, .88, 0)), (.4, (.12, -.1, .94)), (.54, (.1, -.6, .65)), (1, g_['R'])], lp=(1, -.1, -.2), rp=(1, -.1, -.2), lw=[(0, (20, 0)), (.26, (-36, 0)), (.45, (30, 0)), (1, (20, 0))], rw=[(0, (20, 0)), (.26, (-36, 0)), (.45, (30, 0)), (1, (20, 0))], more=jw(K(t, (0, 8), (.26, 30), (.42, 46), (1, 8)))))
    A.go('CastTarget', 1.1, lambda t: dict(hip=[(0, (0, 0, 0)), (.4, (0, .14, -.06)), (.58, (0, .04, .10)), (1, (0, 0, 0))], sp=[(0, (8, 0, 0)), (.4, (-20, 0, 0)), (.58, (14, 0, 0)), (1, (8, 0, 0))], nk=[(0, (4, 0, 0)), (.4, (-34, 0, 0)), (.58, (-14, 0, 0)), (1, (4, 0, 0))], L=[(0, g_['L']), (.4, (.7, .55, .15)), (.58, (.2, .08, .95)), (.75, (.2, .05, .92)), (1, g_['L'])], R=[(0, g_['R']), (.4, (.7, .55, .15)), (.58, (.2, .08, .95)), (.75, (.2, .05, .92)), (1, g_['R'])], lp=(1, -.3, -.3), rp=(1, -.3, -.3), lw=[(0, (20, 20)), (.4, (-20, 0)), (.58, (-60, 0)), (1, (20, 20))], rw=[(0, (20, 20)), (.4, (-20, 0)), (.58, (-60, 0)), (1, (20, 20))], more=jw(K(t, (0, 8), (.35, 34), (.6, 50), (.8, 40), (1, 8)))))
    A.go('Block', .6, lambda t: dict(hip=(0, 0, -.10 * ease(t * 3)), sp=(16, 0, 0), nk=(10, 0, 0), L=[(0, g_['L']), (.4, (-.2, .05, .52)), (1, (-.2, .05, .5))], R=[(0, g_['R']), (.4, (-.1, .18, .5)), (1, (-.1, .18, .48))], lw=(-10, 40), rw=(-10, 40))); A.go('Dodge', .8, lambda t: dict(g_, hip=(.0, .10 * math.sin(math.pi * t), -.10 * math.sin(math.pi * t)), hr=(-14 * math.sin(math.pi * t), 360 * ease(t), 0), sp=(8 + 14 * math.sin(math.pi * t), 0, 0), more=jw(20)), 30)
    A.go('Impact', .8, lambda t: dict(hip=[(0, (0, 0, 0)), (.2, (0, .05, -.26)), (1, (0, 0, 0))], sp=[(0, (8, 0, 0)), (.18, (-26, 24, 8)), (.5, (12, 6, 0)), (1, (8, 0, 0))], nk=[(0, (4, 0, 0)), (.16, (-30, 20, 14)), (1, (4, 0, 0))], L=[(0, g_['L']), (.2, (.8, 0, .4)), (1, g_['L'])], R=[(0, g_['R']), (.2, (.8, .1, .2)), (1, g_['R'])], more=jw(K(t, (0, 8), (.15, 46), (1, 8))))); A.go('Stunned', 3., lambda t: dict(hip=(.04 * S(t), -.10 + .03 * S(t, 1, .2), 0), sp=(32 + 5 * S(t, 1, .1), 8 * S(t), 6 * S(t, 1, .3)), nk=(24 + 8 * S(t, 1, .4), 12 * S(t, 1, .6), 14 * S(t)), L=(.12, -.92, .2 + .05 * S(t)), R=(.12, -.92, .2 - .05 * S(t)), more=jw(20)), 14)
    A.go('Death', 2.6, lambda t: dict(hip=[(0, (0, 0, 0)), (.18, (0, .18, -.08)), (.36, (0, .16, -.05)), (.75, (0, -.72, .10)), (1, (0, -.80, .12))], hr=[(0, (0, 0, 0)), (.18, (-8, 0, 0)), (.45, (4, 40, 0)), (.8, (40, 90, 0)), (1, (48, 95, 0))], sp=[(0, (8, 0, 0)), (.18, (-26, 0, 0)), (.5, (30, 0, 0)), (.8, (52, 0, 0)), (1, (56, 0, 0))], nk=[(0, (4, 0, 0)), (.18, (-34, 0, 0)), (.5, (20, 0, 0)), (.8, (30, 10, 10)), (1, (34, 10, 10))], L=[(0, g_['L']), (.2, (.7, .55, .1)), (.5, (.2, -.3, .7)), (.8, (.2, -.55, .6)), (1, (.2, -.5, .6))], R=[(0, g_['R']), (.2, (.7, .6, .1)), (.5, (.2, -.2, .7)), (.8, (.25, -.45, .6)), (1, (.25, -.4, .6))], more=jw(K(t, (0, 8), (.18, 52), (.5, 40), (1, 16)))), 20)
    return A
def shroud(out, name='wraith_m', kind='', cloth_=((32, 36, 44), (80, 88, 99), (142, 152, 162)), blue=(130, 205, 255), low=(30, 44, 66), grow=1.):
    """Wailing Wraith: a shroud with nobody left in it but a face of cold light. No feet; it hangs a hand's breadth above the ground"""
    G = Rig(); B = G.bone; B('Root', None, (0, 0, 0)); B('Hips', 'Root', (0, 1.02, -.02)); B('Spine', 'Hips', (0, 1.12, -.02)); B('Spine1', 'Spine', (0, 1.24, -.02)); B('Spine2', 'Spine1', (0, 1.36, -.02)); B('Neck', 'Spine2', (0, 1.53, .0)); B('Head', 'Neck', (0, 1.61, .035)); B('Jaw', 'Head', (0, 1.615, .06))
    G.pair('Shoulder', 'Spine2', (.05, 1.48, 0)); G.pair('Arm', 'Shoulder', (.175, 1.46, -.01)); G.pair('ForeArm', 'Arm', (.355, 1.22, -.03)); G.pair('Hand', 'ForeArm', (.515, .985, .03)); ys = [1.05, .80, .53, .24]
    at = skirt(G, 'Sk', 9, [(.125, .105), (.19, .18), (.245, .25), (.27, .30)], ys, [-.02, -.03, -.06, -.12], stiff=.035, weight=.5, drag=1.9, thick=.01); G.chain('Veil', 'Head', [(0, 1.70, -.09), (0, 1.46, -.17), (0, 1.18, -.24), (0, .88, -.32)], .02, .35, 1.6, .01, [])
    for q, m in (('Left', 1), ('Right', -1)): G.chain('Sl' + q[0], q + 'ForeArm', [(m * .44, 1.07, -.01), (m * .455, .86, -.03), (m * .465, .62, -.05)], .03, .4, 1.4, .01, [])
    C = Clay(k=.03, part='cloth'); C.ell((0, 1.05, -.02), (.130, .10, .11), 'Hips').ell((0, 1.20, -.02), (.118, .12, .095), 'Spine1', k=.05).ell((0, 1.38, -.02), (.160, .13, .112), 'Spine2', k=.06); C.poly([(0, 1.44, -.02), (0, 1.55, .0)], [.10, .085], bone='Neck', k=.05)
    C.ell((0, 1.655, .005), (.118, .142, .132), 'Head', k=.04).cap((0, 1.76, -.02), (0, 1.80, -.13), .070, .015, 'Head', k=.05); C.ell((0, 1.635, .115), (.082, .115, .115), 'Head', 'hood', k=.02, o=CUT); i = len(C.o)
    C.cap((.05, 1.485, -.01), (.175, 1.46, -.015), .062, .062, 'LeftShoulder'); C.cap((.175, 1.46, -.01), (.355, 1.22, -.03), .064, .058, 'LeftArm'); C.cap((.355, 1.22, -.03), (.475, 1.045, .013), .058, .088, 'LeftForeArm', k=.02); C.ell((.505, 1.0, .025), (.070, .070, .062), 'LeftForeArm', 'hood', k=.01, o=CUT); C.mirror(i)
    fold = lambda X: .007 * np.sin(np.arctan2(X[:, 0], X[:, 2] + .05) * 13 + 5 * fbm(X, 6, 2, 2) + X[:, 1] * 6) * sm(1.72, 1.4, X[:, 1]) + .010 * (fbm(X * [1, .3, 1], 34, 5, 3) - .5)
    P = [clay(G, C, .0055, 3600, .03, 6, fold, focus=[(V(0, 1.64, .06), .17, 1.6)])]
    F = Clay('Head', 'face', .012); F.ell((0, 1.655, .030), (.066, .085, .068)).ell((0, 1.618, .055), (.048, .050, .048)); i = len(F.o); F.ell((.027, 1.662, .096), (.017, .020, .020), part='hole', k=.010, o=CUT); F.cap((.040, 1.640, .080), (.052, 1.655, .045), .012, .010, k=.012); F.mirror(i); F.ell((0, 1.642, .100), (.008, .014, .010), part='hole', k=.006, o=CUT); P.append(clay(G, F, .003, 900, dens=2.4, run=0))
    J = Clay('Jaw', 'face', .010); J.poly([(.040, 1.612, .045), (.026, 1.570, .080), (0, 1.560, .092), (-.026, 1.570, .080), (-.040, 1.612, .045)], [.011, .012, .012, .012, .011], k=.01); P.append(clay(G, J, .003, 260, dens=2, run=0)); M = Clay('Head', 'hole', .01); M.ell((0, 1.595, .058), (.032, .038, .034)); P.append(clay(G, M, .004, 120, run=0))
    D = Clay(part='hand', k=.01); H_ = hand_(D, G, 'Left', .185, .80, 14, 11, .050, part='hand'); D.cap(G.p('LeftForeArm') * .35 + G.p('LeftHand') * .65, G.p('LeftHand'), .020, .017, 'LeftForeArm', k=.012); D.mirror(); P.append(clay(G, D, .0034, 1900, .02, 3, dens=1.2)); P += both(G, H_, dens=1.2)
    r = np.random.RandomState(3).rand(80); P.append(cloth(G, [f'Sk{i}_' for i in range(9)], 3, (36, 11), lambda u, t: at(u, min(t * (1.05), 3 + .4 * r[int(u * 4 + .5) % 36]) - (1.15 * r[int(u * 4 + .5) % 36] ** 1.5 if t > 2.95 else 0), .022, 2), 'robe', top='Hips', close=True)); P.append(cloth(G, [f'Sk{i}_' for i in range(9)], 3, (27, 8), lambda u, t: at(u + .3, t * .74 - (.7 * r[40 + int(u * 3 + .5) % 27] if t > 2.95 else 0), .016, 1.5, .022), 'robe2', top='Hips', close=True))
    P.append(cloth(G, ['Veil'] * 2, 3, (9, 10), lambda u, t: V((.5 - u) * (.19 + .085 * t) * (1 - .10 * t), np.interp(t, range(4), [1.70, 1.46, 1.18, .88]) - 0 + (.28 * r[int(u * 8 + .5)] if t > 2.95 else 0), np.interp(t, range(4), [-.118, -.175, -.25, -.325]) + .10 * (2 * u - 1) ** 2 * max(0, 1 - t * .5) - .012 * math.sin(u * 14 + t)), 'robe', top='Head'))
    for q, m in (('Left', 1), ('Right', -1)): P.append(cloth(G, [f'Sl{q[0]}'] * 2, 2, (6, 7), lambda u, t: V(m * (.41 + .085 * (u if m > 0 else 1 - u) * (1 - .15 * t)), np.interp(t, range(3), [1.09, .86, .62]) + (.26 * r[int(u * 5) + 60 + (m > 0) * 6] if t > 1.95 else 0) - .11 * (u if m > 0 else 1 - u) * (t < .1), np.interp(t, range(3), [-.075, -.075, -.08])), 'robe2', top=q + 'ForeArm'))
    if kind == 'archivist':
        B('Orbit', 'Hips', (0, 1.30, 0)); [setattr(q, 'W', np.concatenate([q.W, np.zeros(q.W.shape[:-1] + (1,))], -1)) for q in P]; rb = np.random.RandomState(9)
        for k in range(6):                                                  # his books go round him, open
            a = k * math.pi / 3; o = V(.66 * math.sin(a), 1.20 + .34 * math.sin(a * 2 + .7), .66 * math.cos(a)); M = rot(x=rb.uniform(-25, 25), y=math.degrees(a), z=rb.uniform(-20, 20)); L = Clay('Orbit', 'book', .0); [L.box(o + M @ V(m * .062, .012, 0), (.064, .006, .088), 'Orbit', 'book', R=M @ rot(z=m * 16), r=.003) for m in (1, -1)]; [L.box(o + M @ V(m * .057, .028, 0), (.056, .011, .080), 'Orbit', 'page', R=M @ rot(z=m * 14), r=.008) for m in (1, -1)]; P.append(clay(G, L, .0062, 90, run=0, crease=40, dens=.7))
        for k in range(14): a = k * .4488 + .2; o = V(.60 * math.sin(a), .85 + .75 * rb.rand(), .60 * math.cos(a)); M = rot(x=rb.uniform(-60, 60), y=math.degrees(a), z=rb.uniform(-60, 60)); X = np.array([[o + M @ V(x, y, .02 * math.sin(x * 40)) for x in (-.04, .0, .04)] for y in (.055, -.055)]); q = sheet(X); P.append(Piece(q[0], q[1], one(G, 'Orbit'), 'page', st=q[2], back=True))
        for x, y, z, h, b_ in ((.13, 1.50, -.02, .09, 'LeftShoulder'), (.075, 1.51, -.06, .13, 'LeftShoulder'), (-.12, 1.50, -.03, .11, 'RightShoulder'), (-.17, 1.47, -.01, .07, 'RightArm'), (0, 1.79, -.03, .10, 'Head'), (.05, 1.77, -.05, .06, 'Head')): P.append(rigid(G, tube([(x, y - .02, z), (x, y + .01, z), (x, y + h, z)], [.026, .018, .017], 7), b_, 'wax')); P.append(rigid(G, tube([(x, y + h, z), (x, y + h + .015, z), (x, y + h + .045, z)], [.004, .009, .0005], 5), b_, 'flame'))
        for m in (1, -1): P.append(rigid(G, tube([V(m * .030 + .025 * math.cos(a), 1.660 + .025 * math.sin(a), .118) for a in np.linspace(0, 6.283, 13)], .0032, 4), 'Head', 'gold'))
        P.append(rigid(G, tube([(-.006, 1.663, .120), (.006, 1.663, .120)], .003, 4), 'Head', 'gold')); L = Clay('Hips', 'book', .0); L.box((.0, 1.0, .165), (.075, .10, .028), R=rot(x=-6), r=.006); L.box((.004, 1.0, .165), (.074, .093, .020), 'Hips', 'page', R=rot(x=-6), r=.004); P.append(clay(G, L, .006, 120, run=0))
    if kind == 'reaper':
        c = V(0, 1.60, .0); L = Clay('Head', 'bell', .0); L.cone(c + V(0, .115, 0), .172, .118, .145, r=.03); L.cone(c + V(0, -.055, 0), .232, .170, .060, r=.02, k=.05); L.shell(.009); L.plane(c + V(0, -.112, 0), (0, -1, 0)); L.ell(c + V(.0, .02, .20), (.080, .125, .11), o=CUT, k=.01); L.cone(c + V(.10, -.08, .19), .030, .003, .10, R=rot(z=-25), o=CUT); L.poly([c + V(-.03, .10, .14), c + V(-.075, .19, .09), c + V(-.05, .25, .07)], [.006, .005, .001], o=CUT)
        L.ring(c + V(0, -.100, 0), (.236, .236), .010, .012, 'Head', 'rim', r_=-1); L.ring(c + V(0, -.03, 0), (.186, .186), .006, .007, 'Head', 'rim', r_=-1); L.ring(c + V(0, .20, 0), (.134, .134), .006, .007, 'Head', 'rim', r_=-1); L.ell(c + V(0, .02, .20), (.074, .118, .10), 'Head', o=CUT); L.poly([c + V(-.045, .26, 0), c + V(-.04, .34, 0), c + V(.04, .34, 0), c + V(.045, .26, 0)], [.016] * 4); p_ = clay(G, L, .0062, 1500, run=0, crease=46); p_.thin = True; P.append(p_)
        h = G.p('RightHand'); d = unit(h - G.p('RightForeArm')); o = h + d * .085 + unit(V(-d[1] * -1, d[0], 0)) * .0 + V(.02, -.0, 0); L = Clay('RightHand', 'shaft', .0); pt = [o + V(0, 0, z) + V(.018 * math.sin(z * 3), .015 * math.cos(z * 4), 0) for z in np.linspace(-.62, .98, 9)]; L.poly(pt, [.017] * 9); L.cap(pt[-1] - V(0, 0, .05), pt[-1] + V(0, 0, .05), .030, .024, part='bell'); P.append(clay(G, L, .006, 420, run=0)); up = V(0, 1, 0); bl = spline([pt[-1] + V(0, .02, .0), pt[-1] + V(0, -.16, .10), pt[-1] + V(0, -.40, .10), pt[-1] + V(0, -.66, -.04), pt[-1] + V(0, -.84, -.27)], 14); wd = np.interp(np.linspace(0, 1, 14), [0, .15, .6, 1], [.05, .075, .055, .002]); T_ = nrm(np.gradient(bl, axis=0)); Nb = np.cross(T_, V(1, 0, 0)); X = np.array([[b_ - n_ * w * s_ * 1. + V(x, 0, 0) for s_, x in ((1, 0), (.1, .011), (-1, .004), (-1, -.004), (.1, -.011))] for b_, n_, w in zip(bl, Nb, wd)]); q = sheet(X, True); fn = facen(q[0], q[1]); q = (q[0], q[1] if (fn * (q[0][q[1]].mean(1) - np.repeat(bl[:-1], 10, 0)[:len(q[1])])).sum() > 0 else q[1][:, ::-1], q[2]); P.append(Piece(q[0], q[1], one(G, 'RightHand'), 'blade', st=q[2], crease=30))
    float_clips(G)
    if kind == 'archivist': [p.rot('Orbit', y=60 * i / (len(PS) - 1)) for _, PS in G.clips.values() for i, p in enumerate(PS)]
    G.swing(LOOPS, {'Run': 5., 'Walk': 1.2}, .5); ontop(G, P, list(G.clips), 'Hips', .02, ('Death',))
    def paint(s):
        X, N = s.X, s.N; y = X[:, 1]; n = fbm(X, 9, 3, 4)
        if s.part in ('cloth', 'robe', 'robe2'):
            p_cloth(s, *cloth_, 900, 3, .6, .8); lo = sm(.75, .20, y); s.col = mix(s.col, c8(*low), lo * .55); a = fbm(X * [1, .25, 1], 42, 9, 3); glowat(s, lo * sm(.5, .7, a) * .30, np.array(blue) * .8); f = np.linalg.norm(X - V(0, 1.635, .12), axis=1); glowat(s, .20 * sm(.17, .09, f) * (s.part == 'cloth'), blue)
            if s.part == 'cloth': h = s.is_('hood'); s.col = mix(s.col, c8(*low) * .5, h * .8); glowat(s, h * sm(.13, .03, np.minimum(f, .13 + 0 * f)) * .5, blue)
            s.col *= (.75 + .4 * sm(.35, .6, a))[:, None]
        elif s.part == 'face':
            p_bone(s, (60, 80, 100), (160, 190, 208), (225, 240, 248)); s.col = mix(s.col, c8(6, 12, 24), np.maximum(s.is_('hole'), .9 * sm(.027, .017, np.linalg.norm(np.stack([np.abs(X[:, 0]) - .027, y - 1.660], 1), axis=1)))); cr = ridge(X, 40, 4, .03, 2); s.col = mix(s.col, c8(*blue) * .4, cr * .6); glowat(s, .20 * (1 - s.is_('hole')) * (1 - .6 * s.cc) * (1 - .85 * sm(.030, .016, np.linalg.norm(np.stack([np.abs(X[:, 0]) - .027, y - 1.660], 1), axis=1))), blue); e = np.linalg.norm(np.stack([np.abs(X[:, 0]) - .027, y - 1.660, (X[:, 2] - .084) * .6], 1), axis=1); glowat(s, sm(.0105, .006, e), 255 - (255 - np.array(blue)) * .3)
            if kind == 'reaper': s.col *= .10; s.glow *= (s.glow.max(1) > .6)[:, None]
        elif s.part == 'hole': s.col[:] = c8(8, 16, 30); glowat(s, np.full(s.n, .12), blue)
        elif s.part == 'hand': p_skin(s, (54, 66, 80), (126, 146, 160), (196, 210, 218), (50, 80, 120), .7, 4, (80, 96, 120)); d = np.minimum(np.linalg.norm(X - G.p('LeftHand'), axis=1), np.linalg.norm(X - G.p('RightHand'), axis=1)); glowat(s, .30 * sm(.06, .30, d), blue)
        elif s.part == 'book': p_leather(s, (26, 14, 12), (74, 34, 26), (132, 76, 50), 4); s.col = np.where(s.is_('page')[:, None] > .5, ramp(np.clip(.5 + (n - .5) + .3 * np.sin(y * 900) * 0, 0, 1), (0, (120, 100, 66)), (1, (214, 196, 152))), s.col)
        elif s.part == 'page': u, v = s.st[:, 0], s.st[:, 1]; s.col = ramp(n, (.2, (150, 128, 88)), (.8, (222, 206, 164))); s.col = mix(s.col, c8(40, 28, 22), .8 * (np.sin(v * 520) > .3) * (np.sin(v * 90 + u * 300) > -.6) * (v > .012) * (v < .098)); glowat(s, np.full(s.n, .10), (255, 200, 120))
        elif s.part == 'wax': s.col = ramp(n, (.2, (150, 130, 96)), (.8, (226, 212, 176))); glowat(s, .35 * sm(.5, 1, s.st[:, 1] / s.st[:, 1].max()), (255, 150, 50))
        elif s.part == 'flame': s.col[:] = c8(255, 190, 80); glowat(s, np.ones(s.n), (255, 190, 80))
        elif s.part == 'gold': p_steel(s, (60, 44, 22), (170, 130, 70), (240, 208, 140), 3, .5); 
        elif s.part == 'bell': p_steel(s, (22, 22, 16), (88, 74, 44), (176, 150, 92), 5, .6, 0, .5, .4, .5); s.col = mix(s.col, ramp(n, (.3, (34, 74, 66)), (.7, (96, 150, 130))), .75 * sm(.52, .66, fbm(X * [1, .35, 1], 16, 9, 4) + .2 * s.cc)); s.col = mix(s.col, c8(150, 118, 62), s.is_('rim') * .5); g = sm(.012, .006, np.abs(y - 1.735 - .010 * np.sin(np.arctan2(X[:, 0], X[:, 2]) * 24))) * (np.linalg.norm(X[:, [0, 2]], axis=1) > .1) * (s.piece.W[0, G.ix['Head']] > .5); s.hgt -= .002 * g; glowat(s, g * .35, blue)
        elif s.part == 'shaft': p_wood(s, (18, 14, 12), (56, 44, 36), (112, 92, 74), 3, (0, 0, 1)); s.col = mix(s.col, c8(110, 90, 50), s.is_('bell'))
        elif s.part == 'blade': p_steel(s, (18, 20, 24), (74, 80, 90), (190, 198, 208), 5, .3, 0, 1., .25, .5); u = s.st[:, 0]; e = sm(.03, .0, np.minimum(u, .3)); s.col = mix(s.col, c8(214, 224, 234), e * .7); glowat(s, .25 * e, blue)
        elif s.part == 'claw': s.col[:] = c8(170, 205, 225); glowat(s, np.full(s.n, .55), blue)
    return save(G, P, paint, name, 1024 if not kind else 2048, 1024, out=out, dark=.30, grow=grow)
@creature
def wraith_m(out): return shroud(out)
@creature
def archivist_m(out):
    """The Archivist: read himself to death and went on reading. Candles grow on him, his books circle round"""
    return shroud(out, 'archivist_m', 'archivist', ((26, 18, 14), (74, 54, 40), (134, 108, 80)), (255, 196, 110), (30, 20, 14), 1.10)
@creature
def bell_reaper_m(out):
    """The Bell Reaper: wears the cracked hour bell for a hood and mows on the stroke"""
    return shroud(out, 'bell_reaper_m', 'reaper', ((10, 11, 13), (36, 38, 44), (84, 88, 96)), (120, 255, 190), (12, 22, 22), 1.16)
def fist_(C, G, q, r=1., part='plate', bone=None):
    """a hand closed round a weapon's handle (left side, mirror it)"""
    a, b = G.p(q + 'ForeArm'), G.p(q + 'Hand'); d = unit(b - a); pl = unit(V(d[1], -d[0], 0)); s_ = V(0, 0, 1.); bn = q + 'Hand'; M = np.stack([s_, d, pl], 1); C.ell(b + d * .058, V(.043, .062, .023) * r, bn, part, k=.01, R=M)
    for i in range(4): x = b + s_ * (.031 - .0205 * i) * r; w = .0118 * r * (1 - .06 * i); e = .004 * (i in (1, 2)); C.poly([x + d * (.098 + e), x + d * (.112 + e) + pl * .032, x + d * (.082 + e) + pl * .062, x + d * .052 + pl * .056], [w * 1.12, w * 1.05, w, w * .92], bone=bn, part=part, k=.003)
    x = b + s_ * .040 * r; C.poly([x + d * .030 + pl * .008, x + d * .066 + pl * .034 + s_ * .008, b + s_ * .020 + d * .095 + pl * .064], [.0145 * r, .0135 * r, .0115 * r], bone=bn, part=part, k=.004)
def limb(C, a, b, t0, t1, r0, r1, bone, part='plate', k=.0, sz=1., lip=.0, o=U):
    """a tube of plate between two joints, from share t0 to t1 of the way"""
    a, b = np.asarray(a), np.asarray(b); d = unit(b - a); p, q = a + (b - a) * t0, a + (b - a) * t1; x = np.cross(d, V(0, 0, 1.)); x = unit(x); R = np.stack([x, d, np.cross(x, d)], 1); C.cone((p + q) / 2, r0, r1, np.linalg.norm(q - p) / 2, bone, part, k=k, R=R, r=.006, sz=sz, o=o)
    if lip:
        for c, r in ((p, r0), (q, r1)): C.ring(c, (r, r * sz), lip * .6, lip, bone, 'trim', k=.002, R=R, r_=-1)
def armor(G, h=.0052, w=1., flute=.0, nfl=22, gap=0., tass=True, one=False, fold=0, knees=True, skip='', tris=1.):
    """a harness of plate for a body with the bones of player_m. w: how heavy, gap: how much of the joints stays open, flute: grooves"""
    P = []; p = G.p; S2 = p('Spine2'); H = p('Hips'); z0 = S2[2]; T = lambda n: int(n * tris)
    def add(C, n, hh=h, **k): P.append(clay(G, C, hh, T(n), .002, 0, crease=48, **k)); return P[-1]
    gr = (lambda X: flute * np.clip(np.sin(np.arctan2(X[:, 0], X[:, 2] - z0 - .02) * nfl) + .15 * 0, -1, .5) * sm(.02, .05, np.abs(X[:, 0])) * sm(p('Hips')[1] + .10, p('Hips')[1] + .18, X[:, 1]) * sm(1.47, 1.40, X[:, 1])) if flute else None
    if 'cuirass' not in skip:
        C = Clay('Spine2', 'plate', .05); C.ell((0, 1.30, z0 + .015), (.190 * w, .170, .142 * w)).ell((0, 1.15, z0 + .022), (.150 * w, .130, .122 * w), 'Spine1', k=.06).cap((0, 1.40, z0 + .10), (0, 1.12, z0 + .148), .018, .010, 'Spine2', k=.05); C.cone((0, 1.08, z0 + .018), .150 * w, .136 * w, .030, 'Spine1', k=.01, sz=.84); C.plane((0, 1.052, 0), (0, -1, 0)); C.cone((0, 1.49, z0 + .010), .085, .100, .07, o=CUT, k=.012); i = len(C.o); C.ell((.262 * w, 1.375, z0), (.090, .110, .115), o=CUT, k=.015); C.mirror(i); C.ring((0, 1.422, z0 + .010), (.098, .092), .008, .009, 'Spine2', 'trim', k=.003, r_=-1); C.ring((0, 1.062, z0 + .018), (.153 * w, .129 * w), .007, .009, 'Spine1', 'trim', k=.003, r_=-1); add(C, 1000, bump=gr)
    if 'fauld' not in skip:
        C = Clay('Hips', 'plate', .0)
        for k in range(3): y = 1.030 - .036 * k; C.ring((0, y, H[2] + .012 - .01 * k), ((.150 + .013 * k) * w, (.124 + .014 * k) * w), .006, .026, 'Hips', 'plate', r_=.004, slope=-.35); C.ring((0, y - .024, H[2] + .012 - .01 * k), ((.159 + .013 * k) * w, (.133 + .014 * k) * w), .006, .005, 'Hips', 'trim', r_=-1)
        add(C, 520).thin = True
    if tass and 'tass' not in skip:
        C = Clay('LeftUpLeg', 'plate', .0); C.box((.105 * w, .855, H[2] + .128 * w), (.062, .088, .007), k=0, R=rot(x=-9, y=18), r=.005, top=(1.15, 1)); C.cap((.105 * w, .93, H[2] + .124 * w), (.107 * w, .775, H[2] + .146 * w), .008, .006, part='trim', k=.004); C.box((.178 * w, .86, H[2] + .01), (.007, .080, .062), k=0, R=rot(z=9), r=.005); C.mirror(); q = add(C, 300)
        q.thin = True
        for i in range(len(q.v)): q.W[i] = .5 * q.W[i] + .5 * one_(G, 'Hips')
    A, F, N = p('LeftArm'), p('LeftForeArm'), p('LeftHand'); d = unit(F - A); out = unit(V(d[1] * -1, d[0], 0))
    if 'paul' not in skip:
        C = Clay('LeftArm', 'plate', .0); o_ = A + V(.012, .008, 0)
        for k in range(3): C.push(); C.ell(o_ + d * (.012 + .042 * k), V(.108 - .012 * k, .100 - .010 * k, .108 - .006 * k) * w, R=rot(z=-22 - 12 * k)); C.shell(.0045); C.plane(o_ + d * (.050 + .042 * k), d); C.plane(o_ + d * (.052 + .042 * k) - out * .06, -out - d * .4); C.do(POPU)
        for k in range(3): R_ = np.stack([out, d, np.cross(out, d)], 1); r_ = V(.1, .1, .1) * (1 - .1 * k); C.push(); C.ring(o_ + d * (.048 + .042 * k), ((.100 - .009 * k) * w, (.104 - .005 * k) * w), .006, .006, 'LeftArm', 'trim', R=R_, r_=-1); C.plane(o_ - out * .035, -out); C.do(POPU)
        C.mirror() if not one else None; add(C, 900 if not one else 450)
    if 'arms' not in skip:
        C = Clay('LeftArm', 'plate', .0); limb(C, A, F, .30, .86 - gap, .062 * w, .054 * w, 'LeftArm', lip=.006); limb(C, F, N, .16 + gap, .95, .056 * w, .042 * w, 'LeftForeArm', lip=.006); limb(C, F, N, .58, .92, .046 * w, .062 * w, 'LeftForeArm', lip=.0); C.mirror(); add(C, 760)
        C = Clay('LeftForeArm', 'plate', .012); C.ell(F, V(.058, .058, .058) * w); C.ell(F + V(0, 0, -.045) * w, V(.026, .040, .030) * w, k=.015); C.cone(F + out * .050 * w, .050 * w, .044 * w, .005, R=np.stack([V(0, 0, 1.), out, np.cross(V(0, 0, 1.), out)], 1), k=.004, part='trim'); C.mirror(); add(C, 420)
    if 'hand' not in skip: C = Clay('LeftHand', 'plate', .006); fist_(C, G, 'Left', 1.12); C.mirror(); add(C, 1100, .0042)
    U_, L_, K_, B_ = p('LeftUpLeg'), p('LeftLeg'), p('LeftFoot'), p('LeftToeBase')
    if 'legs' not in skip:
        C = Clay('LeftUpLeg', 'plate', .0); limb(C, U_, L_, .16, .86 - gap * .8, .092 * w, .066 * w, 'LeftUpLeg', lip=.006, sz=1.05); limb(C, L_, K_, .16 + gap * .8, .55, .060 * w, .064 * w, 'LeftLeg', lip=.0); limb(C, L_, K_, .50, .96, .064 * w, .046 * w, 'LeftLeg', lip=.006); C.cap(L_ + (K_ - L_) * .2 + V(0, 0, .055) * w, L_ + (K_ - L_) * .85 + V(0, 0, .040) * w, .012, .008, 'LeftLeg', k=.02); C.mirror(); add(C, 900)
        C = Clay('LeftLeg', 'plate', .012); C.ell(L_ + V(0, .0, .012), V(.064, .066, .070) * w); C.ell(L_ + V(0, .005, .066) * w, V(.028, .046, .026) * w, k=.018); C.cone(L_ + V(.062, 0, .0) * w, .052 * w, .046 * w, .005, R=rot(z=-90), k=.004, part='trim'); C.mirror(); add(C, 420)
        C = Clay('LeftFoot', 'plate', .02); C.cap(K_ + V(0, -.012, -.030), K_ + V(0, -.045, .06), .046 * w, .040 * w); C.ell(K_ + V(0, .01, -.004), V(.050, .034, .054) * w, k=.01); C.cap(B_ + V(0, .042, -.03), B_ + V(.004, .036, .070), .042 * w, .022 * w, 'LeftToeBase', k=.012, sx=1.05, sz=.8); C.ring(K_ + V(0, -.018, .035), (.045 * w, .035 * w), .005, .005, 'LeftFoot', 'trim', k=0, R=rot(x=66), r_=-1); C.plane((0, -.004, 0), (0, -1, 0)); C.mirror(); add(C, 700)
    return P
def one_(G, b): W = np.zeros(len(G.names)); W[G.ix[b]] = 1; return W
HUM = 'Idle Run Slash Stab Smash Punch Block Dodge Impact Stunned Death CastTarget Archery'.split()
def soldier(G, fn, walk='folk_m1', fps=20, clips=HUM, **kw):
    """the clips of player_m with changes on top; Walk comes from the townsfolk"""
    for c in clips:
        if c in G.read: G.take(c, fn=(lambda p, t, c=c: fn(p, t, c)), fps=12 if c in ('Idle', 'Stunned') else fps, **{k: v for k, v in kw.get(c, {}).items()})
    if walk: q = Rig.of(walk, keep=kw.get('keep'), bind=kw.get('bind')); q.take('Walk', fps=fps); G.clips['Walk'] = (q.clips['Walk'][0], [Pose(G, np.concatenate([p.d, np.tile(np.eye(3), (len(G.names) - len(p.d), 1, 1))]), np.concatenate([p.t, np.zeros((len(G.names) - len(p.t), 3))])) for p in q.clips['Walk'][1]]); [fn(p, i / (len(G.clips['Walk'][1]) - 1), 'Walk') for i, p in enumerate(G.clips['Walk'][1])]
@creature
def bone_knight_m(out):
    """Impaled Knight: died on a stake on this field, got up again, took the stake along"""
    b = curl(62, 66); G = Rig.of('skeleton_m', bind=b); p = G.p
    for n, s_, z in (('Sf', 1, .125), ('Sb', -1, -.135)):
        for i, x in enumerate((-.10, .10)): G.chain(f'{n}{i}_', 'Hips', [(x, .99, z), (x * 1.2, .78, z + .04 * s_), (x * 1.3, .55, z + .055 * s_)], .02, 1, 1.2, .012, None, (0, 0, s_))
        G.tie(f'{n}0_', f'{n}1_')
    for q in ('Left', 'Right'): G.cap(q + 'UpLeg', q + 'Leg', .062)
    P = [taken(G, 6000, focus=[(V(0, 1.62, .0), .15, 1.7)], part='bone', step=.0022)]; hd = P[0].v[P[0].W[:, G.ix['Head']] > .6]; lo, hi = hd.min(0), hd.max(0); c = (lo + hi) / 2; r = (hi - lo) / 2
    A_ = armor(G, w=.96, skip='hand paul legs tass fauld', tris=.8); cu = A_[0]; P += A_[:2]
    C = Clay('LeftArm', 'plate', .0); a = p('LeftArm'); d = unit(p('LeftForeArm') - a); C.ell(a + V(.01, .005, 0), (.105, .092, .108), R=rot(z=-24)); C.shell(.005); C.plane(a + d * .055, d); C.plane(a - V(0, .05, 0), (-.3, -1, 0)); C.noise(.008, 26, 3); C.cone(a + V(.05, .02, .09), .022, .010, .05, o=CUT, R=rot(x=80)); P.append(clay(G, C, .005, 420, run=0, crease=50))
    C = Clay('Head', 'plate', .0); C.ell(c + V(0, r[1] * .30, -.008), (r[0] * 1.30, r[1] * .92, r[2] * 1.24)); C.shell(.0045); C.plane(c + V(0, r[1] * .10, 0), (0, -1, .10)); C.ring(c + V(0, r[1] * .14, -.006), (r[0] * 1.36, r[2] * 1.30), .012, .010, 'Head', 'trim', R=rot(x=-5), r_=.003); C.ring(c + V(0, r[1] * .08, -.004), (r[0] * 1.62, r[2] * 1.55), .030, .004, 'Head', 'plate', R=rot(x=-5), r_=.003, slope=-.3); C.cap(c + V(0, r[1] * 1.2, .06), c + V(0, r[1] * 1.1, -.09), .010, .007, k=.012); C.cone(c + V(.06, r[1] * .95, .05), .014, .022, .05, o=CUT, R=rot(z=-40, x=30)); C.box(c + V(-.10, .02, .08), (.05, .03, .03), o=CUT, R=rot(y=30, z=20), r=.004, k=.004); P.append(clay(G, C, .0044, 800, run=0, crease=48))
    C = Clay('LeftLeg', 'plate', .0); L_, K_ = p('RightLeg'), p('RightFoot'); limb(C, L_, K_, .10, .92, .056, .042, 'RightLeg', lip=.006); C.ell(L_ + V(0, .005, .02), (.050, .058, .050), 'RightLeg', k=.01); C.noise(.004, 30, 5); L2 = p('LeftLeg'); C.ell(L2 + V(0, .0, .022), (.050, .054, .048), 'LeftLeg'); P.append(clay(G, C, .005, 420, run=0))
    M = Clay('Hips', 'mail', .02); M.cone((0, .955, H_z(G) + .0), .172, .140, .085, 'Hips', sz=.84); i = len(M.o); M.cap(p('LeftUpLeg') + V(.01, 0, 0), p('LeftUpLeg') * .72 + p('LeftLeg') * .28, .095, .100, 'LeftUpLeg', k=.05); M.mirror(i); M.plane((0, .845, 0), (0, -1, 0)); M.noise(.02, 24, 3); P.append(clay(G, M, .006, 700, .02, 3, lambda X: .004 * (fbm(X, 40, 3, 2) - .5)))
    M = Clay('RightArm', 'mail', .02); a, f = p('RightArm'), p('RightForeArm'); M.ell(a, (.068, .066, .068)); M.cap(a, a * .45 + f * .55, .062, .050, k=.03); M.noise(.02, 26, 8); P.append(clay(G, M, .006, 320, run=0)); B_ = Clay('Hips', 'belt', .0); B_.ring((0, 1.02, H_z(G)), (.160, .135), .008, .020, r_=.003); B_.box((0, 1.02, H_z(G) + .142), (.026, .026, .006), part='trim', r=.004); P.append(clay(G, B_, .005, 260, run=0))
    e = unit(V(.10, -.16, 1)); m0 = V(.035, 1.245, p('Spine2')[2]); C = Clay('Spine2', 'wood', .004); C.cone(m0 + e * .02, .026, .031, .30, R=np.stack([unit(np.cross(e, [0, 1, 0])), e, np.cross(unit(np.cross(e, [0, 1, 0])), e)], 1), r=.004); C.noise(.007, 34, 4)
    for k in range(5): a = k * 1.257; u = m0 + e * .32 + V(math.cos(a), math.sin(a), 0) * .013; C.cap(u - e * .05, u + e * (.03 + .035 * (k * 7 % 3)), .012, .0015)
    u = m0 - e * .28; C.cap(u, u - e * .12, .024, .002, k=.004); P.append(clay(G, C, .005, 420, run=0, crease=45)); r1 = np.random.RandomState(5).rand(40)
    for n, s_, z, q in (('Sf', 1, .150, 0), ('Sb', -1, -.160, 10)): P.append(cloth(G, [f'{n}0_', f'{n}1_'][::s_], 2, (8, 8), lambda u, t: V(s_ * (u - .5) * (.25 + .055 * t), 1.01 - .235 * (t - (.75 * r1[q + int(u * 7 + .5)] ** 1.4 if t > 1.95 else 0)), z + s_ * (.030 * t - .05 * (2 * u - 1) ** 2 * (1 - .2 * t) + .008 * math.sin(u * 15 + t * 2))), 'coat', top='Hips'))
    def feel(q, t, c):
        if c == 'Death': return
        w = 1. if c in ('Idle', 'Walk', 'Run', 'Stunned') else .4; q.rot('Spine1', x=5 * w, z=-7 * w); q.rot('Head', z=11 * w + (5 * S(t, 2) if c == 'Idle' else 0), x=4 * w)
    soldier(G, feel, bind=b); G.swing(LOOPS, {'Run': 5., 'Walk': 1.2}); ontop(G, P, list(G.clips), 'Hips')
    def paint(s):
        X = s.X; y = X[:, 1]; n = fbm(X, 10, 3, 4)
        if s.part == 'bone': p_bone(s, (34, 30, 24), (124, 112, 88), (196, 184, 150), 4); s.col = mix(s.col, c8(44, 38, 28), .7 * sm(.55, .05, y + .1 * (n - .5))); s.col = mix(s.col, c8(52, 60, 38), .5 * sm(.60, .72, fbm(X, 12, 9, 3))); q = np.linalg.norm(np.stack([np.abs(X[:, 0]) - .030, y - (c[1] - r[1] * .06), (X[:, 2] - (c[2] + r[2] * .62)) * .7], 1), axis=1); s.col = mix(s.col, c8(8, 10, 14), .8 * sm(.028, .016, q)); glowat(s, .5 * sm(.024, .008, q), (90, 180, 255))
        elif s.part == 'eye': s.col[:] = c8(170, 220, 255); glowat(s, np.ones(s.n), (150, 215, 255))
        elif s.part in ('plate',) or s.part == 'trim':
            p_steel(s, (16, 16, 18), (56, 56, 58), (118, 116, 111), 5, .4, .75); w = s.is_('trim'); s.col = mix(s.col, s.col * [1.15, .95, .62], w * .7); q = np.linalg.norm(np.cross(X - m0, e), axis=1); s.col = mix(s.col, c8(26, 8, 8), sm(.075, .034, q) * (s.piece is cu) * .85); blood(s, .5 * sm(.05, .02, np.abs(X[:, 0] - .035)) * (y < 1.24) * (y > 1.06) * (X[:, 2] > 0) * sm(.5, .6, fbm(X * [1, .2, 1], 60, 4)) * (s.piece is cu), 3, (40, 12, 10))
        elif s.part == 'mail': u = np.arctan2(X[:, 0], X[:, 2]) * 21; q = np.sin(u * 4.2) * np.sin(y * 560 + np.cos(u * 2.1) * .6); s.col = ramp(np.clip(.42 + .30 * q + (n - .5) * .7 - .4 * s.cc, 0, 1), (0, (14, 14, 15)), (.5, (62, 60, 58)), (1, (138, 134, 126))); ru = sm(.42, .66, fbm(X, 14, 8, 4)); s.col = mix(s.col, c8(104, 56, 30) * (.6 + .5 * np.clip(q, 0, 1))[:, None], ru * .75); s.hgt = .0016 * q; s.rough[:] = .6; s.metal[:] = .35
        elif s.part == 'belt': p_leather(s); s.col = mix(s.col, c8(130, 104, 54), s.is_('trim'))
        elif s.part == 'wood': p_wood(s, (24, 18, 13), (74, 58, 42), (134, 110, 82), 3, e); s.col = mix(s.col, c8(150, 120, 86), sm(.30, .33, (X - m0) @ e) * .6); q = np.abs((X - m0) @ e); blood(s, .85 * sm(.17, .11, q + .04 * (n - .5)), 4, (44, 12, 10))
        elif s.part == 'coat': p_cloth(s, (24, 12, 14), (78, 28, 30), (128, 62, 54), 850, 3, 1.); s.col = mix(s.col, c8(150, 134, 100) * .8, .6 * sm(.012, .008, np.abs(np.abs(X[:, 0]) - .018 - .0)) * (y > .72)); s.col = mix(s.col, c8(50, 42, 32), .7 * sm(.75, .52, y + .1 * (n - .5)))
    for m in (1, -1): P.append(rigid(G, (ico_(1)[0] * .0095 + V(m * .030, c[1] - r[1] * .06, c[2] + r[2] * .60), ico_(1)[1]), 'Head', 'eye', 1, 180))
    return save(G, P, paint, 'bone_knight_m', 2048, 1024, out=out, dark=.28)
def H_z(G): return G.p('Hips')[2]
@creature
def gargoyle_m(out):
    """a stone demon off the castle's ledges. Perch: a statue. Wake: it stretches and the stone cracks"""
    G = Rig(); B = G.bone; B('Root', None, (0, 0, 0)); B('Hips', 'Root', (0, .98, -.02)); B('Spine', 'Hips', (0, 1.09, -.02)); B('Spine1', 'Spine', (0, 1.23, -.025)); B('Spine2', 'Spine1', (0, 1.39, -.035)); B('Neck', 'Spine2', (0, 1.60, .02)); B('Head', 'Neck', (0, 1.70, .09)); B('Jaw', 'Head', (0, 1.690, .125))
    G.pair('Shoulder', 'Spine2', (.07, 1.55, .0)); G.pair('Arm', 'Shoulder', (.245, 1.53, -.03)); G.pair('ForeArm', 'Arm', (.47, 1.25, -.05)); G.pair('Hand', 'ForeArm', (.665, .965, .0)); G.pair('UpLeg', 'Hips', (.115, .95, -.02)); G.pair('Leg', 'UpLeg', (.16, .60, .12)); G.pair('Foot', 'Leg', (.15, .28, -.13)); G.pair('ToeBase', 'Foot', (.16, .05, .01))
    WA, WF, WT = (.10, 1.56, -.15), (.42, 1.98, -.32), (.78, 1.86, -.36); FT = [((1.12, 1.80, -.38), (1.42, 1.52, -.42)), ((1.00, 1.55, -.42), (1.16, 1.14, -.48)), ((.80, 1.46, -.44), (.82, 1.00, -.50))]
    G.pair('WArm', 'Spine2', WA); G.pair('WFore', 'WArm', WF)
    for k, (m, t) in enumerate(FT): G.pair(f'WF{k}a', 'WFore', WT); G.pair(f'WF{k}b', f'WF{k}a', m)
    TP = [(0, .97, -.15), (0, .82, -.30), (0, .60, -.40), (0, .36, -.46), (0, .16, -.58)]
    for k in range(4): B(f'Tail{k}', f'Tail{k-1}' if k else 'Hips', TP[k])
    C = Clay(k=.04); C.ell((0, .98, -.02), (.145, .115, .115), 'Hips').ell((0, 1.12, -.01), (.130, .12, .10), 'Spine').ell((0, 1.26, -.01), (.160, .13, .125), 'Spine1').ell((0, 1.42, -.02), (.215, .155, .155), 'Spine2', k=.06).ell((0, 1.52, -.09), (.19, .10, .12), 'Spine2', k=.05); C.poly([(0, 1.52, -.01), (0, 1.63, .03), (0, 1.70, .07)], [.105, .085, .075], bone='Neck')
    C.ell((0, 1.755, .095), (.082, .078, .095), 'Head', k=.02).ell((0, 1.712, .165), (.062, .045, .060), 'Head', k=.03).ell((0, 1.772, .172), (.074, .018, .034), 'Head', k=.015).ell((0, 1.728, .222), (.024, .020, .020), 'Head', k=.015); i = len(C.o)
    C.ell((.034, 1.748, .190), (.024, .015, .022), 'Head', 'socket', k=.008, o=CUT); C.cap((.045, 1.715, .170), (.075, 1.735, .10), .020, .018, 'Head', k=.015); C.ell((.010, 1.722, .240), (.005, .006, .008), 'Head', 'socket', k=.003, o=CUT); C.poly([(.075, 1.755, .07), (.125, 1.785, .03), (.165, 1.835, -.02)], [.022, .018, .003], bone='Head', k=.012, sz=.5, side=(0, 1, .4)); C.poly([(.045, 1.815, .10), (.085, 1.885, .06), (.110, 1.935, -.04), (.105, 1.955, -.15)], [.032, .027, .018, .003], bone='Head', part='horn', k=.008)
    C.ell((.098, 1.45, .085), (.100, .072, .055), 'Spine2', k=.02); C.ell((.040, 1.30, .100), (.037, .036, .022), 'Spine1', k=.012); C.ell((.038, 1.215, .095), (.035, .034, .022), 'Spine1', k=.012); C.ell((.036, 1.135, .085), (.032, .034, .020), 'Spine', k=.012); C.cap((.05, 1.58, -.03), (.21, 1.555, -.04), .058, .060, 'LeftShoulder')
    C.ell((.258, 1.525, -.03), (.090, .090, .090), 'LeftArm', k=.03); C.cap((.26, 1.50, -.03), (.465, 1.255, -.05), .070, .050, 'LeftArm', k=.02); C.ell((.36, 1.395, -.01), (.050, .085, .050), 'LeftArm', k=.02, R=rot(z=39)); C.cap((.47, 1.25, -.05), (.66, .972, -.002), .054, .034, 'LeftForeArm', k=.012); C.ell((.525, 1.175, -.035), (.057, .095, .057), 'LeftForeArm', k=.02, R=rot(z=34)); C.poly([(.470, 1.245, -.09), (.500, 1.26, -.150), (.525, 1.30, -.19)], [.026, .018, .003], bone='LeftForeArm', k=.01); H_ = hand_(C, G, 'Left', .185, 1.18, 26, 13, .065)
    C.cap((.120, .94, -.02), (.16, .61, .105), .112, .066, 'LeftUpLeg', k=.05); C.ell((.14, .80, .05), (.070, .130, .070), 'LeftUpLeg', k=.02); C.ell((.162, .605, .125), (.048, .048, .040), 'LeftLeg', k=.012); C.cap((.16, .60, .105), (.15, .29, -.115), .060, .034, 'LeftLeg', k=.02); C.ell((.155, .49, -.015), (.044, .100, .058), 'LeftLeg', k=.02, R=rot(x=38)); C.cap((.15, .28, -.125), (.16, .07, .0), .037, .034, 'LeftFoot', k=.015); C.ell((.16, .055, .04), (.056, .040, .068), 'LeftToeBase', k=.02)
    for x in (.115, .16, .205): C.cap((.16 + (x - .16) * .7, .040, .06), (x, .028, .130 - 6 * (x - .16) ** 2), .027, .022, 'LeftToeBase', k=.008)
    C.cap((.05, 1.50, -.12), WA, .06, .05, 'Spine2', k=.03); C.cap(WA, WF, .048, .034, 'LeftWArm', k=.03); C.ell(np.array(WA) * .6 + np.array(WF) * .4, (.045, .10, .05), 'LeftWArm', k=.03, R=rot(z=-38)); C.cap(WF, WT, .036, .028, 'LeftWFore', k=.015); C.poly([WF, V(.41, 2.06, -.30), V(.40, 2.13, -.24)], [.032, .020, .002], bone='LeftWFore', k=.012)
    C.mirror(i)
    for k in range(4): C.cap(TP[k], TP[k + 1], (.062, .046, .035, .026)[k], (.046, .035, .026, .014)[k], f'Tail{k}', k=.02)
    C.box((0, .155, -.590), (.045, .055, .012), 'Tail3', k=.01, R=rot(x=40, z=45), r=.004); C.ell((0, 1.700, .175), (.046, .012, .060), 'Head', 'mouth', k=.006, o=CUT); sp = spline([(0, 1.0, -.135), (0, 1.13, -.115), (0, 1.27, -.140), (0, 1.42, -.180), (0, 1.55, -.175), (0, 1.66, -.03)], 11)
    for k, q in enumerate(sp): C.poly([q, q + V(0, .012, -.035), q + V(0, .040, -.055)], [.020, .014, .002], bone='Hips' if q[1] < 1.05 else 'Spine' if q[1] < 1.16 else 'Spine1' if q[1] < 1.31 else 'Spine2' if q[1] < 1.58 else 'Neck', k=.010)
    def bump(X): a, b, i_ = cells(X, 15, 3); c = ridge(X, 7, 5, .02, 3); return .005 * (fbm(X, 42, 3, 3) - .5) * 2 + .003 * (i_ - .5) - .006 * c
    P = [clay(G, C, .0062, 7600, .028, 4, bump, focus=[(V(0, 1.76, .12), .16, 1.8)], part='stone', crease=45)]; P += both(G, H_, part='claw'); J = Clay('Jaw', 'stone', .012); J.poly([(.050, 1.695, .11), (.036, 1.665, .165), (0, 1.655, .200), (-.036, 1.665, .165), (-.050, 1.695, .11)], [.020, .021, .022, .021, .020], k=.01).ell((0, 1.672, .150), (.036, .014, .045)); P.append(clay(G, J, .0035, 420, dens=1.8, run=0))
    for m in (1, -1):
        P.append(rigid(G, (ico_(1)[0] * [.0125, .008, .010] @ rot(z=-14 * m).T + V(m * .034, 1.746, .180), ico_(1)[1]), 'Head', 'eye', 1.4, 180))
        for x, z, l, b_, y, s_ in ((.030, .195, .030, 'Head', 1.700, -1), (.016, .212, .016, 'Head', 1.700, -1), (.040, .170, .018, 'Head', 1.702, -1), (.034, .180, .040, 'Jaw', 1.672, 1), (.012, .206, .016, 'Jaw', 1.668, 1)): P.append(rigid(G, tube([(m * x, y, z), (m * x * 1.05, y + s_ * l * .6, z + .004), (m * x, y + s_ * l, z)], [.0062, .0052, .0006], 5), b_, 'tooth', 1.5))
    for x in (.115, .16, .205): z = .130 - 6 * (x - .16) ** 2; P += both(G, [('LeftToeBase', [(x, .034, z + .008), (x * 1.01, .038, z + .032), (x * 1.02, .010, z + .060)], .016)])
    for m, W_ in ((1, 'Left'), (-1, 'Right')):
        q3 = lambda a: np.array(a) * [m, 1, 1]
        for k, (a, b) in enumerate(FT): a, b, w = q3(a), q3(b), q3(WT); P.append(rigid(G, tube([w, (w + a) / 2 + [0, .02, 0], a], [.026, .020, .019], 6), W_ + f'WF{k}a', 'bonew')); P.append(rigid(G, tube([a, (a + b) / 2 + [0, .01, 0], b, b + (b - a) * .10], [.019, .014, .008, .001], 6), W_ + f'WF{k}b', 'bonew'))
        def line(Q):
            def f(u): q = u * 2; a = min(int(q), 1); r = q - a; X = np.array(Q[a][0]) * (1 - r) + np.array(Q[a + 1][0]) * r; W = np.zeros(len(G.names)); bl = (max(0, r - .75) * 2 if a == 0 else max(0, .25 - r) * 2); nm = lambda b: b if b in G.ix else W_ + b; W[G.ix[nm(Q[a + 1][1])]] += 1 - bl; W[G.ix[nm(Q[2][1] if a == 0 else Q[1][1])]] += bl; return X, W
            return f
        E_ = [line([(WT, 'WFore'), (a, f'WF{k}a'), (b, f'WF{k}b')]) for k, (a, b) in enumerate(FT)]; inner = line([(WF, 'WArm'), (V(.36, 1.52, -.33), 'WArm'), (V(.34, 1.10, -.34), 'WArm')]); body = line([(V(.10, 1.60, -.17), 'Spine2'), (V(.10, 1.38, -.17), 'Spine2'), (V(.09, 1.12, -.13), 'Spine1')])
        for A_, B_, nu, nv, sag, sc in ((E_[0], E_[1], 7, 5, -.04, .16), (E_[1], E_[2], 7, 5, -.04, .16), (E_[2], inner, 7, 5, -.04, .14), (inner, body, 7, 4, -.03, .12)):
            X = np.zeros((nu, nv, 3)); W = []; rr = np.random.RandomState(nu * 3 + nv).rand(nv)
            for r in range(nu):
                for c in range(nv): u, t = r / (nu - 1), c / (nv - 1); x1, w1 = A_(u); x2, w2 = B_(u); e = 4 * t * (1 - t); x = x1 * (1 - t) + x2 * t; x0 = A_(0)[0] * (1 - t) + B_(0)[0] * t; x = x + (x0 - x) * (sc * e * u ** 2.2 + (.10 * rr[c] * e if u > .95 else 0)); x[2] += sag * e * math.sin(math.pi * min(u, .8)); X[r, c] = x * [m, 1, 1]; W.append(w1 * (1 - t) + w2 * t)
            q = sheet(X); fr = facen(q[0], q[1])[:, 2].sum() > 0; P.append(Piece(q[0], q[1] if fr else q[1][:, ::-1], np.array(W), 'wing', st=q[2], back=True, crease=85, dens=.7))
    A = Actor(G, sp=(22, 0, 0), nk=(-20, 0, 0), hip=(0, -.10, -.02)); K = lambda t, *k: float(keys(t, *k)) if not isinstance(k[0], (int, float)) else float(k[0])
    def wings(p, f, beat=0., lift=0.):
        """f 0 spread .. 1 folded on the back"""
        for m, q in ((1, 'Left'), (-1, 'Right')):
            p.rot(q + 'WArm', z=m * (lift + beat + 22 * f), y=m * 48 * f, x=-10 * f); p.rot(q + 'WFore', z=m * (beat * .5 - 88 * f), y=m * (22 * f))
            for k in range(3): p.rot(q + f'WF{k}a', z=m * (beat * .5 - (42 - 26 * k) * f), y=m * 6 * f * k); p.rot(q + f'WF{k}b', z=m * (beat * .4 - (14 - 10 * k) * f))
    def tail(p, t, a=8, k=1, up=0): [p.rot(f'Tail{i}', y=a * (1 + .5 * i) * S(t, k, -.12 * i), x=up * (.4 + .3 * i)) for i in range(4)]
    def ext(t, f, beat=0., jaw=6, ta=8, lift=0., up=0):
        def g(p): wings(p, float(f), float(beat), float(lift)); tail(p, t, ta, 1, up); p.rot('Jaw', x=float(jaw))
        return g
    st = dict(fl=(.07, 0, .10, 0, 16), fr=(.09, 0, -.12, 6, 26)); g_ = dict(L=(.30, -.76, .32), R=(.32, -.70, .38), lp=(.8, 0, -.8), rp=(.8, 0, -.8), lw=(18, 0), rw=(18, 0))
    A.go('Idle', 4., lambda t: dict(g_, **st, hip=(.015 * S(t), -.10 + .010 * S(t, 2), -.02), hr=(4, 0, 0), sp=(22 + 2.5 * S(t, 2, .1), 4 * S(t, 1, .1), 0), nk=(-20, 16 * S(t, 1, .4), 4 * S(t, 1, .2)), more=ext(t, .92 + .05 * S(t, 2, .2), 0, 6 + 3 * S(t, 2))), 18)
    def gait(step, lft, g, lean, h, arms, secs):
        def f(t): a, b = stride(t + .25, step, lft, g), stride(t + .75, step, lft, g); return dict(hip=(.025 * S(t, 1, .25), h + .022 * S(t, 2, .1), 0), hr=(8, 9 * S(t), 3 * S(t, 1, .25)), sp=(lean, -14 * S(t), 0), nk=(-lean, 5 * S(t), 0), L=(.34, -.70, .20 + arms * S(t)), R=(.34, -.70, .20 - arms * S(t)), lp=(.8, 0, -.8), rp=(.8, 0, -.8), lw=(18, 0), rw=(18, 0), fl=(.04, a[0], a[1], a[2] * .7, 8), fr=(.04, b[0], b[1], b[2] * .7, 8), more=ext(t, .84 + .08 * S(t, 2, .3), 0, 9, 12))
        return f
    A.go('Walk', 1.1, gait(.70, .11, .6, 22, -.10, .24, 1)); A.go('Run', .62, gait(1.20, .22, .42, 34, -.14, .42, 1), 30); claw_clips(G, A, hunch=20, low=-.10, step=.5, names='Slash Stab Smash Punch Block Dodge Impact Stunned Death Lunge'); FW = dict(Slash=((0, .9), (.14, .1), (.45, .1), (.8, .8), (1, .9)), Stab=((0, .5), (.08, .2), (.5, .7), (1, .5)), Smash=((0, .9), (.24, .0), (.5, .1), (.85, .85), (1, .9)), Punch=((0, .9), (.3, .0), (.55, .15), (.85, .85), (1, .9)), Block=((0, .9), (.4, .35), (1, .32)), Dodge=((0, .9), (.4, .1), (1, .9)), Impact=((0, .9), (.2, .3), (1, .9)), Stunned=((0, .78), (1, .78)), Death=((0, .9), (.12, .1), (.4, .5), (.62, .12), (1, .10)), Lunge=((0, .9), (.25, .55), (.38, .0), (.54, .05), (.7, .5), (1, .9)))
    BT = dict(Smash=((0, 0), (.24, 26), (.42, -24), (1, 0)), Lunge=((0, 0), (.25, 24), (.42, -26), (.54, 14), (1, 0)), Punch=((0, 0), (.3, 16), (.5, -14), (1, 0)), Dodge=((0, 0), (.2, 24), (.45, -26), (1, 0)), Slash=((0, 0), (.14, 12), (.3, -10), (1, 0)))
    for c, k in FW.items():
        PS = G.clips[c][1]
        for i, p in enumerate(PS): t = i / (len(PS) - 1); wings(p, K(t, *k), K(t, *BT[c]) if c in BT else 0, -20 * ease((t - .4) / .25) if c == 'Death' else 0); tail(p, t, 10 if c == 'Stunned' else 6, 1, -14 * ease((t - .4) / .25) if c == 'Death' else 0)
    perch = dict(hip=(0, -.40, -.16), hr=(26, 0, 0), sp=(30, 0, 0), nk=(-28, 14, 0), gl=(.135, .115, .24, 4, 14), gr=(.135, .115, .24, 4, 14), L=None, R=None, lp=(.9, .3, -.7), rp=(.9, .3, -.7), fl=(.12, 0, .02, 0, 24), fr=(.12, 0, .02, 0, 24)); A.go('Perch', 2., lambda t: dict(perch, more=lambda p: (wings(p, .80, 0, 6), [p.rot(f'Tail{i}', y=26, x=-12) for i in range(4)], p.rot('Jaw', x=16))), 2)
    def wake(p, t):
        """out of the statue: a jolt, up, wings wide, then on guard"""
        a = Pose(G); A.pose(a, **perch); wings(a, .80, 0, 6); [a.rot(f'Tail{i}', y=26, x=-12) for i in range(4)]; a.rot('Jaw', x=16); b = Pose(G); r = dict(g_, **st); r.update(hip=(0, .0, -.02), sp=(-14, 0, 0), nk=(-26, 0, 0), L=(.80, .10, .15), R=(.80, .16, .10), lw=(-20, 0), rw=(-20, 0)); A.pose(b, **r); wings(b, .0, 10); tail(b, t, 14); b.rot('Jaw', x=40); c = G.clips['Idle'][1][0]; j = twitch(t, (.10, .02, 1), (.18, .02, -1), (.25, .015, 1)); a.rot('Neck', y=7 * j, z=5 * j); a.rot('LeftShoulder', z=6 * j); p.d[:] = a.d; p.t[:] = a.t; p.toward(b, ease((t - .26) / .26)); p.toward(c, ease((t - .66) / .32))
    G.clip('Wake', 1.6, wake, 24); ontop(G, P, [c for c in G.clips if c != 'Perch'], 'Hips', down=('Death',))
    def paint(s):
        X, N = s.X, s.N; y = X[:, 1]; n = fbm(X, 5, 3, 5); m = fbm(X, 60, 5, 3); g = fbm(X, 420, 9, 2)
        if s.part in ('stone', 'wing', 'bonew', 'claw', 'tooth'):
            t = np.clip(.46 + (n - .5) * 1.1 + (m - .5) * .5 + (g - .5) * .5 + .5 * s.cv - .6 * s.cc, 0, 1); s.col = ramp(t, (0, (28, 29, 33)), (.5, (88, 89, 93)), (1, (164, 163, 158))); a, b_, i_ = cells(X, 330, 4); s.col = mix(s.col, c8(30, 30, 34), sm(.35, .2, a) * (i_ > .72) * .5); s.col = mix(s.col, c8(186, 184, 176), sm(.35, .2, a) * (i_ < .16) * .5); s.rough[:] = .92; s.hgt = (g - .5) * .0010 + (m - .5) * .003; st_ = sm(.5, .7, fbm(X * [1, .10, 1], 24, 6, 3)) * sm(-.4, .3, -N[:, 1] + .3); s.col *= (1 - .35 * st_)[:, None]
            up = sm(.10, .6, N[:, 1] + .7 * (n - .5)) * sm(.50, .60, fbm(X, 13, 11, 4) + .10 * s.cc); mo = up * (.9 if s.part == 'stone' else .55 * (s.part != 'claw')); s.col = mix(s.col, ramp(m, (.3, (30, 42, 20)), (.7, (92, 104, 48))), mo * .85); s.hgt += mo * .002 * m; li = sm(.62, .66, fbm(X, 26, 15, 3)) * (1 - up); s.col = mix(s.col, c8(150, 152, 128), li * .35)
            w = {'stone': .020, 'wing': .014}.get(s.part, 0)
            if w: cr = ridge(X, 7, 5, w, 3) if s.part == 'stone' else ridge(X, 6, 7, w, 3, .02); fi = np.maximum(cr, ridge(X, 16, 21, .012, 3) * sm(.5, .62, fbm(X, 4, 23, 2)) * .8); s.col = mix(s.col, c8(16, 12, 12), sm(.05, .5, fi) * .85); s.hgt -= .004 * sm(.1, .7, fi); hot = sm(.50, .62, fbm(X, 3.6, 31, 3) + .16 * np.exp(-((y - 1.40) / .22) ** 2) * (np.abs(X[:, 0]) < .2) + .10 * (y > 1.66)); glowat(s, sm(.45, 1., fi) * hot * (1 if s.part == 'stone' else .6), (255, 96, 20)); s.glow = np.where((s.is_('mouth') > .5)[:, None], c8(200, 60, 12) * .7, s.glow)
            if s.part == 'stone': glowat(s, .30 * sm(.032, .012, np.linalg.norm(np.stack([np.abs(X[:, 0]) - .034, y - 1.747, X[:, 2] - .186], 1), axis=1)), (255, 90, 16)); s.col = mix(s.col, c8(20, 12, 10), .8 * s.is_('socket'))
            if s.part in ('claw', 'tooth'): s.col *= .8
        elif s.part == 'eye': s.col[:] = c8(255, 150, 50); glowat(s, np.ones(s.n), (255, 130, 30))
    return save(G, P, paint, 'gargoyle_m', 2048, 1024, out=out, dark=.28)
def Model_(name):
    """a weapon of the game as plain points and triangles"""
    g = Glb(f'{MODELS}/{name}.glb'); j = g.j; vs = []; fs = []; o = 0; W = {}
    def walk(i, M): W[i] = M @ trs(j['nodes'][i]); [walk(c, W[i]) for c in j['nodes'][i].get('children', [])]
    [walk(r, np.eye(4)) for r in j['scenes'][0]['nodes']]
    for i, n in enumerate(j['nodes']):
        if 'mesh' in n:
            for q in j['meshes'][n['mesh']]['primitives']: v = g.get(q['attributes']['POSITION']).astype(float); vs.append(v @ W[i][:3, :3].T + W[i][:3, 3]); fs.append(g.get(q['indices']).reshape(-1, 3).astype(int) + o); o += len(v)
    v, f = np.concatenate(vs), np.concatenate(fs); u, inv = np.unique(np.round(v, 5), axis=0, return_inverse=True); v, f = reduce_(u, inv.ravel()[f], 1400); return v, f, np.zeros((len(v), 2))
def harness(out, name='living_armor_m', VI=(170, 90, 255), w=1.12, helm='horns', steel=((13, 13, 18), (52, 52, 63), (128, 128, 146)), rust=0, trim=((30, 20, 12), (104, 78, 44), (190, 156, 96)), cape=((14, 9, 20), (42, 28, 58), (86, 64, 108)), mark=(110, 84, 50), hammer=False, lantern=False, keyring=False, grow=1.):
    """Living Armor: the harness walks, nobody is in it. Cold violet fire where a man should be"""
    b = curl(62, 66); G = Rig.of('player_m', bind=b); p = G.p; hz = H_z(G); z0 = p('Spine2')[2]
    for i, x in enumerate((-.075, .075)): G.chain(f'Cl{i}_', 'Hips', [(x, .98, hz - .165), (x * 1.2, .74, hz - .215), (x * 1.35, .46, hz - .24)], .02, 1, 1.2, .012, None, (0, 0, -1))
    G.tie('Cl0_', 'Cl1_'); [G.cap(q + 'UpLeg', q + 'Leg', .08) for q in ('Left', 'Right')]; G.chain('Fl', 'Head', [(0, 1.74, -.02), (0, 1.84, -.07), (0, 1.90, -.16), (0, 1.90, -.26)], .10, -.25, 1.6, .0, [])
    P = armor(G, w=w, flute=.0040, nfl=18, gap=.07, tris=.92); cu = P[0]
    F = Clay(part='fire', k=.02)                                            # what is in there instead of a man
    F.poly([(0, 1.36, z0), (0, 1.50, z0 + .02), (0, 1.60, z0 + .035)], [.078, .058, .062], bone='Neck'); helm != 'none' and F.ell((0, 1.64, .005), (.068, .085, .074), 'Head'); F.ell((0, 1.05, hz + .01), (.132, .05, .110), 'Spine'); i = len(F.o)
    for a, c_, r0, r1, n in (('Arm', 'ForeArm', .040, .034, 'Arm'), ('ForeArm', 'Hand', .036, .028, 'ForeArm'), ('UpLeg', 'Leg', .062, .042, 'UpLeg'), ('Leg', 'Foot', .044, .032, 'Leg')): F.cap(p('Left' + a), p('Left' + c_), r0, r1, 'Left' + n)
    F.mirror(i); P.append(clay(G, F, .007, 900, .02, 3, lambda X: .010 * (fbm(X * [1, .4, 1], 26, 3, 3) - .5), dens=.5))
    C = Clay('Head', 'plate', .0); c = V(0, 1.655, .004); C.ell(c + V(0, .030, 0), (.118, .125, .140)); C.cone(c + V(0, -.075, .0), .112, .117, .085, sz=1.14, k=.02); C.cap(c + V(0, .02, .135), c + V(0, -.12, .118), .030, .018, k=.03); C.shell(.005); C.plane(c + V(0, -.140, 0), (0, -1, -.15)); C.box(c + V(0, .008, .15), (.088, .0085, .07), o=CUT, r=.003, R=rot(x=4)); i = len(C.o)
    for k in range(4): C.box(c + V(.028 + .018 * k, -.055 - .004 * k, .15), (.0042, .030, .07), o=CUT, r=.002, R=rot(y=14 + 9 * k))
    C.mirror(i); C.poly([c + V(0, .02, .145), c + V(0, .11, .10), c + V(0, .162, .0), c + V(0, .12, -.12), c + V(0, .0, -.148)], [.008, .012, .016, .013, .008], part='trim', k=.006); C.ring(c + V(0, .026, .0), (.123, .143), .005, .006, 'Head', 'trim', R=rot(x=4), r_=-1); C.ring(c + V(0, -.135, .004), (.118, .134), .007, .008, 'Head', 'trim', R=rot(x=-8), r_=-1)
    if helm == 'horns':
        for m in (1, -1): C.poly([c + V(m * .112, .055, -.01), c + V(m * .170, .090, -.02), c + V(m * .195, .165, -.03), c + V(m * .175, .240, -.01)], [.026, .021, .013, .002], part='horn', k=.004)
    if helm == 'hood':                                                      # no face at all: a hood beaten out of one sheet, a slot, a chain for a beard
        C = Clay('Head', 'plate', .0); C.ell(c + V(0, .045, -.010), (.150, .165, .175)); C.cap(c + V(0, .16, -.03), c + V(0, .235, -.16), .080, .020, k=.06); C.cone(c + V(0, -.10, .0), .200, .140, .110, k=.05, sz=1.05); C.shell(.007); C.plane(c + V(0, -.175, 0), (0, -1, -.1)); C.ell(c + V(0, .005, .175), (.082, .105, .060), o=CUT, k=.02); C.push(); C.ell(c + V(0, .0, .06), (.105, .13, .085)); C.shell(.005); C.plane(c + V(0, 0, .055), (0, 0, -1)); C.box(c + V(0, .025, .16), (.066, .011, .08), o=CUT, r=.003); [C.box(c + V(x, -.055, .16), (.0045, .035, .08), o=CUT, r=.002) for x in (-.03, -.01, .01, .03)]; C.do(POPU)
        for a in np.linspace(-2.6, 2.6, 13): C.ell(c + V(.198 * math.sin(a), -.160, .20 * math.cos(a)), (.010, .010, .010), part='trim', k=0)
    if helm == 'none':                                                      # cut clean off: a torn mail collar and the fire
        C = Clay('Neck', 'plate', .0); C.cone(c + V(0, -.140, .01), .085, .078, .045, sz=1.05); C.shell(.006); C.plane(c + V(0, -.105, 0), (.25, 1, .15)); C.plane(c + V(0, -.180, 0), (0, -1, 0)); C.noise(.010, 40, 3); C.ring(c + V(0, -.165, .01), (.092, .096), .007, .008, 'Neck', 'trim', r_=-1)
    P.append(clay(G, C, .0046, 1700 if helm != 'none' else 420, run=0, crease=48, dens=1.25)); S_ = Clay('LeftArm', 'trim', .004); a = p('LeftArm')
    for k, (y, z, l) in enumerate(((.088, .055, .085), (.100, .0, .115), (.088, -.055, .085))): e = unit(V(.55, .8, z * 6)); S_.cap(a + V(.030, y * .82, z), a + V(.030, y * .82, z) + e * l, .017, .001)
    S_.mirror(); P.append(clay(G, S_, .005, 200, run=0)); rr = np.random.RandomState(4).rand(20)
    P.append(cloth(G, ['Cl1_', 'Cl0_'], 2, (8, 9), lambda u, t: V((.5 - u) * (.24 + .07 * t), 1.0 - .27 * (t - (.7 * rr[int(u * 7 + .5)] ** 1.5 if t > 1.95 else 0)), hz - .150 - .045 * t + .05 * (2 * u - 1) ** 2 + .010 * math.sin(u * 16 + 2 * t)), 'cape', top='Hips'))
    if helm == 'horns':
        P.append(rigid(G, tube([(0, 1.735, .0), (0, 1.80, -.045), (0, 1.86, -.10), (0, 1.895, -.18), (0, 1.90, -.30)], [.020, .050, .062, .045, .003], 7, .5, (1, 0, 0)), 'Head', 'flame', .6)); q = P[-1]; q.W = np.zeros((len(q.v), len(G.names)))
        for i, x in enumerate(q.v): t = float(np.interp(-x[2], [.0, .07, .16, .26], [0, 1, 2, 3])); k = min(int(t), 2); q.W[i, G.ix[f'Fl{k}']] = 1
    if helm == 'none':
        for k in range(6): a = k * 1.05; d = V(math.sin(a), 0, math.cos(a)); P.append(rigid(G, tube([V(0, 1.50, .015) + d * .035, V(0, 1.58, .01) + d * .050, V(.012 * (k % 2), 1.635 + .025 * (k % 3), -.02) + d * (.030 + .02 * (k % 2)), V(-.02 * (k % 2), 1.69 + .05 * (k % 3), -.065) + d * .045], [.024, .030, .017, .001], 6, .7), 'Head', 'fire', .7))
    def held(q, L):
        '''things in the hand: made upright round the handle, z along it, then laid on the bone the way the client hangs weapons on it'''
        i = G.ix[q]; R = G.B[i]; M = R @ np.array([[0, 0, 1.], [1, 0, 0], [0, 1, 0]]); return [(np.asarray(v) @ M.T + G.pos[i], f, st) for v, f, st in L]
    if hammer:
        v_ = held('RightHand', [Model_('maul_titan')])[0][0]; i = G.ix['RightHand']; ax_ = np.linalg.svd(v_ - v_.mean(0), full_matrices=False)[2][0]; h_ = (v_ - G.pos[i]) @ ax_; ax_ = ax_ * (1 if h_.max() > -h_.min() else -1); h_ = (v_ - G.pos[i]) @ ax_; c0 = G.pos[i] + (lambda q: q - ax_ * (q @ ax_))(np.median(v_[np.abs(h_) < .15], 0) - G.pos[i]); hd_ = v_[h_ > h_.max() * .7]; fw = np.linalg.svd(hd_ - hd_.mean(0) - np.outer((hd_ - hd_.mean(0)) @ ax_, ax_), full_matrices=False)[2][0]; Rh = np.stack([np.cross(ax_, fw), ax_, fw], 1); L = Clay('RightHand', 'hammer', .0); at_ = lambda y, z=0., x=0.: c0 + Rh @ V(x, y, z)
        L.cap(at_(-.30), at_(.70), .016, .019); L.ell(at_(-.31), (.026, .026, .026), k=.01); L.box(at_(.66), (.085, .085, .150), R=Rh, r=.014, k=.01); [L.box(at_(.66, z), (.102, .102, .034), R=Rh, r=.010, k=.006) for z in (-.145, .145)]; [L.box(at_(.66, z), (.090, .090, .012), R=Rh, r=.004, part='trim') for z in (-.05, .05)]; L.cap(at_(.70), at_(.90), .030, .002, part='trim'); [L.ring(at_(y), (.024, .024), .006, .010, R=Rh, part='trim', r_=.003) for y in (-.18, .16, .40)]; [L.cone(at_(.66, z * .178, x), .022, .004, .016, R=Rh @ rot(x=90 * z), part='trim') for z in (-1, 1) for x in (-.05, .05)]; P.append(clay(G, L, .0062, 900, run=0, crease=45, dens=.9))
    if lantern:
        o = p('LeftHand') + unit(p('LeftHand') - p('LeftForeArm')) * .075 + V(0, -.05, 0); L = Clay('LeftHand', 'trim', .0); L.cap(o, o + V(0, -.07, 0), .005, .005); L.cone(o + V(0, -.100, 0), .055, .012, .028); L.cone(o + V(0, -.275, 0), .050, .058, .014); [L.cap(o + V(.045 * math.cos(a), -.125, .045 * math.sin(a)), o + V(.045 * math.cos(a), -.265, .045 * math.sin(a)), .0055, .0055) for a in np.linspace(.4, 6.68, 7)[:-1]]; P.append(clay(G, L, .0042, 620, run=0)); L = Clay('LeftHand', 'fire', .01); L.ell(o + V(0, -.200, 0), (.030, .048, .030)); P.append(clay(G, L, .005, 90, run=0, dens=.6))
    if keyring:
        o = V(.165, 1.0, hz + .10); L = Clay('Hips', 'trim', .0); L.ring(o + V(0, -.05, .02), (.055, .055), .006, .006, R=rot(x=80, y=30), r_=-1); [(L.cap(o + V(.02 * k - .03, -.10, .03 + .01 * k), o + V(.028 * k - .042, -.27 - .02 * (k % 2), .04 + .012 * k), .008, .007), L.box(o + V(.028 * k - .030, -.255 - .02 * (k % 2), .04 + .012 * k), (.018, .012, .005), r=.002), L.ring(o + V(.02 * k - .03, -.10, .03 + .01 * k), (.018, .018), .005, .005, R=rot(x=90), r_=-1)) for k in range(4)]; P.append(clay(G, L, .005, 640, run=0))
    def heavy(q, t, c):
        if c == 'Death': return
        if c in ('Run', 'Walk'): q.rot('Spine', x=-8 if c == 'Run' else 0); q.move('Hips', 0, -.018 - .022 * abs(S(t, 1, .1)) * (c == 'Run'), 0); q.rot('Head', x=6); [q.rot(m + 'Arm', z=(7 if m == 'Left' else -7)) for m in ('Left', 'Right')]
        if lantern and c in ('Idle', 'Walk', 'Run', 'Stunned'): q.ik('LeftArm', 'LeftForeArm', 'LeftHand', q.at('LeftArm') + q.world('Hips')[0] @ V(.12, -.10 + .02 * S(t, 2), .42), q.world('Hips')[0] @ V(1, -.6, -.3)); D = q.world('LeftHand')[0]; q.face('LeftHand', between(D @ V(0, -1, 0), V(0, -1, .05)) @ D)
        if c == 'Idle': q.rot('Head', x=5, z=3 * S(t))
        else: [q.rot(m + 'Arm', z=(4 if m == 'Left' else -4)) for m in ('Left', 'Right')]
    soldier(G, heavy, bind=b, Run=dict(secs=.86), Walk=dict()); L, PS = G.clips['Walk']; G.clips['Walk'] = (L * 1.35, PS); G.swing(LOOPS, {'Run': 4., 'Walk': 1.}); ontop(G, P, list(G.clips), 'Hips')
    def fl(s, t): v = c8(*VI); s.col = v * (.2 + .5 * t)[:, None]; s.glow = np.where((t < .5)[:, None], v * (.5 + t)[:, None], v + (V(1, 1, 1) - v) * ((t - .5) * 1.5)[:, None])
    def paint(s):
        X, N = s.X, s.N; y = X[:, 1]; n = fbm(X, 10, 3, 4)
        if s.part == 'plate':
            p_steel(s, *steel, 5, .75, rust, .8, .36, .45); w = s.is_('trim'); k = Skin('g', X, N); k.cv, k.cc = s.cv, s.cc; p_steel(k, *trim, 8, .7, .1, .5, .4, .5); s.col = mix(s.col, k.col, w); s.col = mix(s.col, c8(24, 20, 22), s.is_('horn') * .7)
            u = np.arctan2(X[:, 0], X[:, 2] - z0); e = sm(.10, .03, np.abs(np.sin(u * 7 + 3 * np.sin(y * 44)) * .5 + .0)) * (s.piece is cu) * (y > 1.30) * (y < 1.40); s.hgt -= .0010 * e; s.col = mix(s.col, c8(12, 10, 16), e * .6); inn = sm(.35, .05, s.ao) * (s.cc < .9); glowat(s, .10 * inn, VI)
            for q in ('LeftArm', 'LeftForeArm', 'LeftLeg', 'RightForeArm', 'RightLeg'): pass
            j = np.minimum.reduce([np.linalg.norm(X - p(a), axis=1) for a in ('LeftForeArm', 'RightForeArm', 'LeftLeg', 'RightLeg')]); glowat(s, .16 * sm(.10, .06, j) * sm(.5, .2, s.ao), VI); r_ = V(0, 1.663, .13); glowat(s, .55 * sm(.020, .007, np.abs(y - 1.663)) * sm(.10, .06, np.abs(X[:, 0])) * sm(.10, .13, X[:, 2]) * sm(.9, .5, s.ao), VI)
        elif s.part == 'trim': p_steel(s, *trim, 8, .7, .1, .5, .4, .5)
        elif s.part == 'fire': t = np.clip(fbm(X * [1, .5, 1], 30, 4, 4) * 1.5 - .25, 0, 1); fl(s, t)
        elif s.part == 'flame': t = np.clip(fbm(X * [2, 1, 1], 24, 4, 3) * 1.4 - .1 - 1.6 * np.maximum(0, -X[:, 2] - .10), 0, 1); fl(s, t)
        elif s.part == 'hammer': p_steel(s, *steel, 5, .6, .5, .6, .4, .45); q = (X - p('RightHand')) @ unit(p('RightForeArm') - p('RightHand')); s.hgt += .001 * np.sin(y * 90)
        elif s.part == 'cape': p_cloth(s, *cape, 850, 3, .9); s.col = mix(s.col, c8(*mark), .6 * sm(.010, .006, np.abs(np.abs(X[:, 0]) - .085)))
    return save(G, P, paint, name, 2048, 1024, out=out, dark=.26, grow=grow)
@creature
def living_armor_m(out): return harness(out)
@creature
def headless_m(out):
    """Sir Karel the Headless: silver plate of the old order, blue fire where his head was, a lantern so that he may find it"""
    return harness(out, 'headless_m', (90, 185, 255), 1.08, 'none', ((24, 26, 30), (92, 98, 106), (186, 192, 198)), .10, ((22, 26, 34), (62, 76, 96), (128, 148, 170)), ((10, 16, 30), (30, 48, 84), (80, 104, 146)), (170, 176, 186), lantern=True, grow=1.18)
@creature
def gatekeeper_m(out):
    """The Gatekeeper: they built the gate first and him to fit it. Iron hood, all keys on one ring, a hammer nobody else lifts"""
    return harness(out, 'gatekeeper_m', (255, 96, 20), 1.24, 'hood', ((12, 11, 11), (48, 44, 42), (112, 104, 96)), .55, ((18, 14, 12), (70, 56, 40), (138, 112, 76)), ((14, 6, 6), (48, 18, 16), (92, 44, 36)), (96, 74, 48), hammer=True, keyring=True, grow=1.75)
def pale(s, sex, dark=(92, 84, 96), mid=(176, 170, 176), light=(222, 218, 218), k_=.72):
    """a noble's face: the painted face of the body, bled white"""
    k = Skin('s', s.X, s.N); k.cv, k.cc = s.cv, s.cc; p_skin(k, dark, mid, light, (96, 84, 126), .35, 5, (150, 128, 142)); l = grey(s.src); s.col = k.col * np.clip(.26 + .78 * l / k_, .3, 1.12)[:, None]; s.hgt = k.hgt * .6; s.rough = k.rough * .8
def scalp(s, tree, y0, dark=(8, 7, 10)):
    """dark skin under the hair, and a widow's peak"""
    d = tree.query(s.X)[0]; m = np.maximum(sm(.014, .007, d) * (s.X[:, 1] > y0 - .06), sm(-.004, .004, s.X[:, 1] - y0 - .75 * np.abs(s.X[:, 0]) - .012 * (fbm(s.X * [3, .5, 1], 60, 3, 2) - .5)) * (s.X[:, 2] > .02)); s.col = mix(s.col, c8(*dark) * 1.5, m)
def ears(G, sex, bone='Head'):
    """pointed tips on the ears"""
    L = []; x, y, z = (.0905, 1.628, .004) if sex == 'm' else (.079, 1.572, .010)
    for m in (1, -1): L.append(rigid(G, tube([(m * x, y - .012, z), (m * (x + .006), y + .016, z - .006), (m * (x + .009), y + .046, z - .022)], [.0125, .0105, .0008], 6, .36, (0, .3, 1)), bone, 'ear', 1.6))
    return L
@creature
def vamp_knight_m(out):
    """Vampire Knight: black fluted plate, half a cape, bare head. He fights as if it bored him"""
    b = curl(62, 66); G = Rig.of('player_m', bind=b); p = G.p; hz = H_z(G); z0 = p('Spine2')[2]; X_ = [-.13, -.01, .11, .22]; cp = lambda u, t: V(np.interp(u, range(4), X_) * (1 + .10 * t), np.interp(t, range(5), [1.455, 1.20, .92, .64, .36]) - .10 * (u < .5) * max(0, t - 3) - .035 * max(0, u - 2), np.interp(t, range(5), [z0 - .125, z0 - .185, z0 - .215, z0 - .235, z0 - .25]) + .045 * max(0, u - 2) * (1 - .1 * t) + .010 * math.cos(u * 5.5) * t)
    for i in range(4): G.chain(f'Cp{i}_', 'Spine2', [cp(i, t) for t in range(5)], .012, 1, .95, .012, None, (0, 0, -1)); i and G.tie(f'Cp{i-1}_', f'Cp{i}_')
    G.cap('Spine1', 'Hips', .135); [G.cap(q + 'UpLeg', q + 'Leg', .095) for q in ('Left', 'Right')]; [G.cap(q + 'Leg', q + 'Foot', .07) for q in ('Left', 'Right')]
    def shape(v, n):
        v = v.copy(); ax = np.abs(v[:, 0]); hd = v[:, 1] > 1.50; EX = EYE['m']; g = np.exp(-((ax - .058) / .020) ** 2 - ((v[:, 1] - 1.578) / .022) ** 2 - ((v[:, 2] - .055) / .05) ** 2) * hd; e = np.exp(-((ax - EX[0]) / .018) ** 2 - ((v[:, 1] - EX[1]) / .011) ** 2) * (v[:, 2] > .04); c = np.exp(-((ax - .057) / .014) ** 2 - ((v[:, 1] - 1.606) / .010) ** 2) * (v[:, 2] > .03) * hd; j = np.exp(-(ax / .022) ** 2 - ((v[:, 1] - 1.522) / .012) ** 2) * (v[:, 2] > .05); return v - n * (g * .009 + e * .004 - c * .004 - j * .004)[:, None]
    P = [taken(G, 2600, shape=shape, keep=lambda v, W: v[:, 1] > 1.40, focus=[(V(0, 1.60, .06), .14, 1.6)], dens=1.9)]; P[0].W = P[0].W; P.append(taken(G, 1700, 'hair_slick_m', part='hair', dens=1.2, shape=lambda v, n: v + n * .0025)); Hr = P[-1].hi.t; P += ears(G, 'm')
    for x in (.0125, -.0125): P.append(rigid(G, tube([(x, 1.5625, .0985), (x, 1.5575, .1005), (x * .95, 1.5475, .1012)], [.0028, .0024, .0004], 4), 'Head', 'fang', dens=2))
    A_ = armor(G, w=1.0, flute=.0036, nfl=26, tris=.95); cu = A_[0]; P += A_; K = Clay('Spine2', 'plate', .0); K.cone((0, 1.475, z0 + .014), .104, .092, .045, k=0, r=.006); K.cone((0, 1.50, z0 + .016), .086, .080, .075, o=CUT); K.plane((0, 1.500, z0 + .09), (0, .75, .66)); K.ring((0, 1.432, z0 + .012), (.106, .104), .006, .006, 'Spine2', 'trim', r_=-1); q = clay(G, K, .0045, 420, run=0); q.thin = True; P.append(q)
    U_ = Clay(part='under', k=.03); i = len(U_.o); U_.ell((0, 1.0, hz), (.130, .10, .105), 'Hips'); i = len(U_.o)
    for a, c_, r0, r1 in (('Arm', 'ForeArm', .050, .043), ('ForeArm', 'Hand', .043, .032), ('UpLeg', 'Leg', .076, .054), ('Leg', 'Foot', .050, .038)): U_.cap(p('Left' + a), p('Left' + c_), r0, r1, 'Left' + a)
    U_.mirror(i); P.append(clay(G, U_, .008, 620, .02, 3, dens=.5)); nm = [f'Cp{i}_' for i in range(4)]; rr = np.random.RandomState(3).rand(20); gr = lambda u, t: cp(u, t) + V(0, .05 * rr[int(u * 4 + .5)] if t > 3.95 else 0, 0)
    a = cloth(G, nm[::-1], 4, (12, 12), lambda u, t: gr(3 - u, t), 'cape', top='Spine2', back=False); P.append(a); n_ = vertn(a.v, a.f); P.append(Piece(a.v - n_ * .006, a.f[:, ::-1], a.W, 'lining', st=a.st, crease=85, dens=.8))
    B_ = Clay('Spine2', 'trim', .0); B_.cone((.150, 1.445, z0 + .072), .026, .022, .006, R=rot(x=62, y=30), r=.003); B_.cone((-.10, 1.462, z0 - .115), .020, .018, .006, R=rot(x=-70), r=.003); B_.poly([(.150, 1.450, z0 + .070), (.12, 1.475, z0 + .02), (.02, 1.470, z0 - .10), (-.10, 1.462, z0 - .118)], [.007] * 4); P.append(clay(G, B_, .004, 240, run=0)); A = Actor(G)
    def proud(q, t, c):
        if c in ('Run',): q.rot('Spine', x=-10); q.rot('Spine1', x=-6); q.rot('Head', x=6)
        elif c in ('Slash', 'Stab', 'Smash', 'Punch', 'Block', 'CastTarget'): q.rot('Spine1', x=-5); q.rot('Head', x=-3)
        elif c == 'Walk': q.rot('Spine', x=-5); q.rot('Head', x=-6)
    soldier(G, proud, bind=b); A.go('Idle', 5., lambda t: dict(hip=(-.035 + .010 * S(t), -.012 + .004 * S(t, 2), 0), hr=(0, 14, 2), sp=(-6 + 1.5 * S(t, 2, .1), -8 + 3 * S(t, 1, .1), -2), nk=(-7 + 3 * S(t, 1, .3), -4 + 20 * S(t, 1, .55) * abs(S(t, 1, .55)), 5 + 3 * S(t, 1, .2)), L=(-.10, -.66, -.36), R=(.30, -.80, .30 + .02 * S(t, 2, .2)), lp=(1, .1, .1), rp=(.7, -.1, -.8), lw=(10, 30), rw=(0, -30 + 6 * S(t, 1, .4)), fl=(.05, 0, .13, 0, 6), fr=(.07, 0, -.09, 0, 34)), 12)
    G.swing(LOOPS, {'Run': 5.5, 'Walk': 1.3}); ontop(G, P, list(G.clips), 'Hips')
    def paint(s):
        X, N = s.X, s.N; y = X[:, 1]; n = fbm(X, 10, 3, 4)
        if s.part == 'body': pale(s, 'm'); undead_face(s, 'm', (255, 36, 20), .9, .5, (112, 34, 42)); scalp(s, Hr, 1.684); s.col = mix(s.col, c8(20, 18, 24), sm(1.485, 1.465, y + .4 * np.minimum(0, X[:, 2])))
        elif s.part == 'ear': s.col[:] = c8(176, 164, 170)
        elif s.part == 'hair': p_fur(s, V(0, -.35, -1) + N * .05, (5, 5, 8), (20, 19, 25), (82, 80, 96), 6, 560, .05, .8, .5); s.rough[:] = .45
        elif s.part == 'fang': s.col[:] = c8(226, 220, 200); s.rough[:] = .3
        elif s.part in ('plate', 'trim', 'under'):
            if s.part == 'under': p_cloth(s, (10, 8, 10), (34, 26, 30), (70, 56, 62), 800, 4, .4); return
            p_steel(s, (8, 8, 11), (34, 34, 41), (122, 122, 138), 5, .8, 0, .7, .30, .5); w = s.is_('trim'); k = Skin('g', X, N); k.cv, k.cc = s.cv, s.cc; p_steel(k, (44, 32, 18), (142, 112, 64), (226, 196, 132), 8, .6, 0, .4, .3, .5); s.col = mix(s.col, k.col, w)
            if s.piece is cu:                                               # an old house's sign etched into the breast: a thorn branch in a ring
                q = np.stack([X[:, 0], y - 1.315], 1); r = np.linalg.norm(q, axis=1); a = np.arctan2(q[:, 0], q[:, 1]); e = np.maximum(sm(.0030, .0015, np.abs(r - .055)), sm(.0034, .0018, np.abs(r - .038 - .010 * np.sin(a * 6))) ) * (X[:, 2] > 0); e = np.maximum(e, sm(.005, .003, np.abs(q[:, 0]) + .25 * np.maximum(0, np.abs(q[:, 1]) - .030)) * (np.abs(q[:, 1]) < .05) * (X[:, 2] > 0)); s.col = mix(s.col, c8(150, 22, 26), e * .85); s.hgt -= .0008 * e; glowat(s, .10 * e, (255, 30, 24))
        elif s.part == 'cape': p_cloth(s, (7, 6, 9), (24, 20, 26), (64, 56, 68), 900, 3, .4); m = np.maximum(sm(.010, .006, np.abs(np.minimum(s.st[:, 0], .36 - 0 * y) - .0) - .0) * 0, sm(.45, .43, y + .0 * n) * sm(.40, .42, y)); s.col = mix(s.col, c8(140, 108, 60), m * .6 * (np.sin(X[:, 0] * 260) * np.sin(y * 260) > -.2))
        elif s.part == 'lining': p_cloth(s, (44, 4, 8), (118, 12, 20), (178, 40, 44), 900, 7, .3); s.rough[:] = .55
    return save(G, P, paint, 'vamp_knight_m', 2048, 1024, out=out, dark=.28)
def lady(out, name='vamp_courtier_f', hair='slick', gown=((9, 6, 12), (32, 22, 38), (82, 64, 94)), weave=(96, 26, 44), panel=((40, 4, 9), (108, 12, 24), (168, 40, 48)), locks=((6, 5, 8), (24, 20, 26), (92, 82, 98)), eye=(255, 34, 26), collar=True, crown=None, veil=False, gem=(255, 26, 30), sleeves=True, hag=False, grow=1.):
    """Vampire Courtier: a lady of the house. High collar, long nails; under the gown nothing touches the floor"""
    G = Rig.of('player_f', bind=curl(9, 9)); p = G.p; hz = H_z(G); z0 = p('Spine2')[2]; ys = [1.0, .76, .50, .25, .035]; at = skirt(G, 'Sk', 10, [(.122, .100), (.190, .175), (.245, .245), (.300, .310), (.360, .385)], ys, [-.005, -.01, -.02, -.04, -.08], stiff=.075, weight=1., drag=2.2, thick=.012)
    if hair == 'long' or veil:
        for i, x in enumerate((-.07, .07)): G.chain(f'Hr{i}_', 'Head', [(x * .6, 1.60, -.075), (x, 1.42, -.115), (x * 1.3, 1.20, -.165), (x * 1.6, .95, -.21)] + ([(x * 2.2, .60, -.30), (x * 3., .20, -.42)] if veil else []), .03, .8, 1.3, .012, [])
        G.tie('Hr0_', 'Hr1_')
    for q, m in (('Left', 1), ('Right', -1)): e = p(q + 'ForeArm') * .45 + p(q + 'Hand') * .55; G.chain('Sl' + q[0], q + 'ForeArm', [e + V(0, -.03, -.01), e + V(m * .01, -.20, -.03), e + V(m * .015, -.40, -.05)], .02, .8, 1.2, .01, [])
    def shape(v, n): ax = np.abs(v[:, 0]); g = np.exp(-((ax - .050) / .018) ** 2 - ((v[:, 1] - 1.527) / .020) ** 2 - ((v[:, 2] - .06) / .045) ** 2) * (v[:, 1] > 1.47); o = v - n * (g * (.007 if not hag else .012))[:, None]; hag and o.__iadd__(np.exp(-(ax / .012) ** 2 - ((v[:, 1] - 1.545) / .014) ** 2 - ((v[:, 2] - .115) / .025) ** 2)[:, None] * V(0, -.010, .024) + np.exp(-(ax / .018) ** 2 - ((v[:, 1] - 1.485) / .016) ** 2)[:, None] * V(0, -.004, .016) * (v[:, 2] > .05)[:, None]); return o
    P = [taken(G, 4200, shape=shape, keep=lambda v, W: v[:, 1] > .92, focus=[(V(0, 1.565, .05), .14, 1.9)], dens=1.35)]; P.append(taken(G, 1500, 'hair_slick_f' if hair != 'long' else 'hair_long_f', part='hair', dens=1.1, shape=lambda v, n: v + n * .003, **({} if hair != 'long' else dict(keep=lambda v, W: v[:, 1] > 1.40)))); Hr = P[-1].hi.t; P += ears(G, 'f'); P += nails(G, 'f', .058)
    for x in (.0105, -.0105): P.append(rigid(G, tube([(x, 1.5175, .1050), (x, 1.5140, .1066), (x * .95, 1.5065, .1068)], [.0024, .0020, .0004], 4), 'Head', 'fang', dens=2))
    if hair == 'long': rh = np.random.RandomState(7).rand(12); P.append(cloth(G, ['Hr1_', 'Hr0_'], 3, (10, 9), lambda u, t: V((.5 - u) * (.19 + .012 * t), np.interp(t, range(4), [1.60, 1.42, 1.20, .97]) + (.10 * rh[int(u * 9 + .5)] if t > 2.95 else 0), np.interp(t, range(4), [-.080, -.112, -.150, -.185]) + .06 * (2 * u - 1) ** 2 - .006 * math.cos(u * 26)), 'hair', top='Head'))
    if veil: P.append(cloth(G, ['Hr1_', 'Hr0_'], 5, (14, 15), lambda u, t: V((.5 - u) * (.235 + .15 * t - .06 * max(0, 1 - t)), np.interp(t, range(6), [1.715, 1.46, 1.20, .92, .56, .10]) + .035 * (1 - (2 * u - 1) ** 2) * (t < .1), np.interp(t, range(6), [-.06, -.150, -.200, -.255, -.345, -.48]) + (.16 if t < 1.5 else .10) * (2 * u - 1) ** 2 - .010 * math.cos(u * 22) * min(1, t)), 'veil', top='Head'))
    if crown == 'thorn': [P.append(rigid(G, tube([V(.088 * math.sin(a), 1.665 + .008 * math.sin(a * 5 + o), .012 + .10 * math.cos(a)) for a in np.linspace(o, o + 6.28, 16)], .0055, 4), 'Head', 'gold')) for o in (0, 1.7)]; [P.append(rigid(G, tube([V(.088 * math.sin(a), 1.665, .012 + .10 * math.cos(a)), V(.10 * math.sin(a), 1.70 + .03 * abs(math.cos(a)), .012 + .115 * math.cos(a)), V(.095 * math.sin(a), 1.735 + .05 * abs(math.cos(a / 2)), .010 + .11 * math.cos(a))], [.006, .0045, .0005], 4), 'Head', 'gold')) for a in np.linspace(0, 6.28, 14)[:-1]]
    if crown == 'ribbon':
        P.append(rigid(G, tube([V(.085 * math.sin(a), 1.655 + .02 * math.cos(a), -.005 + .100 * math.cos(a)) for a in np.linspace(0, 6.28, 20)], .0085, 6, .35, (0, 1, 0)), 'Head', 'ribbon')); [P.append(rigid(G, merge([tube([V(0, 1.63, -.112), V(m * .035, 1.66, -.13), V(m * .055, 1.64, -.13), V(m * .03, 1.62, -.125), V(0, 1.63, -.115)], .010, 5, .3, (0, 1, 0)), tube([V(0, 1.625, -.115), V(m * .02, 1.56, -.145), V(m * .035, 1.47, -.165), V(m * .03, 1.38, -.175)], .011, 5, .25, (1, 0, 0))]), 'Head', 'ribbon')) for m in (1, -1)]
    if crown == 'antlers':
        for m in (1, -1):
            A0 = [V(m * .055, 1.67, .01), V(m * .12, 1.76, -.02), V(m * .20, 1.84, -.03), V(m * .24, 1.97, .0), V(m * .21, 2.09, .05)]; P.append(rigid(G, tube(spline(A0, 9), np.linspace(.017, .003, 9), 6), 'Head', 'bone'))
            for i, d in ((1, V(m * .02, .11, .08)), (2, V(m * .12, .06, .06)), (3, V(m * .10, .08, -.03))): P.append(rigid(G, tube([A0[i], A0[i] + d * .6, A0[i] + d + V(0, .03, 0)], [.011, .008, .001], 5), 'Head', 'bone'))
            for i, l in ((2, .16), (3, .20)): a = A0[i]; P.append(rigid(G, tube([a, a + V(0, -l, .01)], .0025, 3), 'Head', 'cord')); P.append(rigid(G, (ico_(1)[0] * [.013, .015, .020] + a + V(0, -l - .01, .012), ico_(1)[1]), 'Head', 'bone')); P.append(rigid(G, tube([a + V(0, -l - .01, .028), a + V(0, -l - .02, .058)], [.008, .001], 4), 'Head', 'bone'))
        h = p('RightHand'); d = unit(h - p('RightForeArm')); o = h + d * .080; pt = [o + V(.012 * math.sin(z * 9), .012 * math.cos(z * 7), z) for z in np.linspace(-.80, .62, 11)]; P.append(rigid(G, tube(pt, [.013, .014, .013, .016, .014, .015, .014, .016, .015, .018, .020], 6), 'RightHand', 'wood')); L = Clay('RightHand', 'bone', .006); c = o + V(0, 0, .70); L.ell(c, (.042, .046, .050)).ell(c + V(0, -.040, -.02), (.028, .030, .030)); [L.ell(c + V(x, -.030, .012), (.013, .016, .014), part='green', o=CUT) for x in (-.018, .018)]; [L.poly([o + V(0, 0, .60), o + V(math.cos(a) * .06, math.sin(a) * .06, .66), o + V(math.cos(a) * .055, math.sin(a) * .055, .74)], [.010, .008, .002], part='wood') for a in np.linspace(0, 6.28, 6)[:-1]]; P.append(clay(G, L, .0042, 620, run=0))
    H = Clay('Head', 'hair', .012); H.ell((0, 1.675, -.060), (.058, .048, .052)); H.ell((0, 1.705, -.078), (.040, .034, .036))
    for k in range(3): a = k * 2.1; H.poly([V(.05 * math.cos(q + a), 1.655 + .016 * (q + a * .3) % .07, -.062 + .046 * math.sin(q + a)) for q in np.linspace(0, 4, 8)], np.linspace(.013, .008, 8), k=.006)
    if hair == 'slick': P.append(clay(G, H, .004, 760, run=0))
    for k, (x, z, y) in enumerate(((.045, -.09, 1.70), (-.045, -.09, 1.70), (.0, -.115, 1.72)) if hair == 'slick' and not veil else ()): d = unit(V(x * 6, .55, -.5)); P.append(rigid(G, tube([V(x * .3, y - .01, z + .03), V(x, y, z) + d * .02, V(x, y, z) + d * .055], [.0022] * 3, 4), 'Head', 'gold', 1)); P.append(rigid(G, (ico_(1)[0] * .0075 + V(x, y, z) + d * .058, ico_(1)[1]), 'Head', 'ruby', 1, 180))
    bod = lambda X: np.where((X[:, 1] < 1.345 + .10 * sm(.03, .11, np.abs(X[:, 0])) + .20 * (X[:, 2] < -.01)) & (np.abs(X[:, 0]) < .40), 1, -1); P.append(shellof(G, None, lambda X: np.where((bod(X) > 0) & (X[:, 1] > .955) & (X[:, 1] < 1.44), 1, -1), lambda v: .0075 + .004 * sm(1.05, .98, v[:, 1]), 'bodice', 1700, .010, dens=1.1)); BW = P[0]
    P.append(cloth(G, [f'Sk{i}_' for i in range(10)], 4, (40, 13), lambda u, t: at(u, t, .030, 2.), 'gown', top='Hips', close=True, back=False)); P.append(cloth(G, [f'Sk{i}_' for i in range(10)], 4, (20, 5), lambda u, t: at(u, t) * [.94, 1, .94], 'inside', close=True, top='Hips')); P[-1].f = P[-1].f[:, ::-1]; P[-1].back = False
    P.append(cloth(G, [f'Sk{i}_' for i in (9, 0, 1)], 4, (7, 11), lambda u, t: at((u - 1) * .62, t * .985, .0, 2, .034 + .006 * math.cos(u * 6)), 'panel', top='Hips'))
    for q, m in (('Left', 1), ('Right', -1)) if sleeves else ():
        a, b_ = p(q + 'ForeArm'), p(q + 'Hand'); d = unit(b_ - a); s_ = V(0, 0, 1.); up = np.cross(d, s_) * m; up = up if up[1] > 0 else -up; c0 = a * .75 + b_ * .25; c1 = a * .02 + b_ * .98; g = lambda u, t: (lambda w: c0 * (1 - .5 * t) + c1 * .5 * t + (.044 + .030 * t) * (math.cos(w) * up + math.sin(w) * s_ * .8) - V(0, 1, 0) * (.155 * t * t * max(0, -math.cos(w)) ** 1.4))(2 * math.pi * u / 2); P.append(cloth(G, [f'Sl{q[0]}'] * 2, 2, (12, 6), g, 'sleeve', top=q + 'ForeArm', close=True)); e = np.clip((p(q + 'Hand')[1] - .02 - P[-1].v[:, 1]) / .22, 0, 1); W = P[-1].W; W[:] = 0; W[:, G.ix[q + 'ForeArm']] = 1 - np.minimum(1, e * 2); W[:, G.ix[f'Sl{q[0]}0']] = np.minimum(1, e * 2) - np.maximum(0, e - .5) * 2; W[:, G.ix[f'Sl{q[0]}1']] = np.maximum(0, e - .5) * 2
        fn = facen(P[-1].v, P[-1].f); P[-1].f = P[-1].f if (fn * (P[-1].v[P[-1].f].mean(1) - (a + b_) / 2)).sum() > 0 else P[-1].f[:, ::-1]
    nu, nv = 17, 6; X = np.zeros((nv, nu, 3)); PI = math.pi                  # the collar: a fan of stiff lace behind the head
    for i in range(nv):
        for k in range(nu): t = i / (nv - 1); a = PI * (.28 + 1.44 * k / (nu - 1)); r = .098 + .135 * t ** 1.2; w = math.sin(PI * k / (nu - 1)); X[nv - 1 - i, k] = V(math.sin(a) * r * 1.02, 1.385 + .035 * w + (.10 + .165 * w ** .7) * t + .010 * math.cos(k * PI) * (t == 1), z0 + .015 + math.cos(a) * r * (.95) + .02 * t)
    if collar:
     q = sheet(X); c_ = Piece(q[0], q[1], one(G, 'Spine2', .8, 'Neck', .2), 'collar', st=q[2], back=False, crease=80, dens=1.2); fn = facen(c_.v, c_.f); out_ = (fn * (c_.v[c_.f].mean(1) - V(0, 1.45, z0 + .02))).sum() > 0; c_.f = c_.f if out_ else c_.f[:, ::-1]; P.append(c_); P.append(Piece(c_.v - vertn(c_.v, c_.f) * .004, c_.f[:, ::-1], c_.W, 'collarin', st=c_.st, crease=80, dens=1.2)); P.append(rigid(G, tube(list(X[0]), .0045, 4), 'Spine2', 'gold')); c_.W = one(G, 'Spine2'); P[-2].W = one(G, 'Spine2')
    N_ = Clay('Spine2', 'gold', .0); N_.poly([V(math.sin(a) * .062, 1.405 - .045 * math.cos(a) ** 3 * (math.cos(a) > 0), .022 + math.cos(a) * (.062 + .012 * (math.cos(a) > 0))) for a in np.linspace(0, 2 * PI, 19)], [.0042] * 19, k=.002); N_.ell((0, 1.348, .101), (.017, .023, .008)); P.append(clay(G, N_, .003, 420, run=0)); P.append(rigid(G, (ico_(1)[0] * [.0115, .017, .009] + [0, 1.348, .1075], ico_(1)[1]), 'Spine2', 'ruby', 1.5, 180))
    A = float_clips(G); lk = dict(lp=(.8, -.2, -.8), rp=(.8, -.2, -.8)); K = lambda t, *k: float(keys(t, *k))
    A.go('Idle', 5., lambda t: dict(lk, hip=(.012 * S(t), .008 * S(t, 2), 0), hr=(0, 8, 3), sp=(-4 + 1.5 * S(t, 2, .1), 4 * S(t, 1, .1), -5), nk=(-4 + 3 * S(t, 1, .3), -6 + 16 * S(t, 1, .2), 7 + 3 * S(t, 1, .4)), L=(-.12, -.62, .36), R=(.30, -.18 + .03 * S(t, 1, .2), .52), lw=(4, 60), rw=(-26 + 12 * S(t, 2, .4), 100)), 12)
    A.go('Walk', 2., lambda t: dict(lk, hip=(.012 * S(t), .012 * S(t, 2) + .01, 0), hr=(3, 4 * S(t), 2 * S(t)), sp=(-4, -5 * S(t), -2 * S(t)), nk=(-3, 3 * S(t), 3 * S(t, 1, .2)), L=(.42, -.72, .10 + .04 * S(t)), R=(.42, -.72, .10 - .04 * S(t)), lw=(-24, 0), rw=(-24, 0)), 14); A.go('Run', 1.1, lambda t: dict(lk, hip=(.015 * S(t), .02 * S(t, 2) + .02, 0), hr=(13, 0, 2 * S(t)), sp=(6, 3 * S(t), 0), nk=(-16, 0, 3 * S(t)), L=(.52, -.62, -.42 + .04 * S(t, 1, .2)), R=(.52, -.58, -.42 + .04 * S(t, 1, .6)), lp=(.7, .2, .2), rp=(.7, .2, .2), lw=(-22, 0), rw=(-22, 0)), 20)
    A.go('CastTarget', 1.1, lambda t: dict(hip=[(0, (0, 0, 0)), (.38, (0, .10, -.04)), (.55, (0, .03, .06)), (1, (0, 0, 0))], sp=[(0, (-4, 0, -5)), (.38, (-14, -26, 0)), (.55, (6, 18, 0)), (.75, (5, 16, 0)), (1, (-4, 0, -5))], nk=[(0, (-4, 0, 7)), (.38, (-6, 22, 0)), (.55, (-6, -14, 4)), (1, (-4, 0, 7))], L=[(0, (.2, -.62, .36)), (.38, (.6, -.1, .4)), (.55, (.7, -.3, -.3)), (1, (.2, -.62, .36))], R=[(0, (.30, -.18, .52)), (.38, (.45, .70, -.1)), (.55, (.02, .12, .97)), (.78, (.02, .10, .96)), (1, (.30, -.18, .52))], lp=(.8, -.3, -.6), rp=(1, -.2, -.3), rw=[(0, (-20, 80)), (.38, (-30, 60)), (.55, (-58, 90)), (.78, (-50, 90)), (1, (-20, 80))], lw=(-16, 0)))
    if hag:
        for c, (_, PS) in G.clips.items():
            for i, q in enumerate(PS):
                if c != 'Death': q.rot('Spine', x=12); q.rot('Spine1', x=16); q.rot('Head', x=-20, z=6)
                if c in ('Idle', 'Walk', 'Stunned'): t = i / (len(PS) - 1); q.ik('RightArm', 'RightForeArm', 'RightHand', V(-.40, .98 + .01 * S(t), .30), V(-1, -.4, -.5)); D = q.world('RightHand')[0]; q.face('RightHand', between(D @ V(0, 0, 1.), V(.05, 1, .05)) @ D)
    G.swing(LOOPS, {'Run': 5., 'Walk': 1.3}); ontop(G, P, list(G.clips), 'Hips', .006, ('Death',))
    def paint(s):
        X, N = s.X, s.N; y = X[:, 1]; n = fbm(X, 10, 3, 4)
        def brocade(lo, md, hi, k=30.):                                     # woven thorn pattern
            p_cloth(s, lo, md, hi, 900, 3, .25); u, v = s.st[:, 0] * k, s.st[:, 1] * k
            if s.st[:, 0].max() < .01: u, v = np.arctan2(X[:, 0], X[:, 2]) * k * .13, y * k
            a = np.sin(u * 3.14) * np.cos(v * 1.57 + 1.57 * np.floor(u)); q = sm(.16, .05, np.abs(a - .35)) + sm(.10, .04, np.abs(np.sin(u * 3.14 + 1.2 * np.sin(v * 1.57)))) * .7; s.rough = np.where(q > .4, .4, .8); return np.clip(q, 0, 1)
        if s.part == 'body':
            pale(s, 'f', (108, 98, 110), (194, 186, 192), (234, 230, 230), .74); s.col = np.where((y > 1.47)[:, None], s.col, mix(ramp(np.clip(.5 + (n - .5) * .6 - .3 * s.cc, 0, 1), (0, (112, 104, 116)), (.5, (190, 182, 188)), (1, (228, 222, 222))), s.col, .15)); s.col = mix(s.col, c8(*gown[0]) * 1.6, sm(1.26, 1.20, y) * (np.abs(X[:, 0]) < .17)); undead_face(s, 'f', eye, .9, .55, (140, 14, 26) if not hag else (92, 60, 58));
            if hag: wr = ridge(X * [1, 2.2, 1], 34, 5, .07, 3) * (y > 1.40); s.col = mix(s.col, c8(96, 88, 70), .45); s.col = mix(s.col, c8(58, 46, 40), wr * .75); s.hgt -= .0022 * wr
            s.col = s.col * 1; scalp(s, Hr, 1.632, locks[0]); br = sm(.0036, .0018, np.abs(y - 1.590 - .16 * (np.abs(X[:, 0]) - .012) + 6 * np.maximum(0, np.abs(X[:, 0]) - .038) ** 2 * 8)) * sm(.010, .014, np.abs(X[:, 0])) * sm(.052, .044, np.abs(X[:, 0])) * (X[:, 2] > .05); s.col = mix(s.col, c8(22, 18, 24), br * .9)
        elif s.part == 'ear': s.col[:] = c8(192, 180, 186)
        elif s.part == 'hair': p_fur(s, (V(0, .2, -1) + N * .05) if hair != 'long' else V(0, -1, -.25) + N * .05, *locks, 6, 560, .05, .7, .4); s.rough[:] = .4
        elif s.part == 'fang': s.col[:] = c8(230, 224, 206); s.rough[:] = .3
        elif s.part == 'claw': s.col = ramp(np.clip(s.st[:, 1] * 16, 0, 1), (0, (90, 14, 22)), (1, (26, 4, 8))); s.rough[:] = .2
        elif s.part in ('gown', 'sleeve', 'bodice'):
            q = brocade(*gown, 24 if s.part != 'bodice' else 34); s.col = mix(s.col, c8(*weave), q * (.55 if s.part != 'gown' else .55 * sm(.95, .2, y) + .12))
            if s.part == 'gown': h = sm(.030, .024, np.abs(y - .075)); s.col = mix(s.col, c8(170, 134, 78), h * (.5 + .5 * np.sign(np.sin(s.st[:, 0] * 160) * np.sin(y * 300)))[:]); s.metal = h * .4
            if s.part == 'sleeve': s.col = mix(s.col, c8(170, 134, 78), sm(.012, .006, s.st[:, 1].max() - s.st[:, 1]) * .8)
            if s.part == 'bodice': l = sm(.0035, .0015, np.abs(np.abs(X[:, 0]) - .030 * np.abs(((y * 22) % 2) - 1))) * (X[:, 2] > 0) * (np.abs(X[:, 0]) < .031) * (y < 1.33) * (y > 1.0); s.col = mix(s.col, c8(176, 140, 84), l); s.hgt += .0012 * l
        elif s.part in ('panel', 'inside', 'collarin'): q = brocade(*panel, 30); s.col = mix(s.col, c8(170, 120, 74), q * (.55 if s.part == 'panel' else .25)); s.col = s.col * (.35 if s.part == 'inside' else 1)
        elif s.part == 'collar': p_cloth(s, *gown, 900, 3, .2); u = np.arctan2(X[:, 0], -(X[:, 2] - z0)); r_ = sm(.10, .04, np.abs(np.sin(u * 14))); s.col = mix(s.col, c8(150, 116, 70), r_ * .5)
        elif s.part == 'bone': p_bone(s); g = s.is_('green'); s.col = mix(s.col, c8(20, 40, 16), g); glowat(s, g, gem); s.col = mix(s.col, c8(70, 54, 40), s.is_('wood'))
        elif s.part in ('wood', 'cord'): p_wood(s, along=(0, 0, 1))
        elif s.part == 'veil': p_cloth(s, (136, 134, 144), (176, 174, 182), (222, 220, 224), 1000, 5, .15); s.col *= (1 - .55 * sm(.9, .1, y))[:, None]; glowat(s, np.full(s.n, .05), (170, 180, 255))
        elif s.part == 'ribbon': p_cloth(s, (96, 4, 10), (186, 14, 24), (236, 60, 60), 0, 5, .1); s.rough[:] = .45; glowat(s, np.full(s.n, .12), (255, 20, 24))
        elif s.part == 'gold': p_steel(s, (58, 42, 22), (168, 132, 74), (240, 212, 146), 8, .5, 0, .3, .28, .5)
        elif s.part == 'ruby': s.col[:] = c8(*gem) * .7; glowat(s, .35 + .5 * sm(.3, 1, N[:, 2]), gem); s.rough[:] = .15
    return save(G, P, paint, name, 2048, 1024, out=out, dark=.30, grow=grow)
@creature
def vamp_courtier_f(out): return lady(out)
@creature
def bride_ilona_f(out):
    """Ilona, the eldest: still in the wedding dress, a crown of thorns, a veil that never ends"""
    return lady(out, 'bride_ilona_f', gown=((112, 104, 106), (158, 149, 147), (212, 204, 198)), weave=(120, 104, 110), panel=((70, 60, 62), (164, 152, 148), (226, 216, 208)), collar=False, crown='thorn', veil=True, gem=(120, 190, 255), eye=(120, 190, 255), grow=1.06)
@creature
def bride_mircalla_f(out):
    """Mircalla, the youngest and the quickest: pale loose hair, sea green, no sleeves in the way"""
    return lady(out, 'bride_mircalla_f', hair='long', gown=((4, 14, 16), (14, 48, 50), (56, 112, 106)), weave=(120, 160, 140), panel=((6, 10, 14), (24, 34, 44), (70, 90, 100)), locks=((92, 78, 52), (186, 166, 122), (240, 226, 184)), collar=False, sleeves=False, gem=(60, 255, 170), eye=(255, 60, 30), grow=.98)
@creature
def bride_verena_f(out):
    """Verena: dark red hair and in it a red ribbon she never takes off"""
    return lady(out, 'bride_verena_f', hair='long', gown=((8, 5, 6), (30, 18, 19), (84, 56, 52)), weave=(150, 40, 26), panel=((40, 6, 4), (120, 24, 12), (190, 74, 36)), locks=((22, 5, 5), (74, 18, 16), (150, 52, 40)), crown='ribbon', gem=(255, 120, 30), eye=(255, 90, 24), grow=1.03)
@creature
def witch_vesna_f(out):
    """Mother Vesna: stag's antlers, birds' skulls on strings, a staff that looks back at you"""
    return lady(out, 'witch_vesna_f', hair='long', gown=((12, 13, 9), (44, 46, 32), (92, 92, 66)), weave=(74, 30, 24), panel=((24, 14, 10), (74, 46, 32), (124, 88, 62)), locks=((52, 52, 50), (124, 122, 116), (196, 192, 184)), collar=False, crown='antlers', gem=(120, 255, 70), eye=(130, 255, 70), hag=True, grow=1.04)
def drowned(out, name='zombie_mere_m', patch=False, grow=1.):
    """Mere Drowned: has lain in the red lake for a long time and took its colour"""
    G = Rig.of('zombie_m', arms=50); p = G.p; hz = H_z(G); z0 = p('Spine2')[2]; Hd = p('Head'); hy, hzz = Hd[1] + .115, Hd[2] + .02
    for i, (x, z, l) in enumerate(((.10, .10, .42), (-.12, .06, .50), (.02, -.15, .55))): G.chain(f'We{i}_', 'Hips', [(x, 1.0, z), (x * 1.15, 1.0 - l * .5, z * 1.35), (x * 1.2, 1.0 - l, z * 1.45)], .02, .9, 1.1, .015, None, (0, 0, 1. if z > 0 else -1.))
    G.chain('Wh', 'Head', [(0, hy + .02, hzz - .10), (0, hy - .16, hzz - .15), (0, hy - .36, hzz - .17)], .03, .9, 1.1, .01, []); [G.cap(q + 'UpLeg', q + 'Leg', .11) for q in ('Left', 'Right')]
    C = Clay(k=.05); C.ell((0, p('Hips')[1], hz), (.185, .135, .160), 'Hips').ell((.012, 1.10, hz + .065), (.205, .175, .205), 'Spine', k=.07).ell((0, 1.24, z0 + .02), (.185, .14, .155), 'Spine1', k=.06).ell((0, 1.38, z0), (.200, .125, .140), 'Spine2', k=.06); C.poly([(0, 1.42, z0), (0, Hd[1] - .02, Hd[2])], [.105, .088], bone='Neck', k=.05)
    C.ell((0, hy + .03, hzz - .015), (.090, .098, .108), 'Head', k=.03).ell((0, hy - .055, hzz + .035), (.082, .062, .072), 'Head', k=.035).ell((0, hy + .012, hzz + .085), (.066, .018, .028), 'Head', k=.02).ell((0, hy - .022, hzz + .108), (.021, .024, .022), 'Head', k=.015); i = len(C.o); C.ell((.034, hy - .008, hzz + .098), (.023, .017, .020), 'Head', 'socket', k=.010, o=CUT); C.ell((.036, hy - .024, hzz + .080), (.022, .010, .016), 'Head', k=.010); C.ell((.055, hy - .055, hzz + .055), (.034, .036, .034), 'Head', k=.02); C.ell((.092, hy, hzz - .005), (.010, .026, .018), 'Head', k=.008)
    C.ell((.10, 1.33, z0 + .105), (.082, .062, .060), 'Spine2', k=.03); C.cap((.06, 1.44, z0), p('LeftArm') + V(-.02, .01, 0), .070, .072, 'LeftShoulder')
    for a, c_, r0, r1, k_ in (('Arm', 'ForeArm', .076, .060, .04), ('ForeArm', 'Hand', .064, .040, .02), ('UpLeg', 'Leg', .122, .080, .06), ('Leg', 'Foot', .080, .052, .03)): A_, B_ = p('Left' + a), p('Left' + c_); C.cap(A_, B_, r0, r1, 'Left' + a, k=k_); C.ell(A_ * .62 + B_ * .38 + V(0, 0, -.012 if a == 'Leg' else .0), V(r0 * 1.10, np.linalg.norm(B_ - A_) * .27, r0 * 1.12), 'Left' + a, k=.03, R=between((0, 1, 0), B_ - A_))
    H_ = hand_(C, G, 'Left', .165, 1.25, 16, 12, .030); f, t = p('LeftFoot'), p('LeftToeBase'); C.cap(f + V(0, -.028, -.035), t + V(0, .040, .0), .050, .042, 'LeftFoot', k=.03)
    for j, x in enumerate((-.034, -.012, .010, .030)): C.cap(t + V(x * .8, .034, .0), t + V(x * 1.15, .020, .070 - .012 * j), .020, .017, 'LeftToeBase', k=.010)
    C.mirror(i)
    if patch:                                                               # his right arm came off somebody much larger
        for q in C.o:
            if q['b'] and q['b'].startswith('Right') and any(w in q['b'] for w in ('Arm', 'Hand')): c_ = p('RightArm') if 'ForeArm' not in q['b'] and 'Hand' not in q['b'] else p('RightForeArm') if 'ForeArm' in q['b'] else p('RightHand'); s_ = 1.42; q['p'][1 if q['s'] == 0 else 0] *= s_; q['p'][2] *= s_; q['half'] = (np.array(q['half'][0]) * 1.5, np.array(q['half'][1]) * 1.5); 'Hand' in q['b'] and (q['c'].__setitem__(slice(None), c_ + (q['c'] - c_) * 1.45), q['p'].__setitem__(0 if q['s'] == 0 else 1, q['p'][0 if q['s'] == 0 else 1] * 1.45))
    C.box((0, .39, 0), (.016, .44, .4), 'Hips', 'skin', k=.02, r=.012, o=CUT); C.ell((.004, hy - .072, hzz + .095), (.036, .026, .040), 'Head', 'mouth', k=.012, o=CUT); R = np.random.RandomState(6)
    for k in range(26 if not patch else 0): a, y = R.uniform(-2.6, 2.6), R.uniform(1.0, 1.42); r = np.interp(y, [1.0, 1.12, 1.25, 1.42], [.19, .215, .19, .17]); s_ = R.uniform(.010, .024); C.ell((math.sin(a) * r, y, hz + .02 + math.cos(a) * r * .92), (s_, s_, s_ * .8), 'Spine' if y < 1.2 else 'Spine2', 'boil', k=.012)
    C.ell((-.13, 1.13, hz + .20), (.045, .060, .05), part='wound', k=.012, o=CUT); C.ell((.17, .70, .08), (.03, .06, .04), part='wound', k=.012, o=CUT)
    P = [clay(G, C, .0058, 6200, .035, 6, lambda X: .006 * (fbm(X * [1, .5, 1], 24, 3, 3) - .5) * 2 - .003 * ridge(X, 13, 5, .05, 2), focus=[(V(0, hy, hzz + .03), .15, 1.8)])]; P += both(G, H_, dens=1.2) if not patch else []
    for m in (1, -1): P.append(rigid(G, (ico_(1)[0] * [.0125, .0105, .010] + V(m * .034, hy - .008, hzz + .083), ico_(1)[1]), 'Head', 'eye', 1.4, 180))
    for k, x in enumerate(np.linspace(-.024, .024, 6)): P.append(rigid(G, tube([(x, hy - .052, hzz + .103 - x * x * 14), (x, hy - .062 - .003 * (k % 2), hzz + .104 - x * x * 14)], [.0040, .0026], 4), 'Head', 'tooth', 1.5))
    T = Clay(part='pants', k=.05); T.ell((0, p('Hips')[1] - .01, hz), (.198, .13, .172), 'Hips'); i = len(T.o); T.cap(p('LeftUpLeg'), p('LeftLeg'), .138, .100, 'LeftUpLeg', k=.07); T.mirror(i); T.shell(.004); T.plane((0, 1.045, 0), (0, 1, -.18)); T.noise(.005, 15, 3)
    for sx in (1, -1):
        for k in range(8): a = k * .79; T.cone(p('LeftLeg') * [sx, 1, 1] + V(.115 * math.cos(a), .06, .115 * math.sin(a)), .040, .004, R.uniform(.06, .12), o=CUT, k=.005)
    T.box((0, p('LeftLeg')[1] - .04, 0), (.5, .05, .5), o=CUT); q = clay(G, T, .0062, 1300, .03, 4); q.thin = True; P.append(q); w = Clay('Hips', 'rope', .0); w.ring((0, 1.025, hz + .01), (.205, .195), .012, .014, R=rot(x=-9), r_=-1); P.append(clay(G, w, .006, 240, run=0))
    if not patch:
        pts = [V(.17, 1.47, z0 + .02), V(.09, 1.33, z0 + .185), V(-.06, 1.17, hz + .275), V(-.19, 1.06, hz + .12), V(-.17, 1.05, hz - .12), V(.02, 1.25, z0 - .175), V(.17, 1.47, z0 - .02)]; q = tube(spline(pts, 22), .011, 5); P.append(Piece(q[0], q[1], like(P[0].v, q[0], P[0].W), 'chain', st=q[2], dens=.8)); hk = tube([(-.06, 1.16, hz + .285), (-.065, 1.08, hz + .305), (-.045, 1.035, hz + .31), (-.015, 1.05, hz + .305), (-.018, 1.08, hz + .300)], [.010, .011, .011, .009, .001], 6); P.append(Piece(hk[0], hk[1], like(P[0].v, hk[0], P[0].W), 'iron'))
        for i, (x, z, l) in enumerate(((.10, .175, .42), (-.12, .15, .50), (.02, -.185, .55))):
            for k in range(3): dx = (k - 1) * .045 + R.uniform(-.012, .012); s_ = 1 if z > 0 else -1; P.append(cloth(G, [f'We{i}_'] * 2, 2, (3, 8), lambda u, t: V(x + dx + (u - .5) * (.052 * (1.0 - .38 * t)) * s_ + .016 * math.sin(t * 3 + k), 1.03 - l * .5 * t * (1 - .12 * k), z * (1 + .14 * t) + .008 * k + .010 * math.sin(t * 4 + k * 2)), 'weed', top='Hips'))
        for k in range(7): a = -1.5 + k * .5 + R.uniform(-.1, .1); l = R.uniform(.22, .38); P.append(cloth(G, ['Wh'] * 2, 2, (3, 7), lambda u, t: V(-math.sin(a) * (.082 + .030 * t) - (u - .5) * .034 * (1.1 - .4 * t), hy + .085 - .02 * abs(a) - l * .5 * t, hzz - .015 - math.cos(a) * (.090 + .035 * t)), 'weed', top='Head'))
    else:
        def on(x): d_, k_ = cKDTree(P[0].v).query(x); return P[0].v[k_], vertn(P[0].v, P[0].f)[k_]
        def staples(pts, n, w):                                             # iron wire across the seams
            q_ = spline(pts, n); Vn = vertn(P[0].v, P[0].f); T_ = cKDTree(P[0].v)
            for a, d in zip(q_, nrm(np.gradient(q_, axis=0))): k_ = T_.query(a)[1]; n_ = Vn[k_]; a = P[0].v[k_]; s_ = unit(np.cross(d, n_)); L_ = tube([a - s_ * w - n_ * .006, a - s_ * w * .8 + n_ * .009, a + s_ * w * .8 + n_ * .009, a + s_ * w - n_ * .006], .0042, 4); P.append(Piece(L_[0], L_[1], P[0].W[k_], 'iron'))
        SEAM = [([V(.0, 1.44, .2), V(.02, 1.30, .3), V(-.02, 1.12, .4), V(.01, 1.0, .3)], 11, .028), ([V(0, hy + .12, hzz + .02), V(.03, hy + .07, hzz + .12), V(.055, hy + .02, hzz + .12), V(.09, hy - .02, hzz + .06)], 6, .014)]
        for a_ in SEAM: staples(*a_)
        for q, y_, r_ in (('RightArm', 0, .11), ('LeftForeArm', 0, .075), ('LeftUpLeg', -.18, .13), ('RightLeg', -.02, .09)): o_ = p(q) + V(0, y_, 0) * 1.; ax = unit(p({'RightArm': 'RightForeArm', 'LeftForeArm': 'LeftHand', 'LeftUpLeg': 'LeftLeg', 'RightLeg': 'RightFoot'}[q]) - p(q)); u_ = unit(np.cross(ax, V(0, 0, 1.))); staples([o_ + (math.cos(a) * u_ + math.sin(a) * np.cross(ax, u_)) * r_ for a in np.linspace(0, 5.6, 8)], 9, .024)
        L = Clay('Spine2', 'iron', .0)                                      # what keeps him going: a boiler on the back, glass tubes into the neck
        L.cone((0, 1.32, z0 - .24), .105, .105, .150, r=.02); [L.ring((0, y_, z0 - .24), (.108, .108), .008, .010, r_=.003) for y_ in (1.20, 1.32, 1.44)]; L.cone((.0, 1.49, z0 - .24), .05, .03, .03); L.box((0, 1.32, z0 - .15), (.12, .05, .05), r=.01)
        for m in (1, -1): L.cone((m * .115, hy - .085, hzz - .02), .022, .022, .022, 'Head', R=rot(z=90), r=.005); L.cone((m * .100, hy - .085, hzz - .02), .012, .012, .03, 'Head', R=rot(z=90))
        L.box((0, hy - .092, hzz + .075), (.062, .024, .040), 'Head', r=.014); P.append(clay(G, L, .006, 1100, run=0, crease=45)); [P.append(rigid(G, tube(spline([V(m * .06, 1.48, z0 - .24), V(m * .10, 1.56, z0 - .20), V(m * .10, 1.52, z0 - .06), V(m * .07, 1.46, z0 + .0)], 8), .016, 6), 'Spine2', 'glass')) for m in (1, -1)]; P.append(rigid(G, tube([(0, 1.24, z0 - .352), (0, 1.40, z0 - .352)], [.034, .034], 8, .5, (1, 0, 0)), 'Spine2', 'glass'))
    def swell(q, t, c):
        if c == 'Death': return
        [q.rot(m + 'Arm', z=(9 if m == 'Left' else -9)) for m in ('Left', 'Right')]; q.rot('Spine', x=-6); q.rot('Head', x=5, z=6 + (4 * S(t) if c in LOOPS else 0))
    soldier(G, swell, clips=[c for c in HUM if c != 'Archery'], bind=None); G.swing(LOOPS, {'Run': 4., 'Walk': 1.}); ontop(G, P, list(G.clips), 'Hips'); pf = P[0]
    def paint(s):
        X, N = s.X, s.N; y = X[:, 1]; n = fbm(X, 8, 3, 4)
        if s.part == 'skin':
            p_skin(s, (56, 62, 60), (136, 142, 130), (196, 196, 178), (66, 40, 66), .7, 3, (116, 74, 78)); s.col = mix(s.col, c8(92, 112, 84), .45 * sm(.5, .7, fbm(X, 6, 12, 3))); s.col = mix(s.col, c8(150, 120, 98), s.is_('boil') * .6); s.hgt += .0014 * s.is_('boil'); w = s.is_('wound'); s.col = mix(s.col, c8(48, 8, 10), np.maximum(w, s.is_('mouth')) * .95); s.col = mix(s.col, c8(22, 10, 14), s.is_('socket') * .9)
            lv = sm(1.32, 1.18, y + .22 * (n - .5)); st_ = sm(.40, .62, fbm(X * [1, .22, 1], 26, 7, 4)); lo = sm(1.0, .25, y); s.col = mix(s.col, c8(74, 34, 34) * (.55 + .8 * n)[:, None], np.clip(.34 * lv + .30 * lv * st_ + .22 * lo + .26 * sm(.54, .68, fbm(X * [1, .14, 1], 34, 9, 3)) * (y > 1.2), 0, .82)); s.rough = np.clip(.34 + (n - .5) * .3, .22, .7); s.hgt += .0010 * ridge(X, 55, 14, .10, 2); glowat(s, .20 * sm(.034, .012, np.linalg.norm(np.stack([np.abs(X[:, 0]) - .034, y - hy + .008, X[:, 2] - hzz - .092], 1), axis=1)), (255, 70, 30))
            if patch:
                k = Skin('q', X, N); k.cv, k.cc = s.cv, s.cc; D_ = _group(*C.prog()[:2], C.prog()[3], len(C.bones), f64(X)); wb = np.array(C.bones)[D_.argmin(1)]; TN = {'RightArm': (124, 96, 84), 'RightForeArm': (118, 90, 80), 'RightHand': (112, 84, 74), 'LeftForeArm': (150, 156, 138), 'LeftHand': (150, 156, 138), 'LeftUpLeg': (132, 128, 150), 'Head': (152, 158, 140), 'RightLeg': (104, 100, 96), 'RightFoot': (104, 100, 96), 'RightToeBase': (104, 100, 96)}; base = np.array([TN.get(q_, (138, 128, 118)) for q_ in wb], float) / 255; p_skin(k, (70, 66, 64), (140, 134, 126), (196, 188, 174), (60, 70, 80), .6, 3); s.col = k.col * (base / c8(140, 134, 126)) ** 1.5 * .84; s.glow[:] = 0; s.hgt = k.hgt; s.rough = k.rough; dm = np.full(s.n, 9.)
                for pts_, n__, w__ in SEAM: q_ = np.array([on(a)[0] for a in spline(pts_, 40)]); dm = np.minimum(dm, cKDTree(q_).query(X)[0])
                srt = np.sort(D_, 1); lim = np.array([q_ in TN for q_ in wb]) ; edge = np.abs(srt[:, 1] - srt[:, 0]) < .004; dm = np.where(edge & lim & (srt[:, 0] < .03), np.minimum(dm, .004), dm); sm_ = sm(.012, .003, dm); s.col = mix(s.col, c8(92, 26, 30), sm_ * .85); s.hgt -= .003 * sm_; s.col = mix(s.col, c8(150, 90, 84), .4 * sm(.035, .010, dm)); s.col = mix(s.col, c8(22, 10, 14), s.is_('socket') * .9); glowat(s, .25 * sm(.034, .012, np.linalg.norm(np.stack([np.abs(X[:, 0]) - .034, y - hy + .008, X[:, 2] - hzz - .092], 1), axis=1)), (120, 255, 90))
        elif s.part == 'glass': s.col[:] = c8(60, 140, 60); glowat(s, .45 + .5 * n, (110, 255, 80)); s.rough[:] = .15
        elif s.part == 'eye': s.col[:] = c8(196, 150, 120); glowat(s, .55 * sm(.1, .9, N[:, 2]), (255, 96, 44) if not patch else (150, 255, 110)); s.rough[:] = .2
        elif s.part == 'tooth': s.col[:] = c8(130, 108, 72)
        elif s.part == 'claw': p_horn(s, (22, 20, 16), (70, 62, 48), (120, 108, 84))
        elif s.part == 'pants': p_cloth(s, (18, 16, 17), (58, 46, 44), (104, 82, 74), 700, 3, 1.); blood(s, .5 * sm(.45, .62, fbm(X * [1, .3, 1], 18, 7, 4)), 4, (52, 20, 21)); s.rough[:] = .55
        elif s.part == 'rope': p_cloth(s, (30, 26, 18), (84, 72, 48), (128, 114, 80), 0, 3, .8); w = np.sin(np.arctan2(X[:, 0], X[:, 2]) * 24 + y * 260); s.col *= (.7 + .3 * w)[:, None]; s.hgt = .0016 * w
        elif s.part in ('chain', 'iron'): p_steel(s, (18, 15, 14), (66, 56, 50), (120, 108, 98), 5, .4, .9); w = np.sin(s.st[:, 1] * 240) if s.part == 'chain' else 0 * y; s.col *= (.72 + .34 * w)[:, None]; s.hgt += .003 * w
        elif s.part == 'weed': q = strands(X, V(0, 1, 0) + 0 * X, 300, 4, .08, 8); s.col = ramp(np.clip(q * .8 + n * .3 - .05, 0, 1), (0, (12, 20, 12)), (.5, (44, 62, 30)), (1, (96, 112, 54))); s.col = mix(s.col, c8(78, 18, 20), .5 * sm(.5, .65, fbm(X, 10, 17, 3))); s.rough[:] = .35; s.hgt = .001 * q
    return save(G, P, paint, name, 2048, 1024, out=out, dark=.28, grow=grow)
@creature
def zombie_mere_m(out): return drowned(out)
@creature
def unfinished_m(out):
    """The Unfinished: five men's worth of spare parts, a boiler for a heart, and the boss never came back to finish the jaw"""
    return drowned(out, 'unfinished_m', True, 1.42)
def person(out, name, sex='m', hair='tousled', locks=((24, 17, 12), (72, 52, 36), (138, 108, 78)), top=((60, 40, 24), (112, 78, 48), (160, 120, 80)), shirt=((110, 104, 92), (176, 168, 150), (222, 214, 196)), legs=((28, 24, 22), (70, 60, 52), (112, 98, 84)), wide=1., arms=1., age=0., apron=None, beard=0., coat=None, skirt_=None, specs=False, scarf=None, cap=None, bun=False, wild=False, stoop=0., grow=1.):
    """the living of the Duskmarch, out of the players' bodies. First clip = what they do standing there"""
    G = Rig.of(f'player_{sex}', bind=curl(18, 18)); hz = H_z(G); m_ = sex == 'm'; hy = 1.62 if m_ else 1.565; long_ = coat or skirt_
    if long_:
        R0 = [(.150, .125), (.185, .165), (.215, .205), (.235, .225)] if m_ else [(.150 * wide, .128 * wide), (.215, .20), (.27, .262), (.305, .30)]; ys = [.98, .76, .54, .34] if m_ else [.985, .74, .48, .14]; nS = 8; at = skirt(G, 'Sk', nS, R0, ys, [hz * .5, 0, 0, -.01], stiff=.05, weight=1., drag=1.6, thick=.012); [G.cap(q + 'UpLeg', q + 'Leg', .10) for q in ('Left', 'Right')]
    def shape(v, n):
        v = v.copy(); ax = np.abs(v[:, 0]); y = v[:, 1]; t = sm(.86, 1.0, y) * sm(1.44, 1.30, y) * (ax < .24); v[:, 0] *= 1 + (wide - 1) * t; v[:, 2] = hz + (v[:, 2] - hz) * (1 + (wide - 1) * 1.2 * t); lim = (ax > .20) & (y > .7); v += n * ((arms - 1) * .045 * lim * sm(.9, 1.0, y))[:, None]; g = np.exp(-((ax - .055) / .02) ** 2 - ((y - hy + .040) / .022) ** 2 - ((v[:, 2] - .055) / .05) ** 2) * (y > hy - .12); return v - n * (g * (.007 * age * m_ - .006 * (wide - 1) * 5))[:, None]
    P = [taken(G, 5200, shape=shape, focus=[(V(0, hy, .04), .16, 2.)])]; Hr = None
    if hair: P.append(taken(G, 1500, f'hair_{hair}_{sex}', part='hair', shape=lambda v, n: v + n * ((.002 + .014 * fbm(v, 60, 5, 2)) if wild else .002)[:, None] if wild else v + n * .002)); Hr = P[-1].hi.t
    if bun: H = Clay('Head', 'hair', .01); H.ell((0, hy + .075, -.085), (.045, .040, .040)); P.append(clay(G, H, .005, 160, run=0))
    if beard:
        B0 = P[0]; R = np.random.RandomState(4); L = []; vn = vertn(B0.v, B0.f); I = np.nonzero((B0.v[:, 1] < hy - .055) & (B0.v[:, 1] > hy - .125) & (B0.v[:, 2] > .0) & (B0.W[:, G.ix['Head']] > .5))[0]
        for k in range(int(110 + 60 * beard)): i = I[R.randint(len(I))]; L.append((B0.v[i] + R.uniform(-.006, .006, 3), vn[i] * .45 + V(0, -1, .25), R.uniform(.035, .06) * (1 + beard), R.uniform(.010, .017)))
        for m in (1, -1): [L.append((V(m * R.uniform(.004, .022), 1.571, .101), V(m * .8, -.5, .2), R.uniform(.025, .04), .009)) for _ in range(8)]
        P.append(tufts(G, B0, L, part='hair', bend=.1))
    if long_:
        f0 = 0. if not coat else .0; P.append(cloth(G, [f'Sk{i}_' for i in range(nS)], 3, (28, 9), lambda u, t: at(u + (.5 if coat else 0), t, .014, 2.), 'long', top='Hips', close=True) if not coat else cloth(G, [f'Sk{i}_' for i in (0, 1, 2, 3, 4, 5, 6, 7, 0)], 3, (28, 9), lambda u, t: at(.16 + u * (7.68 / 8), t, .012, 2.), 'long', top='Hips'))
    if coat: P.append(shellof(G, None, lambda X: np.where((X[:, 1] > .93) & (X[:, 1] < 1.455) & (np.abs(X[:, 0]) < .46) & ((np.abs(X[:, 0]) > .012 + .10 * sm(1.22, 1.42, X[:, 1])) | (X[:, 2] < 0)), 1, -1), .012, 'long', 1500, .014, shape=lambda v, n: shape(v, n * 0)))
    if apron: r2 = np.random.RandomState(3).rand(9); top_ = 1.26 if m_ else .99; P.append((lambda q: Piece(q[0], q[1], like(P[0].v if not long_ else np.concatenate([P[0].v, P[2 if hair else 1].v]), q[0], P[0].W if not long_ else np.concatenate([P[0].W, P[2 if hair else 1].W]), 12), 'apron', st=q[2], back=True))(sheet(np.array([[V((u - .5) * (.22 + .12 * sm(1.1, .95, y)) * wide, y, float(np.interp(y, [.4, .74, .98, 1.1, 1.3], [.27, .235, .160, .165, .165] if not m_ else [.19, .175, .165, .165, .165])) * (wide if y > .9 else 1) - .30 * ((u - .5) * (.5 if y < .95 else .4)) ** 2 * 4 + hz * .3) for u in np.linspace(0, 1, 7)] for y in np.linspace(top_, .46, 12)]))))
    if specs:
        for m in (1, -1): P.append(rigid(G, tube([V(m * .036 + .021 * math.cos(a), hy + .012 + .019 * math.sin(a), .108) for a in np.linspace(0, 6.283, 13)], .0022, 4), 'Head', 'metal')); P.append(rigid(G, tube([(m * .057, hy + .014, .107), (m * .080, hy + .014, .07), (m * .090, hy + .012, .01)], .0018, 4), 'Head', 'metal'))
        P.append(rigid(G, tube([(-.015, hy + .014, .109), (0, hy + .019, .113), (.015, hy + .014, .109)], .0020, 4), 'Head', 'metal'))
    if scarf: a_ = np.linspace(0, 6.283, 17); P.append(rigid(G, tube([V(.080 * math.sin(a), hy - .150 - .012 * math.cos(a), -.018 + .080 * math.cos(a)) for a in a_], .021, 6, .8), 'Neck', 'scarf')); P.append(rigid(G, tube([(.03, hy - .165, .075), (.045, hy - .25, .125), (.05, hy - .36, .135)], [.018, .026, .024], 6, .35, (1, 0, 0)), 'Spine2', 'scarf'))
    if cap == 'kerchief': P.append(shellof(G, None, lambda X: np.where((X[:, 1] > np.where(X[:, 2] > .02, 1.632 - .9 * np.maximum(0, np.abs(X[:, 0]) - .055), 1.52)) & (X[:, 1] > 1.50), 1, -1), lambda v: .016 + .010 * sm(.02, -.08, v[:, 2]), 'cap', 800, .014))
    if cap == 'cap': C = Clay('Head', 'cap', .02); C.ell((.0, hy + .092, -.015), (.112, .052, .128)); C.ell((0, hy + .070, .095), (.075, .010, .060), k=.01); C.plane((0, hy + .062, 0), (0, -1, .0)); P.append(clay(G, C, .005, 420, run=0))
    q = Rig.of(f'folk_{sex}1', bind=curl(18, 18))
    for a, b in (('Idle', 'Stand'), ('Walk', 'Walk'), ('Sit', 'Sit')):
        q.take(b, fps=12 if b != 'Walk' else 20); L, PS = q.clips[b]; o = []
        for i, p in enumerate(PS):
            z = Pose(G); n = len(p.d); z.d[:n] = p.d; z.t[:n] = p.t; t = i / (len(PS) - 1)
            if stoop and a != 'Sit': z.rot('Spine1', x=stoop); z.rot('Head', x=-stoop * .7)
            if wild: j = twitch(t, (.2, .012, 1), (.24, .012, -1), (.62, .015, 1), (.70, .012, -.8)); z.rot('Head', y=24 * j, z=12 * j); z.rot('Spine1', y=6 * j)
            if wide > 1.05 and a != 'Sit': z.rot('LeftArm', z=7); z.rot('RightArm', z=-7)
            o.append(z)
        G.clips[a] = (L, o)
    G.swing(('Idle', 'Walk'), {'Walk': 1.2}, .1)
    def paint(s):
        X = s.X; y = X[:, 1]; n = fbm(X, 10, 3, 4)
        if s.part == 'body':
            src = s.src; lum = grey(src); W = like(P[0].v, X, P[0].W, 3); g = lambda *b: sum(W[:, G.ix[q_]] for q_ in b); arm = g('LeftHand', 'RightHand') + g('LeftForeArm', 'RightForeArm') * (m_ and not coat); head = g('Head', 'Neck'); sat = src.max(1) - src.min(1); skin = np.clip(np.maximum(sm(.35, .6, head) * sm(1.45 if m_ else 1.30, 1.475 if m_ else 1.33, y), sm(.45, .6, arm)), 0, 1)
            if not m_: skin = np.maximum(skin, (y > 1.30) * (np.abs(X[:, 0]) < .10) * sm(.10, .16, sat))
            sh = np.clip(lum * 1.2 + .3, .5, 1.2)[:, None]; c = Skin('c', X, s.N); c.cv, c.cc = s.cv, s.cc; vest = sm(.30, .42, sat) * (y > .9) if m_ else ((y > .93) & (y < 1.28) & (np.abs(X[:, 0]) < .2)).astype(float); p_cloth(c, *shirt, 850, 3, .35); s.col = c.col * sh; s.hgt = c.hgt * .5; d = Skin('d', X, s.N); d.cv, d.cc = s.cv, s.cc; p_cloth(d, *top, 700, 5, .4); s.col = mix(s.col, d.col * sh, vest); d2 = Skin('e', X, s.N); d2.cv, d2.cc = s.cv, s.cc; p_cloth(d2, *legs, 700, 6, .5); s.col = mix(s.col, d2.col * sh, sm(.96, .94, y)); s.rough[:] = .9; b = sm(.47, .45, y); d3 = Skin('l', X, s.N); d3.cv, d3.cc = s.cv, s.cc; p_leather(d3); s.col = mix(s.col, d3.col, b); s.col = mix(s.col, d3.col, sm(.028, .020, np.abs(y - .985)))
            sk = src * (1.02, .97, .92) if m_ else src; l_ = grey(sk)[:, None]; sk = l_ + (sk - l_) * (.72 if m_ else .9); m2 = fbm(X, 40, 7, 3)[:, None]; sk = sk * (.93 + .14 * m2)
            if age: wr = ridge(X * [1, 2.4, 1], 30, 5, .05, 3) * (head > .5) * (.5 + .5 * sm(.09, .03, np.linalg.norm(np.stack([np.abs(X[:, 0]) - .045, y - hy - .01], 1), axis=1))); sk = mix(sk, sk * [.72, .62, .58], wr * .55 * age); sk = mix(sk, c8(196, 168, 148), .14 * age); s.hgt = np.where(skin > .5, -.0010 * wr * age, s.hgt)
            s.col = mix(s.col, sk, skin); s.rough = np.where(skin > .5, .7, s.rough); Hr is not None and scalp(s, Hr, hy + (.20 if cap == 'kerchief' or cap == 'cap' else .115), locks[0])
            if beard: jw = sm(.0, .012, hy - .045 - y - .25 * np.maximum(0, .06 - np.abs(X[:, 0])) * 0) * sm(-.01, .02, X[:, 2]) * skin * (y > hy - .14) * (np.abs(X[:, 0]) > .0); s.col = mix(s.col, c8(*locks[1]) * .6, jw * .7 * (np.linalg.norm((X - V(*MOUTH[sex])) / [.027, .010, .03], axis=1) > 1))
            if apron and m_: s.col = mix(s.col, c8(30, 24, 22), .45 * skin * sm(.5, .7, fbm(X, 18, 9, 3)))
        elif s.part == 'hair': p_fur(s, V(0, -1, -.3) + s.N * .1, *locks, 6, 520, .04)
        elif s.part == 'long': p_cloth(s, *(coat or skirt_), 800, 4, .45); s.col = mix(s.col, c8(*(coat or skirt_)[0]) * .7, .6 * sm(.35, .15, y))
        elif s.part == 'apron': (p_leather if m_ else (lambda q_: p_cloth(q_, *apron, 900, 5, .4)))(s); s.col = s.col if not m_ else mix(s.col, c8(16, 13, 12), .5 * sm(.5, .7, n))
        elif s.part in ('scarf', 'cap'): c = scarf if s.part == 'scarf' else (scarf or top); p_cloth(s, *c, 700, 6, .3); s.col = s.col * (.85 + .25 * (np.sin(s.X[:, 1] * 300 + s.X[:, 0] * 300) > 0))[:, None]
        elif s.part == 'metal': p_steel(s, (60, 46, 24), (160, 126, 70), (236, 206, 140), 3, .5)
    return save(G, P, paint, name, 2048, 1024, out=out, dark=.42, grow=grow)
@creature
def magda_f(out):
    """Magda of the Last Candle: about fifty, warm, has fed worse than you"""
    return person(out, 'magda_f', 'f', 'slick', ((52, 40, 32), (118, 98, 82), (184, 168, 150)), top=((48, 12, 14), (112, 34, 34), (164, 74, 62)), wide=1.22, arms=1.25, age=1.0, apron=((126, 118, 102), (196, 188, 168), (236, 230, 214)), skirt_=((30, 24, 20), (78, 60, 46), (126, 102, 80)), scarf=((40, 26, 22), (112, 70, 54), (170, 124, 98)), cap='kerchief')
@creature
def petru_m(out):
    """Petru, the smith"""
    return person(out, 'petru_m', 'm', 'classic', ((16, 13, 12), (46, 38, 34), (110, 98, 88)), top=((26, 24, 26), (62, 58, 60), (104, 100, 98)), shirt=((90, 78, 62), (150, 132, 106), (200, 184, 156)), wide=1.20, arms=1.7, age=.6, apron=True, beard=1., grow=1.06)
@creature
def weir_m(out):
    """Doctor Anselm Weir: thin, spectacled, tired, does not believe in vampires on principle"""
    return person(out, 'weir_m', 'm', 'slick', ((78, 76, 74), (142, 140, 136), (206, 204, 200)), top=((20, 26, 24), (50, 62, 56), (92, 106, 96)), wide=.90, arms=.8, age=1., coat=((14, 15, 20), (40, 42, 52), (84, 88, 100)), specs=True, scarf=((60, 58, 52), (134, 130, 118), (190, 186, 172)), stoop=9, grow=1.03)
@creature
def ionel_m(out):
    """Ionel: young, quick, a cap that was his father's"""
    return person(out, 'ionel_m', 'm', 'tousled', ((40, 24, 12), (104, 70, 40), (170, 128, 82)), top=((20, 34, 40), (48, 80, 92), (96, 136, 146)), wide=.90, arms=.75, scarf=((70, 10, 12), (150, 32, 30), (204, 82, 68)), cap='cap', grow=.90)
@creature
def renfield_m(out):
    """Renfield: a clean shirt once a year, a fly now and then"""
    return person(out, 'renfield_m', 'm', 'tousled', ((60, 54, 48), (120, 112, 102), (184, 176, 164)), top=((84, 78, 66), (142, 134, 116), (190, 182, 162)), shirt=((90, 84, 72), (150, 142, 124), (198, 190, 170)), legs=((60, 55, 47), (112, 104, 90), (160, 150, 132)), wide=.86, arms=.6, age=1., beard=.2, wild=True, stoop=16)

# ------------------------------------------------------------------------------------------------ run
if __name__ == '__main__':
    a = [x for x in sys.argv[1:] if not x.startswith('--')]; out = a.pop(0) if a and (os.path.isdir(a[0]) or '/' in a[0]) else MODELS
    for n in a or list(ALL): ALL[n](out)
