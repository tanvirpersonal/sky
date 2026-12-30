extends CanvasLayer

## Complete KSP-Style Interactive Map View Overlay, 6-Handle Maneuver Gizmo,
## Click-on-Orbit / Click-on-Planet Context Menus, Hover/Pinned Orbital Markers,
## Map Layer Filter Toolbar & Celestial Body / Craft Orbital Info Drawer!

const Hud := preload("res://scripts/ui/hud_widgets.gd")

var flight: Node3D
var map_view: MapView
var planner: CanvasLayer

# Collapsible Top-Right Map Filter Drawer (hidden by default — ZERO bar across the top sky!)
var _filter_drawer: PanelContainer
var _focus_lbl: Label
var _filter_btns: Dictionary = {}
var filters_open: bool = false

# Right-Edge KSP Knowledge Base Panel (Planet Info + Orbit & Craft Readout)
var _info_panel: PanelContainer
var _info_tab: int = 0 # 0 = Planet Info, 1 = Orbit & Craft
var _info_tab_btns: Array[Button] = []
var _info_title: Label
var _info_body: RichTextLabel
var info_open: bool = false
var show_navball_in_map: bool = true

# Click Context Popup (Add Maneuver / Warp Here on orbit, OR Focus / Target / Info on planet)
var _popup: PanelContainer
var _popup_vbox: VBoxContainer

# Full-screen interactive 2D vector canvas for markers, pinned tooltips & 6-handle maneuver gizmo
var _canvas: Control

# Marker tracking & pinned readouts
var _markers: Array[Dictionary] = [] # { id, tag, col, pos, title, lines, shape }
var _pinned_ids: Dictionary = {}     # marker_id -> true
var _hover_marker_id: String = ""
var _hover_body_id: String = ""
var _hover_orbit: Dictionary = {"hit": false}

# Interactive 6-handle maneuver gizmo state
var _gizmo_visible: bool = false
var _gizmo_center: Vector2 = Vector2.ZERO
var _gizmo_handles: Array[Dictionary] = [] # { id, kind, pos, dir2, col, axis_vec }
var _hover_handle_id: String = ""
var _drag_mode: String = "" # "", "handle", "slide_node"
var _drag_handle_id: String = ""
var _drag_pull_px: float = 0.0
var _gizmo_mini_btns: Array[Dictionary] = [] # { id, rect, label, col }
var _hover_mini_id: String = ""
var _mouse_pos: Vector2 = Vector2(-999, -999)

# Left-click vs drag detection on map canvas
var _lmb_down: bool = false
var _lmb_down_pos: Vector2 = Vector2.ZERO
var _lmb_moved: bool = false


func setup(flight_scene: Node3D, mv: MapView, man_planner: CanvasLayer) -> void:
	flight = flight_scene
	map_view = mv
	planner = man_planner
	layer = 1
	visible = false
	_build_ui()


func _build_ui() -> void:
	# 1. Interactive Full-Screen Vector Drawing & Picking Canvas (sits behind top bar & info drawer!)
	_canvas = _MapVectorCanvas.new()
	_canvas.overlay = self
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_canvas)

	# 2. Collapsible Right-Side KSP Map Filter & Focus Drawer (hidden by default -> ZERO top-center clutter!)
	_filter_drawer = PanelContainer.new()
	_filter_drawer.anchor_left = 1.0
	_filter_drawer.anchor_right = 1.0
	_filter_drawer.anchor_top = 0.0
	_filter_drawer.anchor_bottom = 0.0
	_filter_drawer.offset_left = -268
	_filter_drawer.offset_right = -12
	_filter_drawer.offset_top = 50
	_filter_drawer.custom_minimum_size = Vector2(256, 0)
	_filter_drawer.add_theme_stylebox_override("panel", Hud.box(10, 8, 10, Color(0.04, 0.06, 0.11, 0.93)))
	_filter_drawer.visible = false
	add_child(_filter_drawer)

	var fvb := VBoxContainer.new()
	fvb.add_theme_constant_override("separation", 6)
	_filter_drawer.add_child(fvb)

	var f_row := HBoxContainer.new()
	f_row.add_theme_constant_override("separation", 4)
	fvb.add_child(f_row)

	var btn_prev := _bar_btn("<", "Previous Focus [Shift+Tab]", Color(0.10, 0.16, 0.25), 26)
	btn_prev.pressed.connect(func(): _cycle_focus(-1))
	f_row.add_child(btn_prev)

	_focus_lbl = UITheme.make_label("FOCUS: TERRA", 11, Hud.CYAN)
	_focus_lbl.add_theme_font_override("font", Hud.bold())
	_focus_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_focus_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	f_row.add_child(_focus_lbl)

	var btn_next := _bar_btn(">", "Next Focus [Tab]", Color(0.10, 0.16, 0.25), 26)
	btn_next.pressed.connect(func(): _cycle_focus(1))
	f_row.add_child(btn_next)

	var btn_ship := _bar_btn("SHIP", "Reset Focus to Craft [Backspace]", Color(0.08, 0.24, 0.30), 44)
	btn_ship.pressed.connect(func():
		map_view.reset_focus_to_ship()
		_refresh_focus_label()
		SoundManager.play_sfx("click", -10.0)
	)
	f_row.add_child(btn_ship)

	var fgrid := GridContainer.new()
	fgrid.columns = 3
	fgrid.add_theme_constant_override("h_separation", 4)
	fgrid.add_theme_constant_override("v_separation", 4)
	fvb.add_child(fgrid)

	# KSP Map Layer Filter Toggles (inside collapsible drawer!)
	var filter_defs := [
		["orbits", "ORBITS", "Toggle Planetary Orbit Rings"],
		["soi", "SOI", "Toggle 3D Sphere of Influence Wireframes"],
		["comm", "COMMNET", "Toggle 3D CommNet Radio Link Beam"],
		["nodes", "NODES", "Toggle Orbital Markers (Ap/Pe/AN/DN/CA/Enc)"],
		["flags", "FLAGS", "Toggle Planted Planetary Flags"],
		["nav", "NAVBALL", "Toggle Navball & Burn Controls in Map View"],
	]
	for fd in filter_defs:
		var fid: String = fd[0]
		var fb := _bar_btn(fd[1], fd[2], Color(0.10, 0.16, 0.24), 74)
		fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fb.pressed.connect(_toggle_filter.bind(fid))
		fgrid.add_child(fb)
		_filter_btns[fid] = fb

	# 3. Right-Edge KSP Celestial Body & Craft Orbital Info Drawer
	_info_panel = PanelContainer.new()
	_info_panel.anchor_left = 1.0
	_info_panel.anchor_right = 1.0
	_info_panel.anchor_top = 0.0
	_info_panel.anchor_bottom = 0.0
	_info_panel.offset_left = -292
	_info_panel.offset_right = -12
	_info_panel.offset_top = 48
	_info_panel.custom_minimum_size = Vector2(280, 0)
	_info_panel.add_theme_stylebox_override("panel", Hud.box(12, 10, 10, Color(0.04, 0.06, 0.11, 0.93)))
	_info_panel.visible = false
	add_child(_info_panel)

	var ivb := VBoxContainer.new()
	ivb.add_theme_constant_override("separation", 6)
	_info_panel.add_child(ivb)

	var ihdr := HBoxContainer.new()
	ihdr.add_theme_constant_override("separation", 4)
	ivb.add_child(ihdr)
	var tb0 := _bar_btn("PLANET INFO", "Celestial Body Physical & Atmosphere Data", Color(0.10, 0.24, 0.34), 104)
	tb0.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tb0.pressed.connect(func(): _set_info_tab(0))
	var tb1 := _bar_btn("ORBIT & CRAFT", "Precision 64-Bit Keplerian & Vessel Data", Color(0.10, 0.16, 0.24), 104)
	tb1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tb1.pressed.connect(func(): _set_info_tab(1))
	var ix := _bar_btn("X", "Close Info Panel", Color(0.32, 0.12, 0.14), 24)
	ix.pressed.connect(func(): set_info_open(false))
	ihdr.add_child(tb0)
	ihdr.add_child(tb1)
	ihdr.add_child(ix)
	_info_tab_btns = [tb0, tb1]

	_info_title = UITheme.make_label("TERRA", 15, Hud.CYAN)
	_info_title.add_theme_font_override("font", Hud.bold())
	ivb.add_child(_info_title)

	_info_body = RichTextLabel.new()
	_info_body.bbcode_enabled = true
	_info_body.fit_content = true
	_info_body.scroll_active = false
	_info_body.custom_minimum_size = Vector2(252, 160)
	_info_body.add_theme_font_size_override("normal_font_size", 12)
	ivb.add_child(_info_body)

	# 4. Crisp Floating Click Context Menu (Planet Click or Orbit Click!)
	_popup = PanelContainer.new()
	_popup.visible = false
	_popup.add_theme_stylebox_override("panel", Hud.box(8, 8, 8, Color(0.05, 0.08, 0.14, 0.96)))
	add_child(_popup)
	_popup_vbox = VBoxContainer.new()
	_popup_vbox.add_theme_constant_override("separation", 4)
	_popup.add_child(_popup_vbox)

	_refresh_filter_styles()


