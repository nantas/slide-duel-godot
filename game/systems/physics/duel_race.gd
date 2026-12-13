class_name DuelRace
extends Node3D

signal contact(lane: int, item_id: String, speed: float)
signal wall_bounce(lane: int)
signal motion(lane: int, item_id: String, speed: float)
signal lane_settled(lane: int)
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

var state := State.EMPTY
var steps := 0
var _bodies: Array[DuelBody] = []
var _stops: Array[Stop] = []
var _record: Dictionary = { }

@onready var track := DuelTrack.new()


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


func _physics_process(_delta: float) -> void:
	if state == State.QUEUED:
		for lane: int in 2:
			var body := _bodies[lane]
			var launch: Dictionary = _record.initial[lane]
			body.freeze = false
			body.linear_velocity = launch.velocity
			body.angular_velocity = launch.spin
		state = State.RUNNING
		return
	if state != State.RUNNING:
		return
	steps += 1
	for lane: int in 2:
		var stop := _stops[lane]
		if stop.settled:
			continue
		var body := _bodies[lane]
		body.respond_to_deck(stop.wrapping_up)
		var speed := body.linear_velocity.length()
		stop.advance(speed, body.angular_velocity.length())
		if body.impact_speed > 0.0:
			contact.emit(lane, body.item.id, body.impact_speed)
		if body.hit_wall and _record.wall_hit_steps[lane] == 0:
			_record.wall_hit_steps[lane] = steps
			wall_bounce.emit(lane)
		if stop.settled:
			body.linear_velocity = Vector3.ZERO
			body.angular_velocity = Vector3.ZERO
			body.freeze = true
			lane_settled.emit(lane)
		else:
			motion.emit(lane, body.item.id, speed)
			body.apply_resistance(stop.wrapping_up, STEP)
	if _stops[0].settled and _stops[1].settled:
		state = State.FINISHED
		_record.final = [telemetry(0), telemetry(1)]
		_record.stop_steps = [_stops[0].elapsed, _stops[1].elapsed]
		_record.wrapped_up = [_stops[0].wrapping_up, _stops[1].wrapping_up]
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
	_record.confirmed_orientation = player.quaternion
	_record.pose_source = "tabletop" if player.id == "player" else "fixture"
	return true


func adjust(pose: DuelItems.Fixture) -> bool:
	if state != State.READY or not _valid_pose(pose):
		return false
	var initial := _launch(_bodies[0].item.id, 0, pose)
	_record.initial[0] = initial
	_bodies[0].transform = initial.transform
	return true


func release() -> bool:
	if state != State.READY:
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
	return _bodies[lane].telemetry()


func mount_model(lane: int, model: Node3D) -> void:
	_bodies[lane].add_child(model)


func _valid_pose(pose: DuelItems.Fixture) -> bool:
	return (
		pose != null and pose.quaternion.is_normalized() and pose.initial_angvel.is_finite()
		and pose.initial_angvel.length() <= 7.0 and pose.s_ratio >= 0.0 and pose.s_ratio <= 1.0
		and pose.lift_ratio >= 0.0 and pose.lift_ratio <= 1.0 and absf(pose.lateral_ratio) <= 1.0
	)


func _valid_record(record: Dictionary) -> bool:
	if not record.get("seed") is int or not record.get("attempt") is int:
		return false
	if not record.get("initial") is Array or record.initial.size() != 2:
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
		"wall_hit_steps": [0, 0],
	}
	for lane: int in 2:
		var launch: Dictionary = initial[lane]
		var body := _bodies[lane]
		body.assemble(DuelItems.get_item(launch.item))
		body.transform = launch.transform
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
		wrapping_up = elapsed >= 8 * HZ
		quiet = quiet + 1 if linear < 0.12 and angular < 0.5 else 0
		settled = quiet >= 27
