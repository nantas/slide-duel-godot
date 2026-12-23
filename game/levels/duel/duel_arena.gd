class_name DuelArena
extends Node3D

const TABLE := DuelCameraRig.TABLE
const RENDER_SEGMENTS := 84
const TRACK_PAINT := preload("res://levels/duel/track_paint.gdshader")
const TABLE_PAINT := preload("res://levels/duel/table_paint.gdshader")
const STAGE_BACKDROP := preload("res://levels/duel/stage_backdrop.gdshader")
const FINISH_PAINT := preload("res://levels/duel/finish_paint.gdshader")
const STUDIO_SIZE := Vector3(90, 45, 90)
const MAJOR_INTERVAL := 5
const FRAME := DuelVisuals.BLUE_LIP
const GLASS := Color("d9f2ff38")
const ACRYLIC_EDGE := Color("eef8ffb8")
const DOOR_SECONDS := 0.18
const STAGE_X := DuelCameraRig.STAGE_HALF_WIDTH
const FLOOR_Y := DuelCameraRig.STAGE_FLOOR

var film: DuelOpeningFilm
var warmup: DuelOpeningWarmup
var environment := Environment.new()
var _demo: Array[Node3D] = []
var _demo_shadows: Array[MeshInstance3D] = []
var _shadows: Dictionary[DuelBody, MeshInstance3D] = { }
var _selected := ""
var _selected_held := false
var _hovered := ""
var _fx_clock := 0.0
var _door_time := -1.0
var _hinges: Array[Node3D] = []
var _gate_crossbars: Array[Node3D] = []
var _demo_flaps: Array[Node3D] = []
var _backdrop: MeshInstance3D
var _selection: MeshInstance3D
var _selection_mat: Material
var _selection_held_mat: Material
var _hover_ring: MeshInstance3D
var _ramp_paint: ShaderMaterial
var _winner: MeshInstance3D
var _landing: MeshInstance3D
var _line: MeshInstance3D
var _lighting := "a"
var _sun: DirectionalLight3D
var _track_paints: Array[ShaderMaterial] = []
var _track_strength := Vector2.ONE

@onready var race := DuelRace.new()
@onready var table := DuelTabletopController.new()
@onready var _rack := Node3D.new()
@onready var _doors := Node3D.new()
@onready var _bench := Node3D.new()
@onready var _reticle := Node3D.new()


# 编辑器检出可以只有 .import 文件。导出包则允许通过资源重映射读取已导入的内容。
static func asset_available(path: String) -> bool:
	if OS.has_feature("editor") and not FileAccess.file_exists(path):
		return false
	return ResourceLoader.exists(path)


func _ready() -> void:
	add_child(race)
	add_child(_rack)
	_doors.name = "LaunchDoors"
	add_child(_doors)
	add_child(_bench)
	add_child(table)
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("0f1a3d")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("e0eaff")
	environment.ambient_light_energy = 0.8
	_build_stage()
	_build_table(_bench, TABLE.x)
	_build_table(self, -TABLE.x)
	_selection = _ring(table, 0.135, 0.158, DuelVisuals.SKY)
	_selection_mat = _selection.material_override
	_selection_held_mat = _paint(DuelVisuals.YELLOW)
	_hover_ring = _ring(table, 0.138, 0.154, Color(DuelVisuals.SKY, 0.52))
	_hover_ring.hide()
	_winner = _ring(self, 0.14, 0.17, DuelVisuals.YELLOW)
	_build_track()
	_build_guide()
	show_menu()


func _process(delta: float) -> void:
	_fx_clock += delta
	if _door_time >= 0:
		_door_time += delta
		_open_doors(smoothstep(0, DOOR_SECONDS, _door_time))
		# 两扇门打开后便收起整盒，俯转机位不会隔着近侧框拍到下降中的物品。
		if _door_time >= DOOR_SECONDS:
			_doors.hide()
			_door_time = -1.0
	if _reticle.visible:
		_move_guide()
	if not table.visible and race.state == DuelRace.State.EMPTY and not _shadows.is_empty():
		_clear_shadows()
	var strength := Vector2.ZERO
	for body: DuelBody in _shadows:
		_update_shadow(body)
		if _lighting == "c" and body.get_parent() != table:
			var shadow := _shadows[body]
			var lane := 0 if shadow.layers == DuelCameraRig.PLAYER_LAYER else 1
			# 分体时保留仍在贴地的部件所需的原生影。
			strength[lane] = maxf(strength[lane], shadow.get_meta("native_strength", 1.0))
	if _lighting == "c" and not _shadows.is_empty() and not table.visible:
		for lane: int in 2:
			_set_track_light(lane, strength[lane])


