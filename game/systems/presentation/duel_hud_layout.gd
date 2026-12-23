class_name DuelHudLayout
extends RefCounted

const UI := preload("res://systems/presentation/duel_visuals.gd")
const PHASE := DuelMatch.Phase
const SIDE := DuelMatch.Side
const SKIN := preload("res://systems/presentation/duel_hud_skin.gd")
const CUES := preload("res://systems/presentation/duel_hud_cues.gd")
const CLOCK_EPSILON := 1e-9

var split_window := Vector2.ZERO
var portraits: Array[Control] = []
var _handoff := DuelPresentation.HANDOFF.replace("，", "，\n")
var _content: Control
var _body: Font
var _title: Font
var _display: Font
var _pressed_callback: Callable
var _reduced_motion := false
var _tips: Array = []
var _winrate_table: Dictionary = { }
var _trackball_slot: Control
var _pending_rect := Rect2()
var _tip := 0
var _drag_zone := ""
var _can_start := false
var _stage := -1
var _view: Dictionary = { }
var _selection: Dictionary = { }
var _layout: Dictionary = { }
var _header := Rect2()
var _safe := Rect2()


static func layout(size: Vector2, safe_insets: Vector4) -> Dictionary:
	return UI.layout(size, safe_insets)


func bind(
	content: Control,
	body: Font,
	title: Font,
	display: Font,
	layout_data: Dictionary,
	header: Rect2,
	safe: Rect2,
	view: Dictionary,
	selection: Dictionary,
	can_start: bool,
	stage: int,
	pressed_callback: Callable,
	reduced_motion: bool,
	tips: Array,
	winrate_table: Dictionary,
	trackball_slot: Control,
	pending_rect: Rect2,
	tip: int,
	drag_zone: String = "",
) -> void:
	_content = content
	_body = body
	_title = title
	_display = display
	_layout = layout_data
	_header = header
	_safe = safe
	_view = view
	_selection = selection
	_can_start = can_start
	_stage = stage
	_pressed_callback = pressed_callback
	_reduced_motion = reduced_motion
	_tips = tips
	_winrate_table = winrate_table
	_trackball_slot = trackball_slot
	_pending_rect = pending_rect
	_tip = tip
	_drag_zone = drag_zone
	portraits.clear()


func pressed(key: String) -> void:
	if _pressed_callback.is_valid():
		_pressed_callback.call(key)


func centered(width: float, y: float, height: float) -> Rect2:
	return _centered(width, y, height)


func button(
	key: String,
	text: String,
	rect: Rect2,
	primary: bool = false,
	parent: Control = null,
) -> Button:
	return _button(key, text, rect, primary, parent)


func art(path: String, fallback: String, rect: Rect2, parent: Control = null) -> void:
	_art(path, fallback, rect, parent)


func bar(rect: Rect2, edge := UI.LINE, color := Color(UI.INDIGO, 0.94)) -> Panel:
	return _bar(rect, edge, color)


func label(text: String, rect: Rect2, px: int, color: Color, parent: Control = null) -> Label:
	return _label(text, rect, px, color, parent)


func scoreboard() -> void:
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
		_score_value(Vector2(middle, center.y - 15 if timed else center.y), 16 if timed else 22)
		if timed:
			var timer := _label("", Rect2(middle - 30, center.y - 2, 60, 22), 16, UI.YELLOW)
			timer.name = "Countdown"
			SKIN.shadow(timer)
			var lights := SKIN.StartLights.new()
			lights.name = "StartLights"
			lights.visible = false
			_place(lights, Rect2(middle - 22, center.y + 23, 44, 8))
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
		var cue_w := maxf(72.0, _text_width("玩家撞板", 12) + 20.0)
		var cue_y: float = _layout.mute.position.y + 10.0
		for lane: int in 2:
			var player := lane == 0
			var face_x := _header.position.x if player else _header.end.x - diameter
			var ring := SKIN.WallRing.new()
			ring.name = "WallRing%d" % lane
			ring.visible = false
			_place(ring, Rect2(face_x, center.y - diameter / 2.0, diameter, diameter))
			var cue_x := (
				maxf(_header.position.x, _layout.mute.end.x + 8.0)
				if player
				else _header.end.x - cue_w
			)
			var cue_rect := Rect2(cue_x, cue_y, cue_w, 24.0)
			var cue := _panel(cue_rect, UI.WALL, 12, null, UI.SKY if player else UI.ORANGE, 2)
			cue.name = "WallCue%d" % lane
			cue.pivot_offset = Vector2(0.0 if player else cue_rect.size.x, cue_rect.size.y * 0.5)
			cue.visible = false
			_label(
				"玩家撞板" if player else "对手撞板",
				Rect2(Vector2.ZERO, cue_rect.size),
				12,
				UI.INK,
				cue,
			)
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


