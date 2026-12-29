#!/usr/bin/env python3
"""The music of the Duskmarch and Castle Dracula (2026-12-28). Written as notes, played by instruments made of nothing but numpy / scipy:
no samples, no recordings, no soundfonts. Same seeds, same bytes.

  python3 -B make_music.py <data/sound dir> [piece ...]      renders music/<piece>.ogg (ffmpeg with libvorbis must be there)
  python3 -B make_music.py --check [piece ...]               reads the scores only: bar lengths, ranges, chords, dissonances, parallels
  python3 -B make_music.py --score                           prints the two main themes

  pieces: dusk/1 dusk/2 harrow/1 castle/1 castle/2 castle/3 dracula/1 dracula/2 dracula/3 dracula/victory

Two themes run through all of it, and one is the other upside down:
  the Count   C G Ab G | F# G Eb      falls a fourth, circles, falls again. Minor, dotted like a French overture, proud.
  Quazzon     Bb Bb Eb D Eb | F F Eb G   the same bones turned round: climbs a fourth, hammers, climbs again. Major.
In the first pieces they are only hinted at, in dracula/3 the second one wins over the first.

Every piece is a loop without a seam: notes and the hall's tail that run over the end are laid over the start."""
import sys, os, re, subprocess, zlib
import numpy as np
from scipy import fft as sfft
from scipy.signal import butter, sosfilt

SR = 44100
F = np.float32
TAU = 2 * np.pi


def rng_of(*k):
    """a random generator that depends on nothing but its name: the order things are rendered in never matters"""
    return np.random.default_rng(zlib.crc32(repr(k).encode()))


def hz(m): return 440. * 2 ** ((m - 69) / 12)
def db(x): return 10 ** (x / 20)
def tt(n): return np.arange(n, dtype=F) / SR


# ------------------------------------------------------------------------------------------------------------------ filters, room
def sos(kind, f, order=2): return butter(order, np.minimum(np.asarray(f, float), SR * .47), kind, fs=SR, output='sos')
def lp(x, f, o=2): return sosfilt(sos('low', f, o), x, axis=0).astype(F)
def hp(x, f, o=2): return sosfilt(sos('high', f, o), x, axis=0).astype(F)
def bp(x, a, b, o=2): return sosfilt(sos('band', (a, b), o), x, axis=0).astype(F)


