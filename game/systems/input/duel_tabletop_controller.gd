class_name DuelTabletopController
extends Node3D

signal pickup(item_id: String)
signal drag_confirm(item_id: String, orientation: Quaternion)
signal tabletop_contact(item_id: String, surface_kind: String, delta_v: float, source_kind: String)
signal tabletop_reset(item_id: String, reason: String)
signal drag_ratio_changed(ratio: float)
signal dropped(item_id: String)

const TOP := 0.78
const HALF := Vector3(0.94, 0, 0.72)
const MARGIN := 0.02
const LIFT := 0.10
const PROP_LAYER := 1 << 8
const TABLE_LAYER := 1 << 9
const ARRIVED := 0.004
const STOP_SPEED := 0.03
const MAX_SPEED := 3.0

var selected := ""
var pending := ""
var held := ""
var _attempt := -1
var _props: Dictionary[String, Prop] = { }
var _used: Dictionary[String, Node3D] = { }
var _pointer := DuelPointerDedup.new()
var _drag_id := DuelPointerDedup.NONE
var _offset: Vector3
var _target: Vector3
var _ratio := -1.0
var _spinning := false
var _lift_once := false


static func slot(index: int) -> Vector3:
	return Vector3((index % 3 - 1) * 0.56, TOP, -0.26 if index < 3 else 0.26)


static func drag_velocity(
	current: Vector3,
	target: Vector3,
	velocity: Vector3,
	mass: float,
	dt: float,
) -> Vector3:
	if (
		dt <= 0 or mass <= 0 or not current.is_finite()
		or not target.is_finite() or not velocity.is_finite()
	):
		return Vector3.ZERO
	# 临界阻尼的解析解。Jolt 先积分重力再更新位置，预补偿本步重力。
	var error := current.y - target.y
	var rest := (error + (velocity.y + 60.0 * error) * dt) * exp(-60.0 * dt)
	var travel := -error if rest * error < 0 else rest - error
	var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
	var vertical := clampf(travel / dt + gravity * dt, -MAX_SPEED, MAX_SPEED)
	var budget := sqrt(maxf(0.0, MAX_SPEED * MAX_SPEED - vertical * vertical))
	var gap := Vector2(target.x - current.x, target.z - current.z)
	var previous := Vector2(velocity.x, velocity.z)
	var brake := 2.05 / mass
	var desired := Vector2.ZERO
	if gap.length() > ARRIVED or previous.length() > STOP_SPEED:
		# v²/(2a) + v·dt/0.8 = gap，留出一个物理步的制动距离。
		var reserve := brake * dt / 0.8
		var twice := 2.0 * brake * gap.length()
		var speed := twice / (sqrt(twice + reserve * reserve) + reserve)
		desired = gap.normalized() * minf(speed, budget)
		if desired.dot(previous) < 0:
			desired = Vector2.ZERO
	var acceleration := brake if (desired - previous).dot(previous) < 0 else 1.5 / mass
	var next := previous.move_toward(desired, acceleration * dt).limit_length(budget)
	return Vector3(next.x, vertical, next.y)


func _ready() -> void:
	_surface("table", Vector3(1.88, 0.09, 1.44), Vector3(0, TOP - 0.045, 0))
	for side: float in [-1.0, 1.0]:
		_surface("rail", Vector3(0.05, 0.07, 1.54), Vector3(side * 0.965, TOP + 0.035, 0))
		_surface("rail", Vector3(1.88, 0.07, 0.05), Vector3(0, TOP + 0.035, side * 0.745))


func _physics_process(dt: float) -> void:
	for prop: Prop in _props.values():
		var id := prop.item.id
		if pending == id:
			continue
		if prop.position.y < TOP - 0.20:
			if selected == id:
				cancel()
			_reset(prop, "fall_reset")
			continue
		prop.emit_contacts(tabletop_contact)
		if prop.homing or held == id or ((_spinning or _lift_once) and selected == id):
			_follow(prop, dt)
	_lift_once = false


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_EXIT_TREE,
	]:
		cancel()


