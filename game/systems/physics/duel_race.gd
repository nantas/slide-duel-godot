class_name DuelRace
extends Node3D

signal contact(lane: int, item_id: String, speed: float)
signal wall_bounce(lane: int)
signal motion(lane: int, item_id: String, speed: float)
signal lane_settled(lane: int)
signal sampled(step: int, lanes: Array[Dictionary])
signal finished(record: Dictionary)

enum State {
	EMPTY,
	READY,
	QUEUED,
	RUNNING,
	FINISHED,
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
var _stops: Array[Stop] = []
var _record: Dictionary = { }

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
	# Jolt 按注册顺序求解。新增空气墙排在原有刚体之后，保持历史投放可复跑。
	track.close_track()


func _physics_process(_delta: float) -> void:
	if state == State.QUEUED:
		for lane: int in _stops.size():
			var launch: Dictionary = _record.initial[lane]
			_bodies[lane].launch(launch.velocity, launch.spin)
		state = State.RUNNING
		_sample()
		return
	if state != State.RUNNING:
		return
	steps += 1
	# 两轨先完成本步接触响应和判停，再一起采样。此时速度尚未施加下一步的阻力。
	var active: Array[int] = []
	for lane: int in _stops.size():
		var stop := _stops[lane]
		if stop.settled:
			continue
		active.append(lane)
		var body := _bodies[lane]
		body.respond_to_deck(stop.wrapping_up)
		stop.advance(body.linear_velocity.length(), body.angular_velocity.length())
		if body.hit_wall and _record.wall_hit_steps[lane] == 0:
			_record.wall_hit_steps[lane] = steps
	_sample()
	var done := true
	for lane: int in active:
		var body := _bodies[lane]
		var stop := _stops[lane]
		if body.impact_speed > 0.0:
			contact.emit(lane, body.item.id, body.impact_speed)
		if _record.wall_hit_steps[lane] == steps:
			wall_bounce.emit(lane)
		if stop.settled:
			body.linear_velocity = Vector3.ZERO
			body.angular_velocity = Vector3.ZERO
			body.freeze = true
			lane_settled.emit(lane)
		else:
			done = false
			motion.emit(lane, body.item.id, body.linear_velocity.length())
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
	for body: DuelBody in _bodies:
		body.clear()
	_stops.clear()
	_record = { }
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
	var ai := DuelItems.gameplay_fixture(ai_id, ai_fixture_id)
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


func adjust(pose: DuelItems.Fixture) -> bool:
	if state != State.READY or _record.pose_source == "baseline_fixture" or not _valid_pose(pose):
		return false
	var initial := _launch(_bodies[0].item.id, 0, pose)
	_record.initial[0] = initial
	_bodies[0].place(initial.transform)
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
	if state not in [State.EMPTY, State.FINISHED] or not _valid_record(record):
		return false
	clear()
	_load(record.seed, record.attempt, record.initial.duplicate(true))
	for key: String in ["match_id", "round_number", "confirmed_orientation", "pose_source"]:
		if record.has(key):
			_record[key] = record[key]
	return release()


func telemetry(lane: int) -> Dictionary:
	var data := _bodies[lane].telemetry()
	var stop := _stops[lane]
	data["quiet"] = stop.quiet
	data["settled"] = stop.settled
	data["wrapping_up"] = stop.wrapping_up
	return data


func mount_model(lane: int, model: Node3D) -> void:
	_bodies[lane].add_child(model)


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
	var fixture := DuelItems.gameplay_fixture(ai.item, ai.fixture)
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
		var body := _bodies[lane]
		body.assemble(DuelItems.get_item(launch.item))
		body.place(launch.transform)
		_stops.append(Stop.new())
	state = State.READY


class Stop:
	var elapsed := 0
	var quiet := 0
	var settled := false
	var wrapping_up := false


	func advance(linear: float, angular: float) -> void:
		if settled:
			return
		elapsed += 1
		wrapping_up = elapsed >= WRAP_STEP
		quiet = quiet + 1 if linear < QUIET_LINEAR and angular < QUIET_ANGULAR else 0
		settled = quiet >= QUIET_STEPS
