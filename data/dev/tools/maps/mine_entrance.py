"""enter_dun1: timber portal, rails, props and gate for the Elderfen Mines entrance (2026-12-26). The ground, the rock face and
the tunnel itself are terrain (../terrain/mine_entrance.py, which also has the tunnel's course). Origin = middle of the opening at
floor level, +y out of the hill. Replaces the old hand made enter_dun1.map (git history).
    ERICW=<tools> python3 mine_entrance.py <texture dir> <out dir>"""
import sys, os, math; sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'terrain'))
import bl, numpy as np; from bl import M, unit, build; from parts import rubble; from mine_entrance_course import PATH, ROOM
P = np.array(PATH, float); L = np.r_[0, np.cumsum(np.hypot(*np.diff(P, axis=0).T))]
def at(s):
    """point and heading (into the hill) on the centre line, s units from its outer end"""
    s = min(max(s, -400), L[-1]); i = max(0, min(len(P) - 2, int(np.searchsorted(L, s, 'right')) - 1)); d = unit(P[i + 1] - P[i]); return P[i] + d * (s - L[i]), d
def smooth(s): q = [at(s + o)[0] for o in (-60, -30, 0, 30, 60)]; p = np.mean(q, 0) if s > 60 else at(s)[0]; e = at(s + 40)[0] - at(s - 40)[0]; return p, unit(e)
def post(m, x, y, h, w=20, d=20, z=-24): m.bev(x - w / 2, y - d / 2, z, x + w / 2, y + d / 2, h, 'tr_logsh', 2, .5)
def timberset(m, s, hw=96, h=196, brace=True, lamp=0):
    """two posts and a cap across the drift"""
    p, d = smooth(s); a = math.degrees(math.atan2(-d[0], d[1])) + 180; r = m.r
    with m.push(p[0], p[1], 0, a):
        for sx in (-1, 1): m.beam((sx * (hw + 7), 0, -20), (sx * hw, 0, h), 18, 18, 'tr_logs', .5, ends='tr_logend', round_=8)
        m.beam((-hw - 30, 0, h + 8), (hw + 30, r.uniform(-2, 2), h + 8), 20, 20, 'tr_logs', .5, ends='tr_logend', round_=8)
        if brace:
            for sx in (-1, 1): m.beam((sx * (hw - 4), 0, h - 46), (sx * (hw - 46), 0, h), 9, 9, 'tr_boards', .4)
        for sx in (-1, 1):     # lagging boards behind the posts
            for k in range(3): m.beam((sx * (hw + 17), -46 + r.uniform(-6, 6), 40 + k * 52 + r.uniform(-8, 8)), (sx * (hw + 17), 46 + r.uniform(-6, 6), 40 + k * 52 + r.uniform(-8, 8)), 4, 20, 'tr_boards', .5)
        if lamp:
            x = lamp * (hw - 14); m.beam((lamp * hw, 6, h - 22), (x - lamp * 8, 26, h - 22), 4, 4, 'tr_iron', .4); m.prop('lanternceil', (x - lamp * 6, 24, h - 25)); m.light((x - lamp * 10, 26, h - 52), 220, '1 0.66 0.38', wait=1.3); m.dlight((x - lamp * 10, 28, h - 54), 330, '1 0.6 0.3')
def rails(m, s0, s1):
    g = m.cur; m.group('func_detail_illusionary'); S = np.arange(s0, s1 + 1, 32.); Q = [smooth(s) if s >= 0 else at(s) for s in S]
    for (a, d), (b, e) in zip(Q, Q[1:]):
        for o in (-22, 22): pa = a + np.array([-d[1], d[0]]) * o; pb = b + np.array([-e[1], e[0]]) * o; f = unit(pb - pa); m.beam((*(pa - f), 6.5), (*(pb + f), 6.5), 3, 5, 'tr_iron', .4)
        n = np.array([-d[1], d[0]]); c = (a + b) / 2; w = 36 + m.r.uniform(-3, 3); m.beam((*(c - n * w), 1.6), (*(c + n * w), 1.6), 10, 5, 'tr_boards', .4)
    m.cur = g
