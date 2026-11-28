class_name TitleScreen
extends Control
## Title over the live 3D room: continue, new run, seeded run, daily run, settings.

signal start_run(seed_value: int, label: String)
signal continue_run
signal open_settings

var _seed_edit: LineEdit
var _time := 0.0
var _title: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UIKit.theme()
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.35)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 40
	col.offset_right = 600
	col.offset_top = 34
	col.offset_bottom = -20
	col.add_theme_constant_override("separation", 12)
	add_child(col)

	_title = UIKit.label("UNDER\nTHE HOUSE", 60, UIKit.AMBER)
	_title.add_theme_constant_override("line_spacing", 10)
	_title.add_theme_constant_override("shadow_offset_x", 4)
	_title.add_theme_constant_override("shadow_offset_y", 4)
	col.add_child(_title)
	col.add_child(UIKit.label("A DEBT YOU CAN'T WALK AWAY FROM", 20, UIKit.AMBER_DIM))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	col.add_child(gap)

	if SaveManager.has_run():
		col.add_child(_menu_button("CONTINUE RUN", func(): continue_run.emit()))
	col.add_child(_menu_button("NEW RUN", func(): start_run.emit(RNG.new_random_seed(), "")))
	col.add_child(_menu_button("DAILY RUN", func(): start_run.emit(RNG.daily_seed(), "DAILY")))
	var seed_row := HBoxContainer.new()
	_seed_edit = LineEdit.new()
	_seed_edit.placeholder_text = "SEED CODE"
	_seed_edit.custom_minimum_size = Vector2(190, 48)
	_seed_edit.add_theme_font_size_override("font_size", 20)
	_seed_edit.max_length = 10
	seed_row.add_child(_seed_edit)
	seed_row.add_child(UIKit.button("SEEDED RUN", func():
		start_run.emit(RNG.code_to_seed(_seed_edit.text), "SEED " + _seed_edit.text.to_upper()), 20, 200))
	col.add_child(seed_row)
	col.add_child(_menu_button("SETTINGS", func(): open_settings.emit()))

	var meta := SaveManager.meta
	var info := "RUNS %d   ESCAPES %d   BEST DEADLINE %d" % [int(meta.get("runs", 0)), int(meta.get("wins", 0)),
		int(meta.get("best_deadline", 0))]
	var foot := UIKit.label(info + "\nNO REAL MONEY. NO ADS. JUST DEBT.   v" + str(ProjectSettings.get_setting("application/config/version")),
		20, UIKit.AMBER_DIM)
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	foot.offset_left = 40
	foot.offset_top = -60
	foot.offset_bottom = -16
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(foot)


func _menu_button(text: String, cb: Callable) -> Button:
	var b := UIKit.button(text, cb, 20, 416)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return b


func _process(delta: float) -> void:
	_time += delta
	# A faint dying-neon flicker on the title.
	var f := 1.0
	if fmod(_time, 5.3) < 0.12 or fmod(_time, 7.9) < 0.06:
		f = 0.35
	_title.modulate = Color(f, f, f, 1.0)
