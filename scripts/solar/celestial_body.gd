class_name CelestialBody
extends RefCounted

## Data & deterministic procedural planetary terrain model for each star/planet/moon.
## Exact same terrain height function drives the 3D planet sphere mesh, the high-res
## local landing patch, the radar altimeter, AND the rocket's landing-leg physics!

var id: String = ""
var display_name: String = ""
var subtitle: String = ""
var parent_id: String = "" # "" for Solis (Sun)
var is_star: bool = false

# Orbit around parent (circular ecliptic XZ plane for crisp, predictable launch windows!)
var orbit_radius: float = 0.0
var orbit_angle_0: float = 0.0
var orbit_angular_speed: float = 0.0

# Physical parameters
var radius: float = 1000.0
var gravity_surface: float = 9.81
var mu: float = 0.0 # G * M = gravity_surface * radius^2
var soi_radius: float = 10000.0
var rotation_speed: float = 0.0

# Atmosphere
var has_atmosphere: bool = false
var atmo_height: float = 0.0
var atmo_scale_height: float = 650.0
var atmo_density_sl: float = 1.225
var atmo_color: Color = Color(0.35, 0.65, 1.0)
var sky_zenith_color: Color = Color(0.08, 0.25, 0.58)
var sky_horizon_color: Color = Color(0.55, 0.78, 0.98)

# Surface appearance & procedural terrain
var terrain_amp: float = 120.0
var terrain_freq: float = 3.2
var has_ocean: bool = false
var color_low: Color = Color(0.12, 0.35, 0.65)
var color_mid: Color = Color(0.22, 0.52, 0.24)
var color_high: Color = Color(0.52, 0.48, 0.44)
var color_peak: Color = Color(0.92, 0.94, 0.96)
var map_color: Color = Color.WHITE
var science_multiplier: float = 1.0
var noise_seed: int = 42
const Biomes := preload("res://scripts/hyper/biomes.gd")
var biome_kind: int = -1 # set for generated worlds (see biomes.gd)
var warmth: float = 0.5
var leaf_hue: float = 0.28
var is_gas := false # no ground to stand on
var painted_map: Texture2D # made by the planet texture engine for worlds with no hand-made picture

# Solar-system formation metadata & Roche-limit planetary ring system
var formation_zone: String = "" # "inner_rocky", "habitable", "gas_giant", "ice_giant", "cold_outer", "moon"
var equilibrium_temp_k: float = 288.0
var bulk_density_gcc: float = 5.5
var tidally_locked: bool = false

var has_ring: bool = false
var ring_inner_ratio: float = 1.38
var ring_outer_ratio: float = 2.35
var ring_tilt_deg: float = 18.0
var ring_roll_deg: float = 0.0
var ring_color_inner: Color = Color(0.76, 0.70, 0.58)
var ring_color_outer: Color = Color(0.88, 0.84, 0.76)
var ring_opacity: float = 0.82
var ring_gap_pos: float = 0.62
var ring_gap_width: float = 0.075
var ring_seed: float = 17.0

# Live 64-bit universal position & velocity [x, y, z]
var pos_d: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])
var vel_d: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])

# Space Center launchpad sits at +Y pole of Terra with a smooth flat coastal plateau
const LAUNCHPAD_NORMAL: Vector3 = Vector3(0.0, 1.0, 0.0)

var _noise: FastNoiseLite
var _crater_noise: FastNoiseLite


func setup_noise() -> void:
	mu = gravity_surface * radius * radius
	_noise = FastNoiseLite.new()
	_noise.seed = noise_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 4
	_noise.frequency = terrain_freq

	_crater_noise = FastNoiseLite.new()
	_crater_noise.seed = noise_seed + 777
	_crater_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	_crater_noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	_crater_noise.frequency = terrain_freq * 2.2


