extends Node3D

## Complete KSP-Inspired 3D Spaceflight & Interplanetary Exploration Controller.
## Manages:
##   - 8-Body Solar System (Solis, Veridia, Terra, Luna, Ares, Cryon, Nehal, Laiba) with Floating Origin
##   - Blender Launchpad on Terra + High-Res Local Landing Patches on every planet
##   - RocketVessel 6-DOF physics, SAS autopilot, staging, parachute & landing legs
##   - 3D Interactive Solar System Map View [M] with Keplerian Orbit & Target Guidance
##   - Full KSP HUD: Navball, Altimeter, Throttle, Staging Stack, Time Warp, Science & Flag Planting!

const LAUNCHPAD_GLB: String = "res://assets/models/env/env_launchpad.glb"
const WARP_LEVELS: Array[float] = [1.0, 2.0, 5.0, 15.0, 50.0, 200.0, 1000.0, 2500.0]

var solar: SolarSystem
var planet_renderers: Dictionary = {} # body_id -> PlanetRenderer
var vessel: RocketVessel
var launchpad_node: Node3D
var fx_world_root: Node3D
var debris_root: Node3D
var map_view: MapView

# Floating origin 64-bit reference
var origin_d: PackedFloat64Array = OrbitalMath.v64(0.0, 0.0, 0.0)
var dominant_body: CelestialBody
var target_body: CelestialBody

# Environment & Lighting
var sun_light: DirectionalLight3D
var sky_mat: ShaderMaterial
var world_env: WorldEnvironment

# Flight Camera
var flight_camera: Camera3D
var cam_yaw: float = 0.65
var cam_pitch: float = -0.22
var cam_dist: float = 16.0
var _cam_orbiting: bool = false
var _vel_mode_orbit: bool = false

# Simulation & Warp
var sim_time: float = 0.0
var warp_index: int = 0
var map_mode: bool = false
var planted_flags: Array[Dictionary] = [] # { node, body, normal }
var _orbit_info: Dictionary = {}
var _guidance_info: Dictionary = {}

# HUD Nodes
var ui_root: Control
var navball: NavballControl
var alt_lbl: Label
var vspeed_lbl: Label
var soi_lbl: Label
var atmo_bar: ProgressBar
var warp_lbl: Label
var speed_lbl: Label
var speed_mode_btn: Button
var throttle_bar: ProgressBar
var throttle_pct_lbl: Label
var vessel_stats_lbl: Label
var orbit_info_lbl: RichTextLabel
var guidance_lbl: Label
var stage_panel_box: VBoxContainer
var sas_buttons: Dictionary = {}
var target_buttons: Dictionary = {}
var map_focus_bar: PanelContainer
var map_btn: Button
var gear_btn: Button
var chute_btn: Button
var solar_btn: Button
var flag_btn: Button
var toast_lbl: Label
var modal_overlay: PanelContainer
var modal_title: Label
var modal_body: RichTextLabel
var modal_flag_btn: Button
var modal_continue_btn: Button
var _toast_timer: float = 0.0
var _hud_accum: float = 0.0
var _was_in_orbit: bool = false


func _ready() -> void:
	solar = SolarSystem.new()
	dominant_body = solar.get_body("terra")
	target_body = solar.get_body(GameState.target_body_id)
	if target_body == null:
		target_body = solar.get_body("luna")

	_setup_lighting_and_sky()
	_setup_world_nodes()
	_setup_vessel()
	_setup_map_view()
	_setup_hud()

	_sync_world_transforms(true)
	_show_toast("On Terra Launchpad! Hold [Shift] or press [Z] for Full Throttle, then press [SPACE] to Launch!")


func _setup_lighting_and_sky() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://assets/shaders/starfield_sky.gdshader")
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.28, 0.34, 0.45)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.18
	world_env.environment = env
	add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.name = "SolisDirectionalLight"
	sun_light.light_color = Color(1.0, 0.96, 0.90)
	sun_light.light_energy = 1.9
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_max_distance = 220.0
	add_child(sun_light)

	var preset: int = GameState.quality_preset_index
	GameState.apply_render_scale(get_viewport(), preset)
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096, 4096][preset], true)
	env.glow_enabled = preset > 0


func _setup_world_nodes() -> void:
	fx_world_root = Node3D.new()
	fx_world_root.name = "FXWorldRoot"
	add_child(fx_world_root)

	debris_root = Node3D.new()
	debris_root.name = "DebrisRoot"
	add_child(debris_root)

	# Build 3D procedural spherical planets for the whole star system
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		var pr := PlanetRenderer.new()
		var res: int = 30 if (bid == "terra" or bid == "luna" or bid == "ares") else 24
		pr.setup(b, res)
		add_child(pr)
		planet_renderers[bid] = pr

	# Instantiate Blender Launch Pad on Terra's Space Center plateau
	if ResourceLoader.exists(LAUNCHPAD_GLB):
		var sc = load(LAUNCHPAD_GLB)
		if sc is PackedScene:
			launchpad_node = sc.instantiate() as Node3D
			launchpad_node.name = "TerraLaunchPad"
			add_child(launchpad_node)
			launchpad_node.add_child(SpaceCenter.build())

	flight_camera = Camera3D.new()
	flight_camera.name = "FlightCamera"
	flight_camera.fov = 56.0
	flight_camera.near = 0.25
	flight_camera.far = 950000.0
	add_child(flight_camera)
	flight_camera.make_current()


func _setup_vessel() -> void:
	vessel = RocketVessel.new()
	vessel.name = "ActiveRocket"
	add_child(vessel)

	var bp := GameState.active_blueprint
	if bp.is_empty():
		bp = PartCatalog.get_presets()[1].duplicate(true)
	vessel.build_from_blueprint(bp)
	vessel.place_on_launchpad(solar.get_body("terra"))

	origin_d = vessel.pos_d.duplicate()

	vessel.stage_fired.connect(_on_stage_fired)
	vessel.landed_safely.connect(_on_landed_safely)
	vessel.vessel_crashed.connect(_on_vessel_crashed)
	vessel.status_message.connect(_show_toast)


func _setup_map_view() -> void:
	map_view = MapView.new()
	map_view.name = "SolarSystemMap"
	map_view.setup(solar)
	add_child(map_view)


# ---------------------------------------------------------------------------
# KSP-Style Aerospace Flight HUD
# ---------------------------------------------------------------------------

