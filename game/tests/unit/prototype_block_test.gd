extends GdUnitTestSuite

const MODEL_PATH: String = "res://shared/models/prototype_block.glb"
const GROUND_TOLERANCE: float = 0.0001
const PART_NAMES: Array[String] = ["base", "top_cap"]


func test_prototype_block_parts_have_materials_and_uvs() -> void:
	var scene := load(MODEL_PATH) as PackedScene
	assert_object(scene).is_not_null()
	if scene == null:
		return

	var root := auto_free(scene.instantiate()) as Node3D
	assert_object(root).is_not_null()
	if root == null:
		return

	for part_name: String in PART_NAMES:
		var part := root.find_child(part_name, true, false) as MeshInstance3D
		assert_object(part).is_not_null()
		if part == null:
			continue
		var material := part.mesh.surface_get_material(0) as StandardMaterial3D
		assert_object(material).is_not_null()
		var surfaces: Array = part.mesh.surface_get_arrays(0)
		assert_int(surfaces.size()).is_equal(Mesh.ARRAY_MAX)
		assert_bool(surfaces[Mesh.ARRAY_TEX_UV] != null).is_true()


func test_prototype_block_base_sits_on_ground() -> void:
	var scene := load(MODEL_PATH) as PackedScene
	assert_object(scene).is_not_null()
	if scene == null:
		return

	var root := auto_free(scene.instantiate()) as Node3D
	assert_object(root).is_not_null()
	if root == null:
		return

	var base := root.find_child("base", true, false) as MeshInstance3D
	assert_object(base).is_not_null()
	if base == null:
		return
	var top_cap := root.find_child("top_cap", true, false) as MeshInstance3D
	assert_object(top_cap).is_not_null()
	if top_cap == null:
		return

	assert_float(base.get_aabb().position.y).is_equal_approx(0.0, GROUND_TOLERANCE)
	assert_float(top_cap.get_aabb().position.y).is_equal_approx(
		base.get_aabb().end.y,
		GROUND_TOLERANCE,
	)
