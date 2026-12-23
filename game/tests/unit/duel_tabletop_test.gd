extends GdUnitTestSuite

const DT := 1.0 / 60.0
const POOL := ["sponge", "stapler", "mug", "book", "soap", "rubber_ball"]

var _table: DuelTabletopController
var _camera: Camera3D
var _resets: Array[String] = []
var _contacts: Array[String] = []
var _peaks: Dictionary[String, float] = { }
var _confirmed: Array[Quaternion] = []


func before_test() -> void:
	_resets.clear()
	_contacts.clear()
	_peaks.clear()
	_confirmed.clear()
	_table = auto_free(DuelTabletopController.new()) as DuelTabletopController
	add_child(_table)
	_camera = auto_free(Camera3D.new()) as Camera3D
	add_child(_camera)
	_camera.position = Vector3(0, 3, 0)
	_camera.rotation.x = -PI * 0.5
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 2.6
	_table.tabletop_reset.connect(
		func(id: String, reason: String) -> void:
			_resets.append(id + "/" + reason),
	)
	_table.tabletop_contact.connect(
		func(id: String, kind: String, speed: float, source: String) -> void:
			if speed > 0.0 and is_finite(speed):
				var event := "%s/%s/%s" % [id, kind, source]
				_contacts.append(event)
				_peaks[event] = maxf(speed, _peaks.get(event, 0.0)),
	)
	_table.drag_confirm.connect(
		func(_id: String, rotation: Quaternion) -> void:
			_confirmed.append(rotation),
	)


func test_push_brake_arrival_and_lift_obey_mass_and_speed_limits() -> void:
	for mass: float in [0.06, 0.36]:
		var push := DuelTabletopController.drag_velocity(
			Vector3.ZERO,
			Vector3.RIGHT,
			Vector3.ZERO,
			mass,
			DT,
		)
		assert_float(push.x).is_equal_approx(DuelTabletopController.PUSH_FORCE * DT / mass, 0.00001)
		var brake := DuelTabletopController.drag_velocity(
			Vector3.ZERO,
			Vector3.LEFT,
			Vector3.RIGHT,
			mass,
			DT,
		)
		assert_float(brake.x).is_equal_approx(
			maxf(0.0, 1.0 - DuelTabletopController.BRAKE_FORCE * DT / mass),
			0.00001,
		)
		var lift := DuelTabletopController.drag_velocity(
			Vector3.ZERO,
			Vector3.ONE,
			Vector3.RIGHT * 8,
			mass,
			DT,
		)
		assert_float(lift.length()).is_less_equal(DuelTabletopController.MAX_SPEED)
		var close := DuelTabletopController.drag_velocity(
			Vector3.ZERO,
			Vector3.RIGHT * 0.005,
			Vector3.ZERO,
			mass,
			DT,
		)
		assert_float(close.x * DT).is_less_equal(0.005 * 0.8)
		var stop := DuelTabletopController.drag_velocity(
			Vector3.ZERO,
			Vector3.RIGHT * 0.003,
			Vector3.RIGHT * 0.02,
			mass,
			DT,
		)
		assert_float(stop.x).is_zero()


func test_six_slots_dynamic_jolt_gravity_and_legal_drop_preserve_both_velocities() -> void:
	await _setup()
	assert_int(_resets.size()).is_equal(6)
	for i: int in 6:
		var prop := _table.body_for(POOL[i])
		var expected := DuelTabletopController.slot(i)
		assert_bool(prop.freeze).is_false()
		assert_float(prop.gravity_scale).is_equal(1.0)
		assert_float(prop.position.x).is_equal_approx(expected.x, 0.00001)
		assert_float(prop.position.z).is_equal_approx(expected.z, 0.00001)
	var body := _table.body_for("sponge")
	_pick(body)
	var velocity := Vector3(1.13, 0.21, -0.14)
	var spin := Vector3(-2.4, 1.6, 3.0)
	body.linear_velocity = velocity
	body.angular_velocity = spin
	_drag(0.92)
	_up(DuelDropZone.CONFIRM - 0.01)
	assert_vector(body.linear_velocity).is_equal(velocity)
	assert_vector(body.angular_velocity).is_equal(spin)
	assert_bool(body.sleeping).is_false()
	assert_array(_confirmed).is_empty()
	assert_int(_resets.size()).is_equal(6)


