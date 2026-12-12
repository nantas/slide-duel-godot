extends GdUnitTestSuite


func test_tiers_and_opening_are_fixed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 43
	assert_array(DuelPool.build(false, rng)).is_equal(
		["sponge", "stapler", "balloon", "mug", "soap", "rubber_ball"],
	)
	for item: String in ["sponge", "stapler", "paper_ball"]:
		assert_int(DuelPool.TIERS[item]).is_equal(DuelPool.Tier.WEAK)
	for item: String in ["balloon", "mug", "book"]:
		assert_int(DuelPool.TIERS[item]).is_equal(DuelPool.Tier.MEDIUM)
	for item: String in ["soap", "rubber_ball"]:
		assert_int(DuelPool.TIERS[item]).is_equal(DuelPool.Tier.STRONG)


func test_four_equally_likely_rematch_combinations() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 857
	var counts: Dictionary[String, int] = {
		"sponge balloon": 0,
		"sponge mug": 0,
		"stapler balloon": 0,
		"stapler mug": 0,
	}
	for trial: int in 4096:
		var pool := DuelPool.build(true, rng)
		for fixed: String in ["paper_ball", "book", "soap", "rubber_ball"]:
			if not pool.has(fixed):
				fail("重赛缺少必选物品 " + fixed)
				return
			pool.remove_at(pool.find(fixed))
		var pair := " ".join(pool)
		if not counts.has(pair):
			fail("首发保留物品不符合弱中各一件的要求 " + pair)
			return
		counts[pair] += 1
	for count: int in counts.values():
		assert_int(count).is_between(880, 1170)
