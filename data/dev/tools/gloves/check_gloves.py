#!/usr/bin/env python3
"""Offline checks for the Padded Gloves (gloves0.glb / gloves0_f.glb) in every animation of the player rig.

The gloves are rebuilt with make_gloves.py (into a temp dir) and the result must be byte-identical to the
GLB being checked, so the checks know which vertex is what. Then, for the bind pose and NFRAMES frames of
every animation (body and gloves skinned with lbs.py, the gloves with the weights stored in the GLB):
  hand    every glove corner vertex vs the body vertex it was made from: the gap along the posed body
          normal (< 0 = skin through the glove; < 1 mm = thin);
  fore    body vertices under the cuff (ends excluded): signed distance to the cuff's outer surface
          (> -1 mm = skin through / touching the cuff);
  shell   glove vertices under the cuff: signed distance to the cuff's outer surface (> 0 = through);
  other   cuff vertices inside another part of the body (torso, legs, the upper arm), 5 to 40 mm deep,
          compared with the bare forearm (skin pushed out by CUFF_OFF) in the same frames.
Signed distance = to the nearest triangle's closest point, sign from the smooth normal there.

Run: python3 check_gloves.py <models dir with player_m/f.glb> <dir with gloves0(_f).glb>
"""
import contextlib
import io
import os
import sys
import tempfile

import numpy as np
from scipy.spatial import cKDTree

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'greaves'))
sys.path.insert(0, HERE)
import make_greaves as mg  # noqa: E402
import lbs  # noqa: E402
import make_gloves as gl  # noqa: E402

NFRAMES = 8
K = 24
DEEP = 0.04   # 'inside the body' only counts down to this depth (the body isn't a closed surface: far
              # from it the sign of the distance means nothing)


def load(path):
    js, b = mg.glb_load(path)
    prim = js['meshes'][0]['primitives'][0]
    P = mg.acc_f(js, b, prim['attributes']['POSITION']).astype(np.float64)
    F = mg.acc_raw(js, b, prim['indices']).reshape(-1, 3).astype(np.int64)
    J = mg.acc_raw(js, b, prim['attributes']['JOINTS_0']).astype(np.int64)
    W = mg.acc_f(js, b, prim['attributes']['WEIGHTS_0']).astype(np.float64)
    return js, b, P, F, J, W


def closest_on_tris(p, A, B, C):
    """p: n x 3, A/B/C: n x k x 3 -> closest points n x k x 3, squared distances n x k"""
    p = p[:, None, :]
    ab = B - A
    ac = C - A
    n = np.cross(ab, ac)
    nn = np.einsum('nki,nki->nk', n, n) + 1e-30
    t = np.einsum('nki,nki->nk', p - A, n) / nn
    q = p - t[..., None] * n
    v2 = q - A
    d00 = np.einsum('nki,nki->nk', ab, ab)
    d01 = np.einsum('nki,nki->nk', ab, ac)
    d11 = np.einsum('nki,nki->nk', ac, ac)
    d20 = np.einsum('nki,nki->nk', v2, ab)
    d21 = np.einsum('nki,nki->nk', v2, ac)
    den = d00 * d11 - d01 * d01 + 1e-30
    v = (d11 * d20 - d01 * d21) / den
    w = (d00 * d21 - d01 * d20) / den
    inside = (v >= 0) & (w >= 0) & (v + w <= 1)
    best = np.where(inside[..., None], q, np.nan)
    bd = np.where(inside, np.einsum('nki,nki->nk', p - q, p - q), np.inf)
    for X, Y in ((A, B), (B, C), (C, A)):
        e = Y - X
        s = np.clip(np.einsum('nki,nki->nk', p - X, e) / (np.einsum('nki,nki->nk', e, e) + 1e-30), 0, 1)
        c = X + s[..., None] * e
        dd = np.einsum('nki,nki->nk', p - c, p - c)
        better = dd < bd
        bd = np.where(better, dd, bd)
        best = np.where(better[..., None], c, best)
    return best, bd


