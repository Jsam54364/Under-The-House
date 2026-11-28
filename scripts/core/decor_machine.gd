class_name DecorMachine
extends Node3D
## A cabinet that is in the room but not playable yet (blackjack, roulette and poker in
## Stage 1). Its marquee sputters at half power and an "out of order" sign hangs on it.

var model_path: String
var station: String
var marquee_mat: ShaderMaterial
var _t := 0.0
var _next := 1.0
var _level := 0.3


func _init(path := "", station_name := "") -> void:
	model_path = path
	station = station_name


func _ready() -> void:
	var model: Node3D = load(model_path).instantiate()
	add_child(model)
	var screens := MaterialLib.apply(model)
	for key in screens:
		var info: Dictionary = screens[key]
		var mi: MeshInstance3D = info["mesh"]
		var tex: Texture2D = load("res://assets/textures/crt_poker_idle.png")
		var mat := MaterialLib.make_screen_material(tex, Vector2(tex.get_size()))
		mat.set_shader_parameter("brightness", 0.7)
		mi.set_surface_override_material(info["surface"], mat)
	var it := Interactable.wrap(model, &"out_of_order", station, "OUT OF ORDER", Callable(), 0.02, false, true)
	it.activated.connect(func(_i: Interactable) -> void:
		AudioManager.play("thunk", 0.8, -4.0)
		EventBus.tooltip.emit("OUT OF ORDER. COMING SOON."))
	for mn in ["marquee_blackjack", "marquee_roulette", "marquee_poker"]:
		if model_path.get_file().get_basename() in mn:
			marquee_mat = MaterialLib.get_material(mn)


func _process(delta: float) -> void:
	if marquee_mat == null:
		return
	_t += delta
	_next -= delta
	if _next <= 0.0:
		_level = [0.05, 0.3, 0.45, 0.2][randi() % 4]
		_next = randf_range(0.08, 2.5)
	var r := get_parent() as Room
	var p := r.power if r else 1.0
	marquee_mat.set_shader_parameter("glow_pulse", (_level + 0.05 * sin(_t * 20.0)) * p - 1.0)
