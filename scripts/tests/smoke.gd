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
	for m in ["room", "slots", "house", "blackjack", "roulette", "poker", "coin"]:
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
	check(is_equal_approx(SlotLogic.base_for(r2, 3), 7 * 3.0 * 3), "full row of sevens = value x mult x bet")
	# Run modifiers: +2 value on sevens and +1 on the FULL ROW multiplier.
	var mods := SlotLogic.empty_mods()
	mods["value"]["seven"] = 2
	mods["pattern"]["row"] = 1.0
	var r2m := SlotLogic.evaluate(cfg, g2, SlotLogic.values(cfg, mods), SlotLogic.multipliers(cfg, mods))
	check(is_equal_approx(SlotLogic.base_for(r2m, 1), 9 * 4.0), "value and multiplier modifiers apply")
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
			total += SlotLogic.base_for(res, 1)
	var rtp := total / n
	print("INFO slot return per coin bet: %.3f" % rtp)
	check(rtp > 1.0 and rtp < 2.5, "slot return in sane range")


func _test_economy() -> void:
	SaveManager.clear_run()
	GameState.new_run(777)
	check(GameState.coins == 20 and GameState.banked == 0, "new run starts with 20 coins")
	check(GameState.plays_left == 7, "7 plays per round")
	check(GameState.deposit(10) == 10 and GameState.banked == 10, "deposit moves coins to bank")
	var s1 := GameState.end_round()
	check(s1["interest"] == 1 and GameState.banked == 11, "10% interest paid")
	GameState.continue_after_round()
	check(GameState.round_i == 2 and GameState.plays_left == 7, "round 2 refilled")
	GameState.deposit(GameState.coins - 1)
	check(GameState.can_pay_early(), "can pay early once banked >= debt")
	var paid := GameState.pay_early()
	check(paid.get("paid", false) and GameState.deadline == 2, "early payment advances the deadline")
	GameState.continue_after_round()
	check(GameState.target() == 40, "deadline 2 debt is 40")
	GameState.take_coins(GameState.coins)
	GameState.round_i = 2
	GameState.end_round()
	GameState.continue_after_round()
	check(GameState.coins == 3 and GameState.target() == 46, "broke at round start: House lends 3, debt +6")
	GameState.round_i = 3
	GameState.banked = 0
	var fail := GameState.end_round()
	check(fail.get("failed", false) and not GameState.run_active, "missing a deadline ends the run")
	check(GameState.target_for(12) == 350000 * 16, "endless growth x4 per deadline")
	# Save/load round trip.
	GameState.new_run(999)
	GameState.add_coins(5)
	var d := GameState.to_dict()
	GameState.new_run(1)
	check(GameState.from_dict(d) and GameState.coins == 25 and GameState.seed_value == 999, "run save round-trips")
	check(RNG.code_to_seed(RNG.seed_to_code(123456789)) == 123456789, "seed codes round-trip")
	GameState.abandon_run()


func _screen_pos(main: Node, world: Vector3) -> Vector2:
	var vp: SubViewport = main.view.viewport
	var p: Vector2 = main.cam.unproject_position(world)
	return p / Vector2(vp.size) * get_viewport().get_visible_rect().size


func _test_game_scene() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	for i in 10:
		await get_tree().process_frame
	check(main.room.anchors.size() == 5, "room has 5 station anchors (got %d)" % main.room.anchors.size())
	main.start_new_run(4242)
	for i in 5:
		await get_tree().process_frame
	check(GameState.run_active, "run starts from main")
	var before_plays := GameState.plays_left
	GameState.slot_bet = 1
	main.slots.do_action(&"pull")
	check(GameState.busy, "pull starts a play")
	var t := 0.0
	while GameState.busy and t < 20.0:
		await get_tree().process_frame
		t += 1.0 / 60.0
	check(not GameState.busy, "slot play resolves")
	check(GameState.plays_left == before_plays - 1, "pull spends one play")
	# Diegetic input: tap the lever through the real raycast path.
	main.cam.go_to_name("Slots", true)
	for i in 3:
		await get_tree().physics_frame
	var plays_now := GameState.plays_left
	main.tap_at(_screen_pos(main, main.slots.lever.global_position + Vector3(0, 0.25, 0)))
	check(GameState.busy, "tapping the lever pulls it")
	t = 0.0
	while GameState.busy and t < 20.0:
		await get_tree().process_frame
		t += 1.0 / 60.0
	check(GameState.plays_left == plays_now - 1, "lever tap spent a play")
	plays_now = GameState.plays_left
	main.tap_at(_screen_pos(main, main.slots.buttons[&"BtnSpin"].global_position))
	check(GameState.busy, "tapping the big SPIN button pulls")
	t = 0.0
	while GameState.busy and t < 20.0:
		await get_tree().process_frame
		t += 1.0 / 60.0
	check(GameState.plays_left == plays_now - 1, "SPIN tap spent a play")
	var bet_before := GameState.slot_bet
	GameState.add_coins(100)
	main.tap_at(_screen_pos(main, main.slots.buttons[&"BtnBetUp"].global_position))
	check(GameState.slot_bet > bet_before, "tapping BET UP raises the bet (%d -> %d)" % [bet_before, GameState.slot_bet])
	GameState.slot_bet = 1
	main.slots.force_next = "jackpot"
	var coins_before := GameState.coins
	main.slots.do_action(&"pull")
	t = 0.0
	while GameState.busy and t < 30.0:
		await get_tree().process_frame
		t += 1.0 / 60.0
	check(GameState.coins > coins_before + 100, "forced jackpot pays big")
	main._step_station(1)
	for i in 50:
		await get_tree().process_frame
	check(main.cam.station_name() == "House", "station switch to The House")
	var coins := GameState.coins
	main.tap_at(_screen_pos(main, main.house.keys[&"deposit_all"].global_position))
	t = 0.0
	await get_tree().process_frame
	while GameState.busy and t < 10.0:
		await get_tree().process_frame
		t += 1.0 / 60.0
	check(GameState.coins == 0 and GameState.banked >= coins, "deposit all at The House")
	main.tap_at(_screen_pos(main, main.house.keys[&"pay"].global_position))
	t = 0.0
	await get_tree().process_frame
	while (GameState.busy or GameState.deadline < 2) and t < 15.0:
		await get_tree().process_frame
		t += 1.0 / 60.0
	check(GameState.deadline == 2, "PAY key pays the debt")
	check(GameState.phase == GameState.Phase.PLAYING and GameState.plays_left == GameState.plays_max, "next round starts after the CRT summary")
	main._step_station(-1)
	for i in 50:
		await get_tree().process_frame
	main.tap_at(_screen_pos(main, main.room.anchors["House"].origin + Vector3(0, 1.8, 0)))
	for i in 50:
		await get_tree().process_frame
	check(main.cam.station_name() == "House", "tapping The House from the slots walks over")
	GameState.abandon_run()
	main.queue_free()
	await get_tree().process_frame
