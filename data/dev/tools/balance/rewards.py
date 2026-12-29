#!/usr/bin/env python3
"""Sets the experience and gold of every monster from its level, health and damage, so that they stay in proportion.
python rewards.py            shows old -> new        python rewards.py write     changes monsters.ent, the dungeon .bsp and .map files
Rule: at its own level about 14 to 25 ordinary monsters (11 x level health, 1.9 x level damage a second) make a level at level 8, 20 at level 20, 25 at level 30 (PACE).
More health or damage pays more. Dungeons pay 1.4x (mines 1.15x), bosses another 1.5x, creatures that a boss calls 0.3x.
Before 2026-12-27 each level from 17 on gave 25% more than the last: at level 30 two kills made a level.
"""
import collections, os, re, statistics as st, struct, sys
import numpy as np
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../')
BOSS = 'bandit_leader goblin_chief sunken_boss skeleton_captain crypt_sister crypt_brood crypt_abbot tomb_zhara tomb_embalmer tomb_king moor_king spine_krag forge_drath forge_mother forge_titan boss_ilona boss_mircalla boss_verena boss_archivist boss_flesh boss_reaper boss_ulfgrim boss_vesna boss_karel boss_gatekeeper'.split()
PLACE = dict(world=1, mines=1.15, crypt=1.4, tomb=1.4, forge=1.4, castle=1.5)
GOLD = ([1, 5, 10, 15, 20, 25, 30, 35, 42, 50, 60], [6, 12, 24, 44, 62, 95, 135, 190, 260, 350, 480])
KIND = dict(wolf=.35, spider=.6, zombie=.8)
PACE = lambda L: min(3 + 1.4 * L, 14 + .5 * (L - 8)) # ordinary monsters for one level: raise it to slow levelling down
need = lambda L: 115 * (2 * L - 1)
def reward(k, place):
    g = lambda n: float(k.get(n, 0) or 0); L = max(1, int(g('level'))); i = k['monster_id']
    eff = (g('max_health') / (11 * L)) ** .8 * ((g('attack_power_min') + g('attack_power_max')) / 2 / max(.5, g('attack_speed') or 2) / (1.9 * L)) ** .3
    m = PLACE[place] * (1.5 if i in BOSS else 1); s = 1
    if k.get('summoned'): m *= .3; s = .5
    e = need(L) / PACE(L) * eff * m
    if L <= 7: e = max(e, (g('exp') + g('exp_min')) / 2)
    q = float(np.interp(L, *GOLD)) * eff ** .7 * (1.2 if place in ('crypt', 'tomb', 'forge', 'castle') else 1) * s * next((v for n, v in KIND.items() if n in i), 1) * (1.5 if i in BOSS else 1)
    r = lambda v: int(round(v, -1)) if v >= 200 else round(v)
    return dict(exp=r(e / .86), exp_min=r(e / .86 * .72), gold=max(2, r(q / .8)), gold_min=max(1, r(q / .8 * .6)))
log = collections.defaultdict(list)
def patch(t, place, note=True):
    def one(m):
        b = m[0]; k = dict(re.findall(r'"?(\w+)"?[ \t]+"([^"]*)"', b))
        if 'max_health' not in k: return b
        n = reward(k, place)
        if note: log[place, k['monster_id'] + ('*' if k.get('summoned') else ''), int(float(k['level']))].append((float(k['exp']), n['exp'], float(k['gold']), n['gold']))
        for a, v in n.items(): b = re.sub(r'(^|\n)([ \t]*"?%s"?[ \t]+)"[^"]*"' % a, lambda x: f'{x[1]}{x[2]}"{v}"', b)
        return b
    return re.sub(r'\{[^{}]*\bmonster_id\b[^{}]*\}', one, t)
if __name__ == '__main__':
    w = 'write' in sys.argv
    p = D + 'area_ents/elderfen/monsters.ent'; t = open(p, newline='', encoding='latin1').read(); n = patch(t, 'world')
    if w: open(p, 'w', newline='', encoding='latin1').write(n)
    for m in ('mines', 'crypt', 'tomb', 'forge', 'castle'):
        p = D + f'maps/{m}.bsp'; d = bytearray(open(p, 'rb').read()); o, l = struct.unpack_from('<ii', d, 4); t = d[o:o + l].decode('latin1').rstrip('\0'); n = patch(t, m).encode('latin1')
        if w:
            # stays in place: the BSPX lumps (coloured light, brushes) are only found right behind the last ordinary lump
            for c in (b'mapversion', b'wad', b'_bouncescale', b'_bounce', b'_dirt'): # only the compiler needs these
                if len(n) + 1 > l: n = re.sub(rb'"%s" "[^"]*"\n' % c, b'', n, count=1)
            assert len(n) + 1 <= l, f'{m}: entities no longer fit'
            d[o:o + l] = n + b'\n' * (l - 1 - len(n)) + b'\0'
            open(p, 'wb').write(d)
            p = D + f'dev/bsps/{m}.map'; t = open(p, newline='', encoding='latin1').read(); open(p, 'w', newline='', encoding='latin1').write(patch(t, m, False))
    for (s, i, L), v in sorted(log.items(), key=lambda x: (x[0][2], x[0])):
        a = [st.mean(x[j] for x in v) for j in range(4)]; print(f'{s:6}{i:20}{L:3}{len(v):4}  exp {a[0]:6.0f} -> {a[1]:5.0f}   gold {a[2]:5.0f} -> {a[3]:4.0f}   kills a level {need(L)/(a[1]*.86):5.1f}')
