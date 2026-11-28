class_name StationCamera
extends Camera3D
## Fixed camera stations around the stool. Moves between them with eased position and
## rotation, adds a faint breathing sway and trauma-based screen shake.

signal station_changed(index: int, station_name: String)

## Framing per station, in the machine's local space (machine front faces +Z).
const FRAMING := {
	"Slots": {"eye": Vector3(0.0, 1.42, 1.8), "look": Vector3(0.0, 1.2, 0.0)},
	"House": {"eye": Vector3(0.0, 1.86, 1.95), "look": Vector3(0.0, 1.8, 0.0)},
	"Blackjack": {"eye": Vector3(0.0, 1.72, 1.45), "look": Vector3(0.0, 1.15, 0.25)},
	"Roulette": {"eye": Vector3(0.1, 1.62, 1.3), "look": Vector3(0.1, 0.86, 0.0)},
	"Poker": {"eye": Vector3(0.0, 1.45, 1.6), "look": Vector3(0.0, 1.25, 0.0)},
}
## Lean-in framings used while a machine is resolving a play.
const FOCUS := {
	"Slots": {"eye": Vector3(0.0, 1.27, 0.68), "look": Vector3(0.0, 1.22, 0.0)},
}
const ORDER := ["Slots", "House", "Blackjack", "Roulette", "Poker"]
const MOVE_TIME := 0.65

var stations: Array[Transform3D] = []
var focus_xf: Dictionary = {}
var names: Array[String] = []
var index := 0
var moving := false

var _from: Transform3D
var _to: Transform3D
var _t := 1.0
var _trauma := 0.0
var _time := 0.0
var _override: Variant = null  # a Transform3D that replaces the station (title/death shots)
var looking := false            # close-up on a board / screen; any tap returns


func setup(anchors: Dictionary) -> void:
	stations.clear()
	names.clear()
	for n in ORDER:
		if not anchors.has(n):
			continue
		var a: Transform3D = anchors[n]
		var f: Dictionary = FRAMING[n]
		var eye: Vector3 = a * f["eye"]
		var look: Vector3 = a * f["look"]
		var xf := Transform3D(Basis(), eye).looking_at(look, Vector3.UP)
		stations.append(xf)
		names.append(n)
		if FOCUS.has(n):
			var ff: Dictionary = FOCUS[n]
			focus_xf[n] = Transform3D(Basis(), a * ff["eye"]).looking_at(a * ff["look"], Vector3.UP)
	fov = 58.0
	near = 0.08
	far = 14.0
	_to = stations[0]
	_from = _to
	_t = 1.0


func station_name() -> String:
	return names[index] if index < names.size() else ""


func index_of(station: String) -> int:
	return names.find(station)


func go_to(i: int, instant := false) -> void:
	if stations.is_empty():
		return
	looking = false
	i = posmod(i, stations.size())
	_from = _current_base()
	_to = stations[i]
	index = i
	if instant:
		_t = 1.0
	else:
		_t = 0.0
		moving = true
	station_changed.emit(index, names[index])


func go_to_name(n: String, instant := false) -> void:
	var i := index_of(n)
	if i >= 0:
		go_to(i, instant)


func next() -> void:
	go_to(index + 1)


func prev() -> void:
	go_to(index - 1)


## Point the camera somewhere special (title / death). Pass null to return to stations.
func set_override(xf: Variant, instant := false) -> void:
	_from = _current_base()
	_override = xf
	_to = xf if xf != null else stations[index]
	_t = 1.0 if instant else 0.0


## Close-up on a flat thing facing +Z (a board): stand `dist` in front of it.
func look_at_node(target: Node3D, dist := 0.86) -> void:
	if target == null or _override != null:
		return
	var front := target.global_basis.z.normalized()
	var c := target.global_position
	_from = _current_base()
	_to = Transform3D(Basis(), c + front * dist).looking_at(c, Vector3.UP)
	_t = 0.0
	looking = true


func stop_looking() -> void:
	if not looking:
		return
	looking = false
	_from = _current_base()
	_to = stations[index]
	_t = 0.0


## Lean in toward the current machine's screen (or back out).
func set_focus(on: bool) -> void:
	if _override != null:
		return
	var n := station_name()
	var target: Transform3D = focus_xf[n] if on and focus_xf.has(n) else stations[index]
	_from = _current_base()
	_to = target
	_t = 0.0


func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func _current_base() -> Transform3D:
	var e := _ease(_t)
	var q := _from.basis.get_rotation_quaternion().slerp(_to.basis.get_rotation_quaternion(), e)
	return Transform3D(Basis(q), _from.origin.lerp(_to.origin, e))


static func _ease(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)  # smootherstep


func _process(delta: float) -> void:
	if stations.is_empty():
		return
	_time += delta
	if _t < 1.0:
		_t = minf(1.0, _t + delta / MOVE_TIME)
		if _t >= 1.0:
			moving = false
	var base := _current_base()
	# No idle sway: with PS1 vertex snapping any constant drift makes the whole room
	# crawl and shimmer. The camera only moves on purpose (travel, shake).
	var sway := Vector3.ZERO
	var rot := Vector3.ZERO
	# Trauma shake (squared for a punchy falloff).
	var s := _trauma * _trauma
	if s > 0.0001:
		rot += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.05 * s
		sway += Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * 0.03 * s
		_trauma = maxf(0.0, _trauma - delta * 1.6)
	var b := base.basis * Basis.from_euler(rot)
	global_transform = Transform3D(b, base.origin + base.basis * sway)
