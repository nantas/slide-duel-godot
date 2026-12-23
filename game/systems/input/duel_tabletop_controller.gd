class_name DuelTabletopController
extends Node3D

signal pickup(item_id: String)
signal drag_confirm(item_id: String, orientation: Quaternion)
signal tabletop_contact(item_id: String, surface_kind: String, delta_v: float, source_kind: String)
signal tabletop_reset(item_id: String, reason: String)
signal drag_ratio_changed(ratio: float)
signal drag_zone_changed(zone: String)
signal dropped(item_id: String)

const TOP := 0.78
const HALF := Vector3(0.74, 0, 0.92)
const START_LINE_Z := 0.14
const RAMP_ANGLE_DEG := 25.0
const RAMP_FRICTION := 0.38
const RAMP_ANGLE := deg_to_rad(RAMP_ANGLE_DEG)
const RAMP_SLOPE := tan(RAMP_ANGLE)
const RAMP_LENGTH := START_LINE_Z + HALF.z
const RAMP_DROP := RAMP_LENGTH * RAMP_SLOPE
const RAMP_END_Y := TOP - RAMP_DROP
const RAIL := 0.05
const RAIL_HEIGHT := 0.07
const OUTER_HALF := Vector3(HALF.x + RAIL, 0, HALF.z + RAIL)
const MARGIN := 0.02
const OVERHANG := 0.24
const DRAG_LIFT := 0.045
const LIFT := 0.10
const PROP_LAYER := 1 << 8
const TABLE_LAYER := 1 << 9
const ARRIVED := 0.004
const STOP_SPEED := 0.03
const PUSH_FORCE := 7.5
const BRAKE_FORCE := 10.0
const MAX_SPEED := 4.2
const FLICK_WINDOW := 0.10
const FLICK_STALE := 0.07
const TRACK_WINDOW := 0.06
const TRACK_STALE := 0.025
const MIN_FLICK_TIME := 0.008
const POSE_ANIM_SECONDS := 0.15
const TAP_SLOP_PX := 8.0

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
var _drag_zone := ""
var _spinning := false
var _lift_once := false
var _pose_hold := false
var _pose_target := Quaternion.IDENTITY
var _remembered_poses: Dictionary[String, Quaternion] = { }
var _tap_down := Vector2.ZERO
var _tap_moved := false
var _visual_from: Dictionary[String, Quaternion] = { }
var _visual_age: Dictionary[String, float] = { }
var _clock := 0.0
var _last_move := -1.0
var _trail: Array[Vector3] = []


static func is_on_ramp(local_z: float) -> bool:
	return local_z < START_LINE_Z


static func surface_y(local_z: float) -> float:
	if local_z >= START_LINE_Z:
		return TOP
	var run := clampf(START_LINE_Z - local_z, 0.0, RAMP_LENGTH)
	return TOP - run * RAMP_SLOPE


static func surface_normal(local_z: float) -> Vector3:
	if local_z < START_LINE_Z:
		return Vector3(0.0, cos(RAMP_ANGLE), -sin(RAMP_ANGLE))
	return Vector3.UP


static func slot(index: int) -> Vector3:
	@warning_ignore("integer_division")
	var row := index / 3
	var col := index % 3
	var x := (-0.28 if row == 0 else -0.42) + col * 0.35
	var z := 0.34 if row == 0 else 0.62
	return Vector3(x, TOP, z)


