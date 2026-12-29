"""Signposts of the Duskmarch: the same boards as terrain/gen4.py (signmodel is taken from there). dusk/place.py puts them up."""
import os, sys, re, math, numpy as np
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H + '/../terrain', H + '/../maps']
import mdl
from PIL import Image, ImageDraw, ImageFont
_s = open(H + '/../terrain/gen4.py').read(); _m = re.search(r"FT='([^']+)'", _s + open(H + '/../terrain/mdl.py').read())
FT = _m[1] if _m and os.path.exists(_m[1]) else '/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf'
wood = mdl.nz(1024, 512, 2, 9, (1, 14)); grain = mdl.nz(1024, 512, 6, 10, (1, 20)); exec(_s[_s.index('def signmodel'):_s.index('# no signpost')])
# name, about where, arms: (text, the place it points to, second line?)
SIGNS = [('pass', 23600, 7550, [('Borgo Pass', (25600, 7700), 0), ('Levels 60 - 64', (25600, 7700), 1)]),
         ('wood', 30750, 8300, [('The Weeping Wood', (32600, 8700), 0), ('Levels 63 - 70', (32600, 8700), 1)]),
         ('rest', 35400, 9700, [("Widow's Rest", (35500, 11500), 0)]),
         ('harrow', 41000, 7000, [('Harrow', (43000, 6300), 0), ('Levels 70 - 76', (43000, 6300), 1)]),
         ('cross', 43600, 7000, [('The Red Mere', (47500, 6300), 0), ('The Field of Stakes', (42000, 12500), 0)]),
         ('field', 40300, 15600, [('Field of Stakes', (40000, 19000), 0), ('Levels 78 - 86', (40000, 19000), 1)]),
         ('foot', 54300, 14300, [('Castle Dracula', (55500, 19500), 0), ('Levels 84 - 100', (55500, 19500), 1), ('No.', (55500, 19500), 1)])]
def beside(x, y, road, terr, slope, away=150):
    """the nearest even spot at the side of the road"""
    best = None
    for r in range(0, 900, 30):
        for a in range(0, 360, 15):
            u, v = x + r * math.cos(math.radians(a)), y + r * math.sin(math.radians(a)); q = abs(road(u, v) - away) + 200 * slope(u, v) + .25 * r
            if best is None or q < best[0]: best = (q, u, v)
        if best[0] < 60 + .25 * r and r > 240: break
    return round(best[1]), round(best[2])
def make(data, n, x, y, arms): signmodel(f'{data}/models/sign_dusk_{n}.glb', [(t, math.degrees(math.atan2(ty - y, tx - x)), bool(k)) for t, (tx, ty), k in arms])
def _tex(data, n, size):
    for e in ('.jpg', '.png', '.tga'):
        f = f'{data}/textures/{n}{e}'
        if os.path.exists(f): return Image.open(f).convert('RGB').resize(size, Image.LANCZOS)
    raise SystemExit('no texture ' + n)
