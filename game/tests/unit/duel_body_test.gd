extends GdUnitTestSuite


func test_table_and_race_use_the_catalog_shapes_and_centers() -> void:
	for id: String in DuelItems.validated_fixture_ids():
		var item := DuelItems.get_item(id)
		for tabletop: bool in [true, false]:
			var body := auto_free(DuelBody.new()) as DuelBody
			body.assemble(item, tabletop)
			assert_float(body.mass).is_equal_approx(item.mass, 0.000001)
			assert_vector(body.center_of_mass).is_equal(item.center_of_mass)
			assert_int(body.get_child_count()).is_equal(item.colliders.size())
			assert_bool(body.continuous_cd).is_equal(item.ccd)
			for i: int in item.colliders.size():
				var part := item.colliders[i]
				var child := body.get_child(i) as CollisionShape3D
				assert_vector(child.position).is_equal(part.offset)
				var angles := Basis.from_euler(part.rotation, EULER_ORDER_XYZ)
				assert_bool(child.basis.is_equal_approx(angles)).is_true()
				match part.shape:
					"ball":
						var ball := child.shape as SphereShape3D
						assert_float(ball.radius).is_equal_approx(part.half_extents.x, 0.00001)
					"cylinder":
						var cylinder := child.shape as CylinderShape3D
						assert_float(cylinder.height).is_equal_approx(
							2 * part.half_extents.y,
							0.00001,
						)
					"cuboid":
						assert_vector((child.shape as BoxShape3D).size).is_equal(
							2 * part.half_extents
						)


func test_mug_and_paper_ball_score_by_anchor_even_when_visual_center_is_offset() -> void:
	for id: String in ["mug", "paper_ball"]:
		var body := auto_free(DuelBody.new()) as DuelBody
		body.assemble(DuelItems.get_item(id))
		body.transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.75, 2.5, 3.125))
		var visual_center := body.transform * body.item.collision_bounds().get_center()
		assert_float(body.telemetry().s).is_equal(12.5)
		assert_float(DuelTrack.score(visual_center)).is_not_equal(12.5)


func test_mass_is_split_equally_when_child_weights_are_absent() -> void:
	var body := auto_free(DuelBody.new()) as DuelBody
	body.assemble(DuelItems.get_item("stapler"))
	# 两个盒各占 0.16 kg，绕局部 Y 的惯量含相对质心的 Z 偏距。
	var base := (0.045 ** 2 + 0.14 ** 2) / 3.0 + 0.02 ** 2
	var top := (0.038 ** 2 + 0.124 ** 2) / 3.0 + 0.01 ** 2
	assert_float(body.inertia.y).is_equal_approx(0.16 * (base + top), 0.0000001)


func test_offset_handle_recovers_after_a_step_within_the_solver_slop() -> void:
	var track := auto_free(DuelTrack.new()) as DuelTrack
	add_child(track)
	var mug := auto_free(DuelBody.new()) as DuelBody
	mug.assemble(DuelItems.get_item("mug"))
	mug.deck = track.decks[0]
	mug.backstop = track.backstop
	mug.rotation.z = -PI / 2.0
	# 杯柄中段的中心刚进入滑面，杯身仍悬空。复现固定步翻转末端的深接触。
	mug.position = Vector3(-0.75, -DuelTrack.DROP + 0.1412, 5.0)
	add_child(mug)
	var handle := mug.item.colliders[2]
	var center := mug.transform * handle.offset
	assert_float(center.y + DuelTrack.DROP).is_less(0.0)
	var correction := mug.deck_recovery(
		mug.deck.global_transform.affine_inverse() * mug.global_transform
	)
	assert_float(correction.x).is_zero()
	assert_float(correction.z).is_zero()
	# 杯柄半厚 17.1 mm，中心在面下 1 mm，保留 2 mm 接触余量。
	assert_float(correction.y).is_equal_approx(0.0161, 0.000001)
	mug.freeze = false
	for i: int in 3:
		await get_tree().physics_frame
	var gap := (mug.transform * handle.offset).y + DuelTrack.DROP
	assert_float(gap).is_greater(0.012)
	assert_int(mug.contacts).is_greater(0)
	assert_bool(mug.hit_wall).is_false()


