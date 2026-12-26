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
		_:
			return '<circle cx="12" cy="12" r="7" fill="none" stroke="%s"/>' % hex
