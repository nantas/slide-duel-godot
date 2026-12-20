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

const MODE_AB := 0
const MODE_DUAL := 1
const MODE_PRESET := 2
const MODE_SINGLE := 3
const ITEM_IDS := DuelItems.IDS + DuelItems.SAMPLE_IDS + DuelItems.PROTOTYPE_IDS
const PANEL_RIGHT := -12.0
const PANEL_TOP := 12.0
const PRESET_IDS := [
	"catalog",
	"overtake",
	"wall_rebound",
	"jointed",
	"same_cell",
	"hotdog",
	"joint_dof",
	"rope_limit",
	"nunchaku",
]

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
var _pose_controls: Array[Control] = []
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
var _mode: OptionButton
var _pose_ids: Array[String] = []
var _camera_overlay: MarginContainer
var _comparison: Label
var _review_bar: HBoxContainer
var _review_label: Label
var _review_metrics: Label
var _review_previous: Button
var _review_next: Button
var _review_queue: Array[String] = []
var _review_index := 0
var _review_summary: Dictionary = { }
var _options: Dictionary = { }
var _panel: PhysicsLabPanel
var _trails: PhysicsLabTrails
var _io := PhysicsLabIO.new()
var _loading := false
var _saved: Dictionary = { }
var _baseline: Dictionary = { }
var _draft: Dictionary = { }
var _undo: Array[Dictionary] = []
var _comparison_run := false
var _external_record := false


static func hotdog_launches(snapshot: Dictionary = { }) -> Array[Dictionary]:
	var item := DuelItems.get_item("hotdog")
	var spec := DuelAssembly.spec_for(item, snapshot)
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


static func review_items(value: String) -> Array[String]:
	var packed := PreviewCatalog.review_items(value)
	var result: Array[String] = []
	for id: String in packed:
		result.append(id)
	return result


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
	_apply_options()
	_io.begin_load()
	if OS.has_feature("web"):
		_loading = true
		_set_controls_disabled(true)
		_panel.set_read_only(true)
		_panel.set_status("正在读取调参目录…")
	else:
		_load_tuning(_io.poll_load())


func _process(delta: float) -> void:
	if _loading:
		var data := _io.poll_load()
		if not data.is_empty():
			_loading = false
			_set_controls_disabled(false)
			_update_mode_controls()
			_load_tuning(data)
	var message := _io.poll_status()
	if not message.is_empty():
		_panel.set_status(message)
	if _pixels != null and _pixels.visible:
		var lanes := _current_rig_lanes()
		_rig.update(_pixels, _rig_view, delta, lanes, null, 1.0)
	if _quit_on_settle and _settle_reached:
		_settle_hold += delta
		if _settle_hold >= _settle_hold_limit:
			get_tree().quit(0)


func _input(event: InputEvent) -> void:
	if _panel == null or _loading or _remounting or not event is InputEventKey:
		return
	if _dialog != null and _dialog.visible:
		return
	var key := event as InputEventKey
	var focus := get_viewport().gui_get_focus_owner()
	if (
		focus is LineEdit or focus is TextEdit
		or (focus is OptionButton and focus.get_popup().visible)
	):
		return
	if not key.pressed or key.echo or key.alt_pressed or key.ctrl_pressed or key.meta_pressed:
		return
	match key.keycode:
		KEY_SPACE:
			_reset()
		KEY_LEFT:
			_step_pose(-1)
		KEY_RIGHT:
			_step_pose(1)
		KEY_Z:
			_undo_draft()
		KEY_R:
			_panel.reset_current()
		KEY_C:
			_camera_mode.select(1 - _camera_mode.selected)
			_on_camera_mode_selected(_camera_mode.selected)
		KEY_T:
			_trails.set_trails_visible(not _trails.visible)
			_panel.set_trails_checked(_trails.visible)
		_:
			return
	get_viewport().set_input_as_handled()


func configure(params: Dictionary) -> void:
	_managed = true
	_options = params.duplicate()
	_launch_args = PackedStringArray(["--preset", str(params.get("preset", "catalog"))])
	if str(params.get("rig", false)) in ["1", "true"]:
		_launch_args.append("--rig")
	if str(params.get("quit-on-settle", false)) in ["1", "true"]:
		_launch_args.append("--quit-on-settle")
	if params.has("settle-hold"):
		_launch_args.append_array(["--settle-hold", str(params["settle-hold"])])


