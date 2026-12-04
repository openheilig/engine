class_name RetailCursor
extends CanvasLayer
## 83C245A / 83C14C8: one software image, full 64px quad, signed offsets.
## Held images replace the world pointer; admission glow never applies to them.
const MAIN := "MOUSE_MAIN.TGA"
const NAME := MAIN
const NAME_FIELD := 32
const SIZE := 32
const OFFSETS := {"MOUSE_DIRNW.TGA": Vector2(0, 0), "MOUSE_DIRN.TGA": Vector2(-16, 0),
	"MOUSE_DIRNE.TGA": Vector2(-32, 0), "MOUSE_DIRW.TGA": Vector2(0, -16),
	"MOUSE_DIRE.TGA": Vector2(-40, -16), "MOUSE_DIRSW.TGA": Vector2(0, -32),
	"MOUSE_DIRS.TGA": Vector2(-16, -40), "MOUSE_DIRSE.TGA": Vector2(-32, -32),
	"MOUSE_PUSHPIN.TGA": Vector2(-16, -16)}

var current_name := ""
var texture: Texture2D
var image_size := Vector2(64, 64)
var image_offset := Vector2.ZERO
var glowing := false
var held := false
var missing := PackedStringArray()
var _pak: Sacred.Pak
var _images: Dictionary = {}
var _names: Dictionary = {}
var _canvas := Control.new()
var _glow := Control.new()
var _mouse_mode := Input.MOUSE_MODE_VISIBLE
var _owns_pointer := false

func _init() -> void:
	# Godot reserves layer1024 for embedded windows; the pointer stays above.
	layer = 1025
	process_mode = Node.PROCESS_MODE_ALWAYS
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = additive
	_canvas.draw.connect(_draw_image)
	_glow.draw.connect(_draw_glow)
	add_child(_canvas)
	_canvas.add_child(_glow)

func _ready() -> void:
	get_viewport().size_changed.connect(rescale)
	rescale()

func rescale() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x > 0.0 and viewport_size.y > 0.0:
		# Scale the artwork about the pointer, never the pointer coordinates.
		_canvas.scale = RetailChrome.reference_canvas(viewport_size).get_scale() \
			* get_window().content_scale_factor


func configure(pak: Sacred.Pak) -> bool:
	_pak = pak
	if pak == null or not pak.is_open():
		return false
	select(MAIN, false)
	if texture == null:
		return false
	if DisplayServer.get_name() != "headless" and not _owns_pointer:
		_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		_owns_pointer = true
	return true

func _exit_tree() -> void:
	if _owns_pointer:
		Input.mouse_mode = _mouse_mode

func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		move_to(event.position)

func move_to(pointer: Vector2) -> void:
	_canvas.position = pointer

func _image(id: int) -> Texture2D:
	if id <= 0 or id >= _pak.count():
		return null
	if not _images.has(id):
		var image := Sacred.decode_texture(_pak, id)
		_images[id] = ImageTexture.create_from_image(image) if image != null else null
	return _images[id]

func select(name: String, admitted: bool) -> void:
	name = name.to_upper()
	if not _names.has(name):
		_names[name] = Sacred.TextureFormat.find_model_texture(_pak, name)
	var next := _image(int(_names[name]))
	# 80BD654 keeps the base image when a contextual name lookup returns zero.
	if next == null and name != MAIN:
		if not name in missing:
			missing.append(name)
			push_warning("RetailCursor: unavailable retail image " + name)
		name = MAIN
		next = _image(int(_names.get(MAIN, -1)))
	_set_image(next, Vector2(64, 64), OFFSETS.get(name, Vector2.ZERO), admitted, false)
	current_name = name

func hold(image: Dictionary) -> void:
	var next: Texture2D = image.get("texture")
	if image.has("id"):
		next = _image(int(image["id"]))
	_set_image(next, image["size"], image["offset"], false, true)
	current_name = ""

