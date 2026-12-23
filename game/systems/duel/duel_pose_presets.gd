class_name DuelPosePresets
extends RefCounted

enum View {
	TABLETOP,
	PREPARE,
}

const IDS: Array[String] = ["left", "front", "default", "back", "right"]
const ITEM_TEMPLATES: Dictionary[String, String] = {
	"rubber_ball": "hidden",
	"microphone": "A",
	"plunger": "A",
	"piggy_bank": "A",
	"nunchaku": "A",
	"mug": "B",
	"penguin_tumbler": "B",
	"poop_plush": "B",
	"paper_ball": "B",
	"book": "B",
	"sponge": "B",
	"balloon": "B",
	"hotdog": "B",
	"soap": "C",
	"stapler": "C",
}
const TEMPLATE_LABELS: Dictionary[String, Dictionary] = {
	"A": { "left": "朝左", "front": "朝前", "default": "原样", "back": "朝后", "right": "朝右" },
	"B": { "left": "左倒", "front": "前倾", "default": "原样", "back": "后倾", "right": "右倒" },
	"C": { "left": "左斜", "front": "前倾", "default": "原样", "back": "后倾", "right": "右斜" },
}
const TILT_SIDE := PI * 0.5
const TILT_FORE_AFT := PI / 3.0
const YAW_DIAGONAL := PI * 0.25


static func template_of(item_id: String) -> String:
	if item_id.is_empty():
		return "hidden"
	return ITEM_TEMPLATES.get(item_id, "B")


static func supports_item(item_id: String) -> bool:
	return template_of(item_id) != "hidden"


static func label_for(item_id: String, preset_id: String) -> String:
	var labels: Dictionary = TEMPLATE_LABELS.get(template_of(item_id), { })
	return str(labels.get(preset_id, ""))


static func presets_for(item_id: String, view: View = View.TABLETOP) -> Array[Dictionary]:
	if not supports_item(item_id):
		return []
	var result: Array[Dictionary] = []
	for preset_id: String in IDS:
		result.append(
			{
				"id": preset_id,
				"label": label_for(item_id, preset_id),
				"quaternion": orientation(item_id, preset_id, view),
			}
		)
	return result


## 纯函数姿态表：始终从固定基准计算，不叠加、不改物理目录。
## TABLETOP 视角前为世界 -Z、右为 +X；PREPARE 镜头旋转 180° 后前为 +Z、右为 -X。
static func orientation(
	item_id: String,
	preset_id: String,
	view: View = View.TABLETOP,
) -> Quaternion:
	if not supports_item(item_id) or preset_id == "default" or preset_id not in IDS:
		return Quaternion.IDENTITY
	var mapped := _map_for_view(item_id, preset_id, view)
	return _tabletop_orientation(item_id, mapped).normalized()


static func match_preset(
	item_id: String,
	q: Quaternion,
	view: View = View.TABLETOP,
	tolerance_rad: float = 0.05,
) -> String:
	if not supports_item(item_id) or not q.is_finite() or q.length_squared() <= 1e-12:
		return ""
	var unit := q.normalized()
	var threshold := cos(tolerance_rad * 0.5)
	var best_id := ""
	var best_dot := threshold
	for preset_id: String in IDS:
		var candidate := orientation(item_id, preset_id, view)
		var dot := absf(unit.dot(candidate))
		if dot >= best_dot:
			best_dot = dot
			best_id = preset_id
	return best_id


static func _map_for_view(item_id: String, preset_id: String, view: View) -> String:
	if view == View.TABLETOP or preset_id == "default":
		return preset_id
	const MIRROR_FORE_AFT := { "front": "back", "back": "front" }
	const MIRROR_ALL := { "left": "right", "right": "left", "front": "back", "back": "front" }
	var table := MIRROR_FORE_AFT if template_of(item_id) == "C" else MIRROR_ALL
	return str(table.get(preset_id, preset_id))


static func _tabletop_orientation(item_id: String, preset_id: String) -> Quaternion:
	match template_of(item_id):
		"A":
			return _group_a_orientation(item_id, preset_id)
		"C":
			return _tilt_or_yaw(preset_id, YAW_DIAGONAL, TILT_FORE_AFT, true)
		_:
			return _tilt_or_yaw(preset_id, TILT_SIDE, TILT_FORE_AFT, false)


static func _group_a_orientation(item_id: String, preset_id: String) -> Quaternion:
	match item_id:
		"microphone":
			return _tilt_or_yaw(preset_id, TILT_SIDE, TILT_SIDE, false)
		"plunger":
			# 标志端（吸盘）在局部 -Y，翻转 180° 使吸盘指向对应方向。
			return _tilt_or_yaw(preset_id, -TILT_SIDE, -TILT_SIDE, false)
		"piggy_bank":
			var side_lie := Quaternion(Vector3.BACK, TILT_SIDE)
			var yaws := { "left": -TILT_SIDE, "right": TILT_SIDE, "front": PI, "back": 0.0 }
			return Quaternion(Vector3.UP, float(yaws.get(preset_id, 0.0))) * side_lie
		"nunchaku":
			var flat_front := Quaternion(Vector3.RIGHT, -TILT_SIDE)
			var yaws := { "left": TILT_SIDE, "right": -TILT_SIDE, "front": 0.0, "back": PI }
			return Quaternion(Vector3.UP, float(yaws.get(preset_id, 0.0))) * flat_front
	return Quaternion.IDENTITY


static func _tilt_or_yaw(
	preset_id: String,
	side_angle: float,
	fore_aft_angle: float,
	yaw_sides: bool,
) -> Quaternion:
	match preset_id:
		"left":
			return Quaternion(Vector3.UP if yaw_sides else Vector3.BACK, side_angle)
		"right":
			return Quaternion(Vector3.UP if yaw_sides else Vector3.BACK, -side_angle)
		"front":
			return Quaternion(Vector3.RIGHT, -fore_aft_angle)
		"back":
			return Quaternion(Vector3.RIGHT, fore_aft_angle)
	return Quaternion.IDENTITY
