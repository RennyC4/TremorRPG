#!/usr/bin/env python3
"""Ysmere, the Veil Between: a hooded thing of starlight, fifteen metres tall, that hangs a little above the ground.  python3 spirit.py <models dir> [preview.png]
Drawn by glsl/tremor_spirit.glsl (scripts/tremor_spirit.shader): the glow picture also says how solid a place is."""
from giantkit import *
R_ = np.random.RandomState(5); C = Clay(); G = Rig(); NS = 10; SEG = 3
G.bone('Root', None, (0, 0, 0)); G.bone('Core', 'Root', (0, 8., 0)); G.bone('Chest', 'Core', (0, 10., 0)); G.bone('Neck', 'Chest', (0, 12., .05)); G.bone('Head', 'Neck', (0, 12.6, .2)); G.bone('Halo', 'Chest', (0, 13.2, -1.0)); G.bone('Orbit', 'Core', (0, 8.6, 0))
G.pair('Arm', 'Chest', (1.55, 11.2, 0)); G.pair('Fore', 'Arm.L', (2.95, 8.9, .1)); G.pair('Hand', 'Fore.L', (3.4, 6.6, 1.1)); G.pair('Fing', 'Hand.L', (3.42, 5.85, 1.42))
RAD, YS = [.95, 1.75, 2.45, 3.0], [8.1, 5.9, 3.7, 1.6]
for i in range(NS):
    a = 2 * math.pi * (i + .5) / NS
    for k in range(SEG): G.bone(f'S{i}{k}', f'S{i}{k-1}' if k else 'Core', (RAD[k] * math.sin(a), YS[k], RAD[k] * math.cos(a) - .1 * k))
