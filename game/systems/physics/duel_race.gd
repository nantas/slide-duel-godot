class_name DuelRace
extends Node3D

signal contact(lane: int, item_id: String, speed: float)
signal wall_bounce(lane: int)
signal motion(lane: int, item_id: String, speed: float)
signal lane_settled(lane: int)
signal sampled(step: int, lanes: Array[Dictionary])
signal anomaly_detected(diagnostic: Dictionary)
signal finished(record: Dictionary)
signal constraint_event(lane: int, item_id: String, event: Dictionary)

enum State {
	EMPTY,
	READY,
	QUEUED,
	RUNNING,
	FINISHED,
	ABORTED,
}

const HZ := 60
const STEP := 1.0 / HZ
const QUIET_STEPS := 27
const QUIET_LINEAR := 0.12
const QUIET_ANGULAR := 0.5
const WRAP_STEP := 8 * HZ
const NO_JOINTS: Array[JointState] = []

var state := State.EMPTY
var steps := 0
var prepare_error := ""
var lane_catalogs: Array[Dictionary] = [{ }, { }]
var _run_id := 0
var _sample_world: World3D
var _sample_track: DuelTrack
var _sample_bodies: Array[DuelBody] = []
var _max_joint_stretch: Array[float] = [0.0, 0.0]
var _lanes: Array[LaneState] = []
var _latched: Array[Dictionary] = []
var _stops: Array[Stop] = []
var _record: Dictionary = { }
var _first_anomaly: Dictionary = { }

@onready var track := DuelTrack.new(false)


static func fingerprint(snapshot: Dictionary = { }) -> String:
	var config: Array = [DuelPhysicsCatalog.env_fingerprint(snapshot)]
	for id: String in DuelItems.IDS:
		config.append(DuelPhysicsCatalog.item_fingerprint(id, snapshot))
	var mat_ids := DuelPhysicsCatalog.material_ids(false, snapshot)
	mat_ids.sort()
	for mat_id: String in mat_ids:
		config.append(DuelPhysicsCatalog.material_fingerprint(mat_id, snapshot))
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(config))
	return digest.finish().hex_encode()


## 仅为本次用到的样品追加签名，保留正式目录和历史单体记录的二进制格式。
static func sample_fingerprint(
	initial: Array,
	specs: Array[DuelAssembly.AssemblySpec] = [],
	snapshot: Dictionary = { },
) -> String:
	var resolved_snapshot := (
		snapshot if not snapshot.is_empty() else DuelPhysicsCatalog.active_snapshot()
	)
	var config := []
	for lane: int in initial.size():
		var id: String = initial[lane].get("item", "")
		var spec := (
			DuelAssembly.spec_for(DuelItems.get_item(id), resolved_snapshot)
			if specs.is_empty()
			else specs[lane]
		)
		if (
			id not in DuelItems.SAMPLE_IDS and spec.parts.size() <= 1
			and spec.constraints.is_empty() and not spec.has_non_default_policies()
		):
			continue
		config.append([id, spec.parts.size(), spec.joints.size()])
		if spec.has_non_default_policies():
			config.append(spec.canonical_policy_tuple())
		if not spec.constraints.is_empty():
			config.append(["constraints:v1", spec.constraints.size()])
			for constraint: DuelConstraintSpec in spec.constraints:
				config.append(constraint.canonical_fingerprint_tuple())
		for part: DuelAssembly.PartSpec in spec.parts:
			config.append(
				[
					part.id,
					part.local_transform,
					part.material_id,
					part.explicit_mass,
					part.gravity_scale,
					part.air_drag,
					part.membrane,
					part.center_of_mass,
					part.scoring_anchor,
					part.ccd,
					DuelPhysicsCatalog.material(part.material_id, resolved_snapshot),
				]
			)
			for shape: DuelItems.Collider in part.colliders:
				config.append(
					[
						shape.shape,
						shape.half_extents,
						shape.local_transform(),
						shape.border_radius,
						shape.mass_weight,
					]
				)
		for joint: DuelAssembly.JointSpec in spec.joints:
			config.append(
				[
					joint.id,
					joint.kind,
					joint.parent_id,
					joint.child_id,
					joint.local_transform,
					joint.use_anchors,
					joint.anchor_a,
					joint.anchor_b,
					joint.axis,
					joint.length,
					joint.limit_enabled,
					joint.lower_limit,
					joint.upper_limit,
					joint.exclude_nodes_from_collision,
				]
			)
	if config.is_empty():
		return ""
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(config))
	return digest.finish().hex_encode()


func _ready() -> void:
	add_child(track)
	# 每轨常驻同一个物理体，避免重建时 Jolt 改变接触求解顺序。
	_lanes = [LaneState.new(), LaneState.new()]
	for lane: int in 2:
		var body := _create_body(lane)
		_lanes[lane].primary_body = body
		_lanes[lane].bodies.append(body)
	# Jolt 按注册顺序求解。新增空气墙排在原有刚体之后，保持历史投放可复跑。
	track.close_track()


