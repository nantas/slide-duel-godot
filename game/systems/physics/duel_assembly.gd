class_name DuelAssembly
extends RefCounted

# 原型 tuning.ts 材质参数。摩擦、弹性、重力倍率、水平和竖直空阻、角阻尼、滚动阻尼。
const SURFACES := {
	"foam": [0.336, 0.06, 0.4, 1.55, 0.35, 1.15, 0.75],
	"metal_plastic": [0.325, 0.12, 1.0, 0.65, 0.25, 1.1, 1.6],
	"latex_balloon": [0.186, 0.729, 0.173, 0.101, 0.395, 0.559, 6.438],
	"ceramic": [0.569, 0.179, 1.0, 0.02, 0.3, 0.135, 0.521],
	"soap_wax": [0.094, 0.18, 1.0, 0.58, 0.12, 2.8, 2.05],
	"solid_rubber": [0.36, 0.83, 1.0, 0.45, 0.45, 0.185, 0.6],
	"crumpled_paper": [0.375, 0.14, 1.0, 0.7, 0.22, 1.6, 1.6],
	"paperback": [0.23, 0.22, 1.0, 0.4, 0.12, 0.385, 0.835],
	"mic_metal": [0.265, 0.34, 1.0, 0.14, 0.12, 0.13, 0.3],
	"rubber_cup": [0.5, 0.14, 1.0, 0.72, 0.22, 1.05, 2.6],
	"smooth_toy_plastic": [0.4, 0.52, 1.0, 0.01, 0.12, 0.48, 1.38],
	"piggy_ceramic": [0.41, 0.36, 1.0, 0.03, 0.12, 0.12, 0.32],
	"plush_fabric": [0.62, 0.17, 0.7, 1.4, 0.3, 0.6, 0.86],
}

# 样品材质不进入正式目录回放指纹。摩擦、回弹和旋转阻尼来自原型，空气阻力沿用同类材质。
const SAMPLE_SURFACES := {
	"sponge_foam": [0.537, 0.035, 1.0, 1.55, 0.35, 2.57, 0.75],
	"wood": [0.4, 0.25, 1.0, 0.4, 0.12, 1.6, 0.835],
	"soft_rubber": [0.68, 0.08, 1.0, 0.72, 0.22, 5.1, 2.6],
}

static var _references: Dictionary[String, PartSpec] = { }


static func surface(material: String) -> Array:
	return SAMPLE_SURFACES.get(material, SURFACES.get(material, []))


static func spec_for(item: DuelItems.Item) -> AssemblySpec:
	var spec := AssemblySpec.new()
	spec.id = item.id
	if item.id == "hotdog":
		spec.parts = [
			PartSpec.custom(
				"bun",
				[
					DuelItems
					.Collider
					.new(
						"cuboid",
						Vector3(0.081, 0.009, 0.035),
						Vector3(0, -0.018, 0),
						0.008,
						Vector3.ZERO,
						2.0,
					),
					DuelItems
					.Collider
					.new(
						"cuboid",
						Vector3(0.082, 0.0225, 0.00875),
						Vector3(0, 0.0045, -0.03325),
						0.0075,
					),
					DuelItems
					.Collider
					.new(
						"cuboid",
						Vector3(0.082, 0.0225, 0.00875),
						Vector3(0, 0.0045, 0.03325),
						0.0075,
					),
				],
				"sponge_foam",
				0.06,
				Transform3D(Basis.IDENTITY, Vector3(0, -0.009, 0)),
				Vector3.ZERO,
				Vector3(0, -0.016, 0),
			),
			PartSpec.custom(
				"sausage",
				[
					DuelItems
					.Collider
					.new(
						"capsule",
						Vector3(0.022, 0.09, 0.022),
						Vector3.ZERO,
						0.0,
						Vector3(0, 0, -PI / 2),
					)
				],
				"soft_rubber",
				0.08,
				Transform3D(Basis.IDENTITY, Vector3(0, 0.0065, 0)),
			),
		]
	elif item.id == "nunchaku":
		for i: int in DuelItems.STICK_ORIGINS.size():
			spec.parts.append(
				PartSpec.custom(
					"stick_a" if i == 0 else "stick_b",
					DuelItems.stick_colliders(),
					item.material,
					item.mass * 0.5,
					Transform3D(Basis.IDENTITY, DuelItems.STICK_ORIGINS[i]),
				)
			)
		var rope := JointSpec.new(
			"stick_a",
			"stick_b",
			"rope",
			Transform3D.IDENTITY,
			"chain",
			false,
		)
		rope.anchor_a = DuelItems.STICK_ANCHOR
		rope.anchor_b = DuelItems.STICK_ANCHOR
		rope.length = 0.156
		spec.joints.append(rope)
	else:
		spec.parts.append(PartSpec.new(item))
	return spec


