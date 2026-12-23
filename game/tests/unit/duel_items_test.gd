extends GdUnitTestSuite

# 原型 3973f50 的实战姿态，依次取三个比例、四元数 xyzw、初始角速度 xyz。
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
	"microphone": "88be2458b858259343e94e7454f7a3f5b8002be7f279c5dbd31ddacef56eda33",
	"plunger": "1421133d4141422ac5daec6945e23d7a20277c679702d71c0f4de2a41b75ec89",
	"penguin_tumbler": "aaeff5ab840c744167d1b329d65abc648cc5766158b4f738e945460db3db9ae0",
	"piggy_bank": "5236a25367fd5bf88c1e57c62f298cc7e892f11ca069f88be5bedd3f15ee9582",
	"poop_plush": "3f9befe7a96ee3b9e09693533bf554d93f6af83eec0c121d7149e56c47781103",
}


func test_hotdog_is_a_separate_sample_with_named_poses_only() -> void:
	assert_bool("hotdog" in DuelItems.SAMPLE_IDS).is_true()
	assert_bool(DuelItems.can_display("hotdog")).is_true()
	assert_bool(DuelItems.can_simulate("hotdog")).is_true()
	for ids: Array in [
		DuelItems.IDS,
		DuelItems.DISPLAY_IDS,
		DuelItems.SIMULATION_IDS,
		DuelItems.PLAYABLE_IDS,
		DuelItems.PHYSICS_CONFIRMED_IDS,
	]:
		assert_bool("hotdog" in ids).is_false()
	assert_bool(DuelPool.TIERS.has("hotdog")).is_false()
	assert_bool(DuelSounds.TIMBRES.has("hotdog")).is_true()
	assert_object(DuelItems.baseline_fixture("hotdog")).is_not_null()
	assert_object(DuelItems.gameplay_fixture("hotdog", "hotdog_gp_1")).is_null()
	assert_object(DuelItems.sample_fixture("hotdog", "hotdog_cradled")).is_not_null()
	assert_object(DuelItems.sample_fixture("hotdog", "hotdog_gp_1")).is_null()


func test_hotdog_import_matches_manifest_and_reports_invalid_parts() -> void:
	var item := DuelItems.get_item("hotdog")
	var manifest: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://assets/duel_assets.json")
	)
	var asset: Dictionary = manifest.blender_models.hotdog
	assert_str(item.model_path).is_equal("res://" + asset.target)
	assert_str(FileAccess.get_sha256(item.model_path)).is_equal(asset.sha256)
	assert_vector(item.dimensions).is_equal(_vector(asset.dimensions))
	assert_vector(item.scoring_anchor).is_equal(_vector(asset.anchor))
	var model := auto_free(DuelItemModel.create(item)) as Node3D
	assert_str(DuelItemModel.assembly_error(item, model)).is_empty()
	var center := DuelItemModel.bounds(model).get_center()
	assert_bool(center.is_equal_approx(_vector(asset.center))).is_true()
	var spec := DuelAssembly.spec_for(item)
	for part: DuelAssembly.PartSpec in spec.parts:
		var ref: Dictionary = asset.parts[part.id]
		var mesh := model.get_node(NodePath(part.id)) as MeshInstance3D
		assert_bool(mesh.position.is_equal_approx(_vector(ref.position))).is_true()
		var size := DuelItemModel.bounds(mesh).size
		assert_bool(size.is_equal_approx(_vector(ref.dimensions))).is_true()
		assert_float(part.explicit_mass).is_equal_approx(ref.mass, 0.000001)
		assert_int(part.colliders.size()).is_equal(ref.colliders.size())
		for i: int in part.colliders.size():
			var shape := part.colliders[i]
			var source: Dictionary = ref.colliders[i]
			assert_vector(shape.offset).is_equal(_vector(source.offset))
			if source.shape == "box":
				assert_vector(shape.half_extents * 2).is_equal(_vector(source.size))
			else:
				assert_float(shape.half_extents.x).is_equal_approx(source.radius, 0.000001)
				assert_float(shape.half_extents.y * 2).is_equal_approx(source.height, 0.000001)
	var sausage := model.get_node("sausage") as Node3D
	sausage.position = Vector3.ZERO
	assert_str(DuelItemModel.assembly_error(item, model)).contains("hotdog").contains("sausage")
	sausage.name = "missing"
	assert_str(DuelItemModel.assembly_error(item, model)).contains("hotdog").contains("缺少部件")
	item.model_path = "res://missing.glb"
	assert_str(DuelItemModel.missing_reference(item)).is_equal(item.model_path)
	assert_str(DuelItemModel.assembly_error(item, null)).contains("hotdog").contains(
		item.model_path
	)


