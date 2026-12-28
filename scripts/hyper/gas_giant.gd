extends RefCounted

## Gas giants: no ground, only bands of cloud. The picture of the bands is made once from
## the world's seed and used both in flight and on the map.

# pale zone, belt, dark belt
const PALETTES := [
	[Color(0.90, 0.83, 0.68), Color(0.76, 0.55, 0.36), Color(0.50, 0.32, 0.22)], # tan
	[Color(0.92, 0.86, 0.66), Color(0.82, 0.68, 0.40), Color(0.60, 0.46, 0.26)], # gold
	[Color(0.74, 0.90, 0.92), Color(0.42, 0.70, 0.80), Color(0.24, 0.46, 0.64)], # ice blue
	[Color(0.80, 0.90, 0.66), Color(0.46, 0.68, 0.38), Color(0.24, 0.44, 0.24)], # green
]


static func make(b: CelestialBody, rng: RandomNumberGenerator, palette: int) -> void:
	var pal: Array = PALETTES[palette]
	b.is_gas = true
	b.biome_kind = -1
	b.subtitle = "Gas Giant"
	b.radius = rng.randf_range(60000.0, 100000.0)
	b.gravity_surface = rng.randf_range(7.0, 9.0)
	b.rotation_speed = 0.0008
	b.has_ocean = false
	b.has_atmosphere = true
	b.atmo_height = b.radius * 0.2
	b.atmo_scale_height = b.atmo_height * 0.2
	b.atmo_density_sl = 5.0
	b.atmo_color = (pal[0] as Color).lerp(pal[1], 0.4)
	b.sky_zenith_color = (pal[2] as Color).darkened(0.3)
	b.sky_horizon_color = pal[0]
	b.map_color = pal[1]
	b.color_low = pal[2]
	b.color_mid = pal[1]
	b.color_high = pal[0]
	b.color_peak = pal[0]
	b.setup_noise()
	b.painted_map = _paint(b, pal, rng)


static func _paint(b: CelestialBody, pal: Array, rng: RandomNumberGenerator) -> ImageTexture:
	var wide := 512
	var tall := 256
	var picture := Image.create(wide, tall, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = b.noise_seed
	noise.fractal_octaves = 4
	noise.frequency = 1.0
	# one great storm in the southern half
	var storm := Vector2(rng.randf(), rng.randf_range(0.60, 0.70))
	for j in tall:
		var v := (j + 0.5) / tall
		var lat := (0.5 - v) * PI
		for i in wide:
			var u := (i + 0.5) / wide
			var lon := (u - 0.5) * TAU
			var m := Vector3(sin(lon) * cos(lat), cos(lon) * cos(lat), sin(lat))
			var swirl := noise.get_noise_3d(m.x * 2.5, m.y * 2.5, m.z * 9.0)
			var fine := noise.get_noise_3d(m.x * 7.0 + 9.0, m.y * 7.0, m.z * 26.0)
			# bands run round the world and are bent by the swirls
			var z := m.z + swirl * 0.07 + fine * 0.025
			var wave := sin(z * 19.0) * 0.6 + sin(z * 43.0 + 1.7) * 0.3 + noise.get_noise_1d(z * 14.0) * 0.6
			var colour: Color = (pal[1] as Color).lerp(pal[0], smoothstep(0.0, 0.6, wave))
			colour = colour.lerp(pal[2], smoothstep(-0.15, -0.7, wave))
			colour = colour.lerp(pal[0], clampf(fine * 0.8, 0.0, 0.4))
			colour = colour.lerp((pal[2] as Color).lerp(pal[1], 0.6), smoothstep(0.78, 0.98, absf(m.z)) * 0.8)
			var from := Vector2(wrapf(u - storm.x, -0.5, 0.5) / 0.065, (v - storm.y) / 0.055)
			var r := from.length() + fine * 0.35
			if r < 1.3:
				var spot := Color(0.72, 0.30, 0.18).lerp(pal[0], clampf(sin(r * 11.0 + swirl * 4.0) * 0.5, 0.0, 0.5))
				colour = colour.lerp(spot, smoothstep(1.3, 0.8, r))
			picture.set_pixel(i, j, colour)
	picture.generate_mipmaps()
	return ImageTexture.create_from_image(picture)
