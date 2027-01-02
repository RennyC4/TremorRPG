"""Stand-ins for fast-simplification and xatlas, so that the creatures can be built with numpy alone (2027-01-02).
  simplify(v, f, tris, keep)    edge collapses by quadric error; keep(v) > 1 holds on to more triangles there
  unwrap(V, F, size, pad, dens) cuts the mesh into pieces that face one way each and packs them: (faces into the new points, uv 0..1, number of pieces)"""
import heapq
import numpy as np
def simplify(v, f, tris, keep=None):
    v = np.array(v, float); f = np.array(f, int); n = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]); a = np.linalg.norm(n, axis=1); ok = a > 1e-14; f, n, a = f[ok], n[ok], a[ok]; n = n / a[:, None]; d = -(n * v[f[:, 0]]).sum(1); p = np.c_[n, d]; K = p[:, :, None] * p[:, None, :] * a[:, None, None]
    if keep is not None: K = K * keep(v[f].mean(1))[:, None, None]
    Q = np.zeros((len(v), 4, 4)); [np.add.at(Q, f[:, k], K) for k in range(3)]
    T = [list(map(int, t)) for t in f]; alive = [True] * len(T); VT = [set() for _ in v]; ver = [0] * len(v); P = [tuple(x) for x in v]
    for i, t in enumerate(T):
        for c in t: VT[c].add(i)
    def cost(i, j):
        q = Q[i] + Q[j]; A = q[:3, :3]; b = -q[:3, 3]; m = (np.array(P[i]) + P[j]) * .5; tr = (A[0, 0] + A[1, 1] + A[2, 2]) * 1e-3 + 1e-12; A = A + np.eye(3) * tr; b = b + m * tr
        x = np.linalg.solve(A, b); l = np.array(P[i]) - P[j]; L = l @ l
        if (x - m) @ (x - m) > L: x = m
        h = np.append(x, 1.); return max(0., h @ q @ h) + 1e-7 * L * L, x
    E = {(min(a_, b_), max(a_, b_)) for t in T for a_, b_ in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0]))}; e = np.array(sorted(E)); q = Q[e[:, 0]] + Q[e[:, 1]]; m = (v[e[:, 0]] + v[e[:, 1]]) * .5; L = ((v[e[:, 0]] - v[e[:, 1]]) ** 2).sum(1); tr = np.trace(q[:, :3, :3], axis1=1, axis2=2) * 1e-3 + 1e-12
    x = np.linalg.solve(q[:, :3, :3] + np.eye(3) * tr[:, None, None], (-q[:, :3, 3] + m * tr[:, None])[..., None])[..., 0]; far = ((x - m) ** 2).sum(1) > L; x[far] = m[far]; h_ = np.c_[x, np.ones(len(x))]; c0 = np.maximum(0, np.einsum('ni,nij,nj->n', h_, q, h_)) + 1e-7 * L * L
    H = [(c, int(i), int(j), 0, 0, tuple(y)) for c, (i, j), y in zip(c0, e, x)]; heapq.heapify(H); left = len(T)
    while left > tris and H:
        c, i, j, vi, vj, x = heapq.heappop(H)
        if ver[i] != vi or ver[j] != vj: continue
        both = VT[i] & VT[j]; ni = {k for t in VT[i] for k in T[t]}; nj = {k for t in VT[j] for k in T[t]}
        if len(ni & nj) - 2 != len(both) or not both: ver_ok = False
        else:
            ver_ok = True
            for s, o in ((i, j), (j, i)):
                for t in VT[s] - both:
                    a_, b_, c_ = [P[k] for k in T[t]]; A_, B_, C_ = [x if k == s else P[k] for k in T[t]]
                    u = [b_[q_] - a_[q_] for q_ in (0, 1, 2)]; w = [c_[q_] - a_[q_] for q_ in (0, 1, 2)]; n0 = (u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0]); u = [B_[q_] - A_[q_] for q_ in (0, 1, 2)]; w = [C_[q_] - A_[q_] for q_ in (0, 1, 2)]; n1 = (u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0])
                    dt = n0[0] * n1[0] + n0[1] * n1[1] + n0[2] * n1[2]
                    if dt <= 0 or dt * dt < .04 * (n0[0] ** 2 + n0[1] ** 2 + n0[2] ** 2) * (n1[0] ** 2 + n1[1] ** 2 + n1[2] ** 2): ver_ok = False; break
                if not ver_ok: break
        if not ver_ok: continue
        for t in both:
            alive[t] = False; left -= 1
            for k in T[t]: VT[k].discard(t)
        for t in VT[j]: T[t][T[t].index(j)] = i; VT[i].add(t)
        VT[j] = set(); P[i] = x; Q[i] = Q[i] + Q[j]; ver[i] += 1; ver[j] = -1
        for k in {k for t in VT[i] for k in T[t]} - {i}: c, y = cost(i, k); heapq.heappush(H, (c, i, k, ver[i], ver[k], tuple(y)))
    F = np.array([t for t, l in zip(T, alive) if l]); u, r = np.unique(F, return_inverse=True); return np.array([P[k] for k in u]), r.reshape(-1, 3)
