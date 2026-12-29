"""Pictures of the Duskmarch and Castle Dracula (2026-12-27).
  python mktex_dusk.py <textures dir> [name ...]      without names: all of them
How they are built (texels of 128 per repeat, for the tables in bl.py) stands in TABLE at the end. Pictures whose name is followed by _luma glow by
themselves. Everything is drawn here from nothing: no photos, no pictures of others."""
import sys, os, math, numpy as np, cv2
from PIL import Image
from scipy.spatial import cKDTree
S = 1024
OUT = (sys.argv[1] if len(sys.argv) > 1 else '.') + '/'
# ------------------------------------------------------------------ tools
def rng(s): return np.random.default_rng(s)
def XY(w=S, h=S): return np.meshgrid(np.arange(w, dtype=np.float32), np.arange(h, dtype=np.float32))
X, Y = XY()
def fbm(seed, beta=1.8, lo=2, hi=400, ax=1., ay=1., w=S, h=S):
    """soft noise that repeats at the edges; ax / ay stretch it"""
    fx, fy = np.meshgrid(np.fft.rfftfreq(w) * w / ax, np.fft.fftfreq(h) * h / ay); r = np.hypot(fx, fy); r[0, 0] = 1
    a = r ** (-beta / 2 - .5) * (r >= lo) * np.exp(-(r / hi) ** 2); a[0, 0] = 0
    v = np.fft.irfft2(np.fft.rfft2(rng(seed).standard_normal((h, w))) * a, s=(h, w)); return ((v - v.mean()) / v.std()).astype(np.float32)
def pad(a, p): return cv2.copyMakeBorder(a, p, p, p, p, cv2.BORDER_WRAP)
def blur(a, s, wrap=True):
    if s <= 0: return a
    a = a.astype(np.float32)
    if not wrap: return cv2.GaussianBlur(a, (0, 0), s)
    p = min(int(s * 3) + 2, min(a.shape[:2]) - 1); return cv2.GaussianBlur(pad(a, p), (0, 0), s)[p:-p, p:-p]
