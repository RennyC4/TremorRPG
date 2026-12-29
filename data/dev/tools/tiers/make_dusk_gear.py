#!/usr/bin/env python3
"""Gear of the Duskmarch (2026-12-28): Nightsteel (level 80, silver in black steel), Bloodforged (level 95, Castle Dracula) and the single pieces.
Run: python3 make_dusk_gear.py <models dir>. Then fit_helmets.py <models> nightsteel bloodforged. Capes: tools/cloth/make_capes.py"""
import os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import make_helmets as H, make_tiers as A
from make_helmets import Mesh, unit
from make_weapons import V, TAU, hilted, kite, bow, save, grip, jewel, blade, quillon
from make_mauls import maul, block
from make_whips import whip
#               base, lining, trim, stone, roughness
PAL = {'nightsteel':  ((56, 62, 82), (.10, .10, .14), (.80, .84, .92), (.50, .70, 1.0), .36),
       'bloodforged': ((44, 34, 40), (.20, .03, .05), (.82, .62, .28), (.95, .05, .08), .38),
       'gatekeeper':  ((70, 50, 36), (.13, .12, .13), (.34, .32, .34), (.70, .10, .06), .8),
       'firebeard':   ((96, 100, 110), (.30, .19, .11), (.84, .62, .30), (.66, .58, .44), .5),
       'minute':      ((40, 38, 44), (.12, .10, .10), (.86, .70, .36), (.95, .88, .70), .4),
       'mircalla':    ((206, 206, 216), (.26, .05, .12), (.90, .74, .42), (.90, .06, .16), .3),
       'emberlash':   ((46, 26, 20), (.12, .10, .10), (.95, .42, .08), (1.0, .55, .10), .6),
       'bloodline':   ((58, 16, 18), (.16, .06, .06), (.74, .70, .62), (.90, .04, .06), .5),
       'stakewall':   ((98, 74, 50), (.16, .14, .13), (.42, .40, .40), (.45, .06, .05), .9),
       'ilona':       ((40, 36, 42), (.14, .12, .15), (.86, .86, .92), (.90, .05, .12), .3)}
H.TIERS.update(PAL)
A.TIERS['nightsteel'] = ((52, 58, 78), (24, 25, 34), (198, 208, 226), (128, 172, 246), .36)
A.TIERS['bloodforged'] = ((46, 36, 42), (34, 14, 18), (208, 158, 74), (220, 16, 26), .38)
A.TIERS['stitched'] = ((150, 122, 100), (52, 34, 30), (44, 30, 28), (120, 20, 22), .8)
C = V(.134, .031, 0)

def batwing(M, root, out, up, size, mat='base', bone='accent', n=4, both=V(0, 1, 0)):
    """a wing of n fingers from root: out and up span its plane, both = the way its faces look"""
    out, up, both = unit(V(*out)), unit(V(*up)), unit(V(*both)); tips = []
    wrist = root + (up * .34 + out * .20) * size
    M.tube(bone, [root, root + (up * .20 + out * .05) * size, wrist], [.055 * size, .05 * size, .045 * size], sides=6)
    for k in range(n):
        a = np.radians(62 - 100 * k / (n - 1)); l = size * (1.0 - .12 * k); tip = wrist + (out * np.cos(a) + up * np.sin(a)) * l * .78; mid = (wrist + tip) / 2 + (up * .06 + out * .03) * size; tips.append((mid, tip))
        M.tube(bone, [wrist, mid, tip], [.036 * size, .024 * size, .003 * size], sides=5)
    u = np.linspace(0, 1, 7)[:, None]; curve = lambda m, t: wrist * (1 - u) ** 2 + 2 * m * u * (1 - u) + t * u ** 2
    edges = [curve(*t) for t in tips] + [wrist + (root - wrist) * u * .9]
    for a, b in zip(edges, edges[1:]):
        v = np.linspace(0, 1, 5); G = a[:, None] * (1 - v)[None, :, None] + b[:, None] * v[None, :, None]; G = G + (wrist - G) * (.26 * np.sin(np.pi * v) ** 1 * u ** 2)[..., None]
        for s in (1, -1): M.grid(mat, G + both * s * .010 * size, out=both * s)

