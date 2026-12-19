extends Node3D

const PRESET_CATALOG := 0
const PRESET_OVERTAKE := 1
const PRESET_WALL_REBOUND := 2
const PRESET_JOINTED := 3
const PRESET_SAME_CELL := 4
const PRESET_HOTDOG := 5
const PRESET_JOINT_DOF := 6
const PRESET_ROPE_LIMIT := 7
const PRESET_NUNCHAKU := 8

const CAMERA_OVERVIEW := 0
const CAMERA_RIG := 1

const PHASE := DuelMatch.Phase

var _managed := false
var _launch_args := PackedStringArray()
var _arena := DuelArena.new()
var _overview_camera: Camera3D
var _pixels: DuelPixelViewport
var _rig: DuelCameraRig
var _preset: OptionButton
var _camera_mode: OptionButton
var _items: Array[OptionButton] = []
var _pose: OptionButton
var _status: Label
var _readouts: Array[Label] = []
var _dialog: FileDialog
var _controls: Array[Control] = []
var _record := { }
var _synthetic_specs: Array[DuelAssembly.AssemblySpec] = []
var _synthetic_launches: Array[Dictionary] = []
var _remounting := false
var _rig_view := { "phase": PHASE.RACING, "round_number": 1, "round_result": { } }
var _quit_on_settle := false
var _settle_hold := 0.0
var _settle_hold_limit := 1.5
var _settle_reached := false


static func hotdog_launches() -> Array[Dictionary]:
	var item := DuelItems.get_item("hotdog")
	var spec := DuelAssembly.spec_for(item)
	# 蓝轨沿平直段切向滑出，橙轨从常规投放区反扣自由落下。两件共享初速。
	var slide := DuelAssembly.synthetic_launch(
		spec,
		0,
		Vector3(0, -DuelTrack.DROP + item.dimensions.y * 0.5 + 0.025, DuelTrack.FLAT_Z + 0.2),
		Vector3.BACK * 2.0,
	)
	slide.fixture = "hotdog_slide"
	var pose := DuelItems.sample_fixture(item.id, "hotdog_inverted")
	var inverted := DuelAssembly.synthetic_launch(spec, 1)
	inverted.fixture = pose.id
	inverted.transform = DuelTrack.placement(item, 1, pose)
	inverted.ratios = Vector3(pose.lateral_ratio, pose.lift_ratio, pose.s_ratio)
	return [slide, inverted]


func _ready() -> void:
	add_child(_arena)
	var args := _launch_args if _managed else OS.get_cmdline_user_args()
	if "--replay" in args:
		_batch.call_deferred()
		return
	if "--probe" in args:
		get_window().title = "双轨物理实验室 · 探针采集"
		_build_view()
		_connect_race()
		_probe.call_deferred(args)
		return
	if not _managed:
		get_window().title = "双轨物理实验室"
	_build_view()
	_connect_race()
	_apply_launch_args(args)
	_start()


func _process(delta: float) -> void:
	if _pixels != null and _pixels.visible:
		var lanes := _current_rig_lanes()
		_rig.update(_pixels, _rig_view, delta, lanes, null, 1.0)
	if _quit_on_settle and _settle_reached:
		_settle_hold += delta
		if _settle_hold >= _settle_hold_limit:
			get_tree().quit(0)


func configure(params: Dictionary) -> void:
	_managed = true
	_launch_args = PackedStringArray(["--preset", str(params.get("preset", "catalog"))])
	if str(params.get("rig", false)) in ["1", "true"]:
		_launch_args.append("--rig")


func _connect_race() -> void:
	_arena.race.sampled.connect(_sample)
	_arena.race.anomaly_detected.connect(_on_anomaly)
	_arena.race.finished.connect(_finished)


