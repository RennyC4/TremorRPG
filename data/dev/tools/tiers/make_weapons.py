#!/usr/bin/env python3
"""Tier swords, daggers, shields and bows: <kind>_<tier>.glb.

Each is built directly in the coordinates of the model it replaces (sword1, dagger0, shield1, bow0 with
their node transforms applied), so the hand attachment code needs no offsets or rotations:
  sword, dagger  tip +Z, crossguard along X, flat of the blade faces Y
  shield         face -Y; iron is round, the others are kites with the point at +Z (down when held)
  bow            limbs along Z, belly +X, string on x = 0
Run: python3 make_weapons.py <models dir>     (needs numpy, scipy, Pillow)"""
import json, os, struct, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_helmets import Mesh, TIERS, unit, write

V = lambda *a: np.array(a, float)
T4 = ('iron', 'steel', 'mithril', 'sunstone', 'aether')
TAU = 2 * np.pi

def strip(M, mat, a, b, out):
    """One flat facet running between two lines (kept separate so the edges stay crisp)."""
    G = np.stack([a, b], 1)
    M.grid(mat, G, out=V(*out))

def blade(M, c, z0, z1, width, thick, fuller):
    """Faceted blade from z0 to the point at z1; width(u) is the half width, u = 0..1."""
    u = np.linspace(0, 1, 40)
    z = z0 + (z1 - z0) * u
    w = np.maximum(width(u), 0)
    t = thick * np.clip((1 - u) * 6, 0, 1)
    line = lambda x, y: c + np.stack([x, y, z], 1)
    for s in (1, -1):                       # the two flats
        ridge = 1.0 if fuller is None else 0.5
        for e in (1, -1):
            edge = line(e * w, 0 * z)
            shoulder = line(e * w * .42, s * t)
            strip(M, 'base', edge, shoulder, (0, s, 0))
            mid = line(0 * z, s * t * ridge)
            strip(M, 'base', shoulder, mid, (0, s, 0))
        if fuller:
            k = (u > .04) & (u < .72)
            x = .0032 * np.sin(np.pi * np.clip((u[k] - .04) / .68, 0, 1)) ** .5
            y = s * (t[k] * ridge + .0006)
            G = np.stack([c + np.stack([x, y, z[k]], 1), c + np.stack([-x, y, z[k]], 1)], 1)
            M.grid(fuller, G, out=V(0, s, 0))

def grip(M, c, z0, z1, r):
    z = np.linspace(z0, z1, 12)
    M.tube('trim', c + np.stack([0 * z, 0 * z, z], 1), r, sides=10)
    s = np.linspace(0, 1, 90)                                   # spiral binding
    a = s * 7 * TAU
    M.tube('base', c + np.stack([np.cos(a) * r, np.sin(a) * r, z0 + (z1 - z0) * s], 1), .0017)

def jewel(M, c, side, r):
    """A stone set in both faces."""
    for s in (1, -1):
        M.ball('gem', c + V(0, s * side, 0), r, r * .6, r * 1.2, n=10)
        a = np.linspace(0, TAU, 21)[:-1]
        M.tube('accent', c + V(0, s * side, 0) + np.stack([np.cos(a) * r * 1.2, 0 * a, np.sin(a) * r * 1.4], 1), r * .25, closed=True)

def quillon(M, c, sx, pts, radii):
    u = np.linspace(0, 1, 16)
    p0, p1, p2 = [V(sx * x, 0, z) for x, z in pts]
    path = c + np.outer((1 - u) ** 2, p0) + np.outer(2 * u * (1 - u), p1) + np.outer(u ** 2, p2)
    M.tube('accent', path, np.interp(u, [0, .6, 1], radii), sides=8)
    M.ball('accent', path[-1], radii[2] * 1.5, radii[2] * 1.5, radii[2] * 1.5)

