class_name DuelPosePicker
extends Control

signal preset_selected(preset_id: String)
signal expanded_changed(expanded: bool)
signal outside_pressed(event: InputEvent)

const UI := preload("res://systems/presentation/duel_visuals.gd")
const SKIN := preload("res://systems/presentation/duel_hud_skin.gd")
const BUTTON_SIZE := Vector2(48.0, 48.0)
const STRIP_GAP := 8.0
const STRIP_PAD := 6.0
const MIN_OPTION_SIZE := 48.0
const OPTION_HEIGHT := 64.0
const THUMB_SIZE := 96
const THUMB_PITCH_DEG := 24.0

var _attempt := -1
var _item_id := ""
var _view := DuelPosePresets.View.TABLETOP
var _active_preset := "default"
var _available := false
var _expanded := false
var _anchor := Rect2(Vector2.ZERO, BUTTON_SIZE)
var _safe := Rect2(Vector2.ZERO, Vector2(360, 640))
var _model_factory: Callable

var _backdrop := Control.new()
var _strip := Panel.new()
var _toggle := Button.new()
var _toggle_lip := Panel.new()
var _buttons: Dictionary[String, Button] = { }
var _thumbs: Dictionary[String, ThumbView] = { }
var _checks: Dictionary[String, CheckBadge] = { }

var _cache: Dictionary[String, Dictionary] = { }
var _thumb_viewport: SubViewport
var _thumb_camera: Camera3D
var _thumb_pivot: Node3D
var _thumb_model: Node3D
var _render_token := 0
var _ui_font: Font


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_ui_font = UI.ui_font(700)
	_build_ui()
	_sync_visibility()


func _exit_tree() -> void:
	_render_token += 1
	_clear_thumb_model()
	if _thumb_viewport != null:
		_thumb_viewport.queue_free()
		_thumb_viewport = null
		_thumb_camera = null
		_thumb_pivot = null


# 在 GUI 捕获指针之前处理菜单外的按下，让同一根手指可以接着拖放。
func _input(event: InputEvent) -> void:
	if not _expanded or not (event is InputEventScreenTouch or event is InputEventMouseButton):
		return
	if not event.pressed or event.canceled:
		return
	if DuelPointerDedup.pointer_id(event) == DuelPointerDedup.NONE:
		return
	if _strip.get_global_rect().has_point(event.position):
		return
	get_viewport().set_input_as_handled()
	collapse()
	outside_pressed.emit(event)


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_EXIT_TREE,
	]:
		collapse()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		collapse()


func is_available() -> bool:
	return _available


func is_expanded() -> bool:
	return _expanded


func active_preset_id() -> String:
	return _active_preset


func toggle_button() -> Button:
	return _toggle


func strip_panel() -> Panel:
	return _strip


func preset_button(preset_id: String) -> Button:
	return _buttons.get(preset_id)


func preset_buttons() -> Array[Button]:
	var result: Array[Button] = []
	for preset_id: String in DuelPosePresets.IDS:
		if _buttons.has(preset_id):
			result.append(_buttons[preset_id])
	return result


func set_attempt(attempt: int) -> void:
	if attempt != _attempt:
		_attempt = attempt
		collapse()


func set_layout(anchor: Rect2, safe: Rect2) -> void:
	_anchor = anchor
	_safe = safe
	_apply_layout()


func set_context(
	item_id: String,
	view: DuelPosePresets.View,
	current_orientation: Quaternion,
	model_factory: Callable = Callable(),
) -> void:
	var item_changed := item_id != _item_id or view != _view
	_item_id = item_id
	_view = view
	if model_factory.is_valid():
		_model_factory = model_factory
	var supported := DuelPosePresets.supports_item(item_id)
	_available = supported
	if item_changed or not supported:
		collapse()
	_refresh_labels()
	set_current_orientation(current_orientation)
	_sync_visibility()
	if supported:
		_apply_cached_thumbnails()


func set_current_orientation(orientation: Quaternion) -> void:
	if not _available:
		_active_preset = ""
		return
	_active_preset = DuelPosePresets.match_preset(_item_id, orientation, _view)
	_refresh_button_styles()


func expand() -> void:
	if not _available or _expanded:
		return
	_expanded = true
	_sync_visibility()
	_apply_layout()
	expanded_changed.emit(true)
	_ensure_thumbnails()


func collapse() -> void:
	if not _expanded:
		return
	_expanded = false
	_sync_visibility()
	expanded_changed.emit(false)


func cancel() -> void:
	collapse()


