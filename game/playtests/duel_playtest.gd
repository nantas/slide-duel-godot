extends Node

const MAIN := preload("res://scenes/main.tscn")

const PHASE := DuelMatch.Phase

var _managed := false
var _game := MAIN.instantiate() as DuelGame
var _args := OS.get_cmdline_user_args()
var _target := ""
var _screens: Array[String] = []
var _hashes := { }
var _inputs: Array[Dictionary] = []
var _attempts: Array[Dictionary] = []
var _settlements: Array[Dictionary] = []
var _items: Dictionary[String, String] = { }
var _sounds: Array[String] = []
var _decision := RandomNumberGenerator.new()
var _opponent: DuelAi
var _tiers: Dictionary[String, DuelPool.Tier]
var _mixed_item := ""


func _ready() -> void:
	_target = _argument("--capture-dir")
	_game.match_seed = int(_argument("--seed"))
	if "--mixed-nunchaku" in _args:
		_mixed_item = "nunchaku"
		_game.match_samples = {
			"nunchaku": {
				"tier": DuelPool.Tier.MEDIUM,
				"poses": [
					"nunchaku_flat",
					"nunchaku_upright",
					"nunchaku_tilted",
					"nunchaku_rotated",
				],
			},
		}
	elif "--mixed-hotdog" in _args:
		_mixed_item = "hotdog"
		_game.match_samples = {
			"hotdog": {
				"tier": DuelPool.Tier.MEDIUM,
				"poses": ["hotdog_cradled", "hotdog_inverted"],
			},
		}
	add_child(_game)
	if _managed or OS.has_feature("web"):
		return
	_game.hud.action.connect(_log_action)
	if not _mixed_item.is_empty() and "--quit-on-settle" in _args:
		_mixed_round.call_deferred()
	elif "--matches" in _args or "--acceptance" in _args:
		_check_matches.call_deferred()
	elif "--auto" in _args:
		_run.call_deferred()


func _input(event: InputEvent) -> void:
	if (
		not _target.is_empty() and event is InputEventKey and event.pressed
		and not event.echo and event.keycode == KEY_F12
	):
		_capture("manual_%02d" % _screens.size())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not _target.is_empty():
		if _screens.is_empty():
			_capture("manual")
		_write()


func configure(params: Dictionary) -> void:
	_managed = true
	_game.configure(params)
	_args = PackedStringArray(["--seed", str(params.get("seed", 1))])
	var sample := str(params.get("sample_mode", "nunchaku"))
	if sample in ["nunchaku", "hotdog"]:
		_args.append("--mixed-" + sample)


func _mixed_round() -> void:
	_game.act("start")
	_game.act("advance")
	_game.act(_mixed_item)
	_game.act("confirm")
	if not await _wait_for(PHASE.PREPARE, 540):
		get_tree().quit(1)
		return
	_game.act("release")
	for tick: int in 1200:
		await get_tree().physics_frame
		if not _game.records.is_empty():
			var result: Dictionary = _game.snapshot().round_result
			print("混合对局 ", result)
			if not _target.is_empty():
				if (
					DirAccess.make_dir_recursive_absolute(_target) != OK
					or not _save_attempt(_game.records[0], result, [])
				):
					get_tree().quit(1)
					return
			get_tree().quit(0)
			return
	push_error("%s 未能结算 %s" % [_mixed_item, _game.last_anomaly])
	get_tree().quit(1)


func _check_matches() -> void:
	_target = "res://reports/duel_acceptance/%d-%d" % [
		Time.get_unix_time_from_system(),
		OS.get_process_id(),
	]
	if DirAccess.make_dir_recursive_absolute(_target) != OK:
		push_error("无法创建取证目录 " + _target)
		get_tree().quit(1)
		return
	print("取证目录 ", _target)
	_game.audio.sound_played.connect(_sounds.append.unbind(1))
	_decision.seed = _game.match_seed
	_tiers = DuelPool.match_tiers(DuelItems.match_fixture_ids())
	var success := await _play_matches()
	if not success:
		push_error("整场取证失败 %s，音频 %s" % [_game.snapshot(), _sounds])
	get_tree().quit(0 if success else 1)


