extends HBoxContainer
## A cycling value (‹ value ›): touch-sized arrows instead of a popup list.

signal item_selected(index: int)

var selected := 0
var _items := PackedStringArray()
var _value: Label
var _prev: Button
var _next: Button

var item_count: int:
	get:
		return _items.size()


func _init() -> void:
	add_theme_constant_override("separation", 6)
	_prev = _arrow("‹", -1)
	_value = Label.new()
	_value.custom_minimum_size.x = 100
	_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_value)
	_next = _arrow("›", 1)


func _arrow(glyph: String, step: int) -> Button:
	var button := Button.new()
	button.text = glyph
	button.custom_minimum_size = Vector2(44, 44)
	button.pressed.connect(func() -> void:
		select(posmod(selected + step, _items.size()))
		item_selected.emit(selected))
	add_child(button)
	return button


func set_items(items: PackedStringArray) -> void:
	_items = items
	select(clampi(selected, 0, maxi(0, _items.size() - 1)))


## Silent: programmatic selection does not emit item_selected.
func select(index: int) -> void:
	selected = index
	_value.text = _items[index] if index >= 0 and index < _items.size() else ""


func set_locked(locked: bool) -> void:
	_prev.disabled = locked
	_next.disabled = locked
	_value.modulate.a = 0.45 if locked else 1.0