func test_all_thirteen_can_start_a_match() -> void:
	assert_array(DuelItems.IDS).is_equal(RELEASES.keys())
	assert_array(DuelItems.DISPLAY_IDS).is_equal(RELEASES.keys())
	assert_array(DuelItems.SIMULATION_IDS).is_equal(RELEASES.keys())
	assert_int(DuelItems.PLAYABLE_IDS.size()).is_equal(13)
	assert_array(DuelItems.PHYSICS_CONFIRMED_IDS).is_empty()
	var pool := DuelItems.validated_fixture_ids()
	assert_int(pool.size()).is_equal(13)
	for id: String in DuelItems.PLAYABLE_IDS:
		assert_int(pool[id].size()).is_equal(16)
	assert_bool(DuelPool.accepts_fixtures(pool)).is_true()
	var duel := DuelMatch.new(pool, 42)
	assert_bool(duel.start_match()).is_true()
	assert_int(duel.snapshot().initial_pool.size()).is_equal(6)


func test_all_releases_match_prototype() -> void:
	var pool := DuelItems.simulation_fixture_ids()
	assert_int(pool.size()).is_equal(13)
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
		assert_str(baseline.id).is_equal(id + "_baseline")
		assert_float(baseline.s_ratio).is_equal(0.5)
		assert_float(baseline.lateral_ratio).is_equal(0.0)
		assert_float(baseline.lift_ratio).is_equal(0.0)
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
		"microphone": [Vector3(96, 310, 96), Vector3(2, 18, 1), 4],
		"plunger": [Vector3(190, 420, 190), Vector3(0, -115, 0), 4],
		"penguin_tumbler": [Vector3(220, 240, 185), Vector3(0, -78, 0), 5],
		"piggy_bank": [Vector3(236, 196, 248), Vector3(0, -8, 4), 11],
		"poop_plush": [Vector3(236, 215, 220), Vector3(-4, -8, 3), 8],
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


func test_compound_mass_preserves_total_and_local_rotation() -> void:
	var weights := {
		"microphone": [1.8, 2.0, 1.6, 0.4],
		"plunger": [4.5, 2.0, 1.5, 0.5],
		"penguin_tumbler": [5.0, 5.0, 0.7, 0.3, 0.3],
		"piggy_bank": [5.0, 1.5, 1.5, 0.8, 0.2, 0.35, 0.35, 0.35, 0.35, 0.2, 0.2],
		"poop_plush": [2.0, 0.55, 0.55, 0.55, 0.55, 2.0, 1.0, 0.3],
	}
	for id: String in RELEASES:
		var item := DuelItems.get_item(id)
		var profile := DuelPhysicsCatalog.part_profile(id, id)
		assert_bool(item.ccd).is_false()
		assert_float(item.mass).is_equal_approx(float(profile.mass), 0.000001)
		assert_str(item.material).is_equal(str(profile.material_id))
		var kg := 0.0
		for index: int in item.colliders.size():
			var part := item.colliders[index]
			var weight: float = weights[id][index] if weights.has(id) else 1.0
			assert_float(part.mass_weight).is_equal(weight)
			assert_float(item.collider_mass(part)).is_greater(0.0)
			kg += item.collider_mass(part)
		assert_float(kg).is_equal_approx(item.mass, 0.000001)
	var penguin := DuelItems.get_item("penguin_tumbler")
	assert_float(penguin.collider_mass(penguin.colliders[0])).is_equal_approx(
		penguin.mass * 5.0 / 11.3,
		0.000001,
	)
	assert_vector(penguin.colliders[3].rotation).is_equal(Vector3(0, 0, -0.25))
	assert_vector(penguin.colliders[4].rotation).is_equal(Vector3(0, 0, 0.25))
	var pig := DuelItems.get_item("piggy_bank")
	var nose := pig.colliders[3]
	assert_str(nose.shape).is_equal("cylinder")
	assert_float(nose.bounds().end.z).is_equal_approx(0.122, 0.000001)
	var tip := nose.local_transform() * Vector3(0, 0.024, 0)
	assert_bool(tip.is_equal_approx(Vector3(0, -0.024, 0.122))).is_true()
	var ear := pig.colliders[9]
	var expected := Basis(Vector3.RIGHT, 0.3) * Basis(Vector3.BACK, 0.35)
	assert_bool(ear.local_transform().basis.is_equal_approx(expected)).is_true()
	assert_vector(pig.colliders[10].rotation).is_equal(Vector3(0.3, 0, -0.35))


func test_texture_bindings_target_material_names_and_fail_if_missing() -> void:
	var bindings := {
		"sponge": ["sponge_pores", "", 0.14],
		"microphone": ["mic_grille", "grille", 0.045],
		"plunger": ["plunger_wood", "handle", 0.14],
		"poop_plush": ["poop_plush", "plush_pink", 0.11],
	}
	for id: String in bindings:
		var spec := DuelItems.get_item(id)
		assert_str(spec.texture_path).is_equal(DuelItems.ROOT + "textures/%s.png" % bindings[id][0])
		assert_str(spec.texture_material).is_equal(bindings[id][1])
		assert_float(spec.tile_meters).is_equal(bindings[id][2])
	var item := DuelItems.get_item("microphone")
	item.model_path = "res://shared/models/prototype_block.glb"
	item.texture_path = "res://assets/ui/duel_controls.svg"
	assert_object(DuelItemModel.create(item)).is_null()
	item.texture_material = "top_cap"
	var model := auto_free(DuelItemModel.create(item)) as Node3D
	for mesh: MeshInstance3D in DuelItemModel.meshes(model):
		var mat := mesh.get_active_material(0) as StandardMaterial3D
		if mat.resource_name == "top_cap":
			assert_str(mat.albedo_texture.resource_path).is_equal(item.texture_path)
			assert_bool(mat.uv1_triplanar).is_true()
			assert_vector(mat.uv1_scale).is_equal(Vector3.ONE / 0.045)
		else:
			assert_object(mat.albedo_texture).is_null()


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


