class_name PhysicsReplayBatch
extends RefCounted

var _samples: Array[Dictionary] = []
var _result: Dictionary
var _air_contacts := 0
var _input := ""
var _compare := ""
var _out := ""
var _files: Array[String] = []
var _steps := 0
var _usec := 0
var _runs: Array[Dictionary] = []


func run(race: DuelRace, arena: DuelArena, entry: String) -> int:
	var args := OS.get_cmdline_user_args()
	if not _parse(args, entry) or not _collect():
		push_error("需要单条 .bin 或完整的 manifest.json，可选 --out <新目录> 和 --compare <轨迹目录>。")
		return 1
	if DirAccess.dir_exists_absolute(_out) or DirAccess.make_dir_recursive_absolute(_out) != OK:
		push_error("无法新建目录 " + _out)
		return 1
	print("轨迹目录 ", _out, "，指纹 ", DuelRace.fingerprint())
	print("容差 ", DuelReplay.TOLERANCE, "，", DuelReplay.BASIS)
	race.sampled.connect(_sample)
	race.finished.connect(_finish)
	var failure := { }
	for path: String in _files:
		failure = await _replay(race, arena, path)
		if not failure.is_empty():
			failure["file"] = path
			push_error("复跑失败 %s" % failure)
			break
	race.sampled.disconnect(_sample)
	race.finished.disconnect(_finish)
	var seconds := maxf(_usec * 0.000001, 0.000001)
	var report := {
		"entry": entry,
		"input": _input,
		"compare": _compare,
		"fingerprint": DuelRace.fingerprint(),
		"engine": Engine.get_version_info(),
		"cpu": OS.get_processor_name(),
		"physics_hz": Engine.physics_ticks_per_second,
		"tolerance": DuelReplay.TOLERANCE,
		"basis": DuelReplay.BASIS,
		"runs": _runs,
		"failure": failure,
		"air_contacts": _air_contacts,
		"steps": _steps,
		"seconds": seconds,
		"steps_per_second": _steps / seconds,
		"rounds_per_second": _runs.size() / seconds,
	}
	var file := FileAccess.open(_out.path_join("report.json"), FileAccess.WRITE)
	if not file or not file.store_string(JSON.stringify(report, "\t")):
		push_error("无法保存报告 " + _out)
		return 1
	print(
		"%s %d/%d，空气墙接触 %d，%d 步，%.2f 步/秒，%.3f 局/秒"
		% [
			entry,
			_runs.size(),
			_files.size(),
			_air_contacts,
			_steps,
			report.steps_per_second,
			report.rounds_per_second,
		]
	)
	return 0 if failure.is_empty() else 1


func _parse(args: PackedStringArray, entry: String) -> bool:
	var options := DuelToolSupport.parse_replay_args(args, entry)
	if options.is_empty():
		return false
	_input = options.input
	_compare = options.compare
	_out = options.out
	return true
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
				return false
			if arg == "--out":
				_out = _path(args[index])
			else:
				_compare = _path(args[index])
			index += 1
		elif _input.is_empty() and not arg.begins_with("--"):
			_input = _path(arg)
		else:
			return false
	if _out.is_empty():
		_out = "res://reports/physics_replay/%s-%d-%d" % [
			entry,
			Time.get_unix_time_from_system(),
			OS.get_process_id(),
		]
	return not _input.is_empty()


func _path(path: String) -> String:
	return "res://" + path.trim_prefix("game/") if path.begins_with("game/") else path


func _collect() -> bool:
	_files = DuelToolSupport.collect_replay_files(_input)
	if _files.is_empty():
		return false
	return true
	if not FileAccess.file_exists(_input):
		return false
	if _input.get_extension() == "bin":
		_files.append(_input)
		return true
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(_input))
	if not data is Dictionary or not data.get("attempts") is Array or data.attempts.is_empty():
		return false
	var total := 0
	for summary: Dictionary in data.get("matches", []):
		total += int(summary.get("attempts", 0))
	if data.has("matches") and total != data.attempts.size():
		return false
	for row: Variant in data.attempts:
		if not row is Dictionary or not row.get("file") is String:
			return false
		var name: String = row.file
		if name != name.get_file() or name.get_extension() != "bin":
			return false
		var path := _input.get_base_dir().path_join(name)
		if path in _files or not FileAccess.file_exists(path):
			push_error("记录缺失或重复 " + path)
			return false
		_files.append(path)
	return true


func _replay(race: DuelRace, arena: DuelArena, path: String) -> Dictionary:
	var original := DuelReplay.load_binary(path)
	var name := path.get_file().get_basename() + ".trace.bin"
	if original.has("fingerprint") and original.fingerprint != DuelRace.fingerprint():
		return {
			"step": 0,
			"lane": -1,
			"field": "fingerprint",
			"expected": original.fingerprint,
			"actual": DuelRace.fingerprint(),
		}
	_samples = []
	_result = { }
	# 计时涵盖装配、释放、逐步采样和判停。剔除读写文件、对比与进程启动。
	var start := Time.get_ticks_usec()
	var launched := race.replay(original) if arena == null else arena.replay(original)
	if not launched:
		return { "error": "初态或物理配置无效" }
	for tick: int in 1202:
		await race.get_tree().physics_frame
		if not _result.is_empty():
			break
	_usec += Time.get_ticks_usec() - start
	if _result.is_empty() or _samples.size() != race.steps + 1:
		return { "error": "20 秒未判停或步采样缺失", "step": race.steps }
	var trace := DuelReplay.trace_for(_result, _samples)
	var output := FileAccess.open(_out.path_join(name), FileAccess.WRITE)
	if output == null or not output.store_var(trace):
		return { "error": "无法写入轨迹" }
	output.close()
	if not _compare.is_empty():
		var other := DuelReplay.load_binary(_compare.path_join(name))
		if other.is_empty():
			return { "error": "缺少对照轨迹 " + name }
		var diff := DuelReplay.compare(other, trace)
		if not diff.is_empty():
			return diff
	var mismatch := DuelReplay.record_difference(original, _result)
	if not mismatch.is_empty():
		return mismatch
	_steps += race.steps
	_runs.append(
		{
			"file": name,
			"steps": race.steps,
			"stop_steps": _result.stop_steps,
			"wall_hit_steps": _result.wall_hit_steps,
			"result": trace.result,
		}
	)
	print(path.get_file(), " 停稳 ", _result.stop_steps, " 碰板 ", _result.wall_hit_steps)
	return { }


func _sample(step: int, lanes: Array[Dictionary]) -> void:
	_samples.append({ "step": step, "lanes": lanes })
	for lane: Dictionary in lanes:
		_air_contacts += lane.air_contacts


func _finish(record: Dictionary) -> void:
	_result = record
