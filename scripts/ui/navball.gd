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
var show_prograde: bool = false
var show_target: bool = false
var heading_deg: float = 0.0
var pitch_deg: float = 90.0
var _drawn: Array = []


func _ready() -> void:
	custom_minimum_size = Vector2(188, 188)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_navball(basis_world: Basis, up_world: Vector3, pro_world: Vector3, tgt_world: Vector3) -> void:
	ship_basis = basis_world
	radial_up = up_world.normalized()
	show_prograde = pro_world.length() > 0.01
	prograde_dir = pro_world.normalized() if show_prograde else Vector3.ZERO
	show_target = tgt_world.length() > 0.01
	target_dir = tgt_world.normalized() if show_target else Vector3.ZERO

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
	var now := [ship_basis, radial_up, prograde_dir, target_dir]
	if now != _drawn:
		_drawn = now
		queue_redraw()


func _project_dir(world_dir: Vector3, center: Vector2, r: float) -> Dictionary:
	# Convert world direction into ship-local coordinates where +Y is nose (center of navball!)
	var local: Vector3 = ship_basis.inverse() * world_dir.normalized()
	# Front hemisphere: local.y >= 0
	var visible_front: bool = local.y > -0.18
	var sx: float = local.x
	var sy: float = local.z
	var pt := center + Vector2(sx, sy) * (r * 0.90)
	return {"pos": pt, "front": visible_front, "depth": local.y}


