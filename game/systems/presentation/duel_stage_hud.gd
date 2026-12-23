class_name DuelStageHud
extends Control

signal action(key: String)
signal ui_tapped
signal tutorial_advanced(manual: bool, step_index: int)
signal mute_toggled(muted: bool)
signal vs_cue(cue_name: String)

const UI := preload("res://systems/presentation/duel_visuals.gd")
const PHASE := DuelMatch.Phase
const SIDE := DuelMatch.Side
const ICONS := preload("res://assets/ui/duel_controls.svg")
const SKIN := preload("res://systems/presentation/duel_hud_skin.gd")
const TIPS := [
	"向上拖动试试",
	"点选物品后，可点右下「朝向」切换摆放方向。",
	"确定出战时，拖到底部黄色区域即可确认。",
	"先赢 %d 轮获胜，每件物品只能出场一次。" % DuelMatch.WINS,
]
const EMOTE_ICONS := { "★ ★": "crown", "晕…": "dizzy", "?!": "shock", "汗…": "sweat", "…？": "dots" }
const TIP_SECONDS := 11.0
const OPENING_CUES := [
	[DuelOpeningFilm.WARMUP + 0.25, "piggy_bank"],
	[DuelOpeningFilm.WARMUP + 0.45, "piggy_bank"],
	[DuelOpeningFilm.WARMUP + 1.20, "penguin_tumbler"],
	[DuelOpeningFilm.WARMUP + 2.08, "plunger"],
	[DuelOpeningFilm.WARMUP + 2.72, "soap"],
	[DuelOpeningFilm.WARMUP + 2.90 + 0.40 * 14 / 34, "stapler"],
	[DuelOpeningFilm.WARMUP + 2.90 + 0.40 * 31 / 34, "stapler"],
	[DuelOpeningFilm.HERO + 0.15, "startle"],
	[DuelOpeningFilm.PICKUP, "lift"],
	[DuelOpeningFilm.OPEN, "gate"],
	[DuelOpeningFilm.OPEN + 0.08, "startle"],
	[DuelOpeningFilm.FALL, "drop"],
	[DuelOpeningFilm.FALL + 19.0 / 30.0, "rush"],
	[DuelOpeningFilm.FALL + 40.0 / 30.0, "rubber_ball"],
	[DuelOpeningFilm.FALL + 64.0 / 30.0, "rubber_ball"],
	[DuelOpeningFilm.VICTORY, "demo_win"],
	[DuelOpeningFilm.VICTORY + 0.72, "rubber_ball"],
	[DuelOpeningFilm.VICTORY + 1.03, "rubber_ball"],
]

const CLOCK_EPSILON := 1e-9
const DURATIONS := { PHASE.REVEAL: 1.1, PHASE.ROUND_RESULT: 2.5, PHASE.SAME_CELL: 3.2 }

var reduced_motion := false
var safe_insets := Vector4.ZERO:
	set(value):
		if safe_insets != value:
			safe_insets = value
			_build()
var muted := false
var waiting_for_audio := false
var split_window := Vector2.ZERO
## 只接受已验证的 Godot 对局表，键为玩家 ID + "__" + 对手 ID，值为玩家胜率（0–1）。
var winrate_table: Dictionary = { }
var _pending_rect := Rect2()
var _drag_zone := ""
var _view: Dictionary = { }
var _selection: Dictionary = { }
var _can_start := false
var _stage := -1
var _clock := 0.0
var _advance_sent := false
var _table_time := 0.0
var _tip := 0
var _tip_time := 0.0
var _wall_at := [INF, INF]
var _countdown := 0.0
var _live := Vector2.ZERO
var _layout: Dictionary
var _header: Rect2
var _safe: Rect2
var _retry := false
var _body: Font
var _title: Font
var _display: Font
var _content := Control.new()
var _layout_builder := DuelHudLayout.new()
var _pose_slot := Control.new()
var _drop := Control.new()
var _portraits: Array[Control] = []
var _moods := ["", ""]
var _pulse_age := [INF, INF]
var _bubble := ""
var _bubble_age := 0.0
var _timeline: Dictionary = { }
var _roll_sent := false
var _slam_sent := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_body = UI.font("rubik", 600)
	_title = UI.font("rubik", 700)
	_display = UI.font("fredoka", 700)
	for layer: Control in [_drop, _content, _pose_slot]:
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(layer)
	_drop.hide()
	_pose_slot.hide()
	resized.connect(_build)
	_build()


func pose_slot() -> Control:
	return _pose_slot


func pose_anchor_rect() -> Rect2:
	if _layout.is_empty():
		return DuelHudLayout.layout(size, safe_insets).pose
	return _layout.pose


