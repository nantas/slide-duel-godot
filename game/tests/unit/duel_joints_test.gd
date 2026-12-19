extends GdUnitTestSuite

const LENGTH := 0.156
const ANCHOR := Vector3(0, 0.15, 0)
const ORIGIN := Vector3(0, 0, 4)
const AXES := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]


func test_invalid_joint_in_second_lane_leaves_both_lanes_empty() -> void:
	var race := _race()
	var valid := _sticks("rope", Vector3.DOWN * 0.02)
	var invalid := DuelAssembly.synthetic_jointed()
	invalid.joints[0].kind = "unknown"
	var launches: Array[Dictionary] = [
		DuelAssembly.synthetic_launch(valid, 0),
		DuelAssembly.synthetic_launch(invalid, 1),
	]
	assert_bool(race.prepare_assemblies([valid, invalid], launches)).is_false()
	assert_int(race.state).is_equal(DuelRace.State.EMPTY)
	assert_dict(race.launch_record()).is_empty()
	assert_array(race.find_children("*", "Joint3D", false, false)).is_empty()
	assert_int(race.find_children("*", "DuelBody", false, false).size()).is_equal(2)
	assert_str(race.prepare_error).is_not_empty()
	for lane: int in 2:
		assert_array(race.lane_joint_states(lane)).is_empty()
		assert_array(race.lane_bodies(lane)[0].get_collision_exceptions()).is_empty()
		assert_int(race.lane_bodies(lane)[0].get_child_count()).is_zero()
	assert_bool(race.prepare_assemblies([valid], [launches[0]])).is_true()
	assert_str(race.prepare_error).is_empty()


func test_invalid_joint_endpoints_parameters_and_frames_reject_before_mount() -> void:
	var race := _race()
	var spec := _sticks("pin")
	var launch := DuelAssembly.synthetic_launch(spec, 0)
	var bad: Array[DuelAssembly.JointSpec] = [
		null,
		DuelAssembly.JointSpec.new("a", "a"),
		DuelAssembly.JointSpec.new("", "b"),
		DuelAssembly.JointSpec.new("a", ""),
		DuelAssembly.JointSpec.new("missing", "b"),
		DuelAssembly.JointSpec.new("a", "missing"),
		DuelAssembly.JointSpec.new("a", "b", "pin", Transform3D(Basis.IDENTITY, Vector3.INF)),
	]
	for length: float in [0.0, -0.1, NAN, INF]:
		var rope := DuelAssembly.JointSpec.new("a", "b", "rope")
		rope.length = length
		bad.append(rope)
	for axis: Vector3 in [Vector3.ZERO, Vector3(1e-7, 0, 0), Vector3.INF]:
		var hinge := DuelAssembly.JointSpec.new("a", "b", "hinge")
		hinge.axis = axis
		bad.append(hinge)
	for limits: Vector2 in [Vector2(0.3, -0.3), Vector2(NAN, 0), Vector2(0, INF)]:
		var hinge := DuelAssembly.JointSpec.new("a", "b", "hinge")
		hinge.limit_enabled = true
		hinge.lower_limit = limits.x
		hinge.upper_limit = limits.y
		bad.append(hinge)
	var pin := DuelAssembly.JointSpec.new("a", "b", "pin")
	pin.anchor_a = Vector3(NAN, 0, 0)
	bad.append(pin)
	var ball := DuelAssembly.JointSpec.new("a", "b", "ball")
	ball.anchor_b = Vector3.INF
	bad.append(ball)
	for joint: DuelAssembly.JointSpec in bad:
		spec.joints[0] = joint
		assert_bool(race.prepare_assemblies([spec], [launch])).is_false()
		assert_str(race.prepare_error).is_not_empty()
		assert_int(race.state).is_equal(DuelRace.State.EMPTY)
		assert_array(race.lane_joints(0)).is_empty()
		assert_array(race.lane_joint_states(0)).is_empty()
		assert_int(race.lane_bodies(0).size()).is_equal(1)
	spec.joints = [DuelAssembly.JointSpec.new("a", "b"), DuelAssembly.JointSpec.new("b", "a")]
	assert_bool(race.prepare_assemblies([spec], [launch])).is_false()
	spec.joints.pop_back()
	spec.parts[1].id = "a"
	assert_bool(race.prepare_assemblies([spec], [launch])).is_false()
	assert_int(race.find_children("*", "DuelBody", false, false).size()).is_equal(2)


