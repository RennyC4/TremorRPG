#!/usr/bin/env python3
"""Beards for him, make-up for her (2027-01-02). Writes models/face_<name>_<m|f>.glb, textures/tremor_face_<name>_<m|f>_mask.png and
scripts/tremor_face.shader. Each is a patch of the body's own face, half a millimetre further out, with the body's texture painted over, and for the longer
beards locks of hair (hair.py). Skinned to the body's skeleton, drawn like the hair. Mask: R skin, G hair, B iris, as the body's.
Usage: face.py <models dir> <models out> <textures out> [name,name]      Names and order: Appearance_FaceName / _FaceFile in enums.qc"""
import sys, os, math
from hair import *
sys.path.insert(0, os.path.join(HERE, '..', 'giants')); from meshkit import unwrap
HIM = ['stubble', 'moustache', 'goatee', 'chops', 'full', 'long', 'braided']; HER = ['rose', 'crimson', 'kohl', 'smoke', 'gilded', 'woad', 'warpaint']
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
def patch(h, sex):
    """the front of the face: triangles, and a picture of where each texel lies"""
    g = h.g; v, n, u, T, _ = pose(g)[0]; w = weld(v); c = v[T].mean(1); x0 = XC[sex]
    k = (c[:, 1] > (1.475 if sex == 'm' else 1.455)) & (c[:, 1] < (1.69 if sex == 'm' else 1.645)) & (c[:, 2] > (-.03 if sex == 'm' else .004)) & (abs(c[:, 0] - x0) < .085) & (n[T].mean(1)[:, 2] > -.75)
    K = comps(T, w); big = np.bincount(K[k]).argmax(); k &= K == big; return v, n, u % 1, T[k]
class Canvas:
    def __init__(s, h, sex, N=1024):                                        # laid out anew: the body's texture is too coarse here for a fine line
        v, n, uv, T = patch(h, sex); ff, s.U, k, sc = unwrap(v, T, N, 5); at = np.zeros(len(s.U), int); at[ff.ravel()] = T.ravel(); s.at = at; s.T = ff; s.v = v[at]; s.n = n[at]; uv = uv[at]; s.sex = sex; s.size = N
        tx = np.asarray(h.g.image(0).convert('RGB')); mk = np.asarray(Image.open(f'{DATA}/textures/tremor_body_mask_{sex}.png').convert('RGBA')); tri = bary(s.U, s.T, N); s.have = tri >= 0; s.yy, s.xx, k_, B = bcoords(s.U, s.T, tri, N); q = np.einsum('nk,nkc->nc', B, uv[s.T[k_]]) * 2048 - .5
        s.X = np.einsum('nk,nkc->nc', B, s.v[s.T[k_]]); s.X[:, 0] -= XC[sex]; L = []
        for a, f in ((tx, cv2.INTER_CUBIC), (mk, cv2.INTER_LINEAR)): z = np.zeros((N, N, a.shape[2]), np.float32); z[s.yy, s.xx] = np.concatenate([cv2.remap(a.astype(np.float32), q[i:i + 30000, 0].astype(np.float32)[None], q[i:i + 30000, 1].astype(np.float32)[None], f, borderMode=cv2.BORDER_REPLICATE)[0] for i in range(0, len(q), 30000)]) / 255; L.append(np.clip(z, 0, 1))
        s.tx, s.mk = L; print(sex, 'face patch', len(T), 'triangles,', k, 'pieces,', round(1000 / sc, 2), 'mm a texel')
    def blank(s): s.c = s.tx.copy(); s.m = s.mk.copy()
    def paint(s, a, col, hair=False, mul=False, solid=False):
        """a: how much, per texel of X; col: colour. mul: darkens what is there instead of covering it"""
        a = np.clip(a, 0, 1).astype(np.float32); a = ss(.08, .72, a) if solid else a; q = s.c[s.yy, s.xx]; col = np.asarray(col, np.float32); new = q * col if mul else col * (.72 + .28 * np.clip(q.mean(1, keepdims=True) / .5, .4, 1.5)) if not hair else col; s.c[s.yy, s.xx] = q * (1 - a[:, None]) + new * a[:, None]; m = s.m[s.yy, s.xx]
        if hair: g_ = ss(.2, .8, a) if solid else a; m[:, 0] *= 1 - g_; m[:, 1] = np.maximum(m[:, 1] * (1 - g_), g_)
        elif not mul: m[:, 0] *= 1 - a; m[:, 1] *= 1 - a
        s.m[s.yy, s.xx] = m
    def save(s, name, ot): al = np.ones((s.size,) * 2, bool); s.im = Image.fromarray(spill((np.clip(s.c, 0, 1) * 255 + .5).astype('u1'), s.have, al)); m = Image.fromarray(spill((np.clip(s.m, 0, 1) * 255 + .5).astype('u1'), s.have, al), 'RGBA'); (m if s.sex == 'f' else m.resize((512, 512), Image.BOX)).save(f'{ot}/tremor_face_{name}_{s.sex}_mask.png', optimize=True)