func test_centered_shapes_stay_under_jolt_control_and_clear_handles_do_not_move() -> void:
	var pose := Transform3D(Basis.IDENTITY, Vector3(0, -DuelTrack.DROP + 0.01, 5.0))
	for id: String in ["rubber_ball", "book", "balloon"]:
		var body := auto_free(DuelBody.new()) as DuelBody
		body.assemble(DuelItems.get_item(id))
		assert_vector(body.deck_recovery(pose)).is_equal(Vector3.ZERO)
	var mug := auto_free(DuelBody.new()) as DuelBody
	mug.assemble(DuelItems.get_item("mug"))
	pose.basis = Basis(Vector3.FORWARD, PI / 2.0)
	pose.origin.y += 0.16
	assert_vector(mug.deck_recovery(pose)).is_equal(Vector3.ZERO)


func test_backstop_impulse_survives_simultaneous_lane_and_side_wall_contacts() -> void:
	var track := auto_free(DuelTrack.new()) as DuelTrack
	add_child(track)
	for id: String in ["soap", "sponge", "stapler", "mug"]:
		var spec := DuelItems.get_item(id)
		var bounds := spec.collision_bounds()
		var offset := minf(
			0.50 if id == "soap" else 0.48,
			DuelTrack.WIDTH * 0.5 - bounds.end.x - 0.005,
		)
		var pair: Array[DuelBody] = []
		for lane: int in 2:
			var body := auto_free(DuelBody.new()) as DuelBody
			body.assemble(spec)
			body.deck = track.decks[lane]
			body.backstop = track.backstop
			body.position = Vector3(
				DuelTrack.CENTERS[lane] + offset,
				-DuelTrack.DROP - bounds.position.y + 0.001,
				8.0 if lane == 0 else 8.5,
			)
			add_child(body)
			body.freeze = false
			body.linear_velocity = Vector3(0.4, 0, 3.5 if lane == 0 else 0.0)
			pair.append(body)
		var maximum := 0
		var impulse := 0.0
		var rebound := 0.0
		for i: int in 28:
			await get_tree().physics_frame
			var state := PhysicsServer3D.body_get_direct_state(pair[0].get_rid())
			maximum = maxi(maximum, state.get_contact_count())
			rebound = minf(rebound, pair[0].linear_velocity.z)
			for contact: int in state.get_contact_count():
				if state.get_contact_collider_object(contact) == track.backstop:
					impulse = maxf(impulse, state.get_contact_impulse(contact).length())
		assert_float(rebound).is_less(0.0)
		assert_float(impulse).is_greater(0.0)
		assert_int(maximum).is_less(pair[0].max_contacts_reported)
		assert_bool(pair[0].hit_wall).is_true()
		assert_int(pair[1].contacts).is_greater(0)
		assert_bool(pair[1].hit_wall).is_false()
		for body: DuelBody in pair:
			remove_child(body)


func test_membrane_uses_bottom_support_from_all_colliders() -> void:
	var part := DuelAssembly.PartSpec.custom(
		"stacked",
		[
			DuelItems.Collider.new("cuboid", Vector3(0.04, 0.04, 0.04), Vector3(0, 0.15, 0)),
			DuelItems.Collider.new("cuboid", Vector3(0.04, 0.08, 0.04), Vector3(0, -0.08, 0)),
		],
		"foam_plush",
		0.2,
		Transform3D.IDENTITY,
		Vector3.ZERO,
		Vector3.ZERO,
		false,
		Color.WHITE,
		1.0,
		Vector2(0.4, 0.12),
		Vector2(0.5, 0.2),
	)
	var body := auto_free(DuelBody.new()) as DuelBody
	body.assemble_part(part)
	add_child(body)
	var extent := part.deck_support_extent(Basis.IDENTITY, Vector3.UP)
	assert_float(extent).is_equal_approx(0.16, 0.000001)
	body.position = Vector3(0, -DuelTrack.DROP + extent + 0.02, 2.0)
	body.respond_to_deck(false)
	assert_bool(body.linear_velocity.is_finite()).is_true()


