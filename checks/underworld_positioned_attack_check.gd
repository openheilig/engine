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
	var mode_entry: Dictionary = dialogue.table.procedure("Dialog:vilya_dankt_held")
	var mode_exit: Dictionary = dialogue.table.hook(56, 1)
	var entry_pc: int = mode_entry["offset"]
	var exit_pc: int = mode_exit["offset"] + mode_exit["length"] - 4
	for boundary: Vector2i in [Vector2i(entry_pc, 3), Vector2i(exit_pc, 0)]:
		var mode := dialogue.vm.prepare_records(dialogue.vm.decode(dialogue.code, boundary.x, 4), cast)
		if not expect(mode.get("ok", false) and dialogue.vm.run_prepared(mode["records"], cast)
				and cast.script_mode == boundary.y
				and cast.effects.pop_back() == {"kind": "ActorTaskMode", "event": 19,
					"subtype": 3, "value": int(boundary.y != 0)},
				"authored Underworld cinematic boundaries admit and release the world task mode"): return
	cast.quest_origin = start.start_cell
	if not expect(session.enter_sector(start.start_cell / Sacred.SECT, dialogue.table, dialogue.code).ok
			and session.materialize_source_actors(9).is_empty(), "materialize the authored opening cast"): return
	var vilya := session.registry.get_actor(cast.entry("res:17790")["actor_id"])
	var opened := dialogue.open("res:17790")
	if not expect(opened.get("ok", false) and opened["choices"][0]["procedure"] == "magisches_ritual_beginnen"
			and cast.script_mode == 3, "Vilya's authored dialogue exposes its original ritual choice"): return
	session._after_source_tick()
	if not expect(cast.source_commands.size() == 6 and vilya.native_motion.queued == 177 \
			and cast.source_commands[0]["started"],
			"Vilya begins motion177 with three animation-and-idle-barrier pairs and starts the first one-shot"): return
	var saved_vilya := JSON.parse_string(JSON.stringify(session.snapshot())) as Dictionary
	var restore_vilya := session.restore(saved_vilya)
	if not expect(restore_vilya.is_empty(), "restore the in-flight animation: " + restore_vilya): return
	vilya = session.registry.get_actor(vilya.id)
	var serial := vilya.native_motion.control_serial
	session._after_source_tick()
	expect(vilya.native_motion.control_serial == serial and cast.source_commands.size() == 6,
		"cold resume does not restart the first clip or skip its barrier")
	for _i in 1200:
		vilya.native_motion.advance(1.0 / 60.0)
		session._after_source_tick()
		if cast.source_commands.is_empty(): break
	if not expect(cast.source_commands.is_empty() and vilya.native_motion.active != 177,
			"Vilya's original animations and idle barriers retire in FIFO order"): return
	var ritual: Dictionary = dialogue.table.procedure("magisches_ritual_beginnen")
	var pc: int = ritual["offset"]
	if not _ritual_effect_inputs(install, dialogue, ritual): return
	var original_focus := dialogue.vm.prepare_records(
		dialogue.vm.decode(dialogue.code, pc, dialogue.code.decode_u16(pc + 2)), cast)
	if not expect(original_focus.ok and dialogue.vm.run_prepared(original_focus.records, cast)
			and session.native_source_context.get("script_camera_actor", 0) == cast.entry("res:17791")["actor_id"],
			"the authored ritual selects its live NPC as camera focus"): return
	var npc_state_pc := pc + dialogue.code.decode_u16(pc + 2)
	var facing_pc := npc_state_pc + dialogue.code.decode_u16(npc_state_pc + 2)
	var state_changes := dialogue.vm.prepare_records(
		dialogue.vm.decode(dialogue.code, npc_state_pc,
			facing_pc - npc_state_pc + dialogue.code.decode_u16(facing_pc + 2)), cast)
	var ritual_actor := session.registry.get_actor(cast.entry("res:17791")["actor_id"])
	if not expect(state_changes.ok and dialogue.vm.run_prepared(state_changes.records, cast)
			and cast.entry("res:17790")["dialogue"] == 0
			and ritual_actor.facing.is_equal_approx(Vector2.from_angle(deg_to_rad(135.0))),
			"the authored ritual detaches Vilya's dialogue and turns its performer"): return
	var first_effect: Array[Dictionary] = []
	for record: Dictionary in dialogue.vm.decode(dialogue.code, pc, ritual["length"]):
		if record["op"] == ScriptVM.OP_CAST_EFFECT:
			first_effect.append(record)
			break
	var effect := dialogue.vm.prepare_records(first_effect, cast)
	if not expect(effect.ok and dialogue.vm.run_prepared(effect.records, cast), "admit the first authored ritual effect"): return
	session._after_source_tick()
	var rows: Array = session.native_source_context.get("script_cast_effect791", [])
	if not expect(rows.size() == 2 and rows[0].selector == -1 and rows[1].selector == -1 \
			and rows[0].subtype == 21 and rows[1].subtype == 22 and rows[0].ref + 1 == rows[1].ref \
			and rows[0].raw == ritual_actor.native_movement.world_position and rows[0].raw == rows[1].raw \
			and rows[0].rate == ritual_actor.native_profile["defence"] and rows[0].rate == rows[1].rate \
			and session._native_items.native_definition_kind(791) == 12,
			"task13 publishes the two original type791 objects with separate references and the actor's cast rate"): return
	var barrier_records: Array[Dictionary] = []
	for record: Dictionary in dialogue.vm.decode(dialogue.code, pc, ritual["length"]):
		if record["op"] == ScriptVM.OP_CREATE_OBJECT and record["args"][0][1] == "barriere_11_a":
			barrier_records.append(record)
	var barrier := dialogue.vm.prepare_records(barrier_records, cast)
	if not expect(barrier.ok and dialogue.vm.run_prepared(barrier.records, cast), "admit the first authored barrier"): return
	var barrier_cues: Array[Vector3i] = []
	session.ritual_barrier_sound.connect(func(reference: int, raw: Vector2i) -> void:
		barrier_cues.append(Vector3i(reference, raw.x, raw.y)))
	session._after_source_tick()
	var barriers: Dictionary = session.native_source_context.get("script_ritual_barriers", {})
	if not expect(barriers.get("barriere_11_a", {}).get("raw") == Movement.cell_center(Vector2i(6260, 3875))
			and session._native_items.native_definition_kind(854) == 12, "task11 creates the mounted barrier on its authored cell"): return
	var born: Dictionary = barriers["barriere_11_a"]
	var barrier_raw: Vector2i = born["raw"]
	if not expect(barrier_cues == [Vector3i(born["ref"], barrier_raw.x, barrier_raw.y)],
			"barrier birth emits one cue from its actual placed reference"): return
	var gate: Dictionary = dialogue.table.procedure("tor_beschworen2")
	for record: Dictionary in dialogue.vm.decode(dialogue.code, gate["offset"], gate["length"]):
		if record["op"] == ScriptVM.OP_DELETE_NPC and record["args"] == [[1, "barriere_11_a"]]:
			if not expect(dialogue.vm.run_prepared([record], cast)
					and not session.native_source_context.has("script_ritual_barriers"),
					"the authored gate callback removes the barrier identity"): return
			break
	if not expect(cast.set_script_focus([[1, "HERO"]], true)
			and not session.native_source_context.has("script_camera_actor"), "explicit HERO focus returns control"): return
	dialogue.close()
	cast.set_play_mode([])
	cast.effects.clear()
	cast.source_live_births = true
	var birth := dialogue.vm.decode(dialogue.code, BIRTH, dialogue.code.decode_u16(BIRTH + 2))
	var prepared := dialogue.vm.prepare_records(birth, cast)
	if not expect(prepared.get("ok", false) and dialogue.vm.run_prepared(prepared["records"], cast),
			"the original wache1 birth binds the boss: " + str(prepared) + cast.fill_error): return
	var actor := session.registry.get_actor(cast.entry(HANDLE)["actor_id"])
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


func _ritual_effect_inputs(install: String, dialogue: RefCounted, ritual: Dictionary) -> bool:
	var selectors := PackedInt32Array()
	for instruction: Dictionary in dialogue.vm.decode(dialogue.code, ritual["offset"], ritual["length"]):
		if instruction["op"] != 99: continue
		var args: Array = instruction["args"]
		if not expect(args.size() == 6 and args[0] == [11, -2] and args[1][0] == 11 \
				and args.slice(2) == [[1, "res:17791"], [1, "res:17791"], [11, 0xff0000], [11, 1]],
				"the original instruction selects paired effects on the live ritual actor"): return false
		selectors.append(args[1][1])
	if not expect(selectors == PackedInt32Array([-1, -5, -2, -6, -3, -7]),
			"all six ritual effects retain their authored order"): return false
	var pack := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	for name: String in ["PARTICLE_GLOW03.TGA", "PARTICLE_GLOW01.TGA", "PARTICLE_LINE01.TGA", "FX_TWIRL_RAYS.TGA"]:
		var ref := Sacred.TextureFormat.find_model_texture(pack, name)
		if not expect(ref >= 0 and Sacred.decode_texture(pack, ref, true) != null,
				"the Gold mount provides the original ritual texture " + name): return false
	return true
