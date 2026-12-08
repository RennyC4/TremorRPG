#!/usr/bin/env python3
# Synthesizes the bird sounds for TremorRPG (mono, 16-bit, 22050 Hz like the other ambience samples).
import sys, os, wave
import numpy as np
from scipy import signal

SR = 22050
OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(7)


def t_of(dur):
    return np.arange(int(dur * SR)) / SR


def env_adsr(n, a, r, shape=1.0):
    e = np.ones(n)
    na = max(1, int(a * SR)); nr = max(1, int(r * SR))
    na = min(na, n); nr = min(nr, n - na) if n - na > 0 else 1
    e[:na] = np.linspace(0, 1, na) ** shape
    e[n - nr:] *= np.linspace(1, 0, nr) ** shape
    return e


def osc(freq_curve, harm=(1.0,), phase0=0.0):
    ph = 2 * np.pi * np.cumsum(freq_curve) / SR + phase0
    y = np.zeros_like(ph)
    for k, a in enumerate(harm, start=1):
        y += a * np.sin(k * ph)
    return y


def bandpass(x, lo, hi, order=2):
    sos = signal.butter(order, [lo / (SR / 2), min(hi / (SR / 2), 0.99)], btype="band", output="sos")
    return signal.sosfilt(sos, x)


def lowpass(x, f, order=2):
    sos = signal.butter(order, f / (SR / 2), output="sos")
    return signal.sosfilt(sos, x)


def highpass(x, f, order=2):
    sos = signal.butter(order, f / (SR / 2), btype="high", output="sos")
    return signal.sosfilt(sos, x)


def place(buf, x, at):
    i = int(at * SR)
    end = min(len(buf), i + len(x))
    buf[i:end] += x[: end - i]


def outdoor(x, amount=0.12, decay=0.6):
    # a faint open-air tail: sparse early reflections + a short noise reverb
    n = int(decay * SR)
    ir = rng.standard_normal(n) * np.exp(-np.arange(n) / (SR * decay / 5))
    ir = lowpass(ir, 3500)
    ir /= np.sqrt(np.sum(ir ** 2))
    wet = np.zeros(len(x) + n)
    c = signal.fftconvolve(x, ir)
    wet[: min(len(c), len(wet))] = c[: len(wet)]
    dry = np.concatenate([x, np.zeros(n)])
    for d, g in ((0.043, 0.25), (0.071, 0.15)):
        place(dry, x * g, d)
    y = dry + amount * wet
    # trim trailing silence
    thr = 1e-4 * np.max(np.abs(y))
    nz = np.nonzero(np.abs(y) > thr)[0]
    return y[: nz[-1] + 1] if len(nz) else y


def save(name, x, peak=0.85):
    x = highpass(x, 120)
    nz = np.nonzero(np.abs(x) > 0.01 * np.max(np.abs(x)))[0]
    x = x[max(0, nz[0] - int(0.01 * SR)):]
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    fade = int(0.01 * SR)
    x[:fade] *= np.linspace(0, 1, fade)
    x[-fade:] *= np.linspace(1, 0, fade)
    pcm = (np.clip(x, -1, 1) * 32767).astype("<i2")
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print(name, f"{len(x)/SR:.2f}s")


# ---------------------------------------------------------------- small birds
def syllable(f0, f1, dur, curve="lin", vib=0.0, vibf=0.0, harm=(1, 0.12, 0.04), amp=1.0):
    t = t_of(dur)
    u = t / dur
    if curve == "lin":
        f = f0 + (f1 - f0) * u
    elif curve == "exp":
        f = f0 * (f1 / f0) ** u
    elif curve == "arch":  # up then down
        f = f0 + (f1 - f0) * np.sin(np.pi * u)
    else:
        f = f0 + (f1 - f0) * u ** 2
    if vib:
        f = f * (1 + vib * np.sin(2 * np.pi * vibf * t))
    f = f * (1 + 0.004 * rng.standard_normal(len(t)).cumsum() / np.sqrt(len(t)))
    e = np.sin(np.pi * np.clip(u, 0, 1)) ** 0.7
    return amp * e * osc(f, harm)


def chirp_song(pattern, gap=0.07):
    buf = np.zeros(int(3 * SR))
    at = 0.03
    for s in pattern:
        x = syllable(*s)
        place(buf, x, at)
        at += len(x) / SR + gap * (0.7 + 0.6 * rng.random())
    return outdoor(buf[: int((at + 0.05) * SR)], 0.10, 0.5)


def sparrow():
    pat = []
    for _ in range(rng.integers(3, 6)):
        a = rng.uniform(3200, 4200)
        pat.append((a, a * rng.uniform(0.7, 0.85), rng.uniform(0.05, 0.08), "lin", 0, 0, (1, 0.25, 0.08)))
    return chirp_song(pat, 0.06)


