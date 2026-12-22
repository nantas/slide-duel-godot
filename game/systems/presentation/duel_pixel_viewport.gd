class_name DuelPixelViewport
extends Control

const PLAYER := 0
const OPPONENT := 1

var cameras: Array[Camera3D] = []
var views: Array[SubViewport] = []
var pixel_scale := 1
var split := false
var _screens: Array[LaneScreen] = []
var _rulers: Array[Line2D] = []
var _pins: Array[Polygon2D] = []


## 每个 3D 像素占用的逻辑像素数与设备 DPR 无关。向上补齐偶数行，保证两条赛道等高。
static func resolution(display: Vector2i, step: int = 1) -> Vector2i:
	var k := maxi(1, step)
	return Vector2i(ceili(float(display.x) / k), 2 * ceili(display.y / (2.0 * k)))


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	for lane: int in 2:
		var view := SubViewport.new()
		view.world_3d = get_viewport().find_world_3d()
		view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		view.use_taa = false
		view.gui_disable_input = true
		add_child(view)
		views.append(view)
		var camera := Camera3D.new()
		camera.current = true
		view.add_child(camera)
		cameras.append(camera)
		var screen := LaneScreen.new()
		screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		screen.texture_filter = TEXTURE_FILTER_NEAREST
		screen.mouse_filter = MOUSE_FILTER_IGNORE
		screen.texture = view.get_texture()
		add_child(screen)
		_screens.append(screen)
		var ruler := Line2D.new()
		ruler.width = 2
		ruler.default_color = DuelVisuals.YELLOW
		screen.add_child(ruler)
		screen.ruler = ruler
		_rulers.append(ruler)
		var pin := Polygon2D.new()
		# 指针悬在锚点上方，远离终点的小物品不会被实心标记盖住。
		pin.polygon = PackedVector2Array([Vector2(-6, -16), Vector2(6, -16), Vector2(0, -7)])
		pin.color = DuelVisuals.SKY if lane == PLAYER else DuelVisuals.ORANGE
		ruler.add_child(pin)
		_pins.append(pin)
	resized.connect(_resize)
	_resize()


func enable_transparent_background(lane: int) -> void:
	views[lane].transparent_bg = true
	# MSAA 已按覆盖率加权边缘颜色，叠到背景上时不能再乘一次透明度。
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	_screens[lane].material = blend


func configure(dual: bool, step: int = 1) -> void:
	step = maxi(1, step)
	if split == dual and step == pixel_scale:
		return
	split = dual
	pixel_scale = step
	_resize()


## 将 HUD 的逻辑像素坐标换算成投射射线所需的离屏坐标。
func camera_point(point: Vector2, lane: int = PLAYER) -> Vector2:
	return (point - _screens[lane].position) / pixel_scale


func measure(lane: int, anchor: Vector3) -> void:
	if not anchor.is_finite():
		_rulers[lane].points = PackedVector2Array()
		_pins[lane].hide()
		_screens[lane].queue_redraw()
		return
	var start := cameras[lane].unproject_position(anchor) * pixel_scale
	var stop := anchor
	stop.z = DuelTrack.END
	var end := cameras[lane].unproject_position(stop) * pixel_scale
	_rulers[lane].points = PackedVector2Array(
		[start, end, end + Vector2.UP * 7, end + Vector2.DOWN * 7]
	)
	_pins[lane].position = start
	_pins[lane].show()
	_screens[lane].queue_redraw()


func ruler_points(lane: int) -> PackedVector2Array:
	return _rulers[lane].points


func pin_position(lane: int) -> Vector2:
	return _pins[lane].position


func is_pin_visible(lane: int) -> bool:
	return _pins[lane].visible


func _resize() -> void:
	if views.is_empty() or size.x < 2 or size.y < 2:
		return
	var low := resolution(Vector2i(size.ceil()), pixel_scale)
	if split:
		low.y = low.y >> 1
	for lane: int in 2:
		var enabled := lane == PLAYER or split
		views[lane].size = low
		views[lane].msaa_3d = Viewport.MSAA_4X if pixel_scale == 1 else Viewport.MSAA_DISABLED
		var mode := SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED
		views[lane].render_target_update_mode = mode
		_screens[lane].visible = enabled
		_screens[lane].size = Vector2(low * pixel_scale)
		_screens[lane].position.y = low.y * pixel_scale if split and lane == PLAYER else 0
		_rulers[lane].visible = split
		_screens[lane].queue_redraw()


class LaneScreen extends TextureRect:
	var ruler: Line2D


	func _draw() -> void:
		if ruler == null or not ruler.visible or ruler.get_point_count() < 2:
			return
		# 深色描边使测距线经过金色终点区时仍能辨认。
		draw_polyline(ruler.points, DuelVisuals.INK, ruler.width + 2)
		var origin := ruler.get_point_position(0)
		draw_colored_polygon(
			PackedVector2Array(
				[origin + Vector2(-8, -17), origin + Vector2(8, -17), origin + Vector2(0, -5)]
			),
			DuelVisuals.INK,
		)
