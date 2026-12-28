#!/usr/bin/env python3
"""Vharaxis the Cinderwing: a dragon, thirty metres from nose to tail and as wide on the wing.  python3 dragon.py <models dir> [preview.png]"""
from giantkit import *
R_ = np.random.RandomState(4); C = Clay(); G = Rig()
# ---- bones
G.bone('Root', None, (0, 0, 0)); G.bone('Body', 'Root', (0, 5.6, -.6)); G.bone('Hips', 'Body', (0, 5.6, -2.2)); G.bone('Chest', 'Body', (0, 5.9, .8))
NP = [(0, 6.6, 3.7), (0, 7.8, 5.0), (0, 9.2, 5.8), (0, 10.5, 6.3), (0, 11.5, 7.1), (0, 11.85, 8.3)]; NK = ['N1', 'N2', 'N3', 'N4', 'N5']
for k, b in enumerate(NK): G.bone(b, NK[k - 1] if k else 'Chest', NP[k])
G.bone('Head', 'N5', NP[5]); G.bone('Jaw', 'Head', (0, 11.45, 9.0))
TP = [(0, 5.3, -4.6), (0, 4.8, -6.4), (0, 4.1, -8.2), (0, 3.3, -10.), (0, 2.5, -11.8), (0, 1.8, -13.6), (0, 1.25, -15.3), (0, .95, -16.9), (0, .8, -18.6)]; TL = [f'T{k + 1}' for k in range(8)]
for k, b in enumerate(TL): G.bone(b, TL[k - 1] if k else 'Hips', TP[k])
G.pair('FArm', 'Chest', (1.75, 5.5, 2.5)); G.pair('FFore', 'FArm.L', (2.35, 3.3, 1.3)); G.pair('FFoot', 'FFore.L', (2.35, .95, 2.3))
G.pair('HLeg', 'Hips', (1.55, 5.2, -3.2)); G.pair('HShin', 'HLeg.L', (2.35, 3.2, -1.5)); G.pair('HAnk', 'HShin.L', (2.3, 1.9, -4.0)); G.pair('HFoot', 'HAnk.L', (2.35, .7, -3.2))
SH, EL, WR = (1.35, 7.5, 1.7), (4.9, 9.6, -.4), (9.2, 10.7, 1.8)
G.pair('WArm', 'Chest', SH); G.pair('WFore', 'WArm.L', EL); FT = [((13.6, 10.9, 2.4), (18.6, 9.6, 1.0)), ((13.2, 10.2, -1.2), (16.8, 7.9, -4.4)), ((11.8, 9.7, -2.9), (13.6, 7.0, -7.4)), ((9.7, 9.4, -3.0), (9.6, 6.7, -8.0))]
for k, (m, t) in enumerate(FT): G.pair(f'F{k + 1}a', 'WFore.L', WR); G.pair(f'F{k + 1}b', f'F{k + 1}a.L', m)
# ---- body
C.ell((0, 5.75, 1.9), (1.95, 2.1, 2.5), 'Chest', .9); C.ell((0, 5.35, -.7), (1.65, 1.7, 2.6), 'Body', 1.0); C.ell((0, 5.35, -3.0), (1.7, 1.65, 2.2), 'Hips', .9); C.ell((0, 4.6, 2.3), (1.35, 1.2, 1.9), 'Chest', .7)
RN = [1.5, 1.2, 1.02, .9, .8, .72]
for k in range(5): C.cap(NP[k], NP[k + 1], RN[k], RN[k + 1], NK[k], .55)
RT = [1.45, 1.22, 1.0, .8, .62, .46, .33, .22, .1]
for k in range(8): C.cap(TP[k], TP[k + 1], RT[k], RT[k + 1], TL[k], .5)
C.ell((0, 11.95, 8.95), (.98, .78, 1.15), 'Head', .4); C.cap((0, 11.85, 9.6), (0, 11.55, 11.55), .66, .46, 'Head', .4); C.ell((0, 11.62, 11.75), (.5, .38, .42), 'Head', .25); CJ = Clay()
i = len(C.P)
C.cap((.62, 12.38, 9.7), (.72, 12.62, 8.6), .22, .26, 'Head', .22); C.ell((.8, 11.65, 8.9), (.45, .5, .7), 'Head', .35); C.ell((.27, 11.85, 11.85), (.17, .15, .2), 'Head', .12); C.ell((.66, 12.12, 9.85), (.24, .17, .26), 'Head', .1, cut=True)
C.ell((1.45, 5.7, 2.5), (1.05, 1.5, 1.25), 'FArm.L', .7); C.cap((1.8, 5.3, 2.4), (2.35, 3.4, 1.3), .98, .62, 'FArm.L', .5); C.cap((2.35, 3.3, 1.3), (2.35, 1.1, 2.25), .66, .42, 'FFore.L', .35); C.ell((2.38, 2.7, 1.5), (.62, .85, .6), 'FFore.L', .4); C.ell((2.35, .7, 2.5), (.72, .5, .75), 'FFoot.L', .35)
C.ell((1.55, 5.3, -3.0), (1.25, 1.7, 1.6), 'HLeg.L', .8); C.cap((1.7, 5.0, -3.0), (2.35, 3.3, -1.6), 1.25, .8, 'HLeg.L', .5); C.cap((2.35, 3.2, -1.5), (2.3, 1.95, -3.9), .82, .48, 'HShin.L', .4); C.cap((2.3, 1.9, -4.0), (2.35, .75, -3.2), .46, .42, 'HAnk.L', .3); C.ell((2.35, .6, -2.75), (.72, .48, .85), 'HFoot.L', .35)
for f, z0, zt in (('FFoot.L', 2.7, 3.75), ('HFoot.L', -2.4, -1.35)):
    for k, x in enumerate((-.62, 0, .62)): C.cap((2.35 + x * .6, .6, z0), (2.35 + x * 1.25, .32, zt - abs(x) * .35), .33, .24, f, .18)