func safe_rect() -> Rect2:
	if _layout.is_empty():
		return DuelHudLayout.layout(size, safe_insets).safe
	return _layout.safe


func drop_zone_slot() -> Control:
	return _drop


func present(view: Dictionary, selection: Dictionary = { }, can_start: bool = false) -> void:
	var changed: bool = (
		_stage != view.phase or _view.get("attempt") != view.attempt
		or _view.get("match_id") != view.get("match_id")
	)
	var rebuild: bool = (
		changed or can_start != _can_start or selection.get("locked") != _selection.get("locked")
		or selection.get("held") != _selection.get("held")
	)
	_view = view
	_selection = selection
	_can_start = can_start
	if changed:
		_pending_rect = Rect2()
		_drag_zone = ""
		if view.phase == PHASE.TABLETOP and _stage != PHASE.CONFIRM:
			_table_time = 0
		_stage = view.phase
		_clock = 0.0
		_advance_sent = false
		_wall_at = [INF, INF]
		_live = Vector2.ZERO
		_retry = false
		if _stage == PHASE.VS:
			_timeline = DuelHudCues.vs_timeline(view.is_rematch)
			_roll_sent = false
			_slam_sent = false
			vs_cue.emit("goal_line")
		if _stage == PHASE.PREPARE:
			_countdown = 8 if view.round_number == 1 else 5
		var returning: bool = view.is_rematch or not view.history.is_empty()
		if returning or _stage in [PHASE.CONFIRM, PHASE.REVEAL]:
			_tip = TIPS.size()
		if _stage in [PHASE.MENU, PHASE.VS]:
			_moods = ["", ""]
			_pulse_age = [INF, INF]
	if rebuild:
		_build()
	else:
		_update_faces()


func opening_time() -> float:
	return _clock


func seek_opening(seconds: float) -> void:
	if _stage != PHASE.VS or _view.is_rematch:
		return
	_clock = clampf(seconds, 0.0, DuelOpeningFilm.END)
	_roll_sent = _clock * 1000 >= _timeline.roll
	_slam_sent = _clock * 1000 >= _timeline.roll + _timeline.hold + _timeline.reveal_delay
	_update_dynamic()


func update_opening(film: DuelOpeningFilm, hero: Vector3, pixels: DuelPixelViewport) -> void:
	var overlay := _content.get_node("DemoOverlay") as DuelOpeningOverlay
	overlay.visible = _clock >= DuelOpeningFilm.PICKUP
	if overlay.visible:
		overlay.present(_clock, film, hero, pixels, reduced_motion)


func advance_time(seconds: float) -> void:
	if not is_finite(seconds) or seconds < 0 or _stage < 0 or not is_node_ready():
		return
	var previous := _clock
	_clock += seconds
	_bubble_age += seconds
	for lane: int in 2:
		_pulse_age[lane] += seconds
	if _stage in [PHASE.TABLETOP, PHASE.CONFIRM]:
		_table_time += seconds
	if _stage == PHASE.TABLETOP and _tip < TIPS.size():
		_tip_time += seconds
		while _tip_time + CLOCK_EPSILON >= TIP_SECONDS and _tip < TIPS.size():
			_next_tip(false)
	_update_dynamic()
	if _stage == PHASE.VS and not _view.is_rematch:
		for cue: Array in OPENING_CUES:
			if previous < cue[0] and _clock >= cue[0]:
				vs_cue.emit(cue[1])
	var duration: float = _timeline.duration if _stage == PHASE.VS else DURATIONS.get(_stage, INF)
	if _clock + CLOCK_EPSILON >= duration and not _advance_sent:
		_advance_sent = true
		action.emit("advance")


func set_countdown(seconds: float) -> void:
	_countdown = maxf(0, seconds)
	if _stage == PHASE.PREPARE:
		_update_countdown()


func update_race(player: Dictionary, ai: Dictionary) -> void:
	if _stage != PHASE.RACING:
		return
	var player_s: Variant = player.get("s", NAN)
	var ai_s: Variant = ai.get("s", NAN)
	if (
		player.get("anomaly", false) or ai.get("anomaly", false)
		or not (player_s is float or player_s is int) or not (ai_s is float or ai_s is int)
		or not is_finite(player_s) or not is_finite(ai_s)
	):
		return
	_live = Vector2(player_s, ai_s)
	if player.get("hit_wall", false) and is_inf(_wall_at[0]):
		_wall_at[0] = _clock
	if ai.get("hit_wall", false) and is_inf(_wall_at[1]):
		_wall_at[1] = _clock
	_update_race()
	_update_faces()


