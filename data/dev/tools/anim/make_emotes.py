#!/usr/bin/env python3
"""The emotes (2026-12-29): EmoteWave, Bow, Cheer, Dance, Laugh, Salute, Clap, Cry, Point, Shrug, Thank, Flex for player_m and player_f. Hand keyed
like make_clips.py: an upright, relaxed body (not the fighting stance), empty hands; the engine fades in and out of them.
Run: python3 make_emotes.py <models dir> [player_m player_f]"""
import os, sys
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_clips import *
ARM = .5165; k_ = lambda d: keys(d, False); X = lambda a: rot((1, 0, 0), a); Y = lambda a: rot((0, 1, 0), a); Z = lambda a: rot((0, 0, 1), a)
DOWN = dict(hand=(.09, -.485, .05), pole=(.45, -.1, -1), palm=(-1, 0, .15), wrist=6, clav=0, dev=0)
s2 = np.sin; PI2 = 2 * np.pi
def K(d):                                                               # keyed or constant
    if callable(d): return d
    if isinstance(d, dict): return k_(d)
    return lambda u: np.atleast_1d(np.array(d, float))
def arm(**q): r = dict(DOWN); r.update(q); return {a: K(b) for a, b in r.items()}
def hold(a, b, i=.14, o=.84): return {0: a, i: b, o: b, 1: a}          # up, stay, down again
D_ = DOWN['hand']; DP = DOWN['pole']; DW = DOWN['palm']
def C(sec, R=None, L=None, body=None, fing=('open', 'open'), loop=False, feet=None):
    B = dict(yaw=0, lean=0, side=0, twist=0, bend=0, tip=0, turn=0, nod=0, roll=0, x=0, y=0, z=0); B.update(body or {}); return dict(sec=sec, R=arm(**(R or {})), L=arm(**(L or {})), B={a: K(b) for a, b in B.items()}, fing=fing, loop=loop, feet=feet)
osc = lambda f, a, i=.16, o=.86, ph=0, base=0.: (lambda u: np.array([base + a * s2(PI2 * f * u + ph) * np.clip(u / i, 0, 1) * np.clip((1 - u) / (1 - o), 0, 1)]))
def mix(d, f): g = k_(d); return lambda u: g(u) + f(u)
def wave():
    h = k_(hold(D_, (.21, .31, .15))); return C(2.6, dict(hand=lambda u: h(u) + np.array([.10, -.02, 0]) * osc(3.5, 1, .22, .82)(u), pole=hold(DP, (1, -.9, -.2)), palm=hold(DW, (-.1, 0, 1)), wrist=osc(3.5, 10, .22, .82, .6), clav=hold(0, 10)), body=dict(side=hold(0, -3), roll=hold(0, 5), nod=hold(0, -2), turn=hold(0, -4)))
def bow():
    t = {0: 0, .34: 1, .60: 1, 1: 0}; q = lambda a, b: {k: np.array(a, float) * (1 - w) + np.array(b, float) * w for k, w in t.items()}
    return C(2.9, dict(hand=q(D_, (-.10, -.20, .20)), pole=q(DP, (1, -.6, -.1)), palm=q(DW, (-.3, .3, -1))), dict(hand=q(D_, (.30, -.36, -.18)), pole=q(DP, (.6, .2, -1)), palm=q(DW, (0, -1, -.2))), dict(lean=q(0, 24), bend=q(0, 13), nod=q(0, 9), z=q(0, -.10), y=q(0, -.03)), feet=dict(Rz=q(0, -.16), Lz=q(0, .05)))
def cheer():
    hop = lambda u: np.maximum(0, s2(PI2 * 1.5 * (u - .16) / .68 * 2)) * ((u > .16) & (u < .84)); up = (.14, .47, .06); w = k_(hold(D_, up, .15, .86)); p = lambda u: w(u) + np.array([.02, .06, .02]) * np.array([hop(u)]) * 1. - np.array([0, .10, -.05]) * (1 - hop(u)) * float(.16 < u < .84)
    a = dict(hand=p, pole=hold(DP, (1, 0, .2)), palm=hold(DW, (-.6, 0, .8)), clav=hold(0, 18)); return C(2.7, a, a, dict(y=lambda u: np.array([.085 * hop(u) - .035 * (1 - hop(u)) * float(.12 < u < .88)]), nod=hold(0, -12), bend=hold(0, -4), twist=osc(1.5, 7)), ('fist', 'fist'), feet=dict(lift=lambda u: np.array([.075 * hop(u)])))
