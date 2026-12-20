class_name DuelCameraRig
extends Node

const PHASE := DuelMatch.Phase
const TABLE := Vector3(-1.18, 0.78, -2.38)
const LAUNCH := Vector3(-0.75, 0.20, 0.52)
const RELEASE := Vector3(0, 0.20, 0.52)
const TURN_SECONDS := 0.95
const FOLLOW_SECONDS := 0.60
const FOLLOW_SMOOTH_HZ := 12.0
const SWAP_SMOOTH_HZ := 10.0
const MAX_SPREAD := 0.48
const LOOKAHEAD := 0.075
const FOV := 38.0
const PLAYER_LAYER := 1 << 1
const OPPONENT_LAYER := 1 << 2
const STAGE_HALF_WIDTH := (DuelTrack.WIDTH + 6 * DuelTrack.UNIT) / 2 + DuelTrack.WALL + 1.0
const STAGE_FLOOR := -DuelTrack.DROP - DuelTrack.THICKNESS - 1.95 * DuelTrack.UNIT

var table_center := TABLE
var menu_clock := 0.0
var opening_door_open := 0.0
var reduced_motion := false
## 同格上屏可用的逻辑像素区间，分别为顶部 HUD 底缘与中缝卡顶缘。无 HUD 时保持零值。
var split_window := Vector2.ZERO
var _split_item: DuelItems.Item
var _settling := false
var _phase := -1
var _elapsed := 0.0
var _turn_elapsed := 0.0
var _targets: Array[ChaseTarget] = [ChaseTarget.new(), ChaseTarget.new()]
var _smooth_target := Vector3.ZERO
var _smooth_roll := 0.0
var _smooth_distance := 0.0


static func menu_shot(seconds: float) -> Dictionary:
	var t := fposmod(seconds, 15.0)
	if t < 3:
		return _pose(Vector3.ZERO, lerpf(-28, 29, t / 3.0), 51, 0, 0, 67)
	if t < 6:
		var z := lerpf(14, 30, (t - 3.0) / 3.0) * DuelTrack.UNIT
		return _pose(Vector3(DuelTrack.CENTERS[0], -DuelTrack.DROP + 0.13, z), -30, 22, 1.33, 1.18)
	if t < 9:
		var index := floori(t) - 6
		var drop := _pose(
			LAUNCH,
			[-44, -66, -104][index],
			[57, 13, 23][index],
			[1.08, 1.16, 1.06][index],
			[1.70, 1.42, 1.40][index],
			[-6, 8, -8][index],
		)
		drop.solo = ["mug", "stapler", "rubber_ball"][index]
		drop.lift = [0.11, 0.06, 0.03][index]
		drop.playback = 0.1 * index + fposmod(t, 1.0) * 1.10
		return drop
	var shot := _pose(Vector3.ZERO, lerpf(-42, -24, (t - 9) / 3), 61, 2.30, 3.0)
	if t >= 13.5:
		var progress := (t - 13.5) / 1.5
		var zoom := lerpf(1, 0.91, progress)
		shot = _pose(Vector3.ZERO, lerpf(-77, -72, progress), 76, 2.45 * zoom, 1.72 * zoom)
	elif t >= 12.0:
		shot = _pose(Vector3.ZERO, lerpf(66, 64, (t - 12) / 1.5), 70, 2.35, 2.30)
	shot.playback = 0.8 + t - 9.0
	shot.lift = 0.04
	return shot


