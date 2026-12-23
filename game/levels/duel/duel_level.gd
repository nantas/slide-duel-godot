class_name DuelLevel
extends Control

const PHASE := DuelMatch.Phase

var ramp_hint := preload("res://systems/presentation/duel_ramp_hint.gd").new()

@onready var arena: DuelArena = $Arena
@onready var pixels: DuelPixelViewport = $Pixels
@onready var rig: DuelCameraRig = $Rig
@onready var montage: DuelMenuMontage = $Montage
@onready var prep: DuelPrepController = $Prep
@onready var hud := DuelHud.new()
@onready var pose_picker := hud.pose_picker


static func step_pose(pose: DuelItems.Fixture, key: String) -> void:
	match key:
		"side":
			pose.lateral_ratio = _cycle(pose.lateral_ratio, -0.8, 0.8)
		"depth":
			pose.s_ratio = _cycle(pose.s_ratio, 0.1, 0.9)
		"lift":
			pose.lift_ratio = _cycle(pose.lift_ratio, 0.0, 1.0)
		"spin":
			pose.initial_angvel.x = _cycle(pose.initial_angvel.x, -3.5, 3.5)
		"roll", "yaw":
			pose.quaternion = turned_orientation(pose.quaternion, key)


static func turned_orientation(orientation: Quaternion, key: String) -> Quaternion:
	var axis := Vector3.RIGHT if key == "roll" else Vector3.UP
	return (Quaternion(axis, PI / 6.0) * orientation).normalized()


static func _cycle(value: float, low: float, high: float) -> float:
	if is_equal_approx(value, high):
		return low
	return (low + high) * 0.5 if is_equal_approx(value, low) else high


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	hud.name = "Hud"
	hud.winrate_table = DuelWinrates.load_verified()
	for camera: Camera3D in pixels.cameras:
		camera.environment = arena.environment
	pixels.add_child(ramp_hint)
	add_child(hud)
	hud.set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _exit_tree() -> void:
	if not OS.has_feature("web") and AudioServer.get_driver_name() == "Dummy":
		var period := AudioServer.get_time_since_last_mix() + AudioServer.get_time_to_next_mix()
		OS.delay_usec(ceili(period * 1000000))


func sync_layout() -> void:
	if not is_inside_tree():
		return
	hud.set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func camera_point(point: Vector2, lane: int = DuelPixelViewport.PLAYER) -> Vector2:
	return pixels.camera_point(point, lane)


