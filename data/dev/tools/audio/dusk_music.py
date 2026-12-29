#!/usr/bin/env python3
"""Music of the Duskmarch and Castle Dracula (2026-12-28), written for Tremor RPG: notes -> fluidsynth (FluidR3 GM, MIT) -> hall -> ogg.
Everything grows out of one tune, THEME (the Count's): slow in the wood, a waltz in Harrow, a minuet in the halls, full organ in the throne room.
Run: python3 dusk_music.py ../../../sound/music [name ...]     (needs fluidsynth, fluid-soundfont-gm, mido, pedalboard)"""
import os, sys, random, subprocess, tempfile, numpy as np, mido
from pedalboard import Pedalboard, Reverb, HighpassFilter, Compressor, Limiter, LowShelfFilter
SF = '/usr/share/sounds/sf2/FluidR3_GM.sf2'
PIANO, CELESTA, MBOX, BELL, HARPSI, ORGAN, REED, ACC, VIOLIN, VIOLA, CELLO, BASS, TREM, PIZZ, HARP, TIMP, STR, SLOW, CHOIR, OOH, HORN, BRASS, OBOE, CLAR, FLUTE, GTR, EBASS, TROMB = 0, 8, 10, 14, 6, 19, 20, 21, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 52, 53, 60, 61, 68, 71, 73, 30, 33, 57
NOTE = dict(C=0, D=2, E=4, F=5, G=7, A=9, B=11)
def p(s):                                                   # 'C#4' -> midi
    return NOTE[s[0]] + s.count('#') - s[1:].count('b') + 12 * (int(s[-1]) + 1)
CH = {'m': (0, 3, 7), 'M': (0, 4, 7), 'd': (0, 3, 6), '7': (0, 4, 7, 10), 'd7': (0, 3, 6, 9), 'm7': (0, 3, 7, 10), 's': (0, 5, 7)}
def ch(s):                                                  # 'Dm', 'A7', 'G#d7', 'BbM' -> root pitch class, notes
    k = 2 if len(s) > 1 and s[1] in '#b' else 1; r = NOTE[s[0]] + (s[1] == '#' if k == 2 else 0) - (s[1] == 'b' if k == 2 else 0); return r % 12, [(r + i) % 12 for i in CH[s[k:] or 'M']]
