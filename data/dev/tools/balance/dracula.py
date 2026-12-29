#!/usr/bin/env python3
"""The fight against Count Dracula, played with the numbers of dev/src/sh_dracula.qc and dev/src/server/sv_dracula.qc (read from there, nothing is copied).
python3 -B dracula.py                              hits, avoid, order and fights
python3 -B dracula.py hits | avoid | order | clips | fights [how many of each]
Players: raid = has seen it (sees a move after 0.65 s, gets 5% of them wrong), learning = 1 s, 25% wrong, blind = 1.3 s, 60% wrong. Gear: median = Nightsteel, best = Bloodforged."""
import math, os, random, re, statistics as st, sys
SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../src')
sh = open(SRC + '/sh_dracula.qc', encoding='latin1').read(); sv = open(SRC + '/server/sv_dracula.qc', encoding='latin1').read()
D = {}
for n, v in re.findall(r'^#define (\w+) ([^\n]+)', sh + '\n' + sv, re.M):
    try: D[n] = float(eval(v.split('//')[0].strip(), {}, D))
    except Exception: pass
num = lambda s: float(eval(s.replace('TRUE', '1').replace('FALSE', '0'), {}, D))
ACT = {} # Drac_Act
for name, body in re.findall(r'case ((?:DA|QA)_\w+):(.*?)break;', sh[sh.index('void(float act) Drac_Act ='):sh.index('Drac_ClipPart =')], re.S):
    m = re.search(r'Drac_ActSet\("(\w+)", ([^,]+), ([^)]+)\)', body); a = dict(clip=m[1], len=num(m[2]), t=[], c=[], mul=[], live=0, hard=0, title='')
    for t, c, mul in re.findall(r'Drac_ActBlow\(\d, ([^,]+), ([^,]+), ([^)]+)\)', body): a['t'].append(num(t)); a['c'].append(num(c)); a['mul'].append(num(mul))
    for f in ('live', 'hard'): a[f] = f'da_{f} = TRUE' in body
    x = re.search(r'Drac_ActName\(\d, "([^"]*)"', body); a['title'] = x[1] if x else ''; ACT[name] = a
SHAPE = {} # Drac_Shape
for name, body in re.findall(r'case (DA_\w+): (ds_kind[^\n]*?)break;', sh):
    s = dict(kind=re.search(r'DS_(\w+)', body)[1], half=180., r0=0., r1=0., ahead=float((re.search(r'\* (\d+)', body) or [0, 0])[1]))
    for f in ('half', 'r0', 'r1'):
        x = re.search(r'ds_%s = ([\w]+);' % f, body)
        if x: s[f] = num(x[1])
    SHAPE[name] = s
body = sv[sv.index('Drac_Script ='):sv.index('Drac_ScriptNext =')]; cut = [body.index('phase == 1'), body.index('phase == 2'), body.rindex('switch'), len(body)] # Drac_Script
ORDER = {k + 1: [(float(w.split()[0]), a) for w, a in re.findall(r'dr_wait = (?:i \? )?([\d.: ]+);\s*return (DA_\w+);', body[cut[k]:cut[k + 1]])] for k in range(3)}
DOME = [float(x) for x in re.findall(r'return (\d+);', sh[sh.index('Drac_DomeR ='):sh.index('Drac_PoolR =')])]; dome_r = lambda n: DOME[min(int(n), len(DOME) - 1)]
BRAZ = [(float(a), float(b)) for a, b in re.findall(r'dr_brazier\[\d\] = Drac_World\((-?\d+), (-?\d+)\)', sh)]
G = D['DRAC_GRACE']; POWER = D['DRAC_POWER']; HP = lambda L: 100 + 12 * (L - 1)
GEAR = dict(none=dict(armor=0, block=0, hit=62), worn=dict(armor=110, block=42, hit=44), median=dict(armor=139 + 17, block=54, hit=55.5), best=dict(armor=155 + 23, block=60, hit=62))
dps = lambda g, L: (GEAR[g]['hit'] + 30 + (L * 5 - 400) * .025) * 1.15 # as progress.py: one swing a second, half the skill points in it; 15% from rings, food and auras
power_of = lambda n: POWER * (D['DRAC_POWER_FEW'] + (1 - D['DRAC_POWER_FEW']) * min(1, max(0, (n - 3) / 7))); health_of = lambda n: D['DRAC_HP_EACH'] * (max(3, n) - D['DRAC_HP_LESS'])
def hurt(mul, power, armor, block=0, shield=False, rage=1): # Drac_Hurt
    base = power * mul * rage; return max(math.ceil(base * .12), math.ceil((base * .4 - block if shield else base) - armor * min(1, max(.35, mul))))

def hits():
    print(f"One blow in % of the health of a level 95 / 100 player, ten players (three: x {D['DRAC_POWER_FEW']})\n{'':26}{'no armor':>10}{'worn':>12}{'median':>12}{'best':>12}{'best, shield up':>17}")
    L = [(t, ACT[a]['mul'][k], ACT[a]['hard']) for t, a, k in (('Claw', 'DA_CLAW', 0), ('Three Cuts: 1st, 2nd', 'DA_COMBO', 0), ('Three Cuts: 3rd', 'DA_COMBO', 2), ('Behind You', 'DA_AMBUSH', 0), ('Sweep', 'DA_SWEEP', 0), ('Slam', 'DA_SLAM', 0), ('Stomp', 'DA_STOMP', 0), ('Dive', 'DA_FALL', 0), ('Terror', 'DA_ROAR', 0))]
    L += [(t, D['DRAC_' + k], h) for t, k, h in (('Hellfire, a ball', 'BALL_MUL', 0), ('Bat Storm, half a second', 'BATS_MUL', 1), ('Breath, half a second', 'BREATH_MUL', 0), ('Stomp, the ring', 'WAVE_MUL', 0), ('Mark, the others', 'MARK_MUL', 1), ('Mark, who carries it', 'MARK_SELF', 1), ('Fire at the wall, 1/2 s', 'WALLFIRE_MUL', 1))]
    for t, m, hard in L:
        c = [f"{100 * hurt(m, POWER, g['armor']) / HP(95):.0f} / {100 * hurt(m, POWER, g['armor']) / HP(100):.0f}" for g in GEAR.values()]; b = GEAR['best']
        print(f"{t:26}{c[0]:>10}{c[1]:>12}{c[2]:>12}{c[3]:>12}{'-' if hard else f'''{100 * hurt(m, POWER, b['armor'], b['block'], True) / HP(100):.0f}''':>17}")
    print(f"Pool {100 * D['DRAC_POOL_PART']:.1f}% every half second; bite {200 * D['DRAC_DRAIN_PART'] * D['DRAC_DRAIN_TIME']:.0f}% if nobody helps; Total Eclipse 100%; enrage x {D['DRAC_ENRAGE_MUL']}")