# ---- him. Places: |x| from the middle, height
def zones(X):
    """how thick a beard grows here, 0..1: (cheeks, jaw and chin, moustache, goatee, sides). Soft where a real one thins out: up the cheek, beside the soul patch, on the neck"""
    x, y, z = abs(X[:, 0]), X[:, 1], X[:, 2]; top = np.interp(x, [0, .022, .031, .038, .048, .058, .066, .072], [1.5490, 1.5505, 1.5610, 1.5640, 1.5705, 1.5870, 1.6180, 1.6480]); low = np.interp(z, [-.01, .03, .07, .10], [1.532, 1.510, 1.492, 1.488])
    b = ss(.0040, -.0055, y - top) * ss(-.007, .007, y - low) * ss(-.014, .002, z) * np.where(y > 1.565, ss(.0790, .0735, x), 1) * ss(1.645, 1.625, y); lip = ss(-.002, .0012, y - 1.5487 - .008 * (x / .029) ** 2) * ss(1.5700, 1.5655, y) * ss(.0325, .028, x); b = b * (1 - lip)
    b = b * (1 - .85 * np.exp(-((x - .0155) / .0062) ** 2 - ((y - 1.5445) / .0038) ** 2))                                                    # the bare places beside the soul patch
    mt = np.interp(x, [0, .004, .012, .022, .030, .036], [1.5765, 1.5790, 1.5795, 1.5740, 1.5665, 1.5575]); ml = np.interp(x, [0, .010, .022, .028, .031, .037], [1.5660, 1.5655, 1.5620, 1.5575, 1.5490, 1.5400])
    mu = ss(.0016, -.0030, y - mt) * ss(-.0010, .0010, y - ml) * ss(.0385, .0335, x) * (1 - .25 * np.exp(-(x / .0024) ** 2)) * ss(1.5405, 1.5470, y)
    go = b * ss(.0345, .0285, x + .35 * np.maximum(0, 1.540 - y)) * ss(1.558, 1.552, y) * ss(.050, .066, z); sd = b * ss(.030, .041, x + .45 * np.minimum(0, y - 1.545)); return b, mu, go, sd
def flow(q, s=0.):
    """which way the hair lies: under the nose from the middle outwards, on the cheek down and a little forward, below the jaw forward"""
    x, y, z = abs(q[0]), q[1], q[2]; sg = np.sign(q[0]) if x > .0012 else 0.; m = ss(1.5530, 1.5600, y) * ss(.036, .031, x); t = ss(.008, .032, x); a = np.array([sg * (.95 - .75 * t), -.62 - .8 * t, .05]); ck = ss(.035, .060, x); b = np.array([-sg * .10 * (1 - ck), -1., .38 * ck + .15 * ss(1.515, 1.500, y)]); return a * m + b * (1 - m)