func sync_window_display(window: Window, design_size: Vector2i, force_reduced: bool) -> void:
	if not is_inside_tree():
		return
	var screen := window.size
	if screen.x <= 0 or screen.y <= 0:
		return
	var logical := design_size
	if screen.y > screen.x:
		var width := screen.x
		if OS.has_feature("web"):
			width = int(JavaScriptBridge.eval("window.innerWidth"))
		width = clampi(width, design_size.x, 430)
		var scale := maxf(float(width) / screen.x, float(design_size.y) / screen.y)
		logical = Vector2i((Vector2(screen) * scale).round())
	if window.content_scale_size != logical:
		window.content_scale_size = logical
	var physical_scale := window.get_screen_transform().get_scale().x
	if OS.has_feature("web"):
		hud.reduced_motion = (
			force_reduced
			or JavaScriptBridge.eval("matchMedia('(prefers-reduced-motion: reduce)').matches")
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


func update_camera(view: Dictionary, delta: float, has_anomaly: bool) -> void:
	if view.phase == PHASE.RACING and has_anomaly:
		return
	var lanes := []
	if view.phase >= PHASE.PREPARE and arena.race.state != DuelRace.State.ABORTED:
		var player := arena.race.telemetry(0)
		var ai := arena.race.telemetry(1)
		var healthy: bool = (
			not player.get("anomaly", false) and not ai.get("anomaly", false)
			and is_finite(player.get("s", NAN)) and is_finite(ai.get("s", NAN))
		)
		if healthy:
			lanes = [player, ai]
			if view.phase == PHASE.RACING:
				hud.update_race(lanes[0], lanes[1])
			elif view.phase == PHASE.ROUND_RESULT:
				arena.highlight_winner(view.round_result.winner, lanes)
			elif view.phase == PHASE.SAME_CELL:
				rig.split_window = hud.split_window
	# pixels.size 已是逻辑像素，窗口的屏幕缩放不能在 3D 视口里重复应用。
	rig.reduced_motion = hud.reduced_motion
	if view.phase == PHASE.VS and arena.film != null:
		rig.opening_pose = arena.seek_opening(
			hud.opening_time(),
			hud.reduced_motion,
			pixels.size.aspect(),
		)
	else:
		rig.opening_pose = { }
	rig.update(pixels, view, delta, lanes, montage)
	if view.phase == PHASE.TABLETOP:
		ramp_hint.present(pixels, arena.table, hud.reduced_motion)
	else:
		ramp_hint.hide()
	if view.phase == PHASE.VS and arena.film != null:
		hud.update_opening(arena.film, arena.warmup.ball_center(), pixels)
	if view.phase == PHASE.CONFIRM and not arena.table.pending.is_empty():
		var bounds := arena.table.pending_bounds()
		var projected := Rect2()
		for index: int in 8:
			var point := pixels.cameras[0].unproject_position(bounds.get_endpoint(index))
			point *= pixels.pixel_scale
			projected = Rect2(point, Vector2.ZERO) if index == 0 else projected.expand(point)
		hud.set_pending_rect(projected)


func update_selection(phase: int, pending_item: String, is_held := false) -> void:
	if phase == PHASE.TABLETOP:
		pose_picker.set_context(
			pending_item,
			DuelPosePresets.View.TABLETOP,
			arena.table.selected_orientation(),
			arena.create_item_model,
		)
	elif phase == PHASE.PREPARE:
		pose_picker.set_context(
			pending_item,
			DuelPosePresets.View.PREPARE,
			prep.orientation,
			arena.create_item_model,
		)
	else:
		pose_picker.set_context("", DuelPosePresets.View.TABLETOP, Quaternion.IDENTITY)
	if phase in [PHASE.TABLETOP, PHASE.CONFIRM]:
		arena.select(pending_item, is_held)
	if phase != PHASE.TABLETOP:
		arena.set_hover("")
		arena.set_ramp_active(false)


func set_drag_zone(phase: int, zone: String) -> void:
	var over_ramp := phase == PHASE.TABLETOP and zone == "ramp"
	arena.set_ramp_active(over_ramp)
	hud.set_drag_zone(zone if phase == PHASE.TABLETOP else "")


func update_hover(phase: int, camera_point_px: Vector2) -> void:
	if phase != PHASE.TABLETOP:
		arena.set_hover("")
		return
	arena.set_hover(arena.table.hovered_item(pixels.cameras[0], camera_point_px))


func apply_pose_preset(phase: int, item_id: String, preset_id: String) -> bool:
	if not DuelPosePresets.supports_item(item_id):
		return false
	var view := (
		DuelPosePresets.View.PREPARE
		if phase == PHASE.PREPARE
		else DuelPosePresets.View.TABLETOP
	)
	var target := DuelPosePresets.orientation(item_id, preset_id, view)
	if phase == PHASE.TABLETOP:
		if arena.table.apply_preset(target, hud.reduced_motion):
			pose_picker.set_current_orientation(arena.table.selected_orientation())
			return true
	elif phase == PHASE.PREPARE:
		if prep.apply_preset(target):
			pose_picker.set_current_orientation(prep.orientation)
			return true
	return false


func build_anomaly_diagnostic(
	reason: String,
	player: Dictionary,
	ai: Dictionary,
	diagnostic: Dictionary,
) -> Dictionary:
	return {
		"reason": reason,
		"step": diagnostic.get("step", arena.race.steps),
		"lane": diagnostic.get("lane", -1),
		"part_id": diagnostic.get("part_id", ""),
		"anomaly_reason": diagnostic.get("reason", ""),
		"player_anomaly_parts": player.get("anomaly_parts", []),
		"ai_anomaly_parts": ai.get("anomaly_parts", []),
		"player_s": player.get("s"),
		"ai_s": ai.get("s"),
	}