def thorns(M, P, r, n, l, mat='accent', plane=(1, 0, 0)):
    P = np.asarray(P, float); d = unit(np.gradient(P, axis=0))
    for k, i in enumerate(np.linspace(1, len(P) - 2, n).astype(int)):
        s = 1 if k % 2 else -1; o = V(*plane) * s; M.tube(mat, [P[i], P[i] + o * l * .5 + d[i] * l * .15, P[i] + o * l + d[i] * l * .6], [r, r * .7, .0003], sides=5)

def night_blade(kind):
    M = hilted('mithril', kind); d = kind == 'dagger'; k = .7 if d else 1.; c = V(.133, .027, 0) if d else C; z0, z1 = (.075, .23) if d else (.10, .46)
    z = np.linspace(z0, z1, 60); s = (z - z0) / (z1 - z0)                                              # a thorn branch in silver up the blade
    for q in (1, -1):
        P = c + np.stack([np.sin(s * TAU * 1.5) * .0085 * k * (1 - .5 * s), 0 * z + q * (.0075 * k + .0016), z], 1); M.tube('accent', P, .0014, sides=5); thorns(M, P, .0013, 9, .008 * k)
    g = c + V(0, 0, (.055 if d else .072) + .034 * k)                                                   # the cross
    for q in (1, -1): M.tube('accent', [g + V(0, q * .010 * k, -.020 * k), g + V(0, q * .010 * k, .036 * k)], .0030 * k, sides=6); M.tube('accent', [g + V(-.015 * k, q * .010 * k, .014 * k), g + V(.015 * k, q * .010 * k, .014 * k)], .0030 * k, sides=6)
    return M
def blood_blade(kind):
    M = hilted('sunstone', kind); d = kind == 'dagger'; k = .7 if d else 1.; c = V(.133, .027, 0) if d else C; g = c + V(0, 0, .055 if d else .072)
    for s in (1, -1): batwing(M, g + V(s * .018 * k, 0, 0), (s, 0, .15), (s * .25, 0, 1), .098 * k)
    z = np.linspace(g[2] + .05 * k, (.33 if d else .60), 7)
    for q, zz in enumerate(z[:-1]):
        for s in (1, -1): w = (.022 if d else .031) * .96; M.tube('gem', [c + V(s * w, 0, zz), c + V(s * (w + .006 * k), 0, zz + .012 * k), c + V(s * (w + .004 * k), 0, zz + .030 * k)], [.0030 * k, .0024 * k, .0003], sides=5)
    return M
def shield_night():
    M = kite('mithril')
    for a, b in (((0, -.10), (0, .30)), ((-.12, .02), (.12, .02))): M.tube('accent', [V(a[0], -.052, a[1]), V((a[0] + b[0]) / 2, -.064, (a[1] + b[1]) / 2), V(b[0], -.052, b[1])], .0085, sides=8)
    for q in range(8): e = q * TAU / 8 + TAU / 16; M.tube('accent', [V(.03 * np.cos(e), -.058, .02 + .03 * np.sin(e)), V(.075 * np.cos(e), -.050, .02 + .075 * np.sin(e))], [.0045, .0004], sides=5)
    return M
def shield_blood():
    M = kite('steel')
    for s in (1, -1): batwing(M, V(s * .022, -.092, .02), (s, 0, -.15), (0, 0, -1) , .185, both=V(0, -1, 0))
    p = np.linspace(0, 1, 30); S = np.stack([.028 * np.sin(p * 7), -.058 - 0 * p, -.10 + .40 * p], 1); M.tube('accent', S, .013 * (1 - p) + .002, sides=8); M.ball('accent', S[0], .017, .013, .021, n=8)
    for s in (1, -1): M.tube('accent', [S[0], S[0] + V(s * .014, -.002, -.02), S[0] + V(s * .024, -.002, -.045)], [.006, .004, .0004], sides=5); M.ball('gem', S[0] + V(s * .008, -.012, 0), .004, .004, .004, n=6)
    return M
def bow_night():
    M = bow('mithril'); s = np.linspace(0, 1, 40)
    for e in (1, -1): thorns(M, np.stack([.086 - .07 * s ** 1.8, .027 + 0 * s, e * (.14 + .28 * s)], 1), .0026, 8, .016)
    return M
