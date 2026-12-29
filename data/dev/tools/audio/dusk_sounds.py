#!/usr/bin/env python3
"""Sounds of the Duskmarch (2026-12-28). Voices are built from the CC0 recordings already in sound/monsters (see CREDITS.txt) and sound/giants: slowed, layered,
filtered, put in a room. The rest is synthesised here; bells, organ, choir and harpsichord come from FluidR3 GM (MIT).   Run: python3 dusk_sounds.py ../../../sound"""
import os, sys, struct, subprocess, tempfile, numpy as np
from scipy.signal import butter, sosfilt, resample_poly, fftconvolve
from fractions import Fraction
from pedalboard import Pedalboard, Reverb, PitchShift, Distortion, Chorus, LowpassFilter, HighpassFilter
import dusk_music as Z
SR = 44100; S = sys.argv[1] if len(sys.argv) > 1 else '../../../sound'; R = np.random.default_rng(66)
def N(d): return int(round(d * SR, 3))
def rd(n):
    b = open(f'{S}/{n}.wav', 'rb').read(); i = 12; f = None
    while i < len(b) - 8:
        k, l = b[i:i + 4], struct.unpack('<I', b[i + 4:i + 8])[0]
        if k == b'fmt ': f = struct.unpack('<HHIIHH', b[i + 8:i + 24])
        if k == b'data': d = b[i + 8:i + 8 + l]; break
        i += 8 + l + l % 2
    x = np.frombuffer(d[:len(d) // (f[5] // 8) * (f[5] // 8)], {8: 'u1', 16: '<i2'}[f[5]]).astype(float); x = (x - 128) / 128 if f[5] == 8 else x / 32768; x = x[:len(x) // f[1] * f[1]].reshape(-1, f[1]).mean(1); return resample_poly(x, SR, f[2]) if f[2] != SR else x
def wr(n, x, peak=.89, loop=False, rate=SR):
    x = np.asarray(x, float); x = x / (np.abs(x).max() + 1e-9) * peak
    if not loop:
        e = np.where(np.abs(x) > .004)[0]; x = x[max(0, e[0] - 60):e[-1] + 1200]; f = min(len(x) // 4, 1500); x[-f:] *= np.linspace(1, 0, f); x[:40] *= np.linspace(0, 1, 40)
    if rate != SR: x = resample_poly(x, rate, SR)
    d = (np.clip(x, -1, 1) * 32767).astype('<i2').tobytes(); ck = b'fmt ' + struct.pack('<IHHIIHH', 16, 1, 1, rate, rate * 2, 2, 16)
    if loop: ck += b'cue ' + struct.pack('<IIII4sIII', 28, 1, 1, 0, b'data', 0, 0, 0)
    ck += b'data' + struct.pack('<I', len(d)) + d; os.makedirs(os.path.dirname(f'{S}/{n}.wav'), exist_ok=True); open(f'{S}/{n}.wav', 'wb').write(b'RIFF' + struct.pack('<I', 4 + len(ck)) + b'WAVE' + ck)
def slow(x, k): f = Fraction(1 / k).limit_denominator(60); return resample_poly(x, f.numerator, f.denominator)     # k .7 = lower and longer
def filt(x, lo=0, hi=0, o=2):
    if lo: x = sosfilt(butter(o, lo, 'high', fs=SR, output='sos'), x)
    if hi: x = sosfilt(butter(o, hi, 'low', fs=SR, output='sos'), x)
    return x
def mix(*L):                                                       # (x, gain, at)
    n = max(N(a) + len(x) for x, g, a in L); o = np.zeros(n)
    for x, g, a in L: i = N(a); o[i:i + len(x)] += np.asarray(x) / (np.abs(x).max() + 1e-9) * g
    return o
def fx(x, *P, tail=0.): return Pedalboard(list(P))(np.pad(x, (0, N(tail))).astype('f4')[None], SR)[0].astype(float)
def room(x, size=.8, wet=.35, tail=1.2, damp=.5): return fx(x, Reverb(size, damp, wet, .8, .5), tail=tail)
def env(n, a, d, p=2.): t = np.arange(n) / SR; return np.clip(t / max(a, 1e-4), 0, 1) * np.clip(1 - (t - a) / d, 0, 1) ** p * (t < a + d)
def N(d): return int(round(d * SR, 3))
def T(d): return np.arange(N(d)) / SR
def noise(d): return R.standard_normal(N(d))
def swoosh(d, f0, f1, q=.5, p=1.):                                  # noise through a moving band
    x = noise(d); n = len(x); o = np.zeros(n); B = 512; w = np.hanning(B * 2)
    for i in range(0, n - 2 * B, B): f = f0 * (f1 / f0) ** (i / n); X = np.fft.rfft(x[i:i + 2 * B] * w); k = np.fft.rfftfreq(2 * B, 1 / SR); o[i:i + 2 * B] += np.fft.irfft(X * np.exp(-(np.log2(np.maximum(k, 1) / f) / q) ** 2)) * w
    return o * np.sin(np.pi * np.clip(np.linspace(0, 1, n), 0, 1) ** .7) ** p
def tone(d, f, v=0., vr=5., h=(1,)):                                # f: number or (t in 0..1) -> Hz
    u = np.linspace(0, 1, N(d)); F = (f(u) if callable(f) else f + 0 * u) * (1 + v * np.sin(2 * np.pi * vr * T(d)[:len(u)])); ph = 2 * np.pi * np.cumsum(F) / SR; return sum(a * np.sin(ph * (i + 1)) for i, a in enumerate(h))
def midi(bpm, f, room_=.9, wet=.4):                                  # f(song): returns mono
    s = Z.Song(bpm, 5); f(s); o = tempfile.mktemp('.ogg'); so = Z.print if hasattr(Z, 'print') else None
    import io, contextlib
    with contextlib.redirect_stdout(io.StringIO()): s.render(o, room=room_, wet=wet, fade=1.2)
    x = np.frombuffer(subprocess.run(['ffmpeg', '-v', 'error', '-i', o, '-f', 'f32le', '-ac', '1', '-ar', str(SR), '-'], capture_output=True).stdout, 'f4').astype(float); os.remove(o); return x
def loop(x, f=3.): n = N(f); y = x[:-n].copy(); w = np.linspace(0, 1, n); y[:n] = y[:n] * np.sqrt(w) + x[-n:] * np.sqrt(1 - w); return y
def slowrand(d, rate, lo=0, hi=1): k = max(4, int(d * rate)); p = R.uniform(lo, hi, k); p[-1] = p[0]; return np.interp(np.linspace(0, k - 1, N(d)), np.arange(k), p)
# ---------------------------------------------------------------- voices: ten files a set, like the others
EV = [e + str(i) for e in ('sight', 'idle', 'attack', 'pain', 'death') for i in (1, 2)]
M = lambda s, e: rd(f'monsters/{s}_{e}'); G = lambda n: rd('giants/' + n)
def hiss(x): return filt(noise(len(x) / SR), 2600, 9000) * np.abs(filt(np.abs(x), 0, 12)) 
def wail(d, f0, f1, a=.6):                                          # not quite a woman, not quite the wind
    f = lambda u: f0 * (f1 / f0) ** (np.sin(u * np.pi) ** 1.4); x = tone(d, f, .022, 5.6, (1, .55, .30, .22, .10, .06)) + .7 * tone(d, lambda u: f(u) * 1.012, .03, 4.3, (1, .4, .2)) + .35 * tone(d, lambda u: f(u) * 1.498, .02, 6.1); return (x * .4 + swoosh(d, f0 * 2, f1 * 2.4, .3) * a * 2.2) * env(N(d), d * .32, d * .68, 1.3)
def voices():
    W = {}
    def put(s, f):
        for e in EV: wr(f'monsters/{s}_{e}', f(e), .80 if 'idle' in e else .9)
        print(s, end=' ', flush=True)
    put('thrall', lambda e: room(mix((slow(M('zombie', e), .90), 1, 0), (hiss(slow(M('zombie', e), .90)), .30, .02)), .4, .14, .4))
    put('ghoul', lambda e: room(mix((slow(M('mire_goblin', e), .70), 1, 0), (slow(M('zombie', e), 1.2), .5, .05), (filt(slow(M('spider', e), .8), 900), .22, 0)), .35, .12, .3))
    put('wraith', lambda e: room(wail(*{'s': (1.7, 420, 760), 'i': (1.9, 300, 380), 'a': (.75, 560, 900), 'p': (.6, 820, 640), 'd': (2.4, 760, 230)}[e[0]] if e[-1] == '1' else {'s': (1.9, 380, 830), 'i': (2.2, 260, 350), 'a': (.65, 620, 860), 'p': (.55, 760, 560), 'd': (2.7, 860, 200)}[e[0]]), .93, .5, 1.4))
    def bat(e):
        n = dict(s=9, i=5, a=6, p=3, d=8)[e[0]]; L = []; t = 0
        for k in range(n): d = R.uniform(.035, .075); f = R.uniform(4200, 6800) * (1 - .06 * k * (e[0] == 'd')); x = tone(d, lambda u: f * (1.35 - .6 * u + .25 * np.sin(u * 9)), 0, 5, (1, .3)) * env(N(d), .004, d - .005, 1.4); L.append((x, R.uniform(.5, 1), t)); t += R.uniform(.05, .11)
        for k in range(4 if e[0] in 'sid' else 2): L.append((filt(noise(.09), 120, 900) * env(N(.09), .02, .07), .8, .10 * k))
        return room(mix(*L), .3, .12, .2)
    put('duskbat', bat)
    howl = lambda d, f: filt(tone(d, lambda u: f * (.62 + .38 * np.clip(u * 5, 0, 1) - .30 * np.clip(u * 2.6 - 1.6, 0, 1)), .012, 6, (1, .62, .40, .16, .10, .05)) * env(N(d), d * .16, d * .84, 1.2) + noise(d) * .05 * env(N(d), d * .2, d * .8), 180, 2600)
    W['howl'] = howl
    put('werewolf', lambda e: room(mix((slow(M('wolf', e), .62), 1, 0), (slow(M('warden', e), .92), .6, .02), *([(howl(2.4, 330 if e[-1] == '1' else 292), .75, .25)] if e[0] == 's' else [])), .55, .2, .8))
    put('boneknight', lambda e: room(mix((slow(M('skeleton', e), .78), 1, 0), (slow(rd('parry'), .7), .28, .04), *([(slow(M('zombie', e), .62), .35, 0)] if e[0] in 'sad' else [])), .5, .2, .6))
    clank = lambda k, v: mix((slow(rd('parry'), .52 * k), 1, 0), (slow(rd('gate_stop'), 1.25 * k), .8, .03), (slow(rd('hitw_tink'), .6), .4, .10 * v))
    put('livingarmor', lambda e: room(mix((clank(1. + .1 * (e[-1] == '2'), 1), 1, 0), (clank(.86, 2), .6, .16 if e[0] != 'd' else .3), *([(clank(.75, 1), .7, .52), (clank(1.1, 1), .5, .74), (clank(.95, 1), .35, .95)] if e[0] == 'd' else []), *([(filt(slow(M('warden', e), .8), 0, 700), .55, .05)] if e[0] in 'sa' else [])), .7, .32, 1.))
    grind = lambda d: filt(noise(d) * slowrand(d, 38, .1, 1) ** 2, 160, 2400) * env(N(d), d * .2, d * .8, 1)
    put('gargoyle', lambda e: room(mix((slow(M('warden', e), 1.12), 1, 0), (grind(.9 if e[0] != 'p' else .4), .55, 0), (slow(rd('hitore'), .6), .5, .02)), .5, .2, .6))
    man = lambda s, e, k: mix((slow(M(s, e), k), 1, 0), (hiss(slow(M(s, e), k)), .42, .02), (slow(M('wolf', e), .9), .22, .03))
    put('vampire', lambda e: room(man('marauder', e, .86), .62, .26, .9))
    def lady(k, e): x = fx(M('raider', e), PitchShift(4.2 + k)); return mix((filt(x, 260), 1, 0), (hiss(x), .55, .01), (wail(max(.5, len(x) / SR), 520 * (1 + .06 * k), 700 * (1 + .06 * k)), .30, 0))
    put('vampiress', lambda e: room(lady(1, e), .68, .30, .9))
    for i, k in ((1, -.6), (2, 1.8), (3, .4)): put(f'bride{i}', lambda e: room(lady(k, e), .85, .42, 1.4))
    put('ulfgrim', lambda e: room(mix((slow(M('wolf', e), .50), 1, 0), (slow(M('warden', e), .72), .8, .02), *([(howl(3.0, 235), .8, .3)] if e[0] == 's' else [])), .7, .28, 1.2))
    put('vesna', lambda e: room(fx(mix((lady(-2.5, e), 1, 0), (slow(M('drowned_zombie', e), 1.1), .5, 0)), Chorus(1.4, .35, 9, 0, .5)), .9, .45, 1.6))
    put('karel', lambda e: room(mix((slow(M('skeleton_captain', e), .80), 1, 0), (slow(M('marauder', e), .66), .7, .02), (slow(rd('parry'), .5), .3, .05)), .75, .32, 1.2))
    put('gatekeeper', lambda e: room(mix((slow(M('goblin_chief' if os.path.exists(f'{S}/monsters/goblin_chief_{e}.wav') else 'highland_goblin', e), .55), 1, 0), (slow(M('warden', e), .8), .7, 0)), .6, .22, .8))
    put('archivist', lambda e: room(mix((man('bandit_leader', e, .80), 1, 0), (filt(noise(.5) * slowrand(.5, 60) ** 3, 2500, 9000), .3, .1)), .9, .42, 1.6))
    put('unfinished', lambda e: room(mix((slow(M('zombie', e), .58), 1, 0), (slow(M('warden', e), .82), .7, .03), (slow(M('marauder', e), 1.2), .3, .08)), .7, .3, 1.))
    put('reaper', lambda e: room(mix((wail(1.3 if e[0] in 'sd' else .7, 170, 240, 1.2), 1, 0), (slow(M('skeleton_captain', e), .7), .7, 0), *([(BELL, .8, 0)] if e[0] in 'sd' else [])), .95, .45, 2.))
# ---------------------------------------------------------------- the place, the bite, the Count
def rest():
    D = 'dusk/'; H = lambda d, f: filt(tone(d, lambda u: f * (.60 + .40 * np.clip(u * 5, 0, 1) - .26 * np.clip(u * 2.4 - 1.4, 0, 1)), .010, 5.5, (1, .55, .30, .12, .06)) * env(N(d), d * .16, d * .84, 1.1), 200, 2200)
    for i, (d, f, g) in enumerate(((3.4, 410, 330), (4.0, 350, 440), (2.9, 460, 390))): wr(D + f'wolf_howl{i+1}', room(mix((H(d, f), 1, 0), (H(d * .8, g), .4, d * .55)), .97, .6, 2.5), .8)
    n = 27.; wind = lambda lo, hi, r: filt(noise(n), lo, hi) * slowrand(n, r, .25, 1)
    cr = np.zeros(N(n))
    for k in range(150): f = R.uniform(3600, 4700); i = int(R.uniform(0, n - .2) * SR); x = tone(.12, f) * (np.sin(2 * np.pi * 32 * T(.12)) > 0) * env(N(.12), .02, .10); cr[i:i + len(x)] += x * R.uniform(.01, .05)
    owl = lambda f: mix(*[(filt(tone(d, lambda u: f * (1 - .05 * u), 0, 5, (1, .12)) * env(N(d), .05, d - .05, 1.2), 0, 1200), g, t) for d, g, t in ((.35, .8, 0), (.16, .5, .55), (.55, 1, .80))])
    b = wind(90, 420, .35) * .9 + wind(500, 1500, .5) * .18 + cr; a = np.zeros(N(n))
    for t, f, g in ((5.5, 390, .10), (13., 355, .06), (20.2, 390, .08)): x = room(owl(f), .95, .6, 1.5) * g; i = N(t); a[i:i + len(x)] += x[:len(a) - i]
    wr(D + 'forest_night', loop(b / np.abs(b).max() * .5 + a), .55, True, 22050)
    g = wind(60, 300, .5) + .5 * wind(300, 1100, .9) + .16 * wind(1100, 3200, 1.4); w = sum(tone(n, lambda u, f=f: f * (1 + .10 * np.interp(u, np.linspace(0, 1, 40), np.r_[(q := R.uniform(-1, 1, 39)), q[0]]))) * slowrand(n, .5, 0, 1) ** 3 for f in (410, 545, 690)); wr(D + 'wind_cliff', loop(g / np.abs(g).max() + w * .055), .7, True, 22050)
    g = wind(70, 260, .4) + .35 * wind(400, 1300, .7); L = [(g, .55, 0)] + [(room(filt(noise(.05), 900, 5000) * env(N(.05), .001, .049, 3), .95, .7, 1.2), .16, t) for t in R.uniform(1, n - 4, 7)] + [(room(filt(tone(.8, lambda u: 92 + 50 * u + 6 * np.sin(u * 60), 0, 5, (1, .7, .5, .4)) * env(N(.8), .3, .5), 200, 1500), .9, .6, 1.), .10, t) for t in (6.4, 17.5)]; wr(D + 'wind_ruin', loop(mix(*L)[:N(n)]), .6, True, 22050)
    fl = lambda f: filt(noise(.075), 200, f) * env(N(.075), .02, .055, 1.5)
    L = [(fl(R.uniform(900, 2200)), R.uniform(.2, 1) * np.sin(np.pi * (t / 2.6)) ** 1.2 + .02, t) for t in np.sort(R.uniform(0, 2.55, 120))] + [(tone(.05, lambda u, f=f: f * (1.3 - .5 * u)) * env(N(.05), .005, .045), .18, t) for f, t in zip(R.uniform(4300, 7000, 26), R.uniform(.2, 2.4, 26))]; wr(D + 'bats_flock', room(mix(*L), .5, .2, .5), .8); flock = mix(*L)
    for i in range(3): d = R.uniform(.7, 1.3); f = R.uniform(70, 120); k = R.uniform(30, 60); wr(D + f'bridge_creak{i+1}', room(filt((tone(d, lambda u: f * (1 + .5 * u + .1 * np.sin(u * 23))) > .86 - .1 * i).astype(float) * slowrand(d, k, .2, 1) * env(N(d), d * .3, d * .7), 180, 2600), .6, .25, .6), .75)
    wr(D + 'cradle', room(filt((tone(.7, lambda u: 150 + 70 * np.sin(u * np.pi)) > .9).astype(float) * env(N(.7), .2, .5), 300, 3000), .4, .2, .4), .6)
    wr(D + 'bells_far', filt(midi(50, lambda s: [s.n(Z.BELL, t, 5, q, v, hum=.05) for t, q, v in ((0, 50, 90), (3, 50, 80), (6, 50, 88), (9, 50, 70), (12.2, 49, 60))], .97, .8), 0, 1700), .8)
    wr(D + 'organ_ghost', filt(midi(56, lambda s: (s.line(Z.ORGAN, 0, Z.THEME.split('| Bb3')[0].rstrip('| '), 80, 64, 0, 1.02), [s.pad(Z.ORGAN, 4 * i, 4, c, 38, 50) for i, c in enumerate(Z.HARM[:4])]), .98, .9), 120, 1500), .8)
    wr(D + 'harpsichord', midi(104, lambda s: (s.line(Z.HARPSI, 0, 'D5:1 A4:.5 D5:.5 F5:.5 E5:.5 | D5:1 C#5:.5 D5:.5 E5:1 | F5:1 D5:.5 F5:.5 A5:.5 G5:.5 | E5:1', 84), [s.arp(Z.HARPSI, 3 * i, 3, c, 50, (0, 1, 2, 3, 2, 1), .5, 60) for i, c in enumerate(('Dm', 'A7', 'Dm'))]), .85, .4), .75)
    st = filt(noise(1.7) * slowrand(1.7, 45, .1, 1) ** 2, 50, 900) * env(N(1.7), .15, 1.55, .7); wr(D + 'secret_open', room(mix((st, 1, 0), (swoosh(2.2, 500, 900, .8), .30, .7), (slow(rd('gate_stop'), .6), .6, 1.55)), .85, .35, 1.3))
    wr(D + 'page', filt(noise(.34) * (slowrand(.34, 90) ** 2) * env(N(.34), .05, .29, 1.2), 1500, 9000), .5)
    # the bite and what comes of it
    heart = lambda f=52: mix((tone(.22, lambda u: f * (1.5 - .6 * u)) * env(N(.22), .008, .21, 2), 1, 0), (tone(.26, lambda u: f * (1.25 - .5 * u)) * env(N(.26), .008, .25, 2), .75, .26))
    wet = lambda d: filt(noise(d) * slowrand(d, 70) ** 4, 300, 3400) * env(N(d), .02, d - .02)
    wr('vamp_bite', room(mix((wet(.10), .8, 0), (filt(noise(.03), 1500, 7000) * env(N(.03), .001, .029), .8, .02), (wet(.75), .6, .14), (swoosh(.9, 700, 1900, .5), .22, .2), (heart(), .5, .35)), .4, .16, .4)); siz = filt(noise(1.3) * (.35 + slowrand(1.3, 90) ** 3), 1800, 11000) * env(N(1.3), .06, 1.24, 1.2); wr('vamp_burn', siz, .7)
    wr('vamp_heart', heart(), .85); wr('vamp_mist', room(mix((swoosh(1.5, 260, 1500, .7), 1, 0), (swoosh(1.2, 900, 300, .6), .5, .35)), .8, .4, 1.), .75)
    ch = lambda c, d, v=80, lo=57: midi(60, lambda s: (s.pad(Z.CHOIR, 0, d, c, lo, v), s.pad(Z.STR, 0, d, c, lo - 12, v - 20)), .95, .55)
    wr('vamp_turn', mix((heart(), .9, 0), (heart(48), 1, .8), (ch('G#d7', 3.4), .8, .9), (swoosh(3., 160, 1800, .7, .6), .5, .3), (slow(M('wolf', 'sight1'), .55), .45, 1.8)), .9)
    wr('vamp_cure', midi(72, lambda s: (s.pad(Z.CHOIR, 0, 4, 'DM', 57, 64), s.arp(Z.HARP, 0, 2, 'DM', 62, (0, 1, 2, 3, 4, 5, 6, 7), .25, 80), s.n(Z.CELESTA, 2, 2, 86, 80), s.n(Z.BELL, 2, 3, 74, 50)), .9, .4), .8)
    # the Count
    laugh = mix(*[(filt(tone(.17, lambda u, f=f: f * (1.12 - .28 * u), .01, 7, (1, .8, .6, .5, .32, .2, .16, .1)) * env(N(.17), .025, .145, 1.1) + noise(.17) * .10 * env(N(.17), .01, .06), 90, 2400), g, t) for f, g, t in ((118, .7, 0), (124, .9, .24), (120, 1, .46), (114, .95, .68), (107, .85, .91), (99, .75, 1.16), (90, .6, 1.45))]); sh = sosfilt(butter(2, (420, 900), 'band', fs=SR, output='sos'), laugh) * 1.6 + sosfilt(butter(2, (1000, 1500), 'band', fs=SR, output='sos'), laugh) + laugh * .5
    wr(D + 'drac_laugh', room(sh, .97, .5, 2.4)); v = lambda e, k=.72: man_(e, k)
    def man_(e, k): x = slow(M('marauder', e), k); return mix((x, 1, 0), (hiss(x), .5, .02), (slow(M('warden', e), 1.), .3, .02))
    wr(D + 'drac_claw', room(mix((swoosh(.34, 700, 3200, .5), 1, 0), (swoosh(.26, 1200, 4200, .4), .7, .09), (man_('attack1', .9), .5, 0)), .6, .25, .6)); wr(D + 'drac_mist', room(mix((swoosh(1.3, 200, 1900, .6), 1, 0), (ch('Dm', .8, 60), .35, .1)), .9, .45, 1.2)); fire = lambda d: filt(noise(d) * (.4 + slowrand(d, 26) ** 2), 60, 1700) * env(N(d), d * .14, d * .86, 1.1)
    wr(D + 'drac_fire', room(mix((fire(1.7), 1, 0), (swoosh(.8, 300, 2400, .8), .6, 0), (slow(rd('gate_stop'), .5), .5, .02)), .7, .3, 1.)); wr(D + 'drac_bats', room(mix((flock, 1, 0), (swoosh(2.2, 400, 1500, .7), .35, 0)), .75, .3, 1.)); wr(D + 'drac_mark', room(mix((heart(60), .9, 0), (tone(1.1, 880, .01, 6, (1, 0, .4)) * env(N(1.1), .01, 1.09, 3), .35, .02), (ch('G#d7', .8, 70), .6, 0)), .9, .4, 1.))
    wr(D + 'drac_bite', room(mix((wet(.12), 1, 0), (slow(M('wolf', 'attack1'), .8), .8, 0), (wet(.9), .6, .18), (heart(), .6, .3)), .6, .25, .7)); wr(D + 'drac_drain', room(mix((swoosh(2.2, 1700, 260, .4), 1, 0), (tone(2.2, lambda u: 210 - 90 * u, .04, 7, (1, .5, .3)) * env(N(2.2), .3, 1.9, 1), .5, 0), (heart(), .7, .2), (heart(), .7, 1.0), (heart(), .7, 1.7)), .8, .35, 1.)); wr(D + 'drac_hurt', room(man_('pain1', .8), .7, .3, .9))
    beast = lambda n, k, w=.6: mix((slow(G(n), k), 1, 0), (slow(M('warden', 'sight1'), .7), w, .04), (slow(M('wolf', 'sight1'), .48), w * .8, .02))
    wr(D + 'beast_roar', room(beast('dragon_roar', .78, .7), .85, .3, 1.6)); wr(D + 'drac_transform', room(mix((swoosh(2.3, 120, 2400, .9, .5), .7, 0), (heart(), .8, 0), (heart(), .9, .7), (heart(), 1, 1.3), (wet(1.2), .4, .9), (beast('dragon_roar', .8), 1, 1.9), (ch('G#d7', 2.5, 90), .6, 1.2)), .9, .35, 1.8)); boom = lambda f=44, d=1.4: tone(d, lambda u: f * (1.9 - 1.1 * u ** .4)) * env(N(d), .004, d - .004, 2.4) + filt(noise(d), 30, 600) * env(N(d), .002, d * .5, 3) * .8
    wr(D + 'beast_slam', room(mix((boom(), 1, 0), (slow(G('slam'), .9), .8, 0), (st[:N(.9)], .35, .05)), .8, .3, 1.2)); wr(D + 'beast_sweep', room(mix((swoosh(.75, 140, 1300, .7), 1, 0), (slow(G('dragon_attack1'), .9), .6, .05)), .6, .25, .7)); wr(D + 'beast_wing', room(mix((slow(G('wing1'), .85), 1, 0), (slow(G('wing2'), .85), .8, .42), (swoosh(1.2, 160, 700, .8), .6, .1)), .6, .25, .8)); wr(D + 'beast_breath', room(mix((fire(3.), 1, 0), (slow(G('breath'), .8), .9, 0), (swoosh(3., 260, 900, .9), .5, 0)), .75, .25, 1.2)); wr(D + 'beast_hurt', room(beast('dragon_pain', .8, .4), .7, .28, 1.)); wr(D + 'beast_death', room(mix((beast('dragon_death', .72, .6), 1, 0), (boom(38, 2.), .8, 1.6)), .92, .4, 2.2))
    wr(D + 'drac_eclipse', room(mix((ch('G#d7', 4.5, 100), 1, 0), (boom(34, 3.), .9, 0), (swoosh(4.4, 70, 900, 1., .5), .6, 0), (BELL, .8, 0), (BELL, .7, 2.1)), .95, .35, 2.)); wr(D + 'drac_warn', midi(120, lambda s: (s.pad(Z.TROMB, 0, 1.6, 'G#d7', 38, 110), s.pad(Z.STR, 0, 1.6, 'G#d7', 62, 110), s.n(Z.TIMP, 0, 1, 38, 120)), .8, .3)); wr(D + 'phase_sting', midi(96, lambda s: (s.pad(Z.ORGAN, 0, 3, 'Dm', 38, 120, 64, 6), s.pad(Z.CHOIR, .02, 3, 'Dm', 57, 110), s.pad(Z.BRASS, 0, 3, 'Dm', 50, 110), s.n(Z.TIMP, 0, 1, 38, 125), s.n(Z.BELL, 0, 4, 50, 110)), .9, .4))
    wr(D + 'drac_death', room(mix((man_('death1', .62), 1, 0), (ch('Dm', 3.5, 90), .7, .5), (swoosh(4.2, 1500, 130, .8), .6, .8), (boom(36, 2.4), .8, 2.6)), .96, .45, 2.4)); wr(D + 'blood_pool', room(mix(*[(tone(.13, lambda u, f=f: f * (.7 + .9 * u)) * env(N(.13), .01, .12), R.uniform(.4, 1), t) for f, t in zip(R.uniform(90, 260, 14), np.sort(R.uniform(0, 1.3, 14)))], (wet(1.4), .5, 0)), .5, .22, .6), .8)
    wr(D + 'shield_dome', midi(80, lambda s: (s.pad(Z.CHOIR, 0, 3, 'DM', 57, 100), s.pad(Z.STR, 0, 3, 'DM', 50, 90), s.arp(Z.HARP, 0, 1, 'DM', 62, tuple(range(8)), .125, 90), s.n(Z.BELL, .5, 3, 74, 80)), .92, .45)); wr(D + 'holy_burst', room(mix((boom(60, .9), .8, 0), (ch('DM', 1.6, 110, 62), 1, .02), (filt(noise(1.2), 3000, 12000) * env(N(1.2), .01, 1.19, 2.5), .35, 0)), .9, .35, 1.2))
    ring = sum(a * tone(2.2, f) * env(N(2.2), .001, d, 2.2) for f, a, d in ((523, 1, 2.1), (1187, .7, 1.6), (1961, .5, 1.1), (2940, .35, .8), (4310, .2, .5))); wr(D + 'hammer_ring', room(mix((ring, 1, 0), (filt(noise(.03), 800) * env(N(.03), .001, .029), .8, 0), (boom(70, .4), .6, 0)), .8, .3, 1.)); wr(D + 'heartbeat', heart(), .9); wr(D + 'bell_toll', BELL)
    wr(D + 'wipe', midi(52, lambda s: (s.line(Z.ORGAN, 0, 'F4:1 E4:1 C#4:1 D4:3', 90), s.pad(Z.ORGAN, 3, 3, 'Dm', 38, 80), s.pad(Z.CHOIR, 3, 3, 'Dm', 52, 70), s.n(Z.BELL, 3, 4, 50, 90)), .95, .5)); wr(D + 'kill_dracula', midi(84, lambda s: (s.line(Z.HORN, 0, 'D4:1 F#4:.5 A4:.5 D5:3', 100), s.line(Z.BRASS, 0, 'A3:1 D4:.5 F#4:.5 A4:3', 90), s.pad(Z.CHOIR, 2, 4, 'DM', 57, 110), s.pad(Z.ORGAN, 2, 4, 'DM', 38, 90, 64, 6), s.n(Z.TIMP, 2, 1, 38, 120), s.n(Z.BELL, 2, 4, 62, 100), s.arp(Z.HARP, 2, 2, 'DM', 62, tuple(range(8)), .25, 80)), .9, .4))
if __name__ == '__main__':
    BELL = midi(60, lambda s: (s.n(Z.BELL, 0, 5, 38, 120), s.n(Z.BELL, 0, 5, 50, 90)), .95, .45); voices(); rest(); print('done')
