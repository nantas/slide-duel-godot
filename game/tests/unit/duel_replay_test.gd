extends GdUnitTestSuite

var _fps: int


func before_test() -> void:
	_fps = Engine.max_fps


func after_test() -> void:
	Engine.max_fps = _fps


func test_baseline_replay_matches_every_step_and_publishes_once_at_two_render_rates() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var player := DuelItems.baseline_fixture("stapler")
	var ai := DuelItems.baseline_fixture("book")
	assert_bool(race.prepare_pair(17, 1, "stapler", player, "book", ai.id)).is_false()
	assert_bool(race.prepare_baseline("stapler", "book")).is_true()
	assert_bool(race.adjust(player)).is_false()
	var launch := race.launch_record()
	assert_str(launch.initial[0].fixture).is_equal(player.id)
	assert_str(launch.initial[1].fixture).is_equal(ai.id)
	assert_str(launch.pose_source).is_equal("baseline_fixture")
	for lane: Dictionary in launch.initial:
		assert_vector(lane.ratios).is_equal(Vector3(0, 0, 0.5))
		assert_vector(lane.spin).is_equal(Vector3.ZERO)
		assert_bool(lane.transform.basis == Basis.IDENTITY).is_true()
	Engine.max_fps = 30
	assert_bool(race.release()).is_true()
	var first := await _trace(race)
	assert_dict(first.record.initial[0]).is_equal(launch.initial[0])
	assert_dict(first.record.initial[1]).is_equal(launch.initial[1])
	for key: Variant in first.record:
		assert_bool(key is String).is_true()
	Engine.max_fps = 120
	assert_bool(race.replay(first.record)).is_true()
	var second := await _trace(race)
	assert_dict(DuelReplay.compare(first, second)).is_empty()
	var invalid: Dictionary = first.record.duplicate(true)
	invalid["pose_source"] = "tabletop"
	assert_bool(race.replay(invalid)).is_false()
	invalid = first.record.duplicate(true)
	invalid["fingerprint"] = "changed"
	assert_bool(race.replay(invalid)).is_false()


func test_first_difference_and_missing_samples_are_checked_against_real_telemetry() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_bool(race.prepare_baseline("stapler", "book")).is_true()
	assert_bool(race.release()).is_true()
	var reference := await _trace(race)
	# 旧 round.bin 缺少引擎、首次碰板、收尾和世界锚点。它原有的终态仍必须作严格比较。
	var legacy: Dictionary = reference.record.duplicate(true)
	for key: String in [
		"fingerprint",
		"engine_version",
		"physics_hz",
		"wall_hit_steps",
		"wrapped_up",
	]:
		legacy.erase(key)
	for lane: Dictionary in legacy.final:
		for key: String in [
			"anchor_world",
			"center_world",
			"impact_speed",
			"air_contacts",
			"quiet",
			"settled",
			"wrapping_up",
		]:
			lane.erase(key)
	assert_dict(DuelReplay.record_difference(legacy, reference.record)).is_empty()
	legacy.final[0]["contacts"] += 1
	assert_str(DuelReplay.record_difference(legacy, reference.record).field).is_equal("contacts")
	var changed := reference.duplicate(true)
	changed.samples[8].lanes[0]["s"] += 1.0
	changed.samples[4].lanes[1]["contacts"] += 1
	var diff := DuelReplay.compare(reference, changed)
	assert_int(diff.step).is_equal(4)
	assert_int(diff.lane).is_equal(1)
	assert_str(diff.field).is_equal("contacts")
	assert_int(diff.expected).is_equal(reference.samples[4].lanes[1].contacts)
	assert_int(diff.actual).is_equal(changed.samples[4].lanes[1].contacts)
	changed = reference.duplicate(true)
	changed.samples.remove_at(3)
	assert_int(DuelReplay.compare(reference, changed).step).is_equal(3)
	changed = reference.duplicate(true)
	changed.samples.pop_back()
	assert_str(DuelReplay.compare(changed, changed).field).is_equal("samples")
	changed = reference.duplicate(true)
	changed.samples[2].lanes[0].erase("spin")
	assert_str(DuelReplay.compare(reference, changed).field).is_equal("spin")
	changed = reference.duplicate(true)
	changed["fingerprint"] = "different"
	assert_str(DuelReplay.compare(reference, changed).field).is_equal("fingerprint")
	changed.erase("fingerprint")
	assert_str(DuelReplay.compare(reference, changed).field).is_equal("fingerprint")
	changed = reference.duplicate(true)
	changed.record.final[1]["hit_wall"] = not changed.record.final[1].hit_wall
	assert_str(DuelReplay.compare(reference, changed).field).is_equal("hit_wall")
	changed = reference.duplicate(true)
	changed.result["winner"] = -1
	assert_str(DuelReplay.compare(reference, changed).field).is_equal("winner")


