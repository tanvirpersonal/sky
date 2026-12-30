extends RefCounted
## Flight HUD widgets: flat slate glass, hairline borders, one cyan accent.
## They only redraw when their value changes, so they cost almost nothing.

const INK := Color(0.055, 0.085, 0.130, 0.88)
const LINE := Color(0.45, 0.60, 0.76, 0.34)
const TEXT := Color(0.93, 0.96, 1.0)
const DIM := Color(0.58, 0.69, 0.80)
const CYAN := Color(0.16, 0.82, 0.96)
const AMBER := Color(1.0, 0.70, 0.28)
const GREEN := Color(0.36, 0.90, 0.56)
const RED := Color(1.0, 0.42, 0.36)
const TRACK := Color(0.55, 0.66, 0.80, 0.22)


class Arc extends Control:
	## A curved gauge beside the navball. With `draggable`, clicking or dragging sets the value.
	signal picked(v: float)
	var value := 0.0
	var from_deg := 0.0
	var to_deg := 0.0
	var radius := 112.0
	var width := 6.0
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
		draw_arc(c, radius, a - (b - a) * 0.04, b + (b - a) * 0.04, 40, INK, width + 14.0, true)
		draw_arc(c, radius, a, b, 40, TRACK, width, true)
		var end := lerpf(a, b, value)
		if value > 0.005:
			draw_arc(c, radius, a, end, 40, color, width, true)
		var d := Vector2.from_angle(end)
		draw_line(c + d * (radius - width), c + d * (radius + width), Color.WHITE, 2.5, true)

	func _has_point(p: Vector2) -> bool:
		if not draggable:
			return false
		var d := p - size * 0.5
		if absf(d.length() - radius) > width + 9.0:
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
		custom_minimum_size = Vector2(32, 32)
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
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
		var sc := minf(size.x, size.y) / 36.0
		var ink := tint if on else DIM
		draw_circle(c, r, Color(tint, 0.24) if on else Color(0.085, 0.125, 0.185, 0.94), true, -1.0, true)
		draw_arc(c, r, 0.0, TAU, 36, tint if on else (Color.WHITE if is_hovered() else LINE), 1.5, true)
		match kind:
			"stab":
				draw_arc(c, 6.0 * sc, 0.0, TAU, 20, ink, 1.6, true)
				draw_circle(c, 2.0 * sc, ink)
			"pro", "ret":
				draw_arc(c, 6.0 * sc, 0.0, TAU, 20, ink, 1.6, true)
				for d in [Vector2.UP, Vector2.LEFT, Vector2.RIGHT]:
					draw_line(c + d * (6.0 * sc), c + d * (11.0 * sc), ink, 1.6, true)
				if kind == "ret":
					draw_line(c + Vector2(-4, -4) * sc, c + Vector2(4, 4) * sc, ink, 1.4, true)
					draw_line(c + Vector2(-4, 4) * sc, c + Vector2(4, -4) * sc, ink, 1.4, true)
				else:
					draw_circle(c, 1.8 * sc, ink)
			"rad":
				draw_polyline(PackedVector2Array([c + Vector2(-7, 2) * sc, c + Vector2(0, -7) * sc, c + Vector2(7, 2) * sc]), ink, 1.8, true)
				draw_line(c + Vector2(0, -6) * sc, c + Vector2(0, 9) * sc, ink, 1.8, true)
			"tgt":
				draw_polyline(PackedVector2Array([c + Vector2(0, -9) * sc, c + Vector2(9, 0) * sc, c + Vector2(0, 9) * sc, c + Vector2(-9, 0) * sc, c + Vector2(0, -9) * sc]), ink, 1.6, true)
				draw_circle(c, 2.0 * sc, ink)
			"land":
				draw_line(c + Vector2(0, -9) * sc, c + Vector2(0, 3) * sc, ink, 1.8, true)
				draw_polyline(PackedVector2Array([c + Vector2(-5, -2) * sc, c + Vector2(0, 3) * sc, c + Vector2(5, -2) * sc]), ink, 1.8, true)
				draw_line(c + Vector2(-8, 8) * sc, c + Vector2(8, 8) * sc, ink, 1.8, true)
			"sas":
				var font := get_theme_default_font()
				draw_string(font, Vector2(0.0, c.y + 3.5), "SAS", HORIZONTAL_ALIGNMENT_CENTER, size.x, 9, ink)
			"rcs":
				var font_r := get_theme_default_font()
				draw_string(font_r, Vector2(0.0, c.y + 3.5), "RCS", HORIZONTAL_ALIGNMENT_CENTER, size.x, 9, ink)
			"gear":
				var font_g := get_theme_default_font()
				draw_string(font_g, Vector2(0.0, c.y + 3.2), "GEAR", HORIZONTAL_ALIGNMENT_CENTER, size.x, 8, ink)
			_:
				draw_arc(c, 7.0 * sc, -PI * 0.33, PI * 1.33, 24, ink, 1.6, true)
				draw_line(c + Vector2(0, -10) * sc, c + Vector2(0, -1) * sc, ink, 1.6, true)