func test_bad_part_overrides_and_duplicate_joint_ids_fail_before_collision_exceptions() -> void:
	var race := _race()
	var spec := _sticks("rope", Vector3.RIGHT * 0.1)
	var launch := DuelAssembly.synthetic_launch(spec, 0, ORIGIN)
	for invalid: Dictionary in [
		{ "part_transforms": { "a": Transform3D(Basis.IDENTITY, Vector3.INF) } },
		{ "part_velocities": { "b": Vector3(NAN, 0, 0) } },
		{ "part_spins": { "a": Vector3.INF } },
	]:
		assert_bool(race.prepare_assemblies([spec], [launch.merged(invalid, true)])).is_false()
		assert_str(race.prepare_error).is_not_empty()
	var third := DuelAssembly.synthetic_jointed().parts[0]
	spec.parts.append(third)
	spec.joints.append(
		DuelAssembly.JointSpec.new("b", third.id, "pin", Transform3D.IDENTITY, "link")
	)
	assert_bool(race.prepare_assemblies([spec], [launch])).is_false()
	assert_array(race.lane_bodies(0)[0].get_collision_exceptions()).is_empty()
	assert_array(race.lane_joint_states(0)).is_empty()
	assert_int(race.state).is_equal(DuelRace.State.EMPTY)


func test_slack_rope_drop_matches_freefall_then_settles_identically_in_fresh_worlds() -> void:
	await get_tree().physics_frame
	var first := _drop()
	var second := _drop()
	var bodies := first.lane_bodies(0)
	var repeated := second.lane_bodies(0)
	var freefall_error := 0.0
	var peak := 0.0
	var distance := 0.0
	var identical := true
	for step: int in range(1, 181):
		await get_tree().physics_frame
		distance = _distance(bodies)
		if step <= 9:
			var ideal := 0.02 + 4.9 * step * (step + 1) / 3600.0
			freefall_error = maxf(freefall_error, absf(distance - ideal))
		peak = maxf(peak, distance)
		identical = identical and _bytes(bodies) == _bytes(repeated)
	print(
		"drop freefall=%.9f peak=%.9f final=%.9f m stop=%d"
		% [freefall_error, peak, distance, first.steps]
	)
	assert_bool(identical).is_true()
	assert_int(first.state).is_equal(DuelRace.State.FINISHED)
	assert_int(second.steps).is_equal(first.steps)
	assert_float(freefall_error).is_less_equal(0.0001)
	assert_float(peak - LENGTH).is_less_equal(0.002)
	assert_float(absf(distance - LENGTH)).is_less_equal(0.0005)
	assert_float(first.max_joint_stretch(0)).is_equal_approx(maxf(0.0, peak - LENGTH), 0.000001)


func test_rope_has_radial_limit_in_six_directions_without_added_energy() -> void:
	await get_tree().physics_frame
	var races: Array[DuelRace] = []
	var peaks: Array[float] = []
	var max_energy := 0.0
	var finite := true
	for direction: Vector3 in [
		Vector3.RIGHT,
		Vector3.UP,
		Vector3.DOWN,
		Vector3.BACK,
		Vector3(1, 1, 0),
		Vector3.ONE,
	]:
		var axis := direction.normalized()
		var race := _race()
		var spec := _sticks("rope", axis * 0.02)
		var launch := DuelAssembly.synthetic_launch(
			spec,
			0,
			ORIGIN,
			Vector3.ZERO,
			Vector3.ZERO,
			{ "b": axis * 1.5 },
		)
		_release_isolated(race, spec, launch)
		races.append(race)
		peaks.append(0.0)
	for step: int in 90:
		await get_tree().physics_frame
		for index: int in races.size():
			var bodies := races[index].lane_bodies(0)
			var b := bodies[1]
			peaks[index] = maxf(peaks[index], _distance(bodies))
			var spin := b.global_basis.transposed() * b.angular_velocity
			var energy := 0.5 * (
				b.mass * b.linear_velocity.length_squared() + spin.dot(b.inertia * spin)
			)
			finite = finite and is_finite(energy) and b.global_transform.is_finite()
			max_energy = maxf(max_energy, energy)
	var spread := float(peaks.max()) - float(peaks.min())
	print("rope peaks=%s m spread=%.9f m KE=%.9f J" % [peaks, spread, max_energy])
	assert_bool(finite).is_true()
	assert_float(max_energy).is_less_equal(0.56251)
	assert_float(spread).is_less_equal(0.002)
	for index: int in races.size():
		assert_dict(races[index].first_anomaly()).is_empty()
		assert_float(absf(peaks[index] - LENGTH)).is_less_equal(0.002)
		assert_float(races[index].max_joint_stretch(0)).is_equal_approx(
			maxf(0.0, peaks[index] - LENGTH),
			0.000001,
		)


