extends Node

const KSPPhysics := preload("res://scripts/flight/ksp_physics.gd")

## KSP-Grade Master Part Catalog (27 Blender 5.3 PBR Rocket Parts & Instruments)
## Supports:
##   - 3 Stack Node Sizes: Size 0 (0.625m / R=0.34), Size 1 (1.25m / R=0.625), Size 2 (1.875m / R=0.94)
##   - Stack Top/Bottom attachment nodes + Surface/Radial hull attachment + Radial Decoupler side-cores
##   - Part Costs (Funds), Manufacturers, Fuel % Tweakables, Engine Thrust Limiters
##   - Live Center of Mass (CoM), Center of Thrust (CoT), Center of Lift (CoL), and Stage-by-Stage Tsiolkovsky Delta-V!

const R_SM: float = 0.34
const R_STD: float = 0.625
const R_HVY: float = 0.94
const R_SUP: float = 1.30
const G0: float = 9.81

const SIZE_PROFILES: Array[String] = ["All", "0.6m", "1.25m", "1.88m", "2.6m", "Radial"]

# KSP VAB Left-Dock Categories (with compact icon glyphs & labels)
const CATEGORIES: Array[Dictionary] = [
	{"id": "All",        "icon": "★", "label": "All Parts"},
	{"id": "Pods",       "icon": "▲", "label": "Pods & Probes"},
	{"id": "Fuel",       "icon": "🛢", "label": "Fuel Tanks"},
	{"id": "Engines",    "icon": "🔥", "label": "Engines & SRBs"},
	{"id": "Control",    "icon": "◎", "label": "Command & RCS"},
	{"id": "Structural", "icon": "⬡", "label": "Coupling & Stages"},
	{"id": "Aero",       "icon": "◢", "label": "Aerodynamics"},
	{"id": "Ground",     "icon": "⏚", "label": "Landing & Thermal"},
	{"id": "Utility",    "icon": "⚡", "label": "Power & Science"},
]

const ENV_GRAVITY: Dictionary = {
	"Terra":   {"g": 9.81, "atmo": 1.0},
	"Vacuum":  {"g": 9.81, "atmo": 0.0},
	"Luna":    {"g": 2.40, "atmo": 0.0},
	"Ares":    {"g": 4.20, "atmo": 0.34},
	"Veridia": {"g": 11.2, "atmo": 1.95},
	"Cryon":   {"g": 3.00, "atmo": 0.14},
}

# Original Aerospace Part Variant Themes (selectable in VAB PAW and preserved in Flight!)
const VARIANT_THEMES: Array[Dictionary] = [
	{"id": "default",      "label": "Factory",     "color": Color(0.72, 0.76, 0.82), "metallic": 0.25, "roughness": 0.40},
	{"id": "cryo_orange",  "label": "Cryo Orange", "color": Color(0.84, 0.38, 0.10), "metallic": 0.08, "roughness": 0.56},
	{"id": "saturn_white", "label": "Aero White",  "color": Color(0.92, 0.94, 0.96), "metallic": 0.14, "roughness": 0.36},
	{"id": "gold_foil",    "label": "Gold MLI",    "color": Color(0.88, 0.68, 0.16), "metallic": 0.88, "roughness": 0.26},
	{"id": "stealth_dark", "label": "Carbon",      "color": Color(0.15, 0.17, 0.21), "metallic": 0.36, "roughness": 0.46},
	{"id": "titanium",     "label": "Titanium",    "color": Color(0.66, 0.70, 0.76), "metallic": 0.86, "roughness": 0.28},
]

var _variant_mat_cache: Dictionary = {}


