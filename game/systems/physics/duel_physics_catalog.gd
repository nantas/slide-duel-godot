class_name DuelPhysicsCatalog
extends RefCounted

const CATALOG_PATH := "res://entities/items/physics_catalog.json"
const SCHEMA_PATH := "res://entities/items/physics_catalog.schema.json"
const SCHEMA_VERSION := 2

static var _store := CatalogStore.new()
static var _schema: Dictionary = { }


static func reset_for_tests() -> void:
	_store = CatalogStore.new()
	_schema = { }


static func set_schema_for_tests(schema: Dictionary) -> void:
	_schema = schema.duplicate(true)


static func load_snapshot_from_file(path: String) -> Dictionary:
	if FileAccess.file_exists(path):
		var text := FileAccess.get_file_as_string(path)
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary:
			return (parsed as Dictionary).duplicate(true)
	if ResourceLoader.exists(path):
		var res := ResourceLoader.load(path)
		if res is JSON and res.data is Dictionary:
			return (res.data as Dictionary).duplicate(true)
	return { }


static func reload_from_disk(path: String = CATALOG_PATH) -> bool:
	return _store.reload(path)


static func saved_snapshot() -> Dictionary:
	return _store.saved()


static func active_snapshot() -> Dictionary:
	return _store.active()


static func set_draft(snapshot: Dictionary) -> void:
	_store.set_draft(snapshot)


static func clear_draft() -> void:
	_store.clear_draft()


static func has_active_draft() -> bool:
	return _store.has_draft()


static func has_track_surface(surface_id: String, snapshot: Dictionary = { }) -> bool:
	var snap := _resolve(snapshot)
	var surfaces: Variant = snap.get("track_surfaces", { })
	return (
		surfaces is Dictionary and surfaces.has(surface_id) and surfaces[surface_id] is Dictionary
	)


static func track_surface(surface_id: String, snapshot: Dictionary = { }) -> Vector2:
	var snap := _resolve(snapshot)
	var surfaces: Variant = snap.get("track_surfaces", { })
	if not surfaces is Dictionary or not surfaces.has(surface_id):
		return Vector2.ZERO
	var entry: Variant = surfaces[surface_id]
	if not entry is Dictionary:
		return Vector2.ZERO
	return Vector2(float(entry.get("friction", 0.0)), float(entry.get("bounce", 0.0)))


static func material(material_id: String, snapshot: Dictionary = { }) -> Dictionary:
	var snap := _resolve(snapshot)
	var materials: Variant = snap.get("materials", { })
	if not materials is Dictionary or not materials.has(material_id):
		return { }
	var entry: Variant = materials[material_id]
	return (entry as Dictionary).duplicate(true) if entry is Dictionary else { }


static func has_material(material_id: String, snapshot: Dictionary = { }) -> bool:
	var snap := _resolve(snapshot)
	var materials: Variant = snap.get("materials", { })
	return (
		materials is Dictionary and materials.has(material_id)
		and materials[material_id] is Dictionary
	)


static func material_ids(include_sample: bool = true, snapshot: Dictionary = { }) -> Array[String]:
	var snap := _resolve(snapshot)
	var materials: Variant = snap.get("materials", { })
	var result: Array[String] = []
	if not materials is Dictionary:
		return result
	for key: Variant in materials:
		var entry: Variant = materials[key]
		if not entry is Dictionary:
			continue
		if not include_sample and bool((entry as Dictionary).get("sample_only", false)):
			continue
		result.append(str(key))
	return result


static func part_profile(
	item_id: String,
	part_id: String,
	snapshot: Dictionary = { },
) -> Dictionary:
	var snap := _resolve(snapshot)
	var items: Variant = snap.get("items", { })
	if not items is Dictionary or not items.has(item_id):
		return { }
	var item_entry: Variant = items[item_id]
	if not item_entry is Dictionary:
		return { }
	var parts: Variant = (item_entry as Dictionary).get("parts", { })
	if not parts is Dictionary or not parts.has(part_id):
		return { }
	var part_entry: Variant = parts[part_id]
	return (part_entry as Dictionary).duplicate(true) if part_entry is Dictionary else { }