func test_pin_ball_and_hinge_rotation_axes_and_optional_limits() -> void:
	await get_tree().physics_frame
	var races: Array[DuelRace] = []
	var peaks: Array[float] = []
	var cases := [
		{ "kind": "pin", "free": AXES },
		{ "kind": "ball", "free": AXES },
		{ "kind": "hinge", "axis": Vector3.RIGHT, "free": [Vector3.RIGHT] },
		{ "kind": "hinge", "axis": Vector3.BACK, "free": [Vector3.BACK] },
		{ "kind": "hinge", "axis": Vector3.BACK, "free": [], "limit": true },
		{ "kind": "fixed", "free": [] },
	]
	for config: Dictionary in cases:
		for axis: Vector3 in AXES:
			var race := _race()
			var spec := _sticks(config.kind)
			var joint := spec.joints[0]
			joint.axis = config.get("axis", Vector3.BACK)
			joint.limit_enabled = config.get("limit", false)
			joint.lower_limit = -0.3
			joint.upper_limit = 0.3
			var spin := axis * 3.0
			var launch := DuelAssembly.synthetic_launch(
				spec,
				0,
				ORIGIN,
				Vector3.ZERO,
				Vector3.ZERO,
				{ "b": -spin.cross(ANCHOR) },
				{ "b": spin },
			)
			_release_isolated(race, spec, launch)
			assert_vector(race.lane_joints(0)[0].position).is_equal(
				launch.transform.origin + ANCHOR
			)
			races.append(race)
			peaks.append(0.0)
	for step: int in 90:
		await get_tree().physics_frame
		for index: int in races.size():
			var b := races[index].lane_bodies(0)[1]
			var angle := b.basis.get_rotation_quaternion().angle_to(Quaternion.IDENTITY)
			peaks[index] = maxf(peaks[index], angle)
	for row: int in cases.size():
		var config: Dictionary = cases[row]
		var errors: Array[float] = []
		for column: int in AXES.size():
			var index := row * AXES.size() + column
			var race := races[index]
			assert_dict(race.first_anomaly()).is_empty()
			var limited: bool = config.get("limit", false) and AXES[column] == config.axis
			if AXES[column] in config.free:
				assert_float(peaks[index]).is_greater(3.0)
			elif limited:
				assert_float(peaks[index]).is_between(0.28, 0.35)
			else:
				assert_float(peaks[index]).is_less(0.01)
			errors.append(race.max_joint_stretch(0))
			assert_float(race.max_joint_stretch(0)).is_less(0.005 if limited else 0.001)
		print(
			"%s axis=%s limit=%s peaks=%s rad anchor=%s m"
			% [
				config.kind,
				config.get("axis", "-"),
				config.get("limit", false),
				peaks.slice(row * 3, row * 3 + 3),
				errors,
			]
		)


