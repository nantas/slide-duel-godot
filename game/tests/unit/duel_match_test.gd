extends GdUnitTestSuite

const PHASE := DuelMatch.Phase
const SIDE := DuelMatch.Side
const STATUS := DuelPresentation.Status


func test_malformed_sample_overrides_fail_before_drawing_the_pool() -> void:
	var game := DuelMatch.new(_fixtures(), 10)
	var tier := DuelPool.Tier.MEDIUM
	for invalid: Dictionary in [
		{ "poses": ["hotdog_cradled"] },
		{ "tier": DuelPool.Tier.NONE, "poses": ["hotdog_cradled"] },
		{ "tier": 99, "poses": ["hotdog_cradled"] },
		{ "tier": tier },
		{ "tier": tier, "poses": [] },
		{ "tier": tier, "poses": ["hotdog_gp_1"] },
		{ "tier": tier, "poses": ["hotdog_cradled", "book_gp_1"] },
		{ "tier": tier, "poses": ["hotdog_cradled", "hotdog_cradled"] },
	]:
		assert_bool(game.start_match({ "hotdog": invalid })).is_false()
		assert_str(game.start_error).contains("hotdog")
		assert_int(game.snapshot().phase).is_equal(DuelMatch.Phase.MENU)
		assert_bool(game.snapshot().initial_pool.is_empty()).is_true()
	assert_bool(game.start_match()).is_true()
	assert_str(game.start_error).is_empty()
	assert_bool("hotdog" in game.snapshot().initial_pool).is_false()


func test_mixed_draw_reveal_consumption_and_formal_rematch() -> void:
	_check_mixed_round("hotdog", "hotdog_inverted", "hotdog_cradled")
	_check_mixed_round("nunchaku", "nunchaku_flat", "nunchaku_tilted")


func test_menu_to_early_victory_and_back() -> void:
	var game := DuelMatch.new(_fixtures(), 42)
	assert_int(game.snapshot().phase).is_equal(PHASE.MENU)
	assert_bool(game.advance()).is_false()
	assert_bool(game.rematch()).is_false()
	assert_bool(game.start_match()).is_true()
	assert_int(game.snapshot().phase).is_equal(PHASE.VS)
	assert_bool(game.start_match()).is_false()
	assert_bool(game.pick_up("sponge")).is_false()
	assert_bool(game.advance()).is_true()
	var player_used: PackedStringArray = game.snapshot().initial_pool
	for i: int in 3:
		assert_int(game.snapshot().round_number).is_equal(i + 1)
		assert_bool(_race(game, player_used[i])).is_true()
		assert_bool(game.settle(31.375, 14.3)).is_true()
		assert_bool(game.settle(1.0, 35.0)).is_false()
		if i < 2:
			assert_int(game.snapshot().phase).is_equal(PHASE.ROUND_RESULT)
			assert_bool(game.advance()).is_true()
	var end := game.snapshot()
	assert_int(end.phase).is_equal(PHASE.MATCH_RESULT)
	assert_int(end.match_winner).is_equal(SIDE.PLAYER)
	assert_int(end.player_score).is_equal(3)
	assert_int(end.ai_score).is_zero()
	assert_array(end.history).has_size(3)
	assert_bool(game.advance()).is_false()
	assert_bool(game.return_to_menu()).is_true()
	assert_int(game.snapshot().phase).is_equal(PHASE.MENU)
	assert_array(game.snapshot().history).is_empty()
	assert_bool(game.start_match()).is_true()
	assert_bool(game.snapshot().is_rematch).is_false()
	assert_int(game.snapshot().player_remaining.size()).is_equal(6)
	assert_str(game.snapshot().nickname).is_not_equal(end.nickname)


