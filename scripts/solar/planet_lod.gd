class_name PlanetLOD
extends Node3D
# KSP-style terrain: a cube-sphere quadtree. Chunks split as the camera comes close and merge
# again as it leaves. Only a couple are built per frame, so a slow PC never stalls.

const CELLS := 24             # quads along one chunk edge
const ROOT_CELLS := 48        # the six whole faces seen from space: as fine as the first split
const SPLIT := 2.2            # split while the camera is closer than chunk size x this
const MIN_CHUNK := 170.0      # metres: the finest chunk (about 10 m per quad)
const BUILDS_PER_FRAME := 1
const FACES := [
	[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
	[Vector3.RIGHT, Vector3.FORWARD, Vector3.UP], [Vector3.LEFT, Vector3.BACK, Vector3.UP],
	[Vector3.FORWARD, Vector3.LEFT, Vector3.UP], [Vector3.BACK, Vector3.RIGHT, Vector3.UP],
]

class Chunk:
	var face: int
	var from: Vector2      # corner on the cube face, -1..1
	var span: float
	var dir: Vector3       # unit direction of the middle
	var size: float        # edge length in metres
	var node: MeshInstance3D
	var children: Array = []

var body: CelestialBody
var material: Material
var _roots: Array = []
var _budget := 0
var _pending_builds := 0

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


func setup(celestial_body: CelestialBody, mat: Material) -> void:
	body = celestial_body
	material = mat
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
	_budget = BUILDS_PER_FRAME
	var eye := to_local(cam.global_position)
	for chunk in _roots:
		_update(chunk, eye)


func _update(c: Chunk, eye: Vector3) -> void:
	var near := eye.distance_to(c.dir * body.radius) - c.size * 0.5
	var wants := c.size > MIN_CHUNK and near < c.size * (SPLIT - 0.5)
	if wants and c.children.is_empty():
		var half := c.span * 0.5
		for k in 4:
			c.children.append(_chunk(c.face, c.from + Vector2(k % 2, k / 2) * half, half))
	if c.children.is_empty():
		return
	if not wants and near > c.size * SPLIT:
		_free_children(c)
		c.node.visible = true
		return
	var ready := true
	for child in c.children:
		if child.node == null:
			if _budget > 0:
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
		_update(child, eye)


func _free_children(c: Chunk) -> void:
	for child in c.children:
		_free_children(child)
		if child.node != null:
			child.node.queue_free()
	c.children.clear()


func _direction(face: int, x: float, y: float) -> Vector3:
	var f: Array = FACES[face]
	return (f[0] + f[1] * x + f[2] * y).normalized()


func _chunk(face: int, from: Vector2, span: float) -> Chunk:
	var c := Chunk.new()
	c.face = face
	c.from = from
	c.span = span
	c.dir = _direction(face, from.x + span * 0.5, from.y + span * 0.5)
	c.size = body.radius * span * 0.8
	return c


func _build(c: Chunk) -> void:
	var t0 := Time.get_ticks_usec()
	# one extra ring of samples, so the light matches across chunk borders
	var cells := ROOT_CELLS if c.span >= 2.0 else CELLS
	var n := cells + 3
	var step := c.span / cells
	var centre := c.dir * body.radius
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	pos.resize(n * n)
	col.resize(n * n)
	for j in n:
		for i in n:
			var u := _direction(c.face, c.from.x + (i - 1) * step, c.from.y + (j - 1) * step)
			var h := body.get_terrain_height(u)
			pos[j * n + i] = u * (body.radius + h) - centre # kept small for precision
			col[j * n + i] = body.get_surface_color(u, h)
			# the flat ground of the launch site is land, although it sits at sea level
			var site := body.id == "terra" and u.dot(CelestialBody.LAUNCHPAD_NORMAL) > 0.99975
			col[j * n + i].a = 0.0 if body.has_ocean and h <= 0.6 and not site else 1.0

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var index := PackedInt32Array()
	var side := cells + 1
	for j in side:
		for i in side:
			var at := (j + 1) * n + i + 1
			var normal := (pos[at + 1] - pos[at - 1]).cross(pos[at + n] - pos[at - n]).normalized()
			if normal.dot(pos[at] + centre) < 0.0:
				normal = -normal
			verts.append(pos[at])
			norms.append(normal)
			cols.append(col[at])
	for j in cells:
		for i in cells:
			var a := j * side + i
			_triangle(index, verts, centre, a, a + 1, a + side)
			_triangle(index, verts, centre, a + 1, a + side + 1, a + side)
	# skirts hang from the four edges and hide the cracks between different detail levels
	var drop := c.size * 0.03
	for edge in [[0, 1], [side * cells, 1], [0, side], [cells, side]]:
		var base := verts.size()
		for k in side:
			var top: int = edge[0] + edge[1] * k
			verts.append(verts[top] - (verts[top] + centre).normalized() * drop) # straight down
			norms.append(norms[top])
			cols.append(cols[top])
		for k in cells:
			var a: int = edge[0] + edge[1] * k
			var b: int = edge[0] + edge[1] * (k + 1)
			index.append_array([a, b, base + k, b, base + k + 1, base + k])
			index.append_array([a, base + k, b, b, base + k, base + k + 1])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	c.node = MeshInstance3D.new()
	c.node.mesh = mesh
	c.node.material_override = material
	c.node.position = centre
	c.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(c.node)
	var dt_ms := float(Time.get_ticks_usec() - t0) * 0.001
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


# Godot draws clockwise triangles as the front, so turn each one to face away from the planet
func _triangle(index: PackedInt32Array, verts: PackedVector3Array, centre: Vector3, a: int, b: int, c: int) -> void:
	if (verts[b] - verts[a]).cross(verts[c] - verts[a]).dot(verts[a] + centre) > 0.0:
		index.append_array([a, c, b])
	else:
		index.append_array([a, b, c])
