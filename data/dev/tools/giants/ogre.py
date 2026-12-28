#!/usr/bin/env python3
"""Grumhold, the Walking Hill: an ogre of seventeen metres with a piece of hillside on his back.  python3 ogre.py <models dir> [preview.png]"""
from giantkit import *
R_ = np.random.RandomState(3); C = Clay(); G = Rig()
# ---- bones
G.bone('Root', None, (0, 0, 0)); G.bone('Hips', 'Root', (0, 6.7, -.2)); G.bone('Belly', 'Hips', (0, 8., .1)); G.bone('Chest', 'Belly', (0, 10.4, -.1)); G.bone('Neck', 'Chest', (0, 12.6, .9)); G.bone('Head', 'Neck', (0, 13.4, 1.9)); G.bone('Jaw', 'Head', (0, 13.35, 2.2))
G.pair('Thigh', 'Hips', (1.75, 6.5, -.1)); G.pair('Shin', 'Thigh.L', (2.1, 3.7, .35)); G.pair('Foot', 'Shin.L', (2.15, 1., -.25)); G.pair('Toe', 'Foot.L', (2.2, .45, 1.5))
G.pair('Clav', 'Chest', (1.4, 12.2, -.1)); G.pair('Arm', 'Clav.L', (3.3, 12.1, -.2)); G.pair('Fore', 'Arm.L', (4.7, 8.9, -.5)); G.pair('Hand', 'Fore.L', (5.1, 5.9, .5)); G.pair('Fing', 'Hand.L', (5.15, 4.75, .85))
G.bone('FlapF', 'Hips', (0, 6.6, 1.9)); G.bone('FlapF2', 'FlapF', (0, 4.9, 2.15)); G.bone('FlapB', 'Hips', (0, 6.8, -2.1)); G.bone('FlapB2', 'FlapB', (0, 5., -2.3))
# ---- body
C.ell((0, 6.7, -.35), (2.55, 1.75, 2.05), 'Hips', .9); C.ell((0, 8.35, .75), (3.05, 2.45, 2.65), 'Belly', 1.2); C.ell((0, 10.9, -.15), (3.0, 2.15, 2.05), 'Chest', 1.1); C.ell((0, 12.35, -1.15), (2.75, 1.7, 1.75), 'Chest', .9)
C.cap((0, 11.9, .2), (0, 13.2, 1.5), 1.6, 1.15, 'Neck', .7)
C.ell((0, 14.05, 2.15), (1.22, 1.35, 1.4), 'Head', .5); C.ell((0, 14.55, 2.9), (1.16, .36, .62), 'Head', .28); C.ell((0, 13.85, 3.45), (.42, .42, .5), 'Head', .25)     # skull, brow, nose
C.ell((0, 13.15, 2.75), (1.2, .62, 1.0), 'Jaw', .35); C.ell((0, 12.95, 3.45), (.78, .42, .42), 'Jaw', .3)
i = len(C.P)
C.ell((.36, 14.18, 3.36), (.30, .20, .24), 'Head', .12, cut=True)                                                                             # eye socket
C.cap((1.15, 13.95, 1.9), (2.1, 14.35, 1.45), .32, .12, 'Head', .25); C.ell((.75, 13.75, 2.95), (.5, .4, .5), 'Head', .3)                      # ear, cheek
C.ell((1.45, 11.35, 1.35), (1.45, 1.0, .85), 'Chest', .5); C.ell((2.2, 12.6, -.6), (1.5, 1.05, 1.25), 'Clav.L', .7)
C.ell((3.55, 11.95, -.2), (1.5, 1.45, 1.4), 'Arm.L', .7); C.cap((3.6, 11.5, -.2), (4.65, 9.1, -.5), 1.18, .92, 'Arm.L', .5); C.ell((4.05, 10.3, .25), (.85, 1.15, .85), 'Arm.L', .5)
C.cap((4.7, 8.9, -.5), (5.1, 6.1, .45), 1.0, .72, 'Fore.L', .5); C.ell((4.95, 8.0, -.1), (1.12, 1.15, 1.02), 'Fore.L', .5)
C.ell((5.1, 5.45, .6), (.62, .85, .85), 'Hand.L', .35)
for k, z in enumerate((-.05, .42, .88, 1.3)): C.cap((5.35, 5.05 - .05 * k, z + .1), (5.2, 4.15 + .08 * abs(k - 1), z + .15), .27, .24, 'Fing.L', .13); C.cap((5.2, 4.15 + .08 * abs(k - 1), z + .15), (4.75, 3.95 + .08 * abs(k - 1), z + .2), .24, .2, 'Fing.L', .1)
C.cap((4.85, 5.4, 1.2), (4.5, 4.7, 1.55), .3, .24, 'Hand.L', .2)
C.cap((1.75, 6.4, -.1), (2.1, 3.8, .35), 1.62, 1.08, 'Thigh.L', .7); C.ell((2.1, 3.75, .75), (.92, .85, .8), 'Shin.L', .4); C.cap((2.1, 3.7, .3), (2.15, 1.2, -.25), 1.05, .72, 'Shin.L', .5); C.ell((2.15, 2.8, -.45), (.95, 1.15, .85), 'Shin.L', .5)
C.cap((2.15, .85, -.65), (2.2, .62, 1.0), .78, .72, 'Foot.L', .45); C.ell((2.2, .5, 1.25), (1.12, .52, .8), 'Foot.L', .4)
for k in range(4): C.ell((1.38 + .53 * k, .38, 2.05 - .13 * (k - .3) ** 2 * .7), (.34 - .03 * k, .36, .48), 'Toe.L', .18)
C.mirror(i)
def bump(X): n = n3(X, .9, 1, 3) - .5; return n * .16 + (n3(X, 3., 2, 2) - .5) * .05
v, f, n = C.mesh(.13, 11500, bump); v[:, 1] = np.maximum(v[:, 1], .02); names, w = C.weights(v, .55); G.skin(v, f, names, w, 'skin', n)
# ---- face, claws
eye = lambda x: (np.array([x, 14.15, 3.22]))
G.put((ico(2)[0] * .165 + eye(.36), ico(2)[1]), 'Head', 'eye', True, True)
for x, h, r in ((.62, 1.25, .2), (.32, .5, .12)): G.put(curve([(x, 13.15, 3.55), (x * 1.18, 13.5, 3.85), (x * 1.32, 13.3 + h * .75, 3.8), (x * 1.25, 13.3 + h, 3.62)], [r, r, r * .7, .02], 7), 'Jaw', 'bone', True, True)
for k in range(4): x = 1.38 + .53 * k; G.put(curve([(x, .52, 2.35 - .1 * k), (x, .5, 2.72 - .12 * k), (x, .22, 2.92 - .12 * k)], [.2 - .02 * k, .15, .03], 6), 'Toe.L', 'claw', True, True)
G.put(curve([(1.72 + .30 * math.sin(q), 13.98 - .30 * math.cos(q) - .12, 1.66 + .1 * math.sin(q)) for q in np.linspace(0, 6.283, 11)], [.065] * 11, 5), 'Head', 'iron')
# ---- the hill on his back: earth, rocks, two little birches, mushrooms, grass
def lump(c, r, sub=2, rough=.22): q, g = ico(sub); q = q * (1 + rough * (R_.rand(len(q), 1) * 2 - 1)); return q * np.array(r) + np.array(c), g
for c, r in (((-.5, 13.7, -1.7), (2.2, .9, 1.35)), ((1.5, 13.45, -1.5), (1.7, .8, 1.2)), ((0, 12.7, -2.55), (1.9, 1.1, .8))): G.put(lump(c, r, 2, .12), 'Chest', 'turf', smooth=True)
for c, r in (((-2.1, 13.75, -1.0), (.75, .8, .7)), ((.7, 14.1, -2.1), (.55, .75, .5)), ((2.4, 13.6, -.9), (.6, .55, .6)), ((-1.2, 13.1, -2.9), (.6, .7, .45)), ((-3.75, 13.2, -.5), (.5, .4, .55))): G.put(lump(c, r, 1, .25), 'Chest' if abs(c[0]) < 3 else 'Clav.R', 'rock')
for bx, by, bz, h, lean in ((-.75, 14.3, -1.8, 3.4, -.5), (1.55, 14.0, -1.7, 2.3, .55)):
    G.put(curve([(bx, by - .4, bz), (bx + lean * .3, by + h * .4, bz - .1), (bx + lean * .7, by + h * .75, bz - .15), (bx + lean, by + h, bz - .1)], [.2, .16, .11, .04], 6), 'Chest', 'birch', smooth=True)
    for k in range(7): a = k * 2.4; q = .35 + .6 * (k % 3) / 2; y = by + h * (.55 + .09 * k); G.put(lump((bx + lean * (.55 + .07 * k) + math.cos(a) * q * h * .22, y, bz + math.sin(a) * q * h * .22), np.array([.62, .45, .62]) * h * .26 * (1.1 - .06 * k), 1, .3), 'Chest', 'leaf')
