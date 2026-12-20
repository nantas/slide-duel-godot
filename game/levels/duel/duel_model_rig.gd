class_name DuelModelRig
extends RefCounted


static func mount_model(race: DuelRace, lane: int, model: Node3D, part_index: int = 0) -> void:
	var body := race.lane_body(lane, part_index)
	if body == null or model == null:
		return
	body.add_child(model)


static func mount_parts(race: DuelRace, lane: int, model: Node3D) -> Array[Node3D]:
	var mounted: Array[Node3D] = []
	if model == null:
		return mounted
	for body: DuelBody in race.lane_bodies(lane):
		var part := model.get_node_or_null(NodePath(body.part_id())) as Node3D
		if part == null:
			continue
		_clear_owner(part)
		model.remove_child(part)
		part.transform = Transform3D.IDENTITY
		body.add_child(part)
		mounted.append(part)
	return mounted


static func mount_joints(race: DuelRace, lane: int, template: MeshInstance3D = null) -> void:
	var body := race.lane_body(lane)
	if body == null:
		return
	for child: Node in body.get_children():
		if child is DuelJointVisual:
			child.free()
	for joint: DuelRace.JointState in race.lane_joint_states(lane):
		var visual := DuelJointVisual.new(joint.kind, template, joint.visual)
		body.add_child(visual)
		visual.follow(joint)


static func inspect_parts_binding(race: DuelRace, lane: int, model: Node3D) -> Dictionary:
	var expected: Array[String] = []
	if race != null:
		for body: DuelBody in race.lane_bodies(lane):
			expected.append(body.part_id())
	var missing: Array[String] = []
	var extra: Array[String] = []
	if model == null:
		missing = expected.duplicate()
	else:
		for part_id: String in expected:
			if model.get_node_or_null(NodePath(part_id)) == null:
				missing.append(part_id)
		for child: Node in model.get_children():
			if child.name not in expected:
				extra.append(str(child.name))
	missing.sort()
	extra.sort()
	return { "expected_parts": expected, "missing_parts": missing, "extra_nodes": extra }


static func _clear_owner(node: Node) -> void:
	node.owner = null
	for child: Node in node.get_children():
		_clear_owner(child)