func _setup_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	ui_root = Control.new()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui_root)

	# --- TOP ALTIMETER & TIME WARP BAR ---
	var top_panel := PanelContainer.new()
	top_panel.anchor_left = 0.5
	top_panel.anchor_right = 0.5
	top_panel.offset_left = -355
	top_panel.offset_right = 355
	top_panel.offset_top = 8
	top_panel.offset_bottom = 78
	top_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.04, 0.07, 0.12, 0.92), Color(0.26, 0.52, 0.82, 0.80), 10, 1, 8))
	ui_root.add_child(top_panel)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 14)
	top_panel.add_child(top_h)

	# SOI + Warp Column
	var warp_v := VBoxContainer.new()
	warp_v.custom_minimum_size = Vector2(185, 0)
	top_h.add_child(warp_v)
	soi_lbl = UITheme.make_label("SOI: TERRA", 13, Color(0.45, 0.85, 1.0))
	warp_v.add_child(soi_lbl)
	var warp_row := HBoxContainer.new()
	warp_row.add_theme_constant_override("separation", 4)
	warp_v.add_child(warp_row)
	var w_dn := Button.new()
	w_dn.text = "<<"
	w_dn.add_theme_font_size_override("font_size", 11)
	UITheme.style_button(w_dn)
	w_dn.pressed.connect(_change_warp.bind(-1))
	warp_row.add_child(w_dn)
	warp_lbl = UITheme.make_label("WARP 1x", 12, Color(0.95, 0.85, 0.35), HORIZONTAL_ALIGNMENT_CENTER)
	warp_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	warp_row.add_child(warp_lbl)
	var w_up := Button.new()
	w_up.text = ">>"
	w_up.add_theme_font_size_override("font_size", 11)
	UITheme.style_button(w_up)
	w_up.pressed.connect(_change_warp.bind(1))
	warp_row.add_child(w_up)

	# Altimeter Center Column
	var alt_v := VBoxContainer.new()
	alt_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(alt_v)
	alt_lbl = UITheme.make_label("ALT 0 m  |  RADAR 0 m", 20, Color(0.95, 0.98, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
	alt_v.add_child(alt_lbl)
	vspeed_lbl = UITheme.make_label("V/S +0.0 m/s  |  G-LOAD 1.0G", 12, Color(0.68, 0.84, 0.98), HORIZONTAL_ALIGNMENT_CENTER)
	alt_v.add_child(vspeed_lbl)

	# Atmosphere Bar Column
	var atmo_v := VBoxContainer.new()
	atmo_v.custom_minimum_size = Vector2(130, 0)
	top_h.add_child(atmo_v)
	atmo_v.add_child(UITheme.make_label("ATMOSPHERE", 11, Color(0.55, 0.82, 1.0), HORIZONTAL_ALIGNMENT_CENTER))
	atmo_bar = ProgressBar.new()
	atmo_bar.min_value = 0.0
	atmo_bar.max_value = 100.0
	atmo_bar.value = 100.0
	atmo_bar.show_percentage = false
	atmo_bar.custom_minimum_size = Vector2(0, 16)
	UITheme.style_bar(atmo_bar, Color(0.28, 0.72, 1.0))
	atmo_v.add_child(atmo_bar)

	# --- LEFT STAGE & FUEL STACK ---
	var left_panel := PanelContainer.new()
	left_panel.offset_left = 10
	left_panel.offset_top = 14
	left_panel.offset_right = 248
	left_panel.offset_bottom = 415
	left_panel.add_theme_stylebox_override("panel", UITheme.panel_style())
	ui_root.add_child(left_panel)

	var left_v := VBoxContainer.new()
	left_v.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_v)

	left_v.add_child(UITheme.make_section_header("Staging & Propellant"))

	var stage_btn := Button.new()
	stage_btn.text = "FIRE NEXT STAGE [SPACE]"
	stage_btn.add_theme_font_size_override("font_size", 12)
	UITheme.style_button(stage_btn, Color(0.55, 0.28, 0.06, 0.96), Color(1.0, 0.66, 0.22))
	stage_btn.pressed.connect(func(): vessel.fire_next_stage(debris_root, origin_d))
	left_v.add_child(stage_btn)

	vessel_stats_lbl = UITheme.make_label("", 12, Color(0.86, 0.92, 0.98))
	left_v.add_child(vessel_stats_lbl)

	var stg_scroll := ScrollContainer.new()
	stg_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_v.add_child(stg_scroll)

	stage_panel_box = VBoxContainer.new()
	stage_panel_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_panel_box.add_theme_constant_override("separation", 5)
	stg_scroll.add_child(stage_panel_box)

	# --- BOTTOM-LEFT THROTTLE & CONTROLS ---
	var thr_panel := PanelContainer.new()
	thr_panel.anchor_top = 1.0
	thr_panel.anchor_bottom = 1.0
	thr_panel.offset_left = 10
	thr_panel.offset_top = -238
	thr_panel.offset_right = 248
	thr_panel.offset_bottom = -10
	thr_panel.add_theme_stylebox_override("panel", UITheme.panel_style())
	ui_root.add_child(thr_panel)

	var thr_v := VBoxContainer.new()
	thr_v.add_theme_constant_override("separation", 6)
	thr_panel.add_child(thr_v)

	thr_v.add_child(UITheme.make_section_header("Throttle & Engines"))
	throttle_pct_lbl = UITheme.make_label("THROTTLE: 0%", 15, Color(1.0, 0.78, 0.28))
	thr_v.add_child(throttle_pct_lbl)

	throttle_bar = ProgressBar.new()
	throttle_bar.min_value = 0.0
	throttle_bar.max_value = 100.0
	throttle_bar.value = 0.0
	throttle_bar.show_percentage = false
	throttle_bar.custom_minimum_size = Vector2(0, 18)
	UITheme.style_bar(throttle_bar, Color(0.98, 0.66, 0.16))
	thr_v.add_child(throttle_bar)

	var tbtn_row := HBoxContainer.new()
	tbtn_row.add_theme_constant_override("separation", 5)
	thr_v.add_child(tbtn_row)
	var cut_b := Button.new(); cut_b.text = "CUT [X]"; cut_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(cut_b, Color(0.38, 0.12, 0.12), Color(0.85, 0.30, 0.30))
	cut_b.pressed.connect(func(): vessel.throttle = 0.0)
	tbtn_row.add_child(cut_b)
	var mid_b := Button.new(); mid_b.text = "50%"; mid_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(mid_b)
	mid_b.pressed.connect(func(): vessel.throttle = 0.5)
	tbtn_row.add_child(mid_b)
	var max_b := Button.new(); max_b.text = "FULL [Z]"; max_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(max_b, Color(0.12, 0.44, 0.22), Color(0.38, 0.92, 0.52))
	max_b.pressed.connect(func(): vessel.throttle = 1.0)
	tbtn_row.add_child(max_b)

	var keys_l := UITheme.make_label("Shift/Ctrl: Throttle  |  W/S/A/D/Q/E: Steer\nRight-Drag: Orbit Cam  |  Scroll: Zoom\n, / . : Time Warp  |  M: Solar Map", 11, Color(0.64, 0.76, 0.88))
	thr_v.add_child(keys_l)

	# --- BOTTOM-CENTER NAVBALL + SAS PANEL ---
	var nav_wrap := PanelContainer.new()
	nav_wrap.anchor_left = 0.5
	nav_wrap.anchor_right = 0.5
	nav_wrap.anchor_top = 1.0
	nav_wrap.anchor_bottom = 1.0
	nav_wrap.offset_left = -225
	nav_wrap.offset_right = 225
	nav_wrap.offset_top = -238
	nav_wrap.offset_bottom = -8
	nav_wrap.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.04, 0.065, 0.11, 0.90), Color(0.24, 0.48, 0.78, 0.75), 12, 1, 8))
	ui_root.add_child(nav_wrap)

	var nav_h := HBoxContainer.new()
	nav_h.add_theme_constant_override("separation", 10)
	nav_wrap.add_child(nav_h)

	# Left SAS Mode Column
	var sas_v := VBoxContainer.new()
	sas_v.custom_minimum_size = Vector2(115, 0)
	sas_v.add_theme_constant_override("separation", 4)
	nav_h.add_child(sas_v)
	sas_v.add_child(UITheme.make_label("SAS AUTOPILOT [T]", 10, Color(0.50, 0.85, 1.0), HORIZONTAL_ALIGNMENT_CENTER))
	var sas_defs := [
		[RocketVessel.SASMode.STAB,       "STAB HOLD"],
		[RocketVessel.SASMode.PROGRADE,   "PROGRADE"],
		[RocketVessel.SASMode.RETROGRADE, "RETROGRADE"],
		[RocketVessel.SASMode.RADIAL_OUT, "RADIAL UP"],
		[RocketVessel.SASMode.TARGET,     "TGT TRANSFER"],
		[RocketVessel.SASMode.AUTO_LAND,  "AUTO-LAND"],
		[RocketVessel.SASMode.OFF,        "SAS OFF"],
	]
	for sd in sas_defs:
		var sb := Button.new()
		sb.text = sd[1]
		sb.add_theme_font_size_override("font_size", 10)
		sb.pressed.connect(_set_sas_mode.bind(sd[0]))
		sas_v.add_child(sb)
		sas_buttons[sd[0]] = sb

	# Center Navball + Speed Readout
	var ball_v := VBoxContainer.new()
	ball_v.alignment = BoxContainer.ALIGNMENT_CENTER
	nav_h.add_child(ball_v)

	var spd_row := HBoxContainer.new()
	spd_row.alignment = BoxContainer.ALIGNMENT_CENTER
	spd_row.add_theme_constant_override("separation", 6)
	ball_v.add_child(spd_row)
	speed_mode_btn = Button.new()
	speed_mode_btn.text = "SRF"
	speed_mode_btn.add_theme_font_size_override("font_size", 10)
	UITheme.style_button(speed_mode_btn)
	speed_mode_btn.pressed.connect(func(): _vel_mode_orbit = not _vel_mode_orbit; speed_mode_btn.text = "ORB" if _vel_mode_orbit else "SRF")
	spd_row.add_child(speed_mode_btn)
	speed_lbl = UITheme.make_label("0.0 m/s", 16, Color(0.50, 1.0, 0.62))
	spd_row.add_child(speed_lbl)

	navball = NavballControl.new()
	ball_v.add_child(navball)

	# Right Instrument Quick Toggles
	var inst_v := VBoxContainer.new()
	inst_v.custom_minimum_size = Vector2(115, 0)
	inst_v.add_theme_constant_override("separation", 5)
	nav_h.add_child(inst_v)
	inst_v.add_child(UITheme.make_label("INSTRUMENTS", 10, Color(0.50, 0.85, 1.0), HORIZONTAL_ALIGNMENT_CENTER))

	gear_btn = Button.new(); gear_btn.text = "GEAR: UP [G]"; gear_btn.add_theme_font_size_override("font_size", 10)
	UITheme.style_button(gear_btn)
	gear_btn.pressed.connect(func(): vessel.toggle_gear())
	inst_v.add_child(gear_btn)

	chute_btn = Button.new(); chute_btn.text = "CHUTE [P]"; chute_btn.add_theme_font_size_override("font_size", 10)
	UITheme.style_button(chute_btn)
	chute_btn.pressed.connect(func(): vessel.deploy_parachutes())
	inst_v.add_child(chute_btn)

	solar_btn = Button.new(); solar_btn.text = "SOLAR / SCAN [U]"; solar_btn.add_theme_font_size_override("font_size", 10)
	UITheme.style_button(solar_btn, Color(0.12, 0.28, 0.42), Color(0.32, 0.85, 0.96))
	solar_btn.pressed.connect(_run_solar_and_science)
	inst_v.add_child(solar_btn)

	flag_btn = Button.new(); flag_btn.text = "PLANT FLAG"; flag_btn.add_theme_font_size_override("font_size", 10)
	flag_btn.disabled = true
	UITheme.style_button(flag_btn, Color(0.32, 0.24, 0.08), Color(0.96, 0.78, 0.22))
	flag_btn.pressed.connect(_plant_flag)
	inst_v.add_child(flag_btn)

	map_btn = Button.new(); map_btn.text = "SOLAR MAP [M]"; map_btn.add_theme_font_size_override("font_size", 11)
	UITheme.style_button(map_btn, Color(0.16, 0.24, 0.48), Color(0.45, 0.68, 1.0))
	map_btn.pressed.connect(_toggle_map_view)
	inst_v.add_child(map_btn)

	# --- TOP-RIGHT ORBIT, TARGET PLANET & NAVIGATION PANEL ---
	var right_panel := PanelContainer.new()
	right_panel.anchor_left = 1.0
	right_panel.anchor_right = 1.0
	right_panel.offset_left = -310
	right_panel.offset_top = 14
	right_panel.offset_right = -10
	right_panel.offset_bottom = 458
	right_panel.add_theme_stylebox_override("panel", UITheme.panel_style())
	ui_root.add_child(right_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right_panel.add_child(rv)

	rv.add_child(UITheme.make_section_header("Orbital Telemetry"))
	orbit_info_lbl = RichTextLabel.new()
	orbit_info_lbl.bbcode_enabled = true
	orbit_info_lbl.fit_content = true
	orbit_info_lbl.scroll_active = false
	orbit_info_lbl.add_theme_font_size_override("normal_font_size", 12)
	rv.add_child(orbit_info_lbl)

	rv.add_child(HSeparator.new())
	rv.add_child(UITheme.make_section_header("Destination Planet Target"))

	var tgt_grid := GridContainer.new()
	tgt_grid.columns = 3
	tgt_grid.add_theme_constant_override("h_separation", 4)
	tgt_grid.add_theme_constant_override("v_separation", 4)
	rv.add_child(tgt_grid)

	for bid in ["luna", "ares", "veridia", "cryon", "nehal", "laiba", "terra"]:
		var b := solar.get_body(bid)
		var tb := Button.new()
		tb.text = b.display_name
		tb.add_theme_font_size_override("font_size", 11)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(_select_target_body.bind(bid))
		tgt_grid.add_child(tb)
		target_buttons[bid] = tb

	guidance_lbl = UITheme.make_label("", 12, Color(1.0, 0.56, 0.94))
	guidance_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(guidance_lbl)

	rv.add_child(HSeparator.new())
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 6)
	rv.add_child(act_row)

	var rev_btn := Button.new()
	rev_btn.text = "Revert Launch"
	rev_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(rev_btn, Color(0.28, 0.18, 0.10), Color(0.90, 0.58, 0.24))
	rev_btn.pressed.connect(func(): get_tree().reload_current_scene())
	act_row.add_child(rev_btn)

	var vab_btn := Button.new()
	vab_btn.text = "Back to VAB"
	vab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(vab_btn, Color(0.14, 0.24, 0.36), Color(0.38, 0.68, 0.96))
	vab_btn.pressed.connect(func(): SoundManager.stop_engine(); GameState.return_to_vab())
	act_row.add_child(vab_btn)

	# --- MAP FOCUS BAR (Visible only when Map View is ON) ---
	map_focus_bar = PanelContainer.new()
	map_focus_bar.anchor_left = 0.5
	map_focus_bar.anchor_right = 0.5
	map_focus_bar.offset_left = -360
	map_focus_bar.offset_right = 360
	map_focus_bar.offset_top = 86
	map_focus_bar.offset_bottom = 128
	map_focus_bar.visible = false
	map_focus_bar.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.05, 0.08, 0.16, 0.92), Color(0.45, 0.72, 1.0, 0.85), 8, 1, 6))
	ui_root.add_child(map_focus_bar)

	var mfh := HBoxContainer.new()
	mfh.add_theme_constant_override("separation", 6)
	map_focus_bar.add_child(mfh)
	mfh.add_child(UITheme.make_label("MAP FOCUS:", 11, Color(0.65, 0.85, 1.0)))
	for fid in ["ship", "terra", "luna", "ares", "veridia", "cryon", "nehal", "laiba", "solis"]:
		var fb := Button.new()
		fb.text = fid.capitalize()
		fb.add_theme_font_size_override("font_size", 11)
		UITheme.style_button(fb)
		fb.pressed.connect(func(): map_view.focus_body(fid))
		mfh.add_child(fb)

	# --- TOAST NOTIFICATION BANNER ---
	toast_lbl = UITheme.make_label("", 15, Color(1.0, 0.98, 0.86), HORIZONTAL_ALIGNMENT_CENTER)
	toast_lbl.anchor_left = 0.5
	toast_lbl.anchor_right = 0.5
	toast_lbl.offset_left = -380
	toast_lbl.offset_right = 380
	toast_lbl.offset_top = 132
	toast_lbl.offset_bottom = 166
	ui_root.add_child(toast_lbl)

	# --- LANDING CELEBRATION / CRASH REPORT MODAL ---
	modal_overlay = PanelContainer.new()
	modal_overlay.anchor_left = 0.5
	modal_overlay.anchor_right = 0.5
	modal_overlay.anchor_top = 0.5
	modal_overlay.anchor_bottom = 0.5
	modal_overlay.offset_left = -240
	modal_overlay.offset_right = 240
	modal_overlay.offset_top = -140
	modal_overlay.offset_bottom = 140
	modal_overlay.visible = false
	modal_overlay.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.05, 0.09, 0.16, 0.96), Color(0.38, 0.90, 0.65, 0.92), 12, 2, 16))
	ui_root.add_child(modal_overlay)

	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 10)
	modal_overlay.add_child(mv)

	modal_title = UITheme.make_label("PLANETARY LANDING!", 22, Color(0.45, 1.0, 0.65), HORIZONTAL_ALIGNMENT_CENTER)
	mv.add_child(modal_title)

	modal_body = RichTextLabel.new()
	modal_body.bbcode_enabled = true
	modal_body.fit_content = true
	modal_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_body.add_theme_font_size_override("normal_font_size", 14)
	mv.add_child(modal_body)

	var mbtns := HBoxContainer.new()
	mbtns.add_theme_constant_override("separation", 8)
	mv.add_child(mbtns)

	modal_flag_btn = Button.new()
	modal_flag_btn.text = "Plant Flag & Scan"
	modal_flag_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(modal_flag_btn, Color(0.32, 0.24, 0.06), Color(1.0, 0.80, 0.25))
	modal_flag_btn.pressed.connect(func(): _plant_flag(); _run_solar_and_science(); modal_overlay.visible = false)
	mbtns.add_child(modal_flag_btn)

	modal_continue_btn = Button.new()
	modal_continue_btn.text = "Continue / Launch Again"
	modal_continue_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(modal_continue_btn, Color(0.12, 0.45, 0.24), Color(0.36, 0.95, 0.52))
	modal_continue_btn.pressed.connect(func(): modal_overlay.visible = false)
	mbtns.add_child(modal_continue_btn)

	var m_rev := Button.new()
	m_rev.text = "Revert"
	UITheme.style_button(m_rev)
	m_rev.pressed.connect(func(): get_tree().reload_current_scene())
	mbtns.add_child(m_rev)

	var m_vab := Button.new()
	m_vab.text = "VAB"
	UITheme.style_button(m_vab)
	m_vab.pressed.connect(func(): SoundManager.stop_engine(); GameState.return_to_vab())
	mbtns.add_child(m_vab)

	_refresh_sas_buttons()
	_refresh_target_buttons()
	_rebuild_stage_stack_hud()


