#!/usr/bin/env python3
"""Bakes textures/tremor_body_mask_m.png and _f.png for the skin / hair colour setting.

Usage: python3 body_mask_bake.py <models dir> <textures out dir> [debug dir]

The player body textures are projected photo textures: skin, hair and clothes are mixed on the same UV
islands, so the masks are built by rasterising every triangle in UV space and classifying each texel
from (a) the bones the triangle is skinned to, (b) the 3D position of the texel and (c) its colour.

Output (RGB 2048x2048, same UVs as the body texture):
  R = skin (face, ears, neck, hands, bare arms/chest)   G = hair   B = unused (0)
The values are soft at the edges (a 1 texel blur) and empty UV space is filled from the nearest island
so mip-mapping / linear filtering never pulls in a wrong value at an island border.

It also prints SKINREF / HAIRREF: the average original skin colour and hair luminance, which the shader
(glsl/tremor_body.glsl) uses to keep the painted detail when it recolours. Keep them in sync.
Needs numpy, scipy, Pillow.
"""
import sys, os, json, struct, colorsys
import numpy as np
from PIL import Image
from scipy import ndimage

def load_glb(path):
    d = open(path, 'rb').read()
    l = struct.unpack('<I', d[12:16])[0]
    j = json.loads(d[20:20 + l]); off = 20 + l + 8; b = d[off:]
    def acc(i):
        a = j['accessors'][i]; bv = j['bufferViews'][a['bufferView']]
        ct = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}[a['componentType']]
        n = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[a['type']]
        o = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
        arr = np.frombuffer(b, ct, a['count'] * n, o)
        return arr.reshape(a['count'], n) if n > 1 else arr
    p = j['meshes'][0]['primitives'][0]; A = p['attributes']
    img = j['images'][0]; bv = j['bufferViews'][img['bufferView']]
    tex = Image.open(__import__('io').BytesIO(b[bv.get('byteOffset', 0):bv.get('byteOffset', 0) + bv['byteLength']])).convert('RGB')
    names = [j['nodes'][n]['name'].replace('mixamorig:', '') for n in j['skins'][0]['joints']]
    return dict(pos=acc(A['POSITION']).astype(float), uv=acc(A['TEXCOORD_0']).astype(float),
                nrm=acc(A['NORMAL']).astype(float) if 'NORMAL' in A else np.zeros_like(acc(A['POSITION']).astype(float)),
                jt=acc(A['JOINTS_0']).astype(int), w=acc(A['WEIGHTS_0']).astype(float),
                idx=acc(p['indices']).astype(int).reshape(-1, 3), tex=np.asarray(tex), names=names)

SKINGROUPS = ('Head', 'Neck', 'Hand', 'ForeArm', 'Arm', 'Shoulder', 'Spine2', 'Spine1')

def joint_weights(M):
    """per vertex weight per joint name group"""
    nv = len(M['pos']); out = {}
    names = M['names']
    for k in range(4):
        for v in range(nv):
            pass
    return out