def avoid():
    print('The way out from the worst place, seen 0.65 s after it begins (0.2 of that is lag), sprint 300 a second. Seconds to spare:')
    print(f"{'':32}{'way':>5}{'time':>6}{'walking':>9}{'sprint':>8}{'after a sword blow':>20}{'after a maul blow':>19}"); bad = []
    def row(n, way, t, note='', must=True):
        l = [t - .65 - way / 200, t - .65 - way / 300, t - 1.65 - way / 300, t - 2.55 - way / 300]
        if l[1] < 0 and must: bad.append(n)
        print(f"{n:32}{way:5.0f}{t:6.2f}{l[0]:9.2f}{l[1]:8.2f}{l[2]:20.2f}{l[3]:19.2f}  {note}")
    T = lambda a: ACT[a]['t'][0] + G; S = lambda a: SHAPE[a]['r1']
    row('Slam, from its middle', S('DA_SLAM'), T('DA_SLAM')); row('Stomp', S('DA_STOMP'), T('DA_STOMP')); row('Dive, once the shadow stops', D['DRAC_DIVE_R'], T('DA_FALL'))
    row('Bat Storm, in or out', (S('DA_BATSTORM') - SHAPE['DA_BATSTORM']['r0']) / 2, D['DRAC_BATS_FROM'] + G); row('Behind You', S('DA_AMBUSH') - 76, ACT['DA_GONE']['len'] - .7 + ACT['DA_MISTIN']['len'] + T('DA_AMBUSH'), 'or the shield')
    row('Mark', D['DRAC_MARK_R'] + 60, D['DRAC_MARK_TIME'] + G); row('Hellfire, the next gap at 400', 400 * math.radians(D['DRAC_FAN_ANGLE'] / 2), D['DRAC_FAN_EVERY'] + 400 / D['DRAC_BALL_SPEED'], f"gaps are wider than the lanes from {D['DRAC_BALL_LANE'] / math.sin(math.radians(D['DRAC_FAN_ANGLE'] / 2)):.0f} on; nearer: behind him")
    row('Breath, half round him at 150', 150 * math.radians(D['DRAC_BREATH_SWING'] / 2 + D['DRAC_BREATH_HALF']), D['DRAC_BREATH_FROM'] + (D['DRAC_BREATH_TO'] - D['DRAC_BREATH_FROM']) / 2)
    row('Wing Gust, from him to a lee', math.hypot(D['DRAC_PX'], D['DRAC_PY']) - 26, ACT['DA_GUST']['t'][0], '1.5 s more when he leaps to the middle first')
    pts = [(x, y) for x in range(-660, 661, 60) for y in range(-520, 521, 40)]
    for k in (4, 3, 2, 1):
        far = lambda P: max(min(math.dist(p, c) for c in BRAZ[4 - k:]) for p in P) - D['DRAC_FIRELIGHT']
        row(f'Terror, {k} light(s), middle', far([p for p in pts if abs(p[0]) <= 300 and abs(p[1]) <= 250]), T('DA_ROAR')); row('        from the worst corner', far(pts), T('DA_ROAR'), 'start early: the order never changes' if k < 3 else '', False)
    for n in range(len(DOME)): row(f'Eclipse {n + 1}, dome {dome_r(n):.0f}', 700 - dome_r(n), (D['DRAC_ECLIPSE_CAST'] if n else D['DRAC_ECLIPSE_FIRST'] - D['DRAC_QUAZ_ENTER']) + G)
    print('Every one of them can be avoided.' if not bad else 'NOT AVOIDABLE: ' + ', '.join(bad)); return not bad

CHAIN = dict(DA_MISTOUT=4.6, DA_ASCEND=1.2 + 3.2 + 2.8, DA_BREATH=8.5, DA_GUST=5.1)
def order():
    print('Order of the special moves, seconds from the start of the phase (each wait begins when the one before is over, so no two of them ever run together):')
    for ph, l in ORDER.items():
        t = 0; out = []
        for w, a in l: t += w; out.append(f"{t:.0f} {ACT[a]['title'] or {'DA_MISTOUT': 'Behind You', 'DA_ASCEND': 'Dive'}.get(a, a)}"); t += CHAIN.get(a, ACT[a]['len'])
        print(f"  phase {ph}: {', '.join(out)}; again after {t:.0f} s" + (f"; Total Eclipse every {D['DRAC_ECLIPSE_EVERY']:.0f} s comes first" if ph == 3 else ''))
def clips():
    print('| move | clip | seconds | the blow lands at (part of the clip) |\n|---|---|---|---|')
    for a, v in ACT.items(): print(f"| {a} {v['title']} | {v['clip']} | {v['len']:g} | {', '.join(f'{t:g} s ({c:.0%})' for t, c in zip(v['t'], v['c'])) or '-'} |")

# ---- the fight itself, ten looks a second
HX, HY = D['DRAC_HX'], D['DRAC_HY']; PIL = [(D['DRAC_PX'] * a, D['DRAC_PY'] * b) for a, b in ((1, 1), (-1, 1), (-1, -1), (1, -1))]; HALF = 64; dist = math.dist
yaw = lambda a, b: math.degrees(math.atan2(b[1] - a[1], b[0] - a[0])); adiff = lambda a, b: (b - a + 180) % 360 - 180
polar = lambda o, y, r: (o[0] + math.cos(math.radians(y)) * r, o[1] + math.sin(math.radians(y)) * r)
clamp = lambda p, m: (min(HX - m, max(m - HX, p[0])), min(HY - m, max(m - HY, p[1])))
def free(p, m, r): # out of the pillars
    p = clamp(p, m)
    for c in PIL:
        if dist(p, c) < r: p = polar(c, yaw(c, p), r)
    return p
