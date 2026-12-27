#!/usr/bin/env python3
"""A new face for wizard_f.glb (the witch: Sarzac, Omar, Iselle), 2026-12-27.
   python3 glam_wizard_face.py ../../models/wizard_f_plain.glb ../../../models/wizard_f.glb [preview.png]     (the input is what fix_wizard_face.py made)
fix_wizard_face.py gave her a clean but plain face. This keeps that mesh, reshapes it a little (slimmer jaw, finer nose, larger
eyes, fuller lips, higher cheekbones) and paints a new texture for it, seen straight from the front: skin, brows, eyes with
liner and lashes, lips: natural make-up, not a doll's. Also richer hair strands. Body, hat, skeleton and animations are untouched."""
import os, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter as G, distance_transform_edt
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '../monsters'))
from glbkit import Glb, pose

XC, YC, SPAN, S = .0028, 1.69, .17, 2048          # the painted square, metres in the bind pose; painted at S, stored at S/2
EX, EY = .0296, 1.7035                             # eye centre (from the middle), its height
MY, NY = 1.6428, 1.671                             # mouth line, tip of the nose
Q = S / SPAN
yy, xx = np.mgrid[:S, :S]; px = (xx + .5) / Q - SPAN / 2; py = YC + SPAN / 2 - (yy + .5) / Q; ax = np.abs(px)
sm = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
g2 = lambda x, y, sx, sy: np.exp(-(x / sx) ** 2 - (y / sy) ** 2)


def bake(V, U, T, tex):
    """the old texture seen from the front"""
    H, W = tex.shape[:2]; out = np.zeros((S, S, 3)); zb = np.full((S, S), -9.)
    P = np.stack([(V[:, 0] - XC + SPAN / 2) * Q, (YC + SPAN / 2 - V[:, 1]) * Q], 1)
    for t in T:
        p = P[t]; x0, y0 = np.maximum(np.floor(p.min(0)).astype(int), 0); x1, y1 = np.minimum(np.ceil(p.max(0)).astype(int), S - 1)
        d = (p[1, 0]-p[0, 0])*(p[2, 1]-p[0, 1]) - (p[2, 0]-p[0, 0])*(p[1, 1]-p[0, 1])
        if x1 < x0 or y1 < y0 or abs(d) < 1e-9: continue
        Y, X = np.mgrid[y0:y1+1, x0:x1+1]; X = X + .5; Y = Y + .5
        b = ((X-p[0, 0])*(p[2, 1]-p[0, 1]) - (p[2, 0]-p[0, 0])*(Y-p[0, 1])) / d; c = ((p[1, 0]-p[0, 0])*(Y-p[0, 1]) - (X-p[0, 0])*(p[1, 1]-p[0, 1])) / d; a = 1 - b - c
        z = a*V[t[0], 2] + b*V[t[1], 2] + c*V[t[2], 2]; k = (a >= -.01) & (b >= -.01) & (c >= -.01) & (z > zb[y0:y1+1, x0:x1+1])
        if not k.any(): continue
        q = np.stack([a, b, c], -1)[k] @ U[t]; out[Y[k].astype(int), X[k].astype(int)] = tex[(q[:, 1] * H).astype(int) % H, (q[:, 0] * W).astype(int) % W]; zb[Y[k].astype(int), X[k].astype(int)] = z[k]
    i = distance_transform_edt(zb < -8, return_distances=False, return_indices=True); return out[i[0], i[1]], zb


def poly(P, blur=1.2):
    """soft mask of a closed shape given in metres from the middle of the face (x to her left, y up from YC)"""
    im = Image.new('L', (S, S)); ImageDraw.Draw(im).polygon([((x + SPAN / 2) * Q, (SPAN / 2 - y) * Q) for x, y in P], fill=255); return G(np.asarray(im, float) / 255, blur)


