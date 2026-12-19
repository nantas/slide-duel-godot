extends GdUnitTestSuite

const ITEM := "nunchaku"
const SCENE := preload("res://scenes/main.tscn")


func test_sample_poses_and_formal_catalog_are_disjoint() -> void:
	assert_bool(ITEM in DuelItems.SAMPLE_IDS).is_true()
	for ids: Array in [
		DuelItems.IDS,
		DuelItems.DISPLAY_IDS,
		DuelItems.SIMULATION_IDS,
		DuelItems.PLAYABLE_IDS,
		DuelItems.PHYSICS_CONFIRMED_IDS,
	]:
		assert_bool(ITEM in ids).is_false()
	assert_bool(DuelPool.TIERS.has(ITEM)).is_false()
	assert_bool(DuelSounds.TIMBRES.has(ITEM)).is_false()
	assert_object(DuelItems.gameplay_fixture(ITEM, "nunchaku_flat")).is_null()
	assert_object(DuelItems.sample_fixture(ITEM, "hotdog_cradled")).is_null()
	assert_object(DuelItems.sample_fixture("hotdog", "nunchaku_flat")).is_null()
	assert_object(DuelItems.sample_fixture("hotdog", "hotdog_cradled")).is_not_null()
	for pose: String in ["flat", "upright", "tilted", "rotated"]:
		assert_bool(DuelItems.sample_fixture(ITEM, "nunchaku_" + pose).validated).is_true()
	assert_bool(
		DuelItems
		.baseline_fixture(ITEM)
		.quaternion
		.is_equal_approx(Quaternion(Vector3.RIGHT, PI / 2))
	).is_true()


func test_sample_signature_rejects_changed_joint_and_preserves_formal_record() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	_world().add_child(race)
	var before := DuelRace.fingerprint()
	assert_int(before.length()).is_equal(64)
	assert_bool(race.prepare_baseline("book", "sponge")).is_true()
	var formal := race.launch_record()
	assert_bool(formal.has("sample_fingerprint")).is_false()
	race.clear()
	assert_bool(race.replay(formal)).is_true()
	race.clear()
	assert_bool(race.prepare_single(ITEM, DuelItems.baseline_fixture(ITEM))).is_true()
	var source := race.launch_record()
	race.clear()
	var spec := DuelAssembly.spec_for(DuelItems.get_item(ITEM))
	assert_str(source.sample_fingerprint).is_equal(
		DuelRace.sample_fingerprint(source.initial, [spec])
	)
	spec.joints[0].length += 0.001
	assert_bool(race.prepare_assemblies([spec], [source.initial[0]], "single")).is_true()
	var altered := race.launch_record()
	assert_str(altered.sample_fingerprint).is_not_equal(source.sample_fingerprint)
	assert_str(DuelRace.fingerprint()).is_equal(before)
	race.clear()
	assert_bool(race.replay(altered)).is_false()
	altered.erase("sample_fingerprint")
	assert_bool(race.replay(altered)).is_false()
	assert_bool(race.replay(source)).is_true()
	race.clear()
	assert_bool(race.prepare_baseline("hotdog", "sponge")).is_true()
	var hotdog := race.launch_record()
	assert_bool(hotdog.has("sample_fingerprint")).is_true()
	assert_str(DuelRace.fingerprint()).is_equal(before)
	race.clear()
	assert_bool(race.replay(hotdog)).is_true()


