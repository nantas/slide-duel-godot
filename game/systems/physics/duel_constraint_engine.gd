class_name DuelConstraintEngine
extends RefCounted

const SOLVER_VERSION := 1
const PGS_ITERATIONS := 8

var _host: Node3D
var _body_by_id: Dictionary = { }
var _part_ids: Array[String] = []
var _specs: Array[DuelConstraintSpec] = []
var _bridges: Dictionary = { }
var _views: Array[ConstraintView] = []
var _solver := DuelConstraintSolver.new()
var _ledger := _CollisionPairLedger.new()
var _enabled := true
var _events: Array[Dictionary] = []


func configure(
	host: Node3D,
	specs: Array[DuelConstraintSpec],
	body_by_id: Dictionary,
	motor_settle_policy: String = "coast_on_wrap",
) -> String:
	clear()
	_host = host
	_body_by_id = body_by_id.duplicate()
	_part_ids.clear()
	for key: Variant in body_by_id.keys():
		_part_ids.append(str(key))
	_part_ids.sort()
	var error := DuelConstraintSpec.validate_constraints(specs, _part_ids)
	if not error.is_empty():
		return error
	_specs = specs.duplicate()
	for spec: DuelConstraintSpec in _specs:
		var a := body_by_id.get(spec.part_a) as RigidBody3D
		var b := body_by_id.get(spec.part_b) as RigidBody3D
		if a == null or b == null:
			clear()
			return "%s: 约束端点不存在" % spec.id
		if spec.kind != "no_collision":
			var view := ConstraintView.new()
			view.id = spec.id
			view.kind = spec.kind
			view.parent_id = spec.part_a
			view.child_id = spec.part_b
			view.enabled = spec.enabled
			view.visual = spec.visual.duplicate(true)
			_views.append(view)
		if not spec.enabled:
			continue
		var ai := _part_ids.find(spec.part_a)
		var bi := _part_ids.find(spec.part_b)
		if spec.exclude_collision or spec.kind == "no_collision":
			_ledger.acquire(ai, bi, a, b)
		if spec.kind == "no_collision":
			continue
		var bridge := DuelJointBridge.new()
		var joint := bridge.bind(host, spec, a, b)
		if joint != null:
			if joint is Generic6DOFJoint3D:
				bridge.configure_generic(joint as Generic6DOFJoint3D, spec)
			_bridges[spec.id] = bridge
	_ledger.reassert_all()
	_solver.configure(_specs, _part_ids, _body_by_id, motor_settle_policy)
	_sync_views()
	return ""


func set_enabled(constraint_id: String, enabled: bool) -> bool:
	for spec: DuelConstraintSpec in _specs:
		if spec.id != constraint_id:
			continue
		if spec.enabled == enabled:
			return true
		var ai := _part_ids.find(spec.part_a)
		var bi := _part_ids.find(spec.part_b)
		var a := _body_by_id.get(spec.part_a) as RigidBody3D
		var b := _body_by_id.get(spec.part_b) as RigidBody3D
		if a == null or b == null:
			return false
		if spec.exclude_collision or spec.kind == "no_collision":
			if enabled:
				_ledger.acquire(ai, bi, a, b)
			else:
				_ledger.release(ai, bi)
		if not enabled and _bridges.has(spec.id):
			_bridges[spec.id].release()
			_bridges.erase(spec.id)
		elif enabled and not _bridges.has(spec.id) and spec.kind != "no_collision":
			var bridge := DuelJointBridge.new()
			var joint := bridge.bind(_host, spec, a, b)
			if joint != null:
				if joint is Generic6DOFJoint3D:
					bridge.configure_generic(joint as Generic6DOFJoint3D, spec)
				_bridges[spec.id] = bridge
		_ledger.reassert_all()
		spec.enabled = enabled
		if enabled and spec.kind == "weld":
			_solver.capture_weld_reference(spec.id)
		_solver.refresh_views()
		_sync_views()
		return true
	return false


func pre_step(dt: float, wrapping_up := false) -> void:
	if not _enabled:
		return
	_solver.pre_step(dt, wrapping_up)
	for id: String in _bridges:
		var command := _solver.actuator_commands(id)
		_bridges[id].sync_actuators(
			float(command.get("lin_vel", 0.0)),
			float(command.get("lin_target", 0.0)),
			float(command.get("ang_vel", 0.0)),
			float(command.get("ang_target", 0.0)),
		)
	_sync_views()