def cart(m, x, y, a, full=True, z=0, tip=0):
    with m.push(x, y, z, a):
        for sx in (-22, 22):
            for sy in (-17, 17): m.hull([(sx + o, sy + 8 * math.cos(t), 15 + 8 * math.sin(t)) for o in (-2.5, 2.5) for t in np.arange(8) * math.pi / 4], 'tr_iron', .4)
        m.box(-18, -34, 17, 18, 34, 22, 'tr_boards', .4)
        lo, hi = [(sx * 19, sy * 30, 22) for sx in (-1, 1) for sy in (-1, 1)], [(sx * 28, sy * 40, 58) for sx in (-1, 1) for sy in (-1, 1)]
        k = lambda q, w: (q[0] * w, q[1] * w, q[2])
        for sx in (-1, 1): m.hull([p for q in lo + hi if q[0] * sx > 0 for p in (q, (q[0] - sx * 3, q[1], q[2]))], 'tr_iron', .5)
        for sy in (-1, 1): m.hull([p for q in lo + hi if q[1] * sy > 0 for p in (q, (q[0], q[1] - sy * 3, q[2]))], 'tr_iron', .5)
        m.box(-19, -30, 21, 19, 30, 24, 'tr_iron', .5)
        for sx in (-1, 1): m.beam((sx * 28.5, -42, 58), (sx * 28.5, 42, 58), 4, 4, 'tr_boards', .4)
        for sy in (-1, 1): m.beam((-30, sy * 41, 58), (30, sy * 41, 58), 4, 4, 'tr_boards', .4)
        if full:
            for i in range(9): m.rock((m.r.uniform(-15, 15), m.r.uniform(-26, 26), 50 + m.r.uniform(0, 9)), m.r.uniform(9, 14), ('px_rock05', 'tr_cliff')[i % 3 == 0], .4, 12, (1, 1, .8))