VP = [(.95, 11.7, -.75), (1.5, 10.0, -2.2), (2.0, 7.8, -3.7), (2.4, 5.6, -5.0), (2.7, 3.6, -6.4)]
for k in range(4): G.pair(f'V{k}', f'V{k-1}.L' if k else 'Chest', VP[k])
# ---- body: hood, mantle, waist, sleeves
C.ell((0, 13.0, .05), (1.12, 1.35, 1.2), 'Head', .5); C.cap((0, 13.9, -.3), (0, 14.55, -1.35), .75, .12, 'Head', .5); C.cap((0, 12.2, -.1), (0, 11.4, 0), .85, 1.15, 'Neck', .5)
C.cap((0, 11.0, 0), (0, 8.7, .05), 1.32, .82, 'Chest', .6); C.cap((0, 8.7, .05), (0, 7.4, 0), .84, 1.2, 'Core', .5); C.ell((0, 12.85, 1.2), (.68, .92, .85), 'Head', .18, cut=True)
i0 = len(C.P)
C.cap((.5, 11.65, -.05), (1.75, 11.3, 0), .85, .72, 'Chest', .5); C.cap((1.55, 11.2, 0), (2.95, 8.9, .1), .74, .52, 'Arm.L', .4); C.cap((2.95, 8.9, .1), (3.36, 6.95, .95), .50, .92, 'Fore.L', .3); C.ell((3.42, 6.45, 1.22), (.7, .75, .62), 'Fore.L', .15, cut=True)
C.mirror(i0)
def bump(X): a = np.arctan2(X[:, 0], X[:, 2] + .3); return (np.sin(a * 11 + X[:, 1] * .7 + 3 * n3(X, .35, 2, 2)) * .07) * np.clip((13.2 - X[:, 1]) / 2, .15, 1) + (n3(X, 1.2, 1, 3) - .5) * .06
v, f, n = C.mesh(.105, 5200, bump); names, w = C.weights(v, .5); G.skin(v, f, names, w, 'cloth', n)
F_ = Clay(); F_.ell((0, 12.82, .52), (.52, .78, .42), 'Head', .2); F_.cap((0, 13.05, .9), (0, 12.68, 1.02), .07, .10, 'Head', .12)
for x in (-1, 1): F_.ell((x * .215, 12.93, .98), (.15, .055, .16), 'Head', .05, R=rot(z=x * -16), cut=True)
F_.cap((0, 12.35, .82), (0, 12.12, .74), .2, .1, 'Head', .2); v, f, n = F_.mesh(.05, 1500); G.skin(v, f, ['Head'], np.ones((len(v), 1)), 'mask', n)
for x in (-1, 1): G.put((ico(2)[0] * [.17, .065, .07] @ rot(z=x * -16).T + [x * .215, 12.93, .84], ico(2)[1]), 'Head', 'light', smooth=True)
# hands
D_ = Clay(); D_.cap((3.38, 6.75, 1.0), (3.42, 6.1, 1.3), .2, .26, 'Hand.L', .15)
for k, z in enumerate((-.24, -.08, .08, .24)): l = 1.25 - .12 * abs(k - 1.5); D_.cap((3.42 + .02 * k, 5.95, 1.35 + z), (3.44, 5.95 - l * .5, 1.5 + z * 1.9), .1, .085, 'Fing.L', .1); D_.cap((3.44, 5.95 - l * .5, 1.5 + z * 1.9), (3.34, 5.95 - l, 1.45 + z * 2.2), .085, .025, 'Fing.L', .05)
D_.cap((3.36, 6.3, 1.45), (3.15, 5.75, 1.95), .1, .03, 'Hand.L', .1); D_.mirror(); v, f, n = D_.mesh(.055, 1500); names, w = D_.weights(v, .12); G.skin(v, f, names, w, 'hand', n)
# ---- the robe below the waist: long tongues of cloth
for i in range(NS):
    a0 = 2 * math.pi * (i + .5) / NS; nu, nv = 13, 5; P = np.zeros((nu, nv, 3)); W = {}; long_ = 1 + .16 * ((i * 7) % 5 - 2) / 2
    for r in range(nu):
        u = r / (nu - 1); y = 8.35 - (8.35 - 1.2 * (2 - long_)) * u; rad = np.interp(8.35 - y, [0, .25, 2.45, 4.65, 6.75, 8], [.92, .95, 1.75, 2.45, 3.0, 3.2]); half = (math.pi / NS) * (1.22 - .1 * u) * (1 - max(0, (u - .45) / .55) ** 1.6)
        for k in range(nv): s = k / (nv - 1) * 2 - 1; a = a0 + s * half; rr = rad + .16 * math.cos(s * math.pi) * u * 1.4 + (.05 if i % 2 else 0); P[r, k] = (rr * math.sin(a), y, rr * math.cos(a) - .35 * u)
        q = np.clip((8.1 - y) / 2.2, 0, 3); g = np.zeros(SEG + 1)                                                                                   # 0 the body, then bone by bone
        if y > 7.9: g[0] = 1
        else: b = min(int(q), SEG - 1); e = q - b; g[b + 1] = 1; x = np.clip((e - .7) / .3, 0, 1) * .5; x2 = np.clip((.3 - e) / .3, 0, 1) * .5; g[b + 1] -= x * (b < SEG - 1) + x2; g[min(b + 2, SEG)] += x * (b < SEG - 1); g[b] += x2
        for k, wt in enumerate(g):
            if wt > 0: W.setdefault('Core' if k == 0 else f'S{i}{k-1}', np.zeros(nu * nv))[r * nv:(r + 1) * nv] = wt
    G.put(sheet(P), list(W.items()), 'robe', smooth=True)
# ---- two veils that trail behind
def veil():
    nu, nv = 15, 4; P = np.zeros((nu, nv, 3)); W = {}; T = np.linspace(0, 4, nu)
    for r, t in enumerate(T):
        c = np.array([np.interp(t, range(5), [p[k] for p in VP]) for k in range(3)]); wd = .55 + .35 * math.sin(t * .9) - .75 * max(0, (t - 2.6) / 1.4) ** 2 * .9
        for k in range(nv): s = k / (nv - 1) * 2 - 1; P[r, k] = c + np.array([s * wd, .12 * math.cos(s * 3) , .10 * s])
        b = min(int(t), 3); e = t - b; g = {b: 1.}
        if e > .7 and b < 3: x = (e - .7) / .6; g = {b: 1 - x, b + 1: x}
        elif e < .3 and b > 0: x = (.3 - e) / .6; g = {b: 1 - x, b - 1: x}
        for q, x in g.items(): W.setdefault(f'V{q}.L', np.zeros(nu * nv))[r * nv:(r + 1) * nv] = x
    return sheet(P), list(W.items())