func _apply_launch_args(args: PackedStringArray) -> void:
	if "--rig" in args:
		_camera_mode.select(CAMERA_RIG)
		_on_camera_mode_selected(CAMERA_RIG)
	var preset_idx := args.find("--preset")
	if preset_idx >= 0 and preset_idx + 1 < args.size():
		match args[preset_idx + 1]:
			"catalog":
				_preset.select(PRESET_CATALOG)
			"overtake":
				_preset.select(PRESET_OVERTAKE)
			"wall_rebound":
				_preset.select(PRESET_WALL_REBOUND)
			"jointed":
				_preset.select(PRESET_JOINTED)
			"same_cell":
				_preset.select(PRESET_SAME_CELL)
			"hotdog":
				_preset.select(PRESET_HOTDOG)
			"joint_dof":
				_preset.select(PRESET_JOINT_DOF)
			"rope_limit":
				_preset.select(PRESET_ROPE_LIMIT)
			"nunchaku":
				_preset.select(PRESET_NUNCHAKU)
	if "--quit-on-settle" in args:
		_quit_on_settle = true
	var hold_idx := args.find("--settle-hold")
	if hold_idx >= 0 and hold_idx + 1 < args.size():
		_settle_hold_limit = maxf(0.1, float(args[hold_idx + 1]))


func _batch() -> void:
	var script := load("res://tools/physics_replay_batch.gd") as Script
	if script == null:
		push_error("缺少回放工具脚本：res://tools/physics_replay_batch.gd")
		get_tree().quit(1)
		return
	var batch: Variant = script.new()
	get_tree().quit(await batch.run(_arena.race, _arena, "physics_lab"))


func _build_view() -> void:
	_preset = OptionButton.new()
	_camera_mode = OptionButton.new()
	_pose = OptionButton.new()
	_status = Label.new()
	_overview_camera = Camera3D.new()
	_overview_camera.environment = _arena.environment
	_overview_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_overview_camera.size = 6.8
	add_child(_overview_camera)
	_overview_camera.look_at_from_position(Vector3(-7, 7, 4.5), Vector3(0, -1.2, 4.5), Vector3.UP)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -20, 0)
	add_child(light)
	_pixels = DuelPixelViewport.new()
	_pixels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pixels.visible = false
	add_child(_pixels)
	for cam: Camera3D in _pixels.cameras:
		cam.environment = _arena.environment
	_rig = DuelCameraRig.new()
	add_child(_rig)
	var overlay := MarginContainer.new()
	overlay.theme = Theme.new()
	overlay.theme.default_font = DuelVisuals.ui_font()
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["top", "bottom", "left", "right"]:
		overlay.add_theme_constant_override("margin_" + side, 18)
	var column := VBoxContainer.new()
	overlay.add_child(column)
	var preset_row := HBoxContainer.new()
	column.add_child(preset_row)
	_preset.add_item("目录单体 · 自由选物")
	_preset.add_item("合成双体 · 近件先停与后件反超")
	_preset.add_item("合成双体 · 双体碰板回弹")
	_preset.add_item("合成双体 · 带关节双体连续重挂")
	_preset.add_item("合成双体 · 同格双机位与标尺")
	_preset.add_item("热狗 · 蓝轨合滑与橙轨分离")
	_preset.add_item("关节自由度 · 蓝轨球铰与橙轨铰链")
	_preset.add_item("绳长上限 · 蓝轨纵向与橙轨斜向拉紧")
	_preset.add_item("双截棍 · 平放与斜放")
	_preset.item_selected.connect(_on_preset_selected)
	preset_row.add_child(_preset)
	_controls.append(_preset)
	_camera_mode.add_item("镜头 · 全局正交")
	_camera_mode.add_item("镜头 · 正式跟拍 (DuelCameraRig)")
	_camera_mode.item_selected.connect(_on_camera_mode_selected)
	preset_row.add_child(_camera_mode)
	_controls.append(_camera_mode)
	_controls.append(_button(preset_row, "连续重挂 5 轮", _run_five_round_remount))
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
		_controls.append(picker)
	_pose.add_item("baseline · 裸放")
	for index: int in DuelItems.GAMEPLAY_COUNT:
		_pose.add_item("gameplay · %02d" % (index + 1))
	row.add_child(_pose)
	_controls.append(_pose)
	_controls.append(_button(row, "按选择投放", _start))
	_controls.append(_button(row, "同初态复跑", _reset))
	if not OS.has_feature("web"):
		_dialog = FileDialog.new()
		_controls.append(_button(row, "加载投放记录", _open_load_dialog))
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


