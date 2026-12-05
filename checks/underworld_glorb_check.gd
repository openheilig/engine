extends "res://checks/check.gd"

func _init() -> void:
	super()
	_exercise()
	finish()

func _exercise() -> void:
	var install := Sacred.find_install()
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(manifest).is_empty(), manifest.error_text()): return
	var tree := install.path_join("bin/addon/type_npc_zwerg")
	var start := Sacred.Startcode.new(tree)
	var export_path := install.path_join("save/hero06.pax")
	if Sacred.Hero.new(export_path).class_dir() != "type_npc_zwerg":
		export_path = install.path_join("save/hero07.pax")
	var s := GameSession.new_game(install, Vector2(start.start_cell), export_path, "", 0, "underworld")
	if not expect(s.error.is_empty(), s.error): return
	var cast := s.quest_log
	cast.bind_runtime(s)
	var dlg := preload("res://world/dialogue.gd").new(tree, cast,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	s._source_bootstrap = start
	s.dialogue_runtime = dlg
	var bound: String = preload("res://checks/native_item_fixture.gd").bind(s)
	if not expect(bound.is_empty() and dlg.bootstrap(start), bound + dlg.last_error): return
	# The ritual retires the opening handles before Quest 11 owns their replacements.
	for handle: String in ["res:17790", "res:17801"]:
		if not cast.entry(handle).is_empty() and not expect(cast.delete_npc(handle), "retire " + handle): return
	if not expect(dlg.setup_quest(11, true), "mount authored Quest 11 setup: " + dlg.last_error): return
	if not expect(dlg.setup_quest(12, true) and s.materialize_source_actors(12).is_empty(),
			"mount the authored Lareniar quest: " + dlg.last_error + s.error): return
	var opened := dlg.open("res:17795")
	if not expect(opened.ok and opened.choices[0].procedure == "btn_ok_hq_12a", "open Lareniar's actual choice"): return
	var choice := dlg.choose(0, opened.revision)
	if not choice.ok:
		print("Glorb source identity ", s._content_identity, " mounted=", cast._owns_glorb_source(),
			" records=", dlg.vm.decode(dlg.code, 60010, 59))
	if not expect(choice.ok, "Lareniar's actual choice registers the Glorb objective: " + choice.error): return
	_check_collection(s)

func _check_collection(s: GameSession) -> void:
	var cast := s.quest_log
	var dlg := s.dialogue_runtime
	if not expect(cast.is_running(12) and not cast.is_running(13) and not cast.quest_targets.has(12)
			and cast.entry("res:17795")["dialogue"] == dlg.definition_index("dlg_lareniar_hq_12b"),
			"acceptance changes Lareniar and clears the compass, without completing the quest"): return
	const Loot := preload("res://world/loot_roll.gd")
	var rows: Array = s.native_source_context.get(QuestCast.GLORB_DROPS, [])
	for control: Array in [[0, 84], [1, 84], [3, 47], [1700000000, 4], [2147483648, 14], [4294967295, 28]]:
		expect(Loot.authored_drop_percent(int(control[0])) == control[1], "the original Linux selector draw at seed %d" % control[0])
	expect(s._native_items.has_definition(1359) and s._ground_quest_category(1359)
			and Loot.authored_drop_at(rows, 188, 3) == 1359
			and Loot.authored_drop_at(rows, 245, 3) == 1359
			and Loot.authored_drop_at(rows, 188, 1) == 0
			and Loot.authored_drop_at(rows, 190, 3) == 0,
			"only an eligible Glorb source and successful draw request the mounted item")
	var adapter := s._bind_source_adapters(true)
	if not expect(adapter.is_empty(), adapter): return
	var beneficiary := s._death_actor(s.registry.get_actor(s.player_id))
	var source := beneficiary.duplicate()
	source.merge({"type":245, "ref":255, "is_hero":false, "runtime_class":1, "level":25}, true)
	var context := {"killer":beneficiary, "difficulty":0, "game_minutes":0, "hostile_to_hero":true,
		"killer_in_hero_relations":true, "last_rune_source_ref":0, "last_accessory_source_ref":0,
		"rune_clock_positive":true, "rarity_thresholds":s.native_rarity_thresholds,
		"source_drop_definition":Loot.authored_drop_at(rows, 245, 3)}
	var readers := s._death_readers()
	if not expect(not readers.has("error"), str(readers.get("error"))): return
	var ledger := Loot.process_death(source, beneficiary, context, readers, func() -> int: return 1000)
	if not expect(not ledger.has("error") and ledger["produced"].any(func(entry):
		return entry["definition"] == 1359 and entry["source_ref"] == 255 and entry["realization"]["native_modifiers"].is_empty()),
		"the owned explicit Glorb survives death realization without a weapon row: " + str(ledger.get("error"))): return
	var accepted := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(accepted)))
	if not expect(reason.is_empty() and s.snapshot() == accepted, "pending Glorb objective round-trips: " + reason): return
	var forged := accepted.duplicate(true)
	for entry: Dictionary in forged["cast"]:
		if entry["handle"] == GameSession.DWARF_VALOR_GHOST_HANDLE:
			entry["spawn_world"][0] += 1
			break
	if not expect(not s.restore(forged).is_empty() and s.snapshot() == accepted,
			"forging Valor's birth after the Quest 11 transport refuses without replacing the pending objective"): return
	forged = accepted.duplicate(true)
	var world: Dictionary = ActorState.decode_source_data(forged["native_world"])
	world["context"][QuestCast.GLORB_DROPS][0] = Vector3i(188, 1359, 100)
	forged["native_world"] = var_to_bytes(world).hex_encode()
	expect(not s.restore(forged).is_empty() and s.snapshot() == accepted,
			"a forged higher drop chance refuses before replacing the active objective")
	var hero := s.registry.get_actor(s.player_id)
	var raw := hero.native_movement.world_position
	var id := s.items.spawn(1359, Movement.native_cell(raw))
	var item := s.items.instance(id)
	item.source_ref = s._allocate_native_reference()
	item.source_type = 1359
	if not expect(s.items.set_ground_source(id, Vector3i(raw.x,raw.y,0), hero.support_layer, hero.support_ref, {}).is_empty()
			and cast.is_running(12) and not cast.is_running(13), "a genuine owned definition on the ground is not collection"): return
	var ground := s.snapshot()
	var exit_hook: Dictionary = dlg.table.hook(13, Sacred.Vectoren.H_ON_ENTER)
	var position: int = exit_hook["offset"]
	var saved_opcode: int = dlg.code.decode_u16(position)
	dlg.code.encode_u16(position, 65535)
	reason = s.pickup_item(id)
	dlg.code.encode_u16(position, saved_opcode)
	expect(not reason.is_empty() and s.snapshot() == ground,
		"a refused downstream quest hook consumes neither the item nor the pending objective")
	reason = s.pickup_item(id)
	if not expect(reason.is_empty() and s.items.instance(id) == null and hero.native_runtime["main_quest_items"].has(1359)
			and cast.is_done(12) and cast.is_running(13) and cast.quest_targets[13]["handle"] == "res:17798",
			"successful acquisition consumes item 1359 and activates the authored Quest 13 exactly once: " + reason): return
	expect(not s.native_source_context.has(QuestCast.GLORB_DROPS)
		and not s.native_source_context.has(QuestCast.GLORB_PICKUP),
		"eq_12 removes both authored drop selectors and the consumed counter")
	var complete := s.snapshot()
	expect(not s.pickup_item(id).is_empty() and s.snapshot() == complete,
		"retrying the consumed pickup cannot replay eq_12")
	reason = s.restore(JSON.parse_string(JSON.stringify(complete)))
	if not expect(reason.is_empty() and s.snapshot() == complete,
		"cold load preserves the collected quest item and the new target without replay: " + reason): return
	_check_main_mine_route(s)

func _check_main_mine_route(s: GameSession) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var opened: Dictionary = dlg.open("res:17798")
	if not expect(opened.ok and opened.choices[0].procedure == "btn_ok_jaraduk_hq_13a", "source Jaraduk choice opens"): return
	var chosen: Dictionary = dlg.choose(0, opened.revision)
	if not expect(chosen.ok and cast.quest_targets[13]["cell"] == Vector2i(1557,1149), chosen.error): return
	opened = dlg.open("res:17799")
	if not expect(opened.ok and opened.choices[1].procedure == "btn_decline_gargaduk_hq_13a", "Gargaduk offers the authored solo route"): return
	var record: Dictionary = dlg.vm.decode(dlg.code, 61520, 90)[0]
	record["args"][1][1] = "pos_nebeneingang_bergwerk_ll"
	expect(not cast.validate_script_record(record), "the main-mine record cannot substitute an unrelated source position")
	chosen = dlg.choose(1, opened.revision)
	if not expect(chosen.ok, "the solo choice resolves its mounted named rectangle: " + chosen.error): return
	var ctx := s.native_source_context
	expect(ctx["runtime_base_triggers"].back() == {"name":"trg_haupteingang", "cell":Vector2i(766,1355),
		"end":Vector2i(770,1358), "layer":0, "offset":61520} and cast.quest_targets[13]["cell"] == Vector2i(767,1357)
		and cast.is_running(13) and not cast.is_running(14), "the solo choice marks the actual main mine, without completing Quest 13")
	var saved := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(reason.is_empty() and s.snapshot() == saved, "the mounted named region and solo goal survive cold loading: " + reason): return
	var original: int = dlg.code.decode_u16(63644)
	dlg.code.encode_u16(63644, 65535)
	var refused := not cast.enter_runtime_base_trigger(Vector2i(767,1357), 0, s.player_id).is_empty()
	dlg.code.encode_u16(63644, original)
	if not expect(refused and s.snapshot() == saved, "a malformed Quest 14 enter must not consume the mine trigger or complete Quest 13"): return
	reason = cast.enter_runtime_base_trigger(Vector2i(767,1357), 0, s.player_id)
	if not reason.is_empty():
		var enter: Dictionary = dlg._prepare_procedure(dlg.table.procedure("QIS_OnEnter14"))
		expect(false, "the authored main mine starts Quest 14: %s (%s)" % [reason, enter.get("error", "")])
		return
	var ssskrak := s.registry.get_actor(int(cast.entry("res:17801").get("actor_id", 0)))
	var vilya := s.registry.get_actor(int(cast.entry("res:17790").get("actor_id", 0)))
	if not expect(cast.is_done(13) and cast.is_running(14) and ssskrak != null and vilya != null
			and ssskrak.native_movement.world_position == Movement.cell_center(Vector2i(1179,4247))
			and vilya.native_movement.world_position == Movement.cell_center(Vector2i(1180,4244))
			and ssskrak.native_runtime["level"] == 1
			and s.native_callbacks.any(func(row): return row["actor_id"] == ssskrak.id and row["procedure"] == "od_ssskrak"),
			"mine exit moves the same source actors and arms Ssskrak's death callback"): return
	var next := s.snapshot()
	var forged := next.duplicate(true)
	var world: Dictionary = ActorState.decode_source_data(forged["native_world"])
	world["context"]["script_ritual_barriers"]["res:17803"]["ref"] = ssskrak.native_reference
	forged["native_world"] = var_to_bytes(world).hex_encode()
	if not expect(not s.restore(forged).is_empty() and s.snapshot() == next,
		"a saved portal cannot borrow the living NPC's native reference"): return
	reason = s.restore(JSON.parse_string(JSON.stringify(next)))
	if not expect(reason.is_empty() and s.snapshot() == next, "cold load retains the Mine–Quest 14 handoff: " + reason): return
	for row: Array in [
			["38",5704,Vector2i(654,4086),Vector2i(35126,219321),Vector2i(653,4085)],
			["51",5704,Vector2i(778,4086),Vector2i(41781,219321),Vector2i(777,4087)],
			["50",5704,Vector2i(778,4076),Vector2i(41781,218785),Vector2i(777,4077)],
			["67",5704,Vector2i(890,4089),Vector2i(47792,219482),Vector2i(889,4090)],
			["66",5704,Vector2i(890,4078),Vector2i(47792,218892),Vector2i(889,4079)],
			["64",5705,Vector2i(865,3995),Vector2i(46405,214371),Vector2i(864,3996)],
			["65",5704,Vector2i(857,4002),Vector2i(46021,214814),Vector2i(856,4001)],
			["95",5704,Vector2i(1199,4288),Vector2i(64374,230162),Vector2i(1198,4289)],
	]:
		if not _check_mine_passage_door(s, next, row[0], row[1], row[2], row[3], row[4]): return
	_check_ssskrak_glyph(s)

