extends GdUnitTestSuite

const CENTER := Vector2(48, 48)
const ACTION := DuelPointerDedup.Action


func test_native_touch_moves_once_and_activates_gui_once_with_emulated_click() -> void:
	var input := DuelPointerDedup.new()
	var click := _click(true)
	click.device = InputEvent.DEVICE_ID_EMULATION
	var motion := _motion(Vector2(10, 3))
	motion.device = InputEvent.DEVICE_ID_EMULATION
	assert_int(input.feed(_touch(0, CENTER))).is_equal(ACTION.DOWN)
	assert_int(input.feed(click)).is_equal(ACTION.IGNORE)
	assert_int(input.feed(_drag(0, CENTER + Vector2(10, 3)))).is_equal(ACTION.MOVE)
	var displacement := input.delta
	assert_int(input.feed(motion)).is_equal(ACTION.IGNORE)
	displacement += input.delta
	assert_vector(displacement).is_equal(Vector2(10, 3))
	assert_int(input.feed(_touch(0, CENTER, false))).is_equal(ACTION.UP)
	var ball := _ball()
	assert_bool(ball.handle_input(click)).is_false()
	assert_bool(click.pressed).is_true()
	var viewport := auto_free(SubViewport.new()) as SubViewport
	viewport.size = Vector2i(150, 150)
	add_child(viewport)
	var button := auto_free(Button.new()) as Button
	button.size = Vector2(120, 120)
	viewport.add_child(button)
	var taps: Array[bool] = []
	button.pressed.connect(
		func() -> void:
			taps.append(true),
	)
	viewport.push_input(_touch(0, CENTER), true)
	viewport.push_input(click, true)
	var release := _click(false)
	release.device = InputEvent.DEVICE_ID_EMULATION
	assert_int(input.feed(release)).is_equal(ACTION.IGNORE)
	viewport.push_input(_touch(0, CENTER, false), true)
	viewport.push_input(release, true)
	assert_array(taps).is_equal([true])


func test_mouse_and_two_fingers_use_independent_ids_until_loss_or_new_attempt() -> void:
	var input := DuelPointerDedup.new()
	input.set_attempt(1)
	input.feed(_touch(0, Vector2.ZERO))
	input.feed(_touch(1, CENTER))
	input.feed(_click(true))
	input.feed(_drag(1, CENTER + Vector2.RIGHT))
	assert_vector(input.delta).is_equal(Vector2.RIGHT)
	input.feed(_motion(CENTER + Vector2.LEFT))
	assert_vector(input.delta).is_equal(Vector2.LEFT)
	input.feed(_drag(0, Vector2.UP))
	assert_vector(input.delta).is_equal(Vector2.UP)
	var lost := _motion(CENTER)
	lost.button_mask = 0
	assert_int(input.feed(lost)).is_equal(ACTION.CANCEL)
	assert_int(input.feed(_drag(1, CENTER))).is_equal(ACTION.IGNORE)
	assert_int(input.feed(_drag(0, CENTER))).is_equal(ACTION.IGNORE)
	input.feed(_touch(1, CENTER))
	input.set_attempt(2)
	assert_int(input.feed(_touch(1, CENTER, false))).is_equal(ACTION.IGNORE)
	input.feed(_touch(4, CENTER))
	var stale := _touch(1, CENTER, false)
	stale.canceled = true
	assert_int(input.feed(stale)).is_equal(ACTION.IGNORE)
	assert_int(input.feed(_drag(4, CENTER + Vector2.DOWN))).is_equal(ACTION.MOVE)


func test_waiting_trackball_rejects_rotation_and_clears_an_existing_gesture() -> void:
	var ball := _ball()
	var starts: Array[String] = []
	var ended: Array[bool] = []
	ball.spin_started.connect(starts.append)
	ball.gesture_ended.connect(ended.append)
	ball.set_available(false)
	assert_bool(ball.visible).is_true()
	assert_int(ball.focus_mode).is_equal(Control.FOCUS_NONE)
	assert_bool(ball.handle_input(_touch(3, CENTER))).is_true()
	assert_int(ball.pointer_id).is_equal(DuelPointerDedup.NONE)
	ball.set_available(true)
	assert_bool(ball.handle_input(_drag(3, CENTER + Vector2(25, 0)))).is_false()
	assert_array(starts).is_empty()
	assert_bool(ball.handle_input(_touch(4, CENTER))).is_true()
	assert_bool(ball.handle_input(_drag(4, CENTER + Vector2(20, 0)))).is_true()
	ball.set_available(true)
	assert_int(ball.pointer_id).is_equal(4)
	ball.set_available(false)
	assert_array(starts).is_equal(["inner"])
	assert_array(ended).is_equal([true])
	assert_bool(ball.has_focus()).is_false()
	assert_bool(ball.handle_input(_touch(4, CENTER, false))).is_false()
	ball.set_available(true)
	assert_bool(ball.handle_input(_touch(3, CENTER))).is_true()
	assert_bool(ball.handle_input(_touch(3, CENTER, false))).is_true()
	assert_array(ended).is_equal([true, false])