func _play_matches() -> bool:
	if not _menu_clean() or not _check_boundaries():
		return false
	var matches: Array[Dictionary] = []
	var previous := PackedStringArray()
	var cover := "--acceptance" in _args
	# 前两场从菜单开始并重赛一次。需要补齐目录时继续从菜单抽取正式阵容。
	for index: int in 24:
		var rematch := index == 1
		if not rematch:
			var kind := _decision.randi_range(0, DuelAi.Personality.size() - 1)
			_opponent = DuelAi.new(kind as DuelAi.Personality)
		var pool := DuelPool.build(rematch, _decision, previous, _tiers)
		_sounds.clear()
		if not await _click("rematch" if rematch else "start"):
			return false
		var opening := _game.snapshot()
		if not _opening_clean(opening, pool, index + 1):
			return false
		if rematch and (opening.nickname == matches[0].nickname or not _changed(pool, previous)):
			return false
		previous = pool
		var opening_limit := ceili(
			(DuelPresentation.vs_timeline(rematch).duration + 1.5) * DuelRace.HZ
		)
		if not await _wait_for(PHASE.TABLETOP, opening_limit) or not _opening_audio_clean():
			return false
		for attempt: int in 12:
			if not await _attempt():
				return false
			if _game.snapshot().phase == PHASE.MATCH_RESULT:
				break
		var end := _game.snapshot()
		if end.phase != PHASE.MATCH_RESULT or maxi(end.player_score, end.ai_score) != 3:
			return false
		if end.history.size() < 3 or end.history.size() > 5 or _game.pixels.split:
			return false
		var history := _game.hud.find_child("History", true, false)
		if history == null or history.get_child(0).get_child_count() != end.history.size():
			return false
		matches.append(
			{
				"match_id": end.match_id,
				"nickname": end.nickname,
				"is_rematch": rematch,
				"pool": pool,
				"scores": [end.player_score, end.ai_score],
				"history": end.history,
				"attempts": _game.records.size(),
			}
		)
		if index == 0:
			continue
		_sounds.clear()
		if not await _click("menu") or not _menu_clean():
			return false
		if not cover or _items.size() == _tiers.size():
			return _save_manifest(matches)
	push_error("补充对局未能覆盖全部物品，已覆盖 %s" % [_items.keys()])
	return false


func _menu_clean() -> bool:
	var view := _game.snapshot()
	return (
		view.phase == PHASE.MENU and view.history.is_empty() and view.initial_pool.is_empty()
		and view.player_remaining.is_empty() and view.ai_remaining.is_empty()
		and view.player_score + view.ai_score == 0 and _game.montage.visible
		and _game.records.is_empty() and _game.session_records.size() == _attempts.size()
		and _game.race.state == DuelRace.State.EMPTY and not _game.pixels.split
		and not _game.audio.is_muted() and not _game.hud.muted
	)


func _changed(pool: PackedStringArray, previous: PackedStringArray) -> bool:
	for item: String in pool:
		if item not in previous:
			return true
	return false


func _opening_clean(view: Dictionary, pool: PackedStringArray, match_id: int) -> bool:
	var counts := [0, 0, 0, 0]
	for id: String in pool:
		if pool.count(id) != 1:
			return false
		counts[_tiers[id]] += 1
	return (
		view.phase == PHASE.VS and view.match_id == match_id and view.is_rematch == (match_id == 2)
		and counts == [0, 2, 2, 2] and view.initial_pool == pool and view.player_remaining == pool
		and view.ai_remaining == pool and view.player_score + view.ai_score == 0
		and view.round_number == 1 and view.history.is_empty() and view.round_result.is_empty()
		and view.revealed.is_empty() and _game.records.is_empty()
		and _game.session_records.size() == _attempts.size() and not _game.montage.visible
		and not _game.pixels.split and _game.rig.menu_clock == 0.0
	)


