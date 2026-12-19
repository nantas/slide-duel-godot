extends GdUnitTestSuite

const SHELL := preload("res://scenes/preview_shell.tscn")


func test_hub_mounts_preset_and_frees_previous_scene() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	for entry: Dictionary in PreviewCatalog.all_cases():
		var card := shell.find_child(entry.id, true, false) as Button
		assert_bool(card.is_visible_in_tree()).is_true()
	shell.open_query("?case=physics_lab&preset=nunchaku&rig=1")
	assert_str(shell.active_case_id).is_equal("physics_lab")
	var lab := shell.active_case
	var preset: OptionButton = lab.get("_preset")
	var camera: OptionButton = lab.get("_camera_mode")
	assert_bool(preset.text.contains("双截棍")).is_true()
	assert_int(camera.selected).is_equal(1)
	shell.open_query("?case=unknown")
	assert_str(shell.active_case_id).is_empty()
	assert_bool(shell.get_node("Hub").visible).is_true()
	await get_tree().process_frame
	assert_bool(is_instance_valid(lab)).is_false()


func test_portrait_hud_and_camera_share_logical_pointer_coordinates() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.launch("duel_main")
	await get_tree().process_frame
	var game := shell.active_case as DuelGame
	assert_vector(get_window().content_scale_size).is_equal(Vector2i(360, 640))
	assert_vector(game.hud.size).is_equal(Vector2(360, 640))
	var center := Vector2(180, 320)
	var point := game.pixels.camera_point(center)
	assert_vector(point * game.pixels.pixel_scale).is_equal(center)
	var start := game.hud.find_child("Start", true, false) as Button
	var taps: Array[String] = []
	game.hud.action.connect(
		func(key: String) -> void:
			taps.append(key),
	)
	for down: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = start.get_global_rect().get_center()
		touch.pressed = down
		get_window().push_input(touch, true)
	assert_array(taps).is_equal(["start"])
	shell.launch("")
	assert_vector(get_window().content_scale_size).is_equal(Vector2i(1280, 720))
