class_name DuelJointBridge
extends RefCounted

const JOLT_FORCE_CEILING := 1e6

var _joint: Joint3D
var _body_a: RigidBody3D
var _body_b: RigidBody3D
var _spec: DuelConstraintSpec
var _frame_a_world := Transform3D.IDENTITY


static func create_legacy_joint(
	parent: Node3D,
	spec: DuelAssembly.JointSpec,
	frame: Transform3D,
	a: Node3D,
	b: Node3D,
) -> Joint3D:
	var joint: Joint3D
	match spec.kind:
		"pin", "ball":
			joint = PinJoint3D.new()
		"hinge":
			var hinge := HingeJoint3D.new()
			hinge.set_flag(HingeJoint3D.FLAG_USE_LIMIT, spec.limit_enabled)
			hinge.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, spec.lower_limit)
			hinge.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, spec.upper_limit)
			var z := spec.axis.normalized()
			var up := Vector3.RIGHT if absf(z.y) > 0.99 else Vector3.UP
			frame.basis *= Basis.looking_at(-z, up)
			joint = hinge
		"fixed":
			var fixed := Generic6DOFJoint3D.new()
			fixed.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
			fixed.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
			fixed.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
			joint = fixed
		_:
			return null
	if not spec.id.is_empty():
		joint.name = spec.id
	joint.transform = frame
	joint.exclude_nodes_from_collision = spec.exclude_nodes_from_collision
	parent.add_child(joint)
	joint.node_a = joint.get_path_to(a)
	joint.node_b = joint.get_path_to(b)
	return joint


static func is_oblique_cylindrical(spec: DuelConstraintSpec) -> bool:
	return spec.kind == "cylindrical" and absf(spec.inclination_angle) > 1e-5


static func _clamped_limit(value: float) -> float:
	if is_inf(value) or value > JOLT_FORCE_CEILING:
		return JOLT_FORCE_CEILING
	return maxf(value, 0.0)


func bind(
	parent: Node3D,
	spec: DuelConstraintSpec,
	body_a: RigidBody3D,
	body_b: RigidBody3D,
) -> Joint3D:
	_spec = spec
	_body_a = body_a
	_body_b = body_b
	_joint = _create_joint(spec)
	if _joint == null:
		return null
	_joint.name = "constraint_%s" % spec.id
	_joint.exclude_nodes_from_collision = false
	parent.add_child(_joint)
	var saved_b := body_b.global_transform
	_frame_a_world = body_a.global_transform * spec.frame_a
	var frame_b_spec := spec.frame_b
	if spec.kind == "ball_socket" and spec.twist_limits_enabled:
		var twist_mid := 0.5 * (spec.twist_lower_angle + spec.twist_upper_angle)
		frame_b_spec = spec.frame_b * Transform3D(Basis(Vector3.RIGHT, -twist_mid), Vector3.ZERO)
	var frame_b_world := body_b.global_transform * frame_b_spec
	if spec.kind not in ["weld"] and not _frame_a_world.is_equal_approx(frame_b_world):
		var aligned_b := _frame_a_world * frame_b_spec.affine_inverse()
		body_b.global_transform = aligned_b
		PhysicsServer3D.body_set_state(
			body_b.get_rid(),
			PhysicsServer3D.BODY_STATE_TRANSFORM,
			aligned_b,
		)
	_joint.global_transform = _joint_transform(spec, _frame_a_world)
	_joint.node_a = _joint.get_path_to(body_a)
	_joint.node_b = _joint.get_path_to(body_b)
	if not spec.align_on_mount and spec.kind != "weld":
		body_b.global_transform = saved_b
		PhysicsServer3D.body_set_state(
			body_b.get_rid(),
			PhysicsServer3D.BODY_STATE_TRANSFORM,
			saved_b,
		)
	return _joint


func release() -> void:
	if not is_instance_valid(_joint):
		return
	_joint.node_a = NodePath()
	_joint.node_b = NodePath()
	_joint.queue_free()
	_joint = null
	_body_a = null
	_body_b = null


func joint() -> Joint3D:
	return _joint


