extends PlayerView
## Uses the session's physical item pose, not a second render-frame clock.
var definition_id: int
var raw_position := Vector3(INF, INF, INF)
var rotation := Vector3.ZERO
var support_ref := -1
var support_layer := -1

func _init(models: Sacred.Models, items: Sacred.Items, definition: int, textures: Sacred.Pak) -> void:
	super(models, items.name_of(definition), textures, items.texture_of(definition), items.material_fx_of(definition))

func update_pose(point: Vector3, angles: Vector3, support: int, layer: int) -> bool:
	if point == raw_position and angles == rotation and support == support_ref and layer == support_layer:
		return false
	raw_position = point
	rotation = angles
	support_ref = support
	support_layer = layer
	var cell := Movement.world_to_cell(Vector2i(point.x, point.y))
	var basis := NativeActorShadow.actor_basis(cell, Vector2.RIGHT, Vector3.ONE)
	basis *= Basis.from_euler(angles) * Basis.from_scale(_native_model_scale)
	_place_native_transform(cell, basis, point.z)
	return true
