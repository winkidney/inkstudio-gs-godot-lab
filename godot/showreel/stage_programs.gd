extends RefCounted
## Explicit stage selections. Standalone scenes retain their original behavior.

const PROFILES := {
}


static func matches(name: String, scene: String, style: Dictionary) -> bool:
	var profile: Dictionary = PROFILES.get(name, {})
	return profile.get("scene", "") == scene and profile.get("id", "") == style.get("id") \
		and style.get("native") is Dictionary