func _check_mine_passage_door(s: GameSession, before: Dictionary, name: String, model: int,
		cell: Vector2i, raw: Vector2i, approach: Vector2i) -> bool:
	var dlg := s.dialogue_runtime
	s.sim.interior._items = s._native_items
	s.sim.interior._creatures = s._native_creatures
	var entered := s.enter_sector(cell / Sacred.SECT, dlg.table, dlg.code)
	if not expect(entered.ok, "the Dwarf mine sector must admit door " + name + ": " + str(entered.get("error"))): return false
	var store := s.sim.interior.triggers
	var threshold := cell + Vector2i.LEFT
	var id := store.script_trigger_at(threshold, 0)
	var reference := store.script_trigger_reference(name)
	if not expect(reference > 16 and store.record(id).get("ref") == reference
			and not s.sim.walk.is_open_at_support(threshold.x,threshold.y,0,0),
			"the closed passage must have its authored usable door " + name + ", not only a blocker"): return false
	var door := {"cell":cell, "raw":raw, "model":model, "layer":0,
		"trigger":name, "reference":reference, "trigger_id":id}
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(approach), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = 0
	hero.support_layer = 0
	s._stamp_native_cell(hero)
	var closed := s.snapshot()
	var forged := door.duplicate()
	forged["reference"] += 1
	if not expect(not s.request_open_container(forged).is_empty() and s.snapshot() == closed,
			"a different object reference cannot open the mine threshold"): return false
	var reason := s.request_open_container(door)
	if not expect(reason.is_empty(), "the authored mine door must accept interaction from ground: " + reason): return false
	s._complete_container_open()
	if not expect(s.sim.walk.is_open_at_support(threshold.x,threshold.y,0,0),
			"using the correct mine door must clear the actual walking cell"): return false
	var opened := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(opened)))
	if not expect(reason.is_empty() and s.snapshot() == opened
			and s.sim.walk.is_open_at_support(threshold.x,threshold.y,0,0),
			"the same open door and its threshold must survive cold reload: " + reason): return false
	reason = s.restore(JSON.parse_string(JSON.stringify(before)))
	return expect(reason.is_empty(), "restore the mounted mine checkpoint for the glyph control: " + reason)


func _check_ssskrak_glyph(s: GameSession) -> void:
	var cast := s.quest_log
	var demon := s.registry.get_actor(int(cast.entry("res:17801")["actor_id"]))
	var hero := s.registry.get_actor(s.player_id)
	# Position only the mounted test player. The glyph must come from the original death consumer.
	hero.native_movement.bind_native_position(demon.native_movement.world_position, hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = demon.support_ref
	hero.support_layer = demon.support_layer
	var raw := demon.native_movement.world_position
	demon.facing = Vector2.RIGHT
	hero.native_movement.bind_native_position(raw - Vector2i(12,0), hero.facing)
	var sight := s._tick_authored_sight(demon, hero)
	if not expect(sight.is_empty() and (int(demon.native_runtime["flags500"]) & 0x400000) != 0,
		"Ssskrak leaves the sight cue armed with the hero behind him: " + sight): return
	hero.native_movement.bind_native_position(raw + Vector2i(12,0), hero.facing)
	sight = s._tick_authored_sight(demon, hero)
	const CUE := {"kind":"PlaySound","name":"HQ_1_4_NPC_SSSKRAK_KOMMENTAR1"}
	if not expect(sight.is_empty() and s._tick_authored_sight(demon, hero).is_empty() \
		and cast.effects.count(CUE) == 1, "the Dwarf's first in-cone sight triggers only one stock Ssskrak cue: " + sight): return
	hero.native_movement.bind_native_position(raw, hero.facing)
	s._stamp_native_cell(hero)
	demon.hp = 0
	s._consume_native_death(demon, hero)
	var dropped := s.items.all_instances().filter(func(item): return item.definition_id == 4939)
	if not expect(s.error.is_empty() and dropped.size() == 1 and cast.is_running(14)
			and cast.quest_targets[14]["cell"] == Vector2i(1179,4247)
			and cast.quest_targets[14]["handle"] == "res:17819"
			and not s.native_source_context["runtime_base_triggers"].any(func(row): return row["name"] == "trg_dimensionstor1"),
			"only Ssskrak's death creates the uncollected glyph and compass marker: " + s.error): return
	var item_id: int = dropped[0].instance_id
	var ground := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(ground)))
	if not expect(reason.is_empty() and s.snapshot() == ground, "the uncollected glyph cold-loads: " + reason): return
	reason = s.pickup_item(item_id)
	if not expect(reason.is_empty() and s.items.instance(item_id) == null and cast.quest_targets[14]["cell"] == Vector2i(1170,4231)
			and s.native_source_context["runtime_base_triggers"].any(func(row): return row["name"] == "trg_dimensionstor1")
			and cast.is_running(14), "the authored glyph Take unlocks and retargets the gate once: " + reason): return
	var taken := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(taken)))
	if not expect(reason.is_empty() and s.snapshot() == taken and not s.pickup_item(item_id).is_empty(),
		"cold load does not replay the glyph, its drop, or the portal trigger: " + reason): return
	hero = s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(Vector2i(1170,4231)), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	var before := s.snapshot()
	var dlg := s.dialogue_runtime
	var op: int = dlg.code.decode_u16(65551)
	dlg.code.encode_u16(65551, 65535)
	reason = cast.enter_runtime_base_trigger(Vector2i(1170,4231), 0, hero.id)
	dlg.code.encode_u16(65551, op)
	if not expect(not reason.is_empty() and s.snapshot() == before,
		"the dimension gate does not move the hero if Quest 15's next consumer is malformed"): return
	reason = cast.enter_runtime_base_trigger(Vector2i(1170,4231), 0, hero.id)
	if not expect(reason.is_empty() and hero.native_movement.world_position == Movement.cell_center(Vector2i(788,5084))
			and cast.is_done(14) and cast.is_running(15) and cast.quest_targets[15]["handle"] == "res:17792"
			and cast.entry("res:17792")["actor_id"] > 0, "the used dimension gate lands the hero and starts Sakkara's quest: " + reason): return
	var across := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(across)))
	if not expect(reason.is_empty() and s.snapshot() == across, "Quest 15 cold load keeps the actual gate arrival and Sakkara handoff: " + reason): return
	_check_sakkara_glyph(s)

func _check_sakkara_glyph(s: GameSession) -> void:
	var cast := s.quest_log
	var sakkara := s.registry.get_actor(int(cast.entry("res:17792")["actor_id"]))
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(sakkara.native_movement.world_position, hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = sakkara.support_ref
	hero.support_layer = sakkara.support_layer
	s._stamp_native_cell(hero)
	sakkara.hp = 0
	s._consume_native_death(sakkara, hero)
	var dropped := s.items.all_instances().filter(func(item): return item.definition_id == 4940)
	if not expect(s.error.is_empty() and dropped.size() == 1 and cast.is_running(15)
			and cast.quest_targets[15]["handle"] == "res:17820"
			and cast.quest_targets[15]["cell"] == Vector2i(790,5080),
			"the authored Sakkara death produces only its own ground glyph: " + s.error): return
	var id: int = dropped[0].instance_id
	var reason := s.pickup_item(id)
	if not expect(reason.is_empty() and s.items.instance(id) == null and cast.is_running(15)
			and cast.quest_targets[15]["cell"] == Vector2i(789,5086)
			and s.native_source_context["runtime_base_triggers"].any(func(row): return row["name"] == "start_anim_hq_15"),
			"only taking the Sakkara glyph opens the Chapter 1 closing trigger: " + reason): return
	var end := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(end)))
	if not expect(reason.is_empty() and s.snapshot() == end, "cold load retains the second collected glyph and closing trigger: " + reason): return
	_check_chapter_close(s)

func _check_chapter_close(s: GameSession) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var entered := s.enter_sector(Vector2i(12,79), dlg.table, dlg.code)
	if not expect(entered.ok and s.native_source_context.get("script_ritual_barriers", {}).has("hellgate_down1"),
			"the sector's actual Enter publishes the downward portal: " + str(entered.get("error"))): return
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(Vector2i(789,5086)), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	var before := s.snapshot()
	var opcode: int = dlg.code.decode_u16(64254)
	dlg.code.encode_u16(64254, 65535)
	var reason := cast.enter_runtime_base_trigger(Vector2i(789,5086), 0, hero.id)
	dlg.code.encode_u16(64254, opcode)
	if not expect(not reason.is_empty() and s.snapshot() == before,
			"a refused sixth emitter cannot consume the closing trigger or complete Quest 15"): return
	reason = cast.enter_runtime_base_trigger(Vector2i(789,5086), 0, hero.id)
	var effects: Dictionary = s.native_source_context["script_ritual_barriers"]
	var timers: Array = s.native_source_context.get("script_timers", [])
	if not expect(reason.is_empty() and cast.is_done(15) and not cast.is_running(21) and cast.script_mode == 3
			and not effects.has("res:17803") and effects.has("res:17802") and not effects["hellgate_down1"].get("closed", false)
			and effects.keys().filter(func(key): return key.begins_with("chapter15_dust_")).size() == 6
			and timers.map(func(timer): return Vector2i(timer["id"],timer["delay"])) == [Vector2i(1501,4),Vector2i(1502,1),Vector2i(1503,2),Vector2i(1504,3)],
			"the original closing trigger owns all six emitters and four delayed callbacks: " + reason): return
	var paused := s.snapshot()
	var forged := paused.duplicate(true)
	var world: Dictionary = ActorState.decode_source_data(forged["native_world"])
	world["context"]["script_timers"][0]["delay"] = 1
	forged["native_world"] = var_to_bytes(world).hex_encode()
	if not expect(not s.restore(forged).is_empty() and s.snapshot() == paused,
			"an early forged chapter release refuses without replacing the animations or calendar"): return
	reason = s.restore(JSON.parse_string(JSON.stringify(paused)))
	if not expect(reason.is_empty() and s.snapshot() == paused, "cold load retains the closing sequence at its original phase: " + reason): return
	var start: int = timers[0]["start"]
	for n in range(1,4):
		var before_bursts: int = s.native_source_context.get("script_cast_effect791", []).size()
		s._run_due_script_timers(start + n)
		var after_bursts: int = s.native_source_context.get("script_cast_effect791", []).size()
		if not expect(s.error.is_empty() and cast.script_mode == 3 and not cast.is_running(21)
				and after_bursts - before_bursts == (10 if n == 1 else 8),
				"calendar pulse %d fires once without advancing the chapter: %s" % [n,s.error]): return
	var waiting := s.snapshot()
	opcode = dlg.code.decode_u16(66582)
	dlg.code.encode_u16(66582, 65535)
	s._run_due_script_timers(start + 4)
	dlg.code.encode_u16(66582, opcode)
	if not expect(not s.error.is_empty() and s.snapshot() == waiting,
			"a refused return preserves the portal, prison, timer and animation lock"): return
	s.error = ""
	s._run_due_script_timers(start + 4)
	hero = s.registry.get_actor(s.player_id)
	var valor := s.registry.get_actor(int(cast.entry("res:17793").get("actor_id", 0)))
	effects = s.native_source_context["script_ritual_barriers"]
	if not expect(s.error.is_empty() and cast.is_running(21) and cast.script_mode == 0
			and cast.quest_targets[21].get("handle") == "res:17793" and not effects.has("res:17802")
			and effects["hellgate_down1"].get("closed", false) and not s.native_source_context.has("script_timers")
			and hero.native_movement.world_position == Movement.cell_center(Vector2i(1170,4231))
			and valor != null and valor.native_movement.world_position == hero.native_movement.world_position,
			"the last timer closes the lower portal, releases input and brings Valor to the Chapter 2 arrival: " + s.error): return
	var arrived := s.snapshot()
	for invalid: Array in [["age","unknown"],["close_age",1.0]]:
		forged = arrived.duplicate(true)
		world = ActorState.decode_source_data(forged["native_world"])
		world["context"]["script_ritual_barriers"]["hellgate_down1"][invalid[0]] = invalid[1]
		forged["native_world"] = var_to_bytes(world).hex_encode()
		if not expect(not s.restore(forged).is_empty() and s.snapshot() == arrived,
				"malformed portal %s refuses without moving the warm scene" % invalid[0]): return
	reason = s.restore(JSON.parse_string(JSON.stringify(arrived)))
	if not expect(reason.is_empty() and s.snapshot() == arrived, "cold load retains the Chapter 2 arrival: " + reason): return
	s._run_due_script_timers(start + 4)
	if not expect(s.snapshot() == arrived, "the spent chapter timer cannot replay after load"): return
	s.sim.interior._items = s._native_items
	s.sim.interior._creatures = s._native_creatures
	entered = s.enter_sector(Vector2i(18,66), dlg.table, dlg.code)
	if not expect(entered.ok, "the arrival sector admits its real Enter: " + str(entered.get("error"))): return
	hero = s.registry.get_actor(s.player_id)
	s.sim.tick_once(s.registry, hero.cell, 0.25)
	s.after_tick()
	var portal: Dictionary = s.native_source_context["script_ritual_barriers"]["hellgate_down1"]
	if not expect(is_equal_approx(float(portal["scale"]), 0.9375),
			"the first elapsed frame fades the existing lower portal rather than deleting or replacing it"): return
	var offered: Dictionary = dlg.open("res:17793")
	if not expect(offered.ok and offered.choices.size() == 2 and offered.choices[0].procedure == "btn_accept_valor_hq_21"
			and offered.choices[1].procedure == "btn_decline_valor_hq_21",
			"the live arrived Valor opens both authored choices: " + offered.error): return
	_check_valor_mine_exit(s, offered)

