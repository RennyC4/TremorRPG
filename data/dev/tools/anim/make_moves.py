#!/usr/bin/env python3
"""More life for player_m and player_f (2026-12-29), on top of make_emotes.py:
- Relax (loop) and RelaxLook, RelaxStretch, RelaxWeapon, RelaxShift: standing about, weapon down, his and hers. Picked by Idle_Pick (cl_playerani.qc)
- BlockWalk, BlockWalkLeft, BlockWalkRight: the guard of BlockIdle carried along, quick low steps (135 units/s); the old walk dropped the shield
- SprintHop: the legs of a sprint attack, one short leap (Anim_LegsUpdate, cl_anim.qc)
Run: python3 make_moves.py <models dir>"""
from make_emotes import *
import make_emotes as E
W = lambda n, a, ph=0.: (lambda u: a * s2(PI2 * (n * u + ph)))
def relax(f):
    """standing easy: breath, a slow shift of the weight; f = her"""
    R = dict(hand=lambda u: np.array([.115 if not f else .10, -.468, .035 + W(1, .006)(u)]), pole=(.7, -.1, -1), palm=(-.95, 0, .3), wrist=5, dev=34, clav=lambda u: 1.6 * s2(PI2 * 2 * u))
    L = dict(hand=lambda u: np.array([.105, -.462, .055 + W(1, .008, .3)(u)]), pole=(.7, -.1, -1), palm=(-.9, 0, -.25), wrist=10, clav=lambda u: 1.6 * s2(PI2 * 2 * u))
    B = dict(x=lambda u: (.028 if f else .012) + W(1, .012)(u), tip=lambda u: (4.5 if f else 1.2) + W(1, 1.2)(u), side=lambda u: (-7 if f else -2) - W(1, 1.6)(u), roll=lambda u: (3 if f else 1) + W(1, 1., .2)(u), y=lambda u: -.004 + W(2, .0035)(u), bend=lambda u: (-2 if not f else -1) - W(2, 1.1)(u), turn=lambda u: W(1, 5, .1)(u), nod=lambda u: 1 + W(2, .8, .3)(u), yaw=-9 if not f else -6, twist=3)
    return R, L, B, dict(Lz=.05, Rz=-.05, Lx=.045 if not f else -.005, Rx=.045 if not f else .0)
def over(base, d):                                                      # change parts of the easy stance for a while: {name: {time: offset}}
    o = dict(base)
    for k, v in d.items():
        g = K(base.get(k, DOWN.get(k, 0))); q = k_(v); o[k] = (lambda g, q: lambda u: g(u) + q(u))(g, q)
    return o
def to(base, k, v):                                                     # {time: None (the stance's own) or a value}
    g = K(base.get(k, DOWN.get(k, 0))); r = {t: (g(t) if x is None else np.atleast_1d(np.array(x, float))) for t, x in v.items()}; return k_(r)
