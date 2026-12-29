#!/usr/bin/env python3
"""The riding horse (Mounts, 2026-12-29), metres, y up, looks along +z.  python3 horse.py <models dir> [preview.png]
Three coats share the mesh: horse_chestnut, horse_grey, horse_black. Saddle top at 1.60 m over the ground (Horse_SADDLE in cl_mount.qc)."""
from giantkit import *
C = Clay(); G = Rig(); S = lambda t, k=1, ph=0: math.sin(2 * math.pi * (k * t + ph))
G.bone('Root', None, (0, 0, 0)); G.bone('Body', 'Root', (0, 1.28, 0)); G.bone('Hips', 'Body', (0, 1.32, -.42)); G.bone('Chest', 'Body', (0, 1.30, .38))
NP = [(0, 1.42, .62), (0, 1.66, .84), (0, 1.90, 1.02), (0, 2.06, 1.14)]; NK = ['N1', 'N2', 'N3']
for k, b in enumerate(NK): G.bone(b, NK[k - 1] if k else 'Chest', NP[k])
G.bone('Head', 'N3', NP[3]); G.pair('Ear', 'Head', (.065, 2.17, 1.10))
TP = [(0, 1.44, -.86), (0, 1.30, -1.00), (0, 1.06, -1.08), (0, .80, -1.11), (0, .52, -1.12)]; TL = ['T1', 'T2', 'T3', 'T4']
for k, b in enumerate(TL): G.bone(b, TL[k - 1] if k else 'Hips', TP[k])
FA, FB, FC, FD = (.17, 1.04, .50), (.17, .64, .50), (.165, .17, .50), (.165, .09, .55); HA, HB, HC, HD = (.17, 1.14, -.52), (.19, .84, -.44), (.18, .60, -.80), (.175, .15, -.72)
G.pair('FArm', 'Chest', FA); G.pair('FCan', 'FArm.L', FB); G.pair('FHoof', 'FCan.L', FC)
G.pair('HLeg', 'Hips', HA); G.pair('HShin', 'HLeg.L', HB); G.pair('HCan', 'HShin.L', HC); G.pair('HHoof', 'HCan.L', HD)
# ---- body
C.ell((0, 1.24, .02), (.285, .32, .56), 'Body', .16); C.ell((0, 1.27, .44), (.26, .33, .33), 'Chest', .16); C.ell((0, 1.30, -.50), (.29, .29, .40), 'Hips', .16); C.ell((0, 1.17, .60), (.21, .22, .20), 'Chest', .12); C.ell((0, 1.50, .34), (.10, .10, .26), 'Chest', .14)
RN = [.225, .165, .125, .105]
for k in range(3): C.cap(NP[k], NP[k + 1], RN[k], RN[k + 1], NK[k], .10)
C.cap((0, 1.24, .60), (0, 1.52, .88), .17, .125, 'N1', .12)
C.ell((0, 2.05, 1.21), (.092, .135, .15), 'Head', .06); C.cap((0, 2.02, 1.27), (0, 1.79, 1.52), .088, .058, 'Head', .06); C.ell((0, 1.755, 1.555), (.064, .066, .066), 'Head', .05); C.ell((0, 1.70, 1.52), (.045, .035, .05), 'Head', .04)
C.cap(TP[0], (0, 1.38, -.95), .055, .045, 'T1', .05)
i = len(C.P)
C.ell((.055, 1.96, 1.22), (.05, .105, .10), 'Head', .05); C.ell((.075, 2.075, 1.275), (.028, .024, .035), 'Head', .03); C.ell((.036, 1.78, 1.585), (.013, .018, .013), 'Head', .015, cut=True)
C.cap((.062, 2.15, 1.11), (.082, 2.29, 1.10), .034, .008, 'Ear.L', .03)
C.ell((.15, 1.22, .46), (.12, .27, .17), 'FArm.L', .10); C.cap((.165, 1.06, .50), (.17, .68, .505), .098, .056, 'FArm.L', .06); C.ell(FB, (.056, .066, .060), 'FCan.L', .04); C.cap((.17, .60, .50), (.165, .24, .495), .043, .037, 'FCan.L', .04); C.ell((.165, .20, .495), (.047, .05, .052), 'FCan.L', .04); C.cap(FC, FD, .040, .046, 'FHoof.L', .03)
C.ell((.15, 1.16, -.52), (.155, .31, .27), 'HLeg.L', .12); C.cap((.18, 1.05, -.46), (.19, .86, -.46), .17, .115, 'HLeg.L', .10); C.cap((.19, .85, -.47), (.18, .62, -.77), .098, .052, 'HShin.L', .07); C.ell((.18, .595, -.80), (.046, .066, .062), 'HCan.L', .04); C.cap((.18, .56, -.80), (.175, .24, -.735), .044, .039, 'HCan.L', .04); C.ell((.175, .20, -.73), (.048, .05, .053), 'HCan.L', .04); C.cap(HD, (.175, .09, -.67), .041, .047, 'HHoof.L', .03)
C.mirror(i)
v, f, n = C.mesh(.017, 5200); names, w = C.weights(v, .055); G.skin(v, f, names, w, 'skin', n)
# ---- hooves, eyes, mane, tail, tack
for (x, y, z), b in ((FD, 'FHoof.L'), ((.175, .09, -.67), 'HHoof.L')): G.put(prism((x, 0, z + .030), (0, 1, -.28), .098, .066, .049, 10, 0, 0), b, 'hoof', True)
for s in (1, -1): q, g = ico(2); G.put((q * [.021, .026, .029] + [.086 * s, 2.062, 1.292], g), 'Head', 'eye', smooth=True)
R_ = np.random.RandomState(3)
def lock(P, wd, rows, bones, part='hair'):                                  # a flat strand along P, rows of width wd (list)
    P = np.array(P, float); L = []
    for p_, (a, b_) in zip(P, wd): L.append([p_ + a, p_ + b_])
    q, g = sheet(np.array(L)); G.put((q, g), [(b, np.repeat([w_[b] if b in w_ else 0. for w_ in bones], 2)) for b in sorted({k for w_ in bones for k in w_})], part, smooth=True)