def hilted(tier, kind):
    """sword: axis (0.134, 0.031), grip on z = 0, tip 0.713.  dagger: axis (0.133, 0.027), tip 0.383."""
    M = Mesh()
    d = kind == 'dagger'
    c = V(.133, .027, 0) if d else V(.134, .031, 0)
    tip = .383 if d else .713
    pommel = -.115 if d else -.138
    guard = .055 if d else .072
    k = .70 if d else 1.0                              # size of the fittings
    w = (.0235 if d else .034) * {'iron': 1.0, 'steel': 1.0, 'mithril': .94, 'sunstone': 1.14, 'aether': 1.22}[tier]
    shape = {
        'iron':     lambda u: w * (1 - .18 * u) * np.clip((1 - u) / .13, 0, 1) ** .9,
        'steel':    lambda u: w * (1.05 - .30 * u) * np.clip((1 - u) / .17, 0, 1) ** .85,
        'mithril':  lambda u: w * (.92 - .34 * np.sin(np.pi * np.clip(u / .55, 0, 1)) + .30 * np.exp(-((u - .72) / .16) ** 2))
                              * np.clip((1 - u) / .22, 0, 1) ** .8,
        'aether':   lambda u: w * (.90 - .20 * np.sin(np.pi * np.clip(u / .5, 0, 1)) + .24 * np.exp(-((u - .62) / .13) ** 2) + .10 * np.exp(-((u - .1) / .05) ** 2))
                              * np.clip((1 - u) / .30, 0, 1) ** .75,
        'sunstone': lambda u: w * (.88 + .42 * np.exp(-((u - .76) / .11) ** 2) - .14 * np.sin(np.pi * np.clip(u / .6, 0, 1)))
                              * np.clip((1 - u) / .19, 0, 1) ** .8,
    }[tier]
    blade(M, c, guard + .012 * k, tip, shape, .0075 * k + .001,
          {'iron': 'trim', 'steel': 'trim', 'mithril': 'gem', 'sunstone': 'gem', 'aether': 'gem'}[tier])
    grip(M, c, pommel + .025 * k, guard - .012 * k, .0165 * k + .001)
    g = c + V(0, 0, guard)
    for z, r in ((guard - .014 * k, .0205 * k), (pommel + .026 * k, .019 * k)):      # collars
        a = np.linspace(0, TAU, 17)[:-1]
        M.tube('accent', c + np.stack([np.cos(a) * r, np.sin(a) * r, np.full(16, z)], 1), .0035 * k, closed=True)
    M.ball('accent', g, .027 * k, .017 * k, .020 * k, n=12)
    p = c + V(0, 0, pommel)
    if tier == 'iron':                                  # straight bar, wheel pommel
        for s in (1, -1):
            quillon(M, g, s, [(0, 0), (.04 * k, 0), (.082 * k, 0)], (.010 * k, .0085 * k, .008 * k))
        M.ball('accent', p, .030 * k, .016 * k, .030 * k, n=14)
        M.ball('trim', p, .012 * k, .019 * k, .012 * k)
    elif tier == 'steel':                               # quillons bent toward the point, faceted pommel
        for s in (1, -1):
            quillon(M, g, s, [(0, 0), (.070 * k, -.004 * k), (.092 * k, .040 * k)], (.011 * k, .0075 * k, .0055 * k))
        M.ball('accent', p, .024 * k, .024 * k, .032 * k, n=8)
        jewel(M, g, .017 * k, .010 * k)
        jewel(M, p, .022 * k, .007 * k)
    elif tier in ('mithril', 'aether'):                             # swept wings, pointed pommel
        for s in (1, -1):
            for i, (x, z) in enumerate([(.098, .085), (.090, .046), (.074, .016)]):
                quillon(M, g, s, [(0, -.004 * i), (.075 * k, -.022 * k), (x * k, z * k)],
                        (.0085 * k, .0055 * k, .0022 * k))
        M.ball('accent', p, .019 * k, .015 * k, .030 * k, n=10)
        M.tube('accent', [p - V(0, 0, .025 * k), p - V(0, 0, .060 * k)], [.008 * k, .001])
        jewel(M, g, .017 * k, (.016 if tier == 'aether' else .012) * k)
        if tier == 'aether':                            # crystals growing from the guard along the blade
            for s in (1, -1):
                for x, z0, h in ((.030, .012, .060), (.046, .004, .040)):
                    M.tube('gem', [g + V(s * x * k, 0, z0 * k), g + V(s * (x + .003) * k, 0, (z0 + h * .5) * k), g + V(s * (x - .002) * k, 0, (z0 + h) * k)],
                           [.0045 * k, .0060 * k, .0003], sides=6)
            M.ball('gem', p, .013 * k, .018 * k, .018 * k, n=8)
    else:                                               # half sun over the guard, ring pommel
        for s in (1, -1):
            quillon(M, g, s, [(0, 0), (.050 * k, -.014 * k), (.090 * k, .004 * k)], (.012 * k, .009 * k, .006 * k))
        for a in np.linspace(-1.25, 1.25, 7):
            if abs(a) > .2:
                d_ = V(np.sin(a), 0, np.cos(a))
                M.tube('accent', [g + d_ * .018 * k, g + d_ * (.066 - .016 * abs(a)) * k], [.0065 * k, .0006])
        a = np.linspace(0, TAU, 25)[:-1]
        M.tube('accent', p + np.stack([np.cos(a) * .024 * k, 0 * a, np.sin(a) * .024 * k], 1), .0075 * k, closed=True, sides=8)
        jewel(M, g, .018 * k, .013 * k)
        M.ball('gem', p, .012 * k, .009 * k, .012 * k)
    return M

