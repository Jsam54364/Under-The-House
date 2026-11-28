class_name SlotScreen
extends Node2D
## The slot machine's CRT, drawn into a 384x256 SubViewport: five reel strips that
## scroll, slow down and thunk to a stop one by one, then winning lines blink in turn
## with their payouts, and the win total rolls up. At the start of a round it shows the
## two spin packages instead (FULL or SHORT) until one is bought.

signal reel_stopped(col: int)
signal all_stopped
signal reel_ticked

const W := 384
const H := 256
const CELL := 52
const SYM := 40
const COLS := 5
const ROWS := 3
const X0 := 62
const Y0 := 42
const AMBER := Color(1.0, 0.7, 0.22)
const AMBER_DIM := Color(0.42, 0.25, 0.07)
const BG := Color(0.035, 0.02, 0.015)

var atlas: Texture2D
var config: SlotConfig
var font: Font

var grid: Array = []                 # final [col][row] symbol indices
var _strips: Array = []              # per column: Array of symbol indices
var _pos: Array[float] = []          # per column scroll position in cells
var _from: Array[float] = []
var _target: Array[float] = []
var _start: Array[float] = []
var _dur: Array[float] = []
var _spinning: Array[bool] = []
var _last_cell: Array[int] = []
var _time := 0.0
var _spin_time := 0.0

var hand := 0
var round_text := ""
## Spin packages on offer ([] when spins are already bought), see GameState.spin_offers().
var offers: Array = []
var plays := 0
var plays_max := 7
var win_shown := 0.0
var message := "PULL THE LEVER"
var message_color := AMBER
var highlight_cells: Array = []      # Array[Vector2i]
var highlight_color := Color.WHITE
var highlight_label := ""
var dim_others := false
var cursed_pulse := false
var void_flash := 0.0
var idle_attract := true


func setup(cfg: SlotConfig, tex: Texture2D) -> void:
	config = cfg
	atlas = tex
	font = load("res://assets/fonts/debtor_bold.ttf")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	grid = SlotLogic.roll(config, rng)
	_strips.clear()
	_pos.clear()
	for c in COLS:
		var col: Array = (grid[c] as Array).duplicate()
		col.reverse()  # strips run bottom row first
		_strips.append(col)
		_pos.append(0.0)
		_from.append(0.0)
		_target.append(0.0)
		_start.append(0.0)
		_dur.append(0.0)
		_spinning.append(false)
		_last_cell.append(0)


func spinning() -> bool:
	return _spinning.has(true)


## Start all reels; they land on `final_grid` in order, left to right.
func spin(final_grid: Array, rng: RandomNumberGenerator) -> void:
	grid = final_grid
	highlight_cells = []
	dim_others = false
	cursed_pulse = false
	highlight_label = ""
	win_shown = 0.0
	message = ""
	idle_attract = false
	_spin_time = 0.0
	var weights: Array = []
	for s in config.symbols:
		weights.append(s.weight)
	for c in COLS:
		# Keep the currently visible symbols on top, then random filler, then the result.
		var current: Array = _visible(c)
		var spins := 14 + c * 5
		var strip := []
		for r in ROWS:
			strip.append(current[r])
		for i in spins:
			strip.append(_weighted(rng, weights))
		for r in range(ROWS - 1, -1, -1):
			strip.append(final_grid[c][r])
		_strips[c] = strip
		_pos[c] = 0.0
		_from[c] = 0.0
		_target[c] = float(strip.size() - ROWS)
		_start[c] = 0.0
		_dur[c] = 0.75 + c * 0.32
		_spinning[c] = true
		_last_cell[c] = 0


func _weighted(rng: RandomNumberGenerator, weights: Array) -> int:
	var total := 0.0
	for w in weights:
		total += w
	var roll := rng.randf() * total
	for i in weights.size():
		roll -= weights[i]
		if roll < 0.0:
			return i
	return 0


func _visible(c: int) -> Array:
	var strip: Array = _strips[c]
	var base := int(floor(_pos[c]))
	var out := []
	for r in ROWS:
		out.append(strip[clampi(base + r, 0, strip.size() - 1)])
	return out


