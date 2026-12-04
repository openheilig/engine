extends RefCounted
## 844CA12/844D194: one indexed ripple mesh in two texture passes; two
## elliptical quads use different destination factors in the same floor slot.
const Source := preload("res://world/native_stargate.gd")
const WIDTH := 20
const HEIGHT := 34
const LIGHT := Vector3(0.66666669, -0.66666669, 0.33333334)
const WHIRL_PHASES := [0.0, 1.5707964, 4.712389, 3.1415927]
var _textures: Array[ImageTexture] = []
var _indices := PackedInt32Array()
var _uv := PackedVector2Array()
var _radius := PackedFloat32Array()
var _inverse_radius := PackedFloat32Array()
var _mask := PackedByteArray()
var _shade := PackedByteArray()
var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _quad_indices := PackedInt32Array([0, 1, 2, 2, 1, 3])
var _quad_uv := PackedVector2Array([Vector2(0, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)])
var _alpha := [PackedColorArray([Color(1, 1, 1, 143.0 / 255)]), PackedColorArray([Color(1, 1, 1, 175.0 / 255)])]
var _add := CanvasItemMaterial.new()


func _init(images: Array[Image]) -> void:
	for image: Image in images: _textures.append(ImageTexture.create_from_image(image))
	_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var size := WIDTH * HEIGHT
	_uv.resize(size)
	_radius.resize(size)
	_inverse_radius.resize(size)
	_mask.resize(size)
	_shade.resize(size)
	_points.resize(size)
	_colors.resize(size)
	var float_bits := PackedByteArray([0, 0, 0, 0])
	for y in HEIGHT:
		for x in WIDTH:
			var i := x + y * WIDTH
			_uv[i] = Vector2(x * 0.030303031, 1.0 - y * 0.030303031)
			var d := Vector2(x - 9.5, y - 17.0)
			var squared := d.length_squared()
			float_bits.encode_float(0, squared)
			float_bits.encode_u32(0, 1597463007 - (float_bits.decode_u32(0) >> 1))
			var guess := float_bits.decode_float(0)
			_radius[i] = squared * guess * (1.5 - squared * 0.5 * guess * guess)
			_inverse_radius[i] = 1.0 / _radius[i]
			var cap_y := y - 10 if y < 10 else (y - 24 if y > 23 else 0)
			_mask[i] = clampi(int((10.0 - Vector2(d.x, cap_y).length()) * 3.2), 0, 15)
			if x < WIDTH - 1 and y < HEIGHT - 1:
				_indices.append_array(PackedInt32Array([i, i + WIDTH, i + 1, i + 1, i + WIDTH, i + WIDTH + 1]))


func draw(item: RID, effect: Dictionary, project: Callable, additive: RID) -> Dictionary:
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_clear(additive)
	for layer: RID in [item, additive]:
		RenderingServer.canvas_item_set_default_texture_filter(layer, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
		RenderingServer.canvas_item_set_default_texture_repeat(layer, RenderingServer.CANVAS_ITEM_TEXTURE_REPEAT_DISABLED)
	RenderingServer.canvas_item_set_material(additive, _add.get_rid())
	var state: Dictionary = effect["state"]
	var motion: Vector4 = state["motion"]
	var frames: Vector4i = state["frames"]
	var scale := sin(1.5707964 * float(state["ramp"]))
	if scale <= 0.0: return {"ok": true}
	var origin: Vector3 = effect["position"] + Vector3(0, 0, 95)
	for y in HEIGHT:
		for x in WIDTH:
			var i := x + y * WIDTH
			var radius := _radius[i]
			var slope := sin(radius - motion.y) * _inverse_radius[i]
			var normal := Vector3(-(x - 9.5) * slope, -1, -(y - 17.0) * slope).normalized()
			_shade[i] = clampi(int((normal.dot(LIGHT) + 1.0) * 127.9), 0, 255)
			_points[i] = project.call(origin + scale * Vector3((x - 10) * 6.0, 5.0 * cos(2.0 * radius - motion.y), (y - 17) * 6.0))
	if frames.z > 0: _map_pass(item, frames.x, frames.z)
	if frames.w > 0: _map_pass(item, frames.y, frames.w)
	for corner in 4:
		var phase: float = WHIRL_PHASES[corner]
		_quad[corner] = project.call(origin + scale * Vector3(sin(motion.z + phase) * 125.0, 0, cos(motion.z + phase) * 220.0))
	RenderingServer.canvas_item_add_triangle_array(item, _quad_indices, _quad, _alpha[0], _quad_uv,
		PackedInt32Array(), PackedFloat32Array(), _textures[16].get_rid())
	for corner in 4:
		var phase: float = WHIRL_PHASES[corner]
		_quad[corner] = project.call(origin + scale * Vector3(sin(motion.w + phase) * 125.0, 0, cos(motion.w + phase) * 220.0))
	RenderingServer.canvas_item_add_triangle_array(additive, _quad_indices, _quad, _alpha[1], _quad_uv,
		PackedInt32Array(), PackedFloat32Array(), _textures[17].get_rid())
	return {"ok": true}


func _map_pass(item: RID, texture: int, weight: int) -> void:
	for i in _colors.size():
		var light := float(_shade[i]) / 255.0
		_colors[i] = Color(light, light, light, float(int(_mask[i] * weight * 1.1333333)) / 255.0)
	RenderingServer.canvas_item_add_triangle_array(item, _indices, _points, _colors, _uv,
		PackedInt32Array(), PackedFloat32Array(), _textures[texture].get_rid())
