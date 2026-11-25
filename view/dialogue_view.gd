extends Control
## cUI_Tooltip on the native 1024x768 canvas. Parent owns world suspension.
## No outside-modal or Escape/Skip mapping is established by the native handler.
signal result_ready(result: Dictionary)
signal closed
const TooltipFont := preload("res://view/tooltip_font.gd")
var runtime: RefCounted
var source_owner_id := 0
var native_layout: Dictionary = {}
var metric_qualification := "retail font has not been mounted"
var _font := TooltipFont.new()
var _ui: RefCounted
var _pak: Sacred.Pak
var _cache: Dictionary = {}
var _art: Dictionary = {}
var _mount_error := "retail font/art have not been configured"
var _result: Dictionary = {}
var _body := ""
var _speaker := ""
var _portrait_id := 0
var _portrait_rect := Rect2()
var _short := false
var _active := false
var _busy := false
var _await_release := false
var _hover := -1
var _navigation_focus := false
var _buttons: Array[Button] = []
var _body_layout: Dictionary = {}
var _body_origin := Vector2.ZERO
var _body_width := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	hide()

func bind_runtime(value: RefCounted) -> void:
	runtime = value


func blocks_world_input() -> bool:
	return _active or _busy or _await_release

## The parent may have suspended _input while a real release occurred.
## This is transient hardware ownership, never a dialogue acknowledgement.
func reconcile_hardware_release() -> void:
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_await_release = false

func configure_retail(install: String, tex_pak, ui_elements) -> Dictionary:
	_ui = ui_elements
	_font.gfx = _ui
	_pak = tex_pak
	_art.clear()
	_cache.clear()
	_mount_error = ""
	if not _font.mount(install.path_join("font/antqs__.ttf")):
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
		"nominal": TooltipFont.NOMINAL, "height": _font.height, "space": _font.space,
		"metric_qualification": metric_qualification}

func show_dialogue(handle: String) -> Dictionary:
	if not _admitted():
		return _refuse(_mount_error if not _mount_error.is_empty() else "dialogue runtime is not bound")
	return _deliver(runtime.open(handle))

func show_definition(name: String, owner_id: int) -> Dictionary:
	if not _admitted():
		return _refuse(_mount_error if not _mount_error.is_empty() else "dialogue runtime is not bound")
	return _deliver(runtime.open_definition(name, owner_id))

func restore_presentation() -> Dictionary:
	if not _admitted():
		return _refuse(_mount_error if not _mount_error.is_empty() else "dialogue runtime is not bound")
	# The session restored source keys/callbacks, not an executable opening.
	return _deliver(runtime.result())

func _admitted() -> bool:
	return runtime != null and _mount_error.is_empty()

func _refuse(reason: String) -> Dictionary:
	var refusal := {"ok": false, "error": reason, "owner_id": source_owner_id}
	return _deliver(refusal)

func _deliver(result: Dictionary) -> Dictionary:
	_result = result
	_hover = -1
	_navigation_focus = false
	_clear_buttons()
	_active = false
	source_owner_id = int(result.get("owner_id", 0))
	if not result.get("ok", false) or (result.get("texts", []).is_empty() and result.get("choices", []).is_empty()):
		hide()
		closed.emit()
	else:
		_body = ""
		for part: Dictionary in result.get("texts", []):
			_body += str(part["text"]) # native ordered concatenation, no invented separators
		var speaker_key := str(result.get("speaker_key", ""))
		_speaker = ""
		if not speaker_key.is_empty():
			_speaker = runtime.resources.resolve(speaker_key) if speaker_key.to_lower().begins_with("res:") else runtime.resources.by_name(speaker_key)
			if _speaker.is_empty():
				return _refuse("owned speaker resource %s is unresolved" % speaker_key)
		_portrait_id = int(result.get("portrait_element_id", 0))
		if _portrait_id > 0 and not _load_art(_portrait_id):
			return _refuse("owned portrait element %d is unavailable" % _portrait_id)
		_short = false
		_active = true
		_relayout()
		show()
		if not _buttons.is_empty():
			_buttons[0].grab_focus()
	result_ready.emit(result)
	return result

func _clear_buttons() -> void:
	for button in _buttons:
		remove_child(button)
		button.queue_free()
	_buttons.clear()

func _display_body() -> String:
	var body := _body
	var begin := body.find("<SHORT=")
	var end := body.find(">")
	if begin >= 0:
		# Native false arm keeps only the speaker; true uses basic_string::substr
		# with marker index and '>' index as LENGTH, not a new markup language.
		# ENG6525C0 and LGP86A01E8 confirm the helper is a substring operation.
		body = body.substr(begin, end) if _short and end >= 0 else ""
	return ("\\cFFFFFF80" + _speaker + "\n\n" if not _speaker.is_empty() else "") + body

