class_name DuelConstraintSolver
extends RefCounted

const PGS_ITERATIONS := 8
const POST_PGS_ITERATIONS := 4
const BOUNCE_SPEED_THRESHOLD := 0.05
const BAUMGARTE := 0.2
const BILATERAL_BAUMGARTE := 0.55
const LIMIT_EPSILON := 0.02

var _specs: Array[DuelConstraintSpec] = []
var _part_ids: Array[String] = []
var _body_by_id: Dictionary = { }
var _proxies: Array[_BodySolverProxy] = []
var _current_lengths: Dictionary = { }
var _cmd_lin_vel: Dictionary = { }
var _cmd_lin_target: Dictionary = { }
var _cmd_ang_vel: Dictionary = { }
var _cmd_ang_target: Dictionary = { }
var _was_taut: Dictionary = { }
var _was_at_limit: Dictionary = { }
var _accum_lin: Dictionary = { }
var _accum_ang: Dictionary = { }
var _step_stretch0: Dictionary = { }
var _step_angle0: Dictionary = { }
var _step_axis0: Dictionary = { }
var _pre_lin_speed: Dictionary = { }
var _pre_ang_speed: Dictionary = { }
var _weld_rel_transform: Dictionary = { }
var _events: Array[Dictionary] = []
var _views: Array[SolverView] = []
var _max_stretch := 0.0
var _max_angular_error := 0.0
var _motor_settle_policy := "coast_on_wrap"


static func measure_twist_angle(
	spec: DuelConstraintSpec,
	ta: Transform3D,
	tb: Transform3D,
) -> float:
	var rot_a := (
		ta.basis * Basis(Vector3.BACK, spec.inclination_angle)
		if DuelJointBridge.is_oblique_cylindrical(spec)
		else ta.basis
	)
	var rot_b := (
		tb.basis * Basis(Vector3.BACK, spec.inclination_angle)
		if DuelJointBridge.is_oblique_cylindrical(spec)
		else tb.basis
	)
	var axis := rot_a.x.normalized()
	var ref_y := rot_a.y.normalized()
	var cur_y := (rot_b.y - axis * axis.dot(rot_b.y)).normalized()
	if cur_y.length_squared() <= 1e-10:
		return 0.0
	return atan2(ref_y.cross(cur_y).dot(axis), clampf(ref_y.dot(cur_y), -1.0, 1.0))


static func _ramp(current: float, target: float, rate: float, dt: float) -> float:
	if is_inf(rate):
		return target
	return move_toward(current, target, rate * dt)


static func _rotation_axis_world(spec: DuelConstraintSpec, ta: Transform3D) -> Vector3:
	if DuelJointBridge.is_oblique_cylindrical(spec):
		return (ta.basis * Basis(Vector3.BACK, spec.inclination_angle)).x.normalized()
	return ta.basis.x.normalized()


static func _measure_view_angle(
	spec: DuelConstraintSpec,
	ta: Transform3D,
	tb: Transform3D,
) -> float:
	if spec.kind in ["hinge", "cylindrical"]:
		return measure_twist_angle(spec, ta, tb)
	if spec.kind in ["torsion_spring", "rigid"]:
		return float(_relative_rotation_axis_angle(ta.basis, tb.basis).angle)
	return acos(clampf(ta.basis.x.normalized().dot(tb.basis.x.normalized()), -1.0, 1.0))


static func _relative_rotation_axis_angle(basis_a: Basis, basis_b: Basis) -> Dictionary:
	var q_rel := (basis_b * basis_a.transposed()).get_rotation_quaternion().normalized()
	if q_rel.w < 0.0:
		q_rel = -q_rel
	var sin_half := Vector3(q_rel.x, q_rel.y, q_rel.z)
	var len := sin_half.length()
	if len <= 1e-7:
		return { "axis": Vector3.ZERO, "angle": 0.0 }
	return { "axis": sin_half / len, "angle": 2.0 * atan2(len, q_rel.w) }


static func _swing_axis_angle(xa: Vector3, xb: Vector3) -> Dictionary:
	var cross := xa.cross(xb)
	var len := cross.length()
	if len <= 1e-7:
		return { "axis": Vector3.ZERO, "angle": 0.0 if xa.dot(xb) >= 0.0 else PI }
	return { "axis": cross / len, "angle": atan2(len, clampf(xa.dot(xb), -1.0, 1.0)) }


static func _relative_anchor_velocity(
	pa: _BodySolverProxy,
	pb: _BodySolverProxy,
	ra: Vector3,
	rb: Vector3,
) -> Vector3:
	return (pb.v + pb.w.cross(rb)) - (pa.v + pa.w.cross(ra))


static func _effective_linear_inv_mass(
	pa: _BodySolverProxy,
	pb: _BodySolverProxy,
	ra: Vector3,
	rb: Vector3,
	n: Vector3,
) -> float:
	return (
		pa.inv_mass + pb.inv_mass
		+ n.dot((pa.inv_inertia * ra.cross(n)).cross(ra) + (pb.inv_inertia * rb.cross(n)).cross(rb))
	)


static func _effective_angular_inv_inertia(
	pa: _BodySolverProxy,
	pb: _BodySolverProxy,
	u: Vector3,
) -> float:
	return u.dot(pa.inv_inertia * u + pb.inv_inertia * u)