def finch_trill():
    pat = []
    base = rng.uniform(3800, 4600)
    for k in range(rng.integers(7, 11)):
        b = base * (1 - 0.015 * k)
        pat.append((b * 1.25, b * 0.8, 0.035, "exp", 0, 0, (1, 0.1), 0.6 + 0.4 * k / 10))
    pat.append((base * 0.9, base * 1.35, 0.12, "arch", 0, 0, (1, 0.1)))
    return chirp_song(pat, 0.025)


def tit_call():
    # "tee-cher tee-cher"
    pat = []
    for _ in range(rng.integers(2, 4)):
        pat.append((5200, 5000, 0.09, "lin", 0, 0, (1, 0.05)))
        pat.append((3600, 3300, 0.10, "lin", 0, 0, (1, 0.15)))
    return chirp_song(pat, 0.05)


def twitter():
    # quick flock contact calls from several birds, overlapping
    buf = np.zeros(int(2.2 * SR))
    for _ in range(rng.integers(6, 10)):
        f = rng.uniform(3000, 5500)
        x = syllable(f, f * rng.uniform(0.6, 1.4), rng.uniform(0.03, 0.07), rng.choice(["lin", "exp", "arch"]),
                     0, 0, (1, 0.2, 0.05), rng.uniform(0.4, 1.0))
        place(buf, x, rng.uniform(0.02, 1.6))
    return outdoor(buf, 0.12, 0.5)


def alarm():
    # sharp "tsit tsit" alarm calls when flushed
    pat = []
    for _ in range(rng.integers(3, 6)):
        f = rng.uniform(5000, 6200)
        pat.append((f * 1.1, f * 0.85, 0.03, "lin", 0, 0, (1, 0.05)))
    return chirp_song(pat, 0.09)


# ---------------------------------------------------------------- crows
def caw(dur=0.38, f0=560, drop=0.75, rasp=1.0):
    t = t_of(dur)
    u = t / dur
    f = f0 * (1 + 0.12 * np.sin(np.pi * np.clip(u * 1.6, 0, 1))) * (1 - (1 - drop) * u ** 1.5)
    f *= 1 + 0.03 * rng.standard_normal(len(t))  # jitter
    ph = 2 * np.pi * np.cumsum(f) / SR
    saw = signal.sawtooth(ph, 0.15)
    # roughness: amplitude modulation at ~70 Hz plus noise
    am = 1 + 0.6 * rasp * np.sin(2 * np.pi * rng.uniform(55, 85) * t) * (0.6 + 0.4 * rng.standard_normal(len(t)).clip(-1, 1))
    src = saw * am + 0.35 * rasp * rng.standard_normal(len(t))
    y = (1.0 * bandpass(src, 900, 1500) + 0.8 * bandpass(src, 1800, 2600) + 0.35 * bandpass(src, 3000, 3800)
         + 0.3 * bandpass(src, 500, 800))
    e = env_adsr(len(t), 0.03, 0.12, 0.8) * (1 - 0.3 * u)
    return y * e


def crow_call(n):
    buf = np.zeros(int(4 * SR))
    at = 0.03
    f0 = rng.uniform(480, 620)
    for k in range(n):
        x = caw(rng.uniform(0.3, 0.45), f0 * rng.uniform(0.95, 1.05), rng.uniform(0.65, 0.8))
        place(buf, x, at)
        at += len(x) / SR + rng.uniform(0.18, 0.32)
    return outdoor(buf[: int(at * SR)], 0.18, 0.8)


# ---------------------------------------------------------------- geese
def honk(dur=0.22, f0=380):
    t = t_of(dur)
    u = t / dur
    f = f0 * (0.85 + 0.25 * np.sin(np.pi * np.clip(u * 1.3, 0, 1)))  # "a-HONK"
    f *= 1 + 0.015 * rng.standard_normal(len(t))
    ph = 2 * np.pi * np.cumsum(f) / SR
    src = signal.sawtooth(ph, 0.3) + 0.15 * rng.standard_normal(len(t))
    y = (0.9 * bandpass(src, 700, 1200) + 1.0 * bandpass(src, 1300, 1900) + 0.5 * bandpass(src, 2400, 3200)
         + 0.4 * bandpass(src, 350, 650))
    e = env_adsr(len(t), 0.02, 0.06, 0.7)
    e[: int(0.06 * len(t) / 0.22 * 0.22 * SR / SR)] *= 1
    return y * e


def geese_flock():
    buf = np.zeros(int(5 * SR))
    for g in range(rng.integers(3, 5)):  # several geese, each with its own pitch
        f0 = rng.uniform(330, 460)
        dist = rng.uniform(0.5, 1.0)
        at = rng.uniform(0.0, 0.6)
        for _ in range(rng.integers(2, 5)):
            x = honk(rng.uniform(0.17, 0.27), f0 * rng.uniform(0.96, 1.04)) * dist
            if dist < 0.7:
                x = lowpass(x, 2500)
            place(buf, x, at)
            at += len(x) / SR + rng.uniform(0.25, 0.7)
    nz = np.nonzero(np.abs(buf) > 1e-6)[0]
    buf = buf[: nz[-1] + 1]
    return outdoor(buf, 0.22, 1.0)


