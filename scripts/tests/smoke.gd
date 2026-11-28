extends Node
## Headless smoke test, run by CI before exporting the APK:
##   godot --headless --path . res://scenes/tests/smoke.tscn
## Prints PASS/FAIL lines and "RESULT: PASS" or "RESULT: FAIL", exits with 0 or 1.

var failures := 0
var passes := 0


func _ready() -> void:
	await get_tree().process_frame
	_test_data()
	_test_slot_rules()
	_test_rtp()
	_test_economy()
	_test_charms()
	_test_no_repeat()
	await _test_game_scene()
	print("RESULT: %s (%d passed, %d failed)" % ["PASS" if failures == 0 else "FAIL", passes, failures])
	get_tree().quit(0 if failures == 0 else 1)


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _cfg() -> SlotConfig:
	return load("res://data/slots/slot_config.tres")


func _test_data() -> void:
	var cfg := _cfg()
	check(cfg != null, "slot config loads")
	check(cfg.symbols.size() == 8, "8 symbols")
	check(cfg.patterns.size() == 12, "12 patterns")
	var cursed := 0
	for s in cfg.symbols:
		if s.cursed:
			cursed += 1
	check(cursed == 1, "exactly one cursed symbol")
	var rc: RunConfig = load("res://data/run_config.tres")
	check(rc.targets.size() == 10 and rc.targets[0] == 15, "run config targets")
	check(CharmSystem.pool().size() >= 36, "charm pool has %d charms" % CharmSystem.pool().size())
	var ids := {}
	for c in CharmSystem.pool():
		ids[c.id] = true
	check(ids.size() == CharmSystem.pool().size(), "charm ids are unique")
	for m in ["room", "slots", "house", "blackjack", "roulette", "poker", "shop", "charms", "coin"]:
		check(ResourceLoader.exists("res://assets/models/%s.glb" % m), "model %s exists" % m)


func _grid_of(cfg: SlotConfig, id: StringName) -> Array:
	var idx := 0
	for i in cfg.symbols.size():
		if cfg.symbols[i].id == id:
			idx = i
	var g := []
	for c in cfg.columns:
		var col := []
		for r in cfg.rows:
			col.append(idx)
		g.append(col)
	return g


func _idx(cfg: SlotConfig, id: StringName) -> int:
	for i in cfg.symbols.size():
		if cfg.symbols[i].id == id:
			return i
	return -1


