#!/usr/bin/env python3
"""The riding horse (Mounts, 2026-12-29), metres, y up, looks along +z.  python3 horse.py <models dir> [preview.png]
Three coats share the mesh: horse_chestnut, horse_grey, horse_black. Saddle top at 1.60 m over the ground (Horse_SADDLE in cl_mount.qc)."""
from giantkit import *
C = Clay(); G = Rig(); S = lambda t, k=1, ph=0: math.sin(2 * math.pi * (k * t + ph))
G.bone('Root', None, (0, 0, 0)); G.bone('Body', 'Root', (0, 1.28, 0)); G.bone('Hips', 'Body', (0, 1.32, -.36)); G.bone('Chest', 'Body', (0, 1.30, .38))
NP = [(0, 1.42, .58), (0, 1.62, .71), (0, 1.80, .84), (0, 2.02, 1.02)]; NK = ['N1', 'N2', 'N3']
for k, b in enumerate(NK): G.bone(b, NK[k - 1] if k else 'Chest', NP[k])
G.bone('Head', 'N3', NP[3]); G.pair('Ear', 'Head', (.052, 2.135, 1.045))
TP = [(0, 1.49, -.83), (0, 1.38, -.95), (0, 1.12, -1.03), (0, .82, -1.05), (0, .48, -1.03)]; TL = ['T1', 'T2', 'T3', 'T4']
for k, b in enumerate(TL): G.bone(b, TL[k - 1] if k else 'Hips', TP[k])
FA, FB, FC, FD = (.165, 1.06, .47), (.165, .64, .50), (.16, .20, .495), (.16, .10, .545); HA, HB, HC, HD = (.155, 1.20, -.47), (.19, .92, -.34), (.175, .575, -.72), (.17, .18, -.685)
G.pair('FArm', 'Chest', FA); G.pair('FCan', 'FArm.L', FB); G.pair('FHoof', 'FCan.L', FC)
G.pair('HLeg', 'Hips', HA); G.pair('HShin', 'HLeg.L', HB); G.pair('HCan', 'HShin.L', HC); G.pair('HHoof', 'HCan.L', HD)
# ---- the body, from its outlines: back and belly line, then how wide it is
z_, top, bot, wd = zip(*[(-.915, 1.30, 1.15, .06), (-.875, 1.41, 1.05, .125), (-.80, 1.505, 1.00, .185), (-.68, 1.575, .985, .232), (-.53, 1.612, .985, .268), (-.37, 1.605, .975, .276), (-.20, 1.568, .935, .280), (-.02, 1.548, .890, .288), (.15, 1.568, .860, .278), (.30, 1.620, .855, .245), (.44, 1.635, .875, .215), (.58, 1.58, .935, .200), (.69, 1.48, 1.02, .165), (.76, 1.37, 1.13, .10)])
C.loft([(0, (a + b) / 2, z, w, (a - b) / 2, (a - b) / 2) for z, a, b, w in zip(z_, top, bot, wd)], [('Hips', 0, 6.2), ('Body', 6.2, 8.2), ('Chest', 8.2, 13)], .10)
C.loft([(0, 1.37, .50, .185, .255, .27), (0, 1.49, .585, .160, .228, .235), (0, 1.645, .695, .128, .195, .192), (0, 1.815, .81, .104, .160, .168), (0, 1.965, .925, .088, .132, .152), (0, 2.065, 1.02, .076, .110, .122)], [('Chest', 0, .8), ('N1', .8, 2), ('N2', 2, 3.2), ('N3', 3.2, 5)], .12)   # front = the crest here
hd = lambda t: np.array([2.065, 1.10]) + t * unit((-.70, .714))
C.loft([(0, *hd(t), w, u, d) for t, w, u, d in ((-.04, .054, .060, .085), (.03, .082, .078, .130), (.10, .093, .084, .158), (.18, .092, .081, .160), (.26, .076, .073, .130), (.34, .061, .064, .098), (.42, .054, .058, .080), (.49, .057, .059, .077), (.545, .060, .058, .072), (.585, .052, .046, .058), (.61, .036, .028, .036))], 'Head', .055)
C.cap(TP[0], (0, 1.42, -.915), .050, .036, 'T1', .05)
i = len(C.P); pt = lambda t, u, x: np.array([x, *(hd(t) + u * np.array([.714, .70]))])
# head: brow, cheek with its ridge, nostril, lips, chin
C.ell(pt(.135, .045, .066), (.030, .034, .034), 'Head', .035); C.ell(pt(.09, -.065, .052), (.040, .078, .085), 'Head', .030); C.cap(pt(.19, .004, .074), pt(.35, .004, .047), .013, .009, 'Head', .030)
C.ell(pt(.540, .020, .042), (.022, .030, .032), 'Head', .025); C.ell(pt(.556, .022, .062), (.016, .020, .013), 'Head', .010, cut=True); C.ell(pt(.50, -.060, .018), (.026, .022, .032), 'Head', .025); C.cap(pt(.60, -.036, .020), pt(.48, -.030, .066), .006, .005, 'Head', .014, cut=True)
C.cap(pt(.135, .022, .104), pt(.158, .016, .102), .016, .016, 'Head', .016, cut=True)                    # the eye's place
C.cap(pt(.27, -.045, .100), pt(.41, -.036, .084), .014, .012, 'Head', .05, cut=True)
C.ell((.060, 2.190, 1.050), (.033, .068, .024), 'Ear.L', .02, rot(z=-10, y=24)); C.cap((.064, 2.215, 1.052), (.064, 2.280, 1.070), .018, .004, 'Ear.L', .03); C.ell((.068, 2.198, 1.083), (.018, .050, .022), 'Ear.L', .01, rot(z=-10, y=24), cut=True)
# shoulder blade, upper arm, chest, forearm
C.cap((.130, 1.44, .33), (.165, 1.23, .56), .075, .095, 'Chest', .10); C.ell((.165, 1.20, .37), (.075, .135, .125), 'Chest', .06); C.ell((.085, 1.20, .655), (.085, .125, .095), 'Chest', .05); C.cap((.262, 1.46, .36), (.285, 1.24, .455), .012, .012, 'Chest', .07, cut=True)
C.loft([(.160, 1.16, .46, .070, .110, .125), (.165, 1.05, .465, .074, .090, .108), (.167, .94, .480, .062, .070, .076), (.166, .82, .492, .052, .060, .058), (.165, .72, .498, .045, .050, .047), (.165, .655, .503, .050, .053, .047), (.165, .615, .500, .047, .050, .046), (.164, .565, .495, .036, .037, .042), (.163, .45, .493, .031, .031, .040), (.162, .31, .492, .031, .031, .041), (.161, .245, .492, .038, .038, .048), (.160, .205, .497, .041, .042, .052), (.160, .160, .522, .034, .034, .037), (.160, .120, .545, .040, .040, .042), (.160, .09, .558, .045, .046, .048)], [('FArm.L', 0, 5.3), ('FCan.L', 5.3, 11), ('FHoof.L', 11, 14)], .05)
C.ell((.185, .97, .515), (.040, .105, .050), 'FArm.L', .035); C.ell((.170, 1.09, .345), (.034, .050, .040), 'FArm.L', .045); C.ell((.165, .630, .452), (.022, .032, .016), 'FCan.L', .02)
# haunch, stifle, gaskin, hock
C.ell((.130, 1.36, -.52), (.140, .215, .27), 'Hips', .10); C.ell((.120, 1.17, -.69), (.105, .25, .150), 'Hips', .09); C.ell((.150, 1.00, -.645), (.085, .16, .105), 'HLeg.L', .09); C.ell((.150, 1.53, -.36), (.045, .050, .060), 'Hips', .09)
H_ = [(.145, 1.24, -.52, .110, .21, .235), (.160, 1.10, -.525, .118, .21, .235), (.172, .97, -.525, .104, .182, .195), (.177, .86, -.555, .081, .130, .135), (.178, .76, -.613, .061, .088, .084), (.177, .675, -.675, .045, .058, .054), (.175, .610, -.716, .043, .050, .056), (.174, .555, -.723, .043, .047, .052), (.173, .49, -.717, .036, .039, .043), (.172, .36, -.705, .032, .033, .042), (.171, .25, -.693, .037, .037, .047), (.170, .190, -.686, .042, .043, .053), (.170, .145, -.658, .035, .035, .038), (.170, .115, -.638, .041, .041, .043), (.170, .09, -.622, .046, .047, .049)]
C.loft(H_, [('HLeg.L', 0, 2.4), ('HShin.L', 2.4, 6), ('HCan.L', 6, 11), ('HHoof.L', 11, 14)], .07)
C.ell((.195, .95, -.375), (.050, .080, .050), 'HShin.L', .07); C.ell((.177, .625, -.768), (.021, .038, .018), 'HCan.L', .025); C.cap((.295, 1.20, -.66), (.285, .98, -.58), .012, .010, 'HLeg.L', .07, cut=True); C.cap((.320, 1.22, -.265), (.300, 1.05, -.265), .02, .02, 'Body', .10, cut=True)
C.cap((.190, 1.42, .70), (.118, 1.86, .965), .014, .010, 'N1', .08, cut=True)                             # the groove of the throat
C.mirror(i)
C.cap((0, 1.06, .815), (0, 1.38, .835), .014, .014, 'Chest', .07, cut=True)
def bump(X):                                                                # ribs, tendons, folds
    x, y, z = np.abs(X[:, 0]), X[:, 1], X[:, 2]; rib = np.exp(-((y - 1.18) / .16) ** 2) * np.exp(-((z + .02) / .22) ** 2); return .0022 * rib * np.sin(z * 2 * np.pi / .075 + y * 3) + .004 * (n3(X, 7., 9, 2) - .5)
