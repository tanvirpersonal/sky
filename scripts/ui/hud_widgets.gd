extends RefCounted
## Small flight HUD widgets. They only redraw when their value changes, so they cost almost nothing.

const INK := Color(0.030, 0.033, 0.075, 0.97)
const LINE := Color(0.52, 0.48, 1.0, 1.0)
const CYAN := Color(0.38, 0.84, 1.0)
const AMBER := Color(1.0, 0.70, 0.22)
const GREEN := Color(0.40, 0.95, 0.52)
const DIM := Color(0.56, 0.66, 0.80)


class Frame extends StyleBox:
	## A console plate: black edge, bright rim, inner hairline, corner notches and a dotted grille.
	var fill := INK
	var rim := LINE
	var radius := 5

	func _draw(ci: RID, rect: Rect2) -> void:
		var out := StyleBoxFlat.new()
		out.bg_color = Color(0.0, 0.0, 0.02, 0.95)
		out.set_corner_radius_all(radius + 2)
		out.shadow_color = Color(0, 0, 0, 0.45)
		out.shadow_size = 4
		out.draw(ci, rect.grow(2.0))
		var face := StyleBoxFlat.new()
		face.bg_color = fill
		face.border_color = rim
		face.set_border_width_all(2)
		face.set_corner_radius_all(radius)
		face.anti_aliasing_size = 0.5
		face.draw(ci, rect)
		var rs := RenderingServer
		var inner := rect.grow(-4.0)
		var hair := Color(rim, 0.30)
		for r in [Rect2(inner.position, Vector2(inner.size.x, 1)), Rect2(Vector2(inner.position.x, inner.end.y - 1), Vector2(inner.size.x, 1)),
				Rect2(inner.position, Vector2(1, inner.size.y)), Rect2(Vector2(inner.end.x - 1, inner.position.y), Vector2(1, inner.size.y))]:
			rs.canvas_item_add_rect(ci, r, hair)
		var tick := rim.lightened(0.55)
		for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			var at: Vector2 = rect.position + rect.size * corner
			var dx: float = -9.0 if corner.x > 0.5 else 0.0
			var dy: float = -2.0 if corner.y > 0.5 else 0.0
			rs.canvas_item_add_rect(ci, Rect2(at + Vector2(dx, dy), Vector2(9, 2)), tick)
			rs.canvas_item_add_rect(ci, Rect2(at + Vector2(-2.0 if corner.x > 0.5 else 0.0, -9.0 if corner.y > 0.5 else 0.0), Vector2(2, 9)), tick)
		if rect.size.x > 70.0 and rect.size.y > 40.0:
			var x := rect.position.x + 10.0
			while x < rect.end.x - 10.0:
				rs.canvas_item_add_rect(ci, Rect2(x, rect.end.y - 5.0, 1, 1), Color(rim, 0.55))
				x += 4.0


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
		# framed track, fine blocks lit up to the value, and a scale outside
		draw_arc(c, radius, a - (b - a) * 0.02, b + (b - a) * 0.02, 40, LINE, width + 11.0, true)
		draw_arc(c, radius, a - (b - a) * 0.008, b + (b - a) * 0.008, 40, Color(0.01, 0.01, 0.04), width + 7.0, true)
		var count := 20
		var step := (b - a) / count
		for i in count:
			var lit := value * count > i + 0.15
			var col := color if lit else Color(0.34, 0.34, 0.70, 0.45)
			draw_arc(c, radius, a + step * (i + 0.10), a + step * (i + 0.90), 4, col, width, false)
			if lit:
				draw_arc(c, radius + width * 0.28, a + step * (i + 0.14), a + step * (i + 0.86), 4, col.lightened(0.55), 1.6, false)
		for i in 11:
			var d := Vector2.from_angle(lerpf(a, b, i / 10.0))
			var long := i % 5 == 0
			draw_line(c + d * (radius + width * 0.5 + 6.0), c + d * (radius + width * 0.5 + (12.0 if long else 9.0)),
					Color(0.92, 0.94, 1.0, 0.95 if long else 0.6), 1.5 if long else 1.0, true)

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
		custom_minimum_size = Vector2(36, 36)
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
		draw_circle(c, r, Color(0.0, 0.0, 0.02), true, -1.0, true)
		draw_circle(c, r - 3.0, tint if on else Color(0.075, 0.085, 0.17), true, -1.0, true)
		draw_arc(c, r - 1.5, 0.0, TAU, 40, Color.WHITE if (on or is_hovered()) else Color(tint, 0.75), 1.8, true)
		if on:
			draw_arc(c, r - 4.5, PI * 1.1, PI * 1.9, 20, Color(1, 1, 1, 0.55), 1.4, true)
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


