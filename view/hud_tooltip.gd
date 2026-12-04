extends "res://view/retail_text_surface.gd"
## 850E49C's hover delay; 85EE2BE's text box, alignment and edge guards.
const DELAY := 0.3333333432674408
const Resources := preload("res://formats/resources.gd")
var _resources: Resources
var _layout: Dictionary = {}
var _text := ""
var _available := 0
var _framed := false

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()

func mount(install: String, pak: Sacred.Pak, ui: UiElements) -> void:
	var setup := configure_retail(install, pak, ui, TooltipFont.HINT_SIZE)
	if not setup["ok"]: push_error(setup["error"])
	_resources = Resources.new(install.path_join("scripts/us/global.res"))

func text_for(help_id: int) -> String:
	return Resources.presentation_text(_resources.by_id(help_id)) if _resources != null else ""

## A passive hover never consumes a button press or survives leaving its window.
func bind_hint(button: BaseButton, text: String, offset: Vector2, centered: bool) -> void:
	var timer := Timer.new()
	timer.one_shot = true
	button.add_child(timer)
	button.mouse_entered.connect(func() -> void: timer.start(DELAY))
	button.mouse_exited.connect(func() -> void: timer.stop(); hide())
	button.visibility_changed.connect(func() -> void:
		if not button.is_visible_in_tree(): timer.stop(); hide())
	timer.timeout.connect(func() -> void:
		if button.is_visible_in_tree():
			var local := get_parent_control().get_global_transform_with_canvas().affine_inverse()
			show_text(text, local * (button.get_global_transform_with_canvas() * offset), centered, not centered))

func show_text(text: String, at: Vector2, centered := false, framed := true) -> void:
	if not _mount_error.is_empty() or text.strip_edges().is_empty():
		hide()
		return
	var parent := get_parent_control()
	var bounds := parent.get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()
	var available := maxi(1, floori(bounds.size.x) - 48)
	if text != _text or available != _available or framed != _framed:
		_text = text
		_available = available
		_framed = framed
		_layout = _font.layout(text, available, true)
		size = Vector2(_layout["width"] + 8, _layout["height"] + 4)
		queue_redraw()
	var fit := minf(1.0, minf(maxf(1.0, bounds.size.x - 48.0) / size.x,
		maxf(1.0, bounds.size.y - 48.0) / size.y))
	scale = Vector2.ONE * fit
	var extent := size * fit
	var corner := at - (extent * 0.5).floor() if centered else at
	corner = corner.max(bounds.position + Vector2(16,16))
	if corner.x + extent.x + 16.0 > bounds.end.x: corner.x = bounds.end.x - 32.0 - extent.x
	if corner.y + extent.y + 16.0 > bounds.end.y: corner.y = bounds.end.y - 32.0 - extent.y
	position = corner
	show()

func _draw() -> void:
	if _layout.is_empty(): return
	draw_rect(Rect2(Vector2.ZERO, size), TooltipFont.argb(0x9F000000))
	if _framed: _draw_border()
	_font.draw(self, _layout, Vector2(4,0), _available, _draw_inline_icon)
