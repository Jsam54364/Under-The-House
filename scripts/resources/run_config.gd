class_name RunConfig
extends Resource
## Economy and pacing for a run. Edit data/run_config.tres to rebalance without code.

@export_group("Start")
@export var starting_coins := 20
@export var starting_tickets := 0

@export_group("Spin packages")
## Every round starts by buying spins at the reels: a FULL package (more spins, fewer
## tickets) or a SHORT one (fewer spins, more tickets). Prices rise every deadline.
@export var spins_full := 7
@export var spins_short := 3
@export var tickets_full := 1
@export var tickets_short := 2
## Coin price per deadline; past the end of the list prices keep growing by endless_growth.
@export var cost_full: Array[int] = [3, 4, 6, 8, 11, 15, 20, 27, 36, 48]
@export var cost_short: Array[int] = [1, 2, 3, 4, 6, 8, 11, 15, 20, 27]

@export_group("Deadlines")
@export var rounds_per_deadline := 3
## Debt per deadline. The last entry is the final deadline (escape or endless).
@export var targets: Array[int] = [15, 28, 48, 75, 110, 150, 210, 300, 420, 600]
## In endless mode each deadline multiplies the previous target (and prices) by this.
@export var endless_growth := 1.5

@export_group("Bank")
## Interest paid on banked coins at the end of every round.
@export var interest_rate := 0.1
@export var tickets_per_round := 0
@export var tickets_per_deadline := 4
## Bonus tickets for each round skipped by paying a deadline early.
@export var early_pay_tickets_per_round := 2
## If you start a round unable to afford the cheapest package, The House lends you the
## difference...
@export var charity_coins := 3
## ...and adds this multiple of it to the current debt.
@export var charity_debt_mult := 2.0

@export_group("Curios")
## Charms on sale at once, shelf space for owned charms, and the first reroll's price
## (each reroll in a round costs one more).
@export var shop_slots := 4
@export var rack_size := 8
@export var reroll_base := 1
## Shop rarity weights [common, uncommon, rare, legendary] and how much each grows per deadline.
@export var rarity_weights: Array[float] = [60.0, 30.0, 9.0, 1.5]
@export var rarity_growth: Array[float] = [-3.0, 1.5, 1.5, 0.5]
