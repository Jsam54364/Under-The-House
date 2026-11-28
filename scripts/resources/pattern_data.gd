class_name PatternData
extends Resource
## A scoring shape on the slot grid. `shape` lists (column, row) offsets; the shape is
## slid across every position where it fits, so it keeps working if the grid grows.
## A match needs every cell to show the same (non-cursed) symbol.

@export var id: StringName
@export var display_name := ""
@export var shape: Array[Vector2i] = []
@export var multiplier := 1.0
## Matches every cell of the grid (jackpot).
@export var full_grid := false
## A matched exclusive pattern hides smaller matches of the same symbol that sit
## entirely inside it (a 5-in-a-row is not also paid as two 4s and three 3s).
@export var exclusive := true
