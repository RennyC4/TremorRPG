#!/usr/bin/env python3
"""Voices and noises of the three giants (2026-12-27).  python3 make_sounds.py <data/sound dir>   -> giants/*.wav, 22 kHz mono
The ogre is made from the goblin chief's own recordings, far slower and with a chest under them; dragon and spirit are synthesized."""
import os, sys
import numpy as np
from scipy.io import wavfile
from scipy.signal import resample, butter, sosfilt, fftconvolve
SR = 22050; R = np.random.default_rng(3)
def load(p): r, x = wavfile.read(p); x = x.astype(float) / 32768; x = x.mean(1) if x.ndim > 1 else x; return resample(x, int(len(x) * SR / r))
def pitch(x, f): return resample(x, max(64, int(len(x) / f)))
def bp(x, a, b, o=2): return sosfilt(butter(o, [a / (SR / 2), min(.98, b / (SR / 2))], 'band', output='sos'), x)
def lp(x, f, o=2): return sosfilt(butter(o, f / (SR / 2), output='sos'), x)
def hp(x, f): return sosfilt(butter(2, f / (SR / 2), 'high', output='sos'), x)
T = lambda s: np.arange(int(s * SR)) / SR
def env(n, *P): return np.interp(np.arange(n) / n, [p[0] for p in P], [p[1] for p in P])
def slow(n, hz, lo=0., hi=1.): k = max(4, int(n / SR * hz) + 3); return np.interp(np.linspace(0, k - 1, n), np.arange(k), R.uniform(lo, hi, k))
def room(x, s=1.6, wet=.35, bright=3000): n = int(s * SR); ir = lp(R.standard_normal(n), bright) * np.exp(-np.arange(n) / SR * 5.5 / s); ir /= np.sqrt((ir ** 2).sum()); y = np.r_[x, np.zeros(n - 1)]; return y + wet * fftconvolve(x, ir)
def lay(*L):
    n = max(int(d * SR) + len(x) for x, g, d in L); y = np.zeros(n)
    for x, g, d in L: k = int(d * SR); y[k:k + len(x)] += x * g
    return y
def norm(x): return x / (np.abs(x).max() + 1e-9)
def out(name, x, peak=.9, tail=.25):
    x = hp(x, 28); x = np.tanh(norm(x) * 1.6); n = min(len(x), int(tail * SR)); x[-n:] *= np.linspace(1, 0, n) ** 1.5; x[:60] *= np.linspace(0, 1, 60); k = np.nonzero(np.abs(x) > .004)[0]; x = norm(x[:k[-1] + 1]) * peak; wavfile.write(f'{D}/giants/{name}.wav', SR, (x * 32767).astype('<i2')); print(f'{name:16}{len(x) / SR:5.1f} s')
def growl(s, f0, f1, rough=26, noise=.5, form=((300, 700, 1.), (900, 1700, .5), (2200, 4200, .22)), shape=((0, 0), (.08, 1), (.6, .8), (1, 0))):
    """a throat: pulses at a falling pitch, torn by a fast flutter, through mouth resonances"""
    n = int(s * SR); f = env(n, (0, f0 * .8), (.15, f0), (1, f1)) * (1 + .10 * (slow(n, 9) - .5) + .05 * (slow(n, 40) - .5)); ph = np.cumsum(f) / SR; saw = 2 * (ph % 1) - 1; saw2 = 2 * ((ph * .5 + .3) % 1) - 1; fl = .55 + .45 * np.sin(2 * np.pi * np.cumsum(rough * (.8 + .4 * slow(n, 6))) / SR); x = (saw + .8 * saw2) * fl + noise * R.standard_normal(n) * (.4 + .6 * fl); y = sum(g * bp(x, a, b) for a, b, g in form) + .7 * lp(x, 260); return y * env(n, *shape)
def boom(s=.9, f=62, click=.5): n = int(s * SR); t = np.arange(n) / SR; x = np.sin(2 * np.pi * np.cumsum(f * (1 + 1.6 * np.exp(-t * 26))) / SR) * np.exp(-t * 6.5 / s * .9); d = lp(R.standard_normal(n), 900) * np.exp(-t * 11) * click * 2.2; return x + d + .5 * lp(R.standard_normal(n), 240) * np.exp(-t * 4.5)
def rubble(s=.9, k=22): return lay(*[(bp(R.standard_normal(int(R.uniform(.02, .07) * SR)), 300, R.uniform(900, 3000)), R.uniform(.1, .5), R.uniform(.02, s) ** 1.2) for _ in range(k)])
def choir(s, notes, vib=5., bright=1.):
    n = int(s * SR); t = np.arange(n) / SR; y = np.zeros(n)
    for f in notes:
        for d in (-.006, 0, .007): ph = 2 * np.pi * np.cumsum(f * (1 + d + .004 * np.sin(2 * np.pi * vib * t + R.uniform(0, 6)))) / SR + R.uniform(0, 6); y += np.sin(ph) + .35 * bright * np.sin(2 * ph) + .16 * bright * np.sin(3 * ph)
    return y / len(notes)
