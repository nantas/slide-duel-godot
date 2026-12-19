class_name DuelArena
extends Node3D

const TABLE := DuelCameraRig.TABLE
const RENDER_SEGMENTS := 84

var environment := Environment.new()
var _pads: Dictionary[String, ShaderMaterial] = { }

@onready var race := DuelRace.new()
@onready var table := DuelTabletopController.new()
@onready var _rack := Node3D.new()
@onready var _doors := Node3D.new()


# 编辑器检出可以只有 .import 文件。导出包则允许通过资源重映射读取已导入的内容。
static func asset_available(path: String) -> bool:
	if OS.has_feature("editor") and not FileAccess.file_exists(path):
		return false
	return ResourceLoader.exists(path)


func _ready() -> void:
	add_child(race)
	add_child(_rack)
	add_child(_doors)
	add_child(table)
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = DuelVisuals.INDIGO
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("e0eaff")
	environment.ambient_light_energy = 0.8
	_build_table()
	_build_track()
	show_menu()


func show_menu() -> void:
	race.clear()
	race.hide()
	_rack.show()
	_doors.hide()
	table.hide()


func show_table(view: Dictionary, center := TABLE) -> void:
	race.clear()
	race.hide()
	_rack.hide()
	_doors.hide()
	table.position = Vector3(center.x, 0, center.z)
	table.show()
	table.setup(
		view.attempt,
		view.initial_pool,
		view.player_remaining,
		view.history,
		create_item_model,
	)
	_pads.clear()
	for index: int in view.initial_pool.size():
		var id: String = view.initial_pool[index]
		var pad := table.get_node("Pad%d" % index) as MeshInstance3D
		var surface := pad.material_override as ShaderMaterial
		var used := table.used_display(id)
		if used == null:
			_pads[id] = surface
		else:
			surface.set_shader_parameter("tint", DuelVisuals.INK)
			for mesh: MeshInstance3D in DuelItemModel.meshes(used):
				mesh.transparency = 0.65
			var marker := _box(used, Vector3(0.32, 0.012, 0.034), Vector3.ZERO, DuelVisuals.MUTED)
			marker.position.y = 0.006 - used.position.y + DuelTabletopController.TOP
			marker.rotation.y = PI / 4.0
	select("")


func select(chosen: String) -> void:
	for id: String in _pads:
		_pads[id].set_shader_parameter(
			"tint",
			DuelVisuals.BLUE if chosen == id else DuelVisuals.LINE,
		)


func show_launch(placement: Dictionary) -> AABB:
	_rack.show()
	_doors.show()
	race.show()
	var visual := _mount_item(0, placement.player_item)
	if placement.has("ai_item"):
		_mount_item(1, placement.ai_item)
	return visual


func show_assemblies(specs: Array[DuelAssembly.AssemblySpec]) -> void:
	_rack.show()
	_doors.show()
	race.show()
	for lane: int in specs.size():
		var spec := specs[lane]
		for part_index: int in spec.parts.size():
			var part := spec.parts[part_index]
			var model := _part_model(part)
			_layer(model, lane)
			race.mount_model(lane, model, part_index)
		_mount_connectors(lane)


func replay(record: Dictionary) -> bool:
	if not race.replay(record):
		return false
	var placement := { "player_item": record.initial[0].item }
	if record.initial.size() == 2:
		placement["ai_item"] = record.initial[1].item
	show_launch(placement)
	start_race()
	return true


func hide_table() -> void:
	table.clear()
	table.hide()


func start_race() -> void:
	_doors.hide()


