extends "res://view/retail_text_surface.gd"
## cUI_Tooltip on the native 1024x768 canvas. Parent owns world suspension.
## No outside-modal or Escape/Skip mapping is established by the native handler.
signal result_ready(result: Dictionary)
signal closed
var runtime: RefCounted
var source_owner_id := 0
var native_layout: Dictionary = {}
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
var _keyboard_highlight := false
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
	_hover = -1
	_keyboard_highlight = false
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
	if event is InputEventJoypadButton and not _buttons.is_empty() \
			and event.button_index in [JOY_BUTTON_A, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT,
				JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN]:
		get_viewport().set_input_as_handled()
		if not event.pressed: return
		var selected := maxi(0, _buttons.find(get_viewport().gui_get_focus_owner() as Button))
		if event.button_index == JOY_BUTTON_A:
			_buttons[selected].pressed.emit()
		else:
			var prev: bool = event.button_index in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP]
			_keyboard_highlight = true
			_navigation_focus = true
			_buttons[wrapi(selected + (-1 if prev else 1), 0, _buttons.size())].grab_focus()
			queue_redraw()
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if not _navigation_focus and (event.is_action_pressed("ui_focus_next")
				or event.is_action_pressed("ui_focus_prev")
				or event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right")
				or event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")):
			_navigation_focus = true
			_keyboard_highlight = true
			queue_redraw()
	elif event is InputEventMouseMotion:
		_navigation_focus = false
		_keyboard_highlight = false
		var point: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		_hover = -1
		for record: Dictionary in native_layout["choices"]:
			if _inclusive(record["rect"], point):
				_hover = int(record["index"])
		queue_redraw()
	elif event is InputEventKey and event.pressed:
		_keyboard_highlight = true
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
		var highlighted := index == _hover or ((_navigation_focus or _keyboard_highlight) and index < _buttons.size() and _buttons[index].has_focus())
		_font.draw(self, record["highlight"] if highlighted else record["layout"],
			record["rect"].position, int(record["rect"].size.x), _draw_inline_icon)
