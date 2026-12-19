class_name DuelVisuals
extends RefCounted

const SKY := Color("38bdf8")
const ORANGE := Color("fb923c")
const YELLOW := Color("facc15")
const YELLOW_LIP := Color("ca8a04")
const IVORY := Color("f8fafc")
const IVORY_LIP := Color("94a3b8")
const NAVY := Color("1e2e5c")
const BLUE := Color("2563eb")
const BLUE_LIP := Color("1d4ed8")
const INDIGO := Color("131d3b")
const INK := Color("0b1124")
const LINE := Color("334d85")
const WIN := Color("22c55e")
const UPSET := Color("f43f5e")
const WALL := Color("a855f7")
const TIE := Color("f59e0b")
const MUTED := Color("cbd5e1")
const TITLE := DuelItems.ROOT + "ui/title_zh.webp"
const GOAL := DuelItems.ROOT + "ui/goal_title_zh.webp"
const FACES := preload("res://assets/ui/adventurer_neutral.svg")
const EMOTIONS := [
	"calm",
	"thinking",
	"sweating",
	"smug",
	"confused",
	"shocked",
	"victory",
	"defeat",
]
const MUSIC := ["champion_now", "victory_lap", "game_over"]
const TOON_LUT := [72, 150, 214, 255]
const PULSE_UP := 0.10
const PULSE_DOWN := 0.18
const PULSE_PEAK := 1.25
const TOUCH := 44

static var _toon_shader: Shader


static func pulse_scale(age: float, reduced_motion: bool = false) -> float:
	return VisualPrimitives.pulse_scale(age, reduced_motion)


## insets 依次为左、上、右、下，单位为 HUD 逻辑像素。
static func layout(size: Vector2, insets: Vector4 = Vector4.ZERO) -> Dictionary:
	var margin := 8.0 if size.x < 375 else 16.0
	var start := Vector2(maxf(margin, insets.x), maxf(12, insets.y))
	var end := size - Vector2(maxf(margin, insets.z), maxf(16, insets.w))
	var safe := Rect2(start, end - start)
	var width := minf(560, safe.size.x)
	var left := floorf(safe.get_center().x - width * 0.5)
	var right := left + width
	var wide := size.x >= 1200
	var bottom := minf(end.y - 20, roundf(size.y * (0.94 if size.y <= 700 else 0.88)) - 20)
	var dock_right := minf(right, size.x - 22)
	var inset := maxf(0, 16 - start.x)
	var column := Rect2(
		left + inset,
		start.y,
		width - inset - maxf(0, 16 - size.x + end.x),
		safe.size.y,
	)
	var tutorial := Rect2(column.position.x, start.y + 124, column.size.x, 58)
	var history := Rect2(column.position.x, start.y + 124, column.size.x, TOUCH)
	if wide:
		tutorial = Rect2(start.x, start.y + 132, left - start.x - 16, 62)
		history = Rect2(right + 16, start.y + 80, end.x - right - 16, TOUCH)
	return {
		"safe": safe,
		"column": column,
		"header": Rect2(left, start.y, width, 64),
		"mute": Rect2(start.x, start.y + 72, TOUCH, TOUCH),
		"menu_mute": Rect2(end.x - TOUCH, start.y, TOUCH, TOUCH),
		"trackball": Rect2(dock_right - 96, bottom - 96, 96, 96),
		"tutorial": tutorial,
		"history": history,
	}


## 分面直接按世界光照量化，避免受环境光和多光源叠加影响。保留模型的局部三平面纹理。
static func clear_shader_cache() -> void:
	VisualPrimitives.clear_shader_cache()
	_toon_shader = null


static func toon_material(
	color: Color,
	texture: Texture2D = null,
	tile: float = 1.0,
) -> ShaderMaterial:
	return VisualPrimitives.toon_material(color, texture, tile)


static func shade_model(root: Node3D) -> void:
	VisualPrimitives.shade_meshes(DuelItemModel.meshes(root), TOON_LUT)


static func music_path(track: String) -> String:
	return DuelItems.ROOT + "audio/" + track + ".mp3"


static func font(family: String, weight: int) -> FontVariation:
	return VisualPrimitives.woff2_font_variation(
		DuelItems.ROOT + "fonts",
		family,
		weight,
		ui_font(weight),
	)


static func ui_font(weight: int = 500) -> Font:
	return VisualPrimitives.cjk_ui_font("res://assets/fonts/noto_sans_sc_subset.ttf", weight)


static func avatar(player: bool, emotion: String, diameter: int, avatar_id: int = -1) -> Control:
	var portrait := Control.new()
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.size = Vector2.ONE * diameter
	portrait.pivot_offset = portrait.size * 0.5
	var emotion_index := maxi(0, EMOTIONS.find(emotion))
	for index: int in [0 if player else 1, 2 + emotion_index]:
		if index == 1 and avatar_id >= 0:
			var face := OpponentFace.new()
			face.identity = avatar_id
			face.size = portrait.size
			face.mouse_filter = Control.MOUSE_FILTER_IGNORE
			portrait.add_child(face)
			continue
		var atlas := AtlasTexture.new()
		atlas.atlas = FACES
		atlas.region = Rect2(index % 5 * 128, floori(index / 5.0) * 128, 128, 128)
		atlas.filter_clip = true
		var layer := TextureRect.new()
		layer.texture = atlas
		layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		layer.size = portrait.size
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait.add_child(layer)
	return portrait


class OpponentFace extends Control:
	const SKIN := [Color("f2d3b1"), Color("ecad80"), Color("c68660"), Color("94553f")]
	const FRAMES := [BLUE, WALL, INK, LINE, UPSET]
	var identity: int


	func _draw() -> void:
		draw_set_transform(Vector2.ZERO, 0, size / 100.0)
		draw_circle(Vector2(50, 50), 49, INK, true, -1, true)
		draw_circle(Vector2(50, 50), 47.5, ORANGE, true, -1, true)
		draw_circle(Vector2(50, 50), 44.5, INK, true, -1, true)
		draw_circle(Vector2(50, 50), 43.5, SKIN[identity % 4], true, -1, true)
		var brow := floori(identity / 4.0) % 15
		var eyes := floori(identity / 60.0) % 26
		var glasses := floori(identity / float(DuelOpponentPersona.FACE_COUNT))
		for side: float in [-1.0, 1.0]:
			var center := Vector2(50 + side * (15 + eyes % 4), 43)
			var radius := 8.0 + floorf(eyes / 4.0) * 0.85
			draw_circle(center, radius + 1, INK, true, -1, true)
			draw_circle(center, radius, Color.WHITE, true, -1, true)
			draw_circle(center + Vector2(eyes % 3 - 1, 1), radius * 0.58, INK, true, -1, true)
			draw_circle(center - Vector2(1, 2), 1.8, Color.WHITE)
			var arch := center - Vector2(0, 17 + brow % 3 * 2)
			var slope := Vector2(side * 10, floorf(brow / 3.0) * 2 - 4)
			var points := PackedVector2Array(
				[
					arch - slope,
					arch - slope * 0.4 - Vector2(0, 2),
					arch + slope * 0.35 - Vector2(0, 2.5),
					arch + slope,
				]
			)
			draw_polyline(points, INK, 2.6, true)
			if glasses > 0:
				draw_circle(center, 14, FRAMES[glasses - 1], false, 3, true)
		if glasses > 0:
			draw_line(Vector2(45, 43), Vector2(55, 43), INK, 3, true)
