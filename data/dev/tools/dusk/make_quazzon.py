#!/usr/bin/env python3
"""Quazzon the Firebeard (quazzon_m, burning; quazzon_out_m, after the last night: the same with a plain grey beard) and Renfield (renfield_m).
python3 -B make_quazzon.py [names ...] [--out dir]     Workshop: drac_workshop.py; face, hair, hands, acting with fingers: make_dracula.py"""
import os, sys
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_dracula import *
QK = 1.06
def quaz_mesh():
    base = Rig.of('lumberjack_m'); hp0 = base.p('Head'); G = man(dict(hips=(0, .93, 0), spine=(0, 1.02, 0), spine1=(0, 1.14, -.01), spine2=(0, 1.29, -.02), neck=(0, 1.475, -.045), head=(0, 1.545, -.03), shoulder=(.10, 1.455, -.04), arm=(.272, 1.415, -.04), fore=(.470, 1.190, -.04), wrist=(.648, .987, -.04), thigh=(.115, .90, 0), knee=(.137, .49, .01), ankle=(.137, .105, -.03), toe=(.158, .03, .11)), .215, (0, 1.625, .02)); hp = G.p('Head'); H = lambda q: (np.array(q, float) - hp0) * QK + hp; P = []; G.H = H
    # ---- head: the lumberjack's strong face, older and scarred
    F = Face(base, lo=(-.125, 1.54, -.15), hi=(.125, 1.835, .175), h=.0012); g = F.groove
    g([(-.050, 1.752, .098), (-.044, 1.722, .108), (-.050, 1.695, .100), (-.062, 1.668, .088)], .0026, .0022, False); g([(.020, 1.672, .118), (.040, 1.660, .108), (.056, 1.655, .090)], .0020, .0014, False)
    for y, w in ((1.742, .036), (1.753, .040)): g([(-w, y - .003, .10), (0, y, .118), (w, y - .003, .10)], .0018, .0010, False)
    for dy in (.004, -.003, -.009): g([(.056, 1.697 + dy * .5, .085), (.072, 1.698 + dy * 1.8, .068)], .0014, .0010)
    F.ell((0, 1.683, .122), (.0105, .013, .012), .008, both=False)
    g_ = F.grid(QK, hp0, hp); src = F.src; src.t = cKDTree((src.X - hp0) * QK + hp); F.D = None
    def Wh(v): t = sm(hp[1] - .055, hp[1] + .03, v[:, 1] + .3 * v[:, 2]); W = np.zeros((len(v), len(G.names))); j = sm(H((0, 1.668, 0))[1], H((0, 1.640, 0))[1], v[:, 1]) * sm(.02, .06, v[:, 2]) * t; W[:, G.ix['Jaw']] = j; W[:, G.ix['Head']] = t - j; W[:, G.ix['Neck']] = 1 - t; return W
    q = fromgrid(G, g_, 3400, Wh, 'face', [(H((0, 1.69, .10)), .08, 2.0)], 2.4); q.src_ = src; P.append(q)
    # ---- the beard: a wall of locks, two braids with silver rings, all on strings of bones
    J0 = H((0, 1.655, .075)); bx = .078; ln = {n: [V(m * (bx + .010 * k), J0[1] - .03 - .118 * k, J0[2] + .005 + (.05, .085, .095, .10, .10)[k] * (.8 if m else 1)) for k in range(5)] for n, m in (('B', 0), ('BL', 1), ('BR', -1))}; chest = []
    for a, b, r, oa, ob in (('Spine2', 'Spine1', .150, (0, .02, .040), (0, -.02, .070)), ('Spine1', 'Hips', .165, (0, 0, .070), (0, .05, .045))): G.cap(a, b, r, oa, ob); chest.append(len(G.caps) - 1)
    for n in ln: G.chain(n, 'Jaw', ln[n], .055, .8, 1.8, .03, chest)
    G.tie('B', 'BL'); G.tie('B', 'BR'); R = np.random.default_rng(3); L = Locks('Jaw', 'beard'); y0 = J0[1]
    def bb(c): k = int(np.clip(math.floor((y0 - .03 - c[1]) / .118 + .30), -1, 3)); n = 'BL' if c[0] > .046 else 'BR' if c[0] < -.046 else 'B'; return 'Jaw' if k < 0 else f'{n}{k}'
    L.C.ell(J0 + [0, -.03, -.045], (.090, .062, .070), 'Jaw', k=.01)
    for row, (r0, n, d0, up) in enumerate(((.92, 11, 0., .0), (1.02, 12, .012, -.012), (1.10, 10, .024, -.030))):
        for i in range(n):
            a = -1 + 2 * (i + .5) / n; ph = a * 1.5; x, z = .093 * math.sin(ph) * r0, J0[2] - .060 + .074 * math.cos(ph) * r0; l = (.41 - .17 * abs(a) ** 1.4) * (1 - .20 * row) * R.uniform(.88, 1.1); s_ = R.uniform(-1, 1); L.add([(x * .96, y0 + .014 + up + .050 * abs(a) ** 1.5, z), (x * 1.10, y0 - .035 + up, z + .016 + d0), (x * 1.18 + .010 * s_, y0 - l * .35, z + .034 + d0), (x * 1.02 + .014 * s_, y0 - l * .72, z + .046 + d0 * .6), (x * .74 - .018 * s_, y0 - l, z + .050), (x * .74 - .030 * s_, y0 - l - .035, z + .068)], [.012, .020, .024, .020, .010, .0012], .62, side=(math.cos(ph), 0, -math.sin(ph)), bone=bb, k=.004, n=12)
    for m in (1, -1):                                                       # braids
        for st in range(3):
            q = []
            for t in np.linspace(0, 1, 30): c = V(m * (.056 + .026 * t), y0 - .06 - .40 * t, J0[2] + .050 + .060 * t - .035 * t * t); w = t * 2 * math.pi * 3.2 + st * 2 * math.pi / 3; q.append(c + V(math.cos(w) * .0165, 0, math.sin(2 * w) * .0085) * (1 - .35 * t))
            L.add(q, [.013, .0135, .012, .010], .9, bone=bb, k=.002, n=30)
        e = V(m * .082, y0 - .46, J0[2] + .075)
        for k in range(5): a = k * 1.256; L.add([e, e + [.012 * math.cos(a), -.03, .012 * math.sin(a)], e + [.020 * math.cos(a), -.068, .020 * math.sin(a) + .008]], [.010, .010, .001], .8, bone=bb, n=6)
        P.append(rigid(G, lathe([(.017, -.012), (.021, -.010), (.021, .010), (.017, .012)], 10, e + [0, .004, 0]), 'BL3' if m > 0 else 'BR3', 'silver', 1.3, back=True))
    for k in range(4): q = k / 3; L.both([H((.002, 1.672 - .003 * k, .127)), H((.018, 1.669 - .003 * k, .130 - .002 * k)), H((.036, 1.655 - .005 * k, .116)), H((.052, 1.634 - .007 * k, .100)), H((.066 + .005 * k, 1.612, .094)), H((.086 + .006 * k, 1.602 + .008 * k, .092))], np.array([.6, 1.1, 1.2, 1.1, .8, .1]) * (.0100 - .0012 * k), flat=.8, side=(0, 1, 0), bone='Head' if k < 2 else 'Jaw', k=.0025, n=12)
    P.append(even(clay(G, L.C, .0032, 4400, .03, 4, dens=1.35))); G.locks = {'beard': L}; E_ = Locks('Head', 'brows')
    for x0, dx, dy in ((.008, .016, .003), (.020, .017, .004), (.034, .016, .001), (.046, .013, -.005)): E_.both(  # both brows, the scar runs through one (Jeremy, 2026-12-28)
        [H((x0, 1.7052 + .10 * x0, .1225 - .42 * x0)), H((x0 + dx * .5, 1.7087 + .10 * x0 + dy * .6, .1255 - .47 * x0)), H((x0 + dx, 1.7077 + .10 * x0 + dy, .121 - .57 * x0))], [.0050, .0056, .0006], flat=.7, side=(0, 1, 0), k=.003, n=6)
    P.append(clay(G, E_.C, .002, 240, .02, 0, dens=1.6)); G.locks['brows'] = E_
    # ---- body, coat, boots
    C = Clay('Spine2', 'coat', .04); C.ell((0, 1.335, -.015), (.245, .185, .165), 'Spine2'); C.ell((0, 1.40, -.055), (.235, .115, .130), 'Spine2'); C.ell((0, 1.125, .015), (.226, .185, .180), 'Spine1', k=.06); C.ell((0, .955, .005), (.220, .125, .175), 'Hips', k=.05); C.cap((0, 1.44, -.05), (0, 1.53, -.05), .105, .085, 'Neck', k=.03); i0 = len(C.o); A, E, Wr = G.p('LeftArm'), G.p('LeftForeArm'), G.p('LeftHand'); f = unit(Wr - E); ua = unit(E - A)
    C.cap((.07, 1.445, -.045), A + [-.01, .004, 0], .095, .100, 'LeftShoulder', k=.05); C.cap(A, E, .093, .074, 'LeftArm', k=.03); C.cap(E, Wr - f * .03, .074, .062, 'LeftForeArm', k=.02); C.cap(E + f * .155, Wr - f * .035, .074, .080, 'LeftForeArm', 'cuffc', k=.004)
    for a_ in (.02, .055, .09): C.ell(A + ua * a_ + [.004, .012, 0], (.112 - .1 * a_, .022, .112 - .1 * a_), 'LeftArm', 'cape', k=.008, R=np.stack([unit(V(-ua[1], ua[0], 0)), ua, V(0, 0, 1)], 1))
    C.cap(G.p('LeftUpLeg') + [.004, .02, 0], G.p('LeftLeg'), .118, .082, 'LeftUpLeg', 'pants', k=.03); C.cap(G.p('LeftLeg') + [0, -.02, 0], G.p('LeftFoot') + [0, .03, 0], .084, .064, 'LeftLeg', 'boot', k=.02); C.ell(G.p('LeftLeg') + [.004, -.13, -.015], (.078, .11, .080), 'LeftLeg', 'boot', k=.03)
    for dy in (-.045, -.16, -.27): C.ring(G.p('LeftLeg') + [0, dy, -.004], (.087 + .02 * dy, .088 + .02 * dy), .006, .014, 'LeftLeg', 'strap', k=.002)
    ft, to = G.p('LeftFoot'), G.p('LeftToeBase'); C.cap(ft + [0, -.02, -.02], to + [0, .025, 0], .062, .052, 'LeftFoot', 'boot', k=.03); C.cap(to + [0, .024, 0], to + [.010, .024, .085], .054, .040, 'LeftToeBase', 'boot', k=.02); C.mirror(i0); C.plane((0, .004, 0), (0, -1, 0), .004, 'boot'); b0 = Clay(); b0.o = [dict(o) for o in C.o]; fr = lambda x, y: surf(b0, x, y); bk = lambda x, y: surf(b0, x, y, sgn=-1); sb = lambda y: 'Spine2' if y > 1.22 else 'Spine1' if y > 1.03 else 'Hips'
    for m in (1, -1):
        q = [V(m * x, y, fr(m * x, y) + .003) for x, y in ((.052, 1.525), (.085, 1.44), (.108, 1.33), (.118, 1.20), (.120, 1.07), (.118, .96))]
        for a, b, ra, rb in zip(q, q[1:], (.020, .024, .021, .018, .017), (.024, .021, .018, .017, .017)): C.cap(a, b, ra, rb, sb((a + b)[1] / 2), 'lapel', k=.004)
    C.ring((0, 1.500, -.050), (.112, .108), .013, .052, 'Spine2', 'lapel', k=.006, slope=.32); C.ring((0, .985, .008), (.226, .180), .012, .030, 'Spine', 'strap', k=.003); z = fr(0, .985) + .012; [C.box((x, .985 + y, z), (a, b, .008), 'Spine', 'silver', k=.001, r=.004) for x, y, a, b in ((0, .028, .040, .007), (0, -.028, .040, .007), (.034, 0, .007, .034), (-.034, 0, .007, .034), (0, 0, .034, .005))]
    band = [(x, y, fr(x, y) + .004) for x, y in ((.20 - .40 * t, 1.47 - .47 * t) for t in np.linspace(0, 1, 13))]; back = [(x, y, bk(x, y) - .003) for x, y in ((.20, 1.47), (.10, 1.36), (0, 1.24), (-.10, 1.12), (-.20, 1.0))]
    for Q in (band, back):
        for a, b in zip(Q, Q[1:]): C.cap(a, b, .016, .016, sb((a[1] + b[1]) / 2), 'strap', k=.002)
    for m, x, y in ((1, .17, .93), (-1, -.19, .92)): C.box((x, y, fr(x, y) + .015), (.045, .050, .026), 'Hips', 'pouch', k=.004, r=.014, R=rot(y=m * 35))
    P.append(even(clay(G, C, .0040, 5400, .03, 5, dens=.95), .6)); G.coat = C
    for i in range(1, 12):                                                  # stakes and vials in the bandolier
        x, y, z = band[i]; b = sb(y)
        if i % 2: P.append(rigid(G, tube([(x - .012, y + .052, z + .016), (x, y, z + .022), (x + .012, y - .052, z + .016), (x + .020, y - .085, z + .008)], [.0085, .0105, .0085, .001], 6), b, 'silver', 1.2))
        else: P.append(rigid(G, lathe([(.001, -.034), (.013, -.030), (.015, -.010), (.013, .012), (.0065, .020), (.0065, .030), (.009, .032), (.009, .044), (.001, .046)], 8, (x, y, z + .022)), b, 'vial', 1.3))
    q = []                                                                  # a chain with little bells from the shoulder to the belt
    for t in np.linspace(0, 1, 23): x = -.17 + .05 * t + .06 * math.sin(math.pi * t); y = 1.42 - .43 * t; q.append((x, y, fr(x, y) + .012))
    v = tube(q, .0052 + .0018 * np.cos(np.arange(23) * math.pi), 5); w = np.zeros((len(v[0]), len(G.names))); k = sm(1.30, 1.10, v[0][:, 1]); w[:, G.ix['Spine2']] = 1 - k; w[:, G.ix['Spine1']] = k; P.append(Piece(v[0], v[1], w, 'silver', st=v[2], dens=1.1))
    for i in (4, 9, 14, 19): c = np.array(q[i]) + [0, -.020, .008]; P.append(rigid(G, lathe([(.014, -.013), (.012, -.004), (.008, .006), (.001, .011)], 8, c), sb(c[1]), 'silver', 1.2, back=True))
    C = Clay('LeftHand', 'glove', .01); finehand(G, C, 'glove', 1.45, -.02); w, d, pl, s_, h = G.hd; C.cap(w - d * .085, w - d * .01, .078, .056, 'LeftForeArm', 'glove', k=.006); C.mirror(); P.append(even(clay(G, C, .0028, 2200, .007, 1, dens=1.2)))
    # ---- skirts of the coat
    sk = [f'K{i}_' for i in range(9)]; ang = np.radians(np.linspace(24, 336, 9)); rad = lambda t: (.236 + .17 * t, .190 + .19 * t)
    def pl_(u, t, ex=0.): a_ = np.interp(u, range(9), ang); rx, rz = rad(t); w = 1 + .07 * t * math.cos(u * 2 * math.pi); return V(math.sin(a_) * (rx * w + ex), 1.00 - .70 * t - .02 * t * math.cos(u * 2 * math.pi), .006 + math.cos(a_) * (rz * w + ex))
    body = []
    for a_, b_, r in (('LeftUpLeg', 'LeftLeg', .118), ('LeftLeg', 'LeftFoot', .09), ('RightUpLeg', 'RightLeg', .118), ('RightLeg', 'RightFoot', .09)): G.cap(a_, b_, r); body.append(len(G.caps) - 1)
    for i, n_ in enumerate(sk): G.chain(n_, 'Hips', [pl_(i, t) for t in np.linspace(0, 1, 4)], .10, 1., 1.3, .015, body, (math.sin(ang[i]), 0, math.cos(ang[i])))
    for i in range(8): G.tie(sk[i], sk[i + 1])
    P.append(cloth(G, sk, 3, (33, 8), lambda u, t: pl_(u, t / 3), 'skirt', .8, top='Hips', back=False)); P.append(cloth(G, sk[::-1], 3, (33, 8), lambda u, t: pl_(8 - u, t / 3, -.007), 'skirtin', .45, top='Hips', back=False))
    # ---- the hat: a bone of its own, he takes it off to salute
    hc = H((0, 1.757, -.012)); G.bone('Hat', 'Head', hc); T = rot(x=-5); n = 26; a = np.arange(n) * 2 * math.pi / n; br = lambda r, y, w=0.: [hc + T @ V(math.sin(x) * r, y + w * (.028 * math.cos(2 * x) + .010 * math.cos(3 * x + 1)), math.cos(x) * r * 1.08) for x in a]
    q = sheet(np.array([br(.100, -.012), br(.160, -.018, .5), br(.225, -.022, 1.), br(.275, -.019, 1.5), br(.272, -.012, 1.5), br(.225, -.012, 1.), br(.165, -.006, .5), br(.112, .002), br(.110, .045), br(.104, .090), br(.093, .122), br(.070, .137), br(.045, .124), br(.004, .116)]), True); P.append(rigid(G, (q[0], q[1][:, ::-1], q[2]), 'Hat', 'hat', .9, crease=50)); q = sheet(np.array([br(.112, .035), br(.1185, .032), br(.1185, .010), br(.112, .004)]), True); P.append(rigid(G, (q[0], q[1], q[2]), 'Hat', 'strap', .9)); P.append(rigid(G, tube([hc + T @ V(.075, .012, .100), hc + T @ V(.098, .032, .085), hc + T @ V(.116, .068, .060)], [.0085, .0065, .001], 5), 'Hat', 'silver', 1.2))
    # ---- the hammer (head down, bone where the right hand holds it), his daughter's ribbon under its head
    hx = V(-.42, .92, .42); G.bone('Hammer', 'Root', hx); o = V(hx[0], 0, hx[2]); C = Clay('Hammer', 'iron', .004); C.box(o + [0, .105, 0], (.150, .088, .088), k=.002, r=.012); [C.box(o + [m * .128, .105, 0], (.030, .104, .104), k=.004, r=.014) for m in (1, -1)]; C.box(o + [0, .105, 0], (.046, .098, .098), 'Hammer', 'silver', k=.003, r=.008); C.cap(o + [0, .19, 0], o + [0, .235, 0], .040, .030, 'Hammer', 'silver', k=.004); C.cap(o + [0, .20, 0], o + [0, 1.055, 0], .0205, .0205, 'Hammer', 'shaft', k=.003); C.ell(o + [0, 1.068, 0], (.032, .024, .032), 'Hammer', 'silver', k=.004); [C.ring(o + [0, y, 0], (.0215, .0215), .005, .010, 'Hammer', 'silver', k=.002) for y in (.52, .74, 1.02)]; P.append(clay(G, C, .0032, 1400, .02, 0, dens=1.1, crease=40)); G.ham = o
    P.append(rigid(G, lathe([(.028, -.030), (.036, -.022), (.034, -.010), (.037, .002), (.034, .014), (.036, .024), (.028, .032)], 10, o + [0, .275, 0]), 'Hammer', 'ribbon', 1.6)); b = ico_(1); P.append(rigid(G, (b[0] * [.020, .018, .016] + o + [0, .275, .042], b[1]), 'Hammer', 'ribbon', 1.6))
    for m in (1, -1): P.append(rigid(G, tube([o + [0, .275, .044], o + [m * .040, .305, .056], o + [m * .066, .288, .056], o + [m * .040, .262, .052], o + [0, .275, .046]], .013, 5, .25), 'Hammer', 'ribbon', 1.6))
    for i, m in enumerate((1, -1)):
        pts = [o + [m * .008, .270, .048], o + [m * .030, .190, .110], o + [m * .040, .105, .118], o + [m * .036, .02, .118]]; G.chain(f'R{i}_', 'Hammer', pts, .02, .6, 2.6, .006, []); q = sheet(np.array([[x + V(s_ * .017, 0, .004 * math.sin(6 * t)) for s_ in (-1, 0, 1)] for t, x in zip(np.linspace(0, 1, 10), spline(pts, 10))])); W = np.zeros((30, len(G.names)))
        for r in range(10):
            t = r / 9 * 3; k = min(int(t), 2); e = t - k; x = (e - .7) / .6 if e > .7 and k < 2 else 0; W[r * 3:r * 3 + 3, G.ix[f'R{i}_{k}']] = 1 - x
            if x: W[r * 3:r * 3 + 3, G.ix[f'R{i}_{k + 1}']] = x
        P.append(Piece(q[0], q[1], W, 'ribbon', st=q[2], back=True, crease=80, dens=1.5))
    # ---- a vial and a mug: inside his belly unless a hand holds them
    G.bone('Vial', 'Root', (.8, .06, .6)); P.append(rigid(G, lathe([(.001, -.045), (.026, -.040), (.032, -.012), (.026, .014), (.011, .026), (.011, .044), (.015, .046), (.015, .062), (.001, .064)], 10, (.8, .06, .6)), 'Vial', 'vial', 1.3)); G.bone('Mug', 'Root', (.8, .07, .9)); P.append(rigid(G, lathe([(.001, -.060), (.048, -.060), (.050, .055), (.045, .055), (.043, .035), (.001, .033)], 12, (.8, .07, .9)), 'Mug', 'mug', 1.)); P.append(rigid(G, tube([(.8, .11, .945), (.8, .105, .990), (.8, .055, .995), (.8, .035, .948)], .008, 5), 'Mug', 'silver', 1.)); return G, P