## Exact terrain elevation above mean sea-level radius at unit normal `n`.
func get_terrain_height(n: Vector3) -> float:
	if is_star or is_gas or _noise == null:
		return 0.0
	var u := n.normalized()
	var h_raw: float = _noise.get_noise_3d(u.x, u.y, u.z) # approx -0.7..+0.7
	var h: float = 0.0

	if id == "terra":
		# Continents + mountain ranges + oceans clamped at sea level 0.0
		h = (h_raw + 0.06) * terrain_amp
		if h > 35.0:
			h += (h - 35.0) * 0.55
		if h > 8.0:
			# ridged mountain chains inland, then small bumps that show up close to the ground
			var ridge: float = 1.0 - absf(_noise.get_noise_3d(u.x * 6.0 + 9.0, u.y * 6.0, u.z * 6.0))
			var inland: float = clampf((h - 8.0) / 50.0, 0.0, 1.0)
			h += pow(ridge, 4.0) * 140.0 * inland * clampf(_noise.get_noise_3d(u.x * 1.7, u.y * 1.7 + 4.0, u.z * 1.7) * 3.0, 0.0, 1.0)
			h += _noise.get_noise_3d(u.x * 28.0, u.y * 28.0, u.z * 28.0) * 14.0 * inland
		# Smooth Space Center plateau around +Y pole (cos(angle) > 0.9992 -> ~480m radius)
		var dot_pad: float = u.dot(LAUNCHPAD_NORMAL)
		if dot_pad > 0.9965:
			var t: float = clampf((dot_pad - 0.9965) / 0.0022, 0.0, 1.0)
			var smooth_t: float = t * t * (3.0 - 2.0 * t)
			h = lerpf(maxf(h, 0.0), 0.0, smooth_t)
		else:
			h = maxf(h, 0.0)
	elif id == "nehal":
		# scattered islands and continents above a level sea, with soft hill ridges
		h = maxf((h_raw - 0.02) * terrain_amp, 0.0)
		if h > 12.0:
			var hills: float = 1.0 - absf(_noise.get_noise_3d(u.x * 5.0 + 3.0, u.y * 5.0, u.z * 5.0))
			h += pow(hills, 3.0) * 60.0 * clampf((h - 12.0) / 40.0, 0.0, 1.0)
	elif id == "luna":
		# the picture's own craters and dark seas, with rolling highlands between them
		var sea := LunaRelief.mare(u)
		h = h_raw * terrain_amp * 0.45 * (1.0 - sea * 0.85) - sea * 30.0
		h += LunaRelief.craters(u, radius)
		h += _noise.get_noise_3d(u.x * 24.0, u.y * 24.0, u.z * 24.0) * 3.5 * (1.0 - sea * 0.6)
	elif id == "laiba":
		# Cratered lunar highlands & maria
		var c: float = _crater_noise.get_noise_3d(u.x, u.y, u.z) # -1..0ish
		var crater_bowl: float = clampf(c + 0.72, -0.4, 0.35)
		h = h_raw * terrain_amp + crater_bowl * terrain_amp * 0.65
	elif id == "ares":
		# Rusty mesas, canyons & impact basins
		var ridge: float = 1.0 - absf(_noise.get_noise_3d(u.x * 1.4, u.y * 1.4, u.z * 1.4))
		h = h_raw * terrain_amp * 0.85 + (ridge - 0.5) * terrain_amp * 0.55
	elif id == "veridia":
		# Dense volcanic basins & emerald sea plateaus
		h = maxf((h_raw + 0.1) * terrain_amp, 0.0)
	elif id == "cryon":
		# Ridged icy plains & glacial fissures
		var fissure: float = absf(_noise.get_noise_3d(u.x * 2.1, u.y * 2.1, u.z * 2.1))
		h = h_raw * terrain_amp * 0.5 + fissure * terrain_amp * 0.6
	else:
		h = h_raw * terrain_amp
		if has_ocean and id.begins_with("x"):
			h = maxf((h_raw + 0.04) * terrain_amp, 0.0) # a level sea

	return h


## Exact surface radius from planet center at unit direction `n`.
func get_surface_radius(n: Vector3) -> float:
	return radius + get_terrain_height(n)


