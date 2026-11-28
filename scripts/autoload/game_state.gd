extends Node
## The run: deadlines, rounds, spins, coins in hand, banked coins, tickets, charms and
## the CURIOS stock. Each round starts by buying a spin package at the reels with coins
## in hand. Only BANKED coins (deposited at The House) count toward the debt; interest
## is paid on them at the end of each round. Tickets buy charms.

enum Phase { TITLE, PLAYING, ROUND_SUMMARY, DEAD, WON }

const CONFIG_PATH := "res://data/run_config.tres"

var config: RunConfig
var phase: Phase = Phase.TITLE
var run_active := false

var seed_value := 0
var deadline := 1
var round_i := 1
var coins := 0
var banked := 0
var tickets := 0
var plays_left := 0          # spins left this round
var plays_max := 0
var needs_spins := false     # the round has started but no package is bought yet
var endless := false
var debt_extra := 0          # added to the current target by The House's "charity"
## Run-level slot modifiers from outside the charms (the debug menu). See SlotLogic.
var slot_mods: Dictionary = SlotLogic.empty_mods()
## Owned charms in shelf order, and their saved counters (streaks, stacks).
var charms: Array[StringName] = []
var charm_state: Dictionary = {}
## CURIOS stock: charm ids, &"" for a sold-out slot. Restocks every round.
var shop_stock: Array[StringName] = []
var shop_rerolls := 0
var busy := false            # a play is resolving: block station changes, rounds ending, saves

var stats := {}


func _ready() -> void:
	config = load(CONFIG_PATH)
	_reset_stats()


func _reset_stats() -> void:
	stats = {"plays": 0, "spins": 0, "coins_won": 0, "coins_lost": 0, "biggest_win": 0,
		"deposited": 0, "interest": 0, "voids": 0, "jackpots": 0, "deadlines_paid": 0}


# ------------------------------------------------------------------ queries

func rounds_per_deadline() -> int:
	return config.rounds_per_deadline


func target() -> int:
	return target_for(deadline) + debt_extra


func target_for(d: int) -> int:
	var n := config.targets.size()
	if d <= n:
		return config.targets[d - 1]
	return int(round(config.targets[n - 1] * pow(config.endless_growth, d - n)))


func final_deadline() -> int:
	return config.targets.size()


func is_final_deadline() -> bool:
	return deadline == final_deadline() and not endless


func rounds_left() -> int:
	return config.rounds_per_deadline - round_i + 1


func can_pay_early() -> bool:
	return run_active and phase == Phase.PLAYING and banked >= target() and not busy


func shortfall() -> int:
	return maxi(0, target() - banked)


## Coin price of a spin package ("full" / "short") at a deadline.
func package_cost(kind: String, d := -1) -> int:
	if d < 0:
		d = deadline
	var table: Array[int] = config.cost_full if kind == "full" else config.cost_short
	var n := table.size()
	if d <= n:
		return table[d - 1]
	return int(round(table[n - 1] * pow(config.endless_growth, d - n)))


## The two packages on offer this round: [{kind, spins, cost, tickets, affordable}].
func spin_offers() -> Array:
	var t := CharmSystem.totals()
	var out := []
	for kind in ["full", "short"]:
		var spins: int = (config.spins_full if kind == "full" else config.spins_short) + int(t["spins"])
		var tix: int = (config.tickets_full if kind == "full" else config.tickets_short) + int(t["tickets_buy"])
		var cost := package_cost(kind)
		out.append({"kind": kind, "spins": spins, "cost": cost, "tickets": tix, "affordable": coins >= cost})
	return out


func interest_rate() -> float:
	return config.interest_rate + float(CharmSystem.totals()["interest"])


func reroll_cost() -> int:
	return maxi(0, config.reroll_base + shop_rerolls - int(CharmSystem.totals()["reroll_discount"]))


func rack_full() -> bool:
	return charms.size() >= config.rack_size


# ------------------------------------------------------------------ run flow

func new_run(seed_in: int) -> void:
	seed_value = seed_in
	RNG.set_seed(seed_in)
	_reset_stats()
	deadline = 1
	round_i = 1
	endless = false
	debt_extra = 0
	coins = config.starting_coins
	banked = 0
	tickets = config.starting_tickets
	slot_mods = SlotLogic.empty_mods()
	charms.clear()
	charm_state.clear()
	shop_stock.clear()
	shop_rerolls = 0
	EventBus.slot_mods_changed.emit()
	EventBus.charms_changed.emit()
	run_active = true
	phase = Phase.PLAYING
	EventBus.run_started.emit()
	EventBus.deadline_started.emit(deadline, target())
	begin_round()