func configure(
	specs: Array[DuelConstraintSpec],
	part_ids_in_order: Array[String],
	body_by_id: Dictionary,
	motor_settle_policy: String = "coast_on_wrap",
) -> void:
	_specs = specs.duplicate()
	_part_ids = part_ids_in_order.duplicate()
	_body_by_id = body_by_id.duplicate()
	_motor_settle_policy = motor_settle_policy
	_proxies.clear()
	_views.clear()
	_current_lengths.clear()
	_cmd_lin_vel.clear()
	_cmd_lin_target.clear()
	_cmd_ang_vel.clear()
	_cmd_ang_target.clear()
	_was_taut.clear()
	_was_at_limit.clear()
	_pre_lin_speed.clear()
	_pre_ang_speed.clear()
	_weld_rel_transform.clear()
	for part_id: String in _part_ids:
		var body := _body_by_id.get(part_id) as RigidBody3D
		if body == null:
			continue
		var proxy := _BodySolverProxy.new()
		proxy.body = body
		_proxies.append(proxy)
	_sync_proxies()
	for spec: DuelConstraintSpec in _specs:
		_current_lengths[spec.id] = spec.length
		_cmd_lin_vel[spec.id] = 0.0
		_cmd_lin_target[spec.id] = 0.0
		_cmd_ang_vel[spec.id] = 0.0
		_cmd_ang_target[spec.id] = 0.0
		_was_taut[spec.id] = false
		_was_at_limit[spec.id] = false
		if spec.kind == "weld":
			capture_weld_reference(spec.id)
	refresh_views()


func capture_weld_reference(constraint_id: String) -> void:
	for spec: DuelConstraintSpec in _specs:
		if spec.id != constraint_id or spec.kind != "weld":
			continue
		var a := _body_for(spec.part_a)
		var b := _body_for(spec.part_b)
		if a != null and b != null:
			var ta := a.global_transform * spec.frame_a
			var tb := b.global_transform * spec.frame_b
			_weld_rel_transform[spec.id] = ta.affine_inverse() * tb
		return


func refresh_views() -> void:
	for spec: DuelConstraintSpec in _specs:
		if spec.kind == "no_collision":
			continue
		_update_view(spec)
	_recompute_max_stretch()


func pre_step(dt: float, wrapping_up := false) -> void:
	_events.clear()
	_sync_proxies()
	var ordered := _ordered_specs()
	for spec: DuelConstraintSpec in ordered:
		if not spec.enabled:
			_cmd_lin_vel[spec.id] = 0.0
			_cmd_ang_vel[spec.id] = 0.0
			continue
		if wrapping_up and _motor_settle_policy == "coast_on_wrap":
			_cmd_lin_vel[spec.id] = 0.0
			_cmd_ang_vel[spec.id] = 0.0
		else:
			_cmd_lin_vel[spec.id] = _ramp(
				float(_cmd_lin_vel.get(spec.id, 0.0)),
				spec.linear_actuator.target_velocity,
				spec.linear_actuator.motor_max_acceleration,
				dt,
			)
			_cmd_ang_vel[spec.id] = _ramp(
				float(_cmd_ang_vel.get(spec.id, 0.0)),
				spec.angular_actuator.target_velocity,
				spec.angular_actuator.motor_max_acceleration,
				dt,
			)
			_cmd_lin_target[spec.id] = _ramp(
				float(_cmd_lin_target.get(spec.id, 0.0)),
				spec.linear_actuator.target_value,
				spec.linear_actuator.speed,
				dt,
			)
			_cmd_ang_target[spec.id] = _ramp(
				float(_cmd_ang_target.get(spec.id, 0.0)),
				spec.angular_actuator.target_value,
				spec.angular_actuator.speed,
				dt,
			)
		if spec.kind == "rope" and spec.winch_enabled:
			var current := float(_current_lengths.get(spec.id, spec.length))
			var rate := clampf(
				spec.winch_responsiveness * (spec.winch_target - current),
				-spec.winch_speed,
				spec.winch_speed,
			)
			_current_lengths[spec.id] = maxf(1e-4, current + rate * dt)
	_prepare_step_accumulators(ordered)
	_record_pre_pgs_speeds(ordered)
	for _iteration: int in PGS_ITERATIONS:
		for spec: DuelConstraintSpec in ordered:
			if not spec.enabled:
				continue
			_solve_spring_pgs(spec, dt)
			_solve_torsion_spring_pgs(spec, dt)
			_solve_rod_and_rope_pgs(spec, dt, true)
			_solve_oblique_cylindrical_pgs(spec, dt, true)
			_solve_universal_pgs(spec, dt, true)
	_record_pre_jolt_speeds(ordered)
	_commit_proxies()


func post_step(dt: float) -> void:
	_sync_proxies()
	_max_stretch = 0.0
	var ordered := _ordered_specs()
	_accum_lin.clear()
	_accum_ang.clear()
	for _iteration: int in POST_PGS_ITERATIONS:
		for spec: DuelConstraintSpec in ordered:
			if not spec.enabled:
				continue
			_solve_rod_and_rope_pgs(spec, dt, false)
			_solve_oblique_cylindrical_pgs(spec, dt, false)
			_solve_universal_pgs(spec, dt, false)
	for spec: DuelConstraintSpec in ordered:
		if spec.enabled:
			_apply_limit_restitution(spec)
			_apply_friction(spec, dt)
	_commit_proxies()
	refresh_views()


func settle_metrics() -> Dictionary:
	var ready := _max_stretch <= 5e-3 and _max_angular_error <= 2.5e-2
	for spec: DuelConstraintSpec in _specs:
		if not spec.enabled:
			continue
		if (
			spec.linear_actuator.type == DuelConstraintSpec.ActuatorType.MOTOR
			and absf(float(_cmd_lin_vel.get(spec.id, 0.0))) > 1e-3
		):
			ready = false
		if (
			spec.angular_actuator.type == DuelConstraintSpec.ActuatorType.MOTOR
			and absf(float(_cmd_ang_vel.get(spec.id, 0.0))) > 1e-3
		):
			ready = false
		if (
			spec.kind == "rope" and spec.winch_enabled
			and absf(float(_current_lengths.get(spec.id, spec.length)) - spec.winch_target) > 5e-3
			and spec.winch_speed > 1e-4
		):
			ready = false
	return { "ready": ready, "max_stretch": _max_stretch, "max_angular_error": _max_angular_error }


func actuator_commands(constraint_id: String) -> Dictionary:
	return {
		"lin_vel": float(_cmd_lin_vel.get(constraint_id, 0.0)),
		"lin_target": float(_cmd_lin_target.get(constraint_id, 0.0)),
		"ang_vel": float(_cmd_ang_vel.get(constraint_id, 0.0)),
		"ang_target": float(_cmd_ang_target.get(constraint_id, 0.0)),
	}


