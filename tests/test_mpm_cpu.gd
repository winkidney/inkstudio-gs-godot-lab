extends SceneTree

# Run with Godot --headless --path godot --script tests/test_mpm_cpu.gd.
func _initialize() -> void:
	call_deferred("_check")


func _check() -> void:
	if not ResourceLoader.exists("res://realtime/mpm_cpu.gd"):
		_fail("Missing native MPM adapter")
		return
	var solver: RefCounted = load("res://realtime/mpm_cpu.gd").new()
	if not solver.is_available():
		_fail("Build the MPM GDExtension before running this test")
		return
	var rows := PackedFloat32Array([
		0.02, 0, 0, -5, 0, 0.02, 0, 2, 0, 0, 0.02, 0,
		0.3, 0.2, 0.4, 0.75, 0, 0, 0, 0,
	])
	var solid := PackedFloat32Array()
	solid.resize(69 * 27 * 33 * 4)
	solver.configure(rows, PackedInt32Array([0]), solid)
	var original: PackedFloat32Array = solver.read_rows()
	if original != rows:
		_fail("A fresh solver must expose its original draw rows")
		return
	solver.step_tick(Vector3(-1.8, 3.7, 0), Vector3.ZERO)
	var next: PackedFloat32Array = solver.read_rows()
	if next.size() != rows.size() or next[7] < 1.99 or next[7] >= 2.0:
		_fail("One 30 Hz tick must lower the freely falling jelly")
		return
	if not is_equal_approx(next[3], rows[3]) or next.slice(12, 20) != rows.slice(12, 20):
		_fail("A vertical fall must preserve x and the authored material")
		return
	if original != rows:
		_fail("A previously returned draw buffer must not alias solver state")
		return
	print("MPM CPU GDExtension exposes stable rows and advances gravity at 30 Hz")
	quit()


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
