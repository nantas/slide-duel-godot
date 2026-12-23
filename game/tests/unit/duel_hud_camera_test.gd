extends GdUnitTestSuite

const PHASE := DuelMatch.Phase
const SIZES := [Vector2(360, 640), Vector2(390, 844), Vector2(768, 844), Vector2(1280, 720)]


func test_all_ten_stages_keep_touch_targets_separate_inside_safe_edges() -> void:
	for size: Vector2 in SIZES:
		var game := _game()
		var hud := _hud(size)
		var ball := hud.trackball_slot()
		var drop := hud.drop_zone_slot()
		_check_layout(hud, game, PHASE.MENU)
		assert_bool(_node(hud, "Start").disabled).is_true()
		hud.present(game.snapshot(), { }, true)
		assert_bool(_node(hud, "Start").disabled).is_false()
		game.start_match()
		_check_layout(hud, game, PHASE.VS)
		hud.advance_time(2.90)
		_check_layout(hud, game, PHASE.VS)
		hud.advance_time(0.40)
		_check_layout(hud, game, PHASE.VS)
		game.advance()
		_check_layout(hud, game, PHASE.TABLETOP)
		var tutorial := _node(hud, "Tutorial") as Control
		if size.x >= 1200:
			assert_float(tutorial.get_global_rect().end.x).is_less(size.x / 2 - 280)
		_pick(game)
		_check_layout(hud, game, PHASE.CONFIRM)
		game.confirm()
		_check_layout(hud, game, PHASE.CONFIRM)
		assert_bool(_text(hud).contains("已确认")).is_true()
		game.advance_tabletop(8)
		_check_layout(hud, game, PHASE.REVEAL)
		assert_bool(_text(hud).contains("胜率")).is_false()
		game.advance()
		_check_layout(hud, game, PHASE.PREPARE)
		hud.set_countdown(2.7)
		assert_str(_node(hud, "Countdown").text).is_equal("3s")
		assert_object(ball).is_same(hud.trackball_slot())
		assert_object(drop).is_same(hud.drop_zone_slot())
		game.release()
		_check_layout(hud, game, PHASE.RACING)
		game.settle(33.24, 27.31, true)
		_check_layout(hud, game, PHASE.ROUND_RESULT)
		assert_bool(_text(hud).contains("1.8u")).is_true()
		assert_bool(_text(hud).contains("撞板反弹")).is_true()
		assert_bool(_text(hud).contains("爆冷")).is_false()
		for i: int in 4:
			game.advance()
			_check_layout(hud, game, PHASE.TABLETOP)
			var used := _node(hud, "Used") as ScrollContainer
			assert_int(used.get_child(0).get_child_count()).is_equal(i + 1)
			if size.x >= 1200:
				assert_float(used.position.x).is_greater(size.x / 2 + 280)
			_race(game)
			if i < 3:
				game.settle(24 if i == 1 else 12, 20)
			else:
				game.settle(30.72, 30.11)
		_check_layout(hud, game, PHASE.SAME_CELL)
		assert_str(_node(hud, "Advance").text).is_equal("对手 30.11u    玩家 30.72u")
		assert_bool(_text(hud).contains("3 : 2")).is_true()
		assert_bool(_text(hud).contains("距板")).is_false()
		game.advance()
		_check_layout(hud, game, PHASE.MATCH_RESULT)
		assert_int(_node(hud, "History").get_child(0).get_child_count()).is_equal(5)
		assert_bool(_text(hud).contains("同格")).is_true()
		assert_bool(_text(hud).contains("撞板")).is_true()
		assert_bool(_text(hud).contains("爆冷")).is_false()


func test_vs_shows_pure_ui_banner_then_opening_captions_and_sends_each_cue_once() -> void:
	var game := _game()
	game.start_match()
	for replay: bool in [false, true]:
		var hud := _hud()
		hud.reduced_motion = replay
		var events: Array[String] = []
		hud.vs_cue.connect(
			func(cue: String) -> void:
				events.append(cue),
		)
		hud.action.connect(
			func(key: String) -> void:
				events.append(key),
		)
		hud.present(game.snapshot())
		assert_int(_node(hud, "Reel").get_child_count()).is_equal(3 if replay else 14)
		assert_object(hud.find_child("Goal", true, false)).is_null()
		hud.advance_time(1.19 if replay else 1.49)
		assert_bool(_node(hud, "Opponent").visible).is_false()
		assert_bool(_node(hud, "StartBanner").visible).is_false()
		assert_bool(_node(hud, "Matching").visible).is_true()
		hud.advance_time(0.02)
		assert_bool(_node(hud, "Matching").visible).is_false()
		assert_bool(_node(hud, "Opponent").visible).is_true()
		assert_array(events).is_equal(["goal_line", "vs_roll"])
		hud.present(game.snapshot())
		hud.advance_time(1.50 if replay else 1.50)
		assert_bool(_node(hud, "StartBanner").visible).is_true()
		assert_bool(_text(hud).contains("重力对决开始！")).is_true()
		assert_array(events).is_equal(["goal_line", "vs_roll", "vs_slam"])
		if not replay:
			hud.advance_time(1.20)
			assert_bool(_node(hud, "Shot1").visible).is_false()
			assert_bool(_node(hud, "OpeningCaption").visible).is_true()
			assert_str(_node(hud, "OpeningSubtitle").text).is_equal("选择你的出战英雄！")
			hud.advance_time(4.30)
			assert_str(_node(hud, "OpeningSubtitle").text).is_equal("通过坡道加速，一鼓作气冲锋")
			hud.advance_time(2.20)
			assert_bool(_node(hud, "OpeningCaption").visible).is_true()
			hud.advance_time(4.6)
			assert_str(_node(hud, "OpeningSubtitle").text).is_equal("谁能停在更远的位置就是赢家")
			assert_bool(_text(hud).contains("挡板")).is_false()
		hud.advance_time(5.0)
		var expected := ["goal_line", "vs_roll", "vs_slam"]
		if not replay:
			expected.append_array(
				[
					"piggy_bank",
					"piggy_bank",
					"penguin_tumbler",
					"plunger",
					"soap",
					"stapler",
					"stapler",
					"startle",
					"lift",
					"gate",
					"startle",
					"drop",
					"rush",
					"rubber_ball",
					"rubber_ball",
					"demo_win",
					"rubber_ball",
					"rubber_ball",
				]
			)
		expected.append("advance")
		assert_array(events).is_equal(expected)
		for round_index: int in 3:
			game.advance()
			_race(game)
			game.settle(31, 25)
		assert_bool(game.rematch()).is_true()