func intro() -> void:
	var middle := _safe.get_center().x
	var banner_y := _safe.end.y - 96
	var center := (banner_y + _safe.position.y) * 0.5
	var shot1 := Control.new()
	_place(shot1, Rect2(Vector2.ZERO, _content.size))
	shot1.name = "Shot1"
	# 镜头 1 采用纯 UI 不透明底板，不透出桌面、准备区或赛道场景。
	_panel(Rect2(Vector2.ZERO, _content.size), UI.INK, 0, shot1)
	_panel(Rect2(0, _safe.position.y + 8, _content.size.x, 4), Color(UI.SKY, 0.35), 0, shot1)
	_panel(Rect2(0, _safe.end.y - 12, _content.size.x, 4), Color(UI.ORANGE, 0.35), 0, shot1)
	var reel := _panel(Rect2(middle - 48, center - 48, 96, 96), UI.ORANGE, 48, shot1)
	reel.name = "Reel"
	reel.clip_contents = true
	reel.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var ids := DuelPresentation.reel_for(_view.nickname, _reduced_motion)
	for id: int in ids:
		reel.add_child(UI.avatar(false, "calm", 96, id))
	for matching: bool in [true, false]:
		var nameplate := _label(
			"匹配对手中…" if matching else _view.nickname,
			_row(0, 32),
			22,
			UI.ORANGE,
			shot1,
		)
		nameplate.name = "Matching" if matching else "Opponent"
		SKIN.shadow(nameplate)
	var entrance := Control.new()
	_place(entrance, Rect2(middle - 130, center - 46, 260, 222), shot1)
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
	var banner_w := minf(_layout.column.size.x, 288)
	var banner := _panel(_centered(banner_w, banner_y, 54), UI.INDIGO, 16, shot1, UI.YELLOW, 2)
	banner.name = "StartBanner"
	banner.pivot_offset = banner.size * 0.5
	SKIN.shadow(_label("重力对决开始！", Rect2(Vector2.ZERO, banner.size), 22, UI.YELLOW, banner))
	var overlay := DuelOpeningOverlay.new()
	overlay.name = "DemoOverlay"
	_content.add_child(overlay)
	var cap_w := minf(_layout.column.size.x, 324)
	var caption := _panel(
		_centered(cap_w, _safe.end.y - 72, 52),
		Color(UI.INK, 0.90),
		16,
		null,
		UI.YELLOW,
		2,
	)
	caption.name = "OpeningCaption"
	caption.visible = false
	var sub := _label("", Rect2(12, 0, cap_w - 24, 52), 18, UI.YELLOW, caption)
	sub.name = "OpeningSubtitle"
	SKIN.shadow(sub)


func tabletop() -> void:
	if _tip < _tips.size():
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
		if _drag_zone == "ramp":
			var hint_w := _text_width("松手试滑", 12) + 18
			var hint_rect := Rect2(badge.end.x + 6, badge.position.y, hint_w, 26)
			_bar(hint_rect, UI.SKY, Color(UI.BLUE, 0.90))
			_label("松手试滑", hint_rect, 12, Color.WHITE).name = "RampHint"


func used_strip() -> void:
	var rect: Rect2 = _layout.history
	_bar(rect)
	var caption := Rect2(rect.position, Vector2(56, rect.size.y))
	_label("已出场", caption, 12, UI.MUTED)
	var scroll := ScrollContainer.new()
	_place(scroll, rect.grow_individual(-56, 0, -8, 0))
	scroll.name = "Used"
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	var strip := HBoxContainer.new()
	strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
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
		cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_label(title, Rect2(Vector2.ZERO, cell.size), 12, UI.INK if win else Color.WHITE, cell)


func confirm() -> void:
	var padding := 8.0 if _content.size.y <= 700 else 20.0
	var width := minf(_layout.column.size.x, 320)
	var height := 138 + 2 * padding
	var first: float = _layout.mute.end.y + 8
	var last := _safe.end.y - 6
	var top := roundf(_content.size.y * 0.54 - height / 2)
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


func winrates() -> void:
	var pair: Dictionary = _view.revealed
	var rates := CUES.matchup_rates(_winrate_table, pair.player, pair.ai)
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


func retry_card() -> void:
	var width := minf(_layout.column.size.x, 320)
	var card := _card(_centered(width, _safe.get_center().y - 66, 132))
	_label("本轮滑行异常", Rect2(0, 8, width, 30), 22, UI.YELLOW, card)
	_label("本次投放不计分", Rect2(0, 40, width, 22), 14, UI.MUTED, card)
	_button("retry", "重新投放", Rect2(width / 2 - 64, 70, 128, 48), true, card)


