#!/usr/bin/env python3
"""The roads of the three giants (2026-12-27): data/data/giants.txt, read by the server AND the client (shared/sh_giants.qc).
python3 make_routes.py [preview.png]        run again after changing the terrain, the trees or the towns
Two nets over the world. WALK: the ogre and the spirit, over ground that suits an ogre, around props and as few trees as possible.
FLY: the dragon, from one landing place to the next. Nothing comes closer to a town than TOWN allows, nor to a bonfire or an arrival point.
Lines:  N id net x y z      E id net from to length points      P x y z  (the points of the E above it, PSTEP apart)"""
import heapq, math, os, re, sys
import numpy as np
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H + '/../maps']
from trace import terr
import trace
D = H + '/../../../'; ENT = D + 'area_ents/elderfen/'; rng = np.random.default_rng(7)
S = 128; O = -32768; PSTEP = 384; FSTEP = 512
TOWN = [(-1500, -2200, 7200), (-17664, -10240, 4300), (15104, 14080, 4300)]     # Elderfen with the land of the beginners, Dunewatch, Frosthaven
FLYTOWN = [(-1500, -2200, 6200), (-17664, -10240, 4600), (15104, 14080, 4600)]; LANDTOWN = [(x, y, r + 1700) for x, y, r in FLYTOWN]
KEEP = dict(set_bonfire=1100, info_player_start=1500, set_npc=1500, trigger_teleport=1200)
terr(0, 0); G = trace.H[::2, ::2][:512, :512]; n = G.shape[0]
gy, gx = np.gradient(G, S); SL = np.hypot(gx, gy); xs = O + np.arange(n) * S; XX, YY = np.meshgrid(xs, xs)
def spread(A, r, f=np.maximum):                                             # worst value within r cells
    B = A.copy()
    for i in range(-r, r + 1):
        for j in range(-r, r + 1):
            if i * i + j * j <= r * r + 1: B = f(B, np.roll(np.roll(A, i, 0), j, 1))
    return B
TREE = np.zeros_like(G); PROP = np.zeros_like(G, bool); FAR = np.zeros_like(G, bool); KEEPOUT = []
cell = lambda x, y: (int(round((y - O) / S)), int(round((x - O) / S)))
for f in os.listdir(ENT):
    for b in re.findall(r'\{[^{}]*\}', open(ENT + f, encoding='latin1').read()):
        k = dict(re.findall(r'"?(\w+)"?[ \t]+"([^"]*)"', b))
        if 'origin' not in k: continue
        x, y, z = map(float, k['origin'].split()); c = k['classname']; i, j = cell(x, y)
        if not (2 < i < n - 3 and 2 < j < n - 3) or z > 2000 and c == 'set_npc': continue
        if c.startswith('misc_tree'): TREE[i, j] += 1
        elif c == 'set_prop': PROP |= (XX - x) ** 2 + (YY - y) ** 2 < 420 ** 2
        elif c in KEEP: KEEPOUT.append((x, y, KEEP[c]))
def closer(L): M = np.zeros_like(G, bool); [M.__ior__((XX - x) ** 2 + (YY - y) ** 2 < r * r) for x, y, r in L]; return M
NO = closer(TOWN) | closer(KEEPOUT); EDGE = (XX < -29200) | (XX > 26000) | (YY < -26000) | (YY > 29500)
sl = spread(SL, 1); deep = -spread(-G, 1, np.maximum) < -150                 # may wade, not swim: water stands at about 0
dep = spread(-G, 1) > 150; tr = TREE + sum(np.roll(np.roll(TREE, i, 0), j, 1) for i in (-1, 0, 1) for j in (-1, 0, 1) if i or j) * .5
BLOCK = NO | EDGE | PROP | dep | (sl > .62); COST = 1 + np.clip(sl - .15, 0, 1) * 9 + tr * 1.6 + (G < 0) * 2.0
print('open to walk: %.0f%%' % (100 * (~BLOCK).mean()))
lab = np.zeros_like(BLOCK, int); cur = 0
for i0, j0 in zip(*np.nonzero(~BLOCK)):                                     # connected pieces
    if lab[i0, j0]: continue
    cur += 1; st = [(i0, j0)]; lab[i0, j0] = cur
    while st:
        i, j = st.pop()
        for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            p, q = i + a, j + b
            if 0 <= p < n and 0 <= q < n and not BLOCK[p, q] and not lab[p, q]: lab[p, q] = cur; st.append((p, q))