def shield(tier):
    """Face toward -Y; outline radius 0.207, back at y = -0.039 as on shield1."""
    M = Mesh()
    R = .203
    a = np.linspace(0, TAU, 73)[:-1]
    r = np.linspace(0, 1, 14)
    A, U = np.meshgrid(a, r, indexing='ij')
    dome = lambda u: -.048 - .030 * (1 - u ** 2)                  # face height
    face = np.stack([np.cos(A) * R * U, dome(U), np.sin(A) * R * U], -1)
    M.grid('base', face, wrap=True, out=np.broadcast_to(V(0, -1, 0), face.shape))
    back = np.stack([np.cos(A) * R * U, dome(U) + .009, np.sin(A) * R * U], -1)
    M.grid('trim', back, wrap=True, out=np.broadcast_to(V(0, 1, 0), back.shape))
    def ring(mat, u, rr, lift=0.0):
        M.tube(mat, np.stack([np.cos(a) * R * u, np.full(len(a), dome(u) - lift), np.sin(a) * R * u], 1), rr, closed=True, sides=8)
    on = lambda ang, u, lift=.004: V(np.cos(ang) * R * u, dome(u) - lift, np.sin(ang) * R * u)
    def studs(n, u, rr, off=0.0, mat='accent'):
        for i in range(n):
            M.ball(mat, on(TAU * (i + off) / n, u), rr, rr * .8, rr, n=8)
    def star(n, inner, outer, wide, mat='accent', off=0.0):
        for i in range(n):
            ang = TAU * (i + off) / n
            u = np.linspace(inner, outer, 10)
            half = wide * (1 - (u - inner) / (outer - inner)) + .0004
            mid = np.array([on(ang, x, .0065) for x in u])
            side = V(-np.sin(ang), 0, np.cos(ang))
            for s in (1, -1):
                edge = np.array([on(ang, x, .0015) for x in u]) + s * side * half[:, None]
                M.grid(mat, np.stack([edge, mid], 1), out=V(0, -1, 0))
    ring('accent' if tier in ('mithril', 'sunstone', 'aether') else 'trim', 1.0, .0125)
    ring('trim', 1.0, .0075, -.009)                               # rim backing
    boss = {'iron': .052, 'steel': .046, 'mithril': .042, 'sunstone': .050}[tier]
    if tier == 'iron':
        ring('trim', .62, .0055, .001)
        for i in range(4):
            ang = TAU * i / 4 + np.pi / 4
            M.tube('trim', [on(ang, u, .002) for u in np.linspace(.25, .97, 10)], .0085, sides=6)
        studs(20, .89, .0085)
        studs(8, .62, .0065, .5)
    elif tier == 'steel':
        ring('accent', .86, .0045, .001)
        star(4, .24, .83, .034, off=.5)
        star(4, .24, .60, .022)
        studs(16, .93, .0065, .5)
    elif tier in ('mithril', 'aether'):
        ring('trim', .80, .0045, .001)
        star(8, .22, .96, .019)
        star(8, .22, .62, .014, 'gem', .5)
        for i in range(8):
            M.ball('gem', on(TAU * (i + .5) / 8, .80, .006), .009, .007, .009, n=8)
    else:
        ring('accent', .42, .006, .002)
        star(12, .42, .95, .026)
        star(12, .42, .72, .014, 'gem', .5)
        studs(24, .895, .0055, .5)
    ring('accent', boss / R * 1.22, .0065, .002)
    h = {'iron': .046, 'steel': .058, 'mithril': .066, 'sunstone': .050}[tier]
    B, E = np.meshgrid(a, np.linspace(0, np.pi / 2, 9), indexing='ij')
    base_y = dome(boss / R) + .002
    dome_pts = np.stack([np.cos(B) * boss * np.cos(E), base_y - h * np.sin(E), np.sin(B) * boss * np.cos(E)], -1)
    M.grid('accent' if tier == 'sunstone' else 'base', dome_pts, wrap=True, out=dome_pts - V(0, base_y + .03, 0))
    top = V(0, base_y - h, 0)
    if tier == 'iron':
        M.ball('accent', top, .010, .007, .010)
    else:
        M.ball('gem', top, .020, .013, .020, n=12)
        g = np.linspace(0, TAU, 25)[:-1]
        M.tube('accent', top + np.stack([np.cos(g) * .022, np.full(24, .004), np.sin(g) * .022], 1), .0045, closed=True)
    # arm strap and hand grip on the back
    for z, wdt in ((.0, .011), (-.095, .014)):
        u = np.linspace(-1, 1, 14)
        path = np.stack([u * .085, -.052 + .022 * (1 - u ** 4), np.full(14, z)], 1)
        M.tube('trim', path, wdt * .7, sides=8)
        for s in (1, -1):
            M.ball('accent', V(s * .085, -.051, z), .012, .006, .012, n=8)
    return M

