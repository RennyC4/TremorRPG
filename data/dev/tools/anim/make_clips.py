#!/usr/bin/env python3
"""Hand keyed clips for the player bodies: SwimIdle (treading water), Swim (breaststroke), ClimbUp (over a ledge).
Adds them at the end of player_m.glb and player_f.glb (clips are looked up by name), or replaces them if they're there.
Armor needs nothing: every piece takes its bones from the body (Armor_Pose, cl_anim.qc).
Run: python3 make_clips.py <models dir>       (needs numpy, scipy, Pillow)

Poses are given for the left side in the space of an upright body: x = out to the left, y = up, z = to the front, metres.
Hands and feet are placed with two-bone IK, then the whole body is tilted about the hips. The right side is the mirror image."""
import os, sys
import numpy as np
from scipy.interpolate import PchipInterpolator, CubicSpline
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'monsters'))
import glbkit

V = lambda *a: np.array(a, float)
unit = lambda v: v / (np.linalg.norm(v) + 1e-12)
MIRROR = np.diag([-1., 1, 1])

def rot(axis, deg):
    a, (x, y, z) = np.radians(deg), unit(V(*axis))
    K = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) + np.sin(a) * K + (1 - np.cos(a)) * K @ K

def frame(d, h):
    """Columns: along the bone, hinge axis, the rest."""
    d = unit(d); h = unit(h - d * (h @ d))
    return np.stack([d, h, np.cross(d, h)], 1)

def quat(R):
    U, _, Vt = np.linalg.svd(R); R = U @ Vt
    K = np.array([[R[0,0]-R[1,1]-R[2,2], 0, 0, 0], [R[0,1]+R[1,0], R[1,1]-R[0,0]-R[2,2], 0, 0],
                  [R[0,2]+R[2,0], R[1,2]+R[2,1], R[2,2]-R[0,0]-R[1,1], 0],
                  [R[2,1]-R[1,2], R[0,2]-R[2,0], R[1,0]-R[0,1], R[0,0]+R[1,1]+R[2,2]]]) / 3
    w, v = np.linalg.eigh(K)
    return v[:, 3]

def keys(rows, loop=True):
    """{time: value} -> smooth function of time; closed when loop."""
    t = np.array(sorted(rows), float); y = np.array([np.atleast_1d(np.array(rows[k], float)) for k in sorted(rows)])
    if not loop:
        f = PchipInterpolator(t, y); return lambda u: f(np.clip(u, t[0], t[-1]))
    T = np.concatenate([t - 1, t, t + 1]); f = PchipInterpolator(T, np.concatenate([y] * 3))
    return lambda u: f(u % 1.0)