def build(M, gender, head_ref=None, all_head=False):
    pos, uv, jt, w, idx, tex, names = M['pos'], M['uv'], M['jt'], M['w'], M['idx'], M['tex'], M['names']
    nrm = M.get('nrm', np.zeros_like(pos))
    th, tw = tex.shape[:2]
    texf = tex.astype(float) / 255
    tex_s = np.stack([ndimage.gaussian_filter(texf[..., i], 4) for i in range(3)], -1)   # blurred copy: hairlines and soft edges
    SH, SW = th, tw          # the mask has the texture's size (same UVs)
    def grp(n):
        if n == 'Head': return 0
        if n == 'Neck': return 1
        if 'Hand' in n: return 2
        if 'ForeArm' in n: return 3
        if n.endswith('Arm'): return 4
        if 'Shoulder' in n: return 5
        if n in ('Spine2', 'Spine1'): return 6
        if 'UpLeg' in n: return 7
        if n.endswith('Leg'): return 8
        return 9
    jg = np.array([grp(n) for n in names])
    # per-vertex group weights
    nv = len(pos); gw = np.zeros((nv, 10))
    for k in range(4):
        np.add.at(gw, (np.arange(nv), jg[jt[:, k]]), w[:, k])
    skin = np.zeros((SH, SW), np.float32); hair = np.zeros((SH, SW), np.float32); cover = np.zeros((SH, SW), bool)
    posmap = np.full((SH, SW, 3), np.nan, np.float32)   # v4: 3D position per texel, for the female back-hairline cleanup
    hsv_cache = None
    if head_ref is None:
        hd = pos[gw[:, 0] > 0.5]
        head_top, head_bot = hd[:, 1].max(), hd[:, 1].min()
    else:
        head_top, head_bot = head_ref      # eyelid patches: the head of the body they belong to
    P = gender_params(gender, head_top, head_bot, eyelid=head_ref is not None)
    samples_skin = []; samples_hair = []
    for t, (a, b, c) in enumerate(idx):
        g = (gw[a] + gw[b] + gw[c]) / 3
        cy = (pos[a, 1] + pos[b, 1] + pos[c, 1]) / 3
        ishead = (g[0] + g[1] > 0.5) or all_head
        isskin = (g[0] + g[1] + g[2] + g[3] + g[4] + g[7] + g[8] > 0.5) or (P['chest_skin'] and cy > P['chest_y'] and (g[6] + g[5] + g[1]) > 0.4)
        cand = ishead or isskin
        us = uv[[a, b, c], 0] * SW; vs = uv[[a, b, c], 1] * SH
        x0, x1 = int(np.floor(us.min())), int(np.ceil(us.max())); y0, y1 = int(np.floor(vs.min())), int(np.ceil(vs.max()))
        x0 = max(x0, 0); y0 = max(y0, 0); x1 = min(x1, SW - 1); y1 = min(y1, SH - 1)
        if x1 < x0 or y1 < y0: continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + .5, np.arange(y0, y1 + 1) + .5)
        d = (vs[1] - vs[2]) * (us[0] - us[2]) + (us[2] - us[1]) * (vs[0] - vs[2])
        if abs(d) < 1e-9: continue
        l0 = ((vs[1] - vs[2]) * (gx - us[2]) + (us[2] - us[1]) * (gy - vs[2])) / d
        l1 = ((vs[2] - vs[0]) * (gx - us[2]) + (us[0] - us[2]) * (gy - vs[2])) / d
        l2 = 1 - l0 - l1
        m = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)   # a little conservative overdraw closes cracks
        if not m.any(): continue
        X = (l0[..., None] * pos[a] + l1[..., None] * pos[b] + l2[..., None] * pos[c])
        N = (l0[..., None] * nrm[a] + l1[..., None] * nrm[b] + l2[..., None] * nrm[c])   # v5: per-texel normal (female inner strand vs forehead)
        sub = posmap[y0:y1 + 1, x0:x1 + 1]; sub[m] = X[m]
        if not cand:
            cover[y0:y1 + 1, x0:x1 + 1] |= m          # not skin or hair: value stays 0, but the texels are owned by this triangle
            continue
        px = np.clip(gx.astype(int), 0, SW - 1); py = np.clip(gy.astype(int), 0, SH - 1)
        col = tex[py, px].astype(float) / 255
        cs = tex_s[py, px]
        smx = cs.max(-1); smn = cs.min(-1); sdl = np.maximum(smx - smn, 1e-6)
        hs = np.where(smx == cs[..., 0], ((cs[..., 1] - cs[..., 2]) / sdl) % 6, np.where(smx == cs[..., 1], (cs[..., 2] - cs[..., 0]) / sdl + 2, (cs[..., 0] - cs[..., 1]) / sdl + 4)) * 60
        lums = cs @ np.array([0.2126, 0.7152, 0.0722])
        mx = col.max(-1); mn = col.min(-1); v = mx; s = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
        r, gg, bb = col[..., 0], col[..., 1], col[..., 2]
        dl = np.maximum(mx - mn, 1e-6)
        h = np.where(mx == r, ((gg - bb) / dl) % 6, np.where(mx == gg, (bb - r) / dl + 2, (r - gg) / dl + 4)) / 6.0
        hdeg = h * 360
        lum = 0.2126 * r + 0.7152 * gg + 0.0722 * bb
        isskin_c = (hdeg < P['skin_hue_max']) & (s > P['skin_s_min']) & (s < P['skin_s_max']) & (v > P['skin_v_min']) & (v < 0.99)
        ishair_c = np.zeros_like(isskin_c)
        if ishead:
            ishair_c = P['hair_test'](hdeg, s, v, lum, X, head_top, head_bot, hs, lums, N)
            isskin_c = (isskin_c | P['skin_geo'](hdeg, s, v, lum, X, head_top, head_bot)) & ~ishair_c & P['skin_pos_ok'](X, head_top, head_bot, g) & ~P.get('skin_veto', lambda *a: False)(hdeg, s, v, lum, X)
        elif isskin:
            isskin_c = (isskin_c & P['body_skin_ok'](X, g, cy) & (s > P['body_s_min'])) | P['body_skin_geo'](hdeg, s, v, lum, X, g)
        mm = m
        sk = mm & isskin_c; hr = mm & ishair_c
        sub = skin[y0:y1 + 1, x0:x1 + 1]; sub[sk] = 1
        sub = hair[y0:y1 + 1, x0:x1 + 1]; sub[hr] = 1
        cover[y0:y1 + 1, x0:x1 + 1] |= mm
        if sk.any(): samples_skin.append(col[sk])
        if hr.any(): samples_hair.append(col[hr])
    if gender == 'f' and head_ref is None:
        # v4: smooth the back hairline. Per-triangle colour thresholds left teeth along the bun
        # underside / nape boundary. Majority cleanup inside the back band only, plus a smooth
        # geometric hairline (centre y1.505 rising to the sides) claiming stray skin above it.
        # Skin<->hair flips only: eyes/brows/lips/clothes (neither class) are never touched.
        sk = skin > 0.5; hr = hair > 0.5
        Xp, Yp, Zp = posmap[..., 0], posmap[..., 1], posmap[..., 2]
        region = cover & (Zp < -0.025) & (np.abs(Xp) < 0.105) & (Yp > 1.46) & (Yp < 1.62)
        for _ in range(5):
            sf = ndimage.uniform_filter(sk.astype(np.float32), 15)
            hf = ndimage.uniform_filter(hr.astype(np.float32), 15)
            a = region & sk & (hf > 0.58); b = region & hr & (sf > 0.58)
            sk = (sk & ~a) | b; hr = (hr & ~b) | a
        # v4: pale unmasked island on the back shoulder (sat 0.14, below body_s_min) showed as a
        # white speck on Ebony; fill neither-class texels surrounded by skin in the back band.
        sf = ndimage.uniform_filter(sk.astype(np.float32), 15)
        fill = cover & (Zp < -0.025) & (np.abs(Xp) < 0.105) & (Yp > 1.40) & (Yp < 1.62) & ~sk & ~hr & (sf > 0.6)
        sk = sk | fill
        line = 1.505 + 1.9 * np.maximum(0, np.abs(Xp) - 0.04)
        a = cover & (Zp < -0.03) & (np.abs(Xp) < 0.095) & (Yp > line + 0.003) & (Yp < 1.63) & sk
        sk = sk & ~a; hr = hr | a
        # v5: side hair/ear majority cleanup. Hair-shell texels hue 23-28 fell between the earhair/
        # side_low hue gates and the skin test (dark notches in blond, ragged ear blob), and cheek
        # teeth survived as hair islands. Skin<->hair flips only; ear core (hue < 23, large) survives.
        region = cover & (np.abs(Xp) > 0.04) & (Yp > 1.52) & (Yp < 1.63) & (Zp > -0.05) & (Zp < 0.055)
        for _ in range(5):
            sf = ndimage.uniform_filter(sk.astype(np.float32), 15)
            hf = ndimage.uniform_filter(hr.astype(np.float32), 15)
            a = region & sk & (hf > 0.58); b = region & hr & (sf > 0.58)
            sk = (sk & ~a) | b; hr = (hr & ~b) | a
        skin = sk.astype(np.float32); hair = hr.astype(np.float32)
    skinref = np.concatenate(samples_skin).mean(0) if samples_skin else np.zeros(3)
    hairpx = np.concatenate(samples_hair) if samples_hair else np.zeros((1, 3))
    # soften: a 1 texel blur inside the covered area, then fill uncovered space from the nearest covered texel.
    # The blur is cover-normalized: uncovered texels must not dilute the last covered texel at a UV-island
    # edge (that left a 191/255 valley along every chart seam = pale crack lines on dark skin).
    idxn = ndimage.distance_transform_edt(~cover, return_distances=False, return_indices=True)
    cover_f = cover.astype(np.float32)
    den = ndimage.gaussian_filter(cover_f, 0.8)
    out = []
    for ch in (skin, hair):
        f_cover = ndimage.gaussian_filter(ch * cover_f, 0.8) / np.maximum(den, 1e-6)
        f_pad = ndimage.gaussian_filter(ch[tuple(idxn)], 0.8)
        out.append(np.clip(np.where(cover, f_cover, f_pad), 0, 1))
    mask = np.zeros((SH, SW, 3), np.uint8)
    mask[..., 0] = (out[0] * 255 + .5).astype(np.uint8); mask[..., 1] = (out[1] * 255 + .5).astype(np.uint8)
    return mask, skinref, hairpx, cover