C.cap((1.0, 7.1, 1.6), SH, .95, .7, 'Chest', .6); C.cap(SH, EL, .72, .46, 'WArm.L', .4); C.ell((2.6, 8.35, .9), (.85, .8, .8), 'WArm.L', .5); C.cap(EL, WR, .46, .34, 'WFore.L', .3)
C.mirror(i)
def bump(X): a, b, _ = cells3(X, 1.55, 2); return np.clip((b - a) * .35, 0, .09) + (n3(X, 1.2, 1, 3) - .5) * .10
v, f, n = C.mesh(.13, 13000, bump); names, w = C.weights(v, .45); G.skin(v, f, names, w, 'skin', n)
for x in (-1, 1): CJ.cap((x * .5, 11.28, 8.75), (x * .30, 10.86, 11.1), .30, .20, 'Jaw', .25)      # the lower jaw is a piece of its own, or it could not open
CJ.cap((0, 10.98, 8.9), (0, 10.84, 11.25), .42, .27, 'Jaw', .3); CJ.ell((0, 11.62, 10.), (.36, .55, 1.45), 'Jaw', .15, cut=True)
v, f, n = CJ.mesh(.075, 900, lambda X: bump(X) * .5); G.skin(v, f, ['Jaw'], np.ones((len(v), 1)), 'skin', n)
G.put(curve([(0, 11.1, 9.1), (0, 11.2, 9.9), (0, 11.12, 10.6), (0, 11.08, 11.1)], [.2, .2, .16, .03], 6, .5), 'Jaw', 'tongue', smooth=True)
# ---- wings: finger bones and the skin between them. Weights run from one finger over to the next
i0 = len(G.parts)
for k, (m, t) in enumerate(FT):
    G.put(curve([WR, (np.array(WR) + m) / 2 + [0, .12, 0], m], [.3 - .03 * k, .2, .19], 6), f'F{k + 1}a.L', 'finger', True, True); G.put(curve([m, (np.array(m) + t) / 2, t], [.19, .13, .03], 6), f'F{k + 1}b.L', 'finger', True, True)
G.put(curve([(9.2, 10.7, 1.8), (9.5, 11.5, 2.5), (9.5, 11.7, 3.3)], [.26, .17, .02], 6), 'WFore.L', 'claw', True)
def edge(k): m, t = FT[k]; return [(WR, f'WFore.L'), (np.array(m), f'F{k + 1}a.L'), (np.array(t), f'F{k + 1}b.L')]
def along(P, u):
    """point and bone weights at u along a line of three places"""
    q = u * 2; a = min(int(q), 1); r = q - a; X = np.array(P[a][0]) * (1 - r) + np.array(P[a + 1][0]) * r; W = {}
    b0 = P[1][1] if a == 0 else P[2][1]; blend = np.clip((r - .75) / .25, 0, 1) * .5 if a == 0 else np.clip(1 - r / .25, 0, 1) * .5; b1 = P[2][1] if a == 0 else P[1][1]
    W[b0] = 1 - blend; W[b1] = W.get(b1, 0) + blend; return X, W
def panel(A, B, nu, nv, sag, scal, part='wing'):
    P = np.zeros((nu, nv, 3)); L = {}
    for i in range(nu):
        for k in range(nv):
            u, s = i / (nu - 1), k / (nv - 1); X1, W1 = along(A, u); X2, W2 = along(B, u); e = 4 * s * (1 - s); X = X1 * (1 - s) + X2 * s; pull = scal * e * u ** 2.2; back = (np.array(A[0][0]) * (1 - s) + np.array(B[0][0]) * s) - X; X = X + back * pull; X[1] += sag * e * math.sin(math.pi * min(u, .8)); P[i, k] = X
            for W_, q in ((W1, 1 - s), (W2, s)):
                for b, w_ in W_.items(): L.setdefault(b, np.zeros(nu * nv))[i * nv + k] += w_ * q
    G.put(sheet(P), list(L.items()), part, True, True)