func test_drag_confirm_freezes_world_pose_until_cancel_and_allows_immediate_second_pick() -> void:
	await _setup()
	var body := _table.body_for("stapler")
	_pick(body)
	var rotation := Quaternion(Vector3(0.1, 0.9, -0.6).normalized(), 0.91)
	body.quaternion = rotation
	body.linear_velocity = Vector3.ONE
	body.angular_velocity = Vector3.UP
	body.position = Vector3(0.26, 1.03, 0.88)
	var released := body.position
	_drag(0.90)
	_up(DuelDropZone.CONFIRM)
	assert_int(_confirmed.size()).is_equal(1)
	assert_bool(_confirmed[0].is_equal_approx(rotation)).is_true()
	assert_bool(body.freeze).is_true()
	assert_str(_table.pending).is_equal("stapler")
	assert_str(_table.selected).is_empty()
	assert_vector(body.position).is_equal(released)
	assert_bool(body.global_basis.is_equal_approx(Basis(rotation))).is_true()
	assert_vector(body.linear_velocity).is_equal(Vector3.ZERO)
	assert_vector(body.angular_velocity).is_equal(Vector3.ZERO)
	await _frames(3)
	assert_vector(body.position).is_equal(released)
	assert_bool(body.global_basis.is_equal_approx(Basis(rotation))).is_true()
	await _frames(11)
	assert_vector(body.position).is_equal(released)
	assert_bool(body.global_basis.is_equal_approx(Basis(rotation))).is_true()
	var prep := auto_free(DuelPrepController.new()) as DuelPrepController
	prep.begin(1, 1, "stapler", _confirmed[0])
	assert_bool(prep.orientation == _confirmed[0]).is_true()
	assert_vector(prep.pose().initial_angvel).is_equal(Vector3.ZERO)
	assert_bool(_table.cancel_confirmation()).is_true()
	assert_bool(_table.cancel_confirmation()).is_false()
	assert_bool(body.freeze).is_false()
	assert_vector(body.linear_velocity).is_equal(Vector3.ZERO)
	assert_vector(body.angular_velocity).is_equal(Vector3.ZERO)
	assert_array(_resets).contains(["stapler/cancel_reset"])
	var height := DuelPrepController.half_extents(body.item, Basis(rotation), DuelItemModel.bounds(
		body.get_child(-1)
	)).y
	var reset_pos := DuelTabletopController.slot(1) + Vector3.UP * height
	assert_bool(body.position.is_equal_approx(reset_pos)).is_true()
	assert_bool(body.global_basis.is_equal_approx(Basis(rotation))).is_true()
	_pick(body)
	_up(0.90)
	assert_int(_confirmed.size()).is_equal(2)


func test_tabletop_hit_box_includes_small_item_margin_and_excludes_gap() -> void:
	await _setup(["sponge"])
	var body := _table.body_for("sponge")
	var gap := _camera.unproject_position(body.global_position + Vector3.RIGHT * 0.16)
	assert_bool(_table.handle_input(_touch(gap, true), _camera)).is_false()
	var edge := _camera.unproject_position(body.global_position + Vector3.RIGHT * 0.14)
	assert_bool(_table.handle_input(_touch(edge, true), _camera)).is_true()
	assert_str(_table.held).is_equal("sponge")
	assert_bool(_table.handle_input(_touch(edge, false), _camera)).is_true()
	assert_str(_table.selected).is_equal("sponge")


func test_pointer_cancel_attempt_change_and_blank_click_clear_selection_without_confirm() -> void:
	await _setup()
	var body := _table.body_for("mug")
	_pick(body)
	_drag(0.9)
	_up(0.9, true)
	assert_array(_confirmed).is_empty()
	assert_str(_table.selected).is_empty()
	_pick(body)
	_table.set_attempt(2)
	assert_bool(_table.handle_input(_touch(_pixel(0.95), false), _camera)).is_false()
	assert_str(_table.held).is_empty()
	assert_array(_confirmed).is_empty()
	_pick(body)
	_up(0.3)
	assert_str(_table.selected).is_equal("mug")
	_table.handle_input(_touch(Vector2.ZERO, true), _camera)
	assert_str(_table.selected).is_empty()


func test_rotation_starts_at_current_orientation_lifts_and_clears_spin_on_exit() -> void:
	await _setup()
	var body := _table.body_for("book")
	_pick(body)
	_up(0.6)
	var initial := Quaternion(Vector3.RIGHT, 0.64)
	var delta := Quaternion(Vector3.UP, 0.3)
	body.quaternion = initial
	_table.apply_rotation(delta, Vector3.UP, "outer")
	assert_bool(body.global_basis.is_equal_approx(Basis(delta * initial))).is_true()
	await get_tree().create_timer(0.0, true, true).timeout
	assert_float(body.linear_velocity.y).is_greater(0.0)
	body.angular_velocity = Vector3.BACK
	_table.end_rotation(false)
	assert_vector(body.angular_velocity).is_equal(Vector3.ZERO)


