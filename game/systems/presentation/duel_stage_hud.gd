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
	"先赢 %d 轮获胜。每轮出场 1 件，\n离挡板更近者得分。" % DuelMatch.WINS,
	"拖动物品，感受不同的轻重与惯性。",
	"拿起试玩不等于最终选择。",
	"将物品拖入底部准备区确认出场。",
]
const EMOTE_ICONS := { "★ ★": "crown", "晕…": "dizzy", "?!": "shock", "汗…": "sweat", "…？": "dots" }
const TIP_SECONDS := 11.0
# 60 Hz 累加会使 2.2 s 等整帧边界略小于目标，避免提示和阶段切换迟一帧。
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
var _view: Dictionary = { }
var _selection: Dictionary = { }
var _can_start := false
var _stage := -1
var _clock := 0.0
var _advance_sent := false
var _table_time := 0.0
var _tip := 0
var _tip_time := 0.0
var _wall_at := INF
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
var _ball := Control.new()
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
	for layer: Control in [_drop, _content, _ball]:
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(layer)
	_drop.hide()
	_ball.hide()
	resized.connect(_build)
	_build()


func trackball_slot() -> Control:
	return _ball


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
		if view.phase == PHASE.TABLETOP and _stage != PHASE.CONFIRM:
			_table_time = 0
		_stage = view.phase
		_clock = 0.0
		_advance_sent = false
		_wall_at = INF
		_live = Vector2.ZERO
		_retry = false
		if _stage == PHASE.VS:
			_timeline = DuelPresentation.vs_timeline(view.is_rematch)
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


## 由入口用同一时钟驱动，计时完成只发一次 advance，推进权属于 DuelMatch。
func advance_time(seconds: float) -> void:
	if not is_finite(seconds) or seconds < 0 or _stage < 0 or not is_node_ready():
		return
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
	if ai.hit_wall and is_inf(_wall_at):
		_wall_at = _clock
	_update_race()
	_update_faces()


func show_retry() -> void:
	if _stage == PHASE.RACING and not _retry:
		_retry = true
		_retry_card()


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
	var invalid := Vector2i(-1, -1)
	if (
		winrate_table.is_empty() or not DuelItems.can_simulate(player)
		or not DuelItems.can_simulate(ai)
	):
		return invalid
	var probability: Variant = winrate_table.get(player + "__" + ai)
	if not probability is float and not probability is int:
		return invalid
	if not is_finite(probability) or probability < 0 or probability > 1:
		return invalid
	if player == ai:
		return Vector2i(50, 50)
	# 先取整胜率较低的一侧，避免对手 30.5% 被玩家 69.5% 的取整吞掉。
	if probability > 0.5:
		var opponent := roundi(100.0 - probability * 100.0)
		return Vector2i(100 - opponent, opponent)
	var percentage := roundi(probability * 100.0)
	return Vector2i(percentage, 100 - percentage)


## 物品跟手有惯性。手指先进入选区时，弹窗避开冻结的物品，不修改它的位姿。
func set_pending_rect(rect: Rect2) -> void:
	if _stage == PHASE.CONFIRM and _pending_rect != rect:
		_pending_rect = rect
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
	var completed := _tip
	_tip += 1
	_tip_time = 0.0 if manual else maxf(0.0, _tip_time - TIP_SECONDS)
	_update_tip()
	tutorial_advanced.emit(manual, completed)


