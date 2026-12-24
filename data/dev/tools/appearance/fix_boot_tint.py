#!/usr/bin/env python3
"""Evens out the colour of the boots on the two player bodies (models/player_m.glb, player_f.glb).

    python fix_boot_tint.py <models_dir> [out_dir]
reads  <models_dir>/player_{m,f}.glb   writes <out_dir or models_dir>/player_{m,f}.glb
Only the embedded diffuse texture changes (geometry, skin weights, animations stay bit-identical; checked accessor by
accessor).  Run it ONCE on the original models: the lightness caps below mean some angles are only partly corrected
in one pass, so a second pass keeps nudging (measured: ~3% of the atlas, mostly < 10/255, ~6k female texels more).
Run it AFTER clean_body_textures.py (which also rewrites the texture) and BEFORE body_mask_bake.py is fine either
way: the boots are far from every skin / hair mask.

THE PROBLEM
  The body textures are projected photos.  Around a boot shaft the colour therefore depends on which way a surface
  faces, not on the leather:  in the female the front and inner faces are a khaki tan (hue ~25, sat ~.50) while the
  back and outer faces are red-brown (hue ~21, sat ~.60);  in the male the inner faces are about 3x brighter and
  paler than the outer ones (L 16 vs 5).  From the side, in the dim Idle stance, that reads as a pale band down the
  shin next to dark leather.

THE FIX
  Each boot is treated as a cylinder.  For every 5 degrees of angle around the leg's axis the median Lab colour of
  the shaft is compared with the median of the whole shaft; the (smoothed) difference is removed:
    lightness multiplicatively (never crushes dark detail), a/b additively.
  Only the facing-dependent, low-frequency tint is touched: creases, stitching and noise are kept.  The zone is the
  shaft only (female y .12-.38 m, male y .06-.30 m, tapered over ~3 cm), only leather-coloured texels (saturated
  browns - the beige trousers are excluded), the foot/sole and the cuff/boot top are not touched.  Lightness is capped
  per gender (female x0.7..1.5, male x0.33..1.6).  Texels in the gutter around the islands get the same correction
  as their nearest covered neighbour so mip-mapping doesn't bring the old tint back at the edges.
"""
import sys, os, json, struct, io
import numpy as np
from PIL import Image
from scipy import ndimage
from skimage import color

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from body_mask_bake import load_glb
from mask_cleanup_v6 import posmap_islands, _hue_sat, _sstep

ZONE = {'f': dict(y0=0.12, y1=0.38, taper=0.035, lr=(0.7, 1.5)),
        'm': dict(y0=0.06, y1=0.30, taper=0.03, lr=(0.33, 1.6))}
NB = 72            # 5 degree bins around the leg
SIG = 1.5          # circular smoothing of the per-angle correction, in bins (7.5 degrees)
MAX_DAB = 6.0


def circ_smooth(v, sig):
    k = np.arange(-int(4 * sig), int(4 * sig) + 1)
    w = np.exp(-0.5 * (k / sig) ** 2)
    w /= w.sum()
    out = np.zeros_like(v)
    for kk, ww in zip(k, w):
        out += np.roll(v, kk, axis=0) * ww
    return out