# ---------------------------------------------------------------------------
# Input & Simulation Loop
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				vessel.fire_next_stage(debris_root, origin_d)
			KEY_Z:
				vessel.throttle = 1.0
				_force_realtime_warp()
			KEY_X:
				vessel.throttle = 0.0
			KEY_T:
				vessel.sas_enabled = not vessel.sas_enabled
				if vessel.sas_enabled and vessel.sas_mode == RocketVessel.SASMode.OFF:
					vessel.sas_mode = RocketVessel.SASMode.STAB
				_refresh_sas_buttons()
				SoundManager.play_sfx("click", -9.0)
			KEY_G:
				vessel.toggle_gear()
			KEY_P:
				vessel.deploy_parachutes()
			KEY_U:
				_run_solar_and_science()
			KEY_M:
				_toggle_map_view()
			KEY_PERIOD:
				_change_warp(1)
			KEY_COMMA:
				_change_warp(-1)

	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_LEFT:
			if event.button_index == MOUSE_BUTTON_RIGHT:
				_cam_orbiting = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			if map_mode:
				map_view.cam_dist = clampf(map_view.cam_dist * 0.85, 8.0, 1800.0)
			else:
				cam_dist = clampf(cam_dist * 0.88, 5.5, 180.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			if map_mode:
				map_view.cam_dist = clampf(map_view.cam_dist * 1.18, 8.0, 1800.0)
			else:
				cam_dist = clampf(cam_dist * 1.14, 5.5, 180.0)

	elif event is InputEventMouseMotion and _cam_orbiting:
		if map_mode:
			map_view.cam_yaw -= event.relative.x * 0.007
			map_view.cam_pitch = clampf(map_view.cam_pitch - event.relative.y * 0.007, -1.48, 1.48)
		else:
			cam_yaw -= event.relative.x * 0.007
			cam_pitch = clampf(cam_pitch - event.relative.y * 0.007, -1.35, 1.35)


func _physics_process(delta: float) -> void:
	# Continuous flight inputs
	if Input.is_key_pressed(KEY_SHIFT):
		vessel.throttle = clampf(vessel.throttle + delta * 0.65, 0.0, 1.0)
		_force_realtime_warp()
	if Input.is_key_pressed(KEY_CTRL):
		vessel.throttle = clampf(vessel.throttle - delta * 0.65, 0.0, 1.0)

	var pitch: float = 0.0
	var yaw: float = 0.0
	var roll: float = 0.0
	if Input.is_key_pressed(KEY_W): pitch -= 1.0
	if Input.is_key_pressed(KEY_S): pitch += 1.0
	if Input.is_key_pressed(KEY_A): yaw += 1.0
	if Input.is_key_pressed(KEY_D): yaw -= 1.0
	if Input.is_key_pressed(KEY_Q): roll += 1.0
	if Input.is_key_pressed(KEY_E): roll -= 1.0
	vessel.set_manual_control(pitch, yaw, roll)

	# Safety auto-drop Time Warp inside atmosphere, near ground, or under thrust
	var warp: float = WARP_LEVELS[warp_index]
	if warp > 1.0:
		if vessel.state != RocketVessel.VesselState.FLYING \
				or vessel.throttle > 0.01 \
				or vessel.current_atmo_density > 0.004 \
				or vessel.current_altitude_agl < 950.0:
			warp_index = 0
			warp = 1.0

	var dt_sim: float = delta * warp
	sim_time += dt_sim
	solar.update_positions(sim_time)

	# Patched-conics Sphere of Influence check!
	var new_dom := solar.find_dominant_body(vessel.pos_d)
	if new_dom != dominant_body:
		var old_name := dominant_body.display_name
		dominant_body = new_dom
		warp_index = mini(warp_index, 2) # Gently drop high warp on SOI entry so player doesn't overshoot!
		_show_toast("Entered %s Sphere of Influence! (Left %s)" % [dominant_body.display_name, old_name])
		if dominant_body.id != "terra" and dominant_body.id != "solis":
			if GameState.award_milestone("soi_" + dominant_body.id, "Reached %s SOI" % dominant_body.display_name, 30.0 * dominant_body.science_multiplier):
				SoundManager.play_sfx("science", -6.0)

	# Compute live Transfer Guidance & Orbital Elements
	_guidance_info = OrbitalMath.compute_transfer_guidance(
		vessel.pos_d, vessel.vel_d, dominant_body, target_body, solar.get_body("solis")
	)
	var tgt_burn_dir: Vector3 = _guidance_info.get("burn_dir", Vector3.ZERO)

	# Step rocket physics
	vessel.step_physics(dt_sim, warp, dominant_body, tgt_burn_dir, origin_d, fx_world_root)

	# Floating Origin Recenter (keeps 32-bit GPU rendering razor-sharp across millions of meters!)
	# On the pad the origin follows the rocket every frame. Otherwise the planet's spin slides the whole
	# scene through the shadow map and the shadows crawl over the hull.
	if vessel.state == RocketVessel.VesselState.LANDED or OrbitalMath.dist64(vessel.pos_d, origin_d) > 180.0:
		origin_d = vessel.pos_d.duplicate()

	# Compute live Keplerian orbital elements relative to dominant body
	var rel_p := OrbitalMath.to_vec3(OrbitalMath.sub64(vessel.pos_d, dominant_body.pos_d))
	var rel_v := OrbitalMath.to_vec3(OrbitalMath.sub64(vessel.vel_d, dominant_body.vel_d))
	_orbit_info = OrbitalMath.compute_orbit(rel_p, rel_v, dominant_body.mu, dominant_body.radius)

	# Orbit Milestone Check!
	if vessel.state == RocketVessel.VesselState.FLYING and _orbit_info.get("is_orbit", false) \
			and vessel.current_atmo_density < 0.001 and not dominant_body.is_star:
		if not _was_in_orbit:
			_was_in_orbit = true
			if GameState.award_milestone("orbit_" + dominant_body.id, "Achieved %s Orbit" % dominant_body.display_name, 40.0 * dominant_body.science_multiplier):
				SoundManager.play_sfx("science", -5.0)
				_show_toast("ORBIT ACHIEVED around %s! (+%.0f Science)" % [dominant_body.display_name, 40.0 * dominant_body.science_multiplier])
	elif vessel.state == RocketVessel.VesselState.LANDED:
		_was_in_orbit = false

	_sync_world_transforms(false)

	if map_mode:
		map_view.update_map(vessel.pos_d, dominant_body, target_body, _orbit_info)

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_lbl.text = ""

	_hud_accum += delta
	if _hud_accum >= 0.05:
		_hud_accum = 0.0
		_update_hud(rel_p, rel_v)


func _sync_world_transforms(force_patch: bool) -> void:
	vessel.position = OrbitalMath.to_vec3(OrbitalMath.sub64(vessel.pos_d, origin_d))
	vessel.basis = vessel.ship_basis

	var sun_body := solar.get_body("solis")
	var sun_dir := OrbitalMath.to_vec3(OrbitalMath.sub64(sun_body.pos_d, vessel.pos_d)).normalized()
	if sun_dir.length() < 0.1:
		sun_dir = Vector3(1.0, 0.4, 0.3).normalized()
	# Slight elevation tilt so Terra's North Pole Space Center has gorgeous golden sunlight at launch!
	var lit_dir := (sun_dir + Vector3(0.0, 0.48, 0.15)).normalized()
	sun_light.look_at_from_position(vessel.position + lit_dir * 60.0, vessel.position, Vector3.UP)

	# Position all planets relative to Floating Origin
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		var pr: PlanetRenderer = planet_renderers[bid]
		pr.visible = not map_mode
		pr.position = OrbitalMath.to_vec3(OrbitalMath.sub64(b.pos_d, origin_d))
		pr.update_sun_direction(lit_dir)
		if b == dominant_body and not b.is_star:
			var ship_dir := OrbitalMath.to_vec3(OrbitalMath.sub64(vessel.pos_d, b.pos_d)).normalized()
			pr.update_local_patch(ship_dir, vessel.current_altitude_agl)
		elif force_patch:
			pr.update_local_patch(Vector3.UP, 99999.0)

	# Position Blender Launchpad cleanly on Terra's flat Space Center plateau
	if launchpad_node != null:
		var terra := solar.get_body("terra")
		var pad_r: float = terra.get_surface_radius(CelestialBody.LAUNCHPAD_NORMAL)
		var pad_pos_d := OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, pad_r, 0.0))
		var pad_rel := OrbitalMath.to_vec3(OrbitalMath.sub64(pad_pos_d, origin_d))
		launchpad_node.visible = (not map_mode) and pad_rel.length() < 12000.0
		if launchpad_node.visible:
			launchpad_node.position = pad_rel

	# Update planted planetary flags
	for fl in planted_flags:
		var fb: CelestialBody = fl["body"]
		var fn: Vector3 = fl["normal"]
		var fpos_d := OrbitalMath.add64(fb.pos_d, OrbitalMath.v64(fn.x * fb.get_surface_radius(fn), fn.y * fb.get_surface_radius(fn), fn.z * fb.get_surface_radius(fn)))
		var frel := OrbitalMath.to_vec3(OrbitalMath.sub64(fpos_d, origin_d))
		fl["node"].visible = (not map_mode) and frel.length() < 8000.0
		fl["node"].position = frel

	# Update Sky Shader atmospheric scattering & starfield transition
	var rel_dom := OrbitalMath.to_vec3(OrbitalMath.sub64(vessel.pos_d, dominant_body.pos_d))
	var planet_up := rel_dom.normalized() if rel_dom.length() > 1.0 else Vector3.UP
	var atmo_blend: float = 0.0
	if dominant_body.has_atmosphere:
		atmo_blend = clampf(vessel.current_atmo_density / maxf(dominant_body.atmo_density_sl, 0.1), 0.0, 1.0)
		atmo_blend = pow(atmo_blend, 0.58)
		sky_mat.set_shader_parameter("sky_zenith", dominant_body.sky_zenith_color)
		sky_mat.set_shader_parameter("sky_horizon", dominant_body.sky_horizon_color)
	sky_mat.set_shader_parameter("planet_up", planet_up)
	sky_mat.set_shader_parameter("sun_dir", lit_dir)
	sky_mat.set_shader_parameter("atmo_blend", 0.0 if map_mode else atmo_blend)

	# Flight Orbit Camera aligned to local planet horizon (level & cinematic!)
	if not map_mode:
		var cam_up := planet_up if vessel.current_altitude_asl < dominant_body.radius * 0.85 else Vector3.UP
		var ref := Vector3.FORWARD if absf(cam_up.dot(Vector3.FORWARD)) < 0.92 else Vector3.RIGHT
		var cam_east := ref.cross(cam_up).normalized()
		var cam_north := cam_up.cross(cam_east).normalized()
		var horiz_dir := cam_east * sin(cam_yaw) + cam_north * cos(cam_yaw)
		var cam_dir := (horiz_dir * cos(cam_pitch) - cam_up * sin(cam_pitch)).normalized()
		var look_target := vessel.position
		var desired_cam := look_target + cam_dir * cam_dist
		# Keep camera cleanly above planetary hills/crater rims during low-altitude flight & landing!
		if not dominant_body.is_star and vessel.current_altitude_agl < 400.0:
			var dom_rel_pos := OrbitalMath.to_vec3(OrbitalMath.sub64(dominant_body.pos_d, origin_d))
			var cam_from_center := desired_cam - dom_rel_pos
			var cam_r: float = cam_from_center.length()
			if cam_r > 10.0:
				var cam_u := cam_from_center / cam_r
				var min_cam_r: float = dominant_body.get_surface_radius(cam_u) + 2.2
				if cam_r < min_cam_r:
					desired_cam = dom_rel_pos + cam_u * min_cam_r
		# Subtle Liftoff & Max-Q Camera Vibration (feels weighty and aerodynamic!)
		var shake_amp: float = 0.0
		if vessel.state == RocketVessel.VesselState.FLYING and warp_index == 0:
			var t_shake: float = clampf(vessel.active_thrust_kn / 900.0, 0.0, 1.0) * 0.055
			var q_shake: float = clampf(vessel.current_dyn_pressure_kpa / 35.0, 0.0, 1.0) * 0.065
			shake_amp = t_shake + q_shake
		var shake_off := Vector3.ZERO
		if shake_amp > 0.002:
			var tt: float = Time.get_ticks_msec() * 0.045
			shake_off = (cam_east * sin(tt * 1.7) + cam_up * cos(tt * 2.3)) * shake_amp
		flight_camera.position = desired_cam + shake_off
		flight_camera.look_at(look_target, cam_up)


