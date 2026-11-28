class_name Hud
extends CanvasLayer
## CloverPit-style overlay: a black box with your coins (top left), one with your
## tickets (top right, beside the menu button), and a bold prompt box at the bottom for
## whatever you just tapped. The House's lines appear as subtitles at the top centre.
## While you sit at a machine a LEAVE box sits bottom left; looking at a charm shows its
## card (with SELL for your own). Everything else is on the machines themselves.

signal menu_pressed
signal leave_pressed
signal sell_pressed(id: StringName)

const WHITE := Color(0.96, 0.94, 0.9)
const GOLD := Color(1.0, 0.82, 0.2)
const TICKET := Color(0.75, 0.95, 0.3)

var root: Control
var menu_button: Button
var coins_box: PanelContainer
var coins_odo: OdometerLabel
var tickets_box: PanelContainer
var tickets_label: Label
var speech_panel: PanelContainer
var speech_label: Label
var prompt_box: PanelContainer
var prompt_label: Label
var hint_label: Label
var station_label: Label
var toast_layer: Control
var fps_label: Label
var leave_button: Button
var card: PanelContainer
var card_name: Label
var card_rarity: Label
var card_desc: Label
var card_flavor: Label
var card_note: Label
var card_sell: Button
var card_id: StringName = &""
var _card_side := "left"

var _speech_timer := 0.0
var _speech_full := ""
var _speech_shown := 0.0
var _tip_timer := 0.0
var _hint_timer := 0.0
var _station_timer := 0.0
var _in_run := false


static func black_box(pad_x := 12, pad_y := 6, alpha := 0.86) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, alpha)
	sb.set_corner_radius_all(0)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.anti_aliasing = false
	return sb