func apply_part_variant(model_root: Node, variant_id: String) -> void:
	if model_root == null or variant_id == "" or variant_id == "default":
		return
	var vmat := _get_variant_material(variant_id)
	if vmat == null:
		return
	var stack: Array[Node] = [model_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null and mi.mesh.get_surface_count() > 0:
				# Tint primary hull surface(s) while preserving metallic trim, windows, and nozzles
				var scnt: int = mi.mesh.get_surface_count()
				for si in range(scnt):
					var sm := mi.mesh.surface_get_material(si)
					var mname: String = sm.resource_name.to_lower() if sm != null else ""
					if si == 0 or mname.contains("hull") or mname.contains("white") or mname.contains("orange") or mname.contains("tank") or mname.contains("paint"):
						if not (mname.contains("glass") or mname.contains("window") or mname.contains("nozzle") or mname.contains("dark")):
							mi.set_surface_override_material(si, vmat)
		for c in n.get_children():
			stack.append(c)


func _get_variant_material(variant_id: String) -> StandardMaterial3D:
	if _variant_mat_cache.has(variant_id):
		return _variant_mat_cache[variant_id]
	for vt in VARIANT_THEMES:
		if vt["id"] == variant_id:
			var mat := StandardMaterial3D.new()
			mat.resource_name = variant_id
			mat.albedo_color = vt["color"]
			mat.metallic = float(vt["metallic"])
			mat.roughness = float(vt["roughness"])
			_variant_mat_cache[variant_id] = mat
			return mat
	return null

var parts: Dictionary = {}
var part_order: Array[String] = []


func _ready() -> void:
	_init_parts()


func _init_parts() -> void:
	parts.clear()
	part_order.clear()

	# --- PODS & PROBES ---
	_reg({
		"id": "command_pod", "name": "Mk1 Command Pod", "short_name": "Mk1 Pod",
		"category": "Pods", "mfr": "Kerlington Model Rockets", "cost": 600,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 1.50, "radius": 0.625, "top_radius": 0.34, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.80, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 15.0, "drag_coeff": 0.32,
		"stageable": false, "is_pod": true, "crew": 1, "crash_tol": 14,
		"accent": Color(0.28, 0.74, 0.98),
		"desc": "1-crew conical command capsule with built-in SAS attitude control, crew hatch, and observation portholes.",
	})

	_reg({
		"id": "command_pod_heavy", "name": "Mk1-3 'Apollo' Command Pod", "short_name": "Mk1-3 Pod",
		"category": "Pods", "mfr": "Kerlington Heavy Aerospace", "cost": 2400,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 1.70, "radius": 0.94, "top_radius": 0.34, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 1.85, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 28.0, "drag_coeff": 0.38,
		"stageable": false, "is_pod": true, "crew": 3, "crash_tol": 20,
		"accent": Color(0.38, 0.82, 1.0),
		"desc": "Heavy 3-crew deep-space capsule designed for interplanetary missions to Ares, Veridia, and Cryon.",
	})

	_reg({
		"id": "probe_core", "name": "Probodobodyne OKTO Core", "short_name": "OKTO Probe",
		"category": "Pods", "mfr": "Probodobodyne Inc.", "cost": 450,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 0.44, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.18, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 8.0, "drag_coeff": 0.18,
		"stageable": false, "is_pod": true, "crew": 0, "crash_tol": 12,
		"accent": Color(0.96, 0.76, 0.20),
		"desc": "Lightweight gold-foil autonomous flight computer for uncrewed satellites and ultra-high Delta-V probes.",
	})

	# --- FUEL TANKS ---
	_reg({
		"id": "fuel_tank_tiny", "name": "FL-T100 Fuel Tank", "short_name": "FL-T100 Tank",
		"category": "Fuel", "mfr": "Jebediah's Junkyard", "cost": 150,
		"attach_mode": "stack", "surface_attach": true, "allow_surface_children": true,
		"height": 0.70, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.16, "fuel_mass": 0.95, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.18,
		"stageable": false, "crash_tol": 8,
		"accent": Color(0.95, 0.56, 0.20),
		"desc": "Ultralight upper-stage liquid propellant tank for compact probes and lunar ascent vehicles.",
	})

	_reg({
		"id": "fuel_tank_small", "name": "FL-T200 Fuel Tank", "short_name": "FL-T200 Tank",
		"category": "Fuel", "mfr": "Jebediah's Junkyard", "cost": 275,
		"attach_mode": "stack", "surface_attach": true, "allow_surface_children": true,
		"height": 1.20, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.30, "fuel_mass": 1.80, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.20,
		"stageable": false, "crash_tol": 8,
		"accent": Color(0.94, 0.46, 0.14),
		"desc": "Versatile 1.25m cryogenic tank ideal for planetary landers and orbital transfer stages.",
	})

	_reg({
		"id": "fuel_tank_large", "name": "FL-T800 Core Fuel Tank", "short_name": "FL-T800 Tank",
		"category": "Fuel", "mfr": "Jebediah's Junkyard", "cost": 800,
		"attach_mode": "stack", "surface_attach": true, "allow_surface_children": true,
		"height": 2.80, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.75, "fuel_mass": 4.80, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.24,
		"stageable": false, "crash_tol": 8,
		"accent": Color(0.90, 0.92, 0.96),
		"desc": "Saturn-patterned 1.25m main stage tank. Can also be strapped radially onto Radial Decouplers as liquid side-cores!",
	})

	_reg({
		"id": "fuel_tank_heavy", "name": "Rockomax X200-32 Heavy Tank", "short_name": "X200-32 Heavy",
		"category": "Fuel", "mfr": "Rockomax Conglomerate", "cost": 2200,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 2.60, "radius": 0.94, "top_radius": 0.94, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 1.60, "fuel_mass": 10.50, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.32,
		"stageable": false, "crash_tol": 10,
		"accent": Color(0.90, 0.42, 0.14),
		"desc": "Wide 1.875m orange foam-insulated heavy core tank carrying 10.5 tons of deep-space propellant.",
	})

	_reg({
		"id": "tank_adapter", "name": "FL-A10 Conical Fuel Adapter", "short_name": "Fuel Adapter",
		"category": "Fuel", "mfr": "Rockomax Conglomerate", "cost": 550,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 1.10, "radius": 0.94, "top_radius": 0.625, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.42, "fuel_mass": 2.60, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.16,
		"stageable": false, "crash_tol": 10,
		"accent": Color(0.84, 0.88, 0.94),
		"desc": "Tapered propellant-carrying interstage adapter bridging 1.875m heavy stages to 1.25m upper stacks.",
	})

	_reg({
		"id": "rcs_tank", "name": "FL-R25 Monopropellant Tank", "short_name": "Monoprop Tank",
		"category": "Fuel", "mfr": "StrutCo", "cost": 340,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 0.56, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.15, "fuel_mass": 0.85, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 4.0, "drag_coeff": 0.14,
		"stageable": false, "crash_tol": 9,
		"accent": Color(0.96, 0.80, 0.16),
		"desc": "Pressurized hydrazine/propellant reserve ring adding extra Delta-V and RCS control authority.",
	})

	# --- ENGINES & BOOSTERS ---
	_reg({
		"id": "engine_main", "name": "LV-T45 'Swivel' Liquid Engine", "short_name": "Swivel Engine",
		"category": "Engines", "mfr": "Jebediah's Junkyard", "cost": 1200,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 1.30, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.90, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 195.0, "isp_atm": 78.0, "isp_vac": 98.0, "torque": 18.0, "drag_coeff": 0.28,
		"stageable": true, "part_role": "liquid_engine",
		"nozzle_offset": Vector3(0.0, -0.66, 0.0), "plume_scale": 1.15, "crash_tol": 10,
		"accent": Color(1.0, 0.42, 0.18),
		"desc": "Reliable thrust-vectoring 1.25m main stage engine built for atmospheric liftoff.",
	})

	_reg({
		"id": "engine_vacuum", "name": "LV-909 'Terrier' Vacuum Engine", "short_name": "Terrier Engine",
		"category": "Engines", "mfr": "Jebediah's Junkyard", "cost": 750,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.90, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.45, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 68.0, "isp_atm": 56.0, "isp_vac": 140.0, "torque": 12.0, "drag_coeff": 0.22,
		"stageable": true, "part_role": "liquid_engine",
		"nozzle_offset": Vector3(0.0, -0.46, 0.0), "plume_scale": 0.75, "crash_tol": 10,
		"accent": Color(0.96, 0.74, 0.24),
		"desc": "High-Isp gold-foil orbital & lunar/Martian lander engine with compact ground clearance.",
	})

	_reg({
		"id": "engine_heavy", "name": "RE-M3 'Mainsail' Heavy Engine", "short_name": "Mainsail Heavy",
		"category": "Engines", "mfr": "Rockomax Conglomerate", "cost": 4200,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 1.80, "radius": 0.94, "top_radius": 0.94, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 2.10, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 460.0, "isp_atm": 82.0, "isp_vac": 104.0, "torque": 32.0, "drag_coeff": 0.36,
		"stageable": true, "part_role": "liquid_engine",
		"nozzle_offset": Vector3(0.0, -0.92, 0.0), "plume_scale": 1.65, "crash_tol": 12,
		"accent": Color(1.0, 0.30, 0.12),
		"desc": "Colossal 1.875m F-1 class booster engine delivering 460 kN of raw heavy-lift thrust.",
	})

	_reg({
		"id": "srb_booster", "name": "RT-10 'Hammer' Solid Booster", "short_name": "Hammer SRB",
		"category": "Engines", "mfr": " Kerbodyne", "cost": 400,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": true,
		"height": 3.25, "radius": 0.32, "outboard_x": 0.32, "radial_standoff": 0.0,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.40, "fuel_mass": 1.60, "fuel_type": "solid",
		"thrust_kn": 120.0, "isp_atm": 68.0, "isp_vac": 74.0, "torque": 0.0, "drag_coeff": 0.25,
		"stageable": true, "part_role": "srb",
		"nozzle_offset": Vector3(0.32, -1.62, 0.0), "plume_scale": 0.95, "crash_tol": 9,
		"accent": Color(0.95, 0.24, 0.16),
		"desc": "Compact side-mounted Solid Rocket Booster. Once ignited, burns at full thrust until burnout!",
	})

	_reg({
		"id": "srb_heavy", "name": "BACC 'Thumper' Heavy SRB", "short_name": "Thumper SRB",
		"category": "Engines", "mfr": "Kerbodyne", "cost": 850,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": true,
		"height": 4.60, "radius": 0.38, "outboard_x": 0.38, "radial_standoff": 0.0,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.75, "fuel_mass": 3.40, "fuel_type": "solid",
		"thrust_kn": 215.0, "isp_atm": 72.0, "isp_vac": 80.0, "torque": 0.0, "drag_coeff": 0.30,
		"stageable": true, "part_role": "srb",
		"nozzle_offset": Vector3(0.38, -2.32, 0.0), "plume_scale": 1.25, "crash_tol": 10,
		"accent": Color(0.96, 0.50, 0.18),
		"desc": "Tall Ariane-style white Solid Rocket Booster delivering sustained high-impulse liftoff power.",
	})

	# --- COMMAND, CONTROL & RCS ---
	_reg({
		"id": "reaction_wheel", "name": "Inline Reaction Wheel SAS", "short_name": "SAS Wheel",
		"category": "Control", "mfr": "OMBD Demolition", "cost": 600,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 0.44, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.22, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 38.0, "drag_coeff": 0.15,
		"stageable": false, "crash_tol": 9,
		"accent": Color(0.95, 0.75, 0.22),
		"desc": "High-authority gold flywheel gyro array for snappy attitude rotation on heavy spacecraft.",
	})

	_reg({
		"id": "rcs_block", "name": "RV-105 RCS Thruster Block", "short_name": "RCS Quad",
		"category": "Control", "mfr": "STEADLER Engineering", "cost": 300,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"height": 0.28, "radius": 0.12,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.04, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 9.5, "drag_coeff": 0.04,
		"stageable": false, "crash_tol": 10,
		"accent": Color(0.75, 0.88, 0.98),
		"desc": "4-way Vernier attitude thruster pod. Mount in 4x symmetry for crisp pitch, yaw, and roll!",
	})

	# --- COUPLING & STAGING ---
	_reg({
		"id": "decoupler_micro", "name": "TD-06 0.625m Probe Separator", "short_name": "TD-06 Micro Sep",
		"category": "Structural", "mfr": "OMBD Demolition", "cost": 220,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.26, "radius": 0.34, "top_radius": 0.34, "bottom_radius": 0.34,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.05, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.08,
		"stageable": true, "part_role": "decoupler", "crash_tol": 9,
		"accent": Color(0.98, 0.78, 0.14),
		"desc": "Compact 0.625m pyrotechnic separator ring for micro probes, Oscar-B upper stages, and reentry capsules.",
	})

	_reg({
		"id": "decoupler", "name": "TR-18A 1.25m Stack Decoupler", "short_name": "TR-18 Decoupler",
		"category": "Structural", "mfr": "OMBD Demolition", "cost": 400,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.36, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.14, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.15,
		"stageable": true, "part_role": "decoupler", "crash_tol": 9,
		"accent": Color(0.98, 0.78, 0.12),
		"desc": "Explosive bolt separator ring. Jettisons spent lower stages cleanly when staged.",
	})

	_reg({
		"id": "decoupler_heavy", "name": "TR-2V 1.875m Heavy Decoupler", "short_name": "TR-2V Heavy Dec",
		"category": "Structural", "mfr": "Rockomax Conglomerate", "cost": 650,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.42, "radius": 0.94, "top_radius": 0.94, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.24, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.18,
		"stageable": true, "part_role": "decoupler", "crash_tol": 10,
		"accent": Color(0.98, 0.72, 0.16),
		"desc": "Wide reinforced pyrotechnic interstage separator for 1.875m Rockomax heavy rockets and Mk1-3 pods.",
	})

	_reg({
		"id": "decoupler_super", "name": "TD-37 2.60m Super-Heavy Separator", "short_name": "TD-37 Super Sep",
		"category": "Structural", "mfr": "Kerbodyne Heavy", "cost": 1150,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.48, "radius": 1.30, "top_radius": 1.30, "bottom_radius": 1.30,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.42, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.24,
		"stageable": true, "part_role": "decoupler", "crash_tol": 12,
		"accent": Color(0.98, 0.68, 0.14),
		"desc": "Colossal Saturn-class 2.60m pyrotechnic stage separator for S3-14400 cores and Mammoth engine clusters.",
	})

	_reg({
		"id": "radial_decoupler", "name": "TT-38K Radial Decoupler", "short_name": "TT-38 Radial",
		"category": "Structural", "mfr": "OMBD Demolition", "cost": 600,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": true,
		"is_radial_mount": true, "outboard_x": 0.22,
		"height": 1.15, "radius": 0.18,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.08, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.06,
		"stageable": true, "part_role": "radial_decoupler", "crash_tol": 9,
		"accent": Color(0.98, 0.82, 0.18),
		"desc": "Hydraulic side-booster pylon! Attach to core tank, then snap Side Fuel Tanks or SRBs onto it to jettison in flight!",
	})

	_reg({
		"id": "radial_decoupler_heavy", "name": "TT-70 Heavy Booster Separator", "short_name": "TT-70 Heavy Sep",
		"category": "Structural", "mfr": "Kerbodyne Heavy", "cost": 880,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": true,
		"is_radial_mount": true, "outboard_x": 0.34,
		"height": 1.45, "radius": 0.22,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.14, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.08,
		"stageable": true, "part_role": "radial_decoupler", "crash_tol": 11,
		"accent": Color(0.98, 0.72, 0.16),
		"desc": "Wide-clearance heavy hydraulic booster ejector pylon giving extra standoff for Jumbo-64 and Kickback side cores!",
	})

	# --- AERODYNAMICS ---
	_reg({
		"id": "nose_cone", "name": "Aerodynamic Nose Cone", "short_name": "Aero Nose Cone",
		"category": "Aero", "mfr": "Goliath National Products", "cost": 240,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 1.00, "radius": 0.625, "top_radius": 0.10, "bottom_radius": 0.625,
		"has_top_node": false, "has_bottom_node": true, "prefer_top": true,
		"dry_mass": 0.12, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": -0.28,
		"stageable": false, "crash_tol": 10,
		"accent": Color(0.84, 0.88, 0.96),
		"desc": "Sleek ogive fairing cap for core rockets and side liquid booster stacks. Cuts atmospheric drag!",
	})

	_reg({
		"id": "fin", "name": "AV-R8 Delta Winglet Fin", "short_name": "AV-R8 Fin",
		"category": "Aero", "mfr": "WinterOwl Aircraft", "cost": 500,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"height": 1.02, "radius": 0.10,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.06, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 5.5, "drag_coeff": 0.07,
		"aero_stability": 1.2, "lift_power": 1.5, "stageable": false, "crash_tol": 12,
		"accent": Color(0.95, 0.50, 0.15),
		"desc": "Swept delta stabilizer fin. Pulls Center of Lift (CoL) rearward for arrow-straight atmospheric ascents.",
	})

	# --- LANDING & THERMAL ---
	_reg({
		"id": "heat_shield_micro", "name": "0.625m Probe Heat Shield", "short_name": "0.6m Shield",
		"category": "Ground", "mfr": "Wild Blue Industries", "cost": 180,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.18, "radius": 0.355, "top_radius": 0.34, "bottom_radius": 0.34,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.06, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.24,
		"stageable": false, "part_role": "heat_shield", "crash_tol": 18,
		"accent": Color(0.86, 0.45, 0.22),
		"desc": "Compact PICA-X ablative reentry aeroshell protecting 0.625m robotic landers during planetary entry.",
	})

	_reg({
		"id": "heat_shield", "name": "1.25m Ablative Heat Shield", "short_name": "1.25m Shield",
		"category": "Ground", "mfr": "Wild Blue Industries", "cost": 300,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.24, "radius": 0.645, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.16, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.35,
		"stageable": false, "part_role": "heat_shield", "crash_tol": 18,
		"accent": Color(0.86, 0.45, 0.22),
		"desc": "Tiled carbon-phenolic ablator shield mounted beneath Mk1 capsules for atmospheric reentry braking.",
	})

	_reg({
		"id": "heat_shield_heavy", "name": "1.875m Heavy Heat Shield", "short_name": "1.88m Shield",
		"category": "Ground", "mfr": "Wild Blue Industries", "cost": 620,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.30, "radius": 0.96, "top_radius": 0.94, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.34, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.46,
		"stageable": false, "part_role": "heat_shield", "crash_tol": 20,
		"accent": Color(0.88, 0.42, 0.18),
		"desc": "Heavy Orion-class PICA-X tiled ablative shield sized specifically for Mk1-3 and Mk2 Deep-Space capsules.",
	})

	_reg({
		"id": "landing_leg", "name": "LT-2 Telescopic Landing Strut", "short_name": "LT-2 Leg",
		"category": "Ground", "mfr": "Moving Parts Experts", "cost": 340,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"height": 1.45, "radius": 0.15,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.08, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.05,
		"stageable": false, "part_role": "landing_leg", "crash_tol": 16,
		"accent": Color(0.35, 0.88, 0.56),
		"desc": "Articulated hydraulic shock-absorbing leg. Folds flush during launch; deploy with [G] before landing!",
	})

	_reg({
		"id": "parachute", "name": "Mk16 Nose Parachute", "short_name": "Mk16 Chute",
		"category": "Ground", "mfr": "RealChute Systems", "cost": 420,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.42, "radius": 0.36, "top_radius": 0.15, "bottom_radius": 0.34,
		"has_top_node": false, "has_bottom_node": true, "prefer_top": true,
		"dry_mass": 0.12, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.10,
		"chute_drag": 115.0, "stageable": true, "part_role": "parachute", "crash_tol": 12,
		"accent": Color(0.96, 0.28, 0.18),
		"desc": "High-drag recovery canopy cap for Command Pods. Brakes atmospheric descent to ~4.5 m/s [P].",
	})

	# --- POWER & SCIENCE ---
	_reg({
		"id": "battery_bank", "name": "Z-200 Rechargeable Battery", "short_name": "Z-200 Battery",
		"category": "Utility", "mfr": "Zaltonic Electronics", "cost": 280,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"height": 0.42, "radius": 0.12,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.05, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 2.5, "drag_coeff": 0.03,
		"stageable": false, "elec_charge": 200.0, "crash_tol": 8,
		"accent": Color(0.45, 0.96, 0.42),
		"desc": "High-density lithium-ion cell pack powering SAS gyros and deep-space instruments.",
	})

	_reg({
		"id": "solar_panel", "name": "OX-4L Photovoltaic Array", "short_name": "OX-4L Solar",
		"category": "Utility", "mfr": "Ionic Symphonic", "cost": 380,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"height": 0.56, "radius": 0.15,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.08, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.05,
		"stageable": false, "part_role": "solar_panel", "crash_tol": 6,
		"accent": Color(0.26, 0.58, 1.0),
		"desc": "4-panel unfolding sapphire photovoltaic wing. Extend in space with [U]!",
	})

	_reg({
		"id": "science_dish", "name": "Communotron HG-55 Folding Dish", "short_name": "HG-55 Dish",
		"category": "Utility", "mfr": "Ionic Symphonic", "cost": 900,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"outboard_x": 0.28,
		"height": 0.65, "radius": 0.20,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.12, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.06,
		"stageable": false, "part_role": "science_dish", "is_antenna": true,
		"antenna_anim_kind": "petal_dish", "antenna_power_m": 1.4e9, "antenna_relay": false,
		"transmit_ec": 12.0, "break_q_kpa": 16.0, "science_bonus": 1.6, "crash_tol": 8,
		"accent": Color(0.32, 0.94, 0.88),
		"desc": "8-petal folding parabolic high-gain dish & spectrometer. Unfold in space with [C] (fold in atmosphere to avoid aero snap!).",
	})

	_reg({
		"id": "antenna_whip", "name": "Communotron 16 Telescoping Whip", "short_name": "Comm-16 Whip",
		"category": "Utility", "mfr": "Ionic Symphonic", "cost": 300,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"outboard_x": 0.18,
		"height": 0.24, "radius": 0.10,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.015, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.03,
		"stageable": false, "part_role": "antenna", "is_antenna": true,
		"antenna_anim_kind": "whip", "antenna_power_m": 1.2e6, "antenna_relay": false,
		"transmit_ec": 8.0, "break_q_kpa": 14.0, "science_bonus": 1.25, "crash_tol": 7,
		"accent": Color(0.30, 0.88, 1.0),
		"desc": "Lightweight 5-stage telescoping whip antenna for Terra orbit & Luna telemetry. Extend/retract with [C]; fold before supersonic flight!",
	})

	_reg({
		"id": "antenna_dts", "name": "Communotron DTS-M1 Clamshell Dish", "short_name": "DTS-M1 Dish",
		"category": "Utility", "mfr": "Ionic Symphonic", "cost": 900,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"outboard_x": 0.14,
		"height": 0.64, "radius": 0.18,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.05, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.04,
		"stageable": false, "part_role": "antenna", "is_antenna": true,
		"antenna_anim_kind": "clamshell", "antenna_power_m": 7.5e8, "antenna_relay": false,
		"transmit_ec": 12.0, "break_q_kpa": 18.0, "science_bonus": 1.45, "crash_tol": 8,
		"accent": Color(0.96, 0.78, 0.24),
		"desc": "Armored flush clamshell bay housing a tri-fold planar high-gain dish. Doors swing open & wings unfold with [C]!",
	})

	_reg({
		"id": "antenna_relay", "name": "RA-15 Deep-Space Folding Relay", "short_name": "RA-15 Relay",
		"category": "Utility", "mfr": "Ionic Symphonic", "cost": 2200,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.68, "radius": 0.34, "top_radius": 0.20, "bottom_radius": 0.34,
		"has_top_node": false, "has_bottom_node": true,
		"dry_mass": 0.18, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.14,
		"stageable": false, "part_role": "antenna", "is_antenna": true,
		"antenna_anim_kind": "relay_umbrella", "antenna_power_m": 4.5e9, "antenna_relay": true,
		"transmit_ec": 18.0, "break_q_kpa": 11.0, "science_bonus": 1.85, "crash_tol": 8,
		"accent": Color(1.0, 0.82, 0.26),
		"desc": "Stack-mounted 8-petal golden umbrella deep-space relay dish reaching all outer worlds. Fits stowed inside fairings; blooms wide with [C]!",
	})

	# =========================================================================
	# EXPANDED 21 ORIGINAL AEROSPACE PARTS (TOTAL: 48 PARTS ACROSS 4 PROFILES!)
	# =========================================================================

	# --- EXPANDED PODS & CREW MODULES ---
	_reg({
		"id": "lander_can", "name": "Mk2 Octagonal Lander Can", "short_name": "Mk2 Lander Can",
		"category": "Pods", "mfr": "Orbital Dynamics", "cost": 2800,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 1.40, "radius": 0.94, "top_radius": 0.94, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 2.20, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 24.0, "drag_coeff": 0.42,
		"stageable": false, "is_pod": true, "crew": 2, "crash_tol": 16,
		"accent": Color(0.92, 0.74, 0.24),
		"desc": "2-crew low-profile lunar & planetary descent cabin with wide observation windows and gold thermal skirt.",
	})

	_reg({
		"id": "cupola_module", "name": "PPD-12 Cupola Observatory", "short_name": "PPD-12 Cupola",
		"category": "Pods", "mfr": "Orbital Dynamics", "cost": 3200,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 1.10, "radius": 0.94, "top_radius": 0.625, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 1.65, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 18.0, "drag_coeff": 0.36,
		"stageable": false, "is_pod": true, "crew": 1, "crash_tol": 12,
		"accent": Color(0.45, 0.85, 1.0),
		"desc": "Panoramic 7-window orbital command dome ideal for space stations and interplanetary motherships.",
	})

	_reg({
		"id": "crew_hitchhiker", "name": "PPD-10 Crew Habitat Module", "short_name": "Crew Habitat",
		"category": "Pods", "mfr": "Orbital Dynamics", "cost": 4000,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 2.10, "radius": 0.94, "top_radius": 0.94, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 2.50, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 6.0, "drag_coeff": 0.34,
		"stageable": false, "is_pod": false, "crew": 4, "crash_tol": 10,
		"accent": Color(0.76, 0.86, 0.96),
		"desc": "Pressurized 4-crew deep-space living quarters with EVA handrails and observation portholes.",
	})

	# --- EXPANDED FUEL TANKS & SUPER-HEAVY PROFILES ---
	_reg({
		"id": "fuel_tank_oscar", "name": "Oscar-B 0.625m Micro Tank", "short_name": "Oscar-B Micro",
		"category": "Fuel", "mfr": "Probodobodyne Inc.", "cost": 90,
		"attach_mode": "stack", "surface_attach": true, "allow_surface_children": true,
		"height": 0.56, "radius": 0.34, "top_radius": 0.34, "bottom_radius": 0.34,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.06, "fuel_mass": 0.36, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.12,
		"stageable": false, "crash_tol": 8,
		"accent": Color(0.95, 0.58, 0.22),
		"desc": "Compact 0.625m micro-satellite liquid propellant tank for lightweight orbital probes.",
	})

	_reg({
		"id": "fuel_tank_jumbo", "name": "Jumbo-64 Cryogenic Core Tank", "short_name": "Jumbo-64 Cryo",
		"category": "Fuel", "mfr": "Rockomax Conglomerate", "cost": 4600,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 4.80, "radius": 0.94, "top_radius": 0.94, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 2.95, "fuel_mass": 20.50, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.38,
		"stageable": false, "crash_tol": 10,
		"accent": Color(0.92, 0.44, 0.14),
		"desc": "Double-length 1.875m orange spray-foam insulated heavy booster core tank holding 20.5t of propellant.",
	})

	_reg({
		"id": "fuel_tank_super", "name": "S3-14400 Super-Heavy Tank", "short_name": "S3-14400 Super",
		"category": "Fuel", "mfr": "Kerbodyne Heavy", "cost": 8800,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 4.60, "radius": 1.30, "top_radius": 1.30, "bottom_radius": 1.30,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 5.40, "fuel_mass": 38.00, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.48,
		"stageable": false, "crash_tol": 12,
		"accent": Color(0.90, 0.92, 0.96),
		"desc": "Colossal 2.60m Saturn-class super-heavy first-stage propellant tank for massive interplanetary launches.",
	})

	_reg({
		"id": "adapter_super", "name": "S3-S2 Super-Heavy Adapter", "short_name": "S3-S2 Adapter",
		"category": "Fuel", "mfr": "Kerbodyne Heavy", "cost": 1650,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 1.40, "radius": 1.30, "top_radius": 0.94, "bottom_radius": 1.30,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.95, "fuel_mass": 6.80, "fuel_type": "liquid",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.24,
		"stageable": false, "crash_tol": 11,
		"accent": Color(0.86, 0.90, 0.96),
		"desc": "Tapered propellant-bearing structural adapter transitioning 2.60m Super-Heavy stages to 1.875m Heavy upper cores.",
	})

	# --- EXPANDED ENGINES & MEGA SRBs ---
	_reg({
		"id": "engine_spark", "name": "48-7S 'Spark' Micro Engine", "short_name": "Spark Micro",
		"category": "Engines", "mfr": "Jebediah's Junkyard", "cost": 260,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 0.64, "radius": 0.34, "top_radius": 0.34, "bottom_radius": 0.34,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.13, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 28.0, "isp_atm": 72.0, "isp_vac": 122.0, "torque": 6.0, "drag_coeff": 0.14,
		"stageable": true, "part_role": "liquid_engine",
		"nozzle_offset": Vector3(0.0, -0.34, 0.0), "plume_scale": 0.48, "crash_tol": 9,
		"accent": Color(1.0, 0.62, 0.24),
		"desc": "Featherweight 0.625m high-TWR probe and micro-lander thruster.",
	})

	_reg({
		"id": "engine_poodle", "name": "RE-L10 'Poodle' Twin Vacuum", "short_name": "Poodle Vacuum",
		"category": "Engines", "mfr": "Rockomax Conglomerate", "cost": 1650,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 1.10, "radius": 0.94, "top_radius": 0.94, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 1.45, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 240.0, "isp_atm": 52.0, "isp_vac": 148.0, "torque": 24.0, "drag_coeff": 0.28,
		"stageable": true, "part_role": "liquid_engine",
		"nozzle_offset": Vector3(0.0, -0.58, 0.0), "plume_scale": 1.15, "crash_tol": 11,
		"accent": Color(0.96, 0.76, 0.26),
		"desc": "High-efficiency 1.875m twin-bell orbital transfer and heavy lunar lander vacuum engine.",
	})

	_reg({
		"id": "engine_nuclear", "name": "LV-N 'Nerv' Atomic Rocket", "short_name": "LV-N Atomic",
		"category": "Engines", "mfr": "Orbital Dynamics", "cost": 8500,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 2.40, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 2.80, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 62.0, "isp_atm": 38.0, "isp_vac": 295.0, "torque": 10.0, "drag_coeff": 0.26,
		"stageable": true, "part_role": "liquid_engine",
		"nozzle_offset": Vector3(0.0, -1.22, 0.0), "plume_scale": 0.85, "crash_tol": 12,
		"accent": Color(0.54, 0.94, 0.42),
		"desc": "Nuclear thermal deep-space thruster delivering extraordinary vacuum Isp for interplanetary voyages to Cryon & Veridia.",
	})

	_reg({
		"id": "engine_cluster", "name": "S3 KS-25x4 'Mammoth' Cluster", "short_name": "Mammoth x4",
		"category": "Engines", "mfr": "Kerbodyne Heavy", "cost": 16500,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 2.20, "radius": 1.30, "top_radius": 1.30, "bottom_radius": 1.30,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 5.80, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 1350.0, "isp_atm": 88.0, "isp_vac": 108.0, "torque": 55.0, "drag_coeff": 0.45,
		"stageable": true, "part_role": "liquid_engine",
		"nozzle_offset": Vector3(0.0, -1.12, 0.0), "plume_scale": 2.20, "crash_tol": 14,
		"accent": Color(1.0, 0.34, 0.14),
		"desc": "Monstrous 2.60m quad-nozzle super-heavy engine cluster generating 1,350 kN of raw liftoff power!",
	})

	_reg({
		"id": "srb_kickback", "name": "S1 'Kickback' Mega SRB", "short_name": "Kickback SRB",
		"category": "Engines", "mfr": "Kerbodyne Heavy", "cost": 2200,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": true,
		"height": 6.40, "radius": 0.44, "outboard_x": 0.44, "radial_standoff": 0.0,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 1.65, "fuel_mass": 7.80, "fuel_type": "solid",
		"thrust_kn": 395.0, "isp_atm": 74.0, "isp_vac": 82.0, "torque": 0.0, "drag_coeff": 0.36,
		"stageable": true, "part_role": "srb",
		"nozzle_offset": Vector3(0.44, -3.22, 0.0), "plume_scale": 1.60, "crash_tol": 11,
		"accent": Color(0.98, 0.42, 0.14),
		"desc": "Shuttle-class 6.4m mega Solid Rocket Booster providing massive sustained launch thrust.",
	})

	# --- EXPANDED COUPLING, FAIRINGS & STRUCTURAL ---
	_reg({
		"id": "docking_port", "name": "Clamp-O-Tron Docking Port", "short_name": "Docking Port",
		"category": "Structural", "mfr": "Orbital Dynamics", "cost": 520,
		"attach_mode": "stack", "surface_attach": true, "allow_surface_children": false,
		"height": 0.34, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.10, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.14,
		"stageable": false, "crash_tol": 10,
		"accent": Color(0.84, 0.90, 0.96),
		"desc": "Standard 1.25m magnetic orbital docking ring for assembling multi-module space stations.",
	})

	_reg({
		"id": "fairing_base", "name": "AE-FF2 Payload Fairing Base", "short_name": "Fairing Base",
		"category": "Structural", "mfr": "Goliath National Products", "cost": 680,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 0.46, "radius": 0.94, "top_radius": 0.94, "bottom_radius": 0.94,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.22, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.16,
		"stageable": true, "part_role": "decoupler", "crash_tol": 10,
		"accent": Color(0.95, 0.78, 0.22),
		"desc": "1.875m aerodynamic payload fairing separator base protecting upper satellites during ascent.",
	})

	_reg({
		"id": "girder_truss", "name": "Modular Octagonal Girder", "short_name": "Girder Truss",
		"category": "Structural", "mfr": "StrutCo", "cost": 180,
		"attach_mode": "stack", "surface_attach": true, "allow_surface_children": true,
		"height": 1.80, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.20, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.22,
		"stageable": false, "crash_tol": 18,
		"accent": Color(0.68, 0.74, 0.82),
		"desc": "Lightweight open-lattice steel truss segment for orbital stations, solar booms, and rover frames.",
	})

	_reg({
		"id": "launch_clamp", "name": "TT18-A Launch Stability Clamp", "short_name": "Launch Clamp",
		"category": "Structural", "mfr": "OMBD Demolition", "cost": 200,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"height": 3.20, "radius": 0.24, "outboard_x": 0.55,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.10, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.04,
		"stageable": true, "part_role": "radial_decoupler", "crash_tol": 20,
		"accent": Color(0.92, 0.24, 0.18),
		"desc": "Heavy red umbilical gantry hold-down clamp stabilizing tall rockets on the pad until Stage 0 release!",
	})

	# --- EXPANDED AERO, ELECTRICAL & SCIENCE ---
	_reg({
		"id": "tail_fin_delta", "name": "Delta-Deluxe Aero Winglet", "short_name": "Delta Winglet",
		"category": "Aero", "mfr": "WinterOwl Aircraft", "cost": 650,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"height": 1.35, "radius": 0.14,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.09, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 9.0, "drag_coeff": 0.09,
		"aero_stability": 1.9, "lift_power": 2.4, "stageable": false, "crash_tol": 13,
		"accent": Color(0.96, 0.34, 0.22),
		"desc": "Large swept aerodynamic control winglet providing strong pitch/yaw authority on heavy boosters.",
	})

	_reg({
		"id": "nose_cone_heavy", "name": "Protective Heavy Nose Cone", "short_name": "Heavy Nose Cone",
		"category": "Aero", "mfr": "Goliath National Products", "cost": 480,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": false,
		"height": 1.50, "radius": 0.94, "top_radius": 0.10, "bottom_radius": 0.94,
		"has_top_node": false, "has_bottom_node": true, "prefer_top": true,
		"dry_mass": 0.26, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": -0.36,
		"stageable": false, "crash_tol": 12,
		"accent": Color(0.88, 0.90, 0.96),
		"desc": "Streamlined 1.875m ogive aerodynamic cap reducing supersonic wave drag on heavy side cores.",
	})

	_reg({
		"id": "rtg_generator", "name": "PB-NUK Radioisotope RTG", "short_name": "PB-NUK RTG",
		"category": "Utility", "mfr": "Ionic Symphonic", "cost": 2800,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"height": 0.82, "radius": 0.16,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.08, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 3.0, "drag_coeff": 0.04,
		"stageable": false, "elec_charge": 500.0, "crash_tol": 14,
		"accent": Color(0.95, 0.78, 0.22),
		"desc": "Continuous nuclear radioisotope generator powering outer-planet missions far from Solis.",
	})

	_reg({
		"id": "solar_gigantor", "name": "Gigantor XL Solar Array", "short_name": "Gigantor XL",
		"category": "Utility", "mfr": "Ionic Symphonic", "cost": 1800,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"height": 1.35, "radius": 0.20,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.28, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.09,
		"stageable": false, "part_role": "solar_panel", "elec_charge": 1200.0, "crash_tol": 6,
		"accent": Color(0.24, 0.62, 1.0),
		"desc": "Colossal 4.5m unfolding photovoltaic wing generating massive electrical power for space stations [U].",
	})

	_reg({
		"id": "science_lab", "name": "SC-9001 Science Jr. Bay", "short_name": "Science Jr.",
		"category": "Utility", "mfr": "Orbital Dynamics", "cost": 1250,
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 1.10, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.24, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.18,
		"stageable": false, "part_role": "science_dish", "science_bonus": 2.2, "crash_tol": 9,
		"accent": Color(0.22, 0.84, 0.86),
		"desc": "Inline 1.25m orbital materials & microgravity experiment bay multiplying mission Science yield [U]!",
	})

	# --- COMPOUND POINT-TO-POINT CONNECTORS (STRUT & FUEL DUCT!) ---
	_reg({
		"id": "strut_connector", "name": "EAS-4 Strut Connector", "short_name": "EAS-4 Strut",
		"category": "Structural", "mfr": "StrutCo", "cost": 42,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"is_compound": true, "compound_kind": "strut",
		"model": "res://assets/models/parts/part_girder_truss.glb",
		"icon": "res://assets/icons/parts/icon_strut_connector.png",
		"height": 0.25, "radius": 0.08,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.05, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.02,
		"stageable": false, "crash_tol": 14,
		"accent": Color(0.76, 0.82, 0.90),
		"desc": "Point-to-point structural reinforcement strut! Click source part, then click target part to brace heavy boosters.",
	})

	_reg({
		"id": "fuel_duct", "name": "FTX-2 External Fuel Duct", "short_name": "FTX-2 Fuel Line",
		"category": "Fuel", "mfr": "StrutCo", "cost": 150,
		"attach_mode": "radial", "surface_attach": true, "allow_surface_children": false,
		"is_compound": true, "compound_kind": "fuel",
		"model": "res://assets/models/parts/part_radial_decoupler.glb",
		"icon": "res://assets/icons/parts/icon_fuel_duct.png",
		"height": 0.25, "radius": 0.08,
		"has_top_node": false, "has_bottom_node": false,
		"dry_mass": 0.05, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 0.0, "drag_coeff": 0.02,
		"stageable": false, "crash_tol": 12,
		"accent": Color(0.98, 0.82, 0.14),
		"desc": "Yellow directional propellant crossfeed pipe for Asparagus staging! Click donor tank, then click core tank.",
	})


func build_interstage_shroud(top_rad: float, bot_rad: float, h: float, variant: String = "default", is_heat_shield: bool = false) -> Node3D:
	## Photorealistic 2K PBR KSP2/Saturn-V aerodynamic interstage fairing shroud that automatically
	## seals the space between an engine or curved heat shield and the stage separator below it.
	var root := Node3D.new()
	root.name = "HeatShieldShroud" if is_heat_shield else "InterstageShroud"
	var r_top: float = maxf(top_rad, 0.20) * 1.004
	var r_bot: float = maxf(bot_rad, 0.20) * 1.004
	var segs: int = 48
	var wraps: float = maxf(2.0, roundf(maxf(r_top, r_bot) * 2.8))
	var v_tile: float = maxf(0.45, h / 1.45)

	# 1. Outer 2K PBR ceramic/variant aerospace shroud shell (smoothly tapered if top_rad != bot_rad!)
	var shell := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.cap_top = false
	cm.cap_bottom = false
	shell.mesh = cm
	shell.material_override = HullDetail.get_shroud_hull_material(variant, wraps, v_tile, true)
	root.add_child(shell)

	# 2. Top & bottom machined dark-titanium + golden-bronze Marman clamp flanges!
	var ti_dark := HullDetail.get_shroud_metal_material("ti_dark", wraps, 0.5)
	var bronze := HullDetail.get_shroud_metal_material("bronze", wraps, 0.5)
	var band_h: float = clampf(h * 0.14, 0.042, 0.095)
	for is_top in [true, false]:
		var rr: float = r_top if is_top else r_bot
		var sy: float = (h * 0.5 - band_h * 0.5) if is_top else (-h * 0.5 + band_h * 0.5)
		var flange := MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.top_radius = rr * 1.012
		fm.bottom_radius = rr * 1.012
		fm.height = band_h
		fm.radial_segments = segs
		fm.cap_top = false
		fm.cap_bottom = false
		flange.mesh = fm
		flange.position.y = sy
		flange.material_override = ti_dark
		root.add_child(flange)

		var trim := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = rr * 1.016
		tm.bottom_radius = rr * 1.016
		tm.height = maxf(0.018, band_h * 0.30)
		tm.radial_segments = segs
		tm.cap_top = false
		tm.cap_bottom = false
		trim.mesh = tm
		trim.position.y = sy + (-band_h * 0.62 if is_top else band_h * 0.62)
		trim.material_override = bronze
		root.add_child(trim)

	# 3. For engine interstages: high-contrast pyrotechnic separation stripe + 2 clamshell split-seam rails!
	if not is_heat_shield and h >= 0.45:
		var haz_h: float = clampf(h * 0.11, 0.075, 0.14)
		var haz_y: float = -h * 0.5 + band_h + haz_h * 0.58
		var t_haz: float = clampf((haz_y + h * 0.5) / maxf(h, 0.01), 0.0, 1.0)
		var r_haz: float = lerpf(r_bot, r_top, t_haz)
		var haz := MeshInstance3D.new()
		var hm := CylinderMesh.new()
		hm.top_radius = r_haz * 1.008
		hm.bottom_radius = r_haz * 1.008
		hm.height = haz_h
		hm.radial_segments = segs
		hm.cap_top = false
		hm.cap_bottom = false
		haz.mesh = hm
		haz.position.y = haz_y
		haz.material_override = HullDetail.get_shroud_metal_material("hazard", wraps, 1.0)
		root.add_child(haz)

		# Opposing split-half clamshell separation latch rails along +-X
		var comp_mat := HullDetail.get_shroud_metal_material("composite", 1.0, v_tile)
		var r_mid: float = 0.5 * (r_top + r_bot)
		var slope_ang: float = atan2(r_top - r_bot, maxf(h, 0.05))
		for sgn in [-1.0, 1.0]:
			var rail := MeshInstance3D.new()
			var rb := BoxMesh.new()
			rb.size = Vector3(0.026, h * 0.88, 0.058)
			rail.mesh = rb
			rail.position = Vector3(sgn * (r_mid + 0.008), 0.0, 0.0)
			rail.rotation.z = -sgn * slope_ang
			rail.material_override = comp_mat
			root.add_child(rail)
	return root


func build_step_transition_collar(top_rad: float, bot_rad: float) -> Node3D:
	## Sleek automatic dark-titanium & bronze aerospace frustum collar sealing diameter steps
	## whenever two stack parts of different diameters snap directly together!
	var root := Node3D.new()
	root.name = "StepTransitionCollar"
	var r_hi: float = maxf(top_rad, bot_rad)
	var r_lo: float = minf(top_rad, bot_rad)
	var collar_h: float = clampf((r_hi - r_lo) * 0.55, 0.08, 0.24)
	var segs: int = 48
	var wraps: float = maxf(2.0, roundf(r_hi * 3.0))

	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_rad * 1.005
	cm.bottom_radius = bot_rad * 1.005
	cm.height = collar_h
	cm.radial_segments = segs
	cone.mesh = cm
	cone.material_override = HullDetail.get_shroud_metal_material("ti_dark", wraps, 0.6)
	root.add_child(cone)

	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = r_hi * 1.014
	rm.bottom_radius = r_hi * 1.014
	rm.height = 0.026
	rm.radial_segments = segs
	ring.mesh = rm
	ring.position.y = collar_h * 0.42 if top_rad >= bot_rad else -collar_h * 0.42
	ring.material_override = HullDetail.get_shroud_metal_material("bronze", wraps, 0.5)
	root.add_child(ring)
	return root


func build_compound_link_mesh(p_start: Vector3, p_end: Vector3, is_fuel: bool, preview_mat: Material = null) -> Node3D:
	var root := Node3D.new()
	var d := p_end - p_start
	var ln: float = maxf(d.length(), 0.05)
	var mid := (p_start + p_end) * 0.5

	var mat: Material = preview_mat
	var cap_mat: Material = preview_mat
	var trim_mat: Material = preview_mat
	if mat == null:
		if is_fuel:
			var sm := StandardMaterial3D.new()
			sm.albedo_color = Color(0.95, 0.72, 0.08)
			sm.metallic = 0.18
			sm.roughness = 0.34
			sm.clearcoat_enabled = true
			sm.clearcoat = 0.52
			mat = sm
		else:
			mat = HullDetail.get_shroud_metal_material("ti_bright", 1.0, maxf(1.0, ln * 2.0))
		cap_mat = HullDetail.get_shroud_metal_material("ti_dark", 1.0, 1.0)
		trim_mat = HullDetail.get_shroud_metal_material("bronze", 1.0, 1.0)

	var up_dir := d.normalized()
	var link_basis := Basis.IDENTITY
	if absf(up_dir.dot(Vector3.UP)) <= 0.995:
		var x_ax := up_dir.cross(Vector3.UP).normalized()
		var z_ax := x_ax.cross(up_dir).normalized()
		link_basis = Basis(x_ax, up_dir, z_ax)

	# Telescopic machined strut shaft or braided yellow propellant pipe
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	var r: float = 0.052 if is_fuel else 0.032
	cm.top_radius = r; cm.bottom_radius = r; cm.height = ln; cm.radial_segments = 12
	shaft.mesh = cm
	shaft.material_override = mat
	shaft.position = mid
	shaft.basis = link_basis
	root.add_child(shaft)

	# Center hydraulic turnbuckle / pressure clamp sleeve
	var sleeve := MeshInstance3D.new()
	var sm_mesh := CylinderMesh.new()
	sm_mesh.top_radius = r * 1.42; sm_mesh.bottom_radius = r * 1.42
	sm_mesh.height = minf(ln * 0.36, 0.24); sm_mesh.radial_segments = 12
	sleeve.mesh = sm_mesh
	sleeve.position = mid
	sleeve.basis = link_basis
	sleeve.material_override = cap_mat
	root.add_child(sleeve)

	# Beveled dark-titanium + bronze mounting end-sockets
	for ep in [p_start, p_end]:
		var cap := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.15, 0.14, 0.15) if is_fuel else Vector3(0.12, 0.11, 0.12)
		cap.mesh = bm
		cap.position = ep
		cap.basis = link_basis
		cap.material_override = cap_mat
		root.add_child(cap)

		var ring := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = r * 1.65; rm.bottom_radius = r * 1.65; rm.height = 0.045; rm.radial_segments = 12
		ring.mesh = rm
		ring.position = ep.lerp(mid, minf(0.12 / ln, 0.35))
		ring.basis = link_basis
		ring.material_override = trim_mat
		root.add_child(ring)
	return root


