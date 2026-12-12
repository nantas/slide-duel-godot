class_name DuelItems
extends RefCounted

const ROOT := "res://assets/duel_local/"
const IDS: Array[String] = [
	"sponge",
	"stapler",
	"balloon",
	"mug",
	"soap",
	"rubber_ball",
	"paper_ball",
	"book",
]
const GAMEPLAY_COUNT := 16
const RELEASE_DEPTH := [0.15, 0.65, 0.35, 0.85, 0.5]
const RELEASE_SIDE := [-0.6, 0.0, 0.6, -0.25, 0.25]
const RELEASE_LIFT := [0.05, 0.25, 0.5]
const SPINS := [
	Vector3.ZERO,
	Vector3(3.5, 0, 0),
	Vector3(-3.5, 0, 0),
	Vector3(0, 4, 0),
	Vector3(0, -4, 0),
	Vector3(0, 0, 3.5),
	Vector3(2.5, 2.5, 0),
	Vector3(-2.5, 0, 2.5),
]


static func get_item(id: String) -> Item:
	match id:
		"sponge":
			return Item.new(
				id,
				"海绵",
				Vector3(0.22, 0.09, 0.15),
				Vector3(0, -0.008, 0),
				"foam",
				0.06,
				[Collider.new("cuboid", Vector3(0.11, 0.045, 0.075), Vector3.ZERO, 0.01)],
				_flat(0.4),
			)
		"stapler":
			var base_half := Vector3(0.045, 0.024, 0.14)
			return Item.new(
				id,
				"订书机",
				Vector3(0.09, 0.11, 0.28),
				Vector3(0, -0.016, 0.02),
				"metal_plastic",
				0.32,
				[
					Collider.new("cuboid", base_half, Vector3(0, -0.026, 0), 0.01),
					Collider.new(
						"cuboid",
						Vector3(0.038, 0.026, 0.124),
						Vector3(0, 0.022, 0.01),
						0.006,
					),
				],
				_flat(0.35),
			)
		"balloon":
			return Item.new(
				id,
				"气球",
				Vector3(0.33, 0.36, 0.33),
				Vector3(0, -0.0225, 0),
				"latex_balloon",
				0.025,
				[Collider.new("ball", Vector3.ONE * 0.165)],
				[Vector3.ZERO, Vector3(0.2, 0.5, 0), Vector3(-0.2, -0.5, 0), Vector3(0, 1, 0.2)],
			)
		"mug":
			return Item.new(
				id,
				"马克杯",
				Vector3(0.245, 0.189, 0.171),
				Vector3(0.0144, -0.0216, 0),
				"ceramic",
				0.36,
				[
					Collider.new("cylinder", Vector3(0.0855, 0.0945, 0.0855)),
					Collider.new(
						"cuboid",
						Vector3(0.0225, 0.0144, 0.0144),
						Vector3(0.1008, 0.0594, 0),
					),
					Collider.new("cuboid", Vector3(0.0171, 0.045, 0.0144), Vector3(0.1422, 0, 0)),
					Collider.new(
						"cuboid",
						Vector3(0.0225, 0.0144, 0.0144),
						Vector3(0.1008, -0.0594, 0),
					),
				],
				[
					Vector3.ZERO,
					Vector3.UP * PI / 2.0,
					Vector3.UP * PI,
					Vector3.RIGHT * PI / 2.0,
					Vector3(0, 0.6, PI / 2.0),
				],
			)
		"soap":
			return Item.new(
				id,
				"肥皂",
				Vector3(0.187, 0.0704, 0.1276),
				Vector3(0, -0.0044, 0),
				"soap_wax",
				0.14,
				[Collider.new("cuboid", Vector3(0.0935, 0.0176, 0.0638), Vector3.ZERO, 0.0286)],
				_flat(0.5),
			)
		"rubber_ball":
			return Item.new(
				id,
				"实心橡胶球",
				Vector3.ONE * 0.1632,
				Vector3.ZERO,
				"solid_rubber",
				0.22,
				[Collider.new("ball", Vector3.ONE * 0.0816)],
				[Vector3.ZERO, Vector3(0.3, 0.3, 0), Vector3(-0.3, 0.6, 0)],
			)
		"paper_ball":
			return Item.new(
				id,
				"纸团",
				Vector3(0.1748, 0.1656, 0.1702),
				Vector3(0.0069, -0.0046, 0.0046),
				"crumpled_paper",
				0.035,
				[
					Collider.new("cuboid", Vector3(0.0736, 0.069, 0.0713)),
					Collider.new(
						"cuboid",
						Vector3.ONE * 0.0598,
						Vector3(0.0115, 0.0092, -0.0092),
						0.0,
						Vector3(0.45, 0.55, 0.3),
					),
				],
				[
					Vector3.ZERO,
					Vector3(0.5, 0.7, 0.2),
					Vector3(1.1, 0.3, 0.8),
					Vector3(0.3, 1.4, 0.5),
				],
			)
		"book":
			var poses := _flat(0.4)
			poses.append(Vector3(0, 0, 0.35))
			return Item.new(
				id,
				"书本",
				Vector3(0.24, 0.048, 0.336),
				Vector3(0, -0.0032, 0),
				"paperback",
				0.45,
				[Collider.new("cuboid", Vector3(0.12, 0.024, 0.168), Vector3.ZERO, 0.0096)],
				poses,
			)
	return null


