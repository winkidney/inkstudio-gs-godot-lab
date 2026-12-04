extends SceneTree

const HeadPose := preload("res://wallpaper/head_pose.gd")


func _initialize() -> void:
	var p := HeadPose.new()
	var now := Time.get_ticks_msec()
	var msg := {"v": 1, "session": "1234567890abcdef", "seq": 1, "valid": true,
		"x": 0.5, "y": 0, "z": 0, "yaw": 1, "pitch": 0}
	p.ingest(JSON.stringify(msg).to_utf8_buffer(), now)
	p.update(1)
	var ok := absf(p.pose.x - 0.7) < 0.001
	msg.x = -1
	p.ingest(JSON.stringify(msg).to_utf8_buffer(), now)
	p.update(1)
	ok = ok and absf(p.pose.x - 0.7) < 0.001
	msg.seq = 2
	msg.x = -2
	p.ingest(JSON.stringify(msg).to_utf8_buffer(), now)
	p.update(1)
	ok = ok and absf(p.pose.x - 0.7) < 0.001
	msg.seq = 3
	msg.x = -0.5
	p.ingest(JSON.stringify(msg).to_utf8_buffer(), now - 301)
	p.update(1)
	ok = ok and p.pose.length() < 0.001
	print("Wallpaper pose protocol: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