# 挂在与世界轴平行、y=0 的节点下，模型工厂沿用场景已有的缺图回退和卸载逻辑。
func setup(
	attempt: int,
	initial_pool: PackedStringArray,
	player_remaining: PackedStringArray,
	history: Array,
	make_model: Callable,
) -> void:
	clear()
	_set_ratio(0.0)
	_attempt = attempt
	for index: int in initial_pool.size():
		var id := initial_pool[index]
		if not DuelItems.can_display(id):
			push_error("%s 未登记桌面模型" % id)
			clear()
			return
		var item := DuelItems.get_item(id)
		var model: Node3D = make_model.call(item)
		if id not in player_remaining:
			var stand := Node3D.new()
			var half := DuelPrepController.half_extents(
				item,
				Basis.IDENTITY,
				DuelItemModel.bounds(model),
			)
			stand.position = slot(index) + Vector3.UP * half.y
			stand.add_child(model)
			for result: Dictionary in history:
				if result.player.item == id:
					stand.set_meta("remaining", result.player.remaining)
					stand.set_meta("display_precision", result.display_precision)
					stand.set_meta("round_number", result.round_number)
					break
			_used[id] = stand
			add_child(stand)
			continue
		var prop := Prop.new()
		prop.assemble(item, true)
		prop.collision_layer = PROP_LAYER
		prop.collision_mask = PROP_LAYER | TABLE_LAYER
		prop.slot = slot(index)
		prop.add_child(model)
		prop.visual = DuelItemModel.bounds(model)
		var bounds := item.dimensions + Vector3.ONE * 0.08
		bounds.x = clampf(bounds.x, 0.24, 0.38)
		bounds.z = clampf(bounds.z, 0.24, 0.38)
		bounds.y = maxf(bounds.y, 0.20)
		var center := Vector3.UP * (bounds.y - item.dimensions.y) * 0.25
		prop.hit_box = AABB(center - bounds * 0.5, bounds)
		_props[id] = prop
		add_child(prop)
		_reset(prop, "init")


func body_for(item_id: String) -> DuelBody:
	return _props.get(item_id)


func pending_bounds() -> AABB:
	var prop := _props[pending]
	return prop.global_transform * prop.visual


func used_display(item_id: String) -> Node3D:
	return _used.get(item_id)


func clear() -> void:
	cancel()
	pending = ""
	for node: Node3D in _props.values() + _used.values():
		remove_child(node)
		node.queue_free()
	_props.clear()
	_used.clear()


func set_attempt(attempt: int) -> void:
	if attempt == _attempt:
		return
	cancel()
	cancel_confirmation()
	_attempt = attempt


func cancel() -> void:
	_pointer.cancel()
	_drag_id = DuelPointerDedup.NONE
	end_rotation(true)
	if not held.is_empty():
		_release(false)
	selected = ""


func cancel_confirmation() -> bool:
	if pending.is_empty():
		return false
	var prop := _props[pending]
	pending = ""
	_reset(prop, "cancel_reset")
	_set_ratio(0.0)
	return true


# 和相机共用 Viewport 像素坐标。只有原生抬手可提交确认。
func handle_input(event: InputEvent, camera: Camera3D) -> bool:
	var id := DuelPointerDedup.pointer_id(event)
	if not pending.is_empty() or (_drag_id != DuelPointerDedup.NONE and _drag_id != id):
		return false
	match _pointer.feed(event):
		DuelPointerDedup.Action.DOWN:
			var prop := _pick(camera, event.position)
			var point: Variant = DuelPointerDedup.plane_point(camera, event.position, TOP)
			if prop == null or point == null:
				cancel()
				return false
			end_rotation(true)
			_drag_id = id
			held = prop.item.id
			selected = held
			prop.homing = false
			prop.arm_contacts()
			prop.sleeping = false
			_target = prop.position
			_offset = prop.position - to_local(point)
			pickup.emit(held)
			_set_ratio(0.0)
		DuelPointerDedup.Action.MOVE:
			_set_ratio(event.position.y / camera.get_viewport().get_visible_rect().size.y)
			var point: Variant = DuelPointerDedup.plane_point(camera, event.position, TOP)
			if point != null:
				_target = to_local(point) + _offset
		DuelPointerDedup.Action.UP:
			var ratio: float = event.position.y / camera.get_viewport().get_visible_rect().size.y
			_release(ratio >= DuelDropZone.CONFIRM)
		DuelPointerDedup.Action.CANCEL:
			cancel()
		_:
			return false
	return true


