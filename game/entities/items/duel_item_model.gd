class_name DuelItemModel
extends RefCounted

const SIZE_TOLERANCE := 0.004
const CENTER_TOLERANCE := 0.006
const TILE_METERS := 0.14


static func missing_reference(item: DuelItems.Item) -> String:
	if not ResourceLoader.exists(item.model_path, "PackedScene"):
		return item.model_path
	if (
		not item.texture_path.is_empty()
		and not ResourceLoader.exists(item.texture_path, "Texture2D")
	):
		return item.texture_path
	return ""


static func create(item: DuelItems.Item) -> Node3D:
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
	for mesh: MeshInstance3D in meshes(root):
		for surface: int in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if source == null:
				root.free()
				return null
			var material := source.duplicate() as StandardMaterial3D
			material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
			material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			if texture != null:
				material.albedo_texture = texture
				material.albedo_color = Color.WHITE
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				material.uv1_triplanar = true
				material.uv1_triplanar_sharpness = 64.0
				material.uv1_scale = Vector3.ONE / TILE_METERS
			mesh.set_surface_override_material(surface, material)
	return root


static func meshes(root: Node3D) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	if root is MeshInstance3D:
		result.append(root)
	result.append_array(root.find_children("*", "MeshInstance3D", true, false))
	return result


# 用每个表面的实际顶点求并集。旋转过的局部 AABB 会放大不规则零件的包围盒。
static func bounds(root: Node3D) -> AABB:
	var box := AABB()
	var started := false
	for part: MeshInstance3D in meshes(root):
		var frame := part.transform
		var parent := part.get_parent()
		while parent != root.get_parent():
			if parent is Node3D:
				frame = parent.transform * frame
			parent = parent.get_parent()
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
