#!/usr/bin/env python3
"""Icons of the vampire infection (2026-12-28), same plates as make_icons.py: Garlic Tonic, Holy Water, Vial of Blood, and the three
pictures of the buff column (Blood Fever, Nightborn, daylight).
Run: python3 -B make_vampire_icons.py ../../../gfx/icons"""
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "icons"))
import make_icons as K
from make_icons import OUTLINE, S, drop_shadow, finish, glow, poly, rot, shade, spell_base, spell_frame
from PIL import Image, ImageChops, ImageDraw, ImageFilter


def masked(img, mask, paint):
    """paint (RGBA) into img where mask (L) allows it"""
    lay = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    lay.paste(paint, (0, 0), ImageChops.multiply(mask, paint.split()[3]))
    return Image.alpha_composite(img, lay)


def grad(top, bottom, y0, y1):
    im = Image.new("RGBA", (S, S))
    d = ImageDraw.Draw(im)
    for y in range(S):
        t = min(1, max(0, (y - y0) / (y1 - y0)))
        d.line([(0, y), (S, y)], fill=tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3)) + (255,))
    return im


def garlic_tonic(path):
    """a stubby brown bottle with a paper label, and what is in it lying in front"""
    img = K.new()
    d = ImageDraw.Draw(img)
    poly(d, [(98, 14), (136, 14), (134, 46), (100, 46)], (176, 128, 76, 255), width=7)     # cork
    d.line([(108, 22), (107, 40)], fill=(214, 170, 112, 255), width=5)
    body = [(94, 44), (140, 44), (142, 76), (178, 100), (184, 116), (184, 214), (172, 228), (62, 228), (50, 214), (50, 116), (56, 100), (92, 76)]
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).polygon(body, fill=255)
    img = masked(img, m, grad((154, 100, 40), (74, 40, 14), 40, 230))
    d = ImageDraw.Draw(img)
    d.polygon([(58, 118), (176, 118), (176, 222), (58, 222)], fill=(150, 150, 52, 90))      # cloudy green yellow
    d.line([(66, 116), (66, 206)], fill=(255, 226, 160, 200), width=9)                       # shine
    d.line([(100, 52), (100, 78)], fill=(255, 226, 160, 170), width=6)
    poly(d, [(80, 126), (172, 122), (174, 184), (82, 188)], (226, 212, 172, 255), width=5)  # label
    for y in (140, 154, 168):
        d.line([(96, y), (160, y - 3)], fill=(126, 104, 72, 255), width=5)
    d.line(body + [body[0]], fill=OUTLINE, width=9, joint="curve")
    # the bulb
    cx, cy = 176, 188
    bulb = [(cx + 1.0 * x, cy + y) for x, y in ((0, -58), (8, -40), (22, -26), (44, -8), (52, 16), (44, 38), (22, 48), (0, 50), (-22, 48), (-44, 38), (-52, 16), (-44, -8), (-22, -26), (-8, -40))]
    poly(d, bulb, (240, 234, 222, 255), width=9)
    for k, c in ((-30, (206, 190, 200, 255)), (-12, (222, 210, 214, 255)), (12, (222, 210, 214, 255)), (30, (190, 168, 186, 255))):
        d.line([(cx, cy - 40), (cx + k * .9, cy - 14), (cx + k * 1.15, cy + 14), (cx + k * .7, cy + 42)], fill=c, width=6, joint="curve")
    d.line([(cx - 38, cy + 2), (cx - 34, cy + 24)], fill=(255, 255, 255, 255), width=8)
    d.line([(cx, cy - 58), (cx + 10, cy - 78)], fill=OUTLINE, width=16)
    d.line([(cx, cy - 56), (cx + 9, cy - 76)], fill=(196, 176, 128, 255), width=7)
    for x in (-14, -4, 8, 16):
        d.line([(cx + x * .6, cy + 48), (cx + x, cy + 58)], fill=(150, 122, 82, 255), width=4)
    finish(drop_shadow(img), path)


