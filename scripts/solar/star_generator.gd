extends RefCounted
## Rule-based star system generator. Same seed -> same system.
## Physics units: stars in solar units, planets in Earth units, distances in AU.
## *_m values are compressed game metres (Solis/Terra scale), order is preserved.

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
	return {"type": type, "mass": m, "lum": lum, "radius": rad,
		"radius_m": clampf(24000.0 * pow(rad, 0.4), 6000.0, 120000.0)}

static func generate(system_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("sys:%d" % system_seed)
	var a_star := _star(rng)
	var stars: Array = [a_star]
	var binary := ""
	var sep := 0.0
	var mass: float = a_star.mass
	var lum: float = a_star.lum
	var inner := maxf(0.03 * sqrt(lum), 0.01)
	var outer := 40.0 * sqrt(mass)
	if a_star.type == "red_giant":
		inner = maxf(a_star.radius * 0.00465 * 2.5, 1.5)  # the rest were swallowed
		outer = 90.0
	if rng.randf() < 0.3:
		# the companion is never heavier than the primary
		var b_star := _star(rng, "red_dwarf" if rng.randf() < 0.6 or a_star.mass < 0.6 else "sun_like")
		b_star.mass = minf(b_star.mass, a_star.mass)
		stars.append(b_star)
		if rng.randf() < 0.5 and a_star.type != "red_giant":
			binary = "circumbinary"  # tight pair, planets go around both
			sep = rng.randf_range(0.05, 0.25)
			mass += b_star.mass
			lum += b_star.lum
			inner = maxf(sep * 3.0, 0.03 * sqrt(lum))
		else:
			binary = "wide"          # far companion, planets go around the primary
			sep = rng.randf_range(30.0, 300.0) * (8.0 if a_star.type == "red_giant" else 1.0)
			outer = minf(outer, sep / 4.0)

	var zone := {"hab_in": 0.95 * sqrt(lum), "hab_out": 1.4 * sqrt(lum), "snow": 2.7 * sqrt(lum)}
	var count := rng.randi_range(1, 9)
	if a_star.type == "white_dwarf":
		count = rng.randi_range(0, 2)
		inner = maxf(inner, 1.0)
	var planets: Array = []
	var a := inner * rng.randf_range(1.0, 2.0)
	var prev_m := 0.0
	var prev_reach: float = a_star.radius_m + (stars[1].radius_m if binary == "circumbinary" else 0.0)
	for i in count:
		if a > outer:
			break
		var p := _planet(rng, a, a_star, mass, lum, zone, i == 0)
		# compressed distance, but never overlapping the star or the previous orbit
		var reach: float = p.radius_m
		for moon in p.moons:
			reach = maxf(reach, moon.orbit_m + moon.radius_m)
		p.orbit_m = maxf(GAME_AU * sqrt(a), prev_m + prev_reach + reach + 20000.0)
		prev_m = p.orbit_m
		prev_reach = reach
		planets.append(p)
		a *= rng.randf_range(1.4, 2.1)
	return {"seed": system_seed, "stars": stars, "binary": binary, "separation_au": sep,
		"mass": mass, "lum": lum, "zone": zone, "planets": planets}

static func _planet(rng: RandomNumberGenerator, a: float, star: Dictionary, mass: float,
		lum: float, zone: Dictionary, first: bool) -> Dictionary:
	var temp := 278.0 * pow(lum, 0.25) / sqrt(a)
	var kind := "rocky"
	var me := exp(rng.randf_range(log(0.05), log(5.0)))
	if a > zone.snow:
		var roll := rng.randf()
		var giant_chance := 0.08 if star.type == "red_dwarf" else 0.45
		if roll < giant_chance:
			kind = "gas_giant"
			me = rng.randf_range(50.0, 600.0)
		elif roll < giant_chance + 0.3:
			kind = "ice_giant"
			me = rng.randf_range(10.0, 30.0)
		else:
			kind = "ice"
	elif first and star.type == "sun_like" and a < zone.hab_in * 0.3 and rng.randf() < 0.04:
		kind = "hot_jupiter"
		me = rng.randf_range(100.0, 600.0)
	elif a >= zone.hab_in and a <= zone.hab_out:
		me = rng.randf_range(0.4, 4.0)
		if star.type in ["sun_like", "red_dwarf"] and rng.randf() < 0.7:
			kind = "habitable"
	elif temp > 700.0:
		kind = "lava"
	elif a > zone.hab_out:
		kind = "desert"

	var giant := kind in ["gas_giant", "ice_giant", "hot_jupiter"]
	var re := pow(me, 0.27)
	if giant:
		re = clampf(pow(me, 0.45), 3.5, 11.2)
	var p := {
		"kind": kind, "a_au": a, "temp_k": temp, "mass": me, "radius": re,
		"gravity": 9.81 * me / (re * re),
		"radius_m": 12000.0 * (pow(re, 0.6) if giant else re),
		"atmosphere": giant or kind == "habitable" or (me > 0.3 and temp < 500.0 and rng.randf() < 0.6),
		"landable": not giant,
		"tidally_locked": a < 0.5 * pow(mass, 0.333),
		"moons": [],
	}
	# moons only where the planet's own gravity can hold them (Hill sphere)
	var hill := a * pow(me * 3.0e-6 / (3.0 * mass), 1.0 / 3.0)
	var n := 0
	if giant and hill > 0.02:
		n = rng.randi_range(1, 4)
	elif not giant and hill > 0.006 and not p.tidally_locked and rng.randf() < 0.35:
		n = 1
	var orbit_m: float = p.radius_m * 2.5
	for i in n:
		var r_m: float = rng.randf_range(1800.0, 4200.0)
		orbit_m += r_m * 2.0
		p.moons.append({"radius_m": r_m, "gravity": rng.randf_range(0.6, 2.6), "orbit_m": orbit_m})
		orbit_m += r_m * 2.0 + 8000.0
	return p
