extends GdUnitTestSuite

const PHASE := DuelMatch.Phase


func test_mixed_round_keeps_whole_pose_until_release_and_clears_both_lanes() -> void:
	var game := _main(10)
	game.match_samples = {
		"hotdog": { "tier": DuelPool.Tier.MEDIUM, "poses": ["hotdog_inverted"] }
	}
	game.act("start")
	game.act("advance")
	await get_tree().physics_frame
	var prop := game.table.body_for("hotdog")
	assert_float(prop.mass).is_equal_approx(DuelItems.get_item("hotdog").mass, 0.000001)
	assert_int(DuelItemModel.meshes(prop).size()).is_equal(2)
	assert_int(prop.find_children("*", "CollisionShape3D", false, false).size()).is_equal(1)
	var sounds := _sounds(game)
	var start := _screen(game, prop.global_position)
	_touch(game, 0, start, true)
	assert_str(game.table.held).is_equal("hotdog")
	game.table.apply_rotation(Quaternion(Vector3.UP, 0.4), Vector3.ZERO, "center")
	var orientation := prop.global_basis.get_rotation_quaternion()
	var end := Vector2(160, 570)
	_drag(game, 0, start, end)
	_touch(game, 0, end, false)
	assert_str(game.table.pending).is_equal("hotdog")
	assert_bool(game.duel.player_selection().orientation.is_equal_approx(orientation)).is_true()
	assert_array(sounds).is_equal(["itemGrab", "itemSelect"])
	game.duel.advance_tabletop(8.0)
	game.act("confirm")
	assert_str(game.duel.placement().ai_fixture_id).is_equal("hotdog_inverted")
	game.act("advance")
	assert_bool(game.prep.orientation.is_equal_approx(orientation)).is_true()
	game.prep.apply_rotation(Quaternion(Vector3.RIGHT, 0.3), Vector3.ZERO, "center")
	game.prep.step()
	var preview := Transform3D(Basis(game.prep.orientation), game.prep.origin)
	for body: DuelBody in game.race.lane_bodies(0):
		assert_bool(body.freeze).is_true()
		var expected := preview * body.assembly.part.local_transform
		assert_bool(body.transform.is_equal_approx(expected)).is_true()
	game.act("release")
	assert_bool(game.race.launch_record().initial[0].transform.is_equal_approx(preview)).is_true()
	for tick: int in 1200:
		await get_tree().physics_frame
		if game.race.state == DuelRace.State.FINISHED:
			break
	assert_int(game.race.state).is_equal(DuelRace.State.FINISHED)
	assert_int(game.records.size()).is_equal(1)
	var result: Dictionary = game.snapshot().round_result
	assert_dict(result).is_equal(DuelReplay.result(game.records[0]))
	for lane: int in 2:
		assert_bool(game.pixels.cameras[lane].global_transform.is_finite()).is_true()
		assert_int(game.race.telemetry(lane).valid_part_count).is_equal(2)
	assert_array(_active_motions(game.audio)).is_empty()
	game.act("advance")
	assert_int(game.race.state).is_equal(DuelRace.State.EMPTY)
	for lane: int in 2:
		assert_int(game.race.lane_bodies(lane).size()).is_equal(1)
	if not result.exact_tie:
		assert_object(game.table.used_display("hotdog")).is_not_null()
	assert_bool(game.arena.replay(game.records[0])).is_true()
	assert_bool(game.table.visible).is_false()
	assert_int(game.race.lane_bodies(0).size()).is_equal(2)
	game.race.clear()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(game.race.state).is_equal(DuelRace.State.EMPTY)


func test_main_scene_loads() -> void:
	var scene_path: String = ProjectSettings.get_setting("application/run/main_scene")
	var scene := load(scene_path) as PackedScene
	assert_object(scene).is_not_null()
	if scene == null:
		return

	var root := auto_free(scene.instantiate()) as Control
	assert_object(root).is_not_null()


