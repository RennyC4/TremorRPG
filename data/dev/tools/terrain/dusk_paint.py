"""Paint, light and the .hms blocks of the Duskmarch (called by dusk.py). textures(): the four ground pictures, made from pictures the game already has."""
import os, struct, zipfile, math
import numpy as np, cv2
from scipy.ndimage import gaussian_filter as gf, distance_transform_edt as edt
import dusk as D
from dusk import S, X0, Y0, NX, NY, SX0, SX1, SY0, SY1, DATA, WORK, smooth, noise, R, PLACE, C
T = DATA + '/textures/'
def wrapnoise(n, f, seed):
    r = np.random.default_rng(seed); o = 0; a = 1
    for k in range(5): g = r.standard_normal((f, f)).astype(np.float32); g = np.pad(g, 2, mode='wrap'); s = n / f; q = cv2.resize(g, None, fx=s, fy=s, interpolation=cv2.INTER_CUBIC); m = int(round(2 * s)); o = o + a * q[m:m + n, m:m + n]; a *= .55; f *= 2
    return o / o.std()
def textures():
    rd = lambda f: cv2.resize(cv2.imread(T + f + '.jpg'), (1024, 1024), interpolation=cv2.INTER_AREA).astype(np.float32)[..., ::-1] / 255
    lum = lambda a: (a @ np.array([.3, .59, .11], np.float32))[..., None]
    def tone(a, mean, con, sat, tint):
        l = lum(a); a = l + (a - l) * sat; l0 = gf(lum(a)[..., 0], 90, mode='wrap')[..., None]; a = a - (l0 - l0.mean()) * .6; a = (a - lum(a).mean()) * con + mean; return np.clip(a * np.array(tint, np.float32), .01, 1)
    def save(n, a, h, k): 
        cv2.imwrite(T + n + '.jpg', (a.clip(0, 1) * 255).astype(np.uint8)[..., ::-1], [1, 90]); gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k; gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k; v = np.dstack([-gx, gy, np.ones_like(h)]); v /= np.linalg.norm(v, axis=2, keepdims=True)
        cv2.imwrite(T + n + '_norm.jpg', ((v * .5 + .5) * 255).astype(np.uint8)[..., ::-1], [1, 92]); print(n, a.mean((0, 1)).round(3))
    g = rd('grass2'); green = np.clip((g[..., 1] - (g[..., 0] + g[..., 2]) / 2) * 9, 0, 1)[..., None]; n1 = wrapnoise(1024, 5, 1)[..., None]; a = tone(g, .33, 1.05, .3, (1.0, .96, .92)); a = a * (1 - green * .4) + green * .4 * tone(g, .27, .9, .2, (.94, .96, .98)); a *= 1 + .07 * n1; dg = a; save('tr_duskgrass', a, gf(lum(a)[..., 0], .8, mode='wrap'), 5)
    d = rd('dirt'); m = rd('forest-mud0'); n2 = wrapnoise(1024, 4, 2)[..., None]; leaf = tone(m, .19, 1.9, .26, (1.06, .95, .86)); a = tone(d, .235, .85, .35, (1.0, .95, .92)); k = np.clip(.5 + .55 * n2, 0, 1); a = a * (1 - k * .7) + leaf * k * .7; wet = np.clip(n1 * .9 - .55, 0, 1); a = a * (1 - .38 * wet); mud = a; save('tr_duskmud', a, gf(lum(a)[..., 0], 1., mode='wrap'), 5.5)
    r = rd('tr_alpine'); a = tone(r, .30, 1.28, .5, (.96, .97, 1.05)); streak = gf(wrapnoise(1024, 24, 3), (46, 1.2), mode='wrap'); streak = streak / streak.std(); a *= (1 - .09 * np.clip(streak, 0, 2.2))[..., None]; save('tr_duskrock', a, gf(lum(a)[..., 0], 1., mode='wrap'), 7)
    c = rd('tr_cobble'); l = lum(c)[..., 0]; stone = smooth(.18, .34, l); a = tone(c, .33, .95, .35, (1.0, .97, .95)); worn = smooth(-.35, .75, wrapnoise(1024, 6, 4) * .8 + .35 * wrapnoise(1024, 40, 5) + .25); k = (stone * worn)[..., None]; a = mud * (1 - k) * 1.06 + a * k; save('tr_duskroad', a, gf(lum(a)[..., 0] * .5 + stone * worn * .5, 1., mode='wrap'), 7)
