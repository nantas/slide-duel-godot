extends GdUnitTestSuite


func test_catalog_schema_covers_all_items_materials_and_track_surfaces() -> void:
	DuelPhysicsCatalog.clear_draft()
	var saved := DuelPhysicsCatalog.saved_snapshot()
	assert_str(DuelPhysicsCatalog.validate_snapshot(saved)).is_empty()
	assert_int(int(saved.schema_version)).is_equal(1)

	for surface_id: String in ["deck", "wall", "stop"]:
		assert_bool(DuelPhysicsCatalog.has_track_surface(surface_id)).is_true()
		var coeff := DuelPhysicsCatalog.track_surface(surface_id)
		assert_float(coeff.x).is_greater_equal(0.0)
		assert_float(coeff.y).is_greater_equal(0.0)

	var formal_mats := DuelPhysicsCatalog.material_ids(false)
	var all_mats := DuelPhysicsCatalog.material_ids(true)
	assert_int(formal_mats.size()).is_equal(8)
	assert_int(all_mats.size()).is_equal(9)
	assert_bool("wood" in all_mats).is_true()
	assert_bool("wood" in formal_mats).is_false()

	for id: String in DuelItems.IDS:
		var item := DuelItems.get_item(id)
		var part_ids := DuelPhysicsCatalog.item_part_ids(id)
		assert_array(part_ids).is_equal([id])
		var profile := DuelPhysicsCatalog.part_profile(id, id)
		assert_str(profile.material_id).is_equal(item.material)
		assert_float(float(profile.mass)).is_equal_approx(item.mass, 1e-6)

	assert_array(DuelPhysicsCatalog.item_part_ids("hotdog")).is_equal(["bun", "sausage"])
	assert_array(DuelPhysicsCatalog.item_part_ids("nunchaku")).is_equal(["stick_a", "stick_b"])

	var invalid := saved.duplicate(true)
	invalid.items.mug.parts.mug.material_id = "nonexistent"
	assert_str(DuelPhysicsCatalog.validate_snapshot(invalid)).is_not_empty()


func test_multipart_items_support_independent_materials_per_part() -> void:
	var arena := auto_free(DuelArena.new()) as DuelArena
	add_child(arena)
	var race := arena.race

	var snap := DuelPhysicsCatalog.saved_snapshot()
	snap.items.nunchaku.parts.stick_a.material_id = "rubber_bouncy"
	snap.items.nunchaku.parts.stick_b.material_id = "soap_wax"

	var spec := DuelAssembly.spec_for(DuelItems.get_item("nunchaku"), snap)
	assert_str(spec.parts[0].material_id).is_equal("rubber_bouncy")
	assert_str(spec.parts[1].material_id).is_equal("soap_wax")

	var body_a := auto_free(DuelBody.new()) as DuelBody
	var body_b := auto_free(DuelBody.new()) as DuelBody
	body_a.assemble_part(spec.parts[0], false, false, snap)
	body_b.assemble_part(spec.parts[1], false, false, snap)
	assert_float(body_a.physics_material_override.friction).is_equal_approx(0.32, 1e-6)
	assert_float(body_a.physics_material_override.bounce).is_equal_approx(0.80, 1e-6)
	assert_float(body_b.physics_material_override.friction).is_equal_approx(0.094, 1e-6)
	assert_float(body_b.physics_material_override.bounce).is_equal_approx(0.18, 1e-6)

	var hotdog_spec := DuelAssembly.spec_for(DuelItems.get_item("hotdog"))
	assert_str(hotdog_spec.parts[0].material_id).is_equal("foam_plush")
	assert_str(hotdog_spec.parts[1].material_id).is_equal("rubber_grip")