func test_dragged_ball_stays_rotated_through_physics_sync_and_confirmation() -> void:
	await _setup(["rubber_ball"])
	var body := _table.body_for("rubber_ball")
	_pick(body)
	await _frames(15)
	var initial := body.global_basis
	var turn := Quaternion(Vector3(0.2, 0.8, -0.4).normalized(), 0.3)
	var expected := Basis(turn) * initial
	_table.apply_rotation(turn, Vector3.ZERO, "inner")
	assert_bool(body.global_basis.is_equal_approx(expected)).is_true()
	var pose: Transform3D = PhysicsServer3D.body_get_state(
		body.get_rid(),
		PhysicsServer3D.BODY_STATE_TRANSFORM,
	)
	assert_bool(pose.basis.is_equal_approx(expected)).is_true()
	await _frames(2)
	assert_bool(body.global_basis.is_equal_approx(expected)).is_true()
	_table.end_rotation(false)
	_drag(0.91)
	await _frames(40)
	assert_bool(body.global_basis.is_equal_approx(expected)).is_true()
	_up(0.91)
	assert_int(_confirmed.size()).is_equal(1)
	assert_bool(Basis(_confirmed[0]).is_equal_approx(expected)).is_true()
	await _frames(3)
	assert_bool(body.global_basis.is_equal_approx(expected)).is_true()


func test_oob_keeps_body_dynamic_and_lifted_then_returns_inside_rotated_margin() -> void:
	await _setup(["sponge"])
	var body := _table.body_for("sponge")
	var half_z := DuelTabletopController.HALF.z
	_pick(body)
	body.quaternion = Quaternion(Vector3.UP, PI * 0.5)
	body.position = Vector3(0.2, 0.925, half_z + 0.17)
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	_up(DuelDropZone.CONFIRM - 0.01, true)
	assert_array(_resets).is_equal(["sponge/init", "sponge/oob_return"])
	assert_bool(body.freeze).is_false()
	assert_float(body.position.z).is_equal_approx(half_z + 0.17, 0.0001)
	await _frames(2)
	assert_float(body.position.z).is_less(half_z + 0.17)
	assert_float(body.position.z).is_greater(half_z)
	assert_float(body.position.y).is_greater(0.90)
	await _frames(64)
	assert_float(body.position.z).is_less_equal(half_z - 0.11 - 0.02 + 0.004)
	assert_float(body.position.y).is_less(0.84)
	assert_float(body.position.x).is_equal_approx(0.2, 0.01)
	assert_array(_contacts).contains(["sponge/table/oob_return"])
	assert_array(_resets).not_contains(["sponge/fall_reset"])


func test_drag_target_allows_overhang_and_ordinary_release_slides_back_without_hard_reset() -> void:
	await _setup(["sponge"])
	var body := _table.body_for("sponge")
	var half_z := DuelTabletopController.HALF.z
	_pick(body)
	_drag(1.2)
	await _frames(55)
	assert_float(body.position.z).is_equal_approx(
		half_z - 0.075 - 0.02 + DuelTabletopController.OVERHANG,
		0.005,
	)
	assert_float(body.position.y).is_equal_approx(0.78 + 0.045 + 0.10, 0.005)
	_up(DuelDropZone.CONFIRM - 0.01)
	assert_array(_confirmed).is_empty()
	assert_array(_resets).is_equal(["sponge/init", "sponge/oob_return"])
	await _frames(55)
	assert_float(body.position.z).is_less_equal(half_z - 0.075 - 0.02 + 0.004)
	assert_array(_resets).is_equal(["sponge/init", "sponge/oob_return"])


func test_repeated_rotation_events_cannot_accelerate_horizontal_drag_between_steps() -> void:
	await _setup(["sponge"])
	var body := _table.body_for("sponge")
	_pick(body)
	_drag(0.75)
	body.linear_velocity = Vector3.ZERO
	for i: int in 5:
		_table.apply_rotation(Quaternion(Vector3.UP, 0.02), Vector3.UP, "outer")
	await get_tree().create_timer(0.0, true, true).timeout
	var speed := Vector2(body.linear_velocity.x, body.linear_velocity.z).length()
	assert_float(speed).is_equal_approx(DuelTabletopController.PUSH_FORCE * DT / 0.06, 0.0001)


