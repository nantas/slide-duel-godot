extends Control

const DESIGN_SIZE := Vector2i(1280, 720)

var _managed := false
var _capture_dir: String = ""
var _run_id: String = ""
var _seed_value: int = 1
var _auto_mode: bool = false
var _simulate_failure: bool = false
var _step_count: int = 0
var _inputs: Array[Dictionary] = []
var _screenshots: Array[String] = []
var _screenshot_hashes: Dictionary = { }
var _saved_on_exit: bool = false

@onready var _info_label: Label = $Panel/Layout/InfoLabel
@onready var _step_button: Button = $Panel/Layout/Buttons/StepButton
@onready var _reset_button: Button = $Panel/Layout/Buttons/ResetButton


func _ready() -> void:
	theme = Theme.new()
	theme.default_font = DuelVisuals.ui_font()
	if not _managed:
		_configure_window()
		_parse_user_args()
	seed(_seed_value)
	_step_button.pressed.connect(_on_step_pressed)
	_reset_button.pressed.connect(_on_reset_pressed)
	_update_info_label()

	if _auto_mode:
		call_deferred(&"_run_automated_sequence")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_accept") and not event.is_echo():
		_advance_step("ui_accept")
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode == KEY_F12:
			if not _capture_dir.is_empty():
				_capture_screenshot("screenshot_%02d.png" % (_screenshots.size() + 1))
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not _saved_on_exit and not _capture_dir.is_empty():
		_saved_on_exit = true
		if _screenshots.is_empty():
			_capture_screenshot("screenshot_01.png")
		_write_run_manifest("passed")


func configure(params: Dictionary) -> void:
	_managed = true
	_seed_value = int(params.get("seed", 1))


func _configure_window() -> void:
	var window := get_window()
	window.content_scale_size = DESIGN_SIZE
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	if not OS.has_feature("web"):
		window.size = DESIGN_SIZE


func _parse_user_args() -> void:
	var args := OS.get_cmdline_user_args()
	var index := 0
	while index < args.size():
		var arg := args[index]
		if arg == "--capture-dir" and index + 1 < args.size():
			_capture_dir = args[index + 1]
			index += 2
		elif arg == "--run-id" and index + 1 < args.size():
			_run_id = args[index + 1]
			index += 2
		elif arg == "--seed" and index + 1 < args.size():
			_seed_value = int(args[index + 1])
			index += 2
		elif arg == "--auto":
			_auto_mode = true
			index += 1
		elif arg == "--simulate-failure":
			_simulate_failure = true
			index += 1
		else:
			index += 1


func _on_step_pressed() -> void:
	_advance_step("button_step")


func _on_reset_pressed() -> void:
	_step_count = 0
	_inputs.append({ "action": "button_reset", "step": _step_count })
	_update_info_label()


func _advance_step(action_name: String) -> void:
	_step_count += 1
	_inputs.append({ "action": action_name, "step": _step_count })
	_update_info_label()


func _update_info_label() -> void:
	var mode_text := "auto" if _auto_mode else "interactive"
	_info_label.text = (
		"模式: %s | Seed: %d | Step: %d | 视口: %dx%d"
		% [mode_text, _seed_value, _step_count, DESIGN_SIZE.x, DESIGN_SIZE.y]
	)


func _run_automated_sequence() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

	if _simulate_failure:
		_inputs.append({ "action": "simulate_failure", "step": _step_count })
		_write_run_manifest("failed")
		push_error("Playtest smoke 模拟失败（--simulate-failure）。")
		get_tree().quit(1)
		return

	_advance_step("auto_step_1")
	await get_tree().process_frame
	_advance_step("auto_step_2")
	await get_tree().process_frame

	var captured := _capture_screenshot("screenshot_01.png")
	if not captured:
		_write_run_manifest("failed")
		push_error("无法保存 Playtest 截图。")
		get_tree().quit(1)
		return

	_saved_on_exit = true
	_write_run_manifest("passed")
	get_tree().quit(0)


func _capture_screenshot(filename: String) -> bool:
	if _capture_dir.is_empty():
		return false
	var texture := get_viewport().get_texture()
	if texture == null:
		return false
	var image := texture.get_image()
	if image == null or image.is_empty():
		return false
	var target_path := _capture_dir.path_join(filename)
	var err := image.save_png(target_path)
	if err != OK:
		return false
	var file_hash := FileAccess.get_sha256(target_path)
	if file_hash.is_empty():
		return false
	_screenshots.append(filename)
	_screenshot_hashes[filename] = file_hash
	return true


func _write_run_manifest(run_status: String) -> void:
	if _capture_dir.is_empty():
		return
	var payload := {
		"run_id": _run_id,
		"scene": "smoke",
		"seed": _seed_value,
		"mode": "auto" if _auto_mode else "interactive",
		"viewport": [DESIGN_SIZE.x, DESIGN_SIZE.y],
		"godot_version": Engine.get_version_info().get("string", ""),
		"step_count": _step_count,
		"inputs": _inputs,
		"screenshots": _screenshots,
		"screenshot_hashes": _screenshot_hashes,
		"status": run_status,
	}
	var file := FileAccess.open(_capture_dir.path_join("godot_run.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(payload, "\t") + "\n")
		file.close()