OX = ((34, 10, 10), (92, 28, 26), (156, 70, 54)); SILVER = ((60, 62, 70), (150, 154, 166), (238, 242, 250))
def layer(s, name, C, seed, fn=p_leather, **o): m = s.is_(name); q = Skin('x', s.X, s.N); q.cv, q.cc = s.cv, s.cc; fn(q, *C, seed, **o); s.col = mix(s.col, q.col, m); s.rough = s.rough * (1 - m) + q.rough * m; s.metal = s.metal * (1 - m) + q.metal * m
def quaz_paint(G, out=False):
    H = G.H
    def fire(s, seed):
        X = s.X; L_ = G.locks[s.part]; a = strandv(L_, X, 60, seed); b = strandv(L_, X, 16, seed + 3); n = fbm(X * [1, .5, 1], 17, seed + 6, 3); t = np.clip(.40 + (a - .5) * .9 + (b - .5) * 1.4 + .1 * s.cv, 0, 1); s.hgt = (a - .5) * .0010 + (b - .5) * .0030; s.rough = np.full(s.n, .8)
        if out: s.col = ramp(np.clip(t - .3 * s.cc, 0, 1), (0, (58, 57, 60)), (.5, (142, 140, 142)), (1, (228, 224, 218))); s.glow = s.col * .03; return
        down = sm(1.66, 1.18, X[:, 1]); heat = np.clip(.30 + .95 * (b - .5) + 1.0 * (n - .5) + .45 * down + .35 * s.cc, 0, 1); s.col = ramp(np.clip(t * .7 + heat * .4, 0, 1), (0, (40, 10, 6)), (.4, (138, 34, 12)), (.75, (222, 96, 26)), (1, (255, 196, 96))); s.glow = ramp(heat, (.05, (22, 3, 1)), (.35, (110, 18, 3)), (.62, (214, 66, 8)), (.85, (255, 140, 30)), (1, (255, 214, 110))) * (.45 + .6 * a)[:, None]
    def paint(s):
        X, N, k = s.X, s.N, s.part
        if k == 'face':
            d, i = s.piece.src_.t.query(X, k=3); src = s.piece.src_.C[i].mean(1); x, y, z = ((X - H((0, 0, 0))) / QK).T; lum = grey(src); hair = sm(.42, .30, lum) * np.clip(sm(1.735, 1.76, y) + sm(.075, .05, z), 0, 1); beard = sm(1.672, 1.655, y); n = fbm(X, 40, 3, 4); s.col = src * [1.02, .90, .84] * (.94 + .24 * (n - .5))[:, None]; s.col = mix(s.col, c8(196, 96, 74), .22 * np.exp(-((np.abs(x) - .036) / .022) ** 2 - ((y - 1.675) / .016) ** 2) + .32 * np.exp(-(x / .014) ** 2 - ((y - 1.682) / .012) ** 2)); g_ = ramp(np.clip(lum * 2.4, 0, 1), (0, (52, 44, 42)), (.5, (134, 122, 116)), (1, (212, 204, 196))); s.col = mix(s.col, g_, np.maximum(hair, beard)); br = sm(.42, .30, lum) * sm(1.7005, 1.7030, y) * sm(1.744, 1.734, y) * (z > .07); s.col = mix(s.col, c8(200, 146, 122), br * .95)  # the lumberjack's own brows, both of them: his are the locks (2027-01-02; the shipped models were corrected by hand, the same way)
            m = sm(.0045, .0015, np.abs(x - np.interp(y, [1.665, 1.695, 1.722, 1.755], [-.063, -.050, -.044, -.050]))) * (y > 1.663) * (y < 1.757) * (z > .06); s.col = mix(s.col, c8(226, 156, 140), .75 * m); ex, ey = np.abs(x) - .0375, y - 1.6955; eye = sm(1.12, .92, np.sqrt((ex / .0125) ** 2 + (ey / .0052) ** 2)) * (z > .07); ir = np.hypot(ex, ey) / .0046; ec = ramp(ir, (0, (8, 8, 12)), (.42, (10, 12, 18)), (.52, (96, 150, 176)), (.9, (52, 92, 116)), (1.05, (20, 28, 36)), (1.2, (214, 200, 188))); ec = mix(ec, c8(255, 255, 255), sm(.0016, .0009, np.hypot(ex - .0016 * np.sign(x), ey - .0018))); s.col = mix(s.col, c8(70, 34, 26), .8 * sm(1.45, 1.15, np.sqrt((ex / .0125) ** 2 + ((ey - .0008) / .0056) ** 2)) * (z > .07)); s.col = mix(s.col, ec, eye); s.hgt = (n - .5) * .0006 * (1 - eye); s.rough = np.full(s.n, .6); s.glow = s.col * (.06 + .30 * eye)[:, None] + (0 if out else 1) * (sm(1.70, 1.655, y) * (z > .04) * .16)[:, None] * c8(255, 96, 24)
        elif k in ('beard', 'brows'): fire(s, 5)
        elif k == 'glove': p_leather(s, (26, 16, 11), (74, 48, 32), (132, 94, 62), 9)
        elif k == 'hat': p_leather(s, (20, 17, 17), (56, 47, 43), (116, 100, 86), 12); s.col = s.col * (.85 + .4 * fbm(X, 12, 4, 3))[:, None]
        elif k == 'silver': p_steel(s, *SILVER, 3, .7, 0, .5, .28, .5); s.glow = s.col * .05
        elif k == 'vial': c = np.where((np.sin(np.round(X[:, 0] * 14) * 2.1) > 0)[:, None], c8(255, 170, 50), c8(90, 230, 255)); s.col = c * .8; s.glow = c * (.55 + .4 * np.clip(N[:, 2], 0, 1))[:, None]; s.rough[:] = .15
        elif k == 'ribbon': p_velvet(s, ((96, 4, 10), (198, 14, 24), (250, 70, 66)), 4, .4); s.glow = s.col * .22
        elif k == 'strap': p_leather(s, (22, 14, 9), (66, 42, 26), (126, 90, 56), 20)
        elif k == 'mug': p_wood(s, along=(0, 1, 0)); s.col = np.where((np.abs(X[:, 1] - .10) < .008)[:, None] | (np.abs(X[:, 1] - .035) < .008)[:, None], c8(140, 144, 152), s.col)
        elif 'iron' in s.lab:
            Y = X - G.ham; p_steel(s, (30, 30, 35), (84, 86, 95), (170, 174, 182), 6, .8, .12, 1., .42, .4); layer(s, 'silver', SILVER, 3, p_steel, rough=.3, metal=.5); layer(s, 'shaft', ((30, 18, 12), (84, 54, 34), (140, 100, 66)), 8); wr = np.sin(np.arctan2(Y[:, 0], Y[:, 2]) + Y[:, 1] * 150); s.col = s.col * (1 + s.is_('shaft') * .3 * wr)[:, None]; s.hgt = s.hgt + s.is_('shaft') * wr * .001; u, v = Y[:, 0], Y[:, 1] - .105; ru = np.zeros(s.n)          # runes on both faces of the block, burning
            def seg(a, b): d = (b[0] - a[0], b[1] - a[1]); p = np.clip(((u - a[0]) * d[0] + (v - a[1]) * d[1]) / (d[0] ** 2 + d[1] ** 2), 0, 1); return np.hypot(u - a[0] - d[0] * p, v - a[1] - d[1] * p)
            for a, b in (((-.076, -.05), (-.076, .05)), ((-.076, .05), (-.055, .025)), ((-.055, .025), (-.076, .0)), ((.060, -.05), (.060, .05)), ((.060, .05), (.085, .02)), ((.060, .015), (.085, -.02)), ((0, -.055), (0, .055)), ((0, .055), (-.022, .025)), ((0, .055), (.022, .025)), ((-.018, -.02), (.018, .01))): ru = np.maximum(ru, sm(.0062, .0030, seg(a, b)))
            ru = ru * (np.abs(N[:, 2]) > .7) * (np.abs(v) < .08); s.col = mix(s.col, c8(255, 150, 50), ru); s.glow = np.maximum(s.glow, ru[:, None] * c8(255, 140, 40)); s.hgt -= ru * .002
        else:
            if k in ('skirt', 'skirtin'): p_leather(s, *(OX if k == 'skirt' else ((30, 22, 18), (76, 58, 46), (128, 104, 84))), 15); v, a = s.st[:, 1], s.st[:, 0]; w = fbm(np.stack([a, v * .15, a * 0], 1), 14, 7, 3) - .5; s.hgt += w * .02 * sm(0, .4, v); s.col = s.col * (1 + 1.1 * w * sm(0, .3, v))[:, None]; s.col = mix(s.col, c8(66, 54, 46), .8 * sm(.42, .66, v) * fbm(X, 20, 4, 3)); s.col = s.col * (1 - .5 * sm(.003, .0015, np.abs(v.max() - v - .022)))[:, None]
            else:
                p_leather(s, *OX, 15); fr_ = sm(.115, .100, np.abs(X[:, 0])) * (N[:, 2] > .1) * (X[:, 1] > .93) * (X[:, 1] < 1.50) * s.is_('coat'); q = Skin('x', X, N); q.cv, q.cc = s.cv, s.cc; p_cloth(q, (44, 40, 34), (112, 100, 82), (176, 162, 134), 600, 5); s.col = mix(s.col, q.col, fr_); s.col = s.col * (1 - .6 * fr_ * sm(.004, .002, np.abs(X[:, 0])))[:, None]
                for nm, C, sd in (('lapel', ((26, 8, 8), (70, 20, 20), (124, 52, 42)), 17), ('cape', ((40, 12, 12), (104, 34, 30), (170, 82, 64)), 18), ('cuffc', ((26, 8, 8), (70, 20, 20), (130, 56, 46)), 19), ('strap', ((22, 14, 9), (66, 42, 26), (126, 90, 56)), 20), ('pouch', ((34, 22, 14), (96, 64, 40), (152, 112, 74)), 21), ('boot', ((20, 15, 12), (56, 42, 32), (112, 88, 66)), 22), ('pants', ((26, 24, 22), (66, 60, 54), (112, 104, 92)), 23)): layer(s, nm, C, sd)
                layer(s, 'silver', SILVER, 3, p_steel, rough=.28, metal=.5)
            s.glow = np.maximum(s.glow, s.col * .03)
    return paint