def milestone(data):
    """a waist high stone with a round head; the carving faces local +x"""
    im = Image.new('RGB', (512, 512)); im.paste(_tex(data, 'tr_graystone', (512, 512)), (0, 0)); A = np.asarray(im).astype(float); m = Image.new('L', (512, 512), 0); d = ImageDraw.Draw(m)
    for t, y, s in (('BORGO', 110, 62), ('PASS', 180, 62), ('I', 262, 84)): d.text((128, y), t, font=ImageFont.truetype(FT, s), fill=255, anchor='mm')
    k = np.asarray(m).astype(float) / 255; up = np.roll(k, (2, 2), (0, 1)); A = A * (1 - .62 * k[..., None]) + 46 * np.clip(up - k, 0, 1)[..., None]; im = Image.fromarray(np.clip(A, 0, 255).astype(np.uint8))
    g = mdl.G(); W, D_, Z = 17., 7.5, 50.; rng = np.random.default_rng(4); prof = [(-W, -14.), (-W * .97, Z - W)] + [(-W * math.cos(q), Z - W + W * math.sin(q)) for q in np.linspace(.2, math.pi - .2, 9)] + [(W * .97, Z - W), (W, -14.)]
    prof = [(a + rng.uniform(-.7, .7), b + rng.uniform(-.5, .5)) for a, b in prof]; uv = lambda y, z: (.25 + y / W * .235, .72 - (z + 14) / (Z + 14) * .70)
    for s in (1, -1):
        P = [(s * D_, s * y * .93, z - (z > 0) * .8) for y, z in prof]; c = (s * (D_ + .8), 0, 18); g.tri([c] + P, [(.25, .37) if s > 0 else (.75, .4)] + [uv(y, z) if s > 0 else (.75 + y / W * .22, uv(0, z)[1]) for y, z in prof], None, [(0, i + 1, i + 2) for i in range(len(P) - 1)])
    for (a, b), (c, d_) in zip(prof, prof[1:]):
        for x0, x1, k0, k1 in ((D_, 0, .93, 1), (0, -D_, 1, .93)):
            L = [(x0, a * k0 * (1 if x0 else 1), b - (b > 0) * .8 * (x0 != 0)), (x0, c * k0, d_ - (d_ > 0) * .8 * (x0 != 0)), (x1, c * k1, d_ - (d_ > 0) * .8 * (x1 != 0)), (x1, a * k1, b - (b > 0) * .8 * (x1 != 0))]
            if x1 < 0: L = [(x, -y if False else y, z) for x, y, z in L]
            g.quad(L, (.55, .75, .95, .95))
    for q in range(7): a = q * .9; g.rock((20 * math.cos(a) * .6, 24 * math.sin(a), -2), 6 + q % 3 * 2, q, (.55, .05, .95, .45), sub=1)
    return g.save(data + '/models/prop_milestone.glb', im, name='milestone', q=88)
def bedroll(data):
    """what is left of the hunter's camp: a made bed, boots together, a dead fire in a ring of stones"""
    im = Image.new('RGB', (512, 512)); im.paste(_tex(data, 'tr_clothb', (256, 256)), (0, 0)); im.paste(_tex(data, 'tr_graystone', (256, 256)), (256, 0)); im.paste(Image.new('RGB', (256, 256), (46, 34, 26)), (0, 256)); im.paste(Image.new('RGB', (256, 256), (20, 18, 18)), (256, 256))
    A = np.asarray(im).copy(); A[:256, :256] = np.clip(A[:256, :256] * np.array((.62, .50, .42)), 0, 255); A[70:84, :256] = (96, 30, 26); A[170:184, :256] = (96, 30, 26); im = Image.fromarray(A)
    g = mdl.G(); nx, ny = 12, 7; rng = np.random.default_rng(2); P = []; U = []
    for i in range(nx + 1):
        for j in range(ny + 1):
            u, v = i / nx, j / ny; e = min(1, 6 * min(u, 1 - u), 5 * min(v, 1 - v)); P.append(((u - .5) * 74 + rng.uniform(-.6, .6), (v - .5) * 34 + rng.uniform(-.6, .6), 3.6 * e ** .5 + .5 * math.sin(u * 15 + v * 4) * e)); U.append((v * .49, u * .49))
    g.tri(P, U, None, [q for i in range(nx) for j in range(ny) for a in [i * (ny + 1) + j] for q in ((a, a + ny + 1, a + ny + 2), (a, a + ny + 2, a + 1))])
    g.tube([(29, -15, 5.5), (29, 0, 6), (29, 15, 5.5)], [4.2, 4.8, 4.2], 8, (.02, .02, .47, .2)); g.tube([(29, 15, 5.5), (29, -15, 5.5)], [4.2, 4.2], 8, (.02, .02, .47, .2))
    for y in (24, 31): g.tube([(-26, y, 0), (-26, y, 11)], [3.4, 3.9], 7, (.02, .55, .45, .95)); g.tube([(-24, y, 2.4), (-15, y, 2.2)], [3.2, 2.6], 7, (.02, .55, .45, .95))
    for q in range(9): a = q * .698; g.rock((74 + 17 * math.cos(a), 17 * math.sin(a), 1), 5.4 + q % 3, q, (.52, .02, .98, .48), sub=1)
    for q in range(4): a = q * 1.7; g.tube([(74 + 12 * math.cos(a), 12 * math.sin(a), 1.5), (74 - 4 * math.cos(a), -4 * math.sin(a), 5)], [2, 1.4], 6, (.55, .55, .95, .95))
    return g.save(data + '/models/prop_bedroll.glb', im, name='bedroll', q=86)