func build_fairing_shell(base_r: float, shell_r: float, shell_h: float, taper: float, xray: bool = false) -> Node3D:
	var root := Node3D.new()
	root.name = "ProceduralFairingShell"
	var mat: Material
	if xray:
		var xm := StandardMaterial3D.new()
		xm.albedo_color = Color(0.68, 0.86, 1.0, 0.28)
		xm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		xm.metallic = 0.14
		xm.roughness = 0.22
		xm.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat = xm
	else:
		mat = HullDetail.get_shroud_hull_material("default", maxf(3.0, roundf(shell_r * 3.0)), maxf(1.5, shell_h * 0.45), true)

	var nose_h: float = clampf(shell_h * taper, 0.65, shell_h * 0.72)
	var body_h: float = maxf(shell_h - nose_h, 0.40)
	var y_cur: float = 0.23 # Sits flush on top of Fairing Base!

	# Lower flared transition (base_r -> shell_r) if shell_r > base_r
	var flare_h: float = 0.45 if absf(shell_r - base_r) > 0.06 else 0.0
	if flare_h > 0.01:
		var fl := MeshInstance3D.new()
		var fcm := CylinderMesh.new()
		fcm.bottom_radius = base_r * 1.006; fcm.top_radius = shell_r
		fcm.height = flare_h; fcm.radial_segments = 48; fcm.cap_top = false; fcm.cap_bottom = false
		fl.mesh = fcm; fl.position.y = y_cur + flare_h * 0.5; fl.material_override = mat
		root.add_child(fl)
		y_cur += flare_h

	# Main cylindrical payload bay body
	var body_len: float = maxf(body_h - flare_h, 0.25)
	var bm := MeshInstance3D.new()
	var bcm := CylinderMesh.new()
	bcm.bottom_radius = shell_r; bcm.top_radius = shell_r
	bcm.height = body_len; bcm.radial_segments = 48; bcm.cap_top = false; bcm.cap_bottom = false
	bm.mesh = bcm; bm.position.y = y_cur + body_len * 0.5; bm.material_override = mat
	root.add_child(bm)

	# Crisp clamshell separation seam bands & titanium girth ring (solid mode)
	if not xray:
		var ti_dark := HullDetail.get_shroud_metal_material("ti_dark", 3.0, 0.5)
		var ring := MeshInstance3D.new()
		var rcm := CylinderMesh.new()
		rcm.top_radius = shell_r * 1.008; rcm.bottom_radius = shell_r * 1.008
		rcm.height = 0.06; rcm.radial_segments = 48; rcm.cap_top = false; rcm.cap_bottom = false
		ring.mesh = rcm; ring.position.y = y_cur + body_len - 0.03; ring.material_override = ti_dark
		root.add_child(ring)
	y_cur += body_len

	# 4-segment smooth aerodynamic ogive nose cone + machined dark-titanium nose cap!
	var segs := [[shell_r, shell_r * 0.84, 0.28], [shell_r * 0.84, shell_r * 0.56, 0.30], [shell_r * 0.56, shell_r * 0.24, 0.26], [shell_r * 0.24, 0.04, 0.16]]
	var tip_mat: Material = mat if xray else HullDetail.get_shroud_metal_material("ti_dark", 2.0, 1.0)
	for si in range(segs.size()):
		var sg: Array = segs[si]
		var sh: float = nose_h * float(sg[2])
		var nm := MeshInstance3D.new()
		var ncm := CylinderMesh.new()
		ncm.bottom_radius = float(sg[0]); ncm.top_radius = float(sg[1])
		ncm.height = sh; ncm.radial_segments = 48; ncm.cap_bottom = false; ncm.cap_top = (si == segs.size() - 1)
		nm.mesh = ncm; nm.position.y = y_cur + sh * 0.5
		nm.material_override = tip_mat if si == segs.size() - 1 else mat
		root.add_child(nm)
		y_cur += sh
	return root


