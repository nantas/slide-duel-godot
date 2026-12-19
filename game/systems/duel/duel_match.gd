class_name DuelMatch
extends RefCounted

enum Phase {
	MENU,
	VS,
	TABLETOP,
	CONFIRM,
	REVEAL,
	PREPARE,
	RACING,
	ROUND_RESULT,
	SAME_CELL,
	MATCH_RESULT,
}
enum Side {
	NONE,
	PLAYER,
	AI,
}

const FINISH := 35.0
const WINS := 3

var start_error := ""
var _tiers: Dictionary[String, DuelPool.Tier] = DuelPool.TIERS.duplicate()
var _fixtures: Dictionary[String, PackedStringArray] = { }
var _approved_samples: Dictionary[String, PackedStringArray] = { }
var _decision := RandomNumberGenerator.new()
var _placement := RandomNumberGenerator.new()
var _presentation: DuelPresentation
var _opponent: DuelAi
var _phase := Phase.MENU
var _rematch := false
var _initial_pool := PackedStringArray()
var _match_id := 0
var _attempt := 0
var _round_number := 1
var _player_score := 0
var _ai_score := 0
var _winner := Side.NONE
var _player_remaining := PackedStringArray()
var _ai_remaining := PackedStringArray()
var _history: Array[Dictionary] = []
var _result: Dictionary = { }
var _ai_pick := ""
var _held := ""
var _over_target := false
var _pending := ""
var _orientation := Quaternion.IDENTITY
var _locked := false
var _revealed: Dictionary[String, String] = { }
var _fixture_id := ""


# 重放只判本轮，不创建牌库、重抽姿态或写入对局历史。
static func measure(
	round_number: int,
	player_item: String,
	ai_item: String,
	player_s: float,
	ai_s: float,
	player_hit_wall: bool,
	ai_hit_wall: bool,
	player_part_id: String = "",
	ai_part_id: String = "",
	player_anchor: Vector3 = Vector3.ZERO,
	ai_anchor: Vector3 = Vector3.ZERO,
) -> Dictionary:
	var player := _lane(
		player_item,
		player_s,
		player_hit_wall,
		player_item if player_part_id.is_empty() else player_part_id,
		player_anchor,
	)
	var ai := _lane(
		ai_item,
		ai_s,
		ai_hit_wall,
		ai_item if ai_part_id.is_empty() else ai_part_id,
		ai_anchor,
	)
	var same_cell := floori(player_s) == floori(ai_s)
	var winner := Side.NONE
	if player.remaining != ai.remaining:
		winner = Side.PLAYER if player.remaining < ai.remaining else Side.AI
	return {
		"round_number": round_number,
		"player": player,
		"ai": ai,
		"winner": winner,
		"exact_tie": winner == Side.NONE,
		"same_cell": same_cell,
		"display_precision": 2 if same_cell else 1,
	}


static func _lane(
	item: String,
	distance: float,
	hit_wall: bool,
	leading_part_id: String,
	anchor_world: Vector3,
) -> Dictionary:
	return {
		"item": item,
		"s": distance,
		"remaining": FINISH - distance,
		"hit_end_wall": hit_wall,
		"leading_part_id": leading_part_id,
		"anchor_world": anchor_world,
	}


func _init(
	validated_fixture_ids: Dictionary[String, PackedStringArray],
	match_seed: int = randi(),
	presentation_seed: int = match_seed,
) -> void:
	if DuelPool.accepts_fixtures(validated_fixture_ids):
		for item: String in validated_fixture_ids:
			_fixtures[item] = validated_fixture_ids[item].duplicate()
			if item in DuelItems.SAMPLE_IDS:
				_approved_samples[item] = _fixtures[item]
	_decision.seed = match_seed
	_placement.seed = hash([match_seed, "fixture"])
	_presentation = DuelPresentation.new(presentation_seed)


## 仅含双方可见的信息，嵌套容器也不与对局共享。
func snapshot() -> Dictionary:
	return {
		"phase": _phase,
		"is_rematch": _rematch,
		"initial_pool": _initial_pool.duplicate(),
		"match_id": _match_id,
		"round_number": _round_number,
		"attempt": _attempt,
		"nickname": "" if _phase == Phase.MENU else _presentation.nickname,
		"ai_status": _presentation.status,
		"ai_test_item": _presentation.test_item,
		"player_remaining": _player_remaining.duplicate(),
		"ai_remaining": _ai_remaining.duplicate(),
		"player_score": _player_score,
		"ai_score": _ai_score,
		"revealed": _revealed.duplicate(),
		"round_result": _result.duplicate(true),
		"history": _history.duplicate(true),
		"match_winner": _winner,
	}