func test_five_rounds_consume_independent_items_and_show_deciding_cell_first() -> void:
	var game := _start(721)
	var player_left: PackedStringArray = game.snapshot().initial_pool
	var ai_left := player_left.duplicate()
	var player_used := player_left.duplicate()
	for i: int in 5:
		var prior := game.snapshot()
		assert_int(prior.phase).is_equal(PHASE.TABLETOP)
		assert_array(prior.player_remaining).is_equal(player_left)
		assert_array(prior.ai_remaining).is_equal(ai_left)
		assert_int(player_left.size()).is_equal(6 - i)
		assert_int(ai_left.size()).is_equal(6 - i)
		if i == 4:
			assert_int(prior.player_score).is_equal(2)
			assert_int(prior.ai_score).is_equal(2)
		if i > 0:
			assert_bool(game.pick_up(player_used[i - 1])).is_false()
		assert_bool(_race(game, player_used[i])).is_true()
		var picks: Dictionary = game.snapshot().revealed
		assert_str(picks.player).is_equal(player_used[i])
		assert_bool(picks.ai in ai_left).is_true()
		player_left.remove_at(0)
		ai_left.remove_at(ai_left.find(picks.ai))
		if i == 4:
			assert_bool(game.settle(29.321000001, 29.321000002)).is_true()
		else:
			assert_bool(game.settle(31.0 if i % 2 == 0 else 15.0, 22.0)).is_true()
			assert_bool(game.advance()).is_true()
	var closeup := game.snapshot()
	assert_int(closeup.phase).is_equal(PHASE.SAME_CELL)
	assert_int(closeup.match_winner).is_equal(SIDE.AI)
	assert_int(closeup.ai_score).is_equal(3)
	assert_array(closeup.history).has_size(5)
	assert_array(closeup.player_remaining).is_equal(player_left)
	assert_array(closeup.ai_remaining).is_equal(ai_left)
	assert_bool(game.rematch()).is_false()
	assert_bool(game.advance()).is_true()
	assert_int(game.snapshot().phase).is_equal(PHASE.MATCH_RESULT)
	assert_array(game.snapshot().history).is_equal(closeup.history)


func test_rejected_attempt_reuses_both_placements_and_preserves_previous_score() -> void:
	var game := _start(742)
	assert_bool(game.retry_placement()).is_false()
	assert_bool(_race(game, game.snapshot().player_remaining[0])).is_true()
	assert_bool(game.settle(31.0, 20.0)).is_true()
	assert_bool(game.retry_placement()).is_false()
	assert_bool(game.advance()).is_true()
	assert_bool(_race(game, game.snapshot().player_remaining[0])).is_true()
	var expected := game.snapshot()
	var placement := game.placement()
	expected.attempt += 1
	expected.phase = PHASE.PREPARE
	assert_bool(game.retry_placement()).is_true()
	assert_bool(game.retry_placement()).is_false()
	assert_dict(game.snapshot()).is_equal(expected)
	assert_dict(game.placement()).is_equal(placement)
	assert_bool(game.pick_up(expected.player_remaining[1])).is_false()
	assert_bool(game.release()).is_true()
	assert_bool(game.settle(15.0, 22.0)).is_true()
	assert_int(game.snapshot().player_score).is_equal(1)
	assert_int(game.snapshot().ai_score).is_equal(1)
	assert_array(game.snapshot().history).has_size(2)


func test_tie_retries_same_round_without_history_or_consumption() -> void:
	var game := _start(742)
	assert_bool(_race(game, game.snapshot().player_remaining[0])).is_true()
	assert_bool(game.settle(31.0, 20.0)).is_true()
	assert_bool(game.advance()).is_true()
	var prior := game.snapshot()
	assert_bool(_race(game, game.snapshot().player_remaining[0])).is_true()
	assert_bool(game.settle(34.95, 34.95, true)).is_true()
	var tied := game.snapshot()
	assert_int(tied.phase).is_equal(PHASE.ROUND_RESULT)
	assert_bool(tied.round_result.exact_tie).is_true()
	assert_int(tied.round_result.winner).is_equal(SIDE.NONE)
	assert_bool(game.advance()).is_true()
	var retry := game.snapshot()
	assert_int(retry.phase).is_equal(PHASE.TABLETOP)
	assert_int(retry.round_number).is_equal(2)
	assert_int(retry.attempt).is_equal(prior.attempt + 1)
	assert_int(retry.player_score).is_equal(1)
	assert_int(retry.ai_score).is_zero()
	assert_array(retry.history).is_equal(prior.history)
	assert_array(retry.player_remaining).is_equal(prior.player_remaining)
	assert_array(retry.ai_remaining).is_equal(prior.ai_remaining)
	assert_dict(retry.revealed).is_empty()
	assert_dict(retry.round_result).is_empty()
	assert_bool(_race(game, game.snapshot().player_remaining[0])).is_true()


