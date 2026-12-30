class_name SpaceCenter
extends RefCounted

## AAA Skyward Space Center Complex Assembler (Hangar-Level 2K PBR Graphics).
## - Instantiates 7 Blender 5.3 modular aerospace landmark complexes from `res://assets/models/env/base/`
## - Upgrades every surface (`SC_*`) to custom 2K PBR Godot spatial shaders sharing existing VRAM textures
## - Deep-skirted grounded roads, dual-track VAB Crawlerway, and single-draw-call MultiMesh streetlight & bollard arrays
## - Deep 4m concrete foundations on every structure so ZERO building or road floats over Terra's spherical curvature!

const PLANET_RADIUS := 12000.0
const BASE_DIR := "res://assets/models/env/base/"

var _tools := {}
var _shader_mats: Dictionary = {}
var _scene_cache: Dictionary = {}
var _pole_xforms: Array[Transform3D] = []
var _lamp_xforms: Array[Transform3D] = []
var _bollard_xforms: Array[Transform3D] = []


var _terra: CelestialBody = null
var _pad_r: float = 12000.0


static func build(terra: CelestialBody = null) -> Node3D:
	var sc := SpaceCenter.new()
	sc._terra = terra
	if terra != null:
		sc._pad_r = terra.get_surface_radius(CelestialBody.LAUNCHPAD_NORMAL)
	return sc._make()


## Exact Space Center paved/building exclusion test on Terra's +Y launch plateau.
## Used by PlanetGrass & boulder scatter so nothing ever grows through the launch pad, roads, or buildings.
static func is_paved_or_built(terra_dir: Vector3, planet_radius: float = PLANET_RADIUS, margin_m: float = 1.8) -> bool:
	if terra_dir.y < 0.9994:
		return false
	var p := Vector2(terra_dir.x * planet_radius, terra_dir.z * planet_radius)
	# 1. LC-39A Launch Pad concrete apron + 34m concrete ring road + outer bollards (R=38.8m)
	if p.length_squared() < (39.5 + margin_m) * (39.5 + margin_m):
		return true
	# 2. Dual-track VAB Crawlerway (16.5m wide)
	if _dist_to_seg_sq(p, Vector2(-32.0, 0.0), Vector2(-132.0, 0.0)) < (9.2 + margin_m) * (9.2 + margin_m):
		return true
	if _dist_to_seg_sq(p, Vector2(-132.0, 0.0), Vector2(-132.0, -30.0)) < (9.2 + margin_m) * (9.2 + margin_m):
		return true
	# 3. Paved Space Center roadways + concrete curbs (keeps -Z coastal ocean sunset horizon completely unobstructed!)
	var roads := [
		[Vector2(0.0,  34.0),     Vector2(0.0,  112.0),   5.4],
		[Vector2(-106.0, 112.0),  Vector2(106.0, 112.0),  5.4],
		[Vector2(118.0, -76.0),   Vector2(118.0, 32.0),   5.4],
		[Vector2(36.0, -14.0),    Vector2(102.0, -14.0),  4.9],
		[Vector2(24.0, 24.0),     Vector2(78.0, 64.0),    4.4],
		[Vector2(-24.0, 24.0),    Vector2(-66.0, 66.0),   4.4],
	]
	for r in roads:
		var hw: float = float(r[2]) + margin_m
		if _dist_to_seg_sq(p, r[0], r[1]) < hw * hw:
			return true
	# 4. Space Center building complexes & foundation aprons
	# Rectangular footprints: [center_x, center_z, half_x, half_z]
	var rects := [
		[-132.0,  -54.0, 34.0, 34.0], # VAB Complex + Crawler-Transporter apron
		[ 118.0,  -34.0, 28.0, 24.0], # Launch Control Center (LCC)
		[ -76.0,  134.0, 23.0, 21.0], # Payload Hangar West (South Avenue — unobstructed ocean behind pad!)
		[ -20.0,  136.0, 23.0, 21.0], # Payload Hangar Center
		[  36.0,  134.0, 23.0, 21.0], # Payload Hangar East
	]
	for rc in rects:
		if absf(p.x - rc[0]) < rc[2] + margin_m and absf(p.y - rc[1]) < rc[3] + margin_m:
			return true
	# Circular footprints: [center_x, center_z, radius]
	var discs := [
		[112.0, -82.0, 19.0], # ATC Radar Tower (far East flank)
		[ 86.0,  72.0, 27.0], # Cryo Tank Farm
		[-74.0,  76.0, 25.0], # Deep Space Tracking Station
		[ 66.0, -14.0, 22.0], # Fire Station, Watch Bunker & Helipad
	]
	for dc in discs:
		var rr: float = dc[2] + margin_m
		if p.distance_squared_to(Vector2(dc[0], dc[1])) < rr * rr:
			return true
	return false