E_ = [edge(k) for k in range(4)]; HP = np.array((1.35, 6.35, -4.3))
for k in range(3): panel(E_[k], E_[k + 1], 9, 6, -.5, (.20, .22, .24)[k])
inner = [(EL, 'WArm.L'), ((np.array(EL) + HP) / 2 + [.5, -.35, -.9], 'WArm.L'), (HP + [1.6, -.3, -1.3], 'Body')]; body_ = [(np.array(SH) + [-.3, 0, -.2], 'Chest'), (np.array([1.3, 6.95, -1.2]), 'Body'), (HP, 'Hips')]
panel(E_[3], inner, 9, 7, -.35, .16); panel(inner, body_, 7, 5, -.2, .05)
panel([(WR, 'WFore.L'), ((np.array(WR) + EL) / 2, 'WFore.L'), (np.array(EL), 'WArm.L')], [(np.array(WR), 'WFore.L'), ((np.array(WR) + SH) / 2 + [0, -.3, .5], 'WFore.L'), (np.array(SH) + [0, -.1, .4], 'WArm.L')], 6, 4, -.1, 0)
# ---- horns, teeth, claws, the comb along the back
hd = lambda *P, r=.3, part='horn', b='Head', m=True, s=7: G.put(curve(P, [r * (1 - q) + .02 for q in np.linspace(0, 1, len(P))], s), b, part, m, True)
hd((.55, 12.45, 8.6), (.95, 13.15, 7.7), (1.3, 13.6, 6.5), (1.35, 13.65, 5.3), (1.15, 14.0, 4.3), r=.36); hd((.85, 12.0, 8.4), (1.45, 12.2, 7.6), (1.75, 12.1, 6.7), r=.24); hd((.8, 11.45, 8.5), (1.3, 11.3, 7.8), (1.5, 11.05, 7.2), r=.19); hd((.5, 11.05, 9.0), (.72, 10.75, 8.4), (.75, 10.4, 8.0), r=.16, b='Jaw'); hd((0, 12.1, 11.6), (0, 12.6, 11.65), (0, 12.95, 11.35), r=.17, m=False); hd((.68, 12.55, 9.55), (.85, 12.95, 9.2), (.9, 13.15, 8.8), r=.13); hd((0, 10.75, 11.2), (0, 10.3, 11.2), (0, 9.95, 10.9), r=.14, b='Jaw', m=False)
for k in range(7): z = 9.75 + .32 * k; x = .52 - .012 * k * k * .8; G.put(prism((x, 11.42 - .03 * k, z), (.05, -1, .08), .30 + .22 * (k in (4, 5)), .075, .05, 4, .6), 'Head', 'tooth', True); G.put(prism((x * .82, 11.16 - .03 * k, z - .1), (.02, 1, .05), .24 + .16 * (k == 5), .065, .045, 4, .6), 'Jaw', 'tooth', True)
G.put((ico(2)[0] * [.17, .16, .2] + [.62, 12.12, 9.85], ico(2)[1]), 'Head', 'eye', True, True)
for f, zt, z0 in (('FFoot.L', 3.75, 0), ('HFoot.L', -1.35, 0)):
    for x in (-.62, 0, .62): a = np.array([2.35 + x * 1.25, .36, zt - abs(x) * .35]); G.put(curve([a, a + [x * .1, .12, .4], a + [x * .15, -.3, .78]], [.22, .17, .02], 6), f, 'claw', True, True)
    a = np.array([2.05, .55, (2.1 if zt > 0 else -3.5)]); G.put(curve([a, a + [-.35, .05, -.35], a + [-.5, -.35, -.55]], [.18, .13, .02], 6), f, 'claw', True, True)
line = [(NP[k], NK[min(k, 4)], RN[k]) for k in range(5, -1, -1)] + [((0, 5.9, 2.2), 'Chest', 1.9), ((0, 5.6, .4), 'Body', 1.75), ((0, 5.45, -1.4), 'Body', 1.68), ((0, 5.35, -3.2), 'Hips', 1.62)] + [(TP[k], TL[min(k, 7)], RT[k]) for k in range(0, 8)]
LP = np.array([q[0] for q in line], float); LR = np.array([q[2] for q in line]); d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(LP, axis=0), axis=1))]; pos = np.arange(.7, d[-1] - .6, .82)
for s_ in pos:
    P = np.array([np.interp(s_, d, LP[:, k]) for k in range(3)]); Q = np.array([np.interp(s_ + .1, d, LP[:, k]) for k in range(3)]); T = unit(Q - P); up = unit(np.cross(T, [1, 0, 0])); up = up if up[1] > 0 or up[2] < 0 else -up; r = np.interp(s_, d, LR); j = int(np.argmin(np.linalg.norm(LP - P, axis=1))); big = .55 + .75 * math.exp(-((s_ - 11) / 7) ** 2); t0 = P + up * r * .86
    h = np.linalg.norm(LP - P, axis=1); b = line[j][1]
    if s_ > d[len(NP) + 3]: b = TL[int(np.clip(np.searchsorted([-q[2] for q in TP], -P[2]) - 1, 0, 7))]
    elif s_ < d[5]: b = NK[int(np.clip(5 - np.searchsorted(d[:6], s_), 0, 4))]
    lean = up * .8 + T * .62; G.put(curve([t0, t0 + lean * big * .55, t0 + (lean + T * .25) * big * 1.05], [.24 * big + .05, .17 * big + .03, .015], 4, .5), b, 'horn')
for sx in (-1, 1):
    for k, (z, l) in enumerate(((-16.6, 1.0), (-17.4, 1.25), (-18.2, 1.1))): G.put(curve([(0, .95, z), (sx * l * .5, 1.05, z - .25), (sx * l, 1.0, z - .85)], [.2, .14, .02], 5), 'T8', 'horn', False, True)
