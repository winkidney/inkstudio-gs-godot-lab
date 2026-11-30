extends RefCounted
## Rain receiver and ring events, from Ink Studio cli/precipitation.js and
## cli/rain-impacts.js (c) 2026 siliconjungle, MIT.

const InkWeather := preload("res://ink_weather.gd")
const CAPACITY := 64
var _emitters: PackedFloat32Array
var _stride: int
var _receivers: Array[Dictionary] = []
var _sdf: PackedFloat32Array
var _dims := Vector3i.ZERO
var _lo: Vector3
var _hi: Vector3
var _segments: int
var _march: Vector4
var _last_time := -INF
var _budget: int
var _life: float
var _speed: float
var _rain: float
var _slot: int
var _shape: Vector4
var _bounds: Vector4
var _plane: float


func _init(dir: String, style: Dictionary) -> void:
	var info: Dictionary = style["rainRipple"]
	var wave: Dictionary = info["ripple"]
	_slot = int(info["slot"])
	_rain = float(info["rain"])
	_life = float(info["ringLife"])
	_budget = mini(CAPACITY, int(info["maxSources"]))
	_speed = float(wave["speed"])
	_shape = Vector4(wave["amplitude"], wave["scale"], wave["width"], wave["damping"])
	for raw: Dictionary in info["receivers"]:
		var box := Vector4(raw["min"][0], raw["min"][1], raw["max"][0], raw["max"][1])
		var pool: bool = raw["id"] == info["pool"]
		_receivers.append({"box": box, "y": float(raw["y"]), "pool": pool})
		if pool:
			_bounds = box
			_plane = float(raw["y"])
	_emitters = FileAccess.get_file_as_bytes(dir + "/motion.bin").to_float32_array()
	_stride = int(style["motion"]["stride"])
	var sdf = style.get("flightSdf")
	if sdf is Dictionary:
		_sdf = FileAccess.get_file_as_bytes(dir + "/" + sdf["file"]).to_float32_array()
		_dims = Vector3i(sdf["dims"][0], sdf["dims"][1], sdf["dims"][2])
		_lo = Vector3(sdf["lo"][0], sdf["lo"][1], sdf["lo"][2])
		_hi = Vector3(sdf["hi"][0], sdf["hi"][1], sdf["hi"][2])
		_segments = int(sdf["segments"])
		_march = Vector4(sdf["bias"], sdf["step"], sdf["safety"], sdf["steps"])


