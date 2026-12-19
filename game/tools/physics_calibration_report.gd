extends SceneTree

const DEFAULT_OUT := "res://reports/physics_tuning/calibration_report.json"
const MAX_STEPS := 1400
const SAMPLE_FIXTURES := {
	"hotdog": ["hotdog_cradled", "hotdog_inverted"],
	"nunchaku": DuelItems.NUNCHAKU_POSES,
}

var _race: DuelRace
var _finished_record: Dictionary = { }
var _has_finished := false
var _anomalies: Array[Dictionary] = []
var _curve_peak: Array[float] = [0.0, 0.0]
var _curve_exit: Array[float] = [-1.0, -1.0]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var opts := _parse_args(OS.get_cmdline_user_args())
	if opts.is_empty():
		push_error(
			"用法：-- [--items id1,id2] [--catalog <json>] "
			+ "[--out <json>] [--mode all|baseline|gameplay]"
		)
		quit(1)
		return
	var catalog_path: String = opts.catalog
	var snapshot: Dictionary = { }
	if not catalog_path.is_empty():
		snapshot = DuelPhysicsCatalog.load_snapshot_from_file(_res_or_abs(catalog_path))
		if snapshot.is_empty():
			push_error("无法读取目录快照：" + catalog_path)
			quit(1)
			return
		var validation := DuelPhysicsCatalog.validate_snapshot(snapshot)
		if not validation.is_empty():
			push_error("目录快照校验失败：" + validation)
			quit(1)
			return
		DuelPhysicsCatalog.set_draft(snapshot)
	else:
		DuelPhysicsCatalog.clear_draft()
		DuelPhysicsCatalog.reload_from_disk()
	_race = DuelRace.new()
	root.add_child(_race)
	_race.sampled.connect(_on_sampled)
	_race.finished.connect(_on_finished)
	_race.anomaly_detected.connect(_on_anomaly)
	var item_ids: Array[String] = opts.items
	var mode: String = opts.mode
	var active := DuelPhysicsCatalog.active_snapshot()
	var results := { }
	for id: String in item_ids:
		if not DuelItems.can_simulate(id):
			push_error("未知或不可模拟物品：" + id)
			DuelPhysicsCatalog.clear_draft()
			quit(1)
			return
		results[id] = await _evaluate_item(id, mode, active)
	var source := catalog_path if not catalog_path.is_empty() else DuelPhysicsCatalog.CATALOG_PATH
	var report := {
		"schema_version": 1,
		"catalog_source": source,
		"env_fingerprint": DuelPhysicsCatalog.env_fingerprint(active),
		"catalog_fingerprint": DuelRace.fingerprint(active),
		"mode": mode,
		"engine": Engine.get_version_info().string,
		"physics_hz": Engine.physics_ticks_per_second,
		"items": results,
	}
	var out_path := _res_or_abs(opts.out)
	var parent_dir := out_path.get_base_dir()
	if not parent_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(parent_dir))
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null or not file.store_string(JSON.stringify(report, "\t") + "\n"):
		push_error("无法写入校准报告：" + out_path)
		DuelPhysicsCatalog.clear_draft()
		quit(1)
		return
	file.close()
	print("校准报告已写入：", out_path, "（物品数 ", item_ids.size(), "）")
	DuelPhysicsCatalog.clear_draft()
	quit(0)


func _parse_args(args: PackedStringArray) -> Dictionary:
	var items: Array[String] = []
	var catalog := ""
	var out := DEFAULT_OUT
	var mode := "all"
	var i := 0
	while i < args.size():
		var arg := args[i]
		i += 1
		if arg == "--items" and i < args.size():
			for token: String in args[i].split(",", false):
				var trimmed := token.strip_edges()
				if not trimmed.is_empty():
					items.append(trimmed)
			i += 1
		elif arg == "--catalog" and i < args.size():
			catalog = args[i]
			i += 1
		elif arg == "--out" and i < args.size():
			out = args[i]
			i += 1
		elif arg == "--mode" and i < args.size():
			mode = args[i]
			i += 1
		else:
			return { }
	if mode not in ["all", "baseline", "gameplay", "fingerprints"]:
		return { }
	if items.is_empty():
		for id: String in DuelItems.IDS:
			items.append(id)
		for id: String in DuelItems.SAMPLE_IDS:
			items.append(id)
	return { "items": items, "catalog": catalog, "out": out, "mode": mode }


