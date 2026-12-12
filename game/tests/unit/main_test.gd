extends GdUnitTestSuite

const PHASE := DuelMatch.Phase


func test_main_scene_loads() -> void:
	var scene_path: String = ProjectSettings.get_setting("application/run/main_scene")
	var scene := load(scene_path) as PackedScene
	assert_object(scene).is_not_null()
	if scene == null:
		return

	var root := auto_free(scene.instantiate()) as Control
	assert_object(root).is_not_null()


func test_live_round_settles_once_and_scores_the_frozen_anchor_after_rebound() -> void:
	var game := _start_round()
	assert_int(Engine.physics_ticks_per_second).is_equal(60)
	assert_int(game.snapshot().phase).is_equal(DuelMatch.Phase.TABLETOP)
	assert_bool(game.snapshot().revealed.is_empty()).is_true()
	game.act("rubber_ball")
	game.act("yaw")
	game.act("confirm")
	for i: int in 420:
		if game.snapshot().phase == DuelMatch.Phase.PREPARE:
			break
		await get_tree().physics_frame
	assert_int(game.snapshot().phase).is_equal(DuelMatch.Phase.PREPARE)
	var race := game.arena.race
	var audio := _sounds(game)
	var stops := [-1, -1]
	var bounces: Array[int] = []
	race.wall_bounce.connect(bounces.append)
	race.lane_settled.connect(
		func(lane: int) -> void:
			assert_int(stops[lane]).is_equal(-1)
			stops[lane] = race.steps,
	)
	var yaw := Basis(Vector3.UP, PI / 6.0)
	assert_bool(race.telemetry(0).transform.basis.is_equal_approx(yaw)).is_true()
	game.act("side")
	game.act("depth")
	game.act("roll")
	var start: Transform3D = race.telemetry(0).transform
	game.act("release")
	game.act("release")
	game.act("yaw")
	var peak := 0.0
	var after_hit := 35.0
	var incoming := 0.0
	var outgoing := 0.0
	for i: int in 960:
		await get_tree().physics_frame
		var lane := race.telemetry(0)
		peak = maxf(peak, lane.s)
		if lane.hit_wall:
			after_hit = minf(after_hit, lane.s)
			outgoing = minf(outgoing, lane.velocity.z)
		else:
			incoming = lane.velocity.z
		if not game.records.is_empty():
			break
	assert_int(game.records.size()).is_equal(1)
	if game.records.is_empty():
		return
	var record := game.records[0]
	assert_array(stops).is_equal(record.stop_steps)
	assert_int(bounces.count(0)).is_equal(1)
	assert_int(audio.count("wallBounce")).is_equal(bounces.size())
	assert_int(audio.count("go")).is_equal(1)
	assert_int(audio.count("release")).is_equal(1)
	assert_bool("rubber_ball" in audio).is_true()
	assert_int(record.seed).is_equal(1)
	assert_int(record.attempt).is_equal(1)
	assert_bool(record.initial[0].transform.is_equal_approx(start)).is_true()
	assert_bool(record.initial[1].fixture.begins_with(record.initial[1].item + "_gp_")).is_true()
	var result: Dictionary = game.snapshot().round_result
	print(
		"碰板前 %.4f m/s，反弹 %.4f m/s，最远 %.4f u，回弹后最小 %.4f u，最终 %.4f u"
		% [incoming, outgoing, peak, after_hit, result.player.s]
	)
	assert_float(incoming).is_greater(0.0)
	assert_float(outgoing).is_less(0.0)
	assert_bool(result.player.hit_end_wall).is_true()
	assert_float(result.player.s).is_less(peak - 0.5)
	assert_float(result.player.s).is_equal(record.final[0].transform.origin.z / 0.25)
	assert_float(result.player.remaining).is_equal(35 - result.player.s)
	var frozen := race.telemetry(0)
	for i: int in 5:
		await get_tree().physics_frame
	assert_int(game.records.size()).is_equal(1)
	assert_int(game.snapshot().history.size()).is_equal(1)
	assert_bool(race.telemetry(0).transform == frozen.transform).is_true()
	game.act("next")
	assert_int(game.snapshot().phase).is_equal(DuelMatch.Phase.TABLETOP)
	assert_int(race.state).is_equal(DuelRace.State.EMPTY)
	assert_bool("rubber_ball" in game.snapshot().player_remaining).is_false()
	assert_int(race.find_children("*", "DuelBody", false, false).size()).is_equal(2)
	for body: DuelBody in race.find_children("*", "DuelBody", false, false):
		assert_int(body.get_child_count()).is_zero()
		assert_bool(body.hit_wall).is_false()


