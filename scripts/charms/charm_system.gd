class_name CharmSystem
extends RefCounted
## What the charms on your shelves do. Static effects (luck, symbol chances and values,
## pattern multipliers, economy) are summed from each charm's params; triggers with
## special timing run around each spin. Charm state (streaks, stacks) lives in
## GameState.charm_state so it saves with the run.

const POOL_PATH := "res://data/charms/charm_pool.tres"
const LOADED_DIE_MAX := 6
const TALLY_STEP := 0.1

static var _pool: CharmPool
static var _by_id: Dictionary = {}


static func pool() -> Array[CharmData]:
	if _pool == null:
		_pool = load(POOL_PATH)
		for c in _pool.charms:
			_by_id[c.id] = c
	return _pool.charms


static func get_charm(id: StringName) -> CharmData:
	pool()
	return _by_id.get(id)


static func has(id: StringName) -> bool:
	return GameState.charms.has(id)


## Sum of every owned charm's params, plus dynamic bonuses (the loaded die's streak).
static func totals() -> Dictionary:
	var t := {"luck": 0.0, "chance": {}, "value": {}, "value_set": {}, "pattern": {}, "spins": 0, "interest": 0.0,
		"tickets_buy": 0, "shop_discount": 0, "reroll_discount": 0, "deadline_tickets": 0, "no_void": false}
	for id in GameState.charms:
		var c := get_charm(id)
		if c == null:
			continue
		var p := c.params
		t["luck"] += float(p.get("luck", 0.0))
		for k in ["spins", "tickets_buy", "shop_discount", "reroll_discount", "deadline_tickets"]:
			t[k] += int(p.get(k, 0))
		t["interest"] += float(p.get("interest", 0.0))
		if bool(p.get("no_void", false)):
			t["no_void"] = true
		for sid in p.get("chance", {}):
			t["chance"][sid] = float(t["chance"].get(sid, 1.0)) * float(p["chance"][sid])
		for sid in p.get("value", {}):
			t["value"][sid] = int(t["value"].get(sid, 0)) + int(p["value"][sid])
		for sid in p.get("value_set", {}):
			t["value_set"][sid] = maxi(int(t["value_set"].get(sid, 0)), int(p["value_set"][sid]))
		for pid in p.get("pattern", {}):
			t["pattern"][pid] = float(t["pattern"].get(pid, 0.0)) + float(p["pattern"][pid])
	if has(&"loaded_die"):
		t["luck"] += float(mini(int(state(&"loaded_die", 0)), LOADED_DIE_MAX))
	return t


## Slot modifiers for SlotLogic: the run's own mods (debug menu) plus the charms.
static func slot_mods() -> Dictionary:
	var m := SlotLogic.empty_mods()
	var base: Dictionary = GameState.slot_mods
	var t := totals()
	m["luck"] = float(base.get("luck", 0.0)) + float(t["luck"])
	for k in ["value", "pattern"]:
		for id in base.get(k, {}):
			m[k][id] = base[k][id]
		for id in t[k]:
			m[k][id] = m[k].get(id, 0) + t[k][id]
	for id in base.get("chance", {}):
		m["chance"][id] = base["chance"][id]
	for id in t["chance"]:
		m["chance"][id] = float(m["chance"].get(id, 1.0)) * float(t["chance"][id])
	m["value_set"] = t["value_set"]
	m["no_void"] = t["no_void"]
	return m


static func state(id: StringName, default: Variant = 0) -> Variant:
	return GameState.charm_state.get(String(id), default)


static func set_state(id: StringName, v: Variant) -> void:
	GameState.charm_state[String(id)] = v


## Payout triggers after the lines are scored. Changes ctx (base/mult) and returns what
## happened, in order, for the machine to show: [{id, text}].
static func on_spin(ctx: PlayContext, result: Dictionary, last_spin: bool) -> Array:
	var out := []
	var lines: Array = result["lines"]
	var eyes := int(result["cursed"])
	var owned: Array = GameState.charms
	# 1) Extra base.
	if owned.has(&"sea_shell") and not lines.is_empty() and not ctx.voided:
		var best := 0.0
		for l in lines:
			best = maxf(best, float(l["value"]))
		ctx.add_base(best)
		out.append({"id": &"sea_shell", "text": "+%s¢" % _num(best)})
	# 2) Additive multipliers.
	if owned.has(&"third_eye") and eyes > 0 and ctx.base > 0.0:
		ctx.add_mult(float(eyes))
		out.append({"id": &"third_eye", "text": "+%dX" % eyes})
	if owned.has(&"tally_chalk"):
		var stacks := int(state(&"tally_chalk", 0))
		if stacks > 0 and ctx.base > 0.0:
			ctx.add_mult(stacks * TALLY_STEP)
			out.append({"id": &"tally_chalk", "text": "+%sX" % _num(stacks * TALLY_STEP)})
	# 3) Multiplicative.
	if ctx.base > 0.0 and not ctx.voided:
		if owned.has(&"brass_knuckles") and lines.size() >= 3:
			ctx.x_mult(2.0)
			out.append({"id": &"brass_knuckles", "text": "X2"})
		if owned.has(&"snake_eyes") and eyes == 2:
			ctx.x_mult(3.0)
			out.append({"id": &"snake_eyes", "text": "X3"})
		if owned.has(&"last_call") and last_spin:
			ctx.x_mult(3.0)
			out.append({"id": &"last_call", "text": "X3"})
	return out


## After the payout is known: streaks, stacks and breakage. Returns events to show:
## [{id, text, broke}]. Changes GameState.charm_state; removals are applied by
## commit_after() once the machine has shown them.
static func after_spin(ctx: PlayContext, rng: RandomNumberGenerator) -> Array:
	var out := []
	var lost := ctx.payout <= 0
	if has(&"loaded_die"):
		var streak := int(state(&"loaded_die", 0))
		streak = streak + 1 if lost else 0
		set_state(&"loaded_die", streak)
		if lost and streak <= LOADED_DIE_MAX:
			out.append({"id": &"loaded_die", "text": "+1 LUCK", "broke": false})
	if has(&"tally_chalk") and lost:
		set_state(&"tally_chalk", int(state(&"tally_chalk", 0)) + 1)
		out.append({"id": &"tally_chalk", "text": "+%sX" % _num(TALLY_STEP), "broke": false})
	if has(&"wishbone"):
		var c := get_charm(&"wishbone")
		if rng.randf() < float(c.params.get("snap", 0.125)):
			out.append({"id": &"wishbone", "text": "SNAPPED!", "broke": true})
	return out


static func commit_after(events: Array) -> void:
	for e in events:
		if e.get("broke", false):
			GameState.remove_charm(e["id"])


## Price in tickets after discounts.
static func price_of(c: CharmData) -> int:
	return maxi(1, c.price - int(totals()["shop_discount"]))


static func _num(v: float) -> String:
	return str(int(round(v))) if is_equal_approx(v, round(v)) else "%.1f" % v