func _update_hud(rel_p: Vector3, rel_v: Vector3) -> void:
	var radial_up := rel_p.normalized() if rel_p.length() > 1.0 else Vector3.UP
	var speed: float = rel_v.length()
	var vspeed: float = rel_v.dot(radial_up)

	# Altimeter formatting
	var asl_s := _fmt_dist(vessel.current_altitude_asl)
	var agl_s := _fmt_dist(maxf(vessel.current_altitude_agl, 0.0))
	alt_lbl.text = "ALT %s  |  RADAR %s" % [asl_s, agl_s]
	vspeed_lbl.text = "V/S %+.1f m/s   |   G-LOAD %.1fG   |   %s" % [
		vspeed, vessel.current_g_force,
		"LANDED" if vessel.state == RocketVessel.VesselState.LANDED else ("CRASHED" if vessel.state == RocketVessel.VesselState.CRASHED else "IN FLIGHT")
	]
	soi_lbl.text = "SOI: %s (g=%.1f)" % [dominant_body.display_name.to_upper(), dominant_body.gravity_surface]
	warp_lbl.text = "WARP %.0fx" % WARP_LEVELS[warp_index]

	var atmo_pct: float = 0.0
	if dominant_body.has_atmosphere:
		atmo_pct = clampf((vessel.current_atmo_density / maxf(dominant_body.atmo_density_sl, 0.1)) * 100.0, 0.0, 100.0)
	atmo_bar.value = atmo_pct

	speed_lbl.text = "%.1f m/s" % speed
	throttle_pct_lbl.text = "THROTTLE: %d%%" % int(round(vessel.throttle * 100.0))
	throttle_bar.value = vessel.throttle * 100.0

	var twr_now: float = vessel.max_available_thrust_kn / maxf(vessel.total_mass * dominant_body.gravity_surface, 0.1)
	var temp_ratio: float = vessel.current_skin_temp_k / maxf(vessel.max_skin_temp_k, 100.0)
	var thermal_tag: String = "  [HOT!]" if temp_ratio >= 0.625 else ""
	vessel_stats_lbl.text = "Mass: %.2ft  |  Delta-V: %.0f m/s\nLiq: %.2f/%.2ft  |  SRB: %.2ft\nThrust: %.0fkN  |  TWR: %.2f\nMach %.2f  |  Q: %.1f kPa  |  %dK%s" % [
		vessel.total_mass, vessel.remaining_dv,
		vessel.total_liquid_fuel, vessel.max_liquid_fuel, vessel.total_solid_fuel,
		vessel.active_thrust_kn, twr_now,
		vessel.current_mach, vessel.current_dyn_pressure_kpa, int(round(vessel.current_skin_temp_k)), thermal_tag
	]

	# Update Navball attitude & vector markers
	var pro_vec := rel_v if speed > 1.5 else Vector3.ZERO
	var tgt_vec: Vector3 = _guidance_info.get("burn_dir", Vector3.ZERO)
	navball.update_navball(vessel.ship_basis, radial_up, pro_vec, tgt_vec)

	# Update Orbital Telemetry panel
	if _orbit_info.get("valid", false) and vessel.state == RocketVessel.VesselState.FLYING:
		var ap_txt := "ESCAPE" if not is_finite(_orbit_info["ap_alt"]) else _fmt_dist(_orbit_info["ap_alt"])
		var pe_txt := _fmt_dist(_orbit_info["pe_alt"])
		var per_txt := "--" if _orbit_info["is_hyperbolic"] else ("%.0fs" % _orbit_info["period"])
		var orb_status := "[color=#55f58c]STABLE ORBIT[/color]" if _orbit_info["is_orbit"] else ("[color=#ff9944]ESCAPE TRAJECTORY[/color]" if _orbit_info["is_hyperbolic"] else "[color=#ffd455]SUBORBITAL[/color]")
		orbit_info_lbl.text = (
			"Status: %s\n" % orb_status
			+ "[color=#52d8ff]Apoapsis (AP):[/color] [b]%s[/b]\n" % ap_txt
			+ "[color=#ffbb44]Periapsis (PE):[/color] [b]%s[/b]\n" % pe_txt
			+ "Eccentricity: [b]%.3f[/b]   |   Period: [b]%s[/b]" % [_orbit_info["ecc"], per_txt]
		)
	else:
		orbit_info_lbl.text = "Status: [color=#78b8ff]Landed on %s[/color]\nScience Total: [b][color=#52f0c8]%.0f pts[/color][/b]\nMilestones: [b]%d[/b]" % [
			dominant_body.display_name, GameState.science_points, GameState.milestones.size()
		]

	if _guidance_info.get("valid", false):
		var d_km: float = float(_guidance_info["dist"]) / 1000.0
		guidance_lbl.text = "%s\nDistance to %s: %.1f km" % [_guidance_info["status"], target_body.display_name, d_km]

	# Instrument button states
	gear_btn.text = ("GEAR: DOWN [G]" if vessel.gear_deployed else "GEAR: UP [G]") if vessel.has_landing_legs else "NO LEGS"
	chute_btn.text = ("CHUTE OPEN!" if vessel.chutes_deployed else "CHUTE [P]") if vessel.has_parachutes else "NO CHUTE"
	flag_btn.disabled = (vessel.state != RocketVessel.VesselState.LANDED)

	_rebuild_stage_stack_hud()