func drain_events() -> Array[Dictionary]:
	var result := _events.duplicate()
	_events.clear()
	return result


func views() -> Array[SolverView]:
	return _views


func has_non_finite_state() -> String:
	for proxy: _BodySolverProxy in _proxies:
		if not proxy.v.is_finite() or not proxy.w.is_finite():
			return proxy.body.name
	return ""


func _prepare_step_accumulators(ordered: Array[DuelConstraintSpec]) -> void:
	_accum_lin.clear()
	_accum_ang.clear()
	_step_stretch0.clear()
	_step_angle0.clear()
	_step_axis0.clear()
	for spec: DuelConstraintSpec in ordered:
		if not spec.enabled:
			continue
		var a := _body_for(spec.part_a)
		var b := _body_for(spec.part_b)
		if a == null or b == null:
			continue
		var ta := a.global_transform * spec.frame_a
		var tb := b.global_transform * spec.frame_b
		if spec.kind == "spring":
			_step_stretch0[spec.id] = ta.origin.distance_to(tb.origin) - spec.free_length
		elif spec.kind == "torsion_spring":
			var rel := _relative_rotation_axis_angle(ta.basis, tb.basis)
			_step_angle0[spec.id] = float(rel.angle)
			_step_axis0[spec.id] = rel.axis


func _solve_spring_pgs(spec: DuelConstraintSpec, dt: float) -> void:
	if spec.kind != "spring":
		return
	var a := _body_for(spec.part_a)
	var b := _body_for(spec.part_b)
	if a == null or b == null:
		return
	var ta := a.global_transform * spec.frame_a
	var tb := b.global_transform * spec.frame_b
	var delta := tb.origin - ta.origin
	var distance := delta.length()
	var normal := delta / distance if distance > 1e-6 else ta.basis.x.normalized()
	var pa := _proxy_for(a)
	var pb := _proxy_for(b)
	var ra := ta.origin - pa.world_com
	var rb := tb.origin - pb.world_com
	var k_lin := _effective_linear_inv_mass(pa, pb, ra, rb, normal)
	if k_lin <= 1e-9:
		return
	if spec.stiffness > 0.0 or spec.damping > 0.0:
		var denom := maxf(spec.damping + dt * spec.stiffness, 1e-8)
		var gamma_dt := 1.0 / maxf(dt * denom, 1e-8)
		var beta := (dt * spec.stiffness) / denom
		var stretch0 := float(_step_stretch0.get(spec.id, distance - spec.free_length))
		var vn := _relative_anchor_velocity(pa, pb, ra, rb).dot(normal)
		var old_accum := float(_accum_lin.get(spec.id, 0.0))
		var dl := -(vn + (beta / maxf(dt, 1e-6)) * stretch0 + gamma_dt * old_accum) / (
			k_lin + gamma_dt
		)
		var max_imp := 1e9 if is_inf(spec.max_force) else spec.max_force * dt
		var new_accum := clampf(old_accum + dl, -max_imp, max_imp)
		_accum_lin[spec.id] = new_accum
		_apply_linear_impulse_at(a, b, ta.origin, tb.origin, normal * (new_accum - old_accum))
	if spec.limits_enabled:
		var vn_lim := _relative_anchor_velocity(pa, pb, ra, rb).dot(normal)
		if distance < spec.min_length:
			var err_min := distance - spec.min_length
			var j_min := maxf(0.0, -(vn_lim + BAUMGARTE * err_min / maxf(dt, 1e-6)) / k_lin)
			_apply_linear_impulse_at(a, b, ta.origin, tb.origin, normal * j_min)
		elif distance > spec.max_length:
			var err_max := distance - spec.max_length
			var j_max := minf(0.0, -(vn_lim + BAUMGARTE * err_max / maxf(dt, 1e-6)) / k_lin)
			_apply_linear_impulse_at(a, b, ta.origin, tb.origin, normal * j_max)


func _solve_torsion_spring_pgs(spec: DuelConstraintSpec, dt: float) -> void:
	if spec.kind != "torsion_spring":
		return
	var a := _body_for(spec.part_a)
	var b := _body_for(spec.part_b)
	if a == null or b == null:
		return
	var pa := _proxy_for(a)
	var pb := _proxy_for(b)
	var angle0 := float(_step_angle0.get(spec.id, 0.0))
	var u: Vector3 = _step_axis0.get(spec.id, Vector3.ZERO)
	if u.length_squared() <= 1e-12:
		var ta := a.global_transform * spec.frame_a
		u = ta.basis.x.normalized()
	var k_ang := _effective_angular_inv_inertia(pa, pb, u)
	if k_ang <= 1e-9:
		return
	if spec.stiffness > 0.0 or spec.damping > 0.0:
		var denom := maxf(spec.damping + dt * spec.stiffness, 1e-8)
		var gamma_dt := 1.0 / maxf(dt * denom, 1e-8)
		var beta := (dt * spec.stiffness) / denom
		var w_rel := (pb.w - pa.w).dot(u)
		var old_accum := float(_accum_ang.get(spec.id, 0.0))
		var dl := -(w_rel + (beta / maxf(dt, 1e-6)) * angle0 + gamma_dt * old_accum) / (
			k_ang + gamma_dt
		)
		var max_imp := 1e9 if is_inf(spec.max_force) else spec.max_force * dt
		var new_accum := clampf(old_accum + dl, -max_imp, max_imp)
		_accum_ang[spec.id] = new_accum
		_apply_angular_impulse(a, b, u * (new_accum - old_accum))
	if spec.limits_enabled and angle0 > spec.max_angle:
		var w_lim := (pb.w - pa.w).dot(u)
		var err_ang := angle0 - spec.max_angle
		var j_ang := minf(0.0, -(w_lim + BAUMGARTE * err_ang / maxf(dt, 1e-6)) / k_ang)
		_apply_angular_impulse(a, b, u * j_ang)