static func opening_camera(
	seconds: float,
	aspect: float,
	center: Vector3 = TABLE,
	is_rematch: bool = false,
	is_reduced_motion: bool = false,
) -> Dictionary:
	var shot := DuelPresentation.opening_shot(seconds, is_rematch)
	var index: int = shot.index
	var u: float = shot.progress
	var lane_x: float = DuelTrack.CENTERS[0]
	var handoff_pos := Vector3(lane_x, 0.72, -0.18)
	var handoff_look := Vector3(lane_x, 0.16, 0.92)
	var handoff_dir := (handoff_look - handoff_pos).normalized()
	var handoff_pitch := rad_to_deg(asin(clampf(handoff_dir.y, -0.99, 0.99)))
	if index == 1:
		return {
			"shot": 1,
			"transform": _look_transform(Vector3(0.0, 2.0, -4.0), Vector3.ZERO),
			"fov": FOV,
			"door_open": 0.0,
			"hide_opponent": false,
		}
	if index == 2:
		# 镜头 2：更近的双段快扫（前半左→右贴近近排，后半切镜右→左带出起跑线与试滑斜面）。
		if is_reduced_motion:
			var rm_pos := center + Vector3(0.0, 1.38, 2.25)
			var rm_look := center + Vector3(0.0, -0.04, 0.18)
			return {
				"shot": 2,
				"transform": _look_transform(rm_pos, rm_look),
				"fov": 40.0,
				"door_open": 0.0,
				"hide_opponent": false,
			}
		var wide_scale := clampf(0.5625 / maxf(aspect, 0.4), 0.78, 1.05)
		if u < 0.5:
			var t := smoothstep(0.0, 1.0, u * 2.0)
			var cam_x := lerpf(-0.56, 0.56, t)
			var look_x := lerpf(-0.34, 0.34, t)
			var pos := center + Vector3(cam_x, 0.86 * wide_scale, 1.88 * wide_scale)
			var look := center + Vector3(look_x, 0.02, 0.42)
			return {
				"shot": 2,
				"transform": _look_transform(pos, look),
				"fov": 40.0,
				"door_open": 0.0,
				"hide_opponent": false,
			}
		var t2 := smoothstep(0.0, 1.0, (u - 0.5) * 2.0)
		var cam_x2 := lerpf(0.54, -0.44, t2)
		var look_x2 := lerpf(0.30, -0.22, t2)
		var pos2 := center + Vector3(cam_x2, 1.18 * wide_scale, 2.02 * wide_scale)
		var look2 := center + Vector3(look_x2, -0.02, 0.14)
		return {
			"shot": 2,
			"transform": _look_transform(pos2, look2),
			"fov": 41.0,
			"door_open": 0.0,
			"hide_opponent": false,
		}
	if index == 3:
		# 镜头 3：动态镜头从高位/侧后方向黄色安全投放盒推进，全程保留投放盒与身后双赛道。
		var ease_u := smoothstep(0.0, 1.0, u)
		var p0 := Vector3(-2.15, 2.85, -2.50)
		var p1 := Vector3(-1.25, 1.62, -1.05)
		var l0 := Vector3(-0.52, 0.16, 0.55)
		var l1 := Vector3(-0.68, 0.16, 0.74)
		var pos := _quad_bezier(p0, p1, handoff_pos, ease_u)
		var look := _quad_bezier(l0, l1, handoff_look, ease_u)
		var fov := 40.0 if is_reduced_motion else lerpf(45.0, 44.0, ease_u)
		return {
			"shot": 3,
			"transform": _look_transform(pos, look),
			"fov": fov,
			"door_open": 0.0,
			"hide_opponent": false,
		}
	# 镜头 4：无缝衔接镜头 3 末端，过山车顶点短暂抬头 -> 快速俯转贴地切入 -> 高速贴地俯冲滑行。
	var crest_end := 0.18
	var snap_end := 0.35
	var crest_pos := Vector3(lane_x, 0.54, 0.34)
	var peak_up_pitch := 2.0 if is_reduced_motion else 4.0
	var dive_entry_d := 2.05
	var dive_entry_pos := _track_cam_pos(dive_entry_d, 0.16)
	var dive_entry_pitch := _track_dive_pitch(dive_entry_d, is_reduced_motion)
	var pos: Vector3
	var pitch_deg: float
	var fov: float
	var door_open := smoothstep(crest_end - 0.04, crest_end + 0.08, u)
	if u <= crest_end:
		var t := smoothstep(0.0, crest_end, u)
		pos = handoff_pos.lerp(crest_pos, t)
		pitch_deg = lerpf(handoff_pitch, peak_up_pitch, t)
		fov = 40.0 if is_reduced_motion else lerpf(44.0, 46.0, t)
	elif u <= snap_end:
		var raw := clampf((u - crest_end) / (snap_end - crest_end), 0.0, 1.0)
		var pos_t := raw * raw
		var rot_t := smoothstep(0.0, 1.0, pow(raw, 1.10))
		pos = crest_pos.lerp(dive_entry_pos, pos_t)
		pitch_deg = lerpf(peak_up_pitch, dive_entry_pitch, rot_t)
		fov = 40.0 if is_reduced_motion else lerpf(46.0, 66.0, smoothstep(0.0, 1.0, raw))
	else:
		var raw := clampf((u - snap_end) / (1.0 - snap_end), 0.0, 1.0)
		# 贴地高速冲出弧段并加速飞掠直道刻度，强化贴地过山车速度感。
		var speed_curve := clampf(raw * 0.65 + (1.0 - pow(1.0 - raw, 1.85)) * 0.35, 0.0, 1.0)
		var d := lerpf(dive_entry_d, 8.20, speed_curve)
		var height := lerpf(0.16, 0.20, smoothstep(0.0, 0.85, raw))
		pos = _track_cam_pos(d, height)
		pitch_deg = _track_dive_pitch(d, is_reduced_motion)
		fov = (40.0
			if is_reduced_motion
			else lerpf(66.0, 58.0, smoothstep(0.35, 1.0, raw)))
	var pitch_rad := deg_to_rad(pitch_deg)
	var forward := Vector3(0.0, sin(pitch_rad), cos(pitch_rad)).normalized()
	return {
		"shot": 4,
		"transform": Transform3D(Basis.looking_at(forward, Vector3.UP), pos),
		"fov": fov,
		"door_open": door_open,
		"hide_opponent": false,
	}