func test_falling_held_prop_only_emits_one_reset_and_cannot_be_confirmed() -> void:
	await _setup(["sponge"])
	var body := _table.body_for("sponge")
	_pick(body)
	body.position = Vector3(0.4, 0.57, 0.88)
	await get_tree().create_timer(0.0, true, true).timeout
	assert_array(_resets).is_equal(["sponge/init", "sponge/fall_reset"])
	assert_bool(_table.handle_input(_touch(_pixel(0.95), false), _camera)).is_false()
	assert_array(_confirmed).is_empty()


func test_true_fall_hard_resets_at_original_slot_and_clears_velocities() -> void:
	await _setup(["sponge"])
	var body := _table.body_for("sponge")
	body.position = Vector3(0.8, 0.581, 0.8)
	await get_tree().create_timer(0.0, true, true).timeout
	assert_int(_resets.size()).is_equal(1)
	await _frames(1)
	body.position.y = 0.579
	body.quaternion = Quaternion(Vector3.RIGHT, PI * 0.5)
	body.linear_velocity = Vector3.DOWN * 2
	body.angular_velocity = Vector3.ONE
	await get_tree().create_timer(0.0, true, true).timeout
	assert_vector(body.linear_velocity).is_equal(Vector3.ZERO)
	assert_vector(body.angular_velocity).is_equal(Vector3.ZERO)
	var slot0 := DuelTabletopController.slot(0)
	assert_bool(body.position.is_equal_approx(slot0 + Vector3.UP * 0.075)).is_true()
	assert_array(_resets).is_equal(["sponge/init", "sponge/fall_reset"])
	await _frames(6)
	assert_array(_contacts).contains(["sponge/table/fall_reset"])


func test_untouched_compounds_settle_then_report_gravity_without_phantom_impacts() -> void:
	var heard := _monitor_table_sounds()
	var ids := ["piggy_bank", "poop_plush", "microphone"]
	await _setup(ids)
	await _frames(180)
	for id: String in ids:
		assert_array(_contacts).contains([id + "/table/init"])
	assert_array(heard).is_empty()
	_peaks.clear()
	await _frames(180)
	for id: String in ids:
		var peak: float = _peaks.get(id + "/table/real", 0.0)
		assert_float(peak).is_greater(0.0)
	assert_array(heard).is_empty()


func test_tilted_cancel_and_fall_cover_late_tip_over_without_real_impacts() -> void:
	var heard := _monitor_table_sounds()
	var ids := ["microphone", "piggy_bank", "poop_plush", "book", "stapler"]
	await _setup(ids)
	var tilt := Quaternion.from_euler(Vector3(0.75, 0.2, 0.5))
	for id: String in ids:
		var body := _table.body_for(id)
		_pick(body)
		body.quaternion = tilt
		_up(0.9)
		assert_bool(_table.cancel_confirmation()).is_true()
	for reason: String in ["cancel_reset", "fall_reset"]:
		if reason == "fall_reset":
			for id: String in ids:
				var body := _table.body_for(id)
				body.quaternion = tilt
				body.position.y = 0.56
		_peaks.clear()
		await _frames(180)
		for id: String in ids:
			assert_array(_resets).contains([id + "/" + reason])
			assert_float(_peaks.get(id + "/table/" + reason, 0.0)).is_greater(0.0)
		assert_array(heard).is_empty()


func test_pickup_immediately_arms_a_real_compound_drop_during_reset_grace() -> void:
	await _setup(["piggy_bank"])
	var body := _table.body_for("piggy_bank")
	_pick(body)
	_up(0.9)
	assert_bool(_table.cancel_confirmation()).is_true()
	await _frames(2)
	_pick(body)
	await _frames(12)
	_up(0.55)
	_peaks.clear()
	var falling := false
	for frame: int in 22:
		await get_tree().physics_frame
		falling = falling or body.linear_velocity.y < 0.0
	assert_bool(falling).is_true()
	assert_float(_peaks.get("piggy_bank/table/real", 0.0)).is_greater(0.0)


