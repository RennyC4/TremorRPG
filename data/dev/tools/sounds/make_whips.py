"""Whip sounds (2026-12-27), made from scratch: a rising "wa" as the lash cuts the air, a hard "PISH" at the end of its reach, an echo.
  whip1-3 leather, whipc1-3 chain (iron, steel), whipi1-2 frost (mithril), whipf1-2 fire (sunstone).
  whiphit1-3, whiphitc1-3, whiphiti1-2, whiphitf1-2: the same four lashes when they hit, a bigger WA-PISH in place of the plain one.
  python make_whips.py ../../../sound"""
import sys, wave
import numpy as np
from scipy.signal import butter, sosfilt
R = 22050
bp = lambda a, b, x: sosfilt(butter(2, [a, min(b, 10900)], 'band', fs=R, output='sos'), x)


def save(n, x, peak=.93):
    x = x / np.abs(x).max(); x = np.tanh(x * 2.1); x = x / np.abs(x).max() * peak; k = np.minimum(1, (len(x) - np.arange(len(x))) / 400)
    w = wave.open(f'{sys.argv[1]}/{n}.wav', 'wb'); w.setparams((1, 2, R, 0, 'NONE', '')); w.writeframes((x * k * 32767).astype('<i2').tobytes()); w.close()


def sweep(noise, f0, f1, q=.55):
    """noise through a band that slides from f0 to f1 (state variable filter)"""
    n = len(noise); f = f0 * (f1 / f0) ** (np.linspace(0, 1, n) ** 1.6); lo = bd = 0.; o = np.zeros(n)
    for i in range(n): c = 2 * np.sin(np.pi * min(f[i], R / 6.5) / R); hi = noise[i] - lo - q * bd; bd += c * hi; lo += c * bd; o[i] = bd
    return o


def crack(seed, kind='leather', wa=.118, pitch=1., length=.85):
    r = np.random.default_rng(seed); n = int(length * R); o = np.zeros(n); m = int(wa * R); u = np.arange(m) / m
    # WA: two layers sliding up, the second one a moment late, louder and louder until it is cut off by the crack
    a = sweep(r.standard_normal(m), 240 * pitch, 2300 * pitch, .38) * u ** 1.5 * 1.5 + sweep(r.standard_normal(m), 700 * pitch, 5200 * pitch, .5) * u ** 3 * 1.1
    a += np.sin(2 * np.pi * np.cumsum(120 + 620 * u ** 2.2) / R) * np.sin(np.pi * u ** .8) * .55; o[:m] += a * np.minimum(1, (1 - u) * 26)
    # PISH: a click a few samples long (the tip breaking the sound barrier), a bright burst, a low thump, a falling hiss
    k = np.arange(n - m) / R; q = r.standard_normal(n - m); click = np.zeros(n - m); click[:5] = [8, -10, 7, -4, 2]
    dry = click + q * np.exp(-k * 520) * 7 + bp(1500 * pitch, 5200 * pitch, q) * np.exp(-k * 58) * 5.5 + bp(4200, 10600, q) * np.exp(-k * 21) * 3.2 * np.minimum(1, k * 1500)
    dry += np.sin(2 * np.pi * (190 * k - 260 * k ** 2)) * np.exp(-k * 38) * 2.6 + np.sin(2 * np.pi * np.cumsum(2600 * np.exp(-k * 26) + 500) / R) * np.exp(-k * 48) * 1.3
    if kind == 'chain':      # links ringing after the snap, and rattling on the way out
        for i in range(26):
            t0 = r.uniform(-.09, .20) if i > 8 else r.uniform(0, .03); f = r.uniform(2300, 6400); j = int(max(0, (wa + t0)) * R); t = np.arange(n - j) / R; o[j:] += (np.sin(2*np.pi*f*t) + .6*np.sin(2*np.pi*f*1.47*t) + .3*np.sin(2*np.pi*f*2.09*t)) * np.exp(-t * r.uniform(34, 80)) * r.uniform(.25, .8) * (1.1 if t0 > 0 else .5)
    if kind == 'frost':      # glass
        for f, g in ((2093, .8), (3136, .7), (4186, .5), (5274, .45), (6272, .3)): o[m:] += np.sin(2*np.pi*f*k*(1+.0008*np.sin(40*k))) * np.exp(-k * r.uniform(7, 12)) * g * .9
        for i in range(18): j = m + int(r.uniform(.02, .32) * R); t = np.arange(n - j) / R; o[j:] += np.sin(2*np.pi*r.uniform(4200, 9000)*t) * np.exp(-t * 60) * r.uniform(.1, .5)
    if kind == 'fire':       # a gust of flame rides on it
        o[m:] += bp(130, 900, q) * np.minimum(1, k * 60) * np.exp(-k * 6.5) * 5.5 * (1 + .35 * np.sin(2*np.pi*23*k + r.uniform(0, 6))); j = np.zeros(n - m); j[r.integers(400, n - m - 10, 46)] = r.uniform(.5, 2.4, 46); o[m:] += bp(900, 6000, j) * np.exp(-k * 4) * 3
    o[m:] += dry
    for d, g, b in ((.052, .30, 5200), (.097, .20, 4200), (.151, .15, 3400), (.223, .10, 2600), (.312, .065, 2000)): i = m + int(d * R); o[i:] += g * bp(350, b, dry)[:n - i]      # stone walls
    return o