if os.environ.get('HORSE_DRAFT'): v, f, n = C.mesh(.018, 9000, bump)
else: v, f, n = C.mesh(.0105, 11500, bump, lambda X: 1 + 5 * (X[:, 2] > 1.0) + 2. * (X[:, 1] < .75))
n_ = np.stack([C.field(v + e) - C.field(v - e) for e in np.eye(3) * .004], -1); n = n_ / np.linalg.norm(n_, axis=1, keepdims=True)
names, w = C.weights(v, .055); G.skin(v, f, names, w, 'skin', n)
if os.environ.get('HORSE_DRAFT'):
    sys.path.insert(0, '/tmp'); from head import view; c = np.array([0, 1.15, .28]); im = [view(v - c, n, np.zeros((len(v), 2)), f, np.full((2, 2, 3), 190.), -1.45, 1.45, -1.2, 1.25, 230, a) for a in (90, 40, 0, 180)]; h = np.array([0, 1.9, 1.3]); im += [view(v - h, n, np.zeros((len(v), 2)), f, np.full((2, 2, 3), 190.), -.42, .42, -.35, .45, 790, a) for a in (90, 40)]
    Image.fromarray(np.vstack([np.hstack([q[:563, :663] for q in im[k:k + 2]]) for k in (0, 2, 4)])).save('/tmp/hd.png'); sys.exit()
