#!/usr/bin/env python3
"""Herbalism (2026-12-29): the six herbs and the alchemy table (models/), all icons (gfx/icons/) and the item files (data/itm/).
python3 make_herbs.py   (needs numpy, PIL; the herb icons need moderngl). The recipes and numbers are in dev/src/sh_herbs.qc: this checks that a potion never sells for more than its herbs."""
import os, sys, math, re, json, struct, numpy as np
H = os.path.dirname(os.path.abspath(__file__)); D = H + '/../../../'; sys.path[:0] = [H + '/../tiers', H + '/../icons']
import make_helmets as mh
from make_helmets import Mesh
from make_weapons import V, TAU, save
from make_mauls import block
U = 1 / 32.                                                             # written in game units, z up; -y here is the front (+x in the game)
T = mh.TIERS                                                            # stalk, leaf, flower, glow
T['meadowbell'] = ((70, 112, 44), (.09, .24, .04), (.07, .10, .70), (.85, .58, .06), .9)
T['mirewort'] = ((58, 74, 40), (.03, .13, .035), (.20, .075, .02), (.55, .50, .20), .9)
T['stonethyme'] = ((128, 126, 118), (.17, .27, .11), (.62, .10, .38), None, .95)
T['sunthistle'] = ((112, 108, 50), (.27, .27, .07), (.90, .26, .02), (1.0, .62, .06), .9)
T['frostleaf'] = ((120, 158, 170), (.22, .50, .66), (.50, .78, .90), (.25, .65, 1.0), .5)
T['gravebloom'] = ((46, 42, 48), (.045, .07, .055), (.30, .008, .03), (.95, .25, .08), .8)
T['alchemy'] = ((98, 68, 42), (.16, .15, .145), (.08, .34, .14), (.36, .05, .32), .8)
unit = lambda v: v / (np.linalg.norm(v) + 1e-9)
def tube(M, m, P, r, n=5): M.tube(m, [V(*p) * U for p in P], [q * U for q in np.broadcast_to(r, len(P))], sides=n)
def ball(M, m, c, rx, ry=None, rz=None, n=6): ry = ry or rx; rz = rz or rx; M.ball(m, V(*c) * U, rx * U, rz * U, ry * U, rot=np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]], float), n=n)
def leaf(M, m, a, b, w, t=.35, n=6):
    a, b = V(*a), V(*b); y = unit(b - a); x = unit(np.cross(y, V(0, 0, 1)) + V(1e-6, 0, 0)); z = np.cross(x, y); M.ball(m, (a + b) / 2 * U, w * U, np.linalg.norm(b - a) / 2 * U, t * U, rot=np.stack([x, y, z], 1), n=n)
P2 = lambda a, r, z: (r * math.cos(a), r * math.sin(a), z)
def meadowbell():
    M = Mesh()
    for k in range(7): a = k * TAU / 7 + .3; leaf(M, 'trim', P2(a, 1, 0), P2(a, 9, 6 + k % 3), 1.6)
    for k in range(5):
        a = k * TAU / 5; h = 17 + 3 * (k % 3); tube(M, 'base', [P2(a, 1, 0), P2(a, 2.5, h * .7), P2(a, 5, h), P2(a, 7.5, h - .5), P2(a, 8.6, h - 2)], .45, 4)
        x, y, z = P2(a, 8.6, h - 2); tube(M, 'accent', [(x, y, z), (x, y, z - 1), (x, y, z - 3.5), (x, y, z - 5.4)], [.6, 1.7, 2.1, 3.0], 7); ball(M, 'gem', (x, y, z - 5.6), .8, n=4)
    return M
def mirewort():
    M = Mesh()
    for k in range(6): a = k * TAU / 6; q = P2(a, 6.5, 8 + 2 * (k % 2)); leaf(M, 'trim', P2(a, 1, 0), q, 3.0, .5); leaf(M, 'trim', q, P2(a + .15, 12.5, 5), 2.6, .4)
    for a, r, h in ((.4, 1.2, 25), (2.6, 2., 20), (4.6, 2.2, 22)):
        x, y, _ = P2(a, r, 0); tube(M, 'base', [(x * .5, y * .5, 0), (x, y, h * .6), (x * 1.3, y * 1.3, h)], .5, 4); x *= 1.2; y *= 1.2; tube(M, 'accent', [(x, y, h - 9), (x, y, h - 8), (x, y, h - 2.5), (x, y, h - 1.4)], [.6, 1.6, 1.6, .5], 7); ball(M, 'gem', (x * 1.05, y * 1.05, h - 11), .9, n=4)
    return M