for k in range(9):
    a = R_.uniform(0, 6.28); x, z = -.2 + 1.9 * math.cos(a), -1.7 + 1.0 * math.sin(a); y = 14.25 - .28 * (x * x * .35 + (z + 1.7) ** 2)
    if k % 3 == 0: G.put(curve([(x, y - .2, z), (x, y + .3, z)], [.1, .08], 5), 'Chest', 'bone'); q, g = ico(1); q = q.copy(); q[:, 1] = np.maximum(q[:, 1], -.1); G.put((q * [.36, .26, .36] + [x, y + .3, z], g), 'Chest', 'cap', smooth=True)
    else: [G.put(prism((x + R_.uniform(-.25, .25), y - .1, z + R_.uniform(-.25, .25)), (R_.uniform(-.4, .4), 1, R_.uniform(-.4, .4)), R_.uniform(.45, .85), .07, .05, 3, .7), 'Chest', 'grass') for _ in range(4)]
for a, b in (((-2.6, 12.7, -2.3), (-4.3, 14.9, -4.6)), ((1.2, 11.6, -2.3), (2.2, 13.0, -4.9))): G.put(curve([a, np.add(a, b) / 2, b], [.07, .07, .07], 5), 'Chest', 'wood'); G.put(prism(b, np.subtract(b, a), .1, .2, .2, 4, .1), 'Chest', 'feather')     # arrows of ballistas
# ---- belt, hides, skulls, wheel
a = np.linspace(0, 2 * np.pi, 25); G.put(curve([(2.75 * math.cos(q), 6.95 + .25 * math.sin(q) * -1, -.2 + 2.42 * math.sin(q)) for q in a], [.24] * 25, 6), 'Hips', 'rope', smooth=True); G.put(curve([(2.7 * math.cos(q), 6.6 + .25 * math.sin(q) * -1, -.2 + 2.36 * math.sin(q)) for q in a], [.2] * 25, 6), 'Hips', 'rope', smooth=True)
def flap(z0, sgn, wd, bones):
    U = np.linspace(-1, 1, 9); T_ = np.linspace(0, 1, 9); P = np.array([[(u * wd * (1 - .25 * t) + .12 * math.sin(9 * t + u), 6.85 - 4.6 * t * (1 - .13 * abs(u) ** 1.5) - (.5 * R_.rand() if t == 1 else 0), z0 + sgn * (.45 * math.sin(t * 2.2) - .55 * u * u) + .1 * math.sin(u * 9 + 3 * t)) for u in U] for t in T_]); q, g = sheet(P); t = np.clip((6.85 - q[:, 1]) / 4.6, 0, 1); hinge = np.clip((t - .3) / .25, 0, 1); G.put((q, g), [(bones[0], 1 - hinge), (bones[1], hinge)], 'hide', smooth=True)
