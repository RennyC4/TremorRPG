#!/usr/bin/env python3
"""The hitching rail of the stable in Elderfen (Stable_Draw, cl_mount.qc): posts, beam, trough of hay.  python3 stable_rail.py <models dir>"""
from giantkit import *
c8 = lambda *q: np.array(q) / 255.; R_ = np.random.RandomState(2); G = Rig(); G.bone('Root', None, (0, 0, 0))
for x in (-4.4, -1.47, 1.47, 4.4): G.put(prism((x, -.3, 0), (0, 1, 0), 1.45, .075, .065, 8, 0, 0), 'Root', 'wood')
for y, r in ((1.02, .055), (.62, .042)): G.put(prism((-4.75, y, .0), (1, 0, 0), 9.5, r, r, 8, 0, 0), 'Root', 'wood')
for x in (-2.9, 0, 2.9):
    for z, y in ((.62, .20), (.18, .20)): G.put((ico(0)[0] * [.0, 0, 0], ico(0)[1]), 'Root', 'wood') if 0 else G.put(prism((x - .62, y, z), (1, 0, 0), 1.24, .16, .16, 4, 0, 0), 'Root', 'wood')
    G.put(prism((x - .60, .14, .40), (1, 0, 0), 1.2, .20, .20, 4, 0, 0), 'Root', 'wood'); q, g = ico(2); G.put((q * [.56, .13, .20] * (1 + .25 * R_.rand(len(q), 1)) + [x, .34, .40], g), 'Root', 'hay')
    for k in range(16): a = R_.rand() * 6.3; p = np.array([x + R_.uniform(-.5, .5), .40, .40 + R_.uniform(-.15, .15)]); G.put(prism(p, (math.cos(a), .5, math.sin(a)), .22, .012, .004, 3, 0, 0), 'Root', 'hay')
def paint(part, X, N):
    n = n3(X * ([.6, 5, 5] if part == 'wood' else [4, 9, 9]), 3., 1, 4); L = ((52, 34, 20), (128, 90, 54)) if part == 'wood' else ((132, 100, 36), (226, 190, 96)); return ramp(np.clip(n * 1.3 - .15 + .15 * N[:, 1], 0, 1), [(0, c8(*L[0])), (1, c8(*L[1]))])
G.clip('Idle', 1., lambda p, t: None, 1); G.save(sys.argv[1] + '/stable_rail.glb', paint, 512, None, name='stable_rail')