func _check_valor_mine_exit(s: GameSession, offered: Dictionary) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var before := s.snapshot()
	var vilya_id: int = cast.entry("res:17790")["actor_id"]
	var original: int = dlg.code.decode_u16(66664)
	dlg.code.encode_u16(66664, 0xffff)
	var invalid: Dictionary = dlg.choose(0, offered.revision)
	dlg.code.encode_u16(66664, original)
	if not expect(not invalid.ok and s.snapshot() == before,
			"a malformed mine exit cannot partially recruit Vilya or leave Valor's dialogue"): return
	for index in [0, 1]:
		if index == 1:
			var reason := s.restore(JSON.parse_string(JSON.stringify(before)))
			if not expect(reason.is_empty(), "reopen the same choices cold: " + reason): return
			dlg = s.dialogue_runtime
			cast = s.quest_log
		var choice: Dictionary = dlg.choose(index, dlg.revision)
		if not expect(choice.ok, "Valor's authored choice %d starts Quest 22: %s" % [index, choice.error]): continue
		var hero := s.registry.get_actor(s.player_id)
		var vilya := s.registry.get_actor(vilya_id)
		var relations: PackedInt32Array = hero.native_runtime["relations924"]
		if not expect(cast.is_done(21) and cast.is_running(22)
				and s.native_source_context["script_ritual_barriers"].has("minenausgangsteleporter")
				and s.native_source_context.get("prutuk_door_open_pending") == true
				and cast.quest_targets[22]["handle"] == "res:17806"
				and (index == 0) == relations.has(vilya.native_reference)
				and vilya.native_runtime["owner_ref"] == (hero.native_reference if index == 0 else 0)
				and (int(vilya.native_runtime["flags500"]) & 0x100) == (0x100 if index == 0 else 0),
				"Quest 22 registers Ashanti and leaves Vilya in the selected party state"): continue
		var departed := s.snapshot()
		var reason := s.restore(JSON.parse_string(JSON.stringify(departed)))
		if not expect(reason.is_empty() and s.snapshot() == departed,
				"cold load retains the selected follower and mine exit: " + reason): continue
		cast = s.quest_log
		dlg = s.dialogue_runtime
		vilya = s.registry.get_actor(vilya_id)
		hero = s.registry.get_actor(s.player_id)
		var valor := s.registry.get_actor(int(cast.entry("res:17793")["actor_id"]))
		for _tick in 240:
			if not valor.native_runtime.has(GameSession.PositionedTeleport.ACTION) \
					and not vilya.native_runtime.has(GameSession.PositionedTeleport.ACTION): break
			s.sim.tick_once(s.registry,hero.cell,0.05)
			s.after_tick()
		if not expect(Movement.native_cell(valor.native_movement.world_position) == Vector2i(2319,1941)
				and valor.support_ref == 519840 and s.authored_listener8(valor) == 0 \
				and not valor.native_runtime.has(GameSession.PositionedTeleport.ACTION) and s.error.is_empty(),
				"Valor's native cast settles on the throne-room support after reload: " + s.error): continue
		var prior := vilya.native_movement.world_position
		if index == 1 and not expect(Movement.native_cell(prior) == Vector2i(2320,1942) and vilya.support_ref == 519840,
				"declined Vilya settles at her separate authored throne-room landing"): continue
		s.move_command(Vector2i(1167,4230))
		for _tick in 150:
			if Movement.native_cell(hero.native_movement.world_position) == Vector2i(772,1358) or not s.error.is_empty(): break
			s.sim.tick_once(s.registry,hero.cell,0.05)
			s.after_tick()
		if not expect(s.error.is_empty() and hero.native_movement.world_position == Movement.cell_center(Vector2i(772,1358))
				and vilya.native_runtime["owner_ref"] == (hero.native_reference if index == 0 else 0)
				and (vilya.native_movement.world_position != prior if index == 0 else vilya.native_movement.world_position == prior),
				"walking onto the actual mine exit moves the hero and only a recruited Vilya: " + s.error): continue
		if index == 0:
			expect(vilya.native_movement.world_position.distance_to(hero.native_movement.world_position) < 1100,
				"recruited Vilya lands near the hero, not on the old mine floor")
			_check_vilya_stale_follow(s, hero, vilya)
		_check_prutuk_door(s)

func _check_vilya_stale_follow(s: GameSession, hero: ActorState, vilya: ActorState) -> void:
	var before := s.snapshot()
	var party: PackedInt32Array = hero.native_runtime["relations924"].duplicate()
	var landing := hero.native_movement.world_position
	vilya.native_pursuit.approach(vilya, hero, 270, false)
	vilya.native_movement.bind_native_position(landing + Vector2i(3200, 0), vilya.facing)
	vilya.cell = Movement.world_to_cell(vilya.native_movement.world_position)
	s._tick_companion_follow(vilya)
	expect(vilya.native_movement.world_position.distance_to(landing) < 1120
		and not vilya.native_pursuit.moving() and hero.native_runtime["relations924"] == party
		and vilya.native_runtime["owner_ref"] == hero.native_reference,
		"a retained old route cannot keep the same Vilya outside the authored follow leash")
	var reason := s.restore(JSON.parse_string(JSON.stringify(before, "", true, true)))
	expect(reason.is_empty() and s.snapshot() == before, "restore after testing the ordinary follow leash: " + reason)