func test_live_round_settles_once_and_scores_the_frozen_anchor() -> void:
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
	var wall_steps := [0, 0]
	race.wall_bounce.connect(
		func(lane: int) -> void:
			bounces.append(lane)
			wall_steps[lane] = race.steps,
	)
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
	assert_bool(game.arena._doors.is_visible_in_tree()).is_true()
	game.act("release")
	game.act("release")
	game.act("yaw")
	for i: int in 960:
		await get_tree().physics_frame
		if not game.records.is_empty():
			break
	assert_int(game.records.size()).is_equal(1)
	if game.records.is_empty():
		return
	assert_bool(game.arena._doors.is_visible_in_tree()).is_false()
	var record := game.records[0]
	assert_array(stops).is_equal(record.stop_steps)
	assert_array(record.wall_hit_steps).is_equal(wall_steps)
	assert_int(record.match_id).is_equal(1)
	assert_int(record.round_number).is_equal(1)
	assert_str(record.engine_version).is_equal(Engine.get_version_info().string)
	assert_int(record.physics_hz).is_equal(60)
	assert_str(record.pose_source).is_equal("tabletop")
	assert_bool(Basis(record.confirmed_orientation).is_equal_approx(yaw)).is_true()
	for lane: int in 2:
		var final: Dictionary = record.final[lane]
		assert_int(bounces.count(lane)).is_equal(1 if final.hit_wall else 0)
		assert_bool(record.wrapped_up[lane]).is_equal(stops[lane] >= 480)
		assert_vector(final.anchor_world).is_equal(final.transform.origin)
		assert_float(final.s).is_equal(DuelTrack.score(final.anchor_world))
	assert_int(audio.count("wallBounce")).is_equal(bounces.size())
	assert_int(audio.count("go")).is_equal(1)
	assert_int(audio.count("release")).is_equal(1)
	assert_bool("rubber_ball" in audio).is_true()
	assert_int(record.seed).is_equal(1)
	assert_int(record.attempt).is_equal(1)
	assert_bool(record.initial[0].transform.is_equal_approx(start)).is_true()
	assert_bool(record.initial[1].fixture.begins_with(record.initial[1].item + "_gp_")).is_true()
	var result: Dictionary = game.snapshot().round_result
	assert_bool(result.player.hit_end_wall).is_equal(record.final[0].hit_wall)
	assert_float(result.player.s).is_equal(record.final[0].transform.origin.z / 0.25)
	assert_float(result.player.remaining).is_equal(35 - result.player.s)
	assert_str(result.player.leading_part_id).is_equal(record.final[0].leading_part_id)
	assert_vector(result.player.anchor_world).is_equal(record.final[0].anchor_world)
	assert_str(result.ai.leading_part_id).is_equal(record.final[1].leading_part_id)
	assert_vector(result.ai.anchor_world).is_equal(record.final[1].anchor_world)
	var frozen := race.telemetry(0)
	for i: int in 5:
		await get_tree().physics_frame
	assert_int(game.records.size()).is_equal(1)
	assert_int(game.snapshot().history.size()).is_equal(0 if result.exact_tie else 1)
	assert_bool(race.telemetry(0).transform == frozen.transform).is_true()
	game.act("next")
	assert_int(game.snapshot().phase).is_equal(DuelMatch.Phase.TABLETOP)
	assert_int(race.state).is_equal(DuelRace.State.EMPTY)
	assert_bool("rubber_ball" in game.snapshot().player_remaining).is_equal(result.exact_tie)
	assert_int(race.find_children("*", "DuelBody", false, false).size()).is_equal(2)
	for body: DuelBody in race.find_children("*", "DuelBody", false, false):
		assert_int(body.get_child_count()).is_zero()
		assert_bool(body.hit_wall).is_false()
	# 从正式投放还原旧版字段集，确认回放仍按两侧初态装配。
	var legacy := record.duplicate(true)
	for key: String in [
		"match_id",
		"round_number",
		"engine_version",
		"physics_hz",
		"wall_hit_steps",
		"wrapped_up",
		"confirmed_orientation",
		"pose_source",
	]:
		legacy.erase(key)
	for lane: Dictionary in legacy.final:
		lane.erase("anchor_world")
	assert_bool(race.replay(legacy)).is_true()
	assert_int(race.state).is_equal(DuelRace.State.QUEUED)
	for lane: int in 2:
		var restored: Transform3D = race.telemetry(lane).transform
		assert_bool(restored.is_equal_approx(record.initial[lane].transform)).is_true()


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