func is_review_mode() -> bool:
	return not _review_queue.is_empty()


func active_mode() -> int:
	return _mode.selected


func active_mode_title() -> String:
	return _mode.get_item_text(_mode.selected) if _mode != null and _mode.selected >= 0 else ""


func visible_item_picker_count() -> int:
	var count := 0
	for picker: OptionButton in _items:
		if picker.visible:
			count += 1
	return count


func item_option_count(lane: int = 0) -> int:
	return _items[lane].item_count if lane >= 0 and lane < _items.size() else 0


func selected_item_title(lane: int = 0) -> String:
	if lane < 0 or lane >= _items.size() or _items[lane].selected < 0:
		return ""
	return _items[lane].get_item_text(_items[lane].selected)


func pose_option_count() -> int:
	return _pose.item_count if _pose != null else 0


func current_launch_lane_count() -> int:
	var initial: Variant = _record.get("initial", [])
	return (initial as Array).size() if initial is Array else 0


func review_item_id() -> String:
	return _review_queue[_review_index] if is_review_mode() else ""


func run_five_round_remount_check() -> Dictionary:
	if _remounting:
		return { "ok": false }
	_remounting = true
	_set_controls_disabled(true)
	_panel.set_read_only(true)
	var result := await _verify_five_rounds()
	_remounting = false
	_set_controls_disabled(false)
	_panel.set_read_only(is_review_mode())
	_update_mode_controls()
	return result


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
		var index := PRESET_IDS.find(args[preset_idx + 1])
		if index > PRESET_CATALOG:
			_preset.select(index)
			_mode.select(MODE_PRESET)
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
	_overview_camera.size = 8.15
	_overview_camera.h_offset = 1.80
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
	_trails = PhysicsLabTrails.new()
	add_child(_trails)
	_camera_overlay = MarginContainer.new()
	_camera_overlay.theme = Theme.new()
	_camera_overlay.theme.default_font = DuelVisuals.ui_font()
	_camera_overlay.theme.default_font_size = 15
	add_child(_camera_overlay)
	_camera_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_camera_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_camera_overlay.add_theme_constant_override("margin_top", 12)
	_camera_overlay.add_theme_constant_override("margin_bottom", 14)
	_camera_overlay.add_theme_constant_override("margin_left", 96)
	_camera_overlay.add_theme_constant_override("margin_right", 372)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_camera_overlay.add_child(column)
	var preset_row := HBoxContainer.new()
	preset_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(preset_row)
	_mode = OptionButton.new()
	_mode.add_item("同品 A/B 比较")
	_mode.add_item("双物自由对局")
	_mode.add_item("实验预设")
	_mode.add_item("单物体验证")
	_mode.item_selected.connect(_on_mode_selected)
	preset_row.add_child(_mode)
	_controls.append(_mode)
	_preset.add_item("目录组合")
	_preset.add_item("合成双体 · 近件先停与后件反超")
	_preset.add_item("合成双体 · 双体碰板回弹")
	_preset.add_item("合成双体 · 带关节双体连续重挂")
	_preset.add_item("合成双体 · 同格双机位与标尺")
	_preset.add_item("热狗 · 蓝轨合滑与橙轨分离")
	_preset.add_item("关节自由度 · 蓝轨球铰与橙轨铰链")
	_preset.add_item("绳长上限 · 蓝轨纵向与橙轨斜向拉紧")
	_preset.add_item("双截棍 · 平放与斜放")
	_preset.item_selected.connect(_on_preset_selected)
	_preset.fit_to_longest_item = false
	_preset.custom_minimum_size.x = 258
	_preset.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	preset_row.add_child(_preset)
	_controls.append(_preset)
	_camera_mode.add_item("全局正交")
	_camera_mode.add_item("正式跟拍")
	_camera_mode.item_selected.connect(_on_camera_mode_selected)
	preset_row.add_child(_camera_mode)
	_controls.append(_camera_mode)
	_controls.append(_button(preset_row, "连续重挂 5 轮", _run_five_round_remount))
	_build_review_bar(column)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(row)
	for lane: int in 2:
		var picker := OptionButton.new()
		picker.fit_to_longest_item = false
		picker.custom_minimum_size.x = 186
		picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		picker.tooltip_text = "投放物品" if lane == 0 else "橙轨投放物品"
		for id: String in ITEM_IDS:
			picker.add_item(DuelItems.get_item(id).display_name)
		picker.select(ITEM_IDS.find("mug" if lane == 0 else "penguin_tumbler"))
		picker.item_selected.connect(_on_item_selected.bind(lane))
		row.add_child(picker)
		_items.append(picker)
		_controls.append(picker)
	_pose_controls.append(_button(row, "‹", _step_pose.bind(-1)))
	_pose.fit_to_longest_item = false
	_pose.custom_minimum_size.x = 104
	_pose.item_selected.connect(
		func(_index: int) -> void:
			_start(),
	)
	row.add_child(_pose)
	_pose_controls.append(_pose)
	_pose_controls.append(_button(row, "›", _step_pose.bind(1)))
	_controls.append_array(_pose_controls)
	_controls.append(_button(row, "投放", _start))
	_controls.append(_button(row, "复跑", _reset))
	if not OS.has_feature("web"):
		_dialog = FileDialog.new()
		_controls.append(_button(row, "加载投放记录", _open_load_dialog))
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_dialog.filters = PackedStringArray(["*.bin ; 投放记录"])
		_dialog.current_dir = ProjectSettings.globalize_path("res://reports/")
		_dialog.file_selected.connect(_load_file)
		add_child(_dialog)
	_status.add_theme_constant_override("outline_size", 6)
	_status.add_theme_color_override("font_outline_color", DuelVisuals.INK)
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(_status)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	_comparison = Label.new()
	_comparison.add_theme_color_override("font_outline_color", DuelVisuals.INK)
	_comparison.add_theme_constant_override("outline_size", 8)
	_comparison.add_theme_font_size_override("font_size", 20)
	column.add_child(_comparison)
	var meters := HBoxContainer.new()
	meters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(meters)
	for lane: int in 2:
		var label := Label.new()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_constant_override("outline_size", 5)
		label.add_theme_color_override("font_outline_color", DuelVisuals.INK)
		label.add_theme_color_override(
			"font_color",
			DuelVisuals.SKY if lane == 0 else DuelVisuals.ORANGE,
		)
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		meters.add_child(label)
		_readouts.append(label)
	_panel = PhysicsLabPanel.new()
	add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_panel.offset_left = PANEL_RIGHT - PhysicsLabPanel.WIDTH
	_panel.offset_right = PANEL_RIGHT
	_panel.offset_top = PANEL_TOP
	_panel.offset_bottom = -12
	_panel.draft_changed.connect(_on_draft_changed)
	_panel.save_requested.connect(_save_draft)
	_panel.export_requested.connect(_export_patch)
	_panel.undo_requested.connect(_undo_draft)
	_panel.reset_all_requested.connect(_reset_draft)
	_panel.trails_toggled.connect(_trails.set_trails_visible)