def holy_water(path):
    """a slim cut flask with a silver stopper; the light comes from inside"""
    img = glow(K.new(), (170, 220, 255, 255), (128, 150), 112, 0.75)
    d = ImageDraw.Draw(img)
    for i in range(8):                                                                       # rays
        a = math.radians(i * 45 + 22)
        d.polygon([(128 + 40 * math.cos(a - .1), 150 + 40 * math.sin(a - .1)), (128 + 118 * math.cos(a), 150 + 104 * math.sin(a)), (128 + 40 * math.cos(a + .1), 150 + 40 * math.sin(a + .1))], fill=(226, 244, 255, 70))
    body = [(112, 78), (144, 78), (146, 96), (182, 150), (166, 212), (146, 230), (110, 230), (90, 212), (74, 150), (110, 96)]
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).polygon(body, fill=255)
    img = masked(img, m, grad((206, 232, 246), (190, 214, 230), 78, 230))
    lm = Image.new("L", (S, S), 0)
    ImageDraw.Draw(lm).polygon([(84, 136), (172, 136), (178, 150), (163, 208), (144, 225), (112, 225), (93, 208), (78, 150)], fill=255)
    img = masked(img, lm, grad((150, 214, 255), (40, 104, 206), 134, 226))
    d = ImageDraw.Draw(img)
    d.ellipse([84, 128, 172, 145], fill=(214, 242, 255, 255))
    for a, b in (((110, 96), (92, 150)), ((92, 150), (112, 228)), ((146, 96), (164, 150)), ((164, 150), (146, 228)), ((74, 150), (92, 150)), ((164, 150), (182, 150))):
        d.line([a, b], fill=(236, 250, 255, 130), width=4)
    d.line([(100, 160), (110, 200)], fill=(255, 255, 255, 230), width=9)
    d.line(body + [body[0]], fill=OUTLINE, width=9, joint="curve")
    poly(d, [(104, 64), (152, 64), (156, 84), (100, 84)], (206, 214, 226, 255), width=7)     # silver collar
    d.line([(108, 72), (148, 72)], fill=(255, 255, 255, 255), width=5)
    poly(d, [(120, 8), (136, 8), (136, 24), (152, 24), (152, 40), (136, 40), (136, 64), (120, 64), (120, 40), (104, 40), (104, 24), (120, 24)], (226, 232, 240, 255), width=6)
    d.line([(125, 14), (125, 60)], fill=(255, 255, 255, 255), width=4)
    for x, y, r in ((60, 84, 13), (200, 108, 10), (190, 212, 8)):                            # glints
        d.polygon([(x, y - r), (x + r * .28, y - r * .28), (x + r, y), (x + r * .28, y + r * .28), (x, y + r), (x - r * .28, y + r * .28), (x - r, y), (x - r * .28, y - r * .28)], fill=(255, 255, 255, 255))
    finish(drop_shadow(img), path)


