extends RefCounted
## Explicit level-one, unequipped ordinary actor controls. Creature, Balance and
## ActorStats own their inputs; no selected-session equipment bonus is assumed.
static func configure(actor: ActorState, install: String) -> String:
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	var balance := Sacred.Balance.new(install)
	var speeds := creatures.speed(actor.record_id)
	if not creatures.has(actor.record_id) or not balance.found:
		return "movement fixture authored metadata missing"
	if creatures.class_of(actor.record_id) == 4 or actor.record_id == 5:
		return "movement fixture is only an unequipped ordinary leaf control"
	var attributes := creatures.base_all(actor.record_id)
	var curve := Vector3(balance.f32(500), balance.f32(504), balance.f32(508))
	var stats := ActorStats.movement_percentages(actor.record_id, attributes, [], 1, [], curve, actor.native_flags)
	if stats.has("error"):
		return str(stats["error"])
	var error := actor.native_movement.configure(speeds.x, speeds.y, int(stats["movement"]),
		1.0, balance.f32(1792), 2 if creatures.class_of(actor.record_id) == 1 else 1)
	if not error.is_empty():
		return error
	return actor.native_movement.configure_steering(creatures.flags_of(actor.record_id), false, 0)
