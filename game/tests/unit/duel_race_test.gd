extends GdUnitTestSuite

const PHYSICS_LAB := preload("res://playtests/physics_lab_playtest.gd")


func test_hotdog_slide_and_inverted_launches_settle_and_score_valid_parts() -> void:
	# 使用与实验室一样独立的物理空间，隔离其他场景的刚体注册顺序。
	var world := auto_free(SubViewport.new()) as SubViewport
	world.own_world_3d = true
	add_child(world)
	var race := auto_free(DuelRace.new()) as DuelRace
	world.add_child(race)
	var spec := DuelAssembly.spec_for(DuelItems.get_item("hotdog"))
	var launches: Array[Dictionary] = PHYSICS_LAB.hotdog_launches()
	assert_bool(race.prepare_assemblies([spec, spec], launches, "lab")).is_true()
	var max_gaps := [0.0, 0.0]
	var first_speeds := [0.0, 0.0]
	var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
	var gravity_step := Vector3.DOWN * gravity * DuelRace.STEP
	var on_step := func(step: int, lanes: Array[Dictionary]) -> void:
		for lane: int in 2:
			var bodies := race.lane_bodies(lane)
			var gap := bodies[0].position.distance_to(bodies[1].position)
			max_gaps[lane] = maxf(max_gaps[lane], gap)
			if step == 0:
				assert_int(lanes[lane].contacts).is_zero()
				assert_float(gap).is_equal_approx(0.0155, 0.000001)
			if step <= 1:
				# Jolt 可在正间隙上预报接触，首步的速度变化应只来自重力。
				assert_bool(lanes[lane].anomaly).is_false()
				assert_float(lanes[lane].impact_speed).is_zero()
				for body: DuelBody in bodies:
					first_speeds[lane] = maxf(first_speeds[lane], body.linear_velocity.length())
					var expected: Vector3 = launches[lane].velocity + gravity_step * step
					assert_bool(body.linear_velocity.is_equal_approx(expected)).is_true()
					assert_vector(body.angular_velocity).is_equal(Vector3.ZERO)
	race.sampled.connect(on_step)
	assert_bool(race.release()).is_true()
	for tick: int in 900:
		await get_tree().physics_frame
		if race.state != DuelRace.State.RUNNING and race.state != DuelRace.State.QUEUED:
			break
	race.sampled.disconnect(on_step)
	assert_dict(race.first_anomaly()).is_empty()
	assert_int(race.state).is_equal(DuelRace.State.FINISHED)
	for lane: int in 2:
		var final := race.telemetry(lane)
		var bodies := race.lane_bodies(lane)
		var gap := bodies[0].position.distance_to(bodies[1].position)
		var bun := DuelTrack.score(bodies[0].position)
		var sausage := DuelTrack.score(bodies[1].position)
		print(
			"hotdog %d v=%.6f max=%.6f gap=%.6f bun=%.6f sausage=%.6f %s s=%.6f n=%d"
			% [
				lane,
				first_speeds[lane],
				max_gaps[lane],
				gap,
				bun,
				sausage,
				final.leading_part_id,
				final.s,
				race.launch_record().stop_steps[lane],
			]
		)
		assert_int(final.valid_part_count).is_equal(2)
		assert_bool(final.settled).is_true()
		assert_float(final.s).is_equal(maxf(bun, sausage))
		assert_str(final.leading_part_id).is_equal("bun" if bun >= sausage else "sausage")
		for body: DuelBody in bodies:
			assert_bool(body.freeze).is_true()
		if lane == 0:
			assert_float(bodies[0].position.z).is_greater(launches[lane].transform.origin.z)
			assert_float(max_gaps[lane]).is_less(DuelItems.get_item("hotdog").dimensions.z * 0.5)
		else:
			# 拱底面包在反扣分离后会随斜坡继续翻滚，故既校验过程分离超过整件长度，也校验停稳后未重新归槽。
			assert_float(max_gaps[lane]).is_greater(DuelItems.get_item("hotdog").dimensions.x)
			assert_float(gap).is_greater(DuelItems.get_item("hotdog").dimensions.z * 0.5)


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


