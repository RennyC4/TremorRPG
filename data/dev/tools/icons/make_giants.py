#!/usr/bin/env python3
"""Icons of what the three giants leave behind (2026-12-27); the cape's comes from tools/cloth/make_capes.py. Run: python3 make_giants.py ../../../gfx/icons"""
import math, os, sys
import make_icons as K
from make_icons import OUTLINE, poly, finish, glow, shade
from make_trades import maul
from make_titan import recolor
from PIL import Image, ImageDraw


def knuckle(path):
    """a finger bone of his with a hole worn through, a band of bronze and a tuft of moss"""
    img = K.new(); d = ImageDraw.Draw(img); b = (212, 198, 160, 255); cx, cy = 128, 134
    for r, c in ((92, OUTLINE), (84, b)): d.ellipse([cx - r, cy - r * .92, cx + r, cy + r * .92], fill=c)
    for a, r in ((-150, 34), (-30, 34), (35, 30), (145, 30)):
        x, y = cx + 74 * math.cos(math.radians(a)), cy + 66 * math.sin(math.radians(a)); d.ellipse([x - r - 7, y - r - 7, x + r + 7, y + r + 7], fill=OUTLINE)
    for a, r in ((-150, 34), (-30, 34), (35, 30), (145, 30)):
        x, y = cx + 74 * math.cos(math.radians(a)), cy + 66 * math.sin(math.radians(a)); d.ellipse([x - r, y - r, x + r, y + r], fill=shade(b, 1.05)); d.ellipse([x - r * .6, y - r * .7, x + r * .1, y - r * .1], fill=shade(b, 1.22))
    d.ellipse([cx - 78, cy - 70, cx + 78, cy + 70], fill=b); d.ellipse([cx - 46, cy - 42, cx + 46, cy + 42], fill=OUTLINE); d.ellipse([cx - 38, cy - 34, cx + 38, cy + 34], fill=(0, 0, 0, 0))
    d.arc([cx - 60, cy - 55, cx + 60, cy + 55], 0, 360, fill=(170, 112, 52, 255), width=11); d.arc([cx - 60, cy - 55, cx + 60, cy + 55], 190, 290, fill=(236, 184, 104, 255), width=7)
    for x, y, h in ((92, 60, 30), (108, 52, 38), (124, 54, 32), (140, 58, 26)): poly(d, [(x - 8, y + 8), (x, y - h), (x + 9, y + 8)], (112, 146, 58, 255), width=4)
    d.line([(168, 92), (182, 116), (174, 140)], fill=shade(b, .62), width=5); finish(K.drop_shadow(img), path)


def fang(path):
    """a curved tooth of a blade with the fire still in it"""
    img = K.new(); d = ImageDraw.Draw(img); n = 24; A = []; B = []; M = []
    for i in range(n + 1):
        u = i / n; x, y = 78 + 138 * u + 14 * math.sin(u * math.pi), 176 - 142 * u + 26 * math.sin(u * math.pi) * .9; w = 26 * (1 - u ** 2.4) ** .8; tx, ty = 138 + 14 * math.pi * math.cos(u * math.pi), -142 + 23 * math.pi * math.cos(u * math.pi); l = math.hypot(tx, ty); nx, ny = -ty / l, tx / l; A.append((x + nx * w, y + ny * w)); B.append((x - nx * w, y - ny * w)); M.append((x + nx * w * .1, y + ny * w * .1))
    img = glow(img, (255, 120, 30, 255), (150, 110), 90, .35); d = ImageDraw.Draw(img)
    poly(d, A + B[::-1], (222, 204, 166, 255), width=8); d.polygon(M + B[::-1], fill=(184, 158, 116, 255)); d.line(M[2:18], fill=(255, 128, 34, 255), width=8, joint="curve"); d.line(M[4:14], fill=(255, 216, 120, 255), width=3, joint="curve")
    for s in (-1, 1): poly(d, [(78, 178), (78 + s * 30 - 6, 178 + s * 26 - 18), (78 + s * 46, 178 + s * 46), (78 + s * 14, 178 + s * 34)], (96, 48, 38, 255), width=5)
    K.outlined_line(d, [(74, 182), (40, 216)], (112, 34, 28, 255), 17, 6); [d.line([(66 - 11 * k + 6, 190 + 11 * k + 8), (66 - 11 * k - 6, 190 + 11 * k - 8)], fill=(214, 190, 150, 255), width=3) for k in range(3)]
    d.ellipse([64, 164, 94, 194], fill=(255, 128, 34, 255), outline=OUTLINE, width=6); d.ellipse([28, 206, 52, 230], fill=(112, 34, 28, 255), outline=OUTLINE, width=5); finish(K.drop_shadow(img), path)
