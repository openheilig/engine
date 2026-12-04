extends Node2D
## Retail 80D620C/80F62C8: text is anchored at the pickup event's position,
## while the upward drift and font stay in screen space, independent of zoom.
const TooltipFont := preload("res://view/tooltip_font.gd")
const NativeProjection := preload("res://view/native_actor_shadow.gd")
var _camera: IsoCamera
var _font := TooltipFont.new()
var _notices: Array[Dictionary] = []

func _init(camera: IsoCamera, install: String) -> void:
	_camera = camera
	z_index = 1
	if not _font.mount(install.path_join("font/antqs__.ttf"), TooltipFont.HINT_SIZE):
		push_error(_font.error)

func announce(text: String, raw: Vector2i, layer: int, rgb: Color, gold: bool) -> void:
	if _notices.size() >= 32 or not _font.error.is_empty(): return
	var x := NativeProjection.LATTICE_X.x * raw.x + NativeProjection.LATTICE_Y.x * raw.y
	var y := NativeProjection.LATTICE_X.y * raw.x + NativeProjection.LATTICE_Y.y * raw.y
	var anchor := Vector2(x, y)
	anchor += Vector2(20.0, -120.0 - (20.0 if gold else 0.0) - (90.0 * layer if layer > 1 else 0.0))
	var layout := _font.layout(text if gold else text + " ", 1024, false, false, rgb)
	var ink: Array = layout["lines"][0]["tokens"]
	var shadow := layout.duplicate(true)
	for glyph: Dictionary in shadow["lines"][0]["tokens"]: glyph["color"] = Color.BLACK
	_notices.append({"anchor": Vector2i(anchor), "layout": layout, "shadow": shadow,
		"age": 0.0, "alpha": 255, "ink": ink})

func clear() -> void:
	_notices.clear()
	queue_redraw()

func advance(delta: float) -> void:
	if _notices.is_empty(): return
	for index in range(_notices.size() - 1, -1, -1):
		var entry := _notices[index]
		entry["age"] += delta
		entry["alpha"] = int(entry["alpha"] - 60.0 * delta)
		if entry["alpha"] < 0: _notices.remove_at(index)
	queue_redraw()

func _draw() -> void:
	var ui_scale := get_viewport_rect().size.y / IsoCamera.RETAIL_VIEW_HEIGHT
	for entry: Dictionary in _notices:
		var anchor: Vector2i = entry["anchor"]
		var screen := _camera.unproject_position(Vector3(anchor.x, -anchor.y, 0.0))
		var centered := Vector2(-int(entry["layout"]["width"] / 2.0), -25.0 * entry["age"])
		var origin := Vector2(Vector2i(screen / ui_scale + centered)) * ui_scale
		draw_set_transform(origin, 0.0, Vector2.ONE * ui_scale)
		var alpha := float(entry["alpha"]) / 255.0
		for glyph: Dictionary in entry["ink"]: glyph["color"].a = alpha
		for glyph: Dictionary in entry["shadow"]["lines"][0]["tokens"]: glyph["color"].a = alpha
		_font.draw(self, entry["shadow"], Vector2.ONE, 1024, Callable())
		_font.draw(self, entry["layout"], Vector2.ZERO, 1024, Callable())
