extends RefCounted
## The Fourth Gate. Port of Ink's four-space slice and scene choreography.
## Ink Studio (c) 2026 siliconjungle, MIT. See docs/third-party/ink-studio-LICENSE.txt.

const FrameSplats := preload("res://ink_frame_splats.gd")
const PHASES := 64
const AZIMUTHS := 144
const GATE := Vector3(-1.99, 2.19, 0.31)
const STATION := Vector3(2.57, 2.31, 0.34)
const TEAL := Vector3(0.57, 0.95, 0.79)
const PALE := Vector3(0.88, 1.0, 0.87)
const PURPLE := Vector3(0.58, 0.55, 0.93)
const LAVENDER := Vector3(0.76, 0.73, 0.97)
const GOLD := Vector3(1.0, 0.79, 0.47)
const VIEW_DISTANCE := 3.45

var _emit: FrameSplats
var _mesh: ArrayMesh
var _first_vertex: int
var _body := PackedVector4Array()
var _edges: Array
var _cells: Array
var _normals := PackedVector4Array()
var _supports := PackedFloat64Array()
var _ring := PackedVector2Array()
var _vertices := PackedVector3Array()
var _phase := -1


func _init(parent: Node, mesh: ArrayMesh, geometry: Dictionary) -> void:
	_emit = FrameSplats.new(parent, 3100)
	_mesh = mesh
	_first_vertex = int(geometry["spriteFirst"])
	_edges = geometry["edges"]
	_cells = geometry["cells"]
	for p in geometry["vertices"]:
		_body.append(Vector4(p[0], p[1], p[2], p[3]))
	for cell in _cells:
		var n: Array = cell["normal"]
		_normals.append(Vector4(n[0], n[1], n[2], n[3]))
		_supports.append(float(cell["support"]))
	for k in AZIMUTHS + 1:
		var a := TAU * k / AZIMUTHS
		_ring.append(Vector2(cos(a), sin(a)))
	_vertices.resize(AZIMUTHS * (10 + 3 + 1) * 6)


func clear() -> void:
	_emit.clear()


func update(scene_time: float, camera: Camera3D) -> void:
	var phase := posmod(floori(scene_time * 10.0 + 1e-7), PHASES)
	if phase != _phase:
		_phase = phase
		_build_phase(TAU * phase / PHASES)
	_emit.sort_soft(camera)


func _rotate(p: Vector4, turns: Array) -> Vector4:
	for turn in turns:
		var i: int = turn[0]
		var j: int = turn[1]
		var c: float = turn[2]
		var s: float = turn[3]
		var x: float = p[i]
		var y: float = p[j]
		p[i] = c * x - s * y
		p[j] = s * x + c * y
	return p


func _turn(i: int, j: int, angle: float) -> Array:
	return [i, j, cos(angle), sin(angle)]