class ToroidArch extends Control:
	## Concentric curved toroid arc housing sitting above the navball to hold curved SAS buttons.
	var center_pt := Vector2(174.0, 198.0)
	var radius := 166.0
	var thickness := 42.0
	var from_deg := -148.0
	var to_deg := -32.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _has_point(p: Vector2) -> bool:
		var d := p - center_pt
		var dist := d.length()
		var half_t := thickness * 0.5
		if absf(dist - radius) > half_t + 2.0:
			return false
		var ang := rad_to_deg(d.angle())
		return ang >= from_deg - 8.5 and ang <= to_deg + 8.5

	func _draw() -> void:
		var a0 := deg_to_rad(from_deg)
		var a1 := deg_to_rad(to_deg)
		var half_t := thickness * 0.5
		var r_in := radius - half_t
		var r_out := radius + half_t
		var steps := 44
		var cap_steps := 14
		var poly := PackedVector2Array()

		# 1. Outer arc (a0 -> a1)
		for i in range(steps + 1):
			var a := lerpf(a0, a1, float(i) / float(steps))
			poly.append(center_pt + Vector2.from_angle(a) * r_out)
		# 2. Right rounded endcap centered on a1
		var p1 := center_pt + Vector2.from_angle(a1) * radius
		for i in range(1, cap_steps):
			var ca := lerpf(a1, a1 + PI, float(i) / float(cap_steps))
			poly.append(p1 + Vector2.from_angle(ca) * half_t)
		# 3. Inner arc (a1 -> a0)
		for i in range(steps + 1):
			var a := lerpf(a1, a0, float(i) / float(steps))
			poly.append(center_pt + Vector2.from_angle(a) * r_in)
		# 4. Left rounded endcap centered on a0
		var p0 := center_pt + Vector2.from_angle(a0) * radius
		for i in range(1, cap_steps):
			var ca := lerpf(a0 + PI, a0 + TAU, float(i) / float(cap_steps))
			poly.append(p0 + Vector2.from_angle(ca) * half_t)

		# Subtle shadow drop beneath the toroid band
		var shadow_poly := PackedVector2Array()
		for pt in poly:
			shadow_poly.append(pt + Vector2(0.0, 2.5))
		draw_colored_polygon(shadow_poly, Color(0.0, 0.0, 0.0, 0.34))

		# Dark translucent slate-glass toroid body
		draw_colored_polygon(poly, Color(INK.r, INK.g, INK.b, 0.90))

		# Subtle concentric orbital guide lines inside the toroid track
		draw_arc(center_pt, radius, a0, a1, 44, Color(0.45, 0.65, 0.85, 0.11), 1.4, true)
		draw_arc(center_pt, r_in + 2.0, a0 + 0.06, a1 - 0.06, 40, Color(CYAN, 0.16), 1.2, true)

		# Crisp hairline closed outer+inner border
		var outline := poly.duplicate()
		outline.append(poly[0])
		draw_polyline(outline, LINE, 1.3, true)