func _relayout() -> void:
	_clear_buttons()
	# Presenters pass wrap=1, preserve the initial width640, and center flag0x20.
	var text := _display_body()
	var measured := _font.layout(text, 640 - 16, true)
	var width := 640
	var height := int(measured["height"]) + 4
	var portrait_size := Vector2.ZERO
	if _portrait_id > 0:
		portrait_size = Vector2(_ui.rect(_portrait_id).size)
		width += int(portrait_size.x) + 16
		height = maxi(height, int(portrait_size.y))
	var choices: Array = _result.get("choices", []).slice(0, 4)
	var widths: Array[int] = [0, 0, 0, 0]
	var reserved := 128 # all FOUR records reserve32, including empty slots
	for i in choices.size():
		widths[i] = _font.width(_font.tokens(str(choices[i]["text"])))
		reserved += widths[i]
	var rows := int(reserved / width) + 1 if not choices.is_empty() else 0
	if rows > 0:
		height += rows * _font.height + 4
	position = Vector2(512 - int(width / 2), 384 - int(height / 2))
	size = Vector2(width, height)
	_portrait_rect = Rect2(Vector2(8, 8), portrait_size)
	_body_origin = Vector2(portrait_size.x + 20 if _portrait_id > 0 else 4, 0)
	_body_width = width - int(portrait_size.x) - 32 if _portrait_id > 0 else width - 16
	_body_layout = _font.layout(text, _body_width, true, true)
	var groups: Array = [[]]
	var total := 0
	for i in choices.size():
		if total + widths[i] > width:
			groups.append([])
			total = 0
		groups[-1].append(i)
		total += widths[i]
	var records: Array[Dictionary] = []
	for row in groups.size():
		var group: Array = groups[row]
		if group.is_empty():
			continue
		var sum := 0
		for index: int in group:
			sum += widths[index]
		var gap := int((width - sum) / (group.size() + 1))
		var x := 0
		for index: int in group:
			x += gap
			var caption := str(choices[index]["text"])
			var rect := Rect2(x, height - (rows - row) * (_font.height + 4), widths[index], _font.height)
			records.append({"index": index, "rect": rect, "text": caption,
				"layout": _font.layout(caption, widths[index], false, false, Color.GREEN),
				"highlight": _font.layout(caption, widths[index], false, false, Color.YELLOW)})
			var button := Button.new()
			button.text = caption
			button.position = rect.position
			button.size = rect.size
			button.focus_mode = Control.FOCUS_ALL
			button.mouse_filter = Control.MOUSE_FILTER_IGNORE # native inclusive hit test owns the mouse
			button.add_theme_font_override("font", _font.font)
			button.add_theme_font_size_override("font_size", TooltipFont.NOMINAL)
			for state in ["normal", "hover", "pressed", "disabled", "focus"]:
				button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
			for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color", "font_outline_color"]:
				button.add_theme_color_override(state, Color.TRANSPARENT)
			button.pressed.connect(_choose.bind(index, int(_result["revision"])))
			button.focus_entered.connect(queue_redraw)
			button.focus_exited.connect(queue_redraw)
			add_child(button)
			_buttons.append(button)
			x += widths[index]
	native_layout = {"panel": Rect2(position, size), "choices": records,
		"portrait": _portrait_rect, "owner_id": source_owner_id, "height": _font.height,
		"space": _font.space, "nominal": TooltipFont.NOMINAL, "metric_qualification": metric_qualification}
	queue_redraw()

func _choose(index: int, revision: int) -> void:
	if not _active or _busy or runtime == null or revision != int(_result.get("revision", -1)):
		return
	_active = false
	_busy = true
	hide() # native hides before invoking the installed procedure
	var result: Dictionary = runtime.choose(index, revision)
	_busy = false
	_deliver(result)

## Explicit owner teardown only; not wired to Escape, outside click or an extra caption.
func close_dialogue() -> void:
	if runtime != null:
		runtime.close()
	_active = false
	_clear_buttons()
	hide()
	closed.emit()

static func _inclusive(rect: Rect2, point: Vector2) -> bool:
	return point.x >= rect.position.x and point.y >= rect.position.y and point.x <= rect.end.x and point.y <= rect.end.y

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and _await_release:
		get_viewport().set_input_as_handled()
		if not event.pressed:
			_await_release = false
		return
	if not visible or not _active:
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if not _navigation_focus and (event.is_action_pressed("ui_focus_next")
				or event.is_action_pressed("ui_focus_prev")
				or event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right")
				or event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")):
			_navigation_focus = true
			queue_redraw()
	elif event is InputEventMouseMotion:
		_navigation_focus = false
		var point: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		_hover = -1
		for record: Dictionary in native_layout["choices"]:
			if _inclusive(record["rect"], point):
				_hover = int(record["index"])
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var point: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		if not _inclusive(Rect2(Vector2.ZERO, size), point):
			return # outside suppression belongs to the parent, not this recovered handler
		get_viewport().set_input_as_handled()
		_await_release = true
		for record: Dictionary in native_layout["choices"]:
			if _inclusive(record["rect"], point):
				_choose(int(record["index"]), int(_result["revision"]))
				return
		if _portrait_id > 0 and _inclusive(_portrait_rect, point):
			_short = not _short
			_relayout()

func _draw() -> void:
	if not _active or _mount_error != "":
		return
	draw_rect(Rect2(Vector2.ZERO, size), TooltipFont.argb(0x9F000000))
	_draw_border()
	if _portrait_id > 0:
		_draw_piece(_portrait_id, _portrait_rect)
	_font.draw(self, _body_layout, _body_origin, _body_width, _draw_inline_icon)
	for record: Dictionary in native_layout["choices"]:
		var index := int(record["index"])
		var highlighted := index == _hover or (_navigation_focus and index < _buttons.size() and _buttons[index].has_focus())
		_font.draw(self, record["highlight"] if highlighted else record["layout"],
			record["rect"].position, int(record["rect"].size.x), _draw_inline_icon)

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