## Start a round: no spins until a package is bought, a fresh CURIOS stock. Autosaves.
func begin_round() -> void:
	plays_max = 0
	plays_left = 0
	needs_spins = true
	phase = Phase.PLAYING
	var charity := 0
	var cheapest := package_cost("short")
	if coins < cheapest:
		charity = cheapest - coins
		coins += charity
		debt_extra += int(round(charity * config.charity_debt_mult))
	shop_rerolls = 0
	restock_shop()
	_emit_all()
	EventBus.round_started.emit(deadline, round_i)
	if charity > 0:
		EventBus.house_says.emit("BROKE? HAVE %d¢. ON YOUR TAB, DOUBLED." % charity, &"smug")
	SaveManager.save_run()


## Buy this round's spins. Returns the offer bought, or {} if it can't be.
func buy_spins(kind: String) -> Dictionary:
	if not needs_spins or busy or phase != Phase.PLAYING:
		return {}
	var offer: Dictionary = {}
	for o in spin_offers():
		if o["kind"] == kind:
			offer = o
	if offer.is_empty() or coins < int(offer["cost"]):
		return {}
	take_coins(int(offer["cost"]))
	needs_spins = false
	plays_max = int(offer["spins"])
	plays_left = plays_max
	add_tickets(int(offer["tickets"]))
	EventBus.plays_changed.emit(plays_left, plays_max)
	EventBus.spins_bought.emit(kind, plays_max, int(offer["tickets"]))
	SaveManager.save_run()
	return offer


## A machine finished a play: autosave so a resumed run never replays the same spins.
func play_done() -> void:
	SaveManager.save_run()


func spend_play() -> bool:
	if plays_left <= 0 or phase != Phase.PLAYING:
		return false
	plays_left -= 1
	stats["plays"] += 1
	EventBus.plays_changed.emit(plays_left, plays_max)
	return true


func add_coins(n: int) -> void:
	if n == 0:
		return
	coins += n
	if n > 0:
		stats["coins_won"] += n
		stats["biggest_win"] = maxi(stats["biggest_win"], n)
	EventBus.coins_changed.emit(coins, n)


func take_coins(n: int) -> bool:
	if n > coins:
		return false
	coins -= n
	stats["coins_lost"] += n
	EventBus.coins_changed.emit(coins, -n)
	return true


func add_tickets(n: int) -> void:
	tickets += n
	EventBus.tickets_changed.emit(tickets, n)


## Move coins from hand into the bank. Returns the amount actually deposited.
func deposit(n: int) -> int:
	n = clampi(n, 0, coins)
	if n <= 0:
		return 0
	coins -= n
	banked += n
	stats["deposited"] += n
	EventBus.coins_changed.emit(coins, -n)
	EventBus.banked_changed.emit(banked, n)
	EventBus.on_deposit.emit(n)
	return n


## Pay the current deadline before its last round. Skipped rounds pay bonus tickets.
func pay_early() -> Dictionary:
	if not can_pay_early():
		return {}
	var skipped := config.rounds_per_deadline - round_i
	var bonus := config.tickets_per_deadline + skipped * config.early_pay_tickets_per_round
	return _settle_deadline(bonus, skipped)


## End the current round: interest, tickets, and the deadline check on the last round.
## Returns a summary for the UI. The caller shows it, then calls continue_after_round().
func end_round() -> Dictionary:
	var summary := {"deadline": deadline, "round": round_i, "interest": 0, "tickets": 0,
		"deadline_due": false, "paid": false, "failed": false, "won": false}
	var interest := int(floor(banked * interest_rate()))
	if interest > 0:
		banked += interest
		stats["interest"] += interest
		EventBus.banked_changed.emit(banked, interest)
	summary["interest"] = interest
	if config.tickets_per_round > 0:
		add_tickets(config.tickets_per_round)
	summary["tickets"] = config.tickets_per_round
	EventBus.on_round_end.emit(summary)
	if round_i >= config.rounds_per_deadline:
		summary["deadline_due"] = true
		if banked >= target():
			summary.merge(_settle_deadline(config.tickets_per_deadline, 0), true)
		else:
			summary["failed"] = true
			summary["short"] = target() - banked
			_fail()
	else:
		round_i += 1
		phase = Phase.ROUND_SUMMARY
	return summary


