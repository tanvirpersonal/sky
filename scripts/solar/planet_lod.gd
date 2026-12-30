class_name PlanetLOD
extends Node3D
# KSP PQS-style terrain: a 6-face cube-sphere quadtree with cached index buffers (PQSCache),
# horizon-occlusion split culling, and quality-preset subdivision budgets.
# Chunks split as the camera comes close and merge as it leaves; only a small budget builds per frame.

const MAX_BUILDS_PER_FRAME := 3
const BUILD_BUDGET_MS := 12.0
const FACES := [
	[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
	[Vector3.RIGHT, Vector3.FORWARD, Vector3.UP], [Vector3.LEFT, Vector3.BACK, Vector3.UP],
	[Vector3.FORWARD, Vector3.LEFT, Vector3.UP], [Vector3.BACK, Vector3.RIGHT, Vector3.UP],
]

# KSP settings.cfg-style quality-preset terrain budgets (0=Low, 1=Medium, 2=High, 3=Ultra)
const QUALITY_PRESETS := [
	{"cells": 16, "root_cells": 28, "split": 1.55, "min_chunk": 320.0}, # Low
	{"cells": 20, "root_cells": 32, "split": 1.70, "min_chunk": 240.0}, # Medium
	{"cells": 20, "root_cells": 36, "split": 1.82, "min_chunk": 195.0}, # High
	{"cells": 24, "root_cells": 40, "split": 1.92, "min_chunk": 170.0}, # Ultra
]

# Static PQSCache: identical grid + skirt index buffer reused across every chunk of the same resolution
static var _index_cache: Dictionary = {} # key: "%d_%d" % [cells, 1 if flip else 0] -> PackedInt32Array
static var _face_flip: Array[bool] = []

class Chunk:
	var face: int
	var from: Vector2      # corner on the cube face, -1..1
	var span: float
	var dir: Vector3       # unit direction of the middle
	var mid_r: float       # exact surface radius at chunk middle (elevation-aware LOD!)
	var size: float        # edge length in metres
	var ang_rad: float     # angular half-extent (radians) for horizon-occlusion culling
	var node: MeshInstance3D
	var children: Array = []

var body: CelestialBody
var material: Material
var _roots: Array = []
var _budget := 0
var _frame_build_ms := 0.0
var _applied_quality: int = -1
var _cells: int = 24
var _root_cells: int = 40
var _split: float = 1.92
var _min_chunk: float = 170.0

# Lightweight build-time telemetry for performance baselines & profiling
var build_count: int = 0
var build_total_ms: float = 0.0
var build_last_ms: float = 0.0
var build_max_ms: float = 0.0
var root_build_count: int = 0
var root_build_total_ms: float = 0.0
var split_build_count: int = 0
var split_build_total_ms: float = 0.0
var split_build_max_ms: float = 0.0


func reset_stats() -> void:
	build_count = 0
	build_total_ms = 0.0
	build_last_ms = 0.0
	build_max_ms = 0.0
	root_build_count = 0
	root_build_total_ms = 0.0
	split_build_count = 0
	split_build_total_ms = 0.0
	split_build_max_ms = 0.0


func get_stats() -> Dictionary:
	var counts := [0, 0, 0] # [visible_chunks, total_chunks, pending_nodes]
	for chunk in _roots:
		_collect_stats(chunk, counts)
	return {
		"build_count": build_count,
		"avg_build_ms": build_total_ms / float(maxi(build_count, 1)),
		"max_build_ms": build_max_ms,
		"last_build_ms": build_last_ms,
		"root_builds": root_build_count,
		"root_avg_ms": root_build_total_ms / float(maxi(root_build_count, 1)),
		"split_builds": split_build_count,
		"split_avg_ms": split_build_total_ms / float(maxi(split_build_count, 1)),
		"split_max_ms": split_build_max_ms,
		"visible_chunks": counts[0],
		"total_chunks": counts[1],
		"pending_chunks": counts[2],
	}


func _collect_stats(c: Chunk, counts: Array) -> void:
	counts[1] += 1
	if c.node == null:
		counts[2] += 1
	elif c.node.visible:
		counts[0] += 1
	for child in c.children:
		_collect_stats(child, counts)


func _get_quality_index() -> int:
	if Engine.is_editor_hint():
		return 2
	var tree := Engine.get_main_loop() as SceneTree
	var gs := tree.root.get_node_or_null("GameState") if tree != null else null
	if gs != null:
		return clampi(int(gs.quality_preset_index), 0, 3)
	return 2


func _apply_quality(qidx: int) -> void:
	_applied_quality = qidx
	var cfg: Dictionary = QUALITY_PRESETS[qidx]
	_cells = int(cfg["cells"])
	_root_cells = int(cfg["root_cells"])
	_split = float(cfg["split"])
	_min_chunk = float(cfg["min_chunk"])


static func _ensure_face_winding() -> void:
	if not _face_flip.is_empty():
		return
	for f_idx in 6:
		var f: Array = FACES[f_idx]
		var fn: Vector3 = f[0]
		var fx: Vector3 = f[1]
		var fy: Vector3 = f[2]
		# Match original _triangle winding: flip when (b-a)x(c-a) points outward (> 0)
		# Along +x (b-a ~ fx) and +y (c-a ~ fy): fx.cross(fy).dot(fn) > 0 => flip = true
		_face_flip.append(fx.cross(fy).dot(fn) > 0.0)


static func _get_cached_indices(cells: int, flip: bool) -> PackedInt32Array:
	var key := "%d_%d" % [cells, 1 if flip else 0]
	if _index_cache.has(key):
		return _index_cache[key]

	var side := cells + 1
	var grid_tris := cells * cells * 2
	var skirt_tris := 4 * cells * 2 # 4 edges, clean SINGLE-SIDED outward-facing skirts (zero z-fighting!)
	var index := PackedInt32Array()
	index.resize((grid_tris + skirt_tris) * 3)
	var w := 0

	for j in cells:
		for i in cells:
			var a := j * side + i
			var b := a + 1
			var c := a + side
			var d := a + side + 1
			if flip:
				index[w] = a; index[w + 1] = c; index[w + 2] = b; w += 3
				index[w] = b; index[w + 1] = c; index[w + 2] = d; w += 3
			else:
				index[w] = a; index[w + 1] = b; index[w + 2] = c; w += 3
				index[w] = b; index[w + 1] = d; index[w + 2] = c; w += 3

	# Outward-facing single-sided skirts (Godot CW front-face => (v1-v0)x(v2-v0) must point INWARD):
	# Edge order: [top (j=0, outward=-fy), bottom (j=cells, outward=+fy), left (i=0, outward=-fx), right (i=cells, outward=+fx)]
	# For flip=false (fx x fy = -fn): top/right need CW flip (true), bottom/left keep order (false); inverted when flip=true.
	var edge_defs := [
		[0, 1, true],
		[side * cells, 1, false],
		[0, side, false],
		[cells, side, true],
	]
	var base := side * side
	for edge in edge_defs:
		var e0: int = edge[0]
		var e1: int = edge[1]
		var outward_flip: bool = bool(edge[2]) != flip
		for k in cells:
			var a: int = e0 + e1 * k
			var b: int = e0 + e1 * (k + 1)
			var bk := base + k
			var bk1 := base + k + 1
			if outward_flip:
				index[w] = a; index[w + 1] = bk; index[w + 2] = b; w += 3
				index[w] = b; index[w + 1] = bk; index[w + 2] = bk1; w += 3
			else:
				index[w] = a; index[w + 1] = b; index[w + 2] = bk; w += 3
				index[w] = b; index[w + 1] = bk1; index[w + 2] = bk; w += 3
		base += side

	_index_cache[key] = index
	return index


func setup(celestial_body: CelestialBody, mat: Material) -> void:
	_ensure_face_winding()
	body = celestial_body
	material = mat
	_apply_quality(_get_quality_index())
	for f in 6:
		var chunk := _chunk(f, Vector2(-1, -1), 2.0)
		_build(chunk)
		_roots.append(chunk)


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var qidx := _get_quality_index()
	if qidx != _applied_quality:
		_apply_quality(qidx)

	var eye := to_local(cam.global_position)
	var eye_len := eye.length()
	# KSP ScaledSpace-style fast exit: faraway non-dominant planets keep their 6 root faces intact
	if eye_len > body.radius * 6.5:
		var any_children := false
		for r in _roots:
			if not r.children.is_empty():
				any_children = true
				break
		if not any_children:
			return

	_budget = MAX_BUILDS_PER_FRAME
	_frame_build_ms = 0.0
	var eye_u := eye / maxf(eye_len, 1.0)
	# Geometric horizon angle: cos(theta_h) = R / eye_len; chunks past horizon never need subdividing
	var horizon_ang := acos(clampf((body.radius - body.terrain_amp) / maxf(eye_len, body.radius + 1.0), 0.0, 1.0))
	for chunk in _roots:
		_update(chunk, eye, eye_u, horizon_ang)


func _update(c: Chunk, eye: Vector3, eye_u: Vector3, horizon_ang: float) -> void:
	# Elevation-aware chunk distance prevents late popping on tall mountains & crater rims
	var near := eye.distance_to(c.dir * c.mid_r) - c.size * 0.5
	# Conservative horizon-occlusion split guard so horizon chunks never thrash or crack
	var chunk_ang := acos(clampf(c.dir.dot(eye_u), -1.0, 1.0))
	var beyond_horizon := c.span < 2.0 and (chunk_ang - c.ang_rad * 1.24) > (horizon_ang + 0.14)
	var wants := (not beyond_horizon) and c.size > _min_chunk and near < c.size * (_split - 0.50)

	if wants and c.children.is_empty():
		var half := c.span * 0.5
		for k in 4:
			c.children.append(_chunk(c.face, c.from + Vector2(k % 2, k / 2) * half, half))
	if c.children.is_empty():
		return
	# Wider hysteresis (+0.18) prevents split/merge popping oscillation at constant altitude
	if not wants and (beyond_horizon or near > c.size * (_split + 0.18)):
		_free_children(c)
		c.node.visible = true
		return
	var ready := true
	for child in c.children:
		if child.node == null:
			if _budget > 0 and (_frame_build_ms < BUILD_BUDGET_MS or _budget == MAX_BUILDS_PER_FRAME):
				_budget -= 1
				_build(child)
				child.node.visible = false
			else:
				ready = false
	if not ready:
		return # the parent keeps showing until all four are there
	if c.node.visible:
		c.node.visible = false
		for child in c.children:
			child.node.visible = true
	for child in c.children:
		_update(child, eye, eye_u, horizon_ang)


func _free_children(c: Chunk) -> void:
	for child in c.children:
		_free_children(child)
		if child.node != null:
			child.node.queue_free()
	c.children.clear()


func _chunk(face: int, from: Vector2, span: float) -> Chunk:
	var f: Array = FACES[face]
	var fn: Vector3 = f[0]
	var fx: Vector3 = f[1]
	var fy: Vector3 = f[2]
	var cx := from.x + span * 0.5
	var cy := from.y + span * 0.5
	var c := Chunk.new()
	c.face = face
	c.from = from
	c.span = span
	c.dir = (fn + fx * cx + fy * cy).normalized()
	c.mid_r = body.get_surface_radius(c.dir)
	c.size = body.radius * span * 0.8
	# Exact conservative angular radius from chunk center to its farthest corner
	var corner_u := (fn + fx * from.x + fy * from.y).normalized()
	c.ang_rad = maxf(acos(clampf(c.dir.dot(corner_u), -1.0, 1.0)), 0.01)
	return c


func _build(c: Chunk) -> void:
	var t0 := Time.get_ticks_usec()
	# One extra ring of samples around the chunk so vertex normals match seamlessly across borders
	var cells := _root_cells if c.span >= 2.0 else _cells
	var n := cells + 3
	var side := cells + 1
	var step := c.span / float(cells)
	var centre := c.dir * body.radius
	var radius := body.radius
	var is_terra := body.id == "terra"
	var has_ocean := body.has_ocean
	var pad_n := CelestialBody.LAUNCHPAD_NORMAL

	var f: Array = FACES[c.face]
	var fn: Vector3 = f[0]
	var fx: Vector3 = f[1]
	var fy: Vector3 = f[2]
	var from_x := c.from.x
	var from_y := c.from.y

	var pos := PackedVector3Array()
	var col := PackedColorArray()
	pos.resize(n * n)
	col.resize(n * n)

	for j in n:
		var y_base := fn + fy * (from_y + float(j - 1) * step)
		var row_off := j * n
		for i in n:
			var u := (y_base + fx * (from_x + float(i - 1) * step)).normalized()
			var h := body.get_terrain_height(u)
			var idx := row_off + i
			pos[idx] = u * (radius + h) - centre # kept small for float32 precision
			var sc := body.get_surface_color(u, h)
			# Smooth land/sea mask (replaces jagged 1-bit binary vertex cutoff that caused sawtooth shores!)
			if has_ocean:
				var site_w := smoothstep(0.99968, 0.99980, u.dot(pad_n)) if is_terra else 0.0
				var elev_land := smoothstep(-0.15, 1.85, h)
				sc.a = maxf(elev_land, site_w)
			else:
				sc.a = 1.0
			col[idx] = sc

	# Pre-allocate vertex/normal/color/material-weight arrays (grid + 4 edge skirts; zero append reallocations!)
	var grid_verts := side * side
	var total_verts := grid_verts + side * 4
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()  # (grass_w, dirt_w)
	var uv2s := PackedVector2Array() # (sand_w, snow_w); rock_w = 1 - (grass+dirt+sand+snow)
	verts.resize(total_verts)
	norms.resize(total_verts)
	cols.resize(total_verts)
	uvs.resize(total_verts)
	uv2s.resize(total_verts)

	var v_idx := 0
	for j in side:
		var y_base_v := fn + fy * (from_y + float(j) * step)
		var row_at := (j + 1) * n + 1
		for i in side:
			var at := row_at + i
			var p_at := pos[at]
			var normal := (pos[at + 1] - pos[at - 1]).cross(pos[at + n] - pos[at - n]).normalized()
			if normal.dot(p_at + centre) < 0.0:
				normal = -normal
			var u_v := (y_base_v + fx * (from_x + float(i) * step)).normalized()
			var h_v := (p_at + centre).length() - radius
			var mw := body.get_surface_material_weights(u_v, h_v)
			verts[v_idx] = p_at
			norms[v_idx] = normal
			cols[v_idx] = col[at]
			uvs[v_idx] = Vector2(mw.r, mw.g)
			uv2s[v_idx] = Vector2(mw.b, mw.a)
			v_idx += 1

	# Compact single-sided edge skirts hide T-junction cracks without 500m hanging flaps or z-fighting
	var drop := clampf(c.size * 0.016, 2.0, 110.0)
	var edge_defs := [[0, 1], [side * cells, 1], [0, side], [cells, side]]
	for edge in edge_defs:
		var e0: int = edge[0]
		var e1: int = edge[1]
		for k in side:
			var top: int = e0 + e1 * k
			var p_top := verts[top]
			verts[v_idx] = p_top - (p_top + centre).normalized() * drop
			norms[v_idx] = norms[top]
			cols[v_idx] = cols[top]
			uvs[v_idx] = uvs[top]
			uv2s[v_idx] = uv2s[top]
			v_idx += 1

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = _get_cached_indices(cells, _face_flip[c.face])

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	c.node = MeshInstance3D.new()
	c.node.mesh = mesh
	c.node.material_override = material
	c.node.position = centre
	c.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(c.node)

	var dt_ms := float(Time.get_ticks_usec() - t0) * 0.001
	_frame_build_ms += dt_ms
	build_count += 1
	build_total_ms += dt_ms
	build_last_ms = dt_ms
	build_max_ms = maxf(build_max_ms, dt_ms)
	if c.span >= 2.0:
		root_build_count += 1
		root_build_total_ms += dt_ms
	else:
		split_build_count += 1
		split_build_total_ms += dt_ms
		split_build_max_ms = maxf(split_build_max_ms, dt_ms)