static func item_part_ids(item_id: String, snapshot: Dictionary = { }) -> Array[String]:
	var snap := _resolve(snapshot)
	var items: Variant = snap.get("items", { })
	var result: Array[String] = []
	if not items is Dictionary or not items.has(item_id):
		return result
	var item_entry: Variant = items[item_id]
	if not item_entry is Dictionary:
		return result
	var parts: Variant = (item_entry as Dictionary).get("parts", { })
	if not parts is Dictionary:
		return result
	for key: Variant in parts:
		result.append(str(key))
	return result


static func items_using_material(
	material_id: String,
	snapshot: Dictionary = { },
) -> Array[Dictionary]:
	var snap := _resolve(snapshot)
	var items: Variant = snap.get("items", { })
	var result: Array[Dictionary] = []
	if not items is Dictionary:
		return result
	for item_key: Variant in items:
		var item_id := str(item_key)
		var item_entry: Variant = items[item_key]
		if not item_entry is Dictionary:
			continue
		var item_dict := item_entry as Dictionary
		var item_label := str(item_dict.get("label", item_id))
		var sample_only := bool(item_dict.get("sample_only", false))
		var parts: Variant = item_dict.get("parts", { })
		if not parts is Dictionary:
			continue
		for part_key: Variant in parts:
			var part_id := str(part_key)
			var part_entry: Variant = parts[part_key]
			if not part_entry is Dictionary:
				continue
			var part_dict := part_entry as Dictionary
			if str(part_dict.get("material_id", "")) == material_id:
				result.append(
					{
						"item_id": item_id,
						"part_id": part_id,
						"part_label": str(part_dict.get("label", part_id)),
						"item_label": item_label,
						"sample_only": sample_only,
					}
				)
	return result


