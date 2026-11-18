extends Control
## UI_Manager::help 84FC2DC, gameplay case1 / inventory case2: original
## rectangles and resource-id arrays at 880DB94/880DBA0. H toggles help;
## nothing is rearranged around the port's panels.
const TooltipFont := preload("res://view/tooltip_font.gd")
const Resources := preload("res://formats/resources.gd")
const GAME := [
	[9900, Rect2i(300, 100, 310, 30)],
	[9901, Rect2i(700, 270, 270, 200)],
	[9904, Rect2i(10, 270, 270, 200)],
]
const INVENTORY := [
	[9900, Rect2i(20,80,180,32)], [9920, Rect2i(215,20,430,190)],
	[9921, Rect2i(215,135,430,182)], [9922, Rect2i(140,450,440,128)],
	[9923, Rect2i(215,220,430,192)], [9925, Rect2i(40,625,170,16)],
	[9926, Rect2i(670,450,230,128)], [9927, Rect2i(60,730,250,192)],
	[9928, Rect2i(720,730,250,192)],
]
var _font := TooltipFont.new()
var _resources: Resources
var _entries: Array[Dictionary] = []

func _init(install: String) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1024, 768)
	_resources = Resources.new(install.path_join("scripts/us/global.res"))
	if not _font.mount(install.path_join("font/antqs__.ttf")):
		push_error(_font.error)
	visible = false

func show_context(inventory: bool) -> void:
	_entries.clear()
	for spec: Array in (INVENTORY if inventory else GAME):
		var rect: Rect2i = spec[1]
		var text := Resources.presentation_text(_resources.by_id(int(spec[0])))
		_entries.append({"rect":rect, "layout":_font.layout(text, rect.size.x, true)})
	queue_redraw()

func _draw() -> void:
	if _font.font == null: return
	for entry: Dictionary in _entries:
		var rect: Rect2i = entry["rect"]
		# Tooltip style513: native translucent backdrop, original text rect.
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, entry["layout"]["height"])), TooltipFont.argb(0x9F000000))
		_font.draw(self, entry["layout"], Vector2(rect.position), rect.size.x,
			func(_id: int, _at: Vector2, _color: Color) -> float: return 0.0)
