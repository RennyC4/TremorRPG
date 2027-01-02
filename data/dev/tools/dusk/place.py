#!/usr/bin/env python3
"""Everything that stands in the Duskmarch -> area_ents/elderfen/dusk.ent (server/sv_areaload.qc loads it as file 7). Heights and lines come from terrain/dusk.py
(run it first), people and monsters from the story's places.json (copied to dusk/places.json), pieces and their measures: work/PROPS.md of the job that built them.
python3 place.py [-q]      -> entity file, lists what is missing"""
import os, sys, re, json, math, pickle
import numpy as np
H = os.path.dirname(os.path.abspath(__file__)); [sys.path.insert(0, H + p) for p in ('/../balance', '/../maps', '/../terrain')]; sys.dont_write_bytecode = True
import dusk as D
from dusk import S, X0, Y0, NX, NY, C, rz, spiral, bridge, castle, PLACE, CHASM
DATA = D.DATA; W = D.WORK; G = np.load(W + '/shape.npz'); HT = G['h']; L = pickle.load(open(W + '/lines.pkl', 'rb'))['LINES']; rng = np.random.default_rng(20261228); OUT = []; TAKEN = []; MISS = set()
def terr(x, y): u, v = (x - X0) / S, (y - Y0) / S; i, j = min(max(int(u), 0), NX - 2), min(max(int(v), 0), NY - 2); a, b = u - i, v - j; h = HT; return float((h[j, i] * (1 - a) + h[j, i + 1] * a) * (1 - b) + (h[j + 1, i] * (1 - a) + h[j + 1, i + 1] * a) * b)
def slope(x, y, r=40): return max(abs(terr(x + r, y) - terr(x - r, y)), abs(terr(x, y + r) - terr(x, y - r))) / (2 * r)
gy, gx = np.gradient(HT, S)
from scipy.spatial import cKDTree
ROADS = cKDTree(np.vstack([v[:, :2] for v in L.values()])); road = lambda x, y: float(ROADS.query((x, y))[0])
def has(m): ok = os.path.exists(DATA + '/' + m) or os.path.exists('/home/claude/dusk/build/' + os.path.basename(m)); ok or MISS.add(m); return ok
def ent(cls, x, y, z=None, yaw=None, **k):
    z = terr(x, y) if z is None else z; a = '' if yaw is None else f'\nangles "0 {round(yaw) % 360} 0"'; OUT.append(f'{{\nclassname "{cls}"\norigin "{round(x)} {round(y)} {round(z)}"{a}' + ''.join(f'\n{p} "{q}"' for p, q in k.items()) + '\n}\n')
def note(t): OUT.append(f'// {t}\n')
def prop(n, x, y, z=None, yaw=0, r=0):
    """r: nothing else within this distance"""
    if not has(f'bsps/{n}.bsp'): return
    ent('set_prop', x, y, z, yaw, model=f'bsps/{n}.bsp'); r and TAKEN.append((x, y, r))
def turn(x, y, yaw, lx, ly): c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw)); return x + lx * c - ly * s, y + lx * s + ly * c
free = lambda x, y, r=0: all(math.hypot(x - a, y - b) > c + r for a, b, c in TAKEN)
def model(n, x, y, z=None, yaw=0, scale=1, **k):
    if has(f'models/{n}.glb'): ent('misc_model', x, y, z, yaw, model=f'models/{n}.glb', **({'scale': f'{scale:.2f}'} if abs(scale - 1) > .005 else {}), **k)
def chest(x, y, z, yaw, table, wait=1200): ent('set_chest', x, y, z, yaw, loottable=table, respawn_finished=wait)
def deadtree(n, x, y, z, yaw, s, r): has(f'models/{n}.glb') and ent('misc_deadtree', x, y, z, yaw, model=f'models/{n}.glb', scale=f'{s:.2f}', rad=r)
def paper(x, y, z, yaw, n): ent('dusk_note', x, y, z, yaw, noteid=n)
def on(a, d=0):
    """a place by the road up the mountain: angle, how far out from its middle; also the yaw that turns local +y away from the hill"""
    r, z = rz(a); t = math.radians(a); return C[0] + (float(r) + d) * math.cos(t), C[1] + (float(r) + d) * math.sin(t), float(z), a - 90