func _reg(def: Dictionary) -> void:
	var pid: String = def["id"]
	if not def.has("model"):
		def["model"] = "res://assets/models/parts/part_%s.glb" % pid
	if not def.has("icon"):
		def["icon"] = "res://assets/icons/parts/icon_%s.png" % pid
	if def.get("attach_mode", "stack") == "radial":
		def["size_profile"] = "Radial"
	else:
		var r: float = float(def.get("radius", 0.625))
		if r >= 1.15:
			def["size_profile"] = "2.6m"
		elif r >= 0.80:
			def["size_profile"] = "1.88m"
		elif r <= 0.45:
			def["size_profile"] = "0.6m"
		else:
			def["size_profile"] = "1.25m"
	parts[pid] = def
	part_order.append(pid)


func get_part(part_id: String) -> Dictionary:
	return parts.get(part_id, {})


func get_parts_filtered(category: String, search_query: String = "", size_profile: String = "All") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var q := search_query.strip_edges().to_lower()
	for pid in part_order:
		var p: Dictionary = parts[pid]
		if category != "All" and p["category"] != category:
			continue
		if size_profile != "All" and p.get("size_profile", "1.25m") != size_profile:
			continue
		if q != "" and not (p["name"].to_lower().contains(q) or p["desc"].to_lower().contains(q) or p["category"].to_lower().contains(q) or p.get("mfr", "").to_lower().contains(q)):
			continue
		result.append(p)
	return result


