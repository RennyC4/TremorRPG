"""Elderfen Mines entrance (2026-12-26): closes the old hole in the terrain, levels a yard, cuts a rock face and digs the
tunnel and the gate cavern behind it (cave cells, the same format the editor's dig tool writes). Only the four 1024 unit
sections round the entrance change, everything else in the block is copied byte for byte.

    python3 mine_entrance.py <data dir>        rewrites block_ff_00.hms in world2.pk3 and the two entities in world.hmp

Run it ONCE on a world that still has the old entrance (it stops if the hole is gone), then grass_bake.py, rocks_bake.py
and water_bake.py. The timber, rails and gate are bsps/enter_dun1.bsp, from ../maps/mine_entrance.py. Both files share the
tunnel's course: PATH below, in units from ORG (the middle of the opening, floor level; +y = out of the hill).
"""
import sys, os, struct, math, zipfile
import numpy as np
ORG = (-2112, 8192, 448)                    # floor on a whole cell (64): cave collision is in cells
PATH = [(0, 40), (0, -240), (50, -400), (84, -560), (60, -700), (20, -820)]   # centre line of the drift
ROOM = (84, -545, 4.6, 6.4)                 # cavern: x, y, radius and height in cells
BLOCK, SECS = 'maps/world/block_ff_00.hms', [(-3, 7), (-2, 7), (-3, 8), (-2, 8)]

def ss(a, b, x):
    t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t)

class Sec:
    """one format 3 section, kept as raw pieces"""
    def __init__(s, d, o):
        p = o; s.flags, = struct.unpack_from('<I', d, p); p += 4
        assert s.flags & 4 and s.flags & 8 and not s.flags & ~28, s.flags
        s.h = np.frombuffer(d, '<f4', 289, p).reshape(17, 17).copy(); p += 1156
        s.holes = bytearray(d[p:p + 8]); p += 8; q = p; n, = struct.unpack_from('<i', d, p); p += 4
        for _ in range(n):
            fl, _c = struct.unpack_from('<ii', d, p); p += 8; assert not fl & 3; p += 4 * (81 if fl & 4 else 1)
        s.water = d[q:p]; s.cave = np.zeros((128, 16, 16), np.uint8)
        if s.flags & 16: s.cave = np.unpackbits(np.frombuffer(d, np.uint8, 4096, p), bitorder='little').reshape(128, 16, 16).copy(); p += 4096
        s.tex = []
        for _ in range(4): e = d.index(b'\0', p); s.tex.append(d[p:e].decode('latin1')); p = e + 1
        s.mix = np.zeros((4096, 4), np.uint8); s.mix[:, 3] = 255
        for j in range(4):
            if j == 3 or s.tex[2 - j]: s.mix[:, j] = np.cumsum(np.frombuffer(d, np.uint8, 4096, p), dtype=np.uint8); p += 4096
        p = o + ((p - o + 3) & ~3); s.tail = d[p:p + 4]; assert s.tail == b'\0\0\0\0', s.tail; p += 4; s.size = p - o
    def pack(s):
        fl = (s.flags & ~16) | (16 if s.cave.any() else 0); o = bytearray(struct.pack('<I', fl) + s.h.astype('<f4').tobytes() + bytes(s.holes) + s.water)
        if s.cave.any(): o += np.packbits(s.cave.reshape(-1), bitorder='little').tobytes()
        for t in s.tex: o += t.encode('latin1') + b'\0'
        for j in range(4):
            if j == 3 or s.tex[2 - j]: o += np.diff(np.r_[0, s.mix[:, j].astype(int)]).astype(np.int64).astype(np.uint8).tobytes()
        while len(o) & 3: o.append(0)
        return bytes(o) + s.tail
    # weights of the four textures (0..1), last one takes the rest
    def weights(s): w = s.mix[:, [2, 1, 0]].astype(float) / 255; return np.c_[w, 1 - w.sum(1)].clip(0, 1).T.reshape(4, 64, 64)
    def paint(s, name, a):
        w = s.weights() * (1 - a); t = s.tex.index(name); w[t] += a; w /= w.sum(0); s.mix[:, [2, 1, 0]] = np.rint(w[:3].reshape(3, -1).T * 255); over = s.mix[:, :3].astype(int).sum(1) > 255; s.mix[over, 0] -= 1

def height(u, v, h):
    """new ground at (u, v) from ORG; h = old"""
    n = 26 * math.sin(u * .021 + v * .013) + 18 * math.sin(u * .043 - v * .031 + 2)
    if v >= 0:      # yard: level in front of the opening, then an easy ramp down to the road
        z = 0 - max(0, v - 250) * .20; w = ss(420, 236, abs(u + 10)) * ss(560, 400, v)
        return h * (1 - w) + (ORG[2] + z) * w
    # face: straight up beside and over the opening, then the hill as it was
    rise = {-64: 300, -128: 400, -192: 452, -256: 490, -320: 520}.get(int(v))
    if rise is None: return h
    w = ss(560, 300, abs(u + 20)); f = ORG[2] + rise + n * (1.2 if v < -64 else .6) - .16 * max(0, abs(u) - 160)
    if v == -64 and abs(u) <= 192: f = ORG[2] + 236          # just under the tunnel's roof, so the opening is open
    return max(h, h * (1 - w) + f * w) if v < -64 else h * (1 - w) + f * w