func test_rotating_group_synchronizes_anchor_velocities_before_first_impulse() -> void:
	var race := _race()
	var spec := _sticks("rope", Vector3.RIGHT * LENGTH)
	var spin := Vector3.UP * 6.0
	var launch := DuelAssembly.synthetic_launch(spec, 0, ORIGIN, Vector3.ZERO, spin)
	assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
	var bodies := race.lane_bodies(0)
	for body: DuelBody in bodies:
		body.gravity_scale = 0.0
		body.angular_damp = 0.0
	var views := race.lane_joint_states(0)
	assert_bool(views.is_read_only()).is_true()
	assert_bool(is_same(views, race.lane_joint_states(0))).is_true()
	assert_array(race.lane_joints(0)).is_empty()
	var view := views[0]
	assert_str(view.id).is_equal("link")
	assert_str(view.kind).is_equal("rope")
	assert_str(view.parent_id).is_equal("a")
	assert_str(view.child_id).is_equal("b")
	assert_float(view.length).is_equal(LENGTH)
	assert_bool(race.release()).is_true()
	await race.sampled
	var pivot: Vector3 = launch.transform.origin + ANCHOR
	var velocities: Array[Vector3] = []
	for body: DuelBody in bodies:
		var center := body.global_transform * body.center_of_mass
		velocities.append(body.linear_velocity + body.angular_velocity.cross(pivot - center))
	var error := velocities[0].distance_to(velocities[1])
	assert_float(error).is_less_equal(0.001)
	assert_float(bodies[1].linear_velocity.z).is_equal_approx(-0.468, 0.001)
	await race.sampled
	assert_int(race.steps).is_equal(1)
	assert_vector(view.anchor_a_world).is_equal(bodies[0].global_transform * ANCHOR)
	assert_vector(view.anchor_b_world).is_equal(bodies[1].global_transform * ANCHOR)
	assert_float(view.distance).is_equal(_distance(bodies))
	assert_float(absf(view.distance - LENGTH)).is_less_equal(0.001)
	print("spin shared velocity error=%.9f m/s step1=%.9f m" % [error, view.distance])


func test_offset_com_and_per_part_override_use_launch_frame() -> void:
	var race := _race()
	var spec := DuelAssembly.spec_for(DuelItems.get_item("hotdog"))
	var spin := Vector3.UP * 6.0
	var velocity := Vector3.FORWARD
	var launch := DuelAssembly.synthetic_launch(
		spec,
		0,
		ORIGIN,
		velocity,
		spin,
		{ "sausage": Vector3.ZERO },
	)
	launch.transform.basis = Basis(Vector3.RIGHT, PI / 2.0)
	assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
	assert_bool(race.release()).is_true()
	await race.sampled
	var bodies := race.lane_bodies(0)
	var expected := velocity + spin.cross(Vector3.FORWARD * 0.025)
	assert_bool(bodies[0].linear_velocity.is_equal_approx(expected)).is_true()
	assert_vector(bodies[1].linear_velocity).is_equal(Vector3.ZERO)


func test_hinge_frame_uses_local_axis_and_legacy_frame_remains_assembly_relative() -> void:
	var race := _race()
	for axis: Vector3 in [
		Vector3.FORWARD,
		Vector3.BACK,
		Vector3.UP,
		Vector3.DOWN,
		Vector3(3, 4, -2),
	]:
		var spec := _sticks("hinge")
		spec.joints[0].axis = axis
		spec.parts[0].local_transform.basis = Basis(Vector3.RIGHT, 0.4)
		var launch := DuelAssembly.synthetic_launch(spec, 0, ORIGIN)
		launch.transform.basis = Basis(Vector3.UP, 0.7)
		assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
		var joint := race.lane_joints(0)[0] as HingeJoint3D
		var a := race.lane_bodies(0)[0]
		assert_bool(joint.basis.z.is_equal_approx(a.basis * axis.normalized())).is_true()
		assert_vector(joint.position).is_equal(a.transform * ANCHOR)
		race.clear()
	var legacy := DuelAssembly.synthetic_jointed()
	var original := DuelAssembly.synthetic_launch(legacy, 0, ORIGIN)
	assert_bool(race.prepare_assemblies([legacy], [original])).is_true()
	var view := race.lane_joint_states(0)[0]
	assert_vector(view.anchor_a_world).is_equal(original.transform.origin)
	assert_vector(view.anchor_b_world).is_equal(original.transform.origin)
	assert_float(view.distance).is_zero()


func test_rope_collision_exception_controls_contacts_and_clears_on_reuse() -> void:
	var race := _race()
	for exclude: bool in [true, false]:
		var spec := _sticks("rope", Vector3.RIGHT * 0.05)
		spec.joints[0].exclude_nodes_from_collision = exclude
		var launch := DuelAssembly.synthetic_launch(spec, 0, ORIGIN)
		_release_isolated(race, spec, launch)
		var bodies := race.lane_bodies(0)
		assert_bool(bodies[0].get_collision_exceptions().has(bodies[1])).is_equal(exclude)
		await race.sampled
		await race.sampled
		assert_bool(bodies[1].contacts > 0).is_equal(not exclude)
		race.clear()
		assert_array(bodies[0].get_collision_exceptions()).is_empty()