func _physics_process(_delta: float) -> void:
	# 信号监听器可在回调中立即清场并重开，此后旧轮不得再读写新轮数据。
	var run := _run_id
	if state == State.QUEUED:
		for lane: int in _stops.size():
			var launch: Dictionary = _record.initial[lane]
			var part_velocities: Dictionary = launch.get("part_velocities", { })
			var part_spins: Dictionary = launch.get("part_spins", { })
			for body: DuelBody in _lanes[lane].bodies:
				var pid := body.part_id()
				var velocity: Vector3 = part_velocities.get(pid, launch.velocity)
				if (
					_lanes[lane].bodies.size() > 1 and launch.spin != Vector3.ZERO
					and not part_velocities.has(pid)
				):
					var center := body.transform * body.center_of_mass
					velocity += launch.spin.cross(center - launch.transform.origin)
				var spin: Vector3 = part_spins.get(pid, launch.spin)
				body.launch(velocity, spin)
		state = State.RUNNING
		if _check_and_abort_anomalies():
			return
		_sample()
		if run == _run_id:
			for lane: int in _stops.size():
				_solve_ropes(lane)
				if _lanes[lane].constraint_engine != null:
					_lanes[lane].constraint_engine.pre_step(STEP, false)
		return
	if state != State.RUNNING:
		return
	steps += 1
	# 两轨先完成本步接触响应和全组判停，再一起采样。此时速度尚未施加下一步的阻力。
	var active: Array[int] = []
	for lane: int in _stops.size():
		var stop := _stops[lane]
		if stop.settled:
			continue
		active.append(lane)
		var any_wall := false
		for body: DuelBody in _lanes[lane].bodies:
			body.respond_to_deck(stop.wrapping_up)
			if body.hit_wall:
				any_wall = true
		if _lanes[lane].constraint_engine != null:
			_lanes[lane].constraint_engine.post_step(STEP)
		var linear_speeds := PackedFloat64Array()
		var angular_speeds := PackedFloat64Array()
		for body: DuelBody in _lanes[lane].bodies:
			linear_speeds.append(body.linear_velocity.length())
			angular_speeds.append(body.angular_velocity.length())
		var constraints_ready := true
		if _lanes[lane].constraint_engine != null:
			var metrics := _lanes[lane].constraint_engine.settle_metrics()
			constraints_ready = bool(metrics.get("ready", true))
		stop.advance_parts(linear_speeds, angular_speeds, constraints_ready)
		if any_wall and _record.wall_hit_steps[lane] == 0:
			_record.wall_hit_steps[lane] = steps
	if _check_and_abort_anomalies():
		return
	_sample()
	if run != _run_id:
		return
	var done := true
	for lane: int in active:
		var stop := _stops[lane]
		var item_id := _lane_item_id(lane)
		var max_impact := 0.0
		var max_speed := 0.0
		for body: DuelBody in _lanes[lane].bodies:
			max_impact = maxf(max_impact, body.impact_speed)
			max_speed = maxf(max_speed, body.linear_velocity.length())
		if max_impact > 0.0:
			contact.emit(lane, item_id, max_impact)
			if run != _run_id:
				return
		if _record.wall_hit_steps[lane] == steps:
			wall_bounce.emit(lane)
			if run != _run_id:
				return
		if _lanes[lane].constraint_engine != null:
			for event: Dictionary in _lanes[lane].constraint_engine.drain_events():
				constraint_event.emit(lane, item_id, event)
				if run != _run_id:
					return
		if stop.settled:
			for body: DuelBody in _lanes[lane].bodies:
				body.linear_velocity = Vector3.ZERO
				body.angular_velocity = Vector3.ZERO
				body.freeze = true
			_latched[lane] = _build_telemetry(lane)
			lane_settled.emit(lane)
			if run != _run_id:
				return
		else:
			done = false
			motion.emit(lane, item_id, max_speed)
			if run != _run_id:
				return
			for body: DuelBody in _lanes[lane].bodies:
				body.apply_resistance(stop.wrapping_up, STEP)
			_solve_ropes(lane)
			if _lanes[lane].constraint_engine != null:
				_lanes[lane].constraint_engine.pre_step(STEP, stop.wrapping_up)
	if done:
		state = State.FINISHED
		_record["final"] = []
		_record["stop_steps"] = []
		_record["wrapped_up"] = []
		for lane: int in _stops.size():
			_record.final.append(telemetry(lane))
			_record.stop_steps.append(_stops[lane].elapsed)
			_record.wrapped_up.append(_stops[lane].wrapping_up)
		finished.emit(_record.duplicate(true))


func _exit_tree() -> void:
	# 子节点先退出场景树，刚体此时已经脱离物理空间。
	_sample_world = null


func clear() -> void:
	_run_id += 1
	prepare_error = ""
	for lane: int in _lanes.size():
		if _lanes[lane].constraint_engine != null:
			_lanes[lane].constraint_engine.clear()
			_lanes[lane].constraint_engine = null
		for link: MountedJoint in _lanes[lane].links:
			link.detach()
		_lanes[lane].links.clear()
		_lanes[lane].joint_states = NO_JOINTS
		_max_joint_stretch[lane] = 0.0
	# 严格先断开并移除全部 Joint3D，再释放额外 DuelBody，最后重置常驻主刚体。
	for lane_joints_list: Array[Joint3D] in _lanes.map(
		func(lane: LaneState) -> Array[Joint3D]:
			return lane.joints,
	):
		for joint: Joint3D in lane_joints_list:
			if is_instance_valid(joint):
				joint.node_a = NodePath()
				joint.node_b = NodePath()
				if joint.get_parent() == self:
					remove_child(joint)
				joint.queue_free()
	for lane_extras: Array[DuelBody] in _lanes.map(
		func(lane: LaneState) -> Array[DuelBody]:
			return lane.extra_bodies,
	):
		for extra: DuelBody in lane_extras:
			if is_instance_valid(extra):
				extra.clear()
				if extra.get_parent() == self:
					remove_child(extra)
				extra.queue_free()
	for lane: LaneState in _lanes:
		lane.extra_bodies.clear()
		lane.joints.clear()
		lane.scoring_policy = "leading_part"
		lane.scoring_part_id = ""
	if _sample_world != null:
		for body: DuelBody in _sample_bodies:
			body.clear()
			remove_child(body)
			body.queue_free()
		_sample_bodies.clear()
		remove_child(_sample_track)
		_sample_track.queue_free()
		_sample_track = null
		_sample_world = null
	else:
		for lane: LaneState in _lanes:
			for body: DuelBody in lane.bodies:
				body.clear()
	for lane: LaneState in _lanes:
		if lane.primary_body != null:
			lane.bodies = [lane.primary_body]
	_latched.clear()
	_stops.clear()
	_record = { }
	_first_anomaly = { }
	lane_catalogs = [{ }, { }]
	if is_instance_valid(track):
		track.apply_surfaces(DuelPhysicsCatalog.active_snapshot())
	steps = 0
	state = State.EMPTY


