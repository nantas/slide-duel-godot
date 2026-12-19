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

@onready var arena: DuelArena = $Arena
@onready var race := arena.race
@onready var table := arena.table
@onready var pixels: DuelPixelViewport = $Pixels
@onready var rig: DuelCameraRig = $Rig
@onready var montage: DuelMenuMontage = $Montage
@onready var prep: DuelPrepController = $Prep
@onready var audio: DuelAudioDirector = $Audio
@onready var hud := DuelHud.new()
@onready var trackball := hud.trackball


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
		_sync_display()
		# 等窗口完成当前缩放，再更新逻辑尺寸，避免旋转后沿用上一帧的黑边。
		window.size_changed.connect(_sync_display, CONNECT_DEFERRED)
	for camera: Camera3D in pixels.cameras:
		camera.environment = arena.environment
	if OS.has_feature("web"):
		hud.waiting_for_audio = JavaScriptBridge.eval(
			"navigator.userActivation?.hasBeenActive === false"
		)
	hud.name = "Hud"
	add_child(hud)
	hud.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hud.winrate_table = DuelWinrates.load_verified()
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
	table.dropped.connect(_drop)
	table.drag_confirm.connect(_drag_confirm)
	table.tabletop_contact.connect(audio.on_tabletop_contact)
	table.tabletop_reset.connect(audio.on_tabletop_reset)
	trackball.spin_started.connect(_spin_started)
	trackball.rotated.connect(_rotate)
	trackball.gesture_ended.connect(_end_rotation)
	prep.pose_changed.connect(adjust_player)
	prep.countdown_tick.connect(audio.on_countdown_tick)
	prep.release_locked.connect(_release)
	race.contact.connect(audio.on_race_contact)
	race.wall_bounce.connect(audio.on_race_wall_bounce)
	race.motion.connect(audio.on_race_motion)
	race.lane_settled.connect(audio.on_race_lane_settled)
	race.anomaly_detected.connect(_on_race_anomaly)
	race.finished.connect(_settle)
	_refresh()


func _process(delta: float) -> void:
	hud.advance_time(delta)
	_update_camera(delta)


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
			elif trackball.available and table.selected.is_empty():
				_update_selection()
		PHASE.PREPARE:
			# 父节点先于 DuelRace 执行，归零当步锁姿态并让双轨一起解除冻结。
			prep.step()
			if _view.phase == PHASE.PREPARE:
				hud.set_countdown(prep.remaining_steps * DuelRace.STEP)


func _exit_tree() -> void:
	if get_window().size_changed.is_connected(_sync_display):
		get_window().size_changed.disconnect(_sync_display)
	# 导演子节点已发出停播命令，退出前留给 Dummy 音频线程一个完整的混音周期。
	if not OS.has_feature("web") and AudioServer.get_driver_name() == "Dummy":
		var period := AudioServer.get_time_since_last_mix() + AudioServer.get_time_to_next_mix()
		OS.delay_usec(ceili(period * 1000000))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		act("mute")
		return
	if _view.phase not in [PHASE.TABLETOP, PHASE.PREPARE]:
		return
	if DuelPointerDedup.pointer_id(event) == DuelPointerDedup.NONE:
		return
	var pointer := event.duplicate() as InputEvent
	pointer.position = pixels.camera_point(event.position)
	var camera := pixels.cameras[0]
	var handled := false
	if _view.phase == PHASE.TABLETOP:
		var selected := table.selected
		handled = table.handle_input(pointer, camera)
		if table.selected != selected:
			_update_selection()
	else:
		handled = prep.handle_input(pointer, camera)
	if handled:
		get_viewport().set_input_as_handled()


func configure(params: Dictionary) -> void:
	_managed = true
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


## 横屏始终将 9:16 对局居中。竖屏用实际宽高比排版，避免长屏上下出现信箱边。
func _sync_display() -> void:
	if not is_inside_tree():
		return
	var window := get_window()
	var screen := window.size
	if screen.x <= 0 or screen.y <= 0:
		return
	var logical := DESIGN_SIZE
	if screen.y > screen.x:
		var width := screen.x
		if OS.has_feature("web"):
			width = int(JavaScriptBridge.eval("window.innerWidth"))
		width = clampi(width, DESIGN_SIZE.x, 430)
		var scale := maxf(float(width) / screen.x, float(DESIGN_SIZE.y) / screen.y)
		logical = Vector2i((Vector2(screen) * scale).round())
	if window.content_scale_size != logical:
		window.content_scale_size = logical
	var physical_scale := window.get_screen_transform().get_scale().x
	if OS.has_feature("web"):
		hud.reduced_motion = JavaScriptBridge.eval(
			"matchMedia('(prefers-reduced-motion: reduce)').matches"
		)
		var insets: Variant = JavaScriptBridge.eval(
			"""(() => {
			const css = getComputedStyle(document.documentElement)
			return ['left','top','right','bottom'].map(edge =>
				(parseFloat(css.getPropertyValue('--safe-' + edge)) || 0) * devicePixelRatio
			).join(',')
		})()"""
		)
		if insets is String:
			var edges := (insets as String).split_floats(",")
			if edges.size() == 4:
				hud.safe_insets = Vector4(edges[0], edges[1], edges[2], edges[3]) / physical_scale
	elif OS.has_feature("mobile"):
		var safe := DisplayServer.get_display_safe_area()
		var end := screen - safe.end
		hud.safe_insets = Vector4(safe.position.x, safe.position.y, end.x, end.y) / physical_scale


