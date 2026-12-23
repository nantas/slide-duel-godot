class_name DuelPrepController
extends Node

signal pose_changed(pose: DuelItems.Fixture)
signal countdown_tick(seconds_ceil: int)
signal release_locked(player_pose: DuelItems.Fixture)

const FLICK_STEPS := 9
const MAX_SPIN := 7.0
const FLICK_WINDOW := 0.10
const FLICK_STALE := 0.07
const FLICK_MIN_TIME := 0.008
const FLICK_MIN_SPEED := 1.2
const FLICK_MIN_TRAVEL := 0.06
const FLICK_SPIN_GAIN := 3.2
# 拾取范围从投放盒外扩。BOX_MIN 还含物品落位时离底的 2 mm 间隙。
const HIT_PADDING := Vector3(0.12, 0.08, 0.10)
const HIT_MIN := DuelTrack.BOX_MIN - Vector3.UP * 0.002 - HIT_PADDING
const HIT_BOX := AABB(
	HIT_MIN + Vector3.RIGHT * DuelTrack.CENTERS[0],
	DuelTrack.BOX_MAX + HIT_PADDING - HIT_MIN,
)

var remaining_steps := 0
var origin := Vector3.ZERO
var orientation := Quaternion.IDENTITY
var _attempt := -1
var _item: DuelItems.Item
var _visual: AABB
var _pointer := DuelPointerDedup.new()
var _drag_id := DuelPointerDedup.NONE
var _surface := Vector3.ZERO
var _pending := Quaternion.IDENTITY
var _sample_time := 0.0
var _spin := Vector3.ZERO
var _spin_steps := 0
var _clock := 0.0
var _last_move := -1.0
var _trail: Array[Vector3] = []
var _drag_travel := 0.0
var _range: AABB
var _first: Vector3
var _span: Vector3


# 各形状以物品原点为基准，保留偏心把手在三个轴上的投影。
static func half_extents(item: DuelItems.Item, rotation: Basis, visual := AABB()) -> Vector3:
	if not visual.has_volume():
		visual = AABB(item.collision_bounds().get_center() - item.dimensions * 0.5, item.dimensions)
	var half := visual.size * 0.5
	var mesh := (Transform3D(rotation, Vector3.ZERO) * visual).size * 0.5
	if item.colliders.size() == 1 and item.colliders[0].shape == "ball":
		mesh = mesh.min(Vector3.ONE * half[half.max_axis_index()] * 1.02)
	elif item.id in ["plunger", "microphone"]:
		half.x = maxf(half.x, half.z)
		mesh = _cylinder(rotation.y, half)
	var result := mesh + (rotation * visual.get_center()).abs()
	for part: DuelItems.Collider in item.colliders:
		var axes := rotation * part.local_transform().basis
		var extent := part.half_extents
		match part.shape:
			"cuboid":
				extent = axes.x.abs() * extent.x + axes.y.abs() * extent.y + axes.z.abs() * extent.z
			"cylinder":
				extent = _cylinder(axes.y, extent)
			"ball":
				extent = Vector3.ONE * extent.x
		result = result.max((rotation * part.offset).abs() + extent)
	return result


static func _cylinder(axis: Vector3, half: Vector3) -> Vector3:
	var extent := axis.abs() * half.y
	for i: int in 3:
		extent[i] += half.x * sqrt(maxf(0.0, 1.0 - axis[i] * axis[i]))
	return extent


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_EXIT_TREE,
	]:
		cancel()


func set_attempt(attempt: int) -> void:
	if attempt == _attempt:
		return
	cancel()
	_clear_spin()
	_attempt = attempt
	remaining_steps = 0
	_item = null


func begin(
	attempt: int,
	round_number: int,
	item_id: String,
	confirmed: Quaternion,
	visual := AABB(),
) -> bool:
	var item := DuelItems.get_item(item_id)
	if (
		not DuelItems.can_simulate(item_id) or item == null
		or not confirmed.is_normalized() or not confirmed.is_finite()
	):
		return false
	set_attempt(attempt)
	if _item != null:
		return false
	_item = item
	_visual = visual
	orientation = confirmed
	_clock = 0.0
	_clear_trail()
	remaining_steps = (8 if round_number == 1 else 5) * DuelRace.HZ
	_update_range()
	place(_first + _span * Vector3(0.5, 0, 0.5))
	return true


