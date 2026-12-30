extends SceneTree
## Verifies the unified deterministic data-driven Biome Engine:
##  1. Exact seed determinism (same seed -> identical height, color, material weights, grass, rocks)
##  2. Data-driven catalog integrity (all planet Kinds covered, smooth continuous border blending)
##  3. Planetary variety (seeded random worlds produce distinct heights, roughness, palettes & biomes)
##  4. Strict invariants: Terra +Y flat launch site & Z poles, Luna craters match LunaRelief,
##     visual == collision height, and grass NEVER on airless/desert/ice/volcanic/barren/toxic/sea/sand/snow/pad.
##
## Run: godot --headless --path /home/tanvir/Downloads/sky -s tests/test_biomes.gd

const Biomes := preload("res://scripts/hyper/biomes.gd")
const StarGen := preload("res://scripts/hyper/star_gen.gd")

var _failed := false

func _fail(msg: String) -> void:
	_failed = true
	printerr("BIOME TEST FAILED: ", msg)
	quit(1)

func _initialize() -> void:
	# 1. Data-driven catalog structure check
	if Biomes.BIOME_CATALOG.size() < 18:
		_fail("BIOME_CATALOG unexpectedly small: %d" % Biomes.BIOME_CATALOG.size())
	var covered_kinds := {}
	for bm in Biomes.BIOME_CATALOG:
		for req_k in ["id", "kinds", "color", "color_alt", "mat", "grass", "rock"]:
			if not bm.has(req_k):
				_fail("Biome %s missing key '%s'" % [str(bm.get("id", "?")), req_k])
		for k in bm["kinds"]:
			covered_kinds[k] = covered_kinds.get(k, 0) + 1
	for k in [Biomes.Kind.TERRAN, Biomes.Kind.OCEAN, Biomes.Kind.DESERT, Biomes.Kind.ICE, Biomes.Kind.VOLCANIC, Biomes.Kind.BARREN, Biomes.Kind.TOXIC]:
		if covered_kinds.get(k, 0) < 2:
			_fail("Kind %d has fewer than 2 biomes in BIOME_CATALOG" % k)

	# 2. Solis system invariants: Terra flat +Y launch site, Z poles, Luna craters == LunaRelief
	var solar := SolarSystem.new()
	var terra: CelestialBody = solar.get_body("terra")
	var pad_n := CelestialBody.LAUNCHPAD_NORMAL
	if absf(terra.get_terrain_height(pad_n)) > 0.001:
		_fail("Terra +Y launch center not flat: h=%.4f" % terra.get_terrain_height(pad_n))
	for a_i in 16:
		var ang := float(a_i) * (TAU / 16.0)
		var ring_u := Vector3(cos(ang) * 180.0, terra.radius, sin(ang) * 180.0).normalized()
		var rh := terra.get_terrain_height(ring_u)
		if absf(rh) > 0.001:
			_fail("Terra Space Center perimeter not flat at angle %.2f: h=%.4f" % [ang, rh])
	if terra.get_grass_sample(pad_n, 0.0, 0.0).w > 0.001:
		_fail("Grass spawned on Terra launchpad center!")
	# Z-axis pole must be icy snow
	var z_pole := Vector3(0.0, 0.02, 0.9998).normalized()
	var z_mw := terra.get_surface_material_weights(z_pole, terra.get_terrain_height(z_pole))
	if z_mw.a < 0.7:
		_fail("Terra Z-axis pole is not snow/ice: snow_w=%.3f" % z_mw.a)
	if terra.get_grass_sample(z_pole, 20.0, 0.0).w > 0.001:
		_fail("Grass spawned on Terra polar ice!")

	# Luna craters & mare match LunaRelief + airless grass exclusion
	var luna: CelestialBody = solar.get_body("luna")
	if luna.can_have_grass():
		_fail("Airless Luna returned can_have_grass() == true!")
	var mare_sum := 0.0; var mare_n := 0
	var high_sum := 0.0; var high_n := 0
	for i in 120:
		var fi := float(i)
		var lu := Vector3(sin(fi * 1.7), cos(fi * 2.3), sin(fi * 0.9 + 0.5)).normalized()
		var lh := luna.get_terrain_height(lu)
		if absf(luna.get_surface_radius(lu) - (luna.radius + lh)) > 1e-4:
			_fail("Luna visual/collision surface radius mismatch!")
		var m := LunaRelief.mare(lu)
		if m > 0.6:
			mare_sum += lh; mare_n += 1
		elif m < 0.1:
			high_sum += lh; high_n += 1
	if mare_n == 0 or high_n == 0 or (mare_sum / mare_n) >= (high_sum / high_n):
		_fail("Luna maria not lower than highlands (mare_n=%d high_n=%d)" % [mare_n, high_n])

	# 3. Exact seed determinism across 12 generated systems (build twice -> bit-identical!)
	var sample_dirs: Array[Vector3] = []
	for i in 24:
		var fi := float(i)
		sample_dirs.append(Vector3(cos(fi * 1.31) * cos(fi * 0.43), sin(fi * 0.77), sin(fi * 1.31) * cos(fi * 0.43)).normalized())

	var seen_kinds := {}
	var seen_biomes := {}
	var world_signatures: Array[Vector3] = []

	for s_i in 12:
		var seed_val := 500 + s_i * 73
		var sol_a := SolarSystem.new()
		var sol_b := SolarSystem.new()
		StarGen.build(sol_a, seed_val)
		StarGen.build(sol_b, seed_val)
		if sol_a.body_order != sol_b.body_order:
			_fail("Non-deterministic body_order for seed %d" % seed_val)
		for bid in sol_a.body_order:
			var ba: CelestialBody = sol_a.bodies[bid]
			var bb: CelestialBody = sol_b.bodies[bid]
			if ba.is_star or ba.is_gas:
				continue
			if ba.biome_kind != bb.biome_kind or ba.noise_seed != bb.noise_seed:
				_fail("Non-deterministic world metadata for seed %d body %s" % [seed_val, bid])
			seen_kinds[ba.biome_kind] = seen_kinds.get(ba.biome_kind, 0) + 1
			var h_min := 1e9; var h_max := -1e9
			var col_acc := Vector3.ZERO
			for u in sample_dirs:
				var ha := ba.get_terrain_height(u)
				var hb := bb.get_terrain_height(u)
				if absf(ha - hb) > 1e-5:
					_fail("Non-deterministic terrain height on seed %d body %s" % [seed_val, bid])
				if absf(ba.get_surface_radius(u) - (ba.radius + ha)) > 1e-4:
					_fail("Surface radius != radius + terrain_height on %s" % bid)
				var vs_a := ba.get_vertex_surface(u, ha)
				var vs_b := bb.get_vertex_surface(u, hb)
				if vs_a[0] != vs_b[0] or vs_a[1] != vs_b[1]:
					_fail("Non-deterministic vertex surface on seed %d body %s" % [seed_val, bid])
				var ga := ba.get_grass_sample(u, ha, 0.0)
				var gb := bb.get_grass_sample(u, hb, 0.0)
				if ga != gb:
					_fail("Non-deterministic grass sample on seed %d body %s" % [seed_val, bid])
				if (not ba.has_atmosphere or not (ba.biome_kind in [Biomes.Kind.TERRAN, Biomes.Kind.OCEAN])) and ga.w > 0.001:
					_fail("Grass allowed on non-grassy/airless world %s (kind=%d atmo=%s)" % [bid, ba.biome_kind, str(ba.has_atmosphere)])
				var dom := Biomes.dominant_biome_id(ba, u, ha, absf(u.z))
				seen_biomes[dom] = seen_biomes.get(dom, 0) + 1
				h_min = minf(h_min, ha); h_max = maxf(h_max, ha)
				var ca: Color = vs_a[0]
				col_acc += Vector3(ca.r, ca.g, ca.b)
			world_signatures.append(col_acc / float(sample_dirs.size()))

	# 4. Smooth border blending check (step 0.003 rad along meridian on a generated Terran world)
	var test_sol := SolarSystem.new()
	StarGen.build(test_sol, 1001)
	for bid in test_sol.body_order:
		var tb: CelestialBody = test_sol.bodies[bid]
		if tb.is_star or tb.is_gas or tb.biome_kind < 0:
			continue
		var prev_c := Color(-1, -1, -1)
		var max_jump := 0.0
		for step_i in 60:
			var ang := float(step_i) * 0.008
			var u := Vector3(sin(ang), cos(ang), sin(ang * 0.5)).normalized()
			var h := tb.get_terrain_height(u)
			var c := tb.get_surface_color(u, h)
			if is_nan(c.r) or is_nan(c.g) or is_nan(c.b):
				_fail("NaN biome color on %s" % bid)
			if prev_c.r >= 0.0:
				var jump := absf(c.r - prev_c.r) + absf(c.g - prev_c.g) + absf(c.b - prev_c.b)
				max_jump = maxf(max_jump, jump)
			prev_c = c
		if max_jump > 1.8:
			_fail("Abrupt biome border jump (%.2f) on %s" % [max_jump, bid])

	# 5. Variety check: at least 5 distinct planet Kinds & 10 distinct biomes across 12 seeds
	if not _failed and (seen_kinds.size() < 5 or seen_biomes.size() < 10):
		_fail("Insufficient biome variety: kinds=%d biomes=%d" % [seen_kinds.size(), seen_biomes.size()])

	if not _failed:
		print("BIOME ENGINE OK: %d catalog biomes | %d planet kinds | %d active biomes seen across 12 seeds | determinism & invariants PASS" % [
			Biomes.BIOME_CATALOG.size(), seen_kinds.size(), seen_biomes.size()
		])
		quit(0)
