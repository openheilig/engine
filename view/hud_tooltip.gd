extends Control
## Retail's control tooltip: a control's help id (cUI_Control+24, set by
## sub_850E48E) is shown once the pointer has rested on it for flt_88347E0 =
## 1/3 s (sub_850DBE6 stamps the hover start, sub_850E49C gates it). Text is
## the global.res resource, laid out with the owned AntiquaSSK face.
## Native taskbar hints center on the hovered control (85E7C18), then
## apply the native 85EE2BE edge guards. Other callers own top-left anchors.

const TooltipFont := preload("res://view/tooltip_font.gd")
const Resources := preload("res://formats/resources.gd")
const DELAY := 0.3333333432674408
const PAD := 4.0
const WIDTH := 300
const TASKBAR_FONT := 17 # Retail font 1: floor(13 * 96 / 72).

var _font: TooltipFont
var _resources: Resources
var _layout: Dictionary = {}
var _origin := Vector2.ZERO
var _box := Rect2()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1024, 768)
	visible = false


func mount(install: String, pixel_size: int = TooltipFont.NOMINAL) -> bool:
	_font = TooltipFont.new()
	if not _font.mount(install.path_join("font/antqs__.ttf"), pixel_size):
		_font = null
		return false
	_resources = Resources.new(install.path_join("scripts/us/global.res"))
	return true


func text_for(help_id: int) -> String:
	return Resources.presentation_text(_resources.by_id(help_id)) if _resources != null else ""


## Show `text` at a top-left anchor, or centered at a native taskbar anchor.
func show_text(text: String, at: Vector2, centered: bool = false) -> void:
	if _font == null or text.strip_edges().is_empty():
		visible = false
		return
	var width := 512 if centered else WIDTH
	_layout = _font.layout(text, width, true)
	var pad := Vector2(PAD, 0.0 if centered else PAD)
	var extent := Vector2(float(_layout["width"]) + 2.0 * PAD,
		float(_layout["height"]) + (4.0 if centered else 2.0 * PAD))
	var corner := at
	if centered:
		# 85EE2BE centers first, then applies the native margin guards.
		corner = (corner - (extent * 0.5).floor()).max(Vector2(16, 16))
		if corner.x + extent.x + 16.0 > size.x:
			corner.x = size.x - 32.0 - extent.x
		if corner.y + extent.y + 16.0 > size.y:
			corner.y = size.y - 32.0 - extent.y
	else:
		corner.x = clampf(corner.x, 0.0, size.x - extent.x)
		corner.y = clampf(corner.y, 0.0, size.y - extent.y)
	_box = Rect2(corner, extent)
	_origin = corner + pad
	visible = true
	queue_redraw()


func _draw() -> void:
	if _layout.is_empty():
		return
	draw_rect(_box, TooltipFont.argb(0x9F000000))
	_font.draw(self, _layout, _origin, WIDTH, func(_id: int, _at: Vector2, _c: Color) -> float: return 0.0)