def blocked(a, b): # a pillar between
    l = dist(a, b) or 1; dx, dy = (b[0] - a[0]) / l, (b[1] - a[1]) / l
    return any(0 < (c[0] - a[0]) * dx + (c[1] - a[1]) * dy < l and abs((c[0] - a[0]) * dy - (c[1] - a[1]) * dx) < HALF for c in PIL)
class O:
    def __init__(s, **k): s.__dict__.update(k)
SKILL = dict(raid=(.65, .05), learning=(1.0, .25), blind=(1.3, .6))
FIXED = ('DA_GONE', 'DA_MISTOUT', 'DA_MISTIN', 'DA_ASCEND', 'DA_SHADOW', 'DA_FALL', 'DA_LEAP', 'DA_ECLIPSE', 'DA_TRANSFORM', 'DA_COLLAPSE') # Drac_MayChange
MELEE = ('DA_CLAW', 'DA_COMBO', 'DA_SWEEP')
def fight(n, gear, level, skill, seed, log=None):
    R = random.Random(seed); react, wrong = SKILL[skill]; g = GEAR[gear]; pw = power_of(n); mx = hp = health_of(n); DPS = dps(gear, level); dt = .1
    pl = [O(i=i, role='tank' if i == 0 else 'heal' if i == 1 or (i == 2 and n > 6) else 'far' if i % 3 == 0 else 'near', pos=(-150 + 60 * (i % 5), 200 - 80 * (i // 2)), hp=HP(level), max=HP(level), alive=True, busy=0, kind='', mana=545, pot=0, know={}, z={}, threat=0, dead=None, fan=set(), blk=False, burn=0, mk=None) for i in range(n)]
    b = O(pos=(0, 150), yaw=0., form=0, phase=1, act=None, t0=0, step=0, vic=pl[0], queue=None, script=0, due=ORDER[1][0][0] + 2, next=1, melee=0, tar=None, aim=(0, 0), hid=False, fires=15, pil=0, crash=False, scripted=False, serial=0, n=1, wall=False, far=0, near=0, hit0=0, org=(0, 0), yaw0=0, inn=set())
    f = O(hp=hp, pools=[], marks=None, fans=None, wave=None, adds=[], singer=None, ecl=0, ecl_t=0, dome=None, q=None, src={}, free=0, rage=1, pulses=0, pulse_t=0, steady=0); t = 0.; phase_t = {}
    alive = lambda: [p for p in pl if p.alive]
    def harm(p, d, why):
        if not p.alive: return
        p.hp -= d; f.src[why] = f.src.get(why, 0) + d; p.pot = 0
        if p.kind == 'pot': p.busy = min(p.busy, t)
        if p.hp <= 0: p.alive = False; p.dead = (round(t), why)
    def blow(p, mul, why, hard=False):
        s = p.blk and not hard; p.threat += pw * mul * .5 if s else 0; harm(p, hurt(mul, pw, g['armor'], g['block'], s, f.rage) * R.uniform(.96, 1.04), why)
    def zone(p, key, inside):
        if not inside: p.z.pop(key, None); return False
        if key not in p.z: p.z[key] = t; return False
        if t - p.z[key] < G - .02: return False
        p.z[key] = t + .5 - G; return True
    def do(a, hit=0):
        b.act, b.t0, b.step, b.yaw0, b.org, b.hit0 = a, t, 0, b.yaw, b.pos, hit; b.serial += 1; b.len = hit + 1.4 if a == 'DA_ECLIPSE' else ACT[a]['len']
        if log is not None: log.append((round(t, 1), a))
    def know(p, key, late=1e9): # has p seen it by now? Or gets it wrong (late: notices it in the end)
        if key not in p.know: p.know[key] = t + late if R.random() < wrong else t + max(.25, R.gauss(react, .15)) + R.random() * (.7 if p.role in ('near', 'tank') else .3)
        return t >= p.know[key]
    def go(p, to, speed):
        if p.busy > t:
            if p.kind not in ('cast', 'pot'): return
            p.busy = t; p.pot = 0
        d = dist(p.pos, to)
        if d < 1: return
        q = free(polar(p.pos, yaw(p.pos, to), min(d, speed * dt)), 16, HALF * 1.12 + 16)
        if d > 40 and dist(q, p.pos) < speed * dt * .3: q = free(polar(p.pos, yaw(p.pos, to) + 70, speed * dt), 16, HALF * 1.12 + 16)
        p.pos = q
    def walk(to, keep, speed):
        if dist(b.pos, to) > keep: b.pos = free(polar(b.pos, yaw(b.pos, to), min(speed * dt, dist(b.pos, to) - keep)), 100 if b.form else 44, HALF * 1.15 + (72 if b.form else 21))
    def center(): return polar(b.org, b.yaw0, SHAPE[b.act]['ahead']) if b.act == 'DA_SLAM' else b.aim if b.act == 'DA_FALL' else b.pos if ACT[b.act]['live'] else b.org
    lit = lambda p: any(b.fires >> k & 1 and dist(p.pos, BRAZ[k]) <= D['DRAC_FIRELIGHT'] for k in range(4))
    def struck(p):
        s = SHAPE[b.act]
        if s['kind'] == 'LIGHTS': return not lit(p)
        o = center(); d = dist(p.pos, o); return s['r0'] <= d <= s['r1'] and (s['kind'] != 'CONE' or d < 40 or abs(adiff(b.yaw, yaw(o, p.pos))) <= s['half'])
    def begin(a):
        A = alive()
        if a == 'DA_MISTOUT': b.tar = max(A, key=lambda p: dist(p.pos, b.pos))
        if a == 'DA_MARK' and (f.marks or len(A) < 2) or a == 'DA_CALL' and len(f.adds) > 3: return False
        if a == 'DA_BITE':
            c = [p for p in A if not p.blk and dist(p.pos, b.pos) < D['DRAC_BITE_REACH'] and not blocked(p.pos, b.pos)]
            if len(A) < 2 or not c: return False
            b.tar = min(c, key=lambda p: dist(p.pos, b.pos)); b.yaw = yaw(b.pos, b.tar.pos)
        if a in ('DA_GUST', 'DA_BREATH') and dist(b.pos, (0, 0)) > 50: b.queue = a; b.aim = (0, 0); do('DA_LEAP'); return True
        if a == 'DA_ASCEND': b.tar = R.choice(A)
        if a == 'DA_HELLFIRE': [p.fan.clear() for p in pl]
        if a in ('DA_HELLFIRE', 'DA_SLAM', 'DA_STOMP', 'DA_ROAR', 'DA_BREATH'): b.yaw = yaw(b.pos, b.vic.pos); b.n = R.choice((-1, 1))
        if a == 'DA_HELLFIRE': f.fans = O(t=t, org=b.pos, yaw=b.yaw)
        if a != 'DA_ECLIPSE': do(a); return True
        first = not f.ecl; f.dome = O(r=dome_r(f.ecl), on=False); f.ecl += 1; f.ecl_t = t + D['DRAC_ECLIPSE_EVERY']; b.pos = (0, 0); do(a, D['DRAC_ECLIPSE_FIRST'] if first else D['DRAC_ECLIPSE_CAST'])
        if first: f.q = O(pos=(315, 0), st='run', t=t + D['DRAC_QUAZ_ENTER'] + 2.2, vial=0)
        elif f.q.st == 'fight':
            to = min((free(polar((0, 0), k * 30, 290 if k % 2 else 190), 44, 100) for k in range(12)), key=lambda v: dist(v, f.q.pos) * .4 + 900 * sum(dist(v, q.pos) < 330 for q in f.pools) + R.random() * 200)
            f.q.st = 'run'; f.q.t = t + min(4.5, dist(to, f.q.pos) / 330 + .6); f.q.pos = to
        return True
    def over():
        a, b.act = b.act, None; b.next = t + (.9 if b.form else .8) * (.8 if b.phase == 3 else 1); b.near = t
        if a == 'DA_MISTOUT': b.hid = True; b.aim = None; do('DA_GONE')
        elif a == 'DA_GONE': b.pos = b.aim; b.yaw = yaw(b.pos, b.tar.pos); b.hid = False; do('DA_MISTIN')
        elif a == 'DA_MISTIN' and not b.queue and b.tar and b.tar.alive: do('DA_AMBUSH')
        elif a == 'DA_ASCEND': b.hid = True; do('DA_SHADOW')
        elif a == 'DA_FALL' and b.crash: b.crash = False; do('DA_HEART')
        elif a == 'DA_TRANSFORM': b.wall = True
        elif a == 'DA_ECLIPSE': f.q.st = 'down'
        elif a == 'DA_COLLAPSE': b.phase = 3; b.form = 0; b.pos = (0, 0); b.script = 0; b.queue = 'DA_ECLIPSE'; do('DA_MISTIN')
        elif a == 'DA_ROAR': b.fires = next((b.fires - (1 << k) for k in range(3) if b.fires >> k & 1), b.fires)
        elif a == 'DA_LEAP': b.pos = b.aim
        if b.act is None and not b.queue and b.scripted: b.scripted = False; b.due = t + ORDER[b.phase][b.script % len(ORDER[b.phase])][0]
    def result(win): return dict(win=win, t=t, left=f.hp / mx, dead=n - len(alive()), src=f.src, phase=b.phase, deaths=[p.dead for p in pl if p.dead], phase_t=phase_t, seconds=f.steady)
    while t < 900:
        t += dt; A = alive(); f.steady += len(A) * dt
        if not A: return result(False)
        if t > D['DRAC_ENRAGE']:
            f.rage = D['DRAC_ENRAGE_MUL']
            if t >= f.pulse_t:
                f.pulse_t = t + 2; f.pulses += 1
                for p in A: harm(p, p.max * (.02 + .008 * f.pulses) * f.rage, 'enrage')
        if b.act not in FIXED: # Drac_Course
            if b.phase == 1 and f.hp <= mx * D['DRAC_PHASE2'] or b.phase == 2 and f.hp <= mx * D['DRAC_PHASE3']:
                f.pools = []; f.marks = f.fans = f.wave = b.queue = None; b.scripted = True
                if b.phase == 1: b.phase = 2; b.script = 0; phase_t[2] = round(t); do('DA_TRANSFORM')
                else: f.adds = []; f.singer = None; b.wall = False; phase_t[3] = round(t); do('DA_COLLAPSE')
            elif b.phase == 3 and f.hp <= 1: return result(True)
        for p in A:
            if p.blk and dist(p.pos, b.pos) < (320 if b.form else 220): p.threat += D['DRAC_TAUNT'] * dt
        if b.act not in ('DA_BITE', 'DA_DRAIN'):
            sc = lambda p: (p.threat + 40) * (.7 if dist(p.pos, b.pos) > 500 else 1); top = max(A, key=sc)
            if not b.vic.alive or sc(top) > sc(b.vic) * 1.25: b.vic = top
        # what lies around
        f.pools = [q for q in f.pools if t - q.t < D['DRAC_POOL_TIME'] and not q.burnt]
        wet = lambda v: any(t - q.t > D['DRAC_POOL_SAFE'] and dist(v, q.pos) < D['DRAC_POOL_R0'] + (D['DRAC_POOL_R'] - D['DRAC_POOL_R0']) * min(1, (t - q.t) / D['DRAC_POOL_GROW']) for q in f.pools)
        for p in A:
            if zone(p, 'pool', wet(p.pos)): harm(p, p.max * D['DRAC_POOL_PART'], 'pools')
            if zone(p, 'wall', b.wall and p.pos != clamp(p.pos, D['DRAC_WALLFIRE'])): blow(p, D['DRAC_WALLFIRE_MUL'], 'wall fire', True); p.burn = t + 5
            if p.burn > t: harm(p, 23 * dt, 'burning')
        if not b.hid and b.act != 'DA_ECLIPSE' and wet(b.pos): f.hp = min(mx, f.hp + mx * D['DRAC_POOL_HEAL'] * dt)
        if f.marks and t - f.marks.t >= D['DRAC_MARK_TIME'] + G:
            for m in f.marks.who:
                for p in (A if m.alive else []):
                    if p is m: blow(p, D['DRAC_MARK_SELF'], 'mark, own', True)
                    elif dist(p.pos, m.pos) < D['DRAC_MARK_R']: blow(p, D['DRAC_MARK_MUL'], 'mark', True)
            f.marks = None
        if f.fans:
            for k in range(3):
                d1 = (t - f.fans.t - D['DRAC_FAN_FIRST'] - D['DRAC_FAN_EVERY'] * k) * D['DRAC_BALL_SPEED']; nb = 6 if k == 1 else 7
                for p in (A if 0 <= d1 <= 1600 else []):
                    if k in p.fan or blocked(f.fans.org, p.pos): continue
                    d = dist(p.pos, f.fans.org); rel = adiff(f.fans.yaw, yaw(f.fans.org, p.pos))
                    for i in range(nb):
                        o = math.radians(rel - (i - (nb - 1) / 2) * D['DRAC_FAN_ANGLE'])
                        if math.cos(o) > 0 and abs(math.sin(o) * d) < D['DRAC_BALL_LANE'] and abs(math.cos(o) * d - d1) < 40: p.fan.add(k); blow(p, D['DRAC_BALL_MUL'], 'Hellfire'); p.burn = t + 5; break
            if t - f.fans.t > 8: f.fans = None
        if f.wave:
            r = 175 + (t - f.wave.t) * D['DRAC_WAVE_SPEED']
            for p in A:
                if p.i not in f.wave.done and 175 < dist(p.pos, f.wave.org) < min(r, D['DRAC_WAVE_MAX']):
                    f.wave.done.add(p.i)
                    if R.random() < wrong or p.kind in ('pot', 'cast') and p.busy > t: blow(p, D['DRAC_WAVE_MUL'], 'ring')
            if r > D['DRAC_WAVE_MAX']: f.wave = None
        # the household
        if f.singer:
            if f.singer.hp < f.singer.max: f.adds.append(f.singer); f.singer = None
            elif t - f.singer.t >= D['DRAC_SONG_TIME']: f.hp = min(mx * (1 if b.phase == 1 else D['DRAC_PHASE2']), f.hp + mx * D['DRAC_SONG_HEAL']); f.singer.t = t
        f.adds = [a for a in f.adds if a.hp > 0]
        for a in f.adds:
            if t >= a.next:
                a.next = t + 1.8; p = min(A, key=lambda p: dist(p.pos, a.pos)) if R.random() < .5 else R.choice(A)
                if R.random() < .55: harm(p, max(1, a.dmg * pw / POWER - g['armor'] - (g['block'] if p.blk else 0)), 'household')
        # him: Drac_Acting
        if b.act:
            a = ACT[b.act]; at = t - b.t0; k = b.step // 2
            if k < len(a['t']):
                hit = b.hit0 or a['t'][k]
                if a['live'] and at < hit - .12:
                    v = b.tar if b.act == 'DA_AMBUSH' else b.vic; b.yaw += max(-26, min(26, adiff(b.yaw, yaw(b.pos, v.pos)))) * (.42 if b.form else 1); walk(v.pos, 120 if b.form else 62, 215)
                if b.act == 'DA_BITE' and at > hit - .35 and dist(b.pos, b.tar.pos) > 50: b.pos = polar(b.tar.pos, yaw(b.tar.pos, b.pos), 40)
                if not b.step & 1 and at >= hit - .01:
                    b.step += 1; b.inn = {p.i for p in A if a['mul'][k] and struck(p)}
                    if b.act == 'DA_STOMP': f.wave = O(t=t, org=b.pos, done=set())
                    if b.act == 'DA_MARK': c = [p for p in A if p is not b.vic]; f.marks = O(t=t, who=R.sample(c, min(3 if n >= 8 else 2 if n >= 5 else 1, max(1, len(A) - 1), len(c)))) if c else None
                    if b.act == 'DA_POOLS': f.pools += [O(pos=clamp(p.pos, 20), t=t, burnt=False) for p in R.sample(A, min(len(A), max(2, min(5, math.ceil(len(A) * .5)))))]
                    if b.act == 'DA_CALL':
                        bats = b.script > 7; spot = lambda: (-510 + 340 * R.randrange(4), R.choice((-540, 540)))
                        f.adds += [O(hp=260 + 20 * n if bats else 560 + 35 * n, pos=spot(), next=t + 2.5, dmg=200 if bats else 250) for _ in range(max(1, min(4, len(A) // 2)) + bats)]
                        if not f.singer: f.singer = O(hp=700 + 90 * n, max=700 + 90 * n, t=t, pos=spot(), next=t + 2, dmg=230)
                    if b.act == 'DA_GUST':
                        for p in A:
                            q = polar(p.pos, yaw(b.pos, p.pos), 480)
                            if not blocked(b.pos, p.pos) and not blocked(p.pos, q): p.pos = clamp(q, 17); p.busy = t + .7; p.kind = 'air'
                    if b.act == 'DA_TRANSFORM': b.form = 1; b.fires = 15
                    if b.act == 'DA_FALL':
                        b.hid = False; b.pos = free(b.aim, 100, HALF * 1.15 + 72)
                        for i, c in enumerate(PIL):
                            if dist(b.aim, c) < D['DRAC_DIVE_PILLAR'] and not b.pil >> i & 1: b.pil |= 1 << i; b.crash = True
                elif b.step & 1 and at >= hit + G - .01:
                    b.step += 1; parry = False
                    if b.act == 'DA_ECLIPSE':
                        for p in A:
                            if not (f.dome.on and dist(p.pos, f.q.pos) < f.dome.r + 6): harm(p, 9999, 'eclipse')
                    if b.act == 'DA_BITE' and b.tar.alive and not b.tar.blk and dist(b.tar.pos, b.pos) < 130: f.free = 0; do('DA_DRAIN'); continue
                    for p in (A if a['mul'][k] else []):
                        if p.i not in b.inn or not struck(p): continue
                        if b.act == 'DA_COMBO' and k == 2 and p.blk and R.random() < (.3 if skill == 'raid' else .1): parry = True; continue
                        blow(p, a['mul'][k], a['title'] or b.act[3:].title(), a['hard'])
                        if b.act == 'DA_ROAR': p.busy = t + 2; p.kind = 'stun'
                        if b.act == 'DA_TRANSFORM': p.pos = clamp(polar(p.pos, yaw(b.pos, p.pos), 300), 80)
                    if parry: do('DA_STUN'); continue
            if b.act == 'DA_GONE' and at >= .7 and b.aim is None:
                if not b.tar.alive: b.tar = R.choice(A)
                b.aim = free(polar(b.tar.pos, R.random() * 360, 76), 44, HALF * 1.15 + 21)
            if b.act == 'DA_BATSTORM' and at >= D['DRAC_BATS_FROM'] - .01:
                for p in A:
                    if zone(p, 'bats', at < D['DRAC_BATS_TO'] and D['DRAC_BATS_R0'] <= dist(p.pos, b.org) <= D['DRAC_BATS_R1']): blow(p, D['DRAC_BATS_MUL'], 'Bat Storm', True)
            if b.act == 'DA_BREATH' and at >= D['DRAC_BREATH_FROM'] - .01:
                by = b.yaw0 + b.n * (min(1, (at - D['DRAC_BREATH_FROM']) / (D['DRAC_BREATH_TO'] - D['DRAC_BREATH_FROM'])) - .5) * D['DRAC_BREATH_SWING']
                for p in A:
                    if zone(p, 'breath', at < D['DRAC_BREATH_TO'] and abs(adiff(by, yaw(b.pos, p.pos))) < D['DRAC_BREATH_HALF'] and not blocked(b.pos, p.pos)): blow(p, D['DRAC_BREATH_MUL'], 'Breath'); p.burn = t + 5
            if b.act == 'DA_SHADOW':
                if not b.tar.alive: b.tar = R.choice(A)
                if at >= b.len: b.aim = clamp(b.tar.pos, 60); do('DA_FALL'); continue
            if b.act == 'DA_DRAIN':
                b.tar.busy = t + .3; b.tar.kind = 'held'
                if at >= b.step * .5: b.step += 1; harm(b.tar, b.tar.max * D['DRAC_DRAIN_PART'], 'bite'); f.hp = min(mx, f.hp + mx * D['DRAC_DRAIN_HEAL'])
                if f.free >= mx * D['DRAC_DRAIN_FREE']: do('DA_SHAKEN'); continue
                if not b.tar.alive or len(alive()) < 2: over(); continue
            if at >= b.len: over()
        if not b.act: # Drac_Choose
            q, b.queue = b.queue, None; o = ORDER[b.phase]; a = o[b.script % len(o)][1]
            if q and begin(q): pass
            elif b.phase == 3 and t >= f.ecl_t and not f.marks: begin('DA_ECLIPSE'); b.scripted = True
            elif t >= b.due and (b.phase < 3 or t + dict(DA_MARK=8, DA_MISTOUT=4.8, DA_BITE=6.5, DA_HELLFIRE=7).get(a, ACT[a]['len']) < f.ecl_t + 1.5):
                b.script += 1
                if begin(a): b.scripted = True
                else: b.due = t + 1
            else:
                d = dist(b.pos, b.vic.pos); b.yaw += max(-30, min(30, adiff(b.yaw, yaw(b.pos, b.vic.pos)))); reach = 235 if b.form else 118
                if d < 430: b.far = t
                if d < reach + 30: b.near = t
                if t - b.far > 3.5 or t - b.near > 6:
                    b.far = b.near = t
                    if b.form: b.aim = free(polar(b.vic.pos, yaw(b.vic.pos, b.pos), 170), 100, HALF * 1.15 + 72); do('DA_LEAP')
                    else: b.tar = b.vic; do('DA_MISTOUT')
                elif d <= reach and t >= b.next: b.melee += 1; do('DA_SWEEP' if b.form else 'DA_CLAW' if b.melee % 3 else 'DA_COMBO')
                else: walk(b.vic.pos, 130 if b.form else 62, D[{1: 'DRAC_WALK', 2: 'DRAC_WALK_BEAST', 3: 'DRAC_WALK_LAST'}[b.phase]])
        q = f.q
        if q:
            if q.st == 'run' and t >= q.t + .6: q.st = 'plant'; f.dome.on = True
            if q.st == 'up' and t >= q.t: q.st = 'run' if b.act == 'DA_ECLIPSE' else 'fight'; q.t = t; q.vial = t + 1.5
            if q.st == 'fight':
                if t >= q.vial and f.pools: q.vial = t + 4.5; v = min(f.pools, key=lambda x: dist(x.pos, q.pos)); [setattr(x, 'burnt', True) for x in f.pools if dist(x.pos, v.pos) < 130]
                if b.act != 'DA_ECLIPSE' and not b.hid: q.pos = polar(b.pos, 0, 84); f.hp -= 95 / 2.4 * .6 * dt
        # the players
        immune = b.hid or b.act in ('DA_TRANSFORM', 'DA_COLLAPSE', 'DA_ECLIPSE', 'DA_ASCEND', 'DA_SHADOW', 'DA_GONE'); soft = D['DRAC_HEART_MUL'] if b.act == 'DA_HEART' else 1.25 if b.act in ('DA_STUN', 'DA_SHAKEN') else 1
        at = t - b.t0; thick = 66 if b.form else 15; S = b.serial
        for p in alive():
            p.hp = min(p.max, p.hp + 3 * dt); p.mana = min(545, p.mana + 2 * dt); p.blk = False
            if p.busy > t and p.kind in ('held', 'stun', 'air'): continue
            if p.pot and t >= p.pot: p.hp = min(p.max, p.hp + p.max * .34); p.pot = 0
            to = None; hold = False; pool = next((x for x in f.pools if dist(p.pos, x.pos) < D['DRAC_POOL_R'] + 12), None); d = dist(p.pos, b.pos)
            if b.act == 'DA_ECLIPSE':
                if q.st == 'down':
                    to = q.pos
                    if dist(p.pos, to) < 75: q.st = 'up'; q.t = t + 1
                elif at > (D['DRAC_QUAZ_ENTER'] if b.hit0 == D['DRAC_ECLIPSE_FIRST'] else 0) and (know(p, S) or at > 4.5 and R.random() < .04): # sooner or later everybody sees that one
                    to = q.pos if dist(p.pos, q.pos) > f.dome.r * .7 else None; hold = True
            elif b.act in ('DA_SLAM', 'DA_STOMP', 'DA_FALL', 'DA_TRANSFORM') and at < ACT[b.act]['t'][0] + G and know(p, S):
                o = center(); r = SHAPE[b.act]['r1']; hold = b.act == 'DA_FALL'
                if dist(p.pos, o) < r + 18: to = min((clamp(polar(o, k * 30, r + 32), 80) for k in range(12)), key=lambda v: dist(v, p.pos) + 999 * (dist(v, o) < r + 5))
            elif b.act == 'DA_SHADOW':
                if p is b.tar and b.pil != 15 and know(p, S): c = min((c for i, c in enumerate(PIL) if not b.pil >> i & 1), key=lambda c: dist(c, p.pos)); v = polar(c, yaw(c, (0, 0)), 100); to = v if dist(p.pos, v) > 12 else None; hold = True
                elif p is not b.tar and know(p, S) and dist(p.pos, b.tar.pos) < 280: to = polar(b.tar.pos, yaw(b.tar.pos, p.pos), 330)
            elif (b.act == 'DA_GUST' or b.queue == 'DA_GUST') and know(p, ('gust', b.script)): c = min(PIL, key=lambda c: dist(c, p.pos)); v = polar(c, yaw((0, 0), c), HALF + 45); to = v if dist(p.pos, v) > 15 else None; hold = True
            elif b.act == 'DA_BREATH' and know(p, S):
                rel = adiff(b.yaw0, yaw(b.pos, p.pos)) * b.n; gone = (at - D['DRAC_BREATH_FROM']) * D['DRAC_BREATH_SWING'] / (D['DRAC_BREATH_TO'] - D['DRAC_BREATH_FROM']) - D['DRAC_BREATH_SWING'] / 2 - D['DRAC_BREATH_HALF'] - 4 if at > D['DRAC_BREATH_FROM'] else -999 # what is behind that has burnt already
                if gone < rel < 120: to = polar(b.pos, yaw(b.pos, p.pos) + (-25 if rel < -70 and at < 2 else 25) * b.n, max(110, min(d, 260) - 20))
            elif b.act == 'DA_ROAR' and know(p, S): c = min((BRAZ[k] for k in range(4) if b.fires >> k & 1), key=lambda c: dist(c, p.pos)); to = c if dist(p.pos, c) > 130 else None; hold = True
            elif b.act == 'DA_BATSTORM' and at < D['DRAC_BATS_TO'] and know(p, S):
                if 135 < d < 445: v = polar(b.org, yaw(b.org, p.pos), 470); to = v if d > 290 and v == clamp(v, 20) else polar(b.org, yaw(b.org, p.pos), 90)
                else: hold = d > 400
            elif b.act == 'DA_BITE' and at < 1.9: p.blk = hold = know(p, S)
            elif b.act in ('DA_GONE', 'DA_MISTIN', 'DA_AMBUSH') and p is b.tar: p.blk = hold = b.aim is not None and know(p, ('amb', b.script, b.phase))
            elif f.fans and know(p, ('fan', f.fans.t)):
                o = f.fans.org; d = dist(p.pos, o); late = t - f.fans.t - d / D['DRAC_BALL_SPEED'] - .1; rel = adiff(f.fans.yaw, yaw(o, p.pos)); k = 0 if late < 1.5 else 1 if late < 2.9 else 2
                if abs(rel) < 80 and late < 4.4:
                    if p.role == 'tank': p.blk = hold = True
                    elif d < 290: to = polar(o, f.fans.yaw + math.copysign(min(110, abs(rel) + 30), rel), max(80, d))
                    else: c = min([-76, -50, -30, -10, 10, 30, 50, 76] if k != 1 else [-80, -60, -40, -20, 0, 20, 40, 60, 80], key=lambda c: abs(c - rel)); v = polar(o, f.fans.yaw + c, d); to = v if dist(v, p.pos) > 6 else None; hold = True
            if b.act in MELEE and p.role != 'tank' and d < (310 if b.form else 165) and (p is b.vic or abs(adiff(b.yaw, yaw(b.pos, p.pos))) < 85) and know(p, S):
                if p is b.vic: p.blk = hold = True
                else: to = polar(b.pos, b.yaw + math.copysign(110, adiff(b.yaw, yaw(b.pos, p.pos))), max(80, d))
            m = f.marks
            if m and to is None:
                if p in m.who and know(p, ('mark', m.t)):
                    o = [x.pos for x in alive() if x is not p]; hold = True
                    if o and min(dist(p.pos, x) for x in o) < D['DRAC_MARK_R'] + 30:
                        if not p.mk or p.mk[0] != m.t or R.random() < .1: p.mk = (m.t, max(((x, y) for x in range(-660, 661, 110) for y in range(-520, 521, 104)), key=lambda v: min(330, min(dist(v, x) for x in o)) - .35 * dist(v, p.pos) - 400 * any(dist(v, x.pos) < 170 for x in f.pools)))
                        to = p.mk[1]
                elif p not in m.who and t - m.t > 2.5 and know(p, ('near', m.t)):
                    c = [x for x in m.who if x.alive and dist(x.pos, p.pos) < D['DRAC_MARK_R'] + 10]
                    if c and (p.role != 'tank' or t - m.t > 4.5): to = clamp(polar(c[0].pos, yaw(c[0].pos, p.pos), 330), 30)
            if to is None and pool and know(p, ('pool', pool.t, pool.pos), 3.5): v = polar(pool.pos, yaw(pool.pos, p.pos) if dist(pool.pos, p.pos) > 1 else 0, D['DRAC_POOL_R'] + 45); to = v if v == clamp(v, 25) else (0, 0)
            if b.wall and to is None and p.pos != clamp(p.pos, D['DRAC_WALLFIRE'] + 10): to = clamp(p.pos, D['DRAC_WALLFIRE'] + 50)
            if to is not None: go(p, to, 300); continue
            if q and q.st == 'down' and p is min((x for x in alive() if x.role != 'tank'), default=p, key=lambda x: dist(x.pos, q.pos)):
                if dist(p.pos, q.pos) < 75: q.st = 'up'; q.t = t + 1
                else: go(p, q.pos, 300); continue
            if p.busy > t or p.blk and p.role != 'tank': continue
            if p.role == 'heal' and p.mana < 35: p.busy = t + 3; p.kind = 'pot'; p.mana += 160; continue
            if p.hp < p.max * (.4 if p.role == 'tank' or skill == 'blind' else .55) and not (p is b.vic and b.act in MELEE): p.busy = t + 3; p.kind = 'pot'; p.pot = t + 3.2; continue
            if p.role == 'heal' and p.mana >= 35:
                low = [x for x in alive() if x.hp < x.max - 220]
                if any(dist(x.pos, p.pos) < 250 for x in low):
                    p.busy = t + 3; p.kind = 'cast'; p.mana -= 35
                    for x in low:
                        if dist(x.pos, p.pos) < 250: x.hp = min(x.max, x.hp + 200)
                    continue
                if low and not hold: x = min(low, key=lambda x: dist(x.pos, p.pos)); go(p, polar(x.pos, yaw(x.pos, p.pos), 200), 200); continue
            goal = f.singer if f.singer and p.role != 'tank' and (p.role == 'far' or p.i % 2 or n < 5) else min(f.adds, key=lambda a: dist(a.pos, p.pos)) if f.adds and p.role != 'tank' and (p.i % 2 or n < 6) else None
            if goal:
                if dist(p.pos, goal.pos) < (700 if p.role == 'far' else 80): goal.hp -= DPS * .8 * dt; goal.pos = polar(goal.pos, yaw(goal.pos, p.pos), min(6, dist(goal.pos, p.pos)))
                elif not hold: go(p, goal.pos, 300)
                continue
            if p.role == 'tank':
                p.blk = p.blk or (b.act in MELEE and R.random() > wrong * .1) or (d < 200 and int(t * 2 + p.i) % 5 < 3) # holds him with the shield, strikes in between
                if p is b.vic and not b.act and any(dist(b.pos, x.pos) < 175 for x in f.pools): # leads him out of the blood
                    p.mv = getattr(p, 'mv', None) if getattr(p, 'mv', None) and not any(dist(p.mv, x.pos) < 230 for x in f.pools) else min(((x, y) for x in range(-600, 601, 120) for y in range(-450, 451, 100)), key=lambda v: dist(v, p.pos) + 9999 * any(dist(v, x.pos) < 240 for x in f.pools)); go(p, p.mv, 200)
                elif d > thick + 60 and not b.hid and not hold: go(p, b.pos, 300 if p is not b.vic else 200)
            elif not hold and not b.hid:
                if p.role == 'far': want = clamp(polar(b.pos, b.yaw + 100 + p.i * 40 % 160, 380), 100) if d < 260 or d > 520 or blocked(p.pos, b.pos) else p.pos
                else: want = polar(b.pos, b.yaw + 135 + p.i * 37 % 90, thick + 55 if p.role == 'near' else 190)
                if dist(want, p.pos) > (14 if p.role == 'near' else 45): go(p, want, 240)
            if not immune and dist(p.pos, b.pos) - thick < (900 if p.role == 'far' else 72) and not p.blk:
                dm = DPS * dict(tank=.5, heal=.45, far=.74, near=.86)[p.role] * dict(raid=.9, learning=.78, blind=.65)[skill] * dt * soft; f.hp -= dm; p.threat += dm; f.free += dm
        f.hp = max(f.hp, mx * (D['DRAC_PHASE2'] if b.phase == 1 else D['DRAC_PHASE3'] if b.phase == 2 else 0))
    return result(False)
STEADY = ('Claw', 'Three Cuts', 'Sweep', 'household', 'mark, own', 'Transform') # what a group can't get round; everything else is somebody's mistake
def fights(count=12):
    print(f'\n{count} fights each. Length in minutes: middle (shortest - longest) of the won ones. "steady" = % of a player\'s health a second from what nobody can avoid, "mistakes" = the rest (without Eclipse)')
    for skill in SKILL:
        for n in (3, 5, 10):
            for gear, L in (('median', 95), ('best', 100)):
                r = [fight(n, gear, L, skill, 1000 * n + s) for s in range(count)]; w = [x for x in r if x['win']]; l = [x for x in r if not x['win']]; src = {}
                for x in r:
                    for k, v in x['src'].items():
                        if k != 'eclipse': src[k] = src.get(k, 0) + v
                tot = sum(x['seconds'] for x in r) * HP(L) / 100; s = sum(v for k, v in src.items() if k in STEADY); top = ', '.join(f'{k} {100 * v / sum(src.values()):.0f}%' for k, v in sorted(src.items(), key=lambda q: -q[1])[:5])
                m = f"{st.median(x['t'] for x in w) / 60:.1f} ({min(x['t'] for x in w) / 60:.1f} - {max(x['t'] for x in w) / 60:.1f}), {st.mean(x['dead'] for x in w):.1f} fallen" if w else '-'
                print(f"  {skill:9}{n:3} {gear:7}{L:4}: won {len(w):2}  {m:28} " + (f"lost in phase {min(x['phase'] for x in l)}-{max(x['phase'] for x in l)}, he had {100 * st.mean(x['left'] for x in l):.0f}%  " if l else '') + f"| steady {s / tot:.2f}, mistakes {(sum(src.values()) - s) / tot:.2f}: {top}")
if __name__ == '__main__':
    a = sys.argv[1] if len(sys.argv) > 1 else 'all'
    for name, fn in (('hits', hits), ('avoid', avoid), ('order', order)):
        if a in (name, 'all'): fn(); print()
    if a == 'clips': clips()
    if a in ('fights', 'all'): fights(int(sys.argv[2]) if len(sys.argv) > 2 else 12)
