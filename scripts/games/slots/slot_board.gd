class_name SlotBoard
extends Node2D
## The slot machine's two glowing paytable boards, drawn into 128x168 SubViewports:
##   SYMBOLS:  each symbol, what it pays, its chance to land and its rarity
##   PATTERNS: each pattern's shape on a mini 5x3 grid and its multiplier
## They read the live values (after run modifiers) and flash whatever just scored.

enum Kind { SYMBOLS, PATTERNS }

const W := 128
const H := 168
const AMBER := Color(1.0, 0.7, 0.22)
const AMBER_DIM := Color(0.42, 0.25, 0.07)
const BG := Color(0.03, 0.018, 0.012)

var kind: Kind = Kind.SYMBOLS
var machine: SlotMachine
var atlas: Texture2D
var font: Font
var _flash: Dictionary = {}   # symbol index or pattern id -> remaining seconds
var _time := 0.0
var _dirty := true


func setup(k: Kind, m: SlotMachine, tex: Texture2D) -> void:
	kind = k
	machine = m
	atlas = tex
	font = load("res://assets/fonts/debtor.ttf")
	EventBus.slot_mods_changed.connect(func() -> void: _dirty = true)


func flash(key: Variant, seconds := 1.4) -> void:
	_flash[key] = seconds


## Boards only re-render when something changes (a flash, new values), to save the
## phone a few draw calls every frame.
func _process(delta: float) -> void:
	_time += delta
	var flashing := not _flash.is_empty()
	for k in _flash.keys():
		_flash[k] -= delta
		if _flash[k] <= 0.0:
			_flash.erase(k)
	if flashing or _dirty:
		_dirty = flashing
		queue_redraw()
		var vp := get_viewport() as SubViewport
		if vp:
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _draw() -> void:
	draw_rect(Rect2(0, 0, W, H), BG)
	for y in range(0, H, 4):
		draw_line(Vector2(0, y), Vector2(W, y), Color(0.07, 0.035, 0.02), 1.0)
	if machine == null:
		return
	if kind == Kind.SYMBOLS:
		_draw_symbols()
	else:
		_draw_patterns()


func _draw_symbols() -> void:
	var cfg := machine.config
	var vals := machine.eff_values
	var ch := machine.eff_chances
	_center("SYMBOLS", 9, AMBER)
	var luck := float(GameState.slot_mods.get("luck", 0.0))
	if luck != 0.0:
		_text("LUCK %+d" % int(luck), Vector2(W - 3 - _w("LUCK %+d" % int(luck)), 9), Color(0.45, 0.95, 0.45))
	_text("PAYS", Vector2(28, 19), AMBER_DIM)
	_text("CHANCE", Vector2(W - 3 - _w("CHANCE"), 19), AMBER_DIM)
	draw_line(Vector2(3, 21), Vector2(W - 3, 21), AMBER_DIM, 1.0)
	# Sort by value so the board reads cheapest to richest, the curse last.
	var order := range(cfg.symbols.size())
	order.sort_custom(func(a, b):
		if cfg.symbols[a].cursed != cfg.symbols[b].cursed:
			return cfg.symbols[b].cursed
		return vals[a] < vals[b] or (vals[a] == vals[b] and a < b))
	var y := 23.0
	for i in order:
		var s := cfg.symbols[i]
		var lit := _flash.has(i) and int(_time * 10.0) % 2 == 0
		if lit:
			draw_rect(Rect2(1, y - 1, W - 2, 19), Color(s.color, 0.28))
		draw_texture_rect_region(atlas, Rect2(3, y - 1, 20, 20), Rect2(s.atlas_index * 20, 0, 20, 20))
		var rar := SlotLogic.rarity(ch[i], s.cursed)
		if s.cursed:
			_text("VOID", Vector2(28, y + 13), SlotLogic.CURSED_COLOR, 20)
		else:
			var v := Fmt.coins(int(vals[i]))
			_text(v, Vector2(28, y + 13), AMBER, 20)
			_text("¢", Vector2(28 + _w(v, 20) + 1, y + 13), AMBER_DIM)
		var pct := "%.1f%%" % ch[i] if ch[i] < 10.0 else "%d%%" % int(round(ch[i]))
		_text(pct, Vector2(W - 3 - _w(pct), y + 8), AMBER)
		_text(rar["name"], Vector2(W - 3 - _w(rar["name"]), y + 16), rar["color"])
		y += 18.0


func _draw_patterns() -> void:
	var cfg := machine.config
	var mults := machine.eff_mults
	_center("PATTERNS", 9, AMBER)
	draw_line(Vector2(3, 13), Vector2(W - 3, 13), AMBER_DIM, 1.0)
	var col_w := 64.0
	var row_h := 25.5
	for i in cfg.patterns.size():
		var p := cfg.patterns[i]
		var x := 2.0 + (i % 2) * col_w
		var y := 15.0 + int(i / 2) * row_h
		var lit := _flash.has(p.id) and int(_time * 10.0) % 2 == 0
		if lit:
			draw_rect(Rect2(x - 1, y, col_w - 2, row_h - 1), Color(1, 0.8, 0.3, 0.25))
		_mini_grid(p, Vector2(x + 1, y + 2), lit)
		var m := "×" + _num(float(mults.get(p.id, p.multiplier)))
		_text(m, Vector2(x + 24, y + 13), AMBER, 20 if m.length() <= 3 else 10)
		_text(p.display_name, Vector2(x + 1, y + 23), AMBER_DIM if not lit else AMBER)


func _mini_grid(p: PatternData, pos: Vector2, lit: bool) -> void:
	var cells := {}
	if p.full_grid:
		for c in 5:
			for r in 3:
				cells[Vector2i(c, r)] = true
	else:
		for v in p.shape:
			cells[v] = true
	for c in 5:
		for r in 3:
			var on := cells.has(Vector2i(c, r))
			var col := (Color(1.0, 0.9, 0.5) if lit else AMBER) if on else Color(0.16, 0.09, 0.04)
			draw_rect(Rect2(pos.x + c * 4, pos.y + r * 4, 3, 3), col)


func _num(f: float) -> String:
	return str(int(round(f))) if is_equal_approx(f, round(f)) else "%.1f" % f


func _text(s: String, pos: Vector2, col: Color, size := 10) -> void:
	draw_string(font, pos.round(), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _w(s: String, size := 10) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _center(s: String, y: float, col: Color, size := 10) -> void:
	_text(s, Vector2(round((W - _w(s, size)) / 2.0), y), col, size)
