#!/usr/bin/env python3
"""The pictures of sitting by a bonfire (client/cl_rest.qc): the screen smoulders like the edge of a page in the fire.
gfx/rest_char0..6.png   the burnt edge, further in with every number (drawn with its alpha)
gfx/rest_glow0..6.png   the embers along it (added to the picture)
gfx/rest_ring.png       the ring of sparks that runs out from the fire      gfx/rest_ash.png   one flake
Plain pictures on purpose, no program of their own: they look the same in OpenGL and in Vulkan, and nothing has to be compiled.
python3 rest.py      needs numpy, scipy, Pillow"""
import os, numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as gf, zoom
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../gfx/'); W, H, N = 1024, 576, 7; R = np.random.default_rng(11)
sm = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((v - a) / (b - a), 0, 1))
def fbm(scale, oct_=5):
    o = 0; w = 0
    for k in range(oct_):
        s = max(2, scale / 2 ** k); n = R.standard_normal((int(H / s) + 5, int(W / s) + 5)); a = .55 ** k; o = o + a * zoom(n, (s, s), order=3)[int(s):int(s) + H, int(s):int(s) + W]; w += a
    return o / w
def main():
    y, x = np.mgrid[0:H, 0:W].astype(float); dx, dy = np.minimum(x, W - 1 - x), np.minimum(y, H - 1 - y); d = (np.maximum(dx, 1) ** -3. + (np.maximum(dy, 1) * 1.15) ** -3.) ** (-1 / 3.)      # distance from the rim, round in the corners
    corner = np.exp(-((dx / 300) ** 2 + (dy / 220) ** 2)); big, mid, fine = fbm(170, 4), fbm(46, 4), fbm(9, 3); f = d - 42 * big - 20 * mid - 4 * fine - 60 * corner; vein = np.abs(fbm(34, 3)); hot = np.clip(.55 + .55 * fbm(90, 3), .08, 1.15)
    for k in range(N):
        e = -26 + k * 15.5; t = f - e                                                 # below 0: burnt
        a = sm(5, -9, t) * .93 + .34 * sm(75, 0, t) * (t > -9); a = np.clip(a, 0, .95)  # char, and the browned paper in front of it
        brown = sm(-4, 26, t); c = np.stack([18 + 40 * brown, 12 + 18 * brown, 9 + 5 * brown], -1) + (3 * mid)[..., None]; c = np.round(c / 3) * 3
        Image.fromarray(np.dstack([np.clip(c, 0, 255), np.round(a * 127) * 2]).astype('u1'), 'RGBA').save(OUT + f'rest_char{k}.png', optimize=True)
        line = np.exp(-(t / 2.6) ** 2) * hot; halo = np.exp(-(np.clip(t, 0, None) / 24) ** 1.3) * (t > 0) * .30 * hot + np.exp(-(np.clip(-t, 0, None) / 15) ** 1.4) * (t <= 0) * .38 * hot; veins = sm(.10, .0, vein) * sm(-46, -6, t) * (t < 0) * .55 * hot; g = line + halo + veins
        rgb = np.stack([1.35 * g, .62 * g ** 1.45, .20 * g ** 2.2], -1); rgb = rgb + .5 * gf(rgb, (5, 5, 0)); Image.fromarray((np.clip(rgb, 0, 1) * 255).astype('u1')).save(OUT + f'rest_glow{k}.png', optimize=True)
    n = 512; yy, xx = np.mgrid[0:n, 0:n] - n / 2 + .5; r = np.hypot(xx, yy) / (n / 2); th = np.arctan2(yy, xx); wob = sum(np.sin(th * q + R.uniform(0, 6)) * .010 / (i + 1) ** .5 for i, q in enumerate((3, 5, 8, 13, 21))); rr = r - wob
    g = np.exp(-((rr - .80) / .018) ** 2) * (.55 + .45 * np.sin(th * 7 + 1) * np.sin(th * 3)) + .30 * np.exp(-(np.clip(.80 - rr, 0, None) / .16) ** 1.2) * (rr < .80)
    for _ in range(420):
        a, q = R.uniform(0, 2 * np.pi), .80 + R.normal(0, .045); px, py = (q * np.cos(a) + 1) * n / 2, (q * np.sin(a) + 1) * n / 2; s = R.uniform(.7, 2.); x0, y0 = int(px), int(py)
        if 8 < x0 < n - 8 and 8 < y0 < n - 8: Y, X = np.mgrid[y0 - 7:y0 + 8, x0 - 7:x0 + 8]; g[y0 - 7:y0 + 8, x0 - 7:x0 + 8] += R.uniform(.4, 1.1) * np.exp(-((X - px) ** 2 + (Y - py) ** 2) / (2 * s * s))
    g = np.clip(g, 0, 1.3) * sm(1., .93, r); Image.fromarray((np.clip(np.stack([1.2 * g, .58 * g ** 1.4, .20 * g ** 2], -1), 0, 1) * 255).astype('u1')).save(OUT + 'rest_ring.png', optimize=True)
    n = 32; yy, xx = (np.mgrid[0:n, 0:n] - n / 2 + .5) / (n / 2); b = np.hypot(xx * 1.0 + .25 * yy, yy * 1.5) + .16 * np.sin(np.arctan2(yy, xx) * 5 + 1); a = sm(.72, .38, b); Image.fromarray(np.dstack([np.full((n, n), 176 * 1.), np.full((n, n), 166.), np.full((n, n), 156.), a * 255]).astype('u1'), 'RGBA').save(OUT + 'rest_ash.png')
if __name__ == '__main__': main()