## 只供本方桌面和确认卡读取。
func player_selection() -> Dictionary:
	return {
		"held": _held,
		"over_target": _over_target,
		"pending": _pending,
		"orientation": _orientation,
		"locked": _locked,
	}


## 亮牌后交给投放端，用物品与姿态 ID 从同一目录取回完整配置。
func placement() -> Dictionary:
	if _phase not in [Phase.REVEAL, Phase.PREPARE, Phase.RACING]:
		return { }
	return {
		"player_item": _revealed.player,
		"player_orientation": _orientation,
		"ai_item": _revealed.ai,
		"ai_fixture_id": _fixture_id,
	}


func start_match(samples: Dictionary = { }) -> bool:
	if _phase != Phase.MENU or _fixtures.is_empty():
		return false
	start_error = DuelPool.sample_error(samples)
	if not start_error.is_empty():
		return false
	var index := _decision.randi_range(0, DuelAi.Personality.size() - 1)
	_opponent = DuelAi.new(index as DuelAi.Personality)
	_start(false, samples)
	return true


func rematch() -> bool:
	if _phase != Phase.MATCH_RESULT:
		return false
	_start(true)
	return true


func return_to_menu() -> bool:
	if _phase != Phase.MATCH_RESULT:
		return false
	_clear_match()
	_initial_pool.clear()
	_opponent = null
	_rematch = false
	_phase = Phase.MENU
	return true


## 由开场、亮牌或结算演出结束驱动。选物和滑行没有自动跳转。
func advance() -> bool:
	match _phase:
		Phase.VS:
			_enter_tabletop()
		Phase.REVEAL:
			_phase = Phase.PREPARE
		Phase.ROUND_RESULT, Phase.SAME_CELL:
			if _winner == Side.NONE:
				_enter_tabletop()
			else:
				_phase = Phase.MATCH_RESULT
		_:
			return false
	return true


func advance_tabletop(seconds: float) -> bool:
	if _phase not in [Phase.TABLETOP, Phase.CONFIRM] or not is_finite(seconds) or seconds < 0.0:
		return false
	_presentation.advance_time(seconds)
	_reveal_if_ready()
	return true


func pick_up(item: String) -> bool:
	if _phase != Phase.TABLETOP or not _held.is_empty() or item not in _player_remaining:
		return false
	_held = item
	return true


func drag(over_confirmation_area: bool) -> bool:
	if _held.is_empty():
		return false
	_over_target = over_confirmation_area
	return true


func drop(orientation: Quaternion = Quaternion.IDENTITY) -> bool:
	if _held.is_empty():
		return false
	if _over_target:
		var length_squared := orientation.length_squared()
		if not is_finite(length_squared) or length_squared <= 1e-12:
			return false
		_pending = _held
		_orientation = orientation.normalized()
		_phase = Phase.CONFIRM
	_held = ""
	_over_target = false
	return true


func cancel_confirmation() -> bool:
	if _phase != Phase.CONFIRM or _locked:
		return false
	_pending = ""
	_orientation = Quaternion.IDENTITY
	_phase = Phase.TABLETOP
	return true


func confirm() -> bool:
	if _phase != Phase.CONFIRM or _locked:
		return false
	_locked = true
	_reveal_if_ready()
	return true


## 异常投放不消耗物品、不重抽 AI，也不允许已亮牌的一方重新选物。
func retry_placement() -> bool:
	if _phase != Phase.RACING:
		return false
	_attempt += 1
	_phase = Phase.PREPARE
	return true


func release() -> bool:
	if _phase != Phase.PREPARE:
		return false
	_phase = Phase.RACING
	return true


## 输入是双方最终锁存锚点的水平前进距离，单位为 u。穿壳或非有限异常直接拒绝，不产生出界胜负。
func settle(
	player_s: float,
	ai_s: float,
	player_hit_wall: bool = false,
	ai_hit_wall: bool = false,
	player_part_id: String = "",
	ai_part_id: String = "",
	player_anchor: Vector3 = Vector3.ZERO,
	ai_anchor: Vector3 = Vector3.ZERO,
	player_anomaly: bool = false,
	ai_anomaly: bool = false,
) -> bool:
	if (
		_phase != Phase.RACING or player_anomaly or ai_anomaly or not _valid_distance(player_s)
		or not _valid_distance(ai_s) or not player_anchor.is_finite() or not ai_anchor.is_finite()
	):
		return false
	_result = measure(
		_round_number,
		_revealed.player,
		_revealed.ai,
		player_s,
		ai_s,
		player_hit_wall,
		ai_hit_wall,
		player_part_id,
		ai_part_id,
		player_anchor,
		ai_anchor,
	)
	_phase = Phase.ROUND_RESULT
	if _result.exact_tie:
		return true

	if _result.winner == Side.PLAYER:
		_player_score += 1
	else:
		_ai_score += 1
	_player_remaining.remove_at(_player_remaining.find(_revealed.player))
	_ai_remaining.remove_at(_ai_remaining.find(_revealed.ai))
	_history.append(_result)
	if _player_score == WINS or _ai_score == WINS:
		_winner = _result.winner
	if _result.same_cell:
		_phase = Phase.SAME_CELL
	elif _winner != Side.NONE:
		_phase = Phase.MATCH_RESULT
	return true


