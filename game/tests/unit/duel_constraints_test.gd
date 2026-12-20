extends GdUnitTestSuite

const KINDS := [
	"ball_socket",
	"hinge",
	"prismatic",
	"cylindrical",
	"spring",
	"torsion_spring",
	"universal",
	"rope",
	"rod",
	"plane",
	"weld",
	"rigid",
	"no_collision",
]

var _heard: Array[String] = []
var _intensities: Array[float] = []


func before_test() -> void:
	_heard.clear()
	_intensities.clear()


func after_test() -> void:
	DuelPhysicsCatalog.clear_draft()


func test_invalid_constraint_is_atomic_and_catalog_v2_validates_frames_and_diffs() -> void:
	var race := _race()
	var valid := _constraint_assembly("hinge")
	var invalid := _constraint_assembly("hinge")
	invalid.constraints[0].kind = "invalid_kind"
	var launches: Array[Dictionary] = [
		DuelAssembly.synthetic_launch(valid, 0),
		DuelAssembly.synthetic_launch(invalid, 1),
	]
	assert_bool(race.prepare_assemblies([valid, invalid], launches)).is_false()
	assert_int(race.state).is_equal(DuelRace.State.EMPTY)
	assert_array(race.lane_joint_states(0)).is_empty()
	assert_array(race.lane_joint_states(1)).is_empty()
	assert_array(race.lane_joints(0)).is_empty()
	assert_object(race.lane_constraint_engine(0)).is_null()

	for bad_raw: Dictionary in [
		{
			"id": "q_str",
			"kind": "weld",
			"part_a": "a",
			"part_b": "b",
			"frame_a": { "quaternion": "bad" },
		},
		{
			"id": "q_zero",
			"kind": "weld",
			"part_a": "a",
			"part_b": "b",
			"frame_a": { "quaternion": [0, 0, 0, 0] },
		},
		{
			"id": "ax_zero",
			"kind": "hinge",
			"part_a": "a",
			"part_b": "b",
			"frame_a": { "axis": [0, 0, 0] },
		},
		{
			"id": "ax_collinear",
			"kind": "hinge",
			"part_a": "a",
			"part_b": "b",
			"frame_a": { "axis": [1, 0, 0], "secondary_axis": [2, 0, 0] },
		},
		{
			"id": "left_handed",
			"kind": "rigid",
			"part_a": "a",
			"part_b": "b",
			"frame_b": { "basis": { "x": [1, 0, 0], "y": [0, 1, 0], "z": [0, 0, -1] } },
		},
	]:
		var parsed := DuelConstraintSpec.from_catalog_dict(bad_raw)
		assert_str(parsed.validation_error(["a", "b"])).is_not_empty()

	var base_cat := DuelPhysicsCatalog.saved_snapshot().duplicate(true)
	base_cat.items.nunchaku.parts["ring_mid"] = base_cat.items.nunchaku.parts.stick_a.duplicate(
		true
	)
	var v2_cat := base_cat.duplicate(true)
	v2_cat["schema_version"] = 2
	v2_cat.items.nunchaku["constraints"] = [
		{
			"id": "link_a_b",
			"kind": "hinge",
			"part_a": "stick_a",
			"part_b": "stick_b",
			"limits_enabled": true,
			"lower_angle": -0.4,
			"upper_angle": 0.4,
		},
	]
	assert_str(DuelPhysicsCatalog.validate_snapshot(v2_cat)).is_empty()

	var cat_diff := DuelPhysicsCatalog.diff_snapshots(base_cat, v2_cat)
	assert_array(cat_diff.affected_items).is_equal(["nunchaku"])
	assert_bool(cat_diff.constraints.has("nunchaku:link_a_b")).is_true()
	assert_array(cat_diff.affected_parts).is_equal(
		[
			{ "item_id": "nunchaku", "part_id": "stick_a" },
			{ "item_id": "nunchaku", "part_id": "stick_b" },
		]
	)

	var disallowed := v2_cat.duplicate(true)
	disallowed.items.nunchaku.constraints[0]["lower_limit"] = -0.4
	assert_str(DuelPhysicsCatalog.validate_snapshot(disallowed)).is_not_empty()


func test_constraint_composition_matrix_accepts_compatible_and_rejects_duplicate_buckets() -> void:
	for valid_combo: Array in [
		["hinge", "torsion_spring"],
		["prismatic", "spring"],
		["spring", "torsion_spring"],
		["hinge", "rope"],
		["hinge", "no_collision"],
		["plane", "rod"],
	]:
		var spec := _constraint_assembly(valid_combo[0])
		spec.constraints.append(_make_spec("%s_2" % valid_combo[1], valid_combo[1]))
		assert_str(DuelConstraintSpec.validate_constraints(spec.constraints, ["a", "b"])).is_empty()

	for invalid_combo: Array in [
		["hinge", "weld"],
		["spring", "spring"],
		["torsion_spring", "torsion_spring"],
		["rope", "rope"],
		["no_collision", "no_collision"],
	]:
		var bad_spec := _constraint_assembly(invalid_combo[0])
		bad_spec.constraints.append(_make_spec("%s_dup" % invalid_combo[1], invalid_combo[1]))
		var bad_err := DuelConstraintSpec.validate_constraints(bad_spec.constraints, ["a", "b"])
		assert_str(bad_err).is_not_empty()


func test_spring_and_torsion_spring_restoring_forces_with_default_max_force() -> void:
	var rig_s := _rig_two_bodies(Vector3.ZERO, Vector3(0.32, 0.0, 0.0), true)
	var spring_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "s1",
			"kind": "spring",
			"part_a": "a",
			"part_b": "b",
			"free_length": 0.16,
			"stiffness": 90.0,
			"damping": 12.0,
			"limits_enabled": true,
			"min_length": 0.12,
			"max_length": 0.34,
		}
	)
	assert_bool(is_inf(spring_spec.max_force)).is_true()
	assert_str(rig_s.engine.configure(rig_s.root, _specs([spring_spec]), rig_s.bodies)).is_empty()
	await _step_rig(rig_s.engine, 90)
	var final_dist: float = rig_s.a.global_position.distance_to(rig_s.b.global_position)
	assert_float(absf(final_dist - 0.16)).is_less(0.03)

	var rig_t := _rig_two_bodies(Vector3.ZERO, Vector3(0.2, 0.0, 0.0), true)
	rig_t.b.global_transform = Transform3D(Basis(Vector3.RIGHT, 0.7), Vector3(0.2, 0.0, 0.0))
	PhysicsServer3D.body_set_state(
		rig_t.b.get_rid(),
		PhysicsServer3D.BODY_STATE_TRANSFORM,
		rig_t.b.global_transform,
	)
	var torsion_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "ts1",
			"kind": "torsion_spring",
			"part_a": "a",
			"part_b": "b",
			"stiffness": 15.0,
			"damping": 3.0,
			"limits_enabled": true,
			"max_angle": 0.45,
		}
	)
	assert_bool(is_inf(torsion_spec.max_force)).is_true()
	assert_str(rig_t.engine.configure(rig_t.root, _specs([torsion_spec]), rig_t.bodies)).is_empty()
	await _step_rig(rig_t.engine, 10)
	assert_float(rig_t.engine.views()[0].angle).is_less_equal(0.48)
	await _step_rig(rig_t.engine, 80)
	assert_float(rig_t.engine.views()[0].angle).is_less(0.12)


