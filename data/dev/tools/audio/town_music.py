#!/usr/bin/env python3
"""Every town its own music (2026-12-29): Dunewatch, Frosthaven, Aetherion. Same workshop as dusk_music.py, own tunes.   python3 town_music.py ../../../sound/music"""
import sys
from dusk_music import *
KAL, SITAR, DULC, TAMB = 108, 104, 15, 117
def dunewatch():                                                        # D phrygian dominant, a caravan at walking pace
    s = Song(88, 21); t = 0
    A = 'D4:1 Eb4:.5 F#4:.5 G4:1 F#4:1 | A4:1.5 Bb4:.5 A4:1 G4:1 | F#4:1 G4:.5 F#4:.5 Eb4:1 D4:1 | D4:3 -:1 | A4:1 Bb4:.5 C5:.5 D5:1.5 C5:.5 | Bb4:1 A4:.5 G4:.5 A4:2 | G4:.5 F#4:.5 Eb4:1 F#4:.5 Eb4:.5 C4:1 | D4:4'
    B = 'D5:2 C5:1 Bb4:1 | A4:1 Bb4:.5 A4:.5 G4:2 | C5:1.5 Bb4:.5 A4:1 G4:1 | F#4:4 | G4:1 A4:1 Bb4:1 C5:1 | D5:1.5 Eb5:.5 D5:1 C5:1 | Bb4:.5 A4:.5 G4:1 F#4:1 Eb4:1 | D4:4'
    HA = ['DM', 'DM', 'EbM', 'DM', 'Gm', 'DM', 'Cm', 'DM']; HB = ['Gm', 'Gm', 'Cm', 'DM', 'Gm', 'EbM', 'Cm', 'DM']
    for r, (m, h, i) in enumerate(((None, HA, 0), (A, HA, GTR), (A, HA, OBOE), (B, HB, OBOE), (A, HA, DULC), (B, HB, FLUTE), (A, HA, GTR), (None, HA, 0))):
        for k, c in enumerate(h):
            s.root(BASS, t, 1.4, c, 36, 62); s.root(BASS, t + 2, .9, c, 36, 52); s.arp(GTR, t, 4, c, 50, (0, 2, 1, 2, 3, 2, 1, 2), .5, 42, 40, .8); s.pad(SLOW, t, 4, c, 48, 30, 84, 3)
            for x, q, v in ((0, 64, 58), (1, 62, 34), (1.5, 62, 40), (2, 64, 48), (2.5, 63, 34), (3, 62, 44), (3.5, 63, 30)): s.drum(t + x, {q: 'x'}, .5, v) if 0 else s.T.setdefault(('D', 64), []).append((t + x, .2, q, v))
            t += 4
        if m: s.line(i, t - 32, m, 70, 62, 0); r in (4, 6) and s.line(FLUTE, t - 32, m, 40, 90, 1)
    s.pad(GTR, t, 4, 'DM', 50, 46, 64, 5); s.end = t + 4; return s, dict(room=.55, wet=.20, low=1)
def frosthaven():                                                       # snow outside, a fire inside: E minor, slow three
    s = Song(76, 22); t = 0
    A = 'E4:1 G4:1 B4:1 | A4:2 G4:1 | F#4:1 G4:1 A4:1 | B4:3 | C5:1 B4:1 A4:1 | G4:2 F#4:1 | E4:1 F#4:1 D#4:1 | E4:3'; B = 'G4:1 B4:1 D5:1 | C5:2 B4:1 | A4:1 C5:1 E5:1 | D5:3 | B4:1 D5:1 G5:1 | F#5:1 E5:1 D5:1 | C5:1 B4:1 A4:1 | B4:3'
    HA = ['Em', 'Am', 'DM', 'GM', 'CM', 'Em', 'B7', 'Em']; HB = ['GM', 'CM', 'Am', 'GM', 'GM', 'DM', 'Am', 'B7']
    for r, (m, h, i) in enumerate(((None, HA, 0), (A, HA, CELESTA), (A, HA, CLAR), (B, HB, HORN), (A, HA, VIOLIN), (B, HB, FLUTE), (A, HA, MBOX), (A, HA, CELLO))):
        for c in h:
            s.root(CELLO, t, 2.9, c, 36, 46, 56); s.arp(HARP, t, 3, c, 52, (0, 1, 2, 3, 2, 1), .5, 44, 44, 1.6); s.pad(SLOW if r % 2 else CHOIR, t, 3, c, 52, 24 + 3 * min(r, 5), 78, 3)
            if r > 2: s.n(CELESTA, t + 2.5, .6, 76 + (ch(c)[0] - 76) % 12, 26, 96)
            t += 3
        if m: s.line(i, t - 24, m, 62, 60, 1 if i in (CELESTA, MBOX) else (-1 if i == CELLO else 0))
    s.pad(HARP, t, 4, 'Em', 52, 40, 64, 5); s.end = t + 4; return s, dict(room=.80, wet=.32, low=1)
def aetherion():                                                        # a town in the sky: D lydian, nothing touches the ground
    s = Song(66, 23); t = 0
    A = 'A4:2 E5:2 | C#5:1.5 B4:.5 A4:2 | G#4:1 A4:1 B4:2 | A4:4 | D5:2 F#5:2 | E5:1.5 C#5:.5 B4:2 | G#4:1 B4:1 E5:1 C#5:1 | A4:4'; B = 'F#5:2 E5:1 D5:1 | C#5:2 E5:2 | B4:1.5 C#5:.5 D5:1 E5:1 | C#5:4 | F#5:2 G#5:1 A5:1 | E5:3 C#5:1 | D5:1 C#5:1 B4:1 G#4:1 | A4:4'
    HA = ['DM', 'AM', 'EM', 'DM', 'DM', 'AM', 'EM', 'DM']; HB = ['DM', 'F#m', 'EM', 'AM', 'DM', 'AM', 'EM', 'DM']
    for r, (m, h, i) in enumerate(((None, HA, 0), (A, HA, FLUTE), (B, HB, OOH), (A, HA, HARP), (B, HB, VIOLIN), (A, HA, CHOIR))):
        for c in h:
            s.pad(SLOW, t, 4.2, c, 50, 38, 50, 4); s.pad(OOH, t, 4.2, c, 62, 24, 84, 3); s.root(CELLO, t, 4, c, 38, 40); s.arp(CELESTA, t, 4, c, 74, (0, 2, 4, 3, 1, 3, 2, 4), .5, 28, 92, 1.8); s.arp(HARP, t, 4, c, 50, (0, 2, 3, 4), 1, 36, 36, 2)
            t += 4
        if m: s.line(i, t - 32, m, 58, 62, 0)
    s.pad(HARP, t, 5, 'DM', 50, 40, 64, 6); s.end = t + 5; return s, dict(room=.92, wet=.42, low=0)
if __name__ == '__main__':
    for n, f in (('dunewatch', dunewatch), ('frosthaven', frosthaven), ('aetherion', aetherion)): s, k = f(); s.render(f'{sys.argv[1]}/town/{n}.ogg', **k)