func _check_underworld_healing_merchant(s: GameSession) -> bool:
	var before := s.snapshot()
	var dlg := s.dialogue_runtime
	var visit := s.enter_sector(Vector2i(17, 14), dlg.table, dlg.code)
	if not expect(visit.ok, "the original Underworld market sector enters: " + str(visit.get("error"))): return false
	var merchant: ActorState
	for actor_id: int in s.registry.ids():
		var actor := s.registry.get_actor(actor_id)
		if actor.native_type == 239 and actor.native_runtime.get("source_offset") == 663128:
			merchant = actor
			break
	if not expect(merchant != null, "the original market sector births the Underworld trader"): return false
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(merchant.native_movement.world_position, hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = merchant.support_ref
	hero.support_layer = merchant.support_layer
	s._stamp_native_cell(hero)
	var reason := s.open_merchant(merchant.id)
	if not expect(reason.is_empty(), "the authored Underworld trader opens stock: " + reason): return false
	var potion: ItemInstances.Instance
	for item: ItemInstances.Instance in s.items.all_instances():
		if item.owner_id == merchant.id and item.definition_id in GameSession.HUD_POTIONS[0]:
			potion = item
			break
	if not expect(potion != null, "the stock market offers original healing"): return false
	var id := potion.instance_id
	var price := s.merchant_price(merchant.id, id, true)
	var quoted := s.snapshot()
	if not expect(price > 0 and not s.merchant_checkout(merchant.id, id, true, price + 1).is_empty()
			and s.snapshot() == quoted, "a stale Underworld quote changes neither owner nor gold"): return false
	var gold := s.hero_gold
	reason = s.merchant_checkout(merchant.id, id, true, price)
	if not expect(reason.is_empty() and s.hero_gold == gold - price
			and s.items.instance(id).owner_id == hero.id,
			"buying stock healing moves one item and debits its exact quote: " + reason): return false
	var purchased := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(purchased, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == purchased,
			"cold load preserves the purchased healing item and original stock owner: " + reason): return false
	return expect(s.restore(JSON.parse_string(JSON.stringify(before, "", true, true))).is_empty(),
			"restore the ordinary party before the separate prison fixture")


func _check_prutuk_door(s: GameSession) -> void:
	if not _check_underworld_healing_merchant(s): return
	var dlg := s.dialogue_runtime
	s.sim.interior._items = s._native_items
	s.sim.interior._creatures = s._native_creatures
	var entered := s.enter_sector(Vector2i(16,13),dlg.table,dlg.code)
	if not expect(entered.ok, "the native Prutuk sector opens the deferred door: " + str(entered.get("error"))): return
	var door := s.underworld_door("83")
	var store := s.sim.interior.triggers
	if not expect(not door.is_empty() and (store.state(door["trigger_id"]) & 0x8001) == 1
			and not s.native_source_context.has("prutuk_door_open_pending"),
			"the physical Prutuk door is unlocked and open, and the deferral was consumed"): return
	for y in range(857,861):
		expect(store.script_trigger_at(Vector2i(1033,y),0) == door["trigger_id"],
			"each of the four authored Prutuk threshold cells owns the opened trigger")
	var saved := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(reason.is_empty() and s.underworld_door("83") == door
			and (s.sim.interior.triggers.state(door["trigger_id"]) & 0x8001) == 1,
			"cold load retains the open Prutuk object rather than birthing another: " + reason): return
	dlg = s.dialogue_runtime
	var offered: Dictionary = dlg.open("res:17806")
	if not expect(offered.ok and offered.choices.size() == 1 and offered.choices[0].procedure == "eq_22",
			"Ashanti offers her original non-demon answer: " + offered.error): return
	var choice: Dictionary = dlg.choose(0, offered.revision)
	if not expect(choice.ok, "Ashanti starts the rescue: " + choice.error): return
	if not expect(s.quest_log.is_done(22) and s.quest_log.is_running(23)
			and s.quest_log.quest_targets.get(23,{}).get("handle") == "res:17807"
			and s.quest_log.effects.any(func(row): return row == {"kind":"MineAutosave","slot":"uw_autosave_03"})
			and s.native_source_context.get("prutuk_prison_lock_pending") == true,
			"Ashanti starts the original Prutuk rescue, compass and checkpoint"): return
	saved = s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(reason.is_empty(), "restore the pending prison lock before loading its sector: " + reason): return
	dlg = s.dialogue_runtime
	s.sim.interior._items = s._native_items
	s.sim.interior._creatures = s._native_creatures
	entered = s.enter_sector(Vector2i(12,14),dlg.table,dlg.code)
	if not expect(entered.ok, "the native prison sector enters: " + str(entered.get("error"))): return
	var prison := s.underworld_door("43")
	if not expect(not prison.is_empty() and (s.sim.interior.triggers.state(prison["trigger_id"]) & 0x8001) == 0x8000
			and not s.native_source_context.has("prutuk_prison_lock_pending"),
			"the physical prison door consumes Ashanti's pending lock, without reopening the jail"): return
	_check_prutuk_release(s, prison["trigger_id"])

func _check_prutuk_release(s: GameSession, trigger: int) -> void:
	var hero := s.registry.get_actor(s.player_id)
	s.sim.tick_once(s.registry,hero.cell,0.05)
	s.after_tick()
	var guards: Array[int] = []
	for actor_id: int in s.registry.ids():
		var guard := s.registry.get_actor(actor_id)
		if guard.native_runtime.get("source_offset") in [68337,68410]:
			guards.append(actor_id)
	if not expect(guards.size() == 2, "Ashanti's rescue creates both original prison guards"): return
	if not _check_prutuk_idle(s, guards[0]): return
	if not _check_prutuk_sight(s, guards): return
	for index in guards.size():
		hero = s.registry.get_actor(s.player_id)
		var guard := s.registry.get_actor(guards[index])
		guard.hp = 0
		s._consume_native_death(guard,hero)
		var cast := s.quest_log
		var host := s.dialogue_runtime
		var open := index == 1
		if not expect(s.error.is_empty() and cast.named_variable("prutuk_countdown")["value"] == index + 1
				and s.sim.interior.triggers.state(trigger) & 0x8001 == (1 if open else 0x8000)
				and int(cast.entry("res:17807")["dialogue"]) == (host.definition_index("dlg_prutuk_hq_23") if open else 0),
				"guard death %d must deliver once and only the last guard frees Prutuk: %s" % [index + 1,s.error]): return
		var saved := s.snapshot()
		if index == 0:
			var corrupt := saved.duplicate(true)
			var native: Dictionary = ActorState.decode_source_data(corrupt["native_world"])
			for row: Dictionary in native["transitions"]:
				if row.get("kind") == "callback" and row.get("victim") == guard.id: row.erase("error")
			corrupt["native_world"] = var_to_bytes(native).hex_encode()
			if not expect(not s.restore(corrupt).is_empty() and s.snapshot() == saved,
					"a missing guard callback receipt cannot alter the warm rescue"): return
		var reason := s.restore(JSON.parse_string(JSON.stringify(saved)))
		if not expect(reason.is_empty(), "cold load retains the partial or completed rescue: " + reason): return
		s._consume_native_death(s.registry.get_actor(guards[index]),s.registry.get_actor(s.player_id))
		if not expect(s.quest_log.named_variable("prutuk_countdown")["value"] == index + 1,
				"an already consumed guard cannot replay after reload"): return
	var offered: Dictionary = s.dialogue_runtime.open("res:17807")
	if not expect(offered.ok and offered.choices.size() == 2
			and offered.choices[0].procedure == "btn_accept_prutuk_hq_23"
			and offered.choices[1].procedure == "btn_decline_prutuk_hq_23",
			"freed Prutuk offers both original answers: " + offered.error): return
	var released := s.snapshot()
	for index in [0,1]:
		if index == 1 and not expect(s.restore(JSON.parse_string(JSON.stringify(released))).is_empty(),
				"cold load reopens both Prutuk answers"): return
		var dlg := s.dialogue_runtime
		var choice: Dictionary = dlg.choose(index,dlg.revision)
		if not expect(choice.ok, "Prutuk choice %d starts the Tuktuk quest: %s" % [index,choice.error]): continue
		var hero_now := s.registry.get_actor(s.player_id)
		var prisoner := s.registry.get_actor(int(s.quest_log.entry("res:17807")["actor_id"]))
		if not expect(s.quest_log.is_done(23) and s.quest_log.is_running(24)
				and (index == 0) == hero_now.native_runtime["relations924"].has(prisoner.native_reference)
				and int(s.quest_log.entry("res:17807")["dialogue"]) == 0
				and s.quest_log.quest_targets[24]["cell"] == Vector2i(817,1066),
				"Prutuk choice %d preserves its party result and the original Tuktuk marker" % index): continue
		var saved := s.snapshot()
		var reason := s.restore(JSON.parse_string(JSON.stringify(saved)))
		expect(reason.is_empty() and s.snapshot() == saved,
			"cold load preserves the Prutuk choice and Quest 24 without replay: " + reason)
		for row: Array in [[69557, Vector2i(818, 1064), Vector2i(819, 1068)],
				[69647, Vector2i(427, 1170), Vector2i(433, 1170)]]:
			var records: Array = dlg.vm.decode(dlg.code, row[0], 90)
			if not expect(records.size() == 1, "read the authored trap rectangle"): return
			var args: Array = records[0]["args"]
			var rect := s.quest_log._base_trigger_record(args, row[0])
			expect(rect.get("cell") == row[1] and rect.get("end") == row[2] and rect.get("layer") == 0,
				"trap corners resolve from StartCode with inclusive bounds: %s" % [rect])
			args[2][1] = args[1][1]
			expect(s.quest_log._base_trigger_record(args, row[0]).is_empty(),
				"a malformed second corner cannot silently collapse the trap")
		var source: PackedByteArray = dlg.code
		var malformed := source.duplicate()
		malformed[70265 + 25] ^= 0x40
		dlg.code = malformed
		reason = s.quest_log.enter_runtime_base_trigger(Vector2i(817, 1066), 0, s.player_id)
		dlg.code = source
		if not expect(not reason.is_empty() and s.snapshot() == saved,
				"a bad late barrier leaves the entire trap transaction untouched"): return
		reason = s.quest_log.enter_runtime_base_trigger(Vector2i(817, 1066), 0, s.player_id)
		if not expect(reason.is_empty(), "the authored trap setup commits: " + reason): return
		var mercenary := s.registry.get_actor(int(s.quest_log.entry("res:ID_NPC_MERC").get("actor_id", 0)))
		expect(s._native_alive(mercenary) and mercenary.native_type == 355
			and Movement.native_cell(mercenary.native_movement.world_position) == Vector2i(495, 939),
			"MAKEMICK publishes the authored mercenary rather than only a declaration")
		var barriers: Dictionary = s.native_source_context.get("script_ritual_barriers", {})
		var refs := {}
		for i in 17:
			var label := "tp_hq_24" + String.chr(97 + i)
			var effect: Dictionary = barriers.get(label, {})
			refs[effect.get("ref", 0)] = true
		expect(refs.size() == 17 and not refs.has(0), "the trap creates 17 distinct authored barriers")
		var armed := s.snapshot()
		reason = s.restore(JSON.parse_string(JSON.stringify(armed)))
		expect(reason.is_empty() and s.snapshot() == armed, "cold load retains the armed trap: " + reason)
		reason = s.quest_log.enter_runtime_base_trigger(Vector2i(817, 1066), 0, s.player_id)
		expect(reason.is_empty() and s.snapshot() == armed, "re-entering the spent setup does nothing: " + reason)
		for boundary: Vector2i in [Vector2i(818, 1064), Vector2i(427, 1170)]:
			if not expect(s.restore(JSON.parse_string(JSON.stringify(armed))).is_empty(),
					"each boundary starts from the same armed save"): return
			var warped_hero := s.registry.get_actor(s.player_id)
			var relations: PackedInt32Array = warped_hero.native_runtime["relations924"].duplicate()
			reason = s.quest_log.enter_runtime_base_trigger(boundary, 0, s.player_id)
			expect(reason.is_empty() and Movement.native_cell(warped_hero.native_movement.world_position) == Vector2i(337, 982)
				and warped_hero.native_runtime["relations924"] == relations,
				"either armed boundary transports the hero without changing the party: " + reason)
			for reference in relations:
				var follower := s._actor_by_source_reference(reference)
				expect(s._native_alive(follower) and follower.native_runtime["owner_ref"] == warped_hero.native_reference
					and follower.native_movement.world_position.distance_to(warped_hero.native_movement.world_position) < 1120,
					"the same companion lands near the hero at either boundary")
			if not _check_tuktuk_exit(s): return
		_check_ceriri_glyph(s)


func _check_ceriri_glyph(s: GameSession) -> void:
	var cast := s.quest_log
	var ceriri := s.registry.get_actor(int(cast.entry("res:17809").get("actor_id", 0)))
	if not expect(s._native_alive(ceriri) and ceriri.native_type == 252
			and Movement.native_cell(ceriri.native_movement.world_position) == Vector2i(292, 1302),
			"Quest 25 places its original source actor"): return
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(ceriri.native_movement.world_position, hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = ceriri.support_ref
	hero.support_layer = ceriri.support_layer
	s._stamp_native_cell(hero)
	ceriri.hp = 0
	s._consume_native_death(ceriri, hero)
	var dropped := s.items.all_instances().filter(func(item): return item.definition_id == 4941)
	if not expect(s.error.is_empty() and dropped.size() == 1 and cast.is_running(25)
			and cast.quest_targets[25]["handle"] == "res:17821"
			and dropped[0].cell == Vector2i(292, 1302),
			"Ceriri's death produces one glyph at his own position: " + s.error): return
	var id: int = dropped[0].instance_id
	var loose := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(loose, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == loose,
			"cold load preserves the untaken glyph: " + reason): return
	reason = s.pickup_item(id)
	if not expect(reason.is_empty() and s.items.instance(id) == null and cast.is_running(25)
			and cast.quest_targets[25]["cell"] == Vector2i(288, 1307)
			and s.native_source_context.get("runtime_base_triggers", []).any(func(row):
				return row["name"] == "tp_dimgate_2a" and row["cell"] == Vector2i(287, 1306) \
					and row["end"] == Vector2i(288, 1307) and row["layer"] == 0),
			"taking the glyph alone arms the original Chapter Two gate: " + reason): return
	var taken := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(taken, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == taken and not s.pickup_item(id).is_empty(),
			"cold load does not replay the Chapter Two glyph or portal: " + reason): return
	_check_ceriri_gate(s)


func _check_ceriri_gate(s: GameSession) -> void:
	var cast := s.quest_log
	var previous_id := int(cast.entry("res:17792").get("actor_id", 0))
	var gate := Vector2i(288, 1307)
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(gate), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	var before := s.snapshot()
	var party: PackedInt32Array = hero.native_runtime["relations924"].duplicate()
	var dlg := s.dialogue_runtime
	var opcode: int = dlg.code.decode_u16(73454)
	dlg.code.encode_u16(73454, 65535)
	var reason := cast.enter_runtime_base_trigger(gate, 0, hero.id)
	dlg.code.encode_u16(73454, opcode)
	if not expect(not reason.is_empty() and s.snapshot() == before,
			"malformed next-quest birth leaves the hero, portal and quest state intact"): return
	reason = cast.enter_runtime_base_trigger(gate, 0, hero.id)
	var demon := s.registry.get_actor(int(cast.entry("res:17792").get("actor_id", 0)))
	if not expect(reason.is_empty() and cast.is_done(25) and cast.is_running(26)
			and hero.native_movement.world_position == Movement.cell_center(Vector2i(2540, 3565))
			and s._native_alive(demon) and demon.native_type == 94
			and demon.id != previous_id and s.registry.get_actor(previous_id).native_death_consumed
			and hero.native_runtime["relations924"] == party
			and demon.native_movement.world_position == Movement.cell_center(Vector2i(2540, 3575)),
			"Ceriri's original portal closes Quest 25 and places the next Sakkara encounter: " + reason): return
	var arrived := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(arrived, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == arrived and cast.entry("res:17792")["actor_id"] == demon.id,
			"cold load preserves the Chapter Two gate arrival and new boss without replay: " + reason): return
	var reordered := arrived.duplicate(true)
	var incarnations: Array[int] = []
	for index in reordered["cast"].size():
		if reordered["cast"][index]["handle"] == "res:17792": incarnations.append(index)
	if not expect(incarnations.size() == 2, "the snapshot retains both Sakkara identities"): return
	var first: Dictionary = reordered["cast"][incarnations[0]]
	reordered["cast"][incarnations[0]] = reordered["cast"][incarnations[1]]
	reordered["cast"][incarnations[1]] = first
	if not expect(not s.restore(reordered).is_empty() and s.snapshot() == arrived,
			"an older corpse cannot take back the living boss's name in a saved cast"): return
	hero = s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(gate), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	reason = cast.enter_runtime_base_trigger(gate, 0, hero.id)
	if not expect(reason.is_empty() and cast.entry("res:17792")["actor_id"] == demon.id
			and hero.native_movement.world_position == Movement.cell_center(Vector2i(2540, 3565))
			and hero.native_runtime["relations924"] == party
			and s.native_source_context["runtime_base_triggers"].filter(func(row): return row["offset"] == 70450).size() == 1,
			"using the stock gate again transports the same party without restarting Quest 26: " + reason): return
	if not _check_second_hellgate(s): return
	_check_second_sakkara_glyph(s, demon.id)


func _check_second_hellgate(s: GameSession) -> bool:
	var dlg := s.dialogue_runtime
	var result := s.enter_sector(Vector2i(39, 55), dlg.table, dlg.code)
	var effects: Dictionary = s.native_source_context.get("script_ritual_barriers", {})
	var gate: Dictionary = effects.get("hellgate_down2", {})
	if not expect(result.ok and gate.get("raw") == Vector2i(136398, 191299)
			and gate.get("layer") == 0 and gate.get("support") == 0 and gate.get("ref", 0) > 16,
			"the owned Chapter Two sector births its original downward portal: " + str(result.get("error"))): return false
	var opened := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(opened, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == opened, "cold load retains both original hellgate identities: " + reason): return false
	dlg = s.dialogue_runtime
	result = s.enter_sector(Vector2i(39, 55), dlg.table, dlg.code)
	return expect(result.ok and s.native_source_context["script_ritual_barriers"]["hellgate_down2"]["ref"] == gate["ref"],
			"re-entering the source sector cannot create a duplicate second hellgate")


func _check_second_sakkara_glyph(s: GameSession, demon_id: int) -> void:
	var cast := s.quest_log
	var demon := s.registry.get_actor(demon_id)
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(demon.native_movement.world_position, hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = demon.support_ref
	hero.support_layer = demon.support_layer
	s._stamp_native_cell(hero)
	demon.hp = 0
	s._consume_native_death(demon, hero)
	var drops := s.items.all_instances().filter(func(item): return item.definition_id == 4942)
	if not expect(s.error.is_empty() and drops.size() == 1 and drops[0].cell == Vector2i(2540, 3575)
			and cast.quest_targets[26].get("handle") == "res:17822",
			"the second Sakkara drops his own glyph after the previously consumed identity: " + s.error): return
	var id: int = drops[0].instance_id
	var loose := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(loose, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == loose,
			"cold load retains the second Sakkara's uncollected glyph: " + reason): return
	reason = s.pickup_item(id)
	if not expect(reason.is_empty() and s.items.instance(id) == null and cast.is_running(26)
			and cast.quest_targets[26]["cell"] == Vector2i(2540, 3564)
			and s.native_source_context.get("runtime_base_triggers", []).filter(func(row):
				return row["offset"] == 73037 and row["cell"] == Vector2i(2540, 3564) \
					and row["end"] == Vector2i(2541, 3565) and row["layer"] == 0).size() == 1,
			"taking the second Sakkara's glyph arms the original Chapter Two close once: " + reason): return
	var taken := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(taken, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == taken and not s.pickup_item(id).is_empty(),
			"cold loading and repeating Take cannot recreate the Chapter Two closing trigger: " + reason): return
	_check_prutuk_door_two(s)
	reason = s.restore(JSON.parse_string(JSON.stringify(taken, "", true, true)))
	if not expect(reason.is_empty(), "restore the still-armed closing scene without the independent door test: " + reason): return
	_check_chapter_two_close(s)


func _check_chapter_two_close(s: GameSession) -> void:
	var cast := s.quest_log
	var gate := Vector2i(2540, 3564)
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(gate), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	var vilya := s.registry.get_actor(int(cast.entry("res:17790")["actor_id"]))
	var party: PackedInt32Array = hero.native_runtime["relations924"].duplicate()
	var vilya_index := party.find(vilya.native_reference)
	if vilya_index >= 0: party.remove_at(vilya_index)
	var armed := s.snapshot()
	var dlg := s.dialogue_runtime
	var operand: int = dlg.code.decode_s32(71709)
	dlg.code.encode_s32(71709, 2601)
	var reason := cast.enter_runtime_base_trigger(gate, 0, hero.id)
	dlg.code.encode_s32(71709, operand)
	if not expect(not reason.is_empty() and s.snapshot() == armed,
			"an invalid final timer cannot consume the closing rectangle or separate the party"): return
	reason = cast.enter_runtime_base_trigger(gate, 0, hero.id)
	if not expect(reason.is_empty(), "the original Chapter Two close starts: " + reason): return
	var effects: Dictionary = s.native_source_context["script_ritual_barriers"]
	var timers: Array = s.native_source_context.get("script_timers", [])
	if not expect(cast.is_running(26) and cast.script_mode == 3 and not effects.has("res:17803")
			and effects.keys().filter(func(handle): return str(handle).begins_with("chapter26_dust_")).size() == 6
			and timers.map(func(timer): return [timer["id"], timer["delay"]]) == [[2601,4],[2602,1],[2603,2],[2604,3]]
			and vilya.native_runtime["owner_ref"] == 0 and hero.native_runtime["relations924"] == party
			and float(vilya.hp) > 0.0 and s.native_source_context.get("prutuk_door_two_pending") == true,
			"the close starts all four authored timers, preserves the party other than Vilya, and retires the entry portal"): return
	var closing := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(closing, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == closing, "cold load retains the pending Chapter Two close: " + reason): return
	_check_chapter_two_timers(s, vilya.id, int(timers[0]["start"]))


func _check_chapter_two_timers(s: GameSession, vilya_id: int, start: int) -> void:
	var cast := s.quest_log
	for n in range(1,4):
		var before: int = s.native_source_context.get("script_cast_effect791", []).size()
		s._run_due_script_timers(start + n)
		var pulses: int = s.native_source_context.get("script_cast_effect791", []).size() - before
		if not expect(s.error.is_empty() and cast.script_mode == 3 and pulses == [9,8,10][n - 1],
				"Chapter Two timer phase %d keeps the scene locked and emits the original pulses: %s" % [n,s.error]): return
		var phase := s.snapshot()
		var reason := s.restore(JSON.parse_string(JSON.stringify(phase, "", true, true)))
		if not expect(reason.is_empty() and s.snapshot() == phase, "cold load retains calendar phase %d: %s" % [n, reason]): return
	var still_locked := s.snapshot()
	var dlg := s.dialogue_runtime
	var op: int = dlg.code.decode_u16(72000)
	dlg.code.encode_u16(72000, 0xffff)
	s._run_due_script_timers(start + 4)
	dlg.code.encode_u16(72000, op)
	if not expect(not s.error.is_empty() and s.snapshot() == still_locked,
			"an invalid final journal update cannot release input, close the gate or move the actors"): return
	s.error = ""
	s._run_due_script_timers(start + 4)
	var valor := s.registry.get_actor(int(cast.entry("res:17793").get("actor_id",0)))
	var vilya := s.registry.get_actor(vilya_id)
	if not expect(s.error.is_empty() and cast.script_mode == 0 and cast.is_running(26)
			and not s.native_source_context.has("script_timers")
			and s.native_source_context["script_ritual_barriers"]["hellgate_down2"].get("closed") == true
			and Movement.native_cell(vilya.native_movement.world_position) == Vector2i(346,1723)
			and valor != null and cast.quest_targets[26].get("handle") == "res:17793"
			and Movement.native_cell(valor.native_movement.world_position) == Vector2i(2539,3574)
			and cast.entry("res:17793").get("dialogue") == s.dialogue_runtime.definition_index("dlg_valor_hq_26"),
			"the final timer closes the lower gate, delivers both actors and offers Valor without ending Quest 26: " + s.error): return
	var waiting := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(waiting, "", true, true)))
	s._run_due_script_timers(start + 4)
	if not expect(reason.is_empty() and s.snapshot() == waiting,
			"cold load cannot replay the spent Chapter Two timers: " + reason): return
	_check_valor_pirate_handoff(s)


func _check_valor_pirate_handoff(s: GameSession) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var hero := s.registry.get_actor(s.player_id)
	var hero_raw := hero.native_movement.world_position
	var party: PackedInt32Array = hero.native_runtime["relations924"].duplicate()
	var valor := s.registry.get_actor(int(cast.entry("res:17793").get("actor_id",0)))
	s.observe_authored_listener(valor)
	var offered: Dictionary = dlg.open("res:17793")
	if not expect(offered.ok and offered.choices.size() == 1 and offered.choices[0].procedure == "eq_26",
			"Valor's original acknowledgement is offered before Quest 26 can finish"): return
	var active := s.snapshot()
	var op: int = dlg.code.decode_u16(74240)
	dlg.code.encode_u16(74240, 0xffff)
	var refused: Dictionary = dlg.choose(0, offered.revision)
	dlg.code.encode_u16(74240, op)
	if not expect(not refused.ok and s.snapshot() == active,
			"an invalid final pirate birth cannot clear Valor's choice or finish Quest 26"): return
	var chosen: Dictionary = dlg.choose(0, offered.revision)
	if not expect(chosen.ok and cast.is_done(26) and cast.is_running(31) and not cast.quest_targets.has(26)
			and cast.quest_targets[31].get("handle") == "res:17816"
			and cast.quest_targets[31].get("cell") == Vector2i(3040,4115)
			and hero.native_movement.world_position == hero_raw and hero.native_runtime["relations924"] == party
			and not s.native_source_context.get("runtime_base_triggers", []).any(func(row): return row.get("offset") in [73684,74302]),
			"one acknowledgement starts Quest 31 without teleporting the hero, replacing Prutuk or creating a multiplayer portal: " + chosen.error): return
	var reason := s.materialize_source_actors(31)
	var pirate_refs: Array = s.native_source_context["groups29968"].get(3101, [])
	var percy := s.registry.get_actor(int(cast.entry("res:17816").get("actor_id", 0)))
	if not expect(reason.is_empty() and percy != null and percy.native_type == 171
			and cast.entry("res:17816").get("dialogue") == dlg.definition_index("dlg_pottypercy_31")
			and pirate_refs.size() == 4 and pirate_refs.has(percy.native_reference),
			"Percy and three distinct pirates bind to group 3101: " + reason): return
	var next := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(next, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == next, "cold load retains the pirate handoff once: " + reason): return
	_check_pirate_fight(s)


func _check_pirate_fight(s: GameSession) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var percy := s.registry.get_actor(int(cast.entry("res:17816")["actor_id"]))
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(percy.native_movement.world_position + Vector2i(16, 0), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = percy.support_ref
	hero.support_layer = percy.support_layer
	s._stamp_native_cell(hero)
	if not expect(s.request_talk(percy.id).ok, "request the original Percy talk through the living actor"): return
	var request: Dictionary = {}
	for _tick in 90:
		s.sim.tick_once(s.registry,hero.cell,1.0/60.0)
		s.after_tick()
		request = s.take_dialogue_request()
		if not request.is_empty(): break
	if not expect(request.get("owner_id") == percy.id, "Percy owns the live dialogue request"): return
	var opened: Dictionary = dlg.open(request["handle"])
	s._after_talk_tick()
	if not expect(opened.ok and opened.choices.size() == 1 and opened.choices[0].procedure == "eq_31",
			"Percy introduces the original pirate fight: " + opened.error): return
	var original := s.snapshot()
	var opcode: int = dlg.code.decode_u16(74651)
	dlg.code.encode_u16(74651, 0xffff)
	var refused: Dictionary = dlg.choose(0, opened.revision)
	dlg.code.encode_u16(74651, opcode)
	if not expect(not refused.ok and s.snapshot() == original,
			"an invalid original pirate autosave record leaves Percy's reply intact"): return
	var chosen: Dictionary = dlg.choose(0, opened.revision)
	if not expect(chosen.ok and cast.is_done(31) and cast.is_running(32) and not cast.quest_targets.has(31)
			and cast.quest_targets[32].get("cell") == Vector2i(3010,4136)
			and cast.effects.any(func(row): return row == {"kind":"MineAutosave", "slot":"uw_autosave_06"}),
			"Percy's reply starts Quest 32 and offers the installed autosave: " + chosen.error): return
	var enemies: Array = s.native_source_context["groups29968"].get(3201, [])
	var types: Array[int] = []
	for reference: int in enemies:
		var foe := s._actor_by_source_reference(reference)
		if not expect(s._native_alive(foe), "each authored pirate enemy has a live identity"): return
		types.append(foe.native_type)
	types.sort()
	if not expect(types == [178,178,178,179,179,179,180,180,180,181,181,181],
			"the named autosave boundary already owns all twelve original enemy bodies"): return
	var pending := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(pending, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == pending and not cast.effects.any(func(row):
		return row.get("kind") == "MineAutosave"), "cold load retains the twelve enemies without writing another autosave: " + reason): return
	if not _check_pirate_portals(s): return
	_check_pirate_victory(s, enemies.duplicate())


func _check_pirate_portals(s: GameSession) -> bool:
	var cast := s.quest_log
	var hero := s.registry.get_actor(s.player_id)
	var party: PackedInt32Array = hero.native_runtime["relations924"].duplicate()
	var reason := cast.enter_runtime_base_trigger(Vector2i(3011,4136),0,hero.id)
	if not expect(reason.is_empty() and cast.quest_targets[32].get("cell") == Vector2i(3305,368),
			"the first compass threshold points toward the far dungeon mouth: " + reason): return false
	for pair: Array in [[Vector2i(3010,4136),Vector2i(3387,674)],[Vector2i(3388,674),Vector2i(3012,4136)],
			[Vector2i(3307,367),Vector2i(3154,4560)],[Vector2i(3153,4560),Vector2i(3306,367)]]:
		hero.native_movement.bind_native_position(Movement.cell_center(pair[0]),hero.facing)
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		s._stamp_native_cell(hero)
		reason = cast.enter_runtime_base_trigger(pair[0],0,hero.id)
		if not expect(reason.is_empty() and Movement.native_cell(hero.native_movement.world_position) == pair[1]
				and hero.native_runtime["relations924"] == party and cast.is_running(32),
				"the authored portal %s sends the same hero and party to %s: %s" % [pair[0],pair[1],reason]): return false
		for reference: int in party:
			var follower := s._actor_by_source_reference(reference)
			if not expect(s._native_alive(follower) and follower.native_runtime["owner_ref"] == hero.native_reference
					and follower.native_movement.world_position.distance_to(hero.native_movement.world_position) < 1120,
					"the same companion follows through the underground passage"): return false
	var through := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(through, "", true, true)))
	return expect(reason.is_empty() and s.snapshot() == through, "cold load keeps the party and the original dungeon destination: " + reason)


