extends GdUnitTestSuite


func test_first_round_retry_is_still_eight_seconds_and_later_rounds_are_five() -> void:
	var prep := _prep()
	var ticks: Array[int] = []
	var launches: Array[DuelItems.Fixture] = []
	prep.countdown_tick.connect(ticks.append)
	prep.release_locked.connect(launches.append)
	for attempt: int in range(1, 5):
		var round_number := maxi(1, attempt - 1)
		var seconds := 8 if attempt <= 2 else 5
		assert_bool(prep.begin(attempt, round_number, "mug", Quaternion.IDENTITY)).is_true()
		assert_int(prep.remaining_steps).is_equal(seconds * 60)
		_advance(prep, seconds * 60 - 1)
		assert_int(launches.size()).is_equal(attempt - 1)
		assert_array(ticks).is_equal(range(seconds - 1, 0, -1))
		prep.step()
		assert_int(launches.size()).is_equal(attempt)
		assert_vector(launches.back().initial_angvel).is_equal(Vector3.ZERO)
		assert_array(ticks).is_equal(range(seconds - 1, 0, -1))
		ticks.clear()
		assert_bool(prep.begin(attempt, round_number, "mug", Quaternion.IDENTITY)).is_false()


func test_flick_includes_ninth_step_and_caps_speed_but_expires_at_tenth() -> void:
	var prep := _prep()
	var axis := Vector3(0.3, -0.7, 0.4).normalized()
	for steps: int in [10, 9, 1]:
		prep.begin(steps, 2, "soap", Quaternion.IDENTITY)
		_advance(prep, 300 - steps)
		var delta := Quaternion(axis, 0.34)
		prep.apply_rotation(delta, axis * 34.0, "inner")
		prep.end_rotation(false)
		_advance(prep, steps)
		var pose := prep.pose()
		assert_bool(pose.quaternion.is_equal_approx(delta)).is_true()
		assert_float(pose.initial_angvel.length()).is_less_equal(7.0)
		var expected := Vector3.ZERO if steps == 10 else axis * 7.0
		assert_bool(pose.initial_angvel.is_equal_approx(expected)).is_true()


func test_flick_divides_by_longer_of_fixed_step_and_sample_duration() -> void:
	var prep := _prep()
	prep.begin(1, 2, "sponge", Quaternion.IDENTITY)
	_advance(prep, 299)
	prep.apply_rotation(Quaternion(Vector3.RIGHT, 0.05), Vector3.RIGHT * 10.0, "inner")
	prep.step()
	assert_float(prep.pose().initial_angvel.x).is_equal_approx(3.0, 0.00001)
	prep.begin(2, 2, "sponge", Quaternion.IDENTITY)
	_advance(prep, 299)
	for i: int in 2:
		prep.apply_rotation(Quaternion(Vector3.DOWN, 0.1), Vector3.DOWN * 2.0, "outer")
	prep.step()
	assert_float(prep.pose().initial_angvel.y).is_equal_approx(-2.0, 0.00001)


func test_cancel_discards_pending_delta_and_previous_sample_and_attempt_clears_both() -> void:
	var prep := _prep()
	var applied := Quaternion(Vector3.LEFT, 0.45)
	for attempt: int in [1, 2]:
		prep.begin(attempt, 2, "stapler", Quaternion.IDENTITY)
		_advance(prep, 298)
		prep.apply_rotation(applied, Vector3.LEFT * 3, "inner")
		prep.step()
		prep.apply_rotation(Quaternion(Vector3.UP, 0.25), Vector3.UP, "outer")
		if attempt == 1:
			prep.end_rotation(true)
		else:
			prep.notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
		prep.step()
		assert_bool(prep.orientation.is_equal_approx(applied)).is_true()
		assert_vector(prep.pose().initial_angvel).is_equal(Vector3.ZERO)
	prep.begin(3, 2, "book", Quaternion.IDENTITY)
	prep.apply_rotation(applied, Vector3.LEFT * 3, "inner")
	prep.set_attempt(4)
	prep.step()
	assert_bool(prep.begin(4, 2, "stapler", Quaternion.IDENTITY)).is_true()
	prep.step()
	assert_bool(prep.orientation == Quaternion.IDENTITY).is_true()


