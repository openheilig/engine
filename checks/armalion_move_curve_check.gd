extends "res://checks/check.gd"

const NativeCurve := preload("res://world/armalion_move_curve.gd")


func _init() -> void:
	super()
	var curve := NativeCurve.new()
	expect(curve.bind(Vector2(10, 20), 0.0, PI * 0.5, 8.0), "bind an admitted counterclockwise quarter-turn")
	expect(curve.sample(0.0).is_equal_approx(Vector4(10, 20, 1, 0)), "the arc starts at the original body pose")
	var halfway := curve.sample(2.0 * PI)
	expect(_near(halfway, Vector4(15.656854, 22.343146, 0.707107, 0.707107)),
		"the first leg follows a circle rather than interpolating headings or positions")
	expect(_near(curve.sample(4.0 * PI + 6.0), Vector4(18, 34, 0, 1)),
		"distance beyond the arc follows the exit tangent")
	expect(curve.bind(Vector2.ZERO, 0.0, -PI * 0.5, 8.0)
		and _near(curve.sample(4.0 * PI + 6.0), Vector4(8, -14, 0, -1)),
		"the negative turn mirrors the center, arc and tangent")
	expect(curve.bind(Vector2(5, 7), 0.0, 0.0, 8.0)
		and curve.sample(9.0) == Vector4(14, 7, 1, 0), "equal headings stay on the original straight leg")
	expect(curve.bind(Vector2.ZERO, deg_to_rad(350), deg_to_rad(10), 8.0), "bind a positive turn across zero")
	var across := curve.sample(8.0 * deg_to_rad(10))
	expect(absf(across.z - 1.0) < 0.00001 and absf(across.w) < 0.00001,
		"the native positive wrap uses the short arc across zero")
	expect(not curve.bind(Vector2.INF, 0.0, 0.0, 0.0) and curve.sample(8.0 * deg_to_rad(10)) == across,
		"an invalid rebind cannot replace the admitted curve")
	finish()


func _near(a: Vector4, b: Vector4) -> bool:
	return (a - b).length() < 0.0001