# ------------------------------------------------------------------------------------------------ the castle and the way up to it
note('The Duskmarch, made by dev/tools/dusk/place.py: change it there, not here'); note('---- Castle Dracula from outside, the broken gate, the last bridge')
Z = D.TOP; [prop(n, C[0], C[1], Z, 20) for n in ('castle_ext', 'castle_ext_b')]; gx_, gy_ = castle(-1840); prop('dusk_gate', gx_, gy_, Z, 20); bx, by = castle(-2530); prop('dusk_bridge_gate', bx, by, Z + 1, 20)
cc = lambda x, y, z=0: (*castle(x, y), Z + z)
ent('info_player_start', *cc(-1060, 0, 106), 200, spawnloc=5) # out of the castle's great door (castle.map: trigger_changelevel world.hmp, spawnloc 5)
chest(*cc(-860, -355, 34), 110, 'chest_castle'); chest(*cc(-1810, -640, 304), 20, 'chest_cliff'); chest(*cc(-1650, 500, 6), 290, 'chest_cliff'); chest(*castle(-1810, 290), Z + 4, 290, 'chest_cliff')
note('---- the bridges of the winding cliff')
for k in range(3): p, y, n = bridge(k); prop('dusk_bridge_' + n, p[0], p[1], p[2] + 1, y)
note('---- the winding cliff')
SPECIAL = {-76: ('cliff_shrine', -205, 700), 82: ('cliff_cave', -628, 1000)}; blocked = [(q, math.degrees((w / 2 + 700) / float(rz(q)[0]))) for q, w, n in CHASM]
for a, (n, d, r) in SPECIAL.items(): x, y, z, yw = on(a, d); prop(n, x, y, z + (4 if n == 'cliff_cave' else 2), yw); blocked.append((a, math.degrees((r * .5 + 560) / float(rz(a)[0]))))
x, y, z, yw = on(4, 0); prop('cliff_arch', x, y, z, yw); blocked.append((4, 11))
x, y, z, yw = on(-12, 395); prop('cliff_tower', x, y, z + 10, yw); t = turn(x, y, yw, 70, 60); chest(t[0], t[1], z + 374, yw, 'chest_cliff')
x, y, z, yw = on(22, 462); prop('cliff_hut', x, y, z + 3, yw); t = turn(x, y, yw, -60, 70); chest(t[0], t[1], z + 7, yw, 'chest_cliff')
x, y, z, yw = on(100, 330); prop('cliff_gibbet', x, y, z, yw); x, y, z, yw = on(-62, 288); prop('cliff_ledge', x, y, z + 2, yw); t = turn(x, y, yw, 380, 60); chest(t[0], t[1], z - 170, yw + 180, 'chest_cliff')
x, y, z, yw = on(82, -628); t = turn(x, y, yw, 150, -120); chest(t[0], t[1], z + 8, yw + 60, 'chest_cliff')
a = -96.; k = 0; walls = 0
while a < 143:
    r = float(rz(a)[0]); step = math.degrees(1190 / r)
    if all(abs(a - q) > w for q, w in blocked): x, y, z, yw = on(a, -292); prop('cliff_wall_' + 'abcbac'[k % 6], x, y, z - 46, yw); k += 1; walls += 1; a += step
    else: a += .5
a = -92.; k = 0; pars = 0; edge = [(q, math.degrees((w / 2 + 330) / float(rz(q)[0]))) for q, w, n in CHASM] + [(4, 9), (-62, 7), (-12, 6), (22, 5)] + [(q, h + 2) for q, h, w in D.BAY]
while a < 197:
    if all(abs(a - q) > w for q, w in edge): x, y, z, yw = on(a, 158); prop('cliff_parapet_' + 'ab'[k % 2], x, y, z - 2, yw); k += 1; pars += 1; a += math.degrees((900 + 500 * rng.random()) / float(rz(a)[0]))
    else: a += .7
