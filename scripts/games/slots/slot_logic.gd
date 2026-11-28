class_name SlotLogic
extends RefCounted
## Pure slot rules (no nodes): effective symbol values/chances and pattern multipliers
## after run modifiers, rolling a weighted grid, and finding scoring patterns.
## grid[col][row] holds an index into config.symbols.
##
## Modifiers (CharmSystem.slot_mods(): the run's mods plus every charm):
##   value:     {symbol_id: +int}     added to a symbol's value
##   value_set: {symbol_id: int}      replaces a symbol's base value
##   chance:    {symbol_id: x float}  multiplies a symbol's weight (0 = never lands)
##   pattern:   {pattern_id: +float}  added to a pattern's multiplier
##   luck:      float                 shifts weight toward rarer symbols, away from curses
##   no_void:   bool                  cursed symbols never void the spin

const RARITY := [
	{"name": "COMMON", "min": 17.0, "color": Color(0.72, 0.7, 0.62)},
	{"name": "UNCOMMON", "min": 12.0, "color": Color(0.45, 0.95, 0.45)},
	{"name": "RARE", "min": 8.0, "color": Color(0.4, 0.8, 1.0)},
	{"name": "LEGENDARY", "min": 0.0, "color": Color(1.0, 0.62, 0.15)},
]
const CURSED_COLOR := Color(0.8, 0.35, 1.0)

static var _placement_cache: Dictionary = {}


static func empty_mods() -> Dictionary:
	return {"value": {}, "chance": {}, "pattern": {}, "luck": 0.0, "value_set": {}, "no_void": false}


static func values(config: SlotConfig, mods: Dictionary) -> Array[float]:
	var out: Array[float] = []
	var add: Dictionary = mods.get("value", {})
	var set_to: Dictionary = mods.get("value_set", {})
	for s in config.symbols:
		var base := int(set_to.get(String(s.id), s.value))
		out.append(0.0 if s.cursed else float(base + int(add.get(String(s.id), 0))))
	return out


static func weights(config: SlotConfig, mods: Dictionary) -> Array[float]:
	var chance: Dictionary = mods.get("chance", {})
	var luck := float(mods.get("luck", 0.0))
	# Rank symbols by base weight: 0 = most common. Luck favours higher ranks.
	var order := range(config.symbols.size())
	order.sort_custom(func(a, b): return config.symbols[a].weight > config.symbols[b].weight)
	var rank := {}
	var r := 0
	for i in order:
		if not config.symbols[i].cursed:
			rank[i] = r
			r += 1
	var out: Array[float] = []
	for i in config.symbols.size():
		var s := config.symbols[i]
		var w := s.weight * float(chance.get(String(s.id), 1.0))
		if s.cursed:
			w *= maxf(0.2, 1.0 - luck * 0.15)
		else:
			w *= 1.0 + luck * 0.12 * rank.get(i, 0)
		out.append(maxf(0.0, w))
	return out


static func chances(config: SlotConfig, mods: Dictionary) -> Array[float]:
	var w := weights(config, mods)
	var total := 0.0
	for x in w:
		total += x
	var out: Array[float] = []
	for x in w:
		out.append(100.0 * x / maxf(total, 0.0001))
	return out


static func multipliers(config: SlotConfig, mods: Dictionary) -> Dictionary:
	var add: Dictionary = mods.get("pattern", {})
	var out := {}
	for p in config.patterns:
		out[p.id] = p.multiplier + float(add.get(String(p.id), 0.0))
	return out


static func rarity(chance_pct: float, cursed: bool) -> Dictionary:
	if cursed:
		return {"name": "CURSED", "color": CURSED_COLOR}
	for t in RARITY:
		if chance_pct >= t["min"]:
			return t
	return RARITY[RARITY.size() - 1]


static func roll(config: SlotConfig, rng: RandomNumberGenerator, w: Array = []) -> Array:
	if w.is_empty():
		for s in config.symbols:
			w.append(s.weight)
	var total := 0.0
	for x in w:
		total += x
	var grid := []
	for c in config.columns:
		var col := []
		for r in config.rows:
			var roll_v := rng.randf() * total
			var pick := w.size() - 1
			for i in w.size():
				roll_v -= w[i]
				if roll_v < 0.0:
					pick = i
					break
			col.append(pick)
		grid.append(col)
	return grid


static func placements(p: PatternData, cols: int, rows: int) -> Array:
	var key := "%s:%d:%d" % [p.resource_path if p.resource_path != "" else str(p.get_instance_id()), cols, rows]
	if _placement_cache.has(key):
		return _placement_cache[key]
	var out := []
	if p.full_grid:
		var all: Array[Vector2i] = []
		for c in cols:
			for r in rows:
				all.append(Vector2i(c, r))
		out.append(all)
	elif not p.shape.is_empty():
		var w := 0
		var h := 0
		for v in p.shape:
			w = maxi(w, v.x + 1)
			h = maxi(h, v.y + 1)
		for ox in range(cols - w + 1):
			for oy in range(rows - h + 1):
				var cells: Array[Vector2i] = []
				for v in p.shape:
					cells.append(Vector2i(v.x + ox, v.y + oy))
				out.append(cells)
	_placement_cache[key] = out
	return out


## Returns {lines: [{pattern, cells, symbol, value, sym_value, mult}], cursed, voided}.
## `vals` (per symbol) and `mults` (per pattern id) default to the base data.
## Lines are sorted smallest value first so presentation builds to the biggest hit.
static func evaluate(config: SlotConfig, grid: Array, vals: Array = [], mults: Dictionary = {}, no_void := false) -> Dictionary:
	if vals.is_empty():
		vals = values(config, {})
	var cursed := 0
	for c in grid.size():
		for r in (grid[c] as Array).size():
			if config.symbols[grid[c][r]].cursed:
				cursed += 1
	var matches := []
	for p in config.patterns:
		var mult: float = mults.get(p.id, p.multiplier)
		for cells in placements(p, grid.size(), (grid[0] as Array).size()):
			var first: Vector2i = cells[0]
			var sym: int = grid[first.x][first.y]
			if config.symbols[sym].cursed:
				continue
			var ok := true
			for cell in cells:
				if grid[cell.x][cell.y] != sym:
					ok = false
					break
			if ok:
				matches.append({"pattern": p, "cells": cells, "symbol": sym, "sym_value": float(vals[sym]),
					"mult": mult, "value": float(vals[sym]) * mult})
	var lines := []
	for m in matches:
		var hidden := false
		for o in matches:
			if o == m or not (o["pattern"] as PatternData).exclusive or o["symbol"] != m["symbol"]:
				continue
			if (o["cells"] as Array).size() > (m["cells"] as Array).size() and _is_subset(m["cells"], o["cells"]):
				hidden = true
				break
		if not hidden:
			lines.append(m)
	lines.sort_custom(func(a, b): return a["value"] < b["value"])
	return {"lines": lines, "cursed": cursed, "voided": cursed >= config.void_count and not no_void}


static func _is_subset(a: Array, b: Array) -> bool:
	for x in a:
		if not b.has(x):
			return false
	return true


## Base payout before charms: the sum of line values.
static func base_for(result: Dictionary) -> float:
	var total := 0.0
	for l in result["lines"]:
		total += float(l["value"])
	return total
