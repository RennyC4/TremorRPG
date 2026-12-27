"""Puts whips and mauls in the hands of some of the overworld's humanoids (2026-12-27): area_ents/elderfen/monsters.ent.   python whips.py
Every fourth sword raider, marauder and goblin, and every sixth low level bandit. A whip hits 0.65 as hard but every 1.3 s instead of
1.8 s, from 110 units instead of 64, so they keep you at a distance rather than hurt more.
Every eighth sword gets a maul instead: 1.4 as hard every 2.6 s, with a full second of warning before the ground shakes.
Run it on a file without whips in it (git checkout first), else it does nothing."""
import os, re
F = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../area_ents/elderfen/monsters.ent')
TIER = {'sunken_monster': 'Iron Whip', 'mire_monster': 'Iron Whip', 'highland_monster': 'Iron Whip', 'ember_monster': 'Steel Whip', 'frostfall_monster': 'Steel Whip'}
s = open(F, newline='').read(); n = {}; done = {}
key = lambda b, k: (re.search(r'^\s*"?%s"?\s+"([^"]*)"' % k, b, re.M) or [0, ''])[1]
def put(b, k, v): return re.sub(r'(^\s*"?%s"?\s+")[^"]*(")' % k, lambda m: m[1] + v + m[2], b, flags=re.M)
def fix(m):
    b = m[0]; i = key(b, 'monster_id'); h = key(b, 'main_hand')
    if 'Whip' in s: return b
    if h == 'Iron Sword': w, q, sp, k = TIER.get(i, 'Iron Whip'), 4, 1.3, .65
    elif i == 'bandit' and h in ('Wood Club', 'Short Sword', 'Rusty Dagger') and 4 <= int(key(b, 'level')) <= 15: w, q, sp, k = 'Leather Whip', 6, 1.4, .68
    else: return b
    n[i] = n.get(i, 0) + 1; L = '110'
    if h == 'Iron Sword' and n[i] % 8 == 5: w, sp, k, L = w.replace('Whip', 'Maul'), 2.6, 1.4, '84'
    elif n[i] % q != 2: return b
    done[i, w] = done.get((i, w), 0) + 1
    for a in ('attack_power_min', 'attack_power_max'): b = put(b, a, str(round(float(key(b, a)) * k)))
    return put(put(put(put(b, 'main_hand', w), 'attack_type', '3' if 'Maul' in w else '2'), 'attack_speed', str(sp)), 'attack_length', L)
t = re.sub(r'\{[^{}]*\}', fix, s)
if t != s: open(F, 'w', newline='').write(t)
print(done or 'already there')
