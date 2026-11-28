class_name StationCamera
extends Camera3D
## The player's eyes. Two modes:
##   FREE     standing by the stool: drag to look anywhere around the room
##   ENGAGED  sitting at a machine (tap it): the camera stays framed on it, a drag only
##            glances around a little, until you LEAVE
## On top of either: close-ups (a board, a charm), lean-ins while a machine plays, and
## overrides for the title and death shots. Moves are eased; trauma adds screen shake.

signal station_changed(index: int, station_name: String)  # "" when you leave a machine

## Framing per station, in the machine's local space (machine front faces +Z).
const FRAMING := {
	"Slots": {"eye": Vector3(0.0, 1.42, 1.8), "look": Vector3(0.0, 1.2, 0.0)},
	"House": {"eye": Vector3(0.0, 1.86, 1.95), "look": Vector3(0.0, 1.8, 0.0)},
	"Shop": {"eye": Vector3(0.0, 1.56, 1.28), "look": Vector3(0.0, 1.3, 0.0)},
	"Blackjack": {"eye": Vector3(0.0, 1.72, 1.45), "look": Vector3(0.0, 1.15, 0.25)},
	"Roulette": {"eye": Vector3(0.1, 1.62, 1.3), "look": Vector3(0.1, 0.86, 0.0)},
	"Poker": {"eye": Vector3(0.0, 1.45, 1.6), "look": Vector3(0.0, 1.25, 0.0)},
}
## Lean-in framings used while a machine is resolving a play.
const FOCUS := {
	"Slots": {"eye": Vector3(0.0, 1.27, 0.68), "look": Vector3(0.0, 1.22, 0.0)},
}
const ORDER := ["Slots", "House", "Shop", "Blackjack", "Roulette", "Poker"]
const MOVE_TIME := 0.6
## Free look: where you stand, and how far you can tilt.
const FREE_EYE := Vector3(0.0, 1.52, 0.3)
const PITCH_MIN := -0.85
const PITCH_MAX := 0.55
## While engaged, a drag can glance this far off the framing.
const GLANCE_YAW := 0.55
const GLANCE_PITCH := 0.35
## Radians of turn per screen-height of drag.
const DRAG_SPEED := 1.9

var stations: Array[Transform3D] = []
var focus_xf: Dictionary = {}
var names: Array[String] = []
var anchors: Dictionary = {}
var index := -1                 # engaged station, -1 = free look
var moving := false
var looking := false            # close-up on a board / charm; any tap returns
var yaw := 0.0                  # free look (0 = facing the reels, north)
var pitch := -0.12

var _glance := Vector2.ZERO     # engaged: (yaw, pitch) offset from the framing
var _focus := false
var _look_xf := Transform3D()
var _from: Transform3D
var _t := 1.0
var _trauma := 0.0
var _override: Variant = null   # a Transform3D that replaces everything (title/death shots)
var _smooth := Vector3.ZERO     # smoothed free look (yaw, pitch, unused)
var _glance_s := Vector2.ZERO   # smoothed glance


func setup(p_anchors: Dictionary) -> void:
	anchors = p_anchors
	stations.clear()
	names.clear()
	for n in ORDER:
		if not anchors.has(n):
			continue
		var a: Transform3D = anchors[n]
		var f: Dictionary = FRAMING[n]
		stations.append(Transform3D(Basis(), a * f["eye"]).looking_at(a * f["look"], Vector3.UP))
		names.append(n)
		if FOCUS.has(n):
			var ff: Dictionary = FOCUS[n]
			focus_xf[n] = Transform3D(Basis(), a * ff["eye"]).looking_at(a * ff["look"], Vector3.UP)
	fov = 60.0
	near = 0.06
	far = 14.0
	_from = _target()
	_t = 1.0


func engaged() -> bool:
	return index >= 0


func station_name() -> String:
	return names[index] if index >= 0 and index < names.size() else ""


func index_of(station: String) -> int:
	return names.find(station)


## Sit down at a machine.
func engage(station: String, instant := false) -> void:
	var i := index_of(station)
	if i < 0:
		return
	_begin_move(instant)
	looking = false
	_focus = false
	_glance = Vector2.ZERO
	index = i
	station_changed.emit(index, names[index])


## Same as engage (kept for the tests and the scripted shots).
func go_to_name(n: String, instant := false) -> void:
	engage(n, instant)