def vial_of_blood(path):
    """a thin tube, corked and waxed, lying across"""
    R = lambda pts: rot(pts, 128, 128, 38)
    img = glow(K.new(), (200, 20, 30, 255), (128, 134), 100, 0.4)
    tube = R([(98, 60), (158, 60), (158, 206)] + [(128 + 30 * math.cos(math.radians(a)), 206 + 30 * math.sin(math.radians(a))) for a in range(0, 181, 15)] + [(98, 206)])
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).polygon(tube, fill=255)
    img = masked(img, m, grad((214, 224, 230), (176, 190, 200), 40, 230))
    lm = Image.new("L", (S, S), 0)
    ImageDraw.Draw(lm).polygon([(0, 112), (S, 104), (S, S), (0, S)], fill=255)               # the liquid stays level
    lm = ImageChops.multiply(m, lm)
    img = masked(img, lm, grad((206, 18, 30), (92, 2, 12), 104, 230))
    d = ImageDraw.Draw(img)
    a = ImageDraw.Draw(img)
    img = masked(img, m, (lambda im: (ImageDraw.Draw(im).ellipse([92, 98, 196, 116], fill=(236, 60, 64, 255)), im)[1])(Image.new("RGBA", (S, S), (0, 0, 0, 0))))
    d = ImageDraw.Draw(img)
    d.line(R([(108, 74), (108, 196)]), fill=(255, 255, 255, 210), width=9)
    d.line(R([(148, 128), (148, 198)]), fill=(255, 130, 130, 110), width=6)
    d.line(tube + [tube[0]], fill=OUTLINE, width=9, joint="curve")
    poly(d, R([(92, 52), (164, 52), (164, 68), (92, 68)]), (202, 212, 220, 255), width=6)    # lip
    poly(d, R([(104, 22), (152, 22), (150, 54), (106, 54)]), (150, 104, 62, 255), width=7)   # cork
    poly(d, R([(98, 14), (158, 14), (160, 32), (150, 40), (142, 32), (132, 46), (122, 32), (110, 38), (98, 30)]), (126, 12, 24, 255), width=6)   # wax
    poly(d, R([(94, 150), (162, 150), (162, 172), (94, 172)]), (96, 60, 36, 255), width=6)   # a leather band
    d.line(R([(100, 156), (156, 156)]), fill=(154, 104, 64, 255), width=5)
    finish(drop_shadow(img), path)


def blood_fever(path):
    """pale skin, two small marks, and the veins that start there"""
    rnd = random.Random(7)
    img = Image.new("RGBA", (S, S), (0, 0, 0, 255))
    px = Image.new("RGBA", (S, S))
    d = ImageDraw.Draw(px)
    for r in range(190, 0, -3):
        t = r / 190
        d.ellipse([128 - r, 122 - r, 128 + r, 122 + r], fill=(int(218 * (1 - t) + 92 * t), int(188 * (1 - t) + 40 * t), int(178 * (1 - t) + 48 * t), 255))
    img = Image.alpha_composite(img, px)
    veins = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    v = ImageDraw.Draw(veins)
    for cx in (92, 164):
        for k in range(8):
            a = math.radians(k * 45 + rnd.uniform(-14, 14)); x, y = cx, 118; w = 9
            for step in range(9):
                a += rnd.uniform(-.42, .42); nx, ny = x + 13 * math.cos(a), y + 13 * math.sin(a)
                v.line([(x, y), (nx, ny)], fill=(134, 18, 40, 215), width=max(2, int(w)))
                if step in (3, 5):
                    b = a + rnd.choice((-.8, .8))
                    v.line([(nx, ny), (nx + 26 * math.cos(b), ny + 26 * math.sin(b))], fill=(134, 18, 40, 180), width=max(2, int(w * .6)))
                x, y, w = nx, ny, w * .82
    img = Image.alpha_composite(img, veins.filter(ImageFilter.GaussianBlur(1.2)))
    img = glow(img, (190, 10, 30, 255), (92, 118), 44, 0.75)
    img = glow(img, (190, 10, 30, 255), (164, 118), 44, 0.75)
    d = ImageDraw.Draw(img)
    for cx in (92, 164):
        d.ellipse([cx - 17, 100, cx + 17, 136], fill=(70, 2, 12, 255), outline=(236, 150, 140, 255), width=5)
        d.ellipse([cx - 8, 108, cx + 1, 118], fill=(255, 120, 110, 255))
    poly(d, [(164, 134), (174, 166), (164, 184), (154, 166)], (170, 8, 24, 255), outline=(60, 0, 10, 255), width=4)   # one drop
    finish(spell_frame(img, (214, 60, 70, 255)), path)


