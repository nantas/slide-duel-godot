class_name DuelOpeningFilm
extends RefCounted

# PR #40 的同轨迹试镜，30 fps 剪辑时钟映射到 60 Hz Jolt 双轨采样。
const WARMUP := 3.2
const HERO := 6.5
const PICKUP := 7.5
const DEMO := 8.3
const OPEN := 9.1
const FALL := 9.7
const END := 17.0
# 镜头沿用原片帧号。开闸提前 18 帧，球在第 25 帧才开始受重力作用。
const RELEASE := 25.0
const GATE := RELEASE - 18.0
const FIRST := RELEASE - 42.0
const PULL := 97.0
const STOP := 157.0
const TURN := STOP + 2.0
const RULER := 184.0
const WIN := 208.0
const SOLO := WIN + 11.0
const REDUCED_EYE := Vector3(-2.1, 1.05, 0)
const VICTORY := FALL + (WIN - RELEASE) / 30.0
const STARTS := [
	0.0,
	WARMUP,
	HERO,
	OPEN,
	FALL + (PULL - RELEASE) / 30.0,
	FALL + (TURN - RELEASE) / 30.0,
	FALL + (RULER - RELEASE) / 30.0,
	END,
]
const TRACE := "res://levels/duel/opening_race.json"
const IDS := ["rubber_ball", "soap"]

var height := 0.0
var distance := 1.0
var fov_offset := 0.0
var follow := 0.0
var result: Dictionary
var _samples: Array[Array] = []


static func frame_at(seconds: float) -> float:
	return snappedf((seconds - FALL) * 30.0 + RELEASE, 0.0001)


static func step_at(frame: float) -> float:
	var x := maxf(0.0, frame - RELEASE)
	if x < 31.0:
		return 0.47 * x + 1.53 * x * x / 62.0
	var y := x - 31.0
	return minf(459.0, 38.285 + 2.0 * y + 0.034 * pow(maxf(0.0, y - 20.0), 2.0))


# 桌面和坡顶使用同一套相对变换，震颤相位取自全片时间。
static func reaction(seconds: float, reduced: bool) -> Transform3D:
	var amount := 0.32 if reduced else 1.0
	var t := seconds - HERO
	var alarm := _pulse(t, 0.14, 0.23, 0.38)
	var recoil := smoothstep(0.22, 0.46, t)
	var tug := _pulse(seconds, PICKUP, PICKUP + 0.15, PICKUP + 0.36)
	var lift := smoothstep(PICKUP + 0.12, PICKUP + 0.59, seconds) - smoothstep(
		DEMO,
		OPEN - 0.12,
		seconds,
	)
	var gate_t := seconds - OPEN
	var flinch := _pulse(gate_t, 0, 0.09, 0.19)
	var hang := smoothstep(0, 0.10, gate_t) - smoothstep(0.51, 0.6, gate_t)
	var drop := _pulse(gate_t, 0.43, 0.56, 0.67)
	var tremor := smoothstep(0.40, 0.58, t) - smoothstep(0.46, 0.6, gate_t)
	var shake := amount * tremor * (1.0 + 0.4 * smoothstep(DEMO, OPEN, seconds))
	var radius := 1.0 - 0.14 * amount * (recoil - smoothstep(0.45, 0.6, gate_t))
	var stretch := 1.0 + amount * (0.31 * alarm + 0.54 * tug - 0.30 * flinch + 0.37 * drop)
	var width := radius / sqrt(stretch)
	var size := Vector3(width, radius * stretch, width)
	# 切镜时保留细颤，收住提起时的整球摆动。
	var settle := smoothstep(0.0, 0.18, absf(seconds - DEMO))
	var offset := Vector3(
		0.0045 * sin(t * 69.0) * shake * lerpf(0.22, 1.0, settle),
		0.0815 * (size.y - 1.0) + 0.28 * lift
		+ amount * (0.043 * alarm + 0.081 * hang + 0.038 * drop),
		-0.076 * (1.0 - recoil) * amount,
	)
	var sway := 1.0 - smoothstep(PICKUP + 0.39, DEMO - 0.06, seconds)
	offset.x += 0.019 * sin((seconds - PICKUP) * 12.0) * lift * amount * sway
	var tilt := 0.065 * sin(t * 61.0) * shake + amount * (0.17 * alarm - 0.14 * flinch)
	return Transform3D(Basis(Vector3.BACK, tilt) * Basis.from_scale(size), offset)


