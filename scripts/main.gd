extends Node
## Builds the game (retro render pipeline, room, machines, camera, overlay, menus) and
## runs the flow: title -> run -> rounds (summaries on The House's CRT) -> death/escape.
##
## Input is diegetic: drag to look around the room, tap a machine to sit at it, then
## tap its parts (buttons, lever, boards, charms, keys, crank). LEAVE (bottom left, or
## the back button) stands you up again. Props (door, phone, TV, clock) work any time.

const STATION_LABELS := {"Slots": "DEAD MAN'S REELS", "House": "THE HOUSE", "Shop": "CURIOS & CHARMS",
	"Blackjack": "HOLLIS DEALS 21", "Roulette": "WHEEL OF RUIN", "Poker": "DRAW OR DIE"}
const HINTS := {
	"Free": "DRAG TO LOOK AROUND  •  TAP A MACHINE TO USE IT",
	"Slots": "BUY SPINS: FULL OR SHORT  •  THEN SPIN  •  TAP A BOARD OR A CHARM TO READ IT",
	"House": "DEPOSIT ALL / HALF  •  PAY THE DEBT  •  TURN THE CRANK TO END THE ROUND",
	"Shop": "TAP A CHARM TO READ IT  •  PRESS ITS BUTTON TWICE TO BUY  •  REROLL FOR NEW STOCK",
	"Blackjack": "OUT OF ORDER. HOLLIS IS STILL BEING WOUND UP.",
	"Roulette": "OUT OF ORDER. THE WHEEL IS JAMMED.",
	"Poker": "OUT OF ORDER. SOMEONE TOOK THE DECK.",
}

var view: RetroView
var room: Room
var cam: StationCamera
var hud: Hud
var ui: CanvasLayer
var slots: SlotMachine
var house: TheHouse
var shop: CurioShop
var machines: Dictionary = {}

var _title: TitleScreen
var _modal: Control
var _sequence := false
var _press_pos := Vector2.ZERO
var _pressing := false
var _dragged := false
var _inspecting := false         # looking at one of your own charms up close
var _dread_key := -1
var _active_machine: GameMachine
var _hinted: Dictionary = {}


func _ready() -> void:
	view = RetroView.new()
	add_child(view)
	view.set_pixel_mode(int(SaveManager.settings().get("pixels", 0)))
	room = Room.new()
	view.world_root.add_child(room)

	slots = SlotMachine.new()
	room.place(slots, "Slots")
	house = TheHouse.new()
	room.place(house, "House")
	room.place(DecorMachine.new("res://assets/models/blackjack.glb", "Blackjack"), "Blackjack")
	room.place(DecorMachine.new("res://assets/models/roulette.glb", "Roulette"), "Roulette")
	room.place(DecorMachine.new("res://assets/models/poker.glb", "Poker"), "Poker")
	shop = CurioShop.new()
	room.place(shop, "Shop")
	machines = {"Slots": slots, "House": house, "Shop": shop}

	cam = StationCamera.new()
	view.world_root.add_child(cam)
	cam.setup(room.anchors)
	cam.current = true
	cam.station_changed.connect(_on_station_changed)

	hud = Hud.new()
	add_child(hud)
	hud.menu_pressed.connect(_open_settings)
	hud.leave_pressed.connect(_leave)
	hud.sell_pressed.connect(_sell)
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)

	slots.focus_requested.connect(func(on: bool) -> void: cam.set_focus(on))
	slots.look_requested.connect(func(target: Node3D) -> void:
		if cam.looking:
			_stop_looking()
		else:
			cam.look_at_node(target))
	slots.charm_tapped.connect(_inspect_owned)
	shop.inspect_requested.connect(_inspect_shop)
	shop.bought.connect(func(_id: StringName) -> void: hud.hide_card())
	EventBus.play_busy_changed.connect(func(_b: bool) -> void: _update_leave())
	house.end_round_requested.connect(_end_round)
	house.pay_requested.connect(_pay_early)
	EventBus.plays_changed.connect(func(_v, _m): _check_dread())
	EventBus.round_started.connect(func(d: int, r: int) -> void: room.set_chalk(d, r, GameState.rounds_per_deadline()))

	var s := SaveManager.settings()
	view.set_scanlines(bool(s.get("scanlines", false)))
	view.set_jitter(float(s.get("jitter", 1.0)))
	get_tree().root.go_back_requested.connect(_on_back)
	AudioManager.start_ambience()
	_show_title()


