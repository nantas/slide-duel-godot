class_name DuelPointerDedup
extends RefCounted

enum Action {
	IGNORE,
	DOWN,
	MOVE,
	UP,
	CANCEL,
}

const NONE := -2
const MOUSE := -1

var delta := Vector2.ZERO
var _active: Dictionary[int, Vector2] = { }
var _attempt := -1


# 只过滤游戏手势。不要在 Viewport 上吞掉模拟点击，按钮仍需收到它。
static func pointer_id(event: InputEvent) -> int:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return NONE
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		return event.index
	if event is InputEventMouseMotion:
		return MOUSE
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		return MOUSE
	return NONE


static func plane_point(camera: Camera3D, pixel: Vector2, height: float) -> Variant:
	return Plane(Vector3.UP, height).intersects_ray(
		camera.project_ray_origin(pixel),
		camera.project_ray_normal(pixel),
	)


func feed(event: InputEvent) -> Action:
	delta = Vector2.ZERO
	var id := pointer_id(event)
	if id == NONE:
		return Action.IGNORE
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event.canceled:
			if not _active.has(id):
				return Action.IGNORE
			cancel()
			return Action.CANCEL
		if event.pressed:
			if _active.has(id):
				return Action.IGNORE
			_active[id] = event.position
			return Action.DOWN
		return Action.UP if _active.erase(id) else Action.IGNORE
	if not _active.has(id):
		return Action.IGNORE
	if event is InputEventMouseMotion and not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		cancel()
		return Action.CANCEL
	delta = event.position - _active[id]
	_active[id] = event.position
	return Action.MOVE


func set_attempt(attempt: int) -> void:
	if attempt != _attempt:
		cancel()
		_attempt = attempt


func cancel() -> void:
	_active.clear()
	delta = Vector2.ZERO
