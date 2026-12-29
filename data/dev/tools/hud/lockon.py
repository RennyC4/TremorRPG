#!/usr/bin/env python3
"""gfx/lockon_ring.png + gfx/lockon_core.png: the lock-on marker (Draw_LockOn, client/cl_hud.qc). The ring turns, the core stands still."""
import os, math
from PIL import Image, ImageDraw, ImageFilter
D = os.path.dirname(os.path.abspath(__file__)) + '/../../../gfx/'; N = 1024; C = N / 2
P = lambda r, a: (C + r * math.cos(math.radians(a)), C + r * math.sin(math.radians(a)))
def out(shapes, path):
    glow = Image.new('L', (N, N)); shapes(ImageDraw.Draw(glow), 26, 255); edge = Image.new('L', (N, N)); shapes(ImageDraw.Draw(edge), 13, 255); body = Image.new('L', (N, N)); shapes(ImageDraw.Draw(body), 0, 255)
    im = Image.new('RGBA', (N, N), (255, 176, 60, 0)); im.putalpha(glow.filter(ImageFilter.GaussianBlur(22)).point(lambda v: int(v * .42)))
    im.paste((38, 22, 8, 255), (0, 0), edge); g = Image.new('RGBA', (N, N)); q = ImageDraw.Draw(g)
    for y in range(N): t = y / N; q.line([(0, y), (N, y)], fill=(int(255 - 34 * t), int(226 - 78 * t), int(150 - 96 * t), 255))
    im.paste(g, (0, 0), body); im.resize((128, 128), Image.LANCZOS).save(path, optimize=True)
def ring(d, e, f):
    for k in range(4):
        a = 45 + 90 * k; pts = [P(400 + 14 + e, a + q) for q in range(-31, 32, 2)] + [P(400 - 14 - e, a + q) for q in range(31, -32, -2)]; d.polygon(pts, fill=f)
        b = 90 * k; w = 46 + e; d.polygon([P(258 - e * 1.6, b), (P(400, b)[0] - w * math.sin(math.radians(b)), P(400, b)[1] + w * math.cos(math.radians(b))), P(462 + e * 1.6, b), (P(400, b)[0] + w * math.sin(math.radians(b)), P(400, b)[1] - w * math.cos(math.radians(b)))], fill=f)
def core(d, e, f): r = 58 + e * 1.4; d.polygon([(C, C - r), (C + r, C), (C, C + r), (C - r, C)], fill=f)
out(ring, D + 'lockon_ring.png'); out(core, D + 'lockon_core.png')