func prepare(match_seed: int, attempt: int, placement: Dictionary) -> bool:
	if state != State.EMPTY or placement.is_empty():
		return false
	var player := DuelItems.Fixture.new("player")
	player.quaternion = placement.player_orientation
	return prepare_pair(
		match_seed,
		attempt,
		placement.player_item,
		player,
		placement.ai_item,
		placement.ai_fixture_id,
	)


func prepare_pair(
	match_seed: int,
	attempt: int,
	player_id: String,
	player: DuelItems.Fixture,
	ai_id: String,
	ai_fixture_id: String,
) -> bool:
	var ai := DuelItems.race_fixture(ai_id, ai_fixture_id)
	if state != State.EMPTY or ai == null or not ai.validated:
		return false
	if DuelItems.get_item(player_id) == null or not _valid_pose(player):
		return false
	var initial := [_launch(player_id, 0, player), _launch(ai_id, 1, ai)]
	_load(match_seed, attempt, initial)
	_record["confirmed_orientation"] = player.quaternion
	_record["pose_source"] = "tabletop" if player.id == "player" else "fixture"
	return true


func prepare_baseline(player_id: String, opponent_id: String) -> bool:
	var player := DuelItems.baseline_fixture(player_id)
	var opponent := DuelItems.baseline_fixture(opponent_id)
	if state != State.EMPTY or player == null or opponent == null:
		return false
	_load(0, 1, [_launch(player_id, 0, player), _launch(opponent_id, 1, opponent)])
	_record["pose_source"] = "baseline_fixture"
	return true


func prepare_single(id: String, pose: DuelItems.Fixture) -> bool:
	if state != State.EMPTY or DuelItems.get_item(id) == null or not _valid_pose(pose):
		return false
	_load(0, 1, [_launch(id, 0, pose)])
	_record["pose_source"] = "single"
	return true


func set_lane_catalogs(left: Dictionary, right: Dictionary) -> void:
	lane_catalogs = [
		left.duplicate(true) if not left.is_empty() else { },
		right.duplicate(true) if not right.is_empty() else { },
	]


func prepare_assemblies(
	specs: Array[DuelAssembly.AssemblySpec],
	launches: Array[Dictionary],
	pose_source: String = "synthetic",
	attempt: int = 1,
) -> bool:
	prepare_error = ""
	if (
		state != State.EMPTY or specs.is_empty()
		or specs.size() > 2 or specs.size() != launches.size()
	):
		return _reject("比赛未清空或装配与投放的轨道数量不匹配")
	for lane: int in specs.size():
		if not _valid_assembly_launch(specs[lane], launches[lane]):
			prepare_error = "轨道 %d，%s" % [lane, prepare_error]
			return false
	var initial: Array = []
	for launch: Dictionary in launches:
		initial.append(launch.duplicate(true))
	_record = {
		"seed": 0,
		"attempt": attempt,
		"initial": initial,
		"engine_version": Engine.get_version_info().string,
		"physics_hz": Engine.physics_ticks_per_second,
		"fingerprint": fingerprint(),
		"wall_hit_steps": [],
		"pose_source": pose_source,
	}
	_prepare_sample_space(initial, specs)
	track.apply_surfaces(DuelPhysicsCatalog.active_snapshot(), lane_catalogs)
	if _sample_track != null:
		_sample_track.apply_surfaces(DuelPhysicsCatalog.active_snapshot(), lane_catalogs)
	for lane: int in specs.size():
		_record.wall_hit_steps.append(0)
		_mount_assembly(lane, specs[lane], initial[lane])
		_stops.append(Stop.new())
		_latched.append({ })
	state = State.READY
	return true


func lane_bodies(lane: int) -> Array[DuelBody]:
	var result: Array[DuelBody] = []
	if lane >= 0 and lane < _lanes.size():
		for body: DuelBody in _lanes[lane].bodies:
			result.append(body)
	return result


func lane_joints(lane: int) -> Array[Joint3D]:
	var result: Array[Joint3D] = []
	if lane >= 0 and lane < _lanes.size():
		for joint: Joint3D in _lanes[lane].joints:
			result.append(joint)
		if _lanes[lane].constraint_engine != null:
			for joint: Joint3D in _lanes[lane].constraint_engine.joint_nodes():
				result.append(joint)
	return result


func lane_constraint_engine(lane: int) -> DuelConstraintEngine:
	if lane < 0 or lane >= _lanes.size():
		return null
	return _lanes[lane].constraint_engine


## 按规格顺序复用本轮只读视图，清场后须重新获取。
func lane_joint_states(lane: int) -> Array[JointState]:
	return _lanes[lane].joint_states if lane >= 0 and lane < _lanes.size() else NO_JOINTS


## 本轮实际采样的最大锚点超长量，单位为米。独立于回放遥测。
func max_joint_stretch(lane: int) -> float:
	return _max_joint_stretch[lane] if lane >= 0 and lane < _max_joint_stretch.size() else 0.0


