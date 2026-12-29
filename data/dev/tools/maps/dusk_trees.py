"""Models of the Duskmarch that are not brushes (2026-12-28): stone statues, bones, dead trees, the castle seen from far away.
python dusk_trees.py [name ...] [-o folder]     writes <folder>/<name>.glb (default data/models). Needs numpy scipy scikit-image fast-simplification xatlas
Statues are sculpted like the giants (../giants/giantkit.py Clay): metres, y up, facing +z = the model's forward; 30 units a metre in the game."""
import sys, os, math
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H + '/../giants', H + '/../monsters', H]; sys.dont_write_bytecode = True
import numpy as np
from giantkit import Clay, n3, cells3, rot, unit
from glbkit import Glb, pose
from PIL import Image
OUT = H + '/../../../models/'
# ------------------------------------------------------------------------------------------------------------------ writing
def unwrap(V, F, size, pad=3):
    import xatlas
    at = xatlas.Atlas(); at.add_mesh(V.astype('f4'), F.astype('u4')); po = xatlas.PackOptions(); po.resolution = size; po.padding = pad; po.bilinear = True; co = xatlas.ChartOptions(); co.max_iterations = 3; at.generate(chart_options=co, pack_options=po)
    vm, ff, uv = at[0]; uv = uv.copy(); k = max(at.width, at.height); uv[:, 0] *= at.width / k; uv[:, 1] *= at.height / k; return vm, ff, uv
def raster(V, N, F, ff, uv, size):
    """place and normal under every texel"""
    PX = np.zeros((size, size, 3)); PN = np.zeros((size, size, 3)); have = np.zeros((size, size), bool)
    for i in range(len(ff)):
        p = uv[ff[i]] * size - .5; x0, y0 = np.maximum(np.floor(p.min(0) - .6).astype(int), 0); x1, y1 = np.minimum(np.ceil(p.max(0) + .6).astype(int), size - 1); d = (p[1, 0] - p[0, 0]) * (p[2, 1] - p[0, 1]) - (p[2, 0] - p[0, 0]) * (p[1, 1] - p[0, 1])
        if abs(d) < 1e-9 or x1 < x0 or y1 < y0: continue
        Y, X = np.mgrid[y0:y1 + 1, x0:x1 + 1]; b1 = ((X - p[0, 0]) * (p[2, 1] - p[0, 1]) - (p[2, 0] - p[0, 0]) * (Y - p[0, 1])) / d; b2 = ((p[1, 0] - p[0, 0]) * (Y - p[0, 1]) - (X - p[0, 0]) * (p[1, 1] - p[0, 1])) / d; b0 = 1 - b1 - b2; e = -.75 / math.sqrt(abs(d)); m = (b0 >= e) & (b1 >= e) & (b2 >= e) & (~have[y0:y1 + 1, x0:x1 + 1] | ((b0 >= 0) & (b1 >= 0) & (b2 >= 0)))
        if not m.any(): continue
        B = np.stack([b0, b1, b2], -1)[m]; yy, xx = np.nonzero(m); PX[yy + y0, xx + x0] = B @ V[F[i]]; PN[yy + y0, xx + x0] = B @ N[F[i]]; have[yy + y0, xx + x0] = 1
    return PX, PN / (np.linalg.norm(PN, axis=-1, keepdims=True) + 1e-9), have
def bleed(IM, have, n=8):
    have = have.copy()
    for _ in range(n):
        for ax in (0, 1):
            for sh in (1, -1): r = np.roll(have, sh, ax) & ~have; IM[r] = np.roll(IM, sh, ax)[r]; have |= r
    IM[~have] = IM[have].mean(0); return IM
def save(name, parts, out=None):
    """parts: (points, normals, uv, triangles, material index); materials: list of dict(im, q, png, cut, glow, norm, name)"""
    P, mats = parts; g = Glb(); j = g.j; j['nodes'] = [{'name': name, 'mesh': 0}]; j['meshes'] = [{'name': name, 'primitives': []}]; j['scenes'] = [{'nodes': [0]}]; j['scene'] = 0
    for k, m in enumerate(mats):
        i = g.texture(m['im'], m.get('name', name), m.get('q', 88)) if not m.get('png') else None
        if i is None:
            import io; f = io.BytesIO(); m['im'].save(f, 'PNG', optimize=False); j.setdefault('images', []).append({'name': m.get('name', name), 'mimeType': 'image/png', 'bufferView': g.view(f.getvalue())}); j.setdefault('samplers', []).append({'magFilter': 9729, 'minFilter': 9987, 'wrapS': 10497, 'wrapT': 10497}); j.setdefault('textures', []).append({'source': len(j['images']) - 1, 'sampler': len(j['samplers']) - 1}); i = len(j['textures']) - 1
        a = g.material(i, m.get('name', name), m.get('rough', .95)); j['materials'][a]['doubleSided'] = bool(m.get('two', 0))
        if m.get('cut'): j['materials'][a].update(alphaMode='MASK', alphaCutoff=.5, doubleSided=True)
        if m.get('norm') is not None: j['materials'][a]['normalTexture'] = {'index': g.texture(m['norm'], m.get('name', name) + '_norm', 90)}
        if m.get('glow') is not None: j['materials'][a]['emissiveTexture'] = {'index': g.texture(m['glow'], m.get('name', name) + '_glow', m.get('q', 88))}; j['materials'][a]['emissiveFactor'] = [1, 1, 1]
    n = 0
    for v, nn, uv, f, mi in P:
        v = np.asarray(v); f = np.asarray(f); n += len(f); t = 'u2' if len(v) < 65536 else 'u4'; j['meshes'][0]['primitives'].append({'attributes': {'POSITION': g.add(v.astype('f4'), 'VEC3'), 'NORMAL': g.add(np.asarray(nn).astype('f4'), 'VEC3'), 'TEXCOORD_0': g.add(np.asarray(uv).astype('f4'), 'VEC2')}, 'indices': g.add(f.reshape(-1, 1).astype(t), 'SCALAR', 34963), 'material': mi, 'mode': 4})
    f = (out or OUT) + name + '.glb'; g.save(f); print(f'{name}: {n} triangles, {os.path.getsize(f) // 1024} KB'); return f
# ------------------------------------------------------------------------------------------------------------------ stone
def grad(c, X, e=.012, bump=None):
    """the sculpted surface's own normal: finer than the mesh"""
    f = (lambda Y: c.field(Y) - (bump(Y) if bump else 0)); g = np.stack([f(X + np.eye(3)[i] * e) - f(X - np.eye(3)[i] * e) for i in range(3)], -1); return g / (np.linalg.norm(g, axis=-1, keepdims=True) + 1e-9)
def stonepaint(c, X, N, base=(.44, .43, .48), bump=None, moss=.35, seed=1, streak=.5):
    G_ = grad(c, X, bump=bump); o = 1.
    for q in (.06, .16, .4): o = o - np.clip(q - c.field(X + G_ * q), 0, None) / q / 3 * .95
    o = np.clip(o, 0, 1); a, b = n3(X, 2.2, seed), n3(X, 9., seed + 1); d, d2, _ = cells3(X, 1.6, seed); crack = np.clip(1 - (d2 - d) / .035, 0, 1) * (n3(X, 1.3, seed + 5) > .5)
    st = n3(X * [5, .55, 5], 1., seed + 2)                                     # rain has run down it
    k = (.66 + .55 * a + .25 * (b - .5)) * (.26 + .74 * o ** 1.5) * (.58 + .46 * np.clip(G_[..., 1] * .5 + .5 + G_[..., 2] * .18, 0, 1.1)); k = k * (1 - .32 * crack) * (1 - streak * .45 * np.clip(st - .52, 0, 1) * 3 * (np.abs(G_[..., 1]) < .75))
    C = np.array(base) * k[..., None] * 1.25; w = np.clip(G_[..., 1] * 1.3 - .45 + (a - .5) * 1.6, 0, 1) * moss; li = np.array([.36, .39, .33]) * (.5 + .7 * b)[..., None]; return np.clip(C * (1 - w[..., None]) + li * w[..., None], 0, 1)
def statue(name, clay, tris, h=.03, size=512, scale=1., out=None, bump=None, **k):
    v, f, n = clay.mesh(h, tris, bump); v = np.asarray(v, float); lo = v[:, 1].min(); vm, ff, uv = unwrap(v, f, size); PX, PN, have = raster(v, n, f, ff, uv, size); IM = np.zeros((size, size, 3)); IM[have] = stonepaint(clay, PX[have], PN[have], bump=bump, **k); im = Image.fromarray((bleed(IM, have) * 255).astype('u1'))
    p = v[vm] - [0, lo, 0]; return save(name, ([(p * scale, n[vm], uv, ff[:, ::1], 0)], [dict(im=im, q=86)]), out)
