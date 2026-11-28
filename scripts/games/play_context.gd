class_name PlayContext
extends RefCounted
## Unified scoring shared by every game: payout = floor(base x mult).
## Charms receive the context through EventBus events and adjust base/mult before the
## payout is computed. `tags` carries game-specific facts (symbols, hand rank, number).

var game: StringName
var bet := 0
var base := 0.0
var mult := 1.0
var payout := 0
var won := false
var voided := false
var lines: Array = []
var tags: Dictionary = {}


func _init(game_id: StringName = &"", bet_amount := 0) -> void:
	game = game_id
	bet = bet_amount


func add_base(v: float) -> void:
	base += v


func add_mult(v: float) -> void:
	mult += v


func x_mult(v: float) -> void:
	mult *= v


func compute() -> int:
	payout = 0 if voided else int(floor(maxf(base, 0.0) * maxf(mult, 0.0)))
	won = payout > 0
	return payout