func test_aggregate_stop_requires_all_parts_quiet_and_ignores_sleep_or_timeout() -> void:
	var stop := DuelRace.Stop.new()
	for step: int in 480:
		stop.advance_parts(PackedFloat64Array([0.0, 0.12]), PackedFloat64Array([0.0, 0.0]))
	assert_bool(stop.wrapping_up).is_true()
	assert_bool(stop.settled).is_false()
	assert_int(stop.quiet).is_zero()
	for step: int in 26:
		stop.advance_parts(PackedFloat64Array([0.05, 0.119]), PackedFloat64Array([0.2, 0.499]))
	assert_int(stop.quiet).is_equal(26)
	assert_bool(stop.settled).is_false()
	# 任一部件在第 27 步恢复运动，连续静默计数必须归零重计。
	stop.advance_parts(PackedFloat64Array([0.0, 0.0]), PackedFloat64Array([0.0, 0.5]))
	assert_int(stop.quiet).is_zero()
	assert_bool(stop.settled).is_false()
	# 非有限速度不能被判为静默。
	stop.advance_parts(PackedFloat64Array([0.0, NAN]), PackedFloat64Array([0.0, 0.0]))
	assert_int(stop.quiet).is_zero()
	for step: int in 26:
		stop.advance_parts(PackedFloat64Array([0.01, 0.02]), PackedFloat64Array([0.01, 0.02]))
	assert_bool(stop.settled).is_false()
	stop.advance_parts(PackedFloat64Array([0.01, 0.02]), PackedFloat64Array([0.01, 0.02]))
	assert_bool(stop.settled).is_true()
	# 实机双部件：所有刚体均禁用睡眠，手动置 sleeping 不触发提前判停，且第 480 步全组施加加速阻尼。
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var spec := DuelAssembly.synthetic_overtake()
	var launch := DuelAssembly.synthetic_launch(
		spec,
		0,
		Vector3(0.0, -DuelTrack.DROP + 0.12, 4.0),
		Vector3.ZERO,
		Vector3.ZERO,
		{ "near_foam": Vector3.ZERO, "far_ball": Vector3(0.0, 0.0, 0.6) },
	)
	assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
	var bodies := race.lane_bodies(0)
	assert_int(bodies.size()).is_equal(2)
	for body: DuelBody in bodies:
		assert_bool(body.can_sleep).is_false()
	assert_bool(race.release()).is_true()
	await get_tree().physics_frame
	bodies[0].sleeping = true
	await get_tree().physics_frame
	assert_bool(race.telemetry(0).settled).is_false()
	# 直接检验两部件在同一 wrapping_up 步均接受全组加速阻尼与弹性清零。
	var before_z := [2.0, 3.0]
	for idx: int in 2:
		bodies[idx].linear_velocity = Vector3(0.0, 0.0, before_z[idx])
		bodies[idx].angular_velocity = Vector3(0.0, 2.0, 0.0)
		bodies[idx].apply_resistance(true, DuelRace.STEP)
		assert_float(bodies[idx].physics_material_override.bounce).is_zero()
		assert_float(bodies[idx].linear_velocity.z).is_less(before_z[idx] * 0.96)


