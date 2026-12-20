class_name DuelConstraintSpec
extends RefCounted

enum ActuatorType {
	NONE,
	MOTOR,
	SERVO,
}

const KINDS: PackedStringArray = [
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
const K_BUCKET: PackedStringArray = [
	"ball_socket",
	"hinge",
	"prismatic",
	"cylindrical",
	"universal",
	"rod",
	"plane",
	"weld",
	"rigid",
]
const F_BUCKET: PackedStringArray = ["spring", "torsion_spring"]
const U_BUCKET: PackedStringArray = ["rope"]
const C_BUCKET: PackedStringArray = ["no_collision"]

var id := ""
var kind := "weld"
var part_a := ""
var part_b := ""
var enabled := true
var exclude_collision := true
var frame_a := Transform3D.IDENTITY
var frame_b := Transform3D.IDENTITY
var limits_enabled := false
var lower_limit := 0.0
var upper_limit := 0.0
var max_angle := PI
var restitution := 0.0
var twist_limits_enabled := false
var twist_lower_angle := -PI
var twist_upper_angle := PI
var max_friction_torque := 0.0
var inclination_angle := 0.0
var angular_limits_enabled := false
var lower_angle := -PI
var upper_angle := PI
var angular_restitution := 0.0
var linear_actuator := ActuatorSpec.new()
var angular_actuator := ActuatorSpec.new()
var free_length := 0.0
var stiffness := 0.0
var damping := 0.0
var max_force := INF
var min_length := 0.0
var max_length := 1e9
var length := 0.0
var winch_enabled := false
var winch_target := 0.0
var winch_speed := 1.0
var winch_force := INF
var winch_responsiveness := 45.0
var limit_angle0 := PI
var limit_angle1 := PI
var align_on_mount := false
var visual: Dictionary = { }
var parse_error := ""


static func from_catalog_dict(raw: Dictionary) -> DuelConstraintSpec:
	var result := DuelConstraintSpec.new()
	result.id = str(raw.get("id", ""))
	result.kind = str(raw.get("kind", "weld"))
	result.part_a = str(raw.get("part_a", ""))
	result.part_b = str(raw.get("part_b", ""))
	result.enabled = bool(raw.get("enabled", true))
	result.exclude_collision = bool(raw.get("exclude_collision", true))
	var fa := _parse_frame(raw.get("frame_a", Transform3D.IDENTITY))
	if not str(fa.error).is_empty():
		result.parse_error = "frame_a: %s" % str(fa.error)
	result.frame_a = fa.transform
	var fb := _parse_frame(raw.get("frame_b", Transform3D.IDENTITY))
	if result.parse_error.is_empty() and not str(fb.error).is_empty():
		result.parse_error = "frame_b: %s" % str(fb.error)
	result.frame_b = fb.transform
	for field: String in [
		"limits_enabled",
		"twist_limits_enabled",
		"angular_limits_enabled",
		"winch_enabled",
		"align_on_mount",
	]:
		result.set(field, bool(raw.get(field, result.get(field))))
	for field: String in [
		"lower_limit",
		"upper_limit",
		"max_angle",
		"restitution",
		"twist_lower_angle",
		"twist_upper_angle",
		"max_friction_torque",
		"inclination_angle",
		"lower_angle",
		"upper_angle",
		"angular_restitution",
		"free_length",
		"stiffness",
		"damping",
		"max_force",
		"min_length",
		"max_length",
		"length",
		"winch_target",
		"winch_speed",
		"winch_force",
		"winch_responsiveness",
		"limit_angle0",
		"limit_angle1",
	]:
		if raw.has(field):
			var num := _to_float_or_nan(raw[field])
			result.set(field, num)
	if raw.has("max_torque"):
		if raw.has("max_force") and result.parse_error.is_empty():
			result.parse_error = "不能同时指定 max_force 与 max_torque"
		result.max_force = _to_float_or_nan(raw.max_torque)
	result.linear_actuator = _actuator_from_value(
		raw.get("linear_actuator", raw.get("actuator", { }))
	)
	result.angular_actuator = _actuator_from_value(
		raw.get("angular_actuator", raw.get("actuator", { }))
	)
	var visual_value: Variant = raw.get("visual", { })
	if not visual_value is Dictionary:
		if result.parse_error.is_empty():
			result.parse_error = "visual 必须是字典"
	else:
		var visual_dict := visual_value as Dictionary
		for key: Variant in visual_dict:
			if str(key) not in ["mode", "template", "coils", "radius", "thickness"]:
				if result.parse_error.is_empty():
					result.parse_error = "visual 包含不允许的字段 %s" % str(key)
				break
		result.visual = visual_dict.duplicate(true)
	return result


static func from_legacy_joint(joint: DuelAssembly.JointSpec) -> DuelConstraintSpec:
	var result := DuelConstraintSpec.new()
	result.id = joint.id
	result.part_a = joint.parent_id
	result.part_b = joint.child_id
	result.exclude_collision = joint.exclude_nodes_from_collision
	result.frame_a = joint.local_transform
	result.frame_b = joint.local_transform
	result.kind = {
		"fixed": "weld",
		"pin": "ball_socket",
		"ball": "ball_socket",
		"hinge": "hinge",
		"rope": "rope",
	}.get(joint.kind, "weld")
	if joint.use_anchors:
		result.frame_a.origin = joint.anchor_a
		result.frame_b.origin = joint.anchor_b
	if result.kind == "rope":
		result.length = joint.length
	return result


static func validate_constraints(specs: Array, part_ids: Array) -> String:
	var ids: Dictionary = { }
	var k_pairs: Dictionary = { }
	var f_lin_pairs: Dictionary = { }
	var f_ang_pairs: Dictionary = { }
	var u_pairs: Dictionary = { }
	var c_pairs: Dictionary = { }
	for spec_value: Variant in specs:
		if not spec_value is DuelConstraintSpec:
			return "约束数组包含无效规格"
		var spec := spec_value as DuelConstraintSpec
		var error := spec.validation_error(part_ids)
		if not error.is_empty():
			return "%s: %s" % [spec.id, error]
		if ids.has(spec.id):
			return "约束 id 重复：%s" % spec.id
		ids[spec.id] = true
		var pair := "%s\n%s" % [
			mini(part_ids.find(spec.part_a), part_ids.find(spec.part_b)),
			maxi(part_ids.find(spec.part_a), part_ids.find(spec.part_b)),
		]
		if spec.kind in K_BUCKET:
			var existing := str(k_pairs.get(pair, ""))
			if not existing.is_empty():
				var plane_rod := (
					(spec.kind == "plane" and existing == "rod")
					or (spec.kind == "rod" and existing == "plane")
				)
				if not plane_rod:
					return "同一对部件的 K 类几何约束冲突：%s 与 %s" % [existing, spec.kind]
				k_pairs[pair] = "plane+rod"
			else:
				k_pairs[pair] = spec.kind
		elif spec.kind == "spring":
			if f_lin_pairs.has(pair):
				return "同一对部件最多一个线性弹簧约束"
			f_lin_pairs[pair] = true
		elif spec.kind == "torsion_spring":
			if f_ang_pairs.has(pair):
				return "同一对部件最多一个扭簧约束"
			f_ang_pairs[pair] = true
		elif spec.kind in U_BUCKET:
			if u_pairs.has(pair):
				return "同一对部件最多一个单侧绳索约束"
			u_pairs[pair] = true
		elif spec.kind in C_BUCKET:
			if c_pairs.has(pair):
				return "同一对部件最多一个免碰撞约束"
			c_pairs[pair] = true
	return ""


static func strict_finite_all(values: Array) -> bool:
	for value: Variant in values:
		if not is_finite(float(value)):
			return false
	return true


static func valid_ceilings(values: Array) -> bool:
	for value: Variant in values:
		var num := float(value)
		if is_nan(num) or num < 0.0:
			return false
	return true


static func canonical_number(value: float) -> Variant:
	return "inf" if is_inf(value) else value


static func _actuator_from_value(value: Variant) -> ActuatorSpec:
	var result := ActuatorSpec.new()
	if not value is Dictionary:
		if value != null:
			result.parse_error = "执行器配置必须是字典"
		return result
	var raw := value as Dictionary
	var allowed_keys := [
		"type",
		"target_velocity",
		"motor_max_acceleration",
		"motor_max_force",
		"motor_max_torque",
		"target_value",
		"speed",
		"responsiveness",
		"servo_max_force",
		"servo_max_torque",
	]
	for key: Variant in raw:
		if str(key) not in allowed_keys:
			result.parse_error = "执行器包含不允许的字段 %s" % str(key)
			return result
	if raw.has("motor_max_force") and raw.has("motor_max_torque"):
		result.parse_error = "不能同时指定 motor_max_force 与 motor_max_torque"
		return result
	if raw.has("servo_max_force") and raw.has("servo_max_torque"):
		result.parse_error = "不能同时指定 servo_max_force 与 servo_max_torque"
		return result
	var type_name := str(raw.get("type", "none")).to_lower()
	if type_name not in ["none", "motor", "servo"]:
		result.parse_error = "未知执行器类型 %s" % type_name
		return result
	result.type = {
		"none": ActuatorType.NONE,
		"motor": ActuatorType.MOTOR,
		"servo": ActuatorType.SERVO,
	}[type_name]
	for field: String in [
		"target_velocity",
		"motor_max_acceleration",
		"motor_max_force",
		"target_value",
		"speed",
		"responsiveness",
		"servo_max_force",
	]:
		if raw.has(field):
			result.set(field, _to_float_or_nan(raw[field]))
	if raw.has("motor_max_torque"):
		result.motor_max_force = _to_float_or_nan(raw.motor_max_torque)
	if raw.has("servo_max_torque"):
		result.servo_max_force = _to_float_or_nan(raw.servo_max_torque)
	return result


static func _parse_frame(value: Variant) -> Dictionary:
	if value is Transform3D:
		return { "transform": value, "error": "" }
	if not value is Dictionary:
		return { "transform": Transform3D.IDENTITY, "error": "约束帧必须是 Transform3D 或字典" }
	var raw := value as Dictionary
	for key: Variant in raw:
		if str(key) not in ["origin", "axis", "secondary_axis", "basis", "quaternion"]:
			return { "transform": Transform3D.IDENTITY, "error": "约束帧包含不允许的字段 %s" % str(key) }
	var origin_parsed := _parse_vec3(raw.get("origin", Vector3.ZERO), Vector3.ZERO)
	if not str(origin_parsed.error).is_empty():
		return { "transform": Transform3D.IDENTITY, "error": str(origin_parsed.error) }
	var origin: Vector3 = origin_parsed.vec
	if raw.has("quaternion"):
		if not raw.quaternion is Array or (raw.quaternion as Array).size() != 4:
			return { "transform": Transform3D.IDENTITY, "error": "quaternion 必须是长度为 4 的数值数组" }
		var qv := raw.quaternion as Array
		var qx := _to_float_or_nan(qv[0])
		var qy := _to_float_or_nan(qv[1])
		var qz := _to_float_or_nan(qv[2])
		var qw := _to_float_or_nan(qv[3])
		if not strict_finite_all([qx, qy, qz, qw]):
			return { "transform": Transform3D.IDENTITY, "error": "quaternion 包含非有限数" }
		var quat := Quaternion(qx, qy, qz, qw)
		if quat.length_squared() <= 1e-12:
			return { "transform": Transform3D.IDENTITY, "error": "quaternion 长度不能为零" }
		return { "transform": Transform3D(Basis(quat.normalized()), origin), "error": "" }
	if raw.has("basis"):
		if not raw.basis is Dictionary:
			return { "transform": Transform3D.IDENTITY, "error": "basis 必须是包含 x/y/z 的字典" }
		var b := raw.basis as Dictionary
		for bkey: Variant in b:
			if str(bkey) not in ["x", "y", "z"]:
				return {
					"transform": Transform3D.IDENTITY,
					"error": "basis 包含不允许的字段 %s" % str(bkey),
				}
		var bx := _parse_vec3(b.get("x", Vector3.RIGHT), Vector3.RIGHT)
		var by := _parse_vec3(b.get("y", Vector3.UP), Vector3.UP)
		var bz := _parse_vec3(b.get("z", Vector3.BACK), Vector3.BACK)
		for item: Dictionary in [bx, by, bz]:
			if not str(item.error).is_empty():
				return { "transform": Transform3D.IDENTITY, "error": str(item.error) }
		return { "transform": Transform3D(Basis(bx.vec, by.vec, bz.vec), origin), "error": "" }
	var ax_parsed := _parse_vec3(raw.get("axis", Vector3.RIGHT), Vector3.RIGHT)
	if not str(ax_parsed.error).is_empty():
		return { "transform": Transform3D.IDENTITY, "error": str(ax_parsed.error) }
	var raw_axis: Vector3 = ax_parsed.vec
	if not raw_axis.is_finite() or raw_axis.length_squared() <= 1e-12:
		return { "transform": Transform3D.IDENTITY, "error": "axis 不能为零向量" }
	var axis := raw_axis.normalized()
	var has_secondary := raw.has("secondary_axis")
	var sec_parsed := _parse_vec3(raw.get("secondary_axis", Vector3.UP), Vector3.UP)
	if not str(sec_parsed.error).is_empty():
		return { "transform": Transform3D.IDENTITY, "error": str(sec_parsed.error) }
	var raw_sec: Vector3 = sec_parsed.vec
	if not raw_sec.is_finite() or raw_sec.length_squared() <= 1e-12:
		return { "transform": Transform3D.IDENTITY, "error": "secondary_axis 不能为零向量" }
	var secondary := raw_sec - axis * axis.dot(raw_sec)
	if secondary.length_squared() <= 1e-12:
		if has_secondary:
			return { "transform": Transform3D.IDENTITY, "error": "secondary_axis 不能与 axis 共线" }
		secondary = axis.cross(Vector3.BACK)
		if secondary.length_squared() <= 1e-12:
			secondary = axis.cross(Vector3.RIGHT)
	secondary = secondary.normalized()
	var z_col := axis.cross(secondary).normalized()
	return { "transform": Transform3D(Basis(axis, secondary, z_col), origin), "error": "" }


static func _parse_vec3(value: Variant, fallback: Vector3) -> Dictionary:
	if value == null:
		return { "vec": fallback, "error": "" }
	if value is Vector3:
		return { "vec": value, "error": "" if (value as Vector3).is_finite() else "向量包含非有限数" }
	if value is Array and (value as Array).size() == 3:
		var arr := value as Array
		var x := _to_float_or_nan(arr[0])
		var y := _to_float_or_nan(arr[1])
		var z := _to_float_or_nan(arr[2])
		if not strict_finite_all([x, y, z]):
			return { "vec": Vector3.ZERO, "error": "向量数组包含非有限数" }
		return { "vec": Vector3(x, y, z), "error": "" }
	return { "vec": Vector3.ZERO, "error": "向量必须是长度为 3 的数值数组" }


static func _to_float_or_nan(value: Variant) -> float:
	if value is float or value is int:
		return float(value)
	return NAN


func validation_error(part_ids: Array = []) -> String:
	if not parse_error.is_empty():
		return parse_error
	if id.is_empty():
		return "约束 id 不能为空"
	if kind not in KINDS:
		return "未知约束类型 %s" % kind
	if part_a.is_empty() or part_b.is_empty() or part_a == part_b:
		return "约束端点必须是两个不同部件"
	if not part_ids.is_empty() and (part_a not in part_ids or part_b not in part_ids):
		return "约束端点不存在"
	if not frame_a.is_finite() or not frame_b.is_finite():
		return "约束帧必须为有限 Transform3D"
	for frame: Transform3D in [frame_a, frame_b]:
		var basis := frame.basis
		if (
			absf(basis.x.length() - 1.0) > 1e-3 or absf(basis.y.length() - 1.0) > 1e-3
			or absf(basis.z.length() - 1.0) > 1e-3
		):
			return "约束帧轴必须归一化"
		if (
			absf(basis.x.dot(basis.y)) > 1e-3 or absf(basis.x.dot(basis.z)) > 1e-3
			or absf(basis.y.dot(basis.z)) > 1e-3
		):
			return "约束帧轴必须正交"
		if absf(basis.determinant() - 1.0) > 1e-3:
			return "约束帧必须是右手正交基"
	if not strict_finite_all(
		[
			lower_limit,
			upper_limit,
			max_angle,
			restitution,
			twist_lower_angle,
			twist_upper_angle,
			max_friction_torque,
			inclination_angle,
			lower_angle,
			upper_angle,
			angular_restitution,
			free_length,
			stiffness,
			damping,
			min_length,
			max_length,
			length,
			winch_target,
			winch_speed,
			winch_responsiveness,
			limit_angle0,
			limit_angle1,
		]
	):
		return "约束数值必须为有限数"
	if not valid_ceilings([max_force, winch_force]):
		return "力上限必须是非负数值"
	if (
		restitution < 0.0 or restitution > 1.0
		or angular_restitution < 0.0 or angular_restitution > 1.0
	):
		return "恢复系数必须位于 0 到 1 之间"
	if max_angle < 0.0 or max_angle > PI:
		return "max_angle 必须位于 0 到 PI 之间"
	if kind == "ball_socket" and limits_enabled and (upper_angle < 0.0 or upper_angle > PI):
		return "球窝倾角上限必须位于 0 到 PI 之间"
	if kind in ["prismatic", "cylindrical"] and limits_enabled and lower_limit > upper_limit:
		return "线性下限超过上限"
	if kind == "hinge" and limits_enabled and lower_angle > upper_angle:
		return "角度下限超过上限"
	if angular_limits_enabled and lower_angle > upper_angle:
		return "角度下限超过上限"
	if twist_limits_enabled and twist_lower_angle > twist_upper_angle:
		return "扭转下限超过上限"
	if (
		kind == "rod" and limits_enabled
		and (limit_angle0 <= 0.0 or limit_angle0 > PI or limit_angle1 <= 0.0 or limit_angle1 > PI)
	):
		return "杆端倾角上限必须位于 (0, PI] 之间"
	if (
		stiffness < 0.0 or damping < 0.0 or max_friction_torque < 0.0
		or winch_speed < 0.0 or winch_responsiveness < 0.0
	):
		return "弹簧、摩擦和绞盘参数必须非负"
	if kind in ["rope", "rod"] and length <= 0.0:
		return "绳或杆长度必须大于零"
	if free_length < 0.0 or min_length < 0.0 or max_length < min_length:
		return "弹簧长度范围无效"
	var linear_error := linear_actuator.validation_error()
	if not linear_error.is_empty():
		return linear_error
	return angular_actuator.validation_error()


func canonical_fingerprint_tuple() -> Array:
	return [
		id,
		kind,
		part_a,
		part_b,
		enabled,
		exclude_collision,
		frame_a.origin,
		frame_a.basis,
		frame_b.origin,
		frame_b.basis,
		limits_enabled,
		lower_limit,
		upper_limit,
		restitution,
		twist_limits_enabled,
		twist_lower_angle,
		twist_upper_angle,
		max_friction_torque,
		inclination_angle,
		angular_limits_enabled,
		lower_angle,
		upper_angle,
		max_angle,
		angular_restitution,
		linear_actuator.canonical_tuple(),
		angular_actuator.canonical_tuple(),
		free_length,
		stiffness,
		damping,
		canonical_number(max_force),
		min_length,
		max_length,
		length,
		winch_enabled,
		winch_target,
		winch_speed,
		canonical_number(winch_force),
		winch_responsiveness,
		limit_angle0,
		limit_angle1,
		align_on_mount,
	]


class ActuatorSpec extends RefCounted:
	var type: ActuatorType = ActuatorType.NONE
	var target_velocity := 0.0
	var motor_max_acceleration := INF
	var motor_max_force := INF
	var target_value := 0.0
	var speed := INF
	var responsiveness := 45.0
	var servo_max_force := INF
	var parse_error := ""


	func validation_error() -> String:
		if not parse_error.is_empty():
			return parse_error
		var targets := [target_velocity, target_value, responsiveness]
		if not DuelConstraintSpec.strict_finite_all(targets):
			return "执行器目标与响应度必须为有限数"
		if responsiveness < 0.0:
			return "执行器响应度必须非负"
		if not DuelConstraintSpec.valid_ceilings(
			[motor_max_acceleration, motor_max_force, speed, servo_max_force]
		):
			return "执行器力与速度上限必须非负"
		return ""


	func canonical_tuple() -> Array:
		return [
			type,
			target_velocity,
			DuelConstraintSpec.canonical_number(motor_max_acceleration),
			DuelConstraintSpec.canonical_number(motor_max_force),
			target_value,
			DuelConstraintSpec.canonical_number(speed),
			responsiveness,
			DuelConstraintSpec.canonical_number(servo_max_force),
		]
