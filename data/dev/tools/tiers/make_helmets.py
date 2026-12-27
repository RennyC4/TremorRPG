#!/usr/bin/env python3
"""The six tier helmets, shaped to each player head: helmet_<tier>.glb (male) and _f (female).
Space: x forward, y up, z sideways, origin at the game's attach point on the head bone.
Run: python3 make_helmets.py <models dir>     (needs numpy, scipy, Pillow)"""
import io, os, sys, json, struct
import numpy as np
from PIL import Image
from scipy import ndimage
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'greaves'))
from make_greaves import glb_load, acc_f, acc_raw

BODIES = {'': ('player_m', (0, 0, 0)), '_f': ('player_f', (0, -0.01, 0.01))}
UP = np.array([0., 1, 0])
CX, CY = 0.015, 0.085
# base texture colour, trim / accent / gem factors and roughness (as on the first tier helmets)
TIERS = {
    'padded':  ((108, 82, 52), (.30, .21, .13), (.46, .36, .22), None, .92),
    'iron':    ((94, 94, 101), (.22, .22, .24), (.55, .56, .58), None, .62),
    'steel':   ((138, 156, 180), (.30, .36, .44), (.85, .70, .38), (.15, .35, .85), .45),
    'mithril': ((172, 202, 230), (.42, .58, .72), (.85, .95, 1.0), (.25, .85, 1.0), .40),
    'sunstone': ((184, 128, 66), (.45, .29, .15), (.95, .75, .42), (1.0, .55, .12), .45),
    'titan': ((86, 84, 92), (.17, .15, .16), (.80, .44, .24), (1.0, .42, .10), .50),   # the Titan's Forge, level 50
    'aether': ((226, 224, 238), (.34, .28, .50), (.93, .72, .30), (.66, .34, 1.0), .36),   # Aetherion, level 60
}

def unit(v):
    return v / (np.linalg.norm(v, axis=-1, keepdims=True) + 1e-12)

def head_points(models, body, off):
    js, b = glb_load(f'{models}/{body}.glb')
    par = {c: p for p, n in enumerate(js['nodes']) for c in n.get('children', [])}
    i = [k for k, n in enumerate(js['nodes']) if n.get('name') == 'mixamorig:Head'][0]
    head = np.zeros(3)
    chain = [i]
    while chain[-1] in par:
        chain.append(par[chain[-1]])
    m = np.eye(4)
    for k in reversed(chain):
        n = js['nodes'][k]
        x, y, z, w = n.get('rotation', [0, 0, 0, 1])
        t = np.eye(4)
        t[:3, :3] = np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)],
                              [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]]) * n.get('scale', [1, 1, 1])
        t[:3, 3] = n.get('translation', [0, 0, 0])
        m = m @ t
    head = m[:3, 3]
    pr = js['meshes'][0]['primitives'][0]
    P = acc_f(js, b, pr['attributes']['POSITION'])
    F = acc_raw(js, b, pr['indices']).reshape(-1, 3)
    T = P[F]
    P = np.concatenate([P, T.mean(1), (T + T.mean(1, keepdims=True)).reshape(-1, 3) / 2]) - head - off
    H = np.stack([P[:, 2], P[:, 1], P[:, 0]], 1)  # face is +X in helmet space
    return H[(H[:, 1] > -0.03) & (H[:, 1] < 0.3) & (np.abs(H[:, 2]) < 0.13)]

