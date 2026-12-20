extends Control

signal navigate(page: int)
signal listen(key: String, kind: String)
signal mute_changed
signal inspected(enabled: bool)
signal pose_selected(key: String)

const STAGE := preload("res://playtests/items_stage.gd")
const UI := preload("res://systems/presentation/duel_visuals.gd")
const ICONS := preload("res://assets/ui/duel_controls.svg")
const PHASES := ["主菜单", "对阵", "桌面", "确认", "亮牌", "准备", "滑行", "小局", "同格", "终局"]
const LINEUP := len(PHASES)
const FIRST_ITEM := LINEUP + 1
const SOUNDBOARD := FIRST_ITEM + len(DuelItems.DISPLAY_IDS)
const PAGES := SOUNDBOARD + 1
const OPPONENT := "BitRunner007"

var body: Font
var display: Font
var muted: bool
var page: int
var stage := STAGE.new()
var _w: float
var _h: float
var _fixture := -1
var _inspect := false
var _details: Label
var _center_label: Label
var _speaker: Button


func present(index: int) -> void:
	page = index
	_w = size.x
	_h = size.y
	stage.size = size
	add_child(stage)
	match page:
		0:
			_menu()
		1:
			_versus()
		2, 3:
			_table(page == 3)
		4, 5:
			_prepare(page == 4)
		6, 7, 8:
			_race()
		9:
			_results()
		LINEUP:
			_lineup()
		SOUNDBOARD:
			_audio()
		_:
			_item(DuelItems.get_item(DuelItems.DISPLAY_IDS[page - FIRST_ITEM]))
	_footer()


func set_muted(enabled: bool) -> void:
	muted = enabled
	if is_instance_valid(_speaker):
		_speaker.icon = _icon(3 if muted else 2)


func toggle_structure() -> void:
	_inspect = not _inspect
	stage.inspect(_inspect)
	_center_label.visible = _inspect
	inspected.emit(_inspect)
	_details.text = "蓝线  碰撞包围    黄点  计分    红点  质心" if _inspect else "拖动模型查看各面"


func advance_pose() -> void:
	var id: String = DuelItems.DISPLAY_IDS[page - FIRST_ITEM]
	_fixture = (_fixture + 1) % (DuelItems.GAMEPLAY_COUNT + 1)
	var fixture := DuelItems.baseline_fixture(id)
	if _fixture > 0:
		fixture = DuelItems.gameplay_fixture(id, "%s_gp_%d" % [id, _fixture])
	stage.pose(fixture.quaternion)
	pose_selected.emit(fixture.id)
	_details.text = "%s    ω %s" % [fixture.id, fixture.initial_angvel]


func _style(background: Color, edge: Color, radius: int, lip := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = edge
	style.set_corner_radius_all(radius)
	style.set_border_width_all(2)
	style.border_width_bottom += lip
	return style


func _panel(rect: Rect2, color := UI.INDIGO, edge := UI.LINE, radius := 16, lip := 0) -> void:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(color, edge, radius, lip))
	add_child(panel)


func _text(
	value: String,
	y: float,
	px: int,
	color := Color.WHITE,
	x := 16.0,
	width := 0.0,
) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = Vector2(x, y)
	label.size = Vector2(width if width > 0 else _w - x * 2.0, px * 1.55)
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_override("font", display if px >= 22 else body)
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", color)
	if px >= 22:
		label.add_theme_constant_override("outline_size", 5)
		label.add_theme_color_override("font_outline_color", UI.INK)
	add_child(label)
	return label


func _button(
	rect: Rect2,
	value: String,
	action: Callable,
	primary := false,
	icon := -1,
	px := 14,
) -> Button:
	var button := Button.new()
	button.position = rect.position
	button.size = rect.size
	button.text = value
	button.add_theme_font_override("font", body)
	button.add_theme_font_size_override("font_size", px)
	var bg := UI.YELLOW if primary else Color("243c78")
	var tint := UI.INK if primary else Color.WHITE
	var edge := Color("b67404") if primary else UI.INK
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style := _style(bg.lightened(0.1) if state == "hover" else bg, edge, 14, 4)
		if state == "pressed":
			style.border_width_bottom = 2
			style.expand_margin_top = -3
			style.content_margin_top = 6
		if state == "focus":
			style.draw_center = false
			style.border_color = UI.SKY
			style.border_width_bottom = 2
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", tint)
	for state: String in ["hover", "focus", "pressed", "hover_pressed"]:
		button.add_theme_color_override("font_" + state + "_color", tint)
	if icon >= 0:
		button.icon = _icon(icon)
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.pressed.connect(action)
	add_child(button)
	return button


