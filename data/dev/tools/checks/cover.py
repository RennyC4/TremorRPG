"""Is every visible bit of every brush really drawn? Compares a .map with its .bsp: points all over each side of each brush that no other brush
hides must lie on a face of the .bsp. Finds what holes.py (24 views from outside) can't see: facets that the compiler dropped inside a town.
    python cover.py <name.map> <name.bsp> [-v]       (props and towns; in a sealed dungeon the outside of the shell is left out)"""
import sys, os, math, re, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)) + '/../maps'); sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.dont_write_bytecode = True
from mapgeo import parse; from rend import Bsp
def facet(N, D, j, far=9000.):
    """the exact outline of side j: a huge square cut by all the other planes"""
    n = N[j]; a = np.eye(3)[int(np.argmin(np.abs(n)))]; u = np.cross(n, a); u /= np.linalg.norm(u); v = np.cross(n, u); W = [n * D[j] + u * x * far + v * y * far for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    for i in range(len(N)):
        if i == j: continue
        s = [p @ N[i] - D[i] for p in W]
        if max(s) <= 1e-4: continue
        o = []
        for k in range(len(W)):
            a_, b_, x, y = W[k], W[(k + 1) % len(W)], s[k], s[(k + 1) % len(W)]
            if x <= 1e-4: o.append(a_)
            if (x > 1e-4) != (y > 1e-4) and abs(x - y) > 1e-9: o.append(a_ + (b_ - a_) * (x / (x - y)))
        W = o
        if len(W) < 3: return np.zeros((0, 3))
    return np.array(W)
def check(mp, bs, verbose=False, sealed=False):
    B, E = parse(mp); b = Bsp(bs); mi = {}
    for i, e in enumerate(E):       # which model of the .bsp the brushes of each entity went to
        c = e.get('classname', ''); mi[i] = 0 if c == 'worldspawn' or c == 'func_group' or c.startswith('func_detail') else None
    used = sorted({x['e'] for x in B}); n = 0
    for i in used:
        if mi[i] is None: n += 1; mi[i] = n
    B = [x for x in B if not all(t in ('trigger', 'clip', 'skip', 'origin', 'hint') for t in x['tex'])]
    F = []; own = np.zeros(len(b.f), int)
    for q, m in enumerate(b.m): own[m['ff']:m['ff'] + m['nf']] = q
    off = {int(re.search(r'"model" "\*(\d+)', e)[1]): np.array([float(v) for v in re.search(r'"origin" "([^"]*)', e)[1].split()]) for e in re.findall(r'\{[^}]*\}', b.ents) if '"model" "*' in e and '"origin"' in e}
    for fi, f in enumerate(b.f): se = b.se[f['fe']:f['fe'] + f['ne']]; ed = b.e[np.abs(se)]; p = b.v[np.where(se >= 0, ed[:, 0], ed[:, 1])].astype(float) + off.get(own[fi], 0.); F.append((p, b.pl[f['p']]['n'].astype(float) * (-1 if f['side'] else 1)))
    fn = np.array([f[1] for f in F]); fd = np.array([f[0][0] @ f[1] for f in F]); f0 = np.array([f[0].min(0) for f in F]) - .15; f1 = np.array([f[0].max(0) for f in F]) + .15
    mn = np.array([x['mn'] for x in B]); mx = np.array([x['mx'] for x in B]); M = np.array([mi[x['e']] for x in B]); miss = []; tot = 0.
    for i, x in enumerate(B):
        for j, (n_, d) in enumerate(zip(x['N'], x['D'])):
            if x['tex'][j] in ('skip', 'trigger', 'clip', 'origin', 'hint') or x['tex'][j][0] == '*': continue
            P = facet(x['N'], x['D'], j)
            if len(P) < 3: continue
            c = P.mean(0); u = P[np.argmax(((P - c) ** 2).sum(1))] - c; u = u / np.linalg.norm(u); w = np.cross(n_, u); q = np.stack([(P - c) @ u, (P - c) @ w], 1); r = np.roll(q, -1, 0); A = abs((q[:, 0] * r[:, 1] - r[:, 0] * q[:, 1]).sum()) / 2
            if A < 3: continue
            ed = r - q; L = np.linalg.norm(ed, axis=1); keep = L > .05; q0, ed, L = q[keep], ed[keep], L[keep]; nn = np.stack([-ed[:, 1], ed[:, 0]], 1) / L[:, None]
            st = max(.8, math.sqrt(A / 60)); gx = np.arange(q[:, 0].min() + st / 2, q[:, 0].max(), st); gy = np.arange(q[:, 1].min() + st / 2, q[:, 1].max(), st); G = np.stack(np.meshgrid(gx, gy), -1).reshape(-1, 2)
            if not len(G): continue
            s = np.stack([((G - a) @ m) for a, m in zip(q0, nn)], 1); s = s if s.mean() > 0 else -s; G = G[(s > .25).all(1)]
            if not len(G): continue
            S = c + G[:, :1] * u + G[:, 1:] * w; O = S + n_ * .08; lo, hi = O.min(0), O.max(0); tot += A
            C = np.where((M == M[i]) & (mn <= hi + .01).all(1) & (mx >= lo - .01).all(1))[0]; hid = np.zeros(len(S), bool)
            for k in C:
                if k != i: hid |= (O @ B[k]['N'].T < B[k]['D'] + .001).all(1)
            S = S[~hid]
            if not len(S): continue
            K = np.where((fn @ n_ > .9994) & (f0 <= S.max(0)).all(1) & (f1 >= S.min(0)).all(1))[0]; ok = np.zeros(len(S), bool)
            for k in K:
                p, m = F[k]; z = np.abs((S - p[0]) @ m) < .12
                if not z.any(): continue
                e = np.roll(p, -1, 0) - p; l = np.linalg.norm(e, axis=1); g = l > .3; g = g if g.sum() > 2 else l > 1e-3; v = np.cross(m, e[g]) / l[g][:, None]; t = np.stack([(S - a) @ y for a, y in zip(p[g], v)], 1); ok |= z & ((t > -.12).all(1) | (t < .12).all(1))
            if (~ok).any(): miss.append(((~ok).sum() * st * st, i, x['tex'][j], S[~ok].mean(0), n_, len(x['N']), x['kv'].get('classname')))
    a = sum(q[0] for q in miss); print(f'{os.path.basename(bs):18} {len(B):5} brushes  not drawn {a:8.0f} of {tot:11.0f} units²  at {len(miss)} sides', flush=True)
    if verbose:
        for q in sorted(miss, key=lambda q: -q[0])[:14]: print(f'     {q[0]:7.1f}  brush {q[1]} {q[2]} ({q[5]} planes, {q[6]}) at {q[3].round(1).tolist()} facing {q[4].round(3).tolist()}')
    return miss
if __name__ == '__main__': a = [q for q in sys.argv[1:] if q[0] != '-']; check(a[0], a[1], '-v' in sys.argv)