func test_raw_scores_wall_contact_and_cell_boundaries_survive_snapshot_changes() -> void:
	var game := _start(872)
	assert_bool(_race(game, game.snapshot().player_remaining[0])).is_true()
	for invalid: float in [-0.001, 35.001, NAN, INF]:
		assert_bool(game.settle(invalid, 1.0)).is_false()
		assert_bool(game.settle(1.0, invalid)).is_false()
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	assert_bool(game.settle(30.76644, 30.76643, false, true)).is_true()
	var view := game.snapshot()
	assert_int(view.phase).is_equal(PHASE.SAME_CELL)
	assert_int(view.round_result.display_precision).is_equal(2)
	assert_int(view.round_result.winner).is_equal(SIDE.PLAYER)
	view.player_remaining.clear()
	view.revealed.player = "book"
	view.history[0].player.s = 0.0
	view.round_result.ai.remaining = 0.0
	assert_str(game.snapshot().revealed.player).is_equal(view.initial_pool[0])
	assert_bool(game.advance()).is_true()
	var history: Array = game.snapshot().history
	assert_float(history[0].player.s).is_equal(30.76644)
	assert_float(history[0].player.remaining).is_equal(35.0 - 30.76644)
	assert_float(history[0].ai.s).is_equal(30.76643)
	assert_float(history[0].ai.remaining).is_equal(35.0 - 30.76643)
	assert_bool(history[0].ai.hit_end_wall).is_true()
	assert_bool(history[0].player.hit_end_wall).is_false()
	assert_bool(_race(game, game.snapshot().player_remaining[0])).is_true()
	assert_bool(game.settle(30.0, 29.9999999)).is_true()
	assert_int(game.snapshot().phase).is_equal(PHASE.ROUND_RESULT)
	assert_int(game.snapshot().round_result.display_precision).is_equal(1)
	assert_bool(game.snapshot().round_result.same_cell).is_false()


func test_hidden_confirmation_cannot_be_changed_and_reveals_both_items_together() -> void:
	var game := _start(71)
	var outsider := ""
	for item: String in DuelItems.PLAYABLE_IDS:
		if item not in game.snapshot().initial_pool:
			outsider = item
			break
	assert_str(outsider).is_not_empty()
	assert_bool(game.release()).is_false()
	assert_bool(game.confirm()).is_false()
	assert_bool(game.pick_up(outsider)).is_false()
	assert_bool(game.drag(true)).is_false()
	assert_bool(game.advance_tabletop(-1.0)).is_false()
	assert_bool(game.advance_tabletop(NAN)).is_false()
	var chosen: String = game.snapshot().player_remaining[0]
	assert_bool(game.pick_up(chosen)).is_true()
	assert_bool(game.drag(true)).is_true()
	assert_bool(game.drop(Quaternion(0, 0, 0, 0))).is_false()
	var rotation := Quaternion(Vector3.UP, 0.7)
	assert_bool(game.drop(rotation)).is_true()
	assert_int(game.snapshot().phase).is_equal(PHASE.CONFIRM)
	assert_str(game.player_selection().pending).is_equal(chosen)
	var prior := game.snapshot()
	assert_bool(game.confirm()).is_true()
	assert_bool(game.confirm()).is_false()
	assert_bool(game.cancel_confirmation()).is_false()
	var other: String = game.snapshot().player_remaining[1]
	assert_str(other).is_not_equal(chosen)
	assert_bool(game.pick_up(other)).is_false()
	assert_bool(game.player_selection().locked).is_true()
	assert_dict(game.snapshot()).is_equal(prior)
	assert_dict(prior).not_contains_keys(
		"pending",
		"orientation",
		"ai_pick",
		"personality",
		"ai_fixture_id",
	)
	assert_dict(prior.revealed).is_empty()
	assert_dict(game.placement()).is_empty()
	assert_bool(game.advance_tabletop(6.0)).is_true()
	var revealed := game.snapshot()
	assert_int(revealed.phase).is_equal(PHASE.REVEAL)
	assert_str(revealed.revealed.player).is_equal(chosen)
	assert_bool(revealed.revealed.ai in revealed.initial_pool).is_true()
	assert_bool(rotation.is_equal_approx(game.placement().player_orientation)).is_true()
	assert_bool(game.release()).is_false()
	assert_bool(game.advance()).is_true()
	assert_int(game.snapshot().phase).is_equal(PHASE.PREPARE)
	assert_bool(game.release()).is_true()
	assert_bool(game.release()).is_false()
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)