func test_shared_material_impact_list_and_snapshot_diff() -> void:
	var ceramic_refs := DuelPhysicsCatalog.items_using_material("ceramic")
	var ceramic_ids: Array[String] = []
	for ref: Dictionary in ceramic_refs:
		ceramic_ids.append(str(ref.item_id))
	assert_bool("mug" in ceramic_ids).is_true()
	assert_bool("piggy_bank" in ceramic_ids).is_true()
	assert_int(ceramic_ids.size()).is_equal(2)

	var before := DuelPhysicsCatalog.saved_snapshot()
	var after := before.duplicate(true)
	after.materials.ceramic.friction = 0.77
	after.items.sponge.parts.sponge.mass = 0.12
	var diff := DuelPhysicsCatalog.diff_snapshots(before, after)
	assert_bool(diff.materials.has("ceramic")).is_true()
	assert_bool(diff.items.has("sponge")).is_true()
	assert_bool("mug" in diff.affected_items).is_true()
	assert_bool("piggy_bank" in diff.affected_items).is_true()
	assert_bool("sponge" in diff.affected_items).is_true()
	assert_bool("book" in diff.affected_items).is_false()


func test_layered_fingerprints_isolate_item_material_and_env_changes() -> void:
	var base := DuelPhysicsCatalog.saved_snapshot()
	var env_base := DuelPhysicsCatalog.env_fingerprint(base)
	var mat_ceramic_base := DuelPhysicsCatalog.material_fingerprint("ceramic", base)
	var item_mug_base := DuelPhysicsCatalog.item_fingerprint("mug", base)
	var item_pig_base := DuelPhysicsCatalog.item_fingerprint("piggy_bank", base)
	var item_sponge_base := DuelPhysicsCatalog.item_fingerprint("sponge", base)

	# 1. 修改单件属性只影响该物品指纹
	var item_edit := base.duplicate(true)
	item_edit.items.mug.parts.mug.mass = 0.99
	assert_str(DuelPhysicsCatalog.env_fingerprint(item_edit)).is_equal(env_base)
	assert_str(DuelPhysicsCatalog.material_fingerprint("ceramic", item_edit)).is_equal(
		mat_ceramic_base
	)
	assert_str(DuelPhysicsCatalog.item_fingerprint("mug", item_edit)).is_not_equal(item_mug_base)
	assert_str(DuelPhysicsCatalog.item_fingerprint("piggy_bank", item_edit)).is_equal(item_pig_base)
	assert_str(DuelPhysicsCatalog.item_fingerprint("sponge", item_edit)).is_equal(item_sponge_base)

	# 2. 修改共享材质只影响引用该材质的物品指纹
	var mat_edit := base.duplicate(true)
	mat_edit.materials.ceramic.friction = 0.88
	assert_str(DuelPhysicsCatalog.env_fingerprint(mat_edit)).is_equal(env_base)
	assert_str(DuelPhysicsCatalog.material_fingerprint("ceramic", mat_edit)).is_not_equal(
		mat_ceramic_base
	)
	assert_str(DuelPhysicsCatalog.item_fingerprint("mug", mat_edit)).is_not_equal(item_mug_base)
	assert_str(DuelPhysicsCatalog.item_fingerprint("piggy_bank", mat_edit)).is_not_equal(
		item_pig_base
	)
	assert_str(DuelPhysicsCatalog.item_fingerprint("sponge", mat_edit)).is_equal(item_sponge_base)

	# 3. 修改赛道表面只影响环境指纹
	var env_edit := base.duplicate(true)
	env_edit.track_surfaces.deck.friction = 0.5
	assert_str(DuelPhysicsCatalog.env_fingerprint(env_edit)).is_not_equal(env_base)
	assert_str(DuelPhysicsCatalog.item_fingerprint("sponge", env_edit)).is_equal(item_sponge_base)

	# 4. Draft 生命周期
	assert_bool(DuelPhysicsCatalog.has_active_draft()).is_false()
	DuelPhysicsCatalog.set_draft(item_edit)
	assert_bool(DuelPhysicsCatalog.has_active_draft()).is_true()
	assert_str(DuelPhysicsCatalog.item_fingerprint("mug")).is_not_equal(item_mug_base)
	DuelPhysicsCatalog.clear_draft()
	assert_bool(DuelPhysicsCatalog.has_active_draft()).is_false()
	assert_str(DuelPhysicsCatalog.item_fingerprint("mug")).is_equal(item_mug_base)


