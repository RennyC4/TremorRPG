#!/usr/bin/env python3
"""Is being one of the Nightborn worth it? Plays a whole day of the server's clock (20 minutes) for a vampire and for the same player as a mortal:
one monster of their level after the other, walking, healing, drinking, in steps of a quarter of a second.
python3 -B vampire.py          the table that has to hold       python3 -B vampire.py all   every style of play, and what each part is worth
python3 -B vampire.py fever    the same for the three stages of the Blood Fever

All numbers of the infection are read from dev/src/sh_vampire.qc, the player comes from progress.py, a monster is the rule of rewards.py:
health 11 x its level. How hard it hits is a question of how well somebody plays, so there are three styles: a careful one loses 12 % of their
health in a fight, an average one 25 %, a careless one 40 %.
Worth = monsters killed in the same time. Goal: whole day within 5 % of the mortal, night about +15 %, day clearly less, places without day
(dungeons, castle, Duskmarch) never more than +5 %.
"""
import math, os, random, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import progress
SRC = os.path.join(HERE, '..', '..', 'src')
V = {k: float(v) for k, v in re.findall(r'^#define (VAMP_\w+) (-?[\d.]+)', open(os.path.join(SRC, 'sh_vampire.qc'), encoding='latin1').read(), re.M)}
HOUR = 50.                      # real seconds (DN_DEFAULT_LENGTH / 24)
STEP = .25
LEVELS = (20, 50, 80, 100)
STYLES = (('careful', .12), ('average', .25), ('careless', .40))
BLEED, PREY = .65, .45          # part of the monsters that bleed, part that is human enough to feed on (old world)
SKY, REACH = .85, .75           # part of the time under the open sky, and of that in the sun's reach (trees, walls, hills)
WALK = 8.                       # seconds from one fight to the next
REST = 45.                      # a bonfire: there, sit down, back (full health and mana, for everybody)

smooth = lambda f: (lambda x: x * x * (3 - 2 * x))(min(1, max(0, f)))
def night(h):
    if h < 4.5 or h >= 20.25: return 1.
    if h < 5.75: return 1 - smooth((h - 4.5) / 1.25)
    if h < 18.75: return 0.
    return smooth((h - 18.75) / 1.5)
def sun(h): return math.sin(math.radians(180 * (h - 5.75) / 13)) if 5.75 < h < 18.75 else -1.
def thirst_power(t): return 1. if t <= V['VAMP_THIRST_FREE'] else 1 - (1 - V['VAMP_THIRST_WEAK']) * (min(t, 100) - V['VAMP_THIRST_FREE']) / (100 - V['VAMP_THIRST_FREE'])
def thirst_day(t): return 1. if t <= V['VAMP_THIRST_FREE'] else 1 + (V['VAMP_DAY_THIRST'] - 1) * (min(t, 100) - V['VAMP_THIRST_FREE']) / (100 - V['VAMP_THIRST_FREE'])

