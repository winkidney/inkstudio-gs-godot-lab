extends SceneTree
## Sample the shipped kinematic solver at 120 Hz for the CAD witness.

const Harp := preload("res://legendary/spider_harp_performance.gd")


func _initialize() -> void:
	var argv := OS.get_cmdline_user_args()
	if argv.size() != 1:
		quit(2)
		return
	var file := FileAccess.open(argv[0], FileAccess.WRITE)
	if not file:
		quit(2)
		return
	var program := Harp.new()
	var samples: Array[Dictionary] = []
	for i in Harp.FRAMES * 2:
		var frame := i * 0.5
		var pose := program._leg(frame)
		var bones: Array[Array] = []
		for a: Vector4 in pose.bones:
			bones.append([a.x, a.y, a.z, a.w])
		var fly := program._shoot_firefly(frame)
		samples.append({"f":frame, "bones":bones, "tip_m":_xyz(pose.effective), "knee_m":_xyz(pose.knee),
			"firefly_m":_xyz(fly), "length_error_m":pose.length_error_m,
			"requested_reach_m":pose.requested_m, "maximum_reach_m":pose.reach_m})
	file.store_string(JSON.stringify(samples, "", true, true) + "\n")
	file.close()
	quit()


func _xyz(v: Vector3) -> Array[float]:
	return [v.x, v.y, v.z]
