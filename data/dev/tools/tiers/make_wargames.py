#!/usr/bin/env python3
"""The Herald's gear for the War Games (2026-12-29): Pitborn (level 25, dark leather brown steel with brass and a red stone) and Reaper (level 60, soot black
with bone and a pale green fire), the item files, the icons, and the two flags of Bannerfell.
Run: python3 make_wargames.py ../../../models ../../../data/itm ../../../gfx/icons       (needs numpy, scipy, Pillow, moderngl)
Prices are in Reaper Marks and stand in src/sh_wargames.qc (WG_Shop)."""
import os, sys, numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); [sys.path.insert(0, os.path.join(HERE, p)) for p in ('../icons', '../terrain', '.')]
import make_helmets as H, make_tiers as A, fit_helmets as FH
from make_helmets import unit
from make_weapons import V
A.TIERS['pitborn'] = ((104, 74, 58), (40, 30, 28), (196, 150, 72), (190, 44, 30), .55)
A.TIERS['reaper'] = ((44, 46, 50), (26, 24, 28), (206, 200, 178), (92, 236, 170), .42)
H.TIERS['pitborn'] = ((104, 74, 58), (.15, .10, .09), (.72, .52, .24), (.80, .14, .08), .55)
H.TIERS['reaper'] = ((44, 46, 50), (.09, .09, .10), (.80, .76, .66), (.30, .95, .62), .42)
def horns(M, head, lift, size, up, mat='accent'):
    for s in (1, -1):
        a = s * np.radians(72); e = H.edge_el(head, np.array(a)) + .34; c = head.point(a, e, .006, .02); o = unit(V(np.cos(a) * .2, 0, s)); p = [c - o * .004]
        for t in np.linspace(.12, 1, 11): p.append(c + o * size * .62 * np.sin(t * 1.9) + V(.035 * t * t, up * size * t ** 1.7, 0))
        M.tube(mat, np.array(p), np.interp(np.linspace(0, 1, len(p)), [0, .12, .6, 1], [.0135, .0125, .0075, .0006]), sides=9); M.ball('trim', c, .016, .014, .016, n=8)
def pit(head): M = H.build(head, 'steel'); horns(M, head, 0, .085, 1.15); return M
def reap(head):
    M = H.build(head, 'mithril' if 0 else 'sunstone'); horns(M, head, 0, .13, 1.5)
    for k in range(-2, 3):            # bone teeth over the brow
        a = np.radians(k * 17); r = head.point(a, H.edge_el(head, np.array(a)) + .05, .007, .022); M.tube('accent', [r, r + unit(V(np.cos(a) * .25, 1, np.sin(a) * .25)) * (.040 - .006 * abs(k))], [.0060, .0005], sides=6)
    return M
def flags(d):
    from mdl import G; from PIL import Image, ImageDraw, ImageFilter
    for n, c in ((1, (168, 34, 26)), (2, (34, 84, 172))):
        im = Image.new('RGB', (512, 512), c); r = np.random.default_rng(n); a = np.asarray(im).astype(float); w = np.linspace(0, 6 * np.pi, 512); a[:, 128:] *= (.86 + .16 * np.sin(w[128:] * 1.3))[None, :, None]; a *= (1 + .05 * r.standard_normal((512, 512)))[..., None]; a[:, :64] = np.array((92, 66, 44)) * (1 + .12 * np.sin(np.arange(512) / 9.)[:, None, None]); a[:, 64:128] = np.array((206, 168, 84)); im = Image.fromarray(a.clip(0, 255).astype(np.uint8)); q = ImageDraw.Draw(im); g = (226, 196, 120)
        q.rectangle([136, 8, 504, 503], outline=g, width=9)
        if n == 1: q.polygon([(320, 90), (352, 250), (430, 250), (352, 285), (336, 430), (320, 460), (304, 430), (288, 285), (210, 250), (288, 250)], fill=g)            # a blade
        else: q.ellipse([232, 150, 408, 326], outline=g, width=16); [q.polygon([(320 + 118 * np.cos(t), 238 + 118 * np.sin(t)), (320 + 92 * np.cos(t + .16), 238 + 92 * np.sin(t + .16)), (320 + 92 * np.cos(t - .16), 238 + 92 * np.sin(t - .16))], fill=g) for t in np.arange(8) * np.pi / 4]; q.ellipse([290, 208, 350, 268], fill=g)  # a sun
        im = im.filter(ImageFilter.GaussianBlur(.6)); m = G(); wood = (.01, 0, .115, 1); brass = (.135, 0, .24, 1); m.tube([(0, 0, -14), (0, 0, 60), (0, 0, 142)], [2.3, 2.1, 1.8], 10, wood, 3); m.tube([(0, 0, 140), (0, 0, 144), (0, 0, 150), (0, 0, 162)], [2.2, 3.4, 2.6, .3], 10, brass, 1); m.tube([(0, 0, -2), (0, 0, 3)], [7, 3], 10, brass, 1); m.tube([(-3, 0, 134), (30, 0, 135), (62, 0, 134)], [1.2, 1.2, .8], 8, brass, 1)
        X = np.linspace(3, 60, 13); Z = np.linspace(133, 66, 11); f = lambda x, z: 4.2 * np.sin(x / 9. + (133 - z) / 24.) * (x / 60) * (.35 + (133 - z) / 90); tail = lambda x, z: z - (10 * abs(np.sin((x - 3) / 57 * np.pi * 1.5)) if z < 67 else 0)
        for i in range(12):
            for j in range(10): P = [(x, f(x, z), tail(x, z)) for x, z in ((X[i], Z[j]), (X[i + 1], Z[j]), (X[i + 1], Z[j + 1]), (X[i], Z[j + 1]))]; u = lambda x: .255 + .74 * (x - 3) / 57; v = lambda z: (133 - z) / 67; m.quad(P, (u(X[i]), v(Z[j]), u(X[i + 1]), v(Z[j + 1])))
        print(f'wg_flag{n}', m.save(f'{d}/wg_flag{n}.glb', im, rough=.85, name=f'wg_flag{n}'))
