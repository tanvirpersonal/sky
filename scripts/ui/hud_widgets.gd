extends RefCounted
## Small flight HUD widgets. They only redraw when their value changes, so they cost almost nothing.

const INK := Color(0.035, 0.055, 0.09, 0.80)
const LINE := Color(0.42, 0.72, 1.0, 0.28)
const CYAN := Color(0.38, 0.84, 1.0)
const AMBER := Color(1.0, 0.70, 0.22)
const GREEN := Color(0.40, 0.95, 0.52)
const DIM := Color(0.56, 0.66, 0.80)


class Arc extends Control:
	## A curved gauge around the navball. With `draggable`, clicking or dragging sets the value.
	signal picked(v: float)
	var value := 0.0
	var from_deg := 0.0
	var to_deg := 0.0
	var radius := 112.0
	var width := 11.0
	var color := Color.WHITE
	var draggable := false
	var _drag := false

	func set_value(v: float) -> void:
		v = clampf(v, 0.0, 1.0)
		if absf(v - value) > 0.004:
			value = v
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var a := deg_to_rad(from_deg)
		var b := deg_to_rad(to_deg)
		draw_arc(c, radius, a, b, 32, Color(0.035, 0.055, 0.09, 0.85), width + 5.0, true)
		draw_arc(c, radius, a, b, 32, Color(1, 1, 1, 0.09), width, true)
		if value > 0.004:
			draw_arc(c, radius, a, lerpf(a, b, value), 32, color, width, true)

	func _has_point(p: Vector2) -> bool:
		if not draggable:
			return false
		var d := p - size * 0.5
		if absf(d.length() - radius) > width + 6.0:
			return false
		var t := _along(d)
		return t > -0.12 and t < 1.12

	func _along(d: Vector2) -> float:
		var mid := deg_to_rad((from_deg + to_deg) * 0.5)
		var ang := mid + wrapf(d.angle() - mid, -PI, PI)
		return (ang - deg_to_rad(from_deg)) / deg_to_rad(to_deg - from_deg)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_drag = event.pressed
			if _drag:
				picked.emit(clampf(_along(event.position - size * 0.5), 0.0, 1.0))
			accept_event()
		elif event is InputEventMouseMotion and _drag:
			picked.emit(clampf(_along(event.position - size * 0.5), 0.0, 1.0))
			accept_event()


class Glyph extends Button:
	## Round autopilot button with a drawn marker instead of a long text label.
	var kind := "off"
	var tint := Color.WHITE
	var on := false

	func _init() -> void:
		custom_minimum_size = Vector2(34, 34)
		focus_mode = Control.FOCUS_NONE
		for s in ["normal", "hover", "pressed", "focus", "disabled"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func set_on(v: bool) -> void:
		if v != on:
			on = v
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 1.0
		var ink := Color(0.02, 0.04, 0.07) if on else tint
		draw_circle(c, r, tint if on else Color(0.035, 0.055, 0.09, 0.85), true, -1.0, true)
		draw_arc(c, r, 0.0, TAU, 32, Color(tint, 0.9 if (on or is_hovered()) else 0.35), 1.4, true)
		match kind:
			"stab":
				draw_arc(c, 6.0, 0.0, TAU, 20, ink, 1.8, true)
				draw_circle(c, 2.0, ink)
			"pro", "ret":
				draw_arc(c, 6.0, 0.0, TAU, 20, ink, 1.8, true)
				for d in [Vector2.UP, Vector2.LEFT, Vector2.RIGHT]:
					draw_line(c + d * 6.0, c + d * 11.0, ink, 1.8, true)
				if kind == "ret":
					draw_line(c + Vector2(-4, -4), c + Vector2(4, 4), ink, 1.6, true)
					draw_line(c + Vector2(-4, 4), c + Vector2(4, -4), ink, 1.6, true)
				else:
					draw_circle(c, 1.8, ink)
			"rad":
				draw_polyline(PackedVector2Array([c + Vector2(-7, 2), c + Vector2(0, -7), c + Vector2(7, 2)]), ink, 2.0, true)
				draw_line(c + Vector2(0, -6), c + Vector2(0, 9), ink, 2.0, true)
			"tgt":
				draw_polyline(PackedVector2Array([c + Vector2(0, -9), c + Vector2(9, 0), c + Vector2(0, 9), c + Vector2(-9, 0), c + Vector2(0, -9)]), ink, 1.8, true)
				draw_circle(c, 2.0, ink)
			"land":
				draw_line(c + Vector2(0, -9), c + Vector2(0, 3), ink, 2.0, true)
				draw_polyline(PackedVector2Array([c + Vector2(-5, -2), c + Vector2(0, 3), c + Vector2(5, -2)]), ink, 2.0, true)
				draw_line(c + Vector2(-8, 8), c + Vector2(8, 8), ink, 2.0, true)
			_:
				draw_arc(c, 7.0, -PI * 0.33, PI * 1.33, 24, ink, 1.8, true)
				draw_line(c + Vector2(0, -10), c + Vector2(0, -1), ink, 1.8, true)


static func box(pad_h := 12, pad_v := 8, radius := 12, bg := INK) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = LINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func chip(text: String, col := Color(0.90, 0.95, 1.0), size := 12) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_stylebox_override("normal", box(12, 5, 14))
	b.add_theme_stylebox_override("hover", box(12, 5, 14, Color(0.10, 0.18, 0.28, 0.92)))
	b.add_theme_stylebox_override("pressed", box(12, 5, 14, Color(0.14, 0.26, 0.40, 0.95)))
	b.add_theme_stylebox_override("disabled", box(12, 5, 14, Color(0.035, 0.055, 0.09, 0.45)))
	b.add_theme_color_override("font_color", col)
	b.add_theme_color_override("font_hover_color", col.lightened(0.2))
	b.add_theme_color_override("font_pressed_color", col)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.52, 0.62, 0.7))
	return b