def signed_dist(pts, V, F, VN):
    """signed distance of pts to the surface (V, F), + outside, sign from the smooth normals VN"""
    if len(pts) == 0:
        return np.zeros(0)
    tree = cKDTree(V[F].mean(1))
    k = min(K, len(F))
    _, idx = tree.query(pts, k=k)
    A, B, C = V[F[idx, 0]], V[F[idx, 1]], V[F[idx, 2]]
    q, d2 = closest_on_tris(pts, A, B, C)
    j = np.argmin(d2, axis=1)
    r = np.arange(len(pts))
    qq = q[r, j]
    tri = F[idx[r, j]]
    a0, b0, c0 = V[tri[:, 0]], V[tri[:, 1]], V[tri[:, 2]]
    v0, v1, v2 = b0 - a0, c0 - a0, qq - a0
    d00 = np.einsum('ni,ni->n', v0, v0)
    d01 = np.einsum('ni,ni->n', v0, v1)
    d11 = np.einsum('ni,ni->n', v1, v1)
    d20 = np.einsum('ni,ni->n', v2, v0)
    d21 = np.einsum('ni,ni->n', v2, v1)
    den = d00 * d11 - d01 * d01 + 1e-30
    lv = (d11 * d20 - d01 * d21) / den
    lw = (d00 * d21 - d01 * d20) / den
    lu = 1 - lv - lw
    fn = lu[:, None] * VN[tri[:, 0]] + lv[:, None] * VN[tri[:, 1]] + lw[:, None] * VN[tri[:, 2]]
    sgn = np.sign(np.einsum('ni,ni->n', pts - qq, fn))
    sgn[sgn == 0] = 1
    return np.sqrt(d2[r, j]) * sgn


def inside(sd):
    return (sd < -0.005) & (sd > -DEEP)