def T(f):
    R, L, B, F = relax(f); grip = ('grip', 'fist'); c = lambda sec, R=R, L=L, B=B, fing=grip, loop=False: (lambda: C(sec, R, L, B, fing, loop, F)); o = {'': c(7., loop=True)}
    o['Look'] = c(5.5, B=over(B, dict(turn={0: 0, .14: 38, .36: 42, .54: -36, .78: -40, 1: 0}, yaw={0: 0, .2: 7, .4: 7, .6: -7, .8: -7, 1: 0}, twist={0: 0, .2: 5, .4: 5, .6: -5, .8: -5, 1: 0}, nod={0: 0, .25: -3, .45: 2, .7: -4, 1: 0})))
    if f:   # arms up behind the head, back arched
        L2 = dict(L); L2['hand'] = to(L, 'hand', {0: None, .16: (.32, -.05, .22), .34: (.05, .40, -.05), .62: (.00, .44, -.08), .82: (.30, -.12, .16), 1: None}); L2['pole'] = to(L, 'pole', {0: None, .2: (1, -.4, 0), .34: (1, .3, .1), .62: (1, .3, .1), 1: None}); L2['palm'] = to(L, 'palm', {0: None, .34: (-.5, .8, .3), .62: (-.5, .8, .3), 1: None})
        R2 = dict(R); R2['hand'] = to(R, 'hand', {0: None, .34: (.26, -.41, -.06), .62: (.27, -.40, -.07), 1: None}); o['Stretch'] = c(4.6, R2, L2, over(B, dict(bend={0: 0, .34: -9, .62: -11, 1: 0}, side={0: 0, .34: 6, .5: 10, .62: 8, 1: 0}, nod={0: 0, .34: -12, .62: -10, 1: 0}, y={0: 0, .34: .012, .62: .014, 1: 0}, tip={0: 0, .34: -6, .62: -6, 1: 0})), ('open', 'fist'))
    else:   # rolls his shoulders and his neck
        v = {0: 0, .10: 13, .20: 2, .30: 14, .40: 1, .5: 0, 1: 0}; o['Stretch'] = c(4.8, over(R, dict(clav=v)), over(L, dict(clav=v)), over(B, dict(bend={0: 0, .1: 4, .2: -6, .3: 4, .4: -7, .52: 0, 1: 0}, roll={0: 0, .5: 0, .62: 20, .74: 0, .86: -20, 1: 0}, nod={0: 0, .5: 0, .56: 10, .68: 12, .74: 14, .86: 10, 1: 0})))
    up = dict(R); up['hand'] = to(R, 'hand', {0: None, .18: (.06, -.24, .28), .30: (-.05, -.12, .33), .70: (-.06, -.11, .33), .86: (.07, -.30, .22), 1: None}); up['pole'] = to(R, 'pole', {0: None, .3: (.8, -1, -.2), .7: (.8, -1, -.2), 1: None}); up['palm'] = to(R, 'palm', {0: None, .30: (-.5, .3, -.8), .5: (-.9, .3, -.3), .7: (-.5, .3, -.9), 1: None}); up['dev'] = to(R, 'dev', {0: None, .3: 0, .7: 0, 1: None}); up['wrist'] = to(R, 'wrist', {0: None, .3: 0, .5: 14, .7: -6, 1: None})
    o['Weapon'] = c(5., up, L, over(B, dict(nod={0: 0, .26: 15, .5: 11, .7: 15, 1: 0}, turn={0: 0, .26: -13, .5: -5, .7: -12, 1: 0}, bend={0: 0, .3: 3, .7: 3, 1: 0})))
    h = dict(L); h['hand'] = to(L, 'hand', {0: None, .14: (.20, -.36, .10), .24: (.035 if f else .06, -.335, .03), .78: (.035 if f else .06, -.335, .03), .88: (.18, -.38, .08), 1: None}); h['pole'] = to(L, 'pole', {0: None, .24: (1, -.1, -.45), .78: (1, -.1, -.45), 1: None}); h['palm'] = to(L, 'palm', {0: None, .24: (-1, -.1, 0), .78: (-1, -.1, 0), 1: None}); h['wrist'] = to(L, 'wrist', {0: None, .24: -24, .78: -24, 1: None})
    k = 1 if f else .5; o['Shift'] = c(6., R, h, over(B, dict(x={0: 0, .26: -.075 * k, .78: -.075 * k, 1: 0}, tip={0: 0, .26: -10 * k, .78: -10 * k, 1: 0}, side={0: 0, .26: 14 * k, .78: 14 * k, 1: 0}, roll={0: 0, .26: -7 * k, .5: 5 * k, .78: -6 * k, 1: 0}, turn={0: 0, .3: 14, .55: -10, .78: 6, 1: 0})), ('fist', 'fist'))
    return o
