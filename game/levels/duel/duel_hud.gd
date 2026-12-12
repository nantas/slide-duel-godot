class_name DuelHud
extends Control

signal action(key: String)

const NAVY := Color("223762")

var _font: Font
var _display: Font
var _opponent: Label
var _live: Array[Label] = []


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_font = DuelVisuals.font("rubik", 600)
	_display = DuelVisuals.font("fredoka", 700)


func show_round(view: Dictionary, selection: Dictionary, pose: DuelItems.Fixture) -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	_live.clear()
	_header(view)
	match view.phase:
		DuelMatch.Phase.TABLETOP, DuelMatch.Phase.CONFIRM:
			_table(view, selection)
		DuelMatch.Phase.PREPARE:
			_prepare(view, pose)
		DuelMatch.Phase.RACING:
			for lane: int in 2:
				var panel := _panel(Rect2(12 + lane * 172, 78, 164, 46), DuelVisuals.INK)
				var color := DuelVisuals.SKY if lane == 0 else DuelVisuals.ORANGE
				_live.append(_label("", panel.get_rect(), 17, color))
			_panel(Rect2(52, 570, 256, 48), DuelVisuals.INK)
			_label("看谁停得更靠近黄板", Rect2(0, 577, 360, 36), 16, DuelVisuals.MUTED)
		DuelMatch.Phase.ROUND_RESULT, DuelMatch.Phase.SAME_CELL, DuelMatch.Phase.MATCH_RESULT:
			_result(view)


func show_opponent(view: Dictionary) -> void:
	var status := "正在选物…"
	if view.ai_status == DuelPresentation.Status.READY:
		status = "对手已就绪"
	elif not view.ai_test_item.is_empty():
		var verb := "在试" if view.ai_status == DuelPresentation.Status.TESTING else "试过"
		status = "对手%s%s" % [verb, DuelItems.get_item(view.ai_test_item).display_name]
	_opponent.text = status


func update_lane(lane: int, data: Dictionary) -> void:
	var remaining: float = DuelMatch.FINISH - data.s
	var prefix := "撞板" if data.hit_wall else ("我方" if lane == 0 else "对手")
	_live[lane].text = "%s  %.1fu" % [prefix, remaining]
	if data.hit_wall:
		_live[lane].add_theme_color_override("font_color", Color("d3acff"))


func _header(view: Dictionary) -> void:
	_panel(Rect2(10, 10, 340, 60), DuelVisuals.INK)
	for side: int in 2:
		var player := side == 0
		var color := DuelVisuals.SKY if player else DuelVisuals.ORANGE
		var portrait := DuelVisuals.avatar(player, "calm" if player else "smug", 46)
		portrait.position = Vector2(17 if player else 297, 17)
		add_child(portrait)
		var name_text: String = "我方" if player else view.nickname
		_label(name_text, Rect2(64 if player else 230, 24, 66, 30), 14, color)
	_label("第 %d 轮" % view.round_number, Rect2(128, 12, 104, 20), 13, DuelVisuals.MUTED)
	var score := "%d  :  %d" % [view.player_score, view.ai_score]
	var points := _label(score, Rect2(128, 28, 104, 37), 28, Color.WHITE)
	if _display != null:
		points.add_theme_font_override("font", _display)


func _table(view: Dictionary, selection: Dictionary) -> void:
	var artwork: Texture2D
	if DuelArena.asset_available(DuelVisuals.TITLE):
		artwork = load(DuelVisuals.TITLE) as Texture2D
	if artwork != null:
		var title := TextureRect.new()
		title.texture = artwork
		title.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		title.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		title.position = Vector2(90, 74)
		title.size = Vector2(180, 80)
		add_child(title)
	else:
		_label("重力对决", Rect2(0, 80, 360, 62), 32, DuelVisuals.YELLOW)
	_label("先赢 3 轮获胜  ·  停得越靠近黄板越好", Rect2(0, 150, 360, 28), 14, DuelVisuals.MUTED)
	for i: int in view.player_remaining.size():
		var id: String = view.player_remaining[i]
		var x := 19 + i % 3 * 109
		var y := 214 if i < 3 else 325
		var slot := _button(id, "", Rect2(x, y, 104, 106), Color.TRANSPARENT)
		slot.flat = true
		slot.disabled = selection.locked
		var selected: bool = id == selection.pending
		var color := DuelVisuals.YELLOW if selected else Color.WHITE
		_label(DuelItems.get_item(id).display_name, Rect2(x, y + 72, 104, 29), 14, color)
	_opponent = _label("", Rect2(0, 465, 360, 24), 14, DuelVisuals.ORANGE)
	show_opponent(view)
	if selection.locked:
		_label("已确认，等待对手亮牌…", Rect2(0, 520, 360, 54), 20, DuelVisuals.YELLOW)
	elif selection.pending.is_empty():
		_label("点选一件物品出战", Rect2(0, 510, 360, 42), 23, Color.WHITE)
		_label("选中后可以调整朝向", Rect2(0, 553, 360, 32), 16, DuelVisuals.SKY)
	else:
		_button("cancel", "重选", Rect2(16, 503, 104, 48))
		_turn_buttons(503)
		_primary("confirm", "确认出战 · " + DuelItems.get_item(selection.pending).display_name)