# ------------------------------------------------------------------------------------------------ his moves
def quaz_clips(G):
    A = Noble(G, sp=(3, 0, 0), nk=(-2, 0, 0)); K = lambda *q: list(q); ST = dict(fl=(.05, 0, .06, 0, 16), fr=(.05, 0, -.06, 0, 20)); L0 = (.30, -.88, .22); R0 = (.30, -.88, .22); FI = (.82, .84, .86, .88, .7); OP = (.12, .16, .2, .26, .1); W = (6, 0); E = (.8, -.3, -.8); w_, d_, pl_, _, h_ = G.hd
    def palm(q, down=.047): m = V(1, 1, 1) if q == 'Left' else MIR; return G.p(q + 'Hand') + d_ * m * h_ * .36 + pl_ * m * down
    def setb(p, b, R, x): i = G.ix[b]; p.d[i] = R; p.t[i] = np.array(x) - G.p(b)
    def aim(h, side=(1, 0, 0)):
        """turn of the hammer: head along h, its long side near `side`"""
        y = -unit(h); x = np.array(side, float); x = unit(x - y * (x @ y)); return np.stack([x, y, np.cross(x, y)], 1)
    gl = G.p('Hammer')[1]                                                   # grip height over the foot of the head
    def back(p): D, q = p.world('Spine2'); setb(p, 'Hammer', D @ aim((-.52, .85, -.12), (.85, .5, .1)), q + D @ (V(.11, .86, -.265) - G.p('Spine2')))
    def stand(x, tilt=(0, 0), low=0.):
        """on its head on the ground at x"""
        return lambda p: setb(p, 'Hammer', rot(x=tilt[0], z=tilt[1]), V(x[0], -low, x[1]) + rot(x=tilt[0], z=tilt[1]) @ V(0, gl, 0))
    def hold(h, two=None, side=(1, 0, 0), slide=0.):
        """in the right hand, head along h (world); two: the left hand takes the shaft so far from the right one, towards the head"""
        def f(p):
            q = 'RightHand'; a = unit(p.at(q) - p.at('RightForeArm')); H_ = unit(np.array(h, float)); x = unit(a - H_ * (a @ H_)) if abs(a @ H_) < .96 else unit(np.cross(H_, [0, 1, .1])); r = d_ * MIR; r = unit(r - V(0, 0, 1) * r[2]); D = np.stack([x, H_, np.cross(x, H_)], 1) @ np.stack([r, V(0, 0, 1), np.cross(r, V(0, 0, 1))], 1).T; p.face(q, D); c = p.at(q) + D @ (palm('Right') - G.p(q)); setb(p, 'Hammer', aim(H_, side), c - H_ * slide)
            if two is not None: g = c + H_ * two; al = p.at('LeftArm'); t = g - al; e = unit(t); xl = unit(e - H_ * (e @ H_)); rl = d_; DL = np.stack([xl, H_, np.cross(xl, H_)], 1) @ np.stack([rl, V(0, 0, 1), np.cross(rl, V(0, 0, 1))], 1).T; p.ik('LeftArm', 'LeftForeArm', 'LeftHand', g - DL @ (palm('Left') - G.p('LeftHand')), V(1, -.6, -.3), DL)
        return f
    def ontop(x, low=0., tilt=(0, 0)):
        """both hands on the knob of the standing hammer"""
        def f(p):
            stand(x, tilt, low)(p); top = V(x[0], -low, x[1]) + rot(x=tilt[0], z=tilt[1]) @ V(0, 1.09, 0)
            for q, m, dz, up in (('Right', -1, .0, .035), ('Left', 1, .015, .085)):
                fwd = unit(V(-m * .55, -.05, .8)); r = d_ * [m, 1, 1]; pl = pl_ * [m, 1, 1]; dn = V(0, -1, 0); dn = unit(dn - fwd * (dn @ fwd)); fr = lambda a, b: np.stack([a, b, np.cross(a, b)], 1); D = fr(fwd, dn) @ fr(r, pl).T; p.ik(q + 'Arm', q + 'ForeArm', q + 'Hand', top + V(0, up, dz) - fwd * h_ * .40, V(m, -.35, -.55), D)
        return f
    def mix_(a, b, w):                                                      # from one way of holding to the other
        def f(p):
            if w <= 0: return a(p)
            if w >= 1: return b(p)
            q = p.copy(); a(p); b(q); p.toward(q, w)
        return f
    def seq(t, *kf):
        for (a, u), (b, v) in zip(kf, kf[1:]):
            if t <= b: return mix_(u, v, ease((t - a) / (b - a)))
        return kf[-1][1]
    X0 = (0, .40); lean = ontop(X0); FO = (.45, .5, .55, .6, .3); IB = dict(ST, hip=(0, -.03, 0), sp=(9, 0, 0), nk=(-6, 0, 0), fL=FO, fR=FO)
    A.go('Idle', 6, lambda t: dict(IB, hip=(.014 * S(t), -.03 + .003 * S(t, 2), 0), sp=(9 + 1.4 * S(t, 2, .1), 3 * S(t, 1, .1), 1.5 * S(t)), nk=K((0, (-6, 0, 0)), (.2, (-6, 0, 0)), (.32, (-4, 26, 2)), (.48, (-4, 24, 2)), (.60, (-6, -18, 0)), (.75, (-6, -18, 0)), (.9, (-6, 0, 0)), (1, (-6, 0, 0))), jaw=3 * max(0, S(t, 2)), extra=lean), 20)
    talkj = lambda t, a=9: a * max(0., .35 + .5 * math.sin(t * 2 * math.pi * 9) + .35 * math.sin(t * 2 * math.pi * 14 + 1))
    A.go('Talk', 4, lambda t: dict(ST, hip=(.012 * S(t), -.012, 0), sp=(3 + 2 * S(t, 2), 6 * S(t, 1, .1), 1.5 * S(t)), nk=(-3 + 4 * S(t, 3, .2), 8 * S(t, 1, .2), 3 * S(t, 2)), L=K((0, (.30, -.60, .52)), (.14, (.42, -.30, .62)), (.28, (.34, -.50, .56)), (.44, (.62, -.22, .52)), (.60, (.34, -.58, .52)), (.80, (.40, -.40, .60)), (1, (.30, -.60, .52))), R=K((0, (.30, -.62, .50)), (.20, (.34, -.52, .56)), (.34, (.40, -.18, .64)), (.44, (.34, -.36, .66)), (.52, (.40, -.18, .64)), (.70, (.62, -.34, .48)), (.86, (.34, -.60, .50)), (1, (.30, -.62, .50))), lp=(.8, -.5, -.5), rp=(.8, -.5, -.5), lw=(-6 + 10 * S(t, 3), 70), rw=(-6 + 10 * S(t, 3, .4), 70), fL=OP, fR=(.12 + .1 * S(t, 2), .2, .24, .3, .1), jaw=talkj(t), extra=back), 24)
    def laugh(t): q = float(keys(t, (0, 0), (.16, 1), (.78, 1), (1, 0))); s_ = math.sin(t * 2 * math.pi * 11) * q; return dict(ST, hip=(0, -.015 - .02 * q + .010 * s_, 0), sp=(3 - 16 * q + 4.5 * s_, 0, 3 * S(t, 2) * q), nk=(-3 - 14 * q + 3 * s_, 0, 4 * S(t, 2, .2) * q), cl=(3 * s_ + 4 * q, 3 * s_ + 4 * q), L=K((0, L0), (.18, (-.02, -.46, .56)), (.80, (-.02, -.46, .56)), (1, L0)), R=K((0, R0), (.18, (.02, -.62, .52)), (.80, (.02, -.62, .52)), (1, R0)), lp=(1, -.3, -.2), rp=(1, -.4, -.2), lw=(14, 30), rw=(14, 30), fL=OP, fR=OP, jaw=K((0, 0), (.16, 20), (.78, 18), (1, 0)), extra=back)
    A.go('Laugh', 3, laugh)
    def mug(p): D = p.world('RightHand')[0]; c = p.at('RightHand') + D @ (d_ * MIR * h_ * .40 + pl_ * MIR * .070); m = (c - p.at('Head')); setb(p, 'Mug', M_(p), c)
    TL = [0.]
    def M_(p): return rot(x=TL[0], y=-60)
    def drink(t):
        TL[0] = float(keys(t, (0, 0), (.36, 0), (.46, -52), (.66, -78), (.76, 0), (1, 0))); D = dict(ST, hip=(0, -.012, 0), sp=K((0, (3, 0, 0)), (.44, (-3, 0, 0)), (.66, (-9, 0, 0)), (.8, (3, 0, 0)), (1, (3, 0, 0))), nk=K((0, (0, 0, 0)), (.40, (4, -8, 0)), (.48, (-8, -6, 0)), (.66, (-20, -6, 0)), (.78, (2, 0, 0)), (1, (0, 0, 0))), L=K((0, L0), (.78, L0), (.86, (-.10, .02, .56)), (.92, (.14, .02, .56)), (1, L0)), lp=(1, -.5, -.2), R=K((0, (.20, -.52, .56)), (.18, (.20, -.52, .56)), (.42, (-.08, .14, .60)), (.66, (-.08, .19, .58)), (.80, (.20, -.52, .56)), (1, (.20, -.52, .56))), rp=(1, -.6, -.1), rw=(-4, 80), fR=(.5, .52, .54, .56, .4), jaw=K((0, 0), (.40, 9), (.68, 9), (.76, 0), (1, 0)), extra=lambda p: (back(p), mug(p))); return D
    A.go('Drink', 4, drink)
    A.go('WarmHands', 5, lambda t: dict(ST, hip=(.010 * S(t), -.06, 0), sp=(16 + 1.2 * S(t, 2), 2 * S(t), 0), nk=(6 + 2 * S(t, 1, .3), 8 * S(t, 1, .15), 0), L=(.08 + .03 * S(t, 4), -.34 + .025 * S(t, 4, .25), .78), R=(.08 - .03 * S(t, 4, .1), -.36 + .025 * S(t, 4, .5), .76), lp=(1, -.4, -.4), rp=(1, -.4, -.4), lw=(-34 + 6 * S(t, 4), 0), rw=(-34 + 6 * S(t, 4, .3), 0), fL=(.08, .1, .12, .16, .05), fR=(.08, .1, .12, .16, .05), extra=back), 20)
    def shoulder(p): hold((-.10, .62, -.78), side=(1, 0, 0))(p)
    def walk(t): a, b = stride(t, .62, .07, .56, (34, -12)), stride(t + .5, .62, .07, .56, (34, -12)); return dict(hip=(.020 * S(t, 1, .2), -.040 + .014 * S(t, 2, .1), 0), hr=(3, -7 * S(t, 1, .25), 2 * S(t, 1, .2)), sp=(5, 8 * S(t, 1, .25), -2 * S(t, 1, .2)), nk=(-5, -3 * S(t, 1, .25), 0), L=(.30, -.86, .18 - .30 * S(t, 1, .25)), R=(.10, -.30 + .02 * S(t, 2), .50), rp=(1, -.6, -.3), lp=E, fL=(.4, .45, .5, .55, .3), fR=FI, fl=(-.01, a[0], a[1], a[2], 10), fr=(-.01, b[0], b[1], b[2], 10), extra=shoulder)
    A.go('Walk', 1.15, walk)
    def run(t): a, b = stride(t, .95, .20, .38, (58, -14)), stride(t + .5, .95, .20, .38, (58, -14)); return dict(hip=(.015 * S(t, 1, .2), -.075 + .035 * S(t, 2, .02), .02), hr=(8, -10 * S(t, 1, .30), 2 * S(t)), sp=(14, 14 * S(t, 1, .30), 0), nk=(-16, -5 * S(t, 1, .30), 0), L=(.34, -.55 + .12 * S(t, 1, .05), .30 - .46 * S(t, 1, .30)), R=(.42, -.62, .24 + .16 * S(t, 1, .30)), lp=(.8, -.2, -1), rp=(1, -.3, -.8), fL=FI, fR=FI, fl=(-.02, a[0], a[1], a[2], 6), fr=(-.02, b[0], b[1], b[2], 6), extra=hold((.62, .20 + .06 * S(t, 2), .74), side=(0, 1, 0), slide=-.10))
    A.go('Run', .72, run, 30)
    GD = dict(hip=(0, -.06, 0), sp=(8, -14, 0), nk=(-4, 12, 0), R=(.12, -.52, .52), rp=(1, -.4, -.6), lp=(1, -.5, -.3), fL=FI, fR=FI, fl=(.05, 0, .18, 0, 14), fr=(.06, 0, -.18, 8, 26)); gh = (.42, .62, .55); guard = hold(gh, .34)
    A.go('Slash', 1.6, lambda t: dict(GD, hip=K((0, GD['hip']), (.26, (0, -.08, -.08)), (.45, (0, -.13, .16)), (.60, (0, -.13, .16)), (1, GD['hip'])), hr=K((0, (0, 0, 0)), (.26, (0, -22, 0)), (.45, (2, 14, 0)), (.60, (2, 30, 0)), (1, (0, 0, 0))), sp=K((0, GD['sp']), (.26, (2, -40, 0)), (.45, (14, 8, 0)), (.60, (14, 40, 0)), (1, GD['sp'])), nk=K((0, GD['nk']), (.26, (0, 52, 0)), (.45, (-6, -16, 0)), (.60, (-6, -52, 0)), (1, GD['nk'])), R=K((0, GD['R']), (.26, (.22, .02, .62)), (.45, (.05, -.30, .82)), (.58, (-.36, -.34, .66)), (1, GD['R'])), rw=W, extra=hold(keys(t, (0, gh), (.26, (-.85, .45, -.35)), (.36, (-.80, .10, .60)), (.45, (.10, -.12, 1.)), (.54, (.85, -.02, .52)), (.62, (.95, .10, .1)), (1, gh)), .30, (0, 0, 1) if 0 else (.2, 0, 1)), fl=K((0, GD['fl']), (.30, GD['fl']), (.38, (.05, .05, .28, 0, 12)), (.45, (.05, 0, .40, 0, 10)), (.68, (.05, 0, .40, 0, 10)), (.82, (.05, .05, .25, 0, 12)), (.92, GD['fl']), (1, GD['fl']))), 30)
    A.go('Smash', 1.8, lambda t: dict(GD, hip=K((0, GD['hip']), (.24, (0, .0, -.10)), (.40, (0, -.22, .22)), (.62, (0, -.22, .22)), (1, GD['hip'])), sp=K((0, GD['sp']), (.24, (-20, -8, 0)), (.40, (40, 0, 0)), (.62, (38, 0, 0)), (1, GD['sp'])), nk=K((0, GD['nk']), (.24, (4, 6, 0)), (.40, (-34, 0, 0)), (.62, (-30, 0, 0)), (1, GD['nk'])), R=K((0, GD['R']), (.12, (.30, .10, .55)), (.24, (-.02, .62, .74)), (.33, (-.02, .50, .80)), (.40, (-.06, -.58, .70)), (.62, (-.06, -.60, .68)), (1, GD['R'])), rp=K((0, (1, -.4, -.6)), (.24, (1, .1, .3)), (.42, (1, 0, -.3)), (1, (1, -.4, -.6))), extra=hold(keys(t, (0, gh), (.14, (0, 1, .15)), (.25, (0, .75, -.70)), (.33, (0, .85, .55)), (.40, (0, -.74, .68)), (.62, (0, -.74, .68)), (.8, (.2, .3, .95)), (1, gh)), .32, (1, 0, 0)), jaw=K((0, 0), (.24, 16), (.40, 6), (1, 0)), fl=K((0, GD['fl']), (.24, (.05, .08, .16, 0, 12)), (.38, (.06, 0, .42, 0, 10)), (.70, (.06, 0, .42, 0, 10)), (.82, (.05, .05, .28, 0, 12)), (.92, GD['fl']), (1, GD['fl'])), fr=K((0, GD['fr']), (.40, (.06, 0, -.18, 34, 26)), (.66, (.06, 0, -.18, 30, 26)), (.92, GD['fr']), (1, GD['fr']))), 30)
    def vial(t):
        def f(p):
            stand((.46, .16), (0, -4))(p); g = p.at('Hammer') + V(0, .15, 0); lf = p.at('LeftArm'); fwd = unit(V(.35, -.3, .5)); fr = lambda a, b: np.stack([a, b, np.cross(a, b)], 1); D = fr(fwd, unit(V(0, -1, 0) + fwd * fwd[1])) @ fr(d_, pl_).T; p.ik('LeftArm', 'LeftForeArm', 'LeftHand', V(.46, 1.115, .16) - fwd * h_ * .40, V(1, -.3, -.6), D)
            if t < .45: D = p.world('RightHand')[0]; c = p.at('RightHand') + D @ (d_ * MIR * h_ * .52 + pl_ * MIR * .055); setb(p, 'Vial', D @ rot(z=40), c)
        return f
    A.go('Throw', 1.4, lambda t: dict(ST, hip=K((0, (0, -.04, 0)), (.26, (0, -.07, -.10)), (.45, (0, -.08, .12)), (.62, (0, -.08, .12)), (1, (0, -.04, 0))), sp=K((0, (3, 0, 0)), (.26, (-8, -30, 0)), (.45, (12, 14, 0)), (.60, (16, 24, 0)), (1, (3, 0, 0))), nk=K((0, (0, 0, 0)), (.26, (0, 30, 0)), (.45, (-6, -12, 0)), (1, (0, 0, 0))), R=K((0, (.24, -.60, .40)), (.14, (.40, -.40, .10)), (.27, (.62, .38, -.38)), (.37, (.42, .66, .30)), (.45, (.12, .34, .90)), (.60, (-.20, -.46, .78)), (1, (.24, -.60, .40))), rp=K((0, (.8, -.5, -.6)), (.27, (1, .1, -.3)), (.45, (1, .0, .1)), (1, (.8, -.5, -.6))), rw=K((0, W), (.27, (-30, 0)), (.45, (0, 0)), (.55, (34, 0)), (1, W)), fR=K((0, (.5, .52, .54, .56, .4)), (.42, (.5, .52, .54, .56, .4)), (.47, OP), (1, (.5, .52, .54, .56, .4))), fL=FO, fl=(.05, 0, .16, 0, 14), fr=K((0, (.06, 0, -.20, 4, 26)), (.45, (.06, 0, -.20, 30, 26)), (.62, (.06, 0, -.20, 26, 26)), (1, (.06, 0, -.20, 4, 26))), extra=vial(t)), 30)
    PX = (0, .44); PLO = .055
    def raised(p): hold((0, -1, .12), .22, slide=.0)(p)
    PH = dict(hip=(0, -.10, .03), sp=(20, 0, 0), nk=(-12, 0, 0), fl=(.08, 0, .10, 0, 18), fr=(.08, 0, -.12, 4, 24), fL=FO, fR=FO)
    A.go('Plant', 2.2, lambda t: dict(PH, hip=K((0, (0, -.05, 0)), (.40, (0, .02, 0)), (.60, (0, -.17, .04)), (.72, (0, -.10, .03)), (1, PH['hip'])), sp=K((0, (6, 0, 0)), (.40, (-10, 0, 0)), (.60, (26, 0, 0)), (1, PH['sp'])), nk=K((0, (-4, 0, 0)), (.40, (-4, 0, 0)), (.60, (-20, 0, 0)), (1, PH['nk'])), R=K((0, (.10, -.40, .52)), (.12, (.06, -.15, .72)), (.24, (.0, .12, .80)), (.40, (-.14, .52, .56)), (.60, (-.14, -.12, .60)), (1, (-.14, -.12, .60))), rp=(1, .1, -.2), extra=seq(t, (0, guard), (.22, raised), (.44, raised), (.60, ontop(PX, PLO)), (1.01, ontop(PX, PLO))), jaw=K((0, 0), (.4, 14), (.6, 4), (1, 0))), 30)
    A.go('PlantHold', 2.4, lambda t: dict(PH, hip=(.006 * S(t, 2), -.10 + .006 * S(t, 1), .03), sp=(20 + 1.6 * S(t, 2), 0, 1.2 * S(t)), nk=(-12 + 2 * S(t, 2, .2), 0, 0), jaw=4 + 3 * S(t, 2), extra=ontop(PX, PLO)), 20)
    A.go('Block', .6, lambda t: dict(GD, hip=(0, -.06 - .05 * ease(t * 3), -.05 * ease(t * 3)), sp=(8 + 4 * ease(t * 3), -14 + 10 * ease(t * 3), 0), R=K((0, GD['R']), (.38, (.42, -.06, .56)), (1, (.42, -.06, .55))), extra=hold(keys(t, (0, gh), (.38, (.98, .12, .12)), (1, (.98, .12, .12))), .52, (0, 0, 1))), 30)
    A.go('Impact', .8, lambda t: dict(GD, hip=K((0, GD['hip']), (.2, (0, -.09, -.10)), (1, GD['hip'])), sp=K((0, GD['sp']), (.18, (-10, 8, 6)), (.5, (12, -8, 0)), (1, GD['sp'])), nk=K((0, GD['nk']), (.16, (-22, 10, 8)), (.5, (4, 4, 0)), (1, GD['nk'])), extra=hold(keys(t, (0, gh), (.2, (.55, .50, .55)), (1, gh)), .34), fr=K((0, GD['fr']), (.14, (.06, .04, -.26, 14, 26)), (.26, (.06, 0, -.34, 4, 28)), (.66, (.06, 0, -.34, 4, 28)), (.8, (.06, .04, -.24, 14, 26)), (.92, GD['fr']), (1, GD['fr']))))
    A.go('Stunned', 3, lambda t: dict(IB, hip=(.05 * S(t), -.11 + .014 * S(t, 2), .02 * S(t, 1, .3)), sp=(22 + 4 * S(t, 1, .2), 7 * S(t, 1, .3), 7 * S(t, 1, .05)), nk=(8 + 8 * S(t, 1, .45), 12 * S(t, 1, .6), 14 * S(t, 1, .2)), jaw=8 + 4 * S(t, 2), extra=ontop((0, .42), 0, (3 * S(t, 1, .1), 3 * S(t, 1, .3)))), 16)
    def kneelh(p, t):
        """he slides down the shaft with the right hand"""
        x = (-.16, .52); stand(x)(p); y = float(keys(t, (0, 1.06), (.16, 1.0), (.55, .78), (1, .76))); q = 'RightHand'; fwd = unit(V(.25, .10, .9)); r = d_ * MIR; fr = lambda a, b: np.stack([a, b, np.cross(a, b)], 1); z = V(0, 1, 0); xx = unit(fwd - z * (fwd @ z)); D = fr(xx, z) @ fr(r, V(0, 0, 1)).T; c = V(x[0], y, x[1]); p.ik('RightArm', 'RightForeArm', q, c - D @ (palm('Right') - G.p(q)), V(-1, -.4, -.3), D); fingers(p, 'Right', FI)
    KN = dict(hip=(0, -.47, .0), fl=(.06, 0, .30, 0, 14), fr=(.05, 0, -.42, 62, 12))
    A.go('Kneel', 2, lambda t: dict(IB, hip=K((0, IB['hip']), (.16, (0, -.06, -.04)), (.5, (0, -.48, 0)), (.62, KN['hip']), (1, KN['hip'])), sp=K((0, IB['sp']), (.16, (24, 10, 6)), (.55, (30, 8, 4)), (.8, (24, 6, 4)), (1, (24, 6, 4))), nk=K((0, IB['nk']), (.55, (18, 0, 0)), (.8, (10, 0, 0)), (1, (10, 0, 0))), L=K((0, (.0, -.3, .6)), (.2, (-.16, -.50, .46)), (1, (-.16, -.50, .46))), lp=(1, -.3, -.2), lw=(20, 30), fL=OP, jaw=K((0, 0), (.3, 14), (.8, 5), (1, 5)), extra=(lambda p: kneelh(p, t)), fl=K((0, ST['fl']), (.14, ST['fl']), (.24, (.06, .05, .18, 0, 14)), (.34, KN['fl']), (1, KN['fl'])), fr=K((0, ST['fr']), (.34, (.05, 0, -.10, 40, 18)), (.42, (.05, .04, -.26, 58, 14)), (.52, KN['fr']), (1, KN['fr']))))
    def hat(t):
        def f(p):
            w = float(keys(t, (0, 0), (.24, 0), (.27, 1), (.74, 1), (.77, 0), (1, 0))); back(p)
            if .24 < t < .77:
                D = p.world('RightHand')[0]; c = p.at('RightHand') + D @ (d_ * MIR * h_ * .55 + pl_ * MIR * .02); up = float(keys(t, (.24, 0), (.44, 1), (.56, 1), (.76, 0))); Dh, ph = p.world('Head'); i = G.ix['Hat']; Rw = rmix(Dh, rot(x=8, y=0, z=30), up); hw = c - Rw @ V(0, -.012, .255); hw = hw if up > .35 else (ph + Dh @ (G.p('Hat') - G.p('Head'))) * (1 - up / .35) + hw * (up / .35); p.d[i] = Dh.T @ Rw; p.t[i] = Dh.T @ (hw - ph) - (G.p('Hat') - G.p('Head'))
        return f
    A.go('Salute', 2.5, lambda t: dict(ST, hip=(0, -.012, 0), sp=K((0, (3, 0, 0)), (.42, (22, 0, 0)), (.58, (22, 0, 0)), (.8, (3, 0, 0)), (1, (3, 0, 0))), nk=K((0, (0, 0, 0)), (.22, (6, 0, 0)), (.42, (16, 0, 0)), (.58, (16, 0, 0)), (.78, (6, 0, 0)), (1, (0, 0, 0))), L=L0, lp=E, R=K((0, R0), (.12, (.42, -.1, .52)), (.24, (.10, .66, .40)), (.44, (.16, -.42, .70)), (.56, (.16, -.42, .70)), (.76, (.10, .66, .40)), (.88, (.42, -.1, .52)), (1, R0)), rp=K((0, E), (.24, (1, -.1, .1)), (.44, (1, -.4, -.3)), (.76, (1, -.1, .1)), (1, E)), rw=K((0, W), (.24, (18, 40)), (.44, (0, 70)), (.56, (0, 70)), (.76, (18, 40)), (1, W)), fR=K((0, OP), (.2, OP), (.26, (.4, .42, .44, .46, .5)), (.74, (.4, .42, .44, .46, .5)), (.8, OP), (1, OP)), fL=(.4, .45, .5, .55, .3), extra=hat(t)))
    def drop(t):
        def f(p): a = float(keys(t, (0, 0), (.30, 0), (.62, 1), (1, 1))) ** 1.6; setb(p, 'Hammer', rot(x=86 * a, y=-30 * a), V(-.35, gl, .30) * (1 - a) + V(-.55, .105, .55 + .5) * a + V(0, 0, 0))
        return f
    A.go('Death', 3, lambda t: dict(IB, hip=K((0, IB['hip']), (.12, (0, -.05, -.10)), (.36, (0, -.46, .0)), (.48, (0, -.47, .02)), (.68, (0, -.735, .34)), (1, (0, -.735, .34))), hr=K((0, (0, 0, 0)), (.36, (0, 0, 0)), (.68, (80, 6, 0)), (1, (82, 6, 0))), sp=K((0, IB['sp']), (.12, (-14, 12, 0)), (.40, (24, 0, 0)), (.68, (8, 0, 0)), (1, (4, 0, 0))), nk=K((0, IB['nk']), (.12, (-20, 0, 0)), (.40, (20, 0, 0)), (.66, (-24, 20, 0)), (1, (-14, 44, 0))), L=K((0, (.1, -.3, .6)), (.14, (-.10, -.36, .52)), (.40, (.30, -.80, .30)), (.62, (.56, -.24, .62)), (1, (.58, -.26, .58))), R=K((0, (.1, -.3, .6)), (.14, (.50, -.20, .40)), (.40, (.30, -.80, .30)), (.62, (.46, -.24, .66)), (1, (.48, -.26, .62))), lp=K((0, (1, -.3, -.3)), (.6, (1, .5, -.2)), (1, (1, .5, -.2))), rp=K((0, (1, -.3, -.3)), (.6, (1, .5, -.2)), (1, (1, .5, -.2))), fL=OP, fR=OP, fl=K((0, ST['fl']), (.34, (.06, 0, -.42, 62, 10)), (.66, (.06, .02, -.52, 82, 14)), (1, (.06, .02, -.52, 84, 16))), fr=K((0, ST['fr']), (.34, (.06, 0, -.46, 62, 12)), (.66, (.08, .02, -.56, 82, 20)), (1, (.08, .02, -.56, 84, 22))), jaw=8, extra=drop(t)))
    for cn, (secs, PS) in G.clips.items():
        for p in PS:
            for b, o in (('Vial', (.05, -.02, .0)), ('Mug', (-.06, -.03, -.01))):
                i = G.ix[b]
                if np.abs(p.t[i]).max() < 1e-9: D, q = p.world('Spine1'); p.d[i] = D; p.t[i] = q + D @ np.array(o) - G.p(b)
    G.swing(('Idle', 'Talk', 'WarmHands', 'Walk', 'Run', 'PlantHold', 'Stunned'), {'Walk': 1.6, 'Run': 5.}, .35, .012)