func test_rope_winch_stall_restitution_and_rod_bilateral_cone_limits() -> void:
	# Rope slack does not push; winch retracts; low winch_force emits winch_stall.
	var rig_slack := _rig_two_bodies(Vector3.ZERO, Vector3(0.10, 0.0, 0.0), true)
	var slack_spec := DuelConstraintSpec.from_catalog_dict(
		{ "id": "rope_slack", "kind": "rope", "part_a": "a", "part_b": "b", "length": 0.25 }
	)
	var slack_err: String = rig_slack.engine.configure(
		rig_slack.root,
		_specs([slack_spec]),
		rig_slack.bodies,
	)
	assert_str(slack_err).is_empty()
	await _step_rig(rig_slack.engine, 15)
	assert_float(rig_slack.a.global_position.distance_to(rig_slack.b.global_position)).is_between(
		0.09,
		0.11,
	)

	var rig_winch := _rig_two_bodies(Vector3.ZERO, Vector3(0.28, 0.0, 0.0), true)
	var winch_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "rope_winch",
			"kind": "rope",
			"part_a": "a",
			"part_b": "b",
			"length": 0.28,
			"winch_enabled": true,
			"winch_target": 0.14,
			"winch_speed": 0.35,
			"winch_responsiveness": 30.0,
		}
	)
	var winch_err: String = rig_winch.engine.configure(
		rig_winch.root,
		_specs([winch_spec]),
		rig_winch.bodies,
	)
	assert_str(winch_err).is_empty()
	await _step_rig(rig_winch.engine, 75)
	assert_float(rig_winch.a.global_position.distance_to(rig_winch.b.global_position)).is_less(0.17)

	var rig_stall := _rig_two_bodies(Vector3.ZERO, Vector3(0.21, 0.0, 0.0), true)
	rig_stall.b.linear_velocity = Vector3(2.5, 0.0, 0.0)
	var stall_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "rope_stall",
			"kind": "rope",
			"part_a": "a",
			"part_b": "b",
			"length": 0.20,
			"winch_enabled": true,
			"winch_target": 0.15,
			"winch_speed": 0.2,
			"winch_force": 0.2,
		}
	)
	var stall_err: String = rig_stall.engine.configure(
		rig_stall.root,
		_specs([stall_spec]),
		rig_stall.bodies,
	)
	assert_str(stall_err).is_empty()
	var saw_stall := false
	for _i: int in 10:
		await _step_rig(rig_stall.engine, 1)
		for ev: Dictionary in rig_stall.engine.drain_events():
			if ev.get("event_type") == "winch_stall":
				saw_stall = true
	assert_bool(saw_stall).is_true()

	# Rope restitution bounces outward separation velocity back inward.
	var rig_bounce := _rig_two_bodies(Vector3.ZERO, Vector3(0.201, 0.0, 0.0), true)
	rig_bounce.b.linear_velocity = Vector3(1.2, 0.0, 0.0)
	var bounce_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "rope_bounce",
			"kind": "rope",
			"part_a": "a",
			"part_b": "b",
			"length": 0.20,
			"restitution": 0.8,
		}
	)
	var b_err: String = rig_bounce.engine.configure(
		rig_bounce.root,
		_specs([bounce_spec]),
		rig_bounce.bodies,
	)
	assert_str(b_err).is_empty()
	await _step_rig(rig_bounce.engine, 2)
	assert_float(rig_bounce.b.linear_velocity.x).is_less(-0.3)

	# Rod holds bilateral distance under compression and clamps limit_angle0 & limit_angle1.
	var rig_rod := _rig_two_bodies(Vector3.ZERO, Vector3(0.24, 0.0, 0.0), true)
	rig_rod.b.linear_velocity = Vector3(-1.0, 0.9, 0.0)
	rig_rod.b.angular_velocity = Vector3(0.0, 0.0, 4.0)
	var rod_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "rod_cone",
			"kind": "rod",
			"part_a": "a",
			"part_b": "b",
			"length": 0.24,
			"limits_enabled": true,
			"limit_angle0": 0.32,
			"limit_angle1": 0.35,
		}
	)
	var rig_rod_err: String = rig_rod.engine.configure(
		rig_rod.root,
		_specs([rod_spec]),
		rig_rod.bodies,
	)
	assert_str(rig_rod_err).is_empty()
	await _step_rig(rig_rod.engine, 45)
	var d_rod: float = rig_rod.a.global_position.distance_to(rig_rod.b.global_position)
	assert_float(absf(d_rod - 0.24)).is_less(0.015)
	var n_rod: Vector3 = (rig_rod.b.global_position - rig_rod.a.global_position).normalized()
	var ang0 := acos(clampf(rig_rod.a.global_basis.x.normalized().dot(n_rod), -1.0, 1.0))
	var ang1 := acos(clampf(rig_rod.b.global_basis.x.normalized().dot(n_rod), -1.0, 1.0))
	assert_float(ang0).is_less_equal(0.38)
	assert_float(ang1).is_less_equal(0.41)


