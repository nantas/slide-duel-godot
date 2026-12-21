class_name DuelAudioDirector
extends Node

signal sound_played(id: String, intensity: float)

const PHASE := DuelMatch.Phase
const SIDE := DuelMatch.Side
const RESULTS := [PHASE.ROUND_RESULT, PHASE.SAME_CELL, PHASE.MATCH_RESULT]
const OPENING := [PHASE.MENU, PHASE.VS]
const MUSIC_GAIN := { "champion_now": 0.38, "victory_lap": 0.50, "game_over": 0.42 }
const INTRO_FADE := 1.2
const MOTION_FADE := 0.08
const COOLDOWN := 0.12
const EPSILON := 1e-9

var _phase := PHASE.MENU
var _match_key := ""
var _attempt := 0
var _session := 0
var _muted := false
var _clock := 0.0
var _pending: Array[Dictionary] = []
var _cues: Dictionary[String, AudioStreamWAV] = { }
var _spawn := -INF
var _spawn_times: Dictionary[String, float] = { }
var _grace: Dictionary[String, float] = { }
var _last_pick := ""
var _item_ready: Dictionary[String, float] = { }
var _constraint_ready: Dictionary[String, float] = { }
var _lane_ready: Dictionary[int, float] = { }
var _bounced: Dictionary[int, bool] = { }
var _settled: Dictionary[int, bool] = { }
var _lanes: Dictionary[int, Motion] = { }
var _tails: Array[Motion] = []
var _last_tick := 0
var _released := false
var _announced := false
var _music := AudioStreamPlayer.new()
var _track_loader: Callable
var _requested := ""
var _consumed := ""
var _fade_left := 0.0
var _loading: Dictionary[String, Callable] = { }


## 可注入加载器，接收路径与完成回调。加载失败时回调传 null。
func _init(track_loader: Callable = Callable()) -> void:
	_track_loader = track_loader if track_loader.is_valid() else _load_track
	_music.name = "Music"
	add_child(_music)


func _process(delta: float) -> void:
	advance_clock(delta)


func _exit_tree() -> void:
	stop_all_ephemeral()
	# Godot 的后台请求要用 get 释放，即使离场后已无需播放。
	for path: String in _loading.keys():
		ResourceLoader.load_threaded_get(path)
	_loading.clear()


func advance_clock(dt: float) -> void:
	if not is_finite(dt) or dt < 0.0:
		return
	_clock += dt
	while not _pending.is_empty() and _pending[0].at <= _clock + EPSILON:
		var event: Dictionary = _pending.pop_front()
		if _current(event.phase, event.key, event.session):
			_cue(event.id)
	for motion: Motion in _lanes.values():
		motion.fill()
	for i: int in range(_tails.size() - 1, -1, -1):
		var motion := _tails[i]
		motion.fade_left -= dt
		if motion.fade_left <= EPSILON:
			_dispose(motion)
			_tails.remove_at(i)
		else:
			motion.volume_linear = motion.fade_left / MOTION_FADE
			motion.fill()
	if _fade_left > 0.0:
		_fade_left -= dt
		if _fade_left <= EPSILON:
			_stop_music()
		else:
			_music.volume_linear = MUSIC_GAIN.champion_now * _fade_left / INTRO_FADE
	for path: String in _loading.keys():
		if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			var complete := _loading[path]
			_loading.erase(path)
			complete.call(ResourceLoader.load_threaded_get(path) as AudioStreamMP3)


func set_muted(muted: bool) -> void:
	if muted == _muted:
		return
	_muted = muted
	if muted:
		if _phase in [PHASE.SAME_CELL, PHASE.MATCH_RESULT]:
			_consumed = _match_key
		stop_all_ephemeral()
	elif _phase in OPENING:
		_request_music("champion_now")


func is_muted() -> bool:
	return _muted