# ---- paint
c8 = lambda *q: np.array(q) / 255.
SP = LP
def under(X): return np.clip((-(X[:, 1] - np.interp(-X[:, 2], [-12, -8.4, -6.4, -4, 0, 5, 19], [11.4, 11.4, 9.3, 6.0, 5.3, 5.1, .9]))) * .9, 0, 1)
def paint(part, X, N):
    n1 = n3(X, .8, 1); n2 = n3(X, 3.6, 2, 3); d = n1 * .6 + n2 * .4; up = N[:, 1]
    if part == 'skin':
        o = ao(C, X, N, (.25, .55, 1.)); a, b, idc = cells3(X, 2.6, 2); rim = np.clip((b - a) * 4.5, 0, 1); a2, b2, _ = cells3(X, 1.05, 6); big = np.clip((b2 - a2) * 5, 0, 1)
        t = np.clip((d - .3) * 1.9 + (idc - .5) * .25, 0, 1); col = ramp(t, [(0, c8(30, 14, 14)), (.5, c8(82, 26, 20)), (1, c8(140, 52, 30))]); fwd = np.where(X[:, 1] > 6.9, N[:, 2] * .8 - N[:, 1] * .5, -N[:, 1]); bel = np.clip((fwd - .35) * 3, 0, 1) * (np.abs(X[:, 0]) < 1.5)
        s_ = np.where(X[:, 1] > 6.9, X[:, 1] * 1.6, X[:, 2] * 1.5); band = np.abs((s_ % 1) - .5) * 2; pl = ramp(np.clip(band * .8 + n2 * .5 - .1, 0, 1), [(0, c8(74, 34, 18)), (.5, c8(168, 98, 50)), (1, c8(214, 150, 86))]); col = col * (.55 + .45 * rim)[:, None] * (.8 + .2 * big)[:, None]; col = col * (1 - bel[:, None]) + pl * bel[:, None]
        dark = np.clip(1 - X[:, 1] / 1.6, 0, 1) * .5 + np.clip((X[:, 2] - 11.) / 1., 0, 1) * .35 * (X[:, 1] > 9); col = col * (1 - dark)[:, None]; col = col * (1 + .25 * np.clip(up, 0, 1))[:, None]
        mo = mouth(X, N); col = col * (1 - mo)[:, None] + c8(120, 34, 26) * mo[:, None]; o = np.maximum(o, .8 * mo)
        return col * (.40 + .66 * o)[:, None] * (1 - .8 * glowmask(X, N))[:, None]
    if part == 'wing':
        ax = np.abs(X[:, 0]); u = np.clip((ax - 1.5) / 16, 0, 1); q = np.clip(n1 * .8 + .35 * n2 - .1, 0, 1); col = ramp(np.clip(q * .7 + .28 * u, 0, 1), [(0, c8(64, 16, 12)), (.5, c8(150, 44, 20)), (1, c8(224, 112, 44))]); vein = np.clip(1 - np.abs(n3(X, .55, 9, 3) - .5) * 26, 0, 1); a, b, _ = cells3(X * [1, .4, 1], .6, 8); vein = np.maximum(vein * .7, np.clip(1 - (b - a) * 9, 0, 1) * .8); return col * (1 - .5 * vein)[:, None] * (.85 + .2 * n2)[:, None]
    if part == 'eye': q = np.abs(X[:, 2] - 9.95); return np.where((q < .035)[:, None], c8(20, 6, 0), c8(255, 170, 40))
    lo, md, hi = dict(finger=((26, 12, 12), (70, 24, 20), (118, 48, 32)), horn=((30, 24, 22), (92, 78, 64), (190, 170, 140)), tongue=((110, 24, 24), (170, 50, 44), (214, 100, 80)), claw=((20, 18, 18), (52, 46, 42), (120, 106, 92)), tooth=((120, 100, 70), (206, 190, 154), (240, 230, 204)))[part]; s = d
    if part == 'horn': s = np.clip(n3(X * [1, 1, 1], 2.4, 5, 3) * .9 + .12 * np.sin(X[:, 2] * 14 + X[:, 1] * 9), 0, 1)
    return ramp(np.clip(s, 0, 1), [(0, c8(*lo)), (.5, c8(*md)), (1, c8(*hi))]) * (.8 + .25 * np.clip(up, -1, 1))[:, None]
def mouth(X, N): return (X[:, 2] > 8.6) * (X[:, 2] < 11.6) * (np.abs(X[:, 0]) < .5) * np.where(N[:, 1] < 0, (X[:, 1] > 10.98) * np.clip((-N[:, 1] - .35) * 3, 0, 1) * (X[:, 1] < 11.45), np.clip((N[:, 1] - .25) * 3, 0, 1) * (X[:, 1] < 11.2)) * (X[:, 1] > 10.8)
def glowmask(X, N):
    m = np.abs(n3(X, .75, 21, 3) - .5); cr = np.clip(1 - m * 30, 0, 1); front = np.clip((N[:, 2] * .7 - N[:, 1] * .6 - .15) * 2, 0, 1) * np.where(X[:, 1] > 6.9, np.clip((9.5 - X[:, 1]) / 2.6, 0, 1), np.clip((X[:, 2] + 1.0) / 2.6, 0, 1)) * (np.abs(X[:, 0]) < 2.1) * (X[:, 1] > 3.2)
    return cr * front
def glow(part, X, N):
    if part == 'skin': k = glowmask(X, N); throat = mouth(X, N) * np.clip((11.4 - X[:, 2]) / 1.6, 0, 1); return np.clip(k + throat, 0, 1)[:, None] * c8(255, 96, 18)
    if part == 'eye': return paint(part, X, N) * .9
    if part == 'wing': return paint(part, X, N) * .10
    return np.zeros((len(X), 3))

