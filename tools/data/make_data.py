"""Writes the starter .tres data (symbols, patterns, slot config, run config).
Hand-editing the .tres files in Godot later is fine; this is only the first draft."""
import os
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

SYMBOLS = [  # id, name, value, weight, atlas, color, cursed, description
    ("lemon", "Lemon", 2, 20, 0, "Color(1, 0.86, 0.2, 1)", False, "Sour and everywhere."),
    ("cherry", "Cherry", 2, 20, 1, "Color(0.95, 0.2, 0.2, 1)", False, "Two on a stem. Always two."),
    ("bell", "Bell", 3, 15, 2, "Color(1, 0.75, 0.25, 1)", False, "It rang for someone else."),
    ("horseshoe", "Horseshoe", 4, 15, 3, "Color(0.7, 0.72, 0.78, 1)", False, "Nailed upside down. Luck drains out."),
    ("diamond", "Diamond", 5, 11, 4, "Color(0.45, 0.9, 1, 1)", False, "Glass, probably."),
    ("key", "Key", 6, 11, 7, "Color(1, 0.8, 0.3, 1)", False, "Opens something. Not the door."),
    ("seven", "Seven", 8, 7, 5, "Color(1, 0.3, 0.25, 1)", False, "The House's favourite number."),
    ("eye", "The Eye", 0, 5, 6, "Color(0.75, 0.3, 0.95, 1)", True, "Cursed. Three of them and the spin is void."),
]
PATTERNS = [  # id, name, shape, mult, full_grid, exclusive
    ("trio", "TRIO", [(0, 0), (1, 0), (2, 0)], 1.0, False, True),
    ("quad", "QUAD", [(0, 0), (1, 0), (2, 0), (3, 0)], 2.0, False, True),
    ("row", "FULL ROW", [(i, 0) for i in range(5)], 3.0, False, True),
    ("pillar", "PILLAR", [(0, 0), (0, 1), (0, 2)], 2.0, False, True),
    ("fall", "FALL", [(0, 0), (1, 1), (2, 2)], 2.0, False, True),
    ("rise", "RISE", [(0, 2), (1, 1), (2, 0)], 2.0, False, True),
    ("fang", "FANG", [(0, 0), (1, 1), (2, 2), (3, 1), (4, 0)], 4.0, False, True),
    ("crown", "CROWN", [(0, 2), (1, 1), (2, 0), (3, 1), (4, 2)], 4.0, False, True),
    ("grin", "GRIN", [(i, 2) for i in range(5)] + [(0, 1), (4, 1)], 7.0, False, True),
    ("scowl", "SCOWL", [(i, 0) for i in range(5)] + [(0, 1), (4, 1)], 7.0, False, True),
    ("pit", "THE PIT", [(1, 0), (2, 0), (3, 0), (1, 1), (3, 1), (1, 2), (2, 2), (3, 2)], 8.0, False, True),
    ("jackpot", "JACKPOT", [], 10.0, True, False),
]