func test_mixed_match_record_replays_every_step_without_tabletop_bodies() -> void:
	var game := auto_free(SCENE.instantiate()) as DuelGame
	game.match_seed = 10
	game.match_samples = { ITEM: { "tier": DuelPool.Tier.MEDIUM, "poses": ["nunchaku_flat"] } }
	_world().add_child(game)
	game.act("start")
	game.act("advance")
	var prop := game.table.body_for(ITEM)
	assert_int(prop.find_children("*", "MultiMeshInstance3D", true, false).size()).is_equal(1)
	game.act(ITEM)
	game.duel.advance_tabletop(8.0)
	game.act("confirm")
	game.act("advance")
	var original: Array[Dictionary] = []
	game.race.sampled.connect(_sample.bind(original))
	game.act("release")
	await _settle(game.race)
	assert_int(game.records.size()).is_equal(1)
	var record := game.records[0]
	assert_str(record.initial[1].item).is_equal(ITEM)
	var expected := DuelReplay.trace_for(record, original)
	var race := auto_free(DuelRace.new()) as DuelRace
	_world().add_child(race)
	var samples: Array[Dictionary] = []
	race.sampled.connect(_sample.bind(samples))
	for run: int in 2:
		samples.clear()
		assert_bool(race.replay(record)).is_true()
		await _settle(race)
		var actual := DuelReplay.trace_for(race.launch_record(), samples)
		assert_dict(DuelReplay.compare(expected, actual)).is_empty()


func test_sample_rounds_preserve_the_following_formal_trajectory() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	_world().add_child(race)
	var samples: Array[Dictionary] = []
	race.sampled.connect(_sample.bind(samples))
	assert_bool(race.prepare_baseline("sponge", "mug")).is_true()
	assert_bool(race.release()).is_true()
	await _settle(race)
	var formal := race.launch_record()
	var expected := DuelReplay.trace_for(formal, samples.duplicate())
	for item: String in [ITEM, "hotdog"]:
		race.clear()
		assert_bool(race.prepare_single(item, DuelItems.baseline_fixture(item))).is_true()
		assert_bool(race.release()).is_true()
		await _settle(race)
	samples.clear()
	assert_bool(race.replay(formal)).is_true()
	await _settle(race)
	var replayed := DuelReplay.trace_for(race.launch_record(), samples)
	assert_dict(DuelReplay.compare(expected, replayed)).is_empty()


func test_template_and_nested_stick_transforms_are_validated() -> void:
	var item := DuelItems.get_item(ITEM)
	var model := auto_free(DuelItemModel.create(item)) as Node3D
	assert_str(DuelItemModel.assembly_error(item, model)).is_empty()
	var link := model.get_node("chain_link") as MeshInstance3D
	assert_object(link.mesh).is_not_null()
	var stick := model.get_node("stick_a") as Node3D
	assert_int(DuelItemModel.meshes(stick).size()).is_equal(2)
	assert_int(DuelItemModel.meshes(model.get_node("stick_b")).size()).is_equal(2)
	link.position.y += 0.01
	assert_str(DuelItemModel.assembly_error(item, model)).contains(ITEM).contains("chain_link")
	link.position.y = 0.134
	stick.position.x = 0
	assert_str(DuelItemModel.assembly_error(item, model)).contains(ITEM).contains("stick_a")
	stick.name = "missing"
	assert_str(DuelItemModel.assembly_error(item, model)).contains(ITEM).contains("缺少部件")


func test_missing_glb_still_builds_a_whole_preview_with_procedural_chain() -> void:
	var arena := auto_free(DuelArena.new()) as DuelArena
	_world().add_child(arena)
	var item := DuelItems.get_item(ITEM)
	item.model_path = "res://missing/nunchaku.glb"
	var model := auto_free(arena.create_item_model(item)) as Node3D
	var links := model.find_children("*", "MultiMeshInstance3D", true, false)
	assert_int(links.size()).is_equal(1)
	var chain := links[0] as MultiMeshInstance3D
	assert_bool(chain.multimesh.mesh is TorusMesh).is_true()
	assert_int(chain.multimesh.instance_count).is_equal(7)
	assert_int(DuelItemModel.meshes(model).size()).is_equal(4)


