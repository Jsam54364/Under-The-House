class_name Room
extends Node3D
## The back room: loads room.glb, applies PS1 materials, sets up fog, the warm bulb,
## the flickering fluorescent tube, the chalked tally on the wall, and places machines
## on the anchors exported from Blender.

const ROOM_SCENE := preload("res://assets/models/room.glb")

var anchors: Dictionary = {}      # station name -> Transform3D
var markers: Dictionary = {}      # other named empties -> Transform3D
var env: Environment
var bulb_light: OmniLight3D
var fluoro_light: OmniLight3D
var chalk: Label3D

var power := 1.0                  # 0 = lights out (death scene)
var surge := 0.0                  # >0 during big-win surges
var flicker_enabled := true

var _model: Node3D
var _bulb_mat: ShaderMaterial
var _fluoro_mat: ShaderMaterial
var _time := 0.0
var _fluoro_level := 1.0
var _fluoro_timer := 2.0
var _stutter := 0.0
var _bulb_base := 2.3
var _fluoro_base := 1.5
var _ambient_base := Color(0.09, 0.1, 0.105)


func _ready() -> void:
	_model = ROOM_SCENE.instantiate()
	add_child(_model)
	MaterialLib.apply(_model)
	_collect(_model)
	_bulb_mat = MaterialLib.get_material("bulb")
	_fluoro_mat = MaterialLib.get_material("fluoro")
	_setup_environment()
	_setup_lights()
	_setup_chalk()
	_setup_props()


func _collect(n: Node) -> void:
	for c in n.get_children():
		if c is Node3D:
			var nm := String(c.name)
			if nm.begins_with("Anchor_"):
				anchors[nm.substr(7)] = (c as Node3D).global_transform
			elif c.get_child_count() == 0 and not (c is MeshInstance3D):
				markers[nm] = (c as Node3D).global_transform
		_collect(c)


func marker(nm: String) -> Transform3D:
	return markers.get(nm, Transform3D())


# ------------------------------------------------------------------ props

var neon_light: OmniLight3D
var _clock_sec: Node3D
var _fan: Node3D
var _tv_mat: ShaderMaterial
var _neon: Array = []           # [{node, mat, level, mode}]
var _drip_timer := 3.0
var _roach_timer := 25.0
var _second := 0.0
var _tv_burst := 0.0


func _setup_props() -> void:
	var hour := _model.find_child("ClockHour", true, false) as Node3D
	var minute := _model.find_child("ClockMinute", true, false) as Node3D
	_clock_sec = _model.find_child("ClockSecond", true, false) as Node3D
	# Stopped at 3:33. Hands point up (+Y); the face looks down +Z, so clockwise is -Z rotation.
	if hour:
		hour.rotation.z = -TAU * (3.0 + 33.0 / 60.0) / 12.0
	if minute:
		minute.rotation.z = -TAU * 33.0 / 60.0
	_fan = _model.find_child("VentFan", true, false) as Node3D
	_tv_mat = MaterialLib.get_material("tv_static")
	for i in 5:
		var n := _model.find_child("Neon%d" % i, true, false) as MeshInstance3D
		if n == null:
			continue
		var m := (MaterialLib.get_material("neon").duplicate()) as ShaderMaterial
		for k in n.mesh.get_surface_count():
			n.set_surface_override_material(k, m)
		# L U C K Y: the C sputters, the Y is mostly dead.
		var mode := "steady"
		if i == 2:
			mode = "sputter"
		elif i == 4:
			mode = "dead"
		_neon.append({"node": n, "mat": m, "level": 1.0, "mode": mode, "timer": randf_range(0.5, 3.0)})
	neon_light = OmniLight3D.new()
	neon_light.light_color = Color(1.0, 0.3, 0.6)
	neon_light.light_energy = 0.7
	neon_light.omni_range = 2.6
	neon_light.omni_attenuation = 1.6
	add_child(neon_light)
	neon_light.global_transform = marker("Light_Neon")
	_wrap_prop("Door", &"door", "LOCKED")
	_wrap_prop("Payphone", &"phone", "NO DIAL TONE")
	_wrap_prop("TV", &"tv", "")
	_wrap_prop("Clock", &"clock", "STOPPED AT 3:33")


func _wrap_prop(node_name: String, id: StringName, tip: String) -> void:
	var n := _model.find_child(node_name, true, false) as Node3D
	if n == null:
		return
	var it := Interactable.wrap(n, id, "", tip, Callable(), 0.03, true)
	it.glint = false
	it.activated.connect(_on_prop)


