extends GdUnitTestSuite


func test_twenty_seven_consecutive_steps_strictly_below_both_speed_limits() -> void:
	for boundary: Vector2 in [Vector2(0, 0.5), Vector2(1, 0)]:
		var stop := DuelRace.Stop.new()
		for step: int in 26:
			stop.advance(0.119, 0.499)
		stop.advance(0.12 if boundary.x else 0.0, boundary.y)
		for step: int in 26:
			stop.advance(0.0, 0.0)
		assert_bool(stop.settled).is_false()
		stop.advance(0.0, 0.0)
		assert_bool(stop.settled).is_true()
		assert_int(stop.elapsed).is_equal(54)
		stop.advance(1.0, 1.0)
		assert_int(stop.elapsed).is_equal(54)


func test_step_480_accelerates_damping_without_settling_a_moving_body() -> void:
	var stop := DuelRace.Stop.new()
	for step: int in 479:
		stop.advance(3.0, 2.0)
	assert_bool(stop.wrapping_up).is_false()
	stop.advance(3.0, 2.0)
	assert_bool(stop.wrapping_up).is_true()
	assert_bool(stop.settled).is_false()
	var normal := auto_free(DuelBody.new()) as DuelBody
	var slowing := auto_free(DuelBody.new()) as DuelBody
	for body: DuelBody in [normal, slowing]:
		body.assemble(DuelItems.get_item("rubber_ball"))
		body.linear_velocity = Vector3(1, -2, 3)
		body.angular_velocity = Vector3(0, 2, 0)
		body.apply_resistance(body == slowing, 1.0 / 60)
	var ratio := exp(-1.0 / 60.0 / 0.28)
	assert_float(slowing.linear_velocity.z / normal.linear_velocity.z).is_equal_approx(
		ratio,
		0.00001,
	)
	assert_float(slowing.angular_velocity.y / normal.angular_velocity.y).is_equal_approx(
		ratio,
		0.00001,
	)
	assert_float(slowing.linear_velocity.y).is_equal(normal.linear_velocity.y)


func test_match_launch_keeps_rotation_and_all_ai_fixture_inputs_until_same_step_release() -> void:
	var duel := DuelMatch.new(DuelItems.validated_fixture_ids(), 42)
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_bool(duel.start_match()).is_true()
	duel.advance()
	var rotation := Quaternion(Vector3.RIGHT, 0.67)
	duel.pick_up(duel.snapshot().player_remaining[0])
	duel.drag(true)
	duel.drop(rotation)
	duel.confirm()
	assert_bool(race.prepare(42, 1, duel.placement())).is_false()
	duel.advance_tabletop(10.0)
	var placement := duel.placement()
	var fixture := DuelItems.gameplay_fixture(placement.ai_item, placement.ai_fixture_id)
	assert_bool(race.prepare(42, 1, placement)).is_true()
	var ai := DuelTrack.placement(DuelItems.get_item(placement.ai_item), 1, fixture)
	assert_bool(race.telemetry(0).transform.basis.is_equal_approx(Basis(rotation))).is_true()
	assert_bool(race.telemetry(1).transform.is_equal_approx(ai)).is_true()
	duel.advance()
	assert_bool(duel.release()).is_true()
	await get_tree().physics_frame
	assert_vector(race.telemetry(0).velocity).is_equal(Vector3.ZERO)
	assert_vector(race.telemetry(1).velocity).is_equal(Vector3.ZERO)
	assert_bool(race.release()).is_true()
	assert_bool(race.release()).is_false()
	assert_bool(race.adjust(fixture)).is_false()
	await get_tree().physics_frame
	assert_float(race.telemetry(0).velocity.y).is_less(0.0)
	assert_float(race.telemetry(1).velocity.y).is_less(0.0)
	assert_float(race.telemetry(1).spin.dot(fixture.initial_angvel)).is_greater(0.0)
	assert_int(race.telemetry(0).contacts).is_zero()
	assert_int(race.telemetry(1).contacts).is_zero()
