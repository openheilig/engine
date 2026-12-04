extends Node2D
## September FX_PLONG: original texture, CRT draws and shrinking/bouncing quads.

const COUNT := preload("res://world/armalion_bootstrap.gd").PLACEMENT_PARTICLE_COUNT
const LIFETIME := 3.0
const PALETTE := [Color8(255, 31, 79), Color8(255, 79, 0), Color8(255, 31, 31), Color8(255, 31, 79)]
static var _uv := PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN])
static var _colors := PackedColorArray(PALETTE)
var _positions := PackedVector3Array()
var _velocities := PackedVector3Array()
var _corners := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _camera: Camera3D
var _texture: Texture2D
var _origin: Vector3
var _age := 0.0
var _seed := 0


func start(camera: Camera3D, texture: Texture2D, origin: Vector3, seed: int) -> void:
	_camera = camera
	_texture = texture
	_origin = origin
	_seed = seed
	_positions.resize(COUNT)
	_velocities.resize(COUNT)
	for i in COUNT:
		_positions[i] = Vector3(_draw_random() * 14.0 - 7.0, _draw_random() * 14.0 - 7.0, _draw_random() * 60.0)
		_velocities[i] = Vector3(sin(_draw_random() * 6.28000020980835) * 10.0,
			cos(_draw_random() * 6.28000020980835) * 10.0, _draw_random() * 20.0 - 10.0)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME or not is_instance_valid(_camera):
		queue_free()
		return
	for i in COUNT:
		var velocity := _velocities[i]
		var at := _positions[i] + velocity * delta
		velocity.z -= 200.0 * delta
		if at.z <= 0 and velocity.z < 0: velocity.z *= -0.8999999761581421
		_positions[i] = at
		_velocities[i] = velocity
	queue_redraw()


func _draw() -> void:
	if _texture == null or not is_instance_valid(_camera): return
	var half := (30.0 - 10.0 * _age) * 0.5 * get_viewport_rect().size.y / _camera.size
	var scale := 12.0 / Movement.CELL_TO_WORLD
	for at: Vector3 in _positions:
		var projected := Vector3((at.x - at.y) * scale * 2.0, -(at.x + at.y) * scale + at.z * scale * 2.0, 0.0)
		var center := _camera.unproject_position(_origin + projected)
		_corners[0] = center + Vector2(-half, -half)
		_corners[1] = center + Vector2(half, -half)
		_corners[2] = center + Vector2(half, half)
		_corners[3] = center + Vector2(-half, half)
		draw_polygon(_corners, _colors, _uv, _texture)


func _draw_random() -> float:
	_seed = (214013 * _seed + 2531011) & 0xffffffff
	return float((_seed >> 16) & 0x7fff) / 32767.0