func _build() -> void:
	if _stage < 0 or not is_node_ready() or size.x < 1 or size.y < 1:
		return
	_portraits.clear()
	for child: Node in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_content.size = size
	_content.modulate = Color.WHITE
	_layout = UI.layout(size, safe_insets)
	_header = _layout.header
	_safe = _layout.safe
	_ball.position = _layout.trackball.position
	_ball.size = _layout.trackball.size
	_ball.visible = _stage in [PHASE.TABLETOP, PHASE.PREPARE]
	_drop.size = size
	_drop.visible = _stage == PHASE.TABLETOP
	if _stage not in [PHASE.MENU, PHASE.VS, PHASE.MATCH_RESULT]:
		_scoreboard()
	if _stage not in [PHASE.VS, PHASE.MATCH_RESULT]:
		_button("mute", "", _layout.menu_mute if _stage == PHASE.MENU else _layout.mute)
		set_muted(muted)
	match _stage:
		PHASE.MENU:
			if waiting_for_audio:
				var mute_rect: Rect2 = _layout.menu_mute
				var hint := _bar(Rect2(mute_rect.position - Vector2(84, -8), Vector2(76, 28)))
				hint.name = "SoundHint"
				_label("开启声音", Rect2(Vector2.ZERO, hint.size), 12, Color.WHITE, hint)
			var width := minf(_header.size.x * 0.76, size.y * 0.3)
			_art(UI.TITLE, "重力对决", _centered(width, _safe.position.y + 48, width * 0.46))
			_button("start", "开始对决", _centered(200, _safe.end.y - 52, 48), true)
		PHASE.VS:
			_intro()
		PHASE.TABLETOP, PHASE.CONFIRM:
			if (
				not _view.history.is_empty() and _stage == PHASE.TABLETOP
				and _selection.get("held", "").is_empty()
			):
				_used_strip()
			if _stage == PHASE.TABLETOP:
				_tabletop()
			else:
				_confirm()
		PHASE.REVEAL, PHASE.PREPARE:
			_winrates()
		PHASE.RACING:
			if _retry:
				_retry_card()
		PHASE.ROUND_RESULT:
			_round_result()
		PHASE.SAME_CELL:
			_same_cell()
		PHASE.MATCH_RESULT:
			_match_result()
	_update_dynamic()


func _update_dynamic() -> void:
	if _content.get_child_count() == 0:
		return
	_update_faces()
	match _stage:
		PHASE.VS:
			_update_intro()
		PHASE.TABLETOP:
			_update_tip()
		PHASE.REVEAL:
			_update_winrates()
		PHASE.PREPARE:
			_update_countdown()
		PHASE.RACING:
			_update_race()
		PHASE.ROUND_RESULT:
			if not reduced_motion:
				_content.get_node("Result").modulate.a = smoothstep(0.0, 0.45, _clock)


func _scoreboard() -> void:
	var racing := _stage == PHASE.RACING
	var diameter := 56 if racing else 64
	var center := _header.get_center()
	var ribbon := _header.grow_individual(-28, -10, -28, -10)
	_place(SKIN.ScoreRibbon.new(), ribbon)
	var timed := _stage == PHASE.PREPARE
	var middle := center.x
	if not racing:
		var name_width := _text_width(_view.nickname, 11)
		middle = minf(center.x, _header.end.x - diameter - name_width - 38)
		_score_value(Vector2(middle, center.y - 10 if timed else center.y), 16 if timed else 22)
		if timed:
			var timer := _label("", Rect2(middle - 30, center.y, 60, 20), 16, UI.YELLOW)
			timer.name = "Countdown"
			SKIN.shadow(timer)
		var tool_x := maxf(_header.position.x, _layout.mute.end.x + 8)
		var round_rect := Rect2(tool_x, _layout.mute.position.y + 10, 58, 24)
		_bar(round_rect, UI.LINE, UI.INDIGO)
		_label("第 %d 局" % _view.round_number, round_rect, 12, Color.WHITE).name = "Round"
	for lane: int in 2:
		var player := lane == 0
		var color := UI.SKY if player else UI.ORANGE
		var x := _header.position.x if player else _header.end.x - diameter
		_add_face(Vector2(x, center.y - diameter / 2.0), diameter)
		if racing:
			var value := str(_view.player_score if player else _view.ai_score)
			_label(
				value,
				Rect2(x + diameter if player else x - 22, center.y - 16, 22, 32),
				16,
				color,
			)
		else:
			var start := x + diameter + 8 if player else middle + 30
			var end := middle - 30 if player else x - 8
			var rect := Rect2(start, center.y - 14, end - start, 28)
			var title := _label(
				"玩家" if player else _view.nickname,
				rect,
				14 if player else 12,
				color,
			)
			var align := HORIZONTAL_ALIGNMENT_LEFT if player else HORIZONTAL_ALIGNMENT_RIGHT
			title.horizontal_alignment = align
	if racing:
		var lead := _label("", Rect2(center.x - 90, center.y - 23, 180, 24), 16, UI.YELLOW)
		lead.name = "Lead"
		SKIN.shadow(lead)
		var row := Rect2(center.x - 90, center.y + 2, 69, 18)
		_label("距终点：玩家", row, 11, UI.MUTED)
		row.position.x += 69
		row.size.x = 36
		_label("", row, 11, UI.MUTED).name = "Lane0"
		row.position.x += 36
		row.size.x = 39
		_label("· 对手", row, 11, UI.MUTED)
		row.position.x += 39
		row.size.x = 36
		_label("", row, 11, UI.MUTED).name = "Lane1"
	if _stage != PHASE.SAME_CELL:
		var bubble := SKIN.ComicBubble.new()
		bubble.name = "Bubble"
		bubble.attached = _stage in [PHASE.TABLETOP, PHASE.CONFIRM, PHASE.REVEAL, PHASE.PREPARE]
		bubble.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bubble.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bubble.clip_text = false
		bubble.add_theme_color_override("font_color", UI.INK)
		if _title != null:
			bubble.add_theme_font_override("font", _title)
		_place(bubble, Rect2())


