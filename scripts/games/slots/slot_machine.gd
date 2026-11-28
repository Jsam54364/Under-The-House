class_name SlotMachine
extends GameMachine
## DEAD MAN'S REELS: a 5x3 slot machine played by touch, like the real thing.
##   FULL / SHORT buttons     buy this round's spins (the screen shows both offers)
##   SPIN button or lever     spin (one spin from the package)
##   Side boards              tap to read: symbols (pays, chance, rarity) and patterns
##   Shelves under the boards your charms: tap one to look at it (and sell it)
##   Coin tray                jingle your coins
## A line pays symbol value x pattern multiplier; three cursed Eyes void the spin.
## Values, chances and multipliers include every charm (CharmSystem.slot_mods()).

const MODEL := preload("res://assets/models/slots.glb")
const CONFIG := preload("res://data/slots/slot_config.tres")
const SYMBOLS_TEX := preload("res://assets/textures/symbols.png")

## Tapped a charm on the shelves.
signal charm_tapped(id: StringName, node: Node3D)

var config: SlotConfig = CONFIG
var screen: SlotScreen
var symbols_board: SlotBoard
var patterns_board: SlotBoard
var spiller: CoinSpiller
var shelf: CharmShelf
var lever: Node3D
var beacon: Node3D
var buttons: Dictionary = {}       # id -> Node3D
var boards: Dictionary = {}        # "symbols"/"patterns" -> Node3D (the board object)
var screen_light: OmniLight3D
var beacon_light: OmniLight3D
var marquee_mat: ShaderMaterial
var beacon_mat: ShaderMaterial
var screen_mat: ShaderMaterial
var board_mats: Array[ShaderMaterial] = []

## Live numbers after modifiers (boards and scoring read these).
var eff_values: Array[float] = []
var eff_chances: Array[float] = []
var eff_weights: Array[float] = []
var eff_mults: Dictionary = {}
var eff_luck := 0.0

## Debug: force the next grid ("jackpot", "void") for testing.
var force_next := ""

var _time := 0.0
var _landing_ctx: PlayContext
var _landing_grid: Array = []
var _win_glow := 0.0
var _tick_cooldown := 0.0


func _init() -> void:
	station = "Slots"
	display_name = "DEAD MAN'S REELS"


func _ready() -> void:
	var model: Node3D = MODEL.instantiate()
	add_child(model)
	var screens := MaterialLib.apply(model)
	lever = model.find_child("Lever", true, false)
	beacon = model.find_child("Beacon", true, false)
	marquee_mat = MaterialLib.get_material("marquee_slots")
	beacon_mat = MaterialLib.get_material("beacon")
	_refresh_effective()

	screen = SlotScreen.new()
	screen_mat = _make_screen(screens, "screen_slots", screen, Vector2i(SlotScreen.W, SlotScreen.H))
	screen.setup(config, SYMBOLS_TEX)
	screen.reel_ticked.connect(_on_tick)
	screen.reel_stopped.connect(_on_reel_stopped)
	symbols_board = SlotBoard.new()
	patterns_board = SlotBoard.new()
	board_mats.append(_make_screen(screens, "screen_symbols", symbols_board, Vector2i(SlotBoard.W, SlotBoard.H)))
	board_mats.append(_make_screen(screens, "screen_patterns", patterns_board, Vector2i(SlotBoard.W, SlotBoard.H)))
	symbols_board.setup(SlotBoard.Kind.SYMBOLS, self, SYMBOLS_TEX)
	patterns_board.setup(SlotBoard.Kind.PATTERNS, self, SYMBOLS_TEX)
	_sync_screen()

	spiller = CoinSpiller.new()
	add_child(spiller)
	var spawn := model.find_child("CoinSpawn", true, false) as Node3D
	if spawn:
		spiller.position = spawn.position

	screen_light = OmniLight3D.new()
	screen_light.light_color = Color(1.0, 0.62, 0.25)
	screen_light.light_energy = 0.45
	screen_light.omni_range = 1.4
	screen_light.position = Vector3(0, 1.25, 0.45)
	add_child(screen_light)
	beacon_light = OmniLight3D.new()
	beacon_light.light_color = Color(1.0, 0.15, 0.08)
	beacon_light.light_energy = 0.0
	beacon_light.omni_range = 2.2
	beacon_light.position = Vector3(0, 2.15, 0.1)
	add_child(beacon_light)

	shelf = CharmShelf.new()
	add_child(shelf)
	shelf.setup(model, station)
	shelf.charm_tapped.connect(func(id: StringName, n: Node3D) -> void: charm_tapped.emit(id, n))

	_setup_interactables(model)
	EventBus.coins_changed.connect(func(_v, _d) -> void: _sync_screen())
	EventBus.plays_changed.connect(func(_v, _m) -> void: _sync_screen())
	EventBus.round_started.connect(func(_d, _r) -> void:
		screen.message = ""
		_sync_screen())
	EventBus.slot_mods_changed.connect(_refresh_effective)
	EventBus.charms_changed.connect(_refresh_effective)
	EventBus.on_deposit.connect(func(_n: int) -> void:
		if GameState.coins <= 0:
			spiller.clear_coins())