func test_jolt_table_and_rail_emit_impulse_sources_and_exclude_item_collisions() -> void:
	await _setup(["sponge", "soap"])
	await _frames(15)
	assert_array(_contacts).contains(["sponge/table/init"])
	var first := _table.body_for("sponge")
	var second := _table.body_for("soap")
	first.position = Vector3(-0.12, 1.6, 0)
	second.position = Vector3(0.12, 1.6, 0)
	first.linear_velocity = Vector3.RIGHT * 2
	second.linear_velocity = Vector3.LEFT * 2
	await _frames(1)
	_contacts.clear()
	await _frames(5)
	assert_float(first.linear_velocity.x).is_less(1.0)
	assert_array(_contacts).is_empty()
	first.position = Vector3(DuelTabletopController.HALF.x - 0.15, 0.83, 0.2)
	first.linear_velocity = Vector3.RIGHT * 2
	await _frames(10)
	assert_array(_contacts).contains(["sponge/rail/real", "sponge/table/init"])
	_pick(first)
	await _frames(10)
	_up(0.5)
	await _frames(15)
	assert_array(_contacts).contains(["sponge/rail/real", "sponge/table/real"])
	_pick(first)
	_up(0.9)
	assert_bool(_table.cancel_confirmation()).is_true()
	await _frames(8)
	assert_array(_contacts).contains(["sponge/table/cancel_reset"])


func test_used_item_keeps_original_slot_and_match_result_without_a_pickable_body() -> void:
	var duel := _match()
	var initial: PackedStringArray = duel.snapshot().player_remaining
	var id := initial[2]
	duel.pick_up(id)
	duel.drag(true)
	duel.drop()
	duel.confirm()
	duel.advance_tabletop(10.0)
	duel.advance()
	duel.release()
	duel.settle(31.24, 31.10)
	duel.advance()
	var snapshot := duel.snapshot()
	_table.setup(
		snapshot.attempt,
		initial,
		snapshot.player_remaining,
		snapshot.history,
		_spec_model,
	)
	await _frames(2)
	var display := _table.used_display(id)
	assert_object(display).is_not_null()
	assert_float(display.position.x).is_equal_approx(DuelTabletopController.slot(2).x, 0.0001)
	assert_float(display.get_meta("remaining")).is_equal_approx(3.76, 0.0001)
	assert_int(display.get_meta("display_precision")).is_equal(2)
	assert_object(_table.body_for(id)).is_null()
	var touch := _touch(_camera.unproject_position(display.global_position), true)
	assert_bool(_table.handle_input(touch, _camera)).is_false()
	assert_str(_table.selected).is_empty()


func test_private_handling_does_not_change_public_snapshot_or_opponent_placement() -> void:
	var duel := _match()
	var control := _match()
	var initial: PackedStringArray = duel.snapshot().player_remaining
	await _setup(Array(initial))
	_table.pickup.connect(duel.pick_up)
	_table.dropped.connect(
		func(_id: String) -> void:
			duel.drag(false)
			duel.drop(),
	)
	_table.drag_confirm.connect(
		func(_id: String, q: Quaternion) -> void:
			duel.drag(true)
			duel.drop(q),
	)
	_pick(_table.body_for(initial[1]))
	_drag(0.91)
	_table.apply_rotation(Quaternion(Vector3.UP, 0.23), Vector3.UP, "outer")
	_table.end_rotation(false)
	assert_dict(duel.snapshot()).is_equal(control.snapshot())
	_up(0.52)
	assert_dict(duel.snapshot()).is_equal(control.snapshot())
	_pick(_table.body_for(initial[0]))
	_up(0.9)
	control.pick_up(initial[0])
	control.drag(true)
	control.drop()
	for game: DuelMatch in [duel, control]:
		game.confirm()
		game.advance_tabletop(10.0)
	assert_str(duel.placement().ai_item).is_equal(control.placement().ai_item)
	assert_str(duel.placement().ai_fixture_id).is_equal(control.placement().ai_fixture_id)


