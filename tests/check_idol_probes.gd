extends SceneTree
## Recreate the cold-path GPU body payload from the Ink fixture's authored row IDs.
## Invoke with --headless --path godot --script <absolute script path> -- <probes.json>.

const Idol := preload("res://realtime/ink_idol.gd")
const Compute := preload("res://realtime/ink_idol_compute.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not FileAccess.file_exists(args[0]):
		push_error("Expected the pinned Ink probes.json fixture")
		quit(2)
		return
	var fixture = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var geometry := FileAccess.get_file_as_bytes("res://assets/s12/idol-rest.f32").to_float32_array()
	if not fixture is Array or fixture.is_empty() or geometry.is_empty():
		push_error("Expected the exported Idol rest rows and a nonempty probe fixture")
		quit(2)
		return
	var idol := Idol.new()
	idol._geometry = geometry
	idol._owners.resize(geometry.size() / 16)
	var passed := 0
	for row: Dictionary in fixture:
		var ids := PackedInt32Array(row["ids"])
		if row["ids"].max() >= geometry.size() / 16:
			continue # Fresh cut-face rows are not part of the static rest asset.
		idol._owned_ids.clear()
		idol._bodies.clear()
		idol._spawn(ids, Vector3.ZERO, Vector3.ZERO, -1.0, 0)
		var count := int(idol._bodies[25])
		var actual := PackedFloat32Array()
		for i in count:
			var off := Compute.CONTACTS_OFFSET + 20 + i * 4
			actual.append_array(idol._bodies.slice(off, off + 3))
		if actual.to_byte_array() != PackedFloat32Array(row["points"]).to_byte_array():
			push_error("Idol rubble changed its ordered support probes for row %d" % ids[0])
			quit(1)
			return
		passed += 1
	if passed == 0:
		push_error("No authored rest rubble probes were verified")
		quit(2)
		return
	print("Idol authored probes: %d exact Float32 payloads" % passed)
	quit()
