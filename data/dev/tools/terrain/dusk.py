#!/usr/bin/env python3
"""The Duskmarch: the land between the old world's east coast and Castle Dracula (2026-12-28).
python3 dusk.py shape      heights only -> <work>/H.npy, preview <work>/shape.png
python3 dusk.py            heights, paint, light -> maps/world blocks: rewrites world.pk3 (blocks 01_00, 01_01) and writes world3.pk3
Only sections inside the working window below change, and old land only where W_NEW (the blend) is above 0: everything else stays byte for byte.
DUSK_OLD: a folder with the world.pk3 / world2.pk3 from before the Duskmarch (git show 6a8f351a:data/world.pk3), needed so that the old land is only blended once.
Places: PLACE / PADS. The mountain: C, the road up it: spiral(t). DUSK_WORK sets the work folder."""
import sys, os, math, struct, zipfile, re, pickle
import numpy as np, cv2
from scipy.ndimage import gaussian_filter as gf, distance_transform_edt as edt, map_coordinates as mc
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE + '/../grass'); sys.dont_write_bytecode = True
DATA = os.path.normpath(HERE + '/../../..'); WORK = os.environ.get('DUSK_WORK', '/home/claude/dusk/land'); os.makedirs(WORK, exist_ok=True)
S = 64; SX0, SX1, SY0, SY1 = 19, 63, 0, 29                                      # sections of the window
X0, Y0 = SX0 * 1024, SY0 * 1024; NX, NY = (SX1 - SX0 + 1) * 16 + 1, (SY1 - SY0 + 1) * 16 + 1
XX, YY = np.meshgrid(X0 + S * np.arange(NX, dtype=np.float32), Y0 + S * np.arange(NY, dtype=np.float32))
smooth = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((v - a) / (b - a), 0, 1))
def noise(scale, seed, octv=4, gain=.5, ridge=False):
    """value noise, features `scale` units, about -1..1"""
    r = np.random.default_rng(seed); o = np.zeros((NY, NX), np.float32); a = 1; t = 0
    for k in range(octv):
        s = scale / 2 ** k / S
        if s < 1.5: break
        n, m = int(NY / s) + 6, int(NX / s) + 6; g = r.uniform(-1, 1, (n, m)).astype(np.float32); ox, oy = r.uniform(0, 1, 2)
        gy, gx = np.meshgrid(np.arange(NY) / s + 1 + oy, np.arange(NX) / s + 1 + ox, indexing='ij'); v = np.clip(mc(g, [gy, gx], order=3, mode='nearest') * 1.4, -1, 1)
        o += a * (1 - 2 * np.abs(v) if ridge else v); t += a; a *= gain
    return o / t
def curve(P, step=48, it=4):
    """a smooth line through the points (corner cutting), resampled evenly"""
    P = np.array(P, float)
    for _ in range(it): Q = np.repeat(P, 2, 0)[1:-1]; Q[0::2] = P[:-1] * .75 + P[1:] * .25; Q[1::2] = P[:-1] * .25 + P[1:] * .75; P = np.vstack([P[:1], Q[0:], P[-1:]])
    L = np.r_[0, np.cumsum(np.hypot(*np.diff(P[:, :2], axis=0).T))]; t = np.linspace(0, L[-1], int(L[-1] / step) + 1); return np.stack([np.interp(t, L, P[:, i]) for i in range(P.shape[1])], 1)
def near(P):
    """distance of every vertex to the line, and the index of the nearest point"""
    from scipy.spatial import cKDTree
    d, i = cKDTree(P[:, :2]).query(np.stack([XX.ravel(), YY.ravel()], 1)); return d.reshape(XX.shape).astype(np.float32), i.reshape(XX.shape)
at = lambda A, x, y: float(mc(A, [[(y - Y0) / S], [(x - X0) / S]], order=1, mode='nearest')[0])
R = lambda x, y: np.hypot(XX - x, YY - y)
# ---------------------------------------------------------------- where things are
PLACE = dict(watch=(27200, 7900), thorn=(30300, 8200), rest=(35500, 11400), den=(39000, 12600), harrow=(43600, 6200), church=(45100, 7600), inn=(42500, 5500), mere=(50500, 6500),
             vesna=(48650, 5580), stakes=(40000, 20000), karel=(40300, 21600), foot=(54597, 14379))
