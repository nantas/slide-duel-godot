class_name DuelGame
extends Control

signal settlement_rejected(diagnostic: Dictionary)

const DESIGN_SIZE := Vector2i(360, 640)
const PHASE := DuelMatch.Phase

var match_seed := randi()
var match_samples: Dictionary = { }
## 本次运行已结算的全部投放。records 只返回当前场次，重赛和返回菜单均保留原始记录。
var session_records: Array[Dictionary] = []
var last_anomaly: Dictionary = { }
var records: Array[Dictionary]:
	get:
		return session_records.slice(_match_start)
var duel: DuelMatch
var _match_start := 0
var _view: Dictionary = { }
var _pose: DuelItems.Fixture
var _visual: AABB
var _can_start := false
var _managed := false
var _opening_controls: DuelOpeningControls
var _inspect_opening := false
var _lighting := ""
var _lighting_frame := 0
var _force_reduced := false

@onready var level: DuelLevel = $Level
@onready var arena: DuelArena = level.arena
@onready var race := arena.race
@onready var table := arena.table
@onready var prep: DuelPrepController = level.prep
@onready var pixels: DuelPixelViewport = level.pixels
@onready var rig: DuelCameraRig = level.rig
@onready var montage: DuelMenuMontage = level.montage
@onready var audio: DuelAudioDirector = $Audio
@onready var hud: DuelHud = level.hud
@onready var pose_picker := hud.pose_picker


func _ready() -> void:
	var window := get_window()
	if get_viewport() == window:
		if not _managed:
			window.title = "重力对决"
			window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
			window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
			if (
				not OS.has_feature("web") and not OS.has_feature("mobile")
				and DisplayServer.get_name() != "headless"
			):
				window.size = DESIGN_SIZE
				window.move_to_center()
		var sync_display := level.sync_window_display.bind(window, DESIGN_SIZE, _force_reduced)
		sync_display.call()
		window.size_changed.connect(sync_display, CONNECT_DEFERRED)
	if _force_reduced:
		hud.reduced_motion = true
	if OS.has_feature("web"):
		hud.waiting_for_audio = JavaScriptBridge.eval(
			"navigator.userActivation?.hasBeenActive === false"
		)
	var fixtures := DuelItems.match_fixture_ids()
	duel = DuelMatch.new(fixtures, match_seed)
	_can_start = (
		Engine.physics_ticks_per_second == DuelRace.HZ and DuelPool.accepts_fixtures(fixtures)
	)
	if not _can_start:
		push_error("无法开始对决，请核对投放目录和 60 Hz 物理步。")
	hud.action.connect(_queue_action)
	hud.bind_audio(audio)
	table.pickup.connect(_pickup)
	table.drag_ratio_changed.connect(hud.drop_zone.set_ratio)
	table.drag_zone_changed.connect(_on_drag_zone_changed)
	table.dropped.connect(_drop)
	table.drag_confirm.connect(_drag_confirm)
	table.tabletop_contact.connect(audio.on_tabletop_contact)
	table.tabletop_reset.connect(audio.on_tabletop_reset)
	pose_picker.preset_selected.connect(_select_pose)
	pose_picker.outside_pressed.connect(_handle_pointer.bind(true))
	prep.pose_changed.connect(adjust_player)
	prep.countdown_tick.connect(audio.on_countdown_tick)
	prep.release_locked.connect(_release)
	race.contact.connect(audio.on_race_contact)
	race.constraint_event.connect(audio.on_race_constraint_event)
	race.wall_bounce.connect(audio.on_race_wall_bounce)
	race.motion.connect(audio.on_race_motion)
	race.lane_settled.connect(audio.on_race_lane_settled)
	race.anomaly_detected.connect(_on_race_anomaly)
	race.finished.connect(_settle)
	_refresh()
	if _inspect_opening:
		_opening_controls = DuelOpeningControls.new()
		_opening_controls.attach(self)
	if _inspect_opening and _lighting in DuelOpeningControls.LIGHTS:
		_opening_controls.compare_lighting(_lighting, _lighting_frame)
	else:
		arena.set_lighting(_lighting)
		arena.light_model(montage)


func _process(delta: float) -> void:
	if _opening_controls != null and arena.film != null:
		_opening_controls.advance(delta)
	else:
		hud.advance_time(delta)
	if arena.film != null:
		audio.score_opening(hud.opening_time())
	level.update_camera(_view, delta, not last_anomaly.is_empty())


