class_name DuelDropZone
extends Control

const START := 0.60
const CONFIRM := 0.80

var activation := 0.0
var active := false


static func glow(ratio: float) -> float:
	return smoothstep(START, CONFIRM, ratio)


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hide()


func _draw() -> void:
	var yellow := Color("facc15")
	var ink := Color.WHITE.lerp(Color("131d3b"), activation)
	var height := size.y * lerpf(0.12, 0.4, activation)
	var y := size.y - height
	var corners := PackedVector2Array([Vector2(0, y), Vector2(size.x, y), size, Vector2(0, size.y)])
	var top := Color(yellow, 0.0)
	var bottom := Color(yellow, lerpf(0.18, 1.0, activation))
	draw_polygon(corners, PackedColorArray([top, top, bottom, bottom]))
	var arrow := Vector2(size.x * 0.5, size.y - 18.0)
	draw_polyline(
		PackedVector2Array([arrow + Vector2(-10, -8), arrow, arrow + Vector2(10, -8)]),
		ink,
		4.0,
		true,
	)
	draw_string(
		get_theme_default_font(),
		Vector2(0, size.y - 38),
		"松手确认" if active else "拖到这里出场",
		HORIZONTAL_ALIGNMENT_CENTER,
		size.x,
		20,
		ink,
	)


func set_ratio(ratio: float) -> void:
	visible = ratio >= 0.0
	activation = glow(ratio)
	active = ratio >= CONFIRM
	queue_redraw()