def bow_blood():
    M = bow('sunstone')
    for e in (1, -1): batwing(M, V(.092, .027, e * .10), (1, 0, .1 * e), (.15, 0, e), .150)
    return M
def maul_night():
    M = maul('mithril'); h = C + V(0, 0, .60)
    for q in (1, -1): y = q * .064; M.tube('accent', [h + V(0, y, -.056), h + V(0, y * 1.06, .056)], .0062, sides=6); M.tube('accent', [h + V(-.036, y, .020), h + V(.036, y, .020)], .0062, sides=6)
    return M
def maul_blood():
    M = maul('sunstone'); h = C + V(0, 0, .60)
    for s in (1, -1): batwing(M, h + V(s * .03, 0, .062), (s, 0, .1), (0, 0, 1), .135)
    M.tube('accent', [h + V(0, 0, .06), h + V(0, 0, .13), h + V(0, 0, .20)], [.018, .014, .0008], sides=8); return M
def whip_t(tier, coil, extra):
    M = whip(tier, coil); c = V(.133, .027, 0)
    if extra == 'blood' or extra == 'line':
        for s in (1, -1): batwing(M, c + V(s * .012, 0, .070), (s, 0, .2), (0, 0, 1), .060)
    if extra in ('night', 'line') and coil:                                                            # barbs along the loops
        s = np.linspace(0, 1, 130); a = s * 3.25 * TAU; R = .074 + .016 * np.sin(s * 9) - .010 * s; o = c + V(0, 0, .203); P = o + np.stack([np.sin(a) * R, .020 * (s * 2 - 1) + .006 * np.sin(a), -np.cos(a) * R * 1.12], 1)
        for i in range(12, 128, 7 if extra == 'night' else 5): d = unit(P[i] - o); M.tube('accent', [P[i] + d * .004, P[i] + d * .013, P[i] + d * .024 + V(0, .006, 0)], [.0032, .0022, .0002], sides=5)
    return M
def gatekeeper():
    """a beam of oak, iron bound, nails through the end"""
    M = Mesh(); R = np.random.default_rng(3); h = C + V(0, 0, .56); block(M, 'base', h, .070, .062, .150, .010); a = np.linspace(0, TAU, 17)[:-1]
    M.tube('trim', [C + V(0, 0, z) for z in (-.30, 0, .42)], [.018, .019, .023], sides=9); M.ball('accent', C + V(0, 0, -.31), .027, .027, .024, n=9)
    for z in (-.105, 0, .105): block(M, 'accent', h + V(0, 0, z), .0755, .0675, .017, .004)
    for z in (-.055, .055, .135):
        for s in (1, -1): p = h + V(s * .068, R.uniform(-.03, .03), z); M.tube('accent', [p, p + V(s * .030, 0, .006), p + V(s * .062, 0, .004)], [.0085, .0065, .0005], sides=5)
        for s in (1, -1): p = h + V(R.uniform(-.03, .03), s * .06, z); M.tube('accent', [p, p + V(0, s * .045, .004)], [.0075, .0005], sides=5)
    for k in range(3): M.tube('accent', (h + V(.05 - .05 * k, .075, -.12 + .10 * k)) + np.stack([np.cos(a) * .020, 0 * a, np.sin(a) * .014], 1), .0045, closed=True)
    return M
def firebeard():
    """Quazzon's hammer: worn grey steel, bronze bands, a pale mark on the handle"""
    M = Mesh(); a = np.linspace(0, TAU, 17)[:-1]; h = C + V(0, 0, .60); M.tube('trim', [C + V(0, 0, z) for z in (-.28, 0, .3, .56)], [.0175, .0175, .018, .0195], sides=10); M.ball('accent', C + V(0, 0, -.29), .026, .026, .026, n=10)
    M.tube('gem', [C + V(0, 0, .13), C + V(0, 0, .18)], .0188, sides=10)
    for z in (-.12, .09, .22, .40): M.tube('accent', C + np.stack([np.cos(a) * .0195, np.sin(a) * .0195, np.full(16, z)], 1), .0045, closed=True)
    block(M, 'base', h, .080, .060, .068, .012); [block(M, 'base', h + V(q * .118, 0, 0), .034, .070, .080, .014) for q in (1, -1)]; [block(M, 'accent', h + V(q * .076, 0, 0), .010, .064, .073, .004) for q in (1, -1)]
    for q in (1, -1):                                                                                  # a beard of flames in bronze on both cheeks
        for k in range(7): x = (k - 3) * .017; M.tube('accent', [h + V(x, q * .061, .040), h + V(x * 1.1 + .006 * (-1) ** k, q * .066, .005), h + V(x * .8, q * .062, -.050 + .010 * abs(k - 3))], [.0062, .0060, .0006], sides=6)
        M.ball('accent', h + V(0, q * .060, .046), .016, .008, .012, n=8)
    block(M, 'accent', h + V(0, 0, .072), .026, .024, .010, .004); return M
