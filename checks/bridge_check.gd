extends "res://checks/check.gd"
## Actual opening-area bridge: liquid-rendering cells have authored class0
## deck, class1/2 rails/water. LGP08230C90 and RUS004EC0B0 admit by the
## selected cell's low class/flag8, not its liquid-material high nibble.

const WEST := Vector2i(3223, 2546)
const EAST := Vector2i(3236, 2546)

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var walk := Walkable.new(world)
	for bound: bool in [false, true]:
		walk.interior = interior if bound else null
		for x in range(WEST.x, EAST.x + 1):
			var cell := Vector2i(x, WEST.y)
			var data := interior.cell_data(cell)
			if not expect(data.size() == Sacred.CELL, "actual bridge record must exist: %s" % cell):
				continue
			expect((data[31] & 15) == 0 and (data[30] & 8) == 0,
				"bridge crossing is authored lowclass0, not a material-based permission")
			expect(interior.parent_for_cell(cell).is_empty() and interior.support_ref_at(cell, 1) == 0,
				"opening bridge uses base support, not a fabricated child grid")
			expect(walk.is_open(cell.x, cell.y), "normal %s admission must retain deck %s" % ["support" if bound else "base", cell])
		for water: Vector2i in [Vector2i(3229, 2548), Vector2i(3227, 2545)]:
			var data := interior.cell_data(water)
			expect((data[31] & 15) in [1, 2] and not walk.is_open(water.x, water.y),
				"authored rail/water class must remain denied, without blanket water admission")
		var deck := Vector2i(3230, 2546)
		expect(walk.is_liquid(deck.x, deck.y), "deck keeps liquid rendering material despite ordinary admission")
		var window := PathWindow.new(walk)
		window.track(EAST, WEST, Vector2i.ZERO)
		expect(not window.current_path().is_empty(), "ordinary neighbor path must cross the actual liquid-marked deck")
	_check_crossing(world, statics, false)
	_check_crossing(world, statics, true)
	finish()

func _check_crossing(world: Sacred.World, statics: Sacred.Statics, direct: bool) -> void:
	var install := Sacred.find_install()
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var registry := ActorRegistry.new()
	var id := registry.spawn(1, Movement.world_to_cell(Movement.cell_center(EAST)), 119, 119)
	var actor := registry.get_actor(id)
	if not expect(preload("res://checks/movement_fixture.gd").configure(actor, install).is_empty(),
		"bridge actor must consume real native movement rate and steering"):
		return
	var sim := Sim.new()
	sim.interior = interior
	sim.walk = Walkable.new(world)
	sim.focus_actor_id = id
	if not direct:
		sim.path_window = PathWindow.new(sim.walk)
	var visited: Dictionary[Vector2i, bool] = {}
	for goal: Vector2i in [WEST, EAST]:
		var endpoint := Movement.world_to_cell(Movement.cell_center(goal))
		if not direct:
			sim.pending_goal_actor_id = id
			sim.pending_goal = goal
		for _tick in 900:
			if actor.cell == endpoint:
				break
			if direct:
				actor.local_command_direct = true
				actor.heading = (endpoint - actor.cell).normalized()
				actor.native_movement.local_target = endpoint
			var previous := actor.cell
			sim.tick_once(registry, actor.cell)
			visited[Movement.native_cell(Movement.cell_to_world(actor.cell))] = true
			expect(actor.cell.distance_to(previous) <= actor.native_movement.cell_budget(sim.last_elapsed) + 0.05,
				"bridge travel must be rate-bounded native displacement, never a teleport")
			expect(actor.support_ref == 0 and actor.support_layer == 0,
				"base bridge crossing must not invent actor support")
			if actor.cell == endpoint:
				break
		expect(actor.cell == endpoint, "ordinary %s must reach opposite bridge bank %s" % ["direct input" if direct else "destination", goal])
	for x in range(3227, 3234):
		expect(visited.has(Vector2i(x, WEST.y)), "normal travel must actually visit liquid-marked deck cell %d" % x)
	actor.heading = Vector2.ZERO
	actor.native_movement.local_target = Vector2(INF, INF)
	print("bridge_check\tdirect=%s\tcell=%s\tvisited=%d" % [direct, actor.cell, visited.size()])