def strokes(c, dens, col):
    """the hair's first layer, painted: a shadow and fine strokes the way it lies"""
    X = c.X; x, y = X[:, 0], X[:, 1]; a = np.arctan2(x, X[:, 2] + .02) * .085; m = ss(1.5530, 1.5600, y) * ss(.036, .031, abs(x)); r = np.random.RandomState(4); G = cv2.GaussianBlur(r.randn(1024, 1024).astype(np.float32), (0, 0), .8); G /= G.std()
    def at(u, v): return np.concatenate([cv2.remap(G, (u[i:i + 30000] % 1023).astype(np.float32)[None], (v[i:i + 30000] % 1023).astype(np.float32)[None], cv2.INTER_LINEAR)[0] for i in range(0, len(u), 30000)])
    lo = at(a * 180 + 40, y * 180); g1 = at(a / .00036 + y * 260, y / .0042); d = np.sign(x) * .0; g2 = at((y + abs(x) * .75) / .00036, (abs(x) - .5 * y) / .0040); g = g1 * (1 - m) + g2 * m; k = np.clip(dens, 0, 1); c.paint(np.clip(k * (.45 + .48 * k) + k * (.25 + .5 * k) * np.clip(.30 + .55 * g + .18 * lo, 0, 1), 0, .97), np.asarray(col)[None] * np.clip(1.10 + .22 * g, .8, 1.6)[:, None], True, solid=True)
def stubbled(c, dens, col):
    X = c.X; r = np.random.RandomState(8); N = c.size; st = cv2.GaussianBlur(r.randn(N, N).astype(np.float32), (0, 0), .62); st /= st.std(); lo = cv2.GaussianBlur(r.randn(N, N).astype(np.float32), (0, 0), 9); lo /= lo.std(); q = st[c.yy, c.xx]; w = np.clip(dens * (1 + .18 * lo[c.yy, c.xx]), 0, 1); c.paint(w * (.30 + .34 * ss(.1, 1.6, q)), col, True)
BV = 4
def beardtex(mean):
    """four columns of fine hairs, roots on top; the last one only has a few"""
    S = 1024; W = 256; r = np.random.RandomState(12); L = np.zeros((S, S), np.float32); A = np.zeros((S, S), np.float32); y = np.arange(S)
    for c in range(BV):
        for layer in range(3 if c < 3 else 1):
            n = (34, 30, 26)[layer] if c < 3 else 11
            for k in range(n):
                x0 = 10 + (W - 20) * (k + .5 + .8 * (r.rand() - .5)) / n; end = S * np.clip(.985 - .52 * r.rand() ** 1.5 - .42 * (abs(x0 / W - .5) * 2) ** 2.2 * (.5 + .7 * r.rand()), .25, .985); t = y / end; cx = x0 + 9 * (r.rand() - .5) * t ** 1.6 * 2 + 3.5 * np.sin(t * (2.5 + 2 * r.rand()) + r.rand() * 6) * t + (x0 - W / 2) * .05 * t; cx = np.clip(cx, 4, W - 5); hw = (4.3 + 1.6 * r.rand()) * np.clip((1.02 - t) * 1.7, .34, 1) * (t < 1); tone = np.exp(.24 * r.randn() + .10 * layer) * np.interp(t, [0, .25, .7, 1], [.86, .97, 1.06, 1.18])
                for i in range(0, 11): u = (i - 5) / 5.; xi = np.rint(cx + u * hw).astype(int); ok = (t < 1) & (abs(u) * hw <= hw); sh = (1 - .55 * u ** 2) * (1 + .18 * (u < -.1)); L[y[ok], (c * W + xi)[ok]] = (tone * sh)[ok]; A[y[ok], (c * W + xi)[ok]] = 1
    L = cv2.GaussianBlur(L, (0, 0), .7) / np.maximum(cv2.GaussianBlur(A, (0, 0), .7), 1e-3); al = cv2.GaussianBlur(A, (0, 0), .8); L = np.where(al > .02, L, 1); L /= L[al > .5].mean(); im = np.asarray(mean)[None, None] * np.clip(L, .3, 2.3)[..., None]; im = im + np.array([9, 6, 4]) * np.clip(L - 1.1, 0, 1.2)[..., None]; return np.concatenate([np.clip(im, 0, 255), np.clip(al * 1.25, 0, 1)[..., None] * 255], 2).astype(np.uint8)