crest = [np.array(p) for p in ((0, 1.62, .40), (0, 1.74, .60), (0, 1.88, .79), (0, 2.03, .93), (0, 2.17, 1.04), (0, 2.215, 1.13))]
def on(u): u = u * 5; k = min(int(u), 4); return crest[k] * (1 - (u - k)) + crest[k + 1] * (u - k)
def nb(u): return {'N1': 1.} if u < .36 else {'N1': .4, 'N2': .6} if u < .5 else {'N2': 1.} if u < .64 else {'N3': 1.} if u < .86 else {'Head': 1.}
for k in range(26):                                                         # the mane falls to the right, a few hairs to the left
    u = (k + .5) / 26; s = -1 if k % 7 != 3 else 1; p = on(u); L = .27 + .10 * R_.rand() - .10 * abs(u - .5); d = np.array([0, .012, .030 + .008 * R_.rand()]); sw = .03 * (R_.rand() - .5)
    P = [p + [0, -.035, 0], p + [.045 * s, .015, sw * .3], p + [(.125 + .02 * R_.rand()) * s, -L * .38, sw - .02], p + [(.15 + .02 * R_.rand()) * s, -L * .75, sw * 1.6 - .035], p + [(.145 + .02 * R_.rand()) * s, -L, sw * 2 - .045]]
    lock(P, [(-d, d), (-d, d), (-d * 1.1, d * 1.1), (-d * .8, d * .8), (-d * .15, d * .15)], None, [nb(u)] * 5)
for x in (-.03, 0, .03): P = [(x * .5, 2.20, 1.13), (x, 2.185, 1.23), (x * 1.3, 2.11, 1.315), (x * 1.5, 2.02, 1.365)]; e = np.array([.024, 0, 0]); lock(P, [(-e, e), (-e, e), (-e * .8, e * .8), (-e * .1, e * .1)], None, [{'Head': 1.}] * 4)
for k in range(12):                                                         # tail
    a = k * TAU / 12 if 'TAU' in globals() else k * math.pi / 6; r = np.array([math.cos(a), 0, math.sin(a)]); e = np.array([-math.sin(a), 0, math.cos(a)]); g_ = .9 + .2 * R_.rand()
    P = [np.array(TP[0]) + r * .02, np.array(TP[1]) + r * .055, np.array(TP[2]) + r * .085 * g_, np.array(TP[3]) + r * .095 * g_, np.array(TP[4]) + r * .055 + [0, -.10 * R_.rand(), 0]]
    lock(P, [(-e * .02, e * .02), (-e * .042, e * .042), (-e * .055, e * .055), (-e * .048, e * .048), (-e * .008, e * .008)], None, [{'T1': 1.}, {'T1': .4, 'T2': .6}, {'T2': .3, 'T3': .7}, {'T3': .4, 'T4': .6}, {'T4': 1.}])
def surf(x, z, y0=1.9):                                                     # the back's height there
    Y = np.linspace(y0, 1.0, 400); d = C.field(np.stack([np.full(400, x), Y, np.full(400, z)], -1)); j = np.argmax(d < 0); return Y[j]
