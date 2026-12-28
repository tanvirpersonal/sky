extends RefCounted

## The planet texture engine: gives any world a painted map of its own, made from its terrain,
## colours and seed. The graphics card does the painting; the map is kept on the body.

const WIDE := 384 # size of the height picture
const TALL := 192


static func paint(host: Node, body: CelestialBody) -> void:
	if body.is_star or DisplayServer.get_name() == "headless":
		return
	var size := Vector2i(1024, 512) if body.radius < 4000.0 else Vector2i(2048, 1024)
	var view := SubViewport.new()
	view.size = size
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var sheet := ColorRect.new()
	sheet.size = Vector2(size)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/planet_painter.gdshader")
	var rng := RandomNumberGenerator.new()
	rng.seed = body.noise_seed
	mat.set_shader_parameter("offset", Vector3(rng.randf(), rng.randf(), rng.randf()) * 20.0)
	mat.set_shader_parameter("height_map", _heights(body))
	mat.set_shader_parameter("amp", body.terrain_amp)
	mat.set_shader_parameter("has_sea", body.has_ocean)
	mat.set_shader_parameter("has_air", body.has_atmosphere)
	for pair: Array in [["low_colour", body.color_low], ["mid_colour", body.color_mid],
			["high_colour", body.color_high], ["peak_colour", body.color_peak]]:
		var c: Color = pair[1]
		mat.set_shader_parameter(pair[0], Vector3(c.r, c.g, c.b))
	sheet.material = mat
	view.add_child(sheet)
	host.add_child(view)
	await RenderingServer.frame_post_draw
	var picture := view.get_texture().get_image()
	view.queue_free()
	if picture != null:
		picture.generate_mipmaps()
		body.painted_map = ImageTexture.create_from_image(picture)


# the terrain under every point of the map, turned the same way the planet shader turns it
static func _heights(body: CelestialBody) -> ImageTexture:
	var turn := PlanetRenderer.pole_turn(body)
	var c := cos(turn)
	var s := sin(turn)
	var data := PackedFloat32Array()
	data.resize(WIDE * TALL)
	for j in TALL:
		var lat := (0.5 - (j + 0.5) / TALL) * PI
		for i in WIDE:
			var lon := ((i + 0.5) / WIDE - 0.5) * TAU
			var m := Vector3(sin(lon) * cos(lat), cos(lon) * cos(lat), sin(lat))
			data[j * WIDE + i] = body.get_terrain_height(Vector3(m.x * c + m.z * s, m.y, -m.x * s + m.z * c))
	var picture := Image.create_from_data(WIDE, TALL, false, Image.FORMAT_RF, data.to_byte_array())
	return ImageTexture.create_from_image(picture)