func _build_phase(angle: float) -> void:
	var turns := [
		_turn(0, 1, 0.18 + 0.18 * sin(2.0 * angle)),
		_turn(0, 3, 0.62 * sin(angle + 0.30)),
		_turn(1, 3, 0.53 + 0.35 * sin(angle - 0.28)),
		_turn(2, 3, -0.27 + 0.26 * cos(2.0 * angle)),
		_turn(0, 2, 0.24 * sin(angle)),
	]
	var offset := 0.76 + 0.865 * cos(angle)
	var rotated := PackedVector4Array()
	var projected := PackedVector3Array()
	for p in _body:
		var q := _rotate(p, turns)
		rotated.append(q)
		projected.append(STATION + Vector3(q.x, q.y, q.z) * (0.91 * VIEW_DISTANCE / (VIEW_DISTANCE - q.w)))
	var planes := PackedVector4Array()
	for i in _normals.size():
		var q := _rotate(_normals[i], turns)
		planes.append(Vector4(q.x, q.y, q.z, q.w * offset - _supports[i]))
	var section := _section(rotated, planes, offset)
	var border := _aperture(planes)
	_update_iris(planes, border)

	_emit.begin()
	for edge in _edges:
		var u := int(edge[0])
		var v := int(edge[1])
		var d := clampf(0.46 + 0.24 * (rotated[u].w + rotated[v].w), 0.0, 1.0)
		_line(projected[u], projected[v], PURPLE.lerp(LAVENDER, d), 0.014 + 0.008 * d, 0.43 + 0.39 * d, 0.31)
	for i in projected.size():
		var d := clampf(0.45 + rotated[i].w * 0.45, 0.0, 1.0)
		_emit.point(projected[i], 0.021 + 0.019 * d, LAVENDER, 0.80 + 0.70 * d)
	var contour := 0.91 * VIEW_DISTANCE / (VIEW_DISTANCE - offset)
	var points: PackedVector3Array = section[0]
	for edge: Vector2i in section[1]:
		_line(STATION + points[edge.x] * contour, STATION + points[edge.y] * contour, TEAL, 0.029, 1.56, 0.23)
	for p in points:
		_emit.point(STATION + p * contour, 0.032, PALE, 1.36)
	for i in border.size():
		var p0 := Vector3(GATE.x + border[i].x, GATE.y + border[i].y, 0.466)
		var j := (i + 1) % border.size()
		var p1 := Vector3(GATE.x + border[j].x, GATE.y + border[j].y, 0.466)
		_line(p0, p1, TEAL, 0.052, 1.32, 0.20)
		_line(p0 + Vector3(0, 0, 0.025), p1 + Vector3(0, 0, 0.025), PALE, 0.020, 1.72, 0.20)
		var mid := p0.lerp(p1, 0.5)
		_line(Vector3(mid.x, 0.218, 1.84), Vector3(mid.x, 0.218, 0.47), TEAL, 0.024, 0.26, 0.28)
	var pilot := Vector2(0.065, -0.19)
	var flight := clampf((angle / TAU - 0.31) / 0.39, 0.0, 1.0)
	var field := -INF
	for n in planes:
		field = maxf(field, n.x * pilot.x + n.y * pilot.y + n.w)
	var alpha := clampf(flight * 12.0, 0.0, 1.0) * clampf((1.0 - flight) * 14.0, 0.0, 1.0) * clampf((-field - 0.16) * 10.0, 0.0, 1.0)
	if alpha > 0.0:
		var p := Vector3(GATE.x + pilot.x, GATE.y + pilot.y, 0.23 + 1.88 * (2.0 * flight - 1.0))
		_emit.point(p, 0.094, GOLD, 1.17 * alpha)
		_emit.point(p + Vector3(0, 0, 0.085), 0.048, Vector3(1, 0.94, 0.77), 1.66 * alpha)
		for j in 10:
			var r := 0.036 + 0.008 * j
			var s := p + Vector3(r * cos(j * 1.9 + angle), r * sin(j * 1.9 + angle), -0.15 - j * 0.095)
			_emit.point(s, 0.036 - 0.002 * j, TEAL.lerp(GOLD, 1.0 - j / 11.0), (1.46 - 0.115 * j) * alpha)
	_emit.finish()


func _line(a: Vector3, b: Vector3, rgb: Vector3, width: float, opacity: float, step: float) -> void:
	var distance := a.distance_to(b)
	if distance < 0.008:
		return
	var count := ceili(distance / step)
	for j in count:
		_emit.streak(a.lerp(b, float(j) / count), a.lerp(b, float(j + 1) / count), width, rgb, opacity)


func _section(body: PackedVector4Array, planes: PackedVector4Array, offset: float) -> Array:
	const EPS := 1.44e-8
	var points := PackedVector3Array()
	var at_vertex := PackedInt32Array()
	var at_edge := PackedInt32Array()
	for v in body:
		at_vertex.append(points.size() if absf(v.w - offset) <= EPS else -1)
		if at_vertex[-1] >= 0:
			points.append(Vector3(v.x, v.y, v.z))
	for edge in _edges:
		var a := int(edge[0])
		var b := int(edge[1])
		var da := body[a].w - offset
		var db := body[b].w - offset
		if at_vertex[a] >= 0 or at_vertex[b] >= 0 or (da < 0.0) == (db < 0.0):
			at_edge.append(-1)
			continue
		at_edge.append(points.size())
		var q := body[a].lerp(body[b], da / (da - db))
		points.append(Vector3(q.x, q.y, q.z))
	var edges := {}
	for i in _cells.size():
		var cell: Dictionary = _cells[i]
		var ids: Array[int] = []
		for v in cell["vertices"]:
			if at_vertex[int(v)] >= 0:
				ids.append(at_vertex[int(v)])
		for e in cell["edges"]:
			if at_edge[int(e)] >= 0:
				ids.append(at_edge[int(e)])
		var n := Vector3(planes[i].x, planes[i].y, planes[i].z)
		if ids.size() < 3 or n.length() <= 1e-10:
			continue
		var face := _hull(points, ids, n.normalized(), EPS)
		if face.size() < 3:
			continue
		for j in face.size():
			var a := face[j]
			var b := face[(j + 1) % face.size()]
			edges[Vector2i(mini(a, b), maxi(a, b))] = Vector2i(a, b)
	return [points, edges.values()]


