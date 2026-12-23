extends GdUnitTestSuite

const STAGE := preload("res://playtests/items_stage.gd")


func test_touch_and_emulated_mouse_contribute_one_drag_delta() -> void:
	var movement := Vector2(30, 20)
	var touch := InputEventScreenDrag.new()
	touch.relative = movement
	var mouse := InputEventMouseMotion.new()
	mouse.relative = movement
	mouse.button_mask = MOUSE_BUTTON_MASK_LEFT
	mouse.device = InputEvent.DEVICE_ID_EMULATION
	assert_vector(STAGE.drag_delta(mouse) + STAGE.drag_delta(touch)).is_equal(movement)
	assert_vector(STAGE.drag_delta(touch)).is_equal(movement)
	mouse.device = InputEvent.DEVICE_ID_MOUSE
	assert_vector(STAGE.drag_delta(mouse)).is_equal(movement)
	mouse.button_mask = 0
	assert_vector(STAGE.drag_delta(mouse)).is_equal(Vector2.ZERO)


func test_race_and_settlement_use_horizontal_lanes_and_one_distance_scale() -> void:
	for viewport: Vector2 in [Vector2(360, 640), Vector2(390, 844)]:
		var stage := auto_free(STAGE.new()) as STAGE
		stage.size = viewport
		add_child(stage)
		for sample: Vector3 in [Vector3(144, 9.6, 10.8), Vector3(260, 4.2, 6.1)]:
			stage.lanes(sample.x)
			var player := stage.lane_point(true, sample.y)
			var opponent := stage.lane_point(false, sample.z)
			var finish := stage.lane_point(true, 0.0)
			assert_float(opponent.y).is_greater(sample.x)
			assert_float(player.y).is_greater(opponent.y)
			assert_float(player.x).is_greater(opponent.x)
			assert_float(finish.x).is_greater(player.x)
			assert_float(finish.x).is_less(viewport.x)
			assert_float(finish.y).is_equal(player.y)
			assert_float((finish.x - player.x) / sample.y).is_equal_approx(
				(finish.x - opponent.x) / sample.z,
				0.001,
			)


func test_plunger_turntable_projects_onto_the_tilted_deck() -> void:
	var item := DuelItems.get_item("plunger")
	var pitch := 0.27
	var pose := Basis(Vector3.UP, 0.42) * Basis(Vector3.BACK, DuelVisuals.PLUNGER_SIDE)
	var model := Basis(Vector3.RIGHT, pitch) * pose
	var scale_px := 600.0
	var shadows := DuelContactShadow.project_2d(
		item.colliders,
		model,
		Vector2.ZERO,
		scale_px,
		sin(pitch),
	)
	# 用物理支撑面和正交机位独立计算柄尾在台面上的位置。
	var tip := item.colliders.back() as DuelItems.Collider
	var floor_point := pose * tip.offset
	floor_point.y = -DuelAssembly.spec_for(item).parts[0].deck_support_extent(pose, Vector3.UP)
	var projected := Basis(Vector3.RIGHT, pitch) * floor_point
	var foot := Vector2(projected.x, -projected.y)
	var tip_pos: Vector2 = shadows.back().pos
	assert_float(tip_pos.distance_to(foot * scale_px)).is_less(0.01)


func test_item_atlas_updates_shaped_2d_shadow_when_pose_changes() -> void:
	var stage := auto_free(STAGE.new()) as STAGE
	stage.size = Vector2(360, 640)
	add_child(stage)
	stage.show_item("plunger", Vector2(180, 320), 600.0, Vector3.ZERO, true)
	var before := stage.projected_shadows()
	# 竖放时最上方的柄尾已超出接触影范围。
	assert_int(before.size()).is_equal(3)
	stage.pose(Quaternion(Vector3.BACK, PI * 0.5))
	var after := stage.projected_shadows()
	assert_int(after.size()).is_equal(4)
	assert_bool(before[0].pos.is_equal_approx(after[0].pos)).is_false()
