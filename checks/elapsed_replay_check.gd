extends "res://checks/check.gd"
## Real owned navigation/source speed inputs; no renderer or timestamp probes.
const Fixture := preload("res://checks/movement_fixture.gd")
const START := Vector2i(3236, 2511)
const INTERVALS := [0.007, 0.013, 0.029, 0.011, 0.023, 0.019, 0.031, 0.017]
var install := ""
var models: Sacred.Models
var definitions: Sacred.Items
var balance: Sacred.Balance

func _init() -> void:
	super()
	install = Sacred.find_install()
	if not expect(not install.is_empty(), "owned install is required"):
		finish()
		return
	models = Sacred.Models.new(Sacred.Pak.new(install.path_join("pak/models.pak")))
	definitions = Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	balance = Sacred.Balance.new(install)
	var session := _session()
	var sim: Sim = session["sim"]
	var reg: ActorRegistry = session["registry"]
	var actor := reg.get_actor(1)
	var path := "user://_elapsed_replay_check.inputs"
	var recorder := Replay.Recorder.new(path, sim.tick_hz, actor.cell, 1)
	if not expect(recorder.is_open(), "elapsed recording opens"):
		finish()
		return
	var expected: Array = []
	sim.output_hook = func(_tick: int, _count: int, _event: Dictionary) -> void:
		expected.append(SaveState.snapshot(session))
	var midway: Dictionary = {}
	for index in INTERVALS.size():
		var tick := index + 1
		var heading := Vector2.RIGHT if tick < 5 else Vector2.ZERO
		var direct := tick < 5
		var goal := START + Vector2i.RIGHT if tick == 5 else PathWindow.NO_GOAL
		var route := START if tick == 2 else PathWindow.NO_GOAL
		var target := Vector2(START) + Vector2(3.5, 0.5) if direct else Vector2(INF, INF)
		expect(recorder.write_input(tick, heading, INTERVALS[index], goal, route, direct,
			actor.native_movement.mode, target) == OK, "actual elapsed input records")
		_apply(session, heading, goal, route, direct, target, INTERVALS[index])
		if tick == 6:
			midway = SaveState.snapshot(session)
	recorder.close()
	var replay_session := _session()
	var actual: Array = []
	var replay_sim: Sim = replay_session["sim"]
	replay_sim.output_hook = func(_tick: int, _count: int, _event: Dictionary) -> void:
		actual.append(SaveState.snapshot(replay_session))
	expect(Replay.replay(path, replay_sim, replay_session["registry"], 1) == OK,
		"explicit elapsed replay succeeds")
	expect(actual == expected, "all authoritative native/path states replay identically")
	replay_sim.output_hook = Callable()
	for control: String in ["skip", "nudge", "origin"]:
		var negative := _session()
		var observed: Array = []
		var negative_sim: Sim = negative["sim"]
		negative_sim.output_hook = func(_tick: int, _count: int, _event: Dictionary) -> void:
			observed.append(SaveState.snapshot(negative))
		var at := 5 if control == "origin" else 1
		expect(Replay.replay(path, negative_sim, negative["registry"], 1, at, control, Vector2i(1, 0)) == OK,
			"negative replay still advances every explicit elapsed update")
		expect(observed != expected, "%s is a real native/path divergence" % control)
		negative_sim.output_hook = Callable()
	# Restore active destination traversal into already-mutated live objects.
	sim.output_hook = Callable()
	expect(midway["sim"]["path_window"]["goal"] != [PathWindow.NO_GOAL.x, PathWindow.NO_GOAL.y],
		"continuation control must save an active native destination")
	expect(SaveState.restore(JSON.parse_string(JSON.stringify(midway, "", true, true)), session) == "",
		"mid-path native controls restore through disk JSON number conversion")
	for index in range(6, INTERVALS.size()):
		_apply(session, Vector2.ZERO, PathWindow.NO_GOAL, PathWindow.NO_GOAL,
			false, Vector2(INF, INF), INTERVALS[index])
	expect(SaveState.snapshot(session) == expected[-1],
		"save/reset/restore continuation preserves exact residues and path cursor")
	var bad := midway.duplicate(true)
	bad["sim"]["path_step"] = 999999
	var before := SaveState.snapshot(session)
	var retained := reg.get_actor(1)
	expect(SaveState.restore(bad, session) != "" and reg.get_actor(1) == retained
		and SaveState.snapshot(session) == before, "bad continuation is transactional")
	# Malformed protocol never guesses a nominal elapsed clock.
	var initial := _session()
	var initial_actor: ActorState = initial["registry"].get_actor(1)
	var valid_header := "header\tfmt=%d\ttickhz=60\tspawn=%s\tplayerid=1\t\n" % [Replay.FORMAT_VERSION, Replay._json([initial_actor.cell.x, initial_actor.cell.y])]
	var missing_elapsed := {"tick": 1, "heading": [1.0, 0.0],
		"goal": [PathWindow.NO_GOAL.x, PathWindow.NO_GOAL.y],
		"route": [PathWindow.NO_GOAL.x, PathWindow.NO_GOAL.y], "direct": true,
		"mode": initial_actor.native_movement.mode, "local_target": null, "input_clock": {}}
	for data: String in [valid_header.replace("fmt=%d" % Replay.FORMAT_VERSION, "fmt=2"),
			valid_header.replace("fmt=%d" % Replay.FORMAT_VERSION, "fmt=3"),
			valid_header + "gap\ttick=1\tdropped=1\t\n",
			valid_header + "input\tdata=%s\t\n" % Replay._json(missing_elapsed)]:
		var invalid := "user://_elapsed_replay_check.invalid"
		FileAccess.open(invalid, FileAccess.WRITE).store_string(data)
		var untouched := _session()
		var saved := SaveState.snapshot(untouched)
		expect(Replay.replay(invalid, untouched["sim"], untouched["registry"], 1) != OK
			and SaveState.snapshot(untouched) == saved, "old/unknown/missing elapsed replay fails without mutation")
	print("elapsed_replay_check\tOK")
	finish()