def knight(out=None):
    """kneels on his right knee, both hands on the pommel of the sword that stands before him, head bowed; 3.3 m high without a plinth"""
    c = Clay(); S = 1.75; P = lambda *v: tuple(S * x for x in v)
    cap = lambda a, b, r0, r1, k=.10, **q: c.cap(P(*a), P(*b), r0 * S, r1 * S, 'b', k * S, **q); ell = lambda a, r, k=.08, R=None, **q: c.ell(P(*a), P(*r), 'b', k * S, R, **q)
    # legs: his left foot forward, his right knee on the ground
    cap((.13, .62, .02), (.17, .60, .44), .125, .105); cap((.17, .56, .46), (.17, .10, .42), .10, .075); ell((.17, .60, .47), (.115, .115, .11), .03); ell((.17, .06, .50), (.085, .07, .17), .04)
    cap((-.13, .60, 0), (-.16, .16, .20), .125, .11); ell((-.16, .13, .23), (.11, .11, .11), .03); cap((-.16, .10, .14), (-.15, .09, -.36), .095, .075); ell((-.15, .10, -.44), (.08, .10, .07), .04)
    # body, bent a little
    ell((0, .68, -.02), (.21, .15, .17), .06); ell((0, .92, .03), (.20, .27, .155), .08); ell((0, 1.10, .06), (.25, .19, .17), .08); cap((-.16, .70, .0), (.16, .70, .0), .15, .15, .05); ell((0, .60, .05), (.25, .12, .22), .05)
    for q in (-1, 1): ell((q * .29, 1.19, .05), (.135, .115, .145), .025, rot(0, 0, -q * 22)); ell((q * .31, 1.11, .05), (.12, .07, .13), .02, rot(0, 0, -q * 26)); cap((q * .30, 1.13, .06), (q * .27, .93, .24), .075, .070, .04); ell((q * .27, .91, .26), (.085, .08, .085), .02); cap((q * .26, .92, .27), (q * .05, .985, .46), .068, .055, .03); ell((q * .045, 1.00, .475), (.055, .062, .06), .02)
    # helm: a pot with a ridge and a dark slit, bowed
    R = rot(24); ell((0, 1.39, .13), (.115, .155, .135), .03, R); cap((0, 1.22, .06), (0, 1.33, .11), .10, .09, .04); ell((0, 1.44, .10), (.022, .15, .16), .015, R); ell((0, 1.345, .215), (.075, .085, .07), .03, R)
    for q in (-1, 1): c.ell(P(q * .050, 1.385, .262), P(.044, .010, .05), 'b', .008 * S, R, True)
    # the sword, its point in the plinth
    cap((0, .02, .50), (0, .86, .50), .026, .030, .01); ell((0, .45, .50), (.040, .47, .012), .01); cap((-.17, .875, .50), (.17, .875, .50), .024, .024, .015); ell((-.18, .875, .50), (.035, .035, .035), .01); ell((.18, .875, .50), (.035, .035, .035), .01); cap((0, .88, .50), (0, 1.06, .50), .022, .022, .01); ell((0, 1.09, .50), (.042, .042, .042), .01)
    # the cloak falls down behind him and lies on the stone
    for q in np.linspace(-1, 1, 7): x = q * .24; w = .5 + .5 * math.cos(q * 1.4); cap((x * .72, 1.16, -.10 * w), (x * 1.25, .55, -.27 * w - .04), .055, .075, .06); cap((x * 1.25, .55, -.27 * w - .04), (x * 1.6, .06, -.50 * w - .06), .075, .080, .06)
    ell((0, 1.20, -.04), (.24, .07, .15), .05); c.ell(P(0, .0, .06), P(.44, .035, .66), 'b', .02 * S)
    return statue('dusk_st_knight', c, 2900, .026, 512, 1.25, out, seed=3, moss=.45)
def angel(out=None):
    """stands bowed, her face in her hands, wings folded; about 125 high in the game"""
    c = Clay(); cap = lambda a, b, r0, r1, k=.05, **q: c.cap(a, b, r0, r1, 'b', k, **q); ell = lambda a, r, k=.05, R=None, **q: c.ell(a, r, 'b', k, R, **q)
    for i in range(11):                                                      # the gown: folds that fall from the hips and spread on the ground
        a = i * 2 * math.pi / 11; r0, r1 = .10 + .02 * (i % 2), .25 + .05 * (i % 3); cap((r0 * math.cos(a), .92, r0 * .8 * math.sin(a)), (r1 * math.cos(a), .03, r1 * 1.05 * math.sin(a) - .03), .065, .070 + .015 * (i % 2), .035)
    cap((0, .95, 0), (0, .25, -.01), .13, .22, .08); ell((0, .98, 0), (.165, .13, .125)); ell((0, 1.16, .01), (.135, .20, .105)); ell((0, 1.31, .03), (.185, .11, .115)); cap((-.13, .99, .05), (.14, .93, .06), .035, .035, .03)
    for q in (-1, 1): ell((q * .075, 1.26, .105), (.062, .06, .055), .04); cap((q * .175, 1.35, .03), (q * .185, 1.13, .16), .055, .045, .04); cap((q * .185, 1.13, .16), (q * .05, 1.40, .245), .042, .032, .03); ell((q * .042, 1.44, .245), (.038, .075, .030), .02, rot(18, 0, q * 12)); cap((q * .185, 1.14, .15), (q * .23, .90, .10), .06, .025, .05)      # arms, hands on her face, sleeves
    R = rot(30); cap((0, 1.36, .05), (0, 1.47, .11), .052, .048, .04); ell((0, 1.545, .155), (.082, .108, .095), .04, R); ell((0, 1.585, .115), (.098, .10, .11), .04, R)
    for i in range(7): a = -1.25 + i * .42; cap((.085 * math.sin(a), 1.60, .10 - .085 * math.cos(a)), (.13 * math.sin(a), 1.24, .02 - .13 * math.cos(a)), .040, .018, .03)      # hair
    for q in (-1, 1):                                                        # wings
        A = [(.07, 1.30, -.12), (.16, 1.52, -.24), (.29, 1.66, -.27), (.40, 1.60, -.25), (.46, 1.44, -.22)]
        for a, b in zip(A, A[1:]): cap((q * a[0], *a[1:]), (q * b[0], *b[1:]), .055, .050, .04)
        for i in range(9): t = i / 8; x, y, z = [np.interp(t * 4, range(5), [p[n] for p in A]) for n in (0, 1, 2)]; L = .30 + .30 * math.sin(.5 + t * 1.7); lean = -4 + t * 9; ell((q * (x + .012 * lean), y - L * .92, z - .035 - .012 * (i % 2)), (.050, L, .020), .012, rot(3, 0, q * lean))
        for i in range(7): t = i / 6; x, y, z = [np.interp(t * 4, range(5), [p[n] for p in A]) for n in (0, 1, 2)]; ell((q * x, y - .16, z - .062), (.042, .17, .018), .010, rot(4, 0, q * (-3 + t * 9)))
    c.ell((0, .0, -.02), (.42, .045, .42), 'b', .03); return statue('dusk_st_angel', c, 3400, .0165, 512, 2.45, out, seed=11, moss=.30, base=(.56, .55, .58))
def garg(out=None):
    """a gargoyle on its haunches, claws round the edge of its block, wings half open; about 75 high"""
    c = Clay(); cap = lambda a, b, r0, r1, k=.10, **q: c.cap(a, b, r0, r1, 'b', k, **q); ell = lambda a, r, k=.10, R=None, **q: c.ell(a, r, 'b', k, R, **q)
    ell((0, .42, -.30), (.33, .30, .34)); cap((0, .55, -.25), (0, 1.05, .20), .30, .30, .15); ell((0, 1.08, .22), (.36, .29, .27)); cap((0, 1.18, .30), (0, 1.36, .56), .17, .15); ell((0, 1.42, .64), (.17, .16, .20), .06); ell((0, 1.34, .83), (.105, .085, .13), .05); ell((0, 1.24, .76), (.085, .045, .14), .04)
    for q in (-1, 1):
        cap((q * .25, .46, -.18), (q * .42, .50, .24), .20, .15); cap((q * .42, .50, .24), (q * .36, .12, -.02), .125, .085); cap((q * .36, .09, -.02), (q * .38, .06, .26), .085, .07, .05)
        for i in (-1, 0, 1): cap((q * .38 + i * .06, .06, .26), (q * .39 + i * .075, .03, .42), .045, .018, .03)
        cap((q * .33, 1.13, .24), (q * .41, .72, .42), .13, .105); cap((q * .41, .72, .42), (q * .24, .14, .56), .10, .07); ell((q * .24, .09, .60), (.085, .06, .11), .04)
        for i in (-1, 0, 1): cap((q * .24 + i * .05, .07, .66), (q * .24 + i * .06, .0, .78), .032, .012, .02)
        cap((q * .11, 1.55, .58), (q * .27, 1.80, .42), .055, .035, .04); cap((q * .27, 1.80, .42), (q * .25, 1.94, .24), .035, .010, .02); ell((q * .19, 1.46, .55), (.12, .035, .06), .04, rot(0, q * 25, q * 26)); ell((q * .075, 1.50, .79), (.055, .03, .05), .03)
        ell((q * .062, 1.445, .825), (.032, .022, .03), .010, cut=True); cap((q * .055, 1.27, .90), (q * .055, 1.34, .91), .018, .007, .01)
        W = [(q * .16, 1.22, -.02), (q * .52, 1.92, -.36), (q * 1.02, 2.02, -.52)]; cap(W[0], W[1], .07, .05, .05); cap(W[1], W[2], .045, .028, .03)          # wings: an arm, three fingers, skin between them
        T = [(q * 1.06, 1.12, -.56), (q * .78, .80, -.55), (q * .42, .62, -.46)]
        for t, w in zip(T, (W[2], (q * .82, 1.98, -.46), W[1])): cap(w, t, .030, .014, .03)
        for a, b, d in ((W[1], W[2], T[0]), (W[1], T[0], T[1]), (W[1], T[1], T[2]), (W[0], W[1], T[2])):
            a, b, d = map(np.array, (a, b, d))
            for u in np.linspace(.06, .94, 13): e = b + (d - b) * u; cap(a + (e - a) * .08, a + (e - a) * .97, .026, .026, .03)
    for a, b, r0, r1 in (((0, .30, -.55), (.22, .10, -.72), .11, .08), ((.22, .10, -.72), (.52, .08, -.45), .08, .05), ((.52, .08, -.45), (.60, .10, -.12), .05, .02)): cap(a, b, r0, r1)
    for i in range(6): t = i / 5; ell((0, .72 + .62 * t, -.42 + .62 * t), (.02, .07, .06), .03)
    return statue('dusk_st_garg', c, 3400, .026, 512, 1.15, out, seed=21, moss=.35, base=(.44, .43, .49))
# ------------------------------------------------------------------------------------------------------------------ bones
def aim(a, b):
    """the smallest turn from direction a to b"""
    a, b = unit(a), unit(b); v = np.cross(a, b); c = a @ b; K = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]]); return np.eye(3) + K + K @ K / (1 + c + 1e-9)