func _prepare(view: Dictionary, pose: DuelItems.Fixture) -> void:
	_panel(Rect2(-16, 436, 392, 225), DuelVisuals.INDIGO)
	var rival := DuelItems.get_item(view.revealed.ai).display_name
	_label("对手  ·  " + rival, Rect2(0, 82, 360, 32), 18, DuelVisuals.ORANGE)
	_label("调整下方蓝轨的物品", Rect2(0, 115, 360, 26), 14, DuelVisuals.MUTED)
	var lateral := ["下", "中", "上"][1 + signi(roundi(pose.lateral_ratio * 2))] as String
	var depth := ["后", "中", "前"][roundi(pose.s_ratio * 2)] as String
	var lift := ["低", "中", "高"][roundi(pose.lift_ratio * 2)] as String
	var spin := ["无", "正", "反"][int(signf(pose.initial_angvel.x))] as String
	_button("side", "横移 · " + lateral, Rect2(16, 447, 104, 47))
	_button("depth", "纵移 · " + depth, Rect2(128, 447, 104, 47))
	_button("lift", "高度 · " + lift, Rect2(240, 447, 104, 47))
	_button("spin", "加旋 · " + spin, Rect2(16, 503, 104, 48))
	_turn_buttons(503)
	_primary("release", "同时释放")


func _turn_buttons(y: int) -> void:
	_button("roll", "翻转 30°", Rect2(128, y, 104, 48))
	_button("yaw", "平转 30°", Rect2(240, y, 104, 48))


func _result(view: Dictionary) -> void:
	var result: Dictionary = view.round_result
	var final: bool = view.phase == DuelMatch.Phase.MATCH_RESULT
	var winner: int = view.match_winner if final else result.winner
	var title := "本场" if final else "本轮"
	title += "获胜！" if winner == DuelMatch.Side.PLAYER else "落败"
	if result.exact_tie:
		title = "平局，重新投放"
	_panel(Rect2(20, 84, 320, 100), DuelVisuals.INK)
	_label(title, Rect2(20, 88, 320, 38), 24, DuelVisuals.YELLOW)
	var distances := "距挡板   %.1fu    /    %.1fu" % [result.player.remaining, result.ai.remaining]
	if result.same_cell:
		distances = "同格 · 前进   %.2fu    /    %.2fu" % [result.player.s, result.ai.s]
	_label(distances, Rect2(20, 132, 320, 36), 18, Color.WHITE)
	_panel(Rect2(16, 477, 328, 72), DuelVisuals.INK)
	for lane: int in 2:
		var info: Dictionary = result.player if lane == 0 else result.ai
		var text := "我方 " if lane == 0 else "对手 "
		text += DuelItems.get_item(info.item).display_name
		var x := 10 + lane * 170
		_label(
			text,
			Rect2(x, 483, 170, 28),
			16,
			DuelVisuals.SKY if lane == 0 else DuelVisuals.ORANGE,
		)
		if info.hit_end_wall:
			_label("碰到挡板", Rect2(x, 512, 170, 26), 15, Color("d3acff"))
	var next := "查看总分" if view.match_winner != DuelMatch.Side.NONE else "下一轮"
	if result.exact_tie:
		next = "重新投放"
	_primary("next", "再来一场" if final else next)


func _primary(key: String, title: String) -> void:
	_button(key, title, Rect2(16, 564, 328, 56), DuelVisuals.YELLOW)


func _button(key: String, title: String, rect: Rect2, color := NAVY) -> Button:
	var button := Button.new()
	button.name = key.to_pascal_case()
	button.text = title
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = FOCUS_NONE
	var primary := color == DuelVisuals.YELLOW
	var foreground := DuelVisuals.INK if primary else Color.WHITE
	for state: String in ["normal", "pressed", "hover", "disabled"]:
		var fill := color
		if state == "pressed":
			fill = color.darkened(0.18)
		elif state == "hover":
			fill = color.lightened(0.10)
		var style := _style(fill)
		if color.a > 0.0 and state != "pressed":
			style.border_width_bottom = 4
			style.border_color = Color("ca8a04") if primary else DuelVisuals.INK
		button.add_theme_stylebox_override(state, style)
		var suffix := "" if state == "normal" else "_" + state
		button.add_theme_color_override("font" + suffix + "_color", foreground)
	if _font != null:
		button.add_theme_font_override("font", _font)
	button.add_theme_font_size_override("font_size", 20 if primary else 15)
	button.pressed.connect(
		func() -> void:
			action.emit(key),
	)
	add_child(button)
	return button


func _label(text: String, rect: Rect2, px: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.position = rect.position
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	if _font != null:
		label.add_theme_font_override("font", _font)
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", color)
	add_child(label)
	return label


func _panel(rect: Rect2, color: Color) -> Panel:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(color))
	add_child(panel)
	return panel


func _style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(13)
	return style