static func validate_snapshot(snapshot: Dictionary) -> String:
	if snapshot.is_empty():
		return "物理目录为空"
	var schema := _load_schema()
	if schema.is_empty():
		return "缺少 physics_catalog.schema.json"
	var version: Variant = snapshot.get("schema_version")
	var required_track_surfaces: Variant = schema.get("required_track_surfaces")
	if not required_track_surfaces is Array or (required_track_surfaces as Array).is_empty():
		return "physics_catalog.schema.json 缺少非空 required_track_surfaces"
	var required_surfaces := required_track_surfaces as Array
	var track_fields: Array = schema.get("track_fields", [])
	var material_fields: Array = schema.get("material_fields", [])
	var item_fields: Array = schema.get("item_fields", [])
	var part_fields: Array = schema.get("part_fields", [])
	var membrane_fields: Array = schema.get("membrane_fields", [])
	var supported_versions: Variant = schema.get("supported_schema_versions")
	if not supported_versions is Array or (supported_versions as Array).is_empty():
		return "physics_catalog.schema.json 缺少非空 supported_schema_versions"
	var version_allowed := false
	if (
		(version is int or version is float) and not (version is bool)
		and is_finite(float(version)) and float(version) == floorf(float(version))
	):
		for allowed_v: Variant in supported_versions as Array:
			if (
				(allowed_v is int or allowed_v is float)
				and not (allowed_v is bool) and int(allowed_v) == int(version)
			):
				version_allowed = true
				break
	if not version_allowed:
		return "不支持的 schema_version：%s" % str(version)
	var surfaces: Variant = snapshot.get("track_surfaces")
	if not surfaces is Dictionary:
		return "缺少 track_surfaces 字典"
	var surfaces_dict := surfaces as Dictionary
	for req: Variant in required_surfaces:
		var surface_id := str(req)
		if not surfaces_dict.has(surface_id) or not surfaces_dict[surface_id] is Dictionary:
			return "track_surfaces 缺少 %s" % surface_id
		var s := surfaces_dict[surface_id] as Dictionary
		for key: Variant in s:
			if str(key) not in track_fields:
				return "track_surfaces.%s 包含不允许的字段 %s" % [surface_id, str(key)]
		if not _is_non_negative_number(s.get("friction")):
			return "track_surfaces.%s.friction 必须为非负有限数" % surface_id
		if not _is_non_negative_number(s.get("bounce")):
			return "track_surfaces.%s.bounce 必须为非负有限数" % surface_id
	var materials: Variant = snapshot.get("materials")
	if not materials is Dictionary or (materials as Dictionary).is_empty():
		return "materials 必须为非空字典"
	var mats_dict := materials as Dictionary
	for mat_key: Variant in mats_dict:
		var mat_id := str(mat_key)
		var mat_entry: Variant = mats_dict[mat_key]
		if not mat_entry is Dictionary:
			return "materials.%s 必须是字典" % mat_id
		var mat := mat_entry as Dictionary
		for key: Variant in mat:
			if str(key) not in material_fields:
				return "materials.%s 包含不属于共享材质层的字段 %s" % [mat_id, str(key)]
		for field: String in ["friction", "bounce", "angular_damp", "rolling_damp"]:
			if not _is_non_negative_number(mat.get(field)):
				return "materials.%s.%s 必须为非负有限数" % [mat_id, field]
	var items: Variant = snapshot.get("items")
	if not items is Dictionary or (items as Dictionary).is_empty():
		return "items 必须为非空字典"
	var items_dict := items as Dictionary
	for item_key: Variant in items_dict:
		var item_id := str(item_key)
		var item_entry: Variant = items_dict[item_key]
		if not item_entry is Dictionary:
			return "items.%s 必须是字典" % item_id
		var item_dict := item_entry as Dictionary
		if not item_fields.is_empty():
			for key: Variant in item_dict:
				if str(key) not in item_fields:
					return "items.%s 包含不允许的字段 %s" % [item_id, str(key)]
		var parts: Variant = item_dict.get("parts")
		if not parts is Dictionary or (parts as Dictionary).is_empty():
			return "items.%s.parts 必须为非空字典" % item_id
		var parts_dict := parts as Dictionary
		var scoring_policy := str(item_dict.get("scoring_policy", "leading_part"))
		if scoring_policy not in ["leading_part", "part"]:
			return "items.%s.scoring_policy 无效：%s" % [item_id, scoring_policy]
		var scoring_part_id := str(item_dict.get("scoring_part_id", ""))
		if scoring_policy == "part" and not parts_dict.has(scoring_part_id):
			return "items.%s.scoring_part_id 引用未知部件" % item_id
		if not scoring_part_id.is_empty() and not parts_dict.has(scoring_part_id):
			return "items.%s.scoring_part_id 引用未知部件" % item_id
		var motor_settle_policy := str(item_dict.get("motor_settle_policy", "coast_on_wrap"))
		if motor_settle_policy not in ["coast_on_wrap", "hold_on_wrap"]:
			return "items.%s.motor_settle_policy 无效：%s" % [item_id, motor_settle_policy]
		for part_key: Variant in parts_dict:
			var part_id := str(part_key)
			var part_entry: Variant = parts_dict[part_key]
			if not part_entry is Dictionary:
				return "items.%s.parts.%s 必须是字典" % [item_id, part_id]
			var part := part_entry as Dictionary
			for key: Variant in part:
				if str(key) not in part_fields:
					return "items.%s.parts.%s 包含不允许的字段 %s" % [item_id, part_id, str(key)]
			var mat_id: Variant = part.get("material_id")
			if not mat_id is String or not mats_dict.has(mat_id):
				return "items.%s.parts.%s 引用了未知材质 %s" % [item_id, part_id, str(mat_id)]
			if not _is_positive_number(part.get("mass")):
				return "items.%s.parts.%s.mass 必须大于 0" % [item_id, part_id]
			if not _is_non_negative_number(part.get("gravity_scale")):
				return "items.%s.parts.%s.gravity_scale 必须为非负有限数" % [item_id, part_id]
			if not _is_non_negative_number(part.get("air_drag_x")):
				return "items.%s.parts.%s.air_drag_x 必须为非负有限数" % [item_id, part_id]
			if not _is_non_negative_number(part.get("air_drag_y")):
				return "items.%s.parts.%s.air_drag_y 必须为非负有限数" % [item_id, part_id]
			if part.has("membrane"):
				var mem: Variant = part.get("membrane")
				if not mem is Dictionary:
					return "items.%s.parts.%s.membrane 必须是字典" % [item_id, part_id]
				var mem_dict := mem as Dictionary
				for key: Variant in mem_dict:
					if str(key) not in membrane_fields:
						return (
							"items.%s.parts.%s.membrane 包含不允许的字段 %s" % [item_id, part_id, str(key)]
						)
				if not _is_positive_number(mem_dict.get("terminal")):
					return ("items.%s.parts.%s.membrane.terminal 必须大于 0" % [item_id, part_id])
				if not _is_non_negative_number(mem_dict.get("lift")):
					return ("items.%s.parts.%s.membrane.lift 必须为非负有限数" % [item_id, part_id])
		if item_dict.has("constraints") and not item_dict.get("constraints") is Array:
			return "items.%s.constraints 必须为数组" % item_id
		var constraints: Array = item_dict.get("constraints", [])
		if not constraints.is_empty():
			var constraint_error := _validate_item_constraints(
				item_id,
				constraints,
				parts_dict.keys(),
				schema,
			)
			if not constraint_error.is_empty():
				return constraint_error
	return ""


