extends CanvasLayer

## Interstellar-inspired relativistic wormhole system:
##  - [J] HYPER LEAP: 4-act cinematic sequence (Crystal Sphere Reveal -> Looming Horizon Plunge
##    -> Curved Bulk Spacetime Tunnel -> New Star System Emergence with closing exit sphere).
##  - [K] OPEN GATE: Spawns a live interactive 3D gravitational-lensing wormhole sphere ahead of
##    the spacecraft in orbit; freely inspect/orbit it or physically fly into the throat to jump!

const StarGen := preload("res://scripts/hyper/star_gen.gd")
const Painter := preload("res://scripts/hyper/planet_painter.gd")
const WormholeGate := preload("res://scripts/hyper/wormhole_gate.gd")
const FAR_GALAXY_PATH := "res://assets/textures/wormhole/far_galaxy.jpg"

const PART_ID := "hyper_leap"
const UNIVERSE_SEED := 2026

# 4-Act timeline (seconds)
const T_APPROACH := 2.4   # Act 1 -> Act 2: exterior crystal sphere -> looming plunge
const T_ENTER := 4.4      # Act 2 -> Act 3: throat crossing flash -> inside bulk tunnel
const T_EXIT := 9.6       # Act 3 -> Act 4: exit flash -> emerge in new star system
const T_DONE := 11.8       # Act 4 end: return full flight control

var flight: Node3D
var star_index := 0 # 0 is home (Solis)
var _furthest := 0

# UI controls
var _box: VBoxContainer
var _leap: Button
var _gate_btn: Button
var _home: Button
var _overlay: ColorRect
var _post_mat: ShaderMaterial

# 3D wormhole visuals & lighting
var _far_tex: Texture2D
var _gate: Node3D
var _tunnel_sky_mat: ShaderMaterial
var _transit_ahead_light: OmniLight3D
var _transit_rim_light: OmniLight3D

# Active sky state (tracks what sky is currently around the player)
var _cur_sky_tex: Texture2D
var _cur_sky_turn := Basis.IDENTITY
var _cur_sky_tint := Color.WHITE

# Destination sky state prepared for the active wormhole
var _dst_sky_tex: Texture2D
var _dst_sky_turn := Basis.IDENTITY
var _dst_sky_tint := Color(1.06, 0.98, 0.90)

# Sequence state
var _time := -1.0
var _going := 0
var _in_tunnel := false
var _swapped := false
var _exited := false
var _painting := false
var _travel_dir := Vector3.FORWARD
var _right_ax := Vector3.RIGHT
var _up_ax := Vector3.UP
var _start_ship_basis := Basis.IDENTITY
var _saved_fov := 56.0
var _saved_near := 1.7
var _tunnel_elapsed := 0.0

# Interactive free-fly wormhole gate ([K])
var _free_gate_active := false
var _free_gate_target := 1
var _free_gate_rel_dom_d := PackedFloat64Array([0.0, 0.0, 0.0])
var _free_gate_vel_d := PackedFloat64Array([0.0, 0.0, 0.0]) # relative to the dominant body
var _free_gate_time := 0.0
var _free_gate_body: CelestialBody
var _free_gate_reveal := 0.0
var _free_gate_flash := 0.0


