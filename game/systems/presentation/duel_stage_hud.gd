class_name DuelStageHud
extends Control

signal action(key: String)
signal ui_tapped
signal tutorial_advanced(manual: bool, step_index: int)
signal mute_toggled(muted: bool)
signal vs_cue(cue_name: String)

const UI := preload("res://shared/duel_visuals.gd")
const PHASE := DuelMatch.Phase
const SIDE := DuelMatch.Side
const ICONS := preload("res://assets/ui/duel_controls.svg")
const TIPS := [
	"停得离黄板更近就得分\n先赢三轮获胜",
	"拖一拖，感受物品的轻重\n越重，惯性越大",
	"拿起来试试手感\n松手放回，不会选定",
	"拖到底部再松手\n确认后就能出战",
]
const TIP_SECONDS := 11.0
# 60 Hz 累加会使 2.2 s 等整帧边界略小于目标，避免提示和阶段切换迟一帧。
const CLOCK_EPSILON := 1e-9
const DURATIONS := { PHASE.REVEAL: 1.1, PHASE.ROUND_RESULT: 2.5, PHASE.SAME_CELL: 3.2 }

var reduced_motion := false
var safe_insets := Vector4.ZERO
var muted := false
## 只接受已验证的 Godot 对局表，键为玩家 ID + "__" + 对手 ID，值为玩家胜率（0–1）。
var winrate_table: Dictionary = { }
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
var _body: Font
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
		if view.phase == PHASE.TABLETOP and _stage != PHASE.CONFIRM:
			_table_time = 0
		_stage = view.phase
		_clock = 0.0
		_advance_sent = false
		_wall_at = INF
		_live = Vector2.ZERO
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
		if _stage in [PHASE.MENU, PHASE.VS, PHASE.SAME_CELL]:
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


func set_muted(enabled: bool) -> void:
	muted = enabled
	var button := _content.get_node_or_null("Mute") as Button
	if button != null:
		var icon := AtlasTexture.new()
		icon.atlas = ICONS
		icon.region = Rect2(96 if muted else 64, 0, 32, 32)
		button.icon = icon
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _pressed(key: String) -> void:
	ui_tapped.emit()
	match key:
		"mute":
			set_muted(not muted)
			mute_toggled.emit(muted)
		"tutorial":
			_next_tip(true)
		"advance":
			if not _advance_sent:
				_advance_sent = true
				action.emit(key)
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
	if _stage not in [PHASE.MENU, PHASE.VS, PHASE.SAME_CELL, PHASE.MATCH_RESULT]:
		_scoreboard()
		var bubble := _label("", Rect2(_header.end.x - 236, _header.end.y + 6, 236, 42), 15, UI.INK)
		bubble.name = "Bubble"
		bubble.add_theme_stylebox_override("normal", _style(Color.WHITE, 18))
		bubble.pivot_offset = Vector2(200, 0)
	if _stage not in [PHASE.VS, PHASE.MATCH_RESULT]:
		var button := _button(
			"mute",
			"",
			_layout.menu_mute if _stage == PHASE.MENU else _layout.mute,
		)
		button.tooltip_text = "切换静音"
		set_muted(muted)
	match _stage:
		PHASE.MENU:
			_art(
				UI.TITLE,
				"重力对决",
				Rect2(_header.position.x, _safe.position.y + 54, _header.size.x, 144),
			)
			var text := "开始对决" if _can_start else "准备中…"
			_button("start", text, _bottom(0), true).disabled = not _can_start
		PHASE.VS:
			_intro()
		PHASE.TABLETOP:
			_tabletop()
		PHASE.CONFIRM:
			_confirm()
		PHASE.REVEAL:
			_reveal()
		PHASE.PREPARE:
			_label("", _row(124, 62), 38, UI.YELLOW).name = "Countdown"
			_label("拖动物品，转动圆盘调整姿态", _row(186, 30), 16, UI.SKY)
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
			var rate := _content.get_node_or_null("Rate") as Control
			if rate != null and not reduced_motion:
				rate.scale.y = smoothstep(0, 0.2, _clock) * (
					1.0 - 0.35 * smoothstep(0.65, 0.9, _clock)
				)
		PHASE.PREPARE:
			_update_countdown()
		PHASE.RACING:
			_update_race()