sz = np.bincount(lab.ravel()); sz[0] = 0; big = int(sz.argmax()); print('pieces', sorted(sz.tolist())[-6:])
OK = lab == big
room = ~spread(~OK, 3) & (tr < .6) & (sl < .30) & (G > 20)
def dijkstra(src, limit=130):
    dist = {src: 0.}; prev = {}; Q = [(0., src)]; done = set()
    while Q:
        d, u = heapq.heappop(Q)
        if u in done: continue
        done.add(u); i, j = u
        for a in (-1, 0, 1):
            for b in (-1, 0, 1):
                if not (a or b): continue
                p, q = i + a, j + b
                if not (0 <= p < n and 0 <= q < n) or not OK[p, q]: continue
                e = d + math.hypot(a, b) * (COST[i, j] + COST[p, q]) / 2 + abs(G[p, q] - G[i, j]) / S * 1.5
                if e < dist.get((p, q), 1e9) and e < limit * 2.2: dist[p, q] = e; prev[p, q] = u; heapq.heappush(Q, (e, (p, q)))
    return dist, prev
def smooth(P, step, it=24, chk=True):
    P = np.array(P, float); Q = P.copy()
    for _ in range(it):
        R = Q.copy(); R[1:-1] = Q[1:-1] * .5 + (Q[:-2] + Q[2:]) * .25
        if chk:
            for k in range(1, len(R) - 1):
                i, j = cell(*R[k])
                if BLOCK[i, j]: R[k] = Q[k]
        Q = R
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(Q, axis=0).T))]; m = max(2, int(round(d[-1] / step)) + 1); t = np.linspace(0, d[-1], m)
    return np.c_[np.interp(t, d, Q[:, 0]), np.interp(t, d, Q[:, 1])], d[-1]
NODES = []; EDGES = []
# ---- on foot
C = [(i, j) for i, j in zip(*np.nonzero(room))]; rng.shuffle(C); W = []
for i, j in C:
    x, y = xs[j], xs[i]
    if all((x - a) ** 2 + (y - b) ** 2 > 4300 ** 2 for a, b in W): W.append((float(x), float(y)))
base = len(NODES); NODES += [(0, x, y, terr(x, y)) for x, y in W]; have = set()
for a, (x, y) in enumerate(W):
    dist, prev = dijkstra(cell(x, y)); cand = sorted((dist[cell(*W[b])], b) for b in range(len(W)) if b != a and cell(*W[b]) in dist)
    for d, b in cand[:4]:
        if (min(a, b), max(a, b)) in have: continue
        u = cell(*W[b]); L = [u]
        while u in prev: u = prev[u]; L.append(u)
        if any(math.hypot(xs[j] - W[c][0], xs[i] - W[c][1]) < 1300 for i, j in L for c in range(len(W)) if c not in (a, b)): continue     # passes another one: take that way
        P, ln = smooth([(xs[j], xs[i]) for i, j in reversed(L)], PSTEP)
        if len(P) > 64: continue
        have.add((min(a, b), max(a, b))); EDGES.append((0, base + a, base + b, ln, [(px, py, terr(px, py)) for px, py in P]))
# ---- on the wing: level places without trees, straight flights in a slight bow, FLYH above the highest ground under them
FLYH = 1050; near = closer(LANDTOWN) | closer(KEEPOUT) | EDGE; lvl = spread(SL, 3); trees = np.zeros_like(G)
for i in range(-3, 4):
    for j in range(-3, 4): trees += np.roll(np.roll(TREE, i, 0), j, 1)
flat = ~near & ~spread(PROP, 2) & (lvl < .34) & (trees < 1) & (-spread(-G, 3) > 30); C = [(i, j) for i, j in zip(*np.nonzero(flat))]; C.sort(key=lambda c: lvl[c]); F = []
for i, j in C:
    x, y = xs[j], xs[i]
    if all((x - a) ** 2 + (y - b) ** 2 > 6500 ** 2 for a, b in F): F.append((float(x), float(y)))
base = len(NODES); NODES += [(1, x, y, terr(x, y)) for x, y in F]; have = set()
def flight(a, b, bow):
    x0, y0 = F[a]; x1, y1 = F[b]; L = math.hypot(x1 - x0, y1 - y0); m = max(8, int(round(L * 1.03 / FSTEP))); t = np.linspace(0, 1, m + 1); w = np.sin(t * math.pi) * bow * L
    X = x0 + (x1 - x0) * t - (y1 - y0) / L * w; Y = y0 + (y1 - y0) * t + (x1 - x0) / L * w
    if any((px - q) ** 2 + (py - r) ** 2 < s * s for px, py in zip(X, Y) for q, r, s in FLYTOWN): return None
    if X.min() < -29500 or X.max() > 26500 or Y.min() < -26500 or Y.max() > 30000: return None
    g = np.array([max(terr(px + u, py + v) for u in (-400, 0, 400) for v in (-400, 0, 400)) for px, py in zip(X, Y)]); g = np.maximum(g, 0)
    z = g + FLYH
    for _ in range(8): z = np.maximum(z, np.convolve(np.pad(z, 2, 'edge'), np.ones(5) / 5, 'valid'))
    s = t * L; up = np.clip(np.minimum(s, L - s) / 2600, 0, 1); up = up * up * (3 - 2 * up); ends = terr(x0, y0) * (1 - t) + terr(x1, y1) * t
    z = ends * (1 - up) + z * up; lo = g * np.clip(np.minimum(s, L - s) / 900 - .3, 0, 1); z = np.maximum(z, lo + 60 * (up > 0) * np.clip(np.minimum(s, L - s) / 700, 0, 1)); z[0], z[-1] = terr(x0, y0), terr(x1, y1)
    ln = float(np.sqrt(np.diff(X) ** 2 + np.diff(Y) ** 2 + np.diff(z) ** 2).sum()); return list(zip(X, Y, z)), ln
