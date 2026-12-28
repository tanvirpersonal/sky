extends RefCounted

## The biome engine for generated worlds. A world gets a kind from how warm it is and what it
## has (air, sea); every spot on it then gets its ground from temperature and moisture.
## Both the terrain you walk on and the painted map from space take their colours from here.

enum Kind { TERRAN, OCEAN, DESERT, ICE, VOLCANIC, BARREN, TOXIC }

const NAMES := {
	Kind.TERRAN: "Living World", Kind.OCEAN: "Ocean World", Kind.DESERT: "Desert World",
	Kind.ICE: "Ice World", Kind.VOLCANIC: "Volcanic World", Kind.BARREN: "Airless Rock",
	Kind.TOXIC: "Toxic World",
}


# warmth: 0 frozen at the edge of the system .. 1 scorched beside the star
static func choose(rng: RandomNumberGenerator, warmth: float, lively: bool) -> int:
	if lively:
		return Kind.OCEAN if rng.randf() < 0.25 else Kind.TERRAN
	var roll := rng.randf()
	if warmth > 0.72:
		return Kind.VOLCANIC if roll < 0.5 else (Kind.DESERT if roll < 0.8 else Kind.BARREN)
	if warmth < 0.3:
		return Kind.ICE if roll < 0.7 else Kind.BARREN
	return [Kind.DESERT, Kind.TOXIC, Kind.BARREN, Kind.TERRAN, Kind.ICE][rng.randi() % 5]


# sets air, sea, sky and map colour to suit the kind
static func dress(b: CelestialBody, rng: RandomNumberGenerator) -> void:
	var k := b.biome_kind
	b.has_atmosphere = k in [Kind.TERRAN, Kind.OCEAN, Kind.DESERT, Kind.TOXIC] or (k == Kind.ICE and rng.randf() < 0.5)
	b.has_ocean = k in [Kind.TERRAN, Kind.OCEAN, Kind.TOXIC]
	# most living worlds are green; a few grow red, violet or gold
	b.leaf_hue = rng.randf_range(0.22, 0.34)
	if rng.randf() < 0.3:
		b.leaf_hue = [0.02, 0.11, 0.78, 0.48][rng.randi() % 4]
	var air := 0.58
	var map := Color(0.35, 0.65, 0.9)
	match k:
		Kind.TERRAN, Kind.OCEAN:
			b.color_low = Color.from_hsv(rng.randf_range(0.54, 0.62), 0.85, 0.36)
			air = rng.randf_range(0.53, 0.63)
			map = Color.from_hsv(b.leaf_hue if k == Kind.TERRAN else 0.58, 0.6, 1.0)
		Kind.TOXIC:
			b.color_low = Color.from_hsv(rng.randf_range(0.20, 0.45), 0.7, 0.34)
			air = rng.randf_range(0.16, 0.42)
			map = Color.from_hsv(air, 0.6, 1.0)
		Kind.DESERT:
			air = rng.randf_range(0.04, 0.10)
			map = Color(0.95, 0.66, 0.36)
		Kind.ICE:
			map = Color(0.82, 0.92, 1.0)
		Kind.VOLCANIC:
			map = Color(1.0, 0.42, 0.24)
		Kind.BARREN:
			map = Color(0.72, 0.72, 0.74)
	b.map_color = map
	b.subtitle = NAMES[k]
	# the general palette, for anything that does not ask the biome engine
	b.color_mid = surface(b, Vector3(1, 0, 0), 20.0, 0.2)
	b.color_high = surface(b, Vector3(1, 0, 0), b.terrain_amp * 0.45, 0.2)
	b.color_peak = surface(b, Vector3(1, 0, 0), b.terrain_amp * 0.8, 0.6)
	if b.has_atmosphere:
		b.atmo_height = b.radius * 0.3
		b.atmo_scale_height = b.atmo_height * 0.2
		b.atmo_density_sl = rng.randf_range(0.5, 1.8)
		b.atmo_color = Color.from_hsv(air, 0.6, 1.0)
		b.sky_zenith_color = Color.from_hsv(air, 0.75, 0.42)
		b.sky_horizon_color = Color.from_hsv(air, 0.35, 0.95)


