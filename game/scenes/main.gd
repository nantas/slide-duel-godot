class_name DuelGame
extends Control

const DESIGN_SIZE := Vector2i(360, 640)

var match_seed := randi()
var records: Array[Dictionary] = []
var _duel: DuelMatch
var _phase := DuelMatch.Phase.MENU
var _pose := DuelItems.Fixture.new("player")
var _status := DuelPresentation.Status.IDLE

@onready var arena: DuelArena = $Arena
@onready var hud: DuelHud = $Hud


func _ready() -> void:
	var window := get_window()
	window.title = "重力对决"
	window.content_scale_size = DESIGN_SIZE
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	if DisplayServer.get_name() != "headless":
		window.size = DESIGN_SIZE
		window.move_to_center()
	_duel = DuelMatch.new(DuelItems.validated_fixture_ids(), match_seed)
	if Engine.physics_ticks_per_second != DuelRace.HZ or not _duel.start_match():
		push_error("无法开始对决，请核对投放目录和 60 Hz 物理步。")
		return
	arena.race.finished.connect(_settle)
	hud.action.connect(_queue_action)
	_duel.advance()
	_enter_table()


func _physics_process(delta: float) -> void:
	if _phase in [DuelMatch.Phase.TABLETOP, DuelMatch.Phase.CONFIRM]:
		_duel.advance_tabletop(delta)
		var view := snapshot()
		if view.phase == DuelMatch.Phase.REVEAL:
			_reveal()
		elif _status != view.ai_status:
			_status = view.ai_status
			hud.show_opponent(view)
	elif _phase == DuelMatch.Phase.RACING:
		var player := arena.race.telemetry(0)
		var ai := arena.race.telemetry(1)
		arena.follow(player.transform.origin, ai.transform.origin)
		hud.update_lane(0, player)
		hud.update_lane(1, ai)


func snapshot() -> Dictionary:
	return _duel.snapshot()


func act(key: String) -> void:
	if _phase in [DuelMatch.Phase.TABLETOP, DuelMatch.Phase.CONFIRM]:
		var selection := _duel.player_selection()
		if selection.locked:
			return
		if key == "confirm":
			_duel.confirm()
			if snapshot().phase == DuelMatch.Phase.REVEAL:
				_reveal()
				return
		elif key == "cancel":
			_duel.cancel_confirmation()
		elif key in ["roll", "yaw"] and not selection.pending.is_empty():
			_choose(selection.pending, _turned(selection.orientation, key))
		elif key in snapshot().player_remaining:
			_choose(key, Quaternion.IDENTITY)
		selection = _duel.player_selection()
		arena.select(selection.pending, selection.orientation)
	elif _phase == DuelMatch.Phase.PREPARE:
		if key == "release":
			if _duel.release():
				arena.race.release()
		else:
			_adjust(key)
	elif (
		key == "next"
		and _phase
		in [DuelMatch.Phase.ROUND_RESULT, DuelMatch.Phase.SAME_CELL, DuelMatch.Phase.MATCH_RESULT]
	):
		if _phase == DuelMatch.Phase.MATCH_RESULT:
			_duel.rematch()
			records.clear()
		_duel.advance()
		if snapshot().phase == DuelMatch.Phase.TABLETOP:
			_enter_table()
			return
	else:
		return
	_refresh()


# 按钮回调中避免重建当前控件。延迟期间已换阶段或轮次的点击不能作用到新画面。
func _queue_action(key: String) -> void:
	_dispatch.call_deferred(key, _phase, snapshot().attempt)


func _dispatch(key: String, source: DuelMatch.Phase, attempt: int) -> void:
	if source == _phase and attempt == snapshot().attempt:
		act(key)


func _choose(id: String, orientation: Quaternion) -> void:
	if _phase == DuelMatch.Phase.CONFIRM:
		_duel.cancel_confirmation()
	if _duel.pick_up(id):
		_duel.drag(true)
		_duel.drop(orientation)


func _enter_table() -> void:
	arena.race.clear()
	arena.show_table(snapshot().player_remaining)
	_status = DuelPresentation.Status.IDLE
	_refresh()


func _reveal() -> void:
	var placement := _duel.placement()
	if not arena.race.prepare(match_seed, snapshot().attempt, placement):
		push_error("对手缺少合法投放姿态，无法释放。")
		return
	_pose = DuelItems.Fixture.new("player")
	_pose.quaternion = placement.player_orientation
	arena.show_launch(placement)
	_duel.advance()
	_refresh()


func _adjust(key: String) -> void:
	match key:
		"side":
			_pose.lateral_ratio = _cycle(_pose.lateral_ratio, -0.8, 0.8)
		"depth":
			_pose.s_ratio = _cycle(_pose.s_ratio, 0.1, 0.9)
		"lift":
			_pose.lift_ratio = _cycle(_pose.lift_ratio, 0.0, 1.0)
		"spin":
			_pose.initial_angvel.x = _cycle(_pose.initial_angvel.x, -3.5, 3.5)
		"roll", "yaw":
			_pose.quaternion = _turned(_pose.quaternion, key)
	arena.race.adjust(_pose)


func _cycle(value: float, low: float, high: float) -> float:
	if is_equal_approx(value, high):
		return low
	return (low + high) * 0.5 if is_equal_approx(value, low) else high


func _turned(orientation: Quaternion, key: String) -> Quaternion:
	var axis := Vector3.RIGHT if key == "roll" else Vector3.UP
	return (Quaternion(axis, PI / 6.0) * orientation).normalized()


func _settle(record: Dictionary) -> void:
	if _phase != DuelMatch.Phase.RACING:
		return
	var player: Dictionary = record.final[0]
	var ai: Dictionary = record.final[1]
	if _duel.settle(player.s, ai.s, player.hit_wall, ai.hit_wall):
		records.append(record)
		arena.follow(player.transform.origin, ai.transform.origin)
		_refresh()


func _refresh() -> void:
	var view := snapshot()
	_phase = view.phase
	hud.show_round(view, _duel.player_selection(), _pose)
