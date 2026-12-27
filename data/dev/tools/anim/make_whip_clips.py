#!/usr/bin/env python3
"""The whip's own two swings (2026-12-27): Whip (over the shoulder) and WhipSide (backhand to forehand, flat), 72 frames each; before that
whips borrowed the sword's Slash (46). The lash itself is drawn by cl_whip.qc and is straight at 0.42 of the clip, so is the arm.
Same length as Slash, so speed and the moment of the hit stay. The fighting stance of the model is frame 0 and the last frame.
Run: python3 make_whip_clips.py <models dir> [name ...]      default: everybody who carries a whip"""
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_clips import *
WHO = 'player_m player_f bandit_m bandit_leader_m marauder_m skeleton_sister_m skeleton_forge_m'.split()
ARM = .5165                                                                # player_m, shoulder to wrist: the hand positions are for that
NLERP = lambda a, b, w: unit(a * (1 - w) + (b if a @ b >= 0 else -b) * w)
k_ = lambda d: keys(d, False)

#            stance               arm falls back        behind the head        over the top           straight: crack       pulled back            low across             stance
over = dict(
    yaw=k_({0: -32, .10: -44, .22: -60, .33: -34, .42: -2, .52: 8, .70: -8, .88: -28, 1: -32}),
    twist=k_({0: 0, .10: -4, .22: -10, .33: -2, .42: 7, .52: 10, .70: 4, 1: 0}),
    lean=k_({0: 1, .12: -2, .23: -7, .33: 1, .42: 7, .54: 8, .72: 5, 1: 1}),
    side=k_({0: 0, .22: 4, .42: -3, .60: -3, 1: 0}),
    drop=k_({0: 0, .20: .035, .42: -.035, .56: -.055, .78: -.02, 1: 0}),
    push=k_({0: 0, .20: -.09, .42: .10, .58: .12, .80: .04, 1: 0}),
    hand=k_({0: (.10, -.27, .10), .08: (.22, -.26, -.10), .16: (.30, .06, -.26), .23: (.20, .33, -.24), .29: (.12, .46, -.02), .35: (.06, .40, .30), .42: (.02, .10, .505), .48: (.03, -.02, .46), .58: (-.05, -.24, .40), .72: (-.08, -.32, .30), .88: (.06, -.29, .18), 1: (.10, -.27, .10)}),
    pole=k_({0: (.6, -.5, -.7), .16: (1, -.3, -.3), .23: (1, .2, .3), .33: (.9, .1, .4), .42: (.7, -.7, .1), .6: (.7, -.6, -.4), 1: (.6, -.5, -.7)}),
    palm=k_({0: (-1, 0, .1), .16: (-.4, .2, .9), .23: (-.5, .3, .8), .33: (-.7, -.4, .5), .42: (-.7, -.7, 0), .6: (-.8, -.5, -.3), 1: (-1, 0, .1)}),
    wrist=k_({0: 4, .14: -14, .24: -34, .33: -22, .40: 14, .46: 30, .60: 12, 1: 4}),
    clav=k_({0: 0, .22: 14, .33: 16, .42: 6, .60: -2, 1: 0}),
    off=k_({0: (.17, -.20, .22), .14: (.16, -.10, .36), .24: (.12, .02, .44), .34: (.20, -.12, .28), .44: (.32, -.28, -.08), .58: (.30, -.30, -.14), .80: (.22, -.24, .08), 1: (.17, -.20, .22)}))
flat = dict(
    yaw=k_({0: -32, .10: -48, .22: -70, .33: -40, .42: 4, .54: 26, .72: 8, .88: -24, 1: -32}),
    twist=k_({0: 0, .10: -5, .22: -13, .33: -3, .42: 9, .54: 14, .72: 6, 1: 0}),
    lean=k_({0: 1, .20: 1, .33: 3, .42: 5, .56: 6, .76: 4, 1: 1}),
    side=k_({0: 0, .22: -5, .42: 3, .60: 5, 1: 0}),
    drop=k_({0: 0, .20: -.05, .42: -.06, .56: -.05, .80: -.02, 1: 0}),
    push=k_({0: 0, .20: -.08, .42: .08, .58: .10, .80: .04, 1: 0}),
    hand=k_({0: (.10, -.27, .10), .08: (.30, -.18, -.04), .16: (.44, -.02, -.20), .23: (.44, .06, -.24), .30: (.49, .06, .02), .36: (.38, .04, .34), .42: (.10, .02, .505), .49: (-.14, -.02, .47), .58: (-.28, -.08, .36), .72: (-.22, -.22, .30), .88: (.02, -.28, .18), 1: (.10, -.27, .10)}),
    pole=k_({0: (.6, -.5, -.7), .20: (.4, -1, -.3), .36: (.7, -1, 0), .5: (.8, -.8, .1), .7: (.8, -.6, -.2), 1: (.6, -.5, -.7)}),
    palm=k_({0: (-1, 0, .1), .16: (-.1, .5, 1), .24: (0, .4, 1), .36: (-.6, .5, .5), .44: (-1, .2, .2), .58: (-.6, -.6, -.6), .75: (-.8, -.3, -.3), 1: (-1, 0, .1)}),
    wrist=k_({0: 4, .16: -20, .26: -36, .35: -20, .42: 16, .50: 30, .64: 12, 1: 4}),
    clav=k_({0: 0, .22: 8, .42: 6, .60: 0, 1: 0}),
    off=k_({0: (.17, -.20, .22), .14: (.10, -.12, .34), .24: (.04, -.06, .40), .34: (.24, -.16, .24), .44: (.38, -.18, -.10), .58: (.36, -.20, -.20), .80: (.24, -.22, .04), 1: (.17, -.20, .22)}))