# ------------------------------------------------------------------------------------------------ the low land
note('---- the Thorn Gate, camp, village, lake, battlefield')
x, y = PLACE['thorn']; prop('thorn_gate', x, y, terr(x, y), 0, 330); [model('dusk_seal_' + n, x + d, y, terr(x, y) + 98, 0) for n, d in ()]
x, y = PLACE['watch']; prop('watch_camp', x, y, terr(x, y), 0, 520); ent('set_bonfire', x, y, terr(x, y) + 6, 0)
INN = (*PLACE['inn'], terr(*PLACE['inn']) + 22, 180); prop('harrow_inn', *INN, 560); t = turn(INN[0], INN[1], 180, 20, -440); ent('set_bonfire', *t, terr(*t) + 4, 0); t = turn(INN[0], INN[1], 180, 300, 120); chest(*t, INN[2] + 155, 90, 'chest_dusk')
hx, hy = PLACE['harrow']; prop('harrow_square', hx, hy + 40, terr(hx, hy), 0, 330)
for n, dx, dy, yw in (('a', -560, 430, 10), ('b', 60, 610, 0), ('c', 620, 470, -25), ('d', -470, -600, 170), ('a', 330, -640, 185), ('c', -960, 420, 60), ('b', 900, -330, 200), ('d', 1020, 640, -50)):
    if n: z = min(terr(hx + dx + u, hy + dy + v) for u in (-130, 0, 130) for v in (-110, 0, 110)) + 19; prop('harrow_house_' + n, hx + dx, hy + dy, z, yw, 330); q = {'a': (-120, 80, 0), 'b': (70, 100, 126), 'c': (120, -90, 0), 'd': (150, 20, 0)}[n]; t = turn(hx + dx, hy + dy, yw, q[0], q[1]); n in 'bc' and dx > 0 and chest(*t, z + q[2] + 3, yw, 'chest_dusk')
RD = L['road']
for bx_, by_ in ((41500, 6600), (45700, 5700)): i = int(np.argmin(np.hypot(RD[:, 0] - bx_, RD[:, 1] - by_))); a = math.degrees(math.atan2(RD[i + 2, 1] - RD[i - 2, 1], RD[i + 2, 0] - RD[i - 2, 0])); t = turn(RD[i, 0], RD[i, 1], a - 90, -68, 0); prop('harrow_barricade', *t, terr(RD[i, 0], RD[i, 1]), a - 90, 260)
x, y = PLACE['church']; prop('harrow_church', x, y, terr(x, y) + 119, -40, 620); t = turn(x, y, -40, 56, 140); chest(*t, terr(x, y) + 4, 50, 'chest_dusk')
VES = (*D.HUT[:2], 5, D.HUT[2]); prop('vesna_hut', *VES, 420); t = turn(VES[0], VES[1], VES[3], 84, -76); chest(*t, 104, VES[3] + 180, 'chest_dusk')
rx, ry = PLACE['rest']; prop('mausoleum', rx - 120, ry + 420, terr(rx - 120, ry + 420), 0, 260); chest(rx - 120, ry + 370, terr(rx - 120, ry + 420) + 17, 0, 'chest_dusk'); prop('statue_angel', rx, ry, terr(rx, ry), 270, 90)
for n, dx, dy, yw in (('a', -330, 130, 10), ('b', 330, 160, -20), ('a', 380, -260, 95), ('b', -380, -250, 180), ('a', 180, 470, 60), ('b', 640, 420, 130), ('a', -640, 390, 75)): prop('graves_' + n, rx + dx, ry + dy, terr(rx + dx, ry + dy), yw, 190)
for i in range(10): a = i * 36 + 18; x, y = rx + 830 * math.cos(math.radians(a)), ry + 830 * math.sin(math.radians(a)); (road(x, y) > 210 and slope(x, y) < .35) and prop('iron_fence', x, y, min(terr(*turn(x, y, a + 90, q, 0)) for q in (-250, -120, 0, 120, 250)) + 2, a + 90, 60)
x, y = PLACE['den']; prop('wolf_den', x, y + 640, terr(x, y), 0, 620); chest(x - 150, y + 700, terr(x, y) + 4, 300, 'chest_dusk'); prop('siege_wreck', 38700, 19100, terr(38700, 19100), 40, 320); prop('siege_wreck', 42100, 21900, terr(42100, 21900), 200, 320); prop('coach_wreck', 37950, 8260, terr(37950, 8260), 25, 180)
n = 0
for _ in range(9000):
    if n >= 26: break
    a, q = rng.uniform(0, 6.283), 4300 * math.sqrt(rng.random()); x, y = PLACE['stakes'][0] + q * math.cos(a), PLACE['stakes'][1] + q * math.sin(a)
    if slope(x, y, 120) < .16 and road(x, y) > 330 and free(x, y, 330): prop('stakes_field_' + 'ab'[n % 2], x, y, min(terr(x + u, y + v) for u in (-200, 0, 200) for v in (-160, 0, 160)) + 3, rng.uniform(0, 360), 330); TAKEN.append((x, y, 330)); n += 1