func _add_face(at: Vector2, diameter: float) -> void:
	var face := Control.new()
	_place(face, Rect2(at, Vector2.ONE * diameter))
	_portraits.append(face)


func _score_value(center: Vector2, px: int) -> void:
	var stride := roundf(px * 0.75)
	for i: int in 3:
		var rect := Rect2(center.x + (i - 1.5) * stride, center.y - px * 0.625, stride, px * 1.25)
		_label(
			[str(_view.player_score), ":", str(_view.ai_score)][i],
			rect,
			px,
			[UI.SKY, UI.MUTED, UI.ORANGE][i],
		)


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
			is_finite(_wall_at),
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
		age = _clock - _wall_at if is_finite(_wall_at) else INF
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
			var left := _content.get_node_or_null("ItemTip") as Control
			if left == null:
				left = _content.get_node("Round") as Control
			right = _layout.column.end.x
			available = right - left.get_rect().end.x - 4
			y = _layout.mute.get_center().y
		bubble.display(message, symbol, right, y, available)
	var progress := minf(1, _bubble_age / 0.26)
	var pop := 1.0 - 0.22 * cos(progress * PI * 1.4) * pow(1.0 - progress, 2)
	bubble.scale = Vector2.ONE * (1.0 if reduced_motion else pop)


func _intro() -> void:
	var middle := _safe.get_center().x
	var goal_y := _safe.end.y - 120
	var center := (goal_y + _safe.position.y) * 0.5
	_panel(Rect2(Vector2.ZERO, size), Color(UI.INK, 0.68), 0)
	var reel := _panel(Rect2(middle - 48, center - 48, 96, 96), UI.ORANGE, 48)
	reel.name = "Reel"
	reel.clip_contents = true
	reel.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var ids := DuelPresentation.reel_for(_view.nickname, reduced_motion)
	for id: int in ids:
		reel.add_child(UI.avatar(false, "calm", 96, id))
	for matching: bool in [true, false]:
		var nameplate := _label(
			"匹配对手中…" if matching else _view.nickname,
			_row(0, 32),
			22,
			UI.ORANGE,
		)
		nameplate.name = "Matching" if matching else "Opponent"
		SKIN.shadow(nameplate)
	var entrance := Control.new()
	_place(entrance, Rect2(middle - 130, center - 46, 260, 222))
	entrance.name = "Versus"
	entrance.pivot_offset = Vector2(130, 46)
	SKIN.shadow(_label("VS", Rect2(0, 0, 260, 46), 36, UI.YELLOW, entrance))
	var format_rect := Rect2(84, 54, 92, 26)
	_panel(format_rect, UI.INDIGO, 13, entrance, UI.LINE)
	var wins := _numeral(DuelMatch.WINS)
	var format_text := "%s局%s胜" % [_numeral(2 * DuelMatch.WINS - 1), wins]
	_label(format_text, format_rect, 12, Color.WHITE, entrance)
	var player := UI.avatar(true, "calm", 96)
	player.position = Vector2(82, 94)
	entrance.add_child(player)
	SKIN.shadow(_label("玩家", Rect2(0, 192, 260, 30), 22, UI.SKY, entrance))
	var goal := Control.new()
	var width := minf(_layout.column.size.x, 284)
	_place(goal, _centered(width, goal_y, 120))
	goal.name = "Goal"
	_art(UI.GOAL, "游戏目标", Rect2(0, 0, width, 28), goal)
	var rules := ["选择一个物品，放上滑道", "谁的物品滑得更远就赢得一分", "先取得%s分获胜！所有物品只能出场一次" % wins]
	for i: int in 3:
		var y := 36 + 29 * i
		var index := Rect2(0, y + 2, 20, 20)
		_panel(index, UI.INDIGO, 10, goal, UI.INK)
		_label(str(i + 1), index, 12, UI.YELLOW, goal)
		var rule := _label(rules[i], Rect2(28, y, width - 28, 24), 14, Color.WHITE, goal)
		rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		rule.add_theme_constant_override("outline_size", 4)
		rule.add_theme_color_override("font_outline_color", UI.INK)