def dance():
    b = lambda n, ph=0: (lambda u: s2(PI2 * (n * u + ph)))                # 8 seconds, 16 beats: two halves with different arms
    half = lambda u: np.clip((s2(PI2 * (u - .02)) * 6 + .5), 0, 1); pump = lambda u, o: np.array([.10, .10 + .16 * abs(b(4, o)(u)), .26])
    def hd(o):
        roll = lambda u: np.array([-.02 + .05 * np.cos(PI2 * (8 * u + o)), -.10 + .10 * s2(PI2 * (8 * u + o)), .27]); high = lambda u: np.array([.22 + .06 * b(8, o)(u), .34 + .10 * b(4, o)(u), .10 + .05 * b(8, o)(u)]); return lambda u: roll(u) * (1 - half(u)) + high(u) * half(u)
    pole = lambda u: np.array([1, -.7, -.3]) * (1 - half(u)) + np.array([1, -.2, -.1]) * half(u); palm = lambda u: np.array([-1, .1, -.3]) * (1 - half(u)) + np.array([-.4, 0, 1]) * half(u)
    f = lambda o: dict(hand=hd(o), pole=pole, palm=palm, wrist=lambda u: np.array([14 * b(8, o)(u)]), clav=lambda u: np.array([6 + 6 * b(8, o)(u)])); v = lambda a, n, ph=0: (lambda u: np.array([a * b(n, ph)(u)]))
    return C(8., f(0), f(.5), dict(x=v(.055, 4), y=lambda u: np.array([-.045 - .03 * np.cos(PI2 * 8 * u) * 1.]), yaw=v(16, 4, .1), twist=v(-7, 4, .1), side=v(5, 4), tip=v(-4, 4), roll=v(6, 8, .1), turn=v(-7, 4), nod=v(5, 8, .2), bend=v(2, 8)), ('open', 'open'), True,
             dict(Llift=lambda u: np.array([.07 * max(0, b(4, 0)(u) - .45) / .55]), Rlift=lambda u: np.array([.07 * max(0, -b(4, 0)(u) - .45) / .55])))
def laugh():
    sh = osc(8, 1, .2, .86); a = lambda s: dict(hand=hold(D_, (-.10 + .02 * s, -.33, .17)), pole=hold(DP, (1, -.2, -.5)), palm=hold(DW, (-.2, 0, -1)), clav=lambda u: 5 + 5 * sh(u)); g = k_({0: 0, .2: -7, .45: 5, .62: 9, .85: -3, 1: 0}); return C(3.1, a(0), a(1), dict(bend=lambda u: g(u) + 1.3 * sh(u), nod=lambda u: k_({0: 0, .2: -16, .45: -2, .62: 6, .85: -8, 1: 0})(u) + 3 * sh(u), lean=lambda u: g(u) * .7, y=lambda u: -.012 + .010 * sh(u)))
def salute():
    return C(2.4, dict(hand={0: D_, .16: (-.045, .20, .115), .78: (-.045, .20, .115), .92: D_, 1: D_}, pole={0: DP, .16: (1, -.25, .1), .78: (1, -.25, .1), 1: DP}, palm={0: DW, .16: (.1, -.9, .5), .78: (.1, -.9, .5), 1: DW}, wrist=0, clav=hold(0, 8)), dict(hand=(.03, -.50, .01)), dict(bend=hold(0, -4), nod=hold(0, -2), y=hold(0, .012)), feet=dict(Rx=hold(0, -.05), Lx=hold(0, -.05)))
def clap():
    o = lambda u: (.5 + .5 * np.cos(PI2 * 9 * (u - .14) / .72)) if .14 < u < .86 else 1.; h = k_(hold(D_, (-.165, -.10, .33))); a = lambda s: dict(hand=lambda u: h(u) + np.array([.115 * o(u) * float(.05 < u < .95), .02 * s, 0]), pole=hold(DP, (.9, -1, -.2)), palm=hold(DW, (-1, .25 * s, 0)), wrist=0); return C(3., a(1), a(-1), dict(nod=osc(4.5, 3), bend=hold(0, 2), roll=osc(2.25, 3)))
def cry():
    sb = osc(7, 1, .22, .88); a = lambda s: dict(hand=hold(D_, (-.135 - .008 * s, .075, .215)), pole=hold(DP, (.7, -1, .25)), palm=hold(DW, (-.15, .1, -1)), wrist=hold(6, 4), clav=lambda u: k_(hold(0, 7))(u) + 4 * sb(u)); return C(4., a(1), a(-1), dict(bend=lambda u: k_(hold(0, 8))(u) + 1.1 * sb(u), lean=hold(0, 5), nod=lambda u: k_(hold(0, 13))(u) + 1.5 * sb(u), turn=osc(1.5, 6), y=lambda u: k_(hold(0, -.03))(u) + .006 * sb(u)))
