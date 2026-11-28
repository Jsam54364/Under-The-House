class_name CoinSpiller
extends Node3D
## Physically spills coins out of a chute into a tray. Coins are cheap rigid bodies;
## the oldest are recycled past MAX_COINS so the phone stays at 60 fps.

const MAX_COINS := 40
const COIN_SCENE := preload("res://assets/models/coin.glb")

var _coins: Array[RigidBody3D] = []
var _mesh: Mesh
var _shape: CylinderShape3D
var _queue := 0
var _timer := 0.0
var _sound_timer := 0.0


func _ready() -> void:
	var model: Node3D = COIN_SCENE.instantiate()
	MaterialLib.apply(model)
	var mi := _find_mesh(model)
	if mi:
		_mesh = mi.mesh
		_mesh_mats.clear()
		for i in mi.mesh.get_surface_count():
			_mesh_mats.append(mi.get_surface_override_material(i))
	model.free()
	_shape = CylinderShape3D.new()
	_shape.radius = 0.02
	_shape.height = 0.008


var _mesh_mats: Array = []


func _find_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var r := _find_mesh(c)
		if r:
			return r
	return null


## Queue `count` coins to pour out over the next moments.
func spill(count: int) -> void:
	_queue += clampi(count, 0, MAX_COINS)


func clear_coins(animated := true) -> void:
	for c in _coins:
		if not is_instance_valid(c):
			continue
		if animated:
			c.freeze = true
			var t := c.create_tween()
			t.tween_property(c, "scale", Vector3.ONE * 0.01, 0.25).set_delay(randf() * 0.2)
			t.tween_callback(c.queue_free)
		else:
			c.queue_free()
	_coins.clear()


func coin_count() -> int:
	return _coins.size()


func _physics_process(delta: float) -> void:
	_sound_timer -= delta
	if _queue <= 0:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.035
	_queue -= 1
	_spawn()


func _spawn() -> void:
	if _coins.size() >= MAX_COINS:
		var old: RigidBody3D = _coins.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var body := RigidBody3D.new()
	body.mass = 0.01
	body.continuous_cd = true
	body.can_sleep = true
	var col := CollisionShape3D.new()
	col.shape = _shape
	body.add_child(col)
	if _mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh
		for i in _mesh_mats.size():
			mi.set_surface_override_material(i, _mesh_mats[i])
		mi.rotation.x = 0.0
		body.add_child(mi)
	add_child(body)
	body.global_position = global_position + global_basis * Vector3(randf_range(-0.05, 0.05), 0.0, 0.0)
	body.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
	var fwd := global_basis.z
	body.linear_velocity = fwd * randf_range(0.5, 1.0) + Vector3(randf_range(-0.25, 0.25), randf_range(-0.2, 0.3), 0)
	body.angular_velocity = Vector3(randf_range(-20, 20), randf_range(-20, 20), randf_range(-20, 20))
	_coins.append(body)
	if _sound_timer <= 0.0:
		_sound_timer = 0.05
		AudioManager.play_coin(randf_range(0.9, 1.15), -8.0)