HUT = (49388, 5949, -63.4, 48534, 5812)                                                                                 # Vesna's hut on its stilts (yaw), and where she fights: on the bank at the end of the causeway
COAST = [(25000, 5000), (27000, 4400), (29500, 4300), (31500, 3100), (35000, 2500), (40000, 2000), (45000, 1900), (50500, 1800), (55500, 2700), (59400, 5200), (61300, 9000), (62400, 14000), (62800, 19500), (62000, 25000),
         (58600, 27700), (53000, 28100), (47500, 27000), (43500, 27800), (38500, 27700), (34000, 25400), (32000, 20800), (31100, 16500), (30400, 13800), (28800, 12500), (26600, 12300), (25000, 12200)]
# the road from the old world to the foot of the mountain, and its branches
ROAD = [(20500, 3300), (20760, 4300), (20950, 5400), (21450, 6700), (22600, 7450), (24000, 7560), (25200, 7420), (26300, 7760), (27200, 7900), (28200, 7720), (29200, 7860), (30300, 8200), (31500, 8180), (32700, 7760),
        (33800, 8150), (34700, 9250), (35900, 9500), (37000, 8650), (38300, 8000), (39700, 7900), (40900, 7000), (42100, 6250), (43600, 6200), (45000, 6050), (46300, 5250), (47500, 4350), (49500, 3950), (51600, 3950),
        (53200, 4550), (54050, 6000), (54200, 7900), (53700, 9700), (54150, 11600), (54420, 13200), (54597, 14379)]
SIDE = dict(rest=[(35900, 9500), (35750, 10300), (35500, 11400)], den=[(37000, 8650), (37550, 10000), (38500, 11100), (39000, 12600)], church=[(43600, 6200), (44400, 6900), (45100, 7600)],
            stakes=[(43600, 6200), (43700, 8000), (43150, 9900), (43500, 11900), (42700, 13900), (41300, 15700), (40700, 17800), (40000, 20000), (40300, 21600)],
            east=[(40000, 20000), (42600, 19300), (45000, 18100), (47000, 16400), (49300, 15000), (51800, 14700), (54597, 14379)], north=[(40300, 21600), (41500, 23300), (43700, 24100)],
            inn=[(42100, 6250), (42350, 5850), (42500, 5500)], mere=[(47500, 4350), (47900, 5000), (48300, 5400), (48650, 5580)])
PADS = [('watch', 470, 160), ('thorn', 330, 180), ('rest', 620, 260), ('den', 520, 320), ('harrow', 1150, 700), ('church', 330, 420), ('inn', 480, 420), ('karel', 720, 600), ('foot', 560, 400), ('vesna', 430, 380)]
# ---------------------------------------------------------------- the mountain
C = (55500., 19500.); TOP = 3600.; YAW = math.radians(20)                                                                # the castle: plateau, faces west-south-west
ZT = [(-100, 220), (-46, 1130), (-24, 1130), (40, 2130), (60, 2130), (116, 2980), (144, 2980), (193, 3600), (205, 3600)]     # height of the road by angle, level where a bridge stands
CHASM = [(-35, 860, 'a'), (50, 880, 'b'), (130, 960, 'c')]                                                              # angle, width along the road, bridge
BAY = [(-76, 5, 250), (-12, 5.5, 470), (22, 5, 150), (100, 5, 330), (152, 5, 160)]
HOLLOW = (82, 450, 900)                                                                                                 # angle, half width, depth: a hollow in the wall for the cave behind the fall                              # wider places of the ledge: angle, half width in degrees, how much
def rz(a):
    """radius and height of the middle of the road at angle a (degrees, -100 .. 200)"""
    a = np.asarray(a, float); u = np.clip((a + 100) / 300, 0, 1); f = np.linspace(-130, 230, 721); z = np.interp(f, *zip(*ZT)); z = gf(z, 3.2, mode='nearest')
    r = 5250 - 2100 * u ** .92 + smooth(0, .06, u) * smooth(1, .9, u) * (150 * np.sin(a * .105 + .6) + 95 * np.sin(a * .231 + 2.))
    return r, np.interp(a, f, z)
