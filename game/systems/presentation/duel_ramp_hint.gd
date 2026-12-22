extends Control

const TABLE := preload("res://systems/input/duel_tabletop_controller.gd")
const PERIOD := 1.65

var _span := 0.0
var _time := 0.0
var _reduced := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()


func _process(delta: float) -> void:
	if visible:
		_time = fmod(_time + delta, PERIOD)
		queue_redraw()


func _draw() -> void:
	var scale_px := minf(_span / 150.0, 1.2)
	for i: int in 3:
		var phase := _time / PERIOD - 0.15 * i
		var light := 0.55
		if not _reduced:
			light = smoothstep(0.0, 0.25, phase) * (1.0 - smoothstep(0.25, 0.65, phase))
		var at := Vector2.UP * (_span * (0.25 + 0.25 * i) + light * 3.0 * scale_px)
		var arm := Vector2(32, 13) * scale_px
		var points := PackedVector2Array([at + Vector2(-arm.x, arm.y), at, at + arm])
		var color := Color("4997cc").lerp(Color("dcfbff"), light)
		draw_polyline(points, color, 6.0 * scale_px, true)
		for tip: Vector2 in [points[0], points[2]]:
			draw_circle(tip, 3.0 * scale_px, color, true, -1.0, true)


# 和物品共用机位，箭头按逻辑像素绘制，降采样时仍然清晰。
func present(pixels: DuelPixelViewport, table: DuelTabletopController, reduced: bool) -> void:
	if table.ramp_occupied() or pixels.size.x < 2 or pixels.size.y < 2:
		hide()
		return
	var camera := pixels.cameras[0]
	var start := table.to_global(Vector3(0, TABLE.TOP, TABLE.START_LINE_Z))
	var end := table.to_global(Vector3(0, TABLE.RAMP_END_Y, -TABLE.HALF.z))
	position = camera.unproject_position(start) * pixels.pixel_scale
	var span := position.y - camera.unproject_position(end).y * pixels.pixel_scale
	if not visible or _reduced != reduced or not is_equal_approx(_span, span):
		_span = span
		_reduced = reduced
		_time = 0.0
		set_process(not reduced)
		show()
		queue_redraw()