static func diff_snapshots(before: Dictionary, after: Dictionary) -> Dictionary:
	var track_diff := _diff_section(
		before.get("track_surfaces", { }) as Dictionary,
		after.get("track_surfaces", { }) as Dictionary,
	)
	var mat_diff := _diff_section(
		before.get("materials", { }) as Dictionary,
		after.get("materials", { }) as Dictionary,
	)
	var before_items := before.get("items", { }) as Dictionary
	var after_items := after.get("items", { }) as Dictionary
	var items_diff: Dictionary = { }
	var constraints_diff: Dictionary = { }
	var affected_item_set: Dictionary[String, bool] = { }
	var affected_part_set: Dictionary[String, Dictionary] = { }

	var all_item_ids := _union_keys(before_items, after_items)
	for item_id: String in all_item_ids:
		var b_item: Dictionary = before_items.get(item_id, { })
		var a_item: Dictionary = after_items.get(item_id, { })
		var b_parts: Dictionary = b_item.get("parts", { })
		var a_parts: Dictionary = a_item.get("parts", { })
		var part_diff := _diff_section(b_parts, a_parts)
		var b_constraints: Array = b_item.get("constraints", [])
		var a_constraints: Array = a_item.get("constraints", [])
		var b_constraint_map: Dictionary = { }
		var a_constraint_map: Dictionary = { }
		for entry: Variant in b_constraints:
			if entry is Dictionary:
				b_constraint_map[str(entry.get("id", ""))] = entry
		for entry: Variant in a_constraints:
			if entry is Dictionary:
				a_constraint_map[str(entry.get("id", ""))] = entry
		var item_constraints_diff := _diff_section(b_constraint_map, a_constraint_map)
		for cid: String in item_constraints_diff:
			constraints_diff["%s:%s" % [item_id, cid]] = item_constraints_diff[cid]
			var before_constraint: Variant = b_constraint_map.get(cid, { })
			var after_constraint: Variant = a_constraint_map.get(cid, { })
			for endpoint: String in ["part_a", "part_b"]:
				for entry: Variant in [before_constraint, after_constraint]:
					if entry is Dictionary and (entry as Dictionary).has(endpoint):
						var pid := str((entry as Dictionary)[endpoint])
						affected_item_set[item_id] = true
						affected_part_set["%s:%s" % [item_id, pid]] = {
							"item_id": item_id,
							"part_id": pid,
						}
		var policy_changed := false
		for policy_key: String in ["scoring_policy", "scoring_part_id", "motor_settle_policy"]:
			if not _entries_equal(b_item.get(policy_key), a_item.get(policy_key)):
				policy_changed = true
				break
		if (
			not part_diff.is_empty() or not item_constraints_diff.is_empty()
			or not _entries_equal(b_item, a_item)
		):
			items_diff[item_id] = { "parts": part_diff, "constraints": item_constraints_diff }
			affected_item_set[item_id] = true
			for part_id: String in part_diff:
				var pkey := "%s:%s" % [item_id, part_id]
				affected_part_set[pkey] = { "item_id": item_id, "part_id": part_id }
			if policy_changed:
				for part_id: String in _union_keys(b_parts, a_parts):
					affected_part_set["%s:%s" % [item_id, part_id]] = {
						"item_id": item_id,
						"part_id": part_id,
					}

	for mat_id: String in mat_diff:
		for ref: Dictionary in items_using_material(mat_id, after):
			var iid := str(ref.item_id)
			var pid := str(ref.part_id)
			affected_item_set[iid] = true
			affected_part_set["%s:%s" % [iid, pid]] = { "item_id": iid, "part_id": pid }
		for ref: Dictionary in items_using_material(mat_id, before):
			var iid := str(ref.item_id)
			var pid := str(ref.part_id)
			affected_item_set[iid] = true
			affected_part_set["%s:%s" % [iid, pid]] = { "item_id": iid, "part_id": pid }

	var top_constraints_diff := _diff_section(
		before.get("constraints", { }) as Dictionary,
		after.get("constraints", { }) as Dictionary,
	)
	for constraint_id: String in top_constraints_diff:
		constraints_diff[constraint_id] = top_constraints_diff[constraint_id]
		var entry_before: Variant = (
			before.get("constraints", { }) as Dictionary
		).get(constraint_id, { })
		var entry_after: Variant = (
			after.get("constraints", { }) as Dictionary
		).get(constraint_id, { })
		for candidate_entry: Variant in [entry_before, entry_after]:
			if not candidate_entry is Dictionary or (candidate_entry as Dictionary).is_empty():
				continue
			var c_dict := candidate_entry as Dictionary
			var pa_id := str(c_dict.get("part_a", ""))
			var pb_id := str(c_dict.get("part_b", ""))
			if pa_id.is_empty() or pb_id.is_empty():
				continue
			for items_map: Dictionary in [before_items, after_items]:
				for item_key: String in items_map:
					var item_entry := items_map[item_key] as Dictionary
					var parts := item_entry.get("parts", { }) as Dictionary
					if parts.has(pa_id) and parts.has(pb_id):
						affected_item_set[item_key] = true
						for pid: String in [pa_id, pb_id]:
							affected_part_set["%s:%s" % [item_key, pid]] = {
								"item_id": item_key,
								"part_id": pid,
							}
	var final_affected_items: Array[String] = []
	for item_id: String in affected_item_set:
		final_affected_items.append(item_id)
	final_affected_items.sort()
	var final_affected_parts: Array[Dictionary] = []
	var final_part_keys := affected_part_set.keys()
	final_part_keys.sort()
	for key: String in final_part_keys:
		final_affected_parts.append(affected_part_set[key])

	return {
		"track_surfaces": track_diff,
		"materials": mat_diff,
		"items": items_diff,
		"constraints": constraints_diff,
		"affected_items": final_affected_items,
		"affected_parts": final_affected_parts,
	}