func create_item_model(spec: DuelItems.Item, preview := true) -> Node3D:
	var model: Node3D
	if DuelItemModel.missing_reference(spec).is_empty():
		model = DuelItemModel.create(spec)
	if model != null:
		DuelVisuals.shade_model(model)
		model.tree_exiting.connect(_release_model.bind(model), CONNECT_ONE_SHOT)
	elif spec.id in DuelItems.SAMPLE_IDS:
		model = Node3D.new()
		for part: DuelAssembly.PartSpec in DuelAssembly.spec_for(spec).parts:
			var piece := _part_model(part)
			piece.name = part.id
			piece.transform = part.local_transform
			model.add_child(piece)
	else:
		# 公开检出缺少受限的 GLB 时仍可按碰撞规格操作。
		return _collider_model(spec.colliders, Color.WHITE)
	if preview and spec.id == "nunchaku":
		var template := model.get_node_or_null("chain_link") as MeshInstance3D
		var chain := DuelJointVisual.new("rope", template)
		if template != null:
			template.free()
		model.add_child(chain)
		var assembly := DuelAssembly.spec_for(spec)
		var rope := assembly.joints[0]
		chain.place(
			assembly.parts[0].local_transform * rope.anchor_a,
			assembly.parts[1].local_transform * rope.anchor_b,
			rope.length,
		)
	return model


func _mount_item(lane: int, id: String) -> AABB:
	var model := create_item_model(DuelItems.get_item(id), false)
	_layer(model, lane)
	var visual := DuelItemModel.bounds(model)
	var bodies := race.lane_bodies(lane)
	if bodies.size() == 1:
		race.mount_model(lane, model)
		return visual
	for body: DuelBody in bodies:
		var part := model.get_node(NodePath(body.part_id())) as Node3D
		_clear_owner(part)
		model.remove_child(part)
		# GLB 根部件已有初始位移。独立刚体的 place() 已应用同一局部变换。
		part.transform = Transform3D.IDENTITY
		part.tree_exiting.connect(_release_model.bind(part), CONNECT_ONE_SHOT)
		body.add_child(part)
	_mount_connectors(lane, model.get_node_or_null("chain_link") as MeshInstance3D)
	model.free()
	return visual


func _clear_owner(node: Node) -> void:
	node.owner = null
	for child: Node in node.get_children():
		_clear_owner(child)


func _mount_connectors(lane: int, template: MeshInstance3D = null) -> void:
	var body := race.lane_bodies(lane)[0]
	for child: Node in body.get_children():
		if child is DuelJointVisual:
			child.free()
	for joint: DuelRace.JointState in race.lane_joint_states(lane):
		var visual := DuelJointVisual.new(joint.kind, template)
		_layer(visual, lane)
		body.add_child(visual)
		visual.follow(joint)


func _layer(root: Node3D, lane: int) -> void:
	var mask := DuelCameraRig.PLAYER_LAYER if lane == 0 else DuelCameraRig.OPPONENT_LAYER
	if root is VisualInstance3D:
		root.layers = mask
	for visual: VisualInstance3D in root.find_children("*", "VisualInstance3D", true, false):
		visual.layers = mask


func _build_table() -> void:
	var top := Vector3.UP * DuelTabletopController.TOP
	_box(table, Vector3(1.98, 0.15, 1.54), top - Vector3.UP * 0.08, DuelVisuals.BLUE)
	_box(table, Vector3(1.88, 0.08, 1.44), top - Vector3.UP * 0.04, Color("203761"))
	for side: float in [-1.0, 1.0]:
		_box(
			table,
			Vector3(0.05, 0.07, 1.54),
			top + Vector3(side * 0.965, 0.035, 0),
			DuelVisuals.SKY,
		)
		_box(
			table,
			Vector3(1.88, 0.07, 0.05),
			top + Vector3(0, 0.035, side * 0.745),
			DuelVisuals.SKY,
		)
	for index: int in 6:
		var point := DuelTabletopController.slot(index)
		var pad := _box(table, Vector3(0.53, 0.002, 0.49), point, DuelVisuals.LINE)
		pad.name = "Pad%d" % index


