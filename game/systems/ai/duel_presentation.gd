class_name DuelPresentation
extends RefCounted

enum Status {
	IDLE,
	TESTING,
	TESTED,
	READY,
}

const TEST_SECONDS := 0.7
const NAMES: Array[String] = ["Pip", "Luma", "Rio", "Hazel", "Fin", "Aster", "Kit", "Sora"]

var nickname := ""
var status := Status.IDLE
var test_item := ""
var _cosmetics := RandomNumberGenerator.new()
var _performance := RandomNumberGenerator.new()
var _items := PackedStringArray()
var _starts := PackedFloat64Array()
var _ready_at := 0.0
var _elapsed := 0.0


func _init(presentation_seed: int) -> void:
	_cosmetics.seed = hash([presentation_seed, "nickname"])
	_performance.seed = hash([presentation_seed, "tabletop"])


func new_opponent() -> void:
	var previous := nickname
	while nickname == previous:
		var name := NAMES[_cosmetics.randi_range(0, NAMES.size() - 1)]
		nickname = name + str(_cosmetics.randi_range(10, 99))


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