func _make_screen(screens: Dictionary, mat_name: String, canvas: Node2D, size: Vector2i) -> ShaderMaterial:
	var vp := SubViewport.new()
	vp.size = size
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if canvas is SlotScreen else SubViewport.UPDATE_ONCE
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	add_child(vp)
	vp.add_child(canvas)
	if not screens.has(mat_name):
		return null
	var info: Dictionary = screens[mat_name]
	var mat := MaterialLib.make_screen_material(vp.get_texture(), Vector2(size))
	(info["mesh"] as MeshInstance3D).set_surface_override_material(info["surface"], mat)
	return mat


func _setup_interactables(model: Node3D) -> void:
	var body := Interactable.wrap(model, &"goto", station, display_name, Callable(), 0.02, false, true)
	body.travel = true
	var buying := func() -> bool: return not busy and GameState.run_active and GameState.needs_spins
	if lever:
		var it := Interactable.wrap(lever, &"pull", station, "PULL", can_play)
		it.reason_fn = _pull_reason
		it.activated.connect(_on_tap)
	for id in [&"BtnFull", &"BtnShort", &"BtnSpin"]:
		var n := model.find_child(String(id), true, false) as Node3D
		if n == null:
			continue
		buttons[id] = n
		var act: StringName = {&"BtnFull": &"buy_full", &"BtnShort": &"buy_short", &"BtnSpin": &"pull"}[id]
		var it2 := Interactable.wrap(n, act, station, "", buying if act != &"pull" else can_play, 0.025)
		it2.reason_fn = _pull_reason if act == &"pull" else _buy_reason
		it2.activated.connect(_on_tap)
	for pair in [["SymbolsBoard", &"look_symbols", "SYMBOLS"], ["PatternsBoard", &"look_patterns", "PATTERNS"]]:
		var b := model.find_child(pair[0], true, false) as Node3D
		if b == null:
			continue
		boards[pair[1]] = b
		var it3 := Interactable.wrap(b, pair[1], station, "", Callable(), 0.01)
		it3.glint = true
		it3.activated.connect(_on_tap)
	var tray := Node3D.new()
	tray.name = "TrayHit"
	model.add_child(tray)
	var tray_mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.5, 0.12, 0.17)
	tray_mesh.mesh = bm
	tray_mesh.visible = false
	tray.add_child(tray_mesh)
	tray.position = Vector3(0, 0.68, 0.395)
	var it4 := Interactable.wrap(tray, &"jingle", station, "", Callable(), 0.0, false)
	it4.activated.connect(_on_tap)


func _on_tap(it: Interactable) -> void:
	do_action(it.id)


func _pull_reason() -> String:
	if busy or not GameState.run_active:
		return ""
	if GameState.needs_spins:
		return "BUY SPINS FIRST: FULL OR SHORT"
	if GameState.plays_left <= 0:
		return "NO SPINS LEFT. SEE THE HOUSE."
	return ""


func _buy_reason() -> String:
	if busy or not GameState.run_active:
		return ""
	if not GameState.needs_spins:
		return "THIS ROUND'S SPINS ARE BOUGHT"
	return ""


func status_text() -> String:
	return "FULL OR SHORT BUYS SPINS  •  SPIN OR THE LEVER PLAYS  •  TAP A BOARD OR CHARM"


