class_name Hud
extends CanvasLayer
## In-run overlay: coins in hand (odometer), play tokens, banked/debt, tickets, the
## station switcher, the active machine's action buttons, toasts and The House's
## subtitles. Most of the story stays diegetic on the machines' own screens.

signal station_step(dir: int)
signal menu_pressed

var root: Control
var top: Control
var bottom: Control
var coins_odo: OdometerLabel
var banked_label: Label
var tickets_label: Label
var plays_box: HBoxContainer
var station_label: Label
var status_label: Label
var actions_box: HBoxContainer
var speech_panel: PanelContainer
var speech_label: Label
var toast_layer: Control
var fps_label: Label

var machine: GameMachine
var _speech_timer := 0.0
var _speech_full := ""
var _speech_shown := 0.0


func _ready() -> void:
	layer = 5
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UIKit.theme()
	add_child(root)
	_build_top()
	_build_bottom()
	_build_speech()
	toast_layer = Control.new()
	toast_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast_layer)
	fps_label = UIKit.label("", 20, UIKit.GREEN)
	fps_label.position = Vector2(12, 130)
	root.add_child(fps_label)

	EventBus.coins_changed.connect(_on_coins)
	EventBus.banked_changed.connect(func(_v, _d): _refresh_debt())
	EventBus.deadline_started.connect(func(_d, _t): _refresh_debt())
	EventBus.round_started.connect(func(_d, _r): _refresh_debt())
	EventBus.tickets_changed.connect(_on_tickets)
	EventBus.plays_changed.connect(_on_plays)
	EventBus.house_says.connect(_on_says)
	EventBus.play_busy_changed.connect(func(_b): _refresh_actions())


func _build_top() -> void:
	top = PanelContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 60
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	sb.border_color = UIKit.AMBER_DIM
	sb.border_width_bottom = 3
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	top.add_theme_stylebox_override("panel", sb)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	top.add_child(row)

	var coin_box := HBoxContainer.new()
	coin_box.add_theme_constant_override("separation", 6)
	coin_box.add_child(UIKit.label("¢", 40))
	coins_odo = OdometerLabel.new()
	coins_odo.font_size = 40
	coin_box.add_child(coins_odo)
	coin_box.add_child(UIKit.label("IN HAND", 20, UIKit.AMBER_DIM))
	row.add_child(coin_box)

	var sp1 := Control.new()
	sp1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp1)
	plays_box = HBoxContainer.new()
	plays_box.add_theme_constant_override("separation", 2)
	row.add_child(plays_box)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp2)

	banked_label = UIKit.label("", 30, UIKit.GREEN)
	row.add_child(banked_label)
	tickets_label = UIKit.label("¤ 0", 30)
	row.add_child(tickets_label)
	var menu := UIKit.button("██", func(): menu_pressed.emit(), 20, 64)
	menu.text = "="
	menu.custom_minimum_size = Vector2(64, 48)
	row.add_child(menu)


