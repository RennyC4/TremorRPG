#!/usr/bin/env python3
"""Boss loot of the dungeons (2026-12-27): Drowned (The Drowned Crypt) and Sunless (Tomb of the Sun King) swords, daggers, shields, mauls and
whips: the shapes of the mithril and sunstone ones in metals of their own. Run: python3 make_dungeon_weapons.py <models dir>"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_helmets
from make_helmets import TIERS, write
from make_weapons import hilted, kite, save
from make_mauls import maul
from make_whips import whip

TIERS['drowned'] = ((54, 104, 100), (.10, .17, .16), (.62, .58, .34), (.20, 1.0, .78), .50)
TIERS['sunless'] = ((44, 38, 46), (.16, .10, .09), (.96, .70, .24), (1.0, .28, .08), .36)
d = sys.argv[1]
for tier, shape in (('drowned', 'mithril'), ('sunless', 'sunstone')):
    for kind in ('sword', 'dagger'): save(hilted(shape, kind), tier, f'{d}/{kind}_{tier}.glb')
    save(kite(shape), tier, f'{d}/shield_{tier}.glb')
    write(maul(shape), tier, f'{d}/maul_{tier}.glb')
    write(whip(shape, 1), tier, f'{d}/whip_{tier}.glb'); write(whip(shape, 0), tier, f'{d}/whiph_{tier}.glb')
