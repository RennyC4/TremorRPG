#!/usr/bin/env python3
"""Weapons of the three giants, level 90 (2026-12-27): Cinderfang Sword (a fang of Vharaxis), Hillbreaker Maul (the top of Grumhold's tree), Starfall Bow (Ysmere).
Same coordinates as the other weapons (make_weapons.py): right hand at z = 0, blade or head at +Z.  Run: python3 make_giants.py <models dir>"""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_helmets import Mesh, TIERS
from make_weapons import V, TAU, jewel, grip, bow, save
TIERS['cinderfang'] = ((206, 186, 148), (.20, .055, .045), (.30, .15, .11), (1.0, .34, .06), .5)
TIERS['hillbreaker'] = ((96, 68, 42), (.15, .145, .15), (.40, .40, .38), (.13, .23, .05), .9)
TIERS['starfall'] = ((52, 66, 140), (.10, .12, .28), (.66, .80, 1.0), (.42, .85, 1.0), .35)
C = V(.134, .031, 0)
def loft(M, mat, P, A, B, n=10, close=True):
    """flattened horn: centres P, half widths A along the curve's plane (x), half thicknesses B (y)"""
    P = np.asarray(P, float); th = np.linspace(0, TAU, n + 1); d = np.gradient(P, axis=0); d /= np.linalg.norm(d, axis=1, keepdims=True); s = np.stack([d[:, 2], 0 * d[:, 0], -d[:, 0]], 1); G = P[:, None] + np.array(A)[:, None, None] * np.cos(th)[None, :, None] * s[:, None] + np.array(B)[:, None, None] * np.sin(th)[None, :, None] * V(0, 1, 0); M.grid(mat, G, out=G - P[:, None])
def fang():
    M = Mesh(); z = np.linspace(.055, .74, 22); u = (z - z[0]) / (z[-1] - z[0]); x = .052 * u ** 1.7 - .012 * np.sin(u * np.pi); P = np.stack([C[0] + x, 0 * z + C[1], z], 1); w = .040 * (1 - u ** 2.6) ** .75 * (1 - .15 * u) + .0008; t = .0135 * (1 - u ** 2.2) ** .7 + .0006
    loft(M, 'base', P, w, t, 14); loft(M, 'gem', P[1:17] + V(-.004, 0, 0), .0058 * np.sin(np.linspace(.35, np.pi, 16)) + .0008, t[1:17] + .0014, 8)      # the fire is still in it
    for k in range(5): q = 3 + 3 * k; e = P[q] - V(w[q] * .82, 0, 0); M.tube('base', [e, e + V(-.018 + .002 * k, 0, -.006), e + V(-.030 + .003 * k, 0, -.020)], [.0085 - .001 * k, .0055 - .0006 * k, .0005])       # saw teeth along the back
    for s in (1, -1): M.tube('accent', [C + V(0, 0, .040), C + V(s * .050, 0, .036), C + V(s * .088, 0, .062), C + V(s * .098, 0, .104)], [.0150, .0120, .0080, .0008], sides=8); M.tube('accent', [C + V(s * .02, 0, .030), C + V(s * .052, 0, .008), C + V(s * .070, 0, -.012)], [.0085, .0058, .0006])        # guard of horns
    M.ball('trim', C + V(0, 0, .046), .026, .020, .018, n=12); jewel(M, C + V(0, 0, .046), .020, .012); grip(M, C, -.128, .030, .0145)
    M.ball('trim', C + V(0, 0, -.142), .019, .017, .016, n=10)
    for a in (0, TAU / 3, 2 * TAU / 3): d = V(np.cos(a), np.sin(a), 0); M.tube('accent', [C + d * .010 + V(0, 0, -.150), C + d * .020 + V(0, 0, -.172), C + d * .010 + V(0, 0, -.196)], [.0072, .0050, .0005])           # a claw for a pommel
    return M
def tree():
    M = Mesh(); R = np.random.default_rng(6); a = np.linspace(0, TAU, 17)[:-1]; z = np.linspace(-.30, .66, 15); r = np.interp(z, [-.30, -.1, .2, .42, .58, .66], [.017, .0165, .019, .030, .052, .058]); M.tube('base', np.stack([C[0] + .006 * np.sin(z * 11), C[1] + .005 * np.cos(z * 13), z], 1), r, sides=11)
    s = np.linspace(0, 1, 140); b = s * 12 * TAU
    for z0, z1 in ((-.13, .06), (.18, .34)): q = np.interp(z0 + (z1 - z0) * s, z, r) + .0015; M.tube('accent', C + np.stack([np.cos(b) * q, np.sin(b) * q, z0 + (z1 - z0) * s], 1), .0026)
    for zb in (.42, .55): q = np.interp(zb, z, r) + .004; M.tube('trim', C + np.stack([np.cos(a) * q, np.sin(a) * q, np.full(16, zb)], 1), .0095, closed=True); [M.ball('trim', C + V(np.cos(e) * (q + .009), np.sin(e) * (q + .009), zb), .0055, .0055, .0055) for e in a[::4]]
    for k in range(10):
        e = k * TAU / 10 + R.uniform(-.15, .15); d = V(np.cos(e), np.sin(e) * .85, 0); l = R.uniform(.075, .125); up = R.uniform(-.03, .05); M.tube('base', [C + d * .030 + V(0, 0, .60), C + d * .062 + V(0, 0, .655), C + d * (.062 + l * .55) + V(0, 0, .668 + up * .4), C + d * (.062 + l) + V(0, 0, .66 + up)], [.026, .020, .012, .0014], sides=7)      # roots
    for k in range(5): e = k * TAU / 5 + .4; M.ball('accent', C + V(np.cos(e) * .046, np.sin(e) * .042, .668 + .012 * (k % 2)), .030, .027, .026, n=5)         # stones the roots won't let go of
    for k in range(9): e = R.uniform(0, TAU); q = R.uniform(.046, .058); p = C + V(np.cos(e) * q, np.sin(e) * q, R.uniform(.45, .64)); M.tube('gem', [p, p + V(np.cos(e) * .008, np.sin(e) * .008, .012), p + V(np.cos(e) * .012, np.sin(e) * .012, .030)], [.0085, .0055, .0005])                    # moss
    M.ball('trim', C + V(0, 0, -.31), .024, .024, .020, n=9); return M
def star():
    M = bow('aether')
    for s in (1, -1):
        for x, z, l in ((.128, .16, .050), (.108, .27, .062), (.074, .38, .056)): p = V(x + .010, .027, s * z); M.tube('gem', [p, p + V(.012, 0, s * l * .45), p + V(.018, 0, s * l)], [.0046, .0068, .0004], sides=5)
    return M
if __name__ == '__main__':
    d = sys.argv[1]; print(save(fang(), 'cinderfang', d + '/sword_cinderfang.glb'), save(tree(), 'hillbreaker', d + '/maul_hillbreaker.glb'), save(star(), 'starfall', d + '/bow_starfall.glb'), 'triangles')