func _on_preset_selected(_index: int) -> void:
	if _remounting or _loading:
		return
	_update_mode_controls()
	_rebuild_poses()
	_update_panel_item()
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
	if not _record.has("initial") or _record.initial.is_empty():
		return []
	var player := race.telemetry(0)
	if player.get("anomaly", false) or not is_finite(player.get("s", NAN)):
		return []
	if _record.initial.size() == 1:
		return [player, player]
	var ai := race.telemetry(1)
	if ai.get("anomaly", false) or not is_finite(ai.get("s", NAN)):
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
	if _remounting or _loading:
		return
	_settle_reached = false
	_settle_hold = 0.0
	_rig_view = { "phase": PHASE.RACING, "round_number": 1, "round_result": { } }
	var race := _arena.race
	race.clear()
	_synthetic_specs.clear()
	_synthetic_launches.clear()
	_trails.begin_run()
	_external_record = false
	var preset_id := _preset.selected if _mode.selected == MODE_PRESET else PRESET_CATALOG
	_comparison_run = _mode.selected == MODE_AB
	var left := _baseline if _comparison_run else _draft
	var right := _saved if is_review_mode() else _draft
	race.set_lane_catalogs(left, right)
	if preset_id == PRESET_HOTDOG:
		var spec := DuelAssembly.spec_for(DuelItems.get_item("hotdog"), _draft)
		if not race.prepare_assemblies([spec, spec], hotdog_launches(_draft), "lab"):
			_status.text = "hotdog 投放姿态无效"
			return
	elif preset_id == PRESET_NUNCHAKU:
		var flat := DuelItems.sample_fixture("nunchaku", "nunchaku_flat")
		if not race.prepare_pair(0, 1, "nunchaku", flat, "nunchaku", "nunchaku_tilted"):
			_status.text = "双截棍投放姿态无效"
			return
	elif preset_id != PRESET_CATALOG:
		var setup := _preset_setup(preset_id)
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
	elif _mode.selected == MODE_SINGLE:
		var single_id: String = ITEM_IDS[_items[0].selected]
		var single_pose := (
			DuelItems.baseline_fixture(single_id)
			if _pose.selected <= 0
			else DuelItems.race_fixture(single_id, _pose_ids[_pose.selected])
		)
		if not race.prepare_single(single_id, single_pose):
			_status.text = "姿态无效"
			return
		_record = race.launch_record()
		_arena.show_launch({ "player_item": _record.initial[0].item })
		_arena.start_race()
		if not race.release():
			_status.text = "需要 60 Hz 物理步"
		return
	else:
		var a: String = ITEM_IDS[_items[0].selected]
		var b: String = a if _comparison_run else ITEM_IDS[_items[1].selected]
		var prepared := false
		if _pose.selected <= 0:
			prepared = race.prepare_baseline(a, b)
		else:
			var pose := DuelItems.race_fixture(a, _pose_ids[_pose.selected])
			var b_poses := _item_poses(b)
			if _pose.selected < b_poses.size():
				prepared = race.prepare_pair(0, 1, a, pose, b, b_poses[_pose.selected])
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
	var summary := await run_five_round_remount_check()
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
	race.set_lane_catalogs({ }, { })
	_comparison_run = false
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
	_external_record = true
	_comparison_run = false
	_arena.race.set_lane_catalogs({ }, { })
	_replay(record)