def spiral(a): r, z = rz(a); t = np.radians(a); return np.stack([C[0] + r * np.cos(t), C[1] + r * np.sin(t), z], -1)
def bridge(k):
    """middle, yaw and height of a bridge: a straight line between the two edges of its chasm"""
    a, w, n = CHASM[k]; r, z = rz(a); q = math.degrees(w / 2 / float(r)); p0, p1 = spiral(a - q), spiral(a + q); return (p0 + p1) / 2, math.degrees(math.atan2(p1[1] - p0[1], p1[0] - p0[0])), n
castle = lambda x, y=0: np.array([C[0] + x * math.cos(YAW) - y * math.sin(YAW), C[1] + x * math.sin(YAW) + y * math.cos(YAW)])   # a place in the castle's own coordinates (work/PROPS.md)
GATE0 = castle(-1840); LAND = spiral(200.)[:2]                       # west gate of the castle, landing at the end of the road
def mountain(ground):
    dx, dy = XX - C[0], YY - C[1]; r = np.hypot(dx, dy); a = np.degrees(np.arctan2(dy, dx)); a = np.where(a < -160, a + 360, a)       # -160 .. 200
    rp = r - 195 * smooth(17, 9, np.abs((np.degrees(np.arctan2(dy, dx)) - 200 + 180) % 360 - 180))                    # the plateau reaches further out where the gate stands
    rr, zr = rz(np.clip(a, -100, 200)); d = r - rr; N1 = noise(1500, 901, 4, .55); N2 = noise(620, 902, 4, .6, True); N3 = noise(300, 903, 2)
    bay = sum(w * (1 - smooth(.45, 1, np.abs(a - q) / h)) for q, h, w in BAY); hw = 178.
    wall = zr + np.interp(np.maximum(-d - hw, 0), [0, 30, 130, 210, 420, 9000], [0, 60, 430, 640, 860, 860 + 8580 * 1.0])            # the wall above the road, steep first, then broken slopes
    wall += smooth(150, 700, -d - hw) * (N2 * 210 + N1 * 120)
    inner = np.minimum(wall, np.interp(rp, [0, 1935, 1960, 2125, 2465, 9000], [TOP, TOP, TOP - 50, TOP - 690, TOP - 900, TOP - 900 - 6600 * .8]) + smooth(2125, 2560, r) * N2 * 160 + smooth(2300, 2900, r) * 700)
    inner = np.where(rp < 1935, TOP, inner); e = np.maximum(d - hw - bay, 0)
    drop = zr - np.interp(e, [0, 40, 150, 330, 700, 9000], [0, 90, 500, 1080, 1560, 1560 + 8300 * 1.05]) + smooth(100, 500, e) * (N2 * 190 + N1 * 110)
    j = smooth(176, 197, a + N1 * 9) * smooth(120, 420, e); drop = drop * (1 - j) + np.minimum(drop, zr - np.interp(e, [0, 40, 150, 330, 700, 1300, 9000], [0, 90, 500, 1350, 2400, 3150, 3700])) * j   # the end of the road stands over the hollow
    q, w, dp = HOLLOW; s = (a - q) * math.pi / 180 * r; k = np.interp(np.maximum(np.abs(s) - w, -(d + dp)), [-70, 0], [0, 1]); inner = np.where((d > -dp - 200) & (np.abs(s) < w + 200), np.minimum(inner, float(rz(q)[1]) + 6 + k * 1e4 * (k > 0) * np.where(k < 1, k * .06, 1)), inner)
    h = np.where(d < -hw, inner, np.where(d > hw + bay, drop, zr))
    # the gorge under the last bridge: the end of the road stands on a ridge of its own
    g = smooth(146, 163, a) * (1 - 0); gi, go = 1935. + r - rp, rr - hw; mid = (gi + go) / 2; q = np.abs(r - mid) / np.maximum((go - gi) / 2, 1); gd = np.interp(a, [146, 160, 176, 200], [2900, 2500, 1950, 1500])
    gz = gd + np.clip((q - .42) / .58, 0, 1) ** 1.6 * (TOP - gd) + N2 * 60 * (q < .8); inside = (r > gi) & (r < go) & (a > 146); h = np.where(inside, np.minimum(h, h * (1 - g) + np.minimum(gz, h) * g), h)
    # under the castle, towards Harrow: one sheer wall and a hollow full of fallen rock
    sheer = np.interp(rp + (N1 * 60 + N2 * 70) * smooth(1960, 2160, rp), [0, 1935, 1960, 2120, 2320, 2580, 3060, 4400, 9000], [TOP, TOP, TOP - 80, TOP - 1500, TOP - 2350, 760, 470, 230, 150]) + smooth(2160, 2760, rp) * (N2 * 90 + N3 * 40)
    sheer = np.where(rp < 1935, TOP, sheer); b_ = (a + 104 + 2.2 * N1 + 1.2 * N2) * math.pi / 180 * r; k = np.interp(b_, [-55, 55], [1, 0]) * (a < -100)                                     # 1 in the sector without a road
    h = h * (1 - k) + sheer * k
    e2 = np.where(a < -100, (a + 160) * math.pi / 180 * r, 1e9)                                                       # the ridge at the end of the road falls off over there
    side = spiral(200.)[2] - np.interp(e2, [0, 40, 140, 300, 520, 800], [0, 120, 900, 1900, 2700, 4200]); ring = (np.abs(r - float(rz(200.)[0])) < 178 + 60) & (a < -100); h = np.where(ring, np.maximum(h, side), h)
    # chasms across the road
    for q, w, n in CHASM:
        s = (a - q) * math.pi / 180 * rr; b = np.abs(s) + N3 * 18; z0 = float(rz(q)[1]); R0 = float(rz(q)[0]); dep = min(z0 - 60, 1500); wid = w / 2 + np.maximum(np.abs(d) - 300, 0) * np.where(d > 0, .34, -.42) * 1.; wid = np.maximum(wid, 30)
        cut = z0 - dep * (1 - smooth(wid * .52, wid, b)) ; back = smooth(-1050, -620, d); cut = np.where(b < wid, cut, 1e9); cut = cut + (1 - back) * 1e4; h = np.minimum(h, np.where(d > -1050, cut, 1e9))
    for q, w, n in CHASM:                                                                                             # and a crack from there up to the foot of the castle: nobody walks round the bridge
        s = (a - q) * math.pi / 180 * r + N1 * 90 * smooth(-700, -1100, d); h = h - np.interp(np.abs(s), [75, 215], [1, 0]) * 560 * (d < -560) * (r > 2120)
    # the road itself lies level across, away from the chasms
    b = np.min([np.abs((a - q) * math.pi / 180 * rr) - w / 2 for q, w, n in CHASM], 0); flat = (np.abs(d) < hw) & (b > 0) & (a > -100) & (a < 200); h = np.where(flat, zr, h)
    out = smooth(9000, 7600, r); m = np.maximum(h, ground); return np.where(r < 9000, ground * (1 - out) + m * out, ground), r, a, d