func _check_pirate_victory(s: GameSession, enemies: Array) -> void:
	var cast := s.quest_log
	var percy := s.registry.get_actor(int(cast.entry("res:17816")["actor_id"]))
	var before := percy.native_movement.world_position
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(Vector2i(3203,4495)), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	for index in enemies.size():
		var foe := s._actor_by_source_reference(enemies[index])
		hero = s.registry.get_actor(s.player_id)
		foe.hp = 0
		s._consume_native_death(foe, hero)
		var remaining: Array = s.native_source_context["groups29968"].get(3201, [])
		if not expect(s.error.is_empty() and remaining.size() == enemies.size() - index - 1 and cast.is_running(32),
				"pirate death %d must be delivered once while Quest 32 stays active: %s" % [index+1,s.error]): return
		if index == 0:
			var marker: Dictionary = s.native_source_context.get(GameSession.VALOR_GROUP_COMPASS, {})
			if not expect(remaining.has(marker.get("reference")) and s.compass_slots()["temporary"] != null,
					"the native survivor compass points to one of the eleven remaining pirates"): return
			var progress := s.snapshot()
			var forged := progress.duplicate(true)
			var world: Dictionary = ActorState.decode_source_data(forged["native_world"])
			world["context"]["groups29968"][3201].sort()
			forged["native_world"] = var_to_bytes(world).hex_encode()
			if not expect(not s.restore(forged).is_empty() and s.snapshot() == progress,
					"reordering surviving pirates would change their original compass selection"): return
			var restored := s.restore(JSON.parse_string(JSON.stringify(progress, "", true, true)))
			if not expect(restored.is_empty() and s.snapshot() == progress,
					"cold load retains the remaining group and closest survivor marker: " + restored): return
			percy = s.registry.get_actor(percy.id)
		if index < enemies.size() - 1:
			if not expect(not cast.entry("res:17816").get("dialogue_enabled") and percy.native_movement.world_position == before,
					"surviving enemies keep Percy in place and silent"): return
			continue
		if not expect(cast.quest_targets[32].get("handle") == "res:17816"
				and cast.entry("res:17816")["dialogue"] == s.dialogue_runtime.definition_index("dlg_pottypercy_hq_32")
				and Movement.native_cell(percy.native_movement.world_position).distance_squared_to(Vector2i(3206,4505)) <= 18,
				"the final death moves the same Percy and exposes his Quest 32 acknowledgement"): return
	var stable: Dictionary = s.native_source_context.get(GameSession.SCRIPT_PIRATE_STABLE, {})
	var setup: Dictionary = s.native_source_context.get(QuestCast.QUEST_SETUP, {})
	if not expect(stable.get("level") == 40 and stable.get("xp_class") == 9 \
			and setup.has(7620) and setup.has(7622) and setup.has(9515),
			"pirate victory turns on the original side quests and level-40 horse stock"): return
	var after := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(after, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == after, "cold load retains the pirate victory: " + reason): return
	s._consume_native_death(s._actor_by_source_reference(enemies.back()), s.registry.get_actor(s.player_id))
	if not expect(s.snapshot() == after, "repeating the last dead body cannot move the party or wake another encounter"): return
	_check_pirate_navigator(s)


