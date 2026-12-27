"""models/barrel.glb from scratch (2026-12-27): 24 sides, four iron hoops, sunk lids. 1152 triangles, one 1024x512 texture.
   python make_barrel.py ../../../models/barrel.glb
Same size and place as the old one (1 m high, 0.96 m across, standing on the origin), so every barrel in the maps fits."""
import os, sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as G
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '../monsters'))
from glbkit import Glb
N = 24; H = .995; R0 = .375; R1 = .470; W, TH = 1024, 512
# texture: staves on the left 3/4 (u round the barrel, v up), lid top right, iron bottom right
rad = lambda y: R0 + (R1 - R0) * (1 - (2 * y / H - 1) ** 2) ** .85


def texture():
    r = np.random.default_rng(7); im = np.zeros((TH, W, 3)); n = lambda s, w=768, h=512: (lambda a: a / a.std())(G(r.standard_normal((h, w)), s, mode='wrap'))
    # staves: 24 of uneven tone, long grain, dark seams
    x = np.arange(768); st = 768 / 24; k = (x // st).astype(int); f = (x % st) / st; tone = (r.uniform(.80, 1.10, 24))[k]; hue = r.uniform(-1, 1, 24)[k]
    base = np.array([124, 84, 50.]) * tone[None, :, None] * (1 + np.array([.05, 0, -.05]) * hue[None, :, None]); off = (r.integers(0, 512, 24))[k]; gr = n((26, .9)); gr = gr[(np.arange(512)[:, None] + off[None]) % 512, x[None]]; fine = n((9, .6))
    c = base * (1 + .115 * gr + .05 * fine)[..., None]; seam = np.minimum(f, 1 - f) * st; c *= (1 - .72 * np.exp(-(seam / 1.1) ** 2) - .16 * np.exp(-(seam / 4.5) ** 2))[None, :, None]; c *= (1 + .07 * np.exp(-((seam - 3.4) / 1.2) ** 2))[None, :, None]
    for _ in range(16):      # knots
        a, b = r.integers(0, 768), r.integers(30, 480); yy, xx = np.mgrid[:512, :768]; d = np.hypot((xx - a) / 3.0, (yy - b) / 5.5); c *= (1 - .45 * np.exp(-d ** 2))[..., None]
    v = np.arange(512) / 511; dirt = 1 - .34 * np.exp(-((1 - v) / .10) ** 2) - .12 * np.exp(-(v / .05) ** 2); c *= dirt[:, None, None]; wet = np.clip(n((30, 22)) * .5, -1, 1); c *= (1 + .06 * wet)[..., None]
    for y in (.115, .30, .70, .885): c *= (1 - .42 * np.exp(-((v - y) / .040) ** 2))[:, None, None]      # shadow and rust stains round the hoops
    im[:, :768] = c
    # lid: planks across a disc
    yy, xx = np.mgrid[:256, :256]; q = xx / 256 * 7; kk = q.astype(int); f = q % 1; t = r.uniform(.82, 1.08, 8)[kk]; g = n((22, .9), 256, 256); l = np.array([134, 94, 58.]) * t[..., None] * (1 + .10 * g)[..., None]; s = np.minimum(f, 1 - f) * 256 / 7; l *= (1 - .75 * np.exp(-(s / 1.2) ** 2) - .12 * np.exp(-(s / 5) ** 2))[..., None]
    d = np.hypot(xx - 127.5, yy - 127.5) / 128; l *= (1 - .55 * np.exp(-((d - .97) / .10) ** 2) - .06 * np.clip(n((26, 26), 256, 256), -1, 1.5))[..., None]; b = np.hypot(xx - 128, yy - 176); l = np.where((b < 9)[..., None], np.array([74, 50, 32.]) * (1.1 - .3 * (b / 9))[..., None], l * (1 - .5 * np.exp(-((b - 9) / 2.) ** 2))[..., None])
    im[:256, 768:] = l
    # iron
    i = np.array([84, 84, 88.]) * (1 + .09 * n((3, 14), 256, 256) + .05 * n((1, 1), 256, 256))[..., None]; ru = np.clip(n((8, 12), 256, 256) - .7, 0, 1.4) / 1.4; i = i * (1 - .62 * ru)[..., None] + np.array([112, 64, 36.]) * (.62 * ru)[..., None]; e = np.minimum(yy, 255 - yy) / 128; i *= (1.16 - .40 * np.exp(-(e / .10) ** 2))[..., None]
    im[256:, 768:] = i; return Image.fromarray(im.clip(0, 255).astype(np.uint8))


V, NR, UV, T = [], [], [], []


def strip(rows, u, flat=False):
    """rows: (radius, y, normal (r, y), v); smooth round the barrel"""
    b = len(V); a = np.linspace(0, 2 * np.pi, N + 1)
    for r, y, n, v in rows:
        n = np.array(n, float); n /= np.linalg.norm(n)
        for i, q in enumerate(a): V.append((r * np.sin(q), y, r * np.cos(q))); NR.append((n[0] * np.sin(q), n[1], n[0] * np.cos(q))); UV.append((u(i / N), v))
    for k in range(len(rows) - 1):
        for i in range(N): p = b + k * (N + 1) + i; T.extend([[p, p + 1, p + N + 2], [p, p + N + 2, p + N + 1]])


def build(out):
    st = lambda f: .003 + f * .744; ys = np.linspace(0, H, 9); rows = []
    for y in ys: d = (rad(min(H, y + .01)) - rad(max(0, y - .01))) / .02 if 0 < y < H else (rad(.05) - rad(0)) / .05 * (1 if y == 0 else -1); rows.append((rad(y), y, (1, -d), 1 - y / H * .996 - .002))
    strip(rows, st)
    rim = .032
    strip([(R0, H, (0, 1), .004), (R0 - rim, H, (0, 1), .06)], st); strip([(R0 - rim, H, (-1, 0), .06), (R0 - rim, H - .045, (-1, 0), .13)], st)      # rim, inside of the rim
    strip([(R0 - rim, 0.002, (0, -1), .94), (R0, 0, (0, -1), .996)], st)
    for y, s in ((H - .045, 1), (.002, -1)):      # lids
        b = len(V); V.append((0, y, 0)); NR.append((0, s, 0)); UV.append((.875, .25))
        for q in np.linspace(0, 2 * np.pi, N, endpoint=False): V.append((np.sin(q) * (R0 - rim), y, np.cos(q) * (R0 - rim))); NR.append((0, s, 0)); UV.append((.875 + .1235 * np.sin(q), .25 - .247 * np.cos(q)))
        T.extend([[b, b + 1 + i, b + 1 + (i + 1) % N] if s > 0 else [b, b + 1 + (i + 1) % N, b + 1 + i] for i in range(N)])
    for yc in (.115, .30, .70, .885):      # hoops, following the curve
        y0, y1 = H * yc - .026, H * yc + .026; o = .010; iu = lambda f: .7505 + (f * 1.0 * .249); d = (rad(y1) - rad(y0)) / (y1 - y0)
        strip([(rad(y0) + .001, y0, (.2, -1), .985), (rad(y0) + o, y0, (.2, -1), .96)], iu); strip([(rad(y0) + o, y0, (1, -d), .975), (rad(y1) + o, y1, (1, -d), .525)], iu); strip([(rad(y1) + o, y1, (.2, 1), .54), (rad(y1) + .001, y1, (.2, 1), .515)], iu)
    v = np.array(V, np.float32); n = np.array(NR, np.float32); t = np.array(T); f = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]); w = (f * n[t].mean(1)).sum(1) < 0; t[w] = t[w][:, ::-1]
    g = Glb(); m = g.material(g.texture(texture(), 'barrel', 92), 'barrel_mat', .9)
    g.j['materials'][m]['doubleSided'] = False
    g.j.update({'meshes': [{'name': 'barrel', 'primitives': [{'attributes': {'POSITION': g.add(v, 'VEC3'), 'NORMAL': g.add(n, 'VEC3'), 'TEXCOORD_0': g.add(np.array(UV, np.float32), 'VEC2')}, 'indices': g.add(t.reshape(-1, 1).astype(np.uint16), 'SCALAR', 34963), 'material': m}]}], 'nodes': [{'name': 'barrel', 'mesh': 0}], 'scenes': [{'nodes': [0]}], 'scene': 0})
    g.save(out); print('triangles', len(t), 'vertices', len(v), 'bytes', os.path.getsize(out))


if __name__ == '__main__': build(sys.argv[1])