func _build_ui() -> void:
	var font := _ui_font if _ui_font != null else get_theme_default_font()

	_backdrop.name = "PoseBackdrop"
	_backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_backdrop.mouse_filter = MOUSE_FILTER_STOP
	add_child(_backdrop)

	_strip.name = "PoseStrip"
	_strip.mouse_filter = MOUSE_FILTER_STOP
	_strip.add_theme_stylebox_override("panel", SKIN.style(Color(UI.INDIGO, 0.16), 14))
	_strip.gui_input.connect(_consume_strip_input)
	add_child(_strip)

	for preset_id: String in DuelPosePresets.IDS:
		var btn := Button.new()
		btn.name = "Pose_" + preset_id
		btn.focus_mode = FOCUS_ALL
		btn.mouse_filter = MOUSE_FILTER_STOP
		btn.text = ""
		btn.pressed.connect(_on_preset_pressed.bind(preset_id))
		btn.gui_input.connect(_consume_button_drag)
		_strip.add_child(btn)

		var thumb := ThumbView.new()
		thumb.name = "Thumb"
		thumb.mouse_filter = MOUSE_FILTER_IGNORE
		btn.add_child(thumb)

		var caption := Label.new()
		caption.name = "Caption"
		caption.mouse_filter = MOUSE_FILTER_IGNORE
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		caption.add_theme_font_override("font", font)
		caption.add_theme_font_size_override("font_size", 12)
		caption.add_theme_color_override("font_outline_color", UI.INK)
		caption.add_theme_constant_override("outline_size", 3)
		caption.add_theme_color_override("font_color", Color.WHITE)
		btn.add_child(caption)

		var check := CheckBadge.new()
		check.name = "Check"
		check.mouse_filter = MOUSE_FILTER_IGNORE
		check.visible = false
		btn.add_child(check)

		_buttons[preset_id] = btn
		_thumbs[preset_id] = thumb
		_checks[preset_id] = check

	_toggle.name = "PoseToggle"
	_toggle.text = "朝向"
	_toggle.tooltip_text = "调整朝向"
	_toggle.accessibility_name = "朝向"
	_toggle.focus_mode = FOCUS_ALL
	_toggle.mouse_filter = MOUSE_FILTER_STOP
	_toggle.add_theme_font_override("font", font)
	_toggle.add_theme_font_size_override("font_size", 13)
	_toggle.pressed.connect(expand)
	_toggle.gui_input.connect(_consume_button_drag)
	_toggle_lip.mouse_filter = MOUSE_FILTER_IGNORE
	_toggle_lip.show_behind_parent = true
	_toggle_lip.add_theme_stylebox_override("panel", SKIN.style(UI.INK, 12))
	_toggle.add_child(_toggle_lip)
	add_child(_toggle)

	_refresh_labels()
	_apply_layout()
	_refresh_button_styles()


func _refresh_labels() -> void:
	if not is_node_ready():
		return
	for preset_id: String in DuelPosePresets.IDS:
		var text := DuelPosePresets.label_for(_item_id, preset_id)
		var btn := _buttons[preset_id]
		btn.tooltip_text = text
		btn.accessibility_name = text
		var caption := btn.get_node("Caption") as Label
		caption.text = text


func _apply_layout() -> void:
	if not is_node_ready():
		return
	_toggle.position = _anchor.position
	_toggle.size = BUTTON_SIZE
	_toggle_lip.position = Vector2(0.0, 4.0)
	_toggle_lip.size = BUTTON_SIZE
	var option_w := clampf(
		floorf((_safe.size.x - STRIP_PAD * 2.0 - STRIP_GAP * 4.0) / 5.0),
		MIN_OPTION_SIZE,
		60.0,
	)
	var strip_w := option_w * 5.0 + STRIP_GAP * 4.0 + STRIP_PAD * 2.0
	var strip_h := OPTION_HEIGHT + STRIP_PAD * 2.0
	var strip_x := clampf(
		_anchor.end.x - strip_w,
		_safe.position.x,
		maxf(_safe.position.x, _safe.end.x - strip_w),
	)
	var strip_y := _safe.end.y - strip_h
	_strip.position = Vector2(strip_x, strip_y)
	_strip.size = Vector2(strip_w, strip_h)
	for i: int in DuelPosePresets.IDS.size():
		var preset_id := DuelPosePresets.IDS[i]
		var btn := _buttons[preset_id]
		btn.position = Vector2(STRIP_PAD + i * (option_w + STRIP_GAP), STRIP_PAD)
		btn.custom_minimum_size = Vector2(option_w, OPTION_HEIGHT)
		btn.size = Vector2(option_w, OPTION_HEIGHT)
		var thumb := _thumbs[preset_id]
		var thumb_w := minf(option_w - 8.0, 44.0)
		thumb.position = Vector2((option_w - thumb_w) * 0.5, 4.0)
		thumb.size = Vector2(thumb_w, 40.0)
		var caption := btn.get_node("Caption") as Label
		caption.position = Vector2(0.0, 44.0)
		caption.size = Vector2(option_w, 18.0)
		var check := _checks[preset_id]
		check.position = Vector2(option_w - 16.0, 3.0)
		check.size = Vector2(13.0, 13.0)


