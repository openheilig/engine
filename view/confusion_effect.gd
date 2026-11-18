extends Control
## ponytail: authored canvas spiral, not native FX816's particle/raster parity.
var _points := PackedVector2Array()
var _radius := 24.0
var _phase := 0.0
func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_points.resize(65)

func update_actor(rect: Rect2, remaining: float) -> void:
	position = rect.get_center()
	_radius = clampf(rect.size.x * 0.6, 16.0, 42.0)
	_phase = remaining * 2.0
	visible = true
	queue_redraw()

func _draw() -> void:
	for i in _points.size():
		var f := float(i) / float(_points.size() - 1)
		var angle := f * TAU * 3.0 + _phase
		_points[i] = Vector2(cos(angle) * _radius, sin(angle) * _radius * 0.35 - f * 42.0 + 18.0)
	draw_polyline(_points, Color(1.0, 0.95, 0.65, 0.9), 2.0, true)
