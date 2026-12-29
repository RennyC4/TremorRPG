#!/usr/bin/env python3
"""Hooves and two neighs, all synthesized (Mounts, 2026-12-29).  python3 make_horse.py <sound dir>"""
import sys, numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt
SR = 22050; R = np.random.RandomState(7)
bp = lambda x, a, b: sosfilt(butter(2, [a / (SR / 2), b / (SR / 2)], 'band', output='sos'), x); lp = lambda x, f: sosfilt(butter(2, f / (SR / 2), output='sos'), x)
def out(n, x, pk=.85): x = x / np.abs(x).max() * pk; k = int(.02 * SR); x[-k:] *= np.linspace(1, 0, k); wavfile.write(f'{sys.argv[1]}/horse/{n}.wav', SR, (x * 32767).astype('<i2')); print(n, round(len(x) / SR, 2), 's')
def hoof(f=95, hard=.5, s=.16):                                            # a thud in earth, a clop on top
    n = int(s * SR); t = np.arange(n) / SR; x = np.sin(2 * np.pi * np.cumsum(f * (1 + .9 * np.exp(-t * 60))) / SR) * np.exp(-t * 34); x += hard * sum(a * np.sin(2 * np.pi * q * t + R.rand() * 6) * np.exp(-t * d) for q, a, d in ((610 * R.uniform(.9, 1.1), .5, 70), (1130 * R.uniform(.9, 1.1), .3, 95)))
    x += .55 * bp(R.standard_normal(n), 200, 1400) * np.exp(-t * 45); x += .12 * bp(R.standard_normal(n), 1500, 5000) * np.exp(-t * 26) * np.clip(t * 60, 0, 1); x[:20] *= np.linspace(0, 1, 20); return x
def mix(L, s): x = np.zeros(int(s * SR)); [x.__setitem__(slice(int(a * SR), int(a * SR) + len(h)), x[int(a * SR):int(a * SR) + len(h)] + g * h) for a, g, h in L]; return x
for k in (0, 1):
    out(f'step{k}', mix([(0, 1, hoof(100 + 9 * k, .55)), (.055, .55, hoof(118, .4))], .26))
    out(f'gallop{k}', mix([(0, .75, hoof(100 + 6 * k, .35)), (.085, .85, hoof(92, .35)), (.17, 1, hoof(84 + 5 * k, .4)), (.255, .8, hoof(96, .3))], .44))
def neigh(s, top, seed):                                                    # a high cry that shakes its way down into a snort
    r = np.random.RandomState(seed); n = int(s * SR); t = np.arange(n) / SR; u = t / s
    f = np.interp(u, [0, .07, .22, .55, .85, 1], [top * .62, top * .95, top, top * .74, top * .42, top * .30]); shake = np.interp(u, [0, .12, .3, 1], [0, .05, .11, .16]); hz = np.interp(u, [0, 1], [10.5, 7.5]); lfo = np.sin(2 * np.pi * np.cumsum(hz) / SR); f = f * (1 + shake * lfo)
    ph = 2 * np.pi * np.cumsum(f * (1 + .012 * np.cumsum(r.standard_normal(n)) / np.sqrt(n))) / SR; x = sum(np.sin(k * ph + r.rand() * 6) / k ** 1.05 for k in range(1, 13) if k * top < SR * .46)
    e = np.interp(u, [0, .05, .25, .7, .92, 1], [0, .8, 1, .7, .25, 0]) * (.62 + .38 * np.clip(lfo * 1.6, -1, 1)); br = bp(r.standard_normal(n), 900, 5200) * (.35 + .5 * u); y = x * e + br * e * .8
    y = y * .35 + bp(y, 900, 1700) * 1.2 + bp(y, 2300, 3600) * .8; m = int(.42 * SR); q = np.arange(m) / m; sn = lp(bp(r.standard_normal(m), 120, 2600) * (.5 + .5 * np.sin(2 * np.pi * 27 * q * .42)) ** 2, 2400) * np.interp(q, [0, .1, .5, 1], [0, 1, .6, 0]); y = np.r_[y / np.abs(y).max(), np.zeros(int(.30 * SR))]; a = n - int(.10 * SR); y[a:a + m] += (.5 * sn / np.abs(sn).max())[:len(y) - a]
    for d, g in ((.047, .20), (.091, .13), (.143, .08)): k = int(d * SR); z = np.zeros_like(y); z[k:] = y[:-k] * g; y = y + lp(z, 2600)
    return y
out('neigh0', neigh(1.35, 980, 3), .8); out('neigh1', neigh(1.0, 1130, 9), .8)