func _on_prop(it: Interactable) -> void:
	EventBus.tooltip.emit(it.tooltip)
	match it.id:
		&"door":
			AudioManager.play("thunk", 0.55, 0.0)
			AudioManager.play("chomp", 0.5, -8.0)
			get_viewport().get_camera_3d().call("add_trauma", 0.15)
			if randf() < 0.6:
				EventBus.house_says.emit(["NO EXIT. NOT YET.", "THE DOOR IS FOR PAID-UP GUESTS.", "LOCKED. LIKE YOU."].pick_random(), &"smug")
		&"phone":
			for i in 3:
				get_tree().create_timer(i * 0.45).timeout.connect(func(): AudioManager.play("blip", 0.35, -6.0))
		&"tv":
			_tv_burst = 1.0
			AudioManager.play("surge", 1.6, -10.0)
			if randf() < 0.35:
				EventBus.house_says.emit("NOTHING ON BUT ME.", &"smug")
		&"clock":
			AudioManager.play("tick", 0.6, -2.0)


func _process_props(delta: float) -> void:
	# Second hand stuck between 33 and 34, twitching.
	_second += delta
	if _clock_sec:
		var tick := 33.0 + (1.0 if fmod(_second, 1.7) < 0.12 else 0.0)
		_clock_sec.rotation.z = -TAU * tick / 60.0
	if _fan:
		_fan.rotation.z += delta * 5.5 * power
	_tv_burst = maxf(0.0, _tv_burst - delta * 1.5)
	_tv_mat.set_shader_parameter("intensity", (0.45 + 0.1 * sin(_time * 0.7) + _tv_burst * 0.8) * maxf(power, 0.0))
	var lit := 0.0
	for e in _neon:
		e["timer"] -= delta
		var lvl: float = e["level"]
		match e["mode"]:
			"steady":
				lvl = 1.0 - 0.06 * sin(_time * 50.0)
			"sputter":
				if e["timer"] <= 0.0:
					e["timer"] = randf_range(0.05, 1.8)
					e["target"] = [1.0, 0.0, 1.0, 0.25].pick_random()
				lvl = lerpf(lvl, float(e.get("target", 1.0)), minf(1.0, delta * 30.0))
			"dead":
				if e["timer"] <= 0.0:
					e["timer"] = randf_range(4.0, 12.0)
					e["blink"] = 0.18
				e["blink"] = float(e.get("blink", 0.0)) - delta
				lvl = 0.9 if float(e["blink"]) > 0.0 and fmod(_time * 30.0, 1.0) < 0.5 else 0.0
		e["level"] = lvl
		var p := lvl * power
		(e["mat"] as ShaderMaterial).set_shader_parameter("emission_energy", 2.2 * p)
		(e["mat"] as ShaderMaterial).set_shader_parameter("tint", Color(1.0, 0.35, 0.65) * (0.25 + 0.75 * p))
		lit += p
	if neon_light:
		neon_light.light_energy = 0.18 * lit
	_drip_timer -= delta
	if _drip_timer <= 0.0:
		_drip_timer = randf_range(3.0, 8.0)
		_spawn_drip()
	_roach_timer -= delta
	if _roach_timer <= 0.0:
		_roach_timer = randf_range(30.0, 75.0)
		if power > 0.5:
			_spawn_roach()


## A drop falls from the ceiling leak into the bucket, then the plink.
func _spawn_drip() -> void:
	var top := marker("Drip").origin
	var drop := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.008
	sm.height = 0.02
	sm.radial_segments = 4
	sm.rings = 2
	drop.mesh = sm
	drop.material_override = MaterialLib.get_material("puddle")
	add_child(drop)
	drop.global_position = top
	var t := drop.create_tween()
	t.tween_property(drop, "global_position:y", 0.2, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_callback(func() -> void:
		AudioManager.play("drip", randf_range(0.85, 1.2), -9.0, "Ambience")
		drop.queue_free())


## Now and then a cockroach scuttles along a wall.
func _spawn_roach() -> void:
	var paths := [
		[Vector3(-1.6, 0.0, -2.68), Vector3(0.9, 0.0, -2.68)],
		[Vector3(2.68, 0.0, 1.8), Vector3(2.68, 0.0, -0.8)],
		[Vector3(-2.68, 0.0, -1.9), Vector3(-2.68, 0.0, 0.6)],
		[Vector3(0.8, 0.0, 2.68), Vector3(-1.2, 0.0, 2.68)],
	]
	var path: Array = paths.pick_random()
	if randf() < 0.5:
		path.reverse()
	var roach := Node3D.new()
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.01, 0.045)
	body.mesh = bm
	body.material_override = MaterialLib.get_material("leather")
	body.position.y = 0.006
	roach.add_child(body)
	for side in [-1, 1]:
		for k in 3:
			var leg := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.022, 0.002, 0.002)
			leg.mesh = lm
			leg.material_override = MaterialLib.get_material("black")
			leg.position = Vector3(side * 0.018, 0.004, (k - 1) * 0.014)
			roach.add_child(leg)
	add_child(roach)
	var a: Vector3 = path[0]
	var b: Vector3 = path[1]
	roach.global_position = a
	roach.look_at(b, Vector3.UP)
	var dist := a.distance_to(b)
	var t := roach.create_tween()
	var steps := 6
	for i in steps:
		var p := a.lerp(b, float(i + 1) / steps) + Vector3(0, 0, randf_range(-0.04, 0.04))
		t.tween_property(roach, "global_position", p, dist / steps / 0.45)
		t.tween_interval(randf_range(0.0, 0.5))
	t.tween_callback(roach.queue_free)