func _settle_deadline(bonus_tickets: int, skipped: int) -> Dictionary:
	var paid_amount := target()
	banked -= paid_amount
	stats["deadlines_paid"] += 1
	EventBus.banked_changed.emit(banked, -paid_amount)
	EventBus.on_deadline_paid.emit(deadline, paid_amount)
	bonus_tickets += int(CharmSystem.totals()["deadline_tickets"])
	add_tickets(bonus_tickets)
	var res := {"paid": true, "paid_amount": paid_amount, "bonus_tickets": bonus_tickets, "skipped": skipped,
		"paid_deadline": deadline}
	if is_final_deadline():
		res["won"] = true
		phase = Phase.WON
		run_active = true
		EventBus.run_won.emit(summary_stats())
	else:
		deadline += 1
		round_i = 1
		debt_extra = 0
		phase = Phase.ROUND_SUMMARY
		EventBus.deadline_started.emit(deadline, target())
	return res


func _fail() -> void:
	phase = Phase.DEAD
	run_active = false
	SaveManager.clear_run()
	SaveManager.record_run_end(summary_stats(), false)
	EventBus.run_failed.emit(summary_stats())


func continue_after_round() -> void:
	if phase == Phase.ROUND_SUMMARY:
		begin_round()


func choose_endless() -> void:
	endless = true
	deadline += 1
	round_i = 1
	debt_extra = 0
	EventBus.deadline_started.emit(deadline, target())
	begin_round()


func choose_escape() -> void:
	run_active = false
	SaveManager.record_run_end(summary_stats(), true)
	SaveManager.clear_run()


func abandon_run() -> void:
	if run_active:
		SaveManager.record_run_end(summary_stats(), false)
	run_active = false
	phase = Phase.TITLE
	SaveManager.clear_run()


func summary_stats() -> Dictionary:
	var s := stats.duplicate()
	s["deadline"] = deadline
	s["round"] = round_i
	s["seed"] = RNG.seed_to_code(seed_value)
	s["banked"] = banked
	s["coins"] = coins
	s["endless"] = endless
	return s


# ------------------------------------------------------------------ charms & curios

func add_charm(id: StringName) -> bool:
	if rack_full() or charms.has(id) or CharmSystem.get_charm(id) == null:
		return false
	charms.append(id)
	EventBus.charms_changed.emit()
	EventBus.slot_mods_changed.emit()
	return true


func remove_charm(id: StringName) -> void:
	if not charms.has(id):
		return
	charms.erase(id)
	charm_state.erase(String(id))
	EventBus.charms_changed.emit()
	EventBus.slot_mods_changed.emit()


func sell_charm(id: StringName) -> int:
	var c := CharmSystem.get_charm(id)
	if c == null or not charms.has(id) or busy:
		return 0
	remove_charm(id)
	add_tickets(c.sell_price())
	SaveManager.save_run()
	return c.sell_price()


## Why a stock slot can't be bought right now ("" if it can).
func shop_block_reason(slot: int) -> String:
	if slot < 0 or slot >= shop_stock.size() or shop_stock[slot] == &"":
		return "SOLD OUT"
	var c := CharmSystem.get_charm(shop_stock[slot])
	if rack_full():
		return "YOUR SHELVES ARE FULL. SELL A CHARM AT THE REELS."
	if tickets < CharmSystem.price_of(c):
		return "NOT ENOUGH TICKETS (%d ¤)" % CharmSystem.price_of(c)
	return ""


func shop_buy(slot: int) -> CharmData:
	if shop_block_reason(slot) != "" or busy:
		return null
	var c := CharmSystem.get_charm(shop_stock[slot])
	tickets -= CharmSystem.price_of(c)
	EventBus.tickets_changed.emit(tickets, -CharmSystem.price_of(c))
	shop_stock[slot] = &""
	add_charm(c.id)
	EventBus.shop_changed.emit()
	SaveManager.save_run()
	return c


func shop_reroll() -> bool:
	var cost := reroll_cost()
	if tickets < cost or busy:
		return false
	tickets -= cost
	EventBus.tickets_changed.emit(tickets, -cost)
	shop_rerolls += 1
	restock_shop()
	EventBus.on_shop_reroll.emit()
	SaveManager.save_run()
	return true


