extends SceneTree
## Headless time/visibility checks against the actual Godot recipe loader.

const Wind := preload("res://shrine/season_wind.gd")


func _initialize() -> void:
	var stage := SubViewport.new()
	root.add_child(stage)
	var camera := Camera3D.new()
	stage.add_child(camera)
	var wind := Wind.new(stage)
	var display := stage.get_node("ShrineSeasonWind") as MultiMeshInstance3D
	var mm := display.multimesh
	var wanted := {0.0: 0, 0.74: 0, 2.03: 192, 3.51: 0, 4.52: 173, 5.40: 174, 5.62: 0, 9.6: 0}
	if mm.instance_count != 366:
		push_error("S18 packed wind resource should contain 366 tracks")
		quit(1)
		return
	for time: float in wanted:
		wind.tick(time, camera)
		if mm.visible_instance_count != wanted[time]:
			push_error("S18 wind visible instances at %.2fs: %d, expected %d" %
				[time, mm.visible_instance_count, wanted[time]])
			quit(1)
			return
	wind.tick(2.03, camera)
	wind.set_enabled(false)
	wind.tick(4.52, camera)
	if display.visible or mm.visible_instance_count != 0:
		push_error("S18 wind remains visible after disabling")
		quit(1)
		return
	wind.set_enabled(true)
	wind.tick(2.03, camera)
	if not display.visible or mm.visible_instance_count != 192:
		push_error("S18 wind failed to replay the same fixed tick after enabling")
		quit(1)
		return
	wind.clear()
	print("s18 wind: 8 key times, main visibility toggle, exact recipe replay OK")
	quit()