func test_coincident_rope_uses_predicted_direction_and_both_masses() -> void:
	var race := _race()
	var spec := _sticks("rope")
	spec.joints[0].length = 0.02
	var launch := DuelAssembly.synthetic_launch(
		spec,
		0,
		ORIGIN,
		Vector3.ZERO,
		Vector3.ZERO,
		{ "b": Vector3.DOWN * 2.4 },
	)
	assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
	var bodies := race.lane_bodies(0)
	for body: DuelBody in bodies:
		body.gravity_scale = 0.0
	assert_bool(race.release()).is_true()
	await race.sampled
	await race.sampled
	assert_float(_distance(bodies)).is_equal_approx(0.02, 0.000001)
	assert_float(bodies[0].linear_velocity.y).is_equal_approx(-0.6, 0.00001)
	assert_float(bodies[1].linear_velocity.y).is_equal_approx(-1.8, 0.00001)


func test_five_remounts_clear_mixed_constraints_before_extra_bodies() -> void:
	var race := _race()
	var persistent := race.lane_bodies(0)[0]
	var base_children := race.get_child_count()
	var signals := _connections(race)
	for attempt: int in range(1, 6):
		var spec := _sticks("rope", Vector3.RIGHT * LENGTH)
		var other := _sticks("pin", Vector3.RIGHT * LENGTH)
		other.parts[0].id = "c"
		other.parts[1].id = "d"
		for part: DuelAssembly.PartSpec in other.parts:
			part.local_transform.origin.z += 0.2
			spec.parts.append(part)
		spec.joints.append(DuelAssembly.JointSpec.new("b", "c", "hinge"))
		spec.joints.append(DuelAssembly.JointSpec.new("c", "d", "pin"))
		var launch := DuelAssembly.synthetic_launch(spec, 0, ORIGIN)
		assert_bool(race.prepare_assemblies([spec], [launch], "synthetic", attempt)).is_true()
		assert_int(race.launch_record().attempt).is_equal(attempt)
		assert_int(race.lane_bodies(0).size()).is_equal(4)
		assert_int(race.lane_joint_states(0).size()).is_equal(3)
		assert_int(race.lane_joints(0).size()).is_equal(2)
		var stale := race.lane_joint_states(0)[0]
		var exits: Array[String] = []
		for joint: Joint3D in race.lane_joints(0):
			joint.tree_exiting.connect(
				func() -> void:
					exits.append("joint"),
			)
		for extra: DuelBody in race.lane_bodies(0).slice(1):
			extra.tree_exiting.connect(
				func() -> void:
					assert_array(persistent.get_collision_exceptions()).is_empty()
					assert_array(race.lane_joint_states(0)).is_empty()
					exits.append("body"),
			)
		assert_bool(race.release()).is_true()
		await race.sampled
		await race.sampled
		race.clear()
		await get_tree().process_frame
		assert_array(exits).is_equal(["joint", "joint", "body", "body", "body"])
		assert_float(stale.distance).is_zero()
		assert_int(race.get_child_count()).is_equal(base_children)
		assert_int(race.find_children("*", "DuelBody", false, false).size()).is_equal(2)
		assert_array(race.find_children("*", "Joint3D", false, false)).is_empty()
		assert_array(race.lane_bodies(0)).is_equal([persistent])
		assert_array(persistent.get_collision_exceptions()).is_empty()
		assert_int(persistent.get_child_count()).is_zero()
		assert_float(race.max_joint_stretch(0)).is_zero()
		assert_array(_connections(race)).is_equal(signals)


