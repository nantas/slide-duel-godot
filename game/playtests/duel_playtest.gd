extends Node

const MAIN := preload("res://scenes/main.tscn")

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
			"场 %d  投放 %d  %s  %d 比 %d"
			% [complete + 1, result.attempt, pool[index], result.player_score, result.ai_score]
		)
		if result.phase == DuelMatch.Phase.SAME_CELL and result.match_winner != DuelMatch.Side.NONE:
			var next := _game.hud.get_node("Next") as Button
			_press(next)
			_press(next)
			await get_tree().process_frame
			var summary := _game.snapshot()
			if (
				summary.phase != DuelMatch.Phase.MATCH_RESULT
				or _game.records.size() != count + 1 or summary.player_score != result.player_score
				or summary.ai_score != result.ai_score
			):
				push_error("双击查看总分时丢失结算")
				break
			print("同格决胜轮双击后保留总分和 %d 条投放记录" % _game.records.size())
		var won: bool = _game.snapshot().phase == DuelMatch.Phase.MATCH_RESULT
		_game.act("next")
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
	if not await _snapshot("01_table"):
		return false
	var pool: PackedStringArray = _game.snapshot().player_remaining
	var choice := "rubber_ball" if "rubber_ball" in pool else pool[0]
	if not await _click(choice) or not await _click("yaw") or not await _snapshot("02_selected"):
		return false
	if not await _click("confirm"):
		return false
	for tick: int in 420:
		if _game.snapshot().phase == DuelMatch.Phase.PREPARE:
			break
		await get_tree().physics_frame
	if not await _click("side") or not await _click("depth") or not await _click("roll"):
		return false
	if not await _snapshot("03_ready") or not await _click("release"):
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
	if not await _click("next") or _game.snapshot().phase != DuelMatch.Phase.TABLETOP:
		return false
	return await _snapshot("06_next")


func _click(key: String) -> bool:
	await RenderingServer.frame_post_draw
	var button := _game.hud.get_node_or_null(key.to_pascal_case()) as Button
	if button == null or button.disabled:
		push_error("按钮不可用 " + key)
		return false
	var count := _inputs.size()
	_press(button)
	await RenderingServer.frame_post_draw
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
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var areas: Array[Rect2] = []
	for button: Button in _game.hud.find_children("*", "Button", false, false):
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
