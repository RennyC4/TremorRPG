"""Maul sounds (2026-12-27): a hammer the size of a sheep meeting the ground.   python make_mauls.py ../../../sound"""
import sys, wave
import numpy as np
from scipy.signal import butter, sosfilt
R = 22050; bp = lambda a, b, x: sosfilt(butter(2, [a, b], 'band', fs=R, output='sos'), x)
for i, s in enumerate((1, 2)):
    r = np.random.default_rng(s); n = int(1.15 * R); k = np.arange(n) / R; q = r.standard_normal(n); p = 1 - .1 * i
    o = np.sin(2*np.pi*np.cumsum(38*p + 105*p*np.exp(-k*21))/R) * np.exp(-k*6.5) * 6 + np.sin(2*np.pi*np.cumsum(82*p + 190*np.exp(-k*50))/R) * np.exp(-k*15) * 3      # the boom
    o += q * np.exp(-k*260) * 6 + bp(260, 1700, q) * np.exp(-k*24) * 5 + bp(70, 330, q) * np.exp(-k*7.5) * 7      # the blow and the rumble
    for j in range(38):      # stones and dirt coming down again
        t = int((.05 + r.exponential(.20)) * R)
        if t < n - 900: u = np.arange(n - t) / R; o[t:] += bp(r.uniform(400, 1200), r.uniform(2200, 5200), r.standard_normal(n - t)) * np.exp(-u * r.uniform(60, 160)) * r.uniform(.4, 1.6)
    for d, g in ((.09, .2), (.17, .12)): t = int(d*R); o[t:] += g * bp(60, 900, o)[:n - t]
    o = np.tanh(o / np.abs(o).max() * 2.4); o = o / np.abs(o).max() * .95 * np.minimum(1, (n - np.arange(n)) / 800)
    w = wave.open(f'{sys.argv[1]}/maul{i+1}.wav', 'wb'); w.setparams((1, 2, R, 0, 'NONE', '')); w.writeframes((o * 32767).astype('<i2').tobytes()); w.close()