def posed(src, base, R, turn=None, D={}):
    """(points, normals, uv, triangles, picture) of a skinned model in a pose of my own: base = (clip, t) or None for the rest pose, R = {bone: turn in the model's
    axes, about its joint}, D = {bone: the direction it points in}"""
    """"""
    from glbkit import trs
    g = Glb(OUT + src); j = g.j; N = [dict(n) for n in j['nodes']]; a = next(x for x in j['animations'] if x['name'] == base[0]) if base else {'channels': []}
    for c in a['channels']: sa = a['samplers'][c['sampler']]; O = g.get(sa['output']); N[c['target']['node']][c['target']['path']] = O[min(int(base[1] * len(O)), len(O) - 1)].astype(float)
    W, W2 = {}, {}
    def walk(i, P, P2):
        L = trs(N[i]); W[i] = P @ L; M = P2 @ L; b = N[i].get('name', '').split(':')[-1]
        if b in R: M = M.copy(); M[:3, :3] = R[b] @ M[:3, :3]
        if b in D: k = next(q for q in N[i]['children'] if 'Index' not in N[q]['name'] or 'Hand' in b); M = M.copy(); M[:3, :3] = aim(M[:3, :3] @ np.array(N[k]['translation'], float), D[b]) @ M[:3, :3]
        W2[i] = M
        for c in N[i].get('children', []): walk(c, W[i], M)
    for r in j['scenes'][0]['nodes']: walk(r, np.eye(4), np.eye(4))
    out = []
    for i, n in enumerate(N):
        if 'mesh' not in n: continue
        for p in j['meshes'][n['mesh']]['primitives']:
            A = p['attributes']; v = g.get(A['POSITION']).astype(float); sk = j['skins'][n['skin']]; I = g.get(sk['inverseBindMatrices']).astype(float).reshape(-1, 4, 4).transpose(0, 2, 1); S = np.array([W2[k] @ I[q] for q, k in enumerate(sk['joints'])]); w = g.get(A['WEIGHTS_0']).astype(float); w /= w.sum(1, keepdims=True); M = (S[g.get(A['JOINTS_0'])] * w[..., None, None]).sum(1); v = (M[:, :3, :3] @ v[..., None])[..., 0] + M[:, :3, 3]
            out.append((v if turn is None else v @ np.asarray(turn).T, g.get(A['TEXCOORD_0']).astype(float), g.get(p['indices']).reshape(-1, 3).astype(int), np.asarray(g.image(j['textures'][j['materials'][p['material']]['pbrMetallicRoughness']['baseColorTexture']['index']]['source'])).astype(float) / 255))
    return out
def lighter(name, parts, tris, size=512, out=None, tint=(.80, .80, .78), grey=.55, floor=True, lift=0.):
    """a model of far fewer triangles with the look of the old one baked onto it"""
    import fast_simplification; from scipy.spatial import cKDTree
    V = []; F = []; C = []; Q = []; o = 0; r = np.random.default_rng(1)
    for v, uv, f, im in parts:
        V.append(v); F.append(f + o); o += len(v); h, w = im.shape[:2]; ar = np.linalg.norm(np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]), axis=1); k = r.choice(len(f), 260000 // len(parts), p=ar / ar.sum()); b = r.dirichlet((1, 1, 1), len(k)); Q.append((v[f[k]] * b[..., None]).sum(1)); q = (uv[f[k]] * b[..., None]).sum(1); C.append(im[(q[:, 1] * h).astype(int) % h, (q[:, 0] * w).astype(int) % w])
    V, F, Q, C = map(np.concatenate, (V, F, Q, C)); u, ix = np.unique(np.round(V, 5), axis=0, return_inverse=True); F = ix.ravel()[F]; F = F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])]
    v, f = fast_simplification.simplify(u.astype('f4'), F.astype('i4'), target_count=tris); v = v.astype(float); n = np.zeros_like(v); fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]); [np.add.at(n, f[:, k], fn) for k in range(3)]; n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    vm, ff, uv = unwrap(v, f, size, 2); PX, PN, have = raster(v, n, f, ff, uv, size); IM = np.zeros((size, size, 3)); d, i = cKDTree(Q).query(PX[have], k=4); q = C[i].mean(1); q = q * (1 - grey) + q.mean(1, keepdims=True) * grey; IM[have] = np.clip(q * np.array(tint), 0, 1); lo = v[:, 1].min() if floor else 0; p = v[vm] - [0, lo - lift, 0]
    return save(name, ([(p, n[vm], uv, ff, 0)], [dict(im=Image.fromarray((bleed(IM, have) * 255).astype('u1')), q=86)]), out)
SK = 'skeleton_tomb_m.glb'
def skel_sit(out=None):
    """sits on the ground, its back against something behind it (at -x, about 9 from the middle), one leg stretched out, the head sunk"""
    D = dict(LeftUpLeg=(.22, .02, 1), LeftLeg=(.06, -.06, 1), RightUpLeg=(-.30, .74, .8), RightLeg=(.02, -1, .22), LeftFoot=(.2, .75, .6), RightFoot=(-.1, -.12, 1), LeftArm=(.30, -1, .12), LeftForeArm=(.10, -.75, .75), RightArm=(-.35, -.9, .30), RightForeArm=(.22, -.08, 1)); return lighter('dusk_skel_sit', posed(SK, None, dict(Hips=rot(-16), Spine=rot(10), Spine1=rot(10), Neck=rot(20), Head=rot(20, 18, 8)), None, D)[:1], 3000, 512, out)
def skel_chair(out=None):
    """sits on a chair (seat 21 high), its forearms on a table in front of it"""
    D = dict(LeftUpLeg=(.14, -.04, 1), LeftLeg=(.02, -1, .06), RightUpLeg=(-.14, -.04, 1), RightLeg=(-.02, -1, -.16), LeftFoot=(.1, -.25, 1), RightFoot=(-.1, -.25, 1), LeftArm=(.26, -.85, .50), LeftForeArm=(-.34, .10, 1), RightArm=(-.26, -.9, .38), RightForeArm=(.20, .16, 1)); return lighter('dusk_skel_chair', posed(SK, None, dict(Spine=rot(10), Spine1=rot(12), Neck=rot(12), Head=rot(12, -10, 4)), None, D)[:1], 3000, 512, out)
def skel_lie(out=None):
    """lies on its back, the feet towards +x"""
    D = dict(LeftUpLeg=(.16, -1, .02), LeftLeg=(.02, -1, 0), RightUpLeg=(-.25, -.8, .55), RightLeg=(-.08, -.8, -.62), LeftFoot=(.4, -.3, 1), RightFoot=(-.2, -1, .3), LeftArm=(1, -.35, -.05), LeftForeArm=(.7, .7, -.02), RightArm=(-.75, -.8, -.05), RightForeArm=(.55, -.55, .35)); return lighter('dusk_skel_lie', posed(SK, None, dict(Head=rot(6, 38, 0)), rot(-90), D)[:1], 3000, 512, out)
def flat(P, F, im, name, out=None, **k):
    """hard edged things out of a few pieces: every triangle keeps its own normal, the picture is laid on from three sides"""
    P, F = np.asarray(P, float), np.asarray(F); v = P[F].reshape(-1, 3); n = np.cross(v[1::3] - v[0::3], v[2::3] - v[0::3]); n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12; n = np.repeat(n, 3, 0); a = np.abs(n).argmax(1); s = k.get('rep', .8); uv = np.where((a == 0)[:, None], v[:, [2, 1]], np.where((a == 1)[:, None], v[:, [0, 2]], v[:, [0, 1]])) / s
    return save(name, ([(v, n, uv, np.arange(len(v)).reshape(-1, 3), 0)], [dict(im=im, q=84)]), out)
def bar(P, F, a, b, r, n=4, r2=None):
    a, b = np.array(a, float), np.array(b, float); d = unit(b - a); x = unit(np.cross(d, (0, 1, 0) if abs(d[1]) < .9 else (1, 0, 0))); y = np.cross(d, x); o = len(P)
    for c, q in ((a, r), (b, r if r2 is None else r2)):
        for i in range(n): t = 2 * math.pi * (i + .5) / n; P.append(c + q * (x * math.cos(t) + y * math.sin(t)))
    for i in range(n): j = (i + 1) % n; F += [[o + i, o + j, o + n + j], [o + i, o + n + j, o + n + i]]
def ringbar(P, F, y, R, r, n=8): [bar(P, F, (R * math.cos(t), y, R * math.sin(t)), (R * math.cos(u), y, R * math.sin(u)), r) for t, u in ((2 * math.pi * i / n, 2 * math.pi * (i + 1) / n) for i in range(n))]
def pic(n, size): return Image.open(H + '/../../../textures/' + n).convert('RGB').resize((size, size), Image.LANCZOS)
def cage(out=None):
    """iron cage, 48 across, 84 high, its ring on top"""
    P, F = [], []; R = .76
    for i in range(8): t = 2 * math.pi * i / 8; q = lambda R, y: (R * math.cos(t), y, R * math.sin(t)); bar(P, F, q(R, 0), q(R, 2.0), .034); bar(P, F, q(R, 2.0), q(R * .72, 2.42), .034); bar(P, F, q(R * .72, 2.42), q(.05, 2.66), .034)
    for y in (.03, .95, 2.0): ringbar(P, F, y, R, .045)
    for x in (-.4, 0, .4): z = math.sqrt(R * R - x * x); bar(P, F, (x, .02, -z), (x, .02, z), .05)
    bar(P, F, (0, 2.58, 0), (0, 2.74, 0), .10, 6, .05); im = np.asarray(pic('tr_iron.jpg', 256)).astype(float) * .8; im = im * [1.06, .96, .90]; return flat(P, F, Image.fromarray(im.clip(0, 255).astype('u1')), 'dusk_cage', out)
def bells(out=None):
    """a string of 120 (along x) with four silver bells"""
    P, F = [], []; Q = [(4. * (i / 5 - .5), -.20 * math.sin(math.pi * i / 5), 0) for i in range(6)]
    for a, b in zip(Q, Q[1:]): bar(P, F, a, b, .020, 3)
    for i in range(1, 5): x, y, z = Q[i]; bar(P, F, (x, y, z), (x, y - .10, z), .045, 6, .075); bar(P, F, (x, y - .10, z), (x, y - .30, z), .075, 6, .150)
    im = np.asarray(pic('tr_iron.jpg', 128)).astype(float); im = 118 + (im - im.mean()) * .9; return flat(P, F, Image.fromarray(im.clip(0, 255).astype('u1')), 'dusk_bells', out)
