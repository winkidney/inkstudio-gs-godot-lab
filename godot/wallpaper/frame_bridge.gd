extends RefCounted
## Atomic latest-frame handoff through a private per-user tmpfs directory.

var _viewport: Viewport
var _path: String
var _last := 0
var _warned := false


func _init(viewport: Viewport, directory: String) -> void:
	_viewport = viewport
	_path = directory.path_join("frame.jpg")
	RenderingServer.frame_post_draw.connect(_publish)


func _publish() -> void:
	var now := Time.get_ticks_usec()
	if now - _last < 30000:
		return
	_last = now
	var frame := _viewport.get_texture().get_image()
	if frame == null or frame.is_empty():
		return
	var pending := _path + ".next"
	var err := frame.save_jpg(pending, 0.87)
	if err == OK:
		err = DirAccess.rename_absolute(pending, _path)
	if err != OK and not _warned:
		_warned = true
		push_warning("Wallpaper frame bridge write failed: " + error_string(err))
