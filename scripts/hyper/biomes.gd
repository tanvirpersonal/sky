extends RefCounted

## Unified, deterministic, data-driven planetary Biome Engine.
## Seed + planet type (temperature, moisture, height, latitude) decide:
##   - Biomes (smooth Gaussian border blending, zero hard seams)
##   - Surface colours (both close-up LOD terrain and orbital PlanetPainter maps)
##   - 5-layer triplanar material weights (grass, dirt, sand, snow, rock)
##   - Terrain shape (continents, ridges, stepped mesas, craters, glacial/lava fissures)
##   - Surface rock scatter (density, scale, geological tint)
##   - GPU grass eligibility & biome foliage hue (atmospheric grassy biomes only)
##
## Adding a new biome requires ONLY appending a data dictionary to BIOME_CATALOG.

enum Kind { TERRAN, OCEAN, DESERT, ICE, VOLCANIC, BARREN, TOXIC }

const NAMES := {
	Kind.TERRAN: "Living World",
	Kind.OCEAN: "Ocean World",
	Kind.DESERT: "Desert World",
	Kind.ICE: "Ice World",
	Kind.VOLCANIC: "Volcanic World",
	Kind.BARREN: "Airless Rock",
	Kind.TOXIC: "Toxic World",
}

# Planet-type geological shape & climate defaults (pure data)
const WORLD_PROFILES := {
	Kind.TERRAN: {
		"can_ocean": true, "can_grass": true, "sea_bias": 0.04,
		"ridge_amp": 0.62, "mesa_step": 0.0, "crater_amp": 0.0, "fissure_amp": 0.0, "detail_amp": 0.075,
	},
	Kind.OCEAN: {
		"can_ocean": true, "can_grass": true, "sea_bias": -0.14,
		"ridge_amp": 0.56, "mesa_step": 0.0, "crater_amp": 0.0, "fissure_amp": 0.0, "detail_amp": 0.065,
	},
	Kind.DESERT: {
		"can_ocean": false, "can_grass": false, "sea_bias": 0.0,
		"ridge_amp": 0.36, "mesa_step": 0.44, "crater_amp": 0.14, "fissure_amp": 0.0, "detail_amp": 0.060,
	},
	Kind.ICE: {
		"can_ocean": false, "can_grass": false, "sea_bias": 0.0,
		"ridge_amp": 0.26, "mesa_step": 0.0, "crater_amp": 0.10, "fissure_amp": 0.58, "detail_amp": 0.050,
	},
	Kind.VOLCANIC: {
		"can_ocean": false, "can_grass": false, "sea_bias": 0.0,
		"ridge_amp": 0.72, "mesa_step": 0.14, "crater_amp": 0.22, "fissure_amp": 0.48, "detail_amp": 0.085,
	},
	Kind.BARREN: {
		"can_ocean": false, "can_grass": false, "sea_bias": 0.0,
		"ridge_amp": 0.20, "mesa_step": 0.0, "crater_amp": 0.78, "fissure_amp": 0.0, "detail_amp": 0.060,
	},
	Kind.TOXIC: {
		"can_ocean": true, "can_grass": false, "sea_bias": 0.02,
		"ridge_amp": 0.46, "mesa_step": 0.30, "crater_amp": 0.08, "fissure_amp": 0.16, "detail_amp": 0.070,
	},
}