static func turnaround(seconds: float, center: Vector3 = TABLE) -> Dictionary:
	var t := smoothstep(0, TURN_SECONDS, seconds)
	var arch := sin(PI * t)
	var target := center.lerp(LAUNCH, t) + Vector3.RIGHT * 0.94 * arch
	var yaw := lerpf(-90, 90, t)
	var pitch := lerpf(68, 44, t) + 24.0 * arch
	var pose := _pose(target, yaw, pitch, lerpf(0.0, 1.65, t), lerpf(0.0, 1.85, t))
	pose.hide_opponent = yaw >= 35.0
	return pose


static func follow(
	lanes: Array,
	seconds: float,
	winner: int = DuelMatch.Side.NONE,
	settled: bool = false,
	chase: Array[Vector3] = [],
) -> Dictionary:
	var player := _anchor(lanes[0]) if chase.is_empty() else chase[0]
	var ai := _anchor(lanes[1]) if chase.is_empty() else chase[1]
	var target := (player + ai) * 0.5
	var zoom := 1.0
	if settled:
		zoom = lerpf(1.0, 0.92, smoothstep(0, 0.45, seconds))
		if winner != DuelMatch.Side.NONE:
			target = target.lerp(player if winner == DuelMatch.Side.PLAYER else ai, 1.0 - zoom)
	else:
		target += (lanes[0].velocity + lanes[1].velocity) * (0.5 * LOOKAHEAD)
		target.z = minf(target.z, DuelTrack.END)
	var t := 1.0 if settled else smoothstep(0, FOLLOW_SECONDS, seconds)
	return _pose(
		RELEASE.lerp(target, t),
		lerpf(90, 0, t),
		lerpf(44, 62, t),
		lerpf(1.6, 0.95 * zoom, t),
		lerpf(3.45, 1.8 * zoom, t),
		48.0 * tanh((player.z - ai.z) / 1.55) * t,
	)


static func split_poses(lanes: Array, aspect: float) -> Array[Dictionary]:
	var first := minf(_anchor(lanes[0]).z, _anchor(lanes[1]).z)
	var width := maxf(1.25, DuelTrack.END - first + 0.48)
	var poses: Array[Dictionary] = []
	for lane: int in 2:
		# 两侧以各自的锁存锚点为深度基准，共用世界 Z 中点和视宽。
		var center := _anchor(lanes[lane])
		center.z = (first + DuelTrack.END) * 0.5
		var pose := _pose(center, 0, 81, maxf(width, 0.7 * aspect), 0.7)
		pose.hide_opponent = lane == 0
		pose.hide_player = lane == 1
		poses.append(pose)
	return poses


static func _quad_bezier(a: Vector3, b: Vector3, c: Vector3, t: float) -> Vector3:
	var inv := 1.0 - t
	return a * (inv * inv) + b * (2.0 * inv * t) + c * (t * t)