func _icon(index: int) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = ICONS
	texture.region = Rect2(index * 32, 0, 32, 32)
	return texture


func _image(texture: Texture2D, rect: Rect2) -> void:
	var image := TextureRect.new()
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.position = rect.position
	image.size = rect.size
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(image)


func _avatar(player: bool, mood: String, center: Vector2, diameter: int) -> void:
	var avatar := UI.avatar(player, mood, diameter)
	avatar.position = center - avatar.size * 0.5
	add_child(avatar)


func _nav(target: int) -> Callable:
	return navigate.emit.bind(target)


func _footer() -> void:
	var y := _h - 60
	var section := "音画  /  回到菜单"
	var next := 0
	if page < LINEUP:
		section = "%02d   %s   ·   看物品" % [page + 1, PHASES[page]]
		next = LINEUP
	elif page == LINEUP:
		section = "表情与音效"
		next = SOUNDBOARD
	elif page < SOUNDBOARD:
		section = "%02d / %02d   ·   比例对照" % [page - FIRST_ITEM + 1, DuelItems.DISPLAY_IDS.size()]
		next = LINEUP
	_button(Rect2(16, y, 48, 44), "", _nav(posmod(page - 1, PAGES)), false, 0).tooltip_text = "上一页"
	_button(Rect2(70, y, _w - 140, 44), section, _nav(next))
	_button(Rect2(_w - 64, y, 48, 44), "", _nav((page + 1) % PAGES), false, 1).tooltip_text = "下一页"


func _mute() -> void:
	_speaker = _button(Rect2(_w - 62, 14, 46, 46), "", mute_changed.emit, false, 3 if muted else 2)
	_speaker.tooltip_text = "切换静音"


func _menu() -> void:
	_mute()
	_image(load(UI.TITLE), Rect2(22, 60, _w - 44, _w * 0.425))
	var center := Vector2(_w * 0.5, _h * 0.56)
	stage.deck(Rect2(18, center.y - 38, _w - 36, 131))
	stage.show_item("balloon", center + Vector2(92, -63), 348)
	stage.show_item("book", center + Vector2(-85, -16), 345, Vector3(0.67, 0.55, 0))
	stage.show_item("mug", center + Vector2(7, 7), 544, Vector3(0.5, -0.35, 0), true)
	stage.show_item("sponge", center + Vector2(-93, 61), 391)
	stage.show_item("rubber_ball", center + Vector2(102, 52), 424)
	_button(Rect2(34, _h - 139, _w - 68, 58), "开始对决", _nav(1), true, -1, 22)


func _versus() -> void:
	var center := _w * 0.5
	_avatar(false, "smug", Vector2(center, _h * 0.115), 96)
	_text(OPPONENT, _h * 0.115 + 48, 16, UI.ORANGE)
	_text("VS", _h * 0.26 - 12, 36, UI.YELLOW)
	_panel(Rect2(center - 60, _h * 0.26 + 46, 120, 29))
	_text("五局三胜", _h * 0.26 + 49, 14)
	_avatar(true, "calm", Vector2(center, _h * 0.47 + 8), 96)
	_text("玩家", _h * 0.47 + 56, 16, UI.SKY)
	_image(load(UI.GOAL), Rect2(center - 78, _h - 245, 156, 48))
	var rules := ["每件物品只能出场一次", "停得离终点挡板越近越好", "先赢 3 局就获胜"]
	for index: int in rules.size():
		var y := _h - 190 + index * 35
		_text(str(index + 1), y - 4, 22, UI.YELLOW, center - 129, 32)
		var rule := _text(rules[index], y, 16, Color.WHITE, center - 86, 225)
		rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT


func _score(mood: String, score := "1 : 1") -> void:
	_mute()
	_panel(Rect2(16, 12, _w - 86, 56))
	_avatar(true, "calm", Vector2(38, 40), 36)
	_avatar(false, mood, Vector2(_w - 92, 40), 36)
	_text("玩家", 29, 14, UI.SKY, 58, 42)
	_text(score, 22, 22, Color.WHITE, 104, _w - 304)
	_text(OPPONENT, 30, 12, UI.ORANGE, _w - 199, 87)


