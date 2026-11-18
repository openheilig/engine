extends Control
## ALT exposes the visible world's object names (80DC90C/80DC29A).
## Definition text uses the original base-name resource, never GRN filenames
## or type/debug labels. The existing renderer supplies visible mesh bounds.
const TooltipFont := preload("res://view/tooltip_font.gd")
var _font := TooltipFont.new()
var _rows: Array[Dictionary] = []

func _init(install: String) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _font.mount(install.path_join("font/antqs__.ttf")):
		push_error(_font.error)

func update_rows(rows: Array[Dictionary]) -> void:
	_rows = rows
	visible = not rows.is_empty()
	queue_redraw()

func _draw() -> void:
	if _font.font == null: return
	for row: Dictionary in _rows:
		var layout := _font.layout(str(row["name"]), 1024, false)
		var at: Vector2 = row["at"]
		at.x -= float(layout["width"]) * 0.5
		at.y -= _font.height
		# Native labels are not panels. Retain readable text on world art.
		var shadow := _font.layout(str(row["name"]), 1024, false, false, Color.BLACK)
		_font.draw(self, shadow, at+Vector2.ONE, 1024, Callable())
		_font.draw(self, layout, at, 1024, Callable())
