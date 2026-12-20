class_name DuelToolSupport
extends RefCounted

const CALIBRATION_MODES := ["all", "baseline", "gameplay", "fingerprints"]


static func parse_calibration_args(args: PackedStringArray, default_out: String) -> Dictionary:
	var items: Array[String] = []
	var catalog := ""
	var out := default_out
	var mode := "all"
	var index := 0
	while index < args.size():
		var arg := args[index]
		index += 1
		if arg in ["--items", "--catalog", "--out", "--mode"]:
			if index >= args.size() or args[index].begins_with("--"):
				return { }
			var value := str(args[index])
			index += 1
			match arg:
				"--items":
					for token: String in value.split(",", false):
						var trimmed := token.strip_edges()
						if not trimmed.is_empty():
							items.append(trimmed)
				"--catalog":
					catalog = value
				"--out":
					out = value
				"--mode":
					mode = value
		else:
			return { }
	if mode not in CALIBRATION_MODES:
		return { }
	return { "items": items, "catalog": catalog, "out": out, "mode": mode }


static func parse_replay_args(args: PackedStringArray, entry: String) -> Dictionary:
	var input := ""
	var compare := ""
	var out := ""
	var index := 0
	while index < args.size():
		var arg := args[index]
		index += 1
		if arg == "--official" and entry == "official":
			continue
		if arg == "--replay" and entry == "physics_lab":
			continue
		if arg in ["--out", "--compare"]:
			if index >= args.size() or args[index].is_empty() or args[index].begins_with("--"):
				return { }
			if arg == "--out":
				out = path(args[index])
			else:
				compare = path(args[index])
			index += 1
		elif input.is_empty() and not arg.begins_with("--"):
			input = path(arg)
		else:
			return { }
	if input.is_empty():
		return { }
	if out.is_empty():
		out = "res://reports/physics_replay/%s-%d-%d" % [
			entry,
			Time.get_unix_time_from_system(),
			OS.get_process_id(),
		]
	return { "input": input, "compare": compare, "out": out }


static func path(value: String) -> String:
	return "res://" + value.trim_prefix("game/") if value.begins_with("game/") else value


static func collect_replay_files(input: String) -> Array[String]:
	var files: Array[String] = []
	if not FileAccess.file_exists(input):
		return files
	if input.get_extension() == "bin":
		files.append(input)
		return files
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(input))
	if not data is Dictionary or not data.get("attempts") is Array or data.attempts.is_empty():
		return files
	var total := 0
	for summary: Dictionary in data.get("matches", []):
		total += int(summary.get("attempts", 0))
	if data.has("matches") and total != data.attempts.size():
		return []
	for row: Variant in data.attempts:
		if not row is Dictionary or not row.get("file") is String:
			return []
		var name: String = row.file
		if name != name.get_file() or name.get_extension() != "bin":
			return []
		var file_path := input.get_base_dir().path_join(name)
		if file_path in files or not FileAccess.file_exists(file_path):
			return []
		files.append(file_path)
	return files


static func quantile(sorted: Array[float], q: float) -> float:
	if sorted.is_empty():
		return 0.0
	if sorted.size() == 1:
		return sorted[0]
	var position := clampf(q, 0.0, 1.0) * float(sorted.size() - 1)
	var low := int(floor(position))
	var high := mini(low + 1, sorted.size() - 1)
	return lerpf(sorted[low], sorted[high], position - float(low))


static func summarize_distances(runs: Array[Dictionary]) -> Dictionary:
	var distances: Array[float] = []
	var ratios: Array[float] = []
	var wall_hits := 0
	var settled_count := 0
	var anomalies: Array[Dictionary] = []
	for run: Dictionary in runs:
		if bool(run.get("settled", false)):
			settled_count += 1
			distances.append(float(run.get("distance", 0.0)))
			var ratio := float(run.get("curve_speed_ratio", 0.0))
			if ratio > 0.0:
				ratios.append(ratio)
		else:
			anomalies.append(
				{
					"fixture_id": str(run.get("fixture_id", "")),
					"reasons": run.get("anomalies", []),
				}
			)
		if bool(run.get("hit_wall", false)):
			wall_hits += 1
	distances.sort()
	ratios.sort()
	var total := runs.size()
	var p10 := quantile(distances, 0.10)
	var median := quantile(distances, 0.50)
	var p90 := quantile(distances, 0.90)
	return {
		"count": total,
		"valid_count": distances.size(),
		"median": median,
		"p10": p10,
		"p90": p90,
		"min": distances[0] if not distances.is_empty() else 0.0,
		"max": distances[-1] if not distances.is_empty() else 0.0,
		"pose_spread": p90 - p10,
		"wall_hit_rate": float(wall_hits) / float(maxi(total, 1)),
		"settle_rate": float(settled_count) / float(maxi(total, 1)),
		"curve_speed_ratio": quantile(ratios, 0.50),
		"anomalies": anomalies,
	}
