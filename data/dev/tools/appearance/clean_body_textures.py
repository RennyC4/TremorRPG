#!/usr/bin/env python3
"""v5 targeted cleanup of the player_m / player_f base textures (Jeremy authorised).

Usage: python3 clean_body_textures.py <models dir> <textures dir>

Only three narrow, mask+geometry-gated corrections, style/UV unchanged:
  * isolated pale/red speck clusters in skin/hair-masked areas -> local median;
  * grey/desaturated smudge texels on skin-masked neck/jaw -> skin colour at same luminance;
  * pink/grey patch texels in female crown hair -> hair colour at same luminance;
  * lip-highlight speck clusters -> local median.
The cleaned texture is repacked into the .glb in place (PNG image bufferView replaced,
later bufferView offsets shifted). Run BEFORE body_mask_bake.py; the baker then
reproduces the shipped masks from the cleaned models. Needs numpy, scipy, Pillow.
"""
import sys, os, json, struct, io
import numpy as np
from PIL import Image
from scipy import ndimage
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from body_mask_bake import load_glb

SKINREF = {'m': np.array([.7705, .5366, .4426]), 'f': np.array([.5854, .4454, .3637])}
HAIRREF = {'m': np.array([.10, .07, .06]), 'f': np.array([.78, .66, .42])}

def posmap(M):
    pos, uv, idx, tex = M['pos'], M['uv'], M['idx'], M['tex']
    H, W = tex.shape[:2]
    P = np.full((H, W, 3), np.nan); cover = np.zeros((H, W), bool)
    for a, b, c in idx:
        us = uv[[a, b, c], 0] * W; vs = uv[[a, b, c], 1] * H
        x0, x1 = max(0, int(np.floor(us.min()))), min(W - 1, int(np.ceil(us.max())))
        y0, y1 = max(0, int(np.floor(vs.min()))), min(H - 1, int(np.ceil(vs.max())))
        if x1 < x0 or y1 < y0: continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + .5, np.arange(y0, y1 + 1) + .5)
        d = (vs[1] - vs[2]) * (us[0] - us[2]) + (us[2] - us[1]) * (vs[0] - vs[2])
        if abs(d) < 1e-9: continue
        l0 = ((vs[1] - vs[2]) * (gx - us[2]) + (us[2] - us[1]) * (gy - vs[2])) / d
        l1 = ((vs[2] - vs[0]) * (gx - us[2]) + (us[0] - us[2]) * (gy - vs[2])) / d
        l2 = 1 - l0 - l1; m = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
        if not m.any(): continue
        X = l0[..., None] * pos[a] + l1[..., None] * pos[b] + l2[..., None] * pos[c]
        sub = P[y0:y1 + 1, x0:x1 + 1]; sub[m] = X[m]
        cover[y0:y1 + 1, x0:x1 + 1] |= m
    return P, cover

def hsv(tex):
    c = tex.astype(float) / 255; mx = c.max(-1); mn = c.min(-1)
    s = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    r, g, b = c[..., 0], c[..., 1], c[..., 2]; dl = np.maximum(mx - mn, 1e-6)
    h = np.where(mx == r, ((g - b) / dl) % 6, np.where(mx == g, (b - r) / dl + 2, (r - g) / dl + 4)) * 60
    return h, s, mx, c @ np.array([.2126, .7152, .0722])

def small_clusters(sel, max_size):
    lab, n = ndimage.label(sel)
    if not n: return sel
    sizes = ndimage.sum(sel, lab, range(1, n + 1))
    return np.isin(lab, np.where(sizes <= max_size)[0] + 1)

