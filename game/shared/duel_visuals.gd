class_name DuelVisuals
extends RefCounted

const SKY := Color("38bdf8")
const ORANGE := Color("fb923c")
const YELLOW := Color("facc15")
const BLUE := Color("2563eb")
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
	var chinese := SystemFont.new()
	chinese.font_names = PackedStringArray(["PingFang SC", "Noto Sans CJK SC", "Microsoft YaHei"])
	chinese.font_weight = weight
	var result := FontVariation.new()
	result.base_font = faces[0]
	result.variation_opentype = { "weight": weight }
	result.opentype_features = { "tnum": 1 }
	result.fallbacks = [faces[1], chinese]
	return result


static func avatar(player: bool, emotion: String, diameter: int) -> Control:
	var portrait := Control.new()
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.size = Vector2.ONE * diameter
	for index: int in [0 if player else 1, 2 + EMOTIONS.find(emotion)]:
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