func test_quick_flick_drag_and_release_slides_item_across_table() -> void:
	await _setup(["mug"])
	var body := _table.body_for("mug")
	body.position = Vector3(-0.30, DuelTabletopController.TOP + body.half().y, 0.0)
	body.linear_velocity = Vector3.ZERO
	await _frames(2)
	_pick(body)
	var start := body.global_position
	for step: int in range(1, 6):
		await _frames(1)
		var world_target := start + Vector3(step * 0.05, 0.0, 0.0)
		var event := InputEventScreenDrag.new()
		event.index = 2
		event.position = _camera.unproject_position(world_target)
		assert_bool(_table.handle_input(event, _camera)).is_true()
	var end_pixel := _camera.unproject_position(start + Vector3(0.25, 0.0, 0.0))
	assert_bool(_table.handle_input(_touch(end_pixel, false), _camera)).is_true()
	var release_speed := Vector2(body.linear_velocity.x, body.linear_velocity.z).length()
	assert_float(release_speed).is_greater_equal(2.0)
	var released_pos := body.position
	await _frames(25)
	var moved := body.position - released_pos
	var slide := Vector2(moved.x, moved.z).length()
	assert_float(slide).is_greater_equal(0.35)
	assert_array(_resets).not_contains(["mug/fall_reset"])
	# 拖动后停顿再松手不应产生明显甩飞速度。
	body.position = Vector3(-0.20, DuelTabletopController.TOP + body.half().y, 0.0)
	body.linear_velocity = Vector3.ZERO
	await _frames(2)
	_pick(body)
	var pause_start := body.global_position
	for step: int in range(1, 5):
		await _frames(1)
		var world_target := pause_start + Vector3(step * 0.04, 0.0, 0.0)
		var event := InputEventScreenDrag.new()
		event.index = 2
		event.position = _camera.unproject_position(world_target)
		assert_bool(_table.handle_input(event, _camera)).is_true()
	await _frames(8)
	var pause_pixel := _camera.unproject_position(pause_start + Vector3(0.16, 0.0, 0.0))
	assert_bool(_table.handle_input(_touch(pause_pixel, false), _camera)).is_true()
	var calm_speed := Vector2(body.linear_velocity.x, body.linear_velocity.z).length()
	assert_float(calm_speed).is_less(0.35)


func test_staggered_two_row_slots_sit_before_start_line_with_clear_spacing() -> void:
	var row0_x := []
	var row1_x := []
	for i: int in 6:
		var pos := DuelTabletopController.slot(i)
		assert_float(pos.y).is_equal_approx(DuelTabletopController.TOP, 0.0001)
		assert_float(pos.z).is_greater(DuelTabletopController.START_LINE_Z + 0.18)
		assert_float(pos.z).is_less(DuelTabletopController.HALF.z - 0.28)
		assert_float(absf(pos.x)).is_less_equal(DuelTabletopController.HALF.x - 0.30)
		if i < 3:
			row0_x.append(pos.x)
		else:
			row1_x.append(pos.x)
	assert_float(DuelTabletopController.slot(3).z).is_greater(
		DuelTabletopController.slot(0).z + 0.24
	)
	assert_float(DuelTabletopController.RAMP_LENGTH).is_greater(1.0)
	var center0 := (float(row0_x[0]) + float(row0_x[1]) + float(row0_x[2])) / 3.0
	var center1 := (float(row1_x[0]) + float(row1_x[1]) + float(row1_x[2])) / 3.0
	assert_float(absf(center0 - center1)).is_greater_equal(0.10)
	assert_float(DuelTabletopController.RAMP_ANGLE_DEG).is_equal(25.0)


func test_quiet_release_just_across_the_line_starts_each_item_down_the_ramp() -> void:
	# 独立摆放，避免其他选手撞击或推着待测物品过线。
	var tables: Array[DuelTabletopController] = []
	for id: String in DuelItems.DISPLAY_IDS:
		var table := auto_free(DuelTabletopController.new()) as DuelTabletopController
		table.position.x = tables.size() * 3.0
		add_child(table)
		var ids := PackedStringArray([id])
		table.setup(1, ids, ids, [], DuelItemModel.create)
		table.tabletop_reset.connect(
			func(item: String, reason: String) -> void:
				_resets.append(item + "/" + reason),
		)
		tables.append(table)
	await _frames(8)
	var drops: Array[Vector2] = []
	var z := DuelTabletopController.START_LINE_Z - 0.02
	for i: int in tables.size():
		var table := tables[i]
		_camera.position.x = table.position.x
		var body := table.body_for(DuelItems.DISPLAY_IDS[i])
		var pickup := _camera.unproject_position(body.global_position)
		assert_bool(table.handle_input(_touch(pickup, true), _camera)).is_true()
		var drag := InputEventScreenDrag.new()
		drag.index = 2
		drag.position = _camera.unproject_position(
			table.to_global(Vector3(0, DuelTabletopController.surface_y(z), z))
		)
		drops.append(drag.position)
		assert_bool(table.handle_input(drag, _camera)).is_true()
	await _frames(105)
	var starts: Array[float] = []
	for i: int in tables.size():
		var table := tables[i]
		_camera.position.x = table.position.x
		var body := table.body_for(DuelItems.DISPLAY_IDS[i])
		starts.append(body.position.z)
		assert_bool(table.handle_input(_touch(drops[i], false), _camera)).is_true()
		assert_float(absf(body.linear_velocity.z)).is_less(0.03)
	await _frames(90)
	for i: int in tables.size():
		var id: String = DuelItems.DISPLAY_IDS[i]
		var body := tables[i].body_for(id)
		assert_float(starts[i] - body.position.z) \
				.override_failure_message("%s 在坡口松手后没有下行一格" % id) \
				.is_greater(DuelTrack.UNIT)
		assert_float(body.position.z).is_greater_equal(-DuelTabletopController.HALF.z)
	assert_array(_resets).is_empty()