def card(M, P, N, w, var, flip, tip=.9, bow=.06):
    """a strip of hairs; lit like the skin under it, so the beard is one soft body and no scales"""
    P = np.asarray(P); n = len(P); t = nz(np.gradient(P, axis=0)); N = nz(N - (N * t).sum(1)[:, None] * t); b = np.cross(t, N); s = np.linspace(0, 1, n); hw = (w * np.interp(s, [0, .3, 1], [.85, 1, tip]) / 2)[:, None]; V = np.stack([P - b * hw - N * bow * w * .6, P + N * bow * w * .4, P + b * hw - N * bow * w * .6], 1); nn = np.stack([nz(N - b * .28), N, nz(N + b * .28)], 1); uu = np.array([.006, .5, .994]) * .25 + (var % BV) * .25; uu = uu[::-1] if flip else uu
    U = np.stack([np.broadcast_to(uu, (n, 3)), np.broadcast_to((.004 + .99 * s)[:, None], (n, 3))], -1); T = [q for i in range(n - 1) for k in range(2) for a in [i * 3 + k] for q in ([a, a + 1, a + 4], [a, a + 4, a + 3])]; M.add(V.reshape(-1, 3), nn.reshape(-1, 3), U.reshape(-1, 2), T, 0)
def beard(name, h, c, hc):
    X = c.X; b, mu, go, sd = zones(X); c.blank(); M = Mesh(); M2 = Mesh(); r = np.random.RandomState(sum(map(ord, name))); V = c.v[c.T] - [XC['m'], 0, 0]; fwd = np.array([0, 0, 1.])
    def seeds(i, step):
        B = r.dirichlet((1, 1, 1), (len(V), 90)); Q = np.einsum('tkb,tbc->tkc', B, V).reshape(-1, 3); f = np.maximum(*zones(Q)[:2]) if i == 'all' else zones(Q)[i]; k = f > .10 + .55 * r.rand(len(Q)); Q, f = Q[k], f[k]; o = r.permutation(len(Q)); Q, f = Q[o], f[o]; out = []; keep = []
        from collections import defaultdict
        cell = defaultdict(list)
        for q, e in zip(Q, f):
            g = tuple(np.floor(q / step).astype(int))
            if all(np.linalg.norm(q - p) > step for a in (-1, 0, 1) for b_ in (-1, 0, 1) for d in (-1, 0, 1) for p in cell[(g[0] + a, g[1] + b_, g[2] + d)]): cell[g].append(q); out.append(q); keep.append(e)
        return sorted(zip(out, keep), key=lambda e: e[0][1])                # from below upwards: the upper hair lies over the lower
    def hairs(S, L, H, w, n=4, wild=.10):
        """L, H: length and how far it stands off, by place"""
        for p, f in S:
            n0 = h.sd(p[None], False)[1][0]; l = L(p) * (.55 + .45 * f) * (.85 + .3 * r.rand()); hh = H(p) * (.5 + .5 * f) * (.55 + .75 * r.rand()); fly = r.rand() < wild; m = n + (l > .030) * 3 + (l > .06) * 2; d = flow(p) + n0 * (.35 if fly else .12) + r.randn(3) * .09
            Q, N = grow(h, p - n0 * .0006, d, l, m, lambda q, s: flow(q) + (np.array([-q[0] * 15, 0, .05 * np.sin(s * 5 + p[0] * 90)]) if q[1] < 1.512 else 0) + n0 * (.30 * (1 - s) if fly else 0), lambda s: hh * np.interp(s, [0, .4, 1], [.12, .9, 1.]), ear=False, pull=.35, k=.5); k_ = ss(1.545, 1.500, Q[:, 1])[:, None] * .75; N = nz(N * (1 - k_) + nz(Q * [1, 0, 1] + [0, .012, -.01]) * k_); card(M, Q, N, w(p) * (.85 + .35 * r.rand()), 3 if fly or r.rand() > f + .25 else r.randint(3), r.rand() < .5)
    lipd = lambda p: np.clip((p[1] - np.interp(abs(p[0]), [0, .010, .022, .030, .037], [1.5650, 1.5645, 1.5605, 1.5520, 1.5400])) * 1.25, .0045, .015); M_ = lambda p: p[1] > 1.5535 and abs(p[0]) < .036
    jaw = lambda p: ss(1.560, 1.525, p[1]) * (.25 + .75 * ss(.010, .050, p[2])); chin = lambda p: ss(1.5465, 1.515, p[1]) * ss(.050, .012, abs(p[0])); W_ = lambda p: .0085 if M_(p) else .0100 + .0035 * jaw(p)
    if name == 'stubble': stubbled(c, np.maximum(b, mu), hc); return M, M2
    if name == 'moustache': stubbled(c, b * .35, hc); strokes(c, mu, hc); hairs(seeds(1, .0027), lambda p: lipd(p) * 1.25, lambda p: .0026 + .0014 * ss(.004, .016, abs(p[0])), lambda p: .0088)
    if name == 'goatee': stubbled(c, b * .30, hc); strokes(c, np.maximum(mu, go), hc); hairs(seeds(1, .0029), lipd, lambda p: .0019, W_); hairs(seeds(2, .0036), lambda p: .008 + .016 * chin(p), lambda p: .0018 + .0030 * chin(p), W_)
    if name == 'chops': stubbled(c, np.maximum(b, mu) * .25, hc); strokes(c, sd, hc); hairs(seeds(3, .0038), lambda p: .011 + .009 * jaw(p), lambda p: .0012 + .0036 * jaw(p), W_)
    if name in ('full', 'long', 'braided'):
        strokes(c, np.maximum(b, mu), hc); tip = lambda p: 1.425 + 16 * p[0] ** 2; e = (lambda p: max(0., (p[1] - tip(p)) * .96 - .02) * ss(1.543, 1.520, p[1]) * ss(.064, .046, abs(p[0]))) if name == 'long' else (lambda p: 0.)
        hairs(seeds('all', .0038), lambda p: lipd(p) if M_(p) else .0100 + .0075 * jaw(p) + .010 * chin(p) + e(p), lambda p: .0019 if M_(p) else .0010 + .0036 * jaw(p) + .0028 * chin(p), lambda p: W_(p) + (.004 if name == 'long' and p[1] < 1.53 else 0))
    if name == 'braided':                                                   # one plait from the chin, tied
        ct = np.array([0, CHIN['m'] - .008, .082]); Pp = np.array([ct + [0, -.105 * t, .008 * math.sin(t * 2.2)] for t in np.linspace(0, 1, 12)]); S = np.linspace(0, 1, 36); C_ = np.stack([np.interp(S, np.linspace(0, 1, 12), Pp[:, q]) for q in range(3)], 1); R = np.interp(S, [0, .15, .8, 1], [.0085, .0085, .0060, .0045])
        for q in range(3):
            ph = 2 * np.pi * (S * 3.2 + q / 3); L_ = C_ + np.array([1., 0, 0]) * (np.sin(ph) * R)[:, None] + fwd * (np.sin(2 * ph) * R * .45)[:, None]
            for sg in (1, -1): lock(M2, h, L_ + fwd * (sg * R * .15)[:, None], np.repeat((fwd * sg)[None], 36, 0), .0155, q * 2 + (sg > 0), bow=.34, g=2, v1=.86, prof=lambda x: np.interp(x, [0, .15, .8, 1], [1, 1, .72, .5]))
        for z_ in (.0, .003, .006): band(M2, h, C_[-1] + [0, z_, 0], np.array([0, -1., .1]), .0062)
        tail(M2, h, C_[-1], np.array([C_[-1] + [0, -.006 * t, 0] for t in range(6)]), lambda s: np.interp(s, [0, .4, 1], [.004, .006, .003]), 8, 4, nseg=5, w=.010)
    return M, M2