flap(2.25, 1, 1.55, ('FlapF', 'FlapF2')); flap(-2.45, -1, 1.75, ('FlapB', 'FlapB2'))
S_ = Clay(); S_.ell((0, .1, 0), (.42, .45, .5), 'x', .1); S_.ell((0, -.32, .2), (.27, .25, .28), 'x', .15); [S_.ell((x, .05, .42), (.13, .12, .2), 'x', .05, cut=True) for x in (-.17, .17)]; S_.ell((0, -.13, .5), (.06, .09, .15), 'x', .03, cut=True); sv, sf, sn = S_.mesh(.045, 420)
for q in (.55, 1.05, 2.1, 2.6, 3.7, 5.5): G.put((sv @ rot(y=90 - math.degrees(q)).T * 1.15 + [2.95 * math.cos(q), 6.05, -.2 + 2.65 * math.sin(q)], sf), 'Hips', 'bone', smooth=True)
wh = lambda r, t: curve([(r * math.cos(q), r * math.sin(q), 0) for q in np.linspace(0, 2 * np.pi, 17)], [t] * 17, 5); WR = rot(x=-12); off = np.array([0, 7.0, 2.75])
for r, t in ((1.05, .13), (.25, .16)): q, g = wh(r, t); G.put((q @ WR.T + off, g), 'Hips', 'wood')
for k in range(7): c, s_ = math.cos(k * .898), math.sin(k * .898); q, g = curve([(.2 * c, .2 * s_, 0), (1.05 * c, 1.05 * s_, 0)], [.08, .07], 5); G.put((q @ WR.T + off, g), 'Hips', 'wood')
for side in (1, -1):                                                                                                                              # wrists bound with rope
    for y, r in ((6.55, .86), (6.9, .9), (7.2, .95)): t = (8.9 - y) / 2.8; G.put(curve([(side * (4.7 + .4 * t + r * math.cos(q)), y + .12 * math.sin(q), -.5 + .95 * t + r * math.sin(q)) for q in np.linspace(0, 2 * np.pi, 13)], [.13] * 13, 5), 'Fore.L' if side > 0 else 'Fore.R', 'rope')
