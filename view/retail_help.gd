extends "res://view/retail_text_surface.gd"
## UI_Manager::help 84FC2DC, gameplay case1 / inventory case2: original
## rectangles and resource-id arrays at 880DB94/880DBA0. H toggles help;
## nothing is rearranged around the port's panels.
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
const MAP := [
	[9900, Rect2i(250,100,310,30)], [9950, Rect2i(350,200,300,200)],
	[9951, Rect2i(50,200,250,192)], [9952, Rect2i(700,200,250,128)],
	[9953, Rect2i(100,600,300,192)], [9954, Rect2i(600,680,200,128)],
]
const PAGES := {1: GAME, 2: INVENTORY, 6: MAP}
var context := 0
var _resources: Resources
var _entries: Array[Dictionary] = []

func _init(install: String, pak: Sacred.Pak, ui: UiElements) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1024, 768)
	_resources = Resources.new(install.path_join("scripts/us/global.res"))
	var setup := configure_retail(install, pak, ui, TooltipFont.HINT_SIZE)
	if not setup["ok"]: push_error(setup["error"])
	visible = false

func show_context(page: int) -> void:
	if context == page: return
	context = page
	_entries.clear()
	for spec: Array in PAGES[page]:
		var rect: Rect2i = spec[1]
		var text := Resources.presentation_text(_resources.by_id(int(spec[0])))
		var layout := _font.layout(text, rect.size.x - 16, true, true)
		rect.size.y = int(layout["height"]) + 4
		rect.position.y = mini(rect.position.y, maxi(0, 768 - rect.size.y))
		_entries.append({"rect": rect, "layout": layout})
	queue_redraw()

func _draw() -> void:
	if _font.font == null: return
	for entry: Dictionary in _entries:
		var rect: Rect2i = entry["rect"]
		# Tooltip style513: native translucent backdrop, original text rect.
		draw_rect(Rect2(rect), TooltipFont.argb(0x9F000000))
		_font.draw(self, entry["layout"], Vector2(rect.position) + Vector2(4,0),
			rect.size.x - 16, _draw_inline_icon)
