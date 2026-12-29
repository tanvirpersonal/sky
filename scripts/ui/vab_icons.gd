class_name VABIcons
extends RefCounted

## 100% Original Procedural SVG Vector Icons for the VAB Hangar UI.
## Rendered once via Image.load_svg_from_string() and cached as ImageTextures (zero emojis, zero per-frame cost).

static var _cache: Dictionary = {}

static func get_icon(icon_id: String, color: Color = Color(0.90, 0.94, 1.0), size_px: int = 24) -> Texture2D:
	var hex := "#" + color.to_html(false)
	var key := "%s_%s_%d" % [icon_id, hex, size_px]
	if _cache.has(key):
		return _cache[key]

	var body := _svg_body(icon_id, hex)
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="%s" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">%s</svg>' % [hex, body]
	var img := Image.new()
	var scale: float = float(size_px) / 24.0
	var err := img.load_svg_from_string(svg, scale)
	if err != OK:
		img = Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func _svg_body(id: String, hex: String) -> String:
	match id:
		"cat_All":
			return '<rect x="3" y="3" width="5" height="5" rx="1"/><rect x="10" y="3" width="5" height="5" rx="1"/><rect x="17" y="3" width="4" height="5" rx="1"/><rect x="3" y="10" width="5" height="5" rx="1"/><rect x="10" y="10" width="5" height="5" rx="1"/><rect x="17" y="10" width="4" height="5" rx="1"/><rect x="3" y="17" width="5" height="4" rx="1"/><rect x="10" y="17" width="5" height="4" rx="1"/><rect x="17" y="17" width="4" height="4" rx="1"/>'
		"cat_Pods":
			return '<path d="M9 5h6l4 13H5L9 5z"/><circle cx="12" cy="11" r="2.2"/><line x1="6" y1="21" x2="18" y2="21"/>'
		"cat_Fuel":
			return '<rect x="6" y="4" width="12" height="16" rx="2"/><line x1="6" y1="9" x2="18" y2="9"/><line x1="6" y1="15" x2="18" y2="15"/><line x1="12" y1="9" x2="12" y2="15"/>'
		"cat_Engines":
			return '<rect x="8" y="3" width="8" height="4" rx="1"/><path d="M9 7l-3 9h12l-3-9"/><path d="M10 19l2 3 2-3"/>'
		"cat_Control":
			return '<circle cx="12" cy="12" r="7.5"/><circle cx="12" cy="12" r="2.2"/><line x1="12" y1="2" x2="12" y2="6"/><line x1="12" y1="18" x2="12" y2="22"/><line x1="2" y1="12" x2="6" y2="12"/><line x1="18" y1="12" x2="22" y2="12"/>'
		"cat_Structural":
			return '<rect x="5" y="3" width="14" height="18" rx="1"/><line x1="5" y1="3" x2="19" y2="21"/><line x1="19" y1="3" x2="5" y2="21"/><line x1="5" y1="12" x2="19" y2="12"/>'
		"cat_Aero":
			return '<path d="M12 3L5 20h14L12 3z"/><line x1="12" y1="10" x2="12" y2="20"/>'
		"cat_Ground":
			return '<path d="M4 11a8 8 0 0 1 16 0z"/><line x1="7" y1="11" x2="12" y2="19"/><line x1="17" y1="11" x2="12" y2="19"/><line x1="5" y1="20" x2="19" y2="20"/>'
		"cat_Utility":
			return '<rect x="2.5" y="7" width="7" height="10" rx="1"/><rect x="14.5" y="7" width="7" height="10" rx="1"/><line x1="9.5" y1="12" x2="14.5" y2="12"/><circle cx="12" cy="12" r="2"/>'
		"chevron_left":
			return '<polyline points="15 5 8 12 15 19"/>'
		"chevron_right":
			return '<polyline points="9 5 16 12 9 19"/>'
		"search":
			return '<circle cx="10.5" cy="10.5" r="6.5"/><line x1="15.5" y1="15.5" x2="20.5" y2="20.5"/>'
		"tab_parts":
			return '<rect x="4" y="4" width="7" height="7" rx="1"/><rect x="13" y="4" width="7" height="7" rx="1"/><rect x="4" y="13" width="7" height="7" rx="1"/><rect x="13" y="13" width="7" height="7" rx="1"/>'
		"tab_subasm":
			return '<polygon points="12 3 20 7.5 20 16.5 12 21 4 16.5 4 7.5"/><polyline points="4 7.5 12 12 20 7.5"/><line x1="12" y1="12" x2="12" y2="21"/>'
		"tab_actions":
			return '<polygon points="13 2 5 13 11 13 10 22 19 10 13 10"/>'
		"tab_crew":
			return '<circle cx="12" cy="8.5" r="4"/><path d="M5 20a7 7 0 0 1 14 0"/>'
		"undo":
			return '<polyline points="9 7 4 12 9 17"/><path d="M4 12h11a5 5 0 0 1 0 10h-2"/>'
		"redo":
			return '<polyline points="15 7 20 12 15 17"/><path d="M20 12H9a5 5 0 0 0 0 10h2"/>'
		"file_new":
			return '<path d="M6 3h8l4 4v14H6z"/><line x1="12" y1="10" x2="12" y2="16"/><line x1="9" y1="13" x2="15" y2="13"/>'
		"file_load":
			return '<path d="M3 7h6l2 2h10v10H3z"/><polyline points="9 14 12 11 15 14"/>'
		"file_save":
			return '<path d="M5 3h11l3 3v15H5z"/><rect x="8" y="3" width="6" height="5"/><rect x="8" y="13" width="8" height="8"/>'
		"main_menu":
			return '<polyline points="3 11 12 4 21 11"/><path d="M5 10v10h14V10"/><rect x="10" y="14" width="4" height="6"/>'
		"gfx_settings":
			return '<line x1="4" y1="7" x2="20" y2="7"/><circle cx="9" cy="7" r="2"/><line x1="4" y1="12" x2="20" y2="12"/><circle cx="16" cy="12" r="2"/><line x1="4" y1="17" x2="20" y2="17"/><circle cx="11" cy="17" r="2"/>'
		"launch":
			return '<path d="M12 3c3 2.5 4.5 6 4.5 10.5L12 16l-4.5-2.5C7.5 9 9 5.5 12 3z"/><path d="M7.5 13.5L4 17h4"/><path d="M16.5 13.5L20 17h-4"/><line x1="12" y1="17" x2="12" y2="21"/>'
		"tool_place":
			return '<polygon points="5 3 19 11 12 13 9 20 5 3"/>'
		"tool_offset":
			return '<line x1="12" y1="3" x2="12" y2="21"/><line x1="3" y1="12" x2="21" y2="12"/><polyline points="9 6 12 3 15 6"/><polyline points="9 18 12 21 15 18"/><polyline points="6 9 3 12 6 15"/><polyline points="18 9 21 12 18 15"/>'
		"tool_rotate":
			return '<path d="M20 12a8 8 0 1 1-2.5-5.8"/><polyline points="20 4 20 9 15 9"/>'
		"tool_reroot":
			return '<circle cx="12" cy="5" r="2.5"/><circle cx="6" cy="18" r="2.5"/><circle cx="18" cy="18" r="2.5"/><line x1="12" y1="7.5" x2="7.2" y2="15.8"/><line x1="12" y1="7.5" x2="16.8" y2="15.8"/>'
		"sym_radial":
			return '<circle cx="12" cy="12" r="2.2"/><circle cx="12" cy="4.5" r="1.8"/><circle cx="12" cy="19.5" r="1.8"/><circle cx="4.5" cy="12" r="1.8"/><circle cx="19.5" cy="12" r="1.8"/>'
		"sym_mirror":
			return '<line x1="12" y1="3" x2="12" y2="21" stroke-dasharray="2 2"/><polygon points="9 7 4 12 9 17"/><polygon points="15 7 20 12 15 17"/>'
		"snap_angle":
			return '<polygon points="12 3 19.5 7.5 19.5 16.5 12 21 4.5 16.5 4.5 7.5"/><circle cx="12" cy="12" r="2"/>'
		"snap_free":
			return '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="2"/>'
		"overlay_com":
			return '<circle cx="12" cy="12" r="7"/><line x1="12" y1="2" x2="12" y2="22"/><line x1="2" y1="12" x2="22" y2="12"/>'
		"overlay_cot":
			return '<circle cx="12" cy="8" r="4"/><line x1="12" y1="12" x2="12" y2="21"/><polyline points="8.5 17.5 12 21 15.5 17.5"/>'
		"overlay_col":
			return '<circle cx="12" cy="16" r="4"/><line x1="12" y1="12" x2="12" y2="3"/><polyline points="8.5 6.5 12 3 15.5 6.5"/>'
		"deploy_preview":
			return '<rect x="9" y="5" width="6" height="14" rx="1"/><line x1="9" y1="15" x2="3.5" y2="20"/><line x1="15" y1="15" x2="20.5" y2="20"/><line x1="9" y1="9" x2="3.5" y2="9"/><line x1="15" y1="9" x2="20.5" y2="9"/>'
		"summary_report":
			return '<rect x="4" y="3" width="16" height="18" rx="2"/><line x1="8" y1="8" x2="16" y2="8"/><line x1="8" y1="12.5" x2="16" y2="12.5"/><line x1="8" y1="17" x2="13" y2="17"/>'
		"help_question":
			return '<path d="M9.5 9a2.8 2.8 0 0 1 5.3 1c0 1.8-2.8 2.2-2.8 4"/><circle cx="12" cy="17.8" r="0.9" fill="%s"/>' % hex
		"arrow_up":
			return '<polyline points="6 15 12 9 18 15"/>'
		"arrow_down":
			return '<polyline points="6 9 12 15 18 9"/>'
		"close_x":
			return '<line x1="6" y1="6" x2="18" y2="18"/><line x1="18" y1="6" x2="6" y2="18"/>'
		"coord_abs":
			return '<circle cx="12" cy="12" r="8"/><ellipse cx="12" cy="12" rx="3.5" ry="8"/><line x1="4" y1="12" x2="20" y2="12"/>'
		"coord_local":
			return '<path d="M12 3v9l7 4"/><path d="M12 12l-7 4"/><polyline points="9.5 5.5 12 3 14.5 5.5"/><polyline points="17.5 13 19 16 15.8 16.8"/>'
		"stage_add":
			return '<line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/>'
		"stage_del":
			return '<line x1="5" y1="12" x2="19" y2="12"/>'
		"file_merge":
			return '<path d="M7 4v8a4 4 0 0 0 4 4h6"/><polyline points="14 13 17 16 14 19"/><circle cx="7" cy="4" r="2"/><circle cx="17" cy="6" r="2"/><path d="M17 8v3a3 3 0 0 1-3 3"/>'
		_:
			return '<circle cx="12" cy="12" r="7" fill="none" stroke="%s"/>' % hex