## 对局与摄影棚默认使用混合影。实验室独立布光，不调用此入口。
func set_lighting(mode: String) -> void:
	_lighting = mode if mode in ["a", "b", "c", "n"] else "c"
	var native := _lighting in ["c", "n"]
	if native and _sun == null:
		_sun = DirectionalLight3D.new()
		_sun.shadow_enabled = true
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		_sun.directional_shadow_max_distance = 13.0
		_sun.shadow_bias = 0.018
		_sun.shadow_normal_bias = 0.5
		_sun.shadow_blur = 1.2
		_sun.basis = Basis.looking_at(Vector3(0.24, -1.0, -0.14), Vector3.UP)
		add_child(_sun)
	if _sun != null:
		_sun.visible = native
	_reset_track_light()
	light_model(self)


func light_model(root: Node3D) -> void:
	for mesh: MeshInstance3D in DuelItemModel.meshes(root):
		_apply_light(mesh)


func show_menu() -> void:
	_clear_marks()
	race.clear()
	race.hide()
	_rack.show()
	_doors.show()
	_open_doors(0)
	table.hide()


func show_opening(center := TABLE) -> void:
	show_menu()
	_bench.position = center - TABLE
	warmup = DuelOpeningWarmup.new()
	warmup.position = Vector3(center.x, DuelTabletopController.TOP, center.z + 0.53)
	add_child(warmup)
	light_model(warmup)
	_set_warmup(true)
	film = DuelOpeningFilm.new()
	for bars: Node3D in _gate_crossbars:
		bars.hide()
	# 左右对开的透明闸板保留赛道刻度，前缘和中缝标明支撑面。
	for hinge: Node3D in _hinges:
		hinge.hide()
	for side: float in [-1.0, 1.0]:
		var flap := Node3D.new()
		_doors.add_child(flap)
		_demo_flaps.append(flap)
		var half := DuelTrack.WIDTH / 2
		flap.position = Vector3(DuelTrack.CENTERS[0] + side * half, 0.014, 0.32)
		_box(flap, Vector3(half, 0.012, 0.72), Vector3(-side * half * 0.5, 0, 0), GLASS)
		_box(flap, Vector3(0.009, 0.012, 0.72), Vector3(-side * (half - 0.007), 0, 0), ACRYLIC_EDGE)
		_box(
			flap,
			Vector3(half, 0.012, 0.012),
			Vector3(-side * half * 0.5, 0.0, 0.36),
			ACRYLIC_EDGE,
		)
	for id: String in DuelOpeningFilm.IDS:
		var item := DuelItems.get_item(id)
		var model := create_item_model(item)
		add_child(model)
		_demo.append(model)
		var shadow := DuelContactShadow.create()
		shadow.set_meta("lighting", _lighting)
		shadow.set_meta("colliders", item.colliders)
		add_child(shadow)
		_demo_shadows.append(shadow)


func seek_opening(seconds: float, reduced: bool, aspect: float) -> Dictionary:
	var demo := seconds >= DuelOpeningFilm.DEMO
	if warmup.visible != (not demo):
		_set_warmup(not demo)
	_rack.visible = demo
	var frame := DuelOpeningFilm.frame_at(seconds)
	# 正侧面跟拍时，投放盒的近侧黄边会横穿下降中的球。
	_doors.visible = demo and frame < (DuelOpeningFilm.RELEASE if reduced else 39.0)
	var opening := smoothstep(DuelOpeningFilm.GATE, DuelOpeningFilm.GATE + 5.0, frame)
	_demo_flaps[0].rotation.z = -opening * PI * 0.5
	_demo_flaps[1].rotation.z = opening * PI * 0.5
	for lane: int in 2:
		var model := _demo[lane]
		var shadow := _demo_shadows[lane]
		model.visible = demo
		var show_shadow := demo and frame >= 48.0
		if demo:
			var anchor := film.pose(frame, lane)
			model.transform = film.actor(seconds, reduced) if lane == 0 else anchor
			if show_shadow:
				var colliders: Array[DuelItems.Collider] = shadow.get_meta("colliders")
				DuelContactShadow.update_on_track(
					shadow,
					colliders,
					model.transform,
					DuelContactShadow.TRACK_OFFSET,
					0.65,
				)
			else:
				shadow.visible = false
		else:
			shadow.visible = false
		if _lighting == "c":
			_set_track_light(lane, shadow.get_meta("native_strength", 1.0) if show_shadow else 1.0)
	if demo:
		return film.camera_at(frame, aspect, reduced)
	var t := maxf(0, seconds - DuelOpeningFilm.WARMUP)
	warmup.pose_at(t, reduced)
	var shot := warmup.camera_at(t, reduced)
	return {
		"transform": Transform3D(Basis.looking_at(shot.target - shot.eye), shot.eye),
		"fov": shot.fov,
	}