def wapish(seed, kind='leather', wa=.118, pitch=1.):
    """the lash on a target: WA - PISH! One sound that takes the place of the plain swing (sv_combat.qc: same channel), so the blow lands on the
    crack and not before it. WA: the air through a mouth that opens (oo .. ah), swelling up to a tenth of a second of nothing but rush. PISH: P, the
    snap of the tip with a punch under it; ISH, a bright burst that sizzles away. Then the walls answer. 44100, so the snap keeps its edge"""
    H = 44100; r = np.random.default_rng(seed); n = int(1.05 * H); m = int(wa * H); k = np.arange(n - m) / H; u = np.arange(m) / m; o = np.zeros(n)
    b = lambda lo, hi, x: sosfilt(butter(2, [lo, hi], 'band', fs=H, output='sos'), x)
    def form(x, f, q):          # a resonance that slides along f
        lo = bd = 0.; y = np.zeros(len(x))
        for i in range(len(x)): c = 2 * np.sin(np.pi * min(f[i], H / 6.5) / H); hi = x[i] - lo - q * bd; bd += c * hi; lo += c * bd; y[i] = bd
        return y / (np.abs(y).max() + 1e-9)
    w = r.standard_normal(m); e = u ** 1.7
    a = form(w, (270 + 640 * e) * pitch, .16) * 1. + form(w, (620 + 1250 * e) * pitch, .14) * .9 + form(w, (1900 + 5200 * u ** 2.4) * pitch, .35) * .75 * u ** 1.4
    a += np.tanh(np.sin(2 * np.pi * np.cumsum(95 + 330 * u ** 2) / H) * 1.8) * .35 * u                                # the weight of the arm in it
    o[:m] += a * (u ** 1.35) * np.minimum(1, (1 - u) * 60) * 2.5
    q, q2 = r.standard_normal(n - m), r.standard_normal(n - m); at = lambda d, x: np.r_[np.zeros(int(d * H)), x][:n - m]
    # P
    snap = np.zeros(n - m); snap[:9] = [9, -15, 17, -13, 9, -6, 4, -2, 1]; snap += q * np.exp(-k * 900) * 9 + b(2500, 16000, q) * np.exp(-k * 210) * 7
    f = 58 + 250 * pitch * np.exp(-k * 46); punch = np.tanh(np.sin(2 * np.pi * np.cumsum(f) / H) * np.exp(-k * 19) * 3.2) * 2.0
    slap = np.tanh(b(600 * pitch, 2900 * pitch, q) * np.exp(-k * 70) * 9) * 1.5
    # ISH: two bands, the lower one falls (the "sh"), the upper one is the sting
    c = np.linspace(0, 1, n - m); sh = form(q2, (5200 - 2300 * c ** .5) * pitch, .55) * 4.6 + b(5200, 15500, q2) * 1.15; ish = sh * (np.exp(-k * 10.5) * .8 + np.exp(-k * 42) * 1.3) * np.minimum(1, k * 700)
    zip_ = np.sin(2 * np.pi * np.cumsum(5200 * np.exp(-k * 34) + 420) / H) * np.exp(-k * 44) * 1.2                      # the falling "peeow" of a real bullwhip
    dry = snap * 1.25 + punch + slap + ish + zip_ + at(.021, snap * .45 + slap * .5)                                    # the lash wraps round and bites again
    if kind == 'chain':      # links biting and jingling off
        for i in range(24): j = int(r.uniform(0, .19) ** 1.3 * H * (1 if i > 6 else .1)); t = np.arange(n - m - j) / H; g = r.uniform(2100, 7600); dry[j:] += (np.sin(2*np.pi*g*t) + .55*np.sin(2*np.pi*g*1.51*t) + .3*np.sin(2*np.pi*g*2.32*t)) * np.exp(-t * r.uniform(22, 60)) * r.uniform(.3, .85)
    if kind == 'frost':      # ice breaking on impact, and a chime
        for i in range(34): j = int(r.uniform(.002, .24) ** 1.2 * H); t = np.arange(n - m - j) / H; dry[j:] += np.sin(2*np.pi*r.uniform(3300, 11500)*t) * np.exp(-t * r.uniform(40, 120)) * r.uniform(.3, 1.)
        for g, v in ((2093, .55), (3136, .5), (4186, .4), (6272, .25)): dry += np.sin(2*np.pi*g*k) * np.exp(-k * 7) * v
    if kind == 'fire':       # it bursts into flame, and sizzles
        x = r.standard_normal(n - m); dry += b(110, 720, x) * np.minimum(1, k * 60) * np.exp(-k * 6.5) * 5.6; j = np.zeros(n - m); j[r.integers(700, n - m - 10, 60)] = r.uniform(.6, 2.6, 60); dry += b(1200, 7000, j) * np.exp(-k * 3) * 3.4
    o[m:] += dry
    for d, g, c in ((.061, .27, 6000), (.109, .19, 4800), (.173, .135, 3800), (.262, .09, 2900), (.371, .055, 2200)): i = m + int(d * H); o[i:] += g * b(300, c, dry)[:n - i]     # stone walls
    return o


