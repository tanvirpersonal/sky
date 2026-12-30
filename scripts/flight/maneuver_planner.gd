extends CanvasLayer

## KSP-inspired Interactive Orbital Maneuver Node Planner, Tsiolkovsky Burn Computer & Auto-Warp!
## Press [N] to toggle the Maneuver Planner in either Flight View or 3D Map View:
##   - Quick 1-click nodes: Circularize @ AP, Circularize @ PE, Hohmann Transfer -> Target
##   - Fine 3-axis tuning: Prograde/Retrograde, Normal/Anti-Normal, Radial In/Out, Node Time
##   - Live predicted post-burn trajectory rendered in amber-gold on 3D Map View
##   - Live Burn Computer panel beside Navball (Remaining dV, Burn Duration, T-Node, Start Burn countdown)
##   - One-click safe Auto-Warp to Node / AP / PE (smoothly drops to 1x 15s before arrival!)

var flight: Node3D

# Active maneuver node data (relative to dominant_body)
var has_node: bool = false
var node_body_id: String = ""
var node_sim_time: float = 0.0
var dv_pro: float = 0.0
var dv_norm: float = 0.0
var dv_rad: float = 0.0
var initial_dv_mag: float = 0.0

# Computed live outputs (read by flight_controller, map_view, navball & vessel)
var burn_dir_world: Vector3 = Vector3.ZERO
var remaining_dv: float = 0.0
var burn_duration_s: float = 0.0
var time_to_node_s: float = 0.0
var predicted_orb: Dictionary = {}
var node_rel_pos: Vector3 = Vector3.ZERO

# Auto-warp target state
var _warp_target_time: float = -1.0
var _warp_label: String = ""

# UI Widgets
var _planner_panel: PanelContainer
var _node_summary_lbl: Label
var _burn_panel: PanelContainer
var _burn_dv_lbl: Label
var _burn_bar: ProgressBar
var _burn_meta_lbl: Label
var _sas_node_btn: Button
var _warp_cancel_btn: Button
var _planner_open: bool = false
var _last_vel_rel := Vector3.ZERO
var _had_vel := false


func setup(flight_scene: Node3D) -> void:
	flight = flight_scene
	layer = 3
	_build_ui()