# ------------------------------------------------------------------ title & run start

func _title_shot() -> Transform3D:
	var a: Transform3D = room.anchors.get("House", Transform3D())
	return Transform3D(Basis(), a * Vector3(-0.55, 1.05, 1.75)).looking_at(a * Vector3(0.05, 1.95, 0.0), Vector3.UP)


func _show_title() -> void:
	_reset_world()
	hud.set_in_run(false)
	Interactable.current_station = ""
	cam.set_override(_title_shot(), true)
	_title = TitleScreen.new()
	ui.add_child(_title)
	_title.start_run.connect(start_new_run)
	_title.continue_run.connect(_continue_run)
	_title.open_settings.connect(_open_settings)


func start_new_run(seed_value: int, label := "") -> void:
	_close_title()
	_close_modal()
	_reset_world()
	GameState.new_run(seed_value)
	_enter_run()
	if label != "":
		hud.toast(label, UIKit.GREEN, Vector2(0.5, 0.3), 30)


func _continue_run() -> void:
	_close_title()
	_reset_world()
	if not SaveManager.load_run():
		SaveManager.clear_run()
		_show_title()
		return
	_enter_run()


func _enter_run() -> void:
	hud.set_in_run(true)
	_hinted.clear()
	room.set_chalk(GameState.deadline, GameState.round_i, GameState.rounds_per_deadline())
	cam.set_override(null)
	cam.leave(true)
	cam.face("Slots")
	_update_leave()
	if int(SaveManager.meta.get("runs", 0)) < 3:
		hud.show_hint(HINTS["Free"], 8.0)


func _close_title() -> void:
	if is_instance_valid(_title):
		_title.queue_free()
	_title = null


func _reset_world() -> void:
	_sequence = false
	room.power = 1.0
	room.flicker_enabled = true
	view.set_fade(0.0)
	view.set_red_tint(0.0)
	house.stare = 0.0
	house.jaw_force = 0.0
	AudioManager.start_ambience()


# ------------------------------------------------------------------ stations & input

func _on_station_changed(_i: int, station: String) -> void:
	if _active_machine:
		_active_machine.on_station_exit()
	_active_machine = machines.get(station)
	Interactable.current_station = station
	_inspecting = false
	hud.hide_card()
	_update_leave()
	if _active_machine:
		_active_machine.on_station_enter()
	if station == "":
		AudioManager.play("blip", 0.6, -14.0)
		return
	AudioManager.play("blip", 0.75 + maxi(cam.index, 0) * 0.06, -12.0)
	if GameState.run_active:
		hud.flash_station(STATION_LABELS.get(station, station))
		# First few runs: explain what can be tapped here, once per station per run.
		if int(SaveManager.meta.get("runs", 0)) < 3 and not _hinted.has(station):
			_hinted[station] = true
			hud.show_hint(HINTS.get(station, ""), 7.0)


## Sit down at a machine (from free look).
func engage(station: String) -> void:
	if _sequence or GameState.busy or not GameState.run_active:
		return
	cam.engage(station)


func _leave() -> void:
	if _sequence or GameState.busy or not cam.engaged():
		return
	cam.leave()


func _update_leave() -> void:
	hud.set_leave_visible(GameState.run_active and cam.engaged() and not GameState.busy and not _sequence)


func _stop_looking() -> void:
	cam.stop_looking()
	if _inspecting:
		_inspecting = false
		hud.hide_card()


## Tapped one of your own charms on the shelves: look at it, show its card and SELL.
func _inspect_owned(id: StringName, node: Node3D) -> void:
	var c := CharmSystem.get_charm(id)
	if c == null or GameState.busy:
		return
	cam.look_at_node(node, 0.3 * node.global_basis.get_scale().x, CharmVisuals.CENTER + Vector3(-0.06, 0, 0))
	_inspecting = true
	hud.show_card(c, "owned", "left")
	AudioManager.play("blip", 1.2, -8.0)


## Picked a charm at CURIOS: show its card (and zoom if the charm itself was tapped).
func _inspect_shop(id: StringName, node: Node3D, slot: int, zoom: bool) -> void:
	var c := CharmSystem.get_charm(id)
	if c == null:
		return
	var why := GameState.shop_block_reason(slot)
	var note := "PRESS ITS BUTTON AGAIN TO BUY." if why == "" else why
	if zoom and node:
		cam.look_at_node(node, 0.3 * node.global_basis.get_scale().x, CharmVisuals.CENTER + Vector3(-0.06, 0, 0))
		hud.show_card(c, "shop", "left", note)
	else:
		hud.show_card(c, "shop", "right" if slot < 2 else "left", note)


