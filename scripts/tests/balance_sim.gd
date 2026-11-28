extends Node
## Headless balance check: a simple bot plays whole runs (always the best affordable
## package, buys the priciest charm it can, banks what it doesn't need for next round's
## spins, pays early when it can) and prints how far runs get.
## Run:  godot --headless --path . res://scenes/tests/balance_sim.tscn -- runs=300 short=0

const SLOT_CONFIG := preload("res://data/slots/slot_config.tres")

var runs := 300
var prefer_short := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2 and kv[0] == "runs":
			runs = int(kv[1])
		if kv.size() == 2 and kv[0] == "short":
			prefer_short = kv[1] == "1"
	var reached := {}
	var charms_total := 0
	var spins_total := 0
	var won_total := 0
	var per_deadline_ev := {}
	for i in runs:
		var r := _play_run(1000 + i)
		reached[r["deadline"]] = int(reached.get(r["deadline"], 0)) + 1
		charms_total += int(r["charms"])
		spins_total += int(r["spins"])
		won_total += int(r["won"])
		for d in r["ev"]:
			var a: Array = per_deadline_ev.get(d, [])
			a.append(r["ev"][d])
			per_deadline_ev[d] = a
	var keys := reached.keys()
	keys.sort()
	var cum := 0
	var line := "FAILED AT DEADLINE: "
	for k in keys:
		line += "%d:%d  " % [k, reached[k]]
	print(line)
	var survive := "SURVIVED PAST:      "
	for d in range(1, 12):
		cum = 0
		for k in keys:
			if int(k) > d:
				cum += int(reached[k])
		survive += "%d:%d%%  " % [d, int(100.0 * cum / runs)]
	print(survive)
	var ev_line := "COINS/SPIN BY DEADLINE: "
	var dk := per_deadline_ev.keys()
	dk.sort()
	for d in dk:
		var arr: Array = per_deadline_ev[d]
		var s := 0.0
		for x in arr:
			s += x
		ev_line += "%d:%.1f  " % [d, s / arr.size()]
	print(ev_line)
	print("AVG CHARMS %.1f  AVG SPINS %.0f  WINS %d" % [float(charms_total) / runs, float(spins_total) / runs, won_total])
	get_tree().quit()


func _play_run(seed_v: int) -> Dictionary:
	GameState.new_run(seed_v)
	var spins := 0
	var ev := {}
	var guard := 0
	while GameState.run_active and guard < 400:
		guard += 1
		var d := GameState.deadline
		if GameState.phase == GameState.Phase.WON:
			return {"deadline": 99, "charms": GameState.charms.size(), "spins": spins, "won": 1, "ev": _evs(ev)}
		# Buy spins.
		var offers := GameState.spin_offers()
		var kind := "short" if prefer_short or not offers[0]["affordable"] else "full"
		GameState.buy_spins(kind)
		var won_round := 0
		var n := 0
		while GameState.plays_left > 0:
			GameState.spend_play()
			var res := SlotSpin.resolve(SLOT_CONFIG, RNG.stream("slots"), RNG.stream("charms"), GameState.plays_left == 0)
			var ctx: PlayContext = res["ctx"]
			GameState.add_coins(ctx.payout)
			CharmSystem.commit_after(res["after"])
			won_round += ctx.payout
			n += 1
			spins += 1
		if n > 0:
			var acc: Array = ev.get(d, [0.0, 0])
			ev[d] = [acc[0] + won_round, acc[1] + n]
		# Shop: buy the priciest affordable charm, repeatedly.
		var bought := true
		while bought:
			bought = false
			var best := -1
			var best_price := -1
			for s in GameState.shop_stock.size():
				if GameState.shop_block_reason(s) == "":
					var c := CharmSystem.get_charm(GameState.shop_stock[s])
					if c.price > best_price:
						best_price = c.price
						best = s
			if best >= 0:
				GameState.shop_buy(best)
				bought = true
		# Bank: keep next round's full package, deposit the rest. On the last round,
		# deposit what's needed to cover the debt first.
		var last := GameState.round_i >= GameState.rounds_per_deadline()
		var next_d := d + 1 if last else d
		var reserve := GameState.package_cost("full", next_d)
		if last:
			var need := maxi(0, GameState.target() - GameState.banked)
			GameState.deposit(mini(need, GameState.coins))
		GameState.deposit(maxi(0, GameState.coins - reserve))
		if GameState.can_pay_early():
			GameState.pay_early()
			GameState.continue_after_round()
			continue
		var res2 := GameState.end_round()
		if res2.get("failed", false):
			break
		if res2.get("won", false):
			return {"deadline": 99, "charms": GameState.charms.size(), "spins": spins, "won": 1, "ev": _evs(ev)}
		GameState.continue_after_round()
	return {"deadline": GameState.deadline, "charms": GameState.charms.size(), "spins": spins, "won": 0, "ev": _evs(ev)}


func _evs(ev: Dictionary) -> Dictionary:
	var out := {}
	for d in ev:
		out[d] = ev[d][0] / maxf(1.0, ev[d][1])
	return out