def kite(tier):
    """Steel, mithril and sunstone: kite shields. Measured from the LeftHand bone in Idle, Block and BlockIdle:
    the face looks along -Y and world up is -Z, so the point of the kite is at +Z."""
    M = Mesh()
    W, SH, TIP = .205, -.115, {'steel': .425, 'mithril': .455, 'sunstone': .435, 'aether': .475}[tier]
    x = np.linspace(-1, 1, 33)
    if tier == 'steel':                                     # plain arched top
        top = SH - .115 * np.sqrt(np.maximum(1 - x ** 2, 0))
    elif tier in ('mithril', 'aether'):                                 # swept up to a peak
        top = SH - .150 * (1 - np.abs(x)) ** 1.5 - .030 * np.sin(np.pi * np.abs(x))
    else:                                                   # raised crown between two shoulders
        top = SH - .125 * np.exp(-(x / .42) ** 2) - .042 * np.exp(-((np.abs(x) - .82) / .13) ** 2)
    t = np.linspace(0, 1, 25)[1:]
    side = W * (1 - t ** 1.9)
    zs = SH + (TIP - SH) * t
    line = np.concatenate([np.stack([x * W, top], 1), np.stack([side, zs], 1), np.stack([-side, zs], 1)[-2::-1]])
    y = lambda px: -.090 + .046 * (np.abs(px) / W) ** 2      # curved round the arm, clear of it everywhere
    on = lambda q, lift=0.0: np.stack([q[..., 0], y(q[..., 0]) - lift, q[..., 1]], -1)
    mid = np.array([0, 0.0])
    ring = lambda k: mid + (line - mid) * k
    G = np.stack([on(ring(k)) for k in np.linspace(0, 1, 11)], 1)
    M.grid('base', G, wrap=True, out=np.broadcast_to(V(0, -1, 0), G.shape))
    B = G + V(0, .009, 0)
    M.grid('trim', B, wrap=True, out=np.broadcast_to(V(0, 1, 0), B.shape))
    M.tube('accent' if tier != 'steel' else 'trim', on(line) + V(0, .003, 0), .0105, closed=True, sides=8)
    M.tube('accent', on(ring(.87), .001), .0036, closed=True, sides=6)
    rim = ring(.935)                                         # rivets at even spacing along the border
    seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(np.concatenate([rim, rim[:1]]), axis=0), axis=1))]
    for d in np.arange(26) / 26 * seg[-1]:
        q = np.array([np.interp(d, seg, np.r_[rim[:, i], rim[0, i]]) for i in (0, 1)])
        M.ball('accent' if tier not in ('mithril', 'aether') else 'trim', on(q, .002), .0055, .0045, .0055, n=6)

    def ray(ang, r0, r1, wide, mat='accent', lift=.0065):
        """Raised pointed ray; ang 0 = toward the point of the kite, turning toward +X."""
        d, n = np.array([np.sin(ang), np.cos(ang)]), np.array([np.cos(ang), -np.sin(ang)])
        r = np.linspace(r0, r1, 12)[:, None]
        half = wide * (1 - (r - r0) / (r1 - r0)) + .0004
        for s in (1, -1):
            M.grid(mat, np.stack([on(d * r + s * n * half, .0010), on(d * r, lift)], 1), out=V(0, -1, 0))
    reach = lambda ang, k: k * max(np.linalg.norm(q) for q in line
                                   if abs(np.angle(np.exp(1j * (np.arctan2(q[0], q[1]) - ang)))) < .12)
    if tier == 'steel':                                      # great cross with a star behind the boss
        for a_ in (0, np.pi / 2, np.pi, -np.pi / 2):
            ray(a_, .035, reach(a_, .85), .030)
        for a_ in (np.pi / 4, 3 * np.pi / 4, -np.pi / 4, -3 * np.pi / 4):
            ray(a_, .035, .110, .020, 'trim')
    elif tier in ('mithril', 'aether'):                                  # long star over folded wings
        for a_ in (0, np.pi):
            ray(a_, .03, reach(a_, .85), .024)
        for s in (1, -1):
            for i in range(5):                               # wing feathers, sweeping up and out
                u = np.linspace(0, 1, 14)
                a0, a1 = np.radians(74 + 13 * i), np.radians(98 + 15 * i)
                r = .040 + (.128 - .004 * i) * u
                a_ = a0 + (a1 - a0) * u ** 1.4
                c = np.stack([s * np.sin(a_) * r, np.cos(a_) * r], 1)
                n = unit(np.gradient(c, axis=0))[:, ::-1] * [1, -1]
                half = .0095 * np.sin(np.pi * np.clip(u * .85 + .12, 0, 1))[:, None]
                for e in (1, -1):
                    M.grid('accent', np.stack([on(c + e * n * half, .001), on(c, .0065)], 1), out=V(0, -1, 0))
            ray(s * np.radians(24), .04, .185, .012, 'gem')
        for z in (.285, .325):
            M.ball('gem', on(np.array([0, z]), .007), .007, .006, .012, n=8)
        if tier == 'aether':                                 # a halo behind the stone, crystal points on it
            h_ = np.linspace(0, TAU, 49)[:-1]
            M.tube('accent', on(np.stack([np.cos(h_), np.sin(h_)], 1) * .088, .004), .0048, closed=True, sides=8)
            for i in range(12):
                ray(TAU * (i + .5) / 12, .055, .112, .011, 'gem', lift=.0100)
    else:                                                    # sun, with flames running down to the point
        for i in range(16):
            a_ = TAU * i / 16
            ray(a_, .05, .150 if i % 2 == 0 else .108, .017, 'accent' if i % 2 == 0 else 'gem')
        ray(0, .05, reach(0, .85), .024, lift=.0085)
        for s in (1, -1):
            for z0, z1, dx in ((.165, .275, .050), (.235, .335, .030)):
                u = np.linspace(0, 1, 12)
                c = np.stack([s * dx * (np.sin(np.pi * u) * .8 + .35) * (1 - .25 * u), z0 + (z1 - z0) * u], 1)
                half = .008 * np.sin(np.pi * np.clip(u * .8 + .18, 0, 1))[:, None]
                for e in (1, -1):
                    M.grid('accent', np.stack([on(c + e * half * [1, 0], .001), on(c, .006)], 1), out=V(0, -1, 0))
    a = np.linspace(0, TAU, 41)[:-1]                         # boss and stone
    r = .044 if tier != 'sunstone' else .052
    M.tube('accent', on(np.stack([np.cos(a), np.sin(a)], 1) * r * 1.12, .002), .0060, closed=True, sides=8)
    A, E = np.meshgrid(a, np.linspace(0, np.pi / 2, 9), indexing='ij')
    h = .032
    dome = np.stack([np.cos(A) * r * np.cos(E), y(0) - h * np.sin(E) + .002, np.sin(A) * r * np.cos(E)], -1)
    M.grid('base' if tier != 'sunstone' else 'accent', dome, wrap=True, out=dome - V(0, y(0) + .03, 0))
    top_ = V(0, y(0) - h + .002, 0)
    M.ball('gem', top_, .019, .011, .019, n=12)
    M.tube('accent', top_ + np.stack([np.cos(a) * .021, 0 * a + .003, np.sin(a) * .021], 1), .0042, closed=True)
    for z, wide in ((0.0, .008), (-.085, .010)):             # hand grip and strap
        u = np.linspace(-1, 1, 14)
        q = np.stack([u * .085, 0 * u + z], 1)
        path = on(q) + V(0, .008, 0) + V(0, 1, 0) * (.052 * (1 - u ** 4))[:, None]
        M.tube('trim', path, wide, sides=8)
    return M

