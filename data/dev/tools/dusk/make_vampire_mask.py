#!/usr/bin/env python3
"""The face of the Nightborn: adds an alpha channel to the two body masks (textures/tremor_body_mask_m / _f.png).

R, G and B stay exactly as they are (skin, hair, iris). Alpha says what the shader (glsl/tremor_body.glsl, body_recolour) does to a texel
when the player is one of the Nightborn, and nothing at all otherwise:

    255        nothing
    255..128   darker and redder: the rings round the eyes, the lips
    128..0     the two teeth, white (their soft edge runs through the dark half and gives them an outline)

The body texture is cut into hundreds of small islands, so this is painted in space: every texel's place on the head is worked out from the
model, and the shapes are drawn on the face as seen from the front.

Run: python3 -B make_vampire_mask.py <out dir> [data dir]      (deterministic; the pictures in data/textures are only read)"""
import io, os, sys
import numpy as np
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'monsters'))
from glbkit import Glb

N = 2048
# measured on a front view of the bind pose (metres): eye centres, middle of the mouth, where the lips meet, half width of the mouth
FACE = {'m': dict(eyes=[(-.0355, 1.634), (.0340, 1.634)], mouth=(-.0010, 1.5562), half=.0275, lip=(.0075, .0065), fang=(.0098, .0032, .0078)),
        'f': dict(eyes=[(-.0255, 1.579), (.0420, 1.579)], mouth=(.0072, 1.5150), half=.0230, lip=(.0055, .0070), fang=(.0082, .0027, .0066))}


def places(path):
    """for every texel: where it lies on the head (metres, bind pose), nan where nothing of the head uses it"""
    g = Glb(path); j = g.j
    p = j['meshes'][0]['primitives'][0]; a = p['attributes']
    v = g.get(a['POSITION']).astype(float); uv = g.get(a['TEXCOORD_0']).astype(float); f = g.get(p['indices']).reshape(-1, 3).astype(int)
    pos = np.full((N, N, 3), np.nan, 'f4')
    front = (v[f][:, :, 2] > .02).all(1) & (v[f][:, :, 1] > 1.44).all(1)
    for t in f[front]:
        q = uv[t] * N - .5
        x0, y0 = np.maximum(np.floor(q.min(0) - 1.5).astype(int), 0); x1, y1 = np.minimum(np.ceil(q.max(0) + 1.5).astype(int), N - 1)
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1))
        d = (q[1, 1] - q[2, 1]) * (q[0, 0] - q[2, 0]) + (q[2, 0] - q[1, 0]) * (q[0, 1] - q[2, 1])
        if abs(d) < 1e-9: continue
        b0 = ((q[1, 1] - q[2, 1]) * (gx - q[2, 0]) + (q[2, 0] - q[1, 0]) * (gy - q[2, 1])) / d
        b1 = ((q[2, 1] - q[0, 1]) * (gx - q[2, 0]) + (q[0, 0] - q[2, 0]) * (gy - q[2, 1])) / d
        b2 = 1 - b0 - b1
        # a margin of a texel and a half round every island: filtering at its edge reads there
        e = 1.6 * max(np.linalg.norm(q[0] - q[1]), np.linalg.norm(q[1] - q[2]), np.linalg.norm(q[0] - q[2])) / abs(d)
        near = (b0 > -e) & (b1 > -e) & (b2 > -e); core = (b0 >= 0) & (b1 >= 0) & (b2 >= 0)
        put = near & (np.isnan(pos[gy, gx, 0]) | core)
        w = b0[..., None] * v[t[0]] + b1[..., None] * v[t[1]] + b2[..., None] * v[t[2]]
        pos[gy[put], gx[put]] = w[put]
    return pos


def smooth(x): x = np.clip(x, 0, 1); return x * x * (3 - 2 * x)


def paint(sex, pos):
    k = FACE[sex]; x, y = pos[..., 0], pos[..., 1]
    dark = np.zeros((N, N)); teeth = np.zeros((N, N))
    for ex, ey in k['eyes']:
        d = np.sqrt(((x - ex) / .0265) ** 2 + ((y - ey + .0045) / .0195) ** 2)   # hangs a little below the eye
        dark = np.maximum(dark, .85 * smooth((1.05 - d) / .75))
    mx, my = k['mouth']; up, down = k['lip']
    d = np.sqrt(((x - mx) / k['half']) ** 2 + ((y - my) / np.where(y > my, up, down)) ** 2)
    dark = np.maximum(dark, .75 * smooth((1.12 - d) / .4))
    fx, fw, fl = k['fang']
    for side in (-1, 1):
        u = (x - mx - side * fx) * side                       # outwards
        t = (my + .0006 - y) / fl                             # 0 at the gum, 1 at the tip
        half = fw * .5 * np.clip(1 - np.clip(t, 0, 1) ** 1.35, 0, 1)
        inside = half - np.abs(u + .0006 * t)                 # leans in a little
        inside = np.where((t < -.08) | (t > 1), -1, inside)
        teeth = np.maximum(teeth, np.clip(inside / .0006 + .5, 0, 1))
    dark = np.nan_to_num(dark); teeth = np.nan_to_num(teeth)
    a = 255 - 127 * dark
    return np.where(teeth > 0, a * (1 - teeth), a).round().astype('u1')


if __name__ == '__main__':
    out = sys.argv[1]; data = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, '..', '..', '..')
    for s in 'mf':
        mask = np.array(Image.open(os.path.join(data, 'textures', 'tremor_body_mask_%s.png' % s)).convert('RGB'))
        alpha = paint(s, places(os.path.join(data, 'models', 'player_%s.glb' % s)))
        p = os.path.join(out, 'tremor_body_mask_%s.png' % s)
        Image.fromarray(np.dstack([mask, alpha]), 'RGBA').save(p)
        print('wrote', p, 'dark texels', int((alpha < 250).sum()), 'teeth', int((alpha < 100).sum()))