def point():
    return C(2.4, dict(hand={0: D_, .12: (.02, -.10, .24), .24: (-.02, .055, .505), .78: (-.02, .05, .50), 1: D_}, pole=hold(DP, (.9, -.8, 0)), palm=hold(DW, (-.6, -1, 0)), wrist=0, clav=hold(0, 4)), body=dict(yaw=hold(0, 10), twist=hold(0, 4), lean=hold(0, 3), turn=hold(0, -9), z=hold(0, .03)), fing=('open', 'point'), feet=dict(Lz=hold(0, .10)))
def shrug():
    t = {0: 0, .28: 1, .62: 1, 1: 0}; q = lambda a, b: {k: np.array(a, float) * (1 - w) + np.array(b, float) * w for k, w in t.items()}; a = dict(hand=q(D_, (.20, -.24, .26)), pole=q(DP, (.1, -1, -.6)), palm=q(DW, (.25, 1, .15)), wrist=q(6, -14), clav=q(0, 24)); return C(2.3, a, a, dict(roll=q(0, 11), nod=q(0, 3), turn=q(0, 6), bend=q(0, -2)))
def thank():
    return C(2.8, dict(hand=hold(D_, (-.135, -.115, .165), .2, .8), pole=hold(DP, (1, -.7, -.1)), palm=hold(DW, (-.1, 0, -1)), wrist=0), body=dict(lean={0: 0, .2: 1, .46: 10, .64: 10, .85: 1, 1: 0}, bend={0: 0, .2: 0, .46: 6, .64: 6, .85: 0, 1: 0}, nod={0: 0, .2: -2, .46: 10, .64: 10, .85: -2, 1: 0}, z={0: 0, .46: -.04, .64: -.04, 1: 0}))
def flex():
    v = {0: D_, .15: (.30, .10, .10), .27: (.155, .215, .055), .46: (.155, .205, .06), .54: (.10, -.28, .26), .64: (-.10, -.30, .22), .84: (-.10, -.31, .22), 1: D_}; a = dict(hand=v, pole={0: DP, .15: (1, 0, .1), .46: (1, 0, .1), .64: (1, .15, -.1), .84: (1, .15, -.1), 1: DP}, palm={0: DW, .15: (-1, 0, 0), .46: (-1, 0, -.1), .64: (0, -.4, -1), .84: (0, -.4, -1), 1: DW}, wrist={0: 6, .27: 26, .46: 26, .64: 20, .84: 20, 1: 6}, clav={0: 0, .27: 14, .46: 14, .64: 8, .84: 8, 1: 0})
    return C(3.6, a, a, dict(twist={0: 0, .27: 12, .46: -12, .64: 0, 1: 0}, turn={0: 0, .27: 14, .46: -14, .64: 0, 1: 0}, bend={0: 0, .27: -5, .46: -4, .64: 9, .84: 9, 1: 0}, nod={0: 0, .64: -3, 1: 0}, y={0: 0, .64: -.05, .84: -.05, 1: 0}), ('fist', 'fist'), feet=dict(Lx=hold(0, .05), Rx=hold(0, .05)))
ALL = dict(Wave=wave, Bow=bow, Cheer=cheer, Dance=dance, Laugh=laugh, Salute=salute, Clap=clap, Cry=cry, Point=point, Shrug=shrug, Thank=thank, Flex=flex)
def prune(g):
    """throw away the data of clips that were replaced"""
    j = g.j; ref = []                                                       # (holder, key) of every accessor index
    for m in j['meshes']:
        for p in m['primitives']:
            ref += [(p['attributes'], k) for k in p['attributes']] + ([(p, 'indices')] if 'indices' in p else []) + [(t, k) for t in p.get('targets', []) for k in t]
    ref += [(s, 'inverseBindMatrices') for s in j.get('skins', []) if 'inverseBindMatrices' in s] + [(q, k) for a in j['animations'] for q in a['samplers'] for k in ('input', 'output')]
    use = sorted({h[k] for h, k in ref}); new = {o: n for n, o in enumerate(use)}
    for h, k in ref: h[k] = new[h[k]]
    j['accessors'] = [j['accessors'][o] for o in use]