class EyeButton extends Button:
	## Custom vector Eye / Slashed-Eye icon button to hide or restore all HUD data on screen.
	var hud_hidden := false

	func _init() -> void:
		custom_minimum_size = Vector2(34, 32)
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for s in ["normal", "hover", "pressed", "focus", "disabled"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func set_hud_hidden(v: bool) -> void:
		if v != hud_hidden:
			hud_hidden = v
			queue_redraw()

	func _draw() -> void:
		var hov := is_hovered()
		var bg := Color(0.11, 0.18, 0.27, 0.94) if hov else (Color(INK.r, INK.g, INK.b, 0.46) if hud_hidden else INK)
		var border := Color(CYAN, 0.80) if hov else (Color(LINE.r, LINE.g, LINE.b, 0.40) if hud_hidden else LINE)
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(8)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))

		var c := size * 0.5
		var ink := CYAN if hov else (DIM if hud_hidden else TEXT)
		var rx := 9.2
		var ry := 5.4
		var top_pts := PackedVector2Array()
		var bot_pts := PackedVector2Array()
		for i in range(17):
			var t := float(i) / 16.0
			var x := lerpf(-rx, rx, t)
			var arch := sin(t * PI) * ry
			top_pts.append(c + Vector2(x, -arch))
			bot_pts.append(c + Vector2(x, arch))
		draw_polyline(top_pts, ink, 1.65, true)
		draw_polyline(bot_pts, ink, 1.65, true)
		draw_arc(c, 3.3, 0.0, TAU, 20, ink, 1.5, true)
		if not hud_hidden:
			draw_circle(c, 1.5, CYAN if hov else ink)
		else:
			# Crisp diagonal slash when HUD is hidden
			draw_line(c + Vector2(-7.8, 6.8), c + Vector2(7.8, -6.8), Color(0.04, 0.06, 0.10, 0.95), 3.6, true)
			draw_line(c + Vector2(-7.5, 6.5), c + Vector2(7.5, -6.5), AMBER if not hov else CYAN, 1.8, true)


class ArrowTab extends Button:
	## Compact vector chevron button for collapsing/expanding the Navball independently.
	var point_right := false

	func _init() -> void:
		custom_minimum_size = Vector2(22, 26)
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for s in ["normal", "hover", "pressed", "focus", "disabled"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func _draw() -> void:
		var hov := is_hovered()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.10, 0.18, 0.27, 0.95) if hov else Color(INK.r, INK.g, INK.b, 0.90)
		sb.border_color = Color(CYAN, 0.85) if hov else LINE
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(7)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))

		var c := size * 0.5
		var s := 1.0 if point_right else -1.0
		var col := CYAN if hov else TEXT
		var pts := PackedVector2Array([
			c + Vector2(-2.6 * s, -4.8),
			c + Vector2(2.8 * s, 0.0),
			c + Vector2(-2.6 * s, 4.8),
		])
		draw_polyline(pts, col, 2.0, true)


static func box(pad_h := 12, pad_v := 8, radius := 10, bg := INK) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = LINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0, 0, 0, 0.28)
	sb.shadow_size = 6
	sb.anti_aliasing_size = 0.6
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func bold() -> Font:
	var f := FontVariation.new()
	f.base_font = ThemeDB.fallback_font
	f.variation_embolden = 0.7
	return f


static func chip(text: String, col := TEXT, size := 12) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_font_override("font", bold())
	b.add_theme_stylebox_override("normal", box(12, 6, 8))
	var over := box(12, 6, 8, Color(0.11, 0.18, 0.27, 0.95))
	over.border_color = Color(CYAN, 0.7)
	b.add_theme_stylebox_override("hover", over)
	b.add_theme_stylebox_override("pressed", box(12, 6, 8, Color(0.10, 0.30, 0.40, 0.96)))
	b.add_theme_stylebox_override("disabled", box(12, 6, 8, Color(0.055, 0.085, 0.130, 0.55)))
	b.add_theme_color_override("font_color", col)
	b.add_theme_color_override("font_hover_color", col.lightened(0.2))
	b.add_theme_color_override("font_pressed_color", col)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.52, 0.62, 0.7))
	return b