func _reset() -> void:
	if _remounting or _loading:
		return
	if _mode.selected != MODE_PRESET and not _external_record:
		_start()
		return
	if not _synthetic_specs.is_empty():
		_trails.begin_run()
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
	if _record.is_empty() or not _external_record:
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
	_trails.begin_run()
	if not _arena.replay(record):
		_status.text = "投放初态或配置指纹无效"
		return
	_record = record


func _sample(step: int, lanes: Array[Dictionary]) -> void:
	_status.text = "第 %d 步  ·  %.3f s" % [step, step * DuelRace.STEP]
	_trails.record(lanes)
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
	_comparison.visible = _comparison_run and lanes.size() == 2
	if _comparison.visible:
		_update_comparison(lanes)
	for readout: Label in _readouts:
		readout.visible = not _comparison.visible
	if _comparison.visible:
		return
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
			var summaries := PackedStringArray()
			for joint: DuelRace.JointState in joints:
				summaries.append(
					"%s 距 %.1f mm 角 %.1f°"
					% [joint.kind, joint.distance * 1000.0, rad_to_deg(joint.angle)]
				)
			label.text += "\n%s  峰值超长 %.2f mm" % [
				" | ".join(summaries),
				_arena.race.max_joint_stretch(lane) * 1000.0,
			]


func _vector(value: Vector3) -> String:
	return "(%.2f, %.2f, %.2f)" % [value.x, value.y, value.z]


func _finished(record: Dictionary) -> void:
	_trails.mark_settled(record.final)
	_update_readouts(record.final, true)
	if _comparison.visible:
		_update_comparison(record.final, record.stop_steps)
	_status.text += "    已停稳  %s" % [record.stop_steps]
	var result := DuelReplay.result(record)
	if result.get("anomaly", false):
		_status.text += "    异常拦截（不结算）"
	elif record.final.size() == 1:
		_rig_view = {
			"phase": PHASE.ROUND_RESULT,
			"round_number": 1,
			"round_result": { "winner": DuelMatch.Side.PLAYER, "same_cell": false },
		}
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


