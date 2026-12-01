extends RefCounted
## Explicit stage selections. Standalone scenes retain their original behavior.

const PROFILES := {
	"arena_daynight": {"scene": "s16", "id": "rome-colosseum", "frames": 348,
		"script": "res://wonders/arena_daynight_performance.gd"},
	"spider_harp": {"scene": "s21", "id": "moon-weaver-spider", "frames": 324,
		"script": "res://legendary/spider_harp_performance.gd",
		"solid_shader": "res://legendary/spider_harp_splat.gdshader"},
}


static func matches(name: String, scene: String, style: Dictionary) -> bool:
	var profile: Dictionary = PROFILES.get(name, {})
	return profile.get("scene", "") == scene and profile.get("id", "") == style.get("id") \
		and style.get("native") is Dictionary