G.put(*veil(), 'robe', True, True)
# ---- halo: a broken ring with rays behind the head, shards of a shattered moon around the waist
ring = lambda r, t, a0, a1, m, s=5: curve([(r * math.sin(q), 13.2 + r * math.cos(q), -1.0) for q in np.linspace(a0, a1, m)], [t * (.35 + .65 * math.sin(math.pi * j / (m - 1)) ** .5) + .01 for j in range(m)], s)
for k in range(3): a = k * 2 * math.pi / 3; G.put(ring(2.35, .11, a + .16, a + 1.94, 13), 'Halo', 'light', smooth=True)
for k in range(9): a = k * 2 * math.pi / 9; d = np.array([math.sin(a), math.cos(a), 0]); G.put(prism(np.array([0, 13.2, -1.]) + d * 2.62, d, 1.15 if k % 3 == 0 else .55, .1, .13, 4, .7), 'Halo', 'light')
for k in range(7):
    a = k * 2 * math.pi / 7; c = np.array([4.1 * math.sin(a), 8.6 + .9 * math.sin(a * 2 + .6), 4.1 * math.cos(a)]); d = unit([R_.uniform(-.5, .5), 1, R_.uniform(-.5, .5)]); l = R_.uniform(.7, 1.15); G.put(prism(c, d, l, .10, .27, 5, .6), 'Orbit', 'shard'); G.put(prism(c, -d, l * .7, .10, .22, 5, .7), 'Orbit', 'shard')
# ---- paint
c8 = lambda *q: np.array(q) / 255.
def stars(X):
    a, b, h = cells3(X, 1.7, 4); s = np.clip(1 - a * (7 + 9 * h), 0, 1) ** 1.5 * (h > .35); a2, _, h2 = cells3(X, 4.2, 9); return np.clip(s + .7 * np.clip(1 - a2 * 5, 0, 1) * (h2 > .55), 0, 1)
def neb(X): return np.clip((n3(X, .42, 11, 4) - .40) * 4.2, 0, 1), np.clip((n3(X, .55, 17, 4) - .46) * 4.5, 0, 1)
def paint(part, X, N):
    n1 = n3(X, .7, 1); n2 = n3(X, 3.2, 2, 3); d = np.clip((n1 * .65 + n2 * .35 - .3) * 2.2, 0, 1)
    if part in ('cloth', 'robe'):
        o = ao(C, X, N, (.2, .5, .9)) if part == 'cloth' else np.ones(len(X)); fold = .5 + .5 * np.sin(np.arctan2(X[:, 0], X[:, 2] + .3) * 22 + n1 * 7); a, b = neb(X); col = ramp(np.clip(d * .7 + fold * .3, 0, 1), [(0, c8(12, 14, 44)), (.5, c8(34, 48, 112)), (1, c8(84, 128, 196))]); col = col * (1 - .5 * a)[:, None] + c8(60, 40, 128) * .5 * a[:, None]; col = col * (1 - .45 * b)[:, None] + c8(34, 128, 148) * .45 * b[:, None]
        inside = (np.linalg.norm((X - [0, 12.85, .55]) / [.98, 1.15, .95], axis=1) < 1) if part == 'cloth' else np.zeros(len(X)); col = col * (1 - .92 * inside)[:, None]; hem = np.clip(1 - np.abs(np.linalg.norm((X - [0, 12.85, 1.2]) / [.70, .94, .87], axis=1) - 1.02) / .10, 0, 1) * (X[:, 2] > .55) if part == 'cloth' else 0 * d
        return col * (.45 + .6 * o)[:, None] + c8(150, 200, 235) * (hem * .8)[:, None]
    if part == 'mask': o = ao(F_, X, N, (.06, .14, .25)); cr = np.clip(1 - np.abs(X[:, 0] - .16 - .05 * np.sin(X[:, 1] * 13)) / .014, 0, 1) * (X[:, 1] > 12.7) * (X[:, 2] > .6); col = ramp(d, [(0, c8(170, 188, 214)), (1, c8(232, 240, 250))]) * (.35 + .7 * o)[:, None]; return col * (1 - .8 * cr)[:, None]
    if part == 'hand': return ramp(np.clip((X[:, 1] - 4.7) / 2, 0, 1), [(0, c8(190, 240, 255)), (.5, c8(96, 160, 214)), (1, c8(38, 58, 122))])
    return np.tile(c8(196, 240, 255) if part == 'light' else c8(150, 200, 246), (len(X), 1)) * (.8 + .3 * n2)[:, None]