def minphase(mag, n=4096):
    """impulse response (n samples, no pre-ringing) with the magnitude mag(f)"""
    f = np.fft.rfftfreq(2 * n, 1 / SR); l = np.log(np.maximum(mag(f), 1e-5)); c = np.fft.irfft(l); c[1:n] *= 2; c[n + 1:] = 0
    h = np.fft.irfft(np.exp(np.fft.rfft(c)))[:n]; h[-n // 8:] *= np.linspace(1, 0, n // 8); return h


def curve(*pts):
    """magnitude from (Hz, dB) points, straight lines over log f"""
    a = np.log([p[0] for p in pts]); b = np.array([p[1] for p in pts], float); return lambda f: 10 ** (np.interp(np.log(np.maximum(f, 1)), a, b) / 20)


def bumps(base, *pk):
    """base curve plus resonances (Hz, dB, Q)"""
    def g(f):
        m = base(f); f = np.maximum(f, 1)
        for c, d, q in pk: m = m * 10 ** (d / 20 / (1 + (q * (f / c - c / f)) ** 2))
        return m
    return g


def loopconv(x, h):
    """convolution on a circle: what rings over the end of the loop is heard at its start. x: n x 2 or n, h the same or mono"""
    n = len(x); h = h[:n]
    if x.ndim == 1: return sfft.irfft(sfft.rfft(x) * sfft.rfft(h.astype(F), n), n).astype(F)
    o = np.empty_like(x)
    for c in range(2): o[:, c] = sfft.irfft(sfft.rfft(x[:, c]) * sfft.rfft((h if h.ndim == 1 else h[:, c]).astype(F), n), n)
    return o


def hall(sec=4.2, dark=1., pre=.028, size=1., seed=1, low=1.15):
    """a stone hall: a few early echoes from walls and vault, then dense noise whose high part dies first. Stereo impulse response"""
    r = rng_of('hall', seed); n = int((sec * 1.15 + pre) * SR); t = np.arange(n) / SR; o = np.zeros((n, 2))
    bands = ((30, 120, low), (120, 300, 1.1), (300, 700, 1.), (700, 1500, .9), (1500, 3000, .70), (3000, 6000, .46), (6000, 12000, .27))
    for a, b, k in bands:
        T = sec * k ** dark; w = r.standard_normal((n, 2)); w = sosfilt(butter(2, (a, b), 'band', fs=SR, output='sos'), w, axis=0)
        g = np.sqrt(np.minimum(1, t / (.045 * size))) * np.exp(-6.9 * t / T); o += w * g[:, None] * (1. if a > 100 else .8) / np.sqrt((b - a) / 1000 + .15) * (.55 if a >= 3000 else 1)
    o = np.r_[np.zeros((int(pre * SR), 2)), o][:n]; o /= np.sqrt((o ** 2).sum() / 2)
    for i in range(14):      # early echoes: side walls, floor, vault, end wall
        d = pre * .5 + size * (.006 + .0095 * i ** 1.25) * r.uniform(.85, 1.15); g = .22 * .84 ** i; p = r.uniform(.15, .85); j = int(d * SR); q = 40; w = np.hanning(q) * r.choice((1, 1, -1))
        o[j:j + q, 0] += w * g * np.sqrt(1 - p) * .28; o[j:j + q, 1] += w * g * np.sqrt(p) * .28
    return o.astype(F)


# ------------------------------------------------------------------------------------------------------------------ wave tables
TN = 4096


def table(a, ph=None):
    """one period with harmonic amplitudes a[0] (fundamental), a[1] ..."""
    k = min(len(a), TN // 2 - 1); s = np.zeros(TN // 2 + 1, complex); s[1:k + 1] = np.asarray(a[:k]) * np.exp(1j * (np.zeros(k) if ph is None else np.asarray(ph[:k]))) * -1j
    w = np.fft.irfft(s) * TN / 2; return np.append(w, w[0]).astype(F)


def look(tab, ph):
    x = (ph - np.floor(ph)) * TN; i = x.astype(np.int32); f = (x - i).astype(F); return tab[i] * (1 - f) + tab[i + 1] * f


def up(c, h=64):
    """control curve (one value per 64 samples) to one value per sample"""
    return (c[:-1, None] + np.diff(c)[:, None] * (np.arange(h) / h)[None]).ravel()


def slow(r, n, rate, h=64):
    """smooth random walk around 0, about +-1, n control steps, 'rate' wishes per second"""
    k = max(4, int(n * h / SR * rate) + 4); return np.interp(np.linspace(0, k - 1.001, n), np.arange(k), r.normal(0, .6, k))


# ------------------------------------------------------------------------------------------------------------------ instruments that ring by themselves
# each returns one long mono note; Song.play cuts it to length and lets go of it. All are made of decaying partials.
def ring(n, parts):
    """parts: (Hz, amplitude, tau, phase). A partial is only rendered as long as it can be heard"""
    o = np.zeros(n, F)
    for f, a, tau, p in parts:
        if f > SR * .44 or f < 12 or abs(a) < 1e-5: continue
        m = min(n, int(tau * 7.5 * SR) + 200); t = tt(m); o[:m] += F(a) * np.sin(F(TAU * f) * t + F(p)) * np.exp(-t / F(tau))
    return o


def knock(n, r, f=(105, 180, 290, 410, 640), a=.06, tau=.035): return ring(n, [(q * r.uniform(.96, 1.04), a * r.uniform(.5, 1.2) * (1 - .1 * i), tau * r.uniform(.7, 1.3), r.uniform(0, 6)) for i, q in enumerate(f)])


def burst(n, r, a, b, tau, g, at=0.):
    m = min(n, int(tau * 9 * SR) + 64); w = bp(r.standard_normal(m + 200), a, b)[200:]; o = np.zeros(n, F); k = int(at * SR); m = min(m, n - k); o[k:k + m] = (g * w[:m] * np.exp(-tt(m) / tau)).astype(F); return o


def harpsi(m, sec):
    """harpsichord: quill plucks near the end of the string (weak 7th partial), two unison strings a hair apart, a quieter octave string, the box answers"""
    f0 = hz(m); r = rng_of('harpsi', m); n = int(sec * SR); P = []
    for mul, g, cents in ((1, 1., 0.), (1, .75, r.uniform(.9, 2.)), (2, .30, r.uniform(-1.5, 1.5))):
        f = f0 * mul * 2 ** (cents / 1200); B = 3e-6 * (f / 100) ** 1.7; beta = .135 if mul == 1 else .16; t1 = 2.1 * (220 / f) ** .5
        for k in range(1, 90):
            fk = f * k * np.sqrt(1 + B * k * k)
            if fk > 15500: break
            a = np.sin(np.pi * k * beta) * k ** -.42 / np.sqrt(1 + (fk / 3300) ** 3.2) * 10 ** (r.normal(0, 2.) / 20) * min(1, (fk / 170) ** .7)
            P.append((fk, g * a, t1 / (1 + (fk / 1500) ** .95) + .02, 0 if k % 2 else .3))
    x = ring(n, P); x /= np.abs(x[:4000]).max(); x += burst(n, r, 1800, 9000, .0016, .55) + burst(n, r, 600, 2500, .006, .10) + knock(n, r, a=.035); x[:20] *= np.linspace(0, 1, 20, dtype=F); return x * F(.30 * (1 + .25 * np.clip((60 - m) / 24, -1, 1)))


def pluck(m, sec, beta=.22, hard=2300., t1=1.9, slope=1., B=2e-5, name='pluck', wood=.10, body=((110, 5, 6), (215, 4, 7), (400, 2, 5))):
    """gut or wire over a wooden box: harp, lute, pizzicato"""
    f0 = hz(m); r = rng_of(name, m); n = int(sec * SR); P = []
    for k in range(1, 70):
        fk = f0 * k * np.sqrt(1 + B * k * k)
        if fk > 12000: break
        a = np.sin(np.pi * k * beta) * k ** -slope / np.sqrt(1 + (fk / hard) ** 4)
        for c, d, q in body: a *= 10 ** (d / 20 / (1 + (q * (fk / c - c / fk)) ** 2))
        P.append((fk, a, t1 * (220 / f0) ** .55 / (1 + (fk / 1300) ** 1.1) + .015, 0)); P.append((fk * (1 + r.uniform(.0003, .0012)), a * .35, t1 * 1.5 * (220 / f0) ** .55 / (1 + (fk / 1100) ** 1.1) + .015, .4))
    x = ring(n, P); x /= np.abs(x[:6000]).max(); x += knock(n, r, a=wood, tau=.03) + burst(n, r, 500, 3000, .004, wood * 1.6); x[:24] *= np.linspace(0, 1, 24, dtype=F); return x * F(.34)


def harp(m, sec): return pluck(m, sec, .30, 1900, 2.6, .95, 1e-5, 'harp', .05)
def lute(m, sec): return pluck(m, sec, .17, 3000, 1.2, .75, 2e-5, 'lute', .11)
def pizz(m, sec): return pluck(m, sec, .24, 1500, .38, .9, 2e-5, 'pizz', .16, ((95, 4, 4), (190, 5, 5), (430, 3, 4)))


def cimbalom(m, sec):
    """hammered dulcimer of the inns: courses of wire strings, cotton on the hammer, no damper to speak of"""
    f0 = hz(m); r = rng_of('cimb', m); n = int(sec * SR); P = []
    for c in (-1.6, 0., 1.9, .7):
        f = f0 * 2 ** (c * r.uniform(.7, 1.3) / 1200)
        for k in range(1, 50):
            fk = f * k * np.sqrt(1 + 9e-5 * k * k)
            if fk > 13000: break
            a = abs(np.sin(np.pi * k * .11)) * k ** -.75 / np.sqrt(1 + (fk / 2600) ** 3) * 10 ** (r.normal(0, 1.5) / 20); P.append((fk, a, 1.5 * (330 / f0) ** .4 / (1 + (fk / 1700) ** 1.1) + .02, r.uniform(0, 1.2)))
    x = ring(n, P); x /= np.abs(x[:6000]).max(); x += burst(n, r, 900, 5000, .004, .22) + knock(n, r, (140, 230, 370, 560), .07, .04); x[:30] *= np.linspace(0, 1, 30, dtype=F); return x * F(.30)


def celesta(m, sec):
    """felt hammer on a steel plate over a wooden box"""
    f = hz(m); r = rng_of('cel', m); n = int(sec * SR); t1 = 1.25 * (520 / f) ** .5
    x = ring(n, ((f, 1, t1, 0), (f * 1.0011, .30, t1 * 1.3, 1), (f * 2.002, .10, t1 * .5, 2), (f * 3.98, .17, t1 * .28, 1), (f * 2.76, .06, .06, 0), (f * 5.41, .10, .05, 1), (f * 9.1, .04, .02, 2)))
    x += burst(n, r, 700, 4000, .003, .10) + knock(n, r, (210, 390, 620), .035, .025); x[:40] *= np.linspace(0, 1, 40, dtype=F); return x * F(.30)


def bell(m, sec, crack=0.):
    """church bell; m is the strike note. Hum an octave below, minor third, fifth, octave: that is why bells sound sad"""
    f = hz(m); r = rng_of('bell', m, crack); n = int(sec * SR); T = 6.5 * (220 / f) ** .6; P = []
    for q, a, k in ((.5, .55, 1.5), (1., .75, .8), (1.19, .80, .75), (1.5, .30, .42), (2., 1., .50), (2.51, .30, .25), (2.66, .28, .22), (3.01, .40, .22), (4.02, .30, .14), (5.05, .20, .09), (5.4, .14, .08), (6.3, .13, .06), (8.1, .08, .04), (10.2, .05, .03)):
        d = r.uniform(.0006, .0016) * (1 + 9 * crack)
        for s in (-1, 1): P.append((f * q * (1 + s * d), a * .5 * (1 if s > 0 else 1 - .3 * r.random()), T * k * (1 - .75 * crack) + .01, r.uniform(0, 6)))
    x = ring(n, P) + burst(n, r, 1200, 7000, .006, .5) + burst(n, r, 250, 1200, .012, .3)
    if crack: x += crack * .8 * np.tanh(4 * ring(n, [(f * q, .3, T * .16, r.uniform(0, 6)) for q in (1.07, 1.63, 2.21, 2.9, 3.7)])) * (.6 + .4 * np.sign(np.sin(TAU * f * .5 * tt(n))))
    x[:30] *= np.linspace(0, 1, 30, dtype=F); return x * F(.22)


def tubular(m, sec):
    f = hz(m); r = rng_of('tub', m); n = int(sec * SR); T = 3.4 * (260 / f) ** .4
    x = ring(n, [(f * q * (1 + s * 4e-4), a * .5, T * k, r.uniform(0, 6)) for q, a, k in ((.5, .16, 1.), (1., .9, 1.), (1.503, .30, .7), (2.0, .75, .6), (2.62, .45, .45), (3.3, .30, .32), (4.1, .20, .22), (4.95, .15, .16), (6.9, .08, .1)) for s in (-1, 1)])
    x += burst(n, r, 900, 6000, .004, .4); x[:24] *= np.linspace(0, 1, 24, dtype=F); return x * F(.24)


def timp(m, sec):
    """kettledrum: the first sideways mode gives the note, 3:2 and 2:1 above it, a thud that dies at once"""
    f = hz(m); r = rng_of('timp', m); n = int(sec * SR); t = tt(n); g = 1 + .013 * np.exp(-t / .06); ph = np.cumsum(g, dtype=np.float64) / SR; o = np.zeros(n, F)
    for q, a, tau in ((1., 1., 1.15), (1.504, .62, .80), (1.99, .34, .55), (2.44, .22, .36), (2.9, .14, .28), (.86, .55, .10), (1.72, .35, .07), (3.37, .1, .16), (4.1, .07, .1)): o += (a * np.sin(TAU * f * q * ph + r.uniform(0, 1)) * np.exp(-t / tau)).astype(F)
    o += burst(n, r, 60, 700, .014, 2.2) + burst(n, r, 900, 3000, .004, .35); o[:40] *= np.linspace(0, 1, 40, dtype=F); return o * F(.32)


RING = dict(harpsi=harpsi, harp=harp, lute=lute, pizz=pizz, cimbalom=cimbalom, celesta=celesta, bell=bell, tubular=tubular, timp=timp, badbell=lambda m, s: bell(m, s, .5))
LETGO = dict(harpsi=.035, harp=.25, lute=.09, pizz=.12, cimbalom=.35, celesta=.35, bell=3., badbell=3., tubular=1.2, timp=.5)      # seconds a note takes to die once it is let go


# ------------------------------------------------------------------------------------------------------------------ drums
def skin(n, r, f, bend, tb, tau, modes=((1, 1., 1.), (1.59, .5, .5), (2.14, .28, .35), (2.65, .2, .25), (3.16, .12, .2))):
    """a drum head: the pitch falls right after the blow"""
    t = tt(n); ph = np.cumsum(1 + bend * np.exp(-t / tb), dtype=np.float64) * f / SR; return sum(((a * np.sin(TAU * q * ph + .3 * i) * np.exp(-t / (tau * k))).astype(F) for i, (q, a, k) in enumerate(modes)), np.zeros(n, F))


def metal(n, r, lo, hi, count, tau, tilt=.0):
    """plates: a crowd of partials that have nothing to do with each other"""
    f = np.exp(r.uniform(np.log(lo), np.log(hi), count)); return ring(n, [(q, r.uniform(.3, 1) * (q / lo) ** tilt / np.sqrt(count), tau * r.uniform(.5, 1.4) * (3000 / (q + 1500)) ** .7, r.uniform(0, 6)) for q in f])


def d_kick(r, n=int(.42 * SR)): return np.tanh(1.7 * (skin(n, r, 51, 2.3, .021, .115, ((1, 1, 1.),)) + burst(n, r, 1800, 6000, .0022, .75) + burst(n, r, 90, 400, .010, .8))) * F(.62)
def d_snare(r, n=int(.40 * SR)): return np.tanh(1.4 * (skin(n, r, 186, .35, .012, .055, ((1, .8, 1.), (1.78, .6, .7), (2.4, .3, .5))) + burst(n, r, 1100, 8500, .075, .75) + burst(n, r, 2200, 7000, .012, 1.3) + burst(n, r, 300, 900, .02, .7))) * F(.40)
def d_tom(f): return lambda r, n=int(.75 * SR): np.tanh(1.2 * (skin(n, r, f, .55, .05, .17) + burst(n, r, 700, 4000, .006, .55) + burst(n, r, 120, 500, .02, .6))) * F(.50)
def d_hat(r, n=int(.12 * SR)): return hp(metal(n, r, 5200, 15000, 60, .022, -.1) * 2 + burst(n, r, 6500, 15000, .016, .8), 5200) * F(.16)
def d_open(r, n=int(.55 * SR)): return hp(metal(n, r, 4500, 15000, 80, .16, -.1) * 2 + burst(n, r, 6000, 15000, .10, .7), 4300) * F(.15)
def d_ride(r, n=int(1.4 * SR)): return hp(metal(n, r, 2600, 13000, 70, .42, -.35) * 1.2 + ring(n, [(q, .35, .5, 0) for q in (3110, 4270, 5330)]) + burst(n, r, 4000, 12000, .012, .8), 2400) * F(.12)
def d_crash(r, n=int(3.2 * SR)):
    t = tt(n); w = bp(r.standard_normal(n), 2600, 15000) * np.exp(-t / .55) * (1 - .6 * np.exp(-t / .03)); return hp(metal(n, r, 700, 14000, 240, 1.05, -.22) * 2.6 + w * .55 + burst(n, r, 3000, 14000, .02, .9), 420) * F(.17)
def d_taiko(r, n=int(1.5 * SR)): return np.tanh(1.35 * (skin(n, r, r.uniform(58, 66), .75, .035, .30) + burst(n, r, 180, 1500, .016, 1.3) + burst(n, r, 1500, 5000, .0035, .7) + burst(n, r, 60, 220, .05, .9))) * F(.62)
def d_war(r, n=int(1.9 * SR)):
    """five men on big drums, none exactly together"""
    o = np.zeros(n, F)
    for i in range(5): k = int(abs(r.normal(0, .0085)) * SR); x = skin(n - k, r, r.uniform(50, 82), .7, .04, r.uniform(.2, .36)) + burst(n - k, r, 150, 1300, .02, 1.3) + burst(n - k, r, 1300, 4500, .004, .6); o[k:] += x * r.uniform(.3, .5)
    return np.tanh(1.2 * o) * F(.66)
def d_frame(r, n=int(.5 * SR)): return (skin(n, r, 92, .25, .03, .10) + burst(n, r, 200, 1800, .012, .8) + burst(n, r, 2500, 7000, .02, .10)) * F(.40)
def d_jingle(r, n=int(.3 * SR)): return hp(sum((np.r_[np.zeros(k, F), metal(n - k, r, 4800, 13000, 24, .05)] for k in (0, 380, 900)), np.zeros(n, F)), 4000) * F(.25)
def d_tick(r, n=int(.12 * SR)): return (ring(n, [(q * r.uniform(.99, 1.01), a, tau, 0) for q, a, tau in ((1480, .5, .010), (2310, .6, .007), (3650, .4, .005), (720, .35, .014))]) + burst(n, r, 2500, 9000, .0012, .8)) * F(.33)
def d_tock(r, n=int(.16 * SR)): return (ring(n, [(q * r.uniform(.99, 1.01), a, tau, 0) for q, a, tau in ((910, .6, .014), (1390, .5, .010), (2200, .3, .006), (430, .5, .02))]) + burst(n, r, 1500, 6000, .0015, .7)) * F(.36)
def d_anvil(r, n=int(1.6 * SR)): return (ring(n, [(q * (1 + s * 6e-4), a * .5, tau, 0) for q, a, tau in ((1046, .5, .5), (1741, .7, .42), (2603, .8, .36), (3920, .6, .25), (5210, .5, .16), (7090, .35, .1)) for s in (-1, 1)]) + burst(n, r, 2000, 11000, .003, 1.) + burst(n, r, 200, 900, .01, .6)) * F(.22)
def d_stick(r, n=int(.10 * SR)): return (ring(n, ((830, .7, .012, 0), (1710, .6, .009, 1), (2900, .4, .006, 0))) + burst(n, r, 1200, 7000, .002, .9)) * F(.30)
def d_shaker(r, n=int(.10 * SR)): t = tt(n); return bp(r.standard_normal(n), 4200, 11000) * np.sin(np.pi * np.minimum(1, t / .07)) ** 2 * F(.10)
DRUM = dict(kick=d_kick, snare=d_snare, tom1=d_tom(148), tom2=d_tom(112), tom3=d_tom(80), hat=d_hat, open=d_open, ride=d_ride, crash=d_crash, taiko=d_taiko, war=d_war, frame=d_frame, jingle=d_jingle, tick=d_tick, tock=d_tock, anvil=d_anvil, stick=d_stick, shaker=d_shaker)
DPAN = dict(kick=0, snare=-.05, tom1=-.35, tom2=.1, tom3=.4, hat=.35, open=.35, ride=-.4, crash=-.3, taiko=0, war=0, frame=.15, jingle=.3, tick=.45, tock=-.45, anvil=.25, stick=-.3, shaker=.3)


# ------------------------------------------------------------------------------------------------------------------ pipe organ
def pipewave(kind, f):
    """harmonics of one pipe, by family; the higher the pipe, the fewer of them"""
    k = np.arange(1, 65); q = dict(principal=(0, -3, -7, -12, -15, -20, -23, -27, -30, -33, -36, -39), flute=(0, -27, -17, -38, -29, -46, -40), string=(0, 0, -2, -4, -7, -9, -12, -14, -17, -19, -22, -24, -27, -29, -32, -35),
             reed=(-5, 0, -1, -2, -4, -6, -7, -9, -11, -13, -15, -17, -19, -21, -23, -25, -27, -29, -31, -33, -35, -37, -39, -41))[kind]
    a = np.zeros(64); a[:len(q)] = 10 ** (np.array(q) / 20); fk = f * k; return np.where(fk < 15000, a / np.sqrt(1 + (fk / (5200 if kind == 'reed' else 6500)) ** 4), 0)


# a stop is (family, pitch as a multiple of the 8 foot note, level in dB)
STOPS = dict(
    flutes=(('flute', 1, 0), ('flute', 2, -7)), soft=(('flute', 1, 0), ('principal', 1, -9), ('flute', 2, -10)),
    principals=(('principal', 1, 0), ('principal', 2, -4), ('flute', 1, -4), ('principal', 4, -11)),
    plenum=(('principal', 1, 0), ('flute', 1, -5), ('principal', 2, -2.5), ('principal', 3, -10), ('principal', 4, -6.5), ('mix', 6, -13), ('mix', 8, -14), ('mix', 12, -18)),
    tutti=(('principal', 1, 0), ('reed', 1, -4), ('principal', .5, -8), ('principal', 2, -2.5), ('principal', 3, -10), ('principal', 4, -7), ('mix', 6, -13), ('mix', 8, -14), ('mix', 12, -18)),
    trumpet=(('reed', 1, 0), ('principal', 1, -4), ('principal', 2, -7), ('mix', 6, -19)),
    pedal=(('flute', .5, 0), ('principal', 1, -4), ('principal', .5, -7)), bigpedal=(('flute', .5, 0), ('reed', .5, -8), ('principal', 1, -3), ('principal', .5, -4), ('reed', 1, -12), ('principal', 2, -11)))


def organ(m, sec, reg):
    """one key: every stop that is drawn speaks with its own pipe, each a hair out of tune, low pipes slowly, with a breath of wind first. Stereo"""
    n = int(sec * SR); t = tt(n); o = np.zeros((n, 2), F)
    for i, (kind, mul, g) in enumerate(STOPS[reg]):
        f = hz(m) * mul; fam = 'principal' if kind == 'mix' else kind
        while kind == 'mix' and f > 4200: f /= 2
        if f > 7000 or f < 15: continue
        r = rng_of('pipe', m, kind, mul, i); c = r.normal(0, 1.3); f *= 2 ** (c / 1200); a = pipewave(fam, f); T = table(a, r.uniform(0, 6, 64)); T2 = table(a * np.array([.6, 2.2, 1.8, 1.3] + [1.] * 60) * .8, r.uniform(0, 6, 64))
        ta = .010 + (2.0 if fam != 'reed' else 1.0) / f; ph = f * (np.arange(n) / SR) * 1. + .0009 * np.sin(TAU * r.uniform(.3, .8) * np.arange(n) / SR) + r.random()
        e = 1 - np.exp(-t / ta) * (1 + t / ta); w = (r.standard_normal(n) * F(1)); m2 = min(n, int(.16 * SR)); ch = np.zeros(n, F)
        ch[:m2] = bp(w[:m2], min(1.6 * f, 6000), min(6.5 * f + 300, 13000)) * np.exp(-t[:m2] / (.012 + 2 / f)) * (1 - np.exp(-t[:m2] / .003)) * F(.55 if fam != 'reed' else .2)
        x = look(T, ph) * e + look(T2, ph) * (np.exp(-t / (2.2 * ta)) * (1 - np.exp(-t / (.4 * ta)))) * F(.5) + ch
        p = .5 + .36 * ((-1) ** (m + i)) * r.uniform(.4, 1); x *= F(db(g) * (1 + .25 * np.clip((55 - m) / 30, -.6, 1)) / np.sqrt(sum(a ** 2) + .3)); o[:, 0] += x * F(np.sqrt(1 - p)); o[:, 1] += x * F(np.sqrt(p))
    return o * F(.15)


# ------------------------------------------------------------------------------------------------------------------ instruments that sing: strings, brass, voices
# One part is one line: every player keeps a running phase, slides from note to note, has his own vibrato, his own clock and his own chair.
FORM = dict(       # vowels: (Hz, dB, bandwidth) of five resonances for the four kinds of voices
    Ba=((600, 0, 60), (1040, -7, 70), (2250, -9, 110), (2450, -9, 120), (2750, -20, 130)), Bo=((400, 0, 40), (750, -11, 80), (2400, -21, 100), (2600, -20, 120), (2900, -40, 120)), Bu=((350, 0, 40), (600, -20, 80), (2400, -32, 100), (2675, -28, 120), (2950, -36, 120)),
    Ta=((650, 0, 80), (1080, -6, 90), (2650, -7, 120), (2900, -8, 130), (3250, -22, 140)), To=((400, 0, 70), (800, -10, 80), (2600, -12, 100), (2800, -12, 130), (3000, -26, 135)), Tu=((350, 0, 40), (600, -20, 60), (2700, -17, 100), (2900, -14, 120), (3300, -26, 120)),
    Aa=((800, 0, 80), (1150, -4, 90), (2800, -20, 120), (3500, -36, 130), (4950, -60, 140)), Ao=((450, 0, 70), (800, -9, 80), (2830, -16, 100), (3500, -28, 130), (4950, -55, 135)), Au=((325, 0, 50), (700, -12, 60), (2530, -30, 170), (3500, -40, 180), (4950, -64, 200)),
    Sa=((800, 0, 80), (1150, -6, 90), (2900, -32, 120), (3900, -20, 130), (4950, -50, 140)), So=((450, 0, 70), (800, -11, 80), (2830, -22, 100), (3800, -22, 130), (4950, -50, 135)), Su=((325, 0, 50), (700, -16, 60), (2700, -35, 170), (3800, -40, 180), (4950, -60, 200)))


def formant(v, wide=1.7, shift=1.):
    """magnitude of a mouth. A choir is many heads: the resonances are wider than one singer's"""
    def g(f):
        s = np.zeros(len(f))
        for c, d, b in FORM[v]: c = c * shift; b = b * wide; s = s + (10 ** (d / 20) / np.sqrt(1 + ((f - c) / b) ** 2 * (1 + np.abs(f - c) / (4 * b)))) ** 2
        return np.sqrt(s) * np.minimum(1, (np.maximum(f, 1) / 110) ** 1.2) + 1e-4
    return g


VLN = bumps(curve((60, -30), (180, -8), (260, 0), (1000, 0), (1500, -3), (2600, 2), (3600, -3), (5200, -13), (8000, -26), (14000, -44)), (275, 4, 5), (455, 4, 6), (545, 4, 7), (1050, 2, 4), (2500, 3, 2.5))
VLA = bumps(curve((50, -28), (120, -6), (190, 0), (800, 0), (1300, -4), (2100, 0), (3200, -7), (5000, -18), (8000, -32), (14000, -50)), (220, 5, 5), (370, 4, 6), (430, 4, 6), (900, 2, 4), (1900, 3, 2.5))
VCL = bumps(curve((35, -26), (60, -8), (95, 0), (500, 0), (1000, -5), (1900, -3), (2800, -11), (4500, -22), (8000, -38), (14000, -56)), (104, 4, 5), (178, 5, 6), (225, 4, 6), (430, 2, 4), (1500, 4, 2.))
DBS = bumps(curve((25, -20), (40, -5), (60, 0), (300, 0), (700, -7), (1500, -10), (2500, -20), (5000, -36), (14000, -60)), (62, 4, 4), (110, 4, 5), (200, 3, 5), (800, 3, 2.))
HRN = bumps(curve((40, -12), (90, 0), (450, 0), (900, -9), (1600, -20), (3000, -34), (6000, -50), (14000, -70)), (340, 4, 3))
TBN = bumps(curve((40, -10), (80, 0), (650, 0), (1300, -5), (2400, -12), (4000, -21), (7000, -34), (14000, -55)), (520, 4, 3), (1100, 2, 3))
TBA = bumps(curve((25, -10), (45, 0), (300, 0), (600, -8), (1200, -18), (2500, -32), (6000, -50), (14000, -70)), (230, 3, 3))
TRP = bumps(curve((60, -20), (180, -4), (400, 0), (1400, 0), (2600, -5), (4500, -13), (8000, -26), (14000, -44)), (1150, 5, 2.5), (2400, 2, 3))
FID = bumps(curve((60, -30), (180, -10), (260, 0), (1000, 0), (1500, -4), (2600, 4), (3600, 0), (5200, -9), (8000, -20), (14000, -38)), (278, 6, 8), (450, 7, 10), (540, 7, 11), (820, 3, 8), (1180, 3, 8), (2650, 5, 3))

# players, vibrato (Hz, cents), detune, attack, release, glide (s), noise, bright: 1 = saw, >1 darker; body = what the box or bell does to it
SING = dict(
    violins=dict(p=7, vib=(5.6, 17), det=5, a=.085, r=.16, gl=.050, noise=.020, slope=1.02, body=VLN, w=.42, spread=.016),
    violas=dict(p=5, vib=(5.3, 15), det=5, a=.090, r=.17, gl=.055, noise=.018, slope=1.05, body=VLA, w=.30, spread=.016),
    cellos=dict(p=5, vib=(5.1, 15), det=4, a=.095, r=.19, gl=.060, noise=.016, slope=1.05, body=VCL, w=.28, spread=.016),
    basses=dict(p=3, vib=(4.6, 8), det=4, a=.110, r=.20, gl=.060, noise=.012, slope=1.08, body=DBS, w=.18, spread=.014),
    fiddle=dict(p=1, vib=(5.7, 24), det=0, a=.050, r=.13, gl=.060, noise=.024, slope=1.0, body=FID, w=0, spread=0),
    viola1=dict(p=1, vib=(5.3, 26), det=0, a=.080, r=.20, gl=.085, noise=.022, slope=1.02, body=VLA, w=0, spread=0),
    cello1=dict(p=1, vib=(5.0, 24), det=0, a=.085, r=.22, gl=.090, noise=.020, slope=1.02, body=VCL, w=0, spread=0),
    horns=dict(p=4, vib=(4.8, 4), det=4, a=.060, r=.13, gl=.040, noise=.003, slope=.85, body=HRN, w=.25, spread=.010, brass=.55),
    horn1=dict(p=1, vib=(4.8, 9), det=0, a=.070, r=.18, gl=.050, noise=.004, slope=.85, body=HRN, w=0, spread=0, brass=.45),
    trombones=dict(p=4, vib=(4.5, 3), det=4, a=.045, r=.10, gl=.035, noise=.003, slope=.70, body=TBN, w=.25, spread=.010, brass=1.),
    tuba=dict(p=2, vib=(4.5, 2), det=3, a=.055, r=.12, gl=.030, noise=.003, slope=.85, body=TBA, w=.08, spread=.008, brass=.7),
    trumpets=dict(p=3, vib=(5.2, 7), det=4, a=.035, r=.09, gl=.030, noise=.003, slope=.62, body=TRP, w=.22, spread=.009, brass=1.),
    S=dict(p=7, vib=(5.7, 30), det=9, a=.12, r=.22, gl=.085, noise=.030, slope=.12, voice='S', w=.42, spread=.024), A=dict(p=6, vib=(5.5, 26), det=9, a=.12, r=.22, gl=.085, noise=.028, slope=.12, voice='A', w=.36, spread=.024),
    T=dict(p=6, vib=(5.3, 26), det=9, a=.11, r=.20, gl=.080, noise=.024, slope=.12, voice='T', w=.36, spread=.024), B=dict(p=7, vib=(5.0, 22), det=9, a=.11, r=.20, gl=.080, noise=.022, slope=.12, voice='B', w=.40, spread=.024))
LOUD = dict(violins=.30, violas=.32, cellos=.34, basses=.42, fiddle=.30, viola1=.32, cello1=.34, horns=.42, horn1=.40, trombones=.36, tuba=.46, trumpets=.30, S=.42, A=.40, T=.38, B=.40)
_tab = {}


def sawtab(slope, m, dark=0.):
    """bowed string / lips / vocal folds: harmonics falling with n^-slope, none above 16 kHz. dark lowers the upper ones (soft playing)"""
    k = (slope, int(round(m)), dark)
    if k not in _tab:
        f = hz(k[1]); n = np.arange(1, max(2, min(600, int(16000 / f))) + 1); a = n ** -float(slope)
        if dark: a = a / (1 + (n * f / (700 + 5 * f ** .5)) ** 2) ** (.5 * dark)
        _tab[k] = table(a / np.sqrt((a ** 2).sum()))
    return _tab[k]


class Part:
    """renders one line of notes [(second, length, midi, loudness, how)] with one of the SING instruments: returns start sample and stereo sound"""
    H = 64

    def __init__(s, inst, seed, vowel='a', vib=1., pan=0., attack=None, glide=None):
        s.i = SING[inst]; s.name = inst; s.seed = seed; s.vowel = vowel; s.vib = vib; s.pan = pan; s.a = attack or s.i['a']; s.gl = s.i['gl'] if glide is None else glide

    def phrases(s, notes):
        cur = []
        for q in sorted(notes):
            if cur and q[0] - (cur[-1][0] + cur[-1][1]) > .07: yield cur; cur = []
            cur.append(q)
        if cur: yield cur

    def render(s, notes, put):
        for i, ph in enumerate(s.phrases(notes)): s.phrase(ph, put, i)

    def phrase(s, N, put, idx):
        I, H = s.i, s.H; r = rng_of('part', s.name, s.seed, idx, len(N)); t0 = N[0][0] - .05; end = N[-1][0] + N[-1][1] + I['r'] * 5; nc = int((end - t0) * SR / H) + 2; tc = np.arange(nc) * H / SR + t0
        pit = np.full(nc, float(N[0][2])); amp = np.zeros(nc); vd = np.zeros(nc); on = [int((q[0] - t0) * SR / H) for q in N]
        for i, (t, d, m, v, how) in enumerate(N):
            a = on[i]; b = on[i + 1] if i + 1 < len(N) else nc; u = tc[a:] - t; leg = i > 0 and how not in ('!', '*')
            if i: g = max(.012, min(s.gl if how != '*' else .02, d * .4)); x = np.clip(u / g + .5 * leg, 0, 1); pit[a:] = N[i - 1][2] + (m - N[i - 1][2]) * x * x * (3 - 2 * x)
            sw = 1 + .10 * np.sin(np.pi * np.clip(u / max(d, .3), 0, 1)) if d > .5 else 1.
            at = s.a * (.45 if how == '!' else .35 if how == '*' else 1) * (1.15 - .4 * v); e = v * sw * (1 - np.exp(-np.maximum(u, 0) / (at * .45)) * (1 if i == 0 or not leg else .30))
            if how == '!': e = e * (1 + .45 * np.exp(-np.maximum(u, 0) / .10))
            stop = t + d * (.42 if how == '*' else .93 if how == '!' else 1.)
            if i + 1 == len(N) or how in ('*', '!') or N[i + 1][4] in ('*', '!'): e = e * np.where(tc[a:] > stop, np.exp(-np.maximum(0, tc[a:] - stop) / (I['r'] * (.35 if how == '*' else .45 if i + 1 < len(N) else 1.))), 1)
            prev = amp[a] if i else 0.; e = e + (prev - e[0]) * np.exp(-np.maximum(u, 0) / .018) if i else e; amp[a:] = e; vd[a:] = np.clip((u - .10) / .30, 0, 1) * min(1, d / .45)
        n = (nc - 1) * H; out = {}; bright = I.get('brass')
        for p in range(I['p']):
            q = rng_of('player', s.name, s.seed, p); w = rng_of('player', s.name, s.seed, p, idx); sh = int(round(q.normal(0, I['spread']) * SR / H)) if I['p'] > 1 else 0
            rate = I['vib'][0] * q.uniform(.92, 1.08); c = I['vib'][1] * s.vib * q.uniform(.75, 1.25) * vd * (1 + .25 * slow(w, nc, 1.)) * np.sin(TAU * np.cumsum(rate * (1 + .05 * slow(w, nc, 2.))) * H / SR + q.uniform(0, 6)) + q.normal(0, I['det']) + 2.5 * slow(w, nc, 3.)
            if bright: c = c - 35 * np.exp(-np.maximum(0, tc - N[0][0]) / .022)
            pc = np.roll(pit + c / 100, sh); ac = np.roll(amp, sh) * (1 + .07 * slow(w, nc, 4.))
            if sh > 0: ac[:sh] = 0; pc[:sh] = pit[0]
            if sh < 0: ac[sh:] = 0
            phs = np.cumsum(up(hz(pc)) / SR) + q.random(); av = up(ac).astype(F); x = np.zeros(n, F)
            for i, (t, d, m, v, how) in enumerate(N):
                a = max(0, (on[i] + sh) * H - (128 if i else 0)) if i else 0; b = min(n, (on[i + 1] + sh) * H + 128) if i + 1 < len(N) else n
                if b <= a: continue
                y = look(sawtab(I['slope'], m), phs[a:b])
                if bright: z = look(sawtab(I['slope'], m, 2.), phs[a:b]); g = np.clip((av[a:b] / .8) ** 1.6 * F(bright), 0, 1); y = z * (1 - g) + y * g
                if i: y[:256] *= np.linspace(0, 1, 256, dtype=F)[:len(y)]
                if i + 1 < len(N): y[-256:] *= np.linspace(1, 0, 256, dtype=F)[-len(y):]
                x[a:b] += y
            x *= av
            if I['noise']: x += w.standard_normal(n).astype(F) * av * F(I['noise'] * (1 if 'voice' in I else 2.2)) * (1 if I['p'] > 1 else 1 + up(np.abs(slow(w, nc, 30.))).astype(F))
            pos = np.clip(.5 + .5 * s.pan + (I['w'] * ((p + .5) / I['p'] - .5) * 2 * .5 if I['p'] > 1 else 0), .02, .98); gl, gr = F(np.sqrt(1 - pos)), F(np.sqrt(pos)); k = 0
            if k not in out: out[k] = np.zeros((n, 2), F)
            out[k][:, 0] += x * gl; out[k][:, 1] += x * gr
        put(int(t0 * SR), out[0] * F(LOUD[s.name] / np.sqrt(I['p'])))