func test_menu_rematch_and_return_keep_all_attempts_with_real_races() -> void:
	var game := _main(2)
	var audio := _sounds(game)
	assert_int(game.snapshot().phase).is_equal(PHASE.MENU)
	assert_bool(game.montage.visible).is_true()
	assert_bool(game.table.visible or game.race.visible).is_false()
	assert_int(game.hud.winrate_table.size()).is_equal(15 * 15)
	assert_bool(game.pixels.views[0].find_world_3d() == game.arena.get_world_3d()).is_true()
	assert_bool(game.pixels.views[0].size == Vector2i(360, 640)).is_true()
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
	var film := game.arena.film
	assert_int(game.race.state).is_equal(DuelRace.State.EMPTY)
	assert_int(film.result.winner).is_equal(DuelTrack.Side.PLAYER)
	assert_float(film.result.player.s).is_equal_approx(23.79770, 0.00001)
	assert_float(film.result.ai.s).is_equal_approx(19.47110, 0.00001)
	assert_float(film.pose(110, 0).origin.z).is_less(film.pose(110, 1).origin.z)
	assert_float(film.pose(134, 0).origin.z).is_greater(film.pose(134, 1).origin.z)
	assert_float(DuelOpeningFilm.step_at(156)).is_less(459.0)
	assert_float(DuelOpeningFilm.step_at(157)).is_equal(459.0)
	for elapsed: float in [4.0, 3.4, 1.5, 0.5, 1.8, 2.8, 2.0]:
		game.hud.advance_time(elapsed)
		game.level.update_camera(opening, elapsed, false)
		assert_bool(game.snapshot() == opening).is_true()
		assert_bool(game.session_records.is_empty()).is_true()
		assert_bool(game.table.visible).is_false()
		assert_bool(game.arena.warmup.visible).is_equal(game.hud.opening_time() < 8.3)
	game.hud.advance_time(1.0)
	await get_tree().process_frame
	assert_object(game.arena.film).is_null()
	assert_bool(game.table.visible).is_true()
	assert_str(game.table.selected).is_empty()
	for id: String in opening.initial_pool:
		assert_object(game.table.body_for(id)).is_not_null()
	assert_int(audio.count("vsRoll")).is_equal(1)
	assert_int(audio.count("vsSlam")).is_equal(1)
	var expected: Array[Dictionary] = []
	for match_id: int in [1, 2]:
		for attempt: int in 12:
			var view := game.snapshot()
			await _play_round(game, view.player_remaining[0])
			assert_int(game.records.size()).is_equal(attempt + 1)
			var record := game.records[-1]
			assert_int(record.match_id).is_equal(match_id)
			assert_int(record.round_number).is_equal(view.round_number)
			assert_int(record.attempt).is_equal(view.attempt)
			expected.append(record.duplicate(true))
			if game.snapshot().phase == PHASE.SAME_CELL:
				assert_bool(game.pixels.split).is_true()
				assert_vector(game.pixels.views[1].size).is_equal(Vector2i(360, 320))
				game.hud.advance_time(3.2)
				game.hud.advance_time(3.2)
				await get_tree().process_frame
			if game.snapshot().phase == PHASE.MATCH_RESULT:
				break
			if game.snapshot().phase == PHASE.ROUND_RESULT:
				game.act("advance")
			if not game.snapshot().history.is_empty():
				var used: String = game.snapshot().history[-1].player.item
				assert_object(game.table.used_display(used)).is_not_null()
		assert_int(game.snapshot().phase).is_equal(PHASE.MATCH_RESULT)
		var end := game.snapshot()
		assert_int(maxi(end.player_score, end.ai_score)).is_equal(3)
		assert_bool(game.pixels.split).is_false()
		var upsets := 0
		for result: Dictionary in end.history:
			if _is_upset(game, result):
				upsets += 1
		assert_int(game.hud.find_children("Upset", "Label", true, false).size()).is_equal(upsets)
		var same_count := 0
		var rounds := 0
		for result: Dictionary in end.history:
			if result.same_cell:
				same_count += 1
			elif result.round_number < end.history.size():
				rounds += 1
		assert_int(audio.count("sameCell")).is_equal(same_count)
		assert_int(audio.count("roundWin") + audio.count("roundLose")).is_equal(rounds)
		var won: bool = end.match_winner == DuelMatch.Side.PLAYER
		var track := "victory_lap" if won else "game_over"
		var fallback := "matchWin" if won else "matchLose"
		for frame: int in 180:
			if track in audio or fallback in audio:
				break
			await get_tree().process_frame
		assert_int(audio.count(track) + audio.count(fallback)).is_equal(1)
		assert_int(audio.count("upsetComeback")).is_equal(upsets)
		audio.clear()
		game.act("rematch" if match_id == 1 else "menu")
		assert_array(game.records).is_empty()
		assert_array(game.session_records).is_equal(expected)
		assert_array(game.snapshot().history).is_empty()
		if match_id == 1:
			var again := game.snapshot()
			assert_int(again.phase).is_equal(PHASE.VS)
			assert_int(again.match_id).is_equal(opening.match_id + 1)
			assert_str(again.nickname).is_not_equal(opening.nickname)
			assert_array(again.initial_pool).is_not_equal(opening.initial_pool)
			game.act("advance")
	assert_int(game.snapshot().phase).is_equal(PHASE.MENU)
	assert_bool(game.montage.visible).is_true()
	assert_int(game.race.state).is_equal(DuelRace.State.EMPTY)


