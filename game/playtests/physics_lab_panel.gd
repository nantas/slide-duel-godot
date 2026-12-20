class_name PhysicsLabPanel
extends PanelContainer

signal draft_changed(draft: Dictionary, trigger_replay: bool)
signal save_requested(note: String)
signal export_requested(note: String)
signal undo_requested()
signal reset_all_requested()
signal trails_toggled(shown: bool)

const ITEM := "item"
const MATERIAL := "material"
const TRACK := "track"
const WIDTH := 344.0
const RESET_ICON := """
<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 14 14">
  <path d="M3 5a4.5 4.5 0 1 1-.3 4 M3 1.5v4h4" fill="none" stroke="#cbd5e1"
        stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round"/>
</svg>
"""
const TAB_LABELS := { ITEM: "本物", MATERIAL: "材质", TRACK: "赛道" }
const SURFACE_LABELS := { "deck": "滑道表面", "wall": "侧墙与空气墙", "stop": "终点挡板" }
const PART_FIELDS := {
	"mass": ["质量 (kg)", 0.01, 2.0, 0.005],
	"gravity_scale": ["重力系数", 0.05, 2.0, 0.01],
	"air_drag_x": ["水平空阻", 0.0, 4.0, 0.01],
	"air_drag_y": ["竖直空阻", 0.0, 4.0, 0.01],
	"terminal": ["终端速度 (m/s)", 0.01, 20.0, 0.01],
	"lift": ["软膜升力", 0.0, 2.0, 0.001],
}
const MATERIAL_FIELDS := {
	"friction": ["滑动摩擦", 0.0, 2.0, 0.01],
	"bounce": ["回弹弹性", 0.0, 1.0, 0.01],
	"angular_damp": ["旋转阻尼", 0.0, 20.0, 0.01],
	"rolling_damp": ["滚停阻力", 0.0, 4.0, 0.01],
}
const TRACK_FIELDS := { "friction": MATERIAL_FIELDS.friction, "bounce": MATERIAL_FIELDS.bounce }
const MEMBRANE_FIELDS := ["terminal", "lift"]
const MEMBRANE_DEFAULT := { "terminal": 5.762, "lift": 0.664 }

var _saved: Dictionary = { }
var _draft: Dictionary = { }
var _item_id := "mug"
var _part_id := ""
var _material_id := ""
var _surface_id := "deck"
var _tab := ITEM
var _collapsed := false
var _read_only := false
var _root: VBoxContainer
var _reset_icon: Texture2D
var _content: VBoxContainer
var _fold: Button
var _pages: Dictionary[String, VBoxContainer] = { }
var _tabs: Dictionary[String, Button] = { }
var _rows: Dictionary[String, Dictionary] = { ITEM: { }, MATERIAL: { }, TRACK: { } }
var _part_picker: OptionButton
var _part_material: OptionButton
var _material_picker: OptionButton
var _surface_picker: OptionButton
var _item_badge: Label
var _share_badge: Label
var _material_badge: Label
var _track_badge: Label
var _geometry: Label
var _membrane: CheckBox
var _membrane_rows: VBoxContainer
var _new_form: HBoxContainer
var _new_id: LineEdit
var _new_label: LineEdit
var _auto: CheckBox
var _note: LineEdit
var _status: Label
var _fingerprints: Label
var _drag_changed := false
var _dragging := false
var _patch_actions: Array[Button] = []
var _add_material_buttons: Array[Button] = []


func _ready() -> void:
	if _saved.is_empty():
		_saved = DuelPhysicsCatalog.saved_snapshot()
	if _draft.is_empty():
		_draft = _saved.duplicate(true)
	_build()
	select_item(_item_id, _part_id)


func load_catalogs(saved: Dictionary, draft: Dictionary, note: String = "") -> void:
	_saved = saved.duplicate(true)
	_draft = draft.duplicate(true)
	if is_node_ready():
		_note.text = note
		select_item(_item_id, _part_id)


func replace_draft(draft: Dictionary) -> void:
	_draft = draft.duplicate(true)
	_refresh()


func current_draft() -> Dictionary:
	return _draft.duplicate(true)


func active_tab() -> String:
	return _tab


func set_tab(tab: String) -> void:
	if not TAB_LABELS.has(tab):
		return
	_tab = tab
	_new_form.hide()
	for key: String in _tabs:
		_tabs[key].set_pressed_no_signal(key == _tab)
		_pages[key].visible = key == _tab
	_refresh()