func test_single_replay_uses_recorded_transform_velocity_and_spin_without_redrawing() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var pose := DuelItems.gameplay_fixture("mug", "mug_gp_3")
	assert_bool(race.prepare_single("mug", pose)).is_true()
	var record := race.launch_record()
	var initial: Dictionary = record.initial[0]
	initial["velocity"] = Vector3(0.25, 0.15, 0.1)
	initial["spin"] = Vector3(-0.5, 2.5, 0.3)
	initial["transform"] = initial.transform.translated(Vector3.UP * 0.01)
	race.clear()
	assert_bool(race.replay(record)).is_true()
	var trace := await _trace(race)
	var start: Dictionary = trace.samples[0].lanes[0]
	assert_vector(start.velocity).is_equal(initial.velocity)
	assert_vector(start.spin).is_equal(initial.spin)
	assert_bool(start.transform == initial.transform).is_true()
	assert_int(trace.record.final.size()).is_equal(1)
	assert_int(trace.record.stop_steps.size()).is_equal(1)
	assert_dict(trace.record.initial[0]).is_equal(initial)


func test_aggregate_observations_checked_strictly_while_issue9_records_remain_compatible() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_bool(race.prepare_baseline("stapler", "book")).is_true()
	assert_bool(race.release()).is_true()
	var reference := await _trace(race)
	# #9 记录已有 fingerprint 和 #9 观测字段，但尚无 #10 聚合字段。
	var issue9: Dictionary = reference.record.duplicate(true)
	for lane: Dictionary in issue9.final:
		for key: String in DuelReplay.AGGREGATE_OBSERVATIONS:
			lane.erase(key)
	assert_dict(DuelReplay.record_difference(issue9, reference.record)).is_empty()
	issue9.final[0]["anchor_world"] += Vector3(0.0, 0.0, 0.01)
	assert_str(DuelReplay.record_difference(issue9, reference.record).field).is_equal(
		"anchor_world"
	)
	# #10 记录及逐步对比严格校验每个聚合字段。
	var mutated := reference.duplicate(true)
	mutated.samples[2].lanes[0]["leading_part_id"] = "other_part"
	assert_str(DuelReplay.compare(reference, mutated).field).is_equal("leading_part_id")
	mutated = reference.duplicate(true)
	mutated.samples[2].lanes[1]["bounds_world"] = AABB(Vector3.ZERO, Vector3.ONE)
	assert_str(DuelReplay.compare(reference, mutated).field).is_equal("bounds_world")
	mutated = reference.duplicate(true)
	mutated.record.final[0]["anomaly"] = true
	assert_str(DuelReplay.record_difference(reference.record, mutated.record).field).is_equal(
		"anomaly"
	)
	var result := DuelReplay.result(reference.record)
	assert_str(result.player.leading_part_id).is_equal("stapler")
	assert_str(result.ai.leading_part_id).is_equal("book")
	assert_vector(result.player.anchor_world).is_equal(reference.record.final[0].anchor_world)
	assert_vector(result.ai.anchor_world).is_equal(reference.record.final[1].anchor_world)
	var anomalous := DuelReplay.result(mutated.record)
	assert_bool(anomalous.get("anomaly", false)).is_true()
	assert_bool(anomalous.has("winner")).is_false()