# Declarative biome catalog (pure data — add new biomes here with zero code changes!).
# Climate axes:
#   temp:     [center, spread] in 0..1 (optional)
#   moisture: [center, spread] in 0..1 (optional)
#   height:   [center, spread] normalized h / terrain_amp (optional)
#   lat:      [center, spread] abs(u.z) in 0..1 (optional)
# Material weights `mat`: Color(grass, dirt, sand, snow); implicit rock = 1 - sum.
const BIOME_CATALOG: Array[Dictionary] = [
	# --- LIVING & OCEAN WORLDS ---
	{
		"id": "coastal_beach", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"height": [0.015, 0.042], "temp": [0.62, 0.55], "priority": 1.35,
		"color": Color(0.73, 0.64, 0.44), "color_alt": Color(0.66, 0.57, 0.39),
		"use_sand_tint": true,
		"mat": Color(0.0, 0.10, 0.90, 0.0),
		"grass": 0.0, "rock": 0.12, "rock_scale": 0.7, "rock_color": Color(0.54, 0.49, 0.40),
	},
	{
		"id": "temperate_meadow", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"temp": [0.48, 0.24], "moisture": [0.50, 0.28], "height": [0.22, 0.28], "priority": 1.15,
		"color": Color(0.22, 0.38, 0.12), "color_alt": Color(0.28, 0.42, 0.14),
		"use_leaf_hue": true, "leaf_hue_shift": 0.0, "leaf_sat": 0.64, "leaf_val": 0.41,
		"mat": Color(0.84, 0.16, 0.0, 0.0),
		"grass": 0.94, "rock": 0.22, "rock_scale": 0.9, "rock_color": Color(0.38, 0.37, 0.34),
	},
	{
		"id": "lush_forest", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"temp": [0.42, 0.24], "moisture": [0.78, 0.26], "height": [0.26, 0.30], "priority": 1.15,
		"color": Color(0.08, 0.22, 0.08), "color_alt": Color(0.13, 0.28, 0.10),
		"use_leaf_hue": true, "leaf_hue_shift": 0.03, "leaf_sat": 0.72, "leaf_val": 0.24,
		"mat": Color(0.74, 0.26, 0.0, 0.0),
		"grass": 0.80, "rock": 0.30, "rock_scale": 1.0, "rock_color": Color(0.33, 0.34, 0.30),
	},
	{
		"id": "tropical_jungle", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"temp": [0.76, 0.24], "moisture": [0.82, 0.26], "height": [0.20, 0.26], "priority": 1.18,
		"color": Color(0.07, 0.26, 0.10), "color_alt": Color(0.14, 0.34, 0.12),
		"use_leaf_hue": true, "leaf_hue_shift": 0.06, "leaf_sat": 0.84, "leaf_val": 0.27,
		"mat": Color(0.78, 0.22, 0.0, 0.0),
		"grass": 0.90, "rock": 0.26, "rock_scale": 1.0, "rock_color": Color(0.28, 0.31, 0.25),
	},
	{
		"id": "golden_savanna", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"temp": [0.68, 0.24], "moisture": [0.30, 0.24], "height": [0.24, 0.28], "priority": 1.10,
		"color": Color(0.50, 0.44, 0.18), "color_alt": Color(0.58, 0.48, 0.22),
		"use_leaf_hue": true, "leaf_hue_shift": -0.14, "leaf_sat": 0.58, "leaf_val": 0.52,
		"mat": Color(0.58, 0.28, 0.14, 0.0),
		"grass": 0.62, "rock": 0.38, "rock_scale": 1.1, "rock_color": Color(0.46, 0.40, 0.32),
	},
	{
		"id": "arid_desert", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"temp": [0.76, 0.26], "moisture": [0.10, 0.20], "height": [0.24, 0.32], "priority": 1.20,
		"color": Color(0.72, 0.55, 0.31), "color_alt": Color(0.64, 0.46, 0.25),
		"use_sand_tint": true,
		"mat": Color(0.0, 0.18, 0.82, 0.0),
		"grass": 0.0, "rock": 0.36, "rock_scale": 1.1, "rock_color": Color(0.54, 0.40, 0.26),
	},
	{
		"id": "subarctic_tundra", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"temp": [0.22, 0.16], "moisture": [0.50, 0.45], "height": [0.32, 0.36], "priority": 1.15,
		"color": Color(0.38, 0.39, 0.31), "color_alt": Color(0.44, 0.41, 0.34),
		"mat": Color(0.24, 0.64, 0.0, 0.12),
		"grass": 0.16, "rock": 0.56, "rock_scale": 1.0, "rock_color": Color(0.40, 0.39, 0.38),
	},
	{
		"id": "alpine_rock", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"height": [0.70, 0.28], "temp": [0.36, 0.42], "priority": 1.30,
		"color": Color(0.36, 0.33, 0.30), "color_alt": Color(0.28, 0.26, 0.24),
		"use_rock_tint": true,
		"mat": Color(0.0, 0.14, 0.0, 0.06),
		"grass": 0.0, "rock": 0.95, "rock_scale": 1.35, "rock_color": Color(0.36, 0.34, 0.32),
	},
	{
		"id": "polar_snow", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"temp": [0.02, 0.14], "priority": 1.55,
		"color": Color(0.92, 0.95, 0.98), "color_alt": Color(0.84, 0.89, 0.95),
		"mat": Color(0.0, 0.0, 0.0, 1.0),
		"grass": 0.0, "rock": 0.22, "rock_scale": 0.9, "rock_color": Color(0.60, 0.64, 0.70),
	},
	{
		"id": "alpine_peak_snow", "kinds": [Kind.TERRAN, Kind.OCEAN],
		"height": [1.18, 0.26], "priority": 1.60,
		"color": Color(0.93, 0.95, 0.98), "color_alt": Color(0.86, 0.90, 0.95),
		"mat": Color(0.0, 0.0, 0.0, 1.0),
		"grass": 0.0, "rock": 0.28, "rock_scale": 0.95, "rock_color": Color(0.56, 0.60, 0.66),
	},

	# --- DESERT WORLDS ---
	{
		"id": "dune_sea", "kinds": [Kind.DESERT],
		"moisture": [0.22, 0.36], "height": [0.05, 0.38], "priority": 1.15,
		"color": Color(0.80, 0.58, 0.32), "color_alt": Color(0.88, 0.74, 0.48),
		"use_sand_tint": true,
		"mat": Color(0.0, 0.16, 0.84, 0.0),
		"grass": 0.0, "rock": 0.26, "rock_scale": 0.95, "rock_color": Color(0.58, 0.38, 0.22),
	},
	{
		"id": "red_badlands", "kinds": [Kind.DESERT],
		"moisture": [0.74, 0.36], "height": [0.18, 0.40], "priority": 1.12,
		"color": Color(0.64, 0.33, 0.18), "color_alt": Color(0.54, 0.26, 0.15),
		"use_sand_tint": true,
		"mat": Color(0.0, 0.56, 0.28, 0.0),
		"grass": 0.0, "rock": 0.64, "rock_scale": 1.2, "rock_color": Color(0.46, 0.24, 0.15),
	},
	{
		"id": "salt_flats", "kinds": [Kind.DESERT],
		"height": [-0.46, 0.24], "priority": 1.28,
		"color": Color(0.87, 0.83, 0.74), "color_alt": Color(0.80, 0.76, 0.68),
		"mat": Color(0.0, 0.40, 0.60, 0.0),
		"grass": 0.0, "rock": 0.08, "rock_scale": 0.6, "rock_color": Color(0.72, 0.68, 0.62),
	},
	{
		"id": "canyon_mesa", "kinds": [Kind.DESERT],
		"height": [0.72, 0.32], "priority": 1.32,
		"color": Color(0.44, 0.23, 0.15), "color_alt": Color(0.36, 0.19, 0.13),
		"use_rock_tint": true,
		"mat": Color(0.0, 0.12, 0.14, 0.0),
		"grass": 0.0, "rock": 0.96, "rock_scale": 1.45, "rock_color": Color(0.40, 0.22, 0.16),
	},
	{
		"id": "desert_frost", "kinds": [Kind.DESERT],
		"lat": [0.98, 0.08], "priority": 1.65,
		"color": Color(0.93, 0.90, 0.87), "color_alt": Color(0.86, 0.84, 0.82),
		"mat": Color(0.0, 0.10, 0.08, 0.82),
		"grass": 0.0, "rock": 0.25, "rock_scale": 0.85, "rock_color": Color(0.68, 0.64, 0.62),
	},

	# --- ICE WORLDS ---
	{
		"id": "glacial_plains", "kinds": [Kind.ICE],
		"moisture": [0.28, 0.42], "height": [0.10, 0.42], "priority": 1.15,
		"color": Color(0.88, 0.93, 0.98), "color_alt": Color(0.78, 0.87, 0.95),
		"mat": Color(0.0, 0.04, 0.0, 0.94),
		"grass": 0.0, "rock": 0.24, "rock_scale": 0.9, "rock_color": Color(0.66, 0.78, 0.88),
	},
	{
		"id": "blue_ice_shelf", "kinds": [Kind.ICE],
		"moisture": [0.76, 0.36], "height": [-0.14, 0.38], "priority": 1.18,
		"color": Color(0.56, 0.74, 0.88), "color_alt": Color(0.36, 0.58, 0.76),
		"mat": Color(0.0, 0.06, 0.0, 0.86),
		"grass": 0.0, "rock": 0.34, "rock_scale": 1.0, "rock_color": Color(0.46, 0.64, 0.78),
	},
	{
		"id": "cryo_ridge", "kinds": [Kind.ICE],
		"height": [0.68, 0.30], "lat": [0.25, 0.58], "priority": 1.25,
		"color": Color(0.38, 0.42, 0.48), "color_alt": Color(0.52, 0.58, 0.66),
		"use_rock_tint": true,
		"mat": Color(0.0, 0.10, 0.0, 0.36),
		"grass": 0.0, "rock": 0.88, "rock_scale": 1.35, "rock_color": Color(0.42, 0.46, 0.52),
	},

	# --- VOLCANIC WORLDS ---
	{
		"id": "basalt_ash", "kinds": [Kind.VOLCANIC],
		"moisture": [0.42, 0.45], "height": [0.06, 0.42], "priority": 1.15,
		"color": Color(0.16, 0.14, 0.14), "color_alt": Color(0.28, 0.21, 0.18),
		"mat": Color(0.0, 0.62, 0.12, 0.0),
		"grass": 0.0, "rock": 0.74, "rock_scale": 1.2, "rock_color": Color(0.22, 0.19, 0.18),
	},
	{
		"id": "sulphur_crust", "kinds": [Kind.VOLCANIC],
		"moisture": [0.80, 0.30], "height": [0.24, 0.36], "priority": 1.18,
		"color": Color(0.56, 0.46, 0.18), "color_alt": Color(0.42, 0.34, 0.16),
		"mat": Color(0.0, 0.34, 0.46, 0.0),
		"grass": 0.0, "rock": 0.52, "rock_scale": 1.0, "rock_color": Color(0.44, 0.36, 0.18),
	},
	{
		"id": "obsidian_peaks", "kinds": [Kind.VOLCANIC],
		"height": [0.74, 0.30], "priority": 1.34,
		"color": Color(0.22, 0.18, 0.18), "color_alt": Color(0.12, 0.11, 0.12),
		"use_rock_tint": true,
		"mat": Color(0.0, 0.08, 0.0, 0.0),
		"grass": 0.0, "rock": 0.98, "rock_scale": 1.5, "rock_color": Color(0.18, 0.16, 0.16),
	},

	# --- BARREN / AIRLESS ROCK WORLDS ---
	{
		"id": "dark_maria", "kinds": [Kind.BARREN],
		"height": [-0.30, 0.34], "moisture": [0.68, 0.42], "priority": 1.18,
		"color": Color(0.26, 0.26, 0.28), "color_alt": Color(0.34, 0.33, 0.35),
		"use_rock_tint": true,
		"mat": Color(0.0, 0.54, 0.34, 0.0),
		"grass": 0.0, "rock": 0.44, "rock_scale": 0.95, "rock_color": Color(0.30, 0.30, 0.32),
	},
	{
		"id": "crater_highlands", "kinds": [Kind.BARREN],
		"height": [0.36, 0.44], "priority": 1.20,
		"color": Color(0.54, 0.53, 0.52), "color_alt": Color(0.44, 0.43, 0.42),
		"use_rock_tint": true,
		"mat": Color(0.0, 0.36, 0.18, 0.0),
		"grass": 0.0, "rock": 0.88, "rock_scale": 1.3, "rock_color": Color(0.48, 0.47, 0.46),
	},
	{
		"id": "regolith_frost", "kinds": [Kind.BARREN],
		"lat": [0.98, 0.08], "priority": 1.55,
		"color": Color(0.84, 0.88, 0.94), "color_alt": Color(0.76, 0.80, 0.86),
		"mat": Color(0.0, 0.20, 0.16, 0.64),
		"grass": 0.0, "rock": 0.32, "rock_scale": 0.9, "rock_color": Color(0.62, 0.64, 0.68),
	},

	# --- TOXIC WORLDS ---
	{
		"id": "acid_flats", "kinds": [Kind.TOXIC],
		"height": [0.02, 0.08], "priority": 1.32,
		"color": Color(0.62, 0.56, 0.26), "color_alt": Color(0.52, 0.48, 0.22),
		"mat": Color(0.0, 0.44, 0.56, 0.0),
		"grass": 0.0, "rock": 0.30, "rock_scale": 0.85, "rock_color": Color(0.46, 0.42, 0.22),
	},
	{
		"id": "toxic_marsh", "kinds": [Kind.TOXIC],
		"moisture": [0.64, 0.38], "height": [0.24, 0.34], "priority": 1.15,
		"color": Color(0.28, 0.35, 0.14), "color_alt": Color(0.40, 0.38, 0.18),
		"mat": Color(0.0, 0.72, 0.16, 0.0),
		"grass": 0.0, "rock": 0.48, "rock_scale": 1.05, "rock_color": Color(0.32, 0.34, 0.20),
	},
	{
		"id": "corroded_spires", "kinds": [Kind.TOXIC],
		"height": [0.68, 0.32], "priority": 1.30,
		"color": Color(0.30, 0.28, 0.22), "color_alt": Color(0.42, 0.36, 0.22),
		"use_rock_tint": true,
		"mat": Color(0.0, 0.16, 0.08, 0.0),
		"grass": 0.0, "rock": 0.92, "rock_scale": 1.35, "rock_color": Color(0.34, 0.32, 0.24),
	},
]

