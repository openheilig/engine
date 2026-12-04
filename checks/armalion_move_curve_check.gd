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
	for row: Array in [
		[Vector2(221558, 334900), Vector2(-52866.08203125, -289821.875), Vector2i(221558, 334899)],
		[Vector2(221558, 334934), Vector2(-52881.9375, -289839.5625), Vector2i(221557, 334933)],
		[Vector2(-601, 907), Vector2(-703.3760986328125, -159.37498474121094), Vector2i(-600, 906)],
	]:
		var projected := curve.project_base(row[0])
		expect(projected == row[1] and Vector2i(curve.unproject_base(projected)) == row[2],
			"the fixed December projection and signed world truncation disagree at %s" % str(row[0]))
	expect(curve.advance_distance(0.0, 1.0 / 60.0, 44.11, 25.0) == 0.7351667284965515 \
		and curve.advance_distance(24.0, 0.025, 44.11, 25.0) == 25.0,
		"the distance tick retains the native float32 increment and clamps at the stop")
	expect(curve.advance_distance(0.0, 1.0e300, 44.11, 25.0) == 0.0,
		"an unrepresentable frame cannot jump to the stop")
	finish()


func _near(a: Vector4, b: Vector4) -> bool:
	return (a - b).length() < 0.0001
