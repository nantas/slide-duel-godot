extends GdUnitTestSuite

const SIZES := [Vector2(360, 640), Vector2(390, 844)]
const SAMPLES := {
	"nunchaku": { "tier": DuelPool.Tier.WEAK, "poses": ["nunchaku_flat"] },
	"hotdog": { "tier": DuelPool.Tier.MEDIUM, "poses": ["hotdog_cradled"] },
}


func test_hud_and_stage_palette_matches_impeccable_design() -> void:
	var path := ProjectSettings.globalize_path("res://../.impeccable/design.json")
	var design: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var colors: Dictionary = design.extensions.colorMeta
	var tokens := {
		"action-yellow": DuelVisuals.YELLOW,
		"action-yellow-lip": DuelVisuals.YELLOW_LIP,
		"arena-cobalt": DuelVisuals.BLUE,
		"arena-cobalt-lip": DuelVisuals.BLUE_LIP,
		"player-sky": DuelVisuals.SKY,
		"opponent-orange": DuelVisuals.ORANGE,
		"semantic-win": DuelVisuals.WIN,
		"semantic-upset": DuelVisuals.UPSET,
		"semantic-wall": DuelVisuals.WALL,
		"semantic-tie": DuelVisuals.TIE,
		"studio-indigo": DuelVisuals.INDIGO,
		"studio-indigo-deep": DuelVisuals.INK,
		"studio-indigo-line": DuelVisuals.LINE,
		"control-navy": DuelVisuals.NAVY,
		"surface-ivory": DuelVisuals.IVORY,
		"surface-ivory-lip": DuelVisuals.IVORY_LIP,
		"bubble-white": Color.WHITE,
		"text-secondary": DuelVisuals.MUTED,
	}
	for id: String in tokens:
		var color: Color = tokens[id]
		assert_str("#" + color.to_html(false)).is_equal(colors[id].tonalRamp[0])


func test_first_browser_sound_press_enables_audio_before_toggling_mute() -> void:
	var hud := _hud(SIZES[0])
	hud.waiting_for_audio = true
	var game := DuelMatch.new(DuelItems.validated_fixture_ids(), 723)
	hud.present(game.snapshot(), { }, true)
	assert_bool(_text(hud).contains("开启声音")).is_true()
	var mute := _node(hud, "Mute") as Button
	mute.pressed.emit()
	assert_bool(hud.muted).is_false()
	assert_str(mute.accessibility_name).is_equal("静音")
	mute.pressed.emit()
	assert_bool(hud.muted).is_true()
	assert_str(mute.accessibility_name).is_equal("取消静音")


func test_matching_rules_and_tabletop_tool_row_remain_clear_of_touch_targets() -> void:
	for viewport: Vector2 in SIZES:
		var hud := _hud(viewport)
		var game := _game()
		hud.present(game.snapshot())
		assert_bool(_text(hud).contains("匹配对手中…")).is_true()
		assert_bool(_node(hud, "Shot1").visible).is_true()
		hud.advance_time(2.9)
		assert_bool(_node(hud, "StartBanner").visible).is_true()
		assert_bool(_text(hud).contains("重力对决开始！")).is_true()
		game.advance()
		game.advance_tabletop(8.0)
		game.pick_up("nunchaku")
		hud.present(game.snapshot(), game.player_selection())
		assert_bool(_text(hud).contains("规则提示 1/4")).is_true()
		hud.set_drag_zone("ramp")
		assert_bool(_text(hud).contains("松手试滑")).is_true()
		var mute := _node(hud, "Mute").get_global_rect()
		var held := _node(hud, "ItemTip").get_global_rect()
		var ramp_hint := _node(hud, "RampHint").get_global_rect()
		assert_float(held.get_center().y).is_equal(mute.get_center().y)
		assert_bool(held.intersects(mute)).is_false()
		assert_bool(held.intersects(ramp_hint)).is_false()
		assert_bool(held.intersects(_node(hud, "Bubble").get_global_rect())).is_false()
		assert_bool(ramp_hint.intersects(_node(hud, "Bubble").get_global_rect())).is_false()
		var dock := hud.pose_anchor_rect()
		assert_vector(dock.size).is_equal(Vector2(48, 48))
		assert_bool(hud.safe_rect().encloses(dock)).is_true()
		assert_float(dock.end.y).is_less_equal(viewport.y - hud.safe_insets.w)
		assert_float(dock.end.y).is_less(viewport.y * (1.0 - 0.11))
		game.drag(true)
		game.drop()
		hud.present(game.snapshot(), game.player_selection())
		assert_object(hud.find_child("ItemTip", true, false)).is_null()
		var card := _node(hud, "ConfirmCard").get_global_rect()
		assert_float(card.get_center().y).is_equal_approx(viewport.y * 0.54, 1.0)
		assert_str(_node(hud, "Confirm").text).is_equal("确认出场")
		assert_bool(card.encloses(_node(hud, "Cancel").get_global_rect())).is_true()
		assert_bool(card.encloses(_node(hud, "Confirm").get_global_rect())).is_true()


