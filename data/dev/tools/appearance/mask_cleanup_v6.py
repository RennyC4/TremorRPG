#!/usr/bin/env python3
"""v6 cleanup of the skin / hair recolour masks (textures/tremor_body_mask_m.png and _f.png).

Run it AFTER body_mask_bake.py (it post-processes the baked masks; it does not replace the baker).
    python mask_cleanup_v6.py <models_dir> <textures_dir> [out_dir]
reads  <models_dir>/player_{m,f}.glb  and  <textures_dir>/tremor_body_mask_{m,f}.png
writes <out_dir or textures_dir>/tremor_body_mask_{m,f}.png.  The diffuse textures and the models are not touched.
Run it once per bake.  It is a smoothing step, so it is NOT idempotent: running it again on its own output smooths a
little further (second pass: ~900 more female texels, ~70 male).  Always start from a fresh body_mask_bake.py output.

What it fixes, all of it visible when a player picks a skin tone or a hair colour (the base textures look fine):

  both    stair-stepped skin|hair boundaries.  Each UV island's skin/hair split is replaced by the class that
          dominates a gaussian neighbourhood inside the same island (so nothing leaks between islands).
          Texels that are neither skin nor hair (eyes, brows, lips, clothes) are never flipped.
  female  the loose lock on the right (+X) of the face: its inner strip was skin, so a black / red / white
          fringe left a pale wedge beside the cheek.  Skin texels in front of the cheek plane and outboard of
          the face island (|x| >= .058, z >= .085, y 1.43..1.69) become hair.  730 texels, none on the face, the
          ear or the -X side.
  male    the neck / collar band.  It was a thresholded binary with a hard horizontal cut at the collar, a
          saw-tooth edge against the white undershirt and two skin-coloured blocks left unrecoloured at the
          corners of the neckline.  The band is rebuilt continuously from how skin-like each texel is.
          Measured on the shipped texture: skin hue 17-23 deg / sat .45-.60, tunic hue 28-30 / sat .73-.80,
          undershirt sat < .04.  Band: y 1.465..1.508 (stops below the chin), within 6 texels of existing skin.

Everything farther than ~4 texels from a change keeps its baked value bit for bit.
"""
import sys, os
import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from body_mask_bake import load_glb


# ---------------------------------------------------------------- geometry
def posmap_islands(M):
    """per-texel 3D position and UV-island id.  An island = triangles that share a vertex index."""
    pos, uv, idx, tex = M['pos'], M['uv'], M['idx'], M['tex']
    H, W = tex.shape[:2]
    P = np.full((H, W, 3), np.nan, np.float32)
    cover = np.zeros((H, W), bool)
    tid = np.full((H, W), -1, np.int32)
    par = list(range(len(pos)))

    def find(x):
        while par[x] != x:
            par[x] = par[par[x]]
            x = par[x]
        return x
    for a, b, c in idx:
        ra, rb, rc = find(a), find(b), find(c)
        par[rb] = ra
        par[rc] = ra
    _, isl_of_tri = np.unique([find(a) for a, b, c in idx], return_inverse=True)
    for t, (a, b, c) in enumerate(idx):
        us = uv[[a, b, c], 0] * W
        vs = uv[[a, b, c], 1] * H
        x0, x1 = max(0, int(np.floor(us.min()))), min(W - 1, int(np.ceil(us.max())))
        y0, y1 = max(0, int(np.floor(vs.min()))), min(H - 1, int(np.ceil(vs.max())))
        if x1 < x0 or y1 < y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + .5, np.arange(y0, y1 + 1) + .5)
        d = (vs[1] - vs[2]) * (us[0] - us[2]) + (us[2] - us[1]) * (vs[0] - vs[2])
        if abs(d) < 1e-9:
            continue
        l0 = ((vs[1] - vs[2]) * (gx - us[2]) + (us[2] - us[1]) * (gy - vs[2])) / d
        l1 = ((vs[2] - vs[0]) * (gx - us[2]) + (us[0] - us[2]) * (gy - vs[2])) / d
        l2 = 1 - l0 - l1
        m = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
        if not m.any():
            continue
        X = l0[..., None] * pos[a] + l1[..., None] * pos[b] + l2[..., None] * pos[c]
        s = P[y0:y1 + 1, x0:x1 + 1]
        s[m] = X[m]
        s = tid[y0:y1 + 1, x0:x1 + 1]
        s[m] = t
        cover[y0:y1 + 1, x0:x1 + 1] |= m
    isl = np.full(tid.shape, -1, np.int32)
    isl[cover] = isl_of_tri[tid[cover]]
    return P, cover, isl


# ---------------------------------------------------------------- mask operations
def soften(S, Hh, cover):
    """the baker's softening: cover-normalised 0.8 blur; UV space outside the islands is filled from the nearest island"""
    idxn = ndimage.distance_transform_edt(~cover, return_distances=False, return_indices=True)
    cf = cover.astype(np.float32)
    den = ndimage.gaussian_filter(cf, 0.8)
    out = []
    for ch in (S.astype(np.float32), Hh.astype(np.float32)):
        a = ndimage.gaussian_filter(ch * cf, 0.8) / np.maximum(den, 1e-6)
        b = ndimage.gaussian_filter(ch[tuple(idxn)], 0.8)
        out.append(np.clip(np.where(cover, a, b), 0, 1))
    return out


