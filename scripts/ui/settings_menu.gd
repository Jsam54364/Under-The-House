class_name SettingsMenu
extends RefCounted
## Settings modal: volume sliders (master, SFX, ambience, music), scanlines, haptics,
## PS1 wobble, FPS counter, plus debug menu and abandon run.

static func open(parent: Node, view: RetroView, on_debug: Callable, on_abandon: Callable) -> Control:
	var m := UIKit.modal(parent, 592)
	var box: VBoxContainer = m["box"]
	var root: Control = m["root"]
	box.add_child(UIKit.label("SETTINGS", 40, UIKit.AMBER, HORIZONTAL_ALIGNMENT_CENTER))
	var s := SaveManager.settings()
	for pair in [["MASTER", "master"], ["SFX", "sfx"], ["AMBIENCE", "ambience"], ["MUSIC", "music"]]:
		var row := HBoxContainer.new()
		var l := UIKit.label(pair[0], 20)
		l.custom_minimum_size = Vector2(170, 0)
		row.add_child(l)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = float(s.get(pair[1], 0.8))
		sl.custom_minimum_size = Vector2(300, 36)
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var key: String = pair[1]
		sl.value_changed.connect(func(v: float) -> void:
			SaveManager.settings()[key] = v
			AudioManager.apply_settings(SaveManager.settings()))
		sl.drag_ended.connect(func(_c: bool) -> void:
			SaveManager.save_meta()
			AudioManager.play("blip", 1.0, -4.0))
		row.add_child(sl)
		box.add_child(row)
	var toggles := GridContainer.new()
	toggles.columns = 2
	toggles.add_theme_constant_override("h_separation", 12)
	toggles.add_theme_constant_override("v_separation", 12)
	box.add_child(toggles)
	_toggle(toggles, "SCANLINES", "scanlines", func(on: bool) -> void: view.set_scanlines(on))
	_toggle(toggles, "HAPTICS", "haptics", func(_on: bool) -> void: AudioManager.haptic(40))
	_toggle(toggles, "PS1 WOBBLE", "jitter", func(on: bool) -> void: view.set_jitter(1.0 if on else 0.0), true)
	_toggle(toggles, "SHOW FPS", "show_fps", func(_on: bool) -> void: pass)
	var px := Button.new()
	px.focus_mode = Control.FOCUS_NONE
	px.custom_minimum_size = Vector2(260, 48)
	var cur := [int(SaveManager.settings().get("pixels", 0))]
	px.text = "PIXELS: %s" % RetroView.PIXEL_NAMES[cur[0]]
	px.pressed.connect(func() -> void:
		cur[0] = (cur[0] + 1) % RetroView.PIXEL_NAMES.size()
		px.text = "PIXELS: %s" % RetroView.PIXEL_NAMES[cur[0]]
		SaveManager.set_setting("pixels", cur[0])
		AudioManager.play("button", 1.0, -6.0)
		view.set_pixel_mode(cur[0]))
	toggles.add_child(px)
	var row2 := HBoxContainer.new()
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	row2.add_child(UIKit.button("DEBUG", func() -> void:
		UIKit.close_modal(root)
		on_debug.call(), 20, 160))
	if GameState.run_active:
		row2.add_child(_abandon_button(root, on_abandon))
	row2.add_child(UIKit.button("CLOSE", func() -> void: UIKit.close_modal(root), 20, 160))
	box.add_child(row2)
	return root


static func _toggle(parent: Control, label: String, key: String, cb: Callable, numeric := false) -> void:
	var on: bool = float(SaveManager.settings().get(key, 0.0)) > 0.0 if numeric else bool(SaveManager.settings().get(key, false))
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = on
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(260, 48)
	b.text = "%s: %s" % [label, "ON" if on else "OFF"]
	b.toggled.connect(func(p: bool) -> void:
		b.text = "%s: %s" % [label, "ON" if p else "OFF"]
		SaveManager.set_setting(key, (1.0 if p else 0.0) if numeric else p)
		AudioManager.play("button", 1.0, -6.0)
		cb.call(p))
	parent.add_child(b)


static func _abandon_button(root: Control, on_abandon: Callable) -> Button:
	var b := UIKit.button("ABANDON RUN", func() -> void: pass, 20, 200)
	b.add_theme_color_override("font_color", UIKit.RED)
	var armed := [false]
	b.pressed.connect(func() -> void:
		if not armed[0]:
			armed[0] = true
			b.text = "REALLY?"
			return
		UIKit.close_modal(root)
		on_abandon.call())
	return b
