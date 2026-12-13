class_name DuelBody
extends RigidBody3D

# 同步接触台面、承托、侧墙及挡板时，复合物品单步可能超过 40 个触点。
const CONTACT_LIMIT := 128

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

var item: DuelItems.Item
var backstop: StaticBody3D
var deck: StaticBody3D
var hit_wall := false
var contacts := 0
var impact_speed := 0.0
var _membrane: DuelMembrane
var _impact := false
var _drag: Vector3
var _rolling: float


static func _weight(part: DuelItems.Collider) -> float:
	var value: Variant = part.get("mass_weight")
	return 1.0 if value == null else float(value)


static func _shape(part: DuelItems.Collider) -> Shape3D:
	var half := part.half_extents
	if part.shape == "ball":
		var sphere := SphereShape3D.new()
		sphere.radius = half.x
		return sphere
	if part.shape == "cylinder":
		var cylinder := CylinderShape3D.new()
		cylinder.height = 2.0 * half.y
		cylinder.radius = half.x
		return cylinder
	var box := BoxShape3D.new()
	box.size = half * 2.0
	box.margin = _bevel(part)
	return box


static func _bevel(part: DuelItems.Collider) -> float:
	var half := part.half_extents
	return minf(part.border_radius, half[half.min_axis_index()] - 0.001)


# Godot 暴露刚体局部三轴惯量。按旋转后的分量和平行轴定理累计单位质量转动惯量。
static func _inertia(part: DuelItems.Collider, part_basis: Basis, center: Vector3) -> Vector3:
	var half := part.half_extents
	var diagonal := (Vector3.ONE * half.length_squared() - half * half) / 3.0
	if part.shape == "ball":
		diagonal = Vector3.ONE * 0.4 * half.x * half.x
	elif part.shape == "cylinder":
		var transverse := half.x * half.x / 4.0 + half.y * half.y / 3.0
		diagonal = Vector3(transverse, half.x * half.x / 2.0, transverse)
	var offset := part.offset - center
	var total := Vector3.ONE * offset.length_squared() - offset * offset
	for axis: int in 3:
		total += part_basis[axis] * part_basis[axis] * diagonal[axis]
	return total


func clear() -> void:
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	hit_wall = false
	contacts = 0
	impact_speed = 0.0
	_impact = false
	_membrane = null
	item = null
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()


func assemble(spec: DuelItems.Item, tabletop := false) -> void:
	item = spec
	freeze = true
	can_sleep = false
	continuous_cd = spec.ccd
	max_contacts_reported = CONTACT_LIMIT
	mass = spec.mass
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = spec.center_of_mass
	var weight_sum := 0.0
	for part: DuelItems.Collider in spec.colliders:
		weight_sum += _weight(part)
	var tensor := Vector3.ZERO
	for part: DuelItems.Collider in spec.colliders:
		var collision := CollisionShape3D.new()
		collision.position = part.offset
		collision.basis = Basis.from_euler(part.rotation, EULER_ORDER_XYZ)
		collision.shape = _shape(part)
		add_child(collision)
		var kg := spec.mass * _weight(part) / weight_sum
		tensor += kg * _inertia(part, collision.basis, spec.center_of_mass)
	inertia = tensor
	var params: Array = SURFACES[spec.material]
	var surface := PhysicsMaterial.new()
	surface.friction = params[0]
	surface.bounce = params[1]
	physics_material_override = surface
	gravity_scale = 1.0 if tabletop else params[2]
	linear_damp_mode = DAMP_MODE_REPLACE
	linear_damp = params[3] if tabletop else 0.0
	angular_damp_mode = DAMP_MODE_REPLACE
	angular_damp = params[5]
	_drag = Vector3(params[3], params[4], params[3])
	_rolling = params[6]
	if not tabletop and DuelMembrane.MATERIALS.has(spec.material):
		_membrane = DuelMembrane.new(spec.material, self)


func respond_to_deck(wrapping_up: bool) -> void:
	if _membrane == null:
		return
	var frame := DuelTrack.frame(DuelTrack.distance_at(position.z))
	var gap := (position - frame.origin).dot(frame.basis.y) - item.colliders[0].half_extents.x
	linear_velocity = _membrane.after_step(
		linear_velocity,
		frame.basis.y,
		gap,
		_impact,
		wrapping_up,
	)


func apply_resistance(wrapping_up: bool, dt: float) -> void:
	var drag := _drag
	var velocity := linear_velocity
	if Vector2(velocity.x, velocity.z).length() < 0.22 and absf(velocity.y) < 0.05:
		drag += Vector3(4, 0, 4)
	velocity /= Vector3.ONE + drag * dt
	if _membrane != null:
		velocity = _membrane.before_step(self, velocity, dt, wrapping_up)
	var spin := angular_velocity.move_toward(Vector3.ZERO, _rolling * dt)
	if wrapping_up:
		var decay := exp(-dt / 0.28)
		velocity *= Vector3(decay, 1, decay)
		spin *= decay
		physics_material_override.bounce = 0.0
	linear_velocity = velocity
	angular_velocity = spin


func telemetry() -> Dictionary:
	var anchor := transform * item.scoring_anchor
	return {
		"transform": transform,
		"anchor_world": global_transform * item.scoring_anchor if is_inside_tree() else anchor,
		"s": DuelTrack.score(anchor),
		"hit_wall": hit_wall,
		"contacts": contacts,
		"velocity": linear_velocity,
		"spin": angular_velocity,
	}


# 偏置子形状随旋转可能在单步内越过薄壳。
# 逐点扣除已有位移，避免多个支撑点重复推离滑面。冲量仍由 Jolt 求解。
func deck_recovery(local_pose: Transform3D) -> Vector3:
	var recovery := Vector3.ZERO
	for part: DuelItems.Collider in item.colliders:
		if part.offset.is_zero_approx():
			continue
		var half := part.half_extents
		var center := local_pose * part.offset
		if part.shape == "ball":
			recovery += DuelTrack.sphere_recovery(center + recovery, half.x)
			continue
		var axes := local_pose.basis * Basis.from_euler(part.rotation, EULER_ORDER_XYZ)
		if part.shape == "cylinder":
			recovery += DuelTrack.cylinder_recovery(center + recovery, axes.y.normalized(), half)
			continue
		var bevel := _bevel(part)
		var inner := AABB(-half, 2.0 * half).grow(-bevel)
		for i: int in 8:
			var point := center + axes * inner.get_endpoint(i)
			recovery += DuelTrack.sphere_recovery(point + recovery, bevel)
	return recovery


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if deck != null and item != null and not freeze:
		var recovery := deck_recovery(deck.global_transform.affine_inverse() * state.transform)
		if not recovery.is_zero_approx():
			state.transform = state.transform.translated(deck.global_basis * recovery)
	contacts = state.get_contact_count()
	impact_speed = 0.0
	_impact = false
	for i: int in contacts:
		if state.get_contact_impulse(i).length_squared() <= 0.0:
			continue
		# 只取法向相对速度，沿台面滑动不会反复触发撞击声。
		var relative := state.get_contact_local_velocity_at_position(i)
		relative -= state.get_contact_collider_velocity_at_position(i)
		impact_speed = maxf(impact_speed, absf(relative.dot(state.get_contact_local_normal(i))))
		var other := state.get_contact_collider_object(i)
		if backstop != null and other == backstop:
			hit_wall = true
		elif deck != null and other == deck:
			_impact = true