func test_synthetic_two_part_near_stop_overtake_and_latched_telemetry() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var blue := DuelAssembly.synthetic_overtake()
	var orange := DuelAssembly.spec_for(DuelItems.get_item("sponge"))
	var launches: Array[Dictionary] = [
		DuelAssembly.synthetic_launch(blue, 0, Vector3(0.0, 0.16, 0.34)),
		DuelAssembly.synthetic_launch(orange, 1, Vector3(0.0, 0.16, 0.34)),
	]
	assert_bool(race.prepare_assemblies([blue, orange], launches, "synthetic_overtake")).is_true()
	assert_str(race.telemetry(0).leading_part_id).is_equal("near_foam")
	var bodies := race.lane_bodies(0)
	var obs := { "near_quiet": 0, "near_stopped": false, "saw_overtake": false }
	var records: Array[Dictionary] = []
	var on_sample := func(_step: int, lanes: Array[Dictionary]) -> void:
		if not lanes[0].settled:
			if (
				bodies[0].linear_velocity.length() < DuelRace.QUIET_LINEAR
				and bodies[0].angular_velocity.length() < DuelRace.QUIET_ANGULAR
			):
				obs.near_quiet += 1
				if obs.near_quiet >= DuelRace.QUIET_STEPS:
					obs.near_stopped = true
			else:
				obs.near_quiet = 0
		if lanes[0].leading_part_id == "far_ball":
			obs.saw_overtake = true
	race.sampled.connect(on_sample)
	race.finished.connect(
		func(rec: Dictionary) -> void:
			records.append(rec),
	)
	assert_bool(race.release()).is_true()
	for tick: int in 900:
		await get_tree().physics_frame
		if not records.is_empty():
			break
	race.sampled.disconnect(on_sample)
	assert_int(records.size()).is_equal(1)
	assert_bool(obs.near_stopped).is_true()
	assert_bool(obs.saw_overtake).is_true()
	var final0: Dictionary = records[0].final[0]
	var latched0 := race.telemetry(0)
	assert_dict(latched0).is_equal(final0)
	assert_str(final0.leading_part_id).is_equal("far_ball")
	assert_bool(final0.anomaly).is_false()
	assert_int(final0.valid_part_count).is_equal(2)
	assert_float(final0.s).is_equal(DuelTrack.score(final0.anchor_world))
	assert_float(final0.bounds_world.size.z).is_greater(0.5)
	for body: DuelBody in bodies:
		assert_bool(body.freeze).is_true()
		assert_vector(body.linear_velocity).is_equal(Vector3.ZERO)
		assert_vector(body.angular_velocity).is_equal(Vector3.ZERO)
	# 停稳后即使外部扰动底层刚体位姿，锁存读数仍保持冻结瞬间真值不变。
	bodies[1].position += Vector3(0.0, 0.0, -1.0)
	assert_dict(race.telemetry(0)).is_equal(final0)


func test_synthetic_two_part_wall_rebound_retains_wall_hit_and_scores_farthest_valid_part() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var spec := DuelAssembly.synthetic_wall_rebound()
	var launch := DuelAssembly.synthetic_launch(
		spec,
		0,
		Vector3(0.0, -DuelTrack.DROP + 0.08, 7.2),
		Vector3.ZERO,
		Vector3.ZERO,
		{ "rebound_ball": Vector3(0.0, 0.0, 5.2), "anchor_block": Vector3(0.0, 0.0, 2.2) },
	)
	assert_bool(race.prepare_assemblies([spec], [launch], "synthetic_wall_rebound")).is_true()
	assert_str(race.telemetry(0).leading_part_id).is_equal("rebound_ball")
	var wall_events: Array[int] = []
	var records: Array[Dictionary] = []
	race.wall_bounce.connect(
		func(lane: int) -> void:
			wall_events.append(lane),
	)
	race.finished.connect(
		func(rec: Dictionary) -> void:
			records.append(rec),
	)
	assert_bool(race.release()).is_true()
	for tick: int in 900:
		await get_tree().physics_frame
		if not records.is_empty():
			break
	assert_int(records.size()).is_equal(1)
	assert_array(wall_events).is_equal([0])
	var final0: Dictionary = records[0].final[0]
	var bodies := race.lane_bodies(0)
	var max_part_s := maxf(bodies[0].telemetry().s, bodies[1].telemetry().s)
	assert_bool(final0.hit_wall).is_true()
	assert_int(records[0].wall_hit_steps[0]).is_greater(0)
	assert_str(final0.leading_part_id).is_equal("anchor_block")
	assert_bool(final0.anomaly).is_false()
	assert_int(final0.valid_part_count).is_equal(2)
	assert_float(final0.s).is_equal(max_part_s)
	assert_float(final0.s).is_equal(DuelTrack.score(final0.anchor_world))
	assert_dict(race.telemetry(0)).is_equal(final0)


