class_name DuelOpeningOverlay
extends Control

const UI := preload("res://systems/presentation/duel_visuals.gd")

var _frame := 0.0
var _pin := Vector2.ZERO
var _celebration := Vector2.ZERO
var _solo := false
var _points := PackedVector2Array()
var _result: Dictionary
var _unit := 0.0
var _font := UI.font("rubik", 700)
var _numbers := UI.font("fredoka", 700)


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _draw() -> void:
	if _points.is_empty() and not _solo:
		return
	if _frame < DuelOpeningFilm.RELEASE + 4.0:
		var pin := _pin
		_chip(pin, "你", UI.SKY, 44, 18)
		draw_colored_polygon(
			PackedVector2Array([pin + Vector2(-6, 12), pin + Vector2(6, 12), pin + Vector2(0, 21)]),
			UI.SKY,
		)
	if _frame < DuelOpeningFilm.RULER:
		return
	if _solo:
		_sparkles((_frame - DuelOpeningFilm.WIN) / 30.0)
		return
	var mid := (_points[0].y + _points[1].y) * 0.5
	draw_rect(Rect2(0, mid - 17, size.x, 34), UI.INK)
	for n: int in range(1, int(DuelTrack.FINISH_CELLS) + 1):
		var x: float = _points[0].x + (n - _result.player.s) * _unit
		if x < 0 or x > size.x:
			continue
		draw_line(Vector2(x, mid - 16), Vector2(x, mid - 8), Color.WHITE, 2)
		draw_string(
			_numbers,
			Vector2(x - 14, mid + 9),
			str(n),
			HORIZONTAL_ALIGNMENT_CENTER,
			28,
			13,
			Color.WHITE,
		)
	for lane: int in 2:
		var color := UI.SKY if lane == 0 else UI.ORANGE
		var point := _points[lane]
		var sign_y := 1 if lane == 0 else -1
		var pin := Vector2(point.x, mid + sign_y * 15)
		var edge := point.y - sign_y * 16
		draw_line(pin, Vector2(point.x, edge), color, 3)
		draw_circle(pin, 4, color)
		var value: float = _result.player.s if lane == 0 else _result.ai.s
		var label := point + Vector2(0, sign_y * 59)
		if lane == 0 and _frame >= DuelOpeningFilm.WIN and _result.winner == DuelTrack.Side.PLAYER:
			color = UI.YELLOW
		_chip(label, "%.1f" % value, color, 68, 20)


func present(
	seconds: float,
	film: DuelOpeningFilm,
	hero: Vector3,
	pixels: DuelPixelViewport,
	reduced: bool,
) -> void:
	_frame = DuelOpeningFilm.frame_at(seconds)
	_result = film.result
	_solo = (
		not reduced and _frame >= DuelOpeningFilm.WIN and _result.winner == DuelTrack.Side.PLAYER
	)
	_points.clear()
	var camera := pixels.cameras[0]
	if _frame < DuelOpeningFilm.RELEASE + 4.0:
		var point := hero if seconds < DuelOpeningFilm.DEMO else film.actor(seconds, reduced).origin
		var center := camera.unproject_position(point) * pixels.pixel_scale
		_points.append(center)
		var stretch := DuelOpeningFilm.reaction(seconds, reduced).basis.y.length()
		var top := point + camera.global_basis.y * (0.085 * stretch)
		var top_y := camera.unproject_position(top).y * pixels.pixel_scale
		_pin = Vector2(center.x, maxf(28, top_y - 32))
	elif _solo:
		var ball := film.actor(seconds, false).origin
		_celebration = camera.unproject_position(ball) * pixels.pixel_scale
	elif _frame >= DuelOpeningFilm.RULER:
		# 两条落点线分别从物品投影指向共尺。
		for lane: int in 2:
			var anchor := film.pose(_frame, lane).origin
			_points.append(camera.unproject_position(anchor) * pixels.pixel_scale)
		_unit = (_points[0].x - _points[1].x) / (_result.player.s - _result.ai.s)
	queue_redraw()


func _sparkles(t: float) -> void:
	var u := (t - 0.32) / 0.65
	if u <= 0 or u >= 1:
		return
	for i: int in 5:
		var ray := Vector2.RIGHT.rotated(-PI * (i + 0.2) / 4.4)
		var center := _celebration + ray * size.x * (0.25 + 0.16 * u)
		var r := (10.0 if i % 2 == 0 else 15.0) * sin(PI * u)
		var star := PackedVector2Array()
		for j: int in 8:
			star.append(
				center + Vector2.UP.rotated(j * PI / 4.0) * r * (1.0 if j % 2 == 0 else 0.29)
			)
		draw_colored_polygon(star, UI.YELLOW if i % 2 == 0 else Color.WHITE)


func _chip(center: Vector2, text: String, color: Color, width: float, px: int) -> void:
	var rect := Rect2(center - Vector2(width / 2, 16), Vector2(width, 32))
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(9)
	draw_style_box(style, rect)
	draw_string(
		_font,
		rect.position + Vector2(0, 23),
		text,
		HORIZONTAL_ALIGNMENT_CENTER,
		width,
		px,
		UI.INK,
	)