func test_tabletop_noise_and_same_tier_substitutions_do_not_change_seeded_play() -> void:
	for match_seed: int in [1, 7, 42, 301, 625, 0xffffffff]:
		var plain := _start(match_seed, 10)
		var noisy := _start(match_seed, 20)
		assert_str(plain.snapshot().nickname).is_not_equal(noisy.snapshot().nickname)
		for i: int in 3:
			var trial: String = noisy.snapshot().player_remaining[-1]
			assert_bool(noisy.pick_up(trial)).is_true()
			assert_bool(noisy.drag(true)).is_true()
			assert_bool(noisy.player_selection().over_target).is_true()
			assert_bool(noisy.drag(false)).is_true()
			assert_bool(noisy.drop()).is_true()
			assert_bool(_offer(noisy, trial)).is_true()
			assert_bool(noisy.cancel_confirmation()).is_true()
			assert_str(noisy.player_selection().pending).is_empty()
			assert_bool(_offer(noisy, noisy.snapshot().initial_pool[2 * i + 1])).is_true()
			assert_bool(noisy.confirm()).is_true()
			assert_dict(noisy.snapshot().revealed).is_empty()
			assert_bool(noisy.advance_tabletop(6.0)).is_true()
			assert_bool(plain.advance_tabletop(60.0)).is_true()
			assert_int(plain.snapshot().ai_status).is_equal(STATUS.READY)
			assert_int(plain.snapshot().phase).is_equal(PHASE.TABLETOP)
			assert_dict(plain.snapshot().revealed).is_empty()
			assert_dict(plain.placement()).is_empty()
			assert_bool(_offer(plain, plain.snapshot().initial_pool[2 * i])).is_true()
			assert_bool(plain.confirm()).is_true()
			assert_str(plain.placement().ai_item).is_equal(noisy.placement().ai_item)
			assert_str(plain.placement().ai_fixture_id).is_equal(noisy.placement().ai_fixture_id)
			for game: DuelMatch in [plain, noisy]:
				assert_bool(game.advance() and game.release()).is_true()
				assert_bool(game.settle(26.0, 19.0)).is_true()
				if i < 2:
					assert_bool(game.advance()).is_true()
				else:
					assert_bool(game.rematch()).is_true()
		assert_array(plain.snapshot().player_remaining).is_equal(noisy.snapshot().player_remaining)


func test_tabletop_show_can_match_or_differ_from_the_same_fixed_pick() -> void:
	var seen_counts: Dictionary[int, bool] = { }
	var showed_pick := false
	var showed_other := false
	var reference: Dictionary = { }
	for presentation_seed: int in 48:
		var game := _start(200, presentation_seed)
		var tested: Array[String] = []
		var testing := ""
		for step: int in 60:
			game.advance_tabletop(0.1)
			var state := game.snapshot()
			if state.ai_status == STATUS.READY:
				break
			if state.ai_status == STATUS.TESTING:
				testing = state.ai_test_item
			elif state.ai_status == STATUS.TESTED and not testing.is_empty():
				assert_str(state.ai_test_item).is_equal(testing)
				assert_bool(testing in state.ai_remaining).is_true()
				assert_bool(testing in tested).is_false()
				tested.append(testing)
				testing = ""
		assert_int(game.snapshot().ai_status).is_equal(STATUS.READY)
		assert_str(game.snapshot().ai_test_item).is_empty()
		assert_dict(game.snapshot().revealed).is_empty()
		assert_bool(_offer(game, game.snapshot().player_remaining[0]) and game.confirm()).is_true()
		if reference.is_empty():
			reference = game.placement()
		assert_dict(game.placement()).is_equal(reference)
		seen_counts[tested.size()] = true
		if reference.ai_item in tested:
			showed_pick = true
		elif not tested.is_empty():
			showed_other = true
	assert_array(seen_counts.keys()).contains_exactly_in_any_order(0, 1, 2)
	assert_bool(showed_pick and showed_other).is_true()


