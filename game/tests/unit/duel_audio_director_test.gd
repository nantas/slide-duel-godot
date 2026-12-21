extends GdUnitTestSuite

const PHASE := DuelMatch.Phase
const SIDE := DuelMatch.Side

var _heard: Array[String] = []
var _intensities: Array[float] = []
var _paths: Array[String] = []
var _loads: Array[Callable] = []


func before_test() -> void:
	_heard.clear()
	_intensities.clear()
	_paths.clear()
	_loads.clear()


func test_two_part_items_have_pickup_impact_and_independent_slide_sounds() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.TABLETOP, 1, 1)
	audio.on_tabletop_pickup("hotdog")
	audio.on_tabletop_drag_confirm("hotdog")
	assert_array(_heard).is_equal(["itemGrab", "itemSelect"])
	audio.sync_stage(PHASE.RACING, 1, 1)
	for lane: int in 2:
		var id: String = ["hotdog", "nunchaku"][lane]
		audio.on_race_contact(lane, id, 1.2)
		audio.on_race_motion(lane, id, 4.0)
	assert_array(_heard).is_equal(["itemGrab", "itemSelect", "hotdog", "nunchaku"])
	var voices := _motions(audio)
	assert_array(voices).has_size(2)
	if voices.size() == 2:
		assert_float(voices[0].voice.center_hz).is_equal_approx(690.0, 0.01)
		assert_float(voices[1].voice.center_hz).is_equal_approx(1875.0, 0.01)


func test_tabletop_spawn_grace_is_per_item_and_surface() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.TABLETOP, 1, 1)
	audio.on_tabletop_reset("book", "init")
	audio.advance_clock(0.199)
	audio.on_tabletop_contact("book", "rail", 1.0, "real")
	audio.on_tabletop_contact("mug", "table", 1.0, "real")
	assert_array(_heard).is_empty()
	audio.advance_clock(0.001)
	audio.on_tabletop_contact("book", "rail", 1.0, "real")
	audio.advance_clock(0.799)
	audio.on_tabletop_contact("book", "table", 1.0, "real")
	audio.on_tabletop_contact("mug", "table", 1.0, "real")
	assert_array(_heard).is_equal(["book"])
	audio.advance_clock(0.001)
	audio.on_tabletop_contact("mug", "table", 1.0, "real")
	audio.on_tabletop_contact("book", "table", 1.0, "init")
	audio.on_tabletop_contact("book", "item", 1.0, "real")
	assert_array(_heard).is_equal(["book", "mug"])


func test_pickup_spin_confirm_and_resets_gate_real_contacts() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.TABLETOP, 1, 1)
	audio.on_tabletop_pickup("soap")
	audio.on_tabletop_contact("soap", "table", 1.0, "real")
	audio.on_tabletop_contact("mug", "rail", 1.0, "real")
	audio.on_tabletop_drag_confirm("soap")
	audio.sync_stage(PHASE.CONFIRM, 1, 1)
	audio.advance_clock(0.15)
	audio.on_tabletop_contact("soap", "rail", 1.0, "real")
	audio.on_confirm_waiting()
	assert_array(_heard).is_equal(["itemGrab", "soap", "itemSelect", "confirmWaiting"])
	audio.on_tabletop_reset("soap", "cancel_reset")
	audio.sync_stage(PHASE.TABLETOP, 1, 1)
	for reason: String in ["cancel_reset", "fall_reset"]:
		if reason == "fall_reset":
			audio.on_tabletop_reset("soap", reason)
		_heard.clear()
		audio.advance_clock(0.199)
		audio.on_tabletop_contact("soap", "table", 2.0, "real")
		assert_array(_heard).is_empty()
		audio.advance_clock(0.001)
		audio.on_tabletop_contact("soap", "table", 2.0, "real")
		assert_array(_heard).is_equal(["soap"])
	audio.sync_stage(PHASE.TABLETOP, 1, 2)
	audio.on_trackball_spin_start()
	audio.on_tabletop_contact("mug", "table", 1.0, "real")
	audio.on_tabletop_reset("book", "oob_return")
	audio.on_tabletop_contact("book", "rail", 1.0, "oob_return")
	assert_array(_heard).is_equal(["soap", "trackballSpin", "mug", "book"])


