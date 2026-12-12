extends RefCounted

const INVENTORY := "res://assets/duel_assets.json"


static func verify() -> String:
	var inventory: Variant = JSON.parse_string(FileAccess.get_file_as_string(INVENTORY))
	if not inventory is Dictionary or not inventory.get("files") is Array:
		return "无法读取 " + INVENTORY
	if inventory.files.size() != 43:
		return "原型清单不完整 " + INVENTORY
	for entry: Dictionary in inventory.files:
		var path: String = "res://assets/" + entry.target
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
	for id: String in DuelItems.IDS:
		var error := _verify_model(DuelItems.get_item(id))
		if not error.is_empty():
			return error
	print("已核对 %d 项锁定文件、8 件导入模型与原始 GLB。" % inventory.files.size())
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
		for surface: int in part.mesh.get_surface_count():
			var arrays := part.mesh.surface_get_arrays(surface)
			if arrays[Mesh.ARRAY_TEX_UV] == null or arrays[Mesh.ARRAY_NORMAL] == null:
				return "%s 的 %s 缺少 UV 或法线" % [item.id, part.name]
			var mat := part.get_active_material(surface) as StandardMaterial3D
			if mat == null or (not item.texture_path.is_empty() and mat.albedo_texture == null):
				return "%s 的 %s 材质或贴图缺失" % [item.id, part.name]
	var path := DuelItems.ROOT + "originals/" + item.id + ".glb.raw"
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(path), "", state) != OK:
		return "无法读取原始 GLB " + item.id
	var reference := doc.generate_scene(state) as Node3D
	if reference == null:
		return "无法生成原始场景 " + item.id
	var original := DuelItemModel.bounds(reference)
	var expected_parts := DuelItemModel.meshes(reference)
	var matches := expected_parts.size() == parts.size()
	for part: MeshInstance3D in expected_parts:
		var imported := root.find_child(part.name, true, false) as MeshInstance3D
		if imported == null:
			matches = false
			break
	reference.free()
	if (
		not matches or (box.position - original.position).length() > 0.0001
		or (box.end - original.end).length() > 0.0001
	):
		return "%s 原始包围盒 %s 与导入结果 %s 或部件数不符" % [item.id, original, box]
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