# ------------------------------------------------------------------------------------------------ people and monsters
note('---- people'); P = json.load(open(H + '/places.json')); ALT = {'magda_f.glb': 'folk_f2.glb', 'petru_m.glb': 'smith_m.glb', 'weir_m.glb': 'banker_m.glb', 'ionel_m.glb': 'folk_m1.glb',
    # stand-ins until the real model is in data/models: the story stops without these people (they stay in the list of what is missing)
    'quazzon_m.glb': 'folk_m2.glb', 'quazzon_out_m.glb': 'folk_m2.glb', 'witch_vesna_f.glb': 'wizard_f.glb', 'bride_verena_f.glb': 'vamp_courtier_f.glb'}
STAND = {'werewolf_alpha_m.glb': ('werewolf_m.glb', 1.4), 'witch_vesna_f.glb': ('wizard_f.glb', 1.1), 'headless_m.glb': ('bone_knight_m.glb', 1.3), 'gatekeeper_m.glb': ('living_armor_m.glb', 1.9)}
def standin(k):
    m = os.path.basename(k['model'])
    if not has(k['model']) and m in STAND: k['model'], k['scale'] = 'models/' + STAND[m][0], STAND[m][1]
    return k
LIT = []
for q in P['people']:
    if q['x'] is None or not has('models/' + q['model'].split()[0]) and not has('models/' + ALT.get(q['model'].split()[0], '-')): continue
    m = q['model'].split()[0]; m = m if os.path.exists(DATA + '/models/' + m) else ALT[m]; k = dict(q['keys']); k.update({} if m != 'folk_m1.glb' else {'scale': .72}); z = q['z'] if q['z'] is not None else terr(q['x'], q['y']) + 4; pos = {('Magda', ''): (0, 206, 0, -90), ('Weir', ''): (290, -56, 0, 0), ('Petru', ''): (-440, -10, 0, -90), ('Ionel', ''): (-150, -290, -20, -60), ('Quazzon', 'night_23_warm+'): (290, 20, 0, 0), ('Quazzon', 'night_23_warm'): (30, -260, -20, 90)}.get((q['name'], q['keys'].get('show', '')))
    if pos: t = turn(INN[0], INN[1], 180, *pos[:2]); q = dict(q, x=t[0], y=t[1], yaw=pos[3] + 180); z = INN[2] + pos[2] + 3
    if q['name'] == 'Vesna': t = turn(VES[0], VES[1], VES[3], 60, -40); q = dict(q, x=t[0], y=t[1], yaw=VES[3] + 180); z = 104
    if q['zone'].startswith('The Broken Gate'): t = castle(-1050, -450); q = dict(q, x=t[0], y=t[1], yaw=200) # left of the castle's door
    pos and LIT.append((q['x'], q['y'], z, q['yaw']));
    q['name'] == 'Petru' and k.update(type=4); ent('set_npc', q['x'], q['y'], z, q['yaw'], netname=q['name'], model='models/' + m, **k)