func _session() -> Dictionary:
	var world := Sacred.World.new(install.path_join("world"))
	var walk := Walkable.new(world)
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	walk.interior = interior
	var reg := ActorRegistry.new()
	reg.spawn(1, Vector2(START) + Vector2(0.5, 0.5), 119, 119)
	var actor := reg.get_actor(1)
	actor.native_type = 1
	actor.support_ref = interior.initial_support_ref(START, 1, 1)
	actor.support_layer = 1 if actor.support_ref != 0 else 0
	expect(Fixture.configure(actor, install).is_empty(), "actual source movement inputs configure")
	actor.native_movement.bind_position(actor.cell, actor.facing)
	actor.cell = Movement.world_to_cell(actor.native_movement.world_position)
	actor.native_motion = ActorMotion.new()
	expect(actor.native_motion.configure(models, models.index_of(definitions.name_of(actor.native_type)),
		0, actor.native_movement.mode, balance.f32(1792), 1.0) == "",
		"actual authored controls participate in every elapsed replay state")
	var sim := Sim.new()
	sim.walk = walk
	sim.interior = interior
	sim.path_window = PathWindow.new(walk)
	sim.focus_actor_id = 1
	return {"registry": reg, "sim": sim, "player_id": 1, "native_motion_factory": _motion_factory}

func _motion_factory(incoming: Dictionary, state: Dictionary) -> Variant:
	var motion := ActorMotion.new()
	var reason := motion.configure(models, models.index_of(definitions.name_of(int(incoming["native_type"]))),
		int(state["weapon_mode"]), int(state["mode"]), balance.f32(1792), 1.0)
	return motion if reason == "" else {"error": reason}

func _apply(session: Dictionary, heading: Vector2, goal: Vector2i, route: Vector2i,
		direct: bool, target: Vector2, dt: float) -> void:
	var sim: Sim = session["sim"]
	var reg: ActorRegistry = session["registry"]
	var actor := reg.get_actor(1)
	if route != PathWindow.NO_GOAL:
		actor.native_movement.rebind_position(Vector2(route) + Vector2(0.5, 0.5))
		actor.cell = Movement.world_to_cell(actor.native_movement.world_position)
	if direct:
		sim.path_window.clear_goal()
	actor.heading = heading
	actor.local_command_direct = direct
	actor.native_movement.local_target = target
	if goal != PathWindow.NO_GOAL:
		sim.pending_goal_actor_id = 1
		sim.pending_goal = goal
		sim.pending_goal_tick = -1
	sim.tick_once(reg, actor.cell, dt)