func show_retry() -> void:
	if _stage == PHASE.RACING and not _retry:
		_retry = true
		_layout_builder.retry_card()


func set_muted(enabled: bool) -> void:
	muted = enabled
	var hint := _content.get_node_or_null("SoundHint") as Control
	if hint != null:
		hint.visible = waiting_for_audio and not muted
	var button := _content.get_node_or_null("Mute") as Button
	if button != null:
		var icon := AtlasTexture.new()
		icon.atlas = ICONS
		icon.region = Rect2(96 if muted or waiting_for_audio else 64, 0, 32, 32)
		button.icon = icon
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.tooltip_text = "开启声音" if waiting_for_audio else ("取消静音" if muted else "静音")
		button.accessibility_name = button.tooltip_text


func matchup_rates(player: String, ai: String) -> Vector2i:
	return DuelHudCues.matchup_rates(winrate_table, player, ai)


func set_pending_rect(rect: Rect2) -> void:
	if _stage == PHASE.CONFIRM and _pending_rect != rect:
		_pending_rect = rect
		_build()


func set_drag_zone(zone: String) -> void:
	if _drag_zone == zone:
		return
	_drag_zone = zone
	if _stage == PHASE.TABLETOP:
		_build()


func _pressed(key: String) -> void:
	# Web 首次手势由 Godot 恢复音频，不能在同一点击上再次静音。
	if waiting_for_audio:
		waiting_for_audio = false
		set_muted(false)
		if key == "mute":
			ui_tapped.emit()
			return
	ui_tapped.emit()
	match key:
		"mute":
			set_muted(not muted)
			mute_toggled.emit(muted)
		"tutorial":
			_next_tip(true)
		_:
			action.emit(key)


func _next_tip(manual: bool) -> void:
	var next := DuelHudCues.next_tip(_tip, _tip_time, manual, TIPS.size())
	_tip = next.index
	_tip_time = next.time
	_update_dynamic()
	tutorial_advanced.emit(manual, next.completed)


func _build() -> void:
	if _stage < 0 or not is_node_ready() or size.x < 1 or size.y < 1:
		return
	_portraits.clear()
	for child: Node in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_content.size = size
	_content.modulate = Color.WHITE
	_layout = DuelHudLayout.layout(size, safe_insets)
	_header = _layout.header
	_safe = _layout.safe
	_pose_slot.position = Vector2.ZERO
	_pose_slot.size = size
	_pose_slot.visible = _stage in [PHASE.TABLETOP, PHASE.PREPARE]
	_drop.size = size
	_drop.visible = _stage == PHASE.TABLETOP
	_layout_builder.bind(
		_content,
		_body,
		_title,
		_display,
		_layout,
		_header,
		_safe,
		_view,
		_selection,
		_can_start,
		_stage,
		Callable(self, "_pressed"),
		reduced_motion,
		TIPS,
		winrate_table,
		_pose_slot,
		_pending_rect,
		_tip,
		_drag_zone,
	)
	if _stage not in [PHASE.MENU, PHASE.VS, PHASE.MATCH_RESULT]:
		_layout_builder.scoreboard()
	if _stage not in [PHASE.VS, PHASE.MATCH_RESULT]:
		_layout_builder.button(
			"mute",
			"",
			_layout.menu_mute if _stage == PHASE.MENU else _layout.mute,
		)
		set_muted(muted)
	match _stage:
		PHASE.MENU:
			if waiting_for_audio:
				var mute_rect: Rect2 = _layout.menu_mute
				var hint := _layout_builder.bar(
					Rect2(mute_rect.position - Vector2(84, -8), Vector2(76, 28))
				)
				hint.name = "SoundHint"
				_layout_builder.label("开启声音", Rect2(Vector2.ZERO, hint.size), 12, Color.WHITE, hint)
			var width := minf(_header.size.x * 0.76, size.y * 0.3)
			_layout_builder.art(
				UI.TITLE,
				"重力对决",
				_layout_builder.centered(width, _safe.position.y + 48, width * 0.46),
			)
			_layout_builder.button(
				"start",
				"开始对决",
				_layout_builder.centered(200, _safe.end.y - 52, 48),
				true,
			)
		PHASE.VS:
			_layout_builder.intro()
		PHASE.TABLETOP, PHASE.CONFIRM:
			if (
				not _view.history.is_empty() and _stage == PHASE.TABLETOP
				and _selection.get("held", "").is_empty()
			):
				_layout_builder.used_strip()
			if _stage == PHASE.TABLETOP:
				_layout_builder.tabletop()
			else:
				_layout_builder.confirm()
		PHASE.REVEAL, PHASE.PREPARE:
			_layout_builder.winrates()
		PHASE.RACING:
			if _retry:
				_layout_builder.retry_card()
		PHASE.ROUND_RESULT:
			_layout_builder.round_result()
		PHASE.SAME_CELL:
			_layout_builder.same_cell()
		PHASE.MATCH_RESULT:
			_layout_builder.match_result()
	_portraits = _layout_builder.portraits
	split_window = _layout_builder.split_window
	_update_dynamic()