def v3(q, water):
    """a v1 section written again in format 3 (blocks with caves in them), see gen3.py"""
    tex = [q[4 + 32 * i:36 + 32 * i].split(b'\0')[0] for i in range(4)]; mix = np.frombuffer(q, np.uint8, 16384, 132).reshape(4096, 4).astype(int); H16, = struct.unpack_from('<H', q, 132 + 16384 + 1156); o = bytearray(struct.pack('<I', 4 | 8) + q[132 + 16384:132 + 16384 + 1156])
    for y in range(8): o.append(sum(1 << x for x in range(8) if H16 & ((1 << (x >> 1)) << ((y >> 1) << 2))))
    o += struct.pack('<iiif', 1, 0, water, 4.) + b''.join(t + b'\0' for t in tex)
    for j in range(4):
        if j == 3 or tex[2 - j]: o += np.diff(np.r_[0, mix[:, j]]).astype(np.int64).astype(np.uint8).tobytes()
    while len(o) & 3: o.append(0)
    return bytes(o + struct.pack('<i', 0))
def run(g, out=True):
    import grass_bake as gb; h, sd, rd, w0, q = g['h'], g['sd'], g['rd'], g['w'], g['q']; import pickle; LINES = pickle.load(open(WORK + '/lines.pkl', 'rb'))['LINES']
    old, _ = gb.load_sections(gb.DataFS(os.environ.get('DUSK_OLD', DATA)), 'world', 1024); n, m = SX1 - SX0 + 1, SY1 - SY0 + 1; xs = np.array([(s + k / 63) * 16 for s in range(n) for k in range(64)], np.float32); ys = np.array([(s + k / 63) * 16 for s in range(m) for k in range(64)], np.float32); mx, my = np.meshgrid(xs, ys)
    F = lambda A, i=cv2.INTER_LINEAR: cv2.remap(np.ascontiguousarray(np.asarray(A, np.float32)), mx, my, i, borderMode=cv2.BORDER_REPLICATE); r = np.random.default_rng(77); base = gf(r.standard_normal((512, 512)).astype(np.float32), 1., mode='wrap'); base /= base.std()
    fine = lambda sc, s: cv2.remap(np.roll(base, (s * 37, s * 91), (0, 1)), ((mx * S / sc + s * 13.7) % 511).astype(np.float32), ((my * S / sc + s * 5.3) % 511).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP)
    f1, f2, f3 = fine(150, 1), fine(48, 2), fine(420, 3); N = f1 * .55 + f2 * .35; gy, gx = np.gradient(h, S); sl = F(np.hypot(gx, gy)); H = F(h); W = {}
    def lay(name, a):
        for k in W: W[k] *= 1 - a
        W[name] = W.get(name, 0) + a
    line = lambda *a: np.min([D.near(LINES[k])[0] for k in a], 0); road = F(np.minimum(line('road', 'spiral', 'east', 'stakes'), 4000)); trail = F(np.minimum(line('rest', 'den', 'church', 'north', 'inn', 'mere'), 4000))
    har = F(np.minimum(R(*PLACE['harrow']) - 620, 4000)); wood = F(1 - smooth(3600, 6000, R(35800, 8800))); st = F(1 - smooth(2600, 5200, R(*PLACE['stakes']))); lake = F(1 - smooth(1.0, 1.75, q)); mr = F(np.minimum(g['mr'], 12000)); ma, md = g['ma'], g['md']
    W['tr_duskgrass'] = np.ones(mx.shape, np.float32); lay('tr_duskmud', np.clip(.12 + .75 * smooth(.35, 1.05, f3 * .6 + f1 * .4 + wood * .75 + st * .45 + lake * .9), 0, 1) * .95); lay('tr_duskrock', np.maximum(smooth(.66, .98, sl + N * .11), .8 * smooth(6600, 5600, mr) * smooth(.25, .6, sl + N * .15 + .1)))
    lay('tr_duskmud', smooth(110, 55, trail + N * 24) * .92); lay('tr_duskroad', np.maximum(smooth(150, 92, road + N * 30), .82 * smooth(260, -60, har + 200 * f3 + N * 40)) * (H > 5)); lay('tr_duskmud', smooth(14, -8, H) * .95)
    pl = F(((g['h'] > 3585) & (g['mr'] < 2150)).astype(np.float32)); lay('tr_duskroad', pl * .85)
    ao = 0
    for s_, a in ((2, .10), (6, .14), (16, .13)): ao = ao + a * np.tanh((h - gf(h, s_)) / (s_ * 42))
    L = np.clip(F(np.clip(.80 + ao * 1.15, .52, .96), cv2.INTER_CUBIC) + f2 * .012, .42, 1); wt = np.clip(F(w0), 0, 1); wt = np.maximum(wt, smooth(300, 200, F(rd)) * smooth(20300, 20700, mx * S + X0)); wt = np.clip(wt + (wt > .02) * (wt < .98) * N * .12, 0, 1); names = list(W); A = np.stack([W[k] for k in names]); secs = {}
    for jy in range(m):
        for jx in range(n):
            k = (SX0 + jx, SY0 + jy); b = (slice(jy * 64, jy * 64 + 64), slice(jx * 64, jx * 64 + 64)); t = wt[b]; ht = h[jy * 16:jy * 16 + 17, jx * 16:jx * 16 + 17]; o = old.get(k)
            if o is not None and t.max() < .004 and np.abs(ht - o.heights).max() < .01: continue
            if o is None and ht.max() < 4 and np.abs(ht).max() < 1e-3: continue
            d = {q_: A[i][b] * (t if o is not None else 1) for i, q_ in enumerate(names)}; l = L[b]
            if o is not None:
                for i, q_ in enumerate(o.texname):
                    if q_: d[q_] = d.get(q_, 0) + np.clip(o.weights[i], 0, 1) * (1 - t)
                l = l * t + o.light * (1 - t)
            nm = list(d); w = np.stack([d[q_] for q_ in nm]); sc = w.mean((1, 2)) + .35 * w.max((1, 2)) * (w.max((1, 2)) > .35); top = [i for i in np.argsort(-sc)[:4] if w[i].max() > .03]; W4 = w[top]; W4 = W4 / np.maximum(W4.sum(0), 1e-3)
            while len(top) < 4: top.append(None); W4 = np.concatenate([W4, np.zeros((1, 64, 64))])
            z = np.rint(W4 * 255).astype(int)[[1, 2, 3, 0]]; tex = [nm[top[i]] if top[i] is not None else '' for i in (1, 2, 3, 0)]; z[2] = np.minimum(z[2], 255 - z[0] - z[1]).clip(0); mix = np.stack([z[2], z[1], z[0], np.rint(l * 255).astype(int)], -1).clip(0, 255).astype(np.uint8)
            hole = 0
            if o is not None:
                for y in range(8):
                    for x in range(8):
                        if o.holes[y] >> x & 1: hole |= (1 << (x >> 1)) << ((y >> 1) << 2)
            q_ = struct.pack('<I', 1) + b''.join(t_.encode().ljust(32, b'\0') for t_ in tex) + mix.tobytes() + ht.astype('<f4').tobytes() + struct.pack('<HHfffiiiii', hole, 0, 4., float(ht.min()), float(ht.max()), 0, 0, 0, 0, 0); assert len(q_) == 17708; secs[k] = q_
    print(len(secs), 'sections,', sum(k in old for k in secs), 'of them in the old land'); fs = gb.DataFS(os.environ.get('DUSK_OLD', DATA)); files = {}
    for bx, by in sorted({(k[0] // 16, k[1] // 16) for k in secs}):
        fn = 'maps/world/block_%02x_%02x.hms' % (bx & 255, by & 255); raw, _ = fs.read(fn); parts = {}; ver = 1
        if raw: 
            ver = struct.unpack_from('<I', raw, 4)[0] & 0x7fffffff; assert ver in (1, 3), fn; of = struct.unpack_from('<256I', raw, 8); so = sorted(o_ for o_ in of if o_) + [len(raw)]
            for i, o_ in enumerate(of):
                if o_: f = struct.unpack_from('<I', raw, o_)[0]; assert not f & 2; parts[i] = raw[o_:so[so.index(o_) + 1]]; water = struct.unpack_from('<iiif', raw, o_ + 1168)[2] if ver == 3 else 0
                if o_ and ver == 3 and f & 16: q_ = (bx * 16 + i % 16, by * 16 + i // 16); assert q_ not in secs, 'a cave in ' + str(q_)
        for k, v in secs.items():
            if (k[0] // 16, k[1] // 16) == (bx, by): parts[k[0] % 16 + k[1] % 16 * 16] = v if ver == 1 else v3(v, water)
        off = [0] * 256; body = b''
        for i in sorted(parts): off[i] = 1032 + len(body); body += parts[i]
        files[fn] = b'HMMS' + struct.pack('<I', ver | 0x80000000) + struct.pack('<256I', *off) + body
    if not out: return files
    old1 = zipfile.ZipFile(os.environ.get('DUSK_OLD', DATA) + '/world.pk3'); tmp = WORK + '/world.pk3'; inold = set(old1.namelist())
    def write(fn, items):
        with zipfile.ZipFile(fn, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            for a, b in items: i = zipfile.ZipInfo(a, (2026, 12, 28, 12, 0, 0)); i.compress_type = zipfile.ZIP_DEFLATED; i.external_attr = 0o644 << 16; z.writestr(i, b)
        print(fn, round(os.path.getsize(fn) / 1e6, 1), 'MB')
    x, y = D.castle(-1060); spawn = f'\n// back out of Castle Dracula: on the steps, looking at the gate\n{{\nclassname info_player_start\nspawnloc "5"\norigin "{x:.0f} {y:.0f} {D.TOP + 130:.0f}"\nangles "0 200 0"\n}}\n'
    def body(a): b = files[a] if a in files else old1.read(a); return b if a != 'maps/world.hmp' or b'back out of Castle Dracula' in b else b.rstrip() + spawn.encode()
    write(tmp, [(a, body(a)) for a in old1.namelist()]); write(WORK + '/world3.pk3', [(a, b) for a, b in files.items() if a not in inold]); return files
if __name__ == '__main__': textures()