def shape():
    import grass_bake as gb; old, _ = gb.load_sections(gb.DataFS(os.environ.get('DUSK_OLD', DATA)), 'world', 1024); H0 = np.full((NY, NX), 0., np.float32); HAVE = np.zeros((NY, NX), bool)
    for (sx, sy), s in old.items():
        if SX0 <= sx <= 26 and SY0 <= sy <= SY1: j, i = (sy - SY0) * 16, (sx - SX0) * 16; H0[j:j + 17, i:i + 17] = s.heights; HAVE[j:j + 17, i:i + 17] = 1
    poly = np.zeros((NY * 2, NX * 2), np.uint8); P = curve(COAST + COAST[:1], 120, 3); cv2.fillPoly(poly, [np.round(np.stack([(P[:, 0] - X0) / S * 2, (P[:, 1] - Y0) / S * 2], 1)).astype(np.int32)], 1); poly = poly[::2, ::2] > 0
    sd = (edt(poly) - edt(~poly)) * S + noise(2100, 11, 4) * 420 + noise(500, 12, 2) * 90; sd = cv2.resize(sd.astype(np.float32), None, fx=4, fy=4, interpolation=cv2.INTER_CUBIC) > 0; sd = (edt(sd) - edt(~sd)).astype(np.float32) * S / 4; sd = cv2.resize(sd, (NX, NY), interpolation=cv2.INTER_AREA)
    n1, n2, n3 = noise(2600, 21), noise(900, 22), noise(3400, 23, 3); rid = noise(1900, 24, 4, .55, True)
    # hills and valleys: the same erosion that made the old world (sp.c, see gen1.py); rain runs to the lake and to the sea
    rim = smooth(150, 1300, sd) * (1 - smooth(1700, 4200, sd)); wall = np.exp(-((XX - (28300 + 500 * n3)) / 3300) ** 2) * smooth(14200, 12200, YY)
    wood = 1 - smooth(3900, 6200, R(35800, 8800)); st = 1 - smooth(3300, 5900, R(*PLACE['stakes'])); hills = np.exp(-((YY - 14700 - 500 * n3) / 2100) ** 2) * smooth(33000, 36500, XX) * smooth(53500, 49000, XX); har = 1 - smooth(1500, 3200, R(*PLACE['harrow']))
    east = smooth(52000, 58000, XX) * smooth(12500, 9000, YY); U = .55 + .35 * n1 + .25 * rid; U = U + rim * (2.3 + 1.5 * rid + .9 * n1) + wall * 4.6 * (1 + .4 * rid) + hills * (2.5 + 1.3 * rid) + wood * .25 + east * .8; U = U * (1 - .72 * st) * (1 - .75 * har) * (1 - .55 * wood); U = np.maximum(U, .1)
    mx, my = PLACE['mere']; q = np.hypot((XX - mx) / 2250, (YY - my) / 1560); q += noise(1300, 31, 3) * .13
    n = NX - 1; pad = lambda A, v: np.pad(A[:, :n], ((0, n - NY), (0, 0)), constant_values=v); fx = pad(((sd < 0) | (q < 1.03)).astype(np.uint8), 1); u = pad(U, 0).astype(np.float32); tal = pad(.85 + .3 * np.clip(noise(1600, 51), -1, 1) + .5 * np.clip(rim + wall + hills, 0, 1), 1).astype(np.float32); h = np.where(fx > 0, 6, 60 + 30 * pad(n2, 0)).astype(np.float32)
    h = erode(h, u, fx, tal); h = np.vstack([h, h[:1]])[:NY]; h = np.hstack([h, h[:, -1:]]).astype(np.float32); print('eroded', np.percentile(h[sd > 0], [5, 25, 50, 75, 95, 100]).round())
    h = h + st * (190 + 40 * n2 + 50 * n1) + (1 - st) * smooth(300, 1500, sd) * 40
    # land falls to the lake
    low = 1 - smooth(1.0, 2.6, q); h = h * (1 - low) + low * np.minimum(h, 28 + 60 * smooth(1., 2.2, q)); h = np.where(q < 1.08, h * smooth(.93, 1.08, q) + (1 - smooth(.93, 1.08, q)) * (-30 - 150 * smooth(1., .45, q)), h)
    for x, y, r in ((50500, 6700, 220), (51750, 7150, 150), (49250, 7300, 130), (51600, 5700, 110)): h = np.maximum(h, 18 + 14 * noise(200, 33, 1) - 70 * smooth(r * .7, r * 1.9, R(x, y)) - 400 * smooth(r * 1.8, r * 2.6, R(x, y)))
    h = h * (1 - har * .8) + har * .8 * 215; ch = np.exp(-(R(*PLACE['church']) / 560) ** 2); h += ch * 170
    # sea
    sea = np.interp(sd, [-900, -450, -60, 5, 75, 170, 330, 9e5], [0, -60, -46, -36, 215, 470, 660, 900]) + np.where(sd > 330, 9e5, 0); h = np.minimum(h, sea + smooth(40, 200, sd) * n2 * 60); h = np.maximum(h, np.interp(sd, [-1e5, 5, 75, 170, 260, 900, 1700, 2600, 1e5], [-1e4, -40, 210, 430, 450, 400, 230, -1e4, -1e4]) + smooth(100, 250, sd) * 40 * n2)      # cliffs all round, also where a valley comes down
    h, mr, ma, md = mountain(h)
    # old land: blend where the two meet
    band = smooth(4200, 5400, YY) * smooth(12900, 11600, YY); w = smooth(23700, 25700, XX + 260 * n2) * band; w = np.maximum(w, smooth(27000, 27600, XX)); w = np.where((XX > 25600) & (sd > -300) & (H0 < 6), 1, w); w = np.where(HAVE, w, 1); w = gf(w.astype(np.float32), 1.5); w = np.where(HAVE & (XX < 23000), 0, w)
    h = H0 * (1 - w) + h * w
    # flat places
    guard = ~((mr < 7000) & (ma > -103) & (md < -170)); zs = {}
    for n, r, f in PADS:
        x, y = PLACE[n]; z = float(np.median(h[R(x, y) < r * .8])); z = {'watch': 118, 'thorn': 150, 'foot': 220, 'harrow': 215, 'inn': 205, 'vesna': 5}.get(n, z); zs[n] = z; k = (1 - smooth(r, r + f, R(x, y) + 40 * n2)) * guard; h = h * (1 - k) + z * k
    a, b = np.array(PLACE['vesna'], float), np.array(HUT[:2]); u = (b - a) / np.hypot(*(b - a)); s = (XX - a[0]) * u[0] + (YY - a[1]) * u[1]; t = np.abs((XX - a[0]) * u[1] - (YY - a[1]) * u[0]); k = smooth(150, 260, s) * smooth(1500, 1150, s) * smooth(430, 250, t); h = np.minimum(h, h * (1 - k) + np.minimum(h, -46) * k)
    # the canyon of the pass
    P = curve(ROAD); cx = P[:, 0]; hw = np.interp(cx, [22500, 24500, 26300, 26900, 27500, 28100, 29700, 30300, 30900, 31900, 33000], [1300, 520, 360, 560, 560, 330, 300, 262, 300, 620, 1500]); d, i = near(P); fl = np.interp(cx, [22500, 24400, 27200, 30300, 32500], [200, 150, 118, 150, 170])
    e = d - hw[i] - 70 * n2 * (np.abs(XX - 30300) > 500); can = fl[i] + np.interp(np.maximum(e, 0), [0, 40, 170, 330, 900, 3000], [0, 70, 460, 700, 1100, 3600]); k = smooth(22900, 24400, XX) * smooth(33000, 32000, XX) * smooth(12500, 11800, YY); h = np.where(e < 3000, h * (1 - k) + np.minimum(h, can) * k, h)
    k2 = np.exp(-((XX - 30300) / 620) ** 2) * (e > 0) * (YY < 12500); h = np.maximum(h, np.minimum(can, 150 + np.interp(np.maximum(e, 0), [0, 130, 300, 5000], [0, 400, 620, 700])) * ((k2 > .35) & (e < 1300)) + -1e4 * ((k2 <= .35) | (e >= 1300)))        # walls at the Thorn Gate
    # crags on the crest of the range: the pass stays the only way
    for L in ([(29600, 14300), (30500, 12700), (30150, 11300), (30550, 10300), (30300, 9200), (30330, 8420)], [(30280, 7990), (30050, 7000), (30600, 5800), (30100, 4600), (30500, 2700)]):
        d, i = near(curve(L)); lo = -gf(-np.minimum(h, gf(h, 3)), 1.); h = np.maximum(h, np.where(d < 300, lo, -1e4) + np.interp(d + 25 * n2, [110, 230], [1, 0]) * (900 + 130 * rid) * (sd > 60)) + 420 * np.interp(d, [100, 200], [1, 0]) * (sd > 60)
    # roads
    rd = np.full((NY, NX), 1e6, np.float32); LINES = {}
    def lay(P, half, fall, z0=None, z1=None, lim=.21, it=500, keep=0):
        nonlocal h, rd
        G = gf(h, 2.5); z = np.array([at(G, *p) for p in P]); n = len(z); z = gf(z, 7, mode='nearest')
        if z0 is not None: z[0] = z0
        if z1 is not None: z[-1] = z1
        st = lim * np.hypot(*np.diff(P, axis=0).T)
        for _ in range(it):
            a, b = z[0], z[-1]; z[1:] = np.clip(z[1:], z[:-1] - st, z[:-1] + st); z[:-1] = np.clip(z[:-1], z[1:] - st, z[1:] + st); z[1:-1] = .5 * z[1:-1] + .25 * (z[2:] + z[:-2])
            if z0 is not None: z[0] = a
            if z1 is not None: z[-1] = b
        z = np.maximum(z, 5); d, i = near(P); d = d + 22 * noise(260, 41, 1); k = (1 - smooth(half, half + fall, d)) * guard; h = h * (1 - k) + z[i] * k; rd = np.minimum(rd, d); LN = np.c_[P, z]; return LN
    a0, a1 = [int(np.argmin(np.abs(P[:, 0] - x) + np.abs(P[:, 1] - y))) for x, y in ((20500, 3300), (54597, 14379))]
    LINES['road'] = lay(P, 92, 300, z0=at(H0, 20500, 3300), z1=220)
    for n, L in SIDE.items(): Q = curve(L); LINES[n] = lay(Q, 62 if n not in ('east', 'stakes') else 80, 240, z0=at(h, *L[0]), z1=at(h, *L[-1]) if n != 'mere' else 5)
    # the start of the climb: the road runs on into the spiral
    A = np.arange(-100, 200.1, .5); SP = spiral(A); LINES['spiral'] = SP
    ds, _ = near(SP); rd = np.where((mr < 7000) & (ds < 400), np.minimum(rd, ds), rd)
    h = np.where(HAVE & (w <= 0) & (rd > 420), H0, h)
    h = np.clip(h, -2000, 6000).astype(np.float32)
    g = dict(h=h, H0=H0, HAVE=HAVE, sd=sd.astype(np.float32), rd=rd, w=w, mr=mr.astype(np.float32), ma=ma.astype(np.float32), md=md.astype(np.float32), q=q.astype(np.float32), n1=n1, n2=n2, rid=rid)
    np.savez(WORK + '/shape.npz', **g); pickle.dump(dict(LINES=LINES, zs=zs, bridges=[bridge(k) for k in range(3)]), open(WORK + '/lines.pkl', 'wb')); return g