func _race_bar(player: float, opponent: float) -> void:
	_mute()
	_panel(Rect2(16, 12, _w - 86, 56))
	_avatar(true, "calm", Vector2(37, 40), 32)
	_avatar(false, "confused", Vector2(_w - 91, 40), 32)
	_text("1", 22, 22, UI.SKY, 53, 21)
	_text("1", 22, 22, UI.ORANGE, _w - 128, 21)
	_text("玩家领先 %.1fu" % (opponent - player), 16, 16, UI.YELLOW, 74, _w - 202)
	var detail := "距终点 玩家 %.1fu · 对手 %.1fu" % [player, opponent]
	_text(detail, 42, 11, UI.MUTED, 74, _w - 202)


func _bubble(value: String) -> void:
	_panel(Rect2(_w - 175, 83, 154, 36), Color.WHITE, UI.INK, 13)
	var tail := Polygon2D.new()
	tail.polygon = PackedVector2Array(
		[Vector2(_w - 114, 90), Vector2(_w - 92, 66), Vector2(_w - 95, 90)]
	)
	add_child(tail)
	_text(value, 89, 14, UI.INK, _w - 174, 152)


func _trackball() -> void:
	var pos := Vector2(_w - 112, _h - 185)
	_panel(Rect2(pos, Vector2(96, 96)), UI.INDIGO, UI.SKY, 48)
	_panel(Rect2(pos + Vector2(12, 12), Vector2(72, 72)), UI.BLUE, UI.INK, 36, 4)
	_image(_icon(5), Rect2(pos + Vector2(32, 20), Vector2(32, 32)))
	var hint := "先点选物品" if page == 2 else "按住旋转"
	_text(hint, pos.y + 51, 12, Color.WHITE, pos.x, 96)


func _table(confirm: bool) -> void:
	_score("thinking" if not confirm else "calm")
	_bubble("已就绪" if confirm else "试玩  气球")
	_text("第 3 局", 88, 14, UI.YELLOW, 20, 79)
	var top := _h * 0.32 if not confirm else _h * 0.51
	var depth := _h * 0.31
	stage.deck(Rect2(17, top, _w - 34, depth))
	for i: int in range(2, 6):
		var position_x := _w * (0.31 if i % 2 == 0 else 0.69)
		var position_y := top + (0.26 if i < 4 else 0.73) * depth
		var held := confirm and i == 3
		stage.show_item(
			DuelItems.IDS[i],
			Vector2(position_x, position_y - (25 if held else 0)),
			322 if held else 248,
			Vector3(0.84, -0.3, 0),
		)
	if confirm:
		_panel(Rect2(22, 128, _w - 44, 168), UI.INDIGO, UI.INK, 20, 5)
		_text("就用它出场？", 137, 16)
		_text("马克杯", 162, 22, UI.YELLOW)
		_text("本轮确认后不能更换", 201, 14, UI.MUTED)
		_button(Rect2(36, 232, _w * 0.5 - 42, 48), "再想想", _nav(2))
		_button(Rect2(_w * 0.5 + 6, 232, _w * 0.5 - 42, 48), "确认出场", _nav(4), true)
	else:
		_panel(Rect2(16, 129, _w - 32, 37))
		_text("已出场    海绵 22.6u    订书机 19.2u", 135, 14, UI.MUTED)
		_text("拖到这里选中", _h - 156, 16, UI.YELLOW, 16, _w - 140)
		_image(_icon(4), Rect2((_w - 140) * 0.5, _h - 123, 32, 32))
		_trackball()


func _prepare(reveal: bool) -> void:
	_score("calm" if reveal else "sweating")
	_bubble("对手本轮：气球")
	if reveal:
		stage.show_item("mug", Vector2(_w * 0.27, _h * 0.43), 500)
		stage.show_item("balloon", Vector2(_w * 0.73, _h * 0.43), 390)
		_text("马克杯", _h * 0.56, 16, UI.SKY, 17, _w * 0.5 - 17)
		_text("气球", _h * 0.56, 16, UI.ORANGE, _w * 0.5, _w * 0.5 - 17)
		_panel(Rect2(16, _h * 0.65, _w - 32, 94))
		_text("玩家  51%                    49%  对手", _h * 0.65 + 9, 16)
		_panel(Rect2(36, _h * 0.65 + 38, _w - 72, 12), UI.ORANGE, UI.ORANGE, 5)
		_panel(Rect2(36, _h * 0.65 + 38, (_w - 72) * 0.51, 12), UI.SKY, UI.SKY, 5)
		_text("基础胜率，不含摆放与旋转", _h * 0.65 + 59, 14, UI.MUTED)
		_text("排版示例", _h * 0.65 + 103, 12, UI.MUTED)
	else:
		_text("3s", 112, 36, UI.UPSET)
		stage.deck(Rect2(20, _h * 0.38, _w - 40, _h * 0.27))
		stage.show_item("mug", Vector2(_w * 0.5, _h * 0.46), 690, Vector3(0.68, -0.4, 0), true)
		_trackball()


