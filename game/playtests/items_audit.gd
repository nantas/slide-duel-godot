extends RefCounted

const INVENTORY := "res://assets/duel_assets.json"
const FONTS: Array[String] = ["rubik", "fredoka"]
const FONT_LICENSE := DuelItems.ROOT + "fonts/ofl.txt"


## 核对随仓提交的艺术字、音乐、字体与许可，以及十三件模型的 bpy 真源登记和导入结果。
static func verify() -> String:
	var inventory: Variant = JSON.parse_string(FileAccess.get_file_as_string(INVENTORY))
	if not inventory is Dictionary or not inventory.get("blender_models") is Dictionary:
		return "无法读取 " + INVENTORY
	for path: String in [DuelVisuals.TITLE, DuelVisuals.GOAL]:
		if not ResourceLoader.exists(path) or not load(path) is Texture2D:
			return "艺术字未导入 " + path
	for track: String in DuelVisuals.MUSIC:
		var path := DuelVisuals.music_path(track)
		if not ResourceLoader.exists(path) or not load(path) is AudioStreamMP3:
			return "音乐未导入 " + path
	for family: String in FONTS:
		if DuelVisuals.font(family, 600) == null:
			return "无法读取 %s 字体" % family
	if FileAccess.get_file_as_string(FONT_LICENSE).to_upper().find("SIL OPEN FONT LICENSE") < 0:
		return "缺少字体许可 " + FONT_LICENSE
	for id: String in DuelItems.DISPLAY_IDS:
		var error := _verify_model(DuelItems.get_item(id), inventory.blender_models.get(id))
		if not error.is_empty():
			return error
	print(
		"已核对随仓艺术字、%d 段音乐、%d 套字体与 %d 件 Blender 导出模型。"
		% [DuelVisuals.MUSIC.size(), FONTS.size(), DuelItems.DISPLAY_IDS.size()]
	)
	return ""


static func _verify_model(item: DuelItems.Item, spec: Variant) -> String:
	if not spec is Dictionary or spec.get("source") != "scripts/blender/%s.py" % item.id:
		return "缺少模型 bpy 真源登记 " + item.id
	if "res://" + str(spec.get("target")) != item.model_path:
		return "模型清单路径不符 " + item.id
	if FileAccess.get_sha256(item.model_path) != spec.get("sha256"):
		return "模型与清单 SHA-256 不符 " + item.model_path
	var missing := DuelItemModel.missing_reference(item)
	if not missing.is_empty():
		return "模型或贴图未导入 " + missing
	var root := DuelItemModel.create(item)
	if root == null:
		return "无法实例化模型与材质 " + item.id
	var result := _compare(item, root, spec.get("parts", { }))
	root.free()
	return result


static func _compare(item: DuelItems.Item, root: Node3D, expected: Dictionary) -> String:
	var box := DuelItemModel.bounds(root)
	var error := DuelItemModel.alignment_error(item, box)
	if not error.is_empty():
		return error
	var parts := DuelItemModel.meshes(root)
	if parts.size() != expected.size():
		return "%s 部件数量不符" % item.id
	for part: MeshInstance3D in parts:
		if not expected.has(String(part.name)):
			return "%s 含未登记部件 %s" % [item.id, part.name]
		# 导出的模型顶点都已烘焙到物品坐标系。
		if not DuelItemModel.mesh_transform(root, part).is_equal_approx(Transform3D.IDENTITY):
			return "%s 的 %s 局部变换错位" % [item.id, part.name]
		if part.mesh.get_surface_count() != 1:
			return "%s 的 %s 表面数量不符" % [item.id, part.name]
		var arrays := part.mesh.surface_get_arrays(0)
		if arrays[Mesh.ARRAY_TEX_UV] == null or arrays[Mesh.ARRAY_NORMAL] == null:
			return "%s 的 %s 缺少 UV 或法线" % [item.id, part.name]
		var mat := part.get_active_material(0) as StandardMaterial3D
		if mat == null or mat.resource_name != expected[String(part.name)].material:
			return "%s 的 %s 材质与清单不符" % [item.id, part.name]
		if not _texture_matches(item, mat):
			return "%s 的 %s 材质或贴图不符" % [item.id, part.name]
	print(
		"%s parts=%d m=%s center=%s collision=%s com=%s score=%s"
		% [
			item.id,
			parts.size(),
			box.size,
			box.get_center(),
			item.collision_bounds().get_center(),
			item.center_of_mass,
			item.scoring_anchor,
		]
	)
	return ""


static func _texture_matches(item: DuelItems.Item, mat: StandardMaterial3D) -> bool:
	if (
		item.texture_path.is_empty()
		or (not item.texture_material.is_empty() and item.texture_material != mat.resource_name)
	):
		return mat.albedo_texture == null
	return (
		mat.albedo_texture != null and mat.albedo_texture.resource_path == item.texture_path
		and mat.uv1_triplanar and mat.uv1_scale.is_equal_approx(Vector3.ONE / item.tile_meters)
		and mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST
	)