func _opening_audio_clean() -> bool:
	for cue: String in ["goalLine", "vsRoll", "vsSlam"]:
		if _sounds.count(cue) != 1:
			return false
	for cue: String in [
		"game_over",
		"victory_lap",
		"matchWin",
		"matchLose",
		"wallRebound",
		"release",
	]:
		if cue in _sounds:
			return false
	_game.act("mute")
	if not _game.audio.is_muted() or not _game.hud.muted:
		return false
	_game.act("mute")
	return not _game.audio.is_muted() and not _game.hud.muted


func _table_clean(view: Dictionary) -> bool:
	var selection := _game.duel.player_selection()
	var tutorial := _game.hud.find_child("Tutorial", true, false)
	var bodies := _game.arena.find_children("*", "DuelBody", true, false)
	for result: Dictionary in view.history:
		var used := _game.table.used_display(result.player.item)
		if used == null or used.get_meta("remaining") != result.player.remaining:
			return false
	return (
		view.phase == PHASE.TABLETOP and view.revealed.is_empty() and view.round_result.is_empty()
		and selection.held.is_empty() and selection.pending.is_empty() and not selection.locked
		and _game.table.selected.is_empty() and _game.table.pending.is_empty()
		and _game.race.state == DuelRace.State.EMPTY and (tutorial != null) == (view.attempt == 1)
		and bodies.size() == view.player_remaining.size() + 2
		and not _game.pixels.split and _game.pixels.cameras[0].get_cull_mask_value(3)
	)