class Body:
    def __init__(s, path):
        s.g = g = glbkit.Glb(path); j = g.j; s.N = N = j['nodes']
        s.id = {n.get('name', '').split(':')[-1]: i for i, n in enumerate(N)}
        s.par = {c: p for p, n in enumerate(N) for c in n.get('children', [])}
        sk = j['skins'][0]; I = g.get(sk['inverseBindMatrices']).astype(float).reshape(-1, 4, 4).transpose(0, 2, 1)
        s.bind = {k: np.linalg.inv(I[q]) for q, k in enumerate(sk['joints'])}
        s.joints = sk['joints']
        s.R0 = {k: np.stack([unit(m[:3, c]) for c in range(3)], 1) for k, m in s.bind.items()}
        s.p0 = {k: m[:3, 3] for k, m in s.bind.items()}
        # everything a clip doesn't move (fingers, bone lengths) stays as at the start of Idle
        s.base = [dict(n) for n in N]
        s.anim('Idle', 0, s.base)
        order = []
        def walk(i):
            order.append(i); [walk(c) for c in N[i].get('children', [])]
        for r in j['scenes'][0]['nodes']: walk(r)
        s.order = order
    def anim(s, name, t, nodes):
        a = next(x for x in s.g.j['animations'] if x['name'] == name)
        for c in a['channels']:
            sa = a['samplers'][c['sampler']]; T = s.g.get(sa['input'])[:, 0]; O = s.g.get(sa['output'])
            nodes[c['target']['node']][c['target']['path']] = O[min(np.searchsorted(T, T[0] + t), len(T) - 1)].astype(float)

    def solve(s, P):
        """P: hips (pos), tilt (3x3), spine / neck (3x3 for the whole chain), then per side 'L','R': clav, hand, pole, palm,
        wrist, foot, knee, point, turn. Returns {node: local quaternion}, hips translation."""
        i, W, pos, out = s.id, {}, {}, {}
        nodes = s.base
        parentW = {}
        # world matrix of whatever sits above the hips
        up, chain = s.par.get(i['Hips']), []
        while up is not None: chain.append(up); up = s.par.get(up)
        A = np.eye(4)
        for k in reversed(chain): A = A @ glbkit.trs(nodes[k])
        sc = np.linalg.norm(A[:3, 0]); AR = A[:3, :3] / sc
        D = {}                                       # rotation of each bone away from the bind pose, model space
        S = {}                                       # scale carried down
        def place(name, d):
            k = i[name]; p = s.par[k]
            if name == 'Hips':
                pos[k] = P['hips']; PR = AR; S[k] = sc
                out['_hips'] = np.linalg.inv(A) @ np.r_[P['hips'], 1]
            else:
                q = nodes[k]; T = np.array(q.get('translation', [0, 0, 0]), float)
                pos[k] = pos[p] + W[p] @ T * S[p]; PR = W[p]; S[k] = S[p]
            S[k] = S[k] * np.mean(nodes[k].get('scale', [1, 1, 1]))
            D[k] = d; W[k] = d @ s.R0[k]; out[k] = quat(PR.T @ W[k])
        T = P['tilt']; place('Hips', T)
        cur = T
        for n in ('Spine', 'Spine1', 'Spine2'):
            cur = cur @ P['spine']; place(n, cur)
        chest = cur
        for n in ('Neck', 'Head'):
            cur = cur @ P['neck']; place(n, cur)
        for side, M in (('Left', np.eye(3)), ('Right', MIRROR)):
            q = P[side[0]]
            place(side + 'Shoulder', chest @ (M @ q['clav'] @ M))
            sh = chest
            place(side + 'Arm', chest)
            a, f, h = (i[side + x] for x in ('Arm', 'ForeArm', 'Hand'))
            root = pos[a]; L1 = np.linalg.norm(s.p0[f] - s.p0[a]); L2 = np.linalg.norm(s.p0[h] - s.p0[f])
            tgt = root + (T @ M @ q['hand'] if not q.get('world') else M @ q['hand'] - root)
            pole = (T @ M @ q['pole']) if not q.get('world') else M @ q['pole']
            el, tgt = ik(root, tgt, pole, L1, L2)
            hr = V(0, -1, 0) * (1 if side == 'Left' else -1)               # the elbow folds forward in the T-pose
            hinge = np.cross(el - root, tgt - el); hinge = hinge if np.linalg.norm(hinge) > 1e-6 else np.cross(pole, tgt - root)
            d0 = s.p0[f] - s.p0[a]; e0 = s.p0[h] - s.p0[f]
            Du = frame(el - root, hinge) @ frame(d0, hr).T
            Df = frame(tgt - el, hinge) @ frame(e0, hr).T
            # palm: turn the forearm part of the way, the wrist the rest
            pn = (T @ M @ q['palm']) if not q.get('world') else M @ q['palm']
            ax = unit(tgt - el); now = Df @ V(0, -1, 0); want = pn - ax * (pn @ ax); now = now - ax * (now @ ax)
            tw = np.degrees(np.arctan2(np.cross(now, want) @ ax, now @ want)); tw = np.clip(tw, -110, 110)
            place(side + 'Arm', Du); place(side + 'ForeArm', rot(ax, tw * .5) @ Df)
            Dh = rot(ax, tw) @ Df
            bend = np.cross(ax, unit(want))                               # + = the palm folds toward the forearm
            place(side + 'Hand', rot(want, q.get('dev', 0.) * (1 if side == 'Left' else -1)) @ rot(bend, q['wrist']) @ Dh)   # dev: toward the little finger, a blade's tip goes down
            # leg
            u, l, ft, to = (i[side + x] for x in ('UpLeg', 'Leg', 'Foot', 'ToeBase'))
            place(side + 'UpLeg', T); root = pos[u]
            L1 = np.linalg.norm(s.p0[l] - s.p0[u]); L2 = np.linalg.norm(s.p0[ft] - s.p0[l])
            k_ = (L1 + L2) / .846                                          # authored for the male's leg length
            tgt = root + (T @ M @ (q['foot'] * k_) if not q.get('fworld') else M @ q['foot'] - root)
            kn = (T @ M @ q['knee']) if not q.get('fworld') else M @ q['knee']
            el, tgt = ik(root, tgt, kn, L1, L2)
            hinge = -np.cross(kn - (kn @ unit(tgt - root)) * unit(tgt - root), tgt - root)
            hinge = hinge if hinge @ (T @ V(1, 0, 0)) > 0 else -hinge
            h0 = V(1, 0, 0)
            place(side + 'UpLeg', frame(el - root, hinge) @ frame(s.p0[l] - s.p0[u], h0).T)
            Ds = frame(tgt - el, hinge) @ frame(s.p0[ft] - s.p0[l], h0).T
            place(side + 'Leg', Ds)
            turn = rot((0, 1, 0), q['turn'] * (1 if side == 'Left' else -1))
            if q.get('flat') is not None:                                  # sole on the ground: world orientation
                Dfoot = Ds + (turn - Ds) * q['flat']; U_, _, Vt = np.linalg.svd(Dfoot); Dfoot = U_ @ Vt @ rot((1, 0, 0), q['point'])
            else:
                Dfoot = Ds @ turn @ rot((1, 0, 0), q['point'])
            place(side + 'Foot', Dfoot); place(side + 'ToeBase', Dfoot @ rot((1, 0, 0), q['point'] * .25))
        return out

    def add(s, name, pose, length, frames, loop):
        j = s.g.j; j['animations'] = [a for a in j['animations'] if a['name'] != name]
        # one more frame than the loop needs: the last is the first again, the others start at 1/30 as well
        t = np.arange(frames + 1) / frames
        T = (1 / 30 + t * length).astype(np.float32)
        P = [s.solve(pose(u if not loop else u % 1.0)) for u in t]
        inp = s.g.add(T[:, None], 'SCALAR', None); a = j['accessors'][inp]; a['min'], a['max'] = [float(T[0])], [float(T[-1])]
        A = {'name': name, 'channels': [], 'samplers': []}
        def ch(node, path, arr, kind):
            A['samplers'].append({'input': inp, 'output': s.g.add(np.asarray(arr, np.float32), kind, None), 'interpolation': 'LINEAR'})
            A['channels'].append({'sampler': len(A['samplers']) - 1, 'target': {'node': node, 'path': path}})
        for k in s.joints:
            b = s.base[k]
            if k in P[0]:
                q = np.array([p[k] for p in P])
                for m in range(1, len(q)):
                    if q[m] @ q[m - 1] < 0: q[m] = -q[m]
            else: q = np.repeat(np.array(b.get('rotation', [0, 0, 0, 1]), float)[None], len(P), 0)
            tr = [p['_hips'][:3] for p in P] if k == s.id['Hips'] else np.repeat(np.array(b.get('translation', [0, 0, 0]), float)[None], len(P), 0)
            ch(k, 'translation', tr, 'VEC3'); ch(k, 'rotation', q, 'VEC4')
            ch(k, 'scale', np.repeat(np.array(b.get('scale', [1, 1, 1]), float)[None], len(P), 0), 'VEC3')
        for k in range(len(s.N)):                                       # the armature node, where the other clips have it
            if k not in s.joints and s.N[k].get('children') and any('Hips' == s.N[c].get('name', '').split(':')[-1] for c in s.N[k]['children']):
                pass
        j['animations'].append(A)