func test_same_frame_clicks_keep_valid_turns_but_do_not_cross_confirmation() -> void:
	var game := _main()
	var artwork := false
	var fallback := false
	for child: Node in game.hud.find_children("*", "Control", true, false):
		if child is TextureRect:
			assert_object(child.texture).is_not_null()
			artwork = child.texture != null
		elif child is Label and child.text == "重力对决":
			fallback = true
	assert_bool(artwork).is_equal(FileAccess.file_exists(DuelVisuals.TITLE))
	assert_bool(fallback).is_equal(not artwork)
	game.act("start")
	game.act("advance")
	game.act(game.snapshot().player_remaining[0])
	for i: int in 420:
		await get_tree().physics_frame
		if game.snapshot().ai_status == DuelPresentation.Status.READY:
			break
	assert_int(game.snapshot().ai_status).is_equal(DuelPresentation.Status.READY)
	game.hud.action.emit("yaw")
	game.hud.action.emit("yaw")
	await get_tree().process_frame
	var confirm := game.hud.find_child("Confirm", true, false) as Button
	confirm.pressed.emit()
	game.hud.action.emit("yaw")
	await get_tree().process_frame
	assert_int(game.snapshot().phase).is_equal(PHASE.REVEAL)
	game.act("advance")
	assert_int(game.snapshot().phase).is_equal(DuelMatch.Phase.PREPARE)
	var start: Transform3D = game.arena.race.telemetry(0).transform
	assert_bool(start.basis.is_equal_approx(Basis(Vector3.UP, PI / 3.0))).is_true()


func test_player_roll_and_depth_do_not_wedge_stapler_in_the_ramp() -> void:
	await _check_stapler(["roll", "depth"])


func test_player_sideways_spin_does_not_wedge_stapler_in_the_ramp() -> void:
	await _check_stapler(
		[
			"roll",
			"roll",
			"yaw",
			"yaw",
			"yaw",
			"yaw",
			"yaw",
			"roll",
			"yaw",
			"side",
			"side",
			"lift",
			"lift",
			"spin",
		]
	)