func sync_actuators(
	cmd_lin_vel: float,
	cmd_lin_target: float,
	cmd_ang_vel: float,
	cmd_ang_target: float,
) -> void:
	if not is_instance_valid(_joint):
		return
	if _joint is HingeJoint3D:
		var hinge := _joint as HingeJoint3D
		var is_motor := _spec.angular_actuator.type == DuelConstraintSpec.ActuatorType.MOTOR
		hinge.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, is_motor)
		if is_motor:
			hinge.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, -cmd_ang_vel)
			hinge.set_param(
				HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE,
				_clamped_limit(_spec.angular_actuator.motor_max_force),
			)
		return
	if not _joint is Generic6DOFJoint3D:
		return
	var generic := _joint as Generic6DOFJoint3D
	if _spec.kind in ["hinge", "cylindrical"]:
		var ang_type := _spec.angular_actuator.type
		generic.set_flag_x(
			Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_MOTOR,
			ang_type == DuelConstraintSpec.ActuatorType.MOTOR,
		)
		generic.set_flag_x(
			Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_SPRING,
			ang_type == DuelConstraintSpec.ActuatorType.SERVO,
		)
		if ang_type == DuelConstraintSpec.ActuatorType.MOTOR:
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_TARGET_VELOCITY,
				-cmd_ang_vel,
			)
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_ANGULAR_DRIVE_TORQUE_LIMIT,
				_clamped_limit(_spec.angular_actuator.motor_max_force),
			)
		elif ang_type == DuelConstraintSpec.ActuatorType.SERVO:
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_ANGULAR_SPRING_STIFFNESS,
				_spec.angular_actuator.responsiveness,
			)
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_ANGULAR_SPRING_DAMPING,
				2.0 * sqrt(maxf(_spec.angular_actuator.responsiveness, 0.0)),
			)
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_ANGULAR_DRIVE_TORQUE_LIMIT,
				_clamped_limit(_spec.angular_actuator.servo_max_force),
			)
			generic.set_angular_target_rotation(Quaternion(Vector3.RIGHT, cmd_ang_target))
	if _spec.kind in ["prismatic", "cylindrical"] and not is_oblique_cylindrical(_spec):
		var lin_type := _spec.linear_actuator.type
		generic.set_flag_x(
			Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_MOTOR,
			lin_type == DuelConstraintSpec.ActuatorType.MOTOR,
		)
		generic.set_flag_x(
			Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_SPRING,
			lin_type == DuelConstraintSpec.ActuatorType.SERVO,
		)
		if lin_type == DuelConstraintSpec.ActuatorType.MOTOR:
			generic.set_param_x(Generic6DOFJoint3D.PARAM_LINEAR_MOTOR_TARGET_VELOCITY, cmd_lin_vel)
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_LINEAR_DRIVE_FORCE_LIMIT,
				_clamped_limit(_spec.linear_actuator.motor_max_force),
			)
		elif lin_type == DuelConstraintSpec.ActuatorType.SERVO:
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_LINEAR_SPRING_STIFFNESS,
				_spec.linear_actuator.responsiveness,
			)
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_LINEAR_SPRING_DAMPING,
				2.0 * sqrt(maxf(_spec.linear_actuator.responsiveness, 0.0)),
			)
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_LINEAR_SPRING_EQUILIBRIUM_POINT,
				cmd_lin_target,
			)
			generic.set_param_x(
				Generic6DOFJoint3D.PARAM_LINEAR_DRIVE_FORCE_LIMIT,
				_clamped_limit(_spec.linear_actuator.servo_max_force),
			)


