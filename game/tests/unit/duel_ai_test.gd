extends GdUnitTestSuite

const PERSONALITY := DuelAi.Personality
const TIER := DuelPool.Tier


func test_mixed_tier_map_allows_the_last_sample_for_each_personality() -> void:
	var rng := RandomNumberGenerator.new()
	var tiers := DuelPool.TIERS.duplicate()
	tiers["hotdog"] = TIER.MEDIUM
	var remaining := PackedStringArray(["hotdog"])
	for kind: int in PERSONALITY.size():
		var ai := DuelAi.new(kind as DuelAi.Personality)
		assert_str(ai.choose(remaining, 1, 2, TIER.STRONG, rng, tiers)).is_equal("hotdog")
		assert_str(ai.choose(remaining, 1, 2, TIER.STRONG, rng)).is_empty()


func test_unknown_item_weight_is_zero_with_default_tiers() -> void:
	var ai := DuelAi.new(PERSONALITY.BALANCED)
	assert_float(ai.weight("hotdog", 0, 0, TIER.NONE)).is_equal(0.0)


func test_opening_preferences_and_tilt_when_behind() -> void:
	var conservative := DuelAi.new(PERSONALITY.CONSERVATIVE)
	var aggressive := DuelAi.new(PERSONALITY.AGGRESSIVE)
	var balanced := DuelAi.new(PERSONALITY.BALANCED)
	var tilt := DuelAi.new(PERSONALITY.TILT_AGGRESSIVE)
	assert_float(conservative.weight("sponge", 0, 0, TIER.NONE)).is_equal(1.6)
	assert_float(conservative.weight("soap", 0, 0, TIER.NONE)).is_equal(0.6)
	assert_float(aggressive.weight("stapler", 0, 0, TIER.NONE)).is_equal(0.7)
	assert_float(aggressive.weight("soap", 0, 0, TIER.NONE)).is_equal(1.8)
	assert_float(tilt.weight("soap", 1, 1, TIER.NONE)).is_equal(0.7)
	assert_float(tilt.weight("soap", 1, 0, TIER.NONE)).is_equal_approx(2.625, 0.00001)
	for item: String in DuelItems.PLAYABLE_IDS:
		assert_float(balanced.weight(item, 0, 0, TIER.NONE)).is_equal(1.0)
		for ai: DuelAi in [conservative, aggressive, balanced, tilt]:
			assert_float(ai.weight(item, 1, 0, TIER.WEAK)).is_equal(
				ai.weight(item, 1, 0, TIER.STRONG)
			)


func test_lead_and_both_match_points_stack_with_volatility() -> void:
	var balanced := DuelAi.new(PERSONALITY.BALANCED)
	var aggressive := DuelAi.new(PERSONALITY.AGGRESSIVE)
	assert_float(balanced.weight("soap", 0, 1, TIER.NONE)).is_equal(0.6)
	assert_float(aggressive.weight("soap", 0, 1, TIER.NONE)).is_equal_approx(2.52, 0.00001)
	assert_float(balanced.weight("balloon", 1, 2, TIER.NONE)).is_equal(1.4)
	assert_float(balanced.weight("book", 1, 2, TIER.NONE)).is_equal(0.4)
	assert_float(balanced.weight("rubber_ball", 1, 2, TIER.NONE)).is_equal_approx(0.24, 0.00001)
	assert_float(balanced.weight("paper_ball", 2, 1, TIER.NONE)).is_equal(0.7)
	assert_float(balanced.weight("mug", 2, 1, TIER.NONE)).is_equal(0.6)
	assert_float(balanced.weight("soap", 2, 1, TIER.NONE)).is_equal_approx(2.1, 0.00001)


