extends Control
## Screen-space target feedback; Main supplies the accepted actor projection.
var _fraction := 1.0
var _label := Label.new()

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.position = Vector2(-140, -70)
	_label.size = Vector2(280, 28)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 1)
	_label.add_theme_constant_override("shadow_offset_y", 1)
	add_child(_label)

func update_target(title: String, hp: int, maximum: int, centre: Vector2) -> void:
	visible = hp > 0 and maximum > 0
	if not visible: return
	position = centre
	_fraction = clampf(float(hp) / float(maximum), 0.0, 1.0)
	_label.text = "%s  %d / %d" % [title, hp, maximum]
	queue_redraw()

func _draw() -> void:
	draw_arc(Vector2.ZERO, 29.0, 0.0, TAU, 64, Color(0.15, 0.1, 0.08, 0.9), 5.0, true)
	draw_arc(Vector2.ZERO, 29.0, -PI / 2, -PI / 2 + TAU * _fraction, 64,
		Color(0.85, 0.16, 0.12), 3.0, true)