func _bar_btn(txt: String, tip: String, col: Color, min_w: int) -> Button:
	var b := Button.new()
	b.text = txt
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(min_w, 24)
	b.add_theme_font_size_override("font_size", 10)
	UITheme.style_button(b, col, col.lightened(0.42))
	return b


func set_map_active(enable: bool) -> void:
	visible = enable
	if not enable:
		close_popup()
		set_filters_open(false)
		_drag_mode = ""
		_hover_handle_id = ""
		_hover_marker_id = ""
		_hover_body_id = ""
		_hover_orbit = {"hit": false}
	else:
		_refresh_focus_label()
		_refresh_filter_styles()


func set_filters_open(open: bool) -> void:
	filters_open = open
	if _filter_drawer != null:
		_filter_drawer.visible = filters_open and visible
	if filters_open and info_open:
		set_info_open(false)


func set_info_open(open: bool, tab: int = -1) -> void:
	info_open = open
	if tab >= 0:
		_info_tab = tab
	_info_panel.visible = info_open and visible
	if info_open:
		if filters_open:
			set_filters_open(false)
		if flight != null and flight._menu_open:
			flight._set_menu_open(false)
	_refresh_filter_styles()
	_set_info_tab(_info_tab)


func _set_info_tab(tab: int) -> void:
	_info_tab = clampi(tab, 0, 1)
	for i in range(_info_tab_btns.size()):
		var on := (i == _info_tab)
		var col := Color(0.10, 0.30, 0.42) if on else Color(0.09, 0.13, 0.20)
		UITheme.style_button(_info_tab_btns[i], col, Hud.CYAN if on else Color(0.24, 0.34, 0.48))


func _toggle_filter(fid: String) -> void:
	SoundManager.play_sfx("click", -10.0)
	match fid:
		"orbits": map_view.show_orbits = not map_view.show_orbits
		"soi": map_view.show_soi = not map_view.show_soi
		"comm": map_view.show_commnet = not map_view.show_commnet
		"nodes": map_view.show_nodes = not map_view.show_nodes
		"flags": map_view.show_flags = not map_view.show_flags
		"nav":
			show_navball_in_map = not show_navball_in_map
			if flight != null:
				flight._navball_collapsed = not show_navball_in_map
				flight._apply_hud_visibility()
		"info": set_info_open(not info_open)
	_refresh_filter_styles()


func _refresh_filter_styles() -> void:
	var states := {
		"orbits": map_view.show_orbits if map_view != null else true,
		"soi": map_view.show_soi if map_view != null else true,
		"comm": map_view.show_commnet if map_view != null else true,
		"nodes": map_view.show_nodes if map_view != null else true,
		"flags": map_view.show_flags if map_view != null else true,
		"nav": show_navball_in_map,
		"info": info_open,
	}
	for fid in _filter_btns:
		var on: bool = bool(states.get(fid, false))
		var col := Color(0.10, 0.32, 0.42) if on else Color(0.07, 0.10, 0.16)
		var border := Hud.CYAN if on else Color(0.22, 0.30, 0.40)
		if fid == "comm" and on:
			col = Color(0.08, 0.30, 0.18)
			border = Hud.GREEN
		elif fid == "info" and on:
			col = Color(0.32, 0.24, 0.08)
			border = Hud.AMBER
		UITheme.style_button(_filter_btns[fid], col, border)


func _cycle_focus(dir: int) -> void:
	if map_view == null:
		return
	map_view.cycle_focus(dir)
	_refresh_focus_label()
	SoundManager.play_sfx("click", -10.0, 1.08 if dir > 0 else 0.92)


func _refresh_focus_label() -> void:
	if _focus_lbl == null or map_view == null:
		return
	if map_view.focus_body_id == "ship":
		_focus_lbl.text = "FOCUS: CRAFT"
	elif flight != null and flight.solar != null and flight.solar.bodies.has(map_view.focus_body_id):
		_focus_lbl.text = "FOCUS: " + flight.solar.bodies[map_view.focus_body_id].display_name.to_upper()
	else:
		_focus_lbl.text = "FOCUS: " + map_view.focus_body_id.to_upper()


func close_popup() -> void:
	if _popup != null:
		_popup.visible = false


func _open_popup(scr_pos: Vector2, title_txt: String, title_col: Color, actions: Array) -> void:
	for c in _popup_vbox.get_children():
		_popup_vbox.remove_child(c)
		c.queue_free()
	var tl := UITheme.make_label(title_txt, 11, title_col)
	tl.add_theme_font_override("font", Hud.bold())
	_popup_vbox.add_child(tl)
	for act in actions:
		var ab := _bar_btn(str(act[0]), "", act[1], 132)
		ab.custom_minimum_size = Vector2(138, 26)
		ab.add_theme_font_size_override("font_size", 11)
		var cb: Callable = act[2]
		ab.pressed.connect(func():
			close_popup()
			cb.call()
		)
		_popup_vbox.add_child(ab)
	_popup.reset_size()
	var vp := get_viewport().get_visible_rect().size
	var sz := _popup.get_combined_minimum_size()
	var px := clampf(scr_pos.x + 12.0, 12.0, maxf(vp.x - sz.x - 16.0, 12.0))
	var py := clampf(scr_pos.y - 12.0, 52.0, maxf(vp.y - sz.y - 68.0, 52.0))
	_popup.position = Vector2(px, py)
	_popup.visible = true


## Called every frame from FlightController while map_mode == true!
func update_overlay(delta: float) -> void:
	if not visible or map_view == null or not map_view.active or flight == null:
		return

	_refresh_focus_label()

	# Continuous smooth quadratic Delta-V dragging while pulling a Maneuver Gizmo handle!
	if _drag_mode == "handle" and planner != null and planner.has_node:
		var pull_norm := clampf(_drag_pull_px / 48.0, 0.0, 3.0)
		if pull_norm > 0.04:
			var rate_mps: float = (pull_norm * pull_norm * 42.0 + pull_norm * 6.0) * delta
			_apply_handle_delta(_drag_handle_id, rate_mps)

	_rebuild_markers()
	_rebuild_gizmo()
	if info_open:
		_refresh_info_panel()
	_canvas.queue_redraw()


