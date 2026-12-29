#!/usr/bin/env python3
"""Herbs, alchemy tables and Hazel the herbalist (2026-12-29) -> area_ents/elderfen/herbs.ent, the whole file, always the same (fixed seed).   python3 place.py
Reads the land and the other .ent files: run it again after the land changes. A herb stands where one can walk to, not steep, not in water, on a road (dirt), in a cave
mouth, under or beside a building, in a tree or a rock, in a town or at a bonfire."""
import sys, os, re, math, glob, collections, numpy as np, cv2
H_ = os.path.dirname(os.path.abspath(__file__)); D = H_ + '/../../../'; sys.path[:0] = [H_ + '/../terrain']
import fix_land as F
from fix_land import bil
rng = np.random.default_rng(20261229)
# level, how many, at least this far apart, boxes (x0, y0, x1, y1), steepest
REG = [(1, 30, 900, [(-7500, -9000, 8800, 7300)], .30), (2, 26, 900, [(17300, -19800, 29500, -7500), (14600, -6100, 24500, 4500)], .32), (3, 26, 1200, [(-30000, 7700, -11600, 27000)], .38),
       (4, 26, 1300, [(-29500, -25500, -7200, 5900)], .34), (5, 26, 1000, [(9600, 10400, 23800, 27000)], .40), (6, 16, 900, [(-4600, 18900, 7500, 28300)], .38), (6, 12, 1100, [(26500, 5500, 30300, 11500), (31000, 2500, 46500, 13900)], .36)]
KEEP = [(-2200, -1900, 1900), (-17664, -10240, 1500), (15104, 14080, 1500), (42500, 5700, 1500), (0, -1024, 900)]     # towns
TABLES = [('Elderfen, south wall of Keldran\'s store', -1784, -1894, 75, 270), ('Dunewatch, beside Yasmin', -17916, -10681, 86, 90), ('Frosthaven, beside Brigid', 14900, 13591, 246, 90), ('Aetherion, near Iselle', -164, -1894, 2614, 270), ('Harrow, at the inn', 42728, 5868, 205, 90)]
s, H, hole, have = F.load(); M = F.props(H)[0]
W0 = 1025; WX = 1537; first = 32                                        # one more grid that reaches x 65536, for the Duskmarch
G = np.full((W0, WX), 1e4, np.float32); dirt = np.zeros((W0, WX), np.float32); bad = np.zeros((W0, WX), bool)
for (x, y), q in s.items():
    i, j = (x + 32) * 16, (y + 32) * 16
    if not (0 <= i and i + 16 < WX and 0 <= j and j + 16 < W0): continue
    G[j:j + 17, i:i + 17] = q.heights
    for t in range(4):
        if q.texname[t] == 'dirt': dirt[j:j + 16, i:i + 16] += cv2.resize(np.asarray(q.weights[t], np.float32), (16, 16), interpolation=cv2.INTER_AREA)
    if any(q.holes): bad[j:j + 16, i:i + 16] = 1
    if getattr(q, 'open', None) is not None: bad[j:j + 16, i:i + 16] |= cv2.dilate(q.open.astype(np.uint8), np.ones((5, 5), np.uint8)) > 0
bad[:, :1025] |= cv2.dilate(M, np.ones((5, 5), np.uint8))[:, :1025] > 0
gy, gx = np.gradient(G, 64.); slope = np.hypot(gx, gy)
R = np.zeros_like(bad); c = lambda x, y: (int(round((y + 32768) / 64)), int(round((x + 32768) / 64))); a = c(-2986, -1825); R[a] = 1; Q = collections.deque([a])
while Q:                                                                # where a player can walk (or swim) to from the first bonfire
    i, j = Q.popleft()
    for p, q in ((i + 1, j), (i - 1, j), (i, j + 1), (i, j - 1)):
        if 0 <= p < W0 and 0 <= q < WX and not R[p, q] and G[p, q] < 9e3 and (G[p, q] - G[i, j]) / 64 < .8: R[p, q] = 1; Q.append((p, q))