func _rebuild_stage_stack_hud() -> void:
	for c in stage_panel_box.get_children():
		c.queue_free()

	# Show liquid fuel & solid fuel live bars first
	if vessel.max_liquid_fuel > 0.01:
		var lf_row := HBoxContainer.new()
		lf_row.add_child(UITheme.make_label("LIQ", 11, Color(0.96, 0.62, 0.24)))
		var pb := ProgressBar.new()
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.max_value = vessel.max_liquid_fuel
		pb.value = vessel.total_liquid_fuel
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(0, 12)
		UITheme.style_bar(pb, Color(0.96, 0.56, 0.16))
		lf_row.add_child(pb)
		stage_panel_box.add_child(lf_row)

	if vessel.max_solid_fuel > 0.01:
		var sf_row := HBoxContainer.new()
		sf_row.add_child(UITheme.make_label("SRB", 11, Color(0.96, 0.34, 0.24)))
		var pb2 := ProgressBar.new()
		pb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb2.max_value = vessel.max_solid_fuel
		pb2.value = vessel.total_solid_fuel
		pb2.show_percentage = false
		pb2.custom_minimum_size = Vector2(0, 12)
		UITheme.style_bar(pb2, Color(0.94, 0.26, 0.18))
		sf_row.add_child(pb2)
		stage_panel_box.add_child(sf_row)

	# Group attached stageable parts by stage
	var stg_map: Dictionary = {}
	for p in vessel.live_parts:
		if p["decoupled"] or not p["def"].get("stageable", false):
			continue
		var sn: int = int(p["stage"])
		if not stg_map.has(sn):
			stg_map[sn] = []
		stg_map[sn].append(p)

	var keys: Array = stg_map.keys()
	keys.sort()
	for sn in keys:
		var parts_in: Array = stg_map[sn]
		var all_active: bool = true
		var names_count: Dictionary = {}
		for p in parts_in:
			if not p["active"]:
				all_active = false
			var nm: String = p["def"]["short_name"]
			names_count[nm] = int(names_count.get(nm, 0)) + 1
		var desc_arr: Array[String] = []
		for nm in names_count:
			var cnt: int = names_count[nm]
			desc_arr.append("%s%s" % [nm, (" x%d" % cnt) if cnt > 1 else ""])
		var tag := "S%d [%s]: %s" % [sn, "ON" if all_active else "RDY", ", ".join(desc_arr)]
		var col := Color(0.45, 0.95, 0.56) if all_active else Color(0.95, 0.84, 0.45)
		stage_panel_box.add_child(UITheme.make_label(tag, 11, col))