class Play:
    """who: 'mortal', 'vampire' or a stage of the fever 1..3. place: 'world' (day and night), 'in' (a dungeon, the Duskmarch)"""
    def __init__(s, L, who, cost, place='world', start=0., secs=1200., thirst=25., seed=1, cover=.60, off=()):
        s.r = random.Random(seed); p = progress.player(L); s.L = L; s.who = who; s.place = place; s.off = off
        s.p = p; s.max = p['hp']; s.hp = s.max; s.maxm = 25 + 5 * (L - 1); s.mana = s.maxm
        sk = min(240, L * 1.2); s.tick = max(12 - sk * .04375, 1.5)          # a little into both regenerations
        s.heal = .175 + sk * .5 * .1 / s.max                                  # Light Heal
        s.mhp = 11. * L; s.dps0 = min(p['hit'] / p['spd'], p['hit'] / p['sta'] * p['regen']); s.fight0 = s.mhp / s.dps0; s.hurt = cost * s.max / s.fight0
        s.thirst = thirst; s.cover = cover; s.feednext = 0; s.t = 0.; s.h = start; s.kills = 0; s.by = {'night': [0, 0.], 'day': [0, 0.], 'low': 0.}
        s.secs = secs; s.minhp = 1.; s.fed = 0; s.deaths = 0
    def env(s):
        n = 1. if s.place == 'in' else night(s.h); vam = s.who == 'vampire'
        s.power = n * (V['VAMP_PLACE_IN'] if s.place == 'in' else 1.) * thirst_power(s.thirst) if vam else 0.
        sky = s.sky; s.day = (1 - n) * sky if vam else 0.; s.weak = V['VAMP_DAY_DAMAGE'] * thirst_day(s.thirst) * s.day
        s.burn = V['VAMP_BURN'] * s.cover * thirst_day(s.thirst) * s.day * s.reach if vam and sun(s.h) >= V['VAMP_SUN_HIGH'] else 0.
        s.dark = n
        for k in s.off:
            if k == 'weak': s.weak = 0
            if k == 'burn': s.burn = 0
            if k == 'regen': s.day = 0
    def dps(s):
        m = 0.; st = 0.
        if s.who == 'vampire': m = V['VAMP_MELEE'] * s.power; st = V['VAMP_STAMINA'] * s.power
        elif s.who != 'mortal': k = s.who; m = (0, 3, 5)[k - 1] * s.dark; st = 3 * k; s.weak = V['VAMP_DAY_DAMAGE'] * .4 * (1 - s.dark) if k == 3 else 0
        if 'melee' in s.off: m = 0
        if 'stamina' in s.off: st = 0
        p = s.p; hit = p['hit'] * (1 + m / 100) * (1 - s.weak)
        return min(hit / p['spd'], hit / p['sta'] * p['regen'] * (1 + st / 100))
    def one(s, dt, fighting):
        """time passes"""
        s.t += dt; s.h = (s.h + dt / HOUR) % 24; s.env()
        reg = .01 / s.tick * dt * (.5 if fighting else 1)
        if s.who == 'vampire' and s.day > .5: reg = 0
        if s.who == 2: reg *= .9
        if s.who == 3: reg *= .75
        s.hp = min(s.max, s.hp + reg * s.max); s.mana = min(s.maxm, s.mana + .01 / s.tick * dt * (.5 if fighting else 1) * s.maxm)
        if s.burn and s.hp > s.max * V['VAMP_BURN_FLOOR']: s.hp = max(s.max * V['VAMP_BURN_FLOOR'], s.hp - s.burn * s.max * dt)
        if s.who == 'vampire': s.thirst = min(100, s.thirst + dt * 100 / V['VAMP_THIRST_TIME'])
        b = s.by['night' if s.dark > .5 else 'day']; b[1] += dt; s.minhp = min(s.minhp, s.hp / s.max)
    def run(s):
        s.sky = 1; s.reach = 1; s.env()
        while s.t < s.secs:
            s.sky = 1. if s.r.random() < SKY else 0.; s.reach = 1. if s.r.random() < REACH else 0.; bleeds = s.r.random() < BLEED; prey = bleeds and s.r.random() < PREY / BLEED
            w = WALK
            while w > 0: s.one(STEP, False); w -= STEP
            while s.hp < s.max * .55 and s.t < s.secs:                       # not into the next one like this
                if s.mana >= 20:
                    for _ in range(int(3 / STEP)): s.one(STEP, False)
                    s.mana -= 20; s.hp = min(s.max, s.hp + s.heal * s.max * ((V['VAMP_HOLY_MUL'] + (V['VAMP_HOLY_NIGHT'] - V['VAMP_HOLY_MUL']) * s.dark) if s.who == 'vampire' else 1))
                else:                                                         # out of mana: to the nearest bonfire and back
                    for _ in range(int(REST / STEP)): s.one(STEP, False)
                    s.hp = s.max; s.mana = s.maxm
            left = s.mhp; T = 0; bite = 0.
            while left > 0 and s.t < s.secs:
                s.one(STEP, True); T += STEP; s.hp -= s.hurt * STEP * s.r.uniform(.4, 1.6)
                if bite > 0:
                    bite -= STEP
                    if bite <= 0:
                        s.hp = min(s.max, s.hp + (V['VAMP_FEED_HEAL'] + V['VAMP_FEED_LEVEL'] * s.L) * (V['VAMP_FEED_IN'] if s.place == 'in' else 1) * s.max); s.thirst = max(0, s.thirst - V['VAMP_FEED_THIRST']); left -= .9 * s.L; s.fed += 1; s.feednext = s.t + V['VAMP_FEED_WAIT']
                    continue
                d = s.dps() * STEP; left -= d
                if s.who == 'vampire' and bleeds and 'leech' not in s.off: s.hp = min(s.max, s.hp + d * V['VAMP_LEECH'] * s.power)
                if s.who == 'vampire' and prey and left < s.mhp * V['VAMP_FEED_LOW'] and s.t > s.feednext and left > 0 and 'feed' not in s.off: bite = V['VAMP_FEED_TIME']
                if s.hp <= 0: s.deaths += 1; s.hp = s.max; [s.one(STEP, False) for _ in range(int(25 / STEP))]; break
            else:
                if left <= 0: s.by['night' if s.dark > .5 else 'day'][0] += 1; s.kills += 1
        return s

