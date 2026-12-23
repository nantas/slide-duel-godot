extends GdUnitTestSuite


func test_hotdog_assembly_has_clearance_and_one_untranslated_mesh_per_body() -> void:
	var arena := auto_free(DuelArena.new()) as DuelArena
	add_child(arena)
	var race := arena.race
	assert_bool(race.prepare_single("hotdog", DuelItems.baseline_fixture("hotdog"))).is_true()
	var whole := arena.show_launch({ "player_item": "hotdog" })
	assert_bool(whole.size.is_equal_approx(Vector3(0.18, 0.072, 0.084))).is_true()
	var parts := race.lane_bodies(0)
	assert_int(parts.size()).is_equal(2)
	assert_array(race.lane_joints(0)).is_empty()
	assert_str(parts[0].part_id()).is_equal("bun")
	assert_str(parts[1].part_id()).is_equal("sausage")
	var launch: Transform3D = race.launch_record().initial[0].transform
	for body: DuelBody in parts:
		var visual := body.get_node(NodePath(body.part_id())) as MeshInstance3D
		assert_bool(visual.transform.is_equal_approx(Transform3D.IDENTITY)).is_true()
		assert_bool(
			visual.global_transform.is_equal_approx(launch * body.assembly.part.local_transform)
		).is_true()
	var boxes := parts[0].find_children("*", "CollisionShape3D", false, false)
	assert_int(boxes.size()).is_equal(3)
	var shapes := parts[1].find_children("*", "CollisionShape3D", false, false)
	assert_int(shapes.size()).is_equal(1)
	var shape := shapes[0] as CollisionShape3D
	var capsule := shape.shape as CapsuleShape3D
	assert_bool(shape.basis.y.is_equal_approx(Vector3.RIGHT)).is_true()
	assert_float(capsule.height).is_equal_approx(0.18, 0.000001)
	assert_float(capsule.radius).is_equal_approx(0.022, 0.000001)
	for box: CollisionShape3D in boxes:
		var bounds := box.shape as BoxShape3D
		var distance := (shape.global_position - box.global_position).abs() - bounds.size * 0.5
		var gap := distance.max(Vector3.ZERO).length() - capsule.radius
		assert_float(gap).is_equal_approx(0.0025, 0.000001)


func test_bun_support_matches_the_narrow_base_and_raised_sides() -> void:
	var spec := DuelAssembly.spec_for(DuelItems.get_item("hotdog"))
	var bun := spec.parts[0]
	var source := DuelPhysicsCatalog.load_snapshot_from_file("res://assets/duel_assets.json")
	var boxes: Array = source.blender_models.hotdog.parts.bun.colliders
	assert_int(bun.colliders.size()).is_equal(boxes.size())
	for i: int in boxes.size():
		var collider := bun.colliders[i]
		var center: Array = boxes[i].offset
		var size: Array = boxes[i].size
		assert_str(collider.shape).is_equal("cuboid")
		assert_vector(collider.offset).is_equal(Vector3(center[0], center[1], center[2]))
		assert_vector(collider.half_extents * 2).is_equal(Vector3(size[0], size[1], size[2]))
	var base := bun.colliders[0].bounds()
	assert_float(base.size.z).is_equal_approx(0.019, 0.00001)
	for side: DuelItems.Collider in bun.colliders.slice(1):
		assert_float(side.bounds().position.y).is_greater(base.position.y)
	# 侧倾时支点从窄底边移到侧腹，滚到侧面仍有平面支撑。
	var upright := bun.deck_support_extent(Basis.IDENTITY, Vector3.UP)
	var tilted := bun.deck_support_extent(Basis(Vector3.RIGHT, PI / 6.0), Vector3.UP)
	var sideways := bun.deck_support_extent(Basis(Vector3.RIGHT, PI / 2.0), Vector3.UP)
	assert_float(tilted).is_less(sideways)
	assert_float(upright).is_less(tilted)


