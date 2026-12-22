extends GdUnitTestSuite


func test_visual_primitives_cover_motion_layout_and_shader_cache() -> void:
	assert_float(VisualPrimitives.pulse_scale(-1.0)).is_equal(1.0)
	assert_float(VisualPrimitives.pulse_scale(0.05)).is_greater(1.0)
	assert_float(VisualPrimitives.pulse_scale(0.05, true)).is_equal(1.0)
	var narrow := VisualPrimitives.layout(Vector2(360, 640), Vector4(0, 10, 0, 20))
	assert_bool(narrow.safe.encloses(narrow.column)).is_true()
	var wide := VisualPrimitives.layout(Vector2(1280, 720))
	assert_bool(wide.safe.encloses(wide.column)).is_true()
	var material := VisualPrimitives.toon_material(Color.WHITE)
	assert_object(material.shader).is_not_null()
	material.shader.code += "\n// cache sentinel"
	VisualPrimitives.clear_shader_cache()
	var second := VisualPrimitives.toon_material(Color.WHITE)
	assert_object(second.shader).is_not_null()
	assert_bool(second.shader.code.contains("cache sentinel")).is_false()


func test_toy_finishes_preserve_source_colors_and_only_mark_the_ball() -> void:
	var gloss: Array[float] = []
	var ids := ["piggy_bank", "penguin_tumbler", "rubber_ball", "soap", "hotdog", "nunchaku"]
	for id: String in ids:
		var model := auto_free(DuelItemModel.create(DuelItems.get_item(id))) as Node3D
		DuelVisuals.shade_model(model, id)
		var parts := DuelItemModel.meshes(model)
		assert_bool(parts.is_empty()).is_false()
		for mesh: MeshInstance3D in parts:
			var source := mesh.mesh.surface_get_material(0) as StandardMaterial3D
			var paint := mesh.get_active_material(0) as ShaderMaterial
			assert_object(paint).is_not_null()
			assert_that(paint.get_shader_parameter("tint")).is_equal(source.albedo_color)
			assert_object(paint.shader).is_same(DuelVisuals.TOY_SHADER)
			assert_bool(paint.get_shader_parameter("striped")).is_equal(id == "rubber_ball")
			if mesh == parts.front():
				gloss.append(paint.get_shader_parameter("gloss"))
	assert_float(gloss[0]).is_greater(gloss[1])
	assert_float(gloss[1]).is_greater(gloss[2])


func test_assembly_materials_keep_independent_colors_on_every_surface() -> void:
	for id: String in DuelItems.SAMPLE_IDS:
		var model := auto_free(DuelItemModel.create(DuelItems.get_item(id))) as Node3D
		DuelVisuals.shade_model(model, id)
		var columns: Dictionary[String, float] = { }
		for mesh: MeshInstance3D in DuelItemModel.meshes(model):
			for i: int in mesh.mesh.get_surface_count():
				var source := mesh.mesh.surface_get_material(i) as StandardMaterial3D
				var paint := mesh.get_active_material(i) as ShaderMaterial
				assert_object(paint.shader).is_same(DuelVisuals.TOY_SHADER)
				assert_that(paint.get_shader_parameter("tint")).is_equal(source.albedo_color)
				var strip: Vector3 = paint.get_shader_parameter("strip")
				assert_float(strip.x).is_between(0.001, 0.999)
				if columns.has(source.resource_name):
					assert_float(strip.x).is_equal(columns[source.resource_name])
				else:
					assert_bool(columns.values().has(strip.x)).is_false()
					columns[source.resource_name] = strip.x
		assert_int(columns.size()).is_equal(4)


func test_materials_keep_their_own_patterns_and_handle_colors() -> void:
	var handles: Dictionary[String, float] = { }
	for id: String in ["microphone", "plunger", "sponge", "poop_plush", "paper_ball", "soap"]:
		var item := DuelItems.get_item(id)
		var model := auto_free(DuelItemModel.create(item)) as Node3D
		DuelVisuals.shade_model(model, id)
		for mesh: MeshInstance3D in DuelItemModel.meshes(model):
			var surface := mesh.mesh.surface_get_material(0).resource_name
			var paint := mesh.get_active_material(0) as ShaderMaterial
			assert_object(paint.shader).is_same(DuelVisuals.TOY_SHADER)
			var strip: Vector3 = paint.get_shader_parameter("strip")
			if surface == "handle":
				handles[id] = strip.x
			if surface in ["handle", "rubber_cup", "paper", "soap", "sponge", "plush_pink"]:
				assert_float(strip.x).is_between(0.001, 0.999)
			var textured := (
				not item.texture_path.is_empty()
				and (item.texture_material.is_empty() or surface == item.texture_material)
			)
			if textured:
				assert_object(paint.get_shader_parameter("pattern")).is_same(
					load(item.texture_path)
				)
				assert_float(paint.get_shader_parameter("pattern_scale")).is_equal_approx(
					1.0 / item.tile_meters,
					0.001,
				)
			else:
				assert_object(paint.get_shader_parameter("pattern")).is_null()
	assert_float(handles.plunger).is_not_equal(handles.microphone)


