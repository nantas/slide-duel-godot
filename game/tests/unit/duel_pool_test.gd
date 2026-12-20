extends GdUnitTestSuite


func test_tiered_draw_is_deterministic_and_covers_all_items() -> void:
	var seen: Dictionary[String, bool] = { }
	for seed_value: int in 256:
		var a := RandomNumberGenerator.new()
		var b := RandomNumberGenerator.new()
		a.seed = seed_value
		b.seed = seed_value
		var pool := DuelPool.build(false, a)
		assert_array(pool).is_equal(DuelPool.build(false, b))
		assert_int(pool.size()).is_equal(6)
		var unique: Dictionary[String, bool] = { }
		for i: int in 6:
			assert_int(DuelPool.TIERS[pool[i]]).is_equal(1 + i / 2)
			unique[pool[i]] = true
			seen[pool[i]] = true
		assert_int(unique.size()).is_equal(6)
	assert_int(seen.size()).is_equal(13)


func test_rematch_equal_unordered_set_replaces_one_in_same_tier() -> void:
	for seed_value: int in 256:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var original := DuelPool.build(false, rng)
		var reversed := original.duplicate()
		reversed.reverse()
		rng.seed = seed_value
		var replacement := DuelPool.build(true, rng, reversed)
		var changed := 0
		for i: int in 6:
			if replacement[i] != original[i]:
				changed += 1
				assert_bool(replacement[i] in original).is_false()
				assert_int(DuelPool.TIERS[replacement[i]]).is_equal(DuelPool.TIERS[original[i]])
		assert_int(changed).is_equal(1)
		rng.seed = seed_value
		assert_array(DuelPool.build(true, rng, PackedStringArray(["sponge"]))).is_equal(original)


func test_build_returns_empty_for_a_tier_with_fewer_than_two_candidates() -> void:
	var rng := RandomNumberGenerator.new()
	var tiers: Dictionary[String, DuelPool.Tier] = DuelPool.TIERS.duplicate()
	tiers.erase("sponge")
	tiers.erase("stapler")
	tiers.erase("paper_ball")
	tiers.erase("plunger")
	assert_bool(DuelPool.validate_tiers(tiers)).is_false()
	assert_array(DuelPool.build(false, rng, PackedStringArray(), tiers)).is_empty()


func test_fixture_map_requires_exact_keys_and_valid_ids() -> void:
	var fixtures := DuelItems.validated_fixture_ids()
	assert_bool(DuelPool.accepts_fixtures(fixtures)).is_true()
	fixtures.erase("piggy_bank")
	assert_bool(DuelPool.accepts_fixtures(fixtures)).is_false()
	fixtures = DuelItems.validated_fixture_ids()
	fixtures["foreign"] = PackedStringArray(["foreign_gp_1"])
	assert_bool(DuelPool.accepts_fixtures(fixtures)).is_false()
	fixtures.erase("foreign")
	for invalid: String in ["", "piggy_bank_baseline", "mug_gp_1", "piggy_bank_gp_17"]:
		fixtures["piggy_bank"] = PackedStringArray([invalid])
		assert_bool(DuelPool.accepts_fixtures(fixtures)).is_false()