func test_opening_subtitles_hold_across_cuts_and_carry_into_play_without_blocking() -> void:
	for size: Vector2 in [Vector2(360, 640), Vector2(390, 844)]:
		for reduced: bool in [false, true]:
			var hud := _hud(size)
			hud.reduced_motion = reduced
			var game := _game()
			game.start_match()
			hud.present(game.snapshot())
			var caption := _node(hud, "OpeningCaption") as Control
			var sub := _node(hud, "OpeningSubtitle") as Label
			for time: float in [4.0, 8.7, 9.1, 12.5, 14.2, 15.0, 16.1]:
				hud.seek_opening(time)
				assert_bool(caption.visible).is_true()
				assert_float(caption.modulate.a).is_equal(1.0)
				var font := sub.get_theme_font("font")
				var px := sub.get_theme_font_size("font_size")
				var bounds := font.get_multiline_string_size(
					sub.text,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					px,
				)
				assert_float(bounds.x).is_less_equal(sub.size.x)
				assert_float(bounds.y).is_less_equal(sub.size.y)
			var invitation := "选出你看好的英雄，一鼓作气取得三胜吧！"
			assert_str(sub.text.replace("\n", "")).is_equal(invitation)
			assert_int(sub.get_line_count()).is_equal(2)
			assert_bool(game.advance()).is_true()
			hud.present(game.snapshot())
			var tip := _node(hud, "Tip") as Label
			assert_str(tip.text.replace("\n", "")).is_equal(invitation)
			assert_int(tip.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
			assert_str(_node(hud, "TipStep").text).is_equal("向上拖动试试")
			hud.advance_time(2.6)
			assert_str(tip.text).is_equal("向上拖动试试")


func test_exact_sixty_hz_cutoffs_and_button_signals() -> void:
	var hud := _hud()
	var game := _game()
	var events: Array = []
	hud.action.connect(
		func(key: String) -> void:
			events.append(key),
	)
	hud.ui_tapped.connect(
		func() -> void:
			events.append("tap"),
	)
	hud.mute_toggled.connect(
		func(enabled: bool) -> void:
			events.append(enabled),
	)
	hud.vs_cue.connect(
		func(key: String) -> void:
			events.append(key),
	)
	hud.tutorial_advanced.connect(
		func(manual: bool, index: int) -> void:
			events.append([manual, index]),
	)
	hud.present(game.snapshot(), { }, true)
	_node(hud, "Mute").pressed.emit()
	_node(hud, "Start").pressed.emit()
	assert_array(events).is_equal(["tap", true, "tap", "start"])
	events.clear()
	game.start_match()
	hud.present(game.snapshot())
	for step: int in 1020:
		hud.advance_time(DuelRace.STEP)
		if step == 89:
			assert_array(events).is_equal(["goal_line", "vs_roll"])
		if step == 119:
			assert_array(events).is_equal(["goal_line", "vs_roll", "vs_slam"])
		if step == 1018:
			assert_int(events.size()).is_equal(21)
			assert_bool("advance" in events).is_false()
	assert_array(events).is_equal(
		[
			"goal_line",
			"vs_roll",
			"vs_slam",
			"piggy_bank",
			"piggy_bank",
			"penguin_tumbler",
			"plunger",
			"soap",
			"stapler",
			"stapler",
			"startle",
			"lift",
			"gate",
			"startle",
			"drop",
			"rush",
			"rubber_ball",
			"rubber_ball",
			"demo_win",
			"rubber_ball",
			"rubber_ball",
			"advance",
		]
	)
	events.clear()
	game.advance()
	hud.present(game.snapshot())
	for step: int in 660:
		hud.advance_time(DuelRace.STEP)
	assert_array(events).is_equal([[false, 0]])
	_race(game)
	game.settle(31, 27)
	hud.present(game.snapshot())
	assert_object(hud.find_child("Advance", true, false)).is_null()
	hud.advance_time(2.49)
	assert_array(events).is_equal([[false, 0]])
	hud.advance_time(0.01)
	assert_array(events).is_equal([[false, 0], "advance"])


func test_auto_advance_routes_exact_tie_then_same_cell_including_decider() -> void:
	var hud := _hud()
	var game := _tabletop()
	hud.action.connect(
		func(key: String) -> void:
			assert_str(key).is_equal("advance")
			assert_bool(game.advance()).is_true(),
	)
	var initial := game.snapshot()
	for i: int in 4:
		_pick(game)
		game.confirm()
		game.advance_tabletop(8)
		hud.present(game.snapshot())
		hud.advance_time(1.09)
		assert_int(game.snapshot().phase).is_equal(PHASE.REVEAL)
		hud.advance_time(0.02)
		assert_bool(game.release()).is_true()
		if i == 0:
			game.settle(31.23, 31.23)
		elif i == 1:
			game.settle(31.23, 30)
		else:
			game.settle(31.23, 31.22)
		hud.present(game.snapshot())
		if i == 0:
			assert_str(_node(hud, "Verdict").text).is_equal("平局，重新投放")
			assert_bool(_text(hud).contains("3.8u")).is_true()
		hud.advance_time(2.49 if i <= 1 else 3.19)
		var expected := PHASE.ROUND_RESULT if i <= 1 else PHASE.SAME_CELL
		assert_int(game.snapshot().phase).is_equal(expected)
		hud.advance_time(0.02)
		assert_int(game.snapshot().phase).is_equal(PHASE.MATCH_RESULT if i == 3 else PHASE.TABLETOP)
		if i == 0:
			assert_int(game.snapshot().round_number).is_equal(1)
			assert_array(game.snapshot().history).is_empty()
			assert_array(game.snapshot().player_remaining).is_equal(initial.player_remaining)


func test_four_nonblocking_tips_distinguish_manual_from_timed_and_never_return() -> void:
	var game := _tabletop()
	var hud := _hud()
	var events: Array = []
	hud.tutorial_advanced.connect(
		func(manual: bool, step: int) -> void:
			events.append([manual, step]),
	)
	hud.ui_tapped.connect(
		func() -> void:
			events.append("tap"),
	)
	hud.present(game.snapshot())
	assert_int(_node(hud, "Tutorial").mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	hud.advance_time(10.99)
	assert_array(events).is_empty()
	hud.advance_time(0.01)
	assert_array(events).is_equal([[false, 0]])
	_node(hud, "Next").pressed.emit()
	assert_array(events).is_equal([[false, 0], "tap", [true, 1]])
	hud.advance_time(11)
	assert_str(_node(hud, "Next").text).is_equal("知道了")
	hud.advance_time(11)
	assert_array(events).is_equal([[false, 0], "tap", [true, 1], [false, 2], [false, 3]])
	assert_bool(_node(hud, "Tutorial").visible).is_false()
	var early := _hud()
	early.present(game.snapshot())
	_pick(game)
	early.present(game.snapshot(), game.player_selection())
	game.cancel_confirmation()
	early.present(game.snapshot(), game.player_selection())
	assert_object(early.find_child("Tutorial", true, false)).is_null()


func test_valid_table_is_required_for_reveal_and_upset() -> void:
	var game := _different_items_at_reveal()
	var view := game.snapshot()
	var key: String = view.revealed.player + "__" + view.revealed.ai
	var absent := _hud()
	var corrupt := _hud()
	var verified := _hud()
	corrupt.winrate_table[key] = NAN
	verified.winrate_table[key] = 0.30
	for hud: DuelStageHud in [absent, corrupt, verified]:
		hud.present(view)
		assert_bool(_text(hud).contains("胜率")).is_equal(hud == verified)
	game.advance()
	game.release()
	game.settle(30, 20)
	for hud: DuelStageHud in [absent, corrupt, verified]:
		hud.present(game.snapshot())
		assert_bool(_text(hud).contains("爆冷")).is_equal(hud == verified)
	for rate: float in [0.30, 0.301, 0.305, 0.31, NAN, INF, -0.001, 1.001]:
		var badge := _hud()
		badge.winrate_table[key] = rate
		badge.present(game.snapshot())
		assert_bool(_text(badge).contains("爆冷")).is_equal(rate in [0.30, 0.301])


func test_opponent_upset_rounds_the_winners_percentage_before_taking_complement() -> void:
	var game := _different_items_at_reveal()
	var pair: Dictionary = game.snapshot().revealed
	assert_bool(game.advance() and game.release()).is_true()
	assert_bool(game.settle(20, 30)).is_true()
	for rate: float in [0.30, 0.301, 0.305, 0.31]:
		var hud := _hud()
		hud.winrate_table[pair.player + "__" + pair.ai] = 1.0 - rate
		hud.present(game.snapshot())
		assert_bool(_text(hud).contains("爆冷")).is_equal(rate in [0.30, 0.301])


func test_only_changed_portrait_pulses_and_reduced_motion_skips_scaling() -> void:
	for reduced: bool in [false, true]:
		var game := _tabletop()
		var hud := _hud()
		hud.reduced_motion = reduced
		hud.present(game.snapshot())
		hud.advance_time(0.1)
		assert_vector(_face(hud, 0).scale).is_equal(Vector2.ONE)
		assert_vector(_face(hud, 1).scale).is_equal(Vector2.ONE)
		game.advance_tabletop(8)
		hud.present(game.snapshot())
		hud.advance_time(0.1)
		assert_vector(_face(hud, 0).scale).is_equal(Vector2.ONE)
		assert_vector(_face(hud, 1).scale).is_equal(Vector2.ONE * (1.0 if reduced else 1.25))
		hud.present(game.snapshot())
		hud.advance_time(0.18)
		assert_vector(_face(hud, 1).scale).is_equal(Vector2.ONE)


func test_integer_scale_uses_even_low_height_and_native_overlay() -> void:
	var pixels := _pixels(Vector2(1280, 720))
	assert_vector(pixels.views[0].size).is_equal(Vector2i(1280, 720))
	pixels.configure(false, 2)
	assert_vector(pixels.views[0].size).is_equal(Vector2i(640, 360))
	assert_int(pixels.pixel_scale).is_equal(2)
	assert_int(pixels.views[0].msaa_3d).is_equal(Viewport.MSAA_DISABLED)
	assert_int(pixels.views[0].screen_space_aa).is_equal(Viewport.SCREEN_SPACE_AA_DISABLED)
	assert_bool(pixels.views[0].use_taa).is_false()
	assert_object(pixels.views[0].world_3d).is_same(pixels.views[1].world_3d)
	pixels.size = Vector2(391, 845)
	pixels.configure(true, 3)
	assert_int(pixels.pixel_scale).is_equal(3)
	assert_vector(pixels.views[0].size).is_equal(Vector2i(131, 141))
	assert_vector(pixels.views[1].size).is_equal(Vector2i(131, 141))
	assert_vector(pixels.camera_point(Vector2(30, 453))).is_equal(Vector2(10, 10))
	var screens := pixels.find_children("*", "TextureRect", false, false)
	assert_int(screens.size()).is_equal(2)
	for screen: TextureRect in screens:
		assert_int(screen.texture_filter).is_equal(CanvasItem.TEXTURE_FILTER_NEAREST)
		assert_vector(screen.size).is_equal(Vector2(393, 423))
	assert_float(screens[0].position.y).is_equal(423.0)
	assert_float(screens[1].position.y).is_equal(0.0)
	pixels.configure(false, 0)
	assert_vector(pixels.views[0].size).is_equal(Vector2i(391, 846))
	assert_bool(screens[1].visible).is_false()
	var shader := DuelVisuals.toon_material(Color.WHITE)
	assert_int(shader.shader.get_shader_uniform_list().size()).is_equal(4)
	assert_vector(shader.get_shader_parameter("bands")).is_equal(Vector4(72, 150, 214, 255))


func test_menu_hard_cuts_and_continuous_time_reset_on_exit() -> void:
	var pixels := _pixels(Vector2(360, 640))
	var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
	var game := _game()
	rig.update(pixels, game.snapshot(), 0)
	rig.update(pixels, game.snapshot(), 14.9)
	assert_float(rig.menu_clock).is_equal(14.9)
	game.start_match()
	rig.update(pixels, game.snapshot(), 0.05)
	assert_float(rig.menu_clock).is_zero()
	assert_float(DuelCameraRig.menu_shot(0).azimuth).is_equal(-28.0)
	assert_float(DuelCameraRig.menu_shot(2.999).azimuth).is_greater(28.9)
	assert_float(DuelCameraRig.menu_shot(3).target.z).is_equal(3.5)
	assert_float(DuelCameraRig.menu_shot(5.999).target.z).is_greater(7.49)
	for i: int in 3:
		assert_str(DuelCameraRig.menu_shot(i + 6).solo).is_equal(
			["mug", "stapler", "rubber_ball"][i]
		)
	for time: float in [9.0, 11.999, 12.0, 13.499, 13.5, 14.99]:
		var shot := DuelCameraRig.menu_shot(time)
		assert_float(shot.playback).is_equal_approx(time - 8.2, 0.0001)
	assert_dict(DuelCameraRig.menu_shot(15)).is_equal(DuelCameraRig.menu_shot(0))


func test_portrait_overview_and_opening_chain_run_continuously() -> void:
	for size: Vector2 in [Vector2(360, 640), Vector2(390, 844)]:
		var pixels := _pixels(size)
		var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
		var game := _game()
		for time: float in [0.0, 1.5, 1.49]:
			rig.update(pixels, game.snapshot(), time)
			var camera := pixels.cameras[0]
			var vertical := camera.basis.z.cross(Vector3.UP).normalized()
			var roll := rad_to_deg(vertical.angle_to(-camera.basis.x))
			assert_float(roll).is_equal_approx(67.0, 0.01)
			var start := camera.unproject_position(Vector3.ZERO)
			var end := camera.unproject_position(DuelTrack.STOP_CENTER)
			assert_float(end.y - start.y).is_greater(pixels.views[0].size.y * 0.22)
			for x: float in [-2.44, 2.44]:
				for y: float in [-3.35, 1.55]:
					var corner := Vector3(x, y, -3.5)
					assert_bool(camera.is_position_in_frustum(corner)).is_true()
			for i: int in 8:
				var stop := AABB(
					DuelTrack.STOP_CENTER - DuelTrack.STOP_SIZE / 2,
					DuelTrack.STOP_SIZE,
				)
				assert_bool(camera.is_position_in_frustum(stop.get_endpoint(i))).is_true()
		assert_bool(game.start_match()).is_true()
		var film := DuelOpeningFilm.new()
		var camera := pixels.cameras[0]
		for reduced: bool in [false, true]:
			var previous := Transform3D.IDENTITY
			for frame: int in range(-17, 245):
				var shot := film.camera_at(frame, size.aspect(), reduced)
				rig.opening_pose = shot
				rig.update(pixels, game.snapshot(), 1.0 / 30.0)
				var t := DuelOpeningFilm.FALL + (frame - DuelOpeningFilm.RELEASE) / 30.0
				var ball := film.actor(t, reduced).origin
				var soap := film.pose(frame, 1).origin
				assert_bool(camera.is_position_in_frustum(ball)) \
						.override_failure_message("球出画 %s 帧 %d" % [size, frame]) \
						.is_true()
				if frame >= 97 and frame < 118 and not reduced:
					var rail := DuelTrack.frame(DuelTrack.distance_at(camera.position.z))
					assert_float(camera.position.y - rail.origin.y).is_greater(0.075)
				if frame >= 113 and (reduced or frame <= DuelOpeningFilm.WIN):
					assert_bool(camera.is_position_in_frustum(soap)).is_true()
				if frame >= 184 and (reduced or frame <= DuelOpeningFilm.WIN):
					var player := camera.unproject_position(ball)
					var opponent := camera.unproject_position(soap)
					assert_float(player.x).is_greater(opponent.x)
					assert_float(player.y).is_greater(opponent.y)
				if frame > 0:
					assert_float(previous.basis.z.angle_to(camera.basis.z)).is_less(
						deg_to_rad(30.0)
					)
				if reduced and frame <= 97:
					assert_float(camera.fov).is_equal(48.0)
					assert_float(-camera.basis.z.y).is_greater(-0.62)
				previous = camera.transform
		var crest: Transform3D = film.camera_at(23, size.aspect(), false).transform
		var dive: Dictionary = film.camera_at(39, size.aspect(), false)
		var rush: Transform3D = film.camera_at(80, size.aspect(), false).transform
		assert_float(-crest.basis.z.y).is_greater(-0.1)
		assert_float(-dive.transform.basis.z.y).is_less(-0.55)
		assert_float(dive.fov).is_greater(62.0)
		assert_float(film.pose(80, 0).origin.y - rush.origin.y).is_greater(0.60)
		assert_float(rush.basis.y.y).is_greater(0.5)
		var start: Transform3D = film.camera_at(24.99, size.aspect(), false).transform
		var end: Transform3D = film.camera_at(25.01, size.aspect(), false).transform
		assert_float(start.origin.distance_to(end.origin)).is_less(0.01)
		assert_float(start.basis.z.angle_to(end.basis.z)).is_less(deg_to_rad(1.0))


func test_opening_bounce_keeps_the_landing_and_finish_above_the_caption() -> void:
	var game := _game()
	game.start_match()
	var film := DuelOpeningFilm.new()
	var radius := DuelItems.get_item("rubber_ball").dimensions.y * 0.5
	var landing_z := film.pose(89, 0).origin.z
	for size: Vector2 in [Vector2(360, 640), Vector2(390, 844)]:
		var pixels := _pixels(size)
		var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
		var hud := _hud(size)
		hud.present(game.snapshot())
		var camera := pixels.cameras[0]
		var caption := _node(hud, "OpeningCaption") as Control
		for frame: int in range(72, 89):
			hud.seek_opening(DuelOpeningFilm.FALL + (frame - DuelOpeningFilm.RELEASE) / 30.0)
			rig.opening_pose = film.camera_at(frame, size.aspect(), false)
			rig.update(pixels, game.snapshot(), 1.0 / 30.0)
			var ball := film.pose(frame, 0).origin
			var top := ball + camera.basis.y * radius
			assert_bool(camera.is_position_in_frustum(top)).is_true()
			for z: float in [landing_z, DuelTrack.FLAT_Z, DuelTrack.END]:
				var surface := DuelTrack.frame(DuelTrack.distance_at(z)).origin
				surface.x = ball.x
				var screen := camera.unproject_position(surface) * pixels.pixel_scale
				assert_float(screen.y) \
						.override_failure_message("落地区或终点被遮挡 %s 帧 %d z=%.2f" % [size, frame, z]) \
						.is_between(0.0, caption.position.y)


func test_opening_framing_widens_until_pullback_then_separates_score_and_cheer() -> void:
	var film := DuelOpeningFilm.new()
	for size: Vector2 in [Vector2(360, 640), Vector2(390, 844)]:
		var pixels := _pixels(size)
		var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
		var camera := pixels.cameras[0]
		var game := _game()
		game.start_match()
		var view := game.snapshot()
		var previous := INF
		var worst_push := 0.0
		var release := 0.0
		for i: int in range(25 * 2, 157 * 2 + 1):
			var frame := i * 0.5
			rig.opening_pose = film.camera_at(frame, size.aspect(), false)
			rig.update(pixels, view, 1.0 / 60.0)
			var center := film.pose(frame, 0).origin
			var radius := _projected_radius(camera, center)
			if frame == 25:
				release = radius
			worst_push = maxf(worst_push, radius - previous)
			previous = radius
		assert_float(worst_push).is_less(0.001)
		assert_float(previous).is_less(release * 0.30)
		var stop := film.pose(184, 0).origin
		var soap := film.pose(184, 1).origin
		rig.opening_pose = film.camera_at(184, size.aspect(), false)
		rig.update(pixels, view, 0)
		var read_size := _projected_radius(camera, stop)
		assert_float(camera.basis.z.y).is_between(0.15, 0.42)
		assert_float(absf(camera.basis.z.z)).is_less(0.01)
		assert_bool(camera.is_position_in_frustum(soap)).is_true()
		for frame: int in [220, 224, 230, 235, 240]:
			rig.opening_pose = film.camera_at(frame, size.aspect(), false)
			rig.update(pixels, view, 0)
			var actor := film.actor(9.7 + (frame - 25.0) / 30.0, false)
			assert_bool(camera.is_position_in_frustum(soap)).is_false()
			assert_float(_projected_radius(camera, actor.origin)).is_greater(read_size * 3.0)
			for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
				for direction: float in [-1.0, 1.0]:
					var edge := actor * (axis * direction * 0.0815)
					assert_bool(camera.is_position_in_frustum(edge)).is_true()


func test_camera_turnaround_near_corners_and_opponent_cull() -> void:
	var start := DuelCameraRig.turnaround(0)
	assert_vector(start.target).is_equal(Vector3(-1.18, 0.78, -2.38))
	assert_float(start.azimuth).is_equal(-90.0)
	assert_float(start.pitch).is_equal(60.0)
	var mid := DuelCameraRig.turnaround(0.475)
	assert_float(mid.azimuth).is_equal_approx(0, 0.0001)
	assert_float(mid.pitch).is_equal_approx(76, 0.0001)
	assert_bool(mid.hide_opponent).is_false()
	assert_bool(DuelCameraRig.turnaround(0.7).hide_opponent).is_true()
	var end := DuelCameraRig.turnaround(0.95)
	assert_float(end.azimuth).is_equal(90.0)
	assert_float(end.pitch).is_equal_approx(44, 0.0001)
	for size: Vector2 in SIZES:
		var pixels := _pixels(size)
		var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
		rig.table_center = DuelArena.TABLE
		var game := _tabletop()
		rig.update(pixels, game.snapshot(), 0)
		var camera := pixels.cameras[0]
		var table_pose := camera.transform
		var outer := DuelTabletopController.OUTER_HALF
		for x: float in [-outer.x, outer.x]:
			var far_corner := DuelArena.TABLE + Vector3(x, 0, -outer.z)
			assert_bool(camera.is_position_in_frustum(far_corner)).is_true()
		for z: float in [-outer.z, outer.z]:
			var edge_center := DuelArena.TABLE + Vector3(0, 0, z)
			assert_bool(camera.is_position_in_frustum(edge_center)).is_true()
		var origin := Vector3(DuelArena.TABLE.x, 0.0, DuelArena.TABLE.z)
		for i: int in 6:
			var slot_pos := origin + DuelTabletopController.slot(i)
			assert_bool(camera.is_position_in_frustum(slot_pos)).is_true()
		_pick(game)
		rig.update(pixels, game.snapshot(), 0)
		assert_bool(camera.transform.is_equal_approx(table_pose)).is_true()
		game.confirm()
		game.advance_tabletop(8)
		rig.update(pixels, game.snapshot(), 0)
		assert_bool(camera.transform.is_equal_approx(table_pose)).is_true()
		rig.update(pixels, game.snapshot(), 0.95)
		assert_bool(camera.get_cull_mask_value(3)).is_false()
		assert_bool(camera.get_cull_mask_value(2)).is_true()
		var pose := camera.transform
		game.advance()
		rig.update(pixels, game.snapshot(), 0)
		assert_bool(camera.transform.is_equal_approx(pose)).is_true()
		var race := auto_free(DuelRace.new()) as DuelRace
		add_child(race)
		assert_bool(race.prepare(723, 1, game.placement())).is_true()
		var lanes := [race.telemetry(0), race.telemetry(1)]
		rig.update(pixels, game.snapshot(), 8.0, lanes)
		var release_pose := camera.transform
		game.release()
		rig.update(pixels, game.snapshot(), 0, lanes)
		assert_bool(camera.transform.is_equal_approx(release_pose)).is_true()
		for lane: Dictionary in lanes:
			assert_bool(camera.is_position_in_frustum(lane.transform.origin)).is_true()


func test_tabletop_fills_portrait_width_and_larger_height_without_hud_overlap() -> void:
	for entry: Dictionary in [
		{ "size": Vector2(360, 640), "min_height": 0.58 },
		{ "size": Vector2(390, 844), "min_height": 0.48 },
	]:
		var size: Vector2 = entry.size
		var pixels := _pixels(size)
		var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
		rig.table_center = DuelArena.TABLE
		var game := _tabletop()
		rig.update(pixels, game.snapshot(), 0)
		var camera := pixels.cameras[0]
		var hud_layout := DuelVisuals.layout(size)
		var half := DuelTabletopController.OUTER_HALF
		var scale := pixels.pixel_scale
		var mid_l := camera.unproject_position(DuelArena.TABLE + Vector3(-half.x, 0, 0)) * scale
		var mid_r := camera.unproject_position(DuelArena.TABLE + Vector3(half.x, 0, 0)) * scale
		var near_c := camera.unproject_position(DuelArena.TABLE + Vector3(0, 0, half.z)) * scale
		var far_c := camera.unproject_position(DuelArena.TABLE + Vector3(0, 0, -half.z)) * scale
		var width_ratio := (mid_r.x - mid_l.x) / size.x
		var height_ratio := (near_c.y - far_c.y) / size.y
		assert_float(width_ratio).is_greater_equal(0.995)
		assert_float(height_ratio).is_greater_equal(entry.min_height)
		var tut: Rect2 = hud_layout.tutorial
		var ball: Rect2 = hud_layout.trackball
		var origin := Vector3(DuelArena.TABLE.x, 0.0, DuelArena.TABLE.z)
		for i: int in 6:
			var slot_world := origin + DuelTabletopController.slot(i) + Vector3.UP * 0.08
			var pt := camera.unproject_position(slot_world) * scale
			assert_float(pt.y).is_greater(tut.end.y)
			assert_bool(ball.has_point(pt)).is_false()


func test_race_and_split_project_real_lane_telemetry_with_right_stop_aligned() -> void:
	var game := _tabletop()
	_pick(game)
	game.confirm()
	game.advance_tabletop(8)
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_bool(race.prepare(723, 1, game.placement())).is_true()
	game.advance()
	game.release()
	var lanes := [race.telemetry(0), race.telemetry(1)]
	var hud := _hud()
	hud.present(game.snapshot())
	hud.update_race(lanes[0], lanes[1])
	assert_str(_node(hud, "Lane0").text).is_equal("%.1fu" % (35.0 - lanes[0].s))
	assert_str(_node(hud, "Lane1").text).is_equal("%.1fu" % (35.0 - lanes[1].s))
	var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
	var pixels := _pixels(Vector2(360, 640))
	rig.update(pixels, game.snapshot(), 0, lanes)
	rig.update(pixels, game.snapshot(), 0.60, lanes)
	var follow := DuelCameraRig.follow(lanes, 0.60)
	assert_float(follow.pitch).is_equal(62.0)
	assert_float(pixels.cameras[0].fov).is_equal(38.0)
	var camera := pixels.cameras[0]
	var player: Vector3 = lanes[0].transform.origin
	var ai: Vector3 = lanes[1].transform.origin
	assert_bool(camera.is_position_in_frustum(player)).is_true()
	assert_bool(camera.is_position_in_frustum(ai)).is_true()
	assert_float(camera.unproject_position(player).y).is_greater(camera.unproject_position(ai).y)
	var result := DuelCameraRig.follow(lanes, 0.5, DuelMatch.Side.AI, true)
	assert_float(result.width).is_equal_approx(follow.width * 0.92, 0.0001)
	assert_bool(result.target.distance_to(ai) < follow.target.distance_to(ai)).is_true()
	assert_bool(game.settle(30.2, 30.5)).is_true()
	# 使用真实遥测结构，沿正式赛道转到本次判定的格内锚点。
	for i: int in 2:
		var lane: Dictionary = lanes[i]
		lane.transform.origin = Vector3(
			DuelTrack.CENTERS[i],
			-DuelTrack.DROP,
			[30.2, 30.5][i] * 0.25,
		)
		lane.anchor_world = lane.transform.origin
	for size: Vector2 in SIZES:
		pixels.size = size
		rig.update(pixels, game.snapshot(), 0, lanes)
		assert_bool(pixels.split).is_true()
		for lane: int in 2:
			var split_camera := pixels.cameras[lane]
			assert_bool(split_camera.get_cull_mask_value(2)).is_equal(lane == 0)
			assert_bool(split_camera.get_cull_mask_value(3)).is_equal(lane == 1)
			assert_bool(split_camera.get_cull_mask_value(1)).is_true()
		assert_float(pixels.cameras[0].size).is_equal(pixels.cameras[1].size)
		var stop_x := PackedFloat32Array()
		for i: int in 2:
			var split := pixels.cameras[i]
			assert_int(split.projection).is_equal(Camera3D.PROJECTION_PERSPECTIVE)
			assert_float(rad_to_deg(split.basis.z.angle_to(Vector3.UP))).is_equal_approx(9, 0.01)
			assert_float(split.fov).is_equal(38.0)
			var point: Vector3 = lanes[i].transform.origin
			assert_bool(split.is_position_in_frustum(point)).is_true()
			var item := split.unproject_position(point)
			point.z = 8.75
			var stop := split.unproject_position(point)
			assert_float(stop.x).is_greater(item.x)
			assert_float(stop.x).is_less(pixels.views[i].size.x)
			stop_x.append(stop.x)
		assert_float(stop_x[0]).is_equal_approx(stop_x[1], 0.001)
	assert_int(pixels.find_children("*", "Line2D", true, false).size()).is_equal(2)
	assert_int(pixels.find_children("*", "Polygon2D", true, false).size()).is_equal(2)
	assert_int(race.state).is_equal(DuelRace.State.READY)


func test_montage_records_in_isolated_world_and_reuses_immutable_frames() -> void:
	var menu := auto_free(DuelMenuMontage.new()) as DuelMenuMontage
	add_child(menu)
	var visible := 0
	for child: Node in menu.get_children():
		if child is Node3D and child.visible:
			visible += 1
	assert_int(visible).is_equal(13)
	var recorders := menu.find_children("*", "SubViewport", false, false)
	assert_int(recorders.size()).is_equal(2)
	for recorder: SubViewport in recorders:
		assert_object(recorder.find_world_3d()).is_not_same(menu.get_world_3d())
	var isolated := auto_free(SubViewport.new()) as SubViewport
	isolated.own_world_3d = true
	add_child(isolated)
	var reference := auto_free(DuelRace.new()) as DuelRace
	isolated.add_child(reference)
	var book := DuelItems.gameplay_fixture("book", "book_gp_3")
	assert_bool(reference.prepare_pair(0, 1, "book", book, "mug", "mug_gp_1")).is_true()
	assert_bool(reference.release()).is_true()
	var initial := menu.seek(6)
	assert_int(initial.size()).is_equal(1)
	var expected: Array[Vector3] = []
	for step: int in 68:
		await get_tree().physics_frame
		if reference.steps == 48:
			var lanes := [reference.telemetry(0), reference.telemetry(1)]
			var center: Vector3 = (lanes[0].transform.origin + lanes[1].transform.origin) * 0.5
			var speed: Vector3 = (lanes[0].velocity + lanes[1].velocity) * 0.5
			var target: Vector3 = DuelCameraRig.follow(lanes, 0.6).target
			assert_bool(target.is_equal_approx(center + speed * 0.075)).is_true()
			for lane: Dictionary in lanes:
				expected.append(lane.transform.origin)
	var moved := menu.seek(6.5)
	assert_float(initial[0].distance_to(moved[0])).is_greater(0.1)
	assert_array(menu.seek(6.5)).is_equal(moved)
	assert_int(menu.seek(7.5).size()).is_equal(1)
	assert_int(menu.seek(8.5).size()).is_equal(1)
	var replay := menu.seek(9.0)
	assert_int(replay.size()).is_equal(2)
	assert_int(expected.size()).is_equal(2)
	for lane: int in 2:
		var info := "lane %d: %s != %s" % [lane, replay[lane], expected[lane]]
		var aligned := replay[lane].is_equal_approx(expected[lane])
		assert_bool(aligned).override_failure_message(info).is_true()
	assert_array(menu.seek(21.5)).is_equal(moved)


func test_camera_smoothing_and_multipart_bounds_framing_never_alter_telemetry() -> void:
	var game := _tabletop()
	_race(game)
	var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
	var pixels := _pixels(Vector2(360, 640))
	var lane0_bounds := AABB(Vector3(-0.85, -2.68, 5.74), Vector3(0.32, 0.08, 0.26))
	var lane1_bounds := AABB(Vector3(0.75, -2.68, 3.2), Vector3.ZERO)
	var lanes: Array[Dictionary] = [
		{
			"transform": Transform3D(Basis.IDENTITY, Vector3(-0.53, -2.65, 6.0)),
			"anchor_world": Vector3(-0.53, -2.65, 6.0),
			"bounds_world": lane0_bounds,
			"velocity": Vector3.ZERO,
			"s": 24.0,
			"leading_part_id": "far_ball",
		},
		{
			"transform": Transform3D(Basis.IDENTITY, Vector3(0.75, -2.65, 3.2)),
			"anchor_world": Vector3(0.75, -2.65, 3.2),
			"bounds_world": lane1_bounds,
			"velocity": Vector3.ZERO,
			"s": 12.8,
			"leading_part_id": "sponge",
		},
	]
	var snapshot_before := lanes.duplicate(true)
	rig.update(pixels, game.snapshot(), 0.0, lanes)
	rig.update(pixels, game.snapshot(), 0.60, lanes)
	var camera := pixels.cameras[0]
	for corner: int in 8:
		assert_bool(camera.is_position_in_frustum(lane0_bounds.get_endpoint(corner))).is_true()
	assert_bool(camera.is_position_in_frustum(lanes[1].anchor_world)).is_true()
	# 模拟领先部件瞬间切换（+2.5m 跳变）：单步平滑过渡，不瞬间硬切，也不改写遥测与 s。
	var before_cam := camera.transform.origin
	lanes[0]["anchor_world"] = Vector3(-0.53, -2.65, 8.5)
	lanes[0]["s"] = 34.0
	lanes[0]["leading_part_id"] = "overtaker"
	var jumped_copy := lanes.duplicate(true)
	rig.update(pixels, game.snapshot(), DuelRace.STEP, lanes)
	var smooth_cam := camera.transform.origin
	var snapped_rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
	var snapped_pixels := _pixels(Vector2(360, 640))
	snapped_rig.update(snapped_pixels, game.snapshot(), 0.0, lanes)
	snapped_rig.update(snapped_pixels, game.snapshot(), 0.60, lanes)
	snapped_rig.update(snapped_pixels, game.snapshot(), 0.0, lanes)
	var snapped_cam := snapped_pixels.cameras[0].transform.origin
	assert_float(smooth_cam.z).is_greater(before_cam.z)
	assert_float(smooth_cam.z).is_less(snapped_cam.z)
	assert_bool(camera.is_position_in_frustum(lanes[0].anchor_world)).is_true()
	assert_bool(camera.is_position_in_frustum(lanes[1].anchor_world)).is_true()
	assert_array(lanes).is_equal(jumped_copy)
	assert_float(lanes[0].s).is_equal(34.0)
	assert_vector(lanes[0].anchor_world).is_equal(Vector3(-0.53, -2.65, 8.5))
	assert_float(snapshot_before[0].s).is_equal(24.0)


func test_portrait_chase_rolls_with_lead_and_caps_detached_parts() -> void:
	var game := _tabletop()
	_race(game)
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_bool(race.prepare(723, 1, game.placement())).is_true()
	var lanes := [race.telemetry(0), race.telemetry(1)]
	for size: Vector2 in [Vector2(360, 640), Vector2(390, 844)]:
		var pixels := _pixels(size)
		var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
		for leader: int in 2:
			for i: int in 2:
				var lane: Dictionary = lanes[i]
				var z := 8.5 if i == leader else 3.2
				lane.anchor_world = Vector3(DuelTrack.CENTERS[i], -2.65, z)
				lane.transform.origin = lane.anchor_world
				lane.bounds_world = AABB(lane.anchor_world, Vector3.ZERO)
				lane.s = z / DuelTrack.UNIT
			var ahead: Dictionary = lanes[leader]
			var end: Vector3 = ahead.anchor_world
			ahead.bounds_world = AABB(end - Vector3.BACK * 0.48, Vector3.BACK * 0.48)
			rig.update(pixels, game.snapshot(), 0.0, lanes)
			rig.update(pixels, game.snapshot(), 0.6, lanes)
			var cam := pixels.cameras[0]
			var framed := cam.transform
			var roll := rad_to_deg(Vector3.BACK.signed_angle_to(cam.basis.x, cam.basis.z))
			assert_float(roll).is_equal_approx(47.9 if leader == 0 else -47.9, 0.1)
			ahead.bounds_world = AABB(end - Vector3.BACK * 8.0, Vector3.BACK * 8.0)
			rig.update(pixels, game.snapshot(), 0.0, lanes)
			assert_bool(cam.transform.is_equal_approx(framed)).is_true()
			assert_bool(cam.is_position_in_frustum(ahead.bounds_world.position)).is_false()
			for lane: Dictionary in lanes:
				assert_bool(cam.is_position_in_frustum(lane.anchor_world)).is_true()
				var point := cam.unproject_position(lane.anchor_world) * pixels.pixel_scale
				assert_float(point.y).is_between(144.0, size.y - 144.0)


func test_same_cell_dual_cameras_and_rulers_align_to_latched_anchor_world() -> void:
	var game := _tabletop()
	_race(game)
	var anchor0 := Vector3(-0.53, -DuelTrack.DROP + 0.04, 30.25 * DuelTrack.UNIT)
	var anchor1 := Vector3(0.95, -DuelTrack.DROP + 0.04, 30.65 * DuelTrack.UNIT)
	var settled := game.settle(30.25, 30.65, false, false, "far_ball", "ai_far", anchor0, anchor1)
	assert_bool(settled).is_true()
	assert_int(game.snapshot().phase).is_equal(PHASE.SAME_CELL)
	# 故意令 transform.origin 与锁存 anchor_world 错位，验证双机位与标尺严格对齐 anchor_world。
	var lanes: Array[Dictionary] = [
		{
			"transform": Transform3D(
				Basis.IDENTITY,
				Vector3(-0.95, -DuelTrack.DROP + 0.04, 20.0 * DuelTrack.UNIT),
			),
			"anchor_world": anchor0,
			"bounds_world": AABB(anchor0, Vector3.ZERO),
			"velocity": Vector3.ZERO,
			"s": 30.25,
			"leading_part_id": "far_ball",
		},
		{
			"transform": Transform3D(
				Basis.IDENTITY,
				Vector3(0.55, -DuelTrack.DROP + 0.04, 21.0 * DuelTrack.UNIT),
			),
			"anchor_world": anchor1,
			"bounds_world": AABB(anchor1, Vector3.ZERO),
			"velocity": Vector3.ZERO,
			"s": 30.65,
			"leading_part_id": "ai_far",
		},
	]
	var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
	var pixels := _pixels(Vector2(360, 640))
	rig.update(pixels, game.snapshot(), 0.0, lanes)
	assert_bool(pixels.split).is_true()
	for lane: int in 2:
		var anchor: Vector3 = lanes[lane].anchor_world
		var cam := pixels.cameras[lane]
		var expected_start := cam.unproject_position(anchor) * pixels.pixel_scale
		var wrong_start := cam.unproject_position(lanes[lane].transform.origin) * pixels.pixel_scale
		var stop_world := Vector3(anchor.x, anchor.y, DuelTrack.END)
		var expected_end := cam.unproject_position(stop_world) * pixels.pixel_scale
		assert_vector(pixels.pin_position(lane)).is_equal_approx(
			expected_start,
			Vector2(0.01, 0.01),
		)
		assert_float(pixels.pin_position(lane).distance_to(wrong_start)).is_greater(10.0)
		var ruler := pixels.ruler_points(lane)
		assert_int(ruler.size()).is_equal(4)
		assert_vector(ruler[0]).is_equal_approx(expected_start, Vector2(0.01, 0.01))
		assert_vector(ruler[1]).is_equal_approx(expected_end, Vector2(0.01, 0.01))
		assert_float(expected_end.x).is_between(295.0, 330.0)
		assert_float(expected_start.y).is_between(195.0 if lane == 1 else 120.0, 255.0)
		var projected := cam.unproject_position(anchor + Vector3.BACK * 0.2)
		assert_float(projected.x * pixels.pixel_scale - expected_start.x).is_greater(40.0)
	var stop0 := pixels.ruler_points(0)[1]
	var stop1 := pixels.ruler_points(1)[1]
	assert_float(stop0.x).is_equal_approx(stop1.x, 0.01)


func test_same_cell_respects_notch_event_bar_and_seam_without_moving_right_stop() -> void:
	for size: Vector2 in [Vector2(360, 640), Vector2(390, 844)]:
		var pixels := _pixels(size)
		var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
		var window := Vector2(59 + 124 + 36, size.y * 0.5 - 26)
		rig.split_window = window
		for scores: Vector2 in [Vector2(30.72, 30.11), Vector2(34.45, 34.10)]:
			var game := _tabletop()
			_race(game)
			assert_bool(game.settle(scores.x, scores.y, true)).is_true()
			var lanes := _stationary_lanes(scores)
			rig.update(pixels, game.snapshot(), 0, lanes)
			var pin := pixels.pin_position(1)
			assert_float(pin.y - 7).is_greater(window.x)
			assert_float(pin.y + 7).is_less(window.y)
			var bounds: AABB = lanes[1].bounds_world
			for i: int in 8:
				var p := pixels.cameras[1].unproject_position(bounds.get_endpoint(i))
				assert_float(p.y * pixels.pixel_scale).is_between(window.x, window.y)
			var player_stop := pixels.ruler_points(0)[1]
			var opponent_stop := pixels.ruler_points(1)[1]
			assert_float(opponent_stop.x).is_equal_approx(player_stop.x, 0.001)
			assert_float(opponent_stop.y).is_equal_approx(pin.y, 0.001)


func test_racing_to_result_preserves_first_frame_and_eases_into_hud_clearance() -> void:
	for size: Vector2 in [Vector2(360, 640), Vector2(390, 844)]:
		for delta: float in [0.0, DuelRace.STEP]:
			var game := _tabletop()
			_race(game)
			var pixels := _pixels(size)
			var rig := auto_free(DuelCameraRig.new()) as DuelCameraRig
			var lanes := _stationary_lanes(Vector2(24.8, 20.4))
			for i: int in 60:
				rig.update(pixels, game.snapshot(), DuelRace.STEP, lanes)
			var camera := pixels.cameras[0]
			var racing := camera.transform
			assert_bool(game.settle(24.8, 20.4, true)).is_true()
			rig.update(pixels, game.snapshot(), delta, lanes)
			assert_bool(camera.transform.is_equal_approx(racing)).is_true()
			for i: int in 45:
				var last := camera.position
				rig.update(pixels, game.snapshot(), DuelRace.STEP, lanes)
				assert_float(camera.position.distance_to(last)).is_less(0.20)
				for lane: Dictionary in lanes:
					assert_bool(camera.is_position_in_frustum(lane.anchor_world)).is_true()
			assert_float(camera.position.distance_to(racing.origin)).is_greater(0.5)
			for lane: Dictionary in lanes:
				var pin := camera.unproject_position(lane.anchor_world) * pixels.pixel_scale
				assert_float(pin.y).is_between(260.0, size.y - 100.0)


func test_stage_hud_ignores_anomalous_or_nan_race_telemetry() -> void:
	var game := _tabletop()
	_race(game)
	var hud := _hud()
	hud.present(game.snapshot())
	hud.update_race({ "s": 12.0, "hit_wall": false }, { "s": 10.0, "hit_wall": false })
	var lead := hud.find_child("Lead", true, false) as Label
	var before_text := lead.text
	assert_str(before_text).contains("玩家领先")
	hud.update_race(
		{ "s": NAN, "hit_wall": false, "anomaly": true },
		{ "s": 10.0, "hit_wall": false, "anomaly": false },
	)
	assert_str(lead.text).is_equal(before_text)
	assert_bool("nan" in lead.text.to_lower()).is_false()


func test_stage_cues_preserve_safe_area_and_reduced_motion_across_phone_sizes() -> void:
	for size: Vector2 in [Vector2(360, 640), Vector2(390, 844)]:
		for reduced: bool in [false, true]:
			var game := _game()
			game.start_match()
			game.advance()
			_pick(game)
			game.confirm()
			game.advance_tabletop(8)
			var race := auto_free(DuelRace.new()) as DuelRace
			add_child(race)
			assert_bool(race.prepare(723, 1, game.placement())).is_true()
			game.advance()
			var hud := _hud(size)
			hud.reduced_motion = reduced
			_check_layout(hud, game, PHASE.PREPARE)
			hud.set_countdown(2.4)
			var lights := _node(hud, "StartLights") as Control
			assert_object(lights).is_not_null()
			assert_bool(lights.visible).is_true()
			assert_int(lights.lit_count).is_equal(1)
			if reduced:
				assert_float(lights.pulse).is_equal(0.0)
			game.release()
			_check_layout(hud, game, PHASE.RACING)
			var lanes := [race.telemetry(0), race.telemetry(1)]
			lanes[0]["s"] = 33.0
			lanes[0]["hit_wall"] = true
			lanes[1]["s"] = 32.0
			lanes[1]["hit_wall"] = true
			hud.update_race(lanes[0], lanes[1])
			hud.advance_time(0.10)
			var cue0 := _node(hud, "WallCue0") as Control
			var cue1 := _node(hud, "WallCue1") as Control
			assert_bool(cue0.visible).is_true()
			assert_bool(cue1.visible).is_true()
			if reduced:
				assert_vector(cue0.scale).is_equal(Vector2.ONE)
				assert_vector(cue1.scale).is_equal(Vector2.ONE)
			var margin := 8 if size.x < 375 else 16
			var safe := Rect2(margin, 12, size.x - margin * 2, size.y - 28)
			assert_bool(safe.encloses(cue0.get_global_rect())).is_true()
			assert_bool(safe.encloses(cue1.get_global_rect())).is_true()
			assert_bool(cue0.get_global_rect().intersects(cue1.get_global_rect())).is_false()
			var mute := _node(hud, "Mute") as Control
			assert_object(mute).is_not_null()
			var mute_rect := mute.get_global_rect()
			assert_bool(cue0.get_global_rect().intersects(mute_rect)).is_false()
			game.settle(32.5, 25.0, true, false)
			_check_layout(hud, game, PHASE.ROUND_RESULT)
			hud.advance_time(0.12)
			var verdict := _node(hud, "Verdict") as Control
			if reduced:
				assert_vector(verdict.scale).is_equal(Vector2.ONE)
			else:
				assert_float(verdict.scale.x).is_greater(1.0)
			hud.advance_time(0.24)
			var wall_badge := _node(hud, "BadgeWall") as Control
			if reduced:
				assert_vector(wall_badge.scale).is_equal(Vector2.ONE)
			else:
				assert_float(wall_badge.scale.x).is_greater(1.0)


func test_reduced_descent_has_clear_view_above_the_launch_curve() -> void:
	var film := DuelOpeningFilm.new()
	var lowest := INF
	for frame: int in range(40, 98):
		var ball := film.pose(frame, 0).origin
		var camera: Transform3D = film.camera_at(frame, 390.0 / 844, true).transform
		# 球心在视锥内仍可能被台面挡住。沿视线检查玩家轨道内的每一段。
		for i: int in range(1, 25):
			var p := ball.lerp(camera.origin, i / 24.0)
			if absf(p.x - DuelTrack.CENTERS[0]) > DuelTrack.WIDTH * 0.5:
				break
			var track := DuelTrack.frame(DuelTrack.distance_at(p.z))
			lowest = minf(lowest, p.y - track.origin.y)
	assert_float(lowest).is_greater(0.0)


func _projected_radius(camera: Camera3D, center: Vector3) -> float:
	var edge := center + camera.basis.x * 0.0815
	return camera.unproject_position(center).distance_to(camera.unproject_position(edge))


func _stationary_lanes(scores: Vector2) -> Array[Dictionary]:
	var lanes: Array[Dictionary] = []
	for i: int in 2:
		var anchor := Vector3(DuelTrack.CENTERS[i], -DuelTrack.DROP, scores[i] * DuelTrack.UNIT)
		var box := AABB(anchor - Vector3(0.1, 0.0, 0.1), Vector3(0.2, 0.15, 0.2))
		lanes.append(
			{
				"anchor_world": anchor,
				"transform": Transform3D(Basis.IDENTITY, anchor),
				"bounds_world": box,
				"leading_part_id": "base",
				"velocity": Vector3.ZERO,
				"s": scores[i],
			}
		)
	return lanes


func _different_items_at_reveal() -> DuelMatch:
	var game := _tabletop()
	_pick(game)
	game.confirm()
	game.advance_tabletop(8)
	if game.snapshot().revealed.player == game.snapshot().revealed.ai:
		game = _tabletop()
		assert_bool(game.pick_up(game.snapshot().player_remaining[1])).is_true()
		assert_bool(game.drag(true) and game.drop() and game.confirm()).is_true()
		game.advance_tabletop(8)
	assert_str(game.snapshot().revealed.player).is_not_equal(game.snapshot().revealed.ai)
	return game


func _pixels(size: Vector2) -> DuelPixelViewport:
	var pixels := auto_free(DuelPixelViewport.new()) as DuelPixelViewport
	pixels.size = size
	add_child(pixels)
	return pixels


func _face(hud: DuelStageHud, lane: int) -> Control:
	var layer := _node(hud, "Mute").get_parent()
	var faces: Array[Control] = []
	for child: Control in layer.get_children():
		if child.size == Vector2(64, 64) and child.get_child_count() == 1:
			faces.append(child.get_child(0))
	return faces[lane]


func _check_layout(hud: DuelStageHud, game: DuelMatch, phase: int) -> void:
	var view := game.snapshot()
	assert_int(view.phase).is_equal(phase)
	hud.present(view, game.player_selection())
	var targets: Array[Rect2] = []
	var margin := 8 if hud.size.x < 375 else 16
	var safe := Rect2(margin, 12, hud.size.x - margin * 2, hud.size.y - 28)
	var show_ball := phase in [PHASE.TABLETOP, PHASE.PREPARE]
	assert_bool(hud.trackball_slot().visible).is_equal(show_ball)
	assert_bool(hud.drop_zone_slot().visible).is_equal(phase == PHASE.TABLETOP)
	if show_ball:
		targets.append(hud.trackball_slot().get_global_rect())
		assert_bool(safe.encloses(targets[0])).is_true()
	var mute := false
	for button: Button in hud.find_children("*", "Button", true, false):
		if not button.is_visible_in_tree():
			continue
		var rect := button.get_global_rect()
		var failure := "%s 越界 %s" % [button.name, rect]
		assert_bool(safe.encloses(rect)).override_failure_message(failure).is_true()
		assert_bool(rect.size.x >= 44 and rect.size.y >= 44).is_true()
		for other: Rect2 in targets:
			assert_bool(rect.intersects(other)).is_false()
		targets.append(rect)
		if button.name == "Mute":
			mute = true
			assert_vector(rect.size).is_equal(Vector2(44, 44))
			assert_float(rect.position.x).is_equal(
				safe.end.x - 44 if phase == PHASE.MENU else safe.position.x
			)
	assert_bool(mute).is_equal(phase not in [PHASE.VS, PHASE.MATCH_RESULT])
	for label: Label in hud.find_children("*", "Label", true, false):
		if not label.is_visible_in_tree() or label.text.is_empty():
			continue
		var font := label.get_theme_font("font")
		var px := label.get_theme_font_size("font_size")
		assert_int(px).is_greater_equal(11)
		var ink := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
		var info := "%s %s 阶段 %d，文字 %s 超出 %s" % [hud.size, label.text, phase, ink, label.size]
		assert_bool(ink.x <= label.size.x).override_failure_message(info).is_true()
		if label.get_parent().get_parent() is BoxContainer:
			continue
		var left := 0.0 if label.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT else 0.5
		var offset := (label.size - ink) * Vector2(left, 0.5)
		var bounds := label.get_global_transform() * Rect2(offset, ink)
		assert_bool(safe.encloses(bounds)).override_failure_message(info).is_true()
		for other: Rect2 in targets:
			var hit := "%s %s 与 %s 重叠" % [label.text, bounds, other]
			assert_bool(bounds.intersects(other)).override_failure_message(hit).is_false()
		targets.append(bounds)


func _hud(size: Vector2 = Vector2(360, 640)) -> DuelStageHud:
	var hud := auto_free(DuelStageHud.new()) as DuelStageHud
	hud.size = size
	add_child(hud)
	return hud


func _game() -> DuelMatch:
	return DuelMatch.new(DuelItems.validated_fixture_ids(), 723)


func _tabletop() -> DuelMatch:
	var game := _game()
	assert_bool(game.start_match() and game.advance()).is_true()
	return game


func _pick(game: DuelMatch) -> void:
	assert_bool(game.pick_up(game.snapshot().player_remaining[0])).is_true()
	assert_bool(game.drag(true) and game.drop()).is_true()


func _race(game: DuelMatch) -> void:
	_pick(game)
	assert_bool(game.confirm() and game.advance_tabletop(8)).is_true()
	assert_bool(game.advance() and game.release()).is_true()


func _node(root: Node, key: String) -> Node:
	return root.find_child(key, true, false)


func _text(root: Node) -> String:
	var values := PackedStringArray()
	for label: Label in root.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			values.append(label.text)
	return " ".join(values)
