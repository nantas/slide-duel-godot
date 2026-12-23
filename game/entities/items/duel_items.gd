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
	"microphone",
	"plunger",
	"penguin_tumbler",
	"piggy_bank",
	"poop_plush",
]
const SAMPLE_IDS: Array[String] = ["hotdog", "nunchaku"]
const PROTOTYPE_IDS := DuelConstraintPrototypes.IDS
const PROTOTYPE_POSES := DuelConstraintPrototypes.POSES
const SAMPLE_SIGNOFFS := "res://entities/items/sample_signoffs.json"
const HOTDOG_POSES := ["hotdog_cradled", "hotdog_inverted"]
const NUNCHAKU_POSES := ["nunchaku_flat", "nunchaku_upright", "nunchaku_tilted", "nunchaku_rotated"]
const STICK_ORIGINS := [Vector3(-0.078, -0.016, 0), Vector3(0.078, -0.016, 0)]
const STICK_ANCHOR := Vector3(0, 0.150, 0)
const DISPLAY_IDS := IDS
const SIMULATION_IDS := IDS
const PLAYABLE_IDS: Array[String] = [
	"sponge",
	"stapler",
	"paper_ball",
	"plunger",
	"poop_plush",
	"balloon",
	"mug",
	"book",
	"penguin_tumbler",
	"soap",
	"rubber_ball",
	"microphone",
	"piggy_bank",
]
const PHYSICS_CONFIRMED_IDS: Array[String] = []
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
	var item := _build_item(id)
	if item != null:
		_apply_catalog(item)
	return item


static func stick_colliders(origin := Vector3.ZERO) -> Array[Collider]:
	return [
		Collider.new("cuboid", Vector3(0.031, 0.134, 0.031), origin, 0.024, Vector3.ZERO, 24.0),
		_ball(0.016, origin + STICK_ANCHOR, 1.0),
	]


static func can_display(id: String) -> bool:
	return id in DISPLAY_IDS or id in SAMPLE_IDS


static func can_simulate(id: String) -> bool:
	return id in SIMULATION_IDS or id in SAMPLE_IDS or id in PROTOTYPE_IDS


static func race_fixture(id: String, fixture_id: String) -> Fixture:
	if id in SAMPLE_IDS:
		return sample_fixture(id, fixture_id)
	if id in PROTOTYPE_IDS:
		return DuelConstraintPrototypes.fixture(id, fixture_id)
	return gameplay_fixture(id, fixture_id)


static func sample_fixture(id: String, fixture_id: String) -> Fixture:
	var index := -1
	match id:
		"hotdog":
			index = HOTDOG_POSES.find(fixture_id)
		"nunchaku":
			index = NUNCHAKU_POSES.find(fixture_id)
	if index < 0:
		return null
	var fixture := Fixture.new(fixture_id)
	fixture.quaternion = Basis \
			.from_euler(get_item(id).poses[index], EULER_ORDER_XYZ) \
			.get_rotation_quaternion()
	fixture.validated = true
	return fixture


static func baseline_fixture(id: String) -> Fixture:
	if not can_simulate(id):
		return null
	var fixture := Fixture.new(id + "_baseline")
	if id == "nunchaku":
		fixture.quaternion = sample_fixture(id, "nunchaku_flat").quaternion
	fixture.validated = true
	return fixture


static func gameplay_fixture(id: String, fixture_id: String) -> Fixture:
	if id not in SIMULATION_IDS:
		return null
	var item := get_item(id)
	if item == null:
		return null
	for index: int in GAMEPLAY_COUNT:
		if fixture_id == "%s_gp_%d" % [id, index + 1]:
			return _release(item, index)
	return null


static func validated_fixture_ids() -> Dictionary[String, PackedStringArray]:
	return _fixture_ids(PLAYABLE_IDS)


## 既有单体校准目录独立保留。多体沿用人工签核时实测的具名姿态。
static func match_fixture_ids() -> Dictionary[String, PackedStringArray]:
	var fixtures := validated_fixture_ids()
	fixtures.merge(approved_samples())
	return fixtures