func _on_preset_selected(_index: int) -> void:
	if _remounting:
		return
	_start()


func _on_camera_mode_selected(index: int) -> void:
	var use_rig := index == CAMERA_RIG
	_pixels.visible = use_rig
	_overview_camera.current = not use_rig
	if use_rig:
		_rig.update(_pixels, _rig_view, 0.0, _current_rig_lanes(), null, 1.0)


func _open_load_dialog() -> void:
	if _remounting:
		return
	_dialog.popup_centered_ratio(0.75)


func _button(row: HBoxContainer, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(action)
	row.add_child(button)
	return button


func _set_controls_disabled(disabled: bool) -> void:
	for control: Control in _controls:
		if control is BaseButton:
			(control as BaseButton).disabled = disabled


func _current_rig_lanes() -> Array:
	var race := _arena.race
	if race.state in [DuelRace.State.EMPTY, DuelRace.State.ABORTED]:
		return []
	if not _record.has("initial") or _record.initial.size() != 2:
		return []
	var player := race.telemetry(0)
	var ai := race.telemetry(1)
	if (
		player.get("anomaly", false) or ai.get("anomaly", false)
		or not is_finite(player.get("s", NAN)) or not is_finite(ai.get("s", NAN))
	):
		return []
	return [player, ai]


func _preset_setup(preset_id: int) -> Dictionary:
	match preset_id:
		PRESET_OVERTAKE:
			var blue := DuelAssembly.synthetic_overtake()
			var orange := DuelAssembly.spec_for(DuelItems.get_item("sponge"))
			return {
				"specs": [blue, orange] as Array[DuelAssembly.AssemblySpec],
				"launches": [
					DuelAssembly.synthetic_launch(blue, 0, Vector3(0.0, 0.16, 0.34)),
					DuelAssembly.synthetic_launch(orange, 1, Vector3(0.0, 0.16, 0.34)),
				]
				as Array[Dictionary],
				"source": "synthetic_overtake",
			}
		PRESET_WALL_REBOUND:
			var blue := DuelAssembly.synthetic_wall_rebound()
			var orange := DuelAssembly.spec_for(DuelItems.get_item("book"))
			return {
				"specs": [blue, orange] as Array[DuelAssembly.AssemblySpec],
				"launches": [
					DuelAssembly.synthetic_launch(
						blue,
						0,
						Vector3(0.0, -DuelTrack.DROP + 0.08, 7.2),
						Vector3.ZERO,
						Vector3.ZERO,
						{
							"rebound_ball": Vector3(0.0, 0.0, 5.2),
							"anchor_block": Vector3(0.0, 0.0, 2.2),
						},
					),
					DuelAssembly.synthetic_launch(
						orange,
						1,
						Vector3(0.0, -DuelTrack.DROP + 0.05, 6.2),
						Vector3(0.0, 0.0, 1.5),
					),
				]
				as Array[Dictionary],
				"source": "synthetic_wall_rebound",
			}
		PRESET_JOINT_DOF:
			var blue := DuelAssembly.synthetic_jointed()
			var orange := DuelAssembly.synthetic_jointed()
			orange.joints[0].kind = "hinge"
			orange.joints[0].axis = Vector3.RIGHT
			var spins := { "link_front": Vector3(3, 6, 3), "link_rear": Vector3(-3, -6, -3) }
			var origin := Vector3(0, 0.36, 0.34)
			return {
				"specs": [blue, orange] as Array[DuelAssembly.AssemblySpec],
				"launches": [
					DuelAssembly.synthetic_launch(
						blue,
						0,
						origin,
						Vector3.ZERO,
						Vector3.ZERO,
						{ },
						spins,
					),
					DuelAssembly.synthetic_launch(
						orange,
						1,
						origin,
						Vector3.ZERO,
						Vector3.ZERO,
						{ },
						spins,
					),
				]
				as Array[Dictionary],
				"source": "synthetic_joint_dof",
			}
		PRESET_ROPE_LIMIT:
			var specs: Array[DuelAssembly.AssemblySpec] = []
			var launches: Array[Dictionary] = []
			for lane: int in 2:
				var spec := DuelAssembly.synthetic_jointed()
				var rope := spec.joints[0]
				rope.kind = "rope"
				rope.length = 0.156
				rope.anchor_a = Vector3.FORWARD * 0.08
				rope.anchor_b = Vector3.BACK * 0.08
				rope.exclude_nodes_from_collision = false
				var direction := Vector3.BACK if lane == 0 else Vector3(1, 0.5, 0.4).normalized()
				specs.append(spec)
				launches.append(
					DuelAssembly.synthetic_launch(
						spec,
						lane,
						Vector3(0, 0.36, 0.34),
						Vector3.ZERO,
						Vector3.ZERO,
						{ "link_front": direction * 0.65, "link_rear": -direction * 0.65 },
					)
				)
			return { "specs": specs, "launches": launches, "source": "synthetic_rope_limit" }
		PRESET_JOINTED:
			var blue := DuelAssembly.synthetic_jointed()
			var orange := DuelAssembly.synthetic_jointed()
			return {
				"specs": [blue, orange] as Array[DuelAssembly.AssemblySpec],
				"launches": [
					DuelAssembly.synthetic_launch(blue, 0, Vector3(0.0, 0.16, 0.34)),
					DuelAssembly.synthetic_launch(
						orange,
						1,
						Vector3(0.0, 0.16, 0.34),
						Vector3(0.0, 0.0, 0.4),
					),
				]
				as Array[Dictionary],
				"source": "synthetic_jointed",
			}
		PRESET_SAME_CELL:
			# 蓝轨双体（near_foam 先停于后方，far_ball 反超后停入同格）；
			# 橙轨单体（sponge）同停入该整格，确保真实 DuelMatch.measure() 触发 SAME_CELL。
			var blue := DuelAssembly.synthetic_overtake()
			var orange := DuelAssembly.spec_for(DuelItems.get_item("sponge"))
			var blue_launch := DuelAssembly.synthetic_launch(
				blue,
				0,
				Vector3(0.0, -DuelTrack.DROP + 0.08, 6.4),
				Vector3.ZERO,
				Vector3.ZERO,
				{ "near_foam": Vector3(0.0, 0.0, 0.0), "far_ball": Vector3(0.0, 0.0, 0.85) },
			)
			blue_launch["part_transforms"] = {
				"near_foam": Transform3D(
					Basis.IDENTITY,
					Vector3(DuelTrack.CENTERS[0] - 0.16, -DuelTrack.DROP + 0.06, 6.50),
				),
				"far_ball": Transform3D(
					Basis.IDENTITY,
					Vector3(DuelTrack.CENTERS[0] + 0.16, -DuelTrack.DROP + 0.05, 6.15),
				),
			}
			var orange_launch := DuelAssembly.synthetic_launch(
				orange,
				1,
				Vector3(0.0, -DuelTrack.DROP + 0.05, 6.47),
				Vector3(0.0, 0.0, 2.0),
			)
			return {
				"specs": [blue, orange] as Array[DuelAssembly.AssemblySpec],
				"launches": [blue_launch, orange_launch] as Array[Dictionary],
				"source": "synthetic_same_cell",
			}
	return { }


func _start() -> void:
	if _remounting:
		return
	_settle_reached = false
	_settle_hold = 0.0
	_rig_view = { "phase": PHASE.RACING, "round_number": 1, "round_result": { } }
	var race := _arena.race
	race.clear()
	_synthetic_specs.clear()
	_synthetic_launches.clear()
	if _preset.selected == PRESET_HOTDOG:
		var spec := DuelAssembly.spec_for(DuelItems.get_item("hotdog"))
		if not race.prepare_assemblies([spec, spec], hotdog_launches(), "lab"):
			_status.text = "hotdog 投放姿态无效"
			return
	elif _preset.selected == PRESET_NUNCHAKU:
		var flat := DuelItems.sample_fixture("nunchaku", "nunchaku_flat")
		if not race.prepare_pair(0, 1, "nunchaku", flat, "nunchaku", "nunchaku_tilted"):
			_status.text = "双截棍投放姿态无效"
			return
	elif _preset.selected != PRESET_CATALOG:
		var setup := _preset_setup(_preset.selected)
		_synthetic_specs = setup.specs
		_synthetic_launches = setup.launches
		if not race.prepare_assemblies(_synthetic_specs, _synthetic_launches, setup.source):
			_status.text = "合成组合体姿态无效"
			return
		_record = race.launch_record()
		_arena.show_assemblies(_synthetic_specs)
		_arena.start_race()
		if not race.release():
			_status.text = "需要 60 Hz 物理步"
		return
	else:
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
	_arena.show_launch(
		{ "player_item": _record.initial[0].item, "ai_item": _record.initial[1].item }
	)
	_arena.start_race()
	if not race.release():
		_status.text = "需要 60 Hz 物理步"


func _run_five_round_remount() -> void:
	if _remounting:
		return
	_remounting = true
	_set_controls_disabled(true)
	var summary := await _verify_five_rounds()
	_remounting = false
	_set_controls_disabled(false)
	_status.text = (
		"连续 5 轮带关节重挂：%s  ·  回基线子体=%d  关节=%d  刚体=%d"
		% [
			"通过" if summary.ok else "失败",
			summary.final_child_count,
			summary.final_joint_count,
			summary.final_body_count,
		]
	)


func _verify_five_rounds() -> Dictionary:
	var race := _arena.race
	race.clear()
	_synthetic_specs.clear()
	_synthetic_launches.clear()
	_record = { }
	await get_tree().process_frame
	var base_children := race.get_child_count()
	var base_bodies := race.find_children("*", "DuelBody", false, false).size()
	var base_joints := race.find_children("*", "Joint3D", false, false).size()
	var all_ordered := true
	var round_logs: Array[Dictionary] = []
	for round_idx: int in 5:
		var setup := _preset_setup(PRESET_JOINTED)
		var prepared := race.prepare_assemblies(setup.specs, setup.launches, setup.source)
		var exit_order: Array[String] = []
		var launched := false
		var readout_ok := false
		if prepared:
			_synthetic_specs = setup.specs
			_synthetic_launches = setup.launches
			_record = race.launch_record()
			_rig_view = { "phase": PHASE.RACING, "round_number": 1, "round_result": { } }
			_arena.show_assemblies(setup.specs)
			_arena.start_race()
			for lane: int in 2:
				for joint: Joint3D in race.lane_joints(lane):
					joint.tree_exiting.connect(
						func() -> void:
							exit_order.append("joint"),
					)
				var bodies := race.lane_bodies(lane)
				for i: int in range(1, bodies.size()):
					bodies[i].tree_exiting.connect(
						func() -> void:
							exit_order.append("body"),
					)
			launched = race.release()
			for tick: int in 10:
				await get_tree().physics_frame
			readout_ok = (
				_readouts.size() == 2 and _readouts[0].visible and _readouts[1].visible
				and _readouts[0].text.begins_with("synthetic_jointed ")
				and _readouts[1].text.begins_with("synthetic_jointed ")
			)
		race.clear()
		_synthetic_specs.clear()
		_synthetic_launches.clear()
		_record = { }
		await get_tree().process_frame
		var seen_body := false
		var ordered := not exit_order.is_empty()
		for kind: String in exit_order:
			if kind == "body":
				seen_body = true
			elif kind == "joint" and seen_body:
				ordered = false
		var residual_children := 0
		for body: DuelBody in race.find_children("*", "DuelBody", false, false):
			residual_children += body.get_child_count()
		var clean := (
			prepared and launched and readout_ok and ordered
			and race.get_child_count() == base_children
			and race.find_children("*", "DuelBody", false, false).size() == base_bodies
			and race.find_children("*", "Joint3D", false, false).size() == base_joints
			and residual_children == 0
		)
		if not clean:
			all_ordered = false
		round_logs.append(
			{
				"round": round_idx + 1,
				"prepared": prepared,
				"readout_ok": readout_ok,
				"ordered": ordered,
				"exit_order": exit_order,
				"clean": clean,
			}
		)
	return {
		"ok": all_ordered,
		"baseline_child_count": base_children,
		"final_child_count": race.get_child_count(),
		"final_body_count": race.find_children("*", "DuelBody", false, false).size(),
		"final_joint_count": race.find_children("*", "Joint3D", false, false).size(),
		"rounds": round_logs,
	}


func _load_file(path: String) -> void:
	if _remounting:
		return
	var record := DuelReplay.load_binary(path)
	if record.get("record") is Dictionary:
		record = record.record
	if record.is_empty():
		_status.text = "无法读取 " + path
		return
	_replay(record)


func _reset() -> void:
	if _remounting:
		return
	if not _synthetic_specs.is_empty():
		_settle_reached = false
		_settle_hold = 0.0
		_rig_view = { "phase": PHASE.RACING, "round_number": 1, "round_result": { } }
		_arena.race.clear()
		if _arena.race.prepare_assemblies(
			_synthetic_specs,
			_synthetic_launches,
			_record.get("pose_source", "synthetic"),
		):
			_record = _arena.race.launch_record()
			_arena.show_assemblies(_synthetic_specs)
			_arena.start_race()
			_arena.race.release()
		return
	if _record.is_empty():
		_start()
		return
	_replay(_record)


func _replay(record: Dictionary) -> void:
	if _remounting:
		return
	_settle_reached = false
	_settle_hold = 0.0
	_rig_view = { "phase": PHASE.RACING, "round_number": 1, "round_result": { } }
	_synthetic_specs.clear()
	_synthetic_launches.clear()
	_arena.race.clear()
	if not _arena.replay(record):
		_status.text = "投放初态或配置指纹无效"
		return
	_record = record


func _sample(step: int, lanes: Array[Dictionary]) -> void:
	_status.text = "第 %d 步  ·  %.3f s" % [step, step * DuelRace.STEP]
	_update_readouts(lanes, false)


func _on_anomaly(diagnostic: Dictionary) -> void:
	var lanes: Array = diagnostic.get("lanes", [])
	if not lanes.is_empty():
		_update_readouts(lanes, true)
	_status.text = (
		"异常中止  步 %d  轨 %d  部件 %s  原因 %s（拒绝计分）"
		% [
			diagnostic.get("step", -1),
			diagnostic.get("lane", -1),
			diagnostic.get("part_id", ""),
			diagnostic.get("reason", ""),
		]
	)


func _update_readouts(lanes: Array, latched: bool) -> void:
	var initial: Array = _record.get("initial", [])
	for lane: int in _readouts.size():
		var label := _readouts[lane]
		label.visible = lane < lanes.size()
		if not label.visible:
			continue
		var data: Dictionary = lanes[lane]
		var launch: Dictionary = (
			initial[lane]
			if lane < initial.size() and initial[lane] is Dictionary
			else { "item": data.get("leading_part_id", ""), "fixture": "unknown" }
		)
		var bounds: AABB = data.get("bounds_world", AABB())
		var anomaly_list: Array = data.get("anomaly_parts", [])
		var tag := "锁存" if latched else "实时"
		label.text = "%s [%s]  %s  s = %.5f u  领先部件 %s (%d 有效)\n" % [
			launch.get("item", ""),
			tag,
			launch.get("fixture", ""),
			data.s,
			data.get("leading_part_id", ""),
			data.get("valid_part_count", 0),
		]
		label.text += "锚点 %s  包围盒 %s + %s\n" % [
			_vector(data.anchor_world),
			_vector(bounds.position),
			_vector(bounds.size),
		]
		label.text += "线速 %s m/s  角速 %s rad/s  接触 %d  空气墙 %d\n" % [
			_vector(data.velocity),
			_vector(data.spin),
			data.contacts,
			data.air_contacts,
		]
		label.text += "碰板 %s  停稳 %d / %d  收尾 %s  异常 %s (%d)" % [
			"是" if data.hit_wall else "否",
			data.quiet,
			DuelRace.QUIET_STEPS,
			"是" if data.wrapping_up else "否",
			"是" if data.get("anomaly", false) else "否",
			anomaly_list.size(),
		]
		var joints := _arena.race.lane_joint_states(lane)
		if not joints.is_empty():
			var joint := joints[0]
			label.text += "\n%s  锚点间距 %.1f mm  峰值超长 %.2f mm" % [
				joint.kind,
				joint.distance * 1000,
				_arena.race.max_joint_stretch(lane) * 1000,
			]


func _vector(value: Vector3) -> String:
	return "(%.2f, %.2f, %.2f)" % [value.x, value.y, value.z]


func _finished(record: Dictionary) -> void:
	_update_readouts(record.final, true)
	_status.text += "    已停稳  %s" % [record.stop_steps]
	var result := DuelReplay.result(record)
	if result.get("anomaly", false):
		_status.text += "    异常拦截（不结算）"
	elif not result.is_empty():
		var titles := ["同距重投", "蓝轨胜", "橙轨胜"]
		_status.text += "    %s" % titles[result.winner]
		if result.get("same_cell", false):
			_status.text += "    同格双机位"
			_rig_view = { "phase": PHASE.SAME_CELL, "round_number": 1, "round_result": result }
		else:
			_rig_view = { "phase": PHASE.ROUND_RESULT, "round_number": 1, "round_result": result }
	if _record.has("final"):
		var diff := DuelReplay.record_difference(_record, record)
		_status.text += "    原记录一致" if diff.is_empty() else "    偏离 %s" % diff
	if _quit_on_settle:
		for lane: int in record.final.size():
			print(
				record.initial[lane].fixture,
				" ",
				record.final[lane],
				" steps=",
				record.stop_steps[lane],
				" max_joint_stretch=",
				_arena.race.max_joint_stretch(lane),
			)
	_settle_reached = true


func _probe(args: PackedStringArray) -> void:
	var out_dir := ""
	var index := args.find("--probe")
	if index >= 0 and index + 1 < args.size():
		out_dir = args[index + 1]
	if out_dir.is_empty():
		push_error("需要 --probe <输出目录>")
		get_tree().quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(out_dir) != OK:
		push_error("无法创建探针目录 " + out_dir)
		get_tree().quit(1)
		return
	var summary := { "fingerprint": DuelRace.fingerprint(), "presets": { }, "remount_modes": { } }
	var headless := DisplayServer.get_name() == "headless"
	var io_ok := true
	for entry: Array in [
		["overtake", PRESET_OVERTAKE, CAMERA_OVERVIEW],
		["wall_rebound", PRESET_WALL_REBOUND, CAMERA_OVERVIEW],
		["jointed", PRESET_JOINTED, CAMERA_OVERVIEW],
		["same_cell", PRESET_SAME_CELL, CAMERA_RIG],
		["hotdog", PRESET_HOTDOG, CAMERA_RIG],
		["joint_dof", PRESET_JOINT_DOF, CAMERA_RIG],
		["rope_limit", PRESET_ROPE_LIMIT, CAMERA_RIG],
		["nunchaku", PRESET_NUNCHAKU, CAMERA_RIG],
	]:
		var key: String = entry[0]
		var preset_id: int = entry[1]
		var cam_mode: int = entry[2]
		_camera_mode.select(cam_mode)
		_on_camera_mode_selected(cam_mode)
		_preset.select(preset_id)
		_start()
		var history_leaders: Array[String] = []
		var on_step := func(_step: int, lanes: Array[Dictionary]) -> void:
			var pid: String = lanes[0].get("leading_part_id", "")
			if history_leaders.is_empty() or history_leaders.back() != pid:
				history_leaders.append(pid)
		var finished_record: Array[Dictionary] = []
		var on_done := func(rec: Dictionary) -> void:
			finished_record.append(rec)
		_arena.race.sampled.connect(on_step)
		_arena.race.finished.connect(on_done)
		for tick: int in 1200:
			await get_tree().physics_frame
			if not finished_record.is_empty():
				break
		_arena.race.sampled.disconnect(on_step)
		_arena.race.finished.disconnect(on_done)
		if cam_mode == CAMERA_RIG:
			_rig.update(_pixels, _rig_view, 0.0, _current_rig_lanes(), null, 1.0)
		if not headless:
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			if img == null or img.save_png(out_dir.path_join(key + ".png")) != OK:
				push_error("探针写入截图失败：" + key)
				io_ok = false
		var rec: Dictionary = finished_record[0] if not finished_record.is_empty() else { }
		var final0: Dictionary = rec.final[0] if rec.has("final") else { }
		var final1: Dictionary = rec.final[1] if rec.has("final") and rec.final.size() > 1 else { }
		var res := DuelReplay.result(rec) if not rec.is_empty() else { }
		summary.presets[key] = {
			"settled": not rec.is_empty(),
			"stop_steps": rec.get("stop_steps", []),
			"wall_hit_steps": rec.get("wall_hit_steps", []),
			"leader_transitions": history_leaders,
			"max_joint_stretch": [
				_arena.race.max_joint_stretch(0),
				_arena.race.max_joint_stretch(1),
			],
			"lane0_s": final0.get("s", NAN),
			"lane1_s": final1.get("s", NAN),
			"same_cell": res.get("same_cell", false),
			"split_active": _pixels.split,
			"ruler0_points": _pixels.ruler_points(0).size(),
			"ruler1_points": _pixels.ruler_points(1).size(),
			"lane0_leading_part_id": final0.get("leading_part_id", ""),
			"lane0_anchor_world": str(final0.get("anchor_world", Vector3.ZERO)),
			"lane0_bounds_size": str(final0.get("bounds_world", AABB()).size),
			"lane0_hit_wall": final0.get("hit_wall", false),
			"lane0_anomaly": final0.get("anomaly", true),
			"lane0_valid_part_count": final0.get("valid_part_count", 0),
		}
	_camera_mode.select(CAMERA_OVERVIEW)
	_on_camera_mode_selected(CAMERA_OVERVIEW)
	# 验证 3 种前序操作之后切入 5 轮带关节重挂均无越界且读数一致：
	# 1) 目录单体 2) 单轨记录 3) 双轨合成预设
	_preset.select(PRESET_CATALOG)
	_start()
	await get_tree().physics_frame
	summary.remount_modes["after_catalog"] = await _verify_five_rounds()
	_arena.race.clear()
	var single_ok := _arena.race.prepare_single("mug", DuelItems.baseline_fixture("mug"))
	_record = _arena.race.launch_record()
	if single_ok:
		_arena.race.release()
		await get_tree().physics_frame
	summary.remount_modes["after_single_lane"] = await _verify_five_rounds()
	_preset.select(PRESET_OVERTAKE)
	_start()
	await get_tree().physics_frame
	summary.remount_modes["after_synthetic"] = await _verify_five_rounds()
	summary["five_round_remount"] = summary.remount_modes.after_synthetic
	var json_path := out_dir.path_join("probe.json")
	var file := FileAccess.open(json_path, FileAccess.WRITE)
	if file == null:
		push_error("探针写入 JSON 失败：" + json_path)
		io_ok = false
	else:
		file.store_string(JSON.stringify(summary, "\t"))
		if file.get_error() != OK:
			push_error("探针写盘错误：" + json_path)
			io_ok = false
		file.close()
	print("physics_lab probe 完成：", out_dir)
	var ok: bool = (
		io_ok and summary.presets.overtake.settled
		and summary.presets.overtake.leader_transitions.size() >= 2
		and summary.presets.overtake.lane0_leading_part_id == "far_ball"
		and not summary.presets.overtake.lane0_anomaly and summary.presets.wall_rebound.settled
		and summary.presets.wall_rebound.lane0_hit_wall
		and not summary.presets.wall_rebound.lane0_anomaly and summary.presets.jointed.settled
		and not summary.presets.jointed.lane0_anomaly and summary.presets.same_cell.settled
		and summary.presets.same_cell.same_cell and summary.presets.same_cell.split_active
		and summary.presets.same_cell.ruler0_points == 4
		and summary.presets.same_cell.ruler1_points == 4
		and summary.presets.same_cell.lane0_leading_part_id == "far_ball"
		and not summary.presets.same_cell.lane0_anomaly and summary.remount_modes.after_catalog.ok
		and summary.remount_modes.after_single_lane.ok and summary.remount_modes.after_synthetic.ok
	)
	get_tree().quit(0 if ok else 1)
