extends CanvasLayer

## The leap itself: the buttons, the wormhole on screen, and swapping one star system for another
## while the tunnel hides everything. Added by the flight scene.

const StarGen := preload("res://scripts/hyper/star_gen.gd")
const Painter := preload("res://scripts/hyper/planet_painter.gd")
const PART_ID := "hyper_leap"
const UNIVERSE_SEED := 2026
const SHUT := 1.3 # seconds until the tunnel covers the screen
const OPEN := 2.6 # when it starts to clear
const DONE := 3.6

var flight: Node3D
var star_index := 0 # 0 is home
var _furthest := 0
var _box: VBoxContainer
var _leap: Button
var _home: Button
var _tunnel: ColorRect
var _mat: ShaderMaterial
var _time := -1.0
var _going := 0
var _swapped := false
var _painting := false # the tunnel waits while the new worlds are painted


func setup(flight_scene: Node3D) -> void:
	flight = flight_scene
	layer = 5
	_box = VBoxContainer.new()
	_box.anchor_left = 1.0
	_box.anchor_right = 1.0
	_box.anchor_top = 0.4
	_box.anchor_bottom = 0.4
	_box.offset_left = -190
	_box.offset_right = -14
	_box.add_theme_constant_override("separation", 6)
	add_child(_box)
	_leap = _button("HYPER LEAP  [J]", Color(0.30, 0.16, 0.62))
	_leap.pressed.connect(func(): start(_furthest + 1))
	_home = _button("RETURN HOME", Color(0.08, 0.30, 0.40))
	_home.pressed.connect(func(): start(0))

	_tunnel = ColorRect.new()
	_tunnel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/wormhole.gdshader")
	_tunnel.material = _mat
	_tunnel.visible = false
	add_child(_tunnel)