func apply_preset(target_world_quat: Quaternion) -> bool:
	if (
		remaining_steps == 0 or _item == null or not target_world_quat.is_finite()
		or target_world_quat.length_squared() <= 1e-12
	):
		return false
	orientation = target_world_quat.normalized()
	_clear_spin()
	_update_range()
	place(origin)
	return true


func apply_flick(angular_velocity: Vector3) -> bool:
	if (
		remaining_steps == 0 or not angular_velocity.is_finite()
		or angular_velocity.is_zero_approx()
	):
		return false
	_spin = angular_velocity.limit_length(MAX_SPIN)
	if _spin.length() > MAX_SPIN:
		_spin = _spin.limit_length(MAX_SPIN - 0.000001)
	_spin_steps = remaining_steps
	return true


func pose() -> DuelItems.Fixture:
	var result := DuelItems.Fixture.new("player")
	result.quaternion = orientation
	var ratio := Vector3.ONE * 0.5
	for i: int in 3:
		if not is_zero_approx(_span[i]):
			ratio[i] = clampf((origin[i] - _first[i]) / _span[i], 0.0, 1.0)
	result.lateral_ratio = ratio.x * 2.0 - 1.0
	result.lift_ratio = ratio.y
	result.s_ratio = ratio.z
	if remaining_steps == 0 and _spin_steps <= FLICK_STEPS:
		result.initial_angvel = _spin
	return result


func place(candidate: Vector3) -> void:
	if remaining_steps == 0 or not candidate.is_finite():
		return
	origin = candidate.clamp(_range.position, _range.end)
	pose_changed.emit(pose())


# event.position 使用相机所在 Viewport 的像素坐标。按下后只接受该指针。
func handle_input(event: InputEvent, camera: Camera3D) -> bool:
	var id := DuelPointerDedup.pointer_id(event)
	if remaining_steps == 0 or (_drag_id != DuelPointerDedup.NONE and _drag_id != id):
		return false
	match _pointer.feed(event):
		DuelPointerDedup.Action.DOWN:
			var ray := camera.project_ray_origin(event.position)
			var direction := camera.project_ray_normal(event.position)
			var hit: Variant = Plane(Vector3.UP, origin.y).intersects_ray(ray, direction)
			if hit == null or HIT_BOX.intersects_ray(ray, direction) == null:
				_pointer.cancel()
				return false
			_surface = hit
			_drag_id = id
			_clear_trail()
			_record_trail(origin)
		DuelPointerDedup.Action.MOVE:
			var next: Variant = DuelPointerDedup.plane_point(camera, event.position, _surface.y)
			if next != null:
				var delta_pos: Vector3 = next - _surface
				_drag_travel += Vector2(delta_pos.x, delta_pos.z).length()
				place(origin + delta_pos)
				_surface = next
				_record_trail(origin)
				if remaining_steps <= FLICK_STEPS:
					_try_flick_from_trail()
		DuelPointerDedup.Action.UP:
			if remaining_steps <= FLICK_STEPS:
				if not _try_flick_from_trail():
					_clear_spin()
			_clear_trail()
			_drag_id = DuelPointerDedup.NONE
		DuelPointerDedup.Action.CANCEL:
			cancel()
		_:
			return false
	return true


func apply_rotation(delta_world_quat: Quaternion, angular_velocity: Vector3, _zone: String) -> void:
	if (
		remaining_steps == 0 or not angular_velocity.is_finite()
		or not delta_world_quat.is_normalized()
	):
		return
	var angle := DuelTrackball.rotation_vector(delta_world_quat).length()
	if is_zero_approx(angle):
		return
	_pending = (delta_world_quat * _pending).normalized()
	if not angular_velocity.is_zero_approx():
		_sample_time += angle / angular_velocity.length()


func end_rotation(canceled: bool) -> void:
	if canceled and remaining_steps > 0:
		_clear_spin()


