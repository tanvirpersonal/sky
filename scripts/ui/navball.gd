class_name NavballControl
extends Control

## Authentic KSP Artificial Horizon Navball!
## Draws 3D-projected spherical attitude hemisphere (blue sky / brown terrain),
## pitch rings, heading readout, Prograde (green), Retrograde (yellow-green X),
## Radial Out (cyan), and Target Transfer Burn (magenta diamond).

var ship_basis: Basis = Basis.IDENTITY
var radial_up: Vector3 = Vector3.UP
var prograde_dir: Vector3 = Vector3.ZERO
var target_dir: Vector3 = Vector3.ZERO
var maneuver_dir: Vector3 = Vector3.ZERO
var show_prograde: bool = false
var show_target: bool = false
var show_maneuver: bool = false
var heading_deg: float = 0.0
var pitch_deg: float = 90.0
var _drawn: Array = []

const BEZEL := "res://assets/textures/hud/navball_bezel.png"
const BALL := "res://assets/textures/hud/navball_ball.png"
const BALL_FRACTION := 0.728  # ball radius compared with the bezel's outer radius

var _ball := ColorRect.new()
var _marks := Control.new()
var _front := Control.new()  # heading readout, above the bezel
var _mat := ShaderMaterial.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat.shader = load("res://assets/shaders/navball.gdshader")
	_mat.set_shader_parameter("map", load(BALL))
	_ball.material = _mat
	var bezel := TextureRect.new()
	bezel.texture = load(BEZEL)
	bezel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bezel.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for node in [_ball, _marks, bezel, _front]:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(node)
	bezel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for node in [_marks, _front]:
		node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_marks.draw.connect(_draw_marks)
	_front.draw.connect(_draw_front)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	var d := minf(size.x, size.y) * BALL_FRACTION
	_ball.size = Vector2(d, d)
	_ball.position = (size - _ball.size) * 0.5


func update_navball(basis_world: Basis, up_world: Vector3, pro_world: Vector3, tgt_world: Vector3, man_world: Vector3 = Vector3.ZERO) -> void:
	ship_basis = basis_world
	radial_up = up_world.normalized()
	show_prograde = pro_world.length() > 0.01
	prograde_dir = pro_world.normalized() if show_prograde else Vector3.ZERO
	show_target = tgt_world.length() > 0.01
	target_dir = tgt_world.normalized() if show_target else Vector3.ZERO
	show_maneuver = man_world.length() > 0.01
	maneuver_dir = man_world.normalized() if show_maneuver else Vector3.ZERO

	# Pitch angle relative to local horizon (-90 straight down .. +90 straight up)
	var sin_p: float = clampf(ship_basis.y.dot(radial_up), -1.0, 1.0)
	pitch_deg = rad_to_deg(asin(sin_p))

	# Heading angle around radial_up
	var north := Vector3(0.0, 0.0, -1.0)
	if absf(radial_up.dot(north)) > 0.95:
		north = Vector3(1.0, 0.0, 0.0)
	north = (north - radial_up * north.dot(radial_up)).normalized()
	var east := north.cross(radial_up).normalized()
	var nose_h := ship_basis.y - radial_up * sin_p
	if nose_h.length() > 0.05:
		nose_h = nose_h.normalized()
		heading_deg = fposmod(rad_to_deg(atan2(nose_h.dot(east), nose_h.dot(north))), 360.0)
	var now := [ship_basis, radial_up, prograde_dir, target_dir, maneuver_dir]
	if now != _drawn:
		_drawn = now
		_mat.set_shader_parameter("ship", ship_basis)
		_mat.set_shader_parameter("up_dir", radial_up)
		_mat.set_shader_parameter("north_dir", north)
		_mat.set_shader_parameter("east_dir", east)
		_marks.queue_redraw()
		_front.queue_redraw()


# Where a world direction shows on the ball; hidden when it is on the far side
func _spot(world_dir: Vector3) -> Variant:
	var local: Vector3 = ship_basis.inverse() * world_dir.normalized()
	if local.y < -0.05:
		return null
	return size * 0.5 + Vector2(local.x, -local.z) * (_ball.size.x * 0.5 * 0.96)


func _ring(at: Vector2, k: float, colour: Color, spokes: Array, dot_: bool) -> void:
	for width in [[4.6, Color(0, 0, 0, 0.55)], [2.2, colour]]:
		_marks.draw_arc(at, 7.0 * k, 0.0, TAU, 24, width[1], width[0] * k, true)
		for a in spokes:
			var d := Vector2.from_angle(deg_to_rad(a))
			_marks.draw_line(at + d * 7.0 * k, at + d * 13.0 * k, width[1], width[0] * k, true)
	if dot_:
		_marks.draw_circle(at, 2.0 * k, colour)


func _draw_marks() -> void:
	var k := size.x / 290.0
	var out = _spot(radial_up)
	if out != null:
		_ring(out, k * 0.75, Color(0.35, 0.95, 1.0), [], true)
	if show_prograde:
		var pro = _spot(prograde_dir)
		if pro != null:
			_ring(pro, k, Color(0.45, 1.0, 0.35), [-90, 0, 180], true)
		var retro = _spot(-prograde_dir)
		if retro != null:
			_ring(retro, k, Color(0.45, 1.0, 0.35), [45, 135, 225, 315], false)
	if show_target:
		var tgt = _spot(target_dir)
		if tgt != null:
			_ring(tgt, k, Color(1.0, 0.4, 0.92), [45, 135, 225, 315], true)
	if show_maneuver:
		var man = _spot(maneuver_dir)
		if man != null:
			_ring(man, k * 1.08, Color(0.28, 0.72, 1.0), [-90, -30, 30, 90, 150, 210], true)
			_marks.draw_arc(man, 11.5 * k, 0.0, TAU, 24, Color(1.0, 0.80, 0.22), 2.2 * k, true)
	# the fixed nose sight
	var c := size * 0.5
	var gold := Color(1.0, 0.78, 0.25)
	for width in [[7.0, Color(0.25, 0.1, 0.02, 0.85)], [3.4, gold]]:
		_marks.draw_arc(c, 10.0 * k, 0.0, TAU, 28, width[1], width[0] * k, true)
		for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var reach := 33.0 if d.x != 0.0 else 22.0
			_marks.draw_line(c + d * 10.0 * k, c + d * reach * k, width[1], width[0] * k, true)
	_marks.draw_circle(c, 2.8 * k, gold)


func _draw_front() -> void:
	var font := ThemeDB.fallback_font
	var k := size.x / 290.0
	var mid := size.x * 0.5
	# framed window for the heading
	var tab := Rect2(mid - 28.0 * k, size.y * 0.5 - size.y * 0.464 - 11.0 * k, 56.0 * k, 21.0 * k)
	_front.draw_rect(tab.grow(2.0), Color(0, 0, 0.02, 0.95))
	_front.draw_rect(tab, Color(0.035, 0.040, 0.095))
	_front.draw_rect(tab, Color(0.45, 0.60, 0.76, 0.7), false, 1.0)
	_front.draw_string(font, Vector2(mid - 30, size.y * 0.5 - size.y * 0.464 + 5.0 * k),
			"%03d°" % [int(round(heading_deg)) % 360], HORIZONTAL_ALIGNMENT_CENTER, 60, int(14 * k), Color(0.9, 0.95, 1.0))
	_front.draw_string(font, Vector2(mid - 30, size.y * 0.5 + _ball.size.y * 0.5 - 8.0 * k),
			"%+d°" % int(round(pitch_deg)), HORIZONTAL_ALIGNMENT_CENTER, 60, int(12 * k), Color(1, 1, 1, 0.9))
