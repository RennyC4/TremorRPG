#!/usr/bin/env python3
"""models/dusk_far.iqm: Castle Dracula and its mountain as they are seen from far away (client/cl_dusk.qc draws it inside the draw distance, smaller and nearer, so it looks
just as big as the real one). The castle is models/castle_far.glb (maps/dusk_trees.py), the mountain comes from terrain/dusk.py. Origin: middle of the plateau at height 0."""
import os, sys, json, struct, math, numpy as np
H = os.path.dirname(os.path.abspath(__file__)); R = H + '/../../../'; sys.path.insert(0, H + '/../terrain'); sys.dont_write_bytecode = True
import dusk as D
d = open(R + 'models/castle_far.glb', 'rb').read(); n = struct.unpack_from('<I', d, 12)[0]; j = json.loads(d[20:20 + n]); b = d[28 + n:]
def acc(i): a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]; c = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[a['type']]; return np.frombuffer(b, {5126: '<f4', 5123: '<u2', 5125: '<u4'}[a['componentType']], a['count'] * c, v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, c)
for i, nm in ((0, 'castle_far'), (1, 'castle_far_glow')): v = j['bufferViews'][j['images'][i]['bufferView']]; open(R + f'textures/{nm}.jpg', 'wb').write(b[v['byteOffset']:v['byteOffset'] + v['byteLength']])
q = j['meshes'][0]['primitives'][0]; P = acc(q['attributes']['POSITION']) * 30; P = np.stack([P[:, 2], P[:, 0], P[:, 1]], 1); T = acc(q['attributes']['TEXCOORD_0']); F = acc(q['indices']).reshape(-1, 3)
c, s = math.cos(D.YAW), math.sin(D.YAW); P = np.stack([P[:, 0] * c - P[:, 1] * s, P[:, 0] * s + P[:, 1] * c, P[:, 2] + D.TOP], 1); parts = [('tremor_dusk_far_castle', P, T, F)]
h = np.load(D.WORK + '/shape.npz')['h']; A = 112; RR = [0, 900, 1700, 1960, 2080, 2240, 2450, 2700, 2950, 3200, 3450, 3700, 4000, 4300, 4650, 5000, 5400, 5900, 6500, 7300]; V, U = [], []
for r in RR:
    for a in range(A + 1): t = 2 * math.pi * a / A; z = D.at(h, D.C[0] + r * math.cos(t), D.C[1] + r * math.sin(t)); V.append((r * math.cos(t), r * math.sin(t), z - 40 - (400 if r == RR[-1] else 0))); U.append((a / A * 18, (r + z) / 1400))
f = []
for i in range(len(RR) - 1):
    for a in range(A): p = i * (A + 1) + a; f += [(p, p + A + 1, p + A + 2), (p, p + A + 2, p + 1)]
parts.append(('tremor_dusk_far_rock', np.array(V), np.array(U), np.array(f)))
text = b'\0'; mesh = []; VV, TT, FF = [], [], []; nv = nf = 0
for m, P, T, F in parts: o = len(text); text += m.encode() + b'\0'; mesh.append(struct.pack('<6I', o, o, nv, len(P), nf, len(F))); VV.append(P); TT.append(T); FF.append(F + nv); nv += len(P); nf += len(F)
VV = np.vstack(VV).astype('<f4'); TT = np.vstack(TT).astype('<f4'); FF = np.vstack(FF).astype('<u4'); N = np.zeros_like(VV); fn = np.cross(VV[FF[:, 1]] - VV[FF[:, 0]], VV[FF[:, 2]] - VV[FF[:, 0]]); [np.add.at(N, FF[:, k], fn) for k in range(3)]; N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
# the winding must face outwards the way the engine wants it: the grass disc has the same order
text += b'\0' * (-len(text) % 4); o = 124; om = o + len(text); ms = b''.join(mesh); ov = om + len(ms); L = [(0, 7, 3, VV), (1, 7, 2, TT), (2, 7, 3, N.astype('<f4'))]; od = ov + 20 * len(L); va = data = b''
for t, fm, k, a in L: va += struct.pack('<5I', t, 0, fm, k, od + len(data)); data += a.tobytes()
ot = od + len(data); hdr = b'INTERQUAKEMODEL\0' + struct.pack('<27I', 2, ot + FF.nbytes, 0, len(text), o, len(parts), om, len(L), nv, ov, nf, ot, 0, *[0] * 14)
open(R + 'models/dusk_far.iqm', 'wb').write(hdr + text + ms + va + data + FF.tobytes()); print(nv, 'vertices', nf, 'triangles', os.path.getsize(R + 'models/dusk_far.iqm') // 1024, 'KB', VV.min(0), VV.max(0))
