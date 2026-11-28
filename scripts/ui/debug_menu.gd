class_name DebugMenu
extends RefCounted
## Debug tools: add coins/tickets/spins, bank the debt, skip a deadline, force slot
## results, give charms, restock the shop, trigger the death scene, restart on a seed.


static func open(parent: Node, main: Node) -> Control:
	var m := UIKit.modal(parent, 670)
	var box: VBoxContainer = m["box"]
	var root: Control = m["root"]
	box.add_child(UIKit.label("DEBUG", 40, UIKit.GREEN, HORIZONTAL_ALIGNMENT_CENTER))
	var info := UIKit.label("SEED %s   DEADLINE %d   ROUND %d" % [RNG.seed_to_code(GameState.seed_value), GameState.deadline,
		GameState.round_i], 20, UIKit.GREEN, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(info)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	box.add_child(grid)
	var run := GameState.run_active and GameState.phase == GameState.Phase.PLAYING
	var items := [
		["+100¢", func(): GameState.add_coins(100)],
		["+10K¢", func(): GameState.add_coins(10000)],
		["+10 ¤", func(): GameState.add_tickets(10)],
		["+1 SPIN", func():
			GameState.needs_spins = false
			GameState.plays_left += 1
			GameState.plays_max = maxi(GameState.plays_max, GameState.plays_left)
			EventBus.plays_changed.emit(GameState.plays_left, GameState.plays_max)],
		["BANK THE DEBT", func():
			var need := GameState.shortfall()
			GameState.banked += need
			EventBus.banked_changed.emit(GameState.banked, need)],
		["SKIP DEADLINE", func():
			var need := GameState.shortfall()
			GameState.banked += need
			EventBus.banked_changed.emit(GameState.banked, need)
			main.call("debug_skip_deadline")],
		["NEXT: JACKPOT", func(): main.call("debug_force_slots", "jackpot")],
		["NEXT: VOID", func(): main.call("debug_force_slots", "void")],
		["DIE NOW", func(): main.call("debug_die")],
		["+1 ALL VALUES", func():
			for s in main.slots.config.symbols:
				if not s.cursed:
					GameState.mod_slot("value", String(s.id), 1.0)],
		["+1 LUCK", func(): GameState.mod_slot("luck", "", 1.0)],
		["+1 ALL PATTERNS", func():
			for p in main.slots.config.patterns:
				GameState.mod_slot("pattern", String(p.id), 1.0)],
		["EYES x2 CHANCE", func(): GameState.mod_slot("chance", "eye", 2.0)],
		["RANDOM CHARM", func():
			var pool := CharmSystem.pool().filter(func(c): return not GameState.charms.has(c.id))
			if not pool.is_empty():
				GameState.add_charm(pool.pick_random().id)],
		["RESTOCK CURIOS", func(): GameState.restock_shop()],
	]
	for it in items:
		var cb: Callable = it[1]
		var b := UIKit.button(it[0], func():
			if cb.is_valid():
				cb.call(), 20, 200)
		b.disabled = not cb.is_valid() or not run
		grid.add_child(b)
	var seed_row := HBoxContainer.new()
	var edit := LineEdit.new()
	edit.placeholder_text = "SEED"
	edit.text = RNG.seed_to_code(GameState.seed_value)
	edit.custom_minimum_size = Vector2(200, 48)
	seed_row.add_child(edit)
	seed_row.add_child(UIKit.button("RESTART WITH SEED", func():
		UIKit.close_modal(root)
		main.call("start_new_run", RNG.code_to_seed(edit.text), "SEED " + edit.text.to_upper()), 20, 320))
	box.add_child(seed_row)
	box.add_child(UIKit.button("CLOSE", func(): UIKit.close_modal(root), 20, 160))
	return root