# Pre-indexed biome subsets per Kind (built once for fast inner-loop vertex evaluation!)
static var _kind_cache: Dictionary = {}


static func _biomes_for_kind(kind: int) -> Array:
	if _kind_cache.is_empty():
		for k in [Kind.TERRAN, Kind.OCEAN, Kind.DESERT, Kind.ICE, Kind.VOLCANIC, Kind.BARREN, Kind.TOXIC]:
			_kind_cache[k] = []
		for bm in BIOME_CATALOG:
			for k in bm["kinds"]:
				if _kind_cache.has(k):
					(_kind_cache[k] as Array).append(bm)
	return _kind_cache.get(kind, _kind_cache.get(Kind.BARREN, []))


static func profile_for(kind: int) -> Dictionary:
	return WORLD_PROFILES.get(kind, WORLD_PROFILES[Kind.BARREN])


# warmth: 0 frozen at the edge of the system .. 1 scorched beside the star
static func choose(rng: RandomNumberGenerator, warmth: float, lively: bool) -> int:
	if lively:
		return Kind.OCEAN if rng.randf() < 0.28 else Kind.TERRAN
	var roll := rng.randf()
	if warmth > 0.72:
		return Kind.VOLCANIC if roll < 0.5 else (Kind.DESERT if roll < 0.8 else Kind.BARREN)
	if warmth < 0.3:
		return Kind.ICE if roll < 0.7 else Kind.BARREN
	return [Kind.DESERT, Kind.TOXIC, Kind.BARREN, Kind.TERRAN, Kind.ICE][rng.randi() % 5]