func test_hinge_limits_restitution_motor_and_godot48_servo_convergence() -> void:
	# 1. HingeJoint3D limits + post_step restitution bounce + limit_hit event.
	var rig_lim := _rig_two_bodies(Vector3.ZERO, Vector3(0.0, 0.0, 0.0), true)
	var lim_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "hinge_lim",
			"kind": "hinge",
			"part_a": "a",
			"part_b": "b",
			"limits_enabled": true,
			"lower_angle": -0.25,
			"upper_angle": 0.30,
			"restitution": 0.75,
		}
	)
	var rig_lim_err: String = rig_lim.engine.configure(
		rig_lim.root,
		_specs([lim_spec]),
		rig_lim.bodies,
	)
	assert_str(rig_lim_err).is_empty()
	var hj := rig_lim.engine.joint_nodes()[0] as HingeJoint3D
	assert_object(hj).is_not_null()
	assert_float(hj.get_param(HingeJoint3D.PARAM_LIMIT_LOWER)).is_equal_approx(-0.30, 1e-4)
	assert_float(hj.get_param(HingeJoint3D.PARAM_LIMIT_UPPER)).is_equal_approx(0.25, 1e-4)
	rig_lim.b.angular_velocity = Vector3(4.0, 0.0, 0.0)
	var saw_limit_hit := false
	var saw_rebound := false
	for _i: int in 25:
		await _step_rig(rig_lim.engine, 1)
		if rig_lim.b.angular_velocity.x < -0.5:
			saw_rebound = true
		for ev: Dictionary in rig_lim.engine.drain_events():
			if ev.get("event_type") == "limit_hit":
				saw_limit_hit = true
	assert_bool(saw_rebound).is_true()
	assert_bool(saw_limit_hit).is_true()

	# 2. Hinge MOTOR sign normalization drives positive X angular velocity.
	var rig_mot := _rig_two_bodies(Vector3.ZERO, Vector3.ZERO, true)
	var mot_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "hinge_mot",
			"kind": "hinge",
			"part_a": "a",
			"part_b": "b",
			"angular_actuator": {
				"type": "motor",
				"target_velocity": 3.0,
				"motor_max_torque": 40.0,
			},
		}
	)
	var rig_mot_err: String = rig_mot.engine.configure(
		rig_mot.root,
		_specs([mot_spec]),
		rig_mot.bodies,
	)
	assert_str(rig_mot_err).is_empty()
	await _step_rig(rig_mot.engine, 30)
	assert_float(rig_mot.b.angular_velocity.x).is_greater(1.5)
	assert_float(rig_mot.engine.views()[0].angle).is_greater(0.4)

	# 3. Hinge Godot 4.8 SERVO (Generic6DOF + ANGULAR_SPRING) converges to +0.55 rad.
	var rig_srv := _rig_two_bodies(Vector3.ZERO, Vector3.ZERO, true)
	var srv_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "hinge_srv",
			"kind": "hinge",
			"part_a": "a",
			"part_b": "b",
			"angular_actuator": {
				"type": "servo",
				"target_value": 0.55,
				"responsiveness": 80.0,
				"servo_max_torque": 50.0,
			},
		}
	)
	var rig_srv_err: String = rig_srv.engine.configure(
		rig_srv.root,
		_specs([srv_spec]),
		rig_srv.bodies,
	)
	assert_str(rig_srv_err).is_empty()
	var gj := rig_srv.engine.joint_nodes()[0] as Generic6DOFJoint3D
	assert_object(gj).is_not_null()
	await _step_rig(rig_srv.engine, 90)
	assert_bool(gj.get_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_SPRING)).is_true()
	assert_float(absf(rig_srv.engine.views()[0].angle - 0.55)).is_less(0.12)


func test_ball_socket_prismatic_oblique_cylindrical_universal_plane_and_rigid_behaviors() -> void:
	# 1. BallSocket asymmetric twist [0.20, 0.60] + friction decay.
	var rig_bs := _rig_two_bodies(Vector3.ZERO, Vector3.ZERO, true)
	var bs_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "bs",
			"kind": "ball_socket",
			"part_a": "a",
			"part_b": "b",
			"limits_enabled": true,
			"upper_angle": 0.35,
			"twist_limits_enabled": true,
			"twist_lower_angle": 0.20,
			"twist_upper_angle": 0.60,
			"max_friction_torque": 4.0,
			"align_on_mount": true,
		}
	)
	assert_str(rig_bs.engine.configure(rig_bs.root, _specs([bs_spec]), rig_bs.bodies)).is_empty()
	rig_bs.b.angular_velocity = Vector3(5.0, 2.0, 0.0)
	await _step_rig(rig_bs.engine, 60)
	assert_float(rig_bs.b.angular_velocity.length()).is_less(0.4)
	var twist_bs := DuelConstraintSolver.measure_twist_angle(
		bs_spec,
		rig_bs.a.global_transform,
		rig_bs.b.global_transform,
	)
	assert_float(twist_bs).is_between(0.14, 0.66)

	# 2. Prismatic SERVO moves along X while locking Y/Z and rotations.
	var rig_pr := _rig_two_bodies(Vector3.ZERO, Vector3.ZERO, true)
	var pr_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "pr",
			"kind": "prismatic",
			"part_a": "a",
			"part_b": "b",
			"limits_enabled": true,
			"lower_limit": -0.05,
			"upper_limit": 0.25,
			"linear_actuator": { "type": "servo", "target_value": 0.16, "responsiveness": 80.0 },
		}
	)
	assert_str(rig_pr.engine.configure(rig_pr.root, _specs([pr_spec]), rig_pr.bodies)).is_empty()
	await _step_rig(rig_pr.engine, 90)
	assert_float(absf(rig_pr.b.global_position.x - 0.16)).is_less(0.03)
	assert_float(absf(rig_pr.b.global_position.y)).is_less(0.01)
	assert_float(absf(rig_pr.b.global_position.z)).is_less(0.01)

	# 3. Oblique Cylindrical (PI/4): slides only along X, rotates around 45-deg XY axis.
	var rig_cyl := _rig_two_bodies(Vector3.ZERO, Vector3.ZERO, true)
	var cyl_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "cyl_oblique",
			"kind": "cylindrical",
			"part_a": "a",
			"part_b": "b",
			"inclination_angle": PI * 0.25,
			"limits_enabled": true,
			"lower_limit": -0.05,
			"upper_limit": 0.22,
			"linear_actuator": { "type": "servo", "target_value": 0.14, "responsiveness": 70.0 },
			"angular_actuator": { "type": "motor", "target_velocity": 3.0 },
		}
	)
	var rig_cyl_err: String = rig_cyl.engine.configure(
		rig_cyl.root,
		_specs([cyl_spec]),
		rig_cyl.bodies,
	)
	assert_str(rig_cyl_err).is_empty()
	rig_cyl.b.linear_velocity = Vector3(0.0, 0.8, 0.5)
	await _step_rig(rig_cyl.engine, 60)
	assert_float(absf(rig_cyl.b.global_position.x - 0.14)).is_less(0.035)
	assert_float(absf(rig_cyl.b.global_position.y)).is_less(0.015)
	assert_float(absf(rig_cyl.b.global_position.z)).is_less(0.015)
	var expected_rot_axis := Vector3(1.0, 1.0, 0.0).normalized()
	assert_float(rig_cyl.b.angular_velocity.normalized().dot(expected_rot_axis)).is_greater(0.95)

	# 4. Universal cone limit + Cardan orthogonality.
	var rig_uni := _rig_two_bodies(Vector3.ZERO, Vector3.ZERO, true)
	var uni_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "uni",
			"kind": "universal",
			"part_a": "a",
			"part_b": "b",
			"limits_enabled": true,
			"max_angle": 0.35,
		}
	)
	var rig_uni_err: String = rig_uni.engine.configure(
		rig_uni.root,
		_specs([uni_spec]),
		rig_uni.bodies,
	)
	assert_str(rig_uni_err).is_empty()
	rig_uni.b.angular_velocity = Vector3(2.0, 3.0, 2.5)
	await _step_rig(rig_uni.engine, 40)
	assert_float(rig_uni.engine.views()[0].angle).is_less_equal(0.40)
	assert_float(absf(rig_uni.a.global_basis.y.dot(rig_uni.b.global_basis.z))).is_less(0.08)

	# 5. Plane bilateral local X == 0 while sliding freely in YZ.
	var rig_pl := _rig_two_bodies(Vector3.ZERO, Vector3.ZERO, true)
	var pl_spec := DuelConstraintSpec.from_catalog_dict(
		{ "id": "pl", "kind": "plane", "part_a": "a", "part_b": "b" }
	)
	assert_str(rig_pl.engine.configure(rig_pl.root, _specs([pl_spec]), rig_pl.bodies)).is_empty()
	rig_pl.b.linear_velocity = Vector3(-0.9, 0.8, -0.6)
	await _step_rig(rig_pl.engine, 30)
	assert_float(absf(rig_pl.b.global_position.x)).is_less(0.01)
	var yz_len := Vector2(rig_pl.b.global_position.y, rig_pl.b.global_position.z).length()
	assert_float(yz_len).is_greater(0.25)

	# 6. Rigid dual-frame align_on_mount true vs false.
	var rig_align := _rig_two_bodies(Vector3.ZERO, Vector3(0.4, 0.2, 0.0), true)
	var align_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "rig_align",
			"kind": "rigid",
			"part_a": "a",
			"part_b": "b",
			"frame_a": { "origin": [0.12, 0.0, 0.0] },
			"frame_b": { "origin": [-0.08, 0.0, 0.0] },
			"align_on_mount": true,
		}
	)
	var align_err: String = rig_align.engine.configure(
		rig_align.root,
		_specs([align_spec]),
		rig_align.bodies,
	)
	assert_str(align_err).is_empty()
	assert_float(rig_align.b.global_position.distance_to(Vector3(0.20, 0.0, 0.0))).is_less(1e-3)

	var rig_keep := _rig_two_bodies(Vector3.ZERO, Vector3(0.4, 0.2, 0.0), true)
	var keep_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "rig_keep",
			"kind": "rigid",
			"part_a": "a",
			"part_b": "b",
			"frame_a": { "origin": [0.12, 0.0, 0.0] },
			"frame_b": { "origin": [-0.08, 0.0, 0.0] },
			"align_on_mount": false,
		}
	)
	var rig_keep_err: String = rig_keep.engine.configure(
		rig_keep.root,
		_specs([keep_spec]),
		rig_keep.bodies,
	)
	assert_str(rig_keep_err).is_empty()
	assert_float(rig_keep.b.global_position.distance_to(Vector3(0.4, 0.2, 0.0))).is_less(1e-3)