func configure_generic(joint: Generic6DOFJoint3D, spec: DuelConstraintSpec) -> void:
	for axis: int in 3:
		_set_linear_axis(joint, axis, false, 0.0, 0.0)
		_set_angular_axis(joint, axis, false, 0.0, 0.0)
	var locked_linear: PackedInt32Array = []
	var locked_angular: PackedInt32Array = []
	match spec.kind:
		"ball_socket", "universal":
			locked_linear = [0, 1, 2]
			if spec.kind == "universal":
				locked_angular = [0]
		"hinge":
			locked_linear = [0, 1, 2]
			locked_angular = [1, 2]
		"prismatic":
			locked_linear = [1, 2]
			locked_angular = [0, 1, 2]
		"cylindrical":
			locked_linear = [2] if is_oblique_cylindrical(spec) else [1, 2]
			locked_angular = [1, 2]
		"plane":
			locked_linear = [0]
		"weld", "rigid":
			locked_linear = [0, 1, 2]
			locked_angular = [0, 1, 2]
	for axis: int in locked_linear:
		_set_linear_axis(joint, axis, true, 0.0, 0.0)
	for axis: int in locked_angular:
		_set_angular_axis(joint, axis, true, 0.0, 0.0)
	if spec.kind in ["prismatic", "cylindrical"] and not is_oblique_cylindrical(spec):
		_set_linear_axis(joint, 0, spec.limits_enabled, spec.lower_limit, spec.upper_limit)
	if spec.kind == "hinge":
		_set_angular_axis(joint, 0, spec.limits_enabled, spec.lower_angle, spec.upper_angle)
	elif spec.kind == "cylindrical":
		_set_angular_axis(joint, 0, spec.angular_limits_enabled, spec.lower_angle, spec.upper_angle)
	if spec.kind == "universal" and spec.limits_enabled:
		_set_angular_axis(joint, 1, true, -spec.max_angle, spec.max_angle)
		_set_angular_axis(joint, 2, true, -spec.max_angle, spec.max_angle)


func _create_joint(spec: DuelConstraintSpec) -> Joint3D:
	if spec.kind in ["no_collision", "spring", "torsion_spring", "rope", "rod"]:
		return null
	match spec.kind:
		"ball_socket":
			if not spec.limits_enabled and not spec.twist_limits_enabled:
				return PinJoint3D.new()
			var cone := ConeTwistJoint3D.new()
			cone.set_param(
				ConeTwistJoint3D.PARAM_SWING_SPAN,
				spec.upper_angle if spec.limits_enabled else PI,
			)
			var twist_span := (
				0.5 * (spec.twist_upper_angle - spec.twist_lower_angle)
				if spec.twist_limits_enabled
				else PI
			)
			cone.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, twist_span)
			return cone
		"hinge":
			if spec.angular_actuator.type != DuelConstraintSpec.ActuatorType.SERVO:
				var hinge := HingeJoint3D.new()
				hinge.set_flag(HingeJoint3D.FLAG_USE_LIMIT, spec.limits_enabled)
				hinge.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -spec.upper_angle)
				hinge.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, -spec.lower_angle)
				return hinge
			return Generic6DOFJoint3D.new()
		_:
			return Generic6DOFJoint3D.new()


func _joint_transform(spec: DuelConstraintSpec, frame: Transform3D) -> Transform3D:
	if spec.kind == "hinge" and _joint is HingeJoint3D:
		return Transform3D(Basis(-frame.basis.z, frame.basis.y, frame.basis.x), frame.origin)
	if is_oblique_cylindrical(spec):
		return Transform3D(frame.basis * Basis(Vector3.BACK, spec.inclination_angle), frame.origin)
	return frame


func _set_linear_axis(
	joint: Generic6DOFJoint3D,
	axis: int,
	enabled: bool,
	lower: float,
	upper: float,
) -> void:
	match axis:
		0:
			joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, enabled)
			joint.set_param_x(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, lower)
			joint.set_param_x(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, upper)
		1:
			joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, enabled)
			joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, lower)
			joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, upper)
		2:
			joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, enabled)
			joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, lower)
			joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, upper)


func _set_angular_axis(
	joint: Generic6DOFJoint3D,
	axis: int,
	enabled: bool,
	lower: float,
	upper: float,
) -> void:
	match axis:
		0:
			joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, enabled)
			joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, lower)
			joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, upper)
		1:
			joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, enabled)
			joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, lower)
			joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, upper)
		2:
			joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, enabled)
			joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, lower)
			joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, upper)