func test_palette_uses_each_parts_height_and_preserves_eye_highlights() -> void:
	var item := DuelItems.get_item("penguin_tumbler")
	var model := auto_free(DuelItemModel.create(item)) as Node3D
	DuelVisuals.shade_model(model, item.id)
	var column := -1.0
	for part: String in ["beak", "base_rim", "highlights"]:
		var mesh := model.get_node(NodePath(part)) as MeshInstance3D
		var paint := mesh.get_active_material(0) as ShaderMaterial
		var strip: Vector3 = paint.get_shader_parameter("strip")
		if part == "highlights":
			assert_vector(strip).is_equal(Vector3.ZERO)
			continue
		assert_object(paint.get_shader_parameter("palette")).is_same(DuelVisuals.PALETTE)
		assert_float(strip.x).is_between(0.001, 0.999)
		if column > 0:
			assert_float(strip.x).is_equal(column)
		column = strip.x
		var box := mesh.mesh.get_aabb()
		assert_float((strip.y - box.end.y) * strip.z).is_equal_approx(0.0, 0.0001)
		assert_float((strip.y - box.position.y) * strip.z).is_equal_approx(1.0, 0.0001)


func test_lane_marks_follow_score_on_both_the_curve_and_straight() -> void:
	var arena := auto_free(DuelArena.new()) as DuelArena
	add_child(arena)
	var centers: Array[float] = []
	for mesh: MeshInstance3D in arena.find_children("*", "MeshInstance3D", true, false):
		var paint := mesh.material_override as ShaderMaterial
		if paint == null or paint.shader != DuelArena.TRACK_PAINT:
			continue
		centers.append(mesh.position.x)
		var lane := DuelTrack.CENTERS.find(mesh.position.x)
		assert_int(lane).is_not_equal(-1)
		var accent := DuelVisuals.SKY if lane == 0 else DuelVisuals.ORANGE
		assert_that(paint.get_shader_parameter("accent")).is_equal(accent)
		assert_float(paint.get_shader_parameter("finish")).is_equal(DuelTrack.FINISH_CELLS)
		assert_float(paint.get_shader_parameter("interval")).is_equal(5.0)
		var arrays := mesh.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		assert_int(uv.size()).is_equal(vertices.size())
		var max_error := 0.0
		var cells := Vector2(INF, -INF)
		for i: int in vertices.size():
			max_error = maxf(max_error, absf(uv[i].y - DuelTrack.score(vertices[i])))
			cells.x = minf(cells.x, uv[i].y)
			cells.y = maxf(cells.y, uv[i].y)
		assert_float(max_error).is_less(0.0001)
		assert_vector(cells).is_equal(Vector2(0.0, DuelTrack.FINISH_CELLS))
	assert_array(centers).contains_exactly_in_any_order(DuelTrack.CENTERS)


func test_zero_uv_scale_is_safe_and_missing_font_falls_back() -> void:
	var mesh := MeshInstance3D.new()
	auto_free(mesh)
	var box := BoxMesh.new()
	var source := StandardMaterial3D.new()
	source.uv1_scale = Vector3.ZERO
	box.material = source
	mesh.mesh = box
	VisualPrimitives.shade_meshes([mesh], [72, 150, 214, 255])
	assert_object(mesh.get_active_material(0)).is_not_null()
	var fallback := VisualPrimitives.woff2_font_variation(
		"res://missing-fonts",
		"rubik",
		500,
		SystemFont.new(),
	)
	assert_object(fallback).is_null()
	assert_object(VisualPrimitives.cjk_ui_font("res://missing-font.ttf", 500)).is_not_null()


func test_unknown_emotion_uses_calm_atlas_region() -> void:
	var calm := DuelVisuals.avatar(false, "calm", 64)
	auto_free(calm)
	var unknown := DuelVisuals.avatar(false, "missing", 64)
	auto_free(unknown)
	assert_int(calm.get_child_count()).is_equal(2)
	assert_int(unknown.get_child_count()).is_equal(2)
	assert_bool(
		((calm.get_child(1) as TextureRect).texture as AtlasTexture).region
		== ((unknown.get_child(1) as TextureRect).texture as AtlasTexture).region
	).is_true()
