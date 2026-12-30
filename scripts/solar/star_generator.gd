extends RefCounted
## Astrophysically grounded protoplanetary-disk star system generator.
## Same seed -> identical deterministic system.
##
## Physical Formation Laws Modeled:
##   1. Stellar IMF & Mass-Luminosity-Radius relation (red dwarf, sun-like, bright, red giant, white dwarf)
##   2. Protoplanetary disk metallicity [Fe/H] & disk mass (Fischer-Valenti giant correlation)
##   3. Nebular Condensation Sequence:
##        - Silicate sublimation line (inner rocky/iron limit)
##        - Conservative Habitable Zone (0.95..1.40 sqrt(L) AU)
##        - H2O Frost / Snow Line (2.7 sqrt(L) AU): solid surface density jumps ~3.5x -> Gas Giant accretion
##        - CO2 / CO / CH4 Cold Frost Line (8.5 sqrt(L) AU): transition to Ice Giants & Cold Outer Ring
##   4. Mutual Hill-Radius Dynamical Spacing (gas giants carve wide gaps; rocky worlds pack tightly)
##   5. Kirkwood Resonance Inner Rocky Asteroid Belt (just inside frost line when gas giants form)
##      & Outer Cold Icy Ring / Kuiper Belt (frozen leftover planetesimals beyond outermost giant)
##   6. Composition-dependent Mass-Radius-Density laws & Jeans Thermal Escape atmospheric retention
##   7. Roche-Limit Planetary Ring Systems (Saturn-like icy bands on gas giants, tilted slender rings
##      on ice giants, rare dusty rings) with moons strictly orbiting outside the outer ring edge.
##
## Physics units: stars in solar units, planets in Earth units, distances in AU.
## *_m values are compressed game metres (Solis/Terra scale), order strictly preserved.

const GAME_AU := 260000.0
# type: [weight, mass_min, mass_max]
const STAR_TYPES := {
	"red_dwarf": [62, 0.10, 0.55], "sun_like": [22, 0.60, 1.40], "bright": [5, 1.6, 8.0],
	"red_giant": [5, 0.8, 2.5], "white_dwarf": [6, 0.50, 0.90],
}


static func _star(rng: RandomNumberGenerator, forced := "") -> Dictionary:
	var type := forced
	if type == "":
		var roll := rng.randf() * 100.0
		for t in STAR_TYPES:
			roll -= STAR_TYPES[t][0]
			type = t
			if roll <= 0.0:
				break
	var m := rng.randf_range(STAR_TYPES[type][1], STAR_TYPES[type][2])
	var lum := pow(m, 4.0)
	var rad := pow(m, 0.8)
	match type:
		"red_dwarf": lum = 0.23 * pow(m, 2.3)
		"bright": lum = 1.4 * pow(m, 3.5)
		"red_giant":
			lum = rng.randf_range(50.0, 800.0)
			rad = rng.randf_range(20.0, 100.0)
		"white_dwarf":
			lum = rng.randf_range(0.001, 0.01)
			rad = 0.012
	return {
		"type": type, "mass": m, "lum": lum, "radius": rad,
		"radius_m": clampf(24000.0 * pow(rad, 0.4), 6000.0, 120000.0),
	}