func _attempt() -> bool:
	await get_tree().physics_frame
	var before := _game.snapshot()
	if not _table_clean(before):
		return false
	var pool: PackedStringArray = before.player_remaining
	var choice := pool[posmod(_game.match_seed + before.attempt, pool.size())]
	for id: String in pool:
		if not _items.has(id):
			choice = id
			break
	# AI 在桌面可操作前已抽签。独立种子流只读取当前比分和上一轮公开档位。
	var tier := DuelPool.Tier.NONE
	if _opponent.predicts() and not before.history.is_empty():
		tier = _tiers[before.history[-1].player.item]
	var expected := _opponent.choose(
		before.ai_remaining,
		before.player_score,
		before.ai_score,
		tier,
		_decision,
		_tiers,
	)
	_sounds.clear()
	var collider := _game.table.body_for(choice).get_child(0) as CollisionShape3D
	var start := _screen(collider.global_position)
	var supports_pose := DuelPosePresets.supports_item(choice)
	_touch(0, start, true)
	if supports_pose:
		_touch(0, start, false)
		await get_tree().process_frame
		if not _game.pose_picker.is_available():
			push_error("朝向按钮未显示 " + choice)
			return false
		var toggle_pt := _game.pose_picker.toggle_button().get_global_rect().get_center()
		_touch(0, toggle_pt, true)
		_touch(0, toggle_pt, false)
		await get_tree().process_frame
		var preset_pt := _game.pose_picker.preset_button("left").get_global_rect().get_center()
		_touch(0, preset_pt, true)
		_touch(0, preset_pt, false)
		await get_tree().process_frame
		start = _screen(_game.table.body_for(choice).global_position)
		_touch(0, start, true)
	elif _game.pose_picker.is_available():
		push_error("球形物品不应显示朝向按钮 " + choice)
		return false
	_touch(0, Vector2(160, 570), false, start)
	var selection := _game.duel.player_selection()
	var expected_pose := (
		DuelPosePresets.orientation(choice, "left", DuelPosePresets.View.TABLETOP)
		if supports_pose
		else Quaternion.IDENTITY
	)
	var expected_spin_sounds := 1 if supports_pose else 0
	if (
		selection.pending != choice or not _game.duel.placement().is_empty()
		or not selection.orientation.is_equal_approx(expected_pose)
		or _sounds.count("trackballSpin") != expected_spin_sounds
	):
		push_error("未能拖选 " + choice)
		return false
	if not await _click("confirm") or not await _wait_for(PHASE.PREPARE, 420):
		return false
	var placement := _game.duel.placement()
	if (
		placement.player_item != choice or placement.ai_item != expected
		or not _game.prep.orientation.is_equal_approx(selection.orientation)
		or not _game.race.telemetry(0).transform.basis.is_equal_approx(Basis(selection.orientation))
		or not _safe_placement()
	):
		return false
	if not await _wait_for(PHASE.RACING, 500):
		return false
	var race := _game.race
	if race.state != DuelRace.State.RUNNING or race.steps != 0 or _game.prep.remaining_steps != 0:
		return false
	var rebound := [false, false]
	var heard := false
	for tick: int in 1200:
		await get_tree().physics_frame
		if not heard:
			for node: Node in _game.audio.get_children():
				if (
					node is DuelAudioDirector.Motion
					and node.voice.item_id == choice and node.playing
				):
					heard = true
		for lane: int in 2:
			var data := race.telemetry(lane)
			if not data.anchor_world.is_finite() or data.contacts >= DuelBody.CONTACT_LIMIT:
				return false
			if data.hit_wall and data.velocity.z < 0.0:
				rebound[lane] = true
		if race.state == DuelRace.State.FINISHED:
			break
	var after := _game.snapshot()
	if (
		_game.session_records.size() != _attempts.size() + 1 or not heard
		or _sounds.count("go") != 1 or _sounds.count("release") != 1 or "upsetComeback" in _sounds
	):
		return false
	var record := _game.session_records[-1]
	if (
		record.match_id != before.match_id or record.round_number != before.round_number
		or record.attempt != before.attempt or record.confirmed_orientation != selection.orientation
		or record.initial[1].fixture != placement.ai_fixture_id
		or not _settled_once(before, after, record)
	):
		return false
	if not _save_attempt(record, after.round_result, rebound):
		return false
	var result: Dictionary = after.round_result
	var rates := _game.hud.matchup_rates(result.player.item, result.ai.item)
	var percent := rates.x if result.winner == DuelMatch.Side.PLAYER else rates.y
	var upset: bool = not result.exact_tie and percent >= 0 and percent <= 30
	if after.phase != PHASE.MATCH_RESULT:
		if (_game.hud.find_child("Upset", true, false) != null) != upset:
			return false
	# 撞板提示先于爆冷提示，后者最晚在结算后 0.58 秒发出。
	await get_tree().create_timer(0.6).timeout
	if _sounds.count("upsetComeback") != int(upset):
		return false
	var finished: bool = after.match_winner != DuelMatch.Side.NONE
	if after.phase == PHASE.SAME_CELL:
		var display := Vector2i(_game.pixels.size.ceil())
		var expected_low: Vector2i = DuelPixelViewport.resolution(display)
		var expected_split := Vector2i(expected_low.x, expected_low.y >> 1)
		if (
			not _game.pixels.split or _sounds.count("sameCell") != 1
			or _game.pixels.views[0].size != expected_split
			or _game.pixels.views[1].size != expected_split
		):
			return false
	elif after.phase == PHASE.ROUND_RESULT and _game.hud.find_child("Advance", true, false) != null:
		return false
	if not await _wait_for(PHASE.MATCH_RESULT if finished else PHASE.TABLETOP, 220):
		return false
	var next := _game.snapshot()
	if finished and not await _match_music(next.match_winner):
		return false
	return (
		next.player_score == after.player_score and next.ai_score == after.ai_score
		and next.history == after.history and _game.session_records.size() == _attempts.size()
	)


func _match_music(winner: int) -> bool:
	var won := winner == DuelMatch.Side.PLAYER
	var track := "victory_lap" if won else "game_over"
	var fallback := "matchWin" if won else "matchLose"
	for frame: int in 180:
		if track in _sounds or fallback in _sounds:
			return _sounds.count(track) + _sounds.count(fallback) == 1
		await get_tree().process_frame
	push_error("缺少终局音乐或合成提示 " + track)
	return false


