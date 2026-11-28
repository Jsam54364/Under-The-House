class_name SlotBoard
extends Node2D
## The slot machine's two glowing paytable boards, drawn into 256x352 SubViewports:
##   SYMBOLS:  each symbol, what it pays, its chance to land and its rarity
##   PATTERNS: each pattern's shape on a mini 5x3 grid and its multiplier
## They read the live values (after run modifiers) and flash whatever just scored.

enum Kind { SYMBOLS, PATTERNS }

const W := 256
const H := 352
const AMBER := Color(1.0, 0.72, 0.22)
const AMBER_DIM := Color(0.55, 0.34, 0.1)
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
	font = load("res://assets/fonts/debtor_bold.ttf")
	EventBus.slot_mods_changed.connect(func() -> void: _dirty = true)
	EventBus.charms_changed.connect(func() -> void: _dirty = true)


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
		draw_line(Vector2(0, y), Vector2(W, y), Color(0.07, 0.035, 0.02), 2.0)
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
	_center("SYMBOLS", 30, AMBER, 40)
	var luck := float(machine.eff_luck)
	if luck != 0.0:
		_text("LUCK %+d" % int(luck), Vector2(8, 46), Color(0.45, 0.95, 0.45), 20)
	draw_line(Vector2(6, 38), Vector2(W - 6, 38), AMBER_DIM, 2.0)
	# Sort by value so the board reads cheapest to richest, the curse last.
	var order := range(cfg.symbols.size())
	order.sort_custom(func(a, b):
		if cfg.symbols[a].cursed != cfg.symbols[b].cursed:
			return cfg.symbols[b].cursed
		return vals[a] < vals[b] or (vals[a] == vals[b] and a < b))
	var y := 40.0 + (8 if luck == 0.0 else 12)
	for i in order:
		var s := cfg.symbols[i]
		if _flash.has(i) and int(_time * 10.0) % 2 == 0:
			draw_rect(Rect2(2, y - 2, W - 4, 38), Color(s.color, 0.3))
		draw_texture_rect_region(atlas, Rect2(6, y - 2, 40, 40), Rect2(s.atlas_index * 20, 0, 20, 20))
		var rar := SlotLogic.rarity(ch[i], s.cursed)
		if s.cursed:
			_text("VOID", Vector2(54, y + 30), SlotLogic.CURSED_COLOR, 40)
		else:
			var v := Fmt.coins(int(vals[i]))
			_text(v, Vector2(54, y + 30), AMBER, 40)
			_text("¢", Vector2(56 + _w(v, 40), y + 30), AMBER_DIM, 20)
		var pct := "%.1f%%" % ch[i]
		_text(pct, Vector2(W - 8 - _w(pct, 20), y + 15), AMBER, 20)
		_text(rar["name"], Vector2(W - 8 - _w(rar["name"], 20), y + 33), rar["color"], 20)
		y += 37.0


func _draw_patterns() -> void:
	var cfg := machine.config
	var mults := machine.eff_mults
	_center("PATTERNS", 30, AMBER, 40)
	draw_line(Vector2(6, 38), Vector2(W - 6, 38), AMBER_DIM, 2.0)
	var col_w := 127.0
	var row_h := 51.5
	for i in cfg.patterns.size():
		var p := cfg.patterns[i]
		var x := 4.0 + (i % 2) * col_w
		var y := 42.0 + int(i / 2) * row_h
		var lit := _flash.has(p.id) and int(_time * 10.0) % 2 == 0
		if lit:
			draw_rect(Rect2(x - 2, y, col_w - 2, row_h - 2), Color(1, 0.8, 0.3, 0.28))
		_mini_grid(p, Vector2(x + 2, y + 4), lit)
		var m := "×" + _num(float(mults.get(p.id, p.multiplier)))
		_text(m, Vector2(x + 46, y + 28), Color(1.0, 0.9, 0.5) if lit else AMBER, 40 if m.length() <= 3 else 20)
		_text(p.display_name, Vector2(x + 2, y + 47), AMBER if lit else AMBER_DIM, 20)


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
			draw_rect(Rect2(pos.x + c * 8, pos.y + r * 8, 7, 7), col)


func _num(f: float) -> String:
	return str(int(round(f))) if is_equal_approx(f, round(f)) else "%.1f" % f


func _text(s: String, pos: Vector2, col: Color, size := 10) -> void:
	draw_string(font, pos.round(), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _w(s: String, size := 10) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _center(s: String, y: float, col: Color, size := 10) -> void:
	_text(s, Vector2(round((W - _w(s, size)) / 2.0), y), col, size)
