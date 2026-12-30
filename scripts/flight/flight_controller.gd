extends Node3D

## Complete KSP-Inspired 3D Spaceflight & Interplanetary Exploration Controller.
## Manages:
##   - 8-Body Solar System (Solis, Veridia, Terra, Luna, Ares, Cryon, Nehal, Laiba) with Floating Origin
##   - Blender Launchpad on Terra + High-Res Local Landing Patches on every planet
##   - RocketVessel 6-DOF physics, SAS autopilot, staging, parachute & landing legs
##   - 3D Interactive Solar System Map View [M] with Keplerian Orbit & Target Guidance
##   - Full KSP HUD: Navball, Altimeter, Throttle, Staging Stack, Time Warp, Science & Flag Planting!

const Hud := preload("res://scripts/ui/hud_widgets.gd")
const KSPPhysics := preload("res://scripts/flight/ksp_physics.gd")
const WaterFXScript := preload("res://scripts/fx/water_fx.gd")
const FlightPAWScript := preload("res://scripts/ui/flight_paw.gd")
const MapOverlayScript := preload("res://scripts/ui/map_overlay.gd")
const LAUNCHPAD_GLB: String = "res://assets/models/env/env_launchpad.glb"
const WARP_LEVELS: Array[float] = [1.0, 10.0, 100.0, 1000.0, 50000.0]

var solar: SolarSystem
var planet_renderers: Dictionary = {} # body_id -> PlanetRenderer
var vessel: RocketVessel
var launchpad_node: Node3D
var launch_tower: LaunchTowerController
var fx_world_root: Node3D
var water_fx: Node3D
var debris_root: Node3D
var map_view: MapView
var map_overlay: CanvasLayer
var maneuver_planner: CanvasLayer
var _belt_field: MultiMeshInstance3D
var _belt_field_kind: String = ""

# Floating origin 64-bit reference
var origin_d: PackedFloat64Array = OrbitalMath.v64(0.0, 0.0, 0.0)
var dominant_body: CelestialBody
var target_body: CelestialBody

# Environment & Lighting
var sun_light: DirectionalLight3D
var planetshine_light: DirectionalLight3D
var sky_mat: ShaderMaterial
var space_panorama_tex: Texture2D
var world_env: WorldEnvironment

# Flight Camera (Heroic low-angle Saturn-V megascale pad framing: colossal 27m rocket + full forecourt target box!)
var flight_camera: Camera3D
var cam_yaw: float = 3.10
var cam_pitch: float = 0.135
var cam_dist: float = 37.5
# Dynamic Time-of-Day & Atmospheric Pad Lighting Engine:
#   0=Golden-Hour Sunset, 1=Blue-Hour Dusk, 2=Midnight Launch, 3=Back-Lit Sunrise, 4=Live Dynamic Solar Cycle!
#   [L] cycles presets smoothly (1.4s cinematic blend); hold [K] anytime to scrub the living sun live across the sky!
var _pad_lighting_mode: int = 0
var _solar_phase: float = 0.72       # 0.0=Midnight, 0.28=Back-Lit Sunrise, 0.50=High Noon, 0.72=Golden Sunset, 0.758=Blue-Hour Dusk
var _solar_phase_target: float = 0.72
var _pad_light_boost: float = 0.65
var _pad_use_spot_shadows: bool = false
var _pad_look_lift: float = 1.6
var _sky_cache_sun: Vector3 = Vector3.ZERO
var _sky_cache_up: Vector3 = Vector3.ZERO
var _sky_cache_zen: Color = Color.BLACK
var _sky_cache_hor: Color = Color.BLACK
var _sky_cache_params: Vector4 = Vector4(-1.0, -1.0, -1.0, -1.0) # atmo, clouds, sunset_glow, sky_brightness
var _sky_cache_dim: float = -1.0
var _cam_orbiting: bool = false
var _rmb_down_pos: Vector2 = Vector2.ZERO
var _rmb_dragged: bool = false
var _vel_mode_orbit: bool = false
var _vel_mode_manual: bool = false
var _stage_cooldown: float = 0.0
var cinematic_camera_active: bool = false
var hide_worlds_for_transit: bool = false

# Simulation & Warp
var sim_time: float = 0.0
var warp_index: int = 0
var map_mode: bool = false
var planted_flags: Array[Dictionary] = [] # { node, body, normal }
var _orbit_info: Dictionary = {}
var _guidance_info: Dictionary = {}

# HUD Nodes
var ui_root: Control
var top_status_box: VBoxContainer
var top_left_warp_panel: PanelContainer
var navball_cluster: Control
var toroid_arch: Hud.ToroidArch
var navball_hide_btn: Hud.ArrowTab
var navball_show_btn: Hud.ArrowTab
var speed_ruler: Hud.Ruler
var stage_panel: PanelContainer
var hud_eye_btn: Hud.EyeButton
var menu_btn: Button
var menu_drawer: PanelContainer
var menu_filters_box: VBoxContainer
var menu_focus_lbl: Label
var menu_filter_btns: Dictionary = {}
var _menu_open: bool = false
var _menu_filters_expanded: bool = false
var _menu_tween: Tween = null
var _navball_collapsed: bool = false
var _hud_hidden: bool = false
var navball: NavballControl
var vs_arc: Control
var speed_box: Hud.Readout
var alt_box_r: Hud.Readout
var warp_bar: Hud.WarpBar
var mission_lbl: Label
var g_meter: Hud.GMeter
var g_panel: PanelContainer
var stage_title_lbl: Label
var detail_lbl: Label
var ec_blocks: Array = []  # liquid and solid fuel block bars
var sas_round: Button
var go_btn: Button
var _launch_time := -1.0
var alt_lbl: Label
var vspeed_lbl: Label
var soi_lbl: Label
var atmo_arc: Hud.Arc
var warp_lbl: Label
var speed_lbl: Label
var speed_mode_btn: Button
var throttle_arc: Hud.Arc
var throttle_pct_lbl: Label
var vessel_stats_lbl: Label
var orbit_info_lbl: RichTextLabel
var guidance_lbl: Label
var stage_panel_box: VBoxContainer
var liquid_bar: ProgressBar
var solid_bar: ProgressBar
var orbit_box: PanelContainer
var _stage_key: String = ""
var sas_buttons: Dictionary = {}
var target_buttons: Dictionary = {}
var map_focus_bar: PanelContainer
var map_btn: Button
var map_filters_btn: Button
var map_info_btn: Button
var _burn_panels: Array[Control] = [] # navball, autopilot, staging: on the chart only in flight
var rcs_btn: Button
var gear_btn: Button
var comm_btn: Button
var chute_btn: Button
var solar_btn: Button
var flag_btn: Button
var flight_paw: PanelContainer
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

	var hyper := preload("res://scripts/hyper/hyper_jump.gd").new()
	add_child(hyper)
	hyper.setup(self)

	maneuver_planner = preload("res://scripts/flight/maneuver_planner.gd").new()
	add_child(maneuver_planner)
	maneuver_planner.setup(self)

	map_overlay = MapOverlayScript.new()
	add_child(map_overlay)
	map_overlay.setup(self, map_view, maneuver_planner)
	_setup_local_belt_field()

	_sync_world_transforms(true)
	_show_toast("On Terra Launchpad! [SPACE] Launch · Right-Click any rocket part to tweak/toggle · [C] Antennas · [L] Lighting.")


# the first picture in assets/textures/sky, whatever its file name
func _space_picture() -> Texture2D:
	var dir := "res://assets/textures/sky/"
	for f in ResourceLoader.list_directory(dir):
		if f.get_extension().to_lower() in ["jpg", "jpeg", "png", "webp"]:
			return load(dir + f)
	return null


func _setup_lighting_and_sky() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://assets/shaders/starfield_sky.gdshader")
	var panorama := _space_picture()
	space_panorama_tex = panorama
	if panorama:
		sky_mat.set_shader_parameter("space_map", panorama)
		sky_mat.set_shader_parameter("has_space_map", true)
	sky_mat.set_shader_parameter("space_turn", Basis.IDENTITY)
	sky_mat.set_shader_parameter("space_tint", Vector3.ONE)
	sky.sky_material = sky_mat
	# Fast 64x64 incremental sky radiance cubemap (real sky PBR reflections with ZERO per-frame cubemap stalls!)
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.sky = sky
	# Hangar-grade high-contrast dynamic PBR reflections & sculpted directional shadows!
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.08, 0.16, 0.36)
	env.ambient_light_sky_contribution = 0.38
	env.ambient_light_energy = 0.15
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.96
	env.tonemap_white = 6.8

	# Depth-based coastal golden-hour atmospheric aerial haze (auto-disables smoothly as rocket climbs to space!)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 42.0
	env.fog_depth_end = 950.0
	env.fog_depth_curve = 1.35
	env.fog_density = 0.36
	env.fog_light_color = Color(0.46, 0.30, 0.22)
	env.fog_sky_affect = 0.0

	var preset: int = GameState.quality_preset_index
	env.glow_enabled = preset > 0
	# Crisp 1.38 HDR bloom threshold: ONLY emissive stadium LEDs, red strobes, flame pit & plumes bloom (zero white-hull clipping!)
	env.glow_hdr_threshold = 1.38
	env.glow_hdr_scale = 1.55
	env.glow_intensity = 0.46
	env.glow_strength = 0.88
	env.glow_bloom = 0.07
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.set_glow_level(1, 0.36)
	env.set_glow_level(2, 0.74)
	env.set_glow_level(3, 0.80)
	env.set_glow_level(4, 0.45)
	env.set_glow_level(5, 0.20)

	env.adjustment_enabled = true
	env.adjustment_contrast = 1.18
	env.adjustment_saturation = 1.12

	if preset >= 2:
		env.ssao_enabled = true
		env.ssao_radius = 0.90
		env.ssao_intensity = 1.35

	world_env.environment = env
	add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.name = "SolisDirectionalLight"
	sun_light.light_color = Color(1.0, 0.76, 0.48)
	sun_light.light_energy = 3.05
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun_light.directional_shadow_max_distance = 160.0
	sun_light.shadow_bias = 0.03
	sun_light.shadow_normal_bias = 1.15
	sun_light.shadow_blur = 1.15
	add_child(sun_light)

	# Shadowless planetary albedo bounce light (casts soft Earthshine/Moonshine onto rocket shadow side!)
	planetshine_light = DirectionalLight3D.new()
	planetshine_light.name = "PlanetshineBounceLight"
	planetshine_light.light_color = Color(0.32, 0.62, 1.0)
	planetshine_light.light_energy = 0.0
	planetshine_light.shadow_enabled = false
	add_child(planetshine_light)

	GameState.apply_render_scale(get_viewport(), preset)
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096, 4096][preset], true)


func _setup_world_nodes() -> void:
	fx_world_root = Node3D.new()
	fx_world_root.name = "FXWorldRoot"
	add_child(fx_world_root)

	water_fx = WaterFXScript.new()
	fx_world_root.add_child(water_fx)
	water_fx.setup()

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
			launchpad_node.add_child(SpaceCenter.build(solar.get_body("terra")))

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

	if launchpad_node != null:
		launch_tower = LaunchTowerController.new()
		launch_tower.name = "LaunchTowerController"
		launchpad_node.add_child(launch_tower)
		launch_tower.setup(launchpad_node, vessel)

	origin_d = vessel.pos_d.duplicate()

	vessel.stage_fired.connect(_on_stage_fired)
	vessel.landed_safely.connect(_on_landed_safely)
	vessel.vessel_crashed.connect(_on_vessel_crashed)
	vessel.status_message.connect(_show_toast)
	vessel.ocean_splashed.connect(func(wpos: Vector3, rup: Vector3, spd: float, hrad: float):
		if water_fx != null:
			water_fx.trigger_splashdown(wpos, rup, spd, hrad)
	)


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
	layer.layer = 2
	add_child(layer)

	ui_root = Control.new()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui_root)
	_hud_top()
	_hud_cluster()
	_hud_stages()
	_hud_menu()
	_hud_map_bar()
	_hud_messages()

	flight_paw = FlightPAWScript.new()
	ui_root.add_child(flight_paw)
	flight_paw.setup(vessel, debris_root, func(): return origin_d)
	flight_paw.science_scan_requested.connect(_run_solar_and_science)

	_refresh_sas_buttons()
	_refresh_target_buttons()
	_rebuild_stage_stack_hud()
	_apply_hud_visibility()