def minute():
    """the big hand of the castle clock"""
    M = Mesh(); grip(M, C, -.125, .045, .0155); M.ball('accent', C + V(0, 0, -.138), .022, .018, .022, n=10); a = np.linspace(0, TAU, 33)[:-1]
    for r, w, z in ((.044, .0075, .092), (.024, .0045, .092)): M.tube('accent', C + V(0, 0, z) + np.stack([np.cos(a) * r, 0 * a, np.sin(a) * r], 1), w, closed=True)
    for e in range(6): q = e * TAU / 6; d = V(np.cos(q), 0, np.sin(q)); M.tube('accent', [C + V(0, 0, .092) + d * .010, C + V(0, 0, .092) + d * .042], .0030)
    M.ball('gem', C + V(0, 0, .092), .010, .012, .010, n=8); blade(M, C, .132, .735, lambda u: .0215 * (1 - .55 * u) * np.clip((1 - u) / .10, 0, 1) ** .8 + .024 * np.exp(-((u - .74) / .055) ** 2), .0072, 'accent')
    for s in (1, -1):                                                                                  # filigree leaf before the tip
        for z, l in ((.50, .050), (.56, .040), (.62, .026)): M.tube('accent', [C + V(s * .010, 0, z), C + V(s * (.018 + l * .7), 0, z + .010), C + V(s * (.012 + l * .5), 0, z + .045), C + V(s * .010, 0, z + .058)], [.0040, .0044, .0036, .0010], sides=6)
        M.tube('accent', [C + V(s * .045, 0, .10), C + V(s * .075, 0, .088), C + V(s * .092, 0, .112)], [.0085, .0065, .0008], sides=7)
    return M
def mircalla():
    M = hilted('mithril', 'dagger'); c = V(.133, .027, 0)
    for s in (1, -1):
        for y in (1, -1): p = c + V(s * .036, y * .004, .052); e = np.linspace(0, 3.6, 22); r = .014 * (1 - e / 4.4); M.tube('accent', p + np.stack([s * r * np.cos(e), 0 * e, r * np.sin(e)], 1), .0022)
    for k, z in enumerate((.12, .17, .22)):
        for y in (1, -1): M.tube('gem', [c + V(0, y * .0068, z), c + V(.001, y * .0072, z + .018), c + V(0, y * .0068, z + .034)], [.0034, .0026, .0003], sides=6)
    return M
def stakewall():
    """sharpened stakes side by side, two beams nailed over them"""
    M = Mesh(); R = np.random.default_rng(8)
    for k in range(7):
        x = (k - 3) * .056; t = -.20 - .07 * (1 - abs(k - 3) / 3) + R.uniform(-.02, .02); b = .33 + .10 * (1 - abs(k - 3) / 3) + R.uniform(-.02, .02); y = -.030 + .012 * abs(k - 3) / 3 ; r = .0275 + R.uniform(-.002, .002)
        M.tube('base', [V(x, y, t), V(x, y, t + .06), V(x, y, 0), V(x, y, b - .08), V(x, y, b)], [.0015, r * .9, r, r, .0015], sides=8)
    for z in (-.075, .20):
        block(M, 'trim', V(0, -.062, z), .186, .010, .020, .004)
        for k in range(7): M.ball('accent', V((k - 3) * .056, -.074, z), .0085, .006, .0085, n=6)
    for k, (z, x) in enumerate(((.06, .05), (.10, -.06), (.02, -.10))): M.tube('gem', [V(x, -.052, z - .05), V(x + .004, -.057, z), V(x, -.052, z + .07)], [.004, .010, .002], sides=6)
    for z, w in ((0., .008), (-.085, .010)): u = np.linspace(-1, 1, 14); M.tube('trim', np.stack([u * .085, .008 + .052 * (1 - u ** 4), 0 * u + z], 1), w, sides=8)
    return M