# ---------------------------------------------------------------- hawk
def hawk_scream():
    # hoarse descending "keeeee-arrr"
    dur = rng.uniform(1.8, 2.3)
    t = t_of(dur)
    u = t / dur
    f = 2900 * (1 - 0.32 * u ** 1.3) * (1 + 0.04 * np.sin(np.pi * u))
    f *= 1 + 0.02 * rng.standard_normal(len(t))
    ph = 2 * np.pi * np.cumsum(f) / SR
    tone = np.sin(ph) + 0.5 * np.sin(2 * ph) + 0.2 * np.sin(3 * ph)
    noise = rng.standard_normal(len(t))
    hoarse = np.zeros(len(t))
    # breathy band of noise that follows the pitch, built in short frames
    hop = 256
    for i in range(0, len(t) - hop, hop):
        fc = f[i]
        seg = noise[i: i + hop * 2]
        b = bandpass(seg, fc * 0.85, fc * 1.2)
        hoarse[i: i + len(b)] += b * np.hanning(len(b))
    am = 1 + 0.35 * np.sin(2 * np.pi * 38 * t)
    y = (0.55 * tone + 1.2 * hoarse) * am
    e = np.minimum(1, t / 0.12) * np.exp(-1.2 * np.clip(u - 0.55, 0, 1) * 3) * (1 - u) ** 0.4
    return outdoor(y * e, 0.25, 1.3)


def kestrel():
    # "klee-klee-klee-klee"
    buf = np.zeros(int(2.5 * SR))
    at = 0.03
    f0 = rng.uniform(2900, 3200)
    for k in range(rng.integers(5, 8)):
        d = 0.13
        t = t_of(d)
        u = t / d
        f = f0 * (1.05 - 0.15 * u)
        ph = 2 * np.pi * np.cumsum(f) / SR
        x = (np.sin(ph) + 0.4 * np.sin(2 * ph)) * np.sin(np.pi * u) ** 0.6
        x += 0.25 * bandpass(rng.standard_normal(len(t)), f0 * 0.8, f0 * 1.2) * np.sin(np.pi * u)
        place(buf, x, at)
        at += d + 0.075
    return outdoor(buf[: int(at * SR)], 0.25, 1.0)


# ---------------------------------------------------------------- wings
def wingbeat(strength=1.0):
    d = rng.uniform(0.035, 0.06)
    n = int(d * SR)
    x = rng.standard_normal(n)
    x = bandpass(x, 400, rng.uniform(2500, 4000))
    e = np.exp(-np.linspace(0, 6, n)) * np.minimum(1, np.linspace(0, 8, n))
    return x * e * strength


def flush():
    # a little flock bursting up from the ground: fast fluttering, fading as they climb away
    total = 2.0
    buf = np.zeros(int(total * SR))
    for b in range(rng.integers(5, 8)):
        start = rng.uniform(0.0, 0.35)
        rate = rng.uniform(13, 18)
        tt = start
        g = rng.uniform(0.6, 1.0)
        while tt < total - 0.1:
            age = tt - start
            fade = np.exp(-age * 1.6)
            if age > 0.7 and rng.random() < 0.25:  # bounding flight: a pause now and then
                tt += rng.uniform(0.1, 0.2)
                continue
            place(buf, wingbeat(g * fade), tt)
            tt += 1 / rate * rng.uniform(0.85, 1.15)
    # the first instant: a soft rustle of grass as they leave
    r = bandpass(rng.standard_normal(int(0.25 * SR)), 1500, 6000) * np.exp(-np.linspace(0, 5, int(0.25 * SR))) * 0.5
    place(buf, r, 0.0)
    return outdoor(buf, 0.08, 0.4)


def wings_big():
    # a few heavy wingbeats (crow / goose passing close)
    buf = np.zeros(int(1.6 * SR))
    tt = 0.02
    for k in range(4):
        d = 0.12
        n = int(d * SR)
        x = lowpass(rng.standard_normal(n), 900) * np.sin(np.linspace(0, np.pi, n)) ** 2
        place(buf, x, tt)
        tt += 0.32
    return outdoor(buf, 0.1, 0.4)


save("chirp1.wav", sparrow())
save("chirp2.wav", finch_trill())
save("chirp3.wav", tit_call())
save("chirp4.wav", twitter())
save("alarm.wav", alarm())
save("crow1.wav", crow_call(1))
save("crow2.wav", crow_call(2))
save("crow3.wav", crow_call(3))
save("geese1.wav", geese_flock())
save("geese2.wav", geese_flock())
save("geese3.wav", geese_flock())
save("hawk1.wav", hawk_scream())
save("hawk2.wav", kestrel())
save("flush1.wav", flush())
save("flush2.wav", flush())
