#!/usr/bin/env python3
"""Icons of the dungeon loot (2026-12-27). Run: python3 make_dungeon.py ../../../gfx/icons"""
import math, os, sys
import make_icons as K
from make_icons import OUTLINE, poly, finish, glow
from make_trades import whip, maul
from PIL import ImageDraw


def kite(path, face, rim, gem):
    img = K.new(); d = ImageDraw.Draw(img)
    o = [(128, 26), (204, 52), (206, 112), (178, 178), (128, 236), (78, 178), (50, 112), (52, 52)]; q = lambda k: [(128 + (x - 128) * k, 120 + (y - 120) * k) for x, y in o]
    poly(d, o, rim, width=9); poly(d, q(.80), face, width=5)
    d.polygon([(128, 40), (128, 206), (84, 164), (68, 108), (70, 66)], fill=K.shade(face, 1.25)); d.line([(128, 40), (128, 210)], fill=rim, width=10); d.line([(70, 96), (186, 96)], fill=rim, width=10)
    img = glow(img, gem, (128, 96), 60, .5); d = ImageDraw.Draw(img); d.ellipse([102, 70, 154, 122], fill=gem, outline=OUTLINE, width=7); d.ellipse([114, 80, 128, 94], fill=(255, 255, 255, 210)); finish(K.drop_shadow(img), path)


if __name__ == "__main__":
    p = lambda n: os.path.join(sys.argv[1], n + ".png")
    for t, c, m, g in (("drowned", (64, 124, 118, 255), (176, 164, 98, 255), (60, 240, 190, 255)), ("sunless", (62, 54, 66, 255), (240, 180, 70, 255), (255, 88, 30, 255))):
        K.blade_weapon(p(f"item_{t}sword"), 168, 30, K.shade(c, 1.35), m, (60, 44, 40, 255)); K.blade_weapon(p(f"item_{t}dagger"), 104, 26, K.shade(c, 1.35), m, (60, 44, 40, 255))
        whip(p(f"item_{t}whip"), c, m); maul(p(f"item_{t}maul"), c, m, g); kite(p(f"item_{t}shield"), c, m, g)
    K.jewel_ring(p("item_tidebellring"), (150, 160, 120, 255), (40, 220, 190, 255), "round"); K.jewel_ring(p("item_sunlesssignet"), (232, 172, 66, 255), (52, 34, 48, 255), "square", True)
    K.jewel_neck(p("item_abbotrosary"), (120, 96, 66, 255), "bones", (90, 200, 180, 255)); K.jewel_neck(p("item_eyeofazhar"), (236, 180, 70, 255), "round", (255, 84, 30, 255))
    K.jewel_ring(p("item_barrowseal"), (120, 128, 140, 255), (120, 190, 255, 255), "square", True); K.jewel_ring(p("item_embergripring"), (74, 66, 72, 255), (255, 110, 30, 255), "round")
    K.jewel_neck(p("item_kragtooth"), (112, 90, 66, 255), "bones", (226, 214, 180, 255)); K.jewel_neck(p("item_heartoftheforge"), (190, 106, 60, 255), "round", (255, 96, 20, 255))
