class_name DuelRace
extends Node3D

signal contact(lane: int, item_id: String, speed: float)
signal wall_bounce(lane: int)
signal motion(lane: int, item_id: String, speed: float)
signal lane_settled(lane: int)
signal sampled(step: int, lanes: Array[Dictionary])
signal anomaly_detected(diagnostic: Dictionary)
signal finished(record: Dictionary)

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

var state := State.EMPTY
var steps := 0
var _bodies: Array[DuelBody] = []
var _lane_bodies: Array = []
var _extra_bodies: Array = [[], []]
var _lane_joints: Array = [[], []]
var _latched: Array[Dictionary] = []
var _stops: Array[Stop] = []
var _record: Dictionary = { }
var _first_anomaly: Dictionary = { }

@onready var track := DuelTrack.new(false)


static func fingerprint() -> String:
	var config := [
		Engine.get_version_info().string,
		Engine.get_version_info().hash,
		Engine.physics_ticks_per_second,
		ProjectSettings.get_setting("physics/3d/physics_engine"),
		ProjectSettings.get_setting("physics/3d/default_gravity"),
		ProjectSettings.get_setting("physics/3d/default_gravity_vector"),
		HZ,
		QUIET_STEPS,
		QUIET_LINEAR,
		QUIET_ANGULAR,
		WRAP_STEP,
		DuelBody.CONTACT_LIMIT,
		DuelBody.SLOW_PLANAR,
		DuelBody.SLOW_VERTICAL,
		DuelBody.SLOW_DRAG,
		DuelBody.WRAP_SECONDS,
		DuelTrack.UNIT,
		DuelTrack.WIDTH,
		DuelTrack.CENTERS,
		DuelTrack.END,
		DuelTrack.RADIUS,
		DuelTrack.ANGLE,
		DuelTrack.SEGMENTS,
		DuelTrack.THICKNESS,
		DuelTrack.WALL,
		DuelTrack.WALL_HEIGHT,
		DuelTrack.DECK_SURFACE,
		DuelTrack.WALL_SURFACE,
		DuelTrack.STOP_SURFACE,
		DuelTrack.RECESS,
		DuelTrack.OVERLAP,
		DuelTrack.FLAT_OVERLAP,
		DuelTrack.CLEARANCE,
		DuelTrack.STOP_SIZE,
		DuelTrack.STOP_CENTER,
		DuelTrack.BOX_MIN,
		DuelTrack.BOX_MAX,
		DuelAssembly.SURFACES,
		DuelMembrane.MATERIALS,
		DuelMembrane.AIR_GAP,
		DuelMembrane.CONTACT_GAP,
		DuelMembrane.IMPULSE_THRESHOLD,
		DuelMembrane.MIN_SPEED,
		DuelMembrane.COOLDOWN,
		DuelMembrane.LIFT_BIAS,
		DuelMembrane.RETAINED_SPEED,
	]
	for id: String in DuelItems.IDS:
		var item := DuelItems.get_item(id)
		var spec := DuelAssembly.spec_for(item)
		config.append([id, item.dimensions, item.ccd, spec.parts.size(), spec.joints.size()])
		for part: DuelAssembly.PartSpec in spec.parts:
			config.append(
				[
					part.id,
					part.local_transform,
					part.material_id,
					part.explicit_mass,
					part.center_of_mass,
					part.scoring_anchor,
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
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(config))
	return digest.finish().hex_encode()


func _ready() -> void:
	add_child(track)
	# 每轨常驻同一个物理体，避免重建时 Jolt 改变接触求解顺序。
	for lane: int in 2:
		var body := DuelBody.new()
		body.freeze = true
		body.backstop = track.backstop
		body.deck = track.decks[lane]
		_bodies.append(body)
		add_child(body)
	_lane_bodies = [[_bodies[0]], [_bodies[1]]]
	_extra_bodies = [[], []]
	_lane_joints = [[], []]
	# Jolt 按注册顺序求解。新增空气墙排在原有刚体之后，保持历史投放可复跑。
	track.close_track()


func _physics_process(_delta: float) -> void:
	if state == State.QUEUED:
		for lane: int in _stops.size():
			var launch: Dictionary = _record.initial[lane]
			var part_velocities: Dictionary = launch.get("part_velocities", { })
			var part_spins: Dictionary = launch.get("part_spins", { })
			for body: DuelBody in _lane_bodies[lane]:
				var pid := body.part_id()
				var velocity: Vector3 = part_velocities.get(pid, launch.velocity)
				var spin: Vector3 = part_spins.get(pid, launch.spin)
				body.launch(velocity, spin)
		state = State.RUNNING
		if _check_and_abort_anomalies():
			return
		_sample()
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
		var linear_speeds := PackedFloat64Array()
		var angular_speeds := PackedFloat64Array()
		var any_wall := false
		for body: DuelBody in _lane_bodies[lane]:
			body.respond_to_deck(stop.wrapping_up)
			linear_speeds.append(body.linear_velocity.length())
			angular_speeds.append(body.angular_velocity.length())
			if body.hit_wall:
				any_wall = true
		stop.advance_parts(linear_speeds, angular_speeds)
		if any_wall and _record.wall_hit_steps[lane] == 0:
			_record.wall_hit_steps[lane] = steps
	if _check_and_abort_anomalies():
		return
	_sample()
	var done := true
	for lane: int in active:
		var stop := _stops[lane]
		var item_id := _lane_item_id(lane)
		var max_impact := 0.0
		var max_speed := 0.0
		for body: DuelBody in _lane_bodies[lane]:
			max_impact = maxf(max_impact, body.impact_speed)
			max_speed = maxf(max_speed, body.linear_velocity.length())
		if max_impact > 0.0:
			contact.emit(lane, item_id, max_impact)
		if _record.wall_hit_steps[lane] == steps:
			wall_bounce.emit(lane)
		if stop.settled:
			for body: DuelBody in _lane_bodies[lane]:
				body.linear_velocity = Vector3.ZERO
				body.angular_velocity = Vector3.ZERO
				body.freeze = true
			_latched[lane] = _build_telemetry(lane)
			lane_settled.emit(lane)
		else:
			done = false
			motion.emit(lane, item_id, max_speed)
			for body: DuelBody in _lane_bodies[lane]:
				body.apply_resistance(stop.wrapping_up, STEP)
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


func clear() -> void:
	# 严格先断开并移除全部 Joint3D，再释放额外 DuelBody，最后重置常驻主刚体。
	for lane_joints_list: Array in _lane_joints:
		for joint: Joint3D in lane_joints_list:
			if is_instance_valid(joint):
				joint.node_a = NodePath()
				joint.node_b = NodePath()
				if joint.get_parent() == self:
					remove_child(joint)
				joint.queue_free()
	_lane_joints = [[], []]
	for lane_extras: Array in _extra_bodies:
		for extra: DuelBody in lane_extras:
			if is_instance_valid(extra):
				extra.clear()
				if extra.get_parent() == self:
					remove_child(extra)
				extra.queue_free()
	_extra_bodies = [[], []]
	for body: DuelBody in _bodies:
		body.clear()
	_lane_bodies = []
	for body: DuelBody in _bodies:
		_lane_bodies.append([body])
	_latched.clear()
	_stops.clear()
	_record = { }
	_first_anomaly = { }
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


func prepare_assemblies(
	specs: Array[DuelAssembly.AssemblySpec],
	launches: Array[Dictionary],
	pose_source: String = "synthetic",
) -> bool:
	if (
		state != State.EMPTY or specs.is_empty()
		or specs.size() > 2 or specs.size() != launches.size()
	):
		return false
	for lane: int in specs.size():
		if not _valid_assembly_launch(specs[lane], launches[lane]):
			return false
	var initial: Array = []
	for launch: Dictionary in launches:
		initial.append(launch.duplicate(true))
	_record = {
		"seed": 0,
		"attempt": 1,
		"initial": initial,
		"engine_version": Engine.get_version_info().string,
		"physics_hz": Engine.physics_ticks_per_second,
		"fingerprint": fingerprint(),
		"wall_hit_steps": [],
		"pose_source": pose_source,
	}
	for lane: int in specs.size():
		_record.wall_hit_steps.append(0)
		_mount_assembly(lane, specs[lane], initial[lane])
		_stops.append(Stop.new())
		_latched.append({ })
	state = State.READY
	return true


func lane_bodies(lane: int) -> Array[DuelBody]:
	var result: Array[DuelBody] = []
	if lane >= 0 and lane < _lane_bodies.size():
		for body: DuelBody in _lane_bodies[lane]:
			result.append(body)
	return result


func lane_joints(lane: int) -> Array[Joint3D]:
	var result: Array[Joint3D] = []
	if lane >= 0 and lane < _lane_joints.size():
		for joint: Joint3D in _lane_joints[lane]:
			result.append(joint)
	return result


func adjust(pose: DuelItems.Fixture) -> bool:
	if state != State.READY or _record.pose_source == "baseline_fixture" or not _valid_pose(pose):
		return false
	var initial := _launch(_bodies[0].item.id, 0, pose)
	_record.initial[0] = initial
	for body: DuelBody in _lane_bodies[0]:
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


func mount_model(lane: int, model: Node3D, part_index: int = 0) -> void:
	var bodies: Array = _lane_bodies[lane]
	bodies[part_index].add_child(model)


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
		for body: DuelBody in _lane_bodies[lane]:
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
	var bodies: Array = _lane_bodies[lane]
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
	return {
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


func _lane_item_id(lane: int) -> String:
	if _record.has("initial") and lane < _record.initial.size():
		return str(_record.initial[lane].get("item", ""))
	return _bodies[lane].part_id()


func _valid_assembly_launch(spec: DuelAssembly.AssemblySpec, launch: Dictionary) -> bool:
	if spec == null or spec.parts.is_empty() or launch.is_empty():
		return false
	if not launch.get("transform") is Transform3D or not launch.transform.is_finite():
		return false
	for key: String in ["velocity", "spin"]:
		if not launch.get(key) is Vector3 or not launch[key].is_finite():
			return false
	var part_ids: Dictionary[String, bool] = { }
	for part: DuelAssembly.PartSpec in spec.parts:
		if part == null or part.id.is_empty() or part_ids.has(part.id):
			return false
		if part.colliders.is_empty() or DuelAssembly.surface(part.material_id).is_empty():
			return false
		part_ids[part.id] = true
	for joint: DuelAssembly.JointSpec in spec.joints:
		if (
			joint == null or joint.parent_id == joint.child_id
			or not part_ids.has(joint.parent_id) or not part_ids.has(joint.child_id)
		):
			return false
	return true


func _mount_assembly(lane: int, spec: DuelAssembly.AssemblySpec, launch: Dictionary) -> void:
	var part_transforms: Dictionary = launch.get("part_transforms", { })
	var lane_list: Array[DuelBody] = []
	var body_by_id: Dictionary[String, DuelBody] = { }
	for index: int in spec.parts.size():
		var part := spec.parts[index]
		var body: DuelBody
		if index == 0:
			body = _bodies[lane]
		else:
			body = DuelBody.new()
			body.freeze = true
			body.backstop = track.backstop
			body.deck = track.decks[lane]
			_extra_bodies[lane].append(body)
			add_child(body)
		body.assemble_part(part, part.ccd)
		if part_transforms.has(part.id) and part_transforms[part.id] is Transform3D:
			body.transform = part_transforms[part.id]
			if body.is_inside_tree():
				body.force_update_transform()
		else:
			body.place(launch.transform)
		lane_list.append(body)
		body_by_id[part.id] = body
	_lane_bodies[lane] = lane_list
	for joint_spec: DuelAssembly.JointSpec in spec.joints:
		var joint := _create_joint(joint_spec, launch.transform, body_by_id)
		_lane_joints[lane].append(joint)


func _create_joint(
	spec: DuelAssembly.JointSpec,
	base_pose: Transform3D,
	body_by_id: Dictionary[String, DuelBody],
) -> Joint3D:
	var joint: Joint3D
	match spec.kind:
		"pin", "ball":
			joint = PinJoint3D.new()
		"hinge":
			joint = HingeJoint3D.new()
		_:
			var fixed := Generic6DOFJoint3D.new()
			fixed.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
			fixed.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
			fixed.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
			joint = fixed
	if not spec.id.is_empty():
		joint.name = spec.id
	joint.transform = base_pose * spec.local_transform
	joint.exclude_nodes_from_collision = spec.exclude_nodes_from_collision
	add_child(joint)
	joint.node_a = joint.get_path_to(body_by_id[spec.parent_id])
	joint.node_b = joint.get_path_to(body_by_id[spec.child_id])
	return joint


func _sample() -> void:
	var lanes: Array[Dictionary] = []
	for lane: int in _stops.size():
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


func _load(match_seed: int, attempt: int, initial: Array) -> void:
	_record = {
		"seed": match_seed,
		"attempt": attempt,
		"initial": initial,
		"engine_version": Engine.get_version_info().string,
		"physics_hz": Engine.physics_ticks_per_second,
		"fingerprint": fingerprint(),
		"wall_hit_steps": [],
	}
	for lane: int in initial.size():
		_record.wall_hit_steps.append(0)
		var launch: Dictionary = initial[lane]
		var item := DuelItems.get_item(launch.item)
		_mount_assembly(lane, DuelAssembly.spec_for(item), { "transform": launch.transform })
		for body: DuelBody in _lane_bodies[lane]:
			body.item = item
		_stops.append(Stop.new())
		_latched.append({ })
	state = State.READY


class Stop:
	var elapsed := 0
	var quiet := 0
	var settled := false
	var wrapping_up := false


	func advance(linear: float, angular: float) -> void:
		advance_parts(PackedFloat64Array([linear]), PackedFloat64Array([angular]))


	func advance_parts(linear: PackedFloat64Array, angular: PackedFloat64Array) -> void:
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
		quiet = quiet + 1 if all_quiet else 0
		settled = quiet >= QUIET_STEPS