func test_rematches_keep_the_predicted_personality_and_reset_the_full_state() -> void:
	var rng := RandomNumberGenerator.new()
	var seen: Dictionary[int, bool] = { }
	var previous_name := ""
	for candidate: int in 256:
		if seen.size() == DuelAi.Personality.size():
			break
		rng.seed = candidate
		var personality := rng.randi_range(0, DuelAi.Personality.size() - 1) as DuelAi.Personality
		if seen.has(personality):
			continue
		var game := DuelMatch.new(_fixtures(), candidate)
		assert_bool(game.start_match()).is_true()
		var opening := DuelPool.build(false, rng)
		var start := game.snapshot()
		assert_int(start.match_id).is_equal(1)
		assert_bool(start.is_rematch).is_false()
		assert_array(start.initial_pool).is_equal(opening)
		assert_array(start.ai_remaining).is_equal(opening)
		assert_int(start.player_score).is_zero()
		assert_int(start.ai_score).is_zero()
		assert_int(start.match_winner).is_equal(SIDE.NONE)
		assert_int(start.ai_status).is_equal(STATUS.IDLE)
		assert_bool(game.player_selection().locked).is_false()
		assert_str(start.nickname).is_not_equal(previous_name)
		previous_name = start.nickname
		assert_bool(game.advance()).is_true()
		var ai := DuelAi.new(personality)
		var left := opening.duplicate()
		var last_tier: int = DuelPool.Tier.NONE
		for round_index: int in 3:
			var weights := PackedFloat32Array()
			for item: String in left:
				weights.append(ai.weight(item, round_index, 0, last_tier))
			var pick: String = left[rng.rand_weighted(weights)]
			assert_bool(_race(game, opening[round_index])).is_true()
			assert_str(game.placement().ai_item).is_equal(pick)
			assert_bool(game.settle(30.0, 10.0)).is_true()
			left.remove_at(left.find(pick))
			last_tier = DuelPool.TIERS[opening[round_index]]
			if round_index < 2:
				assert_bool(game.advance()).is_true()
		assert_int(game.snapshot().phase).is_equal(PHASE.MATCH_RESULT)
		assert_bool(game.rematch()).is_true()
		var again := game.snapshot()
		assert_int(again.match_id).is_equal(2)
		assert_bool(again.is_rematch).is_true()
		assert_int(again.phase).is_equal(PHASE.VS)
		assert_int(again.player_score).is_zero()
		assert_int(again.ai_score).is_zero()
		assert_int(again.match_winner).is_equal(SIDE.NONE)
		assert_int(again.ai_status).is_equal(STATUS.IDLE)
		assert_bool(game.player_selection().locked).is_false()
		assert_array(again.history).is_empty()
		var expected_rematch_pool := DuelPool.build(true, rng, opening)
		assert_array(again.initial_pool).is_equal(expected_rematch_pool)
		assert_array(again.player_remaining).is_equal(expected_rematch_pool)
		assert_array(again.ai_remaining).is_equal(expected_rematch_pool)
		assert_str(again.nickname).is_not_equal(previous_name)
		assert_bool(game.advance()).is_true()
		var rematch_weights := PackedFloat32Array()
		for item: String in expected_rematch_pool:
			rematch_weights.append(ai.weight(item, 0, 0, DuelPool.Tier.NONE))
		var expected_rematch_pick: String = expected_rematch_pool[
			rng.rand_weighted(rematch_weights)
		]
		assert_bool(_race(game, expected_rematch_pool[0])).is_true()
		assert_str(game.placement().ai_item).is_equal(expected_rematch_pick)
		seen[personality] = true
	assert_dict(seen).has_size(DuelAi.Personality.size())


