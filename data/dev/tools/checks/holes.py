"""Looks at compiled props from all sides for holes: places where the inside of a wall can be seen from the outside (a splinter that the
compiler dropped, two pieces that don't close).  python holes.py bsps/house.bsp ...   (-s = also save the views with holes to /tmp/holes_*.png)
Bottoms that are open on purpose don't count: nothing looks up from below the ground (z0, default: the lowest 12% of the prop)."""
import sys, os, math, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)) + '/../maps'); sys.dont_write_bytecode = True
from rend import *
def look(path, size=(1100, 760), save=False):
    s = Scene(path); mn, mx = s.mn.astype(float), s.mx.astype(float); g = mn[2] + .12 * (mx[2] - mn[2]); c = (mn + mx) / 2; r = max(mx[:2] - mn[:2]) / 2; n = 0; W = []
    V = [(c + np.array([math.cos(a) * r * 1.5, math.sin(a) * r * 1.5, max(g - c[2], r * h)]), c + (0, 0, q * (mx[2] - mn[2]))) for a in np.arange(8) * math.pi / 4 + .2 for h, q in ((.12, 0.), (.8, -.1), (.02, .3))]
    for k, (e, t) in enumerate(V):
        im = s.shot(e, t, size=size, fov=70, full=3, cull=False); a = np.asarray(im).astype(int); m = (a[..., 0] > 200) & (a[..., 1] < 60) & (a[..., 2] > 200); q = int(m.sum()); n += q
        if q:                                                    # single pixels along an outline are nothing
            from scipy.ndimage import label
            L, z = label(m, np.ones((3, 3))); N = np.bincount(L.ravel())[1:]; m = np.isin(L, 1 + np.where(N >= 12)[0]); n -= q; q = int(m.sum()); n += q
        if q: W.append((q, k)); y, x = np.argwhere(m)[len(np.argwhere(m)) // 2]; W[-1] += ((int(x), int(y)),)
        if q and save: im.save(f'/tmp/holes_{os.path.basename(path)[:-4]}_{k}.png')
    print(f'{os.path.basename(path):20} {n:7} pixels in {len(W):2} of {len(V)} views', sorted(W, reverse=True)[:3], flush=True); return n
if __name__ == '__main__':
    for p in [a for a in sys.argv[1:] if a[0] != '-']: look(p, save='-s' in sys.argv)