func _build_bottom() -> void:
	bottom = Control.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -126
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.0)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(shade)

	status_label = UIKit.label("", 20, UIKit.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	status_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	status_label.offset_top = 0
	status_label.offset_bottom = 30
	bottom.add_child(status_label)

	var nav := HBoxContainer.new()
	nav.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	nav.offset_left = 12
	nav.offset_bottom = -10
	nav.offset_top = -84
	nav.grow_vertical = Control.GROW_DIRECTION_BEGIN
	nav.add_theme_constant_override("separation", 6)
	bottom.add_child(nav)
	var left := UIKit.button("◀", func(): station_step.emit(-1), 30, 80)
	left.custom_minimum_size = Vector2(80, 72)
	nav.add_child(left)
	station_label = UIKit.label("", 30, UIKit.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	station_label.custom_minimum_size = Vector2(250, 72)
	station_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nav.add_child(station_label)
	var right := UIKit.button("▶", func(): station_step.emit(1), 30, 80)
	right.custom_minimum_size = Vector2(80, 72)
	nav.add_child(right)

	actions_box = HBoxContainer.new()
	actions_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	actions_box.offset_right = -12
	actions_box.offset_bottom = -10
	actions_box.offset_top = -84
	actions_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	actions_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	actions_box.alignment = BoxContainer.ALIGNMENT_END
	actions_box.add_theme_constant_override("separation", 10)
	bottom.add_child(actions_box)


func _build_speech() -> void:
	speech_panel = PanelContainer.new()
	speech_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	speech_panel.offset_left = 12
	speech_panel.offset_top = 70
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.0, 0.0, 0.85)
	sb.border_color = UIKit.RED.darkened(0.3)
	sb.set_border_width_all(3)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	speech_panel.add_theme_stylebox_override("panel", sb)
	speech_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speech_label = UIKit.label("", 30, Color(1.0, 0.45, 0.35), HORIZONTAL_ALIGNMENT_LEFT)
	speech_panel.add_child(speech_label)
	speech_panel.visible = false
	root.add_child(speech_panel)


# ------------------------------------------------------------------ machine binding

func set_machine(m: GameMachine, station_name: String) -> void:
	if machine and machine.actions_changed.is_connected(_refresh_actions):
		machine.actions_changed.disconnect(_refresh_actions)
	machine = m
	station_label.text = station_name
	if machine:
		machine.actions_changed.connect(_refresh_actions)
	_refresh_actions()


func _refresh_actions() -> void:
	for c in actions_box.get_children():
		c.queue_free()
	status_label.text = ""
	if machine == null:
		status_label.text = "OUT OF ORDER"
		return
	status_label.text = machine.status_text()
	for a in machine.get_actions():
		var style: String = a.get("style", "main")
		if style == "label":
			var l := UIKit.label(a["label"], 30, UIKit.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
			l.custom_minimum_size = Vector2(170, 72)
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			actions_box.add_child(l)
			continue
		var id: StringName = a["id"]
		var b := UIKit.button(a["label"], func(): machine.do_action(id), 30)
		b.disabled = not a.get("enabled", true)
		match style:
			"small":
				b.custom_minimum_size = Vector2(80, 72)
			"danger":
				b.custom_minimum_size = Vector2(0, 72)
				b.add_theme_color_override("font_color", UIKit.RED)
			_:
				b.custom_minimum_size = Vector2(180, 72)
				b.add_theme_font_size_override("font_size", 40 if a["label"].length() <= 5 else 30)
		actions_box.add_child(b)


func set_in_run(on: bool) -> void:
	top.visible = on
	bottom.visible = on
	if not on:
		speech_panel.visible = false


# ------------------------------------------------------------------ live values

func refresh_all() -> void:
	coins_odo.set_value(GameState.coins, false)
	_on_tickets(GameState.tickets, 0)
	_on_plays(GameState.plays_left, GameState.plays_max)
	_refresh_debt()
	_refresh_actions()


func _on_coins(v: int, delta: int) -> void:
	coins_odo.set_value(v, true)
	if delta > 0:
		toast("+%s¢" % Fmt.coins(delta), UIKit.AMBER, Vector2(0.18, 0.2))
	_refresh_actions()


func _on_tickets(v: int, delta: int) -> void:
	tickets_label.text = "¤ %d" % v
	if delta > 0:
		toast("+%d ¤" % delta, UIKit.AMBER, Vector2(0.78, 0.2))


func _on_plays(v: int, m: int) -> void:
	for c in plays_box.get_children():
		c.queue_free()
	plays_box.add_child(UIKit.label("PLAYS", 20, UIKit.AMBER_DIM))
	for i in m:
		var l := UIKit.label("•", 40, UIKit.AMBER if i < v else Color(0.25, 0.15, 0.05))
		plays_box.add_child(l)
	_refresh_actions()


func _refresh_debt() -> void:
	if not GameState.run_active:
		return
	var col := UIKit.GREEN if GameState.shortfall() <= 0 else UIKit.GREEN.lerp(UIKit.AMBER, 0.3)
	banked_label.add_theme_color_override("font_color", col)
	banked_label.text = "BANK %s/%s¢  R%d/%d" % [Fmt.coins(GameState.banked), Fmt.coins(GameState.target()),
		GameState.round_i, GameState.rounds_per_deadline()]


## Floating text that rises and fades. `anchor` is a fraction of the screen.
func toast(text: String, col := UIKit.AMBER, anchor := Vector2(0.5, 0.42), size := 40) -> void:
	var l := UIKit.label(text, size, col, HORIZONTAL_ALIGNMENT_CENTER)
	toast_layer.add_child(l)
	var vp := root.get_viewport_rect().size
	l.position = Vector2(vp.x * anchor.x - 200, vp.y * anchor.y)
	l.size = Vector2(400, 50)
	l.pivot_offset = Vector2(200, 25)
	l.scale = Vector2(0.6, 0.6)
	var t := l.create_tween()
	t.tween_property(l, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(l, "position:y", l.position.y - 60, 1.2)
	t.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.7)
	t.tween_callback(l.queue_free)


func _on_says(text: String, _mood: StringName) -> void:
	_speech_full = "THE HOUSE: " + text
	_speech_shown = 11.0
	_speech_timer = 1.6 + text.length() * 0.09
	speech_label.text = ""
	speech_panel.visible = top.visible
	speech_panel.reset_size()


func _process(delta: float) -> void:
	if _speech_timer > 0.0:
		_speech_timer -= delta
		_speech_shown = minf(_speech_full.length(), _speech_shown + delta * 22.0)
		speech_label.text = _speech_full.substr(0, int(_speech_shown))
		speech_panel.reset_size()
		if _speech_timer <= 0.0:
			speech_panel.visible = false
	if fps_label.visible:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second() if bool(SaveManager.settings().get("show_fps", false)) else ""