func test_zero_step_adjusts_then_unlocks_both_real_race_lanes_and_ignores_new_input() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var prep := _prep()
	var start := Quaternion(Vector3.RIGHT, 0.4)
	var player := DuelItems.Fixture.new("player")
	player.quaternion = start
	var ai := DuelItems.gameplay_fixture("soap", "soap_gp_2")
	assert_bool(race.prepare_pair(23, 1, "mug", player, "soap", ai.id)).is_true()
	var order: Array[String] = []
	prep.pose_changed.connect(
		func(pose: DuelItems.Fixture) -> void:
			order.append("adjust")
			assert_bool(race.adjust(pose)).is_true(),
	)
	prep.release_locked.connect(
		func(pose: DuelItems.Fixture) -> void:
			order.append("release")
			assert_bool(race.adjust(pose)).is_true()
			assert_bool(race.release()).is_true(),
	)
	prep.begin(1, 1, "mug", start)
	_advance(prep, 479)
	assert_int(race.state).is_equal(DuelRace.State.READY)
	order.clear()
	var delta := Quaternion(Vector3.UP, 0.3)
	prep.apply_rotation(delta, Vector3.UP * 5, "outer")
	prep.step()
	assert_array(order).is_equal(["adjust", "release"])
	assert_int(race.state).is_equal(DuelRace.State.QUEUED)
	var locked := prep.origin
	prep.place(Vector3.ONE * 20)
	prep.apply_rotation(delta, Vector3.UP * 6, "outer")
	prep.step()
	assert_array(order).is_equal(["adjust", "release"])
	assert_vector(prep.origin).is_equal(locked)
	assert_bool(prep.orientation.is_equal_approx(delta * start)).is_true()
	# 本步所有节点运行完后、Jolt 积分前读取两条赛道的投放初态。
	await get_tree().create_timer(0.0, true, true).timeout
	assert_int(race.state).is_equal(DuelRace.State.RUNNING)
	assert_vector(race.telemetry(0).velocity).is_equal(Vector3.ZERO)
	assert_vector(race.telemetry(1).velocity).is_equal(Vector3.ZERO)
	assert_float(race.telemetry(0).spin.y).is_equal_approx(5.0, 0.00001)
	assert_vector(race.telemetry(1).spin).is_equal(ai.initial_angvel)


func test_oriented_compounds_fit_actual_track_placement_in_all_three_axes() -> void:
	var prep := _prep()
	var attempt := 0
	for id: String in ["plunger", "stapler", "mug", "microphone", "piggy_bank", "balloon"]:
		var item := DuelItems.get_item(id)
		for angles: Vector3 in [Vector3(0.7, 0.4, 0.6), Vector3(0.37, 1.1, -0.42)]:
			attempt += 1
			var turn := Basis.from_euler(angles).get_rotation_quaternion()
			prep.begin(attempt, 2, id, turn)
			for side: float in [-1.0, 1.0]:
				prep.place(Vector3.ONE * 30.0 * side)
				var pose := prep.pose()
				var actual := DuelTrack.placement(item, 0, pose)
				assert_bool(actual.origin.is_equal_approx(prep.origin)).is_true()
				assert_bool(actual.basis.is_equal_approx(Basis(turn))).is_true()
				_assert_inside(item, actual)
			prep.apply_rotation(Quaternion(Vector3.RIGHT, 0.8), Vector3.RIGHT * 2, "inner")
			prep.step()
			_assert_inside(item, DuelTrack.placement(item, 0, prep.pose()))


func test_visual_envelope_and_exact_radial_projection_include_rotated_offsets() -> void:
	var item := DuelItems.get_item("mug")
	var bounds := AABB(Vector3(-0.18, -0.11, -0.09), Vector3(0.36, 0.22, 0.18))
	var prep := _prep()
	prep.begin(1, 2, item.id, Quaternion.IDENTITY, bounds)
	prep.place(Vector3.ONE * 100)
	var top := DuelTrack.placement(item, 0, prep.pose()).origin + bounds.end
	assert_float(top.x).is_equal_approx(-0.14, 0.00001)
	assert_float(top.y).is_equal_approx(0.499, 0.00001)
	assert_float(top.z).is_equal_approx(0.645, 0.00001)
	var pig := DuelItems.get_item("piggy_bank")
	var tilt := Basis.from_euler(Vector3(0.51, 0.37, 0.19))
	var tiny := AABB(-Vector3.ONE * 0.001, Vector3.ONE * 0.002)
	var half := DuelPrepController.half_extents(pig, tilt, tiny)
	var sampled := _collider_box(pig, Transform3D(tilt, Vector3.ZERO))
	var expected := sampled.position.abs().max(sampled.end.abs())
	assert_float((half - expected).length()).is_less(0.00002)


func _prep() -> DuelPrepController:
	var prep := auto_free(DuelPrepController.new()) as DuelPrepController
	add_child(prep)
	return prep


func _advance(prep: DuelPrepController, steps: int) -> void:
	for i: int in steps:
		prep.step()


func _assert_inside(item: DuelItems.Item, placement: Transform3D) -> void:
	var box := _collider_box(item, placement)
	var lower := Vector3(-1.36, 0.016, 0.035)
	var upper := Vector3(-0.14, 0.499, 0.645)
	for i: int in 3:
		assert_float(box.position[i]).is_greater_equal(lower[i] - 0.00001)
		assert_float(box.end[i]).is_less_equal(upper[i] + 0.00001)


# 独立采样两个端面的圆周检验投影，避免用实现中的公式推导期望值。
func _collider_box(item: DuelItems.Item, placement: Transform3D) -> AABB:
	var box := AABB(placement.origin, Vector3.ZERO)
	for part: DuelItems.Collider in item.colliders:
		var frame := placement * part.local_transform()
		var half := part.half_extents
		match part.shape:
			"cuboid":
				box = box.merge(frame * AABB(-half, half * 2))
			"ball":
				box = box.merge(AABB(frame.origin - half, half * 2))
			"cylinder":
				for i: int in 256:
					var radial := Vector2.from_angle(TAU * i / 256.0) * half.x
					box = box.expand(frame * Vector3(radial.x, half.y, radial.y))
					box = box.expand(frame * Vector3(radial.x, -half.y, radial.y))
	return box
