extends Control
## The taskbar's sundial, transcribed from sub_85E7392 (LGP). Two 56x56 quads
## (+3204.. = +-28) centred at (513, 710.5) with x doubled, so each lands as a
## 112x56 ellipse: GUI_DAYNIGHTDISC rotated by the time of day
## ((hour*60 + minute) * 0.0043633236 rad, one turn per game day), then
## GUI_DAYNIGHTALPHA unrotated over it. Retail draws both before the taskbar
## art, so the console's window frames the dial.

const CENTER := Vector2(513.0, 710.5)
const HALF := 28.0
const RADIANS_PER_MINUTE := 0.0043633236
## Vertex order and UVs from the constructor (+3012..+3088 / +3204..+3244).
const CORNERS: Array[Vector2] = [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]
const UVS: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]

var disc: Texture2D
var alpha: Texture2D
var day_minutes := 8 * 60


func _init(disc_texture: Texture2D, alpha_texture: Texture2D) -> void:
	disc = disc_texture
	alpha = alpha_texture
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 85E7392 sets GL_LINEAR for both rotated disc and mask.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	size = Vector2(1024, 768)


func set_day_minutes(minutes: int) -> void:
	if minutes != day_minutes:
		day_minutes = minutes
		queue_redraw()


func _quad(angle: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for corner in CORNERS:
		var p := corner * HALF
		var v := cos(angle) * p.x - sin(angle) * p.y
		points.append(Vector2(v + v + CENTER.x, sin(angle) * p.x + cos(angle) * p.y + CENTER.y))
	return points


func _draw_quad(texture: Texture2D, points: PackedVector2Array) -> void:
	if texture == null:
		return
	# Triangle strip 0-1-2, 1-3-2.
	var uvs := PackedVector2Array(UVS)
	draw_primitive(PackedVector2Array([points[0], points[1], points[2]]), PackedColorArray([Color.WHITE]),
		PackedVector2Array([uvs[0], uvs[1], uvs[2]]), texture)
	draw_primitive(PackedVector2Array([points[1], points[3], points[2]]), PackedColorArray([Color.WHITE]),
		PackedVector2Array([uvs[1], uvs[3], uvs[2]]), texture)


func _draw() -> void:
	_draw_quad(disc, _quad(float(day_minutes) * RADIANS_PER_MINUTE))
	_draw_quad(alpha, _quad(0.0))
