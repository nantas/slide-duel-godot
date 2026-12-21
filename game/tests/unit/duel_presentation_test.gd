extends GdUnitTestSuite

const SHOW := preload("res://systems/presentation/duel_presentation.gd")
const PHASE := DuelMatch.Phase


func test_repeated_draws_never_reuse_the_previous_identity() -> void:
	var show := DuelPresentation.new(123)
	var pattern := RegEx.create_from_string("^[a-zA-Z0-9][a-zA-Z0-9._]{3,11}$")
	for i: int in 300:
		var previous := show.nickname
		var face := show.avatar_id
		show.new_opponent()
		assert_bool(pattern.search(show.nickname) != null).is_true()
		assert_str(show.nickname.to_lower()).is_not_equal(previous.to_lower())
		assert_int(show.avatar_id).is_not_equal(face)
		assert_int(SHOW.avatar_for(show.nickname)).is_equal(show.avatar_id)
	# 两个相同种子强制第一抽和上局完全相同，确保走确定性去重。
	var first := DuelPresentation.new(22)
	var repeat := DuelPresentation.new(22)
	first.new_opponent()
	repeat.nickname = first.nickname
	repeat.new_opponent()
	assert_str(repeat.nickname).is_not_equal(first.nickname)
	assert_int(repeat.avatar_id).is_not_equal(first.avatar_id)


func test_cosmetics_and_reel_do_not_consume_decision_fixture_or_test_streams() -> void:
	var fixtures := DuelItems.validated_fixture_ids()
	var a := DuelMatch.new(fixtures, 392, 1)
	var b := DuelMatch.new(fixtures, 392, 42)
	assert_bool(a.start_match() and b.start_match()).is_true()
	assert_str(a.snapshot().nickname).is_not_equal(b.snapshot().nickname)
	for game: DuelMatch in [a, b]:
		assert_bool(game.advance()).is_true()
		_confirm(game)
		game.advance_tabletop(8)
	assert_dict(a.placement()).is_equal(b.placement())
	var quiet := DuelPresentation.new(200)
	var noisy := DuelPresentation.new(200)
	for i: int in 18:
		noisy.new_opponent()
		noisy.vs_reel()
	for show: DuelPresentation in [quiet, noisy]:
		show.begin_tabletop(a.snapshot().ai_remaining)
	for step: int in 60:
		quiet.advance_time(0.1)
		noisy.advance_time(0.1)
		assert_int(quiet.status).is_equal(noisy.status)
		assert_str(quiet.test_item).is_equal(noisy.test_item)


func test_vs_roll_stops_on_public_avatar_and_has_distinct_rematch_timing() -> void:
	var show := DuelPresentation.new(12)
	show.new_opponent()
	for reduced: bool in [false, true]:
		var reel := show.vs_reel(reduced)
		assert_int(reel.size()).is_equal(3 if reduced else 14)
		assert_int(reel[-1]).is_equal(show.avatar_id)
		assert_int(reel.count(show.avatar_id)).is_equal(1)
	for rematch: bool in [false, true]:
		var t := SHOW.vs_timeline(rematch)
		assert_float(t.duration).is_equal(4.0 if rematch else 17.0)
		var first := [1500, 300, 450, 200, 400]
		var replay := [1200, 250, 450, 200, 450]
		var actual := [t.roll, t.hold, t.move, t.reveal_delay, t.fadeout]
		assert_array(actual).is_equal(replay if rematch else first)
	assert_int(SHOW.opening_shot(0.5, false).index).is_equal(1)
	assert_str(SHOW.opening_shot(0.5, false).subtitle).is_equal("重力对决开始！")
	assert_int(SHOW.opening_shot(4.2, false).index).is_equal(2)
	assert_str(SHOW.opening_shot(4.2, false).subtitle).is_equal("选择你的出战英雄！")
	assert_int(SHOW.opening_shot(7.2, false).index).is_equal(3)
	assert_str(SHOW.opening_shot(7.5, false).subtitle).is_empty()
	assert_str(SHOW.opening_shot(8.5, false).subtitle).is_equal("通过坡道加速，一鼓作气冲锋")
	assert_int(SHOW.opening_shot(9.2, false).index).is_equal(4)
	assert_str(SHOW.opening_shot(9.8, false).subtitle).is_equal("通过坡道加速，一鼓作气冲锋")
	assert_int(SHOW.opening_shot(12.3, false).index).is_equal(5)
	assert_int(SHOW.opening_shot(14.3, false).index).is_equal(6)
	assert_str(SHOW.opening_shot(12.1 - 1.0 / 60, false).subtitle).is_equal("通过坡道加速，一鼓作气冲锋")
	for time: float in [12.1, 14.3, 15.1, 15.79]:
		assert_str(SHOW.opening_shot(time, false).subtitle).is_equal("谁能停在更远的位置就是赢家")
	assert_str(SHOW.opening_shot(15.8, false).subtitle).is_equal("选出你看好的英雄，一鼓作气取得三胜吧！")
	assert_int(SHOW.opening_shot(3.9, true).index).is_equal(1)