func test_rematch_colliding_set_swaps_one_item_via_the_full_previous_pool() -> void:
	var game := DuelMatch.new(_fixtures(), 221)
	assert_bool(game.start_match()).is_true()
	var previous: PackedStringArray = game.snapshot().initial_pool
	assert_bool(game.advance()).is_true()
	for i: int in 3:
		assert_bool(_race(game, previous[i])).is_true()
		assert_bool(game.settle(30.0, 10.0)).is_true()
		if i < 2:
			assert_bool(game.advance()).is_true()
	assert_int(game.snapshot().phase).is_equal(PHASE.MATCH_RESULT)
	# 快照决策流状态后，同一状态分别做「无守卫裸抽」与「带上一场完整初始池的重抽」。
	var state: int = game.get("_decision").state
	var raw_rng := RandomNumberGenerator.new()
	raw_rng.state = state
	var raw := DuelPool.build(true, raw_rng, PackedStringArray())
	var same := true
	for item: String in raw:
		if item not in previous:
			same = false
	assert_bool(same).is_true()
	var guarded_rng := RandomNumberGenerator.new()
	guarded_rng.state = state
	var expected := DuelPool.build(true, guarded_rng, previous)
	assert_bool(game.rematch()).is_true()
	var again: PackedStringArray = game.snapshot().initial_pool
	assert_array(again).is_equal(expected)
	var changed := true
	for item: String in again:
		if item not in previous:
			changed = false
	assert_bool(changed).is_false()


func test_only_predictors_react_to_a_different_official_tier() -> void:
	var rng := RandomNumberGenerator.new()
	var changed: Dictionary[int, bool] = { }
	var seen: Dictionary[int, bool] = { }
	var opening_picks: Dictionary[String, bool] = { }
	for match_seed: int in 256:
		rng.seed = match_seed
		var personality := rng.randi_range(0, 5)
		seen[personality] = true
		var round_one: Array[String] = []
		var round_two: Array[String] = []
		for first: int in [0, 1, 4]:
			var game := DuelMatch.new(_fixtures(), match_seed)
			assert_bool(game.start_match()).is_true()
			var pool: PackedStringArray = game.snapshot().initial_pool
			assert_bool(game.advance()).is_true()
			assert_bool(_race(game, pool[first])).is_true()
			var placed: Dictionary = game.placement()
			var pick: String = placed.ai_item
			var fixture: DuelItems.Fixture = DuelItems.gameplay_fixture(
				placed.ai_item,
				placed.ai_fixture_id,
			)
			assert_object(fixture).is_not_null()
			assert_bool(fixture.validated).is_true()
			if first == 0:
				opening_picks[pick] = true
			round_one.append(pick)
			assert_bool(game.settle(29.0, 25.0)).is_true()
			assert_bool(game.advance()).is_true()
			assert_bool(_race(game, pool[2])).is_true()
			round_two.append(game.placement().ai_item)
		assert_str(round_one[0]).is_equal(round_one[1])
		assert_str(round_one[0]).is_equal(round_one[2])
		assert_str(round_two[0]).is_equal(round_two[1])
		if round_two[0] != round_two[2]:
			changed[personality] = true
	assert_dict(seen).has_size(6)
	assert_array(changed.keys()).contains_exactly_in_any_order(
		DuelAi.Personality.INERTIA,
		DuelAi.Personality.REVERSE,
	)
	assert_array(opening_picks.keys()).contains_exactly_in_any_order(DuelItems.PLAYABLE_IDS)


func test_invalid_fixture_snapshots_prevent_start_even_for_reserves() -> void:
	var fixtures := _fixtures()
	fixtures.erase("book")
	assert_bool(DuelMatch.new(fixtures).start_match()).is_false()
	for ids: Array in [
		[],
		[""],
		["baseline"],
		["mug_gp_1"],
		["book_gp_0"],
		["book_gp_17"],
		["book_gp_1", "book_gp_1"],
	]:
		fixtures["book"] = PackedStringArray(ids)
		var game := DuelMatch.new(fixtures)
		assert_bool(game.start_match()).is_false()
		assert_int(game.snapshot().phase).is_equal(PHASE.MENU)
		assert_dict(game.placement()).is_empty()