func _process(delta: float) -> void:
	_time += delta
	if spinning():
		_spin_time += delta
		var all_done := true
		for c in COLS:
			if not _spinning[c]:
				continue
			var t := clampf(_spin_time / _dur[c], 0.0, 1.0)
			# Fast start, long ease-out, then a small overshoot and settle.
			var e := 1.0 - pow(1.0 - t, 3.0)
			var over := 0.0
			if t > 0.9:
				over = -sin((t - 0.9) / 0.1 * PI) * 0.22
			_pos[c] = lerpf(_from[c], _target[c], e) + over
			var cell := int(floor(_pos[c]))
			if cell != _last_cell[c]:
				_last_cell[c] = cell
				reel_ticked.emit()
			if t >= 1.0:
				_spinning[c] = false
				_pos[c] = _target[c]
				reel_stopped.emit(c)
			else:
				all_done = false
		if all_done:
			all_stopped.emit()
	if void_flash > 0.0:
		void_flash = maxf(0.0, void_flash - delta * 1.5)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, W, H), BG)
	# Faint phosphor grid.
	for y in range(0, H, 4):
		draw_line(Vector2(0, y), Vector2(W, y), Color(0.08, 0.04, 0.02), 2.0)
	# Header: coins in hand and the round.
	_text("HAND %s¢" % Fmt.coins(hand), Vector2(12, 30), AMBER, 20)
	_text(round_text, Vector2(W - 12 - _width(round_text, 20), 30), AMBER_DIM, 20)
	if not offers.is_empty():
		_draw_offers()
		return
	# Footer: spins left as lamps, and the last win.
	_text("SPINS", Vector2(12, H - 8), AMBER_DIM, 20)
	var lamp_w := mini(14, int(170.0 / maxf(1.0, plays_max)))
	for i in plays_max:
		draw_rect(Rect2(92 + i * lamp_w, H - 22, lamp_w - 4, 14), AMBER if i < plays else Color(0.18, 0.1, 0.04))
	var win_txt := "WIN %s¢" % Fmt.coins(int(round(win_shown)))
	_text(win_txt, Vector2(W - 12 - _width(win_txt, 20), H - 8), AMBER if win_shown > 0 else AMBER_DIM, 20)
	# Reel frames.
	var frame := Rect2(X0 - 5, Y0 - 5, COLS * CELL + 10, ROWS * CELL + 10)
	draw_rect(frame, AMBER_DIM, false, 2.0)
	for c in COLS:
		var x := X0 + c * CELL
		draw_rect(Rect2(x, Y0, CELL - 2, ROWS * CELL), Color(0.08, 0.05, 0.035))
		_draw_reel(c, x)
	for c in range(1, COLS):
		draw_line(Vector2(X0 + c * CELL - 1, Y0), Vector2(X0 + c * CELL - 1, Y0 + ROWS * CELL), Color(0, 0, 0), 2.0)
	# Pay-line markers on the sides.
	for r in ROWS:
		var y := Y0 + r * CELL + CELL / 2
		draw_rect(Rect2(X0 - 18, y - 4, 8, 8), AMBER_DIM)
		draw_rect(Rect2(X0 + COLS * CELL + 10, y - 4, 8, 8), AMBER_DIM)
	_draw_highlight()
	# Message line.
	var msg := message
	if idle_attract and int(_time * 1.5) % 2 == 0:
		msg = "PULL THE LEVER"
	elif idle_attract:
		msg = ""
	if msg != "":
		_text(msg, Vector2((W - _width(msg, 20)) / 2, H - 32), message_color, 20)
	if void_flash > 0.0:
		draw_rect(Rect2(0, 0, W, H), Color(0.6, 0.0, 0.25, void_flash * 0.45))


## Round start: the two packages side by side, pointing down at their buttons.
func _draw_offers() -> void:
	var title := "BUY YOUR SPINS"
	var blink := int(_time * 2.0) % 2 == 0
	_text(title, Vector2((W - _width(title, 20)) / 2, 60), AMBER if blink else AMBER_DIM, 20)
	var pw := 172.0
	var gap := 8.0
	var x0 := (W - pw * 2 - gap) / 2.0
	for i in offers.size():
		var o: Dictionary = offers[i]
		var r := Rect2(x0 + i * (pw + gap), 70, pw, 150)
		var ok: bool = o["affordable"]
		var edge := AMBER if ok else Color(0.55, 0.18, 0.1)
		draw_rect(r, Color(0.07, 0.04, 0.02))
		draw_rect(r, edge, false, 2.0)
		var kind_t: String = String(o["kind"]).to_upper()
		_text(kind_t, Vector2(r.position.x + (pw - _width(kind_t, 40)) / 2, r.position.y + 36), edge, 40)
		var sp := "%d SPINS" % int(o["spins"])
		_text(sp, Vector2(r.position.x + (pw - _width(sp, 20)) / 2, r.position.y + 62), AMBER, 20)
		var cost := "%s¢" % Fmt.coins(int(o["cost"]))
		_text(cost, Vector2(r.position.x + (pw - _width(cost, 40)) / 2, r.position.y + 108),
			Color(1.0, 0.9, 0.6) if ok else Color(1.0, 0.35, 0.25), 40)
		var tk := "+%d ¤" % int(o["tickets"])
		_text(tk, Vector2(r.position.x + (pw - _width(tk, 20)) / 2, r.position.y + 138), Color(0.75, 0.95, 0.3), 20)
	var hint := "▼ PRESS FULL OR SHORT ▼"
	_text(hint, Vector2((W - _width(hint, 20)) / 2, H - 14), AMBER if not blink else AMBER_DIM, 20)