static func env_fingerprint(snapshot: Dictionary = { }) -> String:
	var snap := _resolve(snapshot)
	var config := [
		Engine.get_version_info().string,
		Engine.get_version_info().hash,
		Engine.physics_ticks_per_second,
		ProjectSettings.get_setting("physics/3d/physics_engine"),
		ProjectSettings.get_setting("physics/3d/default_gravity"),
		ProjectSettings.get_setting("physics/3d/default_gravity_vector"),
		DuelRace.HZ,
		DuelRace.QUIET_STEPS,
		DuelRace.QUIET_LINEAR,
		DuelRace.QUIET_ANGULAR,
		DuelRace.WRAP_STEP,
		DuelBody.CONTACT_LIMIT,
		DuelBody.SLOW_PLANAR,
		DuelBody.SLOW_VERTICAL,
		DuelBody.SLOW_DRAG,
		DuelBody.WRAP_SECONDS,
		DuelTrack.UNIT,
		DuelTrack.WIDTH,
		DuelTrack.CENTERS,
		DuelTrack.END,
		DuelTrack.RADIUS,
		DuelTrack.ANGLE,
		DuelTrack.SEGMENTS,
		DuelTrack.THICKNESS,
		DuelTrack.WALL,
		DuelTrack.WALL_HEIGHT,
		track_surface("deck", snap),
		track_surface("wall", snap),
		track_surface("stop", snap),
		DuelTrack.RECESS,
		DuelTrack.OVERLAP,
		DuelTrack.FLAT_OVERLAP,
		DuelTrack.CLEARANCE,
		DuelTrack.STOP_SIZE,
		DuelTrack.STOP_CENTER,
		DuelTrack.BOX_MIN,
		DuelTrack.BOX_MAX,
		DuelMembrane.AIR_GAP,
		DuelMembrane.CONTACT_GAP,
		DuelMembrane.IMPULSE_THRESHOLD,
		DuelMembrane.MIN_SPEED,
		DuelMembrane.COOLDOWN,
		DuelMembrane.LIFT_BIAS,
		DuelMembrane.RETAINED_SPEED,
	]
	return _sha256(config)