func test_step_480_scheduler_applies_wrap_up_damping_to_all_parts() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var spec := DuelAssembly.synthetic_overtake()
	spec.parts[1].air_drag = Vector2(0.15, 0.15)
	var launch := DuelAssembly.synthetic_launch(spec, 0, Vector3(0.0, 0.16, 0.34))
	assert_bool(race.prepare_assemblies([spec], [launch], "synthetic_overtake")).is_true()
	var bodies := race.lane_bodies(0)
	assert_int(bodies.size()).is_equal(2)
	# 两部件初始弹性均严格大于 0（foam_plush=0.08, rubber_bouncy=0.80）。
	assert_float(bodies[0].physics_material_override.bounce).is_greater(0.0)
	assert_float(bodies[1].physics_material_override.bounce).is_greater(0.0)
	var obs := { "step_479_ok": false, "step_480_ok": false, "step_481_ok": false }
	var records: Array[Dictionary] = []
	var on_sample := func(step: int, lanes: Array[Dictionary]) -> void:
		var lane0 := lanes[0]
		if step == 479:
			obs.step_479_ok = (
				not lane0.wrapping_up and not lane0.settled
				and bodies[0].physics_material_override.bounce > 0.0
				and bodies[1].physics_material_override.bounce > 0.0
			)
		elif step == 480:
			obs.step_480_ok = lane0.wrapping_up and not lane0.settled
		elif step == 481:
			obs.step_481_ok = (
				lane0.wrapping_up and not lane0.settled
				and is_zero_approx(bodies[0].physics_material_override.bounce)
				and is_zero_approx(bodies[1].physics_material_override.bounce)
			)
	race.sampled.connect(on_sample)
	race.finished.connect(
		func(rec: Dictionary) -> void:
			records.append(rec),
	)
	assert_bool(race.release()).is_true()
	for tick: int in 900:
		await get_tree().physics_frame
		if not records.is_empty():
			break
	race.sampled.disconnect(on_sample)
	assert_bool(obs.step_479_ok).is_true()
	assert_bool(obs.step_480_ok).is_true()
	assert_bool(obs.step_481_ok).is_true()
	assert_int(records.size()).is_equal(1)
	assert_bool(records[0].wrapped_up[0]).is_true()
	assert_int(records[0].stop_steps[0]).is_greater(481)


func test_inflight_transient_enclosure_breach_aborts_and_recovers_after_clear() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var spec := DuelAssembly.synthetic_overtake()
	var launch := DuelAssembly.synthetic_launch(spec, 0, Vector3(0.0, 0.16, 0.34))
	assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
	var bodies := race.lane_bodies(0)
	var anomalies: Array[Dictionary] = []
	var records: Array[Dictionary] = []
	race.anomaly_detected.connect(
		func(diag: Dictionary) -> void:
			anomalies.append(diag),
	)
	race.finished.connect(
		func(rec: Dictionary) -> void:
			records.append(rec),
	)
	assert_bool(race.release()).is_true()
	for tick: int in 4:
		await get_tree().physics_frame
	# 第 4 步将副件移至圆弧下方（真实越壳），等 1 物理步后立刻移回合法内部位置。
	bodies[1].position = Vector3(-0.75, -2.5, 0.34)
	await get_tree().physics_frame
	bodies[1].position = Vector3(DuelTrack.CENTERS[0], -DuelTrack.DROP + 0.2, 4.0)
	for tick: int in 40:
		await get_tree().physics_frame
	assert_int(anomalies.size()).is_equal(1)
	assert_int(records.size()).is_zero()
	assert_int(race.state).is_equal(DuelRace.State.ABORTED)
	assert_int(anomalies[0].lane).is_equal(0)
	assert_int(anomalies[0].step).is_greater(0)
	assert_str(anomalies[0].part_id).is_equal("far_ball")
	assert_str(anomalies[0].reason).is_equal("outside_enclosure")
	assert_dict(race.first_anomaly()).is_equal(anomalies[0])
	assert_bool(race.telemetry(0).anomaly).is_true()
	assert_int(race.telemetry(0).valid_part_count).is_equal(1)
	# 清理后下一轮恢复正常释放与结算。
	race.clear()
	assert_int(race.state).is_equal(DuelRace.State.EMPTY)
	assert_dict(race.first_anomaly()).is_empty()
	assert_bool(race.prepare_baseline("sponge", "sponge")).is_true()
	assert_bool(race.release()).is_true()
	for tick: int in 600:
		await get_tree().physics_frame
		if not records.is_empty():
			break
	assert_int(records.size()).is_equal(1)
	assert_int(anomalies.size()).is_equal(1)
	assert_bool(records[0].final[0].anomaly).is_false()


