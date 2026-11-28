class_name TheHouse
extends GameMachine
## The grinning coin-op register that owns your debt. Deposit coins into its mouth to
## bank them (they earn interest and count toward the deadline), pay a deadline early,
## or end the round. It talks in pitched-down gibberish and its jaw chomps.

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


func status_text() -> String:
	if not GameState.run_active:
		return ""
	if GameState.can_pay_early():
		return "YOU CAN PAY THE DEBT NOW."
	if GameState.plays_left <= 0:
		return "DEPOSIT, THEN END THE ROUND."
	return "BANKED COINS EARN %d%% A ROUND." % int(round(GameState.config.interest_rate * 100.0))


func get_actions() -> Array:
	var active := GameState.run_active and GameState.phase == GameState.Phase.PLAYING
	var free := active and not GameState.busy and not busy
	var acts := [
		{"id": &"deposit_all", "label": "DEPOSIT ALL", "enabled": free and GameState.coins > 0, "style": "main"},
		{"id": &"deposit_half", "label": "HALF", "enabled": free and GameState.coins >= 2, "style": "small"},
	]
	if GameState.can_pay_early() and GameState.round_i < GameState.rounds_per_deadline():
		acts.append({"id": &"pay", "label": "PAY DEBT", "enabled": free, "style": "main"})
	var end_label := "END ROUND"
	if _confirm_end:
		end_label = "SURE? %d LEFT" % GameState.plays_left
	elif GameState.round_i >= GameState.rounds_per_deadline():
		end_label = "SETTLE DEBT"
	acts.append({"id": &"end_round", "label": end_label, "enabled": free,
		"style": "danger" if GameState.plays_left > 0 else "main"})
	return acts


func do_action(id: StringName) -> void:
	match id:
		&"deposit_all":
			_deposit(GameState.coins)
		&"deposit_half":
			_deposit(int(floor(GameState.coins / 2.0)))
		&"pay":
			pay_requested.emit()
		&"end_round":
			if GameState.plays_left > 0 and not _confirm_end:
				_confirm_end = true
				actions_changed.emit()
				get_tree().create_timer(2.5).timeout.connect(func():
					_confirm_end = false
					actions_changed.emit())
				return
			_confirm_end = false
			end_round_requested.emit()


func on_station_exit() -> void:
	_confirm_end = false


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