def stonethyme():
    M = Mesh(); R = np.random.default_rng(3)
    for a, r, s in ((0, 5, 4.6), (2.2, 5.5, 3.8), (4.2, 5, 4.2)): x, y, _ = P2(a, r, 0); ball(M, 'base', (x, y, 1.5), s, s * .8, s * .75)
    for k in range(26):
        a = k * 2.4; r = 1.6 * math.sqrt(k); h = 10 - .09 * r * r + R.uniform(-1, 1.5); p = P2(a, r, 0); q = P2(a, r * 1.25 + .6, h); tube(M, 'trim', [p, q], .4, 3); leaf(M, 'trim', P2(a, r, h * .45), P2(a + .5, r * 1.3 + 2, h * .75), .9, .4, 4); ball(M, 'accent' if k % 5 else 'trim', q, 1.35, n=4)
    return M
def sunthistle():
    M = Mesh()
    for k in range(8):
        a = k * TAU / 8; q = P2(a, 6, 4 + k % 2 * 2); leaf(M, 'trim', P2(a, .6, .5), q, 1.7, .5, 4); leaf(M, 'trim', q, P2(a, 11, 3 + k % 2 * 4), 1., .35, 4)
    for b, r, h, s in ((0, .5, 21, 3.8), (2.3, 5, 15, 2.9), (4.4, 5.5, 13, 2.7)):
        c = P2(b, r, h); tube(M, 'base', [(0, 0, 0), P2(b, r * .6, h * .5), c], .7, 5); ball(M, 'trim', c, s * .8)
        for k in range(14): z = 1 - k / 15.; a = k * 2.4; d = V(math.cos(a) * math.sqrt(max(0, 1 - z * z)), math.sin(a) * math.sqrt(max(0, 1 - z * z)), z); tube(M, 'accent', [V(*c) + d * s * .4, V(*c) + d * s * 1.75 + V(0, 0, s * .3)], [.75, .1], 4)
        ball(M, 'gem', V(*c) + V(0, 0, s * .75), s * .4, n=5)
    return M
def frostleaf():
    M = Mesh()
    for ring, (n, r, h, w) in enumerate(((5, 4, 19, 2.3), (7, 8.5, 13, 2.5), (8, 12, 6, 2.4))):
        for k in range(n): a = k * TAU / n + ring * .4; m = P2(a, r * .55, h * .62); leaf(M, 'trim' if ring else 'accent', P2(a, .8, 0), m, w, .5); leaf(M, 'accent' if k % 2 else 'trim', P2(a, r * .42, h * .5), P2(a, r, h), w * .8, .4)
    for k in range(5): ball(M, 'gem', P2(k * TAU / 5 + .6, 1.6, 12 + k), .8, n=4)
    return M
def gravebloom():
    M = Mesh()
    for k in range(6): a = k * TAU / 6 + .2; leaf(M, 'trim', P2(a, .6, 0), P2(a, 9, 2.5 + k % 2 * 2.5), 1.5, .35)
    for b, h, r in ((0., 24, 3), (2.2, 18, 5), (4.3, 20, 6)):
        c = V(*P2(b, r, h)); tube(M, 'base', [(0, 0, 0), P2(b + .5, r * .8, h * .4), P2(b - .2, r * .7, h * .75), c], .6, 5); d = unit(V(math.cos(b), math.sin(b), 1.1)); s = unit(np.cross(d, V(0, 0, 1))); t = np.cross(s, d)
        for k in range(6): a = k * TAU / 6; e = s * math.cos(a) + t * math.sin(a); leaf(M, 'accent', c, c + e * 4.2 + d * 2.2, 1.5, .4); leaf(M, 'accent', c + e * 3.6 + d * 1.8, c + e * 6.4 + d * .4, .9, .3, 4)
        ball(M, 'gem', c + d * 1.2, 1.25, n=5)
    return M