func _test_slot_rules() -> void:
	var cfg := _cfg()
	# A grid with no matches at all (rows cycle through 5 symbols, columns differ).
	var ids := [&"lemon", &"cherry", &"bell", &"horseshoe", &"diamond"]
	var g := []
	for c in 5:
		g.append([_idx(cfg, ids[c % 5]), _idx(cfg, ids[(c + 2) % 5]), _idx(cfg, ids[(c + 4) % 5])])
	var r := SlotLogic.evaluate(cfg, g)
	check(r["lines"].is_empty() and not r["voided"], "no-match grid pays nothing")
	# One full row of sevens: exactly one FULL ROW line (smaller rows hidden).
	var g2 := []
	for c in 5:
		g2.append([_idx(cfg, &"seven"), _idx(cfg, ids[c % 5]), _idx(cfg, ids[(c + 2) % 5])])
	var r2 := SlotLogic.evaluate(cfg, g2)
	var names := []
	for l in r2["lines"]:
		names.append(String((l["pattern"] as PatternData).id))
	check(names == ["row"], "full row hides 3s and 4s (got %s)" % [names])
	check(is_equal_approx(SlotLogic.base_for(r2), 8 * 3.0), "full row of sevens = value x mult")
	# Run modifiers: +2 value on sevens and +1 on the FULL ROW multiplier.
	var mods := SlotLogic.empty_mods()
	mods["value"]["seven"] = 2
	mods["pattern"]["row"] = 1.0
	var r2m := SlotLogic.evaluate(cfg, g2, SlotLogic.values(cfg, mods), SlotLogic.multipliers(cfg, mods))
	check(is_equal_approx(SlotLogic.base_for(r2m), 10 * 4.0), "value and multiplier modifiers apply")
	var lucky := SlotLogic.empty_mods()
	lucky["luck"] = 3.0
	var c0 := SlotLogic.chances(cfg, SlotLogic.empty_mods())
	var c1 := SlotLogic.chances(cfg, lucky)
	check(c1[_idx(cfg, &"seven")] > c0[_idx(cfg, &"seven")] and c1[_idx(cfg, &"eye")] < c0[_idx(cfg, &"eye")], "luck favours rare symbols over the curse")
	var total := 0.0
	for x in c0:
		total += x
	check(absf(total - 100.0) < 0.01, "chances sum to 100%")
	check(SlotLogic.rarity(c0[_idx(cfg, &"seven")], false)["name"] == "LEGENDARY", "seven is legendary")
	# Jackpot grid includes the jackpot line.
	var r3 := SlotLogic.evaluate(cfg, _grid_of(cfg, &"lemon"))
	var has_jp := false
	for l in r3["lines"]:
		if (l["pattern"] as PatternData).full_grid:
			has_jp = true
	check(has_jp, "full grid pays the jackpot")
	# Three eyes void the spin.
	var g4 := _grid_of(cfg, &"lemon")
	g4[0][0] = _idx(cfg, &"eye")
	g4[2][1] = _idx(cfg, &"eye")
	g4[4][2] = _idx(cfg, &"eye")
	check(SlotLogic.evaluate(cfg, g4)["voided"], "three eyes void the spin")
	# Zig pattern.
	var g5 := []
	for c in 5:
		g5.append([_idx(cfg, ids[c % 5]), _idx(cfg, ids[(c + 2) % 5]), _idx(cfg, ids[(c + 4) % 5])])
	var bell := _idx(cfg, &"bell")
	for cell in [Vector2i(0, 0), Vector2i(1, 1), Vector2i(2, 2), Vector2i(3, 1), Vector2i(4, 0)]:
		g5[cell.x][cell.y] = bell
	var zig := false
	for l in SlotLogic.evaluate(cfg, g5)["lines"]:
		if (l["pattern"] as PatternData).id == &"fang":
			zig = true
	check(zig, "FANG (V) pattern found")
	# THE PIT: a ring around the centre hides the trios and pillars inside it.
	var g6 := []
	for c in 5:
		g6.append([_idx(cfg, ids[c % 5]), _idx(cfg, ids[(c + 2) % 5]), _idx(cfg, ids[(c + 4) % 5])])
	var key := _idx(cfg, &"key")
	for cell in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(1, 1), Vector2i(3, 1), Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2)]:
		g6[cell.x][cell.y] = key
	var pit_names := []
	for l in SlotLogic.evaluate(cfg, g6)["lines"]:
		pit_names.append(String((l["pattern"] as PatternData).id))
	check(pit_names == ["pit"], "THE PIT hides the lines inside it (got %s)" % [pit_names])


func _test_rtp() -> void:
	var cfg := _cfg()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var total := 0.0
	var n := 4000
	for i in n:
		var res := SlotLogic.evaluate(cfg, SlotLogic.roll(cfg, rng))
		if not res["voided"]:
			total += SlotLogic.base_for(res)
	var rtp := total / n
	print("INFO base coins per spin: %.3f" % rtp)
	check(rtp > 1.4 and rtp < 3.0, "base coins per spin in sane range")


