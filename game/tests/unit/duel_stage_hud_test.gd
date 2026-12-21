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
		var dock := hud.trackball_slot().get_global_rect()
		assert_vector(dock.size).is_equal(Vector2(96, 96))
		assert_float(dock.end.y + 20).is_less_equal(viewport.y - hud.safe_insets.w)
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