func test_inflight_persistent_non_finite_velocity_aborts_immediately() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var spec := DuelAssembly.synthetic_overtake()
	var launch := DuelAssembly.synthetic_launch(spec, 0, Vector3(0.0, 0.16, 0.34))
	assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
	var bodies := race.lane_bodies(0)
	var anomalies: Array[Dictionary] = []
	var records: Array[Dictionary] = []
	race.anomaly_detected.connect(
		func(diag: Dictionary) -> void:
			anomalies.append(diag),
	)
	race.finished.connect(
		func(rec: Dictionary) -> void:
			records.append(rec),
	)
	assert_bool(race.release()).is_true()
	await get_tree().physics_frame
	bodies[0].linear_velocity = Vector3(NAN, 0.0, 0.0)
	for tick: int in 10:
		await get_tree().physics_frame
		if not anomalies.is_empty():
			break
	assert_int(anomalies.size()).is_equal(1)
	assert_int(records.size()).is_zero()
	assert_int(race.state).is_equal(DuelRace.State.ABORTED)
	assert_str(anomalies[0].part_id).is_equal("near_foam")
	assert_str(anomalies[0].reason).is_equal("non_finite")
	assert_bool(race.telemetry(0).anomaly).is_true()
	assert_int(race.telemetry(0).valid_part_count).is_equal(1)


func test_g4_enclosure_breach_and_non_finite_parts_diagnose_anomaly_without_fake_score() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var spec := DuelAssembly.synthetic_overtake()
	var launch := DuelAssembly.synthetic_launch(spec, 0, Vector3(0.0, -DuelTrack.DROP + 0.15, 4.0))
	assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
	var bodies := race.lane_bodies(0)
	# 1) 单个部件穿出封壳（弧下与上部侧封片外）：标记异常并记录诊断部件。
	bodies[1].position = Vector3(-0.75, -2.5, 0.34)
	var under_arc := race.telemetry(0)
	assert_bool(under_arc.anomaly).is_true()
	assert_int(under_arc.valid_part_count).is_equal(1)
	assert_str(under_arc.anomaly_parts[0].part_id).is_equal("far_ball")
	assert_str(under_arc.anomaly_parts[0].reason).is_equal("outside_enclosure")
	bodies[1].position = Vector3(-0.105, 0.6, 4.375)
	var partial := race.telemetry(0)
	assert_bool(partial.anomaly).is_true()
	assert_int(partial.valid_part_count).is_equal(1)
	assert_int(partial.anomaly_parts.size()).is_equal(1)
	assert_str(partial.anomaly_parts[0].part_id).is_equal("far_ball")
	assert_str(partial.anomaly_parts[0].reason).is_equal("outside_enclosure")
	# 2) 全部部件越过封壳：s 必须为 NAN，严禁伪造 0 或 35，也不产生正常出界胜负。
	bodies[0].position = Vector3(
		DuelTrack.CENTERS[0] - DuelTrack.WIDTH,
		-DuelTrack.DROP - 0.5,
		-0.3,
	)
	var total := race.telemetry(0)
	assert_bool(total.anomaly).is_true()
	assert_int(total.valid_part_count).is_zero()
	assert_str(total.leading_part_id).is_empty()
	assert_bool(is_nan(total.s)).is_true()
	assert_int(total.anomaly_parts.size()).is_equal(2)
	# 3) 非有限速度/位姿：诊断为 non_finite 且 s 为 NAN。
	bodies[0].position = Vector3(DuelTrack.CENTERS[0], -DuelTrack.DROP + 0.2, 4.0)
	bodies[0].linear_velocity = Vector3(NAN, 0.0, 0.0)
	bodies[1].position = Vector3(INF, 0.0, 0.0)
	var non_finite := race.telemetry(0)
	assert_bool(non_finite.anomaly).is_true()
	assert_int(non_finite.valid_part_count).is_zero()
	assert_bool(is_nan(non_finite.s)).is_true()
	assert_str(non_finite.anomaly_parts[0].reason).is_equal("non_finite")
	assert_str(non_finite.anomaly_parts[1].reason).is_equal("non_finite")