def world(b, nodes):
    P = {}
    def walk(i, A):
        A = A @ glbkit.trs(nodes[i]); P[i] = A; [walk(c, A) for c in b.N[i].get('children', [])]
    for r in b.g.j['scenes'][0]['nodes']: walk(r, np.eye(4))
    return P

def make_whip(path, out=None):
    b = Body(path); stance = [dict(n) for n in b.base]; b.anim('Slash', 0, stance); b.base = stance       # fingers closed round a handle, too
    W = world(b, stance); i = b.id; p = lambda n: W[i[n]][:3, 3]; hips0 = p('Hips'); ft = {'L': p('LeftFoot'), 'R': p('RightFoot') * [-1, 1, 1]}
    arm = np.linalg.norm(b.p0[i['RightForeArm']] - b.p0[i['RightArm']]) + np.linalg.norm(b.p0[i['RightHand']] - b.p0[i['RightForeArm']]); size = arm / ARM
    for name, C in (('Whip', over), ('WhipSide', flat)):
        g = lambda n, u: C[n](u) if len(C[n](u)) > 1 else C[n](u)[0]
        def pose(u):
            step = keys({0: 0, .18: -.02, .36: .10, .42: .13, .62: .13, .84: .03, 1: 0}, False)(u)[0]; lift = keys({0: 0, .20: 0, .28: .05, .38: .01, .42: 0, .66: 0, .76: .035, .88: 0, 1: 0}, False)(u)[0]
            leg = lambda s, dz, dy, turn, heel: dict(foot=ft[s] + [0, dy, dz], knee=V(.35, .1, 1), fworld=True, flat=1., point=heel, turn=turn)
            heel = keys({0: 0, .24: 0, .42: 26, .60: 28, .86: 4, 1: 0}, False)(u)[0]                        # the back foot rolls onto its toes
            R = dict(clav=Z(g('clav', u)), hand=g('hand', u) * size, pole=g('pole', u), palm=g('palm', u), wrist=g('wrist', u), **leg('R', 0, heel * .0016, 40., heel))
            L = dict(clav=Z(0.), hand=g('off', u) * size, pole=V(.8, -.7, -.4), palm=V(-.8, -.5, .2), wrist=6., **leg('L', step, lift, 14., 0.))
            return dict(hips=hips0 + [0, g('drop', u) * size, g('push', u) * size], tilt=Y(g('yaw', u)) @ X(g('lean', u) * .6), spine=Y(g('twist', u)) @ X(g('lean', u) * .5) @ Z(g('side', u) * .5), neck=Y(-(g('yaw', u) + 3 * g('twist', u)) * .5) @ X(-g('lean', u) * .5), L=L, R=R)
        raw = b.solve; t0 = [None]
        def solve(P):                                                       # out of the stance and back into it
            o = raw(P); u = t0[0]; w = min(np.clip(u / .10, 0, 1), np.clip((1 - u) / .16, 0, 1)); w = w * w * (3 - 2 * w)
            for k in list(o):
                if k == '_hips': o[k] = np.r_[stance[i['Hips']]['translation'], 1] * (1 - w) + o[k] * w
                else: o[k] = NLERP(np.array(stance[k].get('rotation', [0, 0, 0, 1]), float), o[k], w)
            return o
        b.solve = solve
        def timed(u): t0[0] = u; return pose(u)
        b.add(name, timed, 1.5, 72, False); b.solve = raw
    b.g.save(out or path)

if __name__ == '__main__':
    for n in sys.argv[2:] or WHO:
        make_whip(f'{sys.argv[1]}/{n}.glb'); print(n, 'done', os.path.getsize(f'{sys.argv[1]}/{n}.glb') // 1024, 'KB')