func setup(flight_scene: Node3D) -> void:
	flight = flight_scene
	layer = 5

	if ResourceLoader.exists(FAR_GALAXY_PATH):
		_far_tex = load(FAR_GALAXY_PATH)
	_cur_sky_tex = flight.space_panorama_tex

	# HUD Action buttons on right edge
	_box = VBoxContainer.new()
	_box.anchor_left = 1.0
	_box.anchor_right = 1.0
	_box.anchor_top = 0.36
	_box.anchor_bottom = 0.36
	_box.offset_left = -196
	_box.offset_right = -14
	_box.add_theme_constant_override("separation", 6)
	add_child(_box)

	_leap = _button("HYPER LEAP  [J]", Color(0.28, 0.16, 0.56))
	_leap.pressed.connect(func(): start(_furthest + 1))

	_gate_btn = _button("OPEN GATE  [K]", Color(0.14, 0.28, 0.42))
	_gate_btn.pressed.connect(func(): toggle_free_gate(_furthest + 1))

	_home = _button("RETURN HOME", Color(0.08, 0.30, 0.40))
	_home.pressed.connect(func(): start(0))

	# Fullscreen camera post-process overlay (radial zoom blur, fringe, flashes, cinema bars)
	_overlay = ColorRect.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_post_mat = ShaderMaterial.new()
	_post_mat.shader = preload("res://assets/shaders/wormhole.gdshader")
	_overlay.material = _post_mat
	_overlay.visible = false
	add_child(_overlay)

	# 3D crystal wormhole sphere in world space
	_gate = WormholeGate.new()
	_gate.name = "InterstellarWormholeGate"
	_gate.visible = false
	flight.add_child(_gate)

	# Inside-the-wormhole curved spacetime bulk sky shader
	_tunnel_sky_mat = ShaderMaterial.new()
	_tunnel_sky_mat.shader = preload("res://assets/shaders/wormhole_tunnel_sky.gdshader")

	# Dynamic hull illumination lights used inside the bulk tunnel (matches Ref 5 hull reflections!)
	_transit_ahead_light = OmniLight3D.new()
	_transit_ahead_light.light_color = Color(1.0, 0.90, 0.72)
	_transit_ahead_light.omni_range = 120.0
	_transit_ahead_light.light_energy = 0.0
	_transit_ahead_light.shadow_enabled = false
	_transit_ahead_light.visible = false
	flight.add_child(_transit_ahead_light)

	_transit_rim_light = OmniLight3D.new()
	_transit_rim_light.light_color = Color(0.86, 0.92, 1.0)
	_transit_rim_light.omni_range = 80.0
	_transit_rim_light.light_energy = 0.0
	_transit_rim_light.shadow_enabled = false
	_transit_rim_light.visible = false
	flight.add_child(_transit_rim_light)


