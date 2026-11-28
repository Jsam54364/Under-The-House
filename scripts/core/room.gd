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
	chalk.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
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
	if surge > 0.0:
		surge = maxf(0.0, surge - delta * 1.2)


## Lights surge on a big win: `amount` ~0.5 (nice) to 3 (jackpot).
func do_surge(amount: float) -> void:
	surge = maxf(surge, amount)