import dgrid, rewards, contextlib, io
with contextlib.redirect_stdout(io.StringIO()): import dungeon_castle
KIND = dict(dusk_bat='bt', dusk_thrall=('th', 'tf'), dusk_ghoul='gh', dusk_wraith='wr', dusk_armor=('ar', 'ah'), dusk_vampire='vk', dusk_courtier='vc', dusk_gargoyle='gg'); T = dgrid.TPL
wo = dict(ai_leash_dist=800, ai_move_dist=140)
T.update(dw=dict(base='spider', displayname='Dread Wolf', monster_id='dusk_wolf', model='models/wolf_dusk.glb', voice='wolf', loottable='dusk_wolf', mul=(.95, .95, 1, .5), speed=31, attack_length=72, lunge=1, lunge_range=360, lunge_cooldown=6, scale=1.2, dodge_chance=.2),
 ww=dict(base='zombie', displayname='Werewolf', monster_id='dusk_werewolf', model='models/werewolf_m.glb', voice='werewolf', loottable='dusk_werewolf', mul=(1.05, 1.15, 1.35, 1), speed=32, attack_speed=1.4, attack_length=84, lunge=1, lunge_range=420, lunge_cooldown=7, dodge_chance=.15, stagger_resist=.4, fire_vuln=1),
 dr=dict(base='zombie', displayname='Mere Drowned', monster_id='dusk_drowned', model='models/zombie_mere_m.glb', voice='zombie', loottable='dusk_drowned', mul=(1, 1, 1, 1), speed=22, fire_vuln=1.3),
 bk=dict(base='skeleton', displayname='Impaled Knight', monster_id='dusk_bone', model='models/bone_knight_m.glb', voice='skeleton', loottable='dusk_bone', main_hand='Titan Sword', off_hand='Titan Shield', mul=(1.05, 1, 1.1, 1), block_chance=.25, blockvalue=26),
 ulf=dict(base='zombie', displayname='Ulfgrim, the Old Howl', monster_id='boss_ulfgrim', model='models/werewolf_alpha_m.glb', voice='ulfgrim', loottable='boss_ulfgrim', mul=(4.6, 1.35, 3, 4), speed=31, attack_speed=1.5, attack_length=104, lunge=1, lunge_range=520, lunge_cooldown=6, stagger_resist=.7, fire_vuln=1),
 ves=dict(base='human', displayname='Mother Vesna', monster_id='boss_vesna', model='models/witch_vesna_f.glb', voice='vesna', loottable='boss_vesna', gender='Female', main_hand='None', mul=(3.8, .9, 3, 4), attack_type=0, attack_speed=1.3, attack_length=66, speed=26, block_chance=0, blockvalue=0, dodge_chance=.2, stagger_resist=.5, spell_name='shadowbolt', spell_cooldown=5, spell_range=640, spell_cast_time=1.4),
 kar=dict(base='skeleton', displayname='Sir Karel the Headless', monster_id='boss_karel', model='models/headless_m.glb', voice='karel', loottable='boss_karel', main_hand='Titan Maul', off_hand='None', attack_type=3, mul=(5.4, 1.4, 3, 4), attack_speed=1.8, attack_length=104, speed=27, block_chance=0, blockvalue=0, stagger_resist=.75),
 gkp=dict(base='skeleton', displayname='The Gatekeeper', monster_id='boss_gatekeeper', model='models/gatekeeper_m.glb', voice='gatekeeper', loottable='boss_gatekeeper', main_hand='None', off_hand='None', attack_type=3, mul=(8.5, 1.65, 3.4, 4), attack_speed=2.4, attack_length=170, speed=20, block_chance=0, blockvalue=0, stagger_resist=.95, sight_range=900))