func sync_stage(
	phase: DuelMatch.Phase,
	match_id: int,
	attempt: int,
	match_winner: int = DuelMatch.Side.NONE,
) -> void:
	var key := "%d:%d" % [match_id, attempt]
	if phase != _phase or key != _match_key:
		var keep_intro := _phase == PHASE.MENU and phase == PHASE.VS
		var fade_intro := _phase in OPENING and phase == PHASE.TABLETOP
		var new_attempt := key != _match_key
		_session += 1
		_pending.clear()
		_requested = ""
		if phase in OPENING or new_attempt:
			if not keep_intro:
				_stop_effects()
			_reset_attempt()
		elif _phase not in [PHASE.TABLETOP, PHASE.CONFIRM]:
			_stop_one_shots()
			for lane: int in _lanes.keys():
				on_race_lane_settled(lane)
		var fading := _fade_left > 0.0 and phase in [PHASE.TABLETOP, PHASE.CONFIRM]
		if fade_intro and _music.playing:
			_fade_left = INTRO_FADE
		elif not keep_intro and not fading:
			_stop_music()
		if phase == PHASE.TABLETOP and (_phase != PHASE.CONFIRM or new_attempt):
			_spawn = _clock
		_phase = phase
		_match_key = key
		_attempt = attempt
		if phase in OPENING and not _music.playing and not _muted:
			_request_music("champion_now")
	if match_winner not in [SIDE.PLAYER, SIDE.AI] or _consumed == key:
		return
	if _muted and phase in [PHASE.MATCH_RESULT, PHASE.SAME_CELL]:
		_consumed = key
	elif phase == PHASE.MATCH_RESULT:
		_consumed = key
		_request_music("victory_lap" if match_winner == SIDE.PLAYER else "game_over")


func on_ui_tap() -> void:
	_cue("uiTap")


func on_tutorial_advance(manual: bool) -> void:
	if manual:
		on_ui_tap()


func score_opening(seconds: float) -> void:
	if _phase != PHASE.VS or not _music.playing:
		return
	var hush := smoothstep(6.36, 6.51, seconds) - smoothstep(9.66, 10.15, seconds)
	_music.volume_linear = MUSIC_GAIN.champion_now * (1.0 - hush * 0.94)


func on_vs_cue(cue_name: String) -> void:
	if _phase != PHASE.VS or _muted:
		return
	match cue_name:
		"vs_roll", "vs_slam", "goal_line":
			_cue(cue_name.to_camel_case())
		"startle", "lift", "drop":
			_cue("opening" + cue_name.capitalize())
		"piggy_bank", "penguin_tumbler", "plunger", "soap", "stapler", "rubber_ball":
			_impact(cue_name, 0.72)
		"gate":
			_cue("openingGate")
		"rush":
			_cue("openingRush")
		"demo_win":
			_cue("openingWin")


func on_tabletop_pickup(item_id: String) -> void:
	if _phase == PHASE.TABLETOP and DuelSounds.TIMBRES.has(item_id):
		_last_pick = item_id
		_spawn_times[item_id] = -INF
		_cue("itemGrab")


func on_tabletop_drag_confirm(item_id: String) -> void:
	if _phase in [PHASE.TABLETOP, PHASE.CONFIRM] and DuelSounds.TIMBRES.has(item_id):
		_last_pick = item_id
		_cue("itemSelect")


func on_trackball_spin_start() -> void:
	if _phase in [PHASE.TABLETOP, PHASE.CONFIRM, PHASE.PREPARE]:
		if _last_pick.is_empty():
			_spawn = -INF
			_spawn_times.clear()
		else:
			_spawn_times[_last_pick] = -INF
		_cue("trackballSpin")


func on_tabletop_contact(
	item_id: String,
	surface_kind: String,
	delta_v: float,
	source_kind: String,
) -> void:
	if _phase != PHASE.TABLETOP or not DuelSounds.TIMBRES.has(item_id):
		return
	if source_kind in ["fall_reset", "cancel_reset"]:
		on_tabletop_reset(item_id, source_kind)
		return
	if source_kind not in ["real", "oob_return"] or surface_kind not in ["table", "rail"]:
		return
	if _muted or not is_finite(delta_v) or delta_v < 0.38:
		return
	var spawn_time: float = _spawn_times.get(item_id, _spawn)
	var ready_at := spawn_time + (1.0 if surface_kind == "table" else 0.2)
	ready_at = maxf(ready_at, _grace.get(item_id, -INF))
	if _clock + EPSILON < maxf(ready_at, _item_ready.get(item_id, -INF)):
		return
	_item_ready[item_id] = _clock + COOLDOWN
	_impact(item_id, 0.12 + 0.88 * clampf((delta_v - 0.38) / (2.2 - 0.38), 0.0, 1.0))


func on_tabletop_reset(item_id: String, reason: String) -> void:
	if reason == "init":
		_spawn_times[item_id] = _clock
	elif reason in ["fall_reset", "cancel_reset"]:
		_spawn_times[item_id] = -INF
		_grace[item_id] = _clock + 0.2