func _test_economy() -> void:
	SaveManager.clear_run()
	GameState.new_run(777)
	check(GameState.coins == 20 and GameState.banked == 0, "new run starts with 20 coins")
	check(GameState.needs_spins and GameState.plays_left == 0, "a round starts with no spins until a package is bought")
	var offers := GameState.spin_offers()
	check(offers.size() == 2 and offers[0]["spins"] == 7 and offers[1]["spins"] == 3, "FULL is 7 spins, SHORT is 3")
	check(int(offers[0]["tickets"]) < int(offers[1]["tickets"]), "SHORT pays more tickets than FULL")
	var full := GameState.buy_spins("full")
	check(not full.is_empty() and GameState.plays_left == 7 and GameState.coins == 20 - int(full["cost"]) and GameState.tickets == 1,
		"buying FULL: 7 spins, coins paid, +1 ticket")
	check(GameState.buy_spins("short").is_empty(), "one package per round")
	check(GameState.deposit(10) == 10 and GameState.banked == 10, "deposit moves coins to bank")
	var s1 := GameState.end_round()
	check(s1["interest"] == 1 and GameState.banked == 11, "10% interest paid")
	GameState.continue_after_round()
	check(GameState.round_i == 2 and GameState.needs_spins and GameState.plays_left == 0, "round 2 asks for spins again")
	check(GameState.shop_stock.size() == 4 and not GameState.shop_stock.has(&""), "CURIOS restocks every round")
	GameState.deposit(GameState.coins - 2)
	check(GameState.can_pay_early(), "can pay early once banked >= debt")
	var paid := GameState.pay_early()
	check(paid.get("paid", false) and GameState.deadline == 2, "early payment advances the deadline")
	GameState.continue_after_round()
	check(GameState.target() == 28, "deadline 2 debt is 28 (got %d, extra %d)" % [GameState.target(), GameState.debt_extra])
	GameState.take_coins(GameState.coins)
	GameState.round_i = 2
	GameState.end_round()
	GameState.continue_after_round()
	var short_cost := GameState.package_cost("short")
	check(GameState.coins == short_cost and GameState.target() == 28 + short_cost * 2,
		"broke at round start: House lends a SHORT package, debt +double")
	GameState.round_i = 3
	GameState.banked = 0
	var fail := GameState.end_round()
	check(fail.get("failed", false) and not GameState.run_active, "missing a deadline ends the run")
	check(GameState.target_for(12) == int(round(600 * pow(1.5, 2))), "endless growth x1.5 per deadline")
	# Save/load round trip.
	GameState.new_run(999)
	GameState.add_coins(5)
	GameState.add_charm(&"lucky_paw")
	CharmSystem.set_state(&"tally_chalk", 3)
	var stock := GameState.shop_stock.duplicate()
	var d := GameState.to_dict()
	GameState.new_run(1)
	check(GameState.from_dict(d) and GameState.coins == 25 and GameState.seed_value == 999, "run save round-trips")
	check(GameState.charms.size() == 1 and GameState.charms[0] == &"lucky_paw" and int(CharmSystem.state(&"tally_chalk")) == 3
		and GameState.shop_stock == stock,
		"charms, charm state and shop stock save")
	check(RNG.code_to_seed(RNG.seed_to_code(123456789)) == 123456789, "seed codes round-trip")
	GameState.abandon_run()