func _safe_placement() -> bool:
	var bodies: Array[DuelBody] = []
	for lane: int in 2:
		var parts := _game.race.lane_bodies(lane)
		if parts.is_empty() or parts.size() != DuelAssembly.spec_for(parts[0].item).parts.size():
			return false
		bodies.append_array(parts)
	for body: DuelBody in bodies:
		var space := PhysicsServer3D.body_get_space(body.get_rid())
		var world := PhysicsServer3D.space_get_direct_state(space)
		if not body.freeze or not body.transform.is_finite():
			return false
		var shapes := body.find_children("*", "CollisionShape3D", false, false)
		if shapes.size() != body.assembly.part.colliders.size():
			return false
		for shape: CollisionShape3D in shapes:
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = shape.shape
			query.transform = shape.global_transform
			query.exclude = [body.get_rid()]
			if not world.intersect_shape(query, 1).is_empty():
				push_error("投放重叠 " + body.item.id)
				return false
	return true


func _settled_once(before: Dictionary, after: Dictionary, record: Dictionary) -> bool:
	var result: Dictionary = after.round_result
	var history: Array = before.history.duplicate()
	if not result.exact_tie:
		history.append(result)
	for lane: int in 2:
		var side := "player" if lane == 0 else "ai"
		var item: String = record.initial[lane].item
		var final: Dictionary = record.final[lane]
		var left: PackedStringArray = before[side + "_remaining"].duplicate()
		if left.count(item) != 1:
			return false
		if not result.exact_tie:
			left.remove_at(left.find(item))
		if (
			after[side + "_remaining"] != left or result[side].item != item
			or result[side].s != DuelTrack.score(final.anchor_world)
			or result[side].hit_end_wall != final.hit_wall
			or (record.wall_hit_steps[lane] > 0) != final.hit_wall
			or record.wall_hit_steps[lane] > record.stop_steps[lane]
			or record.wrapped_up[lane] != (record.stop_steps[lane] >= 480)
		):
			return false
	return (
		after.history == history
		and after.player_score == before.player_score + int(result.player.s > result.ai.s)
		and after.ai_score == before.ai_score + int(result.ai.s > result.player.s)
	)


func _save_attempt(record: Dictionary, result: Dictionary, rebound: Array) -> bool:
	var id: String = record.initial[0].item
	var name := "%s-m%d-r%d-a%d.bin" % [id, record.match_id, record.round_number, record.attempt]
	var file := FileAccess.open(_target.path_join(name), FileAccess.WRITE)
	if file == null or not file.store_var(record):
		push_error("写入投放记录失败 " + name)
		return false
	file.close()
	if not _items.has(id):
		_items[id] = name
	_attempts.append(
		{
			"match_id": record.match_id,
			"round_number": record.round_number,
			"attempt": record.attempt,
			"file": name,
			"result": result,
			"slide_voice": id,
			"rebound": rebound,
			"wall_hit_steps": record.wall_hit_steps,
			"stop_steps": record.stop_steps,
			"wrapped_up": record.wrapped_up,
		}
	)
	print(name, " 碰板步 ", record.wall_hit_steps, " 反弹 ", rebound, " 收尾 ", record.wrapped_up)
	return true


func _save_manifest(matches: Array[Dictionary]) -> bool:
	var payload := {
		"seed": _game.match_seed,
		"engine_version": Engine.get_version_info().string,
		"physics_hz": Engine.physics_ticks_per_second,
		"matches": matches,
		"attempts": _attempts,
		"items": _items,
		"human_review": "pending",
		"manual_settlement": _settlements,
		"ai_isolation": "passed",
	}
	var file := FileAccess.open(_target.path_join("manifest.json"), FileAccess.WRITE)
	if file == null or not file.store_string(JSON.stringify(payload, "\t") + "\n"):
		return false
	file.close()
	print(
		"完成 %d 场，%d 次投放，覆盖 %d 件 " % [matches.size(), _attempts.size(), _items.size()],
		_items.keys(),
	)
	return true