func test_multibody_and_hotdog_rates_persist_through_prepare_with_header_timer() -> void:
	for id: String in SAMPLES:
		var game := _game()
		game.advance()
		_reveal(game, id)
		var hud := _hud(SIZES[0])
		var pair: Dictionary = game.snapshot().revealed
		hud.winrate_table[pair.player + "__" + pair.ai] = 0.21
		for stage: int in [DuelMatch.Phase.REVEAL, DuelMatch.Phase.PREPARE]:
			assert_int(game.snapshot().phase).is_equal(stage)
			hud.present(game.snapshot())
			var text := _text(hud)
			assert_bool(text.contains("基础胜率，不含摆放与旋转")).is_true()
			assert_bool(text.contains("玩家 50%" if pair.player == pair.ai else "玩家 21%")).is_true()
			assert_bool(text.contains("对手 50%" if pair.player == pair.ai else "对手 79%")).is_true()
			assert_str(_node(hud, "Bubble").text).is_equal(
				"对手本轮：" + DuelItems.get_item(pair.ai).display_name
			)
			if stage == DuelMatch.Phase.REVEAL:
				game.advance()
		hud.set_countdown(2.7)
		var countdown := _node(hud, "Countdown")
		assert_str(countdown.text).is_equal("3s")
		assert_float(countdown.get_global_rect().end.y).is_less(
			_node(hud, "Mute").global_position.y
		)


func test_anomaly_offers_one_retry_and_regular_settlement_only_advances_on_time() -> void:
	var game := _game()
	game.advance()
	_reveal(game, "nunchaku")
	game.advance()
	game.release()
	var hud := _hud(SIZES[0])
	var events: Array[String] = []
	hud.action.connect(events.append)
	hud.present(game.snapshot())
	assert_bool(hud.has_method("show_retry")).is_true()
	hud.show_retry()
	hud.show_retry()
	hud.size = SIZES[1]
	assert_bool(_text(hud).contains("不计分")).is_true()
	var retry := _node(hud, "Retry") as Button
	assert_str(retry.text).is_equal("重新投放")
	assert_int(hud.find_children("*", "Button", true, false).size()).is_equal(2)
	retry.pressed.emit()
	assert_array(events).is_equal(["retry"])
	game.settle(30, 20, true)
	hud.present(game.snapshot())
	assert_object(hud.find_child("Retry", true, false)).is_null()
	assert_object(hud.find_child("Advance", true, false)).is_null()
	hud.advance_time(2.49)
	assert_array(events).is_equal(["retry"])
	hud.advance_time(0.01)
	hud.advance_time(3)
	assert_array(events).is_equal(["retry", "advance"])


