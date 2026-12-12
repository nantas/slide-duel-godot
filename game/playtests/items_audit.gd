extends RefCounted

const INVENTORY := "res://assets/duel_assets.json"
# 离线拆壳保留首件原名，其余从 _2 起编号。企鹅双鳍与同材质的躯干合并。
const SHELL_COUNTS := {
	"penguin_tumbler": { "eyes": 2, "highlights": 2, "left_flipper": 0, "right_flipper": 0 },
	"piggy_bank": { "cheeks": 2, "details": 5, "ear_fold": 2, "highlights": 2 },
	"poop_plush": { "cheeks": 2, "face": 3 },
}


static func verify() -> String:
	var inventory: Variant = JSON.parse_string(FileAccess.get_file_as_string(INVENTORY))
	if not inventory is Dictionary or not inventory.get("files") is Array:
		return "无法读取 " + INVENTORY
	if inventory.files.size() != 66:
		return "原型清单不完整 " + INVENTORY
	var seen: Dictionary[String, bool] = { }
	for entry: Dictionary in inventory.files:
		var path: String = "res://assets/" + entry.target
		if seen.has(path):
			return "重复清单项 " + path
		seen[path] = true
		if not FileAccess.file_exists(path):
			return "缺少原件或离线产物 " + path
		if FileAccess.get_sha256(path) != entry.sha256:
			return "SHA-256 不符 " + path
	for path: String in [DuelVisuals.TITLE, DuelVisuals.GOAL]:
		if not ResourceLoader.exists(path) or not load(path) is Texture2D:
			return "艺术字未导入 " + path
	for track: String in DuelVisuals.MUSIC:
		var path := DuelVisuals.music_path(track)
		if not ResourceLoader.exists(path) or not load(path) is AudioStreamMP3:
			return "音乐未导入 " + path
	for id: String in DuelItems.DISPLAY_IDS:
		var error := _verify_model(DuelItems.get_item(id))
		if not error.is_empty():
			return error
	print("已核对 %d 项锁定文件、%d 件导入模型与原始 GLB。" % [inventory.files.size(), DuelItems.DISPLAY_IDS.size()])
	return ""


static func _verify_model(item: DuelItems.Item) -> String:
	var missing := DuelItemModel.missing_reference(item)
	if not missing.is_empty():
		return "模型或贴图未导入 " + missing
	var root := DuelItemModel.create(item)
	if root == null:
		return "无法实例化模型与材质 " + item.id
	var result := _compare(item, root)
	root.free()
	return result


static func _compare(item: DuelItems.Item, root: Node3D) -> String:
	var box := DuelItemModel.bounds(root)
	var error := DuelItemModel.alignment_error(item, box)
	if not error.is_empty():
		return error
	var parts := DuelItemModel.meshes(root)
	for part: MeshInstance3D in parts:
		# 重编译模型的所有顶点都已烘焙到物品坐标系。
		if not DuelItemModel.mesh_transform(root, part).is_equal_approx(Transform3D.IDENTITY):
			return "%s 的 %s 局部变换错位" % [item.id, part.name]
		for surface: int in part.mesh.get_surface_count():
			var arrays := part.mesh.surface_get_arrays(surface)
			if arrays[Mesh.ARRAY_TEX_UV] == null or arrays[Mesh.ARRAY_NORMAL] == null:
				return "%s 的 %s 缺少 UV 或法线" % [item.id, part.name]
			var mat := part.get_active_material(surface) as StandardMaterial3D
			if mat == null or not _texture_matches(item, mat):
				return "%s 的 %s 材质或贴图不符" % [item.id, part.name]
	var path := DuelItems.ROOT + "originals/" + item.id + ".glb.raw"
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(path), "", state) != OK:
		return "无法读取原始 GLB " + item.id
	var reference := doc.generate_scene(state) as Node3D
	if reference == null:
		return "无法生成原始场景 " + item.id
	var original := DuelItemModel.bounds(reference)
	var matches := _parts_match(item.id, reference, parts)
	reference.free()
	if (
		not matches or (box.position - original.position).length() > 0.0001
		or (box.end - original.end).length() > 0.0001
	):
		return "%s 原始包围盒 %s 与导入结果 %s 或零件和材质不符" % [item.id, original, box]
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


static func _parts_match(id: String, reference: Node3D, parts: Array[MeshInstance3D]) -> bool:
	var counts: Dictionary = SHELL_COUNTS.get(id, { })
	var expected: Dictionary[String, String] = { }
	for part: MeshInstance3D in DuelItemModel.meshes(reference):
		var material := part.mesh.surface_get_material(0)
		if material == null:
			return false
		var count: int = counts.get(String(part.name), 1)
		if count == 0 and material.resource_name != "body_black":
			return false
		for index: int in count:
			var name := String(part.name) if index == 0 else "%s_%d" % [part.name, index + 1]
			expected[name] = material.resource_name
	for part: MeshInstance3D in parts:
		var name := String(part.name)
		if part.mesh.get_surface_count() != 1 or not expected.has(name):
			return false
		if part.get_active_material(0).resource_name != expected[name]:
			return false
		expected.erase(name)
	return expected.is_empty()