## Computes full KSP Engineering Stats: Cost, Wet/Dry Mass, Dimensions, 3D CoM, CoT, CoL,
## TWR (for selected reference body/environment!), and Stage-by-Stage Tsiolkovsky Delta-V!
func analyze_blueprint(blueprint: Dictionary, env_name: String = "Terra") -> Dictionary:
	var bp_parts: Array = blueprint.get("parts", [])
	var env_cfg: Dictionary = ENV_GRAVITY.get(env_name, ENV_GRAVITY["Terra"])
	var g_ref: float = float(env_cfg["g"])
	var atmo_atm: float = maxf(float(env_cfg["atmo"]), 0.0)

	var total_dry: float = 0.0
	var total_fuel: float = 0.0
	var total_cost: int = 0
	var max_stage: int = 0

	var com_acc := Vector3.ZERO
	var cot_acc := Vector3.ZERO
	var cot_w: float = 0.0
	var col_acc := Vector3.ZERO
	var col_w: float = 0.0

	var min_b := Vector3(INF, INF, INF)
	var max_b := Vector3(-INF, -INF, -INF)

	# Map UID -> entry for radial decoupler child lookups
	var uid_map: Dictionary = {}
	for e in bp_parts:
		uid_map[int(e.get("uid", -1))] = e

	var stack_dec_ys: Array[float] = []
	var radial_dec_stages: Array[int] = []

	for entry in bp_parts:
		var def := get_part(entry.get("type", ""))
		if def.is_empty():
			continue
		var fpct: float = clampf(float(entry.get("fuel_pct", 1.0)), 0.0, 1.0)
		var dm: float = float(def["dry_mass"])
		var fm: float = float(def["fuel_mass"]) * fpct
		var pm: float = dm + fm
		total_dry += dm
		total_fuel += fm
		total_cost += int(def.get("cost", 200))

		var pa: Array = entry.get("pos", [0.0, 0.0, 0.0])
		var pos := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		com_acc += pos * pm

		var thr_lim: float = clampf(float(entry.get("thrust_limit", 1.0)), 0.0, 1.0)
		var thr: float = float(def.get("thrust_kn", 0.0)) * thr_lim
		if thr > 0.0:
			cot_acc += pos * thr
			cot_w += thr

		var lift_w: float = maxf(float(def.get("lift_power", 0.0)), maxf(float(def.get("drag_coeff", 0.1)), 0.05) * 0.25)
		col_acc += pos * lift_w
		col_w += lift_w

		var hr: float = float(def.get("radius", 0.5))
		var hh: float = float(def.get("height", 1.0)) * 0.5
		min_b = min_b.min(pos - Vector3(hr, hh, hr))
		max_b = max_b.max(pos + Vector3(hr, hh, hr))

		if def.get("stageable", false):
			max_stage = maxi(max_stage, int(entry.get("stage", 0)))
		var role: String = def.get("part_role", "")
		if role == "decoupler":
			stack_dec_ys.append(pos.y)
		elif role == "radial_decoupler":
			var r_stg: int = int(entry.get("stage", 1))
			if not radial_dec_stages.has(r_stg):
				radial_dec_stages.append(r_stg)

	var total_wet: float = total_dry + total_fuel
	var com: Vector3 = (com_acc / maxf(total_wet, 0.01)) if bp_parts.size() > 0 else Vector3(0, 2, 0)
	var cot: Vector3 = (cot_acc / cot_w) if cot_w > 0.01 else com
	var col: Vector3 = (col_acc / maxf(col_w, 0.01)) if bp_parts.size() > 0 else com
	var dims: Vector3 = (max_b - min_b) if min_b.x < INF else Vector3.ZERO

	# Helper: check if an entry belongs to a radial decoupler subtree
	stack_dec_ys.sort()
	var num_stack_secs: int = stack_dec_ys.size() + 1
	var has_side_boosters: bool = radial_dec_stages.size() > 0
	var num_sections: int = num_stack_secs + (1 if has_side_boosters else 0)

	var sec_dry: Array[float] = []
	var sec_liq: Array[float] = []
	var sec_srb: Array[float] = []
	var sec_thr_liq: Array[float] = []
	var sec_thr_srb: Array[float] = []
	var sec_isp_num: Array[float] = []
	var sec_isp_den: Array[float] = []
	for _i in range(num_sections):
		sec_dry.append(0.0); sec_liq.append(0.0); sec_srb.append(0.0)
		sec_thr_liq.append(0.0); sec_thr_srb.append(0.0)
		sec_isp_num.append(0.0); sec_isp_den.append(0.0)

	for entry in bp_parts:
		var def := get_part(entry.get("type", ""))
		if def.is_empty():
			continue
		var fpct: float = clampf(float(entry.get("fuel_pct", 1.0)), 0.0, 1.0)
		var thr_lim: float = clampf(float(entry.get("thrust_limit", 1.0)), 0.0, 1.0)
		var py: float = float(entry.get("pos", [0, 0, 0])[1])

		# Determine if part is attached to a radial decoupler
		var is_radial_jettisoned: bool = _is_attached_to_radial_decoupler(entry, uid_map)
		var sec: int = 0
		if has_side_boosters:
			if is_radial_jettisoned:
				sec = 0
			else:
				sec = 1
				for dy in stack_dec_ys:
					if py > dy + 0.01:
						sec += 1
		else:
			for dy in stack_dec_ys:
				if py > dy + 0.01:
					sec += 1

		sec_dry[sec] += float(def["dry_mass"])
		var ft: String = def.get("fuel_type", "none")
		if ft == "liquid":
			sec_liq[sec] += float(def["fuel_mass"]) * fpct
		elif ft == "solid":
			sec_srb[sec] += float(def["fuel_mass"]) * fpct

		var thr_vac: float = float(def.get("thrust_kn", 0.0)) * thr_lim
		if thr_vac > 0.0:
			var role: String = def.get("part_role", "")
			var eff_atmo: float = atmo_atm if sec == 0 else 0.0
			var eng_c := KSPPhysics.compute_atmosphere_thrust(thr_vac, float(def.get("isp_vac", 95.0)), float(def.get("isp_atm", 75.0)), eff_atmo)
			var thr: float = float(eng_c["thrust_kn"])
			var isp: float = float(eng_c["isp"])
			if role == "srb":
				sec_thr_srb[sec] += thr
			else:
				sec_thr_liq[sec] += thr
			sec_isp_num[sec] += thr
			sec_isp_den[sec] += thr / maxf(isp, 1.0)

	# Also compute actual Stage-0 Liftoff Thrust using KSP atmosphereCurve!
	var stage0_thrust: float = 0.0
	for entry in bp_parts:
		var def := get_part(entry.get("type", ""))
		if def.is_empty():
			continue
		if int(entry.get("stage", 0)) == 0 and float(def.get("thrust_kn", 0.0)) > 0.0:
			var tv0: float = float(def["thrust_kn"]) * clampf(float(entry.get("thrust_limit", 1.0)), 0.0, 1.0)
			var ec0 := KSPPhysics.compute_atmosphere_thrust(tv0, float(def.get("isp_vac", 95.0)), float(def.get("isp_atm", 75.0)), atmo_atm)
			stage0_thrust += float(ec0["thrust_kn"])
	if stage0_thrust <= 0.0:
		stage0_thrust = sec_thr_liq[0] + sec_thr_srb[0]

	var total_dv: float = 0.0
	var stage_breakdown: Array[Dictionary] = []

	for s in range(num_sections):
		var upper_mass: float = 0.0
		for u in range(s + 1, num_sections):
			upper_mass += sec_dry[u] + sec_liq[u] + sec_srb[u]
		var m_start: float = upper_mass + sec_dry[s] + sec_liq[s] + sec_srb[s]
		var thrust_s: float = sec_thr_liq[s] + sec_thr_srb[s]
		# If section 0 is radial boosters firing alongside section 1 core engine, include core thrust for TWR
		var eff_thrust: float = stage0_thrust if s == 0 else thrust_s
		var burnable: float = 0.0
		if sec_thr_liq[s] > 0.0 or (s == 0 and has_side_boosters and stage0_thrust > sec_thr_srb[0]):
			burnable += sec_liq[s]
		if sec_thr_srb[s] > 0.0:
			burnable += sec_srb[s]
		var dv_s: float = 0.0
		var burn_s: float = 0.0
		if eff_thrust > 0.0 and burnable > 0.0:
			var eff_isp: float = (sec_isp_num[s] / sec_isp_den[s]) if sec_isp_den[s] > 0.0 else 92.0
			var m_end: float = maxf(m_start - burnable, 0.1)
			dv_s = eff_isp * G0 * log(m_start / m_end)
			var mdot_s: float = eff_thrust / maxf(eff_isp * G0, 1.0)
			burn_s = burnable / maxf(mdot_s, 0.001)
		var twr_s: float = eff_thrust / maxf(m_start * g_ref, 0.01)
		if dv_s > 1.0 or thrust_s > 0.0:
			stage_breakdown.append({
				"index": s,
				"dv": dv_s,
				"twr": twr_s,
				"mass": m_start,
				"thrust": eff_thrust,
				"burn_time": burn_s,
			})
		total_dv += dv_s

	var twr: float = stage0_thrust / maxf(total_wet * g_ref, 0.001)
	var capability: String = "Add Fuel & Engine"
	if twr < 1.02 and env_name == "Terra":
		capability = "Low TWR (< 1.0 on Terra)"
	elif total_dv >= 2100.0:
		capability = "Interplanetary (Ares / Veridia / Cryon)"
	elif total_dv >= 1250.0:
		capability = "Luna Landing & Return"
	elif total_dv >= 620.0:
		capability = "Terra Low Orbit"
	elif total_dv >= 200.0:
		capability = "Suborbital Hop"

	# Pre-Flight Engineer's Report (Full KSP-grade automated vessel readiness checks!)
	var has_pod: bool = false
	var has_probe: bool = false
	var total_crew_cap: int = 0
	var has_chute: bool = false
	var has_stage0_chute: bool = false
	var has_power: bool = false
	var has_fins: bool = false
	var has_stage0_eng: bool = false
	var has_stage0_dec: bool = false
	var total_torque: float = 0.0
	var stage_has_liq_eng: Dictionary = {}
	var stage_has_liq_fuel: Dictionary = {}
	var fuel_ducts_count: int = 0
	for lk in blueprint.get("links", []):
		if str(lk.get("kind", "")) == "fuel":
			fuel_ducts_count += 1

	for entry in bp_parts:
		var def := get_part(entry.get("type", ""))
		if def.is_empty():
			continue
		var stg_n: int = int(entry.get("stage", 0))
		if def.get("is_pod", false):
			has_pod = true
			var ccap: int = int(def.get("crew", 0))
			if ccap <= 0:
				has_probe = true
			total_crew_cap += ccap
		total_torque += float(def.get("torque", 0.0))
		var role: String = def.get("part_role", "")
		if role == "parachute":
			has_chute = true
			if stg_n == 0:
				has_stage0_chute = true
		if role == "solar_panel" or entry.get("type", "") == "battery_pack" or entry.get("type", "") == "rtg_generator":
			has_power = true
		if float(def.get("lift_power", 0.0)) > 0.25:
			has_fins = true
		if role == "liquid_engine":
			stage_has_liq_eng[stg_n] = true
		if def.get("fuel_type", "none") == "liquid" and float(def.get("fuel_mass", 0.0)) * clampf(float(entry.get("fuel_pct", 1.0)), 0.0, 1.0) > 0.01:
			stage_has_liq_fuel[stg_n] = true
		if stg_n == 0:
			if role == "liquid_engine" or role == "srb": has_stage0_eng = true
			if role == "decoupler" or role == "radial_decoupler": has_stage0_dec = true

	# Check assigned crew count if user customized crew roster in VAB
	var assigned_crew_cnt: int = total_crew_cap
	if blueprint.has("crew") and blueprint["crew"] is Dictionary:
		assigned_crew_cnt = 0
		for k_uid in blueprint["crew"]:
			var seats = blueprint["crew"][k_uid]
			if seats is Array:
				for sname in seats:
					if str(sname).strip_edges() != "":
						assigned_crew_cnt += 1

	var eng_checks: Array[Dictionary] = []
	if not has_pod:
		eng_checks.append({"level": "error", "msg": "No Command Pod or Probe Core attached"})
	elif not has_probe and total_crew_cap > 0 and assigned_crew_cnt <= 0:
		eng_checks.append({"level": "error", "msg": "Crewed pod has 0 astronauts assigned (assign crew or add a Probe Core)"})
	if not has_stage0_eng:
		eng_checks.append({"level": "error", "msg": "No Engine or SRB assigned to Liftoff Stage 0"})
	elif twr < 1.02 and env_name == "Terra":
		eng_checks.append({"level": "error", "msg": "Liftoff TWR %.2f < 1.00 — vehicle cannot lift off" % twr})
	if not stage_has_liq_eng.is_empty() and total_fuel <= 0.01:
		eng_checks.append({"level": "error", "msg": "Liquid engine installed with zero propellant!"})
	if has_stage0_chute:
		eng_checks.append({"level": "error", "msg": "Parachute assigned to Liftoff Stage 0 — move to final recovery stage!"})
	if has_stage0_dec:
		eng_checks.append({"level": "warn", "msg": "Decoupler placed in Liftoff Stage 0"})
	if cot_w > 0.01:
		var cot_off_xz: float = Vector2(cot.x - com.x, cot.z - com.z).length()
		if cot_off_xz > 0.28:
			eng_checks.append({"level": "warn", "msg": "Thrust misaligned from CoM by %.2fm — asymmetric flip torque!" % cot_off_xz})
	if bp_parts.size() >= 4 and col.y > com.y + 0.55 and not has_fins:
		eng_checks.append({"level": "warn", "msg": "Center of Lift above Center of Mass — add tail fins for stability"})
	if total_torque < 1.0 and has_pod:
		eng_checks.append({"level": "warn", "msg": "Very low SAS attitude torque — add a Reaction Wheel or RCS"})
	if not has_chute:
		eng_checks.append({"level": "warn", "msg": "No Parachute attached for safe atmospheric recovery"})
	if not has_power:
		eng_checks.append({"level": "info", "msg": "Consider adding Solar Panels, RTG, or Battery for deep space"})
	if fuel_ducts_count > 0:
		eng_checks.append({"level": "info", "msg": "%d External Fuel Duct(s) active for crossfeed staging" % fuel_ducts_count})

	return {
		"part_count": bp_parts.size(),
		"cost": total_cost,
		"dry_mass": total_dry,
		"fuel_mass": total_fuel,
		"wet_mass": total_wet,
		"liftoff_thrust": stage0_thrust,
		"twr": twr,
		"total_dv": total_dv,
		"stage_breakdown": stage_breakdown,
		"engineer_checks": eng_checks,
		"sections": maxi(stage_breakdown.size(), 1),
		"max_stage": max_stage,
		"com": com,
		"cot": cot,
		"col": col,
		"has_thrust": cot_w > 0.01,
		"dims": dims,
		"env_name": env_name,
		"capability": capability,
	}