func test_geometry_cache_is_bounded_and_model_creation_errors_are_distinct() -> void:
	DuelItems.Geometry.clear_cache()
	for index: int in 70:
		var colliders: Array[DuelItems.Collider] = [
			DuelItems.Collider.new("cuboid", Vector3.ONE * 0.01, Vector3(index, 0, 0)),
		]
		DuelItems.Geometry.for_parts(colliders)
	assert_int(DuelItems.Geometry.cached_count()).is_less_equal(DuelItems.Geometry.CACHE_LIMIT)
	var null_result := DuelItemModel.try_create(null)
	assert_int(null_result.error).is_equal(DuelItemModel.CreateError.NULL_ITEM)
	var sample_result := DuelItemModel.try_create(DuelItems.get_item("hotdog"))
	assert_int(sample_result.error).is_equal(DuelItemModel.CreateError.UNAPPROVED_SAMPLE)
	var missing := DuelItems.get_item("sponge")
	missing.model_path = "res://missing-model.glb"
	var missing_result := DuelItemModel.try_create(missing)
	assert_int(missing_result.error).is_equal(DuelItemModel.CreateError.ASSET_MISSING)
	var invalid_sample := DuelItems.get_item("hotdog")
	var original_model_path := invalid_sample.model_path
	invalid_sample.model_path = "res://shared/models/prototype_block.glb"
	var assembly_result := DuelItemModel.try_create(invalid_sample, true)
	invalid_sample.model_path = original_model_path
	assert_int(assembly_result.error).is_equal(DuelItemModel.CreateError.ASSEMBLY_INVALID)


func test_mesh_transform_rejects_non_descendant_without_returning_a_world_transform() -> void:
	var root := auto_free(Node3D.new()) as Node3D
	var foreign := auto_free(MeshInstance3D.new()) as MeshInstance3D
	assert_bool(DuelItemModel.mesh_transform(root, foreign) == Transform3D.IDENTITY).is_true()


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


func test_paper_ball_colliders_stay_non_spherical_and_compact() -> void:
	var item := DuelItems.get_item("paper_ball")
	assert_int(item.colliders.size()).is_equal(2)
	assert_str(item.colliders[0].shape).is_not_equal("ball")
	assert_str(item.colliders[1].shape).is_not_equal("ball")
	assert_vector(item.colliders[1].rotation).is_equal(Vector3(0.45, 0.55, 0.3))
	var visual_center := Vector3(0.0115, 0.0092, -0.0092)
	var center_error := (item.collision_bounds().get_center() - visual_center).abs()
	assert_float(center_error[center_error.max_axis_index()]).is_less_equal(
		DuelItemModel.CENTER_TOLERANCE,
	)
	var legacy_colliders: Array[DuelItems.Collider] = [
		DuelItems.Collider.new("cuboid", Vector3(0.0736, 0.069, 0.0713)),
		DuelItems
		.Collider
		.new("cuboid", Vector3.ONE * 0.0598, visual_center, 0.0, Vector3(0.45, 0.55, 0.3)),
	]
	var current_stats := _support_span(DuelAssembly.PartSpec.new(item), visual_center)
	var legacy_stats := _support_span(
		DuelAssembly
		.PartSpec
		.custom(
			"legacy_paper_ball",
			legacy_colliders,
			item.material,
			item.mass,
			Transform3D.IDENTITY,
			item.scoring_anchor,
			item.center_of_mass,
		),
		visual_center,
	)
	assert_float(current_stats.max_r).is_less(legacy_stats.max_r)
	assert_float(current_stats.ratio).is_less(legacy_stats.ratio)
	assert_float(current_stats.max_r - current_stats.min_r).is_greater(0.01)


func _support_span(part: DuelAssembly.PartSpec, origin: Vector3) -> Dictionary:
	var min_r := INF
	var max_r := 0.0
	var golden := PI * (3.0 - sqrt(5.0))
	for i: int in 128:
		var y := 1.0 - (float(i) / 127.0) * 2.0
		var rad := sqrt(maxf(0.0, 1.0 - y * y))
		var theta := golden * float(i)
		var dir := Vector3(cos(theta) * rad, y, sin(theta) * rad).normalized()
		var r := part.deck_support_extent(Basis.IDENTITY, -dir) - origin.dot(dir)
		min_r = minf(min_r, r)
		max_r = maxf(max_r, r)
	return { "min_r": min_r, "max_r": max_r, "ratio": max_r / maxf(min_r, 0.000001) }


func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])