# ---- hooves, eyes, mane, tail, tack
def out(vf, c):                                                             # faces turned away from c
    v, f = np.asarray(vf[0], float), np.asarray(vf[1]); n = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]); return v, (f if (n * (v[f].mean(1) - c)).sum() > 0 else f[:, ::-1])
def march(o, d, far=.6, n=400): o = np.array(o, float); d = unit(d); T = np.linspace(.003, far, n); q = C.field(o + T[:, None] * d); return o + d * T[np.argmax(q > 0)] if (q > 0).any() else o + d * far
for (x, y, z), b in (((.160, .09, .556), 'FHoof.L'), ((.170, .09, -.624), 'HHoof.L')):
    N_ = 18; A = np.linspace(0, 2 * math.pi, N_, endpoint=False); R0 = []
    for h_, r_, fw in ((0, .068, .030), (.012, .0675, .028), (.085, .051, .004), (.098, .0525, 0), (.112, .046, -.004)): R0.append([[x + math.sin(a) * r_ * .93, h_ + (.012 * max(0, math.cos(a)) if h_ > .05 else 0), z + fw + math.cos(a) * r_ * (1.08 if math.cos(a) > 0 else .86)] for a in A])
    R0 = np.array(R0); v_ = np.concatenate([R0.reshape(-1, 3), [[x, 0, z + .03]]]); f_ = [t for i_ in range(4) for k in range(N_) for t in ((i_ * N_ + k, i_ * N_ + (k + 1) % N_, (i_ + 1) * N_ + (k + 1) % N_), (i_ * N_ + k, (i_ + 1) * N_ + (k + 1) % N_, (i_ + 1) * N_ + k))] + [(len(v_) - 1, (k + 1) % N_, k) for k in range(N_)]
    G.put(out((v_, f_), np.array([x, .05, z])), b, 'hoof', True, smooth=True)
ey = pt(.147, .018, .0755)
for m_ in (1, -1): q, g = ico(2); G.put((q * [.0205, .021, .0235] + ey * [m_, 1, 1], g), 'Head', 'eye', smooth=True)
R_ = np.random.RandomState(3)
def lock(P, wide, rows, e, o, part='hair', full=.010):                      # a strand: three points a row, the middle one raised; e: along its width, o: outwards
    L = np.array([[np.array(p) - np.array(e_) * w_, np.array(p) + unit(o_) * full * min(1, w_ / .02), np.array(p) + np.array(e_) * w_] for p, w_, e_, o_ in zip(P, wide, e, o)]); q, g = sheet(L); nn = np.zeros_like(q); fn = np.cross(q[g[:, 1]] - q[g[:, 0]], q[g[:, 2]] - q[g[:, 0]]); [np.add.at(nn, g[:, k], fn) for k in range(3)]; O = np.repeat(np.array([unit(o_) for o_ in o]), 3, 0)
    if (nn * O).sum() < 0: g = g[:, ::-1]; nn = -nn
    nn = nn / (np.linalg.norm(nn, axis=1, keepdims=True) + 1e-12) + .8 * O; nn /= np.linalg.norm(nn, axis=1, keepdims=True); W = np.zeros((len(q), len(G.B)))
    for i_, d in enumerate(rows):
        for b, x in d.items(): W[i_ * 3:i_ * 3 + 3, G.ix[b]] = x
    G.parts.append((q, g, W, part, nn))
