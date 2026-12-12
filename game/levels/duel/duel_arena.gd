class_name DuelArena
extends Node3D

const TABLE := Vector3(0, 0.78, -2.6)
const RENDER_SEGMENTS := 84

var _props: Dictionary[String, DuelBody] = { }
var _pads: Dictionary[String, MeshInstance3D] = { }

@onready var race := DuelRace.new()
@onready var _camera := Camera3D.new()
@onready var _table := Node3D.new()
@onready var _rack := Node3D.new()
@onready var _doors := Node3D.new()


# 编辑器检出可以只有 .import 文件。导出包则允许通过资源重映射读取已导入的内容。
static func asset_available(path: String) -> bool:
	if OS.has_feature("editor") and not FileAccess.file_exists(path):
		return false
	return ResourceLoader.exists(path)


func _ready() -> void:
	add_child(race)
	add_child(_camera)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_camera.current = true
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = DuelVisuals.INDIGO
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("e0eaff")
	environment.ambient_light_energy = 0.8
	_camera.environment = environment
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-54, -36, 0)
	key.light_color = Color("fff6e8")
	key.light_energy = 1.2
	key.shadow_enabled = true
	key.shadow_bias = 0.18
	key.shadow_normal_bias = 0.45
	key.directional_shadow_max_distance = 18
	add_child(key)
	add_child(_rack)
	add_child(_doors)
	add_child(_table)
	_table.position = TABLE
	_build_table()
	_build_track()


func show_table(items: PackedStringArray) -> void:
	_table.show()
	_rack.hide()
	_doors.hide()
	_look(TABLE, Vector3(0, 0.8, 0.6), 2.04)
	_clear_table()
	for i: int in 6:
		var pad := _table.get_node("Pad%d" % i) as MeshInstance3D
		pad.visible = i < items.size()
		if not pad.visible:
			continue
		var id := items[i]
		var spec := DuelItems.get_item(id)
		var prop := DuelBody.new()
		prop.assemble(spec, true)
		prop.add_child(_model(spec))
		prop.position = pad.position
		_table.add_child(prop)
		_props[id] = prop
		_pads[id] = pad
	select("", Quaternion.IDENTITY)


func select(chosen: String, orientation: Quaternion) -> void:
	for id: String in _props:
		var prop := _props[id]
		var selected := chosen == id
		prop.quaternion = orientation if selected else Quaternion.IDENTITY
		var hull := Transform3D(prop.basis, Vector3.ZERO) * prop.item.collision_bounds()
		prop.position.y = 0.027 - hull.position.y + (0.06 if selected else 0.0)
		var surface := _pads[id].material_override as StandardMaterial3D
		surface.albedo_color = DuelVisuals.BLUE if selected else Color("334b78")


func show_launch(placement: Dictionary) -> void:
	_clear_table()
	_table.hide()
	_rack.show()
	_doors.show()
	_look(Vector3(-0.29, 0.20, 0.43), Vector3(-0.42, 0.9075, 0), 3.48)
	race.mount_model(0, _model(DuelItems.get_item(placement.player_item)))
	race.mount_model(1, _model(DuelItems.get_item(placement.ai_item)))


func follow(player: Vector3, ai: Vector3) -> void:
	_doors.hide()
	var span := absf((player - ai).dot(Vector3(0.88, 0.47, 0))) + 0.64
	var width := maxf(2.55, maxf(absf(player.z - ai.z) + 0.92, span * 360 / 254))
	var target := (player + ai) * 0.5
	target.z = minf(target.z + 0.12, DuelTrack.END - width * 0.25)
	_look(target, Vector3(-0.47, 0.88, 0), width)
	_camera.position += _camera.basis.y * width * 0.04


func _clear_table() -> void:
	for body: DuelBody in _props.values():
		_table.remove_child(body)
		body.queue_free()
	_props.clear()
	_pads.clear()


func _look(target: Vector3, direction: Vector3, width: float) -> void:
	_camera.size = width
	_camera.position = target + direction * 9.0
	_camera.look_at(target)


func _build_table() -> void:
	_box(_table, Vector3(1.98, 0.15, 1.81), Vector3(0, -0.09, 0), DuelVisuals.BLUE)
	_box(_table, Vector3(1.93, 0.08, 1.76), Vector3(0, -0.04, 0), Color("203761"))
	for side: float in [-1.0, 1.0]:
		_box(_table, Vector3(1.84, 0.012, 0.018), Vector3(0, 0, side * 0.84), DuelVisuals.SKY)
		for end: float in [-1.0, 1.0]:
			_box(
				_table,
				Vector3(0.08, 0.022, 0.08),
				Vector3(side * 0.94, 0, end * 0.84),
				DuelVisuals.YELLOW,
			)
	for i: int in 6:
		var point := Vector3((i % 3 - 1) * 0.616, 0.013, -0.39 if i < 3 else 0.39)
		var pad := _box(_table, Vector3(0.575, 0.026, 0.73), point, DuelVisuals.LINE)
		pad.name = "Pad%d" % i