# ---------------------------------------------------------------------------
# Actions, Events, Science & Flag Planting
# ---------------------------------------------------------------------------

func _set_sas_mode(mode: RocketVessel.SASMode) -> void:
	SoundManager.play_sfx("click", -9.0)
	if mode == RocketVessel.SASMode.OFF:
		vessel.sas_enabled = false
		vessel.sas_mode = RocketVessel.SASMode.OFF
	else:
		vessel.sas_enabled = true
		vessel.sas_mode = mode
	_refresh_sas_buttons()


func _refresh_sas_buttons() -> void:
	for m in sas_buttons:
		var b: Button = sas_buttons[m]
		var is_cur: bool = (not vessel.sas_enabled and m == RocketVessel.SASMode.OFF) or (vessel.sas_enabled and vessel.sas_mode == m)
		if is_cur:
			var col := Color(0.14, 0.54, 0.28) if m != RocketVessel.SASMode.OFF else Color(0.45, 0.16, 0.16)
			UITheme.style_button(b, col, Color(0.50, 0.96, 0.65))
		else:
			UITheme.style_button(b, Color(0.08, 0.13, 0.20), Color(0.24, 0.38, 0.56))


func _select_target_body(bid: String) -> void:
	SoundManager.play_sfx("click", -8.0)
	target_body = solar.get_body(bid)
	GameState.target_body_id = bid
	_refresh_target_buttons()
	_show_toast("Target locked: %s! Follow the magenta TGT diamond on your Navball or Map [M]." % target_body.display_name)


