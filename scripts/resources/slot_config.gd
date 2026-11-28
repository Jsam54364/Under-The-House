class_name SlotConfig
extends Resource
## The slot machine's reels, symbols and patterns. Machine upgrades (extra reel or row)
## change columns/rows; patterns slide to fit.

@export var columns := 5
@export var rows := 3
@export var symbols: Array[SymbolData] = []
@export var patterns: Array[PatternData] = []
## How many cursed symbols on the grid void the spin.
@export var void_count := 3