def table():
    M = Mesh(); box = lambda m, x0, y0, z0, x1, y1, z1, b=.6: block(M, m, V((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2) * U, abs(x1 - x0) / 2 * U, abs(y1 - y0) / 2 * U, abs(z1 - z0) / 2 * U, b * U)
    box('base', -23, -13, 31, 23, 13, 34, .8); box('base', -20, -10, 9, 20, 10, 11)
    for x in (-20, 20):
        for y in (-10, 10): box('base', x - 1.8, y - 1.8, 0, x + 1.8, y + 1.8, 31)
        box('base', x - 1, 10, 34, x + 1, 12, 60)
    box('base', -23, 9.8, 58, 23, 12.2, 60.5); box('base', -21, 6, 45, 21, 12, 46.4)
    for x, k in ((-15, 'accent'), (-9, 'gem'), (-3, 'accent'), (4, 'base'), (10, 'gem'), (15, 'accent')): tube(M, k, [(x, 8.8, 46.4), (x, 8.8, 47), (x, 8.8, 50.5), (x, 8.8, 52), (x, 8.8, 54), (x, 8.8, 54.8)], [1.7, 2.2, 2.2, .9, .8, 1.1], 8)
    for x in (-16, -8, 0, 8, 16):                                       # herbs hung up to dry
        tube(M, 'base', [(x, 11, 58), (x, 9.6, 55.5)], .3, 4)
        for k in range(4): leaf(M, 'accent', (x, 9.6, 56), (x + (k - 1.5) * 1.5, 8.4, 47.6 + k % 2), .8, .4, 4)
    tube(M, 'trim', [(-12, -3, 34), (-12, -3, 35), (-12, -3, 36.5), (-12, -3, 41)], [3.0, 2.4, 3.8, 5.0], 12); tube(M, 'base', [(-13, -3, 38), (-8, -5, 46)], [1.4, .8], 7)     # mortar
    tube(M, 'accent', [(-13.5, -3, 40.2), (-10.5, -3, 40.3)], [1.6, 1.6], 6)
    for a in (0, TAU / 3, 2 * TAU / 3): tube(M, 'trim', [(4 + 4.6 * math.cos(a), -1 + 4.6 * math.sin(a), 34), (4 + 3 * math.cos(a), -1 + 3 * math.sin(a), 41)], .5, 5)                 # flask over a flame
    ball(M, 'gem', (4, -1, 36.4), 1.4, 1.4, 2.2); ball(M, 'accent', (4, -1, 44.5), 4.6, n=12); tube(M, 'accent', [(4, -1, 48), (4, -1, 52), (7, -1, 54), (12, -2, 51), (15, -3, 42)], [1.5, 1.2, 1.1, .8, .6], 8)
    tube(M, 'gem', [(15, -3, 34), (15, -3, 35), (15, -3, 39), (15, -3, 41.6)], [2.2, 3.1, 2.6, 1.5], 9)
    for k in range(4): box('base' if k % 2 else 'trim', -6 + k * .3, -10, 34 + k * 1.3, 0 - k * .2, -5.2, 35.2 + k * 1.3, .2)
    ball(M, 'trim', (-14, 0, 15.5), 6.5, 6.5, 5, n=10); tube(M, 'trim', [(-14, 0, 19), (-14, 0, 21.2)], [4.4, 5.2], 10)                                                    # a pot and a sack below
    ball(M, 'base', (8, 0, 15), 7, 6, 5.4, n=8); tube(M, 'base', [(8, 0, 19), (8, 0, 22.5)], [1.6, 3], 7); return M
def turn(path, big=1):
    """a .glb is y up in the game"""
    b = open(path, 'rb').read(); l = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + l]); j['nodes'][0]['rotation'] = [-math.sqrt(.5), 0, 0, math.sqrt(.5)]; j['nodes'][0]['scale'] = [big] * 3; s = json.dumps(j, separators=(',', ':')).encode(); s += b' ' * (-len(s) % 4); r = b[20 + l:]; open(path, 'wb').write(struct.pack('<4sII', b'glTF', 2, 20 + len(s) + len(r)) + struct.pack('<I4s', len(s), b'JSON') + s + r)