class Head:
    """Smooth distance from the skull centre that clears every head and hair point."""
    def __init__(self, H):
        self.H = H
        d = H - [CX, CY, 0]
        r = np.linalg.norm(d, axis=1)
        self.az = np.linspace(0, 2 * np.pi, 73)[:-1]
        self.el = np.radians(np.linspace(-40, 90, 40))
        A, E = np.meshgrid(self.az, self.el, indexing='ij')
        D = self.dirs(A, E)
        dn = unit(d)
        near = np.zeros(A.shape)
        for i in range(len(self.az)):
            dots = D[i] @ dn.T
            near[i] = np.where(dots > np.cos(np.radians(9)), r[None, :], 0).max(1)
        floor = 1 / np.sqrt((D[..., 0] / .108) ** 2 + (D[..., 1] / .138) ** 2 + (D[..., 2] / .100) ** 2)
        R = np.maximum(near + .010, floor)
        R = ndimage.maximum_filter(R, (5, 3), mode=['wrap', 'nearest'])
        self.R = ndimage.gaussian_filter(R, (2.2, 1.4), mode=['wrap', 'nearest']) + .001

    @staticmethod
    def dirs(az, el):
        return np.stack([np.cos(el) * np.cos(az), np.sin(el), np.cos(el) * np.sin(az)], -1)

    def point(self, az, el, lift=0.0, spike=0.0):
        az, el = np.broadcast_arrays(np.asarray(az, float), np.asarray(el, float))
        a = np.mod(az, 2 * np.pi) / (2 * np.pi) * 72
        e = np.clip((np.degrees(el) + 40) / 130 * 39, 0, 39)
        r = ndimage.map_coordinates(self.R, [a.ravel(), e.ravel()], order=1, mode='grid-wrap').reshape(a.shape)
        r = r + lift + spike * np.exp(-((np.pi / 2 - el) / .42) ** 2)
        return np.array([CX, CY, 0]) + self.dirs(az, el) * r[..., None]

    def face_x(self, y):
        m = (np.abs(self.H[:, 2]) < .014) & (np.abs(self.H[:, 1] - y) < .009)
        return self.H[m, 0].max() if m.any() else .1

    def side(self, az, y):
        """Horizontal distance from the vertical axis to the face at this height and bearing."""
        d = self.H - [CX, 0, 0]
        ang = np.angle(np.exp(1j * (np.arctan2(d[:, 2], d[:, 0]) - az)))
        m = (np.abs(ang) < .17) & (np.abs(d[:, 1] - y) < .012)
        return np.hypot(d[m, 0], d[m, 2]).max() if m.any() else .075