def cloth(z0, z1, half, off, part, nz=8, nx=14, bone='Body'):               # wraps the back: goes out along the body's round
    P = np.zeros((nz, nx, 3))
    for i_, z in enumerate(np.linspace(z0, z1, nz)):
        for j_, a in enumerate(np.linspace(-half, half, nx)):
            o = np.array([0, 1.24, z]); d = np.array([math.sin(a), math.cos(a), 0]); T = np.linspace(.05, .6, 300); q = C.field(o + T[:, None] * d); t = T[np.argmax(q > 0)]; P[i_, j_] = o + d * (t + off)
    q, g = sheet(P); G.put((q, g), bone, part, smooth=True); return P
cloth(-.40, .30, 1.62, .012, 'blanket', 10, 18); cloth(-.22, .20, 1.35, .030, 'leather', 8, 16)
b0 = 1.24 + .32; S_ = Clay(); S_.ell((0, 1.575, -.03), (.125, .040, .22), 'Body', .05); S_.ell((0, 1.625, -.215), (.135, .050, .045), 'Body', .05); S_.ell((0, 1.63, .165), (.075, .062, .040), 'Body', .05); sv, sf, sn = S_.mesh(.014, 700); G.skin(sv, sf, ['Body'], np.ones((len(sv), 1)), 'leather', sn)
for z in (.12,):                                                            # girth, stirrups
    P = [];
    for a in np.linspace(1.2, 2 * math.pi - 1.2, 22): o = np.array([0, 1.22, z]); d = np.array([math.sin(a), math.cos(a), 0]); T = np.linspace(.05, .6, 300); q = C.field(o + T[:, None] * d); p = o + d * (T[np.argmax(q > 0)] + .012); P.append([p - [0, 0, .035], p + [0, 0, .035]])
    q, g = sheet(np.array(P)); G.put((q, g), 'Body', 'strap', smooth=True)
G.put(curve([(.30, 1.42, .03), (.335, 1.20, .035), (.345, .98, .04)], [.012] * 3, 5), 'Body', 'strap', True); G.put(curve([(.30, .86, .04), (.30, .955, .04), (.345, .985, .04), (.39, .955, .04), (.39, .86, .04), (.345, .85, .04), (.30, .86, .04)], [.010] * 7, 5), 'Body', 'iron', True)
def ring(c, d, r, rx=1.):                                                   # a strap around the head / nose
    c = np.array(c); d = unit(d); x = np.array([1., 0, 0]); y = np.cross(d, x); P = []
    for a in np.linspace(0, 2 * math.pi, 19): e = x * math.cos(a) + y * math.sin(a); T = np.linspace(.005, .3, 300); q = C.field(c + T[:, None] * e); p = c + e * (T[np.argmax(q > 0)] + .006); P.append([p - d * .013, p + d * .013])
    q, g = sheet(np.array(P)); G.put((q, g), 'Head', 'strap', smooth=True)