def curve(K, n=60):
    """smooth curve through control points (Catmull-Rom)"""
    K = np.asarray(K, float); K = np.vstack([2*K[0]-K[1], K, 2*K[-1]-K[-2]]); o = []
    for i in range(1, len(K) - 2):
        t = np.linspace(0, 1, n, endpoint=False)[:, None]; a, b, c, d = K[i-1:i+3]; o.append(.5 * ((2*b) + (c-a)*t + (2*a-5*b+4*c-d)*t**2 + (3*b-a-3*c+d)*t**3))
    return np.vstack(o + [K[-2][None]])


def stroke(C, w, blur=1.0):
    """a line of varying width along C"""
    C = np.asarray(C); w = np.interp(np.linspace(0, 1, len(C)), np.linspace(0, 1, len(w)), w); d = np.gradient(C, axis=0); n = np.stack([-d[:, 1], d[:, 0]], 1); n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    return poly(np.vstack([C + n * w[:, None] / 2, (C - n * w[:, None] / 2)[::-1]]), blur)


def both(m): return np.maximum(m, m[:, ::-1])
def mix(c, col, a): return c * (1 - a[..., None]) + np.asarray(col, float) * a[..., None]


def paint(old, tone):
    r = np.random.default_rng(12); mm = .001; E = EY - YC; M = MY - YC; N = NY - YC; y = py - YC
    low = G(old, (46, 46, 0)); low = (low + low[:, ::-1]) / 2; lum = low @ [.3, .59, .11]; f = np.clip((lum / np.percentile(lum, 70)), .86, 1.06)
    c = np.ones((S, S, 3)) * tone * (1 + (f - 1) * .45)[..., None]
    det = G(old @ [.3, .59, .11], 3); det = (det + det[:, ::-1]) / 2; det = np.clip((det + 8) / (G(det, 60) + 8), .66, 1.20)[..., None] ** np.array([.8, 1.05, 1.1]); keep = 1 - np.maximum(both(G(poly(curve([(EX - .017, E - .002), (EX, E + .020), (EX + .024, E + .012), (EX + .018, E - .007), (EX, E - .009), (EX - .017, E - .002)]), 1), 20)), G(poly(curve([(-.021, M), (0, M + .008), (.021, M), (0, M - .011), (-.021, M)]), 1), 14))
    c *= 1 + (det - 1) * (.62 * keep)[..., None]      # nose, folds and shadows as photographed
    pores = G(r.standard_normal((S, S)), 2.2) - G(r.standard_normal((S, S)), 6) * 2; c *= 1 + .010 * (pores / pores.std())[..., None]; blot = G(r.standard_normal((S, S)), 38); blot /= blot.std(); c *= 1 + (.012 * blot)[..., None] * np.array([.3, 1., 1.])
    # light and shade: contour under the cheekbones and along the jaw, light on the bridge, cheeks, chin and lip bow
    c = mix(c, tone * [.86, .74, .71], .34 * both(G(poly(curve([(.050, .003), (.040, -.016), (.030, -.030), (.040, -.034), (.056, -.018)]) , 1), 34)))
    c = mix(c, tone * [.84, .72, .68], .40 * g2(ax - .0098, y - .004, 3.2*mm, 13*mm) * (y > N - .004)); c = mix(c, tone * [.82, .68, .64], .5 * g2(ax - .0085, y - (N - .0035), 3.4*mm, 2.6*mm))
    c = mix(c, tone * [1.05, 1.03, 1.02], .55 * g2(px, y - .009, 2.4*mm, 14*mm)); c = mix(c, tone * [1.05, 1.03, 1.03], .5 * g2(px, y - N, 2.8*mm, 2.6*mm))
    c = mix(c, tone * [1.06, 1.03, 1.02], .45 * both(G(poly(curve([(.026, -.010), (.040, -.002), (.050, .010), (.042, .000), (.028, -.013)]), 1), 16)))
    c = mix(c, tone * [1.03, 1.01, 1.0], .35 * g2(px, y - (M - .0255), 7*mm, 5*mm)); c = mix(c, tone * [.84, .68, .64], .34 * g2(px, y - (M - .0128), 9*mm, 2.6*mm))
    c = mix(c, tone * [1.0, .78, .75], .30 * g2(ax - .036, y - (E - .0225), 11*mm, 7.5*mm))                         # blush
    c = mix(c, tone * [.62, .36, .32], .80 * g2(ax - .0052, y - (N - .0066), 2.3*mm, 1.15*mm)); c = mix(c, tone * [.80, .62, .58], .5 * g2(px, y - (N - .0082), 3.4*mm, 1.2*mm))   # nostrils
    c = mix(c, tone * [.88, .74, .71], .35 * g2(px, y - (M + .0085), 1.7*mm, 4*mm))                               # philtrum
    # ---- eyes, drawn for +x (her left) and mirrored. Local coordinates: u outward from the eye centre, v up
    eye = lambda P: [(EX + u * mm, E + v * mm) for u, v in P]
    up = curve(eye([(-14.8, -2.5), (-11.8, .1), (-6.3, 3.7), (.5, 5.2), (7.5, 4.9), (13.2, 3.0), (16.2, 2.0)])); lo = curve(eye([(16.2, 2.0), (11.5, -1.9), (4.5, -4.5), (-3.5, -4.9), (-10.5, -3.7), (-14.8, -2.5)]))
    ball = poly(np.vstack([up, lo]), 1.4); U = (ax - EX) / mm; Vv = (y - E) / mm
    sh = np.exp(-((U - 2.5 + Vv * -.25) / 15.5) ** 2) * sm(-1, 5, Vv) * (1 - sm(7.5, 16.5, Vv - .16 * U)); c = mix(c, [112, 76, 72], .50 * sh)                          # shadow to the crease
    c = mix(c, [74, 48, 48], .50 * np.exp(-((U - 13) / 7) ** 2 - ((Vv - 5.6 - .30 * (U - 13)) / 4.0) ** 2)); c = mix(c, [136, 94, 88], .30 * np.exp(-((U - 4) / 14) ** 2 - ((Vv + 7.0) / 2.6) ** 2))
    c = mix(c, [238, 206, 190], .35 * np.exp(-((U - 1) / 6) ** 2 - ((Vv - 9.0) / 1.7) ** 2)); c = mix(c, [250, 226, 212], .30 * np.exp(-((U + 16.6) / 2.6) ** 2 - ((Vv + 1.8) / 2.4) ** 2))
    c = mix(c, [250, 226, 208], .40 * np.exp(-((U - 6) / 11) ** 2 - ((Vv - 17.2 - .1 * U) / 2.2) ** 2))              # light under the brow
    crease = both(stroke(curve(eye([(-11.5, 3.2), (-6, 7.0), (1, 8.7), (8.5, 8.2), (15, 5.6)])), [.2*mm, 1.1*mm, 1.3*mm, 1.1*mm, .3*mm], 3.0)); c = mix(c, [98, 58, 52], .55 * crease)
    w = np.array([206, 196, 191.]) * (1 - .42 * sm(.5, 5.4, Vv) - .16 * sm(9, 16, np.abs(U)))[..., None]; cb = mix(w, [214, 140, 132], .75 * np.exp(-((U + 14.4) / 2.0) ** 2 - ((Vv + 2.3) / 1.8) ** 2))
    ix, iy, R = -.2, .45, 5.75; rr = np.hypot(U - ix, Vv - iy); an = np.arctan2(Vv - iy, U - ix)
    fib_edge = np.sin(an * 7 + 1) + np.sin(an * 11); fib = sum(np.sin(an * k + p) for k, p in ((23, .4), (37, 2.1), (61, 1.2), (89, .3))) / 4; t = rr / R + .012 * fib_edge
    ir = np.array([74, 98, 104.]) * (1 + .22 * fib)[..., None]; ir = mix(ir, [126, 146, 142], .45 * np.exp(-((t - .50) / .16) ** 2) * (.7 + .3 * fib)); ir = mix(ir, [138, 112, 74], .55 * np.exp(-((t - .36) / .08) ** 2)); ir = mix(ir, [22, 28, 34], sm(.72, 1.0, t) * .80)
    ir *= (1.10 - .55 * sm(-4, 5, Vv - iy))[..., None]; ir = mix(ir, [6, 6, 10], 1 - sm(.32, .37, t)); cb = mix(cb, [0, 0, 0], .30 * np.exp(-((t - 1.04) / .07) ** 2)); a = 1 - sm(.94, 1.05, t); cb = cb * (1 - a[..., None]) + ir * a[..., None]
    cb *= (1 - .46 * np.exp(-((G(both(poly(np.vstack([up, lo]), 1)), 9) - .5) / .23) ** 2) * (Vv > .5))[..., None]
    c = c * (1 - both(ball)[..., None]) + cb * both(ball)[..., None]
    for u, v, q, k in ((-1.9, 2.0, .75, .85), (1.7, -1.6, .5, .22)):                                               # reflections: on the same side in both eyes
        for s in (1, -1): c = mix(c, [255, 255, 255], k * (1 - sm(q * .75, q * 1.15, np.hypot((px - s * EX) / mm - u, Vv - v))))
    ink = [30, 19, 18]; wing = np.vstack([up, curve([up[-1], *eye([(17.4, 2.6), (18.8, 3.6)])])]); c = mix(c, ink, .97 * both(stroke(wing, [.4*mm, .8*mm, 1.1*mm, 1.35*mm, 1.55*mm, 1.3*mm, .15*mm], 2.0)))
    c = mix(c, [104, 62, 56], .55 * both(stroke(lo, [1.3*mm, .95*mm, .6*mm, .45*mm, .5*mm], 1.4)))
    L = np.zeros((S, S))
    for k in range(34):                                                                                              # lashes
        i = int((.10 + .90 * k / 33) * (len(up) - 1)); b = (up[i] - [EX, E]) / mm; q = k / 33; ln = 1.3 + 2.6 * q ** .8 + r.uniform(-.7, .5); d = np.array([-.55 + 1.55 * q, 1.0 - .18 * q]); d /= np.linalg.norm(d); m1 = b + d * ln * .55 + [.25 * q, -.25]; e1 = b + d * ln + [.9 * q, .45]
        L = np.maximum(L, stroke(curve(eye([b, m1, e1]), 14), [.30*mm, .22*mm, .05*mm], 1.3))
    for k in range(18):
        i = int((.04 + .62 * k / 17) * (len(lo) - 1)); b = (lo[i] - [EX, E]) / mm; q = 1 - k / 17; d = np.array([.15 + .75 * q, -1.]); d /= np.linalg.norm(d); L = np.maximum(L, 0.28 * stroke([(EX + b[0]*mm, E + b[1]*mm), (EX + (b[0]+d[0]*1.9)*mm, E + (b[1]+d[1]*1.9)*mm)], [.3*mm, .06*mm], .8))
    c = mix(c, ink, .80 * both(L))
    # brows: arched, made of hairs
    B = curve([(EX + u*mm, E + v*mm) for u, v in ((-15.5, 12.0), (-8, 14.9), (1, 17.2), (9, 17.9), (15.5, 15.2), (21.0, 10.6))]); W = [2.9*mm, 3.5*mm, 3.3*mm, 2.6*mm, 1.6*mm, .3*mm]; c = mix(c, [104, 74, 60], .55 * both(stroke(B, W, 6.0))); H = np.zeros((S, S))
    for k in range(150):
        q = r.random(); i = int(q * (len(B) - 2)); d = B[i+1] - B[i]; d /= np.linalg.norm(d); n = np.array([-d[1], d[0]]); ww = np.interp(q, np.linspace(0, 1, 6), W); o = r.uniform(-.5, .45); p0 = B[i] + n * o * ww; dr = d * (.75 + .3 * q) + n * (.62 * (1 - q) - .30 * (o > 0) * q); H = np.maximum(H, r.uniform(.55, 1) * stroke([p0, p0 + dr * .0022, p0 + dr * .0044], [.30*mm, .26*mm, .05*mm], .7))
    c = mix(c, [60, 40, 34], .66 * both(H))
    # lips: full, a soft bow, the mouth a little open in the middle and curling up at the corners
    lip = lambda P: [(x * mm, M + v * mm) for x, v in P]
    half = lambda P: np.vstack([P, (P * [-1, 1])[::-1]])
    top = curve(lip([(0, 4.6), (3.4, 6.1), (8.0, 4.7), (13.5, 2.1), (17.6, .9)])); mid = curve(lip([(17.6, .9), (12, -.35), (7, .10), (3, -.35), (0, .05)])); bot = curve(lip([(17.6, .9), (14, -2.8), (8.5, -7.0), (3.5, -8.5), (0, -8.7)]))
    fl = lambda P: P * [-1, 1]; U_ = poly(np.vstack([fl(top)[::-1], top, mid, fl(mid)[::-1]]), 5.0); D_ = poly(np.vstack([fl(mid), mid[::-1], bot, fl(bot)[::-1]]), 5.0); c = mix(c, tone * [.80, .55, .54], .55 * G(np.maximum(U_, D_), 6) * (1 - np.maximum(U_, D_)))
    lv = (y - M) / mm; lines = G(r.standard_normal((S, S)), (26, 1.7)); lines /= lines.std(); LC = np.array([168, 92, 90.]); u_ = LC * .80 * (1 + .035 * lines + .10 * sm(1, 6, lv))[..., None]; d_ = LC * (1.0 + .035 * lines - .22 * sm(-5.5, -9, lv))[..., None]
    c = c * (1 - U_[..., None]) + u_ * U_[..., None]; c = c * (1 - D_[..., None]) + d_ * D_[..., None]
    c = mix(c, [244, 200, 192], .30 * D_ * np.exp(-((ax / mm - 4.6) / 4.2) ** 2 - ((lv + 4.0) / 1.25) ** 2) * (1 + .15 * lines)); c = mix(c, [246, 170, 168], .30 * U_ * np.exp(-((ax / mm - 5) / 3.4) ** 2 - ((lv - 4.6) / .8) ** 2))
    c = mix(c, [92, 40, 40], .80 * both(stroke(mid, [.5*mm, .7*mm, .9*mm, 1.0*mm, 1.15*mm], 1.5))); c = mix(c, tone * [1.07, 1.05, 1.04], .55 * both(stroke(curve(lip([(0, 5.7), (3.4, 7.2), (8.0, 5.9)])), [.9*mm, 1.0*mm, .2*mm], 3)))
    return c.clip(0, 255)