func _is_attached_to_radial_decoupler(entry: Dictionary, uid_map: Dictionary) -> bool:
	var cur := entry
	var guard: int = 0
	while not cur.is_empty() and guard < 16:
		guard += 1
		if get_part(cur.get("type", "")).get("part_role") == "radial_decoupler":
			return true
		var puid: int = int(cur.get("parent_uid", -1))
		if puid < 0 or not uid_map.has(puid):
			return false
		cur = uid_map[puid]
	return false


# ---------------------------------------------------------------------------
# KSP Engineered Rocket Presets (including Reference Image 'Explorer-IV'!)
# ---------------------------------------------------------------------------

func get_presets() -> Array[Dictionary]:
	return [
		_make_preset_orbital_explorer(),
		_make_preset_explorer_iv(),
		_make_preset_hopper(),
		_make_preset_luna_lander(),
		_make_preset_ares_heavy(),
		_make_preset_saturn_titan(),
	]


func _p(uid: int, ptype: String, pos: Vector3, rot_y: float = 0.0, stage: int = 0,
		parent_uid: int = -1, sym_group: int = -1, attach_kind: String = "stack") -> Dictionary:
	return {
		"uid": uid,
		"type": ptype,
		"pos": [pos.x, pos.y, pos.z],
		"rot": [0.0, rot_y, 0.0],
		"rot_y": rot_y,
		"stage": stage,
		"parent_uid": parent_uid,
		"sym_group": sym_group,
		"attach_kind": attach_kind,
		"fuel_pct": 1.0,
		"thrust_limit": 1.0,
	}