func _numeral(n: int) -> String:
	return "零一两三四五六七八九十"[n] if n <= 10 else str(n)


func _update_intro() -> void:
	var ms := (_clock + CLOCK_EPSILON) * 1000.0
	var lock: float = _timeline.roll
	var move: float = lock + _timeline.hold
	var reveal: float = move + _timeline.reveal_delay
	var end: float = _timeline.duration * 1000
	var reel := _content.get_node("Reel") as Control
	var count := reel.get_child_count()
	var progress := clampf(ms / lock, 0, 1)
	var index := (count - 1) * (1.0 - pow(1.0 - progress, 2.0))
	for i: int in count:
		var slot := reel.get_child(i) as Control
		if reduced_motion:
			slot.modulate.a = maxf(0, 1.0 - absf(i - progress * (count - 1)))
		else:
			slot.position.y = (i - index) * 96
	var middle := (_safe.end.y - 120 + _safe.position.y) * 0.5
	var shift := (
		1.0
		if reduced_motion
		else 1.0 - pow(1.0 - clampf((ms - move) / _timeline.move, 0, 1), 4)
	)
	reel.position.y = lerpf(middle - 48, middle - 188, shift)
	for key: String in ["Opponent", "Matching"]:
		var nameplate := _content.get_node(key) as Label
		nameplate.position.y = reel.position.y + 100
		nameplate.visible = (ms >= lock) == (key == "Opponent")
	var versus := _content.get_node("Versus") as Control
	versus.visible = ms >= reveal
	var enter := 1.0 if reduced_motion else smoothstep(reveal, reveal + 380, ms)
	versus.modulate.a = enter
	versus.scale = Vector2.ONE * lerpf(0.92, 1.0, enter)
	_content.modulate.a = 1.0 - smoothstep(end - _timeline.fadeout, end, ms)
	if ms >= lock and not _roll_sent:
		_roll_sent = true
		vs_cue.emit("vs_roll")
	if ms >= reveal and not _slam_sent:
		_slam_sent = true
		vs_cue.emit("vs_slam")


