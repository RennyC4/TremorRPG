"""Compares the melee weapons tier by tier (data/itm).   python weapons.py
dps = average hit / seconds per swing. dps3 = the same against 3 points of armor. per100 = damage out of a full stamina bar (100).
Skill bonuses are scaled by swing time in the game, so they add the same dps to every weapon and don't change the order.
Rule of thumb (sword = 100%): dagger 90 (fast, short), whip 82-84, 103-105 with the tip (reach, one target, no stagger), maul 110-114 (no shield, slow, easy to dodge)."""
import os, re
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../data/itm/')
def item(n):
    s = open(D + n.lower().replace(' ', '') + '.txt', encoding='latin1').read(); return {k: float(v) for k, v in re.findall(r'^(\w+)=([\d.]+)\s*$', s, re.M)}
for tier, L in (('start', ['Short Sword', 'Rusty Dagger', 'Wood Club', 'Leather Whip', 'Oak Maul']), *((t, [f'{t} {k}' for k in ('Sword', 'Dagger', 'Whip', 'Maul')]) for t in ('Iron', 'Steel', 'Drowned', 'Mithril', 'Sunstone', 'Sunless', 'Titan', 'Aether'))):
    ref = None
    for n in L:
        if not os.path.exists(D + n.lower().replace(' ', '') + '.txt'): continue
        i = item(n); a = (i['attack_power_min'] + i['attack_power_max']) / 2; t = i['attack_speed']; d = a / t; d3 = max(1, a - 3) / t; ref = ref or d
        print(f"{n:16} lvl {i['required_level']:2.0f}  hit {a:5.1f}  every {t:4.2f}s  dps {d:5.1f} ({d/ref:4.0%})  dps3 {d3:5.1f}  per100 {a/i['attack_stamina']*100:5.0f}  stamina/s {i['attack_stamina']/t:4.0f}  reach {i['attack_length']:3.0f}" + (f"  tip {d*1.25/ref:4.0%}" if 'Whip' in n else ''))
    print()
