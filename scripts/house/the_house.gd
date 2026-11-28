class_name TheHouse
extends GameMachine
## The grinning coin-op register that owns your debt. Everything is done on the machine:
##   ALL / 1/2 keys   deposit coins into its mouth (banked coins earn interest, pay debt)
##   PAY key          pay the deadline early (bonus tickets)
##   Crank            end the round (crank twice if you still have spins)
##   Eyes             poke them, if you dare
## Its forehead CRT shows the debt, the bank, coins in hand and tickets, and plays the
## round summary. It talks in pitched-down gibberish and its jaw chomps.

signal end_round_requested
signal pay_requested

const MODEL := preload("res://assets/models/house.glb")
const COIN_SCENE := preload("res://assets/models/coin.glb")

const QUIPS := {
	"idle": ["FEED ME.", "THE REELS ARE WARM.", "NOBODY LEAVES.", "I CAN WAIT. CAN YOU?", "TICK. TOCK.",
		"YOUR LUCK SMELLS STALE.", "SIT. PLAY. PAY."],
	"deposit_small": ["CRUMBS.", "MORE.", "IS THAT ALL?", "A NIBBLE."],
	"deposit_big": ["MMMM. COIN.", "NOW WE'RE TALKING.", "DELICIOUS.", "GOOD. GOOD."],
	"round": ["ROUND %d. TICK TOCK.", "ROUND %d. THE CLOCK LIKES YOU LESS.", "ROUND %d. PLAY NICE."],
	"last_round": ["LAST ROUND. I'M HUNGRY.", "FINAL ROUND. %s¢ SHORT.", "THE DEBT COMES DUE."],
	"paid": ["PAID. FOR NOW.", "FINE. NEXT.", "THE DEBT GROWS. AS DEBTS DO."],
	"start": ["WELCOME BACK. YOU OWE ME.", "SIT DOWN. YOU OWE ME.", "AGAIN? GOOD."],
}

var screen: HouseScreen
var jaw: Node3D
var eye_mat: ShaderMaterial
var eye_light: OmniLight3D
var mouth: Node3D
var stare := 0.0          # death scene: eyes flare in the dark
var jaw_force := 0.0      # death scene: jaw gapes
var glow_light: OmniLight3D
var _speaking := 0.0
var _jaw_open := 0.0
var _jaw_target := 0.0
var _time := 0.0
var _idle_timer := 30.0
var _confirm_end := false
var crank: Node3D
var keys: Dictionary = {}
var _coin_mesh: Mesh
var _coin_mats: Array = []


func _init() -> void:
	station = "House"
	display_name = "THE HOUSE"


func _ready() -> void:
	var model: Node3D = MODEL.instantiate()
	add_child(model)
	var screens := MaterialLib.apply(model)
	jaw = model.find_child("Jaw", true, false)
	mouth = model.find_child("MouthTarget", true, false)
	eye_mat = MaterialLib.get_material("eye_glow")

	var vp := SubViewport.new()
	vp.size = Vector2i(HouseScreen.W, HouseScreen.H)
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	add_child(vp)
	screen = HouseScreen.new()
	vp.add_child(screen)
	if screens.has("screen_house"):
		var info: Dictionary = screens["screen_house"]
		var mat := MaterialLib.make_screen_material(vp.get_texture(), Vector2(HouseScreen.W, HouseScreen.H))
		(info["mesh"] as MeshInstance3D).set_surface_override_material(info["surface"], mat)

	eye_light = OmniLight3D.new()
	eye_light.light_color = Color(1.0, 0.18, 0.08)
	eye_light.light_energy = 0.6
	eye_light.omni_range = 2.2
	eye_light.position = Vector3(0, 1.86, 0.55)
	add_child(eye_light)
	glow_light = OmniLight3D.new()
	glow_light.light_color = Color(0.4, 1.0, 0.5)
	glow_light.light_energy = 0.25
	glow_light.omni_range = 1.2
	glow_light.position = Vector3(0, 2.25, 0.5)
	add_child(glow_light)

	var coin_model: Node3D = COIN_SCENE.instantiate()
	MaterialLib.apply(coin_model)
	var mi := coin_model.find_children("*", "MeshInstance3D", true, false)
	if not mi.is_empty():
		_coin_mesh = (mi[0] as MeshInstance3D).mesh
		for i in _coin_mesh.get_surface_count():
			_coin_mats.append((mi[0] as MeshInstance3D).get_surface_override_material(i))
	coin_model.free()

	AudioManager.voice_syllable.connect(_on_syllable)
	EventBus.house_says.connect(_on_says)
	EventBus.coins_changed.connect(func(_v, _d): actions_changed.emit())
	EventBus.banked_changed.connect(func(_v, _d): actions_changed.emit())
	EventBus.plays_changed.connect(func(_v, _m): actions_changed.emit())
	EventBus.play_busy_changed.connect(func(_b): actions_changed.emit())
	EventBus.round_started.connect(_on_round_started)
	EventBus.coins_changed.connect(func(_v, _d) -> void: screen.queue_redraw())
	_setup_interactables(model)