# ---- the club: a whole tree, roots up. Along +z from the right hand
hx, hy, hz = -5.0, 4.75, .85; TR = [(-1.9, .42), (-.6, .4), (1., .46), (2.6, .62), (4.2, .78), (5.6, .98), (6.6, 1.05)]
G.put(curve([(hx + .06 * math.sin(z * 2), hy + .08 * math.cos(z * 1.7), hz + z) for z, r in TR], [r for z, r in TR], 9), 'Fing.R', 'bark')
for k in range(9):
    a = k * .698 + .2; c, s_ = math.cos(a), math.sin(a); l = R_.uniform(1.0, 1.9); G.put(curve([(hx + .5 * c, hy + .5 * s_, hz + 6.0), (hx + 1.15 * c, hy + 1.15 * s_, hz + 6.6), (hx + (1.1 + l * .5) * c, hy + (1.1 + l * .5) * s_, hz + 6.7 + .5 * R_.rand()), (hx + (1.1 + l) * c, hy + (1.1 + l) * s_, hz + 6.6 + R_.rand())], [.42, .34, .2, .04], 5), 'Fing.R', 'bark')
for z in (3.3, 5.1): r = np.interp(z, [q[0] for q in TR], [q[1] for q in TR]) + .06; G.put(curve([(hx + r * math.cos(q), hy + r * math.sin(q), hz + z) for q in np.linspace(0, 2 * np.pi, 13)], [.16] * 13, 5), 'Fing.R', 'iron')
for k in range(3): G.put(lump((hx + .75 * math.cos(k * 2.1), hy + .75 * math.sin(k * 2.1), hz + 5.9), (.55, .5, .5), 1, .25), 'Fing.R', 'rock')
# ---- paint
c8 = lambda *q: np.array(q) / 255.
def paint(part, X, N):
    n1 = n3(X, 1.1, 1); n2 = n3(X, 4., 2, 3); d = n1 * .6 + n2 * .4; up = N[:, 1]
    if part == 'skin':
        o = ao(C, X, N); col = ramp(np.clip((d - .28) * 2.2, 0, 1), [(0, c8(70, 74, 60)), (.5, c8(122, 122, 98)), (1, c8(164, 156, 128))]); belly = np.clip(1 - ((X[:, 0] / 2.7) ** 2 + ((X[:, 1] - 8.6) / 2.6) ** 2), 0, 1) * (N[:, 2] > .1); col = col * (1 - .4 * belly[:, None]) + c8(196, 176, 142) * .4 * belly[:, None]
        red = np.clip(1 - np.linalg.norm((X - [0, 13.85, 3.6]) / [1.1, .5, .9], axis=1), 0, 1) + np.clip(.35 - np.abs(X[:, 1] - 3.8), 0, 1) + np.clip(.6 - np.abs(X[:, 1] - 5.0), 0, 1) * (np.abs(X[:, 0]) > 4); col = col + np.clip(red, 0, .8)[:, None] * c8(44, -14, -14)
        _, _, _ = 0, 0, 0; a1, a2, _ = cells3(X, 1.5, 3); wr = np.clip((a2 - a1) * 5, 0, 1); col *= (.88 + .12 * wr)[:, None]
        lip = np.clip(1 - np.abs(X[:, 1] - 13.50 - .10 * X[:, 0] ** 2) / .07, 0, 1) * (X[:, 2] > 2.9) * (np.abs(X[:, 0]) < 1.); col *= (1 - .75 * lip)[:, None]
        moss = np.clip((up - .25) * 2, 0, 1) * np.clip((X[:, 1] - 10.8) / 1.6, 0, 1) * np.clip((1.0 - X[:, 2]) / 1.2, 0, 1) * np.clip((n3(X, .8, 5) - .40) * 9, 0, 1); col = col * (1 - moss[:, None] * .85) + ramp(n2, [(.25, c8(38, 56, 22)), (.75, c8(104, 128, 50))]) * moss[:, None] * .85
        mud = np.clip((1.9 - X[:, 1]) / 1.7, 0, 1) * np.clip(n1 * 2 - .3, 0, 1); col = col * (1 - .6 * mud[:, None]) + c8(62, 48, 34) * .6 * mud[:, None]
        war = np.clip(1 - np.abs(np.abs(X[:, 0]) - 1.9 - .25 * np.sin(X[:, 1] * 2.2)) / .3, 0, 1) * (N[:, 2] > .15) * (X[:, 1] > 8.8) * (X[:, 1] < 12.2) * np.clip(n2 * 3 - .8, 0, 1); col = col * (1 - .55 * war[:, None]) + c8(150, 52, 34) * .55 * war[:, None]
        return col * (.42 + .62 * o)[:, None] * (.92 + .10 * up)[:, None]
    if part == 'eye': q = np.minimum(np.linalg.norm(X[:, :2] - [.36, 14.13], axis=1), np.linalg.norm(X[:, :2] - [-.36, 14.13], axis=1)); return np.where((q < .055)[:, None], c8(20, 8, 4), np.where((q < .12)[:, None], c8(255, 176, 40), c8(196, 150, 80)))
    lo, md, hi = dict(eye=((255, 190, 60), (255, 200, 70), (255, 220, 110)), bone=((104, 88, 62), (188, 172, 132), (230, 218, 184)), claw=((34, 28, 22), (72, 62, 48), (120, 106, 84)), iron=((34, 32, 32), (84, 76, 70), (140, 116, 92)), turf=((44, 34, 22), (66, 78, 30), (112, 136, 54)), rock=((58, 58, 56), (110, 108, 100), (160, 156, 142)), birch=((70, 64, 58), (196, 190, 176), (236, 232, 220)), leaf=((40, 70, 22), (92, 130, 40), (168, 184, 70)), grass=((40, 66, 22), (90, 122, 42), (156, 170, 70)), cap=((96, 24, 18), (170, 52, 32), (214, 120, 80)), wood=((42, 28, 16), (98, 70, 42), (152, 118, 78)), feather=((90, 20, 20), (150, 40, 34), (200, 90, 70)), rope=((74, 56, 32), (144, 116, 72), (194, 166, 116)), hide=((40, 26, 16), (100, 68, 40), (158, 120, 78)), bark=((36, 26, 18), (86, 66, 46), (136, 112, 84)))[part]
    s = d
    if part == 'bark': s = np.clip(.5 + (np.sin(np.arctan2(X[:, 1] - hy, X[:, 0] - hx) * 11 + n1 * 9) * .28 + (n2 - .5) * .9), 0, 1)
    if part == 'rope': s = .5 + .4 * np.sin(X[:, 0] * 9 + X[:, 1] * 14 + X[:, 2] * 9)
    if part == 'hide': s = np.clip(n3(X * [5, 1.2, 5], 1, 4, 3) * 1.5 - .25, 0, 1)
    if part == 'birch': s = np.where(n3(X * [1, 5, 1], 1.4, 8, 2) < .36, .1, .8)
    if part == 'turf': s = np.clip((up + .2) * .6 + (n2 - .5) * .9, 0, 1)
    return ramp(np.clip(s, 0, 1), [(0, c8(*lo)), (.5, c8(*md)), (1, c8(*hi))]) * (.74 + .30 * np.clip(up, -1, 1))[:, None]