func test_same_cell_preserves_score_events_and_precise_distance_then_side_by_side_rematch() -> void:
	var game := _game()
	var hud := _hud(SIZES[0])
	for index: int in 3:
		game.advance()
		_reveal(game, game.snapshot().player_remaining[0])
		game.advance()
		game.release()
		game.settle(30.72, 30.11, true)
		hud.present(game.snapshot())
		var text := _text(hud)
		assert_bool(text.contains("同一格，精确比较")).is_true()
		assert_bool(text.contains("撞板反弹")).is_true()
		assert_bool(text.contains("30.72u") and text.contains("30.11u")).is_true()
		assert_bool(text.contains("%d : 0" % (index + 1))).is_true()
		assert_bool(text.contains("4.28u")).is_false()
		assert_bool(_node(hud, "Mute").visible).is_true()
	game.advance()
	hud.present(game.snapshot())
	assert_bool(_text(hud).contains("逐轮战绩")).is_true()
	var rematch := _node(hud, "Rematch").get_global_rect()
	var menu := _node(hud, "Menu").get_global_rect()
	assert_float(menu.get_center().y).is_equal(rematch.get_center().y)
	assert_float(menu.position.x).is_greater(rematch.end.x)


func test_prepare_start_lights_sync_with_final_three_seconds_and_avoid_header_overlap() -> void:
	for viewport: Vector2 in SIZES:
		for reduced: bool in [false, true]:
			var game := _game()
			game.advance()
			_reveal(game, "nunchaku")
			game.advance()
			var view := game.snapshot()
			view["nickname"] = "WWWWWWWWWWWW"
			var hud := _hud(viewport)
			hud.reduced_motion = reduced
			hud.present(view)
			var lights := _node(hud, "StartLights")
			assert_object(lights).is_not_null()
			hud.set_countdown(4.2)
			assert_bool(lights.visible).is_false()
			assert_str(_node(hud, "Countdown").text).is_equal("5s")
			hud.set_countdown(3.0)
			assert_bool(lights.visible).is_true()
			assert_int(lights.lit_count).is_equal(1)
			assert_str(_node(hud, "Countdown").text).is_equal("3s")
			if reduced:
				assert_float(lights.pulse).is_equal(0.0)
			else:
				assert_float(lights.pulse).is_greater(0.0)
			hud.set_countdown(2.70)
			assert_float(lights.pulse).is_equal(0.0)
			# 缩放重建不重播已过去的整秒拍点脉冲。
			hud.size = Vector2(viewport.x + 4, viewport.y)
			lights = _node(hud, "StartLights")
			assert_bool(lights.visible).is_true()
			assert_int(lights.lit_count).is_equal(1)
			assert_float(lights.pulse).is_equal(0.0)
			hud.set_countdown(1.9)
			assert_int(lights.lit_count).is_equal(2)
			assert_str(_node(hud, "Countdown").text).is_equal("2s")
			hud.set_countdown(0.6)
			assert_int(lights.lit_count).is_equal(3)
			assert_str(_node(hud, "Countdown").text).is_equal("1s")
			var light_rect := lights.get_global_rect()
			assert_bool(light_rect.intersects(_node(hud, "Countdown").get_global_rect())).is_false()
			assert_bool(light_rect.intersects(_node(hud, "Mute").get_global_rect())).is_false()
			for label: Label in hud.find_children("*", "Label", true, false):
				if label.is_visible_in_tree() and not label.text.is_empty():
					assert_bool(light_rect.intersects(label.get_global_rect())).is_false()
			# 归零释放切入 RACING 后起跑灯自动移除。
			game.release()
			hud.present(game.snapshot())
			assert_object(_node(hud, "StartLights")).is_null()