def main():
    m = lambda n: load(f'{D}/monsters/goblin_chief_{n}.wav')
    chest = lambda s, a=1.: growl(s, 46, 30, 13, .35, ((90, 300, 1.), (320, 620, .5)))
    v, a1, p, d = m('sight1'), m('attack1'), m('pain1'), m('death1')
    out('ogre_roar', room(lay((pitch(v, .46), 1, 0), (pitch(a1, .40), .5, .25), (norm(growl(2.2, 70, 42, 17, .5)) * .5, 1, .1), (norm(chest(2.4)) * .5, 1, 0)), 1.8, .4, 1800))
    out('ogre_attack1', room(lay((pitch(a1, .50), 1, 0), (norm(chest(.9)) * .4, 1, 0)), 1., .25, 1800)); out('ogre_attack2', room(lay((pitch(p, .44), 1, 0), (norm(chest(1.)) * .4, 1, 0)), 1., .25, 1800))
    out('ogre_pain', room(lay((pitch(p, .52), 1, 0), (norm(chest(.7)) * .3, 1, 0)), 1., .25, 1800)); out('ogre_warn', room(lay((norm(growl(1.9, 52, 40, 11, .3, ((90, 320, 1.), (350, 700, .45)))), 1, 0)), 1., .2, 1200), .8)
    out('ogre_death', room(lay((pitch(d, .42), 1, 0), (norm(growl(2.6, 64, 26, 12, .5)) * .6, 1, .15)), 2., .45, 1500))
    out('dragon_roar', room(lay((norm(growl(2.7, 128, 58, 31, .9, ((260, 640, 1.), (900, 1900, .8), (2400, 5200, .5)))), 1, 0), (norm(growl(2.5, 61, 34, 15, .5)) * .8, 1, .05), (norm(growl(1.6, 330, 150, 44, .6, ((700, 1500, 1.), (2000, 4600, .7)), ((0, 0), (.1, 1), (.4, .5), (1, 0)))) * .45, 1, .12)), 2.6, .5, 2600))
    out('dragon_attack1', room(norm(growl(.95, 150, 80, 34, .9, ((300, 760, 1.), (1000, 2200, .8), (2500, 5200, .5)), ((0, 0), (.12, 1), (.5, .6), (1, 0)))), 1.2, .3)); out('dragon_attack2', room(lay((norm(growl(1.1, 110, 62, 27, 1., ((260, 640, 1.), (900, 2000, .8), (2600, 5000, .4)), ((0, 0), (.25, 1), (.6, .7), (1, 0)))), 1, 0)), 1.2, .3))
    out('dragon_pain', room(norm(growl(1., 260, 120, 40, .7, ((500, 1200, 1.), (1500, 3600, .8)), ((0, 0), (.06, 1), (.4, .6), (1, 0)))), 1.4, .35)); out('dragon_warn', room(norm(growl(2.4, 48, 40, 19, .5, ((80, 260, 1.), (300, 640, .5), (1500, 3500, .12)), ((0, 0), (.3, 1), (.7, .9), (1, 0)))), 1., .2, 1500), .8)
    out('dragon_death', room(lay((norm(growl(1.6, 170, 80, 36, .8, ((350, 900, 1.), (1100, 2600, .8), (2600, 5200, .4)))), 1, 0), (norm(growl(3., 84, 24, 14, .8)), .8, .7)), 2.8, .5, 2200))
    A = [110, 164.8, 220, 261.6]; n = lambda x, *P: x * env(len(x), *P); wh = lambda s: bp(R.standard_normal(int(s * SR)), 900, 3800) * slow(int(s * SR), 9, .1, 1)
    out('spirit_roar', room(lay((n(choir(2.8, [146.8, 207.6, 293.6, 415.3], 5.5), (0, 0), (.25, 1), (.6, .8), (1, 0)), .5, 0), (n(choir(2.4, [1174, 1244], 7), (0, 0), (.4, 1), (1, 0)), .10, .1), (n(wh(2.6), (0, 0), (.4, 1), (1, 0)), .25, 0), (n(choir(2.8, [55, 58.3], 3), (0, 0), (.3, 1), (1, 0)), .5, 0)), 3., .7, 4000))
    out('spirit_attack1', room(lay((n(choir(1.1, [220, 311.1, 440], 6), (0, 0), (.5, 1), (1, 0)), .5, 0), (n(wh(1.1), (0, 0), (.6, 1), (1, 0)), .3, 0)), 1.6, .5, 4000)); out('spirit_attack2', room(lay((n(choir(1.2, [196, 277.2, 392, 554], 6), (0, 0), (.3, 1), (1, 0)), .5, 0), (n(wh(1.1), (0, 0), (.3, 1), (1, 0)), .3, 0)), 1.6, .5, 4000))
    out('spirit_pain', room(lay((n(choir(.8, [466, 494, 698], 8), (0, 0), (.08, 1), (1, 0)), .5, 0), (n(wh(.7), (0, 0), (.1, 1), (1, 0)), .3, 0)), 1.6, .5, 4500)); out('spirit_warn', room(lay((n(choir(2.4, A, 4), (0, 0), (.4, 1), (1, 0)), .5, 0), (n(wh(2.2), (0, 0), (.5, 1), (1, 0)), .3, 0)), 2., .5, 3500), .7)
    f = np.linspace(1, .42, int(3.2 * SR)); t = np.cumsum(f) / SR; fall = sum(np.sin(2 * np.pi * q * t + i) for i, q in enumerate([293.6, 311.1, 440, 622])) ; out('spirit_death', room(lay((n(fall, (0, 0), (.1, 1), (.5, .7), (1, 0)), .3, 0), (n(wh(3.2), (0, 0), (.2, 1), (1, 0)), .35, 0), (n(choir(3., [55, 82.4], 3), (0, 0), (.3, 1), (1, 0)), .3, .2)), 3.2, .7, 4000))
    out('step1', lay((boom(.85, 48, .5), 1, 0), (rubble(.4, 10), .22, .03)), .85); out('step2', lay((boom(.8, 43, .6), 1, 0), (rubble(.4, 12), .25, .02)), .85)
    out('slam', room(lay((boom(1.3, 40, 1.), 1.2, 0), (boom(.7, 90, 1.), .6, .01), (rubble(1.1, 46), .5, .03)), 1.4, .3, 1200)); out('boulder', room(lay((boom(1.1, 52, 1.2), 1, 0), (rubble(1.2, 60), .7, .02)), 1., .25, 2000))
    w = lambda s, k: lp(R.standard_normal(int(s * SR)), k) * np.sin(np.pi * np.linspace(0, 1, int(s * SR)) ** .7) ** 2
    out('wing1', lay((w(.62, 420), 1, 0), (bp(w(.4, 3000), 500, 2600), .35, .14)), .8); out('wing2', lay((w(.7, 360), 1, 0), (bp(w(.4, 3000), 400, 2200), .3, .18)), .8)
    k = int(2.6 * SR); fire = R.standard_normal(k); roar = lp(fire, 420) * 2.2 * slow(k, 17, .6, 1) + bp(fire, 500, 2400) * .8 * slow(k, 26, .3, 1) + hp(fire, 3000) * .15 * slow(k, 40, 0, 1); out('breath', roar * env(k, (0, 0), (.06, 1), (.8, .9), (1, 0)), .9, .3)
    out('pulse', room(lay((n(choir(.9, [55, 110, 164.8], 3), (0, 1), (1, 0)), .8, 0), (boom(1.1, 50, .3), .9, 0), (n(choir(1.4, [880, 1318, 1760], 6), (0, 1), (.2, .5), (1, 0)), .14, 0)), 2., .5, 4000)); out('star', room(lay((n(choir(.5, [988, 1480, 1976], 0), (0, 1), (.2, .4), (1, 0)), .4, 0), (boom(.45, 95, .4), .7, 0)), 1., .4, 5000), .8)
    r = n(choir(.9, [392, 523, 784], 9), (0, 0), (.8, 1), (1, 0)); out('vanish', room(lay((r, .4, 0), (n(wh(.9), (0, 0), (.85, 1), (1, 0)), .5, 0)), 1.2, .5, 5000), .8)
    s = T(2.2); suck = np.sin(2 * np.pi * np.cumsum(40 + 60 * (s / 2.2) ** 2) / SR) * (s / 2.2) ** .7; out('well', lay((suck, .8, 0), (lp(R.standard_normal(len(s)), 700) * slow(len(s), 8, .4, 1) * (s / 2.2), .8, 0), (n(choir(2.2, [233, 247, 349], 7), (0, 0), (.95, 1), (1, 0)), .3, 0)), .85, .06)
if __name__ == '__main__': D = sys.argv[1]; os.makedirs(D + '/giants', exist_ok=True); main()
