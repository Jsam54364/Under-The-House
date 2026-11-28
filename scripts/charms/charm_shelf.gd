class_name CharmShelf
extends Node3D
## The two shelves under the reels' boards: your charms, in the order you bought them.
## Tap one to look at it up close (and sell it). Charms hop when they trigger.

signal charm_tapped(id: StringName, node: Node3D)

var slots: Array[Node3D] = []      # CharmSlot0..7 markers from the model
var nodes: Dictionary = {}         # charm id -> Node3D
var station := "Slots"


func setup(model: Node3D, p_station: String) -> void:
	station = p_station
	for i in 8:
		var m := model.find_child("CharmSlot%d" % i, true, false) as Node3D
		if m:
			m.scale = Vector3.ONE * 1.15
			slots.append(m)
	EventBus.charms_changed.connect(refresh)
	refresh()


func refresh() -> void:
	var owned: Array[StringName] = GameState.charms
	# Gone: sold or broken (broken ones are animated by the machine first).
	for id in nodes.keys():
		if not owned.has(id):
			var n: Node3D = nodes[id]
			nodes.erase(id)
			if is_instance_valid(n) and not n.is_queued_for_deletion():
				CharmVisuals.vanish(n)
	# New, and keep the rest in shelf order.
	for i in owned.size():
		if i >= slots.size():
			break
		var id := owned[i]
		var slot := slots[i]
		var n: Node3D = nodes.get(id)
		if n == null:
			n = CharmVisuals.make(id)
			slot.add_child(n)
			nodes[id] = n
			var it := Interactable.wrap(n, &"charm", station, "", Callable(), 0.012)
			it.glint = false
			it.activated.connect(func(_it: Interactable) -> void: charm_tapped.emit(id, n))
			CharmVisuals.pop_in(n, 0.05 * i)
		elif n.get_parent() != slot:
			n.reparent(slot, false)
			n.transform = Transform3D()
			n.remove_meta("base_pos")


func node_for(id: StringName) -> Node3D:
	return nodes.get(id)


func bump(id: StringName) -> void:
	var n := node_for(id)
	if n == null:
		return
	CharmVisuals.bump(n)
	var it := n.get_node_or_null("Tap_charm") as Interactable
	if it:
		it.flash(1.0)


## Play the breaking animation; the caller removes the charm from the run after.
func shatter(id: StringName) -> void:
	var n := node_for(id)
	if n == null:
		return
	nodes.erase(id)
	CharmVisuals.shatter(n)