# Assigns deterministic climate, relief, atmosphere, ocean, sky & tint personality from seed + kind
static func dress(b: CelestialBody, rng: RandomNumberGenerator) -> void:
	var k := b.biome_kind
	if k < 0:
		k = Kind.BARREN
		b.biome_kind = k
	var prof := profile_for(k)

	b.has_atmosphere = k in [Kind.TERRAN, Kind.OCEAN, Kind.DESERT, Kind.TOXIC] or (k == Kind.ICE and rng.randf() < 0.5)
	b.has_ocean = bool(prof["can_ocean"])

	# Deterministic planetary climate & geology variety (makes every seeded world visibly unique!)
	b.moisture_bias = rng.randf_range(-0.22, 0.22)
	b.sea_level_bias = float(prof["sea_bias"]) + rng.randf_range(-0.08, 0.08)
	b.ridge_factor = float(prof["ridge_amp"]) * rng.randf_range(0.70, 1.38)
	b.mesa_factor = float(prof["mesa_step"]) * rng.randf_range(0.65, 1.35)
	b.crater_factor = float(prof["crater_amp"]) * rng.randf_range(0.70, 1.35)
	b.fissure_factor = float(prof["fissure_amp"]) * rng.randf_range(0.70, 1.35)
	b.rock_tint = Color.from_hsv(rng.randf_range(0.0, 1.0), rng.randf_range(0.04, 0.22), rng.randf_range(0.84, 1.12))
	b.sand_tint = Color.from_hsv(rng.randf_range(0.04, 0.14), rng.randf_range(0.28, 0.58), rng.randf_range(0.88, 1.08))

	# Living worlds span realistic Earth-green, autumn-amber, crimson-algae, teal-moss, or violet flora
	b.leaf_hue = rng.randf_range(0.22, 0.34)
	if rng.randf() < 0.34:
		b.leaf_hue = [0.03, 0.11, 0.46, 0.78][rng.randi() % 4]

	var air := 0.58
	var map := Color(0.35, 0.65, 0.9)
	match k:
		Kind.TERRAN, Kind.OCEAN:
			b.color_low = Color.from_hsv(rng.randf_range(0.53, 0.63), rng.randf_range(0.76, 0.90), rng.randf_range(0.30, 0.40))
			air = rng.randf_range(0.52, 0.64)
			map = Color.from_hsv(b.leaf_hue if k == Kind.TERRAN else 0.58, 0.62, 1.0)
		Kind.TOXIC:
			b.color_low = Color.from_hsv(rng.randf_range(0.20, 0.44), 0.72, 0.34)
			air = rng.randf_range(0.16, 0.40)
			map = Color.from_hsv(air, 0.62, 1.0)
		Kind.DESERT:
			var desert_h := rng.randf_range(0.03, 0.11)
			b.sand_tint = Color.from_hsv(desert_h, rng.randf_range(0.45, 0.72), rng.randf_range(0.88, 1.08))
			b.rock_tint = Color.from_hsv(desert_h - 0.01, rng.randf_range(0.38, 0.62), rng.randf_range(0.75, 1.02))
			air = rng.randf_range(0.04, 0.11)
			map = Color.from_hsv(desert_h, 0.62, 0.96)
		Kind.ICE:
			b.rock_tint = Color.from_hsv(rng.randf_range(0.54, 0.64), 0.22, 0.94)
			air = rng.randf_range(0.55, 0.62)
			map = Color(0.80, 0.92, 1.0)
		Kind.VOLCANIC:
			b.rock_tint = Color.from_hsv(rng.randf_range(0.0, 0.06), 0.18, 0.85)
			map = Color(1.0, 0.42, 0.24)
		Kind.BARREN:
			b.rock_tint = Color.from_hsv(rng.randf_range(0.0, 1.0), rng.randf_range(0.03, 0.14), rng.randf_range(0.85, 1.12))
			map = Color(0.72, 0.72, 0.75)
	b.map_color = map
	b.subtitle = NAMES[k]

	# Populate general fallback palette from the exact same biome engine
	if b._noise != null:
		b.color_mid = surface(b, Vector3(1, 0, 0), 22.0, 0.2)
		b.color_high = surface(b, Vector3(1, 0, 0), b.terrain_amp * 0.55, 0.2)
		b.color_peak = surface(b, Vector3(1, 0, 0), b.terrain_amp * 0.95, 0.6)
	if b.has_atmosphere:
		match k:
			Kind.TOXIC:
				b.atmo_height = b.radius * rng.randf_range(0.38, 0.50)
				b.atmo_scale_height = b.atmo_height * 0.185
				b.atmo_density_sl = rng.randf_range(1.65, 2.85)
				b.atmo_pressure_sl = b.atmo_density_sl * rng.randf_range(1.05, 1.35)
				b.atmo_molar_mass = rng.randf_range(38.0, 46.0)
			Kind.DESERT:
				b.atmo_height = b.radius * rng.randf_range(0.22, 0.30)
				b.atmo_scale_height = b.atmo_height * 0.205
				b.atmo_density_sl = rng.randf_range(0.24, 0.62)
				b.atmo_pressure_sl = b.atmo_density_sl * 0.78
				b.atmo_molar_mass = 43.5
			Kind.ICE:
				b.atmo_height = b.radius * rng.randf_range(0.18, 0.26)
				b.atmo_scale_height = b.atmo_height * 0.22
				b.atmo_density_sl = rng.randf_range(0.12, 0.36)
				b.atmo_pressure_sl = b.atmo_density_sl * 0.80
				b.atmo_molar_mass = 26.5
			_:
				b.atmo_height = b.radius * rng.randf_range(0.27, 0.34)
				b.atmo_scale_height = b.atmo_height * 0.18
				b.atmo_density_sl = rng.randf_range(0.82, 1.48)
				b.atmo_pressure_sl = b.atmo_density_sl / 1.225
				b.atmo_molar_mass = 29.0
		b.atmo_color = Color.from_hsv(air, 0.6, 1.0)
		b.sky_zenith_color = Color.from_hsv(air, 0.75, 0.42)
		b.sky_horizon_color = Color.from_hsv(air, 0.35, 0.95)