func round_result() -> void:
	var result: Dictionary = _view.round_result
	var banner := "平局，重新投放" if result.exact_tie else "本轮%s胜" % _winner(result.winner)
	var events := _events(result)
	var has_winner := CUES.has_round_winner(result)
	var accent_color := CUES.winner_color(result)
	var card := _panel(
		_row(124, 72 if events.is_empty() else 98),
		Color(UI.INDIGO, 0.94),
		14,
		null,
		accent_color,
		2,
	)
	card.name = "Result"
	if has_winner:
		var strip := _panel(Rect2(14, 0, card.size.x - 28, 4), accent_color, 2, card)
		strip.name = "WinnerAccent"
	var center := card.size.x * 0.5
	var title_width := _text_width(banner, 22)
	var title := Rect2(center - (title_width + 70) * 0.5, 8, title_width, 30)
	var verdict := _label(banner, title, 22, accent_color, card)
	verdict.name = "Verdict"
	verdict.pivot_offset = verdict.size * 0.5
	SKIN.shadow(verdict)
	var score := Rect2(title.end.x + 8, 8, 62, 30)
	_panel(score, UI.INDIGO, 15, card, accent_color if has_winner else UI.LINE)
	_label(_score(), score, 16, Color.WHITE, card)
	var distances := "玩家 %.1fu vs 对手 %.1fu" % [result.player.remaining, result.ai.remaining]
	_label(distances, Rect2(0, 40, card.size.x, 22), 12, Color.WHITE, card)
	_badges(events, card, Vector2(center, 66), false, true)


func same_cell() -> void:
	var result: Dictionary = _view.round_result
	var events := _events(result)
	if not events.is_empty():
		var bar := _bar(_row(124, 36))
		_badges(events, bar, Vector2(bar.size.x * 0.5, 7))
	var rect := _row(0, 50)
	rect.position.y = _content.size.y * 0.5 - 25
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
	var win_color := UI.SKY if result.winner == SIDE.PLAYER else UI.ORANGE
	_label(_winner(result.winner) + "胜 ·", Rect2(left, 27, 50, 18), 12, win_color, seam)
	_label(distances, Rect2(left + 56, 27, width, 18), 12, Color.WHITE, seam).name = "Advance"


func match_result() -> void:
	_panel(Rect2(Vector2.ZERO, _content.size), Color(UI.INK, 0.95), 0)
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
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for result: Dictionary in _view.history:
		_history_row(result, list, scroll.size.x)
	var x := _safe.get_center().x
	_button("rematch", "再来一场", Rect2(x - 122, _safe.end.y - 52, 116, 48), true)
	_button("menu", "返回主菜单", Rect2(x + 6, _safe.end.y - 50, 116, 44))


func update_intro(
	clock: float,
	timeline: Dictionary,
	reduced_motion: bool,
	roll_sent: bool,
	slam_sent: bool,
	cue_callback: Callable,
) -> Dictionary:
	var ms := (clock + CLOCK_EPSILON) * 1000.0
	var lock: float = timeline.roll
	var move: float = lock + timeline.hold
	var reveal: float = move + timeline.reveal_delay
	var banner_at: float = reveal + float(timeline.get("banner_delay", 300))
	var shot2_ms: float = float(timeline.get("shot2_at", timeline.duration)) * 1000.0
	var end: float = float(timeline.duration) * 1000.0
	var shot1 := _content.get_node("Shot1") as Control
	var reel := shot1.get_node("Reel") as Control
	var count := reel.get_child_count()
	var progress := clampf(ms / lock, 0, 1)
	var index := (count - 1) * (1.0 - pow(1.0 - progress, 2.0))
	for i: int in count:
		var slot := reel.get_child(i) as Control
		if reduced_motion:
			slot.modulate.a = maxf(0, 1.0 - absf(i - progress * (count - 1)))
		else:
			slot.position.y = (i - index) * 96
	var middle := (_safe.end.y - 96 + _safe.position.y) * 0.5
	var shift := (
		1.0
		if reduced_motion
		else 1.0 - pow(1.0 - clampf((ms - move) / timeline.move, 0, 1), 4)
	)
	reel.position.y = lerpf(middle - 48, middle - 178, shift)
	for key: String in ["Opponent", "Matching"]:
		var nameplate := shot1.get_node(key) as Label
		nameplate.position.y = reel.position.y + 100
		nameplate.visible = (ms >= lock) == (key == "Opponent")
	var versus := shot1.get_node("Versus") as Control
	versus.visible = ms >= reveal
	var enter := 1.0 if reduced_motion else smoothstep(reveal, reveal + 320, ms)
	versus.modulate.a = enter
	versus.scale = Vector2.ONE * lerpf(0.92, 1.0, enter)
	var banner := shot1.get_node("StartBanner") as Control
	banner.visible = ms >= banner_at
	var banner_enter := 1.0 if reduced_motion else smoothstep(banner_at, banner_at + 260, ms)
	banner.modulate.a = banner_enter
	banner.scale = Vector2.ONE * lerpf(0.90, 1.0, banner_enter)
	var shot := CUES.opening_shot(clock, _view.get("is_rematch", false))
	var caption := _content.get_node("OpeningCaption") as Control
	var subtitle := caption.get_node("OpeningSubtitle") as Label
	if int(shot.index) == 1:
		shot1.visible = true
		if shot2_ms < end:
			shot1.modulate.a = 1.0 - smoothstep(shot2_ms - 220.0, shot2_ms, ms)
		else:
			shot1.modulate.a = 1.0
		caption.visible = false
	else:
		shot1.visible = false
		caption.visible = not str(shot.subtitle).is_empty()
		var invitation: bool = shot.subtitle == DuelPresentation.HANDOFF
		var height := 66.0 if invitation else 52.0
		caption.position.y = _safe.end.y - height - 20.0
		caption.size.y = height
		subtitle.size.y = height
		subtitle.text = _handoff if invitation else shot.subtitle
		caption.modulate.a = (
			1.0
			if reduced_motion or invitation
			else smoothstep(0.0, 0.18, shot.local_t)
		)
	_content.modulate.a = 1.0 - smoothstep(end - timeline.fadeout, end, ms)
	if ms >= lock and not roll_sent:
		roll_sent = true
		if cue_callback.is_valid():
			cue_callback.call("vs_roll")
	if ms >= reveal and not slam_sent:
		slam_sent = true
		if cue_callback.is_valid():
			cue_callback.call("vs_slam")

	return { "roll_sent": roll_sent, "slam_sent": slam_sent }


