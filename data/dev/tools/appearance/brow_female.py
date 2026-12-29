#!/usr/bin/env python3
"""New eyebrows for player_f.glb (2026-12-29): the painted ones were a dark smudge, cut into pieces where the texture's islands meet and different left and
right. The skin round the brow is filled in from its surroundings in front view, then two mirrored brows are drawn hair by hair.
Needs brow_positions.py first (/tmp/brow_f.npz). Works on the texture inside the .glb; run it on the version from before 2026-12-29, not twice."""
import sys, io, json, struct, os
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H + '/../greaves']
import numpy as np, cv2
from make_greaves import glb_load, tex_image
from PIL import Image
from scipy.spatial import cKDTree
from scipy.ndimage import map_coordinates as mc
p = H + '/../../../models/player_f.glb'; j, b = glb_load(p); im = tex_image(j, b); mode = im.mode; A = np.asarray(im.convert('RGBA')).astype(float); z = np.load('/tmp/brow_f.npz'); m, pos = z['m'], z['pos']; C = A[m]
CX = .0068; X0, Y1, S = -.075, 1.632, 6000.; W, HH = 900, 420                        # front view, 6 px a millimetre
px = lambda x, y: ((x - X0) * S, (Y1 - y) * S)
f = pos[:, 2] > .045; gx, gy = np.meshgrid(np.arange(W), np.arange(HH)); wx, wy = X0 + gx / S, Y1 - gy / S
d, i = cKDTree(pos[f][:, :2]).query(np.c_[wx.ravel(), wy.ravel()], k=6); w = 1 / (d + 1e-4) ** 2; F = ((C[f][i][..., :3] * w[..., None]).sum(1) / w.sum(1)[:, None]).reshape(HH, W, 3)
arc = lambda r: np.interp(r, [.008, .012, .022, .034, .044, .052, .058], [1.5893, 1.5907, 1.5938, 1.5970, 1.5984, 1.5966, 1.5940])
r = np.abs(wx - CX); dy = wy - arc(r); hole = ((r > .009) & (r < .060) & (dy > -.0058) & (dy < .0052)).astype('u1')
G = cv2.inpaint(np.clip(F, 0, 255).astype('u1'), hole, 9, cv2.INPAINT_TELEA).astype(float); G = np.where(hole[..., None] > 0, cv2.GaussianBlur(G, (0, 0), 7), G); fe = cv2.GaussianBlur(cv2.erode(hole, np.ones((9, 9))).astype(float), (0, 0), 4)[..., None]
# the hairs: short strokes that lean outwards, dense in the middle, thin at both ends; the same ones on both sides
rng = np.random.default_rng(6); K = np.zeros((HH * 4, W * 4), 'f4')
for n in range(520):
    u = rng.beta(1.25, 1.35); q = .0125 + .0435 * u; h = .00205 * min(1, .55 + u * 2.2) * (1 - max(0, u - .55) / .45 * .82); v = rng.uniform(-1, 1); a = np.radians(np.interp(u, [0, .25, .6, 1], [66, 38, 12, -20]) + rng.normal(0, 7) - v * 10); l = .0036 * rng.uniform(.7, 1.15) * (1 - .35 * u); st = np.array([q, arc(q) + v * h * .75])
    for sg in (1, -1):
        L = [st + np.array([np.cos(a - t * .35), np.sin(a - t * .35)]) * l * t for t in (0, .5, 1)]; P = [tuple(int(round(k * 4 * 8)) for k in px(CX + sg * e[0], e[1])) for e in L]; k = np.zeros_like(K[:1, :1]); o = rng.uniform(.26, .44) if sg == 1 else o
        x_, y_ = [e[0] // 8 for e in P], [e[1] // 8 for e in P]; xa, ya, xb, yb = min(x_) - 6, min(y_) - 6, max(x_) + 6, max(y_) + 6; T = np.zeros((yb - ya, xb - xa), 'u1')
        for s_, e_ in zip(P, P[1:]): cv2.line(T, (s_[0] - xa * 8, s_[1] - ya * 8), (e_[0] - xa * 8, e_[1] - ya * 8), 255, 2, cv2.LINE_AA, 3)
        K[ya:yb, xa:xb] = 1 - (1 - K[ya:yb, xa:xb]) * (1 - T / 255. * o)
K = cv2.resize(K, (W, HH), interpolation=cv2.INTER_AREA); K = np.clip(K * .80 + cv2.GaussianBlur(K, (0, 0), 3.2) * .42, 0, .90)[..., None]
G = G * (1 - K) + np.array([74, 50, 36.]) * K; fe = np.maximum(fe, np.clip(K * 1.6, 0, 1))
sx, sy = px(pos[:, 0], pos[:, 1]); at = lambda I: np.stack([mc(I[..., c], [sy, sx], order=1, mode='nearest') for c in range(I.shape[2])], 1); e = at(fe) * (pos[:, 2] > .04)[:, None]; C[:, :3] = C[:, :3] * (1 - e) + at(G) * e; A[m] = C
out = Image.fromarray(np.clip(A, 0, 255).astype('u1')).convert(mode); q = io.BytesIO(); out.save(q, 'PNG'); new = q.getvalue()
raw = open(p, 'rb').read(); l = struct.unpack('<I', raw[12:16])[0]; J = json.loads(raw[20:20 + l]); B = raw[28 + l:]; V = [B[v.get('byteOffset', 0):v.get('byteOffset', 0) + v['byteLength']] for v in J['bufferViews']]
t = J['materials'][J['meshes'][0]['primitives'][0]['material']]['pbrMetallicRoughness']['baseColorTexture']['index']; V[J['images'][J['textures'][t]['source']]['bufferView']] = new; o = bytearray()
for v, d in zip(J['bufferViews'], V): o += b'\0' * (-len(o) % 4); v['byteOffset'], v['byteLength'] = len(o), len(d); o += d
o += b'\0' * (-len(o) % 4); J['buffers'][0]['byteLength'] = len(o); s = json.dumps(J, separators=(',', ':')).encode(); s += b' ' * (-len(s) % 4)
open(p, 'wb').write(struct.pack('<4sII', b'glTF', 2, 28 + len(s) + len(o)) + struct.pack('<I4s', len(s), b'JSON') + s + struct.pack('<I4s', len(o), b'BIN\0') + o); print(len(raw), '->', 28 + len(s) + len(o))