def count(out=None):
    """the lord of the house as he liked to be seen: tall, cloaked, a hand held out in welcome. Somebody has knocked his face off. 4 m high"""
    c = Clay(); cap = lambda a, b, r0, r1, k=.05, **q: c.cap(a, b, r0, r1, 'b', k, **q); ell = lambda a, r, k=.05, R=None, **q: c.ell(a, r, 'b', k, R, **q)
    for q in (-1, 1): cap((q * .09, .95, 0), (q * .10, .50, .03 * q + .02), .095, .070); cap((q * .10, .50, .03 * q + .02), (q * .11, .08, .02 * q), .068, .050); ell((q * .115, .05, .05 + .02 * q), (.055, .05, .12), .03)
    ell((0, .98, 0), (.165, .12, .12)); ell((0, 1.18, .02), (.155, .23, .115)); ell((0, 1.38, 0), (.215, .10, .115)); cap((-.13, 1.02, .02), (.13, 1.02, .02), .055, .055, .02); cap((0, 1.02, .12), (0, 1.36, .115), .018, .018, .02)
    cap((0, 1.40, 0), (0, 1.58, .02), .062, .056, .04); ell((0, 1.69, .03), (.088, .125, .105), .04); ell((0, 1.745, -.015), (.098, .09, .105), .03); c.ell((.02, 1.675, .155), (.10, .115, .062), 'b', .012, rot(10, 14, 20), True)          # the broken face
    for q in (-1, 1): cap((q * .05, 1.45, -.07), (q * .20, 1.66, -.075), .030, .018, .03); cap((q * .12, 1.43, -.075), (q * .235, 1.60, -.055), .030, .018, .04)          # high collar
    cap((.21, 1.38, .01), (.33, 1.15, .13), .070, .056, .04); cap((.33, 1.15, .13), (.40, 1.20, .40), .052, .036, .03); ell((.41, 1.215, .47), (.045, .018, .075), .02); [cap((.385 + .018 * i, 1.215, .52), (.375 + .028 * i, 1.235 - .01 * i, .61), .013, .009, .01) for i in range(4)]
    cap((-.21, 1.38, .01), (-.27, 1.10, .02), .070, .056, .04); cap((-.27, 1.10, .02), (-.12, 1.00, .15), .050, .036, .03); ell((-.10, .995, .16), (.045, .03, .04), .02); cap((-.12, 1.00, .17), (-.26, .30, .02), .012, .006, .01)          # a hand on his sword
    for i in range(15):                                                       # the cloak
        a = math.radians(150 + i * 17.2 - 30); r0, r1 = .22 + .02 * (i % 2), .40 + .05 * (i % 3); p = (r0 * math.sin(a) * 1.05, 1.40, r0 * math.cos(a) * .62 - .03); m = ((r0 + r1) * .5 * math.sin(a), .75, (r0 + r1) * .46 * math.cos(a) - .06); e = (r1 * math.sin(a), .04, r1 * .95 * math.cos(a) - .10)
        if math.cos(a) > .42: continue
        cap(p, m, .040, .045, .035); cap(m, e, .045, .055 + .012 * (i % 2), .035)
    c.ell((0, .0, -.04), (.46, .04, .46), 'b', .03); return statue('dusk_st_count', c, 3600, .0165, 512, 2.35, out, seed=31, moss=.22, base=(.40, .39, .45))
