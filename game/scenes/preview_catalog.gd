class_name PreviewCatalog
extends RefCounted

const PROFILES := {
	"portrait_360x640": Vector2i(360, 640),
	"portrait_390x844": Vector2i(390, 844),
	"landscape_1280x720": Vector2i(1280, 720),
}
const PRESETS := {
	"nunchaku": "双截棍",
	"hotdog": "热狗滑行与反扣",
	"rope_limit": "绳限",
	"joint_dof": "关节自由度",
	"jointed": "多体关节",
	"overtake": "超车",
	"wall_rebound": "撞墙反弹",
	"same_cell": "同格双体",
	"catalog": "目录组合",
}
const CASES := [
	{
		"id": "duel_main",
		"title": "正式对局",
		"group": "gameplay",
		"description": "挑选物品，调整姿态，挑战双轨竞速。",
		"scene_path": "res://scenes/main.tscn",
		"viewport_profile": "portrait_360x640",
		"params": { },
	},
	{
		"id": "physics_lab",
		"title": "物理实验室（自由调参）",
		"group": "physics",
		"description": "切换机位，比较相同初态下的投放结果。",
		"scene_path": "res://playtests/physics_lab_playtest.tscn",
		"viewport_profile": "landscape_1280x720",
		"params": { },
	},
	{
		"id": "toy_studio",
		"title": "玩具摄影棚",
		"group": "showcase",
		"description": "转动玩具，比较材质，在赛道上试滑。",
		"scene_path": "res://playtests/toy_studio.tscn",
		"viewport_profile": "portrait_360x640",
		"params": { },
	},
	{
		"id": "items",
		"title": "物品图鉴与音效板",
		"group": "showcase",
		"description": "查看模型与材质，试听碰撞音效。",
		"scene_path": "res://playtests/items_playtest.tscn",
		"viewport_profile": "portrait_360x640",
		"params": { },
	},
	{
		"id": "items_tall",
		"title": "物品图鉴（全面屏 390×844）",
		"group": "showcase",
		"description": "检查长屏下的排版与留白。",
		"scene_path": "res://playtests/items_playtest.tscn",
		"viewport_profile": "portrait_390x844",
		"params": { "tall": true },
	},
	{
		"id": "duel_showcase",
		"title": "对局快测样例（双截棍/热狗）",
		"group": "showcase",
		"description": "在实战中试用样品。",
		"scene_path": "res://playtests/duel_playtest.tscn",
		"viewport_profile": "portrait_360x640",
		"params": { "seed": 1 },
	},
	{
		"id": "smoke",
		"title": "2D 冒烟场景",
		"group": "showcase",
		"description": "检查输入、计步与重置。",
		"scene_path": "res://playtests/smoke_playtest.tscn",
		"viewport_profile": "landscape_1280x720",
		"params": { },
	},
]


static func all_cases() -> Array:
	return CASES.duplicate(true)


static func groups() -> Dictionary:
	return { "gameplay": "正式玩法", "physics": "物理实验室", "showcase": "资产与音效" }


static func find_case(id: String) -> Dictionary:
	for entry: Dictionary in CASES:
		if entry.id == id:
			return entry.duplicate(true)
	return { }


static func review_items(raw: String) -> PackedStringArray:
	var result := PackedStringArray()
	var allowed := DuelItems.IDS + DuelItems.SAMPLE_IDS + DuelItems.PROTOTYPE_IDS
	for value: String in raw.split(",", false):
		var id := value.strip_edges()
		if id in allowed and id not in result:
			result.append(id)
	return result


static func instantiate_case(entry: Dictionary) -> Node:
	var scene := load(str(entry.get("scene_path", ""))) as PackedScene
	return scene.instantiate() if scene != null else Node.new()


static func parse_query_string(query: String) -> Dictionary:
	var result := { }
	for part: String in query.trim_prefix("?").get_slice("#", 0).split("&", false):
		var pair := part.split("=", true, 1)
		if pair.size() == 2 and not pair[0].is_empty() and not pair[1].is_empty():
			result[pair[0].uri_decode()] = pair[1].replace("+", " ").uri_decode()
	return result


static func build_query_string(case_id: String, params: Dictionary) -> String:
	if case_id.is_empty():
		return ""
	var parts := PackedStringArray(["case=" + case_id.uri_encode()])
	for key: String in params:
		if key != "case" and not key.is_empty():
			parts.append(key.uri_encode() + "=" + str(params[key]).uri_encode())
	return "?" + "&".join(parts)