func _build_ui() -> void:
	# 1. Interactive Maneuver Planner Panel (toggled with [N], docked upper-left)
	_planner_panel = PanelContainer.new()
	_planner_panel.anchor_left = 0.0
	_planner_panel.anchor_right = 0.0
	_planner_panel.anchor_top = 0.0
	_planner_panel.anchor_bottom = 0.0
	_planner_panel.offset_left = 12
	_planner_panel.offset_top = 74
	_planner_panel.custom_minimum_size = Vector2(288, 0)
	_planner_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.05, 0.07, 0.12, 0.92), Color(1.0, 0.78, 0.24, 0.65), 8, 1, 10))
	_planner_panel.visible = false
	add_child(_planner_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_planner_panel.add_child(vb)

	var hdr := HBoxContainer.new()
	vb.add_child(hdr)
	var title := Label.new()
	title.text = "ORBITAL MANEUVER PLANNER  [N]"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color(1.0, 0.84, 0.32))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)
	var xbtn := _sm_btn("X", Color(0.35, 0.12, 0.14), 26)
	xbtn.pressed.connect(toggle_planner)
	hdr.add_child(xbtn)

	_node_summary_lbl = Label.new()
	_node_summary_lbl.text = "No maneuver planned. Pick a quick maneuver or dial dV:"
	_node_summary_lbl.add_theme_font_size_override("font_size", 11)
	_node_summary_lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.96))
	_node_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vb.add_child(_node_summary_lbl)

	# Quick 1-Click Astrodynamics Plans
	var qrow := HBoxContainer.new()
	qrow.add_theme_constant_override("separation", 4)
	vb.add_child(qrow)
	var b_ap := _sm_btn("CIRC @ AP", Color(0.14, 0.34, 0.46), 84)
	b_ap.pressed.connect(plan_circularize_ap)
	qrow.add_child(b_ap)
	var b_pe := _sm_btn("CIRC @ PE", Color(0.14, 0.34, 0.46), 84)
	b_pe.pressed.connect(plan_circularize_pe)
	qrow.add_child(b_pe)
	var b_ht := _sm_btn("TO TARGET", Color(0.36, 0.18, 0.44), 86)
	b_ht.pressed.connect(plan_hohmann_target)
	qrow.add_child(b_ht)

	# 3-Axis Burn Vector Adjustments
	vb.add_child(_axis_row("PRO", Color(0.36, 0.95, 0.42), [
		["-50", func(): _adjust_dv(-50.0, 0.0, 0.0)],
		["-10", func(): _adjust_dv(-10.0, 0.0, 0.0)],
		["+10", func(): _adjust_dv(10.0, 0.0, 0.0)],
		["+50", func(): _adjust_dv(50.0, 0.0, 0.0)],
	]))
	vb.add_child(_axis_row("NRM", Color(0.82, 0.44, 1.0), [
		["-25", func(): _adjust_dv(0.0, -25.0, 0.0)],
		["-5", func(): _adjust_dv(0.0, -5.0, 0.0)],
		["+5", func(): _adjust_dv(0.0, 5.0, 0.0)],
		["+25", func(): _adjust_dv(0.0, 25.0, 0.0)],
	]))
	vb.add_child(_axis_row("RAD", Color(0.32, 0.90, 1.0), [
		["-25", func(): _adjust_dv(0.0, 0.0, -25.0)],
		["-5", func(): _adjust_dv(0.0, 0.0, -5.0)],
		["+5", func(): _adjust_dv(0.0, 0.0, 5.0)],
		["+25", func(): _adjust_dv(0.0, 0.0, 25.0)],
	]))
	vb.add_child(_axis_row("TIME", Color(1.0, 0.80, 0.30), [
		["-60s", func(): _adjust_time(-60.0)],
		["-10s", func(): _adjust_time(-10.0)],
		["+10s", func(): _adjust_time(10.0)],
		["+60s", func(): _adjust_time(60.0)],
	]))

	# Auto-Warp Row + Clear Button
	var wrow := HBoxContainer.new()
	wrow.add_theme_constant_override("separation", 4)
	vb.add_child(wrow)
	var b_wn := _sm_btn("WARP » NODE", Color(0.46, 0.32, 0.08), 88)
	b_wn.pressed.connect(warp_to_node)
	wrow.add_child(b_wn)
	var b_wa := _sm_btn("» AP", Color(0.16, 0.28, 0.42), 52)
	b_wa.pressed.connect(warp_to_ap)
	wrow.add_child(b_wa)
	var b_wp := _sm_btn("» PE", Color(0.16, 0.28, 0.42), 52)
	b_wp.pressed.connect(warp_to_pe)
	wrow.add_child(b_wp)
	var b_cl := _sm_btn("CLEAR", Color(0.38, 0.14, 0.14), 60)
	b_cl.pressed.connect(clear_node)
	wrow.add_child(b_cl)

	# 2. Compact Right-of-Navball Burn Computer Panel (positioned cleanly above SAS & MET bar!)
	_burn_panel = PanelContainer.new()
	_burn_panel.anchor_left = 0.0
	_burn_panel.anchor_right = 0.0
	_burn_panel.anchor_top = 1.0
	_burn_panel.anchor_bottom = 1.0
	_burn_panel.offset_left = 378
	_burn_panel.offset_top = -124
	_burn_panel.offset_bottom = -10
	_burn_panel.custom_minimum_size = Vector2(218, 0)
	_burn_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.04, 0.06, 0.10, 0.88), Color(1.0, 0.78, 0.22, 0.72), 8, 1, 8))
	_burn_panel.visible = false
	add_child(_burn_panel)

	var bvb := VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 4)
	_burn_panel.add_child(bvb)

	_burn_dv_lbl = Label.new()
	_burn_dv_lbl.text = "MANEUVER  0 m/s"
	_burn_dv_lbl.add_theme_font_size_override("font_size", 13)
	_burn_dv_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.30))
	bvb.add_child(_burn_dv_lbl)

	_burn_bar = ProgressBar.new()
	_burn_bar.custom_minimum_size = Vector2(196, 10)
	_burn_bar.show_percentage = false
	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = Color(0.10, 0.12, 0.18)
	sb_bg.set_corner_radius_all(3)
	var sb_fill := StyleBoxFlat.new()
	sb_fill.bg_color = Color(1.0, 0.76, 0.20)
	sb_fill.set_corner_radius_all(3)
	_burn_bar.add_theme_stylebox_override("background", sb_bg)
	_burn_bar.add_theme_stylebox_override("fill", sb_fill)
	bvb.add_child(_burn_bar)

	_burn_meta_lbl = Label.new()
	_burn_meta_lbl.text = "Node T-00:00  |  Est. Burn 0.0s"
	_burn_meta_lbl.add_theme_font_size_override("font_size", 11)
	_burn_meta_lbl.add_theme_color_override("font_color", Color(0.82, 0.90, 0.96))
	bvb.add_child(_burn_meta_lbl)

	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 4)
	bvb.add_child(brow)
	_sas_node_btn = _sm_btn("SAS: LOCK NODE", Color(0.16, 0.36, 0.22), 112)
	_sas_node_btn.pressed.connect(_lock_sas_maneuver)
	brow.add_child(_sas_node_btn)
	_warp_cancel_btn = _sm_btn("WARP » NODE", Color(0.42, 0.28, 0.08), 84)
	_warp_cancel_btn.pressed.connect(func():
		if _warp_target_time > 0.0:
			cancel_warp()
		else:
			warp_to_node()
	)
	brow.add_child(_warp_cancel_btn)