func _refresh_target_buttons() -> void:
	for bid in target_buttons:
		var b: Button = target_buttons[bid]
		if target_body != null and bid == target_body.id:
			UITheme.style_button(b, Color(0.48, 0.14, 0.42), Color(1.0, 0.45, 0.92))
		else:
			UITheme.style_button(b, Color(0.09, 0.14, 0.22), Color(0.24, 0.38, 0.56))


func _toggle_map_view() -> void:
	SoundManager.play_sfx("click", -8.0)
	map_mode = not map_mode
	map_view.set_active(map_mode)
	map_focus_bar.visible = map_mode
	if map_mode:
		map_view.focus_body(dominant_body.id if dominant_body.id != "solis" else "solis")
		map_btn.text = "EXIT MAP [M]"
	else:
		flight_camera.make_current()
		map_btn.text = "SOLAR MAP [M]"


func _change_warp(dir: int) -> void:
	var next_i := clampi(warp_index + dir, 0, WARP_LEVELS.size() - 1)
	if next_i > 0:
		if vessel.state != RocketVessel.VesselState.FLYING:
			_show_toast("Launch into space first to use Time Warp!")
			return
		if vessel.current_atmo_density > 0.004 or vessel.current_altitude_agl < 950.0:
			_show_toast("Cannot Time Warp inside atmosphere or below 950m!")
			return
		if vessel.throttle > 0.01:
			vessel.throttle = 0.0
	warp_index = next_i
	SoundManager.play_sfx("click", -10.0, 1.0 + float(warp_index) * 0.08)