func _test_charms() -> void:
	var cfg := _cfg()
	GameState.new_run(31337)
	var base := SlotLogic.chances(cfg, CharmSystem.slot_mods())
	GameState.add_charm(&"lemon_token")
	var with_token := SlotLogic.chances(cfg, CharmSystem.slot_mods())
	check(with_token[_idx(cfg, &"lemon")] > base[_idx(cfg, &"lemon")] * 1.5, "LEMON TOKEN makes lemons land more often")
	GameState.add_charm(&"fly_swatter")
	check(SlotLogic.chances(cfg, CharmSystem.slot_mods())[_idx(cfg, &"lemon")] == 0.0, "FLY SWATTER stops lemons")
	GameState.remove_charm(&"fly_swatter")
	GameState.add_charm(&"lucky_paw")
	check(is_equal_approx(float(CharmSystem.slot_mods()["luck"]), 1.0), "LUCKY PAW adds 1 luck")
	GameState.add_charm(&"gilded_lemon")
	check(SlotLogic.values(cfg, CharmSystem.slot_mods())[_idx(cfg, &"lemon")] == 4.0, "GILDED LEMON: lemons worth 2 + 2")
	GameState.add_charm(&"alchemy_jar")
	check(SlotLogic.values(cfg, CharmSystem.slot_mods())[_idx(cfg, &"lemon")] == 10.0, "ALCHEMY JAR sets lemons to 8, gilded adds 2")
	check(SlotLogic.values(cfg, CharmSystem.slot_mods())[_idx(cfg, &"cherry")] == 8.0, "ALCHEMY JAR sets cherries to 8")
	# Payout triggers on a known result: three lines, two eyes.
	GameState.charms.clear()
	for id in [&"sea_shell", &"brass_knuckles", &"snake_eyes", &"last_call"]:
		GameState.add_charm(id)
	var ctx := PlayContext.new(&"slots")
	var lines := [{"value": 2.0}, {"value": 6.0}, {"value": 4.0}]
	for l in lines:
		ctx.add_base(l["value"])
	var trig := CharmSystem.on_spin(ctx, {"lines": lines, "cursed": 2, "voided": false}, true)
	ctx.compute()
	check(ctx.base == 18.0, "SEA SHELL repeats the biggest line (12 + 6)")
	check(ctx.payout == 18 * 2 * 3 * 3 and trig.size() == 4, "KNUCKLES x2, SNAKE EYES x3, LAST CALL x3 (paid %d)" % ctx.payout)
	# Third eye: no void, +1x per eye.
	GameState.charms.clear()
	GameState.add_charm(&"third_eye")
	check(bool(CharmSystem.slot_mods()["no_void"]), "THIRD EYE stops voids")
	var g4 := _grid_of(cfg, &"lemon")
	g4[0][0] = _idx(cfg, &"eye")
	g4[2][1] = _idx(cfg, &"eye")
	g4[4][2] = _idx(cfg, &"eye")
	check(not SlotLogic.evaluate(cfg, g4, [], {}, true)["voided"], "no_void keeps three eyes from voiding")
	# Streaks and stacks.
	GameState.charms.clear()
	GameState.add_charm(&"loaded_die")
	GameState.add_charm(&"tally_chalk")
	var lose := PlayContext.new(&"slots")
	lose.compute()
	var rng := RandomNumberGenerator.new()
	CharmSystem.after_spin(lose, rng)
	CharmSystem.after_spin(lose, rng)
	check(is_equal_approx(float(CharmSystem.slot_mods()["luck"]), 2.0), "LOADED DIE: +1 luck per losing spin in a row")
	check(int(CharmSystem.state(&"tally_chalk")) == 2, "TALLY CHALK counts losing spins")
	var win := PlayContext.new(&"slots")
	win.add_base(5)
	win.compute()
	CharmSystem.after_spin(win, rng)
	check(is_equal_approx(float(CharmSystem.slot_mods()["luck"]), 0.0), "a win resets the loaded die")
	# Economy charms.
	GameState.charms.clear()
	for id in [&"coin_purse", &"ticket_punch", &"piggy_bank", &"coupon"]:
		GameState.add_charm(id)
	var offers := GameState.spin_offers()
	check(offers[0]["spins"] == 8 and offers[0]["tickets"] == 2, "COIN PURSE +1 spin, TICKET PUNCH +1 ticket")
	check(is_equal_approx(GameState.interest_rate(), 0.15), "PIGGY BANK +5% interest")
	var pricey := CharmSystem.get_charm(&"hourglass")
	check(CharmSystem.price_of(pricey) == pricey.price - 1 and GameState.reroll_cost() == 0, "COUPON: 1 off charms and rerolls")
	# Shop: buy, full shelves, sell.
	GameState.charms.clear()
	GameState.tickets = 100
	GameState.restock_shop()
	var first := GameState.shop_stock[0]
	var bought := GameState.shop_buy(0)
	check(bought != null and GameState.charms.has(first) and GameState.shop_stock[0] == &"", "buying from CURIOS")
	var t0 := GameState.tickets
	check(GameState.shop_reroll() and GameState.tickets == t0 - 1 and GameState.reroll_cost() == 2, "reroll costs 1, then 2")
	for c in CharmSystem.pool():
		GameState.add_charm(c.id)
	check(GameState.charms.size() == 8 and GameState.rack_full(), "shelves hold 8 charms")
	check(GameState.shop_block_reason(1).begins_with("YOUR SHELVES ARE FULL"), "can't buy with full shelves")
	var tk := GameState.tickets
	var sold := GameState.charms[0]
	var got := GameState.sell_charm(sold)
	check(got >= 1 and GameState.tickets == tk + got and not GameState.charms.has(sold), "selling returns tickets")
	GameState.abandon_run()


