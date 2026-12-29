#!/usr/bin/env python3
"""models/mist_field.iqm: the disc the ground mist is drawn on (glsl/tremor_mist.glsl). Four layers of rings; texcoord x = layer 0..3, y = 0 in the middle .. 1 at the rim."""
import os, sys, math, struct, numpy as np
H = os.path.dirname(os.path.abspath(__file__)); D = H + '/../../../'
RING = [0, 70, 140, 220, 310, 420, 550, 700, 880, 1090, 1340, 1640, 2000, 2450]; SEG = 44; LAYERS = 4
P, T, F = [], [], []
for l in range(LAYERS - 1, -1, -1):                                                                  # the lowest layer last: nearest to the ground, seen through the others
    b = len(P)
    for i, r in enumerate(RING):
        for s in range(SEG): a = 2 * math.pi * (s + .5 * (i % 2)) / SEG; P.append((r * math.cos(a), r * math.sin(a), 0)); T.append((l, r / RING[-1]))
    for i in range(len(RING) - 1):
        for s in range(SEG):
            q = [b + i * SEG + s, b + i * SEG + (s + 1) % SEG, b + (i + 1) * SEG + s, b + (i + 1) * SEG + (s + 1) % SEG]
            F += [(q[0], q[2], q[3]), (q[0], q[3], q[1])] if i % 2 == 0 else [(q[0], q[2], q[1]), (q[1], q[2], q[3])]
P += [(0, 0, -16384), (0, 0, 16384)]; T += [(0, 1), (0, 1)]; P = np.array(P, '<f4'); T = np.array(T, '<f4'); F = np.array(F, '<u4'); n = len(P)     # the last two: a tall box, so the engine never drops it
text = b'\0mist\0tremor_mist\0'; text += b'\0' * (-len(text) % 4); o = 16 + 27 * 4; om = o + len(text); mesh = struct.pack('<6I', 1, 6, 0, n, 0, len(F)); ov = om + len(mesh)
A = [(0, 7, 3, P), (1, 7, 2, T), (2, 7, 3, np.tile(np.array([[0, 0, 1]], '<f4'), (n, 1)))]; va = b''; data = b''; od = ov + 20 * len(A)
for t, f, k, a in A: va += struct.pack('<5I', t, 0, f, k, od + len(data)); data += a.tobytes()
ot = od + len(data); tri = F.tobytes(); size = ot + len(tri)
hdr = b'INTERQUAKEMODEL\0' + struct.pack('<27I', 2, size, 0, len(text), o, 1, om, len(A), n, ov, len(F), ot, 0, *[0] * 14); assert len(hdr) == o
open(D + 'models/mist_field.iqm', 'wb').write(hdr + text + mesh + va + data + tri); print(n, 'vertices', len(F), 'triangles', size)