func _sync_visibility() -> void:
	if not is_node_ready():
		return
	_toggle.visible = _available and not _expanded
	_backdrop.visible = _available and _expanded
	_strip.visible = _available and _expanded
	_refresh_button_styles()


func _refresh_button_styles() -> void:
	if not is_node_ready():
		return
	var highlighted := _active_preset != "default" and not _active_preset.is_empty()
	var toggle_border := UI.SKY if highlighted else UI.INK
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var bg := UI.NAVY
		if state == "hover":
			bg = bg.lightened(0.1)
		var face := SKIN.style(bg, 12, toggle_border, 2)
		if state == "pressed":
			face.expand_margin_top = -3
			face.expand_margin_bottom = 3
			face.content_margin_top = 6
		_toggle.add_theme_stylebox_override(state, face)
	_toggle.add_theme_stylebox_override("focus", SKIN.style(Color.TRANSPARENT, 14, UI.SKY, 2))
	for field: String in [
		"font_color",
		"font_hover_color",
		"font_pressed_color",
		"font_focus_color",
		"font_disabled_color",
	]:
		_toggle.add_theme_color_override(field, Color.WHITE)

	for preset_id: String in DuelPosePresets.IDS:
		var btn := _buttons[preset_id]
		var selected := preset_id == _active_preset
		var border := UI.SKY if selected else Color(UI.LINE, 0.64)
		var border_w := 2 if selected else 1
		var base_bg := Color(UI.BLUE, 0.50) if selected else Color(UI.INDIGO, 0.42)
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			var bg := base_bg.lightened(0.1) if state == "hover" else base_bg
			btn.add_theme_stylebox_override(state, SKIN.style(bg, 10, border, border_w))
		btn.add_theme_stylebox_override("focus", SKIN.style(Color.TRANSPARENT, 12, UI.SKY, 2))
		_checks[preset_id].visible = selected
		var caption := btn.get_node("Caption") as Label
		caption.add_theme_color_override("font_color", UI.SKY if selected else Color.WHITE)


func _on_preset_pressed(preset_id: String) -> void:
	if not _expanded or not _available:
		return
	_active_preset = preset_id
	_refresh_button_styles()
	preset_selected.emit(preset_id)


func _consume_strip_input(event: InputEvent) -> void:
	if (
		event is InputEventMouseButton or event is InputEventScreenTouch
		or event is InputEventMouseMotion or event is InputEventScreenDrag
	):
		accept_event()


func _consume_button_drag(event: InputEvent) -> void:
	if event is InputEventScreenDrag or event is InputEventMouseMotion:
		accept_event()


func _cache_key(item_id: String, view: DuelPosePresets.View) -> String:
	return "%s:%d" % [item_id, int(view)]


func _apply_cached_thumbnails() -> void:
	var key := _cache_key(_item_id, _view)
	var textures: Dictionary = _cache.get(key, { })
	for preset_id: String in DuelPosePresets.IDS:
		_thumbs[preset_id].set_texture(textures.get(preset_id) as Texture2D)


func _ensure_thumbnails() -> void:
	if not _available or not is_inside_tree():
		return
	var key := _cache_key(_item_id, _view)
	if _cache.has(key):
		_apply_cached_thumbnails()
		return
	_render_thumbnails(_item_id, _view)


