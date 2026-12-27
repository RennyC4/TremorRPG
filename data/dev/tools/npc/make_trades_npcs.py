"""The town cooks (models/chef_m.glb) and blacksmiths (models/smith_m.glb), 2026-12-27.
   python make_trades_npcs.py ../../../models
chef_m = banker_m in a white double-breasted jacket, with a toque, apron, neckerchief, moustache and a belly.
smith_m = lumberjack_m in dark, scorched leather with a leather apron, grey beard and a hammer in his hand.
Everything is modelled in the T pose the two bodies are bound in (metres, y up, front = +z) and skinned to their own skeleton, so
their idle animations work unchanged."""
import os, sys
import numpy as np
from PIL import Image
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '../monsters'))
from glbkit import Glb


class Extra:
    """added geometry: one mesh part, one small colour atlas (a column per colour)"""
    COL = {'white': (232, 228, 216), 'cloth': (214, 208, 192), 'red': (150, 34, 30), 'hair': (62, 44, 34), 'leather': (74, 47, 30), 'leather2': (52, 34, 24),
           'iron': (92, 94, 100), 'wood': (120, 82, 48), 'gold': (178, 134, 60), 'soot': (40, 34, 32)}

    def __init__(s, g):
        s.g = g; j = g.j; p = j['meshes'][0]['primitives'][0]['attributes']
        s.V = g.get(p['POSITION']).astype(float); s.N = g.get(p['NORMAL']).astype(float); s.UV = g.get(p['TEXCOORD_0']).astype(float)
        s.J = g.get(p['JOINTS_0']).astype(int); s.W = g.get(p['WEIGHTS_0']).astype(float); s.W /= s.W.sum(1, keepdims=True); s.T = g.get(j['meshes'][0]['primitives'][0]['indices']).reshape(-1, 3).astype(int)
        s.names = [j['nodes'][k]['name'].split(':')[-1] for k in j['skins'][0]['joints']]; s.tree = cKDTree(s.V); s.out = []

    def bone(s, n): return s.names.index(n)

    def add(s, V, T, col, w=None, bone=None, shade=None):
        """w: (joints, weights) per vertex, or bone name"""
        V = np.asarray(V, float); T = np.asarray(T, int)
        if bone: J = np.zeros((len(V), 4), int); J[:, 0] = s.bone(bone); W = np.zeros((len(V), 4)); W[:, 0] = 1
        else: J, W = w
        n = np.zeros_like(V); f = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]])
        for k in range(3): np.add.at(n, T[:, k], f)
        n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
        # painted shading, or white cloth in even light is one flat patch: darker underneath and in the hollows, lighter on the ridges
        a = np.zeros(len(V)); c = np.zeros_like(V)
        for k in range(3):
            for q in (1, 2): np.add.at(c, T[:, k], V[T[:, (k + q) % 3]]); np.add.at(a, T[:, k], 1)
        c = c / np.maximum(a, 1)[:, None] - V; hollow = (c * n).sum(1) / (np.linalg.norm(c, axis=1) + 1e-6)
        sh = np.clip(.60 + .30 * n[:, 1] + .12 * n[:, 2] - (.9 * hollow if shade is None else shade), 0, 1)
        u = (list(s.COL).index(col) + .08 + .84 * sh) / len(s.COL); s.out.append((V, n, np.stack([u, V[:, 1] * 1.7 + V[:, 0] * .9], 1), T, J, W))

    def near(s, P, k=8):
        d, i = s.tree.query(P, k=k); a = 1 / (d + .004); a /= a.sum(1, keepdims=True); full = np.zeros((len(P), len(s.names)))
        for q in range(k):
            for c in range(4): np.add.at(full, (np.arange(len(P)), s.J[i[:, q], c]), a[:, q] * s.W[i[:, q], c])
        return s.pack(full)

    def pack(s, full):
        J = np.argsort(-full, 1)[:, :4]; W = np.take_along_axis(full, J, 1); return J, W / W.sum(1, keepdims=True)

    def rings(s, R, col, close=(True, True), **k):
        """R: list of rings (n,3); quads between them, caps"""
        n = len(R[0]); V = np.concatenate(R); T = []
        for a in range(len(R) - 1):
            for i in range(n): b = (i + 1) % n; T += [[a*n+i, a*n+b, (a+1)*n+b], [a*n+i, (a+1)*n+b, (a+1)*n+i]]
        for e, r in ((0, 0), (1, len(R) - 1)):
            if close[e]: c = len(V); V = np.concatenate([V, [np.mean(R[r], 0)]]); T += [[c, r*n+(i+1) % n, r*n+i] if e == 0 else [c, r*n+i, r*n+(i+1) % n] for i in range(n)]
        s.add(V, T, col, **k)

    def front(s, x, y, band=.05):
        """z of the body's front at (x,y): the foremost vertex near there"""
        m = (np.abs(s.V[:, 0] - x) < band) & (np.abs(s.V[:, 1] - y) < band); return s.V[m, 2].max() if m.any() else np.nan

    def apron(s, y0, y1, half, col, skip=.012, below=None):
        """a cloth hanging in front of the body from y1 down to y0; half(y) = half its width"""
        ny, nx = 44, 25; Y = np.linspace(y1, y0, ny); Z = np.zeros((ny, nx)); X = np.zeros((ny, nx))
        for a, y in enumerate(Y):
            for b in range(nx): X[a, b] = (b / (nx - 1) * 2 - 1) * half(y); Z[a, b] = s.front(X[a, b], y, .035)
        Z = np.where(np.isnan(Z), np.nanmin(Z), Z); Z = np.maximum(Z, gaussian_filter(Z, 1.4)); hip = below if below else y0
        for a in range(1, ny):  # below the belt it hangs from the hips, it doesn't go in between the legs
            if Y[a] < hip: Z[a] = np.maximum(Z[a], Z[a - 1] * .985)
        Z = gaussian_filter(Z, 2.6) + skip; edge = np.abs(np.linspace(-1, 1, nx)); Z -= .02 * edge ** 6
        F = np.stack([X, np.repeat(Y[:, None], nx, 1), Z], -1).reshape(-1, 3); B = F - [0, 0, .007]; full = np.zeros((len(F), len(s.names)))
        J, W = s.near(F); np.add.at(full, (np.arange(len(F))[:, None], J), W)
        t = np.clip((hip - F[:, 1]) / .18, 0, 1)[:, None]; legs = np.zeros_like(full); k = np.clip(F[:, 0] / .3 + .5, 0, 1); legs[:, s.bone('Hips')] = .5; legs[:, s.bone('LeftUpLeg')] = .5 * k; legs[:, s.bone('RightUpLeg')] = .5 * (1 - k)
        full = full * (1 - t) + legs * t
        for n in s.names:  # no arms or fingers in the cloth
            if 'Arm' in n or 'Hand' in n: full[:, s.bone(n)] = 0
        full[:, s.bone('Spine2')] += 1e-3; w = s.pack(full); T = []
        for a in range(ny - 1):
            for b in range(nx - 1): i = a*nx+b; T += [[i, i+nx, i+nx+1], [i, i+nx+1, i+1]]
        T = np.array(T); n = len(F); O = [(0, b) for b in range(nx)] + [(a, nx-1) for a in range(1, ny)] + [(ny-1, b) for b in range(nx-2, -1, -1)] + [(a, 0) for a in range(ny-2, 0, -1)]; O = [a*nx+b for a, b in O]; R = []
        for i, o in enumerate(O): q = O[(i+1) % len(O)]; R += [[o, n+o, n+q], [o, n+q, q]]
        fold = .16 * np.clip((hip + .04 - F[:, 1]) / .2, 0, 1) * (.5 + .5 * np.sin(F[:, 0] * 62 + 1.7 * np.sin(F[:, 1] * 7))) + .22 * np.exp(-((F[:, 1] - 1.0) / .03) ** 2)
        s.add(np.concatenate([F, B]), np.concatenate([T, T[:, ::-1] + n, R]), col, shade=np.concatenate([fold, fold + .2]), w=(np.concatenate([w[0]]*2), np.concatenate([w[1]]*2)))
        return F.reshape(ny, nx, 3)

    def belt(s, y, h, col, out=.012, n=40):
        """a strap round the waist"""
        R = []
        for dy, o in ((-h/2, out*.4), (-h/2, out), (h/2, out), (h/2, out*.4)):
            r = []
            for a in np.linspace(0, 2*np.pi, n, endpoint=False):
                d = np.array([np.sin(a), 0, np.cos(a)]); m = (np.abs(s.V[:, 1] - y) < .03) & (np.abs(s.V[:, 0]) < .3); q = s.V[m]; r.append((q[:, [0, 2]] @ d[[0, 2]]).max())
            r = gaussian_filter(np.array(r), 1, mode='wrap'); r = r + o
            ang = np.linspace(0, 2*np.pi, n, endpoint=False); R.append(np.stack([np.sin(ang)*r, np.full(n, y+dy), np.cos(ang)*r], 1) * [.97, 1, 1])
        s.rings(R, col, (False, False), w=s.near(np.concatenate(R)))

    def box(s, c, half, col, R=np.eye(3), **k):
        P = np.array([[x, y, z] for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)], float) * half; F = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        V = []; T = []
        for f in F: i = len(V); V += [P[q] for q in f]; T += [[i, i+1, i+2], [i, i+2, i+3]]
        s.add(np.array(V) @ np.asarray(R).T + c, T, col, **k)

    def tube(s, P, r, col, n=8, **k):
        P = np.asarray(P, float); R = []
        for i, p in enumerate(P):
            d = P[min(i+1, len(P)-1)] - P[max(i-1, 0)]; d /= np.linalg.norm(d); u = np.cross(d, [0, 1, .01]) if abs(d[1]) < .9 else np.cross(d, [1, 0, 0]); u /= np.linalg.norm(u); v = np.cross(d, u); q = r[i] if np.ndim(r) else r
            R.append(np.array([p + q*(np.cos(a)*u + np.sin(a)*v) for a in np.linspace(0, 2*np.pi, n, endpoint=False)]))
        s.rings(R, col, **k)

    def finish(s, tex, path, name):
        g = s.g; j = g.j; W = 16 * len(s.COL); a = np.zeros((128, W, 3), float); r = np.random.default_rng(4)
        nz = gaussian_filter(r.standard_normal((128, W)), (3, .7), mode='wrap'); nz /= np.abs(nz).max()
        for i, c in enumerate(s.COL.values()): a[:, i*16:i*16+16] = np.array(c) * (1 + .13 * nz[:, i*16:i*16+16, None]) * np.linspace(.42, 1.06, 16)[None, :, None]
        # the body's own texture
        import io
        f = io.BytesIO(); Image.fromarray(tex.clip(0, 255).astype(np.uint8)).resize((1024, 1024), Image.LANCZOS).save(f, 'JPEG', quality=90); j['images'][0].update({'bufferView': g.view(f.getvalue()), 'mimeType': 'image/jpeg'})
        p = j['meshes'][0]['primitives'][0]; at = p['attributes']; at['POSITION'] = g.add(s.V.astype(np.float32), 'VEC3'); at.pop('TANGENT', None); at['NORMAL'] = g.add(s.N.astype(np.float32), 'VEC3')
        m = g.material(g.texture(Image.fromarray(a.clip(0, 255).astype(np.uint8)), name + '_extra', 92), name + '_extra', .82)
        V, N, U, T, J, WW = zip(*s.out); o = np.cumsum([0] + [len(v) for v in V[:-1]]); T = np.concatenate([t + k for t, k in zip(T, o)])
        j['meshes'][0]['primitives'].append({'attributes': {'POSITION': g.add(np.concatenate(V).astype(np.float32), 'VEC3'), 'NORMAL': g.add(np.concatenate(N).astype(np.float32), 'VEC3'), 'TEXCOORD_0': g.add(np.concatenate(U).astype(np.float32), 'VEC2'),
            'JOINTS_0': g.add(np.concatenate(J).astype(np.uint16), 'VEC4'), 'WEIGHTS_0': g.add(np.concatenate(WW).astype(np.float32), 'VEC4')}, 'indices': g.add(T.reshape(-1, 1).astype(np.uint32), 'SCALAR', 34963), 'material': m})
        used = set()
        for me in j['meshes']:
            for q in me['primitives']: used |= set(q['attributes'].values()) | {q['indices']}
        for sk in j['skins']: used.add(sk['inverseBindMatrices'])
        for an in j['animations']:
            for sa in an['samplers']: used |= {sa['input'], sa['output']}
        g.drop_accessors(set(range(len(j['accessors']))) - used); g.save(path); print(path, os.path.getsize(path), 'extra verts', sum(len(v) for v in V))


