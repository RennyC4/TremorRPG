"""Hardwood (misc_tree level 2) and Elderwood (level 3) models, 2026-12-26.
    python3 trees.py <models out dir>
Two materials each: 0 = bark (scripts/tremor_matte.shader), 1 = leaves (scripts/tremor_foliage.shader, sways in the wind). Quake axes,
1 unit = 1 quake unit, origin at the foot of the trunk. The trunk stays inside the tree's 32 x 32 collision box at chopping height.
Leaves are cards in clusters at the branch ends; their normals point out of the crown, so it is lit as one round shape. The atlas has
a light and a dark row: clusters deep in the crown take the dark one."""
import sys, os, io, json, struct, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import gaussian_filter, distance_transform_edt
U = lambda v: np.asarray(v, float) / max(1e-9, np.linalg.norm(v))
class Mesh:
    def __init__(s): s.P, s.N, s.T, s.I, s.n = [], [], [], [], 0
    def add(s, P, N, T, I): s.P.append(np.asarray(P, float)); s.N.append(np.asarray(N, float)); s.T.append(np.asarray(T, float)); s.I.append(np.asarray(I, int).reshape(-1, 3) + s.n); s.n += len(P)
    def arr(s): N = np.concatenate(s.N); return np.concatenate(s.P), N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9), np.concatenate(s.T), np.concatenate(s.I)
def tube(m, path, rad, sides, vlen=170., urep=1, shape=None, tip=True):
    path = np.asarray(path, float); n = len(path); T = np.gradient(path, axis=0); L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]
    x = np.cross([0, 1, 0] if abs(U(T[0])[1]) < .9 else [1, 0, 0], U(T[0])); P, N, UV, I = [], [], [], []
    for k in range(n):
        t = U(T[k]); x = U(x - t * (x @ t)); y = np.cross(t, x)
        for j in range(sides + 1):
            q = 2 * math.pi * j / sides; d = x * math.cos(q) + y * math.sin(q); r = rad[k] * (shape(q, L[k]) if shape else 1); P.append(path[k] + d * r); N.append(d); UV.append((j / sides * urep, -L[k] / vlen))
    for k in range(n - 1):
        for j in range(sides): a = k * (sides + 1) + j; b = a + sides + 1; I += [(a, a + 1, b + 1), (a, b + 1, b)]
    P = np.array(P); I = np.array(I)
    if shape:   # real normals for lumpy trunks
        N = np.zeros_like(P); f = np.cross(P[I[:, 1]] - P[I[:, 0]], P[I[:, 2]] - P[I[:, 0]])
        for c in range(3): np.add.at(N, I[:, c], f)
        for k in range(n): a = k * (sides + 1); q = N[a] + N[a + sides]; N[a] = N[a + sides] = q
    m.add(P, N, UV, I)
def curve(p, d, l, n, r, wob=.18, up=0.): 
    P = [np.asarray(p, float)]; d = U(d)
    for _ in range(n): d = U(d + r.normal(size=3) * wob + [0, 0, up]); P.append(P[-1] + d * l / n)
    return np.array(P), d
def cluster(m, c, size, n, r, cen, R, dark, droop=0.):
    out = U((c - cen) / R)
    for k in range(n):
        a = r.uniform(0, 6.283); e = r.uniform(-.35, .75); u = np.array([math.cos(a), math.sin(a), 0]); v = U(np.array([-math.sin(a) * math.sin(e), math.cos(a) * math.sin(e), math.cos(e)]) + out * .25)
        if droop: v = U(v * (1 - droop) + np.array([0, 0, 1.]) * droop)
        o = c + r.normal(size=3) * size * .22; w = size * r.uniform(.85, 1.2) / 2; h = w * (1.35 if droop else 1.); i = r.integers(0, 2); f = r.integers(0, 2)
        N = [U(U((q - cen) / R) + [0, 0, .35] + r.normal(size=3) * .12) for q in (o - u * w + v * h, o + u * w + v * h, o + u * w - v * h, o - u * w - v * h)]
        u0, u1 = (i * .5 + .004, i * .5 + .496); u0, u1 = (u1, u0) if f else (u0, u1); v0 = .5 if dark else 0
        m.add([o - u * w + v * h, o + u * w + v * h, o + u * w - v * h, o - u * w - v * h], N, [(u0, v0 + .004), (u1, v0 + .004), (u1, v0 + .496), (u0, v0 + .496)], [(0, 3, 2), (0, 2, 1)])