func test_inflight_off_center_plunger_start_triangle_breach_aborts() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_bool(race.prepare_baseline("plunger", "sponge")).is_true()
	var anomalies: Array[Dictionary] = []
	var records: Array[Dictionary] = []
	race.anomaly_detected.connect(
		func(diag: Dictionary) -> void:
			anomalies.append(diag),
	)
	race.finished.connect(
		func(rec: Dictionary) -> void:
			records.append(rec),
	)
	assert_bool(race.release()).is_true()
	await get_tree().physics_frame
	# 绕 Z 轴转 +90° 使局部质心 (0, -0.115, 0) 朝 +X 指向内腔，原点锚点穿出左侧起点三角封片 2 cm。
	var plunger := race.lane_bodies(0)[0]
	plunger.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(-1.395, 0.6, 0.5))
	plunger.linear_velocity = Vector3.ZERO
	plunger.angular_velocity = Vector3.ZERO
	for tick: int in 10:
		await get_tree().physics_frame
		if not anomalies.is_empty():
			break
	assert_int(anomalies.size()).is_equal(1)
	assert_int(records.size()).is_zero()
	assert_int(race.state).is_equal(DuelRace.State.ABORTED)
	assert_int(anomalies[0].lane).is_equal(0)
	assert_str(anomalies[0].part_id).is_equal("plunger")
	assert_str(anomalies[0].reason).is_equal("outside_enclosure")
	assert_bool(race.telemetry(0).anomaly).is_true()
	assert_bool(is_nan(race.telemetry(0).s)).is_true()


func test_inflight_off_center_plunger_arc_vertex_breach_aborts() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_bool(race.prepare_baseline("plunger", "sponge")).is_true()
	var anomalies: Array[Dictionary] = []
	var records: Array[Dictionary] = []
	race.anomaly_detected.connect(
		func(diag: Dictionary) -> void:
			anomalies.append(diag),
	)
	race.finished.connect(
		func(rec: Dictionary) -> void:
			records.append(rec),
	)
	assert_bool(race.release()).is_true()
	await get_tree().physics_frame
	# 绕 Z 轴转 +90° 使质心在内腔，锚点穿出 42° 圆弧实体侧墙上沿 5.319 mm（超 5 mm 容差）。
	var plunger := race.lane_bodies(0)[0]
	plunger.transform = Transform3D(
		Basis(Vector3.BACK, PI * 0.5),
		Vector3(-1.395, -1.05205262, 1.79895997),
	)
	plunger.linear_velocity = Vector3.ZERO
	plunger.angular_velocity = Vector3.ZERO
	for tick: int in 10:
		await get_tree().physics_frame
		if not anomalies.is_empty():
			break
	assert_int(anomalies.size()).is_equal(1)
	assert_int(records.size()).is_zero()
	assert_int(race.state).is_equal(DuelRace.State.ABORTED)
	assert_int(anomalies[0].lane).is_equal(0)
	assert_str(anomalies[0].part_id).is_equal("plunger")
	assert_str(anomalies[0].reason).is_equal("outside_enclosure")
	assert_bool(race.telemetry(0).anomaly).is_true()
	assert_bool(is_nan(race.telemetry(0).s)).is_true()


func test_stable_tie_break_prefers_earlier_part_order_on_equal_score() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var spec := DuelAssembly.synthetic_overtake()
	var launch := DuelAssembly.synthetic_launch(spec, 0, Vector3(0.0, -DuelTrack.DROP + 0.2, 4.0))
	launch["part_transforms"] = {
		"near_foam": Transform3D(
			Basis.IDENTITY,
			Vector3(DuelTrack.CENTERS[0] - 0.2, -DuelTrack.DROP + 0.2, 5.0),
		),
		"far_ball": Transform3D(
			Basis.IDENTITY,
			Vector3(DuelTrack.CENTERS[0] + 0.2, -DuelTrack.DROP + 0.2, 5.0),
		),
	}
	assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
	var data := race.telemetry(0)
	assert_str(data.leading_part_id).is_equal("near_foam")
	assert_float(data.s).is_equal(20.0)