func _tabletop() -> void:
	if _tip < TIPS.size():
		var rect: Rect2 = _layout.tutorial
		var card := _bar(rect, Color(UI.SKY, 0.65))
		card.name = "Tutorial"
		var width := rect.size.x - 96
		var title := _label("", Rect2(12, 0, width, 18), 12, UI.SKY, card)
		title.name = "TipStep"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var tip := _label("", Rect2(12, 21, width, 34), 11, Color.WHITE, card)
		tip.name = "Tip"
		tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		tip.add_theme_constant_override("line_spacing", 0)
		var button := _button(
			"tutorial",
			"下一条",
			Rect2(rect.size.x - 76, (rect.size.y - 48) * 0.5, 70, 44),
			false,
			card,
		)
		button.name = "Next"
		_panel(Rect2(12, rect.size.y - 4, rect.size.x - 24, 3), UI.SKY, 1, card).name = "Progress"
	var held: String = _selection.get("held", "")
	if not held.is_empty():
		var round_rect := (_content.get_node("Round") as Control).get_rect()
		var title := _item(held)
		var width := minf(_text_width(title, 12) + 20, 104)
		var badge := Rect2(round_rect.end.x + 6, round_rect.position.y - 1, width, 26)
		_bar(badge, UI.SKY, UI.INDIGO)
		_label(title, badge, 12, Color.WHITE).name = "ItemTip"


func _used_strip() -> void:
	var rect: Rect2 = _layout.history
	if size.x < 1200:
		rect.position.y = _ball.position.y + 4
		rect.size.x = _ball.position.x - 8 - rect.position.x
	_bar(rect)
	var caption := Rect2(rect.position, Vector2(56, rect.size.y))
	_label("已出场", caption, 12, UI.MUTED)
	var scroll := ScrollContainer.new()
	_place(scroll, rect.grow_individual(-56, 0, -8, 0))
	scroll.name = "Used"
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.mouse_filter = MOUSE_FILTER_STOP
	var strip := HBoxContainer.new()
	strip.size_flags_vertical = SIZE_EXPAND_FILL
	strip.add_theme_constant_override("separation", 6)
	scroll.add_child(strip)
	for result: Dictionary in _view.history:
		var value := ("%.2fu" if result.same_cell else "%.1fu") % result.player.remaining
		var title := _item(result.player.item) + " " + value
		var width := _text_width(title, 12) + 20
		var win: bool = result.winner == SIDE.PLAYER
		var cell := _panel(
			Rect2(0, 0, width, 26),
			UI.SKY if win else UI.INDIGO,
			13,
			strip,
			UI.SKY if win else UI.LINE,
		)
		cell.custom_minimum_size = cell.size
		cell.size_flags_vertical = SIZE_SHRINK_CENTER
		_label(title, Rect2(Vector2.ZERO, cell.size), 12, UI.INK if win else Color.WHITE, cell)


func _update_tip() -> void:
	var card := _content.get_node_or_null("Tutorial") as Control
	if card == null:
		return
	card.visible = _tip < TIPS.size()
	if card.visible:
		card.get_node("TipStep").text = "规则提示 %d/%d" % [_tip + 1, TIPS.size()]
		card.get_node("Tip").text = TIPS[_tip]
		card.get_node("Next").text = "知道了" if _tip == TIPS.size() - 1 else "下一条"
		card.get_node("Progress").scale.x = 1.0 - _tip_time / TIP_SECONDS


func _confirm() -> void:
	var padding := 8.0 if size.y <= 700 else 20.0
	var width := minf(_layout.column.size.x, 320)
	var height := 138 + 2 * padding
	var first: float = _layout.mute.end.y + 8
	var last := _safe.end.y - 6
	var top := roundf(size.y * 0.54 - height / 2)
	var compact := false
	if _pending_rect.has_area():
		var above := _pending_rect.position.y - 14
		var below := _pending_rect.end.y + 8
		if top + height > above and top < below:
			var before := above - first
			var after := last - below
			if maxf(before, after) < height:
				compact = true
				padding = 6
				height = 118
			top = above - height if before >= height else below
	top = clampf(top, first, last - height)
	var card := _card(_centered(width, top, height))
	card.name = "ConfirmCard"
	var question := "就用它出场？"
	var title := _item(_selection.pending)
	if compact:
		question = "就用%s出场？" % title
	_label(question, Rect2(0, padding, width, 28), 18 if compact else 22, UI.YELLOW, card)
	var title_width := _text_width(title, 16) + 24
	var name_rect := Rect2((width - title_width) / 2, padding + 32, title_width, 28)
	if not compact:
		_panel(name_rect, UI.YELLOW, 8, card)
		_label(title, name_rect, 16, UI.INK, card)
	else:
		padding -= 32
	_label("本轮确认后不能更换", Rect2(0, padding + 64, width, 18), 11, UI.MUTED, card)
	if _selection.locked:
		var waiting := Rect2(16, padding + 92, width - 32, 40)
		_panel(waiting, Color(UI.WIN, 0.16), 8, card, UI.WIN)
		_label("已确认，等待对手准备就绪…", waiting, 12, UI.WIN, card)
		return
	_button("cancel", "再想想", Rect2(width / 2 - 103, padding + 90, 82, 44), false, card)
	_button("confirm", "确认出场", Rect2(width / 2 - 11, padding + 88, 114, 48), true, card)


