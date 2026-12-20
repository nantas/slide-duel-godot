class_name DuelPhysicsCatalog
extends RefCounted

const CATALOG_PATH := "res://entities/items/physics_catalog.json"
const SCHEMA_PATH := "res://entities/items/physics_catalog.schema.json"
const SCHEMA_VERSION := 1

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
	var part_fields: Array = schema.get("part_fields", [])
	var membrane_fields: Array = schema.get("membrane_fields", [])
	if (not version is int and not version is float) or float(version) != float(SCHEMA_VERSION):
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
		var parts: Variant = (item_entry as Dictionary).get("parts")
		if not parts is Dictionary or (parts as Dictionary).is_empty():
			return "items.%s.parts 必须为非空字典" % item_id
		var parts_dict := parts as Dictionary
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
	var affected_item_set: Dictionary[String, bool] = { }
	var affected_part_set: Dictionary[String, Dictionary] = { }

	var all_item_ids := _union_keys(before_items, after_items)
	for item_id: String in all_item_ids:
		var b_item: Dictionary = before_items.get(item_id, { })
		var a_item: Dictionary = after_items.get(item_id, { })
		var b_parts: Dictionary = b_item.get("parts", { })
		var a_parts: Dictionary = a_item.get("parts", { })
		var part_diff := _diff_section(b_parts, a_parts)
		if not part_diff.is_empty() or not _entries_equal(b_item, a_item):
			items_diff[item_id] = { "parts": part_diff }
			affected_item_set[item_id] = true
			for part_id: String in part_diff:
				var pkey := "%s:%s" % [item_id, part_id]
				affected_part_set[pkey] = { "item_id": item_id, "part_id": part_id }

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

	var affected_items: Array[String] = []
	for item_id: String in affected_item_set:
		affected_items.append(item_id)
	affected_items.sort()

	var affected_parts: Array[Dictionary] = []
	var part_keys := affected_part_set.keys()
	part_keys.sort()
	for key: String in part_keys:
		affected_parts.append(affected_part_set[key])

	return {
		"track_surfaces": track_diff,
		"materials": mat_diff,
		"items": items_diff,
		"affected_items": affected_items,
		"affected_parts": affected_parts,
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
	return _sha256(config)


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