func _build_track() -> void:
	for lane: int in 2:
		var center: float = DuelTrack.CENTERS[lane]
		var rail := Node3D.new()
		var gate := Node3D.new()
		_rack.add_child(rail)
		_doors.add_child(gate)
		var color := DuelVisuals.SKY if lane == 0 else DuelVisuals.ORANGE
		_strip(rail, center, DuelTrack.WIDTH, -DuelTrack.THICKNESS, 0.0, DuelVisuals.BLUE)
		for side: float in [-1.0, 1.0]:
			var x := center + side * (DuelTrack.WIDTH + DuelTrack.WALL) * 0.5
			_strip(rail, x, DuelTrack.WALL, -DuelTrack.THICKNESS, 0.075, color)
			_box(gate, Vector3(0.026, 0.25, 0.7), Vector3(x, 0.139, 0.33), Color(color, 0.42))
			_box(gate, Vector3(0.024, 0.016, 0.7), Vector3(x, 0.264, 0.33), color)
		_box(
			gate,
			Vector3(DuelTrack.WIDTH, 0.018, 0.7),
			Vector3(center, 0.005, 0.33),
			Color(color, 0.48),
		)
		for z: float in [-0.02, 0.68]:
			_box(
				gate,
				Vector3(DuelTrack.WIDTH, 0.25, 0.014),
				Vector3(center, 0.139, z),
				Color("d9f2ff38"),
			)
			_box(gate, Vector3(DuelTrack.WIDTH, 0.017, 0.017), Vector3(center, 0.264, z), color)
		for index: int in range(1, int(DuelMatch.FINISH) + 1):
			_mark(rail, center, index)
		var pad := 1.8 * DuelTrack.UNIT
		_box(
			rail,
			Vector3(DuelTrack.WIDTH, 0.006, pad),
			Vector3(center, -DuelTrack.DROP, DuelTrack.END - pad / 2.0),
			DuelVisuals.YELLOW,
		)
		_layer(rail, lane)
		_layer(gate, lane)
	_box(_rack, DuelTrack.STOP_SIZE, DuelTrack.STOP_CENTER, DuelVisuals.YELLOW)
	for index: int in 11:
		var point := DuelTrack.STOP_CENTER + Vector3(
			(index - 5) * DuelTrack.UNIT,
			DuelTrack.STOP_SIZE.y * 0.5,
			0,
		)
		_box(_rack, Vector3(0.12, 0.018, DuelTrack.STOP_SIZE.z), point, DuelVisuals.INK)


func _mark(rail: Node3D, center: float, index: int) -> void:
	var major := index % 5 == 0
	var frame := DuelTrack.frame(DuelTrack.distance_at(index * DuelTrack.UNIT))
	frame.origin.x = center
	var color := Color.WHITE if major else Color("7ca8ff")
	var size := Vector3(DuelTrack.WIDTH, 0.007, 0.021 if major else 0.014)
	var stripe := _box(rail, size, Vector3.ZERO, color)
	stripe.transform = frame.translated_local(Vector3.UP * 0.003)
	if major:
		var number := Label3D.new()
		number.text = str(index)
		number.font_size = 60
		number.outline_size = 8
		number.pixel_size = 0.0035
		number.transform = frame.translated_local(Vector3(0.41, 0.016, -0.18))
		number.basis *= Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP)
		rail.add_child(number)


func _strip(rail: Node3D, x: float, width: float, bottom: float, top: float, color: Color) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for vertex: Vector3 in DuelTrack.faces(width, bottom, top, RENDER_SEGMENTS):
		surface.add_vertex(vertex)
	surface.generate_normals()
	var strip := MeshInstance3D.new()
	strip.position.x = x
	strip.mesh = surface.commit()
	strip.material_override = _paint(color)
	rail.add_child(strip)


func _part_model(part: DuelAssembly.PartSpec) -> Node3D:
	return _collider_model(part.colliders, part.color)


func _collider_model(colliders: Array[DuelItems.Collider], color: Color) -> Node3D:
	var model := Node3D.new()
	for part: DuelItems.Collider in colliders:
		var mesh := _box(model, part.half_extents * 2.0, part.offset, color)
		mesh.basis = part.local_transform().basis
		if part.shape == "ball":
			var sphere := SphereMesh.new()
			sphere.radius = part.half_extents.x
			sphere.height = sphere.radius * 2.0
			mesh.mesh = sphere
		elif part.shape == "capsule":
			var capsule := CapsuleMesh.new()
			capsule.radius = part.half_extents.x
			capsule.height = part.half_extents.y * 2.0
			mesh.mesh = capsule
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


func _paint(color: Color) -> Material:
	if color.a == 1.0:
		return DuelVisuals.toon_material(color)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material