static func _look_transform(origin: Vector3, target: Vector3) -> Transform3D:
	var dir := (target - origin).normalized()
	return Transform3D(Basis.looking_at(dir, Vector3.UP), origin)


static func _track_cam_pos(distance: float, height: float) -> Vector3:
	var f := DuelTrack.frame(distance)
	return Vector3(DuelTrack.CENTERS[0], f.origin.y, f.origin.z) + f.basis.y * height


static func _track_dive_pitch(distance: float, is_reduced_motion: bool) -> float:
	var angle_deg := rad_to_deg(maxf(0.0, DuelTrack.ANGLE - distance / DuelTrack.RADIUS))
	var pitch := -clampf(angle_deg * 0.90 + 5.0, 5.0, 58.0)
	return maxf(pitch, -34.0) if is_reduced_motion else pitch


static func _anchor(lane: Dictionary) -> Vector3:
	var anchor: Variant = lane.get("anchor_world")
	if anchor is Vector3 and anchor.is_finite():
		return anchor
	return lane.transform.origin


static func _pose(
	target: Vector3,
	azimuth: float,
	pitch: float,
	width: float,
	height := 1.25,
	roll := 0.0,
) -> Dictionary:
	return {
		"target": target,
		"azimuth": azimuth,
		"pitch": pitch,
		"width": width,
		"height": height,
		"roll": roll,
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
		if view.phase == PHASE.REVEAL:
			_turn_elapsed = 0.0
		elif view.phase == PHASE.PREPARE and _phase != PHASE.REVEAL:
			_turn_elapsed = TURN_SECONDS
		_settling = (
			_phase == PHASE.RACING and view.phase == PHASE.ROUND_RESULT and _smooth_distance > 0
		)
		_phase = view.phase
		_elapsed = 0.0
		if _phase == PHASE.SAME_CELL:
			var id: String = view.get("revealed", { }).get("ai", "")
			_split_item = DuelItems.get_item(id) if DuelItems.can_display(id) else null
		if _settling:
			# 结算首帧沿用实际渲染过的比赛机位，下一帧开始逐步让出结算卡空间。
			return
		_smooth_distance = 0.0
		if _phase in [PHASE.RACING, PHASE.ROUND_RESULT, PHASE.MATCH_RESULT, PHASE.PREPARE]:
			var revealed: Dictionary = view.get("revealed", { })
			_targets[0].reset(revealed.get("player", ""))
			_targets[1].reset(revealed.get("ai", ""))
	else:
		_elapsed += delta
		if _phase in [PHASE.REVEAL, PHASE.PREPARE]:
			_turn_elapsed += delta
	menu_clock = fposmod(_elapsed, 15.0) if _phase == PHASE.MENU else 0.0
	opening_door_open = 0.0
	pixels.configure(_phase == PHASE.SAME_CELL, dpr)
	if montage != null:
		montage.visible = _phase == PHASE.MENU
	if pixels.size.x < 2 or pixels.size.y < 2:
		return
	var camera := pixels.cameras[0]
	var points: Array[Vector3] = []
	var pose := turnaround(0, table_center)
	var portrait := 1.0 - smoothstep(0.5625, 1.05, pixels.size.aspect())
	match _phase:
		PHASE.MENU:
			pose = menu_shot(menu_clock)
			if montage != null:
				points = montage.seek(menu_clock)
				if pose.has("playback") and not points.is_empty():
					var mid: Vector3 = (points.front() + points.back()) * 0.5
					pose.target = mid + Vector3.UP * pose.lift
			if menu_clock < 3.0:
				pose.roll *= portrait
				_frame_overview(pose, pixels.size.aspect(), true)
		PHASE.VS:
			var shot := opening_camera(
				_elapsed,
				pixels.size.aspect(),
				table_center,
				view.get("is_rematch", false),
				reduced_motion,
			)
			opening_door_open = float(shot.door_open)
			_apply(
				camera,
				{
					"fov": float(shot.fov),
					"hide_opponent": bool(shot.hide_opponent),
					"hide_player": false,
				},
				shot.transform as Transform3D,
			)
			return
		PHASE.TABLETOP, PHASE.CONFIRM, PHASE.REVEAL, PHASE.PREPARE:
			var seconds := _turn_elapsed if _phase in [PHASE.REVEAL, PHASE.PREPARE] else 0.0
			pose = turnaround(seconds, table_center)
			var turn := smoothstep(0, TURN_SECONDS, seconds)
			var deadline := 8.0 if view.round_number == 1 else 5.0
			var pullback := 0.0
			if _phase == PHASE.PREPARE and lanes.size() == 2:
				pullback = smoothstep(deadline - 0.25, deadline, _elapsed)
			var setup := _tabletop_transform(pose, pixels.size, turn)
			if pullback > 0:
				var release := follow(lanes, 0.0)
				var start := _tracking_transform(release, pixels.size, lanes, false, 1.0)
				_apply(camera, pose, setup.interpolate_with(start, pullback))
				return
			_apply(camera, pose, setup)
			return
		PHASE.RACING, PHASE.ROUND_RESULT, PHASE.MATCH_RESULT:
			if lanes.size() == 2:
				var settled := _phase != PHASE.RACING
				var result: Dictionary = view.round_result
				var snap := (
					_smooth_distance == 0.0 or (delta <= 0 and not _settling)
					or delta >= FOLLOW_SECONDS
				)
				var dt := minf(delta, 0.05)
				var alpha := 1.0 if snap else 1.0 - exp(-FOLLOW_SMOOTH_HZ * dt)
				var chase: Array[Vector3] = []
				for lane: int in 2:
					var leader: String = lanes[lane].get("leading_part_id", "")
					chase.append(_targets[lane].advance(_anchor(lanes[lane]), leader, dt, snap))
				pose = follow(
					lanes,
					_elapsed,
					result.get("winner", DuelMatch.Side.NONE),
					settled,
					chase,
				)
				_smooth_target = _smooth_target.lerp(pose.target, alpha)
				_smooth_roll = lerpf(_smooth_roll, pose.roll * portrait, alpha)
				pose.target = _smooth_target
				pose.roll = _smooth_roll
				_apply(camera, pose, _tracking_transform(pose, pixels.size, lanes, settled, alpha))
				return
		PHASE.SAME_CELL:
			if lanes.size() == 2:
				var screen := Vector2(pixels.views[0].size)
				var poses := split_poses(lanes, screen.aspect())
				_frame_split(poses, lanes[1], screen * pixels.pixel_scale)
				for lane: int in 2:
					var transform := _transform(poses[lane], screen.aspect(), [])
					_apply(pixels.cameras[lane], poses[lane], transform)
					pixels.measure(lane, _anchor(lanes[lane]))
			return
	_apply(camera, pose, _transform(pose, pixels.size.aspect(), points))


func _frame_split(poses: Array[Dictionary], opponent: Dictionary, screen: Vector2) -> void:
	var pose := poses[1]
	pose.offset = 110.0 / screen.y
	if split_window.y <= split_window.x:
		return
	var center := (split_window.x + split_window.y) * 0.5
	var half := maxf(1.0, (split_window.y - split_window.x) * 0.5 - 3.0)
	pose.offset = 2.0 * center / screen.y - 1.0
	# 在上屏实际可见窗口内包住物品。两侧同时拉远，保证相同缩放和终点横坐标。
	var anchor := _anchor(opponent)
	var bounds := AABB(Vector3.ZERO, Vector3.ZERO)
	var parts: AABB = opponent.get("bounds_world", AABB(anchor, Vector3.ZERO))
	if parts.position.is_finite() and parts.size.is_finite():
		for index: int in 8:
			bounds = bounds.expand((parts.get_endpoint(index) - anchor).limit_length(MAX_SPREAD))
	if _split_item != null:
		var size := _split_item.dimensions
		var local := _split_item.collision_bounds().get_center() - _split_item.scoring_anchor
		var frame: Transform3D = opponent.get("transform", Transform3D.IDENTITY)
		var rotated := Transform3D(frame.basis, Vector3.ZERO) * AABB(local - size / 2, size)
		bounds = bounds.merge(rotated)
	var axes := _axes(pose).transposed()
	var slope := tan(deg_to_rad(FOV * 0.5))
	var height: float = pose.height
	for index: int in 8:
		var point := axes * bounds.get_endpoint(index)
		var vertical := absf(point.y - point.z * slope * pose.offset)
		height = maxf(height, vertical * screen.y / half + 2 * slope * point.z)
	for shot: Dictionary in poses:
		shot.height = height


func _axes(pose: Dictionary) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(-90 - pose.azimuth)) * Basis(
		Vector3.RIGHT,
		deg_to_rad(-pose.pitch),
	) * Basis(Vector3.BACK, deg_to_rad(pose.roll))


