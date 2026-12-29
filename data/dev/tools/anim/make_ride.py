#!/usr/bin/env python3
"""The rider (Mounts, 2026-12-29): Ride (walk, stand) and RideGallop for player_m / player_f, made for tools/giants/horse.py. The clips hold the
player up at saddle height, nothing has to be moved in the game. Runs after make_emotes / make_moves.
Run: python3 make_ride.py <models dir>"""
from make_emotes import *
HIPS = 1.73                                                                 # hip joint over the ground, on the saddle
def ride(path):
    b = Body(path); i = b.id; b.base = [dict(n) for n in b.N]; b.anim('Idle', 0, b.base); fist = [dict(n) for n in b.base]; b.anim('Slash', 0, fist)
    for n, k in i.items():
        if 'Hand' in n and n not in ('LeftHand', 'RightHand'): b.base[k] = fist[k]
    for n in ('Hips',): b.base[i[n]] = dict(b.N[i[n]])
    def f(lean, bob, back, hy, hz, up):
        def pose(u):
            s = float(s2(PI2 * u)); q = float(s2(PI2 * (u - .15))); h = HIPS + up + bob * s; o = {}
            for S_, m in (('L', 1), ('R', -1)):
                o[S_] = dict(clav=np.eye(3), hand=V(.065, hy + .8 + bob * .3 * q, hz + .01 * m), pole=V(.75, -1, -.55), palm=V(-1, .15, .1), wrist=8., dev=4., world=True, foot=V(.335, .95 + bob * .2 * s, .015 + up * .3), knee=V(.62, .15, 1), fworld=True, flat=1., point=-12., turn=20.)
            return dict(hips=V(0, h, -.055 - back), tilt=X(lean + bob * 60 * q), spine=X(-lean * .10 + bob * 40 * q), neck=X(-lean * .42 - bob * 50 * q), **o)
        return pose
    b.add('Ride', f(3, .008, 0, 1.03, .235, 0), 1.05, 16, True); b.add('RideGallop', f(27, .022, .05, 1.06, .33, .045), .46, 12, True); b.g.save(path)
if __name__ == '__main__':
    for n in ('player_m', 'player_f'): p = f'{sys.argv[1]}/{n}.glb'; ride(p); print(n, os.path.getsize(p) // 1024, 'KB')