def lum(t): return t @ [.3, .59, .11]


def paint(s, tex, mask_v, fn):
    """apply fn to the texels of all triangles whose corners are all in mask_v"""
    from PIL import ImageDraw
    H, W = tex.shape[:2]; m = Image.new('L', (W, H)); d = ImageDraw.Draw(m)
    for t in s.T[mask_v[s.T].all(1)]: d.polygon([tuple(s.UV[i] * [W, H]) for i in t], fill=255, outline=255)
    a = gaussian_filter(np.asarray(m, float) / 255, 1.5)[..., None]; return tex * (1 - a) + fn(tex) * a


def head_ring(s, y0, y1, extra, n=28):
    m = (s.V[:, 1] > y0) & (s.V[:, 1] < y1) & (np.abs(s.V[:, 0]) < .14); q = s.V[m]; c = (q.min(0) + q.max(0)) / 2; r = (q.max(0) - q.min(0)) / 2 + extra; return c, r


def chef(models):
    g = Glb(models + '/banker_m.glb'); tex = np.asarray(g.image(0)).astype(float); s = Extra(g)
    # the blue coat turns white (its shading kept), the brown waistcoat and trousers dark grey
    L = lum(tex); R, G, B = tex[..., 0], tex[..., 1], tex[..., 2]; blue = gaussian_filter(np.clip((B - np.maximum(R, G) - 2) / 14, 0, 1), 1.2)[..., None]; Lc = np.clip(L / 60, 0, 2.2)[..., None]
    tex = tex * (1 - blue) + (np.array([226, 222, 210]) * (.72 + .30 * Lc)).clip(0, 244) * blue
    dom = np.array([s.names[k] for k in s.J[np.arange(len(s.V)), s.W.argmax(1)]]); coat = np.array([not any(q in n for q in ('Hand', 'Head', 'Neck')) for n in dom]) & (s.V[:, 1] > .84) & (s.V[:, 1] < 1.46)
    tex = paint(s, tex, coat, lambda t: np.array([226, 222, 210]) * (.50 + .52 * np.clip(gaussian_filter(lum(t), 1) / 150, 0, 1) ** .6)[..., None])  # no braid or lapel left of the banker's
    low = s.V[:, 1] < .80
    tex = paint(s, tex, low & (s.V[:, 1] > .16) & (np.abs(s.V[:, 0]) < .3), lambda t: lum(t)[..., None] * np.array([.92, .94, 1.02]) * .95)
    hd = s.V[:, 1] > 1.44
    # a belly
    V = s.V; w = np.exp(-((V[:, 1] - 1.02) / .15) ** 2) * (np.abs(V[:, 0]) < .3); f = np.clip(V[:, 2] / .1, 0, 1); s.V = V + np.stack([V[:, 0] * .20 * w, 0 * w, .085 * w * f + 0 * w], 1); s.tree = cKDTree(s.V)
    # toque: band and a soft, pleated top
    c, r = head_ring(s, 1.62, 1.66, .010); n = 32; A = np.linspace(0, 2*np.pi, n, endpoint=False); ring = lambda y, k, z=0, pl=0, x=0: np.stack([c[0] + x + np.sin(A)*r[0]*k*(1+pl*np.cos(A*8)), np.full(n, y), c[2] + z + np.cos(A)*r[2]*k*(1+pl*np.cos(A*8))], 1)
    s.rings([ring(1.625, .97), ring(1.625, 1.04), ring(1.69, 1.05), ring(1.695, 1.02)], 'white', (False, False), bone='Head')
    s.rings([ring(1.69, 1.0), ring(1.72, 1.12, 0, .02), ring(1.765, 1.34, -.004, .05, .004), ring(1.81, 1.44, -.010, .06, .010), ring(1.85, 1.38, -.018, .05, .016), ring(1.875, 1.08, -.024, .04, .02), ring(1.885, .55, -.026, .02, .022)], 'white', (False, True), bone='Head')
    # moustache
    m = (np.abs(s.V[:, 0]) < .012) & (s.V[:, 1] > 1.50) & (s.V[:, 1] < 1.62); nose = s.V[m][np.argmax(s.V[m, 2])]; my = nose[1] - .024
    for q in (1, -1): P = [(q*x, my + y, s.front(q*x, my, .012) + z) for x, y, z in ((.002, .003, .004), (.014, .002, .007), (.028, -.004, .006), (.040, -.008, .004), (.050, -.002, .004), (.056, .008, .004))]; s.tube(P, [.006, .0085, .0075, .0055, .004, .0015], 'hair', 8, bone='Head')
    # neckerchief: a rolled band and a knot
    nk = s.V[(np.abs(s.V[:, 1] - 1.435) < .012) & (np.abs(s.V[:, 0]) < .1)]; nc = (nk.min(0) + nk.max(0)) / 2; nr = (nk.max(0) - nk.min(0)) / 2; B = np.linspace(0, 2*np.pi, 28); P = np.stack([nc[0] + np.sin(B)*(nr[0]+.006), 1.432 - .012*np.cos(B), nc[2] + np.cos(B)*(nr[2]+.006)], 1); s.tube(P, .013, 'red', 8, close=(False, False), bone='Neck')
    kz = P[0]; s.tube([kz + [0, .012, .006], kz + [0, -.004, .012], kz + [0, -.02, .008]], [.009, .015, .008], 'red', 8, bone='Neck')
    for q in (1, -1): s.tube([kz + [0, -.012, .008], kz + [q*.02, -.045, .012], kz + [q*.034, -.085, .006]], [.007, .013, .003], 'red', 8, bone='Spine2')
    # apron with a bib, strings
    half = lambda y: .125 if y > 1.10 else .125 + .10 * min(1, (1.10 - y) / .06) ** .7
    s.apron(.42, 1.27, half, 'cloth', .026, below=.93); s.belt(1.03, .03, 'white', .030)
    for q in (1, -1): s.tube([(q*.105, 1.262, s.front(q*.105, 1.262) + .022), (q*.098, 1.33, s.front(q*.098, 1.33) + .008), (q*.085, 1.40, s.front(q*.085, 1.40) + .006)], .0075, 'white', 6, w=None or s.near(np.zeros((1, 3))) if 0 else None, bone='Spine2')
    # two rows of buttons on the jacket
    s.finish(tex, models + '/chef_m.glb', 'chef')


