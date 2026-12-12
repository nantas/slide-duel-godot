extends Node

const MAIN := preload("res://scenes/main.tscn")

const PHASE := DuelMatch.Phase

var _game := MAIN.instantiate() as DuelGame
var _args := OS.get_cmdline_user_args()
var _target := ""
var _screens: Array[String] = []
var _hashes := { }
var _inputs: Array[Dictionary] = []


func _ready() -> void:
	_target = _argument("--capture-dir")
	_game.match_seed = int(_argument("--seed"))
	add_child(_game)
	_game.hud.action.connect(_log_action)
	if "--matches" in _args:
		_check_matches.call_deferred()
	elif "--auto" in _args:
		_run.call_deferred()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F12:
		_capture("manual_%02d" % _screens.size())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not _target.is_empty():
		if _screens.is_empty():
			_capture("manual")
		_write()


func _check_matches() -> void:
	var complete := 0
	_game.act("start")
	_game.act("advance")
	for attempt: int in 24:
		var before := _game.snapshot()
		var pool: PackedStringArray = before.player_remaining
		if before.phase != DuelMatch.Phase.TABLETOP or pool.is_empty():
			break
		var index := posmod(attempt + _game.match_seed, pool.size())
		_game.act(pool[index])
		_game.act("confirm")
		for tick: int in 420:
			await get_tree().physics_frame
			if _game.snapshot().phase == DuelMatch.Phase.PREPARE:
				break
		var count := _game.records.size()
		if complete > 0:
			_game.act("spin")
		_game.act("release")
		_game.act("release")
		for tick: int in 1200:
			await get_tree().physics_frame
			if _game.records.size() > count:
				break
		if _game.records.size() != count + 1:
			break
		var result := _game.snapshot()
		print(
			"场 %d  投放 %d  %s  %d 比 %d  %.3fu / %.3fu"
			% [
				complete + 1,
				result.attempt,
				pool[index],
				result.player_score,
				result.ai_score,
				result.round_result.player.s,
				result.round_result.ai.s,
			]
		)
		if result.phase == DuelMatch.Phase.SAME_CELL and result.match_winner != DuelMatch.Side.NONE:
			_game.hud.advance_time(3.2)
			_game.hud.advance_time(3.2)
			await get_tree().process_frame
			var summary := _game.snapshot()
			if (
				summary.phase != DuelMatch.Phase.MATCH_RESULT
				or _game.records.size() != count + 1 or summary.player_score != result.player_score
				or summary.ai_score != result.ai_score
			):
				push_error("重复推进同格时丢失结算")
				break
			print("同格决胜轮重复推进后保留总分和 %d 条投放记录" % _game.records.size())
		var won: bool = _game.snapshot().phase == DuelMatch.Phase.MATCH_RESULT
		if won:
			_game.act("rematch")
		_game.act("advance")
		var next := _game.snapshot()
		var bodies := _game.arena.find_children("*", "DuelBody", true, false)
		if (
			bodies.size() != next.player_remaining.size() + 2
			or _game.arena.race.state != DuelRace.State.EMPTY
		):
			break
		if won:
			var clean: bool = next.history.is_empty() and _game.records.is_empty()
			if not clean or next.round_number != 1 or next.player_score + next.ai_score != 0:
				break
			complete += 1
			if complete == 3:
				print("连续完成三场并重赛，结算次数、库存和挂载刚体数一致")
				get_tree().quit(0)
				return
	push_error("连续重赛失败 %s" % _game.snapshot())
	get_tree().quit(1)


func _argument(key: String) -> String:
	var index := _args.find(key)
	return _args[index + 1] if index >= 0 and index + 1 < _args.size() else ""


func _log_action(key: String) -> void:
	_inputs.append({ "action": key, "step": Engine.get_physics_frames() })


func _run() -> void:
	var success := await _play_round()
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
	var ball := _game.trackball.get_global_rect().get_center()
	_swipe(ball, ball + Vector2(20, -8))
	_log_action("adjust")
	if not await _snapshot("03_ready") or not await _wait_for(PHASE.RACING, 500):
		return false
	var captured := false
	for tick: int in 900:
		await get_tree().physics_frame
		if _game.arena.race.steps >= 90 and not captured:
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
	if _game.snapshot().phase == PHASE.ROUND_RESULT and not await _click("advance"):
		return false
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