func test_dynamic_set_enabled_stops_forces_updates_views_and_refcounts_exceptions() -> void:
	var rig := _rig_two_bodies(Vector3.ZERO, Vector3(0.30, 0.0, 0.0), true)
	var weld_spec := DuelConstraintSpec.from_catalog_dict(
		{ "id": "weld", "kind": "weld", "part_a": "a", "part_b": "b", "exclude_collision": true }
	)
	var nocoll_spec := DuelConstraintSpec.from_catalog_dict(
		{ "id": "nocoll", "kind": "no_collision", "part_a": "a", "part_b": "b" }
	)
	var spring_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "spring_off",
			"kind": "spring",
			"part_a": "a",
			"part_b": "b",
			"enabled": false,
			"exclude_collision": false,
			"free_length": 0.12,
			"stiffness": 80.0,
			"damping": 5.0,
		}
	)
	var cfg_err: String = rig.engine.configure(
		rig.root,
		_specs([weld_spec, nocoll_spec, spring_spec]),
		rig.bodies,
	)
	assert_str(cfg_err).is_empty()
	assert_int(rig.engine.views().size()).is_equal(2)
	assert_bool(rig.engine.views()[1].enabled).is_false()
	assert_bool(rig.a.get_collision_exceptions().has(rig.b)).is_true()

	# Reference count 2 -> 1: disabling weld keeps collision exception active via no_collision!
	assert_bool(rig.engine.set_enabled("weld", false)).is_true()
	assert_bool(rig.engine.views()[0].enabled).is_false()
	assert_bool(rig.a.get_collision_exceptions().has(rig.b)).is_true()

	# Reference count 1 -> 0: disabling no_collision removes exception.
	assert_bool(rig.engine.set_enabled("nocoll", false)).is_true()
	assert_bool(rig.a.get_collision_exceptions().has(rig.b)).is_false()

	# Disabled spring applies ZERO force over 20 steps.
	await _step_rig(rig.engine, 20)
	assert_float(rig.b.linear_velocity.length()).is_less(1e-4)
	assert_float(rig.a.global_position.distance_to(rig.b.global_position)).is_equal_approx(
		0.30,
		1e-3,
	)

	# Enabling initially-disabled spring updates view.enabled and pulls body B inward.
	assert_bool(rig.engine.set_enabled("spring_off", true)).is_true()
	assert_bool(rig.engine.views()[1].enabled).is_true()
	await _step_rig(rig.engine, 30)
	assert_float(rig.a.global_position.distance_to(rig.b.global_position)).is_less(0.22)

	# Disabling spring mid-flight halts any further spring acceleration.
	assert_bool(rig.engine.set_enabled("spring_off", false)).is_true()
	rig.b.linear_velocity = Vector3.ZERO
	await _step_rig(rig.engine, 15)
	assert_float(rig.b.linear_velocity.length()).is_less(1e-4)


