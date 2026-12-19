class_name DuelWinrates
extends RefCounted

const PATH := "res://systems/duel/winrates.json"
const ALGORITHM := "jolt-baseline-v1"
const SEED := 20261210
const SAMPLES := 2000
const COMPARISONS := SAMPLES * SAMPLES


static func ids() -> Array[String]:
	var all := DuelItems.IDS + DuelItems.SAMPLE_IDS
	all.sort()
	return all


static func item_hash(id: String) -> String:
	var pose := DuelItems.baseline_fixture(id)
	var config := [
		DuelPhysicsCatalog.item_fingerprint(id),
		pose.quaternion,
		pose.lateral_ratio,
		pose.s_ratio,
		pose.lift_ratio,
		pose.initial_angvel,
	]
	return var_to_bytes(config).hex_encode().sha256_text()


static func config_hash(hashes: Dictionary, track_hash: String) -> String:
	return JSON.stringify([ALGORITHM, SEED, SAMPLES, track_hash, hashes]).sha256_text()


static func load_verified() -> Dictionary:
	return verified(DuelPhysicsCatalog.load_snapshot_from_file(PATH))


## 数据不完整或物理参数变化时整表失效，调用方不得把缺项当成五五开。
static func verified(table: Dictionary) -> Dictionary:
	var items := ids()
	var count := items.size() * (items.size() + 1) / 2
	if (
		table.get("mode") != "fast" or table.get("algoVersion") != ALGORITHM
		or table.get("seed") != SEED or table.get("samplesPerItem") != SAMPLES
		or table.get("samplesPerPair") != COMPARISONS
		or table.get("totalMatches") != count * COMPARISONS
		or table.get("totalAnomalies") != 0 or table.get("mirrorMaxDeviation") != 0
		or not table.get("generatedAt") is String or table.generatedAt.is_empty()
		or not table.get("pairs") is Dictionary or table.pairs.size() != count
	):
		return { }
	var track_hash := DuelPhysicsCatalog.env_fingerprint()
	var hashes := { }
	for id: String in items:
		hashes[id] = item_hash(id)
	if (
		table.get("trackPhysicsHash") != track_hash or table.get("itemPhysicsHashes") != hashes
		or table.get("configHash") != config_hash(hashes, track_hash)
	):
		return { }
	var rates := { }
	for i: int in items.size():
		var a := items[i]
		for j: int in range(i, items.size()):
			var b := items[j]
			var key := a + "__" + b
			var entry: Variant = table.pairs.get(key)
			if not entry is Dictionary or not _valid_pair(entry, a, b):
				return { }
			var rate := 0.5 if a == b else float(entry.winRateA)
			rates[key] = rate
			rates[b + "__" + a] = 1.0 - rate
	return rates


static func _valid_pair(pair: Dictionary, a: String, b: String) -> bool:
	if pair.get("itemA") != a or pair.get("itemB") != b or pair.get("sampleCount") != COMPARISONS:
		return false
	for key: String in ["winsA", "winsB", "ties"]:
		var value: Variant = pair.get(key)
		if not _in_range(value, COMPARISONS) or value != floorf(value):
			return false
	if pair.winsA + pair.winsB + pair.ties != COMPARISONS:
		return false
	for key: String in ["winRateA", "winRateB", "hitWallRateA", "hitWallRateB", "sameCellRate"]:
		if not _in_range(pair.get(key), 1.0):
			return false
	var expected: float = (pair.winsA + 0.5 * pair.ties) / COMPARISONS
	if absf(pair.winRateA - expected) > 1e-12 or absf(pair.winRateB - (1.0 - expected)) > 1e-12:
		return false
	if a == b and expected != 0.5:
		return false
	for key: String in ["distanceSummaryA", "distanceSummaryB"]:
		var summary: Variant = pair.get(key)
		if not summary is Dictionary:
			return false
		for metric: String in ["mean", "median", "p10", "p90"]:
			if not _in_range(summary.get(metric), DuelMatch.FINISH):
				return false
		if summary.p10 > summary.median or summary.median > summary.p90:
			return false
	return true


static func _in_range(value: Variant, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= 0 and value <= maximum