func _check_pirate_navigator(s: GameSession) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var offered: Dictionary = dlg.open("res:17816")
	if not expect(offered.ok and offered.choices.size() == 1 and offered.choices[0].procedure == "eq_32",
			"Percy offers the original end of the pirate fight: " + offered.error): return
	var original := s.snapshot()
	var opcode: int = dlg.code.decode_u16(76562)
	dlg.code.encode_u16(76562, 0xffff)
	var refused: Dictionary = dlg.choose(0, offered.revision)
	dlg.code.encode_u16(76562, opcode)
	if not expect(not refused.ok and s.snapshot() == original,
			"a malformed cage must not advance Percy or the quest chain"): return
	var chosen: Dictionary = dlg.choose(0, offered.revision)
	if not expect(chosen.ok and cast.is_done(32) and cast.is_running(33)
			and cast.quest_targets[33].get("cell") == Vector2i(3173,4483)
			and cast.named_variable("atmos_rg54").get("value",0) == 1,
			"Percy starts the original navigator rescue: " + chosen.error): return
	var reason := s.materialize_source_actors(33)
	var navigator := s.registry.get_actor(int(cast.entry("res:17818").get("actor_id",0)))
	var crab := s.registry.get_actor(int(cast.entry("res:17813").get("actor_id",0)))
	var cage: Dictionary = s.native_source_context.get("script_ritual_barriers", {}).get("res:17833", {})
	if not expect(reason.is_empty() and s._native_alive(navigator) and navigator.native_type == 357
			and Movement.native_cell(navigator.native_movement.world_position) == Vector2i(2960,5202)
			and cage.get("raw") == navigator.native_movement.world_position
			and s._native_alive(crab) and crab.native_type == 348
			and Movement.native_cell(crab.native_movement.world_position) == Vector2i(2947,5183),
			"the navigator, his cage and the crab queen keep their exact authored placements: " + reason): return
	var pending := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(pending, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == pending, "cold load retains the caged navigator and crab queen: " + reason): return
	_check_free_navigator(s, crab.id, navigator.id)


