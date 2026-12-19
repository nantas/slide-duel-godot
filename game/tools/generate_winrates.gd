# just play --headless --fixed-fps 60 -s res://tools/generate_winrates.gd
# 追加 -- --probe <id> <从零开始的序号>，复跑对应的单轨投放。
# 追加 -- --probe 检查全部投放路径，或 -- --sample <id> ... 强制重采指定物品的缓存。
extends SceneTree

const Rates := preload("res://systems/duel/duel_winrates.gd")
const CACHE := "res://reports/winrates/"
const MAX_STEPS := 120000

var _race := DuelRace.new()
var _rng := RandomNumberGenerator.new()


## 两组已排序的单轨距离做全笛卡尔积。二分计数保留精确平局与同格概率。
static func convolve(a: Array, b: Array) -> Dictionary:
	var total := a.size() * b.size()
	var wins := 0
	var ties := 0
	var same := 0
	for distance: float in a:
		var before := b.bsearch(distance)
		wins += before
		ties += b.bsearch(distance, false) - before
		var cell := floorf(distance)
		same += b.bsearch(cell + 1.0) - b.bsearch(cell)
	var rate := (wins + 0.5 * ties) / total
	return {
		"sampleCount": total,
		"winsA": wins,
		"winsB": total - wins - ties,
		"ties": ties,
		"winRateA": rate,
		"winRateB": 1.0 - rate,
		"sameCellRate": float(same) / total,
	}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(_race)
	var args := OS.get_cmdline_user_args()
	if (
		args.size() == 3 and args[0] == "--probe" and DuelItems.can_simulate(args[1])
		and args[2].is_valid_int() and args[2].to_int() >= 0 and args[2].to_int() < Rates.SAMPLES
	):
		var result := await _sample_item(args[1], 1, args[2].to_int())
		print("%s[%s] %d 步 %s" % [args[1], args[2], _race.steps, result])
		quit(1 if result.is_empty() else 0)
		return
	var probe := args == PackedStringArray(["--probe"])
	var selected := Rates.ids()
	if not args.is_empty() and not probe:
		if args.size() < 2 or args[0] != "--sample":
			push_error("用法：-- [--probe | --sample <id> ...]")
			quit(1)
			return
		selected.assign(args.slice(1))
	if (
		ProjectSettings.get_setting("physics/3d/physics_engine") != "Jolt Physics"
		or Engine.physics_ticks_per_second != DuelRace.HZ
	):
		push_error("胜率需要正式 Jolt 物理与 60 Hz 步长")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE))
	var distributions := { }
	for id: String in selected:
		if not DuelItems.can_simulate(id):
			push_error("未知物品 " + id)
			quit(1)
			return
		var count := 8 if probe else Rates.SAMPLES
		var metadata := {
			"algoVersion": Rates.ALGORITHM,
			"seed": Rates.SEED,
			"item": id,
			"samples": count,
			"trackPhysicsHash": DuelPhysicsCatalog.env_fingerprint(),
			"itemPhysicsHash": Rates.item_hash(id),
		}
		var path := CACHE + id + ".json"
		var cached := DuelPhysicsCatalog.load_snapshot_from_file(path) if args.is_empty() else { }
		if not _valid_cache(cached, metadata):
			cached = await _sample_item(id, count)
			if cached.is_empty():
				quit(1)
				return
			cached["metadata"] = metadata
			if not probe and not _write(path, cached):
				quit(1)
				return
		distributions[id] = cached
		print(
			"%s %d 条，碰板 %d，距离 %.4f–%.4f"
			% [id, count, cached.hits, cached.distances.front(), cached.distances.back()]
		)
	if args.is_empty():
		var table := _table(distributions)
		if Rates.verified(table).is_empty() or not _write(Rates.PATH, table):
			push_error("生成的胜率表未通过校验或无法保存")
			quit(1)
			return
		if Rates.load_verified().is_empty():
			push_error("胜率表读回失败")
			quit(1)
			return
		print(
			"已复验 %d 组对阵，每件 %d 次 Jolt 单轨，每组 %d 次卷积比较"
			% [table.pairs.size(), Rates.SAMPLES, Rates.COMPARISONS]
		)
	quit(0)


func _valid_cache(cache: Dictionary, expected: Dictionary) -> bool:
	var metadata: Variant = cache.get("metadata")
	if not metadata is Dictionary:
		return false
	for key: String in expected:
		if metadata.get(key) != expected[key]:
			return false
	var hits: Variant = cache.get("hits")
	if (
		not (hits is float or hits is int) or hits < 0
		or hits > Rates.SAMPLES or hits != floorf(hits)
	):
		return false
	var values: Variant = cache.get("distances")
	if not values is Array or values.size() != Rates.SAMPLES:
		return false
	var last := 0.0
	for value: Variant in values:
		if (
			not (value is float or value is int) or not is_finite(value)
			or value < last or value > DuelMatch.FINISH
		):
			return false
		last = value
	return true


