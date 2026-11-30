extends RefCounted
## Cabinet's transported tail frames (Ink Studio ki-deform.js, MIT).
## Ink Studio (c) 2026 siliconjungle. See docs/third-party/ink-studio-LICENSE.txt.

const SAMPLES := 64
const DURATION := 4.2
const TIMES := [0.0, 1.7, 2.6, 4.2]
const SWAY := [Vector3(0.30, 0.20, 16.0), Vector3(-0.28, -0.08, -12.0),
	Vector3(-0.12, 0.26, 4.0), Vector3(0.30, 0.20, 16.0)]
const TWIST := [0.0, 0.3, 0.7, 1.0]

var _rest := PackedVector3Array()
var _points := PackedVector3Array()
var _curve := PackedVector3Array()
var _rights := PackedVector3Array()
var _backs := PackedVector3Array()
var _lengths := PackedFloat64Array()
var _twists := PackedFloat64Array()
var _span: float
var _direction: Vector3
var _right: Vector3
var _back: Vector3
var _stretch := 1.0
var _thickness := 1.0


func _init(handles: Array) -> void:
	for p in handles:
		_rest.append(Vector3(p[0], p[1], p[2]))
	_span = _rest[0].distance_to(_rest[-1])
	_direction = (_rest[-1] - _rest[0]).normalized()
	_right = Vector3.RIGHT if absf(_direction.y) > 0.9 else Vector3.UP.cross(_direction).normalized()
	_back = _right.cross(_direction)
	_points.resize(_rest.size())
	_twists.resize(_rest.size())
	_curve.resize(SAMPLES + 1)
	_rights.resize(SAMPLES + 1)
	_backs.resize(SAMPLES + 1)
	_lengths.resize(SAMPLES + 1)


func _key(t: float) -> Vector3:
	var at := fposmod(t, DURATION)
	for i in range(1, TIMES.size()):
		if at < TIMES[i]:
			return SWAY[i - 1].lerp(SWAY[i], smoothstep(TIMES[i - 1], TIMES[i], at))
	return SWAY[-1]


func sample(t: float, env: float) -> void:
	_stretch = 1.0 + 0.08 * env
	_thickness = 1.0 + 0.25 * env
	for i in _rest.size():
		var lag := 0.45 * i / (_rest.size() - 1.0)
		var k := _key(t - lag)
		k += 0.5 * (k - _key(t - lag * 1.65))
		_points[i] = _rest[i] + Vector3(k.x, 0.0, k.y) * (i * i / 9.0)
		_twists[i] = k.z * TWIST[i]
	for i in _curve.size():
		_curve[i] = _spine(float(i) / SAMPLES)
		if i > 0:
			_lengths[i] = _lengths[i - 1] + _curve[i - 1].distance_to(_curve[i])
	var direction := _direction
	var right := _right
	for i in _curve.size():
		var tangent := (_curve[mini(SAMPLES, i + 1)] - _curve[maxi(0, i - 1)]).normalized()
		var axis := direction.cross(tangent)
		var sa := axis.length()
		if sa > 1e-8:
			var turn := axis / sa
			var ca := clampf(direction.dot(tangent), -1.0, 1.0)
			right = right * ca + turn.cross(right) * sa + turn * (turn.dot(right) * (1.0 - ca))
		right = (right - tangent * right.dot(tangent)).normalized()
		_rights[i] = right
		_backs[i] = right.cross(tangent).normalized()
		direction = tangent


func _spine(t: float) -> Vector3:
	var at := t * (_points.size() - 1)
	var i := mini(_points.size() - 2, floori(at))
	var u := at - i
	var p := _points[i]
	var q := _points[i + 1]
	var a := _points[i - 1] if i > 0 else p * 2.0 - q
	var b := _points[i + 2] if i + 2 < _points.size() else q * 2.0 - p
	return 0.5 * (2.0 * p + (q - a) * u + (2.0 * a - 5.0 * p + 4.0 * q - b) * u * u
		+ (-a + 3.0 * p - 3.0 * q + b) * u * u * u)


func place(p: Vector3) -> Vector3:
	var d := p - _rest[0]
	var along := d.dot(_direction)
	var u := clampf(along / _span, 0.0, 1.0)
	var length := maxf(1e-5, _lengths[-1])
	var distance := u * length
	var lo := 0
	var hi := SAMPLES
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if _lengths[mid] < distance:
			lo = mid
		else:
			hi = mid
	var f := (distance - _lengths[lo]) / maxf(1e-10, _lengths[hi] - _lengths[lo])
	var at := (lo + f) / SAMPLES * (_twists.size() - 1)
	var i := mini(_twists.size() - 2, floori(at))
	var angle := deg_to_rad(lerpf(_twists[i], _twists[i + 1], at - i))
	var right := _rights[lo].lerp(_rights[hi], f).normalized()
	var back := _backs[lo].lerp(_backs[hi], f).normalized()
	var radius := _thickness / sqrt(maxf(0.05, length * _stretch / _span))
	var x := d.dot(_right)
	var z := d.dot(_back)
	return _points[0] + (_curve[lo].lerp(_curve[hi], f) - _points[0]) * _stretch \
		+ right * ((x * cos(angle) + z * sin(angle)) * radius) \
		+ back * ((-x * sin(angle) + z * cos(angle)) * radius) \
		+ back.cross(right) * ((along - u * _span) * _stretch)
