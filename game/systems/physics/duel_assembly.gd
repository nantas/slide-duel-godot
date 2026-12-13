class_name DuelAssembly
extends RefCounted

# 原型 tuning.ts 材质参数。摩擦、弹性、重力倍率、水平和竖直空阻、角阻尼、滚动阻尼。
const SURFACES := {
	"foam": [0.336, 0.06, 0.4, 1.55, 0.35, 1.15, 0.75],
	"metal_plastic": [0.325, 0.12, 1.0, 0.65, 0.25, 1.1, 1.6],
	"latex_balloon": [0.186, 0.729, 0.173, 0.101, 0.395, 0.559, 6.438],
	"ceramic": [0.569, 0.179, 1.0, 0.02, 0.3, 0.135, 0.521],
	"soap_wax": [0.094, 0.18, 1.0, 0.58, 0.12, 2.8, 2.05],
	"solid_rubber": [0.36, 0.83, 1.0, 0.45, 0.45, 0.185, 0.6],
	"crumpled_paper": [0.375, 0.14, 1.0, 0.7, 0.22, 1.6, 1.6],
	"paperback": [0.23, 0.22, 1.0, 0.4, 0.12, 0.385, 0.835],
	"mic_metal": [0.265, 0.34, 1.0, 0.14, 0.12, 0.13, 0.3],
	"rubber_cup": [0.5, 0.14, 1.0, 0.72, 0.22, 1.05, 2.6],
	"smooth_toy_plastic": [0.4, 0.52, 1.0, 0.01, 0.12, 0.48, 1.38],
	"piggy_ceramic": [0.41, 0.36, 1.0, 0.03, 0.12, 0.12, 0.32],
	"plush_fabric": [0.62, 0.17, 0.7, 1.4, 0.3, 0.6, 0.86],
}

static var _references: Dictionary[String, PartSpec] = { }


static func spec_for(item: DuelItems.Item) -> AssemblySpec:
	var spec := AssemblySpec.new()
	spec.parts.append(PartSpec.new(item))
	return spec


# 目录中每种材质已有一个按米、千克标定的参照物。用其等效密度和单位面积阻力推导新规格。
static func derive(part: PartSpec) -> AssemblyState:
	if _references.is_empty():
		for id: String in DuelItems.IDS:
			var item := DuelItems.get_item(id)
			if not _references.has(item.material):
				_references[item.material] = PartSpec.new(item)
	var reference := _references[part.material_id]
	var state := AssemblyState.new()
	state.part = part
	state.mass = part.explicit_mass
	if state.mass <= 0.0:
		state.mass = reference.explicit_mass * (part.geometry.volume / reference.geometry.volume)
	var ratio := (part.geometry.area / reference.geometry.area) * (
		reference.explicit_mass / state.mass
	)
	var params: Array = SURFACES[part.material_id]
	state.drag = Vector3(params[3], params[4], params[3]) * ratio
	state.angular_damp = params[5] * ratio
	state.rolling = params[6] * ratio
	for i: int in part.colliders.size():
		var kg := part.geometry.collider_mass(part.colliders[i], state.mass)
		state.inertia += kg * part.geometry.unit_inertia[i]
	return state


class PartSpec:
	var id: String
	var colliders: Array[DuelItems.Collider]
	var local_transform := Transform3D.IDENTITY
	var explicit_mass: float
	var material_id: String
	var scoring_anchor: Vector3
	var center_of_mass: Vector3
	var geometry: DuelItems.Geometry


	func _init(item: DuelItems.Item) -> void:
		id = item.id
		colliders = item.colliders
		explicit_mass = item.mass
		material_id = item.material
		scoring_anchor = item.scoring_anchor
		center_of_mass = item.center_of_mass
		geometry = item.geometry()


class JointSpec:
	var parent_id: String
	var child_id: String


class AssemblySpec:
	var parts: Array[PartSpec] = []
	var joints: Array[JointSpec] = []


class AssemblyState:
	var part: PartSpec
	var mass: float
	var inertia := Vector3.ZERO
	var drag: Vector3
	var angular_damp: float
	var rolling: float
