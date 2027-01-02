"""The battlefields of the War Games (2026-12-29): maps/wg_ring.hmp (Deathmatch, the Ashen Ring), maps/wg_banners.hmp (Capture the Flag,
Bannerfell) and maps/wg_vale.hmp (Conquest, Oldoak Vale, 2027-01-02). Writes data/wargames.pk3 (the maps) and textures/tremor_field_height.png, tremor_field_mask.png (heights and grass for the shaders).
python wargames.py            needs numpy, scipy, opencv-python, Pillow

Both are worlds of their own, with nothing in world.hmp and nothing in its pictures: the shaders read tremor_field_* instead of tremor_grass_* while the cvar
tremor_field is 1 (client/cl_wargames.qc). One pair of pictures holds every battlefield: FO is the corner of their common sheet, FN its size in height texels
(64 units each). It must match FIELD in glsl/terrain.glsl, tremor_grass.glsl and tremor_water.glsl. Taken: ring x -12288..-4096, vale x -3072..3072 (y -55296..-43008), banners x 3072..13312.
Rules: server/sv_wargames.qc. Where the middles are: "middle" in WG_Table, sh_wargames.qc."""
import os, sys, struct, zipfile, tempfile, shutil, subprocess, numpy as np, cv2
from scipy.ndimage import gaussian_filter as gf
HERE = os.path.dirname(os.path.abspath(__file__)); DATA = os.path.normpath(os.path.join(HERE, '../../..')); sys.path.insert(0, os.path.join(HERE, '../grass')); import grass_bake as gb
S = 64; FO = (-16384, -57344); FN = (512, 256)
smooth = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((v - a) / (b - a), 0, 1))
def noise(shape, scale, seed, octv=4):
    r = np.random.default_rng(seed); o = 0; w = 0
    for k in range(octv):
        s = scale / 2 ** k / S; n = r.standard_normal((int(shape[0] / s) + 6, int(shape[1] / s) + 6)).astype(np.float32); a = .5 ** k
        yy, xx = np.mgrid[0:shape[0], 0:shape[1]].astype(np.float32); o = o + a * cv2.remap(n, xx / s + 2, yy / s + 2, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT); w += a
    return o / w
def brushes(path):
    """the collision the engine really uses (BSPX BRUSHLIST, model 0): [mins, maxs, planes]. Many pieces have nothing solid in their bsp tree, only here: the watch camp,
    wrecks, stakes, barricades, graves. Without it points to walk on and places to start ended up inside a palisade (2027-01-02)"""
    d = open(path, 'rb').read(); e = max(sum(struct.unpack_from('<ii', d, 4 + 8 * i)) for i in range(15)); i = d.find(b'BSPX', e); out = []
    if i < 0: return out
    for k in range(struct.unpack_from('<I', d, i + 4)[0]):
        nm, o, ln = struct.unpack_from('<24sII', d, i + 8 + 32 * k)
        if nm.strip(b'\0') != b'BRUSHLIST': continue
        end = o + ln
        while o < end:
            ver, model, nb, npl = struct.unpack_from('<4I', d, o); o += 16
            for _ in range(nb):
                b = struct.unpack_from('<6fhH', d, o); o += 28; P = np.frombuffer(d, '<f4', b[7] * 4, o).reshape(-1, 4).astype(float); o += 16 * b[7]
                if model == 0 and b[6] in (-2, -8): out.append((np.array(b[:3]), np.array(b[3:6]), P))
    return out