NX = [np.array(p) for p in ((0, 1.40, .52), (0, 1.53, .615), (0, 1.66, .705), (0, 1.80, .80), (0, 1.95, .912), (0, 2.085, 1.035))]
def on(u): u = min(max(u, 0), .9999) * 5; k = int(u); return NX[k] * (1 - (u - k)) + NX[k + 1] * (u - k)
def nb(u): a = [('Chest', -.1), ('N1', .18), ('N2', .48), ('N3', .78), ('Head', 1.08)]; w_ = {b: max(0., 1 - abs(u - c) / .3) for b, c in a}; t_ = sum(w_.values()); return {b: x / t_ for b, x in w_.items() if x > 0}
crest = lambda u: march(on(u), (0, .62, -.785))
def side(y, z, m_):                                                         # the skin beside a place of the middle plane, None where there is no horse
    if C.field(np.array([[0., y, z]]))[0] > 0: return None
    return march((0, y, z), (m_, 0, 0))
for layer, (cnt, off, Lg) in enumerate(((17, .008, .30), (19, .020, .25))):
    for m_ in (1, -1):
        for k in range(cnt):
            u = .07 + .93 * (k + .5 + .35 * (R_.rand() - .5)) / cnt; top_ = crest(u); L = Lg * (.75 + .5 * R_.rand()) * (1 - .6 * max(0, .30 - u) / .23) * (1 - .35 * max(0, u - .85) / .15); dz = -.05 * R_.rand() - .035; P = []; x_ = .004
            for t in np.linspace(0, 1, 7):
                y = top_[1] - .012 - L * t ** 1.25; z = top_[2] + .012 + dz * t + .018 * math.sin(t * 5 + k * 1.7) * t; q = side(y, z, m_); x_ = max(x_ * .9 if q is None else abs(q[0]), .004); P.append([m_ * (x_ + off + .010 * math.sin(math.pi * t)), y + (.016 if t == 0 else 0), z])
            d = .036 + .012 * R_.rand(); wv = np.array([0, .45, .89]); lock(P, [d * .8, d, d, d * .95, d * .8, d * .5, .002], [nb(u)] * 7, [wv] * 7, [(m_ * (.15 + t), .9 - t, 0) for t in np.linspace(0, .85, 7)], full=.012)
for k in range(15):                                                         # along the crest itself, so that no skin shows between the two sides
    u = (k + .5) / 15; p = crest(u); q = crest(min(1, u + .07)); e = unit(q - p); lock([p + [-.034, -.020, 0], p + [-.018, .010, 0], p + [0, .020 + .006 * R_.rand(), 0], p + [.018, .010, 0], p + [.034, -.020, 0]], [.050] * 5, [nb(u)] * 5, [e] * 5, [(-1, .4, 0), (-.5, .8, 0), (0, 1, 0), (.5, .8, 0), (1, .4, 0)], full=.004)
for k, x in enumerate((-.034, -.017, 0, .017, .034, -.008, .010)):          # forelock
    P = []; L = .20 + .07 * R_.rand()
    for t in np.linspace(0, 1, 6): a = hd(-.035 + L * t); q = march((x * (.5 + .7 * t), a[0], a[1]), (0, .714, .70), .3); P.append(q + np.array([0, .714, .70]) * (.006 + .006 * (k % 2) + .012 * math.sin(math.pi * t)))
    lock(P, [.017, .020, .019, .016, .010, .001], [{'Head': 1.}] * 6, [(1, 0, 0)] * 6, [(x * 8, .714, .70)] * 6, full=.006)
TT = np.array([np.array(p) for p in TP]); TT = np.vstack([TT, [0, .33, -1.00]]); tb = [{'T1': 1.}, {'T1': .6, 'T2': .4}, {'T2': .7, 'T3': .3}, {'T3': .7, 'T4': .3}, {'T4': 1.}, {'T4': 1.}]; tr_ = [.036, .062, .085, .088, .060, .022]
for layer, (cnt, kr) in enumerate(((11, .72), (13, 1.))):
    for k in range(cnt):
        a = (k + .5 * layer + .3 * R_.rand()) * 2 * math.pi / cnt; o = np.array([math.cos(a), .15, math.sin(a)]); e = np.array([-math.sin(a), 0, math.cos(a)]); sh = .8 + .3 * R_.rand(); wob = .012 * (R_.rand(6) - .5)
        P = [TT[i_] * [1, 1, 1] + o * tr_[i_] * kr + e * wob[i_] + ([0, .16 * (1 - sh) * i_ / 2.5, 0]) for i_ in range(6)]; lock(P, [x * 2.6 / cnt * 1.35 + .004 for x in tr_[:5]] + [.002], tb, [e] * 6, [o] * 6, full=.010)
