class_name PreviewShell
extends Control

var active_case_id := ""
var active_case: Node
var _params := { }
var _toggle: Button
var _menu: PanelContainer
var _title: Label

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


func open_query(query: String) -> void:
	var params := PreviewCatalog.parse_query_string(query)
	var id := str(params.get("case", ""))
	params.erase("case")
	launch(id, params)


func launch(id: String, params: Dictionary = { }) -> void:
	if active_case != null:
		remove_child(active_case)
		active_case.queue_free()
		active_case = null
	var entry := PreviewCatalog.find_case(id)
	active_case_id = entry.get("id", "")
	_params = params.duplicate()
	_hub.visible = entry.is_empty()
	_bar.visible = not _hub.visible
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
		_position_navigation(entry.viewport_profile == "landscape_1280x720")
		_title.text = entry.title
		if id == "physics_lab":
			_title.text += "\n预设：" + str(
				PreviewCatalog.PRESETS.get(params.get("preset", "catalog"), "目录组合")
			)
		var scene := load(entry.scene_path) as PackedScene
		active_case = scene.instantiate()
		var config: Dictionary = entry.params
		config.merge(params, true)
		config.tall = entry.viewport_profile == "portrait_390x844"
		active_case.call("configure", config)
		add_child(active_case)
	if OS.has_feature("web"):
		var query := PreviewCatalog.build_query_string(active_case_id, _params)
		JavaScriptBridge.eval(
			"history.replaceState(null, '', location.pathname + %s + location.hash)"
			% JSON.stringify(query)
		)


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
			for key: String in PreviewCatalog.PRESETS:
				_button(
					chips,
					PreviewCatalog.PRESETS[key],
					launch.bind("physics_lab", { "preset": key }),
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
			_menu.visible = not _menu.visible,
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