def helmet_blood(head):
    M = H.build(head, 'steel'); sp = .028; e = H.edge_el(head, np.array(np.pi / 2))
    for s in (1, -1):
        hub = head.point(s * np.radians(88), e + .30, .010, sp); batwing(M, hub, (-.75, 0, s * .35), (-.12, 1, s * .10), .150, both=V(.3, 0, s)); M.ball('gem', hub + V(0, 0, s * .006), .011, .011, .008)
    return M
def helmet_night(head):
    M = H.build(head, 'mithril'); f = head.point(0, H.edge_el(head, np.array(0.)) + .16, .010, .034); M.tube('accent', [f, f + V(.004, .055, 0)], .0040); M.tube('accent', [f + V(.003, .036, -.018), f + V(.003, .036, .018)], .0036)
    return M
def crown(head):
    M = Mesh(); az = np.linspace(0, TAU, 61)[:-1]; e0 = np.radians(33) + 0 * az; ring = lambda l, d: head.point(az, e0 + d, l, .01)
    M.tube('accent', ring(.007, 0), .0048, closed=True); M.tube('base', ring(.007, .07), .0036, closed=True); M.tube('accent', ring(.007, .14), .0040, closed=True)
    for k in range(13):
        a = np.radians((k - 6) * 24); p = head.point(a, np.radians(33) + .12, .008, .01); u_ = unit(V(np.cos(a) * .28, 1, np.sin(a) * .28)); h = .072 - .0065 * abs(k - 6)
        M.tube('accent', [p, p + u_ * h * .5, p + u_ * h], [.0062, .0040, .0004], sides=6)
        q = head.point(a + np.radians(12), np.radians(33) + .07, .012, .01); M.ball('gem', q, .0052, .0062, .0052, n=6) if k < 12 else 0
        if k % 2 == 0: M.ball('gem', p + u_ * h * .30, .0062, .0085, .0062, n=6)
    return M
# ---- ornament on the body armor: an emblem and enamel in the paint, wings and thorns as real geometry on the shoulders
def emblem(tier):
    """512 x 512 mask, one metre / 2.2 wide, middle of the breast"""
    from PIL import Image, ImageDraw
    m = Image.new('L', (512, 512), 0); d = ImageDraw.Draw(m); X = lambda *q: [(256 + x, 256 + y) for x, y in q]
    if tier == 'nightsteel':
        d.polygon(X((-11, -120), (11, -120), (13, -30), (90, -34), (90, -12), (13, -14), (6, 170), (0, 200), (-6, 170), (-13, -14), (-90, -12), (-90, -34), (-13, -30)), fill=255); d.ellipse([256 - 34, 256 - 57, 256 + 34, 256 + 11], outline=255, width=8)
        for s in (1, -1): d.arc([256 + min(s * 20, s * 150), 170, 256 + max(s * 20, s * 150), 330], 100 if s > 0 else 300, 240 if s > 0 else 80, fill=255, width=6)
    else:
        for s in (1, -1): d.polygon(X((0, -18), (s * 26, -52), (s * 90, -112), (s * 176, -96), (s * 156, -58), (s * 166, -6), (s * 128, -28), (s * 104, 32), (s * 74, 0), (s * 44, 54), (s * 22, 30), (0, 90)), fill=255); d.polygon(X((s * 4, -30), (s * 22, -62), (s * 24, -20)), fill=255)
    return np.asarray(m) / 255.
