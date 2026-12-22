extends Control

const UI := preload("res://systems/presentation/duel_visuals.gd")
const GROUPS := [
	["piggy_bank", "penguin_tumbler", "rubber_ball"],
	["mug", "microphone", "book"],
	["stapler", "balloon"],
	["paper_ball", "plunger"],
	["soap", "sponge", "poop_plush"],
	["hotdog", "nunchaku"],
]
const MODES := ["solo", "group", "table", "slide"]
const DEFAULT_ANGLE := Vector2(0.27, -0.40)
const ITEMS_STAGE := preload("res://playtests/items_stage.gd")

var item_id := "piggy_bank"
var mode := "solo"
var pixel := false
var dark := false
var spinning := false
var arena := StudioArena.new()
var pixels := DuelPixelViewport.new()
var _rig := DuelCameraRig.new()
var _ramp_hint := preload("res://systems/presentation/duel_ramp_hint.gd").new()
var _angle := DEFAULT_ANGLE
var _roll := 0.0
var _shadows: Array[Rect2] = []
var _backdrop := GradientTexture2D.new()
var _contact := GradientTexture2D.new()

@onready var display: Node3D = $Display


func _ready() -> void:
	add_child(arena)
	_backdrop.gradient = Gradient.new()
	_backdrop.fill = GradientTexture2D.FILL_RADIAL
	_backdrop.fill_from = Vector2(0.5, 0.5)
	_backdrop.fill_to = Vector2(1.0, 1.0)
	_contact.width = 128
	_contact.height = 64
	_contact.gradient = Gradient.new()
	_contact.gradient.set_color(0, Color(UI.INK, 0.52))
	_contact.gradient.set_color(1, Color(UI.INK, 0.0))
	_contact.gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	_contact.fill = GradientTexture2D.FILL_RADIAL
	_contact.fill_from = Vector2(0.5, 0.5)
	_contact.fill_to = Vector2(1.0, 0.5)
	add_child(_rig)
	add_child(pixels)
	pixels.add_child(_ramp_hint)
	pixels.enable_transparent_background(DuelPixelViewport.PLAYER)
	resized.connect(frame_shot)


func _process(delta: float) -> void:
	if mode == "solo" and spinning:
		if item_id == "plunger":
			_roll += delta * 1.6
		else:
			_angle.y += delta * 0.85
		_turn()
		if item_id == "nunchaku":
			frame_shot()
	elif mode == "slide" and arena.race.state == DuelRace.State.RUNNING:
		_follow()


func _gui_input(event: InputEvent) -> void:
	if mode != "solo":
		return
	var drag := ITEMS_STAGE.drag_delta(event)
	if drag != Vector2.ZERO:
		spinning = false
		_angle += Vector2(drag.y, drag.x) * (TAU / size.x)
		_turn()
		if item_id in ["plunger", "nunchaku"]:
			frame_shot()


func _draw() -> void:
	var span := minf(size.x, size.y)
	var center := size * 0.5
	var bg := Color("21325a") if dark else Color("bce6f4")
	var light := Color("465b91") if dark else Color("fff9e7")
	_backdrop.gradient.colors = PackedColorArray([light, bg])
	draw_texture_rect(_backdrop, Rect2(Vector2.ZERO, size), false)
	if mode not in ["solo", "group"]:
		return
	# 画幅四角和低矮的转盘留在玩具后面，底边不占用检查轮廓的空间。
	for x: float in [-1.0, 1.0]:
		for y: float in [-1.0, 1.0]:
			var corner := center + Vector2(x, y) * (center - Vector2.ONE * 18)
			var points := PackedVector2Array(
				[corner - Vector2(x * 14, 0), corner, corner - Vector2(0, y * 14)]
			)
			draw_polyline(points, Color(UI.IVORY if dark else UI.LINE, 0.50), 2.5, true)
	var deck := center + Vector2.DOWN * span * (0.17 if mode == "group" else 0.238)
	# 保持横向像素单位，避免抗锯齿的 1 像素过渡被放大成整圈模糊。
	var squash := Vector2(1.0, 0.48 if mode == "group" else 0.29)
	var radius := span * 0.46
	draw_set_transform(deck + Vector2.DOWN * 13, 0, squash)
	draw_circle(Vector2.ZERO, radius, UI.BLUE_LIP, true, -1, true)
	draw_set_transform(deck + Vector2.DOWN * 7, 0, squash)
	draw_circle(Vector2.ZERO, radius, UI.YELLOW, true, -1, true)
	draw_set_transform(deck, 0, squash)
	draw_circle(Vector2.ZERO, radius, UI.LINE if dark else Color.WHITE, true, -1, true)
	draw_circle(
		Vector2.ZERO,
		radius * 0.94,
		Color("3f5386") if dark else Color("e0f0fa"),
		true,
		-1,
		true,
	)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	for shadow: Rect2 in _shadows:
		draw_texture_rect(_contact, Rect2(shadow.position - shadow.size, shadow.size * 2.0), false)