func _draw_reel(c: int, x: float) -> void:
	var strip: Array = _strips[c]
	var p := _pos[c]
	var base := int(floor(p))
	var frac := p - base
	var blur := _spinning[c] and (_spin_time / _dur[c]) < 0.8
	for r in range(-1, ROWS + 1):
		var idx := base + r
		# Symbols scroll downward: later strip entries appear from the top.
		var y := Y0 + (ROWS - 1 - r) * CELL + frac * CELL
		if idx < 0 or idx >= strip.size():
			continue
		if y < Y0 - CELL or y > Y0 + ROWS * CELL:
			continue
		var sym: int = strip[idx]
		var off := (CELL - 2 - SYM) / 2.0
		var dst := Rect2(x + off, y + (CELL - SYM) / 2.0, SYM, SYM)
		var src := Rect2(config.symbols[sym].atlas_index * 20, 0, 20, 20)
		var col := Color.WHITE
		var cell := Vector2i(c, ROWS - 1 - r)
		if not spinning() and dim_others and not highlight_cells.has(cell):
			col = Color(0.35, 0.3, 0.3)
		if not spinning() and cursed_pulse and config.symbols[sym].cursed:
			var k := 0.6 + 0.4 * sin(_time * 18.0)
			col = Color(1.0, k, 1.0)
			dst = dst.grow(2.0 + 2.0 * sin(_time * 18.0))
		if blur:
			col.a = 0.75
		_blit_clipped(dst, src, col)
		if blur:
			_blit_clipped(Rect2(dst.position + Vector2(0, -10), dst.size), src, Color(1, 1, 1, 0.3))


func _blit_clipped(dst: Rect2, src: Rect2, col: Color) -> void:
	var top := float(Y0)
	var bottom := float(Y0 + ROWS * CELL)
	if dst.position.y < top:
		var cut := top - dst.position.y
		if cut >= dst.size.y:
			return
		src.position.y += cut * src.size.y / dst.size.y
		src.size.y -= cut * src.size.y / dst.size.y
		dst.size.y -= cut
		dst.position.y = top
	if dst.end.y > bottom:
		var cut2 := dst.end.y - bottom
		if cut2 >= dst.size.y:
			return
		src.size.y -= cut2 * src.size.y / dst.size.y
		dst.size.y -= cut2
	draw_texture_rect_region(atlas, dst, src, col)


func _cell_center(cell: Vector2i) -> Vector2:
	return Vector2(X0 + cell.x * CELL + CELL / 2.0 - 1.0, Y0 + cell.y * CELL + CELL / 2.0)


func _draw_highlight() -> void:
	if highlight_cells.is_empty() or spinning():
		return
	var on := int(_time * 10.0) % 2 == 0
	var pts := PackedVector2Array()
	for cell in highlight_cells:
		pts.append(_cell_center(cell))
		if on:
			draw_rect(Rect2(X0 + cell.x * CELL + 2, Y0 + cell.y * CELL + 2, CELL - 6, CELL - 4), highlight_color, false, 2.0)
	if pts.size() > 1:
		draw_polyline(pts, Color(highlight_color, 0.85), 3.0)
	if highlight_label != "":
		var last: Vector2 = pts[pts.size() - 1]
		var tw := _width(highlight_label, 20)
		var pos := Vector2(clampf(last.x - tw / 2.0, 4, W - tw - 4), last.y - 18)
		draw_rect(Rect2(pos.x - 4, pos.y - 17, tw + 8, 20), Color(0, 0, 0, 0.85))
		_text(highlight_label, pos, highlight_color, 20)


func _text(s: String, pos: Vector2, col: Color, size: int) -> void:
	draw_string(font, pos.round(), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _width(s: String, size: int) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