func _sell(id: StringName) -> void:
	var c := CharmSystem.get_charm(id)
	if c == null or GameState.busy:
		return
	var n := slots.shelf.node_for(id)
	var got := GameState.sell_charm(id)
	if got <= 0:
		return
	if n:
		AudioManager.play("kaching", 0.8, -6.0)
	hud.show_tooltip("SOLD %s  +%d ¤" % [c.display_name, got])
	_stop_looking()


func _on_back() -> void:
	if _modal_open():
		_close_modal()
	elif cam.looking:
		_stop_looking()
	elif cam.engaged() and GameState.run_active:
		_leave()
	elif GameState.run_active:
		_open_settings()


func _unhandled_input(event: InputEvent) -> void:
	if _sequence or _modal_open() or is_instance_valid(_title) or not GameState.run_active:
		return
	var h := get_viewport().get_visible_rect().size.y
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressing = true
			_dragged = false
			_press_pos = event.position
		elif _pressing:
			_pressing = false
			if not _dragged:
				tap_at(event.position)
	elif event is InputEventMouseMotion and _pressing:
		# Drag to look around (or glance, while sitting at a machine).
		if not _dragged and (event.position - _press_pos).length() > 14.0 * h / 540.0:
			_dragged = true
			cam.drag((event.position - _press_pos) / h)
		elif _dragged:
			cam.drag(event.relative / h)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_LEFT, KEY_A:
				cam.drag(Vector2(-0.2, 0))
			KEY_RIGHT, KEY_D:
				cam.drag(Vector2(0.2, 0))
			KEY_UP, KEY_W:
				cam.drag(Vector2(0, -0.1))
			KEY_DOWN, KEY_S:
				cam.drag(Vector2(0, 0.1))
			KEY_ESCAPE, KEY_BACKSPACE:
				_on_back()
			KEY_SPACE, KEY_ENTER:
				if cam.station_name() == "Slots":
					slots.do_action(&"pull")


## Raycast a tap (in overlay/screen coordinates) into the 3D room.
func tap_at(screen_pos: Vector2) -> void:
	var hits := pick(screen_pos)
	if cam.looking:
		# Any tap while reading a board or a charm steps back (tapping it toggles).
		_stop_looking()
		return
	var here := cam.station_name()
	if here != "":
		# Sitting at a machine: its controls win over anything else along the ray (a
		# neighbour's box can poke into view), then room props. Other machines wait
		# until you LEAVE.
		for it: Interactable in hits:
			if not it.travel and it.station == here:
				_activate(it)
				return
		for it: Interactable in hits:
			if it.station == "":
				_activate(it)
				return
		for it: Interactable in hits:
			if it.station != here and machines.has(it.station):
				hud.show_tooltip("◀ LEAVE FIRST")
				return
		return
	# Free look: the nearest thing decides. Machines you can use sit you down; props and
	# out-of-order cabinets just respond.
	for it: Interactable in hits:
		if it.station == "":
			_activate(it)
			return
		if machines.has(it.station):
			engage(it.station)
			return
		if not it.travel:
			_activate(it)
			return


func pick(screen_pos: Vector2) -> Array:
	var vp := view.viewport
	var rect := get_viewport().get_visible_rect().size
	var p := screen_pos / rect * Vector2(vp.size)
	var from := cam.project_ray_origin(p)
	var dir := cam.project_ray_normal(p)
	var space := cam.get_world_3d().direct_space_state
	var hits := []
	var exclude: Array[RID] = []
	for i in 8:
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * 12.0, 1 << (Interactable.LAYER - 1), exclude)
		q.collide_with_areas = true
		q.collide_with_bodies = false
		var r := space.intersect_ray(q)
		if r.is_empty():
			break
		exclude.append(r["rid"])
		var it := r["collider"] as Interactable
		if it:
			hits.append(it)
	return hits


func _activate(it: Interactable) -> void:
	if not it.is_enabled():
		var why := it.disabled_reason()
		if why != "":
			hud.show_tooltip(why)
		AudioManager.play("thunk", 0.9, -8.0)
		it.flash(0.25)
		return
	if it.tooltip != "" and it.id != &"pull":
		hud.show_tooltip(it.tooltip)
	it.press()