func _draw() -> void:
	var c := size * 0.5
	var r: float = minf(size.x, size.y) * 0.44

	# Outer metallic bezel ring
	draw_circle(c, r + 6.0, Color(0.035, 0.055, 0.09, 0.90), true, -1.0, true)
	draw_arc(c, r + 5.0, 0.0, TAU, 64, Color(0.42, 0.72, 1.0, 0.40), 1.4, true)

	# Determine horizon line in navball 2D screen coordinates
	# Up vector in ship local space: local_up = ship_basis.inverse() * radial_up
	var lup: Vector3 = ship_basis.inverse() * radial_up
	# Fill sphere base color depending on whether nose points skyward or groundward
	var sky_col := Color(0.12, 0.44, 0.78)
	var gnd_col := Color(0.48, 0.28, 0.14)
	draw_circle(c, r, sky_col if lup.y >= 0.0 else gnd_col)

	# Draw clipped half-plane polygon for opposing hemisphere so pitch & roll rotate smoothly!
	var horiz_2d := Vector2(lup.x, lup.z)
	var hlen: float = horiz_2d.length()
	if hlen > 0.001:
		var up_2d := horiz_2d / hlen
		var right_2d := Vector2(-up_2d.y, up_2d.x)
		# Signed distance from center to horizon chord = lup.y * r
		var d_off: float = clampf(lup.y, -0.99, 0.99) * r
		var poly := PackedVector2Array()
		var steps: int = 36
		var is_sky_front: bool = lup.y >= 0.0
		# Draw ground hemisphere polygon when sky is base (or sky polygon when ground is base)
		var fill_col: Color = gnd_col if is_sky_front else sky_col
		var sign_dir: float = -1.0 if is_sky_front else 1.0
		for i in range(steps + 1):
			var ang: float = (TAU * float(i)) / float(steps)
			var pt_dir := Vector2(cos(ang), sin(ang))
			var pt := pt_dir * r
			var signed_h: float = pt.dot(up_2d) + d_off
			if signed_h * sign_dir >= 0.0:
				poly.append(c + pt)
		# Add horizon chord endpoints for clean straight horizon cut
		var chord_half: float = sqrt(maxf(r * r - d_off * d_off, 0.0))
		var p_a := c - up_2d * d_off - right_2d * chord_half
		var p_b := c - up_2d * d_off + right_2d * chord_half
		# Rebuild clean ordered polygon for the shaded hemisphere
		var half_poly := PackedVector2Array()
		var a0: float = atan2((p_a - c).y, (p_a - c).x)
		var a1: float = atan2((p_b - c).y, (p_b - c).x)
		var mid_test: Vector2 = Vector2(cos((a0 + a1) * 0.5), sin((a0 + a1) * 0.5)) * r
		var sweep: float = a1 - a0
		if sweep < 0.0:
			sweep += TAU
		var test_ang: float = a0 + sweep * 0.5
		var test_pt := Vector2(cos(test_ang), sin(test_ang)) * r
		if (test_pt.dot(up_2d) + d_off) * sign_dir < 0.0:
			a0 = a1
			sweep = TAU - sweep
		for i in range(25):
			var aa: float = a0 + sweep * (float(i) / 24.0)
			half_poly.append(c + Vector2(cos(aa), sin(aa)) * r)
		if half_poly.size() >= 3:
			draw_colored_polygon(half_poly, fill_col)
		# Crisp white horizon line!
		draw_line(p_a, p_b, Color(0.95, 0.97, 1.0, 0.92), 2.2)

	# Draw subtle pitch grid rings
	draw_arc(c, r * 0.35, 0.0, TAU, 24, Color(1, 1, 1, 0.16), 1.0)
	draw_arc(c, r * 0.70, 0.0, TAU, 32, Color(1, 1, 1, 0.16), 1.0)

	# Radial Out marker (Cyan circle + dot)
	var rad_p := _project_dir(radial_up, c, r)
	if rad_p["front"]:
		draw_arc(rad_p["pos"], 6.0, 0.0, TAU, 16, Color(0.28, 0.92, 1.0), 1.8)
		draw_circle(rad_p["pos"], 2.0, Color(0.28, 0.92, 1.0))

	# Prograde (Lime Green) & Retrograde (Yellow-Green X)
	if show_prograde:
		var pro := _project_dir(prograde_dir, c, r)
		if pro["front"]:
			var pp: Vector2 = pro["pos"]
			draw_arc(pp, 7.5, 0.0, TAU, 18, Color(0.45, 1.0, 0.25), 2.2)
			draw_circle(pp, 2.2, Color(0.45, 1.0, 0.25))
			draw_line(pp + Vector2(-12, 0), pp + Vector2(-7.5, 0), Color(0.45, 1.0, 0.25), 2.0)
			draw_line(pp + Vector2(7.5, 0), pp + Vector2(12, 0), Color(0.45, 1.0, 0.25), 2.0)
			draw_line(pp + Vector2(0, -12), pp + Vector2(0, -7.5), Color(0.45, 1.0, 0.25), 2.0)

		var ret := _project_dir(-prograde_dir, c, r)
		if ret["front"]:
			var rp: Vector2 = ret["pos"]
			draw_arc(rp, 7.5, 0.0, TAU, 18, Color(0.88, 1.0, 0.22), 2.2)
			draw_line(rp + Vector2(-6, -6), rp + Vector2(6, 6), Color(0.88, 1.0, 0.22), 2.0)
			draw_line(rp + Vector2(-6, 6), rp + Vector2(6, -6), Color(0.88, 1.0, 0.22), 2.0)

	# Target / Transfer Burn Marker (Magenta Diamond!)
	if show_target:
		var tgt := _project_dir(target_dir, c, r)
		if tgt["front"]:
			var tp: Vector2 = tgt["pos"]
			var d := 8.5
			var pts := PackedVector2Array([
				tp + Vector2(0, -d), tp + Vector2(d, 0),
				tp + Vector2(0, d), tp + Vector2(-d, 0), tp + Vector2(0, -d)
			])
			draw_polyline(pts, Color(1.0, 0.28, 0.88), 2.4)
			draw_circle(tp, 2.2, Color(1.0, 0.28, 0.88))

	# Center Aircraft/Rocket Nose Reticle (KSP Orange-Yellow W-wings!)
	var ret_c := Color(1.0, 0.68, 0.14)
	draw_line(c + Vector2(-18, 0), c + Vector2(-6, 0), ret_c, 2.8)
	draw_line(c + Vector2(-6, 0), c + Vector2(0, 5), ret_c, 2.8)
	draw_line(c + Vector2(0, 5), c + Vector2(6, 0), ret_c, 2.8)
	draw_line(c + Vector2(6, 0), c + Vector2(18, 0), ret_c, 2.8)
	draw_circle(c, 2.4, Color(1.0, 0.90, 0.40))

	# Outer rim shading & heading text pill at bottom
	draw_arc(c, r, 0.0, TAU, 48, Color(0.18, 0.28, 0.42, 0.95), 3.0)
	var font := ThemeDB.fallback_font
	var hdg_txt := "%03d°   %+03d°" % [int(round(heading_deg)) % 360, int(round(pitch_deg))]
	draw_rect(Rect2(c.x - 42, c.y + r - 18, 84, 18), Color(0.04, 0.07, 0.12, 0.88), true)
	draw_string(font, Vector2(c.x - 36, c.y + r - 5), hdg_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.75, 0.92, 1.0))
