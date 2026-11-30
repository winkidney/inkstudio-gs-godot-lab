extends RefCounted
## Rain receiver contacts and surface events, from Ink Studio cli/precipitation.js and
## cli/rain-impacts.js (c) 2026 siliconjungle, MIT.

const InkWeather := preload("res://ink_weather.gd")
const CAPACITY := 64
const MAX_DRAINS := 8
const MAX_COATS := 8
var _emitters: PackedFloat32Array
var _stride: int
var _receivers: Array[Dictionary] = []
var _sdf: PackedFloat32Array
var _dims := Vector3i.ZERO
var _lo: Vector3
var _hi: Vector3
var _segments: int
var _march: Vector4
var _roof_boxes: Array[Dictionary] = []
var _last_time := -INF
var _budget: int
var _life: float
var _lookback: float
var _speed: float
var _rain: float
var _slot: int
var _pool: String
var _shape: Vector4
var _bounds: Vector4
var _plane: float
var _paving_id := ""
var _roof_id := ""
var _paving_bounds := Vector4.ZERO
var _paving_shape := Vector4.ZERO
var _runoff_shape := Vector2.ZERO
var _drain_start := PackedVector4Array()
var _drain_delta := PackedVector4Array()
var _drain_time := PackedVector2Array()
var _coat_runoff := PackedVector4Array()
var _coat_splash := PackedVector4Array()
var _pool_optics: Texture2D
var _specular: Dictionary
var _steady_velocity := Vector2(INF, INF)
var _steady_routes: Array[Dictionary] = []


func _init(dir: String, style: Dictionary) -> void:
	var info: Dictionary = style["rainRipple"]
	var wave: Dictionary = info["ripple"]
	_specular = info["specular"] if info.get("specular") is Dictionary else {}
	if not _specular.is_empty():
		var data := FileAccess.get_file_as_bytes(dir.path_join(_specular["file"]))
		assert(not data.is_empty() and data.size() % 16 == 0, "Invalid rain pool optical rows")
		var height := ceili(data.size() / 4096.0)
		data.resize(4096 * height)
		_pool_optics = ImageTexture.create_from_image(Image.create_from_data(256, height, false, Image.FORMAT_RGBAF, data))
	var paving: Dictionary = info.get("paving", {})
	var runoff: Dictionary = info.get("runoff", {})
	_runoff_shape = Vector2(runoff.get("lifetime", 0.0), runoff.get("strength", 0.0))
	for coat: Dictionary in info.get("coats", []):
		_coat_runoff.append(_as_vec4(coat.get("runoff", [0.0, 0.0, 0.0, 0.0])))
		_coat_splash.append(_as_vec4(coat.get("splash", [0.0, 0.0, 0.0, 0.0])))
	assert(_coat_runoff.size() <= MAX_COATS, "Rain impact shader coat table exceeded")
	_coat_runoff.resize(MAX_COATS)
	_coat_splash.resize(MAX_COATS)
	_slot = int(info["slot"])
	_pool = info["pool"]
	_rain = float(info["rain"])
	_life = float(info["ringLife"])
	_lookback = float(info.get("lookback", _life))
	_budget = mini(CAPACITY, int(info["maxSources"]))
	_speed = float(wave["speed"])
	_shape = Vector4(wave["amplitude"], wave["scale"], wave["width"], wave["damping"])
	for raw: Dictionary in info["receivers"]:
		var box := Vector4(raw["min"][0], raw["min"][1], raw["max"][0], raw["max"][1])
		var pool: bool = raw["id"] == info["pool"]
		var life := _lookback
		if pool:
			life = _life
		elif raw["kind"] == "paving":
			life = float(paving.get("lifetime", 0.0))
			_paving_id = raw["id"]
			_paving_bounds = box
			_paving_shape = Vector4(raw["y"], paving.get("radius", 0.0), life, paving.get("strength", 0.0))
		elif raw["kind"] == "roof":
			_roof_id = raw["id"]
			for drain: Dictionary in raw.get("paths", []):
				var start: Array = drain["start"]
				var delta: Array = drain["delta"]
				_drain_start.append(Vector4(start[0], start[1], start[2], drain["width"]))
				_drain_delta.append(Vector4(delta[0], delta[1], delta[2], drain["length2"]))
				_drain_time.append(Vector2(drain["delay"], drain["travel"]))
		_receivers.append({"id": raw["id"], "box": box, "y": float(raw["y"]), "life": life})
		if pool:
			_bounds = box
			_plane = float(raw["y"])
	assert(_drain_start.size() <= MAX_DRAINS, "Rain impact shader drain table exceeded")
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
		for box: Dictionary in sdf.get("roofBoxes", []):
			var c: Array = box["center"]
			var h: Array = box["half"]
			_roof_boxes.append({"center": Vector3(c[0], c[1], c[2]), "half": Vector3(h[0], h[1], h[2]), "corner": float(box["corner"])})