func _solve_rod_and_rope_pgs(spec: DuelConstraintSpec, dt: float, is_pre_step: bool) -> void:
	if spec.kind not in ["rod", "rope"]:
		return
	var a := _body_for(spec.part_a)
	var b := _body_for(spec.part_b)
	if a == null or b == null:
		return
	var bilateral_beta := BILATERAL_BAUMGARTE if is_pre_step else 0.0
	var limit_beta := BAUMGARTE if is_pre_step else 0.0
	var ta := a.global_transform * spec.frame_a
	var tb := b.global_transform * spec.frame_b
	var delta := tb.origin - ta.origin
	var distance := delta.length()
	var normal := delta / distance if distance > 1e-6 else ta.basis.x.normalized()
	var target := (
		spec.length
		if spec.kind == "rod"
		else float(_current_lengths.get(spec.id, spec.length))
	)
	var error := distance - target
	var pa := _proxy_for(a)
	var pb := _proxy_for(b)
	var ra := ta.origin - pa.world_com
	var rb := tb.origin - pb.world_com
	var k_lin := _effective_linear_inv_mass(pa, pb, ra, rb, normal)
	if spec.kind == "rope":
		if error <= 0.0:
			if is_pre_step:
				_was_taut[spec.id] = false
			return
		_max_stretch = maxf(_max_stretch, error)
		if k_lin <= 1e-9:
			return
		var vn := _relative_anchor_velocity(pa, pb, ra, rb).dot(normal)
		var entry_vn := float(_pre_lin_speed.get(spec.id, 0.0))
		var v_target := (
			-spec.restitution * entry_vn
			if (is_pre_step and spec.restitution > 0.0 and entry_vn > BOUNCE_SPEED_THRESHOLD)
			else 0.0
		)
		var dl := -((vn - v_target) + bilateral_beta * error / maxf(dt, 1e-6)) / k_lin
		var key := "rope:%s" % spec.id
		var old_accum := float(_accum_lin.get(key, 0.0))
		var new_accum := minf(old_accum + dl, 0.0)
		if spec.winch_enabled and not is_inf(spec.winch_force):
			var cap := -spec.winch_force * dt
			if new_accum < cap - 1e-7:
				if is_pre_step:
					_emit_once("winch_stall", spec, absf(new_accum))
				new_accum = cap
		_accum_lin[key] = new_accum
		_apply_linear_impulse_at(a, b, ta.origin, tb.origin, normal * (new_accum - old_accum))
		if is_pre_step and not bool(_was_taut.get(spec.id, false)):
			_events.append(
				{
					"constraint_id": spec.id,
					"kind": spec.kind,
					"event_type": "rope_taut",
					"intensity": absf(entry_vn),
				}
			)
			_was_taut[spec.id] = true
		return
	_max_stretch = maxf(_max_stretch, absf(error))
	if k_lin > 1e-9:
		var vn_rod := _relative_anchor_velocity(pa, pb, ra, rb).dot(normal)
		var j_rod := -(vn_rod + bilateral_beta * error / maxf(dt, 1e-6)) / k_lin
		_apply_linear_impulse_at(a, b, ta.origin, tb.origin, normal * j_rod)
	if spec.limits_enabled and distance > 1e-5:
		_solve_rod_cone_limit(
			pa,
			pb,
			ra,
			rb,
			ta.basis.x.normalized(),
			normal,
			distance,
			spec.limit_angle0,
			true,
			dt,
			limit_beta,
		)
		_solve_rod_cone_limit(
			pa,
			pb,
			ra,
			rb,
			tb.basis.x.normalized(),
			normal,
			distance,
			spec.limit_angle1,
			false,
			dt,
			limit_beta,
		)


func _solve_rod_cone_limit(
	pa: _BodySolverProxy,
	pb: _BodySolverProxy,
	ra: Vector3,
	rb: Vector3,
	axis_world: Vector3,
	n_rod: Vector3,
	distance: float,
	limit_angle: float,
	is_end_a: bool,
	dt: float,
	beta: float,
) -> void:
	if limit_angle >= PI - 1e-4:
		return
	var c := axis_world.dot(n_rod) - cos(limit_angle)
	if c >= 0.0:
		return
	var tangent := (axis_world - n_rod * axis_world.dot(n_rod)) / maxf(distance, 1e-4)
	var j_va := -tangent
	var j_vb := tangent
	var j_wa := (axis_world.cross(n_rod) - ra.cross(tangent)
		if is_end_a
		else -ra.cross(tangent))
	var j_wb := (rb.cross(tangent)
		if is_end_a
		else axis_world.cross(n_rod) + rb.cross(tangent))
	var c_dot := pa.v.dot(j_va) + pa.w.dot(j_wa) + pb.v.dot(j_vb) + pb.w.dot(j_wb)
	var k_eff := (
		(pa.inv_mass + pb.inv_mass) * tangent.length_squared()
		+ j_wa.dot(pa.inv_inertia * j_wa) + j_wb.dot(pb.inv_inertia * j_wb)
	)
	if k_eff <= 1e-9:
		return
	var lam := maxf(0.0, -(c_dot + beta * c / maxf(dt, 1e-6)) / k_eff)
	pa.v += j_va * (pa.inv_mass * lam)
	pa.w += (pa.inv_inertia * j_wa) * lam
	pb.v += j_vb * (pb.inv_mass * lam)
	pb.w += (pb.inv_inertia * j_wb) * lam


