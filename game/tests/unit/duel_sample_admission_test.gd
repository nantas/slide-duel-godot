extends GdUnitTestSuite


func test_exported_decisions_match_the_manual_record() -> void:
	var source := ProjectSettings.globalize_path("res://../docs/physics-signoff.json")
	var records := DuelPhysicsCatalog.load_snapshot_from_file(source)
	var packaged := DuelPhysicsCatalog.load_snapshot_from_file(DuelItems.SAMPLE_SIGNOFFS)
	assert_int(int(records.schema_version)).is_equal(1)
	for id: String in DuelItems.SAMPLE_IDS:
		var source_record: Dictionary = records.items.get(id, { })
		var expected := { }
		for key: String in ["decision", "env_fingerprint", "item_fingerprint", "metrics"]:
			if source_record.has(key):
				expected[key] = source_record[key]
		assert_dict(packaged.get(id, { })).is_equal(expected)


func test_only_approved_samples_with_exact_pose_lists_can_join_the_pool() -> void:
	var fixtures := DuelItems.match_fixture_ids()
	assert_bool(DuelPool.accepts_fixtures(fixtures)).is_true()
	assert_array(fixtures["hotdog"]).is_equal(
		PackedStringArray(["hotdog_cradled", "hotdog_inverted"])
	)
	var decisions := DuelPhysicsCatalog.load_snapshot_from_file(DuelItems.SAMPLE_SIGNOFFS)
	var approved: bool = decisions.get("nunchaku", { }).get("decision") == "confirmed"
	assert_bool(fixtures.has("nunchaku")).is_equal(approved)
	var tiers := DuelPool.match_tiers(fixtures)
	assert_int(tiers["hotdog"]).is_equal(DuelPool.Tier.MEDIUM)
	assert_bool(tiers.has("nunchaku")).is_equal(approved)
	var forged := fixtures.duplicate()
	forged["nunchaku"] = PackedStringArray(DuelItems.NUNCHAKU_POSES)
	assert_bool(DuelPool.accepts_fixtures(forged)).is_equal(approved)
	fixtures["hotdog"] = PackedStringArray(["hotdog_gp_1"])
	assert_bool(DuelPool.accepts_fixtures(fixtures)).is_false()
	fixtures["hotdog"] = PackedStringArray(["hotdog_cradled", "hotdog_cradled"])
	assert_bool(DuelPool.accepts_fixtures(fixtures)).is_false()


func test_invalidated_signoff_closes_admission_for_item_and_track_changes() -> void:
	var current := DuelPhysicsCatalog.active_snapshot()
	var prior := DuelItems.match_fixture_ids()
	var changed := current.duplicate(true)
	changed.items.hotdog.parts.bun.mass += 0.01
	DuelPhysicsCatalog.set_draft(changed)
	assert_bool(DuelItems.match_fixture_ids().has("hotdog")).is_false()
	assert_bool(DuelPool.accepts_fixtures(prior)).is_false()
	changed = current.duplicate(true)
	changed.track_surfaces.deck.friction += 0.01
	DuelPhysicsCatalog.set_draft(changed)
	assert_bool(DuelItems.match_fixture_ids().has("hotdog")).is_false()
	DuelPhysicsCatalog.clear_draft()
	assert_bool(DuelItems.match_fixture_ids().has("hotdog")).is_true()


func test_normal_draw_ai_release_and_rematch_use_signed_poses() -> void:
	var fixtures := DuelItems.match_fixture_ids()
	var tiers := DuelPool.match_tiers(fixtures)
	var saw_hotdog := false
	var saw_hotdog_after_rematch := false
	for seed_value: int in 32:
		var game := DuelMatch.new(fixtures, seed_value)
		assert_bool(game.start_match()).is_true()
		for draw: int in 2:
			var pool: PackedStringArray = game.snapshot().initial_pool
			assert_int(pool.size()).is_equal(6)
			for i: int in pool.size():
				assert_int(pool.count(pool[i])).is_equal(1)
				assert_int(tiers[pool[i]]).is_equal(1 + i / 2)
			for id: String in pool:
				assert_bool(fixtures.has(id)).is_true()
			for i: int in 3:
				var placement := _reveal(game, pool[i])
				if placement.ai_item == "hotdog":
					saw_hotdog = true
					saw_hotdog_after_rematch = saw_hotdog_after_rematch or draw == 1
					assert_bool(placement.ai_fixture_id in fixtures["hotdog"]).is_true()
					var fixture := DuelItems.race_fixture("hotdog", placement.ai_fixture_id)
					assert_bool(fixture.validated).is_true()
				assert_bool(game.advance() and game.release() and game.settle(15, 10)).is_true()
			if draw == 0:
				assert_bool(game.rematch()).is_true()
	assert_bool(saw_hotdog).is_true()
	assert_bool(saw_hotdog_after_rematch).is_true()


func test_demo_overrides_do_not_duplicate_or_lose_either_medium_item() -> void:
	var fixtures := DuelItems.match_fixture_ids()
	var samples := {
		"hotdog": { "tier": DuelPool.Tier.MEDIUM, "poses": ["hotdog_inverted"] },
		"nunchaku": { "tier": DuelPool.Tier.MEDIUM, "poses": ["nunchaku_flat"] },
	}
	var observed := { }
	for seed_value: int in 32:
		var game := DuelMatch.new(fixtures, seed_value)
		assert_bool(game.start_match(samples)).is_true()
		var pool: PackedStringArray = game.snapshot().initial_pool
		assert_int(pool.count("hotdog")).is_equal(1)
		assert_int(pool.count("nunchaku")).is_equal(1)
		var placement := _reveal(game, "hotdog")
		if placement.ai_item in samples:
			observed[placement.ai_item] = placement.ai_fixture_id
	assert_dict(observed).is_equal({ "hotdog": "hotdog_inverted", "nunchaku": "nunchaku_flat" })


func _reveal(game: DuelMatch, item: String) -> Dictionary:
	assert_bool(game.advance() and game.pick_up(item) and game.drag(true) and game.drop()).is_true()
	assert_bool(game.advance_tabletop(8.0) and game.confirm()).is_true()
	return game.placement()
