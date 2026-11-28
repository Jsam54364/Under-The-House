class_name UIKit
extends RefCounted
## Builds the chunky amber CRT theme and small UI helpers. Font sizes stay multiples of
## 10 so the 5x7 pixel font lands on whole pixels.

const FONT_PATH := "res://assets/fonts/debtor_bold.ttf"
const AMBER := Color(1.0, 0.72, 0.25)
const AMBER_DIM := Color(0.45, 0.3, 0.1)
const GREEN := Color(0.45, 1.0, 0.55)
const RED := Color(1.0, 0.32, 0.22)
const INK := Color(0.03, 0.02, 0.012, 0.94)
const PAPER := Color(0.9, 0.85, 0.72)

static var _theme: Theme


static func font() -> Font:
	return load(FONT_PATH)


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 20
	t.set_stylebox("normal", "Button", _box(INK, AMBER, 3))
	t.set_stylebox("hover", "Button", _box(Color(0.1, 0.06, 0.02, 0.95), AMBER, 3))
	t.set_stylebox("pressed", "Button", _box(AMBER, AMBER, 3))
	t.set_stylebox("hover_pressed", "Button", _box(AMBER, AMBER, 3))
	t.set_stylebox("disabled", "Button", _box(Color(0.02, 0.015, 0.01, 0.75), AMBER_DIM.darkened(0.3), 3))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", AMBER)
	t.set_color("font_hover_color", "Button", AMBER.lightened(0.2))
	t.set_color("font_pressed_color", "Button", Color.BLACK)
	t.set_color("font_hover_pressed_color", "Button", Color.BLACK)
	t.set_color("font_disabled_color", "Button", AMBER_DIM.darkened(0.2))
	t.set_color("font_focus_color", "Button", AMBER)
	t.set_constant("outline_size", "Button", 0)
	t.set_stylebox("panel", "PanelContainer", _box(INK, AMBER_DIM, 3, 18))
	t.set_stylebox("panel", "Panel", _box(INK, AMBER_DIM, 3, 18))
	t.set_color("font_color", "Label", AMBER)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.9))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_constant("line_spacing", "Label", 6)
	t.set_stylebox("normal", "LineEdit", _box(Color(0.0, 0.0, 0.0, 0.9), AMBER, 3, 10))
	t.set_stylebox("focus", "LineEdit", _box(Color(0.0, 0.0, 0.0, 0.9), AMBER.lightened(0.3), 3, 10))
	t.set_color("font_color", "LineEdit", AMBER)
	t.set_color("caret_color", "LineEdit", AMBER)
	t.set_stylebox("slider", "HSlider", _box(Color(0.1, 0.06, 0.02), AMBER_DIM, 2, 4))
	t.set_stylebox("grabber_area", "HSlider", _box(AMBER_DIM, AMBER_DIM, 0, 4))
	t.set_stylebox("grabber_area_highlight", "HSlider", _box(AMBER, AMBER, 0, 4))
	var grab := _square_icon(22, AMBER)
	t.set_icon("grabber", "HSlider", grab)
	t.set_icon("grabber_highlight", "HSlider", _square_icon(22, AMBER.lightened(0.3)))
	t.set_stylebox("panel", "TooltipPanel", _box(INK, AMBER, 2, 8))
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HBoxContainer", 8)
	t.set_stylebox("scroll", "VScrollBar", _box(Color(0, 0, 0, 0.4), AMBER_DIM, 0, 4))
	t.set_stylebox("grabber", "VScrollBar", _box(AMBER_DIM, AMBER_DIM, 0, 4))
	_theme = t
	return t


static func _box(bg: Color, border: Color, w: int, pad := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(w)
	s.set_corner_radius_all(0)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	s.anti_aliasing = false
	return s


static func _square_icon(size: int, col: Color) -> Texture2D:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(col)
	for i in size:
		img.set_pixel(i, 0, Color.BLACK)
		img.set_pixel(i, size - 1, Color.BLACK)
		img.set_pixel(0, i, Color.BLACK)
		img.set_pixel(size - 1, i, Color.BLACK)
	return ImageTexture.create_from_image(img)


static func label(text: String, size := 20, col := AMBER, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, cb: Callable, size := 20, min_w := 0) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(min_w, 48)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void:
		AudioManager.play("button", randf_range(0.95, 1.05), -6.0)
		cb.call())
	return b


## A centred modal panel over a dimmer. Returns {root, box}; add content to box.
static func modal(parent: Node, min_w := 520, dim := 0.6) -> Dictionary:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = theme()
	var dimmer := ColorRect.new()
	dimmer.color = Color(0, 0, 0, dim)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dimmer)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(min_w, 0)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	parent.add_child(root)
	root.modulate.a = 0.0
	root.create_tween().tween_property(root, "modulate:a", 1.0, 0.15)
	return {"root": root, "box": box, "panel": panel}


static func close_modal(root: Control) -> void:
	if not is_instance_valid(root):
		return
	var t := root.create_tween()
	t.tween_property(root, "modulate:a", 0.0, 0.12)
	t.tween_callback(root.queue_free)