func show_table(view: Dictionary, center := TABLE) -> void:
	_clear_marks()
	race.clear()
	race.hide()
	_rack.hide()
	_doors.hide()
	table.position = Vector3(center.x, 0, center.z)
	_bench.position = table.position - Vector3(TABLE.x, 0, TABLE.z)
	table.show()
	table.setup(
		view.attempt,
		view.initial_pool,
		view.player_remaining,
		view.history,
		create_item_model,
	)
	for id: String in view.initial_pool:
		var used := table.used_display(id)
		if used == null:
			_shadow(table, table.body_for(id))
		else:
			for mesh: MeshInstance3D in DuelItemModel.meshes(used):
				mesh.transparency = 0.65
			var marker := _box(used, Vector3(0.32, 0.012, 0.034), Vector3.ZERO, DuelVisuals.MUTED)
			marker.position.y = 0.006 - used.position.y + DuelTabletopController.TOP
			marker.rotation.y = PI / 4.0
	select("")


func select(chosen: String, is_held := false) -> void:
	_selected = chosen
	_selected_held = is_held and not chosen.is_empty()
	_selection.visible = not chosen.is_empty() and table.body_for(chosen) != null
	if _selection.visible:
		_selection.material_override = _selection_held_mat if _selected_held else _selection_mat
	_sync_hover_ring()


func set_hover(hovered: String) -> void:
	if _hovered == hovered:
		return
	_hovered = hovered
	_sync_hover_ring()


func set_ramp_active(active: bool) -> void:
	if _ramp_paint != null:
		_ramp_paint.set_shader_parameter("highlight", active and table.visible)


func show_launch(placement: Dictionary) -> AABB:
	_prepare_launch()
	var visual := _mount_item(0, placement.player_item)
	var spec := DuelItems.get_item(placement.player_item)
	var radius := clampf(spec.dimensions.length() * 0.475, 0.055, 0.14)
	_reticle.scale = Vector3.ONE * (radius / 0.14)
	_show_guide(true)
	if placement.has("ai_item"):
		_mount_item(1, placement.ai_item)
	return visual


func show_assemblies(specs: Array[DuelAssembly.AssemblySpec]) -> void:
	_prepare_launch()
	for lane: int in specs.size():
		var spec := specs[lane]
		for part_index: int in spec.parts.size():
			var part := spec.parts[part_index]
			var model := _part_model(part)
			_layer(model, lane)
			DuelModelRig.mount_model(race, lane, model, part_index)
		_mount_connectors(lane)


func replay(record: Dictionary) -> bool:
	if not race.replay(record):
		return false
	hide_table()
	var placement := { "player_item": record.initial[0].item }
	if record.initial.size() == 2:
		placement["ai_item"] = record.initial[1].item
	show_launch(placement)
	start_race()
	return true


func hide_table() -> void:
	_clear_shadows()
	table.clear()
	table.hide()


func start_race() -> void:
	_clear_shadows()
	_show_guide(false)
	_door_time = 0.0
	for lane: int in 2:
		for body: DuelBody in race.lane_bodies(lane):
			if body.assembly != null:
				_layer(_shadow(self, body), lane)


func highlight_winner(side: int, lanes: Array) -> void:
	_winner.visible = side != DuelMatch.Side.NONE and lanes.size() == 2
	if _winner.visible:
		var lane := 0 if side == DuelMatch.Side.PLAYER else 1
		_winner.transform = _on_track(lanes[lane].anchor_world, 0.014)


func create_item_model(spec: DuelItems.Item, preview := true) -> Node3D:
	var model: Node3D
	if DuelItemModel.missing_reference(spec).is_empty():
		model = DuelItemModel.create(spec)
	if model != null:
		_shade_item(model, spec.id)
		if _lighting != "a":
			light_model(model)
		model.tree_exiting.connect(_release_model.bind(model), CONNECT_ONE_SHOT)
	elif spec.id in DuelItems.SAMPLE_IDS or spec.id in DuelItems.PROTOTYPE_IDS:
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


func _apply_light(mesh: MeshInstance3D) -> void:
	if mesh.mesh == null:
		return
	var caster := false
	for i: int in mesh.mesh.get_surface_count():
		var paint := mesh.get_active_material(i) as ShaderMaterial
		if paint == null:
			continue
		if paint.shader == DuelVisuals.SHADOW_SHADER:
			mesh.set_meta("lighting", _lighting)
			continue
		if paint.shader not in [TABLE_PAINT, TRACK_PAINT, DuelVisuals.TOY_SHADER]:
			continue
		caster = caster or paint.shader == DuelVisuals.TOY_SHADER
		paint.set_shader_parameter("studio_light", _lighting != "a")
		paint.set_shader_parameter("native_light", _lighting in ["c", "n"] and visible)
	mesh.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if caster
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)


func _set_track_light(lane: int, strength: float) -> void:
	if not is_equal_approx(_track_strength[lane], strength):
		_track_strength[lane] = strength
		_track_paints[lane].set_shader_parameter("shadow_strength", strength)


func _reset_track_light() -> void:
	for lane: int in _track_paints.size():
		_set_track_light(lane, 1.0)


func _shade_item(model: Node3D, id: String) -> void:
	DuelVisuals.shade_model(model, id)