func _setup_interactables(model: Node3D) -> void:
	var body := Interactable.wrap(model, &"goto", station, display_name, Callable(), 0.02, false, true)
	body.travel = true
	var free := func() -> bool:
		return GameState.run_active and GameState.phase == GameState.Phase.PLAYING and not GameState.busy and not busy
	for pair in [["KeyAll", &"deposit_all", "DEPOSIT ALL"], ["KeyHalf", &"deposit_half", "DEPOSIT HALF"],
			["KeyPay", &"pay", "PAY THE DEBT"]]:
		var n := model.find_child(pair[0], true, false) as Node3D
		if n == null:
			continue
		keys[pair[1]] = n
		var it := Interactable.wrap(n, pair[1], station, pair[2], free, 0.02)
		it.activated.connect(_on_tap)
	crank = model.find_child("Crank", true, false) as Node3D
	if crank:
		var c := Interactable.wrap(crank, &"end_round", station, "END THE ROUND", free, 0.04)
		c.activated.connect(_on_tap)
	for e in ["EyeL", "EyeR"]:
		var n2 := model.find_child(e, true, false) as Node3D
		if n2:
			var it2 := Interactable.wrap(n2, &"poke", station, "", Callable(), 0.02, false)
			it2.activated.connect(_on_tap)


func _on_tap(it: Interactable) -> void:
	do_action(it.id)


func do_action(id: StringName) -> void:
	match id:
		&"deposit_all", &"deposit_half":
			_press_key(id)
			if GameState.coins <= 0:
				AudioManager.play("thunk", 0.7, -4.0)
				EventBus.tooltip.emit("NOTHING IN HAND")
				return
			var amount := GameState.coins if id == &"deposit_all" else maxi(1, int(floor(GameState.coins / 2.0)))
			EventBus.tooltip.emit("DEPOSIT %s\u00a2" % Fmt.coins(amount))
			_deposit(amount)
		&"pay":
			_press_key(id)
			if GameState.can_pay_early() and GameState.round_i < GameState.rounds_per_deadline():
				pay_requested.emit()
			elif GameState.shortfall() > 0:
				AudioManager.play("thunk", 0.6, -2.0)
				EventBus.tooltip.emit("%s\u00a2 SHORT" % Fmt.coins(GameState.shortfall()))
				EventBus.house_says.emit(["YOU'RE %s\u00a2 SHORT.", "NOT ENOUGH. BANK %s\u00a2 MORE."].pick_random() % Fmt.coins(GameState.shortfall()), &"smug")
			else:
				EventBus.tooltip.emit("LAST ROUND: TURN THE CRANK TO SETTLE")
		&"end_round":
			if (GameState.plays_left > 0 or GameState.needs_spins) and not _confirm_end:
				_confirm_end = true
				_turn_crank(0.35)
				EventBus.tooltip.emit(("%d SPINS LEFT" % GameState.plays_left if not GameState.needs_spins else "NO SPINS BOUGHT YET") + ". CRANK AGAIN TO END THE ROUND.")
				get_tree().create_timer(4.0).timeout.connect(func(): _confirm_end = false)
				return
			_confirm_end = false
			_turn_crank(1.0)
			end_round_requested.emit()
		&"poke":
			AudioManager.play("void", 1.6, -10.0)
			EventBus.house_says.emit(["DON'T.", "THAT'S MY EYE.", "TOUCH ME AGAIN. I DARE YOU.", "STOP THAT."].pick_random(), &"annoyed")


