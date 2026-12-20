class_name PreviewShell
extends Control

var active_case_id := ""
var active_case: Node
var _params := { }
var _toggle: Button
var _menu: PanelContainer
var _title: Label
var _draft_hint: Label
var _clear_draft: Button

@onready var _hub: ScrollContainer = $Hub
@onready var _catalog: VBoxContainer = $Hub/Catalog
@onready var _bar: VBoxContainer = $Navigation/Bar


func _ready() -> void:
	_hub.theme = Theme.new()
	_hub.theme.default_font = DuelVisuals.ui_font()
	_bar.theme = _hub.theme
	_build_catalog()
	_build_navigation()
	var query := ""
	if OS.has_feature("web"):
		query = str(JavaScriptBridge.eval("window.location.search"))
	else:
		for arg: String in OS.get_cmdline_user_args():
			if arg.begins_with("--") and "=" in arg:
				query += "&" + arg.trim_prefix("--")
	open_query(query)


# 调试入口不遮挡正式对局的比分和触控。浏览器也可直接打开 ?case=hub。
func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_F1 and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		if active_case_id == "duel_main":
			_bar.visible = not _bar.visible
			_menu.visible = _bar.visible


func open_query(query: String) -> void:
	var params := PreviewCatalog.parse_query_string(query)
	var id := str(params.get("case", "duel_main"))
	params.erase("case")
	launch(id, params)


func launch(id: String, params: Dictionary = { }) -> void:
	if active_case != null:
		remove_child(active_case)
		active_case.queue_free()
		active_case = null
	_sync_draft()
	var entry := PreviewCatalog.find_case(id)
	active_case_id = entry.get("id", "")
	_params = params.duplicate()
	_hub.visible = entry.is_empty()
	_bar.visible = not _hub.visible and id != "duel_main"
	_menu.hide()
	$Backdrop.visible = _hub.visible
	var window := get_window()
	if _hub.visible:
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		window.content_scale_size = Vector2i(1280, 720)
		_params.clear()
	else:
		window.content_scale_size = PreviewCatalog.PROFILES[entry.viewport_profile]
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		_position_navigation(id != "physics_lab" and entry.viewport_profile == "landscape_1280x720")
		_title.text = entry.title
		_title.autowrap_mode = TextServer.AUTOWRAP_OFF
		_title.custom_minimum_size.x = 0
		if id == "physics_lab":
			var queue := PreviewCatalog.review_items(str(params.get("review", "")))
			var direct_item := str(params.get("item", ""))
			if not queue.is_empty():
				var names := PackedStringArray()
				for item_id: String in queue:
					names.append(DuelItems.get_item(item_id).display_name)
				_title.text += "\n审阅队列（%d 件）· %s" % [queue.size(), "、".join(names)]
				_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				_title.custom_minimum_size.x = 240
			elif DuelItems.can_simulate(direct_item):
				_title.text += "\n单物体验证 · " + DuelItems.get_item(direct_item).display_name
			elif str(params.get("mode", "")) == "single":
				_title.text += "\n单物体验证"
			else:
				_title.text += "\n" + str(
					PreviewCatalog.PRESETS.get(params.get("preset", "catalog"), "目录组合")
				)
		var scene := PreviewCatalog.instantiate_case(entry)
		active_case = scene
		var config: Dictionary = entry.params
		config.merge(params, true)
		config.tall = entry.viewport_profile == "portrait_390x844"
		active_case.call("configure", config)
		add_child(active_case)
	if OS.has_feature("web"):
		var query := PreviewCatalog.build_query_string(
			"hub" if _hub.visible else active_case_id,
			_params,
		)
		JavaScriptBridge.eval(
			"history.replaceState(null, '', location.pathname + %s + location.hash)"
			% JSON.stringify(query)
		)


func is_draft_hint_visible() -> bool:
	return _draft_hint.visible


func show_tuning_draft(active: bool) -> void:
	_show_draft_controls(active)


func clear_tuning_draft() -> void:
	_clear_active_draft()