func test_wall_cues_track_first_hit_per_lane_during_mute_and_retry() -> void:
	var game := _game()
	game.advance()
	_reveal(game, "nunchaku")
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_bool(race.prepare(723, 1, game.placement())).is_true()
	game.advance()
	game.release()
	var hud := _hud(SIZES[0])
	hud.set_muted(true)
	hud.present(game.snapshot())
	var cue0 := _node(hud, "WallCue0")
	var cue1 := _node(hud, "WallCue1")
	assert_object(cue0).is_not_null()
	assert_object(cue1).is_not_null()
	assert_bool(cue0.visible).is_false()
	assert_bool(cue1.visible).is_false()
	var lanes := [race.telemetry(0), race.telemetry(1)]
	lanes[0]["s"] = 28.0
	lanes[0]["hit_wall"] = false
	lanes[1]["s"] = 27.0
	lanes[1]["hit_wall"] = false
	hud.update_race(lanes[0], lanes[1])
	assert_bool(cue0.visible).is_false()
	assert_bool(cue1.visible).is_false()
	# 静音下玩家首次撞板点亮左侧提示，且仅首次记录。
	lanes[0]["s"] = 34.0
	lanes[0]["hit_wall"] = true
	lanes[1]["s"] = 29.0
	hud.update_race(lanes[0], lanes[1])
	assert_bool(cue0.visible).is_true()
	assert_bool(cue1.visible).is_false()
	assert_bool(_text(hud).contains("玩家撞板")).is_true()
	assert_bool(_node(hud, "Bubble").visible).is_false()
	hud.advance_time(0.8)
	lanes[0]["s"] = 32.0
	lanes[1]["s"] = 34.5
	lanes[1]["hit_wall"] = true
	hud.update_race(lanes[0], lanes[1])
	assert_bool(cue0.visible).is_true()
	assert_bool(cue1.visible).is_true()
	assert_bool(_text(hud).contains("对手撞板")).is_true()
	assert_bool(_node(hud, "Bubble").visible).is_true()
	var rect0 := cue0.get_global_rect()
	var rect1 := cue1.get_global_rect()
	assert_float(rect0.end.x).is_less(rect1.position.x)
	assert_bool(rect0.intersects(_node(hud, "Mute").get_global_rect())).is_false()
	assert_bool(rect1.intersects(_node(hud, "Bubble").get_global_rect())).is_false()
	for name_key: String in ["Lead", "Lane0", "Lane1"]:
		var r := _node(hud, name_key).get_global_rect()
		assert_bool(rect0.intersects(r)).is_false()
		assert_bool(rect1.intersects(r)).is_false()
	# 玩家侧撞板已满 1.4s 隐藏，对手侧仍可见；缩放重建不重播已隐藏的提示。
	hud.advance_time(0.65)
	assert_bool(cue0.visible).is_false()
	assert_bool(cue1.visible).is_true()
	hud.size = SIZES[1]
	assert_bool(_node(hud, "WallCue0").visible).is_false()
	assert_bool(_node(hud, "WallCue1").visible).is_true()
	# 双方同时撞板 + 重试后彻底清空不残留。
	game.retry_placement()
	hud.present(game.snapshot())
	game.release()
	hud.present(game.snapshot())
	var both := [race.telemetry(0), race.telemetry(1)]
	both[0]["s"] = 34.0
	both[0]["hit_wall"] = true
	both[1]["s"] = 34.0
	both[1]["hit_wall"] = true
	hud.update_race(both[0], both[1])
	assert_bool(_node(hud, "WallCue0").visible).is_true()
	assert_bool(_node(hud, "WallCue1").visible).is_true()
	hud.show_retry()
	game.retry_placement()
	hud.present(game.snapshot())
	game.release()
	hud.present(game.snapshot())
	assert_bool(_node(hud, "WallCue0").visible).is_false()
	assert_bool(_node(hud, "WallCue1").visible).is_false()


