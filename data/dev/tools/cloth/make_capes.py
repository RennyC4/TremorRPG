#!/usr/bin/env python3
"""The capes past the Tattered Cape. Same mesh layout, cloth bones and weights as cape0.glb (make_cloth.py), so
cl_cloth.qc simulates them unchanged; each has its own texture, cut and hem.
Run: python3 make_capes.py <models dir (has player_m.glb)> <icons dir> [cape ...]     (needs numpy, Pillow)"""
import math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, '..', 'icons')]
import make_cloth as mc
import make_icons as mi

W, H = 512, 1024
ASPECT = 0.86                      # a texture pixel is wider than tall on the cape: narrows round shapes to match
YY, XX = np.mgrid[0:H, 0:W].astype(np.float32)
U = XX / W * 2 - 1
VV = YY / H

def noise(rng, sx, sy, octaves=4):
    acc, amp, tot = np.zeros((H, W), np.float32), 1.0, 0
    for o in range(octaves):
        g = rng.random((max(2, int(H / sy * 2 ** o)), max(2, int(W / sx * 2 ** o)))).astype(np.float32)
        acc += np.asarray(Image.fromarray((g * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC), np.float32) / 255 * amp
        tot += amp
        amp *= .5
    return acc / tot

def cloth(rng, top, bottom=None, folds=.12, power=1.0):
    """Woven cloth, optionally graded from one colour at the collar to another at the hem."""
    top = np.array(top, np.float32)
    bottom = top if bottom is None else np.array(bottom, np.float32)
    t = (VV ** power)[..., None]
    col = top * (1 - t) + bottom * t
    n1, n2 = noise(rng, 110, 160), noise(rng, 26, 26, 3)
    col = col * (.82 + .36 * n1[..., None]) * (.92 + .16 * n2[..., None])
    col *= (.95 + .05 * np.sin(XX * 1.9) * np.sin(YY * 1.9))[..., None]
    return col * (1 - folds / 2 + folds * np.sin(XX / W * math.pi * 7 + n1 * 2))[..., None]

class Art:
    """A mask drawn at 2x and laid over the cloth with a little shading, so it reads as embroidery."""
    def __init__(self):
        self.im = Image.new('L', (W * 2, H * 2), 0)
        self.d = ImageDraw.Draw(self.im)
    def poly(self, pts): self.d.polygon([(x * 2, y * 2) for x, y in pts], fill=255)
    def line(self, pts, w): self.d.line([(x * 2, y * 2) for x, y in pts], fill=255, width=int(w * 2), joint='curve')
    def disc(self, x, y, r, fill=255): self.d.ellipse([(x - r * ASPECT) * 2, (y - r) * 2, (x + r * ASPECT) * 2, (y + r) * 2], fill=fill)
    def on(self, col, colour, thread=.12, shadow=.45):
        m = np.asarray(self.im.resize((W, H), Image.LANCZOS), np.float32)[..., None] / 255
        sh = np.asarray(Image.fromarray((m[..., 0] * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(4)), np.float32)[..., None] / 255
        col = col * (1 - shadow * sh * (1 - m))
        t = (1 - thread / 2 + thread * np.sin((XX + YY) * 1.4))[..., None]
        return col * (1 - m) + np.array(colour, np.float32) * t * m

def polar(cx, cy, r, deg):
    a = math.radians(deg)
    return cx + math.sin(a) * r * ASPECT, cy - math.cos(a) * r

def star(art, cx, cy, spec, inner):
    """spec: list of (degrees, length); pointed rays joined at the inner radius."""
    pts = []
    spec = sorted(spec)
    for i, (deg, r) in enumerate(spec):
        nxt = spec[(i + 1) % len(spec)][0] + (360 if i == len(spec) - 1 else 0)
        pts += [polar(cx, cy, r, deg), polar(cx, cy, inner, (deg + nxt) / 2)]
    art.poly(pts)

def hem_line(f, n=129):
    x = np.linspace(0, W, n)
    return np.interp(np.arange(W), x, [f(q / W * 2 - 1) for q in x])

def finish(col, hem, holes=None, border=None, collar=.62):
    """Cut the hem (pixel height per column), trim it with an optional border (colour, width), shade the collar."""
    d = np.minimum(hem[None, :] - YY, np.minimum(XX, W - 1 - XX) * 1.1)      # distance in from the cut edge
    if border:
        for colour, a, b in border:
            m = ((d >= a) & (d < b))[..., None]
            t = (.90 + .14 * np.sin((XX + YY) * .9))[..., None]
            col = np.where(m, np.array(colour, np.float32) * t, col)
    col = col * (.72 + .28 * np.clip(d / 5, 0, 1))[..., None]
    band = YY < 46
    col = np.where(band[..., None], col * collar, col)
    col[42:46] *= .6
    alpha = (YY < hem[None, :]).astype(np.float32)
    if holes is not None:
        alpha = alpha * holes
    alpha[:60] = 1
    return Image.fromarray(np.dstack([np.clip(col, 0, 255), alpha * 255]).astype(np.uint8), 'RGBA')

rounded = lambda drop=70, base=1018: hem_line(lambda u: base - drop * abs(u) ** 5)

def wool():
    rng = np.random.default_rng(1)
    col = cloth(rng, (84, 104, 62), (70, 88, 52), .16)
    img = finish(col, rounded(80), border=[((112, 84, 52), 0, 26), ((176, 146, 92), 30, 34)])
    d = ImageDraw.Draw(img)
    for y in range(70, 930, 22):                                # running stitch down both sides
        for x in (13, W - 13):
            d.line([(x, y), (x, y + 11)], fill=(206, 184, 136, 255), width=3)
    return img

def wolf():
    rng = np.random.default_rng(2)
    fur = noise(rng, 5, 60, 3)
    tuft = noise(rng, 34, 80, 3)
    base = np.array((128, 124, 120), np.float32) * (.45 + 1.0 * fur[..., None]) * (.70 + .55 * tuft[..., None])
    spine = np.exp(-(U / .24) ** 2)[..., None]                  # dark saddle, pale flanks
    col = base * (1 - .52 * spine) * (1 + .38 * np.abs(U)[..., None] ** 2)
    col *= np.array([1.04, 1.0, .95])
    rows = (YY + tuft * 90) % 118                               # overlapping layers of fur
    col *= (.72 + .28 * np.clip(rows / 40, 0, 1))[..., None]
    spikes = rng.random(65) * 62
    j = np.interp(np.arange(W), np.linspace(0, W, 65), spikes)
    hem = hem_line(lambda u: 1012 - 130 * abs(u) ** 2.4 + 0) - j
    img = finish(col, hem, collar=1.0)
    a = np.asarray(img).copy()
    mane = np.clip((150 + tuft * 60 - YY) / 40, 0, 1)[..., None]  # thick pale ruff at the neck
    a[..., :3] = np.clip(a[..., :3] * (1 - mane) + np.array((196, 188, 176)) * (.45 + .95 * fur[..., None]) * mane, 0, 255)
    return Image.fromarray(a, 'RGBA')

def spidersilk():
    rng = np.random.default_rng(3)
    col = cloth(rng, (150, 144, 164), (112, 104, 134), .14)
    web = Art()
    cx, cy = W / 2, 330
    spokes = [i * 360 / 14 for i in range(14)]
    for a in spokes:
        web.line([(cx, cy), polar(cx, cy, 900, a)], 2.6)
    for k in range(1, 15):
        r = 26 * k ** 1.22
        for i, a in enumerate(spokes):                         # threads sag between the spokes
            b = a + 360 / 14
            web.line([polar(cx, cy, r * (1 - .13 * math.sin(math.pi * t)), a + (b - a) * t) for t in np.linspace(0, 1, 7)], 2.2)
    col = web.on(col, (240, 238, 250), shadow=.5)
    s = Art()                                                   # the weaver herself
    s.disc(cx, cy + 14, 24); s.disc(cx, cy - 18, 13)
    for sx in (1, -1):
        for y0, x1, y1, x2, y2 in ((-10, 34, -52, 46, -88), (-2, 46, -26, 70, -34), (6, 46, 22, 66, 52), (12, 34, 48, 40, 92)):
            s.line([(cx + sx * 8, cy + y0), (cx + sx * x1, cy + y1), (cx + sx * x2, cy + y2)], 5)
    col = s.on(col, (44, 32, 58))
    hem = hem_line(lambda u: 1016 - 58 * abs(math.sin((u + 1) * math.pi * 3.5)) ** .6 * 1.0 - 40 * abs(u) ** 4)
    return finish(col, hem, border=[((226, 222, 240), 0, 9)])

def drowned():
    rng = np.random.default_rng(4)
    col = cloth(rng, (32, 92, 98), (18, 50, 62), .16)
    n = noise(rng, 60, 60)
    r = 32                                                      # fish scales, fading in toward the hem
    row = np.floor(YY / (r * .62))
    best = np.zeros((H, W), np.float32)
    for k in (0, 1):
        ry = (row - k) * r * .62
        cxs = (np.floor((XX - (((row - k) % 2) * r / 2)) / r) + .5) * r + ((row - k) % 2) * r / 2
        dist = np.hypot((XX - cxs) / .92, YY - ry)
        best = np.where((best == 0) & (dist < r * .66), dist / (r * .66), best)
    fade = np.clip((VV - .16) / .4, 0, 1) * .85
    col *= (1 - fade * .42 + fade * .95 * (1 - best) ** 1.0 * (best > 0))[..., None]
    col += (np.array([70, 140, 120], np.float32) * (fade * np.clip(n - .55, 0, 1) * 1.6)[..., None])
    weed = np.clip(VV * 1.1 - .35 + (noise(rng, 22, 120, 3) - .5) * 1.5, 0, 1)[..., None]   # weed climbing from the hem
    col = col * (1 - .55 * weed) + np.array((52, 78, 38), np.float32) * (.55 * weed) * (.6 + .8 * n[..., None])
    strands = np.interp(np.arange(W), np.linspace(0, W, 33), rng.random(33) * 170 * (np.arange(33) % 2) + rng.random(33) * 26)
    hem = np.full(W, 1016.0) - strands
    img = finish(col, hem, border=[((150, 162, 118), 0, 6)])
    d = ImageDraw.Draw(img)
    for _ in range(46):                                         # barnacles
        x, y = rng.random() * W, 120 + rng.beta(2.4, 1.3) * 780
        q = 3 + rng.random() * 6
        if img.getpixel((int(x), int(y)))[3]:
            d.ellipse([x - q, y - q, x + q, y + q], fill=(196, 190, 168, 255), outline=(70, 74, 66, 255))
            d.ellipse([x - q * .4, y - q * .4, x + q * .4, y + q * .4], fill=(50, 54, 50, 255))
    return img

def knight():
    rng = np.random.default_rng(5)
    col = cloth(rng, (34, 60, 142), (26, 44, 108), .16)
    e = Art()                                                   # the steel shield's star
    star(e, W / 2, 400, [(0, 190), (90, 150), (180, 290), (270, 150)], 34)
    star(e, W / 2, 400, [(45, 96), (135, 96), (225, 96), (315, 96)], 40)
    col = e.on(col, (220, 180, 92))
    c = Art(); c.disc(W / 2, 400, 40)
    col = c.on(col, (150, 166, 190))
    c = Art(); c.disc(W / 2, 400, 24)
    col = c.on(col, (58, 104, 210))
    return finish(col, rounded(60), border=[((214, 174, 86), 0, 20), ((22, 34, 84), 20, 26), ((214, 174, 86), 26, 31)])

def frostweave():
    rng = np.random.default_rng(6)
    col = cloth(rng, (92, 142, 196), (212, 232, 246), .12, 1.3)
    f = Art()
    cx, cy = W / 2, 390
    for k in range(6):
        a = k * 60
        f.line([(cx, cy), polar(cx, cy, 176, a)], 9)
        for r, l in ((62, 34), (102, 48), (142, 30)):
            for s in (1, -1):
                x, y = polar(cx, cy, r, a)
                dx, dy = polar(0, 0, l, a + s * 55)
                f.line([(x, y), (x + dx, y + dy)], 6.5)
    star(f, cx, cy, [(30 + 60 * k, 50) for k in range(6)], 22)
    for _ in range(80):
        f.disc(rng.random() * W, 90 + rng.random() * 820, 1.5 + rng.random() * 3)
    col = f.on(col, (246, 252, 255), shadow=.55)
    def ice(u):                                                 # icicle hem
        p = (u + 1) * 4.5
        return 1018 - 105 * (1 - abs((p % 1) * 2 - 1)) ** .8 * (.7 + .3 * math.cos(math.floor(p) * 2.1)) - 24 * abs(u) ** 4
    return finish(col, hem_line(ice, 257), border=[((236, 246, 252), 0, 9), ((74, 128, 182), 9, 13), ((206, 228, 244), 13, 17)])

def gravelord():
    rng = np.random.default_rng(7)
    col = cloth(rng, (50, 46, 56), (26, 22, 32), .22)
    b = Art()
    cx = W / 2
    for k in range(13):                                         # spine and ribs down the back
        y = 116 + k * 50
        w = 15 - k * .35
        b.poly([(cx - w, y), (cx - w * .55, y + 13), (cx - w, y + 34), (cx, y + 41), (cx + w, y + 34), (cx + w * .55, y + 13), (cx + w, y), (cx, y - 6)])
    for k in range(7):
        y, l = 150 + k * 50, [128, 156, 170, 172, 160, 134, 96][k]
        for s in (1, -1):
            t = np.linspace(0, 1, 18)
            pts = [(cx + s * (15 + l * math.sin(q * 2.1) / math.sin(1.571) * .92), y + 92 * q ** 1.7 - 16 * math.sin(q * math.pi)) for q in t]
            for i in range(17):
                b.line(pts[i:i + 2], 11 * (1 - .72 * t[i]))
    col = b.on(col, (206, 198, 174), shadow=.7)
    glow = np.clip((VV - .62) / .38, 0, 1)[..., None] * noise(rng, 40, 130, 3)[..., None]
    col += np.array((44, 96, 74), np.float32) * glow * 1.1       # grave-light at the hem
    tears = np.interp(np.arange(W), np.linspace(0, W, 25), rng.random(25) * 190 * (np.arange(25) % 2) + rng.random(25) * 30)
    return finish(col, 1016 - tears, border=[((92, 86, 100), 0, 5)])

def sunfire():
    rng = np.random.default_rng(8)
    col = cloth(rng, (136, 24, 22), (206, 78, 22), .14, 1.6)
    for colour, height, n, seed in (((236, 128, 30), 300, 9, 1), ((250, 186, 62), 200, 11, 2), ((255, 232, 150), 110, 13, 3)):
        a, r = Art(), np.random.default_rng(80 + seed)          # flames climbing from the hem
        for i in range(n):
            x = (i + .5) / n * W + (r.random() - .5) * 16
            h, w, lean = height * (.62 + .5 * r.random()), W / n * .72, (r.random() - .5) * 44
            left = [(x - w * (1 - t) ** .75 * (1 + .30 * math.sin(t * 5)) + lean * t ** 2, H - h * t) for t in np.linspace(0, 1, 16)]
            right = [(x + w * (1 - t) ** .75 * (1 - .30 * math.sin(t * 5)) + lean * t ** 2, H - h * t) for t in np.linspace(1, 0, 16)]
            a.poly(left + right)
        col = a.on(col, colour, shadow=.12)
    s = Art()                                                   # the sunstone shield's sun
    star(s, W / 2, 330, [(i * 22.5, 158 if i % 2 == 0 else 108) for i in range(16)], 72)
    col = s.on(col, (244, 196, 92))
    for r, c in ((66, (150, 34, 20)), (56, (250, 206, 104)), (30, (255, 140, 36))):
        a = Art(); a.disc(W / 2, 330, r)
        col = a.on(col, c, shadow=.2)
    hem = hem_line(lambda u: 1020 - 78 * abs(math.sin((u + 1) * math.pi * 2.5)) ** 1.5 - 26 * abs(u) ** 4, 257)
    return finish(col, hem, border=[((246, 200, 96), 0, 13)])

def raven():
    """rows of raven feathers over grey wool (the Greymoor)"""
    rng = np.random.default_rng(9)
    col = cloth(rng, (60, 64, 74), (22, 24, 32), .14)
    im = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8)).resize((W * 2, H * 2)); d = ImageDraw.Draw(im)
    for row in range(17, -1, -1):                               # from the hem up, so each row lies over the one below it
        y = 30 + row * 56; n = 9 + row % 2
        for k in range(n):
            x = (k + (.5 if row % 2 else 0)) * W / 9 + rng.uniform(-5, 5); l = 128 + rng.uniform(-10, 16); w = 34 * ASPECT; b = rng.uniform(.7, 1.25)
            c = np.array((26, 28, 40)) * b if rng.random() < .88 else np.array((92, 98, 108)) * b
            q = lambda s_, t: (2 * (x + s_ * w * math.sin(math.pi * min(1, t * .62 + .16)) ** .8 * (1 - t ** 6)), 2 * (y + l * t))
            L = [q(-1, t) for t in np.linspace(0, 1, 12)]; R = [q(1, t) for t in np.linspace(1, 0, 12)]
            d.polygon(L + R, fill=tuple(int(v) for v in c), outline=(8, 8, 12)); d.polygon(L + [q(0, t) for t in np.linspace(1, 0, 12)], fill=tuple(int(min(255, v * 1.5 + 6)) for v in c)); d.line([q(0, 0), q(0, .97)], fill=(110, 116, 132), width=3)
            for t in np.linspace(.25, .9, 6): d.line([q(0, t - .1), q(.92, t)], fill=(10, 10, 14), width=2)
    col = np.asarray(im.resize((W, H), Image.LANCZOS), np.float32) * (.9 + .22 * noise(rng, 90, 120)[..., None])
    col += np.array((14, 26, 60), np.float32) * np.clip(noise(rng, 60, 60)[..., None] - .5, 0, 1) * 1.6    # the blue sheen
    f = np.abs(((np.arange(W) / W * 9) % 1) * 2 - 1)
    return finish(col, 1018 - 74 * f ** 1.6, border=[((14, 14, 20), 0, 5)])