# ------------------------------------------------------------------------------------------------------------------ the castle from far away
class Far:
    """quads and triangles with a place in one picture: cells of a 4 x 4 grid"""
    def __init__(s): s.v, s.uv, s.f = [], [], []
    def poly(s, P, W): o = len(s.v); s.v += [tuple(p) for p in P]; s.uv += W; s.f += [(o, o + i, o + i + 1) for i in range(1, len(P) - 1)]
    def cell(s, c, u, v): return ((c % 4 + .03 + .94 * u) / 4, (c // 4 + .03 + .94 * v) / 4)
    def quad(s, P, c): s.poly(P, [s.cell(c, u, v) for u, v in ((0, 1), (1, 1), (1, 0), (0, 0))[:len(P)]])
    def box(s, x0, y0, z0, x1, y1, z1, c=0, top=True, k=600.):
        for a, b in (((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))): s.poly([(*a, z0), (*b, z0), (*b, z1), (*a, z1)], [s.cell(c, *q) for q in ((0, 1), (1, 1), (1, .0), (0, .0))])
        top and s.quad([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], 1)
    def cyl(s, x, y, z0, z1, r0, r1, n=8, c=0, cap=False):
        A = [2 * math.pi * (i + .5) / n for i in range(n)]
        for a, b in zip(A, A[1:] + A[:1]):
            p = lambda r, t, z: (x + r * math.cos(t), y + r * math.sin(t), z)
            if r1 < 2: s.poly([p(r0, a, z0), p(r0, b, z0), (x, y, z1)], [s.cell(c, 0, 1), s.cell(c, 1, 1), s.cell(c, .5, 0)])
            else: s.quad([p(r0, a, z0), p(r0, b, z0), p(r1, b, z1), p(r1, a, z1)], c)
        cap and s.poly([p(r1, t, z1) for t in A], [s.cell(1, .5, .5)] * n)
    def tower(s, x, y, z0, z1, r, h=0, n=8, over=1.24, taper=1.05): s.cyl(x, y, z0, z1, r * taper, r, n); s.cyl(x, y, z1, z1 + r * .55, r, r * over, n); s.cyl(x, y, z1 + r * .55, z1 + r * .8, r * over, r * over, n, 0, True); h and (s.cyl(x, y, z1 + r * .8, z1 + r * 1.4, r * .86, r * .86, n), s.cyl(x, y, z1 + r * 1.35, z1 + r * 1.4 + h * .12, r * 1.05, r * .69, n, 2), s.cyl(x, y, z1 + r * 1.4 + h * .12, z1 + r * 1.4 + h, r * .69, 0, n, 2), s.spike(x, y, z1 + r * 1.4 + h * .96, r * .05 + 2, h * .16))
    def spike(s, x, y, z, r, h): s.cyl(x, y, z, z + h, r, 0, 3, 1)
    def gable(s, x0, x1, y0, y1, z, h, ax='x'):
        T = (lambda p: p) if ax == 'x' else (lambda p: (p[1], p[0], p[2])); ym = (y0 + y1) / 2 if ax == 'x' else (x0 + x1) / 2; a0, a1, b0, b1 = (x0, x1, y0, y1) if ax == 'x' else (y0, y1, x0, x1); o = 20
        for q, e in ((b0 - o, 1), (b1 + o, -1)): s.quad([T(p) for p in ((a0, q, z - o * 1.5), (a1, q, z - o * 1.5), (a1, ym, z + h), (a0, ym, z + h))][::e], 2)
        for a in (a0 - 6, a1 + 6): s.poly([T(p) for p in ((a, b0 - 4, z - 20), (a, b1 + 4, z - 20), (a, ym, z + h + 30))], [s.cell(0, 0, 1), s.cell(0, 1, 1), s.cell(0, .5, 0)])
    def win(s, x, y, z, a, w, h, c=4, out=3.):
        """pane at x, y (foot z) that looks towards the angle a"""
        t = math.radians(a); d, e = (math.cos(t) * out, math.sin(t) * out), (-math.sin(t) * w / 2, math.cos(t) * w / 2); s.quad([(x + d[0] - e[0], y + d[1] - e[1], z), (x + d[0] + e[0], y + d[1] + e[1], z), (x + d[0] + e[0], y + d[1] + e[1], z + h), (x + d[0] - e[0], y + d[1] - e[1], z + h)], c)
    def merl(s, x0, y0, x1, y1, z, h=60, w=70):
        L = math.hypot(x1 - x0, y1 - y0); n = max(2, int(L / (w * 1.8))); u = ((x1 - x0) / L, (y1 - y0) / L)
        for i in range(n): c = L * (i + .5) / n; a, b = (x0 + u[0] * (c - w / 2), y0 + u[1] * (c - w / 2)), (x0 + u[0] * (c + w / 2), y0 + u[1] * (c + w / 2)); s.quad([(*a, z), (*b, z), (*b, z + h), (*a, z + h)], 0)
def far_picture():
    S = 1024; C = S // 4; r = np.random.default_rng(4); im = np.zeros((S, S, 3)); gl = np.zeros((S, S, 3)); y, x = np.mgrid[:C, :C] / C
    def put(c, a, g=None): j, i = c // 4 * C, c % 4 * C; im[j:j + C, i:i + C] = a; gl[j:j + C, i:i + C] = 0 if g is None else g
    nz = lambda k: np.asarray(Image.fromarray((r.random((k, k)) * 255).astype('u1')).resize((C, C), Image.BICUBIC)).astype(float)[..., None] / 255
    W = np.array([30, 27, 40.]); wall = W * (.72 + .5 * nz(9) + .16 * nz(60)) * (.8 + .35 * (1 - y))[..., None]; put(0, wall * np.where((np.sin(y * 78) > .93)[..., None], .7, 1)); put(1, W * .8); put(2, np.array([22, 21, 36.]) * (.8 + .35 * nz(24)) * np.where((np.sin(y * 150) > .7)[..., None], .75, 1.1)); put(3, W * .5)
    def pane(col, seed):
        q = np.random.default_rng(seed); a = np.zeros((C, C, 3)); xx = np.abs(x - .5) * 2; top = 1 - np.clip((xx - 0) / 1, 0, 1) ** 1.6 * .30; ins = (1 - y) < top; bars = (np.abs((x * 4) % 1 - .5) > .42) | (np.abs((y * 8) % 1 - .5) > .43); g = np.array(col) * (.75 + .5 * (1 - np.hypot(x - .5, y - .6)))[..., None]; a[ins] = g[ins]; a[bars & ins] *= .25; a[(xx > .93)] = 0; return a
    for c, col in ((4, (255, 176, 74)), (5, (255, 150, 52)), (6, (120, 96, 210)), (7, (200, 62, 60))): p = pane(col, c); put(c, W * .6 + p * .3, p * .95)
    top = 1 - (np.abs(x - .5) * 2) ** 1.8 * .45; k = np.clip(1.15 - np.hypot((x - .5) * 1.5, y - .85) * 1.25, 0, 1) * ((1 - y) < top); put(6, W * .5, np.array([210, 104, 40.]) * (k ** 1.5)[..., None])      # fire light in a gateway
    for c, n in ((8, 'tr_gothwin'), (9, 'tr_gothrose'), (10, 'tr_clockface')): a = np.asarray(Image.open(H + f'/../../../textures/{n}_luma.jpg').convert('RGB').resize((C, C), Image.LANCZOS)).astype(float); put(c, W * .5 + a * .25, np.clip(a * 1.15, 0, 255))
    j, i = 10 // 4 * C, 10 % 4 * C; yy, xx = (np.mgrid[:C, :C] - C / 2) / (C / 2); 
    for th, L, w in ((336, .74, .035), (208, .50, .05)): t = math.radians(th); u = xx * math.sin(t) - yy * math.cos(t); v = xx * math.cos(t) + yy * math.sin(t); m = (u > -.12) & (u < L) & (np.abs(v) < w); gl[j:j + C, i:i + C][m] = 0; im[j:j + C, i:i + C][m] = 8
    return Image.fromarray(im.clip(0, 255).astype('u1')), Image.fromarray(gl.clip(0, 255).astype('u1'))
def castle_far(out=None):
    """the silhouette of castle_ext + castle_ext_b + dusk_gate, same origin and size, for the view from far away"""
    s = Far(); B = -300
    # front: curtain walls, turrets, gate
    s.box(-1770, -640, B, -890, -566, 300); s.box(-1770, 566, B, -940, 640, 420); s.merl(-1640, -646, -950, -646, 300, 50); s.merl(-1640, 646, -960, 646, 420, 56); s.box(-1800, -650, B, -1720, -400, 300); s.box(-1800, 400, B, -1720, 650, 420); s.tower(-1762, 612, B, 560, 98, 330); s.cyl(-1762, -612, B, 430, 122, 112, 8, 0, True)
    s.tower(-1840, -270, B, 540, 150, 360); s.cyl(-1840, 270, B, 300, 160, 150, 8, 0, True); s.cyl(-1800, 330, 280, 500, 100, 60, 5); s.box(-1960, -120, 226, -1730, 120, 424); s.merl(-1964, -130, -1964, 130, 424, 44, 32); s.quad([(-1961, 88, 0), (-1961, -88, 0), (-1961, -88, 220), (-1961, 88, 220)], 6)
    # great hall
    s.box(-900, -400, B, -100, 400, 900, top=False); s.gable(-900, -100, -400, 400, 900, 520); s.box(-1010, -176, B, -900, 176, 400, top=False); s.poly([(-1010, 176, 400), (-1010, -176, 400), (-1010, 0, 640)], [s.cell(0, 0, 1), s.cell(0, 1, 1), s.cell(0, .5, 0)]); s.quad([(-1010, 176, 400), (-900, 176, 400), (-900, 0, 640), (-1010, 0, 640)], 2); s.quad([(-1010, -176, 400), (-1010, 0, 640), (-900, 0, 640), (-900, -176, 400)], 2)
    s.win(-1011, 0, 98, 180, 170, 300, 6); s.win(-916, 0, 714, 180, 256, 256, 9, 6); [s.win(-902, q * 262, 470, 180, 84, 420, 8) for q in (-1, 1)]; [s.win(-902, q * 96, 1040, 180, 44, 180, 8) for q in (-1, 1)]; s.win(-902, 0, 1040, 180, 56, 250, 8); [s.win(-902, q * 262, 180, 180, 54, 140, 4) for q in (-1, 1)]
    for q in (-1, 1): s.box(-980, q * 372 - 28, B, -900, q * 372 + 28, 700); s.spike(-930, q * 372, 990, 34, 300)
    s.spike(-890, 0, 1440, 26, 340)
    for i in range(5):
        c = -900 + 160 * (i + .5); s.win(c, -402, 330, -90, 60, 330, (8, 8, 4, 8, 3)[i]); i and s.box(c - 100, -470, B, c - 60, -400, 640); i and s.spike(c - 80, -430, 850, 20, 190)
    # clock tower
    s.box(-950, 402, B, -630, 722, 1700); s.box(-890, 462, 1700, -690, 662, 1960); [s.box(-790 + sx * 130 - 30, 562 + sy * 130 - 30, 1700, -790 + sx * 130 + 30, 562 + sy * 130 + 30, 1960) for sx in (-1, 1) for sy in (-1, 1)]; s.box(-958, 394, 1950, -622, 730, 1984); s.cyl(-790, 562, 1984, 2076, 206, 142, 8, 2); s.cyl(-790, 562, 2076, 2744, 142, 0, 8, 2); s.spike(-790, 562, 2700, 12, 150)
    for sx in (-1, 1):
        for sy in (-1, 1): x, y = -790 + sx * 160, 562 + sy * 160; s.cyl(x, y, 1890, 1960, 6, 40, 6); s.cyl(x, y, 1960, 2090, 40, 40, 6); s.cyl(x, y, 2085, 2350, 50, 0, 6, 2)
    s.win(-952, 562, 1380, 180, 264, 264, 10, 8); s.win(-790, 724, 1380, 90, 264, 264, 10, 8); s.win(-790, 400, 1380, -90, 264, 264, 10, 8); [s.win(-952, 562, z, 180, 40, 190, 4) for z in (150, 560, 1010)]; [s.win(-790, 724, z, 90, 40, 190, 4) for z in (560,)]
    for q in (-1, 1): s.box(-1010, 562 + q * 142 - 22, B, -950, 562 + q * 142 + 22, 900)
    s.tower(-850, -560, B, 1260, 122, 620, taper=1.14); [s.win(-850 + 122 * math.cos(math.radians(a)), -560 + 122 * math.sin(math.radians(a)), z, a, 34, 130, 4) for a, z in ((180, 420), (180, 700), (225, 560), (270, 420), (180, 1120), (315, 760))]
    # the keep, its turrets, the crossing tower
    s.box(-100, -360, B, 640, 400, 1600); s.box(-126, -386, 1590, 666, 426, 1660); s.merl(-126, -386, -126, 426, 1660, 74, 56); s.merl(666, -386, 666, 426, 1660, 74, 56); s.merl(-126, -386, 666, -386, 1660, 74, 56); s.merl(-126, 426, 666, 426, 1660, 74, 56)
    for x, y, z0, r_, h, sp in ((-100, -360, 1080, 62, 860, 460), (640, 400, 960, 70, 940, 520), (640, -360, 1180, 54, 560, 380), (-100, 400, 1240, 58, 640, 420)): s.cyl(x, y, z0, z0 + 150, 8, r_, 6); s.tower(x, y, z0 + 150, z0 + 150 + h, r_, sp, 6, taper=1.)
    for i in range(5):
        c = -304 + 152 * i; k = (4, 3, 4, 8, 4)[i]; s.win(-102, 20 + c, 1340, 180, 44, 170, k); s.win(642, 20 + c, 980, 0, 60, 260, k); s.win(270 + c, -362, 1340, -90, 44, 170, k); s.win(270 + c, -362, 980, -90, 60, 260, (8, 4, 3, 4, 8)[i]); s.win(270 + c, 402, 1340, 90, 44, 170, k); i and [s.box(270 + c - 98, y0, B, 270 + c - 52, y1, 1100, top=False) for y0, y1 in ((-440, -360), (400, 480))]
    qx, qy = 250, 130; s.cyl(qx, qy, 1640, 2360, 230, 216); s.cyl(qx, qy, 2360, 2450, 216, 250, 8, 0, True); s.merl(qx - 230, qy - 90, qx - 230, qy + 90, 2450, 60, 50); s.cyl(qx, qy, 2440, 2760, 150, 150); s.cyl(qx, qy, 2760, 2820, 150, 172, 8, 0, True); s.cyl(qx, qy, 2820, 2930, 129, 129); s.cyl(qx, qy, 2925, 3028, 158, 103, 8, 2); s.cyl(qx, qy, 3028, 3750, 103, 0, 8, 2); s.spike(qx, qy, 3700, 10, 170)
    for i in range(8):
        t = math.radians(45 * i); s.win(qx + 206 * math.cos(t), qy + 206 * math.sin(t), 2020, 45 * i, 70, 270, (8, 4, 8, 3, 8, 8, 4, 8)[i]); i % 2 == 0 and s.win(qx + 139 * math.cos(t), qy + 139 * math.sin(t), 2480, 45 * i, 40, 110, 4); u = t + math.radians(22.5); s.spike(qx + 238 * math.cos(u), qy + 238 * math.sin(u), 2270, 22, 300)
    for k in range(0, 44, 2): t = math.radians(200 + 13 * k); u = t + .47; z = 1690 + 15.4 * k; s.quad([(qx + 215 * math.cos(t), qy + 215 * math.sin(t), z), (qx + 292 * math.cos(t), qy + 292 * math.sin(t), z), (qx + 292 * math.cos(u), qy + 292 * math.sin(u), z + 31), (qx + 215 * math.cos(u), qy + 215 * math.sin(u), z + 31)], 0)
    # palace, chapel, north wing
    s.box(640, -520, B, 1420, 560, 820, top=False); s.gable(640, 1430, -520, 20, 820, 430); s.gable(640, 1430, 20, 560, 820, 380)
    for i in range(7): c = -540 + 154 * (i + .5) + 20; s.win(1422, c, 510, 0, 48, 200, (4, 3, 4, 8, 3, 4, 3)[i]); i < 5 and (s.win(718 + 156 * i, -522, 510, -90, 48, 200, (4, 3, 4, 3, 4)[i]), s.win(718 + 156 * i, 562, 510, 90, 48, 200, (3, 4, 3, 4, 4)[i]))
    s.box(-140, -1080, B, 700, -640, 600, top=False); s.gable(-140, 700, -1080, -640, 600, 470); s.box(100, -640, B, 640, -360, 420); s.cyl(700, -860, B, 520, 200, 200); s.cyl(700, -860, 520, 800, 216, 0, 8, 2); s.cyl(180, -860, 900, 1040, 52, 52, 6); s.cyl(180, -860, 1035, 1600, 66, 0, 6, 2); s.win(-142, -860, 536, 180, 208, 208, 9, 16); [s.win(-142, -860 + q * 140, 180, 180, 52, 330, 8) for q in (-1, 1)]; [s.spike(-110, -860 + q * 206, 640, 28, 260) for q in (-1, 1)]
    for i in range(5):
        c = -140 + 168 * (i + .5); s.win(c, -1082, 150, -90, 66, 370, 8 if i != 2 else 3); x = c - 84; s.box(x - 20, -1326, B, x + 20, -1270, 350); s.spike(x, -1298, 350, 22, 190); s.quad([(x, -1270, 250), (x, -1080, 470), (x, -1080, 560), (x, -1270, 340)], 0); s.quad([(x + 30, -1270, 335), (x + 30, -1080, 555), (x - 30, -1080, 555), (x - 30, -1270, 335)], 0)
        t = math.radians(-72 + 36 * i); s.win(700 + 186 * math.cos(t), -860 + 186 * math.sin(t), 130, -72 + 36 * i, 46, 330, 8)
    s.box(-610, 480, B, 420, 900, 640, top=False); s.gable(-600, 420, 480, 900, 640, 420); s.box(420, 860, B, 700, 900, 420); s.box(420, 560, B, 640, 600, 480); s.box(420, 600, B, 860, 860, 60); s.cyl(900, 940, B, 1180, 150, 128); s.cyl(900, 940, 1180, 1262, 128, 156, 8, 0, True); s.cyl(870, 960, 1262, 1540, 100, 40, 5, 0, True)
    for i in range(6): c = -610 + 172 * (i + .5); s.win(c, 902, 330, 90, 50, 220, (4, 8, 3, 4, 3, 3)[i]); i and s.box(c - 108, 900, B, c - 64, 980, 380)
    # the Count's tower and the ways through the air
    gx, gy = 1120, -440; s.cyl(gx, gy, B, 1980, 186, 150); s.cyl(gx, gy, 1980, 2140, 150, 240); s.cyl(gx, gy, 2140, 2540, 236, 240); s.cyl(gx, gy, 2540, 2580, 262, 262, 8, 0, True); s.cyl(gx, gy, 2560, 2640, 170, 170); s.cyl(gx, gy, 2636, 2724, 214, 141, 8, 2); s.cyl(gx, gy, 2724, 3340, 141, 0, 8, 2); s.spike(gx, gy, 3300, 10, 150)
    for i in range(8): t = math.radians(45 * i); s.win(gx + 226 * math.cos(t), gy + 226 * math.sin(t), 2180, 45 * i, 62, 230, (4, 8, 4, 4, 4, 8, 4, 8)[i]); s.spike(gx + 236 * math.cos(t + .39), gy + 236 * math.sin(t + .39), 2570, 20, 200)
    [s.win(gx + 160 * math.cos(math.radians(a)), gy + 160 * math.sin(math.radians(a)), z, a, 36, 140, 4) for a, z in ((180, 1000), (225, 1250), (270, 1500), (315, 1100), (180, 1720), (270, 700))]
    for (x0, y0, z0), (x1, y1, z1), w, h in (((-640, 540, 1180), (-96, 330, 1240), 84, 100), ((628, -240, 1430), (984, -400, 1500), 76, 96), ((440, 60, 2120), (908, -330, 2230), 70, 88), ((560, 400, 1090), (820, 850, 1010), 72, 90)):
        L = math.hypot(x1 - x0, y1 - y0); nx, ny = -(y1 - y0) / L * w / 2, (x1 - x0) / L * w / 2; M = [(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, z0 + (z1 - z0) * t, -26 - 110 * (2 * t - 1) ** 2) for t in (0, .33, .67, 1)]
        for a, b in zip(M, M[1:]):
            for q in (-1, 1): s.quad([(a[0] + q * nx, a[1] + q * ny, a[2] + a[3]), (b[0] + q * nx, b[1] + q * ny, b[2] + b[3]), (b[0] + q * nx, b[1] + q * ny, b[2] + h), (a[0] + q * nx, a[1] + q * ny, a[2] + h)], 0); s.quad([(a[0] + q * nx * 1.3, a[1] + q * ny * 1.3, a[2] + h), (b[0] + q * nx * 1.3, b[1] + q * ny * 1.3, b[2] + h), (b[0], b[1], b[2] + h + w * .8), (a[0], a[1], a[2] + h + w * .8)], 2)
    v = np.array(s.v, float)[:, [1, 2, 0]] / 30; f = np.array(s.f); n = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]); n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12; c = v.mean(0); N = np.zeros_like(v); [np.add.at(N, f[:, k], n) for k in range(3)]; N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12; im, gl = far_picture()
    return save('castle_far', ([(v, N, np.array(s.uv), f, 0)], [dict(im=im, glow=gl, q=90, two=1)]), out)