# ------------------------------------------------------------------ textures
def noise(h, w, sy, sx, seed): a = gaussian_filter(np.random.default_rng(seed).normal(size=(h, w)), (sy, sx), mode='wrap'); return a / a.std()
def bark(kind, W=512, H=1024):
    y, x = np.mgrid[0:H, 0:W]
    if kind == 'hard':      # oak: long plates between deep, wandering cracks
        warp = noise(H, W, 40, 24, 1) * 9 + noise(H, W, 9, 7, 2) * 3; c = np.abs(np.sin((x + warp) * math.pi * 9 / W)); cr = np.clip(1 - c * 2.1, 0, 1); br = np.clip((noise(H, W, 5, 26, 3) - 1.15) * 1.6, 0, 1); h = 1 - np.maximum(cr, br * .8); h += noise(H, W, 14, 2.2, 4) * .10 + noise(H, W, 1.2, 1.2, 5) * .035
        t = np.clip(h, 0, 1.2)[..., None]; C = np.array([44, 32, 24]) * (1 - t) + np.array([128, 102, 76]) * t; C = C * (1 + noise(H, W, 60, 50, 6)[..., None] * .07); g = np.clip(noise(H, W, 34, 30, 7) - .9, 0, 1)[..., None] * .35; C = C * (1 - g) + np.array([104, 108, 72]) * g
    else:                   # elderwood: silver, twisted grain, moss in the folds
        s = x + y * .30 + noise(H, W, 60, 30, 11) * 13; c = np.sin(s * 2 * math.pi * 10 / W) * .5 + np.sin(s * 2 * math.pi * 23 / W + noise(H, W, 30, 12, 12) * 1.4) * .3; h = .55 + c * .45 + noise(H, W, 10, 2, 13) * .08 + noise(H, W, 1.2, 1.2, 14) * .03
        k = np.exp(-(((x - 300) / 34.) ** 2 + ((y - 380) / 52.) ** 2)); h = h * (1 - k) + k * (.35 + .4 * np.sin(np.hypot((x - 300) / 34., (y - 380) / 52.) * 9))      # a burl
        t = np.clip(h, 0, 1.15)[..., None]; C = np.array([48, 46, 48]) * (1 - t) + np.array([158, 152, 142]) * t; C = C * (1 + noise(H, W, 60, 40, 15)[..., None] * .06); g = np.clip(noise(H, W, 26, 22, 16) * .8 + (.55 - h) * 1.1 - .25, 0, 1)[..., None] * .75; C = C * (1 - g) + np.array([74, 96, 58]) * (.8 + .4 * t) * g
    gy, gx = np.gradient(gaussian_filter(h, 1., mode='wrap')); n = np.dstack([-gx * 7, -gy * -7, np.ones_like(h)]); n /= np.linalg.norm(n, axis=2, keepdims=True)
    return Image.fromarray(C.clip(0, 255).astype('u1')), Image.fromarray(((n * .5 + .5) * 255).astype('u1'))
