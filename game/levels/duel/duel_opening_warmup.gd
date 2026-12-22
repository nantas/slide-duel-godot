class_name DuelOpeningWarmup
extends Node3D

# 桌面中心为原点，+Z 朝观众。轨迹由 tools/sample_duel_opening_warmup.gd 离线生成。
const MOTION: Animation = preload("res://levels/duel/duel_opening_motion.tres")
const DURATION := DuelOpeningFilm.DEMO - DuelOpeningFilm.WARMUP
const PENGUIN_START := 0.95
const PLUNGER_START := 1.75
const SOAP_START := 2.40
const STAPLER_START := 2.90
const BALL_START := 3.30
const ARM_PARTS := ["arm_upper", "arm_lower", "channel", "jaw_core", "jaw_left", "jaw_right"]
const PIG_HOME := Vector3(-0.195, 0.0975, 0.12)
const PENGUIN_HOME := Vector3(0.195, 0, 0.12)
const PLUNGER_HOME := Vector3(0.36, 0.058, -0.22)
const BALL_HOME := Vector3(0, 0.0816, 0.27)
const WIDE_EYE := Vector3(0, 1.47, 1.58)
const WIDE_TARGET := Vector3(0, 0.10, 0)
const WIDE_FOV := 56.0

var _pig: Node3D
var _penguin: Node3D
var _stapler: Node3D
var _soap: Node3D
var _plunger: Node3D
var _ball: Node3D
var _arm: Array[Node3D] = []
var _shadows: Dictionary[Node3D, MeshInstance3D] = { }


static func _beat(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start, peak, t) - smoothstep(peak, end, t)


func _ready() -> void:
	_pig = _model("piggy_bank")
	_penguin = _model("penguin_tumbler")
	_stapler = _model("stapler")
	_soap = _model("soap")
	_plunger = _model("plunger")
	_ball = _model("rubber_ball")
	_stapler.position = Vector3(0, 0.056, -0.2)
	_stapler.rotation.y = 1.33
	for part: String in ARM_PARTS:
		_arm.append(_stapler.get_node(NodePath(part)) as Node3D)
	pose_at(0.0, false)


func ball_center() -> Vector3:
	return _ball.global_position


func pose_at(seconds: float, reduced_motion: bool) -> void:
	var t := clampf(seconds, 0.0, DURATION)
	var amount := 0.4 if reduced_motion else 1.0
	_pose_pig(t, amount)
	_pose_penguin(t, amount)
	_pose_stapler(t, amount)
	_pose_plunger(t, amount)
	_pose_soap(t, amount)
	_ball.transform = DuelOpeningFilm.reaction(t + DuelOpeningFilm.WARMUP, reduced_motion)
	_ball.position += BALL_HOME
	var featured := _featured(t)
	for model: Node3D in _shadows:
		model.visible = (reduced_motion and t < BALL_START) or model == featured
		var point := Vector3(model.position.x + 0.015, 0.002, model.position.z + 0.012)
		var footprint: Vector3 = _shadows[model].get_meta("footprint")
		if model == _ball:
			footprint *= 1.0 - 1.9 * maxf(0, _ball.position.y - BALL_HOME.y)
		var yaw := model.rotation.y
		if model == _plunger:
			yaw = atan2(-model.basis.y.z, model.basis.y.x)
			footprint = Vector3(0.42, 1, 0.16)
		var flat := Basis(Vector3.UP, yaw) * Basis.from_scale(footprint)
		_shadows[model].transform = model.transform.affine_inverse() * Transform3D(flat, point)


func camera_at(seconds: float, reduced_motion: bool) -> Dictionary:
	var t := clampf(seconds, 0.0, DURATION)
	if t >= BALL_START:
		var view := DuelOpeningFilm.pickup_camera(to_global(BALL_HOME), t + DuelOpeningFilm.WARMUP)
		var pose: Transform3D = view.transform
		return { "eye": pose.origin, "target": pose.origin - pose.basis.z, "fov": view.fov }
	if reduced_motion:
		return _shot(WIDE_TARGET, WIDE_EYE - WIDE_TARGET, WIDE_FOV)
	if t < PENGUIN_START:
		var jab := _beat(t, 0.58, 0.73, 0.95)
		return _shot(PIG_HOME + Vector3.UP * 0.02, Vector3(0.04, 0.19, 0.73 - 0.03 * jab), 51.0)
	if t < PLUNGER_START:
		var sway := MOTION.position_track_interpolate(0, _penguin_time(t)).x
		var target := PENGUIN_HOME + Vector3(0.8 * sway, 0.12, 0)
		return _shot(target, Vector3(0, 0.15, 0.65), 51.0)
	if t < SOAP_START:
		var target := PLUNGER_HOME + Vector3(0, 0.035, _plunger_travel(t) * 0.65)
		return _shot(target, Vector3(-0.19, 0.48, 1.10), 48.0)
	if t < STAPLER_START:
		var target := Vector3(-0.34, 0.035, -0.17) + _soap_travel(t) * 0.78
		return _shot(target, Vector3(-0.11, 0.31, 0.44), 49.0)
	var push := smoothstep(STAPLER_START, BALL_START, t)
	return _shot(Vector3(0, 0.10, -0.2), Vector3(0, 0.16, 0.81 - 0.05 * push), 49.0)