def correct(g, M, P, cover):
    cfg = ZONE[g]
    X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
    tex = M['tex'].astype(np.float32) / 255
    lab = color.rgb2lab(tex)
    _, sat = _hue_sat(tex)
    wc = _sstep(0.34, 0.46, sat)                        # leather-likeness (saturated brown), trousers fall out
    ty = cfg['taper']
    wy = _sstep(cfg['y0'] - ty, cfg['y0'], Y) * (1 - _sstep(cfg['y1'], cfg['y1'] + ty, Y))
    shaft = cover & (Y >= cfg['y0']) & (Y <= cfg['y1']) & (wc > 0.5) & (np.abs(X) > 0.03)
    target = np.median(lab[shaft], axis=0)
    print('  target leather Lab  L %.1f  a %.1f  b %.1f   (%d shaft texels)' % (target[0], target[1], target[2], int(shaft.sum())))
    delta = np.zeros_like(lab)
    for leg, sg in (('+X', 1), ('-X', -1)):
        lz = cover & (np.sign(X) == sg) & (np.abs(X) > 0.03) & (Y > cfg['y0'] - ty) & (Y < cfg['y1'] + ty)
        ys = np.arange(cfg['y0'] - ty, cfg['y1'] + ty + 1e-6, 0.02)
        xc, zc = [], []
        for a in ys:                                   # leg axis per height slab
            m = lz & (Y >= a) & (Y < a + 0.02)
            xc.append(np.mean(X[m]) if m.sum() > 50 else np.nan)
            zc.append(np.mean(Z[m]) if m.sum() > 50 else np.nan)
        xc, zc = np.array(xc), np.array(zc)
        ok = ~np.isnan(xc)
        xcY = np.interp(Y[lz], ys[ok] + 0.01, xc[ok])
        zcY = np.interp(Y[lz], ys[ok] + 0.01, zc[ok])
        th = np.arctan2(Z[lz] - zcY, X[lz] - xcY)
        b = ((th + np.pi) / (2 * np.pi) * NB).astype(int) % NB
        L = lab[lz]
        core = (Y[lz] >= cfg['y0']) & (Y[lz] <= cfg['y1']) & (wc[lz] > 0.5)
        med = np.full((NB, 3), np.nan)
        cnt = np.zeros(NB)
        for k in range(NB):
            sel = core & (b == k)
            cnt[k] = sel.sum()
            if sel.sum() >= 150:
                med[k] = np.median(L[sel], axis=0)
        good = cnt >= 150
        d = np.full((NB, 3), np.nan)
        d[:, 0] = np.where(good, np.log(max(target[0], 1.0) / np.maximum(med[:, 0], 1.0)), np.nan)   # log lightness ratio
        d[:, 1:] = np.where(good[:, None], target[None, 1:] - med[:, 1:], np.nan)
        idx = np.arange(NB)
        for c in range(3):
            d[:, c] = np.interp(idx, idx[good], d[good, c], period=NB)
        d = np.stack([circ_smooth(d[:, c], SIG) for c in range(3)], 1)
        d[:, 0] = np.clip(d[:, 0], np.log(cfg['lr'][0]), np.log(cfg['lr'][1]))
        d[:, 1:] = np.clip(d[:, 1:], -MAX_DAB, MAX_DAB)
        print('  leg %s: lightness x%.2f..x%.2f, a %+.1f..%+.1f, b %+.1f..%+.1f' %
              (leg, np.exp(d[:, 0].min()), np.exp(d[:, 0].max()), d[:, 1].min(), d[:, 1].max(), d[:, 2].min(), d[:, 2].max()))
        w = (wy[lz] * wc[lz]).astype(np.float32)
        dd = d[b].copy()
        dd[:, 0] *= w
        dd[:, 1:] *= w[:, None]
        delta[lz] = dd

    def apply(dl):
        nl = lab.copy()
        nl[..., 0] = lab[..., 0] * np.exp(dl[..., 0])
        nl[..., 1:] = lab[..., 1:] + dl[..., 1:]
        return np.clip(color.lab2rgb(nl), 0, 1)
    dist, inds = ndimage.distance_transform_edt(~cover, return_distances=True, return_indices=True)
    near = (~cover) & (dist <= 6)                      # gutter: same correction as the nearest covered texel
    rgb = np.where(cover[..., None], apply(delta), np.where(near[..., None], apply(delta[tuple(inds)]), tex))
    return np.clip(np.rint(rgb * 255), 0, 255).astype(np.uint8)


# ---------------------------------------------------------------- glb rewrite
def _chunks(d):
    jl = struct.unpack('<I', d[12:16])[0]
    j = json.loads(d[20:20 + jl])
    bl = struct.unpack('<I', d[20 + jl:24 + jl])[0]
    return j, d[28 + jl:28 + jl + bl]


def repack_png(src, dst, img):
    """replace the embedded diffuse PNG, keeping every other buffer view 4-byte aligned"""
    d = open(src, 'rb').read()
    j, buf = _chunks(d)
    im = j['images'][0]
    assert im['mimeType'] == 'image/png'
    bvi = im['bufferView']
    bv = j['bufferViews'][bvi]
    bio = io.BytesIO()
    Image.fromarray(img).save(bio, 'PNG', optimize=True)
    png = bio.getvalue()
    up4 = lambda n: (n + 3) // 4 * 4
    off, old_len = bv.get('byteOffset', 0), bv['byteLength']
    old_end, new_end = off + up4(old_len), off + up4(len(png))
    shift = new_end - old_end                          # multiple of 4, so every later accessor stays aligned
    for i, b in enumerate(j['bufferViews']):
        if i != bvi and b.get('byteOffset', 0) >= off and b.get('byteOffset', 0) < old_end:
            raise SystemExit('another buffer view overlaps the image: refusing to rewrite')
    newbuf = bytes(buf[:off]) + png + b'\x00' * (up4(len(png)) - len(png)) + bytes(buf[old_end:])
    for i, b in enumerate(j['bufferViews']):
        if i == bvi:
            b['byteLength'] = len(png)
        elif b.get('byteOffset', 0) >= old_end:
            b['byteOffset'] += shift
    newbuf += b'\x00' * ((-len(newbuf)) % 4)
    j['buffers'][0]['byteLength'] = len(newbuf)
    js = json.dumps(j, separators=(',', ':')).encode()
    js += b' ' * ((-len(js)) % 4)
    out = struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(newbuf))
    out += struct.pack('<I', len(js)) + b'JSON' + js + struct.pack('<I', len(newbuf)) + b'BIN\x00' + newbuf
    open(dst, 'wb').write(out)
    print('  %s: %d -> %d bytes (image %d -> %d, later views shifted by %+d)' % (os.path.basename(dst), len(d), len(out), old_len, len(png), shift))


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    models = sys.argv[1]
    outd = sys.argv[2] if len(sys.argv) > 2 else models
    os.makedirs(outd, exist_ok=True)
    for g in 'mf':
        print('player_%s' % g)
        src = os.path.join(models, 'player_%s.glb' % g)
        M = load_glb(src)
        P, cover, _ = posmap_islands(M)
        new = correct(g, M, P, cover)
        d = np.abs(new.astype(int) - M['tex'].astype(int)).max(-1)
        print('  %d texels changed (%.2f%% of the atlas), %d by more than 10/255' % (int((d > 0).sum()), (d > 0).mean() * 100, int((d > 10).sum())))
        repack_png(src, os.path.join(outd, 'player_%s.glb' % g), new)


if __name__ == '__main__':
    main()
