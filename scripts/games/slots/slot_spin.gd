class_name SlotSpin
extends RefCounted
## One spin of the reels, decided all at once before anything animates: roll the grid
## with the current charms, score the lines, run the charm triggers and work out the
## payout. The machine then plays it back; the balance sim and the tests call it directly.

## Returns {grid, result, ctx, triggers, after}:
##   result   SlotLogic.evaluate() output (lines, cursed, voided)
##   ctx      PlayContext with base, mult and payout
##   triggers charm effects on this payout, in order [{id, text}]
##   after    charm events after the spin [{id, text, broke}] (commit with CharmSystem.commit_after)
static func resolve(config: SlotConfig, rng: RandomNumberGenerator, charm_rng: RandomNumberGenerator,
		last_spin: bool, force := "") -> Dictionary:
	var mods := CharmSystem.slot_mods()
	var w := SlotLogic.weights(config, mods)
	var grid := SlotLogic.roll(config, rng, w)
	if force == "jackpot":
		var seven := index_of(config, &"seven")
		for c in grid.size():
			for r in (grid[c] as Array).size():
				grid[c][r] = seven
	elif force == "void":
		var eye := index_of(config, &"eye")
		grid[0][0] = eye
		grid[2][1] = eye
		grid[4][2] = eye
	var vals := SlotLogic.values(config, mods)
	var mults := SlotLogic.multipliers(config, mods)
	var result := SlotLogic.evaluate(config, grid, vals, mults, bool(mods.get("no_void", false)))
	var ctx := PlayContext.new(&"slots")
	ctx.voided = result["voided"]
	ctx.tags["grid"] = grid
	ctx.tags["cursed"] = result["cursed"]
	if not ctx.voided:
		for l in result["lines"]:
			ctx.add_base(float(l["value"]))
	var triggers := CharmSystem.on_spin(ctx, result, last_spin)
	ctx.compute()
	var after := CharmSystem.after_spin(ctx, charm_rng)
	return {"grid": grid, "result": result, "ctx": ctx, "triggers": triggers, "after": after}


static func index_of(config: SlotConfig, id: StringName) -> int:
	for i in config.symbols.size():
		if config.symbols[i].id == id:
			return i
	return 0
