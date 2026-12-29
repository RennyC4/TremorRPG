"""data/itm files of the Duskmarch gear out of dusk_gear.md (the design tables). python make_dusk_items.py"""
import re, os
H = os.path.dirname(os.path.abspath(__file__)); D = H + '/../../../data/itm/'
def rd(n): return dict(re.findall(r'^(\w+)=(.*?)\s*$', open(D + n.lower().replace(' ', '') + '.txt', encoding='latin1').read(), re.M))
def wr(n, L): open(D + n.lower().replace(' ', '') + '.txt', 'w', encoding='latin1', newline='\n').write('\n'.join(L) + '\n'); print(n, end=', ')
T = open(H + '/dusk_gear.md').read(); TYPE = {'Sword': 'Slashing', 'Dagger': 'Piercing', 'Whip': None, 'Maul': None, 'Bow': 'Archery'}
def weapon(n, kind, lv, lo, hi, price, line, over={}):
    src = kind if kind in ('Whip', 'Maul') else None; A = rd(('Titan ' if src else 'Aether ') + kind); raw = open(D + ('titan' if src else 'aether') + kind.lower() + '.txt', encoding='latin1').read(); A.update(over)
    out = []; k = 0
    for l in raw.splitlines():
        m = re.match(r'(\w+)=(.*)', l)
        if m and m[1] != 'description':
            v = dict(price=price, name=n, attack_power_min=lo, attack_power_max=hi, required_level=lv, **over).get(m[1], m[2]); l = f'{m[1]}={v}'
        elif m:
            k += 1
            if k == 1: l = f'description=^2{n}^7'
            elif k == 2: l = 'description=' + line
            elif 'Power:' in l: l = re.sub(r'\d+ - \d+', f'{lo} - {hi}', l)
            elif 'Required' in l: l = re.sub(r'\d+\s*$', str(lv), l)
            elif 'Speed:' in l and 'attack_speed' in over: l = re.sub(r'\^7 [\d.]+s', f"^7 {over['attack_speed']}s", l)
            elif 'Stamina Use:' in l and 'attack_stamina' in over: l = re.sub(r'\d+\s*$', str(over['attack_stamina']), l)
            elif 'Length:' in l and 'attack_length' in over: l = re.sub(r'\d+\s*$', str(over['attack_length']), l)
        out.append(l)
    wr(n, out)
def armor(n, lv, a, price, line): wr(n, [f'price={price}', f'name={n}', f'armor={a}', f'required_level={lv}', f'description=^2{n}^7', 'description=' + line, f'description=^5Armor Power:^7 {a}', 'description=', f'description=^6Required Level:^7 {lv}'])
def shield(n, lv, b, price, line): wr(n, [f'price={price}', f'name={n}', f'block={b}', f'required_level={lv}', f'description=^2{n}^7', 'description=' + line, 'description=', f'description=^5Block:^7 {b}', 'description=', f'description=^6Required Level:^7 {lv}'])
EFF = {'gold': '% Gold from Monsters', 'melee': '% Melee Damage', 'ranged': '% Ranged Damage', 'spells': '% Spell Damage', 'health regeneration': '% Health Regeneration', 'mana regeneration': '% Mana Regeneration', 'stamina': '% Stamina Regeneration', 'defense': '% Less Damage Taken', 'experience': '% Experience'}
def jewel(n, lv, p, price, line): wr(n, [f'price={price}', f'name={n}', 'armor=0', f'required_level={lv}', f'description=^2{n}^7', 'description=' + line, 'description='] + [f'description=^5+{q}{EFF[e.strip()]}^7' for e, q in re.findall(r'([a-z ]+?) \+(\d+) %', p)] + ['description=', f'description=^6Required Level:^7 {lv}'])
for tier, lv, ps in (('Nightsteel', 80, 7000), ('Bloodforged', 95, 11000)):
    f = ps / float(rd('Aether Sword')['price'])
    for n, p, line in re.findall(rf'^\| ({tier} \w+) \| ([^|]+?) \| ([^|]+?) \|', T, re.M):
        k = n.split()[1]; src = ('Titan ' if k in ('Whip', 'Maul') else 'Aether ') + k; g = f * (float(rd('Aether Sword')['price']) / float(rd('Titan Sword')['price']) if k in ('Whip', 'Maul') else 1); pr = round(float(rd(src)['price']) * g / 100) * 100
        if ' - ' in p: weapon(n, k, lv, *p.split(' - '), pr, line)
        elif 'block' in p: shield(n, lv, p.split()[1], pr, line)
        else: armor(n, lv, p.split()[1], pr, line)
V = {'necklace': 13000, 'ring': 13000, 'cape': 14000, 'gloves': 17000, 'helmet': 24000, 'shield': 12000, 'maul': 17000, 'sword': 17000, 'dagger': 14000, 'whip': 17000}
for n, slot, lv, p, _, _, line in re.findall(r'^\| ([A-Z][^|]+?) \| (\w+) \| (\d+) \| ([^|]+?) \| ([^|]*?) \| ([^|]+?) \| ([^|]+?) \|', T, re.M):
    lv = int(lv); pr = {5: 60, 36: 3200}.get(lv, round(V[slot] * (lv / 90) ** 2 / 100) * 100)
    if slot in ('necklace', 'ring'): jewel(n, lv, p, pr, line)
    elif slot == 'shield': shield(n, lv, p.split()[1], pr, line)
    elif slot in ('cape', 'gloves', 'helmet'): armor(n, lv, p.split()[1], pr, line)
    else:
        lo, hi = re.match(r'(\d+) - (\d+)', p).groups(); o = {}
        for key, rx in (('attack_speed', r', ([\d.]+) s\b'), ('attack_stamina', r'(\d+) stamina'), ('attack_length', r'length (\d+)')): m = re.search(rx, p); m and o.__setitem__(key, ('0' + m[1] if m[1][0] == '.' else m[1]))
        weapon(n, slot.capitalize(), lv, lo, hi, pr, line, o)