_paint, _E = A.paint, {}
def paint(tier, piece, pos, nrm, lum, rim_pts, rivets):
    col = _paint(tier, piece, pos, nrm, lum, rim_pts, rivets)
    if tier not in ('nightsteel', 'bloodforged'): return col
    base, _, trim, inlay, _ = A.TIERS[tier]; sh = np.clip(col @ [.3, .59, .11] / (np.dot(base, [.3, .59, .11])), .35, 1.5)[:, None]; axis, sp, *_ = A.PIECES[piece]; co = np.abs(pos[:, 0]) if axis == 0 else pos[:, 1]; band = np.floor(co / sp).astype(int); plain = np.abs(col / sh - np.array(base)).max(1) < 26
    if tier == 'bloodforged': k = plain & (band % 2 == 0); col[k] = np.array((82, 11, 19)) * sh[k]                     # red enamel on every other plate
    else:                                                                                                              # silver scroll work along the plates
        f = np.mod(co, sp) / sp; q = (pos[:, 0] if axis == 1 else pos[:, 1]) * 60 + pos[:, 2] * 60; k = plain & (np.abs(f - .5 - .26 * np.sin(q)) < .035); col[k] = np.array(trim) * .55 * sh[k]
    if piece == 'armor':
        m = _E.setdefault(tier, emblem(tier)); c = pos[:, 1].max() - .185; u = ((pos[:, 0] * (1 if tier else 1)) * 1130 + 256).astype(int); v = ((c - pos[:, 1]) * 1130 + 256).astype(int); ok = (np.abs(nrm[:, 2]) > .30) & (u >= 1) & (u < 511) & (v >= 1) & (v < 511); w = np.zeros(len(pos)); w[ok] = m[v[ok], u[ok]]
        from scipy import ndimage
        e = ndimage.maximum_filter(m, 13); r = np.zeros(len(pos)); r[ok] = e[v[ok], u[ok]]; col[(r > .5)] *= .45; k = w > .5; col[k] = np.array(trim) * np.clip(sh[k], .8, 1.3)
    return np.clip(col, 0, 255)
A.paint = paint
def append(path, M, tier):
    """put mesh M on a skinned piece: every new point follows the bone weights of the nearest old one"""
    import json, struct, tempfile
    from scipy.spatial import cKDTree
    from make_tiers import glb_load, acc_f, acc_raw
    t = tempfile.mktemp('.glb'); save(M, tier, t); a, ab = glb_load(t); os.remove(t); js, b = glb_load(path); b = bytearray(b); at0 = js['meshes'][0]['primitives'][0]['attributes']; P0 = acc_f(js, b, at0['POSITION']); J0 = acc_raw(js, b, at0['JOINTS_0']).reshape(-1, 4); W0 = acc_f(js, b, at0['WEIGHTS_0']); T = cKDTree(P0)
    def put(x, ct, ty, tgt=34962):
        while len(b) % 4: b.append(0)
        js['bufferViews'].append(dict(buffer=0, byteOffset=len(b), byteLength=x.nbytes, target=tgt)); b.extend(x.tobytes()); q = dict(bufferView=len(js['bufferViews']) - 1, componentType=ct, count=len(x), type=ty)
        if ty == 'VEC3': q.update(min=x.min(0).tolist(), max=x.max(0).tolist())
        js['accessors'].append(q); return len(js['accessors']) - 1
    for m in a['meshes']:
        for p in m['primitives']:
            P = acc_f(a, ab, p['attributes']['POSITION']).astype('f4'); N = acc_f(a, ab, p['attributes']['NORMAL']).astype('f4'); I = acc_raw(a, ab, p['indices']).reshape(-1).astype('u4'); i = T.query(P)[1]; mt = json.loads(json.dumps(a['materials'][p['material']])); mt.get('pbrMetallicRoughness', {}).pop('baseColorTexture', None); mt['name'] = tier + '_' + str(mt.get('name', ''))
            if 'baseColorFactor' not in mt['pbrMetallicRoughness']: mt['pbrMetallicRoughness']['baseColorFactor'] = [*((np.array(PAL[tier][0]) / 255.) ** 2.2), 1]
            js['materials'].append(mt); js['meshes'][0]['primitives'].append(dict(attributes=dict(POSITION=put(P, 5126, 'VEC3'), NORMAL=put(N, 5126, 'VEC3'), TEXCOORD_0=put(np.zeros((len(P), 2), 'f4') + .5, 5126, 'VEC2'), JOINTS_0=put(J0[i].astype('u1'), 5121, 'VEC4'), WEIGHTS_0=put(W0[i].astype('f4'), 5126, 'VEC4')), indices=put(I, 5125, 'SCALAR', 34963), material=len(js['materials']) - 1))
    while len(b) % 4: b.append(0)
    js['buffers'][0]['byteLength'] = len(b); j = json.dumps(js, separators=(',', ':')).encode(); j += b' ' * (-len(j) % 4)
    open(path, 'wb').write(struct.pack('<4sII', b'glTF', 2, 28 + len(j) + len(b)) + struct.pack('<I4s', len(j), b'JSON') + j + struct.pack('<I4s', len(b), b'BIN\0') + bytes(b))
