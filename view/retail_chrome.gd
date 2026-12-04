class_name RetailChrome
extends RefCounted
## Shared retail window presentation: the owned AntiquaSSK face, retail's own
## translucent window backdrop, and the ornamental border pieces named in the
## gfx element catalog (research/formats/ui-taskbar.md, createWindows
## sub_84FA548). Every rect comes from the catalog UiElements already validated
## by hud_check; nothing here invents art.
##
## ponytail: the EDGE TILING is provisional. Retail selects border variants with
## rand() and places them through per-window control builders whose native
## record offsets are not yet transcribed; this alternates the catalog's own
## edge pieces deterministically (the same choice the HUD wings made) and pins
## the four corners exactly. Upgrade path: transcribe each window's border
## builder once the native/catalog record boundary is resolved for it.

const TooltipFont := preload("res://view/tooltip_font.gd")

## Retail's window backdrop colour: sub_850DBE6 draws a quad whose packed ARGB
## is 0x9F000000 -- black at alpha 159/255 -- over the window rect.
const BACKDROP := Color(0.0, 0.0, 0.0, 159.0 / 255.0)

## Reference-space artwork and hit regions use the same uniform transform.
static func reference_canvas(viewport: Vector2) -> Transform2D:
	var factor := minf(viewport.x / 1024.0, viewport.y / 768.0)
	return Transform2D(0.0, Vector2.ONE * factor, 0.0,
		(viewport - Vector2(1024,768) * factor) * 0.5)

## Custom controls grow with the game canvas or the display's physical scale.
## Convert the DPI floor back to viewport units to avoid applying it twice.
static func custom_ui_factor(window: Window, minimum_canvas: Vector2) -> float:
	var viewport := window.get_visible_rect().size
	if not viewport.is_finite() or viewport.x <= 0.0 or viewport.y <= 0.0: return 0.0
	var canvas_scale := reference_canvas(viewport).get_scale().x * window.content_scale_factor
	var screen := DisplayServer.SCREEN_OF_MAIN_WINDOW
	var baseline := 160.0 if OS.get_name() == "Android" else 96.0
	var dpi_scale := float(DisplayServer.screen_get_dpi(screen)) / baseline
	var platform_scale := DisplayServer.screen_get_scale(screen)
	var pixels_per_unit := window.get_screen_transform().x.length()
	var floor_scale := maxf(platform_scale, dpi_scale) / maxf(1.0, pixels_per_unit)
	var fit := minf(viewport.x / minimum_canvas.x, viewport.y / minimum_canvas.y)
	return minf(fit, maxf(canvas_scale, floor_scale))

## Window rects verbatim from cUI_Manager::createWindows (sub_84FA548).
const RECT_ESCMENU := Rect2i(256, 240, 512, 272)
const RECT_INVENTORY := Rect2i(0, 256, 576, 272)
const RECT_EQUIPMENT := Rect2i(604, 256, 256, 256)
const RECT_STATS_CHAR := Rect2i(576, 0, 256, 420)
const RECT_QUESTBOOK := Rect2i(64, 64, 832, 576)

## Ornamental border families. Each entry is catalog element ids:
## [left_top, right_top, left_bottom, right_bottom, top_edge[], bottom_edge[],
##  left_edge[], right_edge[]]. Edge arrays alternate deterministically.
const FAMILIES := {
	"inventory": {
		"corners": [2, 13, 4, 14],
		"top": [23, 24, 25, 26, 27, 28],
		"bottom": [16, 17, 18, 19, 20, 21],
		"left": [36, 37],
		"right": [29, 30, 31, 32],
	},
	"equipment": {
		"corners": [59, 60, 61, 62],
		"top": [64],
		"bottom": [64],
		"left": [63],
		"right": [63],
	},
	"stats": {
		"corners": [51, 52, 53, 54],
		"top": [55, 56],
		"bottom": [57, 58],
		"left": [55, 57],
		"right": [56, 58],
	},
}