func test_only_the_supplied_subset_is_eligible_and_does_not_change_decisions() -> void:
	var subset := _fixtures()
	for item: String in subset:
		subset[item] = PackedStringArray([item + "_gp_13"])
	var full := _start(725)
	var limited := DuelMatch.new(subset, 725, 111)
	assert_bool(limited.start_match() and limited.advance()).is_true()
	for i: int in 3:
		assert_bool(_race(full, full.snapshot().initial_pool[i])).is_true()
		assert_bool(_race(limited, limited.snapshot().initial_pool[i])).is_true()
		var item: String = full.placement().ai_item
		assert_str(limited.placement().ai_item).is_equal(item)
		assert_str(limited.placement().ai_fixture_id).is_equal(item + "_gp_13")
		for game: DuelMatch in [full, limited]:
			assert_bool(game.settle(32.0, 19.0)).is_true()
			if i < 2:
				assert_bool(game.advance()).is_true()


func test_uniform_fixture_draw_uses_owned_validated_ids_only() -> void:
	var fixtures := _fixtures()
	var game := DuelMatch.new(fixtures, 632)
	for item: String in fixtures:
		fixtures[item].clear()
	assert_bool(game.start_match()).is_true()
	var counts := PackedInt32Array()
	counts.resize(16)
	for trial: int in 4096:
		if not game.advance() or not _race(game, game.snapshot().player_remaining[0]):
			fail("同距重选后未能再次投放")
			return
		var setup := game.placement()
		var prefix: String = setup.ai_item + "_gp_"
		var index: int = setup.ai_fixture_id.trim_prefix(prefix).to_int()
		if index < 1 or index > 16 or setup.ai_fixture_id != prefix + str(index):
			fail("抽到无效实战姿态 " + setup.ai_fixture_id)
			return
		counts[index - 1] += 1
		game.settle(22.0, 22.0)
	for count: int in counts:
		assert_int(count).is_between(180, 340)


func test_settle_persists_leading_part_and_anchor_and_rejects_g4_anomalies() -> void:
	var game := _start(913)
	var chosen: String = game.snapshot().player_remaining[0]
	assert_bool(_race(game, chosen)).is_true()
	var anchor_a := Vector3(-0.75, -2.65, 7.625)
	var anchor_b := Vector3(0.75, -2.65, 6.25)
	# G4：任意穿壳/非有限异常均被拒绝，不产生正常出界胜负，也不推进阶段或历史。
	assert_bool(
		game.settle(30.5, 25.0, false, false, "far_ball", "anchor_b", anchor_a, anchor_b, true)
	).is_false()
	assert_bool(
		game.settle(
			30.5,
			25.0,
			false,
			false,
			"far_ball",
			"anchor_b",
			anchor_a,
			anchor_b,
			false,
			true,
		)
	).is_false()
	assert_bool(
		game.settle(30.5, 25.0, false, false, "far_ball", "anchor_b", Vector3(NAN, 0, 0), anchor_b)
	).is_false()
	assert_bool(
		game.settle_telemetry(
			{
				"s": 30.5,
				"hit_wall": false,
				"leading_part_id": "far_ball",
				"anchor_world": anchor_a,
				"valid_part_count": 1,
				"anomaly": true,
			},
			{
				"s": 25.0,
				"hit_wall": false,
				"leading_part_id": "ai_part",
				"anchor_world": anchor_b,
				"valid_part_count": 1,
				"anomaly": false,
			},
		)
	).is_false()
	assert_bool(
		game.settle_telemetry(
			{
				"s": NAN,
				"hit_wall": false,
				"leading_part_id": "",
				"anchor_world": anchor_a,
				"valid_part_count": 0,
				"anomaly": true,
			},
			{
				"s": 25.0,
				"hit_wall": false,
				"leading_part_id": "ai_part",
				"anchor_world": anchor_b,
				"valid_part_count": 1,
				"anomaly": false,
			},
		)
	).is_false()
	assert_int(game.snapshot().phase).is_equal(PHASE.RACING)
	assert_array(game.snapshot().history).is_empty()
	assert_bool(
		game.settle_telemetry(
			{
				"s": 30.5,
				"hit_wall": true,
				"leading_part_id": "far_ball",
				"anchor_world": anchor_a,
				"valid_part_count": 2,
				"anomaly": false,
			},
			{
				"s": 25.0,
				"hit_wall": false,
				"leading_part_id": "ai_part",
				"anchor_world": anchor_b,
				"valid_part_count": 1,
				"anomaly": false,
			},
		)
	).is_true()
	var view := game.snapshot()
	assert_int(view.phase).is_equal(PHASE.ROUND_RESULT)
	assert_str(view.round_result.player.leading_part_id).is_equal("far_ball")
	assert_vector(view.round_result.player.anchor_world).is_equal(anchor_a)
	assert_str(view.round_result.ai.leading_part_id).is_equal("ai_part")
	assert_vector(view.round_result.ai.anchor_world).is_equal(anchor_b)
	assert_str(view.history[0].player.leading_part_id).is_equal("far_ball")
	assert_vector(view.history[0].player.anchor_world).is_equal(anchor_a)