func test_predictors_reverse_weak_and_strong_but_agree_on_medium() -> void:
	var inertia := DuelAi.new(PERSONALITY.INERTIA)
	var reverse := DuelAi.new(PERSONALITY.REVERSE)
	assert_float(inertia.weight("mug", 0, 0, TIER.NONE)).is_equal(1.0)
	assert_float(inertia.weight("mug", 1, 1, TIER.WEAK)).is_equal(1.6)
	assert_float(reverse.weight("mug", 1, 1, TIER.STRONG)).is_equal(1.6)
	assert_float(reverse.weight("mug", 1, 1, TIER.WEAK)).is_equal(1.0)
	assert_float(reverse.weight("sponge", 0, 1, TIER.WEAK)).is_equal(1.5)
	assert_float(inertia.weight("sponge", 1, 1, TIER.STRONG)).is_equal(1.0)
	assert_float(inertia.weight("balloon", 1, 0, TIER.STRONG)).is_equal(1.3)
	assert_float(inertia.weight("mug", 1, 0, TIER.STRONG)).is_equal(1.0)
	assert_float(inertia.weight("soap", 2, 1, TIER.STRONG)).is_equal_approx(3.78, 0.00001)
	for ai: DuelAi in [inertia, reverse]:
		assert_float(ai.weight("book", 1, 1, TIER.MEDIUM)).is_equal(1.5)
		assert_float(ai.weight("soap", 1, 1, TIER.MEDIUM)).is_equal(1.2)
		assert_float(ai.weight("soap", 1, 0, TIER.MEDIUM)).is_equal_approx(2.7, 0.00001)


func test_decider_overrides_every_personality_and_previous_tier() -> void:
	assert_int(PERSONALITY.size()).is_equal(6)
	for personality: DuelAi.Personality in PERSONALITY.values():
		var ai := DuelAi.new(personality)
		for last: DuelPool.Tier in [TIER.NONE, TIER.WEAK, TIER.MEDIUM, TIER.STRONG]:
			assert_float(ai.weight("stapler", 2, 2, last)).is_equal(1.0)
			assert_float(ai.weight("book", 2, 2, last)).is_equal(1.3)
			assert_float(ai.weight("rubber_ball", 2, 2, last)).is_equal(1.6)


func test_weighted_draw_uses_only_remaining_items() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 361
	var ai := DuelAi.new(PERSONALITY.AGGRESSIVE)
	var remaining := PackedStringArray(["paper_ball", "soap"])
	var strong := 0
	for trial: int in 1000:
		var pick := ai.choose(remaining, 0, 0, TIER.NONE, rng)
		if pick == "soap":
			strong += 1
		elif pick != "paper_ball":
			fail("抽到了库存外的物品 " + pick)
			return
	# 强物权重 1.8、弱物 0.7，期望比例 72%。
	assert_int(strong).is_between(650, 790)
	assert_str(ai.choose(PackedStringArray(), 0, 0, TIER.NONE, rng)).is_empty()
	assert_str(ai.choose(PackedStringArray(["unknown"]), 0, 0, TIER.NONE, rng)).is_empty()


func test_all_personality_base_weights_and_volatile_items() -> void:
	var expected := {
		"sponge": [1.6, 0.7, 1.0, 1.5],
		"stapler": [1.6, 0.7, 1.0, 1.5],
		"paper_ball": [1.6, 0.7, 1.0, 1.5],
		"plunger": [1.6, 0.7, 1.0, 1.5],
		"poop_plush": [1.6, 0.7, 1.0, 1.5],
		"balloon": [1.3, 1.0, 1.0, 1.2],
		"mug": [1.1, 1.0, 1.0, 1.0],
		"book": [1.1, 1.0, 1.0, 1.0],
		"penguin_tumbler": [1.1, 1.0, 1.0, 1.0],
		"soap": [0.6, 1.8, 1.0, 0.7],
		"microphone": [0.6, 1.8, 1.0, 0.7],
		"rubber_ball": [0.4, 1.8, 1.0, 0.5],
		"piggy_bank": [0.4, 1.8, 1.0, 0.5],
	}
	var rng := RandomNumberGenerator.new()
	for item: String in expected:
		for personality: DuelAi.Personality in PERSONALITY.values():
			var ai := DuelAi.new(personality)
			var value: float = expected[item][personality] if personality < 4 else 1.0
			assert_float(ai.weight(item, 0, 0, TIER.NONE)).is_equal(value)
			assert_str(ai.choose(PackedStringArray([item]), 0, 0, TIER.NONE, rng)).is_equal(item)
	for item: String in ["mug", "book", "rubber_ball", "penguin_tumbler", "piggy_bank"]:
		var ai := DuelAi.new(PERSONALITY.BALANCED)
		var tier_factor := 0.6 if DuelPool.TIERS[item] == TIER.STRONG else 1.0
		assert_float(ai.weight(item, 1, 2, TIER.NONE)).is_equal_approx(0.4 * tier_factor, 0.00001)