func select_item(item_id: String, part_id: String = "") -> void:
	var ids := _item_part_ids(item_id)
	if ids.is_empty():
		return
	_item_id = item_id
	_part_id = part_id if part_id in ids else ids[0]
	_refresh()


func active_part_id() -> String:
	return _part_id


func select_material(material_id: String) -> void:
	if DuelPhysicsCatalog.has_material(material_id, _draft):
		_material_id = material_id
		_refresh()


func select_track_surface(surface_id: String) -> void:
	if SURFACE_LABELS.has(surface_id):
		_surface_id = surface_id
		_refresh()


func is_dynamic_controls_visible() -> bool:
	return not _collapsed and (_pages[ITEM].visible or _pages[MATERIAL].visible)


func is_static_controls_visible() -> bool:
	return not _collapsed and _pages[TRACK].visible


func blast_radius_text() -> String:
	match _tab:
		ITEM:
			return _item_badge.text + "\n" + _share_badge.text
		MATERIAL:
			return _material_badge.text
	return _track_badge.text


func create_material(new_id: String, new_label: String) -> bool:
	var id := new_id.strip_edges()
	var title := new_label.strip_edges()
	var normalized_id := id.replace("_", "a")
	if (
		_read_only or (_tab == ITEM and DuelConstraintPrototypes.is_prototype(_item_id))
		or id.is_empty() or not normalized_id.is_valid_ascii_identifier()
	):
		return false
	if title.is_empty() or DuelPhysicsCatalog.has_material(id, _draft):
		return false
	var source := _material_id if _tab == MATERIAL else str(_entry(ITEM, _draft).material_id)
	var preset := DuelPhysicsCatalog.material(source, _draft)
	preset.label = title
	preset.erase("sample_only")
	_draft.materials[id] = preset
	_material_id = id
	if _tab == ITEM:
		_entry(ITEM, _draft).material_id = id
	_emit_change()
	return true


func set_part_material(material_id: String) -> void:
	if (
		_read_only or DuelConstraintPrototypes.is_prototype(_item_id)
		or not DuelPhysicsCatalog.has_material(material_id, _draft)
	):
		return
	var part := _entry(ITEM, _draft)
	if part.material_id != material_id:
		part.material_id = material_id
		_emit_change()


func set_part_value(field: String, value: float) -> void:
	_set_value(ITEM, field, value, false)


func set_material_value(field: String, value: float) -> void:
	_set_value(MATERIAL, field, value, false)


func set_track_value(field: String, value: float) -> void:
	_set_value(TRACK, field, value, false)


func set_read_only(enabled: bool) -> void:
	_read_only = enabled
	if is_node_ready():
		_refresh()


func set_trails_checked(shown: bool) -> void:
	var toggle := _root.get_node("Header/Trails") as CheckBox
	toggle.set_pressed_no_signal(shown)


func set_status(message: String) -> void:
	_status.text = message


func reset_current() -> void:
	if _read_only:
		return
	var previous := _entry(_tab, _saved)
	if previous.is_empty():
		set_status("新建材质没有固化值，可通过撤销移除")
		return
	var current := _entry(_tab, _draft)
	if current != previous:
		current.clear()
		current.merge(previous.duplicate(true))
		_emit_change()


func _line_input(parent: Control, hint: String) -> LineEdit:
	var input := LineEdit.new()
	input.placeholder_text = hint
	input.custom_minimum_size.x = 56
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(input)
	return input