func _button(text: String, colour: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(182, 38)
	b.add_theme_font_size_override("font_size", 13)
	UITheme.style_button(b, colour, colour.lightened(0.45))
	_box.add_child(b)
	return b


func has_module() -> bool:
	for p in flight.vessel.live_parts:
		if p["type"] == PART_ID and not p["decoupled"]:
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_J:
			start(_furthest + 1)
		elif event.keycode == KEY_K:
			toggle_free_gate(_furthest + 1)


func _can_open_wormhole() -> bool:
	var v: RocketVessel = flight.vessel
	if not has_module():
		return false
	if v.state != RocketVessel.VesselState.FLYING or v.current_atmo_density > 0.001 or v.current_altitude_agl < 950.0:
		flight._show_toast("Climb into space, above the air, before opening a wormhole!")
		return false
	return true


## Computes a deterministic destination sky texture, orientation aligned to travel_dir so the
## glowing galactic core sits dramatically inside the wormhole throat, and subtle tint.
func _prepare_destination_sky(to_index: int, axis: Vector3, up_ref: Vector3) -> void:
	var look_b := Basis.looking_at(axis, up_ref)
	if to_index == 0:
		_dst_sky_tex = flight.space_panorama_tex if flight.space_panorama_tex != null else _far_tex
		_dst_sky_turn = Basis.IDENTITY
		_dst_sky_tint = Color.WHITE
		return

	_dst_sky_tex = _far_tex if _far_tex != null else flight.space_panorama_tex
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("wormhole-sky-%d" % to_index)
	# Keep the fiery galactic core centered-diagonal in the sphere while varying angle per system
	var pitch_off := rng.randf_range(-0.14, 0.14)
	var yaw_off := rng.randf_range(-0.22, 0.22)
	var roll_off := rng.randf_range(0.38, 0.72) * (1.0 if (to_index % 2 == 1) else -1.0)
	_dst_sky_turn = Basis.from_euler(Vector3(pitch_off, yaw_off, roll_off)) * look_b.inverse()

	# Subtle warm gold / amber / copper-ivory Interstellar palette variations per galaxy
	var tints := [
		Color(1.12, 1.00, 0.88),
		Color(1.16, 0.96, 0.80),
		Color(1.04, 1.02, 0.96),
		Color(1.10, 0.94, 0.86),
		Color(1.00, 1.06, 0.98),
	]
	_dst_sky_tint = tints[to_index % tints.size()]


func _compute_travel_frame() -> void:
	var v: RocketVessel = flight.vessel
	_travel_dir = v.ship_basis.y.normalized()
	if _travel_dir.length_squared() < 0.5:
		_travel_dir = Vector3.FORWARD
	var ref_up := Vector3.UP if absf(_travel_dir.dot(Vector3.UP)) < 0.90 else Vector3.RIGHT
	_right_ax = _travel_dir.cross(ref_up).normalized()
	_up_ax = _right_ax.cross(_travel_dir).normalized()


## Spawns or collapses an interactive 3D wormhole gate ahead of the ship in real orbital space.
func toggle_free_gate(to_index: int) -> void:
	if _time >= 0.0:
		return
	if _free_gate_active:
		_free_gate_active = false
		_gate.reveal = 0.0
		_gate.flash = 0.0
		_gate.visible = false
		_gate_btn.text = "OPEN GATE  [K]"
		flight._show_toast("Wormhole gate collapsed.")
		return
	if to_index == star_index:
		to_index = _furthest + 1
	if not _can_open_wormhole():
		return
	if flight.map_mode:
		flight._toggle_map_view()

	_compute_travel_frame()
	_prepare_destination_sky(to_index, _travel_dir, _up_ax)
	_free_gate_target = to_index
	_free_gate_active = true
	_free_gate_reveal = 0.02
	_free_gate_flash = 0.85

	var gate_world_d := OrbitalMath.add64(
		flight.vessel.pos_d,
		OrbitalMath.v64(_travel_dir.x * 220.0, _travel_dir.y * 220.0, _travel_dir.z * 220.0)
	)
	_free_gate_rel_dom_d = OrbitalMath.sub64(gate_world_d, flight.dominant_body.pos_d)
	# the mouth shares the ship's orbit, so it waits ahead until the pilot flies in
	_free_gate_body = flight.dominant_body
	_free_gate_vel_d = OrbitalMath.sub64(flight.vessel.vel_d, _free_gate_body.vel_d)
	_free_gate_time = flight.sim_time

	_gate.throat_radius = 62.0
	_gate.rim_teal_mix = 0.55
	_gate.set_skies(_cur_sky_tex, _cur_sky_turn, _dst_sky_tex, _dst_sky_turn, _dst_sky_tint)
	_gate.position = OrbitalMath.to_vec3(OrbitalMath.sub64(gate_world_d, flight.origin_d))
	_gate.visible = true
	_gate_btn.text = "CLOSE GATE  [K]"
	SoundManager.play_sfx("science", -5.0, 0.45)
	flight._show_toast("Wormhole gate stabilized 220m ahead — orbit to inspect or fly straight in!")


## Starts the full 4-act cinematic Interstellar wormhole leap.
func start(to_index: int, skip_exterior := false) -> void:
	if _time >= 0.0 or to_index == star_index:
		return
	if not skip_exterior and not _can_open_wormhole():
		return
	if flight.map_mode:
		flight._toggle_map_view()

	_free_gate_active = false
	_gate_btn.text = "OPEN GATE  [K]"

	flight.warp_index = 0
	flight.vessel.throttle = 0.0
	flight.vessel.ang_vel = Vector3.ZERO
	_saved_fov = flight.flight_camera.fov
	_saved_near = flight.flight_camera.near
	_start_ship_basis = flight.vessel.ship_basis

	_compute_travel_frame()
	_prepare_destination_sky(to_index, _travel_dir, _up_ax)

	_going = to_index
	_in_tunnel = false
	_swapped = false
	_exited = false
	_tunnel_elapsed = 0.0
	_time = T_ENTER - 0.05 if skip_exterior else 0.0

	_gate.throat_radius = 62.0
	_gate.reveal = 0.02
	_gate.flash = 0.0
	_gate.rim_teal_mix = 0.42
	_gate.set_skies(_cur_sky_tex, _cur_sky_turn, _dst_sky_tex, _dst_sky_turn, _dst_sky_tint)
	_gate.position = flight.vessel.position + _travel_dir * 185.0
	_gate.visible = not skip_exterior

	flight.cinematic_camera_active = true
	if flight.ui_root != null:
		flight.ui_root.visible = false
	_overlay.visible = true
	_set_post(Vector2(0.5, 0.5), 0.0, 0.0, 0.0, 0.0, 0.0)

	if SoundManager._streams.has("wormhole"):
		SoundManager.play_sfx("wormhole", -3.0, 1.0)
	else:
		SoundManager.play_sfx("science", -4.0, 0.45)


func _set_post(focus_uv: Vector2, blur: float, fringe: float, flash: float, vig: float, bars: float) -> void:
	var view := _overlay.size
	_post_mat.set_shader_parameter("aspect", view.x / maxf(view.y, 1.0))
	_post_mat.set_shader_parameter("focus", focus_uv)
	_post_mat.set_shader_parameter("blur", blur)
	_post_mat.set_shader_parameter("fringe", fringe)
	_post_mat.set_shader_parameter("flash", flash)
	_post_mat.set_shader_parameter("vignette", vig)
	_post_mat.set_shader_parameter("bars", bars)
	_post_mat.set_shader_parameter("time_s", Time.get_ticks_msec() / 1000.0)


func _process(delta: float) -> void:
	var on := has_module()
	_box.visible = on and _time < 0.0
	_home.visible = star_index != 0

	# Update interactive free-fly wormhole gate if active
	if _free_gate_active and _time < 0.0:
		_update_free_gate(delta)
		return

	if _time < 0.0:
		return

	var dt := minf(delta, 0.05)
	if not _painting:
		_time += dt
	if _in_tunnel:
		_tunnel_elapsed += dt

	if _time < T_APPROACH:
		_update_act1_reveal()
	elif _time < T_ENTER:
		_update_act2_plunge()
	elif _time < T_EXIT:
		_update_act3_tunnel()
	elif _time < T_DONE:
		_update_act4_emergence()
	else:
		_finish_leap()


func _update_free_gate(delta: float) -> void:
	_coast_free_gate()
	var gate_world_d := OrbitalMath.add64(_free_gate_body.pos_d, _free_gate_rel_dom_d)
	var gate_pos := OrbitalMath.to_vec3(OrbitalMath.sub64(gate_world_d, flight.origin_d))
	_gate.position = gate_pos
	_free_gate_reveal = lerpf(_free_gate_reveal, 1.0, minf(delta * 3.5, 1.0))
	_free_gate_flash = maxf(_free_gate_flash - delta * 2.2, 0.0)
	_gate.reveal = _free_gate_reveal
	_gate.flash = _free_gate_flash
	var dist := gate_pos.distance_to(flight.vessel.position)
	# Intensify emerald-teal rim bands as the player approaches closely (Ref 3)
	_gate.rim_teal_mix = lerpf(0.38, 0.90, clampf(1.0 - (dist - 65.0) / 160.0, 0.0, 1.0))
	# Fly right into the throat to trigger the transit!
	if dist < _gate.throat_radius * 0.94:
		var target := _free_gate_target
		start(target, true)


# the same gravity that bends the ship's path bends the gate's
func _coast_free_gate() -> void:
	var left: float = flight.sim_time - _free_gate_time
	_free_gate_time = flight.sim_time
	if left <= 0.0:
		return
	var steps: int = clampi(ceili(left / 0.02), 1, 400)
	var h: float = left / steps
	for i in steps:
		var r := OrbitalMath.to_vec3(_free_gate_rel_dom_d)
		var dist: float = maxf(r.length(), _free_gate_body.radius)
		var g := r * (-_free_gate_body.mu / (dist * dist * dist))
		_free_gate_vel_d = OrbitalMath.add64(_free_gate_vel_d, OrbitalMath.v64(g.x * h, g.y * h, g.z * h))
		_free_gate_rel_dom_d = OrbitalMath.add64(_free_gate_rel_dom_d, OrbitalMath.v64(
			_free_gate_vel_d[0] * h, _free_gate_vel_d[1] * h, _free_gate_vel_d[2] * h))


## Act 1 (0.0 -> 2.4s): Crystal wormhole blooms open ahead; ship framed on left foreground (Ref 1 & Ref 4).
func _update_act1_reveal() -> void:
	var p := clampf(_time / T_APPROACH, 0.0, 1.0)
	var open_t := smoothstep(0.0, 0.42, p)
	_gate.visible = true
	_gate.throat_radius = 62.0
	_gate.reveal = open_t
	_gate.flash = exp(-pow((_time - 0.22) / 0.24, 2.0)) * 0.85
	_gate.rim_teal_mix = lerpf(0.36, 0.55, p)
	var gate_dist := lerpf(192.0, 172.0, smoothstep(0.0, 1.0, p))
	_gate.position = flight.vessel.position + _travel_dir * gate_dist

	# Gently orient spacecraft nose straight toward the wormhole mouth
	var target_b := Basis(_right_ax, _travel_dir, _up_ax).orthonormalized()
	flight.vessel.ship_basis = _start_ship_basis.slerp(target_b, smoothstep(0.0, 0.75, p))
	flight.vessel.basis = flight.vessel.ship_basis

	# Bright key sunlight illuminating the foreground spacecraft hull crisply next to the orb (Ref 1!)
	if flight.sun_light != null:
		flight.sun_light.light_energy = 2.6
		flight.sun_light.light_color = Color(1.0, 0.98, 0.94)
		var key_dir := (_up_ax * 0.50 + _right_ax * 0.68 - _travel_dir * 0.52).normalized()
		flight.sun_light.look_at_from_position(flight.vessel.position + key_dir * 60.0, flight.vessel.position, _up_ax)

	# Ref 1 camera composition: 3/4 broadside of illuminated spacecraft hull filling LEFT third (~28% X),
	# giant translucent crystal wormhole sphere suspended cleanly in CENTER-RIGHT (~53% X)!
	var ship_mid: Vector3 = flight.vessel.position + _travel_dir * 2.5
	var cam_pos: Vector3 = ship_mid \
		- _travel_dir * lerpf(14.5, 13.0, p) \
		+ _right_ax * lerpf(5.4, 4.8, p) \
		+ _up_ax * lerpf(1.6, 1.2, p)
	var look_pt: Vector3 = ship_mid + _travel_dir * 60.0 + _right_ax * lerpf(0.8, 0.5, p)
	flight.flight_camera.fov = lerpf(_saved_fov, 54.0, smoothstep(0.0, 1.0, p))
	flight.flight_camera.look_at_from_position(cam_pos, look_pt, _up_ax)

	var bars := smoothstep(0.0, 0.6, _time) * 0.52
	_set_post(Vector2(0.55, 0.5), 0.0, 0.0, 0.0, 0.14 * open_t, bars)


## Act 2 (2.4 -> 4.4s): Looming approach into the glowing crystal sphere & throat crossing (Ref 3).
func _update_act2_plunge() -> void:
	var p := clampf((_time - T_APPROACH) / (T_ENTER - T_APPROACH), 0.0, 1.0)
	var accel := p * p * (2.2 - 1.2 * p)
	var gate_dist := lerpf(172.0, 14.0, accel)
	_gate.visible = true
	_gate.throat_radius = 62.0
	_gate.reveal = 1.0
	# Emerald-teal curved gravitational-lensing ribbons intensify right at close approach (Ref 3!)
	_gate.rim_teal_mix = lerpf(0.55, 0.96, smoothstep(0.0, 0.72, p))
	_gate.flash = smoothstep(0.76, 1.0, p) * 1.4
	_gate.position = flight.vessel.position + _travel_dir * gate_dist

	var target_b := Basis(_right_ax, _travel_dir, _up_ax).orthonormalized()
	flight.vessel.ship_basis = target_b
	flight.vessel.basis = target_b

	# Camera pulls smoothly behind ship looking straight into the colossal glowing sphere
	var tt := _time * 26.0
	var shake := (p * p) * 0.18
	var shake_v := (_right_ax * sin(tt * 1.3) + _up_ax * cos(tt * 1.9)) * shake
	var cam_pos: Vector3 = flight.vessel.position \
		- _travel_dir * lerpf(18.0, 23.0, smoothstep(0.0, 0.8, p)) \
		+ _right_ax * lerpf(5.4, 1.2, smoothstep(0.0, 0.85, p)) \
		+ _up_ax * lerpf(1.4, -0.8, smoothstep(0.0, 0.85, p)) \
		+ shake_v
	var look_pt: Vector3 = flight.vessel.position + _travel_dir * maxf(gate_dist, 40.0)
	flight.flight_camera.fov = lerpf(54.0, 72.0, p * p)
	flight.flight_camera.look_at_from_position(cam_pos, look_pt, _up_ax)

	var entry_flash := smoothstep(0.84, 1.0, p) * 0.92
	var blur := smoothstep(0.45, 1.0, p) * 0.45
	var fringe := smoothstep(0.50, 1.0, p) * 0.36
	_set_post(Vector2(0.5, 0.5), blur, fringe, entry_flash, lerpf(0.14, 0.36, p), 0.52)


## Act 3 (4.4 -> 7.6s): Inside the curved Interstellar spacetime bulk tunnel (Refs 2 & 5).
func _update_act3_tunnel() -> void:
	if not _in_tunnel:
		_enter_tunnel()

	var p := clampf((_time - T_ENTER) / (T_EXIT - T_ENTER), 0.0, 1.0)
	# Trigger the real star system swap shortly after entering the tunnel
	if not _swapped and _time > T_ENTER + 0.18:
		_swapped = true
		_arrive(_going)

	# Keep tunnel sky & ship orientation live (even while _painting runs asynchronously)
	var target_b := Basis(_right_ax, _travel_dir, _up_ax).orthonormalized()
	flight.vessel.ship_basis = target_b
	flight.vessel.basis = target_b

	_tunnel_sky_mat.set_shader_parameter("travel_axis", _travel_dir)
	_tunnel_sky_mat.set_shader_parameter("time_s", _tunnel_elapsed)
	_tunnel_sky_mat.set_shader_parameter("progress", p)
	_tunnel_sky_mat.set_shader_parameter("speed", lerpf(1.15, 1.65, p))
	_tunnel_sky_mat.set_shader_parameter("intensity", 1.15)

	# Dynamic moving golden-white & cool-silver light reflecting off the 3D spacecraft hull (Ref 5!)
	var ship_mid: Vector3 = flight.vessel.position + _travel_dir * 2.5
	_transit_ahead_light.position = ship_mid + _travel_dir * 12.0 + _right_ax * 14.0 + _up_ax * 5.0
	_transit_ahead_light.light_energy = 7.5 + 3.0 * p + 1.4 * sin(_tunnel_elapsed * 9.5)
	var orb_ang := _tunnel_elapsed * 3.8
	_transit_rim_light.position = ship_mid + _right_ax * (10.0 + 3.0 * cos(orb_ang)) + _up_ax * (6.0 * sin(orb_ang)) - _travel_dir * 3.0
	_transit_rim_light.light_energy = 5.2 + 1.8 * sin(_tunnel_elapsed * 12.0)

	# Two-beat camera inside the bulk tunnel:
	#  - First half (Ref 2): unobstructed wide-angle POV ahead of the nose cone rushing straight into
	#    the dark glossy throat ringed by golden caustic beads + sweeping light waves left & right!
	#  - Second half (Ref 5): dramatic hull-side angle with illuminated spacecraft fuselage framing
	#    the LEFT third (~24% X) while the blazing jagged white-gold light river rips along the right!
	var beat2 := smoothstep(0.42, 0.70, p)
	var tt := _tunnel_elapsed * 26.0
	# the hull shudders hardest in the middle of the crossing
	var rough := 0.05 + 0.11 * sin(p * PI) * (0.6 + 0.4 * sin(_tunnel_elapsed * 2.7))
	var jitter := (_right_ax * (sin(tt * 1.4) + 0.5 * sin(tt * 3.3)) + _up_ax * (cos(tt * 2.1) + 0.5 * cos(tt * 4.1))) * rough * 0.7
	var cam_a: Vector3 = ship_mid + _travel_dir * 28.0 + jitter
	var look_a: Vector3 = ship_mid + _travel_dir * 140.0
	# camera bolted to the hull: our own ship in the foreground, the tunnel huge beyond it
	var cam_b: Vector3 = ship_mid - _travel_dir * 6.2 + _right_ax * 3.1 + _up_ax * 1.5 + jitter * 0.45
	var look_b: Vector3 = ship_mid + _travel_dir * 40.0 + _right_ax * 1.4 + _up_ax * 0.4
	var cam_pos: Vector3 = cam_a.lerp(cam_b, beat2)
	var look_pt: Vector3 = look_a.lerp(look_b, beat2)

	var roll_ang := lerpf(0.10, -0.14, beat2) + 0.025 * sin(_tunnel_elapsed * 2.3)
	var cam_up := _up_ax.rotated(_travel_dir, roll_ang)
	flight.flight_camera.fov = lerpf(84.0, 78.0, beat2) + 6.0 * smoothstep(0.78, 1.0, p)
	# the hull is only a metre or two from this lens: the chase camera's near plane would slice it open
	flight.flight_camera.near = 0.2
	flight.flight_camera.look_at_from_position(cam_pos, look_pt, cam_up)

	# Entry flash decay + exit flash surge + sleek radial zoom blur (keeps Ref 5 hull razor sharp!)
	var f_in := (1.0 - smoothstep(0.0, 0.14, p)) * 0.90
	var f_out := smoothstep(0.86, 1.0, p) * 0.96
	var blur := lerpf(0.11, 0.04, beat2) + 0.05 * sin(p * PI)
	var fringe := lerpf(0.20, 0.10, beat2) + 0.06 * sin(p * PI)
	var focus_uv := Vector2(lerpf(0.5, 0.56, beat2), 0.5)
	_set_post(focus_uv, blur, fringe, maxf(f_in, f_out), 0.34, 0.56)


func _enter_tunnel() -> void:
	_in_tunnel = true
	_gate.reveal = 0.0
	_gate.flash = 0.0
	_gate.visible = false
	flight.hide_worlds_for_transit = true
	for pr in flight.planet_renderers.values():
		pr.visible = false
	if flight.launchpad_node != null:
		flight.launchpad_node.visible = false

	_tunnel_sky_mat.set_shader_parameter("near_map", _cur_sky_tex if _cur_sky_tex != null else _far_tex)
	_tunnel_sky_mat.set_shader_parameter("near_turn", _cur_sky_turn)
	_tunnel_sky_mat.set_shader_parameter("far_map", _dst_sky_tex if _dst_sky_tex != null else _cur_sky_tex)
	_tunnel_sky_mat.set_shader_parameter("far_turn", _dst_sky_turn)
	_tunnel_sky_mat.set_shader_parameter("far_tint", Vector3(_dst_sky_tint.r, _dst_sky_tint.g, _dst_sky_tint.b))
	flight.world_env.environment.sky.sky_material = _tunnel_sky_mat
	flight.world_env.environment.ambient_light_energy = 0.08
	if flight.sun_light != null:
		flight.sun_light.light_energy = 0.25
	if flight.planetshine_light != null:
		flight.planetshine_light.light_energy = 0.0

	_transit_ahead_light.visible = true
	_transit_rim_light.visible = true


## Act 4 (7.6 -> 9.8s): Emerge into the destination star system while exit wormhole closes behind us.
func _update_act4_emergence() -> void:
	if not _exited:
		_exit_tunnel()

	var p := clampf((_time - T_EXIT) / (T_DONE - T_EXIT), 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - p, 2.5)

	# Exit wormhole shrinks & closes behind the ship, showing our previous galaxy inside it!
	var close_t := 1.0 - smoothstep(0.18, 0.90, p)
	_gate.visible = close_t > 0.005
	_gate.throat_radius = 56.0
	_gate.reveal = close_t
	_gate.flash = exp(-pow((p - 0.85) / 0.12, 2.0)) * 0.7
	_gate.rim_teal_mix = 0.42
	_gate.position = flight.vessel.position - _travel_dir * lerpf(115.0, 260.0, ease_out)

	# Smoothly glide camera from dramatic arrival angle back to the player's standard orbital camera
	var cam_up := Vector3.UP
	var rel_dom := OrbitalMath.to_vec3(OrbitalMath.sub64(flight.vessel.pos_d, flight.dominant_body.pos_d))
	var planet_up := rel_dom.normalized() if rel_dom.length() > 1.0 else Vector3.UP
	if flight.vessel.current_altitude_asl < flight.dominant_body.radius * 0.85:
		cam_up = planet_up
	var ref := Vector3.FORWARD if absf(cam_up.dot(Vector3.FORWARD)) < 0.92 else Vector3.RIGHT
	var cam_east := ref.cross(cam_up).normalized()
	var cam_north := cam_up.cross(cam_east).normalized()
	var horiz_dir := cam_east * sin(flight.cam_yaw) + cam_north * cos(flight.cam_yaw)
	var end_dir := (horiz_dir * cos(flight.cam_pitch) - cam_up * sin(flight.cam_pitch)).normalized()
	var end_cam: Vector3 = flight.vessel.position + end_dir * flight.cam_dist

	var start_cam: Vector3 = flight.vessel.position + _travel_dir * 20.0 + _right_ax * 8.0 + _up_ax * 5.0
	var cam_pos: Vector3 = start_cam.lerp(end_cam, smoothstep(0.0, 1.0, p))
	# back out of the tunnel: a very close near plane would cut into the new worlds far away
	flight.flight_camera.near = _saved_near
	flight.flight_camera.fov = lerpf(66.0, _saved_fov, smoothstep(0.0, 0.85, p))
	flight.flight_camera.look_at_from_position(cam_pos, flight.vessel.position, cam_up)

	var f_exit := (1.0 - smoothstep(0.0, 0.28, p)) * 0.95
	var blur := (1.0 - smoothstep(0.0, 0.35, p)) * 0.35
	var bars := (1.0 - smoothstep(0.55, 1.0, p)) * 0.56
	_set_post(Vector2(0.5, 0.5), blur, blur * 0.5, f_exit, (1.0 - p) * 0.25, bars)


func _exit_tunnel() -> void:
	_exited = true
	_in_tunnel = false
	_transit_ahead_light.visible = false
	_transit_rim_light.visible = false

	# Save previous sky so the closing exit sphere shows the galaxy we just came from!
	var prev_tex := _cur_sky_tex
	var prev_turn := _cur_sky_turn

	# Promote destination sky to active star-system sky (matches what we saw inside the wormhole!)
	_cur_sky_tex = _dst_sky_tex
	_cur_sky_turn = _dst_sky_turn
	_cur_sky_tint = _dst_sky_tint
	if _cur_sky_tex != null:
		flight.sky_mat.set_shader_parameter("space_map", _cur_sky_tex)
		flight.sky_mat.set_shader_parameter("has_space_map", true)
	flight.sky_mat.set_shader_parameter("space_turn", _cur_sky_turn)
	flight.sky_mat.set_shader_parameter("space_tint", Vector3(_cur_sky_tint.r, _cur_sky_tint.g, _cur_sky_tint.b))

	flight.world_env.environment.sky.sky_material = flight.sky_mat
	flight.hide_worlds_for_transit = false

	# Re-anchor travel frame to the vessel's new orbital direction so the exit wormhole trails cleanly behind
	_compute_travel_frame()
	_gate.set_skies(_cur_sky_tex, _cur_sky_turn, prev_tex, prev_turn, Color.WHITE)
	_gate.visible = true
	flight._sync_world_transforms(true)


func _finish_leap() -> void:
	_time = -1.0
	_in_tunnel = false
	_gate.visible = false
	_overlay.visible = false
	_transit_ahead_light.visible = false
	_transit_rim_light.visible = false
	flight.flight_camera.fov = _saved_fov
	flight.flight_camera.near = _saved_near
	flight.cinematic_camera_active = false
	flight.hide_worlds_for_transit = false
	if flight.ui_root != null:
		flight.ui_root.visible = true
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
