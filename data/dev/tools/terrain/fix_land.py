#!/usr/bin/env python3
"""Goes over the finished land once more (2026-12-28, claude/terrain-rules.md): no spikes, folds or blocky edges, no ground through the floors of buildings,
soft borders between biomes. Works on data/world*.pk3 as they are and writes them back; whatever stands on the ground moves with it (area_ents/elderfen/*.ent).
Left alone: caves and their mouths, everything under a building, the Duskmarch (x > 24000).   python3 fix_land.py [-n = only look] [-p = heights only]
Afterwards: grass_bake.py, rocks_bake.py, water_bake.py"""
import sys, os, re, glob, struct, math, zipfile, io
import numpy as np, cv2
H_ = os.path.dirname(os.path.abspath(__file__)); DATA = os.environ.get('LAND_DATA', H_ + '/../../..'); sys.path[:0] = [H_ + '/../grass']
import grass_bake as gb
gf = lambda a, s: cv2.GaussianBlur(a, (0, 0), s, borderType=cv2.BORDER_REPLICATE)
sm = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
N0 = 32; W = 64 * 16 + 1                                              # sections -32..31, a point every 64 units
def faces(p):
    """up-facing faces of the solid world of a .bsp, as (points, normal)"""
    b = open(p, 'rb').read(); two = b[:4] == b'BSP2'; L = [struct.unpack('<II', b[4 + 8 * i:12 + 8 * i]) for i in range(15)]; A = lambda i, t, c: np.frombuffer(b, t, L[i][1] // np.dtype(t).itemsize, L[i][0]).reshape(-1, c); V = A(3, '<f4', 3)
    o, l = L[2]; n = struct.unpack('<i', b[o:o + 4])[0]; T = [b[o + q:o + q + 16].split(b'\0')[0].decode('latin1') if q >= 0 else '' for q in struct.unpack(f'<{n}i', b[o + 4:o + 4 + 4 * n])]; TI = A(6, '<i4', 10)[:, 8]
    if two: F = A(7, '<i4', 7); fe, ne, ti = F[:, 2], F[:, 3], F[:, 4]; E = A(12, '<u4', 2)
    else: F = A(7, '<i2', 10); fe = A(7, '<i4', 5)[:, 1]; ne, ti = F[:, 4], F[:, 5]; E = A(12, '<u2', 2)
    S = A(13, '<i4', 1)[:, 0]; M = np.frombuffer(b, '<i4', 16, L[14][0]); out = []
    for i in range(M[14], M[14] + M[15]):
        if T[TI[ti[i]]] in ('skip', 'trigger', 'clip') or T[TI[ti[i]]][:1] in '*{': continue
        e = S[fe[i]:fe[i] + ne[i]]; P = np.array([V[E[k][0]] if k >= 0 else V[E[-k][1]] for k in e])
        out.append(P)
    return out, V
def load():
    s, _ = gb.load_sections(gb.DataFS(DATA), 'world', 1024); H = np.zeros((W, W), np.float32); hole = np.zeros((W - 1, W - 1), bool); have = np.zeros((64, 64), bool)
    for (x, y), q in s.items():
        if not (-32 <= x < 32 and -32 <= y < 32): continue
        i, j = (x + 32) * 16, (y + 32) * 16; H[j:j + 17, i:i + 17] = q.heights; have[y + 32, x + 32] = 1; hb = np.array([[q.holes[a] >> c & 1 for c in range(8)] for a in range(8)], bool).repeat(2, 0).repeat(2, 1); hole[j:j + 16, i:i + 16] |= hb
        if getattr(q, 'open', None) is not None: hole[j:j + 16, i:i + 16] |= q.open
    return s, H, hole, have
bil = lambda A, x, y: cv2.remap(A, ((np.asarray(x, np.float32) + 32768) / 64).reshape(1, -1), ((np.asarray(y, np.float32) + 32768) / 64).reshape(1, -1), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)[0]
def props(H):
    """mask of ground under and round buildings, and the ceiling each point has to stay under"""
    M = np.zeros((W, W), np.uint8); top = np.full((W, W), 1e9, np.float32); C = {}; rep = {}
    for f in sorted(glob.glob(DATA + '/area_ents/elderfen/*.ent')):
        if f.endswith('dusk.ent'): continue
        for e in re.findall(r'\{[^{}]*\}', open(f, encoding='latin1').read()):
            d = dict(re.findall(r'"?(\w+)"?\s+"([^"]*)"', e)); m = d.get('model', '')
            if not m.endswith('.bsp') or 'origin' not in d: continue
            ox, oy, oz = map(float, d['origin'].split()); a = math.radians(float(d.get('angles', '0 0 0').split()[1])); 
            if ox > 24000: continue
            if m not in C: C[m] = faces(DATA + '/' + m)
            c, s = math.cos(a), math.sin(a); R = np.array([[c, s], [-s, c]]); o = np.array([ox, oy]); F, V = C[m]
            mine = {}; rocky = re.search('basalt|vent|rock|crag|vista|stones|ice|cave|summit|obelisk|cliff|barrow|town1', m) is not None
            for P in F:
                Q = P[:, :2] @ R + o; z = P[:, 2] + oz; g = bil(H, Q[:, 0], Q[:, 1])
                if (z > g + 260).all() or (z < g - 500).all(): continue
                u = ((Q + 32768) / 64); cv2.fillPoly(M, [np.rint(u * 16).astype(np.int32)], 1, shift=4)
                n = np.zeros(3)
                for k in range(1, len(P) - 1): n += np.cross(P[k] - P[0], P[k + 1] - P[0])
                l = np.linalg.norm(n)
                if l < 700 or abs(n[2]) / l < .75: continue                          # floors only
                nx, ny = n[:2] @ R; nz = n[2]; lo, hi = Q.min(0), Q.max(0); gx, gy = np.meshgrid(np.arange(lo[0] + 6, hi[0] - 5, 16), np.arange(lo[1] + 6, hi[1] - 5, 16)); G = np.c_[gx.ravel(), gy.ravel()]
                if not len(G): continue
                ins = np.ones(len(G), bool); sg = 0; cr = []
                for k in range(len(Q)): p, q = Q[k], Q[(k + 1) % len(Q)]; cr.append((q[0] - p[0]) * (G[:, 1] - p[1]) - (q[1] - p[1]) * (G[:, 0] - p[0]))
                cr = np.array(cr); G = G[(cr >= 0).all(0) | (cr <= 0).all(0)]
                if not len(G): continue
                zf = z[0] - (nx * (G[:, 0] - Q[0, 0]) + ny * (G[:, 1] - Q[0, 1])) / nz; zt = bil(H, G[:, 0], G[:, 1]); hit = (zf < zt + 40) & (zf > zt - 90)
                if rocky or not hit.any(): continue
                for g_, a_, b_ in zip(G[hit], zf[hit], zt[hit]): q_ = (int(g_[0] // 16), int(g_[1] // 16)); mine[q_] = max(mine.get(q_, (-1e9,))[0:1] + (a_,)), b_, g_
            L_ = [(a_, b_, g_) for a_, b_, g_ in mine.values() if a_ - 3 < b_ < a_ + 24]        # the highest floor there, and the ground over it
            if L_:
                zf = np.array([l[0] for l in L_]); zt = np.array([l[1] for l in L_]); G = np.array([l[2] for l in L_]); rep.setdefault((m.split('/')[-1], int(ox), int(oy)), []).append((len(L_), float((zt - zf).max()))); i = np.floor((G[:, 0] + 32768) / 64).astype(int); j = np.floor((G[:, 1] + 32768) / 64).astype(int)
                for a_ in (0, 1):
                    for b_ in (0, 1): np.minimum.at(top, (np.clip(j + b_, 0, W - 1), np.clip(i + a_, 0, W - 1)), zf - 7)
    return M, top, rep
def smooth(H, keep):
    """keep = 1: leave. The bend of the ground at a point (against its four neighbours) may only be so big; more on real cliffs"""
    h = H.copy()
    for it in range(260):
        p = np.pad(h, 1, mode='edge'); av = (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) / 4; dg = (p[:-2, :-2] + p[2:, 2:] + p[:-2, 2:] + p[2:, :-2]) / 4
        if it % 10 == 0: gy, gx = np.gradient(gf(h, 1.2), 64.); sl = np.hypot(gx, gy); lim = 4.5 + 6 * sm(.35, .9, sl) + 90 * sm(.95, 1.7, sl)
        b = h - (av * .6 + dg * .4); h = h - .45 * np.sign(b) * np.maximum(np.abs(b) - lim, 0) * (1 - keep)
    return H + 80 * np.tanh((h - H) / 80)
def bend(h): p = np.pad(h, 1, mode='edge'); return np.abs(h - (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) / 4)
ROAD = ('road', 'cobble', 'path', 'flag', 'brick', 'plank')
def blend(S):
    """weights of every section again, softer: {key: (names, 4 x 64 x 64)}"""
    rng = np.random.default_rng(5); nz = lambda s: (lambda a: a / a.std())(gf(rng.standard_normal((512, 512)).astype(np.float32), s)); w1, w2 = nz(7) * 3.2 + nz(2.5) * 1.6, nz(7) * 3.2 + nz(2.5) * 1.6; out = {}; keys = [k for k in S if k[0] < 23]
    for (x, y) in keys:
        big = {}; cov = np.zeros((190, 190), np.float32)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                q = S.get((x + dx, y + dy))
                if q is None: continue
                r = (slice((dy + 1) * 63, (dy + 1) * 63 + 64), slice((dx + 1) * 63, (dx + 1) * 63 + 64)); cov[r] = 1
                for i, n in enumerate(q.texname):
                    if n: a_ = big.setdefault(n, np.zeros((190, 190), np.float32)); a_[r] = np.maximum(a_[r], np.clip(q.weights[i], 0, 1))
        if len(big) < 2: continue
        t = (np.arange(190, dtype=np.float32) - 63); X, Y = np.meshgrid(t, t); gx = (X + (x * 63) % 512) % 512; gy = (Y + (y * 63) % 512) % 512; ox = cv2.remap(w1, gx, gy, 1, borderMode=cv2.BORDER_WRAP); oy = cv2.remap(w2, gx, gy, 1, borderMode=cv2.BORDER_WRAP); R = {}
        c1, c2 = gf(cov, 4.2) + 1e-4, gf(cov, 1.1) + 1e-4; rw = np.zeros((190, 190), np.float32)
        for n, a in big.items():
            if any(k in n for k in ROAD): R[n] = gf(a, 1.1) / c2; rw += R[n]
        near = np.clip(gf(np.minimum(rw, 1), 3) * 3, 0, 1)
        for n, a in big.items():
            if n in R: continue
            s = gf(a, 4.2) / c1; s = cv2.remap(s, X + 63 + ox, Y + 63 + oy, 1, borderMode=cv2.BORDER_REPLICATE); R[n] = s * (1 - near) + gf(a, 1.1) / c2 * near
        nm = list(R); A = np.stack([R[n][63:127, 63:127] for n in nm]); A /= np.maximum(A.sum(0), 1e-3); sc = A.mean((1, 2)) + .3 * A.max((1, 2)) * (A.max((1, 2)) > .4); top = [i for i in np.argsort(-sc)[:4] if A[i].max() > .04]; out[(x, y)] = ([nm[i] for i in top], A[top])
    e = np.arange(64)
    for k, (nm, A) in out.items():                                  # a texture the neighbour doesn't have is gone before the border
        for dx, dy, d in ((-1, 0, e[None, :]), (1, 0, 63 - e[None, :]), (0, -1, e[:, None]), (0, 1, 63 - e[:, None])):
            q = (k[0] + dx, k[1] + dy); o = out[q][0] if q in out else ([t for t in S[q].texname if t] if q in S else None)
            if o is None or not set(nm) & set(o): continue
            for i, n in enumerate(nm):
                if n not in o: A[i] *= sm(0, 11, np.broadcast_to(d, (64, 64)).astype(np.float32))
        A /= np.maximum(A.sum(0), 1e-3)
    return out
def section(raw, o, end, ver, h, mixn):
    """one section's bytes again with new heights and weights"""
    if ver == 1:
        b = bytearray(raw[o:end]); 
        if mixn: names, z = mixn; mix = np.frombuffer(bytes(b[132:132 + 16384]), np.uint8).reshape(64, 64, 4).copy(); mix[..., 2], mix[..., 1], mix[..., 0] = z[0], z[1], z[2]; b[132:132 + 16384] = mix.tobytes(); b[4:132] = b''.join(n.encode().ljust(32, b'\0') for n in names)
        b[132 + 16384:132 + 16384 + 1156] = h.astype('<f4').tobytes(); struct.pack_into('<ff', b, 132 + 16384 + 1156 + 8, float(h.min()), float(h.max())); return bytes(b)
    fl = struct.unpack_from('<i', raw, o)[0]
    if not fl & 4 : return raw[o:end]
    b = bytearray(raw[o:end]); b[4:1160] = h.astype('<f4').tobytes()
    if not mixn or fl & 2: return bytes(b)
    p = 1160 + 8; al = lambda p: (p + 3) & ~3; n, = struct.unpack_from('<i', b, p); p += 4                       # past the water, the caves
    for _ in range(n):
        f, = struct.unpack_from('<i', b, p); p += 8
        if f & 1: p = b.index(b'\0', p) + 1
        if f & 2: p += 8
        p = al(p) + 4 * (81 if f & 4 else 1)
    if fl & 16: p += 4096
    if fl & 32: return bytes(b)
    head = bytes(b[:p]); q = p; tx = []
    for _ in range(4): e = b.index(b'\0', q); tx.append(bytes(b[q:e])); q = e + 1
    M = []
    for j in range(4):
        if (fl & 8) if j == 3 else tx[2 - j]: M.append(np.cumsum(np.frombuffer(bytes(b[q:q + 4096]), np.uint8), dtype=np.uint8)); q += 4096
        else: M.append(None)
    tail = bytes(b[al(q):]); names, z = mixn; out = bytearray(head) + b''.join(n_.encode() + b'\0' for n_ in names); dl = lambda a: np.diff(np.r_[0, a.reshape(-1).astype(np.int64)]).astype(np.uint8).tobytes()
    for j in range(4):
        if j == 3:
            if fl & 8: out += dl(M[3])
        elif names[2 - j]: out += dl(z[2 - j])
    while len(out) & 3: out.append(0)
    return bytes(out) + tail
def main():
    look = '-n' in sys.argv; S, H, hole, have = load(); M, top, rep = props(H); print('ground through floors:', sum(sum(a for a, _ in v) for v in rep.values()), 'samples in', len(rep), 'places'); [print('  ', k, sum(a for a, _ in v), 'up to %.0f' % max(b for _, b in v)) for k, v in sorted(rep.items(), key=lambda t: -sum(a for a, _ in t[1]))[:14]]
    hk = np.zeros((W, W), np.uint8); hk[:-1, :-1] |= hole; hk[1:, 1:] |= hole; hk[1:, :-1] |= hole; hk[:-1, 1:] |= hole; K = np.maximum(cv2.dilate(M, np.ones((3, 3), np.uint8)), cv2.dilate(hk, np.ones((5, 5), np.uint8))).astype(np.float32)
    keep = np.maximum(K, sm(0, 1, gf(K, 1.6) * 1.8)).astype(np.float32); xs = np.arange(W) * 64 - 32768; keep[:, xs > 22600] = 1; keep = np.maximum(keep, sm(21400, 22600, xs)[None]); keep[[0, -1]] = 1; keep[:, 0] = 1
    h = smooth(H, keep.astype(np.float32)); lowered = (top < h) & (hk == 0); n1 = np.minimum(h, top); h = np.where(hk > 0, h, n1).astype(np.float32); print('bend: over 14 before', int((bend(H) > 14)[keep < .5].sum()), 'after', int((bend(h) > 14)[keep < .5].sum()), '| moved > 4:', int((np.abs(h - H) > 4).sum()), 'most', float(np.abs(h - H).max()), '| lowered under floors:', int(lowered.sum()))
    np.savez_compressed('/tmp/land.npz', H=H, h=h, keep=keep)
    if look: return
    B = {} if '-p' in sys.argv else blend(S); print(len(B), 'sections painted again', flush=True); D = h - H
    for pk in sorted(glob.glob(DATA + '/world*.pk3')):
        zi = zipfile.ZipFile(pk); buf = io.BytesIO(); zo = zipfile.ZipFile(buf, 'w', zipfile.ZIP_DEFLATED, compresslevel=9); ch = 0
        for info in zi.infolist():
            d = zi.read(info); m = re.search(r'block_([0-9a-f]+)_([0-9a-f]+)\.hms$', info.filename, re.I)
            if m:
                bx, by = gb.blockcoord(m[1]), gb.blockcoord(m[2]); ver = struct.unpack_from('<I', d, 4)[0] & 0x7fffffff; of = list(struct.unpack_from('<256I', d, 8)); so = sorted(o for o in of if o) + [len(d)]; out = bytearray(d[:so[0]])
                for k, o in sorted(((k, o) for k, o in enumerate(of) if o), key=lambda t: t[1]):
                    e = so[so.index(o) + 1]; x, y = bx * 16 + k % 16, by * 16 + k // 16; q = d[o:e]
                    if x < 23 and -32 <= x and -32 <= y < 32:
                        i, j = (x + 32) * 16, (y + 32) * 16; mixn = None
                        if (x, y) in B:
                            nm, A = B[(x, y)]; nm = list(nm); z = np.rint(A * 255).astype(int); 
                            while len(nm) < 4: nm.append(''); z = np.concatenate([z, np.zeros((1, 64, 64), int)])
                            z = z[[1, 2, 3, 0]]; nm = [nm[1], nm[2], nm[3], nm[0]]; z[1] = np.minimum(z[1], 255 - z[0]); z[2] = np.minimum(z[2], 255 - z[0] - z[1]); mixn = (nm, z[:3].clip(0, 255).astype(np.uint8))
                        q = section(d, o, e, ver, h[j:j + 17, i:i + 17], mixn); ch += 1
                    while len(out) & 3: out.append(0)
                    of[k] = len(out); out += q
                struct.pack_into('<256I', out, 8, *of); d = bytes(out)
            zo.writestr(zipfile.ZipInfo(info.filename, info.date_time), d, zipfile.ZIP_DEFLATED)
        zo.close(); open(pk, 'wb').write(buf.getvalue()); print(os.path.basename(pk), ch, 'sections', len(buf.getvalue()) // 1024, 'KB')
    for f in sorted(glob.glob(DATA + '/area_ents/elderfen/*.ent')):
        if f.endswith('dusk.ent'): continue
        t = open(f, encoding='latin1', newline='').read(); n = [0]
        def mv(e):
            e = e[0]
            if '.bsp"' in e: return e
            m = re.search(r'("?origin"?\s+")(-?[\d.]+) (-?[\d.]+) (-?[\d.]+)"', e)
            if not m: return e
            x, y, z = map(float, m.groups()[1:]); 
            if not (abs(x) < 32700 and abs(y) < 32700): return e
            g, dz = bil(H, [x], [y])[0], bil(D, [x], [y])[0]
            if abs(dz) < .8 or not g - 90 < z < g + 220: return e
            n[0] += 1; return e[:m.start()] + f'{m[1]}{m[2]} {m[3]} {z + dz:.0f}"' + e[m.end():]
        t2 = re.sub(r'\{[^{}]*\}', mv, t)
        if n[0]: open(f, 'w', encoding='latin1', newline='').write(t2); print(os.path.basename(f), n[0], 'things moved with the ground')
if __name__ == '__main__': main()
