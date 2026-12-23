class_name DuelAssembly
extends RefCounted


static func surface(material_id: String, snapshot: Dictionary = { }) -> Dictionary:
	return DuelPhysicsCatalog.material(material_id, snapshot)


static func spec_for(item: DuelItems.Item, snapshot: Dictionary = { }) -> AssemblySpec:
	if DuelConstraintPrototypes.is_prototype(item.id):
		return DuelConstraintPrototypes.build_assembly(item.id, snapshot)
	var spec := AssemblySpec.new()
	spec.id = item.id
	if item.id == "hotdog":
		# 底部只留中央窄面，侧倾时由两边抬高的外沿接续支撑。
		var wall_half := Vector3(0.082, 0.018, 0.00875)
		var bun := PartSpec.custom(
			"bun",
			[
				DuelItems
				.Collider
				.new(
					"cuboid",
					Vector3(0.081, 0.009, 0.0095),
					Vector3(0, -0.018, 0),
					0.008,
					Vector3.ZERO,
					2.0,
				),
				DuelItems.Collider.new("cuboid", wall_half, Vector3(0, 0.009, -0.03325), 0.0075),
				DuelItems.Collider.new("cuboid", wall_half, Vector3(0, 0.009, 0.03325), 0.0075),
			],
			"foam_plush",
			0.06,
			Transform3D(Basis.IDENTITY, Vector3(0, -0.009, 0)),
			Vector3.ZERO,
			Vector3(0, -0.016, 0),
			false,
			Color.WHITE,
			1.0,
			Vector2(1.55, 0.35),
		)
		bun.item_id = item.id
		bun.apply_catalog_profile(DuelPhysicsCatalog.part_profile(item.id, "bun", snapshot))
		var sausage := PartSpec.custom(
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
			"rubber_grip",
			0.08,
			Transform3D(Basis.IDENTITY, Vector3(0, 0.0065, 0)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color.WHITE,
			1.0,
			Vector2(0.72, 0.22),
		)
		sausage.item_id = item.id
		sausage.apply_catalog_profile(DuelPhysicsCatalog.part_profile(item.id, "sausage", snapshot))
		spec.parts = [bun, sausage]
	elif item.id == "nunchaku":
		for i: int in DuelItems.STICK_ORIGINS.size():
			var part_id := "stick_a" if i == 0 else "stick_b"
			var stick := PartSpec.custom(
				part_id,
				DuelItems.stick_colliders(),
				item.material,
				item.mass * 0.5,
				Transform3D(Basis.IDENTITY, DuelItems.STICK_ORIGINS[i]),
			)
			stick.item_id = item.id
			stick.apply_catalog_profile(DuelPhysicsCatalog.part_profile(item.id, part_id, snapshot))
			spec.parts.append(stick)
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
		spec.parts.append(PartSpec.new(item, snapshot))
	_load_catalog_constraints(spec, item.id, snapshot)
	return spec


static func synthetic_overtake() -> AssemblySpec:
	var spec := AssemblySpec.new()
	spec.id = "synthetic_overtake"
	spec.parts.append(
		PartSpec.custom(
			"near_foam",
			[DuelItems.Collider.new("cuboid", Vector3(0.09, 0.045, 0.075), Vector3.ZERO, 0.008)],
			"foam_plush",
			0.06,
			Transform3D(Basis.IDENTITY, Vector3(-0.22, 0.0, 0.16)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color("5cc8ff"),
			0.4,
			Vector2(1.55, 0.35),
		)
	)
	spec.parts.append(
		PartSpec.custom(
			"far_ball",
			[DuelItems.Collider.new("ball", Vector3.ONE * 0.078)],
			"rubber_bouncy",
			0.22,
			Transform3D(Basis.IDENTITY, Vector3(0.22, 0.033, -0.16)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color("ff7a59"),
			1.0,
			Vector2(0.45, 0.45),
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
			"rubber_bouncy",
			0.22,
			Transform3D(Basis.IDENTITY, Vector3(-0.22, 0.04, 0.14)),
			Vector3.ZERO,
			Vector3.ZERO,
			true,
			Color("ff8c42"),
			1.0,
			Vector2(0.45, 0.45),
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
			1.0,
			Vector2(0.02, 0.3),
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
			"paper",
			0.25,
			Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.13)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color("7ce577"),
			1.0,
			Vector2(0.4, 0.12),
		)
	)
	spec.parts.append(
		PartSpec.custom(
			"link_rear",
			[DuelItems.Collider.new("cuboid", Vector3(0.08, 0.035, 0.09), Vector3.ZERO, 0.006)],
			"metal_hard",
			0.25,
			Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -0.13)),
			Vector3.ZERO,
			Vector3.ZERO,
			false,
			Color("c58af9"),
			1.0,
			Vector2(0.65, 0.25),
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


# 按三层独立参数推导装配物理状态，不引入跨物隐式缩放耦合。
static func derive(part: PartSpec, snapshot: Dictionary = { }) -> AssemblyState:
	var state := AssemblyState.new()
	state.part = part
	state.mass = (
		part.explicit_mass if part.explicit_mass > 0.0 else maxf(part.geometry.volume * 500.0, 0.01)
	)
	var mat := DuelPhysicsCatalog.material(part.material_id, snapshot)
	state.friction = float(mat.get("friction", 0.4))
	state.bounce = float(mat.get("bounce", 0.2))
	state.angular_damp = float(mat.get("angular_damp", 0.5))
	state.rolling = float(mat.get("rolling_damp", 0.8))
	state.gravity_scale = part.gravity_scale
	state.drag = Vector3(part.air_drag.x, part.air_drag.y, part.air_drag.x)
	state.membrane = part.membrane
	for i: int in part.colliders.size():
		var kg := part.geometry.collider_mass(part.colliders[i], state.mass)
		state.inertia += kg * part.geometry.unit_inertia[i]
	return state


static func _load_catalog_constraints(
	spec: AssemblySpec,
	item_id: String,
	snapshot: Dictionary,
) -> void:
	var resolved_snapshot := (
		snapshot if not snapshot.is_empty() else DuelPhysicsCatalog.active_snapshot()
	)
	var items: Variant = resolved_snapshot.get("items", { })
	if not items is Dictionary or not (items as Dictionary).has(item_id):
		return
	var item_entry: Variant = (items as Dictionary)[item_id]
	if not item_entry is Dictionary:
		return
	var entry := item_entry as Dictionary
	spec.scoring_policy = str(entry.get("scoring_policy", spec.scoring_policy))
	spec.scoring_part_id = str(entry.get("scoring_part_id", spec.scoring_part_id))
	spec.motor_settle_policy = str(entry.get("motor_settle_policy", spec.motor_settle_policy))
	var raw_constraints: Variant = entry.get("constraints", [])
	if not raw_constraints is Array:
		return
	for raw: Variant in raw_constraints:
		if raw is Dictionary:
			spec.constraints.append(DuelConstraintSpec.from_catalog_dict(raw as Dictionary))


class PartSpec:
	var id: String
	var item_id := ""
	var colliders: Array[DuelItems.Collider]
	var local_transform := Transform3D.IDENTITY
	var explicit_mass: float
	var material_id: String
	var gravity_scale := 1.0
	var air_drag := Vector2(0.4, 0.12)
	var membrane := Vector2.ZERO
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
		g_scale: float = 1.0,
		drag_xy: Vector2 = Vector2(0.4, 0.12),
		mem: Vector2 = Vector2.ZERO,
	) -> PartSpec:
		var part := PartSpec.new()
		part.id = part_id
		part.colliders = part_colliders
		part.local_transform = local
		part.explicit_mass = mass_kg
		part.material_id = material
		part.gravity_scale = g_scale
		part.air_drag = drag_xy
		part.membrane = mem
		part.scoring_anchor = anchor
		part.center_of_mass = com
		part.ccd = enable_ccd
		part.color = tint
		part.geometry = DuelItems.Geometry.for_parts(part_colliders, com)
		return part


	func deck_support_extent(body_basis: Basis, deck_normal: Vector3) -> float:
		if (
			colliders.size() == 1 and colliders[0].shape == "ball"
			and colliders[0].local_transform().origin == Vector3.ZERO
		):
			return colliders[0].half_extents.x
		var down := -deck_normal.normalized()
		var result := 0.0
		for collider: DuelItems.Collider in colliders:
			var local := collider.local_transform()
			var center := body_basis * local.origin
			var shape_basis := body_basis * local.basis
			var radius := 0.0
			match collider.shape:
				"ball":
					radius = collider.half_extents.x
				"capsule":
					var axial := absf(down.dot(shape_basis.y.normalized()))
					radius = axial * maxf(collider.half_extents.y - collider.half_extents.x, 0.0)
					radius += collider.half_extents.x
				"cylinder":
					var axial := absf(down.dot(shape_basis.y.normalized()))
					var radial := sqrt(maxf(0.0, 1.0 - axial * axial))
					radius = axial * collider.half_extents.y + radial * collider.half_extents.x
				_:
					for axis: int in 3:
						radius += absf(down.dot(shape_basis[axis])) * collider.half_extents[axis]
			result = maxf(result, down.dot(center) + radius)
		return result


	func _init(item: DuelItems.Item = null, snapshot: Dictionary = { }) -> void:
		if item == null:
			return
		id = item.id
		item_id = item.id
		colliders = item.colliders
		explicit_mass = item.mass
		material_id = item.material
		scoring_anchor = item.scoring_anchor
		center_of_mass = item.center_of_mass
		ccd = item.ccd
		geometry = item.geometry()
		var profile := DuelPhysicsCatalog.part_profile(item.id, id, snapshot)
		if not profile.is_empty():
			apply_catalog_profile(profile)


	func apply_catalog_profile(profile: Dictionary) -> void:
		if profile.is_empty():
			return
		material_id = str(profile.get("material_id", material_id))
		explicit_mass = float(profile.get("mass", explicit_mass))
		gravity_scale = float(profile.get("gravity_scale", gravity_scale))
		air_drag = Vector2(
			float(profile.get("air_drag_x", air_drag.x)),
			float(profile.get("air_drag_y", air_drag.y)),
		)
		if profile.has("membrane") and profile.membrane is Dictionary:
			var m := profile.membrane as Dictionary
			membrane = Vector2(float(m.get("terminal", 0.0)), float(m.get("lift", 0.0)))
		else:
			membrane = Vector2.ZERO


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
	var constraints: Array[DuelConstraintSpec] = []
	var scoring_policy := "leading_part"
	var scoring_part_id := ""
	var motor_settle_policy := "coast_on_wrap"


	func has_non_default_policies() -> bool:
		return (
			scoring_policy != "leading_part" or not scoring_part_id.is_empty()
			or motor_settle_policy != "coast_on_wrap"
		)


	func canonical_policy_tuple() -> Array:
		return ["policies:v2", scoring_policy, scoring_part_id, motor_settle_policy]


	func part_by_id(part_id: String) -> PartSpec:
		for part: PartSpec in parts:
			if part.id == part_id:
				return part
		return null


class AssemblyState:
	var part: PartSpec
	var mass: float
	var inertia := Vector3.ZERO
	var friction := 0.0
	var bounce := 0.0
	var gravity_scale := 1.0
	var drag: Vector3
	var angular_damp: float
	var rolling: float
	var membrane := Vector2.ZERO