func _set_warmup(active: bool) -> void:
	warmup.visible = active
	_bench.visible = not active
	var floor_center := warmup.position if active else Vector3(0, FLOOR_Y, 2.7)
	_backdrop.position = floor_center + Vector3.UP * STUDIO_SIZE.y * 0.5
	var studio := _backdrop.material_override as ShaderMaterial
	studio.set_shader_parameter("showcase", active)


func _clear_opening() -> void:
	if film == null:
		return
	_set_warmup(false)
	for bars: Node3D in _gate_crossbars:
		bars.show()
	for hinge: Node3D in _hinges:
		hinge.show()
	for flap: Node3D in _demo_flaps:
		flap.free()
	_demo_flaps.clear()
	warmup.free()
	for model: Node3D in _demo:
		model.free()
	for shadow: MeshInstance3D in _demo_shadows:
		shadow.free()
	_demo.clear()
	_demo_shadows.clear()
	film = null


func _sync_hover_ring() -> void:
	if _hover_ring == null:
		return
	_hover_ring.visible = (
		not _hovered.is_empty() and _hovered != _selected and table.body_for(_hovered) != null
	)


func _prepare_launch() -> void:
	_rack.show()
	_doors.show()
	race.show()
	_winner.hide()
	_show_guide(false)
	_door_time = -1.0
	_open_doors(0)


func _clear_marks() -> void:
	_clear_opening()
	_clear_shadows()
	_winner.hide()
	_selection.hide()
	_hovered = ""
	if _hover_ring != null:
		_hover_ring.hide()
	set_ramp_active(false)
	_show_guide(false)
	_door_time = -1.0


func _clear_shadows() -> void:
	_reset_track_light()
	for shadow: MeshInstance3D in _shadows.values():
		shadow.free()
	_shadows.clear()


func _mount_item(lane: int, id: String) -> AABB:
	var model := create_item_model(DuelItems.get_item(id), false)
	_layer(model, lane)
	var visual := DuelItemModel.bounds(model)
	var bodies := race.lane_bodies(lane)
	if bodies.size() == 1:
		DuelModelRig.mount_model(race, lane, model)
		return visual
	var mounted_parts := DuelModelRig.mount_parts(race, lane, model)
	for part: Node3D in mounted_parts:
		part.tree_exiting.connect(_release_model.bind(part), CONNECT_ONE_SHOT)
	_mount_connectors(lane, model.get_node_or_null("chain_link") as MeshInstance3D)
	model.free()
	return visual


func _mount_connectors(lane: int, template: MeshInstance3D = null) -> void:
	DuelModelRig.mount_joints(race, lane, template)
	for child: Node in race.lane_body(lane).get_children():
		if child is DuelJointVisual:
			_layer(child, lane)


func _layer(root: Node3D, lane: int) -> void:
	var mask := DuelCameraRig.PLAYER_LAYER if lane == 0 else DuelCameraRig.OPPONENT_LAYER
	if root is VisualInstance3D:
		root.layers = mask
	for visual: VisualInstance3D in root.find_children("*", "VisualInstance3D", true, false):
		visual.layers = mask


func _build_stage() -> void:
	var studio := ShaderMaterial.new()
	studio.shader = STAGE_BACKDROP
	var center := Vector3(0, FLOOR_Y + STUDIO_SIZE.y * 0.5, 2.7)
	_backdrop = _box(self, STUDIO_SIZE, center, DuelVisuals.INK)
	_backdrop.material_override = studio
	var deck := Vector3(0, -0.058, -1.9)
	_box(self, Vector3(2 * STAGE_X, 0.14, 3.2), deck, DuelVisuals.LINE)
	_box(self, Vector3(2 * STAGE_X - 0.08, 0.22, 3.1), deck + Vector3.DOWN * 0.18, FRAME)
	_box(self, Vector3(0.10, 0.42, 2.4), Vector3(0, 0.222, -1.85), FRAME)
	_box(self, Vector3(0.11, 0.052, 2.4), Vector3(0, 0.432, -1.85), DuelVisuals.IVORY)
	for side: float in [-1.0, 1.0]:
		var accent := DuelVisuals.SKY if side < 0 else DuelVisuals.ORANGE
		var edge := side * (STAGE_X - 0.12)
		# 桌后留出整块低矮靠背，热身特写时不让亮栏杆从选手头顶穿过。
		_box(self, Vector3(STAGE_X - 0.18, 0.60, 0.13), Vector3(edge * 0.5, 0.30, -3.46), FRAME)
		_box(self, Vector3(0.13, 0.60, 3.0), Vector3(edge, 0.30, -1.95), FRAME)
		for z: float in [-3.36, -0.50]:
			var corner := Vector3(edge, 0, z)
			_drum(self, corner + Vector3.UP * 0.35, 0.16, 0.70, DuelVisuals.NAVY)
			_drum(self, corner + Vector3.UP * 0.72, 0.135, 0.10, accent)
		# 高台下用两对带底座和肩托的桥墩，弧面前方留空。
		for z: float in [-2.83, -0.96]:
			var foot := Vector3(side * 1.76, FLOOR_Y, z)
			_drum(self, foot + Vector3.UP * 0.15, 0.56, 0.30, DuelVisuals.NAVY)
			_drum(self, foot + Vector3.UP * 0.34, 0.46, 0.11, accent)
			var height := -FLOOR_Y - 0.86
			_drum(self, foot + Vector3.UP * (0.38 + height * 0.5), 0.37, height, DuelVisuals.BLUE)
			_drum(self, Vector3(foot.x, -0.39, z), 0.49, 0.27, FRAME)