func _set_image(next: Texture2D, size: Vector2, offset: Vector2,
		admitted: bool, carrying: bool) -> void:
	if texture == next and image_size == size and image_offset == offset \
			and glowing == admitted and held == carrying:
		return
	texture = next
	image_size = size
	image_offset = offset
	glowing = admitted
	held = carrying
	_canvas.queue_redraw()
	_glow.queue_redraw()

func _draw_image() -> void:
	if texture != null:
		_canvas.draw_texture_rect(texture, Rect2(image_offset, image_size), false)

func _draw_glow() -> void:
	if texture == null or not glowing or held:
		return
	# 83C14C8 repeats the same image 49 times at alpha08, no invented icon.
	for x in range(-6, 7, 2):
		for y in range(-6, 7, 2):
			_glow.draw_texture_rect(texture, Rect2(image_offset + Vector2(x, y), image_size),
				false, Color(1, 1, 1, 8.0 / 255.0))

## 80BD654 -> 819BB0A / 819BA46: raw descriptor+30, not animation mode.
static func attack_image(first_mode: int, second_mode: int, object_flags: int) -> String:
	if first_mode in [13, 14] or second_mode in [13, 14]:
		return "MOUSE_GUN.TGA"
	if (first_mode in [7, 12] or second_mode in [7, 12]) and (object_flags & 0x2000) == 0:
		return "MOUSE_ATTACKA.TGA"
	return "MOUSE_ATTACK.TGA"

## Service priority differs from 82A8D7C's floating NPC marker priority.
static func npc_image(flags512: int, flags500: int, reference: int, dialogue: bool) -> String:
	if flags512 & 0x2000: return "MOUSE_TRADER.TGA"
	if flags512 & 0x4000: return "MOUSE_COMBO.TGA"
	if flags512 & 0x1000: return "MOUSE_BLACKSMITH.TGA"
	if flags512 & 0x04000000: return "MOUSE_HORSETRADER.TGA"
	if dialogue and (flags512 & 0x10) == 0 and (flags500 & 0x40000) == 0 and reference > 16:
		return "MOUSE_DIALOG04.TGA"
	return MAIN

## Public OS-cursor boot path for the gameplay canvas pointer.
static func apply(tex_pak: Sacred.Pak) -> ImageTexture:
	if tex_pak == null or not tex_pak.is_open():
		return null
	var t0 := Time.get_ticks_usec()
	var id := find_named(tex_pak, NAME)
	if id < 0:
		push_warning("RetailCursor: %s not found in texture.pak; keeping default cursor" % NAME)
		return null
	var img := Sacred.decode_texture(tex_pak, id)
	if img == null:
		push_warning("RetailCursor: %s (id %d) failed to decode; keeping default cursor" % [NAME, id])
		return null
	if img.get_width() < SIZE or img.get_height() < SIZE:
		push_warning("RetailCursor: %s is %dx%d, smaller than the expected %dx%d"
			% [NAME, img.get_width(), img.get_height(), SIZE, SIZE])
		return null
	var texture := ImageTexture.create_from_image(img.get_region(Rect2i(0, 0, SIZE, SIZE)))
	Input.set_custom_mouse_cursor(texture, Input.CURSOR_ARROW, Vector2.ZERO)
	print("cursor\t%s\tid=%d\t%.1fms" % [NAME, id, (Time.get_ticks_usec() - t0) / 1000.0])
	return texture


static func clear() -> void:
	Input.set_custom_mouse_cursor(null, Input.CURSOR_ARROW)


static func find_named(pak: Sacred.Pak, name: String) -> int:
	var want := name.to_ascii_buffer()
	var n := want.size()
	if n <= 0 or n >= NAME_FIELD:
		return -1
	for i in pak.count():
		var raw := pak.read_at(pak.entry_offset(i), NAME_FIELD)
		if raw.size() < n + 1 or raw[n] != 0:
			continue
		if raw.slice(0, n) == want:
			return i
	return -1