def smith(models):
    g = Glb(models + '/lumberjack_m.glb'); tex = np.asarray(g.image(0)).astype(float); s = Extra(g); V = s.V; hd = V[:, 1] > 1.52
    # clothes: darker, less red; hair and beard go iron grey
    raw = tex.copy(); tex = paint(s, tex, V[:, 1] < 1.52, lambda t: lum(t)[..., None] * np.array([.78, .66, .56]) * .8 + t * .22); tex = paint(s, tex, V[:, 1] > 1.47, lambda t: raw)      # the islands touch: put the head back
    def grey(t):
        L = lum(t); sat = t.max(2) - t.min(2); k = gaussian_filter(np.clip((95 - L) / 22, 0, 1), 1)[..., None]; return t * (1 - k) + (L[..., None] * np.array([1.25, 1.24, 1.26]) + 16) * k
    brow = (V[:, 2] > .045) & (V[:, 1] > 1.675) & (V[:, 1] < 1.765) & (np.abs(V[:, 0]) < .062)      # the forehead's shadows aren't hair
    keep = tex.copy(); tex = paint(s, tex, hd, grey); tex = paint(s, tex, brow, lambda t: keep)
    # sooty forearms and hands
    r = np.random.default_rng(8); H = tex.shape[0]; n = gaussian_filter(r.standard_normal((H, H)), 14); n = np.clip(n / n.std() * .5, 0, 1)[..., None]
    clean = tex; tex = paint(s, tex * (1 - .45 * n), hd, lambda t: clean * (1 - .16 * n))
    # broad: a smith's shoulders and arms
    V = s.V; k = np.clip((V[:, 1] - 1.0) / .3, 0, 1) * (V[:, 1] < 1.56) * np.clip(1.5 - np.abs(V[:, 0]) / .5, 0, 1); s.V = V + np.stack([V[:, 0] * .05 * k, 0 * k, V[:, 2] * .10 * k], 1); s.tree = cKDTree(s.V)
    half = lambda y: .15 if y > 1.17 else .15 + .11 * min(1, (1.17 - y) / .07) ** .7
    F = s.apron(.50, 1.39, half, 'leather', .016, below=.98); s.belt(1.075, .042, 'leather2', .024)
    c = F[len(F) // 3, F.shape[1] // 2]; bz = s.front(0, 1.075) + .03; s.box([0, 1.075, bz + .004], [.03, .026, .007], 'gold', w=None, bone='Spine')
    for q in (1, -1): s.tube([(q*.125, 1.385, s.front(q*.125, 1.385) + .014), (q*.118, 1.45, s.front(q*.118, 1.45) + .012), (q*.10, 1.50, s.front(q*.10, 1.50) + .008), (q*.085, 1.535, .0)], .011, 'leather2', 6, bone='Spine2')
    for q in (1, -1): s.box([q*.128, 1.372, s.front(q*.128, 1.372) + .020], [.011, .011, .005], 'gold', bone='Spine2')
    # tongs through the belt, and the hammer in the right hand (T pose: the hand points to -x, palm down)
    hx = s.bone('RightHand'); I = g.get(g.j['skins'][0]['inverseBindMatrices']).astype(float).reshape(-1, 4, 4).transpose(0, 2, 1); hand = np.linalg.inv(I[hx])[:3, 3]; p = hand + [-.085, -.028, .012]
    s.tube([p + [0, 0, -.10], p, p + [0, 0, .20]], [.013, .0145, .012], 'wood', 8, bone='RightHand'); s.box(p + [0, 0, .215], [.030, .062, .030], 'iron', bone='RightHand'); s.box(p + [0, .068, .215], [.034, .010, .034], 'iron', bone='RightHand'); s.box(p + [0, -.068, .215], [.034, .010, .034], 'iron', bone='RightHand')
    s.finish(tex, models + '/smith_m.glb', 'smith')


if __name__ == '__main__':
    d = sys.argv[1]; chef(d); smith(d)