func post_step(dt: float) -> void:
	if not _enabled:
		return
	_solver.post_step(dt)
	_events.append_array(_solver.drain_events())
	_sync_views()


func set_enabled_engine(enabled: bool) -> void:
	_enabled = enabled


func settle_metrics() -> Dictionary:
	return _solver.settle_metrics()


func views() -> Array[ConstraintView]:
	return _views


func joint_nodes() -> Array[Joint3D]:
	var result: Array[Joint3D] = []
	for bridge: DuelJointBridge in _bridges.values():
		var joint := bridge.joint()
		if joint != null:
			result.append(joint)
	return result


func drain_events() -> Array[Dictionary]:
	var result := _events.duplicate()
	_events.clear()
	return result


func freeze_lane() -> void:
	for body: RigidBody3D in _body_by_id.values():
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO


func snapshot() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for view: ConstraintView in _views:
		result.append(
			{
				"id": view.id,
				"kind": view.kind,
				"enabled": view.enabled,
				"frame_a_world": view.frame_a_world,
				"frame_b_world": view.frame_b_world,
				"anchor_a_world": view.anchor_a_world,
				"anchor_b_world": view.anchor_b_world,
				"length": view.length,
				"current_length": view.current_length,
				"distance": view.distance,
				"angle": view.angle,
				"stretch": view.stretch,
				"visual": view.visual,
			}
		)
	return result


func clear() -> void:
	_ledger.clear()
	for bridge: DuelJointBridge in _bridges.values():
		bridge.release()
	_bridges.clear()
	_specs.clear()
	_views.clear()
	_events.clear()
	_body_by_id.clear()
	_part_ids.clear()
	_solver = DuelConstraintSolver.new()


func detach() -> void:
	clear()


func _sync_views() -> void:
	var solver_views := _solver.views()
	for view: ConstraintView in _views:
		for solver_view: DuelConstraintSolver.SolverView in solver_views:
			if solver_view.id != view.id:
				continue
			view.enabled = solver_view.enabled
			view.frame_a_world = solver_view.frame_a_world
			view.frame_b_world = solver_view.frame_b_world
			view.anchor_a_world = solver_view.anchor_a_world
			view.anchor_b_world = solver_view.anchor_b_world
			view.length = solver_view.length
			view.current_length = solver_view.current_length
			view.distance = solver_view.distance
			view.angle = solver_view.angle
			view.stretch = solver_view.stretch


class ConstraintView extends RefCounted:
	var id := ""
	var kind := ""
	var enabled := true
	var parent_id := ""
	var child_id := ""
	var frame_a_world := Transform3D.IDENTITY
	var frame_b_world := Transform3D.IDENTITY
	var anchor_a_world := Vector3.ZERO
	var anchor_b_world := Vector3.ZERO
	var length := 0.0
	var current_length := 0.0
	var distance := 0.0
	var angle := 0.0
	var stretch := 0.0
	var visual: Dictionary = { }


class _CollisionPairLedger extends RefCounted:
	var _counts: Dictionary = { }
	var _bodies: Dictionary = { }


	func acquire(index_a: int, index_b: int, body_a: RigidBody3D, body_b: RigidBody3D) -> void:
		var key := Vector2i(mini(index_a, index_b), maxi(index_a, index_b))
		_bodies[key] = [body_a, body_b]
		var count := int(_counts.get(key, 0))
		if count == 0:
			body_a.add_collision_exception_with(body_b)
		_counts[key] = count + 1


	func release(index_a: int, index_b: int) -> void:
		var key := Vector2i(mini(index_a, index_b), maxi(index_a, index_b))
		var count := int(_counts.get(key, 0))
		if count <= 1:
			var pair: Array = _bodies.get(key, [])
			if pair.size() == 2 and is_instance_valid(pair[0]) and is_instance_valid(pair[1]):
				pair[0].remove_collision_exception_with(pair[1])
			_counts.erase(key)
			_bodies.erase(key)
		else:
			_counts[key] = count - 1


	func reassert_all() -> void:
		for key: Vector2i in _counts:
			if int(_counts[key]) <= 0:
				continue
			var pair: Array = _bodies.get(key, [])
			if pair.size() == 2 and is_instance_valid(pair[0]) and is_instance_valid(pair[1]):
				pair[0].add_collision_exception_with(pair[1])


	func clear() -> void:
		for pair: Array in _bodies.values():
			if pair.size() == 2 and is_instance_valid(pair[0]) and is_instance_valid(pair[1]):
				pair[0].remove_collision_exception_with(pair[1])
		_counts.clear()
		_bodies.clear()