def run(models, gloves_dir, tag):
    body_path = os.path.join(models, 'player_m.glb' if tag == 'male' else 'player_f.glb')
    glove_path = os.path.join(gloves_dir, 'gloves0.glb' if tag == 'male' else 'gloves0_f.glb')
    with tempfile.TemporaryDirectory() as tmp:
        rebuilt = os.path.join(tmp, 'g.glb')
        with contextlib.redirect_stdout(io.StringIO()):
            res = gl.make(body_path, rebuilt, tag, None)
        same = open(rebuilt, 'rb').read() == open(glove_path, 'rb').read()
    assert same, f'{glove_path} is not what make_gloves.py builds now'

    bjs, bb, BP, BF, BJ, BW = load(body_path)
    gjs, gb, GP, GF, GJ, GW = load(glove_path)
    assert [bjs['nodes'][j]['name'] for j in bjs['skins'][0]['joints']] == \
        [gjs['nodes'][j]['name'] for j in gjs['skins'][0]['joints']], 'different skeletons'
    names, jpos = mg.joint_positions(bjs, bb)
    rig = lbs.Rig(bjs, bb)

    # which glove vertices / triangles are what (vertex order: hand L, cuff L, hand R, cuff R)
    tests = []
    off = 0
    for (hand, cuff), side in zip(res['parts'], (1, -1)):
        nh = len(hand['V'])
        nc = len(cuff['V'])
        rows, ncol = cuff['grid']
        # hand: corner vertices and the body vertices they were made from
        corner_g, corner_b = [], []
        seen = set()
        for k, t in enumerate(hand['Fl']):
            for c in range(3):
                if t[c] in seen:
                    continue
                seen.add(t[c])
                corner_g.append(off + 6 * k + c)
                corner_b.append(hand['rep'][t[c]])
        corner_g = np.array(corner_g)
        corner_b = np.array(corner_b)
        E, H, L, d, up, fw = gl.arm_axis(jpos, side)
        keep = (BP[corner_b] - H) @ d > gl.CUFF_PAST - gl.LIP_IN - 0.002   # under the cuff: the 'shell' test
        corner_g, corner_b = corner_g[keep], corner_b[keep]
        # cuff outer surface: triangles not touching the lip rows
        cF = cuff['F']
        lipv = np.zeros(nc, bool)
        lipv[:ncol] = True
        lipv[-ncol:] = True
        outerF = cF[~lipv[cF].any(1)] + off + nh
        # body vertices under the cuff, glove vertices under the cuff
        s = (BP - E) @ d
        arm = BP[:, 0] * side > 0.15
        fore_b = np.nonzero(arm & (s > cuff['s0'] + 0.012) & (s < cuff['s1'] - gl.LIP_IN - 0.004))[0]
        ag = (GP[off:off + nh] - H) @ d
        shell_g = off + np.nonzero((ag > -gl.HAND_CUT + 0.002) & (ag < gl.CUFF_PAST - gl.LIP_IN - 0.002))[0]
        cuff_v = np.arange(off + nh + ncol, off + nh + nc - ncol)       # without the lips
        # the rest of the body: away from this forearm and hand
        tc = BP[BF].mean(1)
        st = (tc - E) @ d
        restF = BF[~((tc[:, 0] * side > 0.15) & (st > -0.03))]
        tests.append(dict(corner_g=corner_g, corner_b=corner_b, outerF=outerF, fore_b=fore_b,
                          shell_g=shell_g, cuff_v=cuff_v, restF=restF))
        off += nh + nc
    assert off == len(GP)

    def measure(Pb, Pg):
        BN = gl.welded_normals(Pb, BF)
        r = {'hand': [], 'fore': [], 'shell': [], 'other': [], 'other_ref': []}
        for t in tests:
            gap = np.einsum('ni,ni->n', Pg[t['corner_g']] - Pb[t['corner_b']], BN[t['corner_b']])
            r['hand'].append(gap)
            oF = t['outerF']
            ON = gl.welded_normals(Pg, oF)
            r['fore'].append(signed_dist(Pb[t['fore_b']], Pg, oF, ON))
            r['shell'].append(signed_dist(Pg[t['shell_g']], Pg, oF, ON))
            restN = gl.welded_normals(Pb, t['restF'])
            r['other'].append(signed_dist(Pg[t['cuff_v']], Pb, t['restF'], restN))
            ref = Pb[t['fore_b']] + BN[t['fore_b']] * gl.CUFF_OFF      # bare forearm + CUFF_OFF
            r['other_ref'].append(signed_dist(ref, Pb, t['restF'], restN))
        return {k: np.concatenate(v) for k, v in r.items()}

    def line(m):
        return (f"hand: thin<1mm {(m['hand'] < 0.001).sum()}, through {(m['hand'] < 0).sum()} "
                f"(min gap {m['hand'].min() * 1000:+.2f} mm) | forearm through cuff {(m['fore'] > -0.001).sum()} "
                f"(closest {-m['fore'].max() * 1000:+.2f} mm) | glove out of cuff {(m['shell'] > 0).sum()} "
                f"(closest {-m['shell'].max() * 1000:+.2f} mm) | cuff in body >5mm {inside(m['other']).sum()} "
                f"(bare-arm ref {inside(m['other_ref']).sum()})")

    m = measure(BP, GP)
    print(f'{tag}: {len(m["hand"])} glove corners, {len(m["fore"])} forearm verts under the cuff, '
          f'{len(m["shell"])} glove verts under the cuff, {len(m["other"])} cuff verts')
    print(f'  bind pose  {line(m)}')
    tot = {k: [] for k in ('hand', 'thin', 'fore', 'shell')}
    rows = []
    for ai, an in enumerate(rig.anims):
        agg = {k: [] for k in ('hand', 'thin', 'fore', 'shell', 'other', 'ref')}
        mins = []
        for f in range(NFRAMES):
            mats = rig.pose_matrices(ai, an['duration'] * f / NFRAMES)
            Pb = lbs.skin(BP, BJ, BW, mats)
            Pg = lbs.skin(GP, GJ, GW, mats)
            m = measure(Pb, Pg)
            agg['hand'].append((m['hand'] < 0).mean())
            agg['thin'].append((m['hand'] < 0.001).mean())
            agg['fore'].append((m['fore'] > -0.001).mean())
            agg['shell'].append((m['shell'] > 0).mean())
            agg['other'].append(inside(m['other']).sum())
            agg['ref'].append(inside(m['other_ref']).sum())
            o = m['other'][m['other'] > -DEEP]
            mins.append((m['hand'].min(), m['fore'].max(), m['shell'].max(), o.min() if len(o) else 0.0))
        mins = np.array(mins)
        for k in tot:
            tot[k].append(np.mean(agg[k]))
        rows.append((an['name'], max(agg['hand']) * 100, mins[:, 0].min() * 1000, max(agg['fore']) * 100,
                     mins[:, 1].max() * 1000, max(agg['shell']) * 100, mins[:, 2].max() * 1000,
                     max(agg['other']), max(agg['ref']), mins[:, 3].min() * 1000))
    print(f'  {len(rig.anims)} animations x {NFRAMES} frames, worst frame of each:')
    print('    animation      hand-thru%  min gap  fore-thru%  fore max  shell-out%  shell max  cuff-in-body  (bare ref)  deepest')
    for r in rows:
        print(f'    {r[0]:14s} {r[1]:8.2f} {r[2]:+8.2f} {r[3]:10.2f} {r[4]:+9.2f} {r[5]:10.2f} {r[6]:+10.2f} '
              f'{r[7]:12d} {r[8]:11d} {r[9]:+9.1f}')
    print(f'  mean over all frames: hand through {np.mean(tot["hand"]) * 100:.3f}%, thin {np.mean(tot["thin"]) * 100:.3f}%, '
          f'forearm through cuff {np.mean(tot["fore"]) * 100:.3f}%, glove through cuff {np.mean(tot["shell"]) * 100:.3f}%')


def main():
    models = sys.argv[1]
    gloves_dir = sys.argv[2]
    for tag in ('male', 'female'):
        run(models, gloves_dir, tag)


if __name__ == '__main__':
    main()
