class_name DuelMembrane
extends RefCounted

# 原型 tuning.ts 的终端下落速度和软膜升力系数，仅在赛道启用。
const MATERIALS := { "latex_balloon": Vector2(5.762, 0.664) }

var _terminal: float
var _lift: float
var _gravity_scale: float
var _incoming := Vector3.ZERO
var _airborne := false
var _cooldown := 0


func _init(material: String, body: RigidBody3D) -> void:
	var params: Vector2 = MATERIALS[material]
	_terminal = params.x
	_lift = params.y * body.physics_material_override.bounce
	_gravity_scale = body.gravity_scale


# 解析积分 du/dt = g (1 - (u / terminal)^2)，把向下的增量交给 Jolt 重力。
func before_step(body: RigidBody3D, velocity: Vector3, dt: float, wrapping: bool) -> Vector3:
	body.gravity_scale = _gravity_scale
	if not wrapping and velocity.y <= 0.0:
		var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
		var delta := gravity * _gravity_scale * dt
		var t := tanh(delta / _terminal)
		var speed := -velocity.y
		var target := _terminal * (speed + _terminal * t) / (_terminal + speed * t)
		body.gravity_scale *= clampf((target - speed) / delta, 0.0, 1.0)
		velocity.y = -minf(speed, target)
	_incoming = velocity
	return velocity


func after_step(
	post: Vector3,
	normal: Vector3,
	gap: float,
	impact: bool,
	wrapping: bool,
) -> Vector3:
	if wrapping:
		return post
	_cooldown = maxi(0, _cooldown - 1)
	if gap > 0.03:
		_airborne = true
	var incoming := _incoming.dot(normal)
	if (
		not _airborne or gap > 0.015 or not impact
		or incoming >= 0.0 or post.dot(normal) - incoming <= 0.04
	):
		return post
	_airborne = false
	var speed := _incoming.length()
	if _cooldown > 0 or speed <= 0.35:
		return post
	_cooldown = 7
	var lift := normal.lerp(Vector3.UP, 0.278).normalized() * speed * _lift
	post.y = maxf(post.y, lift.y)
	if absf(post.z) < lift.z:
		post.z = lift.z
	return post.limit_length(speed * 0.98)