var ui: UiElements
var tex_pak
var font: FontFile
var theme: Theme
var ok := false
var missing := PackedStringArray()
var _cache: Dictionary = {}


func _init(install: String, pak) -> void:
	tex_pak = pak
	if pak == null or not pak.is_open():
		return
	ui = UiElements.new(install, pak)
	if not ui.found():
		missing.append("gfx element table")
		return
	var tf := TooltipFont.new()
	if tf.mount(install.path_join("font/antqs__.ttf")):
		font = tf.font
		theme = Theme.new()
		theme.default_font = font
		theme.default_font_size = TooltipFont.NOMINAL
	else:
		missing.append(tf.error)
	ok = true


## One catalog element as a placed TextureRect, or null when it cannot resolve.
func piece(id: int, at: Vector2, parent: Control) -> TextureRect:
	if ui == null or not ui.has(id):
		missing.append("element %d" % id)
		return null
	var tex := ui.sheet(id, tex_pak, _cache)
	if tex == null:
		missing.append(ui.sheet_name(id))
		return null
	var tr := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = Rect2(ui.rect(id))
	tr.texture = atlas
	tr.position = at
	tr.size = Vector2(ui.rect(id).size)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr




## Pin a Control to a fixed canvas rect via direct anchors/offsets. The preset
## helper defers a recalculation that overrides a following position/size
## assignment (the same trap hud.gd's dial hit); writing the eight values
## directly leaves nothing to recompute.
static func place_at(control: Control, rect: Rect2i) -> void:
	control.anchor_left = 0.0
	control.anchor_top = 0.0
	control.anchor_right = 0.0
	control.anchor_bottom = 0.0
	control.offset_left = rect.position.x
	control.offset_top = rect.position.y
	control.offset_right = rect.position.x + rect.size.x
	control.offset_bottom = rect.position.y + rect.size.y


## Anchor retail's four ornamental corner pieces to a panel's own corners, so a
## working layout keeps its size while wearing the game's frame. Anchors (not a
## fixed rect) let the corners follow the panel through resize/magnification.
func decorate_corners(panel: Control, family: String) -> void:
	if ui == null or not FAMILIES.has(family) or panel.get_parent() == null:
		return
	# A PanelContainer lays out its own children, so the ornament goes on a
	# sibling overlay that mirrors the panel's anchors/offsets instead of being
	# adopted (and repositioned) by the container.
	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.visible = panel.visible
	panel.visibility_changed.connect(func() -> void: overlay.visible = panel.visible)
	panel.get_parent().add_child(overlay)
	panel.get_parent().move_child(overlay, panel.get_index() + 1)
	overlay.anchor_left = panel.anchor_left
	overlay.anchor_top = panel.anchor_top
	overlay.anchor_right = panel.anchor_right
	overlay.anchor_bottom = panel.anchor_bottom
	overlay.offset_left = panel.offset_left
	overlay.offset_top = panel.offset_top
	overlay.offset_right = panel.offset_right
	overlay.offset_bottom = panel.offset_bottom
	var corners: Array = FAMILIES[family]["corners"]
	var specs := [
		[int(corners[0]), 0.0, 0.0, 0.0, 0.0],
		[int(corners[1]), 1.0, 0.0, -1.0, 0.0],
		[int(corners[2]), 0.0, 1.0, 0.0, -1.0],
		[int(corners[3]), 1.0, 1.0, -1.0, -1.0],
	]
	for spec in specs:
		var id := int(spec[0])
		if not ui.has(id):
			continue
		var r := ui.rect(id)
		var tr := piece(id, Vector2.ZERO, overlay)
		if tr == null:
			continue
		tr.anchor_left = spec[1]
		tr.anchor_top = spec[2]
		tr.anchor_right = spec[1]
		tr.anchor_bottom = spec[2]
		tr.offset_left = spec[3] * r.size.x
		tr.offset_top = spec[4] * r.size.y
		tr.offset_right = tr.offset_left + r.size.x
		tr.offset_bottom = tr.offset_top + r.size.y