static func material_fingerprint(material_id: String, snapshot: Dictionary = { }) -> String:
	var mat := material(material_id, snapshot)
	if mat.is_empty():
		return ""
	var config := [
		material_id,
		float(mat.get("friction", 0.0)),
		float(mat.get("bounce", 0.0)),
		float(mat.get("angular_damp", 0.0)),
		float(mat.get("rolling_damp", 0.0)),
	]
	return _sha256(config)


static func item_fingerprint(item_id: String, snapshot: Dictionary = { }) -> String:
	var snap := _resolve(snapshot)
	var item := DuelItems.get_item(item_id)
	if item == null:
		return ""
	var spec := DuelAssembly.spec_for(item, snap)
	var config: Array = [item_id, item.dimensions, item.ccd, spec.parts.size(), spec.joints.size()]
	for part: DuelAssembly.PartSpec in spec.parts:
		config.append(
			[
				part.id,
				part.local_transform,
				part.material_id,
				material_fingerprint(part.material_id, snap),
				part.explicit_mass,
				part.gravity_scale,
				part.air_drag,
				part.membrane,
				part.center_of_mass,
				part.scoring_anchor,
				part.ccd,
			]
		)
		for shape: DuelItems.Collider in part.colliders:
			config.append(
				[
					shape.shape,
					shape.half_extents,
					shape.local_transform(),
					shape.border_radius,
					shape.mass_weight,
				]
			)
	for joint: DuelAssembly.JointSpec in spec.joints:
		config.append(
			[
				joint.id,
				joint.kind,
				joint.parent_id,
				joint.child_id,
				joint.local_transform,
				joint.use_anchors,
				joint.anchor_a,
				joint.anchor_b,
				joint.axis,
				joint.length,
				joint.limit_enabled,
				joint.lower_limit,
				joint.upper_limit,
				joint.exclude_nodes_from_collision,
			]
		)
	if spec.has_non_default_policies():
		config.append(spec.canonical_policy_tuple())
	if not spec.constraints.is_empty():
		config.append("constraints:v1")
		for constraint: DuelConstraintSpec in spec.constraints:
			config.append(constraint.canonical_fingerprint_tuple())
	return _sha256(config)


