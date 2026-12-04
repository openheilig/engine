extends RefCounted
## December 4BADB0 / 4BBB30: shortest turn arc followed by its exit tangent.
## Inputs are already in native curve space. The caller owns elapsed distance.

const PI32 := 3.1415927410125732
const HALF_PI32 := 1.5707963705062866
const TAU32 := 6.2831854820251465
const LATTICE_X := 0.8944271802902222
const LATTICE_Y := 0.4472135901451111
const VIEW_Y := -0.4472135901451111
const INV_VIEW_Y := -2.2360680103302

var _radius := 0.0
var _sign := 1.0
var _start_angle := 0.0
var _arc_length := 0.0
var _center := Vector2.ZERO
var _exit := Vector2.ZERO
var _heading := Vector2.RIGHT
var _float32 := PackedFloat32Array([0.0])


func bind(origin: Vector2, facing: float, requested: float, radius: float) -> bool:
	if not origin.is_finite() or not is_finite(facing) or not is_finite(requested) \
			or not is_finite(radius) or radius <= 0.0:
		return false
	var from := _f32(facing)
	var toward := _f32(requested)
	var size := _f32(radius)
	if not is_finite(from) or not is_finite(toward) or not is_finite(size) or size <= 0.0:
		return false
	var turn := _wrap(_f32(toward - from))
	_sign = 1.0 if turn <= PI32 else -1.0
	_radius = size
	_arc_length = _f32((turn if _sign > 0.0 else _wrap(_f32(from - toward))) * _radius)
	_start_angle = _wrap(_f32(from - _sign * HALF_PI32))
	_center = origin + _unit(from + _sign * HALF_PI32) * _radius
	_heading = _unit(toward)
	_exit = origin if from == toward else _center + _unit(
		_f32(_start_angle + _sign * _arc_length / _radius)) * _radius
	return true


## x/y are the point, z/w are its unit tangent.
func sample(distance: float) -> Vector4:
	var progress := _f32(distance)
	if progress >= _arc_length:
		var point := _exit + _heading * _f32(progress - _arc_length)
		return Vector4(point.x, point.y, _heading.x, _heading.y)
	var angle := _start_angle + _sign * progress / _radius
	# 4BBBAF saves a float32 copy; the sine receives the unrounded value.
	var y := _f32(sin(angle))
	var x := _f32(cos(_f32(angle)))
	return Vector4(_center.x + x * _radius, _center.y + y * _radius, -_sign * y, _sign * x)


## Minimum distance to the bounded 49A0C0 sweep centerline (arc, then tangent).
func sweep_distance_squared(point: Vector2, start: float, end: float) -> float:
	var first := sample(start)
	var last := sample(end)
	var nearest := minf(point.distance_squared_to(Vector2(first.x, first.y)),
		point.distance_squared_to(Vector2(last.x, last.y)))
	if start < _arc_length:
		var offset := point - _center
		var phase := fposmod(_sign * (offset.angle() - _start_angle), TAU)
		if phase >= start / _radius and phase <= minf(end, _arc_length) / _radius:
			var radial_error := offset.length() - _radius
			nearest = minf(nearest, radial_error * radial_error)
	if end > _arc_length:
		var along := clampf((point - _exit).dot(_heading), maxf(start - _arc_length, 0.0), end - _arc_length)
		nearest = minf(nearest, point.distance_squared_to(_exit + _heading * along))
	return nearest


## 42A407–42A47B stores each frame increment before accumulating and clamping.
func advance_distance(progress: float, elapsed: float, speed: float, stop_at: float) -> float:
	var increment := _f32(_f32(elapsed) * _f32(speed))
	var next := _f32(_f32(progress) + increment)
	return minf(next, _f32(stop_at)) if is_finite(next) else progress


## 48F420/490020 use the fixed ±267/±200 motion projection, not screen zoom.
func project_base(world: Vector2) -> Vector2:
	var sx := _f32(LATTICE_X * world.x - _f32(LATTICE_X * world.y))
	var sy := _f32(LATTICE_Y * world.x + _f32(LATTICE_Y * world.y))
	var u := _f32(sx * 534.0 / 1024.0)
	var v := _f32(sy * 400.0 / 768.0)
	return Vector2(_f32(VIEW_Y * u) * INV_VIEW_Y, v * INV_VIEW_Y)


## 490480/48F510 keep the intermediate float stores; 423A40 truncates later.
func unproject_base(point: Vector2) -> Vector2:
	var sx := _f32(point.x * 1024.0 / 534.0)
	var sy := _f32(_f32(point.y * VIEW_Y) * 768.0 / 400.0)
	return Vector2((_f32(sx * LATTICE_Y) + sy * LATTICE_X) * 1.25,
		(_f32(sy * LATTICE_X) - sx * LATTICE_Y) * 1.25)


func _f32(value: float) -> float:
	_float32[0] = value
	return _float32[0]


func _wrap(angle: float) -> float:
	return _f32(fposmod(angle, TAU32)) if angle < 0.0 or angle > TAU32 else angle


static func _unit(angle: float) -> Vector2:
	return Vector2(cos(angle), sin(angle))