func _solve_oblique_cylindrical_pgs(spec: DuelConstraintSpec, dt: float, is_pre_step: bool) -> void:
	if not DuelJointBridge.is_oblique_cylindrical(spec):
		return
	var a := _body_for(spec.part_a)
	var b := _body_for(spec.part_b)
	if a == null or b == null:
		return
	var bilateral_beta := BILATERAL_BAUMGARTE if is_pre_step else 0.0
	var ta := a.global_transform * spec.frame_a
	var tb := b.global_transform * spec.frame_b
	var pa := _proxy_for(a)
	var pb := _proxy_for(b)
	var ra := ta.origin - pa.world_com
	var rb := tb.origin - pb.world_com
	var delta := tb.origin - ta.origin
	for perp_axis: Vector3 in [ta.basis.y.normalized(), ta.basis.z.normalized()]:
		var perp_err := delta.dot(perp_axis)
		_max_stretch = maxf(_max_stretch, absf(perp_err))
		var k_perp := _effective_linear_inv_mass(pa, pb, ra, rb, perp_axis)
		if k_perp > 1e-9:
			var vn_perp := _relative_anchor_velocity(pa, pb, ra, rb).dot(perp_axis)
			var j_perp := -(vn_perp + bilateral_beta * perp_err / maxf(dt, 1e-6)) / k_perp
			_apply_linear_impulse_at(a, b, ta.origin, tb.origin, perp_axis * j_perp)
	var slide_axis := ta.basis.x.normalized()
	var s_pos := delta.dot(slide_axis)
	var k_slide := _effective_linear_inv_mass(pa, pb, ra, rb, slide_axis)
	if k_slide <= 1e-9:
		return
	if is_pre_step and spec.linear_actuator.type != DuelConstraintSpec.ActuatorType.NONE:
		var vn_act := _relative_anchor_velocity(pa, pb, ra, rb).dot(slide_axis)
		var key := "cyl_lin:%s" % spec.id
		var old_accum := float(_accum_lin.get(key, 0.0))
		var dl := 0.0
		var max_imp := 1e9
		if spec.linear_actuator.type == DuelConstraintSpec.ActuatorType.MOTOR:
			var cmd_v := float(_cmd_lin_vel.get(spec.id, 0.0))
			dl = (cmd_v - vn_act) / k_slide
			max_imp = (
				1e9
				if is_inf(spec.linear_actuator.motor_max_force)
				else spec.linear_actuator.motor_max_force * dt
			)
		else:
			var target_x := float(_cmd_lin_target.get(spec.id, 0.0))
			var kp := spec.linear_actuator.responsiveness
			var kd := 2.0 * sqrt(maxf(kp, 0.0))
			var denom := maxf(kd + dt * kp, 1e-8)
			var gamma_dt := 1.0 / maxf(dt * denom, 1e-8)
			var beta := (dt * kp) / denom
			dl = -(vn_act + (beta / maxf(dt, 1e-6)) * (s_pos - target_x) + gamma_dt * old_accum) / (
				k_slide + gamma_dt
			)
			max_imp = (
				1e9
				if is_inf(spec.linear_actuator.servo_max_force)
				else spec.linear_actuator.servo_max_force * dt
			)
		var new_accum := clampf(old_accum + dl, -max_imp, max_imp)
		_accum_lin[key] = new_accum
		_apply_linear_impulse_at(a, b, ta.origin, tb.origin, slide_axis * (new_accum - old_accum))
	if spec.limits_enabled:
		var vn_lim := _relative_anchor_velocity(pa, pb, ra, rb).dot(slide_axis)
		if s_pos < spec.lower_limit:
			var j_low := maxf(
				0.0,
				-(vn_lim + bilateral_beta * (s_pos - spec.lower_limit) / maxf(dt, 1e-6)) / k_slide,
			)
			_apply_linear_impulse_at(a, b, ta.origin, tb.origin, slide_axis * j_low)
		elif s_pos > spec.upper_limit:
			var j_high := minf(
				0.0,
				-(vn_lim + bilateral_beta * (s_pos - spec.upper_limit) / maxf(dt, 1e-6)) / k_slide,
			)
			_apply_linear_impulse_at(a, b, ta.origin, tb.origin, slide_axis * j_high)


func _solve_universal_pgs(spec: DuelConstraintSpec, dt: float, is_pre_step: bool) -> void:
	if spec.kind != "universal":
		return
	var a := _body_for(spec.part_a)
	var b := _body_for(spec.part_b)
	if a == null or b == null:
		return
	var beta := BAUMGARTE if is_pre_step else 0.0
	var ta := a.global_transform * spec.frame_a
	var tb := b.global_transform * spec.frame_b
	var pa := _proxy_for(a)
	var pb := _proxy_for(b)
	var ya := ta.basis.y.normalized()
	var zb := tb.basis.z.normalized()
	var err_ang := asin(clampf(ya.dot(zb), -1.0, 1.0))
	var cardan_axis := ya.cross(zb)
	var u_c := (
		cardan_axis.normalized()
		if cardan_axis.length_squared() > 1e-10
		else ta.basis.x.normalized()
	)
	var k_c := _effective_angular_inv_inertia(pa, pb, u_c)
	if k_c > 1e-9:
		var w_c := (pb.w - pa.w).dot(u_c)
		var j_c := (-w_c + beta * err_ang / maxf(dt, 1e-6)) / k_c
		_apply_angular_impulse(a, b, u_c * j_c)
	if spec.limits_enabled:
		var xa := ta.basis.x.normalized()
		var xb := tb.basis.x.normalized()
		var swing := acos(clampf(xa.dot(xb), -1.0, 1.0))
		if swing > spec.max_angle:
			var cone_axis := xa.cross(xb)
			if cone_axis.length_squared() > 1e-10:
				var u_s := cone_axis.normalized()
				var k_s := _effective_angular_inv_inertia(pa, pb, u_s)
				if k_s > 1e-9:
					var w_s := (pb.w - pa.w).dot(u_s)
					var j_s := minf(
						0.0,
						-(w_s + beta * (swing - spec.max_angle) / maxf(dt, 1e-6)) / k_s,
					)
					_apply_angular_impulse(a, b, u_s * j_s)


