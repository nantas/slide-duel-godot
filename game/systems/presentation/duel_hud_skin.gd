class_name DuelHudSkin
extends RefCounted

const UI := preload("res://systems/presentation/duel_visuals.gd")


static func style(color: Color, radius: int, edge := Color.TRANSPARENT, width := 1) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(0)
	if edge.a > 0:
		box.border_color = edge
		box.set_border_width_all(width)
	return box


static func depth(control: Control, color: Color, radius: int, offset: int) -> void:
	var lip := Panel.new()
	lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lip.add_theme_stylebox_override("panel", style(color, radius))
	lip.show_behind_parent = true
	lip.position.y = offset
	lip.size = control.size
	control.add_child(lip)


static func button(button_node: Button, primary: bool, control: bool) -> void:
	var bg := UI.YELLOW if primary else UI.IVORY
	var lip := UI.YELLOW_LIP if primary else UI.IVORY_LIP
	var fg := UI.INK
	if control:
		bg = UI.NAVY
		lip = UI.INK
		fg = Color.WHITE
	if button_node.disabled:
		button_node.modulate.a = 0.45
	else:
		depth(button_node, lip, 14, 4)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var face := style(bg.lightened(0.1) if state == "hover" else bg, 14, UI.INK, 2)
		if state == "pressed":
			# 仅下移表面和文字，命中区固定，指尖贴上缘按下也不会丢失点击。
			face.expand_margin_top = -4
			face.expand_margin_bottom = 4
			face.content_margin_top = 8
		button_node.add_theme_stylebox_override(state, face)
	var focus := style(Color.TRANSPARENT, 17, Color.WHITE, 2)
	focus.set_expand_margin_all(2)
	button_node.add_theme_stylebox_override("focus", focus)
	for field: String in [
		"font_color",
		"font_hover_color",
		"font_pressed_color",
		"font_focus_color",
		"font_disabled_color",
	]:
		button_node.add_theme_color_override(field, fg)
	button_node.add_theme_constant_override("icon_max_width", 18)
	button_node.mouse_filter = Control.MOUSE_FILTER_STOP


static func shadow(label: Label) -> void:
	label.add_theme_color_override("font_shadow_color", UI.INK)
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 2)


class ScoreRibbon extends Control:
	func _draw() -> void:
		draw_rect(Rect2(0, 0, size.x, size.y), Color(UI.INDIGO, 0.96))
		var half := size.x * 0.5
		for side: int in [0, 1]:
			var edge := size.x * side
			var color := UI.SKY if side == 0 else UI.ORANGE
			for y: float in [0.0, size.y]:
				var dy := 3.0 if y == 0 else -3.0
				draw_colored_polygon(
					PackedVector2Array([Vector2(edge, y), Vector2(half, y), Vector2(edge, y + dy)]),
					color,
				)