static func drag_velocity(
	current: Vector3,
	target: Vector3,
	velocity: Vector3,
	mass: float,
	dt: float,
	target_velocity := Vector3.ZERO,
) -> Vector3:
	if (
		dt <= 0 or mass <= 0 or not current.is_finite() or not target.is_finite()
		or not velocity.is_finite() or not target_velocity.is_finite()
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
	var pointer := Vector2(target_velocity.x, target_velocity.z)
	var relative := previous - pointer
	var brake := BRAKE_FORCE / mass
	var closing := Vector2.ZERO
	if gap.length() > ARRIVED or relative.length() > STOP_SPEED:
		# v²/(2a) + v·dt/0.8 = gap，留出一个物理步的制动距离。
		var reserve := brake * dt / 0.8
		var twice := 2.0 * brake * gap.length()
		var speed := twice / (sqrt(twice + reserve * reserve) + reserve)
		if gap.length() > 0.0:
			closing = gap.normalized() * speed
		if closing.dot(relative) < 0.0:
			closing = Vector2.ZERO
	var desired := (pointer + closing).limit_length(budget)
	var acceleration := brake if (desired - previous).dot(relative) < 0.0 else PUSH_FORCE / mass
	var next := previous.move_toward(desired, acceleration * dt).limit_length(budget)
	return Vector3(next.x, vertical, next.y)


func _ready() -> void:
	var width := HALF.x * 2.0
	var depth := HALF.z * 2.0
	var flat_depth := HALF.z - START_LINE_Z
	var deck_thickness := 0.09
	var guard_thick := 0.12
	var guard_top := TOP + 0.24
	var guard_bottom := RAMP_END_Y - deck_thickness
	var guard_height := guard_top - guard_bottom
	var guard_center_y := (guard_top + guard_bottom) * 0.5
	_surface(
		"table",
		Vector3(width, deck_thickness, flat_depth),
		Vector3(0, TOP - deck_thickness * 0.5, (START_LINE_Z + HALF.z) * 0.5),
	)
	var ramp_basis := Basis(Vector3.RIGHT, -RAMP_ANGLE)
	var ramp_top_center := Vector3(0.0, TOP - RAMP_DROP * 0.5, START_LINE_Z - RAMP_LENGTH * 0.5)
	_surface(
		"table",
		Vector3(width, deck_thickness, RAMP_LENGTH / cos(RAMP_ANGLE)),
		ramp_top_center - ramp_basis.y * (deck_thickness * 0.5),
		ramp_basis,
		RAMP_FRICTION,
		0.0,
	)
	# 左右与后侧围栏加厚加高并延伸至斜面底端以下，防止快甩或试滑飞出；前侧保持实体低沿便于拖入选区。
	for side: float in [-1.0, 1.0]:
		_surface(
			"rail",
			Vector3(guard_thick, guard_height, depth + 2.0 * guard_thick),
			Vector3(side * (HALF.x + guard_thick * 0.5), guard_center_y, 0),
		)
	_surface(
		"rail",
		Vector3(width, guard_height, guard_thick),
		Vector3(0, guard_center_y, -(HALF.z + guard_thick * 0.5)),
	)
	_surface(
		"rail",
		Vector3(width, RAIL_HEIGHT, RAIL),
		Vector3(0, TOP + RAIL_HEIGHT * 0.5, HALF.z + RAIL * 0.5),
	)


func _process(dt: float) -> void:
	for id: String in _visual_age.keys():
		if not _props.has(id):
			_visual_age.erase(id)
			_visual_from.erase(id)
			continue
		var age: float = _visual_age[id] + dt
		var prop := _props[id]
		var model := _prop_model(prop)
		if model == null or age >= POSE_ANIM_SECONDS:
			if model != null:
				model.basis = Basis.IDENTITY
			_visual_age.erase(id)
			_visual_from.erase(id)
		else:
			_visual_age[id] = age
			var t := smoothstep(0.0, POSE_ANIM_SECONDS, age)
			var offset_q: Quaternion = _visual_from[id].slerp(Quaternion.IDENTITY, t)
			model.basis = Basis(offset_q)


func _physics_process(dt: float) -> void:
	_clock += dt
	for prop: Prop in _props.values():
		var id := prop.item.id
		if pending == id:
			continue
		if prop.position.y < surface_y(prop.position.z) - 0.20:
			if selected == id:
				cancel()
			_reset(prop, "fall_reset")
			continue
		prop.emit_contacts(tabletop_contact)
		if _pose_hold and selected == id:
			_enforce_pose(prop, _pose_target)
		var lifted := selected == id and (_spinning or _lift_once or _pose_hold)
		if prop.homing or held == id or lifted:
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
	_set_drag_zone("")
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
		prop.model = model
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


func ramp_occupied() -> bool:
	if _drag_zone == "ramp":
		return true
	for prop: Prop in _props.values():
		if is_on_ramp(prop.position.z):
			return true
	return false


func pending_bounds() -> AABB:
	var prop := _props[pending]
	return prop.global_transform * prop.visual


func used_display(item_id: String) -> Node3D:
	return _used.get(item_id)


func clear() -> void:
	cancel()
	pending = ""
	_remembered_poses.clear()
	_visual_from.clear()
	_visual_age.clear()
	for node: Node3D in _props.values() + _used.values():
		remove_child(node)
		node.queue_free()
	_props.clear()
	_used.clear()


func selected_orientation() -> Quaternion:
	if selected.is_empty() or not _props.has(selected):
		return Quaternion.IDENTITY
	if _pose_hold:
		return _pose_target
	return _props[selected].global_basis.get_rotation_quaternion().normalized()


func apply_preset(target_world_quat: Quaternion, reduced_motion := false) -> bool:
	if (
		selected.is_empty() or not _props.has(selected) or not target_world_quat.is_finite()
		or target_world_quat.length_squared() <= 1e-12
	):
		return false
	var prop := _props[selected]
	var target_q := target_world_quat.normalized()
	var old_q := prop.global_basis.get_rotation_quaternion().normalized()
	var model := _prop_model(prop)
	if model != null:
		old_q = (old_q * model.basis.get_rotation_quaternion()).normalized()
	_remembered_poses[selected] = target_q
	_pose_hold = true
	_pose_target = target_q
	prop.homing = false
	prop.arm_contacts()
	_enforce_pose(prop, target_q)
	var half := prop.half()
	if held.is_empty():
		_target = _constrain(prop.position, half, 0.0)
	var min_y := surface_y(prop.position.z) + half.y
	if prop.position.y < min_y:
		prop.position.y = min_y
		prop.force_update_transform()
	if model != null and not reduced_motion and not old_q.is_equal_approx(target_q):
		var delta_local := (target_q.inverse() * old_q).normalized()
		model.basis = Basis(delta_local)
		_visual_from[selected] = delta_local
		_visual_age[selected] = 0.0
	else:
		_snap_visual(selected)
	return true


func set_attempt(attempt: int) -> void:
	if attempt == _attempt:
		return
	cancel()
	cancel_confirmation()
	_attempt = attempt


func cancel() -> void:
	_pointer.cancel()
	_drag_id = DuelPointerDedup.NONE
	_clear_trail()
	end_rotation(true)
	_pose_hold = false
	_pose_target = Quaternion.IDENTITY
	if not held.is_empty():
		_release(false, true)
	selected = ""


func cancel_confirmation() -> bool:
	if pending.is_empty():
		return false
	var prop := _props[pending]
	pending = ""
	_reset(prop, "cancel_reset")
	_set_ratio(0.0)
	_set_drag_zone("")
	return true


func hovered_item(camera: Camera3D, pixel: Vector2) -> String:
	if not pending.is_empty() or not held.is_empty():
		return ""
	var prop := _pick(camera, pixel)
	return prop.item.id if prop != null else ""


# 和相机共用 Viewport 像素坐标。只有原生抬手可提交确认。
func handle_input(event: InputEvent, camera: Camera3D) -> bool:
	var id := DuelPointerDedup.pointer_id(event)
	if not pending.is_empty() or (_drag_id != DuelPointerDedup.NONE and _drag_id != id):
		return false
	match _pointer.feed(event):
		DuelPointerDedup.Action.DOWN:
			var prop := _pick(camera, event.position)
			var point: Variant = _surface_point(camera, event.position)
			if prop == null or point == null:
				cancel()
				return false
			end_rotation(true)
			var prev_selected := selected
			_drag_id = id
			held = prop.item.id
			selected = held
			_tap_down = event.position
			_tap_moved = false
			if prev_selected != held:
				_pose_hold = false
				_pose_target = Quaternion.IDENTITY
			prop.homing = false
			prop.arm_contacts()
			prop.sleeping = false
			if _remembered_poses.has(held):
				_pose_hold = true
				_pose_target = _remembered_poses[held]
				_enforce_pose(prop, _pose_target)
				_snap_visual(held)
				var half := prop.half()
				var min_y := surface_y(prop.position.z) + half.y
				if prop.position.y < min_y:
					prop.position.y = min_y
					prop.force_update_transform()
			_target = prop.position
			_offset = prop.position - (point as Vector3)
			_clear_trail()
			_record_target(_target)
			pickup.emit(held)
			_set_ratio(0.0)
			_update_drag_zone(0.0)
		DuelPointerDedup.Action.MOVE:
			if event.position.distance_to(_tap_down) > TAP_SLOP_PX:
				_tap_moved = true
			var move_ratio: float = event.position.y / camera \
					.get_viewport() \
					.get_visible_rect() \
					.size \
					.y
			_set_ratio(move_ratio)
			var point: Variant = _surface_point(camera, event.position)
			if point != null:
				_target = (point as Vector3) + _offset
				_record_target(_target)
			_update_drag_zone(move_ratio)
		DuelPointerDedup.Action.UP:
			if event.position.distance_to(_tap_down) > TAP_SLOP_PX:
				_tap_moved = true
			var ratio: float = event.position.y / camera.get_viewport().get_visible_rect().size.y
			var point: Variant = _surface_point(camera, event.position)
			if point != null:
				var end_target: Vector3 = (point as Vector3) + _offset
				if _clock > _last_move and end_target.distance_squared_to(_target) > 1e-6:
					_target = end_target
					_record_target(_target)
			_release(_tap_moved and ratio >= DuelDropZone.CONFIRM)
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


# 优先命中物品本身，空隙才用扩大后的拾取范围，避免前排热区挡住后排。
func _pick(camera: Camera3D, pixel: Vector2) -> Prop:
	var ray := camera.project_ray_origin(pixel)
	var end := ray + camera.project_ray_normal(pixel) * camera.far
	var query := PhysicsRayQueryParameters3D.create(ray, end, PROP_LAYER)
	var hit_body := get_world_3d().direct_space_state.intersect_ray(query).get("collider") as Prop
	if hit_body != null and hit_body.get_parent() == self:
		return hit_body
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


func _surface_point(camera: Camera3D, pixel: Vector2) -> Variant:
	var ray_origin := to_local(camera.project_ray_origin(pixel))
	var ray_dir := global_transform.basis.inverse() * camera.project_ray_normal(pixel)
	var flat_hit: Variant = Plane(Vector3.UP, TOP).intersects_ray(ray_origin, ray_dir)
	if flat_hit != null and (flat_hit as Vector3).z >= START_LINE_Z:
		return flat_hit
	var ramp_plane := Plane(surface_normal(START_LINE_Z - 0.1), Vector3(0.0, TOP, START_LINE_Z))
	var ramp_hit: Variant = ramp_plane.intersects_ray(ray_origin, ray_dir)
	if ramp_hit != null and (ramp_hit as Vector3).z < START_LINE_Z:
		return ramp_hit
	return flat_hit


func _surface(
	kind: String,
	dimensions: Vector3,
	point: Vector3,
	orientation := Basis.IDENTITY,
	friction := 0.5,
	bounce := 0.12,
) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = TABLE_LAYER
	body.collision_mask = PROP_LAYER
	body.set_meta("tabletop_surface", kind)
	body.position = point
	body.basis = orientation
	var material := PhysicsMaterial.new()
	material.friction = friction
	material.bounce = bounce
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


func _set_drag_zone(zone: String) -> void:
	if _drag_zone == zone:
		return
	_drag_zone = zone
	drag_zone_changed.emit(zone)


func _update_drag_zone(ratio: float) -> void:
	if held.is_empty():
		_set_drag_zone("")
		return
	if ratio >= DuelDropZone.START:
		_set_drag_zone("confirm")
	elif is_on_ramp(_target.z):
		_set_drag_zone("ramp")
	else:
		_set_drag_zone("table")


func _release(confirm: bool, canceled := false) -> void:
	var prop := _props[held]
	var id := held
	held = ""
	_drag_id = DuelPointerDedup.NONE
	_set_drag_zone("")
	if not prop.is_inside_tree() or prop.position.y < surface_y(prop.position.z) - 0.20:
		_clear_trail()
		_set_ratio(0.0)
		dropped.emit(id)
		return
	var orientation := _pose_target if _pose_hold else prop.global_basis.get_rotation_quaternion()
	var length := orientation.length_squared()
	if confirm and is_finite(length) and length > 1e-12:
		_clear_trail()
		end_rotation(false)
		_snap_visual(id)
		_pose_hold = false
		_pose_target = Quaternion.IDENTITY
		selected = ""
		pending = id
		prop.global_basis = Basis(orientation.normalized())
		prop.force_update_transform()
		prop.freeze = true
		prop.linear_velocity = Vector3.ZERO
		prop.angular_velocity = Vector3.ZERO
		_set_ratio(-1.0)
		drag_confirm.emit(id, orientation.normalized())
		return
	var fling := _pointer_velocity(FLICK_WINDOW)
	_clear_trail()
	_set_ratio(0.0)
	prop.sleeping = false
	var target := _constrain(prop.position, prop.half(), 0.0)
	var is_light_tap := (
		not canceled and not _tap_moved and fling.length() <= STOP_SPEED
		and target.distance_to(prop.position) <= ARRIVED
	)
	if is_light_tap:
		if not _pose_hold:
			_pose_target = (
				_remembered_poses[id]
				if _remembered_poses.has(id)
				else prop.global_basis.get_rotation_quaternion().normalized()
			)
		_pose_hold = true
		_enforce_pose(prop, _pose_target)
		_target = target
	else:
		_pose_hold = false
	# 拖动已在到达容差内时，不因边缘的毫米级偏差重新接管刚体。
	if not is_light_tap and target.distance_to(prop.position) > ARRIVED:
		prop.home = target
		prop.homing = true
		_mark(prop, "oob_return")
	elif not is_light_tap and fling.length() > STOP_SPEED:
		var body_xz := Vector2(prop.linear_velocity.x, prop.linear_velocity.z)
		var launch := fling if fling.length() >= body_xz.length() else body_xz.lerp(fling, 0.5)
		launch = launch.limit_length(MAX_SPEED)
		prop.linear_velocity = Vector3(launch.x, minf(prop.linear_velocity.y, 0.0), launch.y)
	dropped.emit(id)


func _clear_trail() -> void:
	_trail.clear()
	_last_move = -1.0


func _record_target(point: Vector3) -> void:
	var sample := Vector3(point.x, point.z, _clock)
	if not _trail.is_empty() and absf(_clock - _trail[-1].z) < 1e-6:
		_trail[-1] = sample
	else:
		_trail.append(sample)
	_last_move = _clock
	var cutoff := _clock - FLICK_WINDOW * 1.5
	while _trail.size() > 2 and _trail[1].z < cutoff:
		_trail.remove_at(0)


func _pointer_velocity(window: float, stale := FLICK_STALE) -> Vector2:
	if _trail.size() < 2 or _last_move < 0.0 or _clock - _last_move > stale:
		return Vector2.ZERO
	var cutoff := _clock - window
	var start := 0
	while start < _trail.size() - 2 and _trail[start].z < cutoff:
		start += 1
	var weighted := Vector2.ZERO
	var weight_sum := 0.0
	var total_dt := 0.0
	var latest_t := _trail[-1].z
	for i: int in range(start + 1, _trail.size()):
		var seg_dt := _trail[i].z - _trail[i - 1].z
		if seg_dt <= 1e-5:
			continue
		var seg_delta := Vector2(_trail[i].x - _trail[i - 1].x, _trail[i].y - _trail[i - 1].y)
		var age := latest_t - _trail[i].z
		var weight := seg_dt * exp(-age * 16.0)
		weighted += (seg_delta / seg_dt) * weight
		weight_sum += weight
		total_dt += seg_dt
	if total_dt < MIN_FLICK_TIME or weight_sum <= 1e-6:
		return Vector2.ZERO
	return (weighted / weight_sum).limit_length(MAX_SPEED)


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
	var glow := DuelDropZone.glow(_ratio)
	var target := _constrain(_target, half, OVERHANG * glow)
	# 拖上试滑坡时给物品上坡侧留足空间，避免底板还搭在平桌上。
	if held == prop.item.id and is_on_ramp(target.z):
		target.z = minf(target.z, START_LINE_Z - half.z)
	var rotating := (_spinning or _lift_once or _pose_hold) and selected == prop.item.id
	var lift := LIFT if rotating else lerpf(DRAG_LIFT, LIFT, glow)
	var pointer_velocity := Vector3.ZERO
	if prop.homing:
		prop.home = _constrain(prop.home, half, 0.0)
		target = prop.home
		lift = LIFT
		var outside := absf(point.x) + half.x > HALF.x or absf(point.z) + half.z > HALF.z
		if not outside and not (_spinning and selected == prop.item.id):
			lift = 0.0
			var distance := Vector2(point.x - target.x, point.z - target.z).length()
			if distance <= ARRIVED and prop.linear_velocity.length() <= STOP_SPEED:
				prop.homing = false
				prop.linear_velocity = Vector3.ZERO
				return
	elif held == prop.item.id and not rotating:
		var track := _pointer_velocity(TRACK_WINDOW, TRACK_STALE)
		pointer_velocity = Vector3(track.x, 0.0, track.y)
	target.y = surface_y(maxf(point.z, target.z) + half.z) + half.y + lift
	prop.linear_velocity = drag_velocity(
		point,
		target,
		prop.linear_velocity,
		prop.mass,
		dt,
		pointer_velocity,
	)


func _enforce_pose(prop: Prop, q: Quaternion) -> void:
	prop.global_basis = Basis(q)
	prop.force_update_transform()
	prop.angular_velocity = Vector3.ZERO
	prop.sleeping = false


func _prop_model(prop: Prop) -> Node3D:
	return prop.model if prop != null else null


func _snap_visual(id: String) -> void:
	_visual_age.erase(id)
	_visual_from.erase(id)
	if _props.has(id):
		var model := _prop_model(_props[id])
		if model != null:
			model.basis = Basis.IDENTITY


class Prop extends DuelBody:
	const RAIL_GRACE := 12
	const TABLE_GRACE := 75

	var slot: Vector3
	var model: Node3D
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