def titan():
    """black mail with a glowing anvil and seams of fire (the Titan's Forge)"""
    rng = np.random.default_rng(10)
    col = cloth(rng, (40, 37, 42), (24, 20, 22), .16)
    r = 13.; ring = np.zeros((H, W), np.float32)                # rings of mail
    for k in (0, 1):
        yy = (YY / r + k * .5) % 1 - .5; xx = ((XX / (r * ASPECT)) + (np.floor(YY / r + k * .5) % 2) * .5) % 1 - .5; q = np.hypot(xx, yy); ring = np.maximum(ring, np.exp(-((q - .36) / .10) ** 2) * (1.15 - yy))
    col = col * (.62 + .85 * ring[..., None])
    n = noise(rng, 120, 170, 3); seam = np.clip(1 - np.abs(n - .5) * 34, 0, 1) * np.clip(VV * 1.7 - .55, 0, 1); glow = np.clip(1 - np.abs(n - .5) * 9, 0, 1) * np.clip(VV * 1.7 - .55, 0, 1)
    col = col + np.array((150, 44, 8), np.float32) * (glow ** 2)[..., None] * .8; col = col * (1 - seam[..., None]) + np.array((255, 158, 54), np.float32) * seam[..., None]
    a = Art(); cx, cy = W / 2, 380; X = lambda x, y: (cx + x * ASPECT, cy + y)
    a.poly([X(-150, -62), X(-96, -74), X(118, -74), X(118, -26), X(70, -14), X(44, 30), X(60, 66), X(96, 78), X(96, 104), X(-84, 104), X(-84, 78), X(-46, 66), X(-30, 30), X(-60, -10), X(-104, -26)])
    col = a.on(col, (206, 116, 62), shadow=.6)
    b = Art(); [b.poly([X(-22 + q, -180 + abs(q) * .3), X(0 + q, -214 + abs(q) * .5), X(22 + q, -180 + abs(q) * .3), X(4 + q * .5, -100)]) for q in (-74, 0, 74)]
    col = b.on(col, (255, 146, 44), shadow=.4)
    return finish(col, hem_line(lambda u: 1016 - 60 * (abs(((u + 1) * 3.5) % 1 - .5) * 2) ** 1.0, 257), border=[((196, 108, 58), 0, 14), ((26, 22, 24), 14, 19)])