func group_index() -> int:
	for i: int in GROUPS.size():
		if item_id in GROUPS[i]:
			return i
	return 0


func lineup() -> Array:
	return GROUPS[group_index()]


func reset() -> void:
	spinning = false
	_roll = 0.0
	match item_id:
		"book":
			_angle = Vector2(1.04, -0.39)
		"hotdog":
			_angle = Vector2(0.62, -0.42)
		"nunchaku":
			_angle = Vector2(0.14, -0.35)
		"plunger":
			_angle = Vector2(0.27, 0.42)
		"stapler":
			_angle = Vector2(0.39, -0.99)
		"soap", "sponge":
			_angle = Vector2(0.56, -0.46)
		"poop_plush":
			_angle = Vector2(0.12, -0.22)
		_:
			_angle = DEFAULT_ANGLE
	arena.hide_table()
	arena.show_menu()
	for model: Node3D in display.get_children():
		model.free()
	arena.visible = mode in ["table", "slide"]
	match mode:
		"solo":
			display.add_child(arena.create_item_model(DuelItems.get_item(item_id)))
			_turn()
		"group":
			for id: String in lineup():
				display.add_child(arena.create_item_model(DuelItems.get_item(id)))
		"table":
			var items := PackedStringArray(lineup())
			arena.show_table(
				{ "attempt": 1, "initial_pool": items, "player_remaining": items, "history": [] }
			)
			arena.select(item_id)
		"slide":
			var race := arena.race
			var pose := DuelItems.baseline_fixture(item_id)
			if item_id == "hotdog":
				pose = DuelItems.sample_fixture(item_id, "hotdog_cradled")
			elif item_id == "plunger":
				# 沿用自然落下的起点，让吸盘与柄尾横跨赛道。
				pose = DuelItems.Fixture.new("plunger_side")
				pose.quaternion = Quaternion(Vector3.BACK, PI * 0.5)
			if race.prepare_single(item_id, pose):
				arena.show_launch({ "player_item": item_id })
				if race.release():
					arena.start_race()
	frame_shot()