func test_dual_lane_ab_catalogs_produce_divergent_results_for_same_item() -> void:
	var viewport := auto_free(SubViewport.new()) as SubViewport
	viewport.own_world_3d = true
	add_child(viewport)
	var race := auto_free(DuelRace.new()) as DuelRace
	viewport.add_child(race)

	var left_snap := DuelPhysicsCatalog.saved_snapshot()
	left_snap.track_surfaces.deck.friction = 2.0
	left_snap.materials.foam_plush.friction = 1.5

	var right_snap := DuelPhysicsCatalog.saved_snapshot()
	right_snap.track_surfaces.deck.friction = 0.02
	right_snap.materials.foam_plush.friction = 0.02

	race.set_lane_catalogs(left_snap, right_snap)
	assert_bool(race.prepare_baseline("sponge", "sponge")).is_true()
	assert_float(race.track.decks[0].physics_material_override.friction).is_equal_approx(2.0, 1e-6)
	assert_float(race.track.decks[1].physics_material_override.friction).is_equal_approx(0.02, 1e-6)
	assert_bool(race.release()).is_true()
	for tick: int in 1200:
		await get_tree().physics_frame
		if race.state not in [DuelRace.State.RUNNING, DuelRace.State.QUEUED]:
			break
	assert_int(race.state).is_equal(DuelRace.State.FINISHED)
	var left_s := float(race.telemetry(0).s)
	var right_s := float(race.telemetry(1).s)
	assert_float(right_s).is_greater(left_s + 0.5)
	race.clear()
	assert_bool(race.lane_catalogs[0].is_empty()).is_true()
	assert_bool(race.lane_catalogs[1].is_empty()).is_true()


func test_validate_snapshot_rejects_foreign_material_fields_and_zero_membrane_terminal() -> void:
	var leaked := DuelPhysicsCatalog.saved_snapshot()
	leaked.materials.ceramic["gravity_scale"] = 0.5
	assert_str(DuelPhysicsCatalog.validate_snapshot(leaked)).is_not_empty()

	var zero_mem := DuelPhysicsCatalog.saved_snapshot()
	zero_mem.items.hotdog.parts.bun["membrane"] = { "terminal": 0.0, "lift": 0.0 }
	assert_str(DuelPhysicsCatalog.validate_snapshot(zero_mem)).is_not_empty()


func test_clear_resets_lane_catalogs_and_track_supports_dual_lane_backstop_ab() -> void:
	var viewport := auto_free(SubViewport.new()) as SubViewport
	viewport.own_world_3d = true
	add_child(viewport)
	var race := auto_free(DuelRace.new()) as DuelRace
	viewport.add_child(race)

	var left_snap := DuelPhysicsCatalog.saved_snapshot()
	left_snap.track_surfaces.stop.bounce = 0.0
	var right_snap := DuelPhysicsCatalog.saved_snapshot()
	right_snap.track_surfaces.stop.bounce = 0.95

	race.set_lane_catalogs(left_snap, right_snap)
	assert_bool(race.prepare_baseline("rubber_ball", "rubber_ball")).is_true()
	var left_stop := race.track.backstop_for_lane(0)
	var right_stop := race.track.backstop_for_lane(1)
	assert_bool(left_stop != right_stop).is_true()
	assert_int(race.track.backstop.collision_layer).is_equal(0)
	assert_float(left_stop.physics_material_override.bounce).is_equal_approx(0.0, 1e-6)
	assert_float(right_stop.physics_material_override.bounce).is_equal_approx(0.95, 1e-6)
	assert_object(race.lane_bodies(0)[0].backstop).is_same(left_stop)
	assert_object(race.lane_bodies(1)[0].backstop).is_same(right_stop)

	# 清场后必须清除 lane_catalogs 并恢复共享挡板，避免污染后续正常比赛或回放。
	race.clear()
	assert_bool(race.lane_catalogs[0].is_empty()).is_true()
	assert_bool(race.lane_catalogs[1].is_empty()).is_true()
	assert_int(race.track.backstop.collision_layer).is_equal(1)
	assert_object(race.track.backstop_for_lane(0)).is_same(race.track.backstop)
	assert_object(race.track.backstop_for_lane(1)).is_same(race.track.backstop)
	assert_bool(race.prepare_baseline("mug", "mug")).is_true()
	assert_float(race.track.decks[0].physics_material_override.friction).is_equal_approx(
		race.track.decks[1].physics_material_override.friction,
		1e-6,
	)
	race.clear()