static func approved_samples() -> Dictionary[String, PackedStringArray]:
	var records := DuelPhysicsCatalog.load_snapshot_from_file(SAMPLE_SIGNOFFS)
	var approved: Dictionary[String, PackedStringArray] = { }
	for id: String in SAMPLE_IDS:
		var record: Variant = records.get(id)
		if not record is Dictionary or record.get("decision") != "confirmed":
			continue
		if (
			record.get("env_fingerprint") != DuelPhysicsCatalog.env_fingerprint()
			or record.get("item_fingerprint") != DuelPhysicsCatalog.item_fingerprint(id)
		):
			continue
		var poses := PackedStringArray(HOTDOG_POSES if id == "hotdog" else NUNCHAKU_POSES)
		var metrics: Variant = record.get("metrics")
		if metrics is Dictionary and _samples_settled(metrics, poses):
			approved[id] = poses
	return approved


static func simulation_fixture_ids() -> Dictionary[String, PackedStringArray]:
	return _fixture_ids(SIMULATION_IDS)


static func _samples_settled(metrics: Dictionary, poses: PackedStringArray) -> bool:
	var runs: Variant = metrics.get("samples")
	var summary: Variant = metrics.get("summary")
	if not runs is Array or runs.size() != poses.size() or not summary is Dictionary:
		return false
	if (
		summary.get("count") != poses.size() or summary.get("valid_count") != poses.size()
		or summary.get("settle_rate") != 1.0 or summary.get("anomalies") != []
	):
		return false
	for index: int in poses.size():
		var run: Variant = runs[index]
		if (
			not run is Dictionary or run.get("fixture_id") != poses[index]
			or run.get("settled") != true or run.get("anomalies") != []
		):
			return false
		var distance: Variant = run.get("distance")
		if (
			not (distance is float or distance is int) or not is_finite(distance)
			or distance < 0 or distance > DuelTrack.FINISH_CELLS
		):
			return false
	return true


static func _apply_catalog(item: Item) -> void:
	var part_ids := DuelPhysicsCatalog.item_part_ids(item.id)
	if part_ids.is_empty():
		return
	var total_mass := 0.0
	var primary_material := ""
	for part_id: String in part_ids:
		var profile := DuelPhysicsCatalog.part_profile(item.id, part_id)
		if profile.is_empty():
			continue
		if primary_material.is_empty() and profile.has("material_id"):
			primary_material = str(profile.get("material_id", ""))
		total_mass += float(profile.get("mass", 0.0))
	if not primary_material.is_empty():
		item.material = primary_material
	if total_mass > 0.0:
		item.mass = total_mass


