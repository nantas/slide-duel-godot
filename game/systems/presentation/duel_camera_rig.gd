class_name DuelCameraRig
extends Node

const PHASE := DuelMatch.Phase
const TABLE := Vector3(-1.18, 0.78, -2.38)
const LAUNCH := Vector3(-0.75, 0.20, 0.34)
const TURN_SECONDS := 0.95
const FOLLOW_SECONDS := 0.60
const FOLLOW_SMOOTH_HZ := 12.0
const LOOKAHEAD := 0.075
const FOV := 38.0
const PLAYER_LAYER := 1 << 1
const OPPONENT_LAYER := 1 << 2

var table_center := TABLE
var menu_clock := 0.0
var _phase := -1
var _elapsed := 0.0
var _smooth_active := false
var _smooth_target := Vector3.ZERO
var _smooth_width := 0.0


static func menu_shot(seconds: float) -> Dictionary:
	var t := fposmod(seconds, 15.0)
	if t < 3:
		return _pose(Vector3(0, -1.35, 4.4), lerpf(-28, 29, t / 3.0), 40, 11.0)
	if t < 6:
		var z := lerpf(14, 30, (t - 3.0) / 3.0) * DuelTrack.UNIT
		return _pose(Vector3(0, -DuelTrack.DROP + 0.1, z), 80, 55, 3.5)
	if t < 9:
		var id: String = ["mug", "stapler", "rubber_ball"][floori(t) - 6]
		var drop := _pose(LAUNCH, 20, 30, 1.4)
		drop.solo = id
		drop.playback = fposmod(t, 1.0)
		return drop
	var shot := _pose(Vector3.ZERO, 20, 61, 3.6)
	if t >= 13.5:
		shot = _pose(Vector3.ZERO, 0, 76, 2.8)
	elif t >= 12.0:
		shot = _pose(Vector3.ZERO, 180, 70, 3.0)
	shot.playback = 0.8 + t - 9.0
	return shot


static func turnaround(seconds: float, center: Vector3 = TABLE) -> Dictionary:
	var t := smoothstep(0, TURN_SECONDS, seconds)
	var arch := sin(PI * t)
	var target := center.lerp(LAUNCH, t) + Vector3.RIGHT * 0.94 * arch
	var yaw := lerpf(-90, 90, t)
	var pitch := lerpf(60, 44, t) + 28.0 * arch
	var pose := _pose(target, yaw, pitch, lerpf(2.10, 1.55, t) + arch * 1.8)
	pose.hide_opponent = yaw >= 35.0
	return pose


static func follow(
	lanes: Array,
	seconds: float,
	winner: int = DuelMatch.Side.NONE,
	settled: bool = false,
) -> Dictionary:
	var player := _anchor(lanes[0])
	var ai := _anchor(lanes[1])
	var target := (player + ai) * 0.5
	var min_z := minf(player.z, ai.z)
	var max_z := maxf(player.z, ai.z)
	if not settled:
		for lane: Dictionary in lanes:
			if lane.has("bounds_world") and lane.bounds_world is AABB:
				var bounds: AABB = lane.bounds_world
				if (
					bounds.position.is_finite() and bounds.size.is_finite()
					and bounds.size.length_squared() > 0.0
				):
					min_z = minf(min_z, bounds.position.z)
					max_z = maxf(max_z, bounds.end.z)
	var width := maxf(2.55, (max_z - min_z) + 1.1)
	if settled:
		var zoom := smoothstep(0, 0.45, seconds)
		width *= lerpf(1.0, 0.92, zoom)
		if winner != DuelMatch.Side.NONE:
			target = target.lerp(player if winner == DuelMatch.Side.PLAYER else ai, 0.10 * zoom)
	else:
		target += (lanes[0].velocity + lanes[1].velocity) * (0.5 * LOOKAHEAD)
	var t := 1.0 if settled else smoothstep(0, FOLLOW_SECONDS, seconds)
	var pose := _pose(
		LAUNCH.lerp(target, t),
		lerpf(90, 0, t),
		lerpf(44, 62, t),
		lerpf(1.55, width, t),
	)
	pose.reserve = 144.0 + (116.0 * smoothstep(0, 0.45, seconds) if settled else 0.0)
	return pose