func _race() -> void:
	var player := 9.6 if page == 6 else 4.2
	var opponent := 10.8 if page == 6 else 6.1
	if page == 6:
		_race_bar(player, opponent)
	else:
		_score("defeat", "2 : 1")
	var center := _w * 0.5
	if page == 8:
		stage.show_item("balloon", Vector2(center, _h * 0.29), 380)
		stage.show_item("mug", Vector2(center, _h * 0.72), 565)
		var seam := _h * 0.5
		_panel(Rect2(16, seam - 58, _w - 32, 116), UI.INDIGO, UI.TIE)
		_text("同一格，精确比较", seam - 51, 16, UI.YELLOW)
		_text("对手   30.72u", seam - 23, 16, UI.ORANGE)
		_text("玩家   30.77u", seam + 1, 16, UI.SKY)
		_text("玩家胜     2 : 1", seam + 28, 14, UI.WIN)
		return
	stage.lanes(144.0 if page == 6 else 260.0)
	var upper := stage.lane_point(false, opponent)
	var lower := stage.lane_point(true, player)
	_panel(Rect2(14, upper.y - 15, 44, 30), UI.INDIGO, UI.ORANGE, 9)
	_panel(Rect2(14, lower.y - 15, 44, 30), UI.INDIGO, UI.SKY, 9)
	_text("对手", upper.y - 11, 14, UI.ORANGE, 14, 44)
	_text("玩家", lower.y - 11, 14, UI.SKY, 14, 44)
	stage.show_item("mug", lower, 326)
	if page == 6:
		stage.show_item("balloon", upper, 275)
	else:
		stage.show_item("rubber_ball", upper, 510)
		_panel(Rect2(16, 86, _w - 32, 126))
		_text("玩家赢得本局", 91, 22, UI.YELLOW)
		_text("距挡板    %.1fu   /   %.1fu" % [player, opponent], 132, 16)
		_panel(Rect2(center - 108, 168, 102, 32), UI.WALL, UI.INK)
		_panel(Rect2(center + 6, 168, 102, 32), UI.UPSET, UI.INK)
		_text("撞板反弹", 172, 14, UI.INK, center - 108, 102)
		_text("爆冷翻盘", 172, 14, UI.INK, center + 6, 102)


func _results() -> void:
	_text("对决胜利", 24, 36, UI.YELLOW)
	_avatar(true, "victory", Vector2(76, 135), 84)
	_avatar(false, "defeat", Vector2(_w - 76, 135), 84)
	_text("3 : 2", 109, 36)
	_text("玩家", 180, 16, UI.SKY, 17, 118)
	_text(OPPONENT, 180, 16, UI.ORANGE, _w - 135, 118)
	var top := _h * 0.36
	_panel(Rect2(16, top, _w - 32, 239))
	_text("逐轮战绩", top + 12, 16)
	var results := [
		"海绵    22.6u    21.1u    订书机",
		"订书机    19.2u    24.8u    海绵",
		"马克杯      4.2u      6.1u    气球",
		"气球    10.8u      7.9u    肥皂",
		"肥皂      2.5u      3.6u    马克杯",
	]
	for i: int in results.size():
		_text(results[i], top + 51 + 35 * i, 14, UI.SKY if i in [1, 2, 4] else UI.ORANGE)
	_button(Rect2(16, _h - 128, _w * 0.5 - 22, 50), "再来一场", _nav(1), true)
	_button(Rect2(_w * 0.5 + 6, _h - 128, _w * 0.5 - 22, 50), "返回主菜单", _nav(0))