func test_emotions_follow_public_events_and_exact_ties_clear_both_sides() -> void:
	var game := _game()
	var view := game.snapshot()
	assert_str(SHOW.derive_emotion(view, true, 7.99)).is_equal("calm")
	assert_str(SHOW.derive_emotion(view, true, 8)).is_equal("thinking")
	assert_str(SHOW.derive_emotion(view, false, 16)).is_equal("sweating")
	assert_str(SHOW.derive_emotion(view, false, 16, false, -1, false, true)).is_equal("confused")
	_confirm(game)
	assert_str(SHOW.derive_emotion(game.snapshot(), true, 16, true)).is_equal("smug")
	game.advance_tabletop(8)
	for stage: int in [PHASE.REVEAL, PHASE.PREPARE]:
		view = game.snapshot()
		assert_int(view.phase).is_equal(stage)
		assert_str(SHOW.derive_emotion(view, false, 0, false, 0.3)).is_equal("shocked")
		assert_str(SHOW.derive_emotion(view, false, 0, false, 0.31)).is_equal("calm")
		assert_str(SHOW.derive_emotion(view, false, 0)).is_equal("calm")
		if stage == PHASE.REVEAL:
			game.advance()
	game.release()
	assert_str(SHOW.derive_emotion(game.snapshot(), false, 0, false, -1, true)).is_equal("shocked")
	assert_str(SHOW.derive_emotion(game.snapshot(), true, 0, false, -1, true)).is_equal("calm")
	game.settle(3, 3)
	for player: bool in [true, false]:
		assert_str(SHOW.derive_emotion(game.snapshot(), player, 0)).is_equal("calm")
	for i: int in 3:
		game.advance()
		_confirm(game)
		game.advance_tabletop(8)
		game.advance()
		game.release()
		game.settle(30.4, 30.1 if i == 1 else 22.0)
		assert_str(SHOW.derive_emotion(game.snapshot(), true, 0)).is_equal("victory")
		assert_str(SHOW.derive_emotion(game.snapshot(), false, 0)).is_equal("defeat")
		if i > 0:
			assert_dict(SHOW.derive_bubble(game.snapshot(), 10, 0)).is_empty()


func test_one_public_bubble_replaces_lower_priority_and_expires_at_event_boundaries() -> void:
	var game := DuelMatch.new(DuelItems.validated_fixture_ids(), 71)
	assert_dict(SHOW.derive_bubble(game.snapshot(), 16)).is_empty()
	game.start_match()
	assert_dict(SHOW.derive_bubble(game.snapshot(), 16)).is_empty()
	game.advance()
	var idle := game.snapshot()
	assert_dict(SHOW.derive_bubble(idle, 7)).is_empty()
	assert_int(SHOW.derive_bubble(idle, 8).priority).is_equal(3)
	_confirm(game)
	assert_dict(game.snapshot().revealed).is_empty()
	assert_dict(SHOW.derive_bubble(game.snapshot(), 8)).is_equal(SHOW.derive_bubble(idle, 8))
	game.advance_tabletop(8)
	var view := game.snapshot()
	var p1 := SHOW.derive_bubble(view, 16, 0, 0.3)
	assert_int(p1.priority).is_equal(1)
	assert_str(p1.text).is_equal("对手本轮：" + DuelItems.get_item(view.revealed.ai).display_name)
	assert_str(p1.icon).is_equal("?!")
	game.advance()
	assert_str(SHOW.derive_bubble(game.snapshot(), 0, 1.2, 0.3).icon).is_empty()
	game.release()
	assert_str(SHOW.derive_bubble(game.snapshot(), 0, 1.39).text).is_equal("?!")
	assert_dict(SHOW.derive_bubble(game.snapshot(), 0, 1.4)).is_empty()
	game.settle(22, 18)
	assert_int(SHOW.derive_bubble(game.snapshot(), 0, 1.59).priority).is_equal(3)
	assert_dict(SHOW.derive_bubble(game.snapshot(), 0, 1.6)).is_empty()


func test_testing_tested_and_ready_take_precedence_without_exposing_hidden_item() -> void:
	var seen := { }
	for seed_value: int in 8:
		var game := _game(seed_value)
		for step: int in 60:
			game.advance_tabletop(0.1)
			var view := game.snapshot()
			if view.ai_status == SHOW.Status.IDLE:
				continue
			var bubble := SHOW.derive_bubble(view, 16)
			seen[view.ai_status] = true
			assert_int(bubble.priority).is_equal(2)
			assert_dict(view.revealed).is_empty()
			if view.ai_status == SHOW.Status.READY:
				assert_str(bubble.text).is_equal("已就绪")
				assert_str(SHOW.derive_emotion(view, false, 16)).is_equal("smug")
				break
			var verb := "试玩" if view.ai_status == SHOW.Status.TESTING else "试过"
			assert_str(bubble.text).is_equal(
				verb + " · " + DuelItems.get_item(view.ai_test_item).display_name
			)
	assert_int(seen.size()).is_equal(3)


func test_avatar_hash_is_non_negative_and_match_view_projects_snapshot() -> void:
	for name: String in ["", "a", "负数候选", "avatar-999"]:
		var avatar := DuelOpponentPersona.avatar_for(name)
		assert_int(avatar).is_between(0, DuelOpponentPersona.AVATARS - 1)
	var game := _game(9)
	var view := game.view()
	assert_int(view.phase).is_equal(game.snapshot().phase)
	assert_array(view.initial_pool).is_equal(game.snapshot().initial_pool)
	assert_str(view.nickname).is_equal(game.snapshot().nickname)
	assert_dict(view.to_dict()).is_equal(game.snapshot())


func _game(seed_value: int = 7) -> DuelMatch:
	var game := DuelMatch.new(DuelItems.validated_fixture_ids(), seed_value)
	assert_bool(game.start_match() and game.advance()).is_true()
	return game


func _confirm(game: DuelMatch) -> void:
	assert_bool(game.pick_up(game.snapshot().player_remaining[0])).is_true()
	assert_bool(game.drag(true) and game.drop() and game.confirm()).is_true()
