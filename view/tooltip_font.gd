extends RefCounted
## cFontTTF2's Western layout with the owned face, not TextServer shaping.
## Scalar, spaces, terminal padding and wrapping are native contracts. Godot's
## hinted raster bounds/kerning are a qualified backend, NOT native FT parity.
const NOMINAL := 21 # floor(16 * 96 / 72), FT NOMINAL at 72 DPI
const Resources := preload("res://formats/resources.gd")
var font: FontFile
var gfx: RefCounted
var height := 0
var space := 0
var error := ""
var qualification := "Godot glyph raster bounds stand in for native subpixel CBox; FreeType version, synthetic emboldening and raster equivalence unqualified"
var _ts: TextServer
var _rid: RID
var _glyphs: Dictionary = {}
var _pixels := NOMINAL
const METRICS_DIR := "user://retail-font-metrics"
const CODEPOINTS := 0x110000
var _legacy_glyphs: Dictionary[int, Vector2i] = {}
var _legacy_kerning: Dictionary[int, int] = {}
var _legacy_texture: ImageTexture
var _legacy_uvs: Dictionary[int, Rect2] = {}
var _legacy_quad_height := 0

func mount(path: String, pixel_size: int = NOMINAL) -> bool:
	_pixels = pixel_size
	_glyphs.clear()
	error = ""
	_legacy_glyphs.clear()
	_legacy_kerning.clear()
	_legacy_texture = null
	_legacy_uvs.clear()
	qualification = "Godot glyph bounds; legacy FreeType metrics and raster equivalence unqualified"
	font = FontFile.new()
	font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	font.hinting = TextServer.HINTING_NORMAL
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	font.oversampling = 1.0
	font.multichannel_signed_distance_field = false
	font.allow_system_fallback = false
	var status := font.load_dynamic_font(path)
	if status != OK:
		error = "owned AntiquaSSK cannot load: %s" % error_string(status)
		return false
	# FT face.height comes from hhea ascent-descent+lineGap. Read only these
	# bounded SFNT metrics; glyph selection/raster remains the owned backend.
	var bytes := FileAccess.get_file_as_bytes(path)
	var tables: Dictionary = {}
	if bytes.size() < 12:
		error = "owned font has no SFNT metric header"
		return false
	var count := _u16(bytes, 4)
	if 12 + count * 16 > bytes.size():
		error = "owned font metric directory is truncated"
		return false
	for i in count:
		var at := 12 + i * 16
		var offset := _u32(bytes, at + 8)
		var length := _u32(bytes, at + 12)
		if offset < 0 or length < 0 or offset + length > bytes.size():
			error = "owned font metric table is outside file"
			return false
		var tag := bytes.slice(at, at + 4).get_string_from_ascii()
		if tag in ["head", "hhea"]:
			tables[tag] = bytes.slice(offset, offset + length)
	var head: PackedByteArray = tables.get("head", PackedByteArray())
	var hhea: PackedByteArray = tables.get("hhea", PackedByteArray())
	if head.size() < 20 or hhea.size() < 10 or _u16(head, 18) == 0:
		error = "owned font lacks bounded head/hhea metrics"
		return false
	var units := _u16(head, 18)
	var face_height := _s16(hhea, 4) - _s16(hhea, 6) + _s16(hhea, 8)
	# FT size metrics height rounds to a pixel grid; native C(26.6) then
	# returns that integral height. No ascent+descent or screenshot tuning.
	height = int(floor(float(face_height * _pixels) / units + 0.5))
	if height <= 0:
		error = "owned font line height is invalid"
		return false
	# The legacy atlas is generated at the dialogue size only.
	if _pixels == NOMINAL and not _mount_legacy_metrics(path):
		return false
	space = height >> 2
	_ts = TextServerManager.get_primary_interface()
	_rid = font.get_rids()[0]
	return true

