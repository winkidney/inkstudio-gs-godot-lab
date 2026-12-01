extends SceneTree

const Debris := preload("res://fx/arena_summit_debris.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Expected absolute scenes/linked-fx-data path")
		quit(1)
		return
	var sub := SubViewport.new()
	root.add_child(sub)
	var metrics := {
		"arena_lightning": ["ArenaImpactSparks", [80, 81, 98, 111, 245]],
		"summit_cast": ["SummitFallingRunes", [176, 177, 201, 230, 267]],
	}
	for program: String in metrics:
		var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
			args[0].path_join(program + "-light.json")))
		var dust := Debris.new(sub, program, meta)
		var fx := sub.get_node(metrics[program][0]) as Node3D
		var draw := fx.get_child(0) as MultiMeshInstance3D
		var states: Array = metrics[program][1]
		var counts := PackedInt32Array()
		for frame: int in states:
			dust.tick(frame)
			counts.append(draw.multimesh.visible_instance_count)
		if counts[0] != 0 or counts[1] <= 0 or counts[2] <= 0 or counts[-1] != 0:
			push_error("Broken linked cue sequence " + program + ": " + str(counts))
			quit(1)
			return
		dust.tick(states[1])
		dust.set_enabled(false)
		dust.tick(states[2])
		if fx.visible or draw.multimesh.visible_instance_count != 0:
			push_error("Linked debris remains on during the disabled path")
			quit(1)
			return
		dust.set_enabled(true)
		dust.tick(states[0])
		if draw.multimesh.visible_instance_count != 0:
			push_error("Linked debris was not safely reset on seek")
			quit(1)
			return
		dust.tick(states[1])
		if not fx.visible or draw.multimesh.visible_instance_count != counts[1]:
			push_error("Linked debris replay disagrees with the same exact frame")
			quit(1)
			return
		dust.clear()
		print(program, " frame/count ", states, " → ", counts)
	var a := Debris.response("arena_lightning", 81)
	var b := Debris.response("arena_lightning", 98)
	var c := Debris.response("arena_lightning", 111)
	var scar := Debris.response("arena_lightning", 245)
	var s := Debris.response("summit_cast", 131)
	var release := Debris.response("summit_cast", 177)
	if not (a.x > b.x and b.x > c.x and a.y > b.y and b.y > c.y and
			scar.x == 0.0 and scar.y == 0.0 and scar.z == 0.0 and scar.w > .65 and
			Debris.response("arena_lightning", 246) == Vector4.ZERO and
			s.x > .9 and s.y > .9 and release.z > 0.2 and
			Debris.response("summit_cast", 266) == Vector4.ZERO):
		push_error("Broken linked shot receiver envelope")
		quit(1)
		return
	quit()