func on_confirm_waiting() -> void:
	if _phase == PHASE.CONFIRM:
		_cue("confirmWaiting")


func on_reveal() -> void:
	if _phase == PHASE.REVEAL:
		_cue("reveal")


func on_countdown_tick(seconds_ceil: int) -> void:
	if _phase == PHASE.PREPARE and seconds_ceil > 0 and seconds_ceil != _last_tick:
		_last_tick = seconds_ceil
		_cue("countdownTick")


func on_go(attempt: int) -> void:
	if _phase == PHASE.RACING and attempt == _attempt and not _released:
		_released = true
		_cue("go")
		_schedule("release", 0.14)


func on_race_contact(lane: int, item_id: String, speed: float) -> void:
	if not _racing(lane) or not is_finite(speed) or speed < 0.24:
		return
	if not DuelSounds.TIMBRES.has(item_id) or _clock + EPSILON < _lane_ready.get(lane, -INF):
		return
	_lane_ready[lane] = _clock + COOLDOWN
	_impact(item_id, clampf(speed / 2.0, 0.0, 1.0))


func on_race_constraint_event(lane: int, item_id: String, event: Dictionary) -> void:
	var intensity := float(event.get("intensity", 0.0))
	if not _racing(lane) or not is_finite(intensity) or intensity < 0.20:
		return
	if not DuelSounds.TIMBRES.has(item_id):
		return
	var key := "%d:%s:%s" % [
		lane,
		str(event.get("constraint_id", event.get("id", ""))),
		str(event.get("event_type", "")),
	]
	if _clock + EPSILON < _constraint_ready.get(key, -INF):
		return
	_constraint_ready[key] = _clock + COOLDOWN
	_impact(item_id, clampf(intensity / 2.0, 0.15, 0.85))


func on_race_wall_bounce(lane: int) -> void:
	if _racing(lane) and not _bounced.has(lane):
		_bounced[lane] = true
		_cue("wallBounce")


func on_race_motion(lane: int, item_id: String, linear_speed: float) -> void:
	if not _racing(lane):
		return
	var moving := is_finite(linear_speed) and absf(linear_speed) >= 0.08
	if not moving or not DuelSounds.TIMBRES.has(item_id):
		_detach(lane)
		return
	if _lanes.has(lane) and _lanes[lane].voice.item_id != item_id:
		_detach(lane)
	if not _lanes.has(lane):
		var motion := Motion.new()
		_lanes[lane] = motion
		add_child(motion)
		motion.start(item_id, linear_speed)
	else:
		_lanes[lane].voice.set_speed(linear_speed)


func on_race_lane_settled(lane: int) -> void:
	if _phase == PHASE.RACING and lane in [0, 1]:
		_settled[lane] = true
		_detach(lane)


func on_round_settled(
	result: Dictionary,
	match_winner: int,
	has_valid_winrate: bool = false,
	winner_winrate: float = 0.5,
) -> void:
	if _phase not in RESULTS or _announced or result.is_empty():
		return
	_announced = true
	if result.exact_tie or result.winner == SIDE.NONE:
		return
	if result.same_cell:
		_cue("sameCell")
	elif match_winner == SIDE.NONE:
		_cue("roundWin" if result.winner == SIDE.PLAYER else "roundLose")
	var wall: bool = result.player.hit_end_wall or result.ai.hit_end_wall
	if wall:
		_schedule("wallRebound", 0.32)
	if (
		has_valid_winrate and is_finite(winner_winrate) and winner_winrate >= 0.0
		and winner_winrate <= 1.0 and roundi(winner_winrate * 100.0) <= 30
	):
		_schedule("upsetComeback", 0.58 if wall else 0.32)


func stop_all_ephemeral() -> void:
	_session += 1
	_pending.clear()
	_requested = ""
	_constraint_ready.clear()
	_stop_effects()
	_stop_music()


## 物理异常中止时立即停止两轨持续滑行音，不伪发正常停稳也不锁定后续重跑。
func stop_race_motion() -> void:
	for motion: Motion in _lanes.values():
		_dispose(motion)
	for motion: Motion in _tails:
		_dispose(motion)
	_lanes.clear()
	_tails.clear()


func _stop_effects() -> void:
	_stop_one_shots()
	stop_race_motion()