func test_telemetry_requires_valid_part_count_and_view_is_typed() -> void:
	var game := _start(991)
	var item: String = game.snapshot().player_remaining[0]
	assert_bool(_race(game, item)).is_true()
	var sample := {
		"s": 12.0,
		"hit_wall": false,
		"leading_part_id": item + "_gp_1",
		"anchor_world": Vector3.ZERO,
	}
	assert_bool(game.settle_telemetry(sample, sample)).is_false()
	sample["valid_part_count"] = 1
	assert_bool(game.settle_telemetry(sample, sample)).is_true()
	var view := game.view()
	assert_int(view.phase).is_equal(game.snapshot().phase)
	assert_int(view.player_score).is_equal(game.snapshot().player_score)


func _start(match_seed: int, presentation_seed: int = 111) -> DuelMatch:
	var game := DuelMatch.new(_fixtures(), match_seed, presentation_seed)
	assert_bool(game.start_match()).is_true()
	assert_bool(game.advance()).is_true()
	return game


func _check_mixed_round(id: String, fixture: String, other: String) -> void:
	var game := DuelMatch.new(_fixtures(), 10)
	var poses := [fixture]
	var override := { id: { "tier": DuelPool.Tier.MEDIUM, "poses": poses } }
	assert_bool(game.start_match(override)).is_true()
	poses[0] = other
	var opening := game.snapshot()
	assert_array(opening.player_remaining).is_equal(opening.ai_remaining)
	assert_int(opening.initial_pool.count(id)).is_equal(1)
	assert_int(opening.initial_pool.size()).is_equal(6)
	assert_bool(game.advance()).is_true()
	assert_bool(_offer(game, id)).is_true()
	assert_bool(game.cancel_confirmation()).is_true()
	assert_bool(game.placement().is_empty()).is_true()
	assert_bool(_race(game, id)).is_true()
	assert_str(game.placement().ai_item).is_equal(id)
	assert_str(game.placement().ai_fixture_id).is_equal(fixture)
	assert_str(game.snapshot().revealed.player).is_equal(id)
	assert_bool(game.settle(2, 1)).is_true()
	for side: String in ["player_remaining", "ai_remaining"]:
		assert_bool(id in game.snapshot()[side]).is_false()
		assert_int(game.snapshot()[side].size()).is_equal(5)
	for round_index: int in 2:
		assert_bool(game.advance()).is_true()
		assert_bool(game.snapshot().revealed.is_empty()).is_true()
		assert_bool(_race(game, game.snapshot().player_remaining[0])).is_true()
		assert_bool(game.settle(2, 1)).is_true()
	assert_bool(game.rematch()).is_true()
	var view := game.snapshot()
	assert_array(view.player_remaining).is_equal(view.ai_remaining)
	assert_bool(view.history.is_empty()).is_true()
	assert_int(view.initial_pool.size()).is_equal(6)
	for i: int in 6:
		assert_bool(view.initial_pool[i] in DuelItems.PLAYABLE_IDS).is_true()
		assert_int(DuelPool.TIERS[view.initial_pool[i]]).is_equal(1 + i / 2)


func _offer(game: DuelMatch, item: String) -> bool:
	return game.pick_up(item) and game.drag(true) and game.drop()


func _race(game: DuelMatch, item: String) -> bool:
	if not (_offer(game, item) and game.confirm()):
		return false
	for i: int in 60:
		assert_bool(game.advance_tabletop(0.1)).is_true()
		if game.snapshot().phase == DuelMatch.Phase.REVEAL:
			return game.advance() and game.release()
	return false


func _fixtures() -> Dictionary[String, PackedStringArray]:
	return DuelItems.validated_fixture_ids()