func _lineup() -> void:
	_text("物品比例对照", 12, 26, UI.YELLOW)
	_text("同一比例   ·   点选查看特写   ·   黄字暂未入池", 56, 14)
	var step := (_h - 156) / 4.0
	var scale_px := minf((_w - 32) / 1.72, (step - 30.0) / 0.48)
	var index := 0
	for row: int in 4:
		var columns: int = [4, 4, 3, 2][row]
		var span := (_w - 24) / columns
		for column: int in columns:
			var item := DuelItems.get_item(DuelItems.DISPLAY_IDS[index])
			var x := 12 + column * span
			var y := 84 + row * step
			var center := Vector2(x + span * 0.5, y + step * 0.4)
			stage.show_item(item.id, center, scale_px, Vector3(0.3, -0.38, 0))
			var tint := Color.WHITE if item.id in DuelItems.PLAYABLE_IDS else UI.YELLOW
			_text(item.display_name, y + step - 26, 13, tint, x, span)
			var target := Button.new()
			target.flat = true
			target.position = Vector2(x, y)
			target.size = Vector2(span, step)
			target.accessibility_name = item.display_name
			target.pressed.connect(_nav(FIRST_ITEM + index))
			add_child(target)
			index += 1


func _item(item: DuelItems.Item) -> void:
	_mute()
	_text(item.id.to_upper().replace("_", "  "), 26, 14, UI.SKY)
	_text(item.display_name, 58, 36, UI.YELLOW)
	var com := item.center_of_mass * 1000
	_center_label = _text("质心偏移  (%.1f, %.1f, %.1f) mm" % [com.x, com.y, com.z], 109, 13)
	_center_label.hide()
	var center := Vector2(_w * 0.5, _h * 0.41)
	var extent := item.dimensions.length()
	stage.deck(Rect2(22, center.y + 25, _w - 44, 78))
	var angle := Vector3(0.5, -0.86 if item.id == "stapler" else -0.48, 0)
	if item.id in ["penguin_tumbler", "piggy_bank", "poop_plush"]:
		angle = Vector3(0.2, -0.32, 0)
	stage.show_item(item.id, center, minf(_w - 58, _h - 370) / extent, angle, true)
	_panel(Rect2(16, _h - 236, _w - 32, 93))
	var mm := item.dimensions * 1000
	_text("%.1f × %.1f × %.1f mm" % [mm.x, mm.y, mm.z], _h - 229, 16)
	_text(
		"%s    /    %d g    /    %d 个碰撞体"
		% [item.material, roundi(item.mass * 1000), item.colliders.size()],
		_h - 201,
		14,
		UI.MUTED,
	)
	_details = _text("拖动模型查看各面", _h - 174, 12, UI.SKY)
	var span := (_w - 50) / 4
	_button(Rect2(16, _h - 130, span, 50), "结构", toggle_structure)
	_button(Rect2(22 + span, _h - 130, span, 50), "姿态", advance_pose)
	if not DuelSounds.TIMBRES.has(item.id):
		_text("音色暂未接入", _h - 117, 14, UI.MUTED, 28 + span * 2, span * 2 + 6)
		return
	_button(
		Rect2(28 + span * 2, _h - 130, span, 50),
		"撞击",
		listen.emit.bind(item.id, "impact"),
		true,
	)
	_button(
		Rect2(34 + span * 3, _h - 130, span, 50),
		"摩擦",
		listen.emit.bind(item.id, "slide"),
		true,
	)


func _audio() -> void:
	_mute()
	_text("表情与音效", 24, 22, UI.YELLOW)
	var names := ["平静", "思考", "流汗", "得意", "疑惑", "震惊", "胜利", "失落"]
	for i: int in 8:
		var x := 16 + (_w - 32) * (i % 4 + 0.5) / 4.0
		var y := 114.0 if i < 4 else 210.0
		_avatar(i < 4, UI.EMOTIONS[i], Vector2(x, y), 62)
		_text(names[i], y + 34, 12, UI.MUTED, x - 32, 64)
	var labels := ["亮牌", "倒计时", "释放", "撞板", "同格", "小局胜利", "整局胜利", "菜单曲", "胜利曲", "失败曲"]
	var sounds := DuelSounds.CUES.keys() + UI.MUSIC
	var step := (_h - 351) / 5.0
	for i: int in labels.size():
		var rect := Rect2(
			16 + (i % 2) * (_w * 0.5 - 10),
			274 + floori(i / 2.0) * step,
			_w * 0.5 - 22,
			46,
		)
		_button(rect, labels[i], listen.emit.bind(sounds[i], "music" if i >= 7 else "cue"), i >= 7)
