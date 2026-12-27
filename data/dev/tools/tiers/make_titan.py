#!/usr/bin/env python3
"""Titan gear, level 50 (2026-12-27): swords, daggers, mauls, whips (loot of the Titan's Forge), shield and bow (blacksmithing).
Armor and helmet: make_tiers.py <models> titan, make_helmets.py <models> titan, fit_helmets.py <models> titan. Run: python3 make_titan.py <models dir>"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_helmets import write
from make_weapons import hilted, kite, bow, save
from make_mauls import maul
from make_whips import whip
d = sys.argv[1]
for kind in ('sword', 'dagger'): save(hilted('aether', kind), 'titan', f'{d}/{kind}_titan.glb')
save(kite('sunstone'), 'titan', f'{d}/shield_titan.glb'); save(bow('sunstone'), 'titan', f'{d}/bow_titan.glb')
write(maul('sunstone'), 'titan', f'{d}/maul_titan.glb'); write(whip('sunstone', 1), 'titan', f'{d}/whip_titan.glb'); write(whip('sunstone', 0), 'titan', f'{d}/whiph_titan.glb')