func _drum(parent: Node3D, point: Vector3, radius: float, height: float, color: Color) -> void:
	var drum := CylinderMesh.new()
	drum.radial_segments = 12
	drum.rings = 0
	drum.top_radius = radius
	drum.bottom_radius = radius
	drum.height = height
	var node := MeshInstance3D.new()
	node.mesh = drum
	node.position = point
	node.material_override = _paint(color)
	parent.add_child(node)


func _build_table(parent: Node3D, x: float) -> void:
	var half := DuelTabletopController.HALF
	var start_z := DuelTabletopController.START_LINE_Z
	var ramp_len := DuelTabletopController.RAMP_LENGTH
	var ramp_angle := DuelTabletopController.RAMP_ANGLE
	var top := DuelTabletopController.TOP
	var bench := Node3D.new()
	bench.position = Vector3(x, 0, TABLE.z)
	parent.add_child(bench)
	# 平面和斜面各画半条起跑线，交界处保留与碰撞面一致的折角。
	_table_piece(
		bench,
		Vector3(half.x * 2.0, 0.09, half.z - start_z),
		Vector3(0, top - 0.045, (start_z + half.z) * 0.5),
	)
	var ramp_basis := Basis(Vector3.RIGHT, -ramp_angle)
	var ramp_center := Vector3(
		0,
		top - DuelTabletopController.RAMP_DROP * 0.5,
		start_z - ramp_len * 0.5,
	)
	var ramp := _table_piece(
		bench,
		Vector3(half.x * 2.0, 0.09, ramp_len / cos(ramp_angle)),
		ramp_center - ramp_basis.y * 0.045,
	)
	ramp.basis = ramp_basis
	var paint := ramp.material_override as ShaderMaterial
	paint.set_shader_parameter("slope", true)
	if x < 0:
		_ramp_paint = paint
	_build_tray(bench)
	_layer(bench, 0 if x < 0 else 1)


func _build_tray(bench: Node3D) -> void:
	var half := DuelTabletopController.HALF
	var rail := DuelTabletopController.RAIL
	var top := DuelTabletopController.TOP + DuelTabletopController.RAIL_HEIGHT
	var bottom := DuelTabletopController.RAMP_END_Y - 0.09
	var outer := DuelTabletopController.OUTER_HALF
	var width := outer.x * 2.0
	var depth := outer.z * 2.0
	var center := Vector3.UP * (top + bottom) * 0.5
	var height := top - bottom
	var shell := Color("306de9")
	var trim := Color("68c8ff")
	_table_piece(
		bench,
		Vector3(width, 0.072, depth),
		Vector3.UP * (bottom + 0.014),
		DuelVisuals.NAVY,
		0.022,
	)
	_table_piece(
		bench,
		Vector3(width + 0.008, 0.028, depth + 0.008),
		Vector3.UP * (bottom + 0.042),
		DuelVisuals.YELLOW,
		0.009,
	)
	# 护栏内侧与碰撞边界重合，圆角柱的轴线放在桌外。
	for side: float in [-1.0, 1.0]:
		var edge := Vector3.RIGHT * side * (half.x + rail * 0.5)
		_table_piece(bench, Vector3(rail, height, depth), center + edge, shell, 0.018)
		for end: float in [-1.0, 1.0]:
			var corner := Vector3(side * (half.x + 0.035), 0, end * (half.z + 0.035))
			_drum(bench, corner + center, 0.049, height, DuelVisuals.NAVY)
			_drum(bench, corner + Vector3.UP * top, 0.049, 0.030, trim)
			_drum(bench, corner + Vector3.UP * (top + 0.018), 0.036, 0.012, FRAME)
			_drum(bench, corner + Vector3.UP * (top + 0.027), 0.022, 0.015, DuelVisuals.IVORY)
			var leg_height := bottom - 0.012
			var foot := Vector3(
				side * (half.x - 0.06),
				0.012 + leg_height * 0.5,
				end * (half.z - 0.07),
			)
			_drum(bench, foot, 0.054, leg_height, FRAME)
	var front := Vector3.BACK * (half.z + rail * 0.5)
	_table_piece(bench, Vector3(half.x * 2.0, height, rail), center + front, shell, 0.016)
	# 两侧短握把把中央留给窄屏的拖放提示。
	for side: float in [-1.0, 1.0]:
		_table_piece(
			bench,
			Vector3(0.21, 0.059, rail + 0.012),
			front + Vector3(side * 0.48, top - 0.022, 0.009),
			DuelVisuals.YELLOW,
			0.018,
		)
	var pad_height := 0.09 + minf(0.17, height * 0.42)
	var back_height := height - pad_height
	_table_piece(
		bench,
		Vector3(half.x * 2.0, back_height, rail),
		Vector3.UP * (top - back_height * 0.5) - front,
		shell,
		0.018,
	)
	_table_piece(
		bench,
		Vector3(half.x * 2.0, pad_height, rail),
		Vector3.UP * (bottom + pad_height * 0.5) - front,
		DuelVisuals.YELLOW,
		0.022,
	)
	var shadow := DuelVisuals.contact_shadow(1.0)
	shadow.scale = Vector3(width * 1.48, 1.0, depth * 1.24)
	shadow.position = Vector3(0.04, 0.014, 0.11)
	bench.add_child(shadow)


