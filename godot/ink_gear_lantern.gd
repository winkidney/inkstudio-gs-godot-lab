extends RefCounted
## Gear Lantern transport along Ink's authored curves.
## Ink Studio (c) 2026 siliconjungle, MIT. See docs/third-party/ink-studio-LICENSE.txt.

const FrameSplats := preload("res://ink_frame_splats.gd")
var _emit: FrameSplats
var _curves: Array[Polyline]
var _axes := PackedVector3Array()
var _colors := PackedVector3Array()
var _rail: Polyline
var _duration: float
var _last_time := -INF
var target: Vector3
var fov: float


class Polyline:
	var points := PackedVector3Array()
	var length := PackedFloat64Array([0.0])

	func _init(vertices: Array) -> void:
		for p in vertices:
			points.append(Vector3(p[0], p[1], p[2]))
			if points.size() > 1:
				length.append(length[-1] + points[-1].distance_to(points[-2]))

	func sample(progress: float) -> Vector3:
		var distance := length[-1] * progress
		var lo := 0
		var hi := length.size() - 1
		while hi - lo > 1:
			@warning_ignore("integer_division")
			var mid := (hi + lo) / 2
			if length[mid] <= distance:
				lo = mid
			else:
				hi = mid
		return points[lo].lerp(points[hi], inverse_lerp(length[lo], length[hi], distance))


func _init(parent: Node, shape: Dictionary) -> void:
	_emit = FrameSplats.new(parent, 44)
	_duration = float(shape["duration"])
	_rail = Polyline.new(shape["rail"])
	for trace in shape["traces"]:
		_curves.append(Polyline.new(trace["points"]))
		var axis: Array = trace["axis"]
		_axes.append(Vector3(axis[0], axis[1], axis[2]).normalized() * 0.077)
	for packed in shape["colors"]:
		var color := int(packed)
		_colors.append(Vector3((color >> 16) & 255, (color >> 8) & 255, color & 255) / 255.0)
	var at: Array = shape["target"]
	target = Vector3(at[0], at[1], at[2])
	fov = float(shape["fov"])


func clear() -> void:
	_emit.clear()


func eye(scene_time: float) -> Vector3:
	var u := clampf(scene_time / _duration, 0.0, 1.0)
	var progress := smoothstep(0.0, 1.0, 1.0 - absf(2.0 * u - 1.0))
	return _rail.sample(progress)


func update(scene_time: float, camera: Camera3D) -> void:
	if _last_time != scene_time:
		_last_time = scene_time
		_emit.begin()
		for i in _curves.size():
			for j in 11:
				var u := fposmod(scene_time / _duration + i * 0.49 - j * 0.0065, 1.0)
				var p := _curves[i].sample(u)
				var color := _colors[i * 2 + (0 if j < 3 else 1)]
				var width := 0.046 if j < 3 else 0.036
				var density := 1.45 - j * 0.076
				_emit.point(p - _axes[i], width, color, density)
				_emit.point(p + _axes[i], width, color, density)
		_emit.finish()
	_emit.sort_soft(camera)
