class_name SolarSystem
extends RefCounted

const GasGiant := preload("res://scripts/hyper/gas_giant.gd")

## Complete Star System containing Solis (Sun) + 7 playable worlds:
##   1. Terra   — Home launch world (12 km radius, 9.81 m/s^2, blue atmosphere & oceans)
##   2. Luna    — Terra's cratered moon (3.2 km radius, 2.4 m/s^2, vacuum landing)
##   3. Veridia — Inner emerald/violet world (9.5 km radius, 11.2 m/s^2, thick atmosphere)
##   4. Ares    — Rusty red desert planet (8.2 km radius, 4.2 m/s^2, thin orange atmosphere)
##   5. Cryon   — Outer crystalline ice world (5.0 km radius, 3.0 m/s^2, icy haze)
##   6. Nehal   — Outermost golden island world (10 km radius, 8.4 m/s^2, rose sky & blue sea)
##   7. Laiba   — Nehal's pearl-pink moon (2.6 km radius, 1.8 m/s^2, vacuum landing)

# Proportions follow Kerbal Space Program: the sun is 436 home radii across and the home
# world circles it 22,660 radii out. Planet sizes themselves are unchanged.
var bodies: Dictionary = {} # id -> CelestialBody
var body_order: Array[String] = []
var belts: Array[Dictionary] = [] # System-wide debris rings: { kind, name, inner_m, outer_m, color, speck_color, opacity, seed }
var system_meta: Dictionary = {}  # Formation metadata: metallicity_feh, snow_m, co_m, binary, etc.
var sim_time: float = 0.0


func _init() -> void:
	_build_system()
	update_positions(0.0)