func cancel() -> void:
	_pointer.cancel()
	_drag_id = DuelPointerDedup.NONE
	_clear_trail()
	if remaining_steps > 0:
		_clear_spin()


# 每个物理步由对局入口在 DuelRace 之前调用。归零这一步也计入甩转窗口。
func step() -> void:
	if remaining_steps == 0:
		return
	_clock += DuelRace.STEP
	if _pending != Quaternion.IDENTITY:
		orientation = (_pending * orientation).normalized()
		var turn := DuelTrackball.rotation_vector(_pending)
		_spin = (turn / maxf(_sample_time, DuelRace.STEP)).limit_length(MAX_SPIN)
		if _spin.length() > MAX_SPIN:
			_spin = _spin.limit_length(MAX_SPIN - 0.000001)
		_spin_steps = remaining_steps
		_update_range()
		place(origin)
	_pending = Quaternion.IDENTITY
	_sample_time = 0.0
	var paused := _last_move >= 0.0 and _clock - _last_move > FLICK_STALE
	if _drag_id != DuelPointerDedup.NONE and paused:
		_spin = Vector3.ZERO
		_spin_steps = 0
	remaining_steps -= 1
	if remaining_steps == 0:
		_pointer.cancel()
		_drag_id = DuelPointerDedup.NONE
		_clear_trail()
		release_locked.emit(pose())
	elif remaining_steps % DuelRace.HZ == 0:
		countdown_tick.emit(roundi(remaining_steps * DuelRace.STEP))


# 赛道按 Fixture 比例插值，圆柱按外接盒计算且 BOX_MAX.y 尚未扣顶隙。
# 反查两端点后取交集，保证发往 DuelRace 的姿态和手中看到的位置一致。
func _update_range() -> void:
	var half := half_extents(_item, Basis(orientation), _visual)
	var center := Vector3.RIGHT * DuelTrack.CENTERS[0]
	var low := center + DuelTrack.BOX_MIN + half
	var high := center + DuelTrack.BOX_MAX - Vector3.UP * 0.015 - half
	var end := DuelItems.Fixture.new("player")
	end.quaternion = orientation
	end.lateral_ratio = -1.0
	end.s_ratio = 0.0
	_first = DuelTrack.placement(_item, 0, end).origin
	end.lateral_ratio = 1.0
	end.s_ratio = 1.0
	end.lift_ratio = 1.0
	var last := DuelTrack.placement(_item, 0, end).origin
	_span = last - _first
	low = low.max(_first.min(last))
	high = high.min(_first.max(last))
	for axis: int in 3:
		if low[axis] > high[axis]:
			low[axis] = (low[axis] + high[axis]) * 0.5
			high[axis] = low[axis]
	_range = AABB(low, high - low)


func _clear_trail() -> void:
	_trail.clear()
	_last_move = -1.0
	_drag_travel = 0.0


func _record_trail(point: Vector3) -> void:
	var sample := Vector3(point.x, point.z, _clock)
	if not _trail.is_empty() and absf(_clock - _trail[-1].z) < 1e-6:
		_trail[-1] = sample
	else:
		_trail.append(sample)
	_last_move = _clock
	var cutoff := _clock - FLICK_WINDOW * 1.5
	while _trail.size() > 2 and _trail[1].z < cutoff:
		_trail.remove_at(0)


func _try_flick_from_trail() -> bool:
	if _drag_travel < FLICK_MIN_TRAVEL:
		return false
	var vel := _trail_velocity()
	if vel.length() < FLICK_MIN_SPEED:
		return false
	var spin := Vector3(vel.y, 0.0, -vel.x) * FLICK_SPIN_GAIN
	return apply_flick(spin)


func _trail_velocity() -> Vector2:
	if _trail.size() < 2 or _last_move < 0.0 or _clock - _last_move > FLICK_STALE:
		return Vector2.ZERO
	var cutoff := _clock - FLICK_WINDOW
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
	if total_dt < FLICK_MIN_TIME or weight_sum <= 1e-6:
		return Vector2.ZERO
	return weighted / weight_sum


func _clear_spin() -> void:
	_pending = Quaternion.IDENTITY
	_sample_time = 0.0
	_spin = Vector3.ZERO
	_spin_steps = 0
