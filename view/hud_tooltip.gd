extends Control
## Retail's control tooltip: a control's help id (cUI_Control+24, set by
## sub_850E48E) is shown once the pointer has rested on it for flt_88347E0 =
## 1/3 s (sub_850DBE6 stamps the hover start, sub_850E49C gates it). Text is
## the global.res resource, laid out with the owned AntiquaSSK face.
## ponytail: the tooltip window's own chrome/offset (UI_WND_TOOLTIP,
## sub_84FC13E/1FE) is not transcribed -- this draws the retail 0x9F000000
## backdrop with 4px padding beside the pointer, clamped to the canvas.

const TooltipFont := preload("res://view/tooltip_font.gd")
const Resources := preload("res://formats/resources.gd")
const DELAY := 0.3333333432674408
const PAD := 4.0
const WIDTH := 300

var _font: TooltipFont
var _resources: Resources
var _layout: Dictionary = {}
var _origin := Vector2.ZERO
var _box := Rect2()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1024, 768)
	visible = false


func mount(install: String) -> bool:
	_font = TooltipFont.new()
	if not _font.mount(install.path_join("font/antqs__.ttf")):
		_font = null
		return false
	_resources = Resources.new(install.path_join("scripts/us/global.res"))
	return true


func text_for(help_id: int) -> String:
	return Resources.presentation_text(_resources.by_id(help_id)) if _resources != null else ""


## Show `text` anchored at `at` (canvas pixels); empty hides.
func show_text(text: String, at: Vector2) -> void:
	if _font == null or text.strip_edges().is_empty():
		visible = false
		return
	_layout = _font.layout(text, WIDTH, true)
	var extent := Vector2(float(_layout["width"]), float(_layout["height"])) + Vector2(PAD, PAD) * 2.0
	var corner := at
	corner.x = clampf(corner.x, 0.0, size.x - extent.x)
	corner.y = clampf(corner.y, 0.0, size.y - extent.y)
	_box = Rect2(corner, extent)
	_origin = corner + Vector2(PAD, PAD)
	visible = true
	queue_redraw()


func _draw() -> void:
	if _layout.is_empty():
		return
	draw_rect(_box, TooltipFont.argb(0x9F000000))
	_font.draw(self, _layout, _origin, WIDTH, func(_id: int, _at: Vector2, _c: Color) -> float: return 0.0)