func _frame_overview(pose: Dictionary, aspect: float, menu: bool) -> void:
	var inverse := _axes(pose).transposed()
	var slope := tan(deg_to_rad(FOV * 0.5))
	var horizontal := slope * aspect * 0.92
	var upper := slope * (0.52 if menu else 0.72)
	var lower := slope * (0.62 if menu else 0.72)
	var left := INF
	var right := -INF
	var top := -INF
	var bottom := INF
	var stage := Vector3(STAGE_HALF_WIDTH + 0.06, 1.56, -0.30)
	var rear := Vector3(-stage.x, STAGE_FLOOR, -3.56)
	var rail := Vector3(STAGE_HALF_WIDTH - 1, -DuelTrack.DROP + 0.70, DuelTrack.END + 0.5)
	var foot := Vector3(-rail.x, STAGE_FLOOR, 0)
	# 逐顶点求解可容纳高台、桁架、两轨和终点的最小透视视锥。
	for bounds: AABB in [AABB(rear, stage - rear), AABB(foot, rail - foot)]:
		for index: int in 8:
			var point := inverse * bounds.get_endpoint(index)
			left = minf(left, point.x - point.z * horizontal)
			right = maxf(right, point.x + point.z * horizontal)
			top = maxf(top, point.y + point.z * upper)
			bottom = minf(bottom, point.y - point.z * lower)
	var distance := maxf((right - left) / (2 * horizontal), (top - bottom) / (upper + lower))
	var center := Vector3(left + right, top + bottom + distance * (lower - upper), 0) * 0.5
	pose.target = inverse.transposed() * center
	pose.height = 2 * distance * slope


