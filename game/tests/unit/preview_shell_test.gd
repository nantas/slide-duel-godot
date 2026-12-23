extends GdUnitTestSuite

const SHELL := preload("res://scenes/preview_shell.tscn")


func after_test() -> void:
	DuelPhysicsCatalog.clear_draft()


func test_hub_mounts_preset_and_frees_previous_scene() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	assert_str(shell.active_case_id).is_equal("duel_main")
	assert_bool(shell.get_node("Navigation/Bar").visible).is_false()
	var key := InputEventKey.new()
	key.keycode = KEY_F1
	key.pressed = true
	get_window().push_input(key, true)
	assert_bool(shell.get_node("Navigation/Bar").visible).is_true()
	shell.open_query("?case=hub")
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


func test_opening_controls_seek_only_in_developer_preview() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=duel_main&opening=debug")
	var game := shell.active_case as DuelGame
	var before := game.snapshot()
	assert_int(before.phase).is_equal(DuelMatch.Phase.VS)
	for code: Key in [KEY_SPACE, KEY_4, KEY_RIGHT, KEY_L, KEY_MINUS, KEY_H, KEY_D, KEY_F, KEY_V]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = true
		get_window().push_input(key, true)
	await get_tree().process_frame
	assert_float(game.hud.opening_time()).is_equal_approx(9.1 + 1.0 / 30, 0.0001)
	assert_float(game.arena.film.height).is_greater(0.0)
	assert_float(game.arena.film.distance).is_greater(1.0)
	assert_float(game.arena.film.fov_offset).is_greater(0.0)
	assert_float(game.arena.film.follow).is_greater(0.0)
	assert_bool(game.snapshot() == before).is_true()
	shell.open_query("?case=duel_main&motion=reduced")
	var regular := shell.active_case as DuelGame
	assert_bool(regular.hud.reduced_motion).is_true()
	assert_int(regular.snapshot().phase).is_equal(DuelMatch.Phase.MENU)
	assert_object(regular.arena.film).is_null()
	regular.act("start")
	var initial := regular.hud.opening_time()
	for code: Key in [KEY_4, KEY_RIGHT, KEY_H, KEY_D, KEY_F, KEY_V]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = true
		get_window().push_input(key, true)
	assert_float(regular.hud.opening_time()).is_equal(initial)
	assert_float(regular.arena.film.height).is_equal(0.0)
	assert_float(regular.arena.film.distance).is_equal(1.0)
	assert_float(regular.arena.film.fov_offset).is_equal(0.0)
	assert_float(regular.arena.film.follow).is_equal(0.0)


func test_default_duel_keeps_a_ground_reference_at_the_opening_apex() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	var game := shell.active_case as DuelGame
	game.act("start")
	var arena := game.arena
	var lights := arena.find_children("*", "DirectionalLight3D", true, false)
	assert_int(lights.size()).is_equal(1)
	var sun := lights[0] as DirectionalLight3D
	assert_bool(sun.shadow_enabled and sun.visible).is_true()
	var peak := DuelOpeningFilm.FALL + (78.0 - DuelOpeningFilm.RELEASE) / 30.0
	arena.seek_opening(peak, false, 360.0 / 640.0)
	var ball := arena.film.pose(78.0, 0).origin
	var reference: MeshInstance3D
	for child: Node in arena.get_children():
		if child is MeshInstance3D and child.has_meta("colliders") and child.position.x < 0.0:
			reference = child
	assert_object(reference).is_not_null()
	assert_bool(reference.visible).is_true()
	assert_float(reference.position.z).is_equal_approx(ball.z, DuelContactShadow.TRACK_OFFSET)
	assert_float(reference.get_meta("native_strength")).is_equal(0.0)
	var landing := DuelOpeningFilm.FALL + (89.0 - DuelOpeningFilm.RELEASE) / 30.0
	arena.seek_opening(landing, false, 360.0 / 640.0)
	assert_bool(reference.visible).is_true()
	assert_float(reference.get_meta("native_strength")).is_equal(1.0)


func test_tall_window_uses_full_height_and_restores_preview_profile() -> void:
	var window := get_window()
	var previous := window.size
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.launch("duel_main")
	window.size = Vector2i(390, 844)
	await get_tree().process_frame
	var game := shell.active_case as DuelGame
	assert_vector(window.content_scale_size).is_equal(Vector2i(390, 844))
	assert_vector(game.hud.size).is_equal(Vector2(390, 844))
	assert_vector(game.pixels.size).is_equal(game.hud.size)
	window.size = Vector2i(780, 1688)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(game.pixels.pixel_scale).is_equal(1)
	var center := game.hud.size * 0.5
	assert_vector(game.pixels.camera_point(center)).is_equal(center)
	shell.launch("smoke")
	await get_tree().process_frame
	assert_vector(window.content_scale_size).is_equal(Vector2i(1280, 720))
	window.size = previous
	shell.launch("")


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


func test_draft_hint_is_visible_and_clear_action_removes_catalog_draft() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	DuelPhysicsCatalog.set_draft(DuelPhysicsCatalog.saved_snapshot())
	shell.show_tuning_draft(true)
	assert_bool(shell.is_draft_hint_visible()).is_true()
	assert_bool(DuelPhysicsCatalog.has_active_draft()).is_true()
	shell.clear_tuning_draft()
	assert_bool(DuelPhysicsCatalog.has_active_draft()).is_false()
	assert_bool(shell.is_draft_hint_visible()).is_false()
