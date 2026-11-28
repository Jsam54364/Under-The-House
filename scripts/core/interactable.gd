class_name Interactable
extends Area3D
## Something in the room you can tap: a lever, a button, a register key, a board, a
## door. The game is played through these instead of on-screen buttons.
##
## Wrap any node with Interactable.wrap(): it gets a box hit-area fitted to its meshes and
## private copies of their materials so it can glint (to show it's tappable) and flash
## when pressed. Main raycasts taps into the 3D view and calls press().

signal activated(it: Interactable)

const LAYER := 2

## The station the camera is at. Things that belong to another station act as
## "walk over there" when tapped.
static var current_station := ""

var id: StringName
## Station this belongs to ("" = a room prop, usable whenever you can see it).
var station := ""
var tooltip := ""
## A big hit-box around a whole machine: tapping it from elsewhere walks you over.
var travel := false
## Optional Callable -> bool. Disabled things don't glint and refuse presses.
var enabled_fn := Callable()
## Optional Callable -> String: why it's disabled (shown as the tooltip).
var reason_fn := Callable()
var glint := true

var _mats: Array[ShaderMaterial] = []
var _flash := 0.0
var _last := -1.0
var _t := 0.0


static func wrap(target: Node3D, p_id: StringName, p_station: String, p_tooltip := "", p_enabled := Callable(),
		pad := 0.015, highlight := true, per_mesh := false) -> Interactable:
	var it := Interactable.new()
	it.id = p_id
	it.station = p_station
	it.tooltip = p_tooltip
	it.enabled_fn = p_enabled
	it.name = "Tap_%s" % p_id
	it._t = randf() * 10.0
	var boxes: Array[AABB] = []
	if per_mesh:
		# One box per mesh: a tighter fit for big, sprawling machines.
		var list := []
		_meshes(target, list)
		for mi in list:
			var m := mi as MeshInstance3D
			if m.mesh != null:
				boxes.append(_rel(m, target) * m.get_aabb() if m != target else m.get_aabb())
	if boxes.is_empty():
		boxes.append(_local_aabb(target))
	for box in boxes:
		var shape := BoxShape3D.new()
		shape.size = box.size + Vector3.ONE * pad * 2.0
		var col := CollisionShape3D.new()
		col.shape = shape
		col.position = box.get_center()
		it.add_child(col)
	it.collision_layer = 1 << (LAYER - 1)
	it.collision_mask = 0
	it.monitoring = false
	it.monitorable = true
	target.add_child(it)
	if highlight:
		it._grab_materials(target)
	return it


static func _meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		if c is Interactable:
			continue
		_meshes(c, out)


static func _rel(node: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D()
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


static func _local_aabb(target: Node3D) -> AABB:
	var list := []
	_meshes(target, list)
	var box := AABB()
	var first := true
	for mi in list:
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var b: AABB = _rel(m, target) * m.get_aabb() if m != target else m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		box = AABB(Vector3(-0.05, -0.05, -0.05), Vector3(0.1, 0.1, 0.1))
	return box


func _grab_materials(target: Node3D) -> void:
	var list := []
	_meshes(target, list)
	for mi in list:
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var mat := m.get_surface_override_material(i)
			if mat is ShaderMaterial and (mat as ShaderMaterial).shader == MaterialLib.PS1_SHADER:
				var dup := (mat as ShaderMaterial).duplicate() as ShaderMaterial
				m.set_surface_override_material(i, dup)
				_mats.append(dup)


func is_enabled() -> bool:
	return not enabled_fn.is_valid() or bool(enabled_fn.call())


func disabled_reason() -> String:
	return String(reason_fn.call()) if reason_fn.is_valid() else ""


func press() -> void:
	_flash = 0.9
	activated.emit(self)


func flash(amount := 0.6) -> void:
	_flash = maxf(_flash, amount)


func _process(delta: float) -> void:
	if _mats.is_empty():
		return
	_t += delta
	var h := _flash
	if glint and not travel and station == current_station and is_enabled():
		# An occasional soft glint so you can tell it's tappable.
		h += 0.16 * pow(maxf(0.0, sin(_t * 1.3)), 8.0)
	_flash = maxf(0.0, _flash - delta * 2.5)
	if absf(h - _last) > 0.002:
		_last = h
		for m in _mats:
			m.set_shader_parameter("highlight", h)