func adjust(pose: DuelItems.Fixture) -> bool:
	if state != State.READY or _record.pose_source == "baseline_fixture" or not _valid_pose(pose):
		return false
	var initial := _launch(_lanes[0].bodies[0].item.id, 0, pose)
	_record.initial[0] = initial
	for body: DuelBody in _lanes[0].bodies:
		body.place(initial.transform)
	return true


func launch_record() -> Dictionary:
	return _record.duplicate(true)


func release() -> bool:
	if state != State.READY or Engine.physics_ticks_per_second != HZ:
		return false
	state = State.QUEUED
	return true


## 只读取已锁定的两侧初态，完全重新模拟，不回填旧落点。
func replay(record: Dictionary) -> bool:
	if state not in [State.EMPTY, State.FINISHED, State.ABORTED] or not _valid_record(record):
		return false
	clear()
	_load(record.seed, record.attempt, record.initial.duplicate(true))
	for key: String in ["match_id", "round_number", "confirmed_orientation", "pose_source"]:
		if record.has(key):
			_record[key] = record[key]
	return release()


func first_anomaly() -> Dictionary:
	return _first_anomaly.duplicate(true)


func telemetry(lane: int) -> Dictionary:
	if lane < _latched.size() and not _latched[lane].is_empty():
		return _latched[lane].duplicate(true)
	return _build_telemetry(lane)


func lane_body(lane: int, part_index: int = 0) -> DuelBody:
	if lane < 0 or lane >= _lanes.size():
		return null
	if part_index < 0 or part_index >= _lanes[lane].bodies.size():
		return null
	return _lanes[lane].bodies[part_index]


func _prepare_sample_space(initial: Array, specs: Array[DuelAssembly.AssemblySpec] = []) -> void:
	var signature := sample_fingerprint(initial, specs)
	if signature.is_empty():
		return
	_record["sample_fingerprint"] = signature
	# 桌面摆件和历轮临时刚体会改变 Jolt 的接触求解顺序。仅样品局使用独立空间。
	# World3D 首次取 space 时会激活它，渲染节点仍留在原视口。
	_sample_world = World3D.new()
	var source := get_world_3d().space
	for param: PhysicsServer3D.AreaParameter in [
		PhysicsServer3D.AREA_PARAM_GRAVITY,
		PhysicsServer3D.AREA_PARAM_GRAVITY_VECTOR,
		PhysicsServer3D.AREA_PARAM_GRAVITY_IS_POINT,
		PhysicsServer3D.AREA_PARAM_LINEAR_DAMP,
		PhysicsServer3D.AREA_PARAM_ANGULAR_DAMP,
	]:
		PhysicsServer3D.area_set_param(
			_sample_world.space,
			param,
			PhysicsServer3D.area_get_param(source, param),
		)
	# 常驻赛道和主刚体即便移回原空间也会换掉 Jolt 编号，影响下一局正式单体回放。
	_sample_track = DuelTrack.new()
	add_child(_sample_track)
	for body: StaticBody3D in _sample_track.get_children():
		PhysicsServer3D.body_set_space(body.get_rid(), _sample_world.space)
	for lane: int in 2:
		var body := _create_body(lane)
		_sample_bodies.append(body)
		_lanes[lane].bodies = [body]


func _create_body(lane: int) -> DuelBody:
	var course := _sample_track if _sample_world != null else track
	var body := DuelBody.new()
	body.freeze = true
	body.backstop = course.backstop_for_lane(lane)
	body.deck = course.decks[lane]
	add_child(body)
	if _sample_world != null:
		PhysicsServer3D.body_set_space(body.get_rid(), _sample_world.space)
	return body


func _check_and_abort_anomalies() -> bool:
	var snapshots: Array[Dictionary] = []
	var first_lane := -1
	for lane: int in _stops.size():
		var snap := telemetry(lane)
		snapshots.append(snap)
		if first_lane < 0 and snap.get("anomaly", false):
			first_lane = lane
	if first_lane < 0:
		return false
	# 首次异常即刻锁存并进入独立异常终止路径，绝不丢失过程异常或落入正常计分。
	for lane: int in _stops.size():
		for body: DuelBody in _lanes[lane].bodies:
			body.linear_velocity = Vector3.ZERO
			body.angular_velocity = Vector3.ZERO
			body.freeze = true
		_latched[lane] = snapshots[lane].duplicate(true)
	var failed_snap: Dictionary = snapshots[first_lane]
	var anomaly_parts: Array = failed_snap.get("anomaly_parts", [])
	var first_part: Dictionary = anomaly_parts[0] if not anomaly_parts.is_empty() else { }
	_first_anomaly = {
		"step": steps,
		"lane": first_lane,
		"part_id": str(first_part.get("part_id", "")),
		"reason": str(first_part.get("reason", "unknown")),
		"anchor_world": first_part.get("anchor_world", Vector3.ZERO),
		"anomaly_parts": anomaly_parts.duplicate(true),
		"lanes": snapshots.duplicate(true),
	}
	_record["anomaly"] = _first_anomaly.duplicate(true)
	_record["final"] = snapshots.duplicate(true)
	state = State.ABORTED
	anomaly_detected.emit(_first_anomaly.duplicate(true))
	return true