## Deterministic terrain height driven by planet type, climate & relief parameters.
## Shared identically by visual chunks, landing collision, radar altimeter, boulders & grass.
static func terrain_height(b: CelestialBody, u: Vector3) -> float:
	var noise := b._noise
	if noise == null:
		return 0.0
	var amp := b.terrain_amp
	var h_raw := noise.get_noise_3d(u.x, u.y, u.z) # approx -0.7..+0.7
	var h := (h_raw + b.sea_level_bias) * amp

	# Ridged mountain chains (stronger inland & where tectonic noise is active)
	if b.ridge_factor > 0.01:
		var r_raw := 1.0 - absf(noise.get_noise_3d(u.x * 5.2 + 9.0, u.y * 5.2, u.z * 5.2))
		var r_mask := clampf(noise.get_noise_3d(u.x * 1.6, u.y * 1.6 + 4.0, u.z * 1.6) * 2.4 + 0.45, 0.0, 1.0)
		var inland := clampf((h - 6.0) / maxf(amp * 0.28, 10.0), 0.0, 1.0) if b.has_ocean else 1.0
		h += pow(r_raw, 3.2) * amp * b.ridge_factor * r_mask * inland

	# Stepped geological mesas & canyons (Desert & Toxic worlds)
	if b.mesa_factor > 0.01:
		var step_h: float = maxf(amp * 0.22, 12.0)
		var stepped: float = floorf(h / step_h) * step_h + smoothstep(0.20, 0.80, fposmod(h, step_h) / step_h) * step_h
		var plateau_mask: float = smoothstep(0.05, 0.45, h / maxf(amp, 1.0))
		h = lerpf(h, stepped, b.mesa_factor * 0.72 * plateau_mask)

	# Cellular Voronoi impact craters with raised rims (Barren / Airless / Volcanic / Desert basins)
	if b.crater_factor > 0.01 and b._crater_noise != null:
		var c := b._crater_noise.get_noise_3d(u.x, u.y, u.z) # approx -1..0
		# Bowl in center + subtle raised ejecta rim
		var d := clampf(c + 1.0, 0.0, 1.0) # 0 at crater center -> 1 at cell border
		var bowl := (smoothstep(0.0, 0.42, d) - 0.82) * 0.65
		var rim := exp(-pow((d - 0.46) / 0.11, 2.0)) * 0.26
		h += (bowl + rim) * amp * b.crater_factor

	# Deep linear glacial fissures or volcanic lava rifts (Ice & Volcanic worlds)
	if b.fissure_factor > 0.01:
		var f_line := absf(noise.get_noise_3d(u.x * 3.4 + 2.0, u.y * 3.4, u.z * 3.4 + 7.0))
		var groove := 1.0 - smoothstep(0.0, 0.14, f_line)
		h -= groove * amp * b.fissure_factor * 0.42

	# Fine close-up rolling hills & micro-terrain relief
	var prof := profile_for(b.biome_kind)
	var det_amp := float(prof["detail_amp"])
	var det_inland := clampf((h - 4.0) / 25.0, 0.0, 1.0) if b.has_ocean else 1.0
	h += noise.get_noise_3d(u.x * 26.0, u.y * 26.0, u.z * 26.0) * amp * det_amp * det_inland

	if b.has_ocean:
		h = maxf(h, 0.0)
	return h


