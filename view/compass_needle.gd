extends Control
## The taskbar compass needle, transcribed from sub_85E7556 (LGP): UI_ARROW
## (17x57 on GUI_main_01) centred on (512, 710) and rotated by
## atan2(dx, dy) + pi/2, where (dx, dy) is sub_82BCF84's hero->target vector
## turned by 45 degrees. Drawn after the taskbar art, so it lies on the console.
## No target -> no needle (sub_82BCF84 returns 0).

const CENTER := Vector2(512.0, 710.0)
const ARROW := Rect2(0, 169, 17, 57)
## Slot 1 (side quest) marker: UI_COMPASS_BLUE orbiting at (30, 15).
const BLUE := Rect2(133, 137, 16, 15)
const BLUE_ORBIT := Vector2(30.0, 15.0)

var sheet: Texture2D
var _angle := 0.0
var _shown := false
var _marker_angle := 0.0
var _marker_alpha := 0.0
## Slot 2 (waypoint): UI_COMPASS_RED orbiting at (58, 29).
const RED := Rect2(133, 121, 16, 15)
const RED_ORBIT := Vector2(58.0, 29.0)
var _waypoint_angle := 0.0
var _waypoint_shown := false
## The temporary slot shares either atlas batch without owning either slot.
var _temporary_angle := 0.0
var _temporary_shown := false
var _temporary_inner := false


func set_waypoint(delta: Variant) -> void:
	var shown := delta is Vector2
	var angle := _waypoint_angle
	if shown:
		var v := compass_vector(delta)
		angle = atan2(v.x,v.y)+1.5707964
	if shown != _waypoint_shown or not is_equal_approx(angle,_waypoint_angle):
		_waypoint_shown = shown
		_waypoint_angle = angle
		queue_redraw()


func _init(sheet_texture: Texture2D) -> void:
	sheet = sheet_texture
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1024, 768)


func _ready() -> void:
	set_process(_temporary_shown)


func _process(_delta: float) -> void:
	_update_temporary_phase(Time.get_ticks_msec())


func set_temporary(delta: Variant) -> void:
	var shown := delta is Vector2
	var angle := _temporary_angle
	if shown:
		var v := compass_vector(delta)
		angle = atan2(v.x, v.y) + 1.5707964
	if shown == _temporary_shown and is_equal_approx(angle, _temporary_angle):
		return
	if shown != _temporary_shown:
		_temporary_shown = shown
		set_process(shown)
		if shown:
			_update_temporary_phase(Time.get_ticks_msec())
	_temporary_angle = angle
	queue_redraw()


func _update_temporary_phase(milliseconds: int) -> void:
	# sub_85E7556 uses the global stopwatch's uint32 milliseconds: switch
	# batches every ~300ms, rather than fading one sprite into the other.
	var inner := ((458129845 * (milliseconds & 0xffffffff)) & 0x2000000000) != 0
	if inner != _temporary_inner:
		_temporary_inner = inner
		queue_redraw()


## `delta` = target - hero in native world units (x east, y south).
static func compass_vector(delta: Vector2) -> Vector2:
	var a := 0.78539819
	var x := delta.x
	var y := -delta.y
	return Vector2(int(cos(a) * x - sin(a) * y), int(x * sin(a) + y * cos(a)))


func set_target(delta: Variant) -> void:
	var shown := delta is Vector2
	var angle := _angle
	if shown:
		var v := compass_vector(delta)
		angle = atan2(v.x, v.y) + 1.5707964
	if shown != _shown or not is_equal_approx(angle, _angle):
		_shown = shown
		_angle = angle
		queue_redraw()

## Side-quest marker: `delta` as for set_target (null hides); `alpha` 0..1 is
## sub_82BCF84's distance fade ((255 - (radius - d)) inside the last 255 units).
func set_marker(delta: Variant, alpha: float) -> void:
	var a := 0.0
	var angle := _marker_angle
	if delta is Vector2:
		var v := compass_vector(delta)
		angle = atan2(v.x, v.y) + 1.5707964
		a = alpha
	if not is_equal_approx(a, _marker_alpha) or not is_equal_approx(angle, _marker_angle):
		_marker_alpha = a
		_marker_angle = angle
		queue_redraw()


func marker_quad(angle: float, orbit: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p := corner * BLUE.size * 0.5
		points.append(Vector2(sin(angle) * orbit.x + CENTER.x + cos(angle) * p.x - sin(angle) * p.y,
			CENTER.y - cos(angle) * orbit.y + sin(angle) * p.x + cos(angle) * p.y))
	return points


func quad(angle: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p := corner * ARROW.size * 0.5
		points.append(Vector2(cos(angle) * p.x + CENTER.x - sin(angle) * p.y,
			sin(angle) * p.x + CENTER.y + cos(angle) * p.y))
	return points


func _draw_rect_quad(points: PackedVector2Array, region: Rect2, color: Color) -> void:
	var s := Vector2(sheet.get_size())
	var uv := [region.position / s, Vector2(region.end.x, region.position.y) / s,
		Vector2(region.position.x, region.end.y) / s, region.end / s]
	draw_primitive(PackedVector2Array([points[0], points[1], points[2]]), PackedColorArray([color]),
		PackedVector2Array([uv[0], uv[1], uv[2]]), sheet)
	draw_primitive(PackedVector2Array([points[1], points[3], points[2]]), PackedColorArray([color]),
		PackedVector2Array([uv[1], uv[3], uv[2]]), sheet)


func _draw() -> void:
	if sheet == null:
		return
	if _shown:
		_draw_rect_quad(quad(_angle), ARROW, Color.WHITE)
	if _temporary_shown:
		var orbit := BLUE_ORBIT if _temporary_inner else RED_ORBIT
		var region := BLUE if _temporary_inner else RED
		_draw_rect_quad(marker_quad(_temporary_angle, orbit), region, Color.WHITE)
	if _marker_alpha > 0.0:
		_draw_rect_quad(marker_quad(_marker_angle, BLUE_ORBIT), BLUE, Color(1, 1, 1, _marker_alpha))
	if _waypoint_shown:
		_draw_rect_quad(marker_quad(_waypoint_angle, RED_ORBIT), RED, Color.WHITE)
