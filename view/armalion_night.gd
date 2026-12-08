extends CanvasLayer
## 459610 / 46F310: a 64×48 ARGB4444 texture, sampled every 16 native
## pixels. Darkness is a foreground view pass, not a terrain material tint.
const SIZE := Vector2i(64, 48)
const MID := Vector2i(512, 384)
var _screen := TextureRect.new()
var _image := ImageTexture.new()
var _origin := Vector2i(-1, -1)
var _creatures: Array[Vector3i] = []
var _publication := Vector3i(-1, -1, -1)
var _mounted := false
var _dungeon := false
var _scale := 1.0


func _ready() -> void:
	layer = 1
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_screen.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.hide()


func present(december: bool, darkness: int, floor: ArmalionFloorView, camera: Camera3D,
		creatures: Array[Vector3i], dungeon := false) -> void:
	if darkness == 0:
		_screen.hide()
		return
	var state := floor.armalion_light_publication()
	if state.x < 0:
		_screen.hide()
		return
	var origin := Vector2i(int(camera.global_position.x * 2.0), int(-camera.global_position.y * 2.0)) - MID
	var scale := 384.0 / camera.size if december else 1.0
	if not _mounted or state != _publication or origin != _origin or creatures != _creatures \
			or dungeon != _dungeon or scale != _scale:
		var lights := floor.armalion_lights(origin, scale)
		_scale = scale
		# September's viewport halves the source byte before 459550 squares it.
		# December's foreground producers register placed lights only.
		if not december:
			for i in lights.size(): lights[i].z >>= 1
			for light in creatures:
				if lights.size() >= 1024: break
				lights.append(light - Vector3i(origin.x, origin.y, 0))
		var image := Image.create_from_data(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8, mask(december, lights, dungeon))
		if _mounted:
			_image.update(image)
		else:
			_image.set_image(image)
			_screen.texture = _image
			_mounted = true
		_publication = state
		_origin = origin
		_creatures = creatures
		_dungeon = dungeon
	_screen.modulate.a = float(darkness) / 255.0
	_screen.show()


static func mask(december: bool, lights: Array[Vector3i], dungeon := false) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(SIZE.x * SIZE.y * 4)
	var index := 0
	var base := 12 if dungeon else (11 if december else 10)
	var minimum := 0 if dungeon else (2 if december else 4)
	var halo := 65536 if december and not dungeon else 32768
	var shift := 9 if december and not dungeon else 8
	var falloff := 12 if dungeon else (9 if december else 8)
	for y in SIZE.y:
		for x in SIZE.x:
			var alpha := base
			for light: Vector3i in lights:
				var dx := 16 * x - light.x
				var dy := 16 * y - light.y
				if december: dy *= 2
				var delta := dx * dx + dy * dy - light.z * light.z
				if delta < 0:
					alpha = minimum
				elif delta < halo:
					alpha -= ((128 - (delta >> shift)) * falloff) >> 7
			result[index + 2] = 17 if december and not dungeon else 0
			result[index + 3] = maxi(minimum, alpha) * 17
			index += 4
	return result