QBODY = [('Spine2', (0, 1.335, -.015), (.225, .185, .150)), ('Spine1', (0, 1.125, .015), (.215, .185, .170)), ('Hips', (0, .955, .005), (.21, .125, .165)), ('Head', (0, 1.68, -.0), (.10, .14, .12))]
def quazzon_m(out, both=True):
    import gc
    G, P = quaz_mesh(); gc.collect(); quaz_clips(G); print('  arms in the trunk:', armcheck(G, QBODY, r=(.055, .045)) or 'none', flush=True); r = save_(G, P, quaz_paint(G), 'quazzon_m', 2048, out=out, q=86)
    if both: save_(G, P, quaz_paint(G, True), 'quazzon_out_m', 2048, out=out, q=86)
    return r
# ================================================================================================ Renfield, who keeps spiders
def ren_mesh():
    base = Rig.of('player_m'); G = man(dict(hips=(0, .945, 0), spine=(0, 1.03, -.012), spine1=(0, 1.14, -.026), spine2=(0, 1.26, -.042), neck=(0, 1.40, -.059), head=(0, 1.478, -.030), shoulder=(.07, 1.385, -.05), arm=(.190, 1.355, -.05), fore=(.362, 1.160, -.05), wrist=(.528, .972, -.05), thigh=(.078, .895, 0), knee=(.092, .46, .010), ankle=(.085, .080, -.035), toe=(.095, .018, .085)), .185, (0, 1.535, .02)); hp = G.p('Head'); k = 1.0; H = lambda q: (np.array(q, float) - HP) * k + hp; P = []; G.H = H
    F = Face(base); F.bend(lambda X: np.stack([X[:, 0] / (1 - .13 * sm(1.60, 1.52, X[:, 1])), X[:, 1], X[:, 2]], 1)); F.push((.056, 1.578, .052), (.030, .034, .034), (-.0075, 0, -.004)); F.push((.066, 1.668, .048), .030, (-.006, 0, -.002)); F.ell((.0535, 1.6095, .056), (.018, .0080, .020), .020, R=rot(z=-14, y=35)); g = F.groove
    F.push((0, 1.600, .112), (.018, .02, .02), (0, .002, .004), False); F.push((.034, 1.652, .092), (.026, .014, .02), (0, .004, -.004)); e = V(.0345, 1.6345, .0735); F.ell(e + [0, 0, .012], (.0150, .0092, .012), .003, 'cut'); a = lambda u, v, r=.0155: e + [u, v, math.sqrt(max(r * r - u * u * .72 - v * v, 1e-6))]
    F.tube([a(-.0145, -.0010), a(-.007, .0074), a(.001, .0092), a(.009, .0076), a(.0150, .0008)], [.0012, .0016, .0018, .0016, .0012], .0022); F.tube([a(-.0145, -.0014), a(-.006, -.0078), a(.003, -.0088), a(.010, -.0066), a(.0150, .0)], [.0011, .0015, .0016, .0015, .0011], .0022)
    for y, w in ((1.684, .036), (1.695, .041), (1.706, .038)): g([(-w, y - .001, .075), (0, y + .006, .094), (w, y - .001, .075)], .0017, .0013, False)
    g([(.020, 1.6190, .088), (.032, 1.6130, .088), (.046, 1.6180, .078)], .0026, .0018); g([(.016, 1.6010, .098), (.0255, 1.585, .092), (.0315, 1.566, .085), (.031, 1.548, .078)], .0024, .0020); g([(-.024, 1.5575, .088), (-.012, 1.5565, .099), (0, 1.5560, .102), (.012, 1.5575, .099), (.026, 1.5615, .086)], .0016, .0030, False, 11)
    g_ = F.grid(k, HP, hp); src = F.src; src.t = cKDTree((src.X - HP) * k + hp); F.D = None
    def Wh(v): t = sm(hp[1] - .055, hp[1] + .02, v[:, 1] + .35 * v[:, 2]); W = np.zeros((len(v), len(G.names))); j = sm(H((0, 1.560, 0))[1], H((0, 1.546, 0))[1], v[:, 1]) * sm(.01, .05, v[:, 2]) * t; W[:, G.ix['Jaw']] = j; W[:, G.ix['Head']] = t - j; W[:, G.ix['Neck']] = 1 - t; return W
    q = fromgrid(G, g_, 3200, Wh, 'face', [(H((0, 1.605, .09)), .085, 2.0)], 2.2, below=1.375); q.src_ = src; P.append(q)
    for m in (1, -1): b = ico_(2); P.append(rigid(G, (b[0] * .0150 + H((m * .0345, 1.6345, .0732)), b[1]), 'Head', 'eye', 4.))
    R = np.random.default_rng(21); L = Locks('Head', 'hair'); L.C.ell(H((0, 1.675, -.032)), V(.086, .092, .104), k=.004); L.C.plane(H((0, 1.722, .058)), rot(x=-20) @ V(0, -.35, 1), .010); [L.C.plane(H((m * .070, 1.67, .022)), V(m * .55, -.35, 1), .008) for m in (1, -1)]
    for i in range(58):                                                     # hair that has not seen a comb for years
        a = R.uniform(-2.7, 2.7); e_ = R.uniform(-.1, 1.35); n = V(math.sin(a) * math.cos(e_), math.sin(e_), -math.cos(a) * math.cos(e_)); s0 = V(0, 1.665, -.032) + n * [.082, .088, .100]
        if s0[2] > .045 and s0[1] < 1.72: continue
        l = R.uniform(.045, .115); d = unit(n * .9 + R.normal(0, .55, 3) + V(0, .25 - .7 * (e_ < .3), -.1)); L.add([H(s0 - n * .012), H(s0 + d * l * .5 + n * .012), H(s0 + d * l + R.normal(0, .018, 3) - V(0, .02, 0))], [.012, .0095, .0008], .6, side=np.cross(n, d) + 1e-3, n=6)
    P.append(even(clay(G, L.C, .0028, 2300, .02, 0, dens=1.2))); G.locks = {'hair': L}
    # ---- the shirt of the asylum, thin legs, one slipper
    C = Clay('Spine2', 'shirt', .03); C.ell((0, 1.265, -.030), (.142, .150, .098), 'Spine2'); C.ell((0, 1.10, -.015), (.128, .13, .092), 'Spine1', k=.05); C.ell((0, .955, .0), (.136, .10, .100), 'Hips', k=.05); C.ring((0, 1.392, -.045), (.074, .070), .008, .016, 'Spine2', k=.008); i0 = len(C.o); A, E, Wr = G.p('LeftArm'), G.p('LeftForeArm'), G.p('LeftHand'); f = unit(Wr - E); C.cap((.04, 1.375, -.05), A + [-.01, 0, 0], .056, .062, 'LeftShoulder', k=.04); C.cap(A, E, .060, .052, 'LeftArm', k=.03); C.cap(E, E + f * .12, .052, .060, 'LeftForeArm', k=.02); C.cap(E + f * .10, Wr, .034, .026, 'LeftForeArm', 'skin', k=.002)
    C.cap(G.p('LeftUpLeg') + [0, -.05, 0], G.p('LeftLeg'), .062, .046, 'LeftUpLeg', 'skin', k=.01); C.ell(G.p('LeftLeg') + [0, .004, .014], (.044, .046, .040), 'LeftLeg', 'skin', k=.02); C.cap(G.p('LeftLeg'), G.p('LeftFoot') + [0, .02, 0], .042, .027, 'LeftLeg', 'skin', k=.02); C.ell(G.p('LeftLeg') + [.004, -.11, -.022], (.044, .10, .044), 'LeftLeg', 'skin', k=.03); ft, to = G.p('LeftFoot'), G.p('LeftToeBase'); C.cap(ft + [0, -.020, -.022], to + [0, .012, 0], .034, .030, 'LeftFoot', 'skin', k=.02); C.cap(to + [0, .010, 0], to + [.006, .006, .055], .030, .020, 'LeftToeBase', 'skin', k=.015); C.mirror(i0)
    m = MIR; C.cap((ft + [0, -.030, -.03]) * m, (to + [0, .008, .055]) * m, .046, .038, 'RightFoot', 'slipper', k=.004); C.cap((to + [0, .02, .02]) * m, (to + [0, .012, .06]) * m, .040, .036, 'RightToeBase', 'slipper', k=.01); C.plane((0, .003, 0), (0, -1, 0), .003, 'skin'); P.append(even(clay(G, C, .0034, 4200, .022, 5, dens=1.), .7)); G.coat = C
    C = Clay('LeftHand', 'hand', .01); N = finehand(G, C, 'hand', .92, .12); C.mirror(); P.append(even(clay(G, C, .0022, 2300, .006, 1, dens=1.5))); P += nails_(G, N, .010)
    sk = [f'K{i}_' for i in range(8)]; ang = np.arange(8) * 2 * math.pi / 8 + .39; leg = []; rng = np.random.default_rng(4); rip = rng.uniform(.0, .16, 41)
    def pl_(u, t): a_ = u * 2 * math.pi / 8 + .39; w = 1 + .10 * t * math.cos(a_ * 9); return V(math.sin(a_) * (.140 + .085 * t) * w, .985 - (.50 - .5 * rip[int(round(u * 5)) % 40]) * t, math.cos(a_) * (.106 + .085 * t) * w)
    for a_, b_, r in (('LeftUpLeg', 'LeftLeg', .066), ('LeftLeg', 'LeftFoot', .046), ('RightUpLeg', 'RightLeg', .066), ('RightLeg', 'RightFoot', .046)): G.cap(a_, b_, r); leg.append(len(G.caps) - 1)
    for i, n_ in enumerate(sk): a_ = ang[i]; G.chain(n_, 'Hips', [V(math.sin(a_) * (.140 + .085 * t), .985 - .48 * t, math.cos(a_) * (.106 + .085 * t)) for t in (0, .33, .67, 1)], .06, .9, 1.7, .010, leg, (math.sin(a_), 0, math.cos(a_)))
    for i in range(8): G.tie(sk[i], sk[(i + 1) % 8])
    P.append(cloth(G, sk, 3, (40, 8), lambda u, t: pl_(u, t / 3), 'skirt', .9, top='Hips', close=True))
    G.bone('Spider', 'Root', (.7, .06, .5)); o = V(.7, .06, .5); b = ico_(1); P.append(rigid(G, (b[0] * [.011, .009, .014] + o + [0, 0, -.014], b[1]), 'Spider', 'spider', 1.6)); P.append(rigid(G, (b[0] * [.007, .006, .008] + o + [0, 0, .004], b[1]), 'Spider', 'spider', 1.6))
    for m in (1, -1):
        for j in range(4): a_ = math.radians(35 + 38 * j); d = V(m * math.sin(a_), 0, math.cos(a_)); P.append(rigid(G, tube([o + d * .005, o + d * .020 + V(0, .012, 0), o + d * .036 + V(0, -.006, 0)], [.0020, .0016, .0006], 4), 'Spider', 'spider', 1.2))
    return G, P