static func synthetic_overtake() -> AssemblySpec:
	var spec := AssemblySpec.new()
	spec.id = "synthetic_overtake"
	spec.parts.append(
		PartSpec.custom(
			"near_foam",
			[DuelItems.Collider.new("cuboid", Vector3(0.09, 0.045, 0.075), Vector3.ZERO, 0.008)],
			"foam",
			0.06,
			Transform3D(Basis.IDENTITY, Vector3(-0.22, 0.0, 0.16)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color("5cc8ff"),
		)
	)
	spec.parts.append(
		PartSpec.custom(
			"far_ball",
			[DuelItems.Collider.new("ball", Vector3.ONE * 0.078)],
			"solid_rubber",
			0.22,
			Transform3D(Basis.IDENTITY, Vector3(0.22, 0.033, -0.16)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color("ff7a59"),
		)
	)
	return spec


static func synthetic_wall_rebound() -> AssemblySpec:
	var spec := AssemblySpec.new()
	spec.id = "synthetic_wall_rebound"
	spec.parts.append(
		PartSpec.custom(
			"rebound_ball",
			[DuelItems.Collider.new("ball", Vector3.ONE * 0.08)],
			"solid_rubber",
			0.22,
			Transform3D(Basis.IDENTITY, Vector3(-0.22, 0.04, 0.14)),
			Vector3.ZERO,
			Vector3.ZERO,
			true,
			Color("ff8c42"),
		)
	)
	spec.parts.append(
		PartSpec.custom(
			"anchor_block",
			[DuelItems.Collider.new("cuboid", Vector3(0.08, 0.04, 0.08), Vector3.ZERO, 0.008)],
			"ceramic",
			0.32,
			Transform3D(Basis.IDENTITY, Vector3(0.22, 0.0, -0.14)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color("ffd166"),
		)
	)
	return spec


static func synthetic_jointed() -> AssemblySpec:
	var spec := AssemblySpec.new()
	spec.id = "synthetic_jointed"
	spec.parts.append(
		PartSpec.custom(
			"link_front",
			[DuelItems.Collider.new("cuboid", Vector3(0.08, 0.035, 0.09), Vector3.ZERO, 0.006)],
			"paperback",
			0.25,
			Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.13)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color("7ce577"),
		)
	)
	spec.parts.append(
		PartSpec.custom(
			"link_rear",
			[DuelItems.Collider.new("cuboid", Vector3(0.08, 0.035, 0.09), Vector3.ZERO, 0.006)],
			"metal_plastic",
			0.25,
			Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -0.13)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color("c58af9"),
		)
	)
	spec.joints.append(
		JointSpec.new(
			"link_front",
			"link_rear",
			"pin",
			Transform3D(Basis.IDENTITY, Vector3.ZERO),
			"coupler",
		)
	)
	return spec


static func synthetic_launch(
	spec: AssemblySpec,
	lane: int,
	origin_offset: Vector3 = Vector3(0.0, 0.16, 0.34),
	velocity: Vector3 = Vector3.ZERO,
	spin: Vector3 = Vector3.ZERO,
	part_velocities: Dictionary = { },
	part_spins: Dictionary = { },
) -> Dictionary:
	var origin := Vector3(
		DuelTrack.CENTERS[lane] + origin_offset.x,
		origin_offset.y,
		origin_offset.z,
	)
	return {
		"item": spec.id,
		"fixture": "synthetic",
		"ratios": Vector3.ZERO,
		"transform": Transform3D(Basis.IDENTITY, origin),
		"velocity": velocity,
		"spin": spin,
		"part_velocities": part_velocities.duplicate(),
		"part_spins": part_spins.duplicate(),
	}


# 目录中每种材质已有一个按米、千克标定的参照物。用其等效密度和单位面积阻力推导新规格。
static func derive(part: PartSpec) -> AssemblyState:
	if _references.is_empty():
		for id: String in DuelItems.IDS:
			var item := DuelItems.get_item(id)
			if not _references.has(item.material):
				_references[item.material] = PartSpec.new(item)
		for id: String in DuelItems.SAMPLE_IDS:
			for sample: PartSpec in spec_for(DuelItems.get_item(id)).parts:
				if not _references.has(sample.material_id):
					_references[sample.material_id] = sample
	var reference := _references[part.material_id]
	var state := AssemblyState.new()
	state.part = part
	state.mass = part.explicit_mass
	if state.mass <= 0.0:
		state.mass = reference.explicit_mass * (part.geometry.volume / reference.geometry.volume)
	var ratio := (part.geometry.area / reference.geometry.area) * (
		reference.explicit_mass / state.mass
	)
	var params := surface(part.material_id)
	state.drag = Vector3(params[3], params[4], params[3]) * ratio
	state.angular_damp = params[5] * ratio
	state.rolling = params[6] * ratio
	for i: int in part.colliders.size():
		var kg := part.geometry.collider_mass(part.colliders[i], state.mass)
		state.inertia += kg * part.geometry.unit_inertia[i]
	return state


class PartSpec:
	var id: String
	var colliders: Array[DuelItems.Collider]
	var local_transform := Transform3D.IDENTITY
	var explicit_mass: float
	var material_id: String
	var scoring_anchor: Vector3
	var center_of_mass: Vector3
	var ccd := false
	var color := Color.WHITE
	var geometry: DuelItems.Geometry


	static func custom(
		part_id: String,
		part_colliders: Array[DuelItems.Collider],
		material: String,
		mass_kg: float = 0.0,
		local: Transform3D = Transform3D.IDENTITY,
		anchor: Vector3 = Vector3.ZERO,
		com: Vector3 = Vector3.ZERO,
		enable_ccd: bool = false,
		tint: Color = Color.WHITE,
	) -> PartSpec:
		var part := PartSpec.new()
		part.id = part_id
		part.colliders = part_colliders
		part.local_transform = local
		part.explicit_mass = mass_kg
		part.material_id = material
		part.scoring_anchor = anchor
		part.center_of_mass = com
		part.ccd = enable_ccd
		part.color = tint
		part.geometry = DuelItems.Geometry.for_parts(part_colliders, com)
		return part


	func _init(item: DuelItems.Item = null) -> void:
		if item == null:
			return
		id = item.id
		colliders = item.colliders
		explicit_mass = item.mass
		material_id = item.material
		scoring_anchor = item.scoring_anchor
		center_of_mass = item.center_of_mass
		ccd = item.ccd
		geometry = item.geometry()


class JointSpec:
	var id: String
	var parent_id: String
	var child_id: String
	var kind := "fixed"
	var local_transform := Transform3D.IDENTITY
	var exclude_nodes_from_collision := true
	# 绳索始终使用两个部件各自的局部锚点。其他关节默认沿用装配局部坐标系下的公共帧。
	var use_anchors := false
	var anchor_a := Vector3.ZERO
	var anchor_b := Vector3.ZERO
	var axis := Vector3.BACK
	var limit_enabled := false
	var lower_limit := 0.0
	var upper_limit := 0.0
	var length := 0.0


	func _init(
		parent: String = "",
		child: String = "",
		joint_kind: String = "fixed",
		frame: Transform3D = Transform3D.IDENTITY,
		joint_id: String = "",
		exclude_collision: bool = true,
	) -> void:
		id = joint_id
		parent_id = parent
		child_id = child
		kind = joint_kind
		local_transform = frame
		exclude_nodes_from_collision = exclude_collision


	func validation_error() -> String:
		if kind not in ["fixed", "pin", "ball", "hinge", "rope"]:
			return "未知关节类型 %s" % kind
		if (
			not local_transform.is_finite() or not anchor_a.is_finite()
			or not anchor_b.is_finite() or not axis.is_finite() or not is_finite(length)
			or not is_finite(lower_limit) or not is_finite(upper_limit)
		):
			return "关节参数必须为有限数"
		if kind == "hinge":
			if axis.length_squared() <= 1e-12 or not is_finite(axis.length_squared()):
				return "铰链轴无法归一化"
			if limit_enabled and lower_limit > upper_limit:
				return "铰链角度下限超过上限"
		if kind == "rope" and length <= 0.0:
			return "绳长必须大于零"
		return ""


class AssemblySpec:
	var id := ""
	var parts: Array[PartSpec] = []
	var joints: Array[JointSpec] = []


	func part_by_id(part_id: String) -> PartSpec:
		for part: PartSpec in parts:
			if part.id == part_id:
				return part
		return null


class AssemblyState:
	var part: PartSpec
	var mass: float
	var inertia := Vector3.ZERO
	var drag: Vector3
	var angular_damp: float
	var rolling: float