## Full smooth biome evaluation at unit normal `u`, height `h`, and latitude `lat` (abs(u.z)).
## Returns:
##   [0] color: Color
##   [1] mat_weights: Color(grass, dirt, sand, snow) (implicit rock = 1 - sum)
##   [2] grass_density: float (0..1)
##   [3] grass_color: Color
##   [4] rock_density: float (0..1)
##   [5] rock_color: Color
##   [6] rock_scale: float
##   [7] dominant_biome_id: String
static func evaluate(b: CelestialBody, u: Vector3, h: float, lat: float) -> Array:
	var noise := b._noise
	var kind := b.biome_kind if b.biome_kind >= 0 else Kind.BARREN
	var amp := maxf(b.terrain_amp, 1.0)
	var h_norm := h / amp

	# Continuous 3D climate fields (computed ONCE per point!)
	var p := u * 2.4
	var wet_n := noise.get_noise_3d(p.x + 11.0, p.y, p.z) * 0.72 + noise.get_noise_3d(p.x * 3.0, p.y * 3.0, p.z * 3.0) * 0.28
	var patch := noise.get_noise_3d(u.x * 9.0, u.y * 9.0 + 4.0, u.z * 9.0)
	var moisture := clampf(0.50 + b.moisture_bias + wet_n * 0.65, 0.0, 1.0)
	var temp := clampf(0.32 + b.warmth * 0.56 - pow(lat, 3.2) * 0.64 - maxf(h_norm, 0.0) * 0.42 + patch * 0.11, 0.0, 1.0)

	# Smooth Gaussian weighted blend across all catalog biomes matching this planet Kind
	var candidates := _biomes_for_kind(kind)
	var w_total := 0.0
	var col_r := 0.0; var col_g := 0.0; var col_b := 0.0
	var mw_r := 0.0; var mw_g := 0.0; var mw_b := 0.0; var mw_a := 0.0
	var grass_d := 0.0
	var gcol_r := 0.0; var gcol_g := 0.0; var gcol_b := 0.0
	var rock_d := 0.0
	var rcol_r := 0.0; var rcol_g := 0.0; var rcol_b := 0.0
	var r_scale := 0.0
	var best_w := -1.0
	var best_id := "barren"

	var patch_t := clampf(patch * 0.85 + 0.5, 0.0, 1.0)
	var leaf := b.leaf_hue
	var rtint := b.rock_tint
	var stint := b.sand_tint

	for bm: Dictionary in candidates:
		var aff := float(bm.get("priority", 1.0))
		if bm.has("temp"):
			var tv: Array = bm["temp"]
			var dt := (temp - float(tv[0])) / float(tv[1])
			aff *= exp(-dt * dt)
		if bm.has("moisture"):
			var mv: Array = bm["moisture"]
			var dm := (moisture - float(mv[0])) / float(mv[1])
			aff *= exp(-dm * dm)
		if bm.has("height"):
			var hv: Array = bm["height"]
			var dh := (h_norm - float(hv[0])) / float(hv[1])
			aff *= exp(-dh * dh)
		if bm.has("lat"):
			var lv: Array = bm["lat"]
			var dl := (lat - float(lv[0])) / float(lv[1])
			aff *= exp(-dl * dl)
		if aff < 0.002:
			continue
		var w := pow(aff, 1.65)
		w_total += w
		if w > best_w:
			best_w = w
			best_id = str(bm["id"])

		var c_base: Color = bm["color"]
		var c_alt: Color = bm["color_alt"]
		var c: Color
		if bm.get("use_leaf_hue", false):
			var lh := fposmod(leaf + float(bm.get("leaf_hue_shift", 0.0)), 1.0)
			var lsat := float(bm.get("leaf_sat", 0.65))
			var lval := float(bm.get("leaf_val", 0.36))
			c = Color.from_hsv(lh, lsat, lval).lerp(Color.from_hsv(fposmod(lh + 0.025, 1.0), minf(lsat * 1.08, 1.0), lval * 0.78), patch_t)
		else:
			c = c_base.lerp(c_alt, patch_t)
			if bm.get("use_sand_tint", false):
				c = Color(c.r * stint.r, c.g * stint.g, c.b * stint.b)
			elif bm.get("use_rock_tint", false):
				c = Color(c.r * rtint.r, c.g * rtint.g, c.b * rtint.b)

		col_r += c.r * w; col_g += c.g * w; col_b += c.b * w
		var mw: Color = bm["mat"]
		mw_r += mw.r * w; mw_g += mw.g * w; mw_b += mw.b * w; mw_a += mw.a * w

		var gd := float(bm.get("grass", 0.0))
		grass_d += gd * w
		if gd > 0.001:
			gcol_r += c.r * gd * w; gcol_g += c.g * gd * w; gcol_b += c.b * gd * w

		var rd := float(bm.get("rock", 0.3))
		rock_d += rd * w
		var rc: Color = bm.get("rock_color", c)
		if bm.get("use_rock_tint", false) or bm.get("use_sand_tint", false):
			rc = Color(rc.r * rtint.r, rc.g * rtint.g, rc.b * rtint.b)
		rcol_r += rc.r * w; rcol_g += rc.g * w; rcol_b += rc.b * w
		r_scale += float(bm.get("rock_scale", 1.0)) * w

	var inv_w := 1.0 / maxf(w_total, 0.0001)
	var out_col := Color(clampf(col_r * inv_w, 0.0, 1.0), clampf(col_g * inv_w, 0.0, 1.0), clampf(col_b * inv_w, 0.0, 1.0))
	var out_mw := Color(clampf(mw_r * inv_w, 0.0, 1.0), clampf(mw_g * inv_w, 0.0, 1.0), clampf(mw_b * inv_w, 0.0, 1.0), clampf(mw_a * inv_w, 0.0, 1.0))
	var out_grass_d := clampf(grass_d * inv_w, 0.0, 1.0)
	var out_grass_c := out_col
	if grass_d > 0.001:
		var inv_g := 1.0 / grass_d
		out_grass_c = Color(clampf(gcol_r * inv_g, 0.0, 1.0), clampf(gcol_g * inv_g, 0.0, 1.0), clampf(gcol_b * inv_g, 0.0, 1.0))
	var out_rock_d := clampf(rock_d * inv_w, 0.0, 1.0)
	var out_rock_c := Color(clampf(rcol_r * inv_w, 0.0, 1.0), clampf(rcol_g * inv_w, 0.0, 1.0), clampf(rcol_b * inv_w, 0.0, 1.0))
	var out_rock_s := clampf(r_scale * inv_w, 0.4, 2.2)

	# Smooth geological accents (ocean depth, glacial blue fissures, low-altitude lava rifts)
	if b.has_ocean:
		if h <= 1.2:
			var sea_w := 1.0 - smoothstep(0.05, 1.2, h)
			var depth := clampf(-(noise.get_noise_3d(u.x, u.y, u.z) + b.sea_level_bias) * 3.2, 0.0, 1.0)
			var shallow := b.color_low.lightened(0.28)
			var deep := b.color_low.darkened(0.45)
			var sea_c := shallow.lerp(deep, depth)
			out_col = out_col.lerp(sea_c, sea_w)
			out_mw = out_mw.lerp(Color(0.0, 0.12, 0.88, 0.0), sea_w)
			out_grass_d *= (1.0 - sea_w)
			out_rock_d *= (1.0 - sea_w)
			if sea_w > 0.55:
				best_id = "ocean"
		# Coastal shore buffer keeps grass strictly above sandy beach strip
		out_grass_d *= smoothstep(4.2, 8.2, h)
	if kind == Kind.ICE and b.fissure_factor > 0.01:
		var crack := 1.0 - absf(noise.get_noise_3d(u.x * 3.4 + 2.0, u.y * 3.4, u.z * 3.4 + 7.0))
		var fis := smoothstep(0.89, 0.98, crack)
		out_col = out_col.lerp(Color(0.18, 0.45, 0.68), fis)
	elif kind == Kind.VOLCANIC and b.fissure_factor > 0.01:
		var flow := 1.0 - absf(noise.get_noise_3d(u.x * 3.4 + 2.0, u.y * 3.4, u.z * 3.4 + 7.0))
		var lava := smoothstep(0.90, 0.98, flow) * (1.0 - smoothstep(0.05, 0.45, h_norm))
		out_col = out_col.lerp(Color(1.0, 0.36, 0.04), lava)
		out_rock_d *= (1.0 - lava)

	if not b.has_atmosphere or not bool(profile_for(kind)["can_grass"]):
		out_grass_d = 0.0

	return [out_col, out_mw, out_grass_d, out_grass_c, out_rock_d, out_rock_c, out_rock_s, best_id]


# Backward-compatible convenience helpers used by PlanetPainter, CelestialBody, and tests
static func surface(b: CelestialBody, u: Vector3, h: float, latitude: float) -> Color:
	return evaluate(b, u, h, latitude)[0]


static func material_weights(b: CelestialBody, u: Vector3, h: float, latitude: float) -> Color:
	return evaluate(b, u, h, latitude)[1]


static func dominant_biome_id(b: CelestialBody, u: Vector3, h: float, latitude: float) -> String:
	return str(evaluate(b, u, h, latitude)[7])
