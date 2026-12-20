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


static func load_table() -> DuelTypes.WinrateTable:
	return verify_table(DuelPhysicsCatalog.load_snapshot_from_file(PATH))


static func load_verified() -> Dictionary:
	var table := load_table()
	return table.rates if table.ok else { }


static func verified(table: Dictionary) -> Dictionary:
	var result := verify_table(table)
	return result.rates if result.ok else { }


static func verify_table(table: Dictionary) -> DuelTypes.WinrateTable:
	var result := DuelTypes.WinrateTable.new()
	result.error = "胜率表为空"
	var items := ids()
	var count := items.size() * (items.size() + 1) / 2
	if table.get("mode") != "fast":
		result.error = "mode 无效"
		return result
	if table.get("algoVersion") != ALGORITHM:
		result.error = "算法版本不匹配"
		return result
	if table.get("seed") != SEED or table.get("samplesPerItem") != SAMPLES:
		result.error = "采样配置不匹配"
		return result
	if (
		table.get("samplesPerPair") != COMPARISONS
		or table.get("totalMatches") != count * COMPARISONS
	):
		result.error = "样本总数不匹配"
		return result
	if table.get("totalAnomalies") != 0 or table.get("mirrorMaxDeviation") != 0:
		result.error = "异常或镜像偏差不为零"
		return result
	if not table.get("generatedAt") is String or table.generatedAt.is_empty():
		result.error = "缺少生成时间"
		return result
	if not table.get("pairs") is Dictionary or table.pairs.size() != count:
		result.error = "配对数量不匹配"
		return result
	var track_hash := DuelPhysicsCatalog.env_fingerprint()
	var hashes := { }
	for id: String in items:
		hashes[id] = item_hash(id)
	if table.get("trackPhysicsHash") != track_hash:
		result.error = "赛道物理指纹不匹配"
		return result
	if table.get("itemPhysicsHashes") != hashes:
		result.error = "物品物理指纹不匹配"
		return result
	if table.get("configHash") != config_hash(hashes, track_hash):
		result.error = "配置指纹不匹配"
		return result
	for i: int in items.size():
		var a := items[i]
		for j: int in range(i, items.size()):
			var b := items[j]
			var key := a + "__" + b
			var entry: Variant = table.pairs.get(key)
			if not entry is Dictionary or not _valid_pair(entry, a, b):
				result.error = "配对记录无效：" + key
				return result
			var rate := 0.5 if a == b else float(entry.winRateA)
			result.rates[key] = rate
			result.rates[b + "__" + a] = 1.0 - rate
	result.ok = true
	result.error = ""
	return result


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
			if not _in_range(summary.get(metric), DuelTrack.FINISH_CELLS):
				return false
		if summary.p10 > summary.median or summary.median > summary.p90:
			return false
	return true


static func _in_range(value: Variant, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= 0 and value <= maximum