def shape(V):
    """slimmer jaw, finer nose, larger eyes, fuller lips, higher cheekbones; V in the bind pose"""
    V = V.copy(); x = V[:, 0] - XC; y = V[:, 1]; a = np.abs(x); s = np.sign(x); mm = .001
    x = x * (1 - .13 * sm(1.660, 1.618, y) - .06 * sm(1.632, 1.608, y)); x = x + s * 1.3 * mm * g2(a - .045, y - 1.687, 14*mm, 10*mm)
    nose = g2(x, y - (NY + .004), 13*mm, 14*mm); x = x * (1 - .20 * nose); z = V[:, 2] - 2.6 * mm * g2(x, y - NY, 8*mm, 9*mm); yn = y + 1.7 * mm * g2(x, y - (NY - .002), 9*mm, 7*mm)
    a = np.abs(x); e = g2(a - EX, y - EY, 17*mm, 12*mm); x = x + s * (a - EX) * .03 * e; yn = yn + (y - EY) * .05 * e
    lipu = g2(x, y - (MY + .0035), 13*mm, 3.6*mm); lipd = g2(x, y - (MY - .0045), 11*mm, 4.2*mm); z = z + 1.3*mm * lipu + 2.0*mm * lipd; yn = yn + (MY - y) * -.10 * np.maximum(lipu, lipd)
    return np.stack([x + XC, yn, z], 1)