## The run autosaves after every spin, so resuming never replays spins already seen.
func _test_no_repeat() -> void:
	var cfg := _cfg()
	GameState.new_run(2024)
	GameState.buy_spins("full")
	var grids := []
	for i in 3:
		GameState.spend_play()
		var res := SlotSpin.resolve(cfg, RNG.stream("slots"), RNG.stream("charms"), false)
		grids.append(res["grid"])
		GameState.play_done()
	var saved := GameState.to_dict()
	var next_live: Array = SlotSpin.resolve(cfg, RNG.stream("slots"), RNG.stream("charms"), false)["grid"]
	GameState.from_dict(saved)
	var next_resumed: Array = SlotSpin.resolve(cfg, RNG.stream("slots"), RNG.stream("charms"), false)["grid"]
	check(next_resumed == next_live and not grids.has(next_resumed), "resuming continues the spin sequence (no repeats)")
	check(grids[0] != grids[1] and grids[1] != grids[2], "consecutive spins differ")
	GameState.abandon_run()


func _screen_pos(main: Node, world: Vector3) -> Vector2:
	var vp: SubViewport = main.view.viewport
	var p: Vector2 = main.cam.unproject_position(world)
	return p / Vector2(vp.size) * get_viewport().get_visible_rect().size


func _wait_idle(limit := 20.0) -> void:
	var t := 0.0
	await get_tree().process_frame
	while GameState.busy and t < limit:
		await get_tree().process_frame
		t += 1.0 / 60.0


func _settle(frames := 50) -> void:
	for i in frames:
		await get_tree().process_frame