func _res_or_abs(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://") or path.is_absolute_path():
		return path
	if path.begins_with("game/"):
		return "res://" + path.trim_prefix("game/")
	return ProjectSettings.globalize_path("res://").path_join("..").simplify_path().path_join(path)


func _evaluate_item(id: String, mode: String, snapshot: Dictionary) -> Dictionary:
	var item := DuelItems.get_item(id)
	var sample_only := id in DuelItems.SAMPLE_IDS
	var entry := {
		"item_id": id,
		"display_name": item.display_name,
		"sample_only": sample_only,
		"item_fingerprint": DuelPhysicsCatalog.item_fingerprint(id, snapshot),
		"materials": _item_materials(id, snapshot),
	}
	if mode == "fingerprints":
		return entry
	if sample_only:
		var sample_runs: Array[Dictionary] = []
		var fixture_names: Array = SAMPLE_FIXTURES.get(id, [])
		for fixture_id: String in fixture_names:
			var fixture := DuelItems.sample_fixture(id, fixture_id)
			var run := await _run_single(id, fixture)
			run["fixture_id"] = fixture_id
			sample_runs.append(run)
		entry["samples"] = sample_runs
		entry["summary"] = _summarize_runs(sample_runs)
		return entry
	if mode in ["all", "baseline"]:
		var base_fixture := DuelItems.baseline_fixture(id)
		var base_run := await _run_single(id, base_fixture)
		base_run["fixture_id"] = base_fixture.id
		entry["baseline"] = base_run
	if mode in ["all", "gameplay"]:
		var gp_runs: Array[Dictionary] = []
		var ids := DuelItems.validated_fixture_ids()[id] as Array
		for i: int in range(0, ids.size(), 2):
			var left_id := str(ids[i])
			var right_id := str(ids[i + 1]) if i + 1 < ids.size() else ""
			if right_id.is_empty():
				var one := await _run_single(id, DuelItems.gameplay_fixture(id, left_id))
				one["fixture_id"] = left_id
				gp_runs.append(one)
			else:
				var pair := await _run_pair(
					id,
					DuelItems.gameplay_fixture(id, left_id),
					left_id,
					right_id,
				)
				gp_runs.append_array(pair)
		entry["gameplay"] = _summarize_runs(gp_runs)
	return entry


func _item_materials(id: String, snapshot: Dictionary) -> Dictionary:
	var out := { }
	for part_id: String in DuelPhysicsCatalog.item_part_ids(id, snapshot):
		var profile := DuelPhysicsCatalog.part_profile(id, part_id, snapshot)
		out[part_id] = str(profile.get("material_id", ""))
	return out


func _run_single(id: String, fixture: DuelItems.Fixture) -> Dictionary:
	_reset_trackers()
	_race.clear()
	if not _race.prepare_single(id, fixture) or not _race.release():
		return {
			"distance": 0.0,
			"steps": 0,
			"hit_wall": false,
			"settled": false,
			"curve_speed_ratio": 0.0,
			"anomalies": ["prepare_failed: " + _race.prepare_error],
		}
	await _step_until_done()
	return _extract_lane_result(0)


func _run_pair(
	id: String,
	left_fixture: DuelItems.Fixture,
	left_id: String,
	right_id: String,
) -> Array[Dictionary]:
	_reset_trackers()
	_race.clear()
	if not _race.prepare_pair(42, 1, id, left_fixture, id, right_id) or not _race.release():
		var err := {
			"distance": 0.0,
			"steps": 0,
			"hit_wall": false,
			"settled": false,
			"curve_speed_ratio": 0.0,
			"anomalies": ["prepare_failed: " + _race.prepare_error],
		}
		var a := err.duplicate(true)
		a["fixture_id"] = left_id
		var b := err.duplicate(true)
		b["fixture_id"] = right_id
		return [a, b]
	await _step_until_done()
	var left_res := _extract_lane_result(0)
	left_res["fixture_id"] = left_id
	var right_res := _extract_lane_result(1)
	right_res["fixture_id"] = right_id
	return [left_res, right_res]


func _reset_trackers() -> void:
	_finished_record = { }
	_has_finished = false
	_anomalies.clear()
	_curve_peak = [0.0, 0.0]
	_curve_exit = [-1.0, -1.0]


func _step_until_done() -> void:
	for _tick: int in MAX_STEPS:
		await physics_frame
		if _has_finished:
			return


func _on_sampled(_step: int, lanes: Array[Dictionary]) -> void:
	for lane: int in lanes.size():
		var sample := lanes[lane]
		var pos: Vector3 = sample.get("anchor_world", sample.transform.origin)
		var speed: float = sample.velocity.length()
		if pos.z <= DuelTrack.FLAT_Z:
			_curve_peak[lane] = maxf(_curve_peak[lane], speed)
		elif _curve_exit[lane] < 0.0:
			_curve_exit[lane] = speed


func _on_finished(record: Dictionary) -> void:
	_finished_record = record
	_has_finished = true


func _on_anomaly(detail: Dictionary) -> void:
	_anomalies.append(
		{
			"lane": int(detail.get("lane", -1)),
			"reason": str(detail.get("reason", "anomaly")),
			"part_id": str(detail.get("part_id", "")),
		}
	)
	_finished_record = { "final": detail.get("lanes", []), "anomaly": detail }
	_has_finished = true


func _extract_lane_result(lane: int) -> Dictionary:
	var lane_anomalies: Array[String] = []
	for item: Dictionary in _anomalies:
		if int(item.get("lane", -1)) == lane:
			lane_anomalies.append(str(item.get("reason", "anomaly")))
	if not _has_finished or not _finished_record.has("final"):
		lane_anomalies.append("timeout")
		return {
			"distance": 0.0,
			"steps": MAX_STEPS,
			"hit_wall": false,
			"settled": false,
			"curve_speed_ratio": 0.0,
			"anomalies": lane_anomalies,
		}
	var finals: Array = _finished_record.final
	if lane >= finals.size():
		lane_anomalies.append("missing_final")
		return {
			"distance": 0.0,
			"steps": 0,
			"hit_wall": false,
			"settled": false,
			"curve_speed_ratio": 0.0,
			"anomalies": lane_anomalies,
		}
	var final_state: Dictionary = finals[lane]
	var has_anomaly := bool(final_state.get("anomaly", false)) or not lane_anomalies.is_empty()
	if bool(final_state.get("anomaly", false)) and lane_anomalies.is_empty():
		lane_anomalies.append("telemetry_anomaly")
	var score_s := float(final_state.get("s", 0.0))
	if not is_finite(score_s):
		score_s = 0.0
		has_anomaly = true
		lane_anomalies.append("non_finite_s")
	var settled := bool(final_state.get("settled", false)) and not has_anomaly
	var stop_steps: Array = _finished_record.get("stop_steps", [])
	var step_count := int(stop_steps[lane]) if lane < stop_steps.size() else 0
	var ratio := 0.0
	if _curve_peak[lane] > 0.001 and _curve_exit[lane] >= 0.0:
		ratio = _curve_exit[lane] / _curve_peak[lane]
	return {
		"distance": score_s,
		"steps": step_count,
		"hit_wall": bool(final_state.get("hit_wall", false)),
		"settled": settled,
		"curve_speed_ratio": ratio,
		"anomalies": lane_anomalies,
	}


func _summarize_runs(runs: Array[Dictionary]) -> Dictionary:
	var valid_distances: Array[float] = []
	var ratios: Array[float] = []
	var wall_hits := 0
	var settled_count := 0
	var anomalies: Array[Dictionary] = []
	for run: Dictionary in runs:
		if bool(run.get("settled", false)):
			settled_count += 1
			valid_distances.append(float(run.get("distance", 0.0)))
			var r := float(run.get("curve_speed_ratio", 0.0))
			if r > 0.0:
				ratios.append(r)
		else:
			anomalies.append(
				{
					"fixture_id": str(run.get("fixture_id", "")),
					"reasons": run.get("anomalies", []),
				}
			)
		if bool(run.get("hit_wall", false)):
			wall_hits += 1
	valid_distances.sort()
	ratios.sort()
	var total := runs.size()
	var p10 := _percentile(valid_distances, 0.10)
	var median := _percentile(valid_distances, 0.50)
	var p90 := _percentile(valid_distances, 0.90)
	var min_dist := valid_distances[0] if not valid_distances.is_empty() else 0.0
	var max_dist := (
		valid_distances[valid_distances.size() - 1] if not valid_distances.is_empty() else 0.0
	)
	return {
		"count": total,
		"valid_count": valid_distances.size(),
		"median": median,
		"p10": p10,
		"p90": p90,
		"min": min_dist,
		"max": max_dist,
		"pose_spread": p90 - p10,
		"wall_hit_rate": float(wall_hits) / float(maxi(total, 1)),
		"settle_rate": float(settled_count) / float(maxi(total, 1)),
		"curve_speed_ratio": _percentile(ratios, 0.50),
		"anomalies": anomalies,
	}


func _percentile(sorted: Array[float], q: float) -> float:
	if sorted.is_empty():
		return 0.0
	if sorted.size() == 1:
		return sorted[0]
	var pos := clampf(q, 0.0, 1.0) * float(sorted.size() - 1)
	var lo := int(floor(pos))
	var hi := mini(lo + 1, sorted.size() - 1)
	var frac := pos - float(lo)
	return lerpf(sorted[lo], sorted[hi], frac)
