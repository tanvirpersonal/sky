class_name UITheme
extends RefCounted

## KSP-inspired metallic dark-slate & golden-amber aerospace UI styling helpers.

static func panel_style(bg: Color = Color(0.086, 0.114, 0.157, 0.94),
		border: Color = Color(0.24, 0.33, 0.45, 0.85),
		radius: int = 7, border_w: int = 1, pad: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.38)
	sb.shadow_size = 4
	return sb


static func button_style(bg: Color = Color(0.14, 0.18, 0.25, 0.96),
		border: Color = Color(0.28, 0.39, 0.54, 0.85), radius: int = 5, pad_h: int = 9, pad_v: int = 5) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func style_button(btn: Button, accent: Color = Color(0.15, 0.20, 0.28, 0.96),
		border: Color = Color(0.30, 0.42, 0.58, 0.85), text_col: Color = Color(0.93, 0.96, 1.0),
		radius: int = 5, pad_h: int = 9, pad_v: int = 5) -> void:
	btn.add_theme_stylebox_override("normal", button_style(accent, border, radius, pad_h, pad_v))
	btn.add_theme_stylebox_override("hover", button_style(accent.lightened(0.14), border.lightened(0.22), radius, pad_h, pad_v))
	btn.add_theme_stylebox_override("pressed", button_style(accent.darkened(0.14), border.lightened(0.1), radius, pad_h, pad_v))
	btn.add_theme_stylebox_override("focus", button_style(accent.lightened(0.06), border.lightened(0.25), radius, pad_h, pad_v))
	btn.add_theme_stylebox_override("disabled", button_style(accent.darkened(0.35), border.darkened(0.35), radius, pad_h, pad_v))
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", text_col.lightened(0.15))
	btn.add_theme_color_override("font_pressed_color", text_col)
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.50, 0.58))


## Iconic KSP Golden-Amber Launch Button styling matching the user's Reference Image!
static func style_golden_launch_button(btn: Button) -> void:
	var gold_bg := Color(0.91, 0.68, 0.16, 1.0)
	var gold_border := Color(1.0, 0.86, 0.42, 1.0)
	var dark_txt := Color(0.08, 0.09, 0.11, 1.0)
	btn.add_theme_stylebox_override("normal", button_style(gold_bg, gold_border, 7, 16, 9))
	btn.add_theme_stylebox_override("hover", button_style(gold_bg.lightened(0.12), Color.WHITE, 7, 16, 9))
	btn.add_theme_stylebox_override("pressed", button_style(gold_bg.darkened(0.12), gold_border, 7, 16, 9))
	btn.add_theme_stylebox_override("focus", button_style(gold_bg.lightened(0.08), Color.WHITE, 7, 16, 9))
	btn.add_theme_color_override("font_color", dark_txt)
	btn.add_theme_color_override("font_hover_color", Color(0.04, 0.05, 0.06))
	btn.add_theme_color_override("font_pressed_color", dark_txt)


static func make_label(text: String, size: int = 13, col: Color = Color(0.92, 0.95, 1.0),
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = align
	return l


static func make_section_header(text: String) -> Label:
	return make_label(text, 13, Color(0.86, 0.91, 0.98))


static func style_bar(bar: ProgressBar, fill_col: Color, bg_col: Color = Color(0.07, 0.10, 0.15, 0.92)) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = bg_col
	bg.set_corner_radius_all(4)
	bg.border_color = Color(0.22, 0.32, 0.46, 0.65)
	bg.set_border_width_all(1)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_col
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