func test_two_world_zero_tolerance_replay_historical_round_bin_and_catalog_replay() -> void:
	# 1. Pure single-body race omits parts/constraints and matches legacy round.bin.
	var single_race := _race()
	assert_bool(single_race.prepare_baseline("stapler", "book")).is_true()
	var single_trace := await _trace(single_race)
	var lane0_final: Dictionary = single_trace.record.final[0]
	assert_bool(lane0_final.has("constraints")).is_false()
	assert_bool(lane0_final.has("parts")).is_false()

	var true_historical := {
		"seed": single_trace.record.seed,
		"attempt": single_trace.record.attempt,
		"pose_source": single_trace.record.pose_source,
		"initial": single_trace.record.initial.duplicate(true),
		"stop_steps": single_trace.record.stop_steps.duplicate(true),
		"final": [],
	}
	for lane_dict: Dictionary in single_trace.record.final:
		true_historical.final.append(
			{
				"transform": lane_dict.transform,
				"s": lane_dict.s,
				"velocity": lane_dict.velocity,
				"spin": lane_dict.spin,
				"contacts": lane_dict.contacts,
				"hit_wall": lane_dict.hit_wall,
			}
		)
	assert_dict(DuelReplay.record_difference(true_historical, single_trace.record)).is_empty()

	# 2. Multi-body #12 legacy record lacking parts/constraints stays compatible.
	var nunchaku_race := _race()
	var n_pose := DuelItems.baseline_fixture("nunchaku")
	assert_bool(nunchaku_race.prepare_single("nunchaku", n_pose)).is_true()
	var n_trace := await _trace(nunchaku_race)
	assert_bool((n_trace.record.final[0] as Dictionary).has("parts")).is_true()
	var legacy_multibody: Dictionary = n_trace.record.duplicate(true)
	(legacy_multibody.final[0] as Dictionary).erase("parts")
	assert_dict(DuelReplay.record_difference(legacy_multibody, n_trace.record)).is_empty()

	# 3. Two isolated World3D multi-constraint runs match at zero tolerance + two-phase diffs.
	var first := _race()
	var second := _race()
	var first_spec := _multi_constraint_race_spec()
	var second_spec := _multi_constraint_race_spec()
	assert_bool(
		first.prepare_assemblies([first_spec], [DuelAssembly.synthetic_launch(first_spec, 0)])
	).is_true()
	assert_bool(
		second.prepare_assemblies([second_spec], [DuelAssembly.synthetic_launch(second_spec, 0)])
	).is_true()
	var first_trace := await _trace(first)
	var second_trace := await _trace(second)
	assert_dict(DuelReplay.compare(first_trace, second_trace)).is_empty()

	var mutated_constraint := second_trace.duplicate(true)
	mutated_constraint.samples[1].lanes[0].constraints[1]["stretch"] = 0.123
	var c_diff := DuelReplay.compare(first_trace, mutated_constraint)
	assert_str(str(c_diff.get("constraint_id", ""))).is_equal("spring_aux")
	assert_str(str(c_diff.get("field", ""))).is_equal("stretch")

	var mutated_part := second_trace.duplicate(true)
	mutated_part.samples[1].lanes[0].parts[1]["s"] = 9.99
	var p_diff := DuelReplay.compare(first_trace, mutated_part)
	assert_str(str(p_diff.get("part_id", ""))).is_equal("b")
	assert_str(str(p_diff.get("field", ""))).is_equal("s")

	# 4. Catalog-constrained item replay() roundtrip + scoring_policy = "part".
	var cat_race := _race()
	var snap := DuelPhysicsCatalog.saved_snapshot().duplicate(true)
	snap["schema_version"] = 2
	snap.items.hotdog["scoring_policy"] = "part"
	snap.items.hotdog["scoring_part_id"] = "bun"
	snap.items.hotdog["constraints"] = [
		{ "id": "hd_weld", "kind": "weld", "part_a": "bun", "part_b": "sausage" },
	]
	assert_str(DuelPhysicsCatalog.validate_snapshot(snap)).is_empty()
	DuelPhysicsCatalog.set_draft(snap)
	var hd_pose := DuelItems.baseline_fixture("hotdog")
	assert_bool(cat_race.prepare_single("hotdog", hd_pose)).is_true()
	var cat_first := await _trace(cat_race)
	assert_str(str(cat_first.record.final[0].leading_part_id)).is_equal("bun")
	assert_bool(cat_race.replay(cat_first.record)).is_true()
	var cat_second := await _trace(cat_race)
	DuelPhysicsCatalog.clear_draft()
	assert_dict(DuelReplay.compare(cat_first, cat_second)).is_empty()


func test_baseline_fifteen_fingerprints_signoff_visual_handedness_and_audio_cooldown() -> void:
	var signoff_file := FileAccess.open("res://../docs/physics-signoff.json", FileAccess.READ)
	assert_object(signoff_file).is_not_null()
	var signoff := JSON.parse_string(signoff_file.get_as_text()) as Dictionary
	assert_int(signoff.items.size()).is_equal(4)
	var catalog := DuelPhysicsCatalog.saved_snapshot()
	assert_int(catalog.items.size()).is_equal(15)

	# Verify all 15 items match exact v1-only canonical SHA-256 fingerprints and 4 signoff records.
	var baseline_fps: Dictionary = { }
	for item_id: String in catalog.items:
		var actual_fp := DuelPhysicsCatalog.item_fingerprint(item_id, catalog)
		var v1_fp := _expected_v1_item_fingerprint(item_id, catalog)
		assert_str(actual_fp).is_equal(v1_fp)
		baseline_fps[item_id] = actual_fp
	for item_id: String in signoff.items:
		var record: Dictionary = signoff.items[item_id]
		assert_str(str(record.env_fingerprint)).is_equal(DuelPhysicsCatalog.env_fingerprint())
		assert_str(str(record.item_fingerprint)).is_equal(str(baseline_fps[item_id]))

	# Adding a constraint to nunchaku changes ONLY nunchaku's fingerprint.
	var edited := catalog.duplicate(true)
	edited.items.nunchaku["constraints"] = [
		{ "id": "c_ab", "kind": "weld", "part_a": "stick_a", "part_b": "stick_b" },
	]
	assert_str(DuelPhysicsCatalog.item_fingerprint("nunchaku", edited)).is_not_equal(
		str(baseline_fps["nunchaku"])
	)
	for item_id: String in catalog.items:
		if item_id != "nunchaku":
			assert_str(DuelPhysicsCatalog.item_fingerprint(item_id, edited)).is_equal(
				str(baseline_fps[item_id])
			)

	# DuelModelRig.inspect_parts_binding reports missing & extra nodes accurately.
	var race := _race()
	var spec := _constraint_assembly("hinge")
	assert_bool(race.prepare_assemblies([spec], [DuelAssembly.synthetic_launch(spec, 0)])).is_true()
	var model := auto_free(Node3D.new()) as Node3D
	add_child(model)
	var node_a := Node3D.new()
	node_a.name = "a"
	model.add_child(node_a)
	var extra := Node3D.new()
	extra.name = "extra"
	model.add_child(extra)
	var binding := DuelModelRig.inspect_parts_binding(race, 0, model)
	assert_array(binding.missing_parts).is_equal(["b"])
	assert_array(binding.extra_nodes).is_equal(["extra"])

	# DuelJointVisual 6 modes: visibility and strictly right-handed (det > 0) MultiMesh transforms.
	var expected_modes := {
		"no_collision": DuelJointVisual.Mode.NONE,
		"weld": DuelJointVisual.Mode.NONE,
		"ball_socket": DuelJointVisual.Mode.MARKER,
		"hinge": DuelJointVisual.Mode.MARKER,
		"prismatic": DuelJointVisual.Mode.MARKER,
		"cylindrical": DuelJointVisual.Mode.MARKER,
		"universal": DuelJointVisual.Mode.MARKER,
		"plane": DuelJointVisual.Mode.MARKER,
		"rigid": DuelJointVisual.Mode.MARKER,
		"rope": DuelJointVisual.Mode.ROPE_CHAIN,
		"rod": DuelJointVisual.Mode.ROD_SHAFT,
		"spring": DuelJointVisual.Mode.COIL_SPRING,
		"torsion_spring": DuelJointVisual.Mode.TORSION_COIL,
	}
	for kind: String in expected_modes:
		var visual := auto_free(DuelJointVisual.new(kind)) as DuelJointVisual
		add_child(visual)
		assert_int(visual.mode()).is_equal(expected_modes[kind])
		visual.place(Vector3(0.0, 0.1, 0.0), Vector3(0.12, 0.18, -0.15), 0.24)
		if expected_modes[kind] == DuelJointVisual.Mode.NONE:
			assert_bool(visual.visible).is_false()
		else:
			assert_bool(visual.visible).is_true()
			for idx: int in visual.multimesh.instance_count:
				var inst_xf := visual.multimesh.get_instance_transform(idx)
				assert_float(inst_xf.basis.determinant()).is_greater(0.0)

	# DuelAudioDirector per-lane/constraint cooldown.
	var audio := auto_free(DuelAudioDirector.new()) as DuelAudioDirector
	add_child(audio)
	audio.sound_played.connect(_record_sound)
	audio.sync_stage(DuelMatch.Phase.RACING, 1, 1)
	var event := { "constraint_id": "hinge", "event_type": "limit_hit", "intensity": 0.6 }
	audio.on_race_constraint_event(0, "soap", event)
	audio.on_race_constraint_event(0, "soap", event)
	audio.on_race_constraint_event(1, "soap", event)
	assert_array(_heard).is_equal(["soap", "soap"])
	audio.advance_clock(0.12)
	audio.on_race_constraint_event(0, "soap", event)
	assert_int(_heard.size()).is_equal(3)


