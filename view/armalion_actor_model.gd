extends RefCounted
## Build the actor's complete rig before adding it to the scene tree.

const Source := preload("res://formats/armalion_source.gd")
const NativeProjection := preload("res://view/native_actor_shadow.gd")


static func build(source: Source, actor: Dictionary, frame_camera: bool) -> ModelView:
	var body := _body(source, actor["model"]["entry"], frame_camera)
	if body == null:
		return null
	var equipment: Dictionary = actor["equipment"]
	for slot: int in equipment:
		if not _attach(source, body, equipment[slot], slot, false):
			body.free()
			return null
	return body


## The published actor and its original support own the complete transform.
static func build_live(source: Source, session: GameSession, actor_id: int) -> ModelView:
	if session.registry == null or session.items == null \
			or session.native_source_context.get("armalion_build") != source.build:
		return null
	var actor := session.registry.get_actor(actor_id)
	if actor == null or actor.hp <= 0 or actor.native_runtime.get("armalion_build") != source.build \
			or not actor.native_movement.positioned:
		return null
	var placement := live_transform(source, actor)
	if not placement.is_finite(): return null
	var model: Dictionary = actor.native_runtime.get("model", {})
	var entry := int(model.get("entry", -1))
	if source.models.entry_name(entry) != model.get("name") or source.models.true_length(entry) != model.get("length"):
		return null

	var body := _body(source, entry, false)
	if body == null: return null
	for worn: ItemInstances.Instance in session.items.equipped_by(actor_id):
		var item := source.item_definition_by_id(worn.definition_id)
		var attachment := source.starter_armor(item, actor.native_type, worn.slot) if worn.slot == 1 \
			else source.weapon_attachment(item, worn.slot)
		if not _attach(source, body, attachment, worn.slot, true):
			body.free()
			return null
	if actor.native_motion != null and not body.apply_native_motion(source.models, actor.native_motion):
		body.free()
		return null
	body.transform = placement
	return body


static func live_transform(source: Source, actor: ActorState) -> Transform3D:
	var invalid := Transform3D(Basis.IDENTITY, Vector3.INF)
	if not actor.native_movement.positioned: return invalid
	var world := actor.native_movement.world_position
	var patch := source.world_patch(Movement.native_cell(world), actor.support_layer)
	if patch.is_empty() or patch.get("support_ref", 0) != actor.support_ref \
			or (actor.support_layer == 0 and (int(patch["flags"]) & 1) != 0):
		return invalid
	var point := Vector2(world)
	var direction := (NativeProjection.lattice_to_native(point + actor.facing)
		- NativeProjection.lattice_to_native(point)).normalized()
	if not direction.is_finite() or direction.is_zero_approx(): return invalid
	var basis := Basis(Vector3(direction.x, direction.y, 0), Vector3(-direction.y, direction.x, 0), Vector3.BACK)
	# WLD4 draws at half the original screen coordinates; the signed height fan
	# is itself halved before the source model projection (433530/4AFB10).
	var projection := NativeProjection.model_to_port().scaled(Vector3(0.5, 0.5, 1.0))
	var height := float(patch.get("support_height", 0))
	if patch["surface"] not in [1, 4]:
		var scale := 5.0 if source.build == "2001-12-11" \
			and (actor.support_layer != 0 or (int(patch["flags"]) & 2) != 0) else 1.0
		height += NativeProjection.fan_height(world, Vector4(patch["heights"]) * scale)
	var xy := Vector3((world.x - world.y) * (24.0 / Movement.CELL_TO_WORLD),
		-(world.x + world.y) * (12.0 / Movement.CELL_TO_WORLD), 0.0)
	return Transform3D(projection * basis, xy + projection.z * (height * 0.5))


static func _attach(source: Source, body: ModelView, item: Dictionary, slot: int, worn: bool) -> bool:
	if item.is_empty(): return false
	var entry: int = item["model"]["entry"]
	if slot == 1: return body.attach_authored_skin(source.models, entry, -1) != null
	return body.attach_socket(source.models, entry, item["socket"], -1, item["grip"], worn) != null


static func _body(source: Source, entry: int, frame_camera: bool) -> ModelView:
	var body := ModelView.new()
	body.set_texture_pak(source.textures)
	if body.setup(source.models, entry, frame_camera):
		return body
	body.free()
	return null
