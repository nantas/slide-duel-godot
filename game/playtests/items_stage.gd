extends Control

const PALETTE := preload("res://systems/presentation/duel_visuals.gd")
const VIEW := Vector3(0.44, -0.54, 0)
const VISIBLE_UNITS := 16

var _viewport := SubViewport.new()
var _overlay := Control.new()
var _focus: Node3D
var _spec: DuelItems.Item
var _entries: Array[Dictionary] = []
var _deck: Rect2
var _track := Rect2()
var _inspect := false


# 触摸与真实鼠标各自使用原生事件，按钮仍由 Godot 的模拟点击驱动。
static func drag_delta(event: InputEvent) -> Vector2:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return Vector2.ZERO
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		return event.relative
	if event is InputEventScreenDrag:
		return event.relative
	return Vector2.ZERO


func _ready() -> void:
	var container := SubViewportContainer.new()
	container.size = size
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	_viewport.size = Vector2i(size) * 2
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED if OS.has_feature("web") else Viewport.MSAA_4X
	container.scale = Vector2.ONE * 0.5
	container.add_child(_viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = size.y
	camera.position.z = 700.0
	camera.environment = Environment.new()
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("fff7f0")
	camera.environment.ambient_light_energy = 0.43
	_viewport.add_child(camera)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-46, -34, 0)
	key.light_energy = 0.69
	_viewport.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-32, 148, 0)
	rim.light_color = Color("bcecff")
	rim.light_energy = 0.16
	_viewport.add_child(rim)
	_overlay.size = size
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_colliders)
	add_child(_overlay)


func _gui_input(event: InputEvent) -> void:
	if not is_instance_valid(_focus):
		return
	var delta := drag_delta(event)
	if delta != Vector2.ZERO:
		_focus.rotate_y(delta.x * 0.012)
		_focus.rotate_x(delta.y * 0.012)
		queue_redraw()
		_overlay.queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	draw_rect(Rect2(Vector2.ZERO, size), PALETTE.INK)
	for index: int in 64:
		var fade := float(index) / 63
		draw_circle(
			center,
			size.y * (0.85 - 0.78 * fade),
			PALETTE.INK.lerp(Color("275ed5"), fade * fade),
		)
	for index: int in 18:
		var angle := TAU * index / 18.0
		var a := center + Vector2.from_angle(angle) * size.y
		var b := center + Vector2.from_angle(angle + 0.15) * size.y
		draw_colored_polygon(PackedVector2Array([center, a, b]), Color(0.5, 0.7, 1, 0.038))
	for index: int in 55:
		var p := Vector2(fmod(index * 77.0, size.x), fmod(index * 139.0, size.y))
		draw_circle(p, 1 + index % 2, Color(0.7, 0.92, 1, 0.18))
	if _track.has_area():
		_draw_track()
	if _deck.has_area():
		_draw_deck()
	DuelContactShadow.draw_2d(self, projected_shadows(), Color(0.02, 0.05, 0.15))
	draw_set_transform(Vector2.ZERO)


func deck(area: Rect2) -> void:
	_deck = area


func lanes(top: float) -> void:
	var available := size.y - top - 96.0
	var height := minf(available, 364.0)
	_track = Rect2(0, top + (available - height) * 0.5, size.x - 26, height)


func lane_point(player: bool, remaining: float) -> Vector2:
	var x := _track.end.x - remaining * _track.size.x / VISIBLE_UNITS
	var y := _track.position.y + _track.size.y * (0.75 if player else 0.25)
	return Vector2(x, y)


func show_item(
	id: String,
	point: Vector2,
	scale_px: float,
	angles := VIEW,
	focused := false,
) -> Node3D:
	var item := DuelItems.get_item(id)
	var model := DuelItemModel.create(item)
	var pivot := Node3D.new()
	_viewport.add_child(pivot)
	pivot.add_child(model)
	# 对照页有多行，限制前后错层的深度，避免后排越过相机。
	var depth := 70.0 * (mini(_entries.size(), 5) - 2)
	pivot.position = Vector3(point.x - size.x * 0.5, size.y * 0.5 - point.y, depth)
	pivot.basis = Basis.from_euler(angles, EULER_ORDER_XYZ).scaled(Vector3.ONE * scale_px)
	var box := DuelItemModel.bounds(model)
	model.position = -item.scoring_anchor if _track.has_area() else -box.get_center()
	_entries.append(
		{
			"pivot": pivot,
			"item": item,
			"point": point,
			"scale_px": scale_px,
			"model_offset": model.position,
		}
	)
	queue_redraw()
	if focused:
		_focus = pivot
		_spec = item
	return pivot


func pose(orientation: Quaternion) -> void:
	_focus.basis = Basis(orientation).scaled(_focus.scale)
	queue_redraw()
	_overlay.queue_redraw()


