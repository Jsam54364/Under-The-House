class_name GameMachine
extends Node3D
## Common interface for every game cabinet. Each game is self-contained: it loads its
## own model, runs a play, scores it through a PlayContext and emits EventBus events.
## The HUD asks the active machine for its action buttons, so a new game only needs a
## new GameMachine subclass and a station anchor.

signal actions_changed
## Ask the camera to lean in (true) or relax back to the station view (false).
signal focus_requested(on: bool)
signal play_finished(ctx: PlayContext)
## Ask the camera to look closely at something (a paytable board, a screen).
signal look_requested(target: Node3D)

var station := ""
var display_name := ""
var busy := false


func can_play() -> bool:
	return not busy and GameState.run_active and GameState.phase == GameState.Phase.PLAYING \
		and GameState.plays_left > 0


## Buttons for the HUD: [{id, label, enabled, style}] (style: "main", "small", "danger").
func get_actions() -> Array:
	return []


func do_action(_id: StringName) -> void:
	pass


## One-line hint shown in the HUD for this station.
func status_text() -> String:
	return ""


## Called when the camera arrives at / leaves this station.
func on_station_enter() -> void:
	pass


func on_station_exit() -> void:
	pass


## Room power (0 during the lights-out death scene). Machine lights scale with it.
func power() -> float:
	var r := get_parent() as Room
	return r.power if r else 1.0


func _set_busy(b: bool) -> void:
	busy = b
	GameState.set_busy(b)
	actions_changed.emit()