func _record_pre_pgs_speeds(ordered: Array[DuelConstraintSpec]) -> void:
	for spec: DuelConstraintSpec in ordered:
		if not spec.enabled:
			continue
		var a := _body_for(spec.part_a)
		var b := _body_for(spec.part_b)
		if a == null or b == null:
			continue
		var ta := a.global_transform * spec.frame_a
		var tb := b.global_transform * spec.frame_b
		var pa := _proxy_for(a)
		var pb := _proxy_for(b)
		if spec.kind == "rope":
			var d := ta.origin.distance_to(tb.origin)
			var n := (
				(tb.origin - ta.origin) / maxf(d, 1e-6)
				if d > 1e-6
				else ta.basis.x.normalized()
			)
			_pre_lin_speed[spec.id] = _relative_anchor_velocity(
				pa,
				pb,
				ta.origin - pa.world_com,
				tb.origin - pb.world_com,
			).dot(n)
		elif DuelJointBridge.is_oblique_cylindrical(spec):
			var axis_lin := ta.basis.x.normalized()
			_pre_lin_speed[spec.id] = _relative_anchor_velocity(
				pa,
				pb,
				ta.origin - pa.world_com,
				tb.origin - pb.world_com,
			).dot(axis_lin)
		if spec.kind in ["universal", "torsion_spring"]:
			var rel := (
				_relative_rotation_axis_angle(ta.basis, tb.basis)
				if spec.kind == "torsion_spring"
				else _swing_axis_angle(ta.basis.x.normalized(), tb.basis.x.normalized())
			)
			var u: Vector3 = rel.axis
			if u.length_squared() > 1e-10:
				_pre_ang_speed[spec.id] = (pb.w - pa.w).dot(u)


func _record_pre_jolt_speeds(ordered: Array[DuelConstraintSpec]) -> void:
	for spec: DuelConstraintSpec in ordered:
		if not spec.enabled:
			continue
		var a := _body_for(spec.part_a)
		var b := _body_for(spec.part_b)
		if a == null or b == null:
			continue
		var ta := a.global_transform * spec.frame_a
		var tb := b.global_transform * spec.frame_b
		var pa := _proxy_for(a)
		var pb := _proxy_for(b)
		if (
			spec.kind == "prismatic"
			or (spec.kind == "cylindrical" and not DuelJointBridge.is_oblique_cylindrical(spec))
		):
			var axis_lin := ta.basis.x.normalized()
			_pre_lin_speed[spec.id] = _relative_anchor_velocity(
				pa,
				pb,
				ta.origin - pa.world_com,
				tb.origin - pb.world_com,
			).dot(axis_lin)
		if spec.kind in ["hinge", "cylindrical"]:
			var axis_ang := _rotation_axis_world(spec, ta)
			_pre_ang_speed[spec.id] = (pb.w - pa.w).dot(axis_ang)
		elif spec.kind == "ball_socket":
			var rel := _swing_axis_angle(ta.basis.x.normalized(), tb.basis.x.normalized())
			var u: Vector3 = rel.axis
			if u.length_squared() > 1e-10:
				_pre_ang_speed[spec.id] = (pb.w - pa.w).dot(u)


func _apply_limit_restitution(spec: DuelConstraintSpec) -> void:
	var a := _body_for(spec.part_a)
	var b := _body_for(spec.part_b)
	if a == null or b == null:
		return
	var ta := a.global_transform * spec.frame_a
	var tb := b.global_transform * spec.frame_b
	var pa := _proxy_for(a)
	var pb := _proxy_for(b)
	var hit := false
	if spec.kind in ["prismatic", "cylindrical"] and spec.limits_enabled and spec.restitution > 0.0:
		var axis_lin := ta.basis.x.normalized()
		var s_pos := (tb.origin - ta.origin).dot(axis_lin)
		var ra := ta.origin - pa.world_com
		var rb := tb.origin - pb.world_com
		var vn := _relative_anchor_velocity(pa, pb, ra, rb).dot(axis_lin)
		var v_in := float(_pre_lin_speed.get(spec.id, 0.0))
		var k_lin := _effective_linear_inv_mass(pa, pb, ra, rb, axis_lin)
		if k_lin > 1e-9:
			if s_pos <= spec.lower_limit + LIMIT_EPSILON and v_in < -BOUNCE_SPEED_THRESHOLD:
				hit = true
				var target_out := -spec.restitution * v_in
				if vn < target_out:
					_apply_linear_impulse_at(
						a,
						b,
						ta.origin,
						tb.origin,
						axis_lin * ((target_out - vn) / k_lin),
					)
					_emit_limit_hit(spec, absf(v_in))
			elif s_pos >= spec.upper_limit - LIMIT_EPSILON and v_in > BOUNCE_SPEED_THRESHOLD:
				hit = true
				var target_out_hi := -spec.restitution * v_in
				if vn > target_out_hi:
					_apply_linear_impulse_at(
						a,
						b,
						ta.origin,
						tb.origin,
						axis_lin * ((target_out_hi - vn) / k_lin),
					)
					_emit_limit_hit(spec, absf(v_in))
	var ang_enabled := (
		(spec.kind == "hinge" and spec.limits_enabled)
		or (spec.kind == "cylindrical" and spec.angular_limits_enabled)
	)
	var e_ang := spec.angular_restitution if spec.kind == "cylindrical" else spec.restitution
	if ang_enabled and e_ang > 0.0:
		var rot_axis := _rotation_axis_world(spec, ta)
		var ang := measure_twist_angle(spec, ta, tb)
		var wn := (pb.w - pa.w).dot(rot_axis)
		var w_in := float(_pre_ang_speed.get(spec.id, 0.0))
		var k_ang := _effective_angular_inv_inertia(pa, pb, rot_axis)
		if k_ang > 1e-9:
			if ang <= spec.lower_angle + LIMIT_EPSILON and w_in < -BOUNCE_SPEED_THRESHOLD:
				hit = true
				var w_out := -e_ang * w_in
				if wn < w_out:
					_apply_angular_impulse(a, b, rot_axis * ((w_out - wn) / k_ang))
					_emit_limit_hit(spec, absf(w_in))
			elif ang >= spec.upper_angle - LIMIT_EPSILON and w_in > BOUNCE_SPEED_THRESHOLD:
				hit = true
				var w_out_hi := -e_ang * w_in
				if wn > w_out_hi:
					_apply_angular_impulse(a, b, rot_axis * ((w_out_hi - wn) / k_ang))
					_emit_limit_hit(spec, absf(w_in))
	if (
		spec.kind in ["ball_socket", "universal", "torsion_spring"]
		and spec.limits_enabled and spec.restitution > 0.0
	):
		var max_cone := spec.upper_angle if spec.kind == "ball_socket" else spec.max_angle
		var rel := (
			_relative_rotation_axis_angle(ta.basis, tb.basis)
			if spec.kind == "torsion_spring"
			else _swing_axis_angle(ta.basis.x.normalized(), tb.basis.x.normalized())
		)
		var cone_angle := float(rel.angle)
		var u: Vector3 = rel.axis
		var w_in_cone := float(_pre_ang_speed.get(spec.id, 0.0))
		if (
			u.length_squared() > 1e-10 and cone_angle >= max_cone - LIMIT_EPSILON
			and w_in_cone > BOUNCE_SPEED_THRESHOLD
		):
			hit = true
			var k_cone := _effective_angular_inv_inertia(pa, pb, u)
			if k_cone > 1e-9:
				var wn_cone := (pb.w - pa.w).dot(u)
				var w_out_cone := -spec.restitution * w_in_cone
				if wn_cone > w_out_cone:
					_apply_angular_impulse(a, b, u * ((w_out_cone - wn_cone) / k_cone))
					_emit_limit_hit(spec, absf(w_in_cone))
	_was_at_limit[spec.id] = hit