class ComicBubble extends Label:
	var symbol := ""
	var attached := false


	func display(
		message: String,
		icon: String,
		right: float,
		center_y: float,
		available: float,
	) -> void:
		text = message
		symbol = icon
		var gap := 18 if not icon.is_empty() else 0
		var font := get_theme_font("font")
		var px := 12
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + gap + 20
		if width > available:
			px = 11
			width = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + gap + 14
		if width > available and text.contains(" "):
			text = text.replace(" ", "\n")
			var ink := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
			width = ink.x + gap + 10
		add_theme_font_size_override("font_size", px)
		add_theme_constant_override("line_spacing", 0)
		var box := DuelHudSkin.style(Color.WHITE, 14, UI.INK, 2)
		box.content_margin_left = gap if not text.is_empty() else 0
		add_theme_stylebox_override("normal", box)
		var height := 40 if text.contains("\n") else 28
		size = Vector2(minf(width, available) if not text.is_empty() else 28, height)
		position = Vector2(right - size.x, center_y - size.y * 0.5)
		pivot_offset = Vector2(size.x - 18, 0)
		queue_redraw()


	func _draw() -> void:
		if attached:
			var tip := Vector2(size.x - minf(size.x * 0.5, 24), 0)
			var tail := PackedVector2Array(
				[tip + Vector2(-11, 2), tip + Vector2(3, -10), tip + Vector2(8, 2)]
			)
			draw_colored_polygon(tail, Color.WHITE)
			draw_polyline(tail, UI.INK, 2, true)
		if symbol.is_empty():
			return
		draw_set_transform(Vector2(14 if text.is_empty() else 15, size.y * 0.5))
		match symbol:
			"check":
				draw_polyline(
					PackedVector2Array([Vector2(-5, 0), Vector2(-2, 3), Vector2(5, -4)]),
					UI.WIN,
					2,
					true,
				)
			"search":
				draw_circle(Vector2(-1.5, -1.5), 4, UI.BLUE, false, 2, true)
				draw_line(Vector2(2, 2), Vector2(6, 6), UI.BLUE, 2, true)
			"dots":
				for x: int in [-5, 0, 5]:
					draw_circle(Vector2(x, 0), 1.5, UI.BLUE, true, -1, true)
			"shock":
				draw_line(Vector2(0, -6), Vector2(0, 1), UI.UPSET, 3, true)
				draw_circle(Vector2(0, 5), 1.6, UI.UPSET, true, -1, true)
			"crown":
				var crown := PackedVector2Array(
					[
						Vector2(-7, -4),
						Vector2(-3, -1),
						Vector2(0, -6),
						Vector2(3, -1),
						Vector2(7, -4),
						Vector2(5, 4),
						Vector2(-5, 4),
						Vector2(-7, -4),
					]
				)
				draw_colored_polygon(crown, UI.TIE)
				draw_polyline(crown, UI.INK, 1.5, true)
			"dizzy":
				var spiral := PackedVector2Array()
				for i: int in 32:
					spiral.append(Vector2.from_angle(i * 0.35) * (i * 0.2))
				draw_polyline(spiral, UI.UPSET, 2, true)
			"sweat":
				draw_circle(Vector2(0, 2), 4, UI.BLUE, true, -1, true)
				draw_colored_polygon(
					PackedVector2Array([Vector2(-4, 2), Vector2(0, -7), Vector2(4, 2)]),
					UI.BLUE,
				)


class StartLights extends Control:
	var lit_count := 0
	var pulse := 0.0


	func display(lit: int, pulse_amount: float) -> void:
		if lit_count == lit and is_equal_approx(pulse, pulse_amount):
			return
		lit_count = lit
		pulse = pulse_amount
		queue_redraw()


	func _draw() -> void:
		var y := size.y * 0.5
		var span := size.x - 16.0
		for i: int in 3:
			var center := Vector2(8.0 + span * i * 0.5, y)
			if i < lit_count:
				if pulse > 0.0 and i == lit_count - 1:
					draw_circle(
						center,
						3.0 + 1.4 * pulse,
						Color(UI.YELLOW, 0.55 * pulse),
						true,
						-1,
						true,
					)
				draw_circle(center, 3.0, UI.UPSET, true, -1, true)
				draw_circle(center, 3.0, UI.INK, false, 1.0, true)
				draw_circle(center, 1.2, UI.YELLOW, true, -1, true)
			else:
				draw_circle(center, 2.8, Color(UI.INK, 0.85), true, -1, true)
				draw_circle(center, 2.8, UI.LINE, false, 1.0, true)


class WallRing extends Control:
	var intensity := 0.0


	func display(amount: float) -> void:
		if is_equal_approx(intensity, amount):
			return
		intensity = amount
		queue_redraw()


	func _draw() -> void:
		if intensity <= 0.0:
			return
		var radius := minf(size.x, size.y) * 0.5 - 1.5
		draw_circle(size * 0.5, radius, Color(UI.WALL, 0.92 * intensity), false, 3.0, true)