def sigil(kind):
    """the glowing signs of the three seals, drawn: (picture with holes, glow)"""
    from PIL import ImageDraw, ImageFilter
    S = 1024; c = S // 2; a = Image.new('L', (S, S), 0); d = ImageDraw.Draw(a); P = lambda r, t: (c + r * math.sin(t), c - r * math.cos(t)); ring = lambda r, w: d.ellipse((c - r, c - r, c + r, c + r), outline=255, width=w)
    ring(500, 26); ring(446, 10)
    for i in range(24): t = i * math.pi / 12; d.line([P(446, t), P(486, t)], fill=255, width=12)
    if kind == 'drowned':                                                    # a drop over three waves
        d.polygon([P(330, 0), (c + 120, c - 40), (c + 96, c + 60), (c, c + 104), (c - 96, c + 60), (c - 120, c - 40)], fill=255); d.ellipse((c - 122, c - 130, c + 122, c + 108), fill=255); d.ellipse((c - 70, c - 70, c + 70, c + 60), fill=0); d.ellipse((c - 30, c - 34, c + 30, c + 24), fill=255)
        for y in (170, 240, 310): w = math.sqrt(max(1, 400 ** 2 - y * y)); d.line([(c + x, c + y + 26 * math.sin(x / 38.)) for x in range(int(-w), int(w), 6)], fill=255, width=24)
    elif kind == 'sun':
        for i in range(16): t = i * math.pi / 8; L = 400 if i % 2 == 0 else 320; d.polygon([P(190, t - .13), P(L, t), P(190, t + .13)], fill=255)
        d.ellipse((c - 180, c - 180, c + 180, c + 180), fill=255); d.ellipse((c - 146, c - 146, c + 146, c + 146), fill=0); d.polygon([(c - 120, c), (c - 40, c - 62), (c + 40, c - 62), (c + 120, c), (c + 40, c + 62), (c - 40, c + 62)], fill=255); d.ellipse((c - 44, c - 44, c + 44, c + 44), fill=0); d.ellipse((c - 18, c - 40, c + 18, c + 40), fill=255)
    else:                                                                    # hammer over a wheel
        for i in range(12): t = i * math.pi / 6; d.polygon([P(300, t - .15), P(396, t - .09), P(396, t + .09), P(300, t + .15)], fill=255)
        d.ellipse((c - 310, c - 310, c + 310, c + 310), fill=255); d.ellipse((c - 250, c - 250, c + 250, c + 250), fill=0); d.polygon([(c - 170, c - 190), (c + 170, c - 190), (c + 210, c - 140), (c + 170, c - 60), (c - 170, c - 60), (c - 210, c - 140)], fill=255); d.rectangle((c - 34, c - 60, c + 34, c + 230), fill=255); d.line([(c - 120, c - 125), (c + 120, c - 125)], fill=0, width=16)
    a = np.asarray(a.resize((512, 512), Image.LANCZOS)).astype(float) / 255; b = np.asarray(Image.fromarray((a * 255).astype('u1')).filter(ImageFilter.GaussianBlur(9))).astype(float) / 255; col = {'drowned': (60, 235, 225), 'sun': (255, 205, 70), 'forge': (255, 96, 28)}[kind]; hot = np.clip(b * 1.5 - .55, 0, 1)[..., None]; g = np.array(col) * (.55 + .6 * a[..., None]) * (1 - hot * .55) + 255 * hot * .55
    im = np.dstack([g * .5, np.where(a > .35, 255, 0)]).clip(0, 255).astype('u1'); return Image.fromarray(im, 'RGBA'), Image.fromarray((g * (a > .2)[..., None]).clip(0, 255).astype('u1'))
def seal(kind, tilt, off):
    """one seal of the Thorn Gate as a model that glows: a sign 92 across on a chain of light 236 long, tilt degrees; it faces +-x. off = where the sign sits on the chain"""
    im, gl = sigil(kind); W = Image.new('RGBA', (512, 640), (0, 0, 0, 0)); G2 = Image.new('RGB', (512, 640)); W.paste(im, (0, 0)); G2.paste(gl, (0, 0)); c = np.asarray(gl).reshape(-1, 3).max(0)
    from PIL import ImageDraw
    d, e = ImageDraw.Draw(W), ImageDraw.Draw(G2); q = tuple(int(x) for x in c)
    for i in range(4): x = i * 128; d.rounded_rectangle((x + 4, 540, x + 116, 612), 34, outline=(*q, 255), width=17); e.rounded_rectangle((x + 4, 540, x + 116, 612), 34, outline=q, width=17); d.line([(x + 104, 576), (x + 140, 576)], fill=(*q, 255), width=17); e.line([(x + 104, 576), (x + 140, 576)], fill=q, width=17)
    def out(o=None):
        V, N, U, F = [], [], [], []; t = math.radians(tilt); u, v = np.array([math.cos(t), math.sin(t)]), np.array([-math.sin(t), math.cos(t)])
        def quad(cx, w, h, x, a0, a1, b0, b1, up=False):
            k = len(V)
            for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1)): p = (np.array([cx * u[0] + i * w / 2, cx * u[1] + j * h / 2]) if up else u * (cx + i * w / 2) + v * j * h / 2); V.append((p[0] / 30, p[1] / 30, x / 30)); N.append((0, 0, 1)); U.append((a1 if i > 0 else a0, b0 if j > 0 else b1))
            F.extend([(k, k + 1, k + 2), (k, k + 2, k + 3)])
        for i in range(4): quad(-88.5 + 59 * i, 59, 9, 0, 0, 1, 540 / 640, 612 / 640)
        quad(off, 92, 92, 1.2, 0, 1, 0, .8, True); return save('dusk_seal_' + kind, ([(np.array(V), np.array(N), np.array(U), np.array(F), 0)], [dict(im=W, png=1, cut=1, glow=G2, q=88)]), o)
    return out
