#!/usr/bin/env python3
"""The workshop part of make_creatures.py as it was on 2026-12-28, 19:31, kept apart so that make_dracula.py and make_quazzon.py always give the same result."""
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
    for p in pieces: at.add_mesh((p.v * p.dens).astype('f4'), p.f.astype('u4'))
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
