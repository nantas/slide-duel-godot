extends GdUnitTestSuite

# 原型 65a772d 的实战姿态，依次取三个比例、四元数 xyzw、初始角速度 xyz。
# 每分量乘 10000 后取整，用逗号连接全部 16 组后取 SHA-256。
const RELEASES := {
	"sponge": "4a0709ea685da86ad899e52867885ed39e18d498e60e169c7f2415a4b5776648",
	"stapler": "686d72c93300339f1935bea428a4f30ff746518250338e5807ee9a1d15fe51e7",
	"balloon": "71507d2d46e1f44722c655bb78ce5ff8454397d3f55ce1669d0e7d02d9e6069f",
	"mug": "c99162a11e32ddb59b36e47119ca036087c7f5e7f3b510f31d62ecb69d7d3b80",
	"soap": "76c4f70b899fc3aef9af606257f71f0daad49eb534145c89f321f049e2a6d30b",
	"rubber_ball": "382b42577738662434c4a232a1df6ff30d353853ab07692d3e3282419e9e5f73",
	"paper_ball": "55a732a3e8f0d043273ba4475f074b9564058168c64c5c65325a8bad73d7e980",
	"book": "8f7fe63e6c9a0627fd80f35d04467e8aa98f30e28e44e1c9e53eb813e9e63ce1",
}


func test_all_releases_match_prototype() -> void:
	var pool := DuelItems.validated_fixture_ids()
	assert_int(pool.size()).is_equal(8)
	for id: String in RELEASES:
		assert_int(pool[id].size()).is_equal(16)
		var values := PackedStringArray()
		for index: int in 16:
			var key := "%s_gp_%d" % [id, index + 1]
			assert_str(pool[id][index]).is_equal(key)
			var fixture := DuelItems.gameplay_fixture(id, key)
			assert_str(fixture.id).is_equal(key)
			assert_bool(fixture.validated).is_true()
			var q := fixture.quaternion
			var spin := fixture.initial_angvel
			for value: float in [
				fixture.s_ratio,
				fixture.lateral_ratio,
				fixture.lift_ratio,
				q.x,
				q.y,
				q.z,
				q.w,
				spin.x,
				spin.y,
				spin.z,
			]:
				values.append(str(roundi(value * 10000.0)))
		assert_str(",".join(values).sha256_text()).is_equal(RELEASES[id])


func test_baseline_is_separate_and_foreign_or_unknown_releases_are_rejected() -> void:
	var pool := DuelItems.validated_fixture_ids()
	pool["book"].clear()
	assert_int(DuelItems.validated_fixture_ids()["book"].size()).is_equal(16)
	for id: String in RELEASES:
		var baseline := DuelItems.baseline_fixture(id)
		assert_float(baseline.s_ratio).is_equal(0.5)
		assert_vector(baseline.initial_angvel).is_equal(Vector3.ZERO)
		assert_bool(baseline.quaternion == Quaternion.IDENTITY).is_true()
		assert_object(DuelItems.gameplay_fixture(id, baseline.id)).is_null()
	for key: String in ["book_gp_1", "mug_gp_0", "mug_gp_17", "mug_gp_01", ""]:
		assert_object(DuelItems.gameplay_fixture("mug", key)).is_null()
	assert_object(DuelItems.gameplay_fixture("unknown", "unknown_gp_1")).is_null()


func test_units_origins_mass_centers_and_parts() -> void:
	var reference := {
		"sponge": [Vector3(220, 90, 150), Vector3(0, -8, 0), 1],
		"stapler": [Vector3(90, 110, 280), Vector3(0, -16, 20), 2],
		"balloon": [Vector3(330, 360, 330), Vector3(0, -22.5, 0), 1],
		"mug": [Vector3(245, 189, 171), Vector3(14.4, -21.6, 0), 4],
		"soap": [Vector3(187, 70.4, 127.6), Vector3(0, -4.4, 0), 1],
		"rubber_ball": [Vector3.ONE * 163.2, Vector3.ZERO, 1],
		"paper_ball": [Vector3(174.8, 165.6, 170.2), Vector3(6.9, -4.6, 4.6), 2],
		"book": [Vector3(240, 48, 336), Vector3(0, -3.2, 0), 1],
	}
	for id: String in reference:
		var item := DuelItems.get_item(id)
		assert_str(item.id).is_equal(id)
		assert_bool((item.dimensions * 1000).is_equal_approx(reference[id][0])).is_true()
		assert_bool((item.center_of_mass * 1000).is_equal_approx(reference[id][1])).is_true()
		assert_int(item.colliders.size()).is_equal(reference[id][2])
		assert_vector(item.scoring_anchor).is_equal(Vector3.ZERO)
		assert_bool(item.collision_bounds().has_point(item.center_of_mass)).is_true()
	var mug := DuelItems.get_item("mug")
	assert_str(mug.colliders[0].shape).is_equal("cylinder")
	assert_float(mug.collision_bounds().get_center().x).is_equal_approx(0.0369, 0.00001)
	assert_vector(DuelItems.get_item("paper_ball").colliders[1].rotation).is_equal(
		Vector3(0.45, 0.55, 0.3)
	)


func test_model_import_and_missing_references_use_the_same_loader() -> void:
	var item := DuelItems.get_item("book")
	item.model_path = "res://shared/models/prototype_block.glb"
	var model := auto_free(DuelItemModel.create(item)) as Node3D
	assert_int(DuelItemModel.meshes(model).size()).is_equal(2)
	assert_bool(DuelItemModel.bounds(model).has_volume()).is_true()
	item.texture_path = "res://assets/missing_pores.png"
	assert_str(DuelItemModel.missing_reference(item)).is_equal(item.texture_path)
	assert_object(DuelItemModel.create(item)).is_null()
	item.model_path = "res://assets/missing_model.glb"
	assert_str(DuelItemModel.missing_reference(item)).is_equal(item.model_path)
	assert_object(DuelItemModel.create(item)).is_null()


func test_nested_transform_displacement_and_wrong_orientation_are_detected() -> void:
	var item := DuelItems.get_item("stapler")
	var root := auto_free(Node3D.new()) as Node3D
	var pivot := Node3D.new()
	root.add_child(pivot)
	pivot.rotation.y = PI / 2.0
	var part := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.28, 0.11, 0.09)
	part.mesh = mesh
	pivot.add_child(part)
	assert_str(DuelItemModel.alignment_error(item, DuelItemModel.bounds(root))).is_empty()
	part.position.z = 0.007
	assert_str(DuelItemModel.alignment_error(item, DuelItemModel.bounds(root))).contains("中心错位")
	pivot.rotation = Vector3.ZERO
	assert_str(DuelItemModel.alignment_error(item, DuelItemModel.bounds(root))).contains("尺寸不符")
