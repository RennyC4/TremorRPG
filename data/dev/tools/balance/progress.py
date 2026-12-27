#!/usr/bin/env python3
"""Plays every monster against a player of its level in the gear that level can wear (area_ents, maps, data/itm).
python progress.py            one line per place and level     python progress.py bosses
The player: sword and shield, half the skill points in Slash and a quarter in Endurance, no food, aura or jewelry.
kill s   = seconds of swinging to kill it (stamina pauses included)      hits = blows that kill the player, unblocked / blocked
kills    = kills for the next level        hp% = health one fight costs when 1 blow in 3 gets through the guard
"""
import collections, glob, os, re, statistics as st, sys
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../')
rd = lambda p: open(p, encoding='latin1').read()
item = lambda n: {k: float(v) for k, v in re.findall(r'^(\w+)=([\d.]+)\s*$', rd(D + f'data/itm/{n}.txt'), re.M)}
bonus = lambda s: s * .1 if s <= 200 else 20 + (s - 200) * .05 if s <= 400 else 30 + (s - 400) * .025
PIECES = 'armor helmet shoulders greaves boots gloves'.split()
SH = dict(iron='ironshield', steel='steelshield', mithril='mithrilshield', sunstone='sunstoneshield', sunless='sunlessshield', titan='titanshield', aether='aethershield', padded='flimsybuckler')
def player(L):
    sw, sh, arm = item('brokensword'), item('brokenbuckler'), 0
    for t, s in (('padded', 'shortsword'), ('iron', 'ironsword'), ('steel', 'steelsword'), ('mithril', 'mithrilsword'), ('sunstone', 'sunstonesword'), ('sunless', 'sunlesssword'), ('titan', 'titansword'), ('aether', 'aethersword')):
        i = item(s)
        if i['required_level'] <= L:
            sw = i; sh = item(SH[t])
            if t != 'sunless': arm = sum(item(t + p)['armor'] for p in PIECES if item(t + p)['required_level'] <= L) # there is no sunless armor
    sp = 25 + 15 * (L - 1); cap = L * 10 + 10
    return dict(hp=100 + 12 * (L - 1), hit=(sw['attack_power_min'] + sw['attack_power_max']) / 2 + bonus(min(cap, sp / 2)) * sw['attack_speed'], spd=sw['attack_speed'], sta=sw['attack_stamina'] - .015 * min(400, cap, sp / 4), regen=1 / (.08 - .0001 * min(400, cap, sp / 4)), arm=arm, block=sh.get('block', 0), exp=100 * (L * L - (L - 1) ** 2) * 1.15 if L > 1 else 115)
def monsters():
    out = []
    for src, t in [('world', rd(D + 'area_ents/elderfen/monsters.ent'))] + [(m, rd(D + f'maps/{m}.bsp')) for m in ('mines', 'crypt', 'tomb', 'forge')]:
        for b in re.findall(r'\{[^{}]*monster_id[^{}]*\}', t):
            k = dict(re.findall(r'"?(\w+)"?[ \t]+"([^"]*)"', b))
            if 'max_health' in k and not k.get('summoned'): out.append((src, k['monster_id'], k))
    return out
f = lambda k, n, d=0: float(k.get(n, d) or d)
def fight(k, L=None):
    L = L or int(f(k, 'level')); p = player(L)
    dps = min(p['hit'] / p['spd'], p['hit'] / p['sta'] * p['regen']); burst = p['hit'] * 100 / p['sta']
    hp = f(k, 'max_health'); kill = hp / (p['hit'] / p['spd']) if hp <= burst else 100 / p['sta'] * p['spd'] + (hp - burst) / dps
    d = (f(k, 'attack_power_min') + f(k, 'attack_power_max')) / 2; n = max(1, d - p['arm']); bl = max(1, d - p['arm'] - p['block'])
    took = kill / f(k, 'attack_speed', 2) * (n / 3 + bl * 2 / 3)
    e = (f(k, 'exp_min', f(k, 'exp')) + f(k, 'exp')) / 2
    return dict(L=L, kill=kill, h0=p['hp'] / n, h1=p['hp'] / bl, kills=p['exp'] / max(1, e), hp=took / p['hp'] * 100, gold=(f(k, 'gold') + f(k, 'gold_min')) / 2, exp=e)
if __name__ == '__main__':
    G = collections.defaultdict(list)
    for s, i, k in monsters(): G[s, i, int(f(k, 'level'))].append(k)
    print(f"{'where':6}{'who':18}{'lv':>3}{'n':>4}{'kill s':>8}{'hits':>12}{'hp%':>6}{'kills':>7}{'exp':>7}{'gold':>6}{'exp/s':>7}")
    for (s, i, L), v in sorted(G.items(), key=lambda x: (x[0][2], x[0][0])):
        r = [fight(k) for k in v]; a = lambda n: st.mean(x[n] for x in r)
        print(f"{s:6}{i:18}{L:3}{len(v):4}{a('kill'):8.1f}{a('h0'):6.1f}/{a('h1'):5.1f}{a('hp'):6.0f}{a('kills'):7.1f}{a('exp'):7.0f}{a('gold'):6.0f}{a('exp')/a('kill'):7.1f}")