func _check_dread() -> void:
	if not GameState.run_active:
		return
	var key := GameState.deadline * 10 + GameState.round_i
	if GameState.round_i >= GameState.rounds_per_deadline() and GameState.shortfall() > 0 and not GameState.needs_spins \
			and GameState.plays_left <= 2 and _dread_key != key:
		_dread_key = key
		AudioManager.dread_swell()


# ------------------------------------------------------------------ round flow

func _end_round() -> void:
	if GameState.busy or _sequence:
		return
	var res := GameState.end_round()
	if res.get("failed", false):
		await _death_sequence(res)
		return
	if res.get("paid", false):
		_celebrate_paid()
	if res.get("won", false):
		await house.present_round(res)
		_show_win()
		return
	await house.present_round(res)
	GameState.continue_after_round()


func _pay_early() -> void:
	if not GameState.can_pay_early():
		return
	var res := GameState.pay_early()
	_celebrate_paid()
	await house.present_round(res)
	if res.get("won", false):
		_show_win()
		return
	GameState.continue_after_round()


func _celebrate_paid() -> void:
	room.do_surge(0.8)
	view.flash(0.2, Color(0.5, 1.0, 0.6))
	for i in 4:
		get_tree().create_timer(0.15 * i).timeout.connect(func(): AudioManager.play_chain_bell(i * 2, -6.0))
	EventBus.house_says.emit(TheHouse.QUIPS["paid"].pick_random(), &"annoyed")


func _show_win() -> void:
	var m := UIKit.modal(ui, 592, 0.6)
	_modal = m["root"]
	var box: VBoxContainer = m["box"]
	box.add_child(UIKit.label("THE FINAL DEBT IS PAID", 40, UIKit.GREEN, HORIZONTAL_ALIGNMENT_CENTER))
	box.add_child(UIKit.label("SOMEWHERE BEHIND YOU, A LOCK CLICKS OPEN.\nTHE HOUSE IS SMILING ANYWAY.", 20, UIKit.AMBER,
		HORIZONTAL_ALIGNMENT_CENTER))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(UIKit.button("ESCAPE", func() -> void:
		_close_modal()
		_escape_sequence(), 20, 220))
	row.add_child(UIKit.button("ENDLESS", func() -> void:
		_close_modal()
		GameState.choose_endless()
		EventBus.house_says.emit("STAY. THE DEBT NEVER ENDS.", &"smug"), 20, 220))
	box.add_child(row)


# ------------------------------------------------------------------ cinematics

func _death_sequence(_res: Dictionary) -> void:
	_sequence = true
	_close_modal()
	_update_leave()
	hud.set_in_run(false)
	cam.go_to_name("House")
	AudioManager.stop_ambience(0.6)
	await get_tree().create_timer(0.8).timeout
	house.screen.flash_message("PAY\nUP", HouseScreen.RED, 8.0)
	AudioManager.play("power_down", 1.0, 0.0)
	room.flicker_enabled = false
	for i in 12:
		room.power = 1.0 if i % 2 == 0 else randf_range(0.0, 0.25)
		await get_tree().create_timer(randf_range(0.04, 0.13)).timeout
	room.power = 0.0
	AudioManager.play("thunk", 0.45, 0.0)
	await get_tree().create_timer(1.5).timeout
	house.stare = 1.0
	AudioManager.play("void", 0.45, -2.0)
	AudioManager.speak("YOUR TAB IS CLOSED.", &"house", 0.55, 0.09)
	var line := UIKit.label("YOUR TAB IS CLOSED.", 40, UIKit.RED, HORIZONTAL_ALIGNMENT_CENTER)
	line.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	line.offset_top = -160
	line.offset_bottom = -100
	line.grow_horizontal = Control.GROW_DIRECTION_BOTH
	ui.add_child(line)
	await get_tree().create_timer(2.4).timeout
	var a: Transform3D = room.anchors.get("House", Transform3D())
	cam.set_override(Transform3D(Basis(), a * Vector3(0.0, 1.55, 0.55)).looking_at(a * Vector3(0, 1.5, 0), Vector3.UP))
	house.jaw_force = 1.0
	await get_tree().create_timer(0.45).timeout
	AudioManager.play("crunch", 1.0, 2.0)
	AudioManager.haptic(500, 1.0)
	cam.add_trauma(1.0)
	view.flash(1.0, Color(1.0, 0.1, 0.05))
	view.chroma_kick(5.0)
	await get_tree().create_timer(0.12).timeout
	view.set_fade(1.0)
	line.queue_free()
	await get_tree().create_timer(1.0).timeout
	_show_results(false)