def tree(path):
    """the top of his tree, roots and all"""
    img = K.new(); d = ImageDraw.Draw(img); b = (124, 88, 54, 255); K.outlined_line(d, [(44, 218), (150, 112)], b, 22, 7)
    for a, l in ((-168, 62), (-140, 74), (-108, 78), (-75, 82), (-45, 84), (-15, 82), (18, 78), (50, 74), (78, 60)):
        x, y = 168, 92; r = math.radians(a); ex, ey = x + l * math.cos(r), y + l * math.sin(r); q = (-math.sin(r) * 13, math.cos(r) * 13); poly(d, [(x + q[0], y + q[1]), (x + l * .6 * math.cos(r + .1) + q[0] * .5, y + l * .6 * math.sin(r + .1) + q[1] * .5), (ex, ey), (x + l * .6 * math.cos(r) - q[0] * .5, y + l * .6 * math.sin(r) - q[1] * .5), (x - q[0], y - q[1])], shade(b, .8 + .05 * (a % 7)), width=5)
    poly(d, [(126, 108), (152, 62), (196, 56), (206, 98), (170, 140), (142, 138)], b, width=6)
    for x, y, r in ((170, 84, 17), (190, 104, 14), (156, 106, 13)): d.ellipse([x - r, y - r, x + r, y + r], fill=(150, 148, 142, 255), outline=OUTLINE, width=5); d.ellipse([x - r * .6, y - r * .7, x, y - r * .1], fill=(196, 194, 186, 255))
    for t in (.62, .86): x, y = 44 + 106 * t, 218 - 106 * t; d.line([(x - 15, y - 15), (x + 15, y + 15)], fill=OUTLINE, width=17); d.line([(x - 13, y - 13), (x + 13, y + 13)], fill=(112, 110, 114, 255), width=9)
    for t in (.12, .20, .28, .36): x, y = 44 + 106 * t, 218 - 106 * t; d.line([(x - 9, y - 9), (x + 9, y + 9)], fill=(206, 176, 120, 255), width=4)
    for x, y in ((134, 122), (150, 72), (198, 80)): d.ellipse([x - 10, y - 7, x + 10, y + 7], fill=(112, 146, 58, 255), outline=OUTLINE, width=3)
    finish(K.drop_shadow(img), path)


if __name__ == "__main__":
    p = lambda n: os.path.join(sys.argv[1], n + ".png")
    knuckle(p("item_knuckleofgrumhold")); K.jewel_neck(p("item_starofysmere"), (120, 150, 210, 255), "star", (150, 226, 255, 255))
    fang(p('item_cinderfangsword')); tree(p('item_hillbreakermaul'))
    # the sunstone bow in night blue, inside the usual frame
    recolor(p('item_sunstonebow'), p('item_starfallbow'), [(0, (8, 10, 34)), (.3, (30, 42, 110)), (.6, (70, 104, 196)), (.8, (150, 206, 250)), (1, (236, 250, 255))])
    b = Image.open(p('item_starfallbow')).convert('RGBA'); f = Image.open(p('item_starofysmere')).convert('RGBA').resize(b.size); w, h = b.size; q = int(w * .115); inner = b.crop((q, q, w - q, h - q)); f.paste(inner, (q, q)); f.save(p('item_starfallbow'))
