#!/usr/bin/env python3
"""Icons of the Titan tier (2026-12-27). Run: python3 make_titan.py ../../../gfx/icons
Weapons and shield are drawn like the other dungeon loot; armor, bow and ore are the sunstone icons in black iron, copper and embers."""
import os, sys
import numpy as np
from PIL import Image
import make_icons as K
from make_trades import whip, maul
from make_dungeon import kite

def ramp(l, stops):
    xs = [s[0] for s in stops]; return np.stack([np.interp(l, xs, [s[1][i] for s in stops]) for i in range(3)], -1)
def recolor(src, dst, stops, frame=(196, 108, 60), rock=False):
    im = np.asarray(Image.open(src).convert('RGBA')).astype(float); c = im[..., :3] / 255; h, w = c.shape[:2]; mx = c.max(-1); mn = c.min(-1); sat = (mx - mn) / np.maximum(mx, 1e-6); l = c @ [.3, .59, .11]
    warm = np.clip((c[..., 0] - c[..., 2] - .06) * 9, 0, 1); yy, xx = np.mgrid[:h, :w]; edge = np.minimum(np.minimum(xx, w - 1 - xx), np.minimum(yy, h - 1 - yy)) / w
    inner = np.clip((edge - .105) * 40, 0, 1); hot = np.clip((sat - .74) * 9, 0, 1) * np.clip((mx - .75) * 8, 0, 1) if not rock else np.clip((sat - .55) * 9, 0, 1) * np.clip((mx - .7) * 8, 0, 1)
    new = ramp(l, stops) / 255; ember = np.array([1, .42, .10]) * (.55 + .6 * l[..., None]); new = new * (1 - hot[..., None]) + ember * hot[..., None]
    if rock: new = np.where((edge > .1)[..., None], new, c)
    fr = np.array(frame) / 255 * (.35 + 1.0 * l[..., None]); m = (warm * inner)[..., None] if not rock else inner[..., None]; o = c * (1 - m) + new * m; fm = (np.clip((.12 - edge) * 40, 0, 1) * np.clip((l - .16) * 12, 0, 1))[..., None]; o = o * (1 - fm) + np.clip(fr, 0, 1) * fm
    Image.fromarray(np.concatenate([np.clip(o * 255, 0, 255), im[..., 3:]], -1).astype('u1')).save(dst)
if __name__ == '__main__':
    d = sys.argv[1]; p = lambda n: os.path.join(d, 'item_' + n + '.png'); c, m, g = (74, 70, 80, 255), (206, 118, 68, 255), (255, 120, 30, 255)
    K.blade_weapon(p('titansword'), 168, 30, K.shade(c, 1.3), m, (60, 44, 40, 255)); K.blade_weapon(p('titandagger'), 104, 26, K.shade(c, 1.3), m, (60, 44, 40, 255)); whip(p('titanwhip'), (150, 66, 34, 255), (74, 70, 80, 255)); maul(p('titanmaul'), c, m, g); kite(p('titanshield'), c, m, g)
    S = [(0, (12, 10, 14)), (.25, (34, 30, 38)), (.55, (74, 70, 82)), (.72, (112, 104, 114)), (.80, (196, 112, 66)), (1, (246, 176, 122))]
    for k in ('armor', 'helmet', 'shoulders', 'greaves', 'boots', 'gloves', 'bow'): recolor(p('sunstone' + k), p('titan' + k), S)
    recolor(p('sunstoneore'), p('titanore'), [(0, (8, 6, 8)), (.4, (40, 36, 42)), (1, (110, 100, 106))], rock=True)