def gender_params(gender, head_top, head_bot, eyelid=False):
    hh = head_top - head_bot
    # eye line, measured on front previews of both heads (fraction of the head height below the top)
    eye_y = head_top - (0.37 if gender == 'm' else 0.39) * hh
    everywhere = lambda X, *a: np.ones(X.shape[:-1], bool)
    if gender == 'm':
        def hair_test(h, s, v, lum, X, ht, hb, hs, lums, N=None):
            dark = (lum < 0.20) | (lums < 0.20)      # lums: blurred, so soft hairline edges and sideburns count
            # keep eyes, lashes, nostrils and the mouth line: no hair on the face front below the brows
            face = (X[..., 2] > 0.02) & (np.abs(X[..., 0]) < 0.058) & (X[..., 1] < eye_y + 0.009) & (X[..., 1] > hb)
            # ears: their inner shadows are dark skin
            # ears (measured: |x| > 0.085, z -0.037..-0.003, y 1.585..1.646): their inner shadows are dark skin
            ear = (np.abs(X[..., 0]) > 0.085) & (X[..., 2] > -0.05) & (X[..., 2] < 0.012) & (X[..., 1] < 1.65) & (X[..., 1] > eye_y - 0.085)   # v3: ear top is y1.646; above it is hair
            backneck = (X[..., 2] < -0.03) & (X[..., 1] < 1.56) & (np.abs(X[..., 0]) < 0.08)   # v2: neck shadow below hairline was patchy hair
            ear2 = (np.abs(X[..., 0]) > 0.086) & (X[..., 2] > -0.05) & (X[..., 2] < 0.025) & (X[..., 1] < 1.65) & (X[..., 1] > eye_y - 0.09)   # v3: hair shell |x| 0.078-0.083, ear protrudes past 0.088
            sideburn = (np.abs(X[..., 0]) > 0.07) & (X[..., 1] > eye_y + 0.01) & (X[..., 1] < eye_y + 0.09) & (X[..., 2] > -0.03) & (X[..., 2] < 0.04) & (lum < 0.35)
            # v3: dark hair above/in front of the ear was claimed as skin by the ear box (or left
            # unmasked), leaving a black patch in blond hair. Dark side-head texels above y1.61 are
            # hair; only the protruding ear itself (|x| > 0.085, below y1.65) is protected.
            sidepatch = (np.abs(X[..., 0]) > 0.045) & (X[..., 1] > 1.63) & (X[..., 2] > -0.065) & (X[..., 2] < 0.05) & (lum < 0.17) & ~((np.abs(X[..., 0]) > 0.085) & (X[..., 1] < 1.65))
            ear3 = (np.abs(X[..., 0]) > 0.079) & (X[..., 2] > -0.05) & (X[..., 2] < 0.025) & (X[..., 1] < 1.65) & (X[..., 1] > eye_y - 0.09) & (h < 20) & (s > 0.40) & (lum > 0.14) & (not eyelid)   # v4: recessed inner ear (|x| 0.081-0.084, hue 5-16, sat ~0.6) was neither skin nor hair: pale/red speck in Ebony ear. Body only: eyelid patches share head coords
            brow = (X[..., 2] > 0.05) & (np.abs(X[..., 0]) > 0.012) & (np.abs(X[..., 0]) < 0.058) & (X[..., 1] > 1.670) & (X[..., 1] < 1.694) & (lum < 0.32)   # v5: brow texels lum ~0.20 passed skin test -> orange dots in blond; brows follow hair colour. Forehead skin lum > 0.32 stays skin
            return ((((dark | sideburn) & ~face) | sidepatch) & ~ear & ~ear2 & ~ear3 & ~backneck & (X[..., 1] > 1.515)) | brow   # sidepatch overrides face box: recessed scalp beside temple
        def skin_pos_ok(X, ht, hb, g):
            # below y 1.503 the mesh is the tunic collar, except the front of the neck inside the V of the collar
            return (X[..., 1] > 1.503) | ((X[..., 2] > 0.0) & (np.abs(X[..., 0]) < 0.062))
        def body_skin_ok(X, g, cy):
            # v3: whole exposed arm. The old |x| > 0.52 gate left the exposed upper arm
            # (x 0.40-0.49, past the white sleeve) and proximal forearm uncustomised, so the
            # arm changed colour mid-forearm. The white sleeve is excluded by colour
            # (sat ~0.04 < body_s_min); exposed arm skin is hue ~18, sat ~0.40.
            # Sleeve ends at |x| ~0.40 in bind pose; gate there so painted sleeve spots
            # inside it cannot speckle. Legs are pale trousers + boots (clothing), never skin.
            if g[7] + g[8] > 0.5: return np.zeros(X.shape[:-1], bool)
            return np.abs(X[..., 0]) > 0.39
        def body_skin_geo(h, s, v, lum, X, g):
            # v5: painted sleeve hem is diagonal, ending |x| ~0.37 on back/underside inside the
            # |x| > 0.39 gate -> pale skin strip at hem. Sat floor protects cream sleeve (sat ~0.16).
            hem = (np.abs(X[..., 0]) > 0.355) & (np.abs(X[..., 0]) < 0.43) & (X[..., 1] > 1.32) & (X[..., 1] < 1.45) & (h < 26) & (s > 0.24) & (s < 0.62)
            # v5: past the hem it is pure skin; hue ~23-24 highlights failed skin_hue_max -> pale forearm specks
            arm = (np.abs(X[..., 0]) > 0.44) & (X[..., 1] > 1.30) & (X[..., 1] < 1.46)
            return hem | arm
        def skin_geo_m(h, s, v, lum, X, ht, hb):
            # v2: painted specular highlights on nose/brow/chin (v > 0.70) and the red-dark ears
            # (sat > 0.58) failed the colour test, leaving pale/red patches on dark skin; the back
            # neck below the hairline was half hair. Geometry identifies all three; eyes/brows/lips
            # are boxed out so their detail survives.
            jaw = (X[..., 1] < eye_y - 0.06) & (X[..., 2] > -0.035) & (h < 40) & (s > 0.04) & (v < 0.70) & (lum > 0.10)   # v3: was claiming the orange back collar (z < -0.04) as skin, patching it dark
            eyes = (X[..., 2] > 0.06) & (np.abs(X[..., 0]) > 0.015) & (np.abs(X[..., 0]) < 0.05) & (X[..., 1] > eye_y - 0.02) & (X[..., 1] < eye_y + 0.025)
            brows = (X[..., 2] > 0.05) & (np.abs(X[..., 0]) > 0.012) & (np.abs(X[..., 0]) < 0.058) & (X[..., 1] > eye_y + 0.02) & (X[..., 1] < eye_y + 0.05) & (lum < 0.3)
            lips = (X[..., 2] > 0.06) & (np.abs(X[..., 0]) < 0.032) & (X[..., 1] > hb + 0.041) & (X[..., 1] < hb + 0.059)   # v5: old box reached y1.601, overlapping nose underside -> red nose dot unclaimed; actual lips y1.547-1.565
            face = (X[..., 2] > 0.02) & (np.abs(X[..., 0]) < 0.075) & (X[..., 1] < eye_y + 0.055) & (X[..., 1] > hb) & (lum > 0.08) & (h < 45) & ~eyes & ~brows & ~lips
            ear = (np.abs(X[..., 0]) > 0.084) & (X[..., 2] > -0.05) & (X[..., 2] < 0.025) & (X[..., 1] < 1.65) & (X[..., 1] > eye_y - 0.09) & (lum > 0.16)   # v3: ear skin lum ~0.35+; darker side texels are hair
            innerear = (np.abs(X[..., 0]) > 0.079) & (X[..., 2] > -0.05) & (X[..., 2] < 0.025) & (X[..., 1] < 1.65) & (X[..., 1] > eye_y - 0.09) & (h < 20) & (s > 0.40) & (lum > 0.14) & (not eyelid)   # v4: inner-ear recess, sat too high for the colour test
            backneck = (X[..., 2] < -0.03) & (X[..., 1] > 1.49) & (X[..., 1] < 1.60) & (np.abs(X[..., 0]) < 0.08) & (s < 0.62) & (h < 28) & (lum > 0.18)   # v5: cap was y1.565, speck cluster at y1.565-1.582 hue 22-26 fell above it; collar sat ~0.77 stays clothing, hair wins via ~ishair_c
            sideneck = (np.abs(X[..., 0]) > 0.06) & (np.abs(X[..., 0]) < 0.085) & (X[..., 2] > -0.05) & (X[..., 2] < 0.0) & (X[..., 1] > 1.56) & (X[..., 1] < 1.61) & (h < 23) & (s < 0.70) & (lum > 0.25) & (lum < 0.5)   # v5: side-neck speck sat 0.59-0.66 failed every rule
            lid = (X[..., 2] > 0.06) & (np.abs(X[..., 0]) > 0.01) & (np.abs(X[..., 0]) < 0.05) & (X[..., 1] > 1.628) & (X[..., 1] < 1.655) & (s > 0.35) & (lum > 0.13) & (h < 30)   # v5: eyelid crease sat ~0.59 inside eyes box -> red patch; sat/lum exclude sclera/iris
            lipwrap = (X[..., 2] > 0.06) & (np.abs(X[..., 0]) < 0.025) & (X[..., 1] > 1.545) & (X[..., 1] < 1.565) & ((h > 340) | (h < 10)) & (s > 0.3) & (lum > 0.3)   # v5: lip highlights hue ~359 wrap past h<40 -> pink dots
            return jaw | face | ear | innerear | backneck | sideneck | lid | lipwrap
        def skin_veto_m(h, s, v, lum, X):
            # v5: actual eyeball y1.632-1.638 sits below the eyes exclusion box (eye_y overestimated),
            # so sclera/iris were skin-claimed and recoloured. Eyes stay natural on every skin tone,
            # body and eyelid patches alike (blink consistency).
            eye = (X[..., 2] > 0.06) & (np.abs(X[..., 0]) > 0.01) & (np.abs(X[..., 0]) < 0.05) & (X[..., 1] > 1.628) & (X[..., 1] < 1.655)
            return eye & (((s < 0.28) & (lum > 0.18)) | (lum < 0.13))
        return dict(skin_hue_max=23, skin_s_min=0.14, skin_s_max=0.58, skin_v_min=0.18, hair_test=hair_test, skin_geo=skin_geo_m,
                    skin_pos_ok=skin_pos_ok, body_skin_ok=body_skin_ok, body_skin_geo=body_skin_geo, body_s_min=0.14, chest_skin=False, chest_y=9, skin_veto=skin_veto_m)
    nape_y = hb_nape = head_bot + 0.08
    def hair_test(h, s, v, lum, X, ht, hb, hs, lums, N=None):
        front = X[..., 2] > 0.03
        above = (X[..., 1] > eye_y + 0.04) & ~front                          # crown and scalp patch that don't face front
        behind = (X[..., 2] < -0.02) & ((X[..., 1] > nape_y) | ((h > 31) & (s > 0.22) & (X[..., 1] > 1.505)))   # back of head, bun, tail
        locks = (h > 33) & (s > 0.25) & (np.abs(X[..., 0]) > 0.07) & (X[..., 2] > -0.02) & (X[..., 1] > eye_y - 0.12)
        blond2 = (h > 38) & (s > 0.28) & (X[..., 1] > eye_y - 0.14)           # strands hanging beside the face
        hairline = (hs >= 30) & (X[..., 1] > eye_y + 0.005)                    # blurred hue: the painted hairline, fringe included
        lower_face = front & (np.abs(X[..., 0]) < 0.06) & (X[..., 1] < eye_y + 0.005) & (X[..., 1] > hb)   # eyes, nose, mouth, chin
        ear = (np.abs(X[..., 0]) > 0.082) & (X[..., 2] > -0.04) & (X[..., 2] < 0.04) & (X[..., 1] < eye_y) & (X[..., 1] > eye_y - 0.07) & (h < 25)   # v3: ear skin hue ~21, hair shell hue 28-33; veto only true ear. Hair shell |x| 0.06-0.08, ear protrudes past 0.085
        # v2: the long side strands are painted hue 25-29 (between face skin ~19 and crown hair ~36),
        # so every hue branch above missed them and the skin test claimed them (strand recoloured as skin).
        # They sit in front of the ear plane (z > 0.04; ear z < 0.04) beside the cheek: geometry separates them.
        strand = (((np.abs(X[..., 0]) > 0.06) & (X[..., 2] > 0.03) & (X[..., 2] < 0.07)) | ((np.abs(X[..., 0]) > 0.068) & (X[..., 2] >= 0.07) & (X[..., 2] < 0.13))) & (X[..., 1] > 1.43) & (X[..., 1] < eye_y + 0.02) & (h > 14) & (s > 0.10)
        # v2: bun underside / hair tail below the nape line is dark and saturated (lum 0.33-0.46, sat 0.43-0.51)
        # where the neck below it is pale (lum ~0.63, sat ~0.36): classify the tail as hair, uniformly.
        tail = (X[..., 2] < -0.03) & (X[..., 1] > 1.505) & (X[..., 1] < nape_y + 0.02) & (np.abs(X[..., 0]) < 0.095) & (s > 0.33) & (lum < 0.56)   # v3: pale bun underside texels (sat 0.35, lum 0.5) were skin-claimed, jagged hairline; neck lum ~0.63
        # v2: crown/temple patches painted skin-hue left dark speckles in blond hair; above the hairline
        # everything that is not the forehead front is hair, whatever its painted hue.
        crown = (X[..., 1] > eye_y + 0.028) & ((X[..., 2] < 0.085) | (np.abs(X[..., 0]) > 0.045))
        temple = (X[..., 1] > eye_y - 0.015) & (np.abs(X[..., 0]) > 0.05) & (X[..., 2] > -0.02) & (h > 24) & (s > 0.25)
        sidehair = (np.abs(X[..., 0]) > 0.068) & (X[..., 1] > eye_y - 0.01) & (X[..., 1] < eye_y + 0.05) & (X[..., 2] > -0.05) & (X[..., 2] < 0.05) & (h > 20) & (s > 0.2)
        # v3: hair shell above/behind the ear (y 1.54-1.62, z -0.045..0.035) is painted hue 28-33,
        # between ear skin (~22) and crown hair (~36); no branch claimed it, skin test did -> dark
        # Ebony patch in blond hair around the ear. Hue > 26.5 separates it from the ear itself.
        side_low = (np.abs(X[..., 0]) > 0.055) & (X[..., 1] > 1.50) & (X[..., 1] < eye_y + 0.005) & (X[..., 2] > -0.025) & (X[..., 2] < 0.045) & (h > 25) & (s > 0.25)
        strand2 = (np.abs(X[..., 0]) > 0.050) & (np.abs(X[..., 0]) < 0.075) & (X[..., 2] >= 0.045) & (X[..., 2] < 0.10) & (X[..., 1] > 1.47) & (X[..., 1] < eye_y) & (h > (25 if eyelid else 20)) & (s > 0.25)   # v4: strand tip texels hue ~23 were skin-claimed (dark speck at strand edge)
        # v4 body-only (eyelid patches share head coords and must keep the v3 classification):
        # outer strand shell |x| up to 0.089 sat outside every strand box (z > 0.04 excludes the
        # ear), and the strand/side-hair seam at z ~0.029, hue ~22.
        strand_outer = (np.abs(X[..., 0]) > 0.072) & (X[..., 2] > 0.04) & (X[..., 2] < 0.13) & (X[..., 1] > 1.43) & (X[..., 1] < eye_y + 0.02) & (h > 10) & (s > 0.05)
        side_edge = (np.abs(X[..., 0]) > 0.065) & (np.abs(X[..., 0]) < 0.082) & (X[..., 2] > 0.02) & (X[..., 2] < 0.045) & (X[..., 1] > 1.53) & (X[..., 1] < eye_y) & (h > 19) & (s > 0.25)
        if eyelid:
            strand_outer = np.zeros(X.shape[:-1], bool); side_edge = np.zeros(X.shape[:-1], bool)
        backlow = (X[..., 2] < -0.035) & (np.abs(X[..., 0]) < 0.09) & (X[..., 1] > 1.505) & (X[..., 1] < nape_y) & (h > 24) & (s > 0.38) & (lum < 0.52)
        # v5: inner shell of the front strand (x 0.034-0.060, z 0.103-0.120) was skin-claimed -> dark
        # strand with blond tip. Colour/geometry match forehead; the surface normal separates them
        # (strand inner shell faces inward, nx*sign(x) < -0.25; forehead nx > 0). Body only.
        if N is None or eyelid:
            inner_strand = np.zeros(X.shape[:-1], bool)
        else:
            inner_strand = (np.abs(X[..., 0]) > 0.015) & (np.abs(X[..., 0]) < 0.09) & (X[..., 2] > 0.08) & (X[..., 1] > 1.53) & (X[..., 1] < 1.66) & (N[..., 0] * np.sign(X[..., 0]) < -0.25) & (h > 14) & (s > 0.12)
        # v5: blond teeth on the -x cheek: strand rules tuned for the +x long strand claimed cheek
        # surface (hue ~21.8, skin-like) on the side with no strand. -x only; +x strand untouched.
        cheek = (X[..., 0] < -0.04) & (np.abs(X[..., 0]) < 0.065) & (X[..., 2] > 0.03) & (X[..., 2] < 0.085) & (X[..., 1] > 1.52) & (X[..., 1] < 1.60) & (h < 28)
        earhair = (np.abs(X[..., 0]) > 0.04) & (X[..., 1] > eye_y - 0.08) & (X[..., 1] < eye_y + 0.02) & (X[..., 2] > -0.05) & (X[..., 2] < 0.04) & (h > 24) & (s > 0.22)
        return (((above | behind | locks | blond2 | hairline | strand | tail | crown | temple | sidehair | side_low | backlow) & ~lower_face | earhair | strand2 | strand_outer | side_edge | inner_strand) & ~ear) & ~cheek   # earhair/inner_strand override lower_face
    def skin_geo(h, s, v, lum, X, ht, hb):
        # the forehead / face front is shaded by the hair and its colour is off: it is skin whatever it looks like,
        # except the dark details (eyes, lashes, brows, mouth line)
        face = (X[..., 2] > 0.02) & (np.abs(X[..., 0]) < 0.075) & (X[..., 1] < eye_y + 0.04) & (X[..., 1] > hb)
        lipwrap = (X[..., 2] > 0.06) & (np.abs(X[..., 0]) < 0.025) & (X[..., 1] > 1.50) & (X[..., 1] < 1.53) & ((h > 340) | (h < 10)) & (s > 0.3) & (lum > 0.3)   # v5: lip hue wrap, as male
        return (face & (lum > 0.17) & (h < 40)) | lipwrap
    def skin_veto_f(h, s, v, lum, X):
        # v5: sclera/iris stay natural on every skin tone (as male); eyelid patches share the box.
        eye = (X[..., 2] > 0.06) & (np.abs(X[..., 0]) > 0.01) & (np.abs(X[..., 0]) < 0.05) & (X[..., 1] > 1.565) & (X[..., 1] < 1.600)
        brow = (X[..., 2] > 0.05) & (np.abs(X[..., 0]) > 0.012) & (np.abs(X[..., 0]) < 0.055) & (X[..., 1] > 1.585) & (X[..., 1] < 1.630) & (lum < 0.42)   # v5: brows/lid crease stay natural (hair-claiming them paints blond/black bars; skin-claiming gave orange patches)
        return (eye & (((s < 0.28) & (lum > 0.18)) | (lum < 0.13))) | brow
    def female_body_skin_ok(X, g, cy):
        # v2: exposed chest/back/shoulders run down to the shirt edge (~y 1.35 front, V back to ~1.38);
        # the old y > 1.375 gate + sat > 0.22 left a pale uncustomised strip above the shirt and most of
        # the upper back. The white shirt (sat ~0.10) is still excluded by body_s_min; the brown front
        # lacing (centre, proud of the chest, below the shirt edge) is excluded geometrically.
        chest = (g[6] + g[5] + g[1] > 0.35) & (((np.abs(X[..., 0]) < 0.15) & (X[..., 1] > 1.315)) | ((np.abs(X[..., 0]) < 0.19) & (X[..., 1] > 1.39))) & ((X[..., 2] > 0.025) | (X[..., 2] < -0.025) | (X[..., 1] > 1.42)) & ~((np.abs(X[..., 0]) < 0.03) & (X[..., 2] > 0.06) & (X[..., 1] < 1.355)) & ~((np.abs(X[..., 0]) < 0.028) & (X[..., 2] < -0.05) & (X[..., 1] < 1.365))
        chest = chest & ~((np.abs(X[..., 0]) > 0.105) & (X[..., 1] < 1.405) & (X[..., 2] < -0.02))   # v3: back-armpit shirt dirt (sat ~0.17) speckled dark
        if g[7] + g[8] > 0.5: return np.zeros(X.shape[:-1], bool)   # legs are trousers/boots, never skin
        return (g[2] > 0.5) | chest
    def female_body_skin_geo(h, s, v, lum, X, g):
        # v3: exposed distal forearm past the diagonal 3/4 cuff (|x| ~0.46 back / ~0.54 front) was
        # never claimed (old |x| > 0.64 gate is past the whole forearm), leaving a pale wrist band
        # before the dark hand. Strict colour separates skin (hue ~22, sat ~0.36) from sleeve dirt
        # (hue ~30, sat ~0.22); past |x| 0.54 it is pure skin on every side, claimed geometrically.
        forearm = (g[3] > 0.3) & (np.abs(X[..., 0]) > 0.44) & (h < 28) & (s > 0.24) & (s < 0.62) & (v > 0.18) & (v < 0.99)
        wrist = ((g[3] + g[2]) > 0.3) & (np.abs(X[..., 0]) > 0.54) & (s > 0.18)   # v5: ungated wrist claimed low-sat cuff-edge texels -> white specks recoloured
        return forearm | wrist
    return dict(skin_hue_max=33, skin_s_min=0.12, skin_s_max=0.62, skin_v_min=0.18, hair_test=hair_test, skin_geo=skin_geo,
                skin_pos_ok=everywhere, body_s_min=0.16,
                body_skin_ok=female_body_skin_ok, body_skin_geo=female_body_skin_geo,
                chest_skin=True, chest_y=1.30, skin_veto=skin_veto_f)