func _table_piece(
	bench: Node3D,
	size: Vector3,
	point: Vector3,
	color := FRAME,
	bevel := 0.0,
) -> MeshInstance3D:
	var piece := _box(bench, size, point, color)
	var paint := ShaderMaterial.new()
	paint.shader = TABLE_PAINT
	paint.set_shader_parameter("panel_size", size)
	if bevel > 0:
		var box := piece.mesh as BoxMesh
		box.subdivide_width = 3
		box.subdivide_height = 3
		box.subdivide_depth = 3
		paint.set_shader_parameter("bevel", bevel)
		paint.set_shader_parameter("tint", color)
	piece.material_override = paint
	return piece


func _build_track() -> void:
	for lane: int in 2:
		var center: float = DuelTrack.CENTERS[lane]
		var rail := Node3D.new()
		var gate := Node3D.new()
		_rack.add_child(rail)
		_doors.add_child(gate)
		var accent := DuelVisuals.SKY if lane == 0 else DuelVisuals.ORANGE
		var paint := ShaderMaterial.new()
		paint.shader = TRACK_PAINT
		_track_paints.append(paint)
		paint.set_shader_parameter("accent", accent)
		paint.set_shader_parameter("finish", DuelTrack.FINISH_CELLS)
		paint.set_shader_parameter("interval", float(MAJOR_INTERVAL))
		_strip(rail, center, DuelTrack.WIDTH, -DuelTrack.THICKNESS, 0.0, paint)
		_box(rail, Vector3(1.43, 0.14, 0.31), Vector3(center, -0.07, -0.15), FRAME)
		for side: float in [-1.0, 1.0]:
			var x := center + side * (DuelTrack.WIDTH + DuelTrack.WALL) * 0.5
			_strip(rail, x, DuelTrack.WALL, -DuelTrack.THICKNESS, 0.075, _paint(FRAME))
		for z: float in [DuelTrack.FLAT_Z + 0.48, DuelTrack.END - 0.35]:
			var foot := Vector3(center, FLOOR_Y, z)
			_drum(rail, foot + Vector3.UP * 0.09, 0.59, 0.18, DuelVisuals.NAVY)
			_drum(rail, foot + Vector3.UP * 0.32, 0.48, 0.36, FRAME)
		_build_gate(gate, center, accent)
		for index: int in range(MAJOR_INTERVAL, int(DuelTrack.FINISH_CELLS) + 1, MAJOR_INTERVAL):
			_mark_number(rail, center, index)
		_layer(rail, lane)
		_layer(gate, lane)
	var stop := DuelTrack.STOP_SIZE
	stop.z = 0.42 * DuelTrack.UNIT
	var end := DuelTrack.STOP_CENTER
	end.z = DuelTrack.END + stop.z / 2
	# 黄板正面就是计分终点。亮顶条和深色基座收在板内，不占用最后一格。
	var lip := Vector3(stop.x, 0.06, stop.z)
	var bumper := _box(_rack, stop - Vector3.UP * (2.0 * lip.y), end, DuelVisuals.YELLOW)
	var enamel := ShaderMaterial.new()
	enamel.shader = FINISH_PAINT
	enamel.set_shader_parameter("yellow", DuelVisuals.YELLOW)
	bumper.material_override = enamel
	for side: float in [-1.0, 1.0]:
		var offset := Vector3.UP * (side * (stop.y - lip.y) * 0.5)
		_box(_rack, lip, end + offset, DuelVisuals.YELLOW_LIP if side < 0 else Color("fff7b3"))

	# 两端的护角和靠背全在黄板之后，留出最后一格及分屏共尺的终点线。
	var rear := Vector3(0, end.y - 0.08, DuelTrack.END + stop.z + 0.135)
	_box(_rack, Vector3(stop.x, stop.y - 0.16, 0.27), rear, DuelVisuals.NAVY)
	for side: float in [-1.0, 1.0]:
		var corner := Vector3(side * stop.x * 0.5, FLOOR_Y, DuelTrack.END + 0.22)
		var height := end.y + stop.y * 0.5 - FLOOR_Y
		_drum(_rack, corner + Vector3.UP * 0.16, 0.21, 0.32, DuelVisuals.NAVY)
		_drum(_rack, corner + Vector3.UP * (0.14 + height * 0.5), 0.16, height - 0.28, FRAME)
		_drum(_rack, corner + Vector3.UP * height, 0.18, 0.16, DuelVisuals.IVORY)
		_drum(_rack, corner + Vector3.UP * (height + 0.10), 0.12, 0.06, DuelVisuals.YELLOW)