func _force_realtime_warp() -> void:
	if warp_index != 0:
		warp_index = 0


func _run_solar_and_science() -> void:
	if vessel.has_solar_panels:
		vessel.toggle_solar()
	var zone := "surface" if vessel.state == RocketVessel.VesselState.LANDED else ("low_space" if vessel.current_altitude_asl < dominant_body.radius else "high_space")
	var scan_key := "%s_%s" % [dominant_body.id, zone]
	var base_pts: float = 35.0 if zone == "surface" else 20.0
	var dish_mult: float = 1.6 if vessel.has_science_dish else 1.0
	var reward: float = round(base_pts * dominant_body.science_multiplier * dish_mult)
	var earned := GameState.record_science_scan(scan_key, reward)
	SoundManager.play_sfx("science", -5.0)
	if earned > 0.0:
		_show_toast("Science Scan Complete (%s %s): +%.0f Science!%s" % [
			dominant_body.display_name, zone.replace("_", " ").capitalize(), earned,
			" (Communotron Bonus!)" if vessel.has_science_dish else ""
		])
	else:
		_show_toast("Telemetry already transmitted from %s %s. Explore another world for new Science!" % [
			dominant_body.display_name, zone.replace("_", " ")
		])


func _plant_flag() -> void:
	if vessel.state != RocketVessel.VesselState.LANDED or vessel.landed_body == null:
		return
	var b := vessel.landed_body
	# Offset slightly beside the rocket on the planetary surface
	var up := vessel.landed_local_dir.normalized()
	var side := vessel.ship_basis.x.normalized()
	var flag_dir := (up + side * (2.6 / maxf(b.radius, 500.0))).normalized()

	var holder := Node3D.new()
	holder.name = "PlantedFlag_" + b.id
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.035; pm.bottom_radius = 0.04; pm.height = 2.4
	pole.mesh = pm
	pole.position.y = 1.2
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.85, 0.88, 0.92)
	pmat.metallic = 0.85
	pole.material_override = pmat
	holder.add_child(pole)

	var banner := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.15, 0.65, 0.03)
	banner.mesh = bm
	banner.position = Vector3(0.58, 2.02, 0.0)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.12, 0.56, 0.92)
	bmat.emission_enabled = true
	bmat.emission = Color(0.18, 0.65, 1.0)
	bmat.emission_energy_multiplier = 0.45
	banner.material_override = bmat
	holder.add_child(banner)

	# Orient flag upright along surface normal
	var fx := up.cross(Vector3.FORWARD)
	if fx.length() < 0.05:
		fx = up.cross(Vector3.RIGHT)
	fx = fx.normalized()
	var fz := fx.cross(up).normalized()
	holder.basis = Basis(fx, up, fz)
	add_child(holder)

	planted_flags.append({"node": holder, "body": b, "normal": flag_dir})
	SoundManager.play_sfx("landed", -6.0, 1.15)
	_show_toast("Flag planted on %s! Humanity's footprint on a new world!" % b.display_name)


func _on_stage_fired(_stg: int, summary: String) -> void:
	_show_toast(summary)
	_rebuild_stage_stack_hud()


func _on_landed_safely(body: CelestialBody, impact_speed: float) -> void:
	var reward: float = round(80.0 * body.science_multiplier)
	var first_time: bool = GameState.award_milestone("land_" + body.id, "Landed on %s" % body.display_name, reward)
	modal_title.text = "SAFE LANDING ON %s!" % body.display_name.to_upper()
	modal_title.add_theme_color_override("font_color", Color(0.42, 1.0, 0.62))
	modal_flag_btn.visible = true
	modal_continue_btn.visible = true
	modal_body.text = (
		"Touchdown Speed: [b]%.2f m/s[/b]\n" % impact_speed
		+ "World: [b]%s[/b] (%s)\n" % [body.display_name, body.subtitle]
		+ "Surface Gravity: [b]%.2f m/s²[/b]\n" % body.gravity_surface
		+ "Remaining Delta-V: [b]%.0f m/s[/b]\n\n" % vessel.remaining_dv
		+ ("[color=#52f5c4][b]NEW MILESTONE UNLOCKED! +%.0f Science Points![/b][/color]" % reward if first_time else "Welcome back to %s! You can Plant a Flag, Scan, or Take Off again!" % body.display_name)
	)
	modal_overlay.visible = true


func _on_vessel_crashed(body: CelestialBody, impact_speed: float) -> void:
	modal_title.text = "VEHICLE DESTROYED ON %s" % body.display_name.to_upper()
	modal_title.add_theme_color_override("font_color", Color(1.0, 0.36, 0.32))
	modal_flag_btn.visible = false
	modal_continue_btn.visible = false
	modal_body.text = (
		"Impact Velocity: [b][color=#ff6655]%.1f m/s[/color][/b] (Too fast!)\n\n" % impact_speed
		+ "Tips for safe planetary landing:\n"
		+ "• Deploy [b]Landing Legs [G][/b] before touchdown (absorbs up to 11.5 m/s).\n"
		+ "• Deploy [b]Parachute [P][/b] in Terra, Ares, or Veridia atmospheres.\n"
		+ "• Enable [b]RETROGRADE[/b] or [b]AUTO-LAND[/b] on the SAS panel to brake softly!"
	)
	modal_overlay.visible = true


func _show_toast(msg: String) -> void:
	if toast_lbl != null:
		toast_lbl.text = msg
		_toast_timer = 6.0


func _fmt_dist(m: float) -> String:
	var am := absf(m)
	if am >= 1000000.0:
		return "%.2f Mm" % (m / 1000000.0)
	elif am >= 10000.0:
		return "%.1f km" % (m / 1000.0)
	elif am >= 1000.0:
		return "%.2f km" % (m / 1000.0)
	return "%.0f m" % m