def normals(V, T, N):
    """smooth normals of the reshaped mesh; vertices in the same place share theirs"""
    key = np.unique(V.round(5), axis=0, return_inverse=True)[1].ravel(); f = np.cross(V[T[:, 1]]-V[T[:, 0]], V[T[:, 2]]-V[T[:, 0]]); f *= np.sign((f * N[T].mean(1)).sum(1))[:, None]; n = np.zeros((key.max()+1, 3)); [np.add.at(n, key[T[:, k]], f) for k in range(3)]
    n = n[key]; return n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-12)


def main(src, out):
    g = Glb(src); j = g.j; pr = {j['materials'][p['material']]['name']: p for p in j['meshes'][0]['primitives']}; f = pr['witch_face']; at = f['attributes']
    V = g.get(at['POSITION']).astype(float); N = g.get(at['NORMAL']).astype(float); U = g.get(at['TEXCOORD_0']).astype(float); T = g.get(f['indices']).reshape(-1, 3).astype(int); rest = pose(g)[[p['material'] for p in j['meshes'][0]['primitives']].index(f['material'])][0]
    assert np.abs(rest - V).max() < 2e-3, 'the bind pose moved'
    ti = lambda p: j['textures'][j['materials'][p['material']]['pbrMetallicRoughness']['baseColorTexture']['index']]['source']; old, zb = bake(V, U, T, np.asarray(g.image(ti(f))).astype(float))
    # her own skin: the neck and chest beside it
    b = pr[next(k for k in pr if k.startswith('tripo'))]; bv = g.get(b['attributes']['POSITION']); bu = g.get(b['attributes']['TEXCOORD_0']); bt = np.asarray(g.image(ti(b))).astype(float); k = (np.abs(bv[:, 0]) < .03) & (bv[:, 1] > 1.56) & (bv[:, 1] < 1.61) & (bv[:, 2] > .02)
    q = bt[(bu[k, 1] * len(bt)).astype(int) % len(bt), (bu[k, 0] * len(bt)).astype(int) % len(bt)]; q = q[q.sum(1) > 420]; tone = np.median(q, 0) if len(q) > 5 else np.array([226, 190, 176.]); print('skin', tone.round())
    tone = np.clip(tone * .3 + np.array([244, 210, 194.]) * .7, 0, 245); new = paint(old, tone)
    img = Image.fromarray(new.astype(np.uint8)).resize((S // 2, S // 2), Image.LANCZOS)
    r = np.random.default_rng(3); h = G(r.standard_normal((512, 256)), (70, 1.3), mode='wrap'); h /= h.std(); h2 = G(r.standard_normal((512, 256)), (40, 7), mode='wrap'); h2 /= h2.std(); w = np.clip(.5 + .13 * h + .17 * h2, 0, 1)[..., None]
    hair = np.array([24, 15, 13.]) * (1 - w) + np.array([74, 46, 36.]) * w
    NV = shape(V); NN = normals(NV, T, N); uv = np.stack([(V[:, 0] - XC) / SPAN + .5, .5 - (V[:, 1] - YC) / SPAN], 1)
    at['POSITION'] = g.add(NV.astype(np.float32), 'VEC3'); at['NORMAL'] = g.add(NN.astype(np.float32), 'VEC3'); at['TEXCOORD_0'] = g.add(uv.astype(np.float32), 'VEC2')
    import io
    for p, im, ql in ((f, img, 93), (pr['witch_hair'], Image.fromarray(hair.astype(np.uint8)), 90)):
        o = io.BytesIO(); im.save(o, 'JPEG', quality=ql, subsampling=0); j['images'][ti(p)].update({'bufferView': g.view(o.getvalue()), 'mimeType': 'image/jpeg'})
    j['materials'][f['material']]['pbrMetallicRoughness']['roughnessFactor'] = .72
    used = {i for p in j['meshes'][0]['primitives'] for i in [*p['attributes'].values(), p['indices']]} | {s['inverseBindMatrices'] for s in j['skins']} | {i for a in j['animations'] for s in a['samplers'] for i in (s['input'], s['output'])}
    g.drop_accessors(set(range(len(j['accessors']))) - used); g.save(out); print(out, os.path.getsize(out)); return img


if __name__ == '__main__':
    im = main(sys.argv[1], sys.argv[2])
    if len(sys.argv) > 3: im.save(sys.argv[3])