## Puts `node` at a screen anchor (0..1) with a pixel offset; it grows away from that edge.
func _place(node: Control, ax: float, ay: float, off: Vector2) -> void:
	node.anchor_left = ax
	node.anchor_right = ax
	node.anchor_top = ay
	node.anchor_bottom = ay
	node.offset_left = off.x
	node.offset_right = off.x
	node.offset_top = off.y
	node.offset_bottom = off.y
	node.grow_horizontal = Control.GROW_DIRECTION_END if ax < 0.25 else (Control.GROW_DIRECTION_BEGIN if ax > 0.75 else Control.GROW_DIRECTION_BOTH)
	node.grow_vertical = Control.GROW_DIRECTION_END if ay < 0.25 else (Control.GROW_DIRECTION_BEGIN if ay > 0.75 else Control.GROW_DIRECTION_BOTH)
	ui_root.add_child(node)


func _vbox(parent: Control, gap: int = 2) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	parent.add_child(v)
	return v


func _hbox(parent: Control, gap: int = 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	parent.add_child(h)
	return h


# a panel pinned to a screen anchor
func _panel(off: Vector2, ax: float, ay: float, pad_h := 14, pad_v := 8) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Hud.box(pad_h, pad_v))
	_place(panel, ax, ay, off)
	return panel


func _text(parent: Control, value: String, size: int, col: Color, strong := false) -> Label:
	var l := UITheme.make_label(value, size, col)
	if strong:
		l.add_theme_font_override("font", Hud.bold())
	parent.add_child(l)
	return l


func _hud_top() -> void:
	# where we are, and the destination just under it (Flight View only — hidden cleanly in Map View!)
	top_status_box = VBoxContainer.new()
	top_status_box.add_theme_constant_override("separation", 2)
	top_status_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(top_status_box, 0.5, 0.0, Vector2(0, 10))

	var title := PanelContainer.new()
	title.add_theme_stylebox_override("panel", Hud.box(22, 6))
	title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top_status_box.add_child(title)
	soi_lbl = _text(title, "TERRA  •  LANDED", 15, Hud.TEXT, true)

	orbit_box = PanelContainer.new()
	orbit_box.add_theme_stylebox_override("panel", Hud.box(12, 3, 8))
	orbit_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top_status_box.add_child(orbit_box)
	guidance_lbl = _text(orbit_box, "", 11, Hud.DIM)


func _hud_cluster() -> void:
	# Bottom-left Navball cluster with curved Toroid SAS Arch directly above + 3 o'clock independent hide arrow!
	navball_cluster = Control.new()
	navball_cluster.custom_minimum_size = Vector2(366, 336)
	navball_cluster.size = Vector2(366, 336)
	navball_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(navball_cluster, 0.0, 1.0, Vector2(8, -6))

	var c := Vector2(174.0, 198.0)

	# Concentric curved Toroid Arch directly above the Navball housing the 8 round SAS controls
	toroid_arch = Hud.ToroidArch.new()
	toroid_arch.center_pt = c
	toroid_arch.radius = 166.0
	toroid_arch.thickness = 42.0
	toroid_arch.from_deg = -148.0
	toroid_arch.to_deg = -32.0
	toroid_arch.position = Vector2.ZERO
	toroid_arch.size = Vector2(366, 336)
	navball_cluster.add_child(toroid_arch)

	navball = NavballControl.new()
	navball_cluster.add_child(navball)
	navball.position = c - Vector2(126.0, 126.0)
	navball.size = Vector2(252.0, 252.0)

	var arcs := []
	for spec in [[146.0, 214.0, Hud.CYAN], [35.0, 5.0, Hud.DIM], [-5.0, -35.0, Hud.GREEN]]:
		var arc := Hud.Arc.new()
		arc.from_deg = spec[0]
		arc.to_deg = spec[1]
		arc.color = spec[2]
		arc.radius = 138.0
		arc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		arc.position = c - Vector2(150.0, 150.0)
		arc.size = Vector2(300.0, 300.0)
		navball_cluster.add_child(arc)
		arcs.append(arc)
	throttle_arc = arcs[0]
	atmo_arc = arcs[1]
	vs_arc = arcs[2]
	throttle_arc.draggable = true
	throttle_arc.mouse_filter = Control.MOUSE_FILTER_STOP
	throttle_arc.picked.connect(func(v: float):
		vessel.throttle = v
		if v > 0.0:
			_force_realtime_warp())

	for tag in [["THR", c + Vector2(-168.0, -64.0), Hud.DIM], ["V/S", c + Vector2(142.0, -76.0), Hud.DIM], ["ATM", c + Vector2(142.0, 62.0), Hud.DIM]]:
		var tag_l := _text(navball_cluster, tag[0], 10, tag[2], true)
		tag_l.position = tag[1]
		tag_l.add_theme_constant_override("outline_size", 5)
		tag_l.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.07))
	throttle_pct_lbl = _text(navball_cluster, "0%", 13, Hud.CYAN, true)
	throttle_pct_lbl.position = c + Vector2(-164.0, 88.0)
	throttle_pct_lbl.add_theme_constant_override("outline_size", 6)
	throttle_pct_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.07))

	# 8 round SAS controls arranged cleanly along the curved Toroid Arch above the Navball!
	var sas_g := Hud.Glyph.new()
	sas_g.kind = "sas"
	sas_g.tint = Hud.GREEN
	sas_g.size = Vector2(32, 32)
	sas_g.tooltip_text = "Toggle SAS Autopilot [T]"
	sas_g.pressed.connect(func(): _set_sas_mode(RocketVessel.SASMode.OFF if vessel.sas_enabled else RocketVessel.SASMode.STAB))
	sas_round = sas_g

	var arch_btns: Array[Control] = [sas_round]
	var defs := [
		[RocketVessel.SASMode.STAB, "stab", Hud.GREEN, "Hold attitude"],
		[RocketVessel.SASMode.PROGRADE, "pro", Color(0.62, 1.0, 0.30), "Prograde"],
		[RocketVessel.SASMode.RETROGRADE, "ret", Color(0.95, 0.95, 0.30), "Retrograde"],
		[RocketVessel.SASMode.RADIAL_OUT, "rad", Hud.CYAN, "Point up"],
		[RocketVessel.SASMode.TARGET, "tgt", Color(1.0, 0.45, 0.90), "Transfer burn to target"],
		[RocketVessel.SASMode.AUTO_LAND, "land", Hud.AMBER, "Auto land"],
		[RocketVessel.SASMode.OFF, "off", Hud.RED, "Autopilot off [T]"],
	]
	for d in defs:
		var g := Hud.Glyph.new()
		g.kind = d[1]
		g.tint = d[2]
		g.tooltip_text = d[3]
		g.size = Vector2(32, 32)
		g.pressed.connect(_set_sas_mode.bind(d[0]))
		sas_buttons[d[0]] = g
		arch_btns.append(g)

	var n_arch := arch_btns.size()
	for idx in range(n_arch):
		var btn: Control = arch_btns[idx]
		var ang_deg := lerpf(-141.0, -39.0, float(idx) / float(n_arch - 1))
		var pt := c + Vector2.from_angle(deg_to_rad(ang_deg)) * toroid_arch.radius
		btn.position = pt - Vector2(16.0, 16.0)
		navball_cluster.add_child(btn)

	# Crisp chevron arrow right in the 3 o'clock notch between V/S and ATM arcs to collapse Navball independently!
	navball_hide_btn = Hud.ArrowTab.new()
	navball_hide_btn.point_right = false
	navball_hide_btn.size = Vector2(22, 26)
	navball_hide_btn.position = c + Vector2(130.0, -13.0)
	navball_hide_btn.tooltip_text = "Hide Navball & SAS"
	navball_hide_btn.pressed.connect(func(): _set_navball_collapsed(true))
	navball_cluster.add_child(navball_hide_btn)

	# Small unobtrusive restore arrow tucked at bottom-left edge when Navball is collapsed
	navball_show_btn = Hud.ArrowTab.new()
	navball_show_btn.point_right = true
	navball_show_btn.custom_minimum_size = Vector2(24, 38)
	navball_show_btn.tooltip_text = "Show Navball & SAS"
	navball_show_btn.visible = false
	navball_show_btn.pressed.connect(func(): _set_navball_collapsed(false))
	_place(navball_show_btn, 0.0, 1.0, Vector2(8, -14))

	# Speed and altitude tabs on a ruler at the left edge (Flight View only!)
	speed_ruler = Hud.Ruler.new()
	speed_ruler.custom_minimum_size = Vector2(26, 232)
	_place(speed_ruler, 0.0, 0.38, Vector2(16, 0))
	speed_box = Hud.Readout.new()
	speed_box.tint = Hud.CYAN
	speed_box.custom_minimum_size = Vector2(150, 58)
	speed_box.mouse_filter = Control.MOUSE_FILTER_STOP
	speed_box.tooltip_text = "Click: surface or orbit speed"
	speed_box.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_vel_mode_manual = true
			_vel_mode_orbit = not _vel_mode_orbit)
	_place(speed_box, 0.0, 0.38, Vector2(42, -52))
	alt_box_r = Hud.Readout.new()
	alt_box_r.tint = Hud.AMBER
	alt_box_r.custom_minimum_size = Vector2(150, 58)
	alt_box_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(alt_box_r, 0.0, 0.38, Vector2(42, 52))

	# Top-left compact bar: Mission Time + 5-button functional Time Warp + compact Orbit telemetry!
	top_left_warp_panel = _panel(Vector2(12, 10), 0.0, 0.0, 10, 6)
	var tl_vb := _vbox(top_left_warp_panel, 3)
	var tl_row := _hbox(tl_vb, 8)
	mission_lbl = _text(tl_row, "MET 00:00:00", 13, Hud.TEXT, true)
	mission_lbl.custom_minimum_size = Vector2(92, 0)
	mission_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	warp_bar = Hud.WarpBar.new()
	warp_bar.count = WARP_LEVELS.size()
	warp_bar.tooltip_text = "Time Warp [, / .] — Click to change speed"
	for w in WARP_LEVELS:
		warp_bar.labels.append("%dx" % int(w) if w < 1000.0 else "%sk" % str(w / 1000.0).trim_suffix(".0"))
	warp_bar.picked.connect(func(i: int): _change_warp(i - warp_index))
	tl_row.add_child(warp_bar)

	orbit_info_lbl = RichTextLabel.new()
	orbit_info_lbl.bbcode_enabled = true
	orbit_info_lbl.fit_content = true
	orbit_info_lbl.scroll_active = false
	orbit_info_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	orbit_info_lbl.custom_minimum_size = Vector2(292, 16)
	orbit_info_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orbit_info_lbl.add_theme_font_size_override("normal_font_size", 11)
	tl_vb.add_child(orbit_info_lbl)


func _hud_stages() -> void:
	# Compact bottom-right stage & fuel card (slim footprint, crisp telemetry!)
	stage_panel = _panel(Vector2(-10, -10), 1.0, 1.0, 10, 7)
	stage_panel.custom_minimum_size = Vector2(214, 0)
	_burn_panels.append(stage_panel)
	var v := _vbox(stage_panel, 4)
	v.custom_minimum_size = Vector2(194, 0)

	var head := _hbox(v, 6)
	stage_title_lbl = _text(head, "STAGE", 13, Hud.TEXT, true)
	stage_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vessel_stats_lbl = _text(head, "", 12, Hud.CYAN, true)

	stage_panel_box = VBoxContainer.new()
	stage_panel_box.add_theme_constant_override("separation", 1)
	v.add_child(stage_panel_box)

	liquid_bar = _fuel_bar(v, "LIQUID", Hud.CYAN)
	solid_bar = _fuel_bar(v, "SOLID", Hud.AMBER)
	detail_lbl = _text(v, "", 10, Hud.DIM)
	detail_lbl.custom_minimum_size = Vector2(194, 0)
	detail_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	go_btn = Hud.chip("STAGE  [SPACE]", Hud.TEXT, 12)
	go_btn.custom_minimum_size = Vector2(0, 28)
	for st in [["normal", Color(0.06, 0.26, 0.34, 0.96)], ["hover", Color(0.08, 0.36, 0.47, 1.0)], ["pressed", Color(0.05, 0.19, 0.25, 1.0)]]:
		var face := Hud.box(8, 2, 7, st[1])
		face.border_color = Hud.CYAN
		go_btn.add_theme_stylebox_override(st[0], face)
	go_btn.pressed.connect(_try_fire_stage)
	v.add_child(go_btn)


