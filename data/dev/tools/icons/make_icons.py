#!/usr/bin/env python3
"""Tremor RPG: 2D inventory / spell icons (64x64 RGBA PNG), uniform plate style.

Every icon (item and spell) sits on the same dark navy hatched plate with a steel
outer border and gold inner border, rounded corners, transparent outside the plate.
Item glyphs are drawn centred on the plate; spell paintings are inset inside the
plate frame. Drawn at 4x and scaled down for smooth edges.
Run: python3 make_icons.py <outdir>
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFilter

S = 256          # working size
OUT = 64         # output size
OUTLINE = (16, 12, 10, 255)


def new():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))



# ---------------------------------------------------------------- uniform plate
# Geometry/colours sampled from the established in-game icons (e.g. item_brokensword):
# rounded plate inset ~2px at 64px, steel outer border, dark groove, gold inner
# border, navy interior with diagonal hatching. Drawn at 256 working size.

def _plate_base():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # interior: navy vertical gradient + diagonal hatch, masked to rounded rect
    inner = Image.new("RGBA", (S, S), (0, 0, 0, 255))
    idr = ImageDraw.Draw(inner)
    top, bot = (34, 46, 66), (15, 21, 33)
    for y in range(S):
        t = y / (S - 1)
        idr.line([(0, y), (S, y)], fill=tuple(int(top[i] * (1 - t) + bot[i] * t) for i in range(3)) + (255,))
    for k in range(-S, S * 2, 30):
        idr.line([(k, 0), (k + S, S)], fill=(86, 108, 138, 46), width=6)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([8, 8, S - 9, S - 9], 34, fill=255)
    img.paste(inner, (0, 0), mask)
    d = ImageDraw.Draw(img)
    # borders: steel outer, dark groove, gold inner, dark pinline
    d.rounded_rectangle([8, 8, S - 9, S - 9], 34, outline=(140, 158, 178, 255), width=7)
    d.rounded_rectangle([15, 15, S - 16, S - 16], 28, outline=(18, 22, 28, 255), width=6)
    d.rounded_rectangle([21, 21, S - 22, S - 22], 24, outline=(158, 126, 78, 255), width=6)
    d.rounded_rectangle([27, 27, S - 28, S - 28], 20, outline=(10, 13, 18, 255), width=4)
    # top sheen
    sheen = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sheen).rounded_rectangle([16, 14, S - 17, 90], 28, fill=(190, 210, 235, 26))
    img = Image.alpha_composite(img, sheen)
    return img


def _plate_frame_only():
    """Plate borders with transparent interior (for spell paintings inset beneath)."""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([8, 8, S - 9, S - 9], 34, outline=(140, 158, 178, 255), width=7)
    d.rounded_rectangle([15, 15, S - 16, S - 16], 28, outline=(18, 22, 28, 255), width=6)
    d.rounded_rectangle([21, 21, S - 22, S - 22], 24, outline=(158, 126, 78, 255), width=6)
    d.rounded_rectangle([27, 27, S - 28, S - 28], 20, outline=(10, 13, 18, 255), width=4)
    return img


def finish(img, path):
    """Composite the drawn glyph/painting onto the uniform plate, then save 64x64."""
    name = os.path.basename(path)
    if name.startswith("spell_"):
        # inset the full-square painting inside the plate frame
        inset = 30
        painting = img.resize((S - inset * 2, S - inset * 2), Image.LANCZOS)
        mask = Image.new("L", painting.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, painting.size[0] - 1, painting.size[1] - 1], 18, fill=255)
        base = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        base.paste(painting, (inset, inset), mask)
        base = Image.alpha_composite(base, _plate_frame_only())
    else:
        base = _plate_base()
        glyph = img.resize((int(S * 0.86), int(S * 0.86)), Image.LANCZOS)
        off = (S - glyph.size[0]) // 2
        base.alpha_composite(glyph, (off, off))
    base.resize((OUT, OUT), Image.LANCZOS).save(path)



def shade(c, f):
    return tuple(max(0, min(255, int(v * f))) for v in c[:3]) + ((c[3],) if len(c) == 4 else (255,))


def poly(d, pts, fill, outline=OUTLINE, width=8):
    d.polygon(pts, fill=fill)
    if outline:
        d.line(list(pts) + [pts[0]], fill=outline, width=width, joint="curve")


def thick_line(d, pts, colour, width):
    d.line(pts, fill=colour, width=width, joint="curve")
    r = width / 2
    for x, y in (pts[0], pts[-1]):
        d.ellipse([x - r, y - r, x + r, y + r], fill=colour)


def outlined_line(d, pts, colour, width, ow=8):
    thick_line(d, pts, OUTLINE, width + ow * 2)
    thick_line(d, pts, colour, width)


def rot(pts, cx, cy, deg):
    a = math.radians(deg)
    ca, sa = math.cos(a), math.sin(a)
    return [(cx + (x - cx) * ca - (y - cy) * sa, cy + (x - cx) * sa + (y - cy) * ca) for x, y in pts]


def glow(img, colour, centre, radius, strength=1.0):
    g = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(g)
    cx, cy = centre
    for i in range(12, 0, -1):
        r = radius * i / 12
        a = int(255 * strength * (1 - i / 13) ** 1.6)
        gd.ellipse([cx - r, cy - r, cx + r, cy + r], fill=colour[:3] + (a,))
    g = g.filter(ImageFilter.GaussianBlur(radius / 6))
    return Image.alpha_composite(img, g)


def drop_shadow(img):
    """Soft dark halo behind the drawing so it reads on any slot colour."""
    a = img.split()[3]
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sh.putalpha(a.filter(ImageFilter.GaussianBlur(6)).point(lambda v: int(v * 0.55)))
    base = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    base.paste(sh, (4, 6), sh)
    return Image.alpha_composite(base, img)


# ---------------------------------------------------------------- items

def potion(liquid, path):
    img = new()
    d = ImageDraw.Draw(img)
    # cork and neck
    poly(d, [(108, 30), (148, 30), (146, 62), (110, 62)], (150, 105, 60, 255))
    poly(d, [(104, 60), (152, 60), (152, 96), (104, 96)], (190, 215, 225, 200))
    # round flask
    d.ellipse([46, 78, 210, 238], fill=OUTLINE)
    d.ellipse([56, 88, 200, 228], fill=(190, 215, 225, 170))
    # liquid (lower part of the flask)
    m = Image.new("L", (S, S), 0)
    md = ImageDraw.Draw(m)
    md.ellipse([60, 92, 196, 224], fill=255)
    md.rectangle([0, 0, S, 130], fill=0)
    liq = Image.new("RGBA", (S, S), liquid)
    img.paste(liq, (0, 0), m)
    d = ImageDraw.Draw(img)
    # liquid surface and darker bottom
    d.ellipse([66, 122, 190, 140], fill=shade(liquid, 1.35))
    d.chord([60, 92, 196, 224], 20, 160, fill=shade(liquid, 0.7))
    # glass shine
    d.arc([74, 104, 170, 200], 190, 250, fill=(255, 255, 255, 220), width=10)
    d.ellipse([150, 150, 166, 166], fill=(255, 255, 255, 160))
    # neck ring
    d.rectangle([100, 92, 156, 104], fill=(120, 90, 60, 255), outline=OUTLINE, width=4)
    img = glow(img, liquid, (128, 160), 90, 0.35)
    finish(drop_shadow(img), path)


def old_boot(path):
    img = new()
    d = ImageDraw.Draw(img)
    leather = (120, 78, 44, 255)
    pts = [(92, 34), (160, 34), (162, 150), (222, 176), (226, 214), (60, 214), (58, 186), (88, 160)]
    poly(d, pts, leather)
    # sole
    poly(d, [(56, 206), (228, 206), (226, 228), (58, 228)], (60, 40, 26, 255))
    # cuff
    poly(d, [(86, 30), (166, 30), (164, 58), (88, 58)], shade(leather, 0.8))
    # laces
    for y in (80, 104, 128):
        d.line([(100, y), (152, y + 8)], fill=(210, 190, 150, 255), width=6)
        d.line([(100, y + 8), (152, y)], fill=(210, 190, 150, 255), width=6)
    # hole and patch
    d.ellipse([186, 182, 204, 196], fill=(30, 20, 14, 255))
    poly(d, [(70, 168), (100, 164), (104, 192), (72, 196)], (150, 120, 70, 255), width=4)
    d.line([(76, 172), (98, 190)], fill=OUTLINE, width=3)
    # wear highlight
    d.arc([96, 120, 230, 230], 250, 300, fill=shade(leather, 1.4), width=6)
    finish(drop_shadow(img), path)


def small_fish(path):
    img = new()
    d = ImageDraw.Draw(img)
    body = (120, 160, 190, 255)
    # tail
    poly(d, [(58, 128), (18, 84), (30, 128), (18, 172)], shade(body, 0.85))
    # body
    d.ellipse([44, 78, 232, 178], fill=OUTLINE)
    d.ellipse([52, 86, 224, 170], fill=body)
    d.chord([52, 86, 224, 170], 0, 180, fill=(225, 230, 220, 255))
    d.ellipse([52, 86, 224, 170], outline=OUTLINE, width=6)
    # dorsal fin
    poly(d, [(100, 90), (130, 56), (170, 70), (176, 92)], shade(body, 0.75), width=6)
    # gill + eye
    d.arc([150, 96, 196, 160], 120, 240, fill=OUTLINE, width=5)
    d.ellipse([186, 106, 204, 124], fill=(250, 250, 250, 255), outline=OUTLINE, width=4)
    d.ellipse([193, 112, 201, 120], fill=OUTLINE)
    # scales
    for x in range(80, 150, 20):
        for y in (108, 128):
            d.arc([x, y, x + 20, y + 20], 270, 90, fill=shade(body, 0.75), width=3)
    d.arc([70, 94, 200, 130], 200, 330, fill=(255, 255, 255, 180), width=5)
    finish(drop_shadow(img), path)


def grilled_fish(path):
    """A golden, fire-grilled fish with char marks and a fresh herb garnish."""
    img = new()
    d = ImageDraw.Draw(img)
    # Tail and body
    poly(d, [(64, 130), (24, 92), (34, 130), (24, 168)], (178, 105, 43, 255))
    d.ellipse([48, 78, 226, 182], fill=OUTLINE)
    d.ellipse([56, 86, 218, 174], fill=(220, 151, 61, 255))
    d.chord([56, 86, 218, 174], 0, 180, fill=(245, 194, 103, 255))
    d.ellipse([56, 86, 218, 174], outline=OUTLINE, width=6)
    # Crisp scoring and fins
    for x in (102, 132, 162):
        d.line([(x - 10, 98), (x + 8, 158)], fill=(115, 58, 27, 255), width=8)
        d.line([(x - 5, 101), (x + 10, 150)], fill=(255, 216, 132, 255), width=3)
    poly(d, [(106, 91), (132, 57), (167, 75), (174, 93)], (191, 112, 45, 255), width=6)
    d.arc([160, 96, 198, 158], 115, 245, fill=OUTLINE, width=5)
    d.ellipse([190, 108, 207, 125], fill=(255, 250, 226, 255), outline=OUTLINE, width=4)
    d.ellipse([197, 114, 204, 121], fill=OUTLINE)
    # Garnish leaves
    poly(d, [(84, 74), (60, 50), (91, 60)], (87, 143, 60, 255), width=4)
    poly(d, [(82, 72), (104, 45), (99, 77)], (119, 171, 67, 255), width=4)
    finish(drop_shadow(img), path)


def fish_stew(path):
    """A bowl of fish stew with visible fish, roots, and steam."""
    img = new()
    d = ImageDraw.Draw(img)
    # Steam
    for x in (86, 128, 170):
        d.arc([x - 18, 28, x + 18, 88], 190, 350, fill=(226, 232, 224, 230), width=8)
    # Bowl
    d.ellipse([36, 78, 220, 154], fill=(108, 54, 34, 255), outline=OUTLINE, width=8)
    d.pieslice([42, 98, 214, 226], 0, 180, fill=(165, 87, 47, 255), outline=OUTLINE, width=8)
    d.line([(48, 151), (207, 151)], fill=(223, 177, 105, 255), width=9)
    d.arc([58, 164, 198, 211], 10, 170, fill=(213, 147, 83, 255), width=5)
    # Broth and ingredients
    d.ellipse([46, 83, 210, 150], fill=(133, 65, 34, 255), outline=OUTLINE, width=5)
    d.ellipse([68, 97, 112, 132], fill=(223, 176, 91, 255), outline=(65, 34, 21, 255), width=4)
    d.ellipse([132, 91, 174, 126], fill=(226, 189, 102, 255), outline=(65, 34, 21, 255), width=4)
    d.ellipse([112, 116, 147, 145], fill=(92, 142, 58, 255), outline=(42, 76, 35, 255), width=4)
    d.ellipse([76, 123, 98, 145], fill=(213, 97, 44, 255), outline=(80, 39, 22, 255), width=3)
    d.ellipse([167, 119, 188, 140], fill=(213, 97, 44, 255), outline=(80, 39, 22, 255), width=3)
    finish(drop_shadow(img), path)


def recipe_card(path, kind):
    """Readable parchment recipe card; kind selects fish or stew decoration."""
    img = new()
    d = ImageDraw.Draw(img)
    card = [(62, 24), (192, 34), (207, 224), (76, 232)]
    poly(d, card, (226, 205, 151, 255), width=10)
    d.line([(79, 54), (176, 62)], fill=(154, 116, 65, 255), width=5)
    d.line([(82, 194), (188, 201)], fill=(154, 116, 65, 255), width=4)
    d.line([(82, 211), (165, 216)], fill=(154, 116, 65, 255), width=4)
    if kind == "fish":
        d.ellipse([88, 94, 176, 148], fill=(195, 137, 54, 255), outline=OUTLINE, width=5)
        poly(d, [(97, 121), (75, 103), (80, 122), (75, 140)], (157, 90, 39, 255), width=5)
        d.ellipse([154, 109, 164, 119], fill=OUTLINE)
        for x in (112, 132, 150):
            d.line([(x, 101), (x + 8, 140)], fill=(112, 63, 33, 255), width=5)
    else:
        d.ellipse([82, 91, 182, 132], fill=(119, 62, 38, 255), outline=OUTLINE, width=5)
        d.pieslice([89, 103, 175, 169], 0, 180, fill=(170, 92, 49, 255), outline=OUTLINE, width=5)
        d.line([(95, 129), (168, 129)], fill=(230, 184, 108, 255), width=5)
        d.ellipse([107, 108, 126, 124], fill=(222, 173, 80, 255))
        d.ellipse([141, 107, 158, 123], fill=(96, 145, 64, 255))
    finish(drop_shadow(img), path)


def tunic(cloth, path, padded=False):
    img = new()
    d = ImageDraw.Draw(img)
    pts = [(92, 34), (164, 34), (222, 70), (204, 118), (182, 108), (182, 226),
           (74, 226), (74, 108), (52, 118), (34, 70)]
    poly(d, pts, cloth)
    # neck
    d.chord([100, 18, 156, 62], 0, 180, fill=OUTLINE)
    d.chord([106, 22, 150, 56], 0, 180, fill=shade(cloth, 0.55))
    if padded:
        # quilting
        m = Image.new("L", (S, S), 0)
        ImageDraw.Draw(m).polygon(pts, fill=255)
        q = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        qd = ImageDraw.Draw(q)
        for k in range(-200, 260, 26):
            qd.line([(k, 0), (k + 256, 256)], fill=shade(cloth, 0.6), width=4)
            qd.line([(k + 256, 0), (k, 256)], fill=shade(cloth, 0.6), width=4)
        img.paste(q, (0, 0), Image.composite(q.split()[3], Image.new("L", (S, S), 0), m))
        d = ImageDraw.Draw(img)
        # belt with buckle
        d.rectangle([74, 168, 182, 186], fill=(70, 46, 30, 255), outline=OUTLINE, width=4)
        d.rectangle([118, 164, 138, 190], fill=(200, 170, 90, 255), outline=OUTLINE, width=4)
        poly(d, pts, None)
    else:
        # lacing and hem
        d.line([(128, 60), (128, 112)], fill=shade(cloth, 0.6), width=4)
        for y in (70, 86, 102):
            d.line([(118, y), (138, y + 6)], fill=(110, 80, 50, 255), width=4)
        d.line([(76, 210), (180, 210)], fill=shade(cloth, 0.7), width=5)
        d.rectangle([74, 150, 182, 162], fill=shade(cloth, 0.75))
        poly(d, pts, None)
    d.line([(70, 112), (70, 220)], fill=shade(cloth, 1.25), width=5)
    finish(drop_shadow(img), path)


def blade_weapon(path, length, width, steel, guard_col, grip_col, broken=False, rust=False, curve=0):
    img = new()
    d = ImageDraw.Draw(img)
    cx = 128
    tip = 128 - length // 2 - 20
    base = tip + length
    half = width / 2
    blade = [(cx, tip), (cx + half, tip + half * 2.2), (cx + half, base), (cx - half, base), (cx - half, tip + half * 2.2)]
    if broken:
        blade = [(cx - half, tip + 58), (cx - 6, tip + 40), (cx + 2, tip + 66), (cx + 8, tip + 46), (cx + half, tip + 72), (cx + half, base), (cx - half, base)]
    blade = rot(blade, 128, 128, 45)
    poly(d, blade, steel)
    # fuller / edge highlight
    hl = rot([(cx - 2, tip + (80 if broken else 30)), (cx - 2, base - 8)], 128, 128, 45)
    d.line(hl, fill=shade(steel, 1.3), width=5)
    if rust:
        random.seed(3)
        for _ in range(16):
            t = random.uniform(0.15, 0.95)
            x = blade[0][0] + (blade[3][0] - blade[0][0]) * t + random.uniform(-8, 8)
            y = blade[0][1] + (blade[3][1] - blade[0][1]) * t + random.uniform(-8, 8)
            r = random.uniform(3, 7)
            d.ellipse([x - r, y - r, x + r, y + r], fill=(140, 70, 30, 230))
    # guard
    g = rot([(cx - 34, base), (cx + 34, base), (cx + 34, base + 14), (cx - 34, base + 14)], 128, 128, 45)
    poly(d, g, guard_col, width=6)
    # grip + pommel
    gr = rot([(cx - 8, base + 14), (cx + 8, base + 14), (cx + 8, base + 58), (cx - 8, base + 58)], 128, 128, 45)
    poly(d, gr, grip_col, width=6)
    pc = rot([(cx, base + 66)], 128, 128, 45)[0]
    d.ellipse([pc[0] - 12, pc[1] - 12, pc[0] + 12, pc[1] + 12], fill=guard_col, outline=OUTLINE, width=5)
    finish(drop_shadow(img), path)


def club(path):
    img = new()
    d = ImageDraw.Draw(img)
    wood = (140, 96, 56, 255)
    pts = [(92, 24), (150, 20), (168, 60), (160, 140), (142, 232), (118, 232), (104, 140), (84, 60)]
    pts = rot(pts, 128, 128, 30)
    poly(d, pts, wood)
    # knots and grain
    for (x, y, r) in ((122, 60, 9), (148, 90, 7), (118, 112, 6)):
        p = rot([(x, y)], 128, 128, 30)[0]
        d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=shade(wood, 0.6), outline=OUTLINE, width=3)
    g = rot([(112, 40), (112, 200)], 128, 128, 30)
    d.line(g, fill=shade(wood, 1.25), width=4)
    wrap = rot([(110, 190), (146, 190), (144, 220), (116, 220)], 128, 128, 30)
    poly(d, wrap, (90, 60, 40, 255), width=5)
    finish(drop_shadow(img), path)


def tool(path, head):
    img = new()
    d = ImageDraw.Draw(img)
    wood = (150, 105, 62, 255)
    handle = rot([(120, 40), (136, 40), (136, 236), (120, 236)], 128, 128, 35)
    poly(d, handle, wood)
    metal = (165, 170, 178, 255)
    if head == "hatchet":
        h = [(108, 34), (136, 34), (150, 44), (200, 24), (212, 70), (200, 116), (150, 96), (136, 104), (108, 104)]
        h = rot(h, 128, 128, 35)
        poly(d, h, metal)
        e = rot([(200, 30), (210, 70), (200, 110)], 128, 128, 35)
        d.line(e, fill=(235, 240, 245, 255), width=6)
    else:  # pick
        h = [(30, 70), (90, 34), (128, 26), (166, 34), (226, 70), (220, 80), (160, 58), (138, 60), (138, 80), (118, 80), (118, 60), (96, 58), (36, 80)]
        h = rot(h, 128, 128, 35)
        poly(d, h, metal)
        e = rot([(60, 64), (110, 40), (150, 40), (200, 64)], 128, 128, 35)
        d.line(e, fill=(230, 235, 240, 255), width=5)
    finish(drop_shadow(img), path)


def fishing_rod(path):
    img = new()
    d = ImageDraw.Draw(img)
    outlined_line(d, [(54, 220), (214, 34)], (150, 110, 64, 255), 8, 4)
    outlined_line(d, [(54, 220), (96, 172)], (70, 50, 36, 255), 14, 4)
    # reel
    d.ellipse([84, 160, 116, 192], fill=(170, 175, 185, 255), outline=OUTLINE, width=5)
    # line + hook + bobber
    d.line([(214, 34), (222, 150)], fill=(235, 235, 235, 255), width=3)
    d.ellipse([210, 130, 234, 154], fill=(220, 50, 40, 255), outline=OUTLINE, width=4)
    d.chord([210, 130, 234, 154], 0, 180, fill=(245, 245, 245, 255))
    d.ellipse([210, 130, 234, 154], outline=OUTLINE, width=4)
    d.arc([206, 160, 228, 190], 0, 200, fill=(190, 195, 205, 255), width=5)
    d.line([(222, 154), (222, 172)], fill=(190, 195, 205, 255), width=4)
    finish(drop_shadow(img), path)


def bow(path):
    img = new()
    d = ImageDraw.Draw(img)
    wood = (150, 100, 55, 255)
    # limb as a thick arc
    d.arc([20, 30, 196, 226], 280, 80, fill=OUTLINE, width=30)
    d.arc([24, 34, 192, 222], 282, 78, fill=wood, width=18)
    # string
    top = (128 + 0, 38)
    bot = (128 + 0, 218)
    p1 = (108 + 88 * math.cos(math.radians(-78)), 128 + 98 * math.sin(math.radians(-78)))
    p2 = (108 + 88 * math.cos(math.radians(78)), 128 + 98 * math.sin(math.radians(78)))
    d.line([p1, p2], fill=(235, 230, 210, 255), width=4)
    # grip
    d.rectangle([182, 108, 200, 148], fill=(80, 50, 30, 255), outline=OUTLINE, width=4)
    finish(drop_shadow(img), path)


def arrow(path):
    img = new()
    d = ImageDraw.Draw(img)
    outlined_line(d, [(50, 206), (196, 60)], (175, 140, 90, 255), 8, 4)
    head = rot([(128, 18), (150, 64), (128, 56), (106, 64)], 128, 128, 45)
    head = [(x + 40, y - 40) for x, y in head]
    poly(d, head, (140, 140, 150, 255), width=5)
    for k in (0, 18):
        f1 = [(60 + k, 196 - k), (40 + k, 176 - k), (40 + k, 216 - k)]
        f1 = [(60 + k, 196 - k), (34 + k, 190 - k), (46 + k, 170 - k)]
        poly(d, f1, (200, 60, 50, 255), width=4)
        f2 = [(60 + k, 196 - k), (66 + k, 222 - k), (86 + k, 210 - k)]
        poly(d, f2, (230, 230, 220, 255), width=4)
    finish(drop_shadow(img), path)


def buckler(path, rim, face, broken=False):
    img = new()
    d = ImageDraw.Draw(img)
    d.ellipse([30, 30, 226, 226], fill=OUTLINE)
    d.ellipse([38, 38, 218, 218], fill=rim)
    d.ellipse([58, 58, 198, 198], fill=face, outline=OUTLINE, width=5)
    # planks / rivets
    for x in (96, 128, 160):
        d.line([(x, 62), (x, 194)], fill=shade(face, 0.7), width=4)
    for a in range(0, 360, 45):
        x = 128 + 80 * math.cos(math.radians(a))
        y = 128 + 80 * math.sin(math.radians(a))
        d.ellipse([x - 6, y - 6, x + 6, y + 6], fill=(210, 210, 215, 255), outline=OUTLINE, width=2)
    d.ellipse([106, 106, 150, 150], fill=(170, 170, 180, 255), outline=OUTLINE, width=5)
    d.arc([112, 112, 144, 144], 200, 260, fill=(240, 240, 245, 255), width=5)
    if broken:
        # missing chunk and crack
        chunk = [(150, 20), (240, 20), (240, 150), (204, 132), (186, 98), (160, 84)]
        d.polygon(chunk, fill=(0, 0, 0, 0))
        d.line([(150, 30), (160, 84), (186, 98), (204, 132), (228, 150)], fill=OUTLINE, width=7)
        d.line([(160, 84), (146, 104)], fill=OUTLINE, width=5)
        d.ellipse([106, 106, 150, 150], fill=(170, 170, 180, 255), outline=OUTLINE, width=5)
        d.arc([112, 112, 144, 144], 200, 260, fill=(240, 240, 245, 255), width=5)
    finish(drop_shadow(img), path)


def greaves(path):
    """Padded Greaves: a pair of quilted leg wraps with knee cops and buckled straps."""
    img = new()
    d = ImageDraw.Draw(img)
    pad = (150, 92, 56, 255)
    strap = (70, 42, 24, 255)
    metal = (205, 196, 172, 255)
    for ox, flip in ((-44, 1), (44, -1)):
        cx = 128 + ox
        # leg outline: wide thigh, narrower shin, slanted top (high on the hip side)
        pts = [(cx - 38 * flip, 30), (cx - 10 * flip, 36), (cx + 32 * flip, 52), (cx + 30 * flip, 90),
               (cx + 22 * flip, 132), (cx + 24 * flip, 170), (cx + 18 * flip, 228),
               (cx - 20 * flip, 228), (cx - 26 * flip, 170), (cx - 24 * flip, 132), (cx - 36 * flip, 80)]
        m = Image.new("L", (S, S), 0)
        ImageDraw.Draw(m).polygon(pts, fill=255)
        poly(d, pts, pad)
        # quilting: vertical channels and rows
        q = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        qd = ImageDraw.Draw(q)
        for k in range(-3, 4):
            qd.line([(cx + k * 15, 0), (cx + k * 13, 256)], fill=shade(pad, 0.55), width=4)
        for y in range(56, 230, 24):
            qd.line([(cx - 40, y), (cx + 40, y)], fill=shade(pad, 0.55), width=4)
        img.paste(q, (0, 0), Image.composite(q.split()[3], Image.new("L", (S, S), 0), m))
        d = ImageDraw.Draw(img)
        # top hem
        d.line([(cx - 34 * flip, 36), (cx + 30 * flip, 52)], fill=shade(strap, 1.1), width=10)
        # knee cop
        d.ellipse([cx - 22, 112, cx + 22, 152], fill=(120, 70, 38, 255), outline=OUTLINE, width=5)
        d.arc([cx - 16, 118, cx + 14, 140], 200, 320, fill=(180, 120, 80, 255), width=4)
        # straps with buckles on the outside
        for y, half in ((86, 33), (184, 24)):
            d.rectangle([cx - half, y - 7, cx + half, y + 7], fill=strap, outline=OUTLINE, width=3)
            bx = cx - (half - 8) * flip
            d.rectangle([bx - 7, y - 10, bx + 7, y + 10], outline=OUTLINE, width=6)
            d.rectangle([bx - 7, y - 10, bx + 7, y + 10], outline=metal, width=3)
        poly(d, pts, None)
        # highlight down the outside
        d.line([(cx - 30 * flip, 96), (cx - 20 * flip, 128)], fill=shade(pad, 1.3), width=4)
        d.line([(cx - 22 * flip, 196), (cx - 17 * flip, 220)], fill=shade(pad, 1.3), width=4)
    finish(drop_shadow(img), path)


def boots(path):
    """Padded Boots: a pair of quilted boots seen from the side, buckled ankle strap, leather toe cap, dark sole."""
    img = new()
    d = ImageDraw.Draw(img)
    pad = (150, 92, 56, 255)
    leather = (112, 64, 34, 255)
    strap = (70, 42, 24, 255)
    sole = (48, 32, 22, 255)
    metal = (205, 196, 172, 255)
    for ox, oy, dark in ((-30, -12, 0.78), (26, 10, 1.0)):   # back boot first, then the front one
        def P(pts):
            return [(x + ox, y + oy) for x, y in pts]
        padc = shade(pad, dark)
        # shaft + foot outline (toe to the right)
        pts = P([(70, 34), (134, 34), (138, 128), (176, 150), (204, 166), (210, 192),
                 (204, 204), (66, 204), (62, 150), (66, 96)])
        m = Image.new("L", (S, S), 0)
        ImageDraw.Draw(m).polygon(pts, fill=255)
        poly(d, pts, padc)
        # quilting on the shaft: vertical channels and rows
        q = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        qd = ImageDraw.Draw(q)
        for x in (86, 102, 118):
            qd.line(P([(x, 40), (x, 140)]), fill=shade(padc, 0.55), width=4)
        for y in (62, 90, 118):
            qd.line(P([(64, y), (140, y)]), fill=shade(padc, 0.55), width=4)
        img.paste(q, (0, 0), Image.composite(q.split()[3], Image.new("L", (S, S), 0), m))
        d = ImageDraw.Draw(img)
        # leather toe cap and heel counter
        poly(d, P([(150, 140), (176, 150), (204, 166), (210, 192), (204, 198), (150, 198), (142, 170)]),
             shade(leather, dark), width=5)
        poly(d, P([(64, 150), (90, 156), (92, 198), (66, 198)]), shade(leather, dark), width=5)
        # rolled top hem
        d.rounded_rectangle(P([(64, 28), (140, 44)]), 6, fill=shade(strap, dark * 1.1), outline=OUTLINE, width=4)
        # ankle strap with the buckle on the outside
        d.polygon(P([(62, 140), (140, 128), (146, 146), (64, 158)]), fill=shade(strap, dark), outline=OUTLINE)
        bx, by = 104 + ox, 144 + oy
        d.rectangle([bx - 9, by - 11, bx + 9, by + 11], outline=OUTLINE, width=6)
        d.rectangle([bx - 9, by - 11, bx + 9, by + 11], outline=shade(metal, dark), width=3)
        d.line([(bx, by - 11), (bx, by + 11)], fill=shade(metal, dark), width=3)
        # sole
        poly(d, P([(60, 198), (212, 198), (214, 214), (58, 214)]), shade(sole, dark), width=5)
        poly(d, pts, None)
        # highlights
        d.line(P([(76, 52), (76, 132)]), fill=shade(padc, 1.3), width=4)
        d.arc(P([(150, 150), (206, 200)]), 250, 320, fill=shade(leather, dark * 1.5), width=4)
    finish(drop_shadow(img), path)


def shoulders(path):
    """Padded Shoulders: a pair of domed, quilted pauldrons, three overlapping lames each with a rolled edge, rivets."""
    img = new()
    d = ImageDraw.Draw(img)
    pad = (150, 92, 56, 255)
    leather = (112, 64, 34, 255)
    metal = (205, 196, 172, 255)

    def lame(cx, w, y0, y1, sag, tilt, dome=0):
        """band from the curve y0 down to y1 (both sag in the middle, the outside end lower by tilt)"""
        top, bot = [], []
        for i in range(25):
            u = -1 + 2 * i / 24
            x = cx + w * u
            t = tilt * u
            if dome:
                top.append((x, y0 + t - dome * math.sqrt(max(0.0, 1 - u * u))))
            else:
                top.append((x, y0 + t + sag * (1 - u * u)))
            bot.append((x, y1 + t + sag * (1 - u * u) * 1.2))
        return top, bot

    for cx, flip, dark in ((68, 1, 0.82), (188, -1, 1.0)):   # left pauldron (a little darker), then the right
        padc = shade(pad, dark)
        tilt = -12 * flip   # outside end (away from the neck) hangs lower
        # lames, lowest first so each one overlaps the one below
        bands = ((56, 146, 176, 8, 0), (54, 122, 152, 8, 0), (52, 112, 130, 6, 42))
        for k, (w, y0, y1, sag, dome) in enumerate(bands):
            top, bot = lame(cx, w, y0, y1, sag, tilt, dome)
            pts = top + bot[::-1]
            m = Image.new("L", (S, S), 0)
            ImageDraw.Draw(m).polygon(pts, fill=255)
            col = shade(padc, 0.84 + 0.09 * k)
            poly(d, pts, col, width=6)
            # quilting channels (follow the dome) and a soft light along each band's top
            q = Image.new("RGBA", (S, S), (0, 0, 0, 0))
            qd = ImageDraw.Draw(q)
            for j in range(-8, 9):   # diamond quilting, like the padded armor
                x = cx + j * 22
                qd.line([(x - 90, 20), (x + 90, 230)], fill=shade(col, 0.6), width=4)
                qd.line([(x + 90, 20), (x - 90, 230)], fill=shade(col, 0.6), width=4)
            img.paste(q, (0, 0), Image.composite(q.split()[3], Image.new("L", (S, S), 0), m))
            d = ImageDraw.Draw(img)
            poly(d, pts, None, width=6)
            # rolled leather edge along each band's bottom
            d.line(bot, fill=OUTLINE, width=12, joint="curve")
            d.line(bot, fill=shade(leather, dark), width=7, joint="curve")
            if dome:
                hl = [(cx + w * u * 0.62, y0 + tilt * u * 0.62 - dome * 0.86 * math.sqrt(1 - (u * 0.62) ** 2)) for u in (-0.9, -0.6, -0.3, 0.0)]
                d.line(hl, fill=shade(padc, 1.35), width=5, joint="curve")
        # rivets on the top lame
        for u in (-0.6, 0.6):
            rx = cx + 52 * u
            ry = 116 + tilt * u
            d.ellipse([rx - 5, ry - 5, rx + 5, ry + 5], fill=OUTLINE)
            d.ellipse([rx - 3, ry - 3, rx + 3, ry + 3], fill=shade(metal, dark))
    finish(drop_shadow(img), path)


def gloves(path):
    """Padded Gloves: a pair of quilted gauntlets (fingers up), flared cuffs over the forearm, buckled wrist strap,
    leather knuckle band and finger tips."""
    img = new()
    d = ImageDraw.Draw(img)
    pad = (150, 92, 56, 255)
    leather = (112, 64, 34, 255)
    strap = (70, 42, 24, 255)
    metal = (205, 196, 172, 255)

    def glove(ox, oy, flip, dark, ang):
        """one glove, palm-down, fingers up; flip=1: thumb on the left (right hand seen from the back)"""
        cx = 128 + ox
        padc = shade(pad, dark)
        leat = shade(leather, dark)

        def P(pts):
            return rot([(cx + x * flip, y + oy) for x, y in pts], cx, 150 + oy, ang)

        # cuff (forearm): flares out towards the elbow (bottom)
        cuff = P([(-30, 128), (30, 128), (40, 226), (-40, 226)])
        m = Image.new("L", (S, S), 0)
        ImageDraw.Draw(m).polygon(cuff, fill=255)
        poly(d, cuff, padc, width=6)
        q = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        qd = ImageDraw.Draw(q)
        for k in (-20, -7, 7, 20):   # vertical quilt channels, fanning out with the flare
            qd.line(P([(k, 128), (k * 1.33, 226)]), fill=shade(padc, 0.55), width=4)
        for y in (160, 192):
            qd.line(P([(-44, y), (44, y)]), fill=shade(padc, 0.55), width=4)
        img.paste(q, (0, 0), Image.composite(q.split()[3], Image.new("L", (S, S), 0), m))
        d2 = ImageDraw.Draw(img)
        poly(d2, cuff, None, width=6)
        # rolled leather hem round the cuff's open end
        d2.line(P([(-41, 222), (41, 222)]), fill=OUTLINE, width=16)
        d2.line(P([(-39, 222), (39, 222)]), fill=shade(strap, dark * 1.1), width=9)

        # thumb (out to the side, angled up)
        thumb = P([(-26, 112), (-40, 96), (-50, 76), (-46, 66), (-36, 68), (-26, 84), (-14, 96)])
        poly(d2, thumb, padc, width=6)
        # fingers: four rounded columns
        fingers = ((-21, 44, 8), (-7, 32, 8), (7, 34, 8), (21, 48, 7))   # (centre x, top y, half width)
        for fx, top, hw in fingers:
            f = P([(fx - hw, 80), (fx - hw, top + hw), (fx - hw * 0.7, top + 2), (fx, top - 1),
                   (fx + hw * 0.7, top + 2), (fx + hw, top + hw), (fx + hw, 80)])
            poly(d2, f, padc, width=6)
            # leather tip
            tip = P([(fx - hw, top + 14), (fx - hw, top + hw), (fx - hw * 0.7, top + 2), (fx, top - 1),
                     (fx + hw * 0.7, top + 2), (fx + hw, top + hw), (fx + hw, top + 14)])
            poly(d2, tip, leat, width=5)
        # back of the hand
        back = P([(-30, 72), (30, 72), (30, 132), (-30, 132)])
        poly(d2, back, padc, width=6)
        # quilting on the back of the hand
        q = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        qd = ImageDraw.Draw(q)
        for k in range(-3, 4):
            qd.line(P([(k * 16 - 30, 72), (k * 16 + 30, 132)]), fill=shade(padc, 0.6), width=4)
            qd.line(P([(k * 16 + 30, 72), (k * 16 - 30, 132)]), fill=shade(padc, 0.6), width=4)
        m = Image.new("L", (S, S), 0)
        ImageDraw.Draw(m).polygon(back, fill=255)
        img.paste(q, (0, 0), Image.composite(q.split()[3], Image.new("L", (S, S), 0), m))
        d2 = ImageDraw.Draw(img)
        poly(d2, back, None, width=6)
        # leather knuckle band
        poly(d2, P([(-31, 70), (31, 70), (31, 84), (-31, 84)]), leat, width=5)
        # wrist strap with the buckle on the outside
        poly(d2, P([(-33, 124), (33, 124), (34, 140), (-34, 140)]), shade(strap, dark), width=4)
        bx, by = P([(20, 132)])[0]
        d2.rectangle([bx - 8, by - 10, bx + 8, by + 10], outline=OUTLINE, width=6)
        d2.rectangle([bx - 8, by - 10, bx + 8, by + 10], outline=shade(metal, dark), width=3)
        d2.line([(bx, by - 10), (bx, by + 10)], fill=shade(metal, dark), width=3)
        # highlights
        d2.line(P([(24, 150), (31, 208)]), fill=shade(padc, 1.3), width=4)
        d2.line(P([(24, 92), (24, 116)]), fill=shade(padc, 1.3), width=4)

    glove(-50, -8, 1, 0.80, -10)   # left glove behind (a little darker), thumb out to the left
    glove(46, 6, -1, 1.0, 10)      # right glove in front, thumb out to the right
    finish(drop_shadow(img), path)


def hood(path):
    img = new()
    d = ImageDraw.Draw(img)
    cloth = (70, 64, 58, 255)
    pts = [(128, 20), (182, 46), (210, 110), (214, 180), (232, 232), (24, 232), (42, 180), (46, 110), (74, 46)]
    poly(d, pts, cloth)
    # face opening in shadow
    d.ellipse([78, 84, 178, 200], fill=OUTLINE)
    d.ellipse([84, 90, 172, 194], fill=(14, 12, 12, 255))
    # eyes
    d.ellipse([102, 130, 120, 140], fill=(230, 200, 120, 255))
    d.ellipse([136, 130, 154, 140], fill=(230, 200, 120, 255))
    # mask
    d.chord([84, 140, 172, 230], 180, 360, fill=(110, 30, 28, 255))
    d.rectangle([84, 184, 172, 200], fill=(110, 30, 28, 255))
    d.line([(60, 120), (50, 210)], fill=shade(cloth, 1.4), width=5)
    poly(d, pts, None)
    finish(drop_shadow(img), path)


def lantern(path):
    img = new()
    d = ImageDraw.Draw(img)
    metal = (60, 58, 56, 255)
    d.arc([96, 8, 160, 70], 180, 360, fill=OUTLINE, width=14)
    d.arc([98, 10, 158, 68], 180, 360, fill=metal, width=8)
    poly(d, [(84, 44), (172, 44), (186, 72), (70, 72)], metal)
    # glass + flame
    d.rectangle([84, 72, 172, 196], fill=(255, 200, 90, 255), outline=OUTLINE, width=6)
    img = glow(img, (255, 190, 80, 255), (128, 134), 110, 0.6)
    d = ImageDraw.Draw(img)
    d.ellipse([112, 110, 144, 170], fill=(255, 240, 180, 255))
    d.polygon([(128, 90), (142, 140), (114, 140)], fill=(255, 250, 220, 255))
    for x in (106, 150):
        d.line([(x, 74), (x, 194)], fill=metal, width=6)
    poly(d, [(70, 196), (186, 196), (176, 226), (80, 226)], metal)
    d.rectangle([84, 72, 172, 196], outline=OUTLINE, width=6)
    finish(drop_shadow(img), path)


def lumber(path):
    img = new()
    d = ImageDraw.Draw(img)
    bark = (110, 72, 40, 255)
    ring = (215, 175, 115, 255)
    logs = [(40, 120), (128, 120), (84, 50), (172, 50) if False else (84, 50)]
    positions = [(30, 140), (118, 140), (74, 64)]
    for (x, y) in positions:
        # log body going back
        d.rectangle([x + 40, y, x + 108, y + 84], fill=bark, outline=OUTLINE, width=6)
        d.ellipse([x + 70, y, x + 140, y + 84], fill=bark, outline=OUTLINE, width=6)
        d.rectangle([x + 40, y + 6, x + 100, y + 78], fill=bark)
        # end face
        d.ellipse([x, y, x + 84, y + 84], fill=OUTLINE)
        d.ellipse([x + 6, y + 6, x + 78, y + 78], fill=ring)
        for r in (26, 16, 7):
            d.ellipse([x + 42 - r, y + 42 - r, x + 42 + r, y + 42 + r], outline=shade(ring, 0.7), width=3)
    # rope
    d.line([(150, 64), (150, 224)], fill=(200, 175, 120, 255), width=10)
    finish(drop_shadow(img), path)


def copper_ore(path):
    img = new()
    d = ImageDraw.Draw(img)
    rock = (110, 104, 100, 255)
    pts = [(40, 170), (60, 92), (116, 52), (186, 66), (222, 128), (206, 200), (128, 222), (62, 210)]
    poly(d, pts, rock)
    d.polygon([(116, 52), (186, 66), (150, 120), (90, 110)], fill=shade(rock, 1.2))
    d.polygon([(40, 170), (90, 110), (128, 222), (62, 210)], fill=shade(rock, 0.8))
    poly(d, pts, None)
    copper = (205, 110, 55, 255)
    random.seed(7)
    for (x, y, r) in ((100, 120, 18), (150, 150, 22), (170, 98, 14), (110, 176, 13), (70, 150, 10)):
        nug = [(x + r * math.cos(a) * random.uniform(0.7, 1.1), y + r * math.sin(a) * random.uniform(0.7, 1.1))
               for a in [i * math.pi / 3 for i in range(6)]]
        poly(d, nug, copper, width=4)
        d.ellipse([x - r * 0.4, y - r * 0.5, x, y - r * 0.1], fill=(255, 190, 130, 255))
    finish(drop_shadow(img), path)


def sack(path):
    img = new()
    d = ImageDraw.Draw(img)
    cloth = (170, 140, 95, 255)
    pts = [(96, 60), (160, 60), (204, 120), (214, 190), (188, 228), (68, 228), (42, 190), (52, 120)]
    poly(d, pts, cloth)
    poly(d, [(100, 30), (156, 30), (148, 64), (108, 64)], shade(cloth, 0.85))
    d.line([(100, 64), (156, 64)], fill=(110, 70, 40, 255), width=10)
    d.text((112, 120), "?", fill=OUTLINE)
    # big question mark drawn with arcs
    d.arc([100, 108, 156, 160], 180, 90, fill=OUTLINE, width=12)
    d.line([(128, 160), (128, 182)], fill=OUTLINE, width=12)
    d.ellipse([120, 192, 136, 208], fill=OUTLINE)
    finish(drop_shadow(img), path)


# ---------------------------------------------------------------- spells

def spell_base(top, bottom, frame):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 255))
    d = ImageDraw.Draw(img)
    for y in range(S):
        t = y / (S - 1)
        c = tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3)) + (255,)
        d.line([(0, y), (S, y)], fill=c)
    # vignette
    v = Image.new("L", (S, S), 0)
    vd = ImageDraw.Draw(v)
    for i in range(40):
        a = int(150 * (1 - i / 40) ** 2)
        vd.rectangle([i, i, S - 1 - i, S - 1 - i], outline=a, width=1)
    dark = Image.new("RGBA", (S, S), (0, 0, 0, 255))
    img = Image.composite(dark, img, v)
    return img


def spell_frame(img, frame):
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, S - 1, S - 1], outline=(10, 10, 12, 255), width=10)
    d.rectangle([10, 10, S - 11, S - 11], outline=frame, width=6)
    d.rectangle([16, 16, S - 17, S - 17], outline=shade(frame, 0.5), width=3)
    for (x, y) in ((13, 13), (S - 14, 13), (13, S - 14), (S - 14, S - 14)):
        d.ellipse([x - 8, y - 8, x + 8, y + 8], fill=shade(frame, 1.2), outline=(10, 10, 12, 255), width=3)
    return img


def spell_thorn(path):
    img = spell_base((40, 70, 40), (10, 25, 14), None)
    d = ImageDraw.Draw(img)
    # wind streaks
    for (y, x0, x1, w) in ((70, 30, 190, 6), (110, 20, 150, 5), (190, 60, 220, 6), (220, 30, 140, 4)):
        d.line([(x0, y), (x1, y - 10)], fill=(170, 230, 200, 150), width=w)
    img = glow(img, (150, 255, 170, 255), (140, 120), 110, 0.45)
    d = ImageDraw.Draw(img)
    # big thorn spike flying right-up
    thorn = [(40, 200), (230, 40), (90, 220)]
    poly(d, thorn, (120, 160, 70, 255))
    d.polygon([(40, 200), (230, 40), (70, 196)], fill=(175, 210, 110, 255))
    poly(d, thorn, None)
    # small thorns along the vine
    vine = [(40, 236), (110, 180), (200, 150), (236, 160)]
    outlined_line(d, vine, (70, 110, 45, 255), 10, 4)
    for (x, y, a) in ((80, 205, -60), (150, 165, -80), (210, 152, -100)):
        t = rot([(x, y - 2), (x + 8, y), (x, y - 26)], x, y, a + 60)
        poly(d, t, (190, 200, 120, 255), width=3)
    img = spell_frame(img, (110, 170, 80, 255))
    finish(img, path)


def spell_lightheal(path):
    img = spell_base((120, 90, 30), (40, 24, 8), None)
    img = glow(img, (255, 230, 140, 255), (128, 128), 150, 0.9)
    d = ImageDraw.Draw(img)
    # rays
    for a in range(0, 360, 30):
        x = 128 + 110 * math.cos(math.radians(a))
        y = 128 + 110 * math.sin(math.radians(a))
        d.line([(128, 128), (x, y)], fill=(255, 240, 180, 110), width=8)
    img = glow(img, (255, 250, 220, 255), (128, 128), 70, 1.0)
    d = ImageDraw.Draw(img)
    # cross
    cross = [(108, 52), (148, 52), (148, 108), (204, 108), (204, 148), (148, 148), (148, 204),
             (108, 204), (108, 148), (52, 148), (52, 108), (108, 108)]
    poly(d, cross, (255, 255, 245, 255), outline=(150, 100, 20, 255), width=8)
    # sparkles
    for (x, y, r) in ((60, 60, 10), (196, 70, 8), (190, 196, 11), (70, 186, 7)):
        d.polygon([(x, y - r * 2), (x + r * 0.5, y), (x, y + r * 2), (x - r * 0.5, y)], fill=(255, 255, 255, 230))
        d.polygon([(x - r * 2, y), (x, y + r * 0.5), (x + r * 2, y), (x, y - r * 0.5)], fill=(255, 255, 255, 230))
    img = spell_frame(img, (230, 190, 90, 255))
    finish(img, path)


def spell_lightsgrace(path):
    # AoE sister of Light Heal: same gold base/frame, radiant ring with
    # three small crosses (the party being healed) around a bright core.
    img = spell_base((120, 90, 30), (40, 24, 8), None)
    img = glow(img, (255, 230, 140, 255), (128, 128), 155, 0.95)
    d = ImageDraw.Draw(img)
    for a in range(0, 360, 30):
        x = 128 + 112 * math.cos(math.radians(a))
        y = 128 + 112 * math.sin(math.radians(a))
        d.line([(128, 128), (x, y)], fill=(255, 240, 180, 100), width=8)
    # halo ring
    d.ellipse([44, 44, 212, 212], outline=(255, 244, 200, 235), width=10)
    d.ellipse([58, 58, 198, 198], outline=(230, 190, 90, 160), width=4)
    img = glow(img, (255, 250, 220, 255), (128, 128), 62, 1.0)
    d = ImageDraw.Draw(img)
    # central cross, smaller than Light Heal's
    cross = [(112, 78), (144, 78), (144, 112), (178, 112), (178, 144), (144, 144), (144, 178),
             (112, 178), (112, 144), (78, 144), (78, 112), (112, 112)]
    poly(d, cross, (255, 255, 245, 255), outline=(150, 100, 20, 255), width=7)
    # three mini crosses on the ring
    for a in (90, 210, 330):
        cx = 128 + 84 * math.cos(math.radians(a))
        cy = 128 + 84 * math.sin(math.radians(a))
        s, w = 17, 6
        mini = [(cx - w, cy - s), (cx + w, cy - s), (cx + w, cy - w), (cx + s, cy - w),
                (cx + s, cy + w), (cx + w, cy + w), (cx + w, cy + s), (cx - w, cy + s),
                (cx - w, cy + w), (cx - s, cy + w), (cx - s, cy - w), (cx - w, cy - w)]
        poly(d, mini, (255, 248, 220, 255), outline=(150, 100, 20, 255), width=4)
    for (x, y, r) in ((52, 52, 9), (204, 60, 8), (198, 200, 10), (58, 196, 7)):
        d.polygon([(x, y - r * 2), (x + r * 0.5, y), (x, y + r * 2), (x - r * 0.5, y)], fill=(255, 255, 255, 230))
        d.polygon([(x - r * 2, y), (x, y + r * 0.5), (x + r * 2, y), (x, y - r * 0.5)], fill=(255, 255, 255, 230))
    img = spell_frame(img, (230, 190, 90, 255))
    finish(img, path)


def spell_levitate(path):
    img = spell_base((60, 50, 120), (14, 10, 40), None)
    d = ImageDraw.Draw(img)
    # stars
    random.seed(11)
    for _ in range(30):
        x, y = random.uniform(24, 232), random.uniform(24, 232)
        r = random.uniform(1.5, 3.5)
        d.ellipse([x - r, y - r, x + r, y + r], fill=(220, 210, 255, 200))
    img = glow(img, (170, 140, 255, 255), (128, 150), 120, 0.6)
    d = ImageDraw.Draw(img)
    # upward chevrons
    for (y, a) in ((200, 120), (160, 170), (120, 220)):
        d.line([(70, y + 26), (128, y - 18), (186, y + 26)], fill=(200, 180, 255, a), width=12, joint="curve")
    # feather
    shaft = [(96, 196), (170, 60)]
    vane = [(170, 60), (196, 70), (184, 120), (150, 170), (108, 196), (96, 196), (110, 150), (130, 100)]
    poly(d, vane, (235, 235, 250, 255), outline=(60, 40, 110, 255), width=6)
    for k in range(6):
        t = 0.15 + k * 0.13
        sx = shaft[0][0] + (shaft[1][0] - shaft[0][0]) * t
        sy = shaft[0][1] + (shaft[1][1] - shaft[0][1]) * t
        d.line([(sx, sy), (sx + 26, sy + 8)], fill=(180, 170, 220, 255), width=3)
        d.line([(sx, sy), (sx - 18, sy - 14)], fill=(180, 170, 220, 255), width=3)
    outlined_line(d, [(84, 220), (172, 58)], (250, 250, 255, 255), 4, 3)
    img = spell_frame(img, (160, 130, 230, 255))
    finish(img, path)


def spell_rain(path):
    img = spell_base((46, 76, 112), (10, 18, 32), None)
    img = glow(img, (110, 180, 255, 255), (128, 110), 130, 0.45)
    d = ImageDraw.Draw(img)
    # flat-bottomed rain cloud
    cloud = [(44, 168), (48, 138), (62, 116), (84, 104), (100, 86), (118, 74),
             (144, 68), (168, 74), (190, 88), (206, 108), (216, 132), (214, 158), (208, 168)]
    poly(d, cloud, (176, 194, 214, 255), width=8)
    # lit top and shaded underside
    d.polygon([(64, 128), (82, 110), (100, 94), (122, 80), (146, 76), (170, 82),
               (188, 94), (178, 104), (154, 94), (126, 96), (100, 112), (78, 132)],
              fill=(214, 228, 242, 255))
    d.polygon([(52, 152), (202, 152), (206, 164), (48, 164)], fill=(132, 150, 172, 255))
    # rain streaks under it
    for (x, y, length) in ((66, 176, 40), (92, 184, 36), (118, 178, 42), (146, 186, 38), (172, 180, 40), (198, 188, 34)):
        thick_line(d, [(x, y), (x - 12, y + length)], (128, 198, 255, 235), 7)
    img = spell_frame(img, (90, 150, 210, 255))
    finish(img, path)


def spell_poison(path):
    """The Poison debuff (spiders): two fangs over a drop of venom."""
    img = spell_base((44, 84, 30), (8, 22, 10), None)
    img = glow(img, (130, 255, 70, 255), (128, 170), 130, 0.6)
    d = ImageDraw.Draw(img)
    for m in (1, -1):
        fang = [(128 + m * x, y) for (x, y) in ((18, 34), (74, 34), (82, 62), (74, 98), (54, 132), (34, 150), (42, 112), (36, 78))]
        poly(d, fang, (232, 226, 200, 255), width=8)
        d.polygon([(128 + m * x, y) for (x, y) in ((58, 42), (70, 46), (72, 66), (62, 100), (48, 126), (56, 90))], fill=(186, 176, 146, 255))
    drop = [(128, 112)]
    for i in range(0, 25):
        a = math.radians(-32 + i * (244 / 24))
        drop.append((128 + 44 * math.cos(a), 182 + 44 * math.sin(a)))
    poly(d, drop, (98, 214, 52, 255), width=8)
    d.ellipse([106, 168, 126, 200], fill=(214, 255, 176, 255))
    img = spell_frame(img, (110, 200, 70, 255))
    finish(img, path)


def spell_fireball(path):
    img = spell_base((120, 30, 10), (40, 10, 5), None)
    img = glow(img, (255, 140, 40, 255), (128, 150), 140, 0.9)
    d = ImageDraw.Draw(img)
    # flame tongues rising from the ball
    flames = [
        ([(92, 150), (104, 70), (118, 118), (130, 48), (144, 118), (156, 78), (166, 150)], (255, 110, 30, 255)),
        ([(104, 150), (116, 96), (128, 128), (142, 88), (154, 150)], (255, 170, 60, 255)),
    ]
    for (pts, fill) in flames:
        poly(d, pts, fill, outline=(180, 60, 10, 255), width=5)
    img = glow(img, (255, 200, 90, 255), (128, 170), 80, 1.0)
    d = ImageDraw.Draw(img)
    # the ball: orange shell, bright yellow core, white-hot centre
    d.ellipse([68, 110, 188, 230], fill=(255, 120, 30, 255), outline=(200, 60, 10, 255), width=6)
    d.ellipse([88, 130, 168, 210], fill=(255, 200, 90, 255))
    d.ellipse([102, 144, 154, 196], fill=(255, 245, 210, 255))
    # embers
    for (x, y, r) in ((60, 90, 6), (200, 80, 5), (210, 150, 7), (50, 170, 5)):
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 200, 100, 230))
    img = spell_frame(img, (230, 120, 40, 255))
    finish(img, path)



def spell_berserk(path, tier):
    """Berserk (alcohol buff, 2027-01-01): crossed axes over flame, tier pips along the bottom.
    Same spell painting style as fireball/poison: gradient base, glow, bold glyph, framed.
    Higher tiers burn hotter and carry more pips, so the buff column reads at a glance."""
    tops = [(110, 52, 26), (128, 40, 20), (146, 28, 14), (168, 18, 10)]
    img = spell_base(tops[tier - 1], (34, 8, 6), None)
    img = glow(img, (255, 110, 40, 255), (128, 140), 120 + tier * 12, 0.55 + tier * 0.12)
    d = ImageDraw.Draw(img)
    # flame tongues behind the axes, taller with tier
    lift = tier * 12
    flames = [
        ([(70, 190), (84, 96 - lift), (104, 150), (128, 66 - lift), (152, 150), (172, 96 - lift), (186, 190)], (255, 96, 26, 235)),
        ([(92, 192), (106, 124 - lift), (128, 162), (150, 124 - lift), (164, 192)], (255, 166, 52, 235)),
    ]
    for (pts, fill) in flames:
        poly(d, pts, fill, outline=(150, 44, 8, 255), width=5)
    # crossed axes: handles first, then steel heads at the top ends
    for m in (1, -1):
        outlined_line(d, [(128 - m * 62, 208), (128 + m * 58, 66)], (122, 78, 42, 255), 17, 5)
        hx, hy = 128 + m * 52, 74
        # crescent blade flaring out from the haft, edge on the outside
        head = [(hx - m * 14, hy - 30), (hx + m * 26, hy - 44), (hx + m * 52, hy - 30),
                (hx + m * 56, hy + 6), (hx + m * 40, hy + 40), (hx + m * 8, hy + 34),
                (hx - m * 14, hy + 18)]
        poly(d, head, (172, 182, 196, 255), width=7)
        edge = [(hx + m * 40, hy - 36), (hx + m * 52, hy - 30), (hx + m * 56, hy + 6),
                (hx + m * 40, hy + 40), (hx + m * 28, hy + 30), (hx + m * 36, hy - 4)]
        d.polygon(edge, fill=(232, 238, 246, 255))
        d.ellipse([hx - 9, hy - 9, hx + 9, hy + 9], fill=(90, 60, 34, 255), outline=OUTLINE, width=3)
    # foam flecks: it came out of a mug, after all
    for (x, y, r) in ((52, 66, 9), (204, 58, 7), (216, 128, 6), (40, 140, 6)):
        d.ellipse([x - r, y - r, x + r, y + r], fill=(250, 240, 214, 235), outline=(150, 110, 60, 255), width=3)
    # tier pips
    for i in range(tier):
        x = 128 + (i - (tier - 1) / 2) * 34
        d.polygon([(x, 26), (x + 11, 38), (x, 50), (x - 11, 38)], fill=(255, 206, 84, 255), outline=(90, 50, 8, 255))
    img = spell_frame(img, (226, 96, 44, 255))
    finish(img, path)


def spell_unknown(path):
    img = spell_base((50, 60, 80), (12, 14, 24), None)
    img = glow(img, (140, 200, 255, 255), (128, 128), 110, 0.6)
    d = ImageDraw.Draw(img)
    d.ellipse([48, 48, 208, 208], outline=(190, 220, 255, 255), width=8)
    d.ellipse([70, 70, 186, 186], outline=(120, 160, 220, 255), width=4)
    d.line([(128, 60), (100, 128), (156, 128), (128, 196)], fill=(220, 240, 255, 255), width=10, joint="curve")
    img = spell_frame(img, (120, 160, 210, 255))
    finish(img, path)


def cape(path):
    """Tattered Cape: a hanging red cloak, collar at the top, ragged bottom, a hole and a patch."""
    img = new()
    d = ImageDraw.Draw(img)
    cloth = (128, 44, 36, 255)
    # outline: narrow collar widening to a ragged hem
    pts = [(96, 30), (160, 30), (178, 60), (196, 130), (214, 206),
           (200, 226), (188, 210), (176, 232), (160, 214), (146, 236), (130, 216), (114, 234),
           (100, 212), (86, 230), (72, 208), (58, 224), (42, 204), (60, 130), (78, 60)]
    poly(d, pts, cloth)
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    # folds
    f = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    fd = ImageDraw.Draw(f)
    for x0, x1 in ((112, 92), (128, 128), (144, 166)):
        fd.line([(x0, 44), (x1, 222)], fill=shade(cloth, 0.62), width=7)
    for x0, x1 in ((104, 74), (152, 186)):
        fd.line([(x0, 50), (x1, 210)], fill=shade(cloth, 1.25), width=4)
    img.paste(f, (0, 0), Image.composite(f.split()[3], Image.new("L", (S, S), 0), m))
    d = ImageDraw.Draw(img)
    # collar band with a clasp
    d.rounded_rectangle([88, 26, 168, 46], 8, fill=shade(cloth, 0.6), outline=OUTLINE, width=5)
    d.ellipse([118, 26, 138, 46], fill=(196, 168, 92, 255), outline=OUTLINE, width=4)
    # patch
    d.polygon([(140, 120), (170, 124), (168, 152), (138, 150)], fill=(110, 92, 66, 255), outline=OUTLINE)
    for k in range(0, 30, 8):
        d.line([(142 + k, 118), (144 + k, 126)], fill=(200, 180, 130, 255), width=3)
    # holes
    d.ellipse([92, 150, 108, 172], fill=OUTLINE)
    d.ellipse([96, 154, 104, 168], fill=(0, 0, 0, 0))
    d.ellipse([150, 186, 162, 200], fill=OUTLINE)
    d.ellipse([153, 189, 159, 197], fill=(0, 0, 0, 0))
    poly(d, pts, None)
    finish(drop_shadow(img), path)


def wedding_band(path):
    """Wedding Band: gold ring with a pink gem, in the uniform glyph style."""
    img = new()
    d = ImageDraw.Draw(img)
    cx, cy = 128, 140
    # ring band (outer gold, inner hole punched by plate-colour-free transparency:
    # draw ring as thick ellipse outline via two ellipses + mask)
    ring = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    rd = ImageDraw.Draw(ring)
    rd.ellipse([cx - 78, cy - 78, cx + 78, cy + 78], fill=(212, 160, 52, 255))
    hole = Image.new("L", (S, S), 0)
    ImageDraw.Draw(hole).ellipse([cx - 52, cy - 52, cx + 52, cy + 52], fill=255)
    ring.putalpha(Image.composite(Image.new("L", (S, S), 0), ring.split()[3], hole))
    img = Image.alpha_composite(img, ring)
    d = ImageDraw.Draw(img)
    d.ellipse([cx - 78, cy - 78, cx + 78, cy + 78], outline=OUTLINE, width=7)
    d.ellipse([cx - 52, cy - 52, cx + 52, cy + 52], outline=OUTLINE, width=6)
    # band shading: bright arc top-left, dark arc bottom-right
    d.arc([cx - 70, cy - 70, cx + 70, cy + 70], 150, 300, fill=(255, 224, 130, 255), width=10)
    d.arc([cx - 66, cy - 66, cx + 66, cy + 66], 20, 120, fill=(150, 100, 28, 255), width=8)
    # gem setting + pink gem
    poly(d, [(cx - 26, cy - 66), (cx + 26, cy - 66), (cx + 16, cy - 92), (cx - 16, cy - 92)], (190, 140, 44, 255), width=5)
    gem = [(cx, cy - 128), (cx + 30, cy - 96), (cx, cy - 62), (cx - 30, cy - 96)]
    poly(d, gem, (232, 84, 130, 255), width=6)
    d.polygon([(cx, cy - 128), (cx + 30, cy - 96), (cx, cy - 96)], fill=(248, 150, 185, 255))
    d.polygon([(cx, cy - 128), (cx - 30, cy - 96), (cx, cy - 96)], fill=(255, 190, 215, 255))
    d.line([(cx - 30, cy - 96), (cx + 30, cy - 96)], fill=OUTLINE, width=4)
    d.ellipse([cx - 12, cy - 118, cx - 2, cy - 108], fill=(255, 255, 255, 235))
    # sparkles
    for (x, y, r) in ((52, 62, 9), (206, 84, 7), (196, 196, 8)):
        d.polygon([(x, y - r * 2), (x + r * 0.5, y), (x, y + r * 2), (x - r * 0.5, y)], fill=(255, 240, 190, 230))
        d.polygon([(x - r * 2, y), (x, y + r * 0.5), (x + r * 2, y), (x, y - r * 0.5)], fill=(255, 240, 190, 230))
    finish(drop_shadow(img), path)


def tin_can(path):
    img = new(); d = ImageDraw.Draw(img)
    poly(d, [(78,52),(178,52),(186,210),(70,210)], (150,152,150,255))
    d.ellipse([78,38,178,68], fill=(190,192,188,255), outline=OUTLINE, width=6)
    d.ellipse([98,46,158,60], fill=(110,112,108,255), outline=OUTLINE, width=4)
    for y in (92,128,164):
        d.line([(74,y),(182,y)], fill=(105,107,105,255), width=7)
    poly(d, [(84,120),(150,112),(156,150),(90,158)], (140,70,50,255), width=4)
    d.line([(92,60),(86,200)], fill=(220,222,218,200), width=8)
    finish(drop_shadow(img), path)

def seaweed(path):
    img = new(); d = ImageDraw.Draw(img)
    for i,x in enumerate((70,112,154,192)):
        col=(52,120,62,255) if i%2==0 else (38,96,52,255)
        pts=[]
        for t in range(11):
            y=224-t*19; pts.append((x+ (18 if t%2 else -18), y))
        outlined_line(d, pts, col, 26)
    for x,y in ((88,90),(150,140),(196,80)):
        d.ellipse([x-10,y-10,x+10,y+10], fill=(120,180,100,255), outline=OUTLINE, width=4)
    finish(drop_shadow(img), path)

def broken_bottle(path):
    img = new(); d = ImageDraw.Draw(img)
    glass=(52,120,84,255)
    poly(d, [(104,30),(152,30),(150,86),(196,120),(188,224),(68,224),(60,120),(106,86)], glass)
    poly(d, [(104,30),(128,30),(126,224),(68,224),(60,120),(106,86)], shade(glass,1.35), width=4)
    poly(d, [(150,86),(196,120),(170,132),(150,118)], shade(glass,0.7), width=4)
    d.line([(88,140),(120,180),(104,214)], fill=(220,240,225,220), width=6)
    poly(d, [(96,150),(160,150),(164,196),(92,196)], (215,200,160,255), width=5)
    finish(drop_shadow(img), path)

def driftwood(path):
    img = new(); d = ImageDraw.Draw(img)
    wood=(168,142,108,255)
    poly(d, [(36,168),(96,104),(150,118),(214,64),(228,92),(168,150),(206,176),(188,206),(120,176),(62,206)], wood)
    for pts in ([(60,176),(130,140),(200,96)],[(84,192),(150,158),(196,182)]):
        d.line(pts, fill=shade(wood,0.65), width=6)
    d.ellipse([104,128,140,160], outline=shade(wood,0.6), width=6)
    d.ellipse([116,138,128,150], fill=shade(wood,0.6))
    finish(drop_shadow(img), path)

def rusty_hook(path):
    img = new(); d = ImageDraw.Draw(img)
    rust=(150,92,58,255)
    d.arc([58,58,198,218], 300, 160, fill=OUTLINE, width=34)
    d.arc([58,58,198,218], 300, 160, fill=rust, width=20)
    outlined_line(d, [(128,44),(128,120)], rust, 20)
    d.ellipse([104,24,152,72], outline=OUTLINE, width=16)
    d.ellipse([104,24,152,72], outline=rust, width=9)
    poly(d, [(196,96),(232,140),(188,142)], rust, width=6)
    for x,y in ((84,180),(120,204),(170,168)):
        d.ellipse([x-8,y-8,x+8,y+8], fill=(110,62,36,255))
    finish(drop_shadow(img), path)

def soggy_ledger(path):
    img = new(); d = ImageDraw.Draw(img)
    poly(d, [(62,44),(196,34),(206,214),(72,224)], (96,66,48,255))
    poly(d, [(76,58),(188,50),(196,200),(84,208)], (196,182,148,255), width=5)
    for y in (92,122,152,182):
        d.line([(94,y),(178,y-6)], fill=(110,96,74,255), width=6)
    d.line([(136,56),(142,204)], fill=(140,60,48,255), width=8)
    d.ellipse([150,160,196,206], fill=(90,120,90,160))
    finish(drop_shadow(img), path)

def tarnished_locket(path):
    img = new(); d = ImageDraw.Draw(img)
    silver=(168,172,176,255)
    d.arc([48,18,208,150], 20, 160, fill=OUTLINE, width=14)
    d.arc([48,18,208,150], 20, 160, fill=silver, width=8)
    d.ellipse([72,96,184,232], fill=OUTLINE)
    d.ellipse([80,104,176,224], fill=silver)
    d.ellipse([96,120,160,208], fill=shade(silver,0.78), outline=OUTLINE, width=5)
    d.ellipse([116,140,140,172], fill=(120,70,110,255), outline=OUTLINE, width=4)
    d.arc([88,112,168,216], 140, 260, fill=(235,238,240,255), width=8)
    for x,y in ((96,196),(158,128)):
        d.ellipse([x-9,y-9,x+9,y+9], fill=(96,104,96,200))
    finish(drop_shadow(img), path)

def jewel_ring(path, metal, gem, cut="round", rune=False):
    """A ring with a coloured stone (2026-12-26)."""
    img = new(); d = ImageDraw.Draw(img); cx, cy = 128, 148
    for r, c in ((82, OUTLINE), (76, metal), (58, shade(metal, 0.6)), (54, OUTLINE)):
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=c)
    hole = Image.new("L", (S, S), 255); ImageDraw.Draw(hole).ellipse([cx - 49, cy - 49, cx + 49, cy + 49], fill=0)
    img.putalpha(Image.composite(img.split()[3], Image.new("L", (S, S), 0), hole)); d = ImageDraw.Draw(img)
    d.arc([cx - 72, cy - 72, cx + 72, cy + 72], 150, 235, fill=shade(metal, 1.5), width=9)
    if rune:
        for a in (35, 65, 115, 145):
            x, y = cx + 67 * math.cos(math.radians(a)), cy + 67 * math.sin(math.radians(a)); d.line([(x - 5, y - 6), (x + 5, y + 6)], fill=shade(gem, 1.4), width=5)
    poly(d, [(cx - 34, cy - 62), (cx + 34, cy - 62), (cx + 24, cy - 92), (cx - 24, cy - 92)], shade(metal, 0.9), width=6)
    g = {"round": [(cx + 30 * math.cos(i * math.pi / 8), cy - 100 + 28 * math.sin(i * math.pi / 8)) for i in range(16)],
         "square": [(cx - 30, cy - 126), (cx + 30, cy - 126), (cx + 30, cy - 74), (cx - 30, cy - 74)],
         "point": [(cx, cy - 142), (cx + 30, cy - 102), (cx, cy - 66), (cx - 30, cy - 102)]}[cut]
    img = glow(img, gem, (cx, cy - 100), 62, 0.35); d = ImageDraw.Draw(img); poly(d, g, gem, width=7)
    d.polygon([(cx - 16, cy - 116), (cx + 4, cy - 118), (cx - 10, cy - 98)], fill=shade(gem, 1.6)); finish(drop_shadow(img), path)

def jewel_neck(path, chain, kind, gem):
    """A necklace: chain plus pendant (2026-12-26)."""
    img = new(); d = ImageDraw.Draw(img)
    pts = [(128 + 88 * math.cos(math.radians(a)), 62 + 96 * math.sin(math.radians(a))) for a in range(-12, 193, 8)]
    outlined_line(d, pts, chain, 8, 5)
    for x, y in pts[::2]: d.ellipse([x - 7, y - 7, x + 7, y + 7], fill=shade(chain, 1.25), outline=OUTLINE, width=3)
    if kind == "bones":
        for a in (30, 55, 90, 125, 150):
            x, y = 128 + 88 * math.cos(math.radians(a)), 62 + 96 * math.sin(math.radians(a)); l = 58 if a == 90 else 42
            outlined_line(d, [(x, y), (x, y + l)], gem, 12, 5); d.ellipse([x - 12, y + l - 8, x + 12, y + l + 10], fill=gem, outline=OUTLINE, width=4)
    elif kind == "fang":
        poly(d, [(104, 150), (152, 150), (146, 196), (118, 242), (108, 196)], gem, width=8); d.line([(116, 160), (118, 214)], fill=shade(gem, 1.2), width=8); d.rectangle([98, 142, 158, 160], fill=shade(chain, 0.9), outline=OUTLINE, width=5)
    elif kind == "hook":
        outlined_line(d, [(132, 150), (132, 206), (122, 226), (102, 228), (88, 212)], gem, 11, 6); poly(d, [(80, 192), (84, 216), (100, 210)], gem, width=5)
    else:
        img = glow(img, gem, (128, 192), 74, 0.45); d = ImageDraw.Draw(img); d.ellipse([84, 146, 172, 238], fill=OUTLINE); d.ellipse([90, 152, 166, 232], fill=chain)
        shp = {"round": [(128 + 27 * math.cos(i * math.pi / 8), 192 + 29 * math.sin(i * math.pi / 8)) for i in range(16)], "drop": [(128, 156), (152, 194), (144, 218), (112, 218), (104, 194)], "shield": [(102, 164), (154, 164), (152, 198), (128, 224), (104, 198)],
               "star": [(128 + (33 if i % 2 == 0 else 15) * math.sin(i * math.pi / 6), 192 - (33 if i % 2 == 0 else 15) * math.cos(i * math.pi / 6)) for i in range(12)]}[kind]
        poly(d, shp, gem, width=5); d.polygon([(116, 176), (130, 172), (120, 192)], fill=shade(gem, 1.6))
    finish(drop_shadow(img), path)

def jewelry(p):
    g, s, cu, st = (214, 164, 58, 255), (182, 190, 204, 255), (190, 104, 58, 255), (112, 120, 134, 255)
    jewel_ring(p("item_copperring"), cu, (96, 168, 120, 255)); jewel_ring(p("item_menderring"), s, (70, 200, 96, 255), "round"); jewel_ring(p("item_scholarring"), g, (90, 110, 220, 255), "square")
    jewel_ring(p("item_fortunering"), g, (250, 206, 60, 255), "round"); jewel_ring(p("item_duelistring"), st, (206, 40, 44, 255), "point"); jewel_ring(p("item_marksmanring"), cu, (60, 160, 70, 255), "point")
    jewel_ring(p("item_wardring"), s, (150, 90, 230, 255), "square", True); jewel_ring(p("item_windrunnerring"), s, (130, 226, 236, 255), "point"); jewel_ring(p("item_emberring"), st, (255, 116, 28, 255), "round", True); jewel_ring(p("item_captainsignet"), g, (150, 24, 30, 255), "square", True)
    lea = (128, 90, 54, 255)
    jewel_neck(p("item_anglercharm"), lea, "hook", (196, 204, 214, 255)); jewel_neck(p("item_bonenecklace"), lea, "bones", (226, 214, 184, 255)); jewel_neck(p("item_wolffangnecklace"), lea, "fang", (238, 230, 208, 255))
    jewel_neck(p("item_clarityamulet"), s, "round", (96, 150, 250, 255)); jewel_neck(p("item_wardingamulet"), s, "shield", (164, 96, 240, 255)); jewel_neck(p("item_wardenpendant"), st, "shield", (28, 200, 186, 255))
    jewel_neck(p("item_frostheartamulet"), s, "drop", (150, 224, 255, 255)); jewel_neck(p("item_sunfireamulet"), g, "star", (255, 158, 36, 255))


def coin_pouch(path):
    img = new(); d = ImageDraw.Draw(img)
    leather=(116,80,48,255)
    poly(d, [(104,36),(152,36),(146,78),(110,78)], shade(leather,0.85))
    d.ellipse([44,72,212,238], fill=OUTLINE)
    d.ellipse([54,82,202,228], fill=leather)
    d.line([(62,104),(194,104)], fill=(210,170,80,255), width=10)
    for x,y in ((96,150),(140,176),(168,132)):
        d.ellipse([x-22,y-22,x+22,y+22], fill=(216,172,72,255), outline=OUTLINE, width=5)
        d.ellipse([x-12,y-12,x+12,y+12], outline=(150,110,40,255), width=4)
    d.arc([66,92,190,220], 150, 250, fill=shade(leather,1.45), width=8)
    finish(drop_shadow(img), path)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "icons"
    os.makedirs(out, exist_ok=True)
    p = lambda n: os.path.join(out, n + ".png")

    potion((200, 30, 40, 255), p("item_healthpotion"))
    potion((40, 90, 220, 255), p("item_manapotion"))
    potion((70, 190, 60, 255), p("item_anti-venom"))
    old_boot(p("item_oldboot"))
    small_fish(p("item_smallfish"))
    grilled_fish(p("item_grilledfish"))
    fish_stew(p("item_fishstew"))
    recipe_card(p("item_recipe-grilledfish"), "fish")
    recipe_card(p("item_recipe-fishstew"), "stew")
    tunic((190, 170, 130, 255), p("item_plainclothes"))
    tunic((150, 110, 70, 255), p("item_paddedarmor"), padded=True)
    greaves(p("item_paddedgreaves"))
    boots(p("item_paddedboots"))
    shoulders(p("item_paddedshoulders"))
    gloves(p("item_paddedgloves"))
    cape(p("item_tatteredcape"))
    blade_weapon(p("item_brokensword"), 190, 30, (150, 150, 158, 255), (110, 100, 80, 255), (80, 55, 40, 255), broken=True)
    blade_weapon(p("item_shortsword"), 180, 30, (200, 205, 215, 255), (190, 160, 80, 255), (90, 50, 35, 255))
    blade_weapon(p("item_rustydagger"), 120, 26, (160, 140, 120, 255), (100, 80, 60, 255), (70, 50, 35, 255), rust=True)
    club(p("item_woodclub"))
    tool(p("item_hatchet"), "hatchet")
    tool(p("item_miningpick"), "pick")
    fishing_rod(p("item_fishingrod"))
    bow(p("item_shortbow"))
    arrow(p("item_scraparrow"))
    buckler(p("item_brokenbuckler"), (120, 120, 125, 255), (120, 85, 50, 255), broken=True)
    buckler(p("item_flimsybuckler"), (150, 150, 158, 255), (150, 105, 60, 255))
    hood(p("item_bandithood"))
    lantern(p("item_lantern"))
    lumber(p("item_lumber"))
    copper_ore(p("item_copperore"))
    sack(p("item_unknown"))
    wedding_band(p("item_weddingband"))
    jewelry(p)
    tin_can(p("item_tincan"))
    seaweed(p("item_seaweed"))
    broken_bottle(p("item_brokenbottle"))
    driftwood(p("item_driftwood"))
    rusty_hook(p("item_rustyhook"))
    soggy_ledger(p("item_soggyledger"))
    tarnished_locket(p("item_tarnishedlocket"))
    coin_pouch(p("item_sunkencoinpouch"))
    grilled_fish(p("item_grilledtrout"))
    fish_stew(p("item_pikestew"))
    fish_stew(p("item_bassfeast"))
    recipe_card(p("item_recipe-grilledtrout"), "fish")
    recipe_card(p("item_recipe-pikestew"), "stew")
    recipe_card(p("item_recipe-bassfeast"), "stew")

    spell_thorn(p("spell_thorn"))
    spell_lightheal(p("spell_lightheal"))
    spell_lightsgrace(p("spell_light'sgrace"))
    spell_levitate(p("spell_levitate"))
    spell_rain(p("spell_rain"))
    spell_fireball(p("spell_fireball"))
    for _t in (1, 2, 3, 4):
        spell_berserk(p("spell_berserk%d" % _t), _t)
    spell_poison(p("spell_poison"))
    spell_unknown(p("spell_unknown"))


if __name__ == "__main__":
    main()