func settle_telemetry(player: Dictionary, ai: Dictionary) -> bool:
	if player.is_empty() or ai.is_empty():
		return false
	if player.get("anomaly", false) or ai.get("anomaly", false):
		return false
	if int(player.get("valid_part_count", 1)) <= 0 or int(ai.get("valid_part_count", 1)) <= 0:
		return false
	var player_s: Variant = player.get("s")
	var ai_s: Variant = ai.get("s")
	var player_anchor: Variant = player.get("anchor_world", Vector3.ZERO)
	var ai_anchor: Variant = ai.get("anchor_world", Vector3.ZERO)
	if (
		(not player_s is float and not player_s is int) or (not ai_s is float and not ai_s is int)
		or not player_anchor is Vector3 or not ai_anchor is Vector3
	):
		return false
	return settle(
		float(player_s),
		float(ai_s),
		bool(player.get("hit_wall", false)),
		bool(ai.get("hit_wall", false)),
		str(player.get("leading_part_id", "")),
		str(ai.get("leading_part_id", "")),
		player_anchor,
		ai_anchor,
		bool(player.get("anomaly", false)),
		bool(ai.get("anomaly", false)),
	)


func _start(is_rematch: bool, samples: Dictionary = { }) -> void:
	var previous_pool := _initial_pool.duplicate() if is_rematch else PackedStringArray()
	_clear_match()
	_match_id += 1
	_rematch = is_rematch
	_presentation.new_opponent()
	# 演示局从单体目录抽签后按档位替换，避免已准入的样品在桌面重复出现。
	if samples.is_empty():
		_fixtures.merge(_approved_samples)
	_tiers = DuelPool.match_tiers(_fixtures)
	_initial_pool = DuelPool.build(_rematch, _decision, previous_pool, _tiers)
	var used_slots := [0, 0, 0, 0]
	for id: String in samples:
		var tier: DuelPool.Tier = samples[id].tier
		_tiers[id] = tier
		_fixtures[id] = PackedStringArray(samples[id].poses).duplicate()
		_initial_pool[2 * (int(tier) - 1) + used_slots[tier]] = id
		used_slots[tier] += 1
	_player_remaining = _initial_pool.duplicate()
	_ai_remaining = _player_remaining.duplicate()
	_phase = Phase.VS


func _clear_match() -> void:
	for id: String in DuelItems.SAMPLE_IDS:
		_fixtures.erase(id)
	_clear_round()
	_presentation.reset_tabletop()
	_round_number = 1
	_player_score = 0
	_ai_score = 0
	_winner = Side.NONE
	_player_remaining.clear()
	_ai_remaining.clear()
	_history.clear()


func _clear_round() -> void:
	_result = { }
	_revealed.clear()
	_ai_pick = ""
	_fixture_id = ""
	_held = ""
	_over_target = false
	_pending = ""
	_orientation = Quaternion.IDENTITY
	_locked = false


func _enter_tabletop() -> void:
	_clear_round()
	_round_number = _history.size() + 1
	_attempt += 1
	var last_tier := DuelPool.Tier.NONE
	if _opponent.predicts() and not _history.is_empty():
		last_tier = _tiers[_history.back().player.item]
	_ai_pick = _opponent.choose(
		_ai_remaining,
		_player_score,
		_ai_score,
		last_tier,
		_decision,
		_tiers,
	)
	_presentation.begin_tabletop(_ai_remaining)
	_phase = Phase.TABLETOP


func _reveal_if_ready() -> void:
	if not _locked or _presentation.status != DuelPresentation.Status.READY:
		return
	var ids := _fixtures[_ai_pick]
	_fixture_id = ids[_placement.randi_range(0, ids.size() - 1)]
	_revealed = { "player": _pending, "ai": _ai_pick }
	_phase = Phase.REVEAL


func _valid_distance(distance: float) -> bool:
	return is_finite(distance) and distance >= 0.0 and distance <= FINISH
