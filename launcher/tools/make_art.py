#!/usr/bin/env python3
"""
Bakes the launcher's pictures (launcher/art) from the game's own art. Needs Python 3 with numpy, Pillow and scipy.

    python launcher/tools/make_art.py            (from the repo root)

Everything is drawn at twice the launcher's 1040 x 620 layout, so it stays sharp up to 200% Windows scaling.
The numbers here (PANEL, PLAY, BAR ...) must match src/Ui.cs.
"""
import os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageChops
from scipy import ndimage as nd
Image.MAX_IMAGE_PIXELS = None
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.environ.get('TREMOR_ROOT', os.path.normpath(os.path.join(HERE, '..', '..')))
TEX = os.path.join(ROOT, 'data', 'textures') + os.sep
OUT = os.environ.get('LAUNCHER_ART', os.path.normpath(os.path.join(HERE, '..', 'art'))) + os.sep
K = 2
W, H = 1040 * K, 620 * K
PANEL = (24, 140, 600, 500)         # outer edge of the gold frame, layout units
BAR = (40, 550, 742, 568)
PLAY = (776, 508, 1016, 598)

def f(a): return np.asarray(a, np.float32) / 255
def im(a): return Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8))
def noise(h, w, seed, beta=1.7, lo=2, hi=400, wrapx=True):
    fy, fx = np.meshgrid(np.fft.fftfreq(h) * h, np.fft.fftfreq(w) * w * h / w, indexing='ij'); r = np.hypot(fx, fy); r[0, 0] = 1
    a = r ** (-beta / 2 - .5) * (r >= lo) * np.exp(-(r / hi) ** 2)
    v = np.fft.ifft2(np.fft.fft2(np.random.default_rng(seed).standard_normal((h, w))) * a).real
    return (v - v.mean()) / v.std()
