extends "res://checks/check.gd"
## Actor admission context must not leak from the focus into another actor.
func _init() -> void:
	super()
	var install := Sacred.find_install()
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var start := Vector2i(3236, 2511)
	interior.place_focus(Vector2(start) + Vector2(0.5, 0.5), 1, 1)
	var walk := Walkable.new(world)
	walk.interior = interior
	walk.support_ref = interior.support_ref()
	walk.support_layer = interior.support_layer()
	var reg := ActorRegistry.new()
	var blocked_id := reg.spawn(1, Vector2(start) + Vector2(0.5, 0.5), 119, 119)
	var target_id := reg.spawn(1, Vector2(start) + Vector2(3.5, 0.5), 119, 119)
	var sim := Sim.new()
	sim.walk = walk
	sim.interior = interior
	var target := reg.get_actor(target_id)
	target.support_ref = interior.support_ref()
	target.support_layer = interior.support_layer()
	sim.focus_actor_id = target_id
	for id: int in reg.ids():
		expect(preload("res://checks/movement_fixture.gd").configure(reg.get_actor(id), install) == "",
			"steering controls require their actual native profiles")
	var blocked := reg.get_actor(blocked_id)
	blocked.local_command_direct = false
	blocked.native_movement.local_target = target.cell
	blocked.heading = (target.cell - blocked.cell).normalized()
	for tick in 60:
		sim.tick_once(reg, target.cell)
	expect(Movement.native_cell(blocked.native_movement.world_position) == start,
		"an unowned base actor cannot cross base walls using focus-child admission")
	expect(walk.support_ref == interior.support_ref() and walk.support_layer == interior.support_layer(),
		"a nonfocus steering query must preserve the actual click/focus context")
	finish()
