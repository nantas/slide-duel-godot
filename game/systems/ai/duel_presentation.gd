class_name DuelPresentation
extends RefCounted

enum Status {
	IDLE,
	TESTING,
	TESTED,
	READY,
}

const PHASE := DuelMatch.Phase
const SIDE := DuelMatch.Side
const TEST_SECONDS := 0.7
const FACE_COUNT := 4 * 15 * 26
const AVATARS := FACE_COUNT * 6
const NAMES: Array[String] = ["Pip", "Luma", "Rio", "Hazel", "Fin", "Aster", "Kit", "Sora"]

var nickname := ""
var avatar_id: int:
	get:
		return avatar_for(nickname)
var status := Status.IDLE
var test_item := ""
var _cosmetics := RandomNumberGenerator.new()
var _performance := RandomNumberGenerator.new()
var _items := PackedStringArray()
var _starts := PackedFloat64Array()
var _ready_at := 0.0
var _elapsed := 0.0


static func avatar_for(public_name: String) -> int:
	var value := public_name.to_lower().hash()
	var face := value % FACE_COUNT
	# 每五次抽取约有一次戴镜，再在五款镜框中等概率选择。
	var variant := floori(value / float(FACE_COUNT)) % 25
	return face if variant >= 5 else face + (variant + 1) * FACE_COUNT


static func reel_for(public_name: String, reduced_motion: bool = false) -> PackedInt32Array:
	var reel := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([public_name, "reel"])
	var final := avatar_for(public_name)
	for i: int in (2 if reduced_motion else 13):
		var pick := rng.randi_range(0, AVATARS - 2)
		reel.append(pick if pick < final else pick + 1)
	reel.append(final)
	return reel


static func vs_timeline(rematch: bool) -> Dictionary:
	var timings := [1200, 250, 450, 200, 450] if rematch else [2200, 400, 550, 250, 600]
	return {
		"duration": 4.0 if rematch else 8.0,
		"roll": timings[0],
		"hold": timings[1],
		"move": timings[2],
		"reveal_delay": timings[3],
		"fadeout": timings[4],
	}


static func derive_emotion(
	view: Dictionary,
	player: bool,
	seconds: float,
	confirmed: bool = false,
	winrate: float = -1.0,
	ai_hit_wall: bool = false,
	confused: bool = false,
) -> String:
	match view.phase:
		PHASE.TABLETOP, PHASE.CONFIRM:
			var ready: bool = confirmed if player else view.ai_status == Status.READY
			if ready:
				return "smug"
			if confused:
				return "confused"
			if seconds >= 16.0:
				return "sweating"
			if seconds >= 8.0:
				return "thinking"
		PHASE.REVEAL, PHASE.PREPARE:
			if winrate >= 0.0 and winrate <= 0.3:
				return "shocked"
		PHASE.RACING:
			if not player and ai_hit_wall:
				return "shocked"
		PHASE.ROUND_RESULT, PHASE.SAME_CELL, PHASE.MATCH_RESULT:
			var winner: int = view.match_winner
			if view.phase != PHASE.MATCH_RESULT:
				winner = view.round_result.winner
			if winner != SIDE.NONE:
				return "victory" if (winner == SIDE.PLAYER) == player else "defeat"
	return "calm"


## 事件时间从亮牌、首次撞板或本轮结算算起。不会读取玩家待定选择或 AI 暗选。
static func derive_bubble(
	view: Dictionary,
	seconds: float,
	event_age: float = INF,
	ai_winrate: float = -1.0,
) -> Dictionary:
	match view.phase:
		PHASE.REVEAL, PHASE.PREPARE:
			var item := DuelItems.get_item(view.revealed.ai)
			var shock := event_age < 1.2 and ai_winrate >= 0.0 and ai_winrate <= 0.3
			return {
				"priority": 1,
				"text": "对手本轮：" + item.display_name,
				"icon": "?!" if shock else "",
			}
		PHASE.TABLETOP, PHASE.CONFIRM:
			if view.ai_status == Status.READY:
				return { "priority": 2, "text": "已就绪" }
			if view.ai_status in [Status.TESTING, Status.TESTED]:
				var verb := "试玩" if view.ai_status == Status.TESTING else "试过"
				var item := DuelItems.get_item(view.ai_test_item)
				return { "priority": 2, "text": verb + " · " + item.display_name }
			match derive_emotion(view, false, seconds):
				"thinking":
					return { "priority": 3, "text": "…？" }
				"sweating":
					return { "priority": 3, "text": "汗…" }
		PHASE.RACING:
			if event_age < 1.4:
				return { "priority": 3, "text": "?!" }
		PHASE.ROUND_RESULT:
			if not view.round_result.exact_tie and event_age < 1.6:
				return {
					"priority": 3,
					"text": "★ ★" if view.round_result.winner == SIDE.AI else "晕…",
				}
	return { }


func _init(presentation_seed: int) -> void:
	_cosmetics.seed = hash([presentation_seed, "nickname"])
	_performance.seed = hash([presentation_seed, "tabletop"])


func new_opponent() -> void:
	var previous := avatar_id
	var stem := NAMES[_cosmetics.randi_range(0, NAMES.size() - 1)]
	var suffix := str(_cosmetics.randi_range(10, 99))
	var style := _cosmetics.randf()
	if style < 0.25:
		nickname = stem + "." + suffix
	elif style < 0.50:
		nickname = ["latte", "peach", "toast", "mochi"][_cosmetics.randi_range(0, 3)] + suffix
	elif style < 0.70:
		nickname = stem + "Sky" + suffix
	elif style < 0.85:
		nickname = stem + stem.to_lower() + suffix
	else:
		nickname = "hey_" + stem + suffix
	# 同名也必定同头像。改变末位 ASCII 码保证哈希不同，无须重抽。
	if avatar_id == previous:
		nickname = nickname.left(-1) + ("1" if nickname.ends_with("0") else "0")


func vs_reel(reduced_motion: bool = false) -> PackedInt32Array:
	return reel_for(nickname, reduced_motion)


func reset_tabletop() -> void:
	status = Status.IDLE
	test_item = ""
	_items.clear()
	_starts.clear()
	_elapsed = 0.0
	_ready_at = 1.3


func begin_tabletop(remaining: PackedStringArray) -> void:
	reset_tabletop()
	if _performance.randf() < 0.25:
		return
	var pool := remaining.duplicate()
	var count := mini(_performance.randi_range(1, 2), pool.size())
	for i: int in count:
		var index := _performance.randi_range(0, pool.size() - 1)
		_items.append(pool[index])
		pool.remove_at(index)
		var start := _performance.randf_range(0.8, 1.6)
		if i > 0:
			start = maxf(_ready_at, start + _performance.randf_range(1.2, 2.4))
		_starts.append(start)
		_ready_at = start + 2.0 * TEST_SECONDS


func advance_time(seconds: float) -> void:
	_elapsed += seconds
	if _elapsed >= _ready_at:
		status = Status.READY
		test_item = ""
		return
	for i: int in _items.size():
		if _elapsed >= _starts[i]:
			test_item = _items[i]
			status = Status.TESTING if _elapsed < _starts[i] + TEST_SECONDS else Status.TESTED