def bow(tier):
    """Same limb curve as bow0: tips on x = 0 at z = +-0.45, belly toward +X, y = 0.027."""
    M = Mesh()
    s = np.linspace(-1, 1, 61)
    z = s * .448
    x = np.interp(np.abs(s), [0, .12, .25, .45, .65, .82, .92, 1], [.072, .072, .088, .082, .058, .026, .004, .002])
    y = np.full(61, .027)
    limb = np.stack([x, y, z], 1)
    r = np.interp(np.abs(s), [0, .2, .32, .7, 1], [.017, .0165, .0135, .0095, .0055])
    M.tube('base', limb, r, sides=10)
    M.tube('accent', [V(0, .027, -.446), V(0, .027, .446)], .0016, sides=5)            # string
    k = np.abs(s) < .17
    M.tube('trim', limb[k], .0195, sides=10)
    for zz in (-.076, 0, .076):
        a = np.linspace(0, TAU, 17)[:-1]
        M.tube('accent', V(.072, .027, zz) + np.stack([np.cos(a) * .020, np.sin(a) * .020, 0 * a], 1), .0036, closed=True)
    M.tube('accent', limb + V(.0125, 0, 0) * np.clip((np.abs(s) - .2) * 8, 0, 1)[:, None] * (r / .0135)[:, None], .0028)
    for e in (1, -1):
        tipz = e * .448
        M.ball('accent', V(.002, .027, tipz), .010, .010, .014)
        M.tube('accent', [V(.002, .027, tipz), V(.022, .027, tipz + e * .030), V(.046, .027, tipz + e * .034)],
               [.0075, .0052, .0008], sides=8)
        root = V(np.interp(.45, np.abs(s[30:]), x[30:]), .027, e * .20)
        if tier == 'aether':                       # crystal thorns between the feathers
            for i in range(3):
                zz = e * (.225 + .065 * i)
                p0 = V(np.interp(abs(zz) / .448, np.abs(s[30:]), x[30:]) + .006, .027, zz)
                M.tube('gem', [p0, p0 + V(.016, 0, e * .010), p0 + V(.036 - .006 * i, 0, e * .034)], [.0060, .0072, .0004], sides=6)
        if tier in ('mithril', 'aether'):                      # feathers swept along the back of each limb
            for i in range(4):
                p0 = root + V(.006, 0, e * .045 * i)
                p0[0] = np.interp(abs(p0[2]) / .448, np.abs(s[30:]), x[30:]) + .006
                M.tube('accent', [p0, p0 + V(.030, 0, e * .030), p0 + V(.040 - .004 * i, 0, e * .078)],
                       [.0052, .0065 - .0006 * i, .0006], sides=6)
            M.ball('gem', V(.072 + .017, .027, e * .105), .008, .010, .014)
        else:                                      # flame tongues and sun stones
            for i in range(5):
                zz = e * (.125 + .058 * i)
                p0 = V(np.interp(abs(zz) / .448, np.abs(s[30:]), x[30:]) + .008, .027, zz)
                M.tube('accent', [p0, p0 + V(.022, 0, e * .008), p0 + V((.046 if i % 2 == 0 else .032), 0, e * .040)],
                       [.0075, .0050, .0005], sides=6)
                M.ball('gem', p0 + V(.001, 0, 0), .0075, .0115, .0100, n=8)
    M.ball('gem', V(.072 + .019, .027, 0), .010, .013, .017, n=10)
    return M