func _scoreboard() -> void:
	_panel(_header, UI.INK)
	var racing := _stage == PHASE.RACING
	var diameter := 56 if racing else 64
	var center := _header.get_center()
	for lane: int in 2:
		var player := lane == 0
		var color := UI.SKY if player else UI.ORANGE
		var x := _header.position.x if player else _header.end.x - diameter
		var face := Control.new()
		_place(face, Rect2(x, center.y - diameter / 2.0, diameter, diameter))
		_portraits.append(face)
		var w := _header.size.x * 0.5 - diameter - 38
		var cell := Rect2(x + diameter if player else x - w, _header.position.y, w, 64)
		if racing:
			_label(
				str(_view.player_score if player else _view.ai_score),
				Rect2(cell.position, Vector2(w, 32)),
				23,
				color,
			)
			var stat := Rect2(cell.position + Vector2(0, 32), Vector2(w, 30))
			_label("", stat, 15, color).name = "Lane%d" % lane
		else:
			_label("玩家" if player else _view.nickname, cell, 14, color)
	if racing:
		_label("", Rect2(center.x - 38, center.y - 32, 76, 64), 15, UI.YELLOW).name = "Lead"
	else:
		_label(
			"第 %d 轮" % _view.round_number,
			Rect2(center.x - 38, center.y - 32, 76, 24),
			13,
			UI.MUTED,
		)
		_label(_score(), Rect2(center.x - 38, center.y - 10, 76, 40), 26, Color.WHITE)


func _update_faces() -> void:
	if _portraits.is_empty():
		return
	var rates := Vector2i(-1, -1)
	if _stage in [PHASE.REVEAL, PHASE.PREPARE]:
		rates = _rates(_view.revealed.player, _view.revealed.ai)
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
	var bubble := _content.get_node_or_null("Bubble") as Label
	if bubble == null:
		return
	var age := _clock
	if _stage == PHASE.PREPARE:
		age += DURATIONS[PHASE.REVEAL]
	if _stage == PHASE.RACING:
		age = _clock - _wall_at if is_finite(_wall_at) else INF
	var info := DuelPresentation.derive_bubble(_view, _table_time, age, rates.y / 100.0)
	var message: String = info.get("icon", "") + info.get("text", "")
	if _bubble != message:
		_bubble = message
		_bubble_age = 0.0
	bubble.visible = not message.is_empty()
	bubble.text = message
	bubble.scale = (
		Vector2.ONE
		if reduced_motion
		else Vector2.ONE * lerpf(0.8, 1, smoothstep(0, 0.26, _bubble_age))
	)