## Stand up and look around freely, still facing the machine you left.
func leave(instant := false) -> void:
	if index < 0:
		return
	var st := station_name()
	_begin_move(instant)
	looking = false
	_focus = false
	face(st)
	index = -1
	station_changed.emit(-1, "")


## Point the free look at a station (or any world point).
func face(station: String) -> void:
	if not anchors.has(station):
		return
	var a: Transform3D = anchors[station]
	face_point(a.origin + Vector3(0, 1.15, 0))


func face_point(p: Vector3) -> void:
	var d := p - FREE_EYE
	yaw = atan2(-d.x, -d.z)
	pitch = clampf(atan2(d.y, Vector2(d.x, d.z).length()), PITCH_MIN, PITCH_MAX)
	_smooth = Vector3(yaw, pitch, 0)


## A drag on the screen: `delta` is in screen-heights.
func drag(delta: Vector2) -> void:
	if _override != null or looking:
		return
	if index < 0:
		yaw -= delta.x * DRAG_SPEED
		pitch = clampf(pitch - delta.y * DRAG_SPEED, PITCH_MIN, PITCH_MAX)
	elif not _focus:
		_glance.x = clampf(_glance.x - delta.x * DRAG_SPEED, -GLANCE_YAW, GLANCE_YAW)
		_glance.y = clampf(_glance.y - delta.y * DRAG_SPEED, -GLANCE_PITCH, GLANCE_PITCH)


## Look back at the machine (engaged) after glancing away.
func recenter() -> void:
	_glance = Vector2.ZERO


## Point the camera somewhere special (title / death). Pass null to go back.
func set_override(xf: Variant, instant := false) -> void:
	_begin_move(instant)
	_override = xf


## Close-up on something flat facing +Z (a board, a charm): stand `dist` in front of it.
func look_at_node(target: Node3D, dist := 0.86, offset := Vector3.ZERO) -> void:
	if target == null or _override != null:
		return
	var front := target.global_basis.z.normalized()
	var c := target.global_position + target.global_basis * offset
	_begin_move(false)
	_look_xf = Transform3D(Basis(), c + front * dist + Vector3(0, dist * 0.18, 0)).looking_at(c, Vector3.UP)
	looking = true


func stop_looking() -> void:
	if not looking:
		return
	_begin_move(false)
	looking = false


## Lean in toward the current machine's screen (or back out).
func set_focus(on: bool) -> void:
	if _override != null or index < 0:
		return
	_begin_move(false)
	_focus = on
	if on:
		_glance = Vector2.ZERO


func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


## Where the camera wants to be right now.
func _target() -> Transform3D:
	if _override != null:
		return _override
	if looking:
		return _look_xf
	if index >= 0:
		var n := station_name()
		var base: Transform3D = focus_xf[n] if _focus and focus_xf.has(n) else stations[index]
		var g := Basis.from_euler(Vector3(_glance_s.y, _glance_s.x, 0.0))
		return Transform3D(base.basis * g, base.origin)
	return Transform3D(Basis.from_euler(Vector3(_smooth.y, _smooth.x, 0.0)), FREE_EYE)


func _begin_move(instant: bool) -> void:
	_from = global_transform if is_inside_tree() else _target()
	_t = 1.0 if instant else 0.0
	moving = not instant


static func _ease(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)  # smootherstep


func _process(delta: float) -> void:
	if stations.is_empty():
		return
	# Drags ease in quickly so touch jitter doesn't shake the room.
	var k := minf(1.0, delta * 16.0)
	_smooth.x = lerp_angle(_smooth.x, yaw, k)
	_smooth.y = lerpf(_smooth.y, pitch, k)
	_glance_s = _glance_s.lerp(_glance, k)
	var target := _target()
	var base := target
	if _t < 1.0:
		_t = minf(1.0, _t + delta / MOVE_TIME)
		var e := _ease(_t)
		var q := _from.basis.get_rotation_quaternion().slerp(target.basis.get_rotation_quaternion(), e)
		base = Transform3D(Basis(q), _from.origin.lerp(target.origin, e))
		if _t >= 1.0:
			moving = false
	# Trauma shake (squared for a punchy falloff).
	var rot := Vector3.ZERO
	var sway := Vector3.ZERO
	var s := _trauma * _trauma
	if s > 0.0001:
		rot = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.05 * s
		sway = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * 0.03 * s
		_trauma = maxf(0.0, _trauma - delta * 1.6)
	global_transform = Transform3D(base.basis * Basis.from_euler(rot), base.origin + base.basis * sway)