func test_menu_to_same_cell_decider_rematch_and_return_with_real_races() -> void:
	var game := _main(2)
	var audio := _sounds(game)
	assert_int(game.snapshot().phase).is_equal(PHASE.MENU)
	assert_bool(game.montage.visible).is_true()
	assert_bool(game.table.visible or game.race.visible).is_false()
	assert_bool(game.hud.winrate_table.is_empty()).is_true()
	assert_bool(game.pixels.views[0].find_world_3d() == game.arena.get_world_3d()).is_true()
	assert_bool(game.pixels.views[0].size == Vector2i(180, 320)).is_true()
	var mute := game.hud.find_child("Mute", true, false) as Button
	mute.pressed.emit()
	assert_bool(game.audio.is_muted() and game.hud.muted).is_true()
	var key := InputEventKey.new()
	key.keycode = KEY_M
	key.pressed = true
	game.get_viewport().push_input(key, true)
	assert_bool(game.audio.is_muted() or game.hud.muted).is_false()
	game.act("start")
	var opening := game.snapshot()
	assert_int(opening.phase).is_equal(PHASE.VS)
	assert_int(opening.initial_pool.size()).is_equal(6)
	assert_int(audio.count("goalLine")).is_equal(1)
	game.act("mute")
	assert_bool(game.audio.is_muted()).is_false()
	game.hud.advance_time(8.0)
	await get_tree().process_frame
	assert_int(audio.count("vsRoll")).is_equal(1)
	assert_int(audio.count("vsSlam")).is_equal(1)
	# 这个种子在双方各拿两分后由纸团同格决胜，完全由 Jolt 产生落点。
	for id: String in ["balloon", "microphone", "plunger", "rubber_ball", "paper_ball"]:
		await _play_round(game, id)
		if id != "paper_ball":
			assert_int(game.snapshot().phase).is_equal(PHASE.ROUND_RESULT)
			game.act("advance")
			assert_object(game.table.used_display(id)).is_not_null()
	assert_int(game.snapshot().phase).is_equal(PHASE.SAME_CELL)
	assert_int(game.snapshot().match_winner).is_equal(DuelMatch.Side.AI)
	assert_bool(game.pixels.split).is_true()
	assert_bool(game.pixels.views[1].size == Vector2i(180, 160)).is_true()
	for lane: int in 2:
		var camera := game.pixels.cameras[lane]
		assert_bool(camera.get_cull_mask_value(2)).is_equal(lane == 0)
		assert_bool(camera.get_cull_mask_value(3)).is_equal(lane == 1)
		assert_bool(camera.get_cull_mask_value(1)).is_true()
	assert_int(audio.count("sameCell")).is_equal(1)
	assert_int(audio.count("game_over") + audio.count("matchLose")).is_zero()
	assert_int(audio.count("roundWin") + audio.count("roundLose")).is_equal(4)
	game.hud.advance_time(3.2)
	await get_tree().process_frame
	assert_int(game.snapshot().phase).is_equal(PHASE.MATCH_RESULT)
	assert_bool(game.pixels.split).is_false()
	for frame: int in 180:
		if "game_over" in audio or "matchLose" in audio:
			break
		await get_tree().process_frame
	assert_int(audio.count("game_over") + audio.count("matchLose")).is_equal(1)
	assert_int(audio.count("upsetComeback")).is_zero()
	assert_object(game.hud.find_child("Upset", true, false)).is_null()
	game.act("rematch")
	var again := game.snapshot()
	assert_int(again.phase).is_equal(PHASE.VS)
	assert_int(again.match_id).is_equal(opening.match_id + 1)
	assert_str(again.nickname).is_not_equal(opening.nickname)
	assert_array(again.history).is_empty()
	assert_array(game.records).is_empty()
	game.act("advance")
	for attempt: int in 6:
		await _play_round(game, game.snapshot().player_remaining[0])
		if game.snapshot().phase == PHASE.SAME_CELL:
			game.act("advance")
		if game.snapshot().phase == PHASE.MATCH_RESULT:
			break
		game.act("advance")
	game.act("menu")
	assert_int(game.snapshot().phase).is_equal(PHASE.MENU)
	assert_bool(game.montage.visible).is_true()
	assert_int(game.race.state).is_equal(DuelRace.State.EMPTY)
	assert_array(game.records).is_empty()