static func pickup_camera(anchor: Vector3, seconds: float) -> Dictionary:
	var lifted := smoothstep(PICKUP + 0.19, PICKUP + 0.66, seconds)
	var target := anchor + Vector3.UP * lerpf(0.068, 0.245, lifted)
	var approach := _pulse(seconds, PICKUP - 0.28, PICKUP + 0.14, PICKUP + 0.57)
	var eye := target + Vector3(0, lerpf(0.21, 0.09, lifted), -0.53 + 0.097 * approach)
	return { "transform": Transform3D(Basis.looking_at(target - eye), eye), "fov": 48.0 }


static func _pulse(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start, peak, t) - smoothstep(peak, end, t)


static func _jump(t: float, start: float, end: float) -> float:
	var x := clampf(inverse_lerp(start, end, t), 0.0, 1.0)
	return 4.0 * x * (1.0 - x)


# 在原试镜的轨道弧长关键点之间推进。球弹起时机位仍贴着跑道。
static func _rail(frame: float) -> Vector3:
	const KEYS := [
		Vector2(35, 0.0),
		Vector2(48, 0.375),
		Vector2(53, 0.935),
		Vector2(60, 1.805),
		Vector2(65, 2.38),
		Vector2(72, 2.68),
		Vector2(80, 2.865),
		Vector2(89, 3.375),
		Vector2(98, 4.14),
		Vector2(108, 4.96),
		Vector2(123, 5.6),
	]
	var s := 0.0
	for i: int in range(1, KEYS.size()):
		var a: Vector2 = KEYS[i - 1]
		var b: Vector2 = KEYS[i]
		s = lerpf(a.y, b.y, clampf(inverse_lerp(a.x, b.x, frame), 0.0, 1.0))
		if frame <= b.x:
			break
	var rail := DuelTrack.frame(s)
	rail.origin.x = DuelTrack.CENTERS[0]
	return rail * Vector3(0, 0.115, 0)


static func _span(shot: Dictionary, point: Vector3) -> float:
	var view: Transform3D = shot.transform
	return (view.origin - point).dot(view.basis.z) * tan(deg_to_rad(shot.fov * 0.5))


func _init() -> void:
	var trace: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TRACE))
	assert(trace.ids == IDS and trace.fps == DuelRace.HZ and trace.frames.size() == 460)
	for pair: Array in trace.frames:
		var poses: Array[Transform3D] = []
		for p: Array in pair:
			var q := Quaternion(p[3], p[4], p[5], p[6]).normalized()
			poses.append(Transform3D(Basis(q), Vector3(p[0], p[1], p[2])))
		_samples.append(poses)
	var last: Array = trace.frames.back()
	result = DuelTrack.measure_round(1, IDS[0], IDS[1], last[0][7], last[1][7], false, false)


