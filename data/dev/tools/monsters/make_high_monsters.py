#!/usr/bin/env python3
"""Monsters of level 41 to 60 (2026-12-27): the Greymoor, the southern Titan Spine and the Titan's Forge.
python3 make_high_monsters.py <models dir> [preview.png] [only,only]
Same workshop as make_monsters.py (M, shapes, swatches). New here: '*ember', '*teal', '*hot' parts and skin(..., glow) shine by themselves."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_monsters import *
import make_monsters as MM
GLOW = {'*ember': ((1., .30, .05), (.9, .25, .05)), '*hot': ((1., .50, .12), (.55, .22, .06)), '*teal': ((.10, .85, .75), (.1, .6, .55)), '*blue': ((.35, .65, 1.), (.3, .5, .8))}

class H(M):
    def save(s, path, name):
        for k, (em, base) in GLOW.items():
            ps = [q for q in s.parts if q[2] == k]
            if not ps: continue
            P = []; N = []; J = []; W = []
            for v, f, _, b in ps:
                p, n, _u = flat(np.asarray(v, float), f); P.append(p); N.append(n); j = np.zeros((len(p), 4), 'u1'); w = np.zeros((len(p), 4), 'f4'); j[:, 0] = s.names.index(b); w[:, 0] = 1; J.append(j); W.append(w)
            g = s.g; P = np.concatenate(P); N = np.concatenate(N)
            g.j['materials'].append({'name': 'glow' + k[1:], 'emissiveFactor': list(em), 'pbrMetallicRoughness': {'baseColorFactor': [*base, 1], 'metallicFactor': 0, 'roughnessFactor': .9}})
            g.j['meshes'][0]['primitives'].append({'attributes': {'POSITION': g.add(P.astype('f4'), 'VEC3'), 'NORMAL': g.add(N.astype('f4'), 'VEC3'), 'TEXCOORD_0': g.add(np.zeros((len(P), 2), 'f4'), 'VEC2'), 'JOINTS_0': g.add(np.concatenate(J), 'VEC4'), 'WEIGHTS_0': g.add(np.concatenate(W), 'VEC4')}, 'indices': g.add(np.arange(len(P)).reshape(-1, 1).astype('u2'), 'SCALAR', 34963), 'material': len(g.j['materials']) - 1, 'mode': 4})
        s.parts = [q for q in s.parts if q[2] not in GLOW]
        return M.save(s, path, name)
def emissive(m, mask, col, mat=0):
    """cracks in the skin that shine: mask 0..1, same layout as the skin texture"""
    im = np.clip(mask, 0, 1)[..., None] * np.array(col); t = m.g.texture(Image.fromarray((im * 255).astype('u1')), 'glowmap', 85); q = m.g.j['materials'][mat]; q['emissiveTexture'] = {'index': t}; q['emissiveFactor'] = [1, 1, 1]
def cracks(S, cells, seed, w=26, thresh=0.):
    n = noise(S, S, cells, seed); c = np.clip(1 - np.abs(n - .5) * w, 0, 1); return c * np.clip((noise(S, S, 4, seed + 3) - .5 + thresh) * 5, 0, 1)
def lump(c, r, R, sub=2, rough=.16):
    v, f = ico(sub); q = v * (1 + rough * (R.rand(len(v), 1) * 2 - 1)); q = np.sign(q) * np.minimum(np.abs(q), .78); return q * np.array(r) + np.array(c), f
def bone_tex(m, seed, a, b, c, glow=None, col=(1., .32, .06)):
    g = m.g; n = noise(512, 512, 10, seed); im = luma(n * .8 + .1, a, b, c); k = cracks(512, 6, seed + 9, 22, .22) if glow else None
    if glow: im = mix(im, np.array(col), k * .8)
    t = g.texture(Image.fromarray((np.clip(im, 0, 1) * 255).astype('u1')), 'bone'); pb = g.j['materials'][0]['pbrMetallicRoughness']; pb['baseColorTexture'] = {'index': t}; pb['baseColorFactor'] = [1, 1, 1, 1]
    if glow: emissive(m, k * glow, col)
def glow_eyes(m, sw, r=.013):
    c, e = head_(m)
    for x in (-.024, .024): m.put(ball((x, c[1] - e[1] * .02, c[2] + e[2] * .72), (r, r * .9, r * .9), 2), sw, 'Head')
def antler(m, base, s_, sw, L=1., bone='Head'):
    b = np.array(base); P = [(0, 0, 0), (.05, .06, -.02), (.12, .12, -.05), (.17, .22, -.05), (.18, .33, -.01)]; P = [np.array(p) * [s_ * L, L, L] for p in P]; m.put(curve([b + p for p in P], [.017, .015, .013, .010, .002], 6), sw, bone)
    for i, d in ((1, (.02, .10, .06)), (2, (.06, .10, .05)), (3, (.08, .08, -.03))): d = np.array(d) * [s_ * L, L, L]; m.put(curve([b + P[i], b + P[i] + d * .6, b + P[i] + d], [.011, .008, .001], 6), sw, bone)

# ---- the Greymoor
def wolf_moor(d):
    m = H(d + '/wolf.glb', 31); m.reshape(Chest=(1.15, 1.2, 1), Neck1=(1.35, 1.3, 1), Spine2=(.92, 1, 1), Hips=(.95, 1, 1), UpperArmL=(1.15, 1, 1.15), UpperArmR=(1.15, 1, 1.15), EarL=(1, 1.35, 1), EarR=(1, 1.35, 1), Tail2=(1.5, 1.3, 1.4), Tail3=(1.7, 1.4, 1.6), Tail4=(1.6, 1.3, 1.5))
    m.tex(lambda i, l, h, S: mix(luma(l * 1.1 + (noise(S, S, 18, 131) - .5) * .22, (8, 10, 14), (52, 58, 68), (132, 144, 158)), i, np.clip((h[..., 1] - .62) * 8, 0, 1) * np.clip((l - .45) * 8, 0, 1)))
    for k in range(130):
        if k < 84: a = m.R.uniform(-2.7, 2.7); z = m.R.uniform(.20, .48); top = np.interp(z, [.2, .33, .41, .5], [.668, .715, .74, .785]); p = (np.sin(a) * (.128 - (z - .22) * .1), top - .125 + np.cos(a) * .132, z); dd = (np.sin(a), np.cos(a) * .8, -1.3)
        else: z = m.R.uniform(-.42, .2); p = (m.R.uniform(-.025, .025), np.interp(z, [-.42, -.2, .1, .2], [.612, .634, .638, .655]) - .006, z); dd = (m.R.uniform(-.3, .3), .75, -1)
        m.put(prism(p, dd, m.R.uniform(.11, .19), .022, .014, 4, .5, m.R.rand(), .5), 'black' if m.R.rand() < .6 else 'stone', None)
    return m
def reaver(d):
    m = H(d + '/bandit_m.glb', 32); m.reshape(Spine2=(1.1, 1, 1.1), LeftArm=(1, 1.15, 1.15), RightArm=(1, 1.15, 1.15))
    m.tex(lambda i, l, h, S: mix(luma(l * 1.55 + (noise(S, S, 12, 141) - .5) * .12, (14, 16, 20), (74, 80, 88), (164, 168, 170)), i * [.85, .85, .9], skin_(h, l)))
    # hood of grey wool, raven feathers on one shoulder, a plate on the other
    m.put(dome((0, 1.655, -.022), (.142, .165, .160), -.02), 'stone', 'Head'); m.put(ring((0, 1.645, -.010), (.146, .152), .03, .14, 18), 'black', 'Head'); m.put(curve([(0, 1.80, -.06), (0, 1.83, -.15), (0, 1.76, -.24)], [.055, .04, .006], 7), 'stone', 'Head')
    for a in np.linspace(-2.8, 2.8, 26): m.put(prism((np.sin(a) * .13, 1.485, -.03 - np.cos(a) * .115), (np.sin(a), -.12, -np.cos(a)), .13, .034, .024, 4, .7, m.R.rand()), 'stone', 'Spine2')
    for k in range(16): a = m.R.uniform(-1.2, 1.2); m.put(prism((.22 + m.R.uniform(-.05, .06), 1.47 - abs(a) * .02, -.03 + a * .085), (1, -.35 + m.R.rand() * .5, a), m.R.uniform(.13, .20), .020, .010, 4, .35, .7, .25), 'black', 'LeftArm')
    m.put(dome((-.225, 1.43, -.03), (.12, .10, .13), -.12), 'iron', 'RightArm'); m.put(ring((-.225, 1.41, -.03), (.126, .136), .02, .12, 18), 'bone', 'RightArm')
    for x in (-.15, -.075, 0, .075, .15): m.put(curve([(x, 1.44, -.17), (x * 1.2, 1.12, -.23), (x * 1.45, .72, -.27), (x * 1.6, .30 + m.R.rand() * .12, -.30)], [.055, .066, .076, .02], 6, .16), 'stone' if abs(x) != .075 else 'black', 'cape')
    m.put(ring((0, 1.0, -.045), (.165, .135), .045, .1, 18), 'leather', 'Hips'); m.put(ball((.10, .96, .085), (.030, .034, .030), 2), 'bone', 'Hips'); return m
def skeleton_wight(d):
    m = H(d + '/skeleton_m.glb', 33); bone_tex(m, 171, (18, 24, 34), (86, 102, 118), (176, 196, 208)); c, r = head_(m); robe(m, 'black', .14, .22, 14, .046); z = chest_(m, 'iron', 'stone'); pads(m, 'iron', 'stone', (.115, .09, .12)); glow_eyes(m, '*blue')
    m.put(dome((c[0], c[1] + r[1] * .12, c[2] - .004), (r[0] * 1.30, r[1] * 1.05, r[2] * 1.22), .0), 'iron', 'Head'); m.put(ring((c[0], c[1] + r[1] * .08, c[2] - .004), (r[0] * 1.36, r[2] * 1.28), .024, .12, 18), 'stone', 'Head'); m.put(prism((0, c[1] + r[1] * .22, c[2] + r[2] * 1.24), (0, -1, .05), .10, .014, .010, 4, .4), 'stone', 'Head')
    m.put(horn((r[0] * 1.1, c[1] + r[1] * .45, c[2]), [(0, 0, 0), (.05, .02, .01), (.09, .07, .02), (.09, .14, .03)], .024), 'bone', 'Head', 'Head')
    for x in (-.14, -.05, .05, .14): m.put(curve([(x, 1.43, -.13), (x * 1.2, 1.1, -.20), (x * 1.35, .74, -.24), (x * 1.5, .34 + m.R.rand() * .12, -.27)], [.058, .072, .080, .015], 6, .16), 'black', 'cape')
    m.put(ring((0, .985, -.01), (.150, .120), .05, .1, 18), 'leather', 'Hips'); return m
def skeleton_barrowking(d):
    m = H(d + '/skeleton_m.glb', 34); bone_tex(m, 172, (20, 26, 38), (96, 112, 128), (204, 220, 230)); c, r = head_(m); robe(m, 'cloth', .16, .12, 16, .052); z = chest_(m, 'iron', 'gold'); pads(m, 'iron', 'gold', (.145, .11, .15)); glow_eyes(m, '*blue', .016)
    m.put(ring((c[0], c[1] + r[1] * .34, c[2] - .006), (r[0] * 1.34, r[2] * 1.26), .045, .12, 18, .03), 'gold', 'Head')
    for s_ in (1, -1): antler(m, (s_ * r[0] * 1.15, c[1] + r[1] * .62, c[2] - .01), s_, 'bone', 1.15)
    for a in np.linspace(-2.7, 2.7, 30): m.put(prism((np.sin(a) * .15, 1.47, -.05 - np.cos(a) * .12), (np.sin(a), .05, -np.cos(a)), .16, .042, .030, 4, .7, m.R.rand()), 'fur' if m.R.rand() < .6 else 'white', 'Spine2')
    for x in (-.18, -.06, .06, .18): m.put(curve([(x, 1.44, -.15), (x * 1.2, 1.1, -.22), (x * 1.35, .68, -.27), (x * 1.5, .14 + m.R.rand() * .06, -.31)], [.074, .092, .104, .03], 6, .16), 'cloth', 'cape')
    m.put(prism((0, 1.30, z + .012), (0, -1, .05), .10, .034, .03, 6, .5), '*blue', 'Spine2'); m.put(ring((0, .985, -.01), (.156, .126), .055, .1, 18), 'gold', 'Hips'); return m

# ---- the Titan Spine
def goblin_troll(d):
    m = H(d + '/goblin_m.glb', 35); m.reshape(Head=(.74, .80, .86, 0, -.015, .02), Spine=(1.5, 1, 1.75), Spine1=(1.5, 1, 1.6), Spine2=(1.45, 1.05, 1.5), Hips=(1.35, 1, 1.4), LeftArm=(1, 1.9, 1.9), RightArm=(1, 1.9, 1.9), LeftForeArm=(1, 2.0, 2.0), RightForeArm=(1, 2.0, 2.0), LeftHand=(1.3, 1.6, 1.6), RightHand=(1.3, 1.6, 1.6), LeftUpLeg=(1.4, 1, 1.4), RightUpLeg=(1.4, 1, 1.4), LeftLeg=(1.4, 1, 1.4), RightLeg=(1.4, 1, 1.4))
    m.tex(lambda i, l, h, S: mix(gob_skin((22, 24, 26), (104, 106, 100), (186, 186, 172), (22, 14, 10), (82, 56, 38), (150, 116, 82), 151, .5)(i, l, h, S), np.array([62, 74, 40]) / 255, np.clip(noise(S, S, 7, 152) * 4 - 2.5, 0, .55)))
    for k in range(26): x = m.R.uniform(-.13, .13); y = m.R.uniform(.60, .83); m.put(lump((x, y, -.115 - .03 * np.cos(x * 9)), np.array([.034, .030, .026]) * m.R.uniform(.7, 1.5), m.R, 1, .3), 'stone', 'Spine2' if y > .68 else 'Spine')
    for s_, b in ((1, 'LeftArm'), (-1, 'RightArm')):
        for k in range(9): a = m.R.uniform(0, 6.28); m.put(lump((s_ * (.17 + m.R.uniform(-.02, .05)), .80 + .035 * np.sin(a) * (a < 3.2), -.04 + .06 * np.cos(a)), np.array([.036, .032, .036]) * m.R.uniform(.7, 1.3), m.R, 1, .3), 'stone', b)
        for q in (0, 1, 2): m.put(lump((s_ * (.34 + q * .035), .785, -.05), (.026, .024, .030), m.R, 1, .3), 'stone', 'LeftForeArm' if s_ > 0 else 'RightForeArm')
    m.put(horn((.035, .885, .150), [(0, 0, 0), (.014, .02, .018), (.022, .065, .016)], .014, 6), 'bone', 'Head', 'Head'); m.put(horn((.065, 1.0, .06), [(0, 0, 0), (.035, .02, .01), (.05, .06, .02)], .017, 6), 'stone', 'Head', 'Head')
    m.put(ring((0, .475, .01), (.150, .135), .035, .1, 16), 'leather', 'Hips')
    for k in range(12): a = 6.28 * k / 12; m.put(strand((np.cos(a) * .15, .49, np.sin(a) * .135), m.R.uniform(.12, .2), .026, m.R), 'fur', 'Hips')
    return m
def spider_cinder(d):
    m = H(d + '/spider.glb', 36); m.reshape(abdomen=(1.25, 1.2, 1.3), thorax=(1.12, 1.15, 1.1)); g = m.g; S = 512; n = noise(S, S, 9, 161); k = cracks(S, 7, 162, 20, .3); im = mix(luma(n * .7 + .05, (10, 8, 9), (44, 38, 38), (108, 98, 92)), np.array([1., .36, .08]), k * .9)
    t = g.texture(Image.fromarray((np.clip(im, 0, 1) * 255).astype('u1')), 'chitin'); pb = g.j['materials'][0]['pbrMetallicRoughness']; pb['baseColorTexture'] = {'index': t}; pb['baseColorFactor'] = [1, 1, 1, 1]; emissive(m, k, (1., .34, .06))
    for q in (1, 2): g.j['materials'][q]['emissiveFactor'] = [1, .55, .1]; g.j['materials'][q]['pbrMetallicRoughness']['baseColorFactor'] = [.5, .2, .03, 1]
    pr = g.j['meshes'][0]['primitives'][0]['attributes']; v = g.get(pr['POSITION']); jo = g.get(pr['JOINTS_0']); w = g.get(pr['WEIGHTS_0']); ab = v[(w * (jo == m.names.index('abdomen'))).sum(1) > .6]; lo, hi = ab.min(0), ab.max(0); c = (lo + hi) / 2; r = (hi - lo) / 2
    for i in range(34): a = m.R.uniform(-1.5, 1.5); z = m.R.uniform(-.85, .8); e = np.sqrt(1 - z * z); n_ = np.array([np.sin(a) * e, np.cos(a) * e, z]); m.put(lump(c + n_ * r * .95, np.array([.040, .026, .040]) * m.R.uniform(.6, 1.3), m.R, 1, .3), 'black' if m.R.rand() < .6 else 'iron', 'abdomen')
    for i in range(9): a = m.R.uniform(-.9, .9); z = m.R.uniform(-.7, .5); e = np.sqrt(1 - z * z); n_ = np.array([np.sin(a) * e, np.cos(a) * e, z]); m.put(prism(c + n_ * r * .85, n_ + [0, .3, -.4], m.R.uniform(.07, .14), .020, .014, 5, .3), '*ember' if i % 3 == 0 else 'black', 'abdomen')
    for l_ in ('leg1', 'leg2', 'leg3', 'leg4'):
        for s_ in 'LR':
            for q in ('.001', '.002'):
                b = f'{l_}_{s_}{q}'
                if b in m.names: m.put(prism(m.J[b], (0, 1, 0), .075, .015, .012, 5, .6), 'black', b)
    return m
def zombie_stone(d):
    m = H(d + '/zombie_m.glb', 37); m.reshape(Spine=(1.5, 1, 1.9), Spine1=(1.55, 1, 1.9), Spine2=(1.55, 1.05, 1.75), Hips=(1.35, 1, 1.5), LeftArm=(1, 1.8, 1.8), RightArm=(1, 1.8, 1.8), LeftForeArm=(1, 1.9, 1.9), RightForeArm=(1, 1.9, 1.9), LeftHand=(1.2, 1.6, 1.7), RightHand=(1.2, 1.6, 1.7), LeftUpLeg=(1.55, 1, 1.55), RightUpLeg=(1.55, 1, 1.55), LeftLeg=(1.6, 1, 1.6), RightLeg=(1.6, 1, 1.6), Head=(.85, .8, .9)); K = {}
    def t(i, l, h, S): n = noise(S, S, 10, 181); q = noise(S, S, 30, 182, 4); K['k'] = cracks(S, 6, 183, 24, .18); o = luma(l * .55 + n * .45 + (q - .5) * .4, (20, 22, 26), (92, 94, 96), (178, 178, 172)); return mix(o, np.array([1., .42, .1]), K['k'] * .85)
    m.tex(t); emissive(m, K['k'], (1., .34, .06)); R = m.R
    def plates(b, c, r, n, s, up=0., sw='stone'):
        for k in range(n): a = R.uniform(0, 6.28); e = R.uniform(-.9, 1.) if not up else R.uniform(-.1, 1.4); n_ = np.array([np.cos(a) * np.cos(e), np.sin(e), np.sin(a) * np.cos(e)]); m.put(lump(np.array(c) + n_ * np.array(r), np.array([s, s * .85, s]) * R.uniform(.65, 1.35), R, 1, .30), sw if R.rand() < .8 else 'iron', b)
    plates('Spine2', (0, 1.32, -.05), (.20, .15, .15), 30, .062); plates('Spine1', (0, 1.14, -.02), (.17, .10, .14), 16, .050); plates('Hips', (0, .96, 0), (.17, .08, .13), 14, .048); plates('Head', (0, 1.66, -.03), (.10, .10, .095), 24, .046, 1)
    for s_, L in ((1, 'Left'), (-1, 'Right')):
        plates(L + 'Arm', (s_ * .31, 1.42, -.06), (.12, .13, .13), 20, .062, 1); plates(L + 'ForeArm', (s_ * .60, 1.39, -.06), (.13, .115, .115), 24, .056); plates(L + 'UpLeg', (s_ * .10, .72, -.01), (.135, .16, .145), 22, .058); plates(L + 'Leg', (s_ * .10, .28, -.01), (.125, .15, .13), 20, .054)
        m.put(ball((s_ * .028, 1.635, .075), (.016, .010, .012), 2), '*hot', 'Head')
    m.put(lump((0, 1.30, .105), (.055, .060, .035), R, 2, .15), '*ember', 'Spine2'); return m

# ---- the Titan's Forge
def zombie_ash(d):
    m = H(d + '/zombie_m.glb', 38); m.reshape(Spine=(.95, 1, .95), Head=(1.02, 1, 1.02), LeftForeArm=(1, 1.12, 1.12), RightForeArm=(1, 1.12, 1.12)); K = {}
    def t(i, l, h, S): n = noise(S, S, 14, 191); K['k'] = cracks(S, 9, 192, 20, .25); o = luma(l * .8 + (n - .5) * .5, (8, 7, 8), (54, 46, 44), (142, 130, 122)); return mix(o, np.array([1., .4, .08]), K['k'] * .95)
    m.tex(t); emissive(m, K['k'], (1., .36, .06)); m.put(ring((0, 1.455, -.045), (.092, .092), .040, .2, 14), 'iron', 'Spine2')
    p = np.array([.03, 1.44, .06])
    for k in range(8): m.put(ring(p + [0, -.030 * k, .012 * min(k, 3)], (.017, .010) if k % 2 else (.010, .017), .012, .35, 8), 'iron', 'Spine2')
    for s_, L in ((1, 'Left'), (-1, 'Right')): v, f = ring((0, -.026, 0), (.062, .062), .052, .2, 12); v = v[:, [1, 0, 2]] * [1, 1, 1] + [s_ * .655, 1.39, -.06]; m.put((v, f if s_ > 0 else f[:, ::-1]), 'iron', L + 'ForeArm')
    m.put(ring((0, .985, .0), (.160, .130), .05, .1, 18), 'leather', 'Hips')
    for k in range(10): a = 6.28 * k / 10; m.put(strand((np.cos(a) * .155, 1., np.sin(a) * .125), R_(m, .2, .42), .030, m.R), 'leather', 'Hips')
    return m
R_ = lambda m, a, b: m.R.uniform(a, b)
def skeleton_forge(d):
    m = H(d + '/skeleton_m.glb', 39); bone_tex(m, 173, (10, 8, 8), (50, 42, 40), (120, 104, 94), 1.); c, r = head_(m); z = chest_(m, 'iron', 'gold'); pads(m, 'iron', 'gold', (.130, .10, .135)); glow_eyes(m, '*ember', .015)
    m.put(dome((c[0], c[1] + r[1] * .05, c[2] - .004), (r[0] * 1.36, r[1] * 1.12, r[2] * 1.26), -.25), 'iron', 'Head'); m.put(ring((c[0], c[1] - r[1] * .02, c[2] - .004), (r[0] * 1.42, r[2] * 1.32), .030, .12, 18), 'gold', 'Head'); m.put(ring((c[0], c[1] - r[1] * .34, c[2] + .004), (r[0] * 1.30, r[2] * 1.24), .05, .14, 18), 'iron', 'Head')
    for s_ in (1, -1): m.put(prism((s_ * .030, c[1] - r[1] * .02, c[2] + r[2] * 1.30), (0, 0, 1), .010, .019, .010, 4, .8), '*ember', 'Head')
    for a in (-.35, 0, .35): m.put(prism((np.sin(a) * r[0] * .7, c[1] + r[1] * 1.02, c[2]), (np.sin(a), 1, 0), .11 if a == 0 else .08, .016, .012, 5, .3), 'gold', 'Head')
    for k in range(4): v, f = prism((.23 + k * .012, 1.47, -.06 + (k - 1.5) * .045), (.8, 1, (k - 1.5) * .5), .07, .016, .012, 4, .3); m.put((v, f), 'iron', 'LeftArm', 'RightArm')
    m.put(ring((0, .985, -.01), (.155, .125), .055, .1, 18), 'gold', 'Hips')
    for k in range(11): a = 6.28 * (k + .5) / 11; q = np.array([np.cos(a), 0, np.sin(a) * .85]); m.put(curve([(0, .99, 0) + q * .145, (0, .80, 0) + q * .185, (0, .62, 0) + q * .205], [.040, .046, .038], 5, .2), 'iron' if k % 2 else 'leather', 'Hips')
    for s_, L in ((1, 'Left'), (-1, 'Right')): m.put(dome((s_ * .10, .50, .012), (.066, .075, .070), -.5, 2), 'iron', L + 'Leg'); v, f = ring((0, -.09, 0), (.052, .052), .18, .16, 12); v = v[:, [1, 0, 2]] + [s_ * .60, 1.39, -.06]; m.put((v, f if s_ > 0 else f[:, ::-1]), 'iron', L + 'ForeArm')
    return m
def emberhand(d):
    m = H(d + '/bandit_m.glb', 40); m.reshape(Spine2=(1.2, 1, 1.18), Spine1=(1.12, 1, 1.15), LeftArm=(1, 1.35, 1.35), RightArm=(1, 1.35, 1.35), LeftForeArm=(1, 1.35, 1.35), RightForeArm=(1, 1.35, 1.35)); K = {}
    def t(i, l, h, S): K['k'] = cracks(S, 10, 202, 26, .12); o = mix(luma(l * 1.5, (16, 10, 8), (74, 46, 32), (150, 104, 72)), i * [.92, .66, .56], skin_(h, l)); return mix(o, np.array([1., .42, .1]), K['k'] * .8)
    m.tex(t); emissive(m, K['k'] * .9, (1., .36, .06))
    m.put(dome((0, 1.65, -.010), (.138, .160, .158), -.55), 'iron', 'Head')                       # welded mask with a slit and a grille
    m.put(prism((0, 1.665, .135), (0, 0, 1), .016, .085, .070, 4, .8, .785, .22), '*ember', 'Head'); m.put(ring((0, 1.690, -.008), (.144, .164), .022, .12, 18), 'gold', 'Head')
    for x in (-.045, -.015, .015, .045): m.put(prism((x, 1.60, .135), (0, -1, 0), .055, .006, .010, 4, .9), 'gold', 'Head')
    m.put(curve([(0, 1.80, .02), (0, 1.86, -.04), (0, 1.85, -.12)], [.030, .024, .004], 6), 'iron', 'Head')
    v, f = ico(3); k = v.copy(); k[:, 2] = np.maximum(k[:, 2], -.1); m.put((k * [.175, .25, .055] + [0, 1.19, .115], f), 'leather', 'Spine1')
    for x in (-.10, 0, .10): m.put(curve([(x, .98, .125), (x * 1.15, .78, .165), (x * 1.25, .50, .17)], [.056, .062, .050], 6, .2), 'leather', 'Hips')
    for s_, L in ((1, 'Left'), (-1, 'Right')): m.put(dome((s_ * .225, 1.42, -.03), (.115, .095, .125), -.1), 'iron', L + 'Arm'); v, f = ring((0, -.10, 0), (.066, .066), .20, .14, 14); v = v[:, [1, 0, 2]] + [s_ * .56, 1.385, -.02]; m.put((v, f if s_ > 0 else f[:, ::-1]), 'iron', L + 'ForeArm'); v, f = ring((0, -.012, 0), (.074, .074), .024, .16, 14); v = v[:, [1, 0, 2]] + [s_ * .645, 1.385, -.02]; m.put((v, f if s_ > 0 else f[:, ::-1]), 'gold', L + 'ForeArm')
    m.put(ring((0, 1.0, -.045), (.172, .142), .05, .1, 18), 'leather', 'Hips')
    for x, h_ in ((.15, .13), (-.15, .10)): m.put(prism((x, 1.01, .02), (0, -1, 0), h_, .012, .010, 5, .9), 'iron', 'Hips'); m.put(prism((x - .035, 1.0 - h_, .02), (1, 0, 0), .07, .020, .020, 4, .95), 'iron', 'Hips')
    return m
def skeleton_titan(d):
    """Vorgrim: a giant smith's frame, half finished: anvil shoulders, a furnace for a chest, one horn still missing"""
    m = H(d + '/skeleton_m.glb', 41); m.reshape(LeftForeArm=(1, 1.7, 1.7), RightForeArm=(1, 1.7, 1.7), LeftArm=(1, 1.6, 1.6), RightArm=(1, 1.6, 1.6), LeftLeg=(1.7, 1, 1.7), RightLeg=(1.7, 1, 1.7), LeftUpLeg=(1.7, 1, 1.7), RightUpLeg=(1.7, 1, 1.7), LeftHand=(1.2, 1.5, 1.6), RightHand=(1.2, 1.5, 1.6)); bone_tex(m, 174, (10, 9, 10), (52, 48, 50), (128, 118, 110), 1.); c, r = head_(m); R = m.R
    v, f = ico(3); k = v.copy(); k[:, 2] = np.maximum(k[:, 2], -.9); m.put((k * [.255, .215, .175] + [0, 1.27, -.045], f), 'iron', 'Spine2')
    for y, q in ((1.36, .245), (1.17, .240)): m.put(ring((0, y, -.045), (q, q * .70), .030, .10, 22), 'gold', 'Spine2')
    for a in np.linspace(0, 6.28, 12, endpoint=False): m.put(prism((np.sin(a) * .235, 1.20, -.045 + np.cos(a) * .165), (0, 1, 0), .175, .016, .016, 4, .95), 'gold' if 0 else 'black', 'Spine2')
    for k in range(4): m.put(prism((0, 1.42 - k * .085, -.205), (0, .35, -1), .085, .034, .026, 4, .3), 'iron', 'Spine2')
    m.put(prism((0, 1.27, .095), (0, 0, 1), .050, .105, .080, 8, .85, .39), 'gold', 'Spine2'); m.put(prism((0, 1.27, .125), (0, 0, 1), .028, .074, .060, 8, .85, .39), '*hot', 'Spine2')
    for a in np.linspace(-1.0, 1.0, 5): m.put(prism((a * .066, 1.345, .150), (0, -1, 0), .150, .007, .007, 4, .95), 'iron', 'Spine2')
    for s_, L in ((1, 'Left'), (-1, 'Right')):
        m.put(prism((s_ * .20, 1.50, -.06), (s_, .12, 0), .26, .100, .080, 4, .55, .785, .62), 'iron', L + 'Arm'); m.put(prism((s_ * .19, 1.535, -.06), (s_, .12, 0), .20, .115, .100, 4, .8, .785, .30), 'gold', L + 'Arm'); m.put(dome((s_ * .30, 1.43, -.06), (.140, .11, .145), -.3), 'iron', L + 'Arm')
        for q in (0, 1, 2): v, f = ring((0, -.035, 0), (.092 - q * .006,) * 2, .055, .2, 12); v = v[:, [1, 0, 2]] + [s_ * (.50 + q * .070), 1.39, -.06]; m.put((v, f if s_ > 0 else f[:, ::-1]), 'gold' if q == 1 else 'iron', L + 'ForeArm')
        m.put(dome((s_ * .10, .50, .015), (.090, .095, .092), -.6, 2), 'iron', L + 'Leg'); m.put(ring((s_ * .09, .14, -.025), (.085, .095), .20, .18, 12), 'iron', L + 'Leg'); m.put(ring((s_ * .085, .62, -.01), (.105, .105), .20, .16, 12), 'iron', L + 'UpLeg')
        for q in range(4): m.put(lump((s_ * (.27 + q * .02), 1.36, .05 - q * .07), (.03, .026, .03), R, 1, .3), '*ember' if q == 1 else 'black', L + 'Arm')
    m.put(dome((c[0], c[1] + r[1] * .05, c[2] - .004), (r[0] * 1.45, r[1] * 1.20, r[2] * 1.35), -.7), 'iron', 'Head'); m.put(ring((c[0], c[1] + r[1] * .22, c[2] - .004), (r[0] * 1.52, r[2] * 1.42), .034, .12, 18, .02), 'gold', 'Head')
    m.put(prism((0, c[1] + r[1] * .02, c[2] + r[2] * 1.28), (0, 0, 1), .024, .070, .060, 4, .8, .785, .26), '*hot', 'Head'); m.put(prism((0, c[1] - r[1] * .15, c[2] + r[2] * 1.22), (0, -1, .1), .10, .050, .042, 6, .5), 'gold', 'Head')
    m.put(horn((r[0] * 1.25, c[1] + r[1] * .4, c[2]), [(0, 0, 0), (.08, .0, .02), (.15, .06, .05), (.17, .16, .08), (.14, .25, .10)], .040), 'iron', 'Head'); m.put(horn((-r[0] * 1.25, c[1] + r[1] * .4, c[2]), [(0, 0, 0), (-.05, .0, .01), (-.08, .015, .02)], .040), 'iron', 'Head'); m.put(lump((-r[0] * 1.25 - .085, c[1] + r[1] * .4 + .015, c[2] + .02), (.022, .026, .026), R, 1, .2), '*ember', 'Head')
    m.put(ring((0, .97, -.01), (.215, .175), .09, .12, 20), 'gold', 'Hips')
    for k in range(14): a = 6.28 * (k + .5) / 14; q = np.array([np.cos(a), 0, np.sin(a) * .85]); m.put(curve([(0, 1.0, 0) + q * .20, (0, .78, 0) + q * .245, (0, .54, 0) + q * .26], [.050, .058, .046], 5, .22), 'leather' if k % 2 else 'iron', 'Hips')
    return m
ALL = [('wolf_moor', wolf_moor), ('reaver_m', reaver), ('skeleton_wight_m', skeleton_wight), ('skeleton_barrowking_m', skeleton_barrowking), ('goblin_troll_m', goblin_troll), ('spider_cinder', spider_cinder), ('zombie_stone_m', zombie_stone), ('zombie_ash_m', zombie_ash), ('skeleton_forge_m', skeleton_forge), ('emberhand_m', emberhand), ('skeleton_titan_m', skeleton_titan)]
if __name__ == '__main__':
    d = sys.argv[1]; only = sys.argv[3].split(',') if len(sys.argv) > 3 else None; L = [(n, f(d).save(f'{d}/{n}.glb', n)) for n, f in ALL if not only or n in only]
    if len(sys.argv) > 2:
        W = Image.new('RGB', (420 * min(6, len(L)), 420 * 2 * ((len(L) + 5) // 6)))
        for i, (n, g) in enumerate(L):
            for k, y in enumerate((25, -150)): W.paste(render(g, 420, y, 8, 'Idle' if k == 0 else 'Run', 0 if k == 0 else .4), (i % 6 * 420, (i // 6 * 2 + k) * 420))
        W.save(sys.argv[2])