O = []; fish = []
for f in glob.glob(D + 'area_ents/elderfen/*.ent'):
    if f.endswith('herbs.ent'): continue
    for e in re.findall(r'\{[^{}]*\}', re.sub(r'//[^\n]*', '', open(f, encoding='latin1').read())):
        d = dict(re.findall(r'"?(\w+)"?\s+"([^"]*)"', e))
        if len(d.get('origin', '').split()) != 3: continue
        x, y, z = map(float, d['origin'].split()); k = d.get('classname', ''); m = d.get('model', '')
        O.append((x, y, 60 if 'tree' in k else 500 if m.endswith('.bsp') and x > 24000 else 260 if k in ('set_bonfire', 'set_npc') else 200 if m.endswith('.bsp') else 90))
        if 'fish' in k: fish.append((x, y, z))
O = np.array(O); fish = np.array(fish)
def ground(x, y): i, j = (y + 32768) / 64, (x + 32768) / 64; p, q = int(i), int(j); u, v = j - q, i - p; return float(G[p, q] * (1 - u) * (1 - v) + G[p, q + 1] * u * (1 - v) + G[p + 1, q] * (1 - u) * v + G[p + 1, q + 1] * u * v)
def ok(x, y, steep):
    i, j = c(x, y); w = (slice(i - 1, i + 2), slice(j - 1, j + 2))
    if bad[w].any() or not R[w].all() or slope[w].max() > steep or dirt[w].max() > .35: return False
    z = ground(x, y)
    if z < 26 or any(math.hypot(x - a, y - b) < r for a, b, r in KEEP): return False
    if len(fish) and ((np.hypot(fish[:, 0] - x, fish[:, 1] - y) < 1500) & (fish[:, 2] > z - 20)).any(): return False      # a pond up in the hills
    return not (np.hypot(O[:, 0] - x, O[:, 1] - y) < O[:, 2]).any()
out = ['// Herbalism (2026-12-29), all of it made by dev/tools/herbs/place.py: change it there\n']
for n, x, y, z, yaw in TABLES: out.append(f'// alchemy table: {n}\n{{\nclassname "misc_alchemy"\norigin "{x} {y} {z + 4}"\nangles "0 {yaw} 0"\n}}\n')
out.append('{\nclassname "set_npc"\nmodel "models/folk_f3.glb"\nnetname "Hazel"\ntype "0"\norigin "-1904 -1904 86"\nangles "0 270 0"\n}\n')
names = ('Meadowbell', 'Mirewort', 'Stonethyme', 'Sunthistle', 'Frostleaf', 'Gravebloom')
for lv, n, apart, boxes, steep in REG:
    L = []; area = np.array([(b[2] - b[0]) * (b[3] - b[1]) for b in boxes], float)
    for t in range(60000):
        if len(L) == n: break
        b = boxes[int(rng.choice(len(boxes), p=area / area.sum()))]; x, y = round(rng.uniform(b[0], b[2])), round(rng.uniform(b[1], b[3]))
        if any(math.hypot(x - p, y - q) < apart for p, q in L) or not ok(x, y, steep): continue
        L.append((x, y))
    out.append(f'// {names[lv - 1]}: {len(L)}\n'); out += [f'{{\nclassname "misc_herb"\nlevel "{lv}"\norigin "{x} {y} {ground(x, y) + 4:.0f}"\n}}\n' for x, y in L]
    print(names[lv - 1], len(L), 'of', n, '  first:', [(x, y) for x, y in L[:3]], '  nearest to its town:', min(L, key=lambda p: min(math.hypot(p[0] - k[0], p[1] - k[1]) for k in KEEP)) if L else None)
open(D + 'area_ents/elderfen/herbs.ent', 'w', newline='\n').write(''.join(out))
