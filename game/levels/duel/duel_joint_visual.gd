class_name DuelJointVisual
extends MultiMeshInstance3D

enum Mode {
	MARKER,
	ROPE_CHAIN,
}

const LINKS := 7
const NOMINAL_LENGTH := 0.156

var _joint: DuelRace.JointState
var _mode := Mode.MARKER
var _mesh_basis := Basis.IDENTITY
var _last_bend := Vector3.ZERO


func _init(kind: String, template: MeshInstance3D = null) -> void:
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	if kind == "rope":
		_mode = Mode.ROPE_CHAIN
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
		multimesh.instance_count = LINKS
	else:
		var marker := SphereMesh.new()
		marker.radius = 0.04
		marker.height = marker.radius * 2
		multimesh.mesh = marker
		material_override = DuelVisuals.toon_material(DuelVisuals.YELLOW)
		multimesh.instance_count = 1
		multimesh.set_instance_transform(0, Transform3D.IDENTITY)


func _ready() -> void:
	set_process(_joint != null)


func _process(_delta: float) -> void:
	place(_joint.anchor_a_world, _joint.anchor_b_world, _joint.length)


func follow(joint: DuelRace.JointState) -> void:
	# 跟随主刚体一起清场，但连接件的两个端点都使用世界坐标。
	top_level = true
	transform = Transform3D.IDENTITY
	_joint = joint
	_process(0)
	set_process(true)


func place(a: Vector3, b: Vector3, length: float) -> void:
	position = (a + b) * 0.5
	if _mode == Mode.MARKER:
		multimesh.set_instance_transform(0, Transform3D(Basis.IDENTITY, a - position))
		return
	if length <= 0.0:
		visible = false
		return
	visible = true
	var distance := a.distance_to(b)
	var chord := (b - a) / distance if distance > 1e-6 else Vector3.RIGHT
	# 以等弧长排布。弦长 / 弧长 = sin(半角) / 半角，两端重合时也不会堆成一点。
	var angle := 0.0
	if distance < length:
		var high := PI
		for iteration: int in 14:
			var mid := (angle + high) * 0.5
			if sin(mid) * length > distance * mid:
				angle = mid
			else:
				high = mid
	var radius := length / (2 * angle) if angle > 0 else 0.0
	var bend := Vector3.DOWN.slide(chord)
	if bend.length_squared() < 1e-6:
		bend = Vector3.BACK.slide(chord)
	bend = bend.normalized()
	var sag := radius * (1 - cos(angle))
	if sag > 0 and _joint != null:
		# 接近滑面时让垂弧向侧面展开，沿用上帧的侧向，避免穿入赛道或左右跳变。
		var frame := DuelTrack.frame(DuelTrack.distance_at(position.z))
		var gap := (position - frame.origin).dot(frame.basis.y) - 0.015
		var side := chord.cross(frame.basis.y)
		if gap < sag and side.length_squared() > 1e-6:
			if side.dot(_last_bend) < 0:
				side = -side
			bend = bend.lerp(side.normalized(), 1.0 - maxf(0, gap / sag)).normalized()
	_last_bend = bend
	var normal := chord.cross(bend)
	var stretch := maxf(distance, length) / NOMINAL_LENGTH
	for index: int in LINKS:
		var t := (index + 0.5) / LINKS - 0.5
		var theta := 2 * angle * t
		var tangent := chord * cos(theta) - bend * sin(theta)
		var radial := chord * sin(theta) + bend * cos(theta)
		var center := chord * (radius * sin(theta) if angle > 0 else distance * t)
		center += bend * radius * (cos(theta) - cos(angle))
		var basis_link := Basis(tangent * stretch, radial, normal)
		basis_link *= Basis(Vector3.RIGHT, PI / 4 if index % 2 else -PI / 4)
		multimesh.set_instance_transform(index, Transform3D(basis_link * _mesh_basis, center))
