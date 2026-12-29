#!/usr/bin/env python3
"""Icons of the auras, Aegis of Dawn and the Skyhall Banquet (2026-12-27), same plates as make_icons.py.
Run: python3 make_trades.py ../../../gfx/icons"""
import math
import os
import sys

import make_icons as K
from make_icons import OUTLINE, glow, poly, spell_base, spell_frame, finish
from PIL import Image, ImageDraw

ALL = {  # name: (background top, bottom, glow, frame)
    "might": ((130, 40, 24), (44, 10, 8), (255, 130, 60, 255), (230, 120, 60, 255)),
    "wisdom": ((30, 60, 140), (8, 14, 48), (120, 170, 255, 255), (120, 160, 240, 255)),
    "life": ((30, 110, 50), (6, 34, 16), (140, 255, 140, 255), (120, 210, 110, 255)),
    "stone": ((92, 84, 72), (26, 24, 22), (230, 205, 160, 255), (180, 160, 120, 255)),
    "kings": ((130, 96, 20), (46, 28, 6), (255, 224, 120, 255), (250, 206, 96, 255)),
    "transport": ((60, 34, 110), (14, 8, 34), (190, 150, 255, 255), (176, 140, 240, 255)),
    "aegis": ((150, 100, 40), (30, 30, 70), (255, 236, 160, 255), (250, 220, 130, 255)),
}


def start(name):
    top, bottom, g, frame = ALL[name]
    img = glow(spell_base(top, bottom, None), g, (128, 128), 140, 0.8)
    d = ImageDraw.Draw(img)
    if name not in ("aegis", "transport"):  # the ring that all auras share
        d.ellipse([34, 34, 222, 222], outline=g[:3] + (150,), width=6)
        for i in range(12):
            a = math.radians(i * 30 + 15)
            d.line([(128 + 98 * math.cos(a), 128 + 98 * math.sin(a)), (128 + 112 * math.cos(a), 128 + 112 * math.sin(a))], fill=g[:3] + (220,), width=7)
    return img, d, frame


def end(img, frame, path):
    finish(spell_frame(img, frame), path)


def might(path):
    img, d, f = start("might")
    for m in (1, -1):  # crossed swords
        q = lambda x, y: (128 + m * x, y)
        poly(d, [q(-62, 58), q(-50, 54), q(44, 160), q(30, 172), q(-66, 72)], (226, 230, 238, 255), width=6)
        poly(d, [q(18, 176), q(26, 184), q(62, 148), q(54, 140)], (236, 190, 80, 255), width=6)
        poly(d, [q(40, 166), q(50, 176), q(70, 196), q(60, 206)][:2] + [q(74, 200), q(64, 208)], (110, 60, 36, 255), width=6)
    end(img, f, path)


def wisdom(path):
    img, d, f = start("wisdom")
    for m in (1, -1):  # open book
        q = lambda x, y: (128 + m * x, y)
        poly(d, [q(0, 118), q(66, 100), q(70, 180), q(0, 200)], (70, 50, 120, 255), width=7)
        poly(d, [q(0, 112), q(58, 92), q(62, 168), q(0, 190)], (240, 236, 220, 255), width=5)
        for k in range(4):
            d.line([q(12, 128 + k * 14), q(48, 116 + k * 14)], fill=(120, 130, 180, 255), width=4)
    poly(d, [(128, 40), (138, 66), (164, 74), (138, 82), (128, 108), (118, 82), (92, 74), (118, 66)], (220, 236, 255, 255), outline=(60, 90, 190, 255), width=5)
    end(img, f, path)


def life(path):
    img, d, f = start("life")
    heart = [(128 + 4.2 * 16 * math.sin(t) ** 3 * 1.0, 122 - 4.4 * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t))) for t in [i * math.pi / 24 for i in range(48)]]
    poly(d, heart, (90, 210, 90, 255), width=8)
    d.line([(76, 128), (106, 128), (118, 100), (136, 156), (150, 122), (180, 122)], fill=(240, 255, 236, 255), width=9, joint="curve")
    end(img, f, path)


def stone(path):
    img, d, f = start("stone")
    sh = [(128, 50), (184, 70), (180, 140), (160, 178), (128, 204), (96, 178), (76, 140), (72, 70)]
    poly(d, sh, (150, 144, 132, 255), width=9)
    for a, b in (((74, 104), (182, 104)), ((78, 146), (178, 146)), ((128, 54), (128, 104)), ((104, 104), (104, 146)), ((152, 104), (152, 146)), ((128, 146), (128, 198))):
        d.line([a, b], fill=(84, 78, 70, 255), width=7)
    d.line([(86, 76), (120, 64)], fill=(214, 208, 196, 255), width=6)
    end(img, f, path)


