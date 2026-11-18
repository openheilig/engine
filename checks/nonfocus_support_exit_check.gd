extends "res://checks/check.gd"
## Real child-supported nonfocus walk/contact exit, actual base producer/save joins.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	_check_exit(world, statics, false)
	_check_exit(world, statics, true)
	finish()

func _check_exit(world: Sacred.World, statics: Sacred.Statics, contact: bool) -> void:
	var install := Sacred.find_install()
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var reg := ActorRegistry.new()
	var focus_cell := Vector2(3236.5, 2511.5)
	interior.place_focus(focus_cell, 1, 1)
	var focus_id := reg.spawn(1, focus_cell, 119, 119)
	var focus := reg.get_actor(focus_id)
	focus.support_ref = interior.support_ref()
	focus.support_layer = interior.support_layer()
	var parent := interior.parent_for_cell(Vector2i(focus_cell))
	var trigger: int = parent["trigger"]
	interior.replace_state(trigger, 3)
	var position := Vector2(3237.5, 2519.5) if contact else Vector2(3237.5, 2519.98)
	var npc_id := reg.spawn(679, position, 40, 40)
	var npc := reg.get_actor(npc_id)
	npc.support_ref = interior.initial_support_ref(Vector2i(position), 679, 1)
	npc.support_layer = 1
	if not expect(npc.support_ref != 0 and (interior.cell_data(Vector2i(position), npc.support_ref)[31] & 15) == Sacred.Regions.DOOR,
		"nonfocus control starts on the admitted eastern authored door"):
		return
	var sim := Sim.new()
	sim.interior = interior
	sim.walk = Walkable.new(world)
	sim.focus_actor_id = focus_id
	for id: int in reg.ids():
		expect(preload("res://checks/movement_fixture.gd").configure(reg.get_actor(id), install).is_empty(), "support controls must have actual native movement inputs")
	var mover_id := ActorRegistry.INVALID_ID
	if contact:
		# Contact needs real integer travel into the occupant's actual point,
		# not a cell-center target that can equal the rounded mover start.
		var occupied := Movement.cell_to_world(npc.cell)
		mover_id = reg.spawn(679, Movement.world_to_cell(occupied - Vector2i(0, 1)), 40, 40)
		var mover := reg.get_actor(mover_id)
		mover.support_ref = interior.initial_support_ref(Vector2i(mover.cell), 679, 1)
		mover.support_layer = 1
		expect(preload("res://checks/movement_fixture.gd").configure(mover, install).is_empty(), "contact mover has actual authored movement inputs")
		mover.heading = Vector2.DOWN
		mover.native_movement.local_target = Movement.world_to_cell(occupied)
	else:
		# Stop on the authored STEP. Neither the boundary crossing nor the
		# center is promised within one native elapsed update.
		npc.native_movement.local_target = Movement.world_to_cell(Movement.cell_center(Vector2i(3237, 2520)))
		npc.heading = Vector2.DOWN
	for _tick in 60:
		sim.tick_once(reg, focus.cell)
		if floori(npc.cell.y) == 2520:
			break
	if mover_id != ActorRegistry.INVALID_ID:
		var mover := reg.get_actor(mover_id)
		mover.heading = Vector2.ZERO
		mover.native_movement.local_target = Vector2(INF, INF)
	npc.heading = Vector2.ZERO
	npc.native_movement.local_target = Vector2(INF, INF)
	expect(floori(npc.cell.y) == 2520, "ordinary %s must actually reach authored STEP" % ("contact" if contact else "walk"))
	expect(npc.support_ref == 0 and npc.support_layer == 0, "nonfocus authored STEP must refresh its own relation/output ordinal")
	expect(interior.state(trigger) == 3 and focus.support_ref != 0 and focus.support_layer == 1,
		"nonfocus STEP release must not rewrite focus raw state or copy/release focus support")
	for waypoint: Vector2i in [Vector2i(3237, 2520), Vector2i(3237, 2521)]:
		_walk_to(sim, reg, npc, waypoint)
	expect(npc.cell == Movement.world_to_cell(Movement.cell_center(Vector2i(3237, 2521))), "nonfocus actor must actually exit onto admitted exterior terrain")
	expect(npc.support_ref == 0 and npc.support_layer == 0, "exterior NPC cannot retain initial child identity")
	var orders := interior.dynamic_support_orders(Vector2i(npc.cell), npc.support_ref)
	expect(orders == PackedInt32Array([-1]), "exterior NPC must regain its actual base draw phase")
	var snapshot := SaveState.snapshot({"registry": reg, "player_id": focus_id, "tick": sim.tick})
	var saved: Dictionary = {}
	for entry: Dictionary in snapshot["actors"]:
		if entry["id"] == npc_id:
			saved = entry
	expect(not saved.is_empty() and saved.get("support_ref", -1) == 0 and saved.get("support_layer", -1) == 0,
		"actual moved/displaced identity must be what SaveState snapshots")
	expect(interior.state(trigger) == 3 and focus.cell == focus_cell and focus.support_ref != 0,
		"all NPC travel must leave stationary focus identity/raw trigger untouched")
	print("nonfocus_support_exit_check\tcontact=%s\tcell=%s\tsupport=%d\tlayer=%d\torders=%s\traw=%d" % [contact, npc.cell, npc.support_ref, npc.support_layer, orders, interior.state(trigger)])

func _walk_to(sim: Sim, reg: ActorRegistry, actor: ActorState, target: Vector2i) -> void:
	var endpoint := Movement.world_to_cell(Movement.cell_center(target))
	for _tick in 60:
		var delta := endpoint - actor.cell
		if delta == Vector2.ZERO:
			break
		actor.native_movement.local_target = endpoint
		actor.heading = delta.normalized()
		sim.tick_once(reg, reg.get_actor(sim.focus_actor_id).cell)
	actor.heading = Vector2.ZERO
	actor.native_movement.local_target = Vector2(INF, INF)
	expect(actor.cell == endpoint, "authored NPC route waypoint must be reached: %s" % target)