def leaves(kind, S=1024, Q=2):
    im = Image.new('RGBA', (S * Q, S * Q)); d = ImageDraw.Draw(im); r = np.random.default_rng(31 if kind == 'hard' else 32); C = S * Q // 2
    pal = {'hard': [(96, 112, 38), (116, 122, 40), (134, 120, 42), (150, 112, 38), (82, 104, 36)], 'elder': [(98, 132, 112), (122, 152, 132), (84, 118, 106), (142, 168, 146), (104, 126, 92)]}[kind]
    def leaf(x, y, a, l, col):
        ca, sa = math.cos(a), math.sin(a)
        if kind == 'hard': pr = [(0, 0), (.14, .13), (.22, .10), (.36, .25), (.44, .17), (.60, .29), (.70, .18), (.84, .20), (1, 0)]     # lobed
        else: pr = [(0, 0), (.2, .10), (.45, .15), (.75, .09), (1, 0)]                                                              # lance
        up = [(x + l * (u * ca - v * sa), y + l * (u * sa + v * ca)) for u, v in pr]; dn = [(x + l * (u * ca + v * sa), y + l * (u * sa - v * ca)) for u, v in pr[::-1]]
        lt = tuple(min(255, int(q * 1.16)) for q in col); d.polygon(up + dn, fill=col + (255,)); d.polygon(up + [(x, y)], fill=lt + (255,)); d.line([(x, y), (x + l * ca * .96, y + l * sa * .96)], fill=tuple(int(q * .72) for q in col) + (255,), width=max(2, int(l * .025)))
    for row in (0, 1):
        for cl in (0, 1):
            ox, oy = cl * C, row * C; k = 1 if row == 0 else .60; n = 150 if kind == 'hard' else 190; tw = (int(78 * k), int(58 * k), int(38 * k), 255)
            if kind == 'hard':      # a round spray: twigs from the middle, leaves in three layers
                for b in range(9): a = b * .698 + r.uniform(-.2, .2); L = C * r.uniform(.30, .42); d.line([(ox + C / 2, oy + C / 2), (ox + C / 2 + L * math.cos(a), oy + C / 2 + L * math.sin(a))], fill=tw, width=5 * Q)
                for i in range(n):
                    q = 1 - i / n; a = r.uniform(0, 6.283); R = C * .36 * math.sqrt(r.random()) if i > n * .45 else C * .36 * r.uniform(.6, 1.); x, y = ox + C / 2 + R * math.cos(a), oy + C / 2 + R * math.sin(a); s = (.66 + .42 * i / n) * k * r.uniform(.88, 1.1); c = pal[r.integers(0, 5)]; leaf(x, y, a + r.uniform(-.9, .9), C * r.uniform(.10, .15), tuple(int(min(255, v * s)) for v in c))
            else:                   # hanging strands
                for b in range(9):
                    x0 = ox + C * (.12 + .095 * b) + r.uniform(-9, 9) * Q; L = C * r.uniform(.62, .93) * (1 - abs(b - 4) * .05); y0 = oy + C * .03; ph = r.uniform(0, 6); X = lambda t: x0 + math.sin(t * 4 + ph) * C * .022; d.line([(X(t), y0 + L * t) for t in np.linspace(0, 1, 14)], fill=tw, width=3 * Q)
                    for i in range(24): t = i / 23; s = r.uniform(.8, 1.12) * k * (.82 + .3 * t); c = pal[r.integers(0, 5)]; leaf(X(t), y0 + L * t, 1.571 + (1 if i % 2 else -1) * r.uniform(.35, 1.0), C * r.uniform(.085, .125) * (1 - .3 * t), tuple(int(min(255, v * s)) for v in c))
    im = im.resize((S, S), Image.LANCZOS); a = np.asarray(im).copy(); al = a[..., 3]; ix = distance_transform_edt(al < 200, return_distances=False, return_indices=True); a[..., :3] = a[ix[0], ix[1], :3]; return Image.fromarray(a)     # colour runs on under the edges