static func _validate_item_constraints(
	item_id: String,
	constraints: Array,
	part_ids: Array,
	schema: Dictionary,
) -> String:
	var constraint_kinds: Array = schema.get("constraint_kinds", [])
	var common_fields: Array = schema.get("constraint_common_fields", [])
	var kind_fields: Dictionary = schema.get("constraint_kind_fields", { })
	var frame_fields: Array = schema.get("frame_fields", [])
	var actuator_fields: Array = schema.get("actuator_fields", [])
	var visual_fields: Array = schema.get("visual_fields", [])
	var seen_ids: Dictionary = { }
	var parsed_specs: Array[DuelConstraintSpec] = []
	for raw_constraint: Variant in constraints:
		if not raw_constraint is Dictionary:
			return "items.%s.constraints 必须由字典组成" % item_id
		var constraint := raw_constraint as Dictionary
		var constraint_id := str(constraint.get("id", ""))
		if constraint_id.is_empty() or seen_ids.has(constraint_id):
			return "items.%s.constraints id 必须非空且唯一" % item_id
		seen_ids[constraint_id] = true
		var constraint_kind := str(constraint.get("kind", ""))
		if constraint_kind not in constraint_kinds:
			return "items.%s.constraints.%s.kind 无效" % [item_id, constraint_id]
		var allowed: Array = common_fields.duplicate()
		allowed.append_array(kind_fields.get(constraint_kind, []))
		for field: Variant in constraint.keys():
			if str(field) not in allowed:
				return "items.%s.constraints.%s 包含不允许字段 %s" % [item_id, constraint_id, str(field)]
		if constraint.has("max_force") and constraint.has("max_torque"):
			return "items.%s.constraints.%s 不能同时指定 max_force 与 max_torque" % [
				item_id,
				constraint_id,
			]
		for frame_key: String in ["frame_a", "frame_b"]:
			if constraint.has(frame_key):
				var fval: Variant = constraint[frame_key]
				if not fval is Dictionary:
					return "items.%s.constraints.%s.%s 必须是字典" % [item_id, constraint_id, frame_key]
				for fkey: Variant in (fval as Dictionary):
					if not frame_fields.is_empty() and str(fkey) not in frame_fields:
						return "items.%s.constraints.%s.%s 包含不允许字段 %s" % [
							item_id,
							constraint_id,
							frame_key,
							str(fkey),
						]
		for act_key: String in ["linear_actuator", "angular_actuator"]:
			if constraint.has(act_key):
				var aval: Variant = constraint[act_key]
				if not aval is Dictionary:
					return "items.%s.constraints.%s.%s 必须是字典" % [item_id, constraint_id, act_key]
				for akey: Variant in (aval as Dictionary):
					if not actuator_fields.is_empty() and str(akey) not in actuator_fields:
						return "items.%s.constraints.%s.%s 包含不允许字段 %s" % [
							item_id,
							constraint_id,
							act_key,
							str(akey),
						]
		if constraint.has("visual"):
			var vval: Variant = constraint["visual"]
			if not vval is Dictionary:
				return "items.%s.constraints.%s.visual 必须是字典" % [item_id, constraint_id]
			for vkey: Variant in (vval as Dictionary):
				if not visual_fields.is_empty() and str(vkey) not in visual_fields:
					return "items.%s.constraints.%s.visual 包含不允许字段 %s" % [
						item_id,
						constraint_id,
						str(vkey),
					]
		for endpoint: String in ["part_a", "part_b"]:
			if not constraint.has(endpoint) or str(constraint[endpoint]) not in part_ids:
				return "items.%s.constraints.%s.%s 引用未知部件" % [item_id, constraint_id, endpoint]
		if str(constraint.get("part_a", "")) == str(constraint.get("part_b", "")):
			return "items.%s.constraints.%s 不能形成自环" % [item_id, constraint_id]
		parsed_specs.append(DuelConstraintSpec.from_catalog_dict(constraint))
	var spec_error := DuelConstraintSpec.validate_constraints(parsed_specs, part_ids)
	if not spec_error.is_empty():
		return "items.%s.constraints：%s" % [item_id, spec_error]
	return ""