def make(path, out=None, table=None, prefix='Emote'):
    table = table or ALL
    b = Body(path); i = b.id; fist = [dict(n) for n in b.base]; b.anim('Slash', 0, fist); size = (np.linalg.norm(b.p0[i['RightForeArm']] - b.p0[i['RightArm']]) + np.linalg.norm(b.p0[i['RightHand']] - b.p0[i['RightForeArm']])) / ARM
    dig = lambda s: [k for n, k in i.items() if n.startswith(s + 'Hand') and n != s + 'Hand']; flat = {k: quat(b.R0[b.par[k]].T @ b.R0[k]) for s in ('Left', 'Right') for k in dig(s)}; base = b.base
    def straight(hp, T_, s, foot):                                          # hip height at which this leg is all but straight
        r = T_ @ (b.p0[i[s + 'UpLeg']] - b.p0[i['Hips']]); r = r + V(hp[0], 0, hp[2]); f = foot * (V(1, 1, 1) if s == 'Left' else V(-1, 1, 1)); ln = lambda a, c: np.linalg.norm(b.p0[i[s + a]] - b.p0[i[s + c]])
        L = (ln('UpLeg', 'Leg') + ln('Leg', 'Foot')) * .9980; return f[1] - r[1] + np.sqrt(L * L - (f[0] - r[0]) ** 2 - (f[2] - r[2]) ** 2)
    hip = b.p0[i['Hips']] + V(0, -.018, 0); ank = b.p0[i['LeftFoot']]; w0 = max(.085, min(.12, abs(ank[0])))
    for name, f in table.items():
        c = f(); b.base = [dict(n) for n in base]
        for s, m in zip(('Left', 'Right'), c['fing']):
            for k in dig(s):
                open_ = m == 'open' or (m == 'point' and 'Index' in b.N[k]['name']); q = np.array(fist[k].get('rotation', [0, 0, 0, 1]), float); r = flat[k] if flat[k] @ q >= 0 else -flat[k]; b.base[k]['rotation'] = unit(r * .82 + q * .18) if open_ else unit(r * .58 + q * .42) if m == 'easy' else q
        F = {a: K(v) for a, v in (c['feet'] or {}).items()}; g = lambda D, n, u: (lambda v: v if len(v) > 1 else float(v[0]))(np.atleast_1d(D[n](u)))
        def pose(u):
            B = {a: g(c['B'], a, u) for a in c['B']}; ft = lambda n: g(F, n, u) if n in F else 0.; o = {}
            for s in 'LR':
                a = c[s]; lift = ft('lift') + ft(s + 'lift'); o[s] = dict(clav=Z(g(a, 'clav', u)), hand=np.array(g(a, 'hand', u)) * size, pole=np.array(g(a, 'pole', u)), palm=np.array(g(a, 'palm', u)), wrist=g(a, 'wrist', u), dev=g(a, 'dev', u), foot=V(w0 + ft(s + 'x'), ank[1] + lift, ank[2] + ft(s + 'z')), knee=V(.12, .1, 1), fworld=True, flat=1., point=min(35, lift * 420), turn=12.)
            hp = hip + V(B['x'], B['y'], B['z']) * size; T_ = Y(B['yaw']) @ X(B['lean']) @ Z(B['tip'])
            if ft('stand'):                                                 # the hips as high as the legs carry them: the one with the weight straight, the other easy
                hp[1] = min(straight(hp, T_, s, o[s[0]]['foot']) for s in ('Left', 'Right')) + B['y'] * size
            return dict(hips=hp, tilt=T_, spine=Y(B['twist']) @ X(B['bend']) @ Z(B['side'] * .5), neck=Y((B['turn'] - B['yaw'] * .6 - B['twist']) * .5) @ X(B['nod'] * .5) @ Z(B['roll'] * .5), **o)
        b.add(prefix + name, pose, c['sec'], max(24, int(c['sec'] * 16)), c['loop'])
        a = b.g.j['animations'][-1]; keep = []                                  # what never moves and is the model's own rest value needs no channel
        for q in a['channels']:
            n, w = q['target']['node'], q['target']['path']; own = b.N[n].get(w, [1, 1, 1] if w == 'scale' else [0, 0, 0] if w == 'translation' else [0, 0, 0, 1]); now = b.base[n].get(w, own)
            if w != 'rotation' and n != i['Hips'] and np.allclose(own, now, atol=1e-4): continue
            keep.append(q)
        a['channels'] = keep; u = {q['sampler'] for q in keep}; m = {s: k for k, s in enumerate(sorted(u))}; a['samplers'] = [a['samplers'][s] for s in sorted(u)]
        for q in keep: q['sampler'] = m[q['sampler']]
    prune(b.g); b.g.save(out or path)
if __name__ == '__main__':
    for n in sys.argv[2:] or ('player_m', 'player_f'): make(f'{sys.argv[1]}/{n}.glb'); print(n, os.path.getsize(f'{sys.argv[1]}/{n}.glb') // 1024, 'KB')