func _physics_process(delta: float) -> void:
	match _view.phase:
		PHASE.TABLETOP, PHASE.CONFIRM:
			duel.advance_tabletop(delta)
			var view := snapshot()
			if (
				view.phase != _view.phase or view.ai_status != _view.ai_status
				or view.ai_test_item != _view.ai_test_item
			):
				_refresh()
			elif pose_picker.is_available() and table.selected.is_empty():
				level.update_selection(_view.phase, table.selected)
		PHASE.PREPARE:
			# 父节点先于 DuelRace 执行，归零当步锁姿态并让双轨一起解除冻结。
			prep.step()
			if _view.phase == PHASE.PREPARE:
				hud.set_countdown(prep.remaining_steps * DuelRace.STEP)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		act("mute")
		return
	_handle_pointer(event)


func configure(params: Dictionary) -> void:
	_managed = true
	_inspect_opening = str(params.get("opening", "")) == "debug"
	_lighting = str(params.get("lighting", ""))
	_lighting_frame = int(str(params.get("frame", "0")))
	_force_reduced = str(params.get("motion", "")) == "reduced"
	match_seed = int(params.get("seed", match_seed))


func snapshot() -> Dictionary:
	return duel.snapshot()


func act(key: String) -> void:
	match key:
		"start":
			if _can_start and duel.start_match(match_samples):
				_refresh()
			elif not duel.start_error.is_empty():
				push_error(duel.start_error)
		"advance", "next":
			if duel.advance():
				_refresh()
		"rematch":
			if duel.rematch():
				_refresh()
		"menu":
			if duel.return_to_menu():
				_refresh()
		"mute":
			if _view.phase not in [PHASE.VS, PHASE.MATCH_RESULT]:
				audio.set_muted(not audio.is_muted())
				hud.set_muted(audio.is_muted())
		"cancel":
			if duel.cancel_confirmation():
				table.cancel_confirmation()
				_refresh()
		"confirm":
			if duel.confirm():
				_refresh()
				if _view.phase == PHASE.CONFIRM:
					audio.on_confirm_waiting()
		"retry":
			if _view.phase == PHASE.RACING and not last_anomaly.is_empty():
				var placement := duel.placement()
				race.clear()
				var prepared := race.prepare(match_seed, _view.attempt + 1, placement)
				if prepared and duel.retry_placement():
					last_anomaly = { }
					_visual = arena.show_launch(placement)
					_refresh()
		"release":
			if _view.phase == PHASE.PREPARE:
				_release(_pose)
		_:
			if _view.phase == PHASE.PREPARE:
				_adjust(key)
			elif _view.phase in [PHASE.TABLETOP, PHASE.CONFIRM]:
				_choose(key)


func adjust_player(pose: DuelItems.Fixture) -> bool:
	if _view.phase != PHASE.PREPARE or not race.adjust(pose):
		return false
	_pose = pose
	return true


func _handle_pointer(event: InputEvent, from_picker := false) -> void:
	if _view.phase not in [PHASE.TABLETOP, PHASE.PREPARE]:
		return
	if DuelPointerDedup.pointer_id(event) == DuelPointerDedup.NONE:
		return
	var pointer := event.duplicate() as InputEvent
	pointer.position = pixels.camera_point(event.position)
	var camera := pixels.cameras[0]
	var handled := false
	if _view.phase == PHASE.TABLETOP:
		# 点空白只收菜单，按在物品上则沿用这次按下开始拖动。
		if from_picker and table.hovered_item(camera, pointer.position).is_empty():
			return
		var selected := table.selected
		handled = table.handle_input(pointer, camera)
		if not handled and event is InputEventMouseMotion and table.held.is_empty():
			level.update_hover(_view.phase, pointer.position)
		if table.selected != selected:
			level.update_selection(_view.phase, table.selected, not table.held.is_empty())
	else:
		handled = prep.handle_input(pointer, camera)
	if handled:
		get_viewport().set_input_as_handled()


# 按钮回调中避免重建当前控件。延迟期间已换阶段或轮次的点击不能作用到新画面。
func _queue_action(key: String) -> void:
	_dispatch.call_deferred(key, _view.phase, _view.attempt)


func _dispatch(key: String, source: DuelMatch.Phase, attempt: int) -> void:
	if is_inside_tree() and source == _view.phase and attempt == _view.attempt:
		act(key)


func _on_drag_zone_changed(zone: String) -> void:
	level.set_drag_zone(_view.phase, zone)


func _pickup(id: String) -> void:
	if duel.pick_up(id):
		_refresh()
		audio.on_tabletop_pickup(id)


func _drop(_id: String) -> void:
	if duel.drag(false) and duel.drop() and hud.is_inside_tree():
		_refresh()


func _drag_confirm(id: String, orientation: Quaternion) -> void:
	if duel.drag(true) and duel.drop(orientation):
		_refresh()
		audio.on_tabletop_drag_confirm(id)


func _select_pose(preset_id: String) -> void:
	var item_id := ""
	if _view.phase == PHASE.TABLETOP:
		item_id = table.selected
	elif _view.phase == PHASE.PREPARE:
		item_id = duel.placement().get("player_item", "")
	if level.apply_pose_preset(_view.phase, item_id, preset_id):
		audio.on_trackball_spin_start()