static func generate(system_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("sys:%d" % system_seed)
	var a_star := _star(rng)
	var stars: Array = [a_star]
	var binary := ""
	var sep := 0.0
	var mass: float = a_star.mass
	var lum: float = a_star.lum

	# Stellar metallicity [Fe/H] & protoplanetary disk mass fraction
	var metallicity_feh: float = clampf(rng.randfn(0.0, 0.24), -0.55, 0.48)
	var disk_mass: float = mass * rng.randf_range(0.008, 0.055) * pow(10.0, metallicity_feh * 0.45)

	var inner := maxf(0.03 * sqrt(lum), 0.01)
	var outer := 42.0 * sqrt(mass)
	if a_star.type == "red_giant":
		inner = maxf(a_star.radius * 0.00465 * 2.5, 1.5) # inner planets engulfed during RGB expansion
		outer = 95.0
	if rng.randf() < 0.3:
		var b_star := _star(rng, "red_dwarf" if rng.randf() < 0.6 or a_star.mass < 0.6 else "sun_like")
		b_star.mass = minf(b_star.mass, a_star.mass)
		stars.append(b_star)
		if rng.randf() < 0.5 and a_star.type != "red_giant":
			binary = "circumbinary"
			sep = rng.randf_range(0.05, 0.25)
			mass += b_star.mass
			lum += b_star.lum
			inner = maxf(sep * 3.0, 0.03 * sqrt(lum))
		else:
			binary = "wide"
			sep = rng.randf_range(30.0, 300.0) * (8.0 if a_star.type == "red_giant" else 1.0)
			outer = minf(outer, sep / 4.0)

	# Nebular Condensation Boundaries (AU)
	var sqrt_l := sqrt(lum)
	var zone := {
		"silicate_in": maxf(0.04 * sqrt_l, 0.01),
		"hab_in": 0.95 * sqrt_l,
		"hab_out": 1.40 * sqrt_l,
		"snow": 2.70 * sqrt_l,       # H2O ice condensation -> Gas Giant core accretion
		"co_line": 8.50 * sqrt_l,    # CO2/CO/CH4 condensation -> Ice Giants & Cold Outer Ring
	}

	var count := rng.randi_range(3, 9)
	if a_star.type == "white_dwarf":
		count = rng.randi_range(0, 2)
		inner = maxf(inner, 1.0)
	elif a_star.type == "red_giant":
		count = rng.randi_range(2, 6)

	var planets: Array = []
	var a := inner * rng.randf_range(1.0, 2.0)
	var prev_m := 0.0
	var prev_reach: float = a_star.radius_m + (stars[1].radius_m if binary == "circumbinary" else 0.0)
	var prev_mass_e := 0.0
	var has_gas_giant := false

	for i in count:
		if a > outer:
			break
		var p := _planet(rng, a, a_star, mass, lum, zone, metallicity_feh, i == 0, has_gas_giant)
		if p.kind in ["gas_giant", "hot_jupiter"]:
			has_gas_giant = true

		# Compressed game-metre orbit: never overlapping star, rings, or previous orbit
		var reach: float = p.radius_m
		if p.has("ring") and not (p.ring as Dictionary).is_empty():
			reach = maxf(reach, p.radius_m * float(p.ring.outer_ratio) * 1.08)
		for moon in p.moons:
			reach = maxf(reach, moon.orbit_m + moon.radius_m)
		p.orbit_m = maxf(GAME_AU * sqrt(a), prev_m + prev_reach + reach + 24000.0)
		prev_m = p.orbit_m
		prev_reach = reach
		prev_mass_e = p.mass
		planets.append(p)

		# Mutual Hill-radius dynamical spacing: massive giants carve wider gaps than inner rocky worlds!
		var hill_ratio: float = pow(maxf(prev_mass_e, 0.2) * 3.0e-6 / (3.0 * maxf(mass, 0.08)), 1.0 / 3.0)
		var min_step: float = clampf(1.0 + 13.0 * hill_ratio, 1.38, 2.25)
		var max_step: float = min_step + (0.65 if p.kind in ["gas_giant", "ice_giant"] else 0.45)
		a *= rng.randf_range(min_step, max_step)

	# Build authentic Protoplanetary Debris Belts (Rocky Asteroid Belt + Cold Outer Ice Ring)!
	var belts: Array = _build_belts(rng, planets, zone, outer, a_star)

	return {
		"seed": system_seed, "stars": stars, "binary": binary, "separation_au": sep,
		"mass": mass, "lum": lum, "metallicity_feh": metallicity_feh, "disk_mass": disk_mass,
		"zone": zone, "planets": planets, "belts": belts,
	}


static func _planet(rng: RandomNumberGenerator, a: float, star: Dictionary, mass: float,
		lum: float, zone: Dictionary, feh: float, first: bool, already_has_gas: bool) -> Dictionary:
	var temp := 278.0 * pow(lum, 0.25) / sqrt(a)
	var kind := "rocky"
	var formation_zone := "inner_rocky"
	# Metallicity scales terrestrial & core accretion masses cleanly
	var metal_boost := pow(10.0, feh * 0.5)
	var me := exp(rng.randf_range(log(0.06), log(4.5))) * clampf(metal_boost, 0.65, 1.55)

	if a > zone.snow:
		# Beyond H2O Frost Line: condensed water ice triples solid surface density!
		# Fischer-Valenti law: P(gas giant) rises sharply with stellar metallicity & near snow line.
		var base_giant := 0.14 if star.type == "red_dwarf" else 0.52
		var giant_chance := clampf(base_giant * pow(10.0, feh * 1.15), 0.05, 0.82)
		if a > zone.co_line:
			# Beyond CO/CH4 Cold Frost Line: gas nebula thinned out -> Ice Giants & Cold Ice Worlds dominate!
			formation_zone = "cold_outer"
			var roll_co := rng.randf()
			if roll_co < giant_chance * 0.28 and not already_has_gas:
				kind = "gas_giant"
				formation_zone = "gas_giant"
				me = rng.randf_range(45.0, 260.0)
			elif roll_co < 0.58:
				kind = "ice_giant"
				formation_zone = "ice_giant"
				me = rng.randf_range(11.0, 32.0)
			else:
				kind = "ice"
				me = exp(rng.randf_range(log(0.08), log(2.8)))
		else:
			# Classic Gas Giant Accretion Band (1.0x .. 3.1x Snow Line)
			var roll := rng.randf()
			if roll < giant_chance:
				kind = "gas_giant"
				formation_zone = "gas_giant"
				me = rng.randf_range(60.0, 620.0)
			elif roll < giant_chance + 0.32:
				kind = "ice_giant"
				formation_zone = "ice_giant"
				me = rng.randf_range(10.0, 30.0)
			else:
				kind = "ice"
				formation_zone = "cold_outer"
				me = exp(rng.randf_range(log(0.12), log(3.5)))
	elif first and star.type == "sun_like" and a < zone.hab_in * 0.3 and rng.randf() < clampf(0.04 * metal_boost, 0.015, 0.08):
		# Type-II inward disk migration: rare Hot Jupiter
		kind = "hot_jupiter"
		formation_zone = "gas_giant"
		me = rng.randf_range(110.0, 600.0)
	elif a >= zone.hab_in and a <= zone.hab_out:
		formation_zone = "habitable"
		me = rng.randf_range(0.45, 3.8)
		if star.type in ["sun_like", "red_dwarf"] and rng.randf() < 0.72:
			kind = "habitable"
	elif temp > 700.0:
		kind = "lava"
		formation_zone = "inner_rocky"
	elif a > zone.hab_out:
		kind = "desert"
		formation_zone = "inner_rocky"

	var giant := kind in ["gas_giant", "ice_giant", "hot_jupiter"]

	# Composition-realistic Mass-Radius & Bulk Density law (g/cm^3):
	#  - Inner lava/rocky: iron-rich silicate (5.2 - 6.6 g/cm^3)
	#  - Habitable/desert: Earth/Mars silicate (4.0 - 5.6 g/cm^3)
	#  - Outer ice: water/rock mixture (1.8 - 2.8 g/cm^3 -> larger radius for same mass!)
	#  - Ice giant: water/ammonia/methane mantle (~1.3 - 1.7 g/cm^3)
	#  - Gas giant: H/He envelope (~0.7 - 1.4 g/cm^3)
	var re: float
	var density_gcc: float
	if kind == "gas_giant" or kind == "hot_jupiter":
		re = clampf(pow(me, 0.44), 5.5, 11.4)
		density_gcc = clampf(5.51 * me / (re * re * re), 0.55, 2.2)
	elif kind == "ice_giant":
		re = clampf(pow(me, 0.43), 3.4, 5.2)
		density_gcc = clampf(5.51 * me / (re * re * re), 1.15, 2.1)
	elif kind == "ice":
		re = pow(me, 0.28) * 1.24 # lower icy density -> ~24% wider radius
		density_gcc = clampf(5.51 * me / (re * re * re), 1.6, 2.9)
	elif kind == "lava":
		re = pow(me, 0.26) * 0.94 # iron-enriched core near star
		density_gcc = clampf(5.51 * me / (re * re * re), 5.0, 7.2)
	else:
		re = pow(me, 0.27)
		density_gcc = clampf(5.51 * me / (re * re * re), 3.8, 6.2)

	# Real Jeans Thermal Escape Law for atmospheric retention:
	# Escape velocity v_esc (km/s) vs thermal speed (~sqrt(T)).
	var v_esc_kms := 11.186 * sqrt(me / maxf(re, 0.1))
	var jeans_param := v_esc_kms / maxf(sqrt(temp / 288.0), 0.25)
	var has_atmo := giant or kind == "habitable" or (jeans_param > 5.8 and temp < 620.0 and rng.randf() < 0.72)

	# Roche-Limit Planetary Ring System (Saturn-class icy bands, Uranus-class tilted rings, rare dusty rings)
	var ring := _roll_planetary_ring(rng, kind, a, zone)

	var p := {
		"kind": kind,
		"formation_zone": formation_zone,
		"a_au": a,
		"temp_k": temp,
		"mass": me,
		"radius": re,
		"density_gcc": density_gcc,
		"gravity": 9.81 * me / (re * re),
		"radius_m": 12000.0 * (pow(re, 0.6) if giant else re),
		"atmosphere": has_atmo,
		"landable": not giant,
		"tidally_locked": a < 0.5 * pow(mass, 0.333),
		"ring": ring,
		"moons": [],
	}

	# Moons form inside the planet's Hill sphere and STRICTLY OUTSIDE the Roche-limit ring edge!
	var hill := a * pow(me * 3.0e-6 / (3.0 * mass), 1.0 / 3.0)
	var n := 0
	if giant and hill > 0.02:
		n = rng.randi_range(1, 4)
	elif not giant and hill > 0.006 and not p.tidally_locked and rng.randf() < 0.38:
		n = 1
	var min_moon_ratio := (float(ring.outer_ratio) * 1.38) if not ring.is_empty() else 2.5
	var orbit_m: float = p.radius_m * min_moon_ratio
	for _i in n:
		var r_m: float = rng.randf_range(1800.0, 4200.0)
		orbit_m += r_m * 2.0
		p.moons.append({"radius_m": r_m, "gravity": rng.randf_range(0.6, 2.6), "orbit_m": orbit_m})
		orbit_m += r_m * 2.0 + 8000.0
	return p


static func _roll_planetary_ring(rng: RandomNumberGenerator, kind: String, a: float, zone: Dictionary) -> Dictionary:
	var beyond_snow: bool = a > float(zone.snow)
	if kind == "gas_giant":
		if rng.randf() > 0.62:
			return {}
		var icy: bool = beyond_snow
		var palettes := [
			[Color(0.76, 0.68, 0.54), Color(0.92, 0.86, 0.74)], # Saturn warm ivory/gold ice
			[Color(0.70, 0.64, 0.58), Color(0.86, 0.82, 0.78)], # Frosted pale stone & ice
			[Color(0.68, 0.78, 0.86), Color(0.86, 0.94, 1.00)], # Crisp water-ice crystalline
			[Color(0.74, 0.56, 0.42), Color(0.88, 0.72, 0.56)], # Dusty amber-silicate
		]
		var pal: Array = palettes[rng.randi() % palettes.size()]
		return {
			"kind": "icy" if icy else "dusty",
			"inner_ratio": rng.randf_range(1.30, 1.50),
			"outer_ratio": rng.randf_range(2.15, 2.62),
			"tilt_deg": rng.randf_range(8.0, 26.0) * (1.0 if rng.randf() < 0.5 else -1.0),
			"roll_deg": rng.randf_range(-18.0, 18.0),
			"color_inner": pal[0],
			"color_outer": pal[1],
			"opacity": rng.randf_range(0.74, 0.92),
			"gap_pos": rng.randf_range(0.54, 0.68),
			"gap_width": rng.randf_range(0.055, 0.095),
			"seed": rng.randf_range(1.0, 99.0),
		}
	elif kind == "ice_giant":
		if rng.randf() > 0.52:
			return {}
		return {
			"kind": "ice_slender",
			"inner_ratio": rng.randf_range(1.42, 1.66),
			"outer_ratio": rng.randf_range(1.96, 2.38),
			"tilt_deg": rng.randf_range(18.0, 58.0) * (1.0 if rng.randf() < 0.5 else -1.0),
			"roll_deg": rng.randf_range(-28.0, 28.0),
			"color_inner": Color(0.42, 0.62, 0.76),
			"color_outer": Color(0.74, 0.88, 0.98),
			"opacity": rng.randf_range(0.48, 0.72),
			"gap_pos": rng.randf_range(0.48, 0.64),
			"gap_width": rng.randf_range(0.06, 0.11),
			"seed": rng.randf_range(1.0, 99.0),
		}
	elif kind == "ice" and rng.randf() < 0.16:
		# Rare Chariklo-style cold icy centaur/dwarf ring!
		return {
			"kind": "cold_dust",
			"inner_ratio": rng.randf_range(1.48, 1.68),
			"outer_ratio": rng.randf_range(1.88, 2.15),
			"tilt_deg": rng.randf_range(12.0, 34.0),
			"roll_deg": rng.randf_range(-20.0, 20.0),
			"color_inner": Color(0.56, 0.70, 0.82),
			"color_outer": Color(0.78, 0.90, 0.98),
			"opacity": rng.randf_range(0.36, 0.58),
			"gap_pos": 0.56,
			"gap_width": 0.08,
			"seed": rng.randf_range(1.0, 99.0),
		}
	return {}


## Builds realistic protoplanetary debris rings:
##  - "rocky_belt": Inner silicate/iron asteroid belt near the snow-line Kirkwood resonance
##  - "cold_ring":  Outer frozen Kuiper/icy debris ring beyond the outermost planet!
static func _build_belts(rng: RandomNumberGenerator, planets: Array, zone: Dictionary,
		outer_au: float, star: Dictionary) -> Array:
	var belts: Array = []
	if planets.is_empty():
		return belts

	# 1. Inner Rocky Asteroid Belt: forms near the H2O snow line between rocky worlds & outer giants
	var first_outer_idx := -1
	for i in planets.size():
		if planets[i].a_au > zone.snow:
			first_outer_idx = i
			break

	if first_outer_idx > 0 and star.type != "white_dwarf":
		var p_in: Dictionary = planets[first_outer_idx - 1]
		var p_out: Dictionary = planets[first_outer_idx]
		var mid_au: float = sqrt(p_in.a_au * p_out.a_au)
		var gap_ratio: float = p_out.a_au / maxf(p_in.a_au, 0.001)
		if gap_ratio > 1.42:
			var w_au: float = (p_out.a_au - p_in.a_au) * 0.19
			belts.append({
				"kind": "rocky_belt",
				"name": "Inner Asteroid Belt",
				"inner_au": maxf(mid_au - w_au, p_in.a_au * 1.12),
				"outer_au": minf(mid_au + w_au, p_out.a_au * 0.88),
				"color": Color(0.68, 0.56, 0.44),
				"speck_color": Color(0.95, 0.84, 0.70),
				"opacity": rng.randf_range(0.24, 0.36),
				"seed": rng.randf_range(1.0, 99.0),
			})

	# 2. Cold Outer Ice Ring / Kuiper Belt: frozen leftover planetesimals beyond the outermost planet!
	var last_p: Dictionary = planets[planets.size() - 1]
	var k_in_au: float = maxf(last_p.a_au * rng.randf_range(1.26, 1.42), zone.snow * 1.15)
	var k_out_au: float = minf(k_in_au * rng.randf_range(1.38, 1.65), maxf(outer_au * 1.45, k_in_au * 1.32))
	belts.append({
		"kind": "cold_ring",
		"name": "Cold Outer Ice Ring",
		"inner_au": k_in_au,
		"outer_au": k_out_au,
		"color": Color(0.46, 0.72, 0.92),
		"speck_color": Color(0.84, 0.96, 1.0),
		"opacity": rng.randf_range(0.26, 0.40),
		"seed": rng.randf_range(1.0, 99.0),
	})
	return belts