def cloth(z0, z1, half, off, part, nz=8, nx=14, bone=None, rag=0, both=False):    # wraps the back, out along the body's round; z0, z1: functions of -1..1 across
    P = np.zeros((nz, nx, 3))
    for j_, a in enumerate(np.linspace(-half, half, nx)):
        for i_, t in enumerate(np.linspace(0, 1, nz)): c_ = a / half; z = z0(c_) * (1 - t) + z1(c_) * t; q = march((0, 1.24, z), (math.sin(a), math.cos(a), 0)); d = np.array([math.sin(a), math.cos(a), 0]); P[i_, j_] = q + d * (off + rag * abs(c_) ** 3)
    q, g = out(sheet(P), np.array([0, 1.24, (z0(0) + z1(0)) / 2])); z = q[:, 2]; wc = np.clip((z - .14) / .2, 0, 1) * .5; wh = np.clip((-.24 - z) / .2, 0, 1) * .5; G.put((q, g), [('Body', 1 - wc - wh), ('Chest', wc), ('Hips', wh)], part, smooth=True); return P
k_ = lambda a: lambda c: a
BL = cloth(lambda c: -.43 - .07 * abs(c) ** 2, k_(.29), 1.50, .012, 'blanket', 11, 27, rag=.012)
for s_ in (0, -1):                                                          # fringe
    E_ = BL[:, s_]; m_ = np.sign(E_[0, 0])
    for t in np.linspace(.02, .98, 26): x = t * (len(E_) - 1); a = int(x); p = E_[a] * (1 - x + a) + E_[min(a + 1, len(E_) - 1)] * (x - a); lock([p + [0, .006, 0], p + [m_ * .006, -.028, 0], p + [m_ * .002, -.062, .004 * (R_.rand() - .5)]], [.0125, .014, .009], [{'Body': 1.}] * 3, [(0, 0, 1)] * 3, [(m_, 0, 0)] * 3, 'fringe', .004)
cloth(lambda c: -.215 + .10 * abs(c) ** 3, lambda c: .20 - .02 * abs(c) - .09 * max(0, abs(c) - .8) * 5 * .5, 1.22, .032, 'leather', 9, 23, rag=.006)   # flaps
S_ = Clay(); S_.ell((0, 1.578, -.03), (.128, .036, .21), 'Body', .05)                                                                                   # seat, cantle, pommel
for m_ in (1, -1): S_.cap((0, 1.668, -.225), (m_ * .125, 1.60, -.175), .026, .030, 'Body', .05); S_.cap((0, 1.690, .172), (m_ * .085, 1.585, .150), .026, .032, 'Body', .05); S_.cap((m_ * .10, 1.60, -.16), (m_ * .09, 1.585, .14), .022, .024, 'Body', .05)
S_.ell((0, 1.712, .185), (.028, .024, .026), 'Body', .03); sv, sf, sn = S_.mesh(.010, 1500); G.skin(sv, sf, ['Body'], np.ones((len(sv), 1)), 'seat', sn)
def strap(pts, o_, wide, bone, part='strap', off=.008, lift=None):          # a band along places on the skin; o_: where from, wide: half width (vector per place)
    P = np.array([[p + unit(p - o) * off - w_, p + unit(p - o) * (off + .004), p + unit(p - o) * off + w_] for p, o, w_ in zip(pts, o_, wide)]); q, g = out(sheet(P), np.mean(o_, 0)); G.put((q, g), bone, part, smooth=True); return q