func test_five_mounts_keep_one_chain_and_clear_all_link_instances() -> void:
	await get_tree().process_frame
	var arena := auto_free(DuelArena.new()) as DuelArena
	_world().add_child(arena)
	var race := arena.race
	var pose := DuelItems.baseline_fixture(ITEM)
	var original_space := race.get_world_3d().space
	var persistent := race.lane_bodies(0)[0]
	var base_children := race.get_child_count()
	for attempt: int in 5:
		assert_bool(race.prepare_single(ITEM, pose)).is_true()
		arena.show_launch({ "player_item": ITEM })
		var initial: Transform3D = race.launch_record().initial[0].transform
		var bodies := race.lane_bodies(0)
		assert_int(bodies.size()).is_equal(2)
		for body: DuelBody in bodies:
			var part := body.get_node(NodePath(body.part_id())) as Node3D
			assert_bool(part.transform.is_equal_approx(Transform3D.IDENTITY)).is_true()
			assert_bool(
				part.global_transform.is_equal_approx(initial * body.assembly.part.local_transform)
			).is_true()
			for mesh: MeshInstance3D in DuelItemModel.meshes(part):
				assert_object(mesh.owner).is_null()
			assert_bool(PhysicsServer3D.body_get_space(body.get_rid()) == original_space).is_false()
		var links := race.find_children("*", "MultiMeshInstance3D", true, false)
		assert_int(links.size()).is_equal(1)
		assert_bool(links[0] is DuelBody).is_false()
		var chain := links[0] as DuelJointVisual
		var instances := chain.multimesh
		var mesh := instances.mesh
		assert_bool(mesh is ArrayMesh).is_true()
		assert_int(instances.instance_count).is_equal(7)
		var joint := race.lane_joint_states(0)[0]
		assert_float(joint.distance).is_equal_approx(0.156, 0.000001)
		assert_bool(race.release()).is_true()
		var additions: Array[String] = []
		var observe := func(node: Node) -> void:
			if arena.is_ancestor_of(node):
				additions.append(node.name)
		get_tree().node_added.connect(observe)
		var count := get_tree().get_node_count()
		for tick: int in 4:
			await get_tree().process_frame
			assert_int(get_tree().get_node_count()).is_equal(count)
			assert_bool(chain.multimesh == instances and instances.mesh == mesh).is_true()
			assert_int(race.telemetry(0).valid_part_count).is_equal(2)
		get_tree().node_added.disconnect(observe)
		assert_array(additions).is_empty()
		race.clear()
		await get_tree().process_frame
		assert_bool(is_instance_valid(chain)).is_false()
		assert_array(race.find_children("*", "MultiMeshInstance3D", true, false)).is_empty()
		assert_int(race.get_child_count()).is_equal(base_children)
		assert_bool(is_instance_valid(bodies[0])).is_false()
		assert_array(race.lane_bodies(0)).is_equal([persistent])
		var space := PhysicsServer3D.body_get_space(persistent.get_rid())
		assert_bool(space == original_space).is_true()
		var deck_space := PhysicsServer3D.body_get_space(race.track.decks[0].get_rid())
		assert_bool(deck_space == original_space).is_true()


