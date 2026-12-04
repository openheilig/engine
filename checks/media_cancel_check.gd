extends "res://checks/check.gd"

const MediaCache := preload("res://formats/media_cache.gd")

func _init() -> void:
	super()
	allow_frames(6000)
	_exercise.call_deferred()

func _exercise() -> void:
	if OS.get_name() != "Linux":
		finish()
		return
	var cache := MediaCache.new()
	cache._started = Time.get_ticks_msec()
	var worker := Thread.new()
	if not expect(worker.start(cache._run.bind("sleep",PackedStringArray(["5"]))) == OK,"start a real process"): return
	await create_timer(0.25).timeout
	var cancelled_at := Time.get_ticks_msec()
	cache.cancel()
	while worker.is_alive(): await process_frame
	var result: Dictionary = worker.wait_to_finish()
	expect(result.get("error") == "media preparation cancelled" and Time.get_ticks_msec()-cancelled_at < 1500,
		"cancellation kills the owned child and returns without waiting for its five-second exit")
	finish()