def save(M, tier, path):
    """make_helmets' writer, minus the helmet's node rotation: these are already in their final space."""
    n = write(M, tier, path)
    data = open(path, 'rb').read()
    l = struct.unpack('<I', data[12:16])[0]
    js = json.loads(data[20:20 + l])
    js['nodes'] = [{'mesh': 0, 'name': os.path.basename(path)[:-4]}]
    j = json.dumps(js, separators=(',', ':')).encode()
    j += b' ' * (-len(j) % 4)
    rest = data[20 + l:]
    with open(path, 'wb') as fh:
        fh.write(struct.pack('<4sII', b'glTF', 2, 20 + len(j) + len(rest)))
        fh.write(struct.pack('<I4s', len(j), b'JSON') + j + rest)
    return n

JOBS = [('sword', t) for t in T4] + [('dagger', t) for t in T4] + [('shield', t) for t in T4] + \
       [('bow', t) for t in ('mithril', 'sunstone', 'aether')]          # there are no iron or steel bows

if __name__ == '__main__':
    for kind, tier in JOBS:
        if sys.argv[2:] and tier not in sys.argv[2:]:
            continue
        M = (shield if tier == 'iron' else kite)(tier) if kind == 'shield' else bow(tier) if kind == 'bow' else hilted(tier, kind)
        print(kind, tier, save(M, tier, f'{sys.argv[1]}/{kind}_{tier}.glb'), 'tris', flush=True)