func _intro() -> void:
	var middle := _safe.get_center().x
	var top := _safe.position.y
	var goal_y := _safe.end.y - 192
	var center := (goal_y + top) * 0.5
	_panel(Rect2(Vector2.ZERO, size), UI.INDIGO, 0)
	var reel := _panel(Rect2(middle - 48, center - 48, 96, 96), UI.ORANGE, 48)
	reel.name = "Reel"
	reel.clip_contents = true
	reel.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	var ids := DuelPresentation.reel_for(_view.nickname, reduced_motion)
	for id: int in ids:
		reel.add_child(UI.avatar(false, "calm", 96, id))
	_label(_view.nickname, _row(110, 32), 22, UI.ORANGE).name = "Opponent"
	var entrance := Control.new()
	_place(entrance, Rect2(middle - 130, center - 53, 260, 202))
	entrance.name = "Versus"
	entrance.pivot_offset = Vector2(130, 53)
	_label("VS", Rect2(0, 0, 260, 62), 46, UI.YELLOW, entrance)
	_label("先赢 %d 轮获胜" % DuelMatch.WINS, Rect2(0, 63, 260, 30), 17, Color.WHITE, entrance)
	var player := UI.avatar(true, "calm", 80)
	player.position = Vector2(90, 95)
	entrance.add_child(player)
	_label("玩家", Rect2(0, 176, 260, 26), 17, UI.SKY, entrance)
	var goal := _panel(Rect2(_header.position.x, goal_y, _header.size.x, 192), UI.INK)
	goal.name = "Goal"
	_art(UI.GOAL, "对决目标", Rect2(12, 4, goal.size.x - 24, 65), goal)
	var rules := ["选择一个物品，放上滑道", "谁的物品滑得更远就赢得一分", "先取得三胜获胜！所有物品只能出场一次"]
	for i: int in 3:
		_label(str(i + 1), Rect2(5, 72 + 38 * i, 36, 36), 21, UI.YELLOW, goal)
		var rule := _label(
			rules[i],
			Rect2(44, 72 + 38 * i, goal.size.x - 50, 36),
			15,
			Color.WHITE,
			goal,
		)
		rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT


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
	var middle := (_safe.end.y - 192 + _safe.position.y) * 0.5
	var shift := 1.0 if reduced_motion else smoothstep(move, move + _timeline.move, ms)
	reel.position.y = lerpf(middle - 48, _safe.position.y + 8, shift)
	var opponent := _content.get_node("Opponent") as Label
	opponent.position.y = reel.position.y + 96
	opponent.visible = ms >= lock
	_content.get_node("Goal").visible = ms >= lock
	var versus := _content.get_node("Versus") as Control
	versus.position.y = maxf(middle - 53, opponent.get_rect().end.y + 6)
	versus.visible = ms >= reveal
	var enter := 1.0 if reduced_motion else smoothstep(reveal, reveal + 380, ms)
	versus.modulate.a = enter
	versus.scale = Vector2.ONE * lerpf(0.6, 1.0, enter)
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
		var card := _panel(rect, UI.INK)
		card.name = "Tutorial"
		var area := Rect2(6, 2, rect.size.x - 100, rect.size.y - 8)
		_label("", area, 15, Color.WHITE, card).name = "Tip"
		var button := _button(
			"tutorial",
			"下一条",
			Rect2(rect.size.x - 90, (rect.size.y - 44) / 2, 82, 44),
			true,
			card,
		)
		button.name = "Next"
		_panel(Rect2(10, rect.size.y - 6, rect.size.x - 20, 3), UI.SKY, 1, card).name = "Progress"
	if not _view.history.is_empty():
		var scroll := ScrollContainer.new()
		_place(scroll, _layout.history)
		scroll.name = "Used"
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.mouse_filter = MOUSE_FILTER_STOP
		var strip := HBoxContainer.new()
		scroll.add_child(strip)
		for result: Dictionary in _view.history:
			var cell := _panel(Rect2(0, 0, 110, 46), UI.INK, 10, strip)
			cell.custom_minimum_size = cell.size
			var value := ("%.2fu" if result.same_cell else "%.1fu") % result.player.remaining
			_label(
				_item(result.player.item) + "\n距板 " + value,
				Rect2(0, 0, 110, 46),
				14,
				UI.MUTED,
				cell,
			)
	var held: String = _selection.get("held", "")
	if not held.is_empty():
		var badge := _row(_ball.position.y - _safe.position.y, 44)
		badge.size.x -= 104
		_panel(badge, UI.INK)
		_label(_item(held), badge, 19, UI.SKY)


func _update_tip() -> void:
	var card := _content.get_node_or_null("Tutorial") as Control
	if card == null:
		return
	card.visible = _tip < TIPS.size()
	if card.visible:
		card.get_node("Tip").text = TIPS[_tip]
		card.get_node("Next").text = "知道了" if _tip == TIPS.size() - 1 else "下一条"
		card.get_node("Progress").scale.x = 1.0 - _tip_time / TIP_SECONDS


func _confirm() -> void:
	if _selection.locked:
		_panel(_row(126, 56), UI.WIN)
		_label("已确认，等待对手就绪…", _row(126, 56), 18, UI.INK)
		return
	_panel(_row(124, 174), UI.INK)
	_label("就用它出场？", _row(130, 32), 21, Color.WHITE)
	_label(_item(_selection.pending), _row(162, 38), 24, UI.YELLOW)
	_label("本轮确认后不能更换", _row(200, 26), 14, UI.MUTED)
	var button := _row(234, 50).grow_individual(-10, 0, -10, 0)
	button.size.x = (button.size.x - 10) * 0.5
	_button("cancel", "再想想", button)
	button.position.x += button.size.x + 10
	_button("confirm", "确认出战", button, true)