func bind_material(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("rain_ripple_slot", _slot)
	mat.set_shader_parameter("rain_ripple_shape", _shape)
	mat.set_shader_parameter("rain_ripple_bounds", _bounds)
	mat.set_shader_parameter("rain_ripple_y", _plane)


func events(time: float, weather: InkWeather, history: PackedVector4Array) -> PackedVector4Array:
	var out := PackedVector4Array()
	if _rain <= 0.0 or _stride < 14 or history.is_empty():
		return out
	for row in range(0, _emitters.size(), _stride):
		if int(_emitters[row + 7]) != 22 or _emitters[row + 11] <= 0.0:
			continue
		var speed := _emitters[row + 4]
		var period := _emitters[row + 5] / speed
		if period <= 0.0:
			continue
		var origin := Vector3(_emitters[row], _emitters[row + 1], _emitters[row + 2])
		var born := fposmod(time / period + _emitters[row + 3], 1.0) * period
		while born <= _life + period:
			var youngest := born
			born += period
			var total := _drift(youngest, weather, history)
			for receiver in _receivers:
				var flight := (origin.y - float(receiver["y"])) / speed
				if flight <= 0.0 or flight > minf(youngest, period):
					continue
				var age := youngest - flight
				var tail := _drift(age, weather, history)
				var x := origin.x + total.x - tail.x
				var z := origin.z + total.y - tail.y
				var box: Vector4 = receiver["box"]
				if x < box.x or x > box.z or z < box.y or z > box.w:
					continue
				# The first receiving plane owns this impact, even if it is not water.
				if receiver["pool"] and age <= _life:
					var rate := minf(1.0, weather.sample(time - age).x / weather.rain_full) * _rain
					if rate > 0.0 and not _blocks_flight(origin, speed, flight, youngest, total, weather, history):
						out.append(Vector4(x, z, age, rate))
				break
	var sorted: Array[Vector4] = []
	sorted.assign(Array(out))
	sorted.sort_custom(func(a: Vector4, b: Vector4) -> bool: return a.z < b.z)
	var count := mini(_budget, sorted.size())
	out.resize(count)
	for i in count:
		var hit := sorted[i]
		out[i] = Vector4(hit.x, hit.y, hit.z * _speed, hit.w * clampf(3.0 * (1.0 - hit.z / _life), 0.0, 1.0))
	return out


func update(time: float, weather: InkWeather, history: PackedVector4Array, footprint: float,
		materials: Array[ShaderMaterial]) -> void:
	if time == _last_time:
		return
	_last_time = time
	var rings := events(time, weather, history)
	var count := rings.size()
	rings.resize(CAPACITY)
	for mat in materials:
		mat.set_shader_parameter("rain_ripple_count", count)
		mat.set_shader_parameter("rain_ripple_rings", rings)
		mat.set_shader_parameter("rain_ripple_footprint", footprint)


func _drift(age: float, weather: InkWeather, history: PackedVector4Array) -> Vector2:
	var x := clampf(age / weather.wind_period, 0.0, float(weather.wind_steps))
	var i := mini(int(x), weather.wind_steps - 1)
	var f := x - i
	var a := history[i]
	var b := history[i + 1]
	var v := Vector2(lerpf(a.z, b.z, 0.5 * f), lerpf(a.w, b.w, 0.5 * f))
	return Vector2(a.x, a.y) + v * (f * weather.wind_period)


func _blocks_flight(origin: Vector3, speed: float, flight: float, born: float,
		total: Vector2, weather: InkWeather, history: PackedVector4Array) -> bool:
	if _sdf.is_empty():
		return false
	var previous := origin
	# Do not let the receiving plane itself occlude a contact just above it.
	var travel := maxf(0.0, flight - 0.025 / speed)
	for step in range(1, _segments + 1):
		var age := travel * float(step) / _segments
		var tail := _drift(born - age, weather, history)
		var to := origin + Vector3(total.x - tail.x, -speed * age, total.y - tail.y)
		var delta := to - previous
		var length := delta.length()
		if length > 1e-6:
			var ray := delta / length
			var u := _march.x
			var i := 0
			while i < int(_march.w) and u < length:
				var distance := _distance(previous + u * ray)
				if distance < 0.0:
					return true
				u += maxf(_march.y, _march.z * distance)
				i += 1
		previous = to
	return false


func _distance(p: Vector3) -> float:
	var bounded := p.clamp(_lo, _hi)
	if p != bounded:
		return maxf(0.01, p.distance_to(bounded))
	var texel := (((p - _lo) / (_hi - _lo)) * Vector3(_dims) - Vector3.ONE * 0.5).clamp(Vector3.ZERO, Vector3(_dims - Vector3i.ONE))
	var base := Vector3i(texel)
	var span := (base + Vector3i.ONE).min(_dims - Vector3i.ONE)
	var f := texel - Vector3(base)
	var j0 := _dims.x * (base.y + _dims.y * base.z)
	var j1 := _dims.x * (span.y + _dims.y * base.z)
	var j2 := _dims.x * (base.y + _dims.y * span.z)
	var j3 := _dims.x * (span.y + _dims.y * span.z)
	var a := lerpf(_sdf[j0 + base.x], _sdf[j0 + span.x], f.x)
	var b := lerpf(_sdf[j1 + base.x], _sdf[j1 + span.x], f.x)
	var c := lerpf(_sdf[j2 + base.x], _sdf[j2 + span.x], f.x)
	var d := lerpf(_sdf[j3 + base.x], _sdf[j3 + span.x], f.x)
	return lerpf(lerpf(a, b, f.y), lerpf(c, d, f.y), f.z)