def glow(part, X, N):
    if part == 'light': return np.tile(c8(214, 246, 255), (len(X), 1))
    if part == 'shard': return np.tile(c8(96, 170, 236), (len(X), 1)) * (.6 + .5 * np.clip(N[:, 1], 0, 1))[:, None]
    if part == 'hand': return ramp(np.clip((X[:, 1] - 4.7) / 2, 0, 1), [(0, c8(150, 230, 255)), (.5, c8(40, 90, 150)), (1, c8(6, 10, 26))])
    if part == 'mask': return np.tile(c8(120, 136, 160), (len(X), 1)) * .55
    s = stars(X); a, b = neb(X); low = np.clip((6.5 - X[:, 1]) / 5, 0, 1); return np.clip(s[:, None] * c8(220, 240, 255) + (a * .16)[:, None] * c8(120, 80, 255) + (b * .18)[:, None] * c8(60, 230, 240) + (low * .10)[:, None] * c8(80, 180, 255), 0, 1)

# ---- poses
S = lambda t, k=1, o=0: math.sin(2 * math.pi * (t * k + o))
def look(d, up=(0, 1, 0)): d = unit(d); x = unit(np.cross(up, d)); return np.stack([x, np.cross(d, x), d], 1)
def pose_(p, t, y=0, lean=0, head=(0, 0, 0), hl=None, hr=None, el=(.8, -.3, -.8), er=(-.8, -.3, -.8), fing=0, flow=0, flare=0, wave=1., turn=1, orbit=1, halo=0, squash=0, yaw_=0, tw=0, ol=(0, 0, 0), or_=(0, 0, 0)):
    """flow: cloth streams back; flare: cloth spreads; turn: sevenths (shards) and thirds (halo) a clip goes round, so that it loops"""
    p.move('Core', 0, y, 0); p.rot('Core', x=lean, y=yaw_); p.rot('Chest', x=-lean * .25, y=tw); p.rot('Neck', x=head[0] * .4, y=head[1] * .4, z=head[2] * .4); p.rot('Head', x=head[0] * .6, y=head[1] * .6, z=head[2] * .6)
    p.rot('Halo', z=120 * turn * t + halo); p.rot('Orbit', y=360 / 7 * turn * 2 * t * orbit); p.move('Orbit', 0, .35 * S(t, 1, .3), 0)
    hl = (3.4, 7.0, 1.6) if hl is None else hl; hr = (-3.4, 7.0, 1.6) if hr is None else hr; off = np.array([0, y, 0])
    p.ik('Arm.L', 'Fore.L', 'Hand.L', np.array(hl) + off, el); p.ik('Arm.R', 'Fore.R', 'Hand.R', np.array(hr) + off, er); p.rot('Hand.L', *ol); p.rot('Hand.R', *or_)
    for s in 'LR': p.rot('Fing.' + s, x=fing, z=(1 if s == 'L' else -1) * -fing * .3)
    for i in range(NS):
        a = 2 * math.pi * (i + .5) / NS; ax = np.array([math.cos(a), 0, -math.sin(a)])                                                         # turning about it swings the strip outwards
        for k in range(SEG):
            sw = flare * (.78, .42, .16)[k] + wave * (2.5 + 2.6 * k) * S(t, 1, i * .37 - .16 * k) + (2 + k) * wave * S(t, 2, i * .21 - .2 * k) * .5; side = wave * 2.2 * S(t, 1, i * .53 - .15 * k); q = rot(x=flow * (.42 + .16 * k) * (1 + .12 * S(t, 2, i * .3))); m = math.radians(-sw); c, s_ = math.cos(m), math.sin(m); K = np.array([[0, -ax[2], ax[1]], [ax[2], 0, -ax[0]], [-ax[1], ax[0], 0]]); p.L[f'S{i}{k}'] = q @ (np.eye(3) + s_ * K + (1 - c) * K @ K) @ rot(y=side)
    for s in 'LR':
        m = 1 if s == 'L' else -1
        for k in range(4): p.rot(f'V{k}.{s}', x=flow * .20 + flare * .15 + wave * (3 + 2.4 * k) * S(t, 1, -.15 * k + (.0 if m > 0 else .3)), y=m * wave * 3 * S(t, 1, .4 - .13 * k), z=m * flare * .3)
