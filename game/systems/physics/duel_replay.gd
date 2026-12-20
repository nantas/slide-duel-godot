class_name DuelReplay
extends RefCounted

# 同平台、同构建、同配置按固定步模拟。二进制保留 Godot 原生值，不经过文本舍入。
const TOLERANCE := 0.0
const BASIS := "同平台、同 Godot 构建和物理指纹，固定步且原生二进制无十进制舍入，逐字段精确相等。"
const AGGREGATE_OBSERVATIONS := [
	"leading_part_id",
	"bounds_world",
	"valid_part_count",
	"anomaly",
	"anomaly_parts",
]
const OBSERVATIONS := [
	"center_world",
	"impact_speed",
	"air_contacts",
	"quiet",
	"settled",
	"wrapping_up",
	"leading_part_id",
	"bounds_world",
	"valid_part_count",
	"anomaly",
	"anomaly_parts",
]


static func load_binary(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 4:
		return { }
	var value: Variant = file.get_var()
	return value if value is Dictionary else { }


static func result(record: Dictionary) -> Dictionary:
	if record.initial.size() == 1:
		return { }
	var player: Dictionary = record.final[0]
	var ai: Dictionary = record.final[1]
	var player_anchor: Vector3 = player.get("anchor_world", Vector3.ZERO)
	var ai_anchor: Vector3 = ai.get("anchor_world", Vector3.ZERO)
	if (
		player.get("anomaly", false) or ai.get("anomaly", false) or not is_finite(player.s)
		or not is_finite(ai.s) or not player_anchor.is_finite() or not ai_anchor.is_finite()
	):
		return {
			"anomaly": true,
			"player_anomaly_parts": player.get("anomaly_parts", []),
			"ai_anomaly_parts": ai.get("anomaly_parts", []),
		}
	return DuelTrack.measure_round(
		record.get("round_number", 1),
		record.initial[0].item,
		record.initial[1].item,
		player.s,
		ai.s,
		player.hit_wall,
		ai.hit_wall,
		player.get("leading_part_id", record.initial[0].item),
		ai.get("leading_part_id", record.initial[1].item),
		player_anchor,
		ai_anchor,
	)


static func trace_for(record: Dictionary, samples: Array[Dictionary]) -> Dictionary:
	return {
		"fingerprint": record.fingerprint,
		"record": record,
		"samples": samples,
		"result": result(record),
	}


static func compare(expected: Dictionary, actual: Dictionary) -> Dictionary:
	var fingerprint := DuelRace.fingerprint()
	for trace: Dictionary in [expected, actual]:
		if trace.get("fingerprint") != fingerprint:
			return _difference(0, -1, "fingerprint", fingerprint, trace.get("fingerprint"))
		if not trace.get("record") is Dictionary:
			return _difference(0, -1, "record", "Dictionary", trace.get("record"))
		if trace.record.get("fingerprint") != fingerprint:
			return _difference(
				0,
				-1,
				"record.fingerprint",
				fingerprint,
				trace.record.get("fingerprint"),
			)
		if not trace.get("samples") is Array or trace.samples.is_empty():
			return _difference(0, -1, "samples", "non-empty", null)
	var record: Dictionary = expected.record
	if not record.get("stop_steps") is Array or record.stop_steps.is_empty():
		return _difference(0, -1, "stop_steps", "non-empty", null)
	var count: int = record.stop_steps.size()
	for stop: Variant in record.stop_steps:
		if not stop is int or stop <= 0:
			return _difference(0, -1, "stop_steps", "positive int", stop)
	var last: int = record.stop_steps.max()
	for step: int in maxi(last + 1, maxi(expected.samples.size(), actual.samples.size())):
		for trace: Dictionary in [expected, actual]:
			if step >= trace.samples.size() or step > last:
				return _difference(step, -1, "samples", last + 1, trace.samples.size())
			var sample: Variant = trace.samples[step]
			if not sample is Dictionary or sample.get("step") != step:
				return _difference(
					step,
					-1,
					"step",
					step,
					sample.get("step") if sample is Dictionary else null,
				)
			if not sample.get("lanes") is Array or sample.lanes.size() != count:
				return _difference(step, -1, "lanes", count, sample.get("lanes"))
		for lane: int in count:
			var a: Variant = expected.samples[step].lanes[lane]
			var b: Variant = actual.samples[step].lanes[lane]
			if not a is Dictionary or not b is Dictionary or a.is_empty() or b.is_empty():
				return _difference(step, lane, "sample", a, b)
			for key: String in [
				"transform",
				"anchor_world",
				"s",
				"velocity",
				"spin",
				"contacts",
				"hit_wall",
			] + OBSERVATIONS:
				if not a.has(key) or not b.has(key):
					return _difference(step, lane, key, a.get(key), b.get(key))
			var b_cmp: Dictionary = b
			for collection_key: String in ["parts", "constraints"]:
				var expected_has_collection: bool = (
					record.get("final") is Array and lane < record.final.size()
					and record.final[lane] is Dictionary
					and (record.final[lane] as Dictionary).has(collection_key)
				)
				if (
					not a.has(collection_key) and not expected_has_collection
					and b.has(collection_key)
				):
					if b_cmp == b:
						b_cmp = b.duplicate()
					b_cmp.erase(collection_key)
					continue
				if a.has(collection_key) or b.has(collection_key):
					var collection_diff := _compare_collection(
						step,
						lane,
						collection_key,
						a.get(collection_key, []),
						b.get(collection_key, []),
					)
					if not collection_diff.is_empty():
						return collection_diff
			var diff := _fields(step, lane, a, b_cmp)
			if not diff.is_empty():
				return diff
	var mismatch := record_difference(record, actual.record)
	if not mismatch.is_empty():
		return mismatch
	if not expected.get("result") is Dictionary or not actual.get("result") is Dictionary:
		return _difference(last, -1, "result", expected.get("result"), actual.get("result"))
	return _fields(last, -1, expected.result, actual.result)


static func record_difference(source: Dictionary, actual: Dictionary) -> Dictionary:
	# 旧版点赋值写入了 StringName 键。只剔除对应版本尚未记录的观测字段。
	var expected := { }
	for key: Variant in source:
		expected[str(key)] = source[key]
	var current := actual.duplicate(true)
	if not expected.has("fingerprint") and current.has("final"):
		current.erase("fingerprint")
		for lane_index: int in current.final.size():
			var lane: Dictionary = current.final[lane_index]
			var expected_lane: Dictionary = (
				expected.final[lane_index]
				if (
					expected.get("final") is Array and lane_index < expected.final.size()
					and expected.final[lane_index] is Dictionary
				)
				else { }
			)
			for key: String in OBSERVATIONS:
				if not expected_lane.has(key):
					lane.erase(key)
			for key: String in ["parts", "constraints"]:
				if not expected_lane.has(key):
					lane.erase(key)
		if not expected.has("engine_version"):
			for key: String in ["engine_version", "physics_hz", "wall_hit_steps", "wrapped_up"]:
				current.erase(key)
			for lane: Dictionary in current.final:
				lane.erase("anchor_world")
	elif (
		expected.get("final") is Array and not expected.final.is_empty()
		and expected.final[0] is Dictionary
		and not expected.final[0].has("leading_part_id") and current.get("final") is Array
	):
		# #9 基线记录尚无多部件聚合字段，回放时只剔除这组新增字段并保持其余字段零容差对齐。
		for lane: Dictionary in current.final:
			for key: String in AGGREGATE_OBSERVATIONS:
				lane.erase(key)
	if current.get("final") is Array and expected.get("final") is Array:
		for lane_index: int in mini(current.final.size(), expected.final.size()):
			if current.final[lane_index] is Dictionary and expected.final[lane_index] is Dictionary:
				var cur_lane: Dictionary = current.final[lane_index]
				var exp_lane: Dictionary = expected.final[lane_index]
				for key: String in ["parts", "constraints"]:
					if not exp_lane.has(key):
						cur_lane.erase(key)
	var last := 0
	if actual.has("stop_steps") and not actual.stop_steps.is_empty():
		last = actual.stop_steps.max()
	for field: String in ["initial", "final", "wall_hit_steps", "stop_steps", "wrapped_up"]:
		if not current.has(field) and not expected.has(field):
			continue
		var step := 0 if field == "initial" else last
		var a: Variant = expected.get(field)
		var b: Variant = current.get(field)
		if not a is Array or not b is Array or a.size() != b.size():
			return _difference(step, -1, field, a, b)
		for lane: int in a.size():
			if a[lane] is Dictionary and b[lane] is Dictionary:
				var diff := _fields(step, lane, a[lane], b[lane])
				if not diff.is_empty():
					return diff
			elif a[lane] != b[lane]:
				return _difference(step, lane, field, a[lane], b[lane])
	return _fields(last, -1, expected, current)


static func _compare_collection(
	step: int,
	lane: int,
	collection_key: String,
	expected: Variant,
	actual: Variant,
) -> Dictionary:
	if not expected is Array or not actual is Array or expected.size() != actual.size():
		return _difference(step, lane, collection_key, expected, actual)
	for index: int in expected.size():
		var left: Variant = expected[index]
		var right: Variant = actual[index]
		if not left is Dictionary or not right is Dictionary:
			if left != right:
				return _difference(step, lane, collection_key, left, right)
			continue
		var item_id := str(left.get("id", left.get("part_id", index)))
		var diff := _fields(step, lane, left, right)
		if not diff.is_empty():
			if collection_key == "constraints":
				diff["constraint_id"] = item_id
			elif collection_key == "parts":
				diff["part_id"] = item_id
			return diff
	return { }


static func _fields(step: int, lane: int, a: Dictionary, b: Dictionary) -> Dictionary:
	for key: String in a:
		if not b.has(key) or typeof(a[key]) != typeof(b[key]) or a[key] != b[key]:
			return _difference(step, lane, key, a[key], b.get(key))
	for key: String in b:
		if not a.has(key):
			return _difference(step, lane, key, null, b[key])
	return { }


static func _difference(
	step: int,
	lane: int,
	field: String,
	expected: Variant,
	actual: Variant,
) -> Dictionary:
	return { "step": step, "lane": lane, "field": field, "expected": expected, "actual": actual }