def save_hi(n, x):
    x = x / np.percentile(np.abs(x), 99.93); x = np.tanh(x * 1.9); x = x / np.abs(x).max() * .97; k = np.minimum(1, (len(x) - np.arange(len(x))) / 6000)
    w = wave.open(f'{sys.argv[1]}/{n}.wav', 'wb'); w.setparams((1, 2, 44100, 0, 'NONE', '')); w.writeframes((x * k * 32767).astype('<i2').tobytes()); w.close()


if __name__ == '__main__':
    for i, (s, w, p) in enumerate(((1, .118, 1.), (2, .104, 1.09), (5, .130, .92))): save(f'whip{i+1}', crack(s, 'leather', w, p)); save(f'whipc{i+1}', crack(s + 20, 'chain', w, p * .95))
    for i, (s, w, p) in enumerate(((31, .115, 1.05), (32, .126, .97))): save(f'whipi{i+1}', crack(s, 'frost', w, p, 1.0)); save(f'whipf{i+1}', crack(s + 10, 'fire', w, p * .92, 1.0))
    for i, (s, f) in enumerate(((3, 1.), (11, .92), (17, 1.09))): save_hi(f'whiphit{i+1}', wapish(s, 'leather', .118, f)); save_hi(f'whiphitc{i+1}', wapish(s + 40, 'chain', .118, f * .96))
    for i, (s, f) in enumerate(((61, 1.04), (67, .95))): save_hi(f'whiphiti{i+1}', wapish(s, 'frost', .118, f)); save_hi(f'whiphitf{i+1}', wapish(s + 20, 'fire', .118, f * .94))