func test_catalog_uses_cached_geometry_and_preserves_each_explicit_mass() -> void:
	for id: String in DuelItems.IDS:
		var item := DuelItems.get_item(id)
		var spec := DuelAssembly.spec_for(item)
		assert_int(spec.parts.size()).is_equal(1)
		assert_array(spec.joints).is_empty()
		var part := spec.parts[0]
		assert_str(part.id).is_equal(id)
		assert_bool(part.local_transform == Transform3D.IDENTITY).is_true()
		assert_vector(part.scoring_anchor).is_equal(item.scoring_anchor)
		assert_bool(part.geometry == DuelItems.get_item(id).geometry()).is_true()
		assert_float(part.geometry.volume).is_greater(0.0)
		assert_float(part.geometry.area).is_greater(0.0)
		var total := 0.0
		var state := DuelAssembly.derive(part)
		for shape: DuelItems.Collider in part.colliders:
			total += part.geometry.collider_mass(shape, state.mass)
		assert_float(total).is_equal_approx(item.mass, 0.000001)
		assert_float(state.mass).is_equal(item.mass)
		assert_bool(state.inertia.is_finite()).is_true()
		assert_float(state.inertia[state.inertia.min_axis_index()]).is_greater(0.0)


func test_changing_one_item_mass_does_not_affect_shared_material_damping() -> void:
	var snap := DuelPhysicsCatalog.saved_snapshot()
	var mug_before := DuelAssembly.derive(
		DuelAssembly.spec_for(DuelItems.get_item("mug"), snap).parts[0],
		snap,
	)
	var piggy_before := DuelAssembly.derive(
		DuelAssembly.spec_for(DuelItems.get_item("piggy_bank"), snap).parts[0],
		snap,
	)
	assert_float(mug_before.angular_damp).is_equal(piggy_before.angular_damp)
	assert_float(mug_before.rolling).is_equal(piggy_before.rolling)
	snap.items.mug.parts.mug.mass = 1.5
	var mug_after := DuelAssembly.derive(
		DuelAssembly.spec_for(DuelItems.get_item("mug"), snap).parts[0],
		snap,
	)
	var piggy_after := DuelAssembly.derive(
		DuelAssembly.spec_for(DuelItems.get_item("piggy_bank"), snap).parts[0],
		snap,
	)
	assert_float(mug_after.mass).is_equal(1.5)
	assert_float(mug_after.angular_damp).is_equal(mug_before.angular_damp)
	assert_float(piggy_after.angular_damp).is_equal(piggy_before.angular_damp)
	assert_float(piggy_after.rolling).is_equal(piggy_before.rolling)
	var synthetic := DuelAssembly.PartSpec.custom(
		"custom_ball",
		[DuelItems.Collider.new("ball", Vector3.ONE * 0.08)],
		"rubber_bouncy",
		0.0,
	)
	var derived := DuelAssembly.derive(synthetic, snap)
	assert_float(derived.mass).is_equal_approx(maxf(synthetic.geometry.volume * 500.0, 0.01), 1e-6)


func test_table_and_race_replace_world_damping_without_double_linear_drag() -> void:
	var body := auto_free(DuelBody.new()) as DuelBody
	var item := DuelItems.get_item("penguin_tumbler")
	var mat := DuelPhysicsCatalog.material(item.material)
	var part := DuelPhysicsCatalog.part_profile(item.id, item.id)
	for tabletop: bool in [true, false]:
		body.assemble(item, tabletop)
		assert_int(body.linear_damp_mode).is_equal(RigidBody3D.DAMP_MODE_REPLACE)
		assert_int(body.angular_damp_mode).is_equal(RigidBody3D.DAMP_MODE_REPLACE)
		assert_float(body.angular_damp).is_equal_approx(float(mat.angular_damp), 0.000001)
		if tabletop:
			assert_float(body.linear_damp).is_equal_approx(float(part.air_drag_x), 0.000001)
			body.linear_velocity = Vector3.ONE
			body.angular_velocity = Vector3.RIGHT
			body.apply_resistance(false, DuelRace.STEP)
			assert_vector(body.linear_velocity).is_equal(Vector3.ONE)
			assert_vector(body.angular_velocity).is_equal(Vector3.RIGHT)
		else:
			assert_float(body.linear_damp).is_zero()
			var speed := Vector3(1.5, -2.0, 3.0)
			body.linear_velocity = speed
			body.apply_resistance(false, DuelRace.STEP)
			var drag := Vector3(
				float(part.air_drag_x),
				float(part.air_drag_y),
				float(part.air_drag_x),
			)
			assert_vector(body.linear_velocity).is_equal(
				speed / (Vector3.ONE + drag * DuelRace.STEP)
			)
		body.clear()


