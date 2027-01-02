#!/usr/bin/env python3
"""Sea where there is no land yet (2027-01-01). The world is a rectangle, X0 .. X1 by Y0 .. Y1 sections, but only the sections with something in them
had been made: from a mountain you saw the land and the sea stop at a ragged edge with the sky behind and below it.

python3 ocean.py            fills every missing section of the rectangle with sea bed: rewrites world*.pk3, writes world4.pk3 (the blocks that had no file)
python3 ocean.py check      only counts

Existing sections stay byte for byte. Along their edges the sea bed has their height, and sinks to DEEP from there. To put land into such a place later,
just write the section: this script leaves it alone from then on. Afterwards run ../grass/grass_bake.py (the water shader reads the heights)."""
import sys, os, re, struct, zipfile
import numpy as np
from scipy.ndimage import distance_transform_edt as edt
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H + '/../grass']; sys.dont_write_bytecode = True
import grass_bake as gb
DATA = os.environ.get('TREMOR_DATA', os.path.normpath(H + '/../../..')); X0, X1, Y0, Y1 = -32, 63, -32, 31; DEEP = -250.; TEX = ('', '', '', 'sand'); LIGHT = 200; SEA = 4.
def v1(ht):
    mix = np.zeros((4096, 4), np.uint8); mix[:, 3] = LIGHT
    q = struct.pack('<I', 1) + b''.join(t.encode().ljust(32, b'\0') for t in TEX) + mix.tobytes() + ht.astype('<f4').tobytes() + struct.pack('<HHfffiiiii', 0, 0, SEA, float(ht.min()), float(ht.max()), 0, 0, 0, 0, 0); assert len(q) == 17708; return q
def v3(ht, water):
    """the same in format 3, for blocks that have caves in them (as dusk_paint.v3)"""
    o = bytearray(struct.pack('<I', 4 | 8) + ht.astype('<f4').tobytes() + bytes(8) + struct.pack('<iiif', 1, 0, water, SEA)) + b''.join(t.encode() + b'\0' for t in TEX)
    for j in range(4):
        if j == 3 or TEX[2 - j]: o += np.diff(np.r_[0, np.full(4096, LIGHT if j == 3 else 0)]).astype(np.int64).astype(np.uint8).tobytes()
    while len(o) & 3: o.append(0)
    return bytes(o + struct.pack('<i', 0))
S, _ = gb.load_sections(gb.DataFS(DATA), 'world', 1024); miss = [(x, y) for y in range(Y0, Y1 + 1) for x in range(X0, X1 + 1) if (x, y) not in S]; print(len(S), 'sections,', len(miss), 'missing')
if 'check' in sys.argv or not miss: sys.exit()
W, N = (X1 - X0 + 1) * 16 + 1, (Y1 - Y0 + 1) * 16 + 1; G = np.full((N, W), np.nan)
for (x, y), s in S.items():
    if X0 <= x <= X1 and Y0 <= y <= Y1: j, i = (y - Y0) * 16, (x - X0) * 16; G[j:j + 17, i:i + 17] = np.asarray(s.heights).reshape(17, 17)
d, ix = edt(np.isnan(G), return_indices=True); near = G[ix[0], ix[1]]; d = d * 64
# land that ends at the edge falls off to the shore within a few hundred units, sea bed goes down gently
k = lambda a: (lambda t: t * t * (3 - 2 * t))(np.clip(d / a, 0, 1)); shore = np.minimum(near, -30); h = near + (shore - near) * k(500.); h = h + (np.minimum(DEEP, near) - h) * k(2600.); G = np.where(np.isnan(G), h, G)
new = {c: G[(c[1] - Y0) * 16:(c[1] - Y0) * 16 + 17, (c[0] - X0) * 16:(c[0] - X0) * 16 + 17].astype(np.float32) for c in miss}
files = {}; packs = {p: zipfile.ZipFile(f'{DATA}/{p}') for p in ('world.pk3', 'world2.pk3', 'world3.pk3', 'world4.pk3') if os.path.exists(f'{DATA}/{p}')}; home = {n: p for p, z in packs.items() for n in z.namelist()}
for bx, by in sorted({(x // 16, y // 16) for x, y in miss}):
    fn = 'maps/world/block_%02x_%02x.hms' % (bx & 255, by & 255); raw = packs[home[fn]].read(fn) if fn in home else None; parts = {}; ver = 1; water = 0
    if raw:
        ver = struct.unpack_from('<I', raw, 4)[0] & 0x7fffffff; assert ver in (1, 3), (fn, ver); of = struct.unpack_from('<256I', raw, 8); so = sorted(o for o in of if o) + [len(raw)]
        for i, o in enumerate(of):
            if o: parts[i] = raw[o:so[so.index(o) + 1]]; water = struct.unpack_from('<iiif', raw, o + 1168)[2] if ver == 3 else 0
    for (x, y), t in new.items():
        if (x // 16, y // 16) == (bx, by): i = x % 16 + y % 16 * 16; assert i not in parts; parts[i] = v1(t) if ver == 1 else v3(t, water)
    off = [0] * 256; body = b''
    for i in sorted(parts): off[i] = 1032 + len(body); body += parts[i]
    files[fn] = b'HMMS' + struct.pack('<I', ver | 0x80000000) + struct.pack('<256I', *off) + body
def write(p, items):
    with zipfile.ZipFile(p + '.tmp', 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for a, b in items: i = zipfile.ZipInfo(a, (2027, 1, 1, 12, 0, 0)); i.compress_type = zipfile.ZIP_DEFLATED; i.external_attr = 0o644 << 16; z.writestr(i, b)
    os.replace(p + '.tmp', p); print(os.path.basename(p), round(os.path.getsize(p) / 1e6, 1), 'MB')
for p, z in packs.items():
    L = [(a, files.pop(a) if a in files else z.read(a)) for a in z.namelist()]; z.close(); write(f'{DATA}/{p}', L)
if files: write(f'{DATA}/world4.pk3', sorted(files.items()))