## Computes exact local surface normal by finite differences on the sphere.
func get_surface_normal(n: Vector3) -> Vector3:
	var u := n.normalized()
	if is_star:
		return u
	var ref := Vector3.RIGHT if absf(u.x) < 0.8 else Vector3.FORWARD
	var t1 := u.cross(ref).normalized()
	var t2 := u.cross(t1).normalized()
	var eps: float = 1.5 / maxf(radius, 100.0)
	var p0 := u * get_surface_radius(u)
	var p1 := (u + t1 * eps).normalized() * get_surface_radius(u + t1 * eps)
	var p2 := (u + t2 * eps).normalized() * get_surface_radius(u + t2 * eps)
	var surf_n := (p1 - p0).cross(p2 - p0).normalized()
	if surf_n.dot(u) < 0.0:
		surf_n = -surf_n
	return surf_n


## Biome color at unit normal `n` and elevation `h`.
func get_surface_color(n: Vector3, h: float) -> Color:
	if is_star:
		return color_peak
	if biome_kind >= 0:
		var at := n.normalized()
		return Biomes.surface(self, at, h, absf(at.z))
	if id == "luna":
		# grey dust, darker in the seas the picture draws, paler on the high rims
		var u_l := n.normalized()
		var grey := lerpf(0.36, 0.19, LunaRelief.mare(u_l)) + clampf(h / 400.0, -0.05, 0.07)
		grey += _noise.get_noise_3d(u_l.x * 40.0, u_l.y * 40.0, u_l.z * 40.0) * 0.06
		return Color(grey, grey * 0.99, grey * 0.96)
	if id == "terra":
		var u := n.normalized()
		var dot_pad: float = u.dot(LAUNCHPAD_NORMAL)
		var pad_lawn := smoothstep(0.99971, 0.99980, dot_pad)
		var pad_beach := smoothstep(0.99964, 0.99973, dot_pad) * (1.0 - pad_lawn)
		if pad_lawn > 0.99:
			return Color(0.20, 0.34, 0.14) # mown grass around the launch pad
		var latitude: float = absf(u.z) # the poles are on Z, so the launch site is on the equator
		var patch: float = _noise.get_noise_3d(u.x * 9.0, u.y * 9.0, u.z * 9.0)
		var base_col: Color
		if latitude + patch * 0.12 > 0.86:
			base_col = Color(0.90, 0.93, 0.96) # polar ice
		elif has_ocean and h <= 0.6:
			var depth: float = clampf(-(_noise.get_noise_3d(u.x, u.y, u.z) + 0.06) * 3.5, 0.0, 1.0)
			var sea_c := Color(0.10, 0.36, 0.52).lerp(Color(0.015, 0.07, 0.20), depth)
			# Smooth shallow coastal transition instead of hard vertex color jump at h=0.6
			base_col = sea_c.lerp(Color(0.70, 0.63, 0.44), smoothstep(0.05, 0.6, h))
		else:
			var forest := Color(0.07, 0.20, 0.07)
			var grass := Color(0.23, 0.36, 0.11)
			var desert := Color(0.66, 0.50, 0.28)
			var land := grass.lerp(forest, clampf(patch * 4.0, 0.0, 1.0))
			var dry: float = clampf((_noise.get_noise_3d(u.x * 2.3 + 5.0, u.y * 2.3, u.z * 2.3) - 0.05) * 5.0, 0.0, 1.0)
			land = land.lerp(desert, dry * (1.0 - clampf((latitude - 0.3) * 4.0, 0.0, 1.0)))
			# Smooth beach -> inland grass blend across 0.6..6.5m (eliminates hard band at h=4.0!)
			land = Color(0.70, 0.63, 0.44).lerp(land, smoothstep(2.2, 6.8, h + patch * 1.4))
			var rock: float = clampf((h - 70.0) / 70.0, 0.0, 1.0)
			land = land.lerp(Color(0.34, 0.30, 0.26), rock)
			base_col = land.lerp(Color(0.93, 0.95, 0.97), clampf((h - 185.0) / 45.0, 0.0, 1.0))
		if pad_beach > 0.001:
			base_col = base_col.lerp(Color(0.70, 0.63, 0.44), pad_beach)
		if pad_lawn > 0.001:
			base_col = base_col.lerp(Color(0.20, 0.34, 0.14), pad_lawn)
		return base_col
	elif id == "nehal":
		var v := n.normalized()
		var patch2: float = _noise.get_noise_3d(v.x * 8.0, v.y * 8.0, v.z * 8.0)
		if h <= 0.6:
			var depth2: float = clampf(-(_noise.get_noise_3d(v.x, v.y, v.z) - 0.02) * 3.5, 0.0, 1.0)
			return Color(0.08, 0.34, 0.56).lerp(color_low, depth2)
		if h < 4.0:
			return Color(0.95, 0.78, 0.68) # rose sand
		var soil := color_mid.lerp(color_high, clampf(patch2 * 3.0 + (h - 45.0) / 70.0, 0.0, 1.0))
		return soil.lerp(color_peak, clampf((h - 105.0) / 50.0, 0.0, 1.0))
	else:
		if has_ocean and id.begins_with("x") and h <= 0.6:
			return color_low
		var t2: float = clampf((h + terrain_amp * 0.6) / maxf(terrain_amp * 1.4, 1.0), 0.0, 1.0)
		if t2 < 0.35:
			return color_low.lerp(color_mid, t2 / 0.35)
		elif t2 < 0.75:
			return color_mid.lerp(color_high, (t2 - 0.35) / 0.40)
		return color_high.lerp(color_peak, (t2 - 0.75) / 0.25)


