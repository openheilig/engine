extends SubViewport
## The taskbar weapon slot's item picture, transcribed from sub_85E5CA0 ->
## sub_8109CF8: the equipped weapon's own model drawn orthographically at one
## unit per pixel, looking straight down -Y with +Z up the screen, posed after
## the model loader's signed scale by its weapon.pak row (sub_814D4E8):
## v' = v * S(row+0) * Rx(row+4) * Ry(row+8)
## * Rz(row+12) + (row+16, 0, row+24), and its origin placed at the slot
## corner plus (16*row[28] - (row[20]-2), 16*row[29] - (row[21]-5))
## (sub_814D708).
## Godot is right-handed, so the native left-handed view is reproduced by
## viewing from below and mirroring Y: projected x/z are identical and the
## native depth order is kept.
## Ordinary icon draws disable world lighting (8109CF8 with no effect
## flags). ponytail: item effect overlay flags are not wired to this view.

const SIZE := 63

var _camera: Camera3D
var _holder: Node3D
var _view: PlayerView = null
var _definition := -1
## Render bounds relative to the 63px slot; native icons may overhang it.
var draw_origin := Vector2i.ZERO


func _init() -> void:
	size = Vector2i(SIZE, SIZE)
	transparent_bg = true
	own_world_3d = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_holder = Node3D.new()
	add_child(_holder)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.size = SIZE
	_camera.near = 0.05
	_camera.far = 5000.0
	add_child(_camera)


## Native pose matrix (row-vector) for one weapon.pak row, as a Godot
## Transform3D acting on native model coordinates.
static func pose(row: PackedByteArray) -> Transform3D:
	if row.size() < 30 or row.decode_float(0) == 0.0:
		return Transform3D.IDENTITY
	var s := row.decode_float(0)
	var rx := row.decode_float(4)
	var ry := row.decode_float(8)
	var rz := row.decode_float(12)
	# Row-vector matrices; Godot basis columns are the matrix rows.
	var mx := Basis(Vector3(1, 0, 0), Vector3(0, cos(rx), sin(rx)), Vector3(0, -sin(rx), cos(rx)))
	var my := Basis(Vector3(cos(ry), 0, -sin(ry)), Vector3(0, 1, 0), Vector3(sin(ry), 0, cos(ry)))
	var mz := Basis(Vector3(cos(rz), -sin(rz), 0), Vector3(sin(rz), cos(rz), 0), Vector3(0, 0, 1))
	# v*S*Rx*Ry*Rz == (Rz^T Ry^T Rx^T S) v in column form.
	var b := mz * my * mx * Basis.from_scale(Vector3(s, s, s))
	return Transform3D(b, Vector3(row.decode_float(16), 0.0, row.decode_float(24)))


static func origin_offset(row: PackedByteArray) -> Vector2:
	if row.size() < 30:
		return Vector2.ZERO
	var b20 := row.decode_s8(20)
	var b21 := row.decode_s8(21)
	return Vector2(16 * row[28] - (b20 - 2), 16 * row[29] - (b21 - 5))


## Show `definition`'s model (null/-1 clears). `anchor_offset` replaces the
## weapon-slot origin (sub_814D708) for callers that pass their own point:
## cInventoryEntry::render 834431A and cUI_Equipment 8560D56 hand 8109CF8
## the footprint centre, cell corner + 16*(w,h).
func show_item(models: Sacred.Models, tex_pak: Sacred.Pak, items: Sacred.Items,
		weapons: Sacred.Weapons, definition: int, anchor_offset: Variant = null) -> void:
	if definition == _definition:
		return
	_definition = definition
	if _view != null and is_instance_valid(_view.node):
		_view.node.queue_free()
	_view = null
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	if definition <= 0 or models == null or items == null or weapons == null:
		return
	var row := weapons.raw_row(items.weapon_row_of(definition))
	var effect := items.material_fx_of(definition)
	# 810A7C0 scrolls modes 1–4 only. The opaque Sereish icon has no sweep.
	if effect.x not in [1, 2, 3, 4]:
		effect = Vector2i.ZERO
	var view := PlayerView.new(models, items.name_of(definition), tex_pak, items.texture_of(definition), effect)
	if view.node == null:
		return
	_holder.add_child(view.node)
	if not view.place_object(Vector2.ZERO, Vector2(1, 0), 0.0, items.category_of(definition)):
		view.node.queue_free()
		return
	_view = view
	for surface in view._mesh.get_surface_override_material_count():
		var material := view._mesh.get_surface_override_material(surface) as ShaderMaterial
		material.set_shader_parameter(&"ambient_value", 1.0)
	# 810DBBC converts the GRN before the weapon pose.
	var scale := view._native_model_scale
	var model_basis := Basis.from_scale(Vector3(scale.x, -scale.y, scale.z))
	view.node.transform = Transform3D(Basis.from_scale(Vector3(1, -1, 1)), Vector3.ZERO) \
		* pose(row) * Transform3D(model_basis, Vector3.ZERO)
	var offset: Vector2 = origin_offset(row) if anchor_offset == null else anchor_offset
	# The native item draw is not scissored to its slot. Derive the target
	# from the posed model rather than clipping long blades/hilts at 63px.
	var bounds := (view.node.transform * view._mesh.transform) * view._mesh.mesh.get_aabb()
	var lo := Vector2(bounds.position.x, -bounds.end.z) + offset
	var hi := Vector2(bounds.end.x, -bounds.position.z) + offset
	draw_origin = Vector2i(floori(lo.x) - 2, floori(lo.y) - 2)
	var end := Vector2i(ceili(hi.x) + 2, ceili(hi.y) + 2)
	size = (end - draw_origin).max(Vector2i(2, 2))
	_camera.size = size.y
	var center := Vector2(draw_origin) + Vector2(size) * 0.5
	_camera.transform = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)),
		Vector3(center.x - offset.x, -2000.0, offset.y - center.y))
	render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if effect.x != 0 else SubViewport.UPDATE_ONCE
