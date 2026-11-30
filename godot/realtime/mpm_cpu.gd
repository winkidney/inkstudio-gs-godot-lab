extends RefCounted
## Native C++ adapter for the Ink Soft Things MPM solver.

const EXTENSION := "res://realtime/.mpm_cpu/ink_mpm_cpu.gdextension"
const NATIVE_CLASS := &"InkMpmCpuState"
var _native: RefCounted


func _init() -> void:
	if not ClassDB.class_exists(NATIVE_CLASS) and FileAccess.file_exists(EXTENSION):
		GDExtensionManager.load_extension(EXTENSION)
	if ClassDB.class_exists(NATIVE_CLASS):
		_native = ClassDB.instantiate(NATIVE_CLASS) as RefCounted


func is_available() -> bool:
	return _native != null


func configure(rows: PackedFloat32Array, kinds: PackedInt32Array, solid: PackedFloat32Array) -> void:
	if not is_available():
		push_error("Build the C++ MPM extension with native/mpm_cpu/build.sh")
		return
	if not _native.call(&"configure", rows, kinds, solid):
		push_error("Invalid Soft Things rows, material kinds or grid")


func step_tick(ball_center: Vector3, ball_velocity: Vector3) -> void:
	if is_available() and not _native.call(&"step_tick", ball_center, ball_velocity):
		push_error("Invalid Soft Things ram position or velocity")


func read_rows() -> PackedFloat32Array:
	return _native.call(&"read_rows") if is_available() else PackedFloat32Array()


func poke(hit: Vector3, direction: Vector3) -> int:
	return _native.call(&"poke", hit, direction) if is_available() else 0
