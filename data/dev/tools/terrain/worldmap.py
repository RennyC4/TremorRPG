"""The world map (client/cl_worldmap.qc): paints data/gfx/worldmap.jpg from the real terrain and data/gfx/worldmap_land.txt, which cells hold land.
python worldmap.py            needs numpy, scipy, Pillow. Run it again whenever the land changes.
The picture covers x -32768..65536, y -32768..32768, north (y+) up. A cell is 1024 units: 96 x 64 of them, WM_* in sh_worldmap.qc."""
import os, sys, zlib, numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as gf, zoom, distance_transform_edt as edt
HERE = os.path.dirname(os.path.abspath(__file__)); D = os.path.normpath(os.path.join(HERE, '..', '..', '..')) + '/'
sys.path.insert(0, os.path.join(HERE, '..', 'grass')); import grass_bake as gb
W, H = 3072, 2048  # 32 units a pixel
secs, _ = gb.load_sections(gb.DataFS(D), 'world', 1024)
a = np.asarray(Image.open(D + 'textures/tremor_grass_height.png').convert('RGB')).astype(float)
h = (a[..., 0] * 256 + a[..., 1]) / 8 - 2048          # [y][x], 64 units
has = np.zeros((64, 96), bool)
col = np.zeros((H, W, 3)); cache = {}
def avg(t):
    if t not in cache:
        c = None
        for e in ('.jpg', '.png', '.tga'):
            for p in (D + 'textures/' + os.path.basename(t) + e, D + t + e, D + 'textures/' + t + e):
                if c is None and t and os.path.exists(p): c = np.asarray(Image.open(p).convert('RGB').resize((8, 8), Image.BOX)).reshape(-1, 3).mean(0)
        if c is None: print('no picture for', repr(t))
        cache[t] = c if c is not None else np.array([120., 110, 90])
    return cache[t]
for (rx, ry), s in secs.items():
    i, j = rx + 32, ry + 32
    if not (0 <= i < 96 and 0 <= j < 64): continue
    has[j, i] = True
    w = np.clip(s.weights, 0, 1).reshape(4, 32, 2, 32, 2).mean((2, 4)); w /= np.maximum(w.sum(0), 1e-3)
    c = sum(w[k][..., None] * avg(s.texname[k]) for k in range(4))
    if s.colours is not None: c = c * np.clip(zoom(s.colours[..., :3], (32 / 17, 32 / 17, 1), order=1), 0, 1.6)
    col[j * 32:j * 32 + 32, i * 32:i * 32 + 32] = c
print({k: v.round() for k, v in cache.items()})
z = zoom(h, 2, order=1); z = gf(z, 1.0); water = z < 4
out = ~np.kron(has, np.ones((32, 32), bool)); water |= out
# ink and paint: the ground's own colours, pulled to parchment, with light from the north west
col = gf(col, (2, 2, 0)); lum = col.mean(-1, keepdims=True); chroma = np.abs(col - lum).max(-1, keepdims=True); col = lum + (col - lum) * (1.35 - .75 * np.clip(chroma / 30 * (col[..., 1:2] > col[..., 2:3] * 1.5), 0, 1))
col = col / np.maximum(col.mean(-1, keepdims=True), 1) * (90 + 62 * np.tanh((lum - 75) / 55) + 42)
gy, gx = np.gradient(gf(z, 1.6), 32.); sh = np.clip(.5 + (gx * .8 - gy * .8) * .55, 0, 1)
big = gf(z, 7); gy, gx = np.gradient(big, 32.); sh = .55 * sh + .45 * np.clip(.5 + (gx - gy) * .6, 0, 1)
par = np.array([222., 200, 158])
land = (.72 * col + .28 * par) * (.45 + 1.1 * sh[..., None])
rng = np.random.default_rng(5); noise = sum(gf(rng.standard_normal((H, W)), s) * s * k for s, k in ((1.2, 1.), (6, 1.2), (40, 1.6)))
noise /= noise.std()
d = edt(water); deep = np.exp(-d / 26)
sea = np.array([92., 118, 122]) * (1 - deep[..., None]) + np.array([150., 168, 156]) * deep[..., None]
for r in (9, 19, 31): sea *= 1 - .20 * np.exp(-((d - r) / 1.1) ** 2)[..., None] * (1 - r / 50)   # ripples along the coast, as on old charts
img = np.where(water[..., None], sea, land)
con = np.abs((z / 220) % 1 - .5) > .5 - np.clip(np.hypot(*np.gradient(z)) / 220 * .55, 0, .25)
img = np.where((con & ~water)[..., None], img * .86, img)
edge = np.exp(-(np.where(water, d, edt(~water)) / 1.5) ** 2); img = img * (1 - .62 * edge[..., None]) + np.array([54., 38, 24]) * .62 * edge[..., None]
img = np.clip(img * (1 + .045 * noise[..., None]), 0, 255).astype(np.uint8)[::-1]
os.makedirs(D + 'gfx', exist_ok=True); Image.fromarray(img).save(D + 'gfx/worldmap.jpg', quality=88)
cell = (~water).reshape(64, 32, 96, 32).mean((1, 3)) > .12
open(D + 'gfx/worldmap_land.txt', 'w').write('\n'.join(''.join('1' if v else '0' for v in r) for r in cell) + '\n')   # row 0 = the south
print('land cells', cell.sum(), os.path.getsize(D + 'gfx/worldmap.jpg') // 1024, 'KB')
if len(sys.argv) > 1: Image.fromarray(img).resize((1536, 1024), Image.LANCZOS).save(sys.argv[1])