def kings(path):
    img, d, f = start("kings")
    poly(d, [(68, 176), (58, 92), (94, 128), (128, 66), (162, 128), (198, 92), (188, 176)], (250, 204, 84, 255), width=8)
    poly(d, [(68, 176), (188, 176), (186, 196), (70, 196)], (212, 150, 46, 255), width=7)
    for x, y, r, c in ((58, 88, 9, (255, 236, 170, 255)), (128, 60, 11, (255, 236, 170, 255)), (198, 88, 9, (255, 236, 170, 255)), (128, 152, 12, (214, 50, 60, 255)), (92, 158, 8, (70, 130, 230, 255)), (164, 158, 8, (70, 130, 230, 255))):
        d.ellipse([x - r, y - r, x + r, y + r], fill=c, outline=OUTLINE, width=4)
    end(img, f, path)


def aegis(path):
    img, d, f = start("aegis")
    for i in range(9):  # sunrise behind the shield
        a = math.radians(180 + i * 22.5)
        d.polygon([(128 + 30 * math.cos(a - .12), 140 + 30 * math.sin(a - .12)), (128 + 124 * math.cos(a), 140 + 124 * math.sin(a)), (128 + 30 * math.cos(a + .12), 140 + 30 * math.sin(a + .12))], fill=(255, 240, 180, 170))
    sh = [(128, 66), (188, 84), (184, 146), (162, 186), (128, 212), (94, 186), (72, 146), (68, 84)]
    poly(d, sh, (250, 206, 96, 255), width=9)
    poly(d, [(128, 84), (170, 97), (167, 142), (150, 172), (128, 190), (106, 172), (89, 142), (86, 97)], (64, 92, 180, 255), width=5)
    d.pieslice([100, 118, 156, 174], 180, 360, fill=(255, 236, 150, 255))
    d.line([(94, 146), (162, 146)], fill=(255, 236, 150, 255), width=6)
    for i in range(5):
        a = math.radians(210 + i * 30)
        d.line([(128 + 34 * math.cos(a), 146 + 34 * math.sin(a)), (128 + 46 * math.cos(a), 146 + 46 * math.sin(a))], fill=(255, 236, 150, 255), width=6)
    end(img, f, path)


def transport(path):
    """a bonfire seen through an open ring of light"""
    img, d, f = start("transport")
    d.ellipse([42, 30, 214, 222], fill=(24, 14, 58, 255), outline=OUTLINE, width=14)
    d.ellipse([48, 36, 208, 216], outline=(196, 160, 255, 255), width=9)
    d.arc([58, 46, 198, 206], 200, 320, fill=(240, 228, 255, 255), width=5)
    for x0, x1 in ((84, 164), (172, 92)):  # the logs
        poly(d, [(x0, 170), (x0 + 4, 182), (x1 + 4, 198), (x1, 184)], (120, 74, 40, 255), width=6)
    poly(d, [(128, 66), (146, 98), (156, 90), (168, 134), (156, 168), (128, 178), (100, 168), (88, 134), (100, 102), (112, 112)], (240, 110, 36, 255), width=7)
    d.polygon([(128, 108), (144, 136), (142, 160), (128, 170), (112, 160), (112, 138)], fill=(255, 226, 120, 255))
    for x, y, r in ((64, 72, 12), (196, 92, 10), (72, 190, 9), (188, 186, 12)):  # sparks
        d.polygon([(x, y - r), (x + r / 3, y - r / 3), (x + r, y), (x + r / 3, y + r / 3), (x, y + r), (x - r / 3, y + r / 3), (x - r, y), (x - r / 3, y - r / 3)], fill=(236, 220, 255, 255))
    end(img, f, path)


def banquet(path):
    """a silver platter: a whole fish on greens, gold rim"""
    img = K.new()
    d = ImageDraw.Draw(img)
    d.ellipse([22, 92, 234, 214], fill=(226, 188, 92, 255), outline=OUTLINE, width=8)
    d.ellipse([42, 104, 214, 200], fill=(214, 222, 234, 255), outline=(150, 118, 50, 255), width=5)
    for x, y in ((70, 142), (92, 170), (128, 180), (164, 172), (188, 146)):
        d.ellipse([x - 18, y - 13, x + 18, y + 13], fill=(96, 158, 70, 255), outline=(42, 84, 36, 255), width=4)
    fish = [(54, 140), (90, 108), (140, 102), (178, 122), (206, 98), (202, 140), (210, 170), (176, 152), (136, 172), (88, 168)]
    poly(d, fish, (216, 140, 60, 255), width=7)
    for x in (104, 126, 148):
        d.line([(x, 112), (x + 8, 160)], fill=(132, 72, 34, 255), width=6)
    d.ellipse([72, 128, 84, 140], fill=OUTLINE)
    for x, y in ((112, 78), (146, 74)):
        d.ellipse([x - 14, y - 12, x + 14, y + 12], fill=(248, 218, 80, 255), outline=(150, 110, 20, 255), width=4)
    for x in (86, 176):
        d.polygon([(x, 30), (x + 6, 46), (x + 22, 52), (x + 6, 58), (x, 74), (x - 6, 58), (x - 22, 52), (x - 6, 46)], fill=(190, 226, 255, 255))
    finish(K.drop_shadow(img), path)