func test_delta_v_intensity_and_per_item_cooldown() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.TABLETOP, 1, 1)
	audio.advance_clock(1.0)
	for delta_v: float in [NAN, INF, -INF, -4.0, 0.0, 0.205, 0.37999]:
		audio.on_tabletop_contact("book", "table", delta_v, "real")
	assert_array(_heard).is_empty()
	audio.on_tabletop_contact("book", "table", 0.38, "real")
	audio.on_tabletop_contact("mug", "rail", 1.29, "real")
	audio.advance_clock(0.119)
	audio.on_tabletop_contact("book", "rail", 1.0, "real")
	audio.advance_clock(0.001)
	audio.on_tabletop_contact("book", "table", 8.0, "real")
	assert_array(_heard).is_equal(["book", "mug", "book"])
	assert_float(_intensities[0]).is_equal_approx(0.12, 0.00001)
	assert_float(_intensities[1]).is_equal_approx(0.56, 0.00001)
	assert_float(_intensities[2]).is_equal(1.0)


func test_race_impacts_and_first_wall_per_lane_per_attempt() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.RACING, 1, 1)
	for speed: float in [NAN, INF, -1.0, 0.239]:
		audio.on_race_contact(0, "soap", speed)
	audio.on_race_contact(0, "soap", 0.24)
	audio.on_race_contact(1, "soap", 1.0)
	audio.advance_clock(0.119)
	audio.on_race_contact(1, "mug", 1.0)
	audio.advance_clock(0.001)
	audio.on_race_contact(1, "soap", 4.0)
	assert_array(_heard).is_equal(["soap", "soap", "soap"])
	assert_array(_intensities).is_equal([0.12, 0.5, 1.0])
	_heard.clear()
	for lane: int in [0, 0, 1, 1, 2]:
		audio.on_race_wall_bounce(lane)
	audio.sync_stage(PHASE.RACING, 1, 1)
	audio.on_race_wall_bounce(0)
	assert_array(_heard).is_equal(["wallBounce", "wallBounce"])
	audio.sync_stage(PHASE.RACING, 1, 2)
	audio.on_race_wall_bounce(0)
	assert_int(_heard.size()).is_equal(3)


func test_motion_two_independent_generators_detach_and_fade_on_settle() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.RACING, 1, 1)
	audio.on_race_motion(0, "piggy_bank", 0.07999)
	assert_array(_motions(audio)).is_empty()
	audio.on_race_motion(0, "piggy_bank", -0.08)
	audio.on_race_motion(1, "poop_plush", 7.0)
	var motions := _motions(audio)
	assert_array(motions).has_size(2)
	var left := motions[0]
	var right := motions[1]
	assert_bool(left.playing and right.playing).is_true()
	assert_float(left.voice.center_hz).is_equal_approx(1217.46, 0.01)
	assert_float(right.voice.center_hz).is_equal_approx(945.0, 0.01)
	audio.on_race_motion(0, "piggy_bank", 4.0)
	left.voice.render(roundi(DuelSounds.RATE * 0.5))
	assert_float(left.voice.gain).is_equal_approx(0.4, 0.0001)
	assert_float(left.voice.tone_hz).is_equal_approx(640.25, 0.1)
	assert_float(left.voice.center_hz).is_equal_approx(2955.0, 0.1)
	assert_float(right.voice.center_hz).is_equal_approx(945.0, 0.01)
	audio.on_race_lane_settled(0)
	assert_float(left.fade_left).is_equal(0.08)
	audio.on_race_motion(0, "piggy_bank", 1.0)
	audio.advance_clock(0.04)
	assert_float(left.volume_linear).is_equal_approx(0.5, 0.0001)
	assert_float(right.volume_linear).is_equal_approx(1.0, 0.0001)
	audio.advance_clock(0.04)
	assert_bool(left.playing).is_false()
	assert_array(_motions(audio)).is_equal([right])
	audio.on_race_motion(1, "poop_plush", 0.0)
	assert_float(right.fade_left).is_equal(0.08)
	audio.on_race_motion(1, "poop_plush", 2.0)
	assert_array(_motions(audio)).has_size(2)
	audio.stop_all_ephemeral()
	assert_array(_motions(audio)).is_empty()
	audio.advance_clock(1.0)
	_assert_silent(audio)