# ------------------------------------------------------------------ trees
def hardwood():
    r = np.random.default_rng(21); B, L = Mesh(), Mesh(); H = 168; t = np.linspace(0, 1, 9); path = np.c_[np.sin(t * 2.6) * 7, np.sin(t * 3.7 + 1) * 5 - 4, -26 + t * (H + 26)]; rad = np.interp(t, [0, .12, .2, .35, .8, 1], [31, 25, 19.5, 16.5, 15, 13.5])
    tube(B, path, rad, 10, urep=1, shape=lambda q, l: 1 + .17 * math.cos(q * 5 + .6) * max(0, 1 - l / 60) + .035 * math.sin(q * 3 + l * .03))
    cen, R = np.array([4, 0, 292.]), np.array([165, 160, 125.]); ends = []
    for i in range(6):
        a = i * 1.047 + r.uniform(-.25, .25); z = H - 8 - 30 * (i % 3) * .8 if i else H - 4; k = np.interp(z, path[:, 2], np.arange(9)); p = np.array([np.interp(k, np.arange(9), path[:, c]) for c in range(3)]); el = (.55, .85, 1.05)[i % 3]; l = r.uniform(120, 150)
        P, d = curve(p, (math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el)), l, 5, r, .13, .05); tube(B, P, np.linspace(10.5, 4.6, 6), 6, urep=1); ends.append(P[-1])
        for s in (2, 3, 4):
            b = U(d + r.normal(size=3) * .75 + [0, 0, .15]); Q, _ = curve(P[s], b, r.uniform(50, 84), 3, r, .15, .04); tube(B, Q, np.linspace(5.2 - s * .5, 1.6, 4), 4); ends += [Q[-1], Q[2]]
    P, d = curve(path[-1] - [0, 0, 4], (.1, 0, 1), 150, 5, r, .12); tube(B, P, np.linspace(13, 4, 6), 7); ends += [P[-1], P[4], P[3]]
    for p in ends:
        q = np.linalg.norm((p - cen) / R); cluster(L, p, r.uniform(104, 124), 5 if q > .55 else 3, r, cen, R, q < .62)
    for k in range(30):     # fill the outline so that the crown is round and closed
        z = 1 - 1.55 * (k + .5) / 30; a = k * 2.4; s = math.sqrt(max(0, 1 - z * z)); cluster(L, cen + R * [s * math.cos(a), s * math.sin(a), z] * r.uniform(.74, .92), r.uniform(100, 122), 4, r, cen, R, False)
    return B, L
def elderwood():
    r = np.random.default_rng(23); B, L = Mesh(), Mesh(); H = 235; t = np.linspace(0, 1, 13); path = np.c_[np.sin(t * 4.2) * 15 * t, np.cos(t * 3.6) * 13 * t - 5 * t, -30 + t * (H + 30)]; rad = np.interp(t, [0, .1, .17, .27, .5, .85, 1], [42, 33, 25, 20.5, 19, 17.5, 18.5])
    fl = lambda q, l: 1 + .24 * math.cos(q * 4 + l * .021) * max(.30, 1 - l / 95) + .07 * math.cos(q * 7 - l * .035)     # twisted flutes, running out into roots
    tube(B, path, rad, 14, vlen=230., shape=fl)
    for i in range(5):      # roots
        a = i * 1.257 + .3; P = [np.array([math.cos(a) * s, math.sin(a) * s, z]) for s, z in ((10, 34), (30, 12), (52, 0), (76, -14))]; P = [p + [*(r.normal(size=2) * 4), 0] for p in P]; tube(B, P, [13, 10.5, 7, 3], 6)
    cen, R = np.array([0, 0, 392.]), np.array([205, 200, 150.]); ends = []
    for i in range(7):
        a = i * .8976 + r.uniform(-.2, .2); z = H - 6 - (i % 3) * 26; p = np.array([np.interp(z, path[:, 2], path[:, 0]), np.interp(z, path[:, 2], path[:, 1]), z]); el = (.35, .75, 1.0)[i % 3]; l = r.uniform(165, 205)
        P, d = curve(p, (math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el)), l, 7, r, .24, .10); tube(B, P, np.linspace(13.5, 4.4, 8), 7, vlen=230.); ends.append(P[-1])
        for s in (3, 4, 5, 6):
            b = U(d + r.normal(size=3) * .85 + [0, 0, .2]); Q, _ = curve(P[s], b, r.uniform(60, 100), 4, r, .24, .05); tube(B, Q, np.linspace(6.2 - s * .5, 1.5, 5), 4); ends += [Q[-1], Q[2]]
    P, d = curve(path[-1] - [0, 0, 5], (-.1, .1, 1), 200, 6, r, .2, .05); tube(B, P, np.linspace(17, 4, 7), 8, vlen=230.); ends += [P[-1], P[5], P[4]]
    for p in ends: q = np.linalg.norm((p - cen) / R); cluster(L, p - [0, 0, 22], r.uniform(118, 142), 4 if q > .55 else 3, r, cen, R, q < .6, .72)
    for k in range(38):
        z = 1 - 1.35 * (k + .5) / 38; a = k * 2.4; s = math.sqrt(max(0, 1 - z * z)); cluster(L, cen + R * [s * math.cos(a), s * math.sin(a), z] * r.uniform(.70, .93) - [0, 0, 18], r.uniform(112, 140), 4, r, cen, R, False, .72)
    return B, L
