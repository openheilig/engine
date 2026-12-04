extends Control
## Transient cUI_TextLines, engine fade0 and cUIManager cinematic presentation.
## Main owns the CanvasLayer, scaling, admission and both clocks. No world save,
## chapter assignment, actor completion, GameActive override or process callback.
## Geometry/timing are source-derived; owned Godot glyph/glow rendering is NOT
## native FreeType/texture-parameter or whole-frame pixel equivalence.
const TooltipFont := preload("res://view/tooltip_font.gd")
const Balance := preload("res://formats/balance.gd")
const Resources := preload("res://formats/resources.gd")
const Pak := preload("res://formats/pak.gd")
const MEASURE_WIDTH: int = 800
const MEASURE_RECT := Rect2(0, 0, 800, 400)
const HEADLINE_RECT := Rect2(0, 170, 1024, 32)
const BASE_COLOR := Color(-1, -1, -1, -1)
# Linux balance parser 812BA04: ARGBInfoText -> 8B89D7C; fixed base8B89420.
# 86607DC reads a four-byte payload length BEFORE the fixed region. The old
# generated keymap aliases RegInFight here and is not this field's authority.
const INFO_TEXT_RELATIVE: int = 0x95c
const INFO_TEXT_OFFSET: int = 4 + INFO_TEXT_RELATIVE
var metric_qualification: String = "retail font has not been mounted"
var _font := TooltipFont.new()
var _resources: RefCounted
var _ui: RefCounted
var _pak: Sacred.Pak
var _texture_cache: Dictionary = {}
var _icons: Dictionary = {}
var _mount_error: String = "retail presentation has not been configured"
var _chat_delay: float = 8.0
var _info_rgb: int = 0
var _headlines: Array[Dictionary] = []
var _sim_time: float = 0.0
var _cinematic_timestamp: float = 0.0
var _cinematic_flags: int = 0
var _bar_height: float = 0.0
var _cinematic_branch: bool = false
var _gameplay_admitted: bool = false
var _fade_active: bool = false
var _fade_ms: int = 0
var _fade_alpha: int = 0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

func configure_retail(install: String, settings: SettingsCfg, ui_elements) -> Dictionary:
	_mount_error = ""
	_ui = ui_elements
	_font.gfx = _ui
	_headlines.clear()
	_icons.clear()
	_texture_cache.clear()
	_sim_time = 0.0
	_cinematic_timestamp = 0.0
	_cinematic_flags = 0
	_bar_height = 0.0
	_cinematic_branch = false
	_gameplay_admitted = false
	_fade_active = false
	_fade_ms = 0
	_fade_alpha = 0
	_chat_delay = 8.0 # native CHAT_DELAY constructor default, not screenshot fit
	if settings != null and settings.values.has("CHAT_DELAY"):
		_chat_delay = settings.values["CHAT_DELAY"].to_float()
	if not _font.mount(install.path_join("font/antqs__.ttf")):
		_mount_error = _font.error
	_resources = Resources.new(install.path_join("scripts/us/global.res"))
	if _mount_error.is_empty() and _resources.count() == 0:
		_mount_error = "owned headline resources are unavailable"
	# Reuse the existing scalar reader, but admit the actual fixed-region framing
	# before consuming the recovered color; no guessed default orange constant.
	var balance := Balance.new(install)
	var fixed_length: int = balance.i32(0, -1)
	var balance_file := FileAccess.open(Pak.resolve(install.path_join("bin/balance.bin")), FileAccess.READ)
	if _mount_error.is_empty():
		if balance_file == null or fixed_length < INFO_TEXT_RELATIVE + 4 or 4 + fixed_length > balance_file.get_length():
			_mount_error = "owned balance fixed region does not contain ARGBInfoText"
		else:
			_info_rgb = balance.i32(INFO_TEXT_OFFSET) & 0xffffff
	if balance_file != null:
		balance_file.close()
	_pak = Sacred.Pak.new(install.path_join("pak/texture.pak"))
	metric_qualification = _font.qualification
	queue_redraw()
	return {"ok": _mount_error.is_empty(), "error": _mount_error,
		"nominal": TooltipFont.NOMINAL, "height": _font.height,
		"chat_delay": _chat_delay, "info_rgb": _info_rgb,
		"info_color_file_offset": INFO_TEXT_OFFSET,
		"metric_qualification": metric_qualification,
		"render_qualification": "native glow texture/font auxiliary parameters and whole-frame pixels unqualified"}