class Arena:
    def __init__(s, name, title, cx, cy, nx, ny, sym):
        s.name, s.title, s.c, s.n, s.sym = name, title, (cx, cy), (nx, ny), sym; s.props = []; s.ents = []; s.pads = []
        s.x = np.arange(nx * 16 + 1) * S - nx * 512.; s.y = np.arange(ny * 16 + 1) * S - ny * 512.; s.X, s.Y = np.meshgrid(s.x, s.y)
    def prop(s, model, x, y, yaw=0, pad=0, sink=0, twin=None):
        """pad: radius of level ground under it"""
        for q in ((0, 1) if (s.sym if twin is None else twin) else (0,)):
            m = -1 if q else 1; s.props.append((model, x * m, y * m, (yaw + 180 * q) % 360, sink))
            if pad: s.pads.append((x * m, y * m, pad))
    def level(s):
        for x, y, r in s.pads:
            d = np.hypot(s.X - x, s.Y - y); z = s.h[d < r * .7].mean(); w = 1 - smooth(r, r + 330, d); s.h = s.h * (1 - w) + z * w
        s.h = s.h.astype(np.float32)
    def z(s, x, y):
        i, j = (x - s.x[0]) / S, (y - s.y[0]) / S; a, b = int(i), int(j); u, v = i - a, j - b; h = s.h; return float((h[b, a] * (1 - u) + h[b, a + 1] * u) * (1 - v) + (h[b + 1, a] * (1 - u) + h[b + 1, a + 1] * u) * v)
    def ent(s, cls, x, y, z=0, yaw=0, **k): s.ents.append((cls, x, y, s.z(x, y) + z, yaw, k))
    def scatter(s, seed, n, ok, gap=170):
        r = np.random.default_rng(seed); P = []
        for _ in range(n * 60):
            if len(P) >= n: break
            x, y = r.uniform(s.x[4], s.x[-5]), r.uniform(s.y[4], s.y[-5])
            if not ok(x, y) or any(np.hypot(x - a, y - b) < gap for a, b, *_ in P) or any(np.hypot(x - a, y - b) < s.foot(m) for m, a, b, *_ in s.props if m.startswith('bsps')): continue
            P.append((x, y, r.uniform(0, 360), r.random()))
            if s.sym: P.append((-x, -y, P[-1][2] + 180, P[-1][3]))
        return P
    def foot(s, m):
        b = s.bsp(m); return max(abs(b.mins[0]), abs(b.mins[1]), b.maxs[0], b.maxs[1]) * 1.02 + 40
    _b = {}
    def bsp(s, m):
        if m not in s._b: s._b[m] = gb.BSP29(open(os.path.join(DATA, m), 'rb').read())
        return s._b[m]
    _br = {}; _rd = {}
    def hits(s, P, lo=(-16, -16, 0), hi=(16, 16, 56)):
        """which of these places (feet) a body of this size can't be at: the engine's own test, brush by brush"""
        o = np.zeros(len(P), bool); lo, hi = np.array(lo, float), np.array(hi, float)
        for m, x, y, yaw, sink in s.props:
            if not m.startswith('bsps'): continue
            if m not in s._br: s._br[m] = brushes(os.path.join(DATA, m))
            B = s._br[m]
            if not B: continue
            if m not in s._rd: s._rd[m] = max(np.hypot(max(-q[0][0], q[1][0]), max(-q[0][1], q[1][1])) for q in B) + 24
            I = np.where((np.abs(P[:, 0] - x) < s._rd[m]) & (np.abs(P[:, 1] - y) < s._rd[m]) & ~o)[0]
            if not len(I): continue
            a = np.radians(0 if 'rocks1' in m else yaw); d = P[I] - np.array([x, y, s.z(x, y) - sink]); l = np.stack([d[:, 0] * np.cos(a) + d[:, 1] * np.sin(a), -d[:, 0] * np.sin(a) + d[:, 1] * np.cos(a), d[:, 2]], 1)
            for bl, bh, pl in B:
                i = np.where(~o[I] & ((l + hi > bl) & (l + lo < bh)).all(1))[0]
                if not len(i): continue
                n = pl[:, :3]; off = np.where(n < 0, hi, lo); o[I[i[((l[i] @ n.T + (n * off).sum(1) - pl[:, 3]) < -.03).all(1)]]] = True
        return o
    def solid(s, P):
        """which of the points lie inside a building or a rock"""
        o = np.zeros(len(P), bool)
        for m, x, y, yaw, sink in s.props:
            if not m.startswith('bsps'): continue
            b = s.bsp(m); a = np.radians(0 if 'rocks1' in m else yaw); d = P - np.array([x, y, s.z(x, y) - sink]); l = np.stack([d[:, 0] * np.cos(a) + d[:, 1] * np.sin(a), -d[:, 0] * np.sin(a) + d[:, 1] * np.cos(a), d[:, 2]], 1)
            i = ((l >= np.array(b.mins)) & (l <= np.array(b.maxs))).all(1)
            if i.any(): o[i] |= np.asarray(b.contents(l[i])) == -2
        return o | s.hits(P, (-.5, -.5, -.5), (.5, .5, .5))
    def free(s, x, y, r=22, h=(24, 60, 84)):
        z = s.z(x, y)
        if s.hits(np.array([(x, y, z + 20.)]), (-r, -r, 0), (r, r, 60))[0]: return False
        a = np.arange(8) * np.pi / 4; return not s.solid(np.array([(x + q * r * np.cos(t), y + q * r * np.sin(t), z + k) for t in a for q in (0, 1) for k in h])).any()
    def open_(s, x, y):
        """under the open sky and on ground that isn't steep"""
        z = s.z(x, y); return not s.solid(np.array([(x, y, z + k) for k in range(24, 420, 24)])).any() and max(abs(s.z(x + a, y + b) - z) for a, b in ((40, 0), (-40, 0), (0, 40), (0, -40))) < 34
    def nestle(s, m, x, y, yaw, z):
        """A piece that is a shell, made to lean on a mountain (the waterfall): the land is brought up into its rock from behind and from the sides, and kept below
        its surface. z: its origin. Behind it the mountain goes on, to the sides it falls away"""
        b = s.bsp(m); a = np.radians(yaw); dx, dy = s.X - x, s.Y - y; lx, ly = dx * np.cos(a) + dy * np.sin(a), -dx * np.sin(a) + dy * np.cos(a); R = (np.abs(lx) < 1500) & (np.abs(ly) < 1500); zz = np.arange(b.mins[2], b.maxs[2], 12.)
        def col(px, py):
            c = np.asarray(b.contents(np.stack([np.repeat(px, len(zz)), np.repeat(py, len(zz)), np.tile(zz, len(px))], 1))).reshape(len(px), -1) == -2; h = c.any(1); return np.where(h, zz[c.argmax(1)], np.nan), np.where(h, zz[len(zz) - 1 - c[:, ::-1].argmax(1)], np.nan)
        px, py = lx[R], ly[R]; lo, hi = [], []
        for ox in (-44, 0, 44):
            for oy in (-44, 0, 44): l, t = col(px + ox, py + oy); lo.append(l); hi.append(t)
        import warnings
        with warnings.catch_warnings(): warnings.simplefilter('ignore'); bottom, top = np.nanmedian(lo, 0), np.nanmin(hi, 0)
        full = np.sum(~np.isnan(lo), 0) >= 5; want = np.minimum(bottom + 60, top - 26) + z; f = np.where(full)[0]; h = s.h[R].copy(); out = np.where(~full)[0]; h[f] = np.minimum(np.maximum(h[f], want[f]), np.maximum(want[f], top[f] - 26 + z))
        u, v = px[f][None] - px[out][:, None], py[f][None] - py[out][:, None]; d = np.hypot(u, v); back = np.clip(-v / np.maximum(d, 1), 0, 1); h[out] = np.maximum(h[out], (want[f][None] - np.maximum(d - 40, 0) * (1.15 - .95 * back)).max(1)); s.h[R] = h
        run = 1 - smooth(190, 360, np.abs(lx)); run = run * smooth(-270, -350, ly) * (ly > -1150); s.h = np.where(run > 0, np.minimum(s.h, s.h * (1 - run) + (-17) * run), s.h)      # its water runs on into the river, no shelf in front
    def walk(s, start, inside, st=16):
        """everywhere one can walk to from start: steps of 18, a body 32 wide and 56 tall, over the ground and whatever stands on it. s.walked(x, y) tells"""
        x0, y0 = s.x[2], s.y[2]; nx, ny = int((s.x[-3] - x0) / st), int((s.y[-3] - y0) / st); X, Y = np.meshgrid(x0 + np.arange(nx) * st, y0 + np.arange(ny) * st)
        i, j = (X - s.x[0]) / S, (Y - s.y[0]) / S; a, b = i.astype(int), j.astype(int); u, v = i - a, j - b; h = s.h; G = (h[b, a] * (1 - u) + h[b, a + 1] * u) * (1 - v) + (h[b + 1, a] * (1 - u) + h[b + 1, a + 1] * u) * v
        ok = np.ones(G.shape, bool) & inside(X, Y); tree = np.zeros(G.shape, bool)
        for e in s.ents:
            if e[0] == 'misc_deadtree': t = e[5]['rad'] + 16; tree |= (np.abs(X - e[1]) < t) & (np.abs(Y - e[2]) < t)
        ok &= ~tree; H = np.full(G.shape, np.nan); j0, i0 = int(round((start[1] - y0) / st)), int(round((start[0] - x0) / st)); H[j0, i0] = G[j0, i0]; fr = np.array([(j0, i0)])
        while len(fr):
            C = np.concatenate([fr + d for d in ((1, 0), (-1, 0), (0, 1), (0, -1))]); z = np.tile(H[fr[:, 0], fr[:, 1]], 4); g = (C >= 0).all(1) & (C[:, 0] < ny) & (C[:, 1] < nx); C, z = C[g], z[g]; g = ok[C[:, 0], C[:, 1]] & np.isnan(H[C[:, 0], C[:, 1]]); C, z = C[g], z[g]
            _, q = np.unique(C[:, 0] * nx + C[:, 1], return_index=True); C, z = C[q], z[q]
            if not len(C): break
            x, y, gr = X[C[:, 0], C[:, 1]], Y[C[:, 0], C[:, 1]], G[C[:, 0], C[:, 1]]; at = np.full(len(C), np.nan)
            for up in (18, 14, 10, 6, 2, -4, -10, -16, -24, -34, -46):      # lifted by a step, then down to what carries
                t = np.where(np.isnan(at))[0]
                if not len(t): break
                f = np.maximum(z[t] + up, gr[t]); f = np.where(gr[t] > z[t] + 42, np.nan, f); k = ~np.isnan(f); t, f = t[k], f[k]; P = np.stack([x[t], y[t], f + .5], 1); stuck = s.hits(P); carry = (f <= gr[t] + .1) | s.hits(P - [0, 0, 7]); w = ~stuck & carry; at[t[w]] = f[w]
            k = ~np.isnan(at); H[C[k, 0], C[k, 1]] = at[k]; fr = C[k]
        s.H, s.Hat, s.Hg = H, (x0, y0, st), G; return H
    def walked(s, x, y, z=None):
        x0, y0, st = s.Hat; j, i = int(round((y - y0) / st)), int(round((x - x0) / st)); h = s.H[max(0, j - 1):j + 2, max(0, i - 1):i + 2]; return np.isfinite(h).sum() >= 6
    def line(s, a, b):
        """a straight walk from a to b (x, y), with a little room beside it"""
        x0, y0, st = s.Hat; n = int(np.hypot(b[0] - a[0], b[1] - a[1]) // 8) + 2; t = np.linspace(0, 1, n); u = np.array([b[1] - a[1], a[0] - b[0]], float); u /= max(np.hypot(*u), 1); last = None
        for side in (0, 7, -7):
            x, y = a[0] + (b[0] - a[0]) * t + u[0] * side, a[1] + (b[1] - a[1]) * t + u[1] * side; j, i = np.rint((y - y0) / st).astype(int), np.rint((x - x0) / st).astype(int)
            if (j < 0).any() or (i < 0).any() or (j >= s.H.shape[0]).any() or (i >= s.H.shape[1]).any(): return False
            h = s.H[j, i]
            if not np.isfinite(h).all() or (np.abs(np.diff(h)) > 40).any() or (np.diff(h) > 19).any(): return False
        return True
    def net(s, start, inside, reach=365, most=12):
        """joins the info_wgnode points by walks that are possible both ways, takes out what can't be reached and adds points through gates and gaps, so that it is
        one net. Written into the points ("links"): server/sv_wgbots.qc only looks for links itself where there are none"""
        from collections import deque
        s.walk(start, inside); x0, y0, st = s.Hat; N = [[e[1], e[2], e[3] - 24] for e in s.ents if e[0] == 'info_wgnode']; at = lambda x, y: s.H[int(round((y - y0) / st)), int(round((x - x0) / st))]; N = [n for n in N if s.walked(n[0], n[1]) and abs(at(n[0], n[1]) - n[2]) < 60]; had = len(N)
        ok = lambda a, b: np.hypot(a[0] - b[0], a[1] - b[1]) < reach and s.line(a, b) and s.line(b, a)
        L = [set() for _ in N]
        def join(i):
            for k in sorted((k for k in range(len(N)) if k != i), key=lambda k: np.hypot(N[k][0] - N[i][0], N[k][1] - N[i][1])):
                if np.hypot(N[k][0] - N[i][0], N[k][1] - N[i][1]) >= reach: break
                if k not in L[i] and ok(N[i], N[k]): L[i].add(k); L[k].add(i)
        for i in range(len(N)): join(i)
        def parts():
            c = [-1] * len(N); q = 0
            for i in range(len(N)):
                if c[i] >= 0: continue
                c[i] = q; d = deque([i])
                while d:
                    for k in L[d[0]]:
                        if c[k] < 0: c[k] = q; d.append(k)
                    d.popleft()
                q += 1
            return np.array(c)
        def route(a, goal):
            """over the walkable cells from a to the first cell where goal is true"""
            A = tuple(int(round(v)) for v in ((a[1] - y0) / st, (a[0] - x0) / st)); was = {A: None}; d = deque([A]); H = s.H; G = s.Hg
            while d:
                c = d.popleft()
                if goal[c]: 
                    o = [c]
                    while was[o[-1]] is not None: o.append(was[o[-1]])
                    return [(x0 + i * st, y0 + j * st) for j, i in o[::-1]]
                for dj, di in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
                    k = (c[0] + dj, c[1] + di)
                    if k in was or not (1 <= k[0] < H.shape[0] - 1 and 1 <= k[1] < H.shape[1] - 1) or not np.isfinite(H[k[0] - 1:k[0] + 2, k[1] - 1:k[1] + 2]).all() or abs(H[k] - H[c]) > 18 or H[k] - G[k] > 120: continue
                    was[k] = c; d.append(k)
        for _ in range(60):
            c = parts(); big = np.bincount(c).argmax(); rest = [i for i in range(len(N)) if c[i] != big]
            if not rest: break
            goal = np.zeros(s.H.shape, bool)
            for i in np.where(c == big)[0]: goal[int(round((N[i][1] - y0) / st)), int(round((N[i][0] - x0) / st))] = True
            i = rest[0]; R = route(N[i], goal)
            if not R: kill = {k for k in range(len(N)) if c[k] == c[i]}
            else:
                cur, k = N[i], 0; kill = set()
                while k < len(R) - 1:                         # as far as one can see along the way, then a new point
                    f = max((q for q in range(k + 1, min(len(R), k + 24)) if ok(cur, R[q])), default=k + 1); n = [R[f][0], R[f][1], at(*R[f])]; near = [q for q in range(len(N)) if np.hypot(N[q][0] - n[0], N[q][1] - n[1]) < 20]
                    if near: w_ = near[0]
                    else: N.append(n); L.append(set()); w_ = len(N) - 1; join(w_)
                    p_ = next(q for q in range(len(N)) if N[q] is cur) if any(q is cur for q in N) else None
                    if p_ is not None and p_ != w_: L[p_].add(w_); L[w_].add(p_)
                    cur, k = N[w_], f
            if kill:
                keep = [q for q in range(len(N)) if q not in kill]; m = {q: n for n, q in enumerate(keep)}; N = [N[q] for q in keep]; L = [{m[z] for z in L[q] if z in m} for q in keep]
        D = [{k for k in l} for l in L]
        for i in range(len(N)):                               # no more than twelve each, the nearest in every direction first
            if len(L[i]) <= most: continue
            o = sorted(L[i], key=lambda k: np.hypot(N[k][0] - N[i][0], N[k][1] - N[i][1])); a = [np.arctan2(N[k][1] - N[i][1], N[k][0] - N[i][0]) for k in o]; t = []
            for k, v in zip(o, a):
                if len(t) < most and all(abs((v - v2 + np.pi) % (2 * np.pi) - np.pi) > .5 for _, v2 in t): t.append((k, v))
            D[i] = {k for k, _ in t} | set([k for k in o if k not in [q for q, _ in t]][:most - len(t)])
        for back in (0, 1):                                   # from the first to all, and from all to the first
            seen = {0}; d = [0]; to = [set(l) if not back else {k for k in range(len(N)) if i in D[k]} for i, l in enumerate(D)]
            while d:
                for k in to[d.pop()] - seen: seen.add(k); d.append(k)
            assert len(seen) == len(N), 'the net has holes'
        bad = []
        def sees(x, y, z=None): return s.walked(x, y) and np.isfinite(at(x, y)) and (z is None or abs(at(x, y) - z) < 50) and any(np.hypot(n[0] - x, n[1] - y) < reach and s.line((x, y), n) for n in N)
        J, I = np.where(np.isfinite(s.H) & (np.abs(s.H - s.Hg) < 2)); moved = []
        for q, e in enumerate(s.ents):                        # whoever starts somewhere sees a point of the net from there, and isn't shut in below a mound
            if e[0] != 'info_player_start' or sees(e[1], e[2], s.z(e[1], e[2])): continue
            d = np.hypot(x0 + I * st - e[1], y0 + J * st - e[2])
            for k in np.argsort(d)[:4000]:
                x, y = x0 + I[k] * st, y0 + J[k] * st
                if s.free(x, y, 34) and sees(x, y) and all(np.hypot(x - o[1], y - o[2]) > 60 for o in s.ents if o is not e and o[0] in ('info_player_start', 'misc_deadtree')): s.ents[q] = (e[0], x, y, float(s.z(x, y)) + 30., *e[4:]); moved.append((round(e[1]), round(e[2]), 'to', round(x), round(y))); break
            else: bad.append(e)
        s.ents = [e for e in s.ents if e[0] != 'info_wgnode' and not any(e is q for q in bad)]
        for n, l in zip(N, D): s.ents.append(('info_wgnode', n[0], n[1], n[2] + 24, 0, {'links': ' '.join(str(k + 1) for k in sorted(l))}))
        print('  net:', had, 'points, now', len(N), 'in', len(set(parts())), 'piece(s), links', sum(map(len, D)), ', starts moved', moved, ', taken out', [(round(e[1]), round(e[2]), e[5].get('spawnloc')) for e in bad]); return N, D
    def nodes(s, inside, step=224):
        """where fighters without a player find their way: points one can stand on"""
        n = 0; hx = np.arange(0, s.x[-1], step); gx = np.r_[-hx[:0:-1], hx]; hy = np.arange(0, s.y[-1], step); gy = np.r_[-hy[:0:-1], hy]
        for y in gy:
            for x in gx:
                if not inside(x, y): continue
                for dx, dy in ((0, 0), (60, 0), (-60, 0), (0, 60), (0, -60)):
                    if s.free(x + dx, y + dy, 34) and all(np.hypot(x + dx - e[1], y + dy - e[2]) > 60 for e in s.ents if e[0] == 'misc_deadtree'): s.ent('info_wgnode', x + dx, y + dy, 24); n += 1; break
        return n
    def paint(s, W):
        """W(mx, my, height, slope, fine noise): layers in order {name: weight}"""
        n, m = s.n; u = np.array([(q + k / 63) * 16 for q in range(n) for k in range(64)], np.float32); v = np.array([(q + k / 63) * 16 for q in range(m) for k in range(64)], np.float32); mx, my = np.meshgrid(u, v)
        F = lambda A, i=cv2.INTER_LINEAR: cv2.remap(np.asarray(A, np.float32), mx, my, i, borderMode=cv2.BORDER_REPLICATE); r = np.random.default_rng(77); base = gf(r.standard_normal((512, 512)).astype(np.float32), 1., mode='wrap'); base /= base.std()
        fine = lambda sc, k: cv2.remap(np.roll(base, (k * 37, k * 91), (0, 1)), ((mx * S / sc + k * 13.7) % 511).astype(np.float32), ((my * S / sc + k * 5.3) % 511).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP)
        f = (fine(150, 1), fine(48, 2), fine(420, 3)); gy, gx = np.gradient(s.h, S); w = {}
        for name, a in W(F(s.X), F(s.Y), F(s.h), F(np.hypot(gx, gy)), f):
            a = np.clip(a, 0, 1)
            for k in w: w[k] = w[k] * (1 - a)
            w[name] = w.get(name, 0) + a
        ao = 0
        for s_, a in ((2, .10), (6, .14), (16, .13)): ao = ao + a * np.tanh((s.h - gf(s.h, s_)) / (s_ * 42))
        L = np.clip(F(np.clip(.82 + ao * 1.15, .52, .96), cv2.INTER_CUBIC) + f[1] * .012, .42, 1); nm = list(w); A = np.stack([w[k] * np.ones_like(L) for k in nm]); s.sec = {}
        for j in range(m):
            for i in range(n):
                b = (slice(j * 64, j * 64 + 64), slice(i * 64, i * 64 + 64)); t = A[(slice(None),) + b]; sc = t.mean((1, 2)) + .35 * t.max((1, 2)) * (t.max((1, 2)) > .35); top = [q for q in np.argsort(-sc)[:4] if t[q].max() > .03]; W4 = t[top]; W4 = W4 / np.maximum(W4.sum(0), 1e-3)
                while len(top) < 4: top.append(None); W4 = np.concatenate([W4, np.zeros((1, 64, 64))])
                z = np.rint(W4 * 255).astype(int)[[1, 2, 3, 0]]; tex = [nm[top[q]] if top[q] is not None else '' for q in (1, 2, 3, 0)]; z[2] = np.minimum(z[2], 255 - z[0] - z[1]).clip(0); mix = np.stack([z[2], z[1], z[0], np.rint(L[b] * 255).astype(int)], -1).clip(0, 255).astype(np.uint8); ht = s.h[j * 16:j * 16 + 17, i * 16:i * 16 + 17]
                o = struct.pack('<I', 1) + b''.join(q.encode().ljust(32, b'\0') for q in tex) + mix.tobytes() + ht.astype('<f4').tobytes() + struct.pack('<HHfffiiiii', 0, 0, 4., float(ht.min()), float(ht.max()), 0, 0, 0, 0, 0); assert len(o) == 17708; s.sec[(s.c[0] // 1024 - n // 2 + i, s.c[1] // 1024 - m // 2 + j)] = o
    def files(s):
        F = {}
        for bx, by in sorted({(k[0] // 16, k[1] // 16) for k in s.sec}):
            off = [0] * 256; body = b''
            for k in sorted(s.sec, key=lambda k: (k[1], k[0])):
                if (k[0] // 16, k[1] // 16) == (bx, by): off[k[0] % 16 + k[1] % 16 * 16] = 1032 + len(body); body += s.sec[k]
            F['maps/%s/block_%02x_%02x.hms' % (s.name, bx & 255, by & 255)] = b'HMMS' + struct.pack('<I', 1 | 0x80000000) + struct.pack('<256I', *off) + body
        a, b = min(k[0] for k in s.sec), min(k[1] for k in s.sec)
        t = f'''{{
classname "worldspawn"
message "{s.title}"
_sky "skyworld"
_skyrotate 1
_skyaxis "0 0 1"
_skyautorotate 1
_fog 0.02
_maxdrawdist 0
_culldistance 16384
_drawdist 16384
_segmentsize 1024
_minxsegment {a}
_minysegment {b}
_maxxsegment {a + s.n[0]}
_maxysegment {b + s.n[1]}
_seed "4"
_exterior solid
_defaultgroundtexture "cliff"
_defaultgroundheight "0"
_defaultwatertexture "water"
_defaultwaterheight "4"
_wateralpha "0.6"
}}
'''
        E = [('set_prop' if m.startswith('bsps') else 'misc_model', x, y, s.z(x, y) - sink, yaw, dict(model=m)) for m, x, y, yaw, sink in s.props] + s.ents
        for c, x, y, z, yaw, k in E: t += '{\nclassname "%s"\norigin "%.0f %.0f %.0f"\nangles "0 %.0f 0"\n%s}\n' % (c, x + s.c[0], y + s.c[1], z, yaw % 360, ''.join('%s "%s"\n' % q for q in k.items()))
        F['maps/%s.hmp' % s.name] = t.encode(); return F
def ring():
    s = Arena('wg_ring', 'The Ashen Ring', -8192, -49152, 8, 8, False); r = np.hypot(s.X, s.Y); a = np.arctan2(s.Y, s.X)
    edge = 1760 + 90 * np.sin(a * 3 + 1) + 60 * np.sin(a * 5 + 2); n1, n2 = noise(s.X.shape, 900, 3), noise(s.X.shape, 1500, 4)
    s.h = 130 + 26 * n1 + 52 * (1 - smooth(430, 760, r)) + 46 * np.exp(-((r - 1080) / 170) ** 2) * smooth(-.3, .5, np.sin(a * 4 + .7)) + smooth(edge, edge + 820, r) * (900 + 330 * n2) + 260 * smooth(2500, 3900, r)
    P = s.prop; P('bsps/stonering.bsp', 0, 0, 20, 470); P('bsps/sr_ruins.bsp', -980, 640, 30, 600); P('bsps/barrow.bsp', 1010, -560, 150, 520); P('bsps/obelisk.bsp', 820, 900, 0, 500); P('bsps/basalt1.bsp', -640, -1060, 40, 360); P('bsps/basalt1.bsp', 260, -1330, 200, 340); P('bsps/stones1.bsp', 60, 1330, 0, 190); P('bsps/crag_sand.bsp', -1450, -300, 80, 0, 10); P('bsps/crag_sand.bsp', 1560, 260, 250, 0, 10); s.level()
    for x, y in ((-300, 760), (560, -900), (-900, -420)): P('models/bones_giant.glb', x, y, int(x) % 360, 0, 4)
    for x, y, yaw, q in s.scatter(5, 26, lambda x, y: 640 < np.hypot(x, y) < 1900): s.ent('misc_deadtree', x, y, -6, yaw, model='models/tree_dusk%d.glb' % (1 + int(q * 4)), scale='%.2f' % (.8 + q * .35), rad=11)
    k = 0
    for i in range(48):          # places to start: all round, with room, looking inwards
        t = i * 2 * np.pi / 48; R = 1500 - 130 * (i % 3)
        x, y = R * np.cos(t), R * np.sin(t)
        if s.free(x, y, 60) and all(np.hypot(x - e[1], y - e[2]) > 120 for e in s.ents if e[0] in ('misc_deadtree', 'info_player_start')): s.ent('info_player_start', x, y, 30, np.degrees(t) + 180, spawnloc=0); k += 1
    s.ents = [e for e in s.ents if e[0] == 'info_player_start'] + [e for e in s.ents if e[0] != 'info_player_start']
    print(s.name, k, 'starts', s.nodes(lambda x, y: np.hypot(x, y) < 1720), 'nodes')
    s.net([(e[1], e[2]) for e in s.ents if e[0] == 'info_player_start'][0], lambda x, y: np.hypot(x, y) < 1850)
    s.paint(lambda x, y, h, sl, f: [('cracked', np.ones_like(h)), ('tr_duskmud', .8 * smooth(.2, 1.2, f[2] * .7 + f[0] * .4)), ('dirt', .85 * (1 - smooth(300, 640, np.hypot(x, y) + f[0] * 60))), ('tr_duskgrass', .7 * smooth(.7, 1.5, -f[2] * .8 + f[0] * .4)), ('cliff2', smooth(.5, .85, sl + f[0] * .06))]); return s
def banners():
    s = Arena('wg_banners', 'Bannerfell', 8192, -49152, 10, 8, True); X, Y = s.X, s.Y; q = np.hypot(X / 3050, Y / 1560); n1, n2 = noise(X.shape, 1000, 13), noise(X.shape, 1500, 14); sy = lambda a: (a + a[::-1, ::-1]) / 2
    mid = 210 * np.sin(Y / 620); d = np.abs(X - mid); s.h = 120 + sy(34 * n1) - smooth(560, 70, d) * 142 + 95 * (smooth(1100, 560, np.hypot(X - 2250, Y)) + smooth(1100, 560, np.hypot(X + 2250, Y))) + smooth(1, 1.42, q + sy(.05 * n2)) * (900 + sy(300 * n2)) + 250 * smooth(1.5, 2.2, q)
    P = s.prop; P('bsps/stonering.bsp', 2250, 0, 180, 480); P('bsps/cliff_tower.bsp', 2820, -560, 0, 300); P('bsps/sr_house.bsp', 2700, 560, 180, 330); P('bsps/sr_ruins.bsp', 1000, 760, 60, 600); P('bsps/stones1.bsp', 1180, -260, 20, 190); P('bsps/siege_wreck.bsp', 1480, -930, 40, 300); P('bsps/rocks1.bsp', 560, -760, 0, 0, 12); s.level(); s.h = np.maximum((s.h + s.h[::-1, ::-1]) / 2, -16 + sy(3 * n1)).astype(np.float32)   # a stream one can wade through
    inside = lambda x, y: np.hypot(x / 3050, y / 1560) < 1.0
    wet = lambda x, y: abs(x - 210 * np.sin(y / 620)) < 330
    lane = lambda x, y: abs(y) < 190 or np.hypot(abs(x) - 2250, y) < 640
    for x, y, yaw, t in s.scatter(6, 40, lambda x, y: .0 < np.hypot(x / 3050, y / 1560) < 1.12 and not wet(x, y) and not lane(x, y), 190): s.ent('misc_deadtree', x, y, -5, yaw, model='models/tree_hardwood.glb' if t > .45 else 'models/pine_small.glb', scale='%.2f' % (.85 + (t * 7 % 1) * .3), rad=14 if t > .45 else 9)
    for x, y, yaw, t in s.scatter(8, 40, lambda x, y: inside(x, y) and not wet(x, y), 120): P('models/%s.glb' % ('fern', 'flowers1', 'flowers2')[int(t * 3)], x, y, int(yaw), twin=False)
    for m, tm in ((-1, 1), (1, 2)):
        s.ent('info_wgflag', 2250 * m, 0, 0, 0 if m < 0 else 180, cnt=tm)
        for i, (a, b) in enumerate(((2560, 0), (2520, 190), (2520, -190), (2420, 330), (2420, -330), (2700, 120), (2700, -120))):
            x, y = a * m, b * m
            if s.free(x, y, 40): s.ent('info_player_start', x, y, 30, 0 if m < 0 else 180, spawnloc=tm)
    s.ents = [e for e in s.ents if e[0] == 'info_player_start'] + [e for e in s.ents if e[0] != 'info_player_start']
    print(s.name, sum(e[0] == 'info_player_start' for e in s.ents), 'starts', s.nodes(lambda x, y: np.hypot(x / 3050, y / 1560) < .97), 'nodes; water depth', round(4 - float(s.h[np.hypot(X / 3050, Y / 1560) < 1].min())))
    def W(x, y, h, sl, f):
        path = np.minimum(np.abs(y + 60 * np.sin(x / 400) + f[0] * 12), 4000) + 4000 * (np.abs(x) > 2900); return [('grass', np.ones_like(h)), ('grass2', .8 * smooth(.1, .9, f[2] + f[0] * .35)), ('dirt', .9 * smooth(110, 55, path + f[0] * 18)), ('dirt', .6 * (1 - smooth(200, 480, np.hypot(np.abs(x) - 2250, y) + f[0] * 40))), ('sand', smooth(58, 22, h + f[0] * 8)), ('cliff', smooth(.55, .9, sl + f[0] * .08))]
    s.net([(e[1], e[2]) for e in s.ents if e[0] == 'info_player_start'][0], lambda x, y: np.hypot(x / 3200, y / 1700) < 1)
    s.paint(W); return s
POSTS = (('Great Oak', 0, 0), ('Hamlet', -1250, -2700), ('Windmill', 1250, 2700), ('Chapel', 1480, -420), ('Watch Camp', -1480, 420))   # in the order of WG_Post, sh_wargames.qc
def vale():
    """Conquest (2027-01-02), sixteen against sixteen: Crimson comes from the south, Azure from the north, five posts between them. The ground is the same turned
    round by half a circle, what stands at the posts is not. Two rivers, each from a waterfall in the rim, with two bridges and shallow all along; knolls between the lanes"""
    s = Arena('wg_vale', 'Oldoak Vale', 0, -49152, 6, 12, True); X, Y = s.X, s.Y; q = np.hypot(X / 2300, Y / 4750); n1, n2, n3 = noise(X.shape, 1000, 23), noise(X.shape, 1600, 24), noise(X.shape, 2600, 25); sy = lambda a: (a + a[::-1, ::-1]) / 2
    rv = lambda x: -1560 + 210 * np.sin(x / 820 + .1)                                     # the southern river; the northern one is -rv(-x)
    rd_ = lambda x, y: np.minimum(np.abs(y - rv(x)), np.abs(y + rv(-x)))
    D = rd_(X, Y); g = lambda x, y, r, a: a * (np.exp(-((X - x) ** 2 + (Y - y) ** 2) / r ** 2) + np.exp(-((X + x) ** 2 + (Y + y) ** 2) / r ** 2))
    land = 138 + sy(24 * n1 + 40 * n3) + 120 * smooth(1020, 260, np.hypot(X, Y)) + 95 * smooth(3560, 4080, np.abs(Y)) + g(560, -2960, 330, 120) + g(-2050, -1000, 300, 90) + g(800, -780, 260, 70)
    land = 57 + (land - 57) * smooth(470, 900, D)                                         # a flat valley floor on both banks: the bridges end on it
    s.h = np.where(D < 330, np.minimum(land, -15 + 72 * smooth(105, 330, D)), land) + smooth(1, 1.28, q + sy(.05 * n2)) * (880 + sy(300 * n2)) + 240 * smooth(1.32, 1.9, q)
    P = s.prop; one = lambda m, x, y, yaw=0, pad=0, sink=0: P('bsps/%s.bsp' % m, x, y, yaw, pad, sink, twin=False); two = lambda m, x, y, yaw=0, pad=0, sink=0: P('bsps/%s.bsp' % m, x, y, yaw, pad, sink)
    for _, x, y in POSTS: s.pads.append((x, y, 340))
    one('vista_tree', 430, 30, 30, 0, -4)                                                                                                     # the Great Oak
    one('smithy_a', -1560, -2560, 70, 190); one('tavern_a', -1230, -3080, 180, 200); one('house', -1690, -2960, 110, 290); one('harrow_house_a', -860, -2860, 250, 220)        # the Hamlet
    one('windmill', 1660, 2560, 200, 300); one('sr_house', 1700, 3070, 290, 300); one('smithy_d', 1230, 3090, 0, 200); one('stones1', 850, 2880, 40, 190)                      # the Windmill
    one('harrow_church', 1800, -210, 75, 420); one('mausoleum', 1870, -760, 300, 200); one('graves_a', 1420, -790, 10, 260, 6); one('graves_b', 1380, -40, 190, 210)               # the Chapel
    one('watch_camp', -1950, 470, 90, 350); one('stakes_field_a', -1120, 480, 200, 200, 4); one('coach_wreck', -1180, 120, 130, 140)                                               # the Watch Camp
    two('cliff_tower', 660, -4200, 90, 300); two('cliff_tower', -680, -4200, 200, 300); two('stakes_field_b', 430, -3820, 0, 240); two('siege_wreck', -470, -3760, 75, 260, 4); two('harrow_barricade', 0, -3560, 4, 180)   # the bases
    two('obelisk' if 0 else 'stonering', 560, -2960, 30, 330); two('cavemouth', 1180, -2250, 20, 250); two('sr_ruins', -690, -760, 20, 480); two('rocks1', -1000, -3650, 0, 300, 10); two('harrow_barricade', 60, -720, 8, 170); two('stones1', 800, -780, 60, 170); two('rocks1', 1300, -3330, 0, 300, 10)
    BR = ((-20, 0), (-1180, 0)); FALL = (-2260, float(rv(-2260)) - 10); k0 = len(s.props)
    for x, _ in BR: two('bridge1', x, rv(x))
    two('vista_falls', *FALL, 90)
    s.h = (s.h + s.h[::-1, ::-1]) / 2
    pads = [p for p in s.pads]; base = s.h.copy(); s.level(); keep = smooth(330, 520, D); s.h = base * (1 - keep) + s.h * keep                # the pads leave the rivers and their banks alone
    s.h = np.maximum(s.h, -17 + sy(3 * n1)); s.nestle('bsps/vista_falls.bsp', *FALL, 90, 160); s.nestle('bsps/vista_falls.bsp', -FALL[0], -FALL[1], 270, 160); s.h = s.h.astype(np.float32)
    s.props[k0:] = [(m, x, y, yaw, s.z(x, y) - (160 if 'falls' in m else 55)) for m, x, y, yaw, _ in s.props[k0:]]
    R = [((0, -4250), (0, -3300)), ((0, -3300), (-1250, -2700)), ((0, -3300), (-20, -2050)), ((-20, -2050), (-20, -1050)), ((-20, -1050), (0, 0)), ((0, -3300), (1180, -2250)), ((1180, -2250), (1280, -1300)), ((1280, -1300), (1480, -420)), ((-1250, -2700), (-1180, -2150)), ((-1180, -2150), (-1180, -1150)), ((-1180, -1150), (-1480, 420)), ((0, 0), (1480, -420))]; R += [((-a, -b), (-c, -d)) for (a, b), (c, d) in R]
    def road(x, y):
        o = 1e9
        for (a, b), (c, d) in R: t = np.clip(((x - a) * (c - a) + (y - b) * (d - b)) / ((c - a) ** 2 + (d - b) ** 2), 0, 1); o = np.minimum(o, np.hypot(x - a - t * (c - a), y - b - t * (d - b)))
        return o
    near = lambda x, y: min(np.hypot(x - a, y - b) for _, a, b in POSTS); ell = lambda x, y: np.hypot(x / 2300, y / 4750); home = lambda x, y: abs(x) < 560 and 3850 < abs(y) < 4650
    for x, y, yaw, t in s.scatter(31, 62, lambda x, y: ell(x, y) < 1.02 and rd_(x, y) > 260 and road(x, y) > 130 and near(x, y) > 430 and not home(x, y), 190): s.ent('misc_deadtree', x, y, -5, yaw, model='models/tree_hardwood.glb' if t > .45 else 'models/tree_elderwood.glb', scale='%.2f' % ((.85 if t > .45 else .6) + (t * 7 % 1) * .3), rad=14)   # (pine_small is under snow)
    for x, y, yaw, t in s.scatter(33, 46, lambda x, y: 1.0 < ell(x, y) < 1.17 and rd_(x, y) > 330, 210): s.ent('misc_deadtree', x, y, -8, yaw, model='models/tree_elderwood.glb' if t > .5 else 'models/tree_hardwood.glb', scale='%.2f' % (.8 + t * .35), rad=14)        # the edge of the wood
    for x, y, yaw, t in s.scatter(32, 70, lambda x, y: ell(x, y) < 1 and rd_(x, y) > 230 and road(x, y) > 85, 120): P('models/%s.glb' % ('fern', 'flowers1', 'flowers2')[int(t * 3)], x, y, int(yaw), twin=False)
    for x, y, yaw in ((-1440, -2500, 20), (-1400, -2460, 65), (1040, 2950, 10), (1075, 2985, 50), (-1330, 700, 30)): P('models/prop_crate.glb', x, y, yaw, twin=False)
    for m, tm in ((1, 1), (-1, 2)):                                                       # their colours over the bases
        for a, b in ((-380, -4060), (380, -4060), (-380, -4480), (380, -4480), (-170, -3600), (170, -3600)): P('models/wg_flag%d.glb' % tm, a * m, b * m, 90 if m > 0 else 270, twin=False)
    for i, (name, x, y) in enumerate(POSTS):
        assert s.free(x, y, 60), name
        s.ent('info_wgpost', x, y, 0, 0, cnt=i); k = 0
        for n in range(48):                   # where those who hold it come back: all round it
            a = n * 105 % 360; d = 290 if n < 24 else 360; u, v = x + d * np.cos(np.radians(a)), y + d * np.sin(np.radians(a))
            if k < 12 and s.free(u, v, 48) and s.open_(u, v) and all(np.hypot(u - e[1], v - e[2]) > 100 for e in s.ents if e[0] in ('misc_deadtree', 'info_player_start')): s.ent('info_player_start', u, v, 30, a + 180, spawnloc=10 + i); k += 1
        assert k >= 6, (name, k)
    for m, tm in ((1, 1), (-1, 2)):
        k = 0
        for b in (-4130, -4230, -4330, -4430):
            for a in (-250, -150, -50, 50, 150, 250):
                x, y = a * m, b * m
                if s.free(x, y, 40): s.ent('info_player_start', x, y, 30, 90 if m > 0 else 270, spawnloc=tm); k += 1
        assert k >= 20, k
    s.ents = [e for e in s.ents if e[0] == 'info_player_start'] + [e for e in s.ents if e[0] != 'info_player_start']
    print(s.name, sum(e[0] == 'info_player_start' for e in s.ents), 'starts', s.nodes(lambda x, y: ell(x, y) < .97 and s.open_(x, y), 256), 'nodes; water depth', round(4 - float(s.h[q < 1].min())))
    for x, _ in BR:                       # over the bridges
        for m in (1, -1):
            for dy, dz in ((0, 79), (200, 55), (-200, 55), (400, 21), (-400, 21), (580, 2), (-580, 2)): s.ents.append(('info_wgnode', x * m, (rv(x) + dy) * m, 55. + dz + 24, 0, {}))
    def W(x, y, h, sl, f):
        rd = road(x, y) + f[0] * 16; nr = np.min([np.hypot(x - a, y - b) for _, a, b in POSTS], 0) + f[0] * 30; gr = np.hypot(x - 1640, y + 420) + f[0] * 40
        return [('grass', np.ones_like(h)), ('grass2', .8 * smooth(.1, .9, f[2] + f[0] * .35)), ('tr_duskgrass', .75 * smooth(700, 380, gr)), ('dirt', .9 * smooth(95, 45, rd)), ('dirt', .7 * smooth(330, 170, nr)), ('dirt', .7 * smooth(460, 260, np.hypot(x / 1.3, np.abs(y) - 4280) + f[0] * 40)), ('sand', smooth(50, 16, h + f[0] * 8)), ('cliff', smooth(.62, .95, sl + f[0] * .08))]
    s.net((0, -4300), lambda x, y: np.hypot(x / 2300, y / 4750) < 1.05); s.W = W; s.paint(W); return s
def main():
    A = [ring(), vale(), banners()]; F = {}
    for a in A: F.update(a.files())
    with zipfile.ZipFile(DATA + '/wargames.pk3', 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for n in sorted(F): i = zipfile.ZipInfo(n, (2026, 12, 29, 12, 0, 0)); i.compress_type = zipfile.ZIP_DEFLATED; i.external_attr = 0o644 << 16; z.writestr(i, F[n])
    print('wargames.pk3', os.path.getsize(DATA + '/wargames.pk3') // 1000, 'KB')
    from PIL import Image; Image.MAX_IMAGE_PIXELS = None
    sheet = {'height': np.zeros((FN[1], FN[0], 3), np.uint8), 'mask': np.zeros((FN[1] * 2, FN[0] * 2, 3), np.uint8)}; sheet['height'][:] = (64, 0, 0); sheet['mask'][..., 1] = 255   # height 0, no grass
    for a in A:                  # heights and grass by the world's own tool, from a copy of the field inside its area, cut out of what it draws
        T = tempfile.mkdtemp(); os.makedirs(T + '/maps/bake'); c = a.c; a.c = (0, 0); sec = a.sec; k0 = min(k[0] for k in sec), min(k[1] for k in sec); a.sec = {(k[0] - k0[0] - a.n[0] // 2, k[1] - k0[1] - a.n[1] // 2): v for k, v in sec.items()}
        for n, b in a.files().items(): n = n.replace(a.name, 'bake'); os.makedirs(os.path.dirname(T + '/' + n), exist_ok=True); open(T + '/' + n, 'wb').write(b)
        a.c, a.sec = c, sec; os.symlink(DATA + '/bsps', T + '/bsps'); r = subprocess.run([sys.executable, os.path.join(HERE, '../grass/grass_bake.py'), '--data', T, '--map', 'bake', '--out', T + '/o', '--no-strokes'], capture_output=True, text=True); print('\n'.join(r.stdout.splitlines()[-3:-2]) or r.stderr[-900:])
        for f, k in (('height', 1), ('mask', 2)):
            n = np.array(Image.open(T + f'/o/tremor_grass_{f}.png')); w, h = a.n[0] * 16 * k, a.n[1] * 16 * k; q = 512 * k; x = int((c[0] - FO[0]) / 64 * k) - w // 2; y = int((c[1] - FO[1]) / 64 * k) - h // 2; sheet[f][y:y + h + 1, x:x + w + 1] = n[q - h // 2:q + h // 2 + 1, q - w // 2:q + w // 2 + 1]
        shutil.rmtree(T)
    for f, im in sheet.items(): Image.fromarray(im).save(DATA + f'/textures/tremor_field_{f}.png', optimize=True)
    if len(sys.argv) > 1:        # python wargames.py <dir>: a picture of each from above
        for a in A:
            gy, gx = np.gradient(a.h, S); l = np.clip((-gx * -.6 + -gy * .5 + .62) / np.sqrt(1 + gx * gx + gy * gy), 0, 1); c = np.dstack([np.clip(a.h / 1400, 0, 1) * 150 + 50, np.full_like(a.h, 120), np.full_like(a.h, 70)]) * (.3 + l[..., None]); c[a.h < 4] = (200, 90, 40); c = cv2.resize(c.clip(0, 255).astype(np.uint8), None, fx=6, fy=6)
            for m, x, y, *_ in a.props: cv2.circle(c, (int((x - a.x[0]) / S * 6), int((y - a.y[0]) / S * 6)), 6 if m[0] == 'b' else 2, (0, 0, 255), -1)
            for e in a.ents: cv2.circle(c, (int((e[1] - a.x[0]) / S * 6), int((e[2] - a.y[0]) / S * 6)), 2 if e[0] == 'info_wgnode' else 4, dict(info_wgnode=(255, 255, 255), misc_deadtree=(0, 200, 0), info_wgflag=(0, 255, 255), info_wgpost=(0, 255, 255)).get(e[0], (255, 0, 255)), -1)
            cv2.imwrite(os.path.join(sys.argv[1], a.name + '.png'), c[::-1])
if __name__ == '__main__': main()