func _winrates() -> void:
	var pair: Dictionary = _view.revealed
	var rates := matchup_rates(pair.player, pair.ai)
	if rates.x < 0:
		return
	var bar := _bar(_row(124, 50))
	bar.name = "Rate"
	var width := bar.size.x - 24
	var row := Rect2(12, 2, width * 0.5, 18)
	var player := _label("玩家 %d%%" % rates.x, row, 12, UI.SKY, bar)
	player.name = "PlayerRate"
	player.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.position.x += row.size.x
	var ai := _label("对手 %d%%" % rates.y, row, 12, UI.ORANGE, bar)
	ai.name = "OpponentRate"
	ai.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var track := _panel(Rect2(12, 20, width, 6), UI.ORANGE, 7, bar)
	track.name = "Track"
	track.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_panel(Rect2(0, 0, width * rates.x / 100.0, 6), UI.SKY, 0, track).name = "Fill"
	_label("基础胜率，不含摆放与旋转", Rect2(0, 28, bar.size.x, 18), 11, UI.MUTED, bar).name = "Note"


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


func _retry_card() -> void:
	var width := minf(_layout.column.size.x, 320)
	var card := _card(_centered(width, _safe.get_center().y - 66, 132))
	_label("本轮滑行异常", Rect2(0, 8, width, 30), 22, UI.YELLOW, card)
	_label("本次投放不计分", Rect2(0, 40, width, 22), 14, UI.MUTED, card)
	_button("retry", "重新投放", Rect2(width / 2 - 64, 70, 128, 48), true, card)


func _round_result() -> void:
	var result: Dictionary = _view.round_result
	var banner := "平局，重新投放" if result.exact_tie else "本轮%s胜" % _winner(result.winner)
	var events := _events(result)
	var card := _bar(_row(124, 72 if events.is_empty() else 98))
	card.name = "Result"
	var center := card.size.x * 0.5
	var title_width := _text_width(banner, 22)
	var title := Rect2(center - (title_width + 70) * 0.5, 8, title_width, 30)
	var verdict := _label(banner, title, 22, UI.YELLOW, card)
	verdict.name = "Verdict"
	SKIN.shadow(verdict)
	var score := Rect2(title.end.x + 8, 8, 62, 30)
	_panel(score, UI.INDIGO, 15, card, UI.LINE)
	_label(_score(), score, 16, Color.WHITE, card)
	var distances := "玩家 %.1fu vs 对手 %.1fu" % [result.player.remaining, result.ai.remaining]
	_label(distances, Rect2(0, 40, card.size.x, 22), 12, Color.WHITE, card)
	_badges(events, card, Vector2(center, 66))