func test_rv2_regressions_cardan_sign_oblique_bounce_residuals_and_policies() -> void:
	# F1: Universal non-zero initial Cardan residual converges ya.dot(zb) -> 0 instead of diverging.
	var rig_cardan := _rig_two_bodies(Vector3.ZERO, Vector3.ZERO, true)
	rig_cardan.b.global_basis = Basis(Vector3.RIGHT, 0.55)
	PhysicsServer3D.body_set_state(
		rig_cardan.b.get_rid(),
		PhysicsServer3D.BODY_STATE_TRANSFORM,
		rig_cardan.b.global_transform,
	)
	var cardan_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "uni_cardan",
			"kind": "universal",
			"part_a": "a",
			"part_b": "b",
			"align_on_mount": false,
		}
	)
	assert_str(
		rig_cardan.engine.configure(rig_cardan.root, _specs([cardan_spec]), rig_cardan.bodies)
	).is_empty()
	assert_float(absf(rig_cardan.a.global_basis.y.dot(rig_cardan.b.global_basis.z))).is_greater(0.5)
	assert_bool(bool(rig_cardan.engine.settle_metrics().ready)).is_false()
	await _step_rig(rig_cardan.engine, 45)
	assert_float(absf(rig_cardan.a.global_basis.y.dot(rig_cardan.b.global_basis.z))).is_less(0.05)

	# F2: Oblique cylindrical linear limit restitution preserves pre-PGS incident speed and bounces.
	var rig_ob := _rig_two_bodies(Vector3.ZERO, Vector3(0.205, 0.0, 0.0), true)
	var ob_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "cyl_bounce",
			"kind": "cylindrical",
			"part_a": "a",
			"part_b": "b",
			"inclination_angle": PI * 0.25,
			"align_on_mount": false,
			"limits_enabled": true,
			"lower_limit": -0.25,
			"upper_limit": 0.20,
			"restitution": 0.8,
		}
	)
	assert_str(rig_ob.engine.configure(rig_ob.root, _specs([ob_spec]), rig_ob.bodies)).is_empty()
	rig_ob.b.linear_velocity = Vector3(2.4, 0.0, 0.0)
	await _step_rig(rig_ob.engine, 1)
	assert_float(rig_ob.b.linear_velocity.x).is_less(-1.2)
	assert_bool(
		rig_ob
		.engine
		.drain_events()
		.any(
			func(e: Dictionary) -> bool:
				return e.get("event_type") == "limit_hit",
		)
	).is_true()

	# F5: Rigid (align_on_mount=false), Plane, and Weld residual monitoring & convergence.
	var rig_keep := _rig_two_bodies(Vector3.ZERO, Vector3(0.4, 0.2, 0.0), true)
	var keep_spec := DuelConstraintSpec.from_catalog_dict(
		{
			"id": "rig_keep_converge",
			"kind": "rigid",
			"part_a": "a",
			"part_b": "b",
			"frame_a": { "origin": [0.12, 0.0, 0.0] },
			"frame_b": { "origin": [-0.08, 0.0, 0.0] },
			"align_on_mount": false,
		}
	)
	var keep_err: String = rig_keep.engine.configure(
		rig_keep.root,
		_specs([keep_spec]),
		rig_keep.bodies,
	)
	assert_str(keep_err).is_empty()
	assert_bool(bool(rig_keep.engine.settle_metrics().ready)).is_false()
	await _step_rig(rig_keep.engine, 180)
	assert_float(rig_keep.b.global_position.distance_to(Vector3(0.20, 0.0, 0.0))).is_less(5e-3)
	assert_bool(bool(rig_keep.engine.settle_metrics().ready)).is_true()

	var rig_plane := _rig_two_bodies(Vector3.ZERO, Vector3(0.22, 0.30, -0.20), true)
	var plane_spec := DuelConstraintSpec.from_catalog_dict(
		{ "id": "pl_res", "kind": "plane", "part_a": "a", "part_b": "b", "align_on_mount": false }
	)
	var plane_err: String = rig_plane.engine.configure(
		rig_plane.root,
		_specs([plane_spec]),
		rig_plane.bodies,
	)
	assert_str(plane_err).is_empty()
	assert_bool(bool(rig_plane.engine.settle_metrics().ready)).is_false()
	await _step_rig(rig_plane.engine, 45)
	assert_float(absf(rig_plane.b.global_position.x)).is_less(5e-3)
	assert_bool(bool(rig_plane.engine.settle_metrics().ready)).is_true()

	var rig_weld := _rig_two_bodies(Vector3.ZERO, Vector3(0.30, 0.0, 0.0), true)
	var weld_spec := DuelConstraintSpec.from_catalog_dict(
		{ "id": "weld_res", "kind": "weld", "part_a": "a", "part_b": "b" }
	)
	var weld_err: String = rig_weld.engine.configure(
		rig_weld.root,
		_specs([weld_spec]),
		rig_weld.bodies,
	)
	assert_str(weld_err).is_empty()
	assert_bool(bool(rig_weld.engine.settle_metrics().ready)).is_true()
	rig_weld.b.global_position = Vector3(0.45, 0.0, 0.0)
	PhysicsServer3D.body_set_state(
		rig_weld.b.get_rid(),
		PhysicsServer3D.BODY_STATE_TRANSFORM,
		rig_weld.b.global_transform,
	)
	rig_weld.engine.post_step(1.0 / 60.0)
	assert_bool(bool(rig_weld.engine.settle_metrics().ready)).is_false()
	await _step_rig(rig_weld.engine, 45)
	assert_float(rig_weld.b.global_position.distance_to(Vector3(0.30, 0.0, 0.0))).is_less(5e-3)
	assert_bool(bool(rig_weld.engine.settle_metrics().ready)).is_true()

	# F3: scoring_policy / scoring_part_id / motor_settle_policy invalidate fingerprints & replay.
	var base_snap := DuelPhysicsCatalog.saved_snapshot().duplicate(true)
	var base_hd_fp := DuelPhysicsCatalog.item_fingerprint("hotdog", base_snap)
	var base_sample_fp := DuelRace.sample_fingerprint([{ "item": "hotdog" }], [], base_snap)
	var score_snap := base_snap.duplicate(true)
	score_snap["schema_version"] = 2
	score_snap.items.hotdog["scoring_policy"] = "part"
	score_snap.items.hotdog["scoring_part_id"] = "bun"
	assert_str(DuelPhysicsCatalog.item_fingerprint("hotdog", score_snap)).is_not_equal(base_hd_fp)
	assert_str(DuelRace.sample_fingerprint([{ "item": "hotdog" }], [], score_snap)).is_not_equal(
		base_sample_fp
	)

	var hold_snap := base_snap.duplicate(true)
	hold_snap["schema_version"] = 2
	hold_snap.items.hotdog["motor_settle_policy"] = "hold_on_wrap"
	assert_str(DuelPhysicsCatalog.item_fingerprint("hotdog", hold_snap)).is_not_equal(base_hd_fp)
	assert_str(DuelRace.sample_fingerprint([{ "item": "hotdog" }], [], hold_snap)).is_not_equal(
		base_sample_fp
	)

	var replay_policy_snap := score_snap.duplicate(true)
	replay_policy_snap.items.hotdog["constraints"] = [
		{ "id": "hd_weld", "kind": "weld", "part_a": "bun", "part_b": "sausage" },
	]
	DuelPhysicsCatalog.set_draft(replay_policy_snap)
	var pol_race := _race()
	assert_bool(pol_race.prepare_single("hotdog", DuelItems.baseline_fixture("hotdog"))).is_true()
	var pol_trace := await _trace(pol_race)
	var switched_snap := replay_policy_snap.duplicate(true)
	switched_snap.items.hotdog["scoring_part_id"] = "sausage"
	DuelPhysicsCatalog.set_draft(switched_snap)
	assert_bool(pol_race.replay(pol_trace.record)).is_false()
	DuelPhysicsCatalog.clear_draft()

	# F4 & F6: validate_snapshot strict schema checks and legacy top-level constraint endpoint diff.
	var non_arr := base_snap.duplicate(true)
	non_arr["schema_version"] = 2
	non_arr.items.hotdog["constraints"] = "not_an_array"
	assert_str(DuelPhysicsCatalog.validate_snapshot(non_arr)).is_not_empty()

	var bad_item_key := base_snap.duplicate(true)
	bad_item_key["schema_version"] = 2
	bad_item_key.items.hotdog["unknown_item_field"] = true
	assert_str(DuelPhysicsCatalog.validate_snapshot(bad_item_key)).is_not_empty()

	for nested_bad: Dictionary in [
		{
			"id": "c1",
			"kind": "hinge",
			"part_a": "bun",
			"part_b": "sausage",
			"frame_a": { "bogus": 1 },
		},
		{
			"id": "c1",
			"kind": "hinge",
			"part_a": "bun",
			"part_b": "sausage",
			"angular_actuator": { "type": "motor", "bogus": 1 },
		},
		{
			"id": "c1",
			"kind": "spring",
			"part_a": "bun",
			"part_b": "sausage",
			"visual": { "bogus": 1 },
		},
		{
			"id": "c1",
			"kind": "torsion_spring",
			"part_a": "bun",
			"part_b": "sausage",
			"max_force": 10.0,
			"max_torque": 12.0,
		},
	]:
		var bad_nested := base_snap.duplicate(true)
		bad_nested["schema_version"] = 2
		bad_nested.items.hotdog["constraints"] = [nested_bad]
		assert_str(DuelPhysicsCatalog.validate_snapshot(bad_nested)).is_not_empty()

	var top_before := base_snap.duplicate(true)
	top_before.items.nunchaku.parts["ring_mid"] = top_before.items.nunchaku.parts.stick_a.duplicate(
		true
	)
	var top_after := top_before.duplicate(true)
	var legacy_entry := {
		"id": "legacy_ab",
		"kind": "weld",
		"part_a": "stick_a",
		"part_b": "stick_b",
	}
	top_after["constraints"] = { "legacy_ab": legacy_entry }
	var top_diff := DuelPhysicsCatalog.diff_snapshots(top_before, top_after)
	assert_array(top_diff.affected_parts).is_equal(
		[
			{ "item_id": "nunchaku", "part_id": "stick_a" },
			{ "item_id": "nunchaku", "part_id": "stick_b" },
		]
	)