TIER = {'Pitborn': (25, dict(armor=14, helmet=11, greaves=11, shoulders=11, boots=7, gloves=3), dict(armor='Cut from what the last owner had no more use for.', helmet='The horns are for show. Mostly.', greaves='The dents are all on the front.', shoulders='Made broad, so that nobody asks twice.', boots='They know every stone of the Ring.', gloves='Good for one more round.')),
        'Reaper': (60, dict(armor=30, helmet=22, greaves=23, shoulders=23, boots=13, gloves=7), dict(armor='It is cold on the inside, however long you wear it.', helmet='What it sees, it counts.', greaves='They only ever walk forward.', shoulders='Every notch has a name. The names are gone.', boots='You will not hear them. That is the point.', gloves='A light touch, and a last one.'))}
if __name__ == '__main__':
    d, itm, ico = sys.argv[1:4]; flags(d)
    if '-flags' in sys.argv: sys.exit()
    for sfx, (body, off) in H.BODIES.items():
        head = H.Head(H.head_points(d, body, off)); [H.write(f(head), n, f'{d}/helmet_{n}{sfx}.glb') for n, f in (('pitborn', pit), ('reaper', reap))]
    for p in A.PIECES:
        for sfx in ('', '_f'): [A.build(f'{d}/{p}0{sfx}.glb', f'{d}/{p}_{t}{sfx}.glb', t, p) for t in ('pitborn', 'reaper')]
    for n, (lv, val, line) in TIER.items():
        for p, a in val.items(): open(f'{itm}/{n.lower()}{p}.txt', 'w').write(f'price=10\nname={n} {p.capitalize()}\narmor={a}\nrequired_level={lv}\ndescription=^2{n} {p.capitalize()}^7\ndescription={line[p]}\ndescription=^5Armor Power:^7 {a}\ndescription=^5Resolve:^7 2% less damage from players\ndescription=\ndescription=^6Required Level:^7 {lv}\n')
    import make_dusk as I
    f = ((.28, -.12, -1), (0, 1, 0)); m = lambda k, t: f'{d}/{k}_{t}.glb'; q = lambda t, k: f'{ico}/item_{t}{k}.png'
    for t in ('pitborn', 'reaper'): I.icon(I.draw(m('helmet', t), (-1, -.12, -.55), (0, 1, 0)), q(t, 'helmet'), 0, 226); [I.icon(I.draw(m(k, t), *f), q(t, k), 0, 226) for k in ('armor', 'greaves')]; I.icon(I.draw(m('boots', t), (-.9, -.25, -1), (0, 1, 0)), q(t, 'boots'), 0, 220); I.icon(I.draw(m('shoulders', t), (-.35, -.35, -1), (0, 1, 0), 1), q(t, 'shoulders'), 0, 226); I.icon(I.draw(m('gloves', t), (0, -1, -.25), (0, 0, 1), 1), q(t, 'gloves'), 60, 236)