func place(machine: Node3D, station: String) -> void:
	add_child(machine)
	machine.global_transform = anchors.get(station, Transform3D())


func _setup_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = _ambient_base
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.012, 0.016, 0.014)
	env.fog_light_energy = 1.0
	env.fog_density = 1.0
	env.fog_depth_begin = 1.1
	env.fog_depth_end = 5.2
	env.fog_depth_curve = 1.3
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _setup_lights() -> void:
	bulb_light = OmniLight3D.new()
	bulb_light.name = "BulbLight"
	bulb_light.light_color = Color(1.0, 0.68, 0.4)
	bulb_light.light_energy = _bulb_base
	bulb_light.omni_range = 5.5
	bulb_light.omni_attenuation = 1.3
	bulb_light.shadow_enabled = false
	add_child(bulb_light)
	bulb_light.global_transform = marker("Light_Bulb")

	fluoro_light = OmniLight3D.new()
	fluoro_light.name = "FluoroLight"
	fluoro_light.light_color = Color(0.68, 0.9, 1.0)
	fluoro_light.light_energy = _fluoro_base
	fluoro_light.omni_range = 4.2
	fluoro_light.omni_attenuation = 1.5
	fluoro_light.shadow_enabled = false
	add_child(fluoro_light)
	fluoro_light.global_transform = marker("Light_Fluoro")


func _setup_chalk() -> void:
	chalk = Label3D.new()
	chalk.name = "Chalk"
	chalk.font = load("res://assets/fonts/debtor.ttf")
	chalk.font_size = 40
	chalk.pixel_size = 0.0022
	chalk.modulate = Color(0.82, 0.84, 0.78, 0.85)
	chalk.outline_size = 0
	chalk.shaded = false
	chalk.double_sided = false
	chalk.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	chalk.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	chalk.line_spacing = 2.0
	add_child(chalk)
	var t := marker("Chalk")
	chalk.global_position = t.origin + Vector3(0, 0, 0.004)
	set_chalk(1, 1, 1)


## Chalk tally: deadline number, round as tally marks, and a crude doodle of a grin.
func set_chalk(deadline: int, round_i: int, rounds: int) -> void:
	var marks := ""
	for i in rounds:
		marks += "|" if i < round_i else "."
	chalk.text = "DEADLINE %d\nROUND %s\n%s" % [deadline, _roman(round_i), marks]


static func _roman(n: int) -> String:
	var r := ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
	return r[n] if n >= 0 and n < r.size() else str(n)


func _process(delta: float) -> void:
	_time += delta
	# Fluorescent: mostly steady with a faint 50 Hz-ish shimmer, occasional stutters.
	_fluoro_timer -= delta
	if flicker_enabled and _fluoro_timer <= 0.0:
		_stutter = randf_range(0.25, 0.9)
		_fluoro_timer = randf_range(3.0, 11.0)
	var f := 1.0 - 0.04 * sin(_time * 47.0)
	if _stutter > 0.0:
		_stutter -= delta
		f = 0.15 if fmod(_time * 23.0 + sin(_time * 61.0), 1.0) < 0.5 else 1.0
		if _stutter < 0.12:
			f = 0.55
	_fluoro_level = lerpf(_fluoro_level, f, minf(1.0, delta * 40.0))
	var fl := _fluoro_level * power
	fluoro_light.light_energy = _fluoro_base * fl + surge * 0.8
	_fluoro_mat.set_shader_parameter("emission_energy", 1.8 * fl + surge)
	# Warm bulb: slow wobble, swells with surges.
	var b := (1.0 + 0.04 * sin(_time * 3.1) + 0.03 * sin(_time * 7.3)) * power
	bulb_light.light_energy = _bulb_base * b + surge * 2.5
	_bulb_mat.set_shader_parameter("emission_energy", 2.2 * b + surge * 3.0)
	env.ambient_light_color = _ambient_base * (0.25 + 0.75 * power)
	_process_props(delta)
	if surge > 0.0:
		surge = maxf(0.0, surge - delta * 1.2)


## Lights surge on a big win: `amount` ~0.5 (nice) to 3 (jackpot).
func do_surge(amount: float) -> void:
	surge = maxf(surge, amount)