func _build_gate(gate: Node3D, center: float, accent: Color) -> void:
	gate.position = Vector3(center, 0.014, 0.32)
	# 贴球镜头穿过盒缘，演出只保留两侧边框和开闸的底板。
	var bars := Node3D.new()
	gate.add_child(bars)
	_gate_crossbars.append(bars)
	# 靠近准备镜头的横梁用透明包边，给长柄和贴底物品让出轮廓。
	for side: float in [-1.0, 1.0]:
		var x := side * DuelTrack.WIDTH / 2
		var z := side * 0.36
		_box(gate, Vector3(0.008, 0.25, 0.72), Vector3(x, 0.125, 0), GLASS)
		_box(bars, Vector3(DuelTrack.WIDTH, 0.25, 0.008), Vector3(0, 0.125, z), GLASS)
		for y: float in [0.0, 0.25]:
			var edge_color := DuelVisuals.YELLOW if y > 0.1 else ACRYLIC_EDGE
			_box(
				gate,
				Vector3(0.024 if y > 0.1 else 0.016, 0.024 if y > 0.1 else 0.016, 0.72),
				Vector3(x, y, 0),
				edge_color,
			)
			_box(
				bars,
				Vector3(DuelTrack.WIDTH, 0.024 if y > 0.1 else 0.016, 0.024 if y > 0.1 else 0.016),
				Vector3(0, y, z),
				edge_color if z > 0 else GLASS,
			)
		for corner: float in [-0.36, 0.36]:
			var pin := Vector3(x, 0, corner)
			_drum(gate, pin + Vector3.UP * 0.125, 0.018, 0.25, DuelVisuals.IVORY)
			_drum(gate, pin, 0.045, 0.07, accent)
			_drum(gate, pin + Vector3.UP * 0.25, 0.039, 0.052, DuelVisuals.YELLOW)
		var hinge := Node3D.new()
		gate.add_child(hinge)
		_hinges.append(hinge)
		hinge.position.z = z
		_box(hinge, Vector3(DuelTrack.WIDTH, 0.009, 0.36), Vector3(0, 0, -z / 2), GLASS)
		_box(hinge, Vector3(DuelTrack.WIDTH, 0.016, 0.016), Vector3(0, 0, -z), ACRYLIC_EDGE)


func _open_doors(progress: float) -> void:
	for hinge: Node3D in _hinges:
		hinge.rotation.x = deg_to_rad(76 if hinge.position.z < 0 else -82) * progress


func _build_guide() -> void:
	add_child(_reticle)
	_ring(_reticle, 0.129, 0.165, DuelVisuals.SKY)
	_disc(_reticle, 0.14, Color("02061757"))
	_disc(_reticle, 0.012, DuelVisuals.YELLOW).position.y = 0.004
	_line = _box(self, Vector3(0.008, 1.0, 0.008), Vector3.ZERO, Color(DuelVisuals.SKY, 0.65))
	_landing = _ring(self, 0.032, 0.048, DuelVisuals.SKY)
	for node: Node3D in [_reticle, _line, _landing]:
		_layer(node, 0)


func _show_guide(enabled: bool) -> void:
	for node: Node3D in [_reticle, _line, _landing]:
		node.visible = enabled
	if enabled:
		_move_guide()


func _move_guide() -> void:
	var bodies := race.lane_bodies(0)
	if bodies.is_empty() or bodies[0].assembly == null:
		_show_guide(false)
		return
	var body := bodies[0]
	var origin := body.transform * body.assembly.part.local_transform.affine_inverse()
	var point := origin.origin
	_reticle.position = Vector3(point.x, 0.019, point.z)
	_landing.transform = _on_track(point, 0.008)
	var length := 0.014 - _landing.position.y
	_line.visible = length > 0.01
	if _line.visible:
		_line.position = Vector3(point.x, 0.014 - length * 0.5, point.z)
		_line.scale.y = length


func _on_track(point: Vector3, offset: float) -> Transform3D:
	var frame := DuelTrack.frame(DuelTrack.distance_at(point.z))
	frame.origin.x = point.x
	return frame.translated_local(Vector3.UP * offset)