func _add_radial_sym(arr: Array, start_uid: int, ptype: String, y: float, radius: float,
		count: int, stage: int, parent_uid: int, sym_group: int, angle_offset: float = 0.0) -> int:
	var uid := start_uid
	for i in range(count):
		var a: float = angle_offset + (TAU * float(i) / float(count))
		var pos := Vector3(cos(a) * radius, y, -sin(a) * radius)
		arr.append(_p(uid, ptype, pos, a, stage, parent_uid, sym_group, "radial"))
		uid += 1
	return uid


## Flagship Heavy Orbital Launcher ('Orbital Explorer'): Orange Cryo Core + White Upper Stage + Twin Tall White Boosters!
func _make_preset_orbital_explorer() -> Dictionary:
	var arr: Array = []
	# Central Heavy Stack (top-down):
	# Mk16 Parachute (0.42):         y = 14.33
	# Mk1-3 Heavy White Pod (1.70):  y = 13.27
	# Heavy Decoupler (0.42):        y = 12.21 (Stage 3)
	# Tank Adapter (1.10 -> flip/1.25): Let's keep clean 1.875m upper & lower core!
	# Upper White/Cryo Heavy or 1.25m Lander:
	# Mk16 Parachute (0.42):         y = 13.45
	# Mk1-3 Heavy Pod (1.70):        y = 12.39
	# Heavy Decoupler (0.42):        y = 11.33 (Stage 2)
	# Tank Adapter (1.10):           y = 10.57 (bridges 1.25m upper engine? Wait: adapter bottom=0.94, top=0.625)
	# Let's stack:
	# Aero Nose / Parachute (0.42):  y = 14.33
	# Mk1 Command Pod (1.50):        y = 13.37
	# Reaction Wheel (0.44):         y = 12.40
	# FL-T800 White Upper (2.80):    y = 10.78
	# Terrier Vacuum Engine (0.90):  y = 8.93  (Stage 2 — wrapped automatically in aerodynamic interstage shroud!)
	# 1.25m Decoupler (0.36):        y = 8.30  (Stage 2)
	# FL-A10 Conical Adapter (1.10): y = 7.57  (top 0.625 -> bottom 0.94!)
	# Rockomax X200-32 Orange (2.60):y = 5.72
	# Rockomax X200-32 Orange (2.60):y = 3.12
	# RE-M3 Mainsail Heavy (1.80):   y = 0.92  (Stage 0 — nozzle flush at y = 0.02m on turntable blast pad!)
	arr.append(_p(1,  "command_pod",     Vector3(0, 13.37, 0), 0.0, 0, -1))
	arr.append(_p(2,  "parachute",       Vector3(0, 14.33, 0), 0.0, 3, 1))
	arr.append(_p(3,  "reaction_wheel",  Vector3(0, 12.40, 0), 0.0, 0, 1))
	arr.append(_p(4,  "fuel_tank_large", Vector3(0, 10.78, 0), 0.0, 0, 3))
	arr.append(_p(5,  "engine_vacuum",   Vector3(0,  8.93, 0), 0.0, 2, 4))
	arr.append(_p(6,  "decoupler",       Vector3(0,  8.30, 0), 0.0, 2, 5))
	arr.append(_p(7,  "tank_adapter",    Vector3(0,  7.57, 0), 0.0, 0, 6))
	arr.append(_p(8,  "fuel_tank_heavy", Vector3(0,  5.72, 0), 0.0, 0, 7))
	arr.append(_p(9,  "fuel_tank_heavy", Vector3(0,  3.12, 0), 0.0, 0, 8))
	arr.append(_p(10, "engine_heavy",    Vector3(0,  0.92, 0), 0.0, 0, 9))

	# Twin Tall White Side Liquid/Solid Boosters on Radial Decouplers (X = +-0.94m)!
	arr.append(_p(11, "radial_decoupler", Vector3( R_HVY, 3.66, 0), 0.0, 1, 9, 600, "radial"))
	arr.append(_p(12, "radial_decoupler", Vector3(-R_HVY, 3.66, 0), PI,  1, 9, 600, "radial"))
	# BACC Thumper Tall White Boosters mounted cleanly onto the twin Radial Decouplers (Stage 0 liftoff, Stage 1 jettison!)
	arr.append(_p(13, "srb_heavy",        Vector3( R_HVY + 0.20, 2.61, 0), 0.0, 0, 11, 601, "radial"))
	arr.append(_p(14, "srb_heavy",        Vector3(-R_HVY - 0.20, 2.61, 0), 0.0, 0, 12, 601, "radial"))
	# Note: left SRB rotated PI around Y so its +X core points outward along -X!
	arr[arr.size() - 1]["rot"] = [0.0, PI, 0.0]
	arr[arr.size() - 1]["rot_y"] = PI

	# Upper Stage Instruments: 4x RCS Quads, 2x Folded Solar Arrays, Communotron Science Dish, 4x Landing Legs
	var uid := _add_radial_sym(arr, 15, "rcs_block", 12.40, R_STD, 4, 0, 3, 602, PI * 0.25)
	uid = _add_radial_sym(arr, uid, "solar_panel", 11.36, R_STD, 2, 0, 4, 603, 0.0)
	arr.append(_p(uid, "science_dish", Vector3(0.0, 11.36, -R_STD), PI * 0.5, 0, 4, 604, "radial"))
	uid += 1
	_add_radial_sym(arr, uid, "landing_leg", 9.71, R_STD, 4, 0, 4, 605, PI * 0.25)
	return {"name": "Orbital Explorer", "parts": arr}


