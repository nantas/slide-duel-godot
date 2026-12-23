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


func test_shaped_contact_shadow_covers_all_items_surfaces_and_isolation() -> void:
	# 1. 桌底影保留 part_count == 0 兼容模式。
	var tray_shadow := auto_free(DuelVisuals.contact_shadow(1.0)) as MeshInstance3D
	var tray_paint := tray_shadow.material_override as ShaderMaterial
	assert_int(int(tray_paint.get_shader_parameter("part_count"))).is_equal(0)

	# 2. 全部 15 件物品均可生成多部件或单部件随形阴影。
	var all_ids := DuelItems.DISPLAY_IDS + DuelItems.SAMPLE_IDS
	assert_int(all_ids.size()).is_equal(15)
	for id: String in all_ids:
		var item := DuelItems.get_item(id)
		var shadow := auto_free(DuelContactShadow.create()) as MeshInstance3D
		var visible := DuelContactShadow.update_on_surface(
			shadow,
			item.colliders,
			Transform3D(Basis.IDENTITY, Vector3(0.0, item.dimensions.y * 0.5, 0.0)),
			Transform3D.IDENTITY,
		)
		assert_bool(visible).is_true()
		var paint := shadow.material_override as ShaderMaterial
		assert_int(int(paint.get_shader_parameter("part_count"))).is_greater_equal(1)

	# 3. 扁盒旋转时保留方向与方角，球体保持圆形，同 ID 实例互不串姿态。
	var book := DuelItems.get_item("book")
	var book_a := auto_free(DuelContactShadow.create()) as MeshInstance3D
	var book_b := auto_free(DuelContactShadow.create()) as MeshInstance3D
	DuelContactShadow.update_on_surface(
		book_a,
		book.colliders,
		Transform3D(Basis.IDENTITY, Vector3(0.0, 0.024, 0.0)),
		Transform3D.IDENTITY,
	)
	DuelContactShadow.update_on_surface(
		book_b,
		book.colliders,
		Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0.0, 0.024, 0.0)),
		Transform3D.IDENTITY,
	)
	var axes_a: PackedVector4Array = (
		book_a.material_override as ShaderMaterial
	) \
			.get_shader_parameter("part_axes")
	var axes_b: PackedVector4Array = (
		book_b.material_override as ShaderMaterial
	) \
			.get_shader_parameter("part_axes")
	var bounds_a: PackedVector4Array = (
		book_a.material_override as ShaderMaterial
	) \
			.get_shader_parameter("part_bounds")
	assert_float(absf(Vector2(axes_a[0].x, axes_a[0].y).dot(Vector2(axes_b[0].x, axes_b[0].y)))) \
			.is_less(0.8)
	assert_float(axes_a[0].z).is_less(minf(bounds_a[0].z, bounds_a[0].w) * 0.5)

	var ball := DuelItems.get_item("rubber_ball")
	var ball_shadow := auto_free(DuelContactShadow.create()) as MeshInstance3D
	DuelContactShadow.update_on_surface(
		ball_shadow,
		ball.colliders,
		Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0816, 0.0)),
		Transform3D.IDENTITY,
	)
	var ball_bounds: PackedVector4Array = (
		ball_shadow.material_override as ShaderMaterial
	) \
			.get_shader_parameter("part_bounds")
	var ball_axes: PackedVector4Array = (
		ball_shadow.material_override as ShaderMaterial
	) \
			.get_shader_parameter("part_axes")
	assert_float(ball_bounds[0].z).is_equal_approx(ball_bounds[0].w, 0.001)
	assert_float(ball_axes[0].z).is_equal_approx(ball_bounds[0].z, 0.001)

	# 4. 赛道高坡用圆弧径向最近点投影（而非同 z 垂直投影），桌面斜坡用斜面法向投影。
	var high_point := Vector3(DuelTrack.CENTERS[0], -0.45, 0.25)
	var radial := DuelContactShadow.track_surface(high_point)
	var radial_frame: Transform3D = radial.frame
	var vertical_frame := DuelTrack.frame(DuelTrack.distance_at(high_point.z))
	vertical_frame.origin.x = high_point.x
	assert_float(high_point.distance_to(radial_frame.origin)).is_less(
		high_point.distance_to(vertical_frame.origin)
	)
	assert_float(float(radial.curvature)).is_greater(0.0)

	var ramp_point := Vector3(0.0, DuelTabletopController.TOP + 0.10, -0.35)
	var ramp_surface := DuelContactShadow.table_surface(
		ramp_point,
		DuelTabletopController.TOP,
		DuelTabletopController.START_LINE_Z,
		DuelTabletopController.RAMP_ANGLE,
		DuelTabletopController.RAMP_LENGTH,
	)
	assert_float(ramp_surface.basis.y.dot(DuelTabletopController.surface_normal(-0.35))) \
			.is_greater(0.999)
	assert_float((ramp_point - ramp_surface.origin).dot(ramp_surface.basis.z)).is_equal_approx(
		0.0,
		0.001,
	)

	# 5. 多体装配（热狗/双截棍）即使 body.item 为空也按 assembly.part.colliders 生成独立阴影。
	var arena := auto_free(DuelArena.new()) as DuelArena
	add_child(arena)
	for sample_id: String in ["hotdog", "nunchaku"]:
		var spec := DuelAssembly.spec_for(DuelItems.get_item(sample_id))
		var launch := DuelAssembly.synthetic_launch(spec, 0)
		arena.race.clear()
		assert_bool(arena.race.prepare_assemblies([spec], [launch])).is_true()
		arena.show_assemblies([spec])
		assert_bool(arena.race.release()).is_true()
		arena.start_race()
		for body: DuelBody in arena.race.lane_bodies(0):
			assert_object(body.item).is_null()
		await get_tree().process_frame
		var shadows: Array[MeshInstance3D] = []
		for child: Node in arena.get_children():
			if child is MeshInstance3D:
				var mesh := child as MeshInstance3D
				var mat := mesh.material_override as ShaderMaterial
				if mat != null and mat.shader == DuelVisuals.SHADOW_SHADER:
					shadows.append(mesh)
		assert_int(shadows.size()).is_equal(2)
		for shadow: MeshInstance3D in shadows:
			var paint := shadow.material_override as ShaderMaterial
			assert_int(int(paint.get_shader_parameter("part_count"))).is_greater_equal(1)
			assert_int(shadow.layers).is_equal(DuelCameraRig.PLAYER_LAYER)
