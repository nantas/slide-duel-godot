extends Control

const AUDIT := preload("res://playtests/items_audit.gd")
const SHEET := preload("res://playtests/items_sheet.gd")

var _managed := false
var _sheet: SHEET
var _body: Font
var _display: Font
var _audio := AudioStreamPlayer.new()
var _muted := false
var _viewport_size := Vector2i(360, 640)
var _target: String
var _args := OS.get_cmdline_user_args()
var _inputs: Array[Dictionary] = []
var _screens: Array[String] = []
var _hashes := { }


func _ready() -> void:
	theme = Theme.new()
	theme.default_font = DuelVisuals.ui_font()
	add_child(_audio)
	_target = _argument("--capture-dir")
	if "--tall" in _args:
		_viewport_size = Vector2i(390, 844)
	if not _managed:
		var window := get_window()
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		window.content_scale_size = _viewport_size
		if not OS.has_feature("web"):
			window.size = _viewport_size
			window.move_to_center()
	var issue := ""
	if OS.has_feature("web"):
		print("网页版仅展示已导入的资源，不校验原始文件。")
	else:
		issue = AUDIT.verify()
	if not issue.is_empty():
		push_error(issue + "。先运行 python3 -B scripts/restore_duel.py sync 和 just import。")
		get_tree().quit(1)
		return
	_body = DuelVisuals.font("rubik", 600)
	_display = DuelVisuals.font("fredoka", 700)
	if _body == null or _display == null:
		push_error("无法读取 Rubik 或 Fredoka 字体。")
		get_tree().quit(1)
		return

	print("Latin 字形 A、0 直读通过，%s / %s" % [_body.get_font_name(), _display.get_font_name()])
	_show(0)
	if "--auto" in _args:
		_automate.call_deferred()


func _input(event: InputEvent) -> void:
	if (
		not is_instance_valid(_sheet) or not event is InputEventKey
		or not event.pressed or event.echo
	):
		return
	match event.keycode:
		KEY_LEFT:
			_show(posmod(_sheet.page - 1, SHEET.PAGES))
		KEY_RIGHT:
			_show((_sheet.page + 1) % SHEET.PAGES)
		KEY_M:
			_mute()
		KEY_F12:
			_capture()
		_:
			return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if (
		what == NOTIFICATION_WM_CLOSE_REQUEST
		and not _target.is_empty() and is_instance_valid(_sheet)
	):
		if _screens.is_empty():
			_capture()
		_write_run()


func configure(params: Dictionary) -> void:
	_managed = true
	_args.clear()
	if str(params.get("tall", false)) in ["true", "1"]:
		_args.append("--tall")


func _argument(key: String) -> String:
	var index := _args.find(key)
	return _args[index + 1] if index >= 0 and index < _args.size() - 1 else ""


func _show(page: int) -> void:
	if is_instance_valid(_sheet):
		remove_child(_sheet)
		_sheet.queue_free()
	_audio.stop()
	_sheet = SHEET.new()
	_sheet.size = Vector2(_viewport_size)
	_sheet.body = _body
	_sheet.display = _display
	_sheet.muted = _muted
	_sheet.navigate.connect(_show, CONNECT_DEFERRED)
	_sheet.listen.connect(_listen)
	_sheet.mute_changed.connect(_mute)
	_sheet.inspected.connect(
		func(enabled: bool) -> void:
			_inputs.append({ "action": "inspect", "page": page, "enabled": enabled }),
	)
	_sheet.pose_selected.connect(
		func(key: String) -> void:
			_inputs.append({ "action": "pose", "id": key }),
	)
	add_child(_sheet)
	_sheet.present(page)
	_inputs.append({ "action": "show", "page": page })


func _listen(key: String, kind: String) -> void:
	_inputs.append({ "action": kind, "id": key, "muted": _muted })
	if _muted:
		return
	match kind:
		"music":
			_audio.stream = load(DuelVisuals.music_path(key))
		"cue":
			_audio.stream = DuelSounds.cue(key)
		_:
			_audio.stream = DuelSounds.impact(key, kind == "slide")
	_audio.play()


func _mute() -> void:
	_muted = not _muted
	_inputs.append({ "action": "mute", "enabled": _muted })
	_audio.stop()
	_sheet.set_muted(_muted)


func _automate() -> void:
	for index: int in SHEET.PAGES:
		if index > 0:
			_show(index)
		if not await _record_frame():
			get_tree().quit(1)
			return
		if index >= SHEET.FIRST_ITEM and index < SHEET.SOUNDBOARD:
			_sheet.toggle_structure()
			if not await _record_frame():
				get_tree().quit(1)
				return
			# 从基准裸放切到第 4 个实战姿态，检查旋转后的碰撞轮廓与质心。
			for step: int in 5:
				_sheet.advance_pose()
			if not await _record_frame():
				get_tree().quit(1)
				return
	get_tree().quit(0 if _write_run() else 1)


func _record_frame() -> bool:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var hit_areas: Array[Rect2] = []
	var has_mute := false
	for button: Button in _sheet.find_children("*", "Button", false, false):
		has_mute = has_mute or button.tooltip_text == "切换静音"
		var rect := button.get_global_rect()
		if (
			rect.size.x < 44 or rect.size.y < 44
			or not Rect2(Vector2.ZERO, _sheet.size).encloses(rect)
		):
			push_error("热区越界或小于 44 像素 %s %s" % [button.text, rect])
			return false
		for other: Rect2 in hit_areas:
			if other.intersects(rect):
				push_error("按钮热区重叠 %s %s" % [button.text, rect])
				return false
		hit_areas.append(rect)
	if _sheet.page in [0, 2, 3, 4, 5, 6, 7, 8] and not has_mute:
		push_error("第 %d 页缺少静音按钮" % (_sheet.page + 1))
		return false
	for label: Label in _sheet.find_children("*", "Label", false, false):
		var font := label.get_theme_font("font")
		var px := label.get_theme_font_size("font_size")
		if font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > label.size.x:
			push_error("文字超出可用宽度 %s" % label.text)
			return false
	return _capture()


func _capture() -> bool:
	if _target.is_empty():
		return false
	var name_on_disk := "%02d_page_%02d.png" % [_screens.size() + 1, _sheet.page]
	var path := _target.path_join(name_on_disk)
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty() or image.save_png(path) != OK:
		push_error("保存失败 " + path)
		return false
	_screens.append(name_on_disk)
	_hashes[name_on_disk] = FileAccess.get_sha256(path)
	return true


func _write_run() -> bool:
	var payload := {
		"run_id": _argument("--run-id"),
		"scene": "items",
		"seed": int(_argument("--seed")),
		"mode": "auto" if "--auto" in _args else "interactive",
		"viewport": [_viewport_size.x, _viewport_size.y],
		"godot_version": Engine.get_version_info().string,
		"step_count": _inputs.size(),
		"inputs": _inputs,
		"screenshots": _screens,
		"screenshot_hashes": _hashes,
		"status": "passed",
	}
	var file := FileAccess.open(_target.path_join("godot_run.json"), FileAccess.WRITE)
	if not file:
		return false
	file.store_string(JSON.stringify(payload, "\t") + "\n")
	file.close()
	return true
