extends Control

const STAGE := preload("res://playtests/toy_studio_stage.gd")
const UI := preload("res://systems/presentation/duel_visuals.gd")
const MODES := ["转台", "合照", "选物尺寸", "试滑"]
const NAMES := {
	"piggy_bank": "小猪",
	"penguin_tumbler": "企鹅",
	"rubber_ball": "橡胶球",
	"mug": "马克杯",
	"microphone": "麦克风",
	"book": "书本",
	"stapler": "订书机",
	"balloon": "气球",
	"paper_ball": "纸团",
	"plunger": "马桶搋子",
	"soap": "肥皂",
	"sponge": "海绵",
	"poop_plush": "毛绒玩具",
	"hotdog": "热狗",
	"nunchaku": "双截棍",
}

var _buttons: Dictionary[String, Button] = { }
var _caption := Label.new()
var _title := Label.new()
var _item_name := ""
var _lighting := ""

@onready var stage: STAGE = $Stage


func _ready() -> void:
	theme = Theme.new()
	theme.default_font = UI.font("rubik", 700)
	theme.default_font_size = 15
	if _lighting in DuelOpeningControls.LIGHTS:
		var lights := OptionButton.new()
		add_child(lights)
		lights.set_anchors_preset(PRESET_CENTER_TOP)
		lights.offset_left = -59
		lights.offset_right = 91
		lights.offset_top = 4
		lights.offset_bottom = 48
		lights.focus_mode = FOCUS_NONE
		_skin(lights, true, false)
		for label: String in DuelOpeningControls.LIGHTS.values():
			lights.add_item(label)
		lights.select(DuelOpeningControls.LIGHTS.keys().find(_lighting))
		lights.item_selected.connect(
			func(index: int) -> void:
				_lighting = DuelOpeningControls.LIGHTS.keys()[index]
				stage.apply_lighting(_lighting),
		)
		_title.hide()
	_title.text = "玩具摄影棚"
	_title.add_theme_font_size_override("font_size", 21)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	DuelHudSkin.shadow(_title)
	add_child(_title)
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 14)
	_caption.add_theme_color_override("font_color", UI.MUTED)
	add_child(_caption)
	for i: int in STAGE.MODES.size():
		_button(STAGE.MODES[i], MODES[i])
	for id: String in NAMES:
		_button(id, NAMES[id])
	_button("next", "换组")
	for key: String in ["reset", "spin", "pixel", "material", "bg"]:
		_button(key, "")
	_sync_window()
	get_window().size_changed.connect(_sync_window, CONNECT_DEFERRED)
	resized.connect(_layout)
	stage.reset()
	_layout()
	_refresh()


func _process(_delta: float) -> void:
	if stage.mode == "solo":
		_buttons.spin.text = "暂停转动" if stage.spinning else "自动转动"
	elif stage.mode == "slide":
		var race := stage.arena.race
		if race.state in [DuelRace.State.EMPTY, DuelRace.State.ABORTED, DuelRace.State.READY]:
			_caption.text = "试滑异常，请重试"
		else:
			var status := "停稳" if race.state == DuelRace.State.FINISHED else "滑行"
			_caption.text = "%s  ·  %s  %.2f 格" % [_item_name, status, race.telemetry(0).s]


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var keys := {
		KEY_1: "solo",
		KEY_2: "group",
		KEY_3: "table",
		KEY_4: "slide",
		KEY_N: "next",
		KEY_R: "reset",
		KEY_T: "spin",
		KEY_P: "pixel",
		KEY_M: "material",
		KEY_B: "bg",
	}
	var items := stage.lineup()
	for i: int in items.size():
		keys[[KEY_A, KEY_S, KEY_D][i]] = items[i]
	if keys.has(event.keycode):
		_act(keys[event.keycode])
		get_viewport().set_input_as_handled()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UI.INDIGO)


func configure(params: Dictionary) -> void:
	_lighting = str(params.get("lighting", ""))
	var shot := $Stage as STAGE
	var item := str(params.get("item", ""))
	var mode := str(params.get("mode", ""))
	if item in NAMES:
		shot.item_id = item
	if mode in STAGE.MODES:
		shot.mode = mode
	shot.hotdog_flat = str(params.get("pose", "")) == "flat"
	shot.pixel = str(params.get("pixel", "")) == "1"
	shot.dark = str(params.get("bg", "")) == "dark"
	match str(params.get("material", "")):
		"original":
			shot.arena.finish = STAGE.StudioArena.Finish.ORIGINAL
		"plain":
			shot.arena.finish = STAGE.StudioArena.Finish.PLAIN


func _sync_window() -> void:
	if not is_inside_tree():
		return
	var window := get_window()
	var screen := window.size
	var design := Vector2i(360, 640)
	if screen.y > screen.x and screen.x > 0:
		var width := int(JavaScriptBridge.eval("innerWidth")) if OS.has_feature("web") else screen.x
		var scale_factor := maxf(float(clampi(width, 360, 430)) / screen.x, 640.0 / screen.y)
		design = Vector2i((Vector2(screen) * scale_factor).round())
	if window.content_scale_size != design:
		window.content_scale_size = design