## Atmospheric density (kg/m^3) at sea-level altitude `alt_m`.
func get_atmo_density(alt_m: float) -> float:
	if not has_atmosphere or alt_m >= atmo_height:
		return 0.0
	var clamped_alt := maxf(alt_m, 0.0)
	var fade: float = clampf(1.0 - (clamped_alt / atmo_height), 0.0, 1.0)
	return atmo_density_sl * exp(-clamped_alt / maxf(atmo_scale_height, 50.0)) * minf(fade * 4.0, 1.0)


## Per-vertex ground material blend weights for triplanar terrain shading:
##   r = grass, g = dirt/soil, b = sand, a = snow/ice; implicit rock = max(0, 1 - (r+g+b+a)).
## Steep slopes additionally blend into stratified rock in planet_surface.gdshader.
func get_surface_material_weights(u: Vector3, h: float) -> Color:
	if is_star or is_gas or _noise == null:
		return Color(0.0, 0.0, 0.0, 0.0)

	var lat := absf(u.z) # poles are on Z axis

	if id == "terra":
		var dot_pad := u.dot(LAUNCHPAD_NORMAL)
		var pad_lawn_w := smoothstep(0.99971, 0.99980, dot_pad)
		if pad_lawn_w > 0.99:
			# Space Center plateau: manicured meadow grass + soft loam base
			return Color(0.86, 0.14, 0.0, 0.0)
		if pad_lawn_w > 0.001:
			return Color(0.0, 0.12, 0.88, 0.0).lerp(Color(0.86, 0.14, 0.0, 0.0), pad_lawn_w)
		if has_ocean and h <= 0.6:
			# Coastal seabed transitions seamlessly into beach sand at the waterline
			return Color(0.0, 0.12, 0.88, 0.0)

		var patch := _noise.get_noise_3d(u.x * 9.0, u.y * 9.0, u.z * 9.0)
		var dry := clampf((_noise.get_noise_3d(u.x * 2.3 + 5.0, u.y * 2.3, u.z * 2.3) - 0.05) * 5.0, 0.0, 1.0)
		var desert_w := dry * (1.0 - clampf((lat - 0.3) * 4.0, 0.0, 1.0))

		var snow_polar := smoothstep(0.76, 0.88, lat + patch * 0.12)
		var snow_peak := smoothstep(162.0, 212.0, h + patch * 16.0)
		var snow_w := clampf(maxf(snow_polar, snow_peak), 0.0, 1.0)

		var beach_w := 1.0 - smoothstep(2.6, 8.8, h + patch * 2.0)
		var rock_alt := smoothstep(60.0, 132.0, h + patch * 18.0)

		var rem := 1.0 - snow_w
		var rock_w := rem * rock_alt
		rem -= rock_w

		var sand_w := rem * clampf(maxf(beach_w, desert_w * 0.86), 0.0, 1.0)
		rem -= sand_w

		# Dirt emerges naturally in dry arid rims, forest floor patches, and alpine treeline collars
		var treeline_dirt := smoothstep(38.0, 74.0, h) * (1.0 - rock_alt) * 0.55
		var dry_dirt := desert_w * 0.45 + clampf(-patch * 0.65, 0.0, 0.32)
		var dirt_frac := clampf(0.14 + treeline_dirt + dry_dirt, 0.10, 0.78)
		var dirt_w := rem * dirt_frac
		var grass_w := rem - dirt_w
		return Color(grass_w, dirt_w, sand_w, snow_w)

	if id == "luna" or id == "laiba":
		# Cratered airless regolith: fine dust + granular soil + exposed crater bedrock
		var dust := clampf(0.5 + _noise.get_noise_3d(u.x * 16.0, u.y * 16.0, u.z * 16.0) * 0.8, 0.0, 1.0)
		var high_rock := smoothstep(22.0, 78.0, h)
		var dirt_w := (1.0 - high_rock) * lerpf(0.42, 0.66, dust)
		var sand_w := (1.0 - high_rock) * lerpf(0.28, 0.16, dust)
		return Color(0.0, dirt_w, sand_w, 0.0)

	if id == "ares":
		var patch_a := _noise.get_noise_3d(u.x * 8.0, u.y * 8.0, u.z * 8.0)
		var snow_a := smoothstep(0.87, 0.96, lat + patch_a * 0.08)
		var rock_a := smoothstep(terrain_amp * 0.18, terrain_amp * 0.62, h + patch_a * 16.0)
		var rem_a := (1.0 - snow_a) * (1.0 - rock_a)
		var sand_a := rem_a * clampf(0.56 + patch_a * 0.55, 0.25, 0.88)
		var dirt_a := rem_a - sand_a
		return Color(0.0, dirt_a, sand_a, snow_a)

	if id == "cryon":
		var fissure := absf(_noise.get_noise_3d(u.x * 2.1, u.y * 2.1, u.z * 2.1))
		var rock_c := smoothstep(0.22, 0.55, fissure) * 0.45
		var snow_c := clampf(0.92 - rock_c, 0.25, 0.95)
		return Color(0.0, 0.04, 0.0, snow_c)

	if id == "nehal":
		var patch_n := _noise.get_noise_3d(u.x * 8.0, u.y * 8.0, u.z * 8.0)
		if h <= 0.6:
			return Color(0.0, 0.10, 0.90, 0.0)
		var snow_n := smoothstep(98.0, 148.0, h + patch_n * 12.0)
		var beach_n := 1.0 - smoothstep(2.5, 9.5, h)
		var rock_n := smoothstep(42.0, 95.0, h + patch_n * 15.0)
		var rem_n := (1.0 - snow_n) * (1.0 - rock_n)
		var sand_n := rem_n * clampf(maxf(beach_n, 0.35 + patch_n * 0.35), 0.0, 1.0)
		var dirt_n := rem_n - sand_n
		return Color(0.0, dirt_n, sand_n, snow_n)

	if id == "veridia":
		var rock_v := smoothstep(40.0, 115.0, h)
		var sand_v := (1.0 - smoothstep(1.0, 9.0, h)) * 0.65
		var rem_v := maxf(1.0 - rock_v - sand_v, 0.0)
		return Color(0.0, rem_v * 0.85, sand_v, 0.0)

	# Generated worlds (biome_kind >= 0)
	if biome_kind >= 0:
		var p := u * 2.4
		var wet := _noise.get_noise_3d(p.x + 11.0, p.y, p.z) * 1.4 + _noise.get_noise_3d(p.x * 3.0, p.y * 3.0, p.z * 3.0) * 0.5
		var patch_b := _noise.get_noise_3d(u.x * 9.0, u.y * 9.0 + 4.0, u.z * 9.0)
		var high := clampf(h / maxf(terrain_amp * 0.6, 1.0), 0.0, 1.0)
		var rock_b := smoothstep(0.38, 0.74, high + patch_b * 0.2)
		match biome_kind:
			Biomes.Kind.TERRAN, Biomes.Kind.OCEAN, Biomes.Kind.TOXIC:
				if has_ocean and h <= 0.6:
					return Color(0.0, 0.14, 0.86, 0.0)
				var temp := 0.38 + warmth * 0.5 - pow(lat, 4.0) * 0.6 - high * 0.35 + patch_b * 0.12
				var snow_b := smoothstep(0.18, 0.07, temp)
				var rem_b := (1.0 - snow_b) * (1.0 - rock_b)
				var beach_b := (1.0 - smoothstep(2.5, 8.0, h)) * smoothstep(0.12, 0.22, temp)
				var dry_b := smoothstep(-0.05, -0.35, wet)
				var warm_b := smoothstep(0.42, 0.62, temp)
				var sand_b := rem_b * clampf(maxf(beach_b, dry_b * warm_b * 0.85), 0.0, 1.0)
				rem_b -= sand_b
				var tundra_b := smoothstep(0.32, 0.18, temp)
				var is_toxic := biome_kind == Biomes.Kind.TOXIC
				var dirt_frac_b := clampf((0.68 if is_toxic else 0.16) + tundra_b * 0.55 + dry_b * 0.28, 0.12, 0.92)
				var dirt_b := rem_b * dirt_frac_b
				var grass_b := rem_b - dirt_b
				return Color(grass_b, dirt_b, sand_b, snow_b)
			Biomes.Kind.DESERT:
				var snow_d := smoothstep(0.92, 0.99, lat + patch_b * 0.08)
				var rem_d := (1.0 - snow_d) * (1.0 - rock_b)
				var sand_d := rem_d * clampf(0.62 + patch_b * 0.45, 0.25, 0.92)
				return Color(0.0, rem_d - sand_d, sand_d, snow_d)
			Biomes.Kind.ICE:
				var snow_i := clampf((1.0 - rock_b * (1.0 - lat)) * 0.92, 0.15, 0.95)
				return Color(0.0, 0.05, 0.0, snow_i)
			Biomes.Kind.VOLCANIC:
				var ash_v := (1.0 - rock_b) * 0.65
				var sulphur_v := (1.0 - rock_b) * smoothstep(0.16, 0.42, patch_b) * 0.35
				return Color(0.0, ash_v, sulphur_v, 0.0)
			_:
				var frost_x := smoothstep(0.92, 0.99, lat + patch_b * 0.08)
				var rem_x := (1.0 - frost_x) * (1.0 - rock_b)
				return Color(0.0, rem_x * 0.62, rem_x * 0.38, frost_x)

	return Color(0.0, 0.5, 0.2, 0.0)


