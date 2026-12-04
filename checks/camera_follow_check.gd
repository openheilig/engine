extends "res://checks/check.gd"
## Opening/exit integer projection, half-step follow, teleport snap, and zoom framing.


func _init() -> void:
	# The real IsoCamera needs a live tree before get_viewport() answers, so
	# the body runs on the first processed frame. It is connected BEFORE
	# super() arms the failsafe so the two land on frame 1 in the order
	# body-then-failsafe; the failsafe still catches a body that dies
	# mid-run, which is the hang it exists for.
	process_frame.connect(_run, CONNECT_ONE_SHOT)
	super()



func _run() -> void:
	# The follow witness is a 1024x768 capture, not the headless root size.
	var reference := SubViewport.new()
	reference.size = Vector2i(1024, 768)
	root.add_child(reference)
	var cam := IsoCamera.new()
	reference.add_child(cam)
	cam.set_zoom_index(1)   # the 1.0 step: one world unit per screen pixel

	var s: float = cam.zoom_scale()
	expect(is_equal_approx(s, 1.0), "zoom step 1 must be scale 1.0 for this check's pixel arithmetic")

	# 1) First follow settles directly on the target (retail's first world
	#    frame is already centred on the hero; nothing eases in).
	cam.follow_world(Vector2i(173688, 134781))
	expect(Vector2(cam.position.x, cam.position.y) == Vector2(34799, -137951),
		"native opening projects raw integer XY without the inspection offset")

	var approach := Vector2i(173765, 135050)
	cam.follow_world(approach)
	expect(Vector2i(cam.position.x, cam.position.y) == Vector2i(34713, -138028),
		"ordinary follow takes one integer half-step, not a teleport")
	for i in 24:
		cam.follow_world(approach)
	expect(Vector2i(cam.position.x, cam.position.y) == Vector2i(34628, -138105),
		"settled follow retains the native one-unit deadband at the novice")

	var far := Vector2i(176371, 132098)
	cam.follow_world(far)
	expect(Vector2i(cam.position.x, cam.position.y) == Vector2i(39598, -137951),
		"teleport-sized jump snaps to the projected origin")
	cam.set_zoom_index(2)
	cam.follow_world(far)
	expect(Vector2i(cam.position.x, cam.position.y) == Vector2i(39598, -137952),
		"far zoom rounds the native origin to the next even pixel")

	# Fresh camera for the exit winddown / independent-axis half-step witnesses.
	cam.free()
	cam = IsoCamera.new()
	reference.add_child(cam)
	cam.set_zoom_index(1)
	cam.follow_world(Vector2i(173688, 134781))
	cam.follow_world(Vector2i(173580, 137355))
	cam.follow_world(Vector2i(173581, 137357))
	expect(Vector2(cam.position.x, cam.position.y) == Vector2(32400, -139054),
		"native last-unit winddown retains the previous integer camera origin")
	cam.follow_world(Vector2i(173680, 137355))
	expect(Vector2(cam.position.x, cam.position.y) == Vector2(32445, -139076),
		"ordinary follow halves each signed projected axis independently")
	cam.set_zoom_index(2)
	cam.follow_world(Vector2i(173680, 137355))
	expect(int(cam.position.x) % 2 == 0 and int(cam.position.y) % 2 == 0,
		"wide projection sits on the even native grid")

	reference.free()
	_check_wheel_framing()
	finish(0)


func _check_wheel_framing() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1024, 768)
	root.add_child(vp)
	var cam := IsoCamera.new()
	vp.add_child(cam)
	cam.set_zoom_index(1)
	for dimensions in [Vector2i(1024, 768), Vector2i(2880, 1800)]:
		vp.size = dimensions
		# The same stop after a resize must keep the same world in frame.
		for step: Array in [[0, 768], [MOUSE_BUTTON_WHEEL_UP, 384], [MOUSE_BUTTON_WHEEL_UP, 384],
				[MOUSE_BUTTON_WHEEL_DOWN, 768], [MOUSE_BUTTON_WHEEL_DOWN, 1536],
				[MOUSE_BUTTON_WHEEL_DOWN, 1536], [MOUSE_BUTTON_WHEEL_UP, 768]]:
			if step[0] != 0:
				var event := InputEventMouseButton.new()
				event.button_index = step[0]
				event.position = Vector2(vp.size) * 0.5
				event.pressed = true
				vp.push_input(event, true)
				event.pressed = false
				vp.push_input(event, true)
			var height := cam.project_position(Vector2.ZERO, 1).y - cam.project_position(Vector2(0, vp.size.y), 1).y
			expect(is_equal_approx(height, float(step[1])), "wheel framing at %s: expected %s visible world units, got %.2f" % [dimensions, step[1], height])
	vp.free()