# ------------------------------------------------------------------------------------------------------------------ wood
class Wood:
    """tubes along paths in game units (z up), smooth, bark running along them"""
    def __init__(s, seed): s.V, s.N, s.U, s.F, s.n = [], [], [], [], 0; s.r = np.random.default_rng(seed)
    def add(s, V, N, U, F): s.V.append(np.asarray(V, float)); s.N.append(np.asarray(N, float)); s.U.append(np.asarray(U, float)); s.F.append(np.asarray(F, int).reshape(-1, 3) + s.n); s.n += len(V)
    def tube(s, P, R, n=7, wob=.12, vlen=170., urep=1, flat=None, u0=0.):
        P = np.asarray(P, float); T = np.gradient(P, axis=0); L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]; x = np.cross(T[0], (0, 0, 1.) if abs(unit(T[0])[2]) < .9 else (1., 0, 0)); V, U, F = [], [], []; ph = s.r.random(3) * 6.28
        for k in range(len(P)):
            t = unit(T[k]); x = unit(x - t * (x @ t)); y = np.cross(t, x)
            for j in range(n + 1): q = 2 * math.pi * j / n; rr = R[k] * (1 + wob * (math.cos(2 * q + ph[0] + k * .5) + .7 * math.cos(3 * q + ph[1] - k * .4) + .5 * math.sin(k * 1.7 + ph[2]))); V.append(P[k] + (x * math.cos(q) + y * math.sin(q)) * rr); U.append((u0 + j / n * urep, -L[k] / vlen))
        for k in range(len(P) - 1):
            for j in range(n): a = k * (n + 1) + j; b = a + n + 1; F += [(a, a + 1, b + 1), (a, b + 1, b)] if R[k + 1] > .01 else [(a, a + 1, b)]
        V = np.array(V); F = np.array(F); N = np.zeros_like(V); f = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); [np.add.at(N, F[:, c], f) for c in range(3)]
        for k in range(len(P)): a = k * (n + 1); q = N[a] + N[a + n]; N[a] = N[a + n] = q
        s.add(V, N / (np.linalg.norm(N, axis=1, keepdims=True) + 1e-9), U, F)
    def thorns(s, P, R, k, L=(1.2, 2.1), out=6):
        P = np.asarray(P, float); q = s.r
        for _ in range(k): i = q.integers(0, len(P) - 1); t = q.random(); p = P[i] + (P[i + 1] - P[i]) * t; rr = R[i] + (R[i + 1] - R[i]) * t; d = unit(P[i + 1] - P[i]); e = unit(np.cross(d, q.normal(size=3))); l = rr * q.uniform(*L) + out; s.tube([p + e * rr * .6, p + e * (rr + l * .4) + d * l * .06, p + e * (rr + l) + d * l * .30], [rr * .40 + 1, rr * .22 + .6, 0], 4, 0, 60.)
    def arr(s): return tuple(np.concatenate(q) for q in (s.V, s.N, s.U, s.F))
def out3(W): V, N, U, F = W.arr(); return V[:, [1, 2, 0]] / 30, N[:, [1, 2, 0]], U, F
def darkbark(k=(.62, .56, .62), size=512, grey=.55):
    a = np.asarray(pic('tr_bark.jpg', size)).astype(float); a = a * (1 - grey) + a.mean(2, keepdims=True) * grey; return Image.fromarray((a * np.array(k)).clip(0, 255).astype('u1')), Image.open(H + '/../../../textures/tr_bark_norm.jpg').convert('RGB').resize((size, size), Image.LANCZOS)
def briar(out=None):
    """the stems of the Thorn Gate (dusk_props.thorn_gate): origin and size of the prop"""
    W = Wood(77); r = W.r; hw = 80; stem = lambda P, r0, r1, k, n=8: (lambda R: (W.tube(P, R, n, .10), W.thorns(P, R, k)))(np.linspace(r0, r1, len(P)))
    for s in (-1, 1):
        for x, k in ((-40, 1.), (36, .9)): stem([(x, s * (hw + 40), -50), (x * .9, s * (hw + 24), 20), (x * 1.1, s * (hw + 30), 90), (x, s * (hw + 12), 150), (x * .8, s * (hw - 26), 200), (x * .6, s * 8, 236), (x * .8, -s * 44, 258), (x, -s * 96, 262), (x * 1.3, -s * 150, 238)], 33 * k, 8 * k, 13)
    for i, y in enumerate((-272, -236, -196, -160, -128, 124, 152, 190, 228, 268)):
        s = 1 if y < 0 else -1; x = (-52, 46, -46, 54, -40)[i % 5]; a = r.uniform(.6, 1.3); T = r.uniform(400, 470); P = [(x, y, -50)]
        for j in range(1, 9): t = j / 8; yy = y + s * a * 100 * t ** 1.5 + 26 * math.sin(t * 7 + i * 1.7); zz = -50 + (T + 50) * t; yy = yy if zz > 240 or abs(yy) > hw + 30 else math.copysign(hw + 30, yy); P.append((x * (1 + .25 * math.sin(t * 6 + i)), yy, zz))
        stem(P + [(P[-1][0] * 1.3, P[-1][1] + s * 50, T + r.uniform(-14, 30)), (P[-1][0] * 1.7, P[-1][1] + s * 84, T - 26)], r.uniform(20, 31), 3, 9, 7)
    for i in range(13):
        y = -250 + 42 * i; z = r.uniform(270, 420) if abs(y) < 150 else r.uniform(60, 420); x = (-58, 56, -50, 60)[i % 4]; z2 = max(z + r.uniform(-90, 90), 270 if abs(y + 90) < 150 else 40); stem([(x * .7, y - 90, z), (x, y - 40, z + r.uniform(-6, 40)), (x * 1.15, y + 14, (z + z2) / 2 + r.uniform(-20, 30)), (x, y + 64, z2 - 10), (x * .6, y + 110, z2)], r.uniform(8, 14), 4, 5, 6)
    for sx in (-1, 1):
        for y in (-236, -128, 134, 218): stem([(sx * 30, y, 14), (sx * 84, y + 16, 12), (sx * 134, y - 8, 4), (sx * 180, y + 12, -16)], 15, 4, 3, 6)
    im, no = darkbark((.52, .45, .53)); return save('dusk_briar', ([(*out3(W), 0)], [dict(im=im, norm=no, q=86)]), out)