func _button(text: String, colour: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(176, 40)
	b.add_theme_font_size_override("font_size", 14)
	UITheme.style_button(b, colour, colour.lightened(0.5))
	_box.add_child(b)
	return b


func has_module() -> bool:
	for p in flight.vessel.live_parts:
		if p["type"] == PART_ID and not p["decoupled"]:
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_J:
		start(_furthest + 1)


func start(to_index: int) -> void:
	if _time >= 0.0 or to_index == star_index:
		return
	var v: RocketVessel = flight.vessel
	if not has_module():
		return
	if v.state != RocketVessel.VesselState.FLYING or v.current_atmo_density > 0.001 or v.current_altitude_agl < 950.0:
		flight._show_toast("Climb into space, above the air, before the Hyper Leap!")
		return
	if flight.map_mode:
		flight._toggle_map_view()
	flight.warp_index = 0
	v.throttle = 0.0
	_going = to_index
	_swapped = false
	_time = 0.0
	_tunnel.visible = true
	SoundManager.play_sfx("science", -4.0, 0.5)


func _process(delta: float) -> void:
	var on := has_module()
	_box.visible = on and _time < 0.0
	_home.visible = star_index != 0
	if _time < 0.0:
		return
	if not _painting:
		_time += minf(delta, 0.05) # building the new worlds must not skip the animation
	else:
		_mat.set_shader_parameter("travel", Time.get_ticks_msec() / 1000.0)
		return
	var view := _tunnel.size
	_mat.set_shader_parameter("aspect", view.x / maxf(view.y, 1.0))
	_mat.set_shader_parameter("travel", _time)
	_mat.set_shader_parameter("amount", smoothstep(0.0, SHUT, _time) * (1.0 - smoothstep(OPEN, DONE, _time)))
	if not _swapped and _time > SHUT + 0.1:
		_swapped = true
		_arrive(_going)
	if _time >= DONE:
		_time = -1.0
		_tunnel.visible = false
		var sun: CelestialBody = flight.solar.get_body("solis")
		flight._show_toast("Arrived in the %s system (%s)!" % [sun.display_name, sun.subtitle])


func _arrive(index: int) -> void:
	star_index = index
	_furthest = maxi(_furthest, index)
	var solar: SolarSystem = flight.solar
	if index == 0:
		solar._build_system()
	else:
		StarGen.build(solar, UNIVERSE_SEED * 1000 + index)
	solar.update_positions(flight.sim_time)
	if index != 0:
		# the ship stands still until its new surroundings exist
		_painting = true
		flight.set_physics_process(false)
		for bid in solar.body_order:
			await Painter.paint(self, solar.get_body(bid))
		flight.set_physics_process(true)
		_painting = false
	_rebuild_worlds()

	# into a round orbit over the liveliest world, on its day side
	var world: CelestialBody = solar.get_body("terra") if index == 0 else null
	if index != 0:
		for bid in solar.body_order:
			var b: CelestialBody = solar.bodies[bid]
			if b.has_ocean and b.parent_id == "solis":
				world = b
				break
		if world == null: # no living world here: the first solid planet
			for bid in solar.body_order:
				var b: CelestialBody = solar.bodies[bid]
				if not b.is_star and not b.is_gas and b.parent_id == "solis":
					world = b
					break
	var sunward := -OrbitalMath.to_vec3(world.pos_d).normalized()
	var out := sunward.rotated(Vector3.UP, 0.9)
	var r: float = world.radius + maxf(world.atmo_height * 1.5, world.radius * 0.6)
	var along := out.cross(Vector3.UP).normalized()
	var speed: float = sqrt(world.mu / r)
	var v: RocketVessel = flight.vessel
	v.pos_d = OrbitalMath.add64(world.pos_d, OrbitalMath.v64(out.x * r, out.y * r, out.z * r))
	v.vel_d = OrbitalMath.add64(world.vel_d, OrbitalMath.v64(along.x * speed, along.y * speed, along.z * speed))
	v.ship_basis = Basis(out, along, out.cross(along)).orthonormalized() # nose forward
	v.ang_vel = Vector3.ZERO
	v.landed_body = null
	v.state = RocketVessel.VesselState.FLYING # arriving in orbit, never on the ground
	v.current_atmo_density = 0.0
	v.current_altitude_asl = r - world.radius
	v.current_altitude_agl = r - world.radius

	flight.dominant_body = world
	flight.target_body = null
	for bid in solar.body_order:
		if bid != world.id and not solar.get_body(bid).is_star:
			flight.target_body = solar.get_body(bid)
			break
	flight.origin_d = v.pos_d.duplicate()
	flight.cam_pitch = -0.72 # look down at the new world
	flight.cam_dist = 22.0
	flight._orbit_info = {}
	flight._was_in_orbit = true
	flight.sun_light.light_color = Color(1.0, 0.96, 0.90) if index == 0 else solar.get_body("solis").color_peak.lerp(Color.WHITE, 0.5)
	_rebuild_menus()
	flight._sync_world_transforms(true)


func _rebuild_worlds() -> void:
	var solar: SolarSystem = flight.solar
	for pr in flight.planet_renderers.values():
		pr.queue_free()
	flight.planet_renderers.clear()
	for bid in solar.body_order:
		var pr := PlanetRenderer.new()
		pr.setup(solar.bodies[bid], 24)
		flight.add_child(pr)
		flight.planet_renderers[bid] = pr
	flight.map_view.queue_free()
	flight._setup_map_view()
	flight.map_view.focus_body_id = "solis"
	for flag in flight.planted_flags:
		flag["node"].queue_free()
	flight.planted_flags.clear()
	for d in flight.vessel.detached_debris:
		d["node"].queue_free()
	flight.vessel.detached_debris.clear()


# the destination list and the map's focus buttons name the worlds of this system
func _rebuild_menus() -> void:
	var solar: SolarSystem = flight.solar
	var grid: Node = flight.target_buttons.values()[0].get_parent()
	for b in flight.target_buttons.values():
		grid.remove_child(b)
		b.queue_free()
	flight.target_buttons.clear()
	var bar: Node = flight.map_focus_bar.get_child(0)
	for c in bar.get_children():
		if c is Button:
			bar.remove_child(c)
			c.queue_free()
	for bid in ["ship"] + solar.body_order:
		var title: String = "Ship" if bid == "ship" else solar.get_body(bid).display_name
		var fb := Button.new()
		fb.text = title
		fb.add_theme_font_size_override("font_size", 11)
		UITheme.style_button(fb)
		fb.pressed.connect(func(): flight.map_view.focus_body(bid))
		bar.add_child(fb)
		if bid == "ship" or bid == "solis":
			continue
		var tb := Button.new()
		tb.text = title
		tb.focus_mode = Control.FOCUS_NONE
		tb.add_theme_font_size_override("font_size", 12)
		tb.custom_minimum_size = Vector2(78, 28)
		tb.pressed.connect(flight._select_target_body.bind(bid))
		grid.add_child(tb)
		flight.target_buttons[bid] = tb
	flight._refresh_target_buttons()
