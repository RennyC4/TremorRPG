"""Everything that stands outdoors in the Duskmarch (2026-12-28): Castle Dracula from outside, the broken gate, the four broken bridges, the pieces of the
winding cliff road, the village Harrow, graves, the Thorn Gate, camps and wrecks.
python dusk_props.py [name ...] [-map] [-fast]     writes <OUT>/<name>.map and .bsp (OUT = TREMOR_MAPOUT or /home/claude/dusk/build)
Origin = on the ground in the middle unless the function says otherwise. Light: neutral daylight (the game darkens it), lamps on lightstyle 20.
Trees, statues and the far castle are models: dusk_trees.py."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.dont_write_bytecode = True
import bl; from bl import *; from parts import *; from organic import *
_T = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../textures/'); bl.NT = _T; bl.OT = os.environ.get('DUSK_TEX', _T)
OUT = os.environ.get('TREMOR_MAPOUT', '/home/claude/dusk/build')
ROWS.update({'tr_goth': 16, 'tr_gothblk': 128 / 6, 'tr_gothtrim': 32, 'tr_gothpanel': 64, 'tr_slateblk': 12.8}); PLANK.update({'tr_deadplank': 16})
if 'tr_slateblk' not in bl.ROOFS: bl.ROOFS = bl.ROOFS + ('tr_slateblk',)
PHASE['tr_slateblk'] = 4.9
G, GB, GT, GF, SL, IR, DP, CP, RK, RM, FL = 'tr_goth', 'tr_gothblk', 'tr_gothtrim', 'tr_gothfloor', 'tr_slateblk', 'tr_iron', 'tr_deadplank', 'tr_crookplaster', 'tr_cliff', 'tr_cliffm', 'tr_flag'
WARM, MOON, BLOOD, FIRE = '1 0.62 0.32', '0.55 0.66 1', '1 0.26 0.16', '1 0.52 0.20'
A3 = lambda *v: np.array(v, float)
# ------------------------------------------------------------------------------------------------------------------ small tools
def rot3(yaw=0, pitch=0, roll=0):
    """turn matrix: roll round x, pitch (nose down +) round y, then yaw"""
    y, p, r = np.radians([yaw, pitch, roll]); cy, sy, cp, sp, cr, sr = math.cos(y), math.sin(y), math.cos(p), math.sin(p), math.cos(r), math.sin(r)
    return np.array([[cy, -sy, 0], [sy, cy, 0], [0, 0, 1.]]) @ np.array([[cp, 0, sp], [0, 1, 0], [-sp, 0, cp]]) @ np.array([[1, 0, 0], [0, cr, -sr], [0, sr, cr]])
class Tilt:
    """with Tilt(m, (x, y, z), yaw, pitch, roll): what is built inside comes out tilted"""
    def __init__(s, m, o, yaw=0, pitch=0, roll=0): s.m, s.Q, s.o = m, rot3(yaw, pitch, roll), np.asarray(o, float)
    def __enter__(s): s.m.stk.append((s.m.R, s.m.t)); s.m.t = s.m.t + s.m.R @ s.o; s.m.R = s.m.R @ s.Q; return s.m
    def __exit__(s, *a): s.m.R, s.m.t = s.m.stk.pop()
class Loose:
    name = None
    """with Loose(m): thin or far away things go into a brush model of their own that isn't solid: they don't cut the walls into small faces"""
    def __init__(s, m, phong=0): s.m = m; s.p = phong
    def __enter__(s): s.g = s.m.cur; s.m.group('func_detail_illusionary', s.p); return s.m
    def __exit__(s, *a): s.m.cur = s.g
def glow(m, p, v=170, col=WARM, wait=1.4, style=20): m.light(p, v, col=col, wait=wait, style=style)
def clip(m, pts):
    """only to walk on (or against): not drawn, cuts nothing"""
    g = m.cur; m.group('func_detail'); m.hull(pts, 'clip'); m.cur = g
def clipbox(m, x0, y0, z0, x1, y1, z1): clip(m, [(x, y, z) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)])
def model(m, name, p, yaw=0, scale=1., pitch=0, **kv):
    q = m.R @ np.asarray(p, float) + m.t; a = (yaw + math.degrees(math.atan2(m.R[1, 0], m.R[0, 0]))) % 360; d = {'classname': 'misc_model', 'origin': ' '.join(f'{x:.1f}' for x in q), 'angles': f'{pitch:.0f} {a:.0f} 0', 'model': f'models/{name}.glb'}
    if scale != 1: d['scale'] = f'{scale:g}'
    d.update({k: str(v) for k, v in kv.items()}); m.ents.append(d)
def chunk(m, c, s, ang=(0, 0, 0), mat=GB, jit=.12, cut=1):
    """a broken block of masonry, s = (length, width, height): corners worn off, one or two knocked away"""
    q = np.random.default_rng(int(pick(*c, *s) * 1e7)); s = np.asarray(s, float) / 2; R = rot3(*ang); P = []; off = set(q.choice(8, cut, replace=False).tolist()) if cut else set(); k = 0
    for x in (-1, 1):
        for y in (-1, 1):
            for z in (-1, 1):
                b = A3(x, y, z) * s * (1 - jit * q.random(3))
                if k in off: P += [b * [1 - q.uniform(.35, .7), 1, 1], b * [1, 1 - q.uniform(.35, .7), 1], b * [1, 1, 1 - q.uniform(.35, .7)]]
                else: P.append(b)
                k += 1
    m.hull([np.asarray(c, float) + R @ p for p in P], (mat, 'block') if mat in ROWS else mat, 1., axis=R[:, 0])
def heap(m, x, y, z, rad, n, s0, s1, mat=GB, sq=1., rock=0, zf=None):
    """fallen masonry: chunks lying round a place"""
    for i in range(n):
        a = m.r.random() * 6.28; q = rad * m.r.random() ** .7; s = m.r.uniform(s0, s1) * (1.25 - .5 * q / rad); px, py = x + q * math.cos(a), y + q * math.sin(a) * sq; g = z if zf is None else zf(px, py)
        if rock and i % rock == 0: m.rock((px, py, g + s * .2), s * .62, RK, 1., 12, (1, m.r.uniform(.7, 1), .7), .3)
        else: chunk(m, (px, py, g + s * .22), (s, s * m.r.uniform(.5, .9), s * m.r.uniform(.45, .7)), (m.r.uniform(0, 360), m.r.uniform(-24, 24), m.r.uniform(-20, 20)), mat)
def wbox(m, x0, y0, z0, x1, y1, z1, mat, sc=1., **k):
    """a box whose masonry runs on into its neighbours: courses count from z 0"""
    m.box(min(x0, x1), min(y0, y1), z0, max(x0, x1), max(y0, y1), z1, mat, sc, trim=False, **k)
def line(p, q, n, sag=0.): return [np.asarray(p, float) + (np.asarray(q, float) - p) * t - A3(0, 0, 4 * sag * t * (1 - t)) for t in np.linspace(0, 1, n + 1)]
def rope(m, p, q, sag=0., w=3., n=6, mat='tr_logs'):
    P = line(p, q, n, sag)
    for a, b in zip(P, P[1:]): m.beam(a, b, w, w, mat, .3, ends=mat)
    return P
def chain(m, p, q, sag=0., k=4., n=None):
    """iron links, every other one turned; k = half their width"""
    L = np.linalg.norm(np.asarray(q, float) - p) + sag * 1.2; n = n or max(2, round(L / (k * 3.1))); P = line(p, q, n, sag)
    for i, (a, b) in enumerate(zip(P, P[1:])): d = unit(b - a); m.beam(a - d * k * .35, b + d * k * .35, (k * 1.7, k * .6)[i % 2], (k * .6, k * 1.7)[i % 2], IR, .3, up=(0, 0, 1) if abs(d[2]) < .9 else (0, 1, 0))
    return P
# ------------------------------------------------------------------------------------------------------------------ pointed arches and windows
def parc(x0, x1, zs, h, n, off=0.):
    """2n+1 points (x, z) along a pointed arch over x0..x1 that springs at zs and is h high, from left to right; off: the line this far outside it"""
    w = (x1 - x0) / 2; c = (x0 + x1) / 2; R = (w * w + h * h) / (2 * w); L = []; a1 = math.acos((w - R) / (R + off))
    for i in range(n + 1): a = math.pi + (a1 - math.pi) * i / n; L.append((x0 + R + (R + off) * math.cos(a), zs + (R + off) * math.sin(a)))
    return L + [(2 * c - x, z) for x, z in L[-2::-1]]
def parch(m, x0, x1, y0, y1, zs, h, th, mat=G, n=4, top=None, fill=G, sc=1., fsc=None, keep=None):
    """pointed arch of wedge stones, spandrels filled up to top. keep(i): which stones (0..2n-1) are still there"""
    I, O = parc(x0, x1, zs, h, n), parc(x0, x1, zs, h, n, th)
    for i in range(2 * n):
        if keep and not keep(i): continue
        a, b, c, d = I[i], I[i + 1], O[i], O[i + 1]; m.hull([(x, y, z) for x, z in (a, b, c, d) for y in (y0, y1)], (mat, 'stone') if mat in ROWS and mat != GT else mat, sc, axis=(b[0] - a[0], 0, b[1] - a[1]))
        if top is not None: m.hull([(x, y, z) for x, z in (c, d, (c[0], top), (d[0], top)) for y in (y0, y1)], fill, fsc or sc)
def lancet(m, cx, z0, w, h, y=0., d=7., fr=G, glass='tr_gothwin', f=6., n=3, sill=True, lit=0, rise=None, th=2.):
    """a tall pointed window on a wall whose face is at local y and looks to -y: the pane, a moulding that stands out d, a sill. Cheap enough for hundreds"""
    X0, X1 = cx - w / 2, cx + w / 2; r = rise or w * .92; zs = z0 + h - r; I, O = parc(X0, X1, zs, r, n), parc(X0, X1, zs, r, n, f)
    m.hull([(x, yy, z) for x, z in [(X0, z0), (X1, z0)] + I for yy in (y - 1.2, y + th)], lambda q: (glass, 'fit') if abs(q[1]) > .9 else IR)
    for i in range(2 * n): m.hull([(x, yy, z) for x, z in (I[i], I[i + 1], O[i], O[i + 1]) for yy in (y - d, y + th)], fr, .5, axis=(I[i + 1][0] - I[i][0], 0, I[i + 1][1] - I[i][1]))
    for a, b in ((X0 - f, X0), (X1, X1 + f)): m.box(a, y - d, z0, b, y + th, zs, fr, .5)
    if sill: m.hull([(x, yy, z) for x in (X0 - f - 3, X1 + f + 3) for yy, z in ((y - d - 4, z0 - 3), (y - d - 4, z0 - 6), (y + th, z0), (y + th, z0 - 10))], fr, .5)
    if lit: glow(m, (cx, y - d - 26, z0 + h * .5), lit)
def rose(m, cx, cz, r, y=0., d=10., n=16, fr=G, glass='tr_gothrose'):
    """round window with its moulding, on a wall at local y looking to -y"""
    P = [(cx + r * math.cos(2 * math.pi * (i + .5) / n), cz + r * math.sin(2 * math.pi * (i + .5) / n)) for i in range(n)]; f = r * .16
    m.hull([(x, yy, z) for x, z in P for yy in (y - 1.5, y + 2)], lambda q: (glass, 'fit') if abs(q[1]) > .9 else IR)
    for i in range(n):
        a, b = [2 * math.pi * (i + .5 + j) / n for j in (0, 1)]; m.hull([(cx + q * math.cos(t), yy, cz + q * math.sin(t)) for t in (a, b) for q, yy in ((r, y - d * .4), (r + f, y - d), (r + f * 1.5, y - d * .6), (r, y + 2), (r + f * 1.5, y + 2))], fr, .5, axis=(-math.sin((a + b) / 2), 0, math.cos((a + b) / 2)))
def slit(m, cx, z0, h, y=0., w=9., mat=IR, fr=G):
    """an arrow slit"""
    m.box(cx - w / 2, y - .8, z0, cx + w / 2, y + 1, z0 + h, mat, .5); m.box(cx - w / 2 - 5, y - 3, z0 - 5, cx + w / 2 + 5, y + 1, z0, fr, .5); m.hull([(x, yy, z) for x, z in ((cx - w / 2 - 5, z0 + h), (cx + w / 2 + 5, z0 + h), (cx, z0 + h + w), (cx - w / 2 - 5, z0 + h + 4), (cx + w / 2 + 5, z0 + h + 4)) for yy in (y - 3, y + 1)], fr, .5)
# ------------------------------------------------------------------------------------------------------------------ masonry
def ragged(m, x0, x1, y0, y1, z0, H, mat=G, sc=1., step=34, jag=16, holes=()):
    """a wall along x whose top has fallen in: H = [(x, z), ...] the height it still has; columns with slanting tops; holes = (x0, x1, z0, z1)"""
    n = max(1, round((x1 - x0) / step)); X = [x0 + (x1 - x0) * i / n for i in range(n + 1)]; hx, hz = [q[0] for q in H], [q[1] for q in H]; g = m.r
    X = [x if i in (0, n) else x + g.uniform(-.22, .22) * step for i, x in enumerate(X)]; J = [g.uniform(-1, 1) * jag for _ in range(2 * n)]
    for i, (a, b) in enumerate(zip(X, X[1:])):
        za, zb = np.interp(a, hx, hz) + J[2 * i], np.interp(b, hx, hz) + J[2 * i + 1]; za, zb = max(za, z0 + 3), max(zb, z0 + 3); L = [q for q in holes if q[0] < b - .1 and q[1] > a + .1]
        if not L: m.hull([(x, y, z) for x, zt in ((a, za), (b, zb)) for y in (y0, y1) for z in (z0, zt)], mat, sc); continue
        xs = sorted({a, b, *[min(max(v, a), b) for q in L for v in q[:2]]}); f = lambda x: za + (zb - za) * (x - a) / (b - a)
        for c, d in zip(xs, xs[1:]):
            if d - c < .5: continue
            z = z0
            for q in sorted([q for q in L if q[0] <= c + .05 and q[1] >= d - .05], key=lambda q: q[2]):
                if q[2] > z + .5: m.hull([(x, y, v) for x in (c, d) for y in (y0, y1) for v in (z, min(q[2], f(x)))], mat, sc)
                z = max(z, q[3])
            if min(f(c), f(d)) > z + 2: m.hull([(x, y, v) for x in (c, d) for y in (y0, y1) for v in (z, f(x))], mat, sc)
def corbels(m, x0, x1, y, z, n, o=-1, w=10, d=12, h=16, mat=G):
    """a row of little brackets under a cornice; the wall's face is at y, they stand out towards o"""
    with Loose(m):
      for i in range(n): c = x0 + (x1 - x0) * (i + .5) / n; m.hull([(c + q * w / 2, yy, zz) for q in (-1, 1) for yy, zz in ((y, z), (y + o * d, z), (y + o * d, z - h * .35), (y, z - h))], mat, .5)
def pinnacle(m, x, y, z, s, h, mat=G, knob=True):
    """a small stone spire on a square foot"""
    m.box(x - s, y - s, z, x + s, y + s, z + h * .22, mat, .5); m.box(x - s * 1.25, y - s * 1.25, z + h * .22, x + s * 1.25, y + s * 1.25, z + h * .27, mat, .5); m.hull([(x + i * s * .92, y + j * s * .92, z + h * .27) for i in (-1, 1) for j in (-1, 1)] + [(x + i * s * .09, y + j * s * .09, z + h) for i in (-1, 1) for j in (-1, 1)], mat, .5)
    if knob: m.hull([(x + i * s * .34, y + j * s * .34, z + h * .93) for i, j in ((-1, 0), (1, 0), (0, -1), (0, 1))] + [(x, y, z + h * .93 - s * .4), (x, y, z + h * .93 + s * .55)], mat, .4)
def needle(m, x, y, z, r, h, n=8, mat=SL, flare=1.22, tip=True, a0=None):
    """a steep slate spire: swinging out at the eave, an iron finial on top"""
    e = r * flare; k = dict(a0=a0); m.cyl(x, y, z - 5, z, e * .96, e, n, G, .6, **k); m.cyl(x, y, z, z + h * .12, e, r * .80, n, mat, 1., **k); m.cyl(x, y, z + h * .12, z + h * .55, r * .80, r * .40, n, mat, 1., **k); m.cyl(x, y, z + h * .55, z + h, r * .40, r * .035, n, mat, 1., **k)
    if tip: finial(m, x, y, z + h - 4, max(2.2, r * .05), max(26, h * .16))
def finial(m, x, y, z, k, L): m.beam((x, y, z), (x, y, z + L), k, k, IR, .4); m.hull([(x + i * k * 1.9, y + j * k * 1.9, z + L * .3) for i, j in ((-1, 0), (1, 0), (0, -1), (0, 1))] + [(x, y, z + L * .3 + s * k * 2.2) for s in (-1, 1)], IR, .4)
def merl(m, x0, x1, y0, y1, z, mat=G, w=30, g=22, h=30, peak=10, gone=.0):
    """battlements with peaked caps along x; gone: share of them that has fallen"""
    n = max(1, int((x1 - x0 + g) / (w + g))); s = (x1 - x0 - n * w) / (n + 1)
    for i in range(n):
        if gone and m.r.random() < gone: continue
        a = x0 + s + i * (w + s); m.hull([(p, y, q) for y in (y0, y1) for p, q in ((a, z), (a + w, z), (a, z + h), (a + w, z + h), (a + w / 2, z + h + peak))], mat, 1.)
def gargoyle(m, x, y, z, a=0, s=1., mat=G, wings=1):
    """crouches on an edge and leans out along +x; about 90 s high. Brushes, for places that nobody can walk up to (near the player stands models/dusk_st_garg.glb)"""
    H = lambda P: m.hull([tuple(np.array(p) * s) for p in P], mat, .5 * s)
    with Loose(m), m.push(x, y, z, a):
        H([(-22, -13, 0), (-22, 13, 0), (4, -15, 0), (4, 15, 0), (-26, -9, 22), (-26, 9, 22), (-6, -13, 26), (-6, 13, 26)])                                   # haunches
        H([(-22, -11, 16), (-22, 11, 16), (-24, -8, 34), (-24, 8, 34), (14, -13, 34), (14, 13, 34), (10, -11, 52), (10, 11, 52), (-8, -10, 50), (-8, 10, 50)])     # trunk
        H([(10, -7, 40), (10, 7, 40), (26, -8, 46), (26, 8, 46), (8, -6, 54), (8, 6, 54), (24, -8, 64), (24, 8, 64), (36, -5, 47), (36, 5, 47), (35, -5, 54), (35, 5, 54)])     # neck and head
        for q in (-1, 1):
            H([(21, q * 4, 62), (27, q * 7, 62), (22, q * 8, 58), (12, q * 14, 82)]); H([(6, q * 7, 38), (16, q * 7, 38), (6, q * 15, 38), (15, q * 14, 38), (12, q * 8, 0), (22, q * 8, 0), (12, q * 14, 0), (22, q * 14, 0)])
            if wings: H([(-14, q * 8, 44), (-20, q * 9, 40), (-16, q * 11, 30), (-36, q * 30, 92), (-38, q * 32, 88)]); H([(-16, q * 10, 32), (-20, q * 9, 40), (-36, q * 30, 92), (-39, q * 31, 88), (-44, q * 40, 50), (-45, q * 38, 50)])
# ------------------------------------------------------------------------------------------------------------------ iron, cloth, light
def ironlamp(m, x, y, z, h=128, a=0, dl=300, lit=190, base=G, broken=False):
    """a street lamp of the old kings: stone foot, iron post, a crook with a lantern on it (towards local +x)"""
    with m.push(x, y, z, a):
        m.bev(-11, -11, -8, 11, 11, 14, base, 2.5, .5); m.beam((0, 0, 12), (0, 0, h), 5, 5, IR, .4); m.box(-5, -5, h * .55, 5, 5, h * .55 + 5, IR, .4)
        if broken: m.beam((0, 0, h), (15, 3, h + 12), 4, 4, IR, .4); return
        m.beam((0, 0, h - 3), (10, 0, h + 12), 4, 4, IR, .4); m.beam((10, 0, h + 12), (26, 0, h + 8), 4, 4, IR, .4); m.beam((26, 0, h + 9), (26, 0, h), 2.4, 2.4, IR, .4); m.hull([(-3, -3, h), (3, -3, h), (-3, 3, h), (3, 3, h), (0, 0, h + 17)], IR, .4)
        m.prop('lanternceil', (26, 0, h + 1)); glow(m, (26, 0, h - 34), lit, wait=1.5)
        if dl: m.dlight((26, 0, h - 30), dl, '1 0.58 0.28')
def cloth(m, x0, x1, y, z1, z0, tex='tr_dragonban', torn=0, th=1.4, pole=True):
    """a banner on a wall that looks to -y (local); torn: how ragged its lower end is"""
    w = x1 - x0
    if not torn: m.box(x0, y - th, z0, x1, y, z1, {'side': (tex, 'fit'), 'top': 'tr_clothr', 'bot': 'tr_clothr'})
    else:
        n = 4; Z = [z0 + torn * m.r.random() for _ in range(n + 1)]; H = z1 - z0; uv = lambda x, z: ((x - x0) / w, (z1 - z) / H)
        for i in range(n):
            a, b = x0 + w * i / n, x0 + w * (i + 1) / n; P = [(a, z1), (b, z1), (a, Z[i]), (b, Z[i + 1]), ((a + b) / 2, min(Z[i], Z[i + 1]) - torn * .35 * m.r.random())]
            m.hull([(x, yy, z) for x, z in P for yy in (y - th, y)], tex, uv=[uv(x, z) for x, z in P for _ in (0, 1)])
    if pole: m.beam((x0 - 7, y - th, z1), (x1 + 7, y - th, z1), 4, 4, IR, .4)
def candles(m, x, y, z, n, rad, lit=0, real=1, col=WARM):
    """burnt down candles standing together: cheap ones, and `real` with a flame"""
    for i in range(n):
        a = m.r.random() * 6.28; q = rad * m.r.random() ** .5; h = m.r.uniform(5, 13); px, py = x + q * math.cos(a), y + q * math.sin(a); m.cyl(px, py, z, z + h, 2.1, 1.7, 5, 'tr_clothc', .3)
        if i < real: m.prop('candle', (px, py, z + h - 5))
    if lit: glow(m, (x, y, z + 24), lit, col, 1.5)
def prismy(m, P, y0, y1, mat, sc=1., **k): m.hull([(x, y, z) for x, z in P for y in (y0, y1)], mat, sc, **k)      # an outline in x, z pulled along y
# ------------------------------------------------------------------------------------------------------------------ the bridges
def deckpiece(m, P, z0, z1, top='tr_cobble', side=G): m.hull([(x, y, z) for x, y in P for z in (z0, z1)], {'top': top, 'side': (side, 1.5), 'bot': (side, 1.5)}, 1.)
def bridge_gate():
    """the last bridge: level, x -500 .. 500, walkway 220 wide, z 0 = the road. The middle span has fallen; on the north side (+y) a strip of it still stands (one
    gap of 60 to jump), on the south side steps lead down to the one rib of the great arch that never fell"""
    m = M('dusk_bridge_gate', 1101); m.sky(); m.group(); W = 110
    # ---- piers: the banks at x -500..-420 and 420..500, the two great piers at +-165 .. +-245
    def pier(x0, x1, bank=0):
        c = (x0 + x1) / 2
        for z0, z1, e in ((-1400, -900, 26), (-900, -430, 13), (-430, -44, 0)):
            a, b = x0 - (e if bank != -1 else 0), x1 + (e if bank != 1 else 0); wbox(m, a, -W - e, z0, b, W + e, z1, GB, 1.5)
            if e: e1 = 13 if e == 26 else 0; a1, b1 = x0 - (e1 if bank != -1 else 0), x1 + (e1 if bank != 1 else 0); m.hull([(x, y, z1) for x in (a, b) for y in (-W - e, W + e)] + [(x, y, z1 + 20) for x in (a1, b1) for y in (-W - e1, W + e1)], G, 1.)      # weathering
        s = 1; q = lambda y: s * (W + y); w = 24                                               # buttress with set-offs on the north face
        prismy2 = lambda P, w_, mat, sc: m.hull([(c + i * w_, y, z) for i in (-1, 1) for y, z in P], mat, sc)
        prismy2(((q(0), -1400), (q(66), -1400), (q(0), -640), (q(56), -640)), w, GB, 1.5); prismy2(((q(0), -640), (q(56), -640), (q(30), -604), (q(0), -604)), w, G, 1.); prismy2(((q(0), -604), (q(30), -604), (q(30), -150), (q(0), -150)), w - 4, GB, 1.5); prismy2(((q(0), -150), (q(30), -150), (q(4), -108), (q(0), -108)), w - 4, G, 1.)
    pier(-500, -420, -1); pier(420, 500, 1); pier(-245, -165); pier(165, 245)
    for s in (-1, 1): wbox(m, s * 500, -W - 20, -1300, s * 560, W + 20, -8, GB, 1.5)      # runs on into the rock
    # ---- the narrow arches at both ends, and the great broken one
    for a, b in ((-420, -245), (245, 420)): parch(m, a, b, -W, W, -330, 250, 24, GB, 5, -44, GB, 1.2, 1.5)
    Z0, HH, TH, N = -330, 258, 30, 8; I = parc(-165, 165, Z0, HH, N); O = parc(-165, 165, Z0, HH, N, TH)
    def ring(y0, y1, idx, fill=True):
        for i in idx:
            a, b, c, d = I[i], I[i + 1], O[i], O[i + 1]; m.hull([(x, y, z) for x, z in (a, b, c, d) for y in (y0, y1)], (GB, 'stone'), 1.2, axis=(b[0] - a[0], 0, b[1] - a[1]))
            if fill and min(c[1], d[1]) < -47: m.hull([(x, y, z) for x, z in (c, d, (c[0], -44), (d[0], -44)) for y in (y0, y1)], GB, 1.5)
    ring(16, W, [0, 1, 2, 3, 4, 5, 6]); ring(28, W, [10, 11, 12, 13, 14, 15]); ring(-22, 16, [0, 1, 2]); ring(-10, 28, [13, 14, 15])      # what still stands under the deck, north side
    ring(-W, -58, range(2 * N), fill=False)                                                  # the rib that never fell
    xs, zs = [p[0] for p in O[:N + 1]], [p[1] for p in O[:N + 1]]; et = lambda x: float(np.interp(x, xs, zs))
    for s in (-1, 1):
        prismy(m, [(s * x, z) for x, z in ((-165, -330), (-165, -132), (-138, -132), (-150, et(-150)))], -W, -58, GB, 1.5)
        n = 7                                                                              # steps hacked into its back
        for i in range(n): a, b = -130 + 130 * i / n, -130 + 130 * (i + 1) / n; zt = -124 + (et(0) + 3 + 124) * (i + .5) / (n - .5); m.hull([(s * x, y, z) for x in (a, b) for y in (-106 + (i % 3), -60 - (i % 2) * 2) for z in (et(x) - 16, max(zt, et(b) + .5))], FL, .7)
    # ---- the deck
    top = 'tr_cobble'; D = lambda P: deckpiece(m, P, -44, 0, top, GB)
    for s in (-1, 1): wbox(m, s * 500, -W, -44, s * 165, W, 0, {'top': top, 'side': (GB, 1.5), 'bot': (GB, 1.5)}, 1.)
    D([(-165, 12), (-165, 110), (-96, 110), (-104, 14)]); D([(-104, 14), (-96, 110), (-40, 110), (-52, 22)]); D([(-52, 22), (-40, 110), (-12, 110), (-6, 62), (-20, 28)])      # north strip, west part
    D([(165, 20), (165, 110), (96, 110), (104, 24)]); D([(104, 24), (96, 110), (54, 110), (48, 84), (52, 34), (66, 26)])                                                  # and east part
    D([(-165, -40), (-165, 12), (-122, 13), (-138, -34)]); D([(-165, -100), (-165, -40), (-146, -36), (-150, -96)]); D([(165, -30), (165, 20), (118, 22), (132, -22)]); D([(165, -100), (165, -30), (146, -30), (150, -94)])
    for x, y, a, q in ((-60, 98, 12, 4), (92, 96, -20, 5), (-120, 62, 4, 3), (126, 60, 50, 4)): chunk(m, (x, y, q), (26, 18, 14), (a, 6, -5), GB)
    # ---- what fell: a flying strut lower down has caught some of it
    parch(m, -152, 152, -46, 46, -850, 140, 28, GB, 5, None, GB, 1.2)
    for x, y, z, s, a in ((-30, 8, -676, (120, 84, 44), (20, 9, 6)), (52, -12, -684, (76, 66, 44), (-34, 14, 8)), (8, 18, -640, (60, 40, 34), (60, 18, -12)), (-80, -10, -712, (52, 44, 40), (10, -22, 0)), (94, 14, -716, (44, 36, 40), (44, 24, 10))): chunk(m, (x, y, z), s, a, GB, .1, 2)
    # ---- cornice, corbels, pedestals, parapets with their gaps
    PED = [-462, -205, 205, 462]
    def par(u, v, s):
        if v - u >= 12: m.box(u, min(s * (W + 4), s * (W + 20)), 0, v, max(s * (W + 4), s * (W + 20)), 27, G, .8); m.hull([(x, s * (W + y), z) for x in (u, v) for y, z in ((1, 27), (23, 27), (1, 32), (23, 32), (12, 38))], G, .7)
    for s in (-1, 1):
        for u, v in ([(-500, -446), (-262, -165), (165, 262), (446, 500)] if s < 0 else [(-500, -165), (165, 500)]):
            m.hull([(x, y, z) for x in (u, v) for y, z in ((s * W, -30), (s * W, 0), (s * (W + 26), -8), (s * (W + 26), 0), (s * (W + 8), -30))], G, .7); corbels(m, u + 6, v - 6, s * W, -30, max(1, round((v - u) / 46)), s, 12, 16, 26)
        gaps = [(-446, -262), (262, 446), (-165, 165)] if s < 0 else [(-364, -322), (-165, 165), (300, 322)]; E = sorted({-500, 500, *[q for p in PED for q in (p - 24, p + 24)], *[q for g in gaps for q in g]})
        for u, v in zip(E, E[1:]):
            c = (u + v) / 2
            if any(abs(c - p) < 24 for p in PED) or any(g[0] < c < g[1] for g in gaps): continue
            par(u, v, s)
        if s > 0:
            par(-165, -118, s); ragged(m, -118, -62, W + 4, W + 20, 0, [(-118, 30), (-62, 6)], G, .8, 28, 5); ragged(m, 104, 165, W + 4, W + 20, 0, [(104, 5), (165, 30)], G, .8, 28, 5)
            for u, v in ((-165, -62), (104, 165)): m.box(u, W, -30, v, W + 22, 0, G, .7)
        for p in PED:      # pedestals with the kneeling knights
            y = s * (W + 24); m.box(p - 25, y - 33, -30, p + 25, y + 33, 9, G, .8); m.box(p - 21, y - 29, 9, p + 21, y + 29, 42, G, .8); m.bev(p - 26, y - 34, 42, p + 26, y + 34, 52, G, 3, .7)
            m.hull([(p + i * 25, y + j * 33, -30) for i in (-1, 1) for j in (-1, 1)] + [(p + i * 8, s * W, -104) for i in (-1, 1)], GB, 1.)
            if (p, s) == (-205, -1): chunk(m, (p, y, 60), (34, 30, 20), (20, 4, -3), G, .15, 2)      # this one fell
            else: model(m, 'dusk_st_knight', (p, y, 52), -90 * s + (4 if p > 0 else -3), .88)
    model(m, 'dusk_st_knight', (-292, -36, 10), 200, .88, 84); clipbox(m, -330, -62, 0, -262, -12, 26)      # and lies on the road
    heap(m, -262, -78, 0, 34, 6, 14, 30); heap(m, 224, -64, 0, 40, 6, 14, 30); heap(m, -148, 4, 0, 12, 2, 16, 24); heap(m, 330, 70, 0, 40, 5, 12, 26)
    # ---- the hidden way: steps on the outside, behind the statue, a landing on the great pier, the rib
    for s in (-1, 1):
        for i in range(11): x0 = s * (424 - i * 14.2); x1 = s * (424 - (i + 1) * 14.2); z = -(i + 1) * 12; m.hull([(x, y, zz) for x in (x0, x1) for y, zz in ((-W, z), (-W - 54, z), (-W - 54, z - 13), (-W, z - 46))], {'top': FL, 'side': G, 'bot': G}, .7)
        m.hull([(s * x, y, z) for x in (267.8, 130) for y, z in ((-W, -132), (-W - 54, -132), (-W - 54, -146), (-W, -190))], {'top': FL, 'side': G, 'bot': GB}, .7); m.hull([(s * x, y, z) for x, z in ((165, -132), (130, -132), (165, -150), (134, -150)) for y in (-W, -58)], {'top': FL, 'side': GB, 'bot': GB}, .7)
        m.hull([(x, y, z) for x in (s * 424, s * 446) for y, z in ((-W, 0), (-W - 54, 0), (-W - 54, -14), (-W, -46))], {'top': FL, 'side': G, 'bot': G}, .7)
    # ---- light: one lamp at each end still burns
    ironlamp(m, -484, 92, 0, 128, -90, 330); ironlamp(m, 484, -88, 0, 128, 90, 330); ironlamp(m, -480, -90, 0, 92, 90, 0, broken=True); return m
class Tube:
    """a round tower as cells: n sides, k rings along its axis (local z). Built with exact picture coordinates, so it may lie on its side"""
    def __init__(s, m, ro, ri, n, Z, mat=G, sc=1., a0=0., taper=0.): s.m, s.ro, s.ri, s.n, s.Z, s.mat, s.sc, s.a0, s.tp = m, ro, ri, n, Z, mat, sc, a0, taper; s.rep = max(1, round(2 * math.pi * ro / (128 * sc)))
    def cell(s, i, k, z0=None, z1=None, ro=None, ri=None, top=None, mat=None):
        """top = (za, zb): the upper end slants from one edge to the other"""
        a, b = [2 * math.pi * (i + j) / s.n + s.a0 for j in (0, 1)]; z0 = s.Z[k] if z0 is None else z0; z1 = s.Z[k + 1] if z1 is None else z1; zt = top or (z1, z1); P = []; W = []
        for j, t in enumerate((a, b)):
            for r, o in ((ro or s.ro, 0), (ri or s.ri, 1)):
                for z in (z0, zt[j]): q = r - s.tp * z; P.append((q * math.cos(t), q * math.sin(t), z)); W.append(((i + j) / s.n * s.rep, -z / (128 * s.sc)))
        s.m.hull(P, mat or s.mat, s.sc, uv=W, caps=(0, 0, 1))
def tubewall(T, H, gone=()):
    """the wall of a round tower that has fallen in: H = the height left at every edge, gone = (side, ring) of holes"""
    for i in range(T.n):
        h0, h1 = H[i], H[(i + 1) % T.n]; z = T.Z[0]
        for k in range(len(T.Z) - 1):
            if T.Z[k + 1] > min(h0, h1): break
            (i, k) in gone or T.cell(i, k); z = T.Z[k + 1]
        if max(h0, h1) > z + 5: T.cell(i, 0, z0=z, z1=z, top=(max(h0, z + 1), max(h1, z + 1)))
def pierstack(m, x0, x1, W, Z, mat=GB, sc=1.5, step=12, cap=G, sides=(1, 1)):
    """a pier that gets thicker downwards: Z = heights of the set-offs from the top down"""
    for i, (a, b) in enumerate(zip(Z, Z[1:])):
        e = step * i; u, v = x0 - e * sides[0], x1 + e * sides[1]; wbox(m, u, -W - e, b, v, W + e, a, mat, sc)
        if i: d = step; m.hull([(x, y, a) for x in (u, v) for y in (-W - e, W + e)] + [(x, y, a + d * 1.5) for x in (u + d * sides[0], v - d * sides[1]) for y in (-W - e + d, W + e - d)], cap, 1.)
def bridge_a():
    """the oldest bridge, x -450 .. 450, 240 wide. Its middle has fallen; the watchtower that stood beside it lies across the gap: one walks through it, or
    climbs over the blocks at the west end onto its back"""
    m = M('dusk_bridge_a', 1102); m.sky(); m.group(); r = m.r; W = 120; S = 'tr_cobble'; SD = {'top': S, 'side': (GB, 1.5), 'bot': (GB, 1.5)}
    for s in (-1, 1):
        q = (0, 1) if s < 0 else (1, 0); a, b = sorted((s * 450, s * 392)); pierstack(m, a, b, W, (-34, -420, -1240), sides=q); a, b = sorted((s * 217, s * 137)); pierstack(m, a, b, W, (-34, -300, -700, -1240)); wbox(m, s * 450, -W - 16, -1200, s * 510, W + 16, -8, GB, 1.5)
        a, b = sorted((s * 392, s * 217)); parch(m, a, b, -W, W, -168, 98, 22, GB, 4, -34, GB, 1.2, 1.5); wbox(m, s * 450, -W, -34, s * 172, W, 0, SD)
        for y in (-1, 1):                                                       # cutwaters
            c = s * 177
            for z0, z1, d in ((-1240, -700, 78), (-700, -300, 60), (-300, -90, 44)): e = 40 + (12 if z0 < -300 else 0) + (12 if z0 < -700 else 0); m.hull([(c - e, y * W, z) for z in (z0, z1)] + [(c + e, y * W, z) for z in (z0, z1)] + [(c, y * (W + d), z) for z in (z0, z1)], GB, 1.5); m.hull([(c - e, y * W, z1), (c + e, y * W, z1), (c, y * (W + d), z1), (c, y * W, z1 + d * .9)], G, 1.)
    # what is left of the middle arch
    I, O = parc(-137, 137, -168, 118, 6), parc(-137, 137, -168, 118, 6, 24)
    for idx, y0, y1 in (((0, 1), -W, W), ((2,), -W, 40), ((10, 11), -W, W), ((9,), -30, W)):
        for i in idx:
            a, b, c, d = I[i], I[i + 1], O[i], O[i + 1]; m.hull([(x, y, z) for x, z in (a, b, c, d) for y in (y0, y1)], (GB, 'stone'), 1.2, axis=(b[0] - a[0], 0, b[1] - a[1]))
            if min(c[1], d[1]) < -36: m.hull([(x, y, z) for x, z in (c, d, (c[0], -34), (d[0], -34)) for y in (y0, y1)], GB, 1.5)
    D = lambda P: deckpiece(m, P, -34, 0, S, GB)
    D([(-172, -120), (-172, -40), (-118, -44), (-104, -84), (-122, -120)]); D([(-172, -40), (-172, 40), (-128, 36), (-118, -44)]); D([(-172, 40), (-172, 120), (-140, 120), (-128, 36)]); D([(172, 120), (172, 30), (112, 40), (100, 88), (126, 120)]); D([(172, 30), (172, -50), (126, -44), (112, 40)]); D([(172, -50), (172, -120), (146, -120), (126, -44)])
    # ---- the tower, broken in two: its foot at x -262, its crown at x 330. Inside 206 across, floor about z -10
    RO, RI, n = 130, 106, 12; low = 0                                        # with pitch 90 local +x looks down, so side 0 (round angle 0) is the floor
    with Tilt(m, (-262, 0, 92), 0, 90, 0):
        T = Tube(m, RO, RI, n, [0, 48, 96, 144, 192, 240, 288], GB, 1.25, -math.pi / n)
        for k in range(6):
            for i in range(n):
                if (k, i) in ((3, 0), (1, 5), (1, 6), (4, 7), (4, 8), (3, 3), (3, 9)): continue      # the floor window, holes in the roof, windows in the sides
                if k == 0: z = r.uniform(-34, 26, 2); T.cell(i, 0, top=None, z0=None) if i in (0, 1, 11) else T.cell(i, 0, z0=max(0, z[0])); continue
                if k == 5: z = r.uniform(-20, 16); T.cell(i, 5, top=(288 + z * (i not in (0, 1, 11)), 288 + r.uniform(-18, 14) * (i not in (0, 1, 11)))); continue
                T.cell(i, k)
        for z in (0, 0): pass
        for i in (2, 4, 6, 8, 10): T.cell(i, 0, z0=-r.uniform(14, 40), z1=2)
        for k in range(22):                                                  # the winding stair, now teeth in the wall
            a = k * .37 + .9; d = (a + math.pi) % (2 * math.pi) - math.pi
            if abs(d) < .95: continue
            z = 18 + k * 12.; m.hull([(q * math.cos(a + e), q * math.sin(a + e), z + h) for q, e in ((RI + 6, -.19), (RI + 6, .19), (RI - 42, -.10), (RI - 42, .10)) for h in (0, 8)], G, .6)
        for y in (-66, -22, 24, 70): x = math.sqrt(108 ** 2 - y * y); m.beam((-x, y, 104), ((x if abs(y) > 50 else -x + r.uniform(16, 44)), y, 104), 9, 11, 'tr_logs', .4)      # beams of a floor
        for y in (-94, 82): m.hull([(x, y + e, z) for x in (-40, 34) for e in (0, 13) for z in (110, 114)], DP, .5)
    with Tilt(m, (42, -4, 86), 3, 90, 0):
        T = Tube(m, RO, RI, n, [0, 48, 96, 144, 192, 240, 288], GB, 1.25, -math.pi / n)
        for k in range(6):
            for i in range(n):
                if (k, i) in ((2, 1), (3, 6), (3, 7), (4, 6), (1, 3), (1, 9), (4, 4)): continue
                if k == 0 and i not in (0, 1, 11): T.cell(i, 0, z0=max(0, r.uniform(-20, 28))); continue
                T.cell(i, k)
        for i in range(n):                                                   # the crown: corbels, a ring, battlements
            T.cell(i, 5, z0=236, z1=262, ro=RO + 8, ri=RO - 2, mat=G); T.cell(i, 5, z0=258, z1=296, ro=RO + 18, ri=RI, mat=GB)
            if i % 2 == 0 and i not in (4, 0): T.cell(i, 5, z0=296, z1=330, ro=RO + 18, ri=RO - 8, mat=GB)
        for y in (-60, 58): x = math.sqrt(108 ** 2 - y * y); m.beam((-x, y, 168), (x, y, 168), 9, 11, 'tr_logs', .4)
        for k in range(12):
            a = k * .37 + 2.2; d = (a + math.pi) % (2 * math.pi) - math.pi
            if abs(d) < .95: continue
            z = 60 + k * 12.; m.hull([(q * math.cos(a + e), q * math.sin(a + e), z + h) for q, e in ((RI + 6, -.19), (RI + 6, .19), (RI - 42, -.10), (RI - 42, .10)) for h in (0, 8)], G, .6)
        m.beam((-132, 0, 290), (-150, 8, 440), 6, 6, 'tr_logs', .4, round_=6)                                 # flagpole, its rag
    m.hull([(410, y, z) for y, z in ((2, 238), (4, 238))] + [(478, 9, 252), (478, 11, 252)] + [(416, y, 150) for y in (2, 4)] + [(462, y, 128) for y in (7, 9)], 'tr_clothr', .8)
    # broken masonry round both ends of it: also the way up onto its back
    for x, y, h, w in ((-404, -76, 40, 58), (-352, -90, 82, 62), (-312, -74, 124, 56), (-284, -48, 168, 50)):
        for z0 in range(0, h, 42):
            with m.push(x + r.uniform(-4, 4), y + r.uniform(-4, 4), 0, r.uniform(-14, 14)): m.bev(-w / 2, -w * .46, z0 - (2 if z0 == 0 else 0), w / 2, w * .46, z0 + min(42, h - z0), GB, 2.5, 1.)
    heap(m, -300, 88, 0, 40, 6, 22, 42); heap(m, -278, -84, 0, 36, 4, 18, 34); heap(m, 372, 86, 0, 38, 5, 18, 38); heap(m, 384, -84, 0, 36, 5, 18, 36); heap(m, -330, 60, 0, 60, 3, 10, 18)
    # low walls along the road
    for s in (-1, 1):
        for y in (-1, 1):
            a, b = sorted((s * 450, s * (356 if y * s < 0 else 338))); H = [(a, 26), (b, 6)] if s < 0 else [(a, 6), (b, 26)]; ragged(m, a, b, *sorted((y * W, y * (W - 15))), 0, H, GB, 1., 30, 5); m.box(min(s * 452, s * 424), min(y * (W + 4), y * (W - 20)), 0, max(s * 452, s * 424), max(y * (W + 4), y * (W - 20)), 44, G, .8); m.hull([(s * x, y * (W - 8 + q), z) for x in (420, 456) for q in (-15, 15) for z in (44, 50)] + [(s * 438, y * (W - 8), 62)], G, .8)
    m.prop('lantern', (-438, 112, 62)); glow(m, (-430, 96, 78), 210); m.dlight((-420, 90, 80), 300, '1 0.58 0.28')
    m.beam((8, 44, 190), (8, 44, 132), 1.6, 1.6, IR, .3); m.prop('lanternceil', (8, 44, 134)); glow(m, (8, 30, 100), 200); m.dlight((8, 34, 100), 320, '1 0.58 0.28')      # somebody has hung a light in the crack
    glow(m, (240, 0, 90), 110, MOON); model(m, 'dusk_skel_lie', (-196, 58, 2), 60); return m
def bridge_b():
    """planks and ropes, x -380 .. 380 between the two landings (stone, to x +-470), 110 wide, 70 deep in the middle. The gaps between planks are 32 at most: nobody falls through who doesn't walk off the side"""
    m = M('dusk_bridge_b', 1103); m.sky(); m.group(); r = m.r; Lh = 380; sag = 74; Z = lambda x: -sag * (1 - (x / Lh) ** 2)
    miss = {7, 13, 14, 19, 23, 24, 29, 34, 35}; N = 42; pitch = 2 * Lh / N; tilt = {11: 9, 17: -8, 27: 10, 32: -7}
    for i in range(N):
        if i in miss: continue
        x = -Lh + pitch * (i + .5) + 4.4 * ({i + 1, i + 2} <= miss) - 4.4 * ({i - 1, i - 2} <= miss); a = math.atan(2 * sag * x / Lh ** 2); w = 13.6; y0, y1 = -57 + r.uniform(-4, 4), 57 + r.uniform(-4, 4); t = tilt.get(i, r.uniform(-1.2, 1.2))
        if i in (21, 30): y1 = 14                                            # broken off short
        with Tilt(m, (x, 0, Z(x)), r.uniform(-1.6, 1.6), -math.degrees(a), t * .5): m.box(-w / 2, y0, -4.5, w / 2, y1, 0, DP, .5)
    X = np.linspace(-Lh, Lh, 21); H = lambda x: Z(x) + 44 + 6 * (x / Lh) ** 2; g_ = Loose(m); g_.__enter__()
    for y in (-50, 50):
        for a, b in zip(X, X[1:]): m.beam((a, y, Z(a) - 7), (b, y, Z(b) - 7), 5, 5, 'tr_logs', .3, ends='tr_logs')      # carrying ropes
    for y in (-60, 60):
        for k, (a, b) in enumerate(zip(X, X[1:])):
            if y > 0 and k in (11, 12): continue                            # torn here
            m.beam((a, y, H(a)), (b, y, H(b)), 4, 4, 'tr_logs', .3, ends='tr_logs')
        for k, x in enumerate(X):
            if y > 0 and k == 12: continue
            m.beam((x, y * .86, Z(x) - 8), (x, y, H(x)), 2.2, 2.2, 'tr_logs', .3, ends='tr_logs')
    for x, z in ((X[11], 0), (X[13], 0)): m.beam((x, 60, H(x)), (x + (14 if x < 90 else -10), 64, Z(x) - 40), 3.4, 3.4, 'tr_logs', .3)      # the torn ends hang down
    g_.__exit__()
    for y in (-1, 1):
        for a, b in zip(X[::2], X[2::2]):
            if y > 0 and abs(a - 76) < 1: continue
            clip(m, [(x, y * q, Z(x) + z) for x in (a, b) for q in (58, 64) for z in (-10, 58)])
    # ---- landings
    for s in (-1, 1):
        q = (1, 0) if s > 0 else (0, 1); a, b = sorted((s * 380, s * 470)); wbox(m, a, -110, -26, b, 110, 0, {'top': 'tr_cobble', 'side': (GB, 1.5), 'bot': (GB, 1.5)}); pierstack(m, a, b, 110, (-26, -330, -760, -1240), sides=q); wbox(m, s * 470, -126, -1200, s * 530, 126, -8, GB, 1.5)
        for y, z, R_ in ((-70, -300, 70), (40, -520, 90), (-30, -800, 110), (80, -1000, 100)): m.rock((s * 392, y, z), R_, RK, 1.4, sq=(.7, 1.1, 1.3))
        for y in (-66, 66):                                                  # posts, crossbeam
            m.box(s * 398 - 13, y - 13, -4, s * 398 + 13, y + 13, 10, G, .6); m.beam((s * 398, y, 6), (s * 398, y, 168), 15, 15, 'tr_logs', .4, round_=8); m.beam((s * 398, y, 52), (s * 452, y * 1.1, 0), 7, 7, 'tr_logs', .4, round_=6); m.beam((s * 380, y * .92, H(s * 380)), (s * 398, y, 58), 5, 5, 'tr_logs', .3); [m.tube(s * 398, y, z, z + 7, 10.5, 7, 8, 'tr_logs', .3) for z in (52, 60)]
        m.beam((s * 398, -92, 160), (s * 398, 92, 160), 13, 14, 'tr_logs', .4, round_=8, ends='tr_logend'); m.beam((s * 398, -80, 138), (s * 398, 80, 146), 8, 9, 'tr_logs', .4, round_=6)
        for y in (-34, 30): m.beam((s * 398, y, 154), (s * 398, y, 132), 1.6, 1.6, IR, .3)
        m.prop('lanternceil', (s * 398, 30, 134)); glow(m, (s * 398, 30, 104), 220); m.dlight((s * 398, 30, 106), 330, '1 0.58 0.28')
        ragged(m, *sorted((s * 470, s * 414)), 96, 112, 0, [(-470, 30), (-414, 22), (414, 22), (470, 30)], GB, 1., 28, 6)
    m.box(-402, -26, 74, -399, 24, 120, {'side': DP}, .5) if 0 else None
    with Tilt(m, (-404, -34, 110), 90, 0, 6): m.box(-24, -2, -11, 24, 2, 12, DP, .45); m.hull([(q, -3.4, z) for q, z in ((-12, 4), (12, 4), (0, -7))] + [(q, -2, z) for q, z in ((-12, 4), (12, 4), (0, -7))], 'tr_clothr', .4)      # a warning, painted red
    for x in (X[4], X[10], X[16]): m.prop('lantern', (x, -60, H(x) - 10)) if 0 else m.prop('lanternceil', (x, -62, H(x) - 2)); glow(m, (x, -44, H(x) - 26), 150)
    # ---- the wagon: its front wheels have gone through the planks at the west end
    with Tilt(m, (-346, -27, -2), 5, 15, -4):
        m.box(-58, -25, 20, 40, 25, 25, DP, .5); [m.box(-58, y, 25, 40, y + 3, 42, DP, .5) for y in (-25, 22)]; m.box(-58, -22, 25, -55, 22, 42, DP, .5); m.beam((-40, -34, 15), (-40, 34, 15), 5, 5, 'tr_logs', .4); m.beam((26, -34, 15), (26, 34, 15), 5, 5, 'tr_logs', .4)
        for x, y in ((-40, -32), (-40, 32), (26, -32)): wheel(m, x, y, 15, 19)
        m.beam((40, 0, 22), (92, 6, 10), 5, 5, 'tr_logs', .4); m.rock((-20, 2, 34), 16, 'tr_clothc', .5, 14, (1.4, 1, .7), .15); m.rock((14, -8, 32), 13, 'tr_clothc', .5, 14, (1.2, 1, .7), .15); m.box(-50, -18, 25, -34, 2, 41, 'tr_boards', .5)
    wheel(m, -430, 74, 17, 19, 30, 70); m.prop('barrel', (-440, -80, 0)); m.prop('prop_crate', (-428, -48, 0), 30); return m
def wheel(m, x, y, z, R=20, yaw=0, lean=0, n=10, w=4, mat='tr_logs'):
    """a cart wheel whose axle runs along local y"""
    with Loose(m), Tilt(m, (x, y, z), yaw, 0, lean):
        for k in range(n): m.hull([(q * math.cos(t), o, q * math.sin(t)) for t in (2 * math.pi * k / n, 2 * math.pi * (k + 1) / n) for q in (R, R - 4.5) for o in (-w / 2, w / 2)], mat, .4)
        for k in range(0, n, 2): t = 2 * math.pi * (k + .5) / n; m.beam((0, 0, 0), ((R - 3) * math.cos(t), 0, (R - 3) * math.sin(t)), 2.6, 2.6, mat, .4)
        m.beam((0, -w, 0), (0, w, 0), 7, 7, mat, .4, round_=6)
def cagething(m, x, y, z, R=24, skel=True, yaw=0, pitch=0):
    """an iron cage (models/dusk_cage.glb, 84 high at R 24), z = its floor"""
    k = R / 24.; model(m, 'dusk_cage', (x, y, z), yaw, round(k, 3), pitch)
    if skel: model(m, 'dusk_skel_sit', (x - 3, y, z + 2), yaw, round(.9 * k, 3))
def bridge_c():
    """a covered viaduct, x -500 .. 500, inside 180 wide and 190 high, windows on both sides, slate roof; holes in the floor and the roof. 8 empty pedestals"""
    m = M('dusk_bridge_c', 1104); m.sky(); m.group(); r = m.r; W = 90; T = 18; H = 190; RD = 330; B = [-500 + 100 * i for i in range(11)]
    # ---- piers and arches under it: two ribs, the floor lies between them on beams
    for x in (-300, -100, 100, 300): pierstack(m, x - 25, x + 25, W + T, (-26, -340, -760, -1250))
    for s in (-1, 1): a, b = sorted((s * 500, s * 455)); pierstack(m, a, b, W + T, (-26, -400, -1250), sides=(0, 1) if s < 0 else (1, 0)); wbox(m, s * 500, -W - T - 14, -1200, s * 560, W + T + 14, -8, GB, 1.5)
    for a, b in ((-455, -325), (-275, -125), (-75, 75), (125, 275), (325, 455)):
        for y0, y1 in ((-W - T, -W + 26), (W - 26, W + T)): parch(m, a, b, y0, y1, -196, 140, 18, GB, 4, -26, GB, 1.2, 1.5)
    for x in range(-470, 480, 47):
        if not any(abs(x - p) < 32 for p in (-300, -100, 100, 300)) and x not in (-0, 47, -47): m.box(x - 6, -W + 26, -26, x + 6, W - 26, -14, G, .8)
    # ---- the floor in slabs, some are gone: none of the ways past the holes is narrower than 80
    HOLES = [(-260, -20, 46), (4, -40, 62), (214, 36, 44), (390, -44, 34)]
    for i in range(20):
        for j in range(5):
            x0, x1, y0, y1 = -500 + 50 * i, -450 + 50 * i, -W + 36 * j, -W + 36 * (j + 1); c = ((x0 + x1) / 2, (y0 + y1) / 2)
            near = [(hx, hy, R_) for hx, hy, R_ in HOLES if math.hypot(c[0] - hx, c[1] - hy) < R_]
            if near:                                                         # broken edges: a corner of the slab may still be there
                hx, hy, R_ = near[0]
                if math.hypot(c[0] - hx, c[1] - hy) > R_ * .55: q = sorted([(x0, y0), (x1, y0), (x0, y1), (x1, y1)], key=lambda p: -math.hypot(p[0] - hx, p[1] - hy)); m.hull([(x, y, z) for x, y in q[:3] for z in (-14, -.5)], FL, .7)
                continue
            m.box(x0, y0, -14, x1, y1, r.choice([0, 0, 0, -1, -1.6]), FL, .7, trim=False)
    for y0, y1 in ((-W - T, -W), (W, W + T)): wbox(m, -500, y0, -26, 500, y1, 0, G)
    # ---- walls: a pointed window in every bay, a buttress between two; two bays have fallen out
    for s in (-1, 1):
        y0, y1 = sorted((s * W, s * (W + T)))
        for i, (a, b) in enumerate(zip(B, B[1:])):
            c = (a + b) / 2
            if (s, i) in ((1, 3), (-1, 7)): ragged(m, a, b, y0, y1, 0, [(a, 96), (c, 22), (b, 70)], G, 1., 25, 12); continue
            wbox(m, a, y0, 0, b, y1, 36, G); wbox(m, a, y0, 36, c - 27, y1, 104, G); wbox(m, c + 27, y0, 36, b, y1, 104, G); parch(m, c - 27, c + 27, y0, y1, 104, 48, 9, G, 3, H, G, .7, 1.); [wbox(m, u, y0, 104, v, y1, H, G) for u, v in ((a, c - 36), (c + 36, b))]
            m.box(c - 33, min(s * (W - 3), s * (W + T + 5)), 32, c + 33, max(s * (W - 3), s * (W + T + 5)), 37, G, .6)
            if (i + (s > 0)) % 3 == 0: m.beam((c, s * (W + 9), 36), (c, s * (W + 9), 150), 3, 3, IR, .3); m.beam((c - 27, s * (W + 9), 84), (c + 27, s * (W + 9), 84), 3, 3, IR, .3); m.beam((c - 13, s * (W + 9), 36), (c - 13, s * (W + 9), 138), 3, 3, IR, .3)
        for i, x in enumerate(B[1:-1]):
            q = lambda d: s * (W + T + d); m.hull([(x + k * 11, y, z) for k in (-1, 1) for y, z in ((q(0), -90), (q(24), -50), (q(24), 96), (q(10), 118), (q(10), 172), (q(0), 184))], G, 1.)
            if (i + (s > 0)) % 4 == 1: gargoyle(m, x, q(8), 176, 90 * s, .62, wings=0)
        m.box(-500, min(s * (W + T), s * (W + T + 8)), H - 6, 500, max(s * (W + T), s * (W + T + 8)), H + 4, G, .7)
    # ---- roof: trusses, slates in pieces
    k = (RD - H) / (W + T + 12); L = math.hypot(W + T + 12, RD - H); gone = {(3, 1, 0), (3, 1, 1), (4, 1, 1), (3, -1, 1), (9, -1, 0), (10, -1, 0), (10, -1, 1), (10, 1, 1), (11, 1, 1), (11, 1, 0), (15, 1, 0), (15, 1, 1), (16, 1, 1), (17, -1, 1), (6, -1, 0)}
    for s in (-1, 1):
        P = lambda t, o: (s * ((W + T + 16) * (1 - t) + s * 0) + s * o * k / math.hypot(1, k), H + (RD - H + 0) * t + o / math.hypot(1, k))
        for i in range(20):
            for j in (0, 1):
                if (i, s, j) in gone: continue
                t0, t1 = j / 2, (j + 1) / 2; x0, x1 = -500 + 50 * i, -450 + 50 * i; top = P(t0, 7); jag = r.uniform(-.05, .05) if (i, s, 1 - j) in gone else 0; t0, t1 = (t0 + jag, t1) if j else (t0, t1 + jag)
                pt = P(0, 7); L_ = math.hypot(W + T + 16, RD - H); m.hull([(x, *P(t, o)) for x in (x0, x1) for t in (t0, t1) for o in (0, 7)], lambda n: (SL, {'at': (0, *pt), 'sv': L_ / (12.8 * round(L_ / 12.8)), 'su': 1., 'phase': PHASE.get(SL, 0)}) if n[2] > .1 else DP, 1.)
        with Loose(m):
            for i in range(1, 20): x = -500 + 50 * i; (i % 2 == 0 or r.random() < .7) and m.beam((x, *P(0, -5)), (x, *P(.99, -5)), 6, 8, DP, .5)
    m.beam((-506, 0, RD + 4), (506, 0, RD + 4), 12, 10, SL, .6)
    with Loose(m):
      for x in B[1:-1]: m.beam((x, -W - 4, H - 2), (x, W + 4, H - 2), 11, 12, DP, .5); m.beam((x, 0, H), (x, 0, RD - 8), 8, 8, DP, .5); [m.beam((x, s * 8, H + 14), (x, s * 52, RD - 72), 6, 6, DP, .5) for s in (-1, 1)]
    # ---- portals: gables over the ends, piers beside them
    for s in (-1, 1):
        x0, x1 = sorted((s * 500, s * 478)); prismx = lambda P, mat, sc=1.: m.hull([(x, y, z) for x in (x0, x1) for y, z in P], mat, sc)
        for q in (-1, 1): prismx([(q * 62, 0), (q * W, 0), (q * 62, H), (q * W, H)], G)
        with m.push(s * 489, 0, 0, 90): parch(m, -62, 62, -11, 11, 104, 74, 12, G, 5, H + 6, G, .8, 1.)
        prismx([(-W - T - 10, H), (W + T + 10, H), (0, RD + 18)], G); prismx([(-W - T - 20, H - 6), (-W - T - 20, H + 4), (0, RD + 34), (0, RD + 18), (-W - T, H - 6)], G); prismx([(W + T + 20, H - 6), (W + T + 20, H + 4), (0, RD + 34), (0, RD + 18), (W + T, H - 6)], G)
        with m.push(s * 500, 0, 0, 90 * s): rose(m, 0, 238, 20, 0, 6, 12)
        model(m, 'dusk_st_garg', (s * 489, 0, RD + 30), 180 if s < 0 else 0, .8)
        for q in (-1, 1):
            y = q * (W + T + 24); m.hull([(s * x, yy, z) for x, d in ((500, 0), (454, 0)) for yy, z in ((y - 24, -60), (y + 24, -60), (y - 24, 108), (y + 24, 108), (q * (W + T), -120))], G, 1.); m.bev(s * 477 - 27, y - 28, 108, s * 477 + 27, y + 28, 120, G, 3, .8)
    for x, s in ((-300, 1), (-100, -1), (100, 1), (300, -1)): y = s * (W - 21); m.box(x - 19, y - 19, 0, x + 19, y + 21, 48, G, .8); m.bev(x - 23, y - 23, 48, x + 23, y + 21, 58, G, 2.5, .7)
    # ---- the cage over the hole
    m.beam((-100, -40, H + 6), (100, -40, H + 6), 9, 9, DP, .5)
    with Loose(m): chain(m, (4, -40, H - 8), (4, -40, 152), 0, 4.5); cagething(m, 4, -40, 70, 24, yaw=70)
    clip(m, [(4 + 25 * math.cos(a), -40 + 25 * math.sin(a), z) for a in np.arange(8) * math.pi / 4 for z in (66, 150)])
    # ---- rubble under the fallen bays, light
    heap(m, -150, 60, 0, 30, 7, 12, 28, G); heap(m, 250, -62, 0, 28, 6, 12, 26, G); heap(m, -330, -60, 0, 24, 5, 8, 18, SL); heap(m, 60, 60, 0, 26, 5, 8, 18, SL)
    for x, s in ((-400, -1), (-200, 1), (200, -1), (400, 1)):
        y = s * (W - 2); m.beam((x, y, 132), (x, y - s * 24, 132), 4, 4, IR, .3); m.beam((x, y, 116), (x, y - s * 16, 131), 3, 3, IR, .3); lit = x in (-400, 200)
        if lit: m.prop('lanternceil', (x, y - s * 22, 131)); glow(m, (x, y - s * 26, 100), 230); m.dlight((x, y - s * 30, 100), 330, '1 0.58 0.28')
        else: chain(m, (x, y - s * 22, 131), (x + 3, y - s * 20, 96), 0, 2.4)
    m.light((0, 0, 260), 150, col=MOON, wait=1.); return m
# ------------------------------------------------------------------------------------------------------------------ the cliff road
def dug(d, x, z, x0, x1, z1, to, soft=50.):
    """rock d taken back to depth `to` where x0..x1 below z1 is built up"""
    k = SS((x - x0) / soft + 1) * SS((x1 - x) / soft + 1) * SS((z1 - z) / soft + 1); return min(d, to * k + max(d, to) * (1 - k))
SS = lambda t: (lambda q: q * q * (3 - 2 * q))(min(1., max(0., t)))
def cells(m, V, W, skip=None, mat=RK, sc=2., phong=48, both=False):
    """a rock surface out of blocks: V[i][j] points of the front, W[i][j] the points behind them. Every block belongs to its neighbours, nothing gapes"""
    g = m.cur; m.group('func_detail', phong)
    for i in range(len(V) - 1):
        for j in range(len(V[0]) - 1):
            if skip and skip(i, j): continue
            m.hull([Q[a][b] for Q in (V, W) for a, b in ((i, j), (i + 1, j), (i, j + 1), (i + 1, j + 1))], mat, sc)
    m.cur = g
def voro(seed, sx, sy, sz=1e9):
    """blocks in space: for a place the number of its block (-1..1), and how far it is from the block's middle"""
    g = np.random.default_rng(seed).random((23, 23, 23, 5))
    def f(x, y, z=0.):
        p = (x / sx, y / sy, z / sz); i0 = [math.floor(q) for q in p]; best = (9e9, None, None)
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                for k in ((-1, 0, 1) if sz < 1e8 else (0,)):
                    c = (i0[0] + i, i0[1] + j, i0[2] + k); q = g[c[0] % 23, c[1] % 23, c[2] % 23]; d = (c[0] + .15 + .7 * q[0] - p[0], c[1] + .15 + .7 * q[1] - p[1], (c[2] + .15 + .7 * q[2] - p[2]) if sz < 1e8 else 0.); e = d[0] ** 2 + d[1] ** 2 + d[2] ** 2
                    if e < best[0]: best = (e, q, d)
        return best[1][3] * 2 - 1, best[2], best[1][4]
    return f
def craggy(seed, depth=70., beds=70., clefts=1., amp=1.):
    """how far the rock stands out at (x, z): great blocks that have broken off at different depths, shoulders, clefts"""
    n = lattice(seed); v1, v2 = voro(seed + 1, 230., 260.), voro(seed + 2, 110., 96.)
    def f(x, z):
        w = 40 * float(n((x / 170., z / 150., 3.7))); a = float(n((x / 460., z / 390., .3))); c = 1 - min(1., abs(float(n((x / 260. + .3, z / 1500., 9.3)))) * 6)
        o, d, t = v1(x + w, z + w * .7); o2, d2, t2 = v2(x + w * .6, z - w * .5 + x * .16); big = 46 * o - 34 * (t - .5) * d[0] + 30 * d[1] * (.3 + t); small = 17 * o2 + 16 * (t2 - .5) * d2[0] + 12 * d2[1]
        return depth + amp * (44 * a + big + small) - 62 * clefts * c * c
    return f
def ringcells(m, R, C, mat=RK, sc=2., phong=36):
    """a body of rock through rings of points R[k] round centres C[k]: wedges from the middle, so it may have dents"""
    g = m.cur; m.group('func_detail', phong); n = len(R[0])
    for k in range(len(R) - 1):
        for i in range(n): j = (i + 1) % n; m.hull([R[k][i], R[k][j], R[k + 1][i], R[k + 1][j], C[k], C[k + 1]], mat, sc)
    m.cur = g
def crag(P, Q, seed, n=18, up=(1., 0, 0), squash=1., amp=.24, cell=150., fix=None):
    """rings of a rocky body along the points P, thickness Q"""
    P = np.array(P, float); T = np.gradient(P, axis=0); f = lattice(seed); v = voro(seed, cell, cell, cell); v2 = voro(seed + 5, cell * .5, cell * .5, cell * .5); R = []
    for c, t, q in zip(P, T, Q):
        t = unit(t); b = unit(np.asarray(up, float) - t * np.dot(up, t)); a = np.cross(b, t); g = []
        for i in range(n): D = a * math.cos(2 * math.pi * i / n) + b * math.sin(2 * math.pi * i / n) * squash; p = c + D * q; k = 1 + amp * (.9 * v(*p)[0] + .45 * v2(*p)[0]) + .16 * float(f(p / 210.)); g.append(c + D * q * k)
        R.append(np.array(g) if fix is None else fix(np.array(g), c))
    return R, P
def rockface(m, x0, x1, z0, z1, nx, nz, f, back=-70., mat=RK, skip=None, ends=150., top=170., phong=33):
    """a cliff face in x and z that looks to +y; runs back into the hill at its ends and its top. Returns y(x, z)"""
    def y(x, z): e = SS((min(x - x0, x1 - x) + 4) / ends) ** .7; t = SS((z1 - z) / top) ** .6; return back + 26 + (f(x, z) - back - 26) * e * t
    X = np.linspace(x0, x1, nx + 1); Z = np.linspace(z0, z1, nz + 1); V = [[(x, y(x, z), z) for z in Z] for x in X]; W = [[(x, back, z) for z in Z] for x in X]; cells(m, V, W, skip, mat, phong=phong); return y
def roots(m, y, x, z, L, n=3, spread=60, r0=7., out=4.):
    """bare roots that hang down over the face y(x, z)"""
    with Loose(m, 60):
        for i in range(n):
            q = m.r; px, pz = x + q.uniform(-.5, .5) * spread, z + q.uniform(-14, 14); P = [(px, y(px, pz) - 14, pz + 12)]; l = L * q.uniform(.55, 1.05); k = 6; dx = q.uniform(-.5, .5)
            for j in range(1, k + 1): px += q.uniform(-16, 16) + dx * 9; pz -= l / k; P.append((px, max(y(px, pz) + out, P[-1][1] - 26) + (j == k) * 5, pz))
            limb(m, None, P, [r0 * (1 - .82 * t) for t in np.linspace(0, 1, k + 1)], 'tr_bark', .6, n=6, wob=.14)
def cliff_wall_a():
    """rock face 1300 long, 900 high; an old retaining wall with a blind arch is left in it. The road's edge is y 130, nothing below z 190 stands out further"""
    m = M('cliff_wall_a', 1201); m.sky(); m.group(); c = craggy(41, 84); ov = lambda x, z: 118 * math.exp(-((x - 260) / 210) ** 2) * SS((z - 330 - .16 * abs(x - 260)) / 90) * (1 - SS((z - 520) / 300)) + 60 * math.exp(-((x + 420) / 130) ** 2) * SS((z - 210) / 60) * (1 - SS((z - 330) / 200))
    f = lambda x, z: dug(min(max(c(x, z), -10), 120 if z < 190 else 999), x, z, -300, 50, 215 - .5 * abs(x + 110), 36) + ov(x, z); y = rockface(m, -650, 650, -110, 900, 28, 21, f)
    # the seam of masonry
    ragged(m, -330, 60, 40, 104, -110, [(-330, 90), (-250, 218), (-120, 246), (10, 190), (60, 60)], GB, 1.5, 43, 18)
    with m.push(0, 104, 0, 180): parch(m, 60, 216, -9, 4, 60, 118, 15, G, 5, None, G, .9); [m.box(a, -9, -20, b, 4, 60, G, .9) for a, b in ((45, 60), (216, 231))]; m.box(38, -14, -24, 238, 4, -4, G, .8); cloth(m, 106, 170, -1, 150, 52, torn=26)
    for x, z in ((-300, 110), (-12, 116), (30, 60)): m.box(x - 7, 100, z - 7, x + 7, 108, z + 7, IR, .4)
    with Loose(m): chain(m, (-300, 110, 104), (-12, 110, 110), 46, 4.6); chain(m, (30, 110, 56), (34, 112, -6), 0, 4.6)
    roots(m, y, 180, 560, 230, 5, 150); roots(m, y, -470, 640, 260, 4, 110); heap(m, 110, 116, 0, 60, 5, 18, 38, GB, .4); [m.rock((x, 96, z), r_, RK, 2., sq=(1.2, .8, .8), root=70) for x, z, r_ in ((-560, 4, 50), (420, 0, 46), (560, 6, 58))]; return m
def cliff_wall_b():
    """rock face with a great overhang (up to y 250 from z 300 on) and water that comes down a cleft"""
    m = M('cliff_wall_b', 1202); m.sky(); m.group(); c = craggy(57, 82); ov = lambda x, z: 170 * math.exp(-((x + 160) / 250) ** 2) * SS((z - 300 - .22 * abs(x + 160)) / 80) * (1 - SS((z - 470) / 330)); cl = lambda x: 74 * math.exp(-((x - 330) / 46) ** 2)
    f = lambda x, z: dug(min(max(c(x, z), -4), 118 if z < 190 else 999), x, z, -640, -470, 130, 30) + ov(x, z) - cl(x + 20 * math.sin(z / 130.)); y = rockface(m, -650, 650, -110, 900, 28, 21, f)
    with Loose(m):                                                           # the trickle
        P = [(330 - 20 * math.sin(z / 130.), max(y(330 - 20 * math.sin(z / 130.) + q, z + e) for q in (-14, 0, 14) for e in (-22, 0, 22)) + 6, z) for z in np.linspace(700, 0, 13)]; w = 17
        for a, b in zip(P, P[1:]): m.hull([(p[0] + k * w, p[1] + o, p[2]) for p in (a, b) for k in (-1, 1) for o in (-.5, .5)], lambda n: 'tr_wfall' if n[1] > .4 else 'skip', w * 2.7 / TS, axis=(0, 0, 1), off=(TS / 2, 0))
    for x, r_, z in ((300, 30, 6), (356, 34, 4), (330, 22, 12)): m.rock((x, 92, z), r_, RM, 1.6, sq=(1.1, 1, .7), root=60)
    ragged(m, -640, -430, 30, 92, -110, [(-640, 40), (-560, 176), (-470, 120), (-430, 30)], GB, 1.5, 42, 14); roots(m, y, -160, 420, 170, 6, 260, 6); roots(m, y, 480, 600, 280, 4, 100)
    for k in range(7): x = -160 + (k - 3) * 52 + m.r.uniform(-12, 12); z = 330 + .22 * abs(x + 160); L = m.r.uniform(30, 84); m.cyl(x, y(x, z + 60) - m.r.uniform(26, 70), z - L, z + 60, 1, 13, 6, RK, 1.)      # stone teeth under the overhang
    heap(m, -300, 100, 0, 60, 4, 16, 34, GB, .4); m.rock((560, 90, 2), 56, RK, 2., sq=(1.2, .8, .9), root=70); return m
def cliff_wall_c():
    """rock face with a gallery of old niches, half fallen: three arches, candles still burn in one (a small warm island), bones in another"""
    m = M('cliff_wall_c', 1203); m.sky(); m.group(); c = craggy(73, 80); ov = lambda x, z: 104 * math.exp(-((x - 60) / 330) ** 2) * SS((z - 270 - .10 * abs(x - 60)) / 60) * (1 - SS((z - 430) / 330)) + 70 * math.exp(-((x + 520) / 90) ** 2) * SS((z - 420) / 90) * (1 - SS((z - 560) / 240))
    f = lambda x, z: min(max(c(x, z), -4), 116 if z < 190 else 999) + ov(x, z); hole = lambda x, z: -196 < x < 316 and -8 < z < 190
    X = np.linspace(-650, 650, 29); Z = np.linspace(-110, 900, 22); y = rockface(m, -650, 650, -110, 900, 28, 21, f, skip=lambda i, j: -170 < (X[i] + X[i + 1]) / 2 < 290 and Z[j] > -40 and Z[j + 1] < 216)
    a0 = [X[i] for i in range(29) if -170 < (X[min(i, 27)] + X[min(i, 27) + 1]) / 2 < 290]; xa, xb = a0[0], a0[-1] + (X[1] - X[0]); zb = max(q for q in Z if q < 216)
    wbox(m, xa - 6, -70, -110, xb + 6, 96, -1, GB, 1.5); wbox(m, xa - 6, -70, -1, xb + 6, -20, zb + 6, GB, 1.5); n = 3; w = (xb - xa) / n
    for i in range(n):                                                       # arches between piers, vault behind them
        a, b = xa + w * i, xa + w * (i + 1); 
        for u, v in ((a - 6, a + 20), (b - 20, b + 6)): wbox(m, u, -20, -1, v, 92, 92, G)
        with m.push(0, 0, 0, 0): parch(m, a + 20, b - 20, -20, 92, 92, 72, 12, G, 4, zb + 6, GB, .9, 1.5); [wbox(m, u, -20, 92, v, 92, zb + 6, GB, 1.5) for u, v in ((a - 6, a + 8), (b - 8, b + 6))]
    for u in (xa, xb): wbox(m, u - 6, 30, 92, u + 6, 92, zb + 6, GB, 1.5)
    c0, c1, c2 = [xa + w * (i + .5) for i in range(3)]
    m.bev(c1 - 34, -14, -1, c1 + 34, 14, 28, G, 3, .8); model(m, 'dusk_st_angel', (c1, 0, 28), 90, .80); candles(m, c1, 34, -1, 9, 34, 210, 3); m.dlight((c1, 60, 60), 260, '1 0.60 0.30'); model(m, 'dusk_skel_sit', (c0 + 20, -4, -1), 76); heap(m, c2 + 6, 30, 0, 46, 9, 16, 40, GB, .7); m.prop('lantern', (c0 - 24, 20, 0))
    roots(m, y, 60, 420, 190, 6, 330, 6); roots(m, y, -470, 660, 240, 4, 90); m.rock((-520, 92, 2), 54, RK, 2., sq=(1.2, .8, .9), root=70); m.rock((520, 94, 2), 48, RK, 2., sq=(1.2, .8, .9), root=70); return m
def cliff_arch():
    """the road (along x) runs through a hole in a spur of rock: opening 340 wide (y -170..170), 380 high. Uphill is -y, the drop is +y; the outer foot goes down to -760"""
    m = M('cliff_arch', 1204); m.sky(); r = m.r; S = Surf(); P = [(0, 316, -760), (0, 304, -640), (0, 294, -520), (0, 284, -410), (0, 276, -310), (0, 270, -220), (2, 264, -130), (4, 262, -50), (8, 262, 30), (10, 260, 110), (10, 257, 180)]; Q = [180, 168, 156, 144, 134, 124, 114, 106, 102, 100, 98]
    for k in range(1, 14): a = math.pi * k / 14; P.append((10 + 14 * math.sin(3 * a), 252 * math.cos(a), 232 + 250 * math.sin(a) ** .9)); Q.append(98 + 46 * math.sin(a) ** 2)
    P += [(8, -262, 180), (4, -270, 100), (2, -282, 20), (0, -296, -60), (0, -314, -140)]; Q += [102, 110, 122, 136, 150]
    def fix(g, c):                                                           # nothing reaches into the road
        if c[2] < 300: i = (g[:, 2] > -14) & (g[:, 2] < 384) & (np.abs(g[:, 1]) < 172); g[i, 1] = np.sign(c[1]) * (172 + (np.abs(g[i, 0]) * .06))
        else: i = np.abs(g[:, 1]) < 172; g[i, 2] = np.maximum(g[i, 2], 384 - .0034 * np.maximum(np.abs(g[i, 1]) - 40, 0) ** 2)
        return g
    R, C = crag(P, Q, 204, 14, (1., 0, 0), 1.35, .22, 170, fix); S.add(R); ringcells(m, R[6:], C[6:]); m.skin(R[:8], RK, 2., centres=C[:8]); up = [(0, -40, 500), (4, -150, 570), (0, -270, 615), (-6, -400, 640), (-10, -530, 655), (-10, -660, 660)]; R, C = crag(up, (110, 140, 165, 190, 215, 240), 211, 12, (0, 0, 1.), .85, .24, 170); ringcells(m, R[:4], C[:4]); m.skin(R[2:], RK, 2., centres=C[2:])
    for y, x, L, w in ((-70, 10, 58, 20), (24, -34, 40, 13), (90, 30, 74, 22), (-120, -40, 34, 12)):
        z = S.under(x, y, 100); z and limb(m, None, [(x, y, z + 50), (x, y, z + 6), (x + 4, y, z - L * .5), (x + 6, y, z - L)], [w * 2, w * 1.2, w * .6, w * .14], RK, 1.2, n=8, wob=.2)
    m.group()
    for s in (-1, 1): m.rock((s * 96, -230, 6), 66, RK, 2., root=80); m.rock((s * 90, 236, -6), 58, RK, 2., root=120)
    # kings of old have shored it up: a masonry rib on the way in, a lantern in it
    ragged(m, -118, 96, -196, -170, -20, [(-118, 60), (-60, 150), (20, 168), (96, 70)], GB, 1.5, 36, 12); m.beam((0, -172, 206), (0, -120, 206), 5, 5, IR, .4); m.beam((0, -172, 176), (0, -134, 204), 4, 4, IR, .4); m.prop('lanternceil', (0, -124, 204)); glow(m, (0, -116, 170), 260); m.dlight((0, -110, 168), 380, '1 0.58 0.28')
    y_ = lambda x, z: 0
    for x, y in ((-90, -40), (60, 80), (-70, 110), (84, -96), (0, 20)): z = S.under(x, y, 100); z and rootdrop(m, (x, y, z + 14), m.r.uniform(70, 150))
    return m
def rootdrop(m, p, L, r0=5.):
    with Loose(m, 60): q = m.r; P = [np.array(p, float)]; [P.append(P[-1] + A3(q.uniform(-10, 10), q.uniform(-10, 10), -L / 5)) for _ in range(5)]; limb(m, None, P, [r0 * (1 - .8 * t) for t in np.linspace(0, 1, 6)], 'tr_bark', .6, n=5, wob=.12)
def parapet(name, seed, gaps, lampx, kind):
    """a low wall 560 long on the drop side of the road (road at -y, the drop at +y); wall y 0..22, foundation to -260"""
    m = M(name, seed); m.sky(); m.group(); X = [-280, *[q for g in gaps for q in g], 280]
    for a, b in zip(X[::2], X[1::2]):
        u, v = a + (0 if a < -279 else 40), b - (0 if b > 279 else 40)
        if v - u > 20: m.box(u, 0, -4, v, 22, 38, G, .9); m.hull([(x, y, z) for x in (u, v) for y, z in ((-4, 38), (26, 38), (-4, 43), (26, 43), (11, 49))], G, .7)
        else: u = v = (a + b) / 2
        if u > a: ragged(m, a, u, 0, 22, -4, [(a, 6), (u, 32)], G, .9, 21, 4)
        if v < b: ragged(m, v, b, 0, 22, -4, [(v, 32), (b, 6)], G, .9, 21, 4)
    ragged(m, -280, 280, -2, 26, -260, [(-280, -4), (280, -4)], GB, 1.5, 93, 0)
    for i, x in enumerate((-180, 0, 180)): m.hull([(x + q * 15, y, z) for q in (-1, 1) for y, z in ((20, -260), (74, -260), (20, -14), (32, -34))], GB, 1.5)
    for x in lampx: m.box(x - 17, -8, -20, x + 17, 30, 46, G, .8); m.bev(x - 20, -11, 46, x + 20, 33, 54, G, 3, .7)
    return m
def cliff_parapet_a():
    m = parapet('cliff_parapet_a', 1205, [(-96, -10), (168, 206)], (-240, 90), 0); ironlamp(m, 90, 11, 60, 104, -90, 320, 200); model(m, 'dusk_st_garg', (-240, 11, 54), 90, .62); heap(m, -60, -26, 0, 30, 5, 10, 24, G); return m
def cliff_parapet_b():
    m = parapet('cliff_parapet_b', 1206, [(-190, -130), (20, 150)], (-60, 236), 1); ironlamp(m, 236, 11, 60, 96, -90, 0, broken=True); m.hull([(-60 + i * 13, 11 + j * 13, 54) for i in (-1, 1) for j in (-1, 1)] + [(-60 + i * 2, 11 + j * 2, 112) for i in (-1, 1) for j in (-1, 1)], G, .6); heap(m, 86, -30, 0, 44, 7, 12, 28, G); heap(m, -160, -20, 0, 20, 3, 10, 20, G); return m
def garlic(m, x, y, z, r=9, wreath=True):
    """a wreath (or string) of garlic, flat against a wall that looks to -y (local)"""
    B = lambda px, pz, k=1., t='tr_clothc': m.hull([(px + a * k, y - 2.6 * k + b * k, pz + c * k) for a, b, c in ((-3, 0, 0), (3, 0, 0), (0, -2.8, 0), (0, 2.8, 0), (0, 0, 3.6), (0, 0, -2.4))], t, .3)
    with Loose(m):
        if wreath:
            n = max(9, round(r * .9)); [B(x + r * math.cos(t), z + r * math.sin(t), r / 11., 'tr_clothc' if i % 4 else 'tr_leaf') for i, t in enumerate(np.arange(n) * 2 * math.pi / n)]
            for i in range(8): t, u = [2 * math.pi * (i + e) / 8 for e in (0, 1)]; m.beam((x + r * math.cos(t), y - 1, z + r * math.sin(t)), (x + r * math.cos(u), y - 1, z + r * math.sin(u)), 2, 2, 'tr_bark', .3)
        else: [B(x, z - i * 5.5) for i in range(5)]
def cliff_shrine():
    """a roadside shrine in a niche of the rock, 420 wide, its steps come forward to y 150. Candles burn: a small safe looking place"""
    m = M('cliff_shrine', 1207); m.sky(); m.group(); c = craggy(91, 74, amp=.8); hole = lambda x, z: abs(x) < 92 and -40 < z < 214; X, Z = np.linspace(-230, 230, 11), np.linspace(-90, 390, 11)
    rockface(m, -230, 230, -90, 390, 10, 10, lambda x, z: min(max(c(x, z), 20), 110) + (34 * SS((z - 200) / 40) * (1 - SS((z - 260) / 120)) if abs(x) < 150 else 0), skip=lambda i, j: abs(X[i] + X[i + 1]) < 184 and Z[j] >= -43 and Z[j + 1] < 200, ends=90, top=110)
    zt = max(z for z in Z if z < 200); wbox(m, -98, -70, -60, 98, 88, 6, G); wbox(m, -98, -70, 6, 98, -46, zt + 4, G)
    for s in (-1, 1): wbox(m, s * 58, -46, 6, s * 98, 84, 96, G); m.box(min(s * 58, s * 74), 78, 6, max(s * 58, s * 74), 96, 96, G, .7); m.box(min(s * 54, s * 78), 74, 90, max(s * 54, s * 78), 100, 100, G, .6)
    parch(m, -58, 58, -46, 84, 96, 70, 12, G, 5, zt + 4, G, .8, 1.); parch(m, -58, 58, 84, 98, 100, 72, 14, G, 5, None, G, .7); [wbox(m, s * 70, -46, 96, s * 98, 84, zt + 4, G) for s in (-1, 1)]
    for i, (y0, z) in enumerate(((104, 4), (126, -6), (148, -16))): m.box(-66 - i * 9, 80, -60, 66 + i * 9, y0, z, FL, .7)
    m.bev(-46, -44, 6, 46, -8, 34, G, 3, .7); m.box(-40, -40, 34, 40, -10, 36, 'tr_clothr', .6); model(m, 'dusk_st_angel', (0, -27, 36), 90, .64); candles(m, -28, -14, 36, 4, 9, 0, 1); candles(m, 28, -16, 36, 4, 9, 0, 1); candles(m, -44, 30, 6, 6, 12, 0, 2); candles(m, 44, 50, 6, 5, 11, 0, 1); candles(m, 40, 108, 4, 3, 8, 0, 1)
    glow(m, (0, 34, 74), 260); glow(m, (0, 120, 60), 130); m.dlight((0, 40, 70), 340, '1 0.60 0.30')
    with m.push(0, 0, 0, 180):
        garlic(m, 0, -99, 188, 13); garlic(m, 64, -97, 88, 0, False); garlic(m, -64, -97, 84, 0, False)
    m.group(); m.cyl(12, 14, 6, 11, 9, 11, 8, 'tr_brass', .4); m.rock((12, 14, 12), 6, 'tr_gold', .3, 10, (1.2, 1.2, .5), .2); m.rock((-14, 18, 9), 6, 'tr_mesa', .3, 10, (1.5, .9, .7), .1); m.box(-30, 44, 6, -16, 58, 8, 'tr_clothc', .4)
    for x, y in ((-20, 50), (-26, 54), (22, 20), (4, 24)): m.hull([(x + p, y + q, 6 + h) for p, q, h in ((-9, -1, 0), (-9, 1, 0), (9, -1, 0), (9, 1, 0), (0, 0, 2))], 'tr_leaf', .3); m.rock((x + 8, y, 9), 3.2, 'tr_clothr', .3, 8, (1, 1, .8), .1)
    m.rock((-190, 92, -10), 44, RK, 1.6, root=60); m.rock((196, 88, -12), 40, RK, 1.6, root=60); return m
def cliff_tower():
    """a ruined watchtower one can climb: 300 across, door towards -y, a winding stair inside to the open floor at z 360 (30 steps), view to all sides"""
    m = M('cliff_tower', 1208); m.sky(); m.group(); r = m.r; n = 16; RO, RI = 150, 120; Z = [-6] + [60 * i for i in range(1, 10)]; T = Tube(m, RO, RI, n, Z, GB, 1.25); ang = lambda i: ((i + .5) * 360 / n) % 360
    T0 = Tube(m, RO + 16, RI - 6, n, [-300, -30, -6], GB, 1.25); [T0.cell(i, k, ro=RO + 16 + (14 if k == 0 else 0)) for i in range(n) for k in (0, 1)]; m.cyl(0, 0, -40, 0, RI + 2, RI + 2, n, {'top': FL, 'side': GB}, .8, a0=0)
    H = [9, 9, 8.6, 8, 7.2, 7.1, 7.6, 8.4, 9, 9, 9, 9, 9, 8.8, 8.2, 8.6, 9]                      # rings that still stand, per side
    GONE = {(11, 0), (12, 0), (11, 1), (12, 1), (2, 2), (15, 3), (7, 4), (12, 5), (4, 6), (5, 6), (13, 6), (8, 7), (14, 7), (0, 7)}
    tubewall(T, [60 * h for h in H[:16]], GONE)
    for z, e in ((350, 7), (528, 9)):
        for i in range(n):
            if 60 * min(H[i], H[i + 1]) > z + 12 and (i, int(z // 60)) not in GONE: T.cell(i, 0, z0=z, z1=z + 12, ro=RO + e, ri=RO - 4, mat=G)
    for a in (-48, 48): m.box(a - 8, -154, -6, a + 8, -112, 122, G, .8)
    m.box(-58, -158, 120, 58, -110, 134, G, .8); m.box(-60, -190, -40, 60, -110, -3, FL, .8); m.box(-52, -214, -60, 52, -186, -12, FL, .8)
    # the stair
    for k in range(30):
        a0, a1 = [math.radians(300 + 13.333 * (k + e)) for e in (0, 1.02)]; z = 12 * (k + 1); m.hull([(q * math.cos(a), q * math.sin(a), h) for a in (a0, a1) for q in (64, RI + 4) for h in (z - 13, z)] + [(q * math.cos(a0 - .05), q * math.sin(a0 - .05), z - 24) for q in (70, RI + 4)], {'top': FL, 'side': G, 'bot': G}, .7)
    m.cyl(0, 0, 0, 350, 13, 13, 8, G, .8); [m.beam((13 * math.cos(math.radians(300 + 13.333 * (k + .5))), 13 * math.sin(math.radians(300 + 13.333 * (k + .5))), 12 * k + 4), (68 * math.cos(math.radians(300 + 13.333 * (k + .5))), 68 * math.sin(math.radians(300 + 13.333 * (k + .5))), 12 * k + 4), 5, 6, DP, .4) for k in range(3, 29, 4)]
    # the upper floor: open where the stair comes up
    for i in range(n):
        a0, a1 = [2 * math.pi * (i + e) / n for e in (0, 1)]; o = 208 < ang(i) < 342; m.hull([(q * math.cos(a), q * math.sin(a), z) for a in (a0, a1) for q in (4, 63 if o else RI + 3) for z in (349, 360)], DP, .6)
    for a in range(0, 216, 34): m.beam((0, 0, 344), (118 * math.cos(math.radians(a - 14)), 118 * math.sin(math.radians(a - 14)), 344), 8, 10, DP, .5)
    for k in range(5): a = math.radians(226 + 26 * k); m.beam((63 * math.cos(a), 63 * math.sin(a), 360), (63 * math.cos(a), 63 * math.sin(a), 392), 4, 4, DP, .4); b = a + math.radians(26); k < 4 and m.beam((63 * math.cos(a), 63 * math.sin(a), 390), (63 * math.cos(b), 63 * math.sin(b), 390), 4, 5, DP, .4)
    # what is left of the roof
    for i in (9, 10, 11, 12, 13): 
        a0, a1 = [2 * math.pi * (i + e) / n for e in (0, 1)]; p = lambda q, a, z: (q * math.cos(a), q * math.sin(a), z); L = 170 if i in (10, 11, 12) else 96; e_ = L / 262; m.hull([p(q, a, z + o) for a in (a0, a1) for q, z in ((172, 528), (172 * (1 - e_), 528 + L)) for o in (0, 7)], lambda w: SL if w[2] > 0 else DP, 1.); m.beam(p(166, a0, 526), p(172 * (1 - e_) * .97, a0, 524 + L), 7, 8, DP, .5)
    # someone kept watch up here to the last
    model(m, 'dusk_skel_sit', (100, 24, 360), 194); m.prop('barrel', (-84, -38, 360)); m.box(-104, 20, 360, -60, 76, 368, 'tr_clothr', .6); m.box(-100, 58, 368, -64, 74, 374, 'tr_clothc', .5); m.prop('lantern', (-70, -58, 364)); m.prop('chair1', (30, 84, 360), 300)
    glow(m, (-54, -46, 384), 200); m.dlight((-50, -40, 392), 320, '1 0.58 0.28'); heap(m, 60, 40, 0, 40, 6, 12, 28, GB); heap(m, 150, 140, -10, 60, 9, 22, 48, GB); heap(m, -60, 70, 0, 26, 3, 10, 18, GB); m.prop('prop_weaponstand', (-86, 30, 0), 340)
    m.beam((0, -152, 150), (0, -190, 150), 4, 4, IR, .4); m.prop('lanternceil', (0, -186, 149)); glow(m, (0, -186, 116), 170)
    with Loose(m): m.beam((-34, -40, 344), (-30, -36, 120), 2.4, 2.4, 'tr_logs', .3)
    for x, y, q in ((-190, 60, 70), (170, -110, 60), (-150, -150, 44), (120, 190, 64)): m.rock((x, y, -20), q, RK, 1.6, root=120)
    return m
def cliff_cave():
    """a hidden cave: a hump of rock 760 across that leans on the cliff, its mouth (120 wide, 140 high) towards +y behind a thin fall of water; room 500 across, floor z 0"""
    m = M('cliff_cave', 1209); m.sky(); r = m.r; n = 24; f = lattice(209); v = voro(209, 150., 150., 150.); v2 = voro(210, 80., 80., 80.)
    LI = [(-30, 1.), (40, 1.05), (96, 1.02), (146, .88), (186, .66), (212, .38), (222, .05)]; LO = [(-260, 1.62), (36, 1.44), (128, 1.36), (206, 1.16), (268, .84), (308, .44), (322, .05)]; I = []; O = []
    for i in range(n + 1):
        a = 2 * math.pi * (i % n) / n; d = A3(math.cos(a), math.sin(a), 0); mo = math.exp(-((a - math.pi / 2) / .30) ** 2); I.append([]); O.append([])
        for (z0, q0), (z1, q1) in zip(LI, LO):
            p = d * 248 * q0 + A3(0, 0, z0); k = 1 + .10 * v(*p)[0] + .07 * v2(*p)[0] + .10 * float(f(p / 120.)); I[-1].append(tuple(p * [k, k, 1] + A3(0, 0, 10 * v2(*p)[0] * (0 < q0 < 1 and z0 > 40)))); p = d * 248 * q1 + A3(0, 0, z1); k = 1 + .13 * v(*p)[0] + .06 * v2(*p)[0] + .10 * float(f(p / 160.)); O[-1].append(tuple(p * [k, k, 1]))
    mouth = lambda i, j: i in (5, 6) and j in (0, 1, 2); cells(m, O, I, mouth, RK, 2., 36); m.group()
    for a, b in ((5, 5), (7, 7)): pass
    m.hull([(300 * math.cos(t) * (1 + .05 * math.sin(3 * t)), 300 * math.sin(t), z) for t in np.arange(20) * math.pi / 10 for z in (-70, 0)], {'top': 'tr_scree', 'side': RK}, 1.4); m.hull([(x, y, z) for x in (-84, 84) for y, z in ((250, 0), (420, 0), (250, -70), (440, -200))], {'top': 'tr_scree', 'side': RK}, 1.4)
    # the brow over the mouth, and what the water falls over
    for x, y, z, q in ((-112, 332, 40, 74), (116, 336, 34, 78), (-86, 340, 150, 62), (92, 338, 156, 64), (0, 344, 190, 74), (-150, 290, 220, 80), (150, 292, 224, 84), (10, 300, 250, 84)): m.rock((x, y, z), q, RK, 2., sq=(1.1, .9, .95), root=90 if z < 60 else 0)
    with Loose(m):
        w = 46; P = [(410 + 14 * (t ** .6), 236 - 250 * t) for t in np.linspace(0, 1, 7)]
        for (y0, z0), (y1, z1) in zip(P, P[1:]): m.hull([(k * w, y + o, z) for y, z in ((y0, z0), (y1, z1)) for k in (-1, 1) for o in (-.5, .5)], lambda q: 'tr_wfall' if abs(q[1]) > .4 else 'skip', w * 2.1 / TS, axis=(0, 0, 1), off=(TS / 2, 0))
        m.hull([(k * w, y, z) for k in (-1, 1) for y, z in ((330, 244), (410, 236), (330, 243), (410, 235))], lambda q: 'tr_wfall' if q[2] > .4 else 'skip', w * 2.1 / TS, axis=(0, 1, 0), off=(TS / 2, 0)); m.card((0, 424, 3), (1, 0, 0), (0, 1, 0), 170, 90, 'tr_wfoam')
    for k in range(9): a = k * .7; m.rock((104 * math.cos(a) * (1.1 + .2 * (k % 2)), 428 + 40 * math.sin(a), 0), r.uniform(12, 24), RM, 1., root=30) if abs(math.cos(a)) > .5 else None
    # stone teeth, crystals
    for x, y, z, L, q in ((-90, 60, 214, 70, 17), (40, -110, 214, 90, 20), (120, 60, 200, 60, 15), (-40, -40, 220, 50, 12), (-150, -70, 186, 60, 14), (70, 120, 206, 44, 12)): m.cyl(x, y, z - L, z + 10, 1.2, q, 7, RK, 1.)
    for x, y, h, q in ((-168, 30, 66, 20), (150, -100, 80, 22), (176, 60, 40, 15)): m.cyl(x, y, -4, h, q, 2, 7, RK, 1.)
    with Loose(m):
        for x, y, a in ((-196, -96, 0), (-186, -120, 2), (-206, -70, 4), (190, 110, 1), (204, 92, 3)): t = a * 1.3; m.hull([(x + q * math.cos(b) + (z > 10) * 7 * math.cos(t), y + q * math.sin(b) + (z > 10) * 7 * math.sin(t), z) for b in np.arange(5) * 1.257 for q, z in ((5.5, -4), (7, 24 + a * 4))] + [(x + 12 * math.cos(t), y + 12 * math.sin(t), 44 + a * 5)], 'tr_crystal', .5)
    glow(m, (-176, -90, 60), 170, '0.40 0.70 1'); glow(m, (180, 92, 56), 130, '0.40 0.70 1'); m.dlight((-160, -80, 60), 260, '0.32 0.60 1')
    # the camp of somebody who was very careful, and is dead all the same
    for i in range(9): t = i * .698; m.rock((-10 + 27 * math.cos(t), -30 + 27 * math.sin(t), 3), 8, RK, .6, 11)
    for i in range(5): t = i * 1.257; m.beam((-10 + 18 * math.cos(t), -30 + 18 * math.sin(t), 2), (-10, -30, 15), 5, 5, 'tr_logs', .3, round_=6)
    model(m, 'dusk_skel_sit', (-88, -62, 0), 28); m.box(-150, -170, 0, -108, -92, 5, 'tr_clothr', .6); m.bev(-148, -168, 5, -110, -148, 11, 'tr_clothc', 2, .5); m.prop('lantern', (-70, -84, 4)); glow(m, (-60, -70, 30), 200); m.dlight((-52, -60, 34), 280, '1 0.58 0.28')
    m.prop('prop_crate', (30, -190, 0), 80); m.prop('barrel', (72, -176, 0)); m.bev(104, -168, 0, 150, -128, 10, 'tr_boards', 2, .5); [m.hull([(116 + q * 9 + i * 12, -148 + p * 3, z) for q in (0, .4) for p in (-1, 1) for z in (10, 12)], 'tr_clothc', .3) for i in range(2)]
    with Loose(m):
        for i in range(8): x = -40 + i * 11; m.box(x, -236 + abs(i - 4) * 1.5, 72 + (i % 2), x + 1.3, -228, 80, 'tr_clothc', .3)      # days, scratched into the rock
    for x, y in ((-120, -40), (60, 40)): bone(m, x, y, 0)
    return m
def bone(m, x, y, z, yaw=None): model(m, 'bones_small', (x, y, z), int(m.r.integers(0, 360)) if yaw is None else yaw, .8)
def plankwall(m, x0, x1, y0, y1, z0, z1, holes=(), mat=DP, sc=.6): m.wall(x0, x1, y0, y1, z0, z1, mat, holes, sc)
def shack(m, w, d, h, rh, door=0, dw=72, dh=106, wins=(), side=(), mat=DP, post='tr_logs', roof=SL, T=8, over=20, fl=DP, back=(), roofholes=(), gable=True):
    """a hut of planks on a floor at z 0: door on -y at x = door, windows (x) in front, (x) in the back, (y) in the sides"""
    X, Y = w / 2, d / 2; m.box(-X, -Y, -10, X, Y, 0, fl, .6); W = lambda c: (c - 17, c + 17, 42, 78)
    plankwall(m, -X, X, -Y, -Y + T, 0, h, [(door - dw / 2, door + dw / 2, 0, dh)] + [W(c) for c in wins], mat); plankwall(m, -X, X, Y - T, Y, 0, h, [W(c) for c in back], mat)
    for s, a in ((-1, -90), (1, 90)):
        with m.push(0, 0, 0, a):
            hs = [W(c if s > 0 else -c) for c in side]; plankwall(m, -Y + T, Y - T, -X, -X + T, 0, h, hs, mat); gable and m.hull([(q, p, z) for p in (-X, -X + T) for q, z in ((-Y, h), (Y, h), (0, h + rh))], mat, .6)
            for a0, b0, c0, d0 in hs: window(m, a0, b0, -X, -1, c0, d0, 'tr_window', DP, None, th=T)
    for c in wins: window(m, c - 17, c + 17, -Y, -1, 42, 78, 'tr_window', DP, None, th=T)
    for c in back: window(m, c - 17, c + 17, Y, 1, 42, 78, 'tr_window', DP, None, th=T)
    for x in (-X, X):
        for y in (-Y, Y): m.beam((x, y, -12), (x, y, h), 11, 11, post, .4, round_=7)
    for x in (door - dw / 2 - 5, door + dw / 2 + 5): m.box(x - 4, -Y - 3, 0, x + 4, -Y + T + 2, dh, DP, .5)
    m.box(door - dw / 2 - 12, -Y - 4, dh, door + dw / 2 + 12, -Y + T + 3, dh + 9, DP, .5); gable_roof(m, -X, X, -Y, Y, h, rh, over, 16, roof, 6, DP, DP, roofholes)
def cliff_hut():
    """a hermit's hut on a platform of planks, 340 x 290, z 0 = the platform; +y hangs over the drop on long stilts (-420), the way in is from -y. Somebody still lives here"""
    m = M('cliff_hut', 1210); m.sky(); m.group(); r = m.r; k = 0
    for i in range(17):
        x = -170 + 20 * i; y0, y1 = -146 + r.uniform(-7, 5), 140 + r.uniform(-9, 9); m.box(x + .6, y0, -6, x + 19.4, y1, r.choice([0, 0, -.8]), DP, .6)
    for y in (-120, 0, 116): m.beam((-168, y, -14), (168, y, -14), 13, 15, 'tr_logs', .5, round_=7, ends='tr_logend')
    for x in (-150, 0, 150):
        for y, z in ((112, -430), (4, -300), (-112, -150)): m.beam((x + (8 if y > 0 else 0), y - (30 if y > 0 else 0), z), (x, y, -10), 15, 14, 'tr_logs', .5, round_=7)
    for a, b in (((-150, 100, -160), (0, 112, -24)), ((150, 100, -160), (0, 112, -24)), ((-148, 90, -300), (4, 100, -170)), ((150, 90, -300), (4, 100, -170))): m.beam(a, b, 9, 9, 'tr_logs', .5, round_=6)
    with m.push(18, 24, 0, 4): shack(m, 214, 158, 116, 96, -40, wins=(58,), back=(-8,))
    # rail and the view
    for x in (-166, -96, -26, 44, 114, 166): m.beam((x, 134, -4), (x, 134, 42), 6, 6, 'tr_logs', .4, round_=6)
    m.beam((-168, 134, 40), (60, 134, 42), 5, 6, 'tr_logs', .4); m.beam((60, 134, 41), (112, 138, 22), 5, 6, 'tr_logs', .4)
    with m.push(18, 24, 0, 4):                                                # inside
        m.box(-96, 24, 0, -40, 70, 20, 'tr_boards', .5); m.box(-94, 26, 20, -42, 68, 26, 'tr_clothr', .6); m.bev(-94, 28, 26, -78, 66, 32, 'tr_clothc', 2, .5); m.box(40, 50, 0, 98, 70, 34, DP, .5); m.box(36, 46, 34, 98, 70, 38, DP, .5)
        for i, c in enumerate(('tr_terra', 'tr_clothb', 'tr_mosaic', 'tr_plaster', 'tr_terra')): m.cyl(44 + i * 11, 60, 38, 46 + (i * 3) % 5, 3.4, 4, 7, c, .3)
        m.box(94, -40, 60, 99, 40, 63, DP, .5); m.box(88, -40, 63, 99, 40, 66, DP, .5); [m.cyl(93, -34 + i * 12, 66, 74 + (i * 5) % 6, 3.2, 3.8, 7, ('tr_terra', 'tr_plaster', 'tr_clothr')[i % 3], .3) for i in range(6)]
        m.prop('table1', (34, -18, 0), 20, scale='.8'); m.prop('candle', (34, -18, 21)); m.prop('chair1', (0, -10, 0), 80); m.box(-60, -30, 0, 10, 24, .6, {'top': ('tr_rug', 'fit'), 'side': 'tr_clothr'}); garlic(m, -40, -80, 116, 11)
        m.box(70, 40 if 0 else -76, 0, 100, -46, 44, 'tr_field', .6); m.box(76, -72, 44, 96, -50, 210, 'tr_field', .6); m.box(68, -70, 10, 71, -52, 32, 'tr_coals', .4); glow(m, (56, -60, 26), 170, FIRE, 1.5, 21); glow(m, (10, 0, 80), 190, WARM, 1.3, 21); m.dlight((14, -6, 78), 260, '1 0.60 0.30')
        with Loose(m):
            for i in range(9): x = -80 + i * 20; L = 8 + (i * 7) % 9; m.beam((x, 10, 114), (x, 10, 114 - L), 1, 1, 'tr_logs', .3); m.hull([(x + a, 10 + b, 114 - L + c) for a, b, c in ((-4, 0, -4), (4, 0, -4), (0, 4, -4), (0, -4, -4), (0, 0, 2), (0, 0, -13))], ('tr_leaf', 'tr_bark', 'tr_clothc')[i % 3], .3)
            for i in range(22): x = -92 + (i % 11) * 5 + (i // 5 % 2); m.box(x, 69.4, 70 - 14 * (i // 11), x + 1.2, 70.4, 80 - 14 * (i // 11), 'tr_clothc', .3)
    glow(m, (-30, -92, 78), 170); m.beam((-66, -58, 104), (-66, -84, 104), 4, 4, IR, .3); m.prop('lanternceil', (-66, -80, 103)); glow(m, (-66, -92, 72), 170); m.dlight((-66, -96, 74), 280, '1 0.58 0.28')
    # his things outside: a spyglass on a stand, a bench, a wind chime of bones, wood
    m.beam((-120, 104, 0), (-112, 110, 46), 4, 4, 'tr_logs', .3); m.beam((-104, 104, 0), (-110, 110, 46), 4, 4, 'tr_logs', .3); m.beam((-112, 122, 0), (-111, 112, 46), 4, 4, 'tr_logs', .3); m.beam((-116, 96, 44), (-106, 138, 56), 7, 7, 'tr_brass', .4, round_=8); m.beam((-108, 130, 53.6), (-103, 150, 59.4), 9, 9, 'tr_brass', .4, round_=8)
    m.box(-164, 10, 14, -146, 84, 19, DP, .5); [m.box(-162, y, 0, -148, y + 6, 14, DP, .5) for y in (16, 72)]; m.prop('barrel', (-148, -110, 0))
    for j in range(3):
        for i in range(4 - j): m.beam((-156, -70 + i * 10 + j * 5, 5 + j * 8.6), (-112, -70 + i * 10 + j * 5, 5 + j * 8.6), 10, 10, 'tr_logs', .4, ends='tr_logend', round_=7)
    return m
def cliff_gibbet():
    """iron cages on a beam, 300 wide along x, 250 high; one has come down. z 0 = the ground"""
    m = M('cliff_gibbet', 1211); m.sky(); m.group()
    for x in (-130, 130): m.bev(x - 20, -20, -60, x + 20, 20, 12, G, 3, .7); m.beam((x, 0, 0), (x * 1.02, 2, 236), 17, 17, 'tr_logs', .5, round_=8); m.beam((x, 0, 170), (x * .62, 0, 226), 10, 10, 'tr_logs', .5, round_=6)
    m.beam((-168, 0, 232), (166, 4, 238), 16, 17, 'tr_logs', .5, round_=8, ends='tr_logend'); m.hull([(q, -11, z) for q, z in ((-28, 252), (30, 256), (-26, 230), (28, 234))] + [(q, -8.4, z) for q, z in ((-28, 252), (30, 256), (-26, 230), (28, 234))], DP, .5)
    with Loose(m): chain(m, (-62, 0, 226), (-60, 0, 164), 0, 3.6); cagething(m, -60, 0, 84, 22, yaw=250); chain(m, (58, 0, 228), (60, 0, 176), 0, 3.6); cagething(m, 60, 0, 96, 22, skel=False, yaw=20); chain(m, (0, 0, 228), (2, -3, 150), 0, 3.6)
    cagething(m, -26, 48, 20, 22, False, 20, 80)
    clipbox(m, -82, -22, 78, -38, 22, 170); clipbox(m, 38, -22, 90, 82, 22, 180); clipbox(m, -28, 34, 0, 46, 84, 38); bone(m, 2, 60, 1); bone(m, -70, 34, 0); m.rock((-150, 34, 0), 24, RK, 1., root=30); m.rock((160, -26, 0), 20, RK, 1., root=30); return m
def cliff_ledge():
    """a side path down the outside of the cliff, 700 long: starts at x -350, y 40, z 0 (road level), steps and planks to a ledge at x 230 .. 400, z -176. The rock is at y < 0,
    the drop is +y. Path 60 wide or more (y 6 .. 70); the ledge 170 x 150"""
    m = M('cliff_ledge', 1212); m.sky(); m.group(); r = m.r; c = craggy(121, -10, amp=.55); zp = lambda x: float(np.interp(x, (-390, -330, -190, -60, 60, 226, 420), (0, 0, -66, -66, -132, -176, -176)))
    f = lambda x, z: min(c(x, z), 4) if z > zp(x) - 26 else min(max(c(x, z), -30) + 30 * SS((zp(x) - 30 - z) / 200), 54); rockface(m, -390, 430, -640, 40, 19, 16, f, back=-120, ends=1, top=60)
    def pathtop(x0, x1, z, y0=-14, y1=70, mat=FL, th=26): m.hull([(x, y, q) for x in (x0, x1) for y, q in ((y0, z), (y1, z), (y1 - 6, z - th), (y0, z - th * 2.4))], {'top': mat, 'side': G, 'bot': RK}, .7)
    pathtop(-390, -330, 0, y1=78)
    for i in range(6): pathtop(-330 + 23.4 * i, -330 + 23.4 * (i + 1), -11 * (i + 1), y1=70 + r.uniform(-4, 4))
    # planks over a place where the path has gone
    for i in range(8):
        if i == 4: continue
        x = -188 + 16 * i
        with Tilt(m, (x + 7.5, 32, -66 - 3 * math.sin(math.pi * i / 7)), r.uniform(-3, 3), 0, r.uniform(-1.5, 1.5)): m.box(-7.4, -40, -5, 7.4, 40, 0, DP, .5)
    for y in (4, 58): m.beam((-200, y, -75), (-52, y, -75), 9, 9, 'tr_logs', .4, round_=6)
    for x in (-150, -96): m.beam((x, -8, -150), (x, 58, -80), 9, 9, 'tr_logs', .4, round_=6)
    for x in (-196, -58): m.beam((x, 74, -90), (x, 74, -24), 6, 6, 'tr_logs', .4, round_=6)
    rope(m, (-196, 74, -28), (-58, 74, -28), 12, 2.6, 6); pathtop(-62, -52, -66)
    for i in range(6): pathtop(-52 + 18.6 * i, -52 + 18.6 * (i + 1), -77 - 11 * i, y1=70 + r.uniform(-4, 4))
    for i in range(4): pathtop(59.6 + 42 * i, 59.6 + 42 * (i + 1), -143 - 11 * i, y1=72 + r.uniform(-5, 5))
    m.hull([(x, y, -176) for x, y in ((226, -14), (226, 80), (262, 128), (340, 146), (404, 118), (426, 40), (426, -14))] + [(x, y, -230) for x, y in ((236, -14), (240, 66), (330, 104), (410, 60), (416, -14))] + [(330, -14, -330)], {'top': 'tr_scree', 'side': RK, 'bot': RK}, 1.2)
    # a man's grave with the best view of the country, and his lamp
    m.bev(300, 76, -190, 344, 86, -132, G, 4, .6); m.box(300, 40, -177, 344, 76, -170, 'tr_scree', .7); m.beam((322, 74, -134), (322, 74, -96), 4, 4, IR, .3); m.beam((310, 74, -112), (334, 74, -112), 4, 4, IR, .3); m.prop('lantern', (296, 60, -172)); glow(m, (290, 52, -140), 190); m.dlight((290, 50, -136), 300, '1 0.58 0.28'); model(m, 'dusk_skel_lie', (400, 20, -176), 100)
    chain(m, (-330, -8, -2), (-196, -8, -34), 14, 3.4, 20); chain(m, (-52, -8, -40), (60, -8, -104), 12, 3.4, 18); ironlamp(m, -372, 64, 0, 100, 180, 260, 170); return m
# ------------------------------------------------------------------------------------------------------------------ Castle Dracula from outside
class Part(Loose):
    """decoration of one region of a big building: a brush model of its own, not solid"""
    def __init__(s, m, name, phong=0): s.m, s.n, s.p = m, name, phong
    def __enter__(s): s.g = s.m.cur; s.m.group('func_detail_illusionary', s.p, _tr_part=s.n); return s.m
def facing(m, x0, y0, x1, y1, s):
    """push so that local -y points out of the side W / E / S / N of a box, local x runs along it from its middle, y 0 is its face"""
    return m.push(*{'W': (x0, (y0 + y1) / 2, 0, -90), 'E': (x1, (y0 + y1) / 2, 0, 90), 'S': ((x0 + x1) / 2, y0, 0, 0), 'N': ((x0 + x1) / 2, y1, 0, 180)}[s])
def litwin(m, cx, z0, w, h, y=0., k=0, f=7., d=8., v=120):
    """a castle window: k 0 stained glass (glows by itself), 1 candle light behind small panes (its own lamp in front), 2 dark"""
    if m.name[-2:] == '_b':                                                  # nobody comes near these: a raised surround in one piece, the pane on it
        r = w * .92; T = lambda e, a, b, mat: m.hull([(x, yy, z) for x, z in [(cx - w / 2 - e, z0 - e), (cx + w / 2 + e, z0 - e)] + parc(cx - w / 2, cx + w / 2, z0 + h - r, r, 2, e) for yy in (a, b)], mat, .8)
        T(f, y - d * .7, y + 2, G); T(0, y - d * .7 - 1.2, y, lambda q: (('tr_gothwin', 'tr_window', IR)[k], 'fit') if q[1] < -.9 else IR); y = y - d * .7
    else: lancet(m, cx, z0, w, h, y, d, G, ('tr_gothwin', 'tr_window', IR)[k], f, 2 if w < 50 else 3)
    if k == 1: glow(m, (cx, y - 16, z0 + h * .42), v * 1.5, '1 0.66 0.30', 2.0)
def buttress(m, cx, z0, z1, w, d, y=0., mat=G, sc=2., pin=0):
    """stepped buttress against a wall with its face at local y"""
    h = z1 - z0; P = [(d, z0), (d, z0 + h * .45), (d * .66, z0 + h * .45 + d * .5), (d * .66, z0 + h * .78), (d * .30, z0 + h * .78 + d * .5), (d * .30, z1 - d * .4), (0, z1)]
    for (a, u), (b, v) in ((P[0], P[1]), (P[2], P[3]), (P[4], P[5])): m.hull([(cx + q * w / 2, y - e, z) for q in (-1, 1) for e, z in ((0, u - (d if u > z0 else 0)), (a, u), (a, v), (0, v))], mat, sc)
    for (a, u), (b, v) in ((P[1], P[2]), (P[3], P[4]), (P[5], P[6])): m.hull([(cx + q * w / 2, y - e, z) for q in (-1, 1) for e, z in ((0, u), (a, u), (b, v), (0, v))], mat, sc)
    if pin: pinnacle(m, cx, y - d * .5, z0 + h * .45 + d * .3, w * .36, pin, mat, False)
def course(m, x0, x1, z, h=16, d=10, y=0., mat=GT):
    """a moulded band along a wall at local y"""
    m.hull([(x, yy, zz) for x in (x0, x1) for yy, zz in ((y, z), (y - d, z + h * .35), (y - d, z + h), (y, z + h))], lambda q: (mat, {'at': (x0, 0, z + h), 'su': h / 32., 'sv': h * .65 / 32., 'phase': 0}) if q[1] < -.9 else G, 1.)
def ring(m, x, y, z, r, n, h=18, d=14, mat=G, a0=None): m.cyl(x, y, z, z + h * .4, r, r + d, n, mat, 1., a0=a0); m.cyl(x, y, z + h * .4, z + h, r + d, r + d, n, mat, 1., a0=a0)
def shaft(m, x, y, z0, z1, r, n=8, mat=G, sc=2., taper=0., courses=(), a0=None):
    """a tall round or eight sided tower in pieces of one picture each"""
    k = max(1, round((z1 - z0) / (256 * sc / 2))); q = lambda z: r + taper * (z1 - z)
    for i in range(k): a, b = z0 + (z1 - z0) * i / k, z0 + (z1 - z0) * (i + 1) / k; m.cyl(x, y, a, b, q(a), q(b), n, mat, sc, a0=a0)
    for z in courses: ring(m, x, y, z, q(z), n, a0=a0)
def crown(m, x, y, z, r, n, h=70, spire=0, over=.24, mer=True, lit=0, mat=G, a0=None, part='crown'):
    """what a tower ends in: a flare on brackets, a parapet with battlements, a drum with small windows, a needle. z = where it begins"""
    R = r * (1 + over); m.cyl(x, y, z, z + h * .55, r, R, n, mat, 1.4, a0=a0); m.cyl(x, y, z + h * .55, z + h, R, R, n, mat, 1.4, a0=a0); w = 2 * R * math.sin(math.pi / n)
    if mer:
        for i in range(n):
            a = 2 * math.pi * (i + (.5 if a0 is None else a0 * n / 2 / math.pi)) / n + math.pi / n
            with Part(m, 'cr%d' % round(x / 700)), m.push(x + R * math.cos(math.pi / n) * math.cos(a), y + R * math.cos(math.pi / n) * math.sin(a), 0, math.degrees(a) + 90): merl(m, -w / 2, w / 2, 0, max(8, r * .10), z + h, mat, max(16, r * .22), max(12, r * .16), max(18, r * .22), r * .06)
    if spire:
        rr = r * .86; zz = z + h + r * .72; m.cyl(x, y, z + h - 4, zz, rr, rr, n, mat, 1.4, a0=a0)
        for i in range(0, n, 2):
            a = 2 * math.pi * (i + (.5 if a0 is None else a0 * n / 2 / math.pi)) / n + math.pi / n
            with m.push(x, y, 0, math.degrees(a) + 90): q = rr * math.cos(math.pi / n); slitwin(m, 0, z + h + r * .10, max(12, r * .24), r * .5, -q, 1 if (i // 2) < lit else 2)
        needle(m, x, y, zz, rr, spire, n, a0=a0)
def slitwin(m, cx, z0, w, h, y=0., k=1, **q):
    m.hull([(cx + a, yy, z) for a, z in ((-w / 2, z0), (w / 2, z0), (-w / 2, z0 + h * .8), (w / 2, z0 + h * .8), (0, z0 + h)) for yy in (y - 1.2, y + 2)], lambda n: (('tr_gothwin', 'tr_window', IR)[k], 'fit') if n[1] < -.9 else IR); k == 1 and glow(m, (cx, y - 14, z0 + h * .4), 150, '1 0.66 0.30', 2.2)
def gabled(m, x0, x1, y0, y1, z, h, axis='x', over=22, sc=2., th=14, para=True):
    """steep slate roof; stone gables that stand up over it at both ends"""
    if axis == 'y':
        with m.push((x0 + x1) / 2, (y0 + y1) / 2, 0, 90): gabled(m, -(y1 - y0) / 2, (y1 - y0) / 2, -(x1 - x0) / 2, (x1 - x0) / 2, z, h, 'x', over, sc, th, para); return
    ym = (y0 + y1) / 2; hw = (y1 - y0) / 2; k = h / hw
    for s in (-1, 1): P = [(ym + s * (hw + over), z - k * over), (ym, z + h), (ym, z + h - th * math.hypot(1, k)), (ym + s * (hw + over), z - k * over - th * math.hypot(1, k) * .6)]; m.hull([(x, y, zz) for x in (x0 + 4, x1 - 4) for y, zz in P], lambda n: SL if n[2] > .1 else DP, sc)
    m.hull([(x, y, zz) for x in (x0 + 6, x1 - 6) for y, zz in ((y0 + 4, z - 4), (y1 - 4, z - 4), (ym, z + h - 24))], G, 2.); m.beam((x0, ym, z + h + 3), (x1, ym, z + h + 3), 20, 16, SL, 1.)
    if para:
        for a, b in ((x0 - 14, x0 + 26), (x1 - 26, x1 + 14)):
            m.hull([(x, y, zz) for x in (a, b) for y, zz in ((y0 - 4, z - 20), (y1 + 4, z - 20), (y0 - 4, z + 30), (y1 + 4, z + 30), (ym, z + h + 34))], G, 2.)
def dormer(m, x, y, z, w, h, d, k=1):
    """a roof window that looks to local -y; y = its face, d = how far it runs back"""
    m.box(x - w / 2, y, z, x + w / 2, y + d, z + h, G, 1.); m.hull([(x + a, yy, zz) for a, zz in ((-w * .66, z + h - 6), (w * .66, z + h - 6), (0, z + h + w * .95)) for yy in (y - 8, y + d + w * .6)], lambda n: SL if n[2] > .1 else G, 1.); slitwin(m, x, z + 8, w * .5, h * .9, y, k)
def flyer(m, cx, y0, z0, y1, z1, w=34, pier=44, pin=150, zb=-80):
    """flying buttress on a wall with its face at local y0: pier at y1 (further out, so smaller), the arch springs from z1 up to z0 on the wall"""
    m.box(cx - w / 2 - 6, y1 - pier, zb, cx + w / 2 + 6, y1, z1 + 20, G, 2.); pinnacle(m, cx, y1 - pier / 2, z1 + 20, w * .52, pin, G); L = y0 - y1; n = 4; f = lambda t: (y1 + L * t, z1 - 70 + (z0 - z1 + 10) * math.sin(math.pi / 2 * t) ** 1.0); g = lambda t: (y1 + L * t, z1 + 14 + (z0 - z1) * t)
    for i in range(n): (a, b), (c, d) = f(i / n), f((i + 1) / n); (e, p), (q, r) = g(i / n), g((i + 1) / n); m.hull([(cx + s * w / 2, y, z) for s in (-1, 1) for y, z in ((a, b), (c, d), (e, p), (q, r))], G, 1.4)
def skybridge(m, p, q, w=70, h=90, arch=70, lit=1, cover=True):
    """a covered passage high up between two towers, p and q = the middle of its floor at both ends"""
    p, q = np.asarray(p, float), np.asarray(q, float); d = q - p; L = math.hypot(d[0], d[1]); a = math.degrees(math.atan2(d[1], d[0])); n = max(2, round(L / 130)); s = d[2] / L
    with m.push(p[0], p[1], p[2], a):
        for i in range(n):
            x0, x1 = L * i / n, L * (i + 1) / n; b = lambda x: -26 - arch * (2 * x / L - 1) ** 2 * 1.; m.hull([(x, y, zz + s * x) for x in (x0, x1) for y in (-w / 2, w / 2) for zz in (b(x), h if cover else 26)], G, 1.4)
            if cover:
                m.hull([(x, y, zz + s * x) for x in (x0, x1) for y, zz in ((-w * .64, h - 6), (w * .64, h - 6), (0, h + w * .8))], lambda q: SL if q[2] > .1 else G, 1.)
                for o in (0, 180):
                    if i % 2 == 0 or n < 3:
                        with m.push((x0 + x1) / 2, 0, s * (x0 + x1) / 2, o): slitwin(m, 0, 26, 24, 48, -w / 2, 1 if lit and (i + o) % 3 == 0 else 2)
def spikes(m, x0, x1, y, z, n, h=26):
    for i in range(n): x = x0 + (x1 - x0) * (i + .5) / n; m.hull([(x - 2, y - 2, z), (x + 2, y - 2, z), (x - 2, y + 2, z), (x + 2, y + 2, z), (x, y, z + h)], IR, .3)
def thornbed(m, x0, y0, x1, y1, z, h=34, n=3):
    """a bed of dead briar roses"""
    with Loose(m):
        L, W = x1 - x0, y1 - y0
        for i in range(n): y = y0 + W * (i + .5) / n; m.card(((x0 + x1) / 2, y, z + h / 2 - 3), (1, m.r.uniform(-.06, .06), 0), (0, m.r.uniform(-.3, .3), 1), L, h, '{tr_thorns') if L < 150 else [m.card((x0 + L * (k + .5) / round(L / 90), y + m.r.uniform(-3, 3), z + h / 2 - 3), (1, m.r.uniform(-.2, .2), 0), (0, m.r.uniform(-.3, .3), 1), L / round(L / 90) * 1.1, h, '{tr_thorns') for k in range(round(L / 90))]
        for k in range(max(2, round(L / 60))): x = x0 + L * (k + .5) / max(2, round(L / 60)); m.card((x, (y0 + y1) / 2, z + h / 2 - 3), (m.r.uniform(-.3, .3), 1, 0), (0, 0, 1), W, h, '{tr_thorns')
def briar(m, x, y, z, w, h, a=0, off=3):
    """black briar growing up a wall (the wall behind it, looking to local -y)"""
    with m.push(x, y, z, a), Loose(m): n = max(1, round(w / 90)); [m.card((-w / 2 + w * (i + .5) / n, -off - (i % 2) * 2, h * (.5 - .18 * m.r.random())), (1, 0, 0), (0, m.r.uniform(-.03, .03), 1), w / n * 1.15, h * m.r.uniform(.75, 1.), '{tr_thorns') for i in range(n)]
def coach(m, x, y, z, yaw, wreck=True, pitch=0, roll=0):
    """the black coach. Forward = local +x"""
    BL = 'tr_iron'
    with Tilt(m, (x, y, z), yaw, pitch, roll):
        for s in (-1, 1): m.hull([(-34, s * 23, 24), (34, s * 23, 24), (-44, s * 27, 48), (42, s * 27, 48), (-42, s * 25, 84), (40, s * 25, 84), (-34, s * 20, 24), (34, s * 20, 24), (-44, s * 23.5, 48), (42, s * 23.5, 48), (-42, s * 21.5, 84), (40, s * 21.5, 84)], BL, .7); m.box(-12, s * 26 if s > 0 else -28.6, 52, 14, 28.6 if s > 0 else s * 26, 78, {'side': ('tr_window', 'fit')}, .5); m.box(-15, min(s * 26, s * 29), 48, 17, max(s * 26, s * 29), 52, 'tr_brass', .4); m.box(-15, min(s * 26, s * 29), 78, 17, max(s * 26, s * 29), 81, 'tr_brass', .4)
        m.hull([(-34, y_, z_) for y_, z_ in ((-23, 24), (23, 24))] + [(-44, y_, 48) for y_ in (-27, 27)] + [(-42, y_, 84) for y_ in (-25, 25)] + [(-30, y_, z_) for y_, z_ in ((-23, 24), (23, 24))] + [(-40, y_, 48) for y_ in (-27, 27)] + [(-38, y_, 84) for y_ in (-25, 25)], BL, .7); m.box(38, -24, 26, 42, 24, 84, BL, .7)
        m.box(-32, -20, 20, 32, 20, 25, BL, .7); m.box(-34, -20, 26, -14, 20, 42, 'tr_clothr', .5); m.bev(-46, -29, 84, 45, 29, 91, BL, 3, .7); [m.beam((-40, s * 26, 92), (40, s * 26, 92), 2.4, 2.4, 'tr_brass', .4) for s in (-1, 1)]; m.box(44, -16, 58, 62, 16, 64, BL, .7); m.box(42, -16, 64, 46, 16, 80, 'tr_clothr', .5)
        m.beam((-52, 0, 20), (74, 0, 20), 6, 6, 'tr_logs', .4); [m.beam((c, -34, 20), (c, 34, 20), 4.5, 4.5, IR, .4) for c in (-38, 56)]
        for c, R in ((-38, 22), (56, 16)):
            for s in (-1, 1):
                if wreck and (c, s) in ((56, 1), (-38, -1)): continue
                wheel(m, c, s * 34, R - 2 if R == 16 else 20, R, 0, 0, 12, 3.4, 'tr_logs')
        for s in (-1, 1): m.beam((40, s * 29, 70), (44, s * 33, 70), 2, 2, IR, .3)
        if not wreck: m.beam((74, 0, 20), (150, 0, 24), 5, 5, 'tr_logs', .4)
def dead_tree(m, x, y, z, h, n=5, mat='tr_bark'):
    """a small bare tree out of brushes"""
    q = m.r; P = [(x, y, z - 10)]; [P.append((P[-1][0] + q.uniform(-9, 9), P[-1][1] + q.uniform(-9, 9), z + h * .55 * (i + 1) / 4)) for i in range(4)]; limb(m, None, P, [h * .065, h * .05, h * .042, h * .036, h * .028], mat, .6, n=7, wob=.14)
    with Loose(m, 60):
        for i in range(n): a = i * 2.4 + q.random(); p = np.array(P[2 + i % 3], float); L = h * q.uniform(.30, .52); e = p + A3(math.cos(a) * L * .8, math.sin(a) * L * .8, L * .55); c = (p + e) / 2 + A3(0, 0, -L * .06) + q.uniform(-5, 5, 3); limb(m, None, [p, c, e], [h * .024, h * .016, 1.2], mat, .5, n=5); b = c + A3(math.cos(a + .9) * L * .4, math.sin(a + .9) * L * .4, L * .34); limb(m, None, [c, (c + b) / 2 + A3(0, 0, 4), b], [h * .012, h * .008, .8], mat, .5, n=4)
def castle_ext():
    """Castle Dracula, the front: courtyard (x -1760..-900, y -560..560), curtain walls, the great hall's west front with the great door, clock tower, south-west tower.
    Origin: middle of the plateau, z 0 = its level; it looks to -x. dusk_gate stands at x -1840. castle_ext_b (same origin) is everything behind and above"""
    m = M('castle_ext', 1301); m.sky(); m.group(); r = m.r; Q = (GB, 2.); W = lambda *a: wbox(m, *a, GB, 2.)
    # ---------------------------------------------------------------- the ground of the yard
    wbox(m, -1800, -566, -90, -880, 566, 2, {'top': 'tr_cobble', 'side': GB}, 1.); m.box(-1800, -62, 0, -1470, 62, 3, FL, 1., trim=False); m.box(-1190, -62, 0, -1120, 62, 3, FL, 1., trim=False)
    for s in (-1, 1): m.hull([(x, s * y, z) for x, y in ((-1490, 62), (-1440, 30), (-1420, 178), (-1450, 200)) for z in (0, 3)], FL, 1.); m.hull([(x, s * y, z) for x, y in ((-1170, 62), (-1220, 30), (-1240, 178), (-1210, 200)) for z in (0, 3)], FL, 1.); m.box(-1450, min(s * 150, s * 212), 0, -1210, max(s * 150, s * 212), 3, FL, 1., trim=False)
    # the dry fountain and the master of the house
    fx = -1330; m.tube(fx, 0, 0, 30, 128, 106, 12, G, 1.); m.tube(fx, 0, 30, 38, 133, 101, 12, G, .7); m.cyl(fx, 0, 2, 5, 108, 108, 12, 'tr_scree', 1.); m.cyl(fx, 0, 2, 50, 46, 40, 8, G, .8); m.cyl(fx, 0, 50, 58, 50, 50, 8, G, .7); m.cyl(fx, 0, 58, 104, 34, 30, 8, G, .8); m.cyl(fx, 0, 104, 114, 40, 42, 8, G, .6)
    model(m, 'dusk_st_count', (fx, 0, 114), 180, 1.12); m.hull([(fx + q * math.cos(a) * (1 if q > 30 else 1), q * math.sin(a), z) for a in np.arange(8) * .785 for q, z in ((29, 114), (29, 188))], 'clip')
    for i in range(8):
        a = i * math.pi / 4 + .39; px, py = fx + 41 * math.cos(a), 41 * math.sin(a); m.hull([(px + 7 * math.cos(a) + e * -math.sin(a) * 5, py + 7 * math.sin(a) + e * math.cos(a) * 5, z) for e in (-1, 1) for z in (30, 40)] + [(px - 8 * math.cos(a), py - 8 * math.sin(a), z) for z in (26, 44)], 'tr_brass', .4)
    heap(m, fx + 60, 60, 4, 22, 3, 12, 22, G); bone(m, fx - 70, -40, 5)
    for sx in (-1, 1):
        for sy in (-1, 1): thornbed(m, *sorted((fx + sx * 60, fx + sx * 210))[:1], *sorted((sy * 224, sy * 280))[:1], sorted((fx + sx * 60, fx + sx * 210))[1], sorted((sy * 224, sy * 280))[1], 2, 40, 3); m.box(min(fx + sx * 54, fx + sx * 216), min(sy * 216, sy * 288), 0, max(fx + sx * 54, fx + sx * 216), max(sy * 216, sy * 288), 6, {'top': 'dirt', 'side': G}, .8)
    # ---------------------------------------------------------------- curtain walls. South: 300, with a wall walk one can reach; north 420
    m.box(-1770, -640, -300, -890, -566, 300, {'side': Q, 'top': (FL, 1.), 'bot': Q}, 2., trim=False); W(-1770, 566, -300, -940, 640, 420)
    for y0, y1, z in ((-566, -554, 286), (-652, -640, 286)): m.box(-1700, y0, z, -944 if y0 < -600 else -1020, y1, z + 14, G, .8)
    merl(m, -1640, -950, -652, -634, 300, G, 40, 28, 44, 12, .08); m.box(-1640, -652, 300, -950, -634, 318, G, .8, trim=False); m.box(-1410, -566, 300, -1112, -554, 326, G, .8, trim=False)
    m.box(-1770, 554, 400, -940, 652, 420, G, .8, trim=False); m.box(-1770, 554, 420, -940, 568, 436, G, .8, trim=False); merl(m, -1640, -960, 554, 568, 436, G, 44, 30, 40, 12, .1); merl(m, -1640, -960, 638, 652, 420, G, 44, 30, 52, 12, .1)
    for s, y0, y1, h in ((-1, -650, -400, 300), (1, 400, 650, 420)): W(-1800, y0, -300, -1720, y1, h); m.box(-1812, y0, h - 16, -1708, y1, h, G, .8, trim=False)
    m.hull([(-1800 + a, y, z) for a in (0, 14) for y, z in ((-560, 300), (-400, 300), (-560, 352), (-470, 340), (-400, 312))], G, 1.)
    with facing(m, -1800, 400, -1720, 650, 'W'): merl(m, -125, 125, 0, 14, 420, G, 44, 30, 52, 12, .1)
    with Part(m, 'curtain'):
        for s, y, h in ((-1, -640, 300), (1, 640, 420)):
            with m.push(-1345, y, 0, 0 if s < 0 else 180):
                for i in range(6): buttress(m, -350 + 140 * i, -300, h - 40, 34, 52)
    # stairs up the inside of the south wall
    n = 24
    for i in range(n): z = 300 * (i + 1) / n; x0 = -1480 - 0 + i * 16.4; m.box(x0, -566, max(0, z - 34 if i > 3 else 0), x0 + 16.6 if i < n - 1 else x0 + 70, -500, z, {'top': FL, 'side': G, 'bot': G}, .8, trim=False)
    for x in (-1390, -1290, -1190): m.box(x - 14, -560, 0, x + 14, -504, 300 * ((x + 1480) / 16.4) / n - 30, G, 1., trim=False); 
    for (a, b) in ((-1390, -1290), (-1290, -1190), (-1190, -1090)): 
        zt = 300 * ((a + 1480) / 16.4) / n - 34; 
        with m.push(0, -532, 0, 0): (zt > 60) and parch(m, a + 14, b - 14, -28, 28, zt - 58, 46, 10, G, 2, zt, G, .8)
    m.box(-1090 - 14, -560, 0, -1090 + 60, -504, 270, G, 1., trim=False)
    # ---------------------------------------------------------------- corner turrets
    shaft(m, -1762, 612, -300, 560, 98, 10, GB, 2., .05, (404,)); crown(m, -1762, 612, 560, 98, 10, 60, 330, lit=2)
    T = Tube(m, 112, 86, 12, [300, 360, 420, 480], GB, 1.6); m.cyl(-1762, -612, -300, 300, 126, 112, 12, {'side': GB, 'top': FL}, 1.6)
    with m.push(-1762, -612, 0, 0):
        for i in range(12):
            if i in (0, 2, 3, 11): continue                                   # open towards the wall walks (+x, +y)
            H_ = (470, 430, 380, 330, 340, 350, 400, 470, 480, 480, 480, 480)[i]; [T.cell(i, k, top=(max(T.Z[k] + 6, min(T.Z[k + 1], H_ + r.uniform(-9, 9))),) * 2) for k in range(3) if H_ > T.Z[k] + 8]
        model(m, 'dusk_skel_sit', (-60, 18, 300), -20); m.prop('barrel', (-34, -62, 300)); m.prop('lantern', (-52, -20, 304)); glow(m, (-40, -16, 340), 190); m.dlight((-36, -12, 344), 300, '1 0.58 0.28')
    # ---------------------------------------------------------------- the great hall: a block with the porch cut in and a guard room in its south-west corner
    A0, A1 = -900, -100; W(-740, -400, -90, A1, 400, 900); W(A0, 90, -90, -740, 400, 900); W(A0, -190, -90, -740, -90, 900); W(A0, -90, 398, -740, 90, 900); wbox(m, A0, -90, -90, -740, 90, 98, {'top': FL, 'side': GB}, 1.); W(A0, -400, 220, -740, -190, 900)
    W(A0, -400, -90, -740, -190, 30); m.wall(A0, -740, -400, -376, 30, 220, GB, [], 2.); 
    with m.push(A0, -295, 0, -90): plank_ = m.wall(-105, 105, 0, 24, 30, 220, GB, [(-36, 36, 30, 140)], 2.)
    gabled(m, A0 + 15, A1, -400, 400, 900, 520, 'x')
    with facing(m, A0, -400, A1, 400, 'W'):                                   # the west front. Local x = -y
        # porch
        for s in (-1, 1): wbox(m, s * 90, -110, 90, s * 176, 0, 268, G, 1.2); m.box(min(s * 84, s * 182), -118, 250, max(s * 84, s * 182), 0, 268, G, .8)
        parch(m, -90, 90, -110, 160, 250, 148, 16, G, 6, 400, G, 1., 1.2); parch(m, -108, 108, -118, -110, 250, 172, 20, G, 6, None, G, .9)
        for s in (-1, 1): wbox(m, s * 106, -110, 268, s * 176, 0, 400, G, 1.2)
        m.hull([(x, y, z) for y in (-110, 0) for x, z in ((-176, 400), (176, 400), (0, 640))], G, 1.2); [m.hull([(x, y, z) for y in (-124, 4) for x, z in ((s * 190, 392), (s * 190, 410), (0, 672), (0, 650))], G, .9) for s in (-1, 1)]; rose(m, 0, 482, 44, -110, 9, 12)
        for s in (-1, 1): pinnacle(m, s * 176, -96, 400, 17, 170); pinnacle(m, s * 176, -10, 400, 15, 130); model(m, 'dusk_st_knight', (s * 143, -140, 98), 90, .86); m.box(min(s * 118, s * 168), -168, 90, max(s * 118, s * 168), -110, 98, G, .7)
        finial(m, 0, -112, 668, 6, 60)
        # steps
        for i in range(7): z = 98 - 14 * i; m.box(-196 - i * 8, -190 - i * 21, 0, 196 + i * 8, -100, z, {'top': FL, 'side': G}, .8, trim=False)
        m.box(-92, -112, 60, 92, 2, 98, {'top': FL, 'side': G}, .8, trim=False)
        for s in (-1, 1): m.box(min(s * 250, s * 296), -300, 0, max(s * 250, s * 296), -100, 60, G, .9); m.bev(min(s * 244, s * 302), -310, 60, max(s * 244, s * 302), -240, 72, G, 3, .8); model(m, 'dusk_st_garg', (s * 273, -276, 72), -90 if 0 else 90, 1.05); m.box(min(s * 250, s * 296), -240, 60, max(s * 250, s * 296), -100, 98, G, .9)
        # behind the arch: the passage, the leaves of the great door (one stands open), darkness with a warm heart
        m.box(-90, 158, 98, 90, 162, 398, IR, .8); m.box(-90, 40, 98, -4, 50, 398, {'side': ('tr_gothdoor' if 0 else 'tr_studded', 1.)}, 1.)
        with m.push(88, 46, 0, -112 + 180): m.box(-2, -5, 98.5, 84, 5, 330, {'side': ('tr_studded', 1.)}, 1.)
        for z in (150, 230, 310): m.box(-88, 36, z, -6, 40, z + 10, 'tr_brass', .5)
        for x in range(-78, 80, 26): m.box(x - 3, 20, 372, x + 3, 30, 400, IR, .5)
        glow(m, (30, 120, 170), 300, '1 0.42 0.20', 1.2); glow(m, (20, -20, 200), 190, WARM, 1.2); m.dlight((10, 0, 190), 460, '1 0.50 0.24')
        for s in (-1, 1): m.beam((s * 133, -118, 210), (s * 133, -150, 210), 4, 4, IR, .4); m.prop('lanternceil', (s * 133, -146, 209)); glow(m, (s * 133, -160, 176), 220)
    m.group('trigger_changelevel', 0, map='castle'); m.box(-846, -88, 99, -760, 88, 300, 'trigger'); m.group()
    with Part(m, 'front'), facing(m, A0, -400, A1, 400, 'W'):
        rose(m, 0, 842, 128, 0, 16, 24); course(m, -400, 400, 1010, 22, 14); course(m, -400, -190, 402, 20, 14); course(m, 190, 400, 402, 20, 14)
        for s in (-1, 1): litwin(m, s * 262, 470, 84, 420, 0, 0, 9, 12); litwin(m, s * 262, 170 if s < 0 else 250, 54, 150 if s < 0 else 120, 0, 1); buttress(m, s * 372, -80, 1000, 56, 84, 0, pin=0); pinnacle(m, s * 372, -24, 990, 30, 300); buttress(m, s * 186, 640, 1000, 34, 40); litwin(m, s * 96, 1040, 44, 180, 0, 0)
        litwin(m, 0, 1040, 56, 250, 0, 0); pinnacle(m, 0, 10, 1440, 26, 260); finial(m, 0, 10, 1690, 9, 90)
        for x0, x1 in ((-246, -190), (190, 246)): cloth(m, x0 - 4, x1 + 4, -44 if 0 else -2, 640, 430, torn=40)
        for s in (-1, 1):                                                     # steps up the gable
            for i in range(5): x, z = 330 - 62 * i, 1010 + 84 * i; m.box(min(s * x, s * (x + 34)), -8, z, max(s * x, s * (x + 34)), 34, z + 42, G, 1.)
        gargoyle(m, -372, -86, 400, -90, 1.5); gargoyle(m, 372, -86, 400, -90, 1.5)
    with Part(m, 'halls'):
        for s in ('S', 'N'):
            with facing(m, A0, -400, A1, 400, s):
                for i in range(5):
                    c = -400 + 160 * (i + .5); buttress(m, c - 80, -80, 860, 40, 80, 0) if i or s == 'S' else None; pinnacle(m, c - 80, -26, 850, 20, 190) if i else None
                    if abs(c) < 400 and not (s == 'N' and c > 240): litwin(m, c, 330, 60, 330, 0, (0, 0, 1, 0, 2)[i], 8, 10); litwin(m, c, 110, 30, 90, 0, 1 if i in (1, 3) else 2) if s == 'S' or i < 3 else None
                course(m, -400, 400, 880, 24, 16); [dormer(m, -260 + 130 * i, -10 if 0 else 60, 980, 44, 60, 60, 1 if i in (0, 2, 3) else 2) for i in range(5)]
    # guard room behind the side door
    with m.push(A0, -295, 0, -90):
        for s in (-1, 1): m.box(min(s * 36, s * 46), -8, 22, max(s * 36, s * 46), 26, 140, G, .7)
        m.box(-52, -12, 140, 52, 26, 156, G, .7); [m.box(-60 - 5 * i, -30 - i * 17, 0, 60 + 5 * i, 2, 30 - 10 * i, FL, .7, trim=False) for i in range(3)]
        with m.push(-35, 22, 0, 98): m.box(0, -2.5, 30.5, 70, 2.5, 139, {'side': ('tr_irondoor', 'fit')}, .5)
        m.beam((64, -2, 150), (64, -28, 150), 4, 4, IR, .3); m.prop('lanternceil', (64, -24, 149)); glow(m, (64, -36, 116), 190); m.dlight((64, -40, 118), 280, '1 0.58 0.28')
    m.box(-874, -374, 29, -742, -192, 31, {'top': 'tr_flag', 'side': G}, .8, trim=False); m.box(-780, -376, 30, -742, -330, 112, {'side': ('tr_books', 'fit'), 'top': DP}, .6); m.prop('table1', (-812, -250, 30), 0, scale='.8'); m.prop('candle', (-812, -250, 51)); glow(m, (-812, -262, 96), 170, WARM, 1.5, 21); m.box(-770, -300, 30, -744, -210, 46, DP, .5); m.box(-768, -298, 46, -746, -212, 50, 'tr_clothr', .5)
    # ---------------------------------------------------------------- clock tower
    cx0, cx1, cy0, cy1 = -950, -630, 402, 722; W(cx0, cy0, -300, cx1, cy1, 1700); W(cx0 + 24, cy0 + 24, 1700, cx1 - 24, cy1 - 24, 1730); [m.box(min(sx * 160, sx * 100) - 790, min(sy * 160, sy * 100) + 562, 1700, max(sx * 160, sx * 100) - 790, max(sy * 160, sy * 100) + 562, 1960, G, 2., trim=False) for sx in (-1, 1) for sy in (-1, 1)]
    wbox(m, cx0 + 62, cy0 + 62, 1700, cx1 - 62, cy1 - 62, 1960, G, 2.); m.box(cx0 - 8, cy0 - 8, 1950, cx1 + 8, cy1 + 8, 1984, G, 1., trim=False); needle(m, -790, 562, 1984, 178, 760, 8, flare=1.16)
    with Part(m, 'clock'):
        for i, s in enumerate('WNES'):
            with facing(m, cx0, cy0, cx1, cy1, s):
                for z in (430, 900, 1330, 1690): course(m, -166, 166, z, 26, 16)
                for q in (-1, 1): buttress(m, q * 142, -80, 1320, 44, 70, 0)
                parch(m, -52, 52, -2, 40, 1830, 90, 12, G, 3, 1950, G, 1.); m.box(-52, 40, 1730, 52, 44, 1920, 'tr_iron', .8)
                [m.box(-52, -4, 1740 + 26 * k, 52, 30, 1746 + 26 * k, DP, .6) for k in range(4)]
                if s != 'E':
                    N = 20; R = 132; zc = 1512; m.hull([(R * math.cos(2 * math.pi * (k + .5) / N), y, zc + R * math.sin(2 * math.pi * (k + .5) / N)) for k in range(N) for y in (-6, 2)], lambda q: ('tr_clockface', 'fit') if q[1] < -.9 else G)
                    for k in range(N): a, b = [2 * math.pi * (k + .5 + j) / N for j in (0, 1)]; m.hull([(q * math.cos(t), y, zc + q * math.sin(t)) for t in (a, b) for q, y in ((R - 3, -8), (R + 16, -22), (R + 26, -12), (R - 3, 2), (R + 26, 2))], G, .8, axis=(-math.sin((a + b) / 2), 0, math.cos((a + b) / 2)))
                    for th, L, w in ((math.radians(336), 112, 9), (math.radians(208), 74, 13)):                         # four minutes to seven, for ever
                        d = A3(math.sin(th), 0, math.cos(th)); p = A3(math.cos(th), 0, -math.sin(th)); c = A3(0, -11, zc); m.hull([c + d * u + p * v + A3(0, o, 0) for u, v in ((-22, 0), (0, -w * .5), (0, w * .5), (L * .72, -w * .42), (L * .72, w * .42), (L, 0)) for o in (-1.5, 1.5)], IR, .5)
                    m.cyl(0, -14, zc - 6, zc + 6, 6, 6, 8, 'tr_brass', .4); glow(m, (0, -150, zc), 170, '0.62 0.74 1', .8)
                else: litwin(m, 0, 1400, 60, 220, 0, 1)
                for z in (150, 560, 1010): litwin(m, 0, z, 40, 190, 0, (1 if (i + z) % 3 else 2) if s != 'W' or z > 500 else 1)
        for sx in (-1, 1):
            for sy in (-1, 1): x, y = -790 + sx * 160, 562 + sy * 160; m.cyl(x, y, 1890, 1960, 6, 40, 8, G, 1.); m.cyl(x, y, 1960, 2090, 40, 40, 8, G, 1.); needle(m, x, y, 2090, 42, 250, 8); gargoyle(m, x + sx * 26, y + sy * 26, 1690, math.degrees(math.atan2(sy, sx)), 1.6)
    # ---------------------------------------------------------------- the slender south-west tower and its balcony
    tx, ty = -850, -560; shaft(m, tx, ty, -300, 1260, 122, 8, GB, 2., .012, (300, 700, 1080)); crown(m, tx, ty, 1260, 122, 8, 84, 620, lit=3)
    with Part(m, 'swtower'):
        for k, (a, z) in enumerate(((180, 420), (180, 860), (225, 560), (270, 420), (270, 980), (315, 760), (180, 1120), (135, 760))):
            with m.push(tx, ty, 0, a + 90): litwin(m, 0, z, 34, 130, -(122 + .012 * (1260 - z)) * math.cos(math.pi / 8) - .5, 1 if k % 3 != 1 else 2)
        with m.push(tx, ty, 0, -90):
            R = 128 * math.cos(math.pi / 8); m.hull([(x, y, z) for x, y, z in ((-60, -R - 60, 690), (60, -R - 60, 690), (-60, -R, 690), (60, -R, 690), (-60, -R - 60, 678), (60, -R - 60, 678), (-20, -R, 610), (20, -R, 610))], G, .8); [m.box(x - 3, -R - 58, 690, x + 3, -R - 52, 722, G, .5) for x in range(-54, 60, 18)]; m.box(-60, -R - 62, 722, 60, -R - 48, 730, G, .6); litwin(m, 0, 692, 40, 120, -R, 1, 6, 6, 170)
    chain(m, (-930, -520, 1180), (-960, 440, 1240), 230, 13, 34) if 0 else None
    # ---------------------------------------------------------------- the yard: stable, well, coach, rubbish of four hundred years
    for i in range(4): x = -1660 + 120 * i; m.beam((x, 420, 0), (x, 420, 128), 12, 12, DP, .5); m.beam((x, 420, 124), (x, 562, 180), 10, 11, DP, .5); (i < 3) and m.box(x + 0, 470, 0, x + 6, 566, 66, DP, .5) if i else None
    m.beam((-1676, 420, 128), (-1284, 420, 128), 11, 12, DP, .5); [m.hull([(x, y, z + o) for x in (x0, x1) for y, z in ((396, 128), (566, 196)) for o in (0, 6)], lambda q: SL if q[2] > .3 else DP, 1.) for x0, x1 in ((-1690, -1560), (-1560, -1440), (-1390, -1276))]
    for x, y in ((-1610, 520), (-1590, 540), (-1490, 530)): m.rock((x, y, 6), 30, 'tr_thatch', .6, 14, (1.4, 1, .6), .15)
    m.box(-1668, 540, 0, -1548, 562, 24, DP, .5); model(m, 'dusk_skel_lie', (-1350, 500, 3), 200); wheel(m, -1300, 556, 20, 20, 0, -14); m.prop('prop_well', (-1080, 380, 2)); m.prop('barrel', (-1030, 420, 2)); m.prop('lumberbundle', (-1290, 470, 2), 30)
    coach(m, -1560, -300, 4, 24, True, 3, 9); wheel(m, -1500, -236, 6, 20, 20, 82); wheel(m, -1640, -380, 6, 20, 70, 80); heap(m, -960, 300, 2, 40, 7, 16, 36, GB); heap(m, -1690, -420, 2, 44, 7, 18, 40, GB); heap(m, -1700, 330, 2, 40, 6, 16, 36, GB)
    dead_tree(m, -1130, -330, 0, 260, 7); m.tube(-1130, -330, 0, 16, 46, 36, 10, G, .8); dead_tree(m, -1010, 250, 0, 190, 6)
    ironlamp(m, -1650, 92, 2, 136, -90, 380, 260); ironlamp(m, -1650, -92, 2, 136, 90, 0, broken=True); ironlamp(m, -1180, 260, 2, 136, -90, 330, 230); ironlamp(m, -1180, -230, 2, 136, 90, 330, 230)
    m.beam((-1420, 419, 122), (-1420, 412, 116), 2, 2, IR, .3); m.prop('lanternceil', (-1420, 412, 118)); glow(m, (-1420, 404, 86), 180)
    briar(m, -1550, -553, 0, 360, 210, 180); briar(m, -1100, 553, 0, 300, 280, 0); briar(m, -1470, 641, -60, 420, 300, 180); briar(m, A0 - 1, 300, 0, 170, 260, -90); briar(m, -1200, -641, -60, 480, 260, 0)
    for x, y, z in ((-1500, 0, 330), (-1200, 0, 300)): glow(m, (x, y, z), 130, '0.45 0.55 1', .5)
    return m
def castle_ext_b():
    """Castle Dracula, everything behind and above the great hall (same origin as castle_ext): the keep with its crossing tower, chapel, north wing, the Count's tower,
    bridges in the air. Nobody gets up here"""
    m = M('castle_ext_b', 1302); m.sky(); m.group(); r = m.r; W = lambda *a: wbox(m, *a, GB, 2.); Wg = lambda *a: wbox(m, *a, G, 2.)
    # ---------------------------------------------------------------- the keep
    kx0, kx1, ky0, ky1 = -100, 640, -360, 400; W(kx0, ky0, -300, kx1, ky1, 1640); m.box(kx0 - 26, ky0 - 26, 1600, kx1 + 26, ky1 + 26, 1660, G, 1.6, trim=False)
    for s, L in (('W', 812), ('E', 812), ('S', 792), ('N', 792)):
        with facing(m, kx0 - 26, ky0 - 26, kx1 + 26, ky1 + 26, s): merl(m, -L / 2, L / 2, 0, 20, 1660, G, 56, 40, 60, 16, .06)
    with Part(m, 'keep'):
        for s, L in (('W', 760), ('E', 760), ('S', 740), ('N', 740)):
            with facing(m, kx0, ky0, kx1, ky1, s):
                for z in (940, 1290, 1560): course(m, -L / 2 - 14, L / 2 + 14, z, 28, 18)
                corbels(m, -L / 2, L / 2, 0, 1600, 18, -1, 16, 24, 50)
                for i in range(5):
                    c = -L / 2 + L * (i + .5) / 5; k = (i * 3 + ord(s)) % 4
                    if s != 'W' or abs(c) > 0: litwin(m, c, 1340, 44, 170, 0, (1, 2, 1, 0)[k])
                    litwin(m, c, 980, 60, 260, 0, (0, 1, 2, 1)[k], 9, 12) if s != 'W' else None; litwin(m, c, 420, 50, 200, 0, (2, 1, 2, 2)[k]) if s == 'E' else None
                    if i: buttress(m, c - L / 10, -80, 1580, 46, 90, 0)
                for q in (-1, 1): buttress(m, q * (L / 2 - 28), -80, 1600, 60, 104, 0)
    for x, y, z0, r_, h, sp in ((kx0, ky0, 1080, 62, 860, 460), (kx1, ky1, 960, 70, 940, 520), (kx1, ky0, 1180, 54, 560, 380), (kx0, ky1, 1240, 58, 640, 420)):      # turrets that grow out of its corners
        m.cyl(x, y, z0, z0 + 150, 8, r_, 8, G, 1.6); shaft(m, x, y, z0 + 150, z0 + 150 + h, r_, 8, G, 2., 0, (z0 + 150 + h * .5,)); crown(m, x, y, z0 + 150 + h, r_, 8, 44, sp, lit=2, mer=r_ > 60)
    # the crossing tower: eight sides, two stages, a stair winds up round the outside, the highest needle of all
    qx, qy = 250, 130; shaft(m, qx, qy, 1640, 2360, 216, 8, G, 2., .02, (1960, 2300)); crown(m, qx, qy, 2360, 216, 8, 90, 0, .16); shaft(m, qx, qy, 2440, 2760, 150, 8, G, 2., 0, (2600,)); crown(m, qx, qy, 2760, 150, 8, 60, 820, .14, lit=4)
    with Part(m, 'crossing'):
        for i in range(8):
            a = 45 * i
            with m.push(qx, qy, 0, a + 90): R = 222 * math.cos(math.pi / 8); litwin(m, 0, 2020, 70, 270, -R, (0, 1, 0, 2, 0, 0, 1, 0)[i], 9, 10); R = 150 * math.cos(math.pi / 8); litwin(m, 0, 2480, 40, 110, -R, 1 if i % 2 == 0 else 2)
            t = math.radians(a + 22.5); x, y = qx + 238 * math.cos(t), qy + 238 * math.sin(t); m.hull([(qx + q * math.cos(t) + e * math.sin(t) * 15, qy + q * math.sin(t) - e * math.cos(t) * 15, z) for e in (-1, 1) for q, z in ((200, 1660), (262, 1660), (250, 2280), (200, 2330))], G, 2.); pinnacle(m, x, y, 2270, 20, 300)
        for k in range(44): t = math.radians(200 + 13 * k); z = 1690 + 15.4 * k; m.hull([(qx + q * math.cos(t + e), qy + q * math.sin(t + e), z + h) for e in (0, .235) for q, h in ((205, 0), (205, 16), (292, 4), (292, 16), (205, -34))], G, 1.)
    # ---------------------------------------------------------------- lower palace to the east
    W(640, -520, -300, 1420, 560, 820); gabled(m, 640, 1430, -520, 20, 820, 430, 'x'); gabled(m, 640, 1430, 20, 560, 820, 380, 'x')
    with Part(m, 'palace'):
        for s, L in (('E', 1080), ('S', 780), ('N', 780)):
            with facing(m, 640, -520, 1420, 560, s):
                n = round(L / 150); course(m, -L / 2, L / 2, 430, 22, 14); course(m, -L / 2, L / 2, 800, 22, 14)
                for i in range(n):
                    c = -L / 2 + L * (i + .5) / n; k = (i * 5 + ord(s)) % 7; litwin(m, c, 510, 48, 200, 0, (1, 2, 1, 0, 2, 1, 2)[k]); litwin(m, c, 170, 40, 160, 0, (2, 1, 2, 2, 1, 2, 1)[k]); i and buttress(m, c - L / n / 2, -300, 800, 44, 110, 0, GB)
        for y, n in ((-420, 4), (470, 4)):
            with m.push(1030, y if y < 0 else y, 0, 0 if y < 0 else 180): [dormer(m, -270 + 180 * i, 40 if y < 0 else 30, 930, 54, 80, 90, (1, 2, 1, 1)[i]) for i in range(n)]
    # ---------------------------------------------------------------- the chapel on the south side, its rose window looks down the road
    px0, px1, py0, py1 = -140, 700, -1080, -640; W(px0, py0, -300, px1, py1, 600); gabled(m, px0 + 15, px1, py0, py1, 600, 470, 'x'); W(100, -640, -300, 640, -360, 420)
    m.cyl(px1, -860, -300, 520, 200, 200, 10, GB, 2.); m.cyl(px1, -860, 520, 800, 216, 20, 10, SL, 1.6); needle(m, 180, -860, 1040, 54, 560, 8); m.cyl(180, -860, 900, 1040, 52, 52, 8, G, 1.4)
    with Part(m, 'chapel'):
        with facing(m, px0, py0, px1, py1, 'W'): rose(m, 0, 640, 104, 0, 15, 24); parch(m, -60, 60, -30, 4, 120, 110, 16, G, 4, None, G, 1.); m.box(-60, -3, -20, 60, 3, 230, 'tr_studded', 1.); [litwin(m, s * 140, 180, 52, 330, 0, 0, 8, 10) for s in (-1, 1)]; [buttress(m, s * 206, -300, 640, 48, 90, 0) or pinnacle(m, s * 206, -30, 640, 26, 260) for s in (-1, 1)]; course(m, -220, 220, 470, 20, 12); pinnacle(m, 0, 10, 1090, 22, 170)
        with facing(m, px0, py0, px1, py1, 'S'):
            for i in range(5): c = -420 + 168 * (i + .5); litwin(m, c, 150, 66, 370, 0, (0, 0, 2, 0, 0)[i], 9, 12); flyer(m, c - 84, 0, 560, -190, 330, 36, 56, 190, -300); buttress(m, c - 84, 200, 590, 36, 30)
            course(m, -420, 420, 580, 22, 16)
        for i in range(5):
            a = math.radians(-72 + 36 * i)
            with m.push(px1, -860, 0, math.degrees(a) + 90): litwin(m, 0, 130, 46, 330, -200 * math.cos(math.pi / 10), 0, 8, 10)
            b = a + math.radians(18)
            if i < 4:
                with m.push(px1, -860, 0, math.degrees(b) + 90): flyer(m, 0, -196, 480, -360, 260, 34, 50, 170, -300)
    # ---------------------------------------------------------------- the north wing: its far end has fallen in
    nx0, nx1, ny0, ny1 = -630, 700, 420, 900; W(nx0 + 20, ny0 + 60, -300, 420, ny1, 640); gabled(m, nx0 + 30, 420, ny0 + 60, ny1, 640, 420, 'x'); ragged(m, 420, 860, ny1 - 40, ny1, -300, [(420, 640), (560, 560), (700, 330), (860, 150)], GB, 2., 74, 40, [(500, 560, 250, 430)]); ragged(m, 420, 860, 560, 600, -300, [(420, 660), (600, 500), (860, 210)], GB, 2., 74, 40)
    with m.push(860, 0, 0, 90): ragged(m, 560, 900, -40, 0, -300, [(560, 210), (700, 130), (900, 160)], GB, 2., 68, 30)
    m.box(420, 600, -300, 820, 860, 60, GB, 2., trim=False); heap(m, 640, 730, 60, 150, 10, 50, 120, GB); [m.beam((430, 620 + 70 * i, 560), (560 + 40 * i, 640 + 66 * i, 330 - 60 * i), 20, 22, DP, 1.) for i in range(3)]
    sx, sy = 900, 940; shaft(m, sx, sy, -300, 1180, 128, 8, GB, 2., .014, (420, 860)); crown(m, sx, sy, 1180, 128, 8, 84, 0, .22)
    T = Tube(m, 118, 88, 8, [0, 150, 300], G, 2., math.pi / 8)
    with m.push(sx, sy, 1262, 0): [T.cell(i, k, top=((280, 250, 170, 120, 90, 140, 220, 290, 280)[i], (280, 250, 170, 120, 90, 140, 220, 290, 280)[i + 1]) if k == 0 and (280, 250, 170, 120, 90, 140, 220, 290)[i] < 150 else None) if k == 0 else (290 > (280, 250, 170, 120, 90, 140, 220, 290)[i] > 200 and T.cell(i, 1, z0=150, z1=(280, 250, 170, 120, 90, 140, 220, 290)[i])) for i in range(8) for k in (0, 1)]
    with Part(m, 'north'):
        with facing(m, nx0 + 20, ny0 + 60, 420, ny1, 'N'):
            for i in range(6): c = -515 + 172 * (i + .5); litwin(m, c, 330, 50, 220, 0, (1, 0, 2, 1, 2, 2)[i]); litwin(m, c, 70, 40, 140, 0, (2, 1, 2, 2, 1, 2)[i]); buttress(m, c - 86, -300, 620, 46, 100, 0, GB)
            course(m, -515, 515, 620, 22, 14); [dormer(m, -380 + 190 * i, 50, 740, 50, 74, 80, (1, 2, 2, 1, 2)[i]) for i in range(5)]
        for k, (a, z) in enumerate(((180, 520), (90, 700), (45, 380), (0, 900), (135, 980), (225, 960))):
            with m.push(sx, sy, 0, a + 90): litwin(m, 0, z, 34, 130, -(128 + .014 * (1180 - z)) * math.cos(math.pi / 8) - .5, 1 if k % 2 else 2)
    # ---------------------------------------------------------------- the Count's tower: thin at the foot, wide at the top, behind everything
    gx, gy = 1120, -440; shaft(m, gx, gy, -300, 1980, 150, 10, GB, 2., .016, (900, 1420)); m.cyl(gx, gy, 1980, 2140, 150, 236, 10, G, 2.); shaft(m, gx, gy, 2140, 2480, 236, 10, G, 2., 0, (2300,)); crown(m, gx, gy, 2480, 236, 10, 80, 0, .10); shaft(m, gx, gy, 2550, 2640, 170, 10, G, 2.); needle(m, gx, gy, 2640, 176, 700, 10)
    with Part(m, 'count'):
        for i in range(10):
            a = 36 * i
            with m.push(gx, gy, 0, a + 90): R = 236 * math.cos(math.pi / 10); litwin(m, 0, 2180, 62, 230, -R, (0, 1, 1, 0, 1, 0, 1, 1, 0, 2)[i], 9, 10, 150)
            t = math.radians(a + 18); m.hull([(gx + q * math.cos(t) + e * math.sin(t) * 12, gy + q * math.sin(t) - e * math.cos(t) * 12, z) for e in (-1, 1) for q, z in ((150, 1850), (166, 1900), (236, 2120), (252, 2140), (236, 2160), (150, 2160))], G, 1.); i % 2 == 0 and (pinnacle(m, gx + 226 * math.cos(t), gy + 226 * math.sin(t), 2556, 20, 210), gargoyle(m, gx + 232 * math.cos(t), gy + 232 * math.sin(t), 2150, a + 18, 1.7))
        for k, (a, z) in enumerate(((180, 1000), (216, 1250), (252, 1500), (288, 1100), (324, 1350), (144, 1600), (180, 1720), (252, 700))):
            with m.push(gx, gy, 0, a + 90): litwin(m, 0, z, 36, 140, -(150 + .016 * (1980 - z)) * math.cos(math.pi / 10) - .5, 1 if k % 3 else 2)
        with m.push(gx, gy, 0, 90):                                            # his balcony, over nothing, towards the road
            pass
    # ---------------------------------------------------------------- ways through the air
    skybridge(m, (-640, 540, 1180), (-96, 330, 1240), 84, 100, 120); skybridge(m, (628, -240, 1430), (984, -400, 1500), 76, 96, 110); skybridge(m, (440, 60, 2120), (908, -330, 2230), 70, 88, 150); skybridge(m, (560, 400, 1090), (820, 850, 1010), 72, 90, 90, 0)
    with Part(m, 'air'):
        chain(m, (-640, 700, 1500), (560, 420, 1560), 300, 17, 40); chain(m, (610, -330, 1960), (1010, -520, 1940), 120, 14, 18)
        for x, y, z, a, s in ((kx0 - 40, 20, 1640, 180, 2.4), (kx1 + 40, 20, 1640, 0, 2.2), (260, ky0 - 40, 1640, -90, 2.2), (260, ky1 + 40, 1640, 90, 2.2), (px0 - 20, -860, 1080, 180, 1.5), (1440, -250, 1240, 0, 1.6), (1440, 290, 1190, 0, 1.6)): gargoyle(m, x, y, z, a, s)
        for x in (30, 180, 330, 480):
            with m.push(0, ky0 - 26, 0, 0): cloth(m, x, x + 74, -30 if 0 else -2, 1280 if x in (30, 480) else 1300, 1060 if x < 200 else 1100, torn=60)
        for i in range(14): a = i * .45; t = math.radians(-90 + 0); m.beam((gx + 260 * math.cos(a), gy + 260 * math.sin(a), 2560), (gx + 268 * math.cos(a), gy + 268 * math.sin(a), 2640), 5, 5, IR, .5)
    briar(m, 560, ny1 + 1, -80, 460, 420, 180, 5); briar(m, 1421, 200, -80, 520, 460, 90, 5); briar(m, 400, py0 - 200, -100, 10, 10, 0) if 0 else None
    return m
# ------------------------------------------------------------------------------------------------------------------ the broken gate
def winding(m, r0, r1, n, rise, a0, step=13.333, sgn=1, mat=FL):
    """steps winding up round 0,0 from angle a0 (degrees)"""
    for k in range(n):
        a, b = sorted(math.radians(a0 + sgn * step * (k + e)) for e in (0, 1.02)); z = rise * (k + 1); m.hull([(q * math.cos(t), q * math.sin(t), h) for t in (a, b) for q in (r0, r1) for h in (z - rise - 1, z)] + [(q * math.cos((a + b) / 2), q * math.sin((a + b) / 2), z - rise * 2) for q in (r0 + 4, r1)], {'top': mat, 'side': G, 'bot': G}, .7)
def doorleaf(m, w, h, char=True):
    """one leaf of the great gate, lying flat: x 0..w, y 0..h, its outer face up. Black oak, iron bands, the dents of a hammer"""
    B = 'tr_studded'; m.box(0, 0, 0, w, h * .52, 9, {'top': (B, .8), 'side': DP}, .8); m.hull([(x, y, z) for x in (0, w) for y, z in ((h * .52, 0), (h * .52, 9), (h, 26), (h, 17))], {'top': (B, .8), 'side': DP}, .8)
    for y, t in ((h * .08, 0), (h * .44, 0)): m.box(-3, y, 7, w + 2, y + 13, 12, IR, .5)
    m.hull([(x, y, z) for x in (-3, w + 2) for y, z in ((h * .82, 17), (h * .82, 22.5), (h * .89, 25), (h * .89, 19.6))], IR, .5); m.beam((w * .4, h * .60, 14), (w + 26, h * .70, 34), 13, 4, IR, .5)      # a band torn loose
    for x, y, q in ((w * .55, h * .30, 17), (w * .30, h * .24, 11)): m.cyl(x, y, 8, 10.6, q, q * .86, 10, IR, .4); m.cyl(x, y, 10.6, 11, q * .7, q * .7, 10, 'tr_basalt', .4)
    if char: [m.hull([(w * a + e, h + d, z) for e, d, z in ((0, -6, 16), (12, -6, 17), (0, -6, 25), (12, -6, 26), (5, L, 28))], 'tr_basalt', .5) for a, L in ((.05, 14), (.28, 26), (.5, 10), (.72, 30), (.86, 12))]
def dusk_gate():
    """the broken gate. It looks to -x; origin = middle of the passage on the road; belongs at x -1840 of castle_ext. Passage y -90..90, 226 high. South tower whole, with a stair
    to the gatehouse over the passage (floor z 276) and on to the castle's south-west wall (z 300); the north tower has come down. Four hundred years ago one man broke in here with a hammer"""
    m = M('dusk_gate', 1302); m.sky(); m.group(); r = m.r; W = lambda *a: wbox(m, *a, GB, 1.5)
    # ---- the way
    wbox(m, -190, -92, -90, 170, 92, 1.5, {'top': 'tr_cobble', 'side': GB}, 1.); W(-150, -430, -300, 120, 430, -2)
    # ---- the passage: walls, vault with the slot of the portcullis and two murder holes
    for s in (-1, 1):
        for a, b in ((-120, -66), (-50, 110)):
            if s < 0 and a == -50: W(-50, -130, -2, -38, -90, 262); W(38, -130, -2, 110, -90, 262); W(-38, -130, 112, 38, -90, 262); continue
            W(a, s * 90, -2, b, s * 130, 262)
        W(-66, s * 102, -2, -50, s * 130, 262)
    with m.push(0, 0, 0, 90):                                                 # local x = y, local y = -x
        for y0, y1 in ((66, 120), (10, 50), (-30, -10), (-110, -50)): parch(m, -90, 90, y0, y1, 130, 96, 18, G, 5, 262, GB, 1., 1.5)
        for y0, y1 in ((-10, 10), (-50, -30)): [m.box(a, y0, 226, b, y1, 262, GB, 1.5, trim=False) for a, b in ((-90, -42), (42, 90))]
        parch(m, -90, 90, 120, 134, 130, 96, 24, G, 6, None, G, .9); parch(m, -90, 90, -122, -110, 130, 96, 20, G, 6, None, G, .9); [m.box(min(s * 90, s * 114), 120, -2, max(s * 90, s * 114), 134, 130, G, .8) for s in (-1, 1)]
    # ---- the gatehouse on top
    for x0, x1, y0, y1 in ((-120, -66, -110, 110), (-50, -30, -110, 110), (-10, 30, -110, 110), (50, 110, -110, 110), (-30, -10, -110, -42), (-30, -10, 42, 110), (30, 50, -110, -42), (30, 50, 42, 110), (-66, -50, -110, -90), (-66, -50, 90, 110)): m.box(x0, y0, 262, x1, y1, 276, {'top': DP, 'side': DP, 'bot': G}, .6, trim=False)
    m.box(-66, -90, 272, -50, 90, 276, DP, .5) if 0 else None
    with m.push(0, 0, 0, -90):                                                # west front: local x = -y, local y = x
        m.wall(-130, 130, -120, -100, 262, 424, GB, [(-76, -56, 306, 366), (-10, 10, 306, 372), (56, 76, 306, 366)], 1.5); m.wall(-130, 130, 92, 110, 262, 424, GB, [(-34, 34, 312, 384)], 1.5); m.box(-40, 88, 306, 40, 114, 312, G, .7)
        merl(m, -130, 130, -136, -120, 424, G, 30, 22, 38, 12, .15); m.box(-130, -136, 408, 130, -120, 440, G, 1., trim=False); corbels(m, -128, 128, -120, 408, 9, -1, 12, 16, 26); merl(m, -130, 130, 96, 110, 424, G, 30, 22, 34, 10, .2)
        m.hull([(q, y, z) for y in (-126, -119) for q, z in ((-44, 372 - 100), (44, 272), (-52, 296), (52, 296), (-52, 366), (52, 366), (0, 246))], G, .8) if 0 else None
        cloth(m, 92, 128, -122, 392, 250, torn=60)
    for s in (-1, 1): W(-100, s * 110, 262, -60 if s < 0 else 92, s * 130, 424); s < 0 and (W(60, -130, 262, 92, -110, 424), W(-60, -130, 390, 60, -110, 424), W(-60, -130, 262, 60, -110, 276))
    W(-100, -110, 410, 92, 110, 424); [m.beam((x, -112, 402), (x, 112, 402), 12, 13, DP, .5) for x in (-60, 0, 60)]
    # ---- south tower: whole. Its door is in the passage, the stair turns once
    n = 16; ty = -270; Z = [-6, 60, 120, 190, 262, 276, 340, 400, 470, 540]
    with m.push(0, ty, 0, 0):
        T = Tube(m, 150, 114, n, Z, GB, 1.5, 0.)
        for i in range(n):
            for k in range(9):
                if (i in (3, 4) and k in (0, 1)) or (i in (3, 4) and k in (5, 6)) or (i in (11, 12) and k in (6,)) or (i, k) in ((7, 2), (9, 6), (1, 6), (14, 3), (8, 8), (12, 8), (4, 8), (0, 8)): continue
                if i in (11, 12) and k == 5: T.cell(i, k, z1=300); T.cell(i, k, z0=276, z1=300); continue
                T.cell(i, k)
        m.cyl(0, 0, -300, -6, 176, 162, n, GB, 1.5, a0=0); m.cyl(0, 0, -10, 0, 116, 116, n, {'top': FL, 'side': GB}, .8, a0=0); ring(m, 0, 0, 0, 0, 3) if 0 else None
        winding(m, 58, 118, 20, 13.8, 118); m.cyl(0, 0, 0, 262, 12, 12, 8, G, .8); [m.beam((10 * math.cos(t), 10 * math.sin(t), 13.8 * k + 6), (62 * math.cos(t), 62 * math.sin(t), 13.8 * k + 6), 5, 6, DP, .4) for k, t in ((k, math.radians(118 + 13.333 * (k + .5))) for k in range(2, 20, 4))]
        for i in range(n):
            c = (i + .5) * 22.5; o = c > 272 or c < 28; a, b = [2 * math.pi * (i + e) / n for e in (0, 1)]; m.hull([(q * math.cos(t), q * math.sin(t), z) for t in (a, b) for q in (4, 57 if o else 117) for z in (265, 276)], DP, .6)
        for i in range(12, 17): a, b = [2 * math.pi * (i + e) / n for e in (0, 1)]; m.beam((57 * math.cos(a), 57 * math.sin(a), 276), (57 * math.cos(a), 57 * math.sin(a), 310), 4, 4, DP, .4); i < 16 and m.beam((57 * math.cos(a), 57 * math.sin(a), 309), (57 * math.cos(b), 57 * math.sin(b), 309), 4, 5, DP, .4)
        m.box(-46, -106, 276, 14, -78, 288, G, .7); m.cyl(0, 0, 528, 540, 116, 116, n, DP, .8, a0=0); crown(m, 0, 0, 540, 150, 12, 64, 360, lit=2, a0=0.)
        m.prop('lantern', (-60, 30, 280)); glow(m, (-40, 20, 320), 210); m.dlight((-30, 10, 330), 330, '1 0.58 0.28'); glow(m, (30, 60, 70), 170); m.prop('lanternceil', (30, 96, 112)) if 0 else None
    # across to the castle's wall
    W(-50, -486, -300, 130, -392, 286); m.box(-50, -486, 286, 130, -404, 300, {'top': FL, 'side': G}, .8, trim=False); m.box(-50, -486, 300, -36, -404, 334, G, .9, trim=False)
    # ---- north tower: it stood 540 high too
    H = (430, 470, 500, 520, 440, 380, 300, 210, 130, 60, 40, 96, 150, 60, 40, 330)
    with m.push(0, 270, 0, 0):
        Z2 = [-6, 60, 120, 190, 262, 340, 400, 470, 540]; T = Tube(m, 150, 114, n, Z2, GB, 1.5, 0.); m.cyl(0, 0, -300, -6, 176, 162, n, GB, 1.5, a0=0); m.cyl(0, 0, -10, 0, 116, 116, n, {'top': FL, 'side': GB}, .8, a0=0)
        tubewall(T, H, {(0, 0), (0, 1), (15, 0), (15, 1), (2, 3), (4, 5), (1, 6)})
        for a in (30, 62, 96): t = math.radians(a); m.beam((112 * math.cos(t), 112 * math.sin(t), 268), (30 * math.cos(t + .5), 30 * math.sin(t + .5), 268 - a * .9), 11, 13, DP, .5)
        m.box(20, 40, 262, 90, 96, 270, DP, .5) if 0 else None; heap(m, 20, 20, 0, 70, 9, 24, 60, GB); m.prop('prop_crate', (70, 60, 0), 40)
    heap(m, -200, 300, -6, 90, 12, 30, 76, GB); heap(m, -120, 120, 0, 34, 5, 22, 44, GB); heap(m, 150, 200, 0, 70, 8, 22, 54, GB); heap(m, 210, 330, 0, 60, 5, 20, 40, GB)
    # ---- where the hammer struck: the crushed corner of the jamb, cracks, the hinge
    for y, z, s_, a in ((104, 90, 30, 20), (110, 120, 24, -30), (100, 58, 22, 50), (118, 74, 20, 10)): chunk(m, (-132 + r.uniform(-4, 4), y, z), (s_, s_ * .7, s_), (a, 20, a), GB, .2, 2)
    with Loose(m):
        for P in ([(94, 96), (112, 150), (104, 196), (126, 250), (118, 300)], [(112, 150), (132, 168), (138, 200)], [(96, 80), (112, 48), (104, 10)]):
            for (a, b), (c, d) in zip(P, P[1:]): m.beam((-120.6, a, b), (-120.6, c, d), 3.4, 2, 'tr_basalt', .4)
    for s, z in ((-1, 60), (-1, 170)):                                         # rune-worked hinges: these two still hang in the south jamb, one cracked through
        m.box(-104, -92, z - 12, -70, -84, z + 12, IR, .5); m.box(-100, -84.4, z - 7, -74, -83.4, z + 7, {'side': ('tr_rune', .30), 'top': IR, 'bot': IR}, .3); m.beam((-104, -82, z - 14), (-104, -82, z + 14), 9, 9, IR, .4, round_=8)
        if z == 170: m.beam((-84, -83, z - 14), (-92, -83, z + 14), 2.4, 2.4, 'tr_basalt', .3)
    with Tilt(m, (92, 40, 5), 30, 6, 80): m.box(-17, -4, -12, 17, 4, 12, IR, .5); m.box(-13, 4, -7, 13, 5, 7, {'side': ('tr_rune', .30), 'top': IR, 'bot': IR}, .3); m.beam((-19, 0, -14), (-19, 0, 12), 9, 9, IR, .4, round_=8)
    glow(m, (-86, -70, 116), 80, '1 0.45 0.16', 2.)
    # ---- the doors, thrown inwards
    with Tilt(m, (196, 44, 3), -76, 0, 0): doorleaf(m, 88, 206)
    with Tilt(m, (236, -128, 30), 68, 14, -9): doorleaf(m, 88, 206)
    heap(m, 268, -96, 0, 26, 5, 18, 36, GB); m.beam((150, -20, 6), (236, 34, 10), 9, 10, IR, .5); m.beam((180, -70, 4), (214, -58, 22), 8, 8, IR, .5)
    # ---- the portcullis hangs by one chain
    with Loose(m), Tilt(m, (-58, 6, 205), 90, 0, 9):
        for i in range(8): x = -80 + 23 * i; b = (-62, -70, -66, -48, -30, -20, -34, -52)[i]; m.beam((x, 0, 60), (x, 0 if i not in (4, 5) else -10, b), 5.5, 5.5, IR, .4); m.hull([(x + p, q + (0 if i not in (4, 5) else -10), z) for p, q, z in ((-3.5, -3.5, b), (3.5, -3.5, b), (-3.5, 3.5, b), (3.5, 3.5, b), (0, 0, b - 13))], IR, .4)
        for z in (-26, 6, 38): m.beam((-86, 0, z), (86, 0, z), 7, 4, IR, .4)
        chain(m, (-60, 0, 60), (-60, 0, 130), 0, 4)
    # ---- upstairs: the winch, a last hand of cards
    for y in (-30, 34): m.box(-96, y - 5, 276, -30, y + 5, 288, DP, .5); m.beam((-63, y, 286), (-63, y, 326), 9, 10, DP, .5)
    m.beam((-63, -52, 320), (-63, 56, 320), 20, 20, 'tr_logs', .5, round_=10); [m.beam((-63 - 26 * math.cos(t), -50, 320 - 26 * math.sin(t)), (-63 + 26 * math.cos(t), -50, 320 + 26 * math.sin(t)), 4, 4, IR, .4) for t in (.3, 1.35, 2.4)]
    with Loose(m): chain(m, (-63, 6, 308), (-59, 6, 262), 0, 4); [m.tube(0, 0, 0, 0, 0, 0, 3, IR)] if 0 else None
    m.prop('table1', (34, 44, 276), 10, scale='.85'); m.prop('chair1', (0, 44, 276), 0); m.prop('chair1', (72, 52, 276), 200); model(m, 'dusk_skel_chair', (0, 44, 276), 0); m.prop('candle', (42, 34, 298)); clipbox(m, 14, 24, 276, 54, 64, 300)
    with Loose(m): [m.hull([(x + p * math.cos(a) - q * math.sin(a), y + p * math.sin(a) + q * math.cos(a), z) for p in (-2.6, 2.6) for q in (-3.8, 3.8) for z in (292.8 + .1 * k, 293.3 + .1 * k)], 'tr_clothc', .2) for k, (x, y, a) in enumerate(((20, 40, .2), (22, 45, .5), (21, 50, .8), (36, 48, 1.4), (40, 52, 1.1), (46, 58, 2.), (48, 44, 2.6)))]
    glow(m, (36, 30, 330), 200); m.dlight((36, 30, 330), 300, '1 0.60 0.30'); m.prop('barrel', (-84, 86, 276)); m.prop('prop_weaponstand', (84, 90, 276), 180); m.box(-96, -106, 276, -72, -70, 300, DP, .5)
    # ---- light: fire baskets that nobody admits to lighting
    for x, y in ((-150, -108), (134, 108)): m.beam((x, y, 0), (x, y, 92), 5, 5, IR, .4); m.cyl(x, y, 92, 108, 7, 15, 8, IR, .4); m.cyl(x, y, 107, 111, 13, 9, 8, 'tr_coals', .4); m.box(x - 10, y - 10, -4, x + 10, y + 10, 6, G, .5); glow(m, (x, y, 140), 300, FIRE, 1.2); m.dlight((x, y, 142), 420, '1 0.52 0.22')
    model(m, 'dusk_skel_lie', (120, -60, 2), 150); return m
# ------------------------------------------------------------------------------------------------------------------ the Thorn Gate
def thorn_gate():
    """a wall of black briar across the pass, 560 wide (y -280..280), 460 high, 90 deep; the road runs along x through an arch (y -80..80, 200 high) that three seals close"""
    m = M('thorn_gate', 1401); m.sky(); m.group(); r = m.r; hw = 80
    A = [(y, z) for y, z in parc(-hw, hw, 92, 112, 5)]
    # what stops people: blocks nobody sees
    for s in (-1, 1): clipbox(m, -44, *sorted((s * 84, s * 300))[:1], -40, 44, sorted((s * 84, s * 300))[1], 460)
    for (a, b), (c, d) in zip(A, A[1:]): clip(m, [(x, y, z) for x in (-44, 44) for y, z in ((a, b), (c, d), (a, 460), (c, 460))])
    model(m, 'dusk_briar', (0, 0, 0))                                          # the stems themselves (dusk_trees.py)
    # the thicket between them, in three layers
    with Loose(m):
        for x, sc, o in ((-34, 1.9, 0), (2, 1.6, 37), (34, 1.9, 71)):
            H = [(-280, 400), (-190, 446), (-60, 420), (70, 452), (190, 424), (280, 396)]; T = lambda y: float(np.interp(y, [h[0] for h in H], [h[1] for h in H])) + 8 * math.sin(y / 23. + x)
            edge = lambda y: 0 if abs(y) >= hw - 4 else max(z for (a, b), (c, d) in zip(A, A[1:]) for z in ([b + (d - b) * (y - a) / (c - a)] if a <= y <= c and c > a else [0])) - 6
            Q = sorted({*np.linspace(-280, 280, 9), *[a for a, _ in A[1:-1]], -hw + 2, hw - 2})
            for a, b in zip(Q, Q[1:]):
                c = (a + b) / 2; z0 = (lambda y: -10) if abs(c) > hw - 4 else edge; m.hull([(xx, y, z) for xx in (x - .4, x + .4) for y in (a, b) for z in (z0(y), T(y))], lambda q: ('{tr_thorns', {'at': (x, o * 3, o), 'su': sc, 'sv': sc}) if abs(q[0]) > .9 else 'skip')
        for i in range(16): y = r.uniform(-275, 275); z = r.uniform(30, 430); z = max(z, 270) if abs(y) < 130 else z; s = (-1, 1)[i % 2]; m.card((s * r.uniform(46, 62), y, z), (r.uniform(-.5, .5), 1, r.uniform(-.5, .5)), (r.uniform(-.4, .4), r.uniform(-.4, .4), 1), 110, 110, '{tr_thorns')
        for i in range(8): y = -245 + 70 * i; abs(y) > 110 and m.card((r.uniform(-80, 80), y, 26), (.3, 1, 0), (r.uniform(-.7, .7), 0, 1), 120, 64, '{tr_thorns')
    # roots over the ground, and what the briar has kept
    model(m, 'dusk_skel_sit', (-52, 196, 120), 200, 1., -30); model(m, 'dusk_skel_lie', (-96, -170, 1), 250); m.beam((-60, -150, 2), (-88, -112, 3), 3, 1.4, IR, .3)
    # ---- the three seals (each a brush model of its own)
    def seal(name, x, a, b, disc, mat, R, col):
        m.group('func_dusk_seal', 0, targetname=name, hide={'seal_drowned': 'night_05_drowned!', 'seal_sun': 'night_07_sun!', 'seal_forge': 'night_09_forge!'}[name], _minlight='70', _shadow='0'); a, b = A3(x, *a), A3(x, *b); d = unit(b - a); p = np.cross((1., 0, 0), d); L = np.linalg.norm(b - a); n = 9
        for i in range(n): c = a + d * L * (i + .5) / n; m.hull([c + d * u * L / n * .43 + p * v + A3(o, 0, 0) for u, v in ((-1, 0), (-.6, 6), (.6, 6), (1, 0), (.6, -6), (-.6, -6)) for o in (-1.6, 1.6)], mat, .5)
        c = A3(x, *disc); k = 12; m.hull([c + A3(o, R * math.cos(t), R * math.sin(t)) for t in np.arange(k) * 2 * math.pi / k for o in (-3, 3)], mat, .6)
        for i in range(k): t = 2 * math.pi * i / k; m.hull([c + A3(o, (R + e) * math.cos(t + f), (R + e) * math.sin(t + f)) for e, f in ((3, -.17), (3, .17), (15 if i % 3 == 0 else 9, 0)) for o in (-2, 2)], mat, .4)
        m.group(); glow(m, (x - 50, *disc), 110, col, 1.4); glow(m, (x + 50, *disc), 110, col, 1.4)
    seal('seal_drowned', -14, (-82, 20), (74, 176), (-34, 66), 'tr_crystal', 25, '0.25 0.85 0.85'); seal('seal_sun', 0, (82, 20), (-74, 176), (0, 124), 'tr_gold', 27, '1 0.78 0.25'); seal('seal_forge', 14, (-84, 88), (84, 88), (36, 66), 'tr_rune', 25, '1 0.38 0.12')
    # the briar across the arch: solid, and gone for whoever has earned it (server/sv_dusk.qc)
    m.group('func_dusk_thorns', 0, targetname='dusk_thorns', hide='night_10_gate!', _minlight='30', _shadow='0')
    for x in (-30, 0, 30): m.box(x - 1.5, -88, -2, x + 1.5, 88, 214, '{tr_thorns', .5)
    m.dlight((-60, 0, 100), 340, '0.9 0.7 0.5'); return m
# ------------------------------------------------------------------------------------------------------------------ Harrow
class Lean:
    """with Lean(m, .03, 0): what is built inside leans over with its height, floors stay level: crooked old houses"""
    def __init__(s, m, sx=0., sy=0., yaw=0., x=0, y=0, z=0): s.m, s.S, s.o = m, rz(yaw) @ np.array([[1, 0, sx], [0, 1, sy], [0, 0, 1.]]), A3(x, y, z)
    def __enter__(s): s.m.stk.append((s.m.R, s.m.t)); s.m.t = s.m.t + s.m.R @ s.o; s.m.R = s.m.R @ s.S; return s.m
    def __exit__(s, *a): s.m.R, s.m.t = s.m.stk.pop()
def boards(m, x0, x1, z0, z1, y, n=4):
    """an opening nailed up from outside (wall face at local y, looking to -y)"""
    for i in range(n): z = z0 + (z1 - z0) * (i + .5) / n + m.r.uniform(-3, 3); d = m.r.uniform(-5, 5); m.beam((x0 - 9, y - 3.6, z - d), (x1 + 9, y - 3.6 - .3 * (i % 2), z + d), 2.4, 9, DP, .5)
def hwall(m, L, z0, z1, holes=(), T=12, wall=CP, frame=DP, bays=84, sill=True, brace=.6, plinth=0, base='tr_field', glass='tr_window', part=''):
    """a half-timbered wall along local x (-L/2 .. L/2), its outer face at y 0 looking to -y. holes = (x0, x1, z0, z1, kind): d door, w window, b nailed up, o empty"""
    H = [q[:4] for q in holes]; X = L / 2
    if plinth: m.wall(-X, X, -3, T, z0, z0 + plinth, base, [q for q in H if q[2] < z0 + plinth], .8); m.wall(-X, X, 0, T, z0 + plinth, z1, wall, [(a, b, max(c, z0 + plinth), e) for a, b, c, e in H], 1.)
    else: m.wall(-X, X, 0, T, z0, z1, wall, H, 1.)
    zs = z0 + plinth; D = [q for q in H if q[2] <= zs + 1]; cuts = sorted([-X, *[v for q in D for v in (q[0] - 7, q[1] + 7)], X])
    with Part(m, 'fr%s%d' % (part, round(math.degrees(math.atan2(m.R[1, 0], m.R[0, 0])) / 90) % 4)):
        if sill: [m.box(a, -4, zs, b, 1, zs + 8, frame, .45) for a, b in zip(cuts[::2], cuts[1::2]) if b - a > 8]
        m.box(-X, -4, z1 - 9, X, 1, z1, frame, .45); n = max(1, round(L / bays)); P = [-X + L * i / n for i in range(n + 1)]
        for i, p in enumerate(P):
            if any(a - 10 < p < b + 10 for a, b, *_ in H): continue
            q = min(max(p, -X + 5), X - 5); m.box(q - 5, -4.5, zs + 6, q + 5, 1, z1 - 8, frame, .45)
        for i, (a, b) in enumerate(zip(P, P[1:])):
            if any(q[0] < b and q[1] > a for q in H) or m.r.random() > brace: continue
            k = i % 2; m.beam((a + 6, -1.2, (zs + 9, z1 - 10)[k]), (b - 6, -1.2, (z1 - 10, zs + 9)[k]), 3.6, 7, frame, .45)
        for a, b, c, e, k in holes:
            if k == 'd': m.box(a - 7, -6, c, a, T + 2, e + 2, frame, .45); m.box(b, -6, c, b + 7, T + 2, e + 2, frame, .45); m.box(a - 12, -7, e, b + 12, T + 3, e + 9, frame, .45)
            elif k == 'w': window(m, a, b, 0, -1, c, e, glass, frame, None, th=T)
            else: window(m, a, b, 0, -1, c, e, None, frame, None, th=T); k == 'b' and boards(m, a, b, c, e, 0)
def fourwalls(m, x0, x1, y0, y1, z0, z1, F=(), B=(), Lf=(), R=(), **k):
    """hwall on all four sides of a box; the holes of each side in its own x (seen from outside: left is -)"""
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2; T = k.get('T', 12)
    for o, a, L, H in (((cx, y0), 0, x1 - x0, F), ((cx, y1), 180, x1 - x0, B), ((x0, cy), -90, y1 - y0 - 2 * T, Lf), ((x1, cy), 90, y1 - y0 - 2 * T, R)):
        with m.push(o[0], o[1], 0, a): hwall(m, L, z0, z1, H, **k)
    for x in (x0, x1):
        for y in (y0, y1): m.box(x - (4 if x == x0 else 8), y - (4 if y == y0 else 8), z0, x + (8 if x == x0 else 4), y + (8 if y == y0 else 4), z1, k.get('frame', DP), .45)
def gables(m, x0, x1, y0, y1, z, h, wall=CP, frame=DP, T=12, hole=None):
    """the two triangles under a roof with its ridge along x"""
    for x, o in ((x0, -1), (x1, 1)):
        ym = (y0 + y1) / 2; m.hull([(xx, y, zz) for xx in (x, x - o * T) for y, zz in ((y0, z), (y1, z), (ym, z + h))], wall, 1.); f = x + o * 2
        with Part(m, 'roof'):
          m.beam((f, ym, z), (f, ym, z + h - 8), 4, 8, frame, .45)
          for s in (-1, 1): m.beam((f, ym + s * (y1 - y0) * .27, z), (f, ym + s * 6, z + h * .46), 3.6, 7, frame, .45)
          m.beam((f, y0 + (y1 - y0) * .23, z + h * .45), (f, y1 - (y1 - y0) * .23, z + h * .45), 4, 8, frame, .45)
def roof(m, *a, **k):
    with Part(m, 'roof'): gable_roof(m, *a, **k)
def chimney2(m, x, y, z0, z1, w=20, mat='tr_field'): m.box(x - w, y - w, z0, x + w, y + w, z1, mat, .7); m.box(x - w - 4, y - w - 4, z1 - 10, x + w + 4, y + w + 4, z1, G, .6); m.box(x - w + 5, y - w + 5, z1, x + w - 5, y + w - 5, z1 + 1, IR, .5)
def fireplace(m, x, y, a, w=60, h=62, lit=0, top=130, mat='tr_field'):
    """hearth against a wall: x, y = middle of its back, opens to local -y"""
    with m.push(x, y, 0, a):
        for s in (-1, 1): m.box(min(s * w / 2, s * (w / 2 + 16)), -30, 0, max(s * w / 2, s * (w / 2 + 16)), 0, h, mat, .6)
        m.box(-w / 2 - 20, -34, h, w / 2 + 20, 0, h + 9, 'tr_logs', .45); m.hull([(q * (w / 2 + 14), yy, h + 9) for q in (-1, 1) for yy in (-28, 0)] + [(q * 18, yy, top) for q in (-1, 1) for yy in (-20, 0)], mat, .6); m.box(-w / 2, -4, 0, w / 2, 0, h, IR, .5); m.box(-w / 2 - 14, -46, 0, w / 2 + 14, -30, 3, 'tr_flag', .5)
        if lit:
            m.box(-w * .36, -24, 0, w * .36, -6, 5, 'tr_coals', .4); [m.beam((-w * .32, -20 + i * 6, 8), (w * .32, -14 + i * 3, 9 + i), 6, 6, 'tr_logs', .3, ends='tr_logend', round_=6) for i in range(3)]; glow(m, (0, -44, 34), lit, FIRE, 1.2, 21); glow(m, (0, -20, 26), 120, FIRE, 1.6, 21); m.dlight((0, -50, 40), lit * 1.3, '1 0.52 0.22')
        else: m.box(-w * .34, -24, 0, w * .34, -6, 3, 'tr_basalt', .4)
def harrow_inn():
    """The Last Candle. Front towards -y, door at x 20; taproom 640 x 400, z 0; upper floor z 152; the smithy leans on its west end (x -520 .. -310). Always lit, always warm"""
    m = M('harrow_inn', 1501); m.sky(); m.group(); r = m.r; x0, x1, y0, y1 = -300, 360, -150, 270; Z1, ZF, Z2 = 142, 152, 272
    m.box(x0 - 8, y0 - 8, -120, x1 + 8, y1 + 8, -2, 'tr_field', 1.); m.box(x0 + 2, y0 + 2, -6, x1 - 2, y1 - 2, 0, {'top': FL, 'side': 'tr_field'}, .8, trim=False)
    W = lambda c, k='w', z=40, h=44, w=17: (c - w, c + w, z, z + h, k); cx = (x0 + x1) / 2
    with Lean(m, .012, -.016):
        fourwalls(m, x0, x1, y0, y1, -2, Z1, [(-50, 30, 0, 108, 'd'), W(-250), W(-150), W(110), W(200), W(284)], [W(-230), W(120), W(240)], [W(-40), W(100)], [W(150)], plinth=30)
        # upper floor, 22 further out in front and at both ends, a little askew
        fourwalls(m, x0 - 20, x1 + 20, y0 - 24, y1 + 10, ZF - 10, Z2, [W(q, 'b' if q == 160 else 'w', ZF + 34, 42, 16) for q in (-270, -160, -52, 52, 160, 270)], [W(q, 'w', ZF + 34, 42, 16) for q in (-220, 0, 220)], [W(0, 'w', ZF + 34, 42, 16)], [W(-60, 'w', ZF + 34, 42, 16)], bays=108, brace=.8)
        with Part(m, 'joists'):
         for i in range(13): x = x0 + 10 + i * 53; m.beam((x, y0 - 28, Z1 - 6), (x, y1 + 12, Z1 - 6), 10, 13, 'tr_logs', .45)
        gables(m, x0 - 20, x1 + 20, y0 - 24, y1 + 10, Z2, 236); roof(m, x0 - 20, x1 + 20, y0 - 24, y1 + 10, Z2, 236, 24, 22, SL, 8, DP, DP)
        for x, k in ((-190, 1), (30, 1), (240, 1)):                           # dormers in the roof
          with Part(m, 'roof'):
            z = Z2 + 60; y = y0 - 24 + 34; m.box(x - 26, y, z - 30, x + 26, y + 90, z + 40, CP, .8); m.hull([(x + a, yy, zz) for a, zz in ((-36, z + 34), (36, z + 34), (0, z + 74)) for yy in (y - 12, y + 118)], lambda n: SL if n[2] > .1 else DP, 1.); window(m, x - 14, x + 14, y, -1, z - 2, z + 32, 'tr_window', DP, None, th=4); glow(m, (x, y - 18, z + 14), 110, WARM, 2.2)
        chimney2(m, 330, 90, -100, 590, 24); chimney2(m, -170, 240, 150, 540, 17)
        for q, z in ((-280, 62), (-180, 62), (80, 62), (170, 62), (254, 62)): glow(m, (cx + q, y0 - 24, z), 130, WARM, 1.8)
        for q in (-270, -160, -52, 52, 270): glow(m, (cx + q, y0 - 48, ZF + 56), 115, WARM, 2.)
    # the floor above: planks with the hole of the stair
    HX0, HX1, HY0, HY1 = -290, -234, -50, 122
    for a in np.arange(x0 - 8, x1 + 8, 66.8):
        b = min(a + 66.8, x1 + 8); segs = [(y0 - 14, y1 + 4)] if b <= HX0 or a >= HX1 else [(y0 - 14, HY0), (HY1, y1 + 4)]
        if a < HX0 < b or a < HX1 < b: pass
        for c, d in segs: m.box(max(a, x0 - 8), c, ZF - 10, b, d, ZF, {'top': DP, 'side': DP, 'bot': DP}, .6, trim=False)
    m.box(HX1 - 1, HY0, ZF - 10, a if 0 else -174.2, HY1, ZF, DP, .6, trim=False) if HX1 < -174.2 else None
    n = 12
    for i in range(n): z = ZF * (i + 1) / (n + 1); y = -80 + i * 16.6; m.box(-288, y, z - 4, -236, y + 18.6, z, DP, .5, trim=False); m.box(-288, y, z - 12, -236, y + 2, z - 4, DP, .5)
    m.hull([(x, y, z) for x in (-236, -232) for y, z in ((-80, 0), (-80, 14), (122, ZF - 8), (122, ZF - 22))], DP, .5); m.hull([(x, y, z) for x in (-288, -236) for y, z in ((-80, 4), (-80, 0), (119, ZF - 14), (119, ZF - 30))], DP, .5)
    for i in range(7): y = -54 + i * 29; m.beam((-232, y, ZF), (-232, y, ZF + 34), 3.5, 3.5, DP, .4)
    m.beam((-232, -58, ZF + 34), (-232, 122, ZF + 34), 5, 5, 'tr_logs', .4); m.beam((-234, -78, 44), (-234, 106, ZF + 34), 4, 4, 'tr_logs', .4)
    # ---- taproom: the bar at the back, the great hearth in the east wall
    m.box(-120, 150, 0, 110, 172, 36, 'tr_boards', .5); m.box(-126, 144, 36, 116, 178, 41, 'tr_logs', .45); m.box(92, 172, 0, 110, 206, 36, 'tr_boards', .5); m.box(88, 172, 36, 116, 208, 41, 'tr_logs', .45)
    with Part(m, 'inside'):
     for z in (62, 92): m.box(-124, 244, z - 3, 60, 258, z, 'tr_boards', .45); [m.cyl(-116 + i * 13, 251, z, z + 8 + (i * 7) % 6, 3.4, 4, 7, ('tr_terra', 'tr_plaster', 'tr_mosaic', 'tr_brass', 'tr_clothr')[(i + int(z)) % 5], .3) for i in range(14) if (i * 5 + int(z)) % 7]
    with Part(m, 'inside'): [m.cyl(-100 + i * 26 + (i % 2) * 5, 156, 41, 48, 3.2, 3.6, 7, 'tr_brass', .3) for i in range(6)]
    for i in range(3): m.beam((-90 + i * 36, 226, 16), (-90 + i * 36, 256, 16), 30, 30, 'tr_boards', .4, round_=10, ends='tr_logend')
    m.prop('candle', (70, 160, 49)); m.prop('prop_cauldron', (300, 168, 0)); fireplace(m, 346, 60, 90, 84, 74, 300, Z1 - 14)
    def table(x, y, a, L=92, w=36):
        clipbox(m, *((x - L / 2 + 4, y - w / 2 - 6, 0, x + L / 2 - 4, y + w / 2 + 6, 30) if abs(a) < 45 else (x - w / 2 - 6, y - L / 2 + 4, 0, x + w / 2 + 6, y + L / 2 - 4, 30)))
        with Part(m, 'inside'), m.push(x, y, 0, a):
            m.box(-L / 2, -w / 2, 26, L / 2, w / 2, 30, 'tr_boards', .5); [m.beam((sx * (L / 2 - 10), sy * w * .42, 0), (sx * (L / 2 - 14), sy * w * .2, 26), 5, 5, 'tr_logs', .4) for sx in (-1, 1) for sy in (-1, 1)]
            for s in (-1, 1): m.box(-L / 2 + 4, min(s * (w / 2 + 8), s * (w / 2 + 20)), 13, L / 2 - 4, max(s * (w / 2 + 8), s * (w / 2 + 20)), 16, 'tr_boards', .5); [m.box(sx * (L / 2 - 14) - 3, s * (w / 2 + 14) - 4, 0, sx * (L / 2 - 14) + 3, s * (w / 2 + 14) + 4, 13, 'tr_boards', .4) for sx in (-1, 1)]
            m.prop('candle', (6, 2, 38)); [m.cyl(q, p, 30, 36, 2.8, 3.2, 7, 'tr_terra', .3) for q, p in ((-28, 8), (26, -8), (-12, -9))]; m.cyl(-22, -6, 30, 31.4, 5, 5.6, 9, 'tr_plaster', .3)
    table(-60, -50, 0); table(120, -66, 90, 84); table(224, -30, 12); table(230, 210, 0, 84); table(-90, 76, 0, 78)
    m.box(296, -118, 26, 344, -82, 30, 'tr_boards', .5); [m.box(a, b, 0, a + 4, b + 4, 26, 'tr_boards', .4) for a in (298, 338) for b in (-116, -88)]; [m.cyl(302 + i * 7, -98 + (i * 11) % 13, 30, 37 + (i * 3) % 5, 2.2, 1.4, 6, ('tr_crystal', 'tr_clothr', 'tr_leaf', 'tr_brass', 'tr_clothb', 'tr_plaster')[i], .3) for i in range(6)]; m.prop('chair1', (320, -60, 0), 270)      # the doctor's corner
    for x in (-70, 80, 230): m.beam((x, 20, 0), (x, 20, Z1 - 12), 13, 13, 'tr_logs', .45, round_=8); m.beam((x - 34, 20, Z1 - 14), (x, 20, Z1 - 44), 7, 8, 'tr_logs', .45); m.beam((x + 34, 20, Z1 - 14), (x, 20, Z1 - 44), 7, 8, 'tr_logs', .45)
    m.beam((-224, 20, 0), (-224, 20, Z1 - 12), 11, 11, 'tr_logs', .45, round_=8); m.beam((-228, 20, Z1 - 18), (x1 - 12, 20, Z1 - 18), 12, 13, 'tr_logs', .45)
    for i in range(10): garlic(m, -200 + i * 56, 14, Z1 - 24, 0, False)
    with m.push(0, 0, 0, 180): garlic(m, 20 if 0 else -62, y1 - 14 - 0, 118, 10)
    for x, y in ((-140, -40), (40, -90), (170, 70), (20, 110)): m.beam((x, y, Z1 - 12), (x, y, 112), 1.6, 1.6, IR, .3); m.prop('lanternceil', (x, y, 113)); glow(m, (x, y, 84), 230, WARM, 1.3, 21)
    m.dlight((-60, 0, 90), 360, '1 0.66 0.36'); m.dlight((180, -20, 90), 320, '1 0.62 0.32'); m.box(60, -40, 0, 150, 40, .6, {'top': ('tr_rug', 'fit'), 'side': 'tr_clothr'}); m.prop('barrel', (-150, 236, 0)); m.prop('barrel', (-184, 244, 0)); m.prop('prop_weaponstand', (-200, 180, 0), 0)
    # ---- upstairs: a passage along the front, three rooms with beds
    for x in (-60, 150): m.wall(x - 4, x + 4, -30, y1 - 2, ZF, Z2, CP, (), 1.) if 0 else m.box(x - 4, -30, ZF, x + 4, y1 - 2, Z2, CP, 1.)
    m.wall(-176, x1 + 6, -38, -30, ZF, Z2, CP, [(-134, -94, ZF, ZF + 100), (20, 74, ZF, ZF + 100), (226, 280, ZF, ZF + 100)] if 0 else [(-160, -88, ZF, ZF + 100), (6, 78, ZF, ZF + 100), (216, 288, ZF, ZF + 100)], 1.); m.box(-180, -38, ZF, -172, y1 - 2, Z2, CP, 1.)
    for a, b in ((-160, -88), (6, 78), (216, 288)): m.box(a - 5, -42, ZF, a, -26, ZF + 102, DP, .45); m.box(b, -42, ZF, b + 5, -26, ZF + 102, DP, .45); m.box(a - 8, -43, ZF + 100, b + 8, -25, ZF + 108, DP, .45)
    m.box(-180, y0 - 14, Z2 - 4, x1 + 10, y1 + 4, Z2, DP, .6, trim=False); m.box(x0 - 10, y0 - 14, Z2 - 4, -180, y1 + 4, Z2, DP, .6, trim=False)
    for x, y, a in ((-118, 226, 0), (100, 226, 180), (62 if 0 else 28, 118, 0), (312, 226, 180), (212, 150, 0)): m.prop('bed', (x, y, ZF), a)
    for x, y in ((-118, 100), (60, 170), (250, 100)): glow(m, (x, y, ZF + 80), 190, WARM, 1.3, 21); m.prop('candle', (x + 30, y + 20, ZF + 27)); m.box(x + 18, y + 8, ZF, x + 42, y + 32, ZF + 19, 'tr_boards', .4)
    glow(m, (100, -90, ZF + 80), 200, WARM, 1.2, 21); glow(m, (-200, -100, ZF + 80), 170, WARM, 1.2, 21); m.dlight((20, -40, ZF + 70), 330, '1 0.62 0.32'); m.box(-160, 140, ZF, -130, 176, ZF + 20, 'tr_boards', .4); m.box(-100, -120, ZF, 60, -70, ZF + .6, {'top': ('tr_carpetred', {'at': (-100, -120, 0), 'u': (0, 1, 0), 'su': 50 / 128, 'sv': 50 / 128}), 'side': 'tr_clothr'})
    # ---- the front: step, door, the sign, and in the window beside the door the candle that never goes out
    for i in range(2): m.box(-24 - i * 10, y0 - 34 - i * 16, -120, 84 + i * 10, y0 - 4, -4 - i * 8, FL, .7, trim=False)
    with m.push(-21, y0 + 4, 0, 98): m.box(0, -2, .5, 76, 2, 107, {'side': ('tr_door', 'fit')}, .5)
    m.beam((104, y0, 132), (104, y0 - 62, 132), 5, 5, IR, .4); m.beam((104, y0, 112), (104, y0 - 40, 131), 3.4, 3.4, IR, .4); [m.beam((104, y0 - q, 131), (104, y0 - q, 123), 1.4, 1.4, IR, .3) for q in (18, 52)]; m.box(102.4, y0 - 58, 84, 105.6, y0 - 12, 124, DP, .5)
    for s in (-1, 1): X = 104 + s * 2.6; m.hull([(X + e, y0 - 35 + a, z) for e in (-.8, .8) for a, z in ((-4, 90), (4, 90), (4, 106), (-4, 106))], 'tr_clothc', .3); m.hull([(X + e, y0 - 35 + a, z) for e in (-.8, .8) for a, z in ((-3, 109), (3, 109), (0, 119), (0, 106))], 'tr_gold', .3); m.hull([(X + e, y0 - 35 + a, z) for e in (-.8, .8) for a, z in ((-9, 87), (9, 87), (9, 90), (-9, 90))], 'tr_brass', .3)
    glow(m, (104, y0 - 76, 104), 150); m.prop('candle', (140, y0 + 22, 50)); [m.prop('lanternceil', (x, y0 - 34, 126)) or m.beam((x, y0 - 24, 127), (x, y0 - 40, 127), 3, 3, IR, .3) or glow(m, (x, y0 - 40, 94), 210) for x in (-36, 84)]; m.dlight((24, y0 - 60, 92), 400, '1 0.62 0.32'); garlic(m, 24, y0 - 5, 126, 9)
    # ---- the smithy of Petru
    sx0, sx1 = -520, -322; m.box(sx0, -160, -120, sx1 + 6, 110, 0, {'top': 'tr_flags', 'side': 'tr_field'}, .8, trim=False)
    for x, y in ((sx0 + 8, -152), (sx0 + 8, 100), (-420, -152)): m.beam((x, y, 0), (x, y, 112 if y < 0 else 146), 12, 12, 'tr_logs', .45, round_=8)
    m.beam((sx0 - 8, -152, 112), (sx1, -152, 112), 11, 12, 'tr_logs', .45); m.box(sx0, 100, 0, sx1, 110, 142, DP, .6); m.box(sx0, 0, 0, sx0 + 10, 100, 60, 'tr_field', .7)
    m.hull([(x, y, z + o) for x in (sx0 - 18, sx1 + 2) for y, z in ((-184, 106), (116, 156)) for o in (0, 7)], lambda n: SL if n[2] > .3 else DP, 1.); [m.beam((x, -180, 102), (x, 112, 151), 6, 8, DP, .5) for x in (-510, -460, -410, -360)]
    with m.push(-420, 98, 0, 0):                                              # forge
        m.box(-40, -52, 0, 40, 0, 30, 'tr_field', .6); m.box(-32, -46, 30, 32, -6, 34, 'tr_coals', .5); [m.box(a, -52, 30, b, 0, 38, 'tr_field', .5) for a, b in ((-40, -32), (32, 40))]; m.box(-32, -52, 30, 32, -46, 38, 'tr_field', .5); m.hull([(q * 42, y, 84) for q in (-1, 1) for y in (-50, 0)] + [(q * 14, y, 150) for q in (-1, 1) for y in (-28, 0)], 'tr_field', .6); m.box(-42, -50, 78, 42, 0, 84, 'tr_field', .6); [m.box(min(s * 34, s * 42), -50, 38, max(s * 34, s * 42), -40, 78, 'tr_field', .5) for s in (-1, 1)]; m.box(-15, -28, 150, 15, 2, 216, 'tr_field', .6)
        glow(m, (0, -66, 54), 280, FIRE, 1.2); m.dlight((0, -70, 56), 340, '1 0.50 0.20')
    m.prop('prop_anvil', (-440, -40, 0), 30); clipbox(m, -452, -52, 0, -428, -28, 27); m.prop('prop_grindstone', (-352, -90, 0), 10); m.tube(-490, 40, 0, 24, 14, 11, 10, DP, .4); m.cyl(-490, 40, 2, 20, 11, 11, 10, 'tr_icelake', .5); m.box(-372, 30, 28, -332, 94, 33, 'tr_boards', .5); [m.box(a, b, 0, a + 5, b + 5, 28, 'tr_boards', .4) for a in (-370, -338) for b in (32, 88)]
    for i in range(6): m.beam((-505 + i * 12 if 0 else -400 + i * 11, 98, 110), (-400 + i * 11, 98, 84 - (i * 5) % 9), 2, 2, (IR, 'tr_logs')[i % 2], .3); m.box(-404 + i * 11, 95, 76 - (i * 5) % 9, -396 + i * 11, 99, 85 - (i * 5) % 9, IR, .3)
    m.box(sx0, -182, -120, sx1, -158, -11, FL, .8, trim=False)
    # wall of the yard with its gate posts, wood, a trough
    for a, b in ((-300, -190), (190, 330)): ragged(m, a, b, -330, -312, -60, [(a, 34), (b, 44)], 'tr_field', .8, 37, 5)
    for x in (-180, 180): m.box(x - 15, -336, -60, x + 15, -306, 58, G, .8); m.hull([(x + i * 18, -321 + j * 18, 58) for i in (-1, 1) for j in (-1, 1)] + [(x, -321, 78)], G, .7)
    ironlamp(m, 160 if 0 else 206, -300, -4, 120, 90, 320, 220); m.box(-300, -196, -20, -190, -170, 22, 'tr_boards', .5); m.box(-296, -192, 16, -194, -174, 20, 'tr_icelake', .5)
    for j in range(4):
        for i in range(6 - j): m.beam((372, -100 + i * 15 + j * 7.5, 4 + j * 12.6), (420, -100 + i * 15 + j * 7.5, 4 + j * 12.6), 14, 14, 'tr_logs', .4, ends='tr_logend', round_=7)
    m.dlight((-250, -230, 80), 300, '1 0.60 0.30'); return m
def house(m, w, d, h, rh, F=(), B=(), Lf=(), R=(), lean=(0, 0), found=70, holes=(), base='tr_field', floor=DP, ridge=SL, plinth=26, bays=84, wall=CP, frame=DP, gab=True, over=22, rf=True):
    """a crooked cottage, middle at 0,0, front -y, floor z 0; holes in the slates = (side, x0, x1, t0, t1)"""
    X, Y = w / 2, d / 2; m.box(-X - 7, -Y - 7, -found, X + 7, Y + 7, -2, base, 1.); m.box(-X + 2, -Y + 2, -6, X - 2, Y - 2, 0, floor, .6, trim=False)
    with Lean(m, *lean):
        fourwalls(m, -X, X, -Y, Y, -2, h, F, B, Lf, R, plinth=plinth, bays=bays, wall=wall, frame=frame, base=base)
        gab and gables(m, -X, X, -Y, Y, h, rh, wall, frame); rf and roof(m, -X, X, -Y, Y, h, rh, over, 18, ridge, 7, DP, frame, holes)
        n = max(2, round(w / 100))
        for i in range(1, n): x = -X + w * i / n; m.beam((x, -Y + 4, h - 5), (x, Y - 4, h - 5), 9, 10, frame, .45)
    for i in range(2): pass
def hole(c, k='w', z=38, h=40, w=17): return (c - w, c + w, z, z + h, k)
def dooropen(m, x, y, w=74, h=104, ang=100, tex='tr_door'):
    with m.push(x, y, 0, ang): m.box(0, -1.7, .5, w - 2, 1.7, h - 1, {'side': (tex, 'fit')}, .5)
def steps2(m, x, y, w, z0, n=2, mat=FL):
    for i in range(n): m.box(x - w / 2 - i * 8, y - (i + 1) * 17, z0, x + w / 2 + i * 8, y, -5 - i * 9, mat, .7, trim=False)
def harrow_house_a():
    """the huntsman's cottage, 300 x 230, door at x 40 in front. Twelve little hooks by the door, eleven little coats"""
    m = M('harrow_house_a', 1511); m.sky(); m.group(); r = m.r
    house(m, 300, 230, 118, 150, [(3, 77, 0, 104, 'd'), hole(-90, 'b'), hole(116, 'o')], [hole(-60), hole(70, 'b')], [hole(0, 'w')], [hole(20, 'b')], (.035, .015), holes=((-1, 20, 110, .35, .8), (1, -110, -40, .5, 1)))
    with Lean(m, .035, .015): chimney2(m, -120, 60, -60, 330, 20)
    dooropen(m, 5, -103, 72, 104, 78); steps2(m, 40, -120, 88, -70); fireplace(m, -96, 101, 0, 56, 58, 0, 116)
    with Part(m, 'inside'):
        m.box(20, 99, 84, 146, 102, 90, DP, .4)
        for i in range(12):
            x = 26 + i * 10; m.beam((x, 99, 86), (x, 94, 88), 1.4, 1.4, IR, .3); i != 8 and m.hull([(x + a, 97 + b, z) for a, b, z in ((-3, -2, 86), (3, -2, 86), (-4.6, -4, 60 - (i * 7) % 9), (4.6, -4, 60 - (i * 7) % 9), (-4.6, 1, 60 - (i * 7) % 9), (4.6, 1, 60 - (i * 7) % 9))], ('tr_clothr', 'tr_clothb', 'tr_clothc', 'tr_deadplank')[i % 4], .3)
        for x, y in ((110, 40), (110, -8), (110, -56)): m.box(x - 30, y - 15, 0, x + 32, y + 15, 12, 'tr_boards', .5); m.box(x - 28, y - 13, 12, x + 30, y + 13, 17, 'tr_clothc', .5); m.box(x + 28, y - 15, 0, x + 32, y + 15, 24, 'tr_boards', .5)
        for s in (-1, 1): m.beam((-146, s * 7, 84), (-126, s * 34, 104), 3, 3, 'tr_clothc', .3); m.beam((-130, s * 28, 100), (-120, s * 24, 118), 2.4, 2.4, 'tr_clothc', .3); m.beam((-126, s * 34, 104), (-124, s * 46, 120), 2.4, 2.4, 'tr_clothc', .3)
        m.box(-149, -10, 78, -144, 10, 92, 'tr_boards', .4)
    m.prop('table1', (-40, 0, 0), 10); m.prop('chair1', (-78, 4, 0), 80); m.prop('chair1', (-40, -44, 0), 200); m.prop('candle', (-40, 0, 26)); glow(m, (-40, -6, 56), 170); m.dlight((-36, -8, 60), 260, '1 0.60 0.30'); heap(m, 60, 20, 0, 40, 5, 8, 16, SL); m.beam((30, -40, 4), (120, 60, 70), 9, 9, DP, .5)
    m.prop('barrel', (-134, -92, 0)); briar(m, -152, 40, 0, 150, 130, -90, 4); return m
def harrow_house_b():
    """tall and narrow, 230 x 210, two floors, the upper one 20 further out. Everything is nailed up; upstairs four chairs stand round a candle that has burnt down"""
    m = M('harrow_house_b', 1512); m.sky(); m.group(); X, Y, H1, ZF, H2 = 115, 105, 116, 126, 236
    m.box(-X - 7, -Y - 7, -70, X + 7, Y + 7, -2, 'tr_field', 1.); m.box(-X + 2, -Y + 2, -6, X - 2, Y - 2, 0, DP, .6, trim=False)
    with Lean(m, -.045, .02):
        fourwalls(m, -X, X, -Y, Y, -2, H1, [(-86, -12, 0, 102, 'd'), hole(56, 'b')], [hole(-40, 'b'), hole(50, 'b')], [hole(10, 'b')], [hole(-20, 'b')], plinth=26)
        fourwalls(m, -X - 18, X + 18, -Y - 20, Y + 12, ZF - 10, H2, [hole(-70, 'b', ZF + 34), hole(0, 'w', ZF + 34), hole(70, 'b', ZF + 34)], [hole(0, 'b', ZF + 34)], [hole(0, 'b', ZF + 34)], [hole(30, 'o', ZF + 34)], brace=.9)
        with Part(m, 'joists'): [m.beam((x, -Y - 24, H1 - 5), (x, Y + 16, H1 - 5), 10, 12, 'tr_logs', .45) for x in np.linspace(-X + 8, X - 8, 6)]
        gables(m, -X - 18, X + 18, -Y - 20, Y + 12, H2, 170); roof(m, -X - 18, X + 18, -Y - 20, Y + 12, H2, 170, 20, 18, SL, 7, DP, DP, ((-1, -60, 20, .45, .9),)); chimney2(m, -10, 132, -60, 470, 17)
    # stair along the right wall, floor with its hole
    for i in range(10): z = ZF * (i + 1) / 11; y = -58 + i * 13.6; m.box(52, y, z - 4, 102, y + (15.6 if i < 9 else 13), z, DP, .5, trim=False); m.box(52, y, z - 12, 102, y + 2, z - 4, DP, .5)
    m.hull([(x, y, z) for x in (49, 52) for y, z in ((-58, 0), (-58, 13), (80, ZF - 8), (80, ZF - 20))], DP, .5)
    for a, b, c, d in ((-X - 10, 48, -Y - 12, Y + 6), (48, X + 10, -Y - 12, -36), (48, X + 10, 90, Y + 6)): m.box(a, c, ZF - 10, b, d, ZF, DP, .6, trim=False)
    [m.beam((49, y, ZF), (49, y, ZF + 32), 3.4, 3.4, DP, .4) for y in (-34, 4, 42, 78)]; m.beam((49, -36, ZF + 32), (49, 80, ZF + 32), 4.4, 4.4, 'tr_logs', .4); m.box(-X - 12, -Y - 14, H2 - 4, X + 12, Y + 6, H2, DP, .6, trim=False)
    with Loose(m): m.beam((-96, -Y - 3, 20), (-64, -Y - 8, 74), 2.4, 9, DP, .5)
    dooropen(m, -85, -Y + 12, 72, 102, 97); steps2(m, -49, -Y - 7, 90, -70)
    for a in (20, 110, 200, 290): t = math.radians(a); m.prop('chair1', (-46 + 42 * math.cos(t), -4 + 42 * math.sin(t), ZF), a + 180)
    candles(m, -46, -4, ZF, 3, 5, 0, 1); model(m, 'dusk_skel_chair', (-46 + 42 * math.cos(math.radians(200)), -4 + 42 * math.sin(math.radians(200)), ZF), 20); glow(m, (-46, -4, ZF + 40), 170); m.dlight((-46, -4, ZF + 44), 250, '1 0.60 0.30'); m.prop('bed', (-60, 78, ZF), 0)
    m.prop('table1', (-20, 40, 0), 40); m.prop('prop_crate', (-84, 70, 0), 90); m.box(-100, 60 - 30, 0, -88, 60, 0 + 60, DP, .5); glow(m, (-20, 10, 70), 90, MOON); heap(m, -20, -60, 0, 30, 4, 7, 13, SL); return m
def harrow_house_c():
    """burnt out, 320 x 250. Its people set it on fire themselves: from outside, with the door nailed shut. What was inside has left through the back wall"""
    m = M('harrow_house_c', 1513); m.sky(); m.group(); r = m.r; X, Y = 160, 125; BK = 'tr_basalt'
    m.box(-X - 7, -Y - 7, -70, X + 7, Y + 7, -2, 'tr_field', 1.); m.box(-X + 2, -Y + 2, -6, X - 2, Y - 2, 0, 'tr_scree', 1., trim=False)
    for x0, x1, H in ((-X, -24, [(-160, 120), (-110, 96), (-60, 108), (-24, 116)]), (56, X, [(56, 116), (90, 70), (130, 40), (160, 62)])): ragged(m, x0, x1, -Y, -Y + 14, -2, H, 'tr_field', .8, 30, 10, [(-110, -74, 40, 84)])
    m.box(-24, -Y + 2, 0, 56, -Y + 8, 100, {'side': ('tr_door', 'fit')}, .6); [m.box(a, -Y - 4, 0, a + 9, -Y + 16, 112, BK, .5) for a in (-32, 56)]; m.box(-40, -Y - 5, 108, 72, -Y + 16, 118, BK, .5); boards(m, -24, 56, 20, 96, -Y - 2, 4)
    ragged(m, -X, -36, Y - 14, Y, -2, [(-160, 130), (-80, 90), (-36, 24)], 'tr_field', .8, 30, 12); ragged(m, 60, X, Y - 14, Y, -2, [(60, 14), (110, 60), (160, 84)], 'tr_field', .8, 30, 12)
    for s, H in ((-1, [(-111, 126), (-40, 150), (20, 170), (111, 128)]), (1, [(-111, 64), (0, 40), (111, 82)])):
        with m.push(s * X, 0, 0, 90): ragged(m, -111, 111, *sorted((0, s * 14)), -2, H, 'tr_field', .8, 32, 12)
    heap(m, 14, 160, -4, 60, 9, 12, 30, 'tr_field'); chimney2(m, -120, 0, -60, 300, 24); fireplace(m, -146, 0, -90, 50, 56, 0, 120)
    for a, b in (((-150, -110, 118), (-40, 20, 240)), ((-150, 110, 124), (-46, 30, 236)), ((-60, -118, 104), (10, 0, 30)), ((40, 100, 30), (120, -60, 90)), ((150, 60, 70), (60, -30, 6)), ((-90, -112, 4), (60, 20, 14))): m.beam(a, b, 10, 11, BK, .5)
    with Part(m, 'burnt'):
        for i in range(12): x, y = r.uniform(-130, 130), r.uniform(-95, 95); t = r.uniform(0, 6.28); m.beam((x, y, 2), (x + 44 * math.cos(t), y + 44 * math.sin(t), r.uniform(2, 12)), 8, 3, BK, .4)
    m.box(-30, 30, 0, 50, 34, 26, BK, .5); m.box(-30, 62, 0, 50, 66, 26, BK, .5); m.box(-30, 34, 0, -26, 62, 26, BK, .5); m.box(46, 34, 0, 50, 62, 26, BK, .5)      # a box as long as a man, open, empty
    with Tilt(m, (70, 58, 2), 20, 0, 12): m.box(-42, -18, 0, 42, 18, 4, BK, .5)
    model(m, 'dusk_skel_lie', (30, -80, 1), 170); m.prop('lantern', (-60, -140, -6)); glow(m, (30, 40, 40), 90, '1 0.36 0.14', 1.6); m.box(-46, -40, 0, -14, -14, 3, 'tr_coals', .5); return m
def harrow_house_d():
    """the joiner's, 380 x 230, a wide door in front. He made coffins to the last; the finest one carries his own name. Someone keeps a lamp here"""
    m = M('harrow_house_d', 1514); m.sky(); m.group(); r = m.r
    house(m, 380, 230, 124, 160, [(-52, 44, 0, 110, 'd'), hole(-124, 'w'), hole(110, 'b'), hole(150, 'w')], [hole(-120, 'b'), hole(0, 'w'), hole(110, 'o')], [hole(-20, 'w')], [hole(30, 'b')], (-.025, -.02), holes=((1, 40, 130, .3, .75),))
    dooropen(m, -50, -103, 47, 110, 112, 'tr_studded'); dooropen(m, 42, -103, 47, 110, 70 - 180 + 180, 'tr_studded') if 0 else None; steps2(m, -4, -120, 110, -70, 2)
    def cof(x, y, z, a, l=88, w=30, h=20, lid=True, t='tr_boards'):
        with m.push(x, y, z, a):
            P = [(-l / 2, -w * .28), (-l / 2, w * .28), (-l * .22, w / 2), (l / 2, w * .30), (l / 2, -w * .30), (-l * .22, -w / 2)]; m.hull([(p, q, zz) for p, q in P for zz in (0, h)], t, .5); lid and m.hull([(p * 1.03, q * 1.06, zz) for p, q in P for zz in (h, h + 3)] + [(p * .9, q * .6, h + 6) for p, q in P], t, .5)
    for x in (30, 78): m.box(x - 4, -20, 0, x + 4, 34, 26, DP, .5)
    cof(54, 8, 26, 0, 92, 34, 20, True, 'tr_gothpanel'); m.box(26, -11, 34, 46, -8, 42, 'tr_brass', .4)
    for i in range(3): cof(-130, 60, i * 25, 90 + (i - 1) * 4)
    cof(-130, -30, 0, 88); cof(150, 60, 0, 90, 60, 24, 16)
    for i, y in enumerate((-60, -26)):
        with Tilt(m, (176, y + 0, 4), 180, -78, 0): m.hull([(p + 44, q, zz) for p, q in ((-44, -8), (-44, 8), (-19, 15), (44, 9), (44, -9), (-19, -15)) for zz in (0, 4)], 'tr_boards', .5)
    m.box(-60, 84, 30, 60, 102, 35, 'tr_boards', .5); [m.box(a, 86, 0, a + 6, 100, 30, 'tr_boards', .4) for a in (-56, 50)]
    with Part(m, 'inside'):
        for i in range(8): x = -50 + i * 14; m.beam((x, 101, 92), (x, 101, 66 + (i * 5) % 9), 2, 2, 'tr_boards', .3); m.box(x - 4, 99, 60 + (i * 5) % 9, x + 4, 102, 68 + (i * 5) % 9, IR, .3)
        m.box(-56, 99, 92, 56, 102, 97, 'tr_boards', .4); m.box(-30, 88, 35, -4, 96, 39, IR, .4); m.beam((10, 92, 38), (40, 90, 38), 5, 5, 'tr_boards', .4)
        for i in range(9): x, y = r.uniform(-40, 110), r.uniform(-50, 70); m.hull([(x + a, y + b, z) for a, b, z in ((-7, -4, .2), (7, -3, .2), (5, 5, .2), (-4, 5, .2), (0, 0, 3))], 'tr_clothc', .3)
    m.prop('lanternceil', (10, -20, 118)); glow(m, (10, -20, 86), 260, WARM, 1.2, 21); m.dlight((10, -20, 90), 340, '1 0.60 0.30'); m.prop('candle', (-10, 92, 43)); m.prop('lumberbundle', (-100, -84, 0), 0); m.prop('barrel', (172, 98 - 6, 0)); glow(m, (-126, -140, 60), 110); glow(m, (148, -140, 60), 110); return m
def harrow_church():
    """the church on its knoll: floor z 0 on a stone base, the ground around it at z -120. Nave x -130..130, y -230..230, tower in front of it (y -390..-230) with a cracked bell,
    steps up in front to y -590; in the floor before the altar a stair goes down to the crypt (z -118)"""
    m = M('harrow_church', 1521); m.sky(); m.group(); r = m.r; T = 18; W = lambda *a: wbox(m, *a, GB, 1.25)
    # base, hollow where the crypt is (x -80..80, y 0..220)
    for a in ((-150, -250, -200, 150, 0, -6), (-150, 0, -200, -84, 250, -6), (84, 0, -200, 150, 250, -6), (-84, 216, -200, 84, 250, -6), (-84, 0, -200, 84, 216, -118), (-90, -400, -200, 90, -250, -6)): W(*a)
    sx0, sx1, sy0, sy1 = -34, 34, -14, 118                                      # the stair's hole
    for a in ((-112, -212, 112, sy0), (-112, sy0, sx0, 212), (sx1, sy0, 112, 212), (sx0, sy1, sx1, 212), (-60, -372, 60, -212)): m.box(a[0], a[1], -14, a[2], a[3], 0, FL, .8, trim=False)
    for i in range(10): z = -11.8 * (i + 1); y = sy0 + 13 * i; m.box(sx0, y, max(z - 40, -118), sx1, sy1 + 12 if 0 else y + 13.5, z, FL, .7, trim=False)
    [m.box(min(s * 34, s * 44), sy0, -118, max(s * 34, s * 44), sy1, -14, G, .8, trim=False) for s in (-1, 1)]; [m.beam((s * 38, y, 0), (s * 38, y, 34), 4, 4, IR, .4) for s in (-1, 1) for y in (sy0 + 4, 34, 72, sy1)]; [m.beam((s * 38, sy0, 34), (s * 38, sy1, 34), 4, 4, IR, .4) for s in (-1, 1)]
    # crypt
    for x, y, a in ((-62, 190, 0), (62, 190, 0)): m.box(x - 18, y - 40, -118, x + 18, y + 22, -98, G, .7); m.bev(x - 20, y - 42, -98, x + 20, y + 24, -90, G, 2, .6)
    m.box(-22, 176, -118, 22, 214, -86, 'tr_ossuary', .5); candles(m, 0, 194, -86, 6, 16, 0, 2); glow(m, (0, 160, -60), 200); m.dlight((0, 150, -64), 280, '1 0.60 0.30'); model(m, 'dusk_skel_sit', (-66, 128, -118), 0) if 0 else bone(m, 58, 128, -118)
    # nave: walls with lancets, buttresses; the north-east corner has come down with half of the roof
    win = lambda c: (c - 20, c + 20, 60, 150)
    for s in (-1, 1):
        with m.push(s * 130, 0, 0, 90 * s):                                   # looking outwards: local x = s * y
            C = (-150, -50, 50, 150); hs = [win(c) for c in C]
            if s < 0: m.wall(-230, 230, 0, T, -2, 232, GB, hs, 1.25)
            else: ragged(m, -230, 230, 0, T, -2, [(-230, 232), (20, 232), (70, 196), (120, 120), (170, 70), (230, 96)], GB, 1.25, 42, 14, hs)
            for i, c in enumerate(C):
                if s > 0 and i > 1: continue
                parch(m, c - 20, c + 20, 0, T, 118, 32, 7, G, 2, None, G, .6); [m.hull([(x, y, z) for x, z in ((q * 20 + c, 150), (q * 20 + c, 118), (c, 150)) for y in (3, T - 3)], G, .8) for q in (-1, 1)]; m.box(c - 20, 8, 60, c + 20, 10, 150, {'side': (('tr_gothwin', 'tr_gothwin', 'tr_lattice', 'tr_gothwin')[i], 'fit')}, .5)
            for c in (-218, -100, 0, 100, 218):
                if s > 0 and c > 60: continue
                m.hull([(c + q * 13, y, z) for q in (-1, 1) for y, z in ((0, -200), (-34, -200), (-34, 110), (-14, 150), (-14, 190), (0, 210))], G, 1.)
    W(-130, 230 - T, -2, 40, 230, 232); ragged(m, 40, 130, 230 - T, 230, -2, [(40, 220), (90, 130), (130, 90)], GB, 1.25, 30, 10); m.hull([(x, y, z) for y in (230 - T, 230) for x, z in ((-130, 232), (40, 232), (40, 330), (0, 372))], GB, 1.25)
    with m.push(-30, 230 - T, 0, 0): rose(m, 0, 150, 48, 0, 5, 12)
    for s in (-1, 1): W(min(s * 60, s * 130), -230, -2, max(s * 60, s * 130), -230 + T, 232)
    m.hull([(x, y, z) for y in (-230, -230 + T) for x, z in ((-130, 232), (130, 232), (0, 380))], GB, 1.25)
    gable_roof(m, -230, 230, -130, 130, 0, 1) if 0 else None
    with Part(m, 'roof'), m.push(0, 0, 0, 90):                                 # ridge along y
        k = 148 / 130; LL = math.hypot(152, 152 * k)
        for s in (-1, 1):
            for i in range(8):
                for j in (0, 1, 2):
                    if s < 0 and (i > 4 or (i == 4 and j > 0) or (i, j) == (2, 1)) or s > 0 and (i, j) in ((6, 2), (7, 2), (7, 1), (3, 0)): continue
                    p = lambda t, o: (s * (152 * (1 - t)), 232 - 22 * k + (148 + 22 * k) * t + o); m.hull([(x, *p(t, o)) for x in (-236 + 59 * i, -177 + 59 * i) for t in (j / 3, (j + 1) / 3) for o in (0, 9)], lambda n: (SL, {'at': (0, *p(0, 9)), 'su': 1., 'sv': LL / (12.8 * round(LL / 12.8)), 'phase': 4.9}) if n[2] > .1 else DP, 1.)
            for i in range(9): x = -230 + 57.5 * i; (s > 0 or i < 7) and m.beam((x, s * 134, 226), (x, 0, 372), 8, 10, DP, .5)
        for i in range(0, 9, 2): x = -230 + 57.5 * i; m.beam((x, -126, 236), (x, 126 if i < 6 else -20, 236 if i < 6 else 190), 10, 12, DP, .5)
        m.beam((-236, 0, 384), (150, 0, 384), 12, 10, SL, .6)
    # tower: porch below, the bell above, a broken helm
    for s in (-1, 1): W(min(s * 60, s * 82), -392, -2, max(s * 60, s * 82), -230, 420)
    with m.push(0, 0, 0, 0): wbox(m, -60, -392, 150, 60, -370, 420, GB, 1.25); W(-60, -252, 150, 60, -230, 420)
    parch(m, -38, 38, -396, -370, 78, 52, 12, G, 4, 152, GB, .9, 1.25); [W(min(s * 38, s * 62), -392, -2, max(s * 38, s * 62), -370, 78) for s in (-1, 1)]; [W(min(s * 50, s * 62), -392, 78, max(s * 50, s * 62), -370, 152) for s in (-1, 1)]; [m.box(min(s * 38, s * 60), -252, -2, max(s * 38, s * 60), -230, 152, GB, 1.25, trim=False) for s in (-1, 1)]; m.box(-60, -372, 146, 60, -250, 156, DP, .6)
    m.box(-90, -400, 408, 90, -222, 424, G, .8, trim=False)
    for sx in (-1, 1):
        for y0, y1 in ((-394, -362), (-260, -228)):
            if (sx, y0) != (1, -260): m.box(min(sx * 84, sx * 54), y0, 424, max(sx * 84, sx * 54), y1, 524, G, 1.)
            else: ragged(m, 54, 84, y0, y1, 424, [(54, 480), (84, 452)], G, 1., 30, 6)
    m.box(-86, -396, 520, 86, -358, 536, G, .8, trim=False); m.box(-86, -358, 520, -48, -226, 536, G, .8, trim=False); m.hull([(-92, -402, 536), (92, -402, 536), (-92, -300, 536), (60, -340, 536), (-20, -330, 700), (-34, -320, 690)], lambda n: SL if n[2] > .1 else DP, 1.); m.beam((-20, -330, 690), (4, -346, 770), 4, 4, IR, .4); m.beam((-14, -346, 742), (14, -332, 746), 4, 4, IR, .4)
    m.beam((-86, -310, 516), (60, -310, 510), 11, 12, DP, .5)
    with Part(m, 'bell'): m.cyl(-6, -310, 448, 456, 32, 29, 12, 'tr_brass', .5); m.cyl(-6, -310, 456, 484, 29, 20, 12, 'tr_brass', .5); m.cyl(-6, -310, 484, 498, 20, 9, 12, 'tr_brass', .5); m.beam((-6, -310, 496), (-6, -310, 508), 6, 6, IR, .4); m.beam((-6 + 25, -330, 448), (-6 + 16, -326, 480), 3, 2.4, IR, .3); m.beam((-6 + 16, -326, 480), (-6 + 19, -322, 494), 2.4, 2, IR, .3)
    slit(m, 0, 230, 46, -392); cloth(m, -24, 24, -393, 330, 290) if 0 else None
    with m.push(0, -396, 0, 0): garlic(m, 0, 0, 150, 12); garlic(m, -56, 0, 100, 0, False); garlic(m, 56, 0, 100, 0, False)
    # steps up to the door
    for i in range(10): m.box(-70 - i * 5, -400 - (i + 1) * 19, -200, 70 + i * 5, -392, -12 * (i + 1) + 6, FL, .8, trim=False)
    # inside: pews, pulpit, altar with candles somebody still lights
    for y in (-180, -136, -92, -48):
        for s in (-1, 1):
            if (y, s) in ((-92, 1),): m.beam((40, y, 4), (100, y + 20, 14), 20, 4, 'tr_boards', .4); continue
            m.box(min(s * 34, s * 104), y - 8, 14, max(s * 34, s * 104), y + 8, 18, 'tr_boards', .5); m.box(min(s * 34, s * 104), y - 10, 14, max(s * 34, s * 104), y - 7, 36, 'tr_boards', .5); [m.box(s * q - 3, y - 10, 0, s * q + 3, y + 8, 14, 'tr_boards', .4) for q in (38, 100)]
    m.box(-100, 150, 0, 100, 212, 8, FL, .8, trim=False); m.box(-44, 178, 8, 44, 204, 44, G, .8); m.box(-50, 174, 44, 50, 208, 50, G, .6); m.box(-24, 173, 26, 24, 208.6, 50.6, 'tr_clothr', .6); candles(m, -34, 190, 50, 4, 8, 0, 1); candles(m, 34, 190, 50, 4, 8, 0, 2); m.beam((0, 196, 50), (0, 196, 96), 5, 5, 'tr_brass', .4); m.beam((-15, 196, 80), (15, 196, 80), 5, 5, 'tr_brass', .4)
    glow(m, (0, 160, 90), 240); m.dlight((0, 150, 88), 340, '1 0.60 0.30'); glow(m, (-20, -60, 150), 120, MOON, 1.); heap(m, 96, 176, 0, 50, 9, 16, 40, GB); heap(m, 170, 190, -120, 50, 7, 20, 50, GB); m.beam((60, 60, 6), (112, 160, 130), 10, 11, DP, .5)
    m.prop('lanternceil', (0, -310, 146)); glow(m, (0, -330, 110), 200); m.dlight((0, -404, 80), 300, '1 0.58 0.28')
    # one grave is looked after: Ilinca's. Clean stone, a candle, room for two ribbons on its iron hoop
    gx, gy = -236, -150; m.box(gx - 26, gy - 42, -150, gx + 26, gy + 34, -113, {'top': 'tr_sod', 'side': G}, .8); m.bev(gx - 21, gy + 34, -150, gx + 21, gy + 45, -62, G, 4, .5); m.tube(gx, gy + 30, -80, -78, 9, 7.6, 10, IR, .3); m.prop('candle', (gx - 10, gy + 22, -106)); m.prop('lantern', (gx + 34, gy + 8, -116)); glow(m, (gx, gy - 6, -78), 190); m.dlight((gx, gy - 4, -78), 260, '1 0.60 0.30'); m.rock((gx + 14, gy + 24, -111), 4, 'tr_clothr', .3, 9, (1.4, 1, .5), .1)
    return m
def harrow_square():
    """the market square, 400 across: well, market cross with wreaths of garlic, notice board, empty stocks. z 0 = the ground"""
    m = M('harrow_square', 1531); m.sky(); m.group(); r = m.r; m.cyl(0, 0, -50, 2, 206, 200, 20, {'top': 'tr_cobble', 'side': 'tr_field'}, 1.)
    for i, (q, z) in enumerate(((58, 10), (44, 20), (31, 30))): m.cyl(0, 0, 0, z, q, q, 8, FL, .7)
    m.cyl(0, 0, 30, 52, 13, 11, 8, G, .5); m.cyl(0, 0, 52, 176, 8, 6.4, 8, G, .5); m.box(-26, -5, 176, 26, 5, 186, G, .5); m.box(-5, -5, 170, 5, 5, 214, G, .5); [m.hull([(x + i * 7, j * 7, 186 if x else 214) for i in (-1, 1) for j in (-1, 1)] + [(x, 0, 196 if x else 226)], G, .4) for x in (-24, 0, 24)]
    for s in (0, 180):
        with m.push(0, 0, 0, s): garlic(m, 0, -7.5, 128, 13); garlic(m, -20, -5, 174, 0, False); garlic(m, 20, -5, 174, 0, False)
    candles(m, 0, -36, 20, 6, 14, 0, 2); candles(m, 24, 30, 20, 4, 9, 0, 1); glow(m, (0, -56, 60), 210); m.dlight((0, -50, 66), 320, '1 0.60 0.30')
    # well
    with m.push(-118, 70, 0, 20):
        m.tube(0, 0, 0, 34, 42, 30, 12, 'tr_field', .7); m.tube(0, 0, 34, 40, 45, 28, 12, FL, .6); m.cyl(0, 0, 1, 4, 30, 30, 12, IR, .5); [m.beam((s * 38, 0, 36), (s * 38, 0, 118), 8, 8, 'tr_logs', .4) for s in (-1, 1)]; m.beam((-46, 0, 92), (46, 0, 92), 9, 9, 'tr_logs', .4, round_=8); m.beam((46, 0, 92), (52, 0, 76), 3, 3, IR, .3)
        gable_roof(m, -40, 40, -26, 26, 112, 34, 10, 8, SL, 4, DP, DP); m.beam((4, 0, 88), (4, 0, 56), 1.6, 1.6, 'tr_logs', .3); m.cyl(4, 0, 42, 57, 6, 8, 8, DP, .3)
        m.box(-30, -47, 40, 30, 47, 43, DP, .5); [m.box(-27, y, 43, 27, y + 7, 46, DP, .5) for y in (-32, 25)]; garlic(m, 0, -47, 36, 0, False)      # they have put a lid on it, with stones
        m.rock((12, 10, 50), 9, RK, .6, 11); m.rock((-12, -8, 49), 8, RK, .6, 11)
    # notice board
    with m.push(116, 96, 0, -35):
        [m.beam((x, 0, -20), (x, 0, 92), 7, 7, 'tr_logs', .4) for x in (-42, 42)]; m.box(-46, -3, 34, 46, 3, 84, DP, .5); m.hull([(x, y, z) for x in (-54, 54) for y, z in ((-14, 86), (14, 86), (0, 100), (0, 95))], lambda n: SL if n[2] > .2 else DP, .6)
        for x, z, w, h, t in ((-30, 50, 18, 24, 'tr_clothc'), (-6, 46, 20, 28, 'tr_plaster'), (20, 54, 16, 20, 'tr_clothc'), (22, 40, 14, 11, 'tr_plaster'), (-32, 38, 12, 9, 'tr_plaster')):
            with Loose(m), Tilt(m, (x, -3.6, z), 0, 0, 0): m.hull([(a, b, c + a * .06) for a in (-w / 2, w / 2) for b in (-.5, .2) for c in (0, h)], t, .3)
        m.prop('lanternceil', (0, -10, 86)); glow(m, (0, -30, 62), 170)
    # stocks
    with m.push(98, -106, 0, 28):
        m.box(-52, -30, 0, 52, 30, 12, DP, .5); [m.beam((x, 0, 12), (x, 0, 66), 9, 9, 'tr_logs', .4) for x in (-40, 40)]; m.box(-38, -3.5, 34, 38, 3.5, 47, DP, .5); m.box(-38, -3.5, 47.6, 38, 3.5, 60, DP, .5)
        for s in (-1, 1): [m.cyl(0, 0, 0, 0, 0, 0, 3, IR) for _ in ()]; [m.hull([(x + q * math.cos(t), s * 3.7 + e, 47.4 + q * math.sin(t)) for t in np.arange(10) * .628 for e in (0, s * .4)], IR, .3) for x, q in ((0, 8), (-22, 4), (22, 4))]
        m.beam((38, -4, 60), (52, -4, 40), 2, 2, IR, .3)
    for x, y, a in ((-150, -80, 40), (150, 0, 0)): m.prop('stonebench', (x, y, 2), a)
    ironlamp(m, -60, -168, 0, 120, 60, 320, 220); ironlamp(m, 20, 170, 0, 120, -90, 0, broken=True); return m
def harrow_barricade():
    """carts, stakes and torches across the road (which runs along y), 460 wide; a way of 96 through it at x 20 .. 116"""
    m = M('harrow_barricade', 1532); m.sky(); m.group(); r = m.r
    with Tilt(m, (-120, 0, 0), 4, 0, 62):
        m.box(-62, -4, 26, 62, 42, 31, DP, .5); [m.box(-62, y, 31, 62, y + 3, 48, DP, .5) for y in (-4, 39)]; m.box(-62, -1, 31, -59, 39, 48, DP, .5)
    for x, y, a, l in ((-160, 24, 0, 84), (-80, 26, 6, 80)): wheel(m, x, y, 20, 20, a, l)
    m.beam((-60, 6, 26), (6, -14, 6), 5, 5, 'tr_logs', .4)
    with Tilt(m, (172, 6, 2), -14, 0, 0): m.box(-50, -22, 20, 50, 22, 25, DP, .5); m.box(-50, -22, 25, 50, -19, 42, DP, .5); m.beam((-34, -30, 17), (-34, 30, 17), 5, 5, 'tr_logs', .4); [wheel(m, -34, s * 28, 18, 18) for s in (-1, 1)]; m.rock((0, 4, 34), 17, 'tr_clothc', .5, 13, (1.3, 1, .7), .15); m.rock((28, -2, 32), 13, 'tr_clothc', .5, 13, (1.2, 1, .7), .15)
    clipbox(m, -200, -20, 0, -30, 40, 62); clipbox(m, 122, -26, 0, 232, 32, 52)
    def cheval(x, y, a, n=5):
        with m.push(x, y, 0, a):
            m.beam((-n * 11, 0, 27), (n * 11, 0, 27), 10, 10, 'tr_logs', .4, round_=7, ends='tr_logend')
            for i in range(n):
                for s in (-1, 1): c = -n * 10 + 20 * i + 6 + s * 4; m.beam((c, s * 26, -2), (c, -s * 30, 58), 5.6, 5.6, 'tr_logs', .4, round_=6, taper=.35)
    with Part(m, 'stakes'): cheval(-150, -64, 6); cheval(-30, -58, -10, 4); cheval(176, -60, 8); cheval(-210, 10, 80, 4)
    clipbox(m, -214, -84, 0, -92, -44, 54); clipbox(m, -76, -80, 0, 14, -36, 50); clipbox(m, 118, -82, 0, 236, -38, 54)
    for x, y in ((8, 8), (128, 34)): m.beam((x, y, -20), (x + 2, y, 104), 8, 8, 'tr_logs', .4, round_=7); m.cyl(x + 2, y, 100, 114, 5, 8, 7, 'tr_thatch', .3); m.cyl(x + 2, y, 113, 117, 7, 4, 7, 'tr_coals', .3); glow(m, (x + 2, y - 10, 140), 260, FIRE, 1.2); m.dlight((x + 2, y - 8, 142), 360, '1 0.52 0.22')
    m.box(-4, 2, 58, 20, 5, 84, DP, .4); garlic(m, 128, 29, 86, 8); garlic(m, 8, -1, 50, 0, False); m.prop('barrel', (-20, 36, 0)); m.prop('barrel', (-52, 48, 0)); m.prop('prop_crate', (212, 48, 0), 70); bone(m, 40, -110, 0); return m
# ------------------------------------------------------------------------------------------------------------------ the Watch, the Mere, the Field
def firecook(m, x, y, z, big=0, lit=300):
    """cooking place: a ring of stones, logs, coals, a tripod with a kettle"""
    n = 11; q = 30 + big; [ringstone(m, x + q * math.cos(t), y + q * math.sin(t), z + 4, 10) for t in np.arange(n) * 2 * math.pi / n]; m.cyl(x, y, z - 2, z + 3, q - 8, q - 10, 9, 'tr_coals', .5)
    [m.beam((x + (q - 11) * math.cos(t), y + (q - 11) * math.sin(t), z + 3), (x, y, z + 16), 6, 6, 'tr_logs', .95, round_=6) for t in np.arange(5) * 1.257 + .3]
    for t in np.arange(3) * 2.094: m.beam((x + (q + 6) * math.cos(t), y + (q + 6) * math.sin(t), z), (x, y, z + 88), 4, 4, 'tr_logs', .95)
    m.beam((x, y, z + 86), (x, y, z + 50), 1.6, 1.6, IR, .3); m.prop('prop_cauldron', (x, y, z + 25)); glow(m, (x, y, z + 40), lit, FIRE, 1.15); m.dlight((x, y - 20, z + 56), lit * 1.4, '1 0.52 0.20')
def tent2(m, x, y, a, w=128, d=156, h=108, c='tr_clothc'):
    """a soldier's tent, open towards local -y"""
    with m.push(x, y, 0, a):
        with Part(m, 'cloth'):
            for s in (-1, 1):
                f = lambda t: (s * (w / 2) * (1 - t), h * t - 9 * math.sin(math.pi * t))
                for k in range(4): (u0, v0), (u1, v1) = f(k / 4), f((k + 1) / 4); m.hull([(u, yy, v + o) for u, v in ((u0, v0), (u1, v1)) for yy in (-d / 2, d / 2) for o in (0, 1.6)], c, 1.)
                m.hull([(s * w * .48, -d / 2 + 4, 0), (s * w * .28, -d / 2 - 14, 0), (s * 3, -d / 2 + 4, h - 6), (s * w * .48, -d / 2 + 5.4, 0), (s * w * .28, -d / 2 - 12.6, 0), (s * 3, -d / 2 + 5.4, h - 6)], c, 1.)
                for yy in (-d / 2 - 40, d / 2 + 34): stick(m, (s * 6, math.copysign(d / 2 + 4, yy), h - 4), (s * (w / 2 + 24), yy, -3), 1.4)
            m.hull([(q, yy, z) for q, z in ((-w / 2 + 3, 0), (w / 2 - 3, 0), (0, h - 2)) for yy in (d / 2 - 6, d / 2 - 4.6)], c, 1.)
        m.beam((0, -d / 2 - 12, h + 1), (0, d / 2 + 12, h + 1), 5, 5, 'tr_logs', .95, round_=6); [m.beam((0, yy, -10), (0, yy, h), 5, 5, 'tr_logs', .95, round_=6) for yy in (-d / 2 + 2, d / 2 - 2)]
        for s in (-1, 1): clip(m, [(s * w / 2, yy, 0) for yy in (-d / 2, d / 2)] + [(s * (w / 2 - 6), yy, 0) for yy in (-d / 2, d / 2)] + [(s * 2, yy, h) for yy in (-d / 2, d / 2)] + [(0, yy, h) for yy in (-d / 2, d / 2)])
        clipbox(m, -w / 2, d / 2 - 7, 0, w / 2, d / 2 - 3, 60); m.box(-w * .40, -d * .12, 0, -w * .04, d * .40, 3, 'tr_clothr', .6); m.bev(-w * .38, d * .26, 3, -w * .06, d * .38, 10, 'tr_clothc', 2, .5)
def stick(m, p, q, w, mat='tr_logs', sc=.95, tip=0):
    """a plain square stick, six faces; tip: sharpened at q"""
    p, q = A3(*p), A3(*q); t = unit(q - p); u = unit(np.cross(t, (0, 0, 1) if abs(t[2]) < .9 else (1, 0, 0))) * w / 2; v = np.cross(t, u); e = q - t * tip
    m.hull([tuple(o + i * u + j * v) for o in (p, e) for i in (-1, 1) for j in (-1, 1)] + ([tuple(q)] if tip else []), mat, sc, axis=tuple(t))
def silverbells(m, P, n=3):
    """a string with little silver bells from post to post (a model, 120 long)"""
    for a, b in zip(P, P[1:]): a, b = A3(*a), A3(*b); d = b - a; model(m, 'dusk_bells', tuple((a + b) / 2), math.degrees(math.atan2(d[1], d[0])), round(math.hypot(*d[:2]) / 120, 3))
def ringstone(m, x, y, z, q, mat=RK):
    """a small stone of a fire ring: twelve faces, no more"""
    r = m.r; a = r.uniform(0, 6.3); m.hull([(x + q * k * math.cos(a + t), y + q * k * math.sin(a + t) * .9, z + h * q) for t in np.arange(5) * 1.257 for k, h in ((r.uniform(.8, 1.05), -.7), (r.uniform(.55, .8), r.uniform(.4, .6)))], mat, .6)
def stakerack(m, x, y, a, n=8):
    with m.push(x, y, 0, a): clipbox(m, -37, -16, 0, 37, 14, 66)
    with m.push(x, y, 0, a), Part(m, 'gear'):
        for s in (-1, 1): stick(m, (s * 34, -12, 0), (s * 34, 6, 62), 5); stick(m, (s * 34, 16, 0), (s * 34, 4, 60), 5)
        stick(m, (-38, 4, 56), (38, 4, 56), 5); stick(m, (-38, -15, 7), (38, -15, 7), 5)
        for i in range(n): u = -29 + 58 * i / (n - 1); stick(m, (u, -16, 8), (u + 1.3, 4.4, 78), 3.8, 'tr_boards', .7, 13); i % 3 or m.hull([(u + 1.1 + p, 1.6 + q, 64.6) for p, q in ((-2.2, -2.2), (2.2, -2.2), (-2.2, 2.2), (2.2, 2.2))] + [(u + 1.35, 5, 80)], 'tr_marble', .3)
def watch_camp():
    """Quazzon's Watch: a ring of palisades, 700 x 630, open to the west (-x) and to the east (+x, 150 wide each). z 0 = the ground. Bonfire spot in the middle"""
    m = M('watch_camp', 1601); m.sky(); m.group(); r = m.r; RR = 342; A = [a for a in np.arange(0, 360, 4.4) if min(a % 180, 180 - a % 180) > 14]
    for s in (0, 1):
        with Part(m, 'pal%d' % s):
            for a in A:
                if (a > 180) != bool(s): continue
                t = math.radians(a); q = RR + r.uniform(-5, 5); x, y = q * math.cos(t), q * math.sin(t) * .9; h = r.uniform(112, 142); e = r.uniform(-.03, .03, 2) * h; P = lambda z, w: [(x + e[0] * z / h + w * math.cos(u), y + e[1] * z / h + w * math.sin(u), z) for u in np.arange(6) * math.pi / 3 + .3]
                m.hull(P(-44, 13) + P(h, 12) + [(x + e[0], y + e[1], h + 24)], 'tr_logs', .95, cyl=(x, y, 12))
            v = -1 if s else 1; Q = [(324 * math.cos(math.radians(a)), v * 324 * .9 * math.sin(math.radians(a)), 78) for a in range(15, 166, 21)]; [m.beam(a, b, 7, 9, 'tr_logs', .95) for a, b in zip(Q, Q[1:])]
        U = [(342 * math.cos(math.radians(v * a)), 342 * .9 * math.sin(math.radians(v * a))) for a in np.linspace(13, 167, 12)]
        for (a, b), (c, d) in zip(U, U[1:]): t = unit(A3(c - a, d - b, 0)); clip(m, [(x + o * -t[1], y + o * t[0], z) for x, y in ((a, b), (c, d)) for o in (-12, 14) for z in (-20, 150)])
    for s in (-1, 1):                                                         # gate posts with garlic and a lantern
        for y in (-84, 84): clipbox(m, s * 335 - 10, y - 10, -20, s * 335 + 10, y + 10, 170)
        with Part(m, 'gate%d' % (s > 0)):
            for y in (-84, 84): m.beam((s * 334, y, -40), (s * 336, y, 176), 20, 20, 'tr_logs', .95, round_=8)
            m.beam((s * 336, -112, 168), (s * 336, 112, 172), 14, 16, 'tr_logs', .95, round_=8, ends='tr_logend')
        with m.push(s * 336, 0, 0, 90 * s): [garlic(m, q, -9, 158, 0, False) for q in (-44, 44)]; garlic(m, 0, -9, 150, 11); m.prop('lanternceil', (-70, -14, 160)); glow(m, (-70, -30, 128), 210); m.dlight((-60, -30, 130), 330, '1 0.58 0.28')
    tent2(m, 26, 214, 180, 140, 156, 114, 'tr_clothr'); tent2(m, 186, 176, 226); tent2(m, -166, -146, 131)
    # Tibor's corner: behind the crates (he stands at -190 180), next to a cart without a mule
    for x, y, a in ((-164, 128, 38), (-128, 158, 52), (-196, 100, 24)): m.prop('prop_crate', (x, y, 0), a)
    m.prop('prop_crate', (-146, 143, 26), 20); m.prop('barrel', (-238, 92, 0)); m.box(-176, 118, 31, -152, 138, 33, 'tr_rug', .4); m.prop('lantern', (-166, 130, 36)); glow(m, (-162, 112, 66), 270); m.dlight((-166, 150, 74), 300, '1 0.58 0.28')
    with Tilt(m, (-112, 236, 0), 14, 0, 0), Part(m, 'cart'):
        with Tilt(m, (0, 0, 24), 0, 9, 0):
            for k in range(4): m.box(-50, -26 + 13 * k, 0, 46, -14 + 13 * k, 3, DP, .8)
            for s in (-1, 1): m.box(-50, s * 27 - 1.5, 3, 46, s * 27 + 1.5, 20, 'tr_boards', .7); m.beam((40, s * 22, 0), (112, s * 16, 2), 4, 4, 'tr_logs', .95)
            m.box(-52, -28, 3, -49, 28, 24, 'tr_boards', .7); [m.bev(-44 + 30 * k, -20, 3, -18 + 30 * k, 18 - 9 * (k % 2), 24 - 5 * k, ('tr_clothc', 'tr_clothb', 'tr_clothc')[k], 5, .5) for k in range(3)]; m.beam((-6, -36, -6), (-6, 36, -6), 4, 4, IR, .3)
        for s in (-1, 1): wheel(m, -6, s * 36, 19, 20, 0, 0, 10, 3.4, 'tr_logs')
    clipbox(m, -166, 206, 0, -64, 268, 46)
    with m.push(-48, -240, 0, -4):                                               # map table under a canopy
        with Part(m, 'gear'):
            [m.beam((sx * 56, sy * 40, -6), (sx * 56, sy * 40, 112 if sy > 0 else 96), 5, 5, 'tr_logs', .95, round_=6) for sx in (-1, 1) for sy in (-1, 1)]
            for i in range(4): f = lambda t: (48 - 96 * t, 114 - 18 * t - 8 * math.sin(math.pi * t)); (a, b), (c, d) = f(i / 4), f((i + 1) / 4); m.hull([(x, y, z + o) for x in (-64, 64) for y, z in ((a, b), (c, d)) for o in (0, 1.6)], 'tr_clothc', 1.)
            m.box(-40, -20, 27, 40, 20, 31, 'tr_boards', .7); [m.box(a, b, 0, a + 5, b + 5, 27, 'tr_boards', .7) for a in (-38, 33) for b in (-18, 13)]; m.box(-32, -15, 31, 30, 14, 31.6, 'tr_adobe', .4); m.hull([(x, y, z) for x, y in ((-20, -8), (-8, 4), (8, 0), (20, 8), (18, 10), (6, 3), (-9, 7), (-22, -6)) for z in (31.6, 32)], 'tr_clothr', .3)
            [m.hull([(x + a, y + b, 31.6) for a, b in ((-1.6, -1.6), (1.6, -1.6), (-1.6, 1.6), (1.6, 1.6))] + [(x, y, 39)], 'tr_clothr' if i % 2 else 'tr_marble', .2) for i, (x, y) in enumerate(((-24, 6), (-4, -8), (14, 6), (24, -4)))]
        clipbox(m, -40, -20, 0, 40, 20, 32); m.prop('candle', (30, 10, 39)); glow(m, (24, 4, 56), 170); m.prop('chair1', (-6, -36, 0), 90)
    with m.push(80, -222, 0, -59.6):                                           # lookout: a platform at 140 with a roof, a steep stair of planks to it
        with Part(m, 'look'):
            for i in (-1, 1):
                for j in (-1, 1): m.beam((i * 48, j * 48, -50), (i * 37, j * 37, 232), 12, 12, 'tr_logs', .95, round_=6)
            [stick(m, (-46, s * 46, 24 + q * 52), (43, s * 43, 76 + q * 52), 6) for q in range(2) for s in (-1, 1)]; [stick(m, (s * 46, -45, 76 + q * 52), (s * 43, 43, 24 + q * 52), 6) for q in range(2) for s in (-1, 1)]
            for a, b, c, d in ((-58, -58, 58, 20), (-58, 20, -20, 58), (20, 20, 58, 58), (-20, 20, 20, 58)): m.box(a, b, 132, c, d, 140, DP, .8, trim=False)
            for a in range(3):
                with m.push(0, 0, 0, a * 90 - 90): m.beam((-56, -54, 172), (56, -54, 172), 5, 6, 'tr_boards', .7); [m.box(-52 + k * 24, -56, 140, -44 + k * 24, -53, 170, 'tr_boards', .7) for k in range(5)]
            m.hull([(i * 70, j * 70, 232) for i in (-1, 1) for j in (-1, 1)] + [(i * 70, j * 70, 238) for i in (-1, 1) for j in (-1, 1)] + [(0, 0, 284)], lambda n: 'tr_thatch' if n[2] > .2 else DP, 1.)
            for k in range(9): m.box(-33, 58 + (8 - k) * 17, 14 * k + 8, 33, 58 + (9 - k) * 17 + 3, 14 * k + 14, DP, .8, trim=False)
            for s in (-1, 1): m.hull([(s * 34 + o, y, z) for o in (-2, 2) for y, z in ((59, 118), (59, 134), (213, 2), (213, -14))], DP, .8); stick(m, (s * 35, 60, 172), (s * 35, 208, 48), 4); stick(m, (s * 35, 204, -10), (s * 35, 204, 52), 4)
        clip(m, [(x, y, z) for x in (-33, 33) for y, z in ((58, 140), (58, 122), (217, 0), (217, -10))]); clipbox(m, -58, -58, 132, 58, 58, 140); [clipbox(m, *q, 140, *w, 174) for q, w in (((-58, -58), (58, -52)), ((-58, -52), (-52, 58)), ((52, -52), (58, 58)), ((-58, 53), (-34, 58)), ((34, 53), (58, 58)))]
        for s in (-1, 1): clip(m, [(s * x, y, z) for x in (33, 37) for y, z in ((58, 122), (58, 174), (214, 2), (214, 50))]); [clipbox(m, s * 43 - 8, j * 43 - 8, -20, s * 43 + 8, j * 43 + 8, 132) for j in (-1, 1)]
        m.prop('barrel', (-32, -30, 140)); m.prop('lanternceil', (0, 0, 228)); glow(m, (0, 0, 198), 200)
    B = [(310 * math.cos(math.radians(a)), 310 * .9 * math.sin(math.radians(a)), 100) for a in range(18, 165, 24)]; silverbells(m, B); silverbells(m, [(x, -y, z) for x, y, z in B])          # silver bells on strings, all round
    stakerack(m, -288, -92, 62); stakerack(m, 292, 96, 248, 9); m.prop('prop_weaponstand', (112, 262, 0), 260); m.prop('prop_grindstone', (-300, 76, 0), 40); m.prop('barrel', (-292, -56, 0)) if 0 else None
    clipbox(m, -270, 128, 0, -254, 144, 84)
    with m.push(-262, 136, 0, 55):                                            # the straw man in the cape: everybody may hit him
        with Part(m, 'straw'):
            m.beam((0, 0, -20), (0, 0, 74), 6, 6, 'tr_logs', .95, round_=6); m.beam((-24, 0, 56), (24, 0, 56), 5, 5, 'tr_logs', .95, round_=6); m.rock((0, 0, 44), 15, 'tr_thatch', .5, 14, (.9, .7, 1.2), .1); m.rock((0, -1, 77), 9, 'tr_clothc', .4, 14, (1, 1, 1.1), .05)
            for i in range(6): a, b = -26 + i * 8.7, -26 + (i + 1) * 8.7; m.hull([(x * (1 + .35 * (1 - t)), 7 + 3 * (1 - t) + (i % 2) * 2 + o, 10 + 58 * t) for x in (a, b) for t in (0, 1) for o in (0, 1.2)], 'tr_clothr' if i % 2 else BK_, .6)
            [m.hull([(s * 5, 6, 66), (s * 14, 6, 66), (s * 13, 7, 86), (s * 5, 7, 68), (s * 5, 7.6, 66), (s * 14, 7.6, 66)], BK_, .4) for s in (-1, 1)]; m.beam((2, -6, 48), (9, -40, 60), 3, 3, 'tr_boards', .7); m.beam((-6, -5, 40), (-16, -34, 36), 3, 3, 'tr_boards', .7); [m.hull([(s * 3.4 + p, -9.6, 78 + q) for p, q in ((-1.4, -1), (1.4, -1), (0, 1.6))] + [(s * 3.4, -8, 78)], 'tr_clothr', .2) for s in (-1, 1)]
    with Part(m, 'stones'):
        firecook(m, 112, -66, 0, 0, 260); [m.beam((112 + 62 * math.cos(t) - 26 * math.sin(t), -66 + 62 * math.sin(t) + 26 * math.cos(t), 9), (112 + 62 * math.cos(t) + 26 * math.sin(t), -66 + 62 * math.sin(t) - 26 * math.cos(t), 9), 18, 18, 'tr_logs', .95, ends='tr_logend', round_=7) for t in (2.7, 4.0)]
        m.cyl(0, 0, -8, 1.5, 58, 56, 14, 'tr_scree', .8); [ringstone(m, 60 * math.cos(t), 60 * math.sin(t), 4, 12) for t in np.arange(16) * .3927]
    return m
BK_ = 'tr_basalt'
def vesna_hut():
    """Mother Vesna's hut on crooked stilts. Floor z 96, the water / islet at z 0, stilts down to -170; a plank causeway of 500 comes in from -y (from y -640, z 0, to the porch). Inside 230 x 190"""
    m = M('vesna_hut', 1611); m.sky(); m.group(); r = m.r; Z = 96
    for x, y, dx, dy in ((-120, -100, -34, -30), (120, -104, 40, -22), (-124, 100, -30, 40), (124, 104, 30, 34), (0, -108, 10, -44), (4, 112, -16, 40)): P = [(x + dx, y + dy, -170), (x + dx * .3 + r.uniform(-14, 14), y + dy * .6, -60), (x + dx * .7 + r.uniform(-12, 12), y + dy * .2, 20), (x, y, Z - 6)]; limb(m, None, P, [15, 12, 13, 10], 'tr_bark', .7, n=7, wob=.14)
    with m.push(0, 0, Z, 0):
        for i in range(15): x = -158 + 21.2 * i; m.box(x, -176 + r.uniform(-9, 6), -7, x + 20.4, 126 + r.uniform(-6, 9), r.choice([0, 0, -.8]), DP, .8)
        for y in (-150, -20, 104): m.beam((-156, y, -14), (158, y, -12), 14, 15, 'tr_logs', .95, round_=7, ends='tr_logend')
        with Lean(m, .055, -.03): 
            fourwalls(m, -124, 124, -100, 104, 0, 112, [(-36, 40, 0, 104, 'd'), hole(-86, 'w', 40, 36, 15)], [hole(-20, 'w', 40, 40, 18)], [hole(10, 'w', 40, 36, 15)], [hole(-30, 'o', 40, 36, 15)], wall=DP, frame='tr_logs', plinth=0, bays=70, brace=.5)
            gables(m, -124, 124, -100, 104, 112, 176, DP, 'tr_logs'); roof(m, -124, 124, -100, 104, 112, 176, 32, 26, 'tr_thatch', 11, DP, 'tr_logs', ((1, 30, 90, .4, .75),)); chimney2(m, 96, 60, 0, 330, 16)
        # the big kettle over its fire, in the middle of the room
        m.cyl(10, 8, 0, 4, 34, 32, 10, 'tr_field', .5); m.cyl(10, 8, 4, 8, 22, 18, 8, 'tr_coals', .4); m.cyl(10, 8, 12, 40, 18, 28, 10, IR, .5); m.cyl(10, 8, 40, 46, 30, 30, 10, IR, .5); m.cyl(10, 8, 44, 47, 26, 26, 10, 'tr_crystal' if 0 else 'tr_clothr', .4); [m.beam((10 + 24 * math.cos(t), 8 + 24 * math.sin(t), 0), (10 + 17 * math.cos(t), 8 + 17 * math.sin(t), 14), 5, 5, IR, .4) for t in np.arange(3) * 2.094]; m.beam((10, 8, 200), (10, 8, 110), 2, 2, IR, .3)
        glow(m, (10, 8, 78), 230, '1 0.40 0.26', 1.2, 21); m.dlight((10, 0, 74), 300, '1 0.42 0.24'); glow(m, (10, -30, 20), 130, FIRE, 1.5, 21)
        m.box(-112, -70, 0, -68, 64, 20, DP, .8); m.box(-110, -68, 20, -70, 62, 25, 'tr_clothb', .6); m.box(60, 72, 30, 112, 92, 34, DP, .8); m.box(-60, 76, 30, 40, 92, 34, DP, .8); [m.box(a, 78, 0, a + 5, 90, 30, DP, .4) for a in (-58, -10, 34, 62, 106)]
        with Part(m, 'jars'):
            for z, n0 in ((34, 0), (62, 3), (84, 5)):
                if z > 40: m.box(-60, 82, z - 3, 40, 92, z, DP, .8)
                for i in range(8): (i * 3 + n0) % 7 and m.cyl(-54 + i * 12.4, 86, z, z + 9 + (i * 5 + n0) % 8, 3.6, 4.4, 7, ('tr_terra', 'tr_clothb', 'tr_plaster', 'tr_mosaic', 'tr_leaf', 'tr_crystal', 'tr_clothr')[(i + n0) % 7], .3)
            for i in range(16): x, y = -96 + (i % 8) * 27, (-52, 40)[i // 8]; L = 8 + (i * 7) % 13; m.beam((x, y, 108), (x, y, 108 - L), 1, 1, 'tr_logs', .95); m.hull([(x + a, y + b, 108 - L + c) for a, b, c in ((-5, 0, -5), (5, 0, -5), (0, 5, -5), (0, -5, -5), (0, 0, 2), (1, 0, -18))], ('tr_leaf', 'tr_bark', 'tr_thatch', 'tr_clothr')[i % 4], .3)
            m.box(66, 76, 34, 92, 90, 37, 'tr_books', .3); m.hull([(100 + a, 82 + b, z) for a, b in ((-5, -4), (5, -4), (-5, 5), (5, 5)) for z in (34, 40)] + [(100, 80, 45)], 'tr_clothc', .3)
        m.prop('chair1', (76, 0, 0), 180); m.prop('candle', (-50, 84, 42)); m.prop('candle', (30, 84, 42)); m.prop('barrel', (104, -70, 0)); m.box(-34, -60, 0, 40, -34, .6, {'top': ('tr_rug', 'fit'), 'side': 'tr_clothr'})
        # porch: a rocking chair's place, lantern, strings of little bones
        m.beam((-150, -160, 0), (-146, -158, 104), 7, 7, 'tr_logs', .95, round_=6); m.beam((150, -160, 0), (152, -160, 100), 7, 7, 'tr_logs', .95, round_=6); m.beam((-152, -160, 40), (-44, -168, 42), 4, 5, 'tr_logs', .95); m.beam((44, -168, 42), (152, -162, 38), 4, 5, 'tr_logs', .95); m.prop('chair1', (-100, -138, 0), 300); m.prop('lanternceil', (52, -118, 100)); glow(m, (52, -136, 68), 220); m.dlight((52, -140, 70), 330, '1 0.58 0.28')
        with Loose(m): [m.beam((x, -160, 102), (x, -160, 78 - (i * 9) % 20), 1, 1, 'tr_logs', .95) or [m.box(x - 5 + (k % 2) * 3, -161, 74 - (i * 9) % 20 - k * 7, x + 4 - (k % 2) * 2, -159, 76 - (i * 9) % 20 - k * 7, 'tr_clothc', .2) for k in range(3)] for i, x in enumerate((-126, -96, 90, 120))]; m.beam((-150, -160, 102), (152, -160, 100), 5, 5, 'tr_logs', .95)
    # the causeway: planks on posts, from the shore up to the porch
    n = 28; zt = lambda y: float(np.interp(y, (-676, -640, -300, -170), (-4, 2, 40, Z - 6)))
    for i in range(n):
        y = -676 + 18.2 * i
        if i in (9, 16, 17, 23): continue
        x = 14 * math.sin(i * .45); m.box(x - 40 + r.uniform(-5, 5), y, zt(y) - 5, x + 40 + r.uniform(-5, 5), y + 15.4 + (2.6 if i in (8, 15, 22) else 0), zt(y + 8), DP, .8)
    for i in range(0, n, 4): y = -668 + 18.2 * i; x = 14 * math.sin(i * .45); [m.beam((x + s * 34 + r.uniform(-7, 7), y + 4, -150), (x + s * 34, y + 4, zt(y) + (34 if i % 8 == 4 and s > 0 else -2)), 9, 9, 'tr_logs', .95, round_=6) for s in (-1, 1)]; m.beam((x - 44, y + 4, zt(y) - 9), (x + 44, y + 4, zt(y) - 9), 8, 8, 'tr_logs', .95)
    clip(m, [(x, y, z) for x in (-34, 34) for y, z in ((-178, Z), (-178, Z - 8), (-300, 40), (-300, 30))]); clip(m, [(x, y, z) for x in (-34, 34) for y, z in ((-300, 40), (-300, 32), (-640, 2), (-640, -6))])
    for y in (-600, -380): m.beam((46, y, -120), (48, y, zt(y) + 74), 7, 7, 'tr_logs', .95, round_=6); m.beam((48, y, zt(y) + 72), (26, y, zt(y) + 72), 4, 4, 'tr_logs', .95); m.prop('lanternceil', (28, y, zt(y) + 71)); glow(m, (24, y, zt(y) + 40), 190)
    m.dlight((20, -500, 50), 300, '1 0.58 0.28'); [m.rock((x, y, -30), q, RK, 1.4, root=80) for x, y, q in ((-190, 60, 50), (170, 160, 60), (60, 210, 44))]; return m
# ------------------------------------------------------------------------------------------------------------------ graves
def gravestone(m, x, y, a, kind, h=54, w=34, lean=0, sink=0, mat='tr_duskrock'):
    """kinds: 0 round top, 1 pointed, 2 cross, 3 broken, 4 slab on the ground, 5 iron cross"""
    with Tilt(m, (x, y, -sink), a, 0, 0), Tilt(m, (0, 0, 0), 0, lean * .6, lean):
        if kind == 4: m.bev(-w / 2, -h / 2, -14, w / 2, h / 2, 8, mat, 2.5, .6); return
        if kind != 5: m.box(-w / 2 - 5, -9, -30, w / 2 + 5, 9, 5, mat, .5)
        if kind in (0, 1, 3):
            P = {0: [(w / 2 * math.cos(t), h - w / 2 + w / 2 * math.sin(t)) for t in np.linspace(0, math.pi, 6)], 1: [(w / 2, h * .72), (0, h), (-w / 2, h * .72)], 3: [(w / 2, h * .62), (w * .12, h * .50), (-w * .14, h * .74), (-w / 2, h * .66)]}[kind]; m.hull([(p, q, z) for p, z in P + [(-w / 2, 4), (w / 2, 4)] for q in (-5, 5)], mat, .6)
            if kind != 3: m.hull([(p * .74, q, 10 + (z - 10) * .86) for p, z in P + [(-w / 2, 16), (w / 2, 16)] for q in (-6, -4)], mat, .6)
        elif kind == 2: m.box(-5.5, -4.5, 4, 5.5, 4.5, h * 1.25, mat, .5); m.box(-w / 2, -4.5, h * .78, w / 2, 4.5, h * .78 + 11, mat, .5)
        else: m.beam((0, 0, -20), (0, 0, h * 1.1), 3, 3, IR, .3); m.beam((-w / 2, 0, h * .78), (w / 2, 0, h * .78), 3, 3, IR, .3); m.tube(0, 0, 0, 0, 0, 0, 3, IR) if 0 else None
def opengrave(m, x, y, a, full=False):
    with m.push(x, y, 0, a):
        for x0, x1, y0, y1 in ((-36, -20, -52, 52), (20, 36, -52, 52), (-20, 20, -52, -40), (-20, 20, 40, 52)): m.box(x0, y0, -20, x1, y1, 3, 'tr_duskmud', .8, trim=False)
        m.box(-20, -40, -20, 20, 40, -12 if 0 else 1, 'tr_basalt', .8); m.hull([(44 + p, q, z) for p, q, z in ((-6, -44, -4), (-6, 44, -4), (34, -40, -4), (34, 40, -4), (10, -26, 22), (14, 24, 24))], 'tr_duskmud', .8); m.beam((58, 30, 14), (66, 46, 62), 3, 3, 'tr_boards', .7); m.hull([(56 + p, 26 + q, 10 + z) for p, q, z in ((-6, -2, -6), (6, -2, -6), (-6, 3, 8), (6, 3, 8), (-5, 2, -8), (5, 2, -8))], IR, .3)
def graves(name, seed, layout):
    m = M(name, seed); m.sky(); m.group(); return m
def graves_a():
    """a corner of the cemetery, 460 x 340: fourteen stones, a cross, one open grave. z 0 = the ground; everything reaches 20 to 40 down"""
    m = M('graves_a', 1621); m.sky(); m.group(); r = m.r
    for i, (x, y, a, k, h, w) in enumerate(((-190, -110, 4, 0, 56, 36), (-120, -120, -6, 1, 62, 32), (-50, -104, 8, 3, 58, 36), (30, -118, 2, 0, 48, 30), (190, -110, -9, 2, 60, 38), (-196, 10, 10, 2, 66, 40), (-118, 4, -3, 0, 60, 38), (40, 0, 5, 1, 54, 32), (120, -4, -12, 0, 44, 30), (196, 14, 3, 5, 52, 26), (-180, 120, -8, 3, 64, 40), (-104, 126, 6, 5, 56, 28), (24, 124, -4, 0, 58, 36), (106, 116, 14, 2, 70, 42))): gravestone(m, x, y, a, k, h, w, r.uniform(-9, 9), r.uniform(0, 8)); k != 5 and i % 3 != 2 and m.box(x - 15, y - 64, -20, x + 15, y - 12, 2.5, 'tr_duskmud', .8)
    opengrave(m, -40, 16, 4); gravestone(m, -40, 90, 0, 1, 66, 38, -4); candles(m, 24, 108, 0, 4, 8, 0, 1); glow(m, (24, 96, 26), 130); m.dlight((24, 90, 30), 200, '1 0.58 0.28'); bone(m, 14, 30, 1); dead_tree(m, 206, 116, 0, 170, 5); thornbed(m, 130, -70, 210, -40, 0, 34, 2); return m
def graves_b():
    """another corner, 480 x 360: the older part; slabs, a stone chest, a fallen angel, graves that were opened from inside"""
    m = M('graves_b', 1622); m.sky(); m.group(); r = m.r
    for i, (x, y, a, k, h, w) in enumerate(((-200, -130, 12, 3, 60, 40), (-128, -124, -10, 2, 64, 38), (150, -130, 7, 0, 60, 36), (214, -90, -14, 3, 52, 34), (-210, 0, 6, 0, 50, 32), (-40, -130, 0, 4, 92, 46), (60, -126, 4, 4, 88, 44), (206, 60, -5, 1, 70, 40), (-206, 130, 9, 1, 62, 34), (-60, 140, -7, 2, 58, 36), (140, 146, 3, 0, 54, 34))): gravestone(m, x, y, a, k, h, w, r.uniform(-14, 14) if k != 4 else r.uniform(-3, 3), r.uniform(0, 12))
    with m.push(-130, 40, 0, 6): m.bev(-34, -58, -20, 34, 58, 34, G, 3, .7); m.hull([(q, y, z) for q in (-39, 39) for y in (-63, 63) for z in (34, 40)] + [(q, y, 46) for q in (-30, 30) for y in (-54, 54)], G, .7)
    with Tilt(m, (-84, 60, 4), 6, 0, 34): m.box(-34, -58, 0, 30, 58, 6, G, .7) if 0 else None
    opengrave(m, 40, 20, -8); opengrave(m, 124, 30, 5); m.bev(-20, 96, -20, 20, 136, 22, G, 3, .6); model(m, 'dusk_st_angel', (-6, 62, 16), 250, .9, 82); model(m, 'dusk_skel_lie', (96, -46, 1), 210); bone(m, 60, 90, 1); m.prop('lantern', (150, 10, 4)); glow(m, (146, 0, 30), 130); dead_tree(m, -226, 60, 0, 210, 6); thornbed(m, -20, -80, 70, -56, 0, 30, 2); return m
def mausoleum():
    """the Marin family's, 300 x 260, door towards -y; inside 190 x 170, a stone coffin and six niches. Floor z 14, ground z 0 (foundation to -90)"""
    m = M('mausoleum', 1623); m.sky(); m.group(); X, Y, H = 118, 108, 190; m.box(-X - 26, -Y - 30, -90, X + 26, Y + 26, 4, G, .9); m.box(-X - 14, -Y - 16, 4, X + 14, Y + 14, 14, G, .8); m.box(-60, -Y - 54, -90, 60, -Y - 28, -5, FL, .7)
    m.wall(-X, X, -Y, -Y + 20, 14, H, G, [(-40, 40, 14, 150)], 1.); m.wall(-X, X, Y - 20, Y, 14, H, G, [(-24, 24, 90, 158)], 1.)
    for s in (-1, 1): wbox(m, s * X, -Y + 20, 14, s * (X - 20), Y - 20, H, G)
    parch(m, -40, 40, -Y - 4, -Y + 20, 92, 56, 10, G, 4, None, G, .7); [m.hull([(x, y, z) for x, z in ((q * 40, 92), (q * 40, 151), (q * 2, 151)) for y in (-Y + 2, -Y + 18)], G, .8) for q in (-1, 1)]; m.box(-24, Y - 12, 90, 24, Y - 10, 158, {'side': ('tr_gothwin', 'fit')}, .5)
    m.box(-X - 10, -Y - 12, H, X + 10, Y + 10, H + 14, G, .8); m.hull([(x, y, z) for y in (-Y - 14, Y + 12) for x, z in ((-X - 14, H + 14), (X + 14, H + 14), (0, H + 96))], lambda n: SL if n[2] > .1 else G, 1.); finial(m, 0, -Y - 4, H + 92, 4, 50)
    for s in (-1, 1): column(m, s * 74, -Y - 14, 14, H - 14, 11, G, G); model(m, 'dusk_st_angel', (s * 118, -Y - 48, 0), 270 - s * 14, .72); m.box(min(s * 40, s * 46), -Y - 6, 14, max(s * 40, s * 46), -Y + 22, 92, G, .6)
    with m.push(-42, -Y + 23, 0, 172): m.box(0, -2, 14.5, 38, 2, 140, {'side': ('{tr_ironfence', 'fit')}, 1.) if 0 else m.box(0, -2, 14.5, 38, 2, 138, {'side': ('tr_irondoor', 'fit')}, .5)
    m.bev(-30, -20, 14, 30, 64, 50, G, 3, .7); m.box(-35, -25, 50, 35, 69, 58, 'tr_bloodmarble', .7)
    with Part(m, 'inside'):
        for s in (-1, 1):
            for j in range(3): z = 14 + j * 54; x = s * 98; m.box(min(x, x - s * 30), -76, z + 44, max(x, x - s * 30), 76, z + 54, G, .7); m.box(min(x - s * 26, x - s * 30), -76, z, max(x - s * 26, x - s * 30), 76, z + 44, (GT, .7) if 0 else G, .7) if j != 1 else m.box(min(x, x - s * 22), -60, z, max(x, x - s * 22), 58, z + 20, 'tr_gothpanel', .4)
    for s in (-1, 1): clipbox(m, min(s * 74, s * 98), -88, 14, max(s * 74, s * 98), 88, 176)
    candles(m, 0, 22, 58, 7, 20, 0, 3); glow(m, (0, 10, 110), 230); m.dlight((0, 6, 104), 300, '1 0.60 0.30'); m.prop('lanternceil', (0, -Y - 8, 138)) if 0 else None; briar(m, X + 1, 0, 4, 190, 160, 90, 4); return m
def statue_angel():
    """a weeping angel on a plinth, 160 high altogether; looks to +x"""
    m = M('statue_angel', 1624); m.sky(); m.group(); m.bev(-38, -38, -40, 38, 38, 10, G, 3, .7); m.box(-26, -26, 10, 26, 26, 28, G, .7); m.bev(-33, -33, 28, 33, 33, 36, G, 3, .6); model(m, 'dusk_st_angel', (4, 0, 36), 0, .96); clipbox(m, -26, -26, 36, 26, 26, 160); m.box(26, -16, 13, 27.5, 16, 25, 'tr_bloodmarble', .4); briar(m, -27, 0, 4, 60, 34, -90, 3); return m
def iron_fence():
    """wrought iron on a low wall, 512 long (x -256..256), 118 high, thickness 20. The spears repeat, so pieces can stand end to end"""
    m = M('iron_fence', 1625); m.sky(); m.group(); fence(m, -256, 256); [fpost(m, x) for x in (-256, 0, 256)]; return m
def fence(m, a, b, z=0):
    m.box(a, -9, z - 44, b, 9, z + 16, G, .8); m.box(a, -11, z + 16, b, 11, z + 21, G, .7)
    with Loose(m): sc = 96 / 128; m.hull([(x, y, zz) for x in (a, b) for y in (-.4, .4) for zz in (z + 20, z + 116)], lambda n: ('{tr_ironfence', {'at': (0, 0, z + 116), 'su': sc, 'sv': sc}) if abs(n[1]) > .9 else 'skip')
    clipbox(m, a, -3, z + 20, b, 3, z + 112)
def fpost(m, x, h=112):
    m.box(x - 13, -13, -44, x + 13, 13, h, G, .8); m.hull([(x + i * 16, j * 16, h + k) for i in (-1, 1) for j in (-1, 1) for k in (0, 6)] + [(x, 0, h + 24)], G, .7)
def iron_gate():
    """a cemetery gate for iron_fence, 256 long (x -128..128): two tall posts, one leaf open, an arch of iron over the way (104 wide)"""
    m = M('iron_gate', 1626); m.sky(); m.group(); fence(m, -128, -78); fence(m, 78, 128)
    for s in (-1, 1): m.box(s * 65 - 13, -15, -44, s * 65 + 13, 15, 150, G, .8); m.hull([(s * 65 + i * 18, j * 20, 150 + k) for i in (-1, 1) for j in (-1, 1) for k in (0, 8)] + [(s * 65, 0, 176)], G, .7); fpost(m, s * 116)
    with Loose(m):
        for s, a in ((-1, 74), (1, 180 - 12)):
            with m.push(s * 51, 0, 0, a): m.hull([(x, y, z) for x in (2.2, 48.3) for y in (-.5, .5) for z in (4, 124)], lambda n: ('{tr_ironfence', {'at': (0, 0, 124), 'su': 120 / 128, 'sv': 120 / 128}) if abs(n[1]) > .9 else 'skip'); m.beam((0, 0, 0), (0, 0, 126), 4, 4, IR, .4); m.beam((50, 0, 4), (50, 0, 120), 3, 3, IR, .4)
        P = parc(-54, 54, 146, 62, 5); [m.beam((a, 0, b), (c, 0, d), 4, 4, IR, .4) for (a, b), (c, d) in zip(P, P[1:])]; P = parc(-54, 54, 146, 40, 5); [m.beam((a, 0, b), (c, 0, d), 3, 3, IR, .4) for (a, b), (c, d) in zip(P, P[1:])]; m.beam((0, 0, 186), (0, 0, 232), 3, 3, IR, .4); m.beam((-9, 0, 218), (9, 0, 218), 3, 3, IR, .4)
    m.prop('lanternceil', (0, 0, 184)); glow(m, (0, 0, 150), 200); m.dlight((0, 0, 150), 320, '1 0.58 0.28'); return m
# ------------------------------------------------------------------------------------------------------------------ the Field, the woods, the roadside
def helmet(m, x, y, z, a, s=1., pitch=0, roll=0):
    """an old helmet out of plates"""
    with Tilt(m, (x, y, z), a, pitch, roll):
        R = lambda q, z: [(q * s * math.cos(t), q * s * 1.1 * math.sin(t), z * s) for t in np.arange(8) * math.pi / 4 + .39]; m.hull(R(8.4, 0) + R(8, 9), IR, .4); m.hull(R(8, 9) + R(4.6, 15.5) + [(0, 0, 17 * s)], IR, .4); m.hull([(q * s, p * s, k * s) for q in (-1, 1) for p, k in ((-9.6, 3), (-9.4, 9), (-5, 16), (5, 17), (9, 9), (0, 19), (-6, 9), (6, 9))], IR, .4); m.box(-6 * s, -9.7 * s, 6.4 * s, 6 * s, -7.6 * s, 7.8 * s, 'black' if 0 else 'tr_basalt', .2)
def shield(m, x, y, z, a, pitch=14, tex='tr_clothr', w=17, h=44):
    with Tilt(m, (x, y, z), a, -pitch, 0): O = [(-w, h), (w, h), (w, h * .45), (w * .55, h * .16), (0, 0), (-w * .55, h * .16), (-w, h * .45)]; m.hull([(p, q, k) for p, k in O for q in (-1.4, 1.4)], DP, .8); m.hull([(p * .86, q, h * .5 + (k - h * .5) * .88) for p, k in O for q in (-2.2, -1.2)], tex, .5); m.beam((0, -2.4, 4), (0, -2.4, h - 3), 2, 2, IR, .3); m.rock((0, -3, h * .62), 4, IR, .3, 10, sq=(1, .5, 1))
def sword(m, x, y, z, a, tilt=8, L=52):
    """a sword stuck in the ground"""
    with Tilt(m, (x, y, z), a, tilt, tilt * .6): m.hull([(p, q, k) for p, q in ((-2.6, 0), (2.6, 0), (0, -.7), (0, .7)) for k in (-12, L - 13)], IR, .4); m.box(-9, -1.3, L - 13, 9, 1.3, L - 10.6, IR, .3); m.beam((0, 0, L - 11), (0, 0, L - 1), 2.4, 2.4, 'tr_boards', .7); m.rock((0, 0, L + .4), 2.6, IR, .2, 8)
def bigstake(m, x, y, h, a=0, lean=0, q=9., mat='tr_logs'):
    dx, dy = lean * math.cos(a), lean * math.sin(a); R = lambda z, w: [(x + dx * z / h + w * math.cos(t), y + dy * z / h + w * math.sin(t), z) for t in np.arange(6) * math.pi / 3 + x]
    m.hull(R(-46, q) + R(h * .82, q * .8) + [(x + dx, y + dy, h)], mat, 1.1, cyl=(x, y, q)); return x + dx * .8, y + dy * .8, h * .8
def warbanner(m, x, y, h, a, tex, torn=1, w=26):
    with m.push(x, y, 0, a): m.beam((0, 0, -30), (0, 0, h), 5, 5, 'tr_logs', .95, round_=6); m.beam((-w - 4, 0, h - 8), (w + 4, 0, h - 10), 4, 4, 'tr_logs', .95); cloth(m, -w, w, -3.4, h - 10, h - 10 - w * 3.1, tex, torn)
def stakes(name, seed, n, X, Y, holes, amp=.3):
    m = M(name, seed); m.sky(); m.group(); r = m.r; S = []
    while len(S) < n:
        x, y = r.uniform(-X, X), r.uniform(-Y, Y); lane = abs(y - 60 * math.sin(x / 110.))
        if (x / X) ** 2 + (y / Y) ** 2 > 1 or lane < 46 or any((x - a) ** 2 + (y - b) ** 2 < c * c for a, b, c in holes) or any((x - a) ** 2 + (y - b) ** 2 < 34 ** 2 for a, b in S): continue
        S.append((x, y))
    for i, (x, y) in enumerate(S):
        with Part(m, 'st%d' % (0 if x < 0 else 1)): h = r.uniform(104, 214); t = bigstake(m, x, y, h, r.uniform(0, 6.3), r.uniform(4, amp * h * .5), r.uniform(7, 10.5), ('tr_logs', 'tr_deadplank' if 0 else 'tr_bark')[i % 2]); i % 7 == 3 and helmet(m, t[0], t[1], t[2] + 2, r.uniform(0, 360), 1.1, r.uniform(-12, 12), 0)
    [clipbox(m, x - 7, y - 7, -10, x + 7, y + 7, 100) for x, y in S]
    return m, S
def stakes_field_a():
    """a wood of sharpened stakes, 520 x 380, twenty-six of them up to 214 high, a path 90 wide winds through from -x to +x. z 0 = the ground. Not one of them is empty of a story, but nobody hangs there any more"""
    m, S = stakes('stakes_field_a', 1631, 26, 260, 190, ((-60, -120, 60), (120, 130, 60), (-150, 130, 40)))
    warbanner(m, -60, -120, 176, 20, 'tr_bansun'); warbanner(m, 120, 130, 190, 196, 'tr_dragonban'); warbanner(m, 214, -40, 120, 80, 'tr_bansun', 1, 20)
    with Part(m, 'arms'):
        for x, y, a, t in ((-30, -96, 20, 'tr_clothr'), (-84, -88, -30, 'tr_clothb'), (98, 96, 170, 'tr_clothr'), (-190, 40, 80, 'tr_clothb')): shield(m, x, y, -2, a, 24, t)
        sword(m, -58, -84, 0, 30, 8); sword(m, 140, 92, 0, 70, -12); sword(m, -150, 128, 0, 10, 5); helmet(m, -40, -74, -1, 40, 1.1, 20, 30); helmet(m, -128, 122, 0, 160, 1.1); helmet(m, 96, 74, -2, 300, 1.1, 30, 60)
    for x, y in ((-20, -70), (150, 66), (-170, 100)): bone(m, x, y, 1)
    model(m, 'dusk_skel_sit', (-124, 150, 0), 250); thornbed(m, 40, -160, 170, -110, 0, 34, 3); return m
def stakes_field_b():
    """the middle of the Field, 520 x 420: stakes round an open place 200 across. Here the Count died, and here he opened his eyes. A flat stone, a stake of ash wood somebody dropped, a sword broken in two"""
    m, S = stakes('stakes_field_b', 1632, 24, 260, 210, ((0, 0, 118), (-150, 150, 50)))
    clip(m, [(q * math.cos(t), .8 * q * math.sin(t), z) for t in np.arange(10) * .628 for q, z in ((66, -10), (62, 6), (56, 10))])
    with Part(m, 'stone'): m.hull([(q * math.cos(t) * (1 + .1 * math.sin(3 * t)), .8 * q * math.sin(t), z) for t in np.arange(10) * .628 for q, z in ((66, -20), (62, 6), (56, 10))], 'tr_duskrock', 1.); m.beam((-34, -12, 13), (20, 6, 13), 6, 6, 'tr_boards', .7, round_=6); m.hull([(20, 6, 10), (20, 6, 16), (18, 9, 13), (22, 3, 13), (36, 11, 13)], 'tr_boards', .7)
    with Part(m, 'arms'):
        sword(m, 30, 34, 8, 60, 4, 34); m.hull([(-10 + p, 24 + q, 10.4 + k) for p, q in ((-12, -4), (-11, 0), (16, 8), (22, 7), (15, 4)) for k in (0, 1)], IR, .4); shield(m, -52, 38, 6, 160, 62, 'tr_clothr'); helmet(m, 66, -60, -1, 200, 1.1, 14, 24); shield(m, 92, 30, -2, 100, 24, 'tr_clothb'); sword(m, -84, -56, 0, 20, 9); sword(m, 76, 84, 0, 120, -14)
        for i in range(9): t = i * .7 + .3; m.hull([(70 * math.cos(t) + a, 60 * math.sin(t) + b, z) for a, b, z in ((-2, 0, 0), (2, 0, 0), (0, 2, 0), (0, -2, 0), (0, 0, 6 + i % 3))], 'tr_clothr', .2)       # small red flowers that grow only here
    warbanner(m, -96, 66, 204, 330, 'tr_dragonban'); warbanner(m, 104, -70, 150, 60, 'tr_bansun'); candles(m, 8, -26, 10, 5, 14, 0, 1); glow(m, (8, -30, 34), 150, BLOOD); m.dlight((0, -20, 50), 260, '1 0.34 0.24'); bone(m, -150, 150, 1); model(m, 'dusk_skel_lie', (-160, 146, 1), 40); return m
def siege_wreck():
    """what is left of the Sun King's great trebuchet and of his ram, 620 x 400. z 0 = the ground"""
    m = M('siege_wreck', 1633); m.sky(); m.group(); r = m.r
    with Part(m, 'treb'):                                                     # the frame still stands, on one side
        for s in (-1, 1): m.beam((-150, s * 52, 8), (120, s * 52, 8), 18, 18, 'tr_logs', .95); m.beam((-110, s * 52, 6), (-14, s * 44, 226), 16, 16, 'tr_logs', .95); m.beam((84, s * 52, 6), (-10, s * 44, 226) if s < 0 else (30, 46, 128), 16, 16, 'tr_logs', .95); m.beam((-66, s * 50, 104), (38, s * 50, 104), 10, 10, 'tr_logs', .95)
        [m.beam((x, -62, 14), (x, 62, 14), 14, 14, 'tr_logs', .95) for x in (-120, -20, 90)]; m.beam((-12, -62, 224), (-12, 60, 222), 14, 14, IR, .5, round_=8)
        m.beam((-250, 26, 4), (34, -14, 250), 20, 22, 'tr_logs', .95, taper=.8) if 0 else m.beam((-262, 30, 6), (-6, -4, 236), 20, 22, 'tr_logs', .95); m.beam((-6, -4, 236), (44, -10, 262), 24, 24, 'tr_logs', .95)
        m.beam((34, -10, 250), (52, -12, 150), 5, 5, IR, .4); m.bev(0, -52, 70, 84, 32, 150, DP, 5, .6); [m.box(-2, y, 68, 86, y + 7, 152, IR, .5) for y in (-46, 20)]     # the weight box
        m.beam((40, 46, 128), (150, 96, 10), 15, 15, 'tr_logs', .95)
    with Part(m, 'ram'):
        with Tilt(m, (190, -120, 0), 24, 0, 11):
            for s in (-1, 1):
                m.beam((-100, s * 40, 24), (100, s * 40, 24), 12, 12, 'tr_logs', .95); [m.beam((x, s * 44, 24), (x + 4, s * 5, 122), 9, 9, 'tr_logs', .95) for x in (-90, 0, 90)]
                for i in range(9): i in ((2, 3, 7) if s > 0 else (5,)) or m.hull([(-104 + 23 * i + a, s * (y + o), z) for a in (0, 21) for y, z in ((52, 30), (6, 126)) for o in (0, 3)], DP, .8)
                [wheel(m, x, s * 50, 20, 21, 0, 0, 10, 6, 'tr_logs') for x in (-70, 70) if (x, s) != (70, 1)]
            m.beam((-98, 0, 122), (98, 0, 122), 9, 9, 'tr_logs', .95)
            with Tilt(m, (0, 0, 46), 0, -7, 0): m.beam((-120, 0, 0), (118, 0, 0), 24, 24, 'tr_logs', .95, round_=8); m.beam((118, 0, 0), (140, 0, 0), 30, 30, IR, .5, round_=8); m.hull([(140, 14 * math.cos(t), 14 * math.sin(t)) for t in np.arange(6) * 1.047] + [(164, 0, 0)], IR, .5)
            [m.beam((x, 0, 120), (x, 0, 54), 2.4, 2.4, IR, .3) for x in (-60, 60)]
        wheel(m, 276, 10, 4, 21, 30, 82, 10, 6, 'tr_logs')
    for x0, y0, x1, y1, h in ((-150, -62, 120, -42, 17), (-150, 42, 120, 62, 17), (0, -52, 84, 32, 152)): clipbox(m, x0, y0, 0 if h < 99 else 66, x1, y1, h)
    with m.push(190, -120, 0, 24): clipbox(m, -108, -46, 0, 150, 46, 60); clip(m, [(x, y, z) for x in (-104, 104) for y, z in ((-52, 40), (52, 40), (-8, 126), (8, 126))])
    with Part(m, 'shot'): [m.rock((x, y, z), 15, 'tr_duskrock', .7, 16, sq=(1, 1, 1), jit=.06) for x, y, z in ((-200, -110, 11), (-170, -122, 11), (-186, -96, 11), (-184, -108, 33), (-96, -130, 8), (240, 130, 10))]; helmet(m, -140, -104, -1, 50, 1.1, 16, 20); shield(m, -218, -70, -2, 60, 26, 'tr_clothr')
    warbanner(m, -230, 110, 172, 200, 'tr_bansun'); bone(m, -60, -110, 1); model(m, 'dusk_skel_lie', (-20, 110, 1), 120); briar(m, -90, -62, 0, 150, 120, -90, 3); return m
def wolf_den():
    """Ulfgrim's den: a hump of rock 900 x 800, 400 high, with a mouth 250 wide and 180 high towards -y; the cave behind it 480 across, floor z 0 = the ground. The brow has stone teeth. Leaves 600 x 600 in front to the lead"""
    m = M('wolf_den', 1634); m.sky(); r = m.r; n = 24; f = lattice(334); v = voro(334, 170., 170., 150.); v2 = voro(335, 80., 80., 80.)
    LI = [(-30, 1.), (46, 1.05), (110, 1.02), (170, .86), (214, .62), (238, .34), (246, .05)]; LO = [(-90, 1.72), (46, 1.56), (150, 1.42), (240, 1.18), (318, .84), (372, .42), (388, .05)]; I = []; O = []
    for i in range(n + 1):
        a = 2 * math.pi * (i % n) / n; d = A3(math.cos(a), math.sin(a), 0); I.append([]); O.append([])
        for (z0, q0), (z1, q1) in zip(LI, LO):
            p = d * 248 * q0 + A3(0, 0, z0); k = 1 + .09 * v(*p)[0] + .07 * v2(*p)[0]; I[-1].append(tuple(p * [k, k, 1])); p = d * 252 * q1 + A3(0, 0, z1); k = 1 + .15 * v(*p)[0] + .07 * v2(*p)[0] + .10 * float(f(p / 160.)); O[-1].append(tuple(p * [k, k, 1] + A3(0, 0, 26 * v(*p)[0] * (z1 > 100))))
    cells(m, O, I, lambda i, j: i in (16, 17, 18, 19) and j in (0, 1, 2), RK, 2., 36); m.group()
    m.hull([(300 * math.cos(t) * (1 + .05 * math.sin(3 * t)), 300 * math.sin(t), z) for t in np.arange(20) * math.pi / 10 for z in (-90, 0)], {'top': 'tr_scree', 'side': RK}, 1.4); m.hull([(x * k, y, z) for x in (-1, 1) for k, y, z in ((190, -240, -1), (210, -430, -1), (190, -240, -90), (230, -470, -90))], {'top': 'tr_scree', 'side': RK}, 1.4)
    for x, y, z, q in ((-206, -330, 30, 96), (212, -334, 24, 100), (-196, -330, 140, 82), (200, -326, 150, 84), (-90, -352, 232, 80), (6, -360, 256, 84), (104, -350, 236, 80), (-290, -250, 40, 90), (296, -250, 40, 90), (-150, -270, 262, 86), (160, -270, 262, 86)): m.rock((x, y, z), q, RK, 2., sq=(1.05, .9, .95), root=110 if z < 60 else 0)
    for x, L, q in ((-112, 74, 20), (-74, 40, 14), (-44, 62, 17), (52, 54, 16), (84, 34, 12), (116, 82, 21)): m.cyl(x, -372, 196 - L, 226, 1.5, q, 7, RK, 1.)       # the teeth
    for x, y, h, q in ((-128, -410, 44, 22), (132, -408, 36, 20), (-168, 60, 70, 24), (160, -60, 54, 20)): m.cyl(x, y, -6, h, q, 2, 7, RK, 1.)
    with Part(m, 'nest'):                                                    # his bed: branches and cloaks; a chain that he tore out of the wall
        [m.beam((60 * math.cos(t), 120 + 46 * math.sin(t), 4), (78 * math.cos(t + .8), 120 + 60 * math.sin(t + .8), 13 + 5 * (i % 3)), 7, 7, 'tr_bark', .5, round_=5) for i, t in enumerate(np.arange(12) * .5236)]; m.cyl(0, 120, 0, 7, 62, 50, 10, 'tr_thatch', .7); m.hull([(-44, 100, 7), (30, 90, 7), (40, 136, 7), (-30, 144, 7), (-40, 102, 10), (26, 94, 10), (34, 132, 10), (-26, 140, 10)], 'tr_clothr', .8); m.hull([(4, 128, 7), (56, 120, 7), (44, 160, 7), (10, 158, 7), (8, 130, 11), (50, 122, 10), (40, 156, 11)], 'tr_clothb', .8)
        for x, y, a, t in ((-150, 130, 40, 'tr_clothr'), (-172, 96, 60, 'tr_clothb')): shield(m, x, y, 0, a, 20, t)
        helmet(m, -126, 104, 0, 30, 1.1, 10, 30); helmet(m, 128, 120, 0, 200, 1.1); sword(m, -118, 142, 0, 20, 14)
    chain(m, (196, 60, 120), (150, 40, 4), 20, 12, 8) if 0 else None; model(m, 'dusk_cage', (164, 118, 0), 40, .9, 78) if 0 else None
    for x, y in ((-90, 20), (84, 30), (-60, 190), (120, 150), (-150, -80), (60, -200), (-40, -320), (70, -400), (150, -380)): bone(m, x, y, 1)
    model(m, 'dusk_skel_sit', (172, 128, 0), 215); m.prop('lantern', (138, 108, 10)); glow(m, (130, 96, 36), 190, WARM, 1.1, 21); m.dlight((120, 90, 60), 300, '1 0.52 0.22'); glow(m, (0, 90, 150), 170, MOON, 1.4, 21); return m
def coach_wreck():
    """the black coach that did not get there: on its side in the ditch, a wheel lost, the trunks burst open, one lamp still burning. 300 x 240"""
    m = M('coach_wreck', 1635); m.sky(); m.group()
    with Part(m, 'coach'): coach(m, 0, 34, 16, 16, True, 5, -74)
    with Part(m, 'things'):
        wheel(m, 96, -66, 5, 22, 20, 80, 12, 3.4, 'tr_logs'); wheel(m, -92, -40, 19, 20, 60, 14, 12, 3.4, 'tr_logs'); m.beam((92, 60, 6), (176, 84, 4), 5, 5, 'tr_logs', .95); m.beam((176, 84, 4), (206, 70, 2), 5, 5, 'tr_logs', .95)
        for x, y, a, t in ((-44, -72, 24, 1), (22, -84, -16, 0)):
            with m.push(x, y, 0, a): m.bev(-22, -13, 0, 22, 13, 17, 'tr_boards', 1, .4); [m.box(q, -13.6, 0, q + 3, 13.6, 17.6, IR, .3) for q in (-16, 13)]; m.hull([(p, 13 + b, c) for p in (-22, 22) for b, c in ((0, 17), (3, 17), (9, 37), (12, 35))] if t else [(p, b, c) for p in (-22, 22) for b, c in ((-13, 17), (13, 17), (-9, 24), (9, 24))], 'tr_boards', .7); t and m.bev(-18, -10, 14, 16, 10, 20, 'tr_clothb', 3, .4)
        m.hull([(-30, -106, 0), (4, -116, 0), (10, -98, 0), (-22, -92, 0), (-26, -104, 3), (0, -110, 4), (4, -100, 3)], 'tr_clothr', .5); m.box(52, -96, 0, 66, -86, 3, 'tr_books', .3); m.box(60, -110, 0, 70, -98, 2, 'tr_books', .3)
    with Tilt(m, (0, 34, 16), 16, 5, -74): clip(m, [(x, y, z) for x in (-50, 48) for y in (-31, 31) for z in (12, 92)])
    for x, y in ((-44, -72), (22, -84)): clipbox(m, x - 22, y - 14, 0, x + 22, y + 14, 18)
    glow(m, (54, -26, 34), 210); m.dlight((56, -36, 40), 340, '1 0.58 0.28'); m.prop('lantern', (58, -22, 10)); bone(m, 150, 40, 1); [m.rock((x, y, 0), q, RK, .8, root=30) for x, y, q in ((-120, 40, 26), (60, 84, 30), (-60, 100, 24))]; return m
def signpost_dusk():
    """a crooked signpost with three arms, 150 high: a house (local +x), a tower (at 125 degrees), a flame (at 235 degrees), cut into the boards, so that it needs no letters. A lantern hangs on it, garlic, and a raven's perch"""
    m = M('signpost_dusk', 1636); m.sky(); m.group(); limb(m, None, [(0, 0, -44), (2, 1, 40), (-2, 3, 96), (3, 0, 152)], [9, 7, 6, 5], 'tr_bark', .5, n=7, wob=.1); [m.rock((x, y, 2), q, RK, .5, 11) for x, y, q in ((12, 6, 11), (-10, 10, 12), (-6, -13, 10), (9, -11, 9))]
    with Part(m, 'arms'):
        for k, (a, z, L) in enumerate(((0, 126, 62), (125, 108, 56), (235, 90, 58))):
            with Tilt(m, (0, 1, z), a, (-5, 4, -8)[k], 0):
                O = [(2, -8), (L, -8), (L + 13, 0), (L, 8), (2, 8)]; m.hull([(p, q, c) for p, c in O for q in (-1.6, 1.6)], DP, .8)
                for s in (-1, 1):
                    B = lambda *P: m.hull([(p, s * q, c) for p, c in P for q in (1.4, 2.3)], 'tr_basalt', .3)
                    if k == 0: B((32, -5), (44, -5), (44, 1), (32, 1)); B((30, 1), (46, 1), (38, 6.4))
                    if k == 1: B((34, -6), (40, -6), (40, 3), (34, 3)); B((33, 3), (41, 3), (37, 7.6)); B((26, -6), (31, -6), (31, 0), (28.5, 3), (26, 0)); B((43, -6), (48, -6), (48, 0), (45.5, 3), (43, 0))
                    if k == 2: B((38, -6), (32, -1), (36, 7), (41, 2), (44, -2))
    m.beam((2, 0, 144), (8, -24, 150), 3.4, 3.4, 'tr_logs', .95); m.prop('lanternceil', (8, -22, 148)); glow(m, (8, -34, 116), 200); m.dlight((8, -40, 120), 340, '1 0.58 0.28'); garlic(m, -8, -5, 70, 0, False); return m
# ------------------------------------------------------------------------------------------------------------------
ALL = {'dusk_bridge_gate': bridge_gate, 'dusk_bridge_a': bridge_a, 'dusk_bridge_b': bridge_b, 'dusk_bridge_c': bridge_c, 'cliff_wall_a': cliff_wall_a, 'cliff_wall_b': cliff_wall_b, 'cliff_wall_c': cliff_wall_c, 'cliff_arch': cliff_arch, 'cliff_parapet_a': cliff_parapet_a, 'cliff_parapet_b': cliff_parapet_b, 'cliff_shrine': cliff_shrine, 'cliff_tower': cliff_tower, 'cliff_cave': cliff_cave, 'cliff_hut': cliff_hut, 'cliff_gibbet': cliff_gibbet, 'cliff_ledge': cliff_ledge,
       'castle_ext': castle_ext, 'castle_ext_b': castle_ext_b, 'dusk_gate': dusk_gate, 'thorn_gate': thorn_gate, 'harrow_inn': harrow_inn, 'harrow_house_a': harrow_house_a,
       'harrow_house_b': harrow_house_b, 'harrow_house_c': harrow_house_c, 'harrow_house_d': harrow_house_d, 'harrow_church': harrow_church, 'harrow_square': harrow_square, 'harrow_barricade': harrow_barricade,
       'watch_camp': watch_camp, 'vesna_hut': vesna_hut, 'graves_a': graves_a, 'graves_b': graves_b, 'mausoleum': mausoleum, 'statue_angel': statue_angel, 'iron_fence': iron_fence, 'iron_gate': iron_gate,
       'stakes_field_a': stakes_field_a, 'stakes_field_b': stakes_field_b, 'siege_wreck': siege_wreck, 'wolf_den': wolf_den, 'coach_wreck': coach_wreck, 'signpost_dusk': signpost_dusk}
LAMPLIT = ('-bspxhdr', '-extra4', '-dirt', '-dirtdepth', '48', '-dirtscale', '.7')
def make(n, fast=False, out=None):
    from rend import Bsp
    m = ALL[n](); b = build(m, out or OUT, light=('-bspxhdr',) if fast else LAMPLIT); q = Bsp(b); print(f'{n}: {m.nb} brushes, {len(q.f)} faces in {len(q.m)} models, {len(m.ents)} entities, {os.path.getsize(b) // 1024} KB, box {q.m[0]["mn"].round().astype(int).tolist()} {q.m[0]["mx"].round().astype(int).tolist()}', flush=True); return b
if __name__ == '__main__':
    for n in [q for q in sys.argv[1:] if q[0] != '-'] or ALL:
        if '-map' in sys.argv: m = ALL[n](); os.makedirs(OUT, exist_ok=True); m.write(f'{OUT}/{n}.map')
        else: make(n, '-fast' in sys.argv)