func test_round_result_distinguishes_winner_beats_and_clears_exact_tie() -> void:
	# 玩家胜（含撞板与爆冷，分别在 0.32s 与 0.58s 拍点强调）。
	var game := _game()
	game.advance()
	_reveal(game, "nunchaku")
	var pair: Dictionary = game.snapshot().revealed
	game.advance()
	game.release()
	game.settle(32.0, 24.0, true, false)
	var hud := _hud(SIZES[0])
	if pair.player != pair.ai:
		hud.winrate_table[pair.player + "__" + pair.ai] = 0.20
	hud.present(game.snapshot())
	var verdict := _node(hud, "Verdict") as Label
	var accent := _node(hud, "WinnerAccent") as Panel
	assert_object(accent).is_not_null()
	assert_bool(accent.visible).is_true()
	assert_str(verdict.get_theme_color("font_color").to_html(false)).is_equal(
		DuelVisuals.SKY.to_html(false)
	)
	hud.advance_time(0.12)
	assert_float(verdict.scale.x).is_greater(1.0)
	hud.advance_time(0.24)
	assert_vector(verdict.scale).is_equal(Vector2.ONE)
	var wall_badge := _node(hud, "BadgeWall")
	assert_object(wall_badge).is_not_null()
	assert_float(wall_badge.scale.x).is_greater(1.0)
	if pair.player != pair.ai:
		var upset_badge := _node(hud, "BadgeUpset")
		assert_object(upset_badge).is_not_null()
		assert_vector(upset_badge.scale).is_equal(Vector2.ONE)
		hud.advance_time(0.28)
		assert_float(upset_badge.scale.x).is_greater(1.0)
	# 缩放重建后已过拍点不重播。
	hud.advance_time(0.50)
	hud.size = SIZES[1]
	assert_vector(_node(hud, "Verdict").scale).is_equal(Vector2.ONE)
	assert_vector(_node(hud, "BadgeWall").scale).is_equal(Vector2.ONE)
	# 对手胜：橙色归属。
	game.advance()
	_reveal(game, game.snapshot().player_remaining[0])
	game.advance()
	game.release()
	game.settle(18.0, 30.0)
	hud.present(game.snapshot())
	verdict = _node(hud, "Verdict") as Label
	accent = _node(hud, "WinnerAccent") as Panel
	assert_bool(accent.visible).is_true()
	assert_str(verdict.get_theme_color("font_color").to_html(false)).is_equal(
		DuelVisuals.ORANGE.to_html(false)
	)
	# 平局：无胜方归属条、无胜方强调。
	game.advance()
	_reveal(game, game.snapshot().player_remaining[0])
	game.advance()
	game.release()
	game.settle(25.0, 25.0)
	hud.present(game.snapshot())
	verdict = _node(hud, "Verdict") as Label
	assert_str(verdict.text).is_equal("平局，重新投放")
	assert_str(verdict.get_theme_color("font_color").to_html(false)).is_equal(
		DuelVisuals.TIE.to_html(false)
	)
	assert_object(_node(hud, "WinnerAccent")).is_null()
	hud.advance_time(0.12)
	assert_vector(verdict.scale).is_equal(Vector2.ONE)


func _hud(viewport: Vector2) -> DuelStageHud:
	var hud := auto_free(DuelStageHud.new()) as DuelStageHud
	hud.size = viewport
	hud.safe_insets = Vector4(12, 32, 12, 36)
	add_child(hud)
	return hud


func _game() -> DuelMatch:
	var game := DuelMatch.new(DuelItems.validated_fixture_ids(), 723)
	assert_bool(game.start_match(SAMPLES)).is_true()
	return game


func _reveal(game: DuelMatch, id: String) -> void:
	assert_bool(game.pick_up(id) and game.drag(true) and game.drop()).is_true()
	assert_bool(game.confirm() and game.advance_tabletop(8)).is_true()


func _node(hud: DuelStageHud, key: String) -> Control:
	return hud.find_child(key, true, false) as Control


func _text(hud: DuelStageHud) -> String:
	var values := PackedStringArray()
	for label: Label in hud.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			values.append(label.text)
	return " ".join(values)