func test_inner_axis_follows_camera_and_crosses_six_pixel_deadzone_once() -> void:
	var ball := _ball()
	ball.camera_basis = Basis.from_euler(Vector3(0.4, 0.6, 0.3))
	var starts: Array[String] = []
	var turns: Array[Quaternion] = []
	ball.spin_started.connect(starts.append)
	ball.rotated.connect(
		func(q: Quaternion, _v: Vector3, _z: String) -> void:
			turns.append(q),
	)
	ball.handle_input(_touch(1, CENTER))
	ball.handle_input(_drag(1, CENTER + Vector2(5, 0)))
	assert_array(starts).is_empty()
	ball.handle_input(_drag(1, CENTER + Vector2(6, 0)))
	ball.handle_input(_drag(1, CENTER + Vector2(6, 14)))
	assert_array(starts).is_equal(["inner"])
	assert_int(turns.size()).is_equal(2)
	assert_bool(turns[0].is_equal_approx(Quaternion(ball.camera_basis.y, 0.022))).is_true()
	assert_bool(turns[1].is_equal_approx(Quaternion(ball.camera_basis.x, 0.308))).is_true()


func test_quaternion_double_cover_preserves_rotation_vector_and_launch_spin() -> void:
	var delta := Quaternion(Vector3.UP, 0.1)
	var positive := DuelTrackball.rotation_vector(delta)
	var negative := DuelTrackball.rotation_vector(-delta)
	assert_bool(positive.is_equal_approx(Vector3.UP * 0.1)).is_true()
	assert_bool(negative.is_equal_approx(positive)).is_true()
	var prep := auto_free(DuelPrepController.new()) as DuelPrepController
	assert_bool(prep.begin(1, 2, "mug", Quaternion.IDENTITY)).is_true()
	for step: int in 299:
		prep.step()
	prep.apply_rotation(-delta, Vector3.UP * 6.0, "outer")
	prep.step()
	assert_bool(Basis(prep.orientation).is_equal_approx(Basis(delta))).is_true()
	assert_float(prep.pose().initial_angvel.y).is_equal_approx(6.0, 0.00001)


func test_outer_clockwise_uses_world_negative_yaw_and_reanchors_across_center() -> void:
	var ball := _ball()
	ball.camera_basis = Basis(Vector3.RIGHT, PI * 0.5)
	var starts: Array[String] = []
	var turns: Array[Quaternion] = []
	ball.spin_started.connect(starts.append)
	ball.rotated.connect(
		func(q: Quaternion, _v: Vector3, _z: String) -> void:
			turns.append(q),
	)
	var start := CENTER + Vector2(40, 0)
	ball.handle_input(_touch(0, start))
	ball.handle_input(_drag(0, start + Vector2.DOWN))
	assert_array(starts).is_empty()
	ball.handle_input(_drag(0, CENTER - Vector2(40, 0)))
	assert_array(turns).is_empty()
	ball.handle_input(_drag(0, CENTER - Vector2(0, 40)))
	assert_array(starts).is_equal(["outer"])
	assert_int(turns.size()).is_equal(1)
	assert_bool(turns[0].is_equal_approx(Quaternion(Vector3.UP, -PI * 0.5 * 1.15))).is_true()
	ball.handle_input(_drag(0, CENTER + Vector2(0, 40)))
	assert_int(turns.size()).is_equal(1)