func _tabletop_transform(pose: Dictionary, screen: Vector2, turn: float) -> Transform3D:
	var axes := _axes(pose)
	var inverse := axes.transposed()
	var slope := tan(deg_to_rad(FOV * 0.5))
	var aspect := screen.aspect()
	var top := lerpf(clampf(132.0 / screen.y, 0.14, 0.28), 0.0, turn)
	var bottom := lerpf(clampf(44.0 / screen.y, 0.05, 0.12), 0.0, turn)
	var horizontal := slope * aspect
	var upper := slope * (1.0 - 2.0 * top)
	var lower := slope * (1.0 - 2.0 * bottom)
	var vertical := slope * (1.0 - top - bottom)
	var margin := lerpf(0.0, 0.025, turn)
	var distance := maxf(pose.width / aspect, pose.height) * 0.5 / slope
	var outer := DuelTabletopController.OUTER_HALF
	var rail_y := DuelTabletopController.RAIL_HEIGHT
	for side: float in [-1.0, 1.0]:
		# 水平方向以桌面中部（z = 0）撑满屏宽，保证竖屏中部无左右黑边；转场时过渡到发射盒。
		for depth: float in [-1.0, 1.0]:
			var box := Vector3(side * 0.64, 0.05 - depth * 0.25, depth * 0.35 - 0.18)
			var mid_local := inverse * Vector3(side * outer.x, 0.0, 0.0).lerp(box, turn)
			distance = maxf(distance, (absf(mid_local.x) + margin) / horizontal + mid_local.z)
			for height_y: float in [0.0, rail_y]:
				var corner := Vector3(side * outer.x, height_y, depth * outer.z)
				var local := inverse * corner.lerp(box, turn)
				var high := (local.y + margin + local.z * upper) / vertical
				var low := (-local.y + margin + local.z * lower) / vertical
				distance = maxf(distance, maxf(high, low))
	var aim: Vector3 = pose.target + axes.y * (top - bottom) * slope * distance
	return Transform3D(axes, aim + axes.z * distance)


