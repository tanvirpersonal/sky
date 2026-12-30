extends PanelContainer

## KSP-Style In-Flight Right-Click Part Action Window (PAW)
## Right-click any part on the rocket during flight to inspect live telemetry and tweak/toggle
## real functional hardware: Engine Activate/Shutdown, Thrust & Gimbal Limiters, Tank Fuel Lock,
## Individual Antenna / Solar / Landing Leg Fold & Unfold, Parachute Pressure & Altitude Triggers,
## Reaction Wheel Torque Authority, RCS Thruster Limiters, Decouplers, Clamps, Fairings & Science!
##
## Features:
##   - Draggable header + PIN toggle (keeps PAW pinned open while orbiting camera & flying!)
##   - Zero per-frame control rebuilds (updates live value labels in-place at ~6 Hz!)
##   - Mouse clicks/drags inside PAW never leak to the 3D flight camera.

const Hud := preload("res://scripts/ui/hud_widgets.gd")
const AntennaRig := preload("res://scripts/flight/antenna_rig.gd")
const KSPPhysics := preload("res://scripts/flight/ksp_physics.gd")

signal science_scan_requested()

var vessel: RocketVessel = null
var debris_root: Node3D = null
var get_origin_cb: Callable = Callable()

var inspected_uid: int = -1
var pinned: bool = false

var _title_lbl: Label
var _sub_lbl: Label
var _pin_btn: Button
var _body_box: VBoxContainer
var _live_updaters: Array[Callable] = []
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO
var _refresh_accum: float = 0.0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(286, 0)
	z_index = 40

	var bg := Hud.box(12, 10, 10, Color(0.035, 0.058, 0.095, 0.94))
	bg.border_color = Color(0.24, 0.72, 0.92, 0.72)
	bg.set_border_width_all(1)
	add_theme_stylebox_override("panel", bg)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 7)
	add_child(root_v)

	# Draggable Header Bar (Part Name + PIN + Close)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.gui_input.connect(_on_header_gui_input)
	root_v.add_child(head)

	var title_v := VBoxContainer.new()
	title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_v.add_theme_constant_override("separation", 1)
	title_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(title_v)

	_title_lbl = _lbl("Part Inspector", 14, Color(0.95, 0.98, 1.0), true)
	_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_v.add_child(_title_lbl)

	_sub_lbl = _lbl("", 11, Color(0.56, 0.72, 0.86))
	_sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_v.add_child(_sub_lbl)

	_pin_btn = _btn("PIN", Color(0.10, 0.18, 0.28), Color(0.36, 0.68, 0.88), 11)
	_pin_btn.custom_minimum_size = Vector2(40, 26)
	_pin_btn.tooltip_text = "Pin window open while orbiting camera & flying"
	_pin_btn.pressed.connect(func():
		pinned = not pinned
		_update_pin_style()
		SoundManager.play_sfx("click", -10.0)
	)
	head.add_child(_pin_btn)

	var close_b := _btn("X", Color(0.28, 0.10, 0.12), Color(0.86, 0.34, 0.34), 11)
	close_b.custom_minimum_size = Vector2(28, 26)
	close_b.tooltip_text = "Close Part Action Window"
	close_b.pressed.connect(close_paw)
	head.add_child(close_b)

	var sep := HSeparator.new()
	sep.modulate = Color(0.32, 0.66, 0.86, 0.45)
	root_v.add_child(sep)

	_body_box = VBoxContainer.new()
	_body_box.add_theme_constant_override("separation", 6)
	root_v.add_child(_body_box)


func setup(p_vessel: RocketVessel, p_debris_root: Node3D, p_origin_cb: Callable) -> void:
	vessel = p_vessel
	debris_root = p_debris_root
	get_origin_cb = p_origin_cb