def idle(p, t): pose_(p, t, .30 * S(t), 2, (4 + 2 * S(t, 1, .2), 10 * S(t, 1, .1), 3 * S(t, 1, .4)), hl=(3.3 + .15 * S(t, 1, .2), 7.2 + .3 * S(t, 1, .1), 1.7), hr=(-3.3 - .15 * S(t, 1, .3), 7.2 + .3 * S(t, 1, .35), 1.7), fing=10 + 6 * S(t, 1, .2))
def move(p, t): pose_(p, t, .35 * S(t), 15, (-12, 6 * S(t, 1, .2), 0), hl=(2.9, 6.9 + .25 * S(t), -.6), hr=(-2.9, 6.9 + .25 * S(t, 1, .3), -.6), flow=30, fing=16, wave=1.25)
def cast(p, t):                                                             # 2.4 s, the stars leave at .54
    u = keys(t, (0, 0), (.42, 1), (.54, -1), (.7, -.8), (1, 0)); a, b = max(u, 0), max(-u, 0); pose_(p, t, .5 * a - .2 * b, 2 - 14 * a + 16 * b, (-10 * a + 6 * b, 0, 0), hl=(3.3 + .4 * a - 1.9 * b, 7.2 + 7.2 * a + 2.7 * b, 1.7 - .8 * a + 3.0 * b), hr=(-3.3 - .4 * a + 1.9 * b, 7.2 + 7.2 * a + 2.7 * b, 1.7 - .8 * a + 3.0 * b), el=(1, -.2 - .4 * a, -.5), er=(-1, -.2 - .4 * a, -.5), fing=10 - 50 * b, flare=10 * a, ol=(-90 * b, 0, 0), or_=(-90 * b, 0, 0), orbit=2)
def pulse(p, t):                                                            # 2.6 s: draws itself together, bursts at .5
    c = keys(t, (0, 0), (.42, 1), (.5, 0), (1, 0)); u = keys(t, (0, 0), (.44, 0), (.52, 1), (.7, .8), (1, 0)); pose_(p, t, -.9 * c + .9 * u, 14 * c - 12 * u, (22 * c - 18 * u, 0, 0), hl=(3.3 - 2.3 * c + 1.9 * u, 7.2 + 2.4 * c + 3.6 * u, 1.7 + .6 * c - .8 * u), hr=(-3.3 + 2.3 * c - 1.9 * u, 7.2 + 2.4 * c + 3.6 * u, 1.7 + .6 * c - .8 * u), el=(1, -.2, -.3), er=(-1, -.2, -.3), fing=30 * c - 30 * u, flare=-12 * c + 42 * u, orbit=1 + 0 * u)
def well(p, t):                                                             # 3.2 s: pulls everything in from .12 to .72, then it bursts
    c = keys(t, (0, 0), (.14, 1), (.70, 1), (.76, 0), (1, 0)); u = keys(t, (0, 0), (.70, 0), (.77, 1), (.86, .8), (1, 0)); s = S(t, 6) * c; pose_(p, t, .5 * c, 3 - 6 * c + 10 * u, (12 * c - 10 * u, 0, 0), hl=(3.3 + .8 * c + .4 * u + .1 * s, 7.2 + 2.0 * c + 1.4 * u, 1.7 + 1.3 * c + .6 * u), hr=(-3.3 - .8 * c - .4 * u - .1 * s, 7.2 + 2.0 * c + 1.4 * u, 1.7 + 1.3 * c + .6 * u), el=(1, -.3, -.4), er=(-1, -.3, -.4), fing=-22 * c, flare=-9 * c + 30 * u, ol=(-60 * c, 0, 40 * c), or_=(-60 * c, 0, -40 * c), wave=1 + .8 * c, orbit=2)
def swipe(p, t):                                                            # 2.0 s, his right hand rakes across at .42
    a = math.radians(keys(t, (0, -40), (.3, -112), (.42, 0), (.54, 70), (.7, 66), (1, -40))); r = keys(t, (0, 3.6), (.3, 4.2), (.42, 5.0), (.54, 4.6), (1, 3.6)); y = keys(t, (0, 0), (.3, -26), (.42, 4), (.54, 30), (1, 0)); d = keys(t, (0, 0), (.3, .2), (.44, 1), (.6, .9), (1, 0)); pose_(p, t, -1.4 * d, 4 + 22 * d, (-8 * d, 0, 0), tw=y, hr=(r * math.sin(a) * .95, keys(t, (0, 7.2), (.3, 10.4), (.42, 6.4), (.54, 7.4), (1, 7.2)), .6 + r * math.cos(a)), hl=(3.6, 7.6 + d, .6 - 1.4 * d), er=(-1, .2, -.5), fing=-14 * d, flow=16 * d, flare=8 * d, or_=(-50 * d, 0, 0))