func actor(seconds: float, reduced: bool) -> Transform3D:
	var frame := frame_at(seconds)
	var body := pose(frame, 0)
	if seconds < FALL + 0.08:
		return body * reaction(seconds, reduced)
	if frame < WIN or result.winner != DuelTrack.Side.PLAYER:
		return body
	# 原始停点、旋转和读数保持在轨迹中。压扁和弹跳只叠加在显示模型上。
	var t := seconds - VICTORY
	var amount := 0.28 if reduced else 1.0
	var jump := 0.40 * _jump(t, 0.35, 0.72) + 0.21 * _jump(t, 0.76, 1.03)
	var squash := 0.38 * _pulse(t, 0.21, 0.31, 0.4) + 0.30 * _pulse(t, 0.68, 0.74, 0.81)
	squash += 0.16 * _pulse(t, 1.0, 1.06, 1.18)
	var height_scale := 1.0 + amount * (0.15 * _pulse(t, 0.12, 0.21, 0.3) - squash)
	var width := 1.0 / sqrt(height_scale)
	body.basis = Basis.from_scale(Vector3(width, height_scale, width)) * body.basis
	body.origin.y += jump * amount + 0.0815 * (height_scale - 1.0)
	return body


func pose(frame: float, lane: int) -> Transform3D:
	var step := step_at(frame)
	var start: Transform3D = _samples[floori(step)][lane]
	return start.interpolate_with(_samples[ceili(step)][lane], step - floorf(step))


func camera_at(frame: float, aspect: float, reduced: bool) -> Dictionary:
	var ball := pose(frame, 0).origin
	if frame <= PULL:
		return _chase(frame, ball, reduced)
	var soap := pose(frame, 1).origin
	var wide := _finish(frame, aspect, ball, soap, reduced)
	if frame >= 118.0:
		return wide
	var close := _chase(frame, ball, reduced)
	var pull := smoothstep(PULL, 118.0, frame)
	var start: Transform3D = close.transform
	var view := start.interpolate_with(wide.transform, pull)
	var from_target := start.origin - start.basis.z * start.origin.distance_to(ball)
	var aim := from_target.lerp((ball + soap) * 0.5, pull)
	view.basis = Basis.looking_at(aim - view.origin)
	var fov := lerpf(close.fov, wide.fov, pull)
	# 把前后镜头在球心平面的可见高度插值，避免变焦和退镜互相抵消。
	var span := lerpf(_span(close, ball), _span(wide, ball), pull)
	var depth := (view.origin - ball).dot(view.basis.z)
	view.origin += view.basis.z * (span / tan(deg_to_rad(fov * 0.5)) - depth)
	return { "transform": view, "fov": fov }


func _chase(frame: float, ball: Vector3, reduced: bool) -> Dictionary:
	var push := smoothstep(16.0, 24.0, frame)
	var pitch := deg_to_rad(33.0 - 20.0 * push)
	var eye := ball + Vector3(0, sin(pitch), -cos(pitch)) * (0.90 - 0.19 * push)
	var target := ball + Vector3.UP * (0.05 + 0.06 * push)
	var fov := 51.0 - 5.0 * push
	if reduced:
		# 正侧面与球保持同一前进距离，避免从起跑台背后穿过弧面。
		eye = ball + REDUCED_EYE
		target = ball
		fov = 48.0
	elif frame >= RELEASE:
		return _dive(frame, ball, eye, target)
	eye = target + (eye - target) * distance + Vector3.UP * height
	var close := Transform3D(Basis.looking_at(target - eye), eye)
	if frame < GATE:
		var pickup := pickup_camera(ball, DEMO)
		var reveal := smoothstep(FIRST, GATE, frame)
		var from_pose: Transform3D = pickup.transform
		close = from_pose.interpolate_with(close, reveal)
		var start_target := ball + Vector3.UP * 0.245
		var reach := lerpf(
			from_pose.origin.distance_to(start_target),
			eye.distance_to(target),
			reveal,
		)
		close.origin = start_target.lerp(target, reveal) + close.basis.z * reach
		fov = lerpf(pickup.fov, fov, reveal)
	return { "transform": close, "fov": fov + fov_offset }