# The ProgressBar holds the numbers; the slim bar draws them
func _fuel_bar(parent: Control, caption: String, col: Color) -> ProgressBar:
	var group := _vbox(parent, 2)
	var head := _hbox(group, 4)
	var name_l := _text(head, caption, 10, Hud.DIM)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var amount := _text(head, "", 10, Hud.TEXT)
	var pb := ProgressBar.new()
	pb.visible = false
	group.add_child(pb)
	var blocks := Hud.Blocks.new()
	blocks.custom_minimum_size = Vector2(194, 4)
	blocks.color = col
	group.add_child(blocks)
	pb.step = 0.01
	pb.value_changed.connect(func(v: float):
		blocks.set_value(v / maxf(pb.max_value, 0.01))
		amount.text = "%.1f/%.1ft" % [v, pb.max_value])
	return pb


func _hud_menu() -> void:
	# Top-right: Flight vessel controls (hidden in Map View) + Vector Eye clean-HUD toggle + Slide-down MENU!
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(col, 1.0, 0.0, Vector2(-12, 10))

	var head := _hbox(col, 6)
	head.alignment = BoxContainer.ALIGNMENT_END
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gp := PanelContainer.new()
	gp.add_theme_stylebox_override("panel", Hud.box(8, 2, 8))
	head.add_child(gp)
	g_meter = Hud.GMeter.new()
	gp.add_child(g_meter)
	g_panel = gp
	gp.visible = false
	rcs_btn = Hud.chip("RCS", Hud.CYAN)
	rcs_btn.tooltip_text = "RCS Thrusters [R] (WASDQE attitude + H/B/Arrows translate)"
	rcs_btn.pressed.connect(func(): vessel.toggle_rcs())
	gear_btn = Hud.chip("GEAR")
	gear_btn.tooltip_text = "Landing gear [G]"
	gear_btn.pressed.connect(func(): vessel.toggle_gear())
	comm_btn = Hud.chip("ANT", Hud.CYAN)
	comm_btn.tooltip_text = "Fold / Unfold Antennas & CommNet [C] (fold before high-Q atmosphere!)"
	comm_btn.pressed.connect(func(): vessel.toggle_antennas())
	chute_btn = Hud.chip("CHUTE")
	chute_btn.tooltip_text = "Arm / Deploy 2-stage Parachutes [P] (drogue -> full @ 750m)"
	chute_btn.pressed.connect(func(): vessel.deploy_parachutes())
	solar_btn = Hud.chip("SCAN")
	solar_btn.tooltip_text = "Science and solar panels [U]"
	solar_btn.pressed.connect(_run_solar_and_science)
	flag_btn = Hud.chip("FLAG")
	flag_btn.disabled = true
	flag_btn.pressed.connect(_plant_flag)
	for b in [rcs_btn, gear_btn, comm_btn, chute_btn, solar_btn, flag_btn]:
		b.custom_minimum_size = Vector2(58, 32)
		head.add_child(b)

	# Crisp custom vector Eye icon right beside MENU to hide/show ALL HUD data on screen!
	hud_eye_btn = Hud.EyeButton.new()
	hud_eye_btn.tooltip_text = "Hide / Show All HUD Data [F2]"
	hud_eye_btn.pressed.connect(_toggle_clean_hud)
	head.add_child(hud_eye_btn)

	menu_btn = Hud.chip("MENU", Hud.TEXT, 12)
	menu_btn.custom_minimum_size = Vector2(64, 32)
	menu_btn.tooltip_text = "Open Navigation, Map Tools & Mission Menu"
	menu_btn.pressed.connect(func(): _set_menu_open(not _menu_open))
	head.add_child(menu_btn)

	# Slide-down MENU drawer holding Map/Back, Maneuver Node, Planet Info, Map Filters, Destinations & Revert/VAB!
	menu_drawer = PanelContainer.new()
	menu_drawer.add_theme_stylebox_override("panel", Hud.box(12, 10, 10, Color(0.045, 0.072, 0.118, 0.94)))
	menu_drawer.visible = false
	menu_drawer.clip_contents = true
	menu_drawer.size_flags_horizontal = Control.SIZE_SHRINK_END
	col.add_child(menu_drawer)

	var mv := _vbox(menu_drawer, 7)
	mv.custom_minimum_size = Vector2(246, 0)

	_text(mv, "NAVIGATION & MAP TOOLS", 10, Hud.DIM, true)
	var tool_grid := GridContainer.new()
	tool_grid.columns = 2
	tool_grid.add_theme_constant_override("h_separation", 5)
	tool_grid.add_theme_constant_override("v_separation", 5)
	mv.add_child(tool_grid)

	map_btn = Hud.chip("MAP VIEW  M", Hud.CYAN, 11)
	map_btn.custom_minimum_size = Vector2(118, 28)
	map_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_btn.tooltip_text = "Toggle 3D Solar System Map [M]"
	map_btn.pressed.connect(func():
		_set_menu_open(false)
		_toggle_map_view()
	)
	tool_grid.add_child(map_btn)

	var node_btn := Hud.chip("NODE  N", Hud.AMBER, 11)
	node_btn.custom_minimum_size = Vector2(118, 28)
	node_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node_btn.tooltip_text = "Orbital Maneuver Planner & Auto-Warp [N]"
	node_btn.pressed.connect(func():
		if maneuver_planner != null:
			maneuver_planner.toggle_planner()
		_set_menu_open(false)
	)
	tool_grid.add_child(node_btn)

	map_info_btn = Hud.chip("INFO  I", Hud.AMBER, 11)
	map_info_btn.custom_minimum_size = Vector2(118, 28)
	map_info_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_info_btn.tooltip_text = "Celestial Body & Orbital Info Drawer [I]"
	map_info_btn.pressed.connect(func():
		if not map_mode:
			_toggle_map_view()
		_set_menu_open(false)
		if map_overlay != null:
			map_overlay.set_info_open(not map_overlay.info_open)
			SoundManager.play_sfx("click", -10.0)
	)
	tool_grid.add_child(map_info_btn)

	map_filters_btn = Hud.chip("FILTERS", Hud.CYAN, 11)
	map_filters_btn.custom_minimum_size = Vector2(118, 28)
	map_filters_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_filters_btn.tooltip_text = "Expand Map Layer Filters & Focus Controls"
	map_filters_btn.pressed.connect(func():
		_menu_filters_expanded = not _menu_filters_expanded
		if menu_filters_box != null:
			menu_filters_box.visible = _menu_filters_expanded
		_refresh_menu_filters()
		SoundManager.play_sfx("click", -10.0)
	)
	tool_grid.add_child(map_filters_btn)

	# Inline collapsible Map Filters & Focus section inside the slide-down MENU!
	menu_filters_box = _vbox(mv, 5)
	menu_filters_box.visible = false
	var foc_row := _hbox(menu_filters_box, 4)
	var f_prev := Hud.chip("<", Hud.TEXT, 10)
	f_prev.custom_minimum_size = Vector2(26, 24)
	f_prev.tooltip_text = "Previous Focus [Shift+Tab]"
	f_prev.pressed.connect(func():
		if map_overlay != null:
			map_overlay._cycle_focus(-1)
		_refresh_menu_filters()
	)
	foc_row.add_child(f_prev)
	menu_focus_lbl = _text(foc_row, "FOCUS: TERRA", 10, Hud.CYAN, true)
	menu_focus_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_focus_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var f_next := Hud.chip(">", Hud.TEXT, 10)
	f_next.custom_minimum_size = Vector2(26, 24)
	f_next.tooltip_text = "Next Focus [Tab]"
	f_next.pressed.connect(func():
		if map_overlay != null:
			map_overlay._cycle_focus(1)
		_refresh_menu_filters()
	)
	foc_row.add_child(f_next)
	var f_ship := Hud.chip("SHIP", Hud.CYAN, 10)
	f_ship.custom_minimum_size = Vector2(44, 24)
	f_ship.tooltip_text = "Reset Focus to Craft [Backspace]"
	f_ship.pressed.connect(func():
		if map_view != null:
			map_view.reset_focus_to_ship()
		if map_overlay != null:
			map_overlay._refresh_focus_label()
		_refresh_menu_filters()
		SoundManager.play_sfx("click", -10.0)
	)
	foc_row.add_child(f_ship)

	var mf_grid := GridContainer.new()
	mf_grid.columns = 3
	mf_grid.add_theme_constant_override("h_separation", 4)
	mf_grid.add_theme_constant_override("v_separation", 4)
	menu_filters_box.add_child(mf_grid)
	var mf_defs := [
		["orbits", "ORBITS"],
		["soi", "SOI"],
		["comm", "COMMNET"],
		["nodes", "NODES"],
		["flags", "FLAGS"],
		["nav", "NAVBALL"],
	]
	for fd in mf_defs:
		var fid: String = fd[0]
		var fb := Button.new()
		fb.text = fd[1]
		fb.focus_mode = Control.FOCUS_NONE
		fb.custom_minimum_size = Vector2(76, 24)
		fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fb.add_theme_font_size_override("font_size", 10)
		fb.pressed.connect(func():
			if map_overlay != null:
				map_overlay._toggle_filter(fid)
			_refresh_menu_filters()
		)
		mf_grid.add_child(fb)
		menu_filter_btns[fid] = fb

	_text(mv, "DESTINATION", 10, Hud.DIM, true)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	mv.add_child(grid)
	for bid in ["luna", "ares", "veridia", "jove", "cryon", "nehal", "laiba", "terra"]:
		var tb := Button.new()
		tb.text = solar.get_body(bid).display_name
		tb.focus_mode = Control.FOCUS_NONE
		tb.add_theme_font_size_override("font_size", 11)
		tb.custom_minimum_size = Vector2(58, 25)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(_select_target_body.bind(bid))
		grid.add_child(tb)
		target_buttons[bid] = tb

	var acts := _hbox(mv, 6)
	var rev := Hud.chip("Revert Launch", Hud.AMBER, 11)
	rev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rev.custom_minimum_size = Vector2(0, 28)
	rev.pressed.connect(func(): get_tree().reload_current_scene())
	acts.add_child(rev)
	var vab := Hud.chip("Back to VAB", Hud.TEXT, 11)
	vab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vab.custom_minimum_size = Vector2(0, 28)
	vab.pressed.connect(func(): SoundManager.stop_engine(); GameState.return_to_vab())
	acts.add_child(vab)

	var hint := _text(mv, "WASDQE steer · Shift/Ctrl throttle · , . warp · F2 clean view\nM Map · N Node · I Info · Tab/Bksp focus · RMB part tweak", 10, Hud.DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _hud_map_bar() -> void:
	# --- MAP FOCUS BAR (Visible only when Map View is ON) ---
	map_focus_bar = PanelContainer.new()
	map_focus_bar.anchor_left = 0.5
	map_focus_bar.anchor_right = 0.5
	map_focus_bar.offset_left = -360
	map_focus_bar.offset_right = 360
	map_focus_bar.offset_top = 82
	map_focus_bar.offset_bottom = 124
	map_focus_bar.visible = false
	map_focus_bar.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.05, 0.08, 0.16, 0.92), Color(0.45, 0.72, 1.0, 0.85), 8, 1, 6))
	ui_root.add_child(map_focus_bar)

	var mfh := HBoxContainer.new()
	mfh.add_theme_constant_override("separation", 6)
	map_focus_bar.add_child(mfh)
	mfh.add_child(UITheme.make_label("MAP FOCUS:", 11, Color(0.65, 0.85, 1.0)))
	for fid in ["ship", "terra", "luna", "ares", "veridia", "jove", "cryon", "nehal", "laiba", "solis"]:
		var fb := Button.new()
		fb.text = fid.capitalize()
		fb.add_theme_font_size_override("font_size", 11)
		UITheme.style_button(fb)
		fb.pressed.connect(func(): map_view.focus_body(fid))
		mfh.add_child(fb)