func _build_system() -> void:
	bodies.clear()
	body_order.clear()
	belts.clear()
	system_meta = {
		"metallicity_feh": 0.04,
		"snow_au": 2.7,
		"co_au": 8.5,
		"binary": "",
	}

	# 0. Solis — Central Star
	var sol := CelestialBody.new()
	sol.id = "solis"
	sol.display_name = "Solis"
	sol.subtitle = "G-Type Yellow Star"
	sol.parent_id = ""
	sol.is_star = true
	sol.radius = 436.0 * 12000.0
	sol.gravity_surface = 17.14 # -> mu = 4.69e14 m^3/s^2
	sol.soi_radius = 5.0e10
	sol.color_peak = Color(1.0, 0.94, 0.72)
	sol.map_color = Color(1.0, 0.88, 0.35)
	sol.setup_noise()
	_add(sol)

	# 1. Veridia — Inner Venus/Eve-like Planet
	var ver := CelestialBody.new()
	ver.id = "veridia"
	ver.display_name = "Veridia"
	ver.subtitle = "Emerald Dense-Atmosphere World"
	ver.parent_id = "solis"
	ver.orbit_radius = 16400.0 * 12000.0
	ver.orbit_angle_0 = 2.15
	ver.radius = 9500.0
	ver.gravity_surface = 11.2
	ver.soi_radius = 38000.0
	ver.rotation_speed = 0.0005
	ver.has_atmosphere = true
	ver.equilibrium_temp_k = 445.0
	ver.atmo_height = 4600.0
	ver.atmo_scale_height = 820.0
	ver.atmo_density_sl = 2.40
	ver.atmo_pressure_sl = 2.65
	ver.atmo_molar_mass = 42.0
	ver.atmo_color = Color(0.28, 0.92, 0.68)
	ver.sky_zenith_color = Color(0.08, 0.28, 0.24)
	ver.sky_horizon_color = Color(0.42, 0.88, 0.72)
	ver.terrain_amp = 165.0
	ver.terrain_freq = 2.6
	ver.has_ocean = true
	ver.color_low = Color(0.10, 0.34, 0.36)
	ver.color_mid = Color(0.24, 0.56, 0.46)
	ver.color_high = Color(0.46, 0.32, 0.58)
	ver.color_peak = Color(0.75, 0.62, 0.82)
	ver.map_color = Color(0.32, 0.95, 0.68)
	ver.science_multiplier = 2.6
	ver.noise_seed = 109
	ver.setup_noise()
	_add(ver)

	# 2. Terra — Home Launch World
	var ter := CelestialBody.new()
	ter.id = "terra"
	ter.display_name = "Terra"
	ter.subtitle = "Home World — Space Center"
	ter.parent_id = "solis"
	ter.orbit_radius = 22660.0 * 12000.0
	ter.orbit_angle_0 = 0.0
	ter.radius = 12000.0
	ter.gravity_surface = 9.81
	ter.soi_radius = 85000.0
	ter.rotation_speed = 0.0004
	ter.has_atmosphere = true
	ter.equilibrium_temp_k = 288.15
	ter.atmo_height = 3600.0
	ter.atmo_scale_height = 640.0
	ter.atmo_density_sl = 1.225
	ter.atmo_pressure_sl = 1.00
	ter.atmo_molar_mass = 28.97
	ter.atmo_color = Color(0.34, 0.68, 1.0)
	ter.sky_zenith_color = Color(0.06, 0.22, 0.56)
	ter.sky_horizon_color = Color(0.56, 0.78, 0.98)
	ter.terrain_amp = 190.0
	ter.terrain_freq = 2.8
	ter.has_ocean = true
	ter.color_low = Color(0.08, 0.28, 0.58)
	ter.color_mid = Color(0.20, 0.48, 0.22)
	ter.color_high = Color(0.48, 0.44, 0.38)
	ter.color_peak = Color(0.92, 0.95, 0.98)
	ter.map_color = Color(0.26, 0.66, 1.0)
	ter.science_multiplier = 1.0
	ter.noise_seed = 2026
	ter.setup_noise()
	_add(ter)

	# 3. Luna — Terra's Cratered Moon
	var lun := CelestialBody.new()
	lun.id = "luna"
	lun.display_name = "Luna"
	lun.subtitle = "Terra's Cratered Moon"
	lun.parent_id = "terra"
	lun.orbit_radius = 240000.0
	lun.orbit_angle_0 = 0.62 # Positioned ahead in prograde window for immediate fun launch!
	lun.radius = 3200.0
	lun.gravity_surface = 2.4
	lun.soi_radius = 15500.0
	lun.rotation_speed = 0.0002
	lun.has_atmosphere = false
	lun.equilibrium_temp_k = 250.0
	lun.atmo_height = 0.0
	lun.terrain_amp = 115.0
	lun.terrain_freq = 3.6
	lun.color_low = Color(0.30, 0.31, 0.34)
	lun.color_mid = Color(0.50, 0.52, 0.55)
	lun.color_high = Color(0.68, 0.69, 0.72)
	lun.color_peak = Color(0.82, 0.84, 0.86)
	lun.map_color = Color(0.78, 0.80, 0.85)
	lun.science_multiplier = 1.8
	lun.noise_seed = 884
	lun.setup_noise()
	_add(lun)

	# 4. Ares — Red Desert Planet (Mars/Duna analog)
	var are := CelestialBody.new()
	are.id = "ares"
	are.display_name = "Ares"
	are.subtitle = "Red Canyon Planet"
	are.parent_id = "solis"
	are.orbit_radius = 34500.0 * 12000.0
	are.orbit_angle_0 = 0.52 # Great early transfer phase angle ahead of Terra!
	are.radius = 8200.0
	are.gravity_surface = 4.2
	are.soi_radius = 44000.0
	are.rotation_speed = 0.0005
	are.has_atmosphere = true
	are.equilibrium_temp_k = 215.0
	are.atmo_height = 2400.0
	are.atmo_scale_height = 510.0
	are.atmo_density_sl = 0.42
	are.atmo_pressure_sl = 0.30
	are.atmo_molar_mass = 44.01
	are.atmo_color = Color(0.92, 0.48, 0.24)
	are.sky_zenith_color = Color(0.28, 0.12, 0.08)
	are.sky_horizon_color = Color(0.86, 0.48, 0.28)
	are.terrain_amp = 185.0
	are.terrain_freq = 3.0
	are.color_low = Color(0.42, 0.16, 0.10)
	are.color_mid = Color(0.68, 0.30, 0.16)
	are.color_high = Color(0.82, 0.44, 0.24)
	are.color_peak = Color(0.92, 0.86, 0.82)
	are.map_color = Color(0.96, 0.42, 0.22)
	are.science_multiplier = 2.4
	are.noise_seed = 404
	are.setup_noise()
	_add(are)

	# Jove — the ringed gas giant, just beyond the H2O snow line
	var jov := CelestialBody.new()
	jov.id = "jove"
	jov.display_name = "Jove"
	jov.parent_id = "solis"
	jov.orbit_radius = 600000000.0
	jov.orbit_angle_0 = 4.1
	jov.noise_seed = 5150
	var bands := RandomNumberGenerator.new()
	bands.seed = 5150
	GasGiant.make(jov, bands, 0)
	jov.subtitle = "Ringed Gas Giant"
	jov.formation_zone = "gas_giant"
	jov.equilibrium_temp_k = 148.0
	jov.bulk_density_gcc = 1.15
	jov.radius = 90000.0
	jov.gravity_surface = 7.85
	jov.atmo_height = 18000.0
	jov.atmo_scale_height = 3200.0
	jov.atmo_density_sl = 4.50
	jov.atmo_pressure_sl = 6.50
	jov.atmo_molar_mass = 2.3
	jov.has_ring = true
	jov.ring_inner_ratio = 1.36
	jov.ring_outer_ratio = 2.42
	jov.ring_tilt_deg = 22.0
	jov.ring_roll_deg = -10.0
	jov.ring_color_inner = Color(0.76, 0.68, 0.54)
	jov.ring_color_outer = Color(0.92, 0.86, 0.76)
	jov.ring_opacity = 0.88
	jov.ring_gap_pos = 0.62
	jov.ring_gap_width = 0.075
	jov.ring_seed = 42.0
	jov.setup_noise()
	_add(jov)

	# 5. Cryon — Outer Crystalline Ice World
	var cry := CelestialBody.new()
	cry.id = "cryon"
	cry.display_name = "Cryon"
	cry.subtitle = "Outer Crystalline Ice World"
	cry.parent_id = "solis"
	cry.orbit_radius = 68000.0 * 12000.0
	cry.orbit_angle_0 = -0.75
	cry.radius = 5000.0
	cry.gravity_surface = 3.0
	cry.soi_radius = 48000.0
	cry.rotation_speed = 0.0003
	cry.has_atmosphere = true
	cry.equilibrium_temp_k = 118.0
	cry.atmo_height = 1350.0
	cry.atmo_scale_height = 320.0
	cry.atmo_density_sl = 0.18
	cry.atmo_pressure_sl = 0.14
	cry.atmo_molar_mass = 26.5
	cry.atmo_color = Color(0.58, 0.86, 1.0)
	cry.sky_zenith_color = Color(0.04, 0.10, 0.22)
	cry.sky_horizon_color = Color(0.45, 0.72, 0.90)
	cry.terrain_amp = 135.0
	cry.terrain_freq = 3.4
	cry.color_low = Color(0.24, 0.44, 0.62)
	cry.color_mid = Color(0.58, 0.78, 0.92)
	cry.color_high = Color(0.80, 0.91, 0.98)
	cry.color_peak = Color(0.96, 0.98, 1.0)
	cry.map_color = Color(0.62, 0.90, 1.0)
	cry.science_multiplier = 3.5
	cry.noise_seed = 999
	cry.setup_noise()
	_add(cry)

	# 6. Nehal — Golden Island World
	var neh := CelestialBody.new()
	neh.id = "nehal"
	neh.display_name = "Nehal"
	neh.subtitle = "Golden Island World"
	neh.parent_id = "solis"
	neh.orbit_radius = 114600.0 * 12000.0
	neh.orbit_angle_0 = 1.35
	neh.radius = 10000.0
	neh.gravity_surface = 8.4
	neh.soi_radius = 78000.0
	neh.rotation_speed = 0.0004
	neh.has_atmosphere = true
	neh.equilibrium_temp_k = 296.0
	neh.atmo_height = 3300.0
	neh.atmo_scale_height = 620.0
	neh.atmo_density_sl = 1.05
	neh.atmo_pressure_sl = 0.90
	neh.atmo_molar_mass = 29.4
	neh.atmo_color = Color(1.00, 0.64, 0.70)
	neh.sky_zenith_color = Color(0.20, 0.16, 0.42)
	neh.sky_horizon_color = Color(0.98, 0.70, 0.66)
	neh.terrain_amp = 175.0
	neh.terrain_freq = 2.7
	neh.has_ocean = true
	neh.color_low = Color(0.04, 0.12, 0.34)
	neh.color_mid = Color(0.80, 0.62, 0.22)
	neh.color_high = Color(0.62, 0.32, 0.22)
	neh.color_peak = Color(0.98, 0.90, 0.86)
	neh.map_color = Color(1.00, 0.76, 0.36)
	neh.science_multiplier = 4.0
	neh.noise_seed = 1507
	neh.setup_noise()
	_add(neh)

	# 7. Laiba — Nehal's Pearl Moon
	var lai := CelestialBody.new()
	lai.id = "laiba"
	lai.display_name = "Laiba"
	lai.subtitle = "Nehal's Pearl Moon"
	lai.parent_id = "nehal"
	lai.orbit_radius = 220000.0
	lai.orbit_angle_0 = 2.4
	lai.radius = 2600.0
	lai.gravity_surface = 1.8
	lai.soi_radius = 11000.0
	lai.rotation_speed = 0.0002
	lai.has_atmosphere = false
	lai.equilibrium_temp_k = 230.0
	lai.atmo_height = 0.0
	lai.terrain_amp = 90.0
	lai.terrain_freq = 3.8
	lai.color_low = Color(0.46, 0.36, 0.44)
	lai.color_mid = Color(0.72, 0.60, 0.66)
	lai.color_high = Color(0.88, 0.78, 0.80)
	lai.color_peak = Color(0.98, 0.94, 0.92)
	lai.map_color = Color(0.96, 0.78, 0.86)
	lai.science_multiplier = 4.5
	lai.noise_seed = 2711
	lai.setup_noise()
	_add(lai)

	# Compute true Keplerian angular orbital speeds w = sqrt(mu_parent / r^3)
	for bid in body_order:
		var b: CelestialBody = bodies[bid]
		if b.parent_id != "" and bodies.has(b.parent_id):
			var p: CelestialBody = bodies[b.parent_id]
			b.orbit_angular_speed = sqrt(p.mu / pow(b.orbit_radius, 3.0))
			# sphere of influence from the two masses, as in patched conics
			b.soi_radius = b.orbit_radius * pow(b.mu / p.mu, 0.4)

	# Solis system protoplanetary debris belts:
	#  1) Main Rocky Asteroid Belt between Ares (414M m) and Jove (600M m) at the H2O frost line
	#  2) Cold Outer Ice Ring (Kuiper Ring) beyond Nehal (1.375B m)
	belts = [
		{
			"kind": "rocky_belt",
			"name": "Inner Asteroid Belt",
			"inner_m": 465000000.0,
			"outer_m": 538000000.0,
			"color": Color(0.68, 0.56, 0.44),
			"speck_color": Color(0.95, 0.84, 0.70),
			"opacity": 0.30,
			"seed": 11.0,
		},
		{
			"kind": "cold_ring",
			"name": "Cold Outer Ice Ring",
			"inner_m": 1580000000.0,
			"outer_m": 2180000000.0,
			"color": Color(0.46, 0.74, 0.94),
			"speck_color": Color(0.86, 0.97, 1.0),
			"opacity": 0.32,
			"seed": 29.0,
		},
	]