static func _dist_to_seg_sq(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var denom := ab.length_squared()
	if denom < 1e-6:
		return p.distance_squared_to(a)
	var t := clampf((p - a).dot(ab) / denom, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


func _make() -> Node3D:
	_build_pbr_materials()
	_apron_and_crawlerway()
	_roads()

	var root := Node3D.new()
	root.name = "SpaceCenter"

	# 1. Grounded 2K PBR Roads, Crawlerway, Concrete Curbs & Markings
	for key in _tools:
		var node := MeshInstance3D.new()
		node.name = "Site_" + key
		node.mesh = _tools[key].commit()
		node.material_override = _get_road_material(key)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)

	# 2. 7 AAA Blender 5.3 Aerospace Space Center Complexes (each anchored 4m underground!)
	var complexes_root := Node3D.new()
	complexes_root.name = "ComplexBuildings"
	root.add_child(complexes_root)

	# Monumental 54m Exterior Vehicle Assembly Building (VAB) + Crawler-Transporter facing +Z Crawlerway!
	_spawn_complex(complexes_root, "base_vab_complex.glb",      Vector2(-132.0,  -54.0),   0.0, true)
	# Iconic 4-Story Slanted-Glass NASA Launch Control Center (LCC) + Crew Quarters facing -X Launch Pad!
	_spawn_complex(complexes_root, "base_launch_control.glb",   Vector2( 118.0,  -34.0),   0.0, true)
	# 38m Sculpted Aerospace Range Control & ATC Radar Tower w/ Geodesic Radome (far East flank)!
	_spawn_complex(complexes_root, "base_atc_radar_tower.glb",  Vector2( 112.0,  -82.0), -22.0, true)
	# 3x Ribbed Arched Payload Integration & Booster Processing Hangars along Southern Industrial Avenue
	# (keeps the northern -Z coastal ocean horizon behind the Launch Pad completely clear & scenic!)
	_spawn_complex(complexes_root, "base_payload_hangar.glb",   Vector2( -76.0,  134.0), 180.0, false)
	_spawn_complex(complexes_root, "base_payload_hangar.glb",   Vector2( -20.0,  136.0), 180.0, false)
	_spawn_complex(complexes_root, "base_payload_hangar.glb",   Vector2(  36.0,  134.0), 180.0, false)
	# Industrial Cryogenic LOX/LH2 Propellant Storage Farm (3x 12m Hortonspheres + Silos + Flare)!
	_spawn_complex(complexes_root, "base_cryo_tank_farm.glb",   Vector2(  86.0,   72.0), 145.0, false)
	# Deep Space Network (DSN) 18m Parabolic Tracking Dish & Twin Geodesic Radomes!
	_spawn_complex(complexes_root, "base_tracking_station.glb", Vector2( -74.0,   76.0),  35.0, false)
	# Launch Emergency Fire Station, Watch Bunker, Octagonal Helipad & Rescue Crash Tender!
	_spawn_complex(complexes_root, "base_helipad_bunker.glb",   Vector2(  66.0,  -14.0),  12.0, true)

	# 3. Single-Draw-Call MultiMesh Roadway Streetlight Masts & Safety Bollards!
	_build_site_furniture(root)
	return root


func _load_tex_safe(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _build_pbr_materials() -> void:
	var ti_orm := _load_tex_safe("res://assets/textures/capsules/T_Cap_Titanium_2K_ORM.png")
	var ti_nrm := _load_tex_safe("res://assets/textures/capsules/T_Cap_Titanium_2K_Normal.png")
	var imp_r := ti_orm if ti_orm != null else _load_tex_safe("res://assets/textures/T_MetalImperfection_Roughness.png")
	var imp_n := ti_nrm if ti_nrm != null else _load_tex_safe("res://assets/textures/T_MetalImperfection_Normal.png")
	var alu_n := _load_tex_safe("res://assets/textures/T_BrushedMetal_Normal.png")
	var alu_r := _load_tex_safe("res://assets/textures/T_BrushedMetal_Roughness.png")
	var grt_n := _load_tex_safe("res://assets/textures/T_Grating_Normal.png")
	var conc_ai := _load_tex_safe("res://assets/textures/T_ConcreteDetail_AI.png")
	if conc_ai == null:
		conc_ai = _load_tex_safe("res://assets/textures/T_HangarFloor_Albedo.png")
	var conc_scorch := _load_tex_safe("res://assets/textures/T_Concrete_Scorched.png")
	if conc_scorch == null:
		conc_scorch = conc_ai
	var conc_r := _load_tex_safe("res://assets/textures/T_HangarFloor_Roughness.png")
	var conc_n := _load_tex_safe("res://assets/textures/T_HangarFloor_Normal.png")

	# 1. Painted Aerospace Cladding & Architectural Panels (2K PBR w/ subtle panel wear & normal detail)
	var sh_paint := load("res://assets/shaders/pbr_painted_metal.gdshader") as Shader
	var paint_defs := {
		"SC_AeroWallWhite": [Color(0.86, 0.88, 0.90), 0.44, 0.14],
		"SC_CladdingSlate": [Color(0.24, 0.28, 0.34), 0.48, 0.22],
		"SC_AeroNavy":      [Color(0.12, 0.30, 0.56), 0.38, 0.16],
		"SC_AeroRed":       [Color(0.84, 0.17, 0.06), 0.38, 0.18],
		"SC_SafetyYellow":  [Color(0.95, 0.66, 0.04), 0.38, 0.20],
	}
	if sh_paint != null:
		for pkey in paint_defs:
			var pd: Array = paint_defs[pkey]
			var mp := ShaderMaterial.new()
			mp.shader = sh_paint
			mp.set_shader_parameter("paint_color", pd[0])
			mp.set_shader_parameter("paint_roughness", pd[1])
			mp.set_shader_parameter("wear_amount", pd[2])
			mp.set_shader_parameter("world_scale", 0.18)
			mp.set_shader_parameter("imperfection_tex", imp_r)
			mp.set_shader_parameter("normal_tex", imp_n)
			_shader_mats[pkey] = mp

	# 2. Structural Steel, Dark Forged Steel & Industrial Catwalk Grating
	var sh_steel := load("res://assets/shaders/pbr_metallic_steel.gdshader") as Shader
	if sh_steel != null:
		var m_st := ShaderMaterial.new()
		m_st.shader = sh_steel
		m_st.set_shader_parameter("base_steel_color", Color(0.30, 0.34, 0.40))
		m_st.set_shader_parameter("worn_edge_color", Color(0.64, 0.68, 0.74))
		m_st.set_shader_parameter("base_roughness", 0.42)
		m_st.set_shader_parameter("world_scale", 0.25)
		m_st.set_shader_parameter("imperfection_tex", imp_r)
		m_st.set_shader_parameter("normal_tex", imp_n)
		_shader_mats["SC_StructuralSteel"] = m_st

		var m_dk := ShaderMaterial.new()
		m_dk.shader = sh_steel
		m_dk.set_shader_parameter("base_steel_color", Color(0.13, 0.15, 0.19))
		m_dk.set_shader_parameter("worn_edge_color", Color(0.44, 0.48, 0.54))
		m_dk.set_shader_parameter("base_roughness", 0.46)
		m_dk.set_shader_parameter("world_scale", 0.25)
		m_dk.set_shader_parameter("imperfection_tex", imp_r)
		m_dk.set_shader_parameter("normal_tex", imp_n)
		_shader_mats["SC_DarkSteel"] = m_dk

		var m_gr := ShaderMaterial.new()
		m_gr.shader = sh_steel
		m_gr.set_shader_parameter("base_steel_color", Color(0.22, 0.25, 0.29))
		m_gr.set_shader_parameter("worn_edge_color", Color(0.56, 0.60, 0.65))
		m_gr.set_shader_parameter("base_roughness", 0.50)
		m_gr.set_shader_parameter("world_scale", 0.90)
		m_gr.set_shader_parameter("imperfection_tex", imp_r)
		m_gr.set_shader_parameter("normal_tex", grt_n)
		_shader_mats["SC_Grating"] = m_gr

	# 3. Brushed Aluminum Vaporizers, Cryo Ducts & Dish Feed Horns
	var sh_alu := load("res://assets/shaders/pbr_brushed_aluminum.gdshader") as Shader
	if sh_alu != null:
		var m_alu := ShaderMaterial.new()
		m_alu.shader = sh_alu
		m_alu.set_shader_parameter("aluminum_color", Color(0.75, 0.78, 0.83))
		m_alu.set_shader_parameter("base_roughness", 0.26)
		m_alu.set_shader_parameter("brushed_normal", alu_n)
		m_alu.set_shader_parameter("brushed_rough", alu_r)
		_shader_mats["SC_BrushedAlu"] = m_alu

	# 4. Weathered Architectural Concrete & Dark Plinth / Helipad Concrete
	var sh_conc := load("res://assets/shaders/pbr_concrete_floor.gdshader") as Shader
	if sh_conc != null:
		var m_conc := ShaderMaterial.new()
		m_conc.shader = sh_conc
		m_conc.set_shader_parameter("concrete_tint", Color(0.78, 0.77, 0.74))
		m_conc.set_shader_parameter("slab_size_m", 4.5)
		m_conc.set_shader_parameter("base_roughness", 0.74)
		m_conc.set_shader_parameter("detail_albedo", conc_ai)
		m_conc.set_shader_parameter("macro_roughness", conc_r)
		m_conc.set_shader_parameter("normal_tex", conc_n)
		_shader_mats["SC_Concrete"] = m_conc

		var m_dconc := ShaderMaterial.new()
		m_dconc.shader = sh_conc
		m_dconc.set_shader_parameter("concrete_tint", Color(0.56, 0.55, 0.53))
		m_dconc.set_shader_parameter("slab_size_m", 3.2)
		m_dconc.set_shader_parameter("base_roughness", 0.82)
		m_dconc.set_shader_parameter("detail_albedo", conc_scorch)
		m_dconc.set_shader_parameter("macro_roughness", conc_r)
		m_dconc.set_shader_parameter("normal_tex", conc_n)
		_shader_mats["SC_DarkConcrete"] = m_dconc

	# 5. Armored Blue-Tinted Observation Glass (LCC Firing Room, ATC Cab, VAB Clerestory)
	var sh_glass := load("res://assets/shaders/pbr_industrial_glass.gdshader") as Shader
	if sh_glass != null:
		var m_gl := ShaderMaterial.new()
		m_gl.shader = sh_glass
		m_gl.set_shader_parameter("glass_tint", Color(0.14, 0.38, 0.64, 0.42))
		m_gl.set_shader_parameter("glass_roughness", 0.08)
		_shader_mats["SC_ObsGlass"] = m_gl

	# 6. Rubber Tires & Crawler Tracks
	var sh_rub := load("res://assets/shaders/pbr_rubber_thermal.gdshader") as Shader
	if sh_rub != null:
		var m_rb := ShaderMaterial.new()
		m_rb.shader = sh_rub
		m_rb.set_shader_parameter("rubber_color", Color(0.06, 0.065, 0.07))
		m_rb.set_shader_parameter("base_roughness", 0.86)
		_shader_mats["SC_Rubber"] = m_rb

	# 7. Pulsing FAA Red Aviation Beacons, Amber Helipad/Portal Guides, LEDs & Mission Control Screens
	var sh_em := load("res://assets/shaders/pbr_warning_emissive.gdshader") as Shader
	if sh_em != null:
		var m_red := ShaderMaterial.new()
		m_red.shader = sh_em
		m_red.set_shader_parameter("emission_color", Color(1.0, 0.08, 0.03))
		m_red.set_shader_parameter("emission_energy", 7.0)
		m_red.set_shader_parameter("pulse_speed", 2.6)
		_shader_mats["SC_BeaconRed"] = m_red

		var m_amb := ShaderMaterial.new()
		m_amb.shader = sh_em
		m_amb.set_shader_parameter("emission_color", Color(1.0, 0.58, 0.04))
		m_amb.set_shader_parameter("emission_energy", 5.2)
		m_amb.set_shader_parameter("pulse_speed", 1.8)
		_shader_mats["SC_BeaconAmber"] = m_amb

		var m_led := ShaderMaterial.new()
		m_led.shader = sh_em
		m_led.set_shader_parameter("emission_color", Color(1.0, 0.96, 0.88))
		m_led.set_shader_parameter("emission_energy", 4.5)
		m_led.set_shader_parameter("pulse_speed", 0.0)
		_shader_mats["SC_WorkLED"] = m_led

		var m_dg := ShaderMaterial.new()
		m_dg.shader = sh_em
		m_dg.set_shader_parameter("emission_color", Color(0.18, 0.86, 1.0))
		m_dg.set_shader_parameter("emission_energy", 4.0)
		m_dg.set_shader_parameter("pulse_speed", 0.0)
		_shader_mats["SC_ControlGlow"] = m_dg


func _get_road_material(key: String) -> Material:
	if key == "concrete" and _shader_mats.has("SC_Concrete"):
		return _shader_mats["SC_Concrete"]
	if key == "crawler" and _shader_mats.has("SC_DarkConcrete"):
		return _shader_mats["SC_DarkConcrete"]
	if key == "paint" and _shader_mats.has("SC_SafetyYellow"):
		return _shader_mats["SC_SafetyYellow"]
	if key == "curb" and _shader_mats.has("SC_Concrete"):
		return _shader_mats["SC_Concrete"]

	var mat := StandardMaterial3D.new()
	if key == "road":
		mat.albedo_color = Color(0.76, 0.77, 0.79)
		mat.roughness = 0.86
		mat.metallic = 0.04
		var asp := _load_tex_safe("res://assets/textures/T_Asphalt_Albedo.png")
		if asp != null:
			mat.albedo_texture = asp
			mat.uv1_triplanar = true
			mat.uv1_scale = Vector3.ONE / 6.5
		var nrm := _load_tex_safe("res://assets/textures/T_HangarFloor_Normal.png")
		if nrm != null:
			mat.normal_enabled = true
			mat.normal_texture = nrm
			mat.normal_scale = 0.45
	else:
		mat.albedo_color = Color(0.56, 0.55, 0.52)
		mat.roughness = 0.82
	return mat


func _spawn_complex(parent: Node3D, fname: String, at: Vector2, rot_y_deg: float, cast_sh: bool) -> void:
	var full_p := BASE_DIR + fname
	if not _scene_cache.has(full_p):
		if not ResourceLoader.exists(full_p):
			push_warning("Missing Space Center complex GLB: " + full_p)
			return
		_scene_cache[full_p] = load(full_p)
	var packed = _scene_cache[full_p]
	if not (packed is PackedScene):
		return
	var inst := packed.instantiate() as Node3D
	inst.name = fname.replace(".glb", "")
	inst.position = Vector3(at.x, _ground(at.x, at.y), at.y)
	inst.rotation_degrees = Vector3(0.0, rot_y_deg, 0.0)
	_upgrade_complex_materials(inst, cast_sh)
	parent.add_child(inst)


func _upgrade_complex_materials(node: Node, cast_sh: bool) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var orig := mi.mesh.surface_get_material(si)
				if orig != null and _shader_mats.has(orig.resource_name):
					mi.set_surface_override_material(si, _shader_mats[orig.resource_name])
	for c in node.get_children():
		_upgrade_complex_materials(c, cast_sh)


func _ground(x: float, z: float) -> float:
	if _terra != null:
		var dir := Vector3(x, _pad_r, z).normalized()
		return dir.y * _terra.get_surface_radius(dir) - _pad_r
	return -(x * x + z * z) / (2.0 * PLANET_RADIUS)


func _add(key: String, mesh: Mesh, at: Vector3, basis := Basis.IDENTITY) -> void:
	if not _tools.has(key):
		_tools[key] = SurfaceTool.new()
		_tools[key].begin(Mesh.PRIMITIVE_TRIANGLES)
	_tools[key].append_from(mesh, 0, Transform3D(basis, at))


# Grounded strip whose base skirt extends 2.2m underground so ZERO road edge ever floats on Terra's curvature!
func _strip(key: String, from: Vector2, to: Vector2, width: float, top_lift: float, skirt_depth := 2.2) -> void:
	var run := to - from
	var pieces := maxi(1, int(ceil(run.length() / 12.0)))
	var yaw := atan2(-run.y, run.x)
	var seg_len := run.length() / pieces + 0.35
	for i in pieces:
		var mid := from + run * ((i + 0.5) / pieces)
		var box := BoxMesh.new()
		box.size = Vector3(seg_len, skirt_depth, width)
		var y_center := _ground(mid.x, mid.y) + top_lift - skirt_depth * 0.5
		_add(key, box, Vector3(mid.x, y_center, mid.y), Basis(Vector3.UP, yaw))


func _apron_and_crawlerway() -> void:
	# Grounded Reinforced Concrete Ring Road around LC-39A Pad (R = 34m) + Yellow Safety Perimeter Line (R = 29.5m)
	for i in 44:
		var a := TAU * i / 44.0
		var b := TAU * (i + 1) / 44.0
		var pa := Vector2(cos(a), sin(a))
		var pb := Vector2(cos(b), sin(b))
		_strip("concrete", pa * 34.0, pb * 34.0, 8.2, 0.06, 2.2)
		if i % 2 == 0:
			_strip("paint", pa * 29.6, pb * 29.6, 0.55, 0.11, 0.10)
		# Place tall roadway streetlight poles every 4th ring segment (11 ring lights around the pad!)
		if i % 4 == 0:
			_add_streetlight(pa * 38.8, a + PI)
		elif i % 2 == 1:
			_add_bollard(pa * 38.4)

	# Heavy 16m-wide Dual-Track NASA VAB Crawlerway linking LC-39A (-X ramp) straight to the 54m VAB Roll-Out Door!
	var cw_segs := [
		[Vector2(-32.0, 0.0), Vector2(-132.0, 0.0)],
		[Vector2(-132.0, 0.0), Vector2(-132.0, -30.0)],
	]
	for seg in cw_segs:
		var p0: Vector2 = seg[0]
		var p1: Vector2 = seg[1]
		var dir := (p1 - p0).normalized()
		var side := Vector2(-dir.y, dir.x)
		_strip("concrete", p0, p1, 16.5, 0.06, 2.4)
		# Twin darkened compacted-gravel Crawler-Transporter treadways + yellow safety curbs!
		for s in [-1.0, 1.0]:
			_strip("crawler", p0 + side * (s * 4.2), p1 + side * (s * 4.2), 4.2, 0.09, 0.12)
			_strip("paint",   p0 + side * (s * 7.6), p1 + side * (s * 7.6), 0.42, 0.11, 0.10)
		# Crawlerway floodlight masts every 28m along both shoulders!
		var steps := int(floor((p1 - p0).length() / 28.0))
		for k in range(1, steps + 1):
			var pt := p0 + dir * (k * 28.0)
			var ang := atan2(dir.y, dir.x)
			_add_streetlight(pt + side * 9.6, ang - PI * 0.5)
			_add_streetlight(pt - side * 9.6, ang + PI * 0.5)


func _roads() -> void:
	var lines := [
		[Vector2(0.0,   34.0),   Vector2(0.0,  112.0),   9.0],   # South Spine to Payload Hangars (keeps -Z ocean view pure!)
		[Vector2(-106.0, 112.0), Vector2(106.0, 112.0),  9.0],   # Southern Hangar Avenue
		[Vector2(118.0, -76.0),  Vector2(118.0, 32.0),   9.0],   # Launch Control Center & ATC Drive
		[Vector2(36.0, -14.0),   Vector2(102.0, -14.0),  8.0],   # Direct East Emergency / LCC Link past Helipad!
		[Vector2(24.0, 24.0),    Vector2(78.0, 64.0),    7.0],   # South-East Cryo Tank Farm Service Road
		[Vector2(-24.0, 24.0),   Vector2(-66.0, 66.0),   7.0],   # South-West Deep Space Tracking Station Road
	]
	for l in lines:
		var p0: Vector2 = l[0]
		var p1: Vector2 = l[1]
		var w: float = l[2]
		var run := p1 - p0
		var dir := run.normalized()
		var side := Vector2(-dir.y, dir.x)
		_strip("road", p0, p1, w, 0.28, 2.8)
		# Crisp raised concrete curbs along both edges of every road!
		for s in [-1.0, 1.0]:
			_strip("curb", p0 + side * (s * (w * 0.5 + 0.35)), p1 + side * (s * (w * 0.5 + 0.35)), 0.70, 0.36, 2.8)
		# Center yellow lane dashes
		var dashes := int(run.length() / 9.5)
		for i in dashes:
			var a := p0 + run * (float(i) / maxf(dashes, 1))
			_strip("paint", a, a + dir * 3.8, 0.32, 0.32, 0.08)
		# Streetlight masts every 32m along alternating sides
		var poles := int(floor(run.length() / 32.0))
		var ang := atan2(dir.y, dir.x)
		for k in range(1, poles + 1):
			var sgn := 1.0 if (k % 2 == 0) else -1.0
			var pt := p0 + dir * (k * 32.0) + side * (sgn * (w * 0.5 + 1.35))
			_add_streetlight(pt, ang - sgn * PI * 0.5)


func _add_streetlight(at: Vector2, yaw_rad: float) -> void:
	var gy := _ground(at.x, at.y)
	var b := Basis(Vector3.UP, yaw_rad)
	# Vertical gunmetal mast (7.2m tall, sunk 1.5m underground!)
	_pole_xforms.append(Transform3D(b.scaled(Vector3(0.24, 8.7, 0.24)), Vector3(at.x, gy + 2.85, at.y)))
	# Horizontal cantilevered luminaire arm + glowing warm LED head
	var arm_off := b * Vector3(1.05, 0.0, 0.0)
	_pole_xforms.append(Transform3D(b.scaled(Vector3(2.2, 0.16, 0.18)), Vector3(at.x, gy + 7.12, at.y) + arm_off))
	var lamp_off := b * Vector3(1.85, 0.0, 0.0)
	_lamp_xforms.append(Transform3D(b.scaled(Vector3(0.75, 0.14, 0.42)), Vector3(at.x, gy + 6.96, at.y) + lamp_off))


func _add_bollard(at: Vector2) -> void:
	var gy := _ground(at.x, at.y)
	_bollard_xforms.append(Transform3D(Basis.from_scale(Vector3(0.28, 1.35, 0.28)), Vector3(at.x, gy + 0.45, at.y)))


func _build_site_furniture(parent: Node3D) -> void:
	var box_mesh := BoxMesh.new()
	_spawn_multimesh(parent, "SiteStreetlightPoles", box_mesh, _pole_xforms, _shader_mats.get("SC_DarkSteel"))
	_spawn_multimesh(parent, "SiteStreetlightLEDs",  box_mesh, _lamp_xforms, _shader_mats.get("SC_WorkLED"))
	_spawn_multimesh(parent, "SiteSafetyBollards",   box_mesh, _bollard_xforms, _shader_mats.get("SC_SafetyYellow"))


func _spawn_multimesh(parent: Node3D, node_name: String, mesh: Mesh, xforms: Array[Transform3D], mat: Material) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