func _same_cell() -> void:
	var result: Dictionary = _view.round_result
	var events := _events(result)
	if not events.is_empty():
		var bar := _bar(_row(124, 36))
		_badges(events, bar, Vector2(bar.size.x * 0.5, 7))
	var rect := _row(0, 50)
	rect.position.y = size.y * 0.5 - 25
	split_window = Vector2(
		_layout.mute.end.y if events.is_empty() else _row(124, 36).end.y,
		rect.position.y,
	)
	var seam := _bar(rect, UI.TIE, Color(UI.INK, 0.96))
	var center := seam.size.x * 0.5
	_label("同一格，精确比较", Rect2(center - 92, 2, 130, 24), 16, UI.TIE, seam).name = "Verdict"
	var score := Rect2(center + 46, 6, 46, 18)
	_panel(score, UI.NAVY, 9, seam)
	_label(_score(), score, 12, Color.WHITE, seam)
	var distances := "对手 %.2fu    玩家 %.2fu" % [result.ai.s, result.player.s]
	var width := _text_width(distances, 12)
	var left := center - (width + 56) / 2
	_label(_winner(result.winner) + "胜 ·", Rect2(left, 27, 50, 18), 12, Color.WHITE, seam)
	_label(distances, Rect2(left + 56, 27, width, 18), 12, Color.WHITE, seam).name = "Advance"


func _match_result() -> void:
	_panel(Rect2(Vector2.ZERO, size), Color(UI.INK, 0.95), 0)
	var head := _row(0, 150)
	_panel(head, UI.INDIGO, 20, null, UI.LINE)
	var title := "你赢下本场对决！" if _view.match_winner == SIDE.PLAYER else "对手赢下本场对决"
	SKIN.shadow(_label(title, _row(12, 32), 22, UI.YELLOW))
	for lane: int in 2:
		var player := lane == 0
		var x := head.position.x + 52 if player else head.end.x - 52
		_add_face(Vector2(x - 32, head.position.y + 50), 64)
		var rect := Rect2(
			x - 50 if player else head.end.x - 124,
			head.position.y + 114,
			100 if player else 120,
			24,
		)
		_label("玩家" if player else _view.nickname, rect, 12, UI.SKY if player else UI.ORANGE)
	_score_value(Vector2(head.get_center().x, head.position.y + 92), 36)
	var body := _bar(_row(162, _safe.size.y - 226))
	var caption := Rect2(12, 6, body.size.x - 24, 19)
	_label("逐轮战绩", caption, 12, UI.MUTED, body).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var scroll := ScrollContainer.new()
	_place(scroll, Rect2(12, 29, body.size.x - 24, body.size.y - 39), body)
	scroll.name = "History"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = MOUSE_FILTER_STOP
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	for result: Dictionary in _view.history:
		_history_row(result, list, scroll.size.x)
	var x := _safe.get_center().x
	_button("rematch", "再来一场", Rect2(x - 122, _safe.end.y - 52, 116, 48), true)
	_button("menu", "返回主菜单", Rect2(x + 6, _safe.end.y - 50, 116, 44))


func _history_row(result: Dictionary, list: VBoxContainer, width: float) -> void:
	var events := _events(result, true)
	var title := "R%d · %s vs %s" % [
		result.round_number,
		_item(result.player.item),
		_item(result.ai.item),
	]
	var precision := "%.2fu" if result.same_cell else "%.1fu"
	var distances := precision % result.player.remaining + " : " + precision % result.ai.remaining
	var entry := _panel(Rect2(0, 0, width, 44), UI.INK, 8, list)
	entry.custom_minimum_size.y = 44
	var win: bool = result.winner == SIDE.PLAYER
	var status := Rect2(width - 28, 0, 22, 44)
	_label("胜" if win else "负", status, 16, UI.SKY if win else UI.ORANGE, entry)
	var badges_width := events.size() * 42
	var free := width - 40 - badges_width
	var stacked := _text_width(title, 11) > free
	var first := Rect2(8, 4, width - 40 if stacked else free, 18)
	_label(title, first, 12, Color.WHITE, entry).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var second := Rect2(8, 22, free, 18)
	_label(distances, second, 11, UI.MUTED, entry).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_badges(events, entry, Vector2(width - 32 - badges_width / 2.0, 21 if stacked else 11), true)


