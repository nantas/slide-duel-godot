extends Node3D

var _arena := DuelArena.new()
var _items: Array[OptionButton] = []
var _pose: OptionButton
var _status: Label
var _readouts: Array[Label] = []
var _dialog: FileDialog
var _record := { }


func _ready() -> void:
	add_child(_arena)
	if "--replay" in OS.get_cmdline_user_args():
		_batch.call_deferred()
		return
	get_window().title = "双轨物理实验室"
	_build_view()
	_arena.race.sampled.connect(_sample)
	_arena.race.finished.connect(_finished)
	_start()


func _batch() -> void:
	var batch := PhysicsReplayBatch.new()
	get_tree().quit(await batch.run(_arena.race, _arena, "physics_lab"))


func _build_view() -> void:
	_pose = OptionButton.new()
	_status = Label.new()
	_dialog = FileDialog.new()
	var camera := Camera3D.new()
	camera.environment = _arena.environment
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 6.8
	add_child(camera)
	camera.look_at_from_position(Vector3(-7, 7, 4.5), Vector3(0, -1.2, 4.5), Vector3.UP)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -20, 0)
	add_child(light)
	var overlay := MarginContainer.new()
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["top", "bottom", "left", "right"]:
		overlay.add_theme_constant_override("margin_" + side, 18)
	var column := VBoxContainer.new()
	overlay.add_child(column)
	var row := HBoxContainer.new()
	column.add_child(row)
	for lane: int in 2:
		var picker := OptionButton.new()
		for id: String in DuelItems.IDS:
			picker.add_item(
				"%s · %s" % ["蓝轨" if lane == 0 else "橙轨", DuelItems.get_item(id).display_name]
			)
		picker.select(DuelItems.IDS.find("mug" if lane == 0 else "penguin_tumbler"))
		row.add_child(picker)
		_items.append(picker)
	_pose.add_item("baseline · 裸放")
	for index: int in DuelItems.GAMEPLAY_COUNT:
		_pose.add_item("gameplay · %02d" % (index + 1))
	row.add_child(_pose)
	_button(row, "按选择投放", _start)
	_button(row, "同初态复跑", _reset)
	_button(row, "加载投放记录", _dialog.popup_centered_ratio.bind(0.75))
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.filters = PackedStringArray(["*.bin ; 投放记录"])
	_dialog.current_dir = ProjectSettings.globalize_path("res://reports/")
	_dialog.file_selected.connect(_load_file)
	add_child(_dialog)
	column.add_child(_status)
	var fingerprint := Label.new()
	fingerprint.text = "60 Hz    SHA-256    " + DuelRace.fingerprint()
	fingerprint.modulate = Color("acc4e4")
	column.add_child(fingerprint)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	var meters := HBoxContainer.new()
	column.add_child(meters)
	for lane: int in 2:
		var label := Label.new()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.modulate = DuelVisuals.SKY if lane == 0 else DuelVisuals.ORANGE
		meters.add_child(label)
		_readouts.append(label)


func _button(row: HBoxContainer, title: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.pressed.connect(action)
	row.add_child(button)


func _start() -> void:
	var race := _arena.race
	race.clear()
	var a := DuelItems.IDS[_items[0].selected]
	var b := DuelItems.IDS[_items[1].selected]
	var prepared := false
	if _pose.selected == 0:
		prepared = race.prepare_baseline(a, b)
	else:
		var suffix := "_gp_%d" % _pose.selected
		var pose := DuelItems.gameplay_fixture(a, a + suffix)
		prepared = race.prepare_pair(0, 1, a, pose, b, b + suffix)
	if not prepared:
		_status.text = "姿态无效"
		return
	_record = race.launch_record()
	_arena.show_launch({ "player_item": a, "ai_item": b })
	_arena.start_race()
	if not race.release():
		_status.text = "需要 60 Hz 物理步"


func _load_file(path: String) -> void:
	var record := DuelReplay.load_binary(path)
	if record.get("record") is Dictionary:
		record = record.record
	if record.is_empty():
		_status.text = "无法读取 " + path
		return
	_replay(record)


func _reset() -> void:
	_replay(_record)


func _replay(record: Dictionary) -> void:
	_arena.race.clear()
	if not _arena.replay(record):
		_status.text = "投放初态或配置指纹无效"
		return
	_record = record


func _sample(step: int, lanes: Array[Dictionary]) -> void:
	_status.text = "第 %d 步  ·  %.3f s" % [step, step * DuelRace.STEP]
	for lane: int in _readouts.size():
		var label := _readouts[lane]
		label.visible = lane < lanes.size()
		if not label.visible:
			continue
		var data := lanes[lane]
		var launch: Dictionary = _record.initial[lane]
		label.text = "%s    %s    s = %.5f u\n" % [launch.item, launch.fixture, data.s]
		label.text += "世界质心 %s m\n" % data.center_world
		label.text += "线速 %s m/s    角速 %s rad/s\n" % [_vector(data.velocity), _vector(data.spin)]
		label.text += "接触 %d    空气墙 %d    碰板 %s    停稳 %d / %d" % [
			data.contacts,
			data.air_contacts,
			"是" if data.hit_wall else "否",
			data.quiet,
			DuelRace.QUIET_STEPS,
		]


func _vector(value: Vector3) -> String:
	return "(%.2f, %.2f, %.2f)" % [value.x, value.y, value.z]


func _finished(record: Dictionary) -> void:
	_status.text += "    已停稳  %s" % [record.stop_steps]
	var result := DuelReplay.result(record)
	if not result.is_empty():
		var titles := ["同距重投", "蓝轨胜", "橙轨胜"]
		_status.text += "    %s" % titles[result.winner]
	if _record.has("final"):
		var diff := DuelReplay.record_difference(_record, record)
		_status.text += "    原记录一致" if diff.is_empty() else "    偏离 %s" % diff
