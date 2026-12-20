class_name DuelJointVisual
extends MultiMeshInstance3D

enum Mode {
	NONE,
	MARKER,
	ROPE_CHAIN,
	ROD_SHAFT,
	COIL_SPRING,
	TORSION_COIL,
}

const LINKS := 7
const NOMINAL_LENGTH := 0.156

var _joint: DuelRace.JointState
var _mode := Mode.MARKER
var _mesh_basis := Basis.IDENTITY
var _last_bend := Vector3.ZERO
var _visual_cfg: Dictionary = { }


func _init(kind: String, template: MeshInstance3D = null, visual_cfg: Dictionary = { }) -> void:
	_visual_cfg = visual_cfg.duplicate()
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_mode = _mode_for(kind, _visual_cfg)
	if _mode == Mode.NONE:
		multimesh.instance_count = 0
		visible = false
		return
	if _mode == Mode.ROPE_CHAIN:
		multimesh.instance_count = LINKS
		if template != null:
			multimesh.mesh = template.mesh
			material_override = template.get_active_material(0)
		else:
			var ring := TorusMesh.new()
			ring.inner_radius = 0.0055
			ring.outer_radius = 0.0145
			ring.rings = 16
			ring.ring_segments = 8
			multimesh.mesh = ring
			_mesh_basis = Basis(Vector3.RIGHT, PI / 2).scaled(Vector3(1.38, 1, 1))
			material_override = DuelVisuals.toon_material(Color("9aa8ba"))
	elif _mode == Mode.ROD_SHAFT:
		multimesh.instance_count = 1
		var shaft := CylinderMesh.new()
		shaft.top_radius = 0.012
		shaft.bottom_radius = 0.012
		shaft.height = 1.0
		multimesh.mesh = shaft
		material_override = DuelVisuals.toon_material(Color("9aa8ba"))
	elif _mode == Mode.COIL_SPRING:
		multimesh.instance_count = maxi(2, int(_visual_cfg.get("coils", 8)))
		var coil := TorusMesh.new()
		coil.inner_radius = maxf(0.001, float(_visual_cfg.get("radius", 0.018)) - 0.003)
		coil.outer_radius = float(_visual_cfg.get("radius", 0.018))
		coil.rings = 12
		coil.ring_segments = 6
		multimesh.mesh = coil
		material_override = DuelVisuals.toon_material(Color("e6b95c"))
	elif _mode == Mode.TORSION_COIL:
		multimesh.instance_count = 1
		var torsion := TorusMesh.new()
		torsion.inner_radius = 0.012
		torsion.outer_radius = 0.018
		torsion.rings = 16
		torsion.ring_segments = 8
		multimesh.mesh = torsion
		material_override = DuelVisuals.toon_material(Color("e6b95c"))
	else:
		multimesh.instance_count = 1
		var marker := SphereMesh.new()
		marker.radius = 0.04
		marker.height = marker.radius * 2
		multimesh.mesh = marker
		material_override = DuelVisuals.toon_material(DuelVisuals.YELLOW)


func _ready() -> void:
	set_process(_joint != null)


func _process(_delta: float) -> void:
	if _joint == null:
		return
	visible = _joint.enabled and _mode != Mode.NONE
	if visible:
		place(
			_joint.anchor_a_world,
			_joint.anchor_b_world,
			_joint.current_length if _joint.current_length > 0.0 else _joint.length,
		)


func mode() -> Mode:
	return _mode


func follow(joint: DuelRace.JointState) -> void:
	top_level = true
	transform = Transform3D.IDENTITY
	_joint = joint
	_process(0.0)
	set_process(true)


