extends "res://checks/check.gd"
## Exact LGP scene origins from the ready opening and settled novice approach.
## The synthetic transition also exercises the bounded half-distance update.


func _init() -> void:
	# The real IsoCamera needs a live tree before get_viewport() answers, so
	# the body runs on the first processed frame. It is connected BEFORE
	# super() arms the failsafe so the two land on frame 1 in the order
	# body-then-failsafe; the failsafe still catches a body that dies
	# mid-run, which is the hang it exists for.
	process_frame.connect(_run, CONNECT_ONE_SHOT)
	super()



func _run() -> void:
	var cam := IsoCamera.new()
	root.add_child(cam)
	cam.set_zoom_index(1)   # the 1.0 step: one world unit per screen pixel

	var s: float = cam.zoom_scale()
	expect(is_equal_approx(s, 1.0), "zoom step 1 must be scale 1.0 for this check's pixel arithmetic")
	# 1) First follow settles directly on the target (retail's first world
	#    frame is already centred on the hero; nothing eases in).
	cam.follow_world(Vector2i(173688, 134781))
	expect(Vector2(cam.position.x, cam.position.y) == Vector2(34799, -137951),
		"follow uses the integer retail scene origin for the actual Seraphim spawn")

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

	finish(0)