## A retail window: backdrop + ornamental border at `rect`, returning the
## content Control inset inside the border. `family` keys FAMILIES; an unknown
## family draws the backdrop only (still retail's own colour/rect).
func window(parent: Control, rect: Rect2i, family: String) -> Control:
	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP
	backdrop.position = Vector2(rect.position)
	backdrop.size = Vector2(rect.size)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(backdrop)
	var content := Control.new()
	content.position = Vector2(rect.position)
	content.size = Vector2(rect.size)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(content)
	if not FAMILIES.has(family):
		return content
	var fam: Dictionary = FAMILIES[family]
	var corners: Array = fam["corners"]
	var lt := ui.rect(int(corners[0])).size
	var rt := ui.rect(int(corners[1])).size
	var lb := ui.rect(int(corners[2])).size
	var rb := ui.rect(int(corners[3])).size
	piece(int(corners[0]), Vector2.ZERO, content)
	piece(int(corners[1]), Vector2(rect.size.x - rt.x, 0), content)
	piece(int(corners[2]), Vector2(0, rect.size.y - lb.y), content)
	piece(int(corners[3]), Vector2(rect.size.x - rb.x, rect.size.y - rb.y), content)
	_tile(content, fam["top"], Vector2(lt.x, 0), rect.size.x - lt.x - rt.x, true)
	_tile(content, fam["bottom"], Vector2(lb.x, rect.size.y - lb.y),
		rect.size.x - lb.x - rb.x, true)
	_tile(content, fam["left"], Vector2(0, lt.y), rect.size.y - lt.y - lb.y, false)
	_tile(content, fam["right"], Vector2(rect.size.x - rt.x, rt.y),
		rect.size.y - rt.y - rb.y, false)
	# Content inset past the corner art so text never sits on the ornament.
	content.position = Vector2(rect.position) + Vector2(lt.x, lt.y)
	content.size = Vector2(rect.size) - Vector2(lt.x + rt.x, lt.y + rb.y)
	return content


## cUI_Frame style 1. These mirrored corners and crests are not inventory trim.
func ornate_frame(parent: Control, rect: Rect2i) -> void:
	if ui == null: return
	var corner := frame_piece_size(319)
	var crest := frame_piece_size(315)
	var left := Vector2(rect.position)
	var right := float(rect.end.x)
	var middle := rect.get_center().x
	var top := left.y - corner.y
	var bottom := float(rect.end.y)
	for bit: Array in [
		[315,Vector2(middle-crest.x,top)], [318,Vector2(middle,top)],
		[316,Vector2(middle-crest.x,bottom)], [317,Vector2(middle,bottom)],
		[319,Vector2(left.x-corner.x,top)], [320,Vector2(right,top)],
		[321,Vector2(left.x-corner.x,bottom)], [322,Vector2(right,bottom)],
	]:
		frame_piece(parent,bit[0],bit[1],Vector2.ZERO)
	frame_piece(parent,312,Vector2(left.x,top),Vector2(rect.size.x,0))
	frame_piece(parent,314,Vector2(left.x,bottom+12),Vector2(rect.size.x,0))
	# The bottom corner's artwork starts partway through its atlas rect.
	var span := float(rect.size.y) + 14.0
	frame_piece(parent,311,Vector2(left.x-corner.x,left.y),Vector2(0,span))
	frame_piece(parent,313,Vector2(right+15,left.y),Vector2(0,span))


func frame_piece_size(id: int) -> Vector2:
	return Vector2((ui.mirrored(id).get("rect",ui.rect(id)) as Rect2i).size)