func _update_dynamic() -> void:
	if _content.get_child_count() == 0:
		return
	_update_faces()
	match _stage:
		PHASE.VS:
			var intro_state := _layout_builder.update_intro(
				_clock,
				_timeline,
				reduced_motion,
				_roll_sent,
				_slam_sent,
				Callable(self, "_emit_vs_cue"),
			)
			_roll_sent = intro_state.roll_sent
			_slam_sent = intro_state.slam_sent
		PHASE.TABLETOP:
			_layout_builder.update_tip(_tip, _tip_time, TIPS)
		PHASE.REVEAL:
			_update_winrates()
		PHASE.PREPARE:
			_update_countdown()
		PHASE.RACING:
			_update_race()
		PHASE.ROUND_RESULT:
			_update_round_result()


func _update_faces() -> void:
	if _portraits.is_empty():
		return
	var rates := Vector2i(-1, -1)
	if _stage in [PHASE.REVEAL, PHASE.PREPARE]:
		rates = matchup_rates(_view.revealed.player, _view.revealed.ai)
	for lane: int in 2:
		var mood := DuelPresentation.derive_emotion(
			_view,
			lane == 0,
			_table_time,
			_selection.get("locked", false),
			rates[lane] / 100.0,
			is_finite(_wall_at[1]),
		)
		var slot := _portraits[lane]
		if mood != _moods[lane] or slot.get_child_count() == 0:
			if mood != _moods[lane]:
				_pulse_age[lane] = INF if _moods[lane].is_empty() or reduced_motion else 0.0
			_moods[lane] = mood
			if slot.get_child_count() > 0:
				var old := slot.get_child(0)
				slot.remove_child(old)
				old.queue_free()
			slot.add_child(
				UI.avatar(
					lane == 0,
					mood,
					int(slot.size.x),
					DuelPresentation.avatar_for(_view.nickname),
				)
			)
		var portrait := slot.get_child(0) as Control
		portrait.scale = Vector2.ONE * UI.pulse_scale(_pulse_age[lane], reduced_motion)
	var bubble := _content.get_node_or_null("Bubble") as SKIN.ComicBubble
	if bubble == null:
		return
	var age := _clock
	if _stage == PHASE.PREPARE:
		age += DURATIONS[PHASE.REVEAL]
	if _stage == PHASE.RACING:
		age = _clock - _wall_at[1] if is_finite(_wall_at[1]) else INF
	var info := DuelPresentation.derive_bubble(_view, _table_time, age, rates.y / 100.0)
	var message: String = info.get("text", "")
	var key: String = info.get("icon", "") + message
	bubble.visible = not key.is_empty()
	if not bubble.visible:
		_bubble = ""
		return
	if _bubble != key or not bubble.has_theme_stylebox_override("normal"):
		if _bubble != key:
			_bubble_age = 0.0
		_bubble = key
		var symbol := "shock" if info.get("icon", "") == "?!" else ""
		if info.priority == 2:
			symbol = ["", "search", "dots", "check"][_view.ai_status]
			message = message.replace(" · ", " ")
		elif info.priority == 3:
			symbol = EMOTE_ICONS.get(message, "")
			message = ""
		var right := _header.end.x
		var y := _header.position.y + 14
		var available := 28.0
		if bubble.attached:
			var left := _content.get_node_or_null("RampHint") as Control
			if left == null:
				left = _content.get_node_or_null("ItemTip") as Control
			if left == null:
				left = _content.get_node("Round") as Control
			right = _layout.column.end.x
			available = right - left.get_rect().end.x - 4
			y = _layout.mute.get_center().y
		bubble.display(message, symbol, right, y, available)
	var progress := minf(1, _bubble_age / 0.26)
	var pop := 1.0 - 0.22 * cos(progress * PI * 1.4) * pow(1.0 - progress, 2)
	bubble.scale = Vector2.ONE * (1.0 if reduced_motion else pop)


func _emit_vs_cue(cue_name: String) -> void:
	vs_cue.emit(cue_name)