func test_load_binary_round_trip_and_invalid_payloads_return_empty() -> void:
	var path := "user://duel_replay_load_binary_test.bin"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_var({ "value": Vector3.ONE })
	file.close()
	assert_dict(DuelReplay.load_binary(path)).is_equal({ "value": Vector3.ONE })
	assert_dict(DuelReplay.load_binary("user://missing-duel-replay.bin")).is_empty()
	file = FileAccess.open("user://duel_replay_truncated_test.bin", FileAccess.WRITE)
	file.store_8(0x01)
	file.close()
	assert_dict(DuelReplay.load_binary("user://duel_replay_truncated_test.bin")).is_empty()
	file = FileAccess.open("user://duel_replay_non_dict_test.bin", FileAccess.WRITE)
	file.store_var([1, 2, 3])
	file.close()
	assert_dict(DuelReplay.load_binary("user://duel_replay_non_dict_test.bin")).is_empty()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(
		ProjectSettings.globalize_path("user://duel_replay_truncated_test.bin")
	)
	DirAccess.remove_absolute(
		ProjectSettings.globalize_path("user://duel_replay_non_dict_test.bin")
	)


func test_sample_clear_then_formal_single_replay_remains_zero_tolerance() -> void:
	var viewport := auto_free(SubViewport.new()) as SubViewport
	viewport.own_world_3d = true
	add_child(viewport)
	var race := auto_free(DuelRace.new()) as DuelRace
	viewport.add_child(race)
	var sample_spec := DuelAssembly.spec_for(DuelItems.get_item("nunchaku"))
	var sample_launches: Array[Dictionary] = [
		DuelAssembly.synthetic_launch(sample_spec, 0),
		DuelAssembly.synthetic_launch(sample_spec, 1),
	]
	var prepared := race.prepare_assemblies([sample_spec, sample_spec], sample_launches, "sample")
	assert_bool(prepared).is_true()
	assert_bool(race.release()).is_true()
	await _trace(race)
	race.clear()
	var pose := DuelItems.baseline_fixture("sponge")
	assert_bool(race.prepare_single("sponge", pose)).is_true()
	assert_bool(race.release()).is_true()
	var expected := await _trace(race)
	race.clear()
	assert_bool(race.replay(expected.record)).is_true()
	var actual := await _trace(race)
	assert_dict(DuelReplay.compare(expected, actual)).is_empty()


func _trace(race: DuelRace) -> Dictionary:
	var records: Array[Dictionary] = []
	var samples: Array[Dictionary] = []
	var record_step := func(step: int, lanes: Array[Dictionary]) -> void:
		samples.append({ "step": step, "lanes": lanes })
	var publish := func(record: Dictionary) -> void:
		assert_int(race.steps).is_equal(record.stop_steps.max())
		assert_int(race.state).is_equal(DuelRace.State.FINISHED)
		records.append(record)
	race.sampled.connect(record_step)
	race.finished.connect(publish)
	for tick: int in 1202:
		await get_tree().physics_frame
		if not records.is_empty():
			break
	for tick: int in 3:
		await get_tree().physics_frame
	race.sampled.disconnect(record_step)
	race.finished.disconnect(publish)
	assert_int(records.size()).is_equal(1)
	assert_int(samples.size()).is_equal(race.steps + 1)
	var record := records[0]
	for lane: int in record.stop_steps.size():
		var last: Dictionary = samples[record.stop_steps[lane]].lanes[lane]
		assert_bool(last.settled).is_true()
		assert_int(last.quiet).is_equal(DuelRace.QUIET_STEPS)
		assert_float(last.s).is_equal(record.final[lane].s)
		assert_bool(last.hit_wall).is_equal(record.final[lane].hit_wall)
		assert_vector(record.final[lane].velocity).is_equal(Vector3.ZERO)
		assert_vector(record.final[lane].spin).is_equal(Vector3.ZERO)
	return DuelReplay.trace_for(record, samples)