def smooth_skin_hair(S, Hh, isl, region, sigma):
    """flip skin<->hair texels to whichever class dominates a gaussian neighbourhood of the same UV island"""
    S2, H2 = S.copy(), Hh.copy()
    for i in np.unique(isl[region & (S | Hh)]):
        m = isl == i
        ys, xs = np.where(m & (S | Hh) & region)
        pad = int(sigma * 4) + 2
        y0, y1 = max(0, ys.min() - pad), min(S.shape[0], ys.max() + pad + 1)
        x0, x1 = max(0, xs.min() - pad), min(S.shape[1], xs.max() + pad + 1)
        mm = m[y0:y1, x0:x1]
        A = ndimage.gaussian_filter((S & m)[y0:y1, x0:x1].astype(np.float32), sigma)
        B = ndimage.gaussian_filter((Hh & m)[y0:y1, x0:x1].astype(np.float32), sigma)
        sel = (S | Hh)[y0:y1, x0:x1] & mm & region[y0:y1, x0:x1]
        S2[y0:y1, x0:x1] = np.where(sel, A >= B, S2[y0:y1, x0:x1])
        H2[y0:y1, x0:x1] = np.where(sel, A < B, H2[y0:y1, x0:x1])
    return S2, H2


def apply_binary(mask, cover, S2, H2, S, Hh):
    """soft masks for the fixed classes; texels farther than 4 texels from any change keep their baked value exactly"""
    s_new, h_new = soften(S2, H2, cover)
    near = ndimage.binary_dilation((S2 != S) | (H2 != Hh), iterations=4)
    out = mask.copy()
    out[..., 0] = np.where(near, s_new, mask[..., 0])
    out[..., 1] = np.where(near, h_new, mask[..., 1])
    return out


def _hue_sat(t):
    mx = t.max(-1)
    mn = t.min(-1)
    d = mx - mn
    sat = d / np.maximum(mx, 1e-6)
    r, g, b = t[..., 0], t[..., 1], t[..., 2]
    h = np.where(mx == r, ((g - b) / np.maximum(d, 1e-6)) % 6,
                 np.where(mx == g, (b - r) / np.maximum(d, 1e-6) + 2, (r - g) / np.maximum(d, 1e-6) + 4)) * 60
    return h, sat


def _sstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- per gender
def fix_female(M, mask, P, cover, isl):
    X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
    S, Hh = mask[..., 0] > 0.5, mask[..., 1] > 0.5
    S2, H2 = smooth_skin_hair(S, Hh, isl, cover & (Y > 1.40), 4)
    lock = cover & S2 & (np.abs(X) >= 0.058) & (Z >= 0.085) & (Y > 1.43) & (Y < 1.69)
    S2, H2 = S2 & ~lock, H2 | lock
    print('  female: %d texels re-classed (%d of them the lock strip)' % (int(((S2 != S) | (H2 != Hh)).sum()), int(lock.sum())))
    return apply_binary(mask, cover, S2, H2, S, Hh)


def fix_male(M, mask, P, cover, isl):
    X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
    S, Hh = mask[..., 0] > 0.5, mask[..., 1] > 0.5
    # brows, eyes, nose and lips stay exactly as baked (brows are hair class on the male)
    protect = (Z > 0.05) & (np.abs(X) < 0.062) & (Y < 1.698)
    S2, H2 = smooth_skin_hair(S, Hh, isl, cover & (Y > 1.50) & ~protect, 3)
    out = apply_binary(mask, cover, S2, H2, S, Hh)
    n_hair = int(((S2 != S) | (H2 != Hh)).sum())
    # collar band, rebuilt from colour
    tex = M['tex'].astype(np.float32) / 255
    hue, sat = _hue_sat(tex)
    val = tex.max(-1)
    skinness = (_sstep(0.04, 0.40, sat) * (1 - _sstep(0.62, 0.70, sat)) *
                (1 - _sstep(24.0, 26.5, hue)) * _sstep(0.22, 0.34, val))
    R = out[..., 0]
    band = cover & (Y > 1.465) & (Y < 1.508) & (np.abs(X) < 0.085)
    region = band & ndimage.binary_dilation(R > 0.5, iterations=6) & (out[..., 1] < 0.5)
    new = np.where(region, skinness, R)
    cf = cover.astype(np.float32)
    bl = ndimage.gaussian_filter(new * cf, 0.8) / np.maximum(ndimage.gaussian_filter(cf, 0.8), 1e-6)
    near = ndimage.binary_dilation(region, iterations=2) & cover
    out[..., 0] = np.where(near, np.clip(bl, 0, 1), R)
    print('  male: %d hairline texels re-classed, %d collar-band texels rebuilt' % (n_hair, int(region.sum())))
    return out


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    models, texd = sys.argv[1], sys.argv[2]
    outd = sys.argv[3] if len(sys.argv) > 3 else texd
    os.makedirs(outd, exist_ok=True)
    for g, fn in (('m', fix_male), ('f', fix_female)):
        print('player_%s' % g)
        M = load_glb(os.path.join(models, 'player_%s.glb' % g))
        src = np.asarray(Image.open(os.path.join(texd, 'tremor_body_mask_%s.png' % g)).convert('RGB'))
        mask = src.astype(np.float32) / 255
        P, cover, isl = posmap_islands(M)
        out = fn(M, mask, P, cover, isl)
        res = np.clip(np.rint(out * 255), 0, 255).astype(np.uint8)
        res[..., 2] = 0
        d = np.abs(res.astype(int) - src.astype(int)).max(-1)
        print('  %d / %d texels differ from the baked mask (%d by more than 8/255)' % (int((d > 0).sum()), d.size, int((d > 8).sum())))
        Image.fromarray(res).save(os.path.join(outd, 'tremor_body_mask_%s.png' % g))


if __name__ == '__main__':
    main()