func _build() -> void:
	var icon_image := Image.new()
	icon_image.load_svg_from_string(RESET_ICON)
	_reset_icon = ImageTexture.create_from_image(icon_image)
	var skin := Theme.new()
	var face := FontVariation.new()
	face.base_font = DuelVisuals.ui_font()
	face.opentype_features = { "tnum": 1 }
	skin.default_font = face
	skin.default_font_size = 14
	theme = skin
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(DuelVisuals.INK, 0.92)
	frame.border_color = DuelVisuals.LINE
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(6)
	frame.content_margin_left = 12
	frame.content_margin_right = 12
	frame.content_margin_top = 9
	frame.content_margin_bottom = 9
	add_theme_stylebox_override("panel", frame)
	_root = _column(self, 8)
	_root.custom_minimum_size.x = WIDTH - 24.0
	var header := HBoxContainer.new()
	header.name = "Header"
	_root.add_child(header)
	_fold = _button(header, "收起调参", _toggle_panel)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(space)
	var trails := CheckBox.new()
	trails.name = "Trails"
	trails.text = "显示轨迹"
	trails.button_pressed = true
	trails.toggled.connect(trails_toggled.emit)
	header.add_child(trails)
	_content = _column(_root, 8)
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var tabs := HBoxContainer.new()
	_content.add_child(tabs)
	for key: String in TAB_LABELS:
		var button := _button(tabs, TAB_LABELS[key], set_tab.bind(key))
		button.toggle_mode = true
		button.set_pressed_no_signal(key == _tab)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tabs[key] = button
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(scroll)
	var sheet := _column(scroll, 6)
	sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for key: String in TAB_LABELS:
		_pages[key] = _column(sheet, 7)
		_pages[key].visible = key == _tab
	_build_item(_pages[ITEM])
	_build_material(_pages[MATERIAL])
	_build_track(_pages[TRACK])
	_new_form = HBoxContainer.new()
	_new_form.hide()
	sheet.add_child(_new_form)
	_new_id = _line_input(_new_form, "材质 ID")
	_new_label = _line_input(_new_form, "材质名称")
	_button(_new_form, "创建", _submit_material)
	_new_label.text_submitted.connect(
		func(_text: String) -> void:
			_submit_material(),
	)
	_build_actions()


func _build_item(parent: VBoxContainer) -> void:
	_item_badge = _badge(parent, "", DuelVisuals.SKY)
	_part_picker = _picker(
		parent,
		"部件",
		func(id: String) -> void:
			select_item(_item_id, id),
	)
	_part_material = _picker(parent, "部件材质", set_part_material, true)
	for field: String in PART_FIELDS:
		if field not in MEMBRANE_FIELDS:
			_build_numeric(parent, ITEM, field, PART_FIELDS[field])
	_membrane = CheckBox.new()
	_membrane.text = "启用软膜浮空"
	_membrane.toggled.connect(_toggle_membrane)
	parent.add_child(_membrane)
	_membrane_rows = _column(parent, 5)
	for field: String in MEMBRANE_FIELDS:
		_build_numeric(_membrane_rows, ITEM, field, PART_FIELDS[field])
	_geometry = _label(parent, "", DuelVisuals.MUTED)
	_geometry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_share_badge = _badge(parent, "", DuelVisuals.TIE.lightened(0.30))
	_button(parent, "微调此共享材质", _open_part_material)


func _build_material(parent: VBoxContainer) -> void:
	_material_badge = _badge(parent, "", DuelVisuals.TIE.lightened(0.30))
	_material_picker = _picker(parent, "共享材质", select_material, true)
	for field: String in MATERIAL_FIELDS:
		_build_numeric(parent, MATERIAL, field, MATERIAL_FIELDS[field])


func _build_track(parent: VBoxContainer) -> void:
	_track_badge = _badge(parent, "! 静态赛道表面 · 影响全部 13 件物品与样例", DuelVisuals.UPSET.lightened(0.32))
	_surface_picker = _picker(parent, "静态表面", select_track_surface)
	var surfaces: Dictionary[String, String] = { }
	for id: String in SURFACE_LABELS:
		surfaces[id] = "%s · %s" % [id, SURFACE_LABELS[id]]
	_fill_picker(_surface_picker, surfaces, _surface_id)
	for field: String in TRACK_FIELDS:
		_build_numeric(parent, TRACK, field, TRACK_FIELDS[field])