func _as_vec4(value: Array) -> Vector4:
	return Vector4(value[0], value[1], value[2], value[3])


func bind_material(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("rain_ripple_slot", _slot)
	mat.set_shader_parameter("rain_ripple_shape", _shape)
	mat.set_shader_parameter("rain_ripple_bounds", _bounds)
	mat.set_shader_parameter("rain_ripple_y", _plane)
	if _pool_optics:
		var color: Array = _specular["color"]
		var light: Array = _specular["light"]
		mat.set_shader_parameter("rain_pool_has_optics", true)
		mat.set_shader_parameter("rain_pool_optics", _pool_optics)
		mat.set_shader_parameter("rain_pool_light", Vector3(light[0], light[1], light[2]))
		mat.set_shader_parameter("rain_pool_spec_color", Vector3(color[0], color[1], color[2]))
		mat.set_shader_parameter("rain_pool_spec_shape", _as_vec4(_specular["params"]))
	mat.set_shader_parameter("rain_paving_bounds", _paving_bounds)
	mat.set_shader_parameter("rain_paving_shape", _paving_shape)
	mat.set_shader_parameter("rain_runoff_shape", _runoff_shape)
	mat.set_shader_parameter("rain_drain_count", _drain_start.size())
	var starts := _drain_start.duplicate()
	var deltas := _drain_delta.duplicate()
	var timing := _drain_time.duplicate()
	starts.resize(MAX_DRAINS)
	deltas.resize(MAX_DRAINS)
	timing.resize(MAX_DRAINS)
	mat.set_shader_parameter("rain_drain_start", starts)
	mat.set_shader_parameter("rain_drain_delta", deltas)
	mat.set_shader_parameter("rain_drain_time", timing)
	mat.set_shader_parameter("rain_coat_runoff", _coat_runoff)
	mat.set_shader_parameter("rain_coat_splash", _coat_splash)


## x, z, age and incoming rain strength, newest first for each authored receiver.
func contacts(time: float, weather: InkWeather, history: PackedVector4Array) -> Dictionary:
	var buckets := {}
	for receiver in _receivers:
		buckets[receiver["id"]] = []
	var steady := false
	if _rain > 0.0 and _stride >= 14 and not history.is_empty():
		var wind := Vector2(history[0].z, history[0].w)
		steady = weather.wind_steps > 0
		for i in range(1, weather.wind_steps + 1):
			if Vector2(history[i].z, history[i].w) != wind:
				steady = false
				break
		if steady:
			_steady_candidates(time, wind, weather, history, buckets)
		else:
			for row in range(0, _emitters.size(), _stride):
				if int(_emitters[row + 7]) != 22 or _emitters[row + 11] <= 0.0:
					continue
				var speed := _emitters[row + 4]
				var period := _emitters[row + 5] / speed
				if period <= 0.0:
					continue
				var origin := Vector3(_emitters[row], _emitters[row + 1], _emitters[row + 2])
				var born := fposmod(time / period + _emitters[row + 3], 1.0) * period
				while born <= _lookback + period:
					_candidate_contact(row, origin, speed, period, born, weather, history, buckets)
					born += period
	var result := {}
	for receiver in _receivers:
		var id: String = receiver["id"]
		var ordered: Array = buckets[id]
		ordered.sort_custom(func(a: Vector4, b: Vector4) -> bool: return a.z < b.z or (a.z == b.z and a.w < b.w))
		# First accept the most recent exposed contacts. Older occlusion marches
		# cannot change the receiver's authored source budget after it is full.
		var exposed := PackedVector4Array()
		for hit: Vector4 in ordered:
			var rate := minf(1.0, weather.sample(time - hit.z).x / weather.rain_full) * _rain
			if rate <= 0.0:
				continue
			if not steady:
				var row := int(hit.w)
				var origin := Vector3(_emitters[row], _emitters[row + 1], _emitters[row + 2])
				var speed := _emitters[row + 4]
				var flight := (origin.y - float(receiver["y"])) / speed
				var born := float(hit.z) + flight
				if _blocks_flight(origin, speed, flight, born, _drift(born, weather, history), weather, history):
					continue
			exposed.append(Vector4(hit.x, hit.y, hit.z, rate))
			if exposed.size() == _budget:
				break
		result[id] = exposed
	return result


## With constant wind over the entire history a drop follows the same
## spatial ray in every cycle. Only the route, not any event time, is cached.
func _steady_candidates(time: float, wind: Vector2, weather: InkWeather, history: PackedVector4Array, buckets: Dictionary) -> void:
	if wind != _steady_velocity:
		_steady_velocity = wind
		_steady_routes.clear()
		for row in range(0, _emitters.size(), _stride):
			if int(_emitters[row + 7]) != 22 or _emitters[row + 11] <= 0.0:
				continue
			var speed := _emitters[row + 4]
			var period := _emitters[row + 5] / speed
			if period <= 0.0:
				continue
			var origin := Vector3(_emitters[row], _emitters[row + 1], _emitters[row + 2])
			for receiver in _receivers:
				var flight := (origin.y - float(receiver["y"])) / speed
				if flight <= 0.0 or flight > period:
					continue
				var hit := Vector2(origin.x, origin.z) + wind * flight
				var box: Vector4 = receiver["box"]
				if hit.x < box.x or hit.x > box.z or hit.y < box.y or hit.y > box.w:
					continue
				if not _blocks_flight(origin, speed, flight, flight, wind * flight, weather, history):
					_steady_routes.append({"receiver": receiver, "point": hit, "row": row, "flight": flight, "period": period})
				break
	for route in _steady_routes:
		var period: float = route["period"]
		var row: int = route["row"]
		var receiver: Dictionary = route["receiver"]
		var p: Vector2 = route["point"]
		var age := fposmod(time / period + _emitters[row + 3], 1.0) * period - float(route["flight"])
		if age < 0.0:
			age += period
		while age <= float(receiver["life"]):
			buckets[receiver["id"]].append(Vector4(p.x, p.y, age, row))
			age += period


func _candidate_contact(row: int, origin: Vector3, speed: float, period: float, born: float,
		weather: InkWeather, history: PackedVector4Array, buckets: Dictionary) -> void:
	var total := _drift(born, weather, history)
	for receiver in _receivers:
		var flight := (origin.y - float(receiver["y"])) / speed
		if flight <= 0.0 or flight > minf(born, period):
			continue
		var age := born - flight
		var tail := _drift(age, weather, history)
		var x := origin.x + total.x - tail.x
		var z := origin.z + total.y - tail.y
		var box: Vector4 = receiver["box"]
		if x < box.x or x > box.z or z < box.y or z > box.w:
			continue
		# Once it hits a higher receiver, the drop cannot reach one below it.
		if age <= float(receiver["life"]):
			buckets[receiver["id"]].append(Vector4(x, z, age, row))
		return


func _ring_rows(hits: PackedVector4Array) -> PackedVector4Array:
	var out := PackedVector4Array()
	out.resize(hits.size())
	for i in hits.size():
		var hit := hits[i]
		out[i] = Vector4(hit.x, hit.y, hit.z * _speed, hit.w * clampf(3.0 * (1.0 - hit.z / _life), 0.0, 1.0))
	return out


func events(time: float, weather: InkWeather, history: PackedVector4Array) -> PackedVector4Array:
	return _ring_rows(contacts(time, weather, history)[_pool])


func update(time: float, weather: InkWeather, history: PackedVector4Array, footprint: float,
		materials: Array[ShaderMaterial]) -> void:
	if time == _last_time:
		return
	_last_time = time
	var frame := contacts(time, weather, history)
	var rings := _ring_rows(frame[_pool])
	var splashes: PackedVector4Array = frame.get(_paving_id, PackedVector4Array())
	var runoff: PackedVector4Array = frame.get(_roof_id, PackedVector4Array())
	var count := rings.size()
	var splash_count := splashes.size()
	var runoff_count := runoff.size()
	rings.resize(CAPACITY)
	splashes.resize(CAPACITY)
	runoff.resize(CAPACITY)
	for mat in materials:
		mat.set_shader_parameter("rain_ripple_count", count)
		mat.set_shader_parameter("rain_ripple_rings", rings)
		mat.set_shader_parameter("rain_ripple_footprint", footprint)
		mat.set_shader_parameter("rain_splash_count", splash_count)
		mat.set_shader_parameter("rain_runoff_count", runoff_count)
		mat.set_shader_parameter("rain_splash_contacts", splashes)
		mat.set_shader_parameter("rain_runoff_contacts", runoff)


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
	var distance := lerpf(lerpf(a, b, f.y), lerpf(c, d, f.y), f.z)
	for box in _roof_boxes:
		var q: Vector3 = (p - box["center"]).abs() - box["half"]
		# The maximum axis distance is already a lower bound for the box.
		if maxf(q.x, maxf(q.y, q.z)) >= distance:
			continue
		var corner: float = box["corner"]
		q += Vector3.ONE * corner
		var box_distance := q.max(Vector3.ZERO).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0) - corner
		distance = minf(distance, box_distance)
	return distance