func test_trial_ramp_slides_item_downhill_without_fall_reset_or_auto_return() -> void:
	await _setup(["soap", "rubber_ball"])
	# 试滑坡的低摩擦只作用于选物桌，正式甲板保留原有抓地力。
	var ramp_surface: StaticBody3D
	for child: Node in _table.get_children():
		if child is StaticBody3D and child.rotation.x < -0.1:
			ramp_surface = child as StaticBody3D
			break
	assert_object(ramp_surface).is_not_null()
	var deck := DuelPhysicsCatalog.track_surface("deck")
	assert_float(deck.x).is_equal_approx(1.0, 0.0001)
	assert_float(ramp_surface.physics_material_override.friction).is_equal_approx(0.38, 0.0001)
	assert_float(ramp_surface.physics_material_override.bounce).is_equal_approx(0.0, 0.0001)
	var ball := _table.body_for("rubber_ball")
	_pick(ball)
	var drop_world := Vector3(0.0, DuelTabletopController.surface_y(-0.10), -0.10)
	var drop_px := _camera.unproject_position(drop_world)
	var drag_ev := InputEventScreenDrag.new()
	drag_ev.index = 2
	drag_ev.position = drop_px
	assert_bool(_table.handle_input(drag_ev, _camera)).is_true()
	await _frames(24)
	assert_bool(_table.handle_input(_touch(drop_px, false), _camera)).is_true()
	var z_at_release := ball.position.z
	await _frames(90)
	assert_float(ball.position.z).is_less(z_at_release - 0.25)
	assert_float(ball.position.y).is_less(DuelTabletopController.TOP)
	assert_float(ball.position.z).is_greater_equal(-DuelTabletopController.HALF.z)
	assert_array(_resets).not_contains(["rubber_ball/fall_reset"])
	assert_array(_confirmed).is_empty()
	await _frames(30)
	assert_float(ball.position.z).is_less(DuelTabletopController.START_LINE_Z)
	assert_array(_resets).not_contains(["rubber_ball/fall_reset"])


func test_preset_holds_pose_without_accumulation_and_restores_after_trial_ramp() -> void:
	await _setup(["mug", "balloon"])
	var mug := _table.body_for("mug")
	var mug_px := _camera.unproject_position(mug.global_position)
	# 轻点选中并离手即悬起保持，随后套用前倾预设：立即生效、不叠加、不自旋、保持选中与目标姿态。
	assert_bool(_table.handle_input(_touch(mug_px, true), _camera)).is_true()
	assert_bool(_table.handle_input(_touch(mug_px, false), _camera)).is_true()
	assert_str(_table.selected).is_equal("mug")
	await _frames(15)
	assert_float(mug.position.y).is_greater(DuelTabletopController.TOP + mug.half().y + 0.04)
	var front_q := DuelPosePresets.orientation("mug", "front", DuelPosePresets.View.TABLETOP)
	assert_bool(_table.apply_preset(front_q, true)).is_true()
	assert_bool(_table.selected_orientation().is_equal_approx(front_q)).is_true()
	assert_bool(mug.global_basis.is_equal_approx(Basis(front_q))).is_true()
	assert_vector(mug.angular_velocity).is_equal(Vector3.ZERO)
	# 重复点选同一预设不叠加。
	assert_bool(_table.apply_preset(front_q, true)).is_true()
	assert_bool(mug.global_basis.is_equal_approx(Basis(front_q))).is_true()
	await _frames(20)
	assert_str(_table.selected).is_equal("mug")
	assert_bool(mug.global_basis.is_equal_approx(Basis(front_q))).is_true()
	assert_vector(mug.angular_velocity).is_equal(Vector3.ZERO)
	# 拖到试滑坡松手，物品自由下滑；在试滑坡上轻点拾起并松手，恢复记住的姿态并保持悬起。
	_pick(mug)
	var ramp_px := _camera.unproject_position(
		Vector3(0.0, DuelTabletopController.surface_y(-0.15), -0.15)
	)
	var drag_ramp := InputEventScreenDrag.new()
	drag_ramp.index = 2
	drag_ramp.position = ramp_px
	assert_bool(_table.handle_input(drag_ramp, _camera)).is_true()
	await _frames(20)
	assert_bool(_table.handle_input(_touch(ramp_px, false), _camera)).is_true()
	await _frames(45)
	assert_float(mug.position.z).is_less(DuelTabletopController.START_LINE_Z)
	var after_slide_px := _camera.unproject_position(mug.global_position)
	assert_bool(_table.handle_input(_touch(after_slide_px, true), _camera)).is_true()
	assert_bool(_table.handle_input(_touch(after_slide_px, false), _camera)).is_true()
	assert_bool(mug.global_basis.is_equal_approx(Basis(front_q))).is_true()
	await _frames(15)
	assert_bool(mug.global_basis.is_equal_approx(Basis(front_q))).is_true()
	# 点选原样立即复位为单位四元数。
	assert_bool(_table.apply_preset(Quaternion.IDENTITY, true)).is_true()
	assert_bool(mug.global_basis.is_equal_approx(Basis.IDENTITY)).is_true()
	_pick(mug)
	_drag(0.92)
	_up(DuelDropZone.CONFIRM)
	assert_int(_confirmed.size()).is_equal(1)
	assert_bool(_confirmed[0].is_equal_approx(Quaternion.IDENTITY)).is_true()


