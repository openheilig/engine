extends "res://checks/check.gd"
## Rendered consumer regression, no retail resources or image outputs.
## Run with a graphical renderer and --fixed-fps 60. Uses the actual IsoCamera
## Input.get_vector consumer, not an input-recorder/mock or a parser assertion.

class CameraHost extends Node:
	func _await_settled() -> bool:
		await RenderingServer.frame_post_draw
		return is_instance_valid(self)

func _init() -> void:
	super()
	allow_frames(5000)
	_exercise.call_deferred()

func _exercise() -> void:
	var host := CameraHost.new()
	root.add_child(host)
	var camera := IsoCamera.new()
	host.add_child(camera)
	camera.current = true
	camera.look_at_cell(Vector2(1000.0, 1000.0))
	var initial := camera.position
	var result: Dictionary = await Drive.run(host,
		["--drive=0 key iso_right 10", "--drive-clock=frames"])
	expect(result["ok"], "a valid held-action drive must finish")
	expect(camera.position.x > initial.x,
		"a 10ms hold dispatched on the first 17ms frame must reach the real camera consumer")
	expect(not Input.is_action_pressed(&"iso_right"),
		"the held action must be released before the timeline returns")
	host.queue_free()
	finish()