func _ready() -> void:
	layer = 5
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UIKit.theme()
	add_child(root)

	# Coins in hand, top left.
	coins_box = PanelContainer.new()
	coins_box.add_theme_stylebox_override("panel", black_box(14, 4))
	coins_box.position = Vector2(10, 10)
	coins_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 6)
	coins_box.add_child(crow)
	coins_odo = OdometerLabel.new()
	coins_odo.font_size = 40
	coins_odo.color = WHITE
	crow.add_child(coins_odo)
	crow.add_child(UIKit.label("¢", 40, GOLD))
	root.add_child(coins_box)

	# Menu button and tickets, top right.
	menu_button = UIKit.button("=", func(): menu_pressed.emit(), 20, 44)
	menu_button.custom_minimum_size = Vector2(44, 44)
	menu_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	menu_button.offset_left = -54
	menu_button.offset_right = -10
	menu_button.offset_top = 10
	menu_button.offset_bottom = 54
	menu_button.modulate.a = 0.7
	root.add_child(menu_button)
	tickets_box = PanelContainer.new()
	tickets_box.add_theme_stylebox_override("panel", black_box(14, 4))
	tickets_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tickets_box.offset_right = -62
	tickets_box.offset_top = 10
	tickets_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tickets_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tickets_label = UIKit.label("0 ¤", 40, WHITE)
	tickets_box.add_child(tickets_label)
	root.add_child(tickets_box)

	station_label = UIKit.label("", 20, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	station_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	station_label.offset_top = 48
	station_label.offset_bottom = 72
	station_label.offset_left = -250
	station_label.offset_right = 250
	station_label.modulate.a = 0.0
	root.add_child(station_label)

	# Bottom: subtitles over the prompt box, hint text at the very bottom.
	speech_panel = PanelContainer.new()
	speech_panel.add_theme_stylebox_override("panel", black_box(12, 4, 0.75))
	speech_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speech_label = UIKit.label("", 20, Color(1.0, 0.42, 0.32), HORIZONTAL_ALIGNMENT_CENTER)
	speech_panel.add_child(speech_label)
	speech_panel.visible = false
	root.add_child(speech_panel)

	prompt_box = PanelContainer.new()
	prompt_box.add_theme_stylebox_override("panel", black_box(18, 6))
	prompt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_label = UIKit.label("", 40, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	prompt_box.add_child(prompt_label)
	prompt_box.modulate.a = 0.0
	root.add_child(prompt_box)

	hint_label = UIKit.label("", 20, Color(0.8, 0.7, 0.5), HORIZONTAL_ALIGNMENT_CENTER)
	hint_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.offset_top = -30
	hint_label.offset_bottom = -8
	hint_label.offset_left = -470
	hint_label.offset_right = 470
	hint_label.modulate.a = 0.0
	root.add_child(hint_label)

	toast_layer = Control.new()
	toast_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast_layer)
	# LEAVE: stand up from the machine you're sitting at.
	leave_button = Button.new()
	leave_button.text = "◀ LEAVE"
	leave_button.focus_mode = Control.FOCUS_NONE
	leave_button.add_theme_font_size_override("font_size", 40)
	for st in ["normal", "hover", "focus"]:
		leave_button.add_theme_stylebox_override(st, black_box(16, 6))
	var pressed_box := black_box(16, 6, 1.0)
	pressed_box.bg_color = Color(0.3, 0.2, 0.05, 0.95)
	leave_button.add_theme_stylebox_override("pressed", pressed_box)
	leave_button.add_theme_stylebox_override("hover_pressed", pressed_box)
	leave_button.add_theme_color_override("font_color", WHITE)
	leave_button.add_theme_color_override("font_hover_color", GOLD)
	leave_button.add_theme_color_override("font_pressed_color", GOLD)
	leave_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	leave_button.offset_left = 10
	leave_button.offset_top = -64
	leave_button.offset_bottom = -10
	leave_button.grow_horizontal = Control.GROW_DIRECTION_END
	leave_button.pressed.connect(func() -> void:
		AudioManager.play("button", 0.9, -6.0)
		leave_pressed.emit())
	leave_button.visible = false
	root.add_child(leave_button)

	# Charm card: name, rarity, what it does, flavour, and SELL for your own charms.
	card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", black_box(16, 10, 0.9))
	card.custom_minimum_size = Vector2(400, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var cb := VBoxContainer.new()
	cb.add_theme_constant_override("separation", 6)
	card.add_child(cb)
	card_name = UIKit.label("", 40, WHITE)
	card_rarity = UIKit.label("", 20, GOLD)
	card_desc = UIKit.label("", 20, WHITE)
	card_desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	card_desc.custom_minimum_size = Vector2(368, 0)
	card_flavor = UIKit.label("", 20, Color(0.6, 0.55, 0.45))
	card_flavor.autowrap_mode = TextServer.AUTOWRAP_WORD
	card_flavor.custom_minimum_size = Vector2(368, 0)
	card_note = UIKit.label("", 20, GOLD)
	card_note.autowrap_mode = TextServer.AUTOWRAP_WORD
	card_note.custom_minimum_size = Vector2(368, 0)
	for l in [card_name, card_rarity, card_desc, card_flavor, card_note]:
		cb.add_child(l)
	card_sell = Button.new()
	card_sell.focus_mode = Control.FOCUS_NONE
	card_sell.add_theme_font_size_override("font_size", 20)
	card_sell.custom_minimum_size = Vector2(0, 48)
	var sell_box := black_box(14, 6, 1.0)
	sell_box.bg_color = Color(0.45, 0.08, 0.05)
	sell_box.border_color = Color(1.0, 0.4, 0.3)
	sell_box.set_border_width_all(2)
	card_sell.add_theme_stylebox_override("normal", sell_box)
	card_sell.add_theme_stylebox_override("hover", sell_box)
	card_sell.add_theme_stylebox_override("pressed", black_box(14, 6, 1.0))
	card_sell.add_theme_color_override("font_color", WHITE)
	card_sell.pressed.connect(func() -> void:
		AudioManager.play("button", 1.0, -6.0)
		sell_pressed.emit(card_id))
	cb.add_child(card_sell)
	card.visible = false
	root.add_child(card)

	fps_label = UIKit.label("", 20, UIKit.GREEN)
	fps_label.position = Vector2(12, 64)
	root.add_child(fps_label)

	EventBus.house_says.connect(_on_says)
	EventBus.tooltip.connect(show_tooltip)
	EventBus.coins_changed.connect(func(v: int, _d: int) -> void: coins_odo.set_value(v, true))
	EventBus.tickets_changed.connect(func(v: int, d: int) -> void:
		tickets_label.text = "%d ¤" % v
		if d > 0 and _in_run:
			toast("+%d ¤" % d, TICKET, Vector2(0.86, 0.14), 40))
	set_in_run(false)


func set_in_run(on: bool) -> void:
	_in_run = on
	menu_button.visible = on
	coins_box.visible = on
	tickets_box.visible = on
	if on:
		coins_odo.set_value(GameState.coins, false)
		tickets_label.text = "%d ¤" % GameState.tickets
	else:
		speech_panel.visible = false
		leave_button.visible = false
		card.visible = false
		prompt_box.modulate.a = 0.0
		hint_label.modulate.a = 0.0
		station_label.modulate.a = 0.0


func show_tooltip(text: String) -> void:
	if not _in_run or text == "":
		return
	prompt_label.text = text
	prompt_box.reset_size()
	prompt_box.modulate.a = 1.0
	_tip_timer = 1.8
	_layout_bottom()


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


func set_leave_visible(on: bool) -> void:
	leave_button.visible = on and _in_run


## Show a charm's card. mode "owned" (with SELL) or "shop" (with its price and a note).
## side: "left" or "right" of the screen.
func show_card(c: CharmData, mode: String, side := "left", note := "") -> void:
	if not _in_run or c == null:
		return
	card_id = c.id
	card_name.text = c.display_name
	card_name.add_theme_color_override("font_color", c.rarity_color())
	var price := CharmSystem.price_of(c)
	card_rarity.text = c.rarity_name() + ("   %d ¤" % price if mode == "shop" else "")
	card_rarity.add_theme_color_override("font_color", c.rarity_color().darkened(0.15))
	card_desc.text = c.description
	card_flavor.text = c.flavor
	card_note.text = note
	card_note.visible = note != ""
	card_sell.visible = mode == "owned"
	card_sell.text = "SELL FOR %d ¤" % c.sell_price()
	_card_side = side
	card.visible = true
	card.reset_size()
	card.modulate.a = 0.0
	card.create_tween().tween_property(card, "modulate:a", 1.0, 0.12)


func hide_card() -> void:
	card.visible = false
	card_id = &""


## Floating text that rises and fades. `anchor` is a fraction of the screen.
func toast(text: String, col := GOLD, anchor := Vector2(0.5, 0.42), size := 40) -> void:
	var l := UIKit.label(text, size, col, HORIZONTAL_ALIGNMENT_CENTER)
	toast_layer.add_child(l)
	var vp := root.get_viewport_rect().size
	l.position = Vector2(vp.x * anchor.x - 300, vp.y * anchor.y)
	l.size = Vector2(600, 40)
	l.pivot_offset = Vector2(300, 20)
	var t := l.create_tween()
	t.tween_property(l, "position:y", l.position.y - 40, 1.4)
	t.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.9)
	t.tween_callback(l.queue_free)


func _on_says(text: String, _mood: StringName) -> void:
	_speech_full = "THE HOUSE: " + text
	_speech_shown = 11.0
	_speech_timer = 1.6 + text.length() * 0.09
	speech_label.text = ""
	speech_panel.visible = _in_run


## Prompt box sits bottom-centre; subtitles sit just above it.
func _layout_bottom() -> void:
	var vp := root.get_viewport_rect().size
	prompt_box.reset_size()
	prompt_box.position = Vector2(round((vp.x - prompt_box.size.x) / 2.0), vp.y - prompt_box.size.y - 34)
	speech_panel.reset_size()
	speech_panel.position = Vector2(round((vp.x - speech_panel.size.x) / 2.0), 12)
	if card.visible:
		card.reset_size()
		var cy := roundf(clampf((vp.y - card.size.y) / 2.0 + 10.0, 70.0, vp.y - card.size.y - 74.0))
		card.position = Vector2(10 if _card_side == "left" else vp.x - card.size.x - 10, cy)


func _process(delta: float) -> void:
	if _speech_timer > 0.0:
		_speech_timer -= delta
		_speech_shown = minf(_speech_full.length(), _speech_shown + delta * 22.0)
		speech_label.text = _speech_full.substr(0, int(_speech_shown))
		if _speech_timer <= 0.0:
			speech_panel.visible = false
	if _tip_timer > 0.0:
		_tip_timer -= delta
		if _tip_timer < 0.4:
			prompt_box.modulate.a = maxf(0.0, _tip_timer / 0.4)
	if _hint_timer > 0.0:
		_hint_timer -= delta
		hint_label.modulate.a = clampf(_hint_timer / 0.8, 0.0, 0.9)
	if _station_timer > 0.0:
		_station_timer -= delta
		station_label.modulate.a = clampf(_station_timer / 0.5, 0.0, 1.0)
	_layout_bottom()
	fps_label.text = "%d FPS" % Engine.get_frames_per_second() if bool(SaveManager.settings().get("show_fps", false)) else ""
