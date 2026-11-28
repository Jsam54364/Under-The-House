class_name CharmData
extends Resource
## One charm: a little object you buy at the CURIOS cabinet with tickets and keep on the
## shelves beside the reels. Most charms are pure data (`params`); a few have a
## `trigger` with special timing handled in CharmSystem.
##
## params keys (all optional, they add up across charms):
##   luck: float                     shifts reel weights toward rarer symbols
##   chance: {symbol_id: x}          multiplies how often a symbol lands (0 = never)
##   value: {symbol_id: +int}        adds to a symbol's value
##   value_set: {symbol_id: int}     replaces a symbol's base value
##   pattern: {pattern_id: +float}   adds to a pattern's multiplier
##   spins: int                      extra spins in every spin package
##   interest: float                 added to the bank's interest rate
##   tickets_buy: int                extra tickets when you buy spins
##   shop_discount: int              charms cost this much less (minimum 1)
##   reroll_discount: int            rerolls cost this much less
##   deadline_tickets: int           extra tickets when a deadline is paid
##   no_void: bool                   cursed symbols never void the spin

enum Rarity { COMMON, UNCOMMON, RARE, LEGENDARY }

const RARITY_NAMES := ["COMMON", "UNCOMMON", "RARE", "LEGENDARY"]
const RARITY_COLORS := [Color(0.85, 0.82, 0.74), Color(0.45, 0.95, 0.45), Color(0.4, 0.8, 1.0), Color(1.0, 0.62, 0.15)]

@export var id: StringName
@export var display_name := ""
## What it does, in plain words (shown on the info card).
@export_multiline var description := ""
## A line of flavour under the description.
@export var flavor := ""
@export var rarity: Rarity = Rarity.COMMON
## Price in tickets.
@export var price := 2
## Index into assets/textures/charms.png (8 columns of 32x32 cells).
@export var atlas_index := 0
@export var params: Dictionary = {}
## Special timing: wishbone, loaded_die, snake_eyes, third_eye, sea_shell,
## brass_knuckles, last_call, tally_chalk.
@export var trigger: StringName = &""


func rarity_name() -> String:
	return RARITY_NAMES[rarity]


func rarity_color() -> Color:
	return RARITY_COLORS[rarity]


func sell_price() -> int:
	return maxi(1, price / 2)