func _shadow(parent: Node3D, body: DuelBody) -> MeshInstance3D:
	var shadow := DuelContactShadow.create()
	shadow.set_meta("lighting", _lighting)
	parent.add_child(shadow)
	_shadows[body] = shadow
	_update_shadow(body)
	return shadow


func _update_shadow(body: DuelBody) -> void:
	var shadow := _shadows[body]
	var point := body.position
	var colliders: Array[DuelItems.Collider] = (
		body.assembly.part.colliders
		if body.assembly != null and body.assembly.part != null
		else (body.item.colliders if body.item != null else [])
	)
	if body.get_parent() == table:
		var inside := (
			absf(point.x) < DuelTabletopController.HALF.x
			and absf(point.z) < DuelTabletopController.HALF.z
		)
		if inside and not colliders.is_empty():
			var surface := DuelContactShadow.table_surface(
				point,
				DuelTabletopController.TOP,
				DuelTabletopController.START_LINE_Z,
				DuelTabletopController.RAMP_ANGLE,
				DuelTabletopController.RAMP_LENGTH,
			)
			DuelContactShadow.update_on_surface(
				shadow,
				colliders,
				body.transform,
				surface,
				DuelContactShadow.TABLE_OFFSET,
				0.0,
				10.0,
				0.65,
				Vector2(0.06, 0.05),
			)
		else:
			shadow.visible = false
		if body.item != null:
			var surf_y := DuelTabletopController.surface_y(point.z)
			var tilt := (
				-DuelTabletopController.RAMP_ANGLE
				if DuelTabletopController.is_on_ramp(point.z)
				else 0.0
			)
			var size := body.item.dimensions
			if body.item.id == _selected:
				var footprint := clampf(maxf(size.x, size.z) * 0.66, 0.11, 0.22) / 0.15
				var pulse := 1.0 + (0.07 if _selected_held else 0.04) * sin(_fx_clock * 6.5)
				_selection.position = Vector3(point.x, surf_y + 0.011, point.z)
				_selection.rotation = Vector3(tilt, 0.0, 0.0)
				_selection.scale = Vector3.ONE * (footprint * pulse)
			if body.item.id == _hovered and _hovered != _selected:
				var hover_scale := clampf(maxf(size.x, size.z) * 0.66, 0.11, 0.22) / 0.15
				_hover_ring.position = Vector3(point.x, surf_y + 0.009, point.z)
				_hover_ring.rotation = Vector3(tilt, 0.0, 0.0)
				_hover_ring.scale = Vector3.ONE * hover_scale
	else:
		if colliders.is_empty():
			shadow.visible = false
		else:
			DuelContactShadow.update_on_track(
				shadow,
				colliders,
				body.transform,
				DuelContactShadow.TRACK_OFFSET,
				0.65,
			)


func _disc(parent: Node3D, radius: float, color: Color) -> MeshInstance3D:
	var disk := CylinderMesh.new()
	disk.top_radius = radius
	disk.bottom_radius = radius
	disk.height = 0.001
	disk.radial_segments = 24
	var node := MeshInstance3D.new()
	node.mesh = disk
	node.material_override = _paint(color)
	parent.add_child(node)
	return node


func _ring(parent: Node3D, inner: float, outer: float, color: Color) -> MeshInstance3D:
	var ring := TorusMesh.new()
	ring.inner_radius = inner
	ring.outer_radius = outer
	ring.rings = 32
	ring.ring_segments = 6
	var node := MeshInstance3D.new()
	node.mesh = ring
	node.material_override = _paint(color)
	parent.add_child(node)
	return node


func _mark_number(rail: Node3D, center: float, index: int) -> void:
	var frame := DuelTrack.frame(DuelTrack.distance_at(index * DuelTrack.UNIT))
	frame.origin.x = center
	var number := Label3D.new()
	number.text = str(index)
	number.font = DuelVisuals.font("rubik", 700)
	number.font_size = 60
	number.outline_size = 8
	# 两位数印在主线前一格的中央，避开相邻短刻线。
	number.pixel_size = 0.00265
	number.transform = frame.translated_local(Vector3(0.39, 0.016, -0.5 * DuelTrack.UNIT))
	number.basis *= Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP)
	rail.add_child(number)


func _strip(
	rail: Node3D,
	x: float,
	width: float,
	bottom: float,
	top: float,
	paint: Material,
) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for vertex: Vector3 in DuelTrack.faces(width, bottom, top, RENDER_SEGMENTS):
		# 与计分使用同一个水平投影。弧长只决定网格采样，不参与刻度换算。
		surface.set_uv(Vector2(vertex.x / width, DuelTrack.score(vertex)))
		surface.add_vertex(vertex)
	surface.generate_normals()
	var strip := MeshInstance3D.new()
	strip.position.x = x
	strip.mesh = surface.commit()
	strip.material_override = paint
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
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.roughness = 1.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material