def w(path, text):
    p = os.path.join(ROOT, path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w").write(text)

for sid, name, val, wt, atlas, col, cursed, desc in SYMBOLS:
    w(f"data/symbols/{sid}.tres", f'''[gd_resource type="Resource" script_class="SymbolData" format=3]

[ext_resource type="Script" path="res://scripts/resources/symbol_data.gd" id="1"]

[resource]
script = ExtResource("1")
id = &"{sid}"
display_name = "{name}"
value = {val}
weight = {float(wt)}
atlas_index = {atlas}
color = {col}
cursed = {"true" if cursed else "false"}
description = "{desc}"
''')

for pid, name, shape, mult, full, excl in PATTERNS:
    sh = ", ".join(f"Vector2i({x}, {y})" for x, y in shape)
    w(f"data/patterns/{pid}.tres", f'''[gd_resource type="Resource" script_class="PatternData" format=3]

[ext_resource type="Script" path="res://scripts/resources/pattern_data.gd" id="1"]

[resource]
script = ExtResource("1")
id = &"{pid}"
display_name = "{name}"
shape = Array[Vector2i]([{sh}])
multiplier = {float(mult)}
full_grid = {"true" if full else "false"}
exclusive = {"true" if excl else "false"}
''')

ext = ['[ext_resource type="Script" path="res://scripts/resources/slot_config.gd" id="1"]',
       '[ext_resource type="Script" path="res://scripts/resources/symbol_data.gd" id="2"]',
       '[ext_resource type="Script" path="res://scripts/resources/pattern_data.gd" id="3"]']
sym_ids, pat_ids = [], []
for i, s in enumerate(SYMBOLS):
    ext.append(f'[ext_resource type="Resource" path="res://data/symbols/{s[0]}.tres" id="s{i}"]')
    sym_ids.append(f'ExtResource("s{i}")')
for i, p in enumerate(PATTERNS):
    ext.append(f'[ext_resource type="Resource" path="res://data/patterns/{p[0]}.tres" id="p{i}"]')
    pat_ids.append(f'ExtResource("p{i}")')
w("data/slots/slot_config.tres", '[gd_resource type="Resource" script_class="SlotConfig" format=3]\n\n' + "\n".join(ext) + f'''

[resource]
script = ExtResource("1")
columns = 5
rows = 3
symbols = Array[ExtResource("2")]([{", ".join(sym_ids)}])
patterns = Array[ExtResource("3")]([{", ".join(pat_ids)}])
void_count = 3
''')

import json
import sys
sys.path.insert(0, os.path.dirname(__file__))
from charm_table import CHARMS


def gd_value(v):
    """Python value -> Godot text resource literal."""
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, dict):
        return "{" + ", ".join(f"{json.dumps(k, ensure_ascii=False)}: {gd_value(x)}" for k, x in v.items()) + "}"
    raise TypeError(v)


for i, (cid, name, rarity, price, model, params, trigger, desc, flavor) in enumerate(CHARMS):
    w(f"data/charms/{cid}.tres", f'''[gd_resource type="Resource" script_class="CharmData" format=3]

[ext_resource type="Script" path="res://scripts/resources/charm_data.gd" id="1"]

[resource]
script = ExtResource("1")
id = &"{cid}"
display_name = {json.dumps(name, ensure_ascii=False)}
description = {json.dumps(desc, ensure_ascii=False)}
flavor = {json.dumps(flavor, ensure_ascii=False)}
rarity = {rarity}
price = {price}
atlas_index = {i}
params = {gd_value(params)}
trigger = &"{trigger}"
''')
ext = ['[ext_resource type="Script" path="res://scripts/resources/charm_pool.gd" id="1"]',
       '[ext_resource type="Script" path="res://scripts/resources/charm_data.gd" id="2"]']
refs = []
for i, c in enumerate(CHARMS):
    ext.append(f'[ext_resource type="Resource" path="res://data/charms/{c[0]}.tres" id="c{i}"]')
    refs.append(f'ExtResource("c{i}")')
w("data/charms/charm_pool.tres", '[gd_resource type="Resource" script_class="CharmPool" format=3]\n\n' + "\n".join(ext) + f'''

[resource]
script = ExtResource("1")
charms = Array[ExtResource("2")]([{", ".join(refs)}])
''')

w("data/run_config.tres", '''[gd_resource type="Resource" script_class="RunConfig" format=3]

[ext_resource type="Script" path="res://scripts/resources/run_config.gd" id="1"]

[resource]
script = ExtResource("1")
starting_coins = 20
starting_tickets = 0
spins_full = 7
spins_short = 3
tickets_full = 1
tickets_short = 2
cost_full = Array[int]([3, 4, 6, 8, 11, 15, 20, 27, 36, 48])
cost_short = Array[int]([1, 2, 3, 4, 6, 8, 11, 15, 20, 27])
rounds_per_deadline = 3
targets = Array[int]([15, 28, 48, 75, 110, 150, 210, 300, 420, 600])
endless_growth = 1.5
interest_rate = 0.1
tickets_per_round = 0
tickets_per_deadline = 4
early_pay_tickets_per_round = 2
charity_coins = 3
charity_debt_mult = 2.0
shop_slots = 4
rack_size = 8
reroll_base = 1
''')
print("data written")