func _build_review_bar(parent: Control) -> void:
	_review_bar = HBoxContainer.new()
	_review_bar.hide()
	parent.add_child(_review_bar)
	_review_label = Label.new()
	_review_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_review_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_review_label.add_theme_color_override("font_color", DuelVisuals.TIE.lightened(0.30))
	var strip := StyleBoxFlat.new()
	strip.bg_color = Color(DuelVisuals.INK, 0.95)
	strip.border_color = Color(DuelVisuals.TIE, 0.55)
	strip.set_border_width_all(1)
	strip.content_margin_left = 8
	strip.content_margin_right = 8
	_review_label.add_theme_stylebox_override("normal", strip)
	_review_bar.add_child(_review_label)
	_review_previous = _button(_review_bar, "上一件", _step_review.bind(-1))
	_review_next = _button(_review_bar, "下一件", _step_review.bind(1))
	_review_metrics = Label.new()
	_review_metrics.add_theme_color_override("font_color", DuelVisuals.TIE.lightened(0.30))
	_review_metrics.add_theme_color_override("font_outline_color", DuelVisuals.INK)
	_review_metrics.add_theme_constant_override("outline_size", 6)
	_review_metrics.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_review_metrics.hide()
	parent.add_child(_review_metrics)


func _apply_options() -> void:
	_review_queue = review_items(str(_options.get("review", "")))
	var requested_item := str(_options.get("item", ""))
	var requested_mode := str(_options.get("mode", ""))
	if is_review_mode():
		_review_index = maxi(0, _review_queue.find(requested_item))
		requested_item = review_item_id()
		_mode.select(MODE_AB)
	elif (
		requested_mode == "single"
		or (requested_mode.is_empty() and requested_item in DuelItems.PROTOTYPE_IDS)
	):
		_mode.select(MODE_SINGLE)
		if requested_item.is_empty():
			requested_item = DuelItems.PROTOTYPE_IDS[0]
	if requested_item in ITEM_IDS:
		_items[0].select(ITEM_IDS.find(requested_item))
	_rebuild_poses()
	var requested_pose := str(_options.get("pose", ""))
	var pose_index := _pose_ids.find(requested_pose)
	if requested_pose.is_valid_int():
		pose_index = int(requested_pose)
	if pose_index >= 0 and pose_index < _pose.item_count:
		_pose.select(pose_index)
	_update_mode_controls()
	_update_panel_item()


func _load_tuning(data: Dictionary) -> void:
	_saved = _valid_catalog(data.get("catalog"))
	if _saved.is_empty():
		_saved = _io.load_live_catalog()
	var record := data.get("draft") as Dictionary if data.get("draft") is Dictionary else { }
	_draft = PhysicsLabIO.draft_catalog(record)
	if _draft.is_empty():
		_draft = _saved.duplicate(true)
	else:
		_io.remember_loaded_draft(record)
	_baseline = _saved
	_review_summary = { }
	var message := "已载入固化目录" if record.is_empty() else "已载入调参草稿"
	if is_review_mode():
		var previous := _valid_catalog(data.get("baseline"))
		if previous.is_empty():
			message = "缺少审阅基线，双轨暂用当前固化目录"
		else:
			_baseline = previous
			message = "蓝轨为固化前版本，橙轨为本次固化版本"
		_draft = _saved.duplicate(true)
		if data.get("summary") is Dictionary:
			_review_summary = data.summary
	_panel.load_catalogs(_saved, _draft, str(record.get("note", "")))
	_panel.set_read_only(is_review_mode())
	_panel.set_status(message)
	_refresh_review()
	_start()


func _valid_catalog(value: Variant) -> Dictionary:
	if value is Dictionary and DuelPhysicsCatalog.validate_snapshot(value).is_empty():
		return value as Dictionary
	return { }


func _on_mode_selected(index: int) -> void:
	if _remounting or _loading or is_review_mode():
		return
	if index == MODE_PRESET and _preset.selected == PRESET_CATALOG:
		_preset.select(PRESET_OVERTAKE)
	_update_mode_controls()
	_rebuild_poses()
	_update_panel_item()
	_start()