func test_five_round_jointed_remount_tears_down_joints_before_bodies() -> void:
	var arena := auto_free(DuelArena.new()) as DuelArena
	add_child(arena)
	var race := arena.race
	await get_tree().process_frame
	var base_children := race.get_child_count()
	var base_bodies := race.find_children("*", "DuelBody", false, false).size()
	var base_joints := race.find_children("*", "Joint3D", false, false).size()
	assert_int(base_bodies).is_equal(2)
	assert_int(base_joints).is_zero()
	var base_signals := {
		"sampled": race.sampled.get_connections().size(),
		"finished": race.finished.get_connections().size(),
		"lane_settled": race.lane_settled.get_connections().size(),
		"wall_bounce": race.wall_bounce.get_connections().size(),
		"contact": race.contact.get_connections().size(),
		"motion": race.motion.get_connections().size(),
	}
	for round_idx: int in 5:
		var blue := DuelAssembly.synthetic_jointed()
		var orange := DuelAssembly.synthetic_jointed()
		var launches: Array[Dictionary] = [
			DuelAssembly.synthetic_launch(blue, 0, Vector3(0.0, 0.16, 0.34)),
			DuelAssembly.synthetic_launch(orange, 1, Vector3(0.0, 0.16, 0.34)),
		]
		var prepared := race.prepare_assemblies([blue, orange], launches, "synthetic_jointed")
		assert_bool(prepared).is_true()
		arena.show_assemblies([blue, orange])
		arena.start_race()
		var exit_order: Array[String] = []
		for lane: int in 2:
			assert_int(race.lane_bodies(lane).size()).is_equal(2)
			assert_int(race.lane_joints(lane).size()).is_equal(1)
			for joint: Joint3D in race.lane_joints(lane):
				joint.tree_exiting.connect(
					func() -> void:
						exit_order.append("joint"),
				)
			for extra: DuelBody in race.lane_bodies(lane).slice(1):
				extra.tree_exiting.connect(
					func() -> void:
						exit_order.append("body"),
				)
		assert_bool(race.release()).is_true()
		for tick: int in 8:
			await get_tree().physics_frame
		race.clear()
		await get_tree().process_frame
		assert_array(exit_order).is_equal(["joint", "joint", "body", "body"])
		assert_int(race.get_child_count()).is_equal(base_children)
		assert_int(race.find_children("*", "DuelBody", false, false).size()).is_equal(base_bodies)
		assert_int(race.find_children("*", "Joint3D", false, false).size()).is_equal(base_joints)
		for body: DuelBody in race.find_children("*", "DuelBody", false, false):
			assert_int(body.get_child_count()).is_zero()
			assert_bool(body.hit_wall).is_false()
	assert_int(race.sampled.get_connections().size()).is_equal(base_signals.sampled)
	assert_int(race.finished.get_connections().size()).is_equal(base_signals.finished)
	assert_int(race.lane_settled.get_connections().size()).is_equal(base_signals.lane_settled)
	assert_int(race.wall_bounce.get_connections().size()).is_equal(base_signals.wall_bounce)
	assert_int(race.contact.get_connections().size()).is_equal(base_signals.contact)
	assert_int(race.motion.get_connections().size()).is_equal(base_signals.motion)


func test_mid_roll_replay_syncs_reused_body_transform_to_physics_server_immediately() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var spec := DuelAssembly.spec_for(DuelItems.get_item("hotdog"))
	var launches: Array[Dictionary] = PHYSICS_LAB.hotdog_launches()
	assert_bool(race.prepare_assemblies([spec, spec], launches, "lab")).is_true()
	var record := race.launch_record()
	assert_bool(race.release()).is_true()
	for tick: int in 12:
		await get_tree().physics_frame
	# 模拟运行中从输入回调直接复跑：不等待延迟变换刷新，物理体必须立即对齐到新初态。
	race.clear()
	assert_bool(race.replay(record)).is_true()
	for lane: int in 2:
		for body: DuelBody in race.lane_bodies(lane):
			var phys: Transform3D = PhysicsServer3D.body_get_state(
				body.get_rid(),
				PhysicsServer3D.BODY_STATE_TRANSFORM,
			)
			assert_bool(phys.is_equal_approx(body.global_transform)).is_true()
	# 同时覆盖带 part_transforms 的合成挂载路径。
	var custom_launch := DuelAssembly.synthetic_launch(spec, 0)
	var bun_pose := Transform3D(Basis.IDENTITY, Vector3(-0.75, 0.2, 0.34))
	var sau_pose := Transform3D(Basis.IDENTITY, Vector3(-0.75, 0.2155, 0.34))
	custom_launch["part_transforms"] = { "bun": bun_pose, "sausage": sau_pose }
	race.clear()
	assert_bool(race.prepare_assemblies([spec], [custom_launch], "synthetic")).is_true()
	for body: DuelBody in race.lane_bodies(0):
		var phys: Transform3D = PhysicsServer3D.body_get_state(
			body.get_rid(),
			PhysicsServer3D.BODY_STATE_TRANSFORM,
		)
		assert_bool(phys.is_equal_approx(body.global_transform)).is_true()


func test_lane_body_rejects_invalid_lane_and_part_indexes() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_object(race.lane_body(-1)).is_null()
	assert_object(race.lane_body(0, 99)).is_null()