## Fill every shop slot with a charm you don't own, rarer ones more likely later on.
func restock_shop() -> void:
	var rng := RNG.stream("shop")
	shop_stock.clear()
	var taken: Array[StringName] = charms.duplicate()
	for i in config.shop_slots:
		var weights: Array[float] = []
		for r in 4:
			weights.append(maxf(0.0, config.rarity_weights[r] + config.rarity_growth[r] * (deadline - 1)))
		var rarity := RNG.weighted_index("shop", weights)
		var pick: StringName = &""
		# Try the rolled rarity first, then anything left.
		for attempt in 2:
			var cands: Array[StringName] = []
			for c in CharmSystem.pool():
				if not taken.has(c.id) and (attempt == 1 or c.rarity == rarity):
					cands.append(c.id)
			if not cands.is_empty():
				pick = cands[rng.randi_range(0, cands.size() - 1)]
				break
		shop_stock.append(pick)
		if pick != &"":
			taken.append(pick)
	EventBus.shop_changed.emit()


## Adjust a slot modifier (the debug menu uses this; charms add theirs on top).
func mod_slot(kind: String, id: String, amount: float) -> void:
	if kind == "luck":
		slot_mods["luck"] = float(slot_mods.get("luck", 0.0)) + amount
	elif kind == "chance":
		slot_mods["chance"][id] = float(slot_mods["chance"].get(id, 1.0)) * amount
	else:
		slot_mods[kind][id] = float(slot_mods[kind].get(id, 0.0)) + amount
	EventBus.slot_mods_changed.emit()


func set_busy(b: bool) -> void:
	busy = b
	EventBus.play_busy_changed.emit(b)


func _emit_all() -> void:
	EventBus.coins_changed.emit(coins, 0)
	EventBus.banked_changed.emit(banked, 0)
	EventBus.tickets_changed.emit(tickets, 0)
	EventBus.plays_changed.emit(plays_left, plays_max)
	EventBus.charms_changed.emit()
	EventBus.shop_changed.emit()


# ------------------------------------------------------------------ save / load

func to_dict() -> Dictionary:
	return {
		"version": 2, "seed": str(seed_value), "deadline": deadline, "round": round_i,
		"coins": str(coins), "banked": str(banked), "tickets": tickets,
		"plays_left": plays_left, "plays_max": plays_max, "needs_spins": needs_spins, "endless": endless,
		"debt_extra": str(debt_extra), "stats": stats.duplicate(), "rng": RNG.get_state(),
		"slot_mods": slot_mods.duplicate(true), "charms": charms.map(func(c): return String(c)),
		"charm_state": charm_state.duplicate(true),
		"shop_stock": shop_stock.map(func(c): return String(c)), "shop_rerolls": shop_rerolls,
	}


func from_dict(d: Dictionary) -> bool:
	if int(d.get("version", 0)) != 2:
		return false
	seed_value = int(str(d["seed"]))
	deadline = int(d["deadline"])
	round_i = int(d["round"])
	coins = int(str(d["coins"]))
	banked = int(str(d["banked"]))
	tickets = int(d["tickets"])
	plays_max = int(d.get("plays_max", 0))
	plays_left = int(d.get("plays_left", plays_max))
	needs_spins = bool(d.get("needs_spins", plays_max == 0))
	endless = bool(d.get("endless", false))
	debt_extra = int(str(d.get("debt_extra", "0")))
	charms.clear()
	for c in d.get("charms", []):
		if CharmSystem.get_charm(StringName(c)) != null:
			charms.append(StringName(c))
	charm_state = (d.get("charm_state", {}) as Dictionary).duplicate(true)
	shop_stock.clear()
	for c in d.get("shop_stock", []):
		shop_stock.append(StringName(c))
	shop_rerolls = int(d.get("shop_rerolls", 0))
	slot_mods = SlotLogic.empty_mods()
	var sm: Dictionary = d.get("slot_mods", {})
	for k in ["value", "chance", "pattern"]:
		var src: Dictionary = sm.get(k, {})
		for id in src:
			slot_mods[k][id] = src[id]
	slot_mods["luck"] = float(sm.get("luck", 0.0))
	EventBus.slot_mods_changed.emit()
	EventBus.charms_changed.emit()
	_reset_stats()
	var st: Dictionary = d.get("stats", {})
	for k in st:
		stats[k] = int(st[k])
	RNG.set_state(d.get("rng", {"seed": str(seed_value)}))
	run_active = true
	phase = Phase.PLAYING
	EventBus.run_started.emit()
	EventBus.deadline_started.emit(deadline, target())
	_emit_all()
	EventBus.round_started.emit(deadline, round_i)
	return true
