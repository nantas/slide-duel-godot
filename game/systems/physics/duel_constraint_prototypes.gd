class_name DuelConstraintPrototypes
extends RefCounted

const IDS: Array[String] = [
	"proto_ball_socket",
	"proto_hinge",
	"proto_prismatic",
	"proto_cylindrical",
	"proto_spring",
	"proto_torsion_spring",
	"proto_universal",
	"proto_rope",
	"proto_rod",
	"proto_plane",
	"proto_weld",
	"proto_rigid",
	"proto_no_collision",
]

const POSES: Array[String] = ["proto_flat", "proto_tilted", "proto_spun"]

const COLOR_A := Color("4cc9f0")
const COLOR_B := Color("ff7a59")
const COLOR_ACCENT := Color("ffd166")

const META := {
	"proto_ball_socket": {
		"name": "原型 · 球窝约束",
		"short": "球窝 BallSocket",
		"dims": Vector3(0.24, 0.12, 0.16),
		"material": "metal_hard",
		"mass": 0.40,
	},
	"proto_hinge": {
		"name": "原型 · 铰链马达",
		"short": "铰链 Hinge",
		"dims": Vector3(0.24, 0.14, 0.18),
		"material": "metal_hard",
		"mass": 0.40,
	},
	"proto_prismatic": {
		"name": "原型 · 棱柱滑轨",
		"short": "棱柱 Prismatic",
		"dims": Vector3(0.18, 0.13, 0.26),
		"material": "metal_hard",
		"mass": 0.40,
	},
	"proto_cylindrical": {
		"name": "原型 · 斜轴圆柱",
		"short": "圆柱 Cylindrical",
		"dims": Vector3(0.25, 0.13, 0.16),
		"material": "metal_hard",
		"mass": 0.41,
	},
	"proto_spring": {
		"name": "原型 · 螺旋弹簧",
		"short": "弹簧 Spring",
		"dims": Vector3(0.16, 0.12, 0.28),
		"material": "rubber_bouncy",
		"mass": 0.38,
	},
	"proto_torsion_spring": {
		"name": "原型 · 扭转弹簧",
		"short": "扭簧 TorsionSpring",
		"dims": Vector3(0.24, 0.14, 0.16),
		"material": "hard_plastic",
		"mass": 0.38,
	},
	"proto_universal": {
		"name": "原型 · 万向节",
		"short": "万向节 Universal",
		"dims": Vector3(0.26, 0.11, 0.12),
		"material": "wood",
		"mass": 0.40,
	},
	"proto_rope": {
		"name": "原型 · 绞盘绳索",
		"short": "绳索 Rope",
		"dims": Vector3(0.16, 0.12, 0.28),
		"material": "rubber_bouncy",
		"mass": 0.40,
	},
	"proto_rod": {
		"name": "原型 · 刚性连杆",
		"short": "连杆 Rod",
		"dims": Vector3(0.28, 0.11, 0.12),
		"material": "ceramic",
		"mass": 0.42,
	},
	"proto_plane": {
		"name": "原型 · 平面滑移",
		"short": "平面 Plane",
		"dims": Vector3(0.20, 0.12, 0.20),
		"material": "soap_wax",
		"mass": 0.41,
	},
	"proto_weld": {
		"name": "原型 · 焊接锁定",
		"short": "焊接 Weld",
		"dims": Vector3(0.22, 0.16, 0.14),
		"material": "metal_hard",
		"mass": 0.40,
	},
	"proto_rigid": {
		"name": "原型 · 刚性帧对齐",
		"short": "刚性 Rigid",
		"dims": Vector3(0.18, 0.15, 0.18),
		"material": "wood",
		"mass": 0.40,
	},
	"proto_no_collision": {
		"name": "原型 · 免碰撞穿插",
		"short": "免碰撞 NoCollision",
		"dims": Vector3(0.24, 0.12, 0.16),
		"material": "rubber_bouncy",
		"mass": 0.38,
	},
}