func test_only_physical_backstop_contacts_latch_even_after_rebound() -> void:
	var track := auto_free(DuelTrack.new()) as DuelTrack
	add_child(track)
	var balls: Array[DuelBody] = []
	for lane: int in 2:
		var ball := auto_free(DuelBody.new()) as DuelBody
		ball.assemble(DuelItems.get_item("rubber_ball"))
		ball.backstop = track.backstop
		ball.position = Vector3(DuelTrack.CENTERS[lane], -DuelTrack.DROP + 0.082, 8.66)
		add_child(ball)
		balls.append(ball)
		ball.freeze = false
	balls[0].linear_velocity = Vector3.BACK * 3.0
	var reversed := false
	for frame: int in 16:
		await get_tree().physics_frame
		if balls[0].hit_wall and balls[0].linear_velocity.z < 0.0:
			reversed = true
	assert_bool(reversed).is_true()
	assert_bool(balls[0].hit_wall).is_true()
	assert_bool(balls[1].hit_wall).is_false()
	assert_int(balls[1].contacts).is_greater(0)
	for ball: DuelBody in balls:
		var data := ball.telemetry()
		assert_vector(data.anchor_world).is_equal(ball.global_transform * ball.item.scoring_anchor)
		assert_float(data.s).is_equal(data.anchor_world.z / 0.25)


func test_paper_ball_rolls_with_irregular_facets_on_track() -> void:
	var item := DuelItems.get_item("paper_ball")
	var current_spec := DuelAssembly.spec_for(item)
	var legacy_colliders: Array[DuelItems.Collider] = [
		DuelItems.Collider.new("cuboid", Vector3(0.0736, 0.069, 0.0713)),
		DuelItems
		.Collider
		.new(
			"cuboid",
			Vector3.ONE * 0.0598,
			Vector3(0.0115, 0.0092, -0.0092),
			0.0,
			Vector3(0.45, 0.55, 0.3),
		),
	]
	var legacy_part := DuelAssembly.PartSpec.custom(
		"paper_ball",
		legacy_colliders,
		item.material,
		item.mass,
		Transform3D.IDENTITY,
		item.scoring_anchor,
		item.center_of_mass,
		false,
		Color.WHITE,
		1.0,
		current_spec.parts[0].air_drag,
	)
	var legacy_spec := DuelAssembly.AssemblySpec.new()
	legacy_spec.id = "paper_ball"
	legacy_spec.parts = [legacy_part]
	var shared_pose := DuelTrack.placement(item, 0, DuelItems.baseline_fixture("paper_ball"))
	var current_run := await _run_single_roll(current_spec, shared_pose)
	var legacy_run := await _run_single_roll(legacy_spec, shared_pose)
	assert_bool(bool(current_run.settled)).is_true()
	assert_bool(bool(current_run.anomaly)).is_false()
	assert_bool(bool(legacy_run.settled)).is_true()
	assert_float(float(current_run.roll_rad)).is_greater(float(legacy_run.roll_rad))
	assert_float(float(current_run.distance)).is_greater(float(legacy_run.distance))


func _run_single_roll(spec: DuelAssembly.AssemblySpec, pose: Transform3D) -> Dictionary:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	var acc := { "roll_rad": 0.0 }
	race.sampled.connect(
		func(_step: int, lanes: Array[Dictionary]) -> void:
			if lanes.is_empty():
				return
			var sample := lanes[0]
			if int(sample.get("contacts", 0)) > 0:
				var spin: Vector3 = sample.spin
				acc.roll_rad += maxf(0.0, spin.x) * DuelRace.STEP,
	)
	var launch := {
		"item": "paper_ball",
		"fixture": "paired_baseline",
		"ratios": Vector3.ZERO,
		"transform": pose,
		"velocity": Vector3.ZERO,
		"spin": Vector3.ZERO,
	}
	assert_bool(race.prepare_assemblies([spec], [launch], "single")).is_true()
	assert_bool(race.release()).is_true()
	for _tick: int in 900:
		await get_tree().physics_frame
		if race.state in [DuelRace.State.FINISHED, DuelRace.State.ABORTED]:
			break
	var final_state := race.telemetry(0)
	remove_child(race)
	return {
		"settled": bool(final_state.get("settled", false)),
		"anomaly": race.state == DuelRace.State.ABORTED or bool(final_state.get("anomaly", false)),
		"distance": float(final_state.get("s", 0.0)),
		"roll_rad": float(acc.roll_rad),
	}