func place(a: Vector3, b: Vector3, length: float) -> void:
	position = (a + b) * 0.5
	if _mode == Mode.NONE:
		visible = false
		return
	if _mode == Mode.MARKER:
		visible = true
		multimesh.set_instance_transform(0, Transform3D(Basis.IDENTITY, a - position))
		return
	if _mode == Mode.TORSION_COIL:
		visible = true
		var angle := _joint.angle if _joint != null else 0.0
		var coil_axis := Vector3.RIGHT
		if _joint != null and _joint.frame_a_world.basis.x.length_squared() > 1e-6:
			coil_axis = _joint.frame_a_world.basis.x.normalized()
		elif a.distance_squared_to(b) > 1e-12:
			coil_axis = (b - a).normalized()
		var scale_f := 1.0 + minf(absf(angle), PI) * 0.12
		var basis := (
			Basis(coil_axis, angle) * _axis_basis(coil_axis)
		).scaled(Vector3.ONE * scale_f)
		multimesh.set_instance_transform(0, Transform3D(basis, a - position))
		return
	var distance := a.distance_to(b)
	if distance <= 1e-6 or length <= 0.0:
		visible = false
		return
	visible = true
	var chord := (b - a) / distance
	if _mode == Mode.ROD_SHAFT:
		var thickness := maxf(0.25, float(_visual_cfg.get("thickness", 1.0)))
		var basis := _axis_basis(chord).scaled(Vector3(thickness, distance, thickness))
		multimesh.set_instance_transform(0, Transform3D(basis, Vector3.ZERO))
		return
	if _mode == Mode.COIL_SPRING:
		var count := multimesh.instance_count
		var basis := _axis_basis(chord)
		for index: int in count:
			var t := (index + 0.5) / count
			var center := a.lerp(b, t) - position
			var rotation := Basis(chord, t * TAU * count / 2.0)
			multimesh.set_instance_transform(index, Transform3D(rotation * basis, center))
		return
	_place_rope(a, b, length, chord)


func _mode_for(kind: String, visual_cfg: Dictionary) -> Mode:
	if kind in ["no_collision", "weld"]:
		return Mode.MARKER if visual_cfg.get("mode", "") == "marker" else Mode.NONE
	return {
		"rope": Mode.ROPE_CHAIN,
		"rod": Mode.ROD_SHAFT,
		"spring": Mode.COIL_SPRING,
		"torsion_spring": Mode.TORSION_COIL,
	}.get(kind, Mode.MARKER)


func _axis_basis(axis: Vector3) -> Basis:
	var side := Vector3.UP.cross(axis)
	if side.length_squared() < 1e-6:
		side = Vector3.RIGHT.cross(axis)
	side = side.normalized()
	return Basis(side, axis, side.cross(axis).normalized())


func _place_rope(a: Vector3, b: Vector3, length: float, chord: Vector3) -> void:
	var bend := Vector3.DOWN.slide(chord)
	if bend.length_squared() < 1e-6:
		bend = Vector3.BACK.slide(chord)
	bend = bend.normalized()
	var angle := 0.0
	if a.distance_squared_to(b) < length * length:
		var high := PI
		for _iteration: int in 14:
			var mid := (angle + high) * 0.5
			if sin(mid) * length > a.distance_to(b) * mid:
				angle = mid
			else:
				high = mid
	var radius := length / (2.0 * angle) if angle > 0.0 else 0.0
	var sag := radius * (1.0 - cos(angle))
	if sag > 0.0 and _joint != null:
		var frame := DuelTrack.frame(DuelTrack.distance_at(position.z))
		var gap := (position - frame.origin).dot(frame.basis.y) - 0.015
		var side := chord.cross(frame.basis.y)
		if gap < sag and side.length_squared() > 1e-6:
			if side.dot(_last_bend) < 0.0:
				side = -side
			bend = bend.lerp(side.normalized(), 1.0 - maxf(0.0, gap / sag)).normalized()
	_last_bend = bend
	var normal := chord.cross(bend)
	var stretch := maxf(a.distance_to(b), length) / NOMINAL_LENGTH
	for index: int in LINKS:
		var t := (index + 0.5) / LINKS - 0.5
		var theta := 2.0 * angle * t
		var tangent := chord * cos(theta) - bend * sin(theta)
		var radial := chord * sin(theta) + bend * cos(theta)
		var center := chord * (radius * sin(theta) if angle > 0.0 else a.distance_to(b) * t)
		center += bend * radius * (cos(theta) - cos(angle))
		var basis_link := Basis(tangent * stretch, radial, normal)
		basis_link *= Basis(Vector3.RIGHT, PI / 4.0 if index % 2 else -PI / 4.0)
		multimesh.set_instance_transform(index, Transform3D(basis_link * _mesh_basis, center))
