extends SceneTree
## Reference comparison at Burn's public GPU tick + ignition seam.

const Compute := preload("res://realtime/burn_compute.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("Pass the burn asset directory and at least one pinned reference fixture")
		quit(1)
		return
	for folder: String in args.slice(1):
		if not _fixture(args[0], folder):
			quit(1)
			return
	quit()


func _fixture(asset: String, folder: String) -> bool:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(asset.path_join("burn.json")))
	var voxel := FileAccess.get_file_as_bytes(asset.path_join("burn-voxels.i32")).to_int32_array()
	var grid := Compute.new()
	if not grid.configure(meta, voxel):
		push_error("Could not start Burn GPU state")
		return false
	var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("fixture.json")))
	var checkpoint := 0
	for tick in 181:
		grid.step_tick(tick)
		if expected.event != null and tick == int(expected.event.tick):
			var p: Array = expected.event.position
			grid.ignite(Vector3(p[0], p[1], p[2]))
		if tick != int(expected.checkpoints[checkpoint].tick):
			continue
		var file: String = expected.checkpoints[checkpoint].file
		var want := FileAccess.get_file_as_bytes(folder.path_join(file)).to_int32_array()
		var got := grid.state_snapshot()
		if want != got:
			var cell_count := int(meta.dim[0]) * int(meta.dim[1]) * int(meta.dim[2])
			for i in mini(got.size(), want.size()):
				if got[i] != want[i]:
					@warning_ignore("integer_division")
					push_error("Burn %s tick %d first mismatch at %d (channel %d, cell %d): got %d wanted %d" %
						[folder.get_file(), tick, i, i / cell_count, i % cell_count, got[i], want[i]])
					break
			push_error("Burn voxel checkpoint differs at tick %d (%d / %d integers)" % [tick, got.size(), want.size()])
			grid.close()
			return false
		checkpoint += 1
	grid.close()
	print("Burn %s · %d exact 6-channel and ordered-set checkpoints · %d cells burnt at 6 s" %
		[folder.get_file(), checkpoint, int(expected.checkpoints[-1].burnt)])
	return true