ax = (0, -.68, .73); ring((0, 1.865, 1.42), ax, .1); ring((0, 2.09, 1.205), (0, -.35, .93), .1)
G.put(curve([(.098, 2.03, 1.24), (.088, 1.95, 1.34), (.082, 1.87, 1.41)], [.010] * 3, 5), 'Head', 'strap', True); G.put(ico(1), 'Head', 'iron') if 0 else None
RP = [(.085, 1.835, 1.45), (.13, 1.80, 1.20), (.17, 1.76, .85), (.12, 1.76, .50), (.045, 1.80, .30)]
q, g = curve(RP, [.009] * 5, 5); zz = q[:, 2]; wh = np.clip((zz - .85) / .5, 0, 1); wn = np.clip((zz - .35) / .5, 0, 1) * (1 - wh); G.put((q, g), [('Head', wh), ('N2', wn), ('Body', 1 - wh - wn)], 'strap', True)
# ---- paint
c8 = lambda *c: np.array(c) / 255.
COATS = dict(chestnut=(((58, 24, 10), (124, 58, 24), (170, 92, 44)), ((46, 20, 10), (96, 46, 20), (140, 76, 36)), 1, (124, 22, 26)), grey=(((104, 104, 108), (172, 172, 174), (222, 220, 216)), ((120, 118, 118), (190, 188, 184), (236, 232, 224)), 0, (32, 58, 116)), black=(((10, 9, 11), (28, 25, 28), (56, 50, 54)), ((6, 6, 8), (18, 17, 20), (44, 40, 46)), 0, (64, 22, 84)))
def painter(coat):
    body, hair, blaze, cloth_ = COATS[coat]; rp = lambda s, L: ramp(np.clip(s, 0, 1), [(0, c8(*L[0])), (.5, c8(*L[1])), (1, c8(*L[2]))])
    def paint(part, X, N):
        n1 = n3(X, 3.2, 1); n2 = n3(X, 16., 2, 3); up = N[:, 1]
        if part == 'skin':
            o = ao(C, X, N, (.03, .07, .14)); s = .30 + .34 * n1 + .22 * n2 + .20 * np.clip(up, -.6, 1) + .10 * np.clip((X[:, 1] - 1.) / .6, -1, .6)
            if coat == 'grey': a, b, _ = cells3(X, 11., 4); s = s + .22 * np.clip(.28 - a, -.2, .28) * 3 * np.clip((X[:, 1] - .8) * 3, 0, 1) * (np.abs(X[:, 2]) < .95)
            col = rp(s, body); low = np.clip((.62 - X[:, 1]) / .22, 0, 1)
            if coat == 'chestnut': sock = np.clip((.36 + .05 * n2 - X[:, 1]) / .03, 0, 1) * ((X[:, 2] < 0) | (X[:, 0] > 0)); col = col * (1 - .35 * low)[:, None]; col = col * (1 - sock)[:, None] + c8(222, 212, 198) * (.75 + .3 * n2)[:, None] * sock[:, None]
            else: col = col * (1 - (.55 if coat == 'grey' else .2) * low)[:, None]
            head = X[:, 2] > 1.13
            if blaze: q = head * np.clip((.026 + .010 * (n1 - .5) - np.abs(X[:, 0])) / .008, 0, 1) * np.clip((N[:, 2] * .7 + N[:, 1] * .7 - .35) * 5, 0, 1) * (X[:, 1] > 1.76); col = col * (1 - q)[:, None] + c8(228, 220, 208) * q[:, None]
            mz = np.clip((X[:, 2] - 1.50) / .07, 0, 1) * (X[:, 1] < 1.86); col = col * (1 - .72 * mz)[:, None] + c8(52, 42, 44) * (.72 * mz)[:, None]; return col * (.42 + .64 * o)[:, None]
        if part == 'hair': s = .28 + .5 * n3(X * [1, .12, 1], 42., 5, 3) + .2 * n1; return rp(s, hair) * (.85 + .2 * np.clip(up, -1, 1))[:, None]
        if part == 'eye': return np.tile(c8(16, 9, 7), (len(X), 1))
        if part == 'hoof': return ramp(np.clip(n3(X * [1, 6, 1], 9., 4, 3), 0, 1), [(0, c8(30, 25, 22)), (1, c8(86, 74, 62))])
        if part == 'blanket':
            edge = np.minimum(X[:, 2] + .40, .30 - X[:, 2]); q = (edge > .035) & (edge < .062); col = c8(*cloth_) * (.72 + .5 * n2)[:, None]; return np.where(q[:, None], c8(206, 164, 84) * (.8 + .3 * n2)[:, None], col)
        lo, hi = dict(leather=((44, 22, 12), (112, 62, 32)), strap=((30, 17, 10), (78, 44, 24)), iron=((70, 72, 78), (160, 162, 168)))[part]; return ramp(np.clip(.5 * n1 + .5 * n2 + .15 * up, 0, 1), [(0, c8(*lo)), (1, c8(*hi))])
    return paint
# ---- moves. Feet: (forward, up, hoof pitch) from where they stand
def legs(p, F, H):
    for k, s in enumerate('LR'):
        m = np.array([1 if s == 'L' else -1, 1, 1.]); z, y, a = F[k]; p.ik(f'FArm.{s}', f'FCan.{s}', f'FHoof.{s}', np.array(FC) * m + [0, y, z], np.array([0, 0, 1.]), rot(x=a))
        z, y, a = H[k]; R = rot(x=a * .75); hock = np.array(HD) * m + [0, y, z] + R @ ((np.array(HC) - HD) * m); p.ik(f'HLeg.{s}', f'HShin.{s}', f'HCan.{s}', hock, np.array([0, 0, 1.]), R); p.rot(f'HHoof.{s}', x=a * .5)
def body(p, t, y=0, pitch=0, roll=0, neck=0, head=0, nyaw=0, tl=6, tk=1, lift=0, ears=0):
    p.move('Body', 0, y, 0); p.rot('Body', x=pitch, z=roll); [p.rot(b, x=neck / 3, y=nyaw / 3) for b in NK]; p.rot('Head', x=head, y=nyaw * .3)
    for i_, b in enumerate(TL): p.rot(b, x=lift * (1 - .22 * i_) - 2 * i_ * (lift > 0), z=tl * S(t, tk, -.10 * i_))
    for s in 'LR': p.rot('Ear.' + s, x=ears + (12 * max(0, S(t, 3, .1 if s == 'L' else .45)) if tk == 1 else 0))