func _build_telemetry(lane: int) -> Dictionary:
	var bodies: Array = _lanes[lane].bodies
	var stop := _stops[lane]
	var total_contacts := 0
	var total_air_contacts := 0
	var max_impact := 0.0
	var any_wall := false
	var valid_part_count := 0
	var anomaly_parts: Array[Dictionary] = []
	var has_bounds := false
	var bounds_world := AABB()
	var has_leader := false
	var best_s := -INF
	var leader: Dictionary = { }
	var leading_part_id := ""
	var primary_raw: Dictionary = { }
	for index: int in bodies.size():
		var body: DuelBody = bodies[index]
		var raw := body.telemetry()
		if index == 0:
			primary_raw = raw
		total_contacts += raw.contacts
		total_air_contacts += raw.air_contacts
		max_impact = maxf(max_impact, raw.impact_speed)
		if raw.hit_wall:
			any_wall = true
		var pid := body.part_id()
		var finite: bool = (
			raw.transform.is_finite() and raw.anchor_world.is_finite()
			and raw.center_world.is_finite() and raw.velocity.is_finite()
			and raw.spin.is_finite() and is_finite(raw.s)
		)
		if not finite:
			anomaly_parts.append(
				{ "part_id": pid, "reason": "non_finite", "anchor_world": raw.anchor_world }
			)
			continue
		if not DuelTrack.contains_part(lane, raw.center_world, raw.anchor_world):
			anomaly_parts.append(
				{ "part_id": pid, "reason": "outside_enclosure", "anchor_world": raw.anchor_world }
			)
			continue
		valid_part_count += 1
		if not has_bounds:
			bounds_world = AABB(raw.anchor_world, Vector3.ZERO)
			has_bounds = true
		else:
			bounds_world = bounds_world.expand(raw.anchor_world)
		if not has_leader or raw.s > best_s:
			has_leader = true
			best_s = raw.s
			leader = raw
			leading_part_id = pid
	var chosen := leader if has_leader else primary_raw
	var score_s: float = chosen.s if has_leader else NAN
	if _lanes[lane].scoring_policy == "part" and not _lanes[lane].scoring_part_id.is_empty():
		var wanted := _lanes[lane].scoring_part_id
		for body: DuelBody in bodies:
			if body.part_id() == wanted:
				var part_raw := body.telemetry()
				var is_bad := anomaly_parts.any(
					func(entry: Dictionary) -> bool:
						return str(entry.get("part_id", "")) == wanted,
				)
				if not is_bad:
					chosen = part_raw
					leading_part_id = wanted
					score_s = part_raw.s
				break
	var telemetry := {
		"transform": chosen.transform,
		"anchor_world": chosen.anchor_world,
		"center_world": chosen.center_world,
		"impact_speed": max_impact,
		"s": score_s,
		"hit_wall": any_wall,
		"contacts": total_contacts,
		"air_contacts": total_air_contacts,
		"velocity": chosen.velocity,
		"spin": chosen.spin,
		"quiet": stop.quiet,
		"settled": stop.settled,
		"wrapping_up": stop.wrapping_up,
		"leading_part_id": leading_part_id,
		"bounds_world": bounds_world,
		"valid_part_count": valid_part_count,
		"anomaly": not anomaly_parts.is_empty() or valid_part_count == 0,
		"anomaly_parts": anomaly_parts,
	}
	if bodies.size() > 1 or _lanes[lane].constraint_engine != null:
		var parts: Array[Dictionary] = []
		for body: DuelBody in bodies:
			var part_entry := body.telemetry()
			part_entry["id"] = body.part_id()
			parts.append(part_entry)
		telemetry["parts"] = parts
	if _lanes[lane].constraint_engine != null:
		telemetry["constraints"] = _lanes[lane].constraint_engine.snapshot()
	return telemetry


func _lane_item_id(lane: int) -> String:
	if _record.has("initial") and lane < _record.initial.size():
		return str(_record.initial[lane].get("item", ""))
	if lane >= 0 and lane < _lanes.size() and not _lanes[lane].bodies.is_empty():
		return _lanes[lane].bodies[0].part_id()
	return ""


func _reject(reason: String) -> bool:
	prepare_error = reason
	return false


func _valid_assembly_launch(spec: DuelAssembly.AssemblySpec, launch: Dictionary) -> bool:
	if spec == null or spec.parts.is_empty() or launch.is_empty():
		return _reject("缺少部件或投放参数")
	if not launch.get("transform") is Transform3D or not launch.transform.is_finite():
		return _reject("投放变换无效")
	for key: String in ["velocity", "spin"]:
		if not launch.get(key) is Vector3 or not launch[key].is_finite():
			return _reject("投放参数 %s 无效" % key)
	var part_ids: Dictionary[String, int] = { }
	for part: DuelAssembly.PartSpec in spec.parts:
		if part == null or part.id.is_empty() or part_ids.has(part.id):
			return _reject("部件为空或部件标识重复")
		if (
			part.colliders.is_empty() or DuelAssembly.surface(part.material_id).is_empty()
			or not part.local_transform.is_finite() or not part.center_of_mass.is_finite()
		):
			return _reject("部件 %s 的碰撞体、材质或变换无效" % part.id)
		part_ids[part.id] = part_ids.size()
	if not spec.constraints.is_empty():
		var c_err := DuelConstraintSpec.validate_constraints(spec.constraints, part_ids.keys())
		if not c_err.is_empty():
			return _reject(c_err)
	for key: String in ["part_transforms", "part_velocities", "part_spins"]:
		if not launch.has(key):
			continue
		if not launch[key] is Dictionary:
			return _reject("部件参数 %s 必须是字典" % key)
		for pid: Variant in launch[key]:
			var value: Variant = launch[key][pid]
			var expected := TYPE_TRANSFORM3D if key == "part_transforms" else TYPE_VECTOR3
			if (
				(not pid is String and not pid is StringName) or not part_ids.has(str(pid))
				or typeof(value) != expected or not value.is_finite()
			):
				return _reject("部件参数 %s 无效" % key)
	var pairs: Dictionary[Vector2i, bool] = { }
	var joint_ids: Dictionary[String, bool] = { }
	for joint: DuelAssembly.JointSpec in spec.joints:
		if joint == null:
			return _reject("关节规格为空")
		var a: int = part_ids.get(joint.parent_id, -1)
		var b: int = part_ids.get(joint.child_id, -1)
		if a < 0 or b < 0 or a == b:
			return _reject("关节 %s 的端点缺失或相同" % joint.id)
		var pair := Vector2i(mini(a, b), maxi(a, b))
		if pairs.has(pair) or joint_ids.has(joint.id):
			return _reject("关节 %s 的端点组合或标识重复" % joint.id)
		pairs[pair] = true
		if not joint.id.is_empty():
			joint_ids[joint.id] = true
		var error := joint.validation_error()
		if not error.is_empty():
			return _reject("关节 %s，%s" % [joint.id, error])
	return true