def erode(h, u, fx, tal):
    import ctypes; L = ctypes.CDLL(WORK + '/sp.so'); F = lambda a: a.ctypes.data_as(ctypes.c_void_p); from scipy.ndimage import zoom; f4 = ctypes.c_float         # gcc -O3 -march=native -ffast-math -shared -fPIC -o sp.so sp.c -lm
    def run(k, it, h): s = slice(k // 2, None, k); a, f, w, t = [np.ascontiguousarray(q[s, s]) for q in (h, fx, u, tal)]; w = (w * S * k).astype(np.float32); L.sp(F(a), F(w), F(f), F(t), a.shape[0], f4(S * k), f4(.33), f4(1.), f4(.6), it, 7); return a
    for k, it in ((4, 200), (2, 70), (1, 40)): a = run(k, it, h); h = np.where(fx, h, zoom(a, k, order=1) if k > 1 else a).astype(np.float32)
    L.thermal(F(h), F(np.ascontiguousarray(fx)), F(np.ascontiguousarray(tal * 1.05).astype(np.float32)), h.shape[0], f4(S), 12); return h
def shade(h, fn, k=1):
    gy, gx = np.gradient(h, S); n = np.dstack([-gx, -gy, np.ones_like(h)]); n /= np.linalg.norm(n, axis=2, keepdims=True); l = np.clip(n @ np.array([-.6, .5, .62]), 0, 1); t = np.clip(h / 3600, 0, 1)[..., None]
    c = (np.array([70, 92, 66]) * (1 - t) + np.array([200, 190, 190]) * t) * (.25 + .95 * l[..., None]); c[h < 4] = (120, 20, 30); c = c.clip(0, 255).astype(np.uint8)[::-1].copy()
    if k != 1: c = cv2.resize(c, None, fx=k, fy=k, interpolation=cv2.INTER_LINEAR)
    for n_, (x, y) in PLACE.items(): p = (int((x - X0) / S * k), int((NY - 1 - (y - Y0) / S) * k)); cv2.circle(c, p, 3, (255, 230, 60), -1); cv2.putText(c, n_, (p[0] + 5, p[1] + 4), 0, .42, (255, 255, 160), 1)
    cv2.imwrite(fn, c[..., ::-1])
def slopes(h):
    """steepness of every quad: its flatter and its steeper triangle, split like the engine does it"""
    a, b, c, d = h[:-1, :-1], h[:-1, 1:], h[1:, :-1], h[1:, 1:]; q = np.abs(a - d) < np.abs(b - c)
    s1 = np.where(q, np.hypot(b - a, d - b), np.hypot(b - a, c - a)); s2 = np.where(q, np.hypot(d - c, c - a), np.hypot(d - c, d - b)); return np.minimum(s1, s2) / S, np.maximum(s1, s2) / S
def flood(h, start, stop=None, goal=None, strict=False):
    """where a player gets on foot from start: a floor steeper than 1.02 (45 degrees) can't be climbed in any direction, only slid down. goal: gives the way there instead.
    strict: both triangles of a quad must be good (for the ways that have to work); otherwise one is enough (for the ways that must not)"""
    from collections import deque; lo, hi = slopes(h); G = goal.tolist() if goal is not None else None; ok = ((hi < .95) if strict else (lo < 1.05)); M = (h[:-1, :-1] + h[1:, 1:] + h[1:, :-1] + h[:-1, 1:]) / 4; n, m = M.shape
    i, j = int((start[1] - Y0) // S), int((start[0] - X0) // S); V = np.full((n, m), -1).tolist(); V[i][j] = i * m + j; Q = deque([(i, j)]); H = M.tolist(); ok = ok.tolist(); B = stop.tolist() if stop is not None else None
    while Q:
        i, j = Q.popleft(); z = H[i][j]
        if G and G[i][j]:
            W = [(i, j)]
            while V[i][j] != i * m + j: i, j = divmod(V[i][j], m); W.append((i, j))
            return W[::-1]
        for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)) if strict else ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            p, q = i + a, j + b
            if 0 <= p < n and 0 <= q < m and V[p][q] < 0 and ((ok[p][q] and H[p][q] < z + 125) or H[p][q] < z - 1) and not (B and B[p][q]): V[p][q] = i * m + j; Q.append((p, q))
    return [] if G else np.array(V) >= 0