func test_demo_sounds_play_only_in_unmuted_vs() -> void:
	var audio := _director()
	var cues := ["stapler", "startle", "lift", "gate", "drop", "rush", "rubber_ball", "demo_win"]
	audio.sync_stage(PHASE.VS, 1, 0)
	for cue: String in cues:
		audio.on_vs_cue(cue)
	assert_array(_heard).is_equal(
		[
			"stapler",
			"openingStartle",
			"openingLift",
			"openingGate",
			"openingDrop",
			"openingRush",
			"rubber_ball",
			"openingWin",
		]
	)
	_heard.clear()
	audio.set_muted(true)
	for cue: String in cues:
		audio.on_vs_cue(cue)
	audio.set_muted(false)
	audio.sync_stage(PHASE.TABLETOP, 1, 0)
	for cue: String in cues:
		audio.on_vs_cue(cue)
	assert_array(_heard).is_empty()


func test_tutorial_vs_reveal_and_positive_countdown_changes() -> void:
	var audio := _director()
	audio.on_tutorial_advance(false)
	assert_array(_heard).is_empty()
	audio.on_tutorial_advance(true)
	audio.on_ui_tap()
	audio.sync_stage(PHASE.VS, 1, 0)
	for cue: String in ["vs_roll", "vs_slam", "goal_line"]:
		audio.on_vs_cue(cue)
	audio.sync_stage(PHASE.REVEAL, 1, 1)
	audio.on_reveal()
	audio.sync_stage(PHASE.PREPARE, 1, 1)
	for second: int in [2, 2, 1, 0, -1]:
		audio.on_countdown_tick(second)
	assert_array(_heard).is_equal(
		[
			"uiTap",
			"uiTap",
			"vsRoll",
			"vsSlam",
			"goalLine",
			"reveal",
			"countdownTick",
			"countdownTick",
		]
	)


func test_go_delays_release_140ms_and_cancels_stale_phase_attempt_and_session() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.RACING, 1, 1)
	audio.on_go(0)
	audio.on_go(1)
	audio.on_go(1)
	audio.advance_clock(0.139)
	assert_array(_heard).is_equal(["go"])
	audio.sync_stage(PHASE.RACING, 1, 1)
	audio.advance_clock(0.001)
	audio.advance_clock(1.0)
	assert_array(_heard).is_equal(["go", "release"])
	_heard.clear()
	audio.sync_stage(PHASE.RACING, 1, 2)
	audio.on_go(2)
	audio.sync_stage(PHASE.RACING, 1, 3)
	audio.advance_clock(0.14)
	audio.on_go(3)
	audio.sync_stage(PHASE.ROUND_RESULT, 1, 3)
	audio.advance_clock(0.14)
	audio.sync_stage(PHASE.RACING, 1, 4)
	audio.on_go(4)
	audio.on_race_motion(0, "soap", 2.0)
	audio.set_muted(true)
	assert_bool(audio.is_muted()).is_true()
	audio.on_race_motion(1, "mug", 2.0)
	audio.on_ui_tap()
	_assert_silent(audio)
	audio.set_muted(false)
	audio.advance_clock(0.14)
	_assert_silent(audio)
	assert_array(_heard).is_equal(["go", "go", "go"])


func test_round_tie_wall_and_verified_upset_order_use_match_snapshot() -> void:
	var game := _start()
	var audio := _director()
	var state := _settle(game, 22.0, 22.0, true)
	_announce(audio, state, true, 0.25)
	audio.advance_clock(1.0)
	assert_array(_heard).is_empty()
	assert_bool(game.advance()).is_true()
	state = _settle(game, 30.0, 20.0, true)
	_announce(audio, state, true, 0.30)
	_announce(audio, state, true, 0.30)
	audio.advance_clock(0.319)
	assert_array(_heard).is_equal(["roundWin"])
	audio.advance_clock(0.001)
	assert_array(_heard).is_equal(["roundWin", "wallRebound"])
	audio.advance_clock(0.259)
	assert_int(_heard.size()).is_equal(2)
	audio.advance_clock(0.001)
	assert_array(_heard).is_equal(["roundWin", "wallRebound", "upsetComeback"])
	for valid: bool in [false, true]:
		assert_bool(game.advance()).is_true()
		state = _settle(game, 20.0, 30.0)
		_announce(audio, state, valid, 0.301 if valid else 0.1)
		audio.advance_clock(1.0)
	assert_array(_heard).is_equal(
		["roundWin", "wallRebound", "upsetComeback", "roundLose", "roundLose", "upsetComeback"]
	)
	assert_array(_paths).is_empty()