def cinderwing():
    """a piece of the dragon's wing: skin between long finger bones, veins, a collar of scales (Vharaxis, tools/giants)"""
    rng = np.random.default_rng(11)
    n = noise(rng, 120, 200, 4); f = noise(rng, 22, 30, 3)
    t = np.clip(VV * .9 + .25 * (n - .5), 0, 1)[..., None]
    col = np.array((74, 18, 14), np.float32) * (1 - t) + np.array((206, 88, 34), np.float32) * t
    col = col * (.72 + .5 * n[..., None]) * (.90 + .2 * f[..., None])
    v = np.clip(1 - np.abs(noise(rng, 80, 120, 3) - .5) * 26, 0, 1) * np.clip(VV * 3 - .3, 0, 1)      # veins
    col = col * (1 - .42 * v[..., None])
    cx = W / 2; bones = (-1.06, -.62, -.2, .22, .64, 1.08)
    for k, b in enumerate(bones):                                   # fingers fan out from the collar
        x = cx + (.16 * b + (b - .16 * b) * np.clip(VV, 0, 1) ** .86) * W * .47 + 5 * np.sin(VV * 7 + k)
        d = np.abs(XX - x) / ASPECT; w = 15 - 9 * VV
        sh = np.exp(-(np.clip(d - w, 0, None) / 13) ** 2)[..., None]; col = col * (1 - .42 * sh)
        m = np.clip((w - d) / 2.5, 0, 1)[..., None]; hi = (1.12 - .5 * np.clip(d / np.maximum(w, 1), 0, 1))[..., None]
        col = col * (1 - m) + np.array((62, 30, 28), np.float32) * hi * (.8 + .4 * f[..., None]) * m
    r = 30.                                                         # scales at the shoulders
    for row in range(9, -1, -1):
        y0 = 46 + row * r * .72; xx = (XX / (r * ASPECT) + row * .5) % 1 - .5; q = np.hypot(xx * 1.0, (YY - y0) / (r * 1.15)); m = ((q < .5) & (YY >= y0 - 4) | (YY < y0) & (YY >= y0 - r)).astype(np.float32)[..., None] * (1 if row < 7 else .0)
        shade = np.clip(1.25 - 1.5 * q, .35, 1.2)[..., None]; col = col * (1 - m) + np.array((104, 34, 26), np.float32) * shade * (.8 + .4 * n[..., None]) * m
    edge = np.clip((VV - .72) / .28, 0, 1)[..., None] ** 2; col = col + np.array((90, 40, 6), np.float32) * edge
    def hem(u):                                                     # scalloped between the fingers
        q = [b * .94 for b in bones]; k = max(0, min(4, sum(u >= z for z in q) - 1)); s = np.clip((u - q[k]) / (q[k + 1] - q[k]), 0, 1); return 1014 - 118 * 4 * s * (1 - s)
    return finish(col, hem_line(hem, 257), border=[((52, 24, 22), 0, 9)])