def rate(L, who, cost, days=6, **k):
    n = [0, 0.]; d = [0, 0.]; al = 0; dead = 0
    for seed in range(days):
        s = Play(L, who, cost, seed=seed, start=seed * 24. / days, **k).run()
        for a, b in ((n, s.by['night']), (d, s.by['day'])): a[0] += b[0]; a[1] += b[1]
        al += s.kills; dead += s.deaths
    return dict(all=al, night=n[0] / max(n[1], 1), day=d[0] / max(d[1], 1), dead=dead)

def compare(L, cost, who='vampire', **k):
    a = rate(L, who, cost, days=DAYS, **k); b = rate(L, 'mortal', cost, days=DAYS, **{x: y for x, y in k.items() if x == 'place'}); pc = lambda x, y: (x / y - 1) * 100 if y else 0.
    return pc(a['all'], b['all']), pc(a['night'], b['night']), pc(a['day'], b['day']), a['dead'], b['dead']

if __name__ == '__main__':
    what = sys.argv[1] if len(sys.argv) > 1 else ''; DAYS = 48
    print('night: %.1f of 24 hours, the sun burns %.1f hours' % (sum(night(h / 100) for h in range(2400)) / 100, sum(sun(h / 100) >= V['VAMP_SUN_HIGH'] for h in range(2400)) / 100))
    if what == 'fever':
        for st in (1, 2, 3):
            for L in LEVELS: print('stage %d  level %3d   whole day %+5.1f %%   night %+5.1f %%   day %+5.1f %%' % ((st, L) + compare(L, .25, st)[:3]))
        sys.exit()
    ok = True
    for name, cost in STYLES:
        if what != 'all' and name != 'average': continue
        print('\n%s player (a fight costs %d %% health)\n%-7s%10s%10s%10s%14s' % (name, cost * 100, 'level', 'whole day', 'night', 'day', 'dungeon'))
        for L in LEVELS:
            a, n, d, x, y = compare(L, cost); i = compare(L, cost, place='in')[0]
            good = abs(a) <= 5 and 9 <= n <= 21 and d <= -6 and i <= 5; ok &= good or name != 'average'
            print('%-7d%+9.1f%%%+9.1f%%%+9.1f%%%+13.1f%%   %s%s' % (L, a, n, d, i, 'ok' if good else '<-', '' if x == y == 0 else '  (deaths %d against %d)' % (x, y)))
    if what == 'all':
        print('\nwithout one part (average player, level 80): whole day / night / day / dungeon')
        for o in ('melee', 'stamina', 'leech', 'feed', 'weak', 'burn', 'regen'):
            print('%-9s %+6.1f %+6.1f %+6.1f %+6.1f' % ((o,) + compare(80, .25, off=(o,))[:3] + (compare(80, .25, off=(o,), place='in')[0],)))
        print('\nthirst at the start (average, level 80)')
        for t in (0, 40, 70, 100): print('%-9d %+6.1f %+6.1f %+6.1f %+6.1f' % ((t,) + compare(80, .25, thirst=t)[:3] + (compare(80, .25, thirst=t, place='in')[0],)))
    print('\n' + ('all goals met' if ok else 'NOT within the goals'))