class Mesh:
    def __init__(self):
        self.parts = {}

    def add(self, mat, P, F, UV=None, out=None):
        P, F = np.asarray(P, float), np.asarray(F, int)
        if out is not None:                            # wind the faces so they point along `out`
            fn = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]])
            if (fn * out[F].mean(1)).sum() < 0:
                F = F[:, ::-1]
        UV = np.zeros((len(P), 2)) if UV is None else UV
        self.parts.setdefault(mat, []).append((P, F, UV))

    def grid(self, mat, G, wrap=False, UV=None, out=None):
        n, m = G.shape[:2]
        if wrap:
            G = np.concatenate([G, G[:1]])
            n += 1
            out = None if out is None else np.concatenate([out, out[:1]])
        idx = np.arange(n * m).reshape(n, m)
        a, b, c, d = idx[:-1, :-1], idx[1:, :-1], idx[1:, 1:], idx[:-1, 1:]
        F = np.concatenate([np.stack([a, b, c], -1).reshape(-1, 3), np.stack([a, c, d], -1).reshape(-1, 3)])
        u, v = np.meshgrid(np.linspace(0, 1, n), np.linspace(0, 1, m), indexing='ij')
        self.add(mat, G.reshape(-1, 3), F, np.stack([u, v], -1).reshape(-1, 2) if UV is None else UV,
                 None if out is None else np.broadcast_to(out, G.shape).reshape(-1, 3))

    def plate(self, mat, G, N, thick, rim=None, rim_r=.0032):
        """A curved plate: outer face, inner face, closed edge and an optional rolled rim."""
        I = G - unit(N) * thick
        self.grid(mat, G, out=unit(N))
        self.grid(mat, I[::-1], out=-unit(N)[::-1])
        loop = lambda A: np.concatenate([A[:, 0], A[-1, 1:], A[-2::-1, -1], A[0, -2:0:-1]])
        o, i = loop(G), loop(I)
        E = np.stack([o, i], 1)
        self.grid(mat, E, wrap=True, out=E - G.mean((0, 1)))
        if rim:
            self.tube(rim, (o + i) / 2, rim_r, closed=True)

    def tube(self, mat, path, r, closed=False, sides=5):
        path = np.asarray(path, float)
        keep = np.r_[True, np.linalg.norm(np.diff(path, axis=0), axis=1) > 1e-6]
        path = path[keep]
        r = np.broadcast_to(r, len(keep))[keep]
        t = np.roll(path, -1, 0) - np.roll(path, 1, 0)
        if not closed:
            t[0], t[-1] = path[1] - path[0], path[-1] - path[-2]
        t = unit(t)
        ref = UP if abs(t[0] @ UP) < .9 else np.array([1., 0, 0])
        a = []
        for k in t:                                    # carry the frame along the path
            ref = unit(ref - k * (ref @ k))
            a.append(ref)
        a = np.array(a)
        b = np.cross(t, a)
        th = np.linspace(0, 2 * np.pi, sides + 1)[:-1]
        ring = path[:, None] + r[:, None, None] * (a[:, None] * np.cos(th)[None, :, None] + b[:, None] * np.sin(th)[None, :, None])
        if closed:
            ring = np.concatenate([ring, ring[:1]])
        centre = np.concatenate([path, path[:1]]) if closed else path
        ring = np.concatenate([ring, ring[:, :1]], 1)
        self.grid(mat, ring, out=ring - centre[:, None])
        if not closed:
            for end, rr in ((0, r[0]), (-1, r[-1])):
                self.ball(mat, path[end], rr, rr, rr)

    def ball(self, mat, c, rx, ry, rz, rot=np.eye(3), n=6):
        u, v = np.meshgrid(np.linspace(0, 2 * np.pi, n + 1), np.linspace(-np.pi / 2, np.pi / 2, n // 2 + 2), indexing='ij')
        P = np.stack([np.cos(v) * np.cos(u) * rx, np.sin(v) * ry, np.cos(v) * np.sin(u) * rz], -1)
        self.grid(mat, c + P @ rot.T, out=P @ rot.T)

    def gem(self, c, out):
        out = unit(out)
        s = unit(np.cross(out, UP))
        rot = np.stack([out, np.cross(s, out), s], 1)
        self.ball('gem', c + out * .003, .006, .0125, .009, rot, 8)
        th = np.linspace(0, 2 * np.pi, 25)[:-1]
        self.tube('accent', c + out * .002 + np.outer(np.cos(th) * .0135, rot[:, 1]) + np.outer(np.sin(th) * .0100, rot[:, 2]),
                  .0026, closed=True, sides=5)

def edge_height(az):
    a = np.degrees(np.abs(np.angle(np.exp(1j * az))))
    return ndimage.gaussian_filter1d(np.interp(np.arange(-20, 201), [-20, 0, 20, 55, 85, 110, 140, 180, 200],
                                               [.147, .150, .146, .125, .095, .066, .042, .034, .034]), 6)[
        np.clip(np.round(a).astype(int) + 20, 0, 220)]

def edge_el(head, az, lift=0.0):
    lo, hi = np.full(az.shape, -.69), np.full(az.shape, 1.4)
    for _ in range(30):
        mid = (lo + hi) / 2
        low = head.point(az, mid, lift)[..., 1] < edge_height(az)
        lo, hi = np.where(low, mid, lo), np.where(low, hi, mid)
    return (lo + hi) / 2

def build(head, tier):
    M = Mesh()
    spike = {'padded': .004, 'iron': .016, 'steel': .028, 'mithril': .034, 'sunstone': .022, 'aether': .040}[tier]
    az = np.linspace(0, 2 * np.pi, 57)[:-1]
    e0 = edge_el(head, az)
    t = np.linspace(0, 1, 16)
    el = e0[:, None] + (np.pi / 2 - e0[:, None]) * t[None, :]
    A = np.repeat(az[:, None], len(t), 1)
    P = head.point(A, el, 0, spike)
    M.grid('base', P, wrap=True, out=P - [CX, CY, 0])
    I = head.point(A, el, -.005, spike)[::-1]
    M.grid('trim', I, wrap=True, out=[CX, CY, 0] - I)
    band = lambda frac, lift: head.point(az, e0 + (np.pi / 2 - e0) * frac, lift, spike)
    def studs(frac, lift, n, r, mat='accent'):
        for a in np.arange(n) / n * 2 * np.pi + np.pi / n:
            e = np.interp(a, np.r_[az, 2 * np.pi], np.r_[e0, e0[0]])
            M.ball(mat, head.point(a, e + (np.pi / 2 - e) * frac, lift, spike), r, r, r, n=6)
    def meridian(a, lift, hi=1.0):
        e = np.interp(a % (2 * np.pi), np.r_[az, 2 * np.pi], np.r_[e0, e0[0]])
        return head.point(a, np.linspace(e, e + (np.pi / 2 - e) * hi, 24), lift, spike)
    # rolled rim and, on metal helmets, a broad brow band with rivets
    M.tube('trim', band(0, 0), .0050, closed=True)
    if tier == 'padded':
        M.tube('accent', band(.20, .001), .0042, closed=True)
        for k in range(4):
            M.tube('trim', meridian(k * np.pi / 2, .001), .0035)
        M.ball('trim', head.point(0, np.pi / 2, .002, spike), .012, .007, .012)
    else:
        w = .17
        G = np.stack([band(f, .0035) for f in np.linspace(0, w, 5)], 1)
        M.grid('trim', G, wrap=True, out=G - [CX, CY, 0])
        M.tube('accent' if tier != 'iron' else 'trim', band(w, .0035), .0030, closed=True)
        studs(w / 2, .006, 22, .0042)
        ribs = [0, np.pi / 2, np.pi, 3 * np.pi / 2]
        for a in ribs:
            path = meridian(a, .001)[4:]
            M.tube('trim', path, .0052 if tier == 'iron' else .0040)
            if tier == 'iron':
                for q in path[5:-3:4]:
                    M.ball('accent', q + unit(q - [CX, CY, 0]) * .005, .0035, .0035, .0035, n=6)
        top = head.point(0, np.pi / 2, .002, spike)
        M.ball('accent', top, .011, .007, .011)
        if tier != 'sunstone':
            M.tube('accent', [top, top + [0, .022 if tier == 'iron' else .034, 0]], [.0055, .0012])
    # cheek guards: tapered plates that wrap the jaw
    ys = np.linspace(0, 1, 16)
    for s in (1, -1):
        top_y = edge_height(np.radians(80)) + .002
        bot_y = .012
        G = np.zeros((16, 11, 3))
        for i, v in enumerate(ys):
            y = top_y + (bot_y - top_y) * v
            a0 = np.radians(np.interp(v, [0, .35, .7, .9, 1], [60, 63, 50, 47, 56]))     # front edge
            a1 = np.radians(np.interp(v, [0, .35, .7, .9, 1], [108, 102, 88, 74, 65]))   # back edge
            for j, a in enumerate(np.linspace(a0, a1, 11)):
                G[i, j] = (s * a, y, 0)
        R = np.array([[head.side(G[i, j, 0], G[i, j, 1]) for j in range(11)] for i in range(16)])
        R = ndimage.gaussian_filter(ndimage.maximum_filter(R, 3), 1.6, mode='nearest') + .012
        R[0] -= .003
        a, y = G[..., 0].copy(), G[..., 1].copy()
        bow = .004 * np.sin(np.linspace(0, np.pi, 11))[None, :]
        G = np.stack([CX + np.cos(a) * (R + bow), y, np.sin(a) * (R + bow)], -1)
        N = np.stack([np.cos(a), np.zeros_like(a), np.sin(a)], -1)
        M.plate('base', G, N, .004, rim='accent' if tier in ('mithril', 'sunstone', 'aether') else 'trim')
        for j in (3, 7):
            M.ball('accent', G[2, j] + N[2, j] * .002, .0045, .0045, .0045, n=6)
    # nose guard: springs from the brow band and follows the nose
    if tier != 'padded':
        y = np.linspace(.156, .072, 18)
        x = np.array([head.face_x(v) for v in y]) + .007
        x = np.maximum.accumulate(x)
        x[0] = head.point(0, edge_el(head, np.array(0.0)), .006, spike)[0]
        x = ndimage.gaussian_filter1d(x, 1.2, mode='nearest')
        half = np.interp(y, [.072, .082, .095, .125, .14, .156], [.008, .010, .0065, .0065, .010, .019])
        z = np.linspace(-1, 1, 7)
        G = np.stack([x[:, None] - .004 * z[None, :] ** 2 + .0015 * (1 - np.abs(z[None, :])),
                      np.repeat(y[:, None], 7, 1), half[:, None] * z[None, :]], -1)
        M.plate('base', G, np.repeat([[[1., 0, 0]]], 18, 0).repeat(7, 1), .0035, rim='trim', rim_r=.0021)
    # neck guard: overlapping lames below the back of the rim
    lames = {'steel': 2, 'mithril': 2, 'sunstone': 3, 'aether': 3}.get(tier, 0)
    back = np.radians(np.linspace(118, 242, 41))
    for k in range(lames):
        base = head.point(back, edge_el(head, back), 0, spike)
        d = unit((base - [CX, 0, 0]) * [1, 0, 1])
        G = np.stack([base + d * (.001 + .009 * k + .012 * v) + [0, .006 - .015 * k - .022 * v, 0]
                      for v in np.linspace(0, 1, 5)], 1)
        M.plate('base', G, np.repeat((d + [0, .5, 0])[:, None], 5, 1), .0035, rim='accent' if k == lames - 1 else 'trim', rim_r=.0028)
    front = head.point(0, edge_el(head, np.array(0.0)) + .09, .006, spike)
    if tier in ('steel', 'mithril', 'sunstone', 'aether'):
        M.gem(front, front - [CX, CY, 0])
    if tier in ('mithril', 'aether'):
        wings(M, head, edge_el(head, np.array(np.pi / 2)), spike)
    if tier == 'sunstone':
        sunburst(M, head, spike)
    if tier == 'aether':
        crown(M, head, spike)
    return M

def feather(M, root, tip, lift, out, width, mat):
    """A leaf-shaped, slightly dished plate with a raised quill, curving from root to tip."""
    u = np.linspace(0, 1, 18)[:, None]
    mid = root + (tip - root) * u + lift * np.sin(np.pi * u) * .5
    tang = unit(np.gradient(mid, axis=0))
    side = unit(np.cross(out, tang))
    half = width * np.sin(np.pi * np.clip(u * .88 + .08, 0, 1)) ** .8 * (1 - u ** 6)
    v = np.linspace(-1, 1, 7)
    G = mid[:, None] + side[:, None] * (half * v[None, :])[..., None] + out * ((1 - v ** 2) * .004)[None, :, None]
    M.plate(mat, G, np.broadcast_to(out, G.shape), .0028)
    M.tube('trim', mid[:-2] + out * .0046, np.linspace(.0030, .0008, 16), sides=6)

def wings(M, head, e, spike):
    for s in (1, -1):
        out = np.array([0, 0, 1.0 * s])
        hub = head.point(s * np.radians(88), e + .30, .009, spike)
        for k, (dx, dy, w) in enumerate([(-.075, .165, .019), (-.110, .130, .018), (-.135, .090, .016),
                                         (-.140, .048, .0135), (-.120, .012, .011)]):
            root = hub + out * (.010 - .0016 * k) + [.008 - .006 * k, -.004 * k, 0]
            tip = hub + np.array([dx, dy, s * (.050 - .004 * k)])
            feather(M, root, tip, np.array([.028, .012, s * .012]), unit(out + [0, 0, 0]), w, 'accent' if k % 2 == 0 else 'base')
        M.ball('trim', hub + out * .011, .022, .022, .009)
        M.ball('gem', hub + out * .019, .009, .009, .006)

def sunburst(M, head, spike):
    """A crest ridge front to back, carrying a half sun of pointed rays."""
    s = np.linspace(np.radians(48), np.radians(150), 60)          # angle over the skull: front -> back
    az = np.where(s <= np.pi / 2, 0.0, np.pi)
    el = np.where(s <= np.pi / 2, s, np.pi - s)
    base = head.point(az, el, .001, spike)
    n = unit(base - [CX, CY, 0])
    h = .006 + .022 * np.sin(np.linspace(0, np.pi, 60)) ** .7
    for z in (.0035, -.0035):
        G = np.stack([base + [0, 0, z], base + n * h[:, None] + [0, 0, z]], 1)
        M.grid('base', G, out=np.array([0, 0, 1.0 if z > 0 else -1.0]))
    M.tube('accent', base + n * h[:, None], .0042)
    for k, i in enumerate(np.linspace(6, 53, 9).astype(int)):
        length = (.040 + .030 * np.sin(np.pi * k / 8)) * (1 if k % 2 == 0 else .72)
        root = base[i] + n[i] * (h[i] - .004)
        tang = unit(np.cross(n[i], [0, 0, 1]))
        u = np.linspace(0, 1, 8)[:, None]
        half = .0085 * (1 - u) + .0004
        v = np.array([-1., 0, 1])
        for z, th in ((1, .0032), (-1, -.0032)):
            G = root + n[i] * length * u[:, None] + tang * (half * v[None, :])[..., None]
            G = G + np.array([0, 0, th]) * ((1 - np.abs(v))[None, :] * (1 - u))[..., None]
            M.grid('accent', G, out=np.array([0, 0, 1.0 * z]))

def crown(M, head, spike):
    """Violet crystal points standing on the brow band, the tallest over the forehead."""
    for deg, h in ((0, .062), (24, .046), (-24, .046), (46, .034), (-46, .034)):
        a = np.radians(deg)
        root = head.point(a, edge_el(head, np.array(a)) + .24, .003, spike)
        up = unit(np.array([np.cos(a) * .45, 1.0, np.sin(a) * .45]))
        M.tube('accent', [root - up * .004, root + up * h * .22], [.0082, .0068], sides=8)
        M.tube('gem', [root + up * h * .15, root + up * h * .55, root + up * h], [.0050, .0066, .0004], sides=6)

def texture(tier):
    base = np.array(TIERS[tier][0], float)
    rng = np.random.default_rng(3)
    noise = rng.standard_normal((512, 512))
    shade = 1 + .07 * ndimage.gaussian_filter(noise, (.6, 9), mode='wrap') / .12 * .5
    shade += .05 * ndimage.gaussian_filter(noise, 14, mode='wrap') / .02 * .5
    v, u = np.mgrid[0:512, 0:512] / 512.0               # v: around the helmet, u: edge to crown
    if tier == 'padded':
        q = np.minimum(np.abs(np.mod(v * 16 + u * 6, 1) - .5), np.abs(np.mod(v * 16 - u * 6, 1) - .5))
        shade *= .72 + .38 * np.clip((.5 - q) * 0 + q * 6, 0, 1)
    img = Image.fromarray(np.clip(base * np.clip(shade, .6, 1.3)[..., None], 0, 255).astype(np.uint8))
    b = io.BytesIO()
    img.save(b, 'JPEG', quality=88)
    return b.getvalue()

def write(M, tier, path):
    _, trim, accent, gem, rough = TIERS[tier]
    colours = {'base': None, 'trim': trim, 'accent': accent, 'gem': gem}
    binary, views, accs, mats, prims = bytearray(), [], [], [], []
    def view(data, target=None):
        binary.extend(b'\0' * (-len(binary) % 4))
        views.append({'buffer': 0, 'byteOffset': len(binary), 'byteLength': len(data), **({'target': target} if target else {})})
        binary.extend(data)
        return len(views) - 1
    def acc(a, typ, ct, target, bounds=False):
        e = {'bufferView': view(a.tobytes(), target), 'componentType': ct, 'count': len(a), 'type': typ}
        if bounds:
            e['min'], e['max'] = a.min(0).tolist(), a.max(0).tolist()
        accs.append(e)
        return len(accs) - 1
    for name in ('base', 'trim', 'accent', 'gem'):
        if name not in M.parts:
            continue
        P, F, UV, base = [], [], [], 0
        for p, f, uv in M.parts[name]:
            P.append(p); F.append(f + base); UV.append(uv); base += len(p)
        P, F, UV = np.concatenate(P), np.concatenate(F), np.concatenate(UV)
        # smooth normals from each surface's own triangles (seams closed by position)
        N = np.zeros_like(P)
        start = 0
        for p, f, _ in M.parts[name]:
            _, inv = np.unique(np.round(p, 5), axis=0, return_inverse=True)
            inv = inv.reshape(-1)
            fn = np.cross(p[f[:, 1]] - p[f[:, 0]], p[f[:, 2]] - p[f[:, 0]])
            S = np.zeros((inv.max() + 1, 3))
            for k in range(3):
                np.add.at(S, inv[f[:, k]], fn)
            n = unit(S)[inv]
            N[start:start + len(p)] = n
            start += len(p)
        mat = {'name': f'{tier}_{name}', 'doubleSided': True,
               'pbrMetallicRoughness': {'metallicFactor': 0, 'roughnessFactor': .25 if name == 'gem' else rough}}
        if colours[name] is None:
            mat['pbrMetallicRoughness']['baseColorTexture'] = {'index': 0}
        else:
            mat['pbrMetallicRoughness']['baseColorFactor'] = list(colours[name]) + [1]
        if name == 'gem':
            mat['emissiveFactor'] = [c * .35 for c in colours[name]]
        mats.append(mat)
        prims.append({'attributes': {'POSITION': acc(P.astype(np.float32), 'VEC3', 5126, 34962, True),
                                     'NORMAL': acc(N.astype(np.float32), 'VEC3', 5126, 34962),
                                     'TEXCOORD_0': acc(UV.astype(np.float32), 'VEC2', 5126, 34962)},
                      'indices': acc(F.astype(np.uint32).reshape(-1), 'SCALAR', 5125, 34963), 'material': len(mats) - 1})
    image = view(texture(tier))
    js = {'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': [0]}],
          'nodes': [{'mesh': 0, 'name': f'helmet_{tier}',
                     'rotation': [-0.5615386367, -0.8272415996, 0.0153851612, 0.0104435785],
                     # Offset corrected along the helmet's rotated local X axis (backward).
                     'translation': [0.042827, -0.022355, 0.0]}], 'meshes': [{'primitives': prims}], 'materials': mats,
          'textures': [{'source': 0}], 'images': [{'bufferView': image, 'mimeType': 'image/jpeg', 'name': f'helmet_{tier}'}],
          'accessors': accs, 'bufferViews': views, 'buffers': [{'byteLength': len(binary) + (-len(binary) % 4)}]}
    binary.extend(b'\0' * (-len(binary) % 4))
    j = json.dumps(js, separators=(',', ':')).encode()
    j += b' ' * (-len(j) % 4)
    with open(path, 'wb') as fh:
        fh.write(struct.pack('<4sII', b'glTF', 2, 28 + len(j) + len(binary)))
        fh.write(struct.pack('<I4s', len(j), b'JSON') + j + struct.pack('<I4s', len(binary), b'BIN\0') + binary)
    return sum(len(f) for parts in M.parts.values() for _, f, _ in parts)

if __name__ == '__main__':
    models = sys.argv[1]
    for sfx, (body, off) in BODIES.items():
        head = Head(head_points(models, body, off))
        for tier in sys.argv[2:] or TIERS:
            print(tier + sfx, write(build(head, 'sunstone' if tier == 'titan' else tier), tier, f'{models}/helmet_{tier}{sfx}.glb'), 'tris', flush=True)
