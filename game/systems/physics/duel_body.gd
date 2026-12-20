class_name DuelBody
extends RigidBody3D

# 同步接触台面、承托、侧墙及挡板时，复合物品单步可能超过 40 个触点。
const CONTACT_LIMIT := 128

const SLOW_PLANAR := 0.22
const SLOW_VERTICAL := 0.05
const SLOW_DRAG := Vector3(4, 0, 4)
const WRAP_SECONDS := 0.28

var assembly: DuelAssembly.AssemblyState
var item: DuelItems.Item
var backstop: StaticBody3D
var deck: StaticBody3D
var hit_wall := false
var contacts := 0
var air_contacts := 0
var impact_speed := 0.0
var _membrane: DuelMembrane
var _impact := false
var _tabletop := false
var _ccd := false


static func _shape(part: DuelItems.Collider) -> Shape3D:
	var half := part.half_extents
	if part.shape == "ball":
		var sphere := SphereShape3D.new()
		sphere.radius = half.x
		return sphere
	if part.shape == "capsule":
		var capsule := CapsuleShape3D.new()
		capsule.radius = half.x
		capsule.height = 2.0 * half.y
		return capsule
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


func clear() -> void:
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	hit_wall = false
	contacts = 0
	air_contacts = 0
	impact_speed = 0.0
	_impact = false
	_ccd = false
	_membrane = null
	item = null
	assembly = null
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()


func part_id() -> String:
	return assembly.part.id if assembly != null and assembly.part != null else ""


func assemble(spec: DuelItems.Item, tabletop := false, snapshot: Dictionary = { }) -> void:
	var part := DuelAssembly.PartSpec.new(spec, snapshot)
	assemble_part(part, spec.ccd, tabletop, snapshot)
	item = spec


func assemble_part(
	part: DuelAssembly.PartSpec,
	ccd := false,
	tabletop := false,
	snapshot: Dictionary = { },
) -> void:
	item = null
	_tabletop = tabletop
	_ccd = ccd or part.ccd
	freeze = true
	can_sleep = false
	continuous_cd = _ccd
	max_contacts_reported = CONTACT_LIMIT
	assembly = DuelAssembly.derive(part, snapshot)
	mass = assembly.mass
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = part.center_of_mass
	for collider: DuelItems.Collider in part.colliders:
		var collision := CollisionShape3D.new()
		collision.transform = collider.local_transform()
		collision.shape = _shape(collider)
		add_child(collision)
	inertia = assembly.inertia
	var surface := PhysicsMaterial.new()
	surface.friction = assembly.friction
	surface.bounce = assembly.bounce
	physics_material_override = surface
	gravity_scale = 1.0 if tabletop else assembly.gravity_scale
	linear_damp_mode = DAMP_MODE_REPLACE
	linear_damp = assembly.drag.x if tabletop else 0.0
	angular_damp_mode = DAMP_MODE_REPLACE
	angular_damp = assembly.angular_damp
	if not tabletop and assembly.membrane.x > 0.0:
		_membrane = DuelMembrane.new(assembly.membrane, self)


func place(pose: Transform3D) -> void:
	transform = pose * assembly.part.local_transform
	if is_inside_tree():
		force_update_transform()


func launch(velocity: Vector3, spin: Vector3) -> void:
	# 高速试验单步可穿过整面墙。常规零初速投放保留目录的 CCD 配置。
	continuous_cd = _ccd or velocity.length() * DuelRace.STEP >= DuelTrack.WALL
	freeze = false
	linear_velocity = velocity
	angular_velocity = spin


func respond_to_deck(wrapping_up: bool) -> void:
	if _membrane == null or assembly == null:
		return
	var frame := DuelTrack.frame(DuelTrack.distance_at(position.z))
	var gap := (position - frame.origin).dot(frame.basis.y) - assembly.part.deck_support_extent(
		global_transform.basis,
		frame.basis.y,
	)
	linear_velocity = _membrane.after_step(
		linear_velocity,
		frame.basis.y,
		gap,
		_impact,
		wrapping_up,
	)


func apply_resistance(wrapping_up: bool, dt: float) -> void:
	if _tabletop:
		return
	var drag := assembly.drag
	var velocity := linear_velocity
	if Vector2(velocity.x, velocity.z).length() < SLOW_PLANAR and absf(velocity.y) < SLOW_VERTICAL:
		drag += SLOW_DRAG
	velocity /= Vector3.ONE + drag * dt
	if _membrane != null:
		velocity = _membrane.before_step(self, velocity, dt, wrapping_up)
	var spin := angular_velocity.move_toward(Vector3.ZERO, assembly.rolling * dt)
	if wrapping_up:
		var decay := exp(-dt / WRAP_SECONDS)
		velocity *= Vector3(decay, 1, decay)
		spin *= decay
		physics_material_override.bounce = 0.0
	linear_velocity = velocity
	angular_velocity = spin


func telemetry() -> Dictionary:
	var world := global_transform if is_inside_tree() else transform
	var anchor := transform * assembly.part.scoring_anchor
	return {
		"transform": transform,
		"anchor_world": world * assembly.part.scoring_anchor,
		"center_world": world * center_of_mass,
		"impact_speed": impact_speed,
		"s": DuelTrack.score(anchor),
		"hit_wall": hit_wall,
		"contacts": contacts,
		"air_contacts": air_contacts,
		"velocity": linear_velocity,
		"spin": angular_velocity,
	}


# 偏置子形状随旋转可能在单步内越过薄壳。
# 逐点扣除已有位移，避免多个支撑点重复推离滑面。冲量仍由 Jolt 求解。
func deck_recovery(local_pose: Transform3D) -> Vector3:
	if assembly == null:
		return Vector3.ZERO
	var recovery := Vector3.ZERO
	for part: DuelItems.Collider in assembly.part.colliders:
		if part.offset.is_zero_approx():
			continue
		var half := part.half_extents
		var center := local_pose * part.offset
		if part.shape == "ball":
			recovery += DuelTrack.sphere_recovery(center + recovery, half.x)
			continue
		var axes := local_pose.basis * part.local_transform().basis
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
	if deck != null and assembly != null and not freeze:
		var recovery := deck_recovery(deck.global_transform.affine_inverse() * state.transform)
		if not recovery.is_zero_approx():
			state.transform = state.transform.translated(deck.global_basis * recovery)
	contacts = state.get_contact_count()
	impact_speed = 0.0
	_impact = false
	air_contacts = 0
	for i: int in contacts:
		var other := state.get_contact_collider_object(i)
		if other != null and other.has_meta("air_wall"):
			air_contacts += 1
		if state.get_contact_impulse(i).length_squared() <= 0.0:
			continue
		# 只取法向相对速度，沿台面滑动不会反复触发撞击声。
		var relative := state.get_contact_local_velocity_at_position(i)
		relative -= state.get_contact_collider_velocity_at_position(i)
		impact_speed = maxf(impact_speed, absf(relative.dot(state.get_contact_local_normal(i))))
		if backstop != null and other == backstop:
			hit_wall = true
		elif deck != null and other == deck:
			_impact = true