func test_catalog_store_remembers_failed_load_and_reset_isolates_state() -> void:
	var store := DuelPhysicsCatalog.CatalogStore.new()
	assert_bool(store.reload("res://missing-physics-catalog.json")).is_false()
	assert_int(store.state).is_equal(DuelPhysicsCatalog.CatalogStore.LoadState.FAILED)
	assert_bool(store.reload("res://entities/items/physics_catalog.json")).is_true()
	DuelPhysicsCatalog.reset_for_tests()
	assert_bool(DuelPhysicsCatalog.saved_snapshot().is_empty()).is_false()
	assert_bool(DuelPhysicsCatalog.has_active_draft()).is_false()


func test_schema_rejects_unknown_part_field() -> void:
	var invalid := DuelPhysicsCatalog.saved_snapshot()
	invalid.items.mug.parts.mug["unknown_field"] = 1
	assert_str(DuelPhysicsCatalog.validate_snapshot(invalid)).is_not_empty()


func test_schema_missing_required_track_surfaces_fails_closed() -> void:
	DuelPhysicsCatalog.reset_for_tests()
	DuelPhysicsCatalog.reload_from_disk()
	var original_schema := DuelPhysicsCatalog.load_snapshot_from_file(
		"res://entities/items/physics_catalog.schema.json",
	)
	var broken_schema := original_schema.duplicate(true)
	broken_schema.erase("required_track_surfaces")
	DuelPhysicsCatalog.set_schema_for_tests(broken_schema)
	var err := DuelPhysicsCatalog.validate_snapshot(DuelPhysicsCatalog.saved_snapshot())
	DuelPhysicsCatalog.reset_for_tests()
	assert_str(err).contains("required_track_surfaces")
	assert_str(DuelPhysicsCatalog.validate_snapshot(DuelPhysicsCatalog.saved_snapshot())).is_empty()


func test_validate_snapshot_rejects_missing_and_invalid_track_surface() -> void:
	var missing_deck := DuelPhysicsCatalog.saved_snapshot()
	missing_deck.track_surfaces.erase("deck")
	assert_str(DuelPhysicsCatalog.validate_snapshot(missing_deck)).contains(
		"track_surfaces 缺少 deck"
	)

	var unknown_key := DuelPhysicsCatalog.saved_snapshot()
	unknown_key.track_surfaces.deck["unknown_field"] = 1
	assert_str(DuelPhysicsCatalog.validate_snapshot(unknown_key)).contains("unknown_field")

	var negative_friction := DuelPhysicsCatalog.saved_snapshot()
	negative_friction.track_surfaces.deck["friction"] = -0.1
	assert_str(DuelPhysicsCatalog.validate_snapshot(negative_friction)).contains(
		"track_surfaces.deck.friction"
	)

	var negative_bounce := DuelPhysicsCatalog.saved_snapshot()
	negative_bounce.track_surfaces.stop["bounce"] = -0.2
	assert_str(DuelPhysicsCatalog.validate_snapshot(negative_bounce)).contains(
		"track_surfaces.stop.bounce"
	)