A = np.linspace(1.15, 2 * math.pi - 1.15, 26); pp = [march((0, 1.22, .12), (math.sin(a), math.cos(a), 0)) for a in A]; strap(pp, [(0, 1.22, .12)] * 26, [(0, 0, .034)] * 26, 'Body')       # girth
A = np.linspace(-2.15, 2.15, 35); pp = []; oo = []
for a in A: y = 1.20 + .15 * (abs(a) / 1.75) ** 1.6; o = np.array([0, y, .42]); pp.append(march(o, (math.sin(a), 0, math.cos(a)))); oo.append(o)
bw = np.clip((np.abs(np.repeat(A, 3)) - 1.25) / .5, 0, 1); strap(pp, oo, [(0, .024, 0)] * 35, [('Chest', 1 - bw), ('Body', bw)])                                                        # breast collar
for a in (0, -.62, .62): y = 1.20 + .15 * (abs(a) / 1.75) ** 1.6; d = np.array([math.sin(a), 0, math.cos(a)]); p = march((0, y, .42), d) + d * .012; q, g = ico(2); x = np.array([d[2], 0, -d[0]]); q = p + q[:, :1] * x * (.040 if a == 0 else .024) + q[:, 1:2] * np.array([0, 1, 0]) * (.040 if a == 0 else .024) + q[:, 2:] * d * .012; G.put(out((q, g), p), 'Chest', 'gold', smooth=True)
G.put(curve([(.31, 1.40, .03), (.342, 1.20, .035), (.345, .98, .04)], [.012] * 3, 6), 'Body', 'strap', True); G.put(curve([(.30, .86, .04), (.30, .955, .04), (.345, .985, .04), (.39, .955, .04), (.39, .86, .04), (.345, .85, .04), (.30, .86, .04)], [.010] * 7, 6), 'Body', 'iron', True)
def ring(t, tilt, w_=.012, part='strap', a0=0, a1=2 * math.pi, n_=25):      # a strap round the head at t
    c = np.array([0, *(hd(t) + np.array([.714, .70]) * -.03)]); ax_ = unit(np.array([0, -.70, .714]) + np.array([0, .714, .70]) * tilt); x = np.array([1., 0, 0]); y = np.cross(ax_, x); y *= np.sign(y[1]); P = [march(c, x * math.sin(a) + y * math.cos(a), .3) for a in np.linspace(a0, a1, n_)]; strap(P, [c] * n_, [ax_ * w_] * n_, 'Head', part, .005)
ring(.385, 0); ring(.045, -.12, a0=-1.36, a1=1.36, n_=17); ring(.088, .10, .010, a0=-1.25, a1=1.25, n_=15)
for m_ in (1, -1):
    P = [march((0, *(hd(t) + u * np.array([.714, .70]))), (m_, 0, 0), .2) for t, u in ((.045, .018), (.12, -.022), (.20, -.030), (.30, -.028), (.385, -.026), (.465, -.024))]; strap(P, [p * [0, 1, 1] for p in P], [np.array([0, .714, .70]) * .009] * 6, 'Head'); p = P[-1] + [m_ * .008, 0, 0]
    q, g = curve([p + np.array([m_ * .002, math.cos(a) * .024, math.sin(a) * .024]) for a in np.linspace(0, 2 * math.pi, 13)], [.0045] * 13, 5); G.put((q, g), 'Head', 'iron', smooth=True); p4 = P[4] + [m_ * .009, 0, 0]; q, g = ico(1); G.put((q * .013 + p4, g), 'Head', 'gold', smooth=True)