func do_action(id: StringName) -> void:
	match id:
		&"pull":
			_press_button(&"BtnSpin")
			start_play()
		&"buy_full", &"buy_short":
			var kind := "full" if id == &"buy_full" else "short"
			_press_button(&"BtnFull" if kind == "full" else &"BtnShort")
			_buy(kind)
		&"look_symbols", &"look_patterns":
			look_requested.emit(boards.get(id))
			AudioManager.play("blip", 0.9, -8.0)
		&"jingle":
			for i in 4:
				get_tree().create_timer(i * 0.07).timeout.connect(func(): AudioManager.play_coin(randf_range(0.9, 1.2), -8.0))
			EventBus.tooltip.emit("%s¢ IN HAND" % Fmt.coins(GameState.coins))


func _press_button(id: StringName) -> void:
	var n: Node3D = buttons.get(id)
	if n == null:
		return
	var base: Vector3 = n.get_meta("base_pos", n.position)
	n.set_meta("base_pos", base)
	var t := create_tween()
	t.tween_property(n, "position", base - n.basis.y * 0.012, 0.05)
	t.tween_property(n, "position", base, 0.14)


func _buy(kind: String) -> void:
	if busy or not GameState.needs_spins:
		return
	var offer := GameState.buy_spins(kind)
	if offer.is_empty():
		var cost := GameState.package_cost(kind)
		AudioManager.play("thunk", 0.8, -6.0)
		EventBus.tooltip.emit("NOT ENOUGH COINS (%s¢)" % Fmt.coins(cost))
		return
	AudioManager.play("kaching", 1.2, -6.0)
	AudioManager.play_coin(1.0, -6.0)
	EventBus.tooltip.emit("%d SPINS  -%s¢  +%d ¤" % [int(offer["spins"]), Fmt.coins(int(offer["cost"])), int(offer["tickets"])])
	screen.message = "%d SPINS. GOOD LUCK." % int(offer["spins"])
	screen.message_color = SlotScreen.AMBER
	screen.idle_attract = true
	_win_glow = 0.6
	_sync_screen()
	if kind == "short":
		EventBus.house_says.emit(["IN A HURRY?", "SHORT AND SWEET.", "COWARD'S PACKAGE."].pick_random(), &"smug")


func _sync_screen() -> void:
	if screen == null:
		return
	screen.hand = GameState.coins
	screen.plays = GameState.plays_left
	screen.plays_max = maxi(GameState.plays_max, 1)
	screen.round_text = "ROUND %d/%d" % [GameState.round_i, GameState.rounds_per_deadline()]
	screen.offers = GameState.spin_offers() if GameState.needs_spins and GameState.run_active else []


func _refresh_effective() -> void:
	var mods := CharmSystem.slot_mods()
	eff_values = SlotLogic.values(config, mods)
	eff_weights = SlotLogic.weights(config, mods)
	eff_chances = SlotLogic.chances(config, mods)
	eff_mults = SlotLogic.multipliers(config, mods)
	eff_luck = float(mods.get("luck", 0.0))
	_sync_screen()


# ------------------------------------------------------------------ the play

func start_play() -> bool:
	if not can_play():
		AudioManager.play("thunk", 0.8, -6.0)
		var why := _pull_reason()
		if why != "":
			EventBus.tooltip.emit(why)
		return false
	_set_busy(true)
	GameState.spend_play()
	GameState.stats["spins"] += 1
	# The whole spin is decided now (reels, lines, charms); the rest plays it back.
	var spin := SlotSpin.resolve(config, RNG.stream("slots"), RNG.stream("charms"), GameState.plays_left == 0, force_next)
	force_next = ""
	var ctx: PlayContext = spin["ctx"]
	EventBus.on_play_start.emit(ctx)
	focus_requested.emit(true)
	_play(spin)
	return true


func _symbol_index(id: StringName) -> int:
	return SlotSpin.index_of(config, id)


func _play(spin: Dictionary) -> void:
	var ctx: PlayContext = spin["ctx"]
	var grid: Array = spin["grid"]
	var result: Dictionary = spin["result"]
	await _pull_lever()
	_sync_screen()
	_landing_ctx = ctx
	_landing_grid = grid
	screen.spin(grid, RNG.stream("slots_visual"))
	await screen.all_stopped
	await get_tree().create_timer(0.25).timeout
	if result["voided"]:
		await _present_void(ctx)
	else:
		await _present_lines(ctx, result["lines"])
		await _present_triggers(spin["triggers"])
	_finish(ctx, spin["after"])