func _test_game_scene() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _settle(10)
	check(main.room.anchors.size() == 6, "room has 6 station anchors (got %d)" % main.room.anchors.size())
	main.start_new_run(4242)
	await _settle(5)
	check(GameState.run_active, "run starts from main")
	check(not main.cam.engaged(), "a run starts in free look")
	var yaw0: float = main.cam.yaw
	main.cam.drag(Vector2(0.3, 0))
	check(main.cam.yaw < yaw0, "dragging right turns the view right")
	main.cam.face("Slots")
	await _settle(40)
	main.tap_at(_screen_pos(main, main.room.anchors["Slots"].origin + Vector3(0, 1.0, 0)))
	await _settle(50)
	check(main.cam.station_name() == "Slots", "tapping the reels sits you down")
	check(main.hud.leave_button.visible, "LEAVE shows while sitting at a machine")
	main.tap_at(_screen_pos(main, main.slots.buttons[&"BtnSpin"].global_position))
	check(not GameState.busy and GameState.needs_spins, "SPIN does nothing until spins are bought")
	main.tap_at(_screen_pos(main, main.slots.buttons[&"BtnFull"].global_position))
	await _settle(2)
	check(not GameState.needs_spins and GameState.plays_left == 7, "tapping FULL buys 7 spins")
	var before_plays := GameState.plays_left
	main.tap_at(_screen_pos(main, main.slots.buttons[&"BtnSpin"].global_position))
	check(GameState.busy, "tapping the big SPIN button spins")
	await _wait_idle()
	check(not GameState.busy and GameState.plays_left == before_plays - 1, "a spin uses one spin")
	check(SaveManager.has_run(), "the run is saved after the spin")
	var plays_now := GameState.plays_left
	main.tap_at(_screen_pos(main, main.slots.lever.global_position + Vector3(0, 0.25, 0)))
	check(GameState.busy, "tapping the lever pulls it")
	await _wait_idle()
	check(GameState.plays_left == plays_now - 1, "lever tap spent a spin")
	GameState.add_charm(&"sea_shell")
	await _settle(10)
	var cn: Node3D = main.slots.shelf.node_for(&"sea_shell")
	check(cn != null and cn.is_inside_tree(), "a bought charm appears on the shelf")
	main.slots.force_next = "jackpot"
	var coins_before := GameState.coins
	main.slots.do_action(&"pull")
	await _wait_idle(30.0)
	check(GameState.coins > coins_before + 100, "forced jackpot pays big")
	await _settle(20)
	main.tap_at(_screen_pos(main, cn.global_position + Vector3(0, 0.05, 0)))
	await _settle(30)
	check(main.cam.looking and main.hud.card.visible and main.hud.card_sell.visible, "tapping a charm shows its card with SELL")
	var tk := GameState.tickets
	main._sell(&"sea_shell")
	check(not GameState.charms.has(&"sea_shell") and GameState.tickets > tk, "SELL removes the charm for tickets")
	await _settle(30)
	main._leave()
	await _settle(40)
	check(not main.cam.engaged(), "LEAVE stands you up")
	main.cam.face("Shop")
	await _settle(40)
	main.tap_at(_screen_pos(main, main.room.anchors["Shop"].origin + Vector3(0, 1.8, 0)))
	await _settle(50)
	check(main.cam.station_name() == "Shop", "tapping CURIOS sits you down at it")
	GameState.tickets = 50
	EventBus.tickets_changed.emit(GameState.tickets, 0)
	var want: StringName = GameState.shop_stock[1]
	main.tap_at(_screen_pos(main, main.shop.buy_buttons[1].global_position))
	check(main.shop.selected == 1 and main.hud.card.visible and not GameState.charms.has(want), "first press picks the charm")
	main.tap_at(_screen_pos(main, main.shop.buy_buttons[1].global_position))
	check(GameState.charms.has(want) and GameState.shop_stock[1] == &"", "second press buys it")
	var t_before := GameState.tickets
	main.tap_at(_screen_pos(main, main.shop.reroll_button.global_position))
	check(GameState.tickets == t_before - 1 and not GameState.shop_stock.has(&""), "REROLL restocks for a ticket")
	main._leave()
	await _settle(40)
	main.cam.face("House")
	await _settle(40)
	main.tap_at(_screen_pos(main, main.room.anchors["House"].origin + Vector3(0, 1.8, 0)))
	await _settle(50)
	check(main.cam.station_name() == "House", "tapping The House sits you down at it")
	var coins := GameState.coins
	main.tap_at(_screen_pos(main, main.house.keys[&"deposit_all"].global_position))
	await _wait_idle(10.0)
	check(GameState.coins == 0 and GameState.banked >= coins, "deposit all at The House")
	main.tap_at(_screen_pos(main, main.house.keys[&"pay"].global_position))
	var t := 0.0
	await get_tree().process_frame
	while (GameState.busy or GameState.deadline < 2) and t < 15.0:
		await get_tree().process_frame
		t += 1.0 / 60.0
	check(GameState.deadline == 2, "PAY key pays the debt")
	check(GameState.phase == GameState.Phase.PLAYING and GameState.needs_spins, "next round starts and asks for spins")
	GameState.abandon_run()
	main.queue_free()
	await get_tree().process_frame
