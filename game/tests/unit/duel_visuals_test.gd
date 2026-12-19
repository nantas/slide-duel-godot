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