# ground colour at unit direction `u`, `h` metres up, `latitude` 0 at the equator .. 1 at a pole
static func surface(b: CelestialBody, u: Vector3, h: float, latitude: float) -> Color:
	var noise := b._noise
	var p := u * 2.4
	var wet := noise.get_noise_3d(p.x + 11.0, p.y, p.z) * 1.4 + noise.get_noise_3d(p.x * 3.0, p.y * 3.0, p.z * 3.0) * 0.5
	var patch := noise.get_noise_3d(u.x * 9.0, u.y * 9.0 + 4.0, u.z * 9.0)
	var high := clampf(h / maxf(b.terrain_amp * 0.6, 1.0), 0.0, 1.0)
	var rock := smoothstep(0.4, 0.75, high + patch * 0.2)

	match b.biome_kind:
		Kind.TERRAN, Kind.OCEAN, Kind.TOXIC:
			if b.has_ocean and h <= 0.6:
				return b.color_low
			var temp := 0.38 + b.warmth * 0.5 - pow(latitude, 4.0) * 0.6 - high * 0.35 + patch * 0.12
			if h < 4.0 and temp > 0.15:
				return Color(0.74, 0.66, 0.46) # beach
			var toxic := b.biome_kind == Kind.TOXIC
			var leaf := b.leaf_hue
			var grass := Color.from_hsv(leaf, 0.62, 0.40)
			var forest := Color.from_hsv(leaf + 0.03, 0.70, 0.21)
			var jungle := Color.from_hsv(leaf + 0.07, 0.85, 0.24)
			var savanna := Color.from_hsv(lerpf(leaf, 0.12, 0.65), 0.58, 0.54)
			var sand := Color(0.72, 0.56, 0.32)
			if toxic:
				grass = Color(0.36, 0.33, 0.18); forest = Color(0.20, 0.18, 0.12); jungle = Color(0.26, 0.34, 0.12)
				savanna = Color(0.52, 0.46, 0.20); sand = Color(0.60, 0.55, 0.28)
			var dry := smoothstep(-0.05, -0.35, wet)
			var lush := smoothstep(-0.05, 0.3, wet)
			var warm := smoothstep(0.42, 0.62, temp)
			var land := grass.lerp(savanna, warm * (1.0 - lush))
			land = land.lerp(forest.lerp(jungle, warm), lush)
			land = land.lerp(sand, dry * warm)
			land = land.lerp(Color(0.42, 0.42, 0.34), smoothstep(0.30, 0.20, temp)) # tundra
			land = land.lerp(Color(0.36, 0.31, 0.27), rock)
			return land.lerp(Color(0.92, 0.95, 0.98), smoothstep(0.17, 0.08, temp))
		Kind.DESERT:
			var land := Color(0.76, 0.54, 0.30).lerp(Color(0.62, 0.34, 0.18), smoothstep(-0.15, 0.25, wet))
			land = land.lerp(Color(0.88, 0.76, 0.52), smoothstep(0.05, 0.35, patch)) # dunes
			if h < -b.terrain_amp * 0.18:
				land = Color(0.86, 0.83, 0.76) # salt flats
			land = land.lerp(Color(0.40, 0.22, 0.15), rock) # mesas
			return land.lerp(Color(0.93, 0.90, 0.88), smoothstep(0.94, 0.99, latitude + patch * 0.08))
		Kind.ICE:
			var land := Color(0.88, 0.92, 0.96).lerp(Color(0.62, 0.76, 0.88), smoothstep(-0.2, 0.3, wet))
			var crack := 1.0 - absf(noise.get_noise_3d(u.x * 6.0, u.y * 6.0, u.z * 6.0 + 7.0))
			land = land.lerp(Color(0.20, 0.44, 0.62), smoothstep(0.93, 0.99, crack)) # blue fissures
			return land.lerp(Color(0.34, 0.34, 0.38), rock * (1.0 - latitude))
		Kind.VOLCANIC:
			var land := Color(0.14, 0.12, 0.12).lerp(Color(0.30, 0.22, 0.19), smoothstep(-0.2, 0.3, wet)) # basalt and ash
			land = land.lerp(Color(0.52, 0.42, 0.20), smoothstep(0.18, 0.4, patch)) # sulphur
			var flow := 1.0 - absf(noise.get_noise_3d(u.x * 4.0 + 2.0, u.y * 4.0, u.z * 4.0))
			land = land.lerp(Color(1.0, 0.34, 0.04), smoothstep(0.92, 0.98, flow) * (1.0 - high)) # lava
			return land.lerp(Color(0.24, 0.19, 0.18), rock)
		_:
			var tone := Color.from_hsv(b.leaf_hue, 0.08, 0.50)
			var land := tone.lerp(tone.darkened(0.45), smoothstep(-0.05, 0.3, wet)) # dark plains
			land = land.lerp(tone.lightened(0.3), smoothstep(0.35, 0.8, high))
			return land.lerp(Color(0.86, 0.90, 0.95), smoothstep(0.94, 0.99, latitude + patch * 0.08)) # polar frost