func _update_winrates() -> void:
	var bar := _content.get_node_or_null("Rate") as Panel
	if bar == null or reduced_motion:
		return
	var rates := matchup_rates(_view.revealed.player, _view.revealed.ai)
	var extra := 1.0 - smoothstep(0.65, DURATIONS[PHASE.REVEAL], _clock)
	bar.size.y = 50 + 20 * extra
	bar.get_node("PlayerRate").position.y = 2 + 5 * extra
	bar.get_node("OpponentRate").position.y = 2 + 5 * extra
	var track := bar.get_node("Track") as Panel
	track.position.y = 20 + 6 * extra
	track.size.y = 6 + 8 * extra
	var ratio := lerpf(0.5, rates.x / 100.0, smoothstep(0, 0.5, _clock))
	track.get_node("Fill").size = Vector2(track.size.x * ratio, track.size.y)
	bar.get_node("Note").position.y = track.get_rect().end.y + 2 + 2 * extra


func _update_countdown() -> void:
	var label := _content.get_node("Countdown") as Label
	label.text = "%ds" % ceili(_countdown)
	var urgent := _countdown <= 3.0
	label.add_theme_color_override("font_color", UI.UPSET if urgent else UI.YELLOW)
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * (
		1.0 + 0.09 * sin(_clock * TAU * 2.0) if urgent and not reduced_motion else 1.0
	)
	var lights := _content.get_node_or_null("StartLights") as SKIN.StartLights
	if lights != null:
		var lit := DuelHudCues.start_lights_lit(_countdown)
		lights.visible = lit > 0
		lights.display(lit, DuelHudCues.start_light_pulse(_countdown, reduced_motion))


func _update_race() -> void:
	var lead := _live.x - _live.y
	var leader := "玩家" if lead > 0 else "对手"
	_content.get_node("Lead").text = (
		"并驾齐驱"
		if absf(lead) < 0.15
		else "%s领先 %.1fu" % [leader, absf(lead)]
	)
	for lane: int in 2:
		_content.get_node("Lane%d" % lane).text = "%.1fu" % (DuelMatch.FINISH - _live[lane])
		var cue := _content.get_node_or_null("WallCue%d" % lane) as Control
		var ring := _content.get_node_or_null("WallRing%d" % lane) as SKIN.WallRing
		var age: float = _clock - _wall_at[lane]
		var active := (
			is_finite(_wall_at[lane]) and age >= 0.0 and age < DuelHudCues.WALL_CUE_DURATION
		)
		if cue != null:
			cue.visible = active
			if active:
				if reduced_motion:
					cue.scale = Vector2.ONE
					cue.modulate.a = 1.0
				else:
					var pop := 1.0 + 0.10 * sin(PI * clampf(age / 0.18, 0.0, 1.0))
					cue.scale = Vector2.ONE * pop
					cue.modulate.a = (
						1.0
						- smoothstep(
							DuelHudCues.WALL_CUE_DURATION - 0.25,
							DuelHudCues.WALL_CUE_DURATION,
							age,
						)
					)
		if ring != null:
			ring.visible = active
			if active:
				var ring_alpha := (
					1.0
					if reduced_motion
					else 1.0 - smoothstep(0.4, DuelHudCues.WALL_CUE_DURATION, age)
				)
				ring.display(ring_alpha)


func _update_round_result() -> void:
	var card := _content.get_node_or_null("Result") as Control
	if card == null:
		return
	card.modulate.a = 1.0 if reduced_motion else smoothstep(0.0, 0.45, _clock)
	var result: Dictionary = _view.round_result
	var verdict := card.get_node_or_null("Verdict") as Control
	if verdict != null:
		verdict.scale = Vector2.ONE * (
			DuelHudCues.beat_scale(_clock, DuelHudCues.RESULT_VERDICT_BEAT, reduced_motion)
			if DuelHudCues.has_round_winner(result)
			else 1.0
		)
	var wall_badge := card.get_node_or_null("BadgeWall") as Control
	if wall_badge != null:
		wall_badge.scale = Vector2.ONE * DuelHudCues.beat_scale(
			_clock,
			DuelHudCues.RESULT_WALL_BEAT,
			reduced_motion,
		)
	var upset_badge := card.get_node_or_null("BadgeUpset") as Control
	if upset_badge != null:
		var upset_beat := (
			DuelHudCues.RESULT_UPSET_AFTER_WALL_BEAT
			if wall_badge != null
			else DuelHudCues.RESULT_UPSET_DIRECT_BEAT
		)
		upset_badge.scale = Vector2.ONE * DuelHudCues.beat_scale(_clock, upset_beat, reduced_motion)
