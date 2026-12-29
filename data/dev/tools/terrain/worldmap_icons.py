"""The small signs on the world map: data/gfx/map_*.png. python worldmap_icons.py (Pillow)"""
import os
from PIL import Image, ImageDraw, ImageFilter
D = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'gfx')) + '/'
S = 512; INK = (38, 24, 13, 255)
def save(n, f, halo=(238, 222, 184)):
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0)); f(ImageDraw.Draw(im))
    g = im.getchannel('A').filter(ImageFilter.MaxFilter(25)).filter(ImageFilter.GaussianBlur(9)); b = Image.new('RGBA', (S, S), halo + (0,)); b.putalpha(g.point(lambda v: int(v * .8)))
    Image.alpha_composite(b, im).resize((64, 64), Image.LANCZOS).save(D + n)
def town(d):
    for x, y, w, h, c in ((60, 250, 150, 170, (190, 150, 100)), (300, 230, 150, 190, (176, 136, 90)), (170, 190, 170, 230, (206, 168, 116))):
        d.rectangle((x, y, x + w, y + h), fill=c + (255,), outline=INK, width=16); d.polygon([(x - 26, y + 6), (x + w / 2, y - 110), (x + w + 26, y + 6)], fill=(150, 52, 34, 255), outline=INK, width=16)
    d.rectangle((228, 320, 282, 420), fill=INK)
def dungeon(d):
    d.pieslice((70, 60, 442, 432), 180, 360, fill=(142, 134, 124, 255), outline=INK, width=20); d.rectangle((70, 244, 442, 440), fill=(142, 134, 124, 255)); d.line([(80, 240), (80, 440), (432, 440), (432, 240)], fill=INK, width=20)
    d.pieslice((150, 150, 362, 362), 180, 360, fill=INK); d.rectangle((150, 255, 362, 440), fill=INK)
    for x in (205, 256, 307): d.line([(x, 190), (x, 432)], fill=(120, 96, 70, 255), width=12)
def place(d): d.ellipse((130, 130, 382, 382), fill=(176, 50, 32, 255), outline=INK, width=34)
def fire(d):
    d.polygon([(256, 40), (330, 170), (392, 260), (360, 390), (256, 440), (152, 390), (120, 270), (196, 210)], fill=(226, 92, 24, 255), outline=INK, width=16)
    d.polygon([(262, 190), (318, 300), (300, 390), (256, 412), (210, 388), (200, 310)], fill=(255, 208, 80, 255))
def you(d): d.polygon([(256, 40), (420, 450), (256, 356), (92, 450)], fill=(255, 226, 64, 255), outline=(30, 16, 8, 255), width=34)
save('map_town.png', town); save('map_dungeon.png', dungeon); save('map_place.png', place); save('map_fire.png', fire); save('map_you.png', you, (255, 250, 230))