func _project(world_pt: Vector3) -> Dictionary:
	var cam := map_view.map_camera
	if cam == null or cam.is_position_behind(world_pt):
		return {"ok": false, "pos": Vector2.ZERO}
	return {"ok": true, "pos": cam.unproject_position(world_pt)}


func _rebuild_markers() -> void:
	_markers.clear()
	if not map_view.show_nodes:
		return
	var dom := map_view.last_dom_body
	var orb := map_view.last_ship_orb
	if dom == null or not orb.get("valid", false):
		return
	var dom_p := map_view.last_dom_map_pos
	var sc := MapView.MAP_SCALE
	var sim_t: float = flight.sim_time

	# 1. Primary Orbit Ap & Pe Markers
	if is_finite(float(orb["ap_alt"])) and float(orb["ap_alt"]) > 180.0 and float(orb["r_ap"]) <= dom.soi_radius * 1.02:
		var pr := _project(dom_p + (orb["ap_pos"] as Vector3) * sc)
		if pr["ok"]:
			_markers.append({
				"id": "ap", "tag": "Ap", "shape": "teardrop", "col": Color(0.28, 0.90, 1.0),
				"pos": pr["pos"],
				"title": "Apoapsis",
				"lines": [
					"Alt: %s" % _fmt_alt(float(orb["ap_alt"])),
					"T-%s  |  %.0f m/s" % [_fmt_eta(float(orb.get("time_to_ap", INF))), float(orb.get("v_ap", 0.0))],
				],
			})

	if float(orb["pe_alt"]) >= 0.0:
		var pr_pe := _project(dom_p + (orb["pe_pos"] as Vector3) * sc)
		if pr_pe["ok"]:
			var in_atmo_warn: String = "  (ATMO)" if (dom.has_atmosphere and float(orb["pe_alt"]) < dom.atmo_height) else ""
			_markers.append({
				"id": "pe", "tag": "Pe", "shape": "teardrop", "col": Color(1.0, 0.74, 0.22),
				"pos": pr_pe["pos"],
				"title": "Periapsis" + in_atmo_warn,
				"lines": [
					"Alt: %s" % _fmt_alt(float(orb["pe_alt"])),
					"T-%s  |  %.0f m/s" % [_fmt_eta(float(orb.get("time_to_pe", INF))), float(orb.get("v_pe", 0.0))],
				],
			})

	# 2. Suborbital Surface Impact Crosshair!
	var imp := map_view.last_impact
	if imp.get("valid", false):
		var pr_i := _project(dom_p + (imp["pos"] as Vector3) * sc)
		if pr_i["ok"]:
			_markers.append({
				"id": "impact", "tag": "IMP", "shape": "cross", "col": Color(1.0, 0.34, 0.30),
				"pos": pr_i["pos"],
				"title": "%s Impact" % dom.display_name,
				"lines": ["Surface Touchdown", "T-%s" % _fmt_eta(float(imp["dt"]))],
			})

	# 3. Post-Maneuver Predicted mAp & mPe Markers (Gold)
	var morb := map_view.last_maneuver_orb
	if morb.get("valid", false) and planner != null and planner.has_node:
		var node_dt: float = maxf(planner.node_sim_time - sim_t, 0.0)
		if is_finite(float(morb["ap_alt"])) and float(morb["ap_alt"]) > 180.0 and float(morb["r_ap"]) <= dom.soi_radius * 1.02:
			var pr_ma := _project(dom_p + (morb["ap_pos"] as Vector3) * sc)
			if pr_ma["ok"]:
				_markers.append({
					"id": "map", "tag": "mAp", "shape": "diamond", "col": Color(1.0, 0.84, 0.32),
					"pos": pr_ma["pos"],
					"title": "Planned Apoapsis",
					"lines": ["Alt: %s" % _fmt_alt(float(morb["ap_alt"])), "T-%s" % _fmt_eta(node_dt + float(morb.get("time_to_ap", 0.0)))],
				})
		if float(morb["pe_alt"]) >= 0.0:
			var pr_mp := _project(dom_p + (morb["pe_pos"] as Vector3) * sc)
			if pr_mp["ok"]:
				_markers.append({
					"id": "mpe", "tag": "mPe", "shape": "diamond", "col": Color(1.0, 0.68, 0.20),
					"pos": pr_mp["pos"],
					"title": "Planned Periapsis",
					"lines": ["Alt: %s" % _fmt_alt(float(morb["pe_alt"])), "T-%s" % _fmt_eta(node_dt + float(morb.get("time_to_pe", 0.0)))],
				})

	# 4. Target Ascending Node (AN) & Descending Node (DN) with Relative Inclination!
	var andn := map_view.last_an_dn
	if andn.get("valid", false):
		var rel_i: float = float(andn.get("rel_inc_deg", 0.0))
		if bool(andn.get("an_valid", false)):
			var pr_an := _project(dom_p + (andn["an_pos"] as Vector3) * sc)
			if pr_an["ok"]:
				_markers.append({
					"id": "an", "tag": "AN", "shape": "tri_up", "col": Color(0.54, 0.96, 0.32),
					"pos": pr_an["pos"],
					"title": "Ascending Node",
					"lines": ["Rel. Inclination: %.1f°" % rel_i, "T-%s" % _fmt_eta(float(andn["time_to_an"]))],
				})
		if bool(andn.get("dn_valid", false)):
			var pr_dn := _project(dom_p + (andn["dn_pos"] as Vector3) * sc)
			if pr_dn["ok"]:
				_markers.append({
					"id": "dn", "tag": "DN", "shape": "tri_down", "col": Color(0.54, 0.96, 0.32),
					"pos": pr_dn["pos"],
					"title": "Descending Node",
					"lines": ["Rel. Inclination: -%.1f°" % rel_i, "T-%s" % _fmt_eta(float(andn["time_to_dn"]))],
				})

	# 5. Closest Approach (CA) Paired Markers (Ship & Target positions at min separation!)
	var ca := map_view.last_ca
	var patch := map_view.last_patch
	var has_enc: bool = patch.get("has_patch", false) and str(patch.get("kind", "")) == "ENCOUNTER"
	if ca.get("valid", false) and not has_enc:
		var t_off: float = maxf(planner.node_sim_time - sim_t, 0.0) if (planner != null and planner.has_node) else 0.0
		var dt_tot: float = t_off + float(ca["dt_ca"])
		var tb: CelestialBody = ca["target_body"]
		var pr_s := _project(dom_p + (ca["ship_pos_rel"] as Vector3) * sc)
		if pr_s["ok"]:
			_markers.append({
				"id": "ca_ship", "tag": "CA", "shape": "chevron", "col": Color(1.0, 0.54, 0.16),
				"pos": pr_s["pos"],
				"title": "Closest Approach (%s)" % tb.display_name,
				"lines": ["Separation: %s" % _fmt_alt(float(ca["sep_alt_m"])), "T-%s" % _fmt_eta(dt_tot)],
			})
		var pr_t := _project(dom_p + (ca["target_pos_rel"] as Vector3) * sc)
		if pr_t["ok"]:
			_markers.append({
				"id": "ca_tgt", "tag": "TGT", "shape": "chevron", "col": Color(1.0, 0.38, 0.78),
				"pos": pr_t["pos"],
				"title": "%s at Closest Approach" % tb.display_name,
				"lines": ["Separation: %s" % _fmt_alt(float(ca["sep_alt_m"])), "T-%s" % _fmt_eta(dt_tot)],
			})

	# 6. Patched Conics Transition Markers: SOI Encounter Entry + Encounter Periapsis OR SOI Escape!
	if patch.get("has_patch", false):
		var t_off_p: float = maxf(planner.node_sim_time - sim_t, 0.0) if (planner != null and planner.has_node) else 0.0
		var p_body: CelestialBody = patch["patch_body"]
		var dt_tr: float = t_off_p + float(patch["dt_transition"])
		var pr_tr := _project(dom_p + (patch["transition_pos_rel"] as Vector3) * sc)
		if str(patch["kind"]) == "ENCOUNTER":
			if pr_tr["ok"]:
				_markers.append({
					"id": "enc_in", "tag": "ENC", "shape": "diamond", "col": Color(0.95, 0.36, 1.0),
					"pos": pr_tr["pos"],
					"title": "%s Encounter!" % p_body.display_name,
					"lines": ["SOI Entry", "T-%s" % _fmt_eta(dt_tr)],
				})
			var p_orb: Dictionary = patch["patch_orb"]
			var p_anchor := OrbitalMath.to_vec3(OrbitalMath.sub64(p_body.pos_d, map_view.current_origin_d)) * sc
			var pr_epe := _project(p_anchor + (p_orb["pe_pos"] as Vector3) * sc)
			if pr_epe["ok"]:
				_markers.append({
					"id": "enc_pe", "tag": "ePe", "shape": "teardrop", "col": Color(0.98, 0.56, 1.0),
					"pos": pr_epe["pos"],
					"title": "%s Encounter Pe" % p_body.display_name,
					"lines": [
						"Alt: %s" % _fmt_alt(float(p_orb["pe_alt"])),
						"T-%s" % _fmt_eta(dt_tr + (float(p_orb["time_to_pe"]) if is_finite(float(p_orb["time_to_pe"])) else 0.0)),
					],
				})
		else:
			if pr_tr["ok"]:
				_markers.append({
					"id": "soi_esc", "tag": "ESC", "shape": "chevron", "col": Color(0.48, 0.68, 1.0),
					"pos": pr_tr["pos"],
					"title": "%s SOI Escape" % dom.display_name,
					"lines": ["-> %s Orbit" % p_body.display_name, "T-%s" % _fmt_eta(dt_tr)],
				})


