extends RefCounted
## Retail 8161D48/8100B3E: the object painter submits two additive
## billboards per mote. Never include these in the actor's capture/pick box.
const NativeProjection := preload("res://view/native_actor_shadow.gd")
const ADD := preload("res://shaders/native_corpse_add.gdshader")
const WAVE := [1.3452, 6.6458, 4.6646, 2.7472, 6.4337, 4.5351, 1.7371, 0.9962,
	2.5993, 3.9645, 2.3992, 1.7379, 2.8925, 0.0085, 6.7786, 5.5555]
const CORE_TINT := Color(0xbbbbbbff)
var material: ShaderMaterial
var _halo: ImageTexture
var _core: ImageTexture
var _count := 0
var _basis := NativeProjection.model_to_port()
var _billboard := NativeProjection.CAMERA.inverse()
var _wave := PackedFloat32Array(WAVE)
var _clock := PackedFloat32Array([0.0])

func configure(pak: Sacred.Pak, detail: int) -> void:
	_halo = _mount(pak, "PARTICLE_SPARK04.TGA")
	_core = _mount(pak, "PARTICLE_SPARK07.TGA")
	if _halo == null or _core == null:
		return
	_count = 3 if detail == 0 else (5 if detail == 1 else 8)
	material = ShaderMaterial.new()
	material.shader = ADD

static func _mount(pak: Sacred.Pak, name: String) -> ImageTexture:
	var ref := Sacred.TextureFormat.find_model_texture(pak, name)
	var image := Sacred.decode_texture(pak, ref, false) if ref >= 0 else null
	if image == null or image.is_empty():
		push_error("native loot sparkle missing owned texture: " + name)
		return null
	return ImageTexture.create_from_image(image)

func submit(item: RID, camera: Camera3D, rect: Rect2, scale: Vector2,
		mesh: MeshInstance3D, reference: int, elapsed_ms: int) -> void:
	var bounds := mesh.mesh.get_aabb()
	var center := mesh.global_transform * bounds.get_center()
	var pixel := _pixel_step(camera, center) * scale
	_clock[0] = ((reference * 100 + elapsed_ms) & 0xffffffff) * 0.0005000000237487257
	var t := _clock[0]
	for k in _count:
		var depth := _sin(t, k + 5, k + 7)
		var offset := Vector3(
			_sin(t, k + 11, k + 10) * (_sin(t, k + 12, k + 1) + 1.0),
			_sin(t, k + 8, k + 9) * (_sin(t, k + 6, k + 2) + 1.0),
			depth * (_sin(t, k + 3, k + 4) + 1.0)) * 5.0
		var screen := (camera.unproject_position(center + _basis * offset) - rect.position) * scale
		var half_size := pixel * (depth + 2.0)
		RenderingServer.canvas_item_add_texture_rect(item,
			Rect2(screen - pixel * Vector2(1.0, 4.0), 5.0 * pixel), _halo.get_rid(),
			false, _hue(_wave[(k + 5) & 15] - t))
		RenderingServer.canvas_item_add_texture_rect(item,
			Rect2(screen - half_size, 2.0 * half_size), _core.get_rid(), false, CORE_TINT)

func _pixel_step(camera: Camera3D, center: Vector3) -> Vector2:
	var origin := camera.unproject_position(center)
	return Vector2(camera.unproject_position(center + _basis * _billboard.x).x - origin.x,
		origin.y - camera.unproject_position(center + _basis * _billboard.y).y)

func _sin(t: float, frequency: int, shift: int) -> float:
	return sin(t * _wave[frequency & 15] + _wave[shift & 15])

static func _hue(phase: float) -> Color:
	# x87 frndint is ties-to-even, and 83CCE30 truncates the signed lane.
	var lo := floorf(phase)
	var nearest := lo if phase - lo == 0.5 and (int(lo) & 1) == 0 else floorf(phase + 0.5)
	var h := (phase - nearest) * 5.999899864196777
	var lane := int(h)
	var frac := h - lane
	var up := int(125.0 * frac)
	var down := int(125.0 * (1.0 - frac))
	var rgb := 0xffffff
	match lane:
		0: rgb = 125 | (up << 8)
		1: rgb = (125 << 8) | down
		2: rgb = (125 << 8) | (up << 16)
		3: rgb = (125 << 16) | (down << 8)
		4: rgb = (125 << 16) | up
		5: rgb = 125 | (down << 16)
	return Color(((rgb & 0xffffff) << 8) | 255)