def guard(path):
    b = Body(path); i = b.id; b.base = [dict(n) for n in b.N]; b.anim('Idle', 0, b.base); b.anim('BlockIdle', .3, b.base); P = {}
    def walk(k, A): A = A @ glbkit.trs(b.base[k]); P[k] = A; [walk(c, A) for c in b.N[k].get('children', [])]
    for r in b.g.j['scenes'][0]['nodes']: walk(r, np.eye(4))
    h = i['Hips']; A = P[h][:3, :3]; A = A / np.linalg.norm(A, axis=0); tilt = A @ b.R0[h].T; hp = P[h][:3, 3]; leg = b.p0[i['LeftUpLeg']][1] - b.p0[i['LeftFoot']][1]; k = leg / .846; ank = b.p0[i['LeftFoot']][1]; LEG = {i[s + n] for s in ('Left', 'Right') for n in ('UpLeg', 'Leg', 'Foot', 'ToeBase')} | {h, '_hips'}
    legs = lambda o: {a: v for a, v in o.items() if a in LEG}; idle = dict(clav=np.eye(3), hand=V(.1, -.45, .05), pole=V(.4, 0, -1), palm=V(-1, 0, 0), wrist=0.)
    def step(p, duty, s, lift):                                         # one foot's way: on the ground from +s to -s, back through the air
        p %= 1.
        if p < duty: return s * (1 - 2 * p / duty), 0., 0.
        q = (p - duty) / (1 - duty); e = q * q * (3 - 2 * q); return s * (-1 + 2 * e), lift * np.sin(np.pi * q) ** .8, 26 * np.sin(np.pi * min(1, q * 1.5)) * (q < .67)
    raw = b.solve
    def clip(name, sec, fr, f, drop):
        b.solve = lambda q: legs(raw(q)); b.add(name, f, sec, fr, True); b.solve = raw
    y0 = min(hp[1] + .10 * k, ank + leg * .90 + .02)
    def fwd(u):
        o = {}; bob = .018 * k * np.cos(PI2 * 2 * (u + .08))
        for s, ph, wd, z in (('L', 0., .13, .06), ('R', .5, .15, -.10)): d, l, pt = step(u + ph, .46, .36, .12); o[s] = dict(idle, foot=V(wd * k, ank + l * k, (z + d) * k), knee=V(.28, .1, 1), fworld=True, flat=1., point=pt, turn=16. if s == 'L' else 34.)
        return dict(hips=V(hp[0] * .2, y0 + bob, hp[2] * .2), tilt=Y(4 * s2(PI2 * u)) @ tilt, spine=np.eye(3), neck=np.eye(3), **o)
    def side(sg):                                                       # sg +1 = to the left: that foot leads, the other closes up, they never cross
        def f(u):
            o = {}; bob = .026 * k * np.cos(PI2 * (u - .12))
            for s, ph in (('L', 0. if sg > 0 else -.32), ('R', 0. if sg < 0 else -.32)):
                d, l, pt = step(u + ph, .48, .20, .085); m = 1 if s == 'L' else -1; o[s] = dict(idle, foot=V((.215 + m * sg * d) * k, ank + l * k, (.09 if s == 'L' else -.12) * k), knee=V(.3, .1, 1), fworld=True, flat=1., point=pt * .6, turn=14. if s == 'L' else 36.)
            return dict(hips=V(hp[0] * .2 + sg * .02 * k * s2(PI2 * u), y0 - .01 * k + bob, hp[2] * .2), tilt=Z(-sg * 2.5) @ tilt, spine=np.eye(3), neck=np.eye(3), **o)
        return f
    clip('BlockWalk', .58, 28, fwd, 0); clip('BlockWalkLeft', .46, 24, side(1), 0); clip('BlockWalkRight', .46, 24, side(-1), 0)
    # the leap: push off with the right, the left knee comes up and reaches out, land on it, the right swings through (the server lifts the whole player as well, sv_player.qc)
    b.base = [dict(n) for n in b.N]; b.anim('Idle', 0, b.base); hip = b.p0[i['Hips']]
    def hop(u):
        y = k_({0: -.075, .12: -.105, .30: .02, .46: .035, .62: .0, .74: -.10, .86: -.115, 1: -.07})(u)[0] * k; lz, ly = k_({0: (.02, .02), .14: (.10, .16), .34: (.36, .30), .54: (.46, .13), .72: (.36, 0), .86: (.12, 0), 1: (-.16, .02)})(u); rz, ry = k_({0: (-.12, 0), .14: (-.30, 0), .30: (-.46, .05), .50: (-.52, .19), .70: (-.36, .27), .86: (-.02, .20), 1: (.26, .06)})(u); lp, rp = k_({0: (0, 0), .14: (0, 24), .30: (-10, 48), .54: (-16, 44), .72: (0, 36), .86: (0, 10), 1: (18, -8)})(u)
        f = lambda z, y_, p_: dict(idle, foot=V(.085 * k, ank + y_ * k, z * k), knee=V(.10, .15, 1), fworld=True, flat=1., point=p_, turn=8.)
        return dict(hips=V(0, hip[1] + y, 0), tilt=Y(-14) @ X(k_({0: 14, .3: 8, .5: 12, .75: 22, 1: 16})(u)[0]), spine=np.eye(3), neck=np.eye(3), L=f(lz, ly, lp), R=f(rz, ry, rp))
    b.add('SprintHop', hop, .56, 28, False); b.g.save(path)
if __name__ == '__main__':
    for n in ('player_m', 'player_f'):
        p = f'{sys.argv[1]}/{n}.glb'; E.make(p, None, T(n[-1] == 'f'), 'Relax'); guard(p); print(n, os.path.getsize(p) // 1024, 'KB')