func _rebuild_gizmo() -> void:
	_gizmo_handles.clear()
	_gizmo_mini_btns.clear()
	_gizmo_visible = false
	if planner == null or not planner.has_node or map_view.last_dom_body == null:
		return
	var node_rel: Vector3 = planner.node_rel_pos
	if node_rel.length() < 1.0:
		return
	var w_center: Vector3 = map_view.last_dom_map_pos + node_rel * MapView.MAP_SCALE
	var pc := _project(w_center)
	if not pc["ok"]:
		return
	_gizmo_visible = true
	_gizmo_center = pc["pos"]

	# Project node's true 3D orbital frame (Prograde, Normal, Radial) cleanly onto 2D screen directions!
	var dom := map_view.last_dom_body
	var dt_prop: float = maxf(planner.node_sim_time - flight.sim_time, 0.0)
	var st := OrbitalMath.propagate_orbit_state(map_view.last_ship_orb, dom.mu, dt_prop)
	if not st.get("valid", false):
		return
	var pro_h: Vector3 = st["pro_hat"]
	var norm_h: Vector3 = st["norm_hat"]
	var rad_h: Vector3 = st["rad_hat"]
	var step_w: float = maxf(map_view.cam_dist * 0.04, 1.0)

	var defs := [
		["pro",  pro_h,  Color(0.32, 0.96, 0.36), "Prograde (+dV)"],
		["ret", -pro_h,  Color(0.84, 0.92, 0.24), "Retrograde (-dV)"],
		["nrm",  norm_h, Color(0.82, 0.42, 1.00), "Normal (+Incl)"],
		["anm", -norm_h, Color(0.68, 0.30, 0.92), "Anti-Normal (-Incl)"],
		["rad",  rad_h,  Color(0.24, 0.88, 1.00), "Radial Out"],
		["rin", -rad_h,  Color(0.18, 0.72, 0.90), "Radial In"],
	]
	var raw_dirs: Array[Vector2] = []
	for idx in range(defs.size()):
		var d = defs[idx]
		var wp: Vector3 = w_center + (d[1] as Vector3) * step_w
		var pp := _project(wp)
		var dir2: Vector2
		if pp["ok"] and (pp["pos"] as Vector2).distance_to(_gizmo_center) > 2.0:
			dir2 = ((pp["pos"] as Vector2) - _gizmo_center).normalized()
		else:
			var ang: float = TAU * float(idx) / 6.0
			dir2 = Vector2(cos(ang), sin(ang))
		raw_dirs.append(dir2)

	# Keep opposite handle pairs strictly antipodal & enforce minimum 34° screen separation so no two handles overlap!
	var pair_angs: Array[float] = [
		atan2(raw_dirs[0].y, raw_dirs[0].x),
		atan2(raw_dirs[2].y, raw_dirs[2].x),
		atan2(raw_dirs[4].y, raw_dirs[4].x),
	]
	const MIN_SEP: float = 0.58 # ~33 degrees minimum separation between any two handle axes
	for _pass in range(4):
		for a_i in range(3):
			for b_i in range(a_i + 1, 3):
				var diff: float = wrapf(pair_angs[b_i] - pair_angs[a_i], -PI * 0.5, PI * 0.5)
				if absf(diff) < MIN_SEP:
					var push: float = (MIN_SEP - absf(diff)) * 0.52 * (1.0 if diff >= 0.0 else -1.0)
					pair_angs[a_i] -= push
					pair_angs[b_i] += push
	var sep_dirs: Array[Vector2] = [
		Vector2(cos(pair_angs[0]), sin(pair_angs[0])),
		Vector2(-cos(pair_angs[0]), -sin(pair_angs[0])),
		Vector2(cos(pair_angs[1]), sin(pair_angs[1])),
		Vector2(-cos(pair_angs[1]), -sin(pair_angs[1])),
		Vector2(cos(pair_angs[2]), sin(pair_angs[2])),
		Vector2(-cos(pair_angs[2]), -sin(pair_angs[2])),
	]

	for idx in range(defs.size()):
		var d = defs[idx]
		var dir2: Vector2 = sep_dirs[idx]
		var stem_len: float = 46.0
		if _drag_mode == "handle" and _drag_handle_id == str(d[0]):
			stem_len += clampf(_drag_pull_px, 0.0, 72.0)
		_gizmo_handles.append({
			"id": str(d[0]),
			"pos": _gizmo_center + dir2 * stem_len,
			"dir2": dir2,
			"col": d[2],
			"label": str(d[3]),
		})

	# Compact KSP utility buttons right below the gizmo: [-O] [+O] [X]
	var by := _gizmo_center.y + 64.0
	var bx := _gizmo_center.x
	_gizmo_mini_btns = [
		{"id": "orb_prev", "rect": Rect2(bx - 48, by, 28, 20), "label": "-O", "col": Color(0.24, 0.44, 0.62)},
		{"id": "orb_next", "rect": Rect2(bx - 16, by, 28, 20), "label": "+O", "col": Color(0.24, 0.52, 0.36)},
		{"id": "del_node", "rect": Rect2(bx + 16, by, 26, 20), "label": "X",  "col": Color(0.68, 0.20, 0.20)},
	]


func _apply_handle_delta(hid: String, delta_mps: float) -> void:
	if planner == null or not planner.has_node:
		return
	match hid:
		"pro": planner.adjust_dv_direct(delta_mps, 0.0, 0.0)
		"ret": planner.adjust_dv_direct(-delta_mps, 0.0, 0.0)
		"nrm": planner.adjust_dv_direct(0.0, delta_mps, 0.0)
		"anm": planner.adjust_dv_direct(0.0, -delta_mps, 0.0)
		"rad": planner.adjust_dv_direct(0.0, 0.0, delta_mps)
		"rin": planner.adjust_dv_direct(0.0, 0.0, -delta_mps)