for a in range(len(F)):
    order = sorted((math.hypot(F[a][0] - F[b][0], F[a][1] - F[b][1]), b) for b in range(len(F)) if b != a); k = 0
    for d, b in order:
        if k >= 5 or d > 24000: break
        k += 1
        if (min(a, b), max(a, b)) in have: continue
        for bow in (.10, -.10, .18, -.18, .28, -.28, .4, -.4):
            q = flight(a, b, bow)
            if q and len(q[0]) <= 64: have.add((min(a, b), max(a, b))); EDGES.append((1, base + a, base + b, q[1], q[0])); break
# ---- every place must be reachable from every other one
def comp(net):
    ids = [i for i, q in enumerate(NODES) if q[0] == net]; nb = {i: [] for i in ids}
    for t, a, b, *_ in EDGES:
        if t == net: nb[a].append(b); nb[b].append(a)
    seen = set(); out = []
    for i in ids:
        if i in seen: continue
        st = [i]; c = {i}
        while st:
            for v in nb[st.pop()]:
                if v not in c: c.add(v); st.append(v)
        seen |= c; out.append(c)
    return sorted(out, key=len)[::-1], nb
use = set()
for net in (0, 1): c, nb = comp(net); print('net', net, 'pieces', [len(q) for q in c]); use |= c[0]
idx = {o: i for i, o in enumerate(sorted(use))}; E2 = [e for e in EDGES if e[1] in idx and e[2] in idx]
out = ['// made by dev/tools/giants/make_routes.py']; np_ = 0
for o in sorted(use): t, x, y, z = NODES[o]; out.append(f'N {idx[o]} {t} {round(x)} {round(y)} {round(z)}')
for i, (t, a, b, ln, P) in enumerate(E2):
    out.append(f'E {i} {t} {idx[a]} {idx[b]} {round(ln)} {len(P)}'); np_ += len(P); out += ['P %d %d %d' % (round(x), round(y), round(z)) for x, y, z in P]
open(D + 'data/giants.txt', 'w', newline='\n').write('\n'.join(out) + '\n')
def towns(P): return min(math.hypot(x - a, y - b) - r for x, y, z in P for a, b, r in TOWN)
tt = lambda net: [e for e in E2 if e[0] == net]
for net in (0, 1):
    q = tt(net); L = [e[3] for e in q]; print('net', net, len(q), 'ways, length', round(min(L)), '-', round(max(L)), 'points', sum(len(e[4]) for e in q), 'closest to a town circle', round(min(towns(e[4]) for e in q)))
q = [abs(b[2] - a[2]) / max(1, math.hypot(b[0] - a[0], b[1] - a[1])) for e in tt(0) for a, b in zip(e[4], e[4][1:])]; print('steepest walk %.2f, share over .5: %.1f%%' % (max(q), 100 * np.mean(np.array(q) > .5)))
hit = sum(1 for e in tt(0) for x, y, z in e[4] if TREE[cell(x, y)] > 0); print('path points in a cell with a tree', hit)
print('nodes', len(use), 'edges', len(E2), 'points', np_)
if len(sys.argv) > 1:
    from PIL import Image, ImageDraw
    I = Image.open('/tmp/world.png').convert('RGB'); d = ImageDraw.Draw(I); u = lambda x, y: ((x + 32768) / 64, 1024 - (y + 32768) / 64)
    for x, y, r in TOWN: a, b = u(x, y); d.ellipse((a - r / 64, b - r / 64, a + r / 64, b + r / 64), outline=(255, 255, 0))
    for t, a, b, ln, P in E2: d.line([u(x, y) for x, y, z in P], fill=(255, 160, 255) if t else (0, 255, 255), width=1 + (not t))
    for o in use: a, b = u(*NODES[o][1:3]); d.ellipse((a - 4, b - 4, a + 4, b + 4), fill=(255, 0, 200) if NODES[o][0] else (255, 255, 255))
    I.save(sys.argv[1])