func apply_rotation(
	delta_world_quat: Quaternion,
	_angular_velocity: Vector3,
	_zone: String,
) -> void:
	if selected.is_empty() or not delta_world_quat.is_normalized():
		return
	var prop := _props[selected]
	if not _spinning and held.is_empty():
		_target = prop.position
	_spinning = true
	_lift_once = true
	prop.arm_contacts()
	prop.global_basis = Basis(delta_world_quat) * prop.global_basis.orthonormalized()
	# 帧间输入必须立即写入刚体，否则下一次物理同步会用旧朝向覆盖本次旋转。
	prop.force_update_transform()
	prop.angular_velocity = Vector3.ZERO
	prop.sleeping = false


func end_rotation(canceled: bool) -> void:
	if canceled:
		_lift_once = false
	if _spinning:
		_props[selected].angular_velocity = Vector3.ZERO
		_spinning = false


# 只扩大拾取范围，保留物品原有的物理碰撞体。重叠时取离相机最近的命中点。
func _pick(camera: Camera3D, pixel: Vector2) -> Prop:
	var ray := camera.project_ray_origin(pixel)
	var end := ray + camera.project_ray_normal(pixel) * camera.far
	var nearest: Prop
	var distance := INF
	for prop: Prop in _props.values():
		var local := prop.global_transform.affine_inverse()
		var hit: Variant = prop.hit_box.intersects_segment(local * ray, local * end)
		if hit == null:
			continue
		var depth := ray.distance_squared_to(prop.to_global(hit))
		if depth < distance:
			nearest = prop
			distance = depth
	return nearest