func _escape_sequence() -> void:
	_sequence = true
	hud.set_in_run(false)
	EventBus.house_says.emit("FINE. GO. YOU'LL BE BACK.", &"annoyed")
	AudioManager.speak("FINE. GO. YOU'LL BE BACK.", &"house", 0.7)
	room.do_surge(2.0)
	var door := Transform3D(Basis(), Vector3(0.6, 1.5, 0.6)).looking_at(Vector3(1.55, 1.1, 2.75), Vector3.UP)
	cam.set_override(door)
	await get_tree().create_timer(1.2).timeout
	AudioManager.play("groan", 1.4, 0.0)
	var t := create_tween()
	t.tween_method(func(v: float) -> void: view.flash(v, Color(1, 1, 0.9)), 0.0, 1.0, 2.0)
	await t.finished
	GameState.choose_escape()
	view.set_fade(0.0)
	_show_results(true)


func _show_results(escaped: bool) -> void:
	_sequence = false
	var stats := GameState.summary_stats()
	var m := UIKit.modal(ui, 592, 0.85 if not escaped else 0.6)
	_modal = m["root"]
	var box: VBoxContainer = m["box"]
	box.add_child(UIKit.label("YOU ESCAPED" if escaped else "COLLECTED", 40, UIKit.GREEN if escaped else UIKit.RED,
		HORIZONTAL_ALIGNMENT_CENTER))
	box.add_child(UIKit.label("THE HOUSE WILL WAIT." if escaped else "THE HOUSE ALWAYS COLLECTS.", 20, UIKit.AMBER_DIM,
		HORIZONTAL_ALIGNMENT_CENTER))
	var rows := [
		["DEADLINE REACHED", str(stats["deadline"]) + (" (ENDLESS)" if stats.get("endless", false) else "")],
		["SPINS", str(stats["spins"])], ["BIGGEST WIN", Fmt.coins(int(stats["biggest_win"])) + "¢"],
		["COINS WON", Fmt.coins(int(stats["coins_won"])) + "¢"], ["DEPOSITED", Fmt.coins(int(stats["deposited"])) + "¢"],
		["INTEREST EARNED", Fmt.coins(int(stats["interest"])) + "¢"], ["JACKPOTS", str(stats["jackpots"])],
		["VOIDED SPINS", str(stats["voids"])], ["SEED", str(stats["seed"])],
	]
	for r in rows:
		var row := HBoxContainer.new()
		var a := UIKit.label(r[0], 20, UIKit.AMBER_DIM)
		a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(a)
		row.add_child(UIKit.label(r[1], 20))
		box.add_child(row)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_child(UIKit.button("AGAIN", func() -> void: start_new_run(RNG.new_random_seed()), 20, 208))
	btns.add_child(UIKit.button("TITLE", func() -> void:
		_close_modal()
		_show_title(), 20, 208))
	box.add_child(btns)


# ------------------------------------------------------------------ menus

func _open_settings() -> void:
	if _modal_open():
		return
	_modal = SettingsMenu.open(ui, view, _open_debug, func() -> void:
		GameState.abandon_run()
		_show_title())


func _open_debug() -> void:
	_modal = DebugMenu.open(ui, self)


func _modal_open() -> bool:
	return is_instance_valid(_modal) and not _modal.is_queued_for_deletion() and _modal.modulate.a > 0.01


func _close_modal() -> void:
	if is_instance_valid(_modal):
		UIKit.close_modal(_modal)
	_modal = null


# ------------------------------------------------------------------ debug hooks

func debug_skip_deadline() -> void:
	_close_modal()
	if GameState.round_i < GameState.rounds_per_deadline():
		_pay_early()
	else:
		_end_round()


func debug_force_slots(kind: String) -> void:
	slots.force_next = kind
	_close_modal()
	cam.engage("Slots")


func debug_die() -> void:
	_close_modal()
	GameState.banked = 0
	GameState.round_i = GameState.rounds_per_deadline()
	_end_round()
