extends Node
## Dev tool: drives the real game and saves screenshots to /tmp/tour/*.png.
## Run with a GL driver (e.g. xvfb-run godot --rendering-driver opengl3 res://scenes/tests/visual_tour.tscn).

var main: Node
var n := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/tour")
	SaveManager.clear_run()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.5)
	await _shot("title")
	main.start_new_run(12345)
	await _wait(1.6)
	await _shot("slots_idle")
	GameState.slot_bet = 2
	main.slots.do_action(&"pull")
	await _wait(0.22)
	await _shot("slots_lever")
	await _wait(0.8)
	await _shot("slots_spinning")
	await _wait(2.6)
	await _shot("slots_result")
	main.slots.force_next = "jackpot"
	await _until_idle()
	main.slots.do_action(&"pull")
	await _wait(4.6)
	await _shot("slots_jackpot_lines")
	await _until_idle()
	await _wait(0.6)
	await _shot("slots_after_jackpot")
	await _wait(1.5)
	await _shot("slots_coins")
	main._step_station(1)
	await _wait(1.4)
	await _shot("house")
	main.house.do_action(&"deposit_all")
	await _wait(0.45)
	await _shot("house_deposit")
	await _wait(1.5)
	await _shot("house_after")
	main._step_station(1)
	await _wait(1.2)
	await _shot("blackjack")
	main._step_station(1)
	await _wait(1.2)
	await _shot("roulette")
	main._step_station(1)
	await _wait(1.2)
	await _shot("poker")
	main._open_settings()
	await _wait(0.5)
	await _shot("settings")
	main._close_modal()
	await _wait(0.3)
	main._open_debug()
	await _wait(0.5)
	await _shot("debug")
	main._close_modal()
	main._step_station(1)
	await _wait(1.0)
	main.house.do_action(&"end_round")
	main.house.do_action(&"end_round")
	await _wait(0.6)
	await _shot("round_summary")
	main._close_modal()
	GameState.continue_after_round()
	main.debug_die()
	await _wait(2.6)
	await _shot("death_dark")
	await _wait(3.2)
	await _shot("death_lunge")
	await _wait(1.8)
	await _shot("death_results")
	print("TOUR DONE ", n)
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until_idle() -> void:
	var t := 0.0
	while GameState.busy and t < 12.0:
		await get_tree().process_frame
		t += get_process_delta_time()


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/tour/%02d_%s.png" % [n, label])
	n += 1
