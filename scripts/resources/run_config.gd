class_name RunConfig
extends Resource
## Economy and pacing for a run. Edit data/run_config.tres to rebalance without code.

@export_group("Start")
@export var starting_coins := 20
@export var starting_tickets := 0
@export var plays_per_round := 7

@export_group("Deadlines")
@export var rounds_per_deadline := 3
## Debt per deadline. The last entry is the final deadline (escape or endless).
@export var targets: Array[int] = [15, 40, 100, 250, 700, 2000, 6000, 20000, 80000, 350000]
## In endless mode each deadline multiplies the previous target by this.
@export var endless_growth := 4.0

@export_group("Bank")
## Interest paid on banked coins at the end of every round.
@export var interest_rate := 0.1
@export var tickets_per_round := 1
@export var tickets_per_deadline := 3
## Bonus tickets for each round skipped by paying a deadline early.
@export var early_pay_tickets_per_round := 2
## If you start a round broke, The House lends you this much...
@export var charity_coins := 3
## ...and adds this multiple of it to the current debt.
@export var charity_debt_mult := 2.0

@export_group("Betting")
@export var bet_ladder: Array[int] = [1, 2, 3, 5, 10, 15, 25, 50, 75, 100, 150, 250, 500, 750, 1000, 1500,
	2500, 5000, 7500, 10000, 25000, 50000, 100000, 250000, 500000, 1000000]
