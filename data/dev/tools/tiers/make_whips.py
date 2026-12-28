#!/usr/bin/env python3
"""Whips (2026-12-27): models/whip0.glb and whip_<tier>.glb, coiled in the hand, and whiph*.glb, the handle alone for while it swings:
then client/cl_whip.qc draws the lash. Same coordinates as the daggers (make_weapons.py): grip round z = 0, business end +Z.
The lash leaves the handle at z = .115 (WHIP_TIP_METRES in cl_whip.qc).   Run: python3 make_whips.py <models dir>"""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_helmets import Mesh, TIERS
from make_weapons import V, TAU, grip, jewel, save      # save, not write: write is for helmets and turns the model round

TIERS['plain'] = TIERS['padded']      # the same browns without the quilting


def whip(tier, coil):
    M = Mesh(); c = V(.133, .027, 0); L = tier == 'padded'
    grip(M, c, -.105, .085, .0150)
    for z, r in ((-.105, .0195), (-.03, .0172), (.045, .0172), (.085, .0185)):
        a = np.linspace(0, TAU, 17)[:-1]; M.tube('trim' if L else 'accent', c + np.stack([np.cos(a) * r, np.sin(a) * r, np.full(16, z)], 1), .0042, closed=True)
    M.ball('trim' if L else 'accent', c + V(0, 0, -.120), .022, .022, .020, n=12)
    if tier in ('steel', 'mithril', 'sunstone'): jewel(M, c + V(0, 0, -.120), .019, .009)
    M.tube('base', [c + V(0, 0, .080), c + V(0, 0, .100), c + V(0, 0, .125)], [.0135, .0115, .0095], sides=8)
    if coil:      # three loose loops hanging off the end, the tail tucked through
        s = np.linspace(0, 1, 130); a = s * 3.25 * TAU; R = .074 + .016 * np.sin(s * 9) - .010 * s; o = c + V(0, 0, .125 + .078)
        P = o + np.stack([np.sin(a) * R, .020 * (s * 2 - 1) + .006 * np.sin(a * 1.0), -np.cos(a) * R * 1.12], 1); r = .0092 - .0048 * s
        M.tube('base', np.concatenate([[c + V(0, -.012, .112)], P]), np.r_[.0095, r], sides=7)
        b = np.linspace(0, TAU, 13)[:-1]
        for k in (.18, .5, .82): i = int(k * 129); M.tube('trim' if L else 'accent', P[i] + np.stack([np.cos(b) * .0008, np.sin(b) * (r[i] + .003), np.zeros(12)], 1), .0026, closed=True)
        e = P[-1]; M.tube('trim' if L else 'accent', [e, e + V(.012, .004, .022), e + V(.016, .006, .045)], [.0046, .0040, .0006], sides=6)
        if not L:
            for i in range(20, 130, 14): M.ball('accent', P[i], r[i] * 1.6, r[i] * 1.6, r[i] * 1.6, n=6)
    return M


if __name__ == '__main__':
    d = sys.argv[1]
    for tier in ('padded', 'iron', 'steel', 'mithril', 'sunstone'):
        for coil in (1, 0): p = f"{d}/{'whip' if coil else 'whiph'}{'0' if tier == 'padded' else '_' + tier}.glb"; save(whip(tier, coil), 'plain' if tier == 'padded' else tier, p); print(p, os.path.getsize(p))
