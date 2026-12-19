class_name PhysicsLabTrails
extends Node3D

const SAMPLE_DISTANCE := 0.015
const MARKER_HEIGHT := 0.26
const COLORS := [DuelVisuals.SKY, DuelVisuals.ORANGE]

var _ghost_mesh := ImmediateMesh.new()
var _current_mesh := ImmediateMesh.new()
var _paths: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var _markers: Dictionary[int, Vector3] = { }
var _material := StandardMaterial3D.new()


func _ready() -> void:
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for mesh: ImmediateMesh in [_ghost_mesh, _current_mesh]:
		var layer := MeshInstance3D.new()
		layer.mesh = mesh
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(layer)


func _draw(mesh: ImmediateMesh, alpha: float) -> void:
	mesh.clear_surfaces()
	for lane: int in _paths.size():
		var color: Color = COLORS[lane]
		color.a = alpha
		if _paths[lane].size() > 1:
			mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, _material)
			mesh.surface_set_color(color)
			for point: Vector3 in _paths[lane]:
				mesh.surface_add_vertex(point)
			mesh.surface_end()
		if _markers.has(lane):
			mesh.surface_begin(Mesh.PRIMITIVE_LINES, _material)
			mesh.surface_set_color(color)
			mesh.surface_add_vertex(_markers[lane])
			mesh.surface_add_vertex(_markers[lane] + Vector3.UP * MARKER_HEIGHT)
			mesh.surface_end()


func begin_run() -> void:
	if not _paths[0].is_empty() or not _paths[1].is_empty():
		_draw(_ghost_mesh, 0.30)
	_reset_current()


func record(lanes: Array) -> void:
	var changed := false
	for lane: int in mini(lanes.size(), _paths.size()):
		var data: Dictionary = lanes[lane]
		var point: Vector3 = data.get("anchor_world", Vector3.INF)
		if not point.is_finite() or data.get("anomaly", false):
			continue
		point = to_local(point)
		if _paths[lane].is_empty() or _paths[lane][-1].distance_to(point) > SAMPLE_DISTANCE:
			_paths[lane].append(point)
			changed = true
	if changed:
		_draw(_current_mesh, 0.92)


func mark_settled(lanes: Array) -> void:
	for lane: int in mini(lanes.size(), _paths.size()):
		var data: Dictionary = lanes[lane]
		var point: Vector3 = data.get("anchor_world", Vector3.INF)
		if point.is_finite() and not data.get("anomaly", false):
			_markers[lane] = to_local(point)
			_paths[lane].append(_markers[lane])
	_draw(_current_mesh, 0.92)


func clear_all() -> void:
	_ghost_mesh.clear_surfaces()
	_reset_current()


func set_trails_visible(shown: bool) -> void:
	visible = shown


func _reset_current() -> void:
	for lane: int in _paths.size():
		_paths[lane].clear()
	_markers.clear()
	_current_mesh.clear_surfaces()