func open_for_part(uid: int, screen_pos: Vector2) -> void:
	if vessel == null:
		return
	var p := vessel.get_part_by_uid(uid)
	if p.is_empty():
		close_paw()
		return
	inspected_uid = uid
	_rebuild_controls(p)
	visible = true
	size = Vector2(286.0, 0.0)
	reset_size()
	call_deferred("reset_size")

	var vp := get_viewport_rect().size
	var est_w: float = maxf(size.x, 300.0)
	var est_h: float = maxf(size.y, 260.0)
	position = Vector2(
		clampf(screen_pos.x + 18.0, 18.0, maxf(18.0, vp.x - est_w - 18.0)),
		clampf(screen_pos.y - 36.0, 56.0, maxf(56.0, vp.y - est_h - 68.0))
	)
	_refresh_live_values()


func close_paw() -> void:
	inspected_uid = -1
	pinned = false
	_update_pin_style()
	visible = false
	_live_updaters.clear()


func close_if_unpinned() -> void:
	if visible and not pinned:
		close_paw()


func _process(delta: float) -> void:
	if not visible or vessel == null or inspected_uid < 0:
		return
	_refresh_accum += delta
	if _refresh_accum < 0.14:
		return
	_refresh_accum = 0.0
	if vessel.state == RocketVessel.VesselState.CRASHED or vessel.get_part_by_uid(inspected_uid).is_empty():
		close_paw()
		return
	_refresh_live_values()


func _refresh_live_values() -> void:
	for cb in _live_updaters:
		if cb.is_valid():
			cb.call()


func _on_header_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging = true
			_drag_offset = get_global_mouse_position() - position
		else:
			_dragging = false
	elif event is InputEventMouseMotion and _dragging:
		var vp := get_viewport_rect().size
		var np := get_global_mouse_position() - _drag_offset
		position = Vector2(
			clampf(np.x, 8.0, maxf(8.0, vp.x - size.x - 8.0)),
			clampf(np.y, 48.0, maxf(48.0, vp.y - size.y - 8.0))
		)


func _update_pin_style() -> void:
	if _pin_btn == null:
		return
	if pinned:
		_pin_btn.text = "PIN*"
		_style_btn(_pin_btn, Color(0.10, 0.34, 0.44), Color(0.32, 0.92, 1.0))
	else:
		_pin_btn.text = "PIN"
		_style_btn(_pin_btn, Color(0.10, 0.18, 0.28), Color(0.36, 0.68, 0.88))


# ---------------------------------------------------------------------------
# Dynamic Part Module Controls Builder (One-Shot on Open — Zero Per-Frame Alloc!)
# ---------------------------------------------------------------------------