def step(u, duty, st, lift, bend): 
    u %= 1
    if u < duty: return (.5 - u / duty) * st, 0, 0
    q = (u - duty) / (1 - duty); return (-.5 + ease(q)) * st, lift * math.sin(math.pi * q) ** .9, bend * math.sin(math.pi * min(1, q * 1.25))
def idle(p, t):                                                             # 6 s: breathes, looks about, nods, a hind foot rests
    r = keys(t, (0, 0), (.15, 1), (.55, 1), (.7, 0), (1, 0)); body(p, t, -.008 + .006 * S(t, 2), .4 * S(t, 2), 1.2 * r, 2 + 3 * S(t, 1) + 10 * keys(t, (0, 0), (.62, 0), (.72, 1), (.80, 0), (1, 0)), 2 * S(t, 2), 14 * S(t, 1, .2), 9)
    legs(p, [(0, 0, 0)] * 2, [(0, 0, 0), (.10 * r, .035 * r, 20 * r)])
def walk(p, t):                                                             # four beats; 1.7 m a clip
    F = [step(t + o, .62, .82, .14, 42) for o in (0, .5)]; H = [step(t + o, .62, .82, .12, 30) for o in (.25, .75)]; body(p, t, -.030 + .010 * S(t, 2), .8 * S(t, 2, .2), 1.4 * S(t, 1), 6 + 5 * S(t, 2, .1), 0, 0, 9, 2); legs(p, F, H)
def trot(p, t):                                                             # two beats, the corners together
    F = [step(t + o, .42, 1.05, .24, 62) for o in (0, .5)]; H = [step(t + o, .42, 1.05, .20, 40) for o in (.5, 0)]; body(p, t, -.040 + .032 * S(t, 2, .02), .5 * S(t, 2), 0, -4 + 2 * S(t, 2), 4, 0, 5, 2, 16); legs(p, F, H)
def gallop(p, t):                                                           # hind, hind, fore, fore, then nothing touches the ground
    H = [step(t + o, .28, 1.55, .26, 48) for o in (0, -.10)]; F = [step(t + o, .28, 1.60, .32, 72) for o in (-.34, -.46)]; s = S(t, 1, -.02)
    body(p, t, -.075 + .055 * S(t, 1, .30), 6.0 * S(t, 1, .62), 0, 16 + 9 * S(t, 1, .30), -6 - 4 * S(t, 1, .30), 0, 4, 2, 44, -38); legs(p, [(z + .06, y, a) for z, y, a in F], [(z + .08, y, a) for z, y, a in H])
def jump(p, t):                                                             # held in the air (loops slowly)
    s = S(t); body(p, t, .02, -9 + 2 * s, 0, 14, -8, 0, 4, 1, 40, -30); legs(p, [(.16, .42 + .02 * s, 78), (.10, .36, 84)], [(-.42, .16, 46), (-.50, .20, 50)])
def back(p, t): walk(p, 1 - t)
CL = dict(Idle=(6., idle), Walk=(1.05, walk), Trot=(.62, trot), Gallop=(.46, gallop), Jump=(1.2, jump), Backpedal=(1.15, back))
if __name__ == '__main__':
    for k, (s, fn) in CL.items(): G.clip(k, s, fn, 30 if s < 1.2 else 12)
    out = sys.argv[1]
    for c in COATS: g = G.save(out + f'/horse_{c}.glb', painter(c), 1024, None, name=f'horse_{c}')
    if len(sys.argv) > 2:
        P = lambda c, s: contact(__import__('glbkit').Glb(out + f'/horse_{c}.glb'), out + f'/_{c}.png', s, cols=5)
        P('chestnut', [('Idle', 0, 90, 5), ('Idle', .3, 40, 12), ('Idle', .75, 200, 20), ('Walk', 0, 90, 5), ('Walk', .3, 90, 5), ('Trot', .0, 90, 5), ('Trot', .3, 90, 5), ('Gallop', 0, 90, 5), ('Gallop', .2, 90, 5), ('Gallop', .4, 90, 5), ('Gallop', .6, 90, 5), ('Gallop', .8, 90, 5), ('Jump', 0, 90, 5), ('Idle', 0, 0, 5), ('Idle', 0, 180, 60)]); P('grey', [('Idle', 0, 60, 8), ('Idle', 0, 20, 8)]); P('black', [('Idle', 0, 60, 8), ('Idle', 0, 20, 8)])
