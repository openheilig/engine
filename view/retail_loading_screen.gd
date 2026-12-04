extends CanvasLayer
## Retail's loading screen (cLoadingScreen at dword_8BBB7E0, LGP):
##   83B6676 sets the 1024x768 background bitmap, 83B66BE the progress bar pair
##   and resource/liberationserif-regular.ttf at 20px, 83B60B8 draws one frame:
##   black clear, background at 0,0, the "full" bar from x=105 for
##   23+p*7.67 pixels, the "empty" bar continuing at the same source x up to
##   918, and the step text centred in (105,700,814,35): black (glColor3f 0)
##   at +2,+2, then 248,232,165 (glColor4ub -8,-24,-91). A frame is drawn
##   only when the bar width changes, so the text changes with it.
## Images: GFXSTARTUP while the application starts (8097A42), GFXLOADING
## while the engine builds a game (cEngine 80AFCDE/80B33FC), PAK\LOADGAME.BMP
## while a save is read (80CCA20), PAK\SAVEGAME.BMP while writing (80C9FC6).
const CANVAS := Vector2(1024, 768)
const BAR_AT := Vector2i(105, 700)
const BAR_SIZE := Vector2i(813, 35)
const TEXT_RECT := Rect2i(105, 700, 814, 35)
const TEXT_SIZE := 20
const TEXT_COLOR := Color8(248, 232, 165)
## 8099ADC / 809A3C0: one random list entry, "LOADING0.BMP" when unset.
const DEFAULT_IMAGE := "LOADING0.BMP"
## 80C9FC6's stage table (flt_8732020..8732068), in save order.
const SAVE_STAGES := {"Init": 10.0, "Hdd": 98.0}

var _install := ""
var _canvas: Control
var _image: Texture2D
var _full: Texture2D
var _empty: Texture2D
var _font: FontFile
var _value := 0.0
var _target := 0
var _text := ""
var _easing := false
var _clock := -1.0
var _drawn_width := -1
var _drawn_text := ""
var _previous_mouse_mode := Input.MOUSE_MODE_VISIBLE


func _init(install: String) -> void:
	_install = install
	layer = 250
	visible = false
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.mouse_filter = Control.MOUSE_FILTER_STOP
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_canvas = Control.new()
	_canvas.size = CANVAS
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_canvas)
	add_child(_canvas)
	_full = _bitmap(install.path_join("resource"), "progBarFullUW.bmp")
	_empty = _bitmap(install.path_join("resource"), "progBarEmptyUW.bmp")
	var font_path := _find(install.path_join("resource"), "liberationserif-regular.ttf")
	if font_path != "":
		_font = FontFile.new()
		if _font.load_dynamic_font(font_path) != OK:
			_font = null


func _ready() -> void:
	get_viewport().size_changed.connect(_rescale)
	_rescale()


## The retail canvas is 1024x768; fit it centred like the HUD does.
func _rescale() -> void:
	var win := Vector2(get_viewport().get_visible_rect().size)
	if win.x <= 0.0 or win.y <= 0.0:
		return
	var s := minf(win.x / CANVAS.x, win.y / CANVAS.y)
	_canvas.scale = Vector2(s, s)
	_canvas.position = ((win - CANVAS * s) * 0.5).round()


## The image named by GFXSTARTUP or GFXLOADING. Retail indexes
## (int)(random * (count - 1)), so the last of several entries never shows.
static func setting_image(settings: RefCounted, key: String) -> String:
	var list: PackedStringArray = PackedStringArray() if settings == null \
		else settings.lists.get(key, PackedStringArray())
	if list.is_empty():
		return DEFAULT_IMAGE
	return list[int(randf() * float(list.size() - 1))]


## Opens a screen on PAK\<name>; the bar restarts at 0 with no text.
func open(image_name: String) -> void:
	_image = _bitmap(_install.path_join("pak"), image_name)
	_value = 0.0
	_target = 0
	_text = ""
	_easing = false
	_clock = Time.get_ticks_usec() / 1000000.0
	_drawn_width = -1
	if not visible and DisplayServer.get_name() != "headless":
		_previous_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	visible = true
	_present(_value, _text)