def vanish(p, t): u = ease(t); pose_(p, t, -2.2 * u, 26 * u, (30 * u, 0, 0), hl=(3.3 - 2.6 * u, 7.2 + 2.6 * u, 1.7 + .4 * u), hr=(-3.3 + 2.6 * u, 7.2 + 2.6 * u, 1.7 + .4 * u), el=(1, -.2, 0), er=(-1, -.2, 0), flare=-16 * u, yaw_=200 * u * u, fing=30 * u)
def appear(p, t): u = 1 - ease(t); pose_(p, t, 1.5 * u, -18 * u, (-20 * u, 0, 0), hl=(3.3 + 1.6 * u, 7.2 + 4. * u, 1.7 - 1.5 * u), hr=(-3.3 - 1.6 * u, 7.2 + 4. * u, 1.7 - 1.5 * u), el=(1, -.2, -.3), er=(-1, -.2, -.3), flare=34 * u, yaw_=-160 * u * u, fing=-20 * u)
def wake(p, t): u = keys(t, (0, 0), (.3, 1), (.75, 1), (1, 0)); s = S(t, 8) * u; pose_(p, t, 1.1 * u, -12 * u, (-20 * u + s, 2 * s, 8 * u), hl=(3.3 + 2.0 * u, 7.2 + 3.2 * u, 1.7 - .8 * u), hr=(-3.3 - 2.0 * u, 7.2 + 3.2 * u, 1.7 - .8 * u), el=(1, -.4, -.4), er=(-1, -.4, -.4), fing=-24 * u, flare=24 * u, wave=1 + .8 * u, orbit=2)
def stun(p, t): pose_(p, t, -2.6 + .15 * S(t), 26 + 2 * S(t, 1, .2), (30 + 4 * S(t, 1, .3), 8 * S(t, 1, .1), 8), hl=(2.6, 6.2, 2.9), hr=(-3.0, 5.6, 2.4), flare=26, wave=.7, fing=26, turn=1)
def death(p, t): u = keys(t, (0, 0), (.18, 1), (1, 1)); d = ease((t - .25) / .75); s = S(t, 14) * (1 - d) * u; pose_(p, t * (1 + t), 2.4 * u * (1 - d) + 1.6 * u - 3.4 * d * d, -16 * u + 30 * d * d + s, (-34 * u + 58 * d, 3 * s, 10 * u), hl=(3.3 + 2.0 * u - 3.0 * d, 7.2 + 4.0 * u - 1.5 * d, 1.7 - 1.4 * u + 1.2 * d), hr=(-3.3 - 2.0 * u + 3.0 * d, 7.2 + 4.0 * u - 1.5 * d, 1.7 - 1.4 * u + 1.2 * d), el=(1, -.3, -.4), er=(-1, -.3, -.4), fing=-20 * u + 50 * d, flare=30 * u - 14 * d, wave=1 + u)
CL = dict(Idle=(5., idle), Move=(3.6, move), Cast=(2.4, cast), Pulse=(2.6, pulse), Well=(3.2, well), Swipe=(2., swipe), Vanish=(.9, vanish), Appear=(1., appear), Roar=(2.6, wake), Stunned=(3., stun), Death=(3.6, death))
if __name__ == '__main__':
    out = sys.argv[1]
    for k, (s, fn) in CL.items(): G.clip(k, s, fn)
    g = G.save(out + '/giant_spirit.glb', paint, 1024, glow, name='giant_spirit')
    if len(sys.argv) > 2: contact(g, sys.argv[2], [(None, 0, 0, 5), (None, 0, 30, 5), (None, 0, 200, 14), ('Idle', .3, 25, 4), ('Move', .2, 80, 4), ('Move', .6, 30, 10), ('Cast', .42, 25, 4), ('Cast', .56, 50, 4), ('Pulse', .42, 25, 4), ('Pulse', .55, 25, 4), ('Well', .4, 25, 4), ('Swipe', .3, 25, 4), ('Swipe', .46, 25, 4), ('Vanish', .8, 25, 4), ('Roar', .5, 25, 4), ('Stunned', .5, 40, 4), ('Death', .25, 25, 4), ('Death', .9, 25, 4)])