func handle_effect(effect: Dictionary) -> String:
	if not _mount_error.is_empty():
		return _mount_error
	if _shape(effect, {"kind": "InfoPlayer", "mode": 7, "event": 19,
			"subtype": 4, "value": 0, "parameter": 0}):
		# Source setter clears elapsed and persistent black flags, then sets the
		# reveal-progress flag. It does NOT immediately clear the overlay.
		_fade_ms = 0
		_fade_alpha = 255
		_fade_active = true
	elif _shape(effect, {"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": 1}):
		_cinematic_timestamp = _sim_time
		_cinematic_flags |= 0x10
		_cinematic_branch = true
		_bar_height = 64.0 if (_cinematic_flags & 0x20) != 0 else 0.0
	elif _shape(effect, {"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": 0}):
		if absf(_sim_time - _cinematic_timestamp) >= 1.0:
			_cinematic_flags |= 0x20
			_cinematic_timestamp = _sim_time
		else:
			_cinematic_flags &= ~0x10
		_cinematic_branch = (_cinematic_flags & 0x10) != 0
		_bar_height = 64.0 if _cinematic_branch else 0.0
	elif effect.get("resource_key") is String and effect.get("mode") in [0, 1] and _shape(effect,
			{"kind": "InfoPlayer", "mode": int(effect["mode"]), "resource_key": effect["resource_key"],
			"audio_event": 9, "audio_subtype": 200 + int(effect["mode"]), "audio_value": 1,
			"event": 11, "action": 16, "font": 3, "color": 0}):
		var key: String = effect["resource_key"]
		if not key.to_lower().begins_with("res:") or key.substr(4).is_empty() or key.contains("+"):
			return "headline requires an already-resolved installed resource key"
		var name := key.substr(4).strip_edges()
		# Resources.resolve deliberately echoes missing symbolic keys; native
		# cScriptResourceDlg lookup instead supplies the empty-string object.
		var text: String = _resources.by_id(name.to_int()) if name.is_valid_int() else _resources.by_name(name)
		var segments := _segments(text)
		if not segments["error"].is_empty():
			return segments["error"]
		var pending: Array[Dictionary] = []
		for segment: String in segments["texts"]:
			var layout: Dictionary = _headline_layout(segment)
			for line: Dictionary in layout["lines"]:
				for item: Dictionary in line["tokens"]:
					item["base"] = item["color"] == BASE_COLOR
					if item.has("icon") and not _load_icon(int(item["icon"])):
						return "owned headline glyph element %d is unavailable" % int(item["icon"])
			pending.append({"font": 3, "opacity": 1.0, "age": 0.0,
				"color": -1, "resource_key": key, "text": segment, "layout": layout})
		_headlines.append_array(pending)
		# Independent cMSS9/200 or9/201 audio is retained in the effect metadata;
		# rendering this headline does not synthesize a sound from a UI element.
	else:
		return "unsupported script presentation effect form"
	queue_redraw()
	return ""

static func _shape(effect: Dictionary, expected: Dictionary) -> bool:
	if effect.size() != expected.size():
		return false
	for key: String in expected:
		if not effect.has(key):
			return false
		var value: Variant = effect[key]
		if expected[key] is int:
			if not value is int and not value is float:
				return false
			if value is float and not is_finite(value):
				return false
		elif not value is String:
			return false
		if value != expected[key]:
			return false
	return true