func _check_free_navigator(s: GameSession, crab_id: int, navigator_id: int) -> void:
	var cast := s.quest_log
	var hero := s.registry.get_actor(s.player_id)
	var crab := s.registry.get_actor(crab_id)
	var navigator := s.registry.get_actor(navigator_id)
	var gate := Vector2i(3173,4481)
	hero.native_movement.bind_native_position(Movement.cell_center(gate), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	var reason := cast.enter_runtime_base_trigger(gate, 0, hero.id)
	if not expect(reason.is_empty() and cast.quest_targets[33].get("handle") == "res:17813",
			"the navigator route points to the exact crab queen: " + reason): return
	hero.native_movement.bind_native_position(crab.native_movement.world_position, hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	crab.hp = 0
	s._consume_native_death(crab, hero)
	if not expect(s.error.is_empty() and cast.is_running(33)
			and not s.native_source_context["groups29968"].has(3301)
			and not s.native_source_context.get("script_ritual_barriers", {}).has("res:17833")
			and cast.quest_targets[33].get("handle") == "res:17818"
			and s._native_alive(navigator) and navigator.native_runtime["owner_ref"] == 0,
			"the original crab death frees but does not recruit the same navigator: " + s.error): return
	var offered: Dictionary = s.dialogue_runtime.open("res:17818")
	if not expect(offered.ok and offered.choices.size() == 1 and offered.choices[0].procedure == "btn_ok_wilfotony_hq_33c",
			"the freed navigator offers the original escort reply"): return
	var freed := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(freed, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == freed, "cold load retains the opened rescue dialogue: " + reason): return
	s._consume_native_death(s.registry.get_actor(crab_id), s.registry.get_actor(s.player_id))
	if not expect(s.snapshot() == freed, "the spent queen does not replay the rescue"): return
	_check_navigator_escort(s, navigator_id)


func _check_navigator_escort(s: GameSession, navigator_id: int) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var navigator := s.registry.get_actor(navigator_id)
	var hero := s.registry.get_actor(s.player_id)
	var entered := s.enter_sector(Vector2i(46,81), dlg.table, dlg.code)
	if not expect(entered.ok, "the navigator's original sector supplies the level limit: " + str(entered.get("error"))): return
	var party: PackedInt32Array = hero.native_runtime["relations924"].duplicate()
	var before := s.snapshot()
	var opcode: int = dlg.code.decode_u16(76055)
	dlg.code.encode_u16(76055, 0xffff)
	var refused: Dictionary = dlg.choose(0, dlg.revision)
	dlg.code.encode_u16(76055, opcode)
	if not expect(not refused.ok and s.snapshot() == before,
			"an invalid escort threshold refuses before changing the party or original reply"): return
	var accepted: Dictionary = dlg.choose(0, dlg.revision)
	party.append(navigator.native_reference)
	if not expect(accepted.ok and hero.native_runtime["relations924"] == party
			and navigator.native_runtime["owner_ref"] == hero.native_reference
			and (int(navigator.native_runtime["flags500"]) & 0x104) == 4 \
			and cast.quest_targets[33].get("cell") == Vector2i(3039,5149),
			"the navigator joins the original party and marks the authored escort rendezvous: " + accepted.error): return
	var escort := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(escort, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == escort, "cold load retains the same escorted navigator: " + reason): return
	hero = s.registry.get_actor(s.player_id)
	var point := Vector2i(3039,5148)
	hero.native_movement.bind_native_position(Movement.cell_center(point),hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	reason = cast.enter_runtime_base_trigger(point,0,hero.id)
	if not expect(reason.is_empty() and cast.quest_targets[33].get("handle") == "res:17816"
			and cast.entry("res:17816").get("dialogue") == dlg.definition_index("dlg_pottypercy_hq_33b"),
			"the original escort threshold points back to the same Percy and his final reply: " + reason): return
	_check_vernon_handoff(s, navigator_id, party)


func _check_vernon_handoff(s: GameSession, navigator_id: int, party: PackedInt32Array) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var hero := s.registry.get_actor(s.player_id)
	var navigator := s.registry.get_actor(navigator_id)
	var crew: Array = s.native_source_context["groups29968"].get(3101, []).duplicate()
	var offered: Dictionary = dlg.open("res:17816")
	if not expect(offered.ok and offered.choices.size() == 1 and offered.choices[0].procedure == "eq_33",
			"the same Percy offers the original navigator reward: " + offered.error): return
	var prior := s.snapshot()
	var opcode: int = dlg.code.decode_u16(78876)
	dlg.code.encode_u16(78876, 0xffff)
	var denied: Dictionary = dlg.choose(0, offered.revision)
	dlg.code.encode_u16(78876, opcode)
	if not expect(not denied.ok and s.snapshot() == prior,
			"a malformed Vernon birth refuses before releasing the navigator or moving the crew"): return
	var chosen: Dictionary = dlg.choose(0, offered.revision)
	party.remove_at(party.find(navigator.native_reference))
	if not expect(chosen.ok and cast.is_done(33) and cast.is_running(34) and hero.native_runtime["relations924"] == party
			and navigator.native_runtime["owner_ref"] == 0 and cast.quest_targets[34].get("cell") == Vector2i(3212,4460)
			and crew.size() == 5 and s.native_source_context["groups29968"].get(3101) == crew
			and not s.native_source_context.get("runtime_base_triggers", []).any(func(row): return row.get("offset") == 78820),
			"Percy releases the navigator and starts the original Vernon route without an unnamed trigger: " + chosen.error): return
	for ref: int in crew:
		var pirate := s._actor_by_source_reference(ref)
		if not expect(pirate != null and Movement.native_cell(pirate.native_movement.world_position).distance_squared_to(Vector2i(2695,4980)) <= 18,
				"each original pirate moved into the authored five-body formation"): return
	var vernon := s.registry.get_actor(int(cast.entry("res:17811").get("actor_id",0)))
	if not expect(s._native_alive(vernon)
			and cast.effects.any(func(row): return row == {"kind":"MineAutosave", "slot":"uw_autosave_07"}),
			"the named autosave boundary already owns the live Vernon actor"): return
	var pending := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(pending, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == pending, "cold load keeps the delivered Vernon objective and the released party: " + reason): return
	_check_vernon_amulet(s)


func _check_vernon_amulet(s: GameSession) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var meeting := s.snapshot()
	var vernon_id := int(cast.entry("res:17811").get("actor_id",0))
	var opened: Dictionary = dlg.open("res:17811")
	if not expect(opened.ok and opened.choices.map(func(row): return row["procedure"]) \
			== ["btn_accept_dlg_vernon_hq_34","btn_decline_dlg_vernon_hq_34"],
			"Vernon offers both installed replies: " + opened.error): return
	var chosen: Dictionary = dlg.choose(0, opened.revision)
	if not expect(chosen.ok and cast.is_running(34) and cast.quest_targets[34].get("handle") == "res:17834",
			"accepting Vernon exposes the first original amulet keeper: " + chosen.error): return
	for spec: Array in [["res:17834",170,4773,Vector2i(2572,4798)],["res:17835",214,4792,Vector2i(2539,4809)],
			["res:17836",215,4754,"res:17811"]]:
		var reason := s.materialize_source_actors(34)
		var keeper := s.registry.get_actor(int(cast.entry(spec[0]).get("actor_id",0)))
		var hero := s.registry.get_actor(s.player_id)
		if not expect(reason.is_empty() and s._native_alive(keeper) and keeper.native_type == spec[1],
				"the current amulet part belongs to its original living keeper: " + reason): return
		var feet := hero.native_movement.world_position
		keeper.hp = 0
		s._consume_native_death(keeper,hero)
		var drops := s.items.all_instances().filter(func(item): return item.definition_id == spec[2] \
			and item.location == ItemInstances.Location.GROUND)
		if not expect(s.error.is_empty() and drops.size() == 1 and drops[0].cell == Movement.native_cell(feet)
				and drops[0].cell != Movement.native_cell(keeper.native_movement.world_position),
				"the original amulet callback drops one part at the hero, not the distant body: " + s.error): return
		var item_id: int = drops[0].instance_id
		var pending := s.snapshot()
		reason = s.restore(JSON.parse_string(JSON.stringify(pending, "", true, true)))
		if not expect(reason.is_empty() and s.snapshot() == pending, "cold load retains the untaken part: " + reason): return
		reason = s.pickup_item(item_id)
		var taken := s.items.instance(item_id)
		var marker: Dictionary = cast.quest_targets[34]
		if not expect(reason.is_empty() and (taken == null or taken.location != ItemInstances.Location.GROUND)
				and (marker.get("cell") == spec[3] if spec[3] is Vector2i else marker.get("handle") == spec[3]),
				"taking the part once advances the original quest marker: " + reason): return
	var resolved: Dictionary = dlg.open("res:17811")
	if not expect(resolved.ok and resolved.choices.size() == 1 \
			and resolved.choices[0].procedure == "btn_ok_vernon_hq_34b",
			"the same Vernon acknowledges the three completed parts: " + resolved.error): return
	chosen = dlg.choose(0, resolved.revision)
	if not expect(chosen.ok and not s._native_alive(s.registry.get_actor(vernon_id)) \
			and _vernon_volcano_route(s), "accepting retires Vernon without combat: " + chosen.error): return
	var reason := s.restore(meeting)
	if not expect(reason.is_empty(), "reload the real pre-choice state: " + reason): return
	opened = dlg.open("res:17811")
	chosen = dlg.choose(1, opened.revision)
	var request := s.take_dialogue_request()
	if not expect(chosen.ok and request.get("definition","").nocasecmp_to("dlg_vernon_hq_34d") == 0 \
			and request.get("owner_id") == s.player_id, "declining queues the original player-owned dialogue: " + chosen.error): return
	chosen = dlg.open_definition(request["definition"], request["owner_id"])
	if not expect(chosen.ok and dlg.choices.size() == 1 and dlg.choices[0].procedure == "btn_ok_vernon_hq_34d",
			"declining opens Vernon’s installed acknowledgement: " + chosen.error): return
	chosen = dlg.choose(0, dlg.revision)
	var vernon := s.registry.get_actor(vernon_id)
	if not expect(chosen.ok and s._native_alive(vernon) and s.is_hostile(vernon_id) \
			and vernon.native_target_id == s.player_id and not _vernon_volcano_route(s),
			"declining makes the same Vernon attack; the volcano must wait for his death: " + chosen.error): return
	var pending := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(pending, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == pending, "cold load keeps Vernon’s hostile source identity: " + reason): return
	vernon = s.registry.get_actor(vernon_id)
	vernon.hp = 0
	s._consume_native_death(vernon,s.registry.get_actor(s.player_id))
	if not expect(s.error.is_empty() and _vernon_volcano_route(s),
			"Vernon’s original combat death opens the same volcano approach: " + s.error): return
	_check_volcano_waypoints(s)


func _check_volcano_waypoints(s: GameSession) -> void:
	var cast := s.quest_log
	var dlg := s.dialogue_runtime
	for boundary: Array in [[Vector2i(2589,4883),Vector2i(3656,6303),"trg_hq_34b"],
			[Vector2i(3656,6303),Vector2i(4752,5979),"trg_eq_34"]]:
		var reason := cast.enter_runtime_base_trigger(boundary[0],0,s.player_id)
		if not expect(reason.is_empty() and cast.quest_targets[34].get("cell") == boundary[1] \
				and s.native_source_context.get("runtime_base_triggers", []).filter(func(row): \
					return row.get("name") == boundary[2]).size() == 1,
				"the named volcano threshold installs exactly its next approach: " + reason): return
		var advanced := s.snapshot()
		if not expect(cast.enter_runtime_base_trigger(boundary[0],0,s.player_id).is_empty() \
				and s.snapshot() == advanced, "recrossing an old volcano threshold is inert"): return
	var prior := s.snapshot()
	var opcode: int = dlg.code.decode_u16(79662)
	dlg.code.encode_u16(79662,0xffff)
	var refused := cast.enter_runtime_base_trigger(Vector2i(4752,5979),0,s.player_id)
	dlg.code.encode_u16(79662,opcode)
	if not expect(not refused.is_empty() and s.snapshot() == prior,
			"a malformed Percy arrival refuses before deleting the Quest 34 goal or moving the crew"): return
	var percy_id := int(cast.entry("res:17816")["actor_id"])
	var percy := s.registry.get_actor(percy_id)
	var crew: Array = s.native_source_context["groups29968"][3101].duplicate()
	var reason := cast.enter_runtime_base_trigger(Vector2i(4752,5979),0,s.player_id)
	if not expect(reason.is_empty() and cast.is_done(34) and cast.is_running(35) \
			and cast.quest_targets[35].get("handle") == "res:17816",
			"the final volcano threshold closes Quest 34 and starts Percy’s original encounter: " + reason): return
	if not expect(int(cast.entry("res:17816")["actor_id"]) == percy.id \
			and s.native_source_context["groups29968"][3101] == crew \
			and cast.entry("res:17816")["dialogue"] == dlg.definition_index("dlg_pottypercy_hq_35") \
			and cast.source_commands.any(func(row): return row.get("handle") == "HERO" and row.has("deadline")),
			"the volcano moves and rebinds the existing Percy and crew, with the original Hero wait"): return
	var arrived := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(arrived, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == arrived,
			"cold load preserves the arrived crew, dialogue and destination without replay: " + reason): return
	var offered: Dictionary = dlg.open("res:17816")
	if not expect(offered.ok and offered.choices.size() == 1 \
			and offered.choices[0].procedure == "btn_ok_pottypercy_hq_35",
			"the same Percy offers the original volcano acknowledgement: " + offered.error): return
	var chosen: Dictionary = dlg.choose(0, offered.revision)
	if not expect(chosen.ok, "the original reply starts the pirates’ betrayal: " + chosen.error): return
	for ref: int in crew:
		var pirate := s._actor_by_source_reference(ref)
		if not expect(pirate != null and pirate.native_target_id == s.player_id and s.is_hostile(pirate.id),
				"each original crew reference becomes a hostile attacker"): return
	var pending := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(pending, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == pending,
			"cold load resumes the same pirate battle without repeating its choice: " + reason): return
	_check_volcano_door(s, percy_id, crew)


func _check_volcano_door(s: GameSession, percy_id: int, crew: Array) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var entered := s.enter_sector(Vector2i(74,93),dlg.table,dlg.code)
	var store := cast._trigger_store()
	var trigger := int(store.script_trigger_names().get("962",-1))
	if not expect(entered.ok and trigger >= 0 and store.script_trigger_reference("962") > 16 \
			and store.state(trigger) & 0x8000, "the native volcano sector owns its closed door: " + entered.get("error","")): return
	var percy := s.registry.get_actor(percy_id)
	percy.hp = 0
	s._consume_native_death(percy,s.registry.get_actor(s.player_id))
	if not expect(s.error.is_empty() and cast.is_done(35) and cast.is_running(36) \
			and store.state(trigger) & 1 and not store.state(trigger) & 0x8000,
			"Percy’s death alone opens the authored door and starts the next Sakkara quest: " + s.error): return
	for ref: int in crew:
		if ref != percy.native_reference:
			if not expect(s._native_alive(s._actor_by_source_reference(ref)),
					"the door does not require the other four pirates to die"): return
	var after := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(after, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == after,
			"cold load preserves the open volcano passage and the next quest: " + reason): return
	_check_volcano_glyph(s)


func _check_volcano_glyph(s: GameSession) -> void:
	var cast := s.quest_log
	var hero := s.registry.get_actor(s.player_id)
	var demon := s.registry.get_actor(int(cast.entry("res:17792").get("actor_id",0)))
	if not expect(s._native_alive(demon) and demon.native_runtime.get("source_offset") == 80212,
			"the live third Sakkara owns the volcano objective, not either corpse"): return
	hero.native_movement.bind_native_position(demon.native_movement.world_position,hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = demon.support_ref
	hero.support_layer = demon.support_layer
	s._stamp_native_cell(hero)
	var party: PackedInt32Array = hero.native_runtime["relations924"].duplicate()
	demon.hp = 0
	s._consume_native_death(demon,hero)
	var drops := s.items.all_instances().filter(func(item): return item.definition_id == 4943)
	if not expect(s.error.is_empty() and drops.size() == 1 and drops[0].cell == Vector2i(4672,5988) \
			and cast.quest_targets[36].get("handle") == "res:17823",
			"the third Sakkara drops his own glyph at his original body: " + s.error): return
	var item_id: int = drops[0].instance_id
	var pending := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(pending, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == pending,
			"cold load preserves the third glyph without replaying the death: " + reason): return
	reason = s.pickup_item(item_id)
	hero = s.registry.get_actor(s.player_id)
	var fingoniel := s.registry.get_actor(int(cast.entry("res:17812").get("actor_id",0)))
	if not expect(reason.is_empty() and cast.is_done(36) and cast.is_running(37) and s.items.instance(item_id) == null \
			and Movement.native_cell(hero.native_movement.world_position) == Vector2i(6244,158) \
			and hero.native_runtime["relations924"] == party and s._native_alive(fingoniel) \
			and fingoniel.native_type == 250 and cast.quest_targets[37].get("handle") == "res:17812" \
			and s.native_callbacks.any(func(row): return row.get("actor_id") == fingoniel.id and row.get("procedure") == "od_fisban"),
			"taking the glyph carries the same party to the authored Fingoniel encounter: " + reason): return
	var arrived := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(arrived, "", true, true)))
	expect(reason.is_empty() and s.snapshot() == arrived and not s.pickup_item(item_id).is_empty(),
		"cold load retains the gate placement and does not repeat Take: " + reason)


func _vernon_volcano_route(s: GameSession) -> bool:
	return s.quest_log.quest_targets.get(34, {}).get("cell") == Vector2i(2589,4883) \
		and s.native_source_context.get("runtime_base_triggers", []).filter(func(row): \
			return str(row.get("name","")).nocasecmp_to("trg_hq_34a") == 0).size() == 1


func _check_prutuk_door_two(s: GameSession) -> void:
	var dlg := s.dialogue_runtime
	var cast := s.quest_log
	var record: Dictionary = dlg.vm.decode(dlg.code, 73138, 21)[0]
	var before := s.snapshot()
	var wrong := record.duplicate(true)
	wrong["args"][0][1] = "PRUTUK_DOOR_1"
	dlg.current_quest = 26
	var refused := not cast.set_prutuk_door(wrong, true)
	dlg.current_quest = -1
	if not expect(refused and s.snapshot() == before,
			"the Chapter Two door operand cannot reopen Prutuk's first door"): return
	dlg.current_quest = 26
	var deferred := cast.set_prutuk_door(record, true)
	dlg.current_quest = -1
	if not expect(deferred and s.underworld_door("94").is_empty(),
			"the original Chapter Two closure can defer the absent second door"): return
	var pending := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(pending, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == pending,
			"cold load preserves the off-sector door request: " + reason): return
	dlg = s.dialogue_runtime
	var entered := s.enter_sector(Vector2i(18, 11), dlg.table, dlg.code)
	var door := s.underworld_door("94")
	var store := s.sim.interior.triggers
	if not expect(entered.ok and not door.is_empty() and (store.state(door["trigger_id"]) & 0x8001) == 1
			and door["cell"] == Vector2i(1200, 712),
			"the original door birth consumes its deferred opening: " + str(entered.get("error"))): return
	for y in range(713, 717):
		if not expect(store.script_trigger_at(Vector2i(1200, y), 0) == door["trigger_id"],
				"the four original threshold cells belong to door 94"): return
	var opened := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(opened, "", true, true)))
	expect(reason.is_empty() and s.snapshot() == opened and s.underworld_door("94") == door,
			"cold load retains the same opened second door without another birth: " + reason)