# ---- poses
S = lambda t, k=1, o=0: math.sin(2 * math.pi * (t * k + o))
def aim(p, b, rest, d, restup, up):
    F = lambda a, u: (lambda a, u: np.stack([a, u, np.cross(a, u)], 1))(unit(a), unit(np.asarray(u) - unit(a) * (np.asarray(u) @ unit(a)))); par = G.B[G.ix[b]][1]; Rp, _ = p.world(par); p.L[b] = Rp.T @ F(d, up) @ F(rest, restup).T
def chain(p, bones, pts, D, B=None, end=None):
    """points every bone of a neck or tail along (pitch up, yaw left) in degrees, B: turn of the body it hangs on"""
    B = np.eye(3) if B is None else B
    for b, q, r, (pi_, ya) in zip(bones, pts, pts[1:], D): d = B @ (rot(y=ya) @ rot(x=-pi_) @ np.array([0, 0, 1.])); aim(p, b, np.array(r) - q, d, (1, 0, 0), B @ (rot(y=ya) @ np.array([1., 0, 0])))
    if end is not None: Rp, _ = p.world(bones[-1]); p.L[end[0]] = Rp.T @ B @ rot(y=end[2]) @ rot(x=-end[1])
NREST = [(math.degrees(math.atan2(b[1] - a[1], b[2] - a[2])), 0) for a, b in zip(NP, NP[1:])]; TREST = [(180 - math.degrees(math.atan2(b[1] - a[1], -(b[2] - a[2]))), 0) for a, b in zip(TP, TP[1:])]
mixl = lambda A, B, q: [tuple(np.array(a, float) * (1 - q) + np.array(b, float) * q) for a, b in zip(A, B)]
FOLD = dict(arm=(.34, .74, -.62), fore=(.16, -.50, .85), f=[(.14, -.20, -.97), (.10, -.32, -.94), (.05, -.45, -.89), (.0, -.58, -.81)])
def wing(p, side, fold, a0=0, a1=None, a2=None, sweep=0, B=None, spread=1.):
    """fold 0 spread .. 1 shut; a0..a2 the beat in degrees for the arm, the forearm and the fingers"""
    s = 1 if side == 'L' else -1; m = np.array([s, 1, 1.]); B = np.eye(3) if B is None else B; a1 = a0 if a1 is None else a1; a2 = a1 if a2 is None else a2
    def go(b, ra, rb, fd, ang, up0=(0, 1, .15)):
        r = (np.array(rb) - ra); d = rot(y=-sweep) @ rot(z=ang) @ unit(r); u = rot(z=ang) @ np.array([0, 1., 0]); q = ease(fold); d = unit(unit(d) * (1 - q) + unit(fd) * q); u = unit(u * (1 - q) + np.array([.95, .25, .1]) * q); aim(p, b + '.' + side, r * m, B @ (d * m), np.array([0, 1., 0]), B @ (u * m))
    go('WArm', SH, EL, FOLD['arm'], a0); go('WFore', EL, WR, FOLD['fore'], a1)
    for k, (md, tp) in enumerate(FT): go(f'F{k + 1}a', WR, md, FOLD['f'][k], a2); go(f'F{k + 1}b', md, tp, np.array(FOLD['f'][k]) + [-.02, -.10, 0], a2 * 1.25)
FF, HF = np.array([2.35, .95, 2.3]), np.array([2.35, .7, -3.2])
def legs(p, ff=((0, 0, 0), (0, 0, 0)), hf=((0, 0, 0), (0, 0, 0)), fa=(0, 0), ha=(0, 0), toe=None):
    for k, s in enumerate('LR'):
        m = np.array([1 if s == 'L' else -1, 1, 1.]); p.ik(f'FArm.{s}', f'FFore.{s}', f'FFoot.{s}', FF * m + ff[k], np.array([.45, .1, -1]) * m, rot(x=fa[k])); an = (np.array(G.pos('HAnk.L')) - HF); t = HF * m + hf[k]; R = rot(x=ha[k]); p.ik(f'HLeg.{s}', f'HShin.{s}', f'HAnk.{s}', t + R @ (an * m), np.array([.4, .1, 1]) * m, R); 
        if toe is not None: p.rot(f'HFoot.{s}', x=toe)
def tail(p, t, amp=8, base=TREST, B=None, k=1, lift=0): chain(p, TL, TP, [(a + lift + 2.0 * S(t, k, -.08 * i) * (i > 1), 180 * 0 + amp * (.25 + .11 * i) * S(t, k, -.09 * i)) for i, (a, y) in enumerate(base)], B)
def ground(p, t=0, body_=(0, 0, 0), br=(0, 0, 0), neck=NREST, head=(-14, 0), jaw=0, fold=1, wa=(0, 0, 0), tl=8, legsk={}, tb=TREST, tk=1, sweep=0):
    p.move('Body', *body_); p.rot('Body', *br); B = rot(*br); legs(p, **legsk); chain(p, NK, NP, neck, B, ('Head', *head)); p.rot('Jaw', x=jaw); [wing(p, s, fold, *wa, sweep=sweep, B=B) for s in 'LR']; tail(p, t, tl, tb, B if abs(br[0]) > 25 else None, tk)
