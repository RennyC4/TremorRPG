#!/usr/bin/env python3
"""Monsters, ore, chests, scenery and signs of the Greymoor (levels 41 - 49) and the Cinder Reach (50 - 58), with the way into the Titan's Forge.
2026-12-27. python high_lands.py         rewrites its own block at the end of monsters / mining / decor / structs / bonfires.ent, nothing else.
Zones: CoordZone_At (sv_triggers.qc). Numbers: MON below by level, experience and gold from tools/balance/rewards.py."""
import math, os, re, sys
import numpy as np
from collections import deque
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H + '/../maps', H + '/../balance']
from trace import terr
import rewards
ENT = H + '/../../../area_ents/elderfen/'; S = 64; rng = np.random.default_rng(41)
A0, A1 = '// >>>> high_lands.py', '// <<<< high_lands.py'
def body(f): t = open(ENT + f, encoding='latin1', newline='').read().replace('\r\n', '\n'); return re.sub(r'\n*' + re.escape(A0) + r'.*?' + re.escape(A1) + r'[^\n]*\n?', '\n', t, flags=re.S).rstrip() + '\n'
OLD = {f: body(f) for f in ('monsters.ent', 'mining.ent', 'decor.ent', 'structs.ent', 'bonfires.ent')}; NEW = {f: '' for f in OLD}
kv = lambda b: dict(re.findall(r'"?(\w+)"?[ \t]+"([^"]*)"', b))
PROPS = []; TREES = []; FIRES = []
for f in os.listdir(ENT):
    if not f.endswith('.ent'): continue
    for b in re.findall(r'\{[^{}]*\}', OLD.get(f) or open(ENT + f, encoding='latin1').read()):
        k = kv(b)
        if 'origin' not in k: continue
        x, y, z = map(float, k['origin'].split()); c = k.get('classname', '')
        if c == 'set_bonfire': FIRES.append((x, y))
        elif c.startswith('misc_tree'): TREES.append((x, y))
        elif c in ('set_prop', 'misc_model', 'set_chest', 'potion_shard', 'info_player_start'): PROPS.append((x, y, 330 if 'rocks1' in k.get('model', '') else 420 if c == 'set_prop' else 90))