func _surface(kind: String, dimensions: Vector3, point: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = TABLE_LAYER
	body.collision_mask = PROP_LAYER
	body.set_meta("tabletop_surface", kind)
	body.position = point
	var material := PhysicsMaterial.new()
	material.friction = 0.5
	material.bounce = 0.12
	body.physics_material_override = material
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dimensions
	collision.shape = box
	body.add_child(collision)
	add_child(body)


func _set_ratio(ratio: float) -> void:
	_ratio = ratio
	drag_ratio_changed.emit(ratio)


func _release(confirm: bool) -> void:
	var prop := _props[held]
	var id := held
	held = ""
	_drag_id = DuelPointerDedup.NONE
	if not prop.is_inside_tree() or prop.position.y < TOP - 0.20:
		_set_ratio(0.0)
		dropped.emit(id)
		return
	var orientation := prop.global_basis.get_rotation_quaternion()
	var length := orientation.length_squared()
	if confirm and is_finite(length) and length > 1e-12:
		end_rotation(false)
		selected = ""
		pending = id
		prop.freeze = true
		prop.linear_velocity = Vector3.ZERO
		prop.angular_velocity = Vector3.ZERO
		_set_ratio(-1.0)
		drag_confirm.emit(id, orientation.normalized())
		return
	_set_ratio(0.0)
	prop.sleeping = false
	var target := _constrain(prop.position, prop.half(), 0.0)
	if target != prop.position:
		prop.home = target
		prop.homing = true
		_mark(prop, "oob_return")
	dropped.emit(id)


func _constrain(point: Vector3, half: Vector3, overhang: float) -> Vector3:
	var limit := (HALF - half - Vector3.ONE * MARGIN).max(Vector3.ZERO)
	point.x = clampf(point.x, -limit.x, limit.x)
	point.z = clampf(point.z, -limit.z, limit.z + overhang)
	return point


func _mark(prop: Prop, reason: String) -> void:
	prop.reset_contacts(reason)
	tabletop_reset.emit(prop.item.id, reason)


func _reset(prop: Prop, reason: String) -> void:
	prop.homing = false
	prop.position = prop.slot + Vector3.UP * prop.half().y
	prop.freeze = false
	prop.linear_velocity = Vector3.ZERO
	prop.angular_velocity = Vector3.ZERO
	prop.sleeping = false
	_mark(prop, reason)


func _follow(prop: Prop, dt: float) -> void:
	var half := prop.half()
	var point := prop.position
	var target := _constrain(_target, half, 0.38 * DuelDropZone.glow(_ratio))
	var lift := LIFT
	if prop.homing:
		prop.home = _constrain(prop.home, half, 0.0)
		target = prop.home
		var outside := absf(point.x) + half.x > HALF.x or absf(point.z) + half.z > HALF.z
		if not outside and not (_spinning and selected == prop.item.id):
			lift = 0.0
			var distance := Vector2(point.x - target.x, point.z - target.z).length()
			if distance <= ARRIVED and prop.linear_velocity.length() <= STOP_SPEED:
				prop.homing = false
				prop.linear_velocity = Vector3.ZERO
				return
	target.y = TOP + half.y + lift
	prop.linear_velocity = drag_velocity(point, target, prop.linear_velocity, prop.mass, dt)


class Prop extends DuelBody:
	const RAIL_GRACE := 12
	const TABLE_GRACE := 75

	var slot: Vector3
	var visual: AABB
	var hit_box: AABB
	var homing := false
	var home: Vector3
	var _source := "real"
	var _elapsed := 0
	var _impulses: Dictionary[String, float] = { }
	var _table_impulses: Dictionary[int, float] = { }
	var _rail_impulses: Dictionary[int, float] = { }


	func half() -> Vector3:
		return DuelPrepController.half_extents(item, basis, visual)


	func reset_contacts(reason: String) -> void:
		_source = reason
		_elapsed = 0
		_impulses.clear()


	func arm_contacts() -> void:
		if _source != "real":
			reset_contacts("real")


	func emit_contacts(contact: Signal) -> void:
		for kind: String in _impulses:
			var source := "real" if kind == "rail" and _elapsed >= RAIL_GRACE else _source
			contact.emit(item.id, kind, _impulses[kind] / mass, source)
		_impulses.clear()
		if homing or _source == "real":
			return
		_elapsed += 1
		# 初次落座或复位时长柄可能在一秒后才倾倒，待回稳再放开台面接触。
		if _source == "oob_return":
			if _elapsed >= RAIL_GRACE:
				arm_contacts()
		elif (
			_elapsed >= TABLE_GRACE and linear_velocity.length() < 0.12
			and angular_velocity.length() < 0.5
		):
			arm_contacts()


	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		super(state)
		_table_impulses.clear()
		_rail_impulses.clear()
		for i: int in state.get_contact_count():
			var other := state.get_contact_collider_object(i) as StaticBody3D
			if other == null or not other.has_meta("tabletop_surface"):
				continue
			var kind: String = other.get_meta("tabletop_surface")
			var impulse := state.get_contact_impulse(i).length()
			if impulse > 0.0:
				# Jolt 分别估算每个子形状的支撑冲量。只在同一子形状内求和，避免重复计算重力。
				var sums := _table_impulses if kind == "table" else _rail_impulses
				var shape := state.get_contact_local_shape(i)
				sums[shape] = sums.get(shape, 0.0) + impulse
				_impulses[kind] = maxf(_impulses.get(kind, 0.0), sums[shape])