# ---- her
def makeup(name, c):
    X = c.X; c.blank(); x, y, z = abs(X[:, 0] - .002), X[:, 1], X[:, 2]; sx = X[:, 0] - .002; r = np.random.RandomState(5); g_ = cv2.GaussianBlur(r.randn(c.size, c.size).astype(np.float32), (0, 0), 1.2); gr = (g_ / g_.std())[c.yy, c.xx]; eye = np.clip(c.mk[c.yy, c.xx, 2] * 3, 0, 1); red = c.tx[c.yy, c.xx]
    ex, ey = (x - E_[0]), (y - E_[1])                                       # from the middle of the eye; the lids: an almond round it
    L = .0150; up = E_[2] * np.clip(1 - (ex / L) ** 2, 0, 1) ** .7; lo = -E_[3] * np.clip(1 - (ex / L) ** 2, 0, 1) ** .7; ball = ss(.0006, -.0002, ey - up) * ss(-.0006, .0002, ey - lo) * (abs(ex) < L); skin = 1 - ball
    def lips(col, a, gloss=.0):
        lw = .0225; u = np.clip(x / lw, 0, 1); tp = LIP[0] + np.interp(u, [0, .22, .5, 1], [.0058, .0072, .0052, .0004]); bt = LIP[0] - np.interp(u, [0, .4, .75, 1], [.0078, .0072, .0042, .0002]); k = ss(.0008, -.0006, y - tp) * ss(-.0008, .0006, y - bt) * ss(lw, lw - .002, x) * (z > .05); seam = np.exp(-((y - LIP[0]) / .0009) ** 2) * (x < lw); c.paint(k * a, col); c.paint(k * seam * .55, (.45, .35, .35), mul=True); c.paint(k * gloss * np.exp(-((y - LIP[0] + .0042) / .0014) ** 2) * ss(.012, .003, x), (1, .9, .88))
    def liner(a=.95, wing=.008, th=1., col=(.035, .03, .035), low=.6):
        d = abs(ey - up) / (.0011 * th * (1 + .5 * np.clip(ex / L, -.4, 1))); k = ss(1.25, .7, d) * (abs(ex) < L); k = np.maximum(k, low * ss(1.25, .6, abs(ey - lo) / (.0008 * th)) * (abs(ex) < L))
        if wing: t = (ex - L * .82) / wing; w = ss(1.3, .7, abs(ey - .0012 - t * wing * .48) / (.0013 * th * np.clip(1.15 - t, .05, 1.2))) * (t > 0) * (t < 1.1); k = np.maximum(k, w)
        c.paint(k * a, col)
    def shade(col, a, hi=.0125, lo_=.0, out=.0, mul=False): h_ = np.clip((ey - up * .7) / hi, 0, 1); k = (1 - ss(.25, 1, h_)) * (ey > up * .6) * ss(L + .006 + out, L * .55 + out * .6, abs(ex - out * .5)); k = np.maximum(k, lo_ * (1 - ss(.1, 1, np.clip((lo * .7 - ey) / .008, 0, 1))) * (ey < 0) * ss(L + .004, L * .5, abs(ex))); c.paint(k * a * skin * (1 - .12 * gr), col, mul=mul)
    def blush(col, a): c.paint(a * np.exp(-((x - .043) / .015) ** 2 - ((y - E_[1] + .030 - (x - .043) * .5) / .0095) ** 2), col)
    if name == 'rose': blush((.86, .40, .38), .34); shade((.80, .52, .48), .45); liner(.55, 0, .8, (.16, .09, .07), .25); lips((.80, .34, .38), .72, .30)
    if name == 'crimson': blush((.75, .32, .30), .20); shade((.42, .24, .20), .45, .010); liner(.95, .008, 1.1); lips((.60, .030, .055), .93, .28)
    if name == 'kohl': shade((.10, .08, .08), .55, .007, .6); liner(1, .0125, 1.7, low=.95); lips((.58, .30, .27), .55)
    if name == 'smoke': shade((.10, .09, .115), .90, .0155, .85, .004); liner(.95, .005, 1.3, low=.9); lips((.50, .25, .27), .62); blush((.60, .36, .34), .22)
    if name == 'gilded': shade((.86, .62, .22), .88, .0145, .45, .003); liner(.95, .010, 1.2, (.09, .05, .03)); lips((.80, .54, .22), .80, .45); k = (np.exp(-((x - .046) / .010) ** 2 - ((y - E_[1] + .019) / .0035) ** 2)); c.paint(k * np.clip(.55 + .5 * gr, 0, 1) * .6, (.95, .76, .36))
    if name == 'woad':
        k = 0; ln = lambda d, w: ss(1.25, .75, d / w); blue = (.07, .17, .42)
        for q, yy in enumerate((-.021, -.0275, -.034)): k = np.maximum(k, ln(abs(y - E_[1] - yy - (x - .030) * .30), .0014) * ss(.021 + q * .003, .023 + q * .003, x) * ss(.062 - q * .004, .058 - q * .004, x))
        k = np.maximum(k, ln(abs(np.hypot(sx, (y - E_[1] - .046) * 1.) - .0075), .0012) * (z > .05)); k = np.maximum(k, ln(np.hypot(sx, y - E_[1] - .046), .0026)); k = np.maximum(k, ln(abs(sx), .0012) * ss(E_[1] + .018, E_[1] + .020, y) * ss(E_[1] + .038, E_[1] + .036, y)); k = np.maximum(k, ln(abs(sx), .0016) * ss(LIP[0] - .008, LIP[0] - .010, y) * (y > LIP[0] - .040) * (z > .05))
        for s_ in range(3): k = np.maximum(k, ln(np.hypot(x - .016 - .009 * s_, y - E_[1] - .0335 + .0022 * s_ ** 1.5), .0017))
        c.paint(k * np.clip(.86 + .16 * gr, 0, 1), blue); liner(.8, .006, 1., (.05, .08, .16))
    if name == 'warpaint':
        band_ = ss(-.0160, -.0140, ey + .0008 * np.sin(sx * 170) + .0003 * gr) * ss(.0102, .0082, ey - .0009 * np.sin(sx * 130 + 1)) * ss(.0625, .0585, x + .0015 * np.sin(y * 1500)) * (z > .0); k = band_
        for q, xx in enumerate((.020, .030, .040)): k = np.maximum(k, ss(.0030, .0021, abs(x - xx - .0006 * np.sin(y * 210 + q * 2 + np.sign(sx))) * (1 + 18 * np.clip(E_[1] - .03 - y, 0, 1))) * (ey < -.008) * ss(-.050 + q * .007, -.043 + q * .007, ey))
        c.paint(k * skin * np.clip(.90 + .10 * gr, 0, 1), (.045, .040, .045)); lips((.10, .07, .08), .75)