func _release(pose: DuelItems.Fixture) -> void:
	if adjust_player(pose) and duel.release() and race.release():
		_refresh()
		audio.on_go(_view.attempt)


func _on_race_anomaly(diagnostic: Dictionary) -> void:
	if _view.phase != PHASE.RACING:
		return
	var lanes: Array = diagnostic.get("lanes", [])
	var player: Dictionary = lanes[0] if lanes.size() > 0 else race.telemetry(0)
	var ai: Dictionary = lanes[1] if lanes.size() > 1 else race.telemetry(1)
	_reject_settlement("physics_anomaly", player, ai, diagnostic)


func _settle(record: Dictionary) -> void:
	if _view.phase != PHASE.RACING:
		return
	var player: Dictionary = record.final[0]
	var ai: Dictionary = record.final[1]
	if player.get("anomaly", false) or ai.get("anomaly", false):
		_reject_settlement("physics_anomaly", player, ai)
		return
	if duel.settle_telemetry(player, ai):
		last_anomaly = { }
		record["match_id"] = _view.match_id
		record["round_number"] = _view.round_number
		session_records.append(record)
		_refresh()
		var result: Dictionary = _view.round_result
		var rates := hud.matchup_rates(result.player.item, result.ai.item)
		var percentage := rates.x if result.winner == DuelMatch.Side.PLAYER else rates.y
		audio.on_round_settled(result, _view.match_winner, percentage >= 0, percentage / 100.0)
	else:
		_reject_settlement("invalid_telemetry", player, ai)


func _reject_settlement(
	reason: String,
	player: Dictionary,
	ai: Dictionary,
	diag: Dictionary = { },
) -> void:
	audio.stop_race_motion()
	last_anomaly = level.build_anomaly_diagnostic(reason, player, ai, diag)
	hud.show_retry()
	settlement_rejected.emit(last_anomaly.duplicate(true))
	if settlement_rejected.get_connections().is_empty():
		push_error("物理封壳或遥测异常，拒绝结算：%s" % last_anomaly)


func _refresh() -> void:
	var previous: int = _view.get("phase", -1)
	var view := snapshot()
	if view.phase != previous:
		pose_picker.cancel()
	_view = view
	audio.sync_stage(view.phase, view.match_id, view.attempt, view.match_winner)
	if view.phase != previous:
		_enter_stage(previous)
	hud.present(view, duel.player_selection(), _can_start)
	var active_item: String = (
		table.selected
		if view.phase == PHASE.TABLETOP
		else (
			duel.placement().get("player_item", "")
			if view.phase == PHASE.PREPARE
			else duel.player_selection().pending
		)
	)
	level.update_selection(
		view.phase,
		active_item,
		view.phase == PHASE.TABLETOP and not table.held.is_empty(),
	)
	level.update_camera(view, 0.0, not last_anomaly.is_empty())


func _enter_stage(previous: int) -> void:
	match _view.phase:
		PHASE.MENU:
			last_anomaly = { }
			_match_start = session_records.size()
			arena.show_menu()
		PHASE.VS:
			last_anomaly = { }
			_match_start = session_records.size()
			if _view.is_rematch:
				arena.show_menu()
			else:
				arena.show_opening(rig.table_center)
		PHASE.TABLETOP:
			last_anomaly = { }
			if previous != PHASE.CONFIRM:
				pose_picker.set_attempt(_view.attempt)
				prep.set_attempt(_view.attempt)
				arena.show_table(_view, rig.table_center)
		PHASE.REVEAL:
			var placement := duel.placement()
			if not race.prepare(match_seed, _view.attempt, placement):
				push_error("对手缺少合法投放姿态，无法释放。")
				return
			_visual = arena.show_launch(placement)
			audio.on_reveal()
		PHASE.PREPARE:
			arena.hide_table()
			var placement := duel.placement()
			prep.begin(
				_view.attempt,
				_view.round_number,
				placement.player_item,
				placement.player_orientation,
				_visual,
			)
		PHASE.RACING:
			arena.start_race()


# 公开的回放与调参入口复用同一套选物、调姿、释放和结算逻辑。
func _choose(key: String) -> void:
	var selection := duel.player_selection()
	if selection.locked or not selection.held.is_empty():
		return
	var id := key
	var orientation := Quaternion.IDENTITY
	if key in ["roll", "yaw"] and not selection.pending.is_empty():
		id = selection.pending
		orientation = DuelLevel.turned_orientation(selection.orientation, key)
	if id not in _view.player_remaining:
		return
	if _view.phase == PHASE.CONFIRM:
		act("cancel")
	_pickup(id)
	_drag_confirm(id, orientation)


func _adjust(key: String) -> void:
	DuelLevel.step_pose(_pose, key)
	adjust_player(_pose)
