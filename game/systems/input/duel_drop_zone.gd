class_name DuelDropZone
extends Control

const START := 0.72
const CONFIRM := 0.87
const UI := preload("res://systems/presentation/duel_visuals.gd")

var bottom_inset := 0.0:
	set(value):
		bottom_inset = value
		queue_redraw()
var activation := 0.0
var active := false
var _font := UI.ui_font(900)


static func glow(ratio: float) -> float:
	return smoothstep(START, CONFIRM, ratio)


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _draw() -> void:
	var height := size.y * lerpf(0.11, 0.22, activation)
	var top := size.y - height
	if active:
		_band(top, top + 0.42 * height, 0.0, 0.55)
		_band(top + 0.42 * height, top + 0.74 * height, 0.55, 1.0)
		_band(top + 0.74 * height, size.y, 1.0, 1.0)
	else:
		var opacity := lerpf(0.36, 1.0, activation)
		_band(top, top + 0.66 * height, 0.0, opacity * 0.62)
		_band(top + 0.66 * height, size.y, opacity * 0.62, opacity)
	if activation > 0.0:
		var edge := PackedVector2Array()
		for i: int in 49:
			var angle := PI + PI * i / 48.0
			edge.append(Vector2(size.x * (0.5 + cos(angle) * 0.38), top + 11.0 + sin(angle) * 14.0))
		draw_polyline(edge, Color(UI.YELLOW, activation), 2.5, true)
	var bottom := size.y - maxf(10.0, bottom_inset)
	if not active:
		_prompt(bottom + 2.0, UI.INK)
	_prompt(bottom, UI.YELLOW.lerp(UI.INDIGO, activation))


func set_ratio(ratio: float) -> void:
	visible = ratio >= 0.0
	activation = glow(ratio)
	active = ratio >= CONFIRM
	queue_redraw()


func _band(top: float, bottom: float, from: float, to: float) -> void:
	var corners := PackedVector2Array(
		[Vector2(0, top), Vector2(size.x, top), Vector2(size.x, bottom), Vector2(0, bottom)]
	)
	var a := Color(UI.YELLOW, from)
	var b := Color(UI.YELLOW, to)
	draw_polygon(corners, PackedColorArray([a, a, b, b]))


func _prompt(bottom: float, ink: Color) -> void:
	var arrow := Vector2(size.x * 0.5, bottom - 2.0)
	draw_polyline(
		PackedVector2Array([arrow + Vector2(-10, -8), arrow, arrow + Vector2(10, -8)]),
		ink,
		3.0,
		true,
	)
	draw_string(
		_font,
		Vector2(0, bottom - 16),
		"松手确认出战" if active else "拖到底部确认出战",
		HORIZONTAL_ALIGNMENT_CENTER,
		size.x,
		18,
		ink,
	)