E_ = (.0295, 1.5795, .0052, .0042); LIP = (1.5155,)
def out(path, h, c, M):
    g = Glb(); b = h.g.j; g.j['nodes'] = [dict(n) for n in b['nodes']]; g.j['scenes'] = b['scenes']; g.j['scene'] = b.get('scene', 0); sk = dict(b['skins'][0]); g.j['skins'] = [sk]; sk['inverseBindMatrices'] = g.add(h.g.get(sk['inverseBindMatrices']), 'MAT4', None)
    A = b['meshes'][0]['primitives'][0]['attributes']; w = weld(c.v); nn = np.zeros((w.max() + 1, 3)); np.add.at(nn, w, c.n); nn = nz(nn)[w]; J = h.g.get(A['JOINTS_0'])[c.at].astype('u1'); W = h.g.get(A['WEIGHTS_0'])[c.at].astype(float); W = W / W.sum(1, keepdims=True)
    def prim(V, N, U, T, J, W, mat): return {'attributes': {'POSITION': g.add(V.astype('f4'), 'VEC3'), 'NORMAL': g.add(N.astype('f4'), 'VEC3'), 'TEXCOORD_0': g.add(U.astype('f4'), 'VEC2'), 'JOINTS_0': g.add(J, 'VEC4'), 'WEIGHTS_0': g.add(W.astype('f4'), 'VEC4')}, 'indices': g.add(T.astype('u2').reshape(-1), 'SCALAR', 34963), 'material': mat, 'mode': 4}
    P = [prim(c.v + nn * .0005, c.n, c.U, c.T, J, W, 0)]; mats = ['Face']; nt = len(c.T)
    for m_, nm in zip(M or (), ('Beard', 'Hair')):
        if m_.V: V, N, U, T, _ = m_.get(); hd = [b['nodes'][q]['name'] for q in b['skins'][0]['joints']].index('mixamorig:Head'); J = np.zeros((len(V), 4), 'u1'); J[:, 0] = hd; W = np.zeros((len(V), 4)); W[:, 0] = 255; P.append(prim(V, N, U, T, J, W / 255., len(mats))); mats.append(nm); nt += len(T)
    g.j['materials'] = [{'name': m, 'doubleSided': True, 'pbrMetallicRoughness': {'metallicFactor': 0, 'roughnessFactor': .75}} for m in mats]; g.j['materials'][0]['pbrMetallicRoughness']['baseColorTexture'] = {'index': g.texture(c.im, 'face', 90)}; g.j['meshes'] = [{'name': 'Mesh_0', 'primitives': P}]; g.save(path); return nt, os.path.getsize(path), len(mats) > 1