## Handles mouse input on the Map Vector Canvas (gizmo drag, scroll micro-tuning, orbit & planet clicking!).
func handle_canvas_input(event: InputEvent) -> void:
	if not visible or map_view == null or not map_view.active:
		return

	if event is InputEventMouseMotion:
		_mouse_pos = event.position
		if _lmb_down and _mouse_pos.distance_to(_lmb_down_pos) > 5.0:
			_lmb_moved = true

		if _drag_mode == "handle":
			for h in _gizmo_handles:
				if str(h["id"]) == _drag_handle_id:
					var rel: Vector2 = _mouse_pos - _gizmo_center
					_drag_pull_px = maxf(rel.dot(h["dir2"] as Vector2) - 36.0, 0.0)
					break
			_canvas.accept_event()
			return
		elif _drag_mode == "slide_node":
			# Drag the central gizmo ring smoothly along the orbit curve to change node time!
			var hit := _pick_orbit_at(_mouse_pos, 48.0)
			if hit.get("hit", false) and planner != null and planner.has_node:
				planner.set_node_time(flight.sim_time + maxf(float(hit["dt_ahead"]), 2.0))
			_canvas.accept_event()
			return

		_update_hover(_mouse_pos)
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_mouse_pos = mb.position

		# Scroll wheel micro-tuning while hovering ANY of the 6 maneuver handles!
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_update_hover(_mouse_pos)
			if _hover_handle_id != "" and planner != null and planner.has_node:
				var sign_w: float = 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				var step_dv: float = 0.25 if Input.is_key_pressed(KEY_SHIFT) else 1.5
				_apply_handle_delta(_hover_handle_id, sign_w * step_dv)
				_canvas.accept_event()
				return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_lmb_down = true
				_lmb_down_pos = mb.position
				_lmb_moved = false
				_update_hover(mb.position)

				# 1. Check Maneuver Gizmo mini buttons (-O / +O / X)
				if _hover_mini_id != "" and planner != null and planner.has_node:
					_handle_mini_btn(_hover_mini_id)
					_lmb_down = false
					_canvas.accept_event()
					return

				# 2. Check 6 Maneuver Gizmo Handles -> start smooth drag!
				if _hover_handle_id != "" and planner != null and planner.has_node:
					_drag_mode = "handle"
					_drag_handle_id = _hover_handle_id
					_drag_pull_px = 0.0
					close_popup()
					SoundManager.play_sfx("click", -12.0, 1.12)
					_canvas.accept_event()
					return

				# 3. Check Maneuver Gizmo Central Ring -> start dragging node along orbit!
				if _gizmo_visible and mb.position.distance_to(_gizmo_center) <= 22.0 and planner != null and planner.has_node:
					_drag_mode = "slide_node"
					close_popup()
					SoundManager.play_sfx("click", -12.0)
					_canvas.accept_event()
					return
			else:
				var was_drag: String = _drag_mode
				_drag_mode = ""
				_drag_handle_id = ""
				_drag_pull_px = 0.0
				var was_moved := _lmb_moved
				_lmb_down = false
				if flight != null:
					flight._cam_orbiting = false
				if was_drag != "":
					_canvas.accept_event()
					return
				if not was_moved:
					# Clean non-drag left click on Map!
					_handle_map_click(mb.position)
					return

		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			# Right-click on a marker pins/unpins it cleanly; right-click on gizmo deletes node!
			_update_hover(mb.position)
			if _hover_marker_id != "":
				_toggle_pin(_hover_marker_id)
				_canvas.accept_event()
				return
			if _gizmo_visible and mb.position.distance_to(_gizmo_center) <= 22.0 and planner != null and planner.has_node:
				planner.clear_node()
				SoundManager.play_sfx("click", -10.0, 0.85)
				_canvas.accept_event()
				return
			close_popup()


func _handle_mini_btn(mid: String) -> void:
	if planner == null or not planner.has_node:
		return
	var per: float = float(map_view.last_ship_orb.get("period", 0.0))
	match mid:
		"orb_next":
			if per > 5.0 and is_finite(per):
				planner.step_node_orbit(1, per)
				SoundManager.play_sfx("click", -10.0, 1.18)
		"orb_prev":
			if per > 5.0 and is_finite(per):
				planner.step_node_orbit(-1, per)
				SoundManager.play_sfx("click", -10.0, 0.90)
		"del_node":
			planner.clear_node()
			SoundManager.play_sfx("click", -10.0, 0.82)


func _toggle_pin(mid: String) -> void:
	if _pinned_ids.has(mid):
		_pinned_ids.erase(mid)
	else:
		_pinned_ids[mid] = true
	SoundManager.play_sfx("click", -12.0, 1.15)
	_canvas.queue_redraw()


func _handle_map_click(scr: Vector2) -> void:
	_update_hover(scr)

	# 1. Clicked an Orbital Marker (Ap, Pe, AN, DN, CA, Enc, Esc, Impact) -> Pin/Unpin readout!
	if _hover_marker_id != "":
		_toggle_pin(_hover_marker_id)
		close_popup()
		_canvas.accept_event()
		return

	# 2. Clicked a Planet or Moon -> KSP Focus / Set Target / Planet Info Popup!
	var hit_bid := _pick_body_at(scr)
	if hit_bid != "":
		var b: CelestialBody = flight.solar.bodies[hit_bid]
		var is_tgt: bool = (flight.target_body != null and flight.target_body.id == hit_bid)
		var cb_focus := func() -> void:
			map_view.focus_body(hit_bid)
			_refresh_focus_label()
			SoundManager.play_sfx("click", -9.0)
		var cb_info := func() -> void:
			map_view.focus_body(hit_bid)
			_refresh_focus_label()
			set_info_open(true, 0)
			SoundManager.play_sfx("click", -9.0)
		var acts: Array = [["Focus View", Color(0.10, 0.28, 0.40), cb_focus]]
		if not b.is_star:
			if is_tgt:
				var cb_clr := func() -> void:
					flight.clear_target_body()
				acts.append(["Unset Target", Color(0.38, 0.16, 0.22), cb_clr])
			else:
				var cb_set := func() -> void:
					flight._select_target_body(hit_bid)
				acts.append(["Set as Target", Color(0.42, 0.14, 0.38), cb_set])
		acts.append(["Planet Info", Color(0.14, 0.22, 0.32), cb_info])
		_open_popup(scr, b.display_name.to_upper() + "  (" + b.subtitle + ")", b.map_color.lightened(0.25), acts)
		SoundManager.play_sfx("click", -10.0)
		_canvas.accept_event()
		return

	# 3. Clicked directly on the Ship's Orbit Line -> KSP Add Maneuver / Warp Here Popup!
	var hit_orb := _pick_orbit_at(scr, 18.0)
	if hit_orb.get("hit", false) and flight.vessel.state == RocketVessel.VesselState.FLYING:
		var dt_click: float = float(hit_orb["dt_ahead"])
		var target_t: float = flight.sim_time + maxf(dt_click, 2.0)
		var alt_txt: String = _fmt_alt(float(hit_orb["alt_m"]))
		var cb_add_man := func() -> void:
			if planner != null:
				planner.create_node_at_time(target_t)
				SoundManager.play_sfx("science", -9.0, 1.15)
		var cb_warp_here := func() -> void:
			if planner != null:
				planner.warp_to_sim_time(target_t, "ORBIT POINT")
		var acts_o: Array = [
			["Add Maneuver", Color(0.46, 0.32, 0.08), cb_add_man],
			["Warp Here (T-%s)" % _fmt_eta(dt_click), Color(0.12, 0.32, 0.44), cb_warp_here],
		]
		_open_popup(scr, "ORBIT  •  ALT %s  •  T-%s" % [alt_txt, _fmt_eta(dt_click)], Hud.CYAN, acts_o)
		SoundManager.play_sfx("click", -10.0)
		_canvas.accept_event()
		return

	close_popup()