func _mount_legacy_metrics(face_path: String) -> bool:
	if not DirAccess.dir_exists_absolute(METRICS_DIR):
		return true
	var key := FileAccess.get_sha256(face_path)
	var path := METRICS_DIR.path_join(key + ".json")
	if not FileAccess.file_exists(path):
		return true
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 4500000:
		error = "legacy font metrics cache is unreadable or oversized"
		return false
	var data: Variant = JSON.parse_string(file.get_as_text())
	error = "invalid legacy font metrics cache: " + path
	if not data is Dictionary or data.get("schema") != 3 or not _bounded_integer(data.get("height"), 1, 256) \
			or not data.get("glyphs") is Dictionary or not data.get("kerning") is Dictionary:
		return false
	var glyphs: Dictionary = data["glyphs"]
	var kerning: Dictionary = data["kerning"]
	if glyphs.is_empty() or glyphs.size() > 512 or kerning.size() > 8192:
		return false
	var extent: Variant = data.get("slot")
	if not extent is Array or extent.size() != 2 \
			or not _bounded_integer(extent[0], 3, 64) or not _bounded_integer(extent[1], 4, 64):
		return false
	var slot := Vector2i(int(extent[0]), int(extent[1]))
	var stride := slot + Vector2i.ONE
	var columns := ceili(sqrt(float(glyphs.size())))
	var size := Vector2i(columns, ceili(float(glyphs.size()) / columns)) * stride
	var pixels := PackedByteArray()
	pixels.resize(size.x * size.y * 2)
	var glyph_index := 0
	for code: String in glyphs:
		var row: Variant = glyphs[code]
		if not code.is_valid_int() or not _bounded_integer(int(code), 0, CODEPOINTS - 1) \
				or not row is Array or row.size() != 6 \
				or not _bounded_integer(row[0], 2, slot.x) or not _bounded_integer(row[1], 0, 256) \
				or not _bounded_integer(row[2], 0, slot.x) or not _bounded_integer(row[3], 0, slot.y) \
				or not _bounded_integer(row[4], 0, slot.y - int(row[3])) \
				or not row[5] is String or row[5].length() != slot.x * slot.y * 2:
			return false
		_legacy_glyphs[int(code)] = Vector2i(int(row[0]), int(row[1]))
		var alpha: PackedByteArray = row[5].hex_decode()
		if alpha.size() != slot.x * slot.y:
			return false
		var at := Vector2i(glyph_index % columns, glyph_index / columns) * stride
		var ink_width := int(row[2])
		var ink_top := int(row[3])
		var ink_bottom := ink_top + int(row[4])
		for y in slot.y:
			var target := ((at.y + y) * size.x + at.x) * 2
			var source := y * slot.x
			for x in slot.x:
				if y >= ink_top and y < ink_bottom and x < ink_width:
					pixels[target + x * 2] = 255
				pixels[target + x * 2 + 1] = alpha[source + x]
		# LGP 83BC026 samples a padded quad with asymmetric UV insets.
		_legacy_uvs[int(code)] = Rect2(Vector2(at) + Vector2(0.5, 0.5),
			Vector2(int(row[0]) - 2, slot.y - 2.5))
		glyph_index += 1
	for code: String in kerning:
		var pair := int(code)
		if not code.is_valid_int() or pair < 0 or pair >= CODEPOINTS * CODEPOINTS \
				or not _legacy_glyphs.has(pair / CODEPOINTS) or not _legacy_glyphs.has(pair % CODEPOINTS) \
				or not _bounded_integer(kerning[code], -256, 256):
			return false
		_legacy_kerning[pair] = int(kerning[code])
	height = int(data["height"])
	_legacy_quad_height = slot.y + 1
	_legacy_texture = ImageTexture.create_from_image(
		Image.create_from_data(size.x, size.y, false, Image.FORMAT_LA8, pixels))
	qualification = "owned legacy FreeType widths, kerning and alpha; canvas composition unqualified"
	error = ""
	return true