def glow(part, X, N):
    if part != 'eye': return np.zeros((len(X), 3))
    q = np.minimum(np.linalg.norm(X[:, :2] - [.36, 14.13], axis=1), np.linalg.norm(X[:, :2] - [-.36, 14.13], axis=1)); return ((q >= .055) & (q < .12))[:, None] * c8(200, 110, 16)

# ---- poses
def look(d, up=(0, 1, 0)): d = unit(d); x = unit(np.cross(up, d)); return np.stack([x, np.cross(d, x), d], 1)
AL, AR = np.array([2.15, 1., -.25]), np.array([-2.15, 1., -.25])
def body(p, hip=(0, 0, 0), lean=(0, 0, 0), fl=(0, 0, 0), fr=(0, 0, 0), fla=(0, 0), fra=(0, 0), hl=(5.6, 6.2, 1.6), hla=None, hr=(-4.9, 6.4, 2.2), club=(0, -.92, .4), cup=(0, 0, 1), head=(0, 0, 0), jaw=0, spread=(0, 0), knee=.9, chest=(0, 0, 0), pl=(.6, -.2, -1), pr=(-.6, -.2, -1), hips=(0, 0, 0)):
    p.move('Hips', *hip); p.rot('Hips', *hips); p.rot('Belly', *(np.array(lean) * .5)); p.rot('Chest', *(np.array(lean) * .5 + np.array(chest)))
    for s, A, o, ang in (('L', AL, fl, fla), ('R', AR, fr, fra)):
        sg = 1 if s == 'L' else -1; p.ik(f'Thigh.{s}', f'Shin.{s}', f'Foot.{s}', A + np.array(o), (sg * .35, .1, 1), rot(x=ang[0], y=ang[1])); p.rot(f'Toe.{s}', x=-min(0, -ang[0]) * -.8 if ang[0] > 0 else 0)
    p.ik('Arm.L', 'Fore.L', 'Hand.L', hl, pl, rot(z=8) if hla is None else hla)
    M = look(club, cup); W = M; end = W; hand = np.array(hr); p.ik('Arm.R', 'Fore.R', 'Hand.R', hand, pr, end)
    p.rot('Neck', *(np.array(head) * .45)); p.rot('Head', *(np.array(head) * .55)); p.rot('Jaw', x=jaw); p.rot('Fing.L', z=-spread[0])
    a = -np.array(lean)[0] * .6; p.rot('FlapF', x=a * .4 + max(0, (fl[2] + fr[2]) * 0)); p.rot('FlapB', x=a * .2)