func _build_actions() -> void:
	_content.add_child(HSeparator.new())
	var options := HBoxContainer.new()
	_content.add_child(options)
	_auto = CheckBox.new()
	_auto.text = "松手自动重放"
	_auto.button_pressed = true
	options.add_child(_auto)
	_note = _line_input(options, "调参说明（供固化记录）")
	var primary := HBoxContainer.new()
	_content.add_child(primary)
	var save := _button(
		primary,
		"保存草稿",
		func() -> void:
			save_requested.emit(_note.text),
	)
	save.add_theme_color_override("font_color", DuelVisuals.SKY)
	save.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var export := _button(
		primary,
		"导出补丁",
		func() -> void:
			export_requested.emit(_note.text),
	)
	export.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_patch_actions.append_array([save, export])
	var history := HBoxContainer.new()
	_content.add_child(history)
	_patch_actions.append(_button(history, "撤销", undo_requested.emit))
	_patch_actions.append(_button(history, "还原当前", reset_current))
	_patch_actions.append(_button(history, "全部恢复", reset_all_requested.emit))
	for button: Node in history.get_children():
		(button as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status = _label(_content, "", DuelVisuals.MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fingerprints = _label(_content, "", DuelVisuals.MUTED)
	_fingerprints.add_theme_font_size_override("font_size", 12)


func _build_numeric(parent: VBoxContainer, tab: String, field: String, rule: Array) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 34
	parent.add_child(row)
	var caption := _column(row, 0)
	caption.custom_minimum_size.x = 105
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_label(caption, rule[0], Color.WHITE)
	var dirty := _label(caption, "", DuelVisuals.TIE.lightened(0.30))
	dirty.add_theme_font_size_override("font_size", 11)
	dirty.hide()
	var slider := HSlider.new()
	slider.min_value = rule[1]
	slider.max_value = rule[2]
	slider.step = rule[3]
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.tooltip_text = rule[0]
	row.add_child(slider)
	var number := SpinBox.new()
	number.min_value = rule[1]
	number.max_value = rule[2]
	number.step = rule[3]
	number.custom_minimum_size.x = 78
	number.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	number.get_line_edit().alignment = HORIZONTAL_ALIGNMENT_RIGHT
	number.tooltip_text = rule[0]
	row.add_child(number)
	var reset := _button(row, "", _reset_field.bind(tab, field))
	reset.icon = _reset_icon
	reset.custom_minimum_size.x = 24
	reset.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reset.tooltip_text = "还原" + str(rule[0])
	_rows[tab][field] = { "slider": slider, "number": number, "reset": reset, "dirty": dirty }
	slider.value_changed.connect(
		func(value: float) -> void:
			_set_value(tab, field, value, true)
			if not _dragging:
				_commit_slider_edit.call_deferred(),
	)
	slider.drag_started.connect(
		func() -> void:
			_dragging = true,
	)
	slider.drag_ended.connect(_on_drag_ended)
	number.value_changed.connect(
		func(value: float) -> void:
			_set_value(tab, field, value, false),
	)


func _refresh() -> void:
	if not is_node_ready() or _part_id.is_empty():
		return
	var is_proto := DuelConstraintPrototypes.is_prototype(_item_id)
	var item_locked := _read_only or is_proto
	var part := _entry(ITEM, _draft)
	var part_material := str(part.material_id)
	var part_labels: Dictionary[String, String] = { }
	if is_proto:
		for pid: String in _item_part_ids(_item_id):
			part_labels[pid] = "%s · %s" % [pid, "主件" if pid == "part_a" else "动件"]
	else:
		var item: Dictionary = _draft.items[_item_id]
		for id: String in item.parts:
			var title := str(item.parts[id].get("label", id))
			part_labels[id] = "主体" if item.parts.size() == 1 else "%s · %s" % [id, title]
	_fill_picker(_part_picker, part_labels, _part_id)
	var materials: Dictionary[String, String] = { }
	for id: String in DuelPhysicsCatalog.material_ids(true, _draft):
		materials[id] = str(_draft.materials[id].get("label", id))
	if not materials.has(_material_id):
		_material_id = part_material
	_fill_picker(_part_material, materials, part_material)
	_fill_picker(_material_picker, materials, _material_id)
	_select_option(_surface_picker, _surface_id)
	if is_proto:
		var proto_item := DuelItems.get_item(_item_id)
		var proto_spec := DuelAssembly.spec_for(proto_item, _draft)
		var kinds := PackedStringArray()
		for c: DuelConstraintSpec in proto_spec.constraints:
			kinds.append(c.kind)
		_item_badge.text = "约束原型：%s（%s）" % [proto_item.display_name, "+".join(kinds)]
	else:
		var item_dict: Dictionary = _draft.items[_item_id]
		_item_badge.text = "仅影响：%s · %s" % [
			item_dict.get("label", _item_id),
			"主体" if item_dict.parts.size() == 1 else part.get("label", _part_id),
		]
	_share_badge.text = _shared_text(part_material)
	_material_badge.text = _shared_text(_material_id)
	_membrane.set_pressed_no_signal(part.has("membrane"))
	_membrane.disabled = item_locked
	_membrane_rows.visible = part.has("membrane")
	_part_material.disabled = item_locked
	_note.editable = not _read_only
	_auto.disabled = _read_only
	for button: Button in _patch_actions + _add_material_buttons:
		button.disabled = _read_only
	if not _add_material_buttons.is_empty():
		_add_material_buttons[0].disabled = item_locked
	for tab: String in _rows:
		var current := _entry(tab, _draft)
		var previous := _entry(tab, _saved)
		for field: String in _rows[tab]:
			_refresh_numeric(
				tab,
				field,
				current,
				previous,
				item_locked if tab == ITEM else _read_only,
			)
	_refresh_geometry()
	var material_id := _material_id if _tab == MATERIAL else part_material
	_fingerprints.text = "物:%s  材:%s  环:%s" % [
		DuelPhysicsCatalog.item_fingerprint(_item_id, _draft).left(8),
		DuelPhysicsCatalog.material_fingerprint(material_id, _draft).left(8),
		DuelPhysicsCatalog.env_fingerprint(_draft).left(8),
	]


func _refresh_numeric(
	tab: String,
	field: String,
	current: Dictionary,
	previous: Dictionary,
	locked: bool = false,
) -> void:
	var row: Dictionary = _rows[tab][field]
	var value: Variant = _field_value(current, field)
	var before: Variant = _field_value(previous, field)
	if value != null:
		row.slider.set_value_no_signal(float(value))
		row.number.set_value_no_signal(float(value))
	var dirty: bool = value != before and value != null
	row.dirty.text = ("固化 %.3f" % float(before) if before != null else "新增") if dirty else ""
	row.dirty.visible = dirty
	row.reset.disabled = locked or not dirty or before == null
	row.slider.editable = not locked
	row.number.editable = not locked


func _refresh_geometry() -> void:
	var assembly := DuelAssembly.spec_for(DuelItems.get_item(_item_id), _draft)
	for part: DuelAssembly.PartSpec in assembly.parts:
		if part.id == _part_id:
			_geometry.text = "尺寸 %s mm · 碰撞体 %d\n重心 %s mm" % [
				_mm(part.geometry.bounds.size),
				part.colliders.size(),
				_mm(part.center_of_mass),
			]
			return
	_geometry.text = ""


func _set_value(tab: String, field: String, value: float, dragging: bool) -> void:
	if (
		_read_only or (tab == ITEM and DuelConstraintPrototypes.is_prototype(_item_id))
		or not is_finite(value) or not _rows[tab].has(field)
	):
		return
	var entry := _entry(tab, _draft)
	if (
		_field_value(entry, field) == null
		or is_equal_approx(float(_field_value(entry, field)), value)
	):
		return
	if field in MEMBRANE_FIELDS:
		entry.membrane[field] = value
	else:
		entry[field] = value
	if dragging:
		_drag_changed = true
		_refresh_numeric(tab, field, entry, _entry(tab, _saved))
	else:
		_emit_change()


func _on_drag_ended(_changed: bool) -> void:
	_dragging = false
	_commit_slider_edit()


func _commit_slider_edit() -> void:
	if _drag_changed and not _dragging:
		_drag_changed = false
		_emit_change()


func _toggle_membrane(enabled: bool) -> void:
	if DuelConstraintPrototypes.is_prototype(_item_id):
		return
	var part := _entry(ITEM, _draft)
	if enabled:
		var previous := _entry(ITEM, _saved)
		var membrane: Dictionary = previous.get("membrane", MEMBRANE_DEFAULT)
		part.membrane = membrane.duplicate()
	else:
		part.erase("membrane")
	_emit_change()


func _reset_field(tab: String, field: String) -> void:
	var value: Variant = _field_value(_entry(tab, _saved), field)
	if value != null:
		_set_value(tab, field, float(value), false)


func _item_part_ids(item_id: String) -> Array[String]:
	if DuelConstraintPrototypes.is_prototype(item_id):
		var result: Array[String] = []
		var spec := DuelConstraintPrototypes.build_assembly(item_id, _draft)
		for part: DuelAssembly.PartSpec in spec.parts:
			result.append(part.id)
		return result
	return DuelPhysicsCatalog.item_part_ids(item_id, _draft)


func _entry(tab: String, snapshot: Dictionary) -> Dictionary:
	match tab:
		ITEM:
			if DuelConstraintPrototypes.is_prototype(_item_id):
				var spec := DuelConstraintPrototypes.build_assembly(_item_id, snapshot)
				var part := spec.part_by_id(_part_id)
				if part == null and not spec.parts.is_empty():
					part = spec.parts[0]
				if part == null:
					return { }
				return {
					"label": "主件" if part.id == "part_a" else "动件",
					"material_id": part.material_id,
					"mass": part.explicit_mass,
					"gravity_scale": part.gravity_scale,
					"air_drag_x": part.air_drag.x,
					"air_drag_y": part.air_drag.y,
				}
			return snapshot.items[_item_id].parts.get(_part_id, { })
		MATERIAL:
			return snapshot.materials.get(_material_id, { })
	return snapshot.track_surfaces.get(_surface_id, { })


func _field_value(entry: Dictionary, field: String) -> Variant:
	if field in MEMBRANE_FIELDS:
		var membrane: Dictionary = entry.get("membrane", { })
		return membrane.get(field)
	return entry.get(field)


func _emit_change() -> void:
	_refresh()
	draft_changed.emit(current_draft(), _auto.button_pressed)


func _shared_text(id: String) -> String:
	var names := PackedStringArray()
	for reference: Dictionary in DuelPhysicsCatalog.items_using_material(id, _draft):
		var title := str(reference.item_label)
		if DuelPhysicsCatalog.item_part_ids(reference.item_id, _draft).size() > 1:
			title += "·" + str(reference.part_label)
		names.append(title)
	return "! 共享材质 %s · 同时影响：%s (%d)" % [
		_draft.materials[id].get("label", id),
		"、".join(names) if not names.is_empty() else "无引用",
		names.size(),
	]


func _open_part_material() -> void:
	select_material(str(_entry(ITEM, _draft).material_id))
	set_tab(MATERIAL)


func _show_new_material() -> void:
	_new_id.clear()
	_new_label.clear()
	_new_form.show()
	_new_id.grab_focus()
	var scroller := _new_form.get_parent().get_parent() as ScrollContainer
	scroller.ensure_control_visible.call_deferred(_new_form)


func _submit_material() -> void:
	if create_material(_new_id.text, _new_label.text):
		_new_form.hide()
		set_status("已新建共享材质")
	else:
		set_status("请填写唯一的材质 ID（英文字母、数字或下划线）和名称")


func _toggle_panel() -> void:
	_collapsed = not _collapsed
	_content.visible = not _collapsed
	_fold.text = "展开调参" if _collapsed else "收起调参"
	_root.custom_minimum_size.x = 0.0 if _collapsed else WIDTH - 24.0
	var margin: Vector2 = get_combined_minimum_size()
	offset_left = offset_right - (margin.x if _collapsed else WIDTH)
	offset_bottom = offset_top + margin.y if _collapsed else -12
	anchor_bottom = 0.0 if _collapsed else 1.0


func _picker(
	parent: VBoxContainer,
	title: String,
	action: Callable,
	add_material: bool = false,
) -> OptionButton:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var picker := OptionButton.new()
	picker.tooltip_text = title
	picker.fit_to_longest_item = false
	picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.item_selected.connect(
		func(index: int) -> void:
			action.call(str(picker.get_item_metadata(index))),
	)
	row.add_child(picker)
	if add_material:
		_add_material_buttons.append(_button(row, "+ 新建材质", _show_new_material))
	return picker


func _fill_picker(
	picker: OptionButton,
	labels: Dictionary[String, String],
	selected: String,
) -> void:
	picker.clear()
	for key: String in labels:
		picker.add_item(labels[key])
		picker.set_item_metadata(picker.item_count - 1, key)
	_select_option(picker, selected)


func _select_option(picker: OptionButton, selected: String) -> void:
	for index: int in picker.item_count:
		if picker.get_item_metadata(index) == selected:
			picker.select(index)
			return


func _badge(parent: Control, caption: String, tint: Color) -> Label:
	var badge := _label(parent, caption, tint)
	badge.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color(tint, 0.08)
	surface.border_color = Color(tint, 0.32)
	surface.set_border_width_all(1)
	surface.set_corner_radius_all(4)
	surface.content_margin_left = 8
	surface.content_margin_right = 8
	surface.content_margin_top = 5
	surface.content_margin_bottom = 5
	badge.add_theme_stylebox_override("normal", surface)
	return badge


func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 26
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _label(parent: Control, caption: String, tint: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _column(parent: Control, spacing: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", spacing)
	parent.add_child(column)
	return column


func _mm(value: Vector3) -> String:
	return "%.0f / %.0f / %.0f" % [value.x * 1000.0, value.y * 1000.0, value.z * 1000.0]