func projected_shadows() -> Array[Dictionary]:
	var shadows: Array[Dictionary] = []
	for entry: Dictionary in _entries:
		var pivot: Node3D = entry.pivot
		if not is_instance_valid(pivot):
			continue
		var item: DuelItems.Item = entry.item
		var basis := pivot.basis.orthonormalized()
		shadows.append_array(
			DuelContactShadow.project_2d(
				item.colliders,
				basis,
				entry.point,
				entry.scale_px,
				0.26,
				entry.model_offset,
			)
		)
	return shadows


func inspect(enabled: bool) -> void:
	_inspect = enabled
	_overlay.queue_redraw()


func _draw_deck() -> void:
	var left := _deck.position
	var right := _deck.end
	var surface := PackedVector2Array(
		[left + Vector2(14, 0), Vector2(right.x - 14, left.y), right, Vector2(left.x, right.y)]
	)
	var lip := Transform2D(0, Vector2(0, 10)) * surface
	draw_colored_polygon(lip, Color("183891"))
	draw_colored_polygon(surface, Color("214da7"))
	for index: int in range(1, 12):
		var fraction := index / 12.0
		draw_line(
			surface[0].lerp(surface[1], fraction),
			surface[3].lerp(surface[2], fraction),
			Color(1, 1, 1, 0.1),
		)
		draw_line(
			surface[0].lerp(surface[3], fraction),
			surface[1].lerp(surface[2], fraction),
			Color(1, 1, 1, 0.1),
		)
	surface.append(surface[0])
	draw_polyline(surface, PALETTE.YELLOW, 4.0, true)


func _draw_track() -> void:
	var half_height := _track.size.y * 0.25 - 8.0
	for player: bool in [false, true]:
		var color := PALETTE.SKY if player else PALETTE.ORANGE
		var end := lane_point(player, 0.0)
		var up := Vector2.UP * half_height
		var start := lane_point(player, VISIBLE_UNITS)
		draw_rect(Rect2(start + up, Vector2(_track.size.x, 2 * half_height)), Color("20489c"))
		for unit: int in VISIBLE_UNITS:
			var center := lane_point(player, unit)
			var alpha := 0.42 if unit % 5 == 0 else 0.17
			draw_line(center + up, center - up, Color(1, 1, 1, alpha), 1.5)
		draw_line(start + up, end + up, color, 4.0)
		draw_line(start - up, end - up, color, 4.0)
		draw_line(end + up, end - up, PALETTE.YELLOW, 9.0)
		for i: int in 2:
			var tip := end - Vector2(13 + i * 9, 0)
			var arrow := PackedVector2Array([tip + Vector2(-6, -9), tip, tip + Vector2(-6, 9)])
			draw_polyline(arrow, PALETTE.YELLOW, 3.0, true)


func _project(point: Vector3) -> Vector2:
	var model := _focus.get_child(0) as Node3D
	var world := model.global_transform * point
	return size * 0.5 + Vector2(world.x, -world.y)


func _draw_colliders() -> void:
	if not _inspect or not is_instance_valid(_focus):
		return
	for part: DuelItems.Collider in _spec.colliders:
		var half := part.half_extents
		var frame := part.local_transform()
		if part.shape == "cuboid":
			var box := AABB(-half, half * 2)
			for i: int in 8:
				for axis: int in [1, 2, 4]:
					if (i & axis) == 0:
						_edge(frame * box.get_endpoint(i), frame * box.get_endpoint(i | axis))
		else:
			for axis: int in range(3 if part.shape == "ball" else 2):
				var ring := PackedVector2Array()
				for step: int in 33:
					var angle := TAU * step / 32.0
					var local := Vector3(cos(angle), 0, sin(angle)) * half.x
					if part.shape == "ball":
						local = [local, Vector3(local.x, local.z, 0), Vector3(0, local.x, local.z)][
							axis
						]
					else:
						local.y = half.y * (axis * 2 - 1)
						if axis == 0 and step % 8 == 0:
							_edge(frame * local, frame * (local + Vector3.UP * 2 * half.y))
					ring.append(_project(frame * local))
				_overlay.draw_polyline(ring, PALETTE.SKY, 1.6, true)
	_overlay.draw_circle(_project(_spec.scoring_anchor), 7, PALETTE.INK)
	_overlay.draw_circle(_project(_spec.scoring_anchor), 5, PALETTE.YELLOW)
	_overlay.draw_circle(_project(_spec.center_of_mass), 4, PALETTE.INK)
	_overlay.draw_circle(_project(_spec.center_of_mass), 3, PALETTE.UPSET)


func _edge(a: Vector3, b: Vector3) -> void:
	_overlay.draw_line(_project(a), _project(b), PALETTE.SKY, 1.6, true)