KIND.update(dusk_wolf='dw', dusk_werewolf='ww', dusk_drowned='dr', dusk_bone='bk', boss_ulfgrim='ulf', boss_vesna='ves', boss_karel='kar', boss_gatekeeper='gkp'); count = {}
def mon(i, x, y, z, lv, yaw=None, n=0):
    t = KIND[i]; t = t if isinstance(t, str) else t[n % len(t)]; k = dgrid.mob(t, lv)
    for a, b in dict(ai_leash_dist=800, ai_move_dist=130, sight_range=640).items(): k[a] = max(k.get(a, 0), b)
    if i.startswith('boss_') and yaw is None: yaw = dict(boss_ulfgrim=270, boss_vesna=200, boss_karel=230).get(i, 0) # fixed: a boss more or less doesn't move the trees
    if i == 'dusk_drowned' and math.hypot(x - VES[0], y - VES[1]) < 900: k['sight_range'] = 420 # Vesna's guests talk to her in peace
    k['respawn_finished'] = 1800 if i.startswith('boss_') else 600; has(standin(k)['model']) and ent('set_monster', x, y, z + 3, rng.uniform(0, 360) if yaw is None else yaw, **k); count[i] = count.get(i, 0) + 1
note('---- monsters')
for q in P['groups']:
    lv = q['level']
    if q['zone'] in ('The Winding Cliff',):
        a = math.degrees(math.atan2(q['y'] - C[1], q['x'] - C[0])); a = a + 360 if a < -100 else a
        for c, w, n in CHASM: h = math.degrees((w / 2 + 170) / float(rz(c)[0])); a = a if abs(a - c) > h else c + math.copysign(h, a - c)
        for i in range(q['count']): b = a + math.degrees((i - (q['count'] - 1) / 2) * 130 / float(rz(a)[0])); x, y, z, yw = on(b, rng.uniform(-90, 90)); mon(q['id'], x, y, max(z, terr(x, y)), lv + (rng.integers(-1, 2) if i else 0), b - 90 + 180 * 0, i)
        continue
    if q['zone'] == 'The Broken Gate':
        lx = (q['x'] - C[0]) * math.cos(D.YAW) + (q['y'] - C[1]) * math.sin(D.YAW); ly = -(q['x'] - C[0]) * math.sin(D.YAW) + (q['y'] - C[1]) * math.cos(D.YAW); q = dict(q, lx=lx, ly=ly)
        SPOT = [(-1500, 350, 2), (-1500, -425, 2), (-1150, 420, 2), (-1350, 500, 2), (-1300, -600, 302), (-1600, -450, 2), (-1300, 340, 2), (-1240, 500, 2), (-1050, 350, 2)] # all clear of the fountain, the stairs and the broken gate
        for i in range(q['count']):
            if q['id'] == 'boss_gatekeeper': u = (-1525, 150, 2)
            else: u = SPOT[(count.get('_yard', 0)) % len(SPOT)]; count['_yard'] = count.get('_yard', 0) + 1
            mon(q['id'], *castle(u[0], u[1]), Z + u[2], lv, 200, i)
        continue
    pts = []
    if q['id'] == 'boss_vesna': q = dict(q, x=D.HUT[3], y=D.HUT[4])
    if q['id'] == 'boss_ulfgrim': q = dict(q, y=q['y'] - 60)
    for i in range(q['count']):
        for r in range(500):
            a, d = rng.uniform(0, 6.283), (q['radius'] + r * .6) * math.sqrt(rng.random()); x, y = q['x'] + d * math.cos(a), q['y'] + d * math.sin(a); x, y = (q['x'], q['y']) if i == 0 and r == 0 else (x, y); wet = q['id'] == 'dusk_drowned'
            if slope(x, y) < .5 and terr(x, y) > (-14 if wet else 12) and (not wet or terr(x, y) < 60) and all(math.hypot(x - u, y - v) > 85 for u, v in pts) and free(x, y, -60) and (road(x, y) > 120 or q['count'] == 1): pts.append((x, y)); mon(q['id'], x, y, terr(x, y), lv + (int(rng.integers(-1, 2)) if i else 0), None, i); break
        else: MISS.add(f"no room for {q['id']} at {q['x']} {q['y']}")