func _press_key(id: StringName) -> void:
	var n: Node3D = keys.get(id)
	if n == null:
		return
	var base: Vector3 = n.get_meta("base_pos", n.position)
	n.set_meta("base_pos", base)
	var t := create_tween()
	t.tween_property(n, "position", base + n.basis.y * -0.015, 0.05)
	t.tween_property(n, "position", base, 0.14)
	AudioManager.play("button", 0.7, -4.0)


func _turn_crank(turns: float) -> void:
	if crank == null:
		return
	AudioManager.play("lever", 0.6, -4.0)
	var t := create_tween()
	t.tween_property(crank, "rotation:z", crank.rotation.z - TAU * turns, 0.5 * turns + 0.15) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


## Play the round summary on the CRT: pages of big text, with sounds. Awaitable.
func present_round(res: Dictionary) -> void:
	_set_busy(true)
	var pages := []
	if res.get("paid", false):
		pages.append(["DEBT\nPAID", HouseScreen.GREEN, "kaching"])
		if int(res.get("bonus_tickets", 0)) > 0:
			pages.append(["TICKETS\n+%d \u00a4" % int(res["bonus_tickets"]), HouseScreen.GREEN, "bell"])
		if not res.get("won", false):
			pages.append(["NEXT DEBT\n%s\u00a2" % Fmt.coins(GameState.target()), HouseScreen.RED, "thunk"])
	else:
		pages.append(["ROUND %d\nOVER" % int(res.get("round", 1)), HouseScreen.GREEN, "thunk"])
	if int(res.get("interest", 0)) > 0:
		pages.append(["INTEREST\n+%s\u00a2" % Fmt.coins(int(res["interest"])), HouseScreen.GREEN, "kaching"])
	if int(res.get("tickets", 0)) > 0:
		pages.append(["TICKETS\n+%d \u00a4" % int(res["tickets"]), HouseScreen.GREEN, "bell"])
	for pg in pages:
		screen.show_page(pg[0], pg[1])
		AudioManager.play(pg[2], 1.0 if pg[2] != "bell" else 1.3, -3.0)
		await get_tree().create_timer(1.15).timeout
	screen.show_page("", HouseScreen.GREEN)
	_set_busy(false)


func on_station_exit() -> void:
	_confirm_end = false


func status_text() -> String:
	return "KEYS: DEPOSIT ALL \u2022 HALF \u2022 PAY   CRANK: END ROUND"


func _deposit(amount: int) -> void:
	if amount <= 0:
		return
	_set_busy(true)
	_jaw_target = 1.0
	AudioManager.play("thunk", 0.7, -4.0)
	_fly_coins(clampi(int(ceil(sqrt(amount))) + 2, 3, 14))
	await get_tree().create_timer(0.55).timeout
	var done := GameState.deposit(amount)
	_jaw_target = 0.0
	AudioManager.play("chomp", randf_range(0.9, 1.05), 0.0)
	await get_tree().create_timer(0.12).timeout
	AudioManager.play("kaching", 1.0, -2.0)
	AudioManager.haptic(40, 0.5)
	_shake(0.15)
	var big := done >= maxi(10, int(GameState.target() * 0.3))
	if randf() < 0.7:
		EventBus.house_says.emit(QUIPS["deposit_big" if big else "deposit_small"].pick_random(), &"pleased")
	await get_tree().create_timer(0.3).timeout
	_set_busy(false)