# 给规则层手工输入同距和同格落点，不混入真实双轨记录。
func _check_boundaries() -> bool:
	var fixtures := DuelItems.validated_fixture_ids()
	var duel := DuelMatch.new(fixtures, _game.match_seed)
	if not duel.start_match() or not duel.advance():
		return false
	for i: int in 4:
		var before := duel.snapshot()
		if not duel.pick_up(before.player_remaining[0]) or not duel.drag(true) or not duel.drop():
			return false
		if (
			not duel.confirm() or not duel.advance_tabletop(8.0)
			or not duel.advance() or not duel.release()
		):
			return false
		if not duel.settle(30.125, 30.125 if i == 0 else 30.124):
			return false
		var settled := duel.snapshot()
		if i == 0:
			if (
				not settled.round_result.exact_tie
				or settled.history != before.history
				or settled.player_score != before.player_score
				or settled.ai_score != before.ai_score
				or settled.player_remaining != before.player_remaining or settled.ai_remaining
				!= before.ai_remaining
			):
				return false
		elif settled.phase != PHASE.SAME_CELL or settled.player_score != i:
			return false
		_settlements.append(
			{
				"attempt": settled.attempt,
				"round_number": settled.round_number,
				"result": settled.round_result,
				"match_winner": settled.match_winner,
				"scores": [settled.player_score, settled.ai_score],
			}
		)
		if not duel.advance() or duel.snapshot().history != settled.history:
			return false
		if (
			i == 0
			and (
				duel.snapshot().round_number != before.round_number
				or duel.snapshot().attempt != before.attempt + 1
			)
		):
			return false
	return (
		duel.snapshot().phase == PHASE.MATCH_RESULT
		and duel.snapshot().match_winner == DuelMatch.Side.PLAYER
	)


func _argument(key: String) -> String:
	var index := _args.find(key)
	return _args[index + 1] if index >= 0 and index + 1 < _args.size() else ""


func _log_action(key: String) -> void:
	_inputs.append({ "action": key, "step": Engine.get_physics_frames() })


func _run() -> void:
	var success := _check_boundaries() and await _play_round()
	get_tree().quit(0 if success and _write() else 1)


func _play_round() -> bool:
	if not await _snapshot("00_menu") or not await _click("start"):
		return false
	# 快进开场展示，保留原速的固定物理步和准备倒计时。
	_game.hud.advance_time(DuelPresentation.vs_timeline(false).duration)
	if not await _wait_for(PHASE.TABLETOP, 540) or not await _snapshot("01_table"):
		return false
	var pool: PackedStringArray = _game.snapshot().player_remaining
	var choice := "rubber_ball" if "rubber_ball" in pool else pool[0]
	if _mixed_item in pool:
		choice = _mixed_item
	var body := _game.table.body_for(choice)
	var collider := body.get_child(0) as CollisionShape3D
	_swipe(_screen(collider.global_position), Vector2(160, 570))
	if _game.table.pending != choice or not await _snapshot("02_selected"):
		push_error("拖拽选物失败 " + choice)
		return false
	_log_action(choice)
	if not await _click("confirm") or not await _wait_for(PHASE.PREPARE, 420):
		return false
	var start := _screen(_game.prep.origin)
	_swipe(start, start + Vector2(20, 25))
	if DuelPosePresets.supports_item(choice):
		var toggle_pt := _game.pose_picker.toggle_button().get_global_rect().get_center()
		_touch(0, toggle_pt, true)
		_touch(0, toggle_pt, false)
		await get_tree().process_frame
		var preset_pt := _game.pose_picker.preset_button("front").get_global_rect().get_center()
		_touch(0, preset_pt, true)
		_touch(0, preset_pt, false)
	_log_action("adjust")
	if not await _snapshot("03_ready") or not await _wait_for(PHASE.RACING, 500):
		return false
	var captured := false
	for tick: int in 900:
		await get_tree().physics_frame
		if not captured and _game.race.state == DuelRace.State.RUNNING and _game.race.steps > 0:
			captured = await _snapshot("04_race")
		if _game.records.size() == 1:
			break
	if not captured or _game.records.size() != 1 or not await _snapshot("05_result"):
		return false
	var record := _game.records[0]
	print("投放记录 ", record)
	var file := FileAccess.open(_target.path_join("round.bin"), FileAccess.WRITE)
	if not file:
		return false
	file.store_var(record)
	file.close()
	if not await _wait_for(PHASE.TABLETOP, 220):
		return false
	return await _snapshot("06_next")