static func split_poses(lanes: Array, aspect: float) -> Array[Dictionary]:
	var start := minf(_anchor(lanes[0]).z, _anchor(lanes[1]).z) - 0.33
	var width := maxf(DuelTrack.END + 0.24 - start, 1.65 * aspect)
	var z := DuelTrack.END + 0.24 - width * 0.5
	var poses: Array[Dictionary] = []
	for lane: int in 2:
		var center := Vector3(DuelTrack.CENTERS[lane], -DuelTrack.DROP, z)
		var pose := _pose(center, 0, 90, width)
		pose.orthogonal = true
		pose.hide_opponent = lane == 0
		pose.hide_player = lane == 1
		poses.append(pose)
	return poses


static func _anchor(lane: Dictionary) -> Vector3:
	var anchor: Variant = lane.get("anchor_world")
	if anchor is Vector3 and anchor.is_finite():
		return anchor
	return lane.transform.origin


static func _frame_points(lane: Dictionary, include_bounds: bool) -> Array[Vector3]:
	var anchor := _anchor(lane)
	var result: Array[Vector3] = [anchor]
	if include_bounds and lane.has("bounds_world") and lane.bounds_world is AABB:
		var bounds: AABB = lane.bounds_world
		if (
			bounds.position.is_finite() and bounds.size.is_finite()
			and bounds.size.length_squared() > 0.0
		):
			for i: int in 8:
				result.append(bounds.get_endpoint(i))
	return result


static func _pose(target: Vector3, azimuth: float, pitch: float, width: float) -> Dictionary:
	return {
		"target": target,
		"azimuth": azimuth,
		"pitch": pitch,
		"width": width,
		"fov": FOV,
		"hide_opponent": false,
	}