def ik(a, t, pole, l1, l2):
    d = t - a; r = np.linalg.norm(d); d = unit(d); m = np.clip(r, abs(l1 - l2) + .03, (l1 + l2) * .9985)
    x = (l1 * l1 - l2 * l2 + m * m) / (2 * m); y = np.sqrt(max(l1 * l1 - x * x, 0))
    p = unit(pole - d * (pole @ d))
    return a + d * x + p * y, a + d * m

X = lambda d: rot((1, 0, 0), d)
Y = lambda d: rot((0, 1, 0), d)
Z = lambda d: rot((0, 0, 1), d)

# ---------------------------------------------------------------- Swim: breaststroke, one stroke per loop
#            glide                  catch                 pull                  under the chin         reaching out
_hand = keys({.00: (-.15, .44, .04), .12: (-.13, .45, .05), .24: (.13, .40, .08), .38: (.27, .10, .20), .50: (.07, -.13, .30), .57: (-.10, -.06, .31), .70: (-.16, .24, .20), .82: (-.16, .41, .08)})
_pole = keys({.00: (1, .1, -.3), .24: (1, .3, -.35), .38: (1, .2, -.5), .52: (1, -.5, -.3), .70: (1, -.3, -.2), .82: (1, 0, -.3)})
_palm = keys({.00: (.25, 0, 1), .14: (.6, -.1, .8), .26: (.7, -.6, .5), .40: (-.2, -1, .3), .52: (-1, -.2, .2), .66: (-.5, .1, .9), .82: (.1, 0, 1)})
_clav = keys({.00: 24, .24: 20, .40: 6, .54: 2, .70: 14, .84: 24})
_foot = keys({.00: (.00, -.835, -.03), .30: (.00, -.835, -.05), .46: (.03, -.72, -.14), .58: (.09, -.47, -.27), .64: (.16, -.44, -.25), .71: (.33, -.58, -.13), .79: (.28, -.76, -.04), .88: (.05, -.835, .00)})
_knee = keys({.00: (.1, 0, 1), .46: (.35, 0, 1), .60: (.75, 0, 1), .72: (.6, 0, 1), .88: (.15, 0, 1)})
_point = keys({.00: 52, .40: 48, .56: 10, .64: -16, .73: -4, .82: 40, .90: 54})
_turn = keys({.00: 0, .46: 5, .62: 42, .72: 34, .84: 4})
_tilt = keys({.00: 81, .20: 80, .38: 70, .52: 60, .62: 64, .76: 78, .88: 82})
_arch = keys({.00: -4, .38: -7, .52: -9, .66: -4, .80: -1})
_neck = keys({.00: -17, .30: -19, .50: -20, .66: -17, .82: -14})
_bob = keys({.00: 0., .38: .015, .52: .045, .70: .010, .85: -.010})
_surge = keys({.00: .03, .30: .00, .52: -.03, .70: -.02, .86: .04})

