#!/usr/bin/env python3
"""The three giants against a team of level 100 players (server/sv_giants.qc holds the numbers, this only checks them).
python giants.py
A player's damage: Aether sword as in progress.py, on it 60% of the time (the rest goes into getting out of the way); 'good' = 85% with jewelry, food and auras."""
import os, re
import progress as P, rewards as R
src = open(P.D + 'dev/src/server/sv_giants.qc', encoding='latin1').read(); D = lambda n: float(re.search(rf'#define {n} ([\d.]+)', src)[1]); TEAM, GROUP, MEND, POISE = D('GIANT_TEAM'), D('GIANT_GROUP_HP'), D('GIANT_MEND'), D('GIANT_POISE')
ACTS = dict(OGRE=dict(slam=1., sweep=.75, stomp=.8, ring=.42, rock=.85), SPIRIT=dict(star=.4, pulse=.7, ring=.45, well=1.1, swipe=.8), DRAGON=dict(bite=1.05, tail=.7, fire=.34, ball=.7, landing=.9, ring=.35))
for kind, lv, hp, pw, xp, gold in re.findall(r'^\s*Giant_Make\(GIANT_(\w+), ([\d.]+), ([\d.]+), ([\d.]+), ([\d.]+), ([\d.]+)', src, re.M):
    L, hp, pw, xp, gold = int(lv), float(hp), float(pw), float(xp), float(gold); p = P.player(L); dps = min(p['hit'] / p['spd'], p['hit'] / p['sta'] * p['regen'])
    def mins(n, eff): h = hp * (1 + max(0, n - TEAM) * GROUP); v = n * dps * eff - h * MEND; return f'{h / v / 60:.0f}' if v > 0 and h / v < 7200 else 'never'
    a = lambda m: max(.15 * pw * m, pw * m - p['arm'] * min(1, max(.35, m)))
    print(f"\n{kind.lower()}: level {L}, health {hp:.0f}, mends {hp * MEND:.0f} a second. A player: {p['hp']} health, {p['arm']:.0f} armor, {dps:.0f} damage a second")
    for t, e in (('normal', .6), ('good', .85 * 1.2)): print(f'   minutes, {t:6} players: ' + ', '.join(f'{n}: {mins(n, e)}' for n in (3, 4, 5, 6, 8, 10, 12, 16)))
    print(f'   down for 5 seconds about every {hp * POISE / (10 * dps * .6):.0f} s with ten')
    print('   blows that kill: ' + ', '.join(f"{n} {p['hp'] / a(m):.1f}" for n, m in ACTS[kind].items()))
    print(f"   each of ten: experience {xp / 10:.0f} ({xp / 10 / R.need(90):.2f} of a level at 90), gold {gold / 10:.0f}")
