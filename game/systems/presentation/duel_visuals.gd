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
const TOY_SHADER := preload("res://systems/presentation/duel_toy.gdshader")
const PALETTE := preload("res://assets/duel_local/textures/toy_palette.png")
# 从左至右，每列取中线。眼睛高光等未登记的部件保留 GLB 纯色。
const STRIPS := [
	"body_pink",
	"snout_pink",
	"cheek_pink",
	"ear_inner",
	"detail_dark",
	"body_black",
	"fin_blue",
	"belly_white",
	"base_blue",
	"beak",
	"rubber",
	"eye_black",
	"paper",
	"rubber_cup",
	"plunger_handle",
	"soap",
	"sponge",
	"plush_pink",
	"crust",
	"crumb",
	"frankfurter",
	"mustard",
	"Honey wood",
	"Walnut bands",
	"Silver caps",
	"Link steel",
]
# 颜色相近的部件共用一条色带，材质名保留各自的模型语义。
const SHARED_STRIPS := {
	"cream": "belly_white",
	"pages": "belly_white",
	"cover": "base_blue",
	"bookmark": "ear_inner",
	"microphone_handle": "body_black",
	"arm_upper": "fin_blue",
	"base": "body_black",
	"balloon": "cheek_pink",
}
# 主体略微柔化高光过渡。耳朵、喙、金边等硬转角保留原法线。
const ROUNDNESS := {
	"body_pink": 0.32,
	"body_black": 0.40,
	"belly_white": 0.40,
	"base_blue": 0.36,
	"rubber": 0.54,
	"balloon": 0.38,
	"plush_pink": 0.14,
}
const SHADOW_SHADER := preload("res://systems/presentation/duel_contact_shadow.gdshader")
# x 为高光强度，y 为高光指数。陶瓷反光集中，橡胶反光宽而弱。
const FINISHES := {
	"piggy_bank": Vector2(0.25, 24.0),
	"mug": Vector2(0.29, 32.0),
	"microphone": Vector2(0.18, 24.0),
	"book": Vector2(0.055, 10.0),
	"stapler": Vector2(0.17, 22.0),
	"balloon": Vector2(0.40, 36.0),
	"penguin_tumbler": Vector2(0.14, 15.0),
	"rubber_ball": Vector2(0.095, 8.0),
	"paper_ball": Vector2(0.025, 9.0),
	"plunger": Vector2(0.11, 15.0),
	"soap": Vector2(0.19, 38.0),
	"sponge": Vector2(0.045, 8.0),
	"poop_plush": Vector2(0.055, 7.0),
	"hotdog": Vector2(0.065, 10.0),
	"nunchaku": Vector2(0.12, 17.0),
}
const SURFACE_FINISHES := {
	"frankfurter": Vector2(0.18, 22.0),
	"mustard": Vector2(0.22, 26.0),
	"Silver caps": Vector2(0.36, 38.0),
	"Link steel": Vector2(0.32, 32.0),
}
const PULSE_UP := 0.10
const PULSE_DOWN := 0.18
const PULSE_PEAK := 1.25
const TOUCH := 44
# 吸盘外圈与柄尾圆头的半径分别为 95 和 22 mm，两个支点沿长轴相距约 381 mm。
const PLUNGER_SIDE := -PI * 0.5 - atan2(0.095 - 0.022, 0.381)


static func pulse_scale(age: float, reduced_motion: bool = false) -> float:
	return VisualPrimitives.pulse_scale(age, reduced_motion)


static func layout(size: Vector2, insets: Vector4 = Vector4.ZERO) -> Dictionary:
	return VisualPrimitives.layout(size, insets)


static func clear_shader_cache() -> void:
	VisualPrimitives.clear_shader_cache()


static func toon_material(
	color: Color,
	texture: Texture2D = null,
	tile: float = 1.0,
) -> ShaderMaterial:
	return VisualPrimitives.toon_material(color, texture, tile)


static func shade_model(root: Node3D, id: String, use_palette := true) -> void:
	var meshes := DuelItemModel.meshes(root)
	if not FINISHES.has(id):
		VisualPrimitives.shade_meshes(meshes, TOON_LUT)
		return
	# 同一材质可能用于不同高度的部件，例如企鹅的喙和配重扣圈。
	var paints: Dictionary[Array, ShaderMaterial] = { }
	for mesh: MeshInstance3D in meshes:
		for i: int in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(i) as StandardMaterial3D
			if source != null:
				var paint := toy_material(mesh.mesh, i, id, source, use_palette, paints)
				mesh.set_surface_override_material(i, paint)


static func toy_material(
	mesh: Mesh,
	index: int,
	id: String,
	source: StandardMaterial3D,
	use_palette: bool,
	paints: Dictionary[Array, ShaderMaterial],
) -> ShaderMaterial:
	var raw := mesh.surface_get_material(index) as StandardMaterial3D
	var tint := raw.albedo_color
	var strip := Vector3.ZERO
	var surface := raw.resource_name
	# 麦克风和搋子在 GLB 中都叫 handle，分别使用深蓝与木色。
	if surface == "handle":
		surface = id + "_handle"
	var slot := STRIPS.find(SHARED_STRIPS.get(surface, surface))
	if use_palette and slot >= 0:
		var box := mesh.get_aabb()
		var u := (slot + 0.5) / STRIPS.size()
		strip = Vector3(u, box.end.y, 1.0 / maxf(box.size.y, 0.0001))
	var key := [surface, strip]
	if not paints.has(key):
		var finish: Vector2 = SURFACE_FINISHES.get(surface, FINISHES[id])
		var paint := ShaderMaterial.new()
		paint.shader = TOY_SHADER
		paint.set_shader_parameter("palette", PALETTE)
		paint.set_shader_parameter("strip", strip)
		paint.set_shader_parameter("roundness", ROUNDNESS.get(surface, 0.0))
		paint.set_shader_parameter("tint", tint)
		paint.set_shader_parameter("gloss", finish.x)
		paint.set_shader_parameter("shine", finish.y)
		paint.set_shader_parameter("striped", id == "rubber_ball")
		paint.set_shader_parameter("rim_mark", surface == "rubber_cup" and use_palette)
		if use_palette and source.albedo_texture != null:
			paint.set_shader_parameter("pattern", source.albedo_texture)
			paint.set_shader_parameter("pattern_scale", source.uv1_scale.x)
		paints[key] = paint
	return paints[key]


static func contact_shadow(diameter: float) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * diameter
	var paint := ShaderMaterial.new()
	paint.shader = SHADOW_SHADER
	paint.set_shader_parameter("part_count", 0)
	var shadow := MeshInstance3D.new()
	shadow.name = "Shadow"
	shadow.mesh = plane
	shadow.material_override = paint
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return shadow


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