func test_table_pick_prefers_the_visible_paper_ball_over_the_balloon_margin() -> void:
	var game := _main(17)
	game.act("start")
	game.act("advance")
	for size: Vector2i in [Vector2i(360, 640), Vector2i(390, 844)]:
		game.get_viewport().size = size
		await get_tree().process_frame
		await get_tree().physics_frame
		var camera := game.pixels.cameras[0]
		for id: String in ["paper_ball", "balloon"]:
			var body := game.table.body_for(id)
			var center := camera.unproject_position(body.global_position)
			assert_str(game.table.hovered_item(camera, center)).is_equal(id)


func test_ramp_hint_respects_reduced_motion_and_clears_the_trial_path() -> void:
	var game := _start_round()
	var hint := game.level.ramp_hint
	await get_tree().process_frame
	assert_bool(hint.is_visible_in_tree()).is_true()
	assert_int(hint.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	assert_bool(hint.is_processing()).is_true()
	game.hud.reduced_motion = true
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(hint.is_visible_in_tree()).is_true()
	assert_bool(hint.is_processing()).is_false()
	var body := game.table.body_for("rubber_ball")
	var start := _screen(game, body.global_position)
	var end := _screen(
		game,
		game.table.to_global(Vector3(0, DuelTabletopController.surface_y(-0.3), -0.3)),
	)
	_touch(game, 0, start, true)
	_drag(game, 0, start, end)
	for i: int in 45:
		await get_tree().physics_frame
	assert_bool(hint.is_visible_in_tree()).is_false()
	_touch(game, 0, end, false)
	await get_tree().process_frame
	assert_bool(game.table.ramp_occupied()).is_true()
	assert_bool(hint.is_visible_in_tree()).is_false()


func test_pose_presets_and_prepare_flick_cover_all_templates_and_rubber_ball_hiding() -> void:
	# 种子 348 的 6 件阵容为纸团、订书机、马克杯、气球、麦克风、橡胶球，覆盖三模板与隐藏例外。
	var game := _main(348)
	game.act("start")
	game.act("advance")
	var audio := _sounds(game)
	var tutorial := game.hud.find_child("Next", true, false) as Button
	tutorial.pressed.emit()
	assert_int(audio.count("uiTap")).is_equal(1)
	assert_bool(game.pose_picker.is_available()).is_false()
	assert_bool(game.hud.drop_zone.is_visible_in_tree()).is_true()
	await get_tree().physics_frame

	# 1. 实心橡胶球选中后必须隐藏朝向按钮，并验证拖到确认区后取消退回原槽。
	var ball_prop := game.table.body_for("rubber_ball")
	var ball_px := _screen(game, ball_prop.global_position)
	var confirm_end := Vector2(150, 560)
	_touch(game, 0, ball_px, true)
	_touch(game, 0, ball_px, false)
	assert_str(game.table.selected).is_equal("rubber_ball")
	assert_bool(game.pose_picker.is_available()).is_false()
	assert_bool(game.pose_picker.toggle_button().is_visible_in_tree()).is_false()
	_touch(game, 0, ball_px, true)
	_touch(game, 0, confirm_end, false)
	assert_str(game.table.pending).is_equal("rubber_ball")
	game.act("cancel")
	assert_str(game.table.pending).is_empty()
	assert_int(game.snapshot().phase).is_equal(PHASE.TABLETOP)
	await get_tree().physics_frame

	# 2. 气球（B 翻面模板）、麦克风（A 侧躺模板）、订书机（C 斜角模板）均显示 5 方向预设与两字文案。
	var expected_left := { "balloon": "左倒", "microphone": "朝左", "stapler": "左斜" }
	for id: String in ["balloon", "microphone", "stapler"]:
		var item_prop := game.table.body_for(id)
		var px := _screen(game, item_prop.global_position)
		_touch(game, 0, px, true)
		_touch(game, 0, px, false)
		assert_str(game.table.selected).is_equal(id)
		assert_bool(game.pose_picker.is_available()).is_true()
		assert_bool(game.pose_picker.toggle_button().is_visible_in_tree()).is_true()
		assert_str(game.pose_picker.preset_button("left").accessibility_name).is_equal(
			expected_left[id]
		)
		game.pose_picker.toggle_button().pressed.emit()
		assert_bool(game.pose_picker.is_expanded()).is_true()
		game.pose_picker.preset_button("left").pressed.emit()
		assert_bool(game.pose_picker.is_expanded()).is_true()
		if id == "balloon":
			_touch(game, 0, Vector2(180, 275), true)
			_touch(game, 0, Vector2(180, 275), false)
			assert_bool(game.pose_picker.is_expanded()).is_false()
			assert_str(game.table.selected).is_equal(id)
			assert_str(game.pose_picker.active_preset_id()).is_equal("left")
		var expected_q := DuelPosePresets.orientation(id, "left", DuelPosePresets.View.TABLETOP)
		assert_bool(item_prop.global_basis.is_equal_approx(Basis(expected_q))).is_true()

	# 3. 选定气球左倒 90° 后拖至底部确认区 -> 亮牌 -> 准备阶段继承世界姿态，并匹配镜像勾选。
	var balloon := game.table.body_for("balloon")
	var balloon_px := _screen(game, balloon.global_position)
	_touch(game, 0, balloon_px, true)
	assert_bool(game.pose_picker.is_expanded()).is_false()
	assert_str(game.table.held).is_equal("balloon")
	var confirmed := DuelPosePresets.orientation("balloon", "left", DuelPosePresets.View.TABLETOP)
	assert_bool(balloon.global_basis.is_equal_approx(Basis(confirmed))).is_true()
	_drag(game, 0, balloon_px, confirm_end)
	assert_bool(game.hud.drop_zone.active).is_true()
	_touch(game, 0, confirm_end, false)
	assert_bool(game.hud.drop_zone.is_visible_in_tree()).is_false()
	assert_int(game.snapshot().phase).is_equal(PHASE.CONFIRM)
	assert_bool(game.duel.player_selection().orientation.is_equal_approx(confirmed)).is_true()
	assert_bool(game.pose_picker.is_expanded()).is_false()
	game.act("confirm")
	assert_int(audio.count("itemGrab")).is_equal(6)
	assert_int(audio.count("itemSelect")).is_equal(2)
	assert_int(audio.count("trackballSpin")).is_equal(3)
	assert_int(audio.count("confirmWaiting")).is_equal(1)
	for step: int in 420:
		await get_tree().physics_frame
		if game.snapshot().phase == PHASE.PREPARE:
			break
	assert_int(game.snapshot().phase).is_equal(PHASE.PREPARE)
	assert_int(audio.count("reveal")).is_equal(1)
	assert_bool(game.prep.orientation.is_equal_approx(confirmed)).is_true()
	assert_bool(game.race.telemetry(0).transform.basis.is_equal_approx(Basis(confirmed))).is_true()
	assert_bool(game.pose_picker.is_available()).is_true()
	assert_str(game.pose_picker.active_preset_id()).is_equal("right")
	assert_bool(game.pixels.cameras[0].get_cull_mask_value(3)).is_false()

	# 4. 准备阶段切换预设为前倾：姿态立即生效、无自旋；末 9 步主动甩转只给角速度、不改姿态。
	game.pose_picker.toggle_button().pressed.emit()
	game.pose_picker.preset_button("front").pressed.emit()
	assert_int(audio.count("trackballSpin")).is_equal(4)
	var prep_front := DuelPosePresets.orientation("balloon", "front", DuelPosePresets.View.PREPARE)
	assert_bool(game.prep.orientation.is_equal_approx(prep_front)).is_true()
	assert_bool(game.race.telemetry(0).transform.basis.is_equal_approx(Basis(prep_front))).is_true()
	assert_str(game.pose_picker.active_preset_id()).is_equal("front")
	assert_bool(game.pose_picker.is_expanded()).is_true()
	for step: int in 480:
		if game.prep.remaining_steps <= 4:
			break
		await get_tree().physics_frame
	assert_int(game.prep.remaining_steps).is_equal(4)
	assert_int(audio.count("countdownTick")).is_equal(7)
	var origin := game.prep.origin
	var flick_start := _screen(game, origin)
	_touch(game, 0, flick_start, true)
	assert_bool(game.pose_picker.is_expanded()).is_false()
	for i: int in range(1, 4):
		await get_tree().physics_frame
		var next_pt := _screen(game, origin + Vector3(0.0, 0.0, 0.05 * i))
		_drag(game, 0, flick_start, next_pt)
		flick_start = next_pt
	_touch(game, 0, flick_start, false)
	assert_bool(game.prep.origin.is_equal_approx(origin)).is_false()
	assert_int(game.race.state).is_equal(DuelRace.State.READY)
	await get_tree().create_timer(0.0, true, true).timeout
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	assert_int(game.race.state).is_equal(DuelRace.State.RUNNING)
	assert_int(game.race.steps).is_zero()
	assert_int(audio.count("go")).is_equal(1)
	assert_bool(game.pixels.cameras[0].get_cull_mask_value(3)).is_true()
	assert_bool(game.prep.orientation.is_equal_approx(prep_front)).is_true()
	assert_float(game.race.telemetry(0).spin.length()).is_greater(0.0)
	for lane: int in 2:
		assert_vector(game.race.telemetry(lane).velocity).is_equal(Vector3.ZERO)


func test_fast_drag_keeps_pending_prop_clear_of_confirmation_card_and_home_indicator() -> void:
	for screen: Vector2i in [Vector2i(360, 640), Vector2i(390, 844)]:
		var game := _main(723)
		game.get_viewport().size = screen
		game.hud.safe_insets = Vector4(0, 59, 0, 34)
		game.act("start")
		game.act("advance")
		for i: int in 45:
			await get_tree().physics_frame
		assert_float(game.hud.drop_zone.bottom_inset).is_equal(34.0)
		for id: String in game.snapshot().initial_pool.slice(0, 3):
			var prop := game.table.body_for(id)
			var start := _screen(game, prop.global_position)
			var end := Vector2(screen) * Vector2(0.5, 0.90)
			_touch(game, 0, start, true)
			for step: int in 20:
				var next := start.lerp(end, float(step + 1) / 20)
				_drag(game, 0, next - (end - start) / 20, next)
				await get_tree().physics_frame
			_touch(game, 0, end, false)
			await get_tree().process_frame
			assert_int(game.snapshot().phase).is_equal(PHASE.CONFIRM)
			var card := game.hud.find_child("ConfirmCard", true, false) as Control
			var outer := card.get_global_rect().grow_individual(0, 0, 0, 6)
			assert_float(outer.end.y).is_less_equal(screen.y - 34.0)
			assert_float(outer.position.y).is_greater_equal(59.0 + 116.0)
			for mesh: MeshInstance3D in DuelItemModel.meshes(prop):
				for corner: int in 8:
					var pixel := _screen(game, mesh.to_global(mesh.get_aabb().get_endpoint(corner)))
					assert_bool(outer.has_point(pixel)).is_false()
			game.act("cancel")
			await get_tree().physics_frame


func test_mouse_drag_across_pose_button_stays_with_the_picked_item() -> void:
	var game := _main(348)
	game.act("start")
	game.act("advance")
	await get_tree().physics_frame
	var prop := game.table.body_for("balloon")
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = _screen(game, prop.global_position)
	game.get_viewport().push_input(down, true)
	assert_bool(game.pose_picker.toggle_button().is_visible_in_tree()).is_true()
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = game.pose_picker.toggle_button().get_global_rect().get_center()
	game.get_viewport().push_input(motion, true)
	assert_str(game.table.held).is_equal("balloon")
	assert_bool(game.hud.drop_zone.active).is_false()
	var confirm_pos := Vector2(180, 580)
	var motion_bottom := InputEventMouseMotion.new()
	motion_bottom.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion_bottom.position = confirm_pos
	game.get_viewport().push_input(motion_bottom, true)
	assert_bool(game.hud.drop_zone.active).is_true()
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = confirm_pos
	game.get_viewport().push_input(up, true)
	assert_str(game.table.pending).is_equal("balloon")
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


func test_main_rejects_anomalous_settlement_without_advancing_match_state() -> void:
	var game := _start_round()
	game.act("rubber_ball")
	game.act("confirm")
	for i: int in 420:
		if game.snapshot().phase == PHASE.PREPARE:
			break
		await get_tree().physics_frame
	assert_int(game.snapshot().phase).is_equal(PHASE.PREPARE)
	game.act("release")
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	var rejected: Array[Dictionary] = []
	game.settlement_rejected.connect(
		func(diag: Dictionary) -> void:
			rejected.append(diag),
	)
	var bad_record := {
		"final": [
			{
				"s": NAN,
				"hit_wall": false,
				"leading_part_id": "",
				"anchor_world": Vector3(0.0, -10.0, 20.0),
				"valid_part_count": 0,
				"anomaly": true,
				"anomaly_parts": [{ "part_id": "rubber_ball", "reason": "outside_enclosure" }],
			},
			game.race.telemetry(1),
		],
	}
	game.call("_settle", bad_record)
	assert_int(rejected.size()).is_equal(1)
	assert_str(rejected[0].reason).is_equal("physics_anomaly")
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	assert_array(game.records).is_empty()
	assert_array(game.snapshot().history).is_empty()


func test_main_rejects_inflight_transient_breach_and_recovers_on_next_round() -> void:
	var game := _start_round()
	game.act("rubber_ball")
	game.act("confirm")
	for i: int in 420:
		if game.snapshot().phase == PHASE.PREPARE:
			break
		await get_tree().physics_frame
	assert_int(game.snapshot().phase).is_equal(PHASE.PREPARE)
	var rejected: Array[Dictionary] = []
	game.settlement_rejected.connect(
		func(diag: Dictionary) -> void:
			rejected.append(diag),
	)
	game.act("release")
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	var motion_started := false
	for tick: int in 45:
		await get_tree().physics_frame
		if not _active_motions(game.audio).is_empty():
			motion_started = true
			break
	assert_bool(motion_started).is_true()
	# 运行期短暂越过上部侧封片，1 步后再移回合法内腔：首次异常不得丢失，且持续滑行音立即停止。
	var player_body := game.race.lane_bodies(0)[0]
	var racing_camera := game.pixels.cameras[0].transform
	player_body.position = Vector3(-0.105, 0.6, 4.375)
	await get_tree().physics_frame
	player_body.position = Vector3(DuelTrack.CENTERS[0], -DuelTrack.DROP + 0.15, 4.0)
	for tick: int in 25:
		await get_tree().physics_frame
	await get_tree().process_frame
	assert_int(rejected.size()).is_equal(1)
	assert_str(rejected[0].reason).is_equal("physics_anomaly")
	assert_str(rejected[0].anomaly_reason).is_equal("outside_enclosure")
	assert_int(rejected[0].lane).is_equal(0)
	assert_int(game.race.state).is_equal(DuelRace.State.ABORTED)
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	assert_array(game.records).is_empty()
	assert_array(game.snapshot().history).is_empty()
	assert_array(_active_motions(game.audio)).is_empty()
	assert_array(_all_motions(game.audio)).is_empty()
	var lead := game.hud.find_child("Lead", true, false) as Label
	if lead != null:
		assert_bool("nan" in lead.text.to_lower()).is_false()
	# 异常后停在赛道画面，不向缺少遥测的镜头传空轨道并切回桌面。
	assert_bool(game.pixels.cameras[0].transform.is_equal_approx(racing_camera)).is_true()
	# 玩家重投仍使用同一对阵，连点不得跳过准备或重复计分。
	var before := game.snapshot()
	var placement := game.duel.placement()
	var retry := game.hud.find_child("Retry", true, false) as Button
	assert_object(retry).is_not_null()
	if retry == null:
		return
	retry.pressed.emit()
	retry.pressed.emit()
	await get_tree().process_frame
	var next := game.snapshot()
	assert_int(next.phase).is_equal(PHASE.PREPARE)
	assert_int(next.attempt).is_equal(before.attempt + 1)
	assert_int(next.round_number).is_equal(before.round_number)
	assert_array(next.player_remaining).is_equal(before.player_remaining)
	assert_array(next.ai_remaining).is_equal(before.ai_remaining)
	assert_dict(game.duel.placement()).is_equal(placement)
	assert_dict(game.race.first_anomaly()).is_empty()
	assert_int(game.race.state).is_equal(DuelRace.State.READY)
	assert_object(game.hud.find_child("Retry", true, false)).is_null()
	game.act("release")
	assert_int(game.race.state).is_equal(DuelRace.State.QUEUED)
	await get_tree().create_timer(0.0, true, true).timeout
	assert_int(game.race.state).is_equal(DuelRace.State.RUNNING)
	var motion_resumed := false
	for i: int in 960:
		await get_tree().physics_frame
		if not _active_motions(game.audio).is_empty():
			motion_resumed = true
		if not game.records.is_empty():
			break
	assert_bool(motion_resumed).is_true()
	assert_int(game.records.size()).is_equal(1)
	assert_int(rejected.size()).is_equal(1)
	assert_dict(game.last_anomaly).is_empty()
	assert_bool(game.snapshot().phase in [PHASE.ROUND_RESULT, PHASE.SAME_CELL]).is_true()


func test_main_rejects_inflight_non_finite_velocity_without_nan_hud() -> void:
	var game := _start_round()
	game.act("rubber_ball")
	game.act("confirm")
	for i: int in 420:
		if game.snapshot().phase == PHASE.PREPARE:
			break
		await get_tree().physics_frame
	var rejected: Array[Dictionary] = []
	game.settlement_rejected.connect(
		func(diag: Dictionary) -> void:
			rejected.append(diag),
	)
	game.act("release")
	await get_tree().physics_frame
	game.race.lane_bodies(0)[0].linear_velocity = Vector3(NAN, 0.0, 0.0)
	for tick: int in 10:
		await get_tree().physics_frame
		await get_tree().process_frame
		if not rejected.is_empty():
			break
	assert_int(rejected.size()).is_equal(1)
	assert_str(rejected[0].reason).is_equal("physics_anomaly")
	assert_str(rejected[0].anomaly_reason).is_equal("non_finite")
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	assert_array(game.records).is_empty()
	assert_array(game.snapshot().history).is_empty()
	for label_name: String in ["Lead", "Lane0", "Lane1"]:
		var label := game.hud.find_child(label_name, true, false) as Label
		if label != null:
			assert_bool("nan" in label.text.to_lower()).is_false()


func _active_motions(audio: DuelAudioDirector) -> Array[DuelAudioDirector.Motion]:
	var active: Array[DuelAudioDirector.Motion] = []
	for player: Node in audio.get_children():
		if player is DuelAudioDirector.Motion and player.playing:
			active.append(player)
	return active


func _all_motions(audio: DuelAudioDirector) -> Array[DuelAudioDirector.Motion]:
	var all: Array[DuelAudioDirector.Motion] = []
	for player: Node in audio.get_children():
		if player is DuelAudioDirector.Motion:
			all.append(player)
	return all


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
	assert_object(game.hud.find_child("Rate", true, false)).is_not_null()
	game.act("advance")
	assert_int(game.snapshot().phase).is_equal(PHASE.PREPARE)
	assert_object(game.hud.find_child("Rate", true, false)).is_not_null()
	game.act("release")
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	for step: int in 1200:
		await get_tree().physics_frame
		if game.race.state == DuelRace.State.FINISHED:
			break
	assert_int(game.race.state).is_equal(DuelRace.State.FINISHED)
	game.audio.advance_clock(0.6)
	var after := game.snapshot()
	if after.phase != PHASE.MATCH_RESULT:
		var visible := game.hud.find_child("Upset", true, false) != null
		assert_bool(visible).is_equal(_is_upset(game, after.round_result))


func _is_upset(game: DuelGame, result: Dictionary) -> bool:
	if result.exact_tie:
		return false
	var player_won: bool = result.winner == DuelMatch.Side.PLAYER
	var winner: String = result.player.item if player_won else result.ai.item
	var loser: String = result.ai.item if player_won else result.player.item
	var rate: float = game.hud.winrate_table[winner + "__" + loser]
	return roundi(rate * 100.0) <= 30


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


func _start_round() -> DuelGame:
	var game := _main()
	game.act("start")
	game.act("advance")
	return game


func _main(match_seed := 1) -> DuelGame:
	var scene := load("res://scenes/main.tscn") as PackedScene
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