func _reveal() -> void:
	var pair: Dictionary = _view.revealed
	_panel(_row(128, 62), UI.INK)
	var item := _row(128, 62)
	item.size.x = (item.size.x - 46) / 2
	_label(_item(pair.player), item, 20, UI.SKY)
	item.position.x = _header.end.x - item.size.x
	_label(_item(pair.ai), item, 20, UI.ORANGE)
	_label("VS", _row(128, 62), 18, UI.YELLOW)
	var rates := _rates(pair.player, pair.ai)
	if rates.x < 0:
		return
	var rate := _panel(_row(196, 38), UI.ORANGE)
	rate.name = "Rate"
	rate.pivot_offset = rate.size * 0.5
	_panel(Rect2(0, 0, rate.size.x * rates.x / 100.0, 38), UI.SKY, 12, rate)
	_label(
		"%d%%    基础胜率    %d%%" % [rates.x, rates.y],
		Rect2(Vector2.ZERO, rate.size),
		17,
		UI.INK,
		rate,
	)


func _update_countdown() -> void:
	var label := _content.get_node("Countdown") as Label
	label.text = "%d s" % ceili(_countdown)
	var urgent := _countdown <= 3.0
	label.add_theme_color_override("font_color", UI.UPSET if urgent else UI.YELLOW)
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * (
		1.0 + 0.09 * sin(_clock * TAU * 2.0) if urgent and not reduced_motion else 1.0
	)


func _update_race() -> void:
	var lead := _live.x - _live.y
	var leader := "玩家" if lead > 0 else "对手"
	_content.get_node("Lead").text = "齐头并进" if lead == 0 else "%s领先\n%.1fu" % [leader, absf(lead)]
	for lane: int in 2:
		_content.get_node("Lane%d" % lane).text = "%.1fu" % (DuelMatch.FINISH - _live[lane])


func _round_result() -> void:
	var result: Dictionary = _view.round_result
	var banner := "平局，重新投放" if result.exact_tie else _winner(result.winner) + "拿下本轮"
	_panel(_row(122, 116), UI.INK)
	_label(banner, _row(124, 38), 23, UI.YELLOW).name = "Verdict"
	var stats := _row(164, 34)
	stats.size.x *= 0.5
	for side: String in ["player", "ai"]:
		var player := side == "player"
		var won: bool = result.winner == (SIDE.PLAYER if player else SIDE.AI)
		var color := UI.SKY if player else UI.ORANGE
		if won:
			_panel(stats, color)
		var distance := ("玩家" if player else "对手") + " 距板 %.1fu" % result[side].remaining
		_label(distance, stats, 16, UI.INK if won else color)
		stats.position.x += stats.size.x
	if not result.exact_tie:
		_badges(result, _content, _row(202, 30))
	_button("advance", "重新投放" if result.exact_tie else "下一轮", _bottom(0), true)


func _same_cell() -> void:
	var result: Dictionary = _view.round_result
	var rect := Rect2(_header.position.x, size.y * 0.5 - 38, _header.size.x, 76)
	_panel(rect, UI.INK)
	rect.size.y = 38
	var title := "同格判定 · %s胜  %s" % [_winner(result.winner), _score()]
	_label(title, rect, 20, UI.YELLOW).name = "Verdict"
	rect.position.y += 36
	var distances := "对手 %.2fu    玩家 %.2fu" % [result.ai.s, result.player.s]
	_label(distances, rect, 18, Color.WHITE).name = "Advance"


func _match_result() -> void:
	_panel(Rect2(Vector2.ZERO, size), UI.INDIGO, 0)
	_panel(_header, UI.INK)
	for lane: int in 2:
		var player := lane == 0
		var x := _header.position.x + 8 if player else _header.end.x - 44
		var face := Control.new()
		_place(face, Rect2(x, _header.position.y + 14, 36, 36))
		_portraits.append(face)
		var w := _header.size.x * 0.5 - 88
		var rect := Rect2(x + 36 if player else x - w, _header.position.y, w, 64)
		_label("玩家" if player else _view.nickname, rect, 15, UI.SKY if player else UI.ORANGE)
	_label(_score(), _header, 28, Color.WHITE)
	_label(_winner(_view.match_winner) + "赢得对决", _row(70, 54), 30, UI.YELLOW)
	var scroll := ScrollContainer.new()
	_place(scroll, _row(134, _safe.size.y - 270))
	scroll.name = "History"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = MOUSE_FILTER_STOP
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	var width := scroll.size.x - 16
	for result: Dictionary in _view.history:
		var entry := _panel(Rect2(0, 0, width, 88), UI.INK, 14, list)
		entry.custom_minimum_size = Vector2(width, 88)
		var tag := " · 同格" if result.same_cell else ""
		var title := "第 %d 轮   %s胜%s" % [result.round_number, _winner(result.winner), tag]
		_label(title, Rect2(6, 2, width - 12, 26), 15, UI.YELLOW, entry)
		var precision := "%.2fu" if result.same_cell else "%.1fu"
		for lane: int in 2:
			var record: Dictionary = result.player if lane == 0 else result.ai
			var text := _item(record.item) + "  " + precision % record.remaining
			var rect := Rect2(lane * width * 0.5, 28, width * 0.5, 28)
			_label(text, rect, 15, UI.SKY if lane == 0 else UI.ORANGE, entry)
		_badges(result, entry, Rect2(0, 56, width, 26))
	_button("rematch", "再来一场", _bottom(62), true)
	_button("menu", "返回菜单", _bottom(0))


