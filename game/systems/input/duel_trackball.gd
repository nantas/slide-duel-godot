class_name DuelTrackball
extends Control

signal spin_started(zone: String)
signal rotated(delta_world_quat: Quaternion, angular_velocity: Vector3, zone: String)
signal gesture_ended(canceled: bool)

const UI := preload("res://systems/presentation/duel_visuals.gd")
const RADIUS := 48.0
const INNER := RADIUS * 0.62
const SENSITIVITY := 0.022
const NUDGE := 18.0 * SENSITIVITY

var camera_basis := Basis.IDENTITY
var pointer_id := DuelPointerDedup.NONE
var available: bool:
	get:
		return _available
var _pointer := DuelPointerDedup.new()
var _attempt := -1
var _zone := ""
var _last := Vector2.ZERO
var _offset := Vector2.ZERO
var _travel := 0.0
var _active := false
var _time := 0
var _available := true
var _origin := Vector2.ZERO
var _angle := 0.0
var _label := Label.new()
var _shake: Tween
var _shake_x := 0.0:
	set(value):
		_shake_x = value
		queue_redraw()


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
	_label.name = "Status"
	_label.mouse_filter = MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", UI.ui_font(700))
	_label.add_theme_font_size_override("font_size", 12)
	var pill := StyleBoxFlat.new()
	pill.bg_color = UI.INDIGO
	pill.border_color = UI.INK
	pill.set_border_width_all(1)
	pill.set_corner_radius_all(10)
	_label.add_theme_stylebox_override("normal", pill)
	add_child(_label)
	set_available(true)


func _gui_input(event: InputEvent) -> void:
	if handle_input(event):
		accept_event()


func _draw() -> void:
	# 76 px 盘面居中绘制在 96 px 触控区内，标签另占下方 20 px。
	var center := size * 0.5 + Vector2(_shake_x, 2.0 if _active else 0.0)
	var face := UI.NAVY if _available else UI.INDIGO
	var lip := UI.BLUE_LIP if _active else UI.INK
	draw_circle(center + Vector2.DOWN * (3 if _active else 5), 38, lip, true, -1, true)
	draw_circle(center, 38, UI.INK, true, -1, true)
	draw_circle(center, 36, UI.BLUE if _active else face, true, -1, true)
	draw_arc(center, 35, PI, TAU, 48, Color(Color.WHITE, 0.16), 2, true)
	_draw_ring(center)
	_draw_puck(center)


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


## 可见性由 HUD 槽控制。待选时保留提示和点按反馈，不捕获旋转手势。
func set_available(enabled: bool) -> void:
	if _available == enabled and not _label.text.is_empty():
		return
	cancel()
	_available = enabled
	focus_mode = FOCUS_ALL if enabled else FOCUS_NONE
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if enabled else CURSOR_ARROW
	_label.text = "按住旋转" if enabled else "先点选物品"
	_label.add_theme_color_override("font_color", Color.WHITE if enabled else UI.MUTED)
	_label.size = Vector2(70 if enabled else 82, 20)
	_label.position = Vector2(RADIUS - _label.size.x * 0.5, RADIUS * 2.0)
	queue_redraw()


func handle_input(event: InputEvent) -> bool:
	if not _available:
		if (
			(event is InputEventMouseButton or event is InputEventScreenTouch)
			and event.pressed and not event.canceled
			and DuelPointerDedup.pointer_id(event) != DuelPointerDedup.NONE and _has_point(
				event.position
			)
		):
			_shake_waiting()
			return true
		return false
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
			_origin = point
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
	if _shake != null:
		_shake.kill()
		_shake = null
		_shake_x = 0.0
	_end(true)


func _draw_ring(center: Vector2) -> void:
	var turning := _active and _zone == "outer"
	var rim := Color(Color.WHITE, 0.30 if _available else 0.15)
	var tick := Color(UI.SKY, 0.9) if _available else Color(Color.WHITE, 0.25)
	var minor := Color(Color.WHITE, 0.45 if _available else 0.15)
	draw_circle(center, 32, Color(UI.INK, 0.35), true, -1, true)
	draw_circle(center, 32, UI.SKY if turning else rim, false, 1, true)
	for i: int in 12:
		var axis := Vector2.from_angle(_angle + TAU * i / 12.0)
		draw_line(center + axis * 29, center + axis * 23, tick if i % 3 == 0 else minor, 2, true)
	for side: float in [-1.0, 1.0]:
		var dir := Vector2(side, -1).normalized().rotated(_angle)
		var tangent := dir.orthogonal() * side
		var tip := center + dir * 25
		draw_polyline(
			PackedVector2Array([tip - tangent * 4 - dir * 3, tip, tip - tangent * 4 + dir * 3]),
			tick,
			1.5,
			true,
		)


func _draw_puck(center: Vector2) -> void:
	var rolling := _active and _zone == "inner"
	var arrow := Color(Color.WHITE, 0.75 if _available else 0.3)
	var dot := Color(Color.WHITE, 1.0 if _available else 0.35)
	draw_circle(center, 23, UI.SKY if rolling else UI.INK, true, -1, true)
	draw_circle(center, 21, UI.LINE if rolling else UI.INDIGO, true, -1, true)
	for axis: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		var base := center + axis * 13
		var span := axis.orthogonal() * 4
		draw_polyline(
			PackedVector2Array([base - span, base + axis * 4, base + span]),
			arrow,
			1.8,
			true,
		)
	var puck := center + _offset
	draw_circle(puck, 12, UI.INK, true, -1, true)
	draw_circle(puck, 10, Color("22527a") if _available else Color("2b344d"), true, -1, true)
	for axis: Vector2 in [Vector2.ZERO, Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		draw_circle(puck + axis * 4, 2, dot, true, -1, true)


func _shake_waiting() -> void:
	if not is_inside_tree():
		return
	cancel()
	_shake = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	for x: float in [-4.0, 4.0, -2.0, 0.0]:
		_shake.tween_property(self, "_shake_x", x, 0.065)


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
		_angle += angle
		turn = Quaternion(Vector3.UP, -angle * 1.15)
	else:
		_travel += delta.length()
		if _travel < 6.0:
			return
		_offset = (point - _origin).limit_length(10.0)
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
	_angle = 0.0
	queue_redraw()
	gesture_ended.emit(canceled)