func test_all_thirteen_constraint_prototypes_appear_in_dropdown_and_settle_cleanly() -> void:
	assert_int(DuelItems.PROTOTYPE_IDS.size()).is_equal(13)
	var shell_scene := load("res://scenes/preview_shell.tscn") as PackedScene
	var shell := auto_free(shell_scene.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=physics_lab&mode=single&item=proto_spring")
	assert_str(shell.active_case_id).is_equal("physics_lab")
	var lab := shell.active_case
	assert_str(str(lab.call("active_mode_title"))).is_equal("单物体验证")
	assert_int(int(lab.call("visible_item_picker_count"))).is_equal(1)
	var expected_item_options := (
		DuelItems.IDS.size() + DuelItems.SAMPLE_IDS.size() + DuelItems.PROTOTYPE_IDS.size()
	)
	assert_int(int(lab.call("item_option_count", 0))).is_equal(expected_item_options)
	assert_str(str(lab.call("selected_item_title", 0))).contains("螺旋弹簧")
	assert_int(int(lab.call("pose_option_count"))).is_equal(1 + DuelItems.PROTOTYPE_POSES.size())
	assert_int(int(lab.call("current_launch_lane_count"))).is_equal(1)
	var panel := lab.find_children("*", "PhysicsLabPanel", true, false)[0] as PhysicsLabPanel
	assert_bool(panel.create_material("proto_mat", "原型材质")).is_false()
	remove_child(shell)

	var ts_race := _race()
	assert_bool(
		ts_race.prepare_single(
			"proto_torsion_spring",
			DuelItems.baseline_fixture("proto_torsion_spring"),
		)
	).is_true()
	DuelModelRig.mount_joints(ts_race, 0)
	var mounted_coil: DuelJointVisual = null
	for child: Node in ts_race.lane_body(0).get_children():
		if child is DuelJointVisual:
			var jv := child as DuelJointVisual
			if jv.mode() == DuelJointVisual.Mode.TORSION_COIL:
				mounted_coil = jv
	assert_object(mounted_coil).is_not_null()
	await get_tree().process_frame
	assert_bool(mounted_coil.visible).is_true()
	assert_float(mounted_coil.multimesh.get_instance_transform(0).basis.determinant()).is_greater(
		0.0
	)

	var proto_race := _race()
	for proto_id: String in DuelItems.PROTOTYPE_IDS:
		var item := DuelItems.get_item(proto_id)
		assert_object(item).is_not_null()
		var spec := DuelAssembly.spec_for(item)
		assert_int(spec.parts.size()).is_equal(2)
		assert_bool(spec.constraints.is_empty()).is_false()
		var part_ids: Array[String] = []
		for p: DuelAssembly.PartSpec in spec.parts:
			part_ids.append(p.id)
		assert_str(DuelConstraintSpec.validate_constraints(spec.constraints, part_ids)).is_empty()
		proto_race.clear()
		var base_pose := DuelItems.baseline_fixture(proto_id)
		assert_bool(proto_race.prepare_single(proto_id, base_pose)).is_true()
		var trace := await _trace(proto_race)
		var lane0: Dictionary = trace.record.final[0]
		assert_bool(bool(lane0.get("settled", false))).is_true()
		assert_bool(bool(lane0.get("anomaly", true))).is_false()


func exclude_flag(joint: DuelAssembly.JointSpec) -> bool:
	return joint.exclude_nodes_from_collision


func _expected_v1_item_fingerprint(item_id: String, snapshot: Dictionary) -> String:
	var item := DuelItems.get_item(item_id)
	var spec := DuelAssembly.spec_for(item, snapshot)
	var config: Array = [item_id, item.dimensions, item.ccd, spec.parts.size(), spec.joints.size()]
	for part: DuelAssembly.PartSpec in spec.parts:
		config.append(
			[
				part.id,
				part.local_transform,
				part.material_id,
				DuelPhysicsCatalog.material_fingerprint(part.material_id, snapshot),
				part.explicit_mass,
				part.gravity_scale,
				part.air_drag,
				part.membrane,
				part.center_of_mass,
				part.scoring_anchor,
				part.ccd,
			]
		)
		for shape: DuelItems.Collider in part.colliders:
			config.append(
				[
					shape.shape,
					shape.half_extents,
					shape.local_transform(),
					shape.border_radius,
					shape.mass_weight,
				]
			)
	for joint: DuelAssembly.JointSpec in spec.joints:
		config.append(
			[
				joint.id,
				joint.kind,
				joint.parent_id,
				joint.child_id,
				joint.local_transform,
				joint.use_anchors,
				joint.anchor_a,
				joint.anchor_b,
				joint.axis,
				joint.length,
				joint.limit_enabled,
				joint.lower_limit,
				joint.upper_limit,
				exclude_flag(joint),
			]
		)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(config))
	return digest.finish().hex_encode()


