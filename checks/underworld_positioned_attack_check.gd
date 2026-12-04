extends "res://checks/check.gd"

const Meteor := GameSession.PositionedMeteor
const HANDLE := "res:ENDGEGNER1"
const BIRTH := 89179
const INLINE := [Vector2i(352, 1725), Vector2i(346, 1723), Vector2i(350, 1730),
	Vector2i(357, 1723), Vector2i(344, 1725), Vector2i(346, 1723)]


func _init() -> void:
	super()
	_run.call_deferred()


func _run() -> void:
	_exercise()
	finish()


func _exercise() -> void:
	var install := Sacred.find_install()
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(not install.is_empty() and Sacred.Pak.configure_profile(manifest).is_empty(),
			"real Gold Underworld content mounts"): return
	var export_path := ""
	for name: String in ["hero06.pax", "hero07.pax"]:
		var path := install.path_join("save").path_join(name)
		if Sacred.Hero.new(path).class_dir() == "type_npc_zwerg": export_path = path
	if not expect(not export_path.is_empty(), "the owned Dwarf export supplies the actual addon class"): return
	seed(823)
	var tree := install.path_join("bin/addon/type_npc_zwerg")
	var start := Sacred.Startcode.new(tree)
	var session := GameSession.new_game(install, Vector2(start.start_cell), export_path, "", 0, "underworld")
	if not expect(session.error.is_empty(), "the owned Dwarf starts through the Underworld world reader: " + session.error): return
	var cast := session.quest_log
	cast.bind_runtime(session)
	var dialogue := preload("res://world/dialogue.gd").new(tree, cast,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session._source_bootstrap = start
	session.dialogue_runtime = dialogue
	var bound: String = preload("res://checks/native_item_fixture.gd").bind(session)
	if not expect(bound.is_empty() and dialogue.bootstrap(start), "original Underworld bootstrap and world: " + bound + dialogue.last_error): return
	_check_vilya_queue(session, dialogue)
	cast.source_live_births = true
	var birth := dialogue.vm.decode(dialogue.code, BIRTH, dialogue.code.decode_u16(BIRTH + 2))
	var prepared := dialogue.vm.prepare_records(birth, cast)
	if not expect(prepared.get("ok", false) and dialogue.vm.run_prepared(prepared["records"], cast),
			"the original wache1 birth binds the boss: " + str(prepared) + cast.fill_error): return
	var actor := session.registry.get_actor(cast.entry(HANDLE)["actor_id"])
	session.observe_authored_listener(actor)
	var id := actor.id
	if not expect(actor.native_type == 203 and actor.native_profile["level"] == 1
			and session.positioned_source_rank(actor, 26) == 1
			and actor.native_movement.world_position == Movement.cell_center(Vector2i(350, 1730)),
			"the authored linked boss uses its real type203, wache1 placement and truncated enhanced spell rank"): return
	var hero := session.registry.get_actor(session.player_id)
	var position := Movement.cell_center(Vector2i(352, 1725)) + Vector2i(9, 9)
	hero.native_movement.bind_native_position(position, hero.facing)
	hero.cell = Movement.world_to_cell(position)
	hero.support_ref = 0
	hero.support_layer = 0
	session._stamp_native_cell(hero)
	session.game_active = true
	var saved := session.snapshot()
	for i in INLINE.size():
		var offset := 94376 + i * 65
		var records := dialogue.vm.decode(dialogue.code, offset, dialogue.code.decode_u16(offset + 2))
		var packet := cast.positioned_source_packet(records[0]["args"])
		var ready := dialogue.vm.prepare_records(records, cast)
		expect(packet.get("raw") == Movement.cell_center(INLINE[i]) and packet.get("caster_ref") == actor.native_reference
			and ready.get("ok", false), "original Underworld inline cast %d owns its separate point and admits: %s" % [offset, ready])
	expect(session.snapshot() == saved, "preflighting all six inline casts never reserves a live effect identity")
	const CPOS := 94766
	var dynamic := dialogue.vm.decode(dialogue.code, CPOS, dialogue.code.decode_u16(CPOS + 2))
	var packet := cast.positioned_source_packet(dynamic[0]["args"])
	var expected := Movement.cell_center(Vector2i(353, 1726))
	if not expect(packet.get("raw") == expected and packet.get("raw") != position,
			"native CPOS rounds the actual hero position before recentering: %s" % packet): return
	var ready := dialogue.vm.prepare_records(dynamic, cast)
	if not expect(ready.get("ok", false) and dialogue.vm.run_prepared(ready["records"], cast),
			"the actual runtime CPOS cast enters opcode92: " + str(ready)): return
	var first: int = actor.native_runtime[Meteor.ACTION]["first"]
	var restore := session.restore(JSON.parse_string(JSON.stringify(session.snapshot())))
	if not expect(restore.is_empty(), "cold Underworld cast retains its active controller and captured target: " + restore): return
	actor = session.registry.get_actor(id)
	hero = session.registry.get_actor(session.player_id)
	for _tick in 120:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
		if session.native_source_context.has(Meteor.FLIGHTS): break
	var flights: Array = session.native_source_context.get(Meteor.FLIGHTS, [])
	expect(flights.size() == 3 and flights.all(func(row: Dictionary) -> bool:
		var scatter: Vector2i = (row.point - expected).abs()
		return row.id >= first and row.id < first + 3 and row.source_ref == actor.native_reference \
			and scatter.x <= 120 and scatter.y <= 120),
		"the cold original Underworld CPOS cast emits three native rank1 drops around its captured point")
	print("Underworld type203 level ", actor.native_profile["level"], " cast target ", expected, " drops ", flights.size())


func _check_vilya_queue(session: GameSession, dialogue: RefCounted) -> void:
	var cast := session.quest_log
	var vilya := cast.entry("res:17790")
	if not expect(not vilya.is_empty(), "mounted startup declares Vilya"): return
	var birth := session._materialize_source_entry(vilya, false)
	if not expect(birth.is_empty(), "materialize the authored Vilya: " + birth): return
	var id := int(vilya["actor_id"])
	var proc: Dictionary = dialogue.table.procedure("Dialog:vilya_dankt_held")
	var records: Array[Dictionary] = []
	for row: Dictionary in dialogue.vm.decode(dialogue.code, proc["offset"], proc["length"]):
		if row["op"] in [ScriptVM.OP_ANIM_MODE_INTERRUPT, ScriptVM.OP_ACTOR_ANIMATION, ScriptVM.OP_ACTOR_WAIT]:
			records.append(row)
	var before := session.snapshot()
	var plan: Dictionary = dialogue.vm.prepare_records(records, cast)
	if not expect(records.size() == 7 and plan.get("ok", false) and session.snapshot() == before \
			and dialogue.vm.run_prepared(plan["records"], cast) and cast.source_commands.size() == 6,
			"Vilya's authored cinematic task records stage without side effects, then enqueue six tasks"): return
	session._after_source_tick()
	var actor := session.registry.get_actor(id)
	if not expect(actor.native_motion.queued == 177 and cast.source_commands[0]["started"],
			"Vilya starts the first one-shot before advancing the FIFO"): return
	var saved := JSON.parse_string(JSON.stringify(session.snapshot())) as Dictionary
	var restore := session.restore(saved)
	if not expect(restore.is_empty(), "restore the in-flight animation: " + restore): return
	actor = session.registry.get_actor(id)
	var serial := actor.native_motion.control_serial
	session._after_source_tick()
	expect(actor.native_motion.control_serial == serial and cast.source_commands.size() == 6,
		"cold resume does not restart the first clip or skip its barrier")
	for i in 1200:
		actor.native_motion.advance(1.0 / 60.0)
		session._after_source_tick()
		if cast.source_commands.is_empty(): break
	expect(cast.source_commands.is_empty() and actor.native_motion.active != 177,
		"Vilya's one-shots and barriers drain in order and return to idle")
	cast.set_play_mode([])
