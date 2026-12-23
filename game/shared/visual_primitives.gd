class_name VisualPrimitives
extends RefCounted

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


static func layout(size: Vector2, insets: Vector4 = Vector4.ZERO) -> Dictionary:
	var margin := 8.0 if size.x < 375 else 16.0
	var start := Vector2(maxf(margin, insets.x), maxf(12, insets.y))
	var end := size - Vector2(maxf(margin, insets.z), maxf(16, insets.w))
	var safe := Rect2(start, end - start)
	var width := minf(560, safe.size.x)
	var left := floorf(safe.get_center().x - width * 0.5)
	var right := left + width
	var wide := size.x >= 1200
	var dock_right := minf(right, size.x - 22)
	var mid_y := clampf(roundf(size.y * 0.46) - 48.0, start.y + 190.0, end.y - 116.0)
	var pose_size := Vector2(48.0, 48.0)
	var pose_x := end.x - pose_size.x
	var drop_clear := maxf(size.y * 0.11 + 12.0, 84.0)
	var pose_y := clampf(
		minf(end.y - pose_size.y, size.y - drop_clear - pose_size.y),
		start.y + 190.0,
		end.y - pose_size.y,
	)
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
		"trackball": Rect2(dock_right - 96, mid_y, 96, 96),
		"pose": Rect2(Vector2(pose_x, pose_y), pose_size),
		"tutorial": tutorial,
		"history": history,
	}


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


static func clear_shader_cache() -> void:
	_toon_shader = null


static func shade_meshes(meshes: Array[MeshInstance3D], bands: Array) -> void:
	for mesh: MeshInstance3D in meshes:
		if mesh.mesh == null:
			continue
		for i: int in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(i) as StandardMaterial3D
			if source == null or source.albedo_color.a < 1.0:
				continue
			var tile := 1.0 / source.uv1_scale.x if absf(source.uv1_scale.x) >= 1e-6 else 1.0
			var toon := toon_material(source.albedo_color, source.albedo_texture, tile)
			toon.set_shader_parameter("bands", Vector4(bands[0], bands[1], bands[2], bands[3]))
			if mesh.material_override != null:
				mesh.material_override = toon
			else:
				mesh.set_surface_override_material(i, toon)


static func woff2_font_variation(
	fonts_dir: String,
	family: String,
	weight: int,
	chinese_fallback: Font,
) -> FontVariation:
	var faces: Array[Font] = []
	for suffix: String in ["", "_ext"]:
		var path := fonts_dir.path_join(family + "_latin" + suffix + ".woff2")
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
	var result := FontVariation.new()
	result.base_font = faces[0]
	result.variation_opentype = { "weight": weight }
	result.opentype_features = { "tnum": 1 }
	result.fallbacks = [faces[1], chinese_fallback]
	return result


static func cjk_ui_font(res_font_path: String, weight: int) -> Font:
	if ResourceLoader.exists(res_font_path):
		return load(res_font_path) as Font
	var chinese := SystemFont.new()
	chinese.font_names = PackedStringArray(["PingFang SC", "Noto Sans CJK SC", "Microsoft YaHei"])
	chinese.font_weight = weight
	return chinese