func test_two_fingers_keep_table_orientation_and_release_both_lanes_on_countdown_zero() -> void:
	var game := _start_round()
	var audio := _sounds(game)
	var tutorial := game.hud.find_child("Next", true, false) as Button
	tutorial.pressed.emit()
	assert_int(audio.count("uiTap")).is_equal(1)
	assert_bool(game.trackball.is_visible_in_tree()).is_false()
	game.trackball.spin_started.emit("inner")
	assert_int(audio.count("trackballSpin")).is_zero()
	await get_tree().physics_frame
	var prop := game.table.body_for("rubber_ball")
	var end := Vector2(150, 560)
	_touch(game, 0, _screen(game, prop.global_position), true)
	_touch(game, 0, end, false)
	assert_str(game.table.pending).is_equal("rubber_ball")
	game.act("cancel")
	assert_str(game.table.pending).is_empty()
	assert_int(game.snapshot().phase).is_equal(PHASE.TABLETOP)
	await get_tree().physics_frame
	var start := _screen(game, prop.global_position)
	_touch(game, 0, start, true)
	assert_str(game.table.held).is_equal("rubber_ball")
	assert_bool(game.trackball.is_visible_in_tree()).is_true()
	_turn_ball(game)
	var confirmed := prop.global_basis.get_rotation_quaternion()
	assert_bool(confirmed.is_equal_approx(Quaternion.IDENTITY)).is_false()
	_drag(game, 0, start, end)
	assert_bool(game.hud.drop_zone.active).is_true()
	_touch(game, 0, end, false)
	assert_bool(game.hud.drop_zone.visible).is_false()
	assert_int(game.snapshot().phase).is_equal(PHASE.CONFIRM)
	assert_bool(game.duel.player_selection().orientation.is_equal_approx(confirmed)).is_true()
	game.act("confirm")
	assert_int(audio.count("itemGrab")).is_equal(2)
	assert_int(audio.count("itemSelect")).is_equal(2)
	assert_int(audio.count("confirmWaiting")).is_equal(1)
	for step: int in 420:
		await get_tree().physics_frame
		if game.snapshot().phase == PHASE.PREPARE:
			break
	assert_int(game.snapshot().phase).is_equal(PHASE.PREPARE)
	assert_int(audio.count("reveal")).is_equal(1)
	assert_bool(game.prep.orientation.is_equal_approx(confirmed)).is_true()
	assert_bool(game.race.telemetry(0).transform.basis.is_equal_approx(Basis(confirmed))).is_true()
	assert_bool(game.pixels.cameras[0].get_cull_mask_value(3)).is_false()
	for step: int in 480:
		if game.prep.remaining_steps <= 1:
			break
		await get_tree().physics_frame
	assert_int(game.prep.remaining_steps).is_equal(1)
	assert_int(audio.count("countdownTick")).is_equal(7)
	var origin := game.prep.origin
	start = _screen(game, origin)
	end = start + Vector2(18, 6)
	_touch(game, 0, start, true)
	_turn_ball(game)
	_drag(game, 0, start, end)
	_touch(game, 0, end, false)
	assert_bool(game.prep.origin.is_equal_approx(origin)).is_false()
	assert_int(audio.count("trackballSpin")).is_equal(2)
	assert_int(game.race.state).is_equal(DuelRace.State.READY)
	await get_tree().create_timer(0.0, true, true).timeout
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	assert_int(game.race.state).is_equal(DuelRace.State.RUNNING)
	assert_int(game.race.steps).is_zero()
	assert_int(audio.count("go")).is_equal(1)
	assert_bool(game.pixels.cameras[0].get_cull_mask_value(3)).is_true()
	assert_bool(game.prep.orientation.is_equal_approx(confirmed)).is_false()
	assert_float(game.race.telemetry(0).spin.length()).is_greater(0.0)
	for lane: int in 2:
		assert_vector(game.race.telemetry(lane).velocity).is_equal(Vector3.ZERO)


func test_mouse_drag_across_trackball_stays_with_the_picked_item() -> void:
	var game := _start_round()
	await get_tree().physics_frame
	var prop := game.table.body_for("rubber_ball")
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = _screen(game, prop.global_position)
	game.get_viewport().push_input(down, true)
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = game.trackball.get_global_rect().get_center()
	game.get_viewport().push_input(motion, true)
	assert_bool(game.hud.drop_zone.active).is_true()
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = motion.position
	game.get_viewport().push_input(up, true)
	assert_str(game.table.pending).is_equal("rubber_ball")
	assert_int(game.snapshot().phase).is_equal(PHASE.CONFIRM)


func test_exit_during_pickup_clears_the_pointer_even_after_camera_teardown() -> void:
	var game := _start_round()
	await get_tree().physics_frame
	var prop := game.table.body_for("rubber_ball")
	_touch(game, 0, _screen(game, prop.global_position), true)
	assert_str(game.duel.player_selection().held).is_equal("rubber_ball")
	game.get_parent().remove_child(game)
	assert_str(game.table.held).is_empty()
	assert_str(game.duel.player_selection().held).is_empty()