func frame_shot() -> void:
	if not is_node_ready() or size.x < 2 or size.y < 2:
		return
	if mode in ["solo", "group"] and display.get_child_count() == 0:
		return
	_shadows.clear()
	queue_redraw()
	var camera := pixels.cameras[0]
	pixels.position = Vector2.ZERO
	pixels.size = size
	var scale_factor := 2 if pixel else 1
	if mode == "table":
		# 用完整手机视口计算正式选物机位，再裁掉 HUD 占位，保持物品的屏幕尺寸。
		pixels.size = get_parent_control().size
		_rig.update(
			pixels,
			{ "phase": DuelMatch.Phase.TABLETOP, "round_number": 1 },
			0,
			[],
			null,
			scale_factor,
		)
		var center := DuelCameraRig.TABLE + Vector3.BACK * 0.22
		pixels.position.y = roundf(
			size.y * 0.5 - camera.unproject_position(center).y * pixels.pixel_scale
		)
		var reduced := (
			OS.has_feature("web")
			and bool(
				JavaScriptBridge.eval("matchMedia('(prefers-reduced-motion: reduce)').matches")
			)
		)
		_ramp_hint.present(pixels, arena.table, reduced)
		return
	_ramp_hint.hide()
	pixels.configure(false, scale_factor)
	if mode == "slide":
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.set_perspective(43.0, 0.01, 100)
		_follow()
		return
	camera.transform = Transform3D(Basis.IDENTITY, Vector3.BACK)
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	var span := minf(size.x, size.y)
	if mode == "solo":
		var dims := DuelItems.get_item(item_id).dimensions
		var scale_px := span * 0.65 / dims[dims.max_axis_index()]
		camera.set_orthogonal(size.x / scale_px, 0.01, 5)
		var offset_y := 0.04 if item_id in ["stapler", "soap", "sponge", "hotdog"] else -0.04
		if item_id == "plunger":
			offset_y = 0.095
		_place(0, Vector2(0, offset_y), scale_px)
	else:
		var group := group_index()
		var scale_px: float = span / [0.64, 0.82, 0.82, 0.64, 0.71, 0.55][group]
		camera.set_orthogonal(size.x / scale_px, 0.01, 5)
		match group:
			0:
				_place(0, Vector2(-0.20, -0.06), scale_px, 0.36)
				_place(1, Vector2(0.20, -0.12), scale_px, -0.33)
				_place(2, Vector2(0.025, 0.195), scale_px, -0.38)
			1:
				_place(0, Vector2(-0.21, -0.08), scale_px, -0.38)
				_place(1, Vector2(0.24, -0.15), scale_px, 0.0)
				_place(2, Vector2(0.04, 0.16), scale_px, -0.32, 0.72)
			2:
				_place(0, Vector2(-0.22, 0.10), scale_px, -1.06, 0.40)
				_place(1, Vector2(0.19, -0.09), scale_px, -0.38)
			3:
				_place(0, Vector2(0.12, -0.085), scale_px, -0.44)
				_place(1, Vector2(0.0, 0.145), scale_px, 0.32, 0.24)
			4:
				_place(0, Vector2(-0.21, -0.045), scale_px, 0.36, 0.59)
				_place(1, Vector2(0.21, -0.06), scale_px, -0.35, 0.49)
				_place(2, Vector2(0.0, 0.17), scale_px, -0.20, 0.12)
			5:
				_place(0, Vector2(-0.23, 0.10), scale_px, -0.48, 0.58)
				_place(1, Vector2(0.19, -0.12), scale_px, -0.29, 0.14)


func _turn() -> void:
	var model := display.get_child(0) as Node3D
	model.basis = Basis(Vector3.RIGHT, _angle.x) * Basis(Vector3.UP, _angle.y)
	if item_id == "plunger":
		model.basis *= Basis(Vector3.BACK, UI.PLUNGER_SIDE) * Basis(Vector3.UP, _roll)


func _place(index: int, offset: Vector2, scale_px: float, yaw := 0.0, pitch := 0.26) -> void:
	var model := display.get_child(index) as Node3D
	var id: String = lineup()[index] if mode == "group" else item_id
	var dims := DuelItems.get_item(id).dimensions
	var center := offset * minf(size.x, size.y)
	model.position = Vector3(center.x / scale_px, -center.y / scale_px, 0)
	if mode == "group":
		model.rotation = Vector3(pitch, yaw, 0)
		if id == "plunger":
			model.basis *= Basis(Vector3.BACK, UI.PLUNGER_SIDE)
		if index == 2:
			model.position.z = 0.22
	var floor_center := size * 0.5 + center
	if id == "plunger":
		# 只在吸盘外缘和圆柄尾端接地处画影子。
		for end: Vector2 in [Vector2(-0.193, 0.095), Vector2(0.188, 0.022)]:
			var point := model.basis.y * end.x
			var contact := Vector2(point.x, -point.y + end.y) * scale_px
			_shadows.append(Rect2(floor_center + contact, Vector2(1.15, 0.28) * end.y * scale_px))
		return
	if id == "nunchaku":
		for origin: Vector3 in DuelItems.STICK_ORIGINS:
			var point := model.basis * (origin + Vector3.DOWN * 0.134)
			var contact := Vector2(point.x, -point.y) * scale_px
			_shadows.append(Rect2(floor_center + contact, Vector2(0.05, 0.012) * scale_px))
		return
	var width := dims.x
	var drop := dims.y * 0.48
	# 扁平物品按摆放角度投影。气球只在扎口下留一小片影子。
	if id in ["stapler", "book", "soap", "sponge", "hotdog"]:
		var projected := Transform3D(model.basis, Vector3.ZERO) * AABB(-dims * 0.5, dims)
		width = projected.size.x * 0.86
		drop = projected.size.y * 0.42
	elif id == "balloon":
		width *= 0.58
	var feet := floor_center + Vector2.DOWN * drop * scale_px
	_shadows.append(Rect2(feet, Vector2(0.51, 0.11) * width * scale_px))