def sm(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def ramp(v, cols):
    v = np.clip(v, 0, 1) * (len(cols) - 1); i = np.minimum(v.astype(int), len(cols) - 2); f = (v - i)[..., None].astype(np.float32); C = np.array(cols, np.float32); return C[i] * (1 - f) + C[i + 1] * f
def lerp(a, b, t): t = np.asarray(t, np.float32); t = t[..., None] if t.ndim == 2 else t; return np.asarray(a, np.float32) * (1 - t) + np.asarray(b, np.float32) * t
def warp(a, dx, dy): return cv2.remap(a.astype(np.float32), (X + dx).astype(np.float32) % S, (Y + dy).astype(np.float32) % S, cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP)
def bez(a, b, c, d, n=22):
    t = np.linspace(0, 1, n + 1)[:, None]; a, b, c, d = [np.asarray(q, float) for q in (a, b, c, d)]; return a * (1 - t) ** 3 + 3 * b * t * (1 - t) ** 2 + 3 * c * t * t * (1 - t) + d * t ** 3
def curve(P, n=10, closed=False):
    """smooth line through points (Catmull-Rom); the points may carry a width as third number"""
    P = np.asarray(P, float); Q = np.concatenate([P[-1:], P, P[:2]]) if closed else np.concatenate([2 * P[:1] - P[1:2], P, 2 * P[-1:] - P[-2:-1]]); O = []
    for i in range(1, len(Q) - 2):
        a, b, c, d = Q[i - 1:i + 3]
        for t in np.linspace(0, 1, n, endpoint=False): O.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    if not closed: O.append(Q[-2])
    return np.array(O)
class Pen:
    """draws a mask four times as fine as the picture. wrap: 'x', 'y' or 'xy': what hangs over an edge comes in on the other side"""
    def __init__(s, w=S, h=S, k=3, wrap=''): s.w, s.h, s.k = w, h, k; s.a = np.zeros((h * k, w * k), np.uint8); s.wrap = wrap; s.st = [np.array([[1, 0, 0], [0, 1, 0.]])]
    def at(s, x=0, y=0, a=0, sx=1., sy=None):
        c, q = math.cos(math.radians(a)), math.sin(math.radians(a)); sy = sx if sy is None else sy; M = s.st[-1]; N = np.array([[c * sx, -q * sy, x], [q * sx, c * sy, y]]); s.st.append(np.c_[M[:, :2] @ N[:, :2], M[:, :2] @ N[:, 2] + M[:, 2]]); return s
    def __enter__(s): return s
    def __exit__(s, *a): s.st.pop()
    def _t(s, P): P = np.asarray(P, float).reshape(-1, 2); M = s.st[-1]; return P @ M[:, :2].T + M[:, 2]
    def _o(s): return [(a * s.w, b * s.h) for a in ((-1, 0, 1) if 'x' in s.wrap else (0,)) for b in ((-1, 0, 1) if 'y' in s.wrap else (0,))]
    def _f(s, P, v):
        lo, hi = P.min(0), P.max(0)
        for o in s._o():
            if hi[0] + o[0] < -4 or hi[1] + o[1] < -4 or lo[0] + o[0] > s.w + 4 or lo[1] + o[1] > s.h + 4: continue
            cv2.fillPoly(s.a, [np.round((P + o) * s.k * 16 - 8 + 8 * s.k / s.k).astype(np.int32)], int(v), cv2.LINE_AA, 4)
    def poly(s, P, v=255): s._f(s._t(P), v); return s
    def rect(s, x0, y0, x1, y1, v=255): return s.poly([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], v)
    def circ(s, x, y, r, v=255, ry=None, n=48, a=0): t = np.linspace(0, 2 * math.pi, n, endpoint=False); c, q = math.cos(a), math.sin(a); u, w = r * np.cos(t), (ry or r) * np.sin(t); return s.poly(np.stack([x + u * c - w * q, y + u * q + w * c], 1), v)
    def ring(s, x, y, r, w, v=255, n=72): t = np.linspace(0, 2 * math.pi, n + 1); O = np.stack([x + (r + w / 2) * np.cos(t), y + (r + w / 2) * np.sin(t)], 1); I = np.stack([x + (r - w / 2) * np.cos(t), y + (r - w / 2) * np.sin(t)], 1); return s.poly(np.concatenate([O, I[::-1]]), v)
    def line(s, P, w, v=255, w1=None, closed=False, cap=True):
        """stroke; w .. w1 its width from start to end, or a list with one width per point"""
        P = np.asarray(P, float); W = np.asarray(w, float) if np.ndim(w) else np.linspace(w, w if w1 is None else w1, len(P))
        if closed: P = np.concatenate([P, P[:1]]); W = np.append(W, W[0])
        k = math.sqrt(abs(np.linalg.det(s.st[-1][:, :2]))); P = s._t(P); W = W * k
        for i in range(len(P) - 1):
            a, b = P[i], P[i + 1]; d = b - a; L = np.hypot(*d)
            if L < 1e-6: continue
            n = np.array([-d[1], d[0]]) / L; s._f(np.array([a + n * W[i] / 2, b + n * W[i + 1] / 2, b - n * W[i + 1] / 2, a - n * W[i] / 2]), v)
        t = np.linspace(0, 2 * math.pi, 14, endpoint=False)
        for i in range(0 if cap else 1, len(P) - (0 if cap else 1)):
            if W[i] > 1.2: s._f(np.stack([P[i, 0] + W[i] / 2 * np.cos(t), P[i, 1] + W[i] / 2 * np.sin(t)], 1), v)
        return s
    def get(s): return cv2.resize(s.a, (s.w, s.h), interpolation=cv2.INTER_AREA).astype(np.float32) / 255
def draw(f, w=S, h=S, k=3, wrap=''): p = Pen(w, h, k, wrap); f(p); return p.get()
def dist(m, wrap=True):
    """how far inside the mask, in pixels"""
    p = 64; a = (m > .5).astype(np.uint8); a = pad(a, p) if wrap else cv2.copyMakeBorder(a, p, p, p, p, cv2.BORDER_REPLICATE); return cv2.distanceTransform(a, cv2.DIST_L2, 5)[p:-p, p:-p]
def swell(m, w, wrap=True): t = np.clip(dist(m, wrap) / w, 0, 1); return np.sqrt(np.clip(1 - (1 - t) ** 2, 0, 1)) * np.clip(m * 1.4, 0, 1)      # a round moulding over the mask
def bevel(m, w, wrap=True): return blur(np.clip(dist(m, wrap) / w, 0, 1), max(.6, w * .12), wrap)                                                    # a slanted edge
def slope(h, wrap=True):
    if wrap: return (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2, (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2
    q = cv2.copyMakeBorder(h.astype(np.float32), 1, 1, 1, 1, cv2.BORDER_REPLICATE); return (q[1:-1, 2:] - q[1:-1, :-2]) / 2, (q[2:, 1:-1] - q[:-2, 1:-1]) / 2
def normal(h, wrap=True):
    """h in pixels"""
    gx, gy = slope(h, wrap); n = np.dstack([-gx, gy, np.ones_like(gx)]); return n / np.linalg.norm(n, axis=2, keepdims=True)
LIGHT = np.array((-.42, .56, .714), np.float32)
def lit(c, h, amb=.50, key=.72, ao=((4, .05), (16, .03)), edge=.0, spec=0., tight=18, sc=(255, 246, 232), wrap=True, lo=.22):
    """light painted into the picture: from the upper left, hollows dark, worn edges bright. h in pixels"""
    n = normal(h, wrap); l = n @ LIGHT; k = amb + key * np.clip(l, 0, 1.2)
    for s, a in ao: k = k * np.clip(1 - a * np.maximum(blur(h, s, wrap) - h, 0), lo, 1)
    o = c * k[..., None]
    if edge: q = np.clip((h - blur(h, 2.2, wrap)) * edge, 0, 1); o = o + (np.array((196, 190, 200.)) - o) * q[..., None] * .5
    if spec: r = np.clip(l, 0, 1) ** tight; o = o + (np.asarray(spec, np.float32) * r)[..., None] * np.array(sc, np.float32)
    return o
def put(name, c, h=None, ns=1., alpha=None, luma=None, wrap=True, q=92, hs=.8):
    c = np.clip(c, 0, 255).astype(np.uint8)
    if alpha is not None: Image.fromarray(np.dstack([c, np.clip(alpha * 255, 0, 255).astype(np.uint8)])).save(OUT + name + '.png')
    else: Image.fromarray(c).save(OUT + name + '.jpg', quality=q)
    if h is not None: Image.fromarray(np.clip(normal(blur(h, hs, wrap) * ns, wrap) * 127.5 + 127.5, 0, 255).astype(np.uint8)).save(OUT + name + '_norm.jpg', quality=91)
    if luma is not None: Image.fromarray(np.clip(luma, 0, 255).astype(np.uint8)).save(OUT + name + '_luma.jpg', quality=91)
    print(name, flush=True)
def bleed(c, a, it=6):
    """colour runs on under the clear parts, so that no pale fringe shows at the edges"""
    m = (a > .6).astype(np.float32); f = c * m[..., None]; w = m
    for k in range(it):
        b = np.dstack([blur(f[..., q], 3 * 1.7 ** k) for q in range(3)]); bw = blur(w, 3 * 1.7 ** k); e = np.clip(bw * 40, 0, 1) * (1 - w); f = f + (b / np.maximum(bw, 1e-4)[..., None]) * e[..., None]; w = w + e
    return f / np.maximum(w, 1e-4)[..., None]
# ---- masonry
def courses(seed, rows, wmin, wmax, wob=1.6, joint=6, rnd=12, w=S, h=S):
    """-> how far inside its stone every pixel is, the stone's number, how many, and the place inside the stone (0..1, 0..1)"""
    r = rng(seed); wx = X + fbm(seed + 1, 2, 3, 30) * wob; wy = Y + fbm(seed + 2, 2, 3, 30) * wob; rh = S / rows; d = np.zeros((S, S), np.float32); I = np.zeros((S, S), int); U = np.zeros((S, S), np.float32); V = np.zeros((S, S), np.float32); k = 0; ro = np.floor(wy / rh).astype(int) % rows; ly = wy % rh
    for j in range(rows):
        while True:
            n = max(2, round(S / r.uniform(wmin, wmax))); e = r.uniform(.72, 1.28, n); e = np.cumsum(e / e.sum()) * S; e = (np.r_[0, e[:-1]] + r.uniform(0, S)) % S; e = np.sort(e); g = np.diff(np.r_[e, e[0] + S])
            if g.min() > wmin * .7 and g.max() < wmax * 1.35: break
        m = ro == j; x = wx[m] % S; x = np.where(x < e[0], x + S, x); i = np.searchsorted(e, x, 'right') - 1; a = e[i]; b = np.r_[e, e[0] + S][i + 1]; dx = np.minimum(x - a, b - x); dy = np.minimum(ly[m], rh - ly[m])
        qx = np.maximum(rnd - (dx - joint / 2), 0); qy = np.maximum(rnd - (dy - joint / 2), 0); d[m] = np.minimum(np.minimum(dx, dy) - joint / 2, rnd - np.hypot(qx, qy)); I[m] = k + i; U[m] = (x - a) / (b - a); V[m] = ly[m] / rh; k += n
    return d, I, k, U, V
def cells(seed, n, jit=.9, ax=1., bend=6.):
    """tiling cells: distance to the border between them, number"""
    r = rng(seed); gx = max(1, round((n * ax) ** .5)); gy = max(1, round(n / gx)); P = np.stack(np.meshgrid((np.arange(gx) + .5) / gx * S, (np.arange(gy) + .5) / gy * S), -1).reshape(-1, 2); P = P + (r.random(P.shape) - .5) * jit * np.array([S / gx, S / gy])
    Q = np.concatenate([P + [a * S, b * S] for a in (-1, 0, 1) for b in (-1, 0, 1)]); q = np.stack([(X + fbm(seed + 5, 2.2, 2, 20) * bend).ravel(), (Y + fbm(seed + 6, 2.2, 2, 20) * bend).ravel()], 1); _, i = cKDTree(Q).query(q, k=2); a, b = Q[i[:, 0]], Q[i[:, 1]]; m = (a + b) / 2; nn = (b - a) / np.linalg.norm(b - a, axis=1, keepdims=True)
    return ((m - q) * nn).sum(1).reshape(S, S).astype(np.float32), (i[:, 0] % len(P)).reshape(S, S), len(P)
def crackle(seed, n, w=1.4, keep=.5, bend=26.): d, i, k = cells(seed, n, 1., 1., bend); return np.exp(-(d / w) ** 2) * sm(-.2, .8, fbm(seed + 9, 2, 2, 14) + keep * 2 - 1)      # hairline cracks that come and go
def slant(a, k): return cv2.remap(a.astype(np.float32), X, ((Y + k * X) % S).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP)          # k whole: still repeats
def veins(seed, n=3, f=9., lo=2, hi=60, beta=2.4):
    """lines in stone: long, slanting, now thick, now gone"""
    o = np.zeros((S, S), np.float32)
    for k in range(n): w = fbm(seed + 20 + k, 2, 4, 90) * .09; v = np.exp(-((slant(fbm(seed + k, beta, 2, hi, ax=.34, ay=1.5 + .5 * k), 1 if k % 3 < 2 else -1) + w) * f * (.8 + .5 * k)) ** 2) * sm(-.4, 1.5, fbm(seed + 40 + k, 2, 2, 12)); o = np.maximum(o, v * (1 - .22 * k))
    return o
GOTH = [(46, 44, 53), (80, 77, 88), (112, 109, 119), (148, 144, 150)]
# ------------------------------------------------------------------ stone
def goth():
    """the castle's inside: dressed stone, close joints, cool grey with a breath of violet; damp has run down it for six hundred years"""
    d, I, k, U, V = courses(1200, 8, 150, 300, 1.3, 5, 9); r = rng(1201); t = r.random(k); hue = r.random(k); n = fbm(1202, 1.5, 3); f = fbm(1203, .8, 24); big = fbm(1204, 2.2, 1.5, 12); e = sm(-1, 7, d)
    ang = r.choice([-1., 1.], k)[I]; tool = np.sin((X * .72 * ang + Y * .70 + fbm(1205, 1.8, 3, 60) * 3) * .62) * sm(-.2, 1.2, fbm(1206, 1.8, 3, 40)) * sm(10, 26, d)                    # the mason's chisel
    chip = sm(1.35, 1.75, fbm(1207, 1.5, 6, 120) + .9 * sm(16, 2, d)) * sm(-1, 3, d); cr = crackle(1208, 26, 1.3, .22); pit = sm(1.9, 2.6, fbm(1209, 1.1, 24, 220))
    H = e * 7 + (t[I] - .5) * 3 * e + n * .55 + tool * .38 + f * .22 - chip * 3.4 - cr * 3 - pit * 1.2 + (sm(0, 1, U) - .5) * (hue[I] - .5) * 3
    c = ramp(.44 + (t[I] - .5) * .42 + n * .055 + f * .03 + tool * .018 + big * .035, GOTH); c = c * (1 + (hue[I][..., None] - .5) * np.array([.11, .02, -.08])); c = lerp(c, np.array([92, 82, 78.]), .22 * (hue[I] > .86)); c = lerp(c, ramp(.5 + f * .12, [(96, 94, 104), (150, 146, 152)]), chip * .55)
    c = lerp(ramp(.4 + f * .15 + n * .1, [(22, 20, 27), (44, 41, 50)]), c, sm(-1.5, 3.5, d)); o = lit(c, H, .47, .74, ((3, .075), (14, .035)), .075)
    st = fbm(1210, 1.5, 2, 200, ax=1.6, ay=.22); damp = sm(.25, 1.9, st + .5 * big); o = o * (1 - .30 * damp)[..., None]; salt = sm(1.5, 2.6, fbm(1211, 1.6, 3, 200, ax=1.5, ay=.4)) * .16; o = lerp(o, (164, 162, 172), salt); mos = sm(1.3, 2.4, fbm(1212, 1.9, 3, 120) + 1.4 * sm(7, -2, d)) * .36; o = lerp(o, ramp(.5 + f * .2, [(36, 44, 36), (72, 82, 58)]), mos)
    put('tr_goth', o, H, .55)
def gothblk():
    """outside: blocks as big as a man can lift with four others, faces left as they broke"""
    d, I, k, U, V = courses(1300, 6, 230, 420, 2.4, 9, 20); r = rng(1301); t = r.random(k); hue = r.random(k); n = fbm(1302, 1.6, 3); f = fbm(1303, .85, 24); e = sm(-2, 15, d); H = np.zeros((S, S), np.float32)
    sx, sy = r.uniform(-1, 1, (2, k)); q = np.zeros((S, S), np.float32)
    for j in range(4): a = r.uniform(0, 6.28, k)[I]; off = r.uniform(-.24, .30, k)[I]; q = q + np.maximum(((U - .5) * np.cos(a) * 1.5 + (V - .5) * np.sin(a) * .9) - off, 0) * 30                                                                     # flat breaks
    ridge = 1 - np.abs(fbm(1304, 1.9, 4, 90)); H = e * 13 + 11 * np.sqrt(np.clip(d / 70, 0, 1)) - q * .55 * e + ridge * 2.6 * e + n * 1.9 * e + f * .5; mar = sm(3, 7, d) * sm(20, 13, d); H = H - mar * 2.2; cr = crackle(1308, 18, 1.6, .25); H = H - cr * 4
    c = ramp(.40 + (t[I] - .5) * .34 + n * .07 + f * .04 + (ridge - .4) * .08, [(34, 33, 42), (66, 64, 76), (96, 94, 106), (132, 129, 138)]); c = c * (1 + (hue[I][..., None] - .5) * np.array([.14, .02, -.09]))
    c = lerp(ramp(.4 + f * .2, [(16, 15, 20), (34, 32, 40)]), c, sm(-2, 5, d)); o = lit(c, H, .40, .86, ((4, .055), (18, .028)), .06); st = fbm(1310, 1.5, 2, 160, ax=1.6, ay=.24); o = o * (1 - .28 * sm(.3, 2., st))[..., None]
    li = sm(1.2, 2.2, fbm(1311, 1.7, 5, 160)) * .38 * e; o = lerp(o, ramp(.5 + f * .2, [(96, 100, 92), (146, 148, 134)]), li); mos = sm(.8, 2., fbm(1312, 1.9, 3, 120) + 1.5 * sm(10, -3, d)) * .5; o = lerp(o, ramp(.5 + f * .22, [(30, 38, 28), (66, 76, 48)]), mos); put('tr_gothblk', o, H, .5)
def stonetone(seed, a=.5, cols=GOTH): n = fbm(seed, 1.5, 3); f = fbm(seed + 1, .85, 24); return ramp(a + n * .07 + f * .04 + fbm(seed + 2, 2.2, 2, 14) * .04, cols), n * .6 + f * .3
def quatrefoil(p, x, y, r, v=255, a=0):
    for k in range(4): t = a + k * math.pi / 2; p.circ(x + math.cos(t) * r * .46, y + math.sin(t) * r * .46, r * .50, v)
def lancet(x0, x1, y1, ys, k=1.0, n=18):
    """outline of a pointed arch: foot at y1, springing at ys; k 1 = equilateral"""
    w = x1 - x0; R = w * k; a = math.acos(max(-1, min(1, (R - w / 2) / R))); P = [(x0, y1), (x0, ys)]; P += [(x0 + R - R * math.cos(t), ys - R * math.sin(t)) for t in np.linspace(0, a, n)[1:]]; P += [(x1 - R + R * math.cos(t), ys - R * math.sin(t)) for t in np.linspace(a, 0, n)[1:]]; return np.array(P + [(x1, y1)])
def grow(P, d):
    """the same outline, d further out"""
    P = np.asarray(P, float); a = np.roll(P, 1, 0); b = np.roll(P, -1, 0); t1 = P - a; t2 = b - P; t1 /= np.maximum(np.linalg.norm(t1, axis=1, keepdims=True), 1e-6); t2 /= np.maximum(np.linalg.norm(t2, axis=1, keepdims=True), 1e-6); n = t1 + t2; n = np.stack([n[:, 1], -n[:, 0]], 1); n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-6); c = np.maximum((np.stack([t1[:, 1], -t1[:, 0]], 1) * n).sum(1), .35)[:, None]
    s = np.sign(sum(P[i - 1, 0] * P[i, 1] - P[i, 0] * P[i - 1, 1] for i in range(len(P)))); return P + n * d / c * s
def leaf(p, x, y, a, l, w=.5, v=255, lobes=2):
    """a gothic leaf: pointed, with side lobes"""
    with p.at(x, y, math.degrees(a)):
        p.poly(curve([(0, 0), (l * .3, -l * w * .42), (l * .62, -l * w * .34), (l, 0), (l * .62, l * w * .34), (l * .3, l * w * .42)], 6, True), v)
        for s in (-1, 1):
            for k in range(lobes): q = .16 + k * .27; p.poly(curve([(l * q, 0), (l * (q + .02), s * l * w * .5), (l * (q + .22), s * l * w * (.95 - k * .22)), (l * (q + .30), s * l * w * .34), (l * (q + .26), 0)], 5, True), v)
def rose(p, x, y, r, seed=0, v=255):
    """masks for a rose seen from above: list of petals from the outside in"""
    L = []; g = rng(seed)
    for ring_, (n, q, s) in enumerate(((5, .60, .50), (5, .36, .40), (4, .17, .27))):
        a0 = g.random() * 6.28
        for k in range(n): a = a0 + k * 2 * math.pi / n; L.append((x + math.cos(a) * r * q, y + math.sin(a) * r * q, r * s, a, ring_))
    return L
def rosetop(x, y, r, seed=0, w=S, h=S, wrap=''):
    """height (0..1) of a rose"""
    H = np.zeros((h, w), np.float32); x0, x1, y0, y1 = 0, w, 0, h; GX, GY = XY(w, h)
    for px, py, pr, a, k in rose(None, x, y, r, seed):
        for ox in ((-w, 0, w) if 'x' in wrap else (0,)):
            u = (GX - px - ox) * math.cos(a) + (GY - py) * math.sin(a); v = -(GX - px - ox) * math.sin(a) + (GY - py) * math.cos(a); q = np.clip(1 - (u / pr) ** 2 - (v / (pr * 1.12)) ** 2, 0, 1); cup = np.where(q > 0, .28 * k + .30 * np.sqrt(q) + .26 * sm(-.6, 1, u / pr) * sm(0, .25, q), 0); H = np.maximum(H, cup)
    return H
def gothtrim():
    """four carved bands, each closed above and below by its own mouldings"""
    H = np.zeros((S, S), np.float32); D = np.zeros((S, S), np.float32); q = S // 4; ly = Y % q
    prof = np.interp(ly[:, 0], [0, 2, 6, 20, 25, 29, 34, 40, 44, 212, 216, 222, 227, 231, 236, 250, 254, 256], [0, 5, 15, 15, 13, 9, 9, 12, 0, 0, 12, 9, 9, 13, 15, 15, 5, 0]).astype(np.float32); H += blur(np.broadcast_to(prof[:, None], (S, S)).copy(), 1.1); field = (sm(44, 47, ly) * sm(212, 209, ly))
    # 1 quatrefoils in rings
    def f1(p):
        for i in range(8): p.circ((i + .5) * 128, 128, 60); quatrefoil(p, (i + .5) * 128, 128, 50, 0, math.pi / 4)
    m = draw(f1, wrap='x'); a = swell(m, 9) * 9; H = np.where(Y < q, np.maximum(H, a * field), H); flower = np.zeros((S, S), np.float32)
    for i in range(8): flower = np.maximum(flower, rosetop((i + .5) * 128, 128, 20, 3 + i, wrap='x'))
    H = np.where((Y < q) & (flower > 0), 2 + flower * 13, H); sp = draw(lambda p: [p.poly([(i * 128 - 13, 128 + s * 66), (i * 128 + 13, 128 + s * 66), (i * 128, 128 + s * 30)]) for i in range(9) for s in (-1, 1)], wrap='x'); H = np.where(Y < q, np.maximum(H, swell(sp, 8) * 8 * field), H)
    # 2 a briar with roses
    cy = q + 128; W = lambda x: cy + 40 * math.sin(x / S * 2 * math.pi * 4); st = draw(lambda p: p.line([(x, W(x)) for x in range(-20, S + 21, 8)], 15, cap=False), wrap=''); L_ = Pen(wrap='x'); T_ = Pen(wrap='x'); g = rng(77)
    for i in range(16):
        x = (i + .25) * S / 16; s = 1 if math.sin(x / S * 8 * math.pi) < 0 else -1; sl = math.atan2(W(x + 4) - W(x - 4), 8); T_.poly([(x - 9, W(x) + s * 3), (x + 9, W(x) + s * 3), (x + 9, W(x) + s * 25)])
    for i in range(8): x = (i + .5) * S / 8 - 64; s = 1 if i % 2 else -1; leaf(L_, x + 6, W(x), s * 1.0, 58, .56); leaf(L_, x + 30, W(x + 30), s * .35 + .1, 50, .5); leaf(L_, x - 26, W(x - 26), math.pi - s * .55, 46, .5)
    b = np.maximum(np.maximum(swell(st, 7.5) * 10, swell(T_.get(), 6) * 9), swell(L_.get(), 12) * 7 - draw(lambda p: [p.line([((i + .5) * 128 - 58, W((i + .5) * 128 - 64)), ((i + .5) * 128 - 34, W((i + .5) * 128 - 64) + (46 if i % 2 else -46))], 3) for i in range(8)], wrap='x') * 3); ro = np.zeros((S, S), np.float32)
    for i in range(4): x = (i + .5) * 256 - 64 + (0 if i % 2 else 0); ro = np.maximum(ro, rosetop((x + 128) % S, W(x + 128) - 0, 43, 20 + i, wrap='x'))
    b = np.where(ro > 0, 4 + ro * 17, b); H = np.where((Y >= q) & (Y < 2 * q), np.maximum(H, b * np.maximum(field, (ro > .3) * 0)), H)
    # 3 blind arcade
    def f3(p):
        for i in range(12):
            x = i * S / 12; P = lancet(x + 12, x + S / 12 - 12, 2 * q + 214, 2 * q + 108, .92); p.poly(grow(P, 7)); p.poly(P, 0)
    m = draw(f3, wrap='x'); tre = draw(lambda p: [(p.circ((i + .5) * S / 12, 2 * q + 92, 11), p.circ((i + .5) * S / 12 - 10, 2 * q + 108, 11), p.circ((i + .5) * S / 12 + 10, 2 * q + 108, 11)) for i in range(12)], wrap='x'); arc = draw(lambda p: [p.poly(lancet((i * S / 12) + 12, (i + 1) * S / 12 - 12, 2 * q + 214, 2 * q + 108, .92)) for i in range(12)], wrap='x')
    b = 8 * (1 - arc) + swell(m, 5) * 5; tr = draw(lambda p: [(p.poly(lancet((i * S / 12) + 12, (i + 1) * S / 12 - 12, 2 * q + 140, 2 * q + 108, .92)), p.circ((i + .5) * S / 12, 2 * q + 90, 12, 0), p.circ((i + .5) * S / 12 - 11, 2 * q + 112, 12, 0), p.circ((i + .5) * S / 12 + 11, 2 * q + 112, 12, 0), p.rect((i * S / 12), 2 * q + 112, (i + 1) * S / 12, 2 * q + 150, 0)) for i in range(12)], wrap='x'); b = np.maximum(b, bevel(tr, 3) * 6); H = np.where((Y >= 2 * q) & (Y < 3 * q), np.maximum(H, b * field), H)
    # 4 twisted rope between four-petalled flowers
    lz = 3 * q + 128; tw = (X + (Y - lz) * .9) / S * 2 * math.pi * 24; rp = np.sqrt(np.clip(1 - ((Y - lz) / 26) ** 2, 0, 1)); b = np.where(rp > 0, rp * 9 + rp * 3.2 * np.sin(tw), 0); tooth = draw(lambda p: [p.poly([(x - 20, lz + s * 78), (x, lz + s * 48 - 8), (x + 20, lz + s * 78), (x, lz + s * 78 + 22)]) for i in range(24) for x in [(i + .5) * S / 24] for s in (-1, 1)], wrap='x'); X0 = (X % (S / 24)) - S / 48; yy = np.minimum(np.abs(Y - lz - 58), np.abs(Y - lz + 58))
    py = np.clip(1 - (np.abs(X0) + yy) / 21, 0, 1); b = np.maximum(b, py * 15 - 4 * np.exp(-((np.abs(X0) - yy) / 2.2) ** 2) * (py > 0)); H = np.where(Y >= 3 * q, np.maximum(H, b * field), H)
    c, h = stonetone(1400, .50); chip = sm(1.6, 2.1, fbm(1407, 1.5, 6, 120)) * 3; H2 = H + h * .8 - chip * sm(2, 10, H); deep = sm(9, 0, H); c = c * (1 - .42 * deep * field)[..., None]; joint = np.exp(-((np.minimum(ly, q - ly)) / 1.6) ** 2); c = c * (1 - .8 * joint)[..., None]
    o = lit(c, H2, .42, .84, ((3, .055), (12, .030)), .06); g_ = sm(.8, 2.2, fbm(1410, 1.7, 3, 120) + 1.0 * deep) * .32; o = lerp(o, (48, 50, 44), g_ * .6); put('tr_gothtrim', o, H2, .55)
def ossuary():
    """long bones stacked with their ends out, and a row of skulls on every second shelf of them"""
    H = np.full((S, S), -46, np.float32); C = np.zeros((S, S, 3), np.float32); C[:] = (20, 16, 15); r = rng(1500); K = np.full((S, S), -1, int); shade = np.ones((S, S), np.float32); no = [0]
    def lump(cx, cy, R, f, z, col, dark=None):
        """f(u, v) -> height 0..1 (or below 0 = nothing), drawn where it lies higher than what is there"""
        for ox in (-S, 0, S):
            for oy in (-S, 0, S):
                x0, x1, y0, y1 = [int(q) for q in (cx + ox - R, cx + ox + R, cy + oy - R, cy + oy + R)]; a0, a1, b0, b1 = max(0, x0), min(S, x1), max(0, y0), min(S, y1)
                if a0 >= a1 or b0 >= b1: continue
                u = X[b0:b1, a0:a1] - cx - ox; v = Y[b0:b1, a0:a1] - cy - oy; h, tint = f(u, v); m = (h > 0) & (h * R * .62 + z > H[b0:b1, a0:a1]); H[b0:b1, a0:a1][m] = (h * R * .62 + z)[m]; C[b0:b1, a0:a1][m] = (np.asarray(col) * tint[..., None])[m]
    ivory = lambda: ramp(np.array([[np.clip(r.normal(.55, .22), 0, 1)]]), [(104, 82, 60), (150, 128, 98), (188, 170, 136), (206, 194, 166)])[0, 0]
    def knob(cx, cy, R, a, z=None):
        """end of a thigh bone: two knuckles with a groove"""
        c, s = math.cos(a), math.sin(a)
        def f(u, v):
            p, q = (u * c + v * s) / R, (-u * s + v * c) / R; h = np.zeros_like(p); t = np.ones_like(p)
            for o in (-.40, .40): h = np.maximum(h, np.sqrt(np.clip(1 - ((p - o) / .54) ** 2 - (q / .66) ** 2, 0, 1)))
            g = np.exp(-(p / .13) ** 2) * (np.abs(q) < .62); h = h - .22 * g * (h > 0); pit = np.exp(-(((np.abs(p) - .42) / .16) ** 2 + (q / .20) ** 2)); return np.maximum(h, 0) * .8, (.80 + .22 * h) * (1 - .30 * g) * (1 - .16 * pit)
        lump(cx, cy, R, f, r.uniform(-14, -2) if z is None else z, ivory())
    def skull(cx, cy, R, tilt, turn):
        """seen from the front, no lower jaw"""
        c, s = math.cos(tilt), math.sin(tilt); el = lambda p, q, a, b, ra, rb: np.sqrt(np.clip(1 - ((p - a) / ra) ** 2 - ((q - b) / rb) ** 2, 0, 1))
        def f(u, v):
            p, q = (u * c + v * s) / R, (-u * s + v * c) / R; e = p - turn; h = np.maximum(el(p, q, 0, -.27, .72, .64), el(e, q, 0, .02, .60, .40) * .93); h = np.maximum(h, np.maximum(el(e, q, -.40, .25, .25, .15), el(e, q, .40, .25, .25, .15)) * .86); h = np.maximum(h, el(e, q, 0, .46, .35, .35) * .84); t = .82 + .20 * h; on = h > 0
            brow = np.exp(-((q + .075 + .16 * np.abs(np.abs(e) - .29)) / .05) ** 2) * (np.abs(e) < .56) * sm(.03, .12, np.abs(e)); h = h + brow * .07 * on; t = t * (1 + .10 * brow)
            for k in (-1, 1): x, y = e - k * .285, q - .115 - k * (e - k * .285) * .22; d = (np.abs(x / .215) ** 2.6 + np.abs(y / .185) ** 2.6) ** (1 / 2.6); w = sm(1.10, .74, d); h = h - w * .50 * on; t = t * (1 - .90 * w)
            wn = .035 + .34 * np.clip(q - .20, 0, .22); d = np.maximum(np.abs(e) / np.maximum(wn, .02), np.abs(q - .315) / .125); w = sm(1.12, .72, d); h = h - .34 * w * on; t = t * (1 - .88 * w)
            hol = np.maximum(np.exp(-(((e - .36) / .10) ** 2 + ((q - .46) / .13) ** 2)), np.exp(-(((e + .36) / .10) ** 2 + ((q - .46) / .13) ** 2))); h = h - .15 * hol * on; t = t * (1 - .30 * hol)
            te = (np.abs(e) < .285) & (q > .60) & (q < .795); w = .5 + .5 * np.cos(e / .285 * math.pi * 4.5); h = np.where(te & on, h - .09 * (1 - w) ** 4, h); t = np.where(te, t * (.62 + .46 * w ** .4) * 1.06, t); t = t * (1 - .30 * np.exp(-((q - .60) / .018) ** 2) * (np.abs(e) < .29)); t = t * (1 - .30 * np.exp(-((p - .05 * np.sin(q * 23)) / .010) ** 2) * (q < -.42)); t = t * (1 - .24 * np.maximum(np.exp(-(((p - .60) / .10) ** 2 + ((q + .02) / .20) ** 2)), np.exp(-(((p + .60) / .10) ** 2 + ((q + .02) / .20) ** 2))))
            return np.where(h > .02, h, 0) * .9, t
        lump(cx, cy, R, f, r.uniform(4, 14), ivory())
    def shaft(cx, cy, L, w, a):
        """a long bone lying across"""
        c, s = math.cos(a), math.sin(a)
        def f(u, v):
            p, q = (u * c + v * s) / L, (-u * s + v * c) / L; b = np.sqrt(np.clip(1 - (q / (w * (1 + .35 * p * p))) ** 2, 0, 1)) * (np.abs(p) < .80); k = np.zeros_like(p)
            for o in (-.82, .82):
                for y in (-.9, .9): k = np.maximum(k, np.sqrt(np.clip(1 - ((p - o) / (w * 1.9)) ** 2 - ((q - y * w) / (w * 1.35)) ** 2, 0, 1)))
            h = np.maximum(b, k * 1.15); return h * w * 1.35, .84 + .16 * h
        lump(cx, cy, L, f, r.uniform(-14, -4), ivory())
    for band in range(2):                                      # what lies further back fills the gaps
        for j in range(8):
            for i in range(12): knob((i + r.uniform(0, 1)) * S / 12, band * S / 2 + j * 64 + r.uniform(-20, 20), r.uniform(38, 48), r.uniform(-1.5, 1.5), r.uniform(-34, -26))
    for band in range(2):
        y0 = band * S / 2
        for i in range(5): shaft((i + r.uniform(.2, .8)) * S / 5, y0 + 268 + r.uniform(-6, 12), r.uniform(110, 140), r.uniform(.10, .13), r.uniform(-.13, .13))
        for j in range(5):
            y = y0 + 20 + j * 47 + (0 if j < 5 else 0); n = 14 + (j % 2)
            for i in range(n): knob((i + .5 * (j % 2) + r.uniform(-.12, .12)) * S / n, y + r.uniform(-6, 6), r.uniform(37, 45), r.uniform(-.5, .5) + (1.57 if r.random() < .25 else 0))
        for i in range(12): knob((i + r.uniform(.2, .8)) * S / 12, y0 + 272 + r.uniform(0, 18), r.uniform(30, 38), r.uniform(-.8, .8)); knob((i + r.uniform(.2, .8)) * S / 12, y0 + 486 + r.uniform(-10, 8), r.uniform(32, 40), r.uniform(-.8, .8))
        for i in range(6): skull((i + .5 + .5 * band) * S / 6 + r.uniform(-9, 9), y0 + 380 + r.uniform(-9, 9), r.uniform(98, 108), r.uniform(-.24, .24), r.uniform(-.11, .11))
    n = fbm(1503, 1.4, 4); f = fbm(1504, .8, 30); H = np.maximum(H, -40 + n * 5); hh = blur(H, 1.) + n * .7 + f * .3 - crackle(1505, 60, 1.2, .3) * 1.6 * (H > -20); C = C * (1 + n * .07 + f * .05)[..., None]; dep = sm(6, -34, H); C = C * (1 - .62 * dep)[..., None]; du = sm(.1, 1.8, fbm(1506, 1.8, 3, 90)) * .35; C = lerp(C, (86, 70, 54), du); o = lit(C, hh * .62, .36, .86, ((5, .050), (20, .030)), .05, lo=.12); put('tr_ossuary', o, hh, .36)
def marble(seed, cols, vc, vk, dark=None, n=3, f=8.):
    a = fbm(seed, 2.0, 2, 90); b = fbm(seed + 1, 1.2, 8); q = warp(a, fbm(seed + 2, 2.2, 2, 20) * 46, fbm(seed + 3, 2.2, 2, 20) * 46); c = ramp(.5 + q * .17 + b * .035, cols)
    if dark is not None: c = lerp(c, dark, veins(seed + 60, 2, 5., 2, 40) * .62)
    v = veins(seed + 10, n, f); return lerp(c, vc, np.clip(v * vk, 0, 1)), q, v
BLACK = [(17, 16, 21), (31, 29, 37), (50, 47, 57)]; BLOOD = [(38, 7, 11), (72, 15, 20), (108, 31, 33)]
def gothfloor():
    """black and blood red marble, one tile 64 texels: clipped corners, a brass stud where four meet"""
    q = S // 2; bk, qa, va = marble(1600, BLACK, (150, 142, 146), .78, None, 3, 10.); rd, qb, vb = marble(1650, BLOOD, (190, 134, 120), .55, (26, 5, 9), 3, 9.); lx, ly = X % q, Y % q; ex = np.minimum(lx, q - lx); ey = np.minimum(ly, q - ly); chk = ((X // q).astype(int) + (Y // q).astype(int)) % 2 == 0
    cor = (ex + ey) / 1.4142 - 58; e = np.minimum(np.minimum(ex, ey), cor); stud = 58 - (ex + ey) / 1.4142; st = stud > 0; c = np.where(chk[..., None], bk, rd); r = rng(1601); t = fbm(1602, 1.6, 2, 30)
    inn = np.minimum(e - 40, 1e9); line_ = np.exp(-((e - 40) / 3.2) ** 2); br = ramp(.42 + fbm(1603, 1.2, 6) * .13, [(56, 38, 18), (116, 84, 40), (172, 134, 74)]); c = lerp(c, np.where(chk[..., None], rd * .82, bk * 1.05), sm(-4, -10, inn) * .0); c = lerp(c, br, sm(4.6, 2.6, np.abs(e - 40)) * (e > 0)); g = np.minimum(np.abs(e), 99)
    rx, ry = np.where(lx > q / 2, lx - q, lx), np.where(ly > q / 2, ly - q, ly); rr = np.hypot(rx, ry); ra = np.arctan2(ry, rx); pet = 23 + 9 * np.cos(ra * 8); eng = np.maximum(np.exp(-((rr - pet) / 2.1) ** 2), np.maximum(np.exp(-((rr - 9) / 2.) ** 2), np.exp(-((stud - 9) / 2.) ** 2))); sc = ramp(.36 + stud / 58 * .16 + fbm(1604, 1.2, 6) * .10 - .16 * sm(.3, 2., fbm(1608, 1.7, 3, 90)), [(48, 32, 16), (112, 80, 38), (176, 136, 74), (216, 180, 112)]) * (1 - .66 * eng)[..., None]; c = np.where(st[..., None], sc, c); H = np.where(st, 2 + 3.4 * np.clip(stud / 8, 0, 1) - eng * 2.4, 3 * sm(0, 5, e)) - 1.2 * sm(4.6, 2.6, np.abs(e - 40)) * (e > 0); jn = np.where(st, np.abs(stud), e); c = c * (.20 + .80 * sm(0, 4.5, jn))[..., None]
    cr = crackle(1605, 9, 1.4, .10, 40.); c = c * (1 - .6 * cr)[..., None]; H = H - cr * 1.6 + fbm(1606, 1.6, 3) * .18; du = sm(-.3, 2., fbm(1607, 1.8, 2, 60)) * .16 + .10 * sm(22, 2, jn); c = lerp(c, (92, 84, 88), du * .6); c = c * (1 + .06 * t)[..., None]; c = c * (1.06 + .16 * sm(q * 1.1, 0, lx + ly) - .08)[..., None]
    o = lit(c, H, .66, .52, ((3, .05),), .0); put('tr_gothfloor', o, H, .55)
def bloodmarble():
    c, q, v = marble(1700, [(34, 6, 10), (66, 13, 19), (98, 26, 30), (126, 50, 48)], (196, 152, 136), .62, (20, 4, 8), 4, 9.); d, i, k = cells(1701, 34, .95, 1., 30.); t = rng(1702).random(k); br = sm(.55, 1.4, fbm(1703, 2.2, 2, 12)); c = c * (1 + (t[i] - .5) * .42 * br)[..., None]; c = lerp(c, (30, 6, 10), np.exp(-(d / 3.2) ** 2) * br * .75); f = fbm(1704, .9, 30); c = c * (1 + f * .03)[..., None]; H = -v * .5 - np.exp(-(d / 3.) ** 2) * br * .7 + f * .05
    o = lit(c, H, .64, .52, ((3, .05),)); put('tr_bloodmarble', o * 1.04, H, .5)
# ------------------------------------------------------------------ wood, cloth, plaster, roof
def grain(seed, vert=True, k=.06): return fbm(seed, 1.25, 2, 400, ax=1 if vert else k, ay=k if vert else 1)
OAK = [(24, 14, 11), (50, 30, 21), (80, 50, 33), (116, 78, 52)]
def gothpanel():
    """dark oak panelling, one panel 64 texels: linenfold and a carved rose window by turns"""
    q = S // 2; lx, ly = X % q, Y % q; e = np.minimum(np.minimum(lx, q - lx), np.minimum(ly, q - ly)); vert = np.minimum(lx, q - lx) < 46; g1 = grain(1800); g2 = grain(1801, False); f = fbm(1802, .9, 30); fr = 1 - sm(43, 47, e); pn = sm(62, 66, e); chk = ((X // q).astype(int) + (Y // q).astype(int)) % 2 == 0
    H = fr * 15; bead = np.exp(-((e - 54) / 5.) ** 2) * 9; H = H + bead; u = lx - q / 2; fold = 15 * np.abs(np.sin(u / 31.)) ** .6 + 5 * np.cos(u / 15.5); end = 26 * np.abs(np.sin(u / 31.)) + 10; top = sm(74 + 0 * end, 84, ly - end * .5) * sm(q - 74, q - 84, ly + end * .5); LF = (fold + 5) * top * pn
    def tr(p):
        for ax in (0, 1):
            for ay in (0, 1):
                if (ax + ay) % 2 == 0: continue
                cx, cy = ax * q + q / 2, ay * q + q / 2
                p.circ(cx, cy, 186);
                for k in range(8):
                    a = k * math.pi / 4; b = a + math.pi / 8; p.circ(cx + math.cos(a) * 122, cy + math.sin(a) * 122, 43, 0); p.poly([(cx + math.cos(a - .20) * 70, cy + math.sin(a - .20) * 70), (cx + math.cos(a + .20) * 70, cy + math.sin(a + .20) * 70), (cx + math.cos(a + .30) * 122, cy + math.sin(a + .30) * 122), (cx + math.cos(a - .30) * 122, cy + math.sin(a - .30) * 122)], 0); p.circ(cx + math.cos(b) * 158, cy + math.sin(b) * 158, 14, 0)
                p.circ(cx, cy, 58, 0)
                for sx in (-1, 1):
                    for sy in (-1, 1): p.poly(curve([(cx + sx * 182, cy + sy * 182), (cx + sx * 108, cy + sy * 178), (cx + sx * 146, cy + sy * 146), (cx + sx * 178, cy + sy * 108)], 8, True))
    m = draw(tr); TR = swell(m, 9) * 11; ro = np.zeros((S, S), np.float32)
    for ax, ay in ((0, 1), (1, 0)): ro = np.maximum(ro, rosetop(ax * q + q / 2, ay * q + q / 2, 52, 7 + ax))
    TR = np.where(ro > 0, 3 + ro * 16, TR); H = H + np.where(chk, LF, TR * pn); peg = np.zeros((S, S), np.float32)
    for sx in (24, q - 24):
        for sy in (24, q - 24): peg = np.maximum(peg, np.sqrt(np.clip(1 - ((lx - sx) ** 2 + (ly - sy) ** 2) / 81, 0, 1)))
    H = H + peg * 3; gr = np.where(vert | (e > 46), g1, g2); t = rng(1803).random((4, 4)); v = .47 + gr * .10 + f * .03 + (t[(Y // q).astype(int), (X // q).astype(int)] - .5) * .16 + H * .008; c = ramp(v, OAK); jo = np.exp(-((np.minimum(np.abs(lx - 46), np.abs(lx - q + 46)) + 99 * ((e < 46) & (np.minimum(ly, q - ly) > 46) == False)) / 2.) ** 2) * (np.minimum(ly, q - ly) < 46); gap = np.minimum(lx, q - lx) < 1.6; c = c * (1 - .7 * np.maximum(jo, gap * 1.))[..., None]
    H2 = H + gr * .55 - jo * 3; o = lit(c, H2, .44, .74, ((3, .06), (12, .032)), .05, spec=.17, tight=12, sc=(255, 214, 170)); o = o * (1 - .22 * sm(.6, 2., fbm(1805, 1.9, 2, 40)))[..., None]; put('tr_gothpanel', o, H2, .55)
def thread(k=8): return np.sin(X * 2 * math.pi / k) * .5 + np.sin(Y * 2 * math.pi / k) * .5
GOLDT = [(60, 40, 16), (126, 92, 40), (182, 144, 72), (228, 200, 132)]
def dragon(p, eye=True):
    """the crest of the house: a dragon with its wings up, its tail wound once round a drop of blood. Box about -500..500, head up"""
    for s in (-1, 1):
        with p.at(0, 0, 0, s, 1):
            # wing: arm, four fingers, skin between them scalloped
            A = (30, -92); E = (196, -286); W = (300, -218); tips = [(470, -330), (486, -118), (420, 62), (286, 170)]; edge = []
            sk = [A, (110, -230), E, (300, -330), tips[0]]
            for a, b in zip(tips, tips[1:]): m = ((a[0] + b[0]) / 2 - 44, (a[1] + b[1]) / 2 - 6); sk += list(bez(a, (a[0] - 34, a[1] + (b[1] - a[1]) * .25), (m[0] - 8, m[1]), b, 12)[1:])
            sk += list(bez(tips[-1], (220, 90), (130, 60), (52, 40), 12)[1:]); p.poly(sk)
            for t in tips: P = bez(W, (W[0] + (t[0] - W[0]) * .35 + 10, W[1] + (t[1] - W[1]) * .2 - 14), (W[0] + (t[0] - W[0]) * .75 + 12, W[1] + (t[1] - W[1]) * .65), t, 14)
    return p
def dragonlines(p):
    """what is cut into the wings: the fingers' edges"""
    for s in (-1, 1):
        with p.at(0, 0, 0, s, 1):
            W = (214, -280)
            for t in ((486, -118), (420, 62), (286, 170), (150, 70)): p.line(bez(W, (W[0] + (t[0] - W[0]) * .40 + 26, W[1] + (t[1] - W[1]) * .14), (W[0] + (t[0] - W[0]) * .85 + 18, W[1] + (t[1] - W[1]) * .60), t, 16), 9, w1=5)
            p.line([(40, -84), (120, -214), (214, -280)], 9); p.line(bez((214, -280), (300, -322), (380, -330), (452, -326), 10), 8, w1=4)
def dragonbody(p):
    # neck and head look to the left; the body hangs down into the tail
    B = curve([(-20, -330, 40), (24, -300, 52), (34, -240, 62), (6, -170, 84), (-6, -90, 122), (0, 0, 128), (10, 90, 104), (30, 170, 76)], 10); p.line(B[:, :2], B[:, 2])
    T = curve([(30, 170, 76), (70, 240, 60), (104, 322, 48), (62, 404, 40), (-34, 428, 34), (-112, 376, 29), (-104, 296, 25), (-40, 262, 21), (28, 280, 17), (52, 330, 13)], 12); p.line(T[:, :2], T[:, 2])
    p.poly([(52, 322), (92, 330), (108, 372), (70, 360), (42, 384), (36, 346)])                                                    # barb at the end of the tail
    p.poly(curve([(0, -372), (-44, -384), (-86, -366), (-128, -346), (-168, -334), (-176, -316), (-150, -306), (-108, -308), (-82, -296), (-40, -292), (20, -286), (34, -330)], 6, True))      # skull and upper jaw
    p.poly(curve([(-30, -300), (-74, -282), (-122, -276), (-148, -286), (-152, -270), (-118, -254), (-70, -254), (-22, -266)], 6, True))                      # lower jaw
    for a, b, c in (((-6, -366), (44, -424), (96, -438)), ((14, -346), (66, -384), (122, -384))): P = bez(a, b, b, c, 12); p.line(P, 24, w1=3)                                                          # horns
    p.poly([(-104, -262), (-92, -226), (-78, -262)]); p.poly([(-162, -330), (-170, -356), (-148, -338)])
    for k in range(7): y = -262 + k * 32; x = 62 - k * 1.5 + 8 * math.sin(k); p.poly([(x - 16, y - 16), (x + 24, y - 6), (x - 12, y + 18)]) if k < 3 else None                          # crest of the neck
    for s in (-1, 1):                                                                                                               # legs with talons
        with p.at(0, 0, 0, s, 1):
            L = curve([(40, 60, 74), (112, 92, 62), (150, 156, 40), (128, 214, 26), (150, 246, 24)], 8); p.line(L[:, :2], L[:, 2])
            for a in (-.75, -.1, .55, 1.25): P = bez((150, 246), (150 + 26 * math.sin(a + .5), 246 + 26 * math.cos(a + .5)), (150 + 52 * math.sin(a + .2), 246 + 40 * math.cos(a + .2)), (150 + 60 * math.sin(a - .15), 246 + 62 * math.cos(a - .15)), 8); p.line(P, 18, w1=2)
def dragoncut(p):
    """belly plates, eye, mouth, joints"""
    B = curve([(10, -232, 0), (-8, -170, 0), (-16, -90, 0), (-10, 0, 0), (0, 90, 0), (22, 168, 0)], 8)[:, :2]
    for k in range(3, len(B) - 2, 3): w = 26 + 14 * math.sin(k / len(B) * math.pi); p.line(bez(B[k] + [-w, -7], B[k] + [-w * .4, 9], B[k] + [w * .4, 9], B[k] + [w, -7], 8), 6)
    p.poly([(-92, -340), (-66, -352), (-54, -334), (-76, -330)]); p.line([(-150, -298), (-104, -290), (-62, -282)], 5); p.circ(-160, -322, 4)
    for s in (-1, 1):
        with p.at(0, 0, 0, s, 1): p.line(bez((58, 20), (98, 40), (112, 92), (80, 118), 10), 6)
def drop(p, x, y, r): P = [(x, y - r * 1.75)]; p.poly(list(bez((x, y - r * 1.75), (x + r * .30, y - r * 1.0), (x + r, y - r * .5), (x + r, y + r * .1), 10)) + list(bez((x + r, y + r * .1), (x + r, y + r * 1.32), (x - r, y + r * 1.32), (x - r, y + r * .1), 16)) + list(bez((x - r, y + r * .1), (x - r, y - r * .5), (x - r * .30, y - r * 1.0), (x, y - r * 1.75), 10)))
def dragonban():
    """tapestry with the crest, 'fit'; meant for hangings about twice as high as wide, so the drawing is squashed"""
    k = .52                                                                                                                          # height of the picture seen: 1024 wide = 1970 high
    P = lambda f, wrap='': draw(lambda p: (p.at(0, 0, 0, 1, k), f(p)), wrap=wrap); HH = S / k; yy = Y / k; n1 = fbm(1900, 1.9, 2, 40); n2 = fbm(1901, 1.2, 5, 300, ax=2., ay=.35)
    d1 = P(lambda p: (p.at(512, 830, 0, .735, .90), dragon(p))); dl = P(lambda p: (p.at(512, 830, 0, .735, .90), dragonlines(p))); d2 = P(lambda p: (p.at(512, 830, 0, .735, .90), dragonbody(p))); dc = P(lambda p: (p.at(512, 830, 0, .735, .90), dragoncut(p))); dr = P(lambda p: drop(p, 498, 1152, 33))
    def frame(p):
        for o, w in ((34, 20), (66, 5), (128, 5)): p.line([(o, o), (S - o, o), (S - o, HH - o), (o, HH - o)], w, closed=True)
        for x in (97, S - 97):
            for i in range(24): y = 150 + i * (HH - 300) / 23; p.poly([(x, y - 27), (x + 17, y), (x, y + 27), (x - 17, y)]);
        for y in (97, HH - 97):
            for i in range(11): x = 150 + i * (S - 300) / 10; p.poly([(x, y - 17), (x + 27, y), (x, y + 17), (x - 27, y)])
        for sx in (97, S - 97):
            for sy in (97, HH - 97): p.ring(sx, sy, 19, 7)
    def field(p):
        # thorn rings above and below the beast, three crowns' points, a moon
        p.ring(512, 330, 104, 13); p.ring(512, 330, 128, 5)
        for i in range(16): a = i * math.pi / 8; p.poly([(512 + math.cos(a - .07) * 128, 330 + math.sin(a - .07) * 128), (512 + math.cos(a + .07) * 128, 330 + math.sin(a + .07) * 128), (512 + math.cos(a + .04) * 160, 330 + math.sin(a + .04) * 160)])
        t = np.linspace(-2.35, 2.35, 40); O = [(512 + 72 * math.cos(q + math.pi), 330 + 72 * math.sin(q + math.pi)) for q in t]; I = [(512 + 26 + 58 * math.cos(q + math.pi), 330 + 58 * math.sin(q + math.pi)) for q in t[::-1] * .92]; p.poly(O + I)
        for s in (-1, 1):
            with p.at(512, 1560, 0, s, 1):
                p.line(bez((0, 90), (110, 110), (190, 20), (300, 46), 24), 15, w1=9); p.line(bez((300, 46), (360, 60), (372, -30), (310, -34), 14), 9, w1=5)
                for t_, sd in ((.18, 1), (.34, -1), (.5, 1), (.66, -1), (.82, 1)): b = bez((0, 90), (110, 110), (190, 20), (300, 46), 50); c = b[int(t_ * 50)]; e_ = b[int(t_ * 50) + 1] - c; e_ /= np.hypot(*e_); nn = np.array([-e_[1], e_[0]]) * sd; p.poly([c - e_ * 9, c + e_ * 9, c + nn * 32 + e_ * 13])
                leaf(p, 150, 62, -1.15, 78, .5); leaf(p, 232, 34, .95, 66, .5); leaf(p, 60, 96, 1.2, 60, .5)
        for x in (200, 824): p.poly([(x, 240), (x + 13, 300), (x + 60, 313), (x + 13, 326), (x, 386), (x - 13, 326), (x - 60, 313), (x - 13, 300)])
    fr = P(frame); fi = P(field); rr = rosetop(512, 1560 * k + 40, 64, 5); wear = sm(1.25, 2.3, n1 * .8 + n2 * .7 + 1.1 * sm(HH * .80, HH, yy))
    we = thread(8); sat = np.sin((X * .9 + yy * .55) * .55); fold = np.cos(X * .0215 + .5 * np.sin(yy * .003)) * .55 + np.cos(X * .051 + 1.1 + .4 * np.sin(yy * .004)) * .30; dm = (((X % 128) - 64) / 64) ** 2 + (((yy + ((X // 128) % 2) * 64) % 128 - 64) / 64) ** 2; dama = np.exp(-((dm - .52) / .10) ** 2) * .5 + np.exp(-(dm / .06) ** 2) * .5
    c = ramp(.46 + n1 * .05 + n2 * .035 + we * .05 + dama * .10, [(30, 5, 10), (76, 12, 19), (114, 24, 28), (150, 48, 43)]); inn = P(lambda p: p.poly([(128, 128), (S - 128, 128), (S - 128, HH - 128), (128, HH - 128)])); c = lerp(ramp(.45 + n1 * .06 + we * .06 + n2 * .03, [(12, 10, 14), (30, 25, 33), (56, 48, 58)]), c, inn)
    body = np.clip(d1 * .98 + d2, 0, 1); gold = np.clip(np.maximum(fr, fi) + body, 0, 1); gc = ramp(.50 + sat * .13 + n1 * .06 + d2 * .10 - d1 * (1 - d2) * .10, GOLDT); blackw = d1 * (1 - d2); gc = lerp(gc, ramp(.55 + sat * .12 + n1 * .05, [(14, 11, 15), (42, 35, 44), (82, 70, 82)]), blackw * .94)
    c = lerp(c * (1 - .55 * blur(np.roll(gold, 5, 0), 5) * (1 - gold))[..., None], gc, gold); ed = np.clip(blur(d1, 2.2) * (1 - d1) * 3 + 0, 0, 1); out_ = draw(lambda p: (p.at(0, 0, 0, 1, k), p.at(512, 830, 0, .735, .90), dragon(p))); rim = np.clip(sm(9, 5, dist(d1, False)) * d1 * (1 - d2), 0, 1); c = lerp(c, ramp(.6 + sat * .12, GOLDT), np.clip(rim + dl * d1 * (1 - d2), 0, 1) * .95); brim = np.clip(sm(6, 3, dist(d2, False)) * d2 * (dist(d2, False) < 6), 0, 1); c = lerp(c, (64, 34, 14), np.clip(dc * d2 * .85 + brim * .35, 0, 1)); c = lerp(c, ramp(.6 + sat * .1, [(96, 8, 12), (176, 20, 22), (226, 70, 54)]), dr)
    rm = (rr > 0) * 1.; c = lerp(c, ramp(rr * 1.1, [(70, 6, 12), (150, 22, 28), (206, 66, 58)]), rm)
    H = we * .22 + fold * 9 + blur(gold, 1.) * 2.6 + sat * .30 * gold - dc * 1.4 * d2 + rr * 4; sh = np.clip(.86 + .16 * fold - slope(blur(fold * 60, 3))[0] * .30, .42, 1.3); c = c * sh[..., None]; hem = np.minimum(np.minimum(X, S - 1 - X), np.minimum(yy, HH - 1 - yy)); c = c * (.50 + .50 * sm(0, 16, hem))[..., None]; c = lerp(c, np.array([62, 50, 48.]) * (1 + we * .25)[..., None], wear * .75); c = c * (1 - .26 * sm(HH * .72, HH, yy))[..., None]; put('tr_dragonban', c * 1.06, H, .5, wrap=False)
def carpetred():
    """runner: gold edges left and right, lies along the picture's height ('fit' across, repeats along)"""
    we = thread(8); n = fbm(2000, 1.8, 2, 60); f = fbm(2001, 1., 20); e = np.minimum(X, S - 1 - X)
    def gold(p):
        for x in (30, S - 30): p.line([(x, -9), (x, S + 9)], 22, cap=False)
        for x in (190, S - 190): p.line([(x, -9), (x, S + 9)], 12, cap=False)
        for s, x in ((1, 110), (-1, S - 110)):
            for i in range(8): y = i * 128 + 64; p.poly([(x - 48, y), (x, y - 46), (x + 48, y), (x, y + 46)]); p.poly([(x - 30, y), (x, y - 28), (x + 30, y), (x, y + 28)], 0); p.circ(x, y, 10); p.circ(x, y + 64, 9)
        for j, (cx, cy) in enumerate(((512, 256), (512, 768))):
            if j == 0:
                for q, w in ((214, 13), (184, 5)): p.poly(curve([(cx, cy - q * 1.02), (cx + q * .55, cy - q * .55), (cx + q * 1.12, cy), (cx + q * .55, cy + q * .55), (cx, cy + q * 1.02), (cx - q * .55, cy + q * .55), (cx - q * 1.12, cy), (cx - q * .55, cy - q * .55)], 8, True)); q -= w; p.poly(curve([(cx, cy - q * 1.02), (cx + q * .55, cy - q * .55), (cx + q * 1.12, cy), (cx + q * .55, cy + q * .55), (cx, cy + q * 1.02), (cx - q * .55, cy + q * .55), (cx - q * 1.12, cy), (cx - q * .55, cy - q * .55)], 8, True), 0)
                for k in range(8): leaf(p, cx + math.cos(k * math.pi / 4) * 62, cy + math.sin(k * math.pi / 4) * 62, k * math.pi / 4, 92 if k % 2 == 0 else 72, .46)
                p.ring(cx, cy, 44, 10); p.circ(cx, cy, 20)
            else:
                p.poly([(cx, cy - 150), (cx + 118, cy), (cx, cy + 150), (cx - 118, cy)]); p.poly([(cx, cy - 128), (cx + 100, cy), (cx, cy + 128), (cx - 100, cy)], 0); drop(p, cx, cy + 14, 38)
        for s in (-1, 1):
            for cy in (0, 512, 1024): x = 512 + s * 214; p.line(bez((512 + s * 128, cy), (x - s * 20, cy - 60), (x + s * 74, cy - 50), (x + s * 58, cy + 6), 14), 12, w1=7); p.line(bez((512 + s * 128, cy), (x - s * 20, cy + 60), (x + s * 74, cy + 50), (x + s * 58, cy - 6), 14), 12, w1=7); leaf(p, x + s * 8, cy - 38, -1.57, 52, .5); leaf(p, x + s * 8, cy + 38, 1.57, 52, .5)
    g = draw(gold, wrap='y'); bd = sm(44, 48, e) * sm(182, 178, e); dm = np.exp(-((((X - 512) % 128 - 64) / 64) ** 2 + ((Y % 128 - 64) / 64) ** 2 - .5) ** 2 / .02) * (e > 196); c = ramp(.50 + n * .06 + f * .04 + we * .07 + dm * .10, [(42, 6, 11), (86, 13, 20), (120, 27, 31), (152, 50, 46)]); c = lerp(c, ramp(.5 + n * .06 + we * .07, [(16, 10, 14), (38, 24, 30), (64, 42, 48)]), bd * .92); gc = ramp(.52 + we * .10 + n * .07 + f * .05, GOLDT); c = lerp(c * (1 - .4 * blur(g, 4) * (1 - g))[..., None], gc, g); tread = sm(300, 20, np.abs(X - 512)) * (.5 + .5 * sm(-1, 1.4, fbm(2003, 1.8, 2, 30))); c = lerp(c, np.array([96, 62, 56.]), tread * .20); c = c * (.55 + .45 * sm(0, 13, e))[..., None]; H = we * .35 + blur(g, 1.2) * 2.2 + f * .25 + 3 * sm(0, 12, e); put('tr_carpetred', c * (1 - .12 * sm(.5, 2., n))[..., None] * 1.06, H, .6)
def deadplank():
    """grey boards that nobody painted for a hundred years; eight of them, grain runs down (PLANK 16)"""
    n = 8; w = S / n; r = rng(2100); U = X + fbm(2101, 2, 2, 8) * 2.2; i = np.floor(U / w).astype(int) % n; l = U % w; e = np.minimum(l, w - l); t = r.random(n); g = fbm(2102, 1.2, 2, 400, ax=1, ay=.05); g2 = fbm(2103, .9, 8, 500, ax=1.4, ay=.035); kn = np.zeros((S, S), np.float32); sw = np.zeros((S, S), np.float32)
    for b in range(n):
        for k in range(int(r.integers(1, 4))): cx = (b + r.uniform(.3, .7)) * w; cy = r.uniform(0, S); dy = ((Y - cy + S / 2) % S) - S / 2; d = np.hypot((X - cx) * 1.0, dy * .55) * (i == b) + 999 * (i != b); R = r.uniform(9, 16); kn = np.maximum(kn, sm(R, R * .5, d)); sw += np.exp(-(d / (R * 3.4)) ** 2)
    line_ = np.sin(X * .52 + g * 2.6 + sw * 5.5 + t[i] * 30) * .5; gapw = r.uniform(2.5, 8, n + 1); gapw[n] = gapw[0]; gd = np.minimum(l - gapw[i] / 2, w - l - gapw[(i + 1) % n] / 2) + fbm(2104, 1.6, 6, 120, ax=1, ay=.4) * 1.5; s = sm(-1, 6, gd); split = np.zeros((S, S), np.float32)
    for b in range(n):
        for k in range(int(r.integers(1, 3))): x0 = (b + r.uniform(.25, .75)) * w; y0 = r.uniform(0, S); L = r.uniform(180, 460); dy = (Y - y0) % S; u = dy / L; wd = 3.6 * np.sqrt(np.clip(1 - u, 0, 1)) * (u < 1); split = np.maximum(split, sm(wd + .8, wd * .3, np.abs(X - x0 - 7 * np.sin(dy * .011 + b) - g * 1.2)) * (u < 1) * (i == b))
    rq = fbm(2105, 1.8, 3, 200, ax=1.5, ay=.30) + .75 * sm(34, 0, e) + .22 * g2; rot = sm(1.1, 2.1, rq); hole = sm(2.35, 2.6, rq); v = .50 + (t[i] - .5) * .34 + g * .06 + g2 * .05 + line_ * .10; c = ramp(v, [(42, 40, 41), (82, 78, 75), (118, 113, 106), (156, 150, 138)]); c = c * (1 + (r.random(n)[i][..., None] - .5) * np.array([.12, .02, -.10])); c = lerp(c, (40, 32, 28), kn * .8); c = lerp(c, ramp(.5 + g2 * .2, [(42, 34, 28), (84, 68, 52)]), rot * .75); gr = sm(1.0, 2.2, fbm(2106, 1.8, 3, 100, ay=.6)) * .5; c = lerp(c, (66, 76, 56), gr)
    nl = np.zeros((S, S), np.float32); ru = np.zeros((S, S), np.float32)
    for b in range(n):
        for y in (190, 702): x0 = (b + .5) * w + r.uniform(-20, 20); y1 = y + r.uniform(-8, 8); d = np.hypot(X - x0, Y - y1); nl = np.maximum(nl, sm(7.5, 5.5, d)); dy = (Y - y1) % S; ru = np.maximum(ru, np.exp(-((X - x0) / 5.5) ** 2) * np.exp(-dy / 90.) * (dy < 400))
    c = lerp(c, (86, 52, 34), ru * .55); c = lerp(c, (40, 34, 34), nl); c = c * (.10 + .90 * s)[..., None] * (1 - .88 * split)[..., None] * (1 - .85 * hole)[..., None]; H = s * 7 + line_ * .9 + g2 * .9 - split * 5 - hole * 6 - rot * 1.6 + kn * 1.2 + nl * 1.6 + (t[i] - .5) * 3; o = lit(c, H, .50, .70, ((3, .07), (12, .035)), .05); put('tr_deadplank', o, H, .55)
def crookplaster():
    """a wall in Harrow: lime plaster, soot, damp from below, laths and field stone where it has come off"""
    big = fbm(2200, 2.2, 1.5, 16); n = fbm(2201, 1.5, 4); f = fbm(2202, .8, 30); tr = fbm(2203, 1.5, 4, 200, ax=.6, ay=1.6); lo = fbm(2204, 2.0, 2, 70) + f * .03; off = sm(1.24, 1.32, lo); thin = sm(.95, 1.24, lo) * (1 - off)
    c = ramp(.54 + n * .06 + big * .09 + f * .03 + tr * .05, [(98, 90, 80), (142, 132, 116), (178, 168, 148), (202, 194, 174)]); H = 8 + n * .7 + tr * .8 + f * .15; cr = np.clip(crackle(2205, 14, 1.9, .55, 46.) + crackle(2206, 60, 1.2, .18, 24.) * .7, 0, 1); H = H - cr * 3.2; c = c * (1 - .62 * cr)[..., None]; c = lerp(c, (112, 88, 64), sm(.5, 2.2, fbm(2207, 1.9, 2, 50)) * .42); dr = sm(.7, 2.4, fbm(2208, 1.5, 3, 200, ax=1.8, ay=.2)) * .42; c = lerp(c, (74, 68, 62), dr); c = lerp(c, (128, 112, 90), thin * .6)
    lw = 34.; ly = (Y + fbm(2209, 2, 2, 10, ax=3.) * 3) % lw; li = np.floor(Y / lw).astype(int) % 30; t = rng(2210).random(64); g = grain(2211, False); la = sm(0, 5, np.minimum(ly - 5, lw - 5 - ly)); lc = ramp(.42 + g * .13 + (t[li] - .5) * .4, [(38, 29, 23), (76, 60, 46), (118, 98, 76)]) * (.12 + .88 * la)[..., None]; b = sm(6, 0, np.abs((X + 0) % 256 - 128) - 20) ; lc = lerp(lc, ramp(.42 + grain(2212) * .13, [(30, 22, 17), (62, 47, 36), (96, 76, 58)]), b * (1 - la) * .9); lh = la * 4 + g * .5 - 3
    rim = np.exp(-((lo - 1.20) / .035) ** 2); sh = blur(np.roll(np.roll(1 - off, 9, 0), 6, 1), 6) * off; c = lerp(c, lc * (1 - .55 * sh)[..., None], off); H = H * (1 - off) + lh * off; c = lerp(c, (206, 198, 180), rim * (1 - off) * .5); gm = sm(1.4, 2.5, fbm(2213, 1.8, 3, 110)) * .45; c = lerp(c, (70, 78, 54), gm); o = lit(c, H, .55, .60, ((4, .055), (14, .03)), .03); put('tr_crookplaster', o, H, .55)
def slateblk():
    """the castle's roofs: same courses as tr_slate (ten rows, the first joint 4.9 texels down), nearly black, a little violet; moon on the edges"""
    rows, per = 10, 8; rh = S / rows; w = S / per; c = np.zeros((S, S, 3), np.float32); H = np.zeros((S, S), np.float32); r = rng(2300); t = r.random((rows, per)); jl = r.random((rows, per)) * .10; hue = r.random((rows, per)); g = fbm(2301, 1.2, 3, 400, ax=1, ay=.12); f = fbm(2302, .8, 20); done = np.zeros((S, S), bool); lay_ = fbm(2303, 1.6, 4, 120, ax=2.)
    for lay in range(2):
        j = np.floor(Y / rh).astype(int) - (1 - lay); ly = Y - (np.floor(Y / rh) - (1 - lay)) * rh; jj = j % rows; x = X + (jj % 2) * w / 2; i = np.floor(x / w).astype(int) % per; lx = (x % w) - w / 2; L = rh * (1.42 - jl[jj, i]); tail = L - ly; rr = w / 2 - 2.5; cut = 30.; edge = np.minimum(np.minimum(rr - abs(lx), tail), (rr - abs(lx) + tail - cut) / 1.414) + f * .6; m = (edge > 0) & ~done
        v = t[jj, i] * .62 + .16 + .07 * g + .05 * f + .05 * lay_; cc = ramp(v, [(19, 19, 26), (38, 37, 48), (60, 58, 72), (88, 86, 100)]) * (1 + (hue[jj, i][..., None] - .5) * np.array([.22, .0, -.10])); hh = .10 + .70 * ly / L + .10 * t[jj, i] + .03 * lay_; sh = sm(0, 6, edge); c[m] = (cc * (.50 + .50 * sh)[..., None])[m]; H[m] = (hh * (.85 + .15 * sh))[m]; done |= m
    c[~done] = (8, 8, 11); H[~done] = 0; s = np.clip(np.maximum(np.roll(blur(H, 3), 7, 0), np.roll(blur(H, 5), 14, 0)) - H, 0, 1); hp = H * 26 + g * .5 + f * .3; o = lit(c, hp, .52, .66, ((3, .03),), .085); o = o * (1 - .72 * np.clip(s * 1.6, 0, 1))[..., None]; mo = sm(1.2, 2.3, fbm(2305, 1.8, 3, 110)) * .40; o = lerp(o, (52, 58, 46), mo); put('tr_slateblk', o, hp, .55)
def brass():
    """old brass: smooth, dull, brown in the hollows, green where it was never touched, bright where it was"""
    big = fbm(2400, 2.4, 1.5, 12); n = fbm(2401, 1.7, 3, 60); f = fbm(2402, .7, 60, 500); br = fbm(2403, .9, 6, 500, ax=.05, ay=1.); scr = np.zeros((S, S), np.float32); r = rng(2404)
    p = Pen(wrap='xy')
    for i in range(70): x, y = r.uniform(0, S, 2); a = r.normal(.5, .5); l = r.uniform(30, 190); p.line([(x, y), (x + math.cos(a) * l * .5 + r.uniform(-4, 4), y + math.sin(a) * l * .5), (x + math.cos(a) * l, y + math.sin(a) * l)], r.uniform(.8, 1.7), r.uniform(70, 230))
    scr = p.get(); dent = np.zeros((S, S), np.float32)
    for i in range(46): x, y = r.uniform(0, S, 2); q = r.uniform(12, 34); dx = (X - x + S / 2) % S - S / 2; dy = (Y - y + S / 2) % S - S / 2; dent = np.maximum(dent, np.exp(-(dx * dx + dy * dy) / (q * q)) * r.uniform(.3, 1))
    c = ramp(.52 + big * .085 + n * .035 + br * .018 + f * .012 + scr * .16, [(48, 33, 18), (104, 76, 38), (160, 124, 68), (212, 180, 116)]); c = lerp(c, ramp(.5 + n * .1, [(38, 46, 38), (70, 86, 70)]), sm(1.3, 2.5, fbm(2405, 1.8, 3, 70)) * .40); c = lerp(c, (44, 30, 18), sm(.9, 2.4, fbm(2406, 1.8, 3, 90)) * .42); H = n * .5 + br * .06 - dent * 4.5 - scr * .8; o = lit(c, H, .52, .66, ((6, .05),), .0, spec=.16, tight=16, sc=(255, 232, 180)); put('tr_brass', o, H, .5)
# ------------------------------------------------------------------ glass
def glass(seed, reg, cols, w=S, h=S, n=300, lead=3.2, sx=1., sy=1., whole=(), wild=.16):
    """reg: number of the area each pixel belongs to (0 = none). Every area is cut into small panes of its colour (those in whole: not); lead between all.
    -> colour as light shines through it, lead mask, height"""
    r = rng(seed); GX, GY = XY(w, h); P = np.stack([r.uniform(0, w, n * 4), r.uniform(0, h, n * 4)], 1); keep = []
    ar = math.sqrt(w * h / n) * .74
    for p in P:                                                                # panes of about one size
        if all(((p - q) * [sx, sy] @ ((p - q) * [sx, sy])) > ar * ar * sx * sy for q in keep[-400:]): keep.append(p)
    P = np.array(keep); q = np.stack([GX.ravel(), GY.ravel()], 1) * [sx, sy]; _, ix = cKDTree(P * [sx, sy]).query(q, k=1); ix = ix.reshape(h, w)
    for k in whole: cc = cv2.connectedComponents((reg == k).astype(np.uint8), connectivity=4)[1]; ix = np.where(reg == k, (cc * 37 + k * 11) % len(P), ix)      # not cut up any further
    key = ix + reg.astype(int) * 100000; e = np.zeros((h, w), bool); e[:, 1:] |= key[:, 1:] != key[:, :-1]; e[1:, :] |= key[1:, :] != key[:-1, :]; a = (~e).astype(np.uint8); dd = cv2.distanceTransform(a, cv2.DIST_L2, 5); ld = sm(lead + .9, lead - .9, dd)
    t = r.random(len(P)); u = r.random(len(P)); C = np.zeros((h, w, 3), np.float32); st = fbm(seed + 3, 1.6, 3, 200, ax=.6, ay=2., w=w, h=h); bub = fbm(seed + 4, 1.0, 20, w=w, h=h)
    for k, cs in cols.items(): m = reg == k; C[m] = ramp(np.clip(.5 + (t[ix] - .5) * (1 + 2 * wild) + st * .10 + bub * .03, 0, 1), cs)[m]
    C = C * (.80 + .30 * u[ix] * .8 + .10 * st)[..., None]; C = C * (1 - .35 * sm(lead * 4.5, lead, dd))[..., None]; return C, ld, dd
def leadlit(ld, dd, seed, w, h): n = fbm(seed, 1., 8, w=w, h=h); return ramp(.45 + n * .1 + sm(4, 0, dd) * .28, [(14, 14, 18), (38, 38, 44), (84, 84, 92)])
BLU = [(10, 18, 66), (24, 50, 138), (58, 104, 200), (150, 188, 240)]; VIO = [(30, 10, 62), (72, 34, 128), (120, 78, 182), (190, 158, 230)]; RED = [(76, 4, 10), (166, 12, 22), (222, 44, 38), (250, 128, 92)]; GLD = [(140, 78, 12), (218, 146, 34), (248, 202, 92), (255, 238, 176)]; PAL = [(120, 134, 164), (176, 190, 214), (222, 230, 242), (250, 250, 250)]; ROSE1 = [(90, 6, 16), (150, 14, 28), (196, 34, 42), (232, 84, 74)]; ROSE2 = [(120, 10, 14), (190, 30, 34), (232, 70, 56), (250, 130, 96)]; GRN = [(8, 34, 26), (20, 74, 52), (54, 120, 84), (120, 176, 128)]; ICE = [(40, 60, 116), (84, 116, 176), (140, 170, 214), (204, 222, 244)]
def gothwin():
    """tall lancet, 'fit' (made for faces about 2.6 times as high as wide). Moon, sword and rose; briars climb from the sill"""
    w, h = 1024, 2048; k = h / 2660.; HH = 2660; P = lambda f: draw(lambda p: (p.at(0, 0, 0, 1, k), f(p)), w, h, 2); st = 56; out_ = lancet(st, w - st, HH - 60, 900, 1.05, 30); op = P(lambda p: p.poly(out_)); inn = grow(out_, -74); fld = P(lambda p: p.poly(inn)); reg = np.zeros((h, w), int); reg[op > .5] = 1
    GX, GY = XY(w, h); yy = GY / k                                              # border: squares of red and gold
    seg = (np.floor((yy + 0 * GX) / 118).astype(int)) % 2; ang = np.floor(np.arctan2(yy - 900, GX - 512) / .131).astype(int) % 2; bw = (op > .5) & (fld < .5); reg[bw] = np.where((np.where(yy > 900, seg, ang)) == 1, 2, 3)[bw]; reg[fld > .5] = 4; din = P(lambda p: p.poly(grow(inn, -26))); reg[(fld > .5) & (din < .5)] = 5; reg[din > .5] = 6
    def med(cx, cy, rx, ry, a, b): m = P(lambda p: p.circ(cx, cy, rx, ry=ry)); reg[m > .5] = a; m = P(lambda p: p.circ(cx, cy, rx - 30, ry=ry - 30)); reg[m > .5] = b
    rays = np.floor((np.arctan2(yy - 640, GX - 512) + math.pi) / (2 * math.pi) * 28).astype(int) % 2; q = (reg == 6) & (yy < 1500); reg[q] = np.where(rays == 1, 6, 7)[q]
    med(512, 640, 226, 226, 5, 8); med(512, 1380, 238, 330, 5, 9); med(512, 2140, 214, 236, 5, 8)
    def sh(f, v): m = P(f); reg[m > .5] = v
    mo = lambda p: (p.circ(512, 640, 158), p.circ(572, 606, 132, 0)); sh(mo, 10)                                                       # the moon
    for x, y in ((600, 560), (642, 668), (560, 706)): sh(lambda p: p.poly([(x + (26 if i % 2 == 0 else 9) * math.sin(i * math.pi / 5), y - (26 if i % 2 == 0 else 9) * math.cos(i * math.pi / 5)) for i in range(10)]), 11)
    sh(lambda p: (p.poly([(478, 1250), (546, 1250), (538, 1600), (512, 1668), (486, 1600)]),), 10); sh(lambda p: p.poly([(512, 1250), (546, 1250), (538, 1600), (512, 1668)]), 12); sh(lambda p: (p.poly(curve([(372, 1222), (440, 1206), (512, 1214), (584, 1206), (652, 1222), (640, 1262), (584, 1246), (512, 1254), (440, 1246), (384, 1262)], 6, True)), p.rect(492, 1110, 532, 1216), p.circ(512, 1096, 34)), 11)                                                                                 # sword, point down
    sh(lambda p: drop(p, 512, 1138 - 30, 15), 2)
    for s in (-1, 1): sh(lambda p: (p.line(bez((512 + s * 30, 1640), (512 + s * 190, 1600), (512 + s * 40, 1440), (512 + s * 150, 1330), 20), 24, w1=14), leaf(p, 512 + s * 118, 1520, (0.2 if s > 0 else math.pi - .2), 84, .55), leaf(p, 512 + s * 96, 1410, (-.5 if s > 0 else math.pi + .5), 80, .55)), 13)
    ro = [(px, py, pr, a, q) for px, py, pr, a, q in rose(None, 512, 2140, 168, 11)]
    for s in (-1, 1): sh(lambda p: (leaf(p, 512 + s * 88, 2210, (.5 if s > 0 else math.pi - .5), 116, .6), leaf(p, 512 + s * 60, 2060, (-.9 if s > 0 else math.pi + .9), 116, .6)), 13)
    for i, (px, py, pr, a, q) in enumerate(ro): sh(lambda p: p.circ(px, py, pr, ry=pr * 1.1, a=a), 20 + i)
    sh(lambda p: p.circ(512, 2140, 30), 11)
    for s in (-1, 1):                                                           # briars up both sides
        br = [(512 + s * 330, 2560), (512 + s * 236, 2420), (512 + s * 322, 2250), (512 + s * 262, 2050), (512 + s * 330, 1860), (512 + s * 272, 1680), (512 + s * 330, 1500), (512 + s * 280, 1300), (512 + s * 318, 1130), (512 + s * 262, 960)]; C_ = curve(br, 10); sh(lambda p: p.line(C_, 24, w1=10), 13)
        for i in range(6, len(C_) - 6, 13): c = C_[i]; d = C_[i + 1] - c; d /= np.hypot(*d); sd = 1 if (i // 13) % 2 else -1; nn = np.array([-d[1], d[0]]) * sd; sh(lambda p: leaf(p, *c, math.atan2(*(nn + d * .5)[::-1]), 72, .56), 13)
        for i in (22, 52, 78): c = C_[i]; [sh(lambda p: p.circ(c[0] + math.cos(a) * 17, c[1] + math.sin(a) * 17, 19), 14 + j % 2) for j, a in enumerate(np.arange(5) * 1.2566)]; sh(lambda p: p.circ(*c, 9), 11)
    cols = {**{20 + i: [ROSE1, RED, ROSE2][i % 3] for i in range(14)}, 1: BLU, 2: RED, 3: GLD, 4: BLU, 5: GLD, 6: BLU, 7: VIO, 8: VIO, 9: [(10, 14, 50), (22, 36, 104), (46, 78, 164), (110, 150, 220)], 10: PAL, 11: GLD, 12: ICE, 13: GRN, 14: RED, 15: [(110, 6, 20), (196, 26, 40), (236, 84, 72), (252, 160, 130)]}; C, ld, dd = glass(2500, reg, cols, w, h, 1050, 2.9, 1., 1 / k, whole=(2, 3, 11, 13, 14, 15, *range(20, 34))); sad = np.zeros((h, w), np.float32)
    for y in (980, 1040 + 730, 2430): sad = np.maximum(sad, sm(9, 6, np.abs(yy - y)))                                                        # iron bars that hold the leads
    big = blur(P(lambda p: [(p.circ(512, 640, 228), p.circ(512, 640, 222, 0))]), 1.) * 0; L = np.maximum(ld, sad); glow = np.clip(1.02 - .30 * sm(500, 2500, yy) + .32 * np.exp(-(((GX - 512) / 400) ** 2 + ((yy - 700) / 560) ** 2)), .5, 1.4); stone, hs = stonetone(2510, .46); stone = np.tile(stone, (2, 1, 1)); hs = np.tile(hs, (2, 1)); fr = 1 - op; H = bevel(fr, 26, False) * 16 + hs; H = H * fr + (1 - fr) * (L * 3.5 - 3); mull = np.exp(-((np.minimum(GX, w - GX) - 27) / 5.) ** 2) * fr; H = H - mull * 5; sc = lit(stone, H, .42, .80, ((4, .05), (16, .03)), .05, wrap=False)
    lc = leadlit(ld, dd, 2511, w, h); g = C * .62; o = lerp(g, lc, L); o = lerp(o, sc, fr); lu = C * glow[..., None] * (1 - L)[..., None] * (1 - fr)[..., None]; lu = lu + np.dstack([blur(lu[..., q], 7, False) for q in range(3)]) * .22 * (1 - fr)[..., None]; put('tr_gothwin', o, H, .5, luma=lu * .78, wrap=False)
def gothrose():
    """round window, 'fit': twelve lights round a blood red rose; stone tracery between them; the corners are carved stone, so it may stand in a square face"""
    w = h = 1024; c0 = 512.; GX, GY = XY(); R = np.hypot(GX - c0, GY - c0); A = np.arctan2(GY - c0, GX - c0); reg = np.zeros((h, w), int); P = lambda f, k=3: draw(f, k=k)
    pt = lambda r, a: (c0 + r * math.cos(a), c0 + r * math.sin(a)); op = np.zeros((h, w), np.float32); D = []
    def light(poly, v): m = P(lambda p: p.poly(poly)); reg[m > .5] = v; np.maximum(op, m, out=op)
    def disc(x, y, r, v): m = P(lambda p: p.circ(x, y, r)); reg[m > .5] = v; np.maximum(op, m, out=op)
    for k in range(12):                                                         # the long lights: pointed at the inside, round trefoil heads outside
        a = k * math.pi / 6 + math.pi / 12; d = .205; Q = [pt(150, a - .10), pt(150, a + .10)]; Q = [pt(136, a)] + [pt(r_, a + d_) for r_, d_ in ((150, .130), (240, .188), (306, .214))] + [pt(322 + 54 * math.sin(t), a + .218 * math.cos(t)) for t in np.linspace(.0, math.pi, 16)] + [pt(r_, a - d_) for r_, d_ in ((306, .214), (240, .188), (150, .130))]; light(Q, 1 if k % 2 else 2)
    for k in range(12): a = k * math.pi / 6; disc(*pt(393, a), 35, 3)
    for k in range(24): a = (k + .5) * math.pi / 12; disc(*pt(456, a), 27, 4 if k % 2 else 5)
    for k in range(12): a = k * math.pi / 6; light([pt(444, a - .034), pt(444, a + .034), pt(478, a + .034), pt(478, a - .034)], 6)
    disc(c0, c0, 116, 7)
    for i, (px, py, pr, a, q) in enumerate(rose(None, c0, c0, 104, 4)): m = P(lambda p: p.circ(px, py, pr, ry=pr * 1.1, a=a)); reg[m > .5] = 20 + i
    m = P(lambda p: p.circ(c0, c0, 17)); reg[m > .5] = 6
    for k in range(12):                                                         # in every light a small flame on a stem
        a = k * math.pi / 6 + math.pi / 12; m = P(lambda p: (p.at(*pt(268, a), math.degrees(a) + 90), drop(p, 0, 18, 21))); reg[m > .5] = 6 if k % 2 else 8; m = P(lambda p: p.ring(*pt(330, a), 26, 10)); reg[m > .5] = 6
    cols = {**{20 + i: [ROSE1, RED, ROSE2][i % 3] for i in range(14)}, 1: BLU, 2: VIO, 3: RED, 4: BLU, 5: GLD, 6: GLD, 7: [(16, 10, 40), (34, 24, 84), (66, 50, 140), (130, 110, 200)], 8: RED, 9: [(110, 6, 20), (196, 26, 40), (236, 84, 72), (252, 160, 130)], 0: PAL}; C, ld, dd = glass(2600, reg, cols, w, h, 520, 2.5, whole=(3, 4, 5, 6, 8, 9, *range(20, 34))); fr = 1 - op; stone, hs = stonetone(2610, .47); H = bevel(fr, 7.5, False) * 11 + hs * .7
    rim = np.exp(-((R - 492) / 7) ** 2) * 7 + np.exp(-((R - 131) / 6) ** 2) * 6 + np.exp(-((R - 432) / 3.) ** 2) * 2; H = H + rim * fr; cor = R > 503; leafs = P(lambda p: [(p.at(c0 + sx * 512, c0 + sy * 512, math.degrees(math.atan2(-sy, -sx))), leaf(p, 26, 0, 0, 118, .8, lobes=2), leaf(p, 36, 0, .72, 74, .5, lobes=1), leaf(p, 36, 0, -.72, 74, .5, lobes=1), p.st.pop()) for sx in (-1, 1) for sy in (-1, 1)]); H = np.where(cor, 4 + swell(leafs, 14, False) * 12 + hs * .7, H); H = H * fr + (1 - fr) * (ld * 3. - 3); L = ld
    sc = lit(stone, H, .42, .82, ((3, .055), (12, .032)), .06, wrap=False); lc = leadlit(ld, dd, 2611, w, h); g = C * .62; o = lerp(lerp(g, lc, L), sc, fr); glow = 1.05 + .30 * np.exp(-(R / 230) ** 2) - .16 * sm(300, 500, R); lu = C * glow[..., None] * (1 - L)[..., None] * op[..., None]; lu = lu + np.dstack([blur(lu[..., q], 6, False) for q in range(3)]) * .20 * op[..., None]; put('tr_gothrose', o, H, .5, luma=lu * .80, wrap=False)
def clockface():
    """dial of the great clock, 'fit': milk glass lit from behind in an iron frame; the hands are brushes. No hands painted, twelve at the top"""
    w = h = 1024; c0 = 512.; GX, GY = XY(); R = np.hypot(GX - c0, GY - c0); A = np.arctan2(GY - c0, GX - c0); n = fbm(2700, 1.7, 2, 80); f = fbm(2701, .9, 24); pt = lambda r, a: (c0 + r * math.sin(a), c0 - r * math.cos(a)); IR = Pen(); T = IR
    for r_, q in ((494, 30), (404, 11), (300, 11), (268, 5), (118, 10)): T.ring(c0, c0, r_, q)
    for k in range(60): a = k * math.pi / 30; T.line([pt(410, a), pt(478, a)], 13 if k % 5 == 0 else 5, cap=False)
    for k in range(12):
        a = k * math.pi / 6; b = a + math.pi / 12; T.line([pt(118, a), pt(268, a)], 9, cap=False); T.line([pt(300, b), pt(404, b)], 6, cap=False)
        P1 = [pt(262, a + .10 * 0), pt(262, a)]; T.line(bez(pt(124, a), pt(200, a + .02), pt(222, a + .16), pt(266, b), 14), 7); T.line(bez(pt(124, a + math.pi / 6), pt(200, a + math.pi / 6 - .02), pt(222, a + math.pi / 6 - .16), pt(266, b), 14), 7); T.ring(*pt(236, b), 14, 6)
    num = ['XII', 'I', 'II', 'III', 'IIII', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI']; Hh = 78.
    def glyph(p, s):
        W = {'I': 20, 'V': 46, 'X': 46}; tot = sum(W[c] for c in s); x = -tot / 2; k = min(1., 116 / tot)
        with p.at(0, 0, 0, k, 1):
            for c in s:
                m = x + W[c] / 2; q = Hh / 2
                if c == 'I': p.rect(m - 5.5, -q, m + 5.5, q); p.rect(m - 10, -q, m + 10, -q + 6); p.rect(m - 10, q - 6, m + 10, q)
                if c == 'V': p.poly([(m - 21, -q), (m - 7, -q), (m + 4, q), (m - 4, q)]); p.poly([(m + 12, -q), (m + 18, -q), (m + 3, q), (m - 2, q)]); p.rect(m - 24, -q, m - 3, -q + 6); p.rect(m + 7, -q, m + 23, -q + 6)
                if c == 'X': p.poly([(m - 21, -q), (m - 7, -q), (m + 21, q), (m + 7, q)]); p.poly([(m + 14, -q), (m + 20, -q), (m - 14, q), (m - 20, q)]); p.rect(m - 23, -q, m - 4, -q + 6); p.rect(m + 8, -q, m + 23, -q + 6); p.rect(m - 23, q - 6, m - 8, q); p.rect(m + 4, q - 6, m + 23, q)
                x += W[c]
    for k, s in enumerate(num):
        x, y = pt(352, k * math.pi / 6)
        with IR.at(x, y, k * 30): glyph(IR, s)
    for px, py, pr, a, q in rose(None, c0, c0, 70, 9): pass
    ir = IR.get(); ro = rosetop(c0, c0, 88, 9); disc = R < 509; reg = np.floor((A + math.pi) / (2 * math.pi) * 24).astype(int); mil = ramp(.62 + n * .10 + f * .02 - .16 * sm(120, 500, R), [(108, 118, 146), (164, 174, 196), (214, 218, 222), (246, 240, 220)]); inner = R < 262; mil = np.where(((R > 118) & inner)[..., None], ramp(.55 + n * .10 + .12 * (reg % 2), BLU + [(196, 216, 246)]), mil); mil = np.where((R < 112)[..., None], ramp(.5 + n * .1, RED), mil); cr = crackle(2703, 7, 1.5, .0, 60.) * disc; ledr = np.maximum(ir, cr * .7)
    ic = ramp(.45 + n * .08 + f * .05, [(16, 15, 19), (38, 37, 44), (74, 72, 82)]); corner = ~disc; q = P_ = draw(lambda p: [(p.at(c0 + sx * 512, c0 + sy * 512, math.degrees(math.atan2(-sy, -sx))), leaf(p, 26, 0, 0, 118, .8), leaf(p, 36, 0, .72, 74, .5, lobes=1), leaf(p, 36, 0, -.72, 74, .5, lobes=1), p.st.pop()) for sx in (-1, 1) for sy in (-1, 1)]); H = swell(ir, 6, False) * 7 + f * .15; H = np.where(corner, 4 + swell(q, 14, False) * 12, H); H = np.where(ro > 0, 3 + ro * 14, H); brass_ = ramp(.16 + ro * .55 + n * .07 + f * .04, [(44, 31, 18), (100, 74, 40), (156, 122, 70), (208, 176, 116)])
    o = lerp(mil * .72, lit(ic, H, .50, .80, ((3, .05),), .05, wrap=False), ledr); o = np.where((ro > 0)[..., None], lit(brass_, H, .46, .8, ((3, .05),), wrap=False), o); o = np.where(corner[..., None], lit(ic * 1.25, H, .46, .85, ((4, .05), (12, .03)), .05, wrap=False), o); lm = mil * (1 - ledr)[..., None] * (ro <= 0)[..., None] * disc[..., None]; lm = lm * (.92 + .22 * np.exp(-(((GX - 640) / 330) ** 2 + ((GY - 360) / 330) ** 2)) - .22 * sm(200, 500, R))[..., None]; put('tr_clockface', o, H, .5, luma=lm * np.array([.62, .68, .80]), wrap=False)
# ------------------------------------------------------------------ iron, brass, briar: with holes
def gear():
    """{tr_gear: a wheel of the great clock, 'fit' on a card, turns round its middle"""
    c0 = 512.; GX, GY = XY(); R = np.hypot(GX - c0, GY - c0); n = 36; pt = lambda r, a: (c0 + r * math.cos(a), c0 + r * math.sin(a))
    def body(p):
        p.circ(c0, c0, 452, n=144)
        for k in range(n): a = k * 2 * math.pi / n; h = math.pi / n; p.poly([pt(446, a - h * .56), pt(504, a - h * .30), pt(508, a), pt(504, a + h * .30), pt(446, a + h * .56)])
        p.circ(c0, c0, 352, 0, n=120); p.circ(c0, c0, 134)
        for k in range(6):
            a = k * math.pi / 3; Q = [pt(120, a - .34), pt(200, a - .125), pt(290, a - .10), pt(360, a - .17), pt(360, a + .17), pt(290, a + .10), pt(200, a + .125), pt(120, a + .34)]; p.poly(Q)
        p.circ(c0, c0, 50, 0)
    m = draw(body, k=4); nn = fbm(2800, 1.6, 3); f = fbm(2801, .9, 24); H = bevel(m, 8, False) * 9; H = H + np.exp(-((R - 402) / 24) ** 2) * -4 * m + np.exp(-((R - 372) / 5) ** 2) * 4 + np.exp(-((R - 436) / 5) ** 2) * 4 + np.exp(-((R - 104) / 7) ** 2) * 6 + np.exp(-((R - 62) / 6) ** 2) * 6; riv = np.zeros_like(R)
    for k in range(18): x, y = pt(402, (k + .5) * math.pi / 9); riv = np.maximum(riv, np.sqrt(np.clip(1 - ((GX - x) ** 2 + (GY - y) ** 2) / 120, 0, 1)))
    for k in range(6): x, y = pt(83, k * math.pi / 3); riv = np.maximum(riv, np.sqrt(np.clip(1 - ((GX - x) ** 2 + (GY - y) ** 2) / 120, 0, 1)))
    H = H + riv * 7 + nn * .35; pat = sm(.7, 2., fbm(2802, 1.8, 3, 90)); c = ramp(.46 + nn * .07 + f * .03, [(48, 34, 20), (102, 76, 42), (156, 122, 70), (208, 176, 116)]); c = lerp(c, ramp(.5 + f * .2, [(34, 40, 34), (66, 78, 62)]), pat * .48); oil = sm(.4, 2.2, fbm(2803, 1.7, 3, 60) + .8 * sm(60, 0, np.abs(R - 480))); c = c * (1 - .48 * oil)[..., None]; o = lit(c, H, .44, .80, ((3, .05), (12, .02)), .04, spec=.22, tight=16, sc=(255, 226, 170), wrap=False); put('{tr_gear', bleed(o, m), H, .5, alpha=m, wrap=False)
def ironfence():
    """{tr_ironfence: wrought iron, repeats sideways; foot at the bottom edge, spear heads at the top"""
    def f(p):
        for y, q in ((968, 26), (300, 22), (196, 18)): p.line([(-30, y), (S + 30, y)], q, cap=False)
        for i in range(8):
            x = (i + .5) * 128; tall = i % 2 == 0; top = 58 if tall else 118; p.line([(x, 1040), (x, top + 40)], 19, cap=False)
            p.poly([(x, top - 48), (x + 21, top + 16), (x + 9, top + 48), (x - 9, top + 48), (x - 21, top + 16)]) if tall else (p.circ(x, top + 8, 16), p.poly([(x - 8, top - 4), (x + 8, top - 4), (x, top - 34)])); p.rect(x - 16, top + 46, x + 16, top + 58);
            if tall:
                for s in (-1, 1): p.line(bez((x, 214), (x + s * 12, 160), (x + s * 50, 150), (x + s * 40, 184), 12), 9, w1=6)
            p.rect(x - 15, 610, x + 15, 640); p.rect(x - 13, 596, x + 13, 654, 255) if tall else None
        for i in range(4):
            x = i * 256 + 128; p.circ(x, 326, 9); p.circ(x, 524, 9); p.circ(x, 746, 9); p.circ(x, 944, 9)
            for s in (-1, 1):
                p.line(bez((x, 326), (x + s * 86, 380), (x + s * 86, 470), (x, 524), 18), 10); p.line(bez((x, 944), (x + s * 86, 890), (x + s * 86, 800), (x, 746), 18), 10); q = np.linspace(0, 4.4, 26); p.line([(x + s * (39 + (17 - 3.2 * t) * math.cos(t)), 425 + (17 - 3.2 * t) * math.sin(t)) for t in q], 7); p.line([(x + s * (39 + (17 - 3.2 * t) * math.cos(t)), 845 - (17 - 3.2 * t) * math.sin(t)) for t in q], 7)
            for yy_ in (248,): quat = p.ring(x, yy_, 30, 10); p.ring(x + 128, yy_, 30, 10); p.circ(x, yy_, 9); p.circ(x + 128, yy_, 9)
        for i in range(8): p.ring((i + .5) * 128 + 64, 248, 24, 8)
    m = draw(f, wrap='x'); n = fbm(2900, 1.6, 3); g = fbm(2901, .9, 24); H = swell(m, 8.5) * 9 + n * .3; ru = sm(.5, 1.9, fbm(2902, 1.7, 4, 120)); c = ramp(.42 + n * .07 + g * .05, [(20, 20, 25), (46, 45, 53), (80, 79, 90), (122, 121, 134)]); c = lerp(c, ramp(.5 + g * .2, [(58, 34, 26), (112, 68, 44)]), ru * .50); o = lit(c, H, .46, .84, ((3, .05),), .05, spec=.14, tight=14, sc=(210, 220, 255)); a = cv2.dilate(m, np.ones((2, 2), np.uint8)); put('{tr_ironfence', bleed(o, a), H, .5, alpha=a)
def thorns():
    """{tr_thorns: black briar, thick enough to stop an ox; repeats both ways"""
    r = rng(3000); H = np.full((S, S), -60, np.float32); C = np.zeros((S, S, 3), np.float32); C[:] = (18, 14, 18); M = np.zeros((S, S), np.float32); n = fbm(3001, 1.5, 4); f = fbm(3002, .9, 24)
    def stamp(fn, z, cols, w, lo=.45, tone=0.):
        nonlocal H, C, M
        m = draw(fn, k=2, wrap='xy'); h = swell(m, w) * w * 1.1 + z; q = (m > .4) & (h > H); H = np.where(q, h, H); c = ramp(lo + tone + n * .08 + f * .05 + (h - z) / (w * 1.1) * .22, cols); C[q] = c[q]; M = np.maximum(M, m)
    bark = [(12, 10, 13), (27, 23, 29), (48, 41, 48), (80, 70, 76)]; far = [(12, 11, 16), (24, 22, 30), (42, 38, 48)]
    for lay, (cnt, wd, z, cols) in enumerate(((11, 17, -50, far), (9, 24, -26, bark), (7, 31, 0, bark))):
        for i in range(cnt):
            vert = (i + lay) % 2 == 0; p0 = (i + r.uniform(.1, .9)) * S / cnt; A = [r.uniform(30, 100) for _ in range(3)]; ph = r.uniform(0, 6.28, 3); drift = r.integers(-1, 2); t = np.linspace(0, 1, 74); off = p0 + drift * S * t + sum(A[k] * np.sin(2 * math.pi * (k + 1) * t + ph[k]) / (1 + .7 * k) for k in range(3)); L = t * S; P = np.stack([off, L] if vert else [L, off], 1); w_ = wd * r.uniform(.8, 1.15); TH = []
            for k in range(int(r.integers(9, 13))): j = int((k + r.uniform(.1, .9)) * 72 / 12.5) % 72; c = P[j]; d = P[j + 1] - c; d /= np.hypot(*d) + 1e-6; sd = r.choice([-1, 1]); nn = np.array([-d[1], d[0]]) * sd; ln = w_ * r.uniform(2.1, 3.3); TH.append([c - d * w_ * .42 + nn * w_ * .2, c + d * w_ * .42 + nn * w_ * .2, c + nn * ln * .62 + d * w_ * .30, c + nn * ln + d * w_ * r.uniform(.5, .95), c + nn * ln * .50 - d * w_ * .02])
            stamp(lambda p: [p.poly(q) for q in TH], z - 2, cols if lay == 0 else [(22, 16, 20), (58, 42, 46), (112, 82, 78), (176, 142, 124)], w_ * .30, .40); stamp(lambda p: p.line(P, w_ * (1 + .10 * np.sin(np.arange(74) * .9 + i)), cap=False), z, cols, w_ * .5)
    for i in range(9):
        x, y = r.uniform(0, S, 2); a = r.uniform(0, 6.28)
        for k in range(3): stamp(lambda p: leaf(p, x, y, a + k * 1.1 - 1.1, r.uniform(48, 66), .55), 18 + k, [(20, 16, 20), (46, 34, 36), (84, 56, 50)], 9, .42)
    for i in range(4):                                                          # the last roses
        x, y = [(230, 300), (760, 170), (560, 700), (90, 860)][i]; R_ = [62, 50, 66, 48][i]; ro = np.zeros((S, S), np.float32)
        for ox in (-S, 0, S):
            for oy in (-S, 0, S):
                if -R_ * 1.5 < x + ox < S + R_ * 1.5 and -R_ * 1.5 < y + oy < S + R_ * 1.5: ro = np.maximum(ro, rosetop(x + ox, y + oy, R_, 40 + i))
        q = ro > 0; H = np.where(q, 34 + ro * 26, H); C[q] = ramp(ro * 1.0 + n * .05, [(24, 2, 7), (58, 5, 13), (104, 12, 22), (158, 40, 44)])[q]; M = np.maximum(M, q * 1.)
    H = np.where(M > .4, H, -60); h2 = H + n * 1.2 + f * .5 + (H > 34) * 0; dep = sm(6, -56, H); c = C * (1 - .55 * dep)[..., None]; o = lit(c, h2 * .5, .44, .92, ((4, .03), (16, .018)), .04, lo=.25); a = sm(.32, .62, M); put('{tr_thorns', bleed(o, a), h2, .35, alpha=a)
def organpipes():
    """front of the great organ, 'fit' (made for faces about 1.3 times as high as wide): carved case, pipes of tin and gilded mouths"""
    n = fbm(3100, 1.6, 3); f = fbm(3101, .9, 24); g = grain(3102); H = np.zeros((S, S), np.float32) - 26; c = np.zeros((S, S, 3), np.float32); c[:] = (10, 8, 10)
    def pipe(cx, w, top, foot, k):
        nonlocal H, c
        u = (X - cx) / (w / 2); body = (np.abs(u) < 1) & (Y > top) & (Y < foot); q = np.sqrt(np.clip(1 - u * u, 0, 1)); mouth = foot - 118 - 26 * (k % 3); h = q * w * .36; v = .30 + .50 * np.clip(1 - np.abs(u + .34) * 1.25, 0, 1) + .16 * np.exp(-((u + .40) / .10) ** 2) + .13 * np.exp(-((u - .78) / .10) ** 2) + n * .03 + (rng(3103 + k).random() - .5) * .10; cc = ramp(v, [(20, 19, 25), (54, 53, 61), (96, 95, 102), (146, 144, 144), (206, 202, 190)]); tar = sm(.4, 2.2, fbm(3104, 1.7, 3, 80)); cc = lerp(cc, cc * np.array([.86, .78, .62]), tar * .7)
        H = np.where(body, h, H); c = np.where(body[..., None], cc, c); dy = Y - mouth; lip = (np.abs(u) < .62) & (dy > -w * .95) & (dy < w * .42); ar = np.hypot(u / .62, np.minimum(dy, 0) / (w * .95)) < 1; go = lip & (ar | (dy > 0)); gc = ramp(.45 + .3 * q + n * .06, GOLDT); c = np.where((go & body)[..., None], gc, c); slot = (np.abs(u) < .56) & (np.abs(dy) < w * .10 + 3); c = np.where((slot & body)[..., None], np.array([8, 6, 8.]), c); H = np.where(slot & body, h - 9, H); fo = body & (Y > mouth + w * .5); tp = (Y - mouth - w * .5) / max(1, foot - mouth - w * .5); wn = np.abs(u) > 1 - .52 * tp; c = np.where((fo & wn)[..., None], np.array([10, 8, 10.]), c); H = np.where(fo & wn, -26, H); rim = body & (Y < top + 7); c = np.where(rim[..., None], ramp(.6 + q * .3, GOLDT), c)
    def field(x0, x1, cnt, t0, t1, kind, foot=838, base=0):
        w = (x1 - x0) / cnt
        for i in range(cnt): q = abs((i + .5) / cnt - .5) * 2; top = t0 + (t1 - t0) * (q if kind == 'V' else 1 - q); pipe(x0 + (i + .5) * w, w * .95, top, foot, i + base)
    field(64, 330, 6, 250, 420, 'V', base=0); field(694, 960, 6, 250, 420, 'V', base=10); field(372, 652, 5, 150, 262, 'V', base=20)
    W = Pen()
    for x0, x1 in ((0, 62), (332, 370), (654, 692), (962, 1024)): W.rect(x0, 60, x1, 1024)
    W.rect(0, 842, S, S); W.poly([(0, 0), (S, 0), (S, 90), (962, 150), (962, 230)] + list(bez((962, 230), (900, 120), (760, 130), (694, 330), 16)) + [(692, 60), (654, 60), (654, 130)] + list(bez((654, 130), (600, 30), (424, 30), (370, 130), 20)) + [(370, 60), (332, 60), (330, 330)] + list(bez((330, 330), (264, 130), (124, 120), (62, 230), 16)) + [(62, 150), (0, 90)]); m = W.get(); hw = bevel(m, 10, False) * 16; orn = Pen()
    for x in (31, 351, 673, 993):
        for i in range(9): leaf(orn, x, 800 - i * 78, -math.pi / 2, 70, .46 if x in (31, 993) else .28)
    for i in range(16): x = (i + .5) * 64; orn.poly(grow(lancet(x - 22, x + 22, 1000, 922, .95), 0)); orn.poly(grow(lancet(x - 14, x + 14, 992, 926, .95), 0), 0)
    for s in (-1, 1):
        with orn.at(512, 66, 0, s, 1): orn.line(bez((30, 0), (120, -60), (210, 40), (300, -10), 20), 13, w1=7); leaf(orn, 120, -14, -.6, 60, .5); leaf(orn, 200, 8, .5, 56, .5); leaf(orn, 270, 0, -.4, 60, .5)
    orn.rect(0, 852, S, 862); orn.rect(0, 896, S, 904); orn.rect(0, 1010, S, 1018); om = orn.get(); ro = rosetop(512, 62, 46, 6); hw = hw + swell(om, 7, False) * 9 + ro * 20; wc = ramp(.45 + g * .10 + f * .04 + n * .03, OAK); wc = lerp(wc, ramp(.50 + n * .1, GOLDT), np.clip(om * .72 + (ro > 0) * .8, 0, 1) * (.75 + .25 * sm(-1, 1, n))); hw = hw + g * .5; H = np.where(m > .5, hw + 14, H); c = lerp(c, wc, m); sh = blur(np.roll(np.roll(m, 12, 0), 7, 1), 9, False) * (1 - m); c = c * (1 - .72 * sh)[..., None]; H = H + n * .15
    o = np.where((m > .5)[..., None], lit(c, H, .46, .78, ((3, .05), (12, .026)), .04, spec=.14, tight=12, sc=(255, 214, 170), wrap=False), c * (1 - .5 * sm(.7, 2.2, fbm(3106, 1.8, 2, 40)))[..., None]); put('tr_organpipes', o, H, .42, wrap=False)
# ------------------------------------------------------------------ only for the castle's rooms (dungeon_castle.py)
def gothbooks():
    """four shelves, 32 texels each: calf and vellum, four hundred years of it; gaps, leaning ones, a few that lie down"""
    q = S // 4; r = rng(4000); c = np.zeros((S, S, 3), np.float32); c[:] = (11, 8, 8); H = np.full((S, S), -30, np.float32); g = grain(4001); n = fbm(4002, 1.6, 4); f = fbm(4003, .9, 24); pal = [(74, 34, 24), (92, 58, 32), (58, 44, 32), (44, 50, 40), (36, 42, 58), (66, 26, 32), (112, 88, 58), (50, 36, 48), (30, 26, 28)]
    def book(x, y1, w, h, lean=0.):
        cl = np.array(pal[r.integers(len(pal))], float) * r.uniform(.75, 1.2); go = np.array((168, 128, 62.)); ys = slice(max(0, int(y1 - h)), int(y1)); yy = Y[ys]; xx = X[ys] - x - lean * (y1 - yy); xx = np.where(xx < -w, xx + S, xx); u = xx / w; m = (u > 0) & (u < 1); rd = np.sqrt(np.clip(1 - (2 * u - 1) ** 2, 0, 1)); v = (yy - (y1 - h)) / h; o = cl[None, None] * (.34 + .80 * rd ** .7)[..., None] * (1 + n[ys] * .09 + f[ys] * .05)[..., None]
        k = r.integers(4); bands = [(.12, .02), (.30, .02), (.70, .02), (.88, .02)] if k != 1 else [(.10, .035), (.90, .035)]; gb = np.zeros_like(u)
        for b, t in bands: gb = np.maximum(gb, sm(t, t * .4, np.abs(v - b)))
        if k == 0: gb = np.maximum(gb, sm(.10, .07, np.abs(v - .5)) * sm(.40, .34, np.abs(u - .5)) * (np.sin(v * 210) > -.2))
        if k == 2: gb = np.maximum(gb, (np.hypot((u - .5) * w, (v - .5) * h) < w * .26) * 1.)
        o = lerp(o, go[None, None] * (.35 + .75 * rd)[..., None], gb * .72); hh = rd * w * .16 + gb * 1.2 + (12 if w > 40 else 8); c[ys] = np.where(m[..., None], o * (.60 + .40 * sm(0, .05, v))[..., None], c[ys]); H[ys] = np.where(m, hh, H[ys])
    for j in range(4):
        base = (j + 1) * q - 26; x = 0.
        while x < S - 14:
            t = r.random()
            if t < .055: x += r.uniform(14, 44); continue
            if t < .10 and x < S - 150:                                                                 # a pile that lies down
                w = r.uniform(100, 140); y = base
                for k in range(int(r.integers(2, 5))): hh = r.uniform(18, 30); cl = np.array(pal[r.integers(len(pal))]) * r.uniform(.8, 1.2); a, b = int(x + r.uniform(0, 14)), int(x + w - r.uniform(0, 14)); ys = slice(int(y - hh), int(y)); v = (Y[ys, a:b] - (y - hh)) / hh; c[ys, a:b] = cl * (.4 + .7 * np.sin(np.clip(v, 0, 1) * math.pi))[..., None]; H[ys, a:b] = 6 + 5 * np.sin(np.clip(v, 0, 1) * math.pi); y -= hh
                x += w + 4; continue
            w = r.uniform(20, 50); w = min(w, S - x - 1); h = q * r.uniform(.58, .83); le = r.choice([0, 0, 0, 0, 0, .10, -.09]); book(x + max(0, -le * h * 0), base, w, h, le if x > 60 and x < S - 90 else 0); x += w + r.uniform(0, 2.5)
    ly = Y % q; sh = ly > q - 27; wc = ramp(.46 + grain(4005, False) * .10 + f * .04, OAK); bd = np.exp(-((ly - (q - 14)) / 6.) ** 2); c = np.where(sh[..., None], wc, c); H = np.where(sh, 20 + bd * 5 + sm(q, q - 5, ly) * 3, H); top = sm(0, 46, ly); c = np.where(sh[..., None], c, c * (.34 + .66 * top)[..., None]); du = sm(.2, 2.2, fbm(4006, 1.8, 3, 90)) * .22; c = lerp(c, (74, 68, 66), du * (~sh)); H = np.maximum(H, -14); o = lit(c, H, .52, .66, ((4, .035), (12, .016)), .05, lo=.3); put('tr_gothbooks', o, H, .45)
def gothport():
    """four portraits (2 x 2 in one picture), dark oil in gilded frames. The eyes of number 0 sit at (.395, .368) and (.565, .368) of its quarter"""
    q = 512; W = np.zeros((S, S, 3), np.float32); HH = np.zeros((S, S), np.float32); GX, GY = XY(q, q); u, v = GX / q, GY / q
    for k in range(4):
        r = rng(4100 + k); n = np.roll(fbm(4110 + k, 1.7, 3, 90), k * 77, 1)[:q, :q]; f = fbm(4120 + k, .8, 40)[:q, :q]; br = fbm(4130 + k, 1.3, 5, 300, ax=1., ay=.35)[:q, :q]; M = lambda fn, b=0.: blur(draw(fn, q, q, 3), b, False) if b else draw(fn, q, q, 3); e = lambda x, y, a, b, s=1.: np.exp(-(((u - x) / a) ** 2 + ((v - y) / b) ** 2) * s)
        c = ramp(.26 + .30 * e(.68, .30, .42, .46) + n * .05 + br * .035, [(14, 10, 9), (42, 30, 22), (74, 54, 36), (104, 78, 50)])
        cx = .48; fem = k in (1, 3); hair = [(22, 18, 20), (58, 20, 14), (92, 88, 86), (30, 22, 18)][k]; coat = [(26, 10, 14), (24, 30, 46), (34, 30, 28), (54, 14, 20)][k]
        sh = M(lambda p: p.poly(curve([(40, 530), (70, 430), (140, 372), (206, 350), (246, 352), (292, 352), (352, 374), (424, 432), (460, 530)], 8)) if not fem else p.poly(curve([(86, 530), (104, 446), (160, 384), (214, 362), (246, 364), (282, 362), (336, 386), (396, 448), (418, 530)], 8)), 2.5); cl = np.array(coat, np.float32) * (1 + .5 * e(.30, .80, .26, .22) + br * .16)[..., None]; c = lerp(c, cl, sh)
        if fem: bk = M(lambda p: p.poly(curve([(158, 250), (150, 170), (176, 112), (246, 84), (316, 112), (342, 170), (338, 262), (356, 380), (318, 420), (246, 400), (170, 418), (136, 372)], 8, True)), 3); c = lerp(c, np.array(hair) * (1 + br * .35 + .6 * e(.36, .34, .1, .2))[..., None], bk)
        nk = M(lambda p: p.poly([(206, 290), (286, 290), (296, 380), (246, 404), (196, 380)]), 2); skin = [(188, 172, 156), (206, 176, 152), (178, 150, 128), (202, 184, 168)][k]; sk = lambda s: np.array(skin) * s[..., None]; c = lerp(c, sk(.46 + .16 * e(.42, .66, .1, .12) + br * .02), nk)
        face = M(lambda p: p.poly(curve([(176, 200), (182, 142), (246, 112), (310, 142), (316, 200), (306, 262), (280, 310), (246, 330), (212, 310), (186, 262)] if k != 2 else [(170, 204), (178, 144), (246, 112), (314, 144), (322, 204), (314, 272), (288, 318), (246, 334), (204, 318), (178, 272)], 8, True)), 1.6); lightf = .16 + .86 * np.clip(1 - ((u - .40) / .22) ** 2 * .55 - ((v - .40) / .30) ** 2 * .35, 0, 1) - .34 * sm(.47, .62, u)
        fc = sk(lightf + n * .02 + br * .025) * np.array([1, .96, .93]); drk = np.array((44, 22, 18.))
        for s, x in ((-1, .395), (1, .565)): fc = lerp(fc, drk, .55 * e(x, .345, .052, .030) + .30 * e(x, .400, .050, .022)); fc = lerp(fc, (30, 16, 14), .85 * M(lambda p: p.line(bez((x * q - 26, 172 + (4 if s < 0 else 0)), (x * q - 12, 160), (x * q + 10, 160), (x * q + 26, 172 + (0 if s < 0 else 4)), 10), [2, 4, 6, 7, 7, 7, 6, 5, 4, 3, 2]), .9))
        for x in (.395, .565): ey = M(lambda p: p.poly(curve([(x * q - 17, 189), (x * q, 181), (x * q + 17, 189), (x * q, 195)], 6, True)), .8); fc = lerp(fc, (158, 146, 128), ey * .80); ir = M(lambda p: p.circ(x * q, 188, 7.5), .7) * ey; fc = lerp(fc, [(96, 24, 14), (40, 66, 58), (64, 48, 30), (70, 52, 26)][k], ir); fc = lerp(fc, (10, 6, 6), M(lambda p: p.circ(x * q, 188, 3.6), .6)); fc = lerp(fc, (250, 244, 230), M(lambda p: p.circ(x * q - 3, 185, 1.8), .4) * .9); fc = lerp(fc, (34, 16, 14), M(lambda p: p.line(bez((x * q - 18, 188), (x * q - 7, 179), (x * q + 7, 179), (x * q + 18, 188), 8), 2.6), .6) * .8)
        fc = lerp(fc, drk, .52 * e(.545, .44, .020, .075) + .50 * e(.500, .500, .030, .012) + .26 * e(.52, .545, .06, .014)); fc = lerp(fc, (255, 236, 214), .42 * e(.468, .455, .012, .05)); mo = M(lambda p: p.poly(curve([(222, 284), (236, 279), (246, 281), (257, 279), (271, 284), (258, 289), (246, 290), (234, 289)], 6, True)), 1.0); fc = lerp(fc, [(96, 40, 38), (134, 58, 52), (112, 66, 56), (124, 42, 42)][k], mo * .75); fc = lerp(fc, (46, 14, 14), M(lambda p: p.line([(219, 284), (246, 285.5), (274, 283.5)], 2.2), .8) * .8); c = lerp(c, fc, face)
        if not fem:
            hr = M(lambda p: (p.poly(curve([(168, 236), (158, 160), (184, 104), (246, 82), (310, 100), (336, 160), (326, 236), (312, 196), (300, 150), (246, 158 if k == 0 else 132), (192, 150), (182, 196)], 7, True)),), 1.8); c = lerp(c, np.array(hair) * (1 + br * .4 + .9 * e(.36, .22, .08, .1))[..., None], hr); 
            if k == 0: c = lerp(c, np.array(hair) * 1.1, M(lambda p: p.poly(curve([(214, 270), (236, 264), (246, 267), (258, 264), (280, 270), (262, 274), (246, 273), (228, 274)], 6, True)), 1.) * .9); c = lerp(c, np.array(hair), M(lambda p: p.poly([(236, 304), (258, 304), (247, 346)]), 1.6) * .85)
            else: c = lerp(c, np.array(hair) * (1 + br * .5)[..., None], M(lambda p: p.poly(curve([(180, 262), (212, 276), (246, 300), (282, 276), (314, 262), (306, 330), (246, 382), (188, 330)], 7, True)), 2.5) * .92)
            ruf = np.zeros((q, q), np.float32)
            for i in range(13 if k == 0 else 0): a = (i - 6) / 6 * 1.25; x, y = 246 + math.sin(a) * 104, 322 + math.cos(a) * 40; ruf = np.maximum(ruf, M(lambda p: p.circ(x, y, 19, ry=15), 1.2)); 
            c = lerp(c, np.array((186, 180, 170)) * (.55 + .35 * np.sin(u * 150) * .6 + .35 * e(.36, .70, .16, .1))[..., None], ruf)
        else:
            c = lerp(c, np.array(hair) * (1.1 + br * .4)[..., None], M(lambda p: p.poly(curve([(168, 250), (164, 160), (190, 108), (246, 92), (306, 108), (330, 160), (326, 250), (312, 196), (292, 146), (246, 126), (202, 150), (182, 200)], 7, True)), 1.6)); jw = [(214, 176, 90), (196, 20, 26)][k == 3]
            for i in range(9): a = (i - 4) / 4 * .9; x, y = 246 + math.sin(a) * 52, 344 + math.cos(a) * 30; c = lerp(c, jw, M(lambda p: p.circ(x, y, 5), .6)); c = lerp(c, (255, 240, 220), M(lambda p: p.circ(x - 1.5, y - 1.5, 1.5), .4))
        c = c * (1 - .50 * sm(.30, .75, np.hypot((u - .47) * 1.05, v - .45)))[..., None]; cr = np.exp(-(cells(4140 + k, 420, .95, 1., 5.)[0][:q, :q] / .9) ** 2) * .30; c = c * (1 - cr)[..., None]; c = lerp(c, (104, 76, 40), .16) * .82
        ed = np.minimum(np.minimum(GX, q - 1 - GX), np.minimum(GY, q - 1 - GY)); fr = ed < 50; orn = np.zeros((q, q), np.float32); along = np.where(np.minimum(GX, q - 1 - GX) < np.minimum(GY, q - 1 - GY), GY, GX); prof = np.interp(ed, [0, 4, 9, 14, 34, 39, 43, 47, 50], [0, 9, 13, 8, 8, 13, 9, 5, 0]).astype(np.float32); prof = prof + 4.5 * (np.abs(ed - 24) < 9) * np.maximum(0, np.cos(along / q * 2 * math.pi * 16)) * np.sqrt(np.clip(1 - ((ed - 24) / 9) ** 2, 0, 1)); gc = ramp(.40 + n * .08 + f * .04 + prof * .012, [(44, 28, 12), (108, 76, 32), (164, 124, 58), (214, 178, 104)]); mit = np.abs(np.minimum(GX, q - 1 - GX) - np.minimum(GY, q - 1 - GY)) < 1.6; gl = lit(gc, prof, .46, .80, ((3, .05),), .05, wrap=False) * (1 - .5 * (mit & fr))[..., None]; c = np.where(fr[..., None], gl, c * (.35 + .65 * sm(50, 66, ed))[..., None]); y0, x0 = (k // 2) * q, (k % 2) * q; W[y0:y0 + q, x0:x0 + q] = c; HH[y0:y0 + q, x0:x0 + q] = np.where(fr, prof, br * .25 - cr)
    put('tr_gothport', W, HH, .5, wrap=False)
def sky_(name, seed, moon, cols, mc, glow, mx=.5, my=.36, mr=.125, w=2048, h=1024, spikes=True):
    """what one sees through the windows: moon, torn clouds, mountains. Glows as a whole (_luma), so no lamp in the room changes it"""
    GX, GY = XY(w, h); u, v = GX / h, GY / h; cx, cy = mx * w / h, my; R = np.hypot(u - cx, v - cy); a = fbm(seed, 1.9, 2, 200, ax=.55, ay=1.7, w=w, h=h); b = fbm(seed + 1, 1.7, 3, 300, ax=.5, ay=1.9, w=w, h=h); base = ramp(np.clip(.10 + .62 * v + .10 * a, 0, 1), cols); base = base + np.array(glow, np.float32) * (np.exp(-(R / .30) ** 2) * .55 + np.exp(-(R / .70) ** 2) * .30)[..., None]; r = rng(seed + 2)
    st = np.zeros((h, w), np.float32)
    for i in range(260): x, y = r.uniform(0, w), r.uniform(0, h * .7); st = np.maximum(st, 0) if False else st; q = r.uniform(.6, 1.5); xi, yi = int(x), int(y); st[max(0, yi - 3):yi + 4, max(0, xi - 3):xi + 4] = np.maximum(st[max(0, yi - 3):yi + 4, max(0, xi - 3):xi + 4], np.exp(-((GX[max(0, yi - 3):yi + 4, max(0, xi - 3):xi + 4] - x) ** 2 + (GY[max(0, yi - 3):yi + 4, max(0, xi - 3):xi + 4] - y) ** 2) / q ** 2) * r.uniform(.2, .9))
    base = base + st[..., None] * np.array((150, 150, 170.)); c1 = fbm(seed + 3, 1.6, 2, 160, w=w, h=h); cr = np.zeros((h, w), np.float32)
    for i in range(16): t = r.uniform(0, 6.28); d = mr * r.uniform(0, .85); q = mr * r.uniform(.05, .26); cr += -np.exp(-((u - cx - d * math.cos(t)) ** 2 + (v - cy - d * math.sin(t)) ** 2) / q ** 2) * .16
    disc = sm(mr + .0016, mr - .0016, R); lm = .92 + cr + c1 * .045 - .22 * sm(mr * .5, mr, R); base = lerp(base, np.array(mc, np.float32) * np.clip(lm, .2, 1.1)[..., None], disc)
    for k, (lo, hi, dens) in enumerate(((.15, 1.6, .62), (.55, 1.8, .80))):
        cl = [a, b][k] + .55 * (v - .45) * 2 * (1 if k else .5); m = sm(lo, hi, cl); edge = np.exp(-((cl - lo - .25) / .30) ** 2) * np.exp(-(R / (.46 - .12 * k)) ** 2); col = ramp(np.clip(.10 + .50 * v + .25 * np.exp(-(R / .5) ** 2) - .06 * k, 0, 1), cols) * (.62 - .18 * k); base = lerp(base, col, m * dens); base = base + np.array(mc, np.float32) * (edge * (.42 - .12 * k))[..., None]
    if spikes:
        for k, (y0, am, cc) in enumerate(((.80, .075, .34), (.885, .07, .13))): rr = fbm(seed + 8 + k, 1.7, 3, 120, w=w, h=8)[0]; q = fbm(seed + 10 + k, 1.2, 18, 500, w=w, h=8)[0]; pk = np.maximum(1 - np.abs(rr), -1); ln = y0 - am * pk - .012 * q; m = sm(-.002, .002, v - ln[None]); base = lerp(base, ramp(np.array([[.35]]), cols)[0, 0] * cc + np.array(glow) * .05 * (1 - k) * np.exp(-((u - cx) / .5) ** 2)[..., None], m)
    put(name, base * .30, None, luma=base, wrap=False)
def duskred(): sky_('tr_duskred', 4200, 1, [(14, 5, 16), (46, 10, 24), (104, 22, 28), (150, 48, 36)], (252, 116, 74), (150, 30, 20), .5, .40, .20)
def duskblue(): sky_('tr_duskblue', 4300, 1, [(8, 9, 26), (20, 24, 56), (42, 50, 96), (76, 88, 136)], (232, 236, 246), (44, 60, 118), .5, .36, .14)
def duskdawn(): sky_('tr_duskdawn', 4200, 1, [(40, 50, 92), (110, 92, 128), (214, 140, 110), (255, 214, 140)], (250, 240, 214), (110, 74, 30), .5, .40, .05)
def duskecl():
    """the moon goes dark: black disc, burning rim. Same mountains as in the others"""
    sky_('tr_duskecl', 4200, 1, [(5, 2, 7), (17, 4, 10), (40, 8, 12), (62, 16, 16)], (60, 10, 10), (60, 12, 8), .5, .40, .20); w, h = 2048, 1024; GX, GY = XY(w, h); R = np.hypot(GX / h - 1., GY / h - .40); a = np.arctan2(GY / h - .40, GX / h - 1.); ray = fbm(4250, 1.4, 3, 60, w=w, h=8)[0][((a + math.pi) / (2 * math.pi) * (w - 1)).astype(int)]; b = np.asarray(Image.open(OUT + 'tr_duskecl_luma.jpg')).astype(np.float32); cor = np.exp(-np.maximum(R - .20, 0) / (.035 + .012 * ray)) * sm(.197, .203, R) + .25 * np.exp(-np.maximum(R - .20, 0) / .12) * sm(.197, .203, R); m = sm(.80 - .06, .80 - .10, GY / h); b = b + (cor * m)[..., None] * np.array((255, 96, 56.)); b = b * (1 - .97 * sm(.203, .197, R))[..., None]; put('tr_duskecl', b * .3, None, luma=b, wrap=False)
def clockback():
    """the great dial from the inside: numbers the wrong way round, and the moon behind the milk glass"""
    global OUT; o = OUT; import tempfile; t = tempfile.mkdtemp() + '/'; OUT = t; clockface(); OUT = o; c = np.asarray(Image.open(t + 'tr_clockface.jpg')).astype(np.float32)[:, ::-1]; l = np.asarray(Image.open(t + 'tr_clockface_luma.jpg')).astype(np.float32)[:, ::-1]; R = np.hypot(X - 600, Y - 420); cl = fbm(4400, 1.8, 2, 90, ax=.6, ay=1.6); m = sm(238, 214, R); g = .55 + 1.25 * m * (1 - .10 * np.clip(cl, 0, 2)) + .55 * np.exp(-(R / 330) ** 2) - .13 * np.clip(cl, 0, 2) * (1 - m); lu = l * g[..., None] * np.array([.86, .95, 1.12]); h = None
    put('tr_clockback', c * .8, None, luma=lu, wrap=False); n = np.asarray(Image.open(t + 'tr_clockface_norm.jpg'))[:, ::-1].copy(); n[..., 0] = 255 - n[..., 0]; Image.fromarray(n).save(OUT + 'tr_clockback_norm.jpg', quality=91)
def gothdrape():
    """heavy curtain in folds, 'fit' in height, repeats sideways; gold hem at the foot"""
    n = fbm(4500, 1.8, 2, 60); we = thread(8); ph = X / S * 2 * math.pi; w = np.sin(ph * 7 + .8 * np.sin(ph * 2 + 1) + .10 * np.sin(Y / S * 5)) * .62 + np.sin(ph * 15 + 1.3 + .9 * np.sin(ph * 3)) * .24 + np.sin(ph * 3 + .4) * .22; H = w * 26 * (.55 + .45 * sm(0, 500, Y)); c = ramp(.46 + n * .05 + we * .05 + w * .20, [(16, 3, 6), (44, 7, 13), (78, 15, 21), (112, 32, 33)]); hem = np.maximum(sm(26, 22, np.abs(Y - 958)), sm(5, 3, np.abs(Y - 905))); lz = (np.abs(((X / 32) % 1) - .5) * 2 + np.abs(Y - 958) / 20) < .85; gd = ramp(.42 + w * .22 + we * .08 + .16 * lz, GOLDT); c = lerp(c, gd, hem); top = sm(60, 0, Y); c = c * (1 - .45 * top)[..., None]; dx = slope(blur(H, 2))[0]; c = c * np.clip(1.02 + w * .34 - dx * .30, .22, 1.5)[..., None]; c = c * (1 - .35 * sm(1000, 1023, Y))[..., None]; put('tr_gothdrape', c, H + we * .2, .35)
def mirror():
    """old glass in a silvered frame, 'fit' (twice as high as wide): blind in the corners, and nobody in it"""
    n = fbm(4600, 2.0, 2, 60); f = fbm(4601, .9, 24); u, v = (X - 512) / 512, (Y - 512) / 512; e = np.minimum(np.minimum(X, S - 1 - X), np.minimum(Y, S - 1 - Y) * 2.); fr = e < 96; g = .30 + .16 * n * .5 + .28 * np.exp(-(((X + Y * .5 - 640) / 90) ** 2)) + .20 * np.exp(-(((X + Y * .5 - 900) / 40) ** 2)) - .25 * v; c = ramp(np.clip(g, 0, 1), [(12, 14, 22), (34, 40, 56), (70, 80, 100), (124, 134, 150)]); fox = sm(.55, 1.8, fbm(4602, 1.6, 4, 160) + 1.5 * sm(150, 90, e)); c = lerp(c, (30, 26, 26), fox * .85); prof = np.interp(e, [0, 8, 18, 30, 66, 76, 86, 96], [0, 14, 20, 11, 11, 20, 12, 0]).astype(np.float32); al = np.where(np.minimum(X, S - X) < np.minimum(Y, S - Y) * 2, Y * 2, X); prof = prof + 7 * np.sqrt(np.clip(1 - ((e - 48) / 17) ** 2, 0, 1)) * np.maximum(0, np.cos(al / S * 2 * math.pi * 20)); s = ramp(.42 + n * .07 + f * .05 + prof * .010, [(26, 26, 30), (72, 72, 80), (128, 128, 136), (196, 196, 200)]); H = np.where(fr, prof, 0) + 0; c = np.where(fr[..., None], lit(s, prof, .44, .85, ((4, .05),), .05, wrap=False), c); put('tr_mirror', c, H, .5, luma=np.where(fr[..., None], 0, c * .55), wrap=False)
def flame():
    """candle flame for candles made of brushes: glows"""
    v = Y / S; u = np.abs(X / S - .5) * 2; c = ramp(np.clip(1.15 - v * .55 - u * .25 + fbm(4700, 1.8, 2, 30) * .04, 0, 1), [(150, 40, 8), (255, 130, 30), (255, 214, 120), (255, 250, 220)]); c = cv2.resize(c, (128, 128), interpolation=cv2.INTER_AREA); Image.fromarray(np.clip(c, 0, 255).astype(np.uint8)).save(OUT + 'tr_flame.jpg', quality=92); Image.fromarray(np.clip(c, 0, 255).astype(np.uint8)).save(OUT + 'tr_flame_luma.jpg', quality=92); print('tr_flame')
def parchment():
    """the sheet a note is written on (2D, client/cl_castle.qc): ragged, stained, with a wax seal's shadow"""
    w, h = 1024, 816; n = fbm(4800, 1.8, 2, 90, w=w, h=h); f = fbm(4801, .9, 24, w=w, h=h); fib = fbm(4802, 1.1, 6, 500, ax=.12, ay=1., w=w, h=h); GX, GY = XY(w, h); e = np.minimum(np.minimum(GX, w - 1 - GX), np.minimum(GY, h - 1 - GY)) - 16 + fbm(4803, 1.5, 6, 120, w=w, h=h) * 5.5; a = sm(-1.5, 1.5, e); c = ramp(.56 + n * .07 + f * .03 + fib * .025, [(120, 88, 52), (176, 142, 94), (212, 184, 136), (232, 212, 170)]); c = lerp(c, (120, 78, 40), sm(60, -4, e) * .62); c = lerp(c, (70, 40, 20), sm(12, 0, e) * .7)
    for x, y, r in ((790, 640, 74), (180, 130, 52)): d = np.hypot(GX - x, (GY - y) * 1.04) + n * 3; c = lerp(c, (128, 84, 46), (np.exp(-((d - r) / 5.) ** 2) * .34 + sm(r, r * .4, d) * .10))
    for q in (h / 3, 2 * h / 3): c = c * (1 - .13 * np.exp(-((GY - q - n * 1.5) / 2.2) ** 2) + .07 * np.exp(-((GY - q - 5 - n * 1.5) / 3.) ** 2))[..., None]
    sh = blur(a, 9, False); al = np.maximum(a, np.clip(sh * .55, 0, 1) * (1 - a)); c = lerp((12, 8, 6), c, a); Image.fromarray(np.dstack([np.clip(c, 0, 255).astype(np.uint8), np.clip(al * 255, 0, 255).astype(np.uint8)])).save(OUT + 'dusk_parchment.png'); print('dusk_parchment')
ALL = dict(tr_goth=goth, tr_gothblk=gothblk, tr_gothtrim=gothtrim, tr_gothfloor=gothfloor, tr_gothpanel=gothpanel, tr_carpetred=carpetred, tr_gothwin=gothwin, tr_gothrose=gothrose, tr_dragonban=dragonban, tr_ossuary=ossuary, tr_brass=brass, tr_gear=gear, tr_clockface=clockface, tr_organpipes=organpipes, tr_ironfence=ironfence, tr_thorns=thorns, tr_bloodmarble=bloodmarble, tr_slateblk=slateblk, tr_deadplank=deadplank, tr_crookplaster=crookplaster,
    tr_gothbooks=gothbooks, tr_gothport=gothport, tr_duskred=duskred, tr_duskblue=duskblue, tr_duskdawn=duskdawn, tr_duskecl=duskecl, tr_clockback=clockback, tr_gothdrape=gothdrape, tr_mirror=mirror, tr_flame=flame, dusk_parchment=parchment)
if __name__ == '__main__':
    for n in ([a.lstrip('{') for a in sys.argv[2:]] or ALL): ALL[n]()
