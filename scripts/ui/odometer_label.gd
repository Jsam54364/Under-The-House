class_name OdometerLabel
extends Control
## A mechanical-odometer number: every digit wheel rolls continuously toward the new
## value, so the ones spin fast and the big digits creep over. Very large values fall
## back to a compact "12.3M" readout.

@export var digits_min := 1
@export var font_size := 40
@export var color := UIKit.AMBER
@export var prefix := ""
@export var suffix := ""

var value := 0.0
var _target := 0
var _font: Font
var _bump := 0.0
var _tween: Tween


func _ready() -> void:
	_font = UIKit.font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_update_min_size()


func set_value(v: int, animate := true) -> void:
	var old := _target
	_target = v
	if not animate:
		value = v
		_update_min_size()
		queue_redraw()
		return
	if _tween:
		_tween.kill()
	var dur := clampf(0.35 + log(absf(v - old) + 1.0) * 0.12, 0.35, 1.6)
	_tween = create_tween()
	_tween.tween_property(self, "value", float(v), dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if v != old:
		_bump = 1.0
	_update_min_size()


func _update_min_size() -> void:
	if _font == null:
		return
	var n := maxi(str(absi(_target)).length(), digits_min)
	if n > 9:
		n = 7
	var cw := _font.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pre := _font.get_string_size(prefix + suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	custom_minimum_size = Vector2(pre + cw * n + 4, font_size * 0.9)


func _process(delta: float) -> void:
	if _bump > 0.0:
		_bump = maxf(0.0, _bump - delta * 4.0)
	queue_redraw()


func _draw() -> void:
	if _font == null:
		return
	var fs := font_size
	var cw := _font.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var h := fs * 0.8
	var base_y := size.y * 0.5 + fs * 0.3
	var x := 0.0
	var col := color.lerp(Color.WHITE, _bump * 0.6)
	var yo := -_bump * 4.0
	if prefix != "":
		draw_string(_font, Vector2(x, base_y + yo).round(), prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		x += _font.get_string_size(prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var v := absf(value)
	var n := maxi(str(int(round(maxf(v, float(absi(_target)))))).length(), digits_min)
	if n > 9:
		var s := Fmt.coins(int(round(value)))
		draw_string(_font, Vector2(x, base_y + yo).round(), s + suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		return
	var clip_top := base_y - h - 2
	for i in range(n - 1, -1, -1):
		var wheel := fmod(v / pow(10.0, i), 10.0)
		var d := int(floor(wheel))
		var frac := wheel - d
		# Only the fractional roll near the end of each step is shown, like real wheels.
		var roll := smoothstep(0.75, 1.0, frac) if i > 0 else frac
		var y0 := base_y - roll * h
		var y1 := y0 + h
		_digit(str(d), Vector2(x, y0 + yo), col, fs, clip_top, base_y + 2)
		if roll > 0.0:
			_digit(str((d + 1) % 10), Vector2(x, y1 + yo), col, fs, clip_top, base_y + 2)
		x += cw
	if suffix != "":
		draw_string(_font, Vector2(x, base_y + yo).round(), suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _digit(ch: String, pos: Vector2, col: Color, fs: int, _top: float, _bottom: float) -> void:
	draw_string(_font, pos.round(), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
