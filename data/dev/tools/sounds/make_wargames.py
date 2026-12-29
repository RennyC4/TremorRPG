"""The sounds of the War Games (2026-12-29): a war horn, the flag taken / brought back / captured, and a kill.   python make_wargames.py ../../../sound/wargames"""
import sys, wave, numpy as np
from scipy.signal import butter, sosfilt
R = 22050; r = np.random.default_rng(9); bp = lambda a, b, x: sosfilt(butter(2, [a, b], 'band', fs=R, output='sos'), x)
def out(n, o, g):
    k = len(o); wet = o.copy()
    for d, a in ((.047, .32), (.083, .26), (.131, .2), (.211, .14), (.307, .09)): t = int(d * R); wet[t:] += o[:k - t] * a
    o = np.tanh(wet / np.abs(wet).max() * 1.3); o = o / np.abs(o).max() * g * np.minimum(1, (k - np.arange(k)) / (.2 * R)); w = wave.open(f'{sys.argv[1]}/{n}.wav', 'wb'); w.setparams((1, 2, R, 0, 'NONE', '')); w.writeframes((o * 32767).astype('<i2').tobytes()); w.close()
def horn(f, dur, at, n):                       # brass: the partials open up with the breath
    t = np.arange(n) / R - at; e = np.clip(t / .09, 0, 1) * np.clip((dur - t) / .16, 0, 1) * (t > 0); b = .35 + .65 * np.clip(t / .28, 0, 1); p = 2 * np.pi * np.cumsum(f * (1 - .035 * np.exp(-np.maximum(t, 0) * 22) + .003 * np.sin(2 * np.pi * 5 * t))) / R
    return sum(np.sin(h * p + h) * b ** (h * .45) / h ** (1.05 if h < 6 else 1.6) for h in range(1, 13)) * e + bp(300, 1800, r.standard_normal(n)) * e * .05
def drum(at, n, g=1.): t = np.arange(n) / R - at; q = np.maximum(t, 0); return (np.sin(2 * np.pi * (62 * q + 14 * (1 - np.exp(-q * 26)) / 6.3)) * np.exp(-q * 9) + bp(150, 900, r.standard_normal(n)) * np.exp(-q * 45) * .5) * (t > 0) * g
n = int(2.9 * R); out('horn', horn(146.8, .55, 0, n) + horn(220, 1.7, .52, n) * 1.1 + horn(110, 1.7, .52, n) * .6 + drum(0, n, .7) + drum(.52, n), .75)
n = int(1.3 * R); out('taken', horn(196, .22, 0, n) + horn(185, .55, .2, n) + drum(0, n, .6), .55)
n = int(1.4 * R); out('return', horn(220, .2, 0, n) * .8 + horn(293.7, .6, .18, n) * .8, .5)
n = int(2.6 * R); out('capture', horn(196, .22, 0, n) + horn(246.9, .22, .2, n) + horn(293.7, 1.3, .4, n) + horn(196, 1.3, .4, n) * .7 + drum(0, n, .6) + drum(.2, n, .6) + drum(.4, n), .7)
n = int(.7 * R); t = np.arange(n) / R; out('kill', drum(0, n, 1.1) + sum(np.sin(2 * np.pi * f * t) * np.exp(-t * d) * g for f, d, g in ((523, 11, .25), (784, 13, .2), (1318, 17, .08))), .5)
