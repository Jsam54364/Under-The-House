class_name Hud
extends CanvasLayer
## A nearly empty overlay: everything you need to know is on the machines themselves
## (reel screen, paytable boards, The House's CRT, the chalk on the wall). This layer
## only carries The House's subtitles, a short tooltip for whatever you just tapped,
## first-run hints, the station name as you arrive, and a small menu button.

signal menu_pressed

var root: Control
var menu_button: Button
var speech_panel: PanelContainer
var speech_label: Label
var tooltip_label: Label
var hint_label: Label
var station_label: Label
var toast_layer: Control
var fps_label: Label

var _speech_timer := 0.0
var _speech_full := ""
var _speech_shown := 0.0
var _tip_timer := 0.0
var _hint_timer := 0.0
var _station_timer := 0.0
var _in_run := false


func _ready() -> void:
	layer = 5
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UIKit.theme()
	add_child(root)

	menu_button = UIKit.button("=", func(): menu_pressed.emit(), 30, 60)
	menu_button.custom_minimum_size = Vector2(60, 52)
	menu_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	menu_button.offset_left = -72
	menu_button.offset_right = -12
	menu_button.offset_top = 10
	menu_button.offset_bottom = 62
	menu_button.modulate.a = 0.55
	root.add_child(menu_button)

	speech_panel = PanelContainer.new()
	speech_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	speech_panel.offset_left = 12
	speech_panel.offset_top = 12
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.0, 0.0, 0.8)
	sb.border_color = UIKit.RED.darkened(0.35)
	sb.set_border_width_all(3)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	speech_panel.add_theme_stylebox_override("panel", sb)
	speech_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speech_label = UIKit.label("", 30, Color(1.0, 0.45, 0.35))
	speech_panel.add_child(speech_label)
	speech_panel.visible = false
	root.add_child(speech_panel)

	station_label = UIKit.label("", 40, UIKit.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	station_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	station_label.offset_top = 16
	station_label.offset_bottom = 60
	station_label.offset_left = -300
	station_label.offset_right = 300
	station_label.modulate.a = 0.0
	root.add_child(station_label)

	hint_label = UIKit.label("", 20, UIKit.AMBER_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	hint_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.offset_top = -40
	hint_label.offset_bottom = -12
	hint_label.offset_left = -600
	hint_label.offset_right = 600
	hint_label.modulate.a = 0.0
	root.add_child(hint_label)

	tooltip_label = UIKit.label("", 30, UIKit.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	tooltip_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	tooltip_label.offset_top = -86
	tooltip_label.offset_bottom = -46
	tooltip_label.offset_left = -600
	tooltip_label.offset_right = 600
	tooltip_label.modulate.a = 0.0
	root.add_child(tooltip_label)

	toast_layer = Control.new()
	toast_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast_layer)
	fps_label = UIKit.label("", 20, UIKit.GREEN)
	fps_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	fps_label.offset_left = -200
	fps_label.offset_right = -84
	fps_label.offset_top = 22
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(fps_label)

	EventBus.house_says.connect(_on_says)
	EventBus.tooltip.connect(show_tooltip)
	set_in_run(false)


func set_in_run(on: bool) -> void:
	_in_run = on
	menu_button.visible = on
	if not on:
		speech_panel.visible = false
		tooltip_label.modulate.a = 0.0
		hint_label.modulate.a = 0.0
		station_label.modulate.a = 0.0


func show_tooltip(text: String) -> void:
	if not _in_run or text == "":
		return
	tooltip_label.text = text
	tooltip_label.modulate.a = 1.0
	_tip_timer = 1.6


func show_hint(text: String, seconds := 6.0) -> void:
	if not _in_run or text == "":
		return
	hint_label.text = text
	hint_label.modulate.a = 1.0
	_hint_timer = seconds


func flash_station(text: String) -> void:
	station_label.text = text
	station_label.modulate.a = 1.0
	_station_timer = 1.4


## Floating text that rises and fades. `anchor` is a fraction of the screen.
func toast(text: String, col := UIKit.AMBER, anchor := Vector2(0.5, 0.42), size := 40) -> void:
	var l := UIKit.label(text, size, col, HORIZONTAL_ALIGNMENT_CENTER)
	toast_layer.add_child(l)
	var vp := root.get_viewport_rect().size
	l.position = Vector2(vp.x * anchor.x - 300, vp.y * anchor.y)
	l.size = Vector2(600, 50)
	l.pivot_offset = Vector2(300, 25)
	l.scale = Vector2(0.6, 0.6)
	var t := l.create_tween()
	t.tween_property(l, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(l, "position:y", l.position.y - 60, 1.4)
	t.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.9)
	t.tween_callback(l.queue_free)


func _on_says(text: String, _mood: StringName) -> void:
	_speech_full = "THE HOUSE: " + text
	_speech_shown = 11.0
	_speech_timer = 1.6 + text.length() * 0.09
	speech_label.text = ""
	speech_panel.visible = _in_run
	speech_panel.reset_size()


func _process(delta: float) -> void:
	if _speech_timer > 0.0:
		_speech_timer -= delta
		_speech_shown = minf(_speech_full.length(), _speech_shown + delta * 22.0)
		speech_label.text = _speech_full.substr(0, int(_speech_shown))
		speech_panel.reset_size()
		if _speech_timer <= 0.0:
			speech_panel.visible = false
	if _tip_timer > 0.0:
		_tip_timer -= delta
		if _tip_timer < 0.4:
			tooltip_label.modulate.a = maxf(0.0, _tip_timer / 0.4)
	if _hint_timer > 0.0:
		_hint_timer -= delta
		hint_label.modulate.a = clampf(_hint_timer / 0.8, 0.0, 0.85)
	if _station_timer > 0.0:
		_station_timer -= delta
		station_label.modulate.a = clampf(_station_timer / 0.5, 0.0, 1.0)
	fps_label.text = "%d FPS" % Engine.get_frames_per_second() if bool(SaveManager.settings().get("show_fps", false)) else ""
