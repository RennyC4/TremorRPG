#!/usr/bin/env python3
"""The sealed dungeon gate (2026-12-27): sound/gate_move.wav (6 s of stone grinding) and gate_stop.wav. Run: python3 make_gate.py <sound dir>"""
import sys, wave
import numpy as np
from scipy.signal import butter, sosfilt
R = 22050; r = np.random.default_rng(4)
bp = lambda x, a, b: sosfilt(butter(2, [a, b], 'bandpass', fs=R, output='sos'), x)
def save(n, x):
    x = np.clip(x / np.abs(x).max() * .92, -1, 1); w = wave.open(f'{sys.argv[1]}/{n}.wav', 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(R); w.writeframes((x * 32767).astype('<i2').tobytes())
def thud(n, f=52, d=.5): t = np.arange(n) / R; return np.sin(6.283 * (f * t + 14 * (1 - np.exp(-t * 18)) / 18 * 3)) * np.exp(-t / d * 3) + bp(r.normal(size=n), 60, 900) * np.exp(-t * 16) * .9
N = R * 6; t = np.arange(N) / R; w = r.normal(size=N)
j = np.interp(t, np.arange(0, 6.2, .055), r.random(113) ** 1.6)               # catches and slips
x = bp(w, 45, 240) * (.55 + .6 * j) * 1.5 + bp(w, 500, 2400) * j * .42 + bp(w, 2600, 6000) * j ** 3 * .22
for k in np.sort(r.uniform(.1, 5.6, 14)): i = int(k * R); m = min(N - i, 5000); x[i:i + m] += thud(m, r.uniform(60, 110), .12)[:m] * r.uniform(.1, .4)
x *= np.clip(t / .25, 0, 1) * np.clip((6 - t) / .8, 0, 1); save('gate_move', x)
n = int(R * 1.6); y = thud(n, 40, .9); y[:3000] += bp(r.normal(size=3000), 300, 3000) * np.linspace(1, 0, 3000) ** 2; y[int(.18 * R):] += .3 * thud(n - int(.18 * R), 70, .2); save('gate_stop', y)
