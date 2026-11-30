extends SceneTree
## Compare the runtime's observable skin transforms, cue, smoke and ray results to the pinned Ink stage.

const Rig := preload("res://ink_cabinet_rig.gd")
const Smoke := preload("res://ink_cabinet_smoke.gd")


func _initialize() -> void:
	_run.call_deferred()


func _xyz(r: Array) -> Vector3:
	return Vector3(r[0], r[1], r[2])


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var cases: Array = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var dir := "res://assets/s10/"
	var style: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "style.json"))
	var rig := Rig.new(style["cabinetRig"], FileAccess.get_file_as_bytes(dir + "cabinet-pick.bin").to_float32_array())
	var smoke := Smoke.new(root, style["cabinetSmoke"], style["legacyFog"])
	var expected_bones := int(style["cabinetRig"]["boneCount"])
	var worst := 0.0
	var worst_at := -1
	var worst_bone := -1
	for row in cases:
		var tick := int(row["tick"])
		rig.advance_to(tick)
		smoke.advance_to(tick)
		if rig.body_state() != row["body"] or rig.mood_state() != row["mood"]:
			push_error("tick %d: expected %s/%s, got %s/%s" % [tick, row["body"], row["mood"], rig.body_state(), rig.mood_state()])
			quit(1)
			return
		if rig.camera_kick.distance_to(_xyz(row["kick"])) > 1e-5 or smoke.count() != int(row["puffs"]):
			push_error("tick %d: camera or smoke disagrees with Ink (camera %s, smoke %d vs %d)" %
				[tick, rig.camera_kick, smoke.count(), int(row["puffs"])])
			quit(1)
			return
		for b in expected_bones:
			for j in 3:
				var v := rig.bone_rows[b * 3 + j]
				var want := Vector4(row["bones"][b * 12 + j * 3], row["bones"][b * 12 + j * 3 + 1],
					row["bones"][b * 12 + j * 3 + 2], row["bones"][b * 12 + j + 9])
				for axis in 4:
					var error := absf(float(v[axis]) - float(want[axis]))
					if error > worst:
						worst = error
						worst_at = tick
						worst_bone = b
		if row.has("poke"):
			var event: Dictionary = row["poke"]
			var hit = rig.poke(_xyz(event["origin"]), _xyz(event["direction"]))
			var want = event["hit"]
			if (hit != null) != (want != null) or hit != null and (hit["row"] != want["row"] or hit["role"] != want["role"]
				or _xyz(hit["position"]).distance_to(_xyz(want["position"])) > 1e-4):
				push_error("tick %d: expected %s, got %s" % [tick, want, hit])
				quit(1)
				return
			if hit != null and hit["role"] == "scene":
				smoke.burst(_xyz(hit["position"]) + Vector3.UP * 0.2, 10)
			if smoke.count() != int(row["after_poke_puffs"]):
				push_error("tick %d: burst did not update smoke as authored" % tick)
				quit(1)
				return
	print("%d Cabinet ticks, worst bone matrix error %.6f at tick %d bone %d" % [cases.size(), worst, worst_at, worst_bone])
	smoke.clear()
	# Godot's Vector3 uses single precision. Ink's numerical Jacobians use double precision.
	quit(0 if worst <= 0.002 else 1)