func test_focus_attempt_and_pointer_cancel_discard_stale_capture() -> void:
	var ball := _ball()
	var ended: Array[bool] = []
	ball.gesture_ended.connect(ended.append)
	ball.handle_input(_touch(0, CENTER))
	ball.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_bool(ball.handle_input(_drag(0, CENTER))).is_false()
	ball.handle_input(_click(true))
	ball.set_attempt(2)
	assert_bool(ball.handle_input(_click(false))).is_false()
	ball.handle_input(_touch(2, CENTER))
	var canceled := _touch(2, CENTER, false)
	canceled.canceled = true
	ball.handle_input(canceled)
	ball.handle_input(_touch(3, CENTER))
	ball.handle_input(_touch(3, CENTER, false))
	assert_array(ended).is_equal([true, true, true, false])


func test_keyboard_nudges_require_focus_and_use_camera_and_yaw_axes() -> void:
	var ball := _ball()
	ball.camera_basis = Basis(Vector3.RIGHT, 0.78)
	var turns: Array[Quaternion] = []
	ball.rotated.connect(
		func(q: Quaternion, _v: Vector3, _z: String) -> void:
			turns.append(q),
	)
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_RIGHT
	assert_bool(ball.handle_input(key)).is_false()
	ball.grab_focus()
	for code: Key in [KEY_RIGHT, KEY_UP, KEY_Q, KEY_E]:
		key.keycode = code
		assert_bool(ball.handle_input(key)).is_true()
	assert_int(turns.size()).is_equal(4)
	var axes := [ball.camera_basis.y, -ball.camera_basis.x, Vector3.UP, Vector3.DOWN]
	for i: int in 4:
		assert_bool(turns[i].is_equal_approx(Quaternion(axes[i], 0.396))).is_true()


func test_simultaneous_placement_and_trackball_do_not_steal_each_others_touch() -> void:
	var ball := _ball()
	var prep := auto_free(DuelPrepController.new()) as DuelPrepController
	add_child(prep)
	var camera := auto_free(Camera3D.new()) as Camera3D
	add_child(camera)
	camera.position = Vector3(-0.75, 2, 0.34)
	camera.rotation.x = -PI / 2
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0
	ball.rotated.connect(prep.apply_rotation)
	ball.gesture_ended.connect(prep.end_rotation)
	prep.begin(1, 1, "sponge", Quaternion.IDENTITY)
	var initial := prep.origin
	var start := camera.unproject_position(initial)
	var next := camera.unproject_position(initial + Vector3(0.16, 0, 0.12))
	assert_bool(prep.handle_input(_touch(3, start), camera)).is_true()
	assert_bool(ball.handle_input(_touch(4, CENTER))).is_true()
	assert_bool(ball.handle_input(_drag(3, next))).is_false()
	assert_bool(prep.handle_input(_drag(4, CENTER), camera)).is_false()
	assert_bool(ball.handle_input(_drag(4, CENTER + Vector2(12, 0)))).is_true()
	assert_bool(prep.handle_input(_drag(3, next), camera)).is_true()
	prep.step()
	assert_float(prep.origin.x).is_equal_approx(initial.x + 0.16, 0.0001)
	assert_float(prep.origin.z).is_equal_approx(initial.z + 0.12, 0.0001)
	assert_bool(prep.orientation.is_equal_approx(Quaternion(Vector3.UP, 0.264))).is_true()
	prep.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_bool(prep.handle_input(_drag(3, start), camera)).is_false()


func test_prep_hit_box_accepts_the_empty_margin_and_top_face_but_excludes_outside() -> void:
	var prep := auto_free(DuelPrepController.new()) as DuelPrepController
	add_child(prep)
	var camera := auto_free(Camera3D.new()) as Camera3D
	add_child(camera)
	camera.position = Vector3(-0.75, 2, 0.34)
	camera.rotation.x = -PI / 2
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0
	assert_bool(prep.begin(1, 1, "sponge", Quaternion.IDENTITY)).is_true()
	var initial := prep.origin
	var outside := camera.unproject_position(initial + Vector3.RIGHT * 0.75)
	assert_bool(prep.handle_input(_touch(3, outside), camera)).is_false()
	var margin := camera.unproject_position(initial + Vector3.RIGHT * 0.70)
	assert_bool(prep.handle_input(_touch(3, margin), camera)).is_true()
	assert_vector(prep.origin).is_equal(initial)
	var next := camera.unproject_position(initial + Vector3.RIGHT * 0.60)
	assert_bool(prep.handle_input(_drag(3, next), camera)).is_true()
	assert_float(prep.origin.x).is_equal_approx(initial.x - 0.10, 0.0001)
	assert_bool(prep.handle_input(_touch(3, next, false), camera)).is_true()
	camera.position = Vector3(-0.75, 2, 2.34)
	camera.rotation.x = -PI / 4
	var top := camera.unproject_position(Vector3(-0.75, 0.57, 0.05))
	assert_bool(prep.handle_input(_touch(4, top), camera)).is_true()
	assert_bool(prep.handle_input(_touch(4, top, false), camera)).is_true()