def whip(path, cord, metal):
    """a coiled whip: three loops, the handle, the loose tail"""
    img = K.new()
    d = ImageDraw.Draw(img)
    for wide, col in ((26, OUTLINE), (15, cord), (5, tuple(min(255, c + 60) for c in cord[:3]) + (255,))):
        for i, (cx, cy, r) in enumerate(((118, 116, 74), (128, 122, 60), (122, 130, 46))):
            d.ellipse([cx - r - wide / 2, cy - r - wide / 2, cx + r + wide / 2, cy + r + wide / 2], outline=col, width=int(wide))
        d.line([(160, 160), (190, 122), (214, 84), (232, 40)], fill=col, width=max(3, int(wide * .6)), joint="curve")
    K.outlined_line(d, [(96, 172), (40, 228)], (74, 46, 30, 255), 26, 7)
    for t in (0.08, .5, .95):
        x, y = 96 - 56 * t, 172 + 56 * t
        d.line([(x - 13, y - 13), (x + 13, y + 13)], fill=OUTLINE, width=16)
        d.line([(x - 11, y - 11), (x + 11, y + 11)], fill=metal, width=9)
    finish(K.drop_shadow(img), path)



def maul(path, head, band, gem):
    """a two-handed hammer, head up right"""
    img = K.new()
    d = ImageDraw.Draw(img)
    K.outlined_line(d, [(34, 226), (170, 90)], (104, 70, 42, 255), 18, 7)
    for t in (.12, .3, .62):
        x, y = 34 + 136 * t, 226 - 136 * t
        d.line([(x - 12, y - 12), (x + 12, y + 12)], fill=OUTLINE, width=14)
        d.line([(x - 10, y - 10), (x + 10, y + 10)], fill=band, width=7)
    q = lambda u, v: (166 + .707 * u + .707 * v, 88 + .707 * u - .707 * v)      # u along the head, v along the haft
    poly(d, [q(-70, -34), q(70, -34), q(70, 36), q(-70, 36)], head, width=9)
    for s in (1, -1):
        poly(d, [q(s * 62, -46), q(s * 92, -46), q(s * 92, 48), q(s * 62, 48)], tuple(min(255, int(c * 1.18)) for c in head[:3]) + (255,), width=9)
        d.line([q(s * 46, -32), q(s * 46, 34)], fill=band, width=8)
    d.line([q(-58, 26), q(56, 26)], fill=tuple(min(255, c + 46) for c in head[:3]) + (255,), width=6)
    if "cracked" in path:       # a split right through the head, wedged with a splinter
        c = [q(-30, -34), q(-14, -12), q(-26, 4), q(-6, 20), q(-14, 36)]
        d.line(c, fill=OUTLINE, width=11, joint="curve")
        d.line([q(-14, -12), q(12, -20)], fill=OUTLINE, width=7)
        d.line([q(-6, 20), q(22, 14)], fill=OUTLINE, width=6)
    if gem:
        x, y = q(0, 0)
        d.ellipse([x - 19, y - 19, x + 19, y + 19], fill=gem, outline=OUTLINE, width=6)
        d.ellipse([x - 10, y - 12, x, y - 2], fill=(255, 255, 255, 220))
    finish(K.drop_shadow(img), path)


if __name__ == "__main__":
    out = sys.argv[1]
    p = lambda n: os.path.join(out, n + ".png")
    might(p("spell_auraofmight"))
    wisdom(p("spell_auraofwisdom"))
    life(p("spell_auraoflife"))
    stone(p("spell_auraofstone"))
    kings(p("spell_auraofkings"))
    aegis(p("spell_aegisofdawn"))
    transport(p("spell_transport"))
    banquet(p("item_skyhallbanquet"))
    K.recipe_card(p("item_recipe-skyhallbanquet"), "fish")
    for n, c, m in (("frayed", (112, 100, 86, 255), (128, 118, 100, 255)), ("leather", (126, 80, 46, 255), (170, 128, 74, 255)), ("iron", (96, 92, 94, 255), (176, 178, 186, 255)), ("steel", (112, 128, 152, 255), (226, 196, 110, 255)),
                    ("mithril", (112, 176, 214, 255), (226, 244, 255, 255)), ("sunstone", (214, 122, 48, 255), (255, 214, 120, 255))):
        whip(p(f"item_{n}whip"), c, m)
    for n, c, m, g in (("cracked", (112, 98, 84, 255), (96, 92, 88, 255), None), ("oak", (134, 92, 54, 255), (120, 122, 130, 255), None), ("iron", (98, 98, 106, 255), (184, 186, 194, 255), None), ("steel", (128, 146, 172, 255), (226, 196, 110, 255), (56, 104, 226, 255)),
                       ("mithril", (150, 190, 222, 255), (232, 246, 255, 255), (70, 214, 250, 255)), ("sunstone", (206, 126, 54, 255), (255, 216, 124, 255), (255, 150, 40, 255))):
        maul(p(f"item_{n}maul"), c, m, g)