func _hud_messages() -> void:
	# --- TOAST NOTIFICATION BANNER ---
	toast_lbl = UITheme.make_label("", 15, Color(1.0, 0.98, 0.86), HORIZONTAL_ALIGNMENT_CENTER)
	toast_lbl.anchor_left = 0.5
	toast_lbl.anchor_right = 0.5
	toast_lbl.offset_left = -380
	toast_lbl.offset_right = 380
	toast_lbl.offset_top = 128
	toast_lbl.offset_bottom = 162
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


# ---------------------------------------------------------------------------
# Input & Simulation Loop
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				_try_fire_stage()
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
			KEY_R:
				vessel.toggle_rcs()
			KEY_G:
				vessel.toggle_gear()
			KEY_C:
				vessel.toggle_antennas()
			KEY_P:
				vessel.deploy_parachutes()
			KEY_U:
				_run_solar_and_science()
			KEY_M:
				_toggle_map_view()
			KEY_L:
				_pad_lighting_mode = (_pad_lighting_mode + 1) % 5
				SoundManager.play_sfx("click", -9.0)
				const PHASE_PRESETS := [0.72, 0.758, 0.96, 0.28, 0.72]
				var mode_names := [
					"Golden-Hour Sunset",
					"Blue-Hour Dusk",
					"Midnight Stadium Launch",
					"Back-Lit Golden Sunrise",
					"Live Dynamic Day/Night Cycle",
				]
				if _pad_lighting_mode < 4:
					_solar_phase_target = PHASE_PRESETS[_pad_lighting_mode]
				if launch_tower != null:
					launch_tower.refresh_reflection_probe()
				_show_toast("Dynamic Lighting: %s ([L] Mode, Hold [K] Move Sun)" % mode_names[_pad_lighting_mode])
			KEY_PERIOD:
				_change_warp(1)
			KEY_COMMA:
				_change_warp(-1)
			KEY_TAB:
				if map_mode and map_overlay != null:
					map_overlay._cycle_focus(-1 if event.shift_pressed else 1)
					get_viewport().set_input_as_handled()
			KEY_BACKSPACE:
				if map_mode and map_overlay != null:
					map_view.reset_focus_to_ship()
					map_overlay._refresh_focus_label()
					SoundManager.play_sfx("click", -10.0)
					get_viewport().set_input_as_handled()
			KEY_I:
				if map_mode and map_overlay != null:
					_set_menu_open(false)
					map_overlay.set_info_open(not map_overlay.info_open)
					SoundManager.play_sfx("click", -10.0)
			KEY_F2:
				_toggle_clean_hud()
				get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				if _menu_open:
					_set_menu_open(false)
				elif map_mode and map_overlay != null:
					map_overlay.close_popup()
					if map_overlay.filters_open:
						map_overlay.set_filters_open(false)
					if map_overlay.info_open:
						map_overlay.set_info_open(false)
				elif flight_paw != null and flight_paw.visible:
					flight_paw.close_paw()

	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_cam_orbiting = true
				_rmb_down_pos = event.position
				_rmb_dragged = false
			else:
				_cam_orbiting = false
				if not map_mode and not _rmb_dragged and flight_camera != null and flight_paw != null:
					var r_org := flight_camera.project_ray_origin(event.position)
					var r_dir := flight_camera.project_ray_normal(event.position)
					var hit := vessel.pick_part_from_ray(r_org, r_dir)
					if not hit.is_empty():
						flight_paw.open_for_part(int(hit["uid"]), event.position)
						SoundManager.play_sfx("click", -10.0, 1.15)
					else:
						flight_paw.close_if_unpinned()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if map_mode:
				_cam_orbiting = event.pressed
			elif event.pressed and flight_paw != null:
				flight_paw.close_if_unpinned()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			if map_mode:
				map_view.cam_dist = clampf(map_view.cam_dist * 0.85, 8.0, 4.0e6)
			else:
				cam_dist = clampf(cam_dist * 0.88, 12.0, 280.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			if map_mode:
				map_view.cam_dist = clampf(map_view.cam_dist * 1.18, 8.0, 4.0e6)
			else:
				cam_dist = clampf(cam_dist * 1.14, 12.0, 280.0)

	elif event is InputEventMouseMotion and _cam_orbiting:
		if event.position.distance_to(_rmb_down_pos) > 6.0:
			_rmb_dragged = true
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

	if _stage_cooldown > 0.0:
		_stage_cooldown = maxf(0.0, _stage_cooldown - delta)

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

	# 6-DOF RCS Translation Controls when [R] RCS is enabled (H/B Fore-Aft, Arrow Keys Lateral!)
	var rcs_t := Vector3.ZERO
	if vessel.rcs_enabled:
		if Input.is_key_pressed(KEY_H) or Input.is_key_pressed(KEY_PAGEUP): rcs_t.y += 1.0
		if Input.is_key_pressed(KEY_B) or Input.is_key_pressed(KEY_PAGEDOWN): rcs_t.y -= 1.0
		if Input.is_key_pressed(KEY_RIGHT): rcs_t.x += 1.0
		if Input.is_key_pressed(KEY_LEFT): rcs_t.x -= 1.0
		if Input.is_key_pressed(KEY_UP): rcs_t.z -= 1.0
		if Input.is_key_pressed(KEY_DOWN): rcs_t.z += 1.0
	vessel.set_rcs_translation(rcs_t)

	# Continuous Dynamic Solar Progression: Live Cycle mode (mode 4), Hold [K] to scrub sun live, or smooth preset blend!
	if Input.is_key_pressed(KEY_K):
		_solar_phase = fposmod(_solar_phase + delta * 0.085, 1.0)
		_solar_phase_target = _solar_phase
	elif _pad_lighting_mode == 4:
		_solar_phase = fposmod(_solar_phase + delta * 0.011, 1.0) # Full 90-second cinematic day/sunset/night/sunrise cycle!
		_solar_phase_target = _solar_phase
	else:
		# Shortest circular arc smooth interpolation between lighting presets
		var dphase := fposmod(_solar_phase_target - _solar_phase + 0.5, 1.0) - 0.5
		if absf(dphase) > 0.0005:
			_solar_phase = fposmod(_solar_phase + dphase * minf(delta * 3.2, 1.0), 1.0)
		else:
			_solar_phase = _solar_phase_target

	# Safety auto-drop Time Warp inside atmosphere, near ground, or under thrust (LANDED on pad CAN warp like KSP!)
	var warp: float = WARP_LEVELS[warp_index]
	if warp > 1.0:
		if vessel.state == RocketVessel.VesselState.CRASHED \
				or vessel.throttle > 0.01 \
				or vessel.active_thrust_kn > 0.5:
			warp_index = 0
			warp = 1.0
		elif vessel.state == RocketVessel.VesselState.FLYING \
				and (vessel.current_atmo_density > 0.004 or vessel.current_altitude_agl < 950.0):
			warp_index = 0
			warp = 1.0

	if warp > 50.0:
		warp = minf(warp, _safe_warp(delta))
	var dt_sim: float = delta * warp
	# Snapshot dominant_body at t0 BEFORE advancing planets to t1 so patched-conics integration has ZERO planet-motion shift!
	var prev_dom_pos_d: PackedFloat64Array = dominant_body.pos_d.duplicate()
	var prev_dom_vel_d: PackedFloat64Array = dominant_body.vel_d.duplicate()
	sim_time += dt_sim
	solar.update_positions(sim_time)

	# Compute live Transfer Guidance
	_guidance_info = OrbitalMath.compute_transfer_guidance(
		vessel.pos_d, vessel.vel_d, dominant_body, target_body, solar.get_body("solis")
	)
	var tgt_burn_dir: Vector3 = _guidance_info.get("burn_dir", Vector3.ZERO)

	# Step rocket physics in dominant_body's patched-conics inertial frame (t0 -> t1)
	var man_burn_dir: Vector3 = maneuver_planner.burn_dir_world if maneuver_planner != null else Vector3.ZERO
	var sun_body := solar.get_body("solis")
	var sun_pos_d: PackedFloat64Array = sun_body.pos_d if sun_body != null else OrbitalMath.v64(0.0, 0.0, 0.0)
	var terra_body := solar.get_body("terra")
	var terra_pos_d: PackedFloat64Array = terra_body.pos_d if terra_body != null else sun_pos_d
	vessel.step_physics(
		dt_sim, warp, dominant_body, tgt_burn_dir, origin_d, fx_world_root,
		man_burn_dir, sun_pos_d, terra_pos_d, prev_dom_pos_d, prev_dom_vel_d
	)

	# Patched-conics Sphere of Influence check at synchronized t1 positions!
	var new_dom := solar.find_dominant_body(vessel.pos_d)
	if new_dom != dominant_body:
		var old_name := dominant_body.display_name
		dominant_body = new_dom
		warp_index = mini(warp_index, 1) # Gently drop high warp on SOI entry so player doesn't overshoot!
		_show_toast("Entered %s Sphere of Influence! (Left %s)" % [dominant_body.display_name, old_name])
		if dominant_body.id != "terra" and dominant_body.id != "solis":
			if GameState.award_milestone("soi_" + dominant_body.id, "Reached %s SOI" % dominant_body.display_name, 30.0 * dominant_body.science_multiplier):
				SoundManager.play_sfx("science", -6.0)

	# Floating Origin Recenter (keeps 32-bit GPU rendering razor-sharp across millions of meters!)
	# On the pad the origin follows the rocket every frame. Otherwise the planet's spin slides the whole
	# scene through the shadow map and the shadows crawl over the hull.
	if vessel.state == RocketVessel.VesselState.LANDED or OrbitalMath.dist64(vessel.pos_d, origin_d) > 180.0:
		origin_d = vessel.pos_d.duplicate()

	# Compute exact 64-bit Keplerian orbital elements relative to dominant body (with true pole & Karman boundary!)
	var rel_p_d := OrbitalMath.sub64(vessel.pos_d, dominant_body.pos_d)
	var rel_v_d := OrbitalMath.sub64(vessel.vel_d, dominant_body.vel_d)
	var rel_p := OrbitalMath.to_vec3(rel_p_d)
	var rel_v := OrbitalMath.to_vec3(rel_v_d)
	_orbit_info = OrbitalMath.compute_orbit64(
		rel_p_d, rel_v_d, dominant_body.mu, dominant_body.radius,
		dominant_body.atmo_height, OrbitalMath.body_north_pole(dominant_body)
	)

	if maneuver_planner != null:
		maneuver_planner.step_maneuver(dt_sim)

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
	if launch_tower != null and launchpad_node != null and launchpad_node.visible:
		launch_tower.update_from_vessel(vessel, delta, _pad_light_boost, _pad_use_spot_shadows)

	if map_mode:
		var m_orb: Dictionary = maneuver_planner.predicted_orb if maneuver_planner != null else {}
		var m_pos: Vector3 = maneuver_planner.node_rel_pos if maneuver_planner != null else Vector3.ZERO
		var m_time: float = maneuver_planner.node_sim_time if (maneuver_planner != null and maneuver_planner.has_node) else -1.0
		map_view.update_map(
			vessel.pos_d, dominant_body, target_body, _orbit_info, m_orb, m_pos,
			sim_time, m_time, vessel.comm_signal_strength, vessel.comm_occluded, planted_flags
		)
		if map_overlay != null:
			map_overlay.update_overlay(delta)

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_lbl.text = ""

	_hud_accum += delta
	if _hud_accum >= 0.1:
		_hud_accum = 0.0
		_update_hud(rel_p, rel_v)


# Very high warp must not jump over a sphere of influence or into the ground in one frame
func _safe_warp(delta: float) -> float:
	var best := 1.0e9
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		if b.is_star:
			continue
		var gap := absf(OrbitalMath.dist64(vessel.pos_d, b.pos_d) - b.soi_radius)
		var speed := OrbitalMath.dist64(vessel.vel_d, b.vel_d)
		best = minf(best, maxf(gap, b.soi_radius * 0.05) * 0.2 / maxf(speed * delta, 0.001))
	if _orbit_info.get("valid", false) and _orbit_info["pe_alt"] < dominant_body.atmo_height + 1000.0:
		var speed := OrbitalMath.dist64(vessel.vel_d, dominant_body.vel_d)
		best = minf(best, (vessel.current_altitude_asl - dominant_body.atmo_height) * 0.1 / maxf(speed * delta, 0.001))
	return maxf(best, 50.0)


func _sync_world_transforms(force_patch: bool) -> void:
	vessel.position = OrbitalMath.to_vec3(OrbitalMath.sub64(vessel.pos_d, origin_d))
	vessel.basis = vessel.ship_basis

	var sun_body := solar.get_body("solis")
	var sun_dir := OrbitalMath.to_vec3(OrbitalMath.sub64(sun_body.pos_d, vessel.pos_d)).normalized()
	if sun_dir.length() < 0.1:
		sun_dir = Vector3(1.0, 0.4, 0.3).normalized()
	var orbital_lit_dir := (sun_dir + Vector3(0.0, 0.48, 0.15)).normalized()

	# Continuous Physically-Motivated Dynamic Solar Lighting Engine on Terra!
	# _solar_phase in [0..1): 0.00=Midnight, 0.24=Golden Sunrise (right behind tower!), 0.50=High Noon, 0.72=Golden Sunset (left ocean!), 0.79=Blue-Hour Dusk
	var is_terra_atmo := (dominant_body.id == "terra" and not map_mode)
	var terra_atmo_k: float = 0.0
	if is_terra_atmo:
		# Transitions cleanly through Terra's real atmospheric thickness (Troposphere -> Karman line 3.6 km -> Space!)
		var ah: float = maxf(dominant_body.atmo_height, 1000.0)
		terra_atmo_k = 1.0 - smoothstep(ah * 0.32, ah * 1.12, vessel.current_altitude_asl)

	# Smooth continuous 3D solar arc sweeping from East (+X sunrise behind tower) -> Zenith -> West (-X coastal sunset over ocean)
	var sun_ang := (_solar_phase - 0.5) * TAU # 0 at Noon, +PI/2 at Sunset (-X), -PI/2 at Sunrise (+X), +-PI at Midnight
	var sun_elev_sin := cos(sun_ang)
	var pad_sun_dir := Vector3(-sin(sun_ang) * 0.88, sun_elev_sin * 0.68, -0.52 - 0.14 * absf(sin(sun_ang))).normalized()

	# Physically blended atmospheric light curves driven continuously by solar elevation!
	var pad_day_k := smoothstep(-0.08, 0.24, sun_elev_sin)         # 0 at night -> 1 in full day
	var pad_golden_k := smoothstep(-0.14, 0.04, sun_elev_sin) * (1.0 - smoothstep(0.18, 0.52, sun_elev_sin))
	var pad_twilight_k := smoothstep(-0.34, -0.06, sun_elev_sin) * (1.0 - smoothstep(0.02, 0.22, sun_elev_sin))
	var pad_night_k := 1.0 - smoothstep(-0.12, 0.14, sun_elev_sin) # 1 at night -> 0 in daylight

	var pad_sun_col := Color(1.0, 0.96, 0.88).lerp(Color(1.0, 0.64, 0.26), pad_golden_k * 0.94).lerp(Color(1.0, 0.34, 0.12), pad_twilight_k * 0.65)
	var pad_sun_energy: float = lerpf(0.05, 3.65, pad_day_k) + pad_golden_k * 0.45
	# Deep Hangar-grade high-contrast shadow ambient (rich cool cobalt shadows so warm key sunlight & stadium spots sculpt 3D depth!)
	var pad_amb_col := Color(0.035, 0.065, 0.16).lerp(Color(0.09, 0.17, 0.38), pad_golden_k).lerp(Color(0.24, 0.38, 0.64), pad_day_k * (1.0 - pad_golden_k))
	var pad_amb_energy: float = 0.065 + 0.085 * pad_golden_k + 0.22 * pad_day_k * (1.0 - pad_golden_k * 0.72)
	var pad_zenith := Color(0.005, 0.012, 0.042).lerp(Color(0.018, 0.075, 0.26), pad_golden_k).lerp(Color(0.055, 0.22, 0.60), pad_day_k * (1.0 - pad_golden_k * 0.85))
	var pad_horizon := Color(0.03, 0.05, 0.11).lerp(Color(0.88, 0.42, 0.16), pad_golden_k).lerp(Color(0.52, 0.76, 0.96), pad_day_k * (1.0 - pad_golden_k * 0.92))
	var pad_clouds: float = lerpf(0.32, 0.68, clampf(pad_golden_k + pad_day_k * 0.6, 0.0, 1.0))
	var pad_sunset_glow: float = clampf(pad_golden_k * 1.05 + pad_twilight_k * 0.55, 0.0, 1.0)
	var pad_sky_bright: float = clampf(0.14 + 0.86 * smoothstep(-0.22, 0.14, sun_elev_sin), 0.14, 1.08)
	# Stadium floodlights stay subtle during Golden-Hour so real raking sun shadows sculpt the rocket,
	# then ramp up dramatically at Blue-Hour Dusk & Midnight Launch!
	_pad_light_boost = clampf(0.18 + 0.44 * pad_golden_k + 0.98 * pad_night_k, 0.18, 1.18)

	var lit_dir := orbital_lit_dir.lerp(pad_sun_dir, terra_atmo_k).normalized()
	var sun_up := Vector3.UP if absf(lit_dir.y) < 0.96 else Vector3.RIGHT
	# Smart zero-waste shadow handoff: Sun casts 4-split shadows when above horizon; Twin Stadium Spotlights cast shadows at Dusk/Night!
	var sun_above := (sun_elev_sin > 0.02)
	sun_light.shadow_enabled = (not is_terra_atmo) or (terra_atmo_k < 0.5) or sun_above
	_pad_use_spot_shadows = is_terra_atmo and (terra_atmo_k >= 0.5) and (not sun_above)
	sun_light.look_at_from_position(vessel.position + lit_dir * 60.0, vessel.position, sun_up)

	# Position all planets relative to Floating Origin
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		var pr: PlanetRenderer = planet_renderers[bid]
		pr.visible = (not map_mode) and (not hide_worlds_for_transit)
		pr.position = OrbitalMath.to_vec3(OrbitalMath.sub64(b.pos_d, origin_d))
		if b.is_star and not dominant_body.is_star:
			# drawn where the light comes from, so there is only ever one sun
			pr.position = vessel.position + lit_dir * OrbitalMath.to_vec3(
					OrbitalMath.sub64(b.pos_d, vessel.pos_d)).length()
		# Worlds millions of kilometres off are drawn nearer and smaller, looking exactly the
		# same size, so they stay inside the camera's range. Nearer ones keep their true place.
		var away: Vector3 = pr.position - vessel.position
		var dist := away.length()
		var shrink := 1.0
		if dist > 600000.0:
			shrink = (600000.0 + 300000.0 * (1.0 - 600000.0 / dist)) / dist
			pr.position = vessel.position + away * shrink
		pr.scale = Vector3.ONE * shrink
		if pr.atmo_mesh_inst != null:
			pr.atmo_mesh_inst.visible = shrink == 1.0
		pr.update_sun_direction(lit_dir)
		if b == dominant_body and not b.is_star:
			var ship_dir := OrbitalMath.to_vec3(OrbitalMath.sub64(vessel.pos_d, b.pos_d)).normalized()
			pr.update_local_patch(ship_dir, vessel.current_altitude_agl)
		elif force_patch:
			pr.update_local_patch(Vector3.UP, 99999.0)

	# Position Blender Launchpad cleanly on Terra's flat Space Center plateau
	var terra := solar.get_body("terra") # not there when we are round another star
	if launchpad_node != null and terra == null:
		launchpad_node.visible = false
	elif launchpad_node != null:
		var pad_r: float = terra.get_surface_radius(CelestialBody.LAUNCHPAD_NORMAL)
		var pad_pos_d := OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, pad_r, 0.0))
		var pad_rel := OrbitalMath.to_vec3(OrbitalMath.sub64(pad_pos_d, origin_d))
		launchpad_node.visible = (not map_mode) and (not hide_worlds_for_transit) and pad_rel.length() < 12000.0
		if launchpad_node.visible:
			launchpad_node.position = pad_rel

	# Update planted planetary flags
	for fl in planted_flags:
		var fb: CelestialBody = fl["body"]
		var fn: Vector3 = fl["normal"]
		var fpos_d := OrbitalMath.add64(fb.pos_d, OrbitalMath.v64(fn.x * fb.get_surface_radius(fn), fn.y * fb.get_surface_radius(fn), fn.z * fb.get_surface_radius(fn)))
		var frel := OrbitalMath.to_vec3(OrbitalMath.sub64(fpos_d, origin_d))
		fl["node"].visible = (not map_mode) and (not hide_worlds_for_transit) and frel.length() < 8000.0
		fl["node"].position = frel

	# Update local 3D Asteroid / Cold Ice Crystal field if ship is flying inside a protoplanetary belt!
	_update_local_belt_field()

	# Update Sky Shader atmospheric scattering, sunlit cumulus clouds & starfield transition
	# (Only push shader uniforms when changed > epsilon so Godot never rebakes sky radiance cubemap every frame!)
	var rel_dom := OrbitalMath.to_vec3(OrbitalMath.sub64(vessel.pos_d, dominant_body.pos_d))
	var planet_up := rel_dom.normalized() if rel_dom.length() > 1.0 else Vector3.UP
	var atmo_blend: float = 0.0
	var zen_col: Color = dominant_body.sky_zenith_color
	var hor_col: Color = dominant_body.sky_horizon_color
	if dominant_body.has_atmosphere:
		var atmo_s: Dictionary = dominant_body.get_atmosphere_sample(vessel.current_altitude_asl)
		var p_norm: float = clampf(float(atmo_s["pressure_atm"]) / maxf(dominant_body.atmo_pressure_sl if dominant_body.atmo_pressure_sl > 0.001 else (dominant_body.atmo_density_sl / 1.225), 0.05), 0.0, 1.0)
		var dens_vis: float = clampf(pow(dominant_body.atmo_density_sl / 1.0, 0.45), 0.32, 1.15)
		atmo_blend = clampf(pow(p_norm, 0.42) * dens_vis, 0.0, 1.0)
		zen_col = dominant_body.sky_zenith_color.lerp(pad_zenith, terra_atmo_k)
		hor_col = dominant_body.sky_horizon_color.lerp(pad_horizon, terra_atmo_k)
	var eff_atmo_p: float = 0.0 if map_mode else atmo_blend
	var tropo_cloud_fade: float = 1.0 - smoothstep(dominant_body.atmo_height * 0.20, dominant_body.atmo_height * 0.50, vessel.current_altitude_asl) if dominant_body.has_atmosphere else 0.0
	var eff_clouds_p: float = (pad_clouds * terra_atmo_k if is_terra_atmo else (0.35 if dominant_body.has_atmosphere else 0.0)) * tropo_cloud_fade
	var eff_sunset_p: float = pad_sunset_glow * terra_atmo_k if is_terra_atmo else 0.0
	var eff_bright_p: float = lerpf(1.0, pad_sky_bright, terra_atmo_k) if is_terra_atmo else 1.0
	var eff_dim_p: float = 0.45 if map_mode else 1.0
	var sky_vec := Vector4(eff_atmo_p, eff_clouds_p, eff_sunset_p, eff_bright_p)
	var sky_changed: bool = force_patch \
		or _sky_cache_sun.distance_squared_to(lit_dir) > 4e-4 \
		or _sky_cache_up.distance_squared_to(planet_up) > 1e-4 \
		or absf(_sky_cache_zen.r - zen_col.r) + absf(_sky_cache_zen.g - zen_col.g) + absf(_sky_cache_zen.b - zen_col.b) > 0.004 \
		or absf(_sky_cache_hor.r - hor_col.r) + absf(_sky_cache_hor.g - hor_col.g) + absf(_sky_cache_hor.b - hor_col.b) > 0.004 \
		or _sky_cache_params.distance_squared_to(sky_vec) > 1e-4 \
		or absf(_sky_cache_dim - eff_dim_p) > 1e-3
	if sky_changed:
		_sky_cache_sun = lit_dir
		_sky_cache_up = planet_up
		_sky_cache_zen = zen_col
		_sky_cache_hor = hor_col
		_sky_cache_params = sky_vec
		_sky_cache_dim = eff_dim_p
		sky_mat.set_shader_parameter("sky_zenith", zen_col)
		sky_mat.set_shader_parameter("sky_horizon", hor_col)
		sky_mat.set_shader_parameter("planet_up", planet_up)
		sky_mat.set_shader_parameter("sun_dir", lit_dir)
		sky_mat.set_shader_parameter("atmo_blend", eff_atmo_p)
		sky_mat.set_shader_parameter("cloud_cover", eff_clouds_p)
		sky_mat.set_shader_parameter("sunset_glow", eff_sunset_p)
		sky_mat.set_shader_parameter("sky_brightness", eff_bright_p)
		sky_mat.set_shader_parameter("space_dim", eff_dim_p)

	# Synchronize animated 3D Gerstner Ocean waves, Fresnel sky reflections, expanding splash ripples & WaterFX spray!
	if dominant_body != null and dominant_body.has_ocean and not dominant_body.is_star and not map_mode:
		var dom_pr: PlanetRenderer = planet_renderers.get(dominant_body.id, null)
		if dom_pr != null:
			var ship_rel_ocean := OrbitalMath.to_vec3(OrbitalMath.sub64(vessel.pos_d, dominant_body.pos_d))
			var ocean_sun_col: Color = sun_light.light_color if sun_light != null else Color(1.0, 0.94, 0.84)
			dom_pr.update_ocean_state(
				vessel.ocean_time, zen_col, hor_col, ocean_sun_col,
				ship_rel_ocean, vessel.hull_water_radius_m, vessel.water_submerged_frac, vessel.water_speed,
				vessel.splash_planet_pos, vessel.splash_age, vessel.splash_amp
			)
		if water_fx != null:
			var sea_up := planet_up
			var pad_off := RocketVessel.launchpad_deck_offset(dominant_body, sea_up)
			var near_sea := KSPPhysics.is_ocean_surface(dominant_body, sea_up, pad_off) and vessel.current_altitude_agl < 38.0
			var eng_blast := 0.0
			if near_sea and vessel.active_thrust_kn > 5.0:
				var alt_fade := 1.0 - smoothstep(4.0, 36.0, maxf(vessel.current_altitude_agl, 0.0))
				eng_blast = clampf(vessel.active_thrust_kn / maxf(vessel.max_available_thrust_kn, 60.0), 0.25, 1.0) * alt_fade
			var sea_surf_d := OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(
				sea_up.x * (dominant_body.radius + vessel.current_wave_height),
				sea_up.y * (dominant_body.radius + vessel.current_wave_height),
				sea_up.z * (dominant_body.radius + vessel.current_wave_height)
			))
			var sea_world := OrbitalMath.to_vec3(OrbitalMath.sub64(sea_surf_d, origin_d))
			water_fx.update_water_fx(sea_world, sea_up, vessel.hull_water_radius_m, vessel.water_submerged_frac if near_sea else 0.0, vessel.water_speed, eng_blast)
	elif water_fx != null:
		water_fx.update_water_fx(Vector3.ZERO, Vector3.UP, 2.0, 0.0, 0.0, 0.0)

	# Dynamic high-contrast Hangar-grade launchpad lighting, aerial coastal haze -> seamless orbital lighting & planetshine!
	if not hide_worlds_for_transit:
		if world_env != null and world_env.environment != null:
			var env_live := world_env.environment
			var base_amb_e := lerpf(0.032, 0.34, atmo_blend)
			env_live.ambient_light_energy = lerpf(base_amb_e, pad_amb_energy, terra_atmo_k)
			env_live.ambient_light_color = Color(0.16, 0.28, 0.50).lerp(pad_amb_col, terra_atmo_k)
			# Dynamic atmospheric depth haze confined realistically to Terra's lower Troposphere/Stratosphere (disabled in space!)
			var haze_k := terra_atmo_k * (1.0 - smoothstep(dominant_body.atmo_height * 0.20, dominant_body.atmo_height * 0.72, vessel.current_altitude_asl))
			env_live.fog_enabled = haze_k > 0.02 and not map_mode
			if env_live.fog_enabled:
				var fog_col := Color(0.035, 0.055, 0.12).lerp(Color(0.56, 0.34, 0.20), pad_golden_k).lerp(Color(0.46, 0.66, 0.88), pad_day_k * (1.0 - pad_golden_k))
				env_live.fog_light_color = fog_col
				env_live.fog_density = (0.34 + 0.14 * pad_golden_k + 0.08 * pad_night_k) * haze_k
		if sun_light != null:
			var base_sun_e := lerpf(2.15, 2.05, atmo_blend)
			sun_light.light_energy = lerpf(base_sun_e, pad_sun_energy, terra_atmo_k)
			sun_light.light_color = Color(1.0, 0.985, 0.955).lerp(pad_sun_col, terra_atmo_k)
		if planetshine_light != null:
			if dominant_body.is_star:
				planetshine_light.light_energy = 0.0
			else:
				var pcol := Color(0.32, 0.62, 1.0)
				match dominant_body.id:
					"terra": pcol = Color(0.32, 0.62, 1.0)
					"luna": pcol = Color(0.76, 0.75, 0.72)
					"ares": pcol = Color(0.95, 0.48, 0.28)
					"veridia": pcol = Color(0.34, 0.84, 0.76)
					"cryon": pcol = Color(0.68, 0.86, 1.0)
					_:
						pcol = dominant_body.atmo_color if dominant_body.has_atmosphere else dominant_body.color_mid
				planetshine_light.light_color = pcol
				var alt_k := 1.0 / (1.0 + pow(maxf(vessel.current_altitude_asl, 0.0) / maxf(dominant_body.radius * 0.65, 1000.0), 2.0))
				var day_k := smoothstep(-0.18, 0.42, planet_up.dot(lit_dir))
				planetshine_light.light_energy = 0.42 * alt_k * day_k * (1.0 - atmo_blend * 0.55)
				var ref_up := Vector3.UP if absf(planet_up.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
				planetshine_light.look_at_from_position(vessel.position - planet_up * 40.0, vessel.position, ref_up)

	# Flight Orbit Camera aligned to local planet horizon (level & cinematic!)
	if not map_mode and not cinematic_camera_active:
		var cam_up := planet_up if vessel.current_altitude_asl < dominant_body.radius * 0.85 else Vector3.UP
		var ref := Vector3.FORWARD if absf(cam_up.dot(Vector3.FORWARD)) < 0.92 else Vector3.RIGHT
		var cam_east := ref.cross(cam_up).normalized()
		var cam_north := cam_up.cross(cam_east).normalized()
		var horiz_dir := cam_east * sin(cam_yaw) + cam_north * cos(cam_yaw)
		var cam_dir := (horiz_dir * cos(cam_pitch) - cam_up * sin(cam_pitch)).normalized()
		# On the Terra Launchpad, lift look target slightly so the entire rocket, umbilical tower spire & flanking floodlight masts frame heroically!
		var on_pad_framing := (vessel.state == RocketVessel.VesselState.LANDED and dominant_body.id == "terra" and vessel.current_altitude_agl < 25.0)
		var goal_lift: float = 1.6 if on_pad_framing else 0.0
		_pad_look_lift = goal_lift if force_patch else lerpf(_pad_look_lift, goal_lift, 0.08)
		var look_target := vessel.position + cam_up * _pad_look_lift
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
		# Adaptive near clip plane improves distant depth precision (8-12x better in flight/orbit, zero ship clipping)
		flight_camera.near = clampf(cam_dist * 0.045, 0.25, 3.5)


func _update_hud(rel_p: Vector3, rel_v: Vector3) -> void:
	var radial_up := rel_p.normalized() if rel_p.length() > 1.0 else Vector3.UP
	# Automatic KSP SURFACE <-> ORBIT velocity frame switchover when crossing upper atmosphere!
	if vessel.state == RocketVessel.VesselState.LANDED:
		_vel_mode_manual = false
		_vel_mode_orbit = false
	elif not _vel_mode_manual:
		var switch_alt: float = maxf(dominant_body.atmo_height * 0.85, 1800.0)
		_vel_mode_orbit = (vessel.current_altitude_asl >= switch_alt)
	var disp_vel: Vector3 = rel_v if _vel_mode_orbit else vessel.surface_vel
	var speed: float = disp_vel.length()
	var vspeed: float = disp_vel.dot(radial_up)

	warp_bar.set_index(warp_index)
	if vessel.state == RocketVessel.VesselState.FLYING and _launch_time < 0.0:
		_launch_time = sim_time
	var t := int(maxf(sim_time - _launch_time, 0.0)) if _launch_time >= 0.0 else 0
	mission_lbl.text = "MET %02d:%02d:%02d" % [t / 3600, (t / 60) % 60, t % 60]
	g_meter.set_value(vessel.current_g_force)
	g_panel.visible = absf(vessel.current_g_force) > 3.0 or vessel.crew_g_warn
	g_panel.modulate = Color(1.5, 0.45, 0.40) if vessel.crew_g_loc else (Color(1.35, 0.88, 0.42) if vessel.crew_g_warn else Color.WHITE)
	var high := vessel.current_altitude_asl
	alt_box_r.set_data("ALTITUDE", "%.0f" % high if high < 10000.0 else "%.1f" % (high / 1000.0), "m" if high < 10000.0 else "km")
	if sas_round is Hud.Glyph:
		(sas_round as Hud.Glyph).set_on(vessel.sas_enabled)
	else:
		sas_round.modulate = Color.WHITE if vessel.sas_enabled else Color(1, 1, 1, 0.45)

	var atmo := 0.0
	if dominant_body.has_atmosphere:
		atmo = vessel.current_atmo_density / maxf(dominant_body.atmo_density_sl, 0.1)
	atmo_arc.set_value(atmo)
	# vertical speed: middle of the gauge is level flight
	vs_arc.color = Hud.GREEN if vspeed >= 0.0 else Hud.RED
	vs_arc.set_value(0.5 + clampf(vspeed / 200.0, -0.5, 0.5))
	vs_arc.queue_redraw()

	speed_box.set_data("ORBIT SPEED" if _vel_mode_orbit else "SURFACE SPEED", "%.1f" % speed, "m/s")
	throttle_pct_lbl.text = "%d%%" % int(round(vessel.throttle * 100.0))
	throttle_arc.set_value(vessel.throttle)

	var twr_now: float = vessel.max_available_thrust_kn / maxf(vessel.total_mass * dominant_body.gravity_surface, 0.1)
	var hot: String = "  OVERHEAT!" if vessel.current_skin_temp_k / maxf(vessel.max_skin_temp_k, 100.0) >= 0.625 else ""
	var gload_tag: String = "  G-LOC!" if vessel.crew_g_loc else ("  HIGH-G!" if vessel.crew_g_warn else "")
	var aero_tag: String = ("  •  M%.2f  Q%.1f" % [vessel.current_mach, vessel.current_dyn_pressure_kpa]) if (vessel.current_dyn_pressure_kpa > 0.15 or vessel.current_mach > 0.15) else ""
	var atmo_layer_tag: String = ("  •  %s %.0fK" % [vessel.current_atmo_layer_short, vessel.current_atmo_temp_k]) if (dominant_body.has_atmosphere and vessel.current_atmo_density > 0.0001 and vessel.state == RocketVessel.VesselState.FLYING) else ""
	var wave_tag: String = ("  •  WAVE %+.1fm" % vessel.current_wave_height) if (vessel.is_splashed or vessel.water_submerged_frac > 0.05) else ""
	var ec_pct: int = int(round(100.0 * vessel.electric_charge / maxf(vessel.max_electric_charge, 1.0)))
	var ec_tag: String = "  •  EC %d%%%s" % [ec_pct, " (ECL)" if vessel.in_eclipse else ""]
	var comm_tag: String = ""
	if vessel.comm_occluded:
		comm_tag = "  •  COMM BLK"
	elif vessel.comm_link_status == "STOWED":
		comm_tag = "  •  ANT STOWED"
	elif vessel.comm_signal_strength <= 0.005:
		comm_tag = "  •  NO SIG"
	elif vessel.has_antennas or vessel.comm_distance_m > 1000.0:
		comm_tag = "  •  COMM %d%%" % int(round(vessel.comm_signal_strength * 100.0))
	var mp_tag: String = ("  •  MP %.0f" % vessel.monopropellant) if vessel.has_rcs else ""
	var abl_tag: String = ("  •  ABL %.0f" % vessel.ablator_remaining) if vessel.max_ablator > 0.0 and vessel.reentry_heat > 0.08 else ""
	vessel_stats_lbl.text = "Δv %.0f m/s" % vessel.remaining_dv
	detail_lbl.text = "TWR %.2f · %.1ft%s%s%s%s%s%s%s%s%s" % [twr_now, vessel.total_mass, atmo_layer_tag.replace("  •  ", " · "), aero_tag.replace("  •  ", " · "), wave_tag.replace("  •  ", " · "), ec_tag.replace("  •  ", " · "), comm_tag.replace("  •  ", " · "), mp_tag.replace("  •  ", " · "), abl_tag.replace("  •  ", " · "), gload_tag, hot]
	detail_lbl.modulate = Color(1.6, 0.55, 0.45) if (hot != "" or vessel.crew_g_loc) else (Color(1.25, 0.92, 0.48) if vessel.crew_g_warn else Color.WHITE)

	# Update Navball attitude & vector markers (tracks active Surface or Orbit velocity frame!)
	var pro_vec := disp_vel if speed > 1.5 else Vector3.ZERO
	var tgt_vec: Vector3 = _guidance_info.get("burn_dir", Vector3.ZERO)
	var man_vec: Vector3 = maneuver_planner.burn_dir_world if (maneuver_planner != null and maneuver_planner.has_node) else Vector3.ZERO
	navball.update_navball(vessel.ship_basis, radial_up, pro_vec, tgt_vec, man_vec)

	# apoapsis, periapsis, eccentricity & inclination telemetry
	var flying: bool = _orbit_info.get("valid", false) and vessel.state == RocketVessel.VesselState.FLYING
	var ap := "--"
	var pe := "--"
	var inc_txt := ""
	var status := ("SPLASHED" if vessel.is_splashed else "LANDED") if vessel.state == RocketVessel.VesselState.LANDED else ("CRASHED" if vessel.state == RocketVessel.VesselState.CRASHED else "FLYING")
	if flying:
		var t_ap_v: float = float(_orbit_info.get("time_to_ap", INF))
		var t_pe_v: float = float(_orbit_info.get("time_to_pe", INF))
		var t_ap_s: String = (" [color=#7aa6c8](%s)[/color]" % _fmt_eta(t_ap_v)) if (is_finite(t_ap_v) and t_ap_v < 86400.0) else ""
		var t_pe_s: String = (" [color=#c8a472](%s)[/color]" % _fmt_eta(t_pe_v)) if (is_finite(t_pe_v) and t_pe_v < 86400.0 and float(_orbit_info["pe_alt"]) >= 0.0) else ""
		ap = "ESC" if not is_finite(_orbit_info["ap_alt"]) else (_fmt_dist(_orbit_info["ap_alt"]) + t_ap_s)
		pe = _fmt_dist(_orbit_info["pe_alt"]) + t_pe_s
		status = "ORBIT" if _orbit_info["is_orbit"] else ("ESCAPE" if _orbit_info["is_hyperbolic"] else "SUBORBITAL")
		inc_txt = "  [color=#94b0cc]i[/color] %.1f°  [color=#94b0cc]e[/color] %.2f" % [float(_orbit_info.get("inc_deg", 0.0)), float(_orbit_info.get("ecc", 0.0))]
	var path := "%s  •  %s" % [dominant_body.display_name.to_upper(), status]
	if soi_lbl.text != path:
		soi_lbl.text = path
	var txt := "[color=#94b0cc]AP[/color] %s  [color=#94b0cc]PE[/color] %s%s" % [ap, pe, inc_txt]
	if orbit_info_lbl.text != txt:
		orbit_info_lbl.text = txt
	orbit_info_lbl.visible = flying

	var guided: bool = target_body != null and _guidance_info.get("valid", false)
	guidance_lbl.visible = guided
	if guided:
		guidance_lbl.text = "TARGET: %s  [%.1f km]   •   %s" % [target_body.display_name.to_upper(), float(_guidance_info["dist"]) / 1000.0, _guidance_info["status"]]
	orbit_box.visible = guided

	rcs_btn.text = "RCS ON" if vessel.rcs_enabled else "RCS"
	rcs_btn.modulate = Color(0.55, 1.35, 1.55) if vessel.rcs_enabled else Color(1, 1, 1, 0.72)
	gear_btn.text = "GEAR ▼" if vessel.gear_deployed else "GEAR ▲"
	if vessel.intact_antenna_count <= 0:
		comm_btn.text = "ANT BRK"
		comm_btn.modulate = Color(1.45, 0.45, 0.40)
	elif vessel.antennas_deployed:
		comm_btn.text = "ANT ▼"
		comm_btn.modulate = Color(0.65, 1.40, 1.55)
	else:
		comm_btn.text = "ANT ▲"
		comm_btn.modulate = Color(1, 1, 1, 0.78)
	match vessel.chute_state:
		RocketVessel.ChuteState.ARMED: chute_btn.text = "CHUTE ARM"
		RocketVessel.ChuteState.SEMI_DEPLOYED: chute_btn.text = "CHUTE SEMI"
		RocketVessel.ChuteState.FULLY_DEPLOYED: chute_btn.text = "CHUTE OPEN"
		RocketVessel.ChuteState.CUT: chute_btn.text = "CHUTE CUT"
		_: chute_btn.text = "CHUTE"
	flag_btn.disabled = not (vessel.state == RocketVessel.VesselState.LANDED and (not vessel.is_splashed) and not map_mode)
	if map_mode and flight_paw != null and flight_paw.visible:
		flight_paw.close_paw()
	if _menu_open:
		_refresh_menu_filters()

	_apply_hud_visibility()
	_rebuild_stage_stack_hud()


func _try_fire_stage() -> void:
	# Authentic KSP 0.5625 s anti-double-tap staging cooldown on player input!
	if _stage_cooldown > 0.0:
		return
	_stage_cooldown = KSPPhysics.STAGING_COOLDOWN_S
	vessel.fire_next_stage(debris_root, origin_d)


func _rebuild_stage_stack_hud() -> void:
	liquid_bar.get_parent().visible = vessel.max_liquid_fuel > 0.01
	liquid_bar.max_value = maxf(vessel.max_liquid_fuel, 0.01)
	liquid_bar.value = vessel.total_liquid_fuel
	solid_bar.get_parent().visible = vessel.max_solid_fuel > 0.01
	solid_bar.max_value = maxf(vessel.max_solid_fuel, 0.01)
	solid_bar.value = vessel.total_solid_fuel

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
	var rows: Array = []
	for sn in keys:
		var all_active := true
		var counts: Dictionary = {}
		for p in stg_map[sn]:
			if not p["active"]:
				all_active = false
			var nm: String = p["def"]["short_name"]
			counts[nm] = int(counts.get(nm, 0)) + 1
		var names: Array[String] = []
		for nm in counts:
			names.append("%s%s" % [nm, (" ×%d" % counts[nm]) if counts[nm] > 1 else ""])
		rows.append([sn, all_active, ", ".join(names)])

	# only rebuilt when a stage really changes
	var key := str(rows)
	if key == _stage_key:
		return
	_stage_key = key
	for c in stage_panel_box.get_children():
		c.queue_free()
	var title := "NO STAGES LEFT"
	var names := ""
	for r in rows:
		if not r[1]:
			title = "STAGE %02d" % r[0]
			names = r[2]
			break
	stage_title_lbl.text = title
	go_btn.disabled = names == ""
	var names_l := UITheme.make_label(names, 10, Hud.DIM)
	names_l.custom_minimum_size = Vector2(194, 0)
	names_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stage_panel_box.add_child(names_l)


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
		var is_cur: bool = (not vessel.sas_enabled and m == RocketVessel.SASMode.OFF) or (vessel.sas_enabled and vessel.sas_mode == m)
		sas_buttons[m].set_on(is_cur)


func _select_target_body(bid: String) -> void:
	SoundManager.play_sfx("click", -8.0)
	target_body = solar.get_body(bid)
	GameState.target_body_id = bid
	_refresh_target_buttons()
	_show_toast("Target locked: %s! Follow the magenta TGT diamond on your Navball or Map [M]." % target_body.display_name)


func clear_target_body() -> void:
	SoundManager.play_sfx("click", -9.0, 0.85)
	target_body = null
	GameState.target_body_id = ""
	_refresh_target_buttons()
	_show_toast("Target cleared.")


func _refresh_target_buttons() -> void:
	for bid in target_buttons:
		var b: Button = target_buttons[bid]
		if target_body != null and bid == target_body.id:
			UITheme.style_button(b, Color(0.48, 0.14, 0.42), Color(1.0, 0.45, 0.92))
		else:
			UITheme.style_button(b, Color(0.09, 0.14, 0.22), Color(0.24, 0.38, 0.56))


func _set_navball_collapsed(collapsed: bool) -> void:
	_navball_collapsed = collapsed
	if map_overlay != null:
		map_overlay.show_navball_in_map = not collapsed
		map_overlay._refresh_filter_styles()
	_refresh_menu_filters()
	_apply_hud_visibility()
	SoundManager.play_sfx("click", -10.0, 0.92 if collapsed else 1.08)


func _toggle_clean_hud() -> void:
	_hud_hidden = not _hud_hidden
	if hud_eye_btn != null:
		hud_eye_btn.set_hud_hidden(_hud_hidden)
	if _hud_hidden:
		_set_menu_open(false)
		if flight_paw != null and flight_paw.visible:
			flight_paw.close_paw()
	_apply_hud_visibility()
	SoundManager.play_sfx("click", -10.0, 0.88 if _hud_hidden else 1.12)


func _set_menu_open(open: bool) -> void:
	_menu_open = open
	if menu_drawer == null:
		return
	if _menu_tween != null and _menu_tween.is_valid():
		_menu_tween.kill()
	if open:
		if map_overlay != null:
			if map_overlay.info_open:
				map_overlay.set_info_open(false)
			if map_overlay.filters_open:
				map_overlay.set_filters_open(false)
		if map_mode:
			_menu_filters_expanded = true
		if menu_filters_box != null:
			menu_filters_box.visible = _menu_filters_expanded
		_refresh_menu_filters()
		_refresh_target_buttons()
		menu_drawer.visible = true
		menu_drawer.modulate.a = 0.0
		menu_drawer.scale = Vector2(1.0, 0.86)
		_menu_tween = create_tween().set_parallel(true)
		_menu_tween.tween_property(menu_drawer, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_menu_tween.tween_property(menu_drawer, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		SoundManager.play_sfx("click", -10.0, 1.06)
	else:
		menu_drawer.visible = false
		menu_drawer.modulate.a = 1.0
		menu_drawer.scale = Vector2.ONE


func _refresh_menu_filters() -> void:
	if menu_focus_lbl != null and map_view != null:
		if map_view.focus_body_id == "ship":
			menu_focus_lbl.text = "FOCUS: CRAFT"
		elif solar != null and solar.bodies.has(map_view.focus_body_id):
			menu_focus_lbl.text = "FOCUS: " + solar.bodies[map_view.focus_body_id].display_name.to_upper()
		else:
			menu_focus_lbl.text = "FOCUS: " + map_view.focus_body_id.to_upper()
	var states := {
		"orbits": map_view.show_orbits if map_view != null else true,
		"soi": map_view.show_soi if map_view != null else true,
		"comm": map_view.show_commnet if map_view != null else true,
		"nodes": map_view.show_nodes if map_view != null else true,
		"flags": map_view.show_flags if map_view != null else true,
		"nav": not _navball_collapsed,
	}
	for fid in menu_filter_btns:
		var on: bool = bool(states.get(fid, false))
		var col := Color(0.10, 0.32, 0.42) if on else Color(0.07, 0.10, 0.16)
		var border := Hud.CYAN if on else Color(0.22, 0.30, 0.40)
		if fid == "comm" and on:
			col = Color(0.08, 0.30, 0.18)
			border = Hud.GREEN
		UITheme.style_button(menu_filter_btns[fid], col, border)


func _apply_hud_visibility() -> void:
	var vis := not _hud_hidden
	if hud_eye_btn != null:
		hud_eye_btn.visible = true
		hud_eye_btn.set_hud_hidden(_hud_hidden)
	if menu_btn != null:
		menu_btn.visible = vis
	if menu_drawer != null and not vis:
		menu_drawer.visible = false
	if top_status_box != null:
		top_status_box.visible = vis and (not map_mode)
	if top_left_warp_panel != null:
		top_left_warp_panel.visible = vis
	if speed_ruler != null:
		speed_ruler.visible = vis and (not map_mode)
	if speed_box != null:
		speed_box.visible = vis and (not map_mode)
	if alt_box_r != null:
		alt_box_r.visible = vis and (not map_mode)
	if toast_lbl != null:
		toast_lbl.visible = vis

	var show_flight_actions := vis and (not map_mode)
	if solar_btn != null:
		solar_btn.visible = show_flight_actions
	if rcs_btn != null:
		rcs_btn.visible = show_flight_actions and vessel.has_rcs
	if gear_btn != null:
		gear_btn.visible = show_flight_actions and vessel.has_landing_legs
	if comm_btn != null:
		comm_btn.visible = show_flight_actions and vessel.has_antennas
	if chute_btn != null:
		chute_btn.visible = show_flight_actions and vessel.has_parachutes
	if flag_btn != null:
		flag_btn.visible = show_flight_actions and vessel.state == RocketVessel.VesselState.LANDED and (not vessel.is_splashed)
	if g_panel != null and not show_flight_actions:
		g_panel.visible = false

	# Navball + Toroid SAS arch can be collapsed/expanded independently via its 3 o'clock edge arrow!
	var nav_allowed := vis and ((not map_mode) or vessel.state == RocketVessel.VesselState.FLYING)
	if navball_cluster != null:
		navball_cluster.visible = nav_allowed and (not _navball_collapsed)
	if navball_show_btn != null:
		navball_show_btn.visible = nav_allowed and _navball_collapsed

	# Stage card visible in Flight View, or in Map View while flying (unless hidden by Eye clean mode)
	for panel in _burn_panels:
		panel.visible = nav_allowed

	if map_overlay != null:
		map_overlay.visible = map_mode and vis
	if maneuver_planner != null:
		maneuver_planner.visible = vis and (not cinematic_camera_active)


func _toggle_map_view() -> void:
	SoundManager.play_sfx("click", -8.0)
	map_mode = not map_mode
	map_view.set_active(map_mode)
	map_focus_bar.visible = false # Superseded cleanly by KSP MapOverlay & slide-down MENU!
	if map_overlay != null:
		map_overlay.set_map_active(map_mode)
	if map_mode:
		toast_lbl.text = "" # the launch pad hint does not belong on the chart
		map_view.focus_body(dominant_body.id if dominant_body.id != "solis" else "solis")
		if map_overlay != null:
			map_overlay._refresh_focus_label()
		map_btn.text = "BACK TO SHIP  M"
	else:
		flight_camera.make_current()
		map_btn.text = "MAP VIEW  M"
	_apply_hud_visibility()


func _change_warp(dir: int) -> void:
	var next_i := clampi(warp_index + dir, 0, WARP_LEVELS.size() - 1)
	if next_i > 0:
		if vessel.state == RocketVessel.VesselState.CRASHED:
			return
		if vessel.state == RocketVessel.VesselState.FLYING \
				and (vessel.current_atmo_density > 0.004 or vessel.current_altitude_agl < 950.0):
			_show_toast("Cannot Time Warp inside atmosphere or below 950m!")
			return
		if vessel.throttle > 0.01 or vessel.active_thrust_kn > 0.5:
			vessel.throttle = 0.0
			if vessel.active_thrust_kn > 0.5:
				_show_toast("Wait for active SRB boosters to burn out before Time Warp!")
				return
	warp_index = next_i
	if warp_bar != null:
		warp_bar.set_index(warp_index)
	SoundManager.play_sfx("click", -10.0, 1.0 + float(warp_index) * 0.08)


func _force_realtime_warp() -> void:
	if warp_index != 0:
		warp_index = 0


func _run_solar_and_science() -> void:
	if vessel.has_solar_panels:
		vessel.toggle_solar()
	# Authentic KSP auto-unfold antenna on science transmission when safely outside dense high-Q atmosphere!
	if vessel.has_antennas and vessel.intact_antenna_count > 0 and not vessel.antennas_deployed and vessel.current_dyn_pressure_kpa < 1.5:
		vessel.toggle_antennas()
	var zone := "surface" if vessel.state == RocketVessel.VesselState.LANDED else ("low_space" if vessel.current_altitude_asl < dominant_body.radius else "high_space")
	var scan_key := "%s_%s" % [dominant_body.id, zone]
	var base_pts: float = 35.0 if zone == "surface" else 20.0
	var dish_mult: float = vessel.get_best_science_multiplier()
	var tx_note: String = ""
	if vessel.comm_occluded:
		dish_mult = 1.0
		tx_note = " (Link OCCLUDED — stored locally!)"
	elif vessel.has_antennas and vessel.intact_antenna_count > 0 and (vessel.antennas_deployed or vessel.antenna_anim > 0.45):
		var ec_ok: bool = vessel.consume_transmission_ec(10.0)
		var sig_k: float = clampf(vessel.comm_signal_strength, 0.25, 1.0) if ec_ok else 0.5
		dish_mult = 1.0 + (dish_mult - 1.0) * sig_k
		tx_note = " (CommNet %d%% Bonus!)" % int(round(vessel.comm_signal_strength * 100.0)) if ec_ok else " (Low EC — partial transmit)"
	elif vessel.has_science_dish:
		tx_note = " (Science Bay Bonus!)"
	var reward: float = round(base_pts * dominant_body.science_multiplier * dish_mult)
	var earned := GameState.record_science_scan(scan_key, reward)
	SoundManager.play_sfx("science", -5.0)
	if earned > 0.0:
		_show_toast("Science Scan Complete (%s %s): +%.0f Science!%s" % [
			dominant_body.display_name, zone.replace("_", " ").capitalize(), earned, tx_note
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
	var flag_dir := (up + side * (7.2 / maxf(b.radius, 500.0))).normalized()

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
	var splashed := vessel.is_splashed
	modal_title.text = ("SPLASHDOWN ON %s!" if splashed else "SAFE LANDING ON %s!") % body.display_name.to_upper()
	modal_title.add_theme_color_override("font_color", Color(0.32, 0.88, 1.0) if splashed else Color(0.42, 1.0, 0.62))
	modal_flag_btn.visible = not splashed
	modal_continue_btn.visible = true
	modal_body.text = (
		("Splashdown Speed: " if splashed else "Touchdown Speed: ") + "[b]%.2f m/s[/b]\n" % impact_speed
		+ "World: [b]%s[/b] (%s)\n" % [body.display_name, body.subtitle]
		+ "Surface Gravity: [b]%.2f m/s²[/b]\n" % body.gravity_surface
		+ "Remaining Delta-V: [b]%.0f m/s[/b]\n\n" % vessel.remaining_dv
		+ ("[color=#52f5c4][b]NEW MILESTONE UNLOCKED! +%.0f Science Points![/b][/color]" % reward if first_time else ("Floating safely on %s's ocean! Scan or fire engines to take off again!" if splashed else "Welcome back to %s! You can Plant a Flag, Scan, or Take Off again!") % body.display_name)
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


static func _fmt_eta(sec: float) -> String:
	var a := int(maxf(sec, 0.0))
	if a >= 3600:
		return "%dh%02dm" % [a / 3600, (a / 60) % 60]
	if a >= 60:
		return "%dm%02ds" % [a / 60, a % 60]
	return "%ds" % a


func _setup_local_belt_field() -> void:
	_belt_field = MultiMeshInstance3D.new()
	_belt_field.name = "LocalBeltField"
	_belt_field.visible = false
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var rock := SphereMesh.new()
	rock.radius = 1.0
	rock.height = 1.5
	rock.radial_segments = 7
	rock.rings = 4
	mm.mesh = rock
	mm.instance_count = 88
	_belt_field.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	_belt_field.material_override = mat
	_belt_field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_belt_field)


func _update_local_belt_field() -> void:
	if _belt_field == null or map_mode or hide_worlds_for_transit or solar.belts.is_empty():
		if _belt_field != null:
			_belt_field.visible = false
		return
	var r_sun: float = OrbitalMath.len64(vessel.pos_d)
	var active_belt: Dictionary = {}
	for b in solar.belts:
		if r_sun >= float(b.get("inner_m", 0.0)) and r_sun <= float(b.get("outer_m", 0.0)):
			active_belt = b
			break
	if active_belt.is_empty():
		_belt_field.visible = false
		return

	_belt_field.visible = true
	var kind: String = str(active_belt.get("kind", "rocky_belt"))
	var cell: float = 420.0
	var mm := _belt_field.multimesh
	var base_col: Color = active_belt.get("color", Color(0.55, 0.48, 0.42))
	var hi_col: Color = active_belt.get("speck_color", Color(0.88, 0.84, 0.78))
	var mat := _belt_field.material_override as StandardMaterial3D
	if _belt_field_kind != kind:
		_belt_field_kind = kind
		mat.roughness = 0.35 if kind == "cold_ring" else 0.90
		mat.metallic = 0.12 if kind == "rocky_belt" else 0.05
	var ox: float = fposmod(origin_d[0], cell)
	var oy: float = fposmod(origin_d[1], cell)
	var oz: float = fposmod(origin_d[2], cell)
	for i in mm.instance_count:
		var h1: float = fposmod(sin(float(i) * 127.1 + 1.3) * 43758.5, 1.0)
		var h2: float = fposmod(sin(float(i) * 311.7 + 4.7) * 43758.5, 1.0)
		var h3: float = fposmod(sin(float(i) * 74.7 + 9.1) * 43758.5, 1.0)
		var px: float = fposmod(h1 * cell - ox + cell * 0.5, cell) - cell * 0.5
		var py: float = fposmod(h2 * cell - oy + cell * 0.5, cell) - cell * 0.5
		var pz: float = fposmod(h3 * cell - oz + cell * 0.5, cell) - cell * 0.5
		var pos := Vector3(px, py, pz)
		if pos.length() < 26.0:
			pos = pos.normalized() * 32.0
		var sc: float = 0.8 + h3 * 5.2
		var rot_b := Basis.from_euler(Vector3(h1 * TAU, h2 * TAU + sim_time * 0.05, h3 * TAU))
		mm.set_instance_transform(i, Transform3D(rot_b.scaled(Vector3(sc, sc * 0.72, sc * 1.18)), pos))
		mm.set_instance_color(i, base_col.lerp(hi_col, h2 * 0.75))
