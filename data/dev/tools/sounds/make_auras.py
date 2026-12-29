"""magic/aura.wav and magic/aegis.wav (2026-12-28, the old ones were "dumb"): an aura is a soft warm swell, no bell and no buzz; the Aegis a deep
breath of air closing round you with a glassy shimmer on top.   python make_auras.py ../../../sound/magic"""
import sys, wave
import numpy as np
from scipy.signal import butter, sosfilt
R = 22050; bp = lambda a, b, x: sosfilt(butter(2, [a, b], 'band', fs=R, output='sos'), x)
def out(n, o, g):
    k = len(o); wet = o.copy()
    for d, a in ((.043, .35), (.071, .28), (.113, .22), (.167, .16), (.239, .11)): t = int(d * R); wet[t:] += o[:k - t] * a      # a small hall
    o = np.tanh(wet / np.abs(wet).max() * 1.2); o = o / np.abs(o).max() * g * np.minimum(1, (k - np.arange(k)) / (.25 * R)); w = wave.open(f'{sys.argv[1]}/{n}.wav', 'wb'); w.setparams((1, 2, R, 0, 'NONE', '')); w.writeframes((o * 32767).astype('<i2').tobytes()); w.close()
def pad(f, t, att, dec, r):                                              # a voice-like tone: a few detuned partials, breathing in and out
    e = (1 - np.exp(-t / att)) * np.exp(-np.maximum(0, t - att * 2) / dec); return sum(np.sin(2 * np.pi * f * h * (1 + d) * t + r.uniform(0, 6)) / h ** 1.9 for h in (1, 2, 3) for d in (-.0022, 0, .0025)) * e
r = np.random.default_rng(3); n = int(2.1 * R); t = np.arange(n) / R
out('aura', sum(pad(f, t, .22, .55, r) * g for f, g in ((146.8, 1), (220, .8), (293.7, .55), (440, .22))) + bp(300, 1400, r.standard_normal(n)) * np.exp(-((t - .35) / .28) ** 2) * .5, .55)
r = np.random.default_rng(5); n = int(2.0 * R); t = np.arange(n) / R; q = r.standard_normal(n)
o = np.sin(2 * np.pi * np.cumsum(62 + 40 * np.exp(-t * 9)) / R) * np.exp(-t * 5) * (1 - np.exp(-t * 60)) * 1.6 + sum(bp(200 + 500 * i, 500 + 900 * i, q) * np.exp(-((t - .16 - .07 * i) / .13) ** 2) * .9 for i in range(3)) + sum(pad(f, np.maximum(0, t - .14), .10, .5, r) * g * (t > .14) for f, g in ((196, .55), (293.7, .5), (392, .3)))
for i in range(9): f = r.choice([1174.7, 1568, 1760, 2349]); s = int((.2 + .055 * i) * R); u = t[:n - s]; o[s:] += np.sin(2 * np.pi * f * u) * np.exp(-u * 11) * (1 - np.exp(-u * 220)) * .09
out('aegis', o, .7)