func _specs(items: Array) -> Array[DuelConstraintSpec]:
	var typed: Array[DuelConstraintSpec] = []
	for entry: Variant in items:
		typed.append(entry as DuelConstraintSpec)
	return typed


func _rig_two_bodies(pos_a: Vector3, pos_b: Vector3, freeze_a := false) -> Dictionary:
	var vp := auto_free(SubViewport.new()) as SubViewport
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	add_child(vp)
	var space := vp.world_3d.space
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY, 0.0)
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_LINEAR_DAMP, 0.0)
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_ANGULAR_DAMP, 0.0)
	var root := Node3D.new()
	vp.add_child(root)
	var body_a := _make_rigid_box(root, space, "a", pos_a, freeze_a)
	var body_b := _make_rigid_box(root, space, "b", pos_b, false)
	var engine := DuelConstraintEngine.new()
	return {
		"vp": vp,
		"root": root,
		"a": body_a,
		"b": body_b,
		"bodies": { "a": body_a, "b": body_b },
		"engine": engine,
	}


func _make_rigid_box(
	parent: Node3D,
	space: RID,
	body_name: String,
	pos: Vector3,
	frozen: bool,
) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = body_name
	body.mass = 0.5
	body.gravity_scale = 0.0
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.linear_damp = 0.0
	body.angular_damp = 0.0
	body.can_sleep = false
	body.freeze = frozen
	var shape_node := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.06, 0.06, 0.06)
	shape_node.shape = box
	body.add_child(shape_node)
	parent.add_child(body)
	PhysicsServer3D.body_set_space(body.get_rid(), space)
	body.global_position = pos
	PhysicsServer3D.body_set_state(
		body.get_rid(),
		PhysicsServer3D.BODY_STATE_TRANSFORM,
		body.global_transform,
	)
	return body


func _step_rig(engine: DuelConstraintEngine, ticks: int) -> void:
	var dt := 1.0 / 60.0
	for _i: int in ticks:
		engine.pre_step(dt, false)
		await get_tree().physics_frame
		engine.post_step(dt)


func _trace(race: DuelRace) -> Dictionary:
	var samples: Array[Dictionary] = []
	var records: Array[Dictionary] = []
	var on_sample := func(step: int, lanes: Array[Dictionary]) -> void:
		samples.append({ "step": step, "lanes": lanes })
	var on_finish := func(record: Dictionary) -> void:
		records.append(record)
	race.sampled.connect(on_sample)
	race.finished.connect(on_finish)
	if race.state == DuelRace.State.READY:
		assert_bool(race.release()).is_true()
	for _tick: int in 1202:
		await get_tree().physics_frame
		if not records.is_empty():
			break
	race.sampled.disconnect(on_sample)
	race.finished.disconnect(on_finish)
	assert_bool(not records.is_empty()).is_true()
	return DuelReplay.trace_for(records[0], samples)


func _race() -> DuelRace:
	var world := auto_free(SubViewport.new()) as SubViewport
	world.own_world_3d = true
	add_child(world)
	var race := auto_free(DuelRace.new()) as DuelRace
	world.add_child(race)
	return race


func _make_spec(id: String, kind: String) -> DuelConstraintSpec:
	var raw := { "id": id, "kind": kind, "part_a": "a", "part_b": "b" }
	if kind in ["rope", "rod"]:
		raw["length"] = 0.2
	elif kind == "spring":
		raw.merge({ "free_length": 0.2, "stiffness": 20.0, "damping": 2.0 })
	elif kind == "torsion_spring":
		raw.merge({ "stiffness": 10.0, "damping": 1.0 })
	return DuelConstraintSpec.from_catalog_dict(raw)


func _constraint_assembly(kind: String) -> DuelAssembly.AssemblySpec:
	var spec := DuelAssembly.AssemblySpec.new()
	spec.id = "constraint_%s" % kind
	for id: String in ["a", "b"]:
		spec.parts.append(
			DuelAssembly
			.PartSpec
			.custom(
				id,
				[DuelItems.Collider.new("cuboid", Vector3(0.03, 0.03, 0.03))],
				"soap_wax",
				0.5,
				Transform3D(Basis.IDENTITY, Vector3(0, 0, 0) if id == "a" else Vector3(0.2, 0, 0)),
			)
		)
	spec.constraints.append(_make_spec(kind, kind))
	return spec


func _multi_constraint_race_spec() -> DuelAssembly.AssemblySpec:
	var spec := _constraint_assembly("hinge")
	spec.constraints[0].frame_a = Transform3D(Basis.IDENTITY, Vector3(0.1, 0.0, 0.0))
	spec.constraints[0].frame_b = Transform3D(Basis.IDENTITY, Vector3(-0.1, 0.0, 0.0))
	spec.constraints.append(
		DuelConstraintSpec.from_catalog_dict(
			{
				"id": "spring_aux",
				"kind": "spring",
				"part_a": "a",
				"part_b": "b",
				"free_length": 0.2,
				"stiffness": 15.0,
				"damping": 2.0,
			}
		)
	)
	spec.constraints.append(
		DuelConstraintSpec.from_catalog_dict(
			{ "id": "rope_guard", "kind": "rope", "part_a": "a", "part_b": "b", "length": 0.25 }
		)
	)
	return spec


func _record_sound(id: String, intensity: float) -> void:
	_heard.append(id)
	_intensities.append(intensity)
