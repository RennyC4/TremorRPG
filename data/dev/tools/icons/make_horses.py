#!/usr/bin/env python3
"""Icons of the horses (their portraits) and the riding lessons (a horseshoe).  python3 make_horses.py ../../../gfx/icons ../../../models"""
import sys, math
import make_dusk as G, make_icons as K
from PIL import ImageDraw
for c in ('chestnut', 'grey', 'black'):
    im = G.draw(f'{sys.argv[2]}/horse_{c}.glb', (-1, -.10, -.75), (0, 1, 0)); b = im.getbbox(); w, h = b[2] - b[0], b[3] - b[1]; L = im.crop((b[0], b[1], b[0] + int(w * .5), b[3])).getbbox(); left = im.crop((b[0], b[1], b[0] + w // 2, b[1] + h // 5)).getbbox() is not None
    x0 = b[0] if left else b[2] - int(h * .50); im = im.crop((x0, b[1], x0 + int(h * .50), b[1] + int(h * .46))); G.icon(im, f'{sys.argv[1]}/item_{c}horse.png', 0, 236)
for n, c, hi in (('riding', (120, 126, 138, 255), (190, 196, 206, 255)), ('masterriding', (196, 146, 50, 255), (250, 216, 120, 255))):
    im = K.new(); d = ImageDraw.Draw(im); P = [(128 + 66 * math.cos(a), 116 + 74 * math.sin(a)) for a in [math.radians(q) for q in range(128, 413, 6)]]; P = [(x + (128 - x) * max(0, y - 150) / 260, y) for x, y in P]
    for wd, col in ((54, K.OUTLINE), (38, c)): [d.ellipse([x - wd / 2, y - wd / 2, x + wd / 2, y + wd / 2], fill=col) for x, y in P]
    for x, y in P: d.ellipse([x - 13, y - 17, x + 5, y + 1], fill=hi)
    for x, y in P: d.ellipse([x - 7, y - 9, x + 12, y + 10], fill=c)
    for x, y in P[5:-4:6]: d.ellipse([x - 5, y - 5, x + 5, y + 5], fill=K.OUTLINE)
    K.finish(K.drop_shadow(im), f'{sys.argv[1]}/item_{n}lesson.png')
