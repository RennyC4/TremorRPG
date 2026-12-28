"""Texture alignment of the compiled maps: where two faces with the same texture meet in a flat or gently bent surface, the picture has to run
on across the edge. Lists the length of the edges where it jumps, per texture, and stretched faces.
  python texalign.py bsps/town1.bsp ...      (-v = also where)
Textures drawn by glsl/tremor_rock.glsl don't use the map's own texture coordinates, so they are left out."""
import sys, os, math, collections
import numpy as np
H = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, H + '/../maps'); sys.dont_write_bytecode = True
from rend import Bsp
SKIP = ('skip', 'clip', 'trigger', 'origin', 'hint', 'null')
def rockmats():
    f = H + '/../../../scripts/tremor_rock.shader'
    return {l.strip() for l in open(f) if l.strip() and not l[0] in '/{}\t ' } - {'tr_barkm'} if os.path.exists(f) else set()
def faces(b):
    """-> list of (texture name, points, normal, s vec, t vec, w, h, model)"""
    own = np.zeros(len(b.f), int); O = []
    for i, m in enumerate(b.m): own[m['ff']:m['ff'] + m['nf']] = i
    for fi, f in enumerate(b.f):
        ti = b.ti[f['ti']]; nm, w, h, _ = b.mt[ti['m']]
        if nm in SKIP or nm[:1] in '*{': continue
        se = b.se[f['fe']:f['fe'] + f['ne']]; ed = b.e[np.abs(se)]; P = b.v[np.where(se >= 0, ed[:, 0], ed[:, 1])].astype(float); n = b.pl[f['p']]['n'].astype(float) * (-1 if f['side'] else 1)
        O.append((nm, P, n, ti['s'].astype(float), ti['t'].astype(float), w, h, int(own[fi])))
    return O
def check(path, bend=40, tol=.02, verbose=False, rock=()):
    b = Bsp(path); F = [f for f in faces(b) if f[0] not in rock]; cb = math.cos(math.radians(bend)); G = collections.defaultdict(list); C = 64.
    for i, (nm, P, *_ ) in enumerate(F):                    # faces by cell
        lo = np.floor((P.min(0) - 1) / C).astype(int); hi = np.floor((P.max(0) + 1) / C).astype(int)
        if np.prod(hi - lo + 1) > 4000: hi = np.minimum(hi, lo + 15)
        for x in range(lo[0], hi[0] + 1):
            for y in range(lo[1], hi[1] + 1):
                for z in range(lo[2], hi[2] + 1): G[(nm, x, y, z)].append(i)
    tot = collections.Counter(); bad = collections.Counter(); W = collections.defaultdict(list); st = collections.Counter(); area = collections.Counter()
    def inside(P, n, q):                                      # q on the face (edges count)
        if abs((q - P[0]) @ n) > .15: return False
        E = np.roll(P, -1, 0) - P; c = np.cross(E, q - P) @ n; return (c < .15 * np.linalg.norm(E, axis=1) + 1e-6).all() or (c > -.15 * np.linalg.norm(E, axis=1) - 1e-6).all()
    for i, (nm, P, n, s, t, w, h, m) in enumerate(F):
        A = np.linalg.norm(sum(np.cross(P[k] - P[0], P[k + 1] - P[0]) for k in range(1, len(P) - 1))) / 2; area[nm] += A
        su, tu = [v[:3] - n * (v[:3] @ n) for v in (s, t)]; a, d = np.linalg.norm(su), np.linalg.norm(tu); k = np.linalg.svd(np.stack([su / w, tu / h]), compute_uv=False)
        if k[1] < 1e-9 or k[0] / k[1] > 1.6: st[nm] += A
        Q = np.roll(P, -1, 0)
        for p, q in zip(P, Q):
            L = np.linalg.norm(q - p)
            if L < 2: continue
            c = (p + q) / 2; hit = None
            for j in G.get((nm, *np.floor(c / C).astype(int)), ()):
                if j == i: continue
                f = F[j]
                if f[2] @ n < cb or not inside(f[1], f[2], c): continue
                hit = f; break
            if hit is None: continue
            tot[nm] += L; e = 0
            for r in (.2, .5, .8):
                x = p + (q - p) * r; ds = (x @ s[:3] + s[3] - x @ hit[3][:3] - hit[3][3]) / w; dt = (x @ t[:3] + t[3] - x @ hit[4][:3] - hit[4][3]) / h; e = max(e, abs(ds - round(ds)), abs(dt - round(dt)))
            if e > tol: bad[nm] += L; W[nm].append((L, c.round().astype(int).tolist(), round(e, 2)))
    return tot, bad, st, area, W
if __name__ == '__main__':
    v = '-v' in sys.argv; R = rockmats(); S = []
    for p in [a for a in sys.argv[1:] if a[0] != '-']:
        tot, bad, st, area, W = check(p, rock=R); T, B = sum(tot.values()), sum(bad.values()); S.append((B, T, os.path.basename(p)))
        print(f'{os.path.basename(p):22} jumps {B:8.0f} of {T:8.0f} units of joins ({100 * B / max(T, 1):3.0f}%)  stretched {100 * sum(st.values()) / max(1, sum(area.values())):3.0f}%   ' + ', '.join(f'{n} {b:.0f}/{tot[n]:.0f}' for n, b in bad.most_common(6)), flush=True)
        if v:
            for n in bad:
                for L, c, e in sorted(W[n], key=lambda w: -w[0])[:6]: print('      ', n, 'length %.0f' % L, 'at', c, 'off by', e)
