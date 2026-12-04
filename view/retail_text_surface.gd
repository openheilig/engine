extends Control
## Shared cUI_Tooltip face, atlas pieces and frame for HUD hints and dialogue.
const TooltipFont := preload("res://view/tooltip_font.gd")
var metric_qualification := "retail font has not been mounted"
var _font := TooltipFont.new()
var _ui: RefCounted
var _pak: Sacred.Pak
var _cache: Dictionary = {}
var _art: Dictionary = {}
var _mount_error := "retail font/art have not been configured"

func configure_retail(install: String, tex_pak, ui_elements, pixels := TooltipFont.NOMINAL) -> Dictionary:
	_ui = ui_elements
	_font.gfx = _ui
	_pak = tex_pak
	_art.clear()
	_cache.clear()
	_mount_error = ""
	if not _font.mount(install.path_join("font/antqs__.ttf"), pixels):
		_mount_error = _font.error
	elif _ui == null or not _ui.found() or _pak == null or not _pak.is_open():
		_mount_error = "owned tooltip gfx table/texture archive is unavailable"
	else:
		for id in [22, 35, 56]: # native border gfx21/34/55 -> one-based sheet catalog
			if not _load_art(id):
				_mount_error = "owned tooltip border element %d is unavailable" % id
				break
	metric_qualification = _font.qualification
	return {"ok": _mount_error.is_empty(), "error": _mount_error,
		"nominal": pixels, "height": _font.height, "space": _font.space,
		"metric_qualification": metric_qualification}

func _load_art(id: int) -> bool:
	if _art.has(id):
		return true
	if not _ui.has(id):
		return false
	var texture: Texture2D = _ui.sheet(id, _pak, _cache)
	if texture == null:
		return false
	_art[id] = texture
	return true

func _draw_piece(id: int, destination: Rect2, flip_x: bool = false, flip_y: bool = false,
		u_start: float = 0.0, u_end: float = 0.0, v_end: float = 0.0,
		color: Color = Color.WHITE) -> void:
	var texture: Texture2D = _art[id]
	var source := Rect2(_ui.rect(id))
	# Native UV offsets are fractions of the FULL sheet, not of the element.
	var sheet := texture.get_size()
	source.position.x += u_start * sheet.x
	source.size.x += (u_end - u_start) * sheet.x
	source.size.y += v_end * sheet.y
	var uv := [source.position / sheet, Vector2(source.end.x, source.position.y) / sheet,
		source.end / sheet, Vector2(source.position.x, source.end.y) / sheet]
	if flip_x:
		uv = [uv[1], uv[0], uv[3], uv[2]]
	if flip_y:
		uv = [uv[3], uv[2], uv[1], uv[0]]
	draw_polygon(PackedVector2Array([destination.position, Vector2(destination.end.x, destination.position.y),
		destination.end, Vector2(destination.position.x, destination.end.y)]),
		PackedColorArray([color, color, color, color]), PackedVector2Array(uv), texture)

func _draw_border() -> void:
	var horizontal := Vector2(_ui.rect(22).size)
	var vertical := Vector2(_ui.rect(35).size)
	var corner := Vector2(_ui.rect(56).size)
	_draw_piece(22, Rect2(4, -4, size.x - 4, horizontal.y), false, false, 0.0, -1.0 / 256.0)
	_draw_piece(22, Rect2(4, size.y - 3, size.x - 4, horizontal.y), false, true, 0.0, -1.0 / 256.0)
	_draw_piece(35, Rect2(-4, 0, vertical.x, size.y), false, false, 0.0, 0.0, -1.0 / 256.0)
	_draw_piece(35, Rect2(size.x, 0, vertical.x, size.y), false, false, 0.0, 0.0, -1.0 / 256.0)
	_draw_piece(56, Rect2(Vector2(size.x - 24, -11), corner))
	_draw_piece(56, Rect2(Vector2(-13, -11), corner), true, false, -1.0 / 256.0, -1.0 / 256.0)
	_draw_piece(56, Rect2(Vector2(size.x - 24, size.y - 8), corner), false, true)
	_draw_piece(56, Rect2(Vector2(-13, size.y - 8), corner), true, true, -1.0 / 256.0, -1.0 / 256.0)

func _draw_inline_icon(id: int, at: Vector2, color: Color) -> float:
	id = 205 if id > 1885 else id # recovered native inline-gfx fallback, not a substitute portrait
	id += 1 # native inline gfx index -> existing one-based sheet catalog
	if not _load_art(id):
		push_error("owned inline tooltip gfx element %d unavailable" % id)
		return 0.0
	var dimensions := Vector2(_ui.rect(id).size)
	var top := 4 if dimensions.x <= _font.height else 0
	var bottom := 4 if dimensions.y <= _font.height else 0
	var icon_size := Vector2(minf(dimensions.x, _font.height),
		minf(dimensions.y, _font.height) + bottom - top)
	_draw_piece(id, Rect2(at + Vector2(0, top), icon_size), false, false, 0.0, 0.0, 0.0, color)
	return icon_size.x