func test_upset_uses_rounded_percent_only_for_valid_probabilities() -> void:
	var state := _settle(_start(), 30.0, 20.0)
	for rate: float in [0.30, 0.301, 0.305, 0.31, NAN, INF, -0.001, 1.001]:
		_heard.clear()
		var audio := _director()
		_announce(audio, state, true, rate)
		audio.advance_clock(1.0)
		assert_int(_heard.count("upsetComeback")).is_equal(1 if rate in [0.30, 0.301] else 0)


func test_decider_same_cell_precedes_single_result_track_for_each_side() -> void:
	for player_won: bool in [true, false]:
		var game := _start()
		var audio := _director()
		var state := _decider(game, player_won, true)
		assert_int(state.phase).is_equal(PHASE.SAME_CELL)
		assert_int(state.match_winner).is_equal(SIDE.PLAYER if player_won else SIDE.AI)
		_announce(audio, state)
		audio.advance_clock(3.2)
		assert_array(_heard).is_equal(["sameCell"])
		assert_array(_paths).is_empty()
		assert_bool(game.advance()).is_true()
		state = game.snapshot()
		_announce(audio, state)
		_announce(audio, state)
		var track := "victory_lap" if player_won else "game_over"
		assert_array(_paths).is_equal(["res://assets/duel_local/audio/%s.mp3" % track])
		_loads[0].call(_music_sample())
		_loads[0].call(null)
		assert_array(_heard).is_equal(["sameCell", track])
		var music := audio.get_node("Music") as AudioStreamPlayer
		assert_bool(music.playing).is_true()
		assert_int(music.stream.loop_mode).is_equal(AudioStreamWAV.LOOP_DISABLED)
		assert_float(music.volume_linear).is_equal_approx(0.50 if player_won else 0.42, 0.0001)
		audio.set_muted(true)
		audio.set_muted(false)
		_announce(audio, state)
		_assert_silent(audio)
		assert_array(_paths).has_size(1)
		before_test()


func test_menu_vs_keeps_one_loop_and_tabletop_fades_linearly() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.MENU, 0, 0)
	assert_array(_paths).is_equal(["res://assets/duel_local/audio/champion_now.mp3"])
	_loads[0].call(_music_sample())
	var music := audio.get_node("Music") as AudioStreamPlayer
	var playback := music.get_stream_playback()
	assert_int(music.stream.loop_mode).is_equal(AudioStreamWAV.LOOP_FORWARD)
	assert_float(music.volume_linear).is_equal_approx(0.38, 0.0001)
	audio.sync_stage(PHASE.VS, 1, 0)
	assert_object(music.get_stream_playback()).is_same(playback)
	assert_array(_paths).has_size(1)
	audio.sync_stage(PHASE.TABLETOP, 1, 1)
	audio.advance_clock(0.6)
	assert_float(music.volume_linear).is_equal_approx(0.19, 0.0001)
	audio.sync_stage(PHASE.TABLETOP, 1, 1)
	audio.sync_stage(PHASE.CONFIRM, 1, 1)
	audio.sync_stage(PHASE.TABLETOP, 1, 1)
	audio.advance_clock(0.599)
	assert_bool(music.playing).is_true()
	audio.advance_clock(0.001)
	assert_bool(music.playing).is_false()
	assert_float(music.volume_linear).is_equal_approx(0.0, 0.00001)
	assert_object(music.stream).is_null()
	audio.sync_stage(PHASE.MENU, 1, 1)
	_loads[1].call(_music_sample())
	audio.set_muted(true)
	_assert_silent(audio)
	audio.set_muted(false)
	_loads[2].call(_music_sample())
	assert_array(_heard).is_equal(["champion_now", "champion_now", "champion_now"])