static func _build_item(id: String) -> Item:
	match id:
		"nunchaku":
			var sticks: Array[Collider] = []
			for origin: Vector3 in STICK_ORIGINS:
				sticks.append_array(stick_colliders(origin))
			return Item.new(
				id,
				"双截棍",
				Vector3(0.218, 0.300, 0.062),
				Vector3.ZERO,
				"wood",
				1.0,
				sticks,
				[
					Vector3(PI / 2, 0, 0),
					Vector3.ZERO,
					Vector3(PI / 6, -PI / 4, PI / 3),
					Vector3(PI / 2, PI / 4, 0),
				],
			)
		"hotdog":
			# 整件外包盒用于桌面抓取和投放限位。释放后按 DuelAssembly 的部件规格模拟。
			return Item.new(
				id,
				"热狗",
				Vector3(0.18, 0.072, 0.084),
				Vector3(0, -0.006, 0),
				"foam_plush",
				0.14,
				[Collider.new("cuboid", Vector3(0.09, 0.036, 0.042), Vector3.ZERO, 0.022)],
				[Vector3(1.35, 0, 0), Vector3(PI, 0, 0)],
			)
		"sponge":
			return Item.new(
				id,
				"海绵",
				Vector3(0.22, 0.09, 0.15),
				Vector3(0, -0.008, 0),
				"foam_plush",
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
				"metal_hard",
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
				"rubber_bouncy",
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
				"rubber_bouncy",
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
				"paper",
				0.035,
				[
					Collider.new(
						"cylinder",
						Vector3(0.08, 0.06, 0.08),
						Vector3(0.009, 0.007, -0.007),
						0.0,
						Vector3(0.0, 0.0, PI * 0.5),
					),
					Collider.new(
						"cuboid",
						Vector3(0.052, 0.05, 0.052),
						Vector3(0.0115, 0.0092, -0.0092),
						0.004,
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
				"paper",
				0.45,
				[Collider.new("cuboid", Vector3(0.12, 0.024, 0.168), Vector3.ZERO, 0.0096)],
				poses,
			)
		"microphone":
			return Item.new(
				id,
				"动圈麦克风",
				Vector3(0.096, 0.31, 0.096),
				Vector3(0.002, 0.018, 0.001),
				"metal_hard",
				0.32,
				[
					_ball(0.046, Vector3(0, 0.109, 0), 1.8),
					_cylinder(0.025, 0.052, Vector3(0, 0.012, 0), 2.0),
					_cylinder(0.02, 0.048, Vector3(0, -0.088, 0), 1.6),
					_ball(0.02, Vector3(0, -0.135, 0), 0.4),
				],
				[
					Vector3.ZERO,
					Vector3(PI / 2, 0, 0),
					Vector3(0, 0, PI / 2),
					Vector3(PI / 2, 0.45, 0),
					Vector3(0.4, 0.3, PI / 2),
					Vector3(-0.5, 0.2, 0.4),
				],
			)
		"plunger":
			return Item.new(
				id,
				"马桶搋子",
				Vector3(0.19, 0.42, 0.19),
				Vector3(0, -0.115, 0),
				"rubber_grip",
				0.34,
				[
					_cylinder(0.094, 0.03, Vector3(0, -0.18, 0), 4.5),
					_cylinder(0.064, 0.028, Vector3(0, -0.125, 0), 2.0),
					_cylinder(0.02, 0.145, Vector3(0, 0.045, 0), 1.5),
					_ball(0.022, Vector3(0, 0.188, 0), 0.5),
				],
				[
					Vector3.ZERO,
					Vector3(0.35, 0.2, 0),
					Vector3(PI / 2, 0, 0),
					Vector3(0, 0, PI / 2),
					Vector3(PI / 2, 0.5, 0),
					Vector3(0.7, 0.4, 0.6),
				],
			)
		"penguin_tumbler":
			var fin := Vector3(0.018, 0.044, 0.019)
			return Item.new(
				id,
				"企鹅不倒翁",
				Vector3(0.22, 0.24, 0.185),
				Vector3(0, -0.078, 0),
				"hard_plastic",
				0.38,
				[
					_ball(0.08, Vector3(0, -0.04, 0.0125), 5.0),
					_ball(0.08, Vector3(0, -0.04, -0.0125), 5.0),
					_ball(0.072, Vector3(0, 0.048, 0), 0.7),
					Collider.new(
						"cuboid",
						fin,
						Vector3(-0.084, 0.007, 0),
						0.006,
						Vector3(0, 0, -0.25),
						0.3,
					),
					Collider.new(
						"cuboid",
						fin,
						Vector3(0.084, 0.007, 0),
						0.006,
						Vector3(0, 0, 0.25),
						0.3,
					),
				],
				[
					Vector3.ZERO,
					Vector3(0, PI / 2, 0),
					Vector3(0.7, 0.3, 0),
					Vector3(0, 0.4, 1.0),
					Vector3(PI / 2, PI / 2, 0),
					Vector3(2.3, 0.5, 0.6),
					Vector3(-0.9, 0.8, 0.4),
				],
			)
		"piggy_bank":
			var ear := Vector3(0.02, 0.015, 0.018)
			return Item.new(
				id,
				"小猪存钱罐",
				Vector3(0.236, 0.196, 0.248),
				Vector3(0, -0.008, 0.004),
				"ceramic",
				0.4,
				[
					_ball(0.093, Vector3(0, 0.0045, 0), 5.0),
					_ball(0.084, Vector3(-0.032, 0.0045, 0), 1.5),
					_ball(0.084, Vector3(0.032, 0.0045, 0), 1.5),
					_cylinder(0.04, 0.024, Vector3(0, -0.024, 0.098), 0.8, Vector3(PI / 2, 0, 0)),
					_ball(0.016, Vector3(0, -0.004, -0.106), 0.2),
					_cylinder(0.02, 0.0185, Vector3(-0.038, -0.079, 0.033), 0.35),
					_cylinder(0.02, 0.0185, Vector3(0.038, -0.079, 0.033), 0.35),
					_cylinder(0.02, 0.0185, Vector3(-0.039, -0.079, -0.037), 0.35),
					_cylinder(0.02, 0.0185, Vector3(0.039, -0.079, -0.037), 0.35),
					Collider.new(
						"cuboid",
						ear,
						Vector3(-0.072, 0.071, 0.046),
						0.005,
						Vector3(0.3, 0, 0.35),
						0.2,
					),
					Collider.new(
						"cuboid",
						ear,
						Vector3(0.072, 0.071, 0.046),
						0.005,
						Vector3(0.3, 0, -0.35),
						0.2,
					),
				],
				[
					Vector3.ZERO,
					Vector3(0, PI / 2, 0),
					Vector3(0, 0, PI / 2),
					Vector3(PI / 2, 0, 0),
					Vector3(0.45, 0.6, 0.85),
					Vector3(PI, 0.3, 0.2),
				],
			)
		"poop_plush":
			return Item.new(
				id,
				"粉色便便毛绒玩具",
				Vector3(0.236, 0.215, 0.22),
				Vector3(-0.004, -0.008, 0.003),
				"foam_plush",
				0.08,
				[
					_ball(0.075, Vector3(0, -0.0325, 0), 2.0),
					_ball(0.048, Vector3(0.066, -0.035, 0), 0.55),
					_ball(0.048, Vector3(-0.066, -0.035, 0), 0.55),
					_ball(0.048, Vector3(0, -0.035, 0.066), 0.55),
					_ball(0.048, Vector3(0, -0.035, -0.066), 0.55),
					_cylinder(0.092, 0.034, Vector3(0, -0.004, 0), 2.0),
					_cylinder(0.068, 0.026, Vector3(0, 0.052, 0), 1.0),
					_ball(0.02, Vector3(0, 0.0875, 0), 0.3),
				],
				[
					Vector3.ZERO,
					Vector3(0, 0.5, 0),
					Vector3(0, -0.5, 0),
					Vector3(0.25, 0.4, 0),
					Vector3(0, PI / 2, 0.2),
				],
			)
	if DuelConstraintPrototypes.is_prototype(id):
		return DuelConstraintPrototypes.build_item(id)
	return null


static func _ball(radius: float, center: Vector3, weight: float) -> Collider:
	return Collider.new("ball", Vector3.ONE * radius, center, 0.0, Vector3.ZERO, weight)


static func _cylinder(
	radius: float,
	half_height: float,
	center: Vector3,
	weight: float,
	angles := Vector3.ZERO,
) -> Collider:
	return Collider.new(
		"cylinder",
		Vector3(radius, half_height, radius),
		center,
		0.0,
		angles,
		weight,
	)


static func _fixture_ids(keys: Array[String]) -> Dictionary[String, PackedStringArray]:
	var ids: Dictionary[String, PackedStringArray] = { }
	for id: String in keys:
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
	var mass_weight: float
	var _local: Transform3D


	# 球的三个半长均为半径，圆柱半长为（半径、半高、半径）。
	func _init(
		kind: String,
		half: Vector3,
		center := Vector3.ZERO,
		bevel := 0.0,
		angles := Vector3.ZERO,
		weight := 1.0,
	) -> void:
		shape = kind
		half_extents = half
		offset = center
		border_radius = bevel
		rotation = angles
		mass_weight = weight
		_local = Transform3D(Basis.from_euler(angles, EULER_ORDER_XYZ), center)


	func local_transform() -> Transform3D:
		return _local


	func bounds() -> AABB:
		return local_transform() * AABB(-half_extents, 2.0 * half_extents)


# 目录子形状在构造后不再改变。按形状值与质心复用统计，避免同名变体误用旧几何。
class Geometry:
	const CACHE_LIMIT := 64
	static var _cache: Dictionary[Array, Geometry] = { }


	static func cached_count() -> int:
		return _cache.size()


	static func clear_cache() -> void:
		_cache.clear()


	var weight_sum := 0.0
	var bounds: AABB
	var volume := 0.0
	var area := 0.0
	var unit_inertia: Array[Vector3] = []


	static func for_item(item: Item) -> Geometry:
		return for_parts(item.colliders, item.center_of_mass)


	static func for_parts(
		colliders: Array[Collider],
		center_of_mass: Vector3 = Vector3.ZERO,
	) -> Geometry:
		var key := [center_of_mass]
		for part: Collider in colliders:
			key.append_array(
				[
					part.shape,
					part.half_extents,
					part.local_transform(),
					part.border_radius,
					part.mass_weight,
				]
			)
		if not _cache.has(key):
			if _cache.size() >= CACHE_LIMIT:
				_cache.clear()
			_cache[key] = Geometry.new(colliders, center_of_mass)
		return _cache[key]


	func _init(colliders: Array[Collider], center_of_mass: Vector3 = Vector3.ZERO) -> void:
		bounds = colliders[0].bounds()
		for part: Collider in colliders:
			weight_sum += part.mass_weight
			bounds = bounds.merge(part.bounds())
			unit_inertia.append(_inertia(part, part.local_transform().basis, center_of_mass))
			var half := part.half_extents
			match part.shape:
				"ball":
					area += 4.0 * PI * half.x ** 2
					volume += 4.0 / 3.0 * PI * half.x ** 3
				"capsule":
					area += 4.0 * PI * half.x * half.y
					volume += 2.0 * PI * half.x ** 2 * (half.y - half.x / 3.0)
				"cylinder":
					area += 2.0 * PI * half.x * (half.x + 2.0 * half.y)
					volume += 2.0 * PI * half.x ** 2 * half.y
				_:
					area += 8.0 * (half.x * half.y + half.y * half.z + half.z * half.x)
					volume += 8.0 * half.x * half.y * half.z


	func collider_mass(part: Collider, kg: float) -> float:
		return kg * part.mass_weight / weight_sum


	# Godot 暴露刚体局部三轴惯量。按旋转后的分量和平行轴定理累计单位质量转动惯量。
	static func _inertia(part: Collider, part_basis: Basis, center: Vector3) -> Vector3:
		var half := part.half_extents
		var diagonal := (Vector3.ONE * half.length_squared() - half * half) / 3.0
		if part.shape == "ball":
			diagonal = Vector3.ONE * 0.4 * half.x * half.x
		elif part.shape == "capsule":
			# 沿 Y 轴分为圆柱和两端半球，按体积加权后再转到刚体坐标系。
			var r := half.x
			var h := half.y - r
			var caps := 2.0 * r / (3.0 * h + 2.0 * r)
			var axial := lerpf(0.5, 0.4, caps) * r * r
			var transverse := lerpf(
				r * r / 4.0 + h * h / 3.0,
				0.4 * r * r + h * h + 0.75 * h * r,
				caps,
			)
			diagonal = Vector3(transverse, axial, transverse)
		elif part.shape == "cylinder":
			var transverse := half.x * half.x / 4.0 + half.y * half.y / 3.0
			diagonal = Vector3(transverse, half.x * half.x / 2.0, transverse)
		var offset := part.offset - center
		var total := Vector3.ONE * offset.length_squared() - offset * offset
		for axis: int in 3:
			total += part_basis[axis] * part_basis[axis] * diagonal[axis]
		return total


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
	var texture_material: String
	var tile_meters := 0.14
	var _geometry: Geometry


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
		match key:
			"sponge":
				texture_path = ROOT + "textures/sponge_pores.png"
			"microphone":
				texture_path = ROOT + "textures/mic_grille.png"
				texture_material = "grille"
				tile_meters = 0.045
			"plunger":
				texture_path = ROOT + "textures/plunger_wood.png"
				texture_material = "handle"
			"poop_plush":
				texture_path = ROOT + "textures/poop_plush.png"
				texture_material = "plush_pink"
				tile_meters = 0.11


	func geometry() -> Geometry:
		if _geometry == null:
			_geometry = Geometry.for_item(self)
		return _geometry


	func collider_mass(part: Collider) -> float:
		return geometry().collider_mass(part, mass)


	func collision_bounds() -> AABB:
		return geometry().bounds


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
