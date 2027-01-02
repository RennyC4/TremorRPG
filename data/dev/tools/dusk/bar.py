#!/usr/bin/env python3
"""Rosie's bar in Elderfen's hall (2026-12-28): a wall of bottles and kegs, tankards, stools, the drinks' icons and item files, and the entities in decor.ent.
python3 bar.py   (again = replaces its own block)"""
import os, sys, math, re, numpy as np
H = os.path.dirname(os.path.abspath(__file__)); D = H + '/../../../'; sys.path[:0] = [H + '/../tiers', H + '/../icons']
import make_helmets as mh
from make_helmets import Mesh
from make_weapons import V, TAU, save
from make_mauls import block
U = 1 / 32.                                                             # 32 units to a metre; written in game units, z up here = z up there
mh.TIERS['barwood'] = ((92, 62, 38), (.13, .085, .05), (.42, .40, .38), (.75, .50, .15), .8)
mh.TIERS['bottles'] = ((40, 92, 52), (.30, .16, .05), (.55, .75, .78), (.55, .06, .08), .2)
mh.TIERS['tankard'] = ((112, 78, 48), (.42, .40, .38), (.42, .40, .38), (.93, .89, .78), .7)
def box(M, mat, x0, y0, z0, x1, y1, z1, b=.6): block(M, mat, V((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2) * U, abs(x1 - x0) / 2 * U, abs(y1 - y0) / 2 * U, abs(z1 - z0) / 2 * U, b * U)
def tube(M, mat, P, r, n=9): M.tube(mat, [V(*p) * U for p in P], [q * U for q in r], sides=n)
def rack():
    M = Mesh(); R = np.random.default_rng(4)
    for x in (-150, -75, 0, 75, 150): box(M, 'base', x - 3, 0, 0, x + 3, 16, 118)
    for z in (0, 46, 70, 94, 116): box(M, 'base', -153, 0, z, 153, 17, z + 3)
    box(M, 'base', -157, -1, 118, 157, 20, 124, 1.2)
    for x in (-112, -37, 38, 113):                                       # a keg lying in every lower bay
        c = 21; a = np.linspace(0, TAU, 17)[:-1]; M.tube('base', [V(x, y, 25) * U for y in (0, 3, 12, 22, 25)], [17 * U, 19 * U, 20.5 * U, 19 * U, 17 * U], sides=14); M.ball('base', V(x, 25, 25) * U, 17 * U, .6 * U, 17 * U, n=12)
        for y in (4, 20): M.tube('accent', V(x, y, 25) * U + np.stack([np.cos(a) * 20 * U, 0 * a, np.sin(a) * 20 * U], 1), .8 * U, closed=True)
        tube(M, 'gem', [(x, 25, 15), (x, 32, 15)], [1.6, 1.4], 7); tube(M, 'gem', [(x, 30, 15), (x, 30, 21)], [.9, 1.5], 6)
    return M
def bottles():
    M = Mesh(); R = np.random.default_rng(9)
    for z in (49, 73, 97):
        x = -146.
        while x < 146:
            if min(abs(x - q) for q in (-150, -75, 0, 75, 150)) > 7 and R.random() < .88:
                h = R.uniform(9, 13); r = R.uniform(2.1, 3.1); y = R.uniform(6, 11); m = ('base', 'trim', 'accent', 'gem')[int(R.choice(4, p=(.34, .30, .20, .16)))]
                if R.random() < .22: tube(M, m, [(x, y, z), (x, y, z + 1), (x, y, z + 5), (x, y, z + 7.5), (x, y, z + 9), (x, y, z + 11)], [2.6, 4.2, 4.4, 2.4, 1., 1.4])      # a round one
                else: tube(M, m, [(x, y, z), (x, y, z + .8), (x, y, z + h * .62), (x, y, z + h * .78), (x, y, z + h), (x, y, z + h * 1.22)], [r * .8, r, r, r * .42, r * .36, r * .44])
            x += R.uniform(6.5, 9.5)
    return M
def mug():
    M = Mesh(); a = np.linspace(0, TAU, 17)[:-1]; tube(M, 'base', [(0, 0, 0), (0, 0, .4), (0, 0, 4.5), (0, 0, 8.4)], [2.9, 3.4, 3.1, 3.0], 12)
    for z in (1.2, 7.2): M.tube('accent', np.stack([np.cos(a) * 3.3, np.sin(a) * 3.3, 0 * a + z], 1) * U, .35 * U, closed=True)
    e = np.linspace(-1.25, 1.25, 10); M.tube('accent', [V(3 + 2.6 * math.cos(q), 0, 4.4 + 2.7 * math.sin(q)) * U for q in e], .5 * U, sides=6)
    for k in range(6): q = k * 1.05; M.ball('gem', V(1.5 * math.cos(q), 1.5 * math.sin(q), 8.6) * U, 1.5 * U, 1.5 * U, .9 * U, n=6)
    M.ball('gem', V(0, 0, 8.9) * U, 1.8 * U, 1.8 * U, 1.0 * U, n=6); return M
def stool():
    M = Mesh(); box(M, 'base', -8, -8, 24, 8, 8, 27.5, 1.6)
    for k in range(4): q = k * TAU / 4 + .6; tube(M, 'base', [(5 * math.cos(q), 5 * math.sin(q), 25), (8.5 * math.cos(q), 8.5 * math.sin(q), 0)], [1.5, 1.2], 7)
    a = np.linspace(0, TAU, 17)[:-1]; M.tube('accent', np.stack([np.cos(a) * 7.4, np.sin(a) * 7.4, 0 * a + 9], 1) * U, .7 * U, closed=True); return M
def turn(path):
    """save() keeps z up; a .glb is y up in the game, like every other prop"""
    import json, struct
    b = open(path, 'rb').read(); l = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + l]); j['nodes'][0]['rotation'] = [-math.sqrt(.5), 0, 0, math.sqrt(.5)]; s = json.dumps(j, separators=(',', ':')).encode(); s += b' ' * (-len(s) % 4); r = b[20 + l:]; open(path, 'wb').write(struct.pack('<4sII', b'glTF', 2, 20 + len(s) + len(r)) + struct.pack('<I4s', len(s), b'JSON') + s + r)