func _update_camera(delta: float) -> void:
	if _view.phase == PHASE.RACING and not last_anomaly.is_empty():
		return
	var lanes := []
	if _view.phase >= PHASE.PREPARE and race.state != DuelRace.State.ABORTED:
		var player := race.telemetry(0)
		var ai := race.telemetry(1)
		var healthy: bool = (
			not player.get("anomaly", false) and not ai.get("anomaly", false)
			and is_finite(player.get("s", NAN)) and is_finite(ai.get("s", NAN))
		)
		if healthy:
			lanes = [player, ai]
			if _view.phase == PHASE.RACING:
				hud.update_race(lanes[0], lanes[1])
			elif _view.phase == PHASE.ROUND_RESULT:
				arena.highlight_winner(_view.round_result.winner, lanes)
			elif _view.phase == PHASE.SAME_CELL:
				rig.split_window = hud.split_window
	# pixels.size 已是逻辑像素，窗口的屏幕缩放不能在 3D 视口里重复应用。
	rig.update(pixels, _view, delta, lanes, montage)
	trackball.camera_basis = pixels.cameras[0].global_basis
	if _view.phase == PHASE.CONFIRM and not table.pending.is_empty():
		var bounds := table.pending_bounds()
		var projected := Rect2()
		for index: int in 8:
			var point := pixels.cameras[0].unproject_position(bounds.get_endpoint(index))
			point *= pixels.pixel_scale
			projected = Rect2(point, Vector2.ZERO) if index == 0 else projected.expand(point)
		hud.set_pending_rect(projected)


# 按钮回调中避免重建当前控件。延迟期间已换阶段或轮次的点击不能作用到新画面。
func _queue_action(key: String) -> void:
	_dispatch.call_deferred(key, _view.phase, _view.attempt)


func _dispatch(key: String, source: DuelMatch.Phase, attempt: int) -> void:
	if is_inside_tree() and source == _view.phase and attempt == _view.attempt:
		act(key)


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


func _update_selection() -> void:
	trackball.set_available(
		_view.phase == PHASE.PREPARE
		or (_view.phase == PHASE.TABLETOP and not table.selected.is_empty())
	)
	if _view.phase in [PHASE.TABLETOP, PHASE.CONFIRM]:
		arena.select(
			table.selected if _view.phase == PHASE.TABLETOP else duel.player_selection().pending
		)


func _spin_started(_zone: String) -> void:
	if (
		_view.phase == PHASE.PREPARE
		or (_view.phase == PHASE.TABLETOP and not table.selected.is_empty())
	):
		audio.on_trackball_spin_start()


func _rotate(turn: Quaternion, spin: Vector3, zone: String) -> void:
	if _view.phase == PHASE.TABLETOP:
		table.apply_rotation(turn, spin, zone)
	elif _view.phase == PHASE.PREPARE:
		prep.apply_rotation(turn, spin, zone)


func _end_rotation(canceled: bool) -> void:
	if _view.phase == PHASE.TABLETOP:
		table.end_rotation(canceled)
	elif _view.phase == PHASE.PREPARE:
		prep.end_rotation(canceled)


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
	diagnostic: Dictionary = { },
) -> void:
	audio.stop_race_motion()
	last_anomaly = {
		"reason": reason,
		"step": diagnostic.get("step", race.steps),
		"lane": diagnostic.get("lane", -1),
		"part_id": diagnostic.get("part_id", ""),
		"anomaly_reason": diagnostic.get("reason", ""),
		"player_anomaly_parts": player.get("anomaly_parts", []),
		"ai_anomaly_parts": ai.get("anomaly_parts", []),
		"player_s": player.get("s"),
		"ai_s": ai.get("s"),
	}
	hud.show_retry()
	settlement_rejected.emit(last_anomaly.duplicate(true))
	if settlement_rejected.get_connections().is_empty():
		push_error("物理封壳或遥测异常，拒绝结算：%s" % last_anomaly)


func _refresh() -> void:
	var previous: int = _view.get("phase", -1)
	var view := snapshot()
	if view.phase != previous:
		trackball.cancel()
	_view = view
	audio.sync_stage(view.phase, view.match_id, view.attempt, view.match_winner)
	if view.phase != previous:
		_enter_stage(previous)
	hud.present(view, duel.player_selection(), _can_start)
	_update_selection()
	_update_camera(0.0)


func _enter_stage(previous: int) -> void:
	match _view.phase:
		PHASE.MENU, PHASE.VS:
			last_anomaly = { }
			_match_start = session_records.size()
			arena.show_menu()
		PHASE.TABLETOP:
			last_anomaly = { }
			if previous != PHASE.CONFIRM:
				trackball.set_attempt(_view.attempt)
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
		orientation = _turned(selection.orientation, key)
	if id not in _view.player_remaining:
		return
	if _view.phase == PHASE.CONFIRM:
		act("cancel")
	_pickup(id)
	_drag_confirm(id, orientation)


func _adjust(key: String) -> void:
	match key:
		"side":
			_pose.lateral_ratio = _cycle(_pose.lateral_ratio, -0.8, 0.8)
		"depth":
			_pose.s_ratio = _cycle(_pose.s_ratio, 0.1, 0.9)
		"lift":
			_pose.lift_ratio = _cycle(_pose.lift_ratio, 0.0, 1.0)
		"spin":
			_pose.initial_angvel.x = _cycle(_pose.initial_angvel.x, -3.5, 3.5)
		"roll", "yaw":
			_pose.quaternion = _turned(_pose.quaternion, key)
	adjust_player(_pose)


func _cycle(value: float, low: float, high: float) -> float:
	if is_equal_approx(value, high):
		return low
	return (low + high) * 0.5 if is_equal_approx(value, low) else high


func _turned(orientation: Quaternion, key: String) -> Quaternion:
	var axis := Vector3.RIGHT if key == "roll" else Vector3.UP
	return (Quaternion(axis, PI / 6.0) * orientation).normalized()