def unwrap(V, F, size, pad=2, dens=None, bend=52, tone=None):
    V = np.asarray(V, float); F = np.asarray(F, int); n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); ar = np.linalg.norm(n, axis=1); n /= ar[:, None] + 1e-20
    _, w = np.unique(np.round(V, 6), axis=0, return_inverse=True); w = w.ravel(); ed = {}; nb = [[] for _ in F]                                    # neighbours by place, and only within one part
    for i, t in enumerate(F):
        for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])): ed.setdefault((min(w[a], w[b]), max(w[a], w[b])), []).append(i)
    for l in ed.values():
        for a in l:
            for b in l:
                if a != b and (tone is None or tone[a] == tone[b]): nb[a].append(b)
    ch = np.full(len(F), -1); C = []; lim = np.cos(np.radians(bend))
    for s in np.argsort(-ar):
        if ch[s] >= 0: continue
        k = len(C); m = n[s] * ar[s]; L = []; q = [(0., int(s))]; seen = {int(s)}
        while q:
            _, i = heapq.heappop(q); u = m / (np.linalg.norm(m) + 1e-20)
            if n[i] @ u < lim: continue
            ch[i] = k; L.append(i); m = m + n[i] * ar[i]
            for b in nb[i]:
                if ch[b] < 0 and b not in seen: seen.add(b); heapq.heappush(q, (1 - float(n[b] @ u), b))
        C.append(L)
    for _ in range(3):                                                      # crumbs go to the neighbour they share most with
        cnt = np.bincount(ch, minlength=len(C))
        for i in range(len(F)):
            if cnt[ch[i]] < 6:
                o = [ch[b] for b in nb[i] if ch[b] != ch[i] and cnt[ch[b]] >= 6]
                if o:
                    o = max(set(o), key=o.count); I = ch == o; u = (n[I] * ar[I][:, None]).sum(0)
                    if n[i] @ u / np.linalg.norm(u) > .25: ch[i] = o
    R = []
    for k in np.unique(ch):
        I = np.where(ch == k)[0]; u = (n[I] * ar[I][:, None]).sum(0); u /= np.linalg.norm(u) + 1e-20; x = np.cross(u, [0, 1, 0] if abs(u[1]) < .9 else [1, 0, 0]); x /= np.linalg.norm(x); y = np.cross(u, x); vs, loc = np.unique(F[I], return_inverse=True); p = np.c_[V[vs] @ x, V[vs] @ y]; best = None
        for a in np.radians(range(0, 90, 6)): c, s_ = np.cos(a), np.sin(a); r = p @ np.array([[c, -s_], [s_, c]]); e = np.ptp(r, 0); best = min(best, (e[0] * e[1], a), key=lambda z: z[0]) if best else (e[0] * e[1], a)
        c, s_ = np.cos(best[1]), np.sin(best[1]); r = p @ np.array([[c, -s_], [s_, c]]); r -= r.min(0); z = 1. if dens is None else float(np.average(dens(V[F[I]].mean(1)), weights=ar[I] + 1e-12)); r *= z
        if np.ptp(r[:, 1]) > np.ptp(r[:, 0]): r = r[:, ::-1]
        R.append((I, vs, loc.reshape(-1, 3), r, r.max(0)))
    o = sorted(range(len(R)), key=lambda k: -R[k][4][1])
    def pack(sc):                                                           # on a skyline, lowest place first
        sky = np.zeros(size, int); at = {}
        for k in o:
            w_, h_ = np.ceil(R[k][4] * sc).astype(int) + 2 * pad + 1
            if w_ > size: return None
            top = np.lib.stride_tricks.sliding_window_view(sky, w_).max(1); x = int(np.argmin(top)); y = int(top[x])
            if y + h_ > size: return None
            at[k] = (x + pad, y + pad); sky[x:x + w_] = y + h_
        return at
    lo, hi = 0., size / np.sqrt(sum(r[4][0] * r[4][1] for r in R))
    for _ in range(14):
        m = (lo + hi) / 2
        if pack(m): lo = m
        else: hi = m
    at = pack(lo); ff = np.zeros((len(F), 3), int); uv = []; b = 0
    for k, (I, vs, loc, r, _) in enumerate(R): ff[I] = loc + b; uv.append((r * lo + at[k] + .5) / size); b += len(vs)
    uv = np.concatenate(uv); return ff, uv, len(R), lo