func test_pose_picker_layout_hides_rubber_ball_and_blocks_backdrop_penetration() -> void:
	var picker := auto_free(DuelPosePicker.new()) as DuelPosePicker
	picker.size = Vector2(360, 640)
	add_child(picker)
	var layout := VisualPrimitives.layout(Vector2(360, 640))
	picker.set_layout(layout.pose, layout.safe)
	picker.set_context("rubber_ball", DuelPosePresets.View.TABLETOP, Quaternion.IDENTITY)
	assert_bool(picker.is_available()).is_false()
	assert_bool(picker.toggle_button().visible).is_false()
	picker.set_context("balloon", DuelPosePresets.View.TABLETOP, Quaternion.IDENTITY)
	assert_bool(picker.is_available()).is_true()
	assert_bool(picker.toggle_button().visible).is_true()
	assert_vector(picker.toggle_button().size).is_equal(Vector2(48, 48))
	assert_str(picker.toggle_button().text).is_equal("朝向")
	assert_str(picker.active_preset_id()).is_equal("default")
	assert_str(picker.preset_button("left").accessibility_name).is_equal("左倒")
	assert_str((picker.preset_button("front").get_node("Caption") as Label).text).is_equal("前倾")
	var chosen: Array[String] = []
	picker.preset_selected.connect(chosen.append)
	picker.toggle_button().pressed.emit()
	assert_bool(picker.is_expanded()).is_true()
	var strip := picker.strip_panel().get_global_rect()
	assert_bool(layout.safe.encloses(strip)).is_true()
	assert_float(strip.end.y).is_equal_approx(layout.safe.end.y, 0.5)
	assert_bool(picker.toggle_button().visible).is_false()
	var buttons := picker.preset_buttons()
	assert_int(buttons.size()).is_equal(5)
	for i: int in buttons.size():
		var rect := buttons[i].get_global_rect()
		assert_float(rect.size.x).is_greater_equal(48.0)
		assert_float(rect.size.y).is_greater_equal(48.0)
		assert_bool(layout.safe.encloses(rect)).is_true()
		if i > 0:
			var prev := buttons[i - 1].get_global_rect()
			assert_float(rect.position.x - prev.end.x).is_equal_approx(8.0, 0.5)
	# 点空白背景收起菜单，不穿透给桌面。
	var backdrop := picker.get_node("PoseBackdrop") as Control
	assert_int(backdrop.mouse_filter).is_equal(Control.MOUSE_FILTER_STOP)
	var tap := _touch(1, Vector2(20, 20), true)
	get_viewport().push_input(tap, true)
	get_viewport().push_input(_touch(1, tap.position, false), true)
	assert_bool(picker.is_expanded()).is_false()
	assert_array(chosen).is_empty()
	# 同一排按钮可以连续试摆，点空白收起后保留最后的选择。
	picker.expand()
	for preset: String in ["front", "back", "default", "left"]:
		picker.preset_button(preset).pressed.emit()
		assert_bool(picker.is_expanded()).is_true()
		assert_str(picker.active_preset_id()).is_equal(preset)
	assert_array(chosen).is_equal(["front", "back", "default", "left"])
	get_viewport().push_input(tap, true)
	get_viewport().push_input(_touch(1, tap.position, false), true)
	assert_bool(picker.is_expanded()).is_false()
	assert_str(picker.active_preset_id()).is_equal("left")
	# 换物或切阶段自动收起菜单，并同步刷新两字模板文案与 accessibility_name。
	picker.expand()
	assert_bool(picker.is_expanded()).is_true()
	picker.set_context("microphone", DuelPosePresets.View.TABLETOP, Quaternion.IDENTITY)
	assert_bool(picker.is_expanded()).is_false()
	assert_str(picker.preset_button("left").accessibility_name).is_equal("朝左")
	assert_str((picker.preset_button("front").get_node("Caption") as Label).text).is_equal("朝前")
	picker.set_context("soap", DuelPosePresets.View.TABLETOP, Quaternion.IDENTITY)
	assert_str(picker.preset_button("left").accessibility_name).is_equal("左斜")
	assert_str((picker.preset_button("right").get_node("Caption") as Label).text).is_equal("右斜")
	picker.expand()
	picker.set_attempt(2)
	assert_bool(picker.is_expanded()).is_false()