func test_track_release_keeps_both_sticks_inside_and_scores_the_farthest() -> void:
	assert_int(Engine.physics_ticks_per_second).is_equal(60)
	var race := auto_free(DuelRace.new()) as DuelRace
	_world().add_child(race)
	for fixture: String in ["nunchaku_flat", "nunchaku_tilted", "nunchaku_rotated"]:
		var pose := DuelItems.sample_fixture(ITEM, fixture)
		if fixture == "nunchaku_rotated":
			pose.initial_angvel = Vector3(2.5, 2.5, 0)
		assert_bool(race.prepare_single(ITEM, pose)).is_true()
		var bodies := race.lane_bodies(0)
		var stats := TrackStats.new()
		var collect := stats.sample.bind(bodies)
		race.sampled.connect(collect)
		assert_bool(race.release()).is_true()
		await _settle(race)
		race.sampled.disconnect(collect)
		var final := race.telemetry(0)
		var a := DuelTrack.score(bodies[0].position)
		var b := DuelTrack.score(bodies[1].position)
		assert_bool(final.settled).is_true()
		assert_int(final.valid_part_count).is_equal(2)
		assert_str(final.leading_part_id).is_equal("stick_a" if a >= b else "stick_b")
		assert_float(final.s).is_equal(maxf(a, b))
		assert_int(stats.valid_steps).is_equal(race.steps + 1)
		assert_bool(is_finite(race.max_joint_stretch(0))).is_true()
		print(
			fixture,
			" steps=",
			race.steps,
			" max_joint_stretch=",
			race.max_joint_stretch(0),
			" arcSpeedRatio=",
			stats.actual / stats.reported if stats.reported > 0 else "待验",
			" supported=",
			stats.supported,
			" min_box=",
			stats.min_box,
			" min_ball=",
			stats.min_ball,
			" leader=",
			final.leading_part_id,
			" s=",
			final.s,
		)
		race.clear()


func _sample(step: int, lanes: Array[Dictionary], samples: Array[Dictionary]) -> void:
	samples.append({ "step": step, "lanes": lanes })


func _world() -> SubViewport:
	var viewport := auto_free(SubViewport.new()) as SubViewport
	viewport.own_world_3d = true
	add_child(viewport)
	return viewport


func _settle(race: DuelRace) -> void:
	for tick: int in 1500:
		await get_tree().physics_frame
		if race.state not in [DuelRace.State.RUNNING, DuelRace.State.QUEUED]:
			break
	assert_dict(race.first_anomaly()).is_empty()
	assert_int(race.state).is_equal(DuelRace.State.FINISHED)


class TrackStats:
	var previous := [Vector3.ZERO, Vector3.ZERO]
	var actual := 0.0
	var reported := 0.0
	var supported := 0
	var valid_steps := 0
	var min_box := INF
	var min_ball := INF


	func sample(step: int, lanes: Array[Dictionary], bodies: Array[DuelBody]) -> void:
		if not lanes[0].anomaly and lanes[0].valid_part_count == 2:
			valid_steps += 1
		for i: int in bodies.size():
			var body := bodies[i]
			var p := body.position
			# 逐棍统计，避免领先件交替形成虚假的位移。只计 0.5 秒后有滑面接触的弯道步。
			if step > DuelRace.HZ / 2 and p.z < DuelTrack.FLAT_Z and body.contacts > 0:
				var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
				for contact: int in state.get_contact_count():
					if state.get_contact_collider_object(contact) == body.deck:
						actual += p.distance_to(previous[i]) / DuelRace.STEP
						reported += body.linear_velocity.length()
						supported += 1
						break
			previous[i] = p
			var box := body.assembly.part.colliders[0]
			var ball := body.assembly.part.colliders[1]
			var inner := AABB(-box.half_extents, box.half_extents * 2).grow(-box.border_radius)
			for corner: int in 8:
				min_box = minf(
					min_box,
					_gap(body.transform * inner.get_endpoint(corner)) - box.border_radius,
				)
			min_ball = minf(min_ball, _gap(body.transform * ball.offset) - ball.half_extents.x)


	# 圆弧按实际碰撞弦面采样，负值代表名义圆角盒或端球穿入滑面。
	func _gap(point: Vector3) -> float:
		if point.z >= DuelTrack.FLAT_Z:
			return point.y + DuelTrack.DROP
		var radial := Vector2(
			DuelTrack.RADIUS - DuelTrack.DROP - point.y,
			DuelTrack.FLAT_Z - point.z,
		)
		var step := DuelTrack.ANGLE / DuelTrack.SEGMENTS
		var segment := clampi(floori(radial.angle() / step), 0, DuelTrack.SEGMENTS - 1)
		var middle := (segment + 0.5) * step
		return DuelTrack.RADIUS * cos(step * 0.5) - radial.dot(Vector2.from_angle(middle))
