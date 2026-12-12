class_name DuelTrackball
extends Control

signal spin_started(zone: String)
signal rotated(delta_world_quat: Quaternion, angular_velocity: Vector3, zone: String)
signal gesture_ended(canceled: bool)

const RADIUS := 48.0
const INNER := RADIUS * 0.62
const SENSITIVITY := 0.022
const NUDGE := 18.0 * SENSITIVITY

var camera_basis := Basis.IDENTITY
var pointer_id := DuelPointerDedup.NONE
var _pointer := DuelPointerDedup.new()
var _attempt := -1
var _zone := ""
var _last := Vector2.ZERO
var _offset := Vector2.ZERO
var _travel := 0.0
var _active := false
var _time := 0


static func rotation_vector(delta: Quaternion) -> Vector3:
	if delta.w < 0.0:
		delta = -delta
	var axis := Vector3(delta.x, delta.y, delta.z)
	return axis.normalized() * 2.0 * atan2(axis.length(), delta.w)


func _init() -> void:
	custom_minimum_size = Vector2.ONE * RADIUS * 2.0
	size = custom_minimum_size
	focus_mode = FOCUS_ALL
	focus_exited.connect(cancel)


func _gui_input(event: InputEvent) -> void:
	if handle_input(event):
		accept_event()


func _draw() -> void:
	var center := size * 0.5
	var yellow := Color("facc15")
	var blue := Color("74deff")
	draw_circle(center, RADIUS, Color("131d3be8"), true, -1, true)
	draw_circle(center, RADIUS - 2.0, yellow if has_focus() else blue, false, 2.0, true)
	for i: int in 24:
		var arm := Vector2.from_angle(TAU * i / 24.0)
		var length := 7.0 if i % 3 == 0 else 3.0
		draw_line(center + arm * 42.0, center + arm * (42.0 - length), yellow, 2.0, true)
	draw_circle(center, INNER, Color("2258b4"), true, -1, true)
	draw_circle(center + _offset, INNER - 9.0, blue, true, -1, true)
	draw_circle(center + _offset - Vector2(6, 7), 6, Color.WHITE, true, -1, true)


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_EXIT_TREE,
	]:
		cancel()
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		cancel()


func _has_point(point: Vector2) -> bool:
	return point.distance_to(size * 0.5) <= RADIUS


func handle_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		return _nudge(event)
	var id := DuelPointerDedup.pointer_id(event)
	if id == DuelPointerDedup.NONE or (pointer_id != DuelPointerDedup.NONE and id != pointer_id):
		return false
	var action := _pointer.feed(event)
	if action == DuelPointerDedup.Action.IGNORE:
		return false
	var point: Vector2 = event.position - size * 0.5
	var now := Time.get_ticks_usec()
	match action:
		DuelPointerDedup.Action.DOWN:
			if not _has_point(event.position):
				_pointer.cancel()
				return false
			pointer_id = id
			_zone = "inner" if point.length() < INNER else "outer"
			_travel = 0.0
			if is_inside_tree():
				grab_focus()
		DuelPointerDedup.Action.MOVE:
			_sample(point, (now - _time) * 0.000001)
		DuelPointerDedup.Action.UP, DuelPointerDedup.Action.CANCEL:
			_end(action == DuelPointerDedup.Action.CANCEL)
	_last = point
	_time = now
	queue_redraw()
	return true


func set_attempt(attempt: int) -> void:
	if attempt != _attempt:
		cancel()
		_attempt = attempt


func cancel() -> void:
	_end(true)


func _sample(point: Vector2, elapsed: float) -> void:
	var delta := _pointer.delta
	if delta.is_zero_approx():
		return
	var turn: Quaternion
	if _zone == "outer":
		var closest := Geometry2D.get_closest_point_to_segment(Vector2.ZERO, _last, point)
		if closest.length() < 10.0:
			return
		var angle := _last.angle_to(point)
		_travel += absf(angle)
		if _travel < 0.06 or is_zero_approx(angle):
			return
		turn = Quaternion(Vector3.UP, -angle * 1.15)
	else:
		_travel += delta.length()
		if _travel < 6.0:
			return
		_offset = (_offset + delta).limit_length(10.0)
		turn = Quaternion(camera_basis.x.normalized(), delta.y * SENSITIVITY) * Quaternion(
			camera_basis.y.normalized(),
			delta.x * SENSITIVITY,
		)
	if not _active:
		_active = true
		spin_started.emit(_zone)
	rotated.emit(turn.normalized(), rotation_vector(turn) / maxf(elapsed, 0.000001), _zone)


func _nudge(event: InputEventKey) -> bool:
	if not has_focus() or not event.pressed or pointer_id != DuelPointerDedup.NONE:
		return false
	var axis: Vector3
	var zone := "inner"
	match event.keycode:
		KEY_RIGHT, KEY_LEFT:
			axis = camera_basis.y if event.keycode == KEY_RIGHT else -camera_basis.y
		KEY_DOWN, KEY_UP:
			axis = camera_basis.x if event.keycode == KEY_DOWN else -camera_basis.x
		KEY_Q, KEY_E:
			axis = Vector3.UP if event.keycode == KEY_Q else Vector3.DOWN
			zone = "outer"
		_:
			return false
	axis = axis.normalized()
	spin_started.emit(zone)
	rotated.emit(Quaternion(axis, NUDGE), axis * NUDGE / DuelRace.STEP, zone)
	gesture_ended.emit(false)
	return true


func _end(canceled: bool) -> void:
	_pointer.cancel()
	if pointer_id == DuelPointerDedup.NONE:
		return
	pointer_id = DuelPointerDedup.NONE
	_active = false
	_offset = Vector2.ZERO
	queue_redraw()
	gesture_ended.emit(canceled)