func test_mute_cancels_fading_loop_and_old_load_in_the_same_menu() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.MENU, 1, 0)
	audio.set_muted(true)
	audio.set_muted(false)
	_loads[0].call(_music_sample())
	assert_array(_heard).is_empty()
	_loads[1].call(_music_sample())
	audio.sync_stage(PHASE.VS, 2, 0)
	audio.sync_stage(PHASE.TABLETOP, 2, 1)
	audio.advance_clock(0.2)
	audio.set_muted(true)
	audio.set_muted(false)
	audio.advance_clock(1.2)
	assert_array(_heard).is_equal(["champion_now"])
	_assert_silent(audio)


func test_muted_deciding_same_cell_consumes_music_and_pending_upset() -> void:
	var game := _start()
	var audio := _director()
	var state := _decider(game, true, true)
	_announce(audio, state, true, 0.25)
	audio.advance_clock(0.319)
	audio.set_muted(true)
	audio.set_muted(false)
	audio.advance_clock(3.0)
	assert_bool(game.advance()).is_true()
	_announce(audio, game.snapshot())
	assert_array(_heard).is_equal(["sameCell"])
	assert_array(_paths).is_empty()
	_assert_silent(audio)


func test_default_loader_uses_only_local_imports_or_synthesis() -> void:
	var audio: DuelAudioDirector = auto_free(DuelAudioDirector.new())
	add_child(audio)
	audio.sound_played.connect(_record)
	var music := audio.get_node("Music") as AudioStreamPlayer
	for i: int in 3:
		var track: String = ["champion_now", "victory_lap", "game_over"][i]
		var path := "res://assets/duel_local/audio/%s.mp3" % track
		_heard.clear()
		if i == 0:
			audio.sync_stage(PHASE.MENU, 0, 0)
		else:
			audio.sync_stage(PHASE.MATCH_RESULT, i, 3, SIDE.PLAYER if i == 1 else SIDE.AI)
		if FileAccess.file_exists(path) and ResourceLoader.exists(path):
			for frame: int in 120:
				if not _heard.is_empty():
					break
				await get_tree().process_frame
			assert_array(_heard).is_equal([track])
			assert_bool(music.playing).is_true()
			assert_bool(music.stream is AudioStreamMP3).is_true()
			assert_str(music.stream.resource_path).is_equal(path)
			assert_bool(music.stream.loop).is_equal(i == 0)
		else:
			assert_bool(music.playing).is_false()
			assert_array(_heard).is_equal([[], ["matchWin"], ["matchLose"]][i])


func test_menu_tap_survives_vs_entry_and_stale_segments_stop_on_phase_change() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.MENU, 0, 0)
	audio.on_ui_tap()
	var tap := audio.get_child(-1) as AudioStreamPlayer
	audio.sync_stage(PHASE.VS, 1, 0)
	assert_bool(tap.playing).is_true()
	audio.sync_stage(PHASE.RACING, 1, 1)
	audio.on_go(1)
	audio.sync_stage(PHASE.ROUND_RESULT, 1, 1)
	audio.advance_clock(1.0)
	_assert_silent(audio)


func test_missing_or_corrupt_tracks_fall_back_once_only_for_winner() -> void:
	var audio := _director()
	audio.sync_stage(PHASE.MENU, 0, 0)
	_loads[0].call(null)
	assert_array(_heard).is_empty()
	for id: int in [1, 2]:
		var game := _start()
		var state := _decider(game, id == 1, false)
		assert_int(state.phase).is_equal(PHASE.MATCH_RESULT)
		audio.sync_stage(state.phase, id, state.attempt, state.match_winner)
		audio.on_round_settled(state.round_result, state.match_winner)
		_loads[id].call(null if id == 1 else AudioStreamMP3.new())
		_loads[id].call(null)
		audio.sync_stage(state.phase, id, state.attempt, state.match_winner)
	assert_array(_paths).has_size(3)
	assert_array(_heard).is_equal(["matchWin", "matchLose"])