func _wait_for(phase: DuelMatch.Phase, limit: int) -> bool:
	for tick: int in limit:
		if _game.snapshot().phase == phase:
			return true
		await get_tree().physics_frame
	push_error("阶段超时 %s" % _game.snapshot())
	return false


func _screen(point: Vector3) -> Vector2:
	return _game.pixels.cameras[0].unproject_position(point) * _game.pixels.pixel_scale


func _touch(index: int, point: Vector2, down: bool, start := Vector2.ZERO) -> void:
	if not down:
		var drag := InputEventScreenDrag.new()
		drag.index = index
		drag.position = point
		drag.relative = point - start
		get_viewport().push_input(drag, true)
	var touch := InputEventScreenTouch.new()
	touch.index = index
	touch.position = point
	touch.pressed = down
	get_viewport().push_input(touch, true)


func _swipe(start: Vector2, end: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = start
	get_viewport().push_input(down, true)
	var move := InputEventMouseMotion.new()
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	move.position = end
	move.relative = end - start
	get_viewport().push_input(move, true)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = end
	get_viewport().push_input(up, true)


func _click(key: String) -> bool:
	await get_tree().process_frame
	var button := _game.hud.find_child(key.to_pascal_case(), true, false) as Button
	if button == null or button.disabled:
		push_error("按钮不可用 " + key)
		return false
	var count := _inputs.size()
	_press(button)
	await get_tree().process_frame
	if _inputs.size() != count + 1 or _inputs.back().action != key:
		push_error("未点击目标 " + key)
		return false
	return true


func _press(button: Button) -> void:
	for down: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.position = button.get_global_rect().get_center()
		get_viewport().push_input(click, true)


func _snapshot(title: String) -> bool:
	# 后台窗口可能跳过常规绘制，等待下一次绘制回调会跨过整个滑行阶段。
	var phase: DuelMatch.Phase = _game.snapshot().phase
	await get_tree().process_frame
	await get_tree().process_frame
	if phase != _game.snapshot().phase or (title == "04_race" and phase != PHASE.RACING):
		push_error("取证阶段已切换 " + title)
		return false
	RenderingServer.force_draw()
	var areas: Array[Rect2] = []
	for button: Button in _game.hud.find_children("*", "Button", true, false):
		if not button.is_visible_in_tree():
			continue
		var rect := button.get_global_rect()
		if minf(rect.size.x, rect.size.y) < 44 or not _game.get_rect().encloses(rect):
			push_error("热区过小或越界 %s %s" % [button.name, rect])
			return false
		for other: Rect2 in areas:
			if other.intersects(rect):
				push_error("热区重叠 %s %s" % [button.name, rect])
				return false
		areas.append(rect)
	return _capture(title)


func _capture(title: String) -> bool:
	if _target.is_empty():
		return false
	var filename := title + ".png"
	var path := _target.path_join(filename)
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty() or image.save_png(path) != OK:
		return false
	_screens.append(filename)
	_hashes[filename] = FileAccess.get_sha256(path)
	return true


func _write() -> bool:
	var payload := {
		"run_id": _argument("--run-id"),
		"scene": "duel",
		"seed": _game.match_seed,
		"mode": "auto" if "--auto" in _args else "interactive",
		"viewport": [DuelGame.DESIGN_SIZE.x, DuelGame.DESIGN_SIZE.y],
		"godot_version": Engine.get_version_info().string,
		"step_count": _inputs.size(),
		"inputs": _inputs,
		"screenshots": _screens,
		"screenshot_hashes": _hashes,
		"status": "passed",
	}
	var file := FileAccess.open(_target.path_join("godot_run.json"), FileAccess.WRITE)
	if not file:
		return false
	file.store_string(JSON.stringify(payload, "\t") + "\n")
	file.close()
	return true