func _badges(result: Dictionary, parent: Control, rect: Rect2) -> void:
	var rates := _rates(result.player.item, result.ai.item)
	var rate := rates.x if result.winner == SIDE.PLAYER else rates.y
	var upset := rate >= 0 and rate <= 30
	var wall: bool = result.player.hit_end_wall or result.ai.hit_end_wall
	var center := rect.get_center().x
	rect.size.x = 92
	rect.position.x = center - (96 if upset and wall else 46)
	if wall:
		_panel(rect, UI.WALL, 12, parent)
		_label("撞板反弹", rect, 14, Color.WHITE, parent)
		rect.position.x += 100
	if upset:
		_panel(rect, UI.UPSET, 12, parent)
		_label("爆冷", rect, 14, Color.WHITE, parent).name = "Upset"


func _rates(player: String, ai: String) -> Vector2i:
	var invalid := Vector2i(-1, -1)
	if (
		winrate_table.is_empty() or player not in DuelItems.PLAYABLE_IDS
		or ai not in DuelItems.PLAYABLE_IDS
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


func _item(id: String) -> String:
	return DuelItems.get_item(id).display_name


func _score() -> String:
	return "%d : %d" % [_view.player_score, _view.ai_score]


func _winner(side: int) -> String:
	return "玩家" if side == SIDE.PLAYER else "对手"


func _row(offset: float, height: float) -> Rect2:
	return Rect2(_header.position.x, _safe.position.y + offset, _header.size.x, height)


func _bottom(offset: float) -> Rect2:
	var width := minf(336, _header.size.x)
	return Rect2(_safe.get_center().x - width / 2, _safe.end.y - 54 - offset, width, 54)


func _style(color: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(0)
	return style


func _place(node: Control, rect: Rect2, parent: Control = null) -> void:
	node.mouse_filter = MOUSE_FILTER_IGNORE
	node.position = rect.position
	node.size = rect.size
	if parent == null:
		_content.add_child(node)
	else:
		parent.add_child(node)


func _panel(rect: Rect2, color: Color, radius: int = 16, parent: Control = null) -> Panel:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", _style(color, radius))
	_place(panel, rect, parent)
	return panel


func _label(text: String, rect: Rect2, px: int, color: Color, parent: Control = null) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text = text
	var font := _display if px >= 22 else _body
	if font != null:
		label.add_theme_font_override("font", font)
	var face := label.get_theme_font("font")
	while (
		px > 10
		and face.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > rect.size.x
	):
		px -= 1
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
	var bg := UI.YELLOW if primary else UI.LINE
	var fg := UI.INK if primary else Color.WHITE
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var color := bg
		if state == "pressed":
			color = bg.darkened(0.16)
		elif state == "hover":
			color = bg.lightened(0.15)
		elif state == "disabled":
			color = UI.LINE
		button.add_theme_stylebox_override(state, _style(color, 15))
	for field: String in [
		"font_color",
		"font_hover_color",
		"font_pressed_color",
		"font_focus_color",
	]:
		button.add_theme_color_override(field, fg)
	button.add_theme_font_size_override("font_size", 15 if rect.size.x < 110 else 19)
	if _body != null:
		button.add_theme_font_override("font", _body)
	button.pressed.connect(_pressed.bind(key))
	_place(button, rect, parent)
	button.mouse_filter = MOUSE_FILTER_STOP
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
