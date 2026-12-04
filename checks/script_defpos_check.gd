extends "res://checks/check.gd"

const Fixture := preload("res://checks/native_item_fixture.gd")
const Dialogue := preload("res://world/dialogue.gd")
const POINT := "pos_adeliger1703"
const BIRTH := "res:17219"

func _init() -> void:
	super()
	_run()
	finish()


func _run() -> void:
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()): return
	var session := GameSession.new_game(install, Vector2(3083.5, 2140.5))
	var dir := install.path_join("bin/type_npc_seraphim")
	var dialogue := Dialogue.new(dir, session.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	var cast := session.quest_log
	cast.bind_runtime(session)
	session.dialogue_runtime = dialogue
	if not expect(Fixture.bind(session).is_empty() and dialogue.bootstrap(Sacred.Startcode.new(dir)), "owned source and world load"): return
	var code := dialogue.code
	var point := dialogue.vm.decode(code, 463476, 32)
	var birth := dialogue.vm.decode(code, 463585, 49)
	if not expect(point.size() == 1 and point[0]["args"] == [[1, POINT], [11, 3083], [11, 2140]]
			and birth.size() == 1 and birth[0]["args"][0] == [1, BIRTH], "Region17 source identity"): return
	var malformed := code.slice(463476, 463508)
	malformed.encode_u32(malformed.size() - 4, 6400)
	var invalid := dialogue.vm.decode(malformed, 0, malformed.size())
	var before := session.snapshot()
	cast.source_live_births = true
	if not expect(not dialogue.vm.prepare_records(point + birth + invalid, cast)["ok"]
			and session.snapshot() == before and cast.entry(BIRTH).is_empty(), "a later malformed position refuses the entire hook"): return
	var ready := dialogue.vm.prepare_records(point + birth, cast)
	if not expect(ready["ok"] and session.snapshot() == before, "preflight resolves the newly defined point without writing live state: " + cast.fill_error): return
	if not expect(dialogue.vm.run_prepared(ready["records"], cast), "commit the real DefPos and its named CreateNPC: " + cast.fill_error): return
	cast.source_live_births = false
	var actor := session.registry.get_actor(int(cast.entry(BIRTH)["actor_id"]))
	if not expect(actor != null and actor.native_type == 667 and Movement.native_cell(actor.native_movement.world_position) == Vector2i(3083, 2140),
			"the authored actor is born at the resolved point, not at the hero's fallback"): return
	var replacement := code.slice(463476, 463508)
	replacement[5] = 80 # The same point with a capital initial P.
	replacement.encode_u32(replacement.size() - 4, 2141)
	if not expect(dialogue.vm.run(replacement, 0, replacement.size(), cast) and cast.script_position(POINT) == Vector2i(3083, 2141),
			"replacement is case-insensitive without relocating the existing actor"): return
	var saved := session.snapshot()
	if not expect(not saved.is_empty(), session.error): return
	var rejected := saved.duplicate(true)
	var native: Dictionary = ActorState.decode_source_data(rejected["native_world"])
	native["context"][QuestCast.DEFINED_POSITIONS][POINT] = Vector2i(6400, 2141)
	rejected["native_world"] = var_to_bytes(native).hex_encode()
	expect(session.restore(rejected).contains("script positions") and session.snapshot() == saved,
		"invalid saved coordinates cannot replace the committed position table")
	expect(session.restore(before).is_empty() and cast.script_position(POINT) == Vector2i(-1, -1), "earlier save removes later script definitions")
	var error := session.restore(JSON.parse_string(JSON.stringify(saved)))
	expect(error.is_empty() and cast.script_position(POINT.to_upper()) == Vector2i(3083, 2141), "named position survives JSON save/load: " + error)
	_check_region_pool(session, dialogue)
	_check_quest_setup(session, dialogue)
	_check_authored_dual_wield(session, dialogue)
	_check_extended_positions(session, dialogue)
	_check_life_command(session, dialogue)
	_check_equip_command(session, dialogue)
	_check_equip_replacement(session, dialogue)
	_check_ground_quest_item(session, dialogue)
	_check_stable_relation(session, dialogue)
	_check_scripted_attributes(session, dialogue)
	_check_signed_position(session, dialogue)
	_check_literal_quest_item(session, dialogue)
	_check_unbound_rectangle(session, dialogue)
	_check_escort_pools(session, dialogue)
	_check_region_group_attack(session, dialogue)
	_check_region_duplicate_gear(session, dialogue)
	_check_region_group_name(session, dialogue)
	_check_region_population(session, dialogue)
	_check_deferred_region_door(session, dialogue)
	_check_region_whisky(session, dialogue)
	var berry := dialogue.vm.decode(code, 352315, 32)
	var bush := dialogue.vm.decode(code, 517407, 39)
	expect(berry[0]["args"] == [[4, Vector3i(2142, 2928, 0)], [29, 6029], [65, "take402"], [102, 0]]
		and bush[0]["args"] == [[4, "pos_busch2301"], [29, 17264], [65, "take2301"], [102, 0]],
		"both original hotspot descriptors retain their single-use marker")
	var herbal_point := dialogue.vm.decode(code, 351505, 30)
	var needle := dialogue.vm.decode(code, 349570, 25)
	var prior := session.snapshot()
	var wrong_needle := needle.duplicate(true)
	wrong_needle[0]["args"][0][1] = "no_such_herb_point"
	expect(not dialogue.vm.prepare_records(herbal_point + wrong_needle, cast)["ok"] and session.snapshot() == prior,
		"a missing compass label cannot partially write its hook")
	var compass := dialogue.vm.prepare_records(herbal_point + needle, cast)
	expect(compass["ok"] and dialogue.vm.run_prepared(compass["records"], cast)
		and cast.quest_targets.get(402, {}).get("cell") == Vector2i(2142, 2928),
		"the original quest402 compass points at its previously authored named herb position")
	var inventory := session.items.snapshot()
	var number := session.native_next_reference
	if not expect(dialogue.vm.run(code, 349261, 35, cast), "the installed Region4 berry grant admits CPOS:HERO"): return
	var hero := session.registry.get_actor(session.player_id)
	expect(hero.native_runtime.get("main_quest_items", {}).get(6029) == 6029
		and session.items.snapshot() == inventory and session.native_next_reference == number,
		"the original immediate grant adds the berry directly to the quest ledger without a ground birth")
	_check_self_bound_quest_pickup(session, dialogue)


func _check_self_bound_quest_pickup(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var code := dialogue.code
	var hero := session.registry.get_actor(session.player_id)
	var site := Vector2i(-1, -1)
	for dx in [0, -1, 1]:
		var candidate := Vector2i(4238 + dx, 2245)
		if session.sim.walk.is_open_at_support(candidate.x, candidate.y, 0, 0):
			site = candidate
			break
	if not expect(site.x >= 0, "the authored bush has a legal ground approach"): return
	var raw := Movement.cell_center(site) + Vector2i(4, 5)
	hero.native_movement.bind_native_position(raw, Vector2.RIGHT)
	hero.cell = Movement.world_to_cell(raw)
	hero.support_ref = 0
	hero.support_layer = 0
	session._stamp_native_cell(hero)
	cast.source_live_births = true
	if not expect(dialogue.vm.run(code, 517289, 157, cast), "mount the authored Region23 quest giver and single-use bush"): return
	cast.source_live_births = false
	if not expect(dialogue.start_quest(2301), "the installed quest2301 can start: " + dialogue.last_error): return
	var bush := session.script_hotspot_at(Vector2i(4238, 2244), 0)
	if not expect(bush.get("caption") == 17264, "the original bush is a cursor interaction, not a spawned item"): return
	var take: Dictionary = dialogue.table.procedure("take2301")
	var before := session.snapshot()
	dialogue.last_error = ""
	if not expect(dialogue._prepare_procedure(take)["ok"] and session.snapshot() == before
			and session.request_open_container(bush).is_empty(), "the active bush prepares its real callback: " + dialogue.last_error): return
	session._complete_container_open()
	var item: ItemInstances.Instance
	for candidate: ItemInstances.Instance in session.items.all_instances():
		if candidate.definition_id == 6082: item = candidate
	if not expect(session.script_hotspot_at(Vector2i(4238, 2244), 0).is_empty()
			and not session.request_open_container(bush).is_empty(), "arrival consumes the single-use interaction"): return
	if not expect(item != null and item.location == ItemInstances.Location.GROUND and item.cell == site \
			and item.native_state["ground"]["position"] == Vector3i(raw.x, raw.y, 0)
			and not hero.native_runtime.get("main_quest_items", {}).has(6082),
			"the quest item remains at the hero's raw position until the actual pickup"): return
	var id := item.instance_id
	var placed := session.snapshot()
	var load_error := session.restore(JSON.parse_string(JSON.stringify(placed)))
	if not expect(load_error.is_empty() and session.snapshot() == placed,
			"cold restore does not replay the self-bound grant: " + load_error): return
	var error := session.pickup_item(id)
	hero = session.registry.get_actor(session.player_id)
	expect(error.is_empty() and session.items.instance(id) == null \
		and hero.native_runtime.get("main_quest_items", {}).get(6082) == 6082 \
		and str(cast.lines[-1]["key"]).nocasecmp_to("res:R23NQ01_Log_Qziel01") == 0,
		"pickup runs the original completion branch and never recreates the item: " + error)


func _check_region_whisky(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var code := dialogue.code
	cast.source_live_births = true
	var before := session.snapshot()
	var records := dialogue.vm.decode(code, 512646, 198)
	var altered := records.duplicate(true)
	altered[1]["args"][1][1] += Vector3i(1, 0, 0)
	if not expect(not dialogue.vm.prepare_records(altered, cast)["ok"] and session.snapshot() == before,
			"forged Region22 bottle coordinates refuse before publishing any of the six"): return
	var ready := dialogue.vm.prepare_records(records, cast)
	if not expect(ready["ok"] and dialogue.vm.run_prepared(ready["records"], cast),
			"the six original Region22 bottles join the normal ground pickup owner"): return
	cast.source_live_births = false
	var bottles: Array[ItemInstances.Instance] = []
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.definition_id == 6081: bottles.append(item)
	if not expect(bottles.size() == 6, "all six authored bottles are separately collectible"): return
	cast.set_script_var("2203b", 1 << 3)
	cast.set_script_var("2303a", 0)
	for i in bottles.size():
		var item := bottles[i]
		var hero := session.registry.get_actor(session.player_id)
		hero.native_movement.bind_native_position(Movement.cell_center(item.cell), Vector2.RIGHT)
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		hero.support_ref = int(item.native_state["ground"]["support"])
		hero.support_layer = int(item.native_state["ground"]["layer"])
		session._stamp_native_cell(hero)
		var error := session.pickup_item(item.instance_id)
		if not expect(error.is_empty() and session.items.instance(item.instance_id) == null
				and cast.named_variable("2303a")["value"] == i + 1, "collect original bottle %d exactly once: %s" % [i + 1, error]): return
		expect((int(cast.named_variable("2203").get("value", 0)) & 8) == (8 if i == 5 else 0),
			"the completion bit does not appear before the sixth pickup")
	var saved := session.snapshot()
	expect(cast.lines[-1]["key"].nocasecmp_to("res:R22NQ03_Log_Qziel03") == 0
		and session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty() and session.snapshot() == saved,
		"the sixth pickup's real journal entry and collected state survive reload")


func _check_deferred_region_door(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var before := session.snapshot()
	var code := dialogue.code
	var lock := dialogue.vm.decode(code, 512446, 19)
	var wrong := lock.duplicate(true)
	wrong[0]["args"][0][1] = "R22_NQ2_Tür2"
	if not expect(not dialogue.vm.prepare_records(wrong, cast)["ok"] and session.snapshot() == before,
			"a different absent door cannot reserve deferred state"): return
	if not expect(dialogue.vm.run(code, 512446, 19, cast),
			"the installed lock command can precede the original door birth"): return
	var pending: Dictionary = session.native_source_context.get("region22_door_state", {})
	if not expect(pending == {"lock": true} and session.native_next_reference == int(ActorState.decode_source_data(before["native_world"])["next_reference"]),
			"the absent door retains the authored lock without allocating an object"): return
	var staged := session.snapshot()
	if not expect(session.restore(JSON.parse_string(JSON.stringify(staged))).is_empty() and session.snapshot() == staged,
			"deferred lock remains pending across save/load"): return
	cast.source_sector = Vector2i(65, 33)
	cast.source_live_births = true
	var birth := dialogue.vm.decode(code, 2589796, 34) + dialogue.vm.decode(code, 2590883, 54)
	var admitted := dialogue.vm.prepare_records(birth, cast)
	if not expect(admitted["ok"] and dialogue.vm.run_prepared(admitted["records"], cast),
			"the actual sector constructor consumes the pending lock: " + str(admitted.get("error", ""))): return
	cast.source_live_births = false
	var door := session.sim.interior.triggers
	var id: int = door.script_trigger_names()["860"]
	var reference: int = door.record(id)["ref"]
	if not expect(reference > 16 and door.state(id) == 0x8000 \
			and not session.native_source_context.has("region22_door_state"),
			"the lock is on the live door rather than a placeholder trigger"): return
	if not expect(dialogue.vm.run(code, 508861, 19, cast) and door.state(id) == 0 and door.record(id)["ref"] == reference,
			"the actual Take callback's lock selector unlocks the same door"): return
	var saved := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty() and session.snapshot() == saved,
		"the live unlocked door reference and its threshold survive save/load")


func _check_region_population(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var code := dialogue.code
	session.sim.interior._items = session._native_items
	session.sim.interior._creatures = session._native_creatures
	cast.source_live_births = true
	cast.source_sector = Vector2i(8, 93)
	session.ambient.clock_ms = 2000000
	session.ambient.detail_level = 2
	session.ambient.rng_state = 1
	cast.ambient_placed.clear()
	var before := session.snapshot()
	var admitted := dialogue.vm.prepare(code, 487768, 93, cast)
	if not expect(admitted["ok"] and session.snapshot() == before and dialogue.vm.run_prepared(admitted["records"], cast),
			"Region20 executes the authored rectangular population, not the entry sector: " + str(admitted.get("error", "")) + " " + cast.fill_error): return
	cast.source_live_births = false
	var rectangle := Rect2i(4869, 1441, 89, 62)
	if not expect(not cast.ambient_placed.is_empty(), "the source rectangle produces its wildlife"): return
	for placed: Dictionary in cast.ambient_placed:
		expect(rectangle.has_point(placed["cell"]) and placed["creature"] in [32, 48, 33],
			"only the original sites and wildlife are used")
	var saved := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty() and session.snapshot() == saved,
		"rectangular population and cache state survive save/load")


func _check_region_group_name(session: GameSession, dialogue: Dialogue) -> void:
	# This fixture runs after the separate smith check, which has already used
	# the same source position. Use an independent mounted session for the camp.
	var fixture := GameSession.new_game(session.install, Vector2(3236.5, 2511.5))
	var owner := fixture.quest_log
	owner.bind_runtime(fixture)
	var dir := fixture.install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(dir, owner, dialogue.resources)
	fixture.dialogue_runtime = runtime
	fixture._source_bootstrap = Sacred.Startcode.new(dir)
	if not expect(Fixture.bind(fixture).is_empty() and runtime.bootstrap(fixture._source_bootstrap)
			and fixture._bind_source_adapters(true).is_empty(), "mount the independent Region21 source fixture"): return
	var records := runtime.vm.decode(runtime.code, 503261, 1032) \
		+ runtime.vm.decode(runtime.code, 504323, 80) + runtime.vm.decode(runtime.code, 504423, 72)
	owner.source_live_births = true
	var before := fixture.snapshot()
	var bad := records.duplicate(true)
	for record: Dictionary in bad:
		if record["offset"] == 504273: record["args"][1][1] = "res:17699"
	if not expect(not runtime.vm.prepare_records(bad, owner)["ok"] and fixture.snapshot() == before,
			"a different group-name operand cannot publish any group births"): return
	var ready := runtime.vm.prepare_records(records, owner)
	if not expect(ready["ok"] and runtime.vm.run_prepared(ready["records"], owner),
			"the original group name reaches the already constructed goblins: " + str(ready.get("error", "")) + " " + owner.fill_error): return
	owner.source_live_births = false
	var named := 0
	for ref: int in fixture.native_source_context["groups29968"][5003]:
		var actor := fixture._actor_by_source_reference(ref)
		if actor.native_runtime["source_offset"] < 504273:
			expect(actor.native_runtime.get("script_name_resource") == 17784 and fixture.actor_label(actor) == "Goblin",
				"the command renames earlier default-named group members")
			named += 1
		else:
			expect(not actor.native_runtime.has("script_name_resource"), "later named arrivals keep their original name")
	expect(named == 13, "all original goblin members preceding the command were renamed")
	var saved := fixture.snapshot()
	expect(fixture.restore(JSON.parse_string(JSON.stringify(saved))).is_empty() and fixture.snapshot() == saved,
		"group names survive reload without replaying the command")


func _check_region_duplicate_gear(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var records := dialogue.vm.decode(dialogue.code, 503598, 37) + dialogue.vm.decode(dialogue.code, 504179, 53)
	var before := session.snapshot()
	cast.source_live_births = true
	var ready := dialogue.vm.prepare_records(records, cast)
	if not expect(ready["ok"] and session.snapshot() == before and dialogue.vm.run_prepared(ready["records"], cast),
			"the authored smith keeps its original gear list: " + str(ready.get("error", "")) + " " + cast.fill_error): return
	cast.source_live_births = false
	var smith: ActorState
	for id: int in session.registry.ids():
		var actor := session.registry.get_actor(id)
		if actor.native_runtime.get("source_offset") == 504179: smith = actor
	if not expect(smith != null, "the original goblin smith is present"): return
	var first: ItemInstances.Instance
	var unplaced: ItemInstances.Instance
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.definition_id != 3094: continue
		if item.owner_id == smith.id and item.slot == 1: first = item
		if item.owner_id == 0 and item.location == ItemInstances.Location.SOURCE_UNPLACED: unplaced = item
	if not expect(first != null and unplaced != null and unplaced.source_ref == first.source_ref + 1,
			"only the first item is worn; the second retains an unplaced source reference"): return
	var after := session.snapshot()
	expect(not session.pickup_item(unplaced.instance_id).is_empty() \
		and session.restore(JSON.parse_string(JSON.stringify(after))).is_empty() and session.snapshot() == after,
		"the unplaced object cannot be looted and survives save/load without replacing the worn object")


func _check_region_group_attack(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var records := dialogue.vm.decode(dialogue.code, 346176, 892)
	session.ambient.rng_state = 1
	var saved := session.snapshot()
	cast.source_live_births = true
	var births := dialogue.vm.prepare_records(records.slice(0, -2), cast)
	if not expect(births["ok"] and dialogue.vm.run_prepared(births["records"], cast), "stage the actual orcs and soldiers without their orders"): return
	var expected_rng: int = session.ambient.rng_state
	if not expect(session.restore(saved).is_empty(), "restore before repeating the births with orders"): return
	var invalid := records.duplicate(true)
	invalid[-1]["args"][1][1] = 6000
	if not expect(not dialogue.vm.prepare_records(invalid, cast)["ok"] and session.snapshot() == saved,
			"an unsupported group pair cannot commit births, targets or draws"): return
	var ready := dialogue.vm.prepare_records(records, cast)
	if not expect(ready["ok"] and session.snapshot() == saved and dialogue.vm.run_prepared(ready["records"], cast),
			"the original Region3 orcs target the soldiers as part of the same admitted batch: " + cast.fill_error): return
	cast.source_live_births = false
	var groups: Dictionary = session.native_source_context["groups29968"]
	for group in [6000, 6002]:
		var defenders: Array = groups[group + 1]
		expect(defenders.size() == 4 and groups[group].size() == 3, "each Region3 encounter has its original group sizes")
		for ref: int in groups[group]:
			var actor := session._actor_by_source_reference(ref)
			var target := session.registry.get_actor(actor.native_target_id)
			expected_rng = expected_rng * 16807 % 2147483647
			expect(actor.native_movement.state252 in [4, 8] and target != null \
				and target.native_reference == defenders[expected_rng % 4],
				"each scripted orc uses the next draw against the ordered defender list")
	expect(session.ambient.rng_state == expected_rng, "the two orders advance the shared stream by exactly six draws")
	var after := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(after))).is_empty() and session.snapshot() == after,
		"the original target assignments and RNG cursor survive a save round-trip")


func _check_unbound_rectangle(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var before := session.snapshot()
	var original := dialogue.vm.decode(dialogue.code, 502151, 52)
	var damaged := original.duplicate(true)
	damaged[0]["args"][1][1] += Vector3i(1, 0, 0)
	if not expect(not dialogue.vm.prepare_records(damaged, cast)["ok"] and session.snapshot() == before,
			"a different unbound rectangle refuses transactionally"): return
	if not expect(dialogue.vm.run(dialogue.code, 502151, 52, cast),
			"register the original Region21 rectangle without inventing a callback"): return
	var rectangles: Array = session.native_source_context["runtime_base_triggers"]
	expect(rectangles[-1]["cell"] == Vector2i(3556, 1997) and rectangles[-1]["end"] == Vector2i(3556, 2002),
		"the original stopper preserves its inclusive bounds")
	var saved := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty()
		and cast.enter_runtime_base_trigger(Vector2i(3556, 1998), 0, session.player_id).is_empty()
		and session.snapshot() == saved, "the rectangle survives reload and dispatches no missing procedure")


func _check_escort_pools(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var span: Dictionary = dialogue.table.procedure("InitRg01ZielEskortiereNPC")
	var before := session.snapshot()
	var rng: int = session.ambient.rng_state
	var records := dialogue.vm.decode(dialogue.code, span["offset"], span["length"])
	var invalid := records.duplicate(true)
	invalid[-1]["args"][-1][1] = -1
	if not expect(not dialogue.vm.prepare_records(invalid, cast)["ok"] and session.snapshot() == before,
			"malformed escort coordinates refuse the whole clear-and-add batch"): return
	if not expect(dialogue.vm.run(dialogue.code, span["offset"], span["length"], cast), "run the actual escort initializer"): return
	var pools: Dictionary = session.native_source_context[QuestCast.REGION_POOLS]
	expect(pools.size() == 4 and pools["pool_rg1_eskorte4"] == [PackedInt32Array([3424, 2570, 3438, 2593, 3433, 2580])]
		and session.ambient.rng_state == rng,
		"keep ordered rectangle and destination operands without a selection draw")
	var saved := session.snapshot()
	expect(dialogue.vm.run(dialogue.code, span["offset"], span["length"], cast) and session.snapshot() == saved
		and session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty() and session.snapshot() == saved,
		"escort pool reset is repeatable and the mounted save round-trips exactly")
	var damaged := saved.duplicate(true)
	var native: Dictionary = ActorState.decode_source_data(damaged["native_world"])
	native["context"][QuestCast.REGION_POOLS]["pool_rg1_eskorte4"][0][5] = 6400
	damaged["native_world"] = var_to_bytes(native).hex_encode()
	expect(session.restore(damaged).contains("script region pools") and session.snapshot() == saved,
		"invalid saved escort destination cannot replace the admitted pool")


func _check_literal_quest_item(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var region := Sacred.SectorScheduler.transition_records(dialogue.table, dialogue.code, "Region111Init", dialogue.vm)
	var before := session.snapshot()
	cast.source_live_births = true
	var ready := dialogue.vm.prepare_records(region["records"], cast, PackedInt32Array(), dialogue._resolve_named_call)
	if not expect(ready["ok"] and session.snapshot() == before and dialogue.vm.run_prepared(ready["records"], cast),
			"actual Region111 Init admits the literal CreateObj atomically: " + cast.fill_error): return
	cast.source_live_births = false
	var ground: ItemInstances.Instance
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.definition_id == 6052 and item.location == ItemInstances.Location.GROUND: ground = item
	if not expect(ground != null and ground.cell == Vector2i(4331, 360) and not cast.is_running(1113),
			"the literal quest object waits at the authored location without taking it"): return
	var id := ground.instance_id
	var saved := session.snapshot()
	if not expect(session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty() and session.snapshot() == saved,
			"the literal quest item survives reload without running its Take callback"): return
	ground = session.items.instance(id)
	var hero := session.registry.get_actor(session.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(ground.cell), Vector2.RIGHT)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = int(ground.native_state["ground"]["support"])
	hero.support_layer = int(ground.native_state["ground"]["layer"])
	session._stamp_native_cell(hero)
	var error := session.pickup_item(id)
	expect(error.is_empty() and session.items.instance(id) == null and cast.is_running(1113) \
		and cast.lines[-1]["key"] == "Res:R11BNQ03_Log_Qziel01" and hero.native_runtime.get("main_quest_items", {}).has(6052),
		"the literal pickup executes win1113, not the named herb callback: " + error)


func _check_signed_position(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var name := "pos_teleport15031"
	var code := dialogue.code
	if not expect(dialogue.vm.run(code, 450073, 33, cast)
			and cast.script_defined_position(name) == Vector2i(-2584, -2602)
			and cast.script_position(name) == QuestCast.NO_CELL,
			"the authored signed point is retained without admitting it as an ordinary map cell"): return
	var saved := session.snapshot()
	var birth := dialogue.vm.decode(code, 382863, 57)
	birth[0]["args"][2][1] = name
	cast.source_live_births = true
	expect(not dialogue.vm.prepare_records(birth, cast)["ok"] and session.snapshot() == saved,
		"attempting ordinary creature placement at the signed point cannot fall back to the hero")
	cast.source_live_births = false
	expect(session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty()
		and cast.script_defined_position(name) == Vector2i(-2584, -2602), "the encoded operand survives reload")


func _check_scripted_attributes(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var code := dialogue.code
	var region24 := dialogue.vm.decode(code, 526693, 30) + dialogue.vm.decode(code, 526969, 86)
	var region25 := dialogue.vm.decode(code, 535195, 31) + dialogue.vm.decode(code, 535351, 90)
	if not expect(region24.size() == 3 and region25.size() == 3 and region25[-1]["args"][2] == [11, 200],
			"the original two opcode103 operands and their births decode"): return
	var baseline := session.snapshot()
	cast.source_live_births = true
	var invalid := region24.duplicate(true)
	invalid[-1]["args"][1][1] = 6
	expect(not dialogue.vm.prepare_records(invalid, cast)["ok"] and session.snapshot() == baseline,
		"an unsupported attribute selector refuses before the authored birth")
	var ready := dialogue.vm.prepare_records(region24 + region25, cast)
	if not expect(ready["ok"] and session.snapshot() == baseline and dialogue.vm.run_prepared(ready["records"], cast),
			"the actual authored overrides publish with both births: " + cast.fill_error): return
	cast.source_live_births = false
	for handle: String in ["res:17277", "res:17302"]:
		var actor := session.registry.get_actor(int(cast.entry(handle)["actor_id"]))
		expect(actor != null and actor.native_runtime["script_physical_regeneration"] == 100 \
			and actor.native_profile["attributes"][3] >= 100 and actor.hp == actor.hp_max,
			"the authored base regeneration is clamped and the full-life profile rebuilt for " + handle)
	var saved := session.snapshot()
	var error := session.restore(JSON.parse_string(JSON.stringify(saved)))
	expect(error.is_empty() and session.snapshot() == saved, "profile overrides survive restore: " + error)


func _check_stable_relation(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	# Undo the separate Region6 knight fixture before admitting both originals.
	var fresh := GameSession.new_game(session.install, Vector2(1554.5, 3322.5))
	var dir := session.install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(dir, fresh.quest_log, dialogue.resources)
	fresh.dialogue_runtime = runtime
	fresh._source_bootstrap = Sacred.Startcode.new(dir)
	cast = fresh.quest_log
	cast.bind_runtime(fresh)
	if not expect(Fixture.bind(fresh).is_empty() and runtime.bootstrap(fresh._source_bootstrap)
			and fresh._bind_source_adapters(true).is_empty(), "mount isolated Region6 state"): return
	var code := runtime.code
	var records := runtime.vm.decode(code, 368410, 57) + runtime.vm.decode(code, 368898, 180)
	if not expect(records.size() == 7, "decode the two actual Region6 births and their NPCstate"): return
	cast.source_live_births = true
	var before := fresh.snapshot()
	var duplicate := records + [records[-1].duplicate(true)]
	if not expect(not runtime.vm.prepare_records(duplicate, cast)["ok"] and fresh.snapshot() == before,
			"a repeated stable registration refuses before publishing births"): return
	var ready := runtime.vm.prepare_records(records, cast)
	if not expect(ready["ok"] and fresh.snapshot() == before and runtime.vm.run_prepared(ready["records"], cast),
			"the original stable NPCstate reads both staged births: " + cast.fill_error): return
	cast.source_live_births = false
	var horse := fresh.registry.get_actor(int(cast.entry("res:17452")["actor_id"]))
	var knight := fresh.registry.get_actor(int(cast.entry("res:17136")["actor_id"]))
	var stable: Dictionary = fresh.native_source_context[GameSession.SCRIPT_STABLE]
	expect(horse != null and knight != null and horse.native_runtime["level"] == 1 and horse.native_motion == null
		and horse.native_runtime["horse_relation1384"] == knight.native_reference
		and knight.native_runtime["horse_relation1384"] == horse.native_reference
		and stable["horse"] == horse.native_reference and stable["holding_ms"] == 160000,
		"the parked horse has a stable row and reciprocal references without gaining active ridden control")
	var saved := fresh.snapshot()
	var error := fresh.restore(JSON.parse_string(JSON.stringify(saved)))
	expect(error.is_empty() and fresh.snapshot() == saved, "the original stable registration restores: " + error)


func _check_ground_quest_item(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var code := dialogue.code
	var records := dialogue.vm.decode(code, 382760, 30) + dialogue.vm.decode(code, 382920, 54)
	var initial := session.snapshot()
	cast.source_live_births = true
	var broken := records.duplicate(true)
	broken[1]["args"][-1][1] = "missing_herb_callback"
	if not expect(not dialogue.vm.prepare_records(broken, cast)["ok"] and session.snapshot() == initial,
			"a missing Take callback cannot publish a ground item"): return
	var ready := dialogue.vm.prepare_records(records, cast)
	if not expect(ready["ok"] and session.snapshot() == initial and dialogue.vm.run_prepared(ready["records"], cast),
			"the original Region8 herb record creates a ground item: " + cast.fill_error): return
	cast.source_live_births = false
	var herb: ItemInstances.Instance
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.definition_id == 6037 and item.location == ItemInstances.Location.GROUND: herb = item
	if not expect(herb != null and herb.cell == Vector2i(1391, 2649) and not cast.is_running(802),
			"the herb has the named outdoor position and does not run its callback at birth"): return
	var id := herb.instance_id
	var saved := session.snapshot()
	if not expect(session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty() and session.snapshot() == saved,
			"ground herb survives save/load without replaying its Take"): return
	var hero := session.registry.get_actor(session.player_id)
	herb = session.items.instance(id)
	hero.native_movement.bind_native_position(Movement.cell_center(herb.cell), Vector2.RIGHT)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = int(herb.native_state["ground"]["support"])
	hero.support_layer = int(herb.native_state["ground"]["layer"])
	session._stamp_native_cell(hero)
	# The accepted quest branch skips StartQuest802 and appends its actual journal line.
	cast.set_script_var("802a", 2)
	var lines := cast.lines.size()
	var error := session.pickup_item(id)
	if not expect(error.is_empty() and session.items.instance(id) == null and cast.lines.size() == lines + 1 \
			and cast.lines[-1]["key"] == "Res:R08NQ02_LOG_QZIEL04" and hero.native_runtime["main_quest_items"].has(6037),
			"picking up the herb calls the original script before granting the quest item: " + error): return
	var after := session.snapshot()
	expect(not session.pickup_item(id).is_empty() and session.snapshot() == after \
		and session.restore(JSON.parse_string(JSON.stringify(after))).is_empty() and session.snapshot() == after,
		"neither a second pickup nor reload replays the callback")
	if not expect(session.restore(initial).is_empty(), "restore before the real Region8Init"): return
	cast.source_live_births = true
	var region := Sacred.SectorScheduler.transition_records(dialogue.table, code, "Region8Init", dialogue.vm)
	var births := dialogue.vm.prepare_records(region["records"], cast, PackedInt32Array(), dialogue._resolve_named_call)
	if not expect(births["ok"] and dialogue.vm.run_prepared(births["records"], cast), "both real Region8Init vectors commit: " + cast.fill_error): return
	cast.source_live_births = false
	hero = session.registry.get_actor(session.player_id)
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.definition_id != 6037 or item.location != ItemInstances.Location.GROUND: continue
		hero.native_movement.bind_native_position(Movement.cell_center(item.cell), Vector2.RIGHT)
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		hero.support_ref = int(item.native_state["ground"]["support"])
		hero.support_layer = int(item.native_state["ground"]["layer"])
		session._stamp_native_cell(hero)
		error = session.pickup_item(item.instance_id)
		var recipient := session.registry.get_actor(int(cast.entry("Res:17148")["actor_id"]))
		expect(error.is_empty() and cast.is_running(802) and recipient.hp == 0 and not recipient.native_death_consumed
			and session.items.instance(item.instance_id) == null and hero.native_runtime.get("main_quest_items", {}).has(6037),
			"taking the herb before acceptance starts quest802 and sets only the named ranger's current life: " + error)
		after = session.snapshot()
		var restored := session.restore(JSON.parse_string(JSON.stringify(after)))
		expect(restored.is_empty() and session.snapshot() == after, "the full callback and ranger state survive reload: " + restored)
		return
	expect(false, "the actual region hook did not publish its authored herb")


func _check_extended_positions(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var literal := dialogue.vm.decode(dialogue.code, 368373, 37)
	var layered_birth := dialogue.vm.decode(dialogue.code, 368664, 50)
	var radius := dialogue.vm.decode(dialogue.code, 337562, 33)
	var radius_birth := dialogue.vm.decode(dialogue.code, 338177, 57)
	if not expect(literal.size() == 1 and literal[0]["args"] == [[1, "pos_dieb601"], [11, 1929], [11, 3490], [11, 0], [11, 1]]
			and radius.size() == 1 and radius[0]["args"] == [[1, "pos_posWölfe"], [11, 3227], [11, 2917], [11, 3]],
			"real source distinguishes fixed support from nonzero radius"): return
	var baseline := session.snapshot()
	expect(not dialogue.vm.prepare_records(literal + layered_birth + radius + radius_birth, cast)["ok"]
		and session.snapshot() == baseline and cast.fill_error.contains("radius sampler"),
		"a declaration-only host cannot place a randomized actor or commit earlier effects")
	cast.source_live_births = true
	var result := dialogue.vm.prepare_records(literal + layered_birth + radius, cast)
	if not expect(result["ok"] and dialogue.vm.run_prepared(result["records"], cast),
			"the owned fixed-layer birth uses its declared point: " + cast.fill_error): return
	cast.source_live_births = false
	var actor := session.registry.get_actor(int(cast.entry("Res:17135")["actor_id"]))
	expect(actor != null and actor.support_layer == 1 and actor.support_ref > 0 \
		and Movement.native_cell(actor.native_movement.world_position) == Vector2i(1929, 3490),
		"the body takes the authored layer rather than default terrain")
	session.ambient.rng_state = 1 # Noncentral radius control; the center is otherwise a legal draw.
	var pre_sample := session.snapshot()
	cast.source_live_births = true
	var random_ready := dialogue.vm.prepare_records(radius_birth, cast)
	if not expect(random_ready["ok"] and session.snapshot() == pre_sample
			and dialogue.vm.run_prepared(random_ready["records"], cast), "the actual wolf samples in staged live birth admission: " + cast.fill_error): return
	cast.source_live_births = false
	var wolf := session.registry.get_actor(int(cast.entry("res:18008")["actor_id"]))
	if not expect(wolf != null and wolf.native_type == 575, "the actual randomized wolf is born"): return
	var center := Vector2i(3227, 2917)
	var cell := Movement.native_cell(wolf.native_movement.world_position)
	expect(Rect2i(center - Vector2i(3, 3), Vector2i(7, 7)).has_point(cell) and cell != center,
		"the source sample uses its authored square and does not use the center fallback")
	var cows := Sacred.SectorScheduler.transition_records(dialogue.table, dialogue.code, "Region3Init", dialogue.vm)
	var records: Array[Dictionary] = []
	for record: Dictionary in cows.get("records", []):
		if int(record["offset"]) in [345590, 345633] or (record["op"] == ScriptVM.OP_DEFINE_POSITION \
				and record["args"][0][1] == "pos_kühe301"):
			records.append(record)
	if not expect(records.size() == 3, "owned region contains the common position and two anonymous cows"): return
	var baseline_cows := session.snapshot()
	var unresolved := records.slice(1)
	cast.source_live_births = true
	expect(not dialogue.vm.prepare_records(unresolved, cast)["ok"] and session.snapshot() == baseline_cows,
		"anonymous births cannot inherit the hero position when their anchor is missing")
	var herd := dialogue.vm.prepare_records(records, cast)
	if not expect(herd["ok"] and dialogue.vm.run_prepared(herd["records"], cast),
			"both anonymous records consume the shared named radius: " + cast.fill_error): return
	cast.source_live_births = false
	var a := session.registry.get_actor(int(cast.cast[-2]["actor_id"]))
	var b := session.registry.get_actor(int(cast.cast[-1]["actor_id"]))
	var members: Array = session.native_source_context["groups29968"][3012]
	expect(a.native_type == 523 and b.native_type == 523 and a.native_reference != b.native_reference \
		and members == [a.native_reference, b.native_reference],
		"anonymous sampled actors retain distinct references and authored group order")
	cast.source_live_births = true
	var records_cave := dialogue.vm.decode(dialogue.code, 362966, dialogue.code.decode_u16(362968))
	var cave := dialogue.vm.prepare_records(records_cave, cast)
	if not expect(cave["ok"] and dialogue.vm.run_prepared(cave["records"], cast),
			"the authored Region5 creature needs neither a script handle nor a group"): return
	cast.source_live_births = false
	var ungrouped := session.registry.get_actor(int(cast.cast[-1]["actor_id"]))
	expect(ungrouped.native_type == 101 and ungrouped.native_runtime["group"] == 0 \
		and Movement.native_cell(ungrouped.native_movement.world_position) == Vector2i(1052, 3508),
		"an unnamed ungrouped authored birth retains its own real body and position")
	var variants := dialogue.vm.decode(dialogue.code, 408378, 36) + dialogue.vm.decode(dialogue.code, 408522, 47)
	if not expect(variants.size() == 2 and variants[1]["args"][3] == [12, "pos_guard1_11a2"],
			"the real Region110 guard selects the alternate native position tag"): return
	cast.source_live_births = true
	var guard_plan := dialogue.vm.prepare_records(variants, cast)
	if not expect(guard_plan["ok"] and dialogue.vm.run_prepared(guard_plan["records"], cast),
			"the alternate position tag uses the same real radius sampler: " + cast.fill_error): return
	cast.source_live_births = false
	var guard := session.registry.get_actor(int(cast.cast[-1]["actor_id"]))
	expect(guard.native_type == 276 and guard.native_runtime["group"] == 1102 \
		and Rect2i(2193, 2404, 5, 5).has_point(Movement.native_cell(guard.native_movement.world_position)),
		"alternate-tag real guard retains its own occupied position and group")
	var saved := session.snapshot()
	expect(not saved.is_empty() and session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty()
		and session.snapshot() == saved and cast.script_defined_position("pos_posWölfe") == Vector4i(3227, 2917, 3, -1),
		"save/load retains the authored center, radius and placed wolf without replaying the draw")


func _check_authored_dual_wield(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	if not expect(dialogue.vm.run(dialogue.code, 374094, 36, cast) \
			and cast.script_position("POS_HÖHLENEINGANG701") == Vector2i(1709, 3089),
			"the authored Latin-1 DefPos name counts bytes, not UTF-8 encodings"): return
	var region := Sacred.SectorScheduler.transition_records(dialogue.table, dialogue.code, "Region17Init", dialogue.vm)
	if not expect(region["ok"], "read the real Region17 vectors"): return
	var selected: Array[Dictionary] = []
	for record: Dictionary in region["records"]:
		if (record["op"] == ScriptVM.OP_DEFINE_POSITION and record["args"][0][1] == "pos_ziel1702") \
				or record["offset"] == 463324:
			selected.append(record)
	cast.source_live_births = true
	var ready := dialogue.vm.prepare_records(selected, cast)
	if not expect(selected.size() == 2 and ready["ok"] and dialogue.vm.run_prepared(ready["records"], cast),
			"real two-weapon NPC and its named position admit as one hook: " + cast.fill_error): return
	cast.source_live_births = false
	var actor := session.registry.get_actor(int(cast.entry("res:17215")["actor_id"]))
	if not expect(actor != null and actor.native_type == 296, "the source creates a living dual-wield NPC"): return
	var observed := {}
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.owner_id == actor.id and item.location == ItemInstances.Location.EQUIPPED and item.definition_id == 1729:
			observed[item.slot] = item.source_ref
	expect(observed.has(12) and observed.has(13) and observed[12] != observed[13]
		and actor.native_runtime["weapon_mode"] == 8, "both authored instances own distinct hand slots and the dual control")
	var snapshot := session.snapshot()
	var error := session.restore(JSON.parse_string(JSON.stringify(snapshot)))
	expect(error.is_empty() and session.snapshot() == snapshot, "the actual dual-wield birth retains both items over Save/Load: " + error)
	var cast_size := cast.cast.size()
	var group_births := dialogue.vm.decode(dialogue.code, 463750, 78)
	if not expect(group_births.size() == 2, "two authentic unnamed guards decode"): return
	cast.source_live_births = true
	var guards := dialogue.vm.prepare_records(group_births, cast)
	if not expect(guards["ok"] and dialogue.vm.run_prepared(guards["records"], cast)
			and cast.cast.size() == cast_size + 2, "unnamed authored births join the same group without inventing a retail handle"): return
	cast.source_live_births = false
	var a := session.registry.get_actor(int(cast.cast[-2]["actor_id"]))
	var b := session.registry.get_actor(int(cast.cast[-1]["actor_id"]))
	var group: Array = session.native_source_context["groups29968"][1703]
	expect(a != null and b != null and a.id != b.id and a.native_reference != b.native_reference \
		and group.has(a.native_reference) and group.has(b.native_reference),
		"two authored group bodies retain independent identities and both references")


func _check_equip_replacement(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var code := dialogue.code
	var records := dialogue.vm.decode(code, 154762, 33) + dialogue.vm.decode(code, 155687, 127)
	if not expect(records.size() == 4 and records[2]["args"][0] == [1, "res:17708"],
			"the original Region26 officer birth and two equipment records decode"): return
	cast.source_live_births = true
	var initial := session.snapshot()
	var first_reference := session.native_next_reference
	var plans := dialogue.vm.prepare_records(records, cast)
	if not expect(plans["ok"] and session.snapshot() == initial and dialogue.vm.run_prepared(plans["records"], cast),
			"the real outfit commits atomically: " + cast.fill_error): return
	cast.source_live_births = false
	var officer := session.registry.get_actor(int(cast.entry("res:17708")["actor_id"]))
	if not expect(officer != null, "the owned officer is alive"): return
	var replaced: ItemInstances.Instance
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.source_ref == first_reference + 1:
			replaced = item
			break
	expect(replaced != null and replaced.definition_id == 1816 and replaced.location == ItemInstances.Location.GROUND
		and replaced.cell == Movement.native_cell(officer.native_movement.world_position)
		and (replaced.source_flags & 0x1402) == 0,
		"the former weapon keeps its identity and lands at the officer, without a worn binding")
	var saved := session.snapshot()
	var error := session.restore(JSON.parse_string(JSON.stringify(saved)))
	expect(error.is_empty() and session.snapshot() == saved, "cold restore preserves released and equipped items: " + error)


func _check_equip_command(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var code := dialogue.code
	session._source_bootstrap = Sacred.Startcode.new(session.install.path_join("bin/type_npc_seraphim"))
	if not expect(session._bind_source_adapters(true).is_empty(), "the equipment fixture mounts its real resource owner"): return
	var records := dialogue.vm.decode(code, 368410, 29) + dialogue.vm.decode(code, 368898, 108)
	if not expect(records.size() == 4 and records[2]["args"] == [[1, "Res:17136"], [2, 1729]]
			and records[3]["args"] == [[1, "Res:17136"], [2, 1200]], "actual Region6 birth and two EquipNPC records decode"): return
	# Same two authored operands, encoded as one record to exercise the list lane.
	records[2]["args"].append(records[3]["args"][1])
	records[2]["length"] += 5
	records.pop_back()
	cast.source_live_births = true
	var baseline := session.snapshot()
	var invalid := records.duplicate(true)
	invalid[-1]["args"][2][1] = 0x7fffffff
	expect(not dialogue.vm.prepare_records(invalid, cast)["ok"] and session.snapshot() == baseline,
		"a later unavailable descriptor cannot consume a birth, equipment reference or RNG draw")
	var ready := dialogue.vm.prepare_records(records, cast)
	if not expect(ready["ok"] and session.snapshot() == baseline
			and dialogue.vm.run_prepared(ready["records"], cast), "commit the actual birth then both items: " + cast.fill_error): return
	cast.source_live_births = false
	var knight := session.registry.get_actor(int(cast.entry("res:17136")["actor_id"]))
	if not expect(knight != null and knight.native_type == 301, "the authored knight owns the items"): return
	var slots := {}
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.owner_id == knight.id and item.location == ItemInstances.Location.EQUIPPED:
			if not expect(item.native_inline.size() == 130 and item.source_relation == knight.native_reference,
					"worn item retains its native payload and owner"):
				return
			slots[item.slot] = item.definition_id
	expect(slots == {12: 1200, 13: 1729} and knight.native_runtime["shield"],
		"the authored sword and shield own separate native hands and contribute to the live profile")
	var saved := session.snapshot()
	var error := session.restore(JSON.parse_string(JSON.stringify(saved)))
	expect(not saved.is_empty() and error.is_empty() and session.snapshot() == saved,
		"cold restore retains both equipped instances and the source life/control: " + error)


func _check_life_command(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var code := dialogue.code
	var records := dialogue.vm.decode(code, 337534, 28) + dialogue.vm.decode(code, 338105, 72)
	if not expect(records.size() == 3 and records[-1]["args"] == [[1, "res:18007"], [11, 50]],
			"real Region2 horse birth and its life command decode"): return
	cast.source_live_births = true
	var baseline := session.snapshot()
	var hero_hp := session.registry.get_actor(session.player_id).hp
	var missing := records.duplicate(true)
	missing[-1]["args"][0][1] = "res:99999"
	expect(not dialogue.vm.prepare_records(missing, cast)["ok"] and session.snapshot() == baseline,
		"an absent life recipient refuses before publishing the earlier birth")
	var ready := dialogue.vm.prepare_records(records, cast)
	if not expect(ready["ok"] and session.snapshot() == baseline \
			and dialogue.vm.run_prepared(ready["records"], cast), "birth and source-owned half life publish in authored order"): return
	cast.source_live_births = false
	var horse := session.registry.get_actor(int(cast.entry("res:18007")["actor_id"]))
	expect(horse != null and horse.native_type == 551 and horse.hp == horse.hp_max / 2
		and horse.native_runtime["hp_cache"] == horse.hp_max \
		and session.registry.get_actor(session.player_id).hp == hero_hp,
		"the authored horse is wounded without replacing its max, cache or the hero's life")
	var saved := session.snapshot()
	expect(not saved.is_empty() and session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty() \
		and session.snapshot() == saved, "the wounded authored horse reloads at exactly the same life")


func _check_quest_setup(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var source := dialogue.vm.decode(dialogue.code, 463935, 9)
	if not expect(source.size() == 1 and source[0]["args"] == [[11, 1701]], "the real Region17Init sets up quest1701"): return
	var before := session.snapshot()
	var absent := source.duplicate(true)
	absent[0]["args"][0][1] = 0x7fffffff
	if not expect(not dialogue.vm.prepare_records(source + absent, cast)["ok"] and session.snapshot() == before,
			"a later unknown setup ID rejects the whole hook before enabling a quest"): return
	if not expect(dialogue.vm.run(dialogue.code, 463935, 9, cast) \
			and not cast.is_running(1701) and not cast.is_done(1701), "SetUpQuest does not start or finish its quest"): return
	var state := session.snapshot()
	var native: Dictionary = ActorState.decode_source_data(state["native_world"])
	expect(native["context"].get(QuestCast.QUEST_SETUP) == {1701: true},
		"the quest's independent setup bit is written")
	expect(session.restore(JSON.parse_string(JSON.stringify(state))).is_empty() \
		and dialogue.vm.run(dialogue.code, 463935, 9, cast) and session.snapshot() == state,
		"setup survives JSON restore and repeated entry is inert")


func _check_region_pool(session: GameSession, dialogue: Dialogue) -> void:
	var cast := session.quest_log
	var span: Dictionary = dialogue.table.procedure("InitRg01Pools")
	if not expect(not span.is_empty(), "owned opening pool procedure exists"): return
	var old := session.snapshot()
	var rng: int = session.ambient.rng_state
	var ready := dialogue.vm.prepare(dialogue.code, span["offset"], span["length"], cast)
	if not expect(ready["ok"] and session.snapshot() == old, "authored pool init validates without writing: opcode %d" % dialogue.vm.refused_op): return
	var region := Sacred.SectorScheduler.transition_records(dialogue.table, dialogue.code, "Region1Init", dialogue.vm)
	if not expect(region["ok"] and region["records"].size() == 5, "decode the actual ordinary region entry"): return
	var ordinary := dialogue.vm.prepare_records(region["records"], cast, PackedInt32Array(), dialogue._resolve_named_call)
	expect(ordinary["ok"] and dialogue.vm.run_prepared(ordinary["records"], cast) and session.snapshot() == old,
		"ordinary Region1Init ignores dynamic-quest-only calls instead of loading pools or changing the save")
	var choose := dialogue.vm.decode(dialogue.code, 587495, 35)
	if not expect(choose.size() == 1 and choose[0]["args"] == [[1, "POOL_RG1_BAUER"], [1, "LOC_RG1_BAUER"]],
			"retain the real unsupported random-selection operand as a negative control"): return
	var pool_if := dialogue.vm.decode(dialogue.code, 587571, 15)
	if not expect(pool_if.size() == 1 and pool_if[0]["args"] == [[71, "PoolEmpty"]], "owned fallback tests PoolEmpty"): return
	var predicate: Array = pool_if[0]["args"]
	expect(dialogue.vm.condition(predicate, {}) == 0 \
		and dialogue.vm.condition(predicate, {"poolempty": 0}) == 0 \
		and dialogue.vm.condition(predicate, {"poolempty": -1}) == 1,
		"the authored IF is false for missing/zero and true for any nonzero value")
	if not expect(not dialogue.vm.prepare_records(ready["records"] + choose, cast)["ok"] and session.snapshot() == old,
			"an unsupported random choice cannot partially populate pools"): return
	if not expect(dialogue.vm.run_prepared(ready["records"], cast), "execute the actual pool initializer"): return
	var pools: Dictionary = session.native_source_context.get(QuestCast.POSITION_POOLS, {})
	if not expect(pools.has("pool_rg1_bauer") and pools["pool_rg1_bauer"].size() > 1 \
			and pools["pool_rg1_bauer"][0] == Vector3i(3394, 2608, -1) \
			and pools["pool_rg1_bauer"][1] == Vector3i(3386, 2610, 1) and session.ambient.rng_state == rng \
			and cast.named_variable("DQ1_Pools").get("value") == 42,
			"the authentic pool preserves insertion order and no draw is spent during registration"): return
	var applied := session.snapshot()
	expect(dialogue.vm.run_prepared(ready["records"], cast) and session.snapshot() == applied,
		"the authored clear-then-add initializer is idempotent")
	var corrupt := applied.duplicate(true)
	var native: Dictionary = ActorState.decode_source_data(corrupt["native_world"])
	native["context"][QuestCast.POSITION_POOLS]["pool_rg1_bauer"].append(Vector3i(-1, 2608, -1))
	corrupt["native_world"] = var_to_bytes(native).hex_encode()
	expect(session.restore(corrupt).contains("script position pools") and session.snapshot() == applied,
		"a malformed pool member cannot replace the live pool")
	expect(session.restore(old).is_empty() and not session.native_source_context.has(QuestCast.POSITION_POOLS),
		"restoring before initialization removes the runtime pools")
	expect(session.restore(JSON.parse_string(JSON.stringify(applied))).is_empty() and session.snapshot() == applied,
		"ordered pool members survive the save wire")