func frame_piece(parent: Control, id: int, at: Vector2, extent: Vector2) -> void:
	var mirror := ui.mirrored(id)
	var region := Rect2(mirror.get("rect",ui.rect(id)))
	var sheet := ui.sheet(id,tex_pak,_cache)
	if sheet == null or not region.has_area(): return
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = region
	var tile := TextureRect.new()
	tile.texture = atlas
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.flip_h = mirror.get("flip_h",false)
	tile.flip_v = mirror.get("flip_v",false)
	tile.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tile.stretch_mode = TextureRect.STRETCH_TILE
	tile.position = at
	tile.size = Vector2(extent.x if extent.x > 0 else region.size.x,
		extent.y if extent.y > 0 else region.size.y)
	parent.add_child(tile)


## Tile edge pieces along one axis until the span is covered, alternating the
## catalog variants deterministically. Pieces keep their own size; the last
## piece is clipped to the remaining span rather than stretched.
func _tile(parent: Control, ids: Array, start: Vector2, span: float, horizontal: bool) -> void:
	if ids.is_empty() or span <= 0.0:
		return
	var at := start
	var covered := 0.0
	var i := 0
	while covered < span:
		var id := int(ids[i % ids.size()])
		var r := ui.rect(id)
		var step := float(r.size.x if horizontal else r.size.y)
		if step <= 0.0:
			return
		var tr := piece(id, at, parent)
		if tr != null and covered + step > span:
			var remain := span - covered
			var region := Rect2(ui.rect(id))
			if horizontal:
				region.size.x = remain
				tr.size.x = remain
			else:
				region.size.y = remain
				tr.size.y = remain
			(tr.texture as AtlasTexture).region = region
		at += Vector2(step, 0) if horizontal else Vector2(0, step)
		covered += step
		i += 1


## Retail's default button face (UI_DEFAULT_BUTTON, element 110) as a 9-slice
## StyleBoxTexture, so a Godot Button carries retail's own art.
func button_style() -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	if ui == null or not ui.has(110):
		return sb
	var tex := ui.sheet(110, tex_pak, _cache)
	if tex == null:
		return sb
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = Rect2(ui.rect(110))
	sb.texture = atlas
	sb.texture_margin_left = 12.0
	sb.texture_margin_right = 12.0
	sb.texture_margin_top = 6.0
	sb.texture_margin_bottom = 6.0
	return sb


## Apply the retail face + button art to a Button. Text stays the caller's.
func style_button(button: Button) -> void:
	if theme != null:
		button.theme = theme
	var sb := button_style()
	if sb.texture != null:
		button.add_theme_stylebox_override("normal", sb)
		button.add_theme_stylebox_override("hover", sb)
		button.add_theme_stylebox_override("pressed", sb)
		button.add_theme_stylebox_override("focus", sb)
		button.add_theme_stylebox_override("disabled", sb)
		button.add_theme_color_override("font_color", Color(0.93, 0.87, 0.70))
		button.add_theme_color_override("font_hover_color", Color(1, 0.95, 0.8))
		button.add_theme_color_override("font_pressed_color", Color(0.8, 0.72, 0.55))
		button.add_theme_color_override("font_disabled_color", Color(0.55, 0.5, 0.4))


## Retail's close button art (UI_BUTT_CLOSE_UP/DN, elements 133/134).
func close_button(parent: Control, at: Vector2) -> Button:
	var button := Button.new()
	button.position = at
	button.flat = true
	button.custom_minimum_size = Vector2(33, 32)
	button.size = Vector2(33, 32)
	if ui != null and ui.has(133):
		var tex := ui.sheet(133, tex_pak, _cache)
		if tex != null:
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(ui.rect(133))
			var sb := StyleBoxTexture.new()
			sb.texture = atlas
			button.add_theme_stylebox_override("normal", sb)
			button.add_theme_stylebox_override("hover", sb)
			button.add_theme_stylebox_override("pressed", sb)
			button.add_theme_stylebox_override("focus", sb)
	parent.add_child(button)
	return button