func _mount_assembly(lane: int, spec: DuelAssembly.AssemblySpec, launch: Dictionary) -> void:
	var snap := _lane_snapshot(lane)
	var course := _sample_track if _sample_world != null else track
	var part_transforms: Dictionary = launch.get("part_transforms", { })
	var lane_list: Array[DuelBody] = []
	var body_by_id: Dictionary[String, DuelBody] = { }
	for index: int in spec.parts.size():
		var part := spec.parts[index]
		var body: DuelBody
		if index == 0:
			body = _lanes[lane].bodies[0]
		else:
			body = _create_body(lane)
			_lanes[lane].extra_bodies.append(body)
		body.backstop = course.backstop_for_lane(lane)
		body.assemble_part(part, part.ccd, false, snap)
		if part_transforms.has(part.id) and part_transforms[part.id] is Transform3D:
			body.transform = part_transforms[part.id]
			if body.is_inside_tree():
				body.force_update_transform()
		else:
			body.place(launch.transform)
		lane_list.append(body)
		body_by_id[part.id] = body
	_lanes[lane].bodies = lane_list
	_lanes[lane].scoring_policy = spec.scoring_policy
	_lanes[lane].scoring_part_id = spec.scoring_part_id
	var views: Array[JointState] = []
	for joint_spec: DuelAssembly.JointSpec in spec.joints:
		var a := body_by_id[joint_spec.parent_id]
		var b := body_by_id[joint_spec.child_id]
		var frame: Transform3D = launch.transform * joint_spec.local_transform
		if joint_spec.use_anchors:
			frame = a.transform * Transform3D(Basis.IDENTITY, joint_spec.anchor_a)
		var link := MountedJoint.new(joint_spec, a, b, frame.origin)
		_lanes[lane].links.append(link)
		views.append(JointState.new(link))
		if joint_spec.kind != "rope":
			_lanes[lane].joints.append(_create_joint(joint_spec, frame, a, b))
	if not spec.constraints.is_empty():
		_lanes[lane].constraint_engine = DuelConstraintEngine.new()
		var error := _lanes[lane].constraint_engine.configure(
			self,
			spec.constraints,
			body_by_id,
			spec.motor_settle_policy,
		)
		if not error.is_empty():
			prepare_error = error
			return
		for constraint_view: DuelConstraintEngine.ConstraintView in _lanes[lane] \
				.constraint_engine \
				.views():
			views.append(JointState.new(null, constraint_view))
	views.make_read_only()
	_lanes[lane].joint_states = views


func _create_joint(
	spec: DuelAssembly.JointSpec,
	frame: Transform3D,
	a: DuelBody,
	b: DuelBody,
) -> Joint3D:
	return DuelJointBridge.create_legacy_joint(self, spec, frame, a, b)


func _solve_ropes(lane: int) -> void:
	for link: MountedJoint in _lanes[lane].links:
		if link.kind == "rope":
			var gravity: Vector3 = ProjectSettings.get_setting(
				"physics/3d/default_gravity_vector",
				Vector3.DOWN,
			)
			gravity *= ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
			link.solve(gravity)


func _sample() -> void:
	var lanes: Array[Dictionary] = []
	for lane: int in _stops.size():
		for link: JointState in _lanes[lane].joint_states:
			_max_joint_stretch[lane] = maxf(_max_joint_stretch[lane], link.distance - link.length)
		lanes.append(telemetry(lane))
	sampled.emit(steps, lanes)


func _valid_pose(pose: DuelItems.Fixture) -> bool:
	return (
		pose != null and pose.quaternion.is_normalized() and pose.initial_angvel.is_finite()
		and pose.initial_angvel.length() <= 7.0 and pose.s_ratio >= 0.0 and pose.s_ratio <= 1.0
		and pose.lift_ratio >= 0.0 and pose.lift_ratio <= 1.0 and absf(pose.lateral_ratio) <= 1.0
	)