func _table(distributions: Dictionary) -> Dictionary:
	var ids := Rates.ids()
	var track_hash := DuelPhysicsCatalog.env_fingerprint()
	var hashes := { }
	var pairs := { }
	var summaries := { }
	for id: String in ids:
		hashes[id] = Rates.item_hash(id)
		var values: Array = distributions[id].distances
		var sum := 0.0
		for value: float in values:
			sum += value
		summaries[id] = {
			"mean": sum / values.size(),
			"median": _percentile(values, 0.5),
			"p10": _percentile(values, 0.1),
			"p90": _percentile(values, 0.9),
		}
	for i: int in ids.size():
		var a := ids[i]
		for j: int in range(i, ids.size()):
			var b := ids[j]
			var pair := convolve(distributions[a].distances, distributions[b].distances)
			pair["itemA"] = a
			pair["itemB"] = b
			pair["distanceSummaryA"] = summaries[a]
			pair["distanceSummaryB"] = summaries[b]
			pair["hitWallRateA"] = float(distributions[a].hits) / Rates.SAMPLES
			pair["hitWallRateB"] = float(distributions[b].hits) / Rates.SAMPLES
			pairs[a + "__" + b] = pair
	return {
		"mode": "fast",
		"algoVersion": Rates.ALGORITHM,
		"seed": Rates.SEED,
		"samplesPerItem": Rates.SAMPLES,
		"samplesPerPair": Rates.COMPARISONS,
		"totalMatches": pairs.size() * Rates.COMPARISONS,
		"totalAnomalies": 0,
		"mirrorMaxDeviation": 0.0,
		"generatedAt": Time.get_datetime_string_from_system(true) + "Z",
		"trackPhysicsHash": track_hash,
		"itemPhysicsHashes": hashes,
		"configHash": Rates.config_hash(hashes, track_hash),
		"pairs": pairs,
	}


func _percentile(values: Array, q: float) -> float:
	var index := (values.size() - 1) * q
	return lerpf(values[floori(index)], values[ceili(index)], index - floorf(index))


func _sample_item(id: String, count: int, start: int = 0) -> Dictionary:
	var item := DuelItems.get_item(id)
	var spec := DuelAssembly.spec_for(item)
	var distances: Array[float] = []
	var hits := 0
	_rng.seed = Rates.SEED + id.hash()
	for _i: int in start:
		_launch(item)
	for i: int in range(start, start + count):
		_race.clear()
		var launch := _launch(item)
		if not _race.prepare_assemblies([spec], [launch], "single") or not _race.release():
			push_error("%s 第 %d 次投放失败 %s" % [id, i, _race.prepare_error])
			return { }
		for _step: int in MAX_STEPS:
			await physics_frame
			if _race.steps > 0 and _race.steps % (60 * DuelRace.HZ) == 0:
				print("%s[%d] 等待判停，步数 %d，距离 %s" % [id, i, _race.steps, _race.telemetry(0).s])
			if _race.state in [DuelRace.State.FINISHED, DuelRace.State.ABORTED]:
				break
		var lane := _race.telemetry(0)
		if (
			_race.state != DuelRace.State.FINISHED or not lane.settled
			or lane.anomaly or lane.valid_part_count < 1
			or not is_finite(lane.s) or lane.s < 0 or lane.s > DuelMatch.FINISH
		):
			push_error(
				"%s 第 %d 次异常或超时，状态 %d，步数 %d，%s %s"
				% [id, i, _race.state, _race.steps, lane, _race.first_anomaly()]
			)
			for body: DuelBody in _race.lane_bodies(0):
				print(body.telemetry())
			return { }
		distances.append(lane.s)
		hits += int(lane.hit_wall)
		if (i + 1) % 250 == 0:
			print("%s %d/%d" % [id, i + 1, count])
	distances.sort()
	return { "distances": distances, "hits": hits }


func _launch(item: DuelItems.Item) -> Dictionary:
	var pose := DuelItems.baseline_fixture(item.id)
	pose.quaternion *= Quaternion(Vector3.UP, _rng.randf_range(-0.14, 0.14))
	var placement := DuelTrack.placement(item, 0, pose)
	# 裸放位于投放盒中心，两个方向的扰动均小于所有物品的预留距离。
	placement.origin.x += _rng.randf_range(-0.035, 0.035)
	placement.origin.z += _rng.randf_range(-0.02, 0.02)
	var spin := pose.initial_angvel + Vector3(
		_rng.randf_range(-0.12, 0.12),
		_rng.randf_range(-0.35, 0.35),
		_rng.randf_range(-0.12, 0.12),
	)
	return {
		"item": item.id,
		"transform": placement,
		"spin": spin,
		"velocity": Vector3(_rng.randf_range(-0.04, 0.04), 0, _rng.randf_range(-0.04, 0.04)),
	}


func _write(path: String, data: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null or not file.store_string(JSON.stringify(data, "\t", true, true) + "\n"):
		push_error("无法写入 " + path)
		return false
	file.close()
	return true