class Song:
    def __init__(s, bpm, seed=1): s.b = bpm; s.T = {}; s.r = random.Random(seed); s.end = 0
    def n(s, ins, t, d, q, v=80, pan=64, hum=.012):
        q = p(q) if isinstance(q, str) else int(q); t = max(0, t + s.r.uniform(-hum, hum)); s.T.setdefault((ins, pan), []).append((t, d, q, max(1, min(127, int(v + s.r.uniform(-5, 5)))))); s.end = max(s.end, t + d)
    def line(s, ins, t, txt, v=84, pan=64, oct=0, leg=.96, tr=0):    # 'D4:1.5 E4:.5 -:1'
        for w in txt.replace('|', ' ').split():
            a, d = w.split(':'); d = float(d)
            if a != '-': s.n(ins, t, d * leg, p(a) + 12 * oct + tr, v + (4 if d >= 2 else 0), pan)
            t += d
        return t
    def pad(s, ins, t, d, c, lo=48, v=50, pan=64, k=4):       # close voicing above lo
        _, N = ch(c); o = sorted(lo + (x - lo) % 12 for x in N); o = (o + [x + 12 for x in o])[:k]; [s.n(ins, t, d, x, v, pan) for x in o]
    def root(s, ins, t, d, c, lo=36, v=70, pan=64): s.n(ins, t, d, lo + (ch(c)[0] - lo) % 12, v, pan)
    def arp(s, ins, t, d, c, lo, pat, step, v=66, pan=64, leg=.9):
        _, N = ch(c); L = sorted(lo + (x - lo) % 12 for x in N); L = L + [x + 12 for x in L] + [x + 24 for x in L]; i = 0
        while i * step < d - 1e-6: s.n(ins, t + i * step, step * leg, L[pat[i % len(pat)]], v + (8 if i % len(pat) == 0 else 0), pan); i += 1
    def drum(s, t, pat, step, v=90):                         # {36: 'x..x'}
        for k, q in pat.items():
            for i, c in enumerate(q):
                if c != '.': s.T.setdefault(('D', 64), []).append((t + i * step, .1, k, v if c == 'x' else v + 20 if c == 'X' else v - 32)); s.end = max(s.end, t + i * step)
    def render(s, path, room=.75, wet=.30, dry=.8, fade=3., gain=1., low=2.):
        m = mido.MidiFile(ticks_per_beat=480); tk = mido.MidiTrack(); m.tracks.append(tk); E = [(0, 0, mido.MetaMessage('set_tempo', tempo=int(6e7 / s.b)))]; c = 0
        assert len([k for k in s.T if k[0] != 'D']) <= 15, 'too many voices'
        for (ins, pan), L in s.T.items():
            if ins == 'D': k = 9
            else: k = c if c < 9 else c + 1; c += 1; E += [(0, 1, mido.Message('program_change', channel=k, program=ins)), (0, 1, mido.Message('control_change', channel=k, control=10, value=pan)), (0, 1, mido.Message('control_change', channel=k, control=91, value=0))]
            for t, d, q, v in L: E += [(int(t * 480), 3, mido.Message('note_on', channel=k, note=q, velocity=v)), (int((t + d) * 480), 2, mido.Message('note_off', channel=k, note=q))]
        E.sort(key=lambda e: (e[0], e[1])); last = 0
        for t, _, e in E: e.time = t - last; last = t; tk.append(e)
        a = tempfile.mktemp('.mid'); w = tempfile.mktemp('.raw'); m.save(a); subprocess.run(['fluidsynth', '-ni', '-g', '.5', '-R', '0', '-C', '0', '-r', '44100', '-O', 'float', '-T', 'raw', '-F', w, SF, a], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        x = np.fromfile(w, 'f4').reshape(-1, 2).T.copy(); os.remove(a); os.remove(w); n = int((s.end * 60 / s.b + 3.5) * 44100); x = np.pad(x, ((0, 0), (0, max(0, n - x.shape[1]))))[:, :n]
        x = Pedalboard([HighpassFilter(32), LowShelfFilter(140, low), Reverb(room, .45, wet, dry, 1.)])(x, 44100); r = np.sqrt((x ** 2).mean()); x = Pedalboard([Compressor(-16, 2.2, 15, 220), Limiter(-1.2, 200)])(x * (.115 * gain / r), 44100)
        f = int(fade * 44100); x[:, -f:] *= np.linspace(1, 0, f) ** 1.5; x[:, :900] *= np.linspace(0, 1, 900); os.makedirs(os.path.dirname(path), exist_ok=True)
        subprocess.run(['ffmpeg', '-y', '-v', 'error', '-f', 'f32le', '-ar', '44100', '-ac', '2', '-i', '-', '-c:a', 'libvorbis', '-q:a', '4', path], input=x.T.astype('f4').tobytes(), check=True); print(path, f'{n/44100:.0f} s', os.path.getsize(path) // 1024, 'KB', flush=True)
# ------------------------------------------------------------------------------------------------------------ the Count's tune, in D minor
THEME = 'D4:1.5 E4:.5 F4:1 A4:1 | G#4:2 A4:1 F4:1 | E4:1.5 F4:.5 D4:1 C#4:1 | D4:3 A3:1 | Bb3:1.5 D4:.5 G4:1 Bb4:1 | A4:2 G4:1 E4:1 | F4:1 E4:1 C#4:1 E4:1 | D4:4'
HARM = ['Dm', 'G#d7', 'A7', 'Dm', 'Gm', 'EdM'[:2], 'A7', 'Dm']; HARM[5] = 'Ed'
ANSW = 'F4:1.5 G4:.5 A4:1 C5:1 | Bb4:2 A4:1 G4:1 | A4:1.5 Bb4:.5 G4:1 F4:1 | E4:4 | D4:1.5 F4:.5 Bb4:1 D5:1 | C#5:2 A4:1 G4:1 | F4:1 G4:.5 F4:.5 E4:1 C#4:1 | D4:4'
HARA = ['FM', 'Gm', 'FM', 'A7', 'BbM', 'A7', 'A7', 'Dm']
def wood():
    s = Song(58, 3); H = ['Dm', 'Dm', 'Gm', 'Dm', 'BbM', 'Ed', 'A7', 'Dm']; t = 0
    for r in range(4):
        for i, c in enumerate(H):
            s.pad(SLOW, t, 4.1, c, 45, 38 + 4 * r, 50, 3); s.root(BASS, t, 4, c, 33, 46, 70)
            if r in (1, 2, 3): s.pad(OOH, t, 4.1, c, 57, 30 if r != 2 else 40, 80, 3)
            for k in range(4):
                if s.r.random() < (.35 if r % 2 == 0 else .6): s.n(CELESTA if r != 2 else HARP, t + k + s.r.choice((0, .5)), 1.5, 74 + (s.r.choice(ch(c)[1]) - 74) % 12, 34, 95)
            if s.r.random() < .3: s.n(BELL, t, 4, 50, 26, 30)
            t += 4
        if r in (0, 2): s.line(CELLO if r == 0 else VIOLA, t - 32, THEME, 62 + 4 * r, 58, 0 if r == 2 else -1)
        if r == 1: s.line(OBOE, t - 32, ANSW, 52, 72)
        if r == 3: s.line(CELLO, t - 32, ANSW, 58, 58, -1); s.line(FLUTE, t - 32, 'A4:3 - :1'.replace('- :', '-:') + ' D5:3 -:1 G4:3 -:1 F4:4 | Bb4:3 -:1 G4:3 -:1 E4:3 -:1 D4:4', 42, 84, 1)
    s.pad(SLOW, t, 6, 'Dm', 38, 40, 50, 4); return s, dict(room=.92, wet=.45, dry=.7)
def cliff():
    s = Song(88, 5); t = 0; H = HARM; pat = (0, 2, 1, 2, 3, 2, 1, 2)
    for r in range(5):
        for i, c in enumerate(H if r != 2 else HARA):
            s.arp(PIZZ if r == 0 else STR, t, 4, c, 50, pat, .5, 50 + 5 * r, 40, .7); s.root(CELLO, t, 2, c, 38, 58 + 4 * r, 56); s.root(CELLO, t + 2, 1.9, c, 38, 52 + 4 * r, 56); s.root(BASS, t, 4, c, 28, 60 + 4 * r)
            if r: s.pad(TREM, t, 4, c, 62, 34 + 5 * r, 86, 3)
            if r > 1: s.pad(CHOIR, t, 4, c, 57, 40 + 4 * r, 64, 3)
            if r > 0: s.root(TIMP, t, .5, c, 38, 62 + 6 * r); s.root(TIMP, t + 3, .5, c, 38, 48 + 6 * r); s.root(TIMP, t + 3.5, .5, c, 38, 54 + 6 * r)
            if i % 4 == 0: s.n(BELL, t, 4, 62, 44 + 5 * r, 26)
            t += 4
        s.line((HORN, HORN, HORN, VIOLIN, HORN)[r], t - 32, THEME if r != 2 else ANSW, 58 + 7 * r, 70, (0, 0, 0, 1, 0)[r])
        if r == 4: s.line(BRASS, t - 32, THEME, 80, 52); s.line(ORGAN, t - 32, THEME, 62, 64, 1)
    s.pad(ORGAN, t, 5, 'Dm', 38, 70, 64, 6); s.pad(CHOIR, t, 5, 'Dm', 57, 66); s.n(BELL, t, 5, 50, 80); return s, dict(room=.88, wet=.34)
def harrow():
    s = Song(92, 7); t = 0; V = 'D4:1.5 E4:.5 F4:1 | A4:2 G#4:1 | A4:1 F4:1 E4:1 | D4:3 | Bb3:1 D4:1 G4:1 | Bb4:1.5 A4:.5 G4:1 | F4:1 E4:1 C#4:1 | D4:3'; W2 = 'F4:1 A4:1 C5:1 | C5:1.5 Bb4:.5 A4:1 | G4:1 Bb4:1 D5:1 | D5:2 C5:1 | Bb4:1 A4:1 G4:1 | A4:2 F4:1 | E4:1 F4:1 G#4:1 | A4:3'
    A = ['Dm', 'Dm', 'Dm', 'Dm', 'Gm', 'Gm', 'A7', 'Dm']; B = ['FM', 'FM', 'Gm', 'Gm', 'Gm', 'Dm', 'E7', 'A7']
    for r, (m, h) in enumerate(((None, A), (V, A), (V, A), (W2, B), (V, A), (W2, B), (V, A), (V, A))):
        for i, c in enumerate(h):
            s.root(BASS, t, .9, c, 36, 50); [s.pad(HARP if r not in (2, 4) else ACC, t + k, .55, c, 55, 34, 80, 3) for k in (1, 2)]
            if r > 2: s.pad(SLOW, t, 3, c, 50, 26 + 2 * r, 50, 3)
            t += 3
        ins = (None, CLAR, ACC, VIOLIN, ACC, CLAR, VIOLIN, MBOX)[r]
        if m: s.line(ins, t - 24, m, 58 if ins != MBOX else 66, 60, 1 if ins in (MBOX, VIOLIN) else 0); r == 6 and s.line(CLAR, t - 24, m, 44, 78, 0, tr=-5 + 5)
    s.pad(HARP, t, 4, 'Dm', 50, 40, 64, 5); return s, dict(room=.70, wet=.28, low=0)
def halls():
    s = Song(100, 9); t = 0; s.n(BELL, 0, 4, 50, 60)
    M = 'D5:1 A4:.5 D5:.5 F5:.5 E5:.5 | D5:1 C#5:.5 D5:.5 E5:1 | F5:1 D5:.5 F5:.5 A5:.5 G5:.5 | E5:2 C#5:1 | D5:.5 E5:.5 F5:1 D5:1 | Bb4:.5 C5:.5 D5:1 G4:1 | A4:.5 Bb4:.5 A4:.5 G4:.5 F4:.5 E4:.5 | D4:3'; A = ['Dm', 'A7', 'Dm', 'A7', 'Dm', 'Gm', 'A7', 'Dm']; T3 = 'D4:1.5 E4:.5 F4:1 | A4:1 G#4:2 | A4:1 F4:1 E4:1 | F4:.5 D4:1.5 C#4:1 | D4:2 A3:1 | Bb3:1 D4:1 G4:1 | F4:1 E4:1 C#4:1 | D4:3'; B = ['Dm', 'G#d7', 'A7', 'A7', 'Dm', 'Gm', 'A7', 'Dm']
    for r in range(8):
        h = A if r % 2 == 0 else B
        for i, c in enumerate(h):
            s.arp(HARPSI, t, 3, c, 50, (0, 1, 2, 3, 2, 1), .5, 48, 80, .8); s.root(CELLO, t, 2.8, c, 38, 50, 52)
            if r > 1: s.pad(SLOW, t, 3.05, c, 50, 30 + 2 * r, 46, 3)
            if r in (3, 5, 7): s.pad(ORGAN, t, 3.02, c, 45, 34, 64, 3)
            if r in (6, 7): s.pad(CHOIR, t, 3.05, c, 57, 42, 70, 3)
            t += 3
        s.line((HARPSI, CELLO, HARPSI, VIOLIN, OBOE, CELLO, HARPSI, VIOLIN)[r], t - 24, M if r % 2 == 0 else T3, 62 if r != 4 else 50, 56, 0 if r % 2 == 0 else (0 if r in (1, 5) else 1))
    s.pad(ORGAN, t, 5, 'Dm', 38, 44, 64, 5); s.n(BELL, t, 5, 50, 60); return s, dict(room=.90, wet=.38)
def cellars():
    s = Song(50, 11); t = 0; H = ['Dm', 'G#d7', 'Dm', 'Ebm'[:2] + 'M', 'Gm', 'Ed', 'A7', 'Dm']
    for r in range(3):
        for i, c in enumerate(H):
            s.root(BASS, t, 4.2, c, 26, 54); s.pad(OOH, t + 1, 3, c, 52, 32 + 5 * r, 44, 3); s.n(PIANO, t, 4, 26 + (ch(c)[0] - 26) % 12, 52)
            if s.r.random() < .6: s.n(PIANO, t + 2 + s.r.choice((0, .5, 1)), 2, 38 + (s.r.choice(ch(c)[1]) - 38) % 12, 40, 80)
            if s.r.random() < .45: x = 86 + (s.r.choice(ch(c)[1]) - 86) % 12; s.n(TREM, t + 1.5, 2.4, x - 12, 22, 100); s.n(CELESTA, t + 3, 1, x, 24, 30)
            if i % 4 == 3: s.n(TIMP, t + 3, 1, 38, 34); s.n(TIMP, t + 3.6, 1, 38, 28)
            t += 4
        s.line(MBOX, t - 32, THEME if r != 1 else ANSW, 50, 76, 1, 1.); r == 2 and s.line(CELLO, t - 32, THEME, 50, 50, -1)
    s.n(BASS, t, 5, 38, 50); s.pad(OOH, t, 5, 'Dm', 50, 40); return s, dict(room=.97, wet=.55, dry=.6)
RUN = {8: (0, 1, 2, 3, 4, 3, 2, 1)}
def drums(s, t, c, k, v): s.drum(t, {36: 'x...x.x.' if k % 2 == 0 else 'x..xx.x.', 38: '..x...x.' if k % 4 != 3 else '..x..xxX', 42: 'xoxoxoxo', **({49: 'x.......'} if k % 8 == 0 else {})}, .5, v)
def fight():
    s = Song(152, 13); t = 0; R = 'D5:.5 A4:.5 F4:.5 A4:.5 D5:.5 E5:.5 F5:.5 D5:.5 | F5:.5 D5:.5 B4:.5 G#4:.5 B4:.5 D5:.5 F5:1 | E5:.5 C#5:.5 A4:.5 C#5:.5 E5:.5 F5:.5 G5:.5 E5:.5 | F5:.5 E5:.5 D5:.5 C#5:.5 D5:2 | G5:.5 D5:.5 Bb4:.5 D5:.5 G5:.5 A5:.5 Bb5:.5 G5:.5 | A5:.5 G5:.5 E5:.5 G5:.5 Bb5:.5 A5:.5 G5:.5 E5:.5 | F5:.5 E5:.5 D5:.5 E5:.5 C#5:.5 D5:.5 E5:.5 C#5:.5 | D5:1 A4:1 D4:2'
    for r in range(7):
        h = HARM if r not in (3, 5) else HARA
        for i, c in enumerate(h):
            s.arp(STR, t, 4, c, 50, (0, 0, 1, 0, 2, 0, 1, 0), .5, 60, 44, .6); s.arp(EBASS, t, 4, c, 28, (0, 0, 3, 0, 0, 0, 3, 2), .5, 74, 64, .8)
            if r > 0: drums(s, t, c, i, 76)
            if r > 1: s.pad(ORGAN, t, 3.9, c, 50, 44, 60, 3)
            if r in (4, 6): s.pad(CHOIR, t, 4, c, 57, 56, 80, 3)
            t += 4
        if r in (0, 1): s.line(HARPSI, t - 32, R, 78, 74, 0, .85)
        if r in (2, 6): s.line(HARPSI, t - 32, R, 72, 90, 0, .85); s.line(ORGAN, t - 32, THEME, 74, 56, 1)
        if r in (3, 5): s.line(VIOLIN if r == 3 else BRASS, t - 32, ANSW, 80, 56, 1 if r == 3 else 0); s.arp(HARPSI, t - 32, 32, 'Dm', 74, (0, 1, 2, 1), .5, 1, 90)
        if r == 4: s.line(HORN, t - 32, THEME, 90, 60); s.line(TROMB, t - 32, THEME, 70, 70, -1)
    s.pad(ORGAN, t, 4, 'Dm', 38, 84, 64, 6); s.pad(STR, t, 4, 'Dm', 50, 80); return s, dict(room=.62, wet=.20, gain=1.15)
def count1():
    s = Song(126, 17); t = 0; s.pad(ORGAN, 0, 4, 'Dm', 38, 92, 64, 6); s.line(ORGAN, 4, 'A5:.25 G5:.25 F5:.25 E5:.25 D5:.25 C#5:.25 D5:.25 E5:.25 C#5:2 | -:1', 88); s.n(TIMP, 0, 1, 38, 100); s.n(BELL, 0, 6, 50, 90); s.pad(ORGAN, 6, 2, 'G#d7', 44, 86, 64, 5); t = 8
    for r in range(6):
        h = HARM if r not in (2, 4) else HARA
        for i, c in enumerate(h):
            s.arp(STR, t, 4, c, 50, (0, 1, 2, 1, 3, 2, 1, 2), .5, 58, 40, .7); s.root(CELLO, t, 1.5, c, 38, 76, 56); s.root(CELLO, t + 1.5, 1, c, 38, 66, 56); s.root(CELLO, t + 2.5, 1.4, c, 38, 70, 56); s.root(BASS, t, 4, c, 28, 76); s.pad(ORGAN, t, 3.95, c, 50, 46 + 3 * r, 64, 3)
            if r: s.pad(CHOIR, t, 4, c, 57, 46 + 5 * r, 84, 3); s.root(TIMP, t, .5, c, 38, 84); s.root(TIMP, t + 2.5, .5, c, 38, 66); s.root(TIMP, t + 3, .5, c, 38, 74); s.drum(t, {36: 'x..x....', 38: '......x.' if i % 2 else '........'}, .5, 70)
            if i == 0: s.n(BELL, t, 4, 62, 66, 24); s.drum(t, {49: 'o'}, .5, 96)
            t += 4
        s.line((ORGAN, HORN, VIOLIN, ORGAN, BRASS, ORGAN)[r], t - 32, THEME if r not in (2, 4) else ANSW, 80, 60, (0, 0, 1, 1, 0, 1)[r]); r in (3, 5) and s.line(HORN, t - 32, THEME, 84, 74)
    s.pad(ORGAN, t, 5, 'Dm', 38, 92, 64, 6); s.pad(CHOIR, t, 5, 'Dm', 57, 80); s.n(TIMP, t, 1, 38, 100); return s, dict(room=.84, wet=.28, gain=1.15)
def count2():
    s = Song(164, 19); t = 0; L = 'D3:.5 D3:.5 G#3:.5 D3:.5 A3:.5 D3:.5 G#3:.5 F3:.5 | D3:.5 D3:.5 G#3:.5 D3:.5 Bb3:.5 A3:.5 G#3:.5 F3:.5'
    for r in range(8):
        h = ['Dm', 'Dm', 'EbM', 'Dm', 'Gm', 'G#d7', 'A7', 'Dm']
        for i, c in enumerate(h):
            root = ch(c)[0]; tr = (root - 2 + 6) % 12 - 6
            if i % 2 == 0 or 1: s.line(CELLO, t, L.split('|')[i % 2], 92, 52, 0, .7, tr); s.line(GTR, t, L.split('|')[i % 2], 46, 84, 0, .6, tr); s.line(TROMB, t, L.split('|')[i % 2], 60, 40, -1, .7, tr)
            s.root(BASS, t, 4, c, 26, 90); r and drums(s, t, c, i, 88); r and s.drum(t, {36: 'x.xx.xx.', 41: '........' if i % 4 != 3 else '....xxxx'}, .5, 84)
            if r % 2: s.pad(CHOIR, t, 1.8, c, 60, 84, 80, 3); s.pad(CHOIR, t + 2, 1.8, c, 60, 74, 80, 3)
            if r > 3: s.pad(TREM, t, 4, c, 67, 60, 60, 3)
            if r in (2, 6): s.pad(ORGAN, t, 3.9, c, 50, 66, 64, 4)
            t += 4
        if r in (3, 7): s.line(BRASS, t - 32, THEME, 96, 64); s.line(HORN, t - 32, THEME, 90, 74)
        if r == 5: s.line(ORGAN, t - 32, ANSW, 86, 60, 1)
    s.pad(ORGAN, t, 4, 'Dm', 38, 96, 64, 6); s.drum(t, {36: 'X', 49: 'X', 41: 'X'}, .5, 100); return s, dict(room=.62, wet=.18, gain=1.2, low=3)
def count3():
    """the Eclipse: his tune against Quazzon's, which is the same one in the major"""
    s = Song(144, 23); t = 0; MAJ = 'D4:1.5 E4:.5 F#4:1 A4:1 | B4:2 A4:1 F#4:1 | E4:1.5 F#4:.5 D4:1 C#4:1 | D4:3 A3:1 | B3:1.5 D4:.5 G4:1 B4:1 | A4:2 F#4:1 D4:1 | G4:1 F#4:1 E4:1 C#4:1 | D4:4'; HM = ['DM', 'GM', 'A7', 'DM', 'GM', 'DM', 'A7', 'DM']; K = [(THEME, HARM), (ANSW, HARA), (THEME, HARM), (MAJ, HM), (THEME, HARM), (MAJ, HM), (MAJ, HM)]
    for r, (m, h) in enumerate(K):
        maj = h is HM
        for i, c in enumerate(h):
            s.arp(STR, t, 4, c, 50, (0, 1, 2, 3, 4, 3, 2, 1), .5, 66, 40, .75); s.arp(STR, t, 4, c, 62, (2, 1, 0, 1), .5, 46, 92, .7); s.root(BASS, t, 4, c, 28, 84); s.root(CELLO, t, 2, c, 38, 80, 56); s.root(CELLO, t + 2, 2, c, 38, 76, 56); s.pad(CHOIR, t, 4, c, 57, 62 + 3 * r, 74, 4); s.pad(ORGAN, t, 3.95, c, 50, 50, 64, 3)
            s.root(TIMP, t, .5, c, 38, 92); s.root(TIMP, t + 1.5, .5, c, 38, 74); s.root(TIMP, t + 3, .5, c, 38, 84); r and drums(s, t, c, i, 78 if not maj else 84)
            if i % 4 == 0: s.n(BELL, t, 4, 62, 84, 24)
            t += 4
        s.line(ORGAN if not maj else HORN, t - 32, m, 92, 58, 1 if not maj else 0); s.line(BRASS, t - 32, m, 84 if maj else 70, 72); maj and s.line(VIOLIN, t - 32, m, 84, 90, 1); r == 6 and s.line(CHOIR, t - 32, m, 100, 64, 0)
    s.pad(ORGAN, t, 6, 'DM', 38, 90, 64, 7); s.pad(CHOIR, t, 6, 'DM', 57, 90); s.pad(BRASS, t, 6, 'DM', 50, 80); s.n(TIMP, t, 1, 38, 110); s.n(BELL, t, 6, 62, 100); return s, dict(room=.80, wet=.26, gain=1.2)
ALL = {'dusk/1': wood, 'dusk/2': cliff, 'harrow/1': harrow, 'castle/1': halls, 'castle/2': cellars, 'castle/3': fight, 'dracula/1': count1, 'dracula/2': count2, 'dracula/3': count3}
if __name__ == '__main__':
    for n, f in ALL.items():
        if sys.argv[2:] and n not in sys.argv[2:]: continue
        s, k = f(); s.render(f'{sys.argv[1]}/{n}.ogg', **k)