static func is_prototype(id: String) -> bool:
	return META.has(id)


static func short_label(id: String) -> String:
	var entry: Dictionary = META.get(id, { })
	return str(entry.get("short", id))


static func build_item(id: String) -> DuelItems.Item:
	if not META.has(id):
		return null
	var info: Dictionary = META[id]
	var dims: Vector3 = info.dims
	return DuelItems.Item.new(
		id,
		str(info.name),
		dims,
		Vector3.ZERO,
		str(info.material),
		float(info.mass),
		[DuelItems.Collider.new("cuboid", dims * 0.5, Vector3.ZERO, 0.01)],
		[Vector3.ZERO, Vector3(0.42, -0.35, 0.46), Vector3(0.22, 0.62, -0.38)],
	)


static func fixture(id: String, fixture_id: String) -> DuelItems.Fixture:
	if not META.has(id):
		return null
	var index := POSES.find(fixture_id)
	if index < 0:
		return null
	var item := build_item(id)
	var result := DuelItems.Fixture.new(fixture_id)
	var euler := item.poses[index]
	result.quaternion = Basis.from_euler(euler, EULER_ORDER_XYZ).get_rotation_quaternion()
	if index == 1:
		result.initial_angvel = Vector3(1.6, 2.2, -1.4)
		result.lift_ratio = 0.25
	elif index == 2:
		result.initial_angvel = Vector3(-2.4, 3.0, 1.8)
		result.lift_ratio = 0.35
	result.validated = true
	return result