func _build_track() -> void:
	for lane: int in 2:
		var center: float = DuelTrack.CENTERS[lane]
		var color := DuelVisuals.SKY if lane == 0 else DuelVisuals.ORANGE
		_strip(center, DuelTrack.WIDTH, -DuelTrack.THICKNESS, 0.0, DuelVisuals.BLUE)
		for side: float in [-1.0, 1.0]:
			var x := center + side * (DuelTrack.WIDTH + DuelTrack.WALL) * 0.5
			_strip(x, DuelTrack.WALL, -DuelTrack.THICKNESS, 0.075, color)
			_box(_doors, Vector3(0.026, 0.25, 0.7), Vector3(x, 0.139, 0.33), Color(color, 0.42))
			_box(_doors, Vector3(0.024, 0.016, 0.7), Vector3(x, 0.264, 0.33), color)
		_box(
			_doors,
			Vector3(DuelTrack.WIDTH, 0.018, 0.7),
			Vector3(center, 0.005, 0.33),
			Color(color, 0.48),
		)
		for z: float in [-0.02, 0.68]:
			_box(
				_doors,
				Vector3(DuelTrack.WIDTH, 0.25, 0.014),
				Vector3(center, 0.139, z),
				Color("d9f2ff38"),
			)
			_box(_doors, Vector3(DuelTrack.WIDTH, 0.017, 0.017), Vector3(center, 0.264, z), color)
		for index: int in range(1, int(DuelMatch.FINISH) + 1):
			_mark(center, index)
		var pad := 1.8 * DuelTrack.UNIT
		_box(
			_rack,
			Vector3(DuelTrack.WIDTH, 0.006, pad),
			Vector3(center, -DuelTrack.DROP, DuelTrack.END - pad / 2.0),
			DuelVisuals.YELLOW,
		)
	_box(_rack, DuelTrack.STOP_SIZE, DuelTrack.STOP_CENTER, DuelVisuals.YELLOW)
	for index: int in 11:
		var point := DuelTrack.STOP_CENTER + Vector3(
			(index - 5) * DuelTrack.UNIT,
			DuelTrack.STOP_SIZE.y * 0.5,
			0,
		)
		_box(_rack, Vector3(0.12, 0.018, DuelTrack.STOP_SIZE.z), point, DuelVisuals.INK)


func _mark(center: float, index: int) -> void:
	var major := index % 5 == 0
	var frame := DuelTrack.frame(DuelTrack.distance_at(index * DuelTrack.UNIT))
	frame.origin.x = center
	var color := Color.WHITE if major else Color("7ca8ff")
	var size := Vector3(DuelTrack.WIDTH, 0.007, 0.021 if major else 0.014)
	var stripe := _box(_rack, size, Vector3.ZERO, color)
	stripe.transform = frame.translated_local(Vector3.UP * 0.003)
	if major:
		var number := Label3D.new()
		number.text = str(index)
		number.font_size = 60
		number.outline_size = 8
		number.pixel_size = 0.0035
		number.transform = frame.translated_local(Vector3(0.41, 0.016, -0.18))
		number.basis *= Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP)
		_rack.add_child(number)


func _strip(x: float, width: float, bottom: float, top: float, color: Color) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for vertex: Vector3 in DuelTrack.faces(width, bottom, top, RENDER_SEGMENTS):
		surface.add_vertex(vertex)
	surface.generate_normals()
	var strip := MeshInstance3D.new()
	strip.position.x = x
	strip.mesh = surface.commit()
	strip.material_override = _paint(color)
	_rack.add_child(strip)


func _model(spec: DuelItems.Item) -> Node3D:
	var model: Node3D
	if (
		asset_available(spec.model_path)
		and (spec.texture_path.is_empty() or asset_available(spec.texture_path))
	):
		model = DuelItemModel.create(spec)
	if model != null:
		model.tree_exiting.connect(_release_model.bind(model), CONNECT_ONE_SHOT)
		return model
	# 公开检出缺少受限的 GLB 时仍可按碰撞规格操作。
	model = Node3D.new()
	for part: DuelItems.Collider in spec.colliders:
		var mesh := _box(model, part.half_extents * 2.0, part.offset, Color.WHITE)
		mesh.basis = Basis.from_euler(part.rotation, EULER_ORDER_XYZ)
		if part.shape == "ball":
			var sphere := SphereMesh.new()
			sphere.radius = part.half_extents.x
			sphere.height = sphere.radius * 2.0
			mesh.mesh = sphere
		elif part.shape == "cylinder":
			var cylinder := CylinderMesh.new()
			cylinder.height = part.half_extents.y * 2.0
			cylinder.top_radius = part.half_extents.x
			cylinder.bottom_radius = part.half_extents.x
			mesh.mesh = cylinder
	return model


# 模型卸载前先解除网格引用，避免无窗口渲染器在材质释放后仍查询实例。
func _release_model(model: Node3D) -> void:
	for part: MeshInstance3D in DuelItemModel.meshes(model):
		part.mesh = null


func _box(parent: Node3D, size: Vector3, point: Vector3, color: Color) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var node := MeshInstance3D.new()
	node.mesh = box
	node.material_override = _paint(color)
	node.position = point
	parent.add_child(node)
	return node


func _paint(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material