func _rebuild_controls(p: Dictionary) -> void:
	for c in _body_box.get_children():
		_body_box.remove_child(c)
		c.queue_free()
	_live_updaters.clear()

	var uid: int = int(p["uid"])
	var def: Dictionary = p["def"]
	var role: String = str(def.get("part_role", ""))
	var ptype: String = str(p["type"])
	var cat: String = str(def.get("category", "Part"))

	_title_lbl.text = str(def.get("name", ptype))
	_sub_lbl.text = "%s  •  Dry %.2f t  •  Stage %d" % [cat, float(def.get("dry_mass", 0.0)), int(p.get("stage", 0))]

	# --- 1. LIQUID ENGINE & SRB MODULE ---
	if role == "liquid_engine" or role == "srb":
		var st_lbl := _add_kv("Status", "STOWED", Hud.CYAN)
		var th_lbl := _add_kv("Thrust / Isp", "0.0 kN", Hud.TEXT)

		# Activate / Shutdown (or Ignite for SRB)
		var act_btn := _btn("Activate Engine", Color(0.08, 0.32, 0.22), Color(0.34, 0.92, 0.56))
		act_btn.pressed.connect(func():
			vessel.paw_toggle_engine(uid)
			_refresh_live_values()
		)
		_body_box.add_child(act_btn)

		# Live Thrust Limiter Slider (0..100% for liquid, 10..100% for SRB)
		var min_lim: float = 10.0 if role == "srb" else 0.0
		var init_lim: float = roundf(float(p.get("thrust_limit", 1.0)) * 100.0)
		_add_slider("Thrust Limiter", min_lim, 100.0, 1.0, init_lim, "%", func(v: float):
			vessel.paw_set_thrust_limit(uid, v / 100.0)
		)

		if role == "liquid_engine":
			var gimb_btn := _btn("Gimbal: FREE", Color(0.10, 0.22, 0.34), Color(0.38, 0.78, 0.98))
			gimb_btn.pressed.connect(func():
				vessel.paw_toggle_gimbal_lock(uid)
				_refresh_live_values()
			)
			_body_box.add_child(gimb_btn)

			var init_glim: float = roundf(float(p.get("gimbal_limit", 1.0)) * 100.0)
			_add_slider("Gimbal Authority", 0.0, 100.0, 5.0, init_glim, "%", func(v: float):
				vessel.paw_set_gimbal_limit(uid, v / 100.0)
			)

			_live_updaters.append(func():
				var cur := vessel.get_part_by_uid(uid)
				if cur.is_empty(): return
				var is_on: bool = bool(cur["active"])
				var kn: float = float(cur.get("cur_thrust_kn", 0.0))
				var isp: float = float(cur.get("cur_isp", 0.0))
				st_lbl.text = "ACTIVE" if is_on else "SHUTDOWN"
				st_lbl.add_theme_color_override("font_color", Hud.GREEN if is_on else Hud.AMBER)
				th_lbl.text = "%.1f kN  •  %.0f s" % [kn, isp]
				act_btn.text = "Shutdown Engine" if is_on else "Activate Engine"
				_style_btn(act_btn, Color(0.38, 0.14, 0.12) if is_on else Color(0.08, 0.32, 0.22), Color(0.94, 0.38, 0.34) if is_on else Color(0.34, 0.92, 0.56))
				var gl: bool = bool(cur.get("gimbal_locked", false))
				gimb_btn.text = "Gimbal: LOCKED (Click to Free)" if gl else "Gimbal: FREE (Click to Lock)"
				_style_btn(gimb_btn, Color(0.30, 0.20, 0.10) if gl else Color(0.10, 0.22, 0.34), Color(0.95, 0.68, 0.24) if gl else Color(0.38, 0.78, 0.98))
			)
		else:
			_live_updaters.append(func():
				var cur := vessel.get_part_by_uid(uid)
				if cur.is_empty(): return
				var is_on: bool = bool(cur["active"])
				var sf: float = float(cur.get("fuel", 0.0))
				st_lbl.text = "DEPLETED" if sf <= 0.001 else ("BURNING" if is_on else "READY")
				st_lbl.add_theme_color_override("font_color", Hud.DIM if sf <= 0.001 else (Hud.AMBER if is_on else Hud.CYAN))
				th_lbl.text = "%.1f kN  •  %.0f s" % [float(cur.get("cur_thrust_kn", 0.0)), float(cur.get("cur_isp", 0.0))]
				act_btn.text = "Solid Booster Ignited" if is_on else "Ignite Booster Now"
				act_btn.disabled = is_on or sf <= 0.001
			)

	# --- 2. PROPELLANT TANK MODULE (LIQUID / SOLID / MONOPROPELLANT) ---
	var max_f: float = float(p.get("max_fuel", 0.0))
	if max_f > 0.001:
		var ftype: String = str(def.get("fuel_type", "liquid"))
		var flbl_title: String = "Solid Fuel" if ftype == "solid" else "Liquid Fuel"
		var f_lbl := _add_kv(flbl_title, "%.2f / %.2f t" % [float(p["fuel"]), max_f], Hud.CYAN)
		var f_bar := ProgressBar.new()
		f_bar.max_value = max_f
		f_bar.value = float(p["fuel"])
		f_bar.show_percentage = false
		f_bar.custom_minimum_size = Vector2(0, 8)
		_body_box.add_child(f_bar)

		if ftype == "liquid":
			var lock_btn := _btn("Propellant Flow: ENABLED", Color(0.08, 0.28, 0.20), Color(0.32, 0.88, 0.56))
			lock_btn.tooltip_text = "Lock tank to block engine drain & save reserve fuel (KSP crossfeed lock)"
			lock_btn.pressed.connect(func():
				vessel.paw_toggle_fuel_lock(uid)
				_refresh_live_values()
			)
			_body_box.add_child(lock_btn)

			_live_updaters.append(func():
				var cur := vessel.get_part_by_uid(uid)
				if cur.is_empty(): return
				var fnow: float = float(cur.get("fuel", 0.0))
				var pct: int = int(round(100.0 * fnow / maxf(max_f, 0.001)))
				f_lbl.text = "%.2f / %.2f t (%d%%)" % [fnow, max_f, pct]
				f_bar.value = fnow
				var lk: bool = bool(cur.get("fuel_locked", false))
				lock_btn.text = "Propellant Flow: LOCKED" if lk else "Propellant Flow: ENABLED"
				_style_btn(lock_btn, Color(0.36, 0.14, 0.12) if lk else Color(0.08, 0.28, 0.20), Color(0.94, 0.36, 0.32) if lk else Color(0.32, 0.88, 0.56))
			)
		else:
			_live_updaters.append(func():
				var cur := vessel.get_part_by_uid(uid)
				if cur.is_empty(): return
				var fnow: float = float(cur.get("fuel", 0.0))
				f_lbl.text = "%.2f / %.2f t" % [fnow, max_f]
				f_bar.value = fnow
			)

	# --- 3. DEPLOYABLE FOLDING ANTENNA & COMMNET MODULE ---
	if bool(def.get("is_antenna", false)):
		var a_type: String = "RELAY" if bool(def.get("antenna_relay", false)) else "DIRECT"
		var r_str: String = AntennaRig.format_range_m(float(def.get("antenna_power_m", 0.0)))
		var max_q: float = float(def.get("break_q_kpa", 15.0))
		_add_kv("Rating / Type", "%s  •  %s" % [r_str, a_type], Color(0.68, 0.88, 1.0))
		var ant_st := _add_kv("Antenna State", "STOWED", Hud.CYAN)
		var sig_lbl := _add_kv("CommNet Link", "100%", Hud.GREEN)
		var q_lbl := _add_kv("Aero Limit Q", "0.0 / %.0f kPa" % max_q, Hud.TEXT)

		var ant_btn := _btn("Extend Antenna (Unfold)", Color(0.10, 0.28, 0.38), Color(0.32, 0.88, 0.98))
		ant_btn.pressed.connect(func():
			vessel.paw_toggle_antenna(uid)
			_refresh_live_values()
		)
		_body_box.add_child(ant_btn)

		var tx_btn := _btn("Transmit Science Data [U]", Color(0.10, 0.26, 0.28), Color(0.34, 0.90, 0.78))
		tx_btn.pressed.connect(func(): emit_signal("science_scan_requested"))
		_body_box.add_child(tx_btn)

		_live_updaters.append(func():
			var cur := vessel.get_part_by_uid(uid)
			if cur.is_empty(): return
			var brk: bool = bool(cur.get("antenna_broken", false))
			var dep: bool = bool(cur.get("part_deployed", false))
			var anim_v: float = float(cur.get("part_anim", 0.0))
			if brk:
				ant_st.text = "BROKEN (Aero Snap)"
				ant_st.add_theme_color_override("font_color", Hud.RED)
				ant_btn.text = "Antenna Broken"
				ant_btn.disabled = true
			else:
				ant_btn.disabled = false
				if dep and anim_v >= 0.98:
					ant_st.text = "EXTENDED"
					ant_st.add_theme_color_override("font_color", Hud.GREEN)
				elif not dep and anim_v <= 0.02:
					ant_st.text = "FOLDED / STOWED"
					ant_st.add_theme_color_override("font_color", Hud.TEXT)
				else:
					ant_st.text = "%s (%d%%)" % ["UNFOLDING" if dep else "FOLDING", int(round(anim_v * 100.0))]
					ant_st.add_theme_color_override("font_color", Hud.CYAN)
				ant_btn.text = "Retract Antenna (Fold)" if dep else "Extend Antenna (Unfold)"
				_style_btn(ant_btn, Color(0.24, 0.22, 0.12) if dep else Color(0.10, 0.28, 0.38), Color(0.92, 0.76, 0.32) if dep else Color(0.32, 0.88, 0.98))
			if vessel.comm_occluded:
				sig_lbl.text = "0% (OCCLUDED)"
				sig_lbl.add_theme_color_override("font_color", Hud.RED)
			else:
				sig_lbl.text = "%d%% (%s)" % [int(round(vessel.comm_signal_strength * 100.0)), vessel.comm_link_status]
				sig_lbl.add_theme_color_override("font_color", Hud.GREEN if vessel.comm_signal_strength > 0.5 else (Hud.AMBER if vessel.comm_signal_strength > 0.05 else Hud.RED))
			q_lbl.text = "%.1f / %.0f kPa" % [vessel.current_dyn_pressure_kpa, max_q]
			q_lbl.add_theme_color_override("font_color", Hud.RED if vessel.current_dyn_pressure_kpa > max_q * 0.75 else Hud.TEXT)
		)

	# --- 4. SOLAR PANEL ARRAY MODULE ---
	if role == "solar_panel":
		var base_ec: float = 11.0 if ptype == "solar_gigantor" else 4.5
		var s_st := _add_kv("Array State", "RETRACTED", Hud.CYAN)
		var s_ec := _add_kv("Energy Flow", "0.0 EC/s", Hud.GREEN)

		var sol_btn := _btn("Extend Solar Array", Color(0.10, 0.28, 0.42), Color(0.34, 0.82, 1.0))
		sol_btn.pressed.connect(func():
			vessel.paw_toggle_solar(uid)
			_refresh_live_values()
		)
		_body_box.add_child(sol_btn)

		_live_updaters.append(func():
			var cur := vessel.get_part_by_uid(uid)
			if cur.is_empty(): return
			var dep: bool = bool(cur.get("part_deployed", false))
			var anim_v: float = float(cur.get("part_anim", 0.0))
			if dep and anim_v > 0.5:
				s_st.text = "ECLIPSED" if vessel.in_eclipse else "DIRECT SUNLIGHT"
				s_st.add_theme_color_override("font_color", Hud.AMBER if vessel.in_eclipse else Hud.GREEN)
				s_ec.text = "+%.1f EC/s" % (0.0 if vessel.in_eclipse else base_ec * vessel.last_solar_flux)
			else:
				s_st.text = "RETRACTED" if not dep else "EXTENDING (%d%%)" % int(round(anim_v * 100.0))
				s_st.add_theme_color_override("font_color", Hud.TEXT)
				s_ec.text = "0.0 EC/s"
			sol_btn.text = "Retract Solar Array" if dep else "Extend Solar Array"
		)

	# --- 5. LANDING LEG MODULE ---
	if role == "landing_leg":
		var lg_st := _add_kv("Strut State", "RETRACTED", Hud.CYAN)
		var lg_btn := _btn("Deploy Landing Strut", Color(0.12, 0.28, 0.34), Color(0.40, 0.84, 0.96))
		lg_btn.pressed.connect(func():
			vessel.paw_toggle_leg(uid)
			_refresh_live_values()
		)
		_body_box.add_child(lg_btn)
		_live_updaters.append(func():
			var cur := vessel.get_part_by_uid(uid)
			if cur.is_empty(): return
			var dep: bool = bool(cur.get("part_deployed", false))
			var av: float = float(cur.get("part_anim", 0.0))
			lg_st.text = "DEPLOYED" if (dep and av > 0.95) else ("RETRACTED" if (not dep and av < 0.05) else ("EXTENDING" if dep else "RETRACTING"))
			lg_btn.text = "Retract Landing Strut" if dep else "Deploy Landing Strut"
		)

	# --- 6. TWO-STAGE PARACHUTE MODULE (EXACT KSP PRESSURE & ALTITUDE SLIDERS!) ---
	if role == "parachute":
		var ch_st := _add_kv("Chute State", "STOWED", Hud.CYAN)
		var safe_lbl := _add_kv("Deploy Safety", "SAFE", Hud.GREEN)

		var ch_row := HBoxContainer.new()
		ch_row.add_theme_constant_override("separation", 6)
		_body_box.add_child(ch_row)

		var dep_b := _btn("Deploy / Arm", Color(0.08, 0.32, 0.24), Color(0.34, 0.92, 0.56))
		dep_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dep_b.pressed.connect(func():
			vessel.paw_deploy_parachute(uid)
			_refresh_live_values()
		)
		ch_row.add_child(dep_b)

		var cut_b := _btn("Cut Chute", Color(0.38, 0.14, 0.12), Color(0.94, 0.38, 0.34))
		cut_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cut_b.pressed.connect(func():
			vessel.paw_cut_parachute(uid)
			_refresh_live_values()
		)
		ch_row.add_child(cut_b)

		var init_p: float = float(p.get("chute_min_pressure", KSPPhysics.CHUTE_MIN_PRESSURE_ATM))
		var init_a: float = float(p.get("chute_deploy_alt", KSPPhysics.CHUTE_FULL_DEPLOY_AGL))
		_add_slider("Min Pressure", 0.01, 0.50, 0.01, init_p, " atm", func(v: float):
			var cur := vessel.get_part_by_uid(uid)
			if not cur.is_empty():
				vessel.paw_set_chute_params(uid, v, float(cur.get("chute_deploy_alt", 750.0)))
		, "%.2f")
		_add_slider("Full Deploy Alt", 200.0, 2500.0, 50.0, init_a, " m", func(v: float):
			var cur := vessel.get_part_by_uid(uid)
			if not cur.is_empty():
				vessel.paw_set_chute_params(uid, float(cur.get("chute_min_pressure", 0.04)), v)
		)

		_live_updaters.append(func():
			var cur := vessel.get_part_by_uid(uid)
			if cur.is_empty(): return
			var st_names := ["STOWED", "ARMED", "SEMI-DEPLOYED", "FULLY DEPLOYED", "CUT"]
			var idx: int = clampi(int(vessel.chute_state), 0, st_names.size() - 1)
			ch_st.text = st_names[idx] if bool(cur["active"]) or idx == 0 or idx == 4 else "STOWED"
			var spd := vessel.surface_speed
			if spd > KSPPhysics.CHUTE_MAX_SAFE_SPEED or vessel.current_skin_temp_k > KSPPhysics.CHUTE_MAX_SAFE_TEMP_K:
				safe_lbl.text = "UNSAFE (%.0f m/s)" % spd
				safe_lbl.add_theme_color_override("font_color", Hud.RED)
			elif spd > KSPPhysics.CHUTE_MAX_SAFE_SPEED * 0.82:
				safe_lbl.text = "RISKY (%.0f m/s)" % spd
				safe_lbl.add_theme_color_override("font_color", Hud.AMBER)
			else:
				safe_lbl.text = "SAFE (%.0f m/s)" % spd
				safe_lbl.add_theme_color_override("font_color", Hud.GREEN)
			cut_b.disabled = not bool(cur["active"])
		)

	# --- 7. REACTION WHEEL / POD TORQUE MODULE ---
	var part_torque: float = float(def.get("torque", 0.0))
	if part_torque > 0.1 and role != "liquid_engine" and role != "srb" and ptype != "rcs_block" and float(def.get("lift_power", 0.0)) <= 0.01:
		var rw_btn := _btn("Reaction Wheel: ACTIVE", Color(0.10, 0.24, 0.36), Color(0.38, 0.80, 1.0))
		rw_btn.pressed.connect(func():
			vessel.paw_toggle_torque(uid)
			_refresh_live_values()
		)
		_body_box.add_child(rw_btn)
		_add_slider("Torque Authority", 0.0, 100.0, 5.0, roundf(float(p.get("torque_limit", 1.0)) * 100.0), "%", func(v: float):
			vessel.paw_set_torque_limit(uid, v / 100.0)
		)
		_live_updaters.append(func():
			var cur := vessel.get_part_by_uid(uid)
			if cur.is_empty(): return
			var on: bool = bool(cur.get("torque_enabled", true))
			var eff: float = part_torque * float(cur.get("torque_limit", 1.0)) if on else 0.0
			rw_btn.text = "Reaction Wheel: ON (%.1f kN·m)" % eff if on else "Reaction Wheel: DISABLED"
			_style_btn(rw_btn, Color(0.10, 0.24, 0.36) if on else Color(0.28, 0.18, 0.12), Color(0.38, 0.80, 1.0) if on else Color(0.90, 0.62, 0.28))
		)

	# --- 8. RCS THRUSTER POD MODULE ---
	if ptype == "rcs_block" or ptype == "rcs_tank":
		var mp_lbl := _add_kv("Monopropellant", "%.1f / %.1f" % [vessel.monopropellant, vessel.max_monopropellant], Hud.CYAN)
		if ptype == "rcs_block":
			var rcs_b := _btn("RCS Thruster Pod: ENABLED", Color(0.10, 0.26, 0.36), Color(0.40, 0.88, 1.0))
			rcs_b.pressed.connect(func():
				vessel.paw_toggle_rcs_part(uid)
				_refresh_live_values()
			)
			_body_box.add_child(rcs_b)
			_add_slider("RCS Thrust Limiter", 0.0, 100.0, 5.0, roundf(float(p.get("rcs_thrust_limit", 1.0)) * 100.0), "%", func(v: float):
				vessel.paw_set_rcs_limit(uid, v / 100.0)
			)
			_live_updaters.append(func():
				var cur := vessel.get_part_by_uid(uid)
				if cur.is_empty(): return
				mp_lbl.text = "%.1f / %.1f" % [vessel.monopropellant, vessel.max_monopropellant]
				var on: bool = bool(cur.get("rcs_part_enabled", true))
				rcs_b.text = "RCS Thruster Pod: ENABLED" if on else "RCS Thruster Pod: DISABLED"
				_style_btn(rcs_b, Color(0.10, 0.26, 0.36) if on else Color(0.32, 0.16, 0.12), Color(0.40, 0.88, 1.0) if on else Color(0.92, 0.50, 0.34))
			)
		else:
			_live_updaters.append(func():
				mp_lbl.text = "%.1f / %.1f" % [vessel.monopropellant, vessel.max_monopropellant]
			)

	# --- 9. DECOUPLER / RADIAL DECOUPLER / LAUNCH CLAMP / FAIRING MODULE ---
	if role == "decoupler" or role == "radial_decoupler" or ptype == "launch_clamp":
		var dec_txt: String = "Release Launch Clamp" if ptype == "launch_clamp" else ("Decouple Radial Booster" if role == "radial_decoupler" else "Decouple Stage Now")
		var dec_b := _btn(dec_txt, Color(0.40, 0.18, 0.10), Color(0.98, 0.56, 0.22))
		dec_b.pressed.connect(func():
			var org: PackedFloat64Array = get_origin_cb.call() if get_origin_cb.is_valid() else vessel.pos_d
			vessel.paw_decouple_part(uid, debris_root, org)
			close_paw()
		)
		_body_box.add_child(dec_b)

	if ptype == "fairing_base" and bool(p.get("fairing_built", false)) and not bool(p.get("fairing_jettisoned", false)):
		var fb := _btn("Deploy Payload Fairing", Color(0.36, 0.22, 0.10), Color(0.98, 0.66, 0.24))
		fb.pressed.connect(func():
			var org: PackedFloat64Array = get_origin_cb.call() if get_origin_cb.is_valid() else vessel.pos_d
			vessel.paw_deploy_fairing(uid, debris_root, org)
			fb.text = "Fairing Deployed"
			fb.disabled = true
		)
		_body_box.add_child(fb)

	# --- 10. HEAT SHIELD ABLATOR & THERMAL MODULE ---
	if role == "heat_shield":
		var abl_l := _add_kv("Ablator", "%.0f / %.0f" % [vessel.ablator_remaining, vessel.max_ablator], Hud.AMBER)
		var aln_l := _add_kv("Shield Attitude", "STANDBY", Hud.TEXT)
		_live_updaters.append(func():
			abl_l.text = "%.0f / %.0f" % [vessel.ablator_remaining, vessel.max_ablator]
			aln_l.text = "RETROGRADE SHIELDED" if vessel.heat_shield_aligned else "STANDBY / OFF-AXIS"
			aln_l.add_theme_color_override("font_color", Hud.GREEN if vessel.heat_shield_aligned else Hud.TEXT)
		)

	# --- 11. POWER & SCIENCE BAY / POD TELEMETRY ---
	if ptype == "rtg_generator":
		_add_kv("Nuclear Output", "+1.65 EC/s (Continuous)", Hud.GREEN)
	if bool(def.get("is_pod", false)) or ptype == "battery_bank" or ptype == "science_lab":
		var ec_l := _add_kv("Electric Charge", "%.0f / %.0f" % [vessel.electric_charge, vessel.max_electric_charge], Hud.CYAN)
		_live_updaters.append(func():
			ec_l.text = "%.0f / %.0f (%+.1f/s)" % [vessel.electric_charge, vessel.max_electric_charge, vessel.net_ec_rate]
		)
	if bool(def.get("is_pod", false)) or ptype == "science_lab":
		var sc_btn := _btn("Run Crew / Science Experiment [U]" if bool(def.get("is_pod", false)) else "Observe Materials Bay [U]",
			Color(0.10, 0.28, 0.30), Color(0.34, 0.92, 0.80))
		sc_btn.pressed.connect(func(): emit_signal("science_scan_requested"))
		_body_box.add_child(sc_btn)

	# Universal thermal readout at bottom (exact KSP Part Thermal Data!)
	var tmp_l := _add_kv("Skin / Int Temp", "288 / 288 K", Hud.DIM)
	_live_updaters.append(func():
		var ratio := vessel.current_skin_temp_k / maxf(vessel.max_skin_temp_k, 100.0)
		tmp_l.text = "%.0f K / %.0f K" % [vessel.current_skin_temp_k, vessel.current_internal_temp_k]
		tmp_l.add_theme_color_override("font_color", Hud.RED if ratio > 0.65 else (Hud.AMBER if ratio > 0.40 else Hud.DIM))
	)


