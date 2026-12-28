#!/usr/bin/env python3
"""Mauls (2026-12-27): models/maul0.glb (oak) and maul_<tier>.glb. Same coordinates as the swords (make_weapons.py): right hand at z = 0, head at +Z.
Run: python3 make_mauls.py <models dir>"""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_helmets import Mesh, TIERS
from make_weapons import V, TAU, jewel, save      # save, not write: write is for helmets and turns the model round

TIERS['plain'] = TIERS['padded']      # the same browns without the quilting


def block(M, mat, c, hx, hy, hz, b):
    """a box with bevelled edges, hx hy hz = half sizes"""
    for ax in range(3):
        for s in (1, -1):
            o = V(0, 0, 0); o[ax] = s; h = [hx, hy, hz]; i, j = [k for k in range(3) if k != ax]; P = []
            for u in (-1, 1):
                for w in (-1, 1): q = V(0, 0, 0); q[ax] = s * h[ax]; q[i] = u * (h[i] - b); q[j] = w * (h[j] - b); P.append(c + q)
            M.grid(mat, np.array(P).reshape(2, 2, 3), out=o)
    h = [hx, hy, hz]
    for a in range(3):
        for d in range(a + 1, 3):
            k = 3 - a - d
            for s in (1, -1):
                for t in (1, -1):
                    P = []
                    for w in (-1, 1):
                        p = V(0, 0, 0); q = V(0, 0, 0); p[a] = s * h[a]; p[d] = t * (h[d] - b); q[a] = s * (h[a] - b); q[d] = t * h[d]; p[k] = q[k] = w * (h[k] - b); P += [c + p, c + q]
                    o = V(0, 0, 0); o[a] = s; o[d] = t; M.grid(mat, np.array(P).reshape(2, 2, 3), out=o)
    for s in (1, -1):
        for t in (1, -1):
            for w in (1, -1): M.add(mat, [c + V(s*hx, t*(hy-b), w*(hz-b)), c + V(s*(hx-b), t*hy, w*(hz-b)), c + V(s*(hx-b), t*(hy-b), w*hz)], [[0, 1, 2]], out=np.tile(V(s, t, w), (3, 1)))


def maul(tier):
    M = Mesh(); c = V(.134, .031, 0); oak = tier == 'padded'; a = np.linspace(0, TAU, 17)[:-1]; metal = 'trim' if oak else 'accent'
    ring = lambda mat, z, r, w: M.tube(mat, c + np.stack([np.cos(a) * r, np.sin(a) * r, np.full(16, z)], 1), w, closed=True)
    M.tube('trim', [c + V(0, 0, z) for z in (-.26, -.1, .1, .3, .56)], [.0165, .0170, .0168, .0175, .0190], sides=10)      # haft
    s = np.linspace(0, 1, 150); b = s * 13 * TAU
    for z0, z1 in ((-.10, .07), (.20, .37)): M.tube('base', c + np.stack([np.cos(b) * .0180, np.sin(b) * .0180, z0 + (z1 - z0) * s], 1), .0024)
    for z in (-.112, .082, .19, .38): ring(metal, z, .0195, .0042)
    M.ball(metal, c + V(0, 0, -.27), .026, .026, .024, n=10)
    H = c + V(0, 0, .60); L = {'padded': .118, 'iron': .122, 'steel': .128, 'mithril': .126, 'sunstone': .124}[tier]
    if oak:      # a stump of oak, iron bound
        M.tube('base', [H + V(x, 0, 0) for x in (-L, -L * .98, 0, L * .98, L)], [.060, .070, .076, .070, .060], sides=12); M.ball('base', H + V(-L, 0, 0), .003, .060, .060, n=12); M.ball('base', H + V(L, 0, 0), .003, .060, .060, n=12)
        for x in (-.085, .085): M.tube('trim', H + np.stack([np.full(16, x), np.cos(a) * .0745, np.sin(a) * .0745], 1), .0085, closed=True)
        return M
    block(M, 'base', H, L * .72, .058, .066, .010)
    for q in (1, -1):      # striking faces
        block(M, 'trim', H + V(q * L * .80, 0, 0), L * .12, .048, .055, .006); block(M, 'base', H + V(q * L * .98, 0, 0), L * .14, .064, .073, .012)
    for z in (-.066, .066): ring(metal, .60 + z * 1.05, .030, .0070)
    if tier == 'iron':
        for q in (1, -1):
            for y in (-.034, .034):
                for z in (-.038, .038): M.ball('accent', H + V(q * (L * 1.125), y, z), .008, .009, .009, n=6)
    if tier in ('steel', 'mithril', 'sunstone'):
        jewel(M, H, .058, .020 if tier != 'sunstone' else .026); M.tube('accent', [H + V(0, 0, .066), H + V(0, 0, .10), H + V(0, 0, .135)], [.020, .012, .001], sides=8)
        for q in (1, -1):
            for y in (.060, -.060): M.tube('accent', [H + V(q * .030, y, -.045), H + V(q * .066, y * 1.02, 0), H + V(q * .030, y, .045)], .0052)
    if tier == 'mithril':      # crystals along the faces
        for q in (1, -1):
            for y, z in ((0, .050), (0, -.050), (.040, 0), (-.040, 0), (0, 0)): M.tube('gem', [H + V(q * L * 1.10, y, z), H + V(q * (L * 1.10 + .030), y * 1.1, z * 1.1)], [.013, .0006], sides=6)
    if tier == 'sunstone':     # flames of the sun round the stone, molten faces
        for k in range(12): e = k / 12 * TAU; [M.tube('accent', [H + V(np.cos(e) * .030, y, np.sin(e) * .030), H + V(np.cos(e) * (.056 if k % 2 else .046), y * 1.02, np.sin(e) * (.056 if k % 2 else .046))], [.0055, .0006]) for y in (.060, -.060)]
        for q in (1, -1): M.ball('gem', H + V(q * L * 1.12, 0, 0), .008, .044, .050, n=14)
    return M


if __name__ == '__main__':
    for tier in ('padded', 'iron', 'steel', 'mithril', 'sunstone'): p = f"{sys.argv[1]}/maul{'0' if tier == 'padded' else '_' + tier}.glb"; save(maul(tier), 'plain' if tier == 'padded' else tier, p); print(p, os.path.getsize(p))