func _button(key: String, caption: String) -> void:
	var button := Button.new()
	button.name = key.to_pascal_case()
	button.text = caption
	button.pressed.connect(_act.bind(key))
	button.custom_minimum_size = Vector2(UI.TOUCH, UI.TOUCH)
	_buttons[key] = button
	add_child(button)


func _layout() -> void:
	_title.position = Vector2(80, 3)
	_title.size = Vector2(size.x - 160, 44)
	_buttons.next.position = Vector2(52, 4)
	_buttons.next.size = Vector2(64, 44)
	_buttons.reset.position = Vector2(size.x - 84, 4)
	_buttons.reset.size = Vector2(74, 44)
	_row(STAGE.MODES, 56)
	_buttons.spin.position = Vector2(size.x - 108, size.y - 169)
	_buttons.spin.size = Vector2(96, 44)
	_caption.position = Vector2(14, size.y - 169)
	_caption.size = Vector2(size.x - (128 if stage.mode == "solo" else 28), 44)
	var items := stage.lineup()
	for id: String in NAMES:
		_buttons[id].visible = id in items
	_row(items, size.y - 117)
	_row(["pixel", "material", "bg"], size.y - 64)


func _row(keys: Array, y: float) -> void:
	var step := (size.x - 16) / keys.size()
	for i: int in keys.size():
		var button := _buttons[keys[i]]
		button.position = Vector2(12 + roundf(i * step), y)
		button.size = Vector2(roundf((i + 1) * step) - roundf(i * step) - 8, 44)


func _act(key: String) -> void:
	match key:
		"next":
			stage.item_id = STAGE.GROUPS[(stage.group_index() + 1) % STAGE.GROUPS.size()][0]
			stage.reset()
		"pixel":
			stage.pixel = not stage.pixel
			stage.frame_shot()
		"material":
			stage.arena.switch_material()
		"bg":
			stage.dark = not stage.dark
			stage.queue_redraw()
		"spin":
			if stage.mode == "solo":
				stage.spinning = not stage.spinning
		_:
			if key in STAGE.MODES:
				stage.mode = key
			elif key in NAMES:
				stage.item_id = key
				if stage.mode == "group":
					stage.mode = "solo"
			stage.reset()
	_refresh()


func _refresh() -> void:
	stage.apply_lighting(_lighting)
	_item_name = DuelItems.get_item(stage.item_id).display_name
	_buttons.reset.text = "再滑一次" if stage.mode == "slide" else "复位"
	_buttons.spin.visible = stage.mode == "solo"
	_buttons.pixel.text = "粗像素" if stage.pixel else "清晰"
	_buttons.material.text = ["渐变色带", "原材质", "纯色柔光"][stage.arena.finish]
	_buttons.bg.text = "暗背景" if stage.dark else "亮背景"
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	match stage.mode:
		"solo":
			_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_caption.text = _item_name + "  ·  拖动旋转"
		"group":
			_caption.text = "合照  ·  点选下方玩具看单件"
		"table":
			_caption.text = "选物桌  ·  与正式对局等大"
	for key: String in _buttons:
		var selected := stage.mode == key or (stage.mode != "group" and stage.item_id == key)
		var primary := key in STAGE.MODES or key == "reset" and stage.mode == "slide"
		_skin(_buttons[key], selected or primary and key == "reset", primary)
	_layout()


func _skin(button: Button, selected: bool, primary: bool) -> void:
	var bg := UI.NAVY
	var lip := UI.INK
	if selected:
		bg = UI.YELLOW if primary else UI.BLUE
		lip = UI.YELLOW_LIP if primary else UI.BLUE_LIP
	elif button.name in [&"Reset", &"Spin", &"Next"]:
		bg = UI.IVORY
		lip = UI.IVORY_LIP
	var ink := UI.INK if bg in [UI.YELLOW, UI.IVORY] else UI.IVORY
	for state: String in ["normal", "hover", "pressed"]:
		var box := DuelHudSkin.style(bg.lightened(0.1) if state == "hover" else bg, 12)
		box.border_color = lip
		box.border_width_bottom = 4
		box.content_margin_bottom = 4
		if state == "pressed":
			box.border_width_bottom = 0
			box.expand_margin_top = -4
			box.content_margin_bottom = 0
			box.content_margin_top = 4
		button.add_theme_stylebox_override(state, box)
	button.add_theme_stylebox_override("focus", DuelHudSkin.style(Color.TRANSPARENT, 12, UI.SKY, 2))
	for state: String in ["", "hover_", "pressed_", "focus_"]:
		button.add_theme_color_override("font_" + state + "color", ink)