static func _bounded_integer(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and value >= low and value <= high and float(int(value)) == float(value)

func _u16(bytes: PackedByteArray, at: int) -> int:
	return (int(bytes[at]) << 8) | int(bytes[at + 1])

func _s16(bytes: PackedByteArray, at: int) -> int:
	var value := _u16(bytes, at)
	return value - 65536 if value >= 32768 else value

func _u32(bytes: PackedByteArray, at: int) -> int:
	return (_u16(bytes, at) << 16) | _u16(bytes, at + 2)

func glyph(character: String) -> Dictionary:
	if _glyphs.has(character):
		return _glyphs[character]
	var index := _ts.font_get_glyph_index(_rid, _pixels, character.unicode_at(0), 0)
	_ts.font_render_glyph(_rid, Vector2i(_pixels, 0), index)
	var dimensions := _ts.font_get_glyph_size(_rid, Vector2i(_pixels, 0), index)
	var offset := _ts.font_get_glyph_offset(_rid, Vector2i(_pixels, 0), index)
	# TextServerAdvanced's grayscale bitmap quad includes one filtering pixel
	# on each side at 1x oversampling. The right edge is not the ink bound.
	var xmax := int(ceil(offset.x + dimensions.x)) - int(dimensions.x > 0)
	var advance := int(ceil(_ts.font_get_glyph_advance(_rid, _pixels, index).x))
	var strength := int(floor(0.008 * height + 0.5)) # native roundf(b)
	var value := {"index": index, "width": xmax + strength + 2,
		"advance": maxi(xmax, advance) + strength}
	_glyphs[character] = value
	return value

func advance(character: String, following: String, word_measure: bool = false) -> int:
	if character == " ":
		return space
	var code := character.unicode_at(0)
	if _legacy_glyphs.has(code):
		var entry: Vector2i = _legacy_glyphs[code]
		if following.is_empty() or following == " " or (following == "\n" and not word_measure):
			return entry.x
		return entry.y + 1 + _legacy_kerning.get(code * CODEPOINTS + following.unicode_at(0), 0)
	var first := glyph(character)
	if following.is_empty() or following == " " or (following == "\n" and not word_measure):
		return int(first["width"])
	var next := glyph(following)
	# Godot ed1daf0bf TextServerAdvanced returns FT_Vector's signed26.6
	# kerning unchanged. Native C(q)=(q+63)>>6 converts it to pixel spacing.
	var raw_kerning := _ts.font_get_kerning(_rid, _pixels,
		Vector2i(int(first["index"]), int(next["index"]))).x
	var correction := (int(raw_kerning) + 63) >> 6
	return int(first["advance"]) + 1 + correction

func tokens(text: String, base: Color = Color.WHITE) -> Array[Dictionary]:
	text = Resources.presentation_text(text)
	var result: Array[Dictionary] = []
	var color := base
	var default_color := base
	var word_color := false
	var at := 0
	while at < text.length():
		var character := text.substr(at, 1)
		if character == "\\" and at + 1 < text.length():
			var command := text.substr(at + 1, 1)
			var length := 2 if command in ["r", "n"] else (18 if command == "g" else 10)
			var valid := command in ["c", "d", "w", "r", "n", "g"] and at + length <= text.length()
			if valid and length > 2:
				for digit in text.substr(at + 2, length - 2):
					if not digit in "0123456789abcdefABCDEF ":
						valid = false
			if valid:
				match command:
					"c", "d", "w":
						color = argb(_native_hex(text.substr(at + 2, 8)))
						if command == "d":
							default_color = color
						word_color = command == "w"
					"r":
						color = base
						default_color = base
						word_color = false
					"g":
						result.append({"char": "", "icon": _native_hex(text.substr(at + 10, 8)),
							"color": argb(_native_hex(text.substr(at + 2, 8)))})
				at += length
				continue
		if character == "\n":
			color = default_color
			word_color = false
		elif character == " " and word_color:
			color = default_color
			word_color = false
		result.append({"char": character, "color": color,
			"following": text.substr(at + 1, 1)})
		at += 1
	return result

static func _native_hex(payload: String) -> int:
	# Native sscanf(\"%x\") permits leading spaces and ends at an interior space.
	var value := 0
	var started := false
	for character in payload.to_lower():
		if character == " ":
			if started:
				break
			continue
		started = true
		value = (value << 4) | "0123456789abcdef".find(character)
	return value

static func argb(value: int) -> Color:
	return Color(float((value >> 16) & 255) / 255.0, float((value >> 8) & 255) / 255.0,
		float(value & 255) / 255.0, float((value >> 24) & 255) / 255.0)

func width(items: Array, word_measure: bool = false) -> int:
	var maximum := 0
	var current := 0
	for i in items.size():
		var character := str(items[i]["char"])
		if character.is_empty():
			if items[i].has("icon") and int(items[i]["icon"]) <= 1885 and gfx != null:
				current += mini(gfx.rect(int(items[i]["icon"]) + 1).size.x, height)
			continue
		if character == "\n":
			maximum = maxi(maximum, current)
			current = 0
		else:
			var following := str(items[i].get("following", str(items[i + 1]["char"]) if i + 1 < items.size() else ""))
			current += advance(character, following, word_measure)
	return maxi(maximum, current)

func layout(text: String, available: int, wrap: bool, justify: bool = false,
		base: Color = Color.WHITE) -> Dictionary:
	var items := tokens(text, base)
	var lines: Array[Dictionary] = []
	var line: Array = []
	var word: Array = []
	var words := 0
	var wrapped_width := 0
	for item: Dictionary in items:
		var character := str(item["char"])
		if character not in [" ", "\n", "\r"]:
			word.append(item)
			continue
		if not word.is_empty():
			var word_width := width(word, true)
			if wrap and words > 0 and width(line) + space + word_width >= available:
				lines.append({"tokens": line, "justify": justify, "words": words})
				wrapped_width = maxi(wrapped_width, width(line))
				line = []
				words = 0
			if words > 0:
				line.append({"char": " ", "color": item["color"]})
			line.append_array(word)
			words += 1
			word = []
		if character == "\n":
			lines.append({"tokens": line, "justify": false, "words": words})
			wrapped_width = maxi(wrapped_width, width(line))
			line = []
			words = 0
	if not word.is_empty():
		if wrap and words > 0 and width(line) + space + width(word, true) >= available:
			lines.append({"tokens": line, "justify": justify, "words": words})
			wrapped_width = maxi(wrapped_width, width(line))
			line = []
			words = 0
		if words > 0:
			line.append({"char": " ", "color": base})
		line.append_array(word)
		words += 1
	if not line.is_empty() or lines.is_empty() or (wrap and not items.is_empty() and str(items[-1]["char"]) == "\n"):
		lines.append({"tokens": line, "justify": false, "words": words})
	wrapped_width = maxi(wrapped_width, width(line))
	return {"lines": lines, "width": wrapped_width if wrap else width(items), "height": lines.size() * height}

func draw(canvas: CanvasItem, layout_result: Dictionary, origin: Vector2, available: int,
		icon_draw: Callable) -> void:
	var y := origin.y
	var ascent := font.get_ascent(_pixels)
	for line: Dictionary in layout_result["lines"]:
		var items: Array = line["tokens"]
		var gap := float(space)
		var count := maxi(0, int(line["words"]) - 1)
		if line["justify"] and count > 0:
			gap = float(available - width(items) + space * count) / count
		var x := origin.x
		for i in items.size():
			var item: Dictionary = items[i]
			var character := str(item["char"])
			if item.has("icon"):
				x += float(icon_draw.call(int(item["icon"]), Vector2(x, y), item["color"]))
			elif character == " ":
				x += gap
			elif not character.is_empty():
				var code := character.unicode_at(0)
				if _legacy_uvs.has(code):
					var source: Rect2 = _legacy_uvs[code]
					if source.has_area():
						canvas.draw_texture_rect_region(_legacy_texture,
							Rect2(x, y, _legacy_glyphs[code].x, _legacy_quad_height),
							source, item["color"], false, false)
				else:
					canvas.draw_char(font, Vector2(x, y + ascent), character, _pixels, item["color"])
				var following := str(item.get("following", str(items[i + 1]["char"]) if i + 1 < items.size() else ""))
				x += advance(character, following)
		y += height
