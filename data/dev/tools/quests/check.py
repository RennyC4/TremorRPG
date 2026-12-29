#!/usr/bin/env python3
"""Checks every quest file: python3 check.py [data dir]. Run it after adding a quest.
 - listed in quest/index.txt, and every listed one exists
 - its giver has offer=<id> and its turn-in NPC turnin=<id> in npc/<Name>_q.txt (without that nobody hands it out)
 - next= / requires= exist, reward items exist, kill targets exist in a map or area file
"""
import glob, os, re, sys
D = os.path.join(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../..'), '')
rd = lambda p: open(p, encoding='utf-8', errors='replace').read().replace('\r', '')
Q, bad = {}, []
for p in glob.glob(D + 'data/quest/*.qst'):
    k = {'objective': []}
    for l in rd(p).split('\n'):
        if '=' in l and l[0] != '#':
            a, b = l.split('=', 1); a = a.strip(); b = b.strip()
            k['objective'].append(b) if a == 'objective' else k.__setitem__(a, b)
    Q[os.path.basename(p)[:-4]] = k
idx = [l.strip() for l in rd(D + 'data/quest/index.txt').split('\n') if l.strip()]
bad += [f'{i}: in index.txt twice' for i in set(idx) if idx.count(i) > 1]
bad += [f'{i}: in index.txt but has no file' for i in idx if i not in Q] + [f'{q}: not in index.txt' for q in Q if q not in idx]
items = {m.group(1).lower() for p in glob.glob(D + 'data/itm/*.txt') for m in [re.search(r'^name=(.+)$', rd(p), re.M)] if m}
items |= {os.path.basename(p)[:-4].replace('-', '').lower() for p in glob.glob(D + 'data/itm/*.txt')}
mon = set()
for p in glob.glob(D + 'maps/*.bsp') + glob.glob(D + '**/*.ent', recursive=True):
    mon |= {m.decode().lower() for m in re.findall(rb'"?monster_id"?[ \t]+"([^"]+)"', open(p, 'rb').read())}
import zipfile
for p in glob.glob(D + '*.pk3'):
    z = zipfile.ZipFile(p)
    for n in z.namelist():
        if n.endswith(('.ent', '.ents', '.hmp', '.bsp')):
            mon |= {m.decode().lower() for m in re.findall(rb'"?monster_id"?[ \t]+"([^"]+)"', z.read(n))}
npc = lambda n: rd(D + f'data/npc/{n}_q.txt').split('\n') if os.path.exists(D + f'data/npc/{n}_q.txt') else []
src = os.path.join(D, 'dev/src/server/sv_giants.qc')                            # these three are made by the server, not by a map
if mon and os.path.exists(src): mon |= set(re.findall(r'"(giant_\w+)"', open(src, encoding='latin1').read()))
for f, pat in (('sv_nightborn.qc', r'"(night_(?:bat|thrall|elder|nell))"'), ('sv_dracula.qc', r'"(boss_dracula)"')):  # so are these
    p = os.path.join(D, 'dev/src/server', f)
    if mon and os.path.exists(p): mon |= set(re.findall(pat, open(p, encoding='latin1').read())) | ({'nightborn'} if 'night' in f else set())
secrets = {m.decode() for p in glob.glob(D + 'maps/*.bsp') for m in re.findall(rb'"targetname" "(sec_\w+)"', open(p, 'rb').read())}
notes = {os.path.basename(p)[:-4] for p in glob.glob(D + 'data/notes/*.txt')}
people = {os.path.basename(p)[:-6].lower() for p in glob.glob(D + 'data/npc/*_d.txt')}
if len(Q) > 160: bad.append(f'{len(Q)} quests, a player can hold 160 (MAX_QUESTS, sv_quest.qc)')
for i, k in sorted(Q.items()):
    if k.get('id') != i: bad.append(f'{i}: id= says {k.get("id")}')
    if 'offer=' + i not in npc(k.get('giver')): bad.append(f'{i}: {k.get("giver")} does not offer it')
    if 'turnin=' + i not in npc(k.get('turnin')): bad.append(f'{i}: {k.get("turnin")} does not take it')
    for a in ('next', 'requires'):
        if k.get(a) and k[a] not in Q: bad.append(f'{i}: {a}={k[a]} does not exist')
    if k.get('requires') == '': bad.append(f'{i}: empty requires=, leave the line out')
    r = k.get('reward_item', '')
    if r and r.lower() not in items and r.lower().replace(' ', '').replace('-', '') not in items: bad.append(f'{i}: no item {r}')
    if r in ('Health Potion', 'Mana Potion') and int(k.get('reward_item_count') or 0) > 2: bad.append(f'{i}: rewards more potions than anyone can carry (2), it could never be turned in')
    for o in k['objective']:
        t = o.split(',')
        if t[0] == 'kill' and mon and t[1].lower() not in mon: bad.append(f'{i}: no monster {t[1]} found in the maps')
        if t[0] == 'read' and t[1] not in notes: bad.append(f'{i}: no note {t[1]}')
        if t[0] == 'talk' and t[1] not in people: bad.append(f'{i}: nobody called {t[1]}')
        if t[0] == 'secret' and mon and t[1] not in secrets: bad.append(f'{i}: no secret {t[1]} in the maps')
        if t[0] == 'use' and t[1].replace(' ', '') not in items and t[1] not in items: bad.append(f'{i}: no item {t[1]} to use')
print('\n'.join(bad) or 'all fine', f'\n{len(Q)} quests, {len(mon)} monster ids')