func _hull(points: PackedVector3Array, ids: Array[int], normal: Vector3, epsilon: float) -> Array[int]:
	var u := (Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).cross(normal).normalized()
	var v := normal.cross(u)
	var coords: Array[Vector3] = []
	var origin := points[ids[0]]
	for i in ids:
		var p := points[i] - origin
		coords.append(Vector3(p.dot(u), p.dot(v), i))
	coords.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return a.x < b.x if a.x != b.x else (a.y < b.y if a.y != b.y else a.z < b.z))
	var out: Array[int] = []
	for side in 2:
		if side == 1:
			coords.reverse()
		var chain: Array[Vector3] = []
		for p in coords:
			while chain.size() > 1:
				var a := chain[-2]
				var b := chain[-1]
				var step := Vector2(b.x - a.x, b.y - a.y)
				if step.cross(Vector2(p.x - a.x, p.y - a.y)) > epsilon * step.length():
					break
				chain.pop_back()
			chain.append(p)
		chain.pop_back()
		for p in chain:
			out.append(int(p.z))
	return out


func _aperture(planes: PackedVector4Array) -> PackedVector2Array:
	# Slice the rotated supporting half-spaces once more at z=0, for the iris.
	var border := PackedVector2Array([Vector2(-3, -3), Vector2(3, -3), Vector2(3, 3), Vector2(-3, 3)])
	for n in planes:
		var next := PackedVector2Array()
		for i in border.size():
			var a := border[i]
			var b := border[(i + 1) % border.size()]
			var u := n.x * a.x + n.y * a.y + n.w
			var v := n.x * b.x + n.y * b.y + n.w
			if u <= 1e-9:
				next.append(a)
			if (u < 0) != (v < 0):
				var k := u / (u - v)
				if k > 1e-8 and k < 1.0 - 1e-8:
					next.append(a.lerp(b, k))
		border = next
		if border.size() < 3:
			return PackedVector2Array()
	return border


func _update_iris(planes: PackedVector4Array, border: PackedVector2Array) -> void:
	var midpoint := Vector2.ZERO
	for p in border:
		midpoint += p / border.size()
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	for axis in _ring:
		var d := midpoint.dot(axis)
		var r := sqrt(maxf(0.0, d * d + 1.79 * 1.79 - midpoint.length_squared())) - d
		outer.append(midpoint + axis * r)
		var radial := 0.0
		if not border.is_empty() and r > 0.0:
			radial = r
			for n in planes:
				var slope := n.x * axis.x + n.y * axis.y
				if slope > 0.0:
					radial = minf(radial, -(n.x * midpoint.x + n.y * midpoint.y + n.w) / slope)
			# Same interval midpoint as 15 bisections of the convex slice field.
			radial = (clampf(floorf(32768.0 * radial / r), 0.0, 32767.0) + 0.5) * r / 32768.0
		inner.append(midpoint + axis * radial)
	var o := 0
	for part in 3:
		var num_rows: int = [10, 3, 1][part]
		var ring_points := outer if part < 2 else inner
		var z0: float = [0.43, 0.257, 0.257][part]
		var z1 := 0.43 if part == 2 else z0
		for j in num_rows:
			var v0 := float(j) / num_rows
			var v1 := float(j + 1) / num_rows
			for i in AZIMUTHS:
				var p0 := GATE + Vector3(inner[i].x, inner[i].y, 0)
				var p1 := GATE + Vector3(inner[i + 1].x, inner[i + 1].y, 0)
				var a := p0 + Vector3((ring_points[i].x - inner[i].x) * v0, (ring_points[i].y - inner[i].y) * v0, lerpf(z0, z1, v0) - GATE.z)
				var b := p1 + Vector3((ring_points[i + 1].x - inner[i + 1].x) * v0, (ring_points[i + 1].y - inner[i + 1].y) * v0, a.z - GATE.z)
				var c := GATE + Vector3(inner[i].lerp(ring_points[i], v1).x, inner[i].lerp(ring_points[i], v1).y, lerpf(z0, z1, v1) - GATE.z)
				var e := GATE + Vector3(inner[i + 1].lerp(ring_points[i + 1], v1).x, inner[i + 1].lerp(ring_points[i + 1], v1).y, c.z - GATE.z)
				_vertices[o] = a
				_vertices[o + 1] = b
				_vertices[o + 2] = c
				_vertices[o + 3] = c
				_vertices[o + 4] = b
				_vertices[o + 5] = e
				o += 6
	_mesh.surface_update_vertex_region(0, _first_vertex * 12, _vertices.to_byte_array())
