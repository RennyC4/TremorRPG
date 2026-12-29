#!/usr/bin/env python3
"""Longest message each list can make, in bytes, from the data files. The engine throws a player out when one reliable message is longer
than about 1200 bytes (Keldran's shop with a full bag did that, 2026-12-27), so everything here has to stay under 1000.
Run after adding items, quests, vendors or spells:   python3 netsize.py"""
import glob, os, re, sys
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../data/'); SRC = os.path.join(D, '../dev/src/')
rd = lambda f: open(f, encoding='latin-1').read().replace('\r', '')
key = lambda t, k: (re.search(r'^%s=(.*)$' % k, t, re.M) or [0, ''])[1].strip()
def const(n):
    for f in glob.glob(SRC + '*.qc') + glob.glob(SRC + 'server/*.qc'):
        m = re.search(r'^#define %s (\d+)' % n, rd(f), re.M)
        if m: return int(m[1])
    sys.exit('no ' + n)
def itemname(f): t = rd(f); return key(t, 'name') or re.sub(r'\^\w', '', key(t, 'description')) or os.path.basename(f)[:-4]      # some have it only as the first line of the description
items = sorted((itemname(f) for f in glob.glob(D + 'itm/*.txt')), key=len, reverse=True); L = [len(n) for n in items]
spells = [len(n) - 8 + 9 for n in items if n.startswith('Spell - ')]
quests = {}
for f in glob.glob(D + 'quest/*.qst'):
    t = rd(f); quests[key(t, 'id')] = t
bag, slots, bar = const('MAX_INVENTORY'), const('GBANK_SLOTS'), const('HOTBAR_SLOTS')
R = [('bag, all of it', 4 + sum(L[:bag]) + 5 * bag), ('guild bank tab', 4 + sum(L[:slots]) + 6 * slots), ('hotbar', 3 + sum(L[:bar]) + 7 * bar), ('spells', 3 + sum(spells) + len(spells))]
stock = 0
for f in glob.glob(D + 'npc/*_i.txt'): stock = max(stock, (len(rd(f).strip().split('\n')) - 1) // 2)
R.append(('shop prices, biggest vendor (%d lines)' % stock, 4 + 4 * (stock + bag))); R.append(('one packet of a vendor\'s stock', const('NET_MESSAGE_MAX') + 4))
for i, t in quests.items():
    ob = re.findall(r'^objective=(.*)$', t, re.M)
    R.append(('quest ' + i, 19 + len(i) + len(key(t, 'name')) + len(key(t, 'reward_item')) + sum(len(o.split(',', 3)[-1]) + 7 for o in ob)))
    R.append(('description of ' + i, 5 + len(i) + len(key(t, 'description'))))
kids = {}                                                                          # on offer or ready, never both; and never a quest together with the one it requires, unless that one is repeatable
for i, t in quests.items(): kids.setdefault(key(t, 'requires'), []).append(i)
def most(i, n):
    t = quests[i]; own = len(i) + len(key(t, 'name')) + 6 if n in (key(t, 'giver'), key(t, 'turnin')) else 0; below = sum(most(k, n) for k in kids.get(i, []))
    return own + below if key(t, 'repeatable') == '1' else max(own, below)
R += [('quest list of ' + n, 6 + len(n) + sum(most(i, n) for i in kids.get('', []))) for n in {key(t, k) for t in quests.values() for k in ('giver', 'turnin')} if n]
R.sort(key=lambda r: -r[1]); bad = [r for r in R if r[1] > 1010]
for n, b in R[:12]: print(f'{b:6}  {n}')
print('all fine' if not bad else f'TOO LONG: {len(bad)}'); sys.exit(bool(bad))
