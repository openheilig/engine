extends "res://checks/check.gd"
## Parent disappearance releases relation, not actor+36 by setter inference.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var reg := ActorRegistry.new()
	var focus_id := reg.spawn(1, Vector2(3236.5, 2511.5), 119, 119)
	var focus := reg.get_actor(focus_id)
	interior.place_focus(focus.cell, 1, 1)
	focus.support_ref = interior.support_ref()
	focus.support_layer = interior.support_layer()
	var parent := interior.parent_for_cell(Vector2i(focus.cell))
	var trigger: int = parent["trigger"]
	interior.replace_state(trigger, 3)
	var id := reg.spawn(679, Vector2(3226.5, 2520.98), 40, 40)
	var actor := reg.get_actor(id)
	actor.support_ref = interior.initial_support_ref(Vector2i(actor.cell), 679, 1)
	actor.support_layer = 1
	expect(preload("res://checks/movement_fixture.gd").configure(actor, install).is_empty(),
		"relation release actor must have actual native rate and steering inputs")
	if not expect(actor.support_ref != 0 and (interior.cell_data(Vector2i(actor.cell), actor.support_ref)[31] & 15) == 0,
		"boundary control must resolve actual class0 child before parent disappearance"):
		finish()
		return
	var sim := Sim.new()
	sim.interior = interior
	sim.walk = Walkable.new(world)
	sim.focus_actor_id = focus_id
	actor.heading = Vector2.DOWN
	actor.native_movement.local_target = Movement.world_to_cell(Movement.cell_center(Vector2i(3226, 2521)))
	for _tick in 60:
		sim.tick_once(reg, focus.cell)
		if floori(actor.cell.y) == 2521:
			break
	actor.heading = Vector2.ZERO
	actor.native_movement.local_target = Vector2(INF, INF)
	expect(floori(actor.cell.y) == 2521 and (interior.cell_data(Vector2i(actor.cell))[30] & 1) == 0,
		"ordinary movement must actually cross to the unparented base record")
	expect(actor.support_ref == 0 and actor.support_layer == 1,
		"parent disappearance must release only the static relation; ordinal is not reset by a relation/remembered-trigger setter")
	expect(interior.dynamic_support_orders(Vector2i(actor.cell), actor.support_ref) == PackedInt32Array([-1]),
		"relation-only release must regain the actual base draw phase even with retained ordinal")
	expect(interior.state(trigger) == 3 and focus.support_ref != 0 and focus.support_layer == 1,
		"NPC relation-only release must preserve focus identity/raw state")
	print("nonfocus_relation_only_check\tcell=%s\tsupport=%d\tlayer=%d\traw=%d" % [actor.cell, actor.support_ref, actor.support_layer, interior.state(trigger)])
	finish()