def ren_paint(G):
    H = G.H
    def paint(s):
        X, N, k = s.X, s.N, s.part; D, M, L = (96, 82, 84), (196, 172, 160), (236, 218, 202)
        if k == 'face':
            d, i = s.piece.src_.t.query(X); src = s.piece.src_.C[i]; g = np.clip(grey(src) / .62, .55, 1.15); q = X - H((0, 0, 0)); ax, y, z = np.abs(q[:, 0]), q[:, 1], q[:, 2]; p_skin(s, D, M, L, (104, 96, 124), .2, 33, (182, 134, 122)); s.col = s.col * (.86 + .14 * g)[:, None]; G2 = lambda x0, y0, sx, sy: np.exp(-((ax - x0) / sx) ** 2 - ((y - y0) / sy) ** 2) * (z > .03); s.col = mix(s.col, c8(120, 84, 92), .6 * G2(.0345, 1.630, .021, .015)); s.col = mix(s.col, c8(168, 84, 74), .35 * G2(.0345, 1.634, .017, .011)); st = sm(1.60, 1.57, y) * sm(.02, .05, z) + .5 * sm(1.59, 1.572, y) * (ax < .03); s.col = mix(s.col, c8(92, 84, 82), .5 * np.clip(st, 0, 1) * (.4 + .9 * fbm(X, 500, 4, 2))); lip = np.exp(-(ax / .023) ** 4) * sm(.0065, .0035, np.abs(y - 1.5565)) * (z > .075); s.col = mix(s.col, c8(158, 92, 88), .6 * lip); mo = np.exp(-(ax / .023) ** 4) * sm(.0018, .0007, np.abs(y - 1.5575)) * (z > .07); s.col = mix(s.col, c8(40, 14, 14), mo); br = sm(.0055, .003, np.abs(y - np.interp(ax, [.012, .03, .05], [1.660, 1.6655, 1.658]))) * sm(.010, .014, ax) * sm(.054, .046, ax) * (z > .04); s.col = mix(s.col, c8(70, 58, 52), .8 * br * (.5 + .8 * fbm(X, 420, 9, 2))); s.glow = s.col * .05
        elif k == 'eye': c = np.where(X[:, :1] > 0, 1, -1)[:, 0] * .0345; r = np.hypot(X[:, 0] - c - .0010, X[:, 1] - H((0, 1.6348, 0))[1]); s.col = ramp(r, (.0008, (6, 6, 8)), (.0011, (16, 20, 26)), (.0016, (120, 158, 176)), (.0038, (84, 120, 140)), (.0043, (30, 40, 48)), (.0048, (232, 224, 216)), (.0095, (222, 190, 180)), (.013, (190, 110, 104))); s.glow = s.col * .16; s.rough[:] = .2; s.ao = np.maximum(s.ao, .75)
        elif k == 'hair': p_hair(s, G.locks['hair'], (40, 34, 32), (108, 98, 92), (186, 176, 168), 5)
        elif k == 'hand': p_skin(s, D, M, L, (104, 98, 130), .4, 13, (170, 118, 108)); s.col = mix(s.col, c8(70, 56, 46), .5 * sm(.55, .8, fbm(X, 60, 5, 3))); s.glow = s.col * .03
        elif k == 'nail': s.col = np.tile(c8(120, 104, 84), (s.n, 1))
        elif k == 'spider': p_horn(s, (16, 12, 10), (44, 34, 28), (96, 76, 58), 3)
        else:
            p_cloth(s, (74, 68, 60), (158, 150, 134), (216, 208, 190), 900, 4, .75, 1.1, .3); st = sm(.35, .5, np.sin((np.arctan2(X[:, 0], X[:, 2] + .03) * .14 if k == 'shirt' or k == 'skirt' else X[:, 0]) * 420)); s.col = mix(s.col, s.col * c8(150, 170, 205), .45 * st); s.col = mix(s.col, c8(96, 74, 50), .5 * sm(.58, .78, fbm(X, 9, 14, 4)))
            if 'skin' in s.lab:
                q = Skin('x', X, N); q.cv, q.cc = s.cv, s.cc; p_skin(q, D, M, L, (104, 98, 130), .4, 13, (170, 118, 108)); m = s.is_('skin'); q.col = mix(q.col, c8(66, 54, 44), .6 * sm(.35, .0, X[:, 1]) * fbm(X, 30, 5, 3)); s.col = mix(s.col, q.col, m); s.hgt *= 1 - m; layer(s, 'slipper', ((46, 20, 22), (118, 52, 50), (176, 104, 90)), 6, p_cloth); bt = sm(.0065, .005, np.abs(np.hypot(X[:, 0], ((X[:, 1] - 1.30) % .075) - .0375))) * (N[:, 2] > .3) * (X[:, 1] > .95) * (X[:, 1] < 1.38); s.col = mix(s.col, c8(70, 56, 40), bt)
            s.glow = s.col * .02
    return paint
