class_name CharmVisuals
extends RefCounted
## Makes the 3D charm objects from assets/models/charms.glb (one mesh per charm, named
## "Charm_<id>", origin at the bottom centre, front facing +Z).

const SCENE := preload("res://assets/models/charms.glb")

static var _lib: Node3D


static func make(id: StringName) -> Node3D:
	if _lib == null:
		_lib = SCENE.instantiate()
		MaterialLib.apply(_lib)
	var holder := Node3D.new()
	holder.name = "Charm_%s" % id
	var src := _lib.find_child("Charm_%s" % id, true, false) as MeshInstance3D
	if src:
		var mi := src.duplicate() as MeshInstance3D
		mi.transform = Transform3D()
		holder.add_child(mi)
	holder.set_meta("charm_id", id)
	return holder


## Height of the charm's look-at point above its origin.
const CENTER := Vector3(0, 0.06, 0)


## Pop in from nothing with a little bounce.
static func pop_in(n: Node3D, delay := 0.0) -> void:
	n.scale = Vector3.ONE * 0.01
	var t := n.create_tween()
	t.tween_interval(delay)
	t.tween_property(n, "scale", Vector3.ONE * 1.25, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(n, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## A hop and a squash when the charm does something.
static func bump(n: Node3D) -> void:
	var base: Vector3 = n.get_meta("base_pos", n.position)
	n.set_meta("base_pos", base)
	var t := n.create_tween()
	t.tween_property(n, "position", base + Vector3(0, 0.04, 0), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(n, "scale", Vector3(0.85, 1.25, 0.85), 0.08)
	t.tween_property(n, "position", base, 0.16).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(n, "scale", Vector3(1.15, 0.85, 1.15), 0.08)
	t.tween_property(n, "scale", Vector3.ONE, 0.12)


## Shrink away (sold, broken, bought out of the shop), then free.
static func vanish(n: Node3D, spin := true) -> void:
	var t := n.create_tween()
	t.tween_property(n, "position", n.position + Vector3(0, 0.08, 0), 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if spin:
		t.parallel().tween_property(n, "rotation:y", n.rotation.y + TAU, 0.35)
	t.parallel().tween_property(n, "scale", Vector3.ONE * 1.3, 0.12)
	t.tween_property(n, "scale", Vector3.ONE * 0.01, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_callback(n.queue_free)


## Snap in two: the halves tip over and fall away.
static func shatter(n: Node3D) -> void:
	var t := n.create_tween()
	t.tween_property(n, "rotation:z", 0.5, 0.12)
	t.tween_property(n, "rotation:z", -0.4, 0.1)
	t.tween_property(n, "position", n.position + Vector3(0, -0.12, 0.05), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.parallel().tween_property(n, "rotation:x", 1.4, 0.35)
	t.parallel().tween_property(n, "scale", Vector3.ONE * 0.01, 0.35)
	t.tween_callback(n.queue_free)