func _ensure_thumb_rig() -> void:
	if _thumb_viewport != null:
		return
	_thumb_viewport = SubViewport.new()
	_thumb_viewport.name = "PoseThumbViewport"
	_thumb_viewport.size = Vector2i(THUMB_SIZE, THUMB_SIZE)
	_thumb_viewport.own_world_3d = true
	_thumb_viewport.transparent_bg = true
	_thumb_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_thumb_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e0eaff")
	env.ambient_light_energy = 1.0

	_thumb_camera = Camera3D.new()
	_thumb_camera.environment = env
	_thumb_camera.fov = 34.0
	_thumb_camera.near = 0.01
	_thumb_camera.far = 20.0
	_thumb_viewport.add_child(_thumb_camera)

	var light := DirectionalLight3D.new()
	light.basis = Basis.looking_at(Vector3(0.24, -1.0, -0.14), Vector3.UP)
	_thumb_viewport.add_child(light)

	_thumb_pivot = Node3D.new()
	_thumb_viewport.add_child(_thumb_pivot)


func _clear_thumb_model() -> void:
	if _thumb_model == null:
		return
	for part: MeshInstance3D in DuelItemModel.meshes(_thumb_model):
		part.mesh = null
	_thumb_model.free()
	_thumb_model = null


func _create_preview_model(spec: DuelItems.Item) -> Node3D:
	if _model_factory.is_valid():
		var created: Variant = _model_factory.call(spec)
		if created is Node3D:
			return created as Node3D
	var model := DuelItemModel.create(spec)
	if model != null:
		DuelVisuals.shade_model(model, spec.id)
		return model
	var fallback := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = spec.dimensions
	fallback.mesh = box
	fallback.material_override = DuelVisuals.toon_material(Color.WHITE)
	return fallback


func _render_thumbnails(item_id: String, view: DuelPosePresets.View) -> void:
	var spec := DuelItems.get_item(item_id)
	if spec == null:
		return
	_render_token += 1
	var token := _render_token
	_ensure_thumb_rig()
	_clear_thumb_model()
	var model := _create_preview_model(spec)
	_thumb_model = model
	var box := DuelItemModel.bounds(model)
	var center := box.get_center() if box.has_volume() else Vector3.ZERO
	model.position = -center
	_thumb_pivot.add_child(model)

	var radius := maxf(
		0.08,
		(box.size.length() if box.has_volume() else spec.dimensions.length()) * 0.5,
	)
	var distance := radius / tan(deg_to_rad(_thumb_camera.fov * 0.5)) * 1.18
	var pitch := deg_to_rad(14.0 if item_id == "balloon" else THUMB_PITCH_DEG)
	var cam_dir := Vector3(0.0, sin(pitch), cos(pitch))
	if view == DuelPosePresets.View.PREPARE:
		cam_dir = Vector3(0.0, sin(pitch), -cos(pitch))
	_thumb_camera.position = cam_dir * distance
	_thumb_camera.look_at(Vector3.ZERO, Vector3.UP)

	var result: Dictionary = { }
	for preset_id: String in DuelPosePresets.IDS:
		if token != _render_token or not is_inside_tree() or _thumb_viewport == null:
			return
		_thumb_pivot.basis = Basis(DuelPosePresets.orientation(item_id, preset_id, view))
		_thumb_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if token != _render_token or not is_inside_tree() or _thumb_viewport == null:
			return
		var img := _thumb_viewport.get_texture().get_image()
		if img != null and not img.is_empty():
			var bounds := img.get_used_rect()
			if not bounds.has_area():
				continue
			var tex := ImageTexture.create_from_image(img.get_region(bounds))
			result[preset_id] = tex
			if _item_id == item_id and _view == view and _thumbs.has(preset_id):
				_thumbs[preset_id].set_texture(tex)

	if _thumb_viewport != null:
		_thumb_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_clear_thumb_model()
	if result.size() == DuelPosePresets.IDS.size():
		_cache[_cache_key(item_id, view)] = result


class ThumbView extends Control:
	var _texture: Texture2D


	func set_texture(tex: Texture2D) -> void:
		if _texture == tex:
			return
		_texture = tex
		queue_redraw()


	func _draw() -> void:
		if _texture == null or size.x <= 0.0 or size.y <= 0.0:
			return
		var source := _texture.get_size()
		var fit := source * minf(size.x / source.x, size.y / source.y)
		var rect := Rect2((size - fit) * 0.5, fit)
		draw_texture_rect(_texture, rect, false)


class CheckBadge extends Control:
	func _draw() -> void:
		var center := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		draw_circle(center, r, UI.SKY, true, -1, true)
		var pts := PackedVector2Array(
			[
				center + Vector2(-r * 0.45, 0.0),
				center + Vector2(-r * 0.12, r * 0.36),
				center + Vector2(r * 0.46, -r * 0.34),
			]
		)
		draw_polyline(pts, UI.INK, 2.0, true)
