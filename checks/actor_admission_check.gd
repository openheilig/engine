extends "res://checks/check.gd"
## Native actor canWalk rejects class2 without its flag/effect exception.
## Guarded bounded-route hero/novice snapshots have flags500=0, no effects.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var start := Vector2(3236.5, 2517.5)
	interior.place_focus(start, 1, 1)
	var walk := Walkable.new(world)
	walk.interior = interior
	walk.support_ref = interior.support_ref()
	walk.support_layer = interior.support_layer()
	var actor := ActorState.new()
	actor.record_id = 1
	expect(preload("res://checks/movement_fixture.gd").configure(actor, install).is_empty(), "actual ordinary actor movement inputs configure")
	var step_budget := actor.native_movement.cell_budget(1.0 / 60.0)
	var blocked := Vector2i(3235, 2517)
	var data := interior.cell_data(blocked, walk.support_ref)
	if expect(data.size() == Sacred.CELL and (data[31] & 15) == 2,
		"real class2 control remains distinct from missing data/class1"):
		var point := start
		for _tick in 15:
			point = Movement.sweep(point, Vector2.LEFT * step_budget, walk)
		expect(floori(point.x) == floori(start.x),
			"unprivileged ordinary actor must not traverse the native class2 blocker")
	var open_point := Movement.sweep(start, Vector2.RIGHT * step_budget, walk)
	expect(open_point.x > start.x,
		"native class2 refusal cannot suppress actual admitted class0 movement")
	finish()