static func box(pad_h := 12, pad_v := 8, radius := 12, bg := INK) -> Frame:
	var sb := Frame.new()
	sb.fill = bg
	sb.radius = mini(radius, 5)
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
	b.add_theme_stylebox_override("hover", box(12, 5, 14, Color(0.13, 0.15, 0.34, 0.98)))
	b.add_theme_stylebox_override("pressed", box(12, 5, 14, Color(0.22, 0.24, 0.52, 1.0)))
	b.add_theme_stylebox_override("disabled", box(12, 5, 14, Color(0.035, 0.040, 0.085, 0.80)))
	b.add_theme_color_override("font_color", col)
	b.add_theme_color_override("font_hover_color", col.lightened(0.2))
	b.add_theme_color_override("font_pressed_color", col)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.52, 0.62, 0.7))
	return b


class Readout extends Control:
	## A framed digital value: header on top, big number, unit below.
	var header := ""
	var value := "0"
	var unit := ""
	var tint := Color.WHITE

	func set_data(h: String, v: String, u: String) -> void:
		if h != header or v != value or u != unit:
			header = h
			value = v
			unit = u
			queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		draw_rect(Rect2(-2, -2, size.x + 4, size.y + 4), Color(0, 0, 0.02, 0.95))
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.025, 0.020, 0.055))
		draw_rect(Rect2(1, 1, size.x - 2, size.y - 2), tint, false, 2.0)
		# solid header strip with dark lettering
		draw_rect(Rect2(2, 2, size.x - 4, 13), tint)
		draw_string(font, Vector2(0, 13), header, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, Color(0.03, 0.01, 0.06))
		# unlit segments behind the number, like a real display
		var fs := 22 if value.length() < 7 else 17
		var ghost := ""
		for ch in value:
			ghost += ch if ch == "." else "8"
		draw_string(font, Vector2(0, 35), ghost, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Color(tint, 0.13))
		draw_string(font, Vector2(0, 35), value, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Color.WHITE)
		draw_string(font, Vector2(0, size.y - 6), unit, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, tint.lightened(0.25))
		var y := 40.0
		for i in int((size.x - 10) / 5.0):
			draw_rect(Rect2(5 + i * 5, y, 3, 1), Color(tint, 0.35))


class Blocks extends Control:
	## A row of small blocks showing how full something is.
	var value := 1.0
	var color := Color(0.3, 0.95, 0.45)

	func set_value(v: float) -> void:
		v = clampf(v, 0.0, 1.0)
		if absf(v - value) > 0.004:
			value = v
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(168, 10)

	func _draw() -> void:
		var count := 24
		var w := size.x / count
		for i in count:
			var lit := value * count > i + 0.2
			draw_rect(Rect2(i * w, 0, w - 2.0, size.y), color if lit else Color(0.45, 0.45, 0.85, 0.22))
			if lit:
				draw_rect(Rect2(i * w, 0, w - 2.0, 2), color.lightened(0.6))


class GMeter extends Control:
	## Vertical g-force scale with a pointer.
	var g := 1.0

	func set_value(v: float) -> void:
		if absf(v - g) > 0.05:
			g = v
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(52, 92)

	func _draw() -> void:
		var font := get_theme_default_font()
		var top := 6.0
		var h := size.y - 20.0
		for i in 16:
			var at := 15.0 - i
			var col := Color(1.0, 0.3, 0.25) if at > 9.0 else (Color(1.0, 0.8, 0.25) if at > 5.0 else Color(0.3, 0.95, 0.45))
			draw_rect(Rect2(24, top + h * i / 16.0, 9, h / 16.0 - 1.0), col if absf(g) >= at or at == 0.0 else Color(col, 0.22))
		var y := top + h * (1.0 - clampf(absf(g) / 16.0, 0.0, 1.0))
		draw_colored_polygon(PackedVector2Array([Vector2(35, y), Vector2(44, y - 5), Vector2(44, y + 5)]), Color.WHITE)
		draw_string(font, Vector2(2, top + 8), "15", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.75, 0.8, 1.0))
		draw_string(font, Vector2(8, top + h), "0", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.75, 0.8, 1.0))
		draw_string(font, Vector2(2, size.y - 2), "%.1f G" % g, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


class WarpBar extends Control:
	## A row of play arrows; click one to choose the time warp.
	signal picked(index: int)
	var index := 0
	var count := 8

	func set_index(i: int) -> void:
		if i != index:
			index = i
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(216, 20)

	func _draw() -> void:
		var w := size.x / count
		for i in count:
			var on := i <= index
			draw_rect(Rect2(i * w, 0, w - 3.0, size.y), Color(0.25, 0.9, 0.35) if on else Color(0.55, 0.57, 0.68, 0.45))
			draw_rect(Rect2(i * w, 0, w - 3.0, size.y), Color(0.75, 1.0, 0.8) if on else Color(0.7, 0.72, 0.95, 0.8), false, 1.0)
			var x := i * w + w * 0.35
			draw_colored_polygon(PackedVector2Array([Vector2(x, 5), Vector2(x + 8, size.y * 0.5), Vector2(x, size.y - 5)]), Color(0.04, 0.06, 0.1))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			picked.emit(clampi(int(event.position.x / (size.x / count)), 0, count - 1))
			accept_event()