func _update_mode_controls() -> void:
	_mode.disabled = is_review_mode()
	_items[0].disabled = is_review_mode()
	_preset.visible = _mode.selected == MODE_PRESET
	var catalog := not _preset.visible or _preset.selected == PRESET_CATALOG
	_items[0].visible = catalog
	_items[1].visible = catalog and _mode.selected not in [MODE_AB, MODE_SINGLE]
	for lane: int in _items.size():
		var prefix := ""
		if _items[1].visible:
			prefix = "蓝 · " if lane == 0 else "橙 · "
		for index: int in ITEM_IDS.size():
			var title := DuelItems.get_item(ITEM_IDS[index]).display_name
			_items[lane].set_item_text(index, prefix + title)
	for control: Control in _pose_controls:
		control.visible = catalog


func _on_item_selected(_index: int, lane: int) -> void:
	if _remounting or _loading:
		return
	_rebuild_poses()
	_update_panel_item(lane)
	_start()


func _update_panel_item(lane: int = 0) -> void:
	var id: String = ITEM_IDS[_items[lane].selected]
	if _mode.selected == MODE_PRESET and _preset.selected == PRESET_HOTDOG:
		id = "hotdog"
	elif _mode.selected == MODE_PRESET and _preset.selected == PRESET_NUNCHAKU:
		id = "nunchaku"
	_panel.select_item(id)


func _item_poses(item_id: String) -> Array[String]:
	var poses: Array[String] = [item_id + "_baseline"]
	if item_id in DuelItems.PROTOTYPE_IDS:
		poses.append_array(DuelItems.PROTOTYPE_POSES)
		return poses
	match item_id:
		"hotdog":
			poses.append_array(["hotdog_cradled", "hotdog_inverted"])
		"nunchaku":
			poses.append_array(DuelItems.NUNCHAKU_POSES)
		_:
			for index: int in range(1, DuelItems.GAMEPLAY_COUNT + 1):
				poses.append("%s_gp_%d" % [item_id, index])
	return poses


func _rebuild_poses() -> void:
	var previous := maxi(0, _pose.selected)
	_pose_ids = _item_poses(ITEM_IDS[_items[0].selected])
	if _mode.selected not in [MODE_AB, MODE_SINGLE]:
		_pose_ids.resize(mini(_pose_ids.size(), _item_poses(ITEM_IDS[_items[1].selected]).size()))
	_pose.clear()
	_pose.add_item("裸放基线")
	for index: int in range(1, _pose_ids.size()):
		var id := _pose_ids[index]
		var caption := "实战 %02d" % index
		match id:
			"hotdog_cradled":
				caption = "热狗合放"
			"hotdog_inverted":
				caption = "热狗反扣"
			"nunchaku_flat":
				caption = "双截棍平放"
			"nunchaku_upright":
				caption = "双截棍立放"
			"nunchaku_tilted":
				caption = "双截棍斜放"
			"nunchaku_rotated":
				caption = "双截棍旋放"
			"proto_flat":
				caption = "平放验证"
			"proto_tilted":
				caption = "斜投验证"
			"proto_spun":
				caption = "旋投验证"
		_pose.add_item(caption)
	_pose.select(mini(previous, _pose.item_count - 1))


func _step_pose(offset: int) -> void:
	if _remounting or _loading or not _pose.visible or _pose.item_count == 0:
		return
	_pose.select(posmod(_pose.selected + offset, _pose.item_count))
	_start()


func _step_review(offset: int) -> void:
	if not is_review_mode() or _remounting or _loading:
		return
	_review_index = clampi(_review_index + offset, 0, _review_queue.size() - 1)
	_items[0].select(ITEM_IDS.find(review_item_id()))
	_rebuild_poses()
	_pose.select(0)
	_update_panel_item()
	_refresh_review()
	_start()


