#!/usr/bin/env python3
"""models/mist_field.iqm: the disc the ground mist is drawn on (glsl/tremor_mist.glsl). Four layers of rings; texcoord x = layer 0..3, y = 0 in the middle .. 1 at the rim."""
import os, sys, math, struct, numpy as np
H = os.path.dirname(os.path.abspath(__file__)); D = H + '/../../../'
# A plain grid whose cells are as big as the steps the disc moves in (DUSK_MIST_GRID, client/cl_dusk.qc), so a point of it always lies on the same spots of the
# land. (It was rings of big triangles before: each step laid them over other ground and the whole mist jerked, worst on the steep land it is made for.)
CELL = 64; N = 37; RIM = CELL * N; LAYERS = 4
P, T, F = [], [], []
for l in range(LAYERS - 1, -1, -1):                                                                  # the lowest layer last: nearest to the ground, seen through the others
    at = {}
    def pt(x, y):
        if (x, y) not in at: at[x, y] = len(P); P.append((x * CELL, y * CELL, 0)); T.append((l, min(1, math.hypot(x, y) / N)))
        return at[x, y]
    for y in range(-N, N):
        for x in range(-N, N):
            if max(math.hypot(a, b) for a in (x, x + 1) for b in (y, y + 1)) > N: continue
            q = [pt(x, y), pt(x + 1, y), pt(x, y + 1), pt(x + 1, y + 1)]
            F += [(q[0], q[1], q[3]), (q[0], q[3], q[2])]
P += [(0, 0, -16384), (0, 0, 16384)]; T += [(0, 1), (0, 1)]; P = np.array(P, '<f4'); T = np.array(T, '<f4'); F = np.array(F, '<u4'); n = len(P)     # the last two: a tall box, so the engine never drops it
text = b'\0mist\0tremor_mist\0'; text += b'\0' * (-len(text) % 4); o = 16 + 27 * 4; om = o + len(text); mesh = struct.pack('<6I', 1, 6, 0, n, 0, len(F)); ov = om + len(mesh)
A = [(0, 7, 3, P), (1, 7, 2, T), (2, 7, 3, np.tile(np.array([[0, 0, 1]], '<f4'), (n, 1)))]; va = b''; data = b''; od = ov + 20 * len(A)
for t, f, k, a in A: va += struct.pack('<5I', t, 0, f, k, od + len(data)); data += a.tobytes()
ot = od + len(data); tri = F.tobytes(); size = ot + len(tri)
hdr = b'INTERQUAKEMODEL\0' + struct.pack('<27I', 2, size, 0, len(text), o, 1, om, len(A), n, ov, len(F), ot, 0, *[0] * 14); assert len(hdr) == o
open(D + 'models/mist_field.iqm', 'wb').write(hdr + text + mesh + va + data + tri); print(n, 'vertices', len(F), 'triangles', size)