func _check_tuktuk_exit(s: GameSession) -> bool:
	var arrival := s.snapshot()
	var reason := s.restore(JSON.parse_string(JSON.stringify(arrival, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == arrival, "cold load retains the actual Tuktuk trap landing: " + reason): return false
	reason = s.materialize_source_actors(9)
	if not expect(reason.is_empty(), "ordinary cast materialization admits the trap's source actors: " + reason): return false
	var cast := s.quest_log
	var tuktuk_id := int(cast.entry("res:17808").get("actor_id",0))
	var living := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(living, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == living,
			"cold load preserves the living Tuktuk and his pending death callback: " + reason): return false
	var tuktuk := s.registry.get_actor(tuktuk_id)
	if not expect(tuktuk != null and tuktuk.native_type == 363 and tuktuk.hp > 0,
			"the original Quest 24 owner is alive after either trap arrival"): return false
	if not expect(s.native_callbacks.any(func(row):
			return row["actor_id"]==tuktuk_id and row["procedure"]=="eq_24" and row["source_offset"]==69361),
			"ordinary cast materialization attaches Tuktuk's installed death callback"): return false
	var hero := s.registry.get_actor(s.player_id)
	tuktuk.hp = 0
	s._consume_native_death(tuktuk,hero)
	if not expect(s.error.is_empty() and cast.is_done(24) and cast.is_running(25),
			"Tuktuk's original death advances from Quest 24 into the next setup: " + s.error): return false
	var effects: Dictionary = s.native_source_context.get("script_ritual_barriers",{})
	var gate: Dictionary = effects.get("res:17803", {})
	if not expect(gate.get("raw") == Movement.cell_center(Vector2i(288,1307))
			and not effects.keys().any(func(handle): return str(handle).begins_with("tp_hq_24"))
			and not s.native_source_context.get("runtime_base_triggers",[]).any(func(row):
				return str(row["name"]).begins_with("trg_nuknukwald_")) \
			and cast.quest_targets[25].get("handle") == "res:17809",
			"Quest 25 opens Ceriri's portal and removes the spent trap rectangles and barriers"): return false
	var saved := s.snapshot()
	var wrong_gate := saved.duplicate(true)
	var forged_world: Dictionary = ActorState.decode_source_data(wrong_gate["native_world"])
	forged_world["context"]["script_ritual_barriers"]["res:17803"]["raw"] = Movement.cell_center(Vector2i(1170, 4231))
	wrong_gate["native_world"] = var_to_bytes(forged_world).hex_encode()
	reason = s.restore(wrong_gate)
	if not expect(not reason.is_empty() and s.snapshot() == saved,
			"a Quest 25 save cannot replace Ceriri's portal with the old mine location"): return false
	reason = s.restore(JSON.parse_string(JSON.stringify(saved, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == saved,
			"cold load retains Ceriri's objective and original portal: " + reason): return false
	s._consume_native_death(s.registry.get_actor(tuktuk_id),s.registry.get_actor(s.player_id))
	return expect(s.snapshot() == saved,"repeating the old death cannot recreate the gate or replay Quest 25")

func _check_prutuk_idle(s: GameSession, guard_id: int) -> bool:
	var before := s.snapshot()
	var guard := s.registry.get_actor(guard_id)
	var hero := s.registry.get_actor(s.player_id)
	var raw := guard.native_movement.world_position
	hero.native_movement.bind_native_position(raw + Vector2i(240, 0), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = guard.support_ref
	hero.support_layer = guard.support_layer
	s._stamp_native_cell(hero)
	if not expect(not s._source_group_confidence(guard, hero), "the authored guard loses confidence against the exported hero"): return false
	guard.native_movement.substate254 = 1
	s.ambient.rng_state = 16
	var reason := s._tick_source_group_primary(guard)
	var idle_walk := s.source_commands.filter(func(task): return task["handle"] == guard.native_runtime["handle"])
	if not expect(reason.is_empty() and idle_walk.size() == 1 and idle_walk[0]["raw"] == raw + Vector2i(-90, 34)
			and s.ambient.rng_state == 1616440704 and guard.native_target_id != hero.id,
			"the low-confidence guard issues its native short walk, not an attack or an error: %s (%d, %d)" \
				% [reason, guard.native_movement.state252, s.ambient.rng_state]): return false
	var walking := s.snapshot()
	reason = s.restore(JSON.parse_string(JSON.stringify(walking, "", true, true)))
	if not expect(reason.is_empty() and s.snapshot() == walking, "cold load retains the pending guard walk: " + reason): return false
	reason = s.restore(JSON.parse_string(JSON.stringify(before, "", true, true)))
	if not expect(reason.is_empty(), "restore the original guard before testing its rest task: " + reason): return false
	guard = s.registry.get_actor(guard_id)
	hero = s.registry.get_actor(s.player_id)
	hero.native_movement.bind_native_position(raw + Vector2i(240, 0), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	guard.native_movement.substate254 = 1
	s.ambient.rng_state = 19
	var control := guard.native_motion.active_identity
	reason = s._tick_source_group_primary(guard)
	if not expect(reason.is_empty() and guard.native_runtime["state338"] == 101
			and guard.native_motion.active_identity == control and s.ambient.rng_state == 1534060326,
			"the absent guard rest animation preserves its control but retains the native secondary task: " + reason): return false
	s._tick_source_group_primary(guard)
	s._tick_source_group_primary(guard)
	if not expect(guard.native_runtime["state338"] == 0 and guard.native_motion.active_identity == control,
			"the original missing rest slot releases back to ordinary idle"): return false
	return expect(s.restore(JSON.parse_string(JSON.stringify(before, "", true, true))).is_empty(),
			"restore the ordinary guard after testing the idle dispatch")


func _check_prutuk_sight(s: GameSession, guards: Array[int]) -> bool:
	var before := s.snapshot()
	var hero := s.registry.get_actor(s.player_id)
	var lead := s.registry.get_actor(guards[0])
	var cell := Movement.native_cell(lead.native_movement.world_position)
	var approach := Vector2i.ZERO
	for direction in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
		var at: Vector2i = cell + direction * 3
		if not s.sim.walk.is_open_at_support(at.x,at.y,lead.support_ref,lead.support_layer): continue
		hero.native_movement.bind_native_position(Movement.cell_center(at),hero.facing)
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		hero.support_ref = lead.support_ref
		hero.support_layer = lead.support_layer
		if s._native_los(lead,hero).get("los",false):
			approach = direction
			break
	if not expect(approach != Vector2i.ZERO,"mounted sight control has an authored clear approach"): return false
	lead.facing = -Vector2(approach)
	if not expect(s._tick_authored_sight(lead,hero).is_empty() and lead.native_target_id != hero.id,
			"a hero behind the guard does not issue the group attack"): return false
	lead.facing = Vector2(approach)
	var reason := s._tick_authored_sight(lead,hero)
	if not expect(reason.is_empty() and guards.all(func(id): return s.registry.get_actor(id).native_target_id == hero.id),
			"first valid sight orders both live guards to attack the hero: " + reason): return false
	return expect(s.restore(JSON.parse_string(JSON.stringify(before))).is_empty(),
		"restore the mounted pre-sight state for the isolated death check")
