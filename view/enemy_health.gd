extends Control
## Screen-space information strip; ground symbols are composed by FloorView.
const ICON_SIZE := 16
const PAD := 4
var _bar := Rect2()
var _bar_health := 0.0
var _resistance := PackedByteArray()
var _bar_scale := 1.0
var _icons: Texture2D
var _label := Label.new()

func _init(face: Font, pak: Sacred.Pak) -> void:
	_icons = _texture(pak, "GUI_MAIN_06.TGA")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_override(&"font", face)
	_label.add_theme_font_size_override(&"font_size", preload("res://view/tooltip_font.gd").HINT_SIZE)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label.clip_text = true
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 1)
	_label.add_theme_constant_override("shadow_offset_y", 1)
	add_child(_label)

func clear() -> void:
	_bar = Rect2()
	_label.hide()
	hide()
	queue_redraw()

func show_target(title: String, kind: String, level: int, hp: int, maximum: int,
		resistance: PackedByteArray, actor: Rect2, ui_scale: float) -> void:
	if maximum <= 0 or ui_scale <= 0.0: return
	_bar_scale = ui_scale
	_bar_health = clampf(float(hp) / maximum, 0.0, 1.0)
	_resistance = resistance
	_label.text = "[%d] %s - %s   %d / %d" % [level, title, kind, hp, maximum]
	var bounds := get_viewport_rect().grow(-PAD)
	var badges := 0
	for value in resistance:
		if value > 0: badges += ICON_SIZE
	var font := _label.get_theme_font("font")
	var font_size := _label.get_theme_font_size("font_size")
	var height := maxf(ICON_SIZE, font.get_height(font_size)) + 2 * PAD
	var width := minf(font.get_string_size(_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		+ badges + 3 * PAD, bounds.size.x / ui_scale)
	_bar.size = Vector2(width, height) * ui_scale
	var origin := Vector2(actor.get_center().x - _bar.size.x * 0.5, actor.position.y - _bar.size.y - PAD * ui_scale)
	_bar.position = origin.clamp(bounds.position, (bounds.end - _bar.size).max(bounds.position))
	_label.scale = Vector2.ONE * ui_scale
	_label.position = _bar.position + Vector2(PAD, 0) * ui_scale
	_label.size = Vector2(maxf(0, width - badges - 3 * PAD), height)
	_label.show()
	show()

func _draw() -> void:
	if not _bar.has_area(): return
	draw_rect(_bar, Color.hex(0x211b16eb))
	var fill := _bar.grow(-1.0)
	fill.size.x *= _bar_health
	draw_rect(fill, Color.hex(0x651a19eb))
	draw_rect(_bar, Color.hex(0x8c7354ff), false)
	if _icons == null: return
	var at := _label.position + Vector2(_label.size.x + PAD, (_label.size.y - ICON_SIZE) * 0.5) * _bar_scale
	for channel in mini(4, _resistance.size()):
		if _resistance[channel] == 0: continue
		var alpha := clampf(_resistance[channel] / 100.0, 0.2, 1.0)
		draw_texture_rect_region(_icons, Rect2(at, Vector2.ONE * ICON_SIZE * _bar_scale),
			Rect2(192 + 16 * channel, 240, 15 if channel == 3 else 16, 15), Color(1, 1, 1, alpha))
		at.x += ICON_SIZE * _bar_scale

static func _texture(pak: Sacred.Pak, name: String) -> Texture2D:
	var index := Sacred.TextureFormat.find_model_texture(pak, name)
	var image := Sacred.TextureFormat.decode_texture(pak, index, false) if index >= 0 else null
	return ImageTexture.create_from_image(image) if image != null else null