bit = march((0, *(hd(.465) - .024 * np.array([.714, .70]))), (1, 0, 0), .2) + [.010, -.02, -.01]
RP = [bit, (.135, 1.66, 1.20), (.20, 1.64, .88), (.155, 1.70, .52), (.045, 1.79, .30)]; q, g = curve(RP, [.008] * 5, 6); zz = q[:, 2]; wh = np.clip((zz - .88) / .45, 0, 1); wn = np.clip((zz - .35) / .5, 0, 1) * (1 - wh); G.put((q, g), [('Head', wh), ('N2', wn), ('Body', 1 - wh - wn)], 'strap', True, smooth=True)
# ---- paint
c8 = lambda *c: np.array(c) / 255.
COATS = dict(chestnut=(((44, 17, 8), (112, 50, 22), (172, 92, 44)), ((62, 36, 18), (150, 102, 56), (212, 170, 110)), 1, (112, 18, 22)), grey=(((88, 90, 97), (160, 161, 166), (222, 221, 218)), ((92, 92, 98), (176, 175, 174), (236, 232, 224)), 0, (28, 52, 104)), black=(((9, 8, 9), (30, 28, 30), (78, 74, 78)), ((6, 6, 7), (20, 19, 22), (62, 60, 66)), 0, (70, 24, 92)))
def painter(coat):
    body, hair, blaze, cloth_ = COATS[coat]; rp = lambda s, L: ramp(np.clip(s, 0, 1), [(0, c8(*L[0])), (.5, c8(*L[1])), (1, c8(*L[2]))])
    def paint(part, X, N):
        n1 = n3(X, 3.2, 1); n2 = n3(X, 16., 2, 3); up = N[:, 1]; ax_ = np.abs(X[:, 0])
        if part == 'skin':
            o = ao(C, X, N, (.012, .03, .07, .14)); leg = np.clip((.95 - X[:, 1]) / .15, 0, 1); nk = np.clip((X[:, 2] - .6) / .2, 0, 1) * (1 - leg); Y = X @ np.array([[1, 0, 0], [0, .8, -.6], [0, .6, .8]]); coatn = (n3(X * [1, 1, .16], 95., 6, 2) * (1 - leg) * (1 - nk) + n3(X * [1, .16, 1], 95., 7, 2) * leg + n3(Y * [1, .16, 1], 95., 8, 2) * nk)
            fold = np.clip((.02 - C.field(X + N * .02)) / .02, 0, .6); ridge = np.clip((C.field(X - N * .02) + .02) / .02, 0, .5); s = .30 + .30 * n1 + .16 * n2 + .22 * (coatn - .5) + .15 * np.clip(up, -.7, 1) + .09 * np.clip((X[:, 1] - 1.) / .6, -1, .6) + .28 * ridge - .5 * fold
            if coat == 'grey': a, b, _ = cells3(X + .02 * n2[:, None], 12.5, 4); s = s + np.clip(.34 - a, -.16, .22) * 1.15 * np.clip((X[:, 1] - .85) * 3, 0, 1) * np.clip((.75 - X[:, 2]) * 3, 0, 1)
            if coat == 'chestnut': a, b, _ = cells3(X + .02 * n2[:, None], 13., 4); s = s + np.clip(.30 - a, -.1, .2) * .28 * (np.abs(X[:, 2] + .5) < .35)
            col = rp(s, body); low = np.clip((.66 - X[:, 1]) / .26, 0, 1)
            if coat == 'chestnut': sock = np.clip((.34 + .07 * (n2 - .5) + .05 * (n3(X * [1, .3, 1], 50., 3, 2) - .5) - X[:, 1]) / .03, 0, 1) * ((X[:, 2] < 0) | (X[:, 0] > 0)); col = col * (1 - .45 * low)[:, None]; col = col * (1 - sock)[:, None] + c8(214, 204, 190) * (.62 + .35 * n2 + .2 * coatn)[:, None] * sock[:, None]
            else: col = col * (1 - (.62 if coat == 'grey' else .25) * low)[:, None]
            q_ = X[:, 1:] - hd(0); t_ = q_ @ unit((-.70, .714)); head = X[:, 2] > 1.10
            if blaze: q = head * np.clip((.021 + .012 * np.clip((.16 - t_) / .12, -.4, 1) + .012 * (n2 - .5) - ax_) / .006, 0, 1) * np.clip((N @ np.array([0, .714, .70]) - .25) * 5, 0, 1) * np.clip((t_ - .03) / .03, 0, 1); col = col * (1 - q)[:, None] + c8(222, 214, 202) * (.8 + .25 * coatn)[:, None] * q[:, None]
            mz = np.clip((t_ - .47) / .07, 0, 1) * head; col = col * (1 - .78 * mz)[:, None] + c8(46, 37, 39) * (.78 * mz * (.8 + .5 * n2))[:, None]
            no = np.linalg.norm((np.stack([ax_, X[:, 1], X[:, 2]], 1) - pt(.556, .022, .060)) / [.016, .020, .020], axis=1); col = col * (1 - .85 * np.clip((1.15 - no) / .4, 0, 1))[:, None]
            e_ = np.linalg.norm(np.stack([ax_, X[:, 1], X[:, 2]], 1) - ey, axis=1); col = col * (1 - .75 * np.clip((.036 - e_) / .010, 0, 1))[:, None]; ear = (X[:, 1] > 2.14) & (N[:, 2] > .2) & (np.abs(X[:, 2] - 1.06) < .05); col[ear] *= .45
            return col * (.34 + .74 * o ** 1.15)[:, None]
        if part == 'hair':
            st = n3(X * [1, .05, 1], 120., 5, 2); s = .22 + .62 * st + .25 * (n1 - .3) + .10 * np.clip(up, -1, 1); return rp(s, hair) * (.62 + .5 * np.clip((C.field(X) + .004) / .03, 0, 1))[:, None]
        if part == 'eye': q = X - ey * np.sign(X[:, :1]) ** [1, 0, 0]; l = (np.stack([ax_, X[:, 1], X[:, 2]], 1) - ey) / .022; col = np.tile(c8(38, 20, 12), (len(X), 1)); col[np.abs(l[:, 1]) < .34] *= .25; g_ = np.linalg.norm(l - unit((.72, .55, .42)), axis=1) < .24; col[g_] = c8(235, 235, 240); return col
        if part == 'hoof': s = .25 + .5 * n3(X * [1, 9, 1], 14., 4, 3) + .3 * n2 - .5 * (X[:, 1] < .012); col = ramp(np.clip(s, 0, 1), [(0, c8(20, 17, 15)), (1, c8(98, 84, 68))]); return col * (1 - .4 * (X[:, 1] > .094))[:, None]
        if part == 'blanket':
            a = np.arctan2(ax_, X[:, 1] - 1.24) / 1.50; z0 = -.43 - .07 * np.clip(a, 0, 1) ** 2; edge = np.minimum(np.minimum(X[:, 2] - z0, .29 - X[:, 2]), (1 - a) * .50); weave = .5 + .25 * np.sin(X[:, 2] * 900) + .25 * np.sin(np.hypot(X[:, 0], X[:, 1]) * 900)
            gold = ((edge > .018) & (edge < .030)) | ((edge > .074) & (edge < .080)); u = (X[:, 2] * 1. + .9 * X[:, 1]); dia = (edge > .034) & (edge < .070) & (np.abs(((X[:, 2] + X[:, 1]) * 22) % 1 - .5) + np.abs((edge - .052) / .036) < .42); col = c8(*cloth_) * (.55 + .55 * n2 + .22 * weave)[:, None]; col[edge < .018] *= .55
            m = gold | dia; col[m] = (c8(196, 150, 66) * (.62 + .35 * n2 + .25 * weave)[:, None])[m]; return col * (1 - .35 * n3(X, 5., 12, 3) * a)[:, None]
        if part == 'fringe': return c8(188, 142, 62) * (.45 + .6 * n3(X * [1, .1, 1], 140., 5, 2) + .2 * n2)[:, None]
        if part == 'leather': a = np.arctan2(ax_, X[:, 1] - 1.24) / 1.22; z0 = -.215 + .10 * a ** 3; z1 = .20 - .02 * a; e_ = np.minimum(np.minimum(X[:, 2] - z0, z1 - X[:, 2]), (1 - a) * .45); col = ramp(np.clip(.45 * n1 + .6 * n2, 0, 1), [(0, c8(36, 17, 9)), (1, c8(104, 56, 28))]); st = (np.abs(e_ - .016) < .0028) & (((X[:, 2] + X[:, 1]) * 60) % 1 < .6); col[e_ < .008] *= .6; col[st] = c8(170, 130, 84); return col
        if part == 'seat': s = .30 * n1 + .45 * n2 + .35 * np.clip(up, 0, 1); col = ramp(np.clip(s, 0, 1), [(0, c8(38, 18, 9)), (.6, c8(106, 58, 29)), (1, c8(150, 92, 50))]); rim = np.abs(np.abs(X[:, 2] + .025) - .165) < .004; col[rim & (up > .2)] *= .5; return col
        lo, hi = dict(strap=((26, 14, 8), (88, 50, 27)), iron=((60, 62, 68), (176, 178, 184)), gold=((92, 58, 18), (232, 186, 92)))[part]; return ramp(np.clip(.45 * n1 + .45 * n2 + .22 * up, 0, 1), [(0, c8(*lo)), (1, c8(*hi))])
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
    body(p, t, -.075 + .055 * S(t, 1, .30), 6.0 * S(t, 1, .62), 0, 16 + 9 * S(t, 1, .30), -6 - 4 * S(t, 1, .30), 0, 4, 2, 27, -38); legs(p, [(z + .06, y, a) for z, y, a in F], [(z + .08, y, a) for z, y, a in H])