func _transform(pose: Dictionary, aspect: float, points: Array[Vector3]) -> Transform3D:
	var axes := _axes(pose)
	var slope := tan(deg_to_rad(FOV * 0.5))
	var target: Vector3 = pose.target
	var margin: float = pose.get("margin", 0.17)
	var offset: float = pose.get("offset", 0.0)
	var distance := maxf(pose.width / aspect, pose.height) * 0.5 / slope
	for point: Vector3 in points:
		var local := axes.transposed() * (point - target)
		var horizontal := (absf(local.x) + margin) / (slope * aspect)
		var vertical := (absf(local.y) + margin) / (slope * (1 - absf(offset)))
		distance = maxf(distance, maxf(horizontal, vertical) + local.z)
	target += axes.y * offset * slope * distance
	return Transform3D(axes, target + axes.z * distance)


func _tracking_transform(
	pose: Dictionary,
	screen: Vector2,
	lanes: Array,
	settled: bool,
	alpha: float,
) -> Transform3D:
	var axes := _axes(pose)
	var slope := tan(deg_to_rad(FOV * 0.5))
	var horizontal := slope * screen.aspect() * 0.91
	var top := clampf(144.0 / screen.y, 0.17, 0.41)
	var bottom := top
	if settled:
		var t := smoothstep(0, 0.45, _elapsed) if _settling else 1.0
		top = lerpf(top, clampf(260.0 / screen.y, 0.17, 0.41), t)
		bottom = lerpf(bottom, minf(0.25, 100.0 / screen.y), t)
	var upper := slope * (1 - 2 * top)
	var lower := slope * (1 - 2 * bottom)
	var vertical := slope * (1 - top - bottom)
	var distance := maxf(pose.width / screen.aspect(), pose.height) * 0.5 / slope
	# 平滑只用于瞄准。硬约束仍用当帧计分锚点，换领跑部件或高速移动时立即让出视野。
	for lane: int in 2:
		var anchor := _anchor(lanes[lane])
		var point: Vector3 = axes.transposed() * (anchor - pose.target)
		var radius := _targets[lane].radius(lanes[lane], anchor) + 0.07
		var x := point.z + (absf(point.x) + radius * sqrt(1 + horizontal * horizontal)) / horizontal
		var high := (point.y + point.z * upper + radius * sqrt(1 + upper * upper)) / vertical
		var low := (-point.y + point.z * lower + radius * sqrt(1 + lower * lower)) / vertical
		distance = maxf(distance, maxf(x, maxf(high, low)))
	_smooth_distance = maxf(distance, lerpf(_smooth_distance, distance, alpha))
	var aim: Vector3 = pose.target + axes.y * (top - bottom) * slope * _smooth_distance
	return Transform3D(axes, aim + axes.z * _smooth_distance)


func _apply(camera: Camera3D, pose: Dictionary, transform: Transform3D) -> void:
	camera.set_cull_mask_value(2, not pose.get("hide_player", false))
	camera.set_cull_mask_value(3, not pose.hide_opponent)
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.set_perspective(pose.fov, 0.01, 100)
	camera.transform = transform


class ChaseTarget:
	var _leader := ""
	var _position := Vector3.ZERO
	var _offset := Vector3.ZERO
	var _radius := 0.15


	func reset(id: String) -> void:
		_leader = ""
		var item := DuelItems.get_item(id) if DuelItems.can_display(id) else null
		_radius = item.dimensions.length() * 0.5 if item != null else 0.15


	func advance(anchor: Vector3, leader: String, dt: float, snap: bool) -> Vector3:
		if snap or _leader.is_empty() or leader.is_empty():
			_offset = Vector3.ZERO
		elif leader != _leader:
			_offset = _position - anchor
		_leader = leader
		_offset *= exp(-SWAP_SMOOTH_HZ * dt)
		_position = anchor + _offset
		return _position


	func radius(lane: Dictionary, anchor: Vector3) -> float:
		var bounds: AABB = lane.get("bounds_world", AABB(anchor, Vector3.ZERO))
		if not bounds.position.is_finite() or not bounds.size.is_finite():
			return _radius
		var spread := bounds.size.length() * 0.5 + bounds.get_center().distance_to(anchor)
		return maxf(_radius, minf(MAX_SPREAD, spread))
