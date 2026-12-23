class_name DuelOpeningControls
extends Label

const SHOTS := ["对阵", "热身", "胆怯与提起", "悬空与俯冲", "追赶", "转侧", "读尺"]
const SPEEDS := [0.25, 0.5, 1.0, 1.5, 2.0]
const STARTS := DuelOpeningFilm.STARTS
const LIGHTS := { "a": "A 原版", "b": "B 柔光", "c": "C 混合", "n": "纯原生" }
const FRAMES := { "触坡": 65, "高弹": 78, "落地": 89, "双轨": 115, "停点": 158 }

var _game: DuelGame
var _paused := false
var _loop := false
var _speed := 2
var _play: Button


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var film := _game.arena.film
	if film == null:
		return
	var t := _game.hud.opening_time()
	var amount := -1.0 if event.shift_pressed else 1.0
	match event.keycode:
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7:
			_game.hud.seek_opening(STARTS[event.keycode - KEY_1])
		KEY_SPACE:
			_paused = not _paused
		KEY_L:
			_loop = not _loop
		KEY_LEFT, KEY_RIGHT:
			_paused = true
			_game.hud.seek_opening(t + (1.0 if event.keycode == KEY_RIGHT else -1.0) / 30.0)
		KEY_MINUS, KEY_EQUAL:
			_speed = clampi(
				_speed + (1 if event.keycode == KEY_EQUAL else -1),
				0,
				SPEEDS.size() - 1,
			)
		KEY_H:
			film.height = clampf(film.height + amount * 0.025, -0.075, 0.45)
		KEY_D:
			film.distance = clampf(film.distance + amount * 0.05, 0.8, 1.8)
		KEY_F:
			film.fov_offset = clampf(film.fov_offset + amount * 2.0, -12, 18)
		KEY_V:
			film.follow = clampf(film.follow + amount * 0.1, 0, 1.0)
		KEY_R:
			_game.hud.reduced_motion = not _game.hud.reduced_motion
		KEY_TAB:
			visible = not visible
		_:
			return
	get_viewport().set_input_as_handled()


func attach(game: DuelGame) -> void:
	_game = game
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_font_override("font", DuelVisuals.font("rubik", 600))
	add_theme_font_size_override("font_size", 12)
	add_theme_color_override("font_shadow_color", Color.BLACK)
	position = Vector2(6, 6)
	game.add_child(self)
	game.act("start")
	_game.hud.seek_opening(DuelOpeningFilm.WARMUP)


func compare_lighting(mode: String, frame: int) -> void:
	hide()
	var lights := _row(8 + _game.hud.safe_insets.y)
	var group := ButtonGroup.new()
	for id: String in LIGHTS:
		var button := _choice(lights, LIGHTS[id])
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = id == mode
		button.pressed.connect(_game.arena.set_lighting.bind(id))
	_game.arena.set_lighting(mode)
	# 复用字幕区，避免在高弹时遮住球正下方的影子。
	var bottom := _game.hud.safe_insets.w
	var dock := ColorRect.new()
	dock.color = DuelVisuals.INDIGO
	dock.mouse_filter = MOUSE_FILTER_IGNORE
	_game.add_child(dock)
	dock.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	dock.offset_top = -92 - bottom
	var shots := _row(-68 - bottom)
	for label: String in FRAMES:
		_choice(shots, label).pressed.connect(_freeze.bind(FRAMES[label]))
	_play = _choice(shots, "暂停")
	_play.pressed.connect(
		func() -> void:
			_paused = not _paused,
	)
	_speed = 1
	if frame > 0:
		_freeze(clampi(frame, 7, 208))
	else:
		_game.hud.seek_opening(DuelOpeningFilm.OPEN)


func advance(delta: float) -> void:
	var film := _game.arena.film
	var t := _game.hud.opening_time()
	var index: int = DuelPresentation.opening_shot(t, false).index - 1
	var dt: float = delta * SPEEDS[_speed]
	if _play != null:
		_play.text = "播放" if _paused else "暂停"
	if not _paused:
		if _play != null and t + dt >= DuelOpeningFilm.STARTS[5]:
			_game.hud.seek_opening(DuelOpeningFilm.OPEN)
		elif t + dt >= STARTS[index + 1] and (_loop or index == SHOTS.size() - 1):
			_game.hud.seek_opening(STARTS[index] if _loop else STARTS[1])
		else:
			_game.hud.advance_time(dt)
	text = "1–7 %s %.2fs  %s  %s×  %s\n" % [
		SHOTS[index],
		t,
		"暂停" if _paused else "播放",
		SPEEDS[_speed],
		"循环" if _loop else "",
	]
	text += "H 高 %.2f   D 距 %.2f   F 视野 %+.0f   V 跟随 %.1f\n" % [
		film.height,
		film.distance,
		film.fov_offset,
		film.follow,
	]
	text += "空格暂停  左右逐帧  ± 变速  L 循环  Shift 减小\nR 减弱动态  Tab 隐藏"


func _freeze(frame: int) -> void:
	_paused = true
	_game.hud.seek_opening(DuelOpeningFilm.FALL + (frame - DuelOpeningFilm.RELEASE) / 30.0)


func _row(y: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	_game.add_child(row)
	row.set_anchors_preset(PRESET_CENTER_TOP if y > 0 else PRESET_CENTER_BOTTOM)
	row.offset_left = -170
	row.offset_right = 170
	row.offset_top = y
	row.offset_bottom = y + 44
	row.add_theme_constant_override("separation", 4)
	return row


func _choice(row: HBoxContainer, label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.focus_mode = FOCUS_NONE
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.add_theme_font_override("font", DuelVisuals.font("rubik", 700))
	button.add_theme_font_size_override("font_size", 14)
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var selected := state.ends_with("pressed")
		var color := DuelVisuals.YELLOW if selected else DuelVisuals.INK
		var border := DuelVisuals.YELLOW_LIP if selected else DuelVisuals.LINE
		button.add_theme_stylebox_override(state, DuelHudSkin.style(color, 12, border, 2))
		var key := "font_color" if state == "normal" else "font_%s_color" % state
		button.add_theme_color_override(key, DuelVisuals.INK if selected else DuelVisuals.IVORY)
	row.add_child(button)
	return button