def save(fn, name, B, L, tb, tn, tl):
    sw = lambda A: A[:, [1, 2, 0]]; bl, V, A, M, o = b'', [], [], [], 0
    def put(b, tgt=None):
        nonlocal bl; v = dict(buffer=0, byteOffset=len(bl), byteLength=len(b)); tgt and v.update(target=tgt); V.append(v); bl += b + b'\0' * (-len(b) % 4); return len(V) - 1
    for k, m in enumerate((B, L)):
        P, N, T, I = m.arr(); P = (sw(P) / 30).astype('<f4'); f = lambda b, c, t, n, **q: (A.append(dict(bufferView=b, componentType=c, type=t, count=n, **q)), len(A) - 1)[1]
        M.append(dict(attributes=dict(POSITION=f(put(P.tobytes(), 34962), 5126, 'VEC3', len(P), min=P.min(0).tolist(), max=P.max(0).tolist()), NORMAL=f(put(sw(N).astype('<f4').tobytes(), 34962), 5126, 'VEC3', len(N)), TEXCOORD_0=f(put(T.astype('<f4').tobytes(), 34962), 5126, 'VEC2', len(T))), indices=f(put(I.astype('<u4').tobytes(), 34963), 5125, 'SCALAR', I.size), material=k)); print(name, 'bark' if not k else 'leaves', len(P), 'verts', len(I), 'tris')
    def img(i, fmt, **q): b = io.BytesIO(); i.save(b, fmt, **q); return put(b.getvalue())
    im = [dict(bufferView=img(tb, 'JPEG', quality=90), mimeType='image/jpeg', name=name + '_bark'), dict(bufferView=img(tn, 'JPEG', quality=92), mimeType='image/jpeg', name=name + '_bark_norm'), dict(bufferView=img(tl, 'PNG'), mimeType='image/png', name=name + '_leaves')]
    mats = [dict(name=name + '_bark', pbrMetallicRoughness=dict(baseColorTexture=dict(index=0), metallicFactor=0, roughnessFactor=1), normalTexture=dict(index=1)), dict(name=name + '_leaves', doubleSided=True, alphaMode='MASK', alphaCutoff=.5, pbrMetallicRoughness=dict(baseColorTexture=dict(index=2), metallicFactor=0, roughnessFactor=1))]
    j = dict(asset=dict(version='2.0', generator='tremor trees'), scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0, name=name)], meshes=[dict(name=name, primitives=M)], materials=mats, textures=[dict(source=i, sampler=0) for i in range(3)], samplers=[dict(magFilter=9729, minFilter=9987)], images=im, accessors=A, bufferViews=V, buffers=[dict(byteLength=len(bl))])
    J = json.dumps(j, separators=(',', ':')).encode(); J += b' ' * (-len(J) % 4); open(fn, 'wb').write(struct.pack('<4sII', b'glTF', 2, 28 + len(J) + len(bl)) + struct.pack('<I4s', len(J), b'JSON') + J + struct.pack('<I4s', len(bl), b'BIN\0') + bl); print(fn, os.path.getsize(fn))
if __name__ == '__main__':
    O = sys.argv[1] + '/'
    save(O + 'tree_hardwood.glb', 'hardwood', *hardwood(), *bark('hard'), leaves('hard')); save(O + 'tree_elderwood.glb', 'elderwood', *elderwood(), *bark('elder'), leaves('elder'))
