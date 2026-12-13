extends SceneTree

var _race := DuelRace.new()
var _results: Array[Dictionary] = []
var _peaks := Vector2.ZERO
var _contacts := [false, false]
var _failed := false
var _spec: DuelItems.Item
var _deepest := 0.0
var _buried := 0
var _longest := 0
var _settled_depth := 0.0
var _depth := 0.0
var _max_contacts := 0


func _initialize() -> void:
	root.add_child(_race)
	_race.finished.connect(
		func(record: Dictionary) -> void:
			_results.append(record),
	)
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--replay":
		_replay_file.call_deferred(args[1])
	else:
		_run.call_deferred()


func _replay_file(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("无法读取 " + path)
		quit(1)
		return
	var value: Variant = file.get_var()
	file.close()
	if not value is Dictionary:
		push_error("投放记录格式无效 " + path)
		quit(1)
		return
	var record: Dictionary = value
	if _race.replay(record):
		for tick: int in 1200:
			await physics_frame
			if _results.size() == 1:
				print("复跑 ", _results[0])
				if _matches_record(_results[0], record):
					print("初终态、碰板与判停步数完全一致")
					quit(0)
					return
				break
	push_error("与记录不一致 " + path)
	quit(1)


func _matches_record(actual: Dictionary, expected: Dictionary) -> bool:
	if expected.has("engine_version"):
		return actual == expected
	# 旧投放只缺以下观测字段，初态、每轨终态及停稳步数仍需逐项相同。
	var legacy := actual.duplicate(true)
	for key: String in ["engine_version", "physics_hz", "wall_hit_steps", "wrapped_up"]:
		legacy.erase(key)
	for lane: Dictionary in legacy.final:
		lane.erase("anchor_world")
	return legacy == expected


func _run() -> void:
	var folder := "res://reports/duel_trials/%d-%d" % [
		Time.get_unix_time_from_system(),
		OS.get_process_id(),
	]
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		push_error("无法创建记录目录 " + folder)
		quit(1)
		return
	print("投放记录目录 ", folder)
	var catalog := DuelItems.validated_fixture_ids()
	var collisions := 0
	var count := 0
	for id: String in catalog:
		_spec = DuelItems.get_item(id)
		_deepest = 0.0
		_buried = 0
		_longest = 0
		_settled_depth = 0.0
		_max_contacts = 0
		var ids := catalog[id]
		for i: int in range(0, ids.size(), 2):
			var player := DuelItems.gameplay_fixture(id, ids[i])
			var ai_id := ids[(i + 1) % ids.size()]
			_race.clear()
			if not _race.prepare_pair(42, count + 1, id, player, id, ai_id) or not _race.release():
				push_error("无法投放 " + id)
				quit(1)
				return
			if not await _observe():
				quit(1)
				return
			var record := _results.back() as Dictionary
			var path := folder.path_join(player.id + ".bin")
			var file := FileAccess.open(path, FileAccess.WRITE)
			if not file:
				push_error("无法保存投放记录 " + path)
				quit(1)
				return
			file.store_var(record)
			file.close()
			for lane: int in 2:
				var final: Dictionary = record.final[lane]
				if final.hit_wall:
					collisions += 1
				print(
					"%s  %d 步  最远 %.4fu  停在 %.4fu  碰板 %s"
					% [
						record.initial[lane].fixture,
						record.stop_steps[lane],
						_peaks[lane],
						final.s,
						final.hit_wall,
					]
				)
			count += 1
			if i == 0:
				var copy: Dictionary = FileAccess.open(path, FileAccess.READ).get_var()
				if not _race.replay(copy) or not await _observe():
					quit(1)
					return
				if _results.back() != record:
					push_error("同初态复跑不一致 %s %s" % [record, _results.back()])
					_failed = true
		print("%s 单步最多 %d 个触点，上限 %d" % [id, _max_contacts, DuelBody.CONTACT_LIMIT])
		if _buried > 0 or _longest >= 27 or _max_contacts >= DuelBody.CONTACT_LIMIT:
			_failed = true
		var summary := "%s 支撑点最大压入 %.3f mm，连续超过 20 mm %d 步，终态最大 %.3f mm，中心入壳 %d 步"
		print(summary % [id, _deepest * 1000.0, _longest, _settled_depth * 1000.0, _buried])
	print("物品 %d，双轨 %d，复跑 %d，碰板 %d" % [catalog.size(), count, _results.size() - count, collisions])
	quit(1 if _failed else 0)


func _observe() -> bool:
	var start := _results.size()
	var buried := [0, 0]
	var consecutive := [0, 0]
	var world := _race.get_world_3d().direct_space_state
	for body: DuelBody in _race.find_children("*", "DuelBody", false, false):
		for child: CollisionShape3D in body.get_children():
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = child.shape
			query.transform = body.global_transform * child.transform
			query.exclude = [body.get_rid()]
			if not world.intersect_shape(query, 1).is_empty():
				push_error("投放前子形状重叠 " + _spec.id)
				return false
	_peaks = Vector2.ZERO
	_contacts = [false, false]
	for tick: int in 1200:
		await physics_frame
		for lane: int in 2:
			var data := _race.telemetry(lane)
			_max_contacts = maxi(_max_contacts, data.contacts)
			var p: Vector3 = data.transform.origin
			if (
				not p.is_finite() or p.y < -DuelTrack.DROP or p.z > DuelTrack.END
				or absf(p.x - DuelTrack.CENTERS[lane]) > DuelTrack.WIDTH / 2.0
			):
				push_error("越界 %s，第 %d 步，%s" % [lane, tick, p])
				return false
			var inside := _inspect_shapes(data.transform)
			consecutive[lane] = consecutive[lane] + 1 if _depth > 0.02 else 0
			_longest = maxi(_longest, consecutive[lane])
			if _race.state == DuelRace.State.FINISHED:
				_settled_depth = maxf(_settled_depth, _depth)
			buried[lane] = buried[lane] + 1 if inside else 0
			_buried = maxi(_buried, buried[lane])
			if tick < 2 and data.contacts > 0:
				push_error("首帧接触 %s" % p)
				return false
			_contacts[lane] = _contacts[lane] or data.contacts > 0
			_peaks[lane] = maxf(_peaks[lane], data.s)
		if _race.state == DuelRace.State.FINISHED:
			return (
				_results.size() == start + 1
				and _contacts.all(
					func(value: bool) -> bool:
						return value,
				)
			)
	push_error("20 秒未判停 %s %s" % [_race.telemetry(0), _race.telemetry(1)])
	return false


func _inspect_shapes(body: Transform3D) -> bool:
	var inside := false
	_depth = 0.0
	for part: DuelItems.Collider in _spec.colliders:
		var center := body * part.offset
		var frame := DuelTrack.frame(DuelTrack.distance_at(center.z))
		var basis := body.basis * Basis.from_euler(part.rotation, EULER_ORDER_XYZ)
		var normal := (basis.transposed() * frame.basis.y).abs()
		var half := part.half_extents
		var extent := normal.dot(half)
		if part.shape == "ball":
			extent = half.x
		elif part.shape == "cylinder":
			extent = normal.y * half.y + Vector2(normal.x, normal.z).length() * half.x
		var clearance := frame.basis.y.dot(center - frame.origin)
		_depth = maxf(_depth, extent - clearance)
		_deepest = maxf(_deepest, _depth)
		inside = inside or clearance <= 0.0
	return inside