func update_tip(tip: int, tip_time: float, tips: Array) -> void:
	var card := _content.get_node_or_null("Tutorial") as Control
	if card == null:
		return
	card.visible = tip < tips.size()
	if card.visible:
		var bridge := tip == 0 and tip_time < 2.5 and str(_selection.get("held", "")).is_empty()
		var title := card.get_node("TipStep") as Label
		title.text = tips[0] if bridge else "规则提示 %d/%d" % [tip + 1, tips.size()]
		var label := card.get_node("Tip") as Label
		label.text = _handoff if bridge else tips[tip]
		label.add_theme_font_size_override("font_size", 12 if bridge else (16 if tip == 0 else 11))
		label.position.y = 18.0 if bridge else 21.0
		title.position.y = 0.0
		if bridge and not _reduced_motion and tip_time < 1.6:
			title.position.y -= 4.0 * sin(PI * fmod(tip_time, 0.8) / 0.8)
		card.get_node("Next").text = "知道了" if tip == tips.size() - 1 else "下一条"
		card.get_node("Progress").scale.x = 1.0 - tip_time / DuelHudCues.TIP_SECONDS


func _add_face(at: Vector2, diameter: float) -> void:
	var face := Control.new()
	_place(face, Rect2(at, Vector2.ONE * diameter))
	portraits.append(face)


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


func _numeral(n: int) -> String:
	return "零一两三四五六七八九十"[n] if n <= 10 else str(n)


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
	var rates := CUES.matchup_rates(_winrate_table, result.player.item, result.ai.item)
	var rate := rates.x if result.winner == SIDE.PLAYER else rates.y
	if not result.exact_tie and rate >= 0 and rate <= 30:
		events["爆冷" if compact else "爆冷翻盘"] = UI.UPSET
	return events


func _badges(
	events: Dictionary,
	parent: Control,
	at: Vector2,
	compact := false,
	named := false,
) -> void:
	var stride := 42 if compact else 74
	var rect := Rect2(at.x - events.size() * stride / 2.0 + 2, at.y, stride - 4, 22)
	for text: String in events:
		var color: Color = events[text]
		var host := parent
		var box := rect
		if named:
			host = Control.new()
			host.name = "BadgeWall" if color == UI.WALL else "BadgeUpset"
			host.pivot_offset = rect.size * 0.5
			_place(host, rect, parent)
			box = Rect2(Vector2.ZERO, rect.size)
		_panel(box, color, 11, host)
		var label := _label(text, box, 12, UI.INK, host)
		if color == UI.UPSET:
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
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	return panel


func _bar(rect: Rect2, edge := UI.LINE, color := Color(UI.INDIGO, 0.94)) -> Panel:
	return _panel(rect, color, 14, null, edge)


func _place(node: Control, rect: Rect2, parent: Control = null) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	return font if font != null else _content.get_theme_default_font()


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
	button.pressed.connect(pressed.bind(key))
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