## Coins arc from below the camera into the mouth.
func _fly_coins(n: int) -> void:
	if _coin_mesh == null or mouth == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for i in n:
		var mi := MeshInstance3D.new()
		mi.mesh = _coin_mesh
		for k in _coin_mats.size():
			mi.set_surface_override_material(k, _coin_mats[k])
		get_parent().add_child(mi)
		var start := cam.global_position + cam.global_basis * Vector3(randf_range(-0.25, 0.25), -0.45, -0.5)
		var end := mouth.global_position + Vector3(randf_range(-0.1, 0.1), randf_range(-0.03, 0.03), 0)
		mi.global_position = start
		mi.scale = Vector3.ONE * 1.6
		var mid := (start + end) * 0.5 + Vector3(0, 0.35, 0)
		var t := mi.create_tween()
		var dur := 0.4
		t.tween_interval(i * 0.03)
		t.tween_method(func(k: float) -> void:
			var a := start.lerp(mid, k)
			var b := mid.lerp(end, k)
			mi.global_position = a.lerp(b, k)
			mi.rotation = Vector3(k * 14.0, k * 9.0, 0), 0.0, 1.0, dur)
		t.tween_callback(func() -> void:
			AudioManager.play_coin(randf_range(0.8, 1.0), -10.0)
			mi.queue_free())


func _on_round_started(_d: int, r: int) -> void:
	_confirm_end = false
	if r >= GameState.rounds_per_deadline() and GameState.shortfall() > 0:
		var line: String = QUIPS["last_round"].pick_random()
		if "%s" in line:
			line = line % Fmt.coins(GameState.shortfall())
		EventBus.house_says.emit(line, &"menace")
	elif r == 1 and GameState.deadline == 1 and GameState.stats.get("plays", 0) == 0:
		EventBus.house_says.emit(QUIPS["start"].pick_random(), &"smug")
	elif randf() < 0.6:
		EventBus.house_says.emit((QUIPS["round"].pick_random() as String) % r, &"smug")


func _on_says(text: String, _mood: StringName) -> void:
	_speaking = 0.5 + text.length() * 0.07
	AudioManager.speak(text, &"house", 0.72)
	_idle_timer = randf_range(25.0, 50.0)


func _on_syllable(speaker: StringName) -> void:
	if speaker != &"house":
		return
	_jaw_open = randf_range(0.45, 0.9)


func _shake(amount: float) -> void:
	var cam := get_viewport().get_camera_3d() as StationCamera
	if cam:
		cam.add_trauma(amount)


func _process(delta: float) -> void:
	_time += delta
	_speaking = maxf(0.0, _speaking - delta)
	_jaw_open = maxf(maxf(_jaw_target, jaw_force * 1.6), _jaw_open - delta * 6.0)
	if jaw:
		jaw.rotation.x = lerpf(jaw.rotation.x, _jaw_open * 0.32, minf(1.0, delta * 25.0))
	var danger := 0.0
	if GameState.run_active and GameState.round_i >= GameState.rounds_per_deadline() and GameState.shortfall() > 0:
		danger = 1.0
	var pulse := 0.5 + 0.5 * sin(_time * (2.0 + danger * 5.0))
	var p := power()
	var glow := (0.9 + pulse * (0.4 + danger * 0.6) + (1.2 if _speaking > 0.0 else 0.0)) * maxf(p, 0.15) + stare * 3.0
	eye_mat.set_shader_parameter("tex_emission", glow)
	eye_light.light_energy = (0.35 + glow * 0.3) * maxf(p, stare)
	glow_light.light_energy = 0.25 * p
	if GameState.run_active and not GameState.busy:
		_idle_timer -= delta
		if _idle_timer <= 0.0:
			_idle_timer = randf_range(30.0, 60.0)
			EventBus.house_says.emit(QUIPS["idle"].pick_random(), &"idle")
