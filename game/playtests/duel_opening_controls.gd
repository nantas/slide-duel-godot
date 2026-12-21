class_name DuelOpeningControls
extends Label

const SHOTS := ["对阵", "热身", "胆怯与提起", "悬空与俯冲", "追赶", "转侧", "读尺"]
const SPEEDS := [0.25, 0.5, 1.0, 1.5, 2.0]
const STARTS := DuelOpeningFilm.STARTS

var _game: DuelGame
var _paused := false
var _loop := false
var _speed := 2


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


func advance(delta: float) -> void:
	var film := _game.arena.film
	var t := _game.hud.opening_time()
	var index: int = DuelPresentation.opening_shot(t, false).index - 1
	var dt: float = delta * SPEEDS[_speed]
	if not _paused:
		if t + dt >= STARTS[index + 1] and (_loop or index == SHOTS.size() - 1):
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