## True only on atmospheric worlds that actually possess grassy biomes.
## Airless moons, desert/ice/volcanic/toxic/barren worlds always return false.
func can_have_grass() -> bool:
	if is_star or is_gas or not has_atmosphere:
		return false
	if id == "terra":
		return true
	if biome_kind >= 0:
		return biome_kind == Biomes.Kind.TERRAN or biome_kind == Biomes.Kind.OCEAN
	return false


## Returns Vector4(r, g, b, density) for GPU grass at unit normal `u`, height `h`, and
## surface slope (`1.0 - clamp(normal.dot(u), 0, 1)`). density == 0.0 means NO grass here.
func get_grass_sample(u: Vector3, h: float, slope: float) -> Vector4:
	if not can_have_grass() or _noise == null:
		return Vector4.ZERO
	# Never grow on steep cliffs or rocky slopes
	var slope_fade := 1.0 - smoothstep(0.08, 0.20, slope)
	if slope_fade <= 0.01:
		return Vector4.ZERO

	var latitude := absf(u.z) # poles are on Z axis
	if id == "terra":
		var dot_pad := u.dot(LAUNCHPAD_NORMAL)
		# Space Center flat launch plateau around +Y: mown grass everywhere EXCEPT paved pads/roads/buildings
		if dot_pad > 0.99975:
			if SpaceCenter.is_paved_or_built(u, radius, 1.8):
				return Vector4.ZERO
			# Fade out smoothly before the coastal rim so no blade touches the shore
			var edge_fade := smoothstep(0.999765, 0.99981, dot_pad)
			if edge_fade <= 0.01:
				return Vector4.ZERO
			var n_patch := _noise.get_noise_3d(u.x * 26.0, u.y * 26.0, u.z * 26.0)
			var lawn := Color(0.19, 0.35, 0.12).lerp(Color(0.28, 0.42, 0.14), clampf(n_patch * 0.8 + 0.5, 0.0, 1.0))
			return Vector4(lawn.r, lawn.g, lawn.b, edge_fade * slope_fade * 0.92)
		# Everywhere else on Terra: never on ocean (<=0.6m) or sandy beach (<4.5m)
		if has_ocean and h < 4.8:
			return Vector4.ZERO
		var beach_fade := smoothstep(4.8, 8.5, h)
		var patch := _noise.get_noise_3d(u.x * 9.0, u.y * 9.0, u.z * 9.0)
		# Never on polar ice/snow
		var polar_fade := 1.0 - smoothstep(0.72, 0.84, latitude + patch * 0.12)
		if polar_fade <= 0.01:
			return Vector4.ZERO
		# Never on alpine rock or mountain snow
		var alt_fade := 1.0 - smoothstep(46.0, 72.0, h)
		if alt_fade <= 0.01:
			return Vector4.ZERO
		# Never on arid desert sand
		var dry := clampf((_noise.get_noise_3d(u.x * 2.3 + 5.0, u.y * 2.3, u.z * 2.3) - 0.05) * 5.0, 0.0, 1.0)
		var desert_mask := dry * (1.0 - clampf((latitude - 0.3) * 4.0, 0.0, 1.0))
		var arid_fade := 1.0 - smoothstep(0.22, 0.55, desert_mask)
		var dens := beach_fade * polar_fade * alt_fade * arid_fade * slope_fade
		if dens <= 0.02:
			return Vector4.ZERO
		var forest := Color(0.09, 0.24, 0.08)
		var meadow := Color(0.24, 0.39, 0.12)
		var col := meadow.lerp(forest, clampf(patch * 3.2 + 0.2, 0.0, 1.0))
		col = col.lerp(Color(0.42, 0.41, 0.18), desert_mask * 0.65)
		return Vector4(col.r, col.g, col.b, dens)

	# Generated living worlds (TERRAN / OCEAN)
	if has_ocean and h < 4.8:
		return Vector4.ZERO
	var beach_f := smoothstep(4.8, 8.5, h)
	var p := u * 2.4
	var wet := _noise.get_noise_3d(p.x + 11.0, p.y, p.z) * 1.4 + _noise.get_noise_3d(p.x * 3.0, p.y * 3.0, p.z * 3.0) * 0.5
	var patch2 := _noise.get_noise_3d(u.x * 9.0, u.y * 9.0 + 4.0, u.z * 9.0)
	var high := clampf(h / maxf(terrain_amp * 0.6, 1.0), 0.0, 1.0)
	var temp := 0.38 + warmth * 0.5 - pow(latitude, 4.0) * 0.6 - high * 0.35 + patch2 * 0.12
	var rock_f := 1.0 - smoothstep(0.32, 0.58, high + patch2 * 0.15)
	var cold_f := smoothstep(0.26, 0.36, temp) # exclude snow & frozen tundra
	var dry2 := smoothstep(-0.05, -0.35, wet)
	var warm2 := smoothstep(0.42, 0.62, temp)
	var desert_f := 1.0 - smoothstep(0.22, 0.55, dry2 * warm2)
	var dens2 := beach_f * rock_f * cold_f * desert_f * slope_fade
	if dens2 <= 0.02:
		return Vector4.ZERO
	var lush2 := smoothstep(-0.05, 0.3, wet)
	var grass_c := Color.from_hsv(leaf_hue, 0.62, 0.42)
	var sav_c := Color.from_hsv(lerpf(leaf_hue, 0.12, 0.65), 0.56, 0.50)
	var lush_c := Color.from_hsv(leaf_hue + 0.04, 0.72, 0.27)
	var col2 := grass_c.lerp(sav_c, warm2 * (1.0 - lush2)).lerp(lush_c, lush2)
	return Vector4(col2.r, col2.g, col2.b, dens2)