func _refresh_review() -> void:
	_review_bar.visible = is_review_mode()
	_review_metrics.visible = is_review_mode()
	if not is_review_mode():
		return
	var names := PackedStringArray()
	for id: String in _review_queue:
		var title := DuelItems.get_item(id).display_name
		names.append(title + "（当前）" if id == review_item_id() else title)
	_review_label.text = "审阅队列 %d/%d · %s" % [
		_review_index + 1,
		_review_queue.size(),
		" · ".join(names),
	]
	_review_label.tooltip_text = _review_label.text
	_review_previous.disabled = _review_index == 0
	_review_next.disabled = _review_index == _review_queue.size() - 1
	var changes: Dictionary = _review_summary.get("metrics_delta", { })
	var data: Dictionary = changes.get(review_item_id(), { })
	_review_metrics.text = "此物品暂无 §9 指标记录"
	if data.is_empty():
		return
	var details := PackedStringArray(
		["§9 中位距离 %+.2f m" % (float(data.get("median_delta", 0.0)) * DuelTrack.UNIT)]
	)
	if data.has("baseline_delta"):
		details.append("裸放 %+.2f m" % (float(data.baseline_delta) * DuelTrack.UNIT))
	if data.has("wall_hit_after"):
		details.append(
			"碰板 %.0f%% → %.0f%%" % [data.wall_hit_before * 100, data.wall_hit_after * 100]
		)
	if data.has("p10_after"):
		details.append(
			"P10–P90 %.2f–%.2f m"
			% [data.p10_after * DuelTrack.UNIT, data.p90_after * DuelTrack.UNIT]
		)
	if data.has("curve_speed_ratio_after"):
		details.append("弯道速率比 %.2f" % data.curve_speed_ratio_after)
	details.append("停稳 %.0f%%" % (float(data.get("settle_rate_after", 0.0)) * 100.0))
	details.append("异常 %d" % int(data.get("anomalies_after", 0)))
	_review_metrics.text = "  ·  ".join(details)


func _update_comparison(lanes: Array, stop_steps: Array = []) -> void:
	var blue := float(lanes[0].s) * DuelTrack.UNIT
	var orange := float(lanes[1].s) * DuelTrack.UNIT
	var times: Array[String] = ["滑行中", "滑行中"]
	for lane: int in mini(stop_steps.size(), times.size()):
		times[lane] = "停 %.1f s" % (int(stop_steps[lane]) * DuelRace.STEP)
	var text := "蓝(基线) %.2f m · %s  |  橙(%s) %.2f m (%+.2f m) · %s · 碰板 %d"
	_comparison.text = text % [
		blue,
		times[0],
		"固化" if is_review_mode() else "草稿",
		orange,
		orange - blue,
		times[1],
		int(lanes[1].hit_wall),
	]


func _on_draft_changed(draft: Dictionary, trigger_replay: bool) -> void:
	if _remounting or _loading or is_review_mode() or _draft == draft:
		return
	var problem := DuelPhysicsCatalog.validate_snapshot(draft)
	if not problem.is_empty():
		_panel.replace_draft(_draft)
		_panel.set_status(problem)
		return
	_undo.append(_draft)
	if _undo.size() > 50:
		_undo.pop_front()
	_draft = draft
	_panel.set_status("有未保存的调参改动")
	if trigger_replay:
		_start()


func _save_draft(note: String) -> void:
	_panel.set_status(
		_io.save_draft(_draft, DuelPhysicsCatalog.diff_snapshots(_saved, _draft), note)
	)


func _export_patch(note: String) -> void:
	var diff := DuelPhysicsCatalog.diff_snapshots(_saved, _draft)
	var json := JSON.stringify(PhysicsLabIO.payload(_draft, diff, note), "\t")
	_panel.set_status(_io.export_patch(json, "physics_tuning_patch.json"))


func _undo_draft() -> void:
	if _remounting or _loading or is_review_mode():
		return
	if _undo.is_empty():
		_panel.set_status("没有可撤销的改动")
		return
	_draft = _undo.pop_back()
	_panel.replace_draft(_draft)
	_panel.set_status("已撤销，保存草稿后写盘")
	_start()


func _reset_draft() -> void:
	if _remounting or _loading or is_review_mode():
		return
	if _draft != _saved:
		_undo.append(_draft)
	_draft = _saved.duplicate(true)
	_panel.replace_draft(_draft)
	DuelPhysicsCatalog.clear_draft()
	_panel.set_status(_io.clear_draft())
	_start()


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
	_mode.select(MODE_PRESET)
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
	_rebuild_poses()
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