def jump(p, t):                                                             # held in the air (loops slowly)
    s = S(t); body(p, t, .02, -9 + 2 * s, 0, 14, -8, 0, 4, 1, 24, -30); legs(p, [(.16, .42 + .02 * s, 78), (.10, .36, 84)], [(-.42, .16, 46), (-.50, .20, 50)])
def back(p, t): walk(p, 1 - t)
CL = dict(Idle=(6., idle), Walk=(1.05, walk), Trot=(.62, trot), Gallop=(.46, gallop), Jump=(1.2, jump), Backpedal=(1.15, back))
if __name__ == '__main__':
    for k, (s, fn) in CL.items(): G.clip(k, s, fn, 30 if s < 1.2 else 12)
    out = sys.argv[1]
    for c in COATS: g = G.save(out + f'/horse_{c}.glb', painter(c), 2048, None, 86, name=f'horse_{c}', pad=3, dens=lambda X: 1 + .7 * (X[:, 2] > 1.08) * (X[:, 1] > 1.55))
    if len(sys.argv) > 2:
        P = lambda c, s: contact(__import__('glbkit').Glb(out + f'/horse_{c}.glb'), out + f'/_{c}.png', s, cols=5)
        P('chestnut', [('Idle', 0, 90, 5), ('Idle', .3, 40, 12), ('Idle', .75, 200, 20), ('Walk', 0, 90, 5), ('Walk', .3, 90, 5), ('Trot', .0, 90, 5), ('Trot', .3, 90, 5), ('Gallop', 0, 90, 5), ('Gallop', .2, 90, 5), ('Gallop', .4, 90, 5), ('Gallop', .6, 90, 5), ('Gallop', .8, 90, 5), ('Jump', 0, 90, 5), ('Idle', 0, 0, 5), ('Idle', 0, 180, 60)]); P('grey', [('Idle', 0, 60, 8), ('Idle', 0, 20, 8)]); P('black', [('Idle', 0, 60, 8), ('Idle', 0, 20, 8)])
