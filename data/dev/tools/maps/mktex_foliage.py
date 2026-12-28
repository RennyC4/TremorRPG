"""Leaf cards for the great trees and the ivy (2026-12-27):  {tr_leafd  a loose spray of leaves on twigs, no round outline   {tr_ivyt  a ragged
tuft of ivy, for the places where a curtain of {tr_ivy starts.   python mktex_foliage.py <textures folder>"""
import sys, math, numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter as blur
D = sys.argv[1] + '/'; N = 1024
def spray(name, seed, tw, n, size, cols, bg, sat, br):
    """tw: twigs as (x, y, angle, length); n leaves sit along them, the outer ones lighter and later"""
    r = np.random.default_rng(seed); K = 2; im = Image.new('RGBA', (N * K, N * K), (0, 0, 0, 0)); d = ImageDraw.Draw(im); cols = np.array(cols, float)
    L = []
    for x, y, a, l in tw:
        P = [(x, y)]
        for k in range(12): a += r.normal(0, .10); x += math.cos(a) * l / 12; y += math.sin(a) * l / 12; P.append((x, y))
        d.line([(p * K, q * K) for p, q in P], fill=(66, 50, 32, 255), width=7 * K, joint='curve')
        for k in range(int(n * l / sum(t[3] for t in tw))):
            u = r.random() ** .75; i = min(11, int(u * 12)); f = u * 12 - i; p = np.array(P[i]) * (1 - f) + np.array(P[i + 1]) * f; s = r.choice((-1, 1)); w = a + s * r.uniform(.35, 1.45); q = r.uniform(.0, 1.) * (1.15 - .55 * u) * size * 2.6; L.append((u + r.uniform(-.35, .35), p[0] + math.cos(w) * q, p[1] + math.sin(w) * q, w + r.normal(0, .3), size * r.uniform(.70, 1.2)))
    L.sort()
    for z, x, y, a, s in L:
        t = np.clip(z * .62 + .22 + r.uniform(-.16, .16), 0, .999) * (len(cols) - 1); i = int(t); c = cols[i] * (1 - t + i) + cols[i + 1] * (t - i); g = c.mean(); c = (g + (c - g) * sat) * br
        Q = [((x + s * (u * math.cos(a) - w * math.sin(a))) * K, (y + s * (u * math.sin(a) + w * math.cos(a))) * K) for u, w in ((-1, 0), (-.6, .30), (-.05, .43), (.5, .27), (1, 0), (.5, -.27), (-.05, -.43), (-.6, -.30))]
        d.polygon(Q, fill=(*c.astype(int), 255)); d.polygon(Q[:5], fill=(*np.clip(c * 1.20, 0, 255).astype(int), 255)); d.line([Q[0], Q[4]], fill=(*(c * .70).astype(int), 255), width=2 * K)
    a = np.asarray(im.resize((N, N), Image.LANCZOS)).astype(np.float32); m = a[..., 3] / 255; f = a[..., :3].copy(); f[m < .5] = bg      # the colour under the holes, so that no dark or white rim shows
    for _ in range(6): b = np.dstack([blur(f[..., q] * m, 5) for q in range(3)]) / np.maximum(blur(m, 5), 1e-3)[..., None]; f = np.where((m > .6)[..., None], a[..., :3], np.where((blur(m, 5) > .01)[..., None], b, bg))
    Image.fromarray(np.dstack([np.clip(f, 0, 255), np.clip(m, 0, 1) * 255]).astype(np.uint8), 'RGBA').save(D + name + '.png'); print(name, 'covers %.0f%%' % (100 * (m > .5).mean()))
r = np.random.default_rng(5); T = []
for k in range(30): a = k * 2.39996 + r.uniform(-.25, .25); q = 255 * math.sqrt((k + .5) / 30); T.append((512 + q * math.cos(a), 512 + q * math.sin(a), a + r.uniform(-.5, .5), r.uniform(150, 250)))
spray('{tr_leafd', 6, T, 1500, 31, [(24, 44, 17), (48, 84, 29), (88, 130, 47), (136, 168, 74)], (44, 74, 27), .80, .90)
r = np.random.default_rng(8); T = []
for k in range(34): x = 110 + 800 * ((k * .618) % 1); y = 512 + r.normal(0, 120); T.append((x, y, r.choice((0, math.pi)) + r.uniform(-1.1, 1.1), r.uniform(120, 230)))
spray('{tr_ivyt', 9, T, 1250, 27, [(24, 46, 20), (46, 82, 33), (78, 116, 49)], (38, 66, 27), .80, .95)