def huntsman():
    """Ulfgrim's: a man's hunting cloak sewn onto wolf fur, small pockets inside and out (the Duskmarch)"""
    rng = np.random.default_rng(12); col = cloth(rng, (58, 62, 48), (26, 28, 22), .14); im = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8)); d = ImageDraw.Draw(im)
    for y0, x0 in ((560, .26), (600, .62), (760, .42), (330, .70)):
        x = x0 * W; w, h = 52 * ASPECT, 66; d.polygon([(x - w, y0), (x + w, y0), (x + w * .9, y0 + h), (x - w * .9, y0 + h)], fill=(74, 58, 40), outline=(20, 16, 12)); d.polygon([(x - w, y0), (x + w, y0), (x, y0 + h * .42)], fill=(92, 72, 50), outline=(20, 16, 12)); d.ellipse([x - 5, y0 + h * .3, x + 5, y0 + h * .3 + 12], fill=(170, 160, 140))
    for k in range(5): x = (.18 + .16 * k) * W; [d.line([(x + rng.uniform(-4, 4), y), (x + rng.uniform(-4, 4), y + 11)], fill=(120, 108, 84), width=3) for y in range(470, 960, 20)]
    col = np.asarray(im, np.float32)
    im = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8)); d = ImageDraw.Draw(im)
    for q in range(5200):                                           # the fur over the shoulders
        v = rng.random() ** 1.5; x, y = rng.uniform(0, W), 20 + v * 250; g = rng.uniform(.55, 1.35) * (1 - .35 * v); d.line([(x, y), (x + rng.uniform(-7, 7), y + rng.uniform(22, 48))], fill=tuple(int(min(255, c * g)) for c in (112, 104, 96)), width=int(rng.integers(2, 5)))
    col = np.asarray(im, np.float32); f = noise(rng, 26, 40, 3)[H // 2]
    return finish(col, 1012 - 46 * f, border=[((30, 26, 20), 0, 6)])

def count():
    """Black outside, a deep red that only shows at the edges, bat wing folds, a gold clasp line (Castle Dracula)"""
    rng = np.random.default_rng(16); col = cloth(rng, (30, 24, 32), (8, 6, 10), .10); n = 6; f = np.abs(((np.arange(W) / W * n) % 1) * 2 - 1); hem = 1018 - 96 * (1 - f ** 1.7)
    fold = np.exp(-((1 - f[None, :]) / .06) ** 2) * np.clip(VV * 1.4, 0, 1); col = col * (1 - .55 * fold[..., None]) + np.array((70, 60, 74), np.float32) * (np.exp(-((1 - f[None, :] - .13) / .05) ** 2) * np.clip(VV * 1.4, 0, 1) * .55)[..., None]
    dam = noise(rng, 70, 70, 3); im = Image.new('L', (W, H), 0); d = ImageDraw.Draw(im)                                                                 # woven dragons, black in black
    for r in range(8):
        for k in range(5):
            x = (k + (.5 if r % 2 else 0)) * W / 4.5; y = 110 + r * 116; s = 34
            for q in (1, -1): d.polygon([(x, y - s * .2), (x + q * s * ASPECT * .5, y - s), (x + q * s * ASPECT * 1.5, y - s * .8), (x + q * s * ASPECT * 1.2, y - s * .1), (x + q * s * ASPECT * .8, y - s * .2), (x + q * s * ASPECT * .5, y + s * .4), (x + q * s * ASPECT * .2, y + s * .15), (x, y + s * .9)], fill=255)
    m = np.asarray(im, np.float32)[..., None] / 255; col = col * (1 + .75 * m) + np.array((10, 2, 5), np.float32) * m
    e = np.minimum(hem[None, :] - YY, np.minimum(XX, W - 1 - XX) * 1.1); r = np.exp(-(np.clip(e - 16, 0, None) / 30) ** 2)[..., None] * (.8 + .3 * dam[..., None]); col = col * (1 - r) + np.array((140, 10, 22), np.float32) * r
    return finish(col, hem, border=[((196, 150, 66), 0, 5), ((60, 6, 12), 5, 16)])

CAPES = {'wool': (wool, 'WoolCape'), 'wolfpelt': (wolf, 'WolfPeltCape'), 'spidersilk': (spidersilk, 'SpidersilkCape'),
         'drowned': (drowned, 'DrownedCape'), 'knight': (knight, 'KnightCape'), 'frostweave': (frostweave, 'FrostweaveCape'),
         'gravelord': (gravelord, 'GravelordCape'), 'sunfire': (sunfire, 'SunfireCape'),
         'raven': (raven, 'RavenCape'), 'titan': (titan, 'TitanforgedCape'),
         'cinderwing': (cinderwing, 'CinderwingCape'),
         'huntsman': (huntsman, 'HuntsmanCape'), 'count': (count, 'CapeoftheCount')}

def icon(tex, path):
    """The cape's own texture hung on the Tattered Cape icon's silhouette."""
    S = mi.S
    t = np.asarray(tex.resize((256, 512), Image.LANCZOS), np.float32)
    out = np.zeros((S, S, 4), np.uint8)
    for y in range(34, 234):
        v = (y - 34) / 200
        half = 34 + 52 * min(1, v * 1.35) ** .7
        x = np.arange(S)
        u = (x - 128) / half
        ok = np.abs(u) < 1
        px = t[min(511, int(v * 511)), np.clip(((u[ok] + 1) / 2 * 255).astype(int), 0, 255)]
        fold = 1.10 + .16 * np.cos(u[ok] * math.pi * 3) - .22 * np.abs(u[ok]) ** 3
        out[y, x[ok], :3] = np.clip(px[:, :3] * fold[:, None], 0, 255)
        out[y, x[ok], 3] = np.where(px[:, 3] > 127, 255, 0)
    body = Image.fromarray(out, 'RGBA')
    edge = body.split()[3].filter(ImageFilter.MaxFilter(9))
    img = mi.new()
    img.paste(Image.new('RGBA', (S, S), mi.OUTLINE), (0, 0), edge)
    img.alpha_composite(body)
    d = ImageDraw.Draw(img)
    avg = tuple(int(c * .7) for c in t[20:60, 60:196, :3].mean((0, 1))) + (255,)
    d.rounded_rectangle([88, 26, 168, 46], 8, fill=avg, outline=mi.OUTLINE, width=5)
    d.ellipse([118, 26, 138, 46], fill=(196, 168, 92, 255), outline=mi.OUTLINE, width=4)
    mi.finish(mi.drop_shadow(img), path)

if __name__ == '__main__':
    models, icons = sys.argv[1], sys.argv[2]
    for key, (make, name) in CAPES.items():
        if sys.argv[3:] and key not in sys.argv[3:]: continue
        tex = make()
        mc.build_cape(os.path.join(models, 'player_m.glb'), os.path.join(models, f'cape_{key}.glb'), tex=tex, name=name,
                      length=np.ones(mc.MESH_U))                 # the hem is cut by the texture's alpha
        icon(tex, os.path.join(icons, f'item_{name.lower()}.png'))