func _featured(t: float) -> Node3D:
	if t < PENGUIN_START:
		return _pig
	if t < PLUNGER_START:
		return _penguin
	if t < SOAP_START:
		return _plunger
	if t < STAPLER_START:
		return _soap
	if t < BALL_START:
		return _stapler
	return _ball


func _shot(target: Vector3, offset: Vector3, fov: float) -> Dictionary:
	return { "eye": to_global(target + offset), "target": to_global(target), "fov": fov }


func _pose_pig(t: float, amount: float) -> void:
	var left := _beat(t, 0.02, 0.13, 0.25) * amount
	var right := _beat(t, 0.25, 0.35, 0.45) * amount
	var windup := _beat(t, 0.44, 0.58, 0.70) * amount
	var jab := _beat(t, 0.58, 0.73, 0.95) * amount
	var step := right - left
	var rotation_pose := Vector3(
		-0.035 + 0.22 * windup - 0.18 * jab,
		0.12 + 0.22 * step + 0.27 * windup - 0.13 * jab,
		-0.16 * step + 0.09 * windup - 0.06 * jab,
	)
	var stretch := 1.0 - 0.13 * windup + 0.06 * jab
	var width := 1.0 / sqrt(stretch)
	_pig.basis = Basis.from_euler(rotation_pose) * Basis.from_scale(Vector3(width, stretch, width))
	var lift := 0.052 * left + 0.035 * right + 0.025 * jab
	var support := 0.053 * absf(_pig.basis.x.y) + 0.05 * absf(_pig.basis.z.y)
	_pig.position = Vector3(
		PIG_HOME.x - 0.03 * left + 0.022 * right + 0.012 * jab,
		PIG_HOME.y * _pig.basis.y.y + maxf(support, lift),
		PIG_HOME.z - 0.044 * windup + 0.064 * jab,
	)


func _penguin_time(t: float) -> float:
	return clampf((t - PENGUIN_START) * 3.0, 0.0, MOTION.length)


func _pose_penguin(t: float, amount: float) -> void:
	var time := _penguin_time(t)
	var swing := MOTION.rotation_track_interpolate(1, time)
	_penguin.basis = Basis(Quaternion.IDENTITY.slerp(swing, amount))
	var rest := MOTION.position_track_interpolate(0, 0.0)
	_penguin.position = PENGUIN_HOME + rest.lerp(MOTION.position_track_interpolate(0, time), amount)


func _plunger_travel(t: float) -> float:
	return 0.156 * smoothstep(2.08, SOAP_START, t)


func _pose_plunger(t: float, amount: float) -> void:
	var lift := _beat(t, 1.77, 1.96, 2.08) * amount
	var travel := _plunger_travel(t) * amount
	var roll := -1.6 + smoothstep(1.77, 2.08, t) * amount + travel / 0.095
	# 大端沿吸盘外圈滚动，细端走得稍慢，前进时略向柄尾转弯。
	var yaw := 0.24 * travel / 0.156
	var across := Basis(Vector3.BACK, DuelVisuals.PLUNGER_SIDE)
	_plunger.basis = Basis(Vector3.UP, yaw) * across * Basis(Vector3.UP, roll)
	_plunger.position = PLUNGER_HOME + Vector3(travel * yaw * 0.5, 0.092 * lift, travel)


func _soap_travel(t: float) -> Vector3:
	var rush := smoothstep(SOAP_START, 2.68, t)
	var skid := smoothstep(2.58, 2.82, t)
	return Vector3(-0.04 * skid, 0, 0.13 * rush - 0.012 * skid)


func _pose_soap(t: float, amount: float) -> void:
	_soap.position = Vector3(-0.34, 0.035, -0.17) + _soap_travel(t) * amount
	var turn := 1.46 * smoothstep(2.54, 2.76, t) - 0.16 * smoothstep(2.76, 2.89, t)
	_soap.rotation.y = -1.24 + turn * amount


func _pose_stapler(t: float, amount: float) -> void:
	var time := maxf(0.0, t - STAPLER_START) * (34.0 / 24.0)
	var angle: float = MOTION.value_track_interpolate(2, time)
	var pin: Vector3 = MOTION.get_meta("hinge_pin")
	var rotation_pose := Basis(Vector3.RIGHT, angle * amount)
	var frame := Transform3D(rotation_pose, pin - rotation_pose * pin)
	for part: Node3D in _arm:
		part.transform = frame


func _model(id: String) -> Node3D:
	var item := DuelItems.get_item(id)
	var model := DuelItemModel.create(item)
	model.name = id.to_pascal_case()
	DuelVisuals.shade_model(model, id)
	add_child(model)
	var shadow := DuelVisuals.contact_shadow(1.12)
	shadow.set_meta("footprint", Vector3(item.dimensions.x, 1.0, item.dimensions.z))
	model.add_child(shadow)
	_shadows[model] = shadow
	return model
