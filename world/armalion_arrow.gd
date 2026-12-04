extends RefCounted
## September 42F810, 449BB0 and 44A5F0 use distinct sight, speed and hit bounds.

const MoveCurve := preload("res://world/armalion_move_curve.gd")
const TYPE := 556
const RANGE := 828.0
const SIGHT_STEP := 10.0
const SPEED := 500.0
const LIFE := 10.0
const MODEL_CONTACT_SQUARED := 400.0

var _curve := MoveCurve.new()


func in_sight(from: Vector3, target: Vector3, passable: Callable) -> bool:
	if not from.is_finite() or not target.is_finite(): return false
	var delta := target - from
	var length := delta.length()
	if length <= 0.0 or length > RANGE: return false
	var step := delta * (SIGHT_STEP / length)
	var prior := Vector2i(-1, -1)
	for i in int(length / SIGHT_STEP):
		var point := from + step * i
		var cell := ground_cell(point)
		if cell == prior: continue
		if not passable.call(cell): return false
		prior = cell
	return true


func ground_cell(point: Vector3) -> Vector2i:
	return Movement.native_cell(Vector2i(_curve.unproject_base(Vector2(point.x, point.y))))

static func advance(position: Vector3, direction: Vector3, elapsed: float) -> Vector3:
	return position + direction * (SPEED * elapsed)


static func contacts_mesh(position: Vector3, intersection: Vector3) -> bool:
	return intersection.is_finite() and position.distance_squared_to(intersection) <= MODEL_CONTACT_SQUARED