func _update_hover(scr: Vector2) -> void:
	_hover_mini_id = ""
	for mb in _gizmo_mini_btns:
		if (mb["rect"] as Rect2).has_point(scr):
			_hover_mini_id = str(mb["id"])
			break

	_hover_handle_id = ""
	if _hover_mini_id == "" and _gizmo_visible:
		var best_hd := 18.0
		for h in _gizmo_handles:
			var d := scr.distance_to(h["pos"] as Vector2)
			if d < best_hd:
				best_hd = d
				_hover_handle_id = str(h["id"])

	_hover_marker_id = ""
	if _hover_handle_id == "" and _hover_mini_id == "":
		var best_md := 18.0
		for m in _markers:
			var d := scr.distance_to(m["pos"] as Vector2)
			if d < best_md:
				best_md = d
				_hover_marker_id = str(m["id"])

	_hover_body_id = ""
	if _hover_handle_id == "" and _hover_marker_id == "" and _hover_mini_id == "" and not _popup.visible:
		_hover_body_id = _pick_body_at(scr)
		if _hover_body_id == "":
			_hover_orbit = _pick_orbit_at(scr, 14.0)
		else:
			_hover_orbit = {"hit": false}
	else:
		_hover_orbit = {"hit": false}


func _pick_body_at(scr: Vector2) -> String:
	var cam := map_view.map_camera
	if cam == null or flight == null or flight.solar == null:
		return ""
	var best_bid := ""
	var best_d := 99999.0
	var vp_h := get_viewport().get_visible_rect().size.y
	var tan_half_fov := tan(deg_to_rad(cam.fov * 0.5))
	for bid in flight.solar.body_order:
		var info := map_view.get_body_visual_info(bid)
		if not info.get("valid", false):
			continue
		var wp: Vector3 = info["pos"]
		if cam.is_position_behind(wp):
			continue
		var sp := cam.unproject_position(wp)
		# Compute screen pixel radius of the globe (generous 24px min so distant worlds are easy to click!)
		var cam_d := maxf(cam.position.distance_to(wp), 1.0)
		var r_px: float = (float(info["vis_radius"]) / (cam_d * tan_half_fov)) * (vp_h * 0.5)
		var hit_r: float = clampf(maxf(r_px, 24.0), 24.0, 110.0)
		var d := scr.distance_to(sp)
		var hit_here: bool = d <= hit_r

		# Also allow clicking directly on the planet's floating 3D name label!
		if not hit_here and map_view.body_nodes.has(bid):
			var node: Node3D = map_view.body_nodes[bid]
			if node.get_child_count() > 1 and node.get_child(1) is Label3D:
				var lbl := node.get_child(1) as Label3D
				if lbl.visible and not cam.is_position_behind(lbl.global_position):
					var k_lbl: float = 0.0012 * vp_h / (2.0 * tan_half_fov)
					var l_mid: Vector2 = cam.unproject_position(lbl.global_position) - Vector2(0.0, lbl.offset.y * k_lbl)
					var l_sz := Vector2(maxf(lbl.text.length() * lbl.font_size * 0.62, 42.0), lbl.font_size * 1.4) * k_lbl
					if Rect2(l_mid - l_sz * 0.5, l_sz).has_point(scr):
						hit_here = true
						d = minf(d, scr.distance_to(l_mid))

		if hit_here and d < best_d:
			best_d = d
			best_bid = bid
	return best_bid


func _pick_orbit_at(scr: Vector2, max_px: float = 18.0) -> Dictionary:
	var dom := map_view.last_dom_body
	var orb := map_view.last_ship_orb
	if dom == null or not orb.get("valid", false):
		return {"hit": false}
	return OrbitalMath.find_nearest_orbit_point(
		orb, dom.mu, dom.soi_radius, dom.radius,
		map_view.map_camera, map_view.last_dom_map_pos, MapView.MAP_SCALE, scr, max_px
	)


func _refresh_info_panel() -> void:
	if _info_body == null or flight == null:
		return
	if _info_tab == 0:
		# KSP Celestial Body Knowledge Base!
		var b := map_view.get_focused_body(flight.dominant_body)
		if b == null:
			return
		_info_title.text = "%s  —  %s" % [b.display_name.to_upper(), b.subtitle]
		var v_esc: float = sqrt(2.0 * b.mu / maxf(b.radius, 1.0))
		var v_low: float = sqrt(b.mu / maxf(b.radius + maxf(b.atmo_height, 500.0), 1.0))
		var atmo_str: String
		if b.has_atmosphere:
			var sl_s := b.get_atmosphere_sample(0.0)
			atmo_str = (
				"[color=#5cd6ff]Atmosphere:[/color]  %s (4 Layers)\n" % _fmt_alt(b.atmo_height)
				+ "  Sea-Level Pressure: [b]%.2f atm[/b]\n" % float(sl_s["pressure_atm"])
				+ "  Sea-Level Density: [b]%.3f kg/m³[/b]\n" % float(sl_s["density"])
				+ "  Surface Temp: [b]%.0f K[/b]  •  Mach 1: [b]%.0f m/s[/b]\n" % [float(sl_s["temp_k"]), float(sl_s["speed_of_sound"])]
			)
		else:
			atmo_str = "[color=#94a8bc]Atmosphere:[/color]  None (Vacuum)\n"
		var soi_str := "Infinite (Central Star)" if b.is_star else _fmt_alt(b.soi_radius)
		var ocean_str := "Yes (Liquid Ocean)" if b.has_ocean else ("Gas Giant" if b.is_gas else "Dry Surface")
		_info_body.text = (
			"[color=#94b0cc]Radius:[/color]  [b]%s[/b]\n" % _fmt_alt(b.radius)
			+ "[color=#94b0cc]Surface Gravity:[/color]  [b]%.2f m/s²[/b] (%.2f g)\n" % [b.gravity_surface, b.gravity_surface / 9.81]
			+ "[color=#94b0cc]Escape Velocity:[/color]  [b]%.0f m/s[/b]\n" % v_esc
			+ "[color=#94b0cc]Low Orbit Speed:[/color]  [b]%.0f m/s[/b]\n" % v_low
			+ "[color=#94b0cc]SOI Radius:[/color]  [b]%s[/b]\n" % soi_str
			+ "[color=#94b0cc]Surface:[/color]  [b]%s[/b]\n" % ocean_str
			+ atmo_str
			+ "[color=#ffd45c]Science Multiplier:[/color]  [b]×%.1f[/b]" % b.science_multiplier
		)
	else:
		# KSP Precision 64-Bit Orbit & Craft Telemetry Tab!
		var orb := map_view.last_ship_orb
		var dom := map_view.last_dom_body
		var v: RocketVessel = flight.vessel
		_info_title.text = "ORBIT & CRAFT  •  %s" % (dom.display_name.to_upper() if dom != null else "")
		var ap_s := "--"
		var pe_s := "--"
		var sma_s := "--"
		var per_s := "--"
		var inc_s := "--"
		var ecc_s := "--"
		if orb.get("valid", false) and v.state == RocketVessel.VesselState.FLYING:
			ap_s = "ESCAPE" if not is_finite(float(orb["ap_alt"])) else "%s (T-%s)" % [_fmt_alt(float(orb["ap_alt"])), _fmt_eta(float(orb.get("time_to_ap", INF)))]
			pe_s = "%s (T-%s)" % [_fmt_alt(float(orb["pe_alt"])), _fmt_eta(float(orb.get("time_to_pe", INF)))]
			sma_s = _fmt_alt(float(orb["sma"])) if is_finite(float(orb["sma"])) else "Hyperbolic"
			per_s = _fmt_eta(float(orb["period"])) if float(orb["period"]) > 0.0 else "Open"
			inc_s = "%.2f°" % float(orb["inc_deg"])
			ecc_s = "%.4f" % float(orb["ecc"])
		var tgt_txt := ""
		if map_view.last_an_dn.get("valid", false):
			tgt_txt += "[color=#88f048]Target Rel. Inc:[/color]  [b]%.2f°[/b]\n" % float(map_view.last_an_dn["rel_inc_deg"])
		if map_view.last_patch.get("has_patch", false) and str(map_view.last_patch["kind"]) == "ENCOUNTER":
			var eb: CelestialBody = map_view.last_patch["patch_body"]
			var eorb: Dictionary = map_view.last_patch["patch_orb"]
			tgt_txt += "[color=#f264ff]Encounter:[/color]  [b]%s (Pe %s)[/b]\n" % [eb.display_name, _fmt_alt(float(eorb["pe_alt"]))]
		elif map_view.last_ca.get("valid", false):
			tgt_txt += "[color=#ff922e]Closest Approach:[/color]  [b]%s[/b]\n" % _fmt_alt(float(map_view.last_ca["sep_alt_m"]))
		var comm_s := "OCCLUDED" if v.comm_occluded else "%s (%d%%)" % [v.comm_link_status, int(round(v.comm_signal_strength * 100.0))]
		_info_body.text = (
			"[color=#3ce0ff]Apoapsis:[/color]  [b]%s[/b]\n" % ap_s
			+ "[color=#ffb838]Periapsis:[/color]  [b]%s[/b]\n" % pe_s
			+ "[color=#94b0cc]Semi-Major Axis:[/color]  [b]%s[/b]\n" % sma_s
			+ "[color=#94b0cc]Eccentricity / Inc:[/color]  [b]%s  |  %s[/b]\n" % [ecc_s, inc_s]
			+ "[color=#94b0cc]Orbital Period:[/color]  [b]%s[/b]\n" % per_s
			+ tgt_txt
			+ "[color=#48f088]CommNet Link:[/color]  [b]%s[/b]\n" % comm_s
			+ "[color=#94b0cc]Craft Mass / Δv:[/color]  [b]%.1f t  |  %.0f m/s[/b]" % [v.total_mass, v.remaining_dv]
		)