static func build_assembly(id: String, _snapshot: Dictionary = { }) -> DuelAssembly.AssemblySpec:
	var spec := DuelAssembly.AssemblySpec.new()
	spec.id = id
	match id:
		"proto_ball_socket":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.046, 0.034, 0.046),
					"metal_hard",
					0.26,
					Vector3(-0.068, 0.0, 0.0),
					COLOR_A,
				),
				_ball_part(
					"part_b",
					0.042,
					"rubber_bouncy",
					0.14,
					Vector3(0.068, 0.0, 0.0),
					COLOR_B,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "bs_main",
						"kind": "ball_socket",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": { "origin": [0.068, 0.0, 0.0] },
						"frame_b": { "origin": [-0.068, 0.0, 0.0] },
						"limits_enabled": true,
						"upper_angle": 0.78,
						"twist_limits_enabled": true,
						"twist_lower_angle": -0.65,
						"twist_upper_angle": 0.65,
						"restitution": 0.60,
						"max_friction_torque": 0.015,
					}
				)
			)
		"proto_hinge":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.050, 0.032, 0.052),
					"metal_hard",
					0.28,
					Vector3(-0.068, 0.0, 0.0),
					COLOR_A,
				),
				_box_part(
					"part_b",
					Vector3(0.046, 0.016, 0.048),
					"hard_plastic",
					0.12,
					Vector3(0.068, 0.0, 0.0),
					COLOR_ACCENT,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "hinge_motor",
						"kind": "hinge",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": { "origin": [0.068, 0.0, 0.0], "axis": [1.0, 0.0, 0.0] },
						"frame_b": { "origin": [-0.068, 0.0, 0.0], "axis": [1.0, 0.0, 0.0] },
						"angular_actuator": {
							"type": "motor",
							"target_velocity": 8.5,
							"motor_max_torque": 0.45,
						},
					}
				)
			)
		"proto_prismatic":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.040, 0.022, 0.098),
					"metal_hard",
					0.28,
					Vector3(0.0, -0.028, 0.0),
					COLOR_A,
				),
				_box_part(
					"part_b",
					Vector3(0.034, 0.024, 0.038),
					"soap_wax",
					0.12,
					Vector3(0.0, 0.028, -0.045),
					COLOR_B,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "prism_rail",
						"kind": "prismatic",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": {
							"origin": [0.0, 0.028, -0.045],
							"axis": [0.0, 0.0, 1.0],
							"secondary_axis": [0.0, 1.0, 0.0],
						},
						"frame_b": {
							"origin": [0.0, -0.028, 0.0],
							"axis": [0.0, 0.0, 1.0],
							"secondary_axis": [0.0, 1.0, 0.0],
						},
						"limits_enabled": true,
						"lower_limit": -0.04,
						"upper_limit": 0.11,
						"restitution": 0.78,
					}
				)
			)
		"proto_cylindrical":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.046, 0.046, 0.046),
					"metal_hard",
					0.28,
					Vector3(-0.020, 0.0, 0.0),
					COLOR_A,
				),
				_box_part(
					"part_b",
					Vector3(0.022, 0.022, 0.022),
					"hard_plastic",
					0.13,
					Vector3(0.024, 0.0, 0.0),
					COLOR_B,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "cyl_oblique",
						"kind": "cylindrical",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": { "origin": [0.018, 0.0, 0.0] },
						"frame_b": { "origin": [-0.026, 0.0, 0.0] },
						"inclination_angle": PI / 6.0,
						"limits_enabled": true,
						"lower_limit": -0.015,
						"upper_limit": 0.025,
						"restitution": 0.65,
						"angular_actuator": {
							"type": "motor",
							"target_velocity": 7.0,
							"motor_max_torque": 0.40,
						},
					}
				)
			)
		"proto_spring":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.046, 0.032, 0.044),
					"metal_hard",
					0.24,
					Vector3(0.0, 0.0, -0.085),
					COLOR_A,
				),
				_ball_part(
					"part_b",
					0.042,
					"rubber_bouncy",
					0.14,
					Vector3(0.0, 0.0, 0.085),
					COLOR_B,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "coil_spring",
						"kind": "spring",
						"part_a": "part_a",
						"part_b": "part_b",
						"exclude_collision": false,
						"frame_a": { "origin": [0.0, 0.0, 0.040] },
						"frame_b": { "origin": [0.0, 0.0, -0.040] },
						"free_length": 0.20,
						"stiffness": 36.0,
						"damping": 1.8,
						"limits_enabled": true,
						"min_length": 0.07,
						"max_length": 0.30,
					}
				)
			)
		"proto_torsion_spring":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.048, 0.032, 0.046),
					"metal_hard",
					0.25,
					Vector3(-0.068, 0.0, 0.0),
					COLOR_A,
				),
				_box_part(
					"part_b",
					Vector3(0.048, 0.022, 0.040),
					"hard_plastic",
					0.13,
					Vector3(0.068, 0.0, 0.0),
					COLOR_ACCENT,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "ts_pivot",
						"kind": "ball_socket",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": { "origin": [0.068, 0.0, 0.0] },
						"frame_b": { "origin": [-0.068, 0.0, 0.0] },
						"limits_enabled": true,
						"upper_angle": 1.05,
					}
				)
			)
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "ts_coil",
						"kind": "torsion_spring",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": {
							"origin": [0.068, 0.0, 0.0],
							"axis": [1.0, 0.0, 0.0],
							"secondary_axis": [0.0, 1.0, 0.0],
						},
						"frame_b": {
							"origin": [-0.068, 0.0, 0.0],
							"axis": [0.6, 0.8, 0.0],
							"secondary_axis": [-0.8, 0.6, 0.0],
						},
						"stiffness": 1.6,
						"damping": 0.14,
						"limits_enabled": true,
						"max_angle": 1.15,
						"restitution": 0.50,
					}
				)
			)
		"proto_universal":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.056, 0.026, 0.026),
					"wood",
					0.22,
					Vector3(-0.072, 0.0, 0.0),
					COLOR_A,
				),
				_box_part(
					"part_b",
					Vector3(0.056, 0.026, 0.026),
					"hard_plastic",
					0.18,
					Vector3(0.072, 0.0, 0.0),
					COLOR_B,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "uni_joint",
						"kind": "universal",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": { "origin": [0.072, 0.0, 0.0] },
						"frame_b": { "origin": [-0.072, 0.0, 0.0] },
						"limits_enabled": true,
						"max_angle": 0.58,
						"restitution": 0.45,
					}
				)
			)
		"proto_rope":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.046, 0.032, 0.046),
					"metal_hard",
					0.27,
					Vector3(0.0, 0.0, -0.095),
					COLOR_A,
				),
				_ball_part(
					"part_b",
					0.040,
					"rubber_bouncy",
					0.13,
					Vector3(0.0, 0.0, 0.095),
					COLOR_B,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "rope_winch",
						"kind": "rope",
						"part_a": "part_a",
						"part_b": "part_b",
						"exclude_collision": false,
						"frame_a": { "origin": [0.0, 0.0, 0.046] },
						"frame_b": { "origin": [0.0, 0.0, -0.040] },
						"length": 0.24,
						"restitution": 0.55,
						"winch_enabled": true,
						"winch_target": 0.10,
						"winch_speed": 0.09,
						"winch_force": 16.0,
						"winch_responsiveness": 8.0,
					}
				)
			)
		"proto_rod":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.038, 0.032, 0.038),
					"metal_hard",
					0.24,
					Vector3(-0.105, 0.0, 0.0),
					COLOR_A,
				),
				_ball_part("part_b", 0.040, "ceramic", 0.18, Vector3(0.105, 0.0, 0.0), COLOR_B),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "rod_link",
						"kind": "rod",
						"part_a": "part_a",
						"part_b": "part_b",
						"exclude_collision": false,
						"frame_a": { "origin": [0.038, 0.0, 0.0] },
						"frame_b": { "origin": [-0.040, 0.0, 0.0] },
						"length": 0.132,
						"limits_enabled": true,
						"limit_angle0": 0.65,
						"limit_angle1": 0.85,
					}
				)
			)
		"proto_plane":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.075, 0.018, 0.075),
					"metal_hard",
					0.29,
					Vector3(0.0, -0.024, 0.0),
					COLOR_A,
				),
				_cylinder_part(
					"part_b",
					0.034,
					0.016,
					"soap_wax",
					0.12,
					Vector3(0.035, 0.024, 0.025),
					COLOR_ACCENT,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "plane_ lock",
						"kind": "plane",
						"part_a": "part_a",
						"part_b": "part_b",
						"align_on_mount": false,
						"frame_a": {
							"origin": [0.0, 0.024, 0.0],
							"axis": [0.0, 1.0, 0.0],
							"secondary_axis": [1.0, 0.0, 0.0],
						},
						"frame_b": {
							"origin": [0.0, -0.024, 0.0],
							"axis": [0.0, 1.0, 0.0],
							"secondary_axis": [1.0, 0.0, 0.0],
						},
					}
				)
			)
			spec.constraints[0].id = "plane_lock"
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "plane_tether",
						"kind": "spring",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": { "origin": [0.0, 0.024, 0.0] },
						"frame_b": { "origin": [0.0, -0.024, 0.0] },
						"free_length": 0.02,
						"stiffness": 16.0,
						"damping": 1.4,
						"limits_enabled": true,
						"min_length": 0.0,
						"max_length": 0.11,
					}
				)
			)
		"proto_weld":
			var tilted := Transform3D(Basis(Vector3.FORWARD, 0.35), Vector3(0.044, 0.026, 0.0))
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.068, 0.022, 0.036),
					"metal_hard",
					0.23,
					Vector3(-0.028, -0.024, 0.0),
					COLOR_A,
				),
				DuelAssembly
				.PartSpec
				.custom(
					"part_b",
					[
						DuelItems
						.Collider
						.new("cuboid", Vector3(0.024, 0.048, 0.032), Vector3.ZERO, 0.006)
					],
					"ceramic",
					0.17,
					tilted,
					Vector3.ZERO,
					Vector3.ZERO,
					false,
					COLOR_B,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "weld_l",
						"kind": "weld",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": { "origin": [0.048, 0.022, 0.0] },
						"frame_b": { "origin": [0.0, -0.036, 0.0] },
						"visual": { "mode": "marker" },
					}
				)
			)
		"proto_rigid":
			var rot45 := Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0.0, 0.028, 0.0))
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.056, 0.024, 0.056),
					"wood",
					0.24,
					Vector3(0.0, -0.028, 0.0),
					COLOR_A,
				),
				DuelAssembly
				.PartSpec
				.custom(
					"part_b",
					[
						DuelItems
						.Collider
						.new("cuboid", Vector3(0.040, 0.024, 0.040), Vector3.ZERO, 0.006)
					],
					"hard_plastic",
					0.16,
					rot45,
					Vector3.ZERO,
					Vector3.ZERO,
					false,
					COLOR_ACCENT,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "rigid_snap",
						"kind": "rigid",
						"part_a": "part_a",
						"part_b": "part_b",
						"frame_a": {
							"origin": [0.0, 0.028, 0.0],
							"axis": [0.7071068, 0.0, -0.7071068],
							"secondary_axis": [0.0, 1.0, 0.0],
						},
						"frame_b": {
							"origin": [0.0, -0.028, 0.0],
							"axis": [1.0, 0.0, 0.0],
							"secondary_axis": [0.0, 1.0, 0.0],
						},
						"align_on_mount": true,
					}
				)
			)
		"proto_no_collision":
			spec.parts = [
				_box_part(
					"part_a",
					Vector3(0.054, 0.034, 0.054),
					"hard_plastic",
					0.22,
					Vector3(-0.055, 0.0, 0.0),
					COLOR_A,
				),
				_ball_part(
					"part_b",
					0.042,
					"rubber_bouncy",
					0.16,
					Vector3(0.055, 0.0, 0.0),
					COLOR_B,
				),
			]
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "nocoll_pair",
						"kind": "no_collision",
						"part_a": "part_a",
						"part_b": "part_b",
					}
				)
			)
			spec.constraints.append(
				DuelConstraintSpec.from_catalog_dict(
					{
						"id": "pass_spring",
						"kind": "spring",
						"part_a": "part_a",
						"part_b": "part_b",
						"exclude_collision": false,
						"free_length": 0.0,
						"stiffness": 42.0,
						"damping": 1.5,
						"limits_enabled": true,
						"min_length": 0.0,
						"max_length": 0.22,
					}
				)
			)
	for part: DuelAssembly.PartSpec in spec.parts:
		part.item_id = id
	return spec