TREES = np.array(TREES)
class Land:
    def __init__(s, x0, y0, x1, y1, start, keep=lambda x, y: True):
        s.x0, s.y0 = x0, y0; s.xs = np.arange(x0, x1 + 1, S); s.ys = np.arange(y0, y1 + 1, S); s.G = np.array([[terr(float(x), float(y)) for x in s.xs] for y in s.ys]); gy, gx = np.gradient(s.G, S); s.sl = np.hypot(gx, gy); s.keep = keep
        R = np.zeros_like(s.G, bool); i, j = int((start[1] - y0) // S), int((start[0] - x0) // S); R[i, j] = 1; Q = deque([(i, j)]); n, m = R.shape
        while Q:                                                            # where a player can walk to
            i, j = Q.popleft()
            for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                p, q = i + a, j + b
                if 0 <= p < n and 0 <= q < m and not R[p, q] and (s.G[p, q] - s.G[i, j]) / S < .85: R[p, q] = 1; Q.append((p, q))
        s.R = R
    def ok(s, x, y, r=0, sl=.30, own=True):
        i, j = int(round((y - s.y0) / S)), int(round((x - s.x0) / S)); k = max(1, int(math.ceil(r / S)))
        if i - k < 0 or j - k < 0 or i + k >= s.G.shape[0] or j + k >= s.G.shape[1]: return False
        W = (slice(i - k, i + k + 1), slice(j - k, j + k + 1))
        if not s.R[W].all() or s.sl[W].max() > sl or s.G[W].min() < 24 or not s.keep(x, y): return False
        if any((x - a) ** 2 + (y - b) ** 2 < (q + r) ** 2 for a, b, q in PROPS): return False
        return not (len(TREES) and (np.hypot(TREES[:, 0] - x, TREES[:, 1] - y) < 70 + r * .8).any())
    def spots(s, n, apart, box, r=0, sl=.30, far=(), tries=60000):
        L = []
        for _ in range(tries):
            if len(L) >= n: break
            x, y = rng.uniform(box[0], box[2]), rng.uniform(box[1], box[3])
            if any((x - a) ** 2 + (y - b) ** 2 < apart ** 2 for a, b in L) or any((x - a) ** 2 + (y - b) ** 2 < q ** 2 for a, b, q in far) or not s.ok(x, y, r, sl): continue
            L.append((x, y))
        return L
def ent(f, cls, x, y, z=None, yaw=None, **k):
    z = terr(x, y) if z is None else z; o = [f'classname "{cls}"', f'origin "{round(x)} {round(y)} {round(z)}"', f'angles "0 {int(rng.integers(0, 360)) if yaw is None else round(yaw)} 0"'] + [f'{a} "{b}"' for a, b in k.items()]
    NEW[f] += '{\n' + '\n'.join(o) + '\n}\n'
# at level 26: health, average hit; everything else fixed
MON = dict(
    wolf=(265, 74, dict(displayname='Moor Howler', monster_id='moor_wolf', model='models/wolf_moor.glb', voice='wolf', attack_speed=1.1, attack_length=72, speed=30, lunge=1, lunge_range=360, lunge_cooldown=6, attack_type=0, dodge_chance=.2, dodge_style=1, scale=1.15, loottable='moor_wolf')),
    reaver=(262, 86, dict(displayname='Greymoor Reaver', monster_id='moor_reaver', model='models/reaver_m.glb', voice='raider', attack_speed=1.8, attack_length=64, speed=26, main_hand='Sunstone Sword', attack_type=1, dodge_chance=.2, block_chance=.25, blockvalue=14, loottable='moor')),
    archer=(215, 72, dict(displayname='Greymoor Poacher', monster_id='moor_reaver', model='models/reaver_m.glb', voice='raider', attack_speed=2.4, attack_length=1000, speed=24, main_hand='', off_hand='Sunstone Bow', attack_type=4, dodge_chance=.1, sight_range=800, loottable='moor')),
    wight=(300, 92, dict(displayname='Barrow Wight', monster_id='moor_wight', model='models/skeleton_wight_m.glb', voice='skeleton', attack_speed=1.4, attack_length=64, speed=26, main_hand='Sunstone Sword', off_hand='Sunstone Shield', attack_type=1, block_chance=.25, blockvalue=16, loottable='moor')),
    king=(930, 124, dict(displayname='Hrodvar the Barrow King', monster_id='moor_king', model='models/skeleton_barrowking_m.glb', voice='skeleton_captain', attack_speed=1.8, attack_length=92, speed=25, main_hand='Sunstone Maul', attack_type=3, scale=1.45, stagger_resist=.6, sight_range=900, ai_leash_dist=900, ai_move_dist=200, spell_name='thorn', spell_cooldown=9, spell_range=500, spell_cast_time=1.6, respawn_finished=3600, loottable='moor_boss')),
    troll=(425, 95, dict(displayname='Spine Troll', monster_id='spine_troll', model='models/goblin_troll_m.glb', voice='highland_goblin', attack_speed=2.1, attack_length=84, speed=24, main_hand='Oak Maul', attack_type=3, scale=1.45, stagger_resist=.4, loottable='spine')),
    spider=(250, 74, dict(displayname='Cinder Crawler', monster_id='spine_spider', model='models/spider_cinder.glb', voice='spider', attack_speed=1.3, attack_length=62, speed=28, attack_type=0, dodge_chance=.15, dodge_style=1, fire_vuln=.5, loottable='spine_spider')),
    golem=(490, 83, dict(displayname='Stoneborn', monster_id='spine_golem', model='models/zombie_stone_m.glb', voice='warden', attack_speed=1.8, attack_length=66, speed=20, attack_type=0, scale=1.12, stagger_resist=.7, fire_vuln=.5, loottable='spine')),
    krag=(980, 126, dict(displayname='Old Krag', monster_id='spine_krag', model='models/goblin_troll_m.glb', voice='goblin_chief', attack_speed=2.1, attack_length=112, speed=24, main_hand='Sunstone Maul', attack_type=3, scale=1.95, stagger_resist=.7, sight_range=900, ai_leash_dist=900, ai_move_dist=200, respawn_finished=3600, loottable='spine_boss')))
COUNT = {}
def mon(t, x, y, lv, yaw=None, **q):
    h, a, k = MON[t]; k = dict(k); k.update(q); r = lv / 26; a = a * r ** 1.15; v = k.pop('voice')
    k = dict(displayname=k.pop('displayname'), monster_id=k.pop('monster_id'), model=k.pop('model'), max_health=round(h * r ** 1.3), level=lv, attack_power_min=round(a * .85), attack_power_max=round(a * 1.15), **k)
    if k.get('main_hand') == '': k.pop('main_hand')
    if 'spell_name' in k: k.update(spell_power_min=round(a * .42), spell_power_max=round(a * .62))
    for a_, b in (('respawn_finished', 600), ('turn_speed', 30), ('canbackstab', 1), ('gender', 'Male'), ('sight_range', 600), ('ai_leash_dist', 800), ('dodge_chance', 0), ('block_chance', 0), ('blockvalue', 0)): k.setdefault(a_, b)
    for i, n in enumerate(('sight1', 'attack1', 'pain1', 'death1')): k['noise' + (str(i) if i else '')] = f'monsters/{v}_{n}.wav'
    k.update(rewards.reward(k, 'world')); ent('monsters.ent', 'set_monster', x, y, terr(x, y) + 2, yaw, **k); COUNT[t] = COUNT.get(t, 0) + 1
def group(L, c, kinds, lv, rad=170):
    P = []
    for t in kinds:
        for _ in range(400):
            a, q = rng.uniform(0, 6.283), rad * math.sqrt(rng.random()); x, y = c[0] + q * math.cos(a), c[1] + q * math.sin(a)
            if L.ok(x, y, 0, .42) and all(math.hypot(x - u, y - v) > 80 for u, v in P): P.append((x, y)); mon(t, x, y, max(1, lv + int(rng.integers(-1, 2)) if len(P) > 1 else lv)); break
def lift(f, tag): NEW[f] += f'// {tag}\n'

# ================================================================ the Greymoor
FIRE = (-3156, 21144); M = Land(-5200, 18300, 7800, 28200, FIRE, lambda x, y: x > -4300 and y > 19300 and y < 27700); BOX = (-4300, 19300, 7000, 27700)
for f in ('monsters.ent', 'mining.ent', 'decor.ent', 'structs.ent'): lift(f, '---- the Greymoor, levels 41 - 49')
best = None
for x in range(-3000, 6400, 96):                                           # the barrow: level ground at its mouth, dug into a slope behind if need be
    for y in range(22600, 26900, 96):
        if any((x - a) ** 2 + (y - b) ** 2 < (q + 560) ** 2 for a, b, q in PROPS) or math.hypot(x - FIRE[0], y - FIRE[1]) < 2600: continue
        for th in range(0, 360, 45):
            c, d = math.cos(math.radians(th)), math.sin(math.radians(th)); f = lambda u, v: terr(x + u * c - v * d, y + u * d + v * c)
            F = [f(u, v) for u in (-240, 0, 240) for v in (-700, -560, -420, -330)]; B_ = [f(u, v) for u in (-330, 0, 330) for v in (-200, 60, 330)]
            q = np.ptp(F) * 1.5 + max(0, max(F) + 0 - min(B_)) * 1.2 + max(0, max(B_) - max(F) - 70) * 1.2
            if best is None or q < best[0]: best = (q, x, y, th, max(F))
_, bx, by, bth, bz = best; print('barrow', best); ent('structs.ent', 'set_prop', bx, by, bz + 1, bth, model='bsps/barrow.bsp'); PROPS.append((bx, by, 520))
BP = lambda u, v: (bx + u * math.cos(math.radians(bth)) - v * math.sin(math.radians(bth)), by + u * math.sin(math.radians(bth)) + v * math.cos(math.radians(bth)))
lev = lambda x, y: int(np.clip(round(41 + 8 * (math.hypot(x - FIRE[0], y - FIRE[1]) - 900) / 5200), 41, 49))
mon('king', *BP(0, -540), 50, bth - 90)
for s_ in (-1, 1): mon('wight', *BP(s_ * 210, -590), 49, bth - 90)
far = [(*FIRE, 950), (bx, by, 1000)]
ST = M.spots(7, 1500, BOX, 230, .24, far)
for x, y in ST:
    ent('decor.ent', 'set_prop', x, y, min(terr(x + a, y + b) for a in (-150, 0, 150) for b in (-150, 0, 150)) + 6, model='bsps/stones1.bsp'); PROPS.append((x, y, 185)); far.append((x, y, 800))
    a = rng.uniform(0, 6.28)
    for k in range(int(rng.integers(2, 4))):
        q = 250; u, v = x + q * math.cos(a + k * 1.9), y + q * math.sin(a + k * 1.9); mon('wight', u, v, max(43, lev(u, v)))
C = M.spots(15, 1050, BOX, 100, .28, far)
C.sort(key=lambda c: lev(*c))
for k, c in enumerate(C):
    l = lev(*c)
    if k % 2 == 0: group(M, c, ['wolf'] * int(rng.integers(2, 4)), l, 190)
    else: group(M, c, ['reaver', 'reaver', 'archer'][:2 if l < 44 else 3], max(42, l), 200)
for x, y in M.spots(8, 1300, BOX, 40, .40, [(*FIRE, 1200), (bx, by, 700)]): ent('mining.ent', 'misc_ore_copper', x, y, terr(x, y) + 10, level=3); PROPS.append((x, y, 60))
for k, (x, y) in enumerate(M.spots(3, 2600, BOX, 40, .35, [(*FIRE, 2200), (bx, by, 1200)])): ent('decor.ent', 'set_chest', x, y, terr(x, y) + 4, gold=900, gold_min=450, loottable='chest_moor', respawn_finished=1800); PROPS.append((x, y, 60)); group(M, (x + 150, y), ['wight'], max(44, lev(x, y)), 120)

# ================================================================ the Cinder Reach
IN = (6600, -14700); GATE = (8800, -20200, 172); R = Land(3500, -25700, 14300, -14300, IN, lambda x, y: (x > 5650 or y < -20250) and x > 3900 and y < -15300); BOX = (3900, -25400, 13200, -15300)
for f in ('monsters.ent', 'mining.ent', 'decor.ent', 'structs.ent', 'bonfires.ent'): lift(f, '---- the Cinder Reach, levels 50 - 58, and the way into the Titan\'s Forge')
ent('structs.ent', 'set_prop', *GATE, 270, model='bsps/gate_forge.bsp'); ent('structs.ent', 'info_player_start', 8120, -20200, terr(8120, -20200) + 30, 180, spawnloc=4); PROPS.append((8800, -20200, 700)); PROPS.append((8120, -20200, 160))
fire = min(((abs(R.G[int((y - R.y0) / S), int((x - R.x0) / S)] - 80) * .2 + R.sl[int((y - R.y0) / S), int((x - R.x0) / S)] * 400, x, y) for x in range(7000, 7700, 64) for y in range(-20900, -19400, 64) if R.ok(x, y, 90, .3)), default=None); print('bonfire', fire)
ent('bonfires.ent', 'set_bonfire', fire[1], fire[2], terr(fire[1], fire[2]), 0); PROPS.append((fire[1], fire[2], 120))
lev = lambda x, y: int(np.clip(round(50 + 8 * (math.hypot(x - IN[0], y - IN[1]) - 700) / 9500), 50, 58))
kb = min(((np.ptp(R.G[i - 5:i + 6, j - 5:j + 6]) - x * .012, x, y) for x in range(9600, 13000, 128) for y in range(-25200, -23600, 128) for i, j in [(int((y - R.y0) / S), int((x - R.x0) / S))] if 5 < i < R.G.shape[0] - 6 and R.ok(x, y, 230, .45)), default=None); print('krag', kb)
mon('krag', kb[1], kb[2], 59, 135); far = [(8120, -20200, 750), (fire[1], fire[2], 850), (kb[1], kb[2], 900)]
for k, (x, y) in enumerate(R.spots(16, 850, BOX, 150, .55, [(8800, -20200, 1100), (fire[1], fire[2], 600), (kb[1], kb[2], 500)])):
    ent('decor.ent', 'set_prop', x, y, min(terr(x + a, y + b) for a in (-130, 0, 130) for b in (-130, 0, 130)) + 8, model='bsps/vent1.bsp' if k % 2 else 'bsps/basalt1.bsp'); PROPS.append((x, y, 215))
C = R.spots(24, 960, BOX, 90, .34, far); C.sort(key=lambda c: lev(*c))
for k, c in enumerate(C): l = lev(*c); group(R, c, (['troll'] if l < 53 else ['troll', 'troll'], ['spider'] * 3, ['golem', 'golem'] if k % 2 else ['golem'])[k % 3], max(l, (50, 51, 52)[k % 3]), 200)
for x, y in R.spots(16, 700, BOX, 40, .60, [(8800, -20200, 800), (fire[1], fire[2], 500)]): ent('mining.ent', 'misc_ore_copper', x, y, terr(x, y) + 10, level=5); PROPS.append((x, y, 60))
for k, (x, y) in enumerate(R.spots(3, 2600, BOX, 40, .40, [(*IN, 2600), (8800, -20200, 1500)])): ent('decor.ent', 'set_chest', x, y, terr(x, y) + 4, gold=1200, gold_min=600, loottable='chest_spine', respawn_finished=1800); PROPS.append((x, y, 60)); group(R, (x + 150, y), ['golem'], max(53, lev(x, y)), 130)

# ================================================================ signs
exec(open(H + '/dungeon_signs.py').read().split("for x,y,n,t")[0].replace('__file__', "'%s/x'" % H))
def sign(L, x, y, n, arms):
    for q in range(0, 700, 40):
        for k in range(12):
            u, v = x + q * math.cos(k * .5236), y + q * math.sin(k * .5236)
            if L.ok(u, v, 0, .45): break
        else: continue
        break
    signmodel(D + f'sign_{n}.glb', [(t, math.degrees(math.atan2(b - v, a - u)), tr) for t, a, b, tr in arms]); ent('decor.ent', 'misc_model', u, v, terr(u, v), 0, model=f'models/sign_{n}.glb'); PROPS.append((u, v, 120)); print('sign', n, round(u), round(v))
sign(M, FIRE[0] + 420, FIRE[1] + 260, 'greymoor', [('The Greymoor', bx, by, False), ('Levels 41 - 49', bx, by, True)])
sign(R, 6700, -15400, 'cinder', [('Cinder Reach', 7600, -19000, False), ("The Titan's Forge", 8400, -20200, False), ('Levels 50 - 60', 8400, -20200, True)])
sign(R, 7250, -18300, 'forge', [("The Titan's Forge", 8400, -20200, False), ('Levels 50 - 60', 8400, -20200, True)])
def dead(m):                                                                 # most ordinary trees in the ash are dead, some on the moor
    b = m[0]; k = kv(b)
    if k.get('classname') != 'misc_tree' or k.get('level', '1') not in ('0', '1', '2'): return b
    x, y, _ = map(float, k['origin'].split()); h = (int(x) * 7349 + int(y) * 9151) % 100
    ash = (5600 < x < 9900 and -20200 <= y < -15000) or (3700 < x < 13600 and -26000 < y < -20200); moor = -4700 < x < 7600 and 18800 < y < 28400
    return re.sub(r'"level" "\d+"\r?\n', '', re.sub(r'misc_tree\b', 'misc_tree2', b, count=1)) if h < (80 if ash else 45 if moor else 0) else b
t = open(ENT + 'trees.ent', encoding='latin1', newline='').read(); n = re.sub(r'\{[^{}]*\}', dead, t); open(ENT + 'trees.ent', 'w', encoding='latin1', newline='').write(n); print('dead trees', n.count('misc_tree2') - t.count('misc_tree2'))
# ================================================================ the FIRE rule (tools/checks/README.txt): no monster within 2500 of a bonfire. A group that stands too near
# moves as it is to the nearest free ground outside (2026-12-27: 32 stood inside the circles of the two fires up here)
def off_fires(rule=2550, apart=2650, own=470):
    B = re.findall(r'\{[^{}]*\}', NEW['monsters.ent']); P = np.array([[float(v) for v in kv(b)['origin'].split()[:2]] for b in B]); fires = np.array(FIRES + [(fire[1], fire[2])]); T = P.copy()
    near = lambda x, y: np.hypot(fires[:, 0] - x, fires[:, 1] - y).min(); left = [i for i in range(len(B)) if near(*P[i]) < rule]; still = [i for i in range(len(B)) if i not in left]; n = len(left)
    while left:
        g = [left.pop(0)]
        for i in g: g += [j for j in left if math.hypot(*(P[i] - P[j])) < 430 and j not in g]; left = [j for j in left if j not in g]
        c = P[g].mean(0); L = M if c[1] > 0 else R; box = (-4300, 19300, 7000, 27700) if L is M else (3900, -25400, 13200, -15300); best = None
        for x in range(int(box[0]), int(box[2]), 64):
            for y in range(int(box[1]), int(box[3]), 64):
                d0 = math.hypot(x - (FIRE[0] if L is M else IN[0]), y - (FIRE[1] if L is M else IN[1])); q = math.hypot(x - c[0], y - c[1]) + 700 * max(0, (41 + (d0 - 900) / 650 if L is M else 50 + (d0 - 700) / 1190) - float(kv(B[g[0]])['level']) - 2)   # not among much stronger ones
                if best and q >= best[0]: continue
                N = P[g] + (x - c[0], y - c[1])
                if all(near(*k) >= apart and L.ok(*k, 0, .42) and all(math.hypot(k[0] - a, k[1] - b) > r_ + 90 for a, b, r_ in PROPS) for k in N) and all(np.hypot(*(T[still] - k).T).min() > own for k in N): best = (q, N)
        T[g] = best[1]; still += g; print('off the fire', [kv(B[i])['monster_id'] + kv(B[i])['level'] for i in g], c.round(), 'by', round(best[0]))
    for i in range(len(B)):
        if (T[i] != P[i]).any(): NEW['monsters.ent'] = NEW['monsters.ent'].replace(B[i], re.sub(r'origin "[^"]*"', f'origin "{round(T[i][0])} {round(T[i][1])} {round(terr(*T[i]) + 2)}"', B[i], count=1), 1)
    print(n, 'monsters moved, nearest to a fire', round(min(near(*k) for k in T)))
off_fires()
for f in OLD:
    t = OLD[f] + (f'\n{A0} (2026-12-27): made by dev/tools/terrain/high_lands.py, run it again instead of editing here\n{NEW[f]}{A1}\n' if NEW[f].strip() else '')
    open(ENT + f, 'w', encoding='latin1', newline='').write(t)
print(COUNT, sum(COUNT.values()))