static func baseline_fixture(id: String) -> Fixture:
	if id not in IDS:
		return null
	var fixture := Fixture.new(id + "_baseline")
	fixture.validated = true
	return fixture


static func gameplay_fixture(id: String, fixture_id: String) -> Fixture:
	var item := get_item(id)
	if item == null:
		return null
	for index: int in GAMEPLAY_COUNT:
		if fixture_id == "%s_gp_%d" % [id, index + 1]:
			return _release(item, index)
	return null


static func validated_fixture_ids() -> Dictionary[String, PackedStringArray]:
	var ids: Dictionary[String, PackedStringArray] = { }
	for id: String in IDS:
		var item := get_item(id)
		var valid := PackedStringArray()
		for index: int in GAMEPLAY_COUNT:
			var fixture := _release(item, index)
			if fixture.validated:
				valid.append(fixture.id)
		ids[id] = valid
	return ids


static func _flat(yaw: float) -> Array[Vector3]:
	return [Vector3.ZERO, Vector3.UP * yaw, Vector3.DOWN * yaw, Vector3.UP * PI / 2.0]


# 资格来自锁定的原型实战目录。此处只校验相对输入，赛道实机复验独立进行。
static func _release(item: Item, index: int) -> Fixture:
	var fixture := Fixture.new("%s_gp_%d" % [item.id, index + 1])
	fixture.s_ratio = RELEASE_DEPTH[index % RELEASE_DEPTH.size()]
	fixture.lateral_ratio = RELEASE_SIDE[index % RELEASE_SIDE.size()]
	fixture.lift_ratio = RELEASE_LIFT[index % RELEASE_LIFT.size()]
	fixture.initial_angvel = SPINS[index % SPINS.size()]
	var angles := item.poses[index % item.poses.size()]
	fixture.quaternion = Basis.from_euler(angles, EULER_ORDER_XYZ).get_rotation_quaternion()
	fixture.validated = (
		fixture.s_ratio >= 0.0 and fixture.s_ratio <= 1.0 and absf(fixture.lateral_ratio) <= 1.0
		and fixture.lift_ratio >= 0.0 and fixture.lift_ratio <= 1.0
		and fixture.initial_angvel.length() <= 7.0 and fixture.quaternion.is_normalized()
	)
	return fixture


class Collider:
	var shape: String
	var offset: Vector3
	var half_extents: Vector3
	var rotation: Vector3
	var border_radius: float


	# 球的三个半长均为半径，圆柱半长为（半径、半高、半径）。
	func _init(
		kind: String,
		half: Vector3,
		center := Vector3.ZERO,
		bevel := 0.0,
		angles := Vector3.ZERO,
	) -> void:
		shape = kind
		half_extents = half
		offset = center
		border_radius = bevel
		rotation = angles


	func bounds() -> AABB:
		var frame := Transform3D(Basis.from_euler(rotation, EULER_ORDER_XYZ), offset)
		return frame * AABB(-half_extents, 2.0 * half_extents)


class Item:
	var id: String
	var display_name: String
	var dimensions: Vector3
	var center_of_mass: Vector3
	var scoring_anchor := Vector3.ZERO
	var material: String
	var mass: float
	var ccd := false
	var colliders: Array[Collider]
	var poses: Array[Vector3]
	var model_path: String
	var texture_path: String


	func _init(
		key: String,
		title: String,
		size: Vector3,
		com: Vector3,
		surface: String,
		kg: float,
		parts: Array[Collider],
		angles: Array[Vector3],
	) -> void:
		id = key
		display_name = title
		dimensions = size
		center_of_mass = com
		material = surface
		mass = kg
		colliders = parts
		poses = angles
		model_path = ROOT + "models/" + key + ".glb"
		if key == "sponge":
			texture_path = ROOT + "textures/sponge_pores.png"


	func collision_bounds() -> AABB:
		var box := colliders[0].bounds()
		for part: Collider in colliders:
			box = box.merge(part.bounds())
		return box


class Fixture:
	var id: String
	var s_ratio := 0.5
	var lateral_ratio := 0.0
	var lift_ratio := 0.0
	var quaternion := Quaternion.IDENTITY
	var initial_angvel := Vector3.ZERO
	var validated := false


	func _init(key: String) -> void:
		id = key