def main(tex, out):
    m = M('enter_dun1', 1207); m.sky(up=70, key=40, minl=22); m.group(); r = m.r
    # ------------------------------------------------ portal in the rock face (y -70 .. 14)
    for s in (-1, 1):
        post(m, s * 112, 4, 214, 28, 28); post(m, s * 112, -52, 214, 24, 24)
        m.beam((s * 112, 20, 122), (s * 60, 20, 208), 12, 12, 'tr_boards', .4); m.box(s * 112 - 17, -11, -24, s * 112 + 17, 21, 10, 'tr_graystone', .6)
        m.box(s * 112 - 15.5, -10.5, 150, s * 112 + 15.5, 18.7, 158, 'tr_iron', .4)
        for k in range(5): m.box(min(s * 126, s * 131), -70, 8 + k * 42, max(s * 126, s * 131), 2, 45 + k * 42, 'tr_boards', .5)
    m.beam((-168, 5, 228), (168, 5, 228), 32, 30, 'tr_logs', .6, ends='tr_logend', round_=8); m.beam((-150, -52, 226), (150, -52, 226), 26, 26, 'tr_logs', .6, ends='tr_logend', round_=8)
    m.beam((-178, 26, 262), (178, 26, 262), 22, 22, 'tr_logs', .6, ends='tr_logend', round_=8)
    for k in range(12): x = -154 + k * 28; m.beam((x, 44, 268 + r.uniform(-2, 2)), (x + r.uniform(-2, 2), -84, 300 + r.uniform(-4, 4)), 26, 5, 'tr_boards', .5)       # little roof over the opening
    for s in (-1, 1): m.beam((s * 112, 8, 214), (s * 112, 38, 262), 10, 10, 'tr_boards', .4)
    # sign, on two chains
    m.box(-92, 41, 214, 92, 45, 250, {'side': 'tr_boards'}, .5); m.box(-88, 44.5, 217, 88, 45.6, 247, lambda n: ('tr_minesign', 'fit') if n[1] > .9 else 'tr_boards', .5)
    for s in (-1, 1): m.beam((s * 70, 43, 248), (s * 70, 36, 262), 2.5, 2.5, 'tr_iron', .3); m.beam((-94 if s < 0 else 94, 43, 212), (-94 if s < 0 else 94, 43, 252), 5, 6, 'tr_boards', .4)
    # rock closing the face round the timber
    for s in (-1, 1):
        for y, z, q, d in ((-66, 60, 104, 6), (-10, -10, 52, 30), (-84, 190, 112, 2), (22, -18, 32, 74), (-92, 320, 104, -8), (-60, 40, 90, 96)): m.rock((s * (140 + q * .74 + d), y, z), q, 'cliff', 2., sq=(.9, .72, 1.25), root=60 if z < 70 else 0, n=20, jit=.2)
    for x, z, q in ((-96, 372, 104), (30, 392, 116), (128, 366, 96)): m.rock((x, -104 + r.uniform(-8, 8), z), q, 'cliff', 2., sq=(1.15, .72, .78), n=20, jit=.2)
    # boards over the seam between the face and the dug tunnel
    for k in range(6): y = -74 - k * 25; m.box(-138, y - 24, 236, 138, y, 242, 'tr_boards', .5)
    for s in (-1, 1):
        for k in range(5): m.box(min(s * 131, s * 137), -224, 8 + k * 46 - 20, max(s * 131, s * 137), -72, 50 + k * 46 - 20, 'tr_boards', .5)
    # ------------------------------------------------ the drift
    for i, s in enumerate((160, 262, 352)): timberset(m, s, lamp=(1, 0, -1)[i])
    q, d = smooth(352)                           # boarded up round the last set, where the straight drift meets the dug cavern
    with m.push(q[0], q[1], 0, math.degrees(math.atan2(-d[0], d[1])) + 180):
        for sx in (-1, 1):
            for k in range(5): m.box(min(sx * 98, sx * 205), -16 + r.uniform(-1, 1), -10 + k * 45, max(sx * 98, sx * 205), -9, 34 + k * 45, 'tr_boards', .5)
        for k in range(3): m.box(-205, -16, 215 + k * 40, 205, -9, 254 + k * 40, 'tr_boards', .5)
    S_room = L[3]; S_end = L[-1]
    rails(m, -250, S_end - 96)
    # cavern: big props holding the roof, heaps, carts, camp things
    cx, cy = ROOM[0], ROOM[1]
    for x, y in ((cx - 150, cy + 120), (cx + 165, cy - 120), (cx - 140, cy - 130)): m.beam((x, y, -20), (x + r.uniform(-8, 8), y + r.uniform(-8, 8), 330), 26, 26, 'tr_logs', .6, round_=8); m.beam((x - 50, y, 262), (x + 50, y, 262), 20, 20, 'tr_logs', .5, ends='tr_logend', round_=8); m.box(x - 20, y - 20, -20, x + 20, y + 20, 8, 'tr_graystone', .6)
    cart(m, cx + 118, cy + 20, 24); rubble(m, cx + 190, cy + 60, 0, 70, 14, 10, 30, 'px_rock05'); rubble(m, cx - 190, cy - 20, 0, 60, 12, 10, 34, 'cliff'); rubble(m, cx + 60, cy - 190, 0, 50, 8, 8, 24, 'px_rock05')
    m.prop('prop_crate', (cx - 120, cy + 60, 0), 20); m.prop('barrel', (cx - 165, cy + 78, 0)); m.prop('barrel', (cx - 150, cy + 118, 0), 60); m.prop('lantern', (cx - 118, cy + 62, 33)); m.light((cx - 118, cy + 62, 62), 230, '1 0.66 0.38', wait=1.4); m.dlight((cx - 110, cy + 58, 74), 380, '1 0.6 0.3')
    for a, q in ((2.3, 250), (-.35, 262)):       # teal crystals in the wall: a taste of what is below
        x, y = cx + q * math.cos(a), cy + q * math.sin(a)
        for k in range(5): b = a + math.pi + r.uniform(-1.1, 1.1); l = r.uniform(26, 60); v = np.array([math.cos(b) * .55, math.sin(b) * .55, 1]); m.beam((x, y, -8), np.array([x, y, 0]) + v * l, l * .2, l * .2, 'tr_crystal', .4, round_=6, taper=.12)
        m.dlight((x - 40 * math.cos(a), y - 40 * math.sin(a), 50), 200, '0.2 0.42 0.7')
    # ------------------------------------------------ the gate: heavy frame, open doors, dark behind
    p, d = at(S_end - 158); a = math.degrees(math.atan2(-d[0], d[1])) + 180
    with m.push(p[0], p[1], 0, a):               # local -y runs on into the hill
        for s in (-1, 1):
            m.box(min(s * 78, s * 290), -26, -24, max(s * 78, s * 290), 14, 420, 'tr_field', .9); post(m, s * 86, 10, 190, 26, 34)
            with m.push(s * 72, 20, 0, s * 72): m.box(min(0, -s * 70), -3, 3, max(0, -s * 70), 3, 172, 'tr_studded' if 0 else 'tr_boards', .5); [m.box(min(0, -s * 69), -4.5, z, max(0, -s * 69), 4.5, z + 8, 'tr_iron', .4) for z in (30, 136)]
        m.box(-78, -26, 190, 78, 14, 420, 'tr_field', .9); m.beam((-116, 12, 200), (116, 12, 200), 34, 30, 'tr_logs', .6, ends='tr_logend', round_=8)
        m.box(-26, 29, 206, 26, 32, 258, lambda n: ('tr_banskull', 'fit') if n[1] > .9 else 'tr_boards', .5)
        for s in (-1, 1): m.ent('misc_walltorch1', (s * 122, 18, 96), yaw=90); m.light((s * 118, 44, 124), 200, '1 0.52 0.24', wait=1.2); m.dlight((s * 116, 46, 122), 300, '1 0.5 0.2')
        m.box(-84, -128, -8, 84, -122, 230, 'black_mine', 1.); [m.box(min(s * 78, s * 84), -128, -8, max(s * 78, s * 84), -24, 230, 'black_mine', 1.) for s in (-1, 1)]; m.box(-84, -128, 190, 84, -24, 196, 'black_mine', 1.); m.box(-84, -128, -8, 84, -60, 1, 'black_mine', 1.)
        m.group('trigger_changelevel', map='mines', delay='0'); m.box(-78, -120, 4, 78, -44, 190, 'trigger', 1.)
    # ------------------------------------------------ the yard
    m.group(); cart(m, *(at(-150)[0]), 0); m.beam((-34, 262, 3), (34, 262, 3), 16, 30, 'tr_logs', .5, ends='tr_logend', round_=8, up=(0, 1, 0))
    for i in range(3): m.beam((168 + i * 21, 60, 8), (172 + i * 21, 190, 8), 19, 19, 'tr_logs', .5, ends='tr_logend', round_=8)
    for i in range(2): m.beam((179 + i * 21, 64, 25), (181 + i * 21, 188, 25), 19, 19, 'tr_logs', .5, ends='tr_logend', round_=8)
    m.prop('prop_crate', (-176, 74, 0), -14); m.prop('prop_crate', (-196, 116, 0), 38); m.prop('barrel', (-150, 118, 0)); rubble(m, -196, 208, 0, 46, 12, 9, 26, 'cliff'); rubble(m, 150, -8, 0, 30, 6, 7, 16, 'cliff')
    for x, y, l in ((-142, 236, 1), (150, 222, -1)):
        m.beam((x, y, -24), (x, y, 128), 9, 9, 'tr_boards', .4); m.beam((x, y, 118), (x + l * 30, y, 118), 6, 6, 'tr_boards', .4); m.beam((x, y, 96), (x + l * 20, y, 116), 4, 4, 'tr_boards', .4); m.prop('lanternceil', (x + l * 25, y, 115)); m.dlight((x + l * 25, y, 88), 330, '1 0.6 0.3')
    m.group('trigger_zone', zonename='Wilderness', music='2', pvp='2'); m.box(-420, -1000, -8, 420, 300, 440, 'trigger', 1.)
    bl.OT = tex + '/'; bl.NT = tex + '/'; b = build(m, out); print(m.nb, 'brushes', os.path.getsize(b))
if __name__ == '__main__': main(sys.argv[1], sys.argv[2])
