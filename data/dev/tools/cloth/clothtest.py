"""Offline test of the cape simulation in cl_cloth.qc (a line-for-line port of Cloth_CapeUpdate) on the real
player_m.glb animations, measuring how much of the skinned cape mesh ends up inside the skinned body.
World: engine axes (x fwd, y left, z up), metres."""
import sys
import numpy as np
sys.path.insert(0, 'tools/cloth')
import make_cloth as mc

R, C = 7, 5
N = R * C
OLD = '--old' in sys.argv

# ---- body + animation sampling
jb, bb = mc.glb_load(sys.argv[sys.argv.index('--models') + 1] + '/player_m.glb' if '--models' in sys.argv else 'in/player_m.glb')
nodes = jb['nodes']
names = {n.get('name'): i for i, n in enumerate(nodes)}
par = {}
for i, n in enumerate(nodes):
    for c in n.get('children', []):
        par[c] = i
pr = jb['meshes'][0]['primitives'][0]
BP = mc.glb_acc(jb, bb, pr['attributes']['POSITION']).astype(float)
BN = mc.glb_acc(jb, bb, pr['attributes']['NORMAL']).astype(float)
BJ = mc.glb_acc(jb, bb, pr['attributes']['JOINTS_0']).astype(int)
BW = mc.glb_acc(jb, bb, pr['attributes']['WEIGHTS_0']).astype(float)
sk = jb['skins'][0]
IBM = mc.glb_acc(jb, bb, sk['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
anims = {a['name']: a for a in jb['animations']}


def qslerp(a, b, t):
    d = np.dot(a, b)
    if d < 0:
        b = -b
        d = -d
    if d > 0.9995:
        r = a + (b - a) * t
        return r / np.linalg.norm(r)
    th = np.arccos(d)
    return (np.sin((1 - t) * th) * a + np.sin(t * th) * b) / np.sin(th)


def sample(anim, t):
    trs = {}
    for ch in anim['channels']:
        s = anim['samplers'][ch['sampler']]
        ti = mc.glb_acc(jb, bb, s['input'])
        vo = mc.glb_acc(jb, bb, s['output'])
        t2 = t % ti[-1] if ti[-1] > 0 else 0
        k = np.searchsorted(ti, t2) - 1
        k = max(0, min(k, len(ti) - 2))
        f = (t2 - ti[k]) / max(ti[k + 1] - ti[k], 1e-9)
        f = min(max(f, 0), 1)
        if ch['target']['path'] == 'rotation':
            v = qslerp(vo[k].astype(float), vo[k + 1].astype(float), f)
        else:
            v = vo[k] * (1 - f) + vo[k + 1] * f
        trs.setdefault(ch['target']['node'], {})[ch['target']['path']] = v
    G = {}

    def g(i):
        if i in G:
            return G[i]
        n = nodes[i]
        d = trs.get(i, {})
        M = np.eye(4)
        M[:3, :3] = mc.quat_to_mat(d.get('rotation', n.get('rotation', [0, 0, 0, 1]))) * np.array(d.get('scale', n.get('scale', [1, 1, 1])))
        M[:3, 3] = d.get('translation', n.get('translation', [0, 0, 0]))
        if i in par:
            M = g(par[i]) @ M
        G[i] = M
        return M
    for i in range(len(nodes)):
        g(i)
    return G


E = np.array([[0, 0, 1], [1, 0, 0], [0, 1, 0]], float)  # gltf -> engine axes


def body(G, org, yaw):
    M = np.array([G[k] @ IBM[i] for i, k in enumerate(sk['joints'])])
    Ph = np.c_[BP, np.ones(len(BP))]
    X = np.zeros((len(BP), 3))
    Nn = np.zeros((len(BP), 3))
    for c in range(4):
        X += BW[:, c:c + 1] * np.einsum('nij,nj->ni', M[BJ[:, c]], Ph)[:, :3]
        Nn += BW[:, c:c + 1] * np.einsum('nij,nj->ni', M[BJ[:, c]][:, :3, :3], BN)
    Nn /= np.linalg.norm(Nn, axis=1, keepdims=True) + 1e-9
    Rz = rotz(yaw)
    return (Rz @ (E @ X.T)).T + org, (Rz @ (E @ Nn.T)).T


def rotz(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def tags(G, org, yaw):
    Rz = rotz(yaw)
    return {n.split(':')[1]: Rz @ (E @ G[names[n]][:3, 3]) + org for n in names if n.startswith('mixamorig:')}


# ---- cape model
jc, bc = mc.glb_load(sys.argv[sys.argv.index('--models') + 1] + '/cape0.glb' if '--models' in sys.argv else 'out/cape0.glb')
cn = {n['name']: i for i, n in enumerate(jc['nodes'])}
cpos = {n['name']: E @ np.array(n.get('translation', [0, 0, 0])) for n in jc['nodes']}
cp = jc['meshes'][0]['primitives'][0]
CV = E @ mc.glb_acc(jc, bc, cp['attributes']['POSITION']).astype(float).T
CV = CV.T
CJ = mc.glb_acc(jc, bc, cp['attributes']['JOINTS_0']).astype(int)
CW = mc.glb_acc(jc, bc, cp['attributes']['WEIGHTS_0']).astype(float)
P0 = np.array([cpos['Cloth_%d_%d' % (r, c)] for r in range(R) for c in range(C)])  # rest, model space
rn, rs, rl, rr = cpos['CapeRef_Neck'], cpos['CapeRef_Spine2'], cpos['CapeRef_LeftArm'], cpos['CapeRef_RightArm']
size = np.linalg.norm(rl - rr)
ay = (rl - rr) / size
az = rn - rs
az -= ay * (az @ ay)
az /= np.linalg.norm(az)
ax = np.cross(ay, az)
fr = lambda p: np.array([(p - rn) @ ax, (p - rn) @ ay, (p - rn) @ az]) / size
rest = np.array([fr(p) for p in P0])
lref, rref = fr(rl), fr(rr)
RF1, RF2, RFN = [], [], []
for r in range(R):
    for c in range(C):
        ra = P0[r * C + min(c + 1, C - 1)] - P0[r * C + max(c - 1, 0)]
        rb = P0[min(r + 1, R - 1) * C + c] - P0[max(r - 1, 0) * C + c]
        ra /= np.linalg.norm(ra)
        rc = np.cross(ra, rb)
        rc /= np.linalg.norm(rc)
        RF1.append(ra)
        RF2.append(np.cross(rc, ra))
        RFN.append(rc)

if OLD:
    K = dict(SHT=0.02, SHB=0.004, IT=2, RT=0.26, RC=0.25, RTH=0.17, RS=0.12, RA=0.11, RFA=0.0, FOLLOW=0.0, LEVEL=False)
else:
    K = dict(SHT=0.012, SHB=0.002, IT=3, RT=0.34, RC=0.31, RTH=0.24, RS=0.17, RA=0.19, RFA=0.13, FOLLOW=0.9, LEVEL=True, RB=0.22, RH=0.20, VMAX=14, RELMAX=8, AERO=1.0, BACK=-0.15, BACKSIDE=0.25, SPINE1=True, HSMOOTH=0.3)
DAMP, AERO, GRAV, BEND = 0.985, 1.5, 19.0, 0.5


def seg(p, a, b):
    ab = b - a
    l2 = ab @ ab
    if l2 < 1e-8:
        return a
    t = min(max(((p - a) @ ab) / l2, 0), 1)
    return a + ab * t


def caps(p, a, b, r):
    c = seg(p, a, b)
    d = p - c
    l = np.linalg.norm(d)
    if l >= r or l < 1e-4:
        return p
    return c + d * (r / l)


class Cape:
    def frame(self, T):
        n, s2, la, ra = T['Neck'], T['Spine2'], T['LeftArm'], T['RightArm']
        sw = np.linalg.norm(la - ra)
        fy = (la - ra) / sw
        fz = n - s2
        fz -= fy * (fz @ fy)
        fz /= np.linalg.norm(fz)
        fx = np.cross(fy, fz)
        self.fo, self.fx, self.fy, self.fz, self.sw = n, fx, fy, fz, sw
        rw = lambda c: n + (fx * c[0] + fy * c[1] + fz * c[2]) * sw
        hx = np.array([fx[0], fx[1], 0])
        if np.linalg.norm(hx) < 0.2:
            hx = np.array([-fz[0], -fz[1], 0])
        hx /= np.linalg.norm(hx)
        hy = np.cross([0, 0, 1], hx)
        self.hx = hx
        if K.get('HSMOOTH'):
            if not hasattr(self, 'hxs'):
                self.hxs = hx.copy()
            self.hxs = self.hxs + (hx - self.hxs) * (1 - np.exp(-(1 / 60) / K['HSMOOTH']))
            self.hxs /= np.linalg.norm(self.hxs)
            hx = self.hxs
            hy = np.cross([0, 0, 1], hx)
        dl = la - rw(lref)
        dl -= fy * (dl @ fy)
        dr = ra - rw(rref)
        dr -= fy * (dr @ fy)
        self.collar = []
        for i in range(C):
            u = -1 + 2 * i / (C - 1)
            wl = u * u * K['FOLLOW'] if u > 0 else 0
            wr = u * u * K['FOLLOW'] if u < 0 else 0
            self.collar.append(rw(rest[i]) + dl * wl + dr * wr)
        if K['LEVEL']:
            self.target = [self.collar[i % C] if i < C else
                           self.collar[i % C] + (hx * d[0] + hy * d[1] + np.array([0, 0, 1.0]) * d[2]) * sw
                           for i, d in ((i, rest[i] - rest[i % C]) for i in range(N))]
        else:
            self.target = [rw(rest[i]) for i in range(N)]
        self.T = T

    def reset(self):
        self.pos = np.array(self.target, float)
        self.old = self.pos.copy()
        self.pin = self.pos[:C].copy()

    def step(self, dt, n, wind=np.zeros(3)):
        T, sw = self.T, self.sw
        gz = min(T['LeftFoot'][2], T['RightFoot'][2]) - 0.06 * sw
        pos, old = self.pos, self.old
        for st in range(1, n + 1):
            a = st / n
            for i in range(N):
                rw = self.target[i]
                if i < C:
                    old[i] = pos[i].copy()
                    pos[i] = self.pin[i] + (rw - self.pin[i]) * a
                    continue
                p = pos[i].copy()
                v = (p - old[i]) * DAMP
                r = i // C
                c = i - r * C
                f1 = pos[r * C + min(c + 1, C - 1)] - pos[r * C + max(c - 1, 0)]
                f2 = pos[min(r + 1, R - 1) * C + c] - pos[(r - 1) * C + c]
                nr = np.cross(f1, f2)
                l = np.linalg.norm(nr)
                if l > 1e-4:
                    nr /= l
                if K.get('VMAX'):
                    lv = np.linalg.norm(v)
                    if lv > K['VMAX'] * sw * dt:
                        v = v * (K['VMAX'] * sw * dt / lv)
                rel = wind * 12 * sw - v / dt
                if K.get('RELMAX'):
                    lr = np.linalg.norm(rel)
                    if lr > K['RELMAX'] * sw:
                        rel = rel * (K['RELMAX'] * sw / lr)
                d = nr * ((rel @ nr) * K.get('AERO', AERO))
                d[2] -= GRAV * sw
                o = p.copy()
                p = p + v + d * dt * dt
                l = K['SHT'] + (K['SHB'] - K['SHT']) * ((r - 1) / (R - 2))
                p = p + (rw - p) * l
                old[i] = o
                pos[i] = p
            for it in range(K['IT']):
                for r in range(R):
                    for c in range(C):
                        a_ = r * C + c
                        for (b_, pa, stf, ok) in ((a_ + 1, False, 1, c + 1 < C and r > 0), (a_ + C, r == 0, 1, r + 1 < R),
                                                  (a_ + 2 * C, r == 0, BEND, r + 2 < R)):
                            if not ok:
                                continue
                            d = pos[b_] - pos[a_]
                            l = np.linalg.norm(d)
                            if l < 1e-4:
                                continue
                            l0 = np.linalg.norm(rest[b_] - rest[a_]) * sw
                            d = d * ((l - l0) / l * stf)
                            if pa:
                                pos[b_] -= d
                            else:
                                pos[a_] += d * 0.5
                                pos[b_] -= d * 0.5
                for i in range(C, N):
                    p = pos[i]
                    if K.get('BACK') is not None:
                        u = -1 + 2 * (i % C) / (C - 1)
                        q = p - seg(p, T['Hips'], T['Neck'])
                        f = q @ self.hx
                        lim = (K['BACK'] + K['BACKSIDE'] * abs(u)) * sw
                        if f > lim:
                            p = p - self.hx * (f - lim)
                    if K.get('SPINE1'):
                        p = caps(p, T['Hips'], T['Spine1'], K['RT'] * sw)
                        p = caps(p, T['Spine1'], T['Spine2'], K['RT'] * sw)
                    else:
                        p = caps(p, T['Hips'], T['Spine2'], K['RT'] * sw)
                    p = caps(p, T['Spine2'], T['Neck'], K['RC'] * sw)
                    if K.get('RB'):
                        p = caps(p, T['Spine2'], T['LeftArm'], K['RB'] * sw)
                        p = caps(p, T['Spine2'], T['RightArm'], K['RB'] * sw)
                    if K.get('RH'):
                        p = caps(p, T['Neck'], T['Head'], K['RH'] * sw)
                    for s in ('Left', 'Right'):
                        p = caps(p, T[s + 'UpLeg'], T[s + 'Leg'], K['RTH'] * sw)
                    for s in ('Left', 'Right'):
                        p = caps(p, T[s + 'Leg'], T[s + 'Foot'], K['RS'] * sw)
                    for s in ('Left', 'Right'):
                        p = caps(p, T[s + 'Arm'], T[s + 'ForeArm'], K['RA'] * sw)
                    if K['RFA']:
                        for s in ('Left', 'Right'):
                            p = caps(p, T[s + 'ForeArm'], T[s + 'Hand'], K['RFA'] * sw)
                    if p[2] < gz:
                        o = old[i]
                        p = np.array([p[0] + (o[0] - p[0]) * 0.5, p[1] + (o[1] - p[1]) * 0.5, gz])
                    pos[i] = p
        self.pin = np.array(self.collar)
        if n == 0:
            pos[:C] = self.pin

    def mesh(self):
        """Skin the cape mesh the way the engine will with the posed bones (model space == world here)."""
        pos = self.pos
        k = self.sw / size
        Ms = []
        for r in range(R):
            for c in range(C):
                i = r * C + c
                f1 = pos[r * C + min(c + 1, C - 1)] - pos[r * C + max(c - 1, 0)]
                f2 = pos[min(r + 1, R - 1) * C + c] - pos[max(r - 1, 0) * C + c]
                f1 /= np.linalg.norm(f1)
                fn = np.cross(f1, f2)
                fn /= np.linalg.norm(fn)
                f2 = np.cross(fn, f1)
                Rm = (np.stack([f1, f2, fn], 1) @ np.stack([RF1[i], RF2[i], RFN[i]], 0)) * k
                Ms.append((Rm, pos[i], P0[i]))
        X = np.zeros_like(CV)
        for c4 in range(4):
            for bi in np.unique(CJ[:, c4]):
                sel = CJ[:, c4] == bi
                if bi < 5:
                    continue
                Rm, t, p0 = Ms[bi - 5]
                X[sel] += CW[sel, c4:c4 + 1] * ((CV[sel] - p0) @ Rm.T + t)
        return X


def penetration(X, BX, BNn):
    """cape vertices more than 1 cm inside the body (nearest body vertex, against its normal)"""
    from scipy.spatial import cKDTree
    tr = cKDTree(BX)
    d, idx = tr.query(X)
    s = np.einsum('ij,ij->i', X - BX[idx], BNn[idx])
    inside = (s < -0.01) & (d < 0.08)
    return inside.mean(), (-s[inside]).max() if inside.any() else 0.0


def run(script, label, fps=60, sample_every=6):
    cape = Cape()
    org = np.zeros(3)
    yaw = 0.0
    t = 0.0
    dt = 1 / 60
    res = []
    first = True
    for anim_name, dur, speed, turn in script:
        A = anims[anim_name]
        steps = int(dur * fps)
        for s in range(steps):
            t += 1 / fps
            yaw += np.radians(turn) / fps
            org = org + np.array([np.cos(yaw), np.sin(yaw), 0]) * speed / fps
            G = sample(A, t)
            T = tags(G, org, yaw)
            cape.frame(T)
            if first:
                cape.reset()
                first = False
            else:
                cape.step(dt, 1)
            if s % sample_every == sample_every - 1:
                assert np.isfinite(cape.pos).all()
                BX, BNn = body(G, org, yaw)
                frac, depth = penetration(cape.mesh(), BX, BNn)
                res.append((anim_name, frac, depth))
    out = {}
    for a, f, d in res:
        out.setdefault(a, []).append((f, d))
    print(label)
    for a, v in out.items():
        v = np.array(v)
        print('  %-11s inside: mean %5.1f%%  worst %5.1f%%  deepest %4.1f cm' % (a, 100 * v[:, 0].mean(), 100 * v[:, 0].max(), 100 * v[:, 1].max()))
    return cape


if __name__ == '__main__':
    if '--stress' in sys.argv:
        rng = np.random.default_rng(3)
        names_ = ['Idle', 'Run', 'BlockWalk', 'CrouchWalk', 'Slash', 'BlockIdle', 'Jump', 'Stab', 'Backpedal', 'StrafeLeft', 'Sit', 'Death']
        script = [(names_[rng.integers(len(names_))], 0.6 + rng.random(), float(rng.choice([0, 0, 2, 5])), float(rng.choice([0, 0, 180, -300]))) for _ in range(40)]
        run(script, 'STRESS')
        sys.exit()
    script = [('Idle', 1.5, 0, 0), ('Run', 1.5, 5.0, 0), ('Run', 0.7, 5.0, 200), ('Idle', 1.0, 0, 0),
              ('BlockWalk', 1.5, 1.5, 0), ('CrouchWalk', 1.5, 1.5, 0), ('Slash', 1.2, 0, 0), ('BlockIdle', 1.0, 0, 0)]
    run(script, 'OLD params' if OLD else 'NEW params')