for n, f, t in (('prop_barrack', rack, 'barwood'), ('prop_barbottles', bottles, 'bottles'), ('prop_mug', mug, 'tankard'), ('prop_stool', stool, 'barwood')): print(n, save(f(), t, D + f'models/{n}.glb')); turn(D + f'models/{n}.glb')
ITEMS = (('Ale', 8, 'Brown, honest, slightly warm.', 1), ('Honey Mead', 18, 'The bees were asked. They said no.', 1), ('Elder Wine', 35, 'From the hills south of the lake. It remembers summer.', 1), ('Dragon Spirit', 90, 'Keep it away from candles.', 1))
for n, p, l, _ in ITEMS: open(D + 'data/itm/' + n.lower().replace(' ', '') + '.txt', 'w', newline='\n').write(f'price={p}\ndescription=^2{n}^7\ndescription={l}\ndescription=\ndescription=Drink it. Gives some stamina back.\n')
import make_icons as K
from PIL import ImageDraw
def tank(path, brew):
    img = K.new(); d = ImageDraw.Draw(img); w = (134, 92, 54, 255); K.poly(d, [(62, 84), (166, 84), (174, 222), (54, 222)], w)
    for x in (84, 112, 140): d.line([(x, 90), (x + (x - 112) // 9, 218)], fill=K.shade(w, .62), width=5)
    d.arc([146, 104, 222, 196], -95, 95, fill=K.OUTLINE, width=30); d.arc([152, 110, 216, 190], -95, 95, fill=(150, 146, 140, 255), width=16)
    for y in (106, 190): d.rectangle([56, y, 172, y + 16], fill=(158, 154, 148, 255), outline=K.OUTLINE, width=5)
    for x, y, r in ((74, 74, 24), (104, 62, 28), (138, 66, 26), (160, 80, 18), (88, 92, 16), (122, 90, 18)): d.ellipse([x - r - 6, y - r - 6, x + r + 6, y + r + 6], fill=K.OUTLINE)
    for x, y, r in ((74, 74, 24), (104, 62, 28), (138, 66, 26), (160, 80, 18), (88, 92, 16), (122, 90, 18)): d.ellipse([x - r, y - r, x + r, y + r], fill=brew)
    K.finish(K.drop_shadow(img), path)
I = lambda n: D + f'gfx/icons/item_{n}.png'; tank(I('ale'), (246, 236, 208, 255)); tank(I('honeymead'), (248, 206, 96, 255)); K.potion((122, 18, 44, 255), I('elderwine')); K.potion((255, 128, 24, 255), I('dragonspirit'))
N = D + 'data/npc/'; w = lambda n, t: open(N + n, 'w', newline='\n').write(t)
w('Rosie_d.txt', "Sit down before you fall down. That's the only rule I have.\n\nRosie. This was a very big room with nobody in it, and I had a very big cellar with nobody to drink it. So.\n\nAle's for the thirsty, mead's for the sad, wine's for people who want to be looked at. The Dragon Spirit is for people I don't like.\n")
w('Rosie_i.txt', '4\nAle\n12\nHoney Mead\n28\nElder Wine\n55\nDragon Spirit\n140\n')
w('Rosie_s.txt', "@+ -night_10_gate\nThe one with the beard comes in at sundown, orders two and drinks one. The other just stands there till it's flat. I don't ask. I don't charge him for it either.\n")
w('Old Tam_d.txt', "I saw a hill get up once. Got up, scratched itself, walked off north. Told everybody. Nobody believed a word.\n\nThen last week the lad comes in white as a sheet and says, Tam, a hill just looked at me.\n\nBest week of my life.\n")
w('Wick_d.txt', "I'm not drunk. I'm a miner. We all stand like this.\n")
O = (-2194, -2046, 60); ent = []
def E(c, x, y, z, yaw=0, **k): yaw = (yaw - 90) % 360 if c == 'misc_model' else yaw; ent.append('{\nclassname "%s"\norigin "%g %g %g"\nangles "0 %g 0"\n' % (c, x + O[0], y + O[1], z + O[2], yaw) + ''.join(f'{a} "{b}"\n' for a, b in k.items()) + '}\n')
for m in ('prop_barrack', 'prop_barbottles'): E('misc_model', -510, -814.8, 40, 0, model=f'models/{m}.glb')
for x in (-676, -602, -528, -440, -366): E('misc_model', x, -606, 40, x % 360, model='models/prop_stool.glb')
for x, y, z, a in ((-642, -634, 66, 20), (-556, -640, 66, 200), (-468, -633, 66, 95), (-392, -642, 66, 310), (-388, -636, 66, 40)): E('misc_model', x, y, z, a, model='models/prop_mug.glb')
E('set_npc', -500, -700, 43, 90, model='models/folk_f2.glb', netname='Rosie', type=0); E('set_npc', -566, -604, 43, 270, model='models/folk_m1.glb', netname='Old Tam', type=0); E('set_npc', -404, -600, 43, 250, model='models/smith_m.glb', netname='Wick', type=0)
f = D + 'area_ents/elderfen/decor.ent'; t = open(f, encoding='latin1', newline='').read(); a, b = '// ---- Rosie\'s bar (dev/tools/dusk/bar.py)', '// ---- end of the bar\n'
if a in t: t = t[:t.index(a)] + t[t.index(b) + len(b):]
open(f, 'w', encoding='latin1', newline='').write(t.rstrip('\n') + '\n' + a + '\n' + ''.join(ent) + b); print(len(ent), 'entities')