# ---------------------------------------------------------------------------
# Compact Aerospace Widget Helpers
# ---------------------------------------------------------------------------

func _lbl(txt: String, sz: int, col: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	if bold:
		l.add_theme_constant_override("outline_size", 2)
		l.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.07))
	return l


func _add_kv(key_txt: String, val_txt: String, val_col: Color) -> Label:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	_body_box.add_child(r)
	var kl := _lbl(key_txt, 12, Color(0.62, 0.74, 0.86))
	kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(kl)
	var vl := _lbl(val_txt, 12, val_col, true)
	r.add_child(vl)
	return vl


func _add_slider(caption: String, vmin: float, vmax: float, step: float, init_val: float,
		suffix: String, on_change: Callable, fmt: String = "%.0f") -> HSlider:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_body_box.add_child(box)

	var top := HBoxContainer.new()
	box.add_child(top)
	var kl := _lbl(caption, 12, Color(0.72, 0.84, 0.94))
	kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(kl)
	var vl := _lbl((fmt % init_val) + suffix, 12, Hud.CYAN, true)
	top.add_child(vl)

	var sl := HSlider.new()
	sl.min_value = vmin
	sl.max_value = vmax
	sl.step = step
	sl.value = clampf(init_val, vmin, vmax)
	sl.focus_mode = Control.FOCUS_NONE
	sl.value_changed.connect(func(v: float):
		vl.text = (fmt % v) + suffix
		on_change.call(v)
	)
	box.add_child(sl)
	return sl


func _btn(txt: String, bg_col: Color, border_col: Color, sz: int = 12) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", sz)
	b.custom_minimum_size = Vector2(0, 28)
	_style_btn(b, bg_col, border_col)
	return b


func _style_btn(b: Button, bg_col: Color, border_col: Color) -> void:
	for pair in [["normal", bg_col], ["hover", bg_col.lightened(0.14)], ["pressed", bg_col.darkened(0.16)], ["disabled", Color(0.10, 0.12, 0.16, 0.65)]]:
		var sb := Hud.box(8, 3, 6, pair[1])
		sb.border_color = border_col if pair[0] != "disabled" else Color(0.32, 0.36, 0.42, 0.45)
		b.add_theme_stylebox_override(pair[0], sb)
	b.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	b.add_theme_color_override("font_disabled_color", Color(0.50, 0.56, 0.64))