## Matches the iconic white/black core + twin white side liquid boosters!
func _make_preset_explorer_iv() -> Dictionary:
	var arr: Array = []
	# Central Stack:
	# Parachute (0.42):      y = 9.48
	# Mk1 Pod (1.50):        y = 8.52
	# Heat Shield (0.24):    y = 7.65
	# Decoupler (0.36):      y = 7.35  (Stage 3)
	# FL-T200 Small (1.20):  y = 6.57
	# Terrier Vacuum (0.90): y = 5.52  (Stage 2)
	# Decoupler (0.36):      y = 4.89  (Stage 2)
	# FL-T800 Large (2.80):  y = 3.31
	# Swivel Main (1.30):    y = 1.26  (Stage 0)
	arr.append(_p(1, "command_pod",     Vector3(0, 8.52, 0), 0.0, 0, -1))
	arr.append(_p(2, "parachute",       Vector3(0, 9.48, 0), 0.0, 4, 1))
	arr.append(_p(3, "heat_shield",     Vector3(0, 7.65, 0), 0.0, 0, 1))
	arr.append(_p(4, "decoupler",       Vector3(0, 7.35, 0), 0.0, 3, 3))
	arr.append(_p(5, "fuel_tank_small", Vector3(0, 6.57, 0), 0.0, 0, 4))
	arr.append(_p(6, "engine_vacuum",   Vector3(0, 5.52, 0), 0.0, 2, 5))
	arr.append(_p(7, "decoupler",       Vector3(0, 4.89, 0), 0.0, 2, 6))
	arr.append(_p(8, "fuel_tank_large", Vector3(0, 3.31, 0), 0.0, 0, 7))
	arr.append(_p(9, "engine_main",     Vector3(0, 1.26, 0), 0.0, 0, 8))

	# Twin White Side Liquid Booster Cores on TT-38K Radial Decouplers (Stage 1 jettisons side cores!)
	# Radial decoupler at X = +-0.625, side tank center at X = +-(0.625 + 0.22 + 0.625) = +-1.47m!
	var side_x: float = 1.47
	arr.append(_p(10, "radial_decoupler", Vector3( R_STD, 3.31, 0), 0.0, 1, 8, 400, "radial"))
	arr.append(_p(11, "radial_decoupler", Vector3(-R_STD, 3.31, 0), PI,  1, 8, 400, "radial"))
	arr.append(_p(12, "fuel_tank_large",  Vector3( side_x, 3.31, 0), 0.0, 0, 10, 401, "radial"))
	arr.append(_p(13, "fuel_tank_large",  Vector3(-side_x, 3.31, 0), PI,  0, 11, 401, "radial"))
	arr.append(_p(14, "nose_cone",        Vector3( side_x, 5.21, 0), 0.0, 0, 12, 402, "stack"))
	arr.append(_p(15, "nose_cone",        Vector3(-side_x, 5.21, 0), 0.0, 0, 13, 402, "stack"))
	arr.append(_p(16, "engine_main",      Vector3( side_x, 1.26, 0), 0.0, 0, 12, 403, "stack"))
	arr.append(_p(17, "engine_main",      Vector3(-side_x, 1.26, 0), 0.0, 0, 13, 403, "stack"))

	# Upper lander instruments (4x Landing Legs + 2x Solar + Science Dish)
	var uid := _add_radial_sym(arr, 18, "landing_leg", 6.22, R_STD, 4, 0, 5, 404, PI * 0.25)
	uid = _add_radial_sym(arr, uid, "solar_panel", 6.72, R_STD, 2, 0, 5, 405, 0.0)
	arr.append(_p(uid, "science_dish", Vector3(0.0, 6.72, -R_STD), PI * 0.5, 0, 5, 406, "radial"))
	return {"name": "Kerbal-X Explorer", "parts": arr}


func _make_preset_hopper() -> Dictionary:
	var arr: Array = []
	arr.append(_p(1, "command_pod",     Vector3(0, 4.00, 0), 0.0, 0, -1))
	arr.append(_p(2, "parachute",       Vector3(0, 4.96, 0), 0.0, 1, 1))
	arr.append(_p(3, "fuel_tank_small", Vector3(0, 2.65, 0), 0.0, 0, 1))
	arr.append(_p(4, "engine_main",     Vector3(0, 1.40, 0), 0.0, 0, 3))
	_add_radial_sym(arr, 5, "fin", 2.40, R_STD, 4, 0, 3, 100, PI * 0.25)
	return {"name": "Hopper Mk-I", "parts": arr}


func _make_preset_luna_lander() -> Dictionary:
	var arr: Array = []
	arr.append(_p(1, "command_pod",     Vector3(0, 8.58, 0), 0.0, 0, -1))
	arr.append(_p(2, "parachute",       Vector3(0, 9.54, 0), 0.0, 3, 1))
	arr.append(_p(3, "reaction_wheel",  Vector3(0, 7.61, 0), 0.0, 0, 1))
	arr.append(_p(4, "fuel_tank_small", Vector3(0, 6.79, 0), 0.0, 0, 3))
	arr.append(_p(5, "engine_vacuum",   Vector3(0, 5.74, 0), 0.0, 2, 4))
	arr.append(_p(6, "decoupler",       Vector3(0, 5.11, 0), 0.0, 1, 5))
	arr.append(_p(7, "fuel_tank_large", Vector3(0, 3.53, 0), 0.0, 0, 6))
	arr.append(_p(8, "engine_main",     Vector3(0, 1.48, 0), 0.0, 0, 7))
	var uid := _add_radial_sym(arr, 9, "landing_leg", 6.45, R_STD, 4, 0, 4, 200, PI * 0.25)
	uid = _add_radial_sym(arr, uid, "solar_panel", 6.95, R_STD, 2, 0, 4, 201, 0.0)
	arr.append(_p(uid, "science_dish", Vector3(0.0, 6.92, -R_STD), PI * 0.5, 0, 4, 202, "radial"))
	uid += 1
	uid = _add_radial_sym(arr, uid, "srb_booster", 3.15, R_STD, 2, 0, 7, 203, 0.0)
	_add_radial_sym(arr, uid, "fin", 2.65, R_STD, 4, 0, 7, 204, PI * 0.25)
	return {"name": "Luna Lander II", "parts": arr}


func _make_preset_ares_heavy() -> Dictionary:
	var arr: Array = []
	arr.append(_p(1,  "command_pod",     Vector3(0, 16.82, 0), 0.0, 0, -1))
	arr.append(_p(2,  "parachute",       Vector3(0, 17.78, 0), 0.0, 4, 1))
	arr.append(_p(3,  "reaction_wheel",  Vector3(0, 15.85, 0), 0.0, 0, 1))
	arr.append(_p(4,  "fuel_tank_small", Vector3(0, 15.03, 0), 0.0, 0, 3))
	arr.append(_p(5,  "engine_vacuum",   Vector3(0, 13.98, 0), 0.0, 3, 4))
	arr.append(_p(6,  "decoupler",       Vector3(0, 13.35, 0), 0.0, 2, 5))
	arr.append(_p(7,  "fuel_tank_large", Vector3(0, 11.77, 0), 0.0, 0, 6))
	arr.append(_p(8,  "engine_vacuum",   Vector3(0, 9.92,  0), 0.0, 1, 7))
	arr.append(_p(9,  "decoupler",       Vector3(0, 9.29,  0), 0.0, 1, 8))
	arr.append(_p(10, "fuel_tank_large", Vector3(0, 7.71,  0), 0.0, 0, 9))
	arr.append(_p(11, "fuel_tank_large", Vector3(0, 4.91,  0), 0.0, 0, 10))
	arr.append(_p(12, "engine_main",     Vector3(0, 2.86,  0), 0.0, 0, 11))
	var uid := _add_radial_sym(arr, 13, "landing_leg", 14.68, R_STD, 4, 0, 4, 300, PI * 0.25)
	uid = _add_radial_sym(arr, uid, "solar_panel", 15.18, R_STD, 2, 0, 4, 301, 0.0)
	arr.append(_p(uid, "science_dish", Vector3(0.0, 15.15, -R_STD), PI * 0.5, 0, 4, 302, "radial"))
	uid += 1
	uid = _add_radial_sym(arr, uid, "srb_booster", 4.65, R_STD, 4, 0, 11, 303, 0.0)
	_add_radial_sym(arr, uid, "fin", 4.10, R_STD, 4, 0, 11, 304, PI * 0.25)
	return {"name": "Ares Heavy III", "parts": arr}


func _make_preset_saturn_titan() -> Dictionary:
	var arr: Array = []
	# Showcases the new 1.875m Heavy Mk1-3 Pod, Tank Adapter, Rockomax Heavy Tank, Mainsail Engine & Thumper SRBs!
	# Parachute (0.42):      y = 12.61
	# Mk1-3 Pod (1.70):      y = 11.55
	# Heavy Decoupler (0.42):y = 10.49 (Stage 3)
	# Tank Adapter (1.10):   y = 9.73  (top 0.625, bottom 0.94 -> flip? No: Pod bottom is 0.94! Put Lander 1.25m or Heavy!)
	# Let's build: Parachute (0.42, 13.71) + Mk1 Pod (1.50, 12.75) + SAS (0.44, 11.78) + Small Tank (1.20, 10.96) + Terrier (0.90, 9.91)
	# + Decoupler (0.36, 9.28) + Tank Adapter (1.10, 8.55 -> top 0.625 at 9.10, bottom 0.94 at 8.00)
	# + Rockomax Heavy Tank (2.60, 6.70) + Heavy Decoupler (0.42, 5.19) + Rockomax Heavy Tank (2.60, 3.68) + Mainsail Heavy (1.80, 1.48)
	arr.append(_p(1,  "command_pod",     Vector3(0, 12.75, 0), 0.0, 0, -1))
	arr.append(_p(2,  "parachute",       Vector3(0, 13.71, 0), 0.0, 3, 1))
	arr.append(_p(3,  "reaction_wheel",  Vector3(0, 11.78, 0), 0.0, 0, 1))
	arr.append(_p(4,  "fuel_tank_small", Vector3(0, 10.96, 0), 0.0, 0, 3))
	arr.append(_p(5,  "engine_vacuum",   Vector3(0, 9.91,  0), 0.0, 2, 4))
	arr.append(_p(6,  "decoupler",       Vector3(0, 9.28,  0), 0.0, 2, 5))
	arr.append(_p(7,  "tank_adapter",    Vector3(0, 8.55,  0), 0.0, 0, 6))
	arr.append(_p(8,  "fuel_tank_heavy", Vector3(0, 6.70,  0), 0.0, 0, 7))
	arr.append(_p(9,  "fuel_tank_heavy", Vector3(0, 4.10,  0), 0.0, 0, 8))
	arr.append(_p(10, "engine_heavy",    Vector3(0, 1.90,  0), 0.0, 0, 9))
	var uid := _add_radial_sym(arr, 11, "landing_leg", 10.62, R_STD, 4, 0, 4, 500, PI * 0.25)
	uid = _add_radial_sym(arr, uid, "solar_panel", 11.12, R_STD, 2, 0, 4, 501, 0.0)
	uid = _add_radial_sym(arr, uid, "rcs_block", 11.78, R_STD, 4, 0, 3, 502, 0.0)
	uid = _add_radial_sym(arr, uid, "srb_heavy", 3.55, R_HVY, 4, 0, 9, 503, 0.0)
	_add_radial_sym(arr, uid, "fin", 3.10, R_HVY, 4, 0, 9, 504, PI * 0.25)
	return {"name": "Saturn Titan V", "parts": arr}
