extends "res://checks/check.gd"
## Ordinary actor contact must not relocate the player in either direction.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var world := Sacred.World.new(install.path_join("world"))
	var walk := Walkable.new(world)

	var reg := ActorRegistry.new()
	var sim := Sim.new(30)
	sim.walk = walk
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	sim.interior = Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))

	# The hero stands; the walker starts NORTH of her, heading SOUTH
	# straight through her cell.
	var hero_id := reg.spawn(661, Vector2(3236.5, 2511.5), 119, 119)
	var hero := reg.get_actor(hero_id)
	var walker_id := reg.spawn(679, Vector2(3236.5, 2510.5), 40, 40)
	sim.focus_actor_id = hero_id
	var walker := reg.get_actor(walker_id)
	for actor: ActorState in [hero, walker]:
		actor.support_ref = sim.interior.initial_support_ref(Vector2i(actor.cell), actor.record_id, 1)
		actor.support_layer = 1 if actor.support_ref != 0 else 0
		expect(preload("res://checks/movement_fixture.gd").configure(actor, install).is_empty(),
			"contact actors must have actual native rate and steering inputs")
	walker.heading = Vector2(0, 1)  # south
	# A real local command toward the occupied cell exposes contact without
	# assuming how many native world units one elapsed update can consume.
	walker.native_movement.local_target = Movement.world_to_cell(Movement.cell_center(Vector2i(hero.cell)))

	var start_cell := hero.cell
	var stationary := hero.native_movement.world_position
	for i in 200:
		sim.advance(sim.tick_dt(), reg, hero.cell)
		if Vector2i(walker.cell) == Vector2i(start_cell): break
	expect(Vector2i(walker.cell) == Vector2i(start_cell)
		and hero.native_movement.world_position == stationary,
		"an NPC walking through the player does not move the player's world position")

	# Reverse ownership, not the trajectory: the focus actor can enter the
	# same cell without translating the standing NPC.
	sim.focus_actor_id = walker_id
	hero.cell = start_cell
	hero.native_movement.rebind_position(start_cell)
	var npc_at := hero.native_movement.world_position
	walker.cell = Vector2(3236.5, 2510.5)
	walker.native_movement.rebind_position(walker.cell)
	walker.heading = Vector2.DOWN
	walker.native_movement.local_target = Movement.world_to_cell(Movement.cell_center(Vector2i(start_cell)))
	for i in 100:
		sim.advance(sim.tick_dt(), reg, walker.cell)
		if Vector2i(walker.cell) == Vector2i(start_cell): break
	expect(Vector2i(walker.cell) == Vector2i(start_cell) and hero.native_movement.world_position == npc_at,
		"player movement through an NPC cell does not displace the NPC")


	print("creature_push_check\tOK")
	finish()