func test_preset_clears_spin_and_flick_preserves_orientation() -> void:
	var prep := auto_free(DuelPrepController.new()) as DuelPrepController
	add_child(prep)
	var camera := auto_free(Camera3D.new()) as Camera3D
	add_child(camera)
	camera.position = Vector3(-0.75, 2, 0.34)
	camera.rotation.x = -PI / 2
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0
	var base_q := DuelPosePresets.orientation("mug", "left", DuelPosePresets.View.PREPARE)
	assert_bool(prep.begin(1, 2, "mug", base_q)).is_true()
	# 切换预设立即生效且不产生自旋。
	var front_q := DuelPosePresets.orientation("mug", "front", DuelPosePresets.View.PREPARE)
	assert_bool(prep.apply_preset(front_q)).is_true()
	assert_bool(prep.orientation.is_equal_approx(front_q)).is_true()
	for step: int in 295:
		prep.step()
	# 末 9 步内做快速有意甩动：仅赋予角速度，不改变姿态。
	var start := prep.origin
	assert_bool(prep.handle_input(_touch(2, camera.unproject_position(start)), camera)).is_true()
	for i: int in range(1, 4):
		prep.step()
		var next_world := start + Vector3(0.0, 0.0, 0.05 * i)
		var motion := _drag(2, camera.unproject_position(next_world))
		assert_bool(prep.handle_input(motion, camera)).is_true()
	assert_bool(
		prep.handle_input(
			_touch(2, camera.unproject_position(start + Vector3(0.0, 0.0, 0.15)), false),
			camera,
		)
	).is_true()
	while prep.remaining_steps > 0:
		prep.step()
	var final_pose := prep.pose()
	assert_bool(final_pose.quaternion.is_equal_approx(front_q)).is_true()
	assert_float(final_pose.initial_angvel.length()).is_greater(0.5)
	assert_float(final_pose.initial_angvel.length()).is_less_equal(DuelPrepController.MAX_SPIN)
	# 慢速移动或切预设不会误触发自旋。
	assert_bool(prep.begin(2, 2, "mug", base_q)).is_true()
	for step: int in 295:
		prep.step()
	assert_bool(prep.apply_flick(Vector3.RIGHT * 5.0)).is_true()
	assert_bool(prep.apply_preset(front_q)).is_true()
	while prep.remaining_steps > 0:
		prep.step()
	assert_vector(prep.pose().initial_angvel).is_equal(Vector3.ZERO)


func test_drop_zone_passes_input_through_and_uses_smoothstep() -> void:
	var zone := auto_free(DuelDropZone.new()) as DuelDropZone
	assert_bool(zone.visible).is_true()
	assert_int(zone.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	zone.set_ratio(DuelDropZone.START)
	assert_float(zone.activation).is_zero()
	zone.set_ratio(lerpf(DuelDropZone.START, DuelDropZone.CONFIRM, 0.25))
	assert_float(zone.activation).is_equal_approx(0.15625, 0.00001)
	zone.set_ratio(DuelDropZone.CONFIRM - 0.001)
	assert_bool(zone.active).is_false()
	zone.set_ratio(DuelDropZone.CONFIRM)
	assert_bool(zone.active).is_true()
	assert_float(zone.activation).is_equal(1.0)
	zone.set_ratio(-1.0)
	assert_bool(zone.visible).is_false()


func _ball() -> DuelTrackball:
	var ball := auto_free(DuelTrackball.new()) as DuelTrackball
	add_child(ball)
	assert_vector(ball.size).is_equal(Vector2(96, 96))
	return ball


func _touch(id: int, point: Vector2, pressed := true) -> InputEventScreenTouch:
	var touch := InputEventScreenTouch.new()
	touch.index = id
	touch.position = point
	touch.pressed = pressed
	return touch


func _drag(id: int, point: Vector2) -> InputEventScreenDrag:
	var drag := InputEventScreenDrag.new()
	drag.index = id
	drag.position = point
	return drag


func _click(pressed: bool) -> InputEventMouseButton:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = CENTER
	click.pressed = pressed
	return click


func _motion(point: Vector2) -> InputEventMouseMotion:
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = point
	return motion