# ------------------------------------------------------------------------------------------------ trees: a dead wood, single ones elsewhere
note('---- dead trees'); trees = []
def tree(x, y, big=0): i = int(rng.choice([1, 2, 3, 4], p=(.32, .27, .16, .25))); s = 1 if big else float(rng.uniform(.8, 1.25)); deadtree('tree_hanging' if big else f'tree_dusk{i}', x, y, terr(x, y) - 6, rng.uniform(0, 360), s, 62 if big else round((0, 20, 23, 27, 17)[i] * s)); trees.append((x, y)); TAKEN.append((x, y, 40))
def scatter(n, cx, cy, r, gap, away=130, sl=.55, zmax=1500):
    c = 0
    for _ in range(n * 40):
        if c >= n: break
        a, q = rng.uniform(0, 6.283), r * math.sqrt(rng.random()); x, y = cx + q * math.cos(a), cy + q * math.sin(a); z = terr(x, y)
        if not (24600 < x < 64000 and 14 < z < zmax) or slope(x, y) > sl or road(x, y) < away or not free(x, y, gap - 40): continue
        if (x - 27200) ** 2 + (y - 7900) ** 2 < 620 ** 2 or abs(x - 30300) < 420 and abs(y - 8200) < 420: continue
        tree(x, y); c += 1
    return c
x, y = 34080, 9150; tree(x, y, 1); x, y = 42200, 19150; tree(x, y, 1)
wood = scatter(560, 35800, 8800, 5400, 185); rest = scatter(70, *PLACE['rest'], 1700, 210) + scatter(60, *PLACE['harrow'], 3300, 330) + scatter(70, 50500, 6500, 4300, 300) + scatter(60, 40000, 20000, 6200, 420) + scatter(170, 46500, 13500, 7500, 330) + scatter(60, 55500, 19500, 7600, 300, 260, .6, 900)
# ------------------------------------------------------------------------------------------------ signposts
note('---- signposts'); sys.path.insert(0, H); import signs
for n, x, y, arms in signs.SIGNS: x, y = signs.beside(x, y, road, terr, slope); signs.make(DATA, n, x, y, arms); model('sign_dusk_' + n, x, y, terr(x, y) - 2, 0)
# ------------------------------------------------------------------------------------------------ things to read (texts: data/notes/road_*.txt)
note('---- things to read'); signs.milestone(DATA); signs.bedroll(DATA)
def at(n, o, lx, ly, lz=0, up=6): t = turn(o[0], o[1], o[3], lx, ly); paper(t[0], t[1], (terr(*t) if lz is None else o[2] + lz) + up, o[3], n)
mx, my = signs.beside(24050, 7560, road, terr, slope, 100); model('prop_milestone', mx, my, terr(mx, my) - 3, 180); paper(mx, my, terr(mx, my) + 26, 180, 'road_01_toll')
x, y = PLACE['thorn']; at('road_02_gate', (x, y, terr(x, y), 0), -96, -150, 2); at('road_03_coach', (37950, 8260, terr(37950, 8260), 25), 58, -92, None)
bx_, by_ = 36650, 6050; model('prop_bedroll', bx_, by_, terr(bx_, by_) + 1, 30); paper(bx_ + 40, by_ - 12, terr(bx_ + 40, by_ - 12) + 5, 30, 'road_04_blind')
rx, ry = PLACE['rest']; paper(rx, ry - 40, terr(rx, ry - 40) + 30, 270, 'road_05_widow'); x, y = PLACE['den']; at('road_06_den', (x, y + 640, terr(x, y), 0), 172, 128, 0, 20)
at('road_07_rules', INN, 70, 150, 42); x, y = PLACE['church']; CH = (x, y, terr(x, y) + 119, -40); at('road_08_register', CH, 0, 184, 52); at('road_09_ash', CH, -236, -150, -113, 14)
at('road_10_jetty', VES, 0, -330, None, 26); at('road_11_requests', VES, -10, 80, 130); at('road_12_letter', (38700, 19100, terr(38700, 19100), 40), 190, -200, None)
x, y, z, yw = on(22, 462); at('road_13_shepherd', (x, y, z + 3, yw), 52, 8, 20); x, y, z, yw = on(-76, -205); at('road_14_shrine', (x, y, z + 2, yw), 0, 40, 24); x, y, z, yw = on(-12, 395); at('road_15_tower', (x, y, z + 10, yw), -40, 60, 360)
paper(*cc(-812, -250, 55), 20, 'road_16_bill')
note('---- light for the people of Harrow'); [ent('set_dlight', *turn(x, y, yw, 50, 0), z + 80, 0, color='1 0.68 0.4', light_lev=190, spawnflags=1) for x, y, z, yw in LIT]
# ------------------------------------------------------------------------------------------------ places to pray (the cure, sv_vampire.qc)
import re
note('---- shrines'); t_ = turn(CH[0], CH[1], CH[3], 0, 150); ent('vamp_shrine', t_[0], t_[1], CH[2] + 40, 0, vamp_range=200, netname='Harrow Church'); x, y, z, yw = on(-76, -205); ent('vamp_shrine', x, y, z + 40, 0, vamp_range=170, netname='The Faceless Saint')
OLD = np.array([tuple(map(float, m)) for f in ('structs', 'trees', 'decor', 'monsters', 'mining', 'bonfires') for m in re.findall(r'"?origin"?\s+"(-?[\d.]+) (-?[\d.]+) ', open(f'{DATA}/area_ents/elderfen/{f}.ent', encoding='latin1').read())])
sys.path.insert(0, H + '/../maps'); import trace; told = getattr(trace, 'terr'); sold = lambda x, y, d: max(abs(told(x + u, y + v) - told(x, y)) for u, v in ((d, 0), (-d, 0), (0, d), (0, -d))) / d
for x0, y0, name in ((-2986, -1825, 'Elderfen'), (18780, 17194, 'the north-east'), (-23392, -17535, 'the south-west'), (19565, -12467, 'the south-east')):   # an angel of stone outside four of the old towns
    best = None
    for r in range(2300, 6000, 60):
        for b in range(0, 360, 10):
            x, y = x0 + r * math.cos(math.radians(b)), y0 + r * math.sin(math.radians(b))
            if np.hypot(OLD[:, 0] - x, OLD[:, 1] - y).min() > 300 and sold(x, y, 130) < .12 and told(x, y) > 24: best = (x, y); break
        if best: break
    if best: x, y = best; prop('statue_angel', x, y, told(x, y), 270, 90); ent('vamp_shrine', x, y, told(x, y) + 40, 0, vamp_range=170, netname='The Stone Angel'); print('angel for', name, round(x), round(y), round(told(x, y)))