func advance(real_delta: float, simulation_delta: float, gameplay_admitted: bool) -> void:
	_sim_time += simulation_delta
	_gameplay_admitted = gameplay_admitted
	# Fade uses real elapsed independently of GameActive and UI admission.
	if _fade_active:
		_fade_ms += int(real_delta * 1000.0)
		_fade_alpha = 255 - mini(255, int(255.0 * _fade_ms / 2500.0))
		if _fade_alpha <= 0:
			_fade_active = false
	# Even the reverse-completion frame takes the native cinematic early branch.
	_cinematic_branch = (_cinematic_flags & 0x10) != 0
	if _cinematic_branch:
		var elapsed := _sim_time - _cinematic_timestamp
		_bar_height = 64.0 - elapsed * 30.0 if (_cinematic_flags & 0x20) != 0 else minf(64.0, elapsed * 30.0)
		if (_cinematic_flags & 0x20) != 0 and _bar_height <= 0.0:
			_cinematic_flags &= ~0x30
			_bar_height = 0.0
	elif gameplay_admitted:
		var index := 0
		while index < _headlines.size():
			var record: Dictionary = _headlines[index]
			record["age"] = float(record["age"]) + real_delta
			if float(record["age"]) > _chat_delay:
				record["opacity"] = float(record["opacity"]) - real_delta
			if float(record["opacity"]) <= 0.0:
				_headlines.remove_at(index)
			else:
				index += 1
	queue_redraw()

func _draw() -> void:
	var screen := get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()
	if _cinematic_branch:
		if _bar_height > 0.0:
			draw_rect(Rect2(screen.position, Vector2(screen.size.x, _bar_height)), Color.BLACK)
			draw_rect(Rect2(screen.position.x, screen.end.y - _bar_height, screen.size.x, _bar_height), Color.BLACK)
	elif _gameplay_admitted and _mount_error.is_empty():
		var y := HEADLINE_RECT.position.y
		for record: Dictionary in _headlines:
			var age: float = record["age"]
			if age > PI / 6.0:
				var color := TooltipFont.argb((int(255.0 * float(record["opacity"])) << 24) | _info_rgb)
				_draw_headline(record, Vector2(0, y), color)
			# Main first, glow second, as in 85EA9C0 (not an outline shader).
			if age < PI / 3.0:
				var q := sin(3.0 * age)
				var glow := TooltipFont.argb(0xff000000 | (int(212.0 * q) << 16) | (int(30.0 * q) << 8) | int(60.0 * q))
				for x_offset in range(-7, 8, 2):
					for y_offset in range(-7, 8, 2):
						_draw_headline(record, Vector2(x_offset, y + y_offset), glow)
			y += _font.height
	if _fade_active:
		draw_rect(screen, Color(0, 0, 0, float(_fade_alpha) / 255.0))

func _headline_layout(text: String) -> Dictionary:
	# Flags1 does not word-wrap/justify or collapse presentation-text spaces.
	# Keep scalar tokens intact instead of the tooltip's word-wrapping path.
	var lines: Array[Dictionary] = []
	var items: Array[Dictionary] = []
	for token: Dictionary in _font.tokens(text, BASE_COLOR):
		if token["char"] == "\n":
			lines.append({"tokens": items, "justify": false, "words": 0})
			items = []
		else:
			items.append(token)
	lines.append({"tokens": items, "justify": false, "words": 0})
	var draw_layouts: Array[Dictionary] = []
	for line: Dictionary in lines:
		line["center"] = int((1024 - _font.width(line["tokens"])) / 2.0)
		draw_layouts.append({"lines": [line]})
	return {"lines": lines, "draw_layouts": draw_layouts}

func _draw_headline(record: Dictionary, origin: Vector2, color: Color) -> void:
	for index in record["layout"]["lines"].size():
		var line: Dictionary = record["layout"]["lines"][index]
		for item: Dictionary in line["tokens"]:
			if item["base"]:
				item["color"] = color
		# Native flags1 center each line, not the measurement rectangle/control.
		var centered := Vector2(origin.x + int(line["center"]), origin.y)
		_font.draw(self, record["layout"]["draw_layouts"][index], centered, 1024, _draw_icon)
		origin.y += _font.height