func _sm_btn(txt: String, col: Color, min_w: int) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(min_w, 24)
	b.add_theme_font_size_override("font_size", 10)
	UITheme.style_button(b, col, col.lightened(0.45))
	return b


func _axis_row(tag: String, col: Color, actions: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	var lbl := Label.new()
	lbl.text = tag
	lbl.custom_minimum_size = Vector2(36, 0)
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", col)
	row.add_child(lbl)
	for act in actions:
		var b := _sm_btn(str(act[0]), Color(0.12, 0.16, 0.24), 52)
		b.pressed.connect(act[1])
		row.add_child(b)
	return row


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_N:
		toggle_planner()


func toggle_planner() -> void:
	_planner_open = not _planner_open
	_planner_panel.visible = _planner_open
	SoundManager.play_sfx("click", -10.0)


func clear_node() -> void:
	has_node = false
	dv_pro = 0.0
	dv_norm = 0.0
	dv_rad = 0.0
	remaining_dv = 0.0
	burn_dir_world = Vector3.ZERO
	predicted_orb = {}
	node_rel_pos = Vector3.ZERO
	if _burn_panel != null:
		_burn_panel.visible = false
	cancel_warp()
	if flight != null and flight.vessel != null and flight.vessel.sas_mode == RocketVessel.SASMode.MANEUVER:
		flight.vessel.sas_mode = RocketVessel.SASMode.STAB
		flight._refresh_sas_buttons()


func cancel_warp() -> void:
	if _warp_target_time > 0.0:
		_warp_target_time = -1.0
		_warp_label = ""
		flight.warp_index = 0


func _ensure_node_created() -> bool:
	var orb: Dictionary = flight._orbit_info
	if not orb.get("valid", false) or flight.vessel.state != RocketVessel.VesselState.FLYING:
		flight._show_toast("Launch into flight first before planning orbital maneuvers!")
		return false
	if not has_node or node_body_id != flight.dominant_body.id:
		has_node = true
		node_body_id = flight.dominant_body.id
		node_sim_time = flight.sim_time + 45.0
		dv_pro = 0.0
		dv_norm = 0.0
		dv_rad = 0.0
	return true


func _adjust_dv(dp: float, dn: float, dr: float) -> void:
	if not _ensure_node_created():
		return
	dv_pro += dp
	dv_norm += dn
	dv_rad += dr
	initial_dv_mag = maxf(Vector3(dv_pro, dv_norm, dv_rad).length(), 1.0)
	SoundManager.play_sfx("click", -12.0)


## Called directly by MapOverlay's interactive 6-handle 3D Maneuver Gizmo (drag & scroll micro-tuning!).
func adjust_dv_direct(dp: float, dn: float, dr: float) -> void:
	if not has_node:
		return
	dv_pro += dp
	dv_norm += dn
	dv_rad += dr
	initial_dv_mag = maxf(initial_dv_mag, Vector3(dv_pro, dv_norm, dv_rad).length())


## Creates a fresh maneuver node at an exact clicked point (`target_sim_t`) on the ship's orbit!
func create_node_at_time(target_sim_t: float) -> void:
	var orb: Dictionary = flight._orbit_info
	if not orb.get("valid", false) or flight.vessel.state != RocketVessel.VesselState.FLYING:
		flight._show_toast("Launch into flight first before placing a maneuver node!")
		return
	has_node = true
	node_body_id = flight.dominant_body.id
	node_sim_time = maxf(flight.sim_time + 2.0, target_sim_t)
	dv_pro = 0.0
	dv_norm = 0.0
	dv_rad = 0.0
	initial_dv_mag = 1.0
	flight._show_toast("Maneuver node placed! Drag the 6 handles (or scroll wheel on handles) to plan burn.")


## Slides an active maneuver node smoothly along the orbit curve (central gizmo ring drag!).
func set_node_time(new_sim_t: float) -> void:
	if not has_node:
		return
	node_sim_time = maxf(flight.sim_time + 2.0, new_sim_t)


## KSP +Orbit / -Orbit stepping for hitting lunar or interplanetary phase windows!
func step_node_orbit(delta_orbits: int, period_s: float) -> void:
	if not has_node or period_s <= 1.0 or not is_finite(period_s):
		return
	node_sim_time = maxf(flight.sim_time + 2.0, node_sim_time + period_s * float(delta_orbits))
	flight._show_toast("Maneuver node shifted %+d orbit (T-%s)" % [delta_orbits, _fmt_t(node_sim_time - flight.sim_time).trim_prefix("T-")])


func _adjust_time(dt_s: float) -> void:
	if not _ensure_node_created():
		return
	node_sim_time = maxf(flight.sim_time + 5.0, node_sim_time + dt_s)
	SoundManager.play_sfx("click", -12.0)


## 1-Click Circularize at Apoapsis (raises PE to match AP!)
func plan_circularize_ap() -> void:
	var orb: Dictionary = flight._orbit_info
	if not orb.get("valid", false) or orb.get("is_hyperbolic", true) or not is_finite(orb.get("time_to_ap", INF)):
		flight._show_toast("Need a closed trajectory with an Apoapsis to circularize at AP!")
		return
	var dom: CelestialBody = flight.dominant_body
	var r_ap: float = orb["r_ap"]
	var sma: float = orb["sma"]
	var v_ap: float = sqrt(maxf(dom.mu * (2.0 / r_ap - 1.0 / sma), 0.0))
	var v_circ: float = sqrt(dom.mu / r_ap)
	has_node = true
	node_body_id = dom.id
	node_sim_time = flight.sim_time + float(orb["time_to_ap"])
	dv_pro = v_circ - v_ap
	dv_norm = 0.0
	dv_rad = 0.0
	initial_dv_mag = maxf(absf(dv_pro), 1.0)
	SoundManager.play_sfx("science", -9.0, 1.15)
	flight._show_toast("Planned Circularization @ AP: %+.0f m/s prograde!" % dv_pro)


## 1-Click Circularize / Capture at Periapsis!
func plan_circularize_pe() -> void:
	var orb: Dictionary = flight._orbit_info
	if not orb.get("valid", false) or not is_finite(orb.get("time_to_pe", INF)):
		flight._show_toast("No upcoming Periapsis available for circularization!")
		return
	var dom: CelestialBody = flight.dominant_body
	var r_pe: float = orb["r_pe"]
	var sma: float = orb["sma"]
	var v_pe: float = sqrt(maxf(dom.mu * (2.0 / r_pe - 1.0 / sma), 0.0))
	var v_circ: float = sqrt(dom.mu / maxf(r_pe, dom.radius + 100.0))
	has_node = true
	node_body_id = dom.id
	node_sim_time = flight.sim_time + float(orb["time_to_pe"])
	dv_pro = v_circ - v_pe
	dv_norm = 0.0
	dv_rad = 0.0
	initial_dv_mag = maxf(absf(dv_pro), 1.0)
	SoundManager.play_sfx("science", -9.0, 1.05)
	flight._show_toast("Planned Capture/Circularize @ PE: %+.0f m/s!" % dv_pro)


## 1-Click Hohmann Transfer Burn toward the currently selected Target Body!
func plan_hohmann_target() -> void:
	var orb: Dictionary = flight._orbit_info
	var tgt: CelestialBody = flight.target_body
	var dom: CelestialBody = flight.dominant_body
	if not orb.get("valid", false) or tgt == null:
		flight._show_toast("Select a Target body and reach flight first!")
		return
	var dv_need: float = float(flight._guidance_info.get("est_dv", 180.0))
	if dv_need < 10.0:
		dv_need = 120.0
	# Sign: outward transfer -> prograde (+), inward transfer -> retrograde (-)
	var sign_dv: float = 1.0
	if tgt.parent_id == dom.id:
		var r_now: float = maxf(orb.get("r_pe", dom.radius + 5000.0), dom.radius + 1000.0)
		sign_dv = 1.0 if tgt.orbit_radius >= r_now else -1.0
	elif dom.parent_id == "solis" and tgt.parent_id == "solis":
		sign_dv = 1.0 if tgt.orbit_radius >= dom.orbit_radius else -1.0
	has_node = true
	node_body_id = dom.id
	node_sim_time = flight.sim_time + 45.0
	dv_pro = dv_need * sign_dv
	dv_norm = 0.0
	dv_rad = 0.0
	initial_dv_mag = maxf(absf(dv_pro), 1.0)
	SoundManager.play_sfx("science", -9.0, 1.25)
	flight._show_toast("Planned Hohmann Transfer -> %s: %+.0f m/s!" % [tgt.display_name, dv_pro])


func warp_to_node() -> void:
	if not has_node:
		return
	var start_burn_t := node_sim_time - maxf(burn_duration_s * 0.5, 4.0) - 12.0
	if start_burn_t <= flight.sim_time + 3.0:
		flight._show_toast("Already near maneuver burn window!")
		return
	_warp_target_time = start_burn_t
	_warp_label = "NODE"
	flight._show_toast("Auto-warping to Maneuver Node...")


func warp_to_ap() -> void:
	var t_ap: float = float(flight._orbit_info.get("time_to_ap", INF))
	if not is_finite(t_ap) or t_ap < 18.0:
		flight._show_toast("Apoapsis is unavailable or less than 18s away.")
		return
	_warp_target_time = flight.sim_time + t_ap - 15.0
	_warp_label = "AP"
	flight._show_toast("Auto-warping to Apoapsis...")


func warp_to_pe() -> void:
	var t_pe: float = float(flight._orbit_info.get("time_to_pe", INF))
	if not is_finite(t_pe) or t_pe < 18.0:
		flight._show_toast("Periapsis is unavailable or less than 18s away.")
		return
	_warp_target_time = flight.sim_time + t_pe - 15.0
	_warp_label = "PE"
	flight._show_toast("Auto-warping to Periapsis...")


## KSP Click-on-Orbit "Warp Here" auto-warp to any future sim_time!
func warp_to_sim_time(target_sim_t: float, label: String = "ORBIT POINT") -> void:
	if flight.vessel.state != RocketVessel.VesselState.FLYING:
		flight._show_toast("Launch into flight first before warping!")
		return
	if flight.vessel.current_atmo_density > 0.004 or flight.vessel.current_altitude_agl < 950.0:
		flight._show_toast("Leave atmosphere before using Warp Here!")
		return
	var lead: float = maxf(target_sim_t - flight.sim_time, 0.0)
	if lead < 4.0:
		flight._show_toast("Already at that point on your orbit!")
		return
	flight.vessel.throttle = 0.0
	_warp_target_time = target_sim_t - minf(5.0, lead * 0.2)
	_warp_label = label
	flight._show_toast("Warping to %s (T-%s)..." % [label, _fmt_t(lead).trim_prefix("T-")])


func _lock_sas_maneuver() -> void:
	if not has_node:
		return
	flight.vessel.sas_enabled = true
	flight.vessel.sas_mode = RocketVessel.SASMode.MANEUVER
	flight._refresh_sas_buttons()
	SoundManager.play_sfx("click", -9.0)


func step_maneuver(dt_sim: float) -> void:
	if flight == null or flight.vessel == null:
		return

	# Hide planner/burn widgets cleanly during cinematic wormhole leaps or Eye clean-HUD view
	var hide_ui: bool = flight.cinematic_camera_active or flight._hud_hidden
	_planner_panel.visible = _planner_open and not hide_ui

	# Step Auto-Warp safely to target sim_time!
	if _warp_target_time > 0.0:
		var rem_w: float = _warp_target_time - flight.sim_time
		if rem_w <= 1.0 or flight.vessel.throttle > 0.01 or flight.vessel.current_atmo_density > 0.004:
			var done_lbl := _warp_label
			cancel_warp()
			if rem_w <= 1.0:
				flight._show_toast("Reached %s window — Time Warp returned to 1x!" % done_lbl)
		else:
			# Choose highest safe warp level that won't overshoot the remaining window in 2 seconds
			var desired_idx: int = 0
			for idx in range(flight.WARP_LEVELS.size()):
				if flight.WARP_LEVELS[idx] * 2.5 < rem_w:
					desired_idx = idx
			flight.warp_index = desired_idx

	if not has_node or node_body_id != flight.dominant_body.id or flight.vessel.state != RocketVessel.VesselState.FLYING:
		if has_node and node_body_id != flight.dominant_body.id:
			clear_node()
		_burn_panel.visible = false
		_had_vel = false
		return

	var dom: CelestialBody = flight.dominant_body
	var orb: Dictionary = flight._orbit_info
	var rel_v := OrbitalMath.to_vec3(OrbitalMath.sub64(flight.vessel.vel_d, dom.vel_d))

	# Live burn subtraction: while firing engines near the node, subtract actual achieved delta-v!
	if _had_vel and flight.vessel.active_thrust_kn > 0.5 and dt_sim > 0.0 and burn_dir_world.length() > 0.5:
		var thrust_dv: float = (flight.vessel.active_thrust_kn / maxf(flight.vessel.total_mass, 0.1)) * dt_sim
		var align: float = flight.vessel.ship_basis.y.dot(burn_dir_world)
		if align > 0.55:
			var cur_mag: float = Vector3(dv_pro, dv_norm, dv_rad).length()
			if cur_mag > 0.01:
				var keep: float = maxf(0.0, (cur_mag - thrust_dv * align) / cur_mag)
				dv_pro *= keep
				dv_norm *= keep
				dv_rad *= keep
				if cur_mag * keep < 1.5:
					SoundManager.play_sfx("science", -6.0, 1.35)
					flight._show_toast("Maneuver burn complete!")
					clear_node()
					return
	_last_vel_rel = rel_v
	_had_vel = true

	time_to_node_s = node_sim_time - flight.sim_time
	var dt_prop: float = maxf(time_to_node_s, 0.0)
	var state_at := OrbitalMath.propagate_orbit_state(orb, dom.mu, dt_prop)
	if not state_at.get("valid", false):
		_burn_panel.visible = false
		return

	var pro_h: Vector3 = state_at["pro_hat"]
	var norm_h: Vector3 = state_at["norm_hat"]
	var rad_h: Vector3 = state_at["rad_hat"]
	var dv_vec: Vector3 = pro_h * dv_pro + norm_h * dv_norm + rad_h * dv_rad
	remaining_dv = dv_vec.length()
	burn_dir_world = dv_vec.normalized() if remaining_dv > 0.05 else Vector3.ZERO
	node_rel_pos = state_at["r_vec"]

	# Predicted post-burn Keplerian orbit (64-bit, matching live Karman atmosphere boundary & true body pole!)
	predicted_orb = OrbitalMath.compute_orbit(
		state_at["r_vec"], state_at["v_vec"] + dv_vec,
		dom.mu, dom.radius, dom.atmo_height, OrbitalMath.body_north_pole(dom)
	)

	# Exact Tsiolkovsky burn duration (falls back to next stage's engines when current engines aren't lit yet!)
	var eff_thrust: float = flight.vessel.max_available_thrust_kn
	var eff_isp: float = flight.vessel.active_isp_vac
	if eff_thrust < 1.0:
		var stage_thrust := 0.0
		var best_stage := 999
		for p in flight.vessel.live_parts:
			if p["decoupled"]:
				continue
			var r_role: String = p["def"].get("part_role", "")
			if r_role == "liquid_engine" or r_role == "srb":
				var st: int = int(p["stage"])
				if st < best_stage:
					best_stage = st
		for p in flight.vessel.live_parts:
			if p["decoupled"] or int(p["stage"]) != best_stage:
				continue
			var r_role: String = p["def"].get("part_role", "")
			if r_role == "liquid_engine" or r_role == "srb":
				stage_thrust += float(p["def"].get("thrust_kn", 0.0)) * float(p.get("thrust_limit", 1.0))
				eff_isp = maxf(float(p["def"].get("isp_vac", 310.0)), 150.0)
		eff_thrust = maxf(stage_thrust, 10.0)
	burn_duration_s = OrbitalMath.compute_burn_duration(
		remaining_dv, flight.vessel.total_mass, eff_thrust, eff_isp
	)

	# Update HUD panels
	_burn_panel.visible = (not hide_ui) and (remaining_dv > 0.5)
	_burn_dv_lbl.text = "MANEUVER  %.0f m/s" % remaining_dv
	_burn_bar.max_value = maxf(initial_dv_mag, remaining_dv)
	_burn_bar.value = remaining_dv

	var start_in: float = time_to_node_s - burn_duration_s * 0.5
	var t_tag := _fmt_t(time_to_node_s)
	var s_tag := ("BURN NOW!" if start_in <= 0.0 else ("Start in " + _fmt_t(start_in)))
	_burn_meta_lbl.text = "Node %s  |  Burn %.1fs\n%s" % [t_tag, burn_duration_s, s_tag]
	_burn_meta_lbl.add_theme_color_override(
		"font_color",
		Color(1.0, 0.50, 0.25) if start_in <= 2.0 else Color(0.82, 0.90, 0.96)
	)
	_warp_cancel_btn.text = "STOP WARP" if _warp_target_time > 0.0 else "WARP » NODE"
	var locked: bool = flight.vessel.sas_enabled and flight.vessel.sas_mode == RocketVessel.SASMode.MANEUVER
	_sas_node_btn.text = "SAS: NODE ON" if locked else "SAS: LOCK NODE"

	# Update Planner summary with predicted post-burn AP / PE!
	if _planner_open:
		var p_ap: String = "ESC" if predicted_orb.get("is_hyperbolic", false) else flight._fmt_dist(maxf(float(predicted_orb.get("ap_alt", 0.0)), 0.0))
		var p_pe: String = flight._fmt_dist(float(predicted_orb.get("pe_alt", 0.0)))
		_node_summary_lbl.text = "dV: %.0f m/s (P:%+.0f N:%+.0f R:%+.0f) | Burn %.1fs\nPredicted -> AP %s  PE %s" % [
			remaining_dv, dv_pro, dv_norm, dv_rad, burn_duration_s, p_ap, p_pe
		]


static func _fmt_t(sec: float) -> String:
	var sign_s := "T-" if sec >= 0.0 else "T+"
	var a := int(absf(sec))
	if a >= 3600:
		return "%s%dh%02dm" % [sign_s, a / 3600, (a / 60) % 60]
	return "%s%02d:%02d" % [sign_s, a / 60, a % 60]