def swim(hipy):
    def f(u):
        s = dict(clav=Z(_clav(u)[0]), hand=_hand(u), pole=_pole(u), palm=_palm(u), wrist=6., foot=_foot(u), knee=_knee(u), point=_point(u)[0], turn=_turn(u)[0])
        return dict(hips=V(0, hipy + _bob(u)[0], -.10 + _surge(u)[0]), tilt=X(_tilt(u)[0]), spine=X(_arch(u)[0]), neck=X(_neck(u)[0]), L=s, R=s)
    return f

# ---------------------------------------------------------------- SwimIdle: treading water, sculling hands and an easy bicycle kick
def tread(hipy):
    def f(u):
        w = 2 * np.pi * u
        def arm(p):
            c, n = np.cos(w * 2 + p), np.sin(w * 2 + p)                    # two sculls a loop, a flat figure of eight
            return dict(clav=Z(2.), hand=V(.17 + .12 * c, -.27 + .025 * np.sin(2 * (w * 2 + p)), .30 - .05 * c), pole=V(1, -.55, -.7),
                        palm=V(-.38 * n, -1, .10), wrist=-8 + 8 * n)
        def leg(p):
            c, n = np.cos(w + p), np.sin(w + p)
            return dict(foot=V(.07 + .04 * n, -.655 + .085 * n, -.07 + .19 * c), knee=V(.40, .1, 1), point=26 - 18 * n, turn=8.)
        L, R = {**arm(0), **leg(0)}, {**arm(.35), **leg(np.pi)}
        return dict(hips=V(.008 * np.sin(w), hipy + .018 * np.sin(2 * w + .6), -.05), tilt=X(14 + 1.5 * np.sin(2 * w)) @ Y(3 * np.sin(w)),
                    spine=X(-2.5) @ Y(-1.2 * np.sin(w)), neck=X(-3.) @ Y(-1. * np.sin(w)), L=L, R=R)
    return f