yaw = lambda D, y: [(a, b + y * (i + 1) / len(D)) for i, (a, b) in enumerate(D)]
def idle(p, t):
    b = S(t); N = [(a + 2.2 * S(t, 1, -.06 * i), y) for i, (a, y) in enumerate(NREST)]; ground(p, t, (0, -.12 + .09 * b, 0), (1.2 * b * .5, 0, 0), yaw(N, 16 * S(t, 1, .1)), (-12 + 3 * S(t, 1, .3), 20 * S(t, 1, .05)), 3 + 2.5 * b, 1, tl=10)
    for s in 'LR': p.rot('WArm.' + s, z=(2.5 if s == 'L' else -2.5) * b)
CURL = [(8, 34), (-12, 66), (-24, 96), (-14, 122), (-4, 146)]
def sleep(p, t):
    b = S(t); T = [(-9 - 1.5 * (i < 2), 0 + 13 + 17 * i) for i in range(8)]; T = [(180 + 8 - 3 * i if i < 3 else 180, -15 - 17 * i) for i in range(8)]
    p.move('Body', 0, -3.25 + .07 * b, 0); p.rot('Body', x=-1 + .5 * b); legs(p, ff=((.7, -.35, 1.7), (-.7, -.35, 1.7)), hf=((1.0, -.15, 1.2), (-1.0, -.15, 1.2)), fa=(0, 0)); chain(p, NK, NP, [(4, 26), (-16, 58), (-22, 88), (-10, 112), (-3, 128)], None, ('Head', -2, 138)); p.rot('Jaw', x=1 + b); [wing(p, s, 1.) for s in 'LR']
    chain(p, TL, TP, [(168 + 2 * i if i < 4 else 178, 20 + 15 * i) for i in range(8)])
def walk(p, t):
    ST, g = 3.4, .64                                                        # one stride of 5.3 metres to a clip
    def leg(u):
        u %= 1
        if u < g: return (.5 - u / g) * ST, 0, 0
        q = (u - g) / (1 - g); return (-.5 + ease(q)) * ST, 1.15 * math.sin(math.pi * q), 30 * math.sin(math.pi * q)
    a, b, c, d = leg(t), leg(t + .5), leg(t + .22 + .5), leg(t + .22); s = S(t, 1, .05); N = [(x + 2.5 * S(t, 2, -.07 * i) - 12 * (i < 3), y) for i, (x, y) in enumerate(NREST)]
    ground(p, t, (.12 * s, -.35 + .10 * S(t, 2), 0), (1.2 * S(t, 2, .2), 3 * S(t, 1, .2), 2 * s), yaw(N, 9 * S(t, 1, .3)), (-14 + 3 * S(t, 2, .3), 4 * S(t, 1, .3)), 4, 1, tl=17, legsk=dict(ff=((0, a[1], a[0]), (0, b[1], b[0])), hf=((0, c[1], c[0]), (0, d[1], d[0])), fa=(a[2], b[2]), ha=(c[2], d[2])))
TUCK = dict(ff=((-.55, 3.1, -1.0), (.55, 3.1, -1.0)), hf=((-.6, 3.7, -2.6), (.6, 3.7, -2.6)), fa=(70, 70), ha=(62, 62))
FLYN = [(16, 0), (10, 0), (4, 0), (0, 0), (-4, 0)]; FLYT = [(180, 0)] * 8
def beat(t): return 34 * S(t, 1, .25), 30 * S(t, 1, .17) - 4, 36 * S(t, 1, .07) - 4
def tuck(y, k=1.): q = {a: b for a, b in TUCK.items()}; q['ff'] = tuple(tuple(np.array(v) + [0, y, 0]) for v in TUCK['ff']); q['hf'] = tuple(tuple(np.array(v) + [0, y, 0]) for v in TUCK['hf']); return q
def fly(p, t):                                                              # 1.9 s a beat; the body rises on the way down
    y = -.55 * S(t, 1, .12); a = beat(t); N = [(x - 5 * S(t, 1, .1 - .05 * i), q) for i, (x, q) in enumerate(FLYN)]
    p.move('Body', 0, y, 0); B = rot(x=-2 + 2 * S(t)); p.rot('Body', x=-2 + 2 * S(t)); legs(p, **tuck(y)); chain(p, NK, NP, N, None, ('Head', -3, 0)); p.rot('Jaw', x=3); [wing(p, s, .06 + .16 * max(0, S(t, 1, -.12)), *a, sweep=6) for s in 'LR']; chain(p, TL, TP, [(180 + 4 * S(t, 1, -.1 * i), 3 * S(t, .5 * 2, -.05 * i)) for i in range(8)])
def glide(p, t):                                                            # wings out, hardly a move; 4 s
    b = S(t); p.rot('Body', x=1); legs(p, **tuck(0)); chain(p, NK, NP, [(x + 2 * S(t, 1, -.06 * i), 7 * S(t, 1, .1)) for i, (x, q) in enumerate(FLYN)], None, ('Head', -8, 16 * S(t, 1, .05))); p.rot('Jaw', x=3); [wing(p, s, .02, 9 + 1.5 * b, 8 + 2 * b, 6 + 4 * S(t, 2, .2)) for s in 'LR']; chain(p, TL, TP, [(180 + 3 * S(t, 1, -.1 * i), 8 * S(t, 1, -.08 * i)) for i in range(8)])