func test_rotating_placement_and_direct_release_match_before_first_solver_step() -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	var prep := auto_free(DuelPrepController.new()) as DuelPrepController
	add_child(race)
	add_child(prep)
	var starts: Array[Dictionary] = []
	race.sampled.connect(
		func(step: int, lanes: Array[Dictionary]) -> void:
			if step == 0:
				starts.append(lanes[0]),
	)
	var attempt := 0
	for id: String in ["penguin_tumbler", "piggy_bank", "mug", "plunger", "stapler"]:
		attempt += 1
		var item := DuelItems.get_item(id)
		var orientation := Quaternion(Vector3(1, 2, 3).normalized(), 0.64)
		assert_bool(prep.begin(attempt, 2, id, orientation)).is_true()
		for tick: int in prep.remaining_steps - 1:
			prep.step()
		prep.apply_rotation(Quaternion(Vector3.RIGHT, 0.08), Vector3.RIGHT * 3.0, "inner")
		prep.step()
		var pose := prep.pose()
		assert_float(pose.initial_angvel.length()).is_greater(0.0)
		var placement := {
			"player_item": id,
			"player_orientation": orientation,
			"ai_item": "mug",
			"ai_fixture_id": "mug_gp_2",
		}
		assert_bool(race.prepare(17, attempt, placement)).is_true()
		assert_bool(race.adjust(pose)).is_true()
		var prepared: Transform3D = race.telemetry(0).transform
		assert_bool(prepared.origin.is_equal_approx(prep.origin)).is_true()
		var body := race.find_children("*", "DuelBody", false, false)[0] as DuelBody
		for index: int in item.colliders.size():
			var child := body.get_child(index) as CollisionShape3D
			var shape := item.colliders[index]
			var angles := Basis.from_euler(shape.rotation, EULER_ORDER_XYZ)
			assert_bool(child.basis.is_equal_approx(angles)).is_true()
			assert_vector(child.position).is_equal(shape.offset)
		if id == "penguin_tumbler":
			var bottom := item.collider_mass(item.colliders[0]) + item.collider_mass(
				item.colliders[1]
			)
			assert_float(bottom).is_greater(item.mass * 0.5)
			assert_float(item.center_of_mass.y).is_less(item.colliders[0].offset.y)
		if id == "piggy_bank":
			var ear := body.get_child(9) as CollisionShape3D
			var expected := Basis(Vector3.RIGHT, 0.3) * Basis(Vector3.BACK, 0.35)
			assert_bool(ear.basis.is_equal_approx(expected)).is_true()
		assert_bool(race.release()).is_true()
		await race.sampled
		var start: Dictionary = starts.back()
		assert_vector(start.center_world).is_equal(prepared * item.center_of_mass)
		assert_vector(start.spin).is_equal(pose.initial_angvel)
		assert_vector(start.velocity).is_equal(Vector3.ZERO)
		race.clear()
		assert_bool(race.prepare_single(id, pose)).is_true()
		assert_bool(race.release()).is_true()
		await race.sampled
		assert_dict(starts.back()).is_equal(start)
		race.clear()


func test_synthetic_multipart_specs_derive_and_assemble_without_catalog_item() -> void:
	var catalog_fingerprint_before := DuelRace.fingerprint()
	assert_int(catalog_fingerprint_before.length()).is_equal(64)
	for spec: DuelAssembly.AssemblySpec in [
		DuelAssembly.synthetic_overtake(),
		DuelAssembly.synthetic_wall_rebound(),
		DuelAssembly.synthetic_jointed(),
	]:
		assert_int(spec.parts.size()).is_equal(2)
		for part: DuelAssembly.PartSpec in spec.parts:
			assert_str(part.id).is_not_empty()
			assert_object(part.geometry).is_not_null()
			var body := auto_free(DuelBody.new()) as DuelBody
			body.assemble_part(part)
			assert_object(body.item).is_null()
			assert_str(body.part_id()).is_equal(part.id)
			assert_bool(body.can_sleep).is_false()
			assert_float(body.mass).is_greater(0.0)
			assert_vector(body.deck_recovery(Transform3D.IDENTITY)).is_equal(Vector3.ZERO)
			body.respond_to_deck(false)
			body.launch(Vector3(0.0, 0.0, 1.0), Vector3.ZERO)
			assert_bool(body.freeze).is_false()
			body.clear()
	var jointed := DuelAssembly.synthetic_jointed()
	assert_int(jointed.joints.size()).is_equal(1)
	assert_object(jointed.part_by_id(jointed.joints[0].parent_id)).is_not_null()
	assert_object(jointed.part_by_id(jointed.joints[0].child_id)).is_not_null()
	# 合成多部件装配不得污染目录物理指纹。
	assert_str(DuelRace.fingerprint()).is_equal(catalog_fingerprint_before)
