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
	if reduced_motion or age < 0.0 or age >= PULSE_UP + PULSE_DOWN:
		return 1.0
	if age <= PULSE_UP:
		return lerpf(1.0, PULSE_PEAK, age / PULSE_UP)
	return lerpf(PULSE_PEAK, 1.0, (age - PULSE_UP) / PULSE_DOWN)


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
static func toon_material(
	color: Color,
	texture: Texture2D = null,
	tile: float = 1.0,
) -> ShaderMaterial:
	if _toon_shader == null:
		_toon_shader = Shader.new()
		_toon_shader.code = """
shader_type spatial;
render_mode unshaded;
uniform vec4 tint : source_color;
uniform sampler2D pattern : source_color, filter_nearest, repeat_enable, hint_default_white;
uniform float tile_size;
uniform vec4 bands;
varying vec3 point;
varying vec3 weights;
void vertex() {
	point = VERTEX / tile_size;
	weights = abs(NORMAL);
}
void fragment() {
	vec3 face = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	if (dot(face, NORMAL) < 0.0) { face = -face; }
	vec3 normal = mat3(INV_VIEW_MATRIX) * face;
	float light = clamp(dot(normal, normalize(vec3(-0.4, 0.8, 0.45))) * 0.5 + 0.5, 0.0, 1.0);
	float band = bands[min(3, int(light * 4.0))] / 255.0;
	vec2 uv = weights.x > weights.z ? point.zy : point.xy;
	if (weights.y > max(weights.x, weights.z)) { uv = point.xz; }
	ALBEDO = tint.rgb * texture(pattern, uv).rgb * band;
}
"""
	var material := ShaderMaterial.new()
	material.shader = _toon_shader
	material.set_shader_parameter("tint", color)
	material.set_shader_parameter(
		"bands",
		Vector4(TOON_LUT[0], TOON_LUT[1], TOON_LUT[2], TOON_LUT[3]),
	)
	material.set_shader_parameter("pattern", texture)
	material.set_shader_parameter("tile_size", maxf(0.001, tile))
	return material


static func shade_model(root: Node3D) -> void:
	for mesh: MeshInstance3D in DuelItemModel.meshes(root):
		for i: int in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(i) as StandardMaterial3D
			if source == null or source.albedo_color.a < 1.0:
				continue
			var toon := toon_material(
				source.albedo_color,
				source.albedo_texture,
				1.0 / source.uv1_scale.x,
			)
			if mesh.material_override != null:
				mesh.material_override = toon
			else:
				mesh.set_surface_override_material(i, toon)


static func music_path(track: String) -> String:
	return DuelItems.ROOT + "audio/" + track + ".mp3"


static func font(family: String, weight: int) -> FontVariation:
	var faces: Array[Font] = []
	for suffix: String in ["", "_ext"]:
		var path := DuelItems.ROOT + "fonts/" + family + "_latin" + suffix + ".woff2"
		if not FileAccess.file_exists(path):
			return null
		var face := FontFile.new()
		face.data = FileAccess.get_file_as_bytes(path)
		face.allow_system_fallback = false
		if not face.get_font_name().to_lower().begins_with(family):
			return null
		if suffix.is_empty() and not (face.has_char(65) and face.has_char(48)):
			return null
		if face.get_supported_chars().is_empty():
			return null
		faces.append(face)
	var chinese := ui_font(weight)
	var result := FontVariation.new()
	result.base_font = faces[0]
	result.variation_opentype = { "weight": weight }
	result.opentype_features = { "tnum": 1 }
	result.fallbacks = [faces[1], chinese]
	return result


static func ui_font(weight: int = 500) -> Font:
	const PATH := "res://assets/fonts/noto_sans_sc_subset.ttf"
	if ResourceLoader.exists(PATH):
		return load(PATH) as Font
	var chinese := SystemFont.new()
	chinese.font_names = PackedStringArray(["PingFang SC", "Noto Sans CJK SC", "Microsoft YaHei"])
	chinese.font_weight = weight
	return chinese


static func avatar(player: bool, emotion: String, diameter: int, avatar_id: int = -1) -> Control:
	var portrait := Control.new()
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.size = Vector2.ONE * diameter
	portrait.pivot_offset = portrait.size * 0.5
	for index: int in [0 if player else 1, 2 + EMOTIONS.find(emotion)]:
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
		var glasses := floori(identity / float(DuelPresentation.FACE_COUNT))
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