func test_drag_zone_and_hover_distinguish_table_ramp_and_confirm_areas() -> void:
	await _setup(["soap"])
	var zones: Array[String] = []
	_table.drag_zone_changed.connect(zones.append)
	var soap := _table.body_for("soap")
	var soap_px := _camera.unproject_position(soap.global_position)
	assert_str(_table.hovered_item(_camera, soap_px)).is_equal("soap")
	_pick(soap)
	assert_str(_table.hovered_item(_camera, soap_px)).is_empty()
	var ramp_px := _camera.unproject_position(
		Vector3(0.0, DuelTabletopController.surface_y(-0.35), -0.35)
	)
	var drag_ramp := InputEventScreenDrag.new()
	drag_ramp.index = 2
	drag_ramp.position = ramp_px
	assert_bool(_table.handle_input(drag_ramp, _camera)).is_true()
	_drag(0.90)
	_up(0.50)
	assert_array(zones).is_equal(["table", "ramp", "confirm", ""])


func _monitor_table_sounds() -> Array[String]:
	var audio := auto_free(DuelAudioDirector.new()) as DuelAudioDirector
	add_child(audio)
	audio.sync_stage(DuelMatch.Phase.TABLETOP, 1, 1)
	_table.tabletop_reset.connect(audio.on_tabletop_reset)
	_table.tabletop_contact.connect(audio.on_tabletop_contact)
	var heard: Array[String] = []
	audio.sound_played.connect(heard.append.unbind(1))
	return heard


func _match() -> DuelMatch:
	var duel := DuelMatch.new(DuelItems.validated_fixture_ids(), 42)
	assert_bool(duel.start_match()).is_true()
	assert_bool(duel.advance()).is_true()
	return duel


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _spec_model(item: DuelItems.Item) -> Node3D:
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = item.dimensions
	visual.mesh = mesh
	visual.position = item.collision_bounds().get_center()
	return visual


func _setup(ids: Array = POOL) -> void:
	_table.setup(1, PackedStringArray(ids), PackedStringArray(ids), [], _spec_model)
	await _frames(2)


func _pick(body: DuelBody) -> void:
	var point := _camera.unproject_position(body.global_position)
	assert_bool(_table.handle_input(_touch(point, true), _camera)).is_true()
	assert_str(_table.held).is_equal(body.item.id)


func _pixel(ratio: float) -> Vector2:
	return get_viewport().get_visible_rect().size * Vector2(0.5, ratio)


func _drag(ratio: float) -> void:
	var event := InputEventScreenDrag.new()
	event.index = 2
	event.position = _pixel(ratio)
	assert_bool(_table.handle_input(event, _camera)).is_true()


func _up(ratio: float, canceled := false) -> void:
	var event := _touch(_pixel(ratio), false)
	event.canceled = canceled
	assert_bool(_table.handle_input(event, _camera)).is_true()


func _touch(point: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = 2
	event.position = point
	event.pressed = pressed
	return event
