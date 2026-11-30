extends RefCounted
## Ink SkyEnvironment tracks and Precipitation.windPath integration.
## Ink Studio (c) 2026 siliconjungle, MIT. See docs/third-party/ink-studio-LICENSE.txt.

const MAX_SEGMENTS := 256
const CHANNELS := ["rain", "snowfall", "windX", "windZ"]
var sky: Dictionary
var overcast_color: Vector3
var rain_full: float
var snow_full: float
var weather_active: bool
var wind_period: float
var wind_steps: int
var _tracks: Array
var _defaults: Dictionary


func _init(program: Dictionary) -> void:
	sky = program["sky"] if program["sky"] is Dictionary else {}
	var tint: Array = program["overcastColor"]
	overcast_color = Vector3(tint[0], tint[1], tint[2])
	_tracks = program["tracks"]
	_defaults = program["defaults"]
	weather_active = program["weather"]
	rain_full = float(program["rates"][0])
	snow_full = float(program["rates"][1])
	var duration := float(program["historyDuration"])
	wind_steps = clampi(ceili(duration * 24.0), 1, MAX_SEGMENTS) if duration > 0.0 else 0
	wind_period = duration / wind_steps if wind_steps > 0 else 0.0


func _channels_at(time: float) -> Dictionary:
	var out := _defaults.duplicate()
	for track in _tracks:
		var duration := float(track["duration"])
		var t := (time - float(track["offset"])) * float(track["speed"])
		t = fposmod(t, duration) if track["loop"] else clampf(t, 0.0, duration)
		var keys: Array = track["keys"]
		var i := keys.size() - 1
		while i > 0 and t < float(keys[i]["time"]):
			i -= 1
		var start: Dictionary = keys[i]["values"]
		if i == keys.size() - 1 or keys[i]["ease"] == "hold":
			out.merge(start, true)
			continue
		var finish: Dictionary = keys[i + 1]["values"]
		var u := inverse_lerp(float(keys[i]["time"]), float(keys[i + 1]["time"]), t)
		if keys[i]["ease"] == "smooth":
			u = u * u * (3.0 - 2.0 * u)
		for key in start:
			out[key] = lerpf(start[key], finish[key], u)
	return out


func sample(time: float) -> Vector4:
	var values := _channels_at(time)
	return Vector4(values.get(CHANNELS[0], 0.0), values.get(CHANNELS[1], 0.0),
		values.get(CHANNELS[2], 0.0), values.get(CHANNELS[3], 0.0))


func overcast(time: float) -> float:
	return clampf(_channels_at(time).get("overcast", 0.0), 0.0, 1.0)


func history(time: float, current: Vector4) -> PackedVector4Array:
	var result := PackedVector4Array()
	result.resize(MAX_SEGMENTS + 1)
	var velocity := Vector2(current.z, current.w)
	var sum := Vector2.ZERO
	result[0] = Vector4(0.0, 0.0, velocity.x, velocity.y)
	for i in range(1, wind_steps + 1):
		var v := sample(time - i * wind_period)
		var next := Vector2(v.z, v.w)
		sum += (velocity + next) * (wind_period * 0.5)
		result[i] = Vector4(sum.x, sum.y, next.x, next.y)
		velocity = next
	return result