def shoulders(tier, female):
    """x = to the side, y = up, z = forward"""
    M = Mesh(); k = .80 if female else 1.
    for s in (1, -1):
        c = V(s * (.200 if female else .262), 1.462 if female else 1.480, -.020 if female else -.050)
        if tier == 'bloodforged':
            batwing(M, c + V(0, 0, -.015), (s, -.05, -.55), (s * .10, 1, -.12), .150 * k, both=V(.5 * s, 0, 1)); M.ball('gem', c + V(0, .012, .040), .014 * k, .011 * k, .014 * k, n=9); M.tube('accent', [c + V(-s * .05, .004, .045), c + V(0, .010, .052), c + V(s * .06, -.012, .045)], [.005, .008, .003], sides=6)
        else:
            for q, (x, l) in enumerate(((-.035, .060), (.012, .082), (.060, .062))): r = c + V(s * x, .002 - .018 * (q == 2), 0); M.tube('accent', [r, r + V(s * .008, l * .5, -.006), r + V(s * .026, l, -.022)], [.0105 * k, .0072 * k, .0004], sides=7); M.ball('accent', r, .013 * k, .009 * k, .013 * k, n=8)
            M.ball('gem', c + V(0, .004, .046), .010 * k, .010 * k, .008 * k, n=8)
    return M
if __name__ == '__main__':
    d = sys.argv[1]; J = {}
    for k in ('sword', 'dagger'): J[k + '_nightsteel'] = (night_blade(k), 'nightsteel'); J[k + '_bloodforged'] = (blood_blade(k), 'bloodforged')
    J.update(shield_nightsteel=(shield_night(), 'nightsteel'), shield_bloodforged=(shield_blood(), 'bloodforged'), bow_nightsteel=(bow_night(), 'nightsteel'), bow_bloodforged=(bow_blood(), 'bloodforged'), maul_nightsteel=(maul_night(), 'nightsteel'), maul_bloodforged=(maul_blood(), 'bloodforged'),
             maul_gatekeeper=(gatekeeper(), 'gatekeeper'), maul_firebeard=(firebeard(), 'firebeard'), sword_minutehand=(minute(), 'minute'), dagger_mircalla=(mircalla(), 'mircalla'), shield_stakewall=(stakewall(), 'stakewall'))
    for n, t, x in (('nightsteel', 'mithril', 'night'), ('bloodforged', 'sunstone', 'blood'), ('bloodline', 'sunstone', 'line'), ('emberlash', 'sunstone', 'night')): J['whip_' + n] = (whip_t(t, 1, x), n); J['whiph_' + n] = (whip_t(t, 0, x), n)
    for n, (M, t) in J.items(): print(n, save(M, t, f'{d}/{n}.glb'), end='  ')
    for sfx, (body, off) in H.BODIES.items():
        head = H.Head(H.head_points(d, body, off)); [print(n + sfx, H.write(f(head), n, f'{d}/helmet_{n}{sfx}.glb'), end='  ') for n, f in (('nightsteel', helmet_night), ('bloodforged', helmet_blood), ('ilona', crown))]
    print()
    if '-w' not in sys.argv:
        for piece in A.PIECES:
            for sfx in ('', '_f'):
                for t in ('nightsteel', 'bloodforged'): o = f'{d}/{piece}_{t}{sfx}.glb'; A.build(f'{d}/{piece}0{sfx}.glb', o, t, piece); piece == 'shoulders' and append(o, shoulders(t, bool(sfx)), t)
        for sfx in ('', '_f'): A.build(f'{d}/gloves0{sfx}.glb', f'{d}/gloves_stitched{sfx}.glb', 'stitched', 'gloves')
