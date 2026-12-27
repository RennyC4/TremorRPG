"""Whip sounds (2026-12-27), made from scratch: a rising "wa" as the lash cuts the air, a hard "PISH" at the end of its reach, an echo.
  whip1-3 leather, whipc1-3 chain (iron, steel), whipi1-2 frost (mithril), whipf1-2 fire (sunstone), whiphit the lash on a body.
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


if __name__ == '__main__':
    for i, (s, w, p) in enumerate(((1, .118, 1.), (2, .104, 1.09), (5, .130, .92))): save(f'whip{i+1}', crack(s, 'leather', w, p)); save(f'whipc{i+1}', crack(s + 20, 'chain', w, p * .95))
    for i, (s, w, p) in enumerate(((31, .115, 1.05), (32, .126, .97))): save(f'whipi{i+1}', crack(s, 'frost', w, p, 1.0)); save(f'whipf{i+1}', crack(s + 10, 'fire', w, p * .92, 1.0))
    r = np.random.default_rng(3); n = int(.34 * R); k = np.arange(n) / R; q = r.standard_normal(n); c = np.zeros(n); c[:4] = [7, -8, 5, -2]
    save('whiphit', c + q * np.exp(-k * 380) * 5 + bp(1100, 4600, q) * np.exp(-k * 42) * 4 + np.sin(2*np.pi*(170*k - 210*k**2)) * np.exp(-k * 26) * 2.6 + bp(260, 800, q) * np.exp(-k * 24) * 2.2)
