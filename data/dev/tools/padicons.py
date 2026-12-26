# Bakes the controller button icons: data/textures/pad/*.png (64x64). Run from the game folder:
#   python data/dev/tools/padicons.py      (needs Pillow; optional argument: output folder)
import os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter
OUT = sys.argv[1] if len(sys.argv) > 1 else 'data/textures/pad'
FONT = sys.argv[2] if len(sys.argv) > 2 else 'data/fonts/trpg.ttf'
S = 8; N = 64 * S
DARK, EDGE, INK, GOLD = (20, 26, 36, 245), (196, 160, 84, 255), (232, 238, 248, 255), (255, 204, 96, 255)
os.makedirs(OUT, exist_ok=True)
def new():
    im = Image.new('RGBA', (N, N), (0, 0, 0, 0)); return im, ImageDraw.Draw(im)
def p(*v): return [x * S for x in v]
def save(im, name):
    sh = Image.new('RGBA', (N, N), (0, 0, 0, 0)); sh.putalpha(im.getchannel('A').filter(ImageFilter.GaussianBlur(2 * S)).point(lambda a: int(a * .75)))
    im = Image.alpha_composite(sh, im).resize((64, 64), Image.LANCZOS); im.save(os.path.join(OUT, name + '.png'))
def text(d, s, x, y, size, col):
    d.text((x * S, y * S), s, font=ImageFont.truetype(FONT, int(size * S)), fill=col, anchor='mm')
def face(name, letter, col):
    im, d = new(); d.ellipse(p(5, 5, 59, 59), fill=EDGE); d.ellipse(p(8, 8, 56, 56), fill=DARK)
    d.ellipse(p(11, 11, 53, 53), outline=col + (150,), width=2 * S)
    b = d.textbbox((0, 0), letter, font=ImageFont.truetype(FONT, 38 * S)); f = ImageFont.truetype(FONT, 38 * S)
    d.text((32 * S - (b[0] + b[2]) / 2, 32 * S - (b[1] + b[3]) / 2), letter, font=f, fill=col + (255,)); save(im, name)
face('a', 'A', (118, 214, 92)); face('b', 'B', (240, 92, 78)); face('x', 'X', (92, 164, 255)); face('y', 'Y', (255, 206, 74))
def centred(d, s, x, y, size, col):
    f = ImageFont.truetype(FONT, int(size * S)); b = d.textbbox((0, 0), s, font=f); d.text((x * S - (b[0] + b[2]) / 2, y * S - (b[1] + b[3]) / 2), s, font=f, fill=col)
def shoulder(name, s):
    im, d = new(); d.rounded_rectangle(p(2, 15, 62, 49), 12 * S, fill=EDGE); d.rounded_rectangle(p(5, 18, 59, 46), 9 * S, fill=DARK); centred(d, s, 32, 32, 27, INK); save(im, name)
shoulder('lb', 'LB'); shoulder('rb', 'RB')
def trigger(name, s, right):
    im, d = new()
    a = [(8, 56), (8, 26), (22, 8), (56, 8), (56, 56)]; b = [(11, 53), (11, 27), (23.5, 11), (53, 11), (53, 53)]
    if right: a = [(64 - x, y) for x, y in a]; b = [(64 - x, y) for x, y in b]
    d.polygon([(x * S, y * S) for x, y in a], fill=EDGE); d.polygon([(x * S, y * S) for x, y in b], fill=DARK); centred(d, s, 33 if not right else 31, 35, 27, INK); save(im, name)
trigger('lt', 'LT', 0); trigger('rt', 'RT', 1)
def dpad(name, hot):
    im, d = new(); w = 9
    d.rounded_rectangle(p(32 - w - 3, 4, 32 + w + 3, 60), 4 * S, fill=EDGE); d.rounded_rectangle(p(4, 32 - w - 3, 60, 32 + w + 3), 4 * S, fill=EDGE)
    d.rounded_rectangle(p(32 - w, 7, 32 + w, 57), 2 * S, fill=DARK); d.rounded_rectangle(p(7, 32 - w, 57, 32 + w), 2 * S, fill=DARK)
    arms = {'up': (32 - w, 7, 32 + w, 25), 'down': (32 - w, 39, 32 + w, 57), 'left': (7, 32 - w, 25, 32 + w), 'right': (39, 32 - w, 57, 32 + w)}
    for k in hot: d.rounded_rectangle(p(*arms[k]), 2 * S, fill=GOLD)
    save(im, name)
for k in ('up', 'down', 'left', 'right'): dpad('d' + k, [k])
dpad('dpad', ['up', 'down', 'left', 'right'])
def stick(name, s, click):
    im, d = new(); d.ellipse(p(4, 4, 60, 60), fill=EDGE); d.ellipse(p(7, 7, 57, 57), fill=DARK); d.ellipse(p(13, 13, 51, 51), fill=(52, 62, 80, 255)); d.ellipse(p(13, 13, 51, 51), outline=(110, 124, 148, 255), width=2 * S)
    centred(d, s, 32, 32 if not click else 27, 27 if not click else 23, INK)
    if click: d.polygon([(x * S, y * S) for x, y in ((24, 40), (40, 40), (32, 49))], fill=GOLD)
    save(im, name)
stick('ls', 'L', 0); stick('rs', 'R', 0); stick('l3', 'L', 1); stick('r3', 'R', 1)
im, d = new(); d.ellipse(p(5, 5, 59, 59), fill=EDGE); d.ellipse(p(8, 8, 56, 56), fill=DARK)
for y in (22, 32, 42): d.rounded_rectangle(p(19, y - 2.5, 45, y + 2.5), 2 * S, fill=INK)
save(im, 'menu')
im, d = new(); d.ellipse(p(5, 5, 59, 59), fill=EDGE); d.ellipse(p(8, 8, 56, 56), fill=DARK)
d.rectangle(p(17, 20, 38, 37), outline=INK, width=int(3.5 * S)); d.rectangle(p(25, 28, 47, 45), fill=DARK); d.rectangle(p(25, 28, 47, 45), outline=INK, width=int(3.5 * S)); save(im, 'view')
# pointer moved by the right stick (tip in the top left corner)
im, d = new(); a = [(4, 3), (4, 50), (16, 40), (25, 59), (35, 54), (26, 36), (42, 35)]
d.polygon([(x * S, y * S) for x, y in a], fill=(24, 14, 4, 255)); b = [(8, 11), (8, 42), (17.5, 34), (27, 53), (30, 51.5), (20.5, 32.5), (33, 31)]
d.polygon([(x * S, y * S) for x, y in b], fill=GOLD); save(im, 'pointer')
Image.new('RGBA', (32, 32), (0, 0, 0, 0)).save(os.path.join(OUT, 'none.png'))
# stick test in Settings > Controller
im, d = new(); d.ellipse(p(2, 2, 62, 62), fill=(10, 16, 26, 200), outline=(120, 150, 190, 255), width=int(1.5 * S)); im.resize((64, 64), Image.LANCZOS).save(os.path.join(OUT, 'ring.png'))
im, d = new(); d.ellipse(p(8, 8, 56, 56), fill=GOLD); im.resize((64, 64), Image.LANCZOS).save(os.path.join(OUT, 'dot.png'))