def hoverpose(p, t, neck, head, jaw, k=1.):
    y = -.75 * S(t, 1, .12) * k; pit = -34 * k; B = rot(x=pit); p.move('Body', 0, 2.2 * k + y, 0); p.rot('Body', x=pit); L = dict(ff=((-.3, 4.6 + y, -1.2), (.3, 4.6 + y, -1.2)), hf=((.1, .9 + y, 1.0), (-.1, .9 + y, 1.0)), fa=(50, 50), ha=(48, 48)); L = {a: tuple(tuple(np.array(v) * k) for v in b) if a in ('ff', 'hf') else tuple(np.array(b) * k) for a, b in L.items()}; legs(p, **L)
    a = beat(t); [wing(p, s, (1 - k) + k * (.05 + .22 * max(0, S(t, 1, -.12))), a[0] * 1.15 * k, a[1] * 1.15 * k, a[2] * 1.15 * k, B=B, sweep=-8 * k) for s in 'LR']; chain(p, NK, NP, neck, None, ('Head', *head)); p.rot('Jaw', x=jaw); chain(p, TL, TP, mixl(TREST, [(212 + 5 * i + 3 * S(t, 1, -.08 * i), 6 * S(t, 1, -.08 * i)) for i in range(8)], k))
HN = [(62, 0), (48, 0), (24, 0), (-4, 0), (-20, 0)]
def hover(p, t): hoverpose(p, t, [(a + 3 * S(t, 1, -.08 * i), 0) for i, (a, _) in enumerate(HN)], (-34, 0), 5)
def shot(p, t):                                                             # 1.6 s = one beat in the air; the fire leaves at .52
    q = keys(t, (0, 0), (.34, 1), (.5, -1), (.7, -.8), (1, 0)); hoverpose(p, t, [(a + 26 * q * (.6 + .25 * i), 0) for i, (a, _) in enumerate(HN)], (-34 + 26 * q, 0), keys(t, (0, 5), (.34, 14), (.5, 44), (.68, 40), (1, 5)))
def takeoff(p, t):                                                          # 2.2 s: crouches, leaps
    q = keys(t, (0, 0), (.30, 0), (.72, 1), (1, 1)); c = keys(t, (0, 0), (.28, 1), (.46, 0), (1, 0)); hoverpose(p, .28 + (t - 1) * 1.2 if t > .3 else .28 - .84, mixl(NREST, HN, q), (-14 - 20 * q, 0), 5 + 18 * c, max(q, .001)); p.move('Body', 0, -1.5 * c, 0)
    if c > .01: legs(p, ff=tuple(tuple(np.array(v) * q) for v in ((-.3, 4.6, -1.2), (.3, 4.6, -1.2))), hf=tuple(tuple(np.array(v) * q) for v in ((.1, .9, 1.), (-.1, .9, 1.))), fa=(50 * q, 50 * q), ha=(48 * q, 48 * q)); [wing(p, s, 1 - c, 52 * c, 48 * c, 40 * c, B=rot(x=-34 * q)) for s in 'LR']
def land(p, t):                                                             # 1.8 s: comes down; feet on the ground at .5
    q = keys(t, (0, 1), (.5, .12), (1, 0)); hoverpose(p, t * 1.4, mixl(NREST, HN, q), (-14 - 20 * q, 0), 5 + 20 * math.sin(math.pi * min(1, t * 1.3)), max(q, .001)); c = math.sin(math.pi * np.clip((t - .42) / .4, 0, 1)); p.move('Body', 0, -1.3 * c, 0)
    if t > .5: legs(p); u = ease((t - .5) / .45); [wing(p, s, u, 30 * (1 - u), 24 * (1 - u), 16 * (1 - u)) for s in 'LR']
def bite(p, t):                                                             # 1.9 s, the jaws shut at .44
    q = keys(t, (0, 0), (.30, -1), (.44, 1), (.56, 1), (1, 0)); back = [(118, 0), (104, 0), (80, 0), (44, 0), (6, 0)]; out = [(22, 0), (-14, 0), (-34, 0), (-38, 0), (-34, 0)]; N = mixl(NREST, back, -q) if q < 0 else mixl(NREST, out, q); j = keys(t, (0, 4), (.3, 26), (.40, 38), (.44, 2), (1, 4))
    ground(p, t, (0, -.12 - .5 * max(q, 0), .9 * q), (5 * q, 0, 0), N, (-14 - 22 * max(q, 0), 0), j, 1 - .25 * keys(t, (0, 0), (.3, 1), (.6, .6), (1, 0)), (18, 16, 10), tl=8)
def tailsweep(p, t):                                                        # 2.3 s: the whole tail whips from his left to his right, .36 to .62
    q = keys(t, (0, 0), (.32, 1), (.60, -1.15), (.72, -1.1), (1, 0)); by = keys(t, (0, 0), (.32, 16), (.6, -34), (.74, -30), (1, 0)); p.move('Body', 0, -.5 * abs(q), 0); p.rot('Body', y=by, z=-5 * q); B = rot(y=by); legs(p); chain(p, NK, NP, [(a - 8 * abs(q), 40 * q * (i + 1) / 5) for i, (a, _) in enumerate(NREST)], B, ('Head', -14, 46 * q)); p.rot('Jaw', x=4 + 20 * abs(q)); w = .35 * abs(q); [wing(p, s, 1 - w, 20, 18, 10, B=B) for s in 'LR']
    lag = lambda i: keys(t - .018 * i, (0, 0), (.32, 1), (.60, -1.15), (.72, -1.1), (1, 0)); chain(p, TL, TP, [(a - 4 * abs(lag(i)) * (i < 3), -by * .2 + lag(i) * (26 + 11 * i)) for i, (a, _) in enumerate(TREST)], B)