## lanes 按玩家、对手顺序传入 DuelRace.telemetry()。所有镜头只读比赛状态。
func update(
	pixels: DuelPixelViewport,
	view: Dictionary,
	delta: float,
	lanes: Array = [],
	montage: DuelMenuMontage = null,
	dpr: float = 1.0,
) -> void:
	if _phase != view.phase:
		_phase = view.phase
		_elapsed = 0.0
		_smooth_active = false
	else:
		_elapsed += delta
		if delta <= 0.0:
			_smooth_active = false
	menu_clock = fposmod(_elapsed, 15.0) if _phase == PHASE.MENU else 0.0
	pixels.configure(_phase == PHASE.SAME_CELL, dpr)
	if montage != null:
		montage.visible = _phase == PHASE.MENU
	var camera := pixels.cameras[0]
	var points: Array[Vector3] = []
	var pose := turnaround(0, table_center)
	match _phase:
		PHASE.MENU:
			pose = menu_shot(menu_clock)
			if montage != null:
				points = montage.seek(menu_clock)
				if pose.has("playback") and not points.is_empty():
					pose.target = (points.front() + points.back()) * 0.5
		PHASE.TABLETOP, PHASE.CONFIRM, PHASE.REVEAL, PHASE.PREPARE:
			var seconds := 0.0
			if _phase == PHASE.REVEAL:
				seconds = _elapsed
			elif _phase == PHASE.PREPARE:
				seconds = TURN_SECONDS
			pose = turnaround(seconds, table_center)
			var turn := smoothstep(0, TURN_SECONDS, seconds)
			var deadline := 8.0 if view.round_number == 1 else 5.0
			var pullback := 0.0
			# 释放前预留另一侧的取景空间，仍然裁掉对手轨。释放瞬间两侧都在画内。
			if _phase == PHASE.PREPARE and lanes.size() == 2:
				pullback = smoothstep(deadline - 0.25, deadline, _elapsed)
			pose.reserve = lerpf(lerpf(195, 180, turn), 144, pullback)
			pose.bottom = lerpf(130, 0, pullback)
			pose.margin = lerpf(0.06, 0.22, turn)
			for side: float in [-1.0, 1.0]:
				for depth: float in [-1.0, 1.0]:
					var corner := Vector3(side, 0, depth * 0.92)
					var box := Vector3(side * 0.64, 0.05 - depth * 0.25, depth * 0.35)
					var point: Vector3 = pose.target + corner.lerp(box, turn)
					if pullback > 0:
						var lane: Dictionary = lanes[0 if side < 0 else 1]
						point = point.lerp(_anchor(lane), pullback)
					points.append(point)
		PHASE.RACING, PHASE.ROUND_RESULT, PHASE.MATCH_RESULT:
			if lanes.size() == 2:
				var settled := _phase != PHASE.RACING
				var result: Dictionary = view.round_result
				pose = follow(lanes, _elapsed, result.get("winner", DuelMatch.Side.NONE), settled)
				if not settled:
					# 仅在相机侧平滑跟拍目标与视宽，不修改任何遥测、s 或锁存锚点。
					if not _smooth_active or delta <= 0.0:
						_smooth_target = pose.target
						_smooth_width = pose.width
						_smooth_active = true
					else:
						var alpha := 1.0 - exp(-FOLLOW_SMOOTH_HZ * delta)
						_smooth_target = _smooth_target.lerp(pose.target, alpha)
						_smooth_width = lerpf(_smooth_width, pose.width, alpha)
						pose.target = _smooth_target
						pose.width = _smooth_width
				points.append_array(_frame_points(lanes[0], not settled))
				points.append_array(_frame_points(lanes[1], not settled))
		PHASE.SAME_CELL:
			if lanes.size() == 2:
				var screen := Vector2(pixels.views[0].size)
				var poses := split_poses(lanes, screen.aspect())
				for lane: int in 2:
					_apply(pixels.cameras[lane], poses[lane], screen, [])
					pixels.measure(lane, _anchor(lanes[lane]))
			return
	_apply(camera, pose, pixels.size, points)


func _apply(camera: Camera3D, pose: Dictionary, screen: Vector2, points: Array[Vector3]) -> void:
	if screen.y <= 0 or screen.x <= 0:
		return
	var axes := Basis(Vector3.UP, deg_to_rad(-90 - pose.azimuth)) * Basis(
		Vector3.RIGHT,
		deg_to_rad(-pose.pitch),
	)
	camera.set_cull_mask_value(2, not pose.get("hide_player", false))
	camera.set_cull_mask_value(3, not pose.hide_opponent)
	var target: Vector3 = pose.target
	if pose.get("orthogonal", false):
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.set_orthogonal(pose.width, 0.01, 100)
		camera.transform = Transform3D(axes, target + axes.z * 10)
		return
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.set_perspective(pose.fov, 0.01, 100)
	var slope := tan(deg_to_rad(pose.fov * 0.5))
	var top := minf(0.48, pose.get("reserve", 0.0) / screen.y)
	var bottom := minf(0.30, pose.get("bottom", 0.0) / screen.y)
	var margin: float = pose.get("margin", 0.22)
	var distance := maxf(pose.width / screen.aspect(), 1.25) * 0.5 / slope
	# 在相机空间逐个约束近角与锚点。预留 HUD 上边距时，目标沿相机上方向偏移。
	for point: Vector3 in points:
		var local := axes.inverse() * (point - target)
		var horizontal := (absf(local.x) + margin) / (slope * screen.aspect())
		var height := absf(local.y) + margin + absf(local.z) * slope
		var vertical := height / (slope * (1 - top - bottom))
		distance = maxf(distance, maxf(horizontal + local.z, vertical))
	target += axes.y * (top - bottom) * slope * distance
	camera.transform = Transform3D(axes, target + axes.z * distance)
