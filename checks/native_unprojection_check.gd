extends "res://checks/check.gd"

const Native = preload("res://view/native_actor_shadow.gd")

func _init() -> void:
	super()
	# LGP 0x080D78BA multiplies by the float32 reciprocal of 768.
	# Replacing it with a double division changes large-coordinate rounding,
	# which also rotates the difference between two nearby projected points.
	var point := Vector2(173474, 134834)
	var origin := Native.lattice_to_native(point)
	expect(origin == Vector2(18022.82421875, 160577.09375),
		"native unprojection lost its float32 reciprocal rounding")
	var heading := Movement.heading_from_degrees(-30.0)
	var basis := Native.actor_basis(Vector2i(point), heading, Vector3.ONE)
	expect(basis.x.distance_to(Vector3(0.60335255, -0.79747456, 0)) < 0.000001,
		"large-coordinate cancellation rotated the native object heading")
	var bone := Vector3(100, -30, 40)
	var horse := Vector2i(80, 120)
	expect(Native.anchored_dismount_position(bone, horse, false) == Vector2(1, -212),
		"ordinary release projects the elevated bone and truncates negative coordinates toward zero")
	expect(Native.anchored_dismount_position(bone, horse, true) == Vector2(horse),
		"special release uses the horse's exact coordinates instead of the projected socket")
	expect(Native.anchored_dismount_position(Vector3.INF, horse, true) == Vector2.INF,
		"a missing bone does not qualify the named-anchor branch")
	finish()