func _dive(frame: float, ball: Vector3, eye: Vector3, target: Vector3) -> Dictionary:
	# 轨道决定俯仰，球心的投影深度独立控制景别。弹起时只抬起视线。
	var rail := _rail(frame)
	var slope := atan2(rail.y - ball.y, ball.z - rail.z)
	var pitch := deg_to_rad(13.0 + 68.0 * smoothstep(28, 42, frame))
	pitch = lerpf(pitch, slope, smoothstep(35, 51, frame))
	var start := (eye - ball).dot((eye - target).normalized())
	var depth := lerpf(start, 0.85, smoothstep(RELEASE, 103.0, frame))
	var bias := -acos(clampf(start / eye.distance_to(ball), 0.0, 1.0))
	bias *= 1.0 - smoothstep(40, 68, frame)
	# 第一次高弹时镜头留在坡底。让球升到上半幅，给落点和黄板留出字幕以上的空间。
	bias += deg_to_rad(34.0 * _pulse(frame, 62, 78, 92) + 12.0 * _pulse(frame, 89, 95, 106))
	var boom := depth / cos(bias)
	# 镜头退至弧面附近时，由相机轨道圆和跟随半径的交点限制最低仰角。
	var center := Vector3(ball.x, DuelTrack.RADIUS - DuelTrack.DROP, DuelTrack.FLAT_Z)
	var radial := center - ball
	var r := radial.length()
	var limit := DuelTrack.RADIUS - 0.10
	var minimum := atan2(radial.z, radial.y) + asin(
		clampf((r * r + boom * boom - limit * limit) / (2.0 * r * boom), -1.0, 1.0)
	)
	pitch = maxf(pitch, minimum * smoothstep(28, 36, frame))
	var pos := ball + Vector3(0, sin(pitch), -cos(pitch)) * boom * distance
	pos.y += height + maxf(0.0, ball.y - pos.y) * follow
	var axis := Basis.looking_at(ball - pos) * Basis(Vector3.RIGHT, -bias)
	var fov := 46.0 + 31.0 * smoothstep(26, 47, frame) + 20.0 * smoothstep(58, 74, frame)
	return { "transform": Transform3D(axis, pos), "fov": fov + fov_offset }


func _finish(
	frame: float,
	aspect: float,
	ball: Vector3,
	soap: Vector3,
	reduced: bool,
) -> Dictionary:
	var side := smoothstep(TURN, RULER, frame)
	var solo := 0.0 if reduced else smoothstep(WIN, SOLO, frame)
	var yaw := deg_to_rad(90.0 if reduced else lerpf(57.0, 90.0, side))
	var approach := rad_to_deg(REDUCED_EYE.angle_to(Vector3.LEFT)) if reduced else 48.0
	var tilt := deg_to_rad(lerpf(approach, 19.0, side) - 6.0 * solo)
	var right := Vector3(-cos(yaw), 0, sin(yaw))
	var back := Vector3(-sin(yaw) * cos(tilt), sin(tilt), -cos(yaw) * cos(tilt))
	var axes := Basis(right, back.cross(right), back)
	var width := lerpf(2.40, 2.65, smoothstep(PULL, STOP, frame))
	width = lerpf(width, 1.92, side)
	var fov := lerpf(48.0 if reduced else 55.0, 22.0, side)
	var focus := (ball + soap) * 0.5
	if solo > 0:
		# 按投影尺寸推进，避免前半程几乎不动、末尾突然放大。
		var start_width := width
		width = 1.0 / lerpf(1.0 / start_width, 1.0 / 0.43, solo)
		var pan := 1.0 - (1.0 - solo) * width / start_width
		focus = focus.lerp(ball + Vector3.UP * 0.17, pan)
		fov = lerpf(fov, 39.0, solo)
	var depth := width / (2.0 * minf(aspect, 0.62) * tan(deg_to_rad(fov * 0.5)))
	# 双轨同框时以玩家球的深度定景，追过肥皂不会反向改变景别。
	depth += (ball - focus).dot(back) * (1.0 - side)
	return { "transform": Transform3D(axes, focus + back * depth), "fov": fov }
