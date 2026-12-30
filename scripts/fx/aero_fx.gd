class_name AeroFX
extends Node3D

## Complete Aerospace Air-Resistance & Wind-Friction Heating VFX System:
##   1. Prandtl-Glauert Transonic Mach Vapor Cone ("batas er badha" — Mach 0.72..2.0 white mist collar!)
##   2. Dual-Layer Hypersonic Wind-Friction Aerodynamic Heating Fire & Reentry Plasma
##      - Layer 0: Incandescent white-yellow bow-shock stagnation cap hugging windward nose/flank/shield
##      - Layer 1: Swept roaring turbulent amber -> crimson -> violet friction fire wrapping the pitched hull!
##   3. Dynamic Flickering Aero-Heating OmniLight3D illuminating the rocket skin & boosters in fiery orange
##   4. High-Speed Airflow Slipstream Wind Streaks + Glowing Hypersonic Friction Ember Sparks!
## Root node stays locked at Basis.IDENTITY in vessel-local space; dedicated hull-anchored sub-pivots
## keep vapor collar, bow shock, friction fire & wind streaks glued to the rocket at ANY pitch or AoA!

var _vapor_pivot: Node3D
var _vapor_mesh: MeshInstance3D
var _vapor_mat: ShaderMaterial
var _vapor_booster_mesh: MeshInstance3D

var _shock_pivot: Node3D
var _bow_cap_mesh: MeshInstance3D
var _bow_cap_mat: ShaderMaterial
var _fire_wake_mesh: MeshInstance3D
var _fire_wake_mat: ShaderMaterial

var _heat_light: OmniLight3D
var _wind_pivot: Node3D
var _wind_streaks: GPUParticles3D
var _wind_mat: StandardMaterial3D
var _friction_sparks: GPUParticles3D

var _vessel_radius: float = 1.25
var _max_radius: float = 1.65
var _vessel_length: float = 9.0
var _top_y: float = 5.0
var _bot_y: float = -3.0

var _base_collar_scale: Vector3 = Vector3.ONE
var _base_shock_r: float = 1.2
var _base_cap_y: float = 1.0
var _base_wake_len: float = 1.6

static var _streak_tex: ImageTexture = null


static func _get_streak_texture() -> ImageTexture:
	if _streak_tex != null:
		return _streak_tex
	var w := 16
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cx := (w - 1) * 0.5
	var cy := (h - 1) * 0.5
	for y in range(h):
		for x in range(w):
			var dx := absf(x - cx) / cx
			var dy := absf(y - cy) / cy
			var a := pow(clampf(1.0 - dx, 0.0, 1.0), 2.2) * pow(clampf(1.0 - dy, 0.0, 1.0), 1.4)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_streak_tex = ImageTexture.create_from_image(img)
	return _streak_tex


## Builds a sculpted surface of revolution from profile points [(radius, y_norm_0_to_1), ...]
## where u = 0 is the leading shock lip (+Y) and u = 1 is the trailing skirt (-Y).
func _build_lathe_mesh(profile: Array, segs: int = 32) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := profile.size()
	var grid: Array[Array] = []
	for ir in range(rings):
		var pr: float = float(profile[ir][0])
		var py: float = float(profile[ir][1])
		var u_v: float = float(ir) / float(rings - 1)
		var row: Array = []
		for s in range(segs + 1):
			var ang := TAU * float(s) / float(segs)
			row.append([Vector3(cos(ang) * pr, py, sin(ang) * pr), Vector2(float(s) / float(segs), u_v)])
		grid.append(row)

	for ir in range(rings - 1):
		for s in range(segs):
			var p00 = grid[ir][s]
			var p10 = grid[ir][s + 1]
			var p01 = grid[ir + 1][s]
			var p11 = grid[ir + 1][s + 1]
			st.set_uv(p00[1]); st.add_vertex(p00[0])
			st.set_uv(p10[1]); st.add_vertex(p10[0])
			st.set_uv(p01[1]); st.add_vertex(p01[0])
			st.set_uv(p10[1]); st.add_vertex(p10[0])
			st.set_uv(p11[1]); st.add_vertex(p11[0])
			st.set_uv(p01[1]); st.add_vertex(p01[0])
	st.generate_normals()
	return st.commit()