def twigs(size=512, seed=3):
    """four sprays of bare twigs, root of each at the lower edge; holes by alpha"""
    from PIL import ImageDraw, ImageFilter
    S = size * 2; im = Image.new('L', (S, S), 0); d = ImageDraw.Draw(im); r = np.random.default_rng(seed); C = S // 2
    def grow(x, y, a, l, w, k, box):
        n = 5
        for i in range(n):
            a += r.normal() * .16; x2, y2 = x + math.sin(a) * l / n, y - math.cos(a) * l / n
            if not (box[0] + 6 < x2 < box[2] - 6 and box[1] + 6 < y2 < box[3]): return
            d.line([(x, y), (x2, y2)], fill=255, width=max(6, int(w * (1 - .5 * i / n)))); x, y = x2, y2
            if k and i and r.random() < .62: grow(x, y, a + r.choice([-1, 1]) * r.uniform(.5, 1.05), l * r.uniform(.40, .62), w * .62, k - 1, box)
        if k > 1: grow(x, y, a + r.uniform(-.5, .5), l * .5, w * .55, k - 1, box)
    for c in range(4): bx = (c % 2 * C, c // 2 * C, c % 2 * C + C, c // 2 * C + C); [grow(bx[0] + C * .5, bx[3] - 2, r.uniform(-.2, .2) + e, C * .62, 17, 2, bx) for e in ((-.35, .3) if c % 2 else (0,))]
    a = np.asarray(im.resize((size, size), Image.LANCZOS)).astype(float); n = np.asarray(Image.fromarray((r.random((size, size)) * 255).astype('u1')).filter(ImageFilter.GaussianBlur(1.5))).astype(float) / 255; col = np.array([58, 50, 52.]) * (.55 + .9 * n)[..., None]
    return Image.fromarray(np.dstack([col, np.where(a > 70, 255, 0)]).clip(0, 255).astype('u1'), 'RGBA')
class Cards:
    def __init__(s, seed): s.V, s.N, s.U, s.F = [], [], [], []; s.r = np.random.default_rng(seed)
    def add(s, p, d, size, droop=0.):
        """a spray that grows from p in the direction d"""
        q = s.r; d = unit(np.asarray(d, float) + (0, 0, -droop)); t = unit(np.cross(d, q.normal(size=3))); c = q.integers(0, 4); u0, v0 = c % 2 * .5, c // 2 * .5; o = len(s.V); n = unit(np.cross(t, d)); f = q.random() < .5
        for a, b in ((-.5, 0), (.5, 0), (.5, 1), (-.5, 1)): s.V.append(np.asarray(p) + t * a * size + d * (b * size - size * .06)); s.N.append(unit(n * .5 + (0, 0, .8))); s.U.append((u0 + (.5 - a if f else a + .5) * .5, v0 + (1 - b) * .5))
        s.F += [(o, o + 1, o + 2), (o, o + 2, o + 3)]
    def arr(s): V = np.array(s.V)[:, [1, 2, 0]] / 30; return V, np.array(s.N)[:, [1, 2, 0]], np.array(s.U), np.array(s.F)
def wander(r, p, d, l, n, wob, up=0., grav=0.):
    P = [np.asarray(p, float)]; d = unit(np.asarray(d, float))
    for i in range(n): d = unit(d + r.normal(size=3) * wob + (0, 0, up - grav * i / n)); P.append(P[-1] + d * l / n)
    return np.array(P), d
def deadtree(name, seed, H, r0, trunk, limbs, sub, roots=4, lean=(0, 0), wind=(0, 0), tw=70, grav=0., wob=.22, fork=None, rl=1.):
    """a bare twisted tree: H = height of the trunk, r0 = its radius, limbs / sub = how many big and small branches"""
    W, C = Wood(seed), Cards(seed); r = W.r; wd = np.array([*wind, 0.]); K = trunk; t = np.linspace(0, 1, K + 1); ph = r.random(4) * 6.28; P = np.c_[lean[0] * t ** 1.4 + r0 * .9 * np.sin(t * 5 + ph[0]) * t, lean[1] * t ** 1.4 + r0 * .9 * np.sin(t * 6 + ph[1]) * t, -26 + t * (H + 26)]
    R = r0 * np.interp(t, (0, .08, .2, .7, 1), (1.9, 1.35, 1., .72, .42)); W.tube(P, R, 9, .13, 150., 1); tips = []
    for i in range(roots): a = i * 2 * math.pi / roots + r.uniform(-.3, .3); d = np.array([math.cos(a), math.sin(a), 0]); W.tube([d * r0 * .5 + (0, 0, r0 * 1.5), d * r0 * 1.7 + (0, 0, r0 * .5), d * r0 * (1.7 + 1.4 * rl), d * r0 * (1.7 + 2.7 * rl) - (0, 0, r0 * .9)], [r0 * .55, r0 * .46, r0 * .30, r0 * .1], 5, .1)
    at = lambda z: np.array([np.interp(z, P[:, 2], P[:, c]) for c in range(3)])
    for i in range(limbs):
        top = i >= limbs - 2; z = H * (r.uniform(.42, .92) if not top else .985); a = i * 2.4 + ph[2] + r.uniform(-.3, .3); el = r.uniform(.15, .75) if not top else r.uniform(.8, 1.2); L = H * r.uniform(.62, .98) * (1.15 - .4 * z / H) if H > 200 else r.uniform(150, 230); d = np.array([math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el)]) + wd; rr = r0 * (.44 if not top else .40)
        Q, e = wander(r, at(z), d, L, 5, wob, .10, grav); W.tube(Q, rr * np.linspace(1, .22, 6) ** .9, 6, .10); tips.append((Q[-1], e, 1.)); tips.append((Q[4], unit(e + r.normal(size=3) * .5), .8))
        for k in range(sub):
            j = 2 + (k % 4) if k < 4 else 3; p = Q[min(j, 5)]; b = unit(unit(Q[min(j, 5)] - Q[min(j, 5) - 1]) + r.normal(size=3) * .75 + wd * .6 + (0, 0, .15 - grav)); q, e2 = wander(r, p, b, L * r.uniform(.30, .52), 3, wob * 1.1, .05, grav * 1.4); W.tube(q, rr * (.42 - .05 * k) * np.linspace(1, .18, 4), 4, 0); tips.append((q[-1], e2, .9)); k % 2 == 0 and tips.append((q[2], unit(e2 + r.normal(size=3) * .6), .7))
    for p, d, k in tips: C.add(p, d, tw * k * r.uniform(.8, 1.25), grav * .6)
    if fork: fork(W, C, at)
    return W, C
def savetree(name, W, C, out, extra=(), mats=(), k=(.60, .55, .60)): im, no = darkbark(k); return save(name, ([(*out3(W), 0), (*C.arr(), 1), *extra], [dict(im=im, norm=no, q=86, name='duskbark'), dict(im=twigs(), png=1, cut=1, name='dusktwigs'), *mats]), out)
def tree1(out=None): return savetree('tree_dusk1', *deadtree('1', 101, 300, 19, 8, 6, 3, 4, (70, 20), (.35, .1), 104, wob=.27), out)      # bent by the wind, all its arms on one side
def tree2(out=None): return savetree('tree_dusk2', *deadtree('2', 116, 210, 22, 7, 7, 3, 5, (-26, 30), (0, 0), 96, .05, .30, rl=.8), out)      # broad, clawing upwards
def tree3(out=None): return savetree('tree_dusk3', *deadtree('3', 131, 150, 27, 6, 5, 3, 6, (18, -24), (0, 0), 88, .10, .36, rl=.45), out)      # an old stump of a tree, thick and crooked
def tree4(out=None): return savetree('tree_dusk4', *deadtree('4', 149, 420, 17, 10, 8, 2, 4, (30, -46), (0, 0), 112, .30, .24), out)      # tall and thin, its branches hang
def tree_hanging(out=None):
    """the hanging tree of Harrow: a giant, five great arms, lanterns and empty ropes. About 640 across, 560 high"""
    ex = Wood(9); L = Wood(10); HG = []
    def arms(W, C, at):
        r = W.r
        for i, (a, z, l) in enumerate(((.3, 150, 330), (1.5, 190, 290), (2.9, 168, 340), (4.1, 205, 270), (5.3, 160, 310))):
            Q, e = wander(r, at(z), (math.cos(a), math.sin(a), .30), l, 8, .13, -.02); W.tube(Q, 30 * np.linspace(1, .16, 9) ** .8, 8, .12)
            for j in (3, 4, 5, 6, 7): b = unit((Q[j] - Q[j - 1]) / 40 + r.normal(size=3) * .7 + (0, 0, .7)); q, e2 = wander(r, Q[j], b, r.uniform(90, 170), 4, .28, .05); W.tube(q, (11 - j) * np.linspace(1, .15, 5), 5, 0); C.add(q[-1], e2, 84); C.add(q[3], unit(e2 + r.normal(size=3) * .6), 66)
            C.add(Q[-1], e, 90); HG.append((Q[5], i)); HG.append((Q[7], i + 5))
    W, C = deadtree('h', 171, 260, 62, 9, 6, 3, 8, (30, 20), (0, 0), 104, .02, .26, fork=arms, rl=.30); gl = []
    for p, i in HG:
        l = 60 + (i * 37) % 60; q = p - (0, 0, l); ex.tube([p, (p + q) / 2 + (2, 1, 0), q], [1.6, 1.6, 1.6], 4, 0, 30.)
        if i % 3 == 0:                                                       # an old iron lantern, still lit
            L.tube([q, q - (0, 0, 4), q - (0, 0, 4.1)], [2, 6.5, 6.5], 4, 0); L.tube([q - (0, 0, 17), q - (0, 0, 19)], [6.5, 5], 4, 0); gl.append(q - (0, 0, 10.5))
        else:
            n = 9; c = q - (0, 0, 11); ex.tube([c + (8 * math.sin(2 * math.pi * k / n), 0, 11 * math.cos(2 * math.pi * k / n)) for k in range(n + 1)], [1.5] * (n + 1), 4, 0, 30.); ex.tube([q + (0, 0, 7), q - (0, 0, 1)], [2.6, 2.4], 5, 0, 30.)
    V, N, U, F = [], [], [], []
    for c in gl:
        for a in range(4): t = a * math.pi / 2 + math.pi / 4; d = np.array([math.cos(t), math.sin(t), 0]); e = np.array([-math.sin(t), math.cos(t), 0]); o = len(V); V += [c + d * 3.9 + e * x * 3.9 + (0, 0, z * 6.4) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))]; N += [d] * 4; U += [(0, 1), (1, 1), (1, 0), (0, 0)]; F += [(o, o + 1, o + 2), (o, o + 2, o + 3)]
    y, x = np.mgrid[:64, :64] / 63.; g = np.clip(1.2 - np.hypot(x - .5, y - .6) * 1.5, 0, 1)[..., None] * np.array([255, 176, 80.]); g[(x < .08) | (x > .92) | (np.abs(x - .5) < .04) | (np.abs(y - .5) < .04)] = (12, 10, 9); gi = Image.fromarray(g.clip(0, 255).astype('u1')); ir = pic('tr_iron.jpg', 128); rp = Image.fromarray((np.asarray(pic('tr_thatch.jpg', 128)).astype(float) * .45).astype('u1'))
    print('lanterns at', [tuple(int(v) for v in p) for p in gl])
    return savetree('tree_hanging', W, C, out, [(*out3(ex), 2), (*out3(L), 3), (np.array(V)[:, [1, 2, 0]] / 30, np.array(N)[:, [1, 2, 0]], np.array(U), np.array(F), 4)], [dict(im=rp, name='rope'), dict(im=ir, name='iron'), dict(im=gi, glow=gi, name='lanternglow')])
ALL = {'dusk_bells': bells, 'tree_dusk1': tree1, 'tree_dusk2': tree2, 'tree_dusk3': tree3, 'tree_dusk4': tree4, 'tree_hanging': tree_hanging, 'dusk_briar': briar, 'dusk_seal_drowned': seal('drowned', 45, -34), 'dusk_seal_sun': seal('sun', -45, -34), 'dusk_seal_forge': seal('forge', 0, 40), 'castle_far': castle_far, 'dusk_st_count': count, 'dusk_cage': cage, 'dusk_skel_sit': skel_sit, 'dusk_skel_chair': skel_chair, 'dusk_skel_lie': skel_lie, 'dusk_st_knight': knight, 'dusk_st_angel': angel, 'dusk_st_garg': garg}
if __name__ == '__main__':
    a = sys.argv[1:]; o = a[a.index('-o') + 1] + '/' if '-o' in a else None
    for n in [q for q in a if q in ALL] or ([] if [q for q in a if q[0] != '-' and q != (o or '')[:-1]] else ALL): ALL[n](o)