def breath(p, t):                                                           # 3.6 s; fire from .26 to .84, the head goes from his left to his right
    u = keys(t, (0, 0), (.22, -1), (.28, 1), (.84, 1), (1, 0)); y = keys(t, (0, 0), (.22, 30), (.30, 34), (.82, -34), (1, 0)); back = [(112, 0), (100, 0), (84, 0), (52, 0), (20, 0)]; out = [(40, 0), (26, 0), (0, 0), (-22, 0), (-26, 0)]; N = mixl(NREST, back, -u) if u < 0 else mixl(NREST, out, u); s = S(t, 22) * (u > .5)
    ground(p, t, (0, -.12 - .35 * max(0, u), .45 * u), (3 * u, 0, 0), [(a + s * .6, b + y * (i + 1) / 5) for i, (a, b) in enumerate(N)], (-22 * max(0, u) - 10 + s, y * 1.1), keys(t, (0, 4), (.22, 12), (.27, 34), (.84, 33), (1, 4)), 1 - .4 * max(0, u), (24, 20, 14), tl=6)
def roar(p, t):
    u = keys(t, (0, 0), (.14, -.4), (.28, 1), (.80, 1), (1, 0)); up = [(86, 0), (74, 0), (56, 0), (34, 0), (22, 0)]; s = S(t, 10) * max(u, 0); ground(p, t, (0, -.12 + .25 * u, -.3 * u), (-7 * u, 0, 0), [(a + s, 4 * S(t, 5) * u) for a, _ in mixl(NREST, up, max(u, 0))], (-14 + 38 * max(u, 0) + s, 0), 4 + 40 * max(u, 0), 1 - max(0, u), (34, 28, 20), tl=14, tk=2)
def stun(p, t):
    b = S(t); ground(p, t, (0, -2.4 + .12 * b, .2), (4, 0, 6), [(20 + 3 * b, 8), (0, 14), (-22, 18), (-34, 18), (-30, 14)], (-26 + 5 * b, 10 * b), 16 + 4 * b, .55, (-22, -26, -26), tl=5, legsk=dict(ff=((.6, 0, .9), (-.9, 0, .4)), hf=((.7, 0, .6), (-.7, 0, .9))))
def death(p, t):                                                            # 3.4 s
    u = keys(t, (0, 0), (.16, 1), (.34, 1), (.52, 0), (1, 0)); d = keys(t, (0, 0), (.32, 0), (.62, 1), (1, 1)); d = d * d; up = [(92, 0), (84, 0), (66, 0), (46, 0), (30, 0)]; dn = [(0, 12), (-17, 26), (-24, 38), (-26, 48), (-10, 52)]
    B = rot(x=2 * d, z=13 * d); p.move('Body', 0, .3 * u - 3.55 * d, .3 * d); p.rot('Body', x=-9 * u + 2 * d, z=13 * d); legs(p, ff=((1.3 * d, -.2 * d, 1.6 * d), (-1.6 * d, -.2 * d, .8 * d)), hf=((1.4 * d, 0, 1.0 * d), (-1.5 * d, 0, 1.6 * d))); N = mixl(mixl(NREST, up, u), dn, d); chain(p, NK, NP, N, None, ('Head', -14 + 40 * u - 0 * d, 56 * d)); p.rot('Jaw', x=4 + 36 * u + 14 * d); q = max(u, d * .75); [wing(p, s, 1 - q, 34 * u - (24 if s == 'L' else 31) * d, 28 * u - 27 * d, 20 * u - 26 * d, B=None) for s in 'LR']; chain(p, TL, TP, mixl(TREST, [(172 if i < 2 else 180, 8 * i) for i in range(8)], d))
CL = dict(Idle=(4.8, idle), Sleep=(5.4, sleep), Walk=(2.6, walk), Fly=(1.9, fly), Glide=(4., glide), Hover=(1.6, hover), Shot=(1.6, shot), TakeOff=(2.2, takeoff), Land=(1.8, land), Bite=(1.9, bite), Tail=(2.3, tailsweep), Breath=(3.6, breath), Roar=(3., roar), Stunned=(3., stun), Death=(3.4, death))
if __name__ == '__main__':
    out = sys.argv[1]
    for k, (s, fn) in CL.items(): G.clip(k, s, fn)
    g = G.save(out + '/giant_dragon.glb', paint, 1024, glow, name='giant_dragon')
    if len(sys.argv) > 2: contact(g, sys.argv[2], [(None, 0, 25, 12), (None, 0, 200, 20), ('Idle', .2, 40, 10), ('Idle', .2, 90, 6), ('Sleep', .5, 40, 25), ('Walk', .2, 75, 6), ('Fly', .0, 40, 10), ('Fly', .25, 40, 10), ('Fly', .6, 90, 6), ('Glide', .3, 30, -25), ('Hover', .2, 30, 5), ('Hover', .7, 80, 5), ('Shot', .52, 60, 5), ('TakeOff', .28, 60, 5), ('TakeOff', .6, 60, 5), ('Land', .6, 60, 5), ('Bite', .3, 70, 6), ('Bite', .44, 70, 6), ('Tail', .32, 30, 25), ('Tail', .55, 30, 25), ('Breath', .4, 60, 8), ('Roar', .5, 30, 8), ('Stunned', .5, 50, 10), ('Death', 1, 50, 18)])