if __name__ == '__main__':
    models, outdir = sys.argv[1], sys.argv[2]
    os.makedirs(outdir, exist_ok=True)
    for g in 'mf':
        M = load_glb(os.path.join(models, f'player_{g}.glb'))
        mask, skinref, hairpx, cover = build(M, g)
        Image.fromarray(mask).save(os.path.join(outdir, f'tremor_body_mask_{g}.png'))
        hl = 0.2126 * hairpx[:, 0] + 0.7152 * hairpx[:, 1] + 0.0722 * hairpx[:, 2]
        print(g, 'SKINREF %.4f %.4f %.4f' % tuple(skinref), 'HAIRREF(mean colour) %.4f %.4f %.4f' % tuple(hairpx.mean(0)), 'hair luma %.4f' % hl.mean())
        # eyelid patches: same rules, with the head of this body as reference, every triangle counts as head
        gwh = np.zeros(len(M['pos']))
        for k in range(4):
            gwh += np.where(np.array([n == 'Head' for n in M['names']])[M['jt'][:, k]], M['w'][:, k], 0)
        hv = M['pos'][gwh > 0.5]; ref = (hv[:, 1].max(), hv[:, 1].min())
        for stage in (1, 2):
            P = load_glb(os.path.join(models, f'eyelids{stage}_{g}.glb'))
            pm, _, _, _ = build(P, g, head_ref=ref, all_head=True)
            Image.fromarray(pm).save(os.path.join(outdir, f'tremor_eyelid_mask_{stage}_{g}.png'))
            print('  eyelids%d_%s mask %dx%d' % (stage, g, pm.shape[1], pm.shape[0]))