func _load_icon(id: int) -> bool:
	if id > 1885:
		return true # native font ignores out-of-range glyph-table ids
	if _icons.has(id):
		return true
	if _ui == null or not _ui.has(id + 1) or _pak == null or not _pak.is_open():
		return false
	var texture: Texture2D = _ui.sheet(id + 1, _pak, _texture_cache)
	if texture == null:
		return false
	_icons[id] = texture
	return true

func _draw_icon(id: int, at: Vector2, color: Color) -> float:
	if not _icons.has(id):
		return 0.0
	var source := Rect2(_ui.rect(id + 1))
	var dimensions := Vector2(minf(source.size.x, _font.height), minf(source.size.y, _font.height))
	draw_texture_rect_region(_icons[id], Rect2(at, dimensions), source, color)
	return dimensions.x

func _segments(text: String) -> Dictionary:
	var result: Array[String] = []
	# Normalize resource markup before measuring or taking raw substring cuts:
	# tokens, offsets and queued prefixes must all index this same sequence.
	var remaining := Resources.presentation_text(text)
	while true:
		var units := _units(remaining)
		var consumed := 0
		var x := 0
		var split := -1
		for unit: Dictionary in units:
			var character: String = unit["char"]
			if unit.has("icon"):
				if int(unit["icon"]) <= 1885 and _ui != null:
					x += mini(_ui.rect(int(unit["icon"]) + 1).size.x, _font.height)
			elif character == "\n":
				x = 0
			else:
				x += _font.advance(character, str(unit["following"]))
			if x > MEASURE_WIDTH:
				split = consumed
				break
			consumed += 1
		if split < 0:
			result.append(remaining)
			return {"texts": result, "error": ""}
		# 83BF636(a4=measured+1) cuts before visible character a4-3 and
		# returns that RAW offset; TextLines queues the prefix and retries suffix.
		var end := int(units[split - 3]["start"]) if split >= 3 else 0
		if end <= 0:
			return {"texts": [], "error": "owned font cannot make progress in native headline segmentation"}
		result.append(remaining.substr(0, end))
		remaining = remaining.substr(end)
	return {"texts": result, "error": ""}

func _units(text: String) -> Array[Dictionary]:
	# Input is normalized presentation text from _segments. Retain its raw
	# escape offsets for native cuts; TooltipFont supplies visible units/metrics.
	var units := _font.tokens(text)
	var at := 0
	var index := 0
	while at < text.length():
		var start := at
		if text.substr(at, 1) == "\\" and at + 1 < text.length():
			var command := text.substr(at + 1, 1)
			var length := 2 if command in ["r", "n"] else (18 if command == "g" else 10)
			var valid := command in ["c", "d", "w", "r", "n", "g"] and at + length <= text.length()
			if valid and length > 2:
				for digit in text.substr(at + 2, length - 2):
					if not digit in "0123456789abcdefABCDEF ":
						valid = false
			if valid:
				at += length
				if command != "g":
					continue
			else:
				at += 1
		else:
			at += 1
		units[index]["start"] = start
		index += 1
	return units

func presentation_snapshot(max_headlines: int = 16) -> Dictionary:
	var records: Array[Dictionary] = []
	for index in mini(_headlines.size(), clampi(max_headlines, 0, 32)):
		var record: Dictionary = _headlines[index]
		records.append({"font": record["font"], "opacity": record["opacity"],
			"age": record["age"], "color": record["color"],
			"resource_key": record["resource_key"], "text_length": str(record["text"]).length(),
			"measured_width": _font.width(_font.tokens(record["text"]))})
	return {"headlines": records, "headline_count": _headlines.size(),
		"measure_rect": MEASURE_RECT, "headline_rect": HEADLINE_RECT,
		"chat_delay": _chat_delay, "info_rgb": _info_rgb,
		"fade_active": _fade_active, "fade_ms": _fade_ms, "fade_alpha": _fade_alpha,
		"simulation_time": _sim_time, "cinematic_timestamp": _cinematic_timestamp,
		"cinematic_flags": _cinematic_flags, "bar_height": _bar_height,
		"cinematic_branch": _cinematic_branch, "gameplay_admitted": _gameplay_admitted,
		"metric_qualification": metric_qualification}