def block(mdl, mat, tex, mask, flags, num=0):
    f = 'fte_basefactor 1 1 1 1\n\tfte_specularfactor 1 0.75 0 1\n\tfte_fullbrightfactor 0 0 0 1'; m = f'\t{{\n\t\tmap $clamp:$nosrgb:{mask}\n\t}}\n' if mask else ''
    return f'{mdl}/{num}/{mat}\n{{\n\tcull disable\n' + (f'\tdiffusemap {tex}\n' if tex else '') + f'\tprogram tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT{flags}\n\t{{\n\t\tmap $diffuse\n\t}}\n{m}\t{f}\n\tbemode rtlight\n\t{{\n\t\tprogram tremor_body_rtlight#ORM#BODYTINT{flags}\n\t\t{{\n\t\t\tmap $diffuse\n\t\t\tblendfunc add\n\t\t}}\n' + m.replace('\n\t', '\n\t\t').replace('\t{', '\t\t{', 1).rstrip('\t') + '\t\t' + f.replace('\n\t', '\n\t\t') + '\n\t}\n}\n'
def main():
    d, om, ot = sys.argv[1:4]; only = sys.argv[4].split(',') if len(sys.argv) > 4 else None; S = ['// Beards and make-up (written by dev/tools/hair/face.py): a patch of the face in the body\'s own shader, see tremor_body.shader, and locks as in tremor_hair.shader.', '']
    for sex, names in (('m', HIM), ('f', HER)):
        h = Head(sex, d); c = Canvas(h, sex); hc = np.asarray(Image.open(f'{DATA}/textures/tremor_hair_m.png').convert('RGBA')).reshape(-1, 4); hc = hc[hc[:, 3] > 128][:, :3].mean(0) / 255
        if sex == 'm': Image.fromarray(beardtex(hc * 255)).save(f'{ot}/tremor_beard_m.png', optimize=True)
        for n in names:
            t = f'textures/tremor_face_{n}_{sex}'; S.append(block(f'models/face_{n}_{sex}.glb', 'Face', None, t + '_mask', '#FEMALE' if sex == 'f' else ''))
            if sex == 'm' and n != 'stubble': S.append(block(f'models/face_{n}_{sex}.glb', 'Beard', 'textures/tremor_beard_m', None, '#HAIRONLY', 1))
            if n == 'braided': S.append(block(f'models/face_{n}_{sex}.glb', 'Hair', 'textures/tremor_hair_m', None, '#HAIRONLY', 2))
            if only and n not in only: continue
            M = beard(n, h, c, hc) if sex == 'm' else makeup(n, c); c.save(n, ot); print(sex, n, out(f'{om}/face_{n}_{sex}.glb', h, c, M))
    open(os.path.join(DATA, 'scripts', 'tremor_face.shader'), 'w', newline='\n').write('\n'.join(S))
if __name__ == '__main__': main()