func test_restarting_in_settled_callback_cannot_finish_replacement_attempt() -> void:
	var race := _race()
	var spec := _sticks("rope", Vector3.RIGHT * 0.1)
	var launch := DuelAssembly.synthetic_launch(spec, 0, ORIGIN)
	var attempts: Array[int] = []
	var completed: Array[int] = []
	race.finished.connect(
		func(record: Dictionary) -> void:
			completed.append(record.attempt),
	)
	race.lane_settled.connect(
		func(_lane: int) -> void:
			attempts.append(race.launch_record().attempt)
			if attempts.size() == 1:
				race.clear()
				_start_quiet(race, spec, launch, 8),
	)
	_start_quiet(race, spec, launch, 7)
	for tick: int in 70:
		await get_tree().physics_frame
		if not completed.is_empty():
			break
	assert_array(attempts).is_equal([7, 8])
	assert_array(completed).is_equal([8])
	assert_int(race.launch_record().attempt).is_equal(8)
	assert_int(race.steps).is_equal(DuelRace.QUIET_STEPS)
	assert_int(race.state).is_equal(DuelRace.State.FINISHED)


func _start_quiet(
	race: DuelRace,
	spec: DuelAssembly.AssemblySpec,
	launch: Dictionary,
	attempt: int,
) -> void:
	assert_bool(race.prepare_assemblies([spec], [launch], "synthetic", attempt)).is_true()
	for body: DuelBody in race.lane_bodies(0):
		body.gravity_scale = 0.0
	assert_bool(race.release()).is_true()


func _connections(race: DuelRace) -> Array[int]:
	var counts: Array[int] = []
	for event: Signal in [
		race.contact,
		race.wall_bounce,
		race.motion,
		race.lane_settled,
		race.sampled,
		race.anomaly_detected,
		race.finished,
	]:
		counts.append(event.get_connections().size())
	return counts


func _race() -> DuelRace:
	var world := auto_free(SubViewport.new()) as SubViewport
	world.own_world_3d = true
	add_child(world)
	var race := auto_free(DuelRace.new()) as DuelRace
	world.add_child(race)
	return race


func _sticks(kind: String, separation: Vector3 = Vector3.ZERO) -> DuelAssembly.AssemblySpec:
	var spec := DuelAssembly.AssemblySpec.new()
	spec.id = "sticks"
	for id: String in ["a", "b"]:
		var center := separation * (-0.5 if id == "a" else 0.5)
		spec.parts.append(
			DuelAssembly
			.PartSpec
			.custom(
				id,
				[
					DuelItems.Collider.new("cuboid", Vector3(0.031, 0.134, 0.031)),
					DuelItems.Collider.new("ball", Vector3.ONE * 0.016, ANCHOR),
				],
				"soap_wax",
				0.5,
				Transform3D(Basis.IDENTITY, center),
			)
		)
	var joint := DuelAssembly.JointSpec.new("a", "b", kind, Transform3D.IDENTITY, "link")
	joint.anchor_a = ANCHOR
	joint.anchor_b = ANCHOR
	joint.use_anchors = true
	if kind == "rope":
		joint.length = LENGTH
	spec.joints.append(joint)
	return spec


func _release_isolated(
	race: DuelRace,
	spec: DuelAssembly.AssemblySpec,
	launch: Dictionary,
	gravity := false,
) -> void:
	assert_bool(race.prepare_assemblies([spec], [launch])).is_true()
	var bodies := race.lane_bodies(0)
	# 固定 A，隔离材质阻力与重力，保留实际装配惯量和 Jolt 积分。
	for body: DuelBody in bodies:
		body.assembly.drag = Vector3.ZERO
		body.assembly.rolling = 0.0
		body.angular_damp = 0.0
		body.gravity_scale = 1.0 if gravity else 0.0
	race.sampled.connect(
		func(_step: int, _lanes: Array[Dictionary]) -> void:
			bodies[0].freeze = true,
		CONNECT_ONE_SHOT,
	)
	assert_bool(race.release()).is_true()


func _drop() -> DuelRace:
	var race := _race()
	var spec := _sticks("rope", Vector3.DOWN * 0.02)
	_release_isolated(race, spec, DuelAssembly.synthetic_launch(spec, 0, ORIGIN), true)
	return race


func _distance(bodies: Array[DuelBody]) -> float:
	return (bodies[0].global_transform * ANCHOR).distance_to(bodies[1].global_transform * ANCHOR)


func _bytes(bodies: Array[DuelBody]) -> PackedByteArray:
	var data := PackedByteArray()
	for body: DuelBody in bodies:
		data.append_array(
			var_to_bytes([body.transform, body.linear_velocity, body.angular_velocity])
		)
	return data