func _pull_lever() -> void:
	AudioManager.play("lever", 1.0, 0.0)
	AudioManager.haptic(30, 0.4)
	if lever:
		var t := create_tween()
		t.tween_property(lever, "rotation:x", 1.05, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		t.tween_interval(0.12)
		t.tween_property(lever, "rotation:x", 0.0, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		await get_tree().create_timer(0.3).timeout
	_shake(0.25)


func _present_void(ctx: PlayContext) -> void:
	ctx.voided = true
	GameState.stats["voids"] += 1
	screen.cursed_pulse = true
	screen.message = "THE EYES ARE OPEN. VOID."
	screen.message_color = Color(0.85, 0.35, 1.0)
	screen.void_flash = 1.0
	symbols_board.flash(_symbol_index(&"eye"), 2.0)
	AudioManager.play("void", 1.0, 0.0)
	_shake(0.5)
	var view := _view()
	if view:
		view.chroma_kick(2.0)
	EventBus.house_says.emit(["THE EYES SEE YOU.", "VOID. MINE.", "CURSED. HA."].pick_random(), &"laugh")
	await get_tree().create_timer(1.6).timeout


func _present_lines(ctx: PlayContext, lines: Array) -> void:
	if lines.is_empty():
		screen.message = ["NOTHING.", "SO CLOSE.", "AGAIN?", "THE REELS SAY NO."].pick_random()
		screen.message_color = SlotScreen.AMBER_DIM
		await get_tree().create_timer(0.5).timeout
		return
	var step := 0
	for line in lines:
		EventBus.on_line_scored.emit(ctx, line)
		var pay := float(line["value"])
		var sym: SymbolData = config.symbols[line["symbol"]]
		var p: PatternData = line["pattern"]
		screen.highlight_cells = line["cells"]
		screen.highlight_color = sym.color
		screen.highlight_label = "+%s" % Fmt.coins(int(pay))
		screen.dim_others = true
		screen.message = "%s  %s×%s" % [p.display_name, _num(line["sym_value"]), _num(line["mult"])]
		screen.message_color = sym.color
		symbols_board.flash(line["symbol"])
		patterns_board.flash(p.id)
		AudioManager.play_chain_bell(step)
		_win_glow = minf(1.0, _win_glow + 0.35)
		_shake(0.08 + 0.04 * step)
		if p.full_grid:
			GameState.stats["jackpots"] += 1
		step += 1
		await get_tree().create_timer(maxf(0.34, 0.65 - step * 0.05)).timeout
	var payout := ctx.payout
	var ratio := _ratio(payout)
	if ratio >= 8.0:
		# A beat of silence, then everything at once.
		screen.message = "..."
		AudioManager.silence(0.45)
		await get_tree().create_timer(0.5).timeout


## Charm effects on this payout: each charm hops on its shelf and the screen says what
## it did ("SEA SHELL +12¢", "LAST CALL X3").
func _present_triggers(triggers: Array) -> void:
	var step := 0
	for t in triggers:
		var c := CharmSystem.get_charm(t["id"])
		if c == null:
			continue
		shelf.bump(t["id"])
		screen.highlight_cells = []
		screen.dim_others = false
		screen.message = "%s %s" % [c.display_name, t["text"]]
		screen.message_color = c.rarity_color()
		EventBus.tooltip.emit("%s %s" % [c.display_name, t["text"]])
		AudioManager.play_chain_bell(4 + step, -4.0)
		AudioManager.play("blip", 1.4 + step * 0.1, -6.0)
		_win_glow = minf(1.0, _win_glow + 0.3)
		_shake(0.1)
		step += 1
		await get_tree().create_timer(0.55).timeout


## After the payout: streaks grow, chalk marks add up, wishbones snap.
func _present_after(events: Array) -> void:
	for e in events:
		var c := CharmSystem.get_charm(e["id"])
		if c == null:
			continue
		if e.get("broke", false):
			shelf.shatter(e["id"])
			AudioManager.play("crunch", 1.6, -6.0)
			_shake(0.2)
			EventBus.tooltip.emit("%s %s" % [c.display_name, e["text"]])
			EventBus.house_says.emit(["SNAP. HA.", "LUCK RUNS OUT.", "THAT WAS MINE ANYWAY."].pick_random(), &"laugh")
			await get_tree().create_timer(0.5).timeout
		else:
			shelf.bump(e["id"])


## How big a win feels: payout against the price of a full package at this deadline.
func _ratio(payout: int) -> float:
	return float(payout) / maxf(1.0, float(GameState.package_cost("full")))


func _finish(ctx: PlayContext, after: Array = []) -> void:
	EventBus.on_payout.emit(ctx)
	var payout := ctx.payout
	screen.highlight_cells = []
	screen.dim_others = false
	if payout > 0:
		var ratio := _ratio(payout)
		GameState.add_coins(payout)
		screen.message = "PAID %s¢" % Fmt.coins(payout)
		screen.message_color = SlotScreen.AMBER
		var t := create_tween()
		t.tween_property(screen, "win_shown", float(payout), clampf(0.4 + ratio * 0.08, 0.4, 2.0)) \
			.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		spiller.spill(clampi(int(ceil(sqrt(ratio) * 5.0)), 3, CoinSpiller.MAX_COINS))
		AudioManager.play("cascade", clampf(1.15 - ratio * 0.01, 0.8, 1.15), -2.0 if ratio >= 3.0 else -7.0)
		_win_glow = 1.0
		var surge := clampf((ratio - 2.0) / 6.0, 0.0, 3.0)
		if ratio >= 3.0:
			EventBus.big_win.emit(payout, ratio)
			_shake(clampf(0.2 + ratio * 0.04, 0.2, 1.0))
			var room := _room()
			if room:
				room.do_surge(surge)
			var view := _view()
			if view:
				view.flash(clampf(ratio / 25.0, 0.05, 0.6))
			if ratio >= 8.0:
				AudioManager.play("surge", 1.0, -4.0)
				AudioManager.play("kaching", 1.1, 0.0)
			AudioManager.haptic(clampi(int(ratio * 12.0), 40, 400), 0.9)
		else:
			AudioManager.haptic(25, 0.3)
		if ratio >= 10.0:
			EventBus.house_says.emit(["...LUCKY.", "ENJOY IT WHILE IT LASTS.", "MY COINS. FOR NOW."].pick_random(), &"annoyed")
	elif not ctx.voided:
		screen.win_shown = 0.0
	await _present_after(after)
	CharmSystem.commit_after(after)
	await get_tree().create_timer(0.45).timeout
	focus_requested.emit(false)
	_set_busy(false)
	_sync_screen()
	GameState.play_done()
	play_finished.emit(ctx)
	if GameState.plays_left <= 0:
		screen.message = "NO SPINS LEFT"
		EventBus.house_says.emit(["OUT OF SPINS. COME. PAY.", "COME TO ME.", "SETTLE UP."].pick_random(), &"smug")
	else:
		screen.idle_attract = payout <= 0


func _num(v: Variant) -> String:
	var f := float(v)
	return str(int(round(f))) if is_equal_approx(f, round(f)) else "%.1f" % f


func _on_reel_stopped(col: int) -> void:
	AudioManager.play("reel_stop", randf_range(0.95, 1.05) - col * 0.02, -2.0)
	_shake(0.12)
	if _landing_ctx == null:
		return
	for r in config.rows:
		EventBus.on_symbol_landed.emit(_landing_ctx, config.symbols[_landing_grid[col][r]], Vector2i(col, r))


func _on_tick() -> void:
	if _tick_cooldown <= 0.0:
		_tick_cooldown = 0.035
		AudioManager.play("tick", randf_range(0.95, 1.08), -12.0)


func _shake(amount: float) -> void:
	var cam := get_viewport().get_camera_3d() as StationCamera
	if cam:
		cam.add_trauma(amount)


func _view() -> RetroView:
	return get_viewport().get_parent() as RetroView


func _room() -> Room:
	return get_parent() as Room


func _process(delta: float) -> void:
	_time += delta
	_tick_cooldown -= delta
	# Marquee: slow chase while idle, hard pulses on wins.
	_win_glow = maxf(0.0, _win_glow - delta * 0.6)
	var idle := 0.15 * sin(_time * 2.2)
	var win := _win_glow * (0.6 + 0.4 * sin(_time * 22.0))
	var p := power()
	marquee_mat.set_shader_parameter("glow_pulse", (idle + win * 1.5) * p + (p - 1.0))
	beacon_mat.set_shader_parameter("emission_energy", (0.25 + win * 4.0) * p)
	beacon_light.light_energy = win * 1.2 * p
	if beacon:
		beacon.rotation.y += delta * (0.5 + _win_glow * 12.0)
	screen_light.light_energy = (0.45 + win * 0.6) * p
	if screen_mat:
		screen_mat.set_shader_parameter("power", p)
	for m in board_mats:
		if m:
			m.set_shader_parameter("power", p)