HERBS = (('Meadowbell', 3, 'Blue bells of the meadows around Elderfen.'), ('Mirewort', 8, 'Fat leaves from the marshes of the east.'), ('Stonethyme', 15, 'Grows between stones in the Verdant Highlands.'), ('Sunthistle', 28, 'A thorny flower of the Sunscar Waste.'), ('Frostleaf', 45, 'Cold to the touch. It grows in Frostfall.'), ('Gravebloom', 70, 'It grows where people are buried.'))
POTS = {'Meadow Draught': (8, (120, 206, 90)), "Runner's Tea": (12, (222, 190, 84)), 'Mirewort Cure': (16, (64, 150, 84)), 'Clearmind Tea': (32, (84, 140, 236)), 'Stoneskin Brew': (40, (150, 146, 140)), "Gatherer's Brew": (60, (170, 110, 58)), 'Emberward Potion': (72, (240, 106, 34)), 'Swiftfoot Tonic': (100, (196, 236, 240)), 'Frostleaf Restorative': (115, (90, 214, 220)), 'Gravebloom Elixir': (215, (170, 26, 60))}
key = lambda n: n.lower().replace(' ', '')
def items():
    w = lambda n, p, L: open(D + 'data/itm/' + key(n) + '.txt', 'w', newline='\n').write(f'price={p}\nname={n}\ndescription=^2{n}^7\ndescription=\n' + ''.join(f'description={l}\n' for l in L))
    for n, p, l in HERBS: w(n, p, (l, 'Used at an alchemy table.'))
    s = open(D + 'dev/src/sh_herbs.qc').read(); wait = re.search(r'HERB_WAIT (\d+)', s)[1]; rows = re.findall(r'\{"([^"]+)", (\d+), (\d+), (\d), (\d), (\d), (\d), (\d+), "([^"]+)"\}', s); assert len(rows) == len(POTS)
    for n, need, cap, h1, c1, h2, c2, dur, does in rows:
        p = POTS[n][0]; mats = HERBS[int(h1) - 1][1] * int(c1) + (HERBS[int(h2) - 1][1] * int(c2) if int(h2) else 0); assert p <= mats, (n, p, mats)
        for h in (h1, h2): assert int(h) == 0 or (1, 15, 35, 60, 90, 120)[int(h) - 1] - (int(h) == 1) <= int(need), n
        d = int(dur); w(n, p, (does, f'for {d // 60} minutes' if d > 60 else f'over {d} seconds' if d else 'at once, and no new poison for 30 seconds', 'One herbal potion works at a time, and', f'the next one has to wait {wait} seconds.', 'You can carry 3'))
        print(f'{n:22} skill {need:>3}-{cap:<3} sells {p:>3}, herbs {mats}')
def icons():
    import make_icons as K
    from PIL import ImageDraw, Image
    import make_dusk as G
    I = lambda n: D + f'gfx/icons/item_{key(n)}.png'
    for n, *_ in HERBS: G.icon(G.draw(D + f'models/herb_{key(n)}.glb', (.25, 1, -.5), (0, 0, 1)), I(n), 0, 214)
    for n, (_, c) in POTS.items():
        K.potion((*c, 255), I(n)); im = Image.open(I(n)).convert('RGBA'); s = im.width / 256; d = ImageDraw.Draw(im)
        for a in (-60, 0, 60):                                          # a sprig tied to the neck: herbal, not from a shop
            r = math.radians(a - 90 + 30); x, y = 158 + 26 * math.cos(r), 76 + 26 * math.sin(r); d.ellipse([(x - 15) * s, (y - 11) * s, (x + 15) * s, (y + 11) * s], fill=(92, 168, 62, 255), outline=(16, 12, 10, 255), width=max(1, round(4 * s)))
        im.save(I(n))
if __name__ == '__main__':
    for n, f in [('herb_' + key(h[0]), globals()[key(h[0])]) for h in HERBS] + [('alchemy_table', table)]: p = D + f'models/{n}.glb'; save(f(), 'alchemy' if f is table else key(n[5:]), p); turn(p, 1.45 if n == 'herb_meadowbell' else 1); print(n, os.path.getsize(p) // 1024, 'KB')
    items(); icons()