# ------------------------------------------------------------------------------------------------ settlement guards (2027-01-01 cook: The Watch + The Last Candle had none;
# mirrored from the hand-appended blocks in dusk.ent so regeneration keeps them. Widow's Rest is a graveyard fight POI: no guards.)
note('---- settlement guards')
for _name, _lv, _hp, _amin, _amax, _x, _y, _z, _yaw in [
        ('Watch Guard', 65, 800, 250, 500, 26900, 8200, 131, 90), ('Watch Guard', 65, 800, 250, 500, 27500, 8200, 131, 90),
        ('Watch Guard', 65, 800, 250, 500, 26900, 7600, 131, 270), ('Watch Guard', 65, 800, 250, 500, 27500, 7600, 131, 270),
        ('Candle Guard', 75, 1000, 350, 700, 42100, 5100, 220, 270), ('Candle Guard', 75, 1000, 350, 700, 42900, 5100, 220, 270),
        ('Candle Guard', 75, 1000, 350, 700, 42100, 6000, 220, 90), ('Candle Guard', 75, 1000, 350, 700, 42950, 5950, 220, 90)]:
    ent('set_ally', _x, _y, _z, _yaw, model='models/guard.glb', displayname=_name, level=_lv, max_health=_hp,
        attack_power_min=_amin, attack_power_max=_amax, attack_type=1, speed=25, sight_range=700, ai_move_dist=1)
json.dump(dict(trees=len(trees)), open(W + '/place.json', 'w')); open(DATA + '/area_ents/elderfen/dusk.ent', 'w', encoding='latin1', newline='\n').write(''.join(OUT))
print(len([o for o in OUT if o[0] == '{']), 'entities;', walls, 'cliff walls,', pars, 'parapets,', len(trees), 'trees;', count); print('missing:', ' '.join(sorted(MISS)))
