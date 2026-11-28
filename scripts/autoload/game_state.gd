extends Node
## The run: deadlines, rounds, plays, coins in hand, banked coins and tickets.
## Coins in hand are what you bet with; only BANKED coins (deposited at The House)
## count toward the debt. Interest is paid on banked coins at the end of each round.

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
var plays_left := 0
var plays_max := 0
var endless := false
var debt_extra := 0          # added to the current target by The House's "charity"
var slot_bet := 1
## Run-level slot modifiers (symbol value/chance, pattern multipliers, luck). See SlotLogic.
var slot_mods: Dictionary = {"value": {}, "chance": {}, "pattern": {}, "luck": 0.0}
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


## Valid bets for the slot machine given the coins in hand.
func bet_options() -> Array[int]:
	var out: Array[int] = []
	for b in config.bet_ladder:
		if b <= maxi(coins, 1):
			out.append(b)
	if out.is_empty():
		out.append(1)
	return out


func clamp_bet(b: int) -> int:
	var opts := bet_options()
	var best := opts[0]
	for o in opts:
		if o <= b:
			best = o
	return best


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
	slot_bet = 1
	slot_mods = SlotLogic.empty_mods()
	EventBus.slot_mods_changed.emit()
	run_active = true
	phase = Phase.PLAYING
	EventBus.run_started.emit()
	EventBus.deadline_started.emit(deadline, target())
	begin_round()


## Refill plays and announce the round. Autosaves.
func begin_round() -> void:
	plays_max = config.plays_per_round
	plays_left = plays_max
	phase = Phase.PLAYING
	var charity := 0
	if coins <= 0:
		charity = config.charity_coins
		coins += charity
		debt_extra += int(round(charity * config.charity_debt_mult))
	_emit_all()
	EventBus.round_started.emit(deadline, round_i)
	if charity > 0:
		EventBus.house_says.emit("BROKE? HAVE %d¢. ON YOUR TAB, DOUBLED." % charity, &"smug")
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
	var interest := int(floor(banked * config.interest_rate))
	if interest > 0:
		banked += interest
		stats["interest"] += interest
		EventBus.banked_changed.emit(banked, interest)
	summary["interest"] = interest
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


## Adjust a slot modifier (charms, shop and the debug menu use this).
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


# ------------------------------------------------------------------ save / load

func to_dict() -> Dictionary:
	return {
		"version": 1, "seed": str(seed_value), "deadline": deadline, "round": round_i,
		"coins": str(coins), "banked": str(banked), "tickets": tickets,
		"plays_left": plays_left, "plays_max": plays_max, "endless": endless,
		"debt_extra": str(debt_extra), "slot_bet": slot_bet, "stats": stats, "rng": RNG.get_state(),
		"slot_mods": slot_mods,
	}


func from_dict(d: Dictionary) -> bool:
	if int(d.get("version", 0)) != 1:
		return false
	seed_value = int(str(d["seed"]))
	deadline = int(d["deadline"])
	round_i = int(d["round"])
	coins = int(str(d["coins"]))
	banked = int(str(d["banked"]))
	tickets = int(d["tickets"])
	plays_max = int(d.get("plays_max", config.plays_per_round))
	plays_left = int(d.get("plays_left", plays_max))
	endless = bool(d.get("endless", false))
	debt_extra = int(str(d.get("debt_extra", "0")))
	slot_bet = int(d.get("slot_bet", 1))
	slot_mods = SlotLogic.empty_mods()
	var sm: Dictionary = d.get("slot_mods", {})
	for k in ["value", "chance", "pattern"]:
		var src: Dictionary = sm.get(k, {})
		for id in src:
			slot_mods[k][id] = src[id]
	slot_mods["luck"] = float(sm.get("luck", 0.0))
	EventBus.slot_mods_changed.emit()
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
