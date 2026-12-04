extends "res://checks/check.gd"

const Source := preload("res://formats/armalion_source.gd")


func _init() -> void:
	super()
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 1, "pass the owned December image"):
		finish(); return
	var source := Source.new(args[0])
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	session.items = ItemInstances.new()
	if not expect(session.run_armalion_december_character(source, 3)["ok"], "start the selected actor in the original world"):
		finish(); return
	var hero := session.registry.get_actor(session.player_id)
	var initial_order: int = hero.native_runtime["cell_entry_order"]
	if not expect(session.has_method("request_armalion_move")
			and session.call("request_armalion_move", Vector2i(221558, 334946), 1),
			"the move-to command admits the real next-cell waypoint"):
		finish(); return
	expect(not session.call("request_armalion_move", Movement.cell_center(Vector2i(4108, 6220)), 1),
		"a second click into water must not replace the admitted move")
	var saw_walk := false
	for i in 130:
		session.call("tick_armalion_move", 1.0 / 60.0)
		saw_walk = saw_walk or hero.native_motion.sample_active_entry() == 381
	expect(saw_walk and hero.native_motion.sample_active_entry() == 384,
		"the command plays the actual walk clip and returns the equipped actor to idle")
	expect(hero.native_runtime["occupancy_cell"] == Vector2i(4128, 6241)
		and hero.native_runtime["cell_entry_order"] == initial_order + 1
		and Movement.native_cell(hero.native_movement.world_position) == Vector2i(4128, 6241),
		"one live movement crosses and stamps the adjacent authored cell")
	var rested := hero.native_movement.world_position
	session.call("tick_armalion_move", 1.0 / 60.0)
	expect(rested == hero.native_movement.world_position, "a completed command does not creep")
	finish()
