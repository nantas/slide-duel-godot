class_name DuelOpponentPersona
extends RefCounted

enum Status {
	IDLE,
	TESTING,
	TESTED,
	READY,
}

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


# 同名也必定同头像。
static func avatar_for(public_name: String) -> int:
	var value := public_name.to_lower().hash()
	var face := posmod(value, FACE_COUNT)
	var variant := posmod(floori(float(value) / float(FACE_COUNT)), 25)
	# 每五次抽取约有一次戴镜。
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
	advance_tabletop(seconds)


func advance_tabletop(seconds: float) -> void:
	_elapsed += seconds
	if _elapsed >= _ready_at:
		status = Status.READY
		test_item = ""
		return
	for i: int in _items.size():
		if _elapsed >= _starts[i]:
			test_item = _items[i]
			status = Status.TESTING if _elapsed < _starts[i] + TEST_SECONDS else Status.TESTED