func _build_catalog() -> void:
	var heading := Label.new()
	heading.text = "重力对决  /  测试入口"
	heading.add_theme_font_size_override("font_size", 26)
	_catalog.add_child(heading)
	var version := Label.new()
	version.text = "Godot %s  ·  %s" % [Engine.get_version_info().string, OS.get_name()]
	version.modulate = Color("a8b9d2")
	_catalog.add_child(version)
	var groups := PreviewCatalog.groups()
	for group: String in groups:
		var label := Label.new()
		label.text = groups[group]
		label.modulate = Color("70e4cf")
		label.add_theme_font_size_override("font_size", 20)
		_catalog.add_child(label)
		var cards := HFlowContainer.new()
		_catalog.add_child(cards)
		for entry: Dictionary in PreviewCatalog.all_cases():
			if entry.group != group:
				continue
			var card := _button(
				cards,
				entry.title + "\n" + entry.description,
				launch.bind(entry.id),
			)
			card.name = entry.id
			card.alignment = HORIZONTAL_ALIGNMENT_LEFT
			card.custom_minimum_size = Vector2(300, 78)
			card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if group == "physics":
			var chips := HFlowContainer.new()
			_catalog.add_child(chips)
			_button(chips, "单物体验证", launch.bind("physics_lab", { "mode": "single" }))
			for key: String in PreviewCatalog.PRESETS:
				_button(
					chips,
					PreviewCatalog.PRESETS[key],
					launch.bind("physics_lab", { "preset": key }),
				)
			var proto_heading := Label.new()
			proto_heading.text = "13 类机械约束单物体验证原型"
			proto_heading.modulate = Color("a8b9d2")
			proto_heading.add_theme_font_size_override("font_size", 15)
			_catalog.add_child(proto_heading)
			var proto_chips := HFlowContainer.new()
			_catalog.add_child(proto_chips)
			for proto_id: String in DuelItems.PROTOTYPE_IDS:
				_button(
					proto_chips,
					DuelConstraintPrototypes.short_label(proto_id),
					launch.bind("physics_lab", { "mode": "single", "item": proto_id }),
				)
		elif group == "showcase":
			_button(_catalog, "热狗快测", launch.bind("duel_showcase", { "sample_mode": "hotdog" }))


func _build_navigation() -> void:
	_menu = PanelContainer.new()
	_title = Label.new()
	_toggle = _button(
		_bar,
		"入口",
		func() -> void:
			_menu.visible = not _menu.visible
			if _menu.visible:
				_show_draft_controls(not PhysicsLabIO.load_browser_draft().is_empty()),
	)
	_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_bar.add_child(_menu)
	var column := VBoxContainer.new()
	_menu.add_child(column)
	column.add_child(_title)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	_button(actions, "返回入口", launch.bind(""))
	_button(
		actions,
		"重置用例",
		func() -> void:
			launch(active_case_id, _params),
	)
	_draft_hint = Label.new()
	_draft_hint.text = "候选调参草稿生效中"
	_draft_hint.modulate = DuelVisuals.TIE.lightened(0.30)
	column.add_child(_draft_hint)
	_clear_draft = _button(column, "清除草稿", _clear_active_draft)


func _sync_draft() -> void:
	var draft := PhysicsLabIO.load_browser_draft()
	if draft.is_empty():
		DuelPhysicsCatalog.clear_draft()
	else:
		DuelPhysicsCatalog.set_draft(draft)
	_show_draft_controls(not draft.is_empty())


func _show_draft_controls(active: bool) -> void:
	_draft_hint.visible = active
	_clear_draft.visible = active


func _clear_active_draft() -> void:
	PhysicsLabIO.clear_browser_draft()
	launch(active_case_id, _params)


func _position_navigation(top_right: bool) -> void:
	if top_right:
		_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_bar.offset_right = -8.0
		_bar.offset_top = 8.0
		_toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
	else:
		_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		_bar.grow_horizontal = Control.GROW_DIRECTION_END
		_bar.offset_left = 4.0
		_bar.offset_top = 4.0
		_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(44, 44)
	button.pressed.connect(action)
	parent.add_child(button)
	return button
