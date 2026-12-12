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