func _emit_limit_hit(spec: DuelConstraintSpec, intensity: float) -> void:
	if not bool(_was_at_limit.get(spec.id, false)):
		_events.append(
			{
				"constraint_id": spec.id,
				"kind": spec.kind,
				"event_type": "limit_hit",
				"intensity": intensity,
			}
		)


func _emit_once(event_type: String, spec: DuelConstraintSpec, intensity: float) -> void:
	for existing: Dictionary in _events:
		if existing.get("constraint_id") == spec.id and existing.get("event_type") == event_type:
			return
	_events.append(
		{
			"constraint_id": spec.id,
			"kind": spec.kind,
			"event_type": event_type,
			"intensity": intensity,
		}
	)


func _apply_friction(spec: DuelConstraintSpec, dt: float) -> void:
	if spec.kind != "ball_socket" or spec.max_friction_torque <= 0.0:
		return
	var a := _body_for(spec.part_a)
	var b := _body_for(spec.part_b)
	if a == null or b == null:
		return
	var pa := _proxy_for(a)
	var pb := _proxy_for(b)
	var relative := pb.w - pa.w
	if relative.length_squared() <= 1e-12:
		return
	var u := relative.normalized()
	var k_ang := _effective_angular_inv_inertia(pa, pb, u)
	if k_ang <= 1e-9:
		return
	var mag := minf(relative.length() / k_ang, spec.max_friction_torque * dt)
	_apply_angular_impulse(a, b, -u * mag)


func _update_view(spec: DuelConstraintSpec) -> void:
	var a := _body_for(spec.part_a)
	var b := _body_for(spec.part_b)
	if a == null or b == null:
		return
	var view := _view_for(spec.id)
	var ta := a.global_transform * spec.frame_a
	var tb := b.global_transform * spec.frame_b
	view.kind = spec.kind
	view.parent_id = spec.part_a
	view.child_id = spec.part_b
	view.enabled = spec.enabled
	view.frame_a_world = ta
	view.frame_b_world = tb
	view.anchor_a_world = ta.origin
	view.anchor_b_world = tb.origin
	var nominal := spec.free_length if spec.kind == "spring" else spec.length
	view.length = nominal
	view.current_length = (
		spec.free_length
		if spec.kind == "spring"
		else float(_current_lengths.get(spec.id, nominal))
	)
	view.distance = ta.origin.distance_to(tb.origin)
	if spec.kind == "plane":
		view.stretch = (tb.origin - ta.origin).dot(ta.basis.x.normalized())
		view.angle = _measure_view_angle(spec, ta, tb)
	elif spec.kind == "weld":
		var rel_xf := _weld_rel_transform.get(spec.id, Transform3D.IDENTITY) as Transform3D
		var tb_exp := ta * rel_xf
		view.stretch = tb.origin.distance_to(tb_exp.origin)
		view.angle = float(_relative_rotation_axis_angle(tb_exp.basis, tb.basis).angle)
	else:
		view.stretch = view.distance - view.current_length
		view.angle = _measure_view_angle(spec, ta, tb)