S = lambda t, k=1, o=0: math.sin(2 * math.pi * (t * k + o))
def idle(p, t): b = S(t); q = S(t, 1, .2); body(p, hip=(.12 * S(t, 1, .1), -.35 + .10 * b, 0), lean=(4 + 1.5 * q, 3 * S(t, 1, .3), 0), head=(4 - 2 * q, 14 * S(t, 1, .05), 0), hl=(5.7, 5.9 + .15 * b, 1.4), hr=(-5.3, 6.6 + .08 * b, 2.6), club=(-.1, -.93, .36), jaw=3 + 3 * b, fl=(.25, 0, .3), fr=(-.35, 0, -.4), fla=(0, 14), fra=(0, -18)); p.rot('FlapF', x=2 * q); p.rot('FlapB', x=-2 * q)
STEP = 5.4                                                                  # metres a step; two steps to a clip
def walk(p, t):
    def leg(u):                                                             # foot along the way: 0..0.62 on the ground going back, then lifted
        u %= 1; g = .62
        if u < g: q = u / g; return (.5 - q) * STEP * 1.24, 0, (-14 * (1 - q / .12) if q < .12 else 34 * ease((q - .72) / .28))
        q = (u - g) / (1 - g); return (-.5 + ease(q)) * STEP * 1.24, 1.45 * math.sin(math.pi * q) ** .8, 34 * (1 - ease(q / .5)) - 14 * ease((q - .55) / .45)
    zl, yl, al = leg(t); zr, yr, ar = leg(t + .5); s = S(t, 1, .06); d = abs(S(t, 1, .12))
    body(p, hip=(-.42 * S(t, 1, -.06), -.62 + .34 * d, .15), hips=(6, -9 * S(t, 1, .22), 4 * s), lean=(12 + 2 * d, 13 * S(t, 1, .22), -5 * s), fl=(-.35, yl, zl), fr=(.35, yr, zr), fla=(al, 7), fra=(ar, -7), hl=(5.4 - .6 * S(t, 1, .22), 6.4 + .5 * S(t, 1, .25), 1.6 - 2.6 * S(t, 1, .22)), hr=(-3.7, 10.0 + .15 * d, 2.7), club=(-.18, .5, -.85), cup=(0, 1, .4), pr=(-1, -.6, -.2), head=(-8, -6 * S(t, 1, .22), 0), jaw=4)
    p.rot('FlapF', x=-14 * d - 4); p.rot('FlapF2', x=12 * S(t, 2, .1)); p.rot('FlapB', x=12 * d); p.rot('FlapB2', x=-10 * S(t, 2, .1))
def slam(p, t):                                                             # 2.6 s, the blow lands at 1.15 s = .44
    h = keys(t, (0, (-5.0, 7.5, 2.6)), (.3, (-2.6, 16.2, -.4)), (.38, (-1.6, 15.4, 2.6)), (.44, (-1., 6.9, 7.)), (.62, (-1., 6.7, 7.)), (1, (-5.2, 6.6, 2.6))); c = keys(t, (0, (-.1, -.8, .5)), (.3, (.2, .35, -.95)), (.38, (.15, .8, .5)), (.44, (.12, -.52, .85)), (.62, (.12, -.52, .85)), (1, (-.1, -.93, .36)))
    l = keys(t, (0, 5), (.3, -16), (.44, 46), (.62, 46), (1, 5)); hp = keys(t, (0, (0, -.4, 0)), (.3, (0, .1, -.6)), (.44, (0, -1.5, .8)), (.62, (0, -1.5, .8)), (1, (0, -.35, 0)))
    body(p, hip=hp, lean=(l, keys(t, (0, 0), (.3, -20), (.44, 6), (1, 0)), 0), hr=h, club=c, cup=(0, 1, .9), hl=keys(t, (0, (5.6, 6.4, 1.6)), (.3, (3.2, 15.5, 1.6)), (.44, (4.6, 6.2, 5.2)), (.62, (4.6, 6.2, 5.2)), (1, (5.7, 5.9, 1.4))), pr=(-1, .1, -.4), pl=(1, .1, -.4), head=(keys(t, (0, 0), (.3, 10), (.44, -26), (.62, -20), (1, 4)), 0, 0), jaw=keys(t, (0, 4), (.28, 24), (.5, 18), (1, 4)), fl=(.3, 0, .4 + keys(t, (0, 0), (.44, 1.2), (1, 0))), fr=(-.4, 0, -.7), fla=(0, 12), fra=(0, -20)); p.rot('FlapF', x=-l * .5)