def sm(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def cracks(h, w, seed, n, width=3.):
    """distance to the borders between random cells: glowing lava cracks"""
    r = np.random.default_rng(seed); P = np.c_[r.random(n) * w, r.random(n) * h]; P = np.concatenate([P, P + [w, 0], P - [w, 0]])
    from scipy.spatial import cKDTree
    y, x = np.mgrid[0:h, 0:w].astype(np.float32); x = x + noise(h, w, seed + 1, 1.6, 2, 60) * 5; y = y + noise(h, w, seed + 2, 1.6, 2, 60) * 5
    d, _ = cKDTree(P).query(np.stack([x.ravel(), y.ravel()], 1), k=2); e = (d[:, 1] - d[:, 0]).reshape(h, w)
    return np.exp(-(e / width) ** 2), np.exp(-e / (width * 5))
LAVA = np.array([(26, 8, 4), (120, 26, 6), (226, 84, 12), (255, 176, 52), (255, 244, 190)], np.float32) / 255
def lava(v):
    v = np.clip(v, 0, 1) * 4; i = np.minimum(v.astype(int), 3); t = (v - i)[..., None]; return LAVA[i] * (1 - t) + LAVA[i + 1] * t

def nineslice(src, w, h, k, cx=300, cy=262, mid=150):
    """the in-game frame at size w x h: corners and the ornaments in the middle of each side keep their shape"""
    s = src.resize((round(src.width * k), round(src.height * k)), Image.LANCZOS); a, b, m = round(cx * k), round(cy * k), round(mid * k)
    xs = [0, a, s.width // 2 - m, s.width // 2 + m, s.width - a, s.width]; ys = [0, b, s.height // 2 - round(62 * k), s.height // 2 + round(62 * k), s.height - b, s.height]
    xd = [0, a, w // 2 - m, w // 2 + m, w - a, w]; hm = round(62 * k); yd = [0, b, h // 2 - hm, h // 2 + hm, h - b, h]
    o = Image.new('RGBA', (w, h))
    for i in range(5):
        for j in range(5):
            if xd[i + 1] <= xd[i] or yd[j + 1] <= yd[j]: continue
            if 0 < i < 4 and 0 < j < 4: continue
            o.paste(s.crop((xs[i], ys[j], xs[i + 1], ys[j + 1])).resize((xd[i + 1] - xd[i], yd[j + 1] - yd[j]), Image.LANCZOS), (xd[i], yd[j]))
    return o

def backdrop():
    src = Image.open(TEX + 'background.jpg').convert('RGB'); ch = round(src.width * H / W); y0 = 120
    a = f(src.crop((0, y0, src.width, y0 + ch)).resize((W, H), Image.LANCZOS))
    y, x = np.mgrid[0:H, 0:W].astype(np.float32); x /= W; y /= H
    a = a ** 1.06 * np.array([.98, 1., 1.04])                                       # a touch colder, so the lava stands out
    a *= (1 - .55 * sm(.62, .1, x) * sm(0, .5, y))[..., None]                       # quiet behind the panel
    a *= (1 - .80 * sm(.74, .93, y))[..., None]                                     # and behind the status row
    a *= (1 - .55 * np.clip(np.hypot((x - .56) * 1.15, (y - .45) * 1.2) * 1.35 - .35, 0, 1) ** 1.4)[..., None]
    a *= (1 - .45 * sm(.10, 0, y))[..., None]
    a *= (1 - .50 * np.exp(-(((x - .49) / .22) ** 4 + ((y - .065) / .075) ** 2)))[..., None]                 # behind the menu
    glow = np.exp(-(((x - .5) / .55) ** 2 + ((y - 1.06) / .17) ** 2)); a += glow[..., None] * np.array([.42, .13, .03]) * .55   # embers below
    return a

def knight(a):
    k = Image.open(TEX + 'logo.png').convert('RGBA').crop((40, 40, 830, 668)); k = k.crop(k.getbbox())
    h = 362 * K; k = k.resize((round(k.width * h / k.height), h), Image.LANCZOS); X, Y = W - k.width + 2 * K, 503 * K - h
    al = np.zeros((H, W), np.float32); rgb = np.zeros((H, W, 3), np.float32); w = min(k.width, W - X); p = f(k)[:, :w]; al[Y:Y + h, X:X + w] = p[..., 3]; rgb[Y:Y + h, X:X + w] = p[..., :3]
    y = np.mgrid[0:H, 0:W][0] / K
    orange = np.clip((rgb[..., 0] - rgb[..., 2]) * 1.8, 0, 1) * al
    sh = nd.gaussian_filter(al, 16 * K); a *= (1 - .72 * np.clip(sh * 1.3, 0, 1))[..., None]        # a dark halo lifts him off the castle
    g = nd.gaussian_filter(orange, 13 * K)[..., None] * np.array([1., .36, .07]) + nd.gaussian_filter(orange, 4 * K)[..., None] * np.array([1., .42, .10]) * .5; a += g * .9
    lit = rgb * np.array([1.02, 1., .97]) + orange[..., None] * np.array([.12, .05, 0])
    lit = lit * (1 - .35 * sm(380, 505, y))[..., None]; al = al * (1 - sm(478, 506, y))
    return a * (1 - al[..., None]) + lit * al[..., None]

def panel():
    """the framed panel as its own picture, 20 units of shadow round it: the fog and the embers pass behind it"""
    M = 20 * K; w, h = [(PANEL[i + 2] - PANEL[i]) * K for i in (0, 1)]; ww, hh = w + 2 * M, h + 2 * M
    p = np.zeros((hh, ww, 4), np.float32); p[M:M + h, M:M + w] = f(nineslice(Image.open(TEX + 'frame.png').convert('RGBA'), w, h, .43))
    in_ = 30 * K; m = np.zeros((hh, ww), np.float32); m[M + in_:M + h - in_, M + in_:M + w - in_] = 1
    sh = np.zeros((hh, ww), np.float32); sh[M + 24 * K:M + h - 12 * K, M + 20 * K:M + w - 20 * K] = 1; sh = nd.gaussian_filter(sh, 9 * K) * .8
    n = noise(hh, ww, 5, 1.5, 2, 500); t = np.clip((np.mgrid[0:hh, 0:ww][0] - M) / h, 0, 1)[..., None]
    fill = np.array([.040, .055, .085]) * (1.15 - .45 * t) * (1 + .10 * n[..., None]) * .95
    ua = np.maximum(m, sh); uc = fill * m[..., None]; al = p[..., 3]; A = al + ua * (1 - al)
    C = (p[..., :3] * al[..., None] + uc * (ua * (1 - al))[..., None]) / np.maximum(A, 1e-3)[..., None]; return Image.fromarray((np.clip(np.dstack([C, A]), 0, 1) * 255 + .5).astype(np.uint8))

def bargroove(a):
    x0, y0, x1, y1 = [v * K for v in BAR]; e = 3 * K; I = Image.new('RGBA', (W, H)); d = ImageDraw.Draw(I)
    def cap(i, c): d.polygon([(x0 - i - 5 * K, (y0 + y1) // 2), (x0 + 6 * K, y0 - i), (x1 - 6 * K, y0 - i), (x1 + i + 5 * K, (y0 + y1) // 2), (x1 - 6 * K, y1 + i), (x0 + 6 * K, y1 + i)], fill=c)
    cap(e + K, (12, 9, 6, 235)); cap(e, (150, 108, 44, 255)); cap(e - K, (226, 184, 92, 255)); cap(e - 2 * K, (74, 50, 18, 255)); cap(0, (9, 9, 13, 255)); I = I.filter(ImageFilter.GaussianBlur(.5))
    p = f(I); return a * (1 - p[..., 3:]) + p[..., :3] * p[..., 3:]

def shape(w, h, c, i):
    I = Image.new('L', (w * 3, h * 3)); q = 3; ImageDraw.Draw(I).polygon([(x * q, y * q) for x, y in ((i + c * .15, h / 2), (c + i * .55, i), (w - c - i * .55, i), (w - i - c * .15, h / 2), (w - c - i * .55, h - i), (c + i * .55, h - i))], fill=255)
    return f(I.resize((w, h), Image.LANCZOS))
def play(state):
    """the big button, without its text. 40 px margin all round for the glow"""
    M = 24 * K; w, h = (PLAY[2] - PLAY[0]) * K, (PLAY[3] - PLAY[1]) * K; c = 24 * K; o = np.zeros((h + 2 * M, w + 2 * M, 4), np.float32)
    outer, gold, lip, inner = [np.pad(shape(w, h, c, i * K), M) for i in (0, 1.6, 7, 9)]; hh, ww = outer.shape; y, x = np.mgrid[0:hh, 0:ww].astype(np.float32); t = np.clip((y - M) / h, 0, 1)
    thin, wide = cracks(hh, ww, 21, 60, 2.6 * K); n = noise(hh, ww, 8, 1.6, 3, 300); heat = {'normal': .72, 'hover': 1., 'down': .85, 'off': .10}[state]
    rock = np.array([.115, .060, .045]) * (1.35 - .7 * t[..., None]) * (1 + .22 * n[..., None]); core = np.exp(-(((x - ww / 2) / (w * .42)) ** 2 + ((y - hh * .56) / (h * .42)) ** 2))
    body = rock + core[..., None] * np.array([.62, .17, .03]) * heat * .95 + lava(np.clip(thin * (.50 + .25 * n) + wide * .2, 0, 1)) * ((thin * .8 + wide * .18) * (.22 + .78 * sm(.50, 1.05, np.hypot((x - ww / 2) / (w * .5), (y - hh / 2) / (h * .62)))))[..., None] * heat
    body *= (1 - .55 * np.exp(-(1 - nd.gaussian_filter(1 - inner, 5 * K)) * 0 - (nd.distance_transform_edt(inner > .5) / (5 * K)) ** 2))[..., None]
    if state == 'off': body = body.mean(2, keepdims=True) * np.array([.86, .92, 1.05]) * .9
    bev = np.clip(np.sin(t * 3.1 + .25), 0, 1); g = np.array([.93, .73, .33]); G = g * (.42 + .75 * bev[..., None] ** 1.5 * (1.15 - t[..., None])) * (1 + .07 * n[..., None]) + np.array([.35, .30, .18]) * np.exp(-((t - .06) / .05) ** 2)[..., None]
    if state == 'hover': G = G * 1.22 + .03
    if state == 'off': G = G.mean(2, keepdims=True) * np.array([.78, .80, .84]) * .62
    rgb = np.zeros((hh, ww, 3), np.float32) + .02; rgb = rgb * (1 - gold[..., None]) + G * gold[..., None]; rgb = rgb * (1 - (lip * .85)[..., None]) + np.array([.10, .055, .02]) * (lip * .85)[..., None]; rgb = rgb * (1 - inner[..., None]) + body * inner[..., None]
    if state == 'down': rgb *= .82
    al = outer; gl = nd.gaussian_filter(outer, 9 * K) * {'normal': .50, 'hover': .85, 'down': .5, 'off': 0}[state]; sh = nd.gaussian_filter(np.roll(outer, 4 * K, 0), 5 * K) * .55
    # glow and shadow under the button
    ua = 1 - (1 - gl * .8) * (1 - sh); uc = (np.array([1., .36, .06]) * (gl * .8)[..., None]) / np.maximum(ua, 1e-3)[..., None]
    A = al + ua * (1 - al); C = (rgb * al[..., None] + uc * (ua * (1 - al))[..., None]) / np.maximum(A, 1e-3)[..., None]; return Image.fromarray((np.clip(np.dstack([C, A]), 0, 1) * 255 + .5).astype(np.uint8))

def logo():
    l = Image.open(TEX + 'logo2.png').convert('RGBA'); w = 236 * K; l = l.resize((w, round(l.height * w / l.width)), Image.LANCZOS).filter(ImageFilter.UnsharpMask(2, 60, 2)); M = 26 * K
    p = np.pad(f(l), ((M, M), (M, M), (0, 0))); al = p[..., 3]; rgb = p[..., :3]; hot = np.clip((rgb[..., 0] - rgb[..., 2] - .22) * 2.2, 0, 1) * al
    sh = np.clip(nd.gaussian_filter(al, 7 * K) * 1.5, 0, 1) * .8; A = al + sh * (1 - al); C = rgb * 1.18 * (al / np.maximum(A, 1e-3))[..., None]; base = np.dstack([C, A])
    g = nd.gaussian_filter(hot, 9 * K) * 1.5 + nd.gaussian_filter(hot, 3 * K) * .7; A2 = np.clip(hot * .75 + g * .75, 0, 1); C2 = lava(np.clip(.45 + hot * .5, 0, 1)); glow = np.dstack([C2, A2])
    q = lambda a: Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)); return q(base), q(glow)

def bartex():
    w, h = 512 * K, 18 * K; thin, wide = cracks(h, w, 31, 90, 2. * K); n = noise(h, w, 9, 1.4, 1, 200); y = np.mgrid[0:h, 0:w][0] / h
    v = .50 + .14 * n + thin * .42 + wide * .12; a = lava(v) * (.72 + .55 * np.exp(-((y - .28) / .22) ** 2))[..., None] * (1 - .45 * sm(.6, 1, y))[..., None]; return im(a)
def fog():
    w, h = 1040 * K, 230 * K; n = noise(h, w, 77, 2.3, 1, 60); y = np.mgrid[0:h, 0:w][0] / h; a = np.clip(.42 + .30 * n, 0, 1) * sm(0, .45, y) * sm(1, .6, y) * .34
    return Image.fromarray((np.dstack([np.full((h, w), .70), np.full((h, w), .78), np.full((h, w), .86), a]) * 255).astype(np.uint8)).resize((w // 2, h // 2), Image.LANCZOS)
def dot(size, col, core): 
    y, x = np.mgrid[0:size, 0:size]; r = np.hypot(x - size / 2 + .5, y - size / 2 + .5) / (size / 2); a = np.clip(np.exp(-(r / core) ** 2) + .32 * np.exp(-(r / .45) ** 2), 0, 1) * sm(1, .75, r)
    c = np.array(col)[None, None] * (1 - np.exp(-(r / core) ** 2)[..., None]) + np.array([1, .95, .8]) * np.exp(-(r / core) ** 2)[..., None]; return Image.fromarray((np.dstack([c, a]) * 255).astype(np.uint8))
def icon():
    s = Image.open(TEX + 'login.png').convert('RGB').crop((770, 100, 1340, 670)).resize((512, 512), Image.LANCZOS); m = Image.new('L', (512, 512)); ImageDraw.Draw(m).ellipse((10, 10, 502, 502), fill=255)
    o = Image.new('RGBA', (512, 512)); d = ImageDraw.Draw(o); d.ellipse((2, 2, 510, 510), fill=(30, 20, 8, 255)); d.ellipse((8, 8, 504, 504), fill=(214, 166, 74, 255)); d.ellipse((20, 20, 492, 492), fill=(96, 62, 18, 255)); m = Image.new('L', (512, 512)); ImageDraw.Draw(m).ellipse((28, 28, 484, 484), fill=255); o.paste(s, (0, 0), m)
    return o

if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True); a = backdrop()
    if '--noknight' not in sys.argv: a = knight(a)
    a = bargroove(a); im(a).save(OUT + 'backdrop.jpg', quality=90, subsampling=0)
    panel().save(OUT + 'panel.png')
    b, g = logo(); b.save(OUT + 'logo.png'); g.save(OUT + 'logo_glow.png'); bartex().save(OUT + 'bar.png'); fog().save(OUT + 'fog.png')
    for s in ('normal', 'hover', 'down', 'off'): play(s).save(OUT + f'play_{s}.png')
    dot(48, (1., .42, .08), .20).save(OUT + 'ember.png'); dot(32, (.86, .93, 1.), .34).save(OUT + 'snow.png'); i = icon(); i.save(OUT + 'launcher.ico', sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])
    print({n: os.path.getsize(OUT + n) for n in sorted(os.listdir(OUT))})