class Readout extends Control:
	## A tab on the side ruler: caption, large number, small unit.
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
		var sb := StyleBoxFlat.new()
		sb.bg_color = INK
		sb.border_color = LINE
		sb.set_border_width_all(1)
		sb.corner_radius_top_right = 10
		sb.corner_radius_bottom_right = 10
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		draw_rect(Rect2(0, 8, 3, size.y - 16), tint)
		draw_string(font, Vector2(14, 20), header, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, DIM)
		var strong: Font = load("res://scripts/ui/hud_widgets.gd").bold()
		var fs := 24
		draw_string(strong, Vector2(14, 47), value, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)
		var w := strong.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(19 + w, 47), unit, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, DIM)


class Ruler extends Control:
	## The thin tick scale the speed and altitude tabs hang from.
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = INK
		sb.border_color = LINE
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(8)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var y := 10.0
		var i := 0
		while y < size.y - 8.0:
			var long := i % 5 == 0
			draw_line(Vector2(6, y), Vector2(20 if long else 13, y), Color(DIM, 0.9 if long else 0.45), 1.0)
			y += 7.0
			i += 1


class Blocks extends Control:
	## A slim bar showing how full something is.
	var value := 1.0
	var color := CYAN

	func set_value(v: float) -> void:
		v = clampf(v, 0.0, 1.0)
		if absf(v - value) > 0.004:
			value = v
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(150, 6)

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(3)
		sb.bg_color = TRACK
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		if value > 0.01:
			sb.bg_color = color
			draw_style_box(sb, Rect2(0, 0, size.x * value, size.y))


class GMeter extends Control:
	## G-force reading; the flight screen shows it only when the load is high.
	var g := 1.0

	func set_value(v: float) -> void:
		if absf(v - g) > 0.05:
			g = v
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(58, 26)

	func _draw() -> void:
		var col := RED if absf(g) > 9.0 else AMBER
		draw_string(get_theme_default_font(), Vector2(0, 18), "%.1f G" % g, HORIZONTAL_ALIGNMENT_CENTER, size.x, 14, col)


class WarpBar extends Control:
	## Time-warp steps; click one to choose it.
	signal picked(index: int)
	var index := 0
	var count := 5
	var labels: Array[String] = []
	var _hover_idx := -1

	func set_index(i: int) -> void:
		if i != index:
			index = i
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(198, 24)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_exited.connect(func():
			if _hover_idx != -1:
				_hover_idx = -1
				queue_redraw()
		)

	func _draw() -> void:
		var font := get_theme_default_font()
		var n := maxi(count, 1)
		var w := size.x / float(n)
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(6)
		for i in n:
			var on := i == index
			var hov := i == _hover_idx
			sb.bg_color = Color(CYAN, 0.28) if on else (Color(CYAN, 0.12) if hov else Color(1, 1, 1, 0.06))
			sb.border_color = CYAN if on else (Color(CYAN, 0.55) if hov else Color(LINE.r, LINE.g, LINE.b, 0.24))
			sb.set_border_width_all(1)
			draw_style_box(sb, Rect2(i * w, 0, w - 3.0, size.y))
			var text: String = labels[i] if i < labels.size() else str(i + 1)
			draw_string(font, Vector2(i * w, size.y * 0.5 + 4.0), text, HORIZONTAL_ALIGNMENT_CENTER, w - 3.0, 11, TEXT if (on or hov) else DIM)

	func _gui_input(event: InputEvent) -> void:
		var n := maxi(count, 1)
		if event is InputEventMouseMotion:
			var hi := clampi(int(event.position.x / (size.x / float(n))), 0, n - 1)
			if hi != _hover_idx:
				_hover_idx = hi
				queue_redraw()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var ci := clampi(int(event.position.x / (size.x / float(n))), 0, n - 1)
			picked.emit(ci)
			accept_event()