## Renders all crisp KSP 2D vector markers, pinned callout cards, hover orbit cursor & 6-handle maneuver gizmo!
func draw_overlay(c: Control) -> void:
	if not visible or map_view == null or not map_view.active:
		return
	var font := ThemeDB.fallback_font

	# 0. Hover reticle around a clickable Planet/Moon in 3D space (click -> Focus / Set as Target / Info!)
	if _hover_body_id != "" and not _popup.visible:
		var b_inf := map_view.get_body_visual_info(_hover_body_id)
		if b_inf.get("valid", false):
			var b_pr := _project(b_inf["pos"] as Vector3)
			if b_pr["ok"]:
				var b_obj: CelestialBody = b_inf["body"]
				var bp: Vector2 = b_pr["pos"]
				var cam_d := maxf(map_view.map_camera.position.distance_to(b_inf["pos"] as Vector3), 1.0)
				var vp_h := c.get_viewport_rect().size.y
				var r_px := clampf((float(b_inf["vis_radius"]) / (cam_d * tan(deg_to_rad(map_view.map_camera.fov * 0.5)))) * (vp_h * 0.5) + 6.0, 18.0, 108.0)
				var bc: Color = b_obj.map_color.lightened(0.22)
				c.draw_arc(bp, r_px, 0.0, TAU, 36, Color(bc.r, bc.g, bc.b, 0.72), 1.8, true)
				_draw_tag_box(c, font, bp + Vector2(r_px * 0.72 + 8.0, -18.0), b_obj.display_name + "  •  Click: Focus / Target", [], bc)

	# 1. Hover bead along ship's orbit line ("Click to Add Maneuver / Warp Here")
	if _hover_orbit.get("hit", false):
		var hp: Vector2 = _hover_orbit["screen_pos"]
		c.draw_circle(hp, 6.5, Color(0.28, 0.94, 1.0, 0.30))
		c.draw_arc(hp, 6.5, 0.0, TAU, 20, Color(0.35, 0.96, 1.0, 0.95), 1.8, true)
		c.draw_circle(hp, 2.5, Color(1.0, 1.0, 1.0, 0.95))
		var htxt := "Alt %s  •  T-%s  (Click)" % [_fmt_alt(float(_hover_orbit["alt_m"])), _fmt_eta(float(_hover_orbit["dt_ahead"]))]
		_draw_tag_box(c, font, hp + Vector2(12, -16), htxt, [], Color(0.30, 0.92, 1.0))

	# 2. Orbital Node Markers (Ap, Pe, AN, DN, CA, Enc, Esc, Impact) + Pinned/Hovered Readout Cards!
	for m in _markers:
		var mid: String = str(m["id"])
		var mp: Vector2 = m["pos"]
		var col: Color = m["col"]
		var is_hov: bool = (mid == _hover_marker_id)
		var is_pin: bool = _pinned_ids.has(mid)
		var sc_m: float = 1.18 if (is_hov or is_pin) else 1.0
		_draw_marker_icon(c, font, mp, str(m["shape"]), str(m["tag"]), col, sc_m, is_pin)
		if is_hov or is_pin:
			_draw_tag_box(c, font, mp + Vector2(14, -22), str(m["title"]), m["lines"], col)

	# 3. Interactive KSP 6-Handle Maneuver Node Gizmo!
	if _gizmo_visible and planner != null and planner.has_node:
		var gc := _gizmo_center
		# Dotted outer ring (drag center to slide node along orbit!)
		var ring_col := Color(1.0, 0.88, 0.32, 0.95) if _drag_mode == "slide_node" else Color(1.0, 0.78, 0.24, 0.78)
		for seg_i in range(24):
			var a0 := TAU * float(seg_i) / 24.0
			var a1 := a0 + TAU / 42.0
			c.draw_arc(gc, 20.0, a0, a1, 4, ring_col, 2.0, true)
		c.draw_circle(gc, 4.0, Color(1.0, 0.84, 0.26, 0.95))

		# 6 color-coded stems + draggable vector icons
		for h in _gizmo_handles:
			var hid: String = str(h["id"])
			var hp: Vector2 = h["pos"]
			var hc: Color = h["col"]
			var active_h: bool = (hid == _hover_handle_id) or (_drag_mode == "handle" and hid == _drag_handle_id)
			var dir2: Vector2 = h["dir2"]
			c.draw_line(gc + dir2 * 20.0, hp - dir2 * 10.0, Color(hc.r, hc.g, hc.b, 0.95 if active_h else 0.72), 2.4 if active_h else 1.7, true)
			_draw_gizmo_handle_icon(c, hp, hid, hc, active_h)

		# Live total dV pill right above gizmo
		var dv_txt := "Δv %.1f m/s" % planner.remaining_dv
		if _hover_handle_id != "":
			for h in _gizmo_handles:
				if str(h["id"]) == _hover_handle_id:
					dv_txt += "  •  " + str(h["label"]) + " (Drag/Wheel)"
					break
		_draw_tag_box(c, font, gc + Vector2(-42, -74), dv_txt, [], Color(1.0, 0.82, 0.26))

		# Mini buttons: [-O] [+O] [X]
		for mb in _gizmo_mini_btns:
			var r: Rect2 = mb["rect"]
			var mc: Color = mb["col"]
			var mh: bool = (str(mb["id"]) == _hover_mini_id)
			c.draw_rect(r, mc.lightened(0.22) if mh else Color(mc.r, mc.g, mc.b, 0.82), true)
			c.draw_rect(r, Color(1, 1, 1, 0.85 if mh else 0.45), false, 1.2)
			c.draw_string(font, Vector2(r.position.x + 6, r.position.y + 14), str(mb["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)


func _draw_marker_icon(c: Control, font: Font, p: Vector2, shape: String, tag: String, col: Color, sc: float, pinned: bool) -> void:
	var bg := Color(0.03, 0.05, 0.09, 0.88)
	match shape:
		"teardrop":
			var pts := PackedVector2Array([
				p + Vector2(0, 0),
				p + Vector2(-8.5, -13.0) * sc,
				p + Vector2(0, -18.5) * sc,
				p + Vector2(8.5, -13.0) * sc,
			])
			c.draw_colored_polygon(pts, bg)
			c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), col, 2.0 if pinned else 1.5, true)
			c.draw_circle(p, 2.8 * sc, col)
		"diamond":
			var d := 7.5 * sc
			var pts := PackedVector2Array([p + Vector2(0, -d), p + Vector2(d, 0), p + Vector2(0, d), p + Vector2(-d, 0)])
			c.draw_colored_polygon(pts, bg)
			c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), col, 2.0 if pinned else 1.5, true)
		"tri_up":
			var d := 8.5 * sc
			var pts := PackedVector2Array([p + Vector2(0, -d), p + Vector2(d * 0.88, d * 0.72), p + Vector2(-d * 0.88, d * 0.72)])
			c.draw_colored_polygon(pts, bg)
			c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), col, 2.0 if pinned else 1.5, true)
		"tri_down":
			var d := 8.5 * sc
			var pts := PackedVector2Array([p + Vector2(0, d), p + Vector2(d * 0.88, -d * 0.72), p + Vector2(-d * 0.88, -d * 0.72)])
			c.draw_colored_polygon(pts, bg)
			c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), col, 2.0 if pinned else 1.5, true)
		"cross":
			var d := 7.0 * sc
			c.draw_line(p + Vector2(-d, -d), p + Vector2(d, d), col, 2.4, true)
			c.draw_line(p + Vector2(-d, d), p + Vector2(d, -d), col, 2.4, true)
			c.draw_arc(p, d * 1.1, 0.0, TAU, 16, col, 1.4, true)
		_:
			var d := 7.5 * sc
			c.draw_polyline(PackedVector2Array([p + Vector2(-d, -d * 0.5), p + Vector2(0, d * 0.6), p + Vector2(d, -d * 0.5)]), col, 2.2, true)
			c.draw_circle(p, 2.6 * sc, col)
	c.draw_string(font, p + Vector2(-10, -21.0 * sc if shape == "teardrop" else -11.0 * sc), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)