def dig():
    """hollow cells (i, j, k) from ORG: x = 64 i, y = 64 j, z = 64 k"""
    C = set()
    for j in range(-5, 0):
        for i in range(-2, 2):
            for k in range(4): C.add((i, j, k))
    def blob(x, y, r, top, seed):
        for i in range(int(x / 64 - r) - 2, int(x / 64 + r) + 2):
            for j in range(int(y / 64 - r) - 2, int(y / 64 + r) + 2):
                q = math.hypot(i + .5 - x / 64, j + .5 - y / 64) / r + .08 * math.sin(i * 1.7 + j * 2.3 + seed)
                if q <= 1 and j < 0:
                    for k in range(max(4, round(top * math.sqrt(max(0, 1 - q * q * .75))))): C.add((i, j, k))
    P = np.array(PATH[1:], float)
    for a, b in zip(P, P[1:]):
        for t in np.linspace(0, 1, 9): x, y = a + (b - a) * t; blob(x, y, 1.95, 4.3, 0)
    blob(*ROOM, 1); blob(ROOM[0] + 150, ROOM[1] + 40, 2.6, 4.4, 2)
    return C

def main(data):
    p2 = os.path.join(data, 'world2.pk3'); z = zipfile.ZipFile(p2); d = z.read(BLOCK); off = list(struct.unpack_from('<256I', d, 8)); assert struct.unpack_from('<I', d, 4)[0] & 255 == 3
    S = {}
    for k, o in enumerate(off):
        if o: S[(k % 16 - 16, k // 16)] = o
    ends = sorted(off + [len(d)]); size = {o: min(e for e in ends if e > o) - o for o in off if o}
    T = {q: Sec(d, S[q]) for q in SECS}
    for q in SECS: assert T[q].pack() == d[S[q]:S[q] + size[S[q]]], 'section %s does not repack to the same bytes' % (q,)
    if not any(T[(-3, 7)].holes): sys.exit('the old hole is not there: already done?')
    T[(-3, 7)].holes = bytearray(8)
    cells = dig(); lo = 1e9
    for (sx, sy), s in T.items():
        X0, Y0 = sx * 1024 - ORG[0], sy * 1024 - ORG[1]; old = s.h.copy()
        for j in range(17):
            for i in range(17): s.h[j, i] = height(X0 + i * 64, Y0 + j * 64, float(old[j, i]))
        # paint, one sample every 1024/63
        g = np.arange(64) * 1024 / 63; U, V = np.meshgrid(X0 + g, Y0 + g); f = np.vectorize(ss)
        yard = f(330, 210, np.abs(U + 6 + 24 * np.sin(V * .02))) * f(-90, -50, V) * f(560, 430, V + 20 * np.sin(U * .05)); face = f(470, 330, np.abs(U + 20)) * f(-20, -50, V) * f(-420, -330, V)
        for name, a in (('dirt', yard * .92), ('cliff', face)):
            if a.max() > .01:
                if name not in s.tex:                                   # take the slot of the least used texture
                    t = int(s.weights().mean((1, 2)).argmin()); w = s.weights(); print((sx, sy), 'texture', s.tex[t], '->', name, 'was', round(float(w[t].mean()), 3)); w[t] = 0; w[int(w.mean((1, 2)).argmax())] += 1 - w.sum(0); s.tex[t] = name; s.mix[:, [2, 1, 0]] = np.rint(w[:3].reshape(3, -1).T * 255).clip(0, 255)
                s.paint(name, a)
        for i, j, k in cells:
            x, y, zc = ORG[0] // 64 + i - sx * 16, ORG[1] // 64 + j - sy * 16, ORG[2] // 64 + k + 64
            if 0 <= x < 16 and 0 <= y < 16: s.cave[zc, y, x] = 1
        for i, j, k in cells:   # rock left above the roof
            x, y = ORG[0] // 64 + i - sx * 16, ORG[1] // 64 + j - sy * 16
            if 0 <= x < 16 and 0 <= y < 16 and j < -2: v = s.h[y:y + 2, x:x + 2].min() - ORG[2] - 64 * (k + 1); lo = min(lo, v); v < 40 and print('thin', (i, j, k), round(float(v)), s.h[y:y + 2, x:x + 2].round().tolist())
    for (a, b, ax) in (((-3, 7), (-2, 7), 1), ((-3, 8), (-2, 8), 1), ((-3, 7), (-3, 8), 0), ((-2, 7), (-2, 8), 0)):
        A, B = T[a].h, T[b].h; assert np.allclose(A[:, 16] if ax else A[16], B[:, 0] if ax else B[0])
    print('cells', len(cells), 'thinnest roof', lo); assert lo > 40
    new = bytearray(); no = []
    for k, o in enumerate(off):
        if not o: no.append(0); continue
        no.append(1032 + len(new)); q = (k % 16 - 16, k // 16); new += T[q].pack() if q in T else d[o:o + size[o]]
    d2 = d[:8] + struct.pack('<256I', *no) + bytes(new); print('block', len(d), '->', len(d2)); rewrite(p2, {BLOCK: d2})
    p1 = os.path.join(data, 'world.pk3'); h = zipfile.ZipFile(p1).read('maps/world.hmp').decode()
    for a, b in (('origin "-2083 8106 478"', 'origin "%d %d %d"' % (ORG[0], ORG[1] - 170, ORG[2] + 28)), ('origin "-2096 8145 458"', 'origin "%d %d %d"' % ORG)):
        assert h.count(a) == 1, a; h = h.replace(a, b)
    rewrite(p1, {'maps/world.hmp': h.encode()})

def rewrite(p, ch):
    z = zipfile.ZipFile(p); L = [(i, ch.get(i.filename, None) or z.read(i.filename)) for i in z.infolist()]; z.close()
    with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as o:
        for i, b in L: o.writestr(i if i.filename not in ch else i.filename, b, compress_type=zipfile.ZIP_DEFLATED)
if __name__ == '__main__': main(sys.argv[1])