func _recompute_max_stretch() -> void:
	_max_stretch = 0.0
	_max_angular_error = 0.0
	for spec: DuelConstraintSpec in _specs:
		if not spec.enabled or spec.kind == "no_collision":
			continue
		var a := _body_for(spec.part_a)
		var b := _body_for(spec.part_b)
		if a == null or b == null:
			continue
		var ta := a.global_transform * spec.frame_a
		var tb := b.global_transform * spec.frame_b
		var dist := ta.origin.distance_to(tb.origin)
		match spec.kind:
			"rod":
				_max_stretch = maxf(_max_stretch, absf(dist - spec.length))
				if spec.limits_enabled and dist > 1e-6:
					var u_ab := (tb.origin - ta.origin) / dist
					var a0 := acos(clampf(ta.basis.x.normalized().dot(u_ab), -1.0, 1.0))
					var a1 := acos(clampf((-tb.basis.x.normalized()).dot(-u_ab), -1.0, 1.0))
					_max_angular_error = maxf(_max_angular_error, maxf(0.0, a0 - spec.limit_angle0))
					_max_angular_error = maxf(_max_angular_error, maxf(0.0, a1 - spec.limit_angle1))
			"rope":
				var cur_len := float(_current_lengths.get(spec.id, spec.length))
				_max_stretch = maxf(_max_stretch, maxf(0.0, dist - cur_len))
			"plane":
				var norm_err := absf((tb.origin - ta.origin).dot(ta.basis.x.normalized()))
				_max_stretch = maxf(_max_stretch, norm_err)
			"rigid":
				var ang_err := float(_relative_rotation_axis_angle(ta.basis, tb.basis).angle)
				_max_stretch = maxf(_max_stretch, dist)
				_max_angular_error = maxf(_max_angular_error, ang_err)
			"weld":
				var rel_xf := _weld_rel_transform.get(spec.id, Transform3D.IDENTITY) as Transform3D
				var tb_exp := ta * rel_xf
				var lin_err := tb.origin.distance_to(tb_exp.origin)
				var w_ang_err := float(_relative_rotation_axis_angle(tb_exp.basis, tb.basis).angle)
				_max_stretch = maxf(_max_stretch, lin_err)
				_max_angular_error = maxf(_max_angular_error, w_ang_err)
			"prismatic", "cylindrical":
				var ax := ta.basis.x.normalized()
				var delta := tb.origin - ta.origin
				var s_pos := delta.dot(ax)
				_max_stretch = maxf(_max_stretch, (delta - ax * s_pos).length())
				if spec.limits_enabled:
					var over := maxf(spec.lower_limit - s_pos, s_pos - spec.upper_limit)
					_max_stretch = maxf(_max_stretch, maxf(0.0, over))
			"universal":
				var ya := ta.basis.y.normalized()
				var zb := tb.basis.z.normalized()
				var cardan_err := absf(asin(clampf(ya.dot(zb), -1.0, 1.0)))
				_max_stretch = maxf(_max_stretch, dist)
				_max_angular_error = maxf(_max_angular_error, cardan_err)
			"hinge", "ball_socket":
				_max_stretch = maxf(_max_stretch, dist)
			"spring":
				if spec.limits_enabled:
					var sp_over := maxf(spec.min_length - dist, dist - spec.max_length)
					_max_stretch = maxf(_max_stretch, maxf(0.0, sp_over))
			"torsion_spring":
				if spec.limits_enabled:
					var ts_ang := float(_relative_rotation_axis_angle(ta.basis, tb.basis).angle)
					_max_angular_error = maxf(
						_max_angular_error,
						maxf(0.0, ts_ang - spec.max_angle),
					)


func _sync_proxies() -> void:
	for proxy: _BodySolverProxy in _proxies:
		proxy.inv_mass = 0.0 if proxy.body.freeze else 1.0 / maxf(proxy.body.mass, 1e-6)
		proxy.world_com = proxy.body.global_transform * proxy.body.center_of_mass
		var direct_state := PhysicsServer3D.body_get_direct_state(proxy.body.get_rid())
		if proxy.body.freeze:
			proxy.inv_inertia = Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
		elif direct_state != null:
			proxy.inv_inertia = direct_state.inverse_inertia_tensor
		else:
			proxy.inv_inertia = Basis.IDENTITY * proxy.inv_mass
		proxy.v = proxy.body.linear_velocity
		proxy.w = proxy.body.angular_velocity


func _commit_proxies() -> void:
	for proxy: _BodySolverProxy in _proxies:
		if not proxy.body.freeze:
			proxy.body.linear_velocity = proxy.v
			proxy.body.angular_velocity = proxy.w


func _apply_linear_impulse_at(
	a: RigidBody3D,
	b: RigidBody3D,
	anchor_a_world: Vector3,
	anchor_b_world: Vector3,
	impulse: Vector3,
) -> void:
	var pa := _proxy_for(a)
	var pb := _proxy_for(b)
	var ra := anchor_a_world - pa.world_com
	var rb := anchor_b_world - pb.world_com
	pa.v -= impulse * pa.inv_mass
	pb.v += impulse * pb.inv_mass
	pa.w -= pa.inv_inertia * ra.cross(impulse)
	pb.w += pb.inv_inertia * rb.cross(impulse)


func _apply_angular_impulse(a: RigidBody3D, b: RigidBody3D, impulse: Vector3) -> void:
	var pa := _proxy_for(a)
	var pb := _proxy_for(b)
	pa.w -= pa.inv_inertia * impulse
	pb.w += pb.inv_inertia * impulse


func _body_for(part_id: String) -> RigidBody3D:
	return _body_by_id.get(part_id) as RigidBody3D


func _proxy_for(body: RigidBody3D) -> _BodySolverProxy:
	for proxy: _BodySolverProxy in _proxies:
		if proxy.body == body:
			return proxy
	return null


func _view_for(id: String) -> SolverView:
	for view: SolverView in _views:
		if view.id == id:
			return view
	var view := SolverView.new()
	view.id = id
	_views.append(view)
	return view


func _ordered_specs() -> Array[DuelConstraintSpec]:
	var result := _specs.duplicate()
	result.sort_custom(
		func(a: DuelConstraintSpec, b: DuelConstraintSpec) -> bool:
			var ai := _part_ids.find(a.part_a)
			var aj := _part_ids.find(a.part_b)
			var bi := _part_ids.find(b.part_a)
			var bj := _part_ids.find(b.part_b)
			return [mini(ai, aj), maxi(ai, aj), a.id] < [mini(bi, bj), maxi(bi, bj), b.id],
	)
	return result


class SolverView extends RefCounted:
	var id := ""
	var kind := ""
	var enabled := true
	var parent_id := ""
	var child_id := ""
	var frame_a_world := Transform3D.IDENTITY
	var frame_b_world := Transform3D.IDENTITY
	var anchor_a_world := Vector3.ZERO
	var anchor_b_world := Vector3.ZERO
	var length := 0.0
	var current_length := 0.0
	var distance := 0.0
	var angle := 0.0
	var stretch := 0.0
	var visual: Dictionary = { }


class _BodySolverProxy extends RefCounted:
	var body: RigidBody3D
	var inv_mass := 0.0
	var world_com := Vector3.ZERO
	var inv_inertia := Basis.IDENTITY
	var v := Vector3.ZERO
	var w := Vector3.ZERO