def clean(gender, M, mask):
    P, cover = posmap(M)
    tex = M['tex'].astype(float) / 255
    X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
    h, s, v, lum = hsv(M['tex'])
    R, G = mask[..., 0], mask[..., 1]
    out = tex.copy(); changed = np.zeros(cover.shape, bool)
    # grey smudge on skin-masked neck/jaw
    neck = cover & (R > 0.5) & (Y > 1.40) & (Y < 1.62) & (np.abs(X) < 0.11) & ((Z < 0.02) | (Y < 1.55))
    grey = neck & (s < 0.25) & (lum > 0.15) & (lum < 0.75)
    ref = SKINREF[gender]; reflum = ref @ np.array([.2126, .7152, .0722])
    target = np.clip(ref[None, None, :] * (lum[..., None] / reflum), 0, 1)
    w = np.clip((0.25 - s) / 0.15, 0, 1) * 0.85
    out = np.where(grey[..., None], out * (1 - w[..., None]) + target * w[..., None], out)
    changed |= grey & (w > 0.1); print(gender, 'grey neck texels', int(grey.sum()))
    # pink/grey patch in female crown hair
    if gender == 'f':
        bad = cover & (G > 0.5) & (Y > 1.63) & (h < 20) & (s > 0.15)
        href = HAIRREF[gender]; hrlum = max(href @ np.array([.2126, .7152, .0722]), 0.02)
        htarget = np.clip(href[None, None, :] * np.clip(lum[..., None] / hrlum, 0.4, 1.5), 0, 1)
        out = np.where(bad[..., None], out * 0.25 + htarget * 0.75, out)
        changed |= bad; print(gender, 'crown patch texels', int(bad.sum()))
    # isolated specks in skin/hair areas + lip highlights
    med = np.stack([ndimage.median_filter(tex[..., i], 5) for i in range(3)], -1)
    dev = np.abs(tex - med).max(-1)
    speck = small_clusters(cover & ((R > 0.5) | (G > 0.5)) & (dev > 0.16), 260)
    lip_y = (1.545, 1.565) if gender == 'm' else (1.50, 1.53)
    lip = small_clusters(cover & (np.abs(X) < 0.03) & (Z > 0.06) & (Y > lip_y[0]) & (Y < lip_y[1]) & (dev > 0.05), 400)
    nose_y = (1.575, 1.605) if gender == 'm' else (1.53, 1.56)
    nose = small_clusters(cover & (np.abs(X) < 0.025) & (Z > 0.07) & (Y > nose_y[0]) & (Y < nose_y[1]) & (dev > 0.05), 400)
    out = np.where((speck | lip | nose)[..., None], med, out)
    changed |= speck | lip | nose
    print(gender, 'speck texels', int(speck.sum()), 'lip texels', int(lip.sum()), 'nose texels', int(nose.sum()), 'total changed', int(changed.sum()))
    return (np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8)

def repack(path, img):
    d = open(path, 'rb').read()
    jl = struct.unpack('<I', d[12:16])[0]
    j = json.loads(d[20:20 + jl]); bin_off = 20 + jl + 8; bin_len = struct.unpack('<I', d[20 + jl:24 + jl])[0]
    buf = bytearray(d[bin_off:bin_off + bin_len])
    bv = j['bufferViews'][j['images'][0]['bufferView']]
    assert j['images'][0]['mimeType'] == 'image/png'
    bio = io.BytesIO(); Image.fromarray(img).save(bio, 'PNG', optimize=True)
    png = bio.getvalue()
    old_off, old_len = bv.get('byteOffset', 0), bv['byteLength']
    delta = len(png) - old_len
    newbuf = buf[:old_off] + png + buf[old_off + old_len:]
    # pad binary chunk to 4-byte alignment
    pad = (-len(newbuf)) % 4; newbuf += b'\x00' * pad
    for i, b in enumerate(j['bufferViews']):
        if i == j['images'][0]['bufferView']:
            b['byteLength'] = len(png)
        elif b.get('byteOffset', 0) > old_off:
            b['byteOffset'] = b.get('byteOffset', 0) + delta
    j['buffers'][0]['byteLength'] = len(newbuf)
    js = json.dumps(j, separators=(',', ':')).encode()
    js += b' ' * ((-len(js)) % 4)
    total = 12 + 8 + len(js) + 8 + len(newbuf)
    out = struct.pack('<III', 0x46546C67, 2, total)
    out += struct.pack('<I', len(js)) + b'JSON' + js
    out += struct.pack('<I', len(newbuf)) + b'BIN\x00' + bytes(newbuf)
    open(path, 'wb').write(out)
    print(path, len(d), '->', len(out))

if __name__ == '__main__':
    models, textures = sys.argv[1], sys.argv[2]
    for g in 'mf':
        path = os.path.join(models, f'player_{g}.glb')
        M = load_glb(path)
        mask = np.asarray(Image.open(os.path.join(textures, f'tremor_body_mask_{g}.png')).convert('RGB')).astype(float) / 255
        repack(path, clean(g, M, mask))
