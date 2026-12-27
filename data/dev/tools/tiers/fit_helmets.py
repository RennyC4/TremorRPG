#!/usr/bin/env python3
"""Fit the tier helmets over the hair: bulges the back of each shell where the head would come through.
Writes helmet_<tier>_f.glb (female) and updates helmet_<tier>.glb (male) in place; safe to run again.
Helmet space: x forward, y up, z sideways, origin at the attach point on the head bone.
Run: python3 fit_helmets.py <models dir>"""
import os, sys, json, struct
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'greaves'))
from make_greaves import glb_load, acc_f, acc_raw

C = np.array([0.0, 0.08, 0.0])   # middle of the skull
# attach point relative to the head joint in body space: the female offset in cl_player / cl_hud_doll
BODIES = {'': ('player_m', (0, 0, 0)), '_f': ('player_f', (0, -0.01, 0.01))}

def node_matrix(js, i):
    par = {c: p for p, n in enumerate(js['nodes']) for c in n.get('children', [])}
    n = js['nodes'][i]
    x, y, z, w = n.get('rotation', [0, 0, 0, 1])
    m = np.eye(4)
    m[:3, :3] = np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)],
                          [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]]) * n.get('scale', [1, 1, 1])
    m[:3, 3] = n.get('translation', [0, 0, 0])
    return node_matrix(js, par[i]) @ m if i in par else m

def head_points(models, body, off):
    js, b = glb_load(f'{models}/{body}.glb')
    head = node_matrix(js, [i for i, n in enumerate(js['nodes']) if n.get('name') == 'mixamorig:Head'][0])[:3, 3]
    pr = js['meshes'][0]['primitives'][0]
    P = acc_f(js, b, pr['attributes']['POSITION'])
    F = acc_raw(js, b, pr['indices']).reshape(-1, 3)
    P = np.concatenate([P, P[F].mean(1)]) - head - off
    H = np.stack([P[:, 2], P[:, 1], P[:, 0]], 1)  # match helmet space: face is +X
    return H[(H[:, 1] > 0.02) & (H[:, 1] < 0.3) & (np.abs(H[:, 2]) < 0.13) & (H[:, 0] < -0.02)]

def polar(P):
    d = P - C
    r = np.linalg.norm(d, axis=1)
    return d / (r[:, None] + 1e-12), r

def fit(src, dst, hair):
    js, b = glb_load(src)
    binc = bytearray(b)
    items, done = [], set()
    for i, n in enumerate(js['nodes']):
        if 'mesh' in n:
            for pr in js['meshes'][n['mesh']]['primitives']:
                a = pr['attributes']['POSITION']
                if a not in done:
                    done.add(a)
                    # Fit in the generator's original local helmet space. The GLB root
                    # carries the game attachment rotation/translation; applying it here
                    # would compare rotated helmet vertices against unrotated head points.
                    m = np.eye(4)
                    items.append((a, m, acc_f(js, b, a)))
    V = np.concatenate([p for _, _, p in items])
    vd, vr = polar(V)
    hd, hr = polar(hair)
    # for every hair point: the inner radius of the helmet in that direction, and the stretch it needs
    need = np.zeros(len(hd))
    for k in range(len(hd)):
        near = vd @ hd[k] > 0.985
        if near.any():
            need[k] = max(0.0, hr[k] + 0.007 - np.percentile(vr[near], 5))
    # widen, then average: a smooth dome that still clears every hair point
    close = hd @ hd.T > np.cos(np.radians(11))
    wide = np.array([need[c].max() for c in close])
    need = np.array([wide[c].mean() for c in close])
    for a, m, P in items:
        d, r = polar(P)
        k = np.zeros(len(P))
        for s in range(0, len(P), 500):
            ang = np.arccos(np.clip(d[s:s+500] @ hd.T, -1, 1))
            fall = np.clip((np.radians(40) - ang) / np.radians(32), 0, 1)     # full within 8 degrees
            fall = fall * fall * (3 - 2 * fall)
            k[s:s+500] = (need * fall).max(1)
        Q = C + d * (r + k)[:, None]     # push out, never scale: ornaments keep their size
        Q = ((Q - m[:3, 3]) @ np.linalg.inv(m[:3, :3]).T).astype(np.float32)
        acc = js['accessors'][a]
        bv = js['bufferViews'][acc['bufferView']]
        off = bv.get('byteOffset', 0) + acc.get('byteOffset', 0)
        stride = bv.get('byteStride', 0) or 12
        for i, row in enumerate(Q):
            binc[off+i*stride:off+i*stride+12] = row.tobytes()
        acc['min'], acc['max'] = Q.min(0).tolist(), Q.max(0).tolist()
    j = json.dumps(js, separators=(',', ':')).encode()
    j += b' ' * (-len(j) % 4)
    binc += b'\0' * (-len(binc) % 4)
    with open(dst, 'wb') as fh:
        fh.write(struct.pack('<4sII', b'glTF', 2, 28 + len(j) + len(binc)))
        fh.write(struct.pack('<I4s', len(j), b'JSON') + j + struct.pack('<I4s', len(binc), b'BIN\0') + binc)
    return need.max()

if __name__ == '__main__':
    models = sys.argv[1]
    hair = {s: head_points(models, *v) for s, v in BODIES.items()}
    for t in sys.argv[2:] or ('padded', 'iron', 'steel', 'mithril', 'sunstone', 'aether'):
        src = f'{models}/helmet_{t}.glb'
        # female first: it starts from the unfitted male shell
        print(t, fit(src, f'{models}/helmet_{t}_f.glb', hair['_f']), fit(src, src, hair['']))