func _add(b: CelestialBody) -> void:
	bodies[b.id] = b
	body_order.append(b.id)


func get_body(body_id: String) -> CelestialBody:
	return bodies.get(body_id, null)


## Updates 64-bit positions & orbital velocities of all celestial bodies at universal time `t`.
func update_positions(t: float) -> void:
	var advanced: bool = absf(t - sim_time) > 1e-9
	sim_time = t
	# Order guarantees parents (solis -> terra -> luna) update before children!
	for bid in body_order:
		var b: CelestialBody = bodies[bid]
		if advanced:
			b.prev_pos_d = b.pos_d.duplicate()
			b.prev_vel_d = b.vel_d.duplicate()
			b.update_epoch += 1
		if b.parent_id == "":
			b.pos_d = OrbitalMath.v64(0.0, 0.0, 0.0)
			b.vel_d = OrbitalMath.v64(0.0, 0.0, 0.0)
		else:
			var p: CelestialBody = bodies[b.parent_id]
			var ang: float = b.orbit_angle_0 + b.orbit_angular_speed * t
			var r: float = b.orbit_radius
			var v: float = r * b.orbit_angular_speed
			b.pos_d = OrbitalMath.v64(
				p.pos_d[0] + cos(ang) * r,
				p.pos_d[1],
				p.pos_d[2] - sin(ang) * r
			)
			b.vel_d = OrbitalMath.v64(
				p.vel_d[0] - sin(ang) * v,
				p.vel_d[1],
				p.vel_d[2] - cos(ang) * v
			)
		if not advanced:
			b.prev_pos_d = b.pos_d.duplicate()
			b.prev_vel_d = b.vel_d.duplicate()


## Finds the smallest-SOI celestial body currently dominating `ship_pos_d` (patched conics!).
func find_dominant_body(ship_pos_d: PackedFloat64Array) -> CelestialBody:
	var best: CelestialBody = bodies["solis"]
	var best_soi: float = best.soi_radius
	for bid in body_order:
		var b: CelestialBody = bodies[bid]
		if b.is_star:
			continue
		var d: float = OrbitalMath.dist64(ship_pos_d, b.pos_d)
		if d <= b.soi_radius and b.soi_radius < best_soi:
			best = b
			best_soi = b.soi_radius
	return best