static func _box_part(
	id: String,
	half: Vector3,
	material: String,
	mass: float,
	origin: Vector3,
	color: Color,
) -> DuelAssembly.PartSpec:
	return DuelAssembly.PartSpec.custom(
		id,
		[DuelItems.Collider.new("cuboid", half, Vector3.ZERO, 0.006)],
		material,
		mass,
		Transform3D(Basis.IDENTITY, origin),
		Vector3.ZERO,
		Vector3.ZERO,
		false,
		color,
	)


static func _ball_part(
	id: String,
	radius: float,
	material: String,
	mass: float,
	origin: Vector3,
	color: Color,
) -> DuelAssembly.PartSpec:
	return DuelAssembly.PartSpec.custom(
		id,
		[DuelItems.Collider.new("ball", Vector3.ONE * radius)],
		material,
		mass,
		Transform3D(Basis.IDENTITY, origin),
		Vector3.ZERO,
		Vector3.ZERO,
		false,
		color,
	)


static func _cylinder_part(
	id: String,
	radius: float,
	half_height: float,
	material: String,
	mass: float,
	origin: Vector3,
	color: Color,
) -> DuelAssembly.PartSpec:
	return DuelAssembly.PartSpec.custom(
		id,
		[DuelItems.Collider.new("cylinder", Vector3(radius, half_height, radius))],
		material,
		mass,
		Transform3D(Basis.IDENTITY, origin),
		Vector3.ZERO,
		Vector3.ZERO,
		false,
		color,
	)
