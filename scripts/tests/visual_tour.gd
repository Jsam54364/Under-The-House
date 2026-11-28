extends Node
## Dev tool: drives the real game by tapping things and saves screenshots to /tmp/tour.
## Run with a GL driver:
##   xvfb-run godot --rendering-driver opengl3 --resolution 1600x720 res://scenes/tests/visual_tour.tscn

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
	await _wait(1.8)
	await _shot("slots_idle")
	_tap_world(main.slots.buttons[&"BtnBetUp"].global_position)
	await _wait(0.2)
	_tap_world(main.slots.lever.global_position + Vector3(0, 0.25, 0))
	await _wait(1.0)
	await _shot("slots_spinning")
	await _until_idle()
	await _wait(0.4)
	_tap_world(main.slots.boards[&"look_symbols"].global_position)
	await _wait(1.0)
	await _shot("board_symbols")
	_tap_world(Vector2(10, 10), true)
	await _wait(0.8)
	_tap_world(main.slots.boards[&"look_patterns"].global_position)
	await _wait(1.0)
	await _shot("board_patterns")
	_tap_world(Vector2(10, 10), true)
	await _wait(0.8)
	main.slots.force_next = "jackpot"
	main.slots.do_action(&"pull")
	await _wait(4.0)
	await _shot("slots_jackpot_lines")
	await _until_idle()
	main.cam.set_focus(false)
	await _wait(1.6)
	await _shot("slots_after_jackpot")
	_tap_world(main.room.anchors["House"].origin + Vector3(0, 1.8, 0))
	await _wait(1.4)
	await _shot("house")
	_tap_world(main.house.keys[&"deposit_all"].global_position)
	await _wait(0.45)
	await _shot("house_deposit")
	await _until_idle()
	_tap_world(main.house.keys[&"pay"].global_position)
	await _wait(1.6)
	await _shot("house_summary")
	await _until_idle()
	await _wait(1.0)
	await _shot("house_next_round")
	for st in ["Blackjack", "Roulette", "Poker"]:
		main.cam.go_to_name(st)
		await _wait(1.3)
		await _shot(st.to_lower())
	# Room detail shots from a few vantage points.
	var spots := [
		[Vector3(0.3, 1.5, 0.3), Vector3(2.75, 1.7, 0.4), "neon_wall"],
		[Vector3(-0.6, 1.5, -0.6), Vector3(-1.6, 1.5, -2.75), "clock_shelf"],
		[Vector3(-0.2, 1.4, 0.2), Vector3(-2.2, 1.1, 2.2), "tv_corner"],
		[Vector3(0.4, 1.4, -0.3), Vector3(-2.75, 1.3, 1.6), "payphone"],
	]
	for sp in spots:
		main.cam.set_override(Transform3D(Basis(), sp[0]).looking_at(sp[1], Vector3.UP), true)
		await _wait(0.6)
		await _shot(sp[2])
	main.cam.set_override(null, true)
	main.debug_die()
	await _wait(2.6)
	await _shot("death_dark")
	await _wait(5.0)
	await _shot("death_results")
	print("TOUR DONE ", n)
	get_tree().quit()


func _tap_world(p: Variant, raw := false) -> void:
	var pos: Vector2
	if raw:
		pos = p
	else:
		var vp: SubViewport = main.view.viewport
		pos = main.cam.unproject_position(p) / Vector2(vp.size) * get_viewport().get_visible_rect().size
	main.tap_at(pos)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until_idle() -> void:
	var t := 0.0
	while GameState.busy and t < 15.0:
		await get_tree().process_frame
		t += get_process_delta_time()


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/tour/%02d_%s.png" % [n, label])
	n += 1