func test_delayed_music_and_settlement_are_invalid_after_rematch_menu_mute_and_exit() -> void:
	var audio := _director()
	var game := _start()
	var state := _decider(game, true, false, true)
	_announce(audio, state, true, 0.1)
	audio.sync_stage(PHASE.VS, 2, state.attempt)
	_loads[0].call(null)
	audio.sync_stage(PHASE.TABLETOP, 2, state.attempt + 1)
	_loads[1].call(_music_sample())
	audio.advance_clock(1.0)
	assert_array(_heard).is_empty()
	audio.sync_stage(PHASE.MATCH_RESULT, 2, 6, SIDE.AI)
	audio.sync_stage(PHASE.MENU, 2, 6, SIDE.AI)
	_loads[2].call(_music_sample())
	audio.set_muted(true)
	_loads[3].call(_music_sample())
	audio.sync_stage(PHASE.MATCH_RESULT, 3, 6, SIDE.PLAYER)
	audio.set_muted(false)
	audio.sync_stage(PHASE.MATCH_RESULT, 3, 6, SIDE.PLAYER)
	assert_array(_paths).has_size(4)
	audio.sync_stage(PHASE.MATCH_RESULT, 4, 6, SIDE.AI)
	audio.set_muted(true)
	audio.set_muted(false)
	_loads[4].call(null)
	audio.sync_stage(PHASE.MATCH_RESULT, 4, 6, SIDE.AI)
	audio.sync_stage(PHASE.MATCH_RESULT, 5, 6, SIDE.PLAYER)
	remove_child(audio)
	_loads[5].call(_music_sample())
	audio.advance_clock(2.0)
	assert_array(_heard).is_empty()
	_assert_silent(audio)


func test_motion_start_set_speed_and_render_frames_are_safe() -> void:
	var audio := _director()
	var motion := audio.Motion.new()
	audio.add_child(motion)
	motion.fill()
	motion.start("soap", 2.0)
	assert_bool(motion.playing).is_true()
	motion.voice.set_speed(4.0)
	var frames := motion.render_frames(8)
	assert_int(frames.size()).is_equal(8)


func _start() -> DuelMatch:
	var game := DuelMatch.new(DuelItems.validated_fixture_ids(), 42)
	assert_bool(game.start_match() and game.advance()).is_true()
	return game


func _director() -> DuelAudioDirector:
	var audio: DuelAudioDirector = auto_free(DuelAudioDirector.new(_load))
	add_child(audio)
	audio.set_process(false)
	audio.sound_played.connect(_record)
	return audio


func _record(id: String, intensity: float) -> void:
	_heard.append(id)
	_intensities.append(intensity)


func _load(path: String, complete: Callable) -> void:
	_paths.append(path)
	_loads.append(complete)


func _music_sample() -> AudioStreamWAV:
	var sample := DuelSounds.cue("matchWin")
	sample.loop_end = sample.data.size() >> 1
	return sample


func _assert_silent(audio: DuelAudioDirector) -> void:
	for player: AudioStreamPlayer in audio.get_children():
		assert_bool(player.playing).is_false()


func _motions(audio: DuelAudioDirector) -> Array[DuelAudioDirector.Motion]:
	var active: Array[DuelAudioDirector.Motion] = []
	for player: Node in audio.get_children():
		if player is DuelAudioDirector.Motion and player.playing:
			active.append(player)
	return active


func _settle(game: DuelMatch, player: float, ai: float, wall: bool = false) -> Dictionary:
	assert_bool(game.pick_up(game.snapshot().player_remaining[0])).is_true()
	assert_bool(game.drag(true) and game.drop() and game.confirm()).is_true()
	assert_bool(game.advance_tabletop(8.0) and game.advance() and game.release()).is_true()
	assert_bool(game.settle(player, ai, false, wall)).is_true()
	return game.snapshot()


func _decider(game: DuelMatch, player_won: bool, same: bool, wall: bool = false) -> Dictionary:
	for i: int in 2:
		_settle(game, 30.0 if player_won else 20.0, 20.0 if player_won else 30.0)
		assert_bool(game.advance()).is_true()
	var losing_distance := 30.1 if same else 25.0
	return _settle(
		game,
		30.5 if player_won else losing_distance,
		losing_distance if player_won else 30.5,
		wall,
	)


func _announce(
	audio: DuelAudioDirector,
	state: Dictionary,
	valid: bool = false,
	rate: float = 0.5,
) -> void:
	audio.sync_stage(state.phase, 1, state.attempt, state.match_winner)
	audio.on_round_settled(state.round_result, state.match_winner, valid, rate)