func _stop_one_shots() -> void:
	for player: Node in get_children():
		if player is AudioStreamPlayer and player != _music and not player is Motion:
			_dispose(player)


func _reset_attempt() -> void:
	_spawn_times.clear()
	_grace.clear()
	_item_ready.clear()
	_constraint_ready.clear()
	_lane_ready.clear()
	_bounced.clear()
	_settled.clear()
	_last_pick = ""
	_last_tick = 0
	_released = false
	_announced = false


func _racing(lane: int) -> bool:
	return _phase == PHASE.RACING and not _muted and lane in [0, 1] and not _settled.has(lane)


func _detach(lane: int) -> void:
	if _lanes.has(lane):
		var motion := _lanes[lane]
		_lanes.erase(lane)
		motion.fade_left = MOTION_FADE
		_tails.append(motion)


func _dispose(player: AudioStreamPlayer) -> void:
	player.volume_linear = 0.0
	player.stop()
	player.queue_free()


func _schedule(id: String, delay: float) -> void:
	if not _muted:
		_pending.append(
			{
				"id": id,
				"at": _clock + delay,
				"phase": _phase,
				"key": _match_key,
				"session": _session,
			}
		)


func _current(phase: DuelMatch.Phase, key: String, session: int) -> bool:
	return not _muted and phase == _phase and key == _match_key and session == _session


func _impact(item_id: String, intensity: float) -> void:
	_play(item_id, DuelSounds.impact(item_id, false, intensity), intensity)


func _cue(id: String) -> void:
	if _muted:
		return
	if not _cues.has(id):
		_cues[id] = DuelSounds.cue(id)
	_play(id, _cues[id], 1.0)


func _play(id: String, stream: AudioStream, intensity: float) -> void:
	var player := AudioStreamPlayer.new()
	add_child(player)
	player.stream = stream
	player.finished.connect(player.queue_free)
	player.play()
	sound_played.emit(id, intensity)


func _stop_music() -> void:
	_fade_left = 0.0
	_music.volume_linear = 0.0
	_music.stop()
	_music.stream = null


func _request_music(track: String) -> void:
	_requested = track
	var complete := _music_loaded.bind(track, _phase, _match_key, _session)
	_track_loader.call(DuelVisuals.music_path(track), complete)


func _load_track(path: String, complete: Callable) -> void:
	if _loading.has(path):
		_loading[path] = complete
		return
	if OS.has_feature("web"):
		complete.call(load(path) if ResourceLoader.exists(path) else null)
		return
	if FileAccess.file_exists(path) and ResourceLoader.exists(path):
		if ResourceLoader.load_threaded_request(path, "AudioStreamMP3") == OK:
			_loading[path] = complete
			return
	complete.call(null)


func _music_loaded(
	stream: AudioStream,
	track: String,
	phase: DuelMatch.Phase,
	key: String,
	session: int,
) -> void:
	if not _current(phase, key, session) or _requested != track:
		return
	_requested = ""
	var opening := track == "champion_now"
	if not opening and _consumed != key:
		return
	if stream == null or stream.get_length() <= 0.0:
		if not opening:
			_cue("matchWin" if track == "victory_lap" else "matchLose")
		return
	if stream is AudioStreamMP3:
		stream.loop = opening
	elif stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD if opening else AudioStreamWAV.LOOP_DISABLED
	_music.stream = stream
	_music.volume_linear = MUSIC_GAIN[track]
	_music.play()
	sound_played.emit(track, 1.0)


class Motion extends AudioStreamPlayer:
	var voice: DuelSounds.Slide
	var fade_left := 0.0
	var _playback: AudioStreamGeneratorPlayback


	func start(item_id: String, speed: float) -> void:
		voice = DuelSounds.Slide.new(item_id)
		voice.set_speed(speed)
		var generator := AudioStreamGenerator.new()
		generator.mix_rate = DuelSounds.RATE
		generator.buffer_length = 0.04
		playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		stream = generator
		play()
		_playback = get_stream_playback() as AudioStreamGeneratorPlayback
		fill()


	func fill() -> void:
		if _playback == null or voice == null:
			return
		var count := _playback.get_frames_available()
		if count > 0:
			_playback.push_buffer(render_frames(count))


	func render_frames(count: int) -> PackedVector2Array:
		if voice == null or count <= 0:
			return PackedVector2Array()
		return voice.render(count)