## Builds a silky-smooth crossed-quad streak ribbon mesh (visible from EVERY camera angle, zero thin edge-on disappearance!)
func _build_cross_streak_mesh(width: float, length: float, mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var hl := length * 0.5
	for plane_i in 2:
		var a := Vector3(-hw,  hl, 0.0) if plane_i == 0 else Vector3(0.0,  hl, -hw)
		var b := Vector3( hw,  hl, 0.0) if plane_i == 0 else Vector3(0.0,  hl,  hw)
		var c := Vector3(-hw, -hl, 0.0) if plane_i == 0 else Vector3(0.0, -hl, -hw)
		var d := Vector3( hw, -hl, 0.0) if plane_i == 0 else Vector3(0.0, -hl,  hw)
		st.set_uv(Vector2(0, 0)); st.add_vertex(a)
		st.set_uv(Vector2(1, 0)); st.add_vertex(b)
		st.set_uv(Vector2(0, 1)); st.add_vertex(c)
		st.set_uv(Vector2(1, 0)); st.add_vertex(b)
		st.set_uv(Vector2(1, 1)); st.add_vertex(d)
		st.set_uv(Vector2(0, 1)); st.add_vertex(c)
	st.generate_normals()
	var am := st.commit()
	am.surface_set_material(0, mat)
	return am


## Builds an orthonormal basis whose +Y aligns with `up_dir` and whose +Z aligns with the projection
## of the rocket's longitudinal +Y axis onto the cross-flow plane (so pitched elongation wraps the hull!).
static func _basis_from_air_and_hull(up_dir: Vector3) -> Basis:
	var ay := up_dir.normalized() if up_dir.length_squared() > 1e-6 else Vector3.UP
	var hull_proj := Vector3.UP - ay * ay.y
	var az: Vector3
	if hull_proj.length_squared() > 1e-4:
		az = hull_proj.normalized()
	else:
		var fallback := Vector3.FORWARD if absf(ay.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
		az = (fallback - ay * fallback.dot(ay)).normalized()
	var ax := ay.cross(az).normalized()
	az = ax.cross(ay).normalized()
	return Basis(ax, ay, az)


func setup() -> void:
	name = "AeroFrictionFX"
	basis = Basis.IDENTITY

	# Dedicated hull-anchored pivots (root stays Basis.IDENTITY so pitching NEVER swings FX off the rocket!)
	_vapor_pivot = Node3D.new()
	_vapor_pivot.name = "MachVaporPivot"
	add_child(_vapor_pivot)

	_shock_pivot = Node3D.new()
	_shock_pivot.name = "AeroShockPivot"
	add_child(_shock_pivot)

	_wind_pivot = Node3D.new()
	_wind_pivot.name = "AeroWindPivot"
	add_child(_wind_pivot)

	# 1. Silky 24-Ring Sculpted Prandtl-Glauert Transonic Mach Vapor Cone (soft fluffy rounded cloud collar!)
	var vapor_prof: Array = []
	for i in range(24):
		var u := float(i) / 23.0
		var r := 0.78 + 1.55 * pow(u, 0.62)
		var y := 0.24 - 2.10 * pow(u, 1.15)
		vapor_prof.append([r, y])
	var vapor_am := _build_lathe_mesh(vapor_prof, 40)
	_vapor_mat = ShaderMaterial.new()
	_vapor_mat.shader = load("res://assets/shaders/mach_vapor_cone.gdshader")

	_vapor_mesh = MeshInstance3D.new()
	_vapor_mesh.name = "MachVaporCollarMain"
	_vapor_mesh.mesh = vapor_am
	_vapor_mesh.material_override = _vapor_mat
	_vapor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vapor_mesh.visible = false
	_vapor_pivot.add_child(_vapor_mesh)

	_vapor_booster_mesh = MeshInstance3D.new()
	_vapor_booster_mesh.name = "MachVaporCollarBooster"
	_vapor_booster_mesh.mesh = vapor_am
	_vapor_booster_mesh.material_override = _vapor_mat
	_vapor_booster_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vapor_booster_mesh.visible = false
	_vapor_pivot.add_child(_vapor_booster_mesh)

	# 2. Layer 0: Silky 26-Ring Parabolic Bow-Shock Stagnation Cap (ZERO polygon corners!)
	var cap_prof: Array = []
	for i in range(26):
		var u := float(i) / 25.0
		var r := 0.05 + 1.62 * pow(u, 0.52)
		var y := 0.56 - 2.85 * pow(u, 1.28)
		cap_prof.append([r, y])
	_bow_cap_mat = ShaderMaterial.new()
	_bow_cap_mat.shader = load("res://assets/shaders/reentry_plasma.gdshader")
	_bow_cap_mat.set_shader_parameter("layer_mode", 0.0)
	_bow_cap_mesh = MeshInstance3D.new()
	_bow_cap_mesh.name = "AeroBowShockCap"
	_bow_cap_mesh.mesh = _build_lathe_mesh(cap_prof, 44)
	_bow_cap_mesh.material_override = _bow_cap_mat
	_bow_cap_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bow_cap_mesh.visible = false
	_shock_pivot.add_child(_bow_cap_mesh)

	# 3. Layer 1: Silky 32-Ring Swept Turbulent Wind-Friction Fire & Plasma Wake (100% smooth liquid fire!)
	var wake_prof: Array = []
	for i in range(32):
		var u := float(i) / 31.0
		var r := 0.12 + 1.98 * pow(u, 0.44) * (1.0 + 0.12 * u)
		var y := 0.52 - 7.15 * pow(u, 1.18)
		wake_prof.append([r, y])
	_fire_wake_mat = ShaderMaterial.new()
	_fire_wake_mat.shader = load("res://assets/shaders/reentry_plasma.gdshader")
	_fire_wake_mat.set_shader_parameter("layer_mode", 1.0)
	_fire_wake_mesh = MeshInstance3D.new()
	_fire_wake_mesh.name = "AeroFrictionFireWake"
	_fire_wake_mesh.mesh = _build_lathe_mesh(wake_prof, 44)
	_fire_wake_mesh.material_override = _fire_wake_mat
	_fire_wake_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fire_wake_mesh.visible = false
	_shock_pivot.add_child(_fire_wake_mesh)

	# 4. Dynamic Flickering Aero-Heating OmniLight3D (casts fiery orange plasma light directly across rocket hull!)
	_heat_light = OmniLight3D.new()
	_heat_light.name = "AeroHeatPlasmaLight"
	_heat_light.light_color = Color(1.0, 0.46, 0.10)
	_heat_light.light_energy = 0.0
	_heat_light.omni_range = 32.0
	_heat_light.omni_attenuation = 1.15
	_heat_light.position = Vector3(0.0, 0.55, 0.0)
	_shock_pivot.add_child(_heat_light)

	# 5. High-Speed Airflow Slipstream Wind Streaks (visceral "batas er badha" air rush at high dynamic pressure!)
	_wind_streaks = GPUParticles3D.new()
	_wind_streaks.name = "AeroWindStreaks"
	_wind_streaks.amount = 44
	_wind_streaks.lifetime = 0.36
	_wind_streaks.emitting = false
	_wind_streaks.local_coords = true
	_wind_streaks.visibility_aabb = AABB(Vector3(-16, -24, -16), Vector3(32, 40, 32))

	var wpm := ParticleProcessMaterial.new()
	wpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	wpm.emission_ring_radius = 2.6
	wpm.emission_ring_inner_radius = 0.9
	wpm.emission_ring_height = 2.0
	wpm.emission_ring_axis = Vector3(0, 1, 0)
	wpm.direction = Vector3(0, -1, 0)
	wpm.spread = 3.5
	wpm.initial_velocity_min = 24.0
	wpm.initial_velocity_max = 42.0
	wpm.gravity = Vector3.ZERO
	wpm.scale_min = 0.75
	wpm.scale_max = 1.45
	var wr := GradientTexture1D.new()
	var wg := Gradient.new()
	wg.offsets = PackedFloat32Array([0.0, 0.25, 0.75, 1.0])
	wg.colors = PackedColorArray([
		Color(1, 1, 1, 0.0),
		Color(1, 1, 1, 0.65),
		Color(1, 1, 1, 0.45),
		Color(1, 1, 1, 0.0),
	])
	wr.gradient = wg
	wpm.color_ramp = wr
	_wind_streaks.process_material = wpm

	_wind_mat = StandardMaterial3D.new()
	_wind_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wind_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_wind_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_wind_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_wind_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_wind_mat.vertex_color_use_as_albedo = true
	_wind_mat.albedo_texture = _get_streak_texture()
	_wind_mat.albedo_color = Color(0.88, 0.95, 1.0, 0.42)
	_wind_streaks.draw_pass_1 = _build_cross_streak_mesh(0.11, 3.8, _wind_mat)
	_wind_pivot.add_child(_wind_streaks)

	# 6. Glowing White-Hot Hypersonic Friction Ember Sparks peeling off the bow shock!
	_friction_sparks = GPUParticles3D.new()
	_friction_sparks.name = "AeroFrictionSparks"
	_friction_sparks.amount = 56
	_friction_sparks.lifetime = 0.55
	_friction_sparks.emitting = false
	_friction_sparks.local_coords = true
	_friction_sparks.position = Vector3(0.0, 0.14, 0.0)
	_friction_sparks.visibility_aabb = AABB(Vector3(-14, -24, -14), Vector3(28, 36, 28))

	var fpm := ParticleProcessMaterial.new()
	fpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	fpm.emission_ring_radius = 1.45
	fpm.emission_ring_inner_radius = 0.35
	fpm.emission_ring_height = 0.6
	fpm.emission_ring_axis = Vector3(0, 1, 0)
	fpm.direction = Vector3(0, -1, 0)
	fpm.spread = 16.0
	fpm.initial_velocity_min = 18.0
	fpm.initial_velocity_max = 36.0
	fpm.gravity = Vector3.ZERO
	fpm.scale_min = 0.45
	fpm.scale_max = 1.05
	var fr := GradientTexture1D.new()
	var fg := Gradient.new()
	fg.offsets = PackedFloat32Array([0.0, 0.25, 0.65, 1.0])
	fg.colors = PackedColorArray([
		Color(1.0, 0.98, 0.84, 1.0),
		Color(1.0, 0.62, 0.14, 0.95),
		Color(1.0, 0.24, 0.04, 0.65),
		Color(0.85, 0.10, 0.12, 0.0),
	])
	fr.gradient = fg
	fpm.color_ramp = fr
	_friction_sparks.process_material = fpm

	var fdraw := StandardMaterial3D.new()
	fdraw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fdraw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fdraw.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fdraw.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	fdraw.cull_mode = BaseMaterial3D.CULL_DISABLED
	fdraw.vertex_color_use_as_albedo = true
	fdraw.albedo_texture = _get_streak_texture()
	_friction_sparks.draw_pass_1 = _build_cross_streak_mesh(0.14, 2.2, fdraw)
	_shock_pivot.add_child(_friction_sparks)


## Adapts bow-shock, Mach vapor cone & wind-friction fire envelope cleanly to current vessel dimensions (unscaled local units).
func fit_to_vessel(core_radius: float, max_radius: float, top_y: float, bot_y: float) -> void:
	_vessel_radius = maxf(core_radius, 0.55)
	_max_radius = maxf(max_radius, _vessel_radius)
	_top_y = top_y
	_bot_y = bot_y
	_vessel_length = maxf(top_y - bot_y, 1.8)

	# Upper Prandtl-Glauert fluffy condensation collar sits cleanly on the upper interstage / fairing waist
	var collar_r := clampf(core_radius * 1.18, 0.65, 2.2)
	_base_collar_scale = Vector3(collar_r, clampf(_vessel_length * 0.15, 0.55, 1.6), collar_r)
	_vapor_mesh.scale = _base_collar_scale
	_vapor_mesh.position = Vector3.ZERO
	_vapor_pivot.position = Vector3(0.0, top_y - _vessel_length * 0.28, 0.0)

	# Keep single clean iconic waist condensation cone
	_vapor_booster_mesh.set_meta("enabled_for_ship", false)

	# Bow-shock cap & swept friction fire wake scale proportionally to vessel silhouette!
	_base_shock_r = clampf(lerpf(core_radius, _max_radius, 0.58) * 1.08, 0.72, 2.8)
	_base_cap_y = clampf(_base_shock_r * 0.92, 0.65, 1.9)
	_base_wake_len = clampf(_vessel_length * 0.24, 0.75, 2.4)
	_bow_cap_mesh.scale = Vector3(_base_shock_r, _base_cap_y, _base_shock_r)
	_bow_cap_mesh.position = Vector3.ZERO
	_fire_wake_mesh.scale = Vector3(_base_shock_r * 1.12, _base_wake_len, _base_shock_r * 1.12)
	_fire_wake_mesh.position = Vector3.ZERO

	_shock_pivot.position = Vector3(0.0, top_y * 0.95, 0.0)
	_wind_pivot.position = Vector3(0.0, top_y * 0.75 + 1.0, 0.0)
	_wind_streaks.position = Vector3.ZERO


## Inspection helpers (in vessel-local unscaled coordinates) used by automated alignment tests.
func get_vapor_local_pos() -> Vector3:
	return _vapor_pivot.position if _vapor_pivot != null else Vector3.ZERO


func get_stagnation_local_pos() -> Vector3:
	return _shock_pivot.position if _shock_pivot != null else Vector3.ZERO


func get_wind_local_pos() -> Vector3:
	return _wind_pivot.position if _wind_pivot != null else Vector3.ZERO


func update_aero(local_air_dir: Vector3, vapor_intensity: float, fire_intensity: float,
		thermal_blend: float, dyn_q_kpa: float, engine_thrust_frac: float) -> void:
	# Root ALWAYS stays aligned to vessel hull so child pivots never swing off the rocket on pitch/AoA!
	basis = Basis.IDENTITY

	var any_active := (vapor_intensity > 0.015) or (fire_intensity > 0.015) or (dyn_q_kpa > 2.0)
	visible = any_active
	if not any_active:
		_vapor_mesh.visible = false
		_vapor_booster_mesh.visible = false
		_bow_cap_mesh.visible = false
		_fire_wake_mesh.visible = false
		_heat_light.light_energy = 0.0
		_wind_streaks.emitting = false
		_friction_sparks.emitting = false
		return

	var t_s: float = Time.get_ticks_msec() * 0.001
	var air_up := local_air_dir.normalized() if local_air_dir.length_squared() > 0.001 else Vector3.UP
	var lat := Vector3(air_up.x, 0.0, air_up.z)
	var sin_aoa := lat.length()
	var is_retro := air_up.y < -0.25

	var y_mid := (_top_y + _bot_y) * 0.5
	var half_len := maxf((_top_y - _bot_y) * 0.5, 0.5)

	# --- A. TRUE WINDWARD STAGNATION ANCHOR ON ROCKET HULL CYLINDER ---
	# Smoothly tracks nose tip (0° prograde) -> windward upper nose/shoulder (30-60° pitch)
	# -> windward mid-fuselage (90° broadside) -> heat shield (180° retrograde)!
	var y_blend: float = clampf(air_up.y / maxf(absf(air_up.y) + sin_aoa * 0.24, 0.001), -1.0, 1.0)
	var stag_y: float = y_mid + y_blend * half_len * 0.95
	var eff_hull_r: float = lerpf(_vessel_radius, _max_radius, clampf(sin_aoa * 0.35, 0.0, 0.35))
	var stag_xz: Vector3 = (lat / sin_aoa) * (eff_hull_r * clampf(sin_aoa * 0.78, 0.0, 0.78)) if sin_aoa > 1e-4 else Vector3.ZERO
	_shock_pivot.position = Vector3(stag_xz.x, stag_y, stag_xz.z)
	_shock_pivot.basis = _basis_from_air_and_hull(air_up)

	# Sleek aerodynamic plasma wrap along pitched hull projection (+Z of _shock_pivot) without bloated skirt flare!
	var body_stretch: float = 1.0 + sin_aoa * clampf((_vessel_length * 0.10) / maxf(_base_shock_r, 0.65), 0.18, 0.56)
	var wake_y_scale: float = _base_wake_len * lerpf(1.0, 0.78, sin_aoa)
	_bow_cap_mesh.scale = Vector3(_base_shock_r * (1.0 + 0.06 * sin_aoa), _base_cap_y * lerpf(1.0, 0.85, sin_aoa), _base_shock_r * body_stretch)
	_fire_wake_mesh.scale = Vector3(_base_shock_r * 1.02 * (1.0 + 0.06 * sin_aoa), wake_y_scale, _base_shock_r * 1.04 * body_stretch)

	# --- B. HULL-ANCHORED MACH VAPOR COLLAR (STAYS LOCKED ON ROCKET WAIST AT ALL PITCH ANGLES!) ---
	var waist_y: float = (_bot_y + _vessel_length * 0.26) if is_retro else (_top_y - _vessel_length * 0.28)
	_vapor_pivot.position = Vector3(0.0, waist_y, 0.0)
	var axial_dir := Vector3.DOWN if is_retro else Vector3.UP
	var collar_up := axial_dir.lerp(air_up, 0.36).normalized()
	_vapor_pivot.basis = _basis_from_air_and_hull(collar_up)
	var collar_widen: float = 1.0 + 0.18 * sin_aoa
	_vapor_mesh.scale = Vector3(_base_collar_scale.x * collar_widen, _base_collar_scale.y, _base_collar_scale.z * (1.0 + 0.30 * sin_aoa))

	# --- C. HULL-CENTERED SLIPSTREAM WIND STREAKS ---
	# Always spawns just upstream of the actual rocket silhouette and streams straight across the hull along -air_up!
	var upstream_d: float = half_len * (0.78 * absf(air_up.y) + 0.32 * sin_aoa) + _vessel_radius * 0.65 + 1.15
	_wind_pivot.position = Vector3(0.0, y_mid, 0.0) + air_up * upstream_d
	_wind_pivot.basis = _shock_pivot.basis

	# 1. Transonic Prandtl-Glauert Vapor Cone (fades out gracefully as wind-friction fire takes over!)
	var eff_vapor := clampf(vapor_intensity * (1.0 - thermal_blend * 0.80), 0.0, 1.0)
	_vapor_mesh.visible = eff_vapor > 0.015
	_vapor_booster_mesh.visible = _vapor_mesh.visible and bool(_vapor_booster_mesh.get_meta("enabled_for_ship", false)) and (not is_retro)
	if _vapor_mesh.visible:
		_vapor_mat.set_shader_parameter("intensity", eff_vapor)
		_vapor_mat.set_shader_parameter("time_s", t_s)
		_vapor_mat.set_shader_parameter("engine_glow", clampf(engine_thrust_frac * 0.85 + 0.15, 0.0, 1.0))

	# 2. Hypersonic Wind-Friction Aerodynamic Heating Fire (Bow Cap + Swept Turbulent Wake!)
	var eff_fire := clampf(fire_intensity, 0.0, 1.0)
	_bow_cap_mesh.visible = eff_fire > 0.015
	_fire_wake_mesh.visible = eff_fire > 0.025
	if _bow_cap_mesh.visible:
		_bow_cap_mat.set_shader_parameter("intensity", eff_fire)
		_bow_cap_mat.set_shader_parameter("thermal_blend", thermal_blend)
		_bow_cap_mat.set_shader_parameter("time_s", t_s)
		_fire_wake_mat.set_shader_parameter("intensity", eff_fire)
		_fire_wake_mat.set_shader_parameter("thermal_blend", thermal_blend)
		_fire_wake_mat.set_shader_parameter("time_s", t_s)

	# 3. Flickering Dynamic Plasma Firelight illuminating the rocket skin & boosters!
	if eff_fire > 0.03 and thermal_blend > 0.12:
		var flk := 0.82 + 0.14 * sin(t_s * 29.0) + 0.10 * cos(t_s * 47.0)
		_heat_light.light_energy = 16.5 * eff_fire * thermal_blend * flk
		_heat_light.light_color = Color(1.0, 0.42, 0.08).lerp(Color(1.0, 0.72, 0.30), clampf(eff_fire * 0.7, 0.0, 1.0))
	else:
		_heat_light.light_energy = 0.0

	# 4. High-Speed Airflow Slipstream Wind Streaks ("batas er badha" air rush!)
	var q_norm := clampf((dyn_q_kpa - 2.2) / 26.0, 0.0, 1.0)
	_wind_streaks.emitting = q_norm > 0.06
	if _wind_streaks.emitting:
		var wcol := Color(0.84, 0.93, 1.0, 0.14 + 0.34 * q_norm).lerp(
			Color(1.0, 0.54, 0.16, 0.25 + 0.45 * eff_fire),
			clampf(thermal_blend * eff_fire, 0.0, 1.0)
		)
		_wind_mat.albedo_color = wcol

	# 5. Glowing White-Hot Friction Ember Sparks peeling off the heated nose/flank/shield!
	_friction_sparks.emitting = (eff_fire > 0.18 and thermal_blend > 0.32)