func _valid_record(record: Dictionary) -> bool:
	if not record.get("seed") is int or not record.get("attempt") is int:
		return false
	if record.has("fingerprint") and record.fingerprint != fingerprint():
		return false
	if record.get("physics_hz", HZ) != HZ or not record.get("pose_source", "") is String:
		return false
	if record.get("engine_version", Engine.get_version_info().string) != Engine \
			.get_version_info() \
			.string:
		return false
	if not record.get("round_number", 1) is int:
		return false
	var source: String = record.get("pose_source", "")
	var count := 1 if source == "single" else 2
	if not record.get("initial") is Array or record.initial.size() != count:
		return false
	for launch: Variant in record.initial:
		if not launch is Dictionary or not launch.get("item") is String:
			return false
		if DuelItems.get_item(launch.item) == null or not launch.get("fixture") is String:
			return false
		if not launch.get("transform") is Transform3D or not launch.transform.is_finite():
			return false
		for key: String in ["velocity", "spin", "ratios"]:
			if not launch.get(key) is Vector3 or not launch[key].is_finite():
				return false
	var record_specs: Array[DuelAssembly.AssemblySpec] = []
	for lane_idx: int in record.initial.size():
		var lane_launch: Dictionary = record.initial[lane_idx]
		record_specs.append(
			DuelAssembly.spec_for(DuelItems.get_item(lane_launch.item), _lane_snapshot(lane_idx)),
		)
	var signature := sample_fingerprint(record.initial, record_specs)
	if not signature.is_empty() and record.get("sample_fingerprint") != signature:
		return false
	if source == "single":
		return true
	if source == "baseline_fixture":
		for lane: int in 2:
			var launch: Dictionary = record.initial[lane]
			if launch.fixture != DuelItems.baseline_fixture(launch.item).id:
				return false
		return true
	var ai: Dictionary = record.initial[1]
	var fixture := DuelItems.race_fixture(ai.item, ai.fixture)
	return fixture != null and fixture.validated


func _launch(id: String, lane: int, pose: DuelItems.Fixture) -> Dictionary:
	return {
		"item": id,
		"fixture": pose.id,
		"ratios": Vector3(pose.lateral_ratio, pose.lift_ratio, pose.s_ratio),
		"transform": DuelTrack.placement(DuelItems.get_item(id), lane, pose),
		"velocity": Vector3.ZERO,
		"spin": pose.initial_angvel,
	}


func _lane_snapshot(lane: int) -> Dictionary:
	if lane >= 0 and lane < lane_catalogs.size() and not lane_catalogs[lane].is_empty():
		return lane_catalogs[lane]
	return DuelPhysicsCatalog.active_snapshot()


func _load(match_seed: int, attempt: int, initial: Array) -> void:
	prepare_error = ""
	_record = {
		"seed": match_seed,
		"attempt": attempt,
		"initial": initial,
		"engine_version": Engine.get_version_info().string,
		"physics_hz": Engine.physics_ticks_per_second,
		"fingerprint": fingerprint(),
		"wall_hit_steps": [],
	}
	var load_specs: Array[DuelAssembly.AssemblySpec] = []
	for lane_idx: int in initial.size():
		var lane_launch: Dictionary = initial[lane_idx]
		load_specs.append(
			DuelAssembly.spec_for(DuelItems.get_item(lane_launch.item), _lane_snapshot(lane_idx)),
		)
	_prepare_sample_space(initial, load_specs)
	track.apply_surfaces(DuelPhysicsCatalog.active_snapshot(), lane_catalogs)
	if _sample_track != null:
		_sample_track.apply_surfaces(DuelPhysicsCatalog.active_snapshot(), lane_catalogs)
	for lane: int in initial.size():
		_record.wall_hit_steps.append(0)
		var launch: Dictionary = initial[lane]
		var item := DuelItems.get_item(launch.item)
		_mount_assembly(lane, load_specs[lane], { "transform": launch.transform })
		var course := _sample_track if _sample_world != null else track
		for body: DuelBody in _lanes[lane].bodies:
			body.item = item
			body.backstop = course.backstop_for_lane(lane)
		_stops.append(Stop.new())
		_latched.append({ })
	state = State.READY


class LaneState extends RefCounted:
	var bodies: Array[DuelBody] = []
	var primary_body: DuelBody
	var extra_bodies: Array[DuelBody] = []
	var joints: Array[Joint3D] = []
	var joint_states: Array[JointState] = []
	var links: Array[MountedJoint] = []
	var constraint_engine: DuelConstraintEngine
	var scoring_policy := "leading_part"
	var scoring_part_id := ""


class JointState:
	var id: String:
		get:
			return _constraint_view.id if _constraint_view != null else _link.id
	var kind: String:
		get:
			return _constraint_view.kind if _constraint_view != null else _link.kind
	var parent_id: String:
		get:
			return _constraint_view.parent_id if _constraint_view != null else _link.parent.part_id
	var child_id: String:
		get:
			return _constraint_view.child_id if _constraint_view != null else _link.child.part_id
	var anchor_a_world: Vector3:
		get:
			return (
				_constraint_view.anchor_a_world
				if _constraint_view != null
				else _link \
						.parent \
						.world_anchor()
			)
	var anchor_b_world: Vector3:
		get:
			return (
				_constraint_view.anchor_b_world
				if _constraint_view != null
				else _link \
						.child \
						.world_anchor()
			)
	var frame_a_world: Transform3D:
		get:
			return (
				_constraint_view.frame_a_world
				if _constraint_view != null
				else Transform3D(Basis.IDENTITY, anchor_a_world)
			)
	var frame_b_world: Transform3D:
		get:
			return (
				_constraint_view.frame_b_world
				if _constraint_view != null
				else Transform3D(Basis.IDENTITY, anchor_b_world)
			)
	var length: float:
		get:
			return _constraint_view.length if _constraint_view != null else _link.length
	var enabled: bool:
		get:
			return _constraint_view.enabled if _constraint_view != null else true
	var current_length: float:
		get:
			return _constraint_view.current_length if _constraint_view != null else length
	var angle: float:
		get:
			return _constraint_view.angle if _constraint_view != null else 0.0
	var stretch: float:
		get:
			return _constraint_view.stretch if _constraint_view != null else distance - length
	var distance: float:
		get:
			if _constraint_view != null:
				return _constraint_view.distance
			return anchor_a_world.distance_to(anchor_b_world)
	var visual: Dictionary:
		get:
			return (_constraint_view.visual
				if _constraint_view != null
				else { })
	var _link: MountedJoint
	var _constraint_view: DuelConstraintEngine.ConstraintView


	func _init(
		link: MountedJoint = null,
		constraint_view: DuelConstraintEngine.ConstraintView = null,
	) -> void:
		_link = link
		_constraint_view = constraint_view