def nightborn(path):
    """a red moon, and somebody in front of it who looks back"""
    img = glow(spell_base((26, 14, 48), (8, 4, 18), None), (230, 40, 50, 255), (128, 104), 128, 0.75)
    d = ImageDraw.Draw(img)
    d.ellipse([54, 30, 202, 178], fill=(206, 34, 44, 255))
    d.ellipse([66, 40, 180, 154], fill=(236, 78, 70, 255))
    for x, y, r in ((96, 70, 12), (150, 62, 8), (142, 118, 14), (86, 120, 8)):
        d.ellipse([x - r, y - r, x + r, y + r], fill=(206, 48, 52, 255))
    dark = (12, 6, 20, 255)
    # a cloak with a high collar, a pale face, hair in a point over the forehead
    poly(d, [(0, 256), (20, 218), (66, 194), (58, 104), (98, 170), (158, 170), (198, 104), (190, 194), (236, 218), (256, 256)], dark, outline=(120, 20, 40, 255), width=5)
    poly(d, [(90, 92), (96, 146), (112, 178), (128, 190), (144, 178), (160, 146), (166, 92), (128, 70)], (196, 188, 204, 255), outline=(20, 8, 24, 255), width=7)
    d.polygon([(144, 178), (160, 146), (164, 96), (150, 100), (146, 150), (128, 188)], fill=(140, 128, 156, 255))
    d.polygon([(84, 112), (82, 70), (104, 50), (128, 44), (152, 50), (174, 70), (172, 112), (158, 88), (128, 108), (98, 88)], fill=(24, 12, 30, 255))
    for s in (-1, 1):
        d.polygon([(128 + s * 6, 130), (128 + s * 31, 112), (128 + s * 29, 128), (128 + s * 12, 136)], fill=(60, 8, 24, 255))
        d.ellipse([128 + s * 19 - 6, 118, 128 + s * 19 + 6, 131], fill=(255, 40, 24, 255))
        d.ellipse([128 + s * 19 - 2, 121, 128 + s * 19 + 3, 126], fill=(255, 214, 150, 255))
    d.polygon([(110, 154), (146, 154), (140, 162), (116, 162)], fill=(84, 10, 26, 255))
    for x in (112, 136):                                                                      # teeth
        d.polygon([(x, 155), (x + 8, 155), (x + 4, 172)], fill=(255, 252, 244, 255))
    finish(spell_frame(img, (190, 40, 60, 255)), path)


def sunscorch(path):
    """the sun at noon, too big and too near"""
    img = glow(spell_base((255, 190, 84), (176, 62, 14), None), (255, 246, 200, 255), (128, 112), 150, 1.0)
    d = ImageDraw.Draw(img)
    for i in range(16):
        a = math.radians(i * 22.5 + 6); L = 142 if i % 2 else 108
        d.polygon([(128 + 46 * math.cos(a - .15), 112 + 46 * math.sin(a - .15)), (128 + L * math.cos(a), 112 + L * math.sin(a)), (128 + 46 * math.cos(a + .15), 112 + 46 * math.sin(a + .15))], fill=(255, 232, 140, 235))
    d.ellipse([72, 56, 184, 168], fill=(255, 212, 90, 255), outline=(214, 100, 20, 255), width=6)
    d.ellipse([84, 66, 164, 146], fill=(255, 248, 206, 255))
    # smoke from below
    sm = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    s = ImageDraw.Draw(sm)
    for x, y, r in ((62, 226, 38), (104, 238, 40), (150, 232, 42), (198, 226, 38), (84, 196, 24), (170, 194, 22), (128, 206, 22), (196, 176, 13), (68, 172, 12)):
        s.ellipse([x - r, y - r, x + r, y + r], fill=(50, 36, 38, 235))
    img = Image.alpha_composite(img, sm.filter(ImageFilter.GaussianBlur(5)))
    d = ImageDraw.Draw(img)
    for x, y, r in ((88, 206, 5), (150, 214, 6), (118, 188, 4), (186, 200, 5), (64, 214, 4)):
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 150, 50, 255))
    finish(spell_frame(img, (250, 170, 60, 255)), path)


if __name__ == "__main__":
    out = sys.argv[1]
    p = lambda n: os.path.join(out, n + ".png")
    garlic_tonic(p("item_garlictonic"))
    holy_water(p("item_holywater"))
    vial_of_blood(p("item_vialofblood"))
    blood_fever(p("spell_bloodfever"))
    nightborn(p("spell_nightborn"))
    sunscorch(p("spell_sunscorch"))
