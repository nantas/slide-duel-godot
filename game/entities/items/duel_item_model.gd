class_name DuelItemModel
extends RefCounted

enum CreateError {
	OK,
	NULL_ITEM,
	UNAPPROVED_SAMPLE,
	ASSET_MISSING,
	ASSEMBLY_INVALID,
}

const SIZE_TOLERANCE := 0.004
const CENTER_TOLERANCE := 0.006


static func missing_reference(item: DuelItems.Item) -> String:
	if (
		(OS.has_feature("editor") and not FileAccess.file_exists(item.model_path))
		or not ResourceLoader.exists(item.model_path, "PackedScene")
	):
		return item.model_path
	if (
		not item.texture_path.is_empty()
		and not ResourceLoader.exists(item.texture_path, "Texture2D")
	):
		return item.texture_path
	return ""


static func create(item: DuelItems.Item) -> Node3D:
	return try_create(item, true).node


static func try_create(item: DuelItems.Item, allow_samples: bool = false) -> CreateResult:
	var result := CreateResult.new()
	if item == null:
		result.error = CreateError.NULL_ITEM
		return result
	if item.id in DuelItems.SAMPLE_IDS and not allow_samples:
		result.error = CreateError.UNAPPROVED_SAMPLE
		return result
	if not missing_reference(item).is_empty():
		result.error = CreateError.ASSET_MISSING
		return result
	var root := _load_model(item)
	if root == null:
		result.error = CreateError.ASSET_MISSING
		return result
	if item.id in DuelItems.SAMPLE_IDS:
		var error := assembly_error(item, root)
		if not error.is_empty():
			push_error(error)
			root.free()
			result.error = CreateError.ASSEMBLY_INVALID
			return result
	result.node = root
	return result


static func assembly_error(item: DuelItems.Item, root: Node3D) -> String:
	if root == null:
		return "%s 无法加载模型 %s" % [item.id, item.model_path]
	if not root.transform.is_equal_approx(Transform3D.IDENTITY):
		return "%s 模型根节点变换错位" % item.id
	var spec := DuelAssembly.spec_for(item)
	for part: DuelAssembly.PartSpec in spec.parts:
		var node := root.get_node_or_null(NodePath(part.id)) as Node3D
		if node == null or meshes(node).is_empty():
			return "%s 缺少部件 %s" % [item.id, part.id]
		if not node.transform.is_equal_approx(part.local_transform):
			return "%s 部件 %s 局部变换错位" % [item.id, part.id]
	var expected := spec.parts.size()
	if item.id == "nunchaku":
		var template := root.get_node_or_null("chain_link") as MeshInstance3D
		if template == null or template.mesh == null:
			return "%s 缺少链节模板 chain_link" % item.id
		var pivot := spec.parts[0].local_transform * spec.joints[0].anchor_a
		pivot.x = 0
		if not template.transform.is_equal_approx(Transform3D(Basis.IDENTITY, pivot)):
			return "%s 链节模板 chain_link 局部变换错位" % item.id
		expected += 1
	if root.get_child_count() != expected:
		return "%s 部件数量不符" % item.id
	# 以整件视觉尺寸校验。装饰物可超出部件碰撞体。
	return alignment_error(item, bounds(root))


static func meshes(root: Node3D) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	if root is MeshInstance3D:
		result.append(root)
	result.append_array(root.find_children("*", "MeshInstance3D", true, false))
	return result


static func mesh_transform(root: Node3D, part: MeshInstance3D) -> Transform3D:
	if root == null or part == null or (part != root and not root.is_ancestor_of(part)):
		push_warning("mesh_transform 的节点不属于根模型")
		return Transform3D.IDENTITY
	var frame := part.transform
	var parent := part.get_parent()
	while parent != root.get_parent():
		if parent is Node3D:
			frame = parent.transform * frame
		parent = parent.get_parent()
	return frame


# 用每个表面的实际顶点求并集。旋转过的局部 AABB 会放大不规则零件的包围盒。
static func bounds(root: Node3D) -> AABB:
	var box := AABB()
	var started := false
	for part: MeshInstance3D in meshes(root):
		var frame := mesh_transform(root, part)
		for surface: int in part.mesh.get_surface_count():
			var vertices: PackedVector3Array = part.mesh.surface_get_arrays(surface)[
				Mesh.ARRAY_VERTEX
			]
			for vertex: Vector3 in vertices:
				var point := frame * vertex
				if not point.is_finite():
					return AABB()
				if not started:
					box.position = point
					started = true
				box = box.expand(point)
	return box


static func alignment_error(item: DuelItems.Item, box: AABB) -> String:
	var size_error := (box.size - item.dimensions).abs()
	if not box.is_finite() or size_error[size_error.max_axis_index()] > SIZE_TOLERANCE:
		return "%s 尺寸不符，模型 %s，规格 %s" % [item.id, box.size, item.dimensions]
	var center := item.collision_bounds().get_center()
	var offset := (box.get_center() - center).abs()
	if offset[offset.max_axis_index()] > CENTER_TOLERANCE:
		return "%s 中心错位，模型 %s，碰撞并集 %s" % [item.id, box.get_center(), center]
	return ""


static func _load_model(item: DuelItems.Item) -> Node3D:
	if item == null or not missing_reference(item).is_empty():
		return null
	var packed := load(item.model_path) as PackedScene
	if packed == null:
		return null
	var root := packed.instantiate() as Node3D
	if root == null:
		return null
	var texture: Texture2D
	if not item.texture_path.is_empty():
		texture = load(item.texture_path) as Texture2D
		if texture == null:
			root.free()
			return null
	var parts := meshes(root)
	if (
		not item.texture_material.is_empty()
		and (texture == null or not _has_material(parts, item.texture_material))
	):
		root.free()
		return null
	for mesh: MeshInstance3D in parts:
		for surface: int in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if source == null:
				root.free()
				return null
			var material := source.duplicate() as StandardMaterial3D
			material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
			material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			if (
				texture != null
				and (
					item.texture_material.is_empty()
					or source.resource_name == item.texture_material
				)
			):
				material.albedo_texture = texture
				material.albedo_color = Color.WHITE
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				material.uv1_triplanar = true
				material.uv1_triplanar_sharpness = 64.0
				material.uv1_scale = Vector3.ONE / item.tile_meters
			mesh.set_surface_override_material(surface, material)
	return root


static func _has_material(parts: Array[MeshInstance3D], name: String) -> bool:
	for part: MeshInstance3D in parts:
		for index: int in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(index)
			if material != null and material.resource_name == name:
				return true
	return false


class CreateResult extends RefCounted:
	var node: Node3D
	var error := CreateError.OK