def sweep(p, t):                                                            # 2.4 s, from his right to his left, at .42
    y = keys(t, (0, 0), (.3, -58), (.42, 6), (.54, 62), (.68, 60), (1, 0)); a = math.radians(y); r = keys(t, (0, 4.6), (.3, 5.2), (.42, 6.0), (.54, 5.6), (1, 5.0)); q = math.radians(keys(t, (0, -65), (.3, -135), (.42, -8), (.54, 78), (.68, 76), (1, -60)))
    body(p, hip=(0, keys(t, (0, -.35), (.3, -.8), (.5, -1.1), (1, -.35)), 0), lean=(keys(t, (0, 5), (.42, 22), (1, 5)), y, 0), chest=(0, y * .3, 0), hr=(r * math.sin(q) * .95, keys(t, (0, 6.6), (.3, 8.2), (.42, 5.2), (.54, 6.2), (1, 6.6)), 1.2 + r * math.cos(q) * .85), club=keys(t, (0, (-.1, -.9, .4)), (.3, (-.9, .1, -.6)), (.36, (-.95, -.2, .25)), (.42, (.1, -.32, .95)), (.54, (.95, .0, .3)), (.68, (.95, .1, -.1)), (1, (-.1, -.93, .36))), cup=(0, 1, .1), pr=(-.6, -.4, -1), hl=keys(t, (0, (5.6, 6.2, 1.6)), (.3, (4.6, 8.6, 3.6)), (.5, (5.6, 9.0, -2.4)), (1, (5.7, 5.9, 1.4))), head=(0, -y * .35, 0), jaw=keys(t, (0, 4), (.3, 20), (1, 4)), fl=(.5, 0, .7), fr=(-.6, 0, -.6), fla=(0, 16), fra=(0, -24)); p.rot('FlapF', y=-y * .25)
def stomp(p, t):                                                            # 2.2 s, the foot comes down at .46
    u = keys(t, (0, 0), (.32, 1), (.42, .95), (.46, 0), (1, 0)); q = keys(t, (0, 0), (.32, 0), (.46, 1), (.62, 1), (1, 0))
    body(p, hip=(.55 * u * 1.6, -.35 + .3 * u - .9 * q, -.2 * u + .3 * q), hips=(-8 * u, 0, 6 * u), lean=(-10 * u + 20 * q + 5, -8 * u, -8 * u), fl=(.25, 0, .1), fr=(-.4 + .3 * u, 4.1 * u, 1.9 * u + .9 * q), fra=(-16 * u, -12), fla=(0, 14), hl=(6.8 - q, 7.4 + 2.0 * u, 1.2), hr=(-6.2 + q, 8.2 + 1.5 * u, 1.8), club=(-.75, .5 * u - .45, .35), cup=(0, 1, 0), pr=(-.5, -.8, -.6), head=(-6 * u + 16 * q, 0, 0), jaw=4 + 20 * u); p.rot('FlapF', x=-46 * u); p.rot('FlapF2', x=24 * u)
def throw(p, t):                                                            # 2.8 s: tears a rock from the ground (.30) and hurls it at .56
    h = keys(t, (0, (5.7, 5.9, 1.4)), (.24, (3.4, 2.5, 5.0)), (.32, (3.4, 2.6, 5.0)), (.46, (3.6, 15.4, -1.6)), (.56, (2.2, 13.6, 6.4)), (.66, (.6, 7.4, 6.2)), (1, (5.7, 5.9, 1.4)))
    body(p, hip=(0, keys(t, (0, -.35), (.26, -2.2), (.34, -2.1), (.46, -.1), (.58, -.9), (1, -.35)), 0), lean=(keys(t, (0, 5), (.26, 58), (.34, 54), (.46, -18), (.58, 34), (.7, 30), (1, 5)), keys(t, (0, 0), (.26, -14), (.46, 26), (.58, -24), (1, 0)), 0), hl=h, hla=look(keys(t, (0, (0, .1, 1)), (.24, (0, -.2, 1)), (.46, (0, .9, -.3)), (.58, (0, -.3, 1)), (1, (0, .1, 1))), keys(t, (0, (0, 1, 0)), (.46, (0, .5, -.9)), (.6, (0, 1, .2)), (1, (0, 1, 0)))), pl=(1, .0, -.5), hr=(-5.6, 6.6, 1.8), club=(-.35, -.85, .35), head=(keys(t, (0, 4), (.26, -30), (.46, 6), (.58, -20), (1, 4)), 0, 0), jaw=keys(t, (0, 4), (.45, 22), (.7, 14), (1, 4)), fl=(.3, 0, keys(t, (0, .3), (.4, .3), (.52, 1.5), (.8, 1.5), (1, .3))), fr=(-.5, 0, -.8), fla=(0, 8), fra=(0, -26))