def ren_clips(G):
    A = Noble(G, sp=(14, 0, 0), nk=(-6, 0, 0)); K = lambda *q: list(q); w_, d_, pl_, _, h_ = G.hd; fr = lambda a, b: np.stack([a, b, np.cross(a, b)], 1); ST = dict(fl=(.0, 0, .05, 0, -4), fr=(.01, 0, -.05, 4, 8)); FO = (.22, .26, .32, .38, .2)
    def bowl(at_, fwd=(.35, .1, .75), crawl=0., show=True):
        """left hand open like a bowl, with the spider in it; at_ in the world of the chest"""
        def f(p):
            c = p.at('Spine2', V(*at_)); fd = unit(V(*fwd)); up = V(0, 1, 0); n = -unit(up - fd * (up @ fd)); n = -n; D = fr(fd, n) @ fr(d_, pl_).T; p.ik('LeftArm', 'LeftForeArm', 'LeftHand', c, V(1, -.8, -.4), D); q = p.at('LeftHand') + D @ (d_ * h_ * (.42 + .10 * crawl)) + n * .030; i = G.ix['Spider']
            if show: p.d[i] = fr(fd, n) @ fr(V(0, 0, 1), V(0, 1, 0)).T @ rot(y=180 + 40 * crawl); p.t[i] = q - G.p('Spider')
        return f
    twl = lambda t: twitch(t, (.21, .012, 1), (.27, .010, -.8), (.66, .014, 1), (.71, .01, -.7))
    A.go('Idle', 5, lambda t: dict(ST, hip=(.020 * S(t), -.035 + .004 * S(t, 2), 0), sp=(16 + 2 * S(t, 2, .1), 4 * S(t), 3 * S(t, 1, .3)), nk=(8 + 4 * S(t, 1, .1), 10 + 8 * S(t, 1, .2) - 34 * float(keys(t, (0, 0), (.44, 0), (.47, 1), (.58, 1), (.62, 0), (1, 0))) + 5 * twl(t), 7 * S(t, 1, .4)), R=(.02 + .02 * S(t, 3), -.18 + .03 * S(t, 5), .50), rp=(1, -.7, -.3), rw=(10, 30), fR=(.12 + .1 * S(t, 6), .34, .45, .5, .3), fL=(.20, .22, .26, .30, .1), jaw=2 + 3 * max(0, S(t, 3)), extra=bowl((.07, -.05 + .01 * S(t, 2), .34), crawl=S(t, 2))), 20)
    tj = lambda t: 8 * max(0., .4 + .5 * math.sin(t * 6.283 * 10) + .4 * math.sin(t * 6.283 * 17 + 1))
    A.go('Talk', 4, lambda t: dict(ST, hip=(.02 * S(t), -.03, .02 * S(t, 2)), sp=(18 + 5 * S(t, 2), 8 * S(t), 4 * S(t, 2, .3)), nk=(-10 + 6 * S(t, 3), 12 * S(t, 2, .1), 9 * S(t, 1, .2)), R=K((0, (.10, -.25, .55)), (.14, (-.06, .16, .52)), (.26, (-.06, .16, .52)), (.38, (.50, -.05, .62)), (.52, (.45, .10, .60)), (.66, (.10, -.20, .62)), (.80, (.35, -.10, .70)), (1, (.10, -.25, .55))), rp=(1, -.6, -.3), rw=K((0, (0, 40)), (.14, (12, 50)), (.38, (-20, 60)), (.8, (-10, 70)), (1, (0, 40))), fR=K((0, FO), (.14, (.0, .55, .7, .75, .5)), (.26, (.0, .55, .7, .75, .5)), (.38, (.05, .08, .1, .14, 0)), (.8, (.05, .08, .1, .14, 0)), (1, FO)), fL=(.20, .22, .26, .30, .1), jaw=tj(t), extra=bowl((.09, -.07 + .02 * S(t, 2), .33), crawl=S(t, 1))))
    A.go('Cower', 3, lambda t: dict(hip=(.008 * S(t, 6), -.42 + .006 * S(t, 5), -.02), hr=(12, 0, 0), sp=(38 + 1.4 * S(t, 4), 3 * S(t), 0), nk=(4 + 3 * S(t, 1, .2), 9 * S(t, 1, .1), 5 * S(t)), L=(-.02, .26 + .01 * S(t, 7), .44), R=(.02, .30 + .01 * S(t, 7, .2), .42), lp=(1, -.4, .1), rp=(1, -.4, .1), lw=(-10, 40), rw=(-10, 40), fL=(.25, .3, .35, .4, .2), fR=(.25, .3, .35, .4, .2), fl=(.04, 0, .20, 22, 10), fr=(.05, 0, .02, 40, 14), jaw=4), 24)
    def laugh(t): q = float(keys(t, (0, 0), (.14, 1), (.80, 1), (1, 0))); s_ = math.sin(t * 6.283 * 13) * q; return dict(ST, hip=(0, -.035 - .03 * q + .008 * s_, 0), sp=(16 + 8 * S(t, 1, .1) * q - 10 * q + 3.5 * s_, 8 * S(t, 1.5) * q, 0), nk=(-4 - 16 * q + 3 * s_, 8 * S(t, 2) * q, 12 * q * S(t, 1)), cl=(4 * q + 3 * s_, 4 * q + 3 * s_), R=K((0, (.02, -.18, .50)), (.14, (-.02, .10, .46)), (.80, (-.02, .08, .46)), (1, (.02, -.18, .50))), rp=(1, -.6, -.2), rw=(10, 50), fR=(.3, .4, .5, .55, .3), fL=(.20, .22, .26, .30, .1), jaw=K((0, 2), (.14, 18), (.8, 16), (1, 2)), extra=bowl((.09, -.05 + .012 * s_, .33), crawl=S(t, 2)))
    A.go('Laugh', 3, laugh)
    A.go('Eat', 3, lambda t: dict(ST, hip=(0, -.035, 0), sp=K((0, (16, 0, 0)), (.20, (22, 4, 0)), (.42, (12, 0, 0)), (1, (16, 0, 0))), nk=K((0, (8, 10, 0)), (.24, (16, 14, 4)), (.44, (-14, 0, 0)), (.60, (-6, 0, 0)), (1, (8, 10, 0))), R=K((0, (.02, -.18, .50)), (.12, (-.20, -.08, .62)), (.25, (-.42, -.16, .66)), (.31, (-.42, -.14, .66)), (.44, (-.20, .30, .50)), (.52, (-.20, .30, .50)), (.68, (.05, -.12, .50)), (1, (.02, -.18, .50))), rp=(1, -.4, -.1), rw=K((0, (10, 30)), (.25, (34, 0)), (.44, (24, 60)), (.7, (10, 30)), (1, (10, 30))), fR=K((0, FO), (.22, (.18, .24, .5, .6, .1)), (.28, (.40, .44, .6, .7, .7)), (.50, (.40, .44, .6, .7, .7)), (.56, FO), (1, FO)), fL=(.20, .22, .26, .30, .1), jaw=(float(keys(t, (0, 2), (.36, 2), (.43, 20), (.50, 3), (1, 2))) + (4 * max(0, math.sin(t * 6.283 * 9)) if .54 < t < .92 else 0)), extra=bowl((.09, -.05, .33), crawl=.5)))
    for cn, (secs, PS) in G.clips.items():
        for p in PS:
            i = G.ix['Spider']
            if np.abs(p.t[i]).max() < 1e-9: D, q = p.world('Spine2'); p.d[i] = D; p.t[i] = q + D @ V(0, .0, .0) - G.p('Spider')
    G.swing(('Idle', 'Talk', 'Cower'), {}, .3, .01)
def renfield_m(out):
    import gc
    G, P = ren_mesh(); gc.collect(); ren_clips(G); print('  arms in the trunk:', armcheck(G, [('Spine2', (0, 1.265, -.030), (.135, .145, .092)), ('Spine1', (0, 1.10, -.015), (.12, .13, .088)), ('Hips', (0, .955, 0), (.13, .10, .095)), ('Head', (0, 1.58, -.01), (.075, .11, .095))], r=(.035, .025)) or 'none', flush=True); return save_(G, P, ren_paint(G), 'renfield_m', 2048, out=out, q=86)
if __name__ == '__main__':
    a = sys.argv[1:]; out = MODELS
    if '--out' in a: i = a.index('--out'); out = a[i + 1]; del a[i:i + 2]
    for n in a or ('quazzon_m', 'renfield_m'): globals()[n](out)