class MountedJoint:
	var id: String
	var kind: String
	var length: float
	var parent: JointEndpoint
	var child: JointEndpoint
	var _excluded: bool


	func _init(spec: DuelAssembly.JointSpec, a: DuelBody, b: DuelBody, pivot: Vector3) -> void:
		id = spec.id
		kind = spec.kind
		length = spec.length if kind == "rope" else 0.0
		var explicit := spec.use_anchors or kind == "rope"
		parent = JointEndpoint.new(
			a,
			spec.anchor_a if explicit else a.transform.affine_inverse() * pivot,
		)
		child = JointEndpoint.new(
			b,
			spec.anchor_b if explicit else b.transform.affine_inverse() * pivot,
		)
		_excluded = kind == "rope" and spec.exclude_nodes_from_collision
		if _excluded:
			a.add_collision_exception_with(b)


	func detach() -> void:
		if _excluded and is_instance_valid(parent.body) and is_instance_valid(child.body):
			parent.body.remove_collision_exception_with(child.body)
		parent.body = null
		child.body = null


	func solve(gravity: Vector3) -> void:
		var separation := child.world_anchor() - parent.world_anchor()
		var d := separation.length()
		parent.begin_step(gravity)
		child.begin_step(gravity)
		var predicted := child.predict() - parent.predict()
		# 只拉不推。当前已超长时，本步纠正剩余误差的 20%。
		var target := length + 0.8 * maxf(d - length, 0.0)
		var d_next := predicted.length()
		if not is_finite(d) or not is_finite(d_next) or d_next <= target:
			return
		if d < 1e-6:
			if d_next <= 1e-6:
				return
			separation = predicted
		var n := separation.normalized()
		var k := parent.effective_inverse_mass(n) + child.effective_inverse_mass(n)
		if k <= 0.0 or not is_finite(k):
			return
		for iteration: int in 4:
			var impulse := maxf(0.0, (d_next - target) / (STEP * k))
			if impulse == 0.0:
				break
			if not parent.apply(n, impulse) or not child.apply(n, -impulse):
				return
			d_next = child.predict().distance_to(parent.predict())
			if not is_finite(d_next):
				return
		parent.commit()
		child.commit()


# 每个锚点只在挂载时分配一次。迭代期间使用局部速度，最后统一写回 Jolt。
class JointEndpoint:
	var part_id: String
	var body: DuelBody
	var _anchor: Vector3
	var _center: Vector3
	var _r: Vector3
	var _gravity_step: Vector3
	var _velocity: Vector3
	var _spin: Vector3
	var _angular_response: Vector3


	func _init(endpoint: DuelBody, local_anchor: Vector3) -> void:
		body = endpoint
		part_id = body.part_id()
		_anchor = local_anchor


	func world_anchor() -> Vector3:
		return body.global_transform * _anchor if is_instance_valid(body) else Vector3.ZERO


	func begin_step(gravity: Vector3) -> void:
		_center = body.global_transform * body.center_of_mass
		_r = body.global_basis * (_anchor - body.center_of_mass)
		_gravity_step = gravity * body.gravity_scale * STEP
		_velocity = body.linear_velocity
		_spin = body.angular_velocity


	func predict() -> Vector3:
		if body.freeze:
			return world_anchor()
		var offset := _r
		if _spin.length_squared() > 0.0:
			offset = Basis(_spin.normalized(), _spin.length() * STEP) * _r
		return _center + (_velocity + _gravity_step) * STEP + offset


	func effective_inverse_mass(n: Vector3) -> float:
		if body.freeze:
			return 0.0
		var direct := PhysicsServer3D.body_get_direct_state(body.get_rid())
		_angular_response = direct.inverse_inertia_tensor * _r.cross(n)
		return 1.0 / body.mass + n.dot(_angular_response.cross(_r))


	func apply(n: Vector3, impulse: float) -> bool:
		if body.freeze:
			return true
		_velocity += n * (impulse / body.mass)
		_spin += _angular_response * impulse
		return _velocity.is_finite() and is_finite(_spin.length_squared())


	func commit() -> void:
		if not body.freeze:
			body.linear_velocity = _velocity
			body.angular_velocity = _spin


class Stop:
	var elapsed := 0
	var quiet := 0
	var settled := false
	var wrapping_up := false


	func advance(linear: float, angular: float) -> void:
		advance_parts(PackedFloat64Array([linear]), PackedFloat64Array([angular]), true)


	func advance_parts(
		linear: PackedFloat64Array,
		angular: PackedFloat64Array,
		constraints_ready := true,
	) -> void:
		if settled:
			return
		elapsed += 1
		wrapping_up = elapsed >= WRAP_STEP
		var all_quiet := not linear.is_empty() and linear.size() == angular.size()
		for index: int in linear.size():
			var lin := linear[index]
			var ang := angular[index]
			if (
				not is_finite(lin) or not is_finite(ang)
				or lin >= QUIET_LINEAR or ang >= QUIET_ANGULAR
			):
				all_quiet = false
				break
		quiet = quiet + 1 if all_quiet and constraints_ready else 0
		settled = quiet >= QUIET_STEPS