static func _load_schema() -> Dictionary:
	if _schema.is_empty() and FileAccess.file_exists(SCHEMA_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))
		if parsed is Dictionary:
			_schema = (parsed as Dictionary).duplicate(true)
	return _schema


static func _ensure_loaded() -> void:
	_store.ensure_loaded()


static func _resolve(snapshot: Dictionary) -> Dictionary:
	if not snapshot.is_empty():
		return snapshot
	return _store.active()


static func _is_non_negative_number(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var num := float(value)
	return is_finite(num) and num >= 0.0


static func _is_positive_number(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var num := float(value)
	return is_finite(num) and num > 0.0


static func _diff_section(before: Dictionary, after: Dictionary) -> Dictionary:
	var result: Dictionary = { }
	for key: String in _union_keys(before, after):
		var b_val: Variant = before.get(key)
		var a_val: Variant = after.get(key)
		if not _entries_equal(b_val, a_val):
			result[key] = { "before": b_val, "after": a_val }
	return result


static func _union_keys(a: Dictionary, b: Dictionary) -> Array[String]:
	var keys: Dictionary[String, bool] = { }
	for k: Variant in a:
		keys[str(k)] = true
	for k: Variant in b:
		keys[str(k)] = true
	var out: Array[String] = []
	for k: String in keys:
		out.append(k)
	out.sort()
	return out


static func _entries_equal(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		if (a is int or a is float) and (b is int or b is float):
			return is_equal_approx(float(a), float(b))
		return false
	if a is Dictionary and b is Dictionary:
		var da := a as Dictionary
		var db := b as Dictionary
		if da.size() != db.size():
			return false
		for k: Variant in da:
			if not db.has(k) or not _entries_equal(da[k], db[k]):
				return false
		return true
	if a is Array and b is Array:
		var aa := a as Array
		var ab := b as Array
		if aa.size() != ab.size():
			return false
		for i: int in aa.size():
			if not _entries_equal(aa[i], ab[i]):
				return false
		return true
	if a is float and b is float:
		return is_equal_approx(float(a), float(b))
	return a == b


static func _sha256(data: Variant) -> String:
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(data))
	return digest.finish().hex_encode()


class CatalogStore extends RefCounted:
	enum LoadState {
		UNLOADED,
		READY,
		FAILED,
	}

	var state := LoadState.UNLOADED
	var default_path := CATALOG_PATH
	var _saved: Dictionary = { }
	var _draft: Dictionary = { }


	func reload(path: String) -> bool:
		var target := default_path if path.is_empty() else path
		var loaded := DuelPhysicsCatalog.load_snapshot_from_file(target)
		if loaded.is_empty() or not DuelPhysicsCatalog.validate_snapshot(loaded).is_empty():
			state = LoadState.FAILED
			return false
		_saved = loaded
		state = LoadState.READY
		return true


	func ensure_loaded() -> void:
		if state == LoadState.UNLOADED:
			reload(default_path)


	func saved() -> Dictionary:
		ensure_loaded()
		return _saved.duplicate(true)


	func active() -> Dictionary:
		ensure_loaded()
		return (_draft if not _draft.is_empty() else _saved).duplicate(true)


	func set_draft(snapshot: Dictionary) -> void:
		_draft = snapshot.duplicate(true)


	func clear_draft() -> void:
		_draft = { }


	func has_draft() -> bool:
		return not _draft.is_empty()