func _draw_gizmo_handle_icon(c: Control, p: Vector2, hid: String, col: Color, hovered: bool) -> void:
	var r: float = 12.0 if hovered else 10.0
	c.draw_circle(p, r, Color(0.04, 0.06, 0.11, 0.94))
	c.draw_arc(p, r, 0.0, TAU, 20, col, 2.2 if hovered else 1.7, true)
	match hid:
		"pro":
			c.draw_arc(p, 4.5, 0.0, TAU, 14, col, 1.6, true)
			c.draw_circle(p, 1.6, col)
			c.draw_line(p + Vector2(-8, 0), p + Vector2(-4.5, 0), col, 1.6, true)
			c.draw_line(p + Vector2(4.5, 0), p + Vector2(8, 0), col, 1.6, true)
			c.draw_line(p + Vector2(0, -4.5), p + Vector2(0, -8), col, 1.6, true)
		"ret":
			c.draw_arc(p, 4.5, 0.0, TAU, 14, col, 1.6, true)
			c.draw_line(p + Vector2(-3.5, -3.5), p + Vector2(3.5, 3.5), col, 1.6, true)
			c.draw_line(p + Vector2(-3.5, 3.5), p + Vector2(3.5, -3.5), col, 1.6, true)
		"nrm":
			var pts := PackedVector2Array([p + Vector2(0, -6), p + Vector2(5.5, 4.5), p + Vector2(-5.5, 4.5), p + Vector2(0, -6)])
			c.draw_polyline(pts, col, 1.8, true)
			c.draw_circle(p + Vector2(0, 1), 1.5, col)
		"anm":
			var pts := PackedVector2Array([p + Vector2(0, 6), p + Vector2(5.5, -4.5), p + Vector2(-5.5, -4.5), p + Vector2(0, 6)])
			c.draw_polyline(pts, col, 1.8, true)
		"rad":
			c.draw_arc(p, 4.0, 0.0, TAU, 14, col, 1.6, true)
			for ang in [0.785, 2.356, 3.927, 5.498]:
				var d := Vector2(cos(ang), sin(ang))
				c.draw_line(p + d * 4.2, p + d * 8.2, col, 1.6, true)
		"rin":
			c.draw_arc(p, 6.2, 0.0, TAU, 14, col, 1.5, true)
			for ang in [0.785, 2.356, 3.927, 5.498]:
				var d := Vector2(cos(ang), sin(ang))
				c.draw_line(p + d * 1.6, p + d * 5.8, col, 1.6, true)


func _draw_tag_box(c: Control, font: Font, pos: Vector2, title: String, lines: Array, accent: Color) -> void:
	var pad := 6.0
	var lh := 14.0
	var max_w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	for ln in lines:
		max_w = maxf(max_w, font.get_string_size(str(ln), HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x)
	var box_w := max_w + pad * 2.0 + 4.0
	var box_h := pad * 2.0 + lh * float(1 + lines.size())
	var vp := c.get_viewport_rect().size
	var x := clampf(pos.x, 8.0, maxf(vp.x - box_w - 8.0, 8.0))
	var y := clampf(pos.y, 46.0, maxf(vp.y - box_h - 60.0, 46.0))
	var rect := Rect2(x, y, box_w, box_h)
	c.draw_rect(rect, Color(0.03, 0.05, 0.09, 0.90), true)
	c.draw_rect(rect, Color(accent.r, accent.g, accent.b, 0.78), false, 1.3)
	c.draw_string(font, Vector2(x + pad, y + pad + 10.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, accent)
	for i in range(lines.size()):
		c.draw_string(font, Vector2(x + pad, y + pad + 10.0 + lh * float(i + 1)), str(lines[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.88, 0.93, 0.98))


static func _fmt_alt(m: float) -> String:
	var am := absf(m)
	if am >= 1000000.0:
		return "%.2f Mm" % (m / 1000000.0)
	if am >= 10000.0:
		return "%.1f km" % (m / 1000.0)
	if am >= 1000.0:
		return "%.2f km" % (m / 1000.0)
	return "%.0f m" % m


static func _fmt_eta(sec: float) -> String:
	if not is_finite(sec):
		return "--"
	var a := int(maxf(sec, 0.0))
	if a >= 3600:
		return "%dh%02dm" % [a / 3600, (a / 60) % 60]
	if a >= 60:
		return "%dm%02ds" % [a / 60, a % 60]
	return "%ds" % a


class _MapVectorCanvas extends Control:
	var overlay: CanvasLayer
	func _draw() -> void:
		if overlay != null:
			overlay.draw_overlay(self)
	func _gui_input(event: InputEvent) -> void:
		if overlay != null:
			overlay.handle_canvas_input(event)
