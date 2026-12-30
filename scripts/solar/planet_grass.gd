class_name PlanetGrass
extends Node3D

## GPU-instanced (MultiMesh) planetary grass near the camera only.
## - World-locked cube-face lattice (zero grass swimming as camera moves)
## - Two rings on High/Ultra: near ring casts shadows, far ring casts NO shadows
## - Linked to GameState.quality_preset_index (Low / Medium / High / Ultra)
## - Zero draw calls & zero rebuilds when camera is above grass range (1 km, 20 km, orbit)
## - Floating-origin safe (ring node anchored at planet-local surface point for millimeter precision)

const FACES := [
	[Vector3.UP, Vector3.RIGHT, Vector3.BACK],
	[Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
	[Vector3.RIGHT, Vector3.FORWARD, Vector3.UP],
	[Vector3.LEFT, Vector3.BACK, Vector3.UP],
	[Vector3.FORWARD, Vector3.LEFT, Vector3.UP],
	[Vector3.BACK, Vector3.RIGHT, Vector3.UP],
]

# Per-quality preset settings: step_m sized so full 360-degree annulus ALWAYS fits inside cap (zero asymmetric cutoff)
const PRESETS := [
	# 0 = Low: thin far ring only
	{"near_r": 0.0,  "near_step": 0.0,  "near_cap": 0,    "far_r": 58.0,  "far_step": 2.30, "far_cap": 2300,  "fade_start": 34.0},
	# 1 = Medium: far ring only, denser
	{"near_r": 0.0,  "near_step": 0.0,  "near_cap": 0,    "far_r": 84.0,  "far_step": 1.90, "far_cap": 6800,  "fade_start": 48.0},
	# 2 = High: dense near meadow + far ring
	{"near_r": 34.0, "near_step": 1.15, "near_cap": 3400, "far_r": 125.0, "far_step": 2.60, "far_cap": 7400,  "fade_start": 76.0},
	# 3 = Ultra: wider, and the near meadow casts shadows
	{"near_r": 42.0, "near_step": 1.08, "near_cap": 5600, "far_r": 155.0, "far_step": 2.65, "far_cap": 10800, "fade_start": 96.0},
]

# With the photo clumps every ring is picture cards, packed closer around the camera.
const CARD_PRESETS := [
	{"near_r": 0.0,  "near_step": 0.0,  "near_cap": 0,    "far_r": 52.0,  "far_step": 2.05, "far_cap": 2200,  "fade_start": 32.0},
	{"near_r": 0.0,  "near_step": 0.0,  "near_cap": 0,    "far_r": 76.0,  "far_step": 1.95, "far_cap": 5000,  "fade_start": 48.0},
	{"near_r": 22.0, "near_step": 1.30, "near_cap": 1200, "far_r": 100.0, "far_step": 1.95, "far_cap": 8600,  "fade_start": 70.0},
	{"near_r": 30.0, "near_step": 1.25, "near_cap": 2400, "far_r": 128.0, "far_step": 1.95, "far_cap": 13800, "fade_start": 90.0},
]
const ATLAS := "res://assets/textures/grass/grass_atlas.png"
const FOLDER := "res://assets/textures/grass/"
## The clump photos as uploaded, on a magenta background; they are cut out when the game runs.
const CLUMPS := ["1798671136891.jpg", "1798671245276.jpg", "1798671302068.jpg"]
const GROUND := FOLDER + "1798671117105.jpg"

static var _atlas_cache: Texture2D

var presets: Array = PRESETS

const REBUILD_MOVE_M := 16.0

var body: CelestialBody
var _shader: Shader
var _near_tuft_mesh: ArrayMesh
var _far_tuft_mesh: ArrayMesh
var _near_mmi: MultiMeshInstance3D
var _far_mmi: MultiMeshInstance3D
var _near_mat: ShaderMaterial
var _far_mat: ShaderMaterial

var _applied_quality: int = -1
var _active: bool = false
var _last_anchor_dir: Vector3 = Vector3.ZERO
var _last_visible_near: int = 0
var _last_visible_far: int = 0
var _cells: Dictionary = {} # Vector3i(gx, gy, face/ring) -> [transform point, basis, colour, custom] or []
var last_rebuild_ms: float = 0.0


func setup(celestial_body: CelestialBody) -> void:
	body = celestial_body
	name = "PlanetGrass"
	_shader = load("res://assets/shaders/planet_grass.gdshader") as Shader
	# Dual-LOD tuft meshes (KSP LandClassScatter style): rich 7-blade clumps near camera,
	# lightweight 3-blade clumps (half the triangles, zero shadows) in the outer ring
	_near_tuft_mesh = _build_near_tuft_mesh()
	_far_tuft_mesh = _build_far_tuft_mesh()

	_near_mat = ShaderMaterial.new()
	_near_mat.shader = _shader
	_far_mat = ShaderMaterial.new()
	_far_mat.shader = _shader

	var atlas := clump_atlas()
	if atlas != null:
		presets = CARD_PRESETS
		# the same photo clumps near and far, so the meadow reads as one layer
		_far_tuft_mesh = _build_card_mesh()
		_near_tuft_mesh = _far_tuft_mesh
		for mat: ShaderMaterial in [_near_mat, _far_mat]:
			mat.shader = load("res://assets/shaders/grass_card.gdshader")
			mat.set_shader_parameter("atlas", atlas)

	_near_mmi = _make_ring("GrassNearShadow", _near_tuft_mesh, _near_mat, true)
	_far_mmi = _make_ring("GrassFarNoShadow", _far_tuft_mesh, _far_mat, false)
	add_child(_near_mmi)
	add_child(_far_mmi)

	_apply_quality_preset(_get_quality_index())


func _make_ring(node_name: String, mesh: ArrayMesh, mat: ShaderMaterial, cast_shadows: bool) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = 0
	mm.visible_instance_count = 0
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 180.0
	mmi.visible = false
	return mmi


func _get_quality_index() -> int:
	if Engine.is_editor_hint():
		return 2
	var tree := Engine.get_main_loop() as SceneTree
	var gs := tree.root.get_node_or_null("GameState") if tree != null else null
	if gs != null:
		return clampi(int(gs.quality_preset_index), 0, 3)
	return 2


func _apply_quality_preset(qidx: int) -> void:
	_applied_quality = qidx
	var cfg: Dictionary = presets[qidx]
	var near_r: float = cfg["near_r"]
	var far_r: float = cfg["far_r"]
	var fade_start: float = cfg["fade_start"]

	_near_mmi.multimesh.instance_count = int(cfg["near_cap"])
	_near_mmi.multimesh.visible_instance_count = 0
	_near_mat.set_shader_parameter("fade_start", maxf(near_r - 12.0, 12.0))
	_near_mat.set_shader_parameter("fade_end", maxf(near_r + 3.0, 16.0))
	_near_mat.set_shader_parameter("inner_cutoff", 0.0)

	_far_mmi.multimesh.instance_count = int(cfg["far_cap"])
	_far_mmi.multimesh.visible_instance_count = 0
	_far_mat.set_shader_parameter("fade_start", fade_start)
	_far_mat.set_shader_parameter("fade_end", far_r)
	_far_mat.set_shader_parameter("inner_cutoff", near_r if near_r > 1.0 else 0.0)
	_far_mat.set_shader_parameter("inner_blend", 8.0)

	_near_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if qidx >= 3 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cells.clear()
	# Force fresh scatter on next near-ground frame
	_last_anchor_dir = Vector3.ZERO


func update_lighting(sun_dir_world: Vector3, planet_center_world: Vector3) -> void:
	if _near_mat != null:
		_near_mat.set_shader_parameter("sun_dir", sun_dir_world)
		_near_mat.set_shader_parameter("planet_center", planet_center_world)
	if _far_mat != null:
		_far_mat.set_shader_parameter("sun_dir", sun_dir_world)
		_far_mat.set_shader_parameter("planet_center", planet_center_world)


func get_active_instance_count() -> int:
	if not _active:
		return 0
	return _last_visible_near + _last_visible_far


func _process(_delta: float) -> void:
	if body == null or not is_visible_in_tree():
		return
	var parent_node := get_parent() as Node3D
	if parent_node == null or not parent_node.visible:
		_set_inactive()
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		_set_inactive()
		return

	var qidx := _get_quality_index()
	if qidx != _applied_quality:
		_apply_quality_preset(qidx)

	var cfg: Dictionary = presets[_applied_quality]
	var max_r: float = float(cfg["far_r"])

	# Camera position in parent PlanetRenderer space (centered on planet center)
	var eye_planet := parent_node.to_local(cam.global_position)
	var eye_len := eye_planet.length()
	if eye_len < 10.0:
		_set_inactive()
		return
	var cam_u := eye_planet / eye_len
	# Quick radial altitude reject before any terrain evaluation
	var quick_alt := eye_len - (body.radius + body.terrain_amp * 2.2)
	if quick_alt > max_r + 60.0:
		_set_inactive()
		return

	var ground_r := body.get_surface_radius(cam_u)
	var cam_agl := eye_len - ground_r
	if cam_agl > max_r + 45.0:
		_set_inactive()
		return

	# Check whether camera moved enough along surface to rebuild lattice window
	var move_angle := REBUILD_MOVE_M / maxf(body.radius, 500.0)
	if (not _active) or _last_anchor_dir == Vector3.ZERO or _last_anchor_dir.angle_to(cam_u) > move_angle:
		_rebuild_around(cam_u, cfg)


func _set_inactive() -> void:
	if not _active:
		return
	_active = false
	_last_visible_near = 0
	_last_visible_far = 0
	_near_mmi.visible = false
	_far_mmi.visible = false
	_near_mmi.multimesh.visible_instance_count = 0
	_far_mmi.multimesh.visible_instance_count = 0


func _rebuild_around(cam_u: Vector3, cfg: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	if _cells.size() > 60000:
		_cells.clear()
	_last_anchor_dir = cam_u
	# Anchor PlanetGrass at the camera's surface point so all blade positions stay within +-170m
	var anchor_pos := cam_u * body.get_surface_radius(cam_u)
	position = anchor_pos

	var face := _dominant_face(cam_u)
	var f: Array = FACES[face]
	var f_n: Vector3 = f[0]
	var f_x: Vector3 = f[1]
	var f_y: Vector3 = f[2]

	# Project camera normal onto cube face (-1..1)
	var denom := maxf(cam_u.dot(f_n), 0.15)
	var c_fx := cam_u.dot(f_x) / denom
	var c_fy := cam_u.dot(f_y) / denom

	var near_r: float = cfg["near_r"]
	var far_r: float = cfg["far_r"]

	_last_visible_near = 0
	if near_r > 1.0 and int(cfg["near_cap"]) > 0:
		_last_visible_near = _populate_ring(
			_near_mmi.multimesh, anchor_pos, face, f_n, f_x, f_y, c_fx, c_fy,
			0.0, near_r + 2.5, float(cfg["near_step"]), int(cfg["near_cap"]), 131
		)
	else:
		_near_mmi.multimesh.visible_instance_count = 0

	var far_min_r: float = maxf(near_r - 7.5, 0.0) if near_r > 1.0 else 0.0
	_last_visible_far = _populate_ring(
		_far_mmi.multimesh, anchor_pos, face, f_n, f_x, f_y, c_fx, c_fy,
		far_min_r, far_r, float(cfg["far_step"]), int(cfg["far_cap"]), 977
	)

	_active = true
	_near_mmi.visible = _last_visible_near > 0
	_far_mmi.visible = _last_visible_far > 0
	last_rebuild_ms = float(Time.get_ticks_usec() - t0) * 0.001


func _populate_ring(
	mm: MultiMesh,
	anchor_pos: Vector3,
	face: int,
	f_n: Vector3,
	f_x: Vector3,
	f_y: Vector3,
	c_fx: float,
	c_fy: float,
	min_r_m: float,
	max_r_m: float,
	step_m: float,
	cap: int,
	salt: int
) -> int:
	if cap <= 0 or step_m <= 0.1:
		mm.visible_instance_count = 0
		return 0

	# Scale cube-face coordinate step by local Jacobian so spacing stays uniform in metres
	var anchor_r := anchor_pos.length()
	var base_len := (f_n + f_x * c_fx + f_y * c_fy).length()
	var step_f := (step_m * base_len) / maxf(anchor_r, 500.0)
	var min_r2 := min_r_m * min_r_m
	var max_r2 := max_r_m * max_r_m

	var gx0 := int(floor(c_fx / step_f))
	var gy0 := int(floor(c_fy / step_f))
	var half_cells := int(ceil(max_r_m / step_m)) + 2

	var eps_f := 1.6 / maxf(body.radius, 500.0)
	var seed_mix := body.noise_seed * 313 + face * 1009 + salt
	var count := 0

	for dy in range(-half_cells, half_cells + 1):
		if count >= cap:
			break
		var gy := gy0 + dy
		for dx in range(-half_cells, half_cells + 1):
			var gx := gx0 + dx
			# Fast 2D integer hash (deterministic per world lattice cell -> zero grass swimming!)
			var h0 := _cell_hash(gx, gy, seed_mix)
			var jx := float(h0 & 0xFF) / 255.0 - 0.5
			var jy := float((h0 >> 8) & 0xFF) / 255.0 - 0.5
			var fx := (float(gx) + 0.5 + jx * 0.88) * step_f
			var fy := (float(gy) + 0.5 + jy * 0.88) * step_f

			var u := (f_n + f_x * fx + f_y * fy).normalized()
			var approx_rel := u * anchor_r - anchor_pos
			var approx_d2 := approx_rel.length_squared()
			if approx_d2 > max_r2 or approx_d2 < min_r2:
				continue

			var key := Vector3i(gx, gy, face * 2 + (0 if salt == 131 else 1))
			var cell = _cells.get(key)
			if cell == null:
				cell = _grow_cell(u, h0, gx, gy, seed_mix, fx, fy, eps_f, f_n, f_x, f_y)
				_cells[key] = cell
			if cell.is_empty():
				continue
			mm.set_instance_transform(count, Transform3D(cell[1], cell[0] - anchor_pos))
			mm.set_instance_color(count, cell[2])
			mm.set_instance_custom_data(count, cell[3])
			count += 1
			if count >= cap:
				break

	mm.visible_instance_count = count
	return count


## One lattice cell: empty if nothing grows there, else [point, basis, colour, custom data].
func _grow_cell(u: Vector3, h0: int, gx: int, gy: int, seed_mix: int, fx: float, fy: float, eps_f: float,
		f_n: Vector3, f_x: Vector3, f_y: Vector3) -> Array:
	# Exact shared terrain height function (visual == collision == grass!)
	var h := body.get_terrain_height(u)
	# Quick biome/space-center/ocean reject BEFORE slope finite differences
	var pre := body.get_grass_sample(u, h, 0.0)
	if pre.w <= 0.02:
		return []

	# Cheap 2-tap slope check along cube-face axes
	var u1 := (f_n + f_x * (fx + eps_f) + f_y * fy).normalized()
	var u2 := (f_n + f_x * fx + f_y * (fy + eps_f)).normalized()
	var p0 := u * (body.radius + h)
	var p1 := u1 * (body.radius + body.get_terrain_height(u1))
	var p2 := u2 * (body.radius + body.get_terrain_height(u2))
	var nrm := (p1 - p0).cross(p2 - p0).normalized()
	if nrm.dot(u) < 0.0:
		nrm = -nrm
	var slope := 1.0 - clampf(nrm.dot(u), 0.0, 1.0)

	var sample := body.get_grass_sample(u, h, slope)
	if sample.w <= 0.02:
		return []

	# Stochastic density filter: sparse edges thin out organically
	var h1 := _cell_hash(gx * 3 + 17, gy * 5 - 11, seed_mix + 4099)
	var dens_roll := float(h1 & 0xFFFF) / 65535.0
	if dens_roll > sample.w:
		return []

	# Natural meadow patchiness: modulate height & subtle dry/lush hue via low-freq noise
	var patch_n := body._noise.get_noise_3d(u.x * 68.0, u.y * 68.0, u.z * 68.0) if body._noise != null else 0.0
	var meadow_vigour := clampf(0.82 + patch_n * 0.9, 0.5, 1.45)
	var bright := smoothstep(0.08, 0.34, body._noise.get_noise_3d(u.x * 190.0 + 3.0, u.y * 190.0, u.z * 190.0)) if body._noise != null else 0.0
	# Grounded position relative to PlanetGrass anchor (rooted 4 cm below surface)
	var rel_pos := p0 - u * 0.04
	var yaw := float((h0 >> 16) & 0xFF) * (TAU / 256.0)
	var scale_w := (0.85 + float((h1 >> 16) & 0x3F) * (0.55 / 63.0)) * lerpf(0.85, 1.15, clampf(meadow_vigour, 0.0, 1.0))
	var scale_h := (0.76 + float((h1 >> 22) & 0x3F) * (0.58 / 63.0)) * meadow_vigour

	# Tilt tuft gently toward terrain normal while staying mostly upright
	var up_dir := u.lerp(nrm, 0.45).normalized()
	var right := up_dir.cross(f_x if absf(up_dir.dot(f_x)) < 0.9 else f_y).normalized()
	var fwd := right.cross(up_dir).normalized()
	var basis := Basis(right, up_dir, fwd).rotated(up_dir, yaw).scaled(Vector3(scale_w, 1.0, scale_w))

	# Slight natural warm/olive micro-variation across meadow patches
	var shade := 0.86 + float((h0 >> 24) & 0x3F) * (0.28 / 63.0)
	var warm_t := clampf(-patch_n * 0.55, 0.0, 0.32)
	var cr := lerpf(sample.x, sample.x * 1.24, warm_t) * shade
	var cg := lerpf(sample.y, sample.y * 1.08, warm_t) * shade
	var cb := lerpf(sample.z, sample.z * 0.82, warm_t) * shade
	var tint := Color(clampf(cr, 0.0, 1.0), clampf(cg, 0.0, 1.0), clampf(cb, 0.0, 1.0), 1.0)
	# Custom data: r = density fade threshold, g = wind phase, b = blade height mult
	var fade_key := float((h1 >> 8) & 0xFF) / 255.0
	var wind_phase := float(h0 & 0xFF) / 255.0
	return [rel_pos, basis, tint, Color(fade_key, wind_phase, scale_h, bright)]


static func _dominant_face(u: Vector3) -> int:
	var ax := absf(u.x)
	var ay := absf(u.y)
	var az := absf(u.z)
	if ay >= ax and ay >= az:
		return 0 if u.y >= 0.0 else 1
	if ax >= ay and ax >= az:
		return 2 if u.x >= 0.0 else 3
	return 5 if u.z >= 0.0 else 4


static func _cell_hash(x: int, y: int, s: int) -> int:
	var h: int = (x * 374761393 + y * 668265263 + s * 1442695041) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return h ^ (h >> 16)


## A texture from a picture file with mipmaps made here, so a freshly added file needs no import settings.
static func picture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	var img: Image = (load(path) as Texture2D).get_image()
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	if img.get_width() > 2048 or (img.get_width() > 1024 and img.get_width() == img.get_height()):
		img.clear_mipmaps()
		img.resize(1024, 1024, Image.INTERPOLATE_LANCZOS) # sharp enough underfoot, a quarter of the memory
	if not img.has_mipmaps():
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## The three clumps side by side on a clear background: the ready-made atlas if there is one,
## otherwise cut from the magenta photos once per run.
static func clump_atlas() -> Texture2D:
	if _atlas_cache != null:
		return _atlas_cache
	if ResourceLoader.exists(ATLAS):
		_atlas_cache = picture(ATLAS)
		return _atlas_cache
	var atlas := Image.create(2048, 768, false, Image.FORMAT_RGBA8)
	atlas.fill(Color8(70, 95, 30, 0))
	for k in CLUMPS.size():
		if not ResourceLoader.exists(FOLDER + CLUMPS[k]):
			return null
		var cut := _cut_from_magenta((load(FOLDER + CLUMPS[k]) as Texture2D).get_image())
		atlas.blit_rect(cut, Rect2i(0, 0, 676, 760), Vector2i(k * 682 + 3, 8))
	atlas.generate_mipmaps()
	_atlas_cache = ImageTexture.create_from_image(atlas)
	return _atlas_cache


static func _cut_from_magenta(img: Image) -> Image:
	const N := 768
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(N, N, Image.INTERPOLATE_LANCZOS)
	var data := img.get_data()
	var x0 := N
	var x1 := 0
	var y0 := N
	var y1 := 0
	for i in N * N:
		var at := i * 4
		var r := data[at]
		var gr := data[at + 1]
		var b := data[at + 2]
		var pink := maxi(mini(r, b) - gr, 0) # how much magenta is in the pixel
		var alpha := clampi((190 - pink) * 255 / 180, 0, 255)
		if alpha > 127:
			# take the pink out of the blade edges
			data[at] = mini(r - pink, gr * 106 / 100)
			data[at + 1] = gr
			data[at + 2] = mini(b - pink, gr * 3 / 4)
			var x := i % N
			var y := i / N
			x0 = mini(x0, x)
			x1 = maxi(x1, x)
			y0 = mini(y0, y)
			y1 = maxi(y1, y)
		else:
			# grass colour under the clear parts, so distant blades get no pink fringe
			data[at] = 70
			data[at + 1] = 95
			data[at + 2] = 30
		data[at + 3] = alpha
	var out := Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, data)
	out = out.get_region(Rect2i(x0, y0, maxi(x1 - x0 + 1, 1), maxi(y1 - y0 - 1, 1)))
	out.resize(676, 760, Image.INTERPOLATE_LANCZOS)
	return out


## Three crossed upright cards, 3 m wide and 1.35 m tall.
static func _build_card_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	for k in 3:
		var side := Vector3(cos(k * PI / 3.0), 0.0, sin(k * PI / 3.0)) * 1.5
		var base := verts.size()
		for c in [[-1.0, 0.0], [1.0, 0.0], [-1.0, 1.0], [1.0, 1.0]]:
			verts.append(side * c[0] + Vector3.UP * (1.35 * c[1]))
			norms.append(Vector3.UP)
			uvs.append(Vector2(c[0] * 0.5 + 0.5, 1.0 - c[1]))
		index.append_array([base, base + 2, base + 1, base + 1, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Near-ring clump: many thin blades of mixed height, so neighbouring clumps close into one meadow.
static func _build_near_tuft_mesh() -> ArrayMesh:
	return _build_blades_mesh(_clump(24, 0.85, 0.65, 1.55, 0.036, 0.60))


## Far-ring clump: fewer, wider blades that read the same from a distance.
static func _build_far_tuft_mesh() -> ArrayMesh:
	return _build_blades_mesh(_clump(10, 1.35, 0.70, 1.35, 0.100, 0.50))


static func _clump(count: int, radius: float, low: float, high: float, half_w: float, curve: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 + count
	var out := []
	for i in count:
		var a := float(i) * 2.39996 # golden angle: even spread without rows
		var r := radius * sqrt((float(i) + 0.5) / count)
		# [offset_x, offset_z, yaw_deg, height_m, half_width_m, curve_m]
		out.append([cos(a) * r, sin(a) * r, rng.randf() * 360.0, rng.randf_range(low, high),
				half_w * rng.randf_range(0.75, 1.25), curve * rng.randf_range(0.4, 1.3)])
	return out


static func _build_blades_mesh(blades: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	for b_idx in blades.size():
		var b: Array = blades[b_idx]
		var ox: float = b[0]
		var oz: float = b[1]
		var yaw := deg_to_rad(float(b[2]))
		var bh: float = b[3]
		var hw: float = b[4]
		var curve: float = b[5]

		var rx := cos(yaw)
		var rz := sin(yaw)
		var fx := -rz
		var fz := rx
		var bx_id := float(b_idx) / float(blades.size())

		var base_v := verts.size()
		# 2 curved segments + pointed tip (3 tris/blade)
		var rings := [
			[0.00, 1.00, 0.00],
			[0.52, 0.64, 0.36],
		]
		for rg in rings:
			var t: float = rg[0]
			var w: float = hw * float(rg[1])
			var c: float = curve * float(rg[2])
			var py := bh * t
			var cx := ox + fx * c
			var cz := oz + fz * c
			var n_l := Vector3(fx * 0.18 - rx * 0.14, 0.97, fz * 0.18 - rz * 0.14).normalized()
			var n_r := Vector3(fx * 0.18 + rx * 0.14, 0.97, fz * 0.18 + rz * 0.14).normalized()
			verts.append(Vector3(cx - rx * w, py, cz - rz * w))
			norms.append(n_l)
			uvs.append(Vector2(bx_id, t))
			verts.append(Vector3(cx + rx * w, py, cz + rz * w))
			norms.append(n_r)
			uvs.append(Vector2(bx_id + 0.1, t))

		verts.append(Vector3(ox + fx * curve, bh, oz + fz * curve))
		norms.append(Vector3(fx * 0.15, 0.99, fz * 0.15).normalized())
		uvs.append(Vector2(bx_id + 0.05, 1.0))

		indices.append_array([
			base_v + 0, base_v + 1, base_v + 2,
			base_v + 1, base_v + 3, base_v + 2,
			base_v + 2, base_v + 3, base_v + 4,
		])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
