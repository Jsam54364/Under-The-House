class_name HouseScreen
extends Node2D
## The green CRT in The House's forehead: the debt, what's banked, a progress bar and
## the time left, in big digits so it reads through the 240p render. Numbers roll when
## they change.

const W := 256
const H := 144
const GREEN := Color(0.42, 1.0, 0.5)
const GREEN_DIM := Color(0.12, 0.38, 0.17)
const RED := Color(1.0, 0.3, 0.2)

var font: Font
var target_shown := 0.0
var banked_shown := 0.0
var big_message := ""
var big_color := GREEN
var page := ""
var page_color := GREEN
var _time := 0.0


func _ready() -> void:
	font = load("res://assets/fonts/debtor_bold.ttf")
	EventBus.banked_changed.connect(func(_v, _d): _roll())
	EventBus.deadline_started.connect(func(_d, _t): _roll())
	EventBus.round_started.connect(func(_d, _r): _roll())


func _roll() -> void:
	var t := create_tween().set_parallel()
	t.tween_property(self, "banked_shown", float(GameState.banked), 0.9).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	t.tween_property(self, "target_shown", float(GameState.target()), 0.6).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)


func flash_message(text: String, col := GREEN, seconds := 2.5) -> void:
	big_message = text
	big_color = col
	await get_tree().create_timer(seconds).timeout
	if big_message == text:
		big_message = ""


## A page that stays until replaced (round summaries). Empty string clears it.
func show_page(text: String, col := GREEN) -> void:
	page = text
	page_color = col


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, W, H), Color(0.01, 0.03, 0.015))
	for y in range(0, H, 4):
		draw_line(Vector2(0, y), Vector2(W, y), Color(0.02, 0.06, 0.03), 2.0)
	if page != "":
		_lines(page, page_color)
		return
	if big_message != "":
		var on := int(_time * 6.0) % 2 == 0
		_lines(big_message, big_color if on else big_color.darkened(0.6))
		return
	if not GameState.run_active and GameState.phase != GameState.Phase.WON:
		_center("THE HOUSE", 62, GREEN, 40)
		if int(_time * 2.0) % 2 == 0:
			_center("INSERT SOUL", 110, GREEN_DIM, 20)
		return
	var left := GameState.rounds_left()
	var short := GameState.shortfall() > 0
	var urgent := left <= 1 and short
	var dl := "ENDLESS %d" % GameState.deadline if GameState.endless else "DEADLINE %d" % GameState.deadline
	var due := "DUE NOW" if left <= 1 else "%d ROUNDS" % left
	_text(dl, Vector2(8, 20), GREEN_DIM, 20)
	_text(due, Vector2(W - 8 - _w(due, 20), 20), RED if urgent and int(_time * 4.0) % 2 == 0 else GREEN, 20)
	_row("DEBT", Fmt.coins(int(round(target_shown)), 6), 56, GREEN)
	_row("BANK", Fmt.coins(int(round(banked_shown)), 6), 92, GREEN if not short else GREEN.lerp(RED, 0.3))
	var frac := clampf(banked_shown / maxf(1.0, target_shown), 0.0, 1.0)
	var segs := 12
	var fill := int(floor(frac * segs))
	for i in segs:
		draw_rect(Rect2(8 + i * 20, 100, 16, 12), GREEN if i < fill else Color(0.04, 0.13, 0.06))
	_text("HAND %s¢" % Fmt.coins(GameState.coins), Vector2(8, 136), GREEN, 20)
	var tk := "%d ¤" % GameState.tickets
	_text(tk, Vector2(W - 8 - _w(tk, 20), 136), GREEN, 20)


func _lines(text: String, col: Color) -> void:
	var lines := text.split("\n")
	var y0 := (H - lines.size() * 40) / 2.0 + 34
	for i in lines.size():
		_center(lines[i], y0 + i * 40, col, 40)


func _row(label: String, value: String, y: float, col: Color) -> void:
	_text(label, Vector2(8, y - 4), GREEN_DIM, 20)
	var v := value + "¢"
	_text(v, Vector2(W - 8 - _w(v, 40), y), col, 40)


func _text(s: String, pos: Vector2, col: Color, size := 10) -> void:
	draw_string(font, pos.round(), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _w(s: String, size := 10) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _center(s: String, y: float, col: Color, size: int) -> void:
	_text(s, Vector2(round((W - _w(s, size)) / 2.0), y), col, size)