## Replaces only the background (83B6676), as the save reader does mid-load.
func set_image(image_name: String) -> void:
	_image = _bitmap(_install.path_join("pak"), image_name)
	_drawn_width = -1
	_present(_value, _text)


## cEngine step (80BF79C): a new target and label. 80B8114 then eases the
## bar on every frame by the real time since the previous frame, so the
## label appears as soon as the eased width moves. Awaits one frame.
func step(target: int, text: String) -> void:
	if target == 0:
		_value = 0.0
	_target = target
	_text = text
	_easing = true
	_advance()
	await _presented()


func _process(_delta: float) -> void:
	if visible and _easing:
		_advance()


func _advance() -> void:
	var now := Time.get_ticks_usec() / 1000000.0
	var dt := now - _clock
	_clock = now
	if _value < _target:
		if _target > 99:
			_value = 100.0
		if _value < _target - 60:
			_value = _target
		if _value >= _target - 40:
			_value += dt * 2.0 if _value >= _target - 20 else dt * 4.0
		else:
			_value += dt * 8.0
	_present(_value, _text)

## Direct draw (83B60B8 called by the save writer/reader): exact value and
## text, without touching the engine's eased value or label (a1+344/a1+352).
## The engine resumes easing on the next frame after the reader returns.
func direct(value: float, text: String) -> void:
	var easing := _easing
	_easing = false
	_present(value, text)
	await _presented()
	_easing = easing


func close() -> void:
	_restore_pointer()
	visible = false
	_easing = false
	_image = null


func _exit_tree() -> void:
	_restore_pointer()


func _restore_pointer() -> void:
	if visible and DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
		Input.mouse_mode = _previous_mouse_mode


func _present(value: float, text: String) -> void:
	var p := clampf(value, 0.0, 100.0) if value > 0.0001 else 0.0
	var width := int(p * 7.67) + 23
	if width == _drawn_width:
		return
	_drawn_width = width
	_drawn_text = text
	_canvas.queue_redraw()


func _presented() -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	await RenderingServer.frame_post_draw


func _draw_canvas() -> void:
	if _image != null:
		_canvas.draw_texture_rect(_image, Rect2(Vector2.ZERO, CANVAS), false)
	if _drawn_width < 0:
		return
	var h := float(BAR_SIZE.y)
	var w := float(_drawn_width)
	if _full != null:
		_canvas.draw_texture_rect_region(_full, Rect2(Vector2(BAR_AT), Vector2(w, h)),
			Rect2(0.0, 0.0, w, h))
	if _empty != null:
		_canvas.draw_texture_rect_region(_empty,
			Rect2(Vector2(BAR_AT.x + w, BAR_AT.y), Vector2(BAR_SIZE.x - w, h)),
			Rect2(w, 0.0, BAR_SIZE.x - w, h))
	if _font == null or _drawn_text.is_empty():
		return
	var extent := _font.get_string_size(_drawn_text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE)
	if extent.x > 512.0 or extent.y > 64.0:
		return
	var at := Vector2(TEXT_RECT.position) + ((Vector2(TEXT_RECT.size) - extent) * 0.5).floor()
	at.y += _font.get_ascent(TEXT_SIZE)
	_canvas.draw_string(_font, at + Vector2(2, 2), _drawn_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE, Color.BLACK)
	_canvas.draw_string(_font, at, _drawn_text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE, TEXT_COLOR)


## Retail names files with DOS case ("LoadingUW00.bmp"); the install is
## lower-case. Resolve within the one directory, never by guessing a path.
static func _find(dir_path: String, name: String) -> String:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return ""
	for file in dir.get_files():
		if file.nocasecmp_to(name) == 0:
			return dir_path.path_join(file)
	return ""


static func _bitmap(dir_path: String, name: String) -> Texture2D:
	var path := _find(dir_path, name)
	if path.is_empty():
		push_warning("loading screen: %s/%s is not installed" % [dir_path, name])
		return null
	var image := Image.new()
	if image.load_bmp_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		push_warning("loading screen: %s did not decode" % path)
		return null
	return ImageTexture.create_from_image(image)