def leak(g, start, goal, stop=None, name=''):
    W = flood(g['h'], start, stop, goal); print(name, 'closed' if not W else 'OPEN: ' + ' '.join(f"({int(XX[i, j])},{int(YY[i, j])},{int(g['h'][i, j])}|a{g['ma'][i, j]:.0f} d{g['md'][i, j]:.0f})" for i, j in W[::max(1, len(W) // 26)])); return not W
def check(g):
    h = g['h']; g8 = (np.abs(XX - 30300) < 100) & (np.abs(YY - 8200) < 420); f = lambda M, x, y: bool(M[int((y - Y0) // S), int((x - X0) // S)])
    leak(g, (20500, 3300), (XX > 31800) & (h > 6) & (g['sd'] > 400), g8, 'round the Thorn Gate:'); B = flood(h, (31800, 8180), None, None, True); print('reached on foot:', {n: f(B, *p) for n, p in PLACE.items() if n not in ('mere',)})
    for k, (q, w, n) in enumerate(CHASM):
        r_, z_ = rz(q); D = math.degrees(w / 2 / float(r_)); s, e = spiral(q - D - 4)[:2], spiral(q + D + 4)[:2]; goal = (np.hypot(XX - e[0], YY - e[1]) < 200) & (h > z_ - 60); leak(g, (54597, 14379), goal, None, f'past bridge {n}:'); W = flood(h, spiral(CHASM[k - 1][0] + math.degrees(CHASM[k - 1][1] / 2 / float(rz(CHASM[k - 1][0])[0])) + 3)[:2] if k else (54597, 14379), None, np.hypot(XX - s[0], YY - s[1]) < 100, True); print('  the road before it', 'is walkable' if W else 'IS CUT')
    leak(g, (54597, 14379), g['mr'] < 1750, None, 'the castle without the last bridge:'); W = flood(h, spiral(142)[:2], None, np.hypot(XX - LAND[0], YY - LAND[1]) < 100, True); print('  the road to the landing', 'is walkable' if W else 'IS CUT'); return B
if __name__ == '__main__':
    g = shape(); shade(g['h'], WORK + '/shape.png', 2); print('heights', g['h'].min(), g['h'].max()); print([(n, np.round(p).tolist(), round(y, 1)) for p, y, n in (bridge(k) for k in range(3))], LAND, GATE0)
    check(g)
    if 'shape' not in sys.argv: import dusk_paint; dusk_paint.run(g)