func _follow() -> void:
	if arena.race.state in [DuelRace.State.EMPTY, DuelRace.State.ABORTED]:
		return
	var body := arena.race.lane_body(0)
	var center := body.global_position
	var spread := 0.0
	if item_id in DuelItems.SAMPLE_IDS:
		var other := arena.race.lane_body(0, 1)
		if other != null:
			spread = center.distance_to(other.global_position)
			center = center.lerp(other.global_position, 0.5)
	var surface := DuelTrack.frame(DuelTrack.distance_at(center.z)).origin
	var lift := maxf(0.0, center.y - surface.y - body.item.dimensions.y * 0.5)
	# 弧段为落点留出下半幅，转入直道再推近，避免每次弹跳都跟着变焦。
	var ramp := 1.0 - smoothstep(DuelTrack.FLAT_Z - 0.55, DuelTrack.FLAT_Z + 1.1, center.z)
	var back := Vector3(-0.90, 0.55 + 0.15 * ramp, 0.25 + 0.12 * ramp).normalized()
	if item_id == "plunger":
		back = Vector3(-0.48, 0.72, 0.85).normalized()
	var lead := clampf(body.linear_velocity.z * 0.05, -0.10, 0.125)
	var aim := center + Vector3(0, -0.42 * lift, lead)
	var distance := maxf(1.05 + 0.80 * ramp, 0.8 + lift)
	if item_id in DuelItems.SAMPLE_IDS:
		# 用两个刚体的中点取景，按分离距离给两端留出余量。
		var margin := 0.32 if item_id == "hotdog" else 0.48
		distance = maxf((spread + margin) * 1.48, 0.57 + 0.48 * ramp + lift)
		aim = center + Vector3(0, -0.20 * lift, lead * 0.45)
	distance *= maxf(1.0, size.aspect())
	pixels.cameras[0].look_at_from_position(aim + back * distance, aim)


class StudioArena extends DuelArena:
	enum Finish {
		GRADIENT,
		ORIGINAL,
		PLAIN,
	}

	var finish := Finish.GRADIENT
	var _items: Dictionary[MeshInstance3D, String] = { }
	var _sources: Dictionary[MeshInstance3D, Array] = { }


	func _ready() -> void:
		super._ready()
		# 按 B 切换的明暗背景由摄影棚画布提供。
		_backdrop.hide()


	func _shade_item(model: Node3D, id: String) -> void:
		# 装配后模型根节点会被释放。按实际挂到刚体上的网格保存各表面材质。
		for mesh: MeshInstance3D in DuelItemModel.meshes(model):
			if mesh.name == &"chain_link":
				continue
			_items[mesh] = id
			_sources[mesh] = []
			for i: int in mesh.mesh.get_surface_count():
				_sources[mesh].append(mesh.get_surface_override_material(i))
			mesh.tree_exiting.connect(_forget.bind(mesh), CONNECT_ONE_SHOT)
		_shade(model, id)


	func start_race() -> void:
		super.start_race()
		# 摄影棚从侧面贴身跟拍，出发盒的近侧立柱会横穿玩具。
		_doors.hide()


	func switch_material() -> void:
		finish = (finish + 1) % Finish.size() as Finish
		for mesh: MeshInstance3D in _items:
			for i: int in _sources[mesh].size():
				mesh.set_surface_override_material(i, _sources[mesh][i])
			_shade(mesh, _items[mesh])
		# 链节模板在装配时被七个实例替换。切换材质不重建链条或刚体。
		for node: Node in get_parent().find_children("*", "MultiMeshInstance3D", true, false):
			var chain := node as DuelJointVisual
			if chain == null:
				continue
			var link := chain.multimesh.mesh
			var source := link.surface_get_material(0) as StandardMaterial3D
			if finish == Finish.ORIGINAL:
				chain.material_override = DuelVisuals.toon_material(source.albedo_color)
			else:
				chain.material_override = DuelVisuals.toy_material(
					link,
					0,
					"nunchaku",
					source,
					finish == Finish.GRADIENT,
					{ },
				)


	func _shade(model: Node3D, id: String) -> void:
		if finish == Finish.ORIGINAL:
			VisualPrimitives.shade_meshes(DuelItemModel.meshes(model), DuelVisuals.TOON_LUT)
		else:
			DuelVisuals.shade_model(model, id, finish == Finish.GRADIENT)


	func _forget(mesh: MeshInstance3D) -> void:
		_items.erase(mesh)
		_sources.erase(mesh)