func _events(result: Dictionary, compact := false) -> Dictionary:
	var events := { }
	if compact and result.same_cell:
		events["同格"] = UI.TIE
	if result.player.hit_end_wall or result.ai.hit_end_wall:
		events["撞板" if compact else "撞板反弹"] = UI.WALL
	var rates := matchup_rates(result.player.item, result.ai.item)
	var rate := rates.x if result.winner == SIDE.PLAYER else rates.y
	if not result.exact_tie and rate >= 0 and rate <= 30:
		events["爆冷" if compact else "爆冷翻盘"] = UI.UPSET
	return events


func _badges(events: Dictionary, parent: Control, at: Vector2, compact := false) -> void:
	var stride := 42 if compact else 74
	var rect := Rect2(at.x - events.size() * stride / 2.0 + 2, at.y, stride - 4, 22)
	for text: String in events:
		_panel(rect, events[text], 11, parent)
		var label := _label(text, rect, 12, UI.INK, parent)
		if events[text] == UI.UPSET:
			label.name = "Upset"
		rect.position.x += stride


func _item(id: String) -> String:
	return DuelItems.get_item(id).display_name


func _score() -> String:
	return "%d : %d" % [_view.player_score, _view.ai_score]


func _winner(side: int) -> String:
	return "玩家" if side == SIDE.PLAYER else "对手"


func _row(offset: float, height: float) -> Rect2:
	return Rect2(
		_layout.column.position.x,
		_safe.position.y + offset,
		_layout.column.size.x,
		height,
	)


func _centered(width: float, y: float, height: float) -> Rect2:
	return Rect2(roundf(_safe.get_center().x - width * 0.5), y, width, height)


func _card(rect: Rect2) -> Panel:
	var panel := _panel(rect, UI.INDIGO, 20, null, UI.INK, 2)
	SKIN.depth(panel, UI.INK, 20, 6)
	panel.mouse_filter = MOUSE_FILTER_STOP
	return panel


func _bar(rect: Rect2, edge := UI.LINE, color := Color(UI.INDIGO, 0.94)) -> Panel:
	return _panel(rect, color, 14, null, edge)


func _place(node: Control, rect: Rect2, parent: Control = null) -> void:
	node.mouse_filter = MOUSE_FILTER_IGNORE
	if parent == null:
		_content.add_child(node)
	else:
		parent.add_child(node)
	node.position = rect.position
	node.size = rect.size


func _panel(
	rect: Rect2,
	color: Color,
	radius: int = 14,
	parent: Control = null,
	edge := Color.TRANSPARENT,
	border := 1,
) -> Panel:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", SKIN.style(color, radius, edge, border))
	_place(panel, rect, parent)
	return panel


func _font(px: int) -> Font:
	var font := _display if px >= 22 else (_title if px == 12 or px >= 16 else _body)
	return font if font != null else get_theme_default_font()


func _text_width(text: String, px: int) -> float:
	return ceilf(_font(px).get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)


func _label(text: String, rect: Rect2, px: int, color: Color, parent: Control = null) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text = text
	while px > 11 and _text_width(text, px) > rect.size.x:
		px -= 1
	label.add_theme_font_override("font", _font(px))
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", color)
	_place(label, rect, parent)
	return label


func _button(
	key: String,
	text: String,
	rect: Rect2,
	primary: bool = false,
	parent: Control = null,
) -> Button:
	var button := Button.new()
	button.name = key.to_pascal_case()
	button.text = text
	button.disabled = key == "start" and not _can_start
	button.add_theme_font_size_override("font_size", 16 if primary else 14)
	button.add_theme_font_override("font", _font(16))
	button.pressed.connect(_pressed.bind(key))
	_place(button, rect, parent)
	SKIN.button(button, primary, key in ["mute", "tutorial"])
	return button


func _art(path: String, fallback: String, rect: Rect2, parent: Control = null) -> void:
	if not DuelArena.asset_available(path):
		_label(fallback, rect, 40, UI.YELLOW, parent)
		return
	var art := TextureRect.new()
	art.texture = load(path) as Texture2D
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_place(art, rect, parent)