func _play_round(game: DuelGame, id: String) -> void:
	assert_int(game.snapshot().phase).is_equal(PHASE.TABLETOP)
	game.act(id)
	assert_int(game.snapshot().phase).is_equal(PHASE.CONFIRM)
	game.duel.advance_tabletop(8.0)
	assert_bool(game.snapshot().revealed.is_empty()).is_true()
	assert_bool(game.duel.placement().is_empty()).is_true()
	assert_bool(game.snapshot().has("ai_fixture_id")).is_false()
	assert_int(game.race.state).is_equal(DuelRace.State.EMPTY)
	game.act("confirm")
	assert_int(game.snapshot().phase).is_equal(PHASE.REVEAL)
	assert_object(game.hud.find_child("Rate", true, false)).is_null()
	game.act("advance")
	assert_int(game.snapshot().phase).is_equal(PHASE.PREPARE)
	game.act("release")
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	for step: int in 1200:
		await get_tree().physics_frame
		if game.race.state == DuelRace.State.FINISHED:
			break
	assert_int(game.race.state).is_equal(DuelRace.State.FINISHED)
	assert_object(game.hud.find_child("Upset", true, false)).is_null()


func _sounds(game: DuelGame) -> Array[String]:
	var sounds: Array[String] = []
	game.audio.sound_played.connect(sounds.append.unbind(1))
	return sounds


func _screen(game: DuelGame, point: Vector3) -> Vector2:
	return game.pixels.cameras[0].unproject_position(point) * game.pixels.pixel_scale


func _touch(game: DuelGame, index: int, point: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = down
	game.get_viewport().push_input(event, true)


func _drag(game: DuelGame, index: int, start: Vector2, end: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = end
	event.relative = end - start
	game.get_viewport().push_input(event, true)


func _turn_ball(game: DuelGame) -> void:
	var start := game.trackball.get_global_rect().get_center()
	var end := start + Vector2(20, 10)
	_touch(game, 1, start, true)
	_drag(game, 1, start, end)
	_touch(game, 1, end, false)


func _start_round() -> DuelGame:
	var game := _main()
	game.act("start")
	game.act("advance")
	return game


func _main(match_seed := 1) -> DuelGame:
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	# 为本场创建独立的双轨世界，避免其他套件残留的物理体注册序号影响 Jolt 求解顺序。
	var world := auto_free(SubViewport.new()) as SubViewport
	world.own_world_3d = true
	world.size = DuelGame.DESIGN_SIZE
	add_child(world)
	var game := auto_free(scene.instantiate()) as DuelGame
	game.match_seed = match_seed
	world.add_child(game)
	return game


func _check_stapler(actions: Array[String]) -> void:
	var game := _start_round()
	game.act("stapler")
	game.act("confirm")
	for i: int in 420:
		await get_tree().physics_frame
		if game.snapshot().phase == DuelMatch.Phase.PREPARE:
			break
	assert_int(game.snapshot().phase).is_equal(DuelMatch.Phase.PREPARE)
	for key: String in actions:
		game.act(key)
		await get_tree().physics_frame
	var race := game.arena.race
	var body := race.find_children("*", "DuelBody", false, false)[0] as DuelBody
	var base := body.get_child(0) as CollisionShape3D
	var space := body.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = base.shape
	query.transform = base.global_transform
	query.exclude = [body.get_rid()]
	assert_bool(space.intersect_shape(query, 1).is_empty()).is_true()
	game.act("release")
	var streak := 0
	var longest := 0
	var touched := false
	for i: int in 960:
		await get_tree().physics_frame
		query.transform = base.global_transform
		var points := space.collide_shape(query, 128)
		var depth := 0.0
		for j: int in range(0, points.size(), 2):
			depth = maxf(depth, points[j].distance_to(points[j + 1]))
		touched = touched or body.contacts > 0
		streak = streak + 1 if depth > 0.02 else 0
		longest = maxi(longest, streak)
		if body.freeze and race.steps >= 27:
			assert_bool(touched).is_true()
			assert_int(longest).is_less(27)
			assert_float(depth).is_less(0.02)
			return
	fail("订书机未在 16 秒内停稳")
