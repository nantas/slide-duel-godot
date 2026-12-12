extends GdUnitTestSuite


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
	assert_int(record.seed).is_equal(42)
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
	var game := _start_round()
	var artwork := false
	var fallback := false
	for child: Node in game.hud.get_children():
		if child is TextureRect:
			assert_object(child.texture).is_not_null()
			artwork = child.texture != null
		elif child is Label and child.text == "重力对决":
			fallback = true
	assert_bool(artwork).is_equal(FileAccess.file_exists(DuelVisuals.TITLE))
	assert_bool(fallback).is_equal(not artwork)
	game.act(game.snapshot().player_remaining[0])
	for i: int in 420:
		await get_tree().physics_frame
		if game.snapshot().ai_status == DuelPresentation.Status.READY:
			break
	assert_int(game.snapshot().ai_status).is_equal(DuelPresentation.Status.READY)
	var yaw := game.hud.get_node("Yaw") as Button
	yaw.pressed.emit()
	yaw.pressed.emit()
	await get_tree().process_frame
	var confirm := game.hud.get_node("Confirm") as Button
	yaw = game.hud.get_node("Yaw") as Button
	confirm.pressed.emit()
	yaw.pressed.emit()
	await get_tree().process_frame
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


func _start_round() -> DuelGame:
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	# 为本场创建独立的双轨世界，避免其他套件残留的物理体注册序号影响 Jolt 求解顺序。
	var world := auto_free(SubViewport.new()) as SubViewport
	world.own_world_3d = true
	world.size = DuelGame.DESIGN_SIZE
	add_child(world)
	var game := auto_free(scene.instantiate()) as DuelGame
	game.match_seed = 42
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
