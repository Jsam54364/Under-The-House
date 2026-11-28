class_name SymbolData
extends Resource
## One slot symbol. Add a new .tres in data/symbols and list it in the slot config to
## add a symbol: no code needed. `atlas_index` picks the 20x20 sprite in symbols.png.

@export var id: StringName
@export var display_name := ""
## Coins paid per line, multiplied by the pattern multiplier and the bet.
@export var value := 1
## Relative chance to land in any cell.
@export var weight := 10.0
@export var atlas_index := 0
## Highlight colour for winning lines on the CRT.
@export var color := Color.WHITE
## Cursed symbols never pay; landing `void_count` of them voids the spin.
@export var cursed := false
@export_multiline var description := ""
