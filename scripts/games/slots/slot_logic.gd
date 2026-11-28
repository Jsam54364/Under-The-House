class_name SlotLogic
extends RefCounted
## Pure slot rules (no nodes): rolling a weighted grid and finding scoring patterns.
## grid[col][row] holds an index into config.symbols.

static var _placement_cache: Dictionary = {}


static func roll(config: SlotConfig, rng: RandomNumberGenerator, weight_mods: Dictionary = {}) -> Array:
	var weights: Array[float] = []
	var total := 0.0
	for s in config.symbols:
		var w := maxf(0.0, s.weight * float(weight_mods.get(s.id, 1.0)))
		weights.append(w)
		total += w
	var grid := []
	for c in config.columns:
		var col := []
		for r in config.rows:
			var roll_v := rng.randf() * total
			var pick := weights.size() - 1
			for i in weights.size():
				roll_v -= weights[i]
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


## Returns {lines: [{pattern, cells, symbol, value}], cursed: int, voided: bool}.
## Lines are sorted smallest value first so presentation builds to the biggest hit.
static func evaluate(config: SlotConfig, grid: Array) -> Dictionary:
	var cursed := 0
	for c in grid.size():
		for r in (grid[c] as Array).size():
			if config.symbols[grid[c][r]].cursed:
				cursed += 1
	var matches := []
	for p in config.patterns:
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
				matches.append({"pattern": p, "cells": cells, "symbol": sym,
					"value": config.symbols[sym].value * p.multiplier})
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
	return {"lines": lines, "cursed": cursed, "voided": cursed >= config.void_count}


static func _is_subset(a: Array, b: Array) -> bool:
	for x in a:
		if not b.has(x):
			return false
	return true


## Base payout for a bet before charms: sum of line values times the bet.
static func base_for(result: Dictionary, bet: int) -> float:
	var total := 0.0
	for l in result["lines"]:
		total += float(l["value"])
	return total * bet