# ---------------------------------------------------------------- ClimbUp: over a ledge. The body rises at PM_MANTLE_UP and then goes
# forward at PM_MANTLE_FORWARD (sh_physics.qc), so hands and the first foot are held on the edge by moving them the other way
UP, FWD, REACH = 125 / 30, 130 / 30, float(os.environ.get('LEDGE', 58)) / 30
RISE = REACH / UP
LEN = .80
def ledge(hipy):
    face = .55                                                             # the edge is this far in front of the middle of the body
    def edge(t): return V(0, REACH - UP * min(t, RISE), face + .02 - FWD * max(0, t - RISE))
    tilt = keys({0: 4, .10: 16, .24: 40, .36: 46, .48: 26, .62: 8, .80: 2}, False)
    hy = keys({0: hipy - .06, .12: hipy - .02, .26: hipy + .03, .38: hipy - .22, .50: hipy - .20, .64: hipy - .05, .80: hipy - .01}, False)
    hz = keys({0: -.02, .16: .00, .34: .06, .48: .10, .64: .03, .80: .0}, False)
    def f(u):
        t = u * LEN; e = edge(t)
        hands = keys({0: 0, .30: 0, .40: 1, .55: 1, .80: 1}, False)(t)[0]        # 0 on the edge, 1 let go
        def arm(x, late):
            h = np.clip(hands - late, 0, 1)
            on = V(x, e[1] + .05, e[2] + .06)
            free = V(.36, hy(t)[0] + .10 + .10 * (1 - u), .22 - .10 * u)
            return dict(clav=Z(max(0, 16 - 60 * t)), hand=on * (1 - h) + free * h, pole=V(.8, .25 - .8 * h, -.9), palm=V(-.3 * h - .1, -1, -.15 * (1 - h)),
                        wrist=-52. * (1 - h) * min(1, t / .18), world=True)
        # left foot steps up on the edge, the right one pushes off the wall and follows
        def lerp(k, tab):
            ks = sorted(tab); return keys(tab, False)(np.clip(k, ks[0], ks[-1]))
        up1 = V(.12, max(e[1], 0) + .085, e[2] + .10)
        w1 = lerp(t, {0: 0, .12: 0, .28: 1, .60: 1, .80: 1})[0]
        a1 = lerp(t, {0: (.13, .10, .12), .12: (.13, .16, .24), .20: (.17, .62, .30), .28: (.16, .66, .40)})
        end1 = V(.12, .085, .06)
        k1 = np.clip((t - .56) / .20, 0, 1); k1 = k1 * k1 * (3 - 2 * k1)
        F1 = (a1 * (1 - w1) + up1 * w1) * (1 - k1) + end1 * k1
        F2 = lerp(t, {0: (.13, .30, .26), .10: (.13, .16, .24), .24: (.13, .02, .02), .36: (.14, .20, -.24), .48: (.15, .34, .02), .60: (.13, .13, .12), .68: (.12, .085, .02), .80: (.12, .085, -.02)})
        L = {**arm(.22, 0), 'foot': F1, 'knee': V(.35, .5, 1), 'fworld': True, 'flat': float(np.clip((t - .22) / .06, 0, 1)), 'point': 0., 'turn': 10.}
        R = {**arm(.24, .15), 'foot': F2, 'knee': V(.25, .3, 1), 'fworld': True, 'flat': float(np.clip((t - .54) / .08, 0, 1)), 'point': float(lerp(t, {0: 12, .24: 45, .44: 20, .60: 0, .80: 0})[0]), 'turn': 8.}
        return dict(hips=V(.02 * np.sin(np.pi * u), hy(t)[0], hz(t)[0]), tilt=X(tilt(t)[0]), spine=X(-tilt(t)[0] * .10), neck=X(-tilt(t)[0] * .30), L=L, R=R)
    return f

def make(path, out=None):
    b = Body(path); h = b.p0[b.id['Hips']][1]
    leg = np.linalg.norm(b.p0[b.id['LeftLeg']] - b.p0[b.id['LeftUpLeg']]) + np.linalg.norm(b.p0[b.id['LeftFoot']] - b.p0[b.id['LeftLeg']])
    b.add('SwimIdle', tread(h - .02), 2.8, 56, True)
    b.add('Swim', swim(1.02), 1.5, 45, True)
    b.add('ClimbUp', ledge(h), LEN, 24, False)
    b.g.save(out or path)

if __name__ == '__main__':
    for s in 'mf':
        make(f'{sys.argv[1]}/player_{s}.glb', f'{sys.argv[2]}/player_{s}.glb' if sys.argv[2:] else None)
        print('player_' + s, 'done')
