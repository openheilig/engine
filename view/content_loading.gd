extends Node
## Exact profile hashing runs on one owned worker with private file cursors.
## Nothing mounts or constructs gameplay until the main thread joins it. The
## retail GFXSTARTUP screen (view/retail_loading_screen.gd) covers the wait.
const Profile := preload("res://formats/mod_manifest.gd")
var _worker: Thread

func prepare(install: String, roots: Array[String]) -> RefCounted:
	# Batch/CI quit-after counts frames; preserve its synchronous startup contract.
	if DisplayServer.get_name() == "headless":
		return Profile.new(install, roots)
	_worker = Thread.new()
	var error := _worker.start(_build_profile.bind(install, roots))
	if error != OK:
		push_error("content verification worker: %s" % error_string(error))
		_worker = null
		return null
	while _worker.is_alive():
		await get_tree().process_frame
		if not is_inside_tree():
			return null
	var result: RefCounted = _worker.wait_to_finish()
	_worker = null
	return result

static func _build_profile(install: String, roots: Array[String]) -> RefCounted:
	return Profile.new(install, roots)

func _exit_tree() -> void:
	# The worker never reads this node or the active scene tree. Join every exit
	# path before its owner disappears; do not abandon a hashing task on quit.
	if _worker != null:
		_worker.wait_to_finish()
		_worker = null
