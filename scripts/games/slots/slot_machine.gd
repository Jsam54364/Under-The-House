class_name SlotMachine
extends GameMachine
## DEAD MAN'S REELS: a 5x3 slot machine. Pull costs one play plus the bet. Symbols are
## weighted; patterns pay symbol value x pattern multiplier x bet; three cursed Eyes
## void the spin. Scoring runs through PlayContext and the EventBus so charms can hook in.

const MODEL := preload("res://assets/models/slots.glb")
const CONFIG := preload("res://data/slots/slot_config.tres")
const SYMBOLS_TEX := preload("res://assets/textures/symbols.png")

var config: SlotConfig = CONFIG
var screen: SlotScreen
var spiller: CoinSpiller
var lever: Node3D
var beacon: Node3D
var screen_light: OmniLight3D
var beacon_light: OmniLight3D
var marquee_mat: ShaderMaterial
var beacon_mat: ShaderMaterial
var screen_mat: ShaderMaterial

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

	var vp := SubViewport.new()
	vp.size = Vector2i(SlotScreen.W, SlotScreen.H)
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	add_child(vp)
	screen = SlotScreen.new()
	vp.add_child(screen)
	screen.setup(config, SYMBOLS_TEX)
	screen.bet = GameState.slot_bet
	screen.reel_ticked.connect(_on_tick)
	screen.reel_stopped.connect(_on_reel_stopped)
	if screens.has("screen_slots"):
		var info: Dictionary = screens["screen_slots"]
		screen_mat = MaterialLib.make_screen_material(vp.get_texture(), Vector2(SlotScreen.W, SlotScreen.H))
		(info["mesh"] as MeshInstance3D).set_surface_override_material(info["surface"], screen_mat)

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

	EventBus.coins_changed.connect(func(_v, _d): _refresh_bet())


func status_text() -> String:
	if not GameState.run_active:
		return ""
	if GameState.plays_left <= 0:
		return "OUT OF PLAYS. VISIT THE HOUSE."
	return "1 PLAY A PULL. SWIPE DOWN TO PULL. 3 EYES VOID A SPIN."


func get_actions() -> Array:
	var ok := can_play() and GameState.coins >= GameState.slot_bet
	var opts := GameState.bet_options()
	return [
		{"id": &"bet_down", "label": "-", "enabled": not busy and GameState.slot_bet > opts[0], "style": "small"},
		{"id": &"bet_label", "label": "BET %s¢" % Fmt.coins(GameState.slot_bet), "enabled": false, "style": "label"},
		{"id": &"bet_up", "label": "+", "enabled": not busy and GameState.slot_bet < opts[opts.size() - 1], "style": "small"},
		{"id": &"pull", "label": "PULL", "enabled": ok, "style": "main"},
	]


func do_action(id: StringName) -> void:
	match id:
		&"bet_down":
			_step_bet(-1)
		&"bet_up":
			_step_bet(1)
		&"pull":
			start_play()


func _step_bet(dir: int) -> void:
	var opts := GameState.bet_options()
	var i := opts.find(GameState.clamp_bet(GameState.slot_bet))
	i = clampi(i + dir, 0, opts.size() - 1)
	GameState.slot_bet = opts[i]
	screen.bet = GameState.slot_bet
	AudioManager.play("button", 1.0 + dir * 0.1, -6.0)
	actions_changed.emit()


func _refresh_bet() -> void:
	if busy:
		return
	var b := GameState.clamp_bet(GameState.slot_bet)
	if b != GameState.slot_bet:
		GameState.slot_bet = b
	if screen:
		screen.bet = GameState.slot_bet
	actions_changed.emit()


# ------------------------------------------------------------------ the play

func start_play() -> bool:
	var bet := GameState.slot_bet
	if not can_play() or GameState.coins < bet:
		AudioManager.play("thunk", 0.8, -6.0)
		return false
	_set_busy(true)
	GameState.spend_play()
	GameState.take_coins(bet)
	GameState.stats["spins"] += 1
	var ctx := PlayContext.new(&"slots", bet)
	EventBus.on_play_start.emit(ctx)
	focus_requested.emit(true)
	_play(ctx)
	return true


func _roll() -> Array:
	var rng := RNG.stream("slots")
	var grid := SlotLogic.roll(config, rng)
	if force_next == "jackpot":
		var seven := _symbol_index(&"seven")
		for c in grid.size():
			for r in (grid[c] as Array).size():
				grid[c][r] = seven
	elif force_next == "void":
		var eye := _symbol_index(&"eye")
		grid[0][0] = eye
		grid[2][1] = eye
		grid[4][2] = eye
	force_next = ""
	return grid


func _symbol_index(id: StringName) -> int:
	for i in config.symbols.size():
		if config.symbols[i].id == id:
			return i
	return 0


func _play(ctx: PlayContext) -> void:
	await _pull_lever()
	var grid := _roll()
	screen.bet = ctx.bet
	_landing_ctx = ctx
	_landing_grid = grid
	screen.spin(grid, RNG.stream("slots_visual"))
	await screen.all_stopped
	await get_tree().create_timer(0.25).timeout

	var result := SlotLogic.evaluate(config, grid)
	ctx.tags["grid"] = grid
	ctx.tags["cursed"] = result["cursed"]
	if result["voided"]:
		await _present_void(ctx)
	else:
		await _present_lines(ctx, result["lines"])
	_finish(ctx)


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
		ctx.add_base(float(line["value"]) * ctx.bet)
		var sym: SymbolData = config.symbols[line["symbol"]]
		var p: PatternData = line["pattern"]
		screen.highlight_cells = line["cells"]
		screen.highlight_color = sym.color
		screen.highlight_label = "+%s" % Fmt.coins(int(float(line["value"]) * ctx.bet))
		screen.dim_others = true
		screen.message = "%s ×%s" % [p.display_name, _num(p.multiplier)]
		screen.message_color = sym.color
		AudioManager.play_chain_bell(step)
		_win_glow = minf(1.0, _win_glow + 0.35)
		_shake(0.08 + 0.04 * step)
		if p.full_grid:
			GameState.stats["jackpots"] += 1
		step += 1
		await get_tree().create_timer(maxf(0.32, 0.6 - step * 0.05)).timeout
	var payout := int(floor(ctx.base * ctx.mult))
	var ratio := float(payout) / maxf(1.0, ctx.bet)
	if ratio >= 8.0:
		# A beat of silence, then everything at once.
		screen.message = "..."
		AudioManager.silence(0.45)
		await get_tree().create_timer(0.5).timeout


func _finish(ctx: PlayContext) -> void:
	ctx.compute()
	EventBus.on_payout.emit(ctx)
	var payout := ctx.payout
	screen.highlight_cells = []
	screen.dim_others = false
	if payout > 0:
		var ratio := float(payout) / maxf(1.0, ctx.bet)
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
	await get_tree().create_timer(0.45).timeout
	focus_requested.emit(false)
	_set_busy(false)
	play_finished.emit(ctx)
	if GameState.plays_left <= 0:
		screen.message = "NO PLAYS LEFT"
		EventBus.house_says.emit(["OUT OF PLAYS. COME. PAY.", "COME TO ME.", "SETTLE UP."].pick_random(), &"smug")
	else:
		screen.idle_attract = payout <= 0


func _num(f: float) -> String:
	return str(int(f)) if is_equal_approx(f, round(f)) else "%.1f" % f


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
	var n := get_viewport().get_parent()
	return n as RetroView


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