def roar(p, t):
    u = keys(t, (0, 0), (.16, 0), (.3, 1), (.8, 1), (1, 0)); s = S(t, 9) * u
    body(p, hip=(0, -.35 - .3 * u, -.3 * u), lean=(5 - 24 * u + s, 3 * s, 0), hl=(5.7 + 2.6 * u, 5.9 + 5.0 * u, 1.4 + .8 * u), hr=(-5.3 - 2.4 * u, 6.6 + 5.4 * u, 2.6 - .8 * u), club=keys(u, (0, (-.1, -.93, .36)), (1, (-.7, .7, .1))), cup=(0, .3, 1), head=(4 - 26 * u + 2 * s, 5 * s, 0), jaw=3 + 34 * u, fl=(.4, 0, .5), fr=(-.6, 0, -.5), fla=(0, 16), fra=(0, -20), pr=(-.4, -1, -.6), pl=(.4, -1, -.6))
def stun(p, t):                                                             # down on one knee
    b = S(t, 1); body(p, hip=(-.3, -3.35 + .12 * b, -.2), hips=(8, 0, 0), lean=(34 + 3 * b, 6 * S(t, 1, .2), 0), fl=(.6, 0, 2.6), fr=(-.4, .25, -2.6), fra=(48, -6), fla=(0, 8), hl=(4.6, 3.4 + .1 * b, 5.0), hr=(-4.4, 5.6, 4.4), club=(-.15, -.9, .4), head=(20 + 8 * b, 12 * S(t, 1, .1), 6 * S(t, 1, .3)), jaw=14 + 4 * b, pr=(-1, 0, -.6), pl=(1, 0, -.6)); p.rot('FlapF', x=-36)
def death(p, t):                                                            # 3.6 s: to his knees, then on his face
    k = keys(t, (0, 0), (.12, .1), (.36, 1), (1, 1)); d = keys(t, (0, 0), (.46, 0), (.72, 1), (1, 1)); d = d * d
    body(p, hip=(0, -.35 - 2.75 * k - 2.35 * d, .4 * k + 1.6 * d), hips=(-6 * k + 88 * d, 0, 0), lean=(keys(t, (0, -20), (.36, 22), (.5, 14), (.74, 2), (1, 2)), 8 * k * (1 - d), 0), fl=(.5, .35 * k - .3 * d, -2.2 * k - 1.0 * d), fr=(-.5, .35 * k - .3 * d, -2.4 * k - 1.0 * d), fla=(62 * k + 20 * d, 6), fra=(62 * k + 20 * d, -10), hl=keys(t, (0, (6.4, 8.4, 1.4)), (.36, (5.0, 4.6, 2.6)), (.72, (6.6, 1.2, 7.8)), (1, (6.6, 1.0, 7.8))), hr=keys(t, (0, (-6, 8.6, 1.6)), (.36, (-5.2, 4.2, 3.0)), (.72, (-6.0, 1.3, 8.6)), (1, (-6.0, 1.2, 8.6))), club=keys(t, (0, (-.6, .2, .6)), (.36, (-.3, -.35, .9)), (.72, (-.75, -.02, .65)), (1, (-.75, -.02, .65))), pl=(1, .5, -.2), pr=(-1, .5, -.2), head=(keys(t, (0, -20), (.36, 26), (.72, -34), (1, -30)), 16 * d, 0), jaw=20 - 8 * d); p.rot('FlapF', x=-50 * k * (1 - d))
CL = dict(Idle=(4.6, idle), Walk=(2.9, walk), Slam=(2.6, slam), Sweep=(2.4, sweep), Stomp=(2.2, stomp), Throw=(2.8, throw), Roar=(2.8, roar), Stunned=(3., stun), Death=(3.6, death))
if __name__ == '__main__':
    out = sys.argv[1]
    for k, (s, fn) in CL.items(): G.clip(k, s, fn)
    g = G.save(out + '/giant_ogre.glb', paint, 1024, glow, name='giant_ogre')
    if len(sys.argv) > 2: contact(g, sys.argv[2], [(None, 0, 25, 8), (None, 0, 200, 14), ('Idle', .2, 30, 6), ('Walk', .1, 60, 6), ('Walk', .35, 60, 6), ('Slam', .3, 60, 6), ('Slam', .5, 60, 6), ('Sweep', .3, 20, 12), ('Sweep', .42, 20, 12), ('Stomp', .33, 40, 6), ('Throw', .28, 50, 6), ('Throw', .5, 50, 6), ('Roar', .5, 25, 6), ('Stunned', .5, 40, 6), ('Death', .4, 60, 8), ('Death', 1, 60, 14)])
    B = Rig(); B.bone('Root', None, (0, 0, 0)); q, f_ = ico(2); q = q * (.72 + .55 * n3(q, 1.1, 6, 2))[:, None]; q = np.sign(q) * np.minimum(np.abs(q), .80) * [1.95, 1.75, 1.95]; B.put((q, f_), 'Root', 'rock'); B.save(out + '/giant_boulder.glb', paint, 256, name='giant_boulder')      # what he throws
