extends "res://checks/check.gd"
## Runs installed Init/Enter procedures through the real VM and verifies
## durable sector entry, restart, refusal, and genuine re-entry consequences.
## The six start-sector NPCs belong to Enter, not the Init SpawnValues stub.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish()
		return

	var dir := install.path_join("bin/%s" % "type_npc_seraphim")
	var vec := Sacred.Vectoren.new(dir)
	assert(vec.found, "vectoren.bin not found")

	# Run the installed ENTER body through the scheduler.
	var code := FileAccess.get_file_as_bytes(dir.path_join("funkcode.bin"))
	var remap := Sacred.Sectors.region_script_ids(install)
	var sectors := Sacred.Sectors.new(install)
	var row := sectors.region(3083 / Sacred.SECT, 2140 / Sacred.SECT)
	expect(row == 31 and remap.size() == 69 and int(remap[row]) == 17,
		"the physical region containing the authored duel dispatches Region17")
	var spans := vec.transition_procedures("rEgIoN17Init")
	if expect(spans.size() == 2, "the owned vectoren preserves both Region17Init procedures"):
		expect(spans[0]["offset"] == 1382704 and spans[1]["offset"] == 462852,
			"the scheduler resolves override before base, not either one alone")
		expect(code.decode_u16(463416) == ScriptVM.OP_DEFINE_POSITION
			and 463416 < spans[1]["offset"] + spans[1]["length"],
			"the base procedure contains the authored Region17 position")
	var opening := vec.transition_procedures("Sector50039Enter")
	expect(opening.size() == 1 and vec.transition_procedures("Region255Init").is_empty(),
		"a single sector procedure is not duplicated and an absent region produces no work")
	var region := Sacred.SectorScheduler.transition_records(vec, code, "Region17Init", ScriptVM.new())
	if expect(region["ok"] and region["records"].size() > 5, "both real Region17 spans decode as one boundary"):
		expect(region["records"][0]["offset"] == 1382704 and region["records"][5]["offset"] == 462852,
			"transition execution receives high-word records before the base body")
	expect(not Sacred.SectorScheduler.transition_records(vec, code.slice(0, 1382704), "Region17Init", ScriptVM.new())["ok"],
		"a truncated override cannot fall through to the base region body")
	var vm := ScriptVM.new()
	var cast := QuestCast.new()
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error == "", session.error):
		finish()
		return
	cast.bind_runtime(session)
	var r: Dictionary = Sacred.SectorScheduler.run_proc(vec, code,
		"Sector50039Enter", cast, vm)
	expect(bool(r.get("ran", false)),
		"Sector50039Enter refused opcode %d" % vm.refused_op)
	var placed := cast.placed()
	expect(placed.size() == 6, "cast placed %d NPCs, expected 6" % placed.size())
	var noviz := 0
	var chicken := 0
	var rabbit := 0
	for p in placed:
		match int(p["creature"]):
			677: noviz += 1
			560: chicken += 1
			516: rabbit += 1
	expect(noviz == 4, "%d NOVIZIN placements, expected 4" % noviz)
	expect(chicken == 1 and rabbit == 1, "expected one CHICKEN and one RABBIT")
	# Every placement inside sector 50,39 (retail: all six are).
	for p in placed:
		var c: Vector2i = p["cell"]
		expect(c.x / 64 == 50 and c.y / 64 == 39,
			"placement %s outside sector 50,39" % c)

	_restart_lifecycle(install, vec, code)
	_resident_lifecycle(install, vec, code)
	_porto_stopped_pursuit(install, vec, code)
	_porto_shop_door(install, vec, code)
	_region_lifecycle(install)
	_region4_apparition(install)
	_region20_stargate(install)
	_underworld_region_lifecycle(install)
	_region19_retype(install)
	_ambush_group_timer(install)
	_ambush_group_timer(install, true)
	_reciprocal_group_attack(install)
	_hero_group_ambushes(install)

	print("sector_scheduler_check\tOK\tplaced=%d\tnoviz=%d" % [placed.size(), noviz])
	finish()



func _resident_lifecycle(install: String, vec: Sacred.Vectoren, code: PackedByteArray) -> void:
	var session := _session(install)
	var world := Sacred.World.new(install.path_join("world"))
	var entered := session.enter_sector(Vector2i(50, 39), vec, code, world)
	if not expect(entered["ok"], "the initial native neighborhood is admitted: %s" % entered.get("error", "")):
		return
	var southern: Array[int] = []
	for placement: Dictionary in entered["placed"]:
		var actor := session.registry.get_actor(int(placement["actor_id"]))
		if actor != null and actor.native_type in [649, 560, 520, 644, 654] \
				and actor.sector_key() == 4050:
			southern.append(actor.native_reference)
	expect(southern.size() >= 5, "resident (50,40) already owns its authored exit-scene population")
	var saved := session.snapshot()
	var cold := _session(install)
	if not expect(cold.restore(JSON.parse_string(JSON.stringify(saved))) == "",
			"native resident hooks survive cold session restore"):
		return
	var continued := cold.enter_sector(Vector2i(50, 39), vec, code, world)
	expect(continued["ok"] and not continued["entered"] and cold.snapshot() == saved,
		"restoring the current native sector window does not replay its births")
	var moved := cold.enter_sector(Vector2i(50, 40), vec, code, world)
	if not expect(moved["ok"], "a move across the resident window is admitted: %s" % moved.get("error", "")):
		return
	expect(moved["entered"] and cold.snapshot()["sector_lifecycle"]["current"] == [50, 40],
		"the hero's center-sector transition is recorded separately from individual births")
	var southern_enter := vec.procedure("Sector50040Enter")
	var start := int(southern_enter["offset"])
	var end := start + int(southern_enter["length"])
	for placement: Dictionary in moved["placed"]:
		if not str(placement["handle"]).begins_with("ambient:"):
			var offset := int(placement["creation"]["source_offset"])
			expect(offset < start or offset >= end, "an overlapping sector must not rerun authored Enter")


func _ambush_group_timer(install: String, with_opening := false) -> void:
	var session := _session(install)
	session.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	session.sim.walk.interior = session.sim.interior
	var runtime := session.dialogue_runtime
	var cast := session.quest_log
	var environment: Dictionary = preload("res://world/native_corpse_environment.gd").new_game(install)
	if not expect(not environment.has("error"), "the original timer has a mounted calendar"): return
	session.native_source_context["corpse_environment"] = environment["state"]
	var minute := GameSession._script_calendar_minute(environment["state"])
	if not expect(runtime.vm.run(runtime.code, 131261, 27, cast), "register real SetTimer500202"): return
	var empty := session.snapshot()
	session._run_due_script_timers(minute + 4)
	if not expect(not session.error.is_empty() and session.snapshot() == empty and not cast.source_live_births,
			"without the actual group/position owners, the timer retains its receipt and publishes nothing"): return
	session.error = ""
	var arrived := session.enter_sector(Vector2i(8, 93), runtime.table, runtime.code)
	var groups: Dictionary = session.native_source_context["groups29968"]
	var defenders: Array = groups.get(5001, []).duplicate()
	if not expect(arrived["ok"] and defenders.size() == 7 and not groups.has(5002),
			"ordinary regional hooks provide the seven existing ordered defenders"): return
	var surviving_targets := PackedInt32Array()
	if with_opening:
		# Exercise the six original first-wave constructors and attack in
		# isolation; the quest's escort conditions are not manufactured here.
		cast.source_live_births = true
		var opened: bool = runtime._run({"name": "OMO5002Hinterhalt5002", "offset": 130990, "length": 271})
		cast.source_live_births = false
		if not expect(opened and groups.get(5002, []).size() == 6,
				"the original opening arm first creates its six live actors: " + runtime.last_error): return
		for ref: int in groups[5002]:
			surviving_targets.append(session._actor_by_source_reference(ref).native_target_id)
	var initial := session.snapshot()
	session._run_due_script_timers(minute + 3)
	if not expect(session.snapshot() == initial, "timer does not arm any group before the original four minutes"): return
	var procedure: Dictionary = runtime.table.procedure("timer2_5002")
	cast.source_live_births = true
	var ready: Dictionary = runtime._prepare_procedure(procedure)
	cast.source_live_births = false
	if not expect(ready["ok"] and session.snapshot() == initial,
			"the full authored roster preflights without consuming reference/RNG: %s %s" % [runtime.last_error, cast.fill_error]): return
	var attack: Dictionary = ready["records"][-1]["group_attack_plan"]
	var rng: RefCounted = session.ambient.copy()
	rng.rng_state = attack["before"]
	var expected := PackedInt32Array()
	for i in surviving_targets.size() + QuestCast.AMBUSH_TIMER_BIRTHS.size():
		var target := session._actor_by_source_reference(defenders[rng.draw() % defenders.size()])
		expected.append(target.id)
	runtime.last_error = ""
	session._run_due_script_timers(minute + 4)
	var born: Array = groups.get(5002, [])
	if not expect(session.error.is_empty() and born.size() == 4 + surviving_targets.size() and groups[5001] == defenders \
			and not session.native_source_context.has("script_timers") and session.ambient.rng_state == rng.rng_state
			and not cast.source_live_births,
			"the real due timer publishes all source births, consumes only the planned draws and retires its one-shot: " + session.error): return
	for i in born.size():
		var actor := session._actor_by_source_reference(born[i])
		var target := session.registry.get_actor(expected[i])
		var carried := i < surviving_targets.size()
		if not expect(actor.native_type == 124 \
				and actor.native_target_id == (surviving_targets[i] if carried else target.id) \
				and (carried or actor.native_runtime["source_offset"] == QuestCast.AMBUSH_TIMER_BIRTHS[i - surviving_targets.size()]) \
				and (carried or actor.native_runtime["class"] == (13 if attack["forced"].has(actor.id) else 2)) \
				and session.authored_npc_hostility(actor, session.registry.get_actor(actor.native_target_id)),
				"attacker %d selects one real defender from the retained order with original allegiance" % i): return
	var saved := session.snapshot()
	var error := session.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(not saved.is_empty() and error.is_empty() and session.snapshot() == saved,
			"timer births, desired target, allegiance and absence of the spent timer survive restart: " + error): return
	session._run_due_script_timers(minute + 4)
	expect(session.snapshot() == saved, "the spent timer cannot duplicate attackers or consume another draw")


func _reciprocal_group_attack(install: String) -> void:
	var session := _session(install)
	session.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	session.sim.walk.interior = session.sim.interior
	var runtime := session.dialogue_runtime
	var cast := session.quest_log
	var environment: Dictionary = preload("res://world/native_corpse_environment.gd").new_game(install)
	if not expect(not environment.has("error"), "the authored guard timer has a mounted calendar"): return
	session.native_source_context["corpse_environment"] = environment["state"]
	var arrival := session.enter_sector(Vector2i(48, 42), runtime.table, runtime.code)
	var guard_cell := Vector2i(3127, 2745)
	var battle_cell := Vector2i(3125, 2745)
	if not expect(arrival["ok"] and cast.enter_runtime_base_trigger(battle_cell, 0, session.player_id).is_empty()
			and cast.entry("res:19000").is_empty(), "real battle rectangle stays inert without its source guard"): return
	if not expect(cast.enter_runtime_base_trigger(guard_cell, 0, session.player_id).is_empty()
			and cast.named_variable("rg2q1_trigger").get("value") == 1,
			"the original setup rectangle arms the battle: " + runtime.last_error): return
	var before := session.snapshot()
	cast.source_live_births = true
	var procedure: Dictionary = cast._base_trigger_procedure("rg2q1_start")
	var bad: Array = runtime.vm.decode(runtime.code, procedure["offset"], procedure["length"])
	bad[9]["args"][1][1] = "Res:19001"
	if not expect(not runtime.vm.prepare_records(bad, cast)["ok"] and session.snapshot() == before,
			"a malformed second Attack publishes neither births, draws nor trigger deletions"): return
	runtime.last_error = ""
	var prepared: Dictionary = runtime._prepare_procedure(procedure)
	cast.source_live_births = false
	if not expect(prepared["ok"] and session.snapshot() == before,
			"both authored commands preflight on the staged constructors: " + runtime.last_error + " " + cast.fill_error): return
	var rng: RefCounted = session.ambient.copy()
	for record: Dictionary in prepared["records"]:
		if record.has("source_birth_plan"): rng.rng_state = record["source_birth_plan"]["rng_state"]
	var selected: int = rng.draw() % 4
	var reason := cast.enter_runtime_base_trigger(battle_cell, 0, session.player_id)
	var refs: Array = session.native_source_context["groups29968"].get(5558, [])
	var named := session.registry.get_actor(int(cast.entry("res:19000").get("actor_id", 0)))
	if not expect(reason.is_empty() and named != null and refs.size() == 4 \
			and not cast.source_live_births and session.ambient.rng_state == rng.rng_state,
			"real battle rectangle publishes both ordered attacks with one draw: " + reason): return
	for slot in refs.size():
		var member := session._actor_by_source_reference(refs[slot])
		if not expect(member.native_target_id == named.id and member.native_runtime["class"] == 7 \
				and (slot != selected or named.native_target_id == member.id) and named.native_runtime["class"] == 2 \
				and member.native_movement.state252 in [4, 8] and named.native_movement.state252 in [4, 8],
				"each defender targets the named actor; only the ordered draw picks its opponent, and classes do not change"): return
	var saved := session.snapshot()
	var cold := _session(install)
	cold.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	cold.sim.walk.interior = cold.sim.interior
	var error := cold.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(not saved.is_empty() and error.is_empty() and cold.snapshot() == saved,
			"roster, both target lanes, RNG and guard timer round-trip from the save: " + error): return
	for cell: Vector2i in [guard_cell, battle_cell]:
		if not expect(cold.quest_log.enter_runtime_base_trigger(cell, 0, cold.player_id).is_empty() \
				and cold.snapshot() == saved, "neither removed startup rectangle replays after cold restore"): return


func _hero_group_ambushes(install: String) -> void:
	var session := _session(install)
	session.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	session.sim.walk.interior = session.sim.interior
	var runtime := session.dialogue_runtime
	var cast := session.quest_log
	var groups: Dictionary = session.native_source_context["groups29968"]
	var cases := {438: [Vector2i(2960, 2897), 5565], 439: [Vector2i(2377, 2935), 5566],
		443: [Vector2i(2670, 2593), 5572], 444: [Vector2i(2079, 3273), 5573], 445: [Vector2i(2002, 2455), 5574]}
	for id: int in cases:
		var cell: Vector2i = cases[id][0]
		var group: int = cases[id][1]
		var arrival := session.enter_sector(cell / Sacred.SECT, runtime.table, runtime.code)
		if not expect(arrival["ok"], "ordinary entry mounts the original ambush sector: " + str(arrival.get("error", ""))): return
		var declarations: Array = cast.base_triggers.filter(func(row: Dictionary) -> bool: return row["id"] == id)
		if not expect(declarations.size() == 1, "the mounted startup catalog contains the encounter rectangle"): return
		var procedure: Dictionary = cast._base_trigger_procedure(declarations[0]["name"])
		var hero := session.registry.get_actor(session.player_id)
		hero.native_movement.bind_native_position(Movement.cell_center(cell - Vector2i.RIGHT), hero.facing)
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		hero.support_ref = 0
		hero.support_layer = 0
		session._stamp_native_cell(hero)
		var before := session.snapshot()
		cast.source_live_births = true
		var prepared: Dictionary = runtime._prepare_procedure(procedure)
		cast.source_live_births = false
		if not expect(prepared["ok"] and session.snapshot() == before and not groups.has(group),
				"the real ambush stages, but does not publish, its original group: " + runtime.last_error + " " + cast.fill_error): return
		var final_birth: Dictionary = prepared["records"][-2]["source_birth_plan"]
		hero.native_movement.bind_native_position(Movement.cell_center(cell), hero.facing)
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		session._after_native_actor_step(hero.id)
		if not expect(session.error.is_empty() and groups.get(group, []).size() == 4 \
				and session.ambient.rng_state == final_birth["rng_state"] \
				and not cast.base_triggers.any(func(row: Dictionary) -> bool: return row["id"] == id),
				"committed hero movement births four actors and removes its trigger without an Attack draw: " + session.error): return
		for ref: int in groups[group]:
			var actor := session._actor_by_source_reference(ref)
			if not expect(actor.native_runtime["class"] == 14 and actor.native_target_id == hero.id \
					and actor.native_movement.state252 in [4, 8] and session.is_hostile(actor.id),
					"all original actors target the current hero without conversion"): return
	var saved := session.snapshot()
	var cold := _session(install)
	cold.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	cold.sim.walk.interior = cold.sim.interior
	var error := cold.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(not saved.is_empty() and error.is_empty() and cold.snapshot() == saved,
			"all five ambush vectors, orders and consumed rectangles survive cold restore: " + error): return
	for id: int in cases:
		if not expect(cold.quest_log.enter_runtime_base_trigger(cases[id][0], 0, cold.player_id).is_empty() \
				and cold.snapshot() == saved, "restored startup rectangles cannot replay the ambush"): return


func _region19_retype(install: String) -> void:
	var session := _session(install)
	session.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	session.sim.walk.interior = session.sim.interior
	var runtime := session.dialogue_runtime
	var arrival := session.enter_sector(Vector2i(0, 59), runtime.table, runtime.code)
	if not expect(arrival["ok"], "real Region19 entry publishes its two actors: " + str(arrival.get("error", ""))): return
	var cast := session.quest_log
	var id := int(cast.entry("res:17236").get("actor_id", 0))
	var actor := session.registry.get_actor(id)
	if not expect(actor != null and actor.native_type == 646, "Region19 source actor is the original farmer"): return
	var reference := actor.native_reference
	var raw := actor.native_movement.world_position
	var before := session.snapshot()
	var wrong: Array = runtime.vm.decode(runtime.code, 471071, 20)
	wrong[0]["args"][1][1] = 44
	if not expect(not runtime.vm.prepare_records(wrong, cast)["ok"] and session.snapshot() == before,
			"another body cannot alter the original actor or spend a reference"): return
	var pending_state: Array = runtime.vm.decode(runtime.code, 471071, 71)
	if not expect(pending_state[1]["args"] == [[1, "res:17236"], [10, 0], [8, 0], [18, 0], [31, 1000]],
			"the original transformation's hostility and FX markers survive decode"): return
	if not expect(not runtime.vm.prepare_records(pending_state, cast)["ok"] and session.snapshot() == before,
			"an unadmitted later transformation consequence cannot publish the body alone"): return
	var inventory := session.items.snapshot()
	var allocator := session.native_next_reference
	if not expect(runtime.vm.run(runtime.code, 471071, 20, cast) and session.registry.get_actor(id) == actor \
			and actor.native_type == 45 and actor.native_runtime["class"] == 3 \
			and actor.native_reference == reference and actor.native_movement.world_position == raw \
			and actor.native_motion.model_entry == session.native_models().index_of("GARGOYLE.GRN") \
			and session.items.snapshot() == inventory and session.native_next_reference == allocator,
			"retype changes the body and its motion, not the original actor, location, class or kit"): return
	var saved := session.snapshot()
	var error := session.restore(JSON.parse_string(JSON.stringify(saved)))
	expect(not saved.is_empty() and error.is_empty() and session.snapshot() == saved,
		"retyped actor keeps the same identity and gargoyle motion across restart: " + error)
	if not expect(session.restore(before).is_empty(), "return to original body before trying the full hook"): return
	var source_id := id
	var target_id := int(cast.entry("res:17237").get("actor_id", 0))
	var procedure: Dictionary = runtime.table.procedure("change1903")
	cast.set_script_var("1903", 1 << 2)
	var before_morph := session.snapshot()
	if not expect(not runtime._prepare_procedure(procedure)["ok"] and session.snapshot() == before_morph,
			"running change1903 without the actual rendered surface owner leaves the farmer untouched"): return
	session.region19_surface_sampler = preload("res://view/native_morph_burst_view.gd").sample
	if not expect(runtime._run_named_event(procedure, session.player_id), "the complete owned change1903 admits: " + runtime.last_error + " " + cast.fill_error): return
	actor = session.registry.get_actor(source_id)
	var victim := session.registry.get_actor(target_id)
	var fx: Dictionary = session.native_source_context.get(GameSession.REGION19_MORPH_FX, {})
	if not expect(actor.native_type == 45 and actor.native_runtime["class"] == 2 and actor.native_runtime["action96"] == 11 \
			and actor.native_target_id == target_id and victim.native_runtime["class"] == 3 \
			and actor.native_reference == reference and cast.entry("res:17236")["dialogue"] == 0 \
			and not fx.is_empty() and fx["actor"] == source_id and fx["burst"]["points"].size() == 500 \
			and session.native_next_reference == allocator + 2,
			"the authentic callback joins body, class, dialogue, attack and both allocated FX exactly once"): return
	var morph_save := session.snapshot()
	error = session.restore(JSON.parse_string(JSON.stringify(morph_save)))
	if not expect(not morph_save.is_empty() and error.is_empty() and session.snapshot() == morph_save,
			"actual morph pose, target, particles, sigils and pending audio survive the save wire: " + error): return
	actor = session.registry.get_actor(source_id)
	victim = session.registry.get_actor(target_id)
	var hp := victim.hp
	session.sim.focus_actor_id = source_id
	session.sim.path_window = PathWindow.new(session.sim.walk)
	var distance := preload("res://world/talk_command.gd").raw_distance(
		actor.native_movement.world_position, victim.native_movement.world_position)
	if not expect(distance > 2000, "the two ordinary births are beyond the native pursuit range"): return
	# The authored callback selects its real actor; test damage separately
	# with that same saved target positioned on an admitted nearby tile.
	var source_cell := Movement.native_cell(actor.native_movement.world_position)
	var nearby := Vector2i(-1, -1)
	for step: Vector2i in [Vector2i(3, 1), Vector2i(1, 3), Vector2i(-3, 1), Vector2i(1, -3)]:
		var tile := source_cell + step
		if session.sim.walk.is_open_at_support(tile.x, tile.y, 0, 0):
			nearby = tile
			break
	if not expect(nearby.x >= 0, "the authored battle model has a real nearby test surface"): return
	victim.native_movement.bind_native_position(Movement.cell_center(nearby), victim.facing)
	victim.cell = Movement.world_to_cell(victim.native_movement.world_position)
	session._stamp_native_cell(victim)
	for frame in 900:
		session.sim.tick_once(session.registry, actor.cell, 1.0 / 60.0)
		session.after_tick()
		if not session.error.is_empty() or (victim.hp < hp and not session.native_source_context.has(GameSession.REGION19_MORPH_FX)): break
	print("native region19 morph hp %d → %d; target=%d; source_cell=%s; victim_cell=%s" % [
		hp, victim.hp, actor.native_target_id, actor.cell, victim.cell])
	expect(session.error.is_empty() and victim.hp < hp and not session.native_source_context.has(GameSession.REGION19_MORPH_FX),
		"the same saved target receives an ordinary hit in range; both morph effects retire: " + session.error)


func _region4_apparition(install: String) -> void:
	var session := _session(install)
	session.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	session.sim.walk.interior = session.sim.interior
	var runtime := session.dialogue_runtime
	var environment: Dictionary = preload("res://world/native_corpse_environment.gd").new_game(install)
	if not expect(not environment.has("error"), "the mounted calendar is available"): return
	session.native_source_context["corpse_environment"] = environment["state"]
	var arrival := session.enter_sector(Vector2i(33, 45), runtime.table, runtime.code)
	if not expect(arrival["ok"] and session.native_source_context[GameSession.REGION_LIFETIME]["active"] == 4,
			"ordinary travel publishes the full Region4 initializer: " + str(arrival.get("error", ""))): return
	var cell := Vector2i(2142, 2928)
	var spot := session.script_hotspot_at(cell, 0)
	if not expect(spot.get("caption") == 6029, "the authentic berry hotspot is available"): return
	var hero := session.registry.get_actor(session.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(cell + Vector2i(0, 1)), Vector2.RIGHT)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = 0
	hero.support_layer = 0
	session._stamp_native_cell(hero)
	var before := session.snapshot()
	if not expect(not before.is_empty(), session.error): return
	for accepted in [false, true]:
		if not expect(session.restore(before).is_empty(), "reset the same installed hotspot before each branch"): return
		if accepted: session.quest_log.set_script_var("hilfsbit1", 1 << 1)
		var reference := session.native_next_reference
		var callback: Dictionary = runtime.table.procedure("take402")
		var unconsumed := session.snapshot()
		if not expect(runtime._prepare_procedure(callback)["ok"] and session.snapshot() == unconsumed
				and session.request_open_container(spot).is_empty(),
				"take402 admits without changing inventory, calendar or reference allocation: " + runtime.last_error): return
		session._complete_container_open()
		var fx: Dictionary = session.native_source_context.get(QuestCast.APPARITION, {})
		hero = session.registry.get_actor(session.player_id)
		if not expect(not fx.is_empty() and fx["reference"] >= reference and session.native_next_reference == fx["reference"] + 1
				and session.script_hotspot_at(cell, 0).is_empty() and not session.request_open_container(spot).is_empty()
				and hero.native_runtime.get("main_quest_items", {}).get(6029) == 6029
				and session.native_source_context.get("script_timers", []).any(
					func(timer: Dictionary) -> bool: return timer["id"] == 4021 and timer["procedure"] == "tote402"),
				"the original take402 grants the berry, starts timer4021 and births one FX917: " + session.error): return
		session.ambient.clock_ms = (int(fx["clock_ms"]) + 2500) & 0xffffffff
		var lasting := session.snapshot()
		var fresh := _session(install)
		fresh.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
		fresh.sim.walk.interior = fresh.sim.interior
		var restore_error := fresh.restore(JSON.parse_string(JSON.stringify(lasting)))
		if not expect(restore_error.is_empty() and fresh.snapshot() == lasting
				and fresh.apparition_age(fx, fresh.ambient.clock_ms) == 2.5,
				"cold restore keeps the original effect reference and phase: " + restore_error): return
		fresh.ambient.clock_ms = (int(fx["clock_ms"]) + ceili(fresh.apparition_duration() * 1000.0)) & 0xffffffff
		fresh.after_tick()
		expect(not fresh.native_source_context.has(QuestCast.APPARITION)
			and fresh.script_hotspot_at(cell, 0).is_empty()
			and fresh.native_next_reference == session.native_next_reference,
			"the expired one-shot releases its render state but cannot reissue the reference or hotspot")


func _region20_stargate(install: String) -> void:
	const Stargate := preload("res://world/native_stargate.gd")
	var session := _session(install)
	session.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	session.sim.walk.interior = session.sim.interior
	var runtime := session.dialogue_runtime
	var sector := Vector2i(8, 93)
	var arrival := session.enter_sector(sector, runtime.table, runtime.code)
	var portal: Dictionary = session.native_source_context.get(Stargate.KEY, {})
	if not expect(arrival["ok"] and not portal.is_empty() and portal["ramp"] == 0.0,
			"ordinary Region20 entry starts the original portal from its collapsed phase: " + str(arrival.get("error", ""))): return
	var phase_zero: Vector4i = portal["frames"]
	for frame in 14:
		session.sim.tick += 1
		session.sim.last_elapsed = 0.25
		session.after_tick()
	var blending: Vector4i = portal["frames"]
	if not expect(portal["ramp"] == 1.0 and portal["cycle"] == 1 \
			and blending.x == phase_zero.x and blending.y == phase_zero.y \
			and blending.z == 15 and blending.w == 7,
			"the real effect grows for two seconds and then fades in the second native texture"): return
	var saved := session.snapshot()
	var resumed := _session(install)
	resumed.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	resumed.sim.walk.interior = resumed.sim.interior
	var restored := resumed.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(restored.is_empty() and resumed.snapshot() == saved, "cold restore retains both maps and their crossfade phase: " + restored): return
	for fixture: GameSession in [session, resumed]:
		for frame in 7:
			fixture.sim.tick += 1
			fixture.sim.last_elapsed = 0.25
			fixture.after_tick()
	portal = resumed.native_source_context[Stargate.KEY]
	var continued: Vector4i = portal["frames"]
	expect(portal == session.native_source_context[Stargate.KEY] and portal["cycle"] == 0 \
		and continued.x == phase_zero.y and continued.z == 15 and continued.w == 0,
		"cold restore continues through the texture hand-off with no RNG replay")
	var next_reference := resumed.native_next_reference
	runtime = resumed.dialogue_runtime
	var hero := resumed.registry.get_actor(resumed.player_id)
	var cast := resumed.quest_log
	cast.mark_entered(2003)
	cast.set_script_var("2003a", 1 << 10)
	var forged: Array = runtime.vm.decode(runtime.code, 486988, 37)
	forged[0]["args"][1][1] = Vector3i(3984, 1810, 0)
	var before := resumed.snapshot()
	if not expect(not runtime.vm.prepare_records(forged, cast)["ok"] and resumed.snapshot() == before,
			"a displaced one-point entrance refuses before mutating the live trigger table"): return
	if not expect(runtime.vm.run(runtime.code, 486988, 37, cast),
			"register the entrance using the quest's actual SetBaseTrigger record"): return
	cast.set_script_var("hilfsbit2003", 0)
	var entry_error := cast.enter_runtime_base_trigger(Vector2i(3983, 1810), 0, hero.id)
	if not expect(entry_error.is_empty() and hero.native_movement.world_position == Movement.cell_center(Vector2i(3432, 5455))
			and (int(cast.named_variable("hilfsbit2003")["value"]) & (1 << 1)) != 0,
			"the original entry trigger takes the hero to the compiled destination: %s raw=%s" \
				% [entry_error, hero.native_movement.world_position]): return
	var return_error := cast.enter_runtime_base_trigger(Vector2i(3324, 5481), 0, hero.id)
	if not expect(return_error.is_empty() and hero.native_movement.world_position == Movement.cell_center(Vector2i(3985, 1812))
			and not resumed.native_source_context.has(Stargate.KEY) and resumed.native_next_reference == next_reference
			and cast.completed.has(2003), "the original return completes quest2003 and retires its portal: " + return_error): return
	var left := resumed.enter_sector(Vector2i(50, 39), runtime.table, runtime.code)
	var returned := resumed.enter_sector(sector, runtime.table, runtime.code)
	expect(left["ok"] and returned["ok"] and not resumed.native_source_context.has(Stargate.KEY),
		"normal departure and reentry cannot recreate a deleted one-time Region20 effect")


func _underworld_region_lifecycle(install: String) -> void:
	for export_name in ["hero06.pax", "hero07.pax"]:
		var session := _underworld_session(install, export_name)
		if not expect(session != null, "owned Underworld fixture mounts: " + export_name): return
		var runtime := session.dialogue_runtime
		var start: Vector2i = session._source_bootstrap.start_cell / Sacred.SECT
		var opening := session.enter_sector(start, runtime.table, runtime.code)
		if not expect(opening["ok"] and not session.native_source_context.has(GameSession.REGION_LIFETIME),
				"addon opening cannot borrow the old campaign's Region14: " + str(opening.get("error", ""))): return
		var sector := Vector2i(7, 47)
		var before := session.snapshot()
		var span: Dictionary = runtime.table.procedure("Region26Init")
		var offset: int = span["offset"]
		span["offset"] = runtime.code.size()
		var refused := session.enter_sector(sector, runtime.table, runtime.code)
		span["offset"] = offset
		if not expect(not refused["ok"] and session.snapshot() == before,
				"a malformed addon span cannot write an actor, trigger or discovery bit"): return
		var arrival := session.enter_sector(sector, runtime.table, runtime.code)
		var officer: Dictionary = session.quest_log.entry("res:17708")
		if not expect(arrival["ok"] and not officer.is_empty() \
				and session.native_source_context[GameSession.REGION_LIFETIME]["active"] == 26,
				"the physical Region26 entry loads the addon officer: " + str(arrival.get("error", ""))): return
		var id: int = officer["actor_id"]
		var saved := session.snapshot()
		var resumed := _underworld_session(install, export_name)
		if not expect(resumed != null, "fresh addon save target mounts"): return
		var error := resumed.restore(JSON.parse_string(JSON.stringify(saved)))
		if not expect(error.is_empty() and resumed.snapshot() == saved,
				"addon cold restore retains exact region and cast: " + error): return
		runtime = resumed.dialogue_runtime
		var away := resumed.enter_sector(start, runtime.table, runtime.code)
		var back := resumed.enter_sector(sector, runtime.table, runtime.code)
		expect(away["ok"] and back["ok"] and back["placed"].is_empty() \
			and resumed.quest_log.entry("res:17708").get("actor_id") == id,
			"returning after cold restore does not duplicate the addon officer or his kit")


func _underworld_session(install: String, export_name: String) -> GameSession:
	const Fixture := preload("res://checks/native_item_fixture.gd")
	var path := install.path_join("save").path_join(export_name)
	var imported := Sacred.Hero.new(path)
	if not imported.found: return null
	var dir := install.path_join("bin/addon").path_join(imported.class_dir())
	var start := Sacred.Startcode.new(dir)
	var session := GameSession.new_game(install, Vector2(start.start_cell) + Vector2(0.5, 0.5), path, "", 1, "underworld")
	if not session.error.is_empty() or not Fixture.bind(session).is_empty(): return null
	var cast := session.quest_log
	cast.bind_runtime(session)
	session._source_bootstrap = start
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, cast,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not session.dialogue_runtime.bootstrap(start) or not session._bind_source_adapters(true).is_empty(): return null
	session.sim.interior._items = session._native_items
	session.sim.interior._creatures = session._native_creatures
	return session


func _region_lifecycle(install: String) -> void:
	var session := _session(install)
	var dialogue := session.dialogue_runtime
	var code: PackedByteArray = dialogue.code
	var table: Sacred.Vectoren = dialogue.table
	var opening := session.enter_sector(Vector2i(50, 39), table, code)
	if not expect(opening["ok"] and session.native_source_context.get(GameSession.REGION_LIFETIME) \
			== {"active": 1, "known": {1: 1}}, "the supported ordinary opening records its physical region"): return
	expect(session.discovered_map_regions() == {1: true}, "the opening sets its native physical discovery bit")
	var before := session.snapshot()
	var span := table.procedure("Region17Init")
	var offset: int = span["offset"]
	span["offset"] = code.size()
	var refused := session.enter_sector(Vector2i(16, 89), table, code)
	span["offset"] = offset
	expect(not refused["ok"] and refused["error"].contains("Region17Init") and session.snapshot() == before,
		"the malformed region override cannot commit a sector or source actor")
	var arrival := session.enter_sector(Vector2i(16, 89), table, code)
	if not expect(arrival["ok"] and arrival["placed"].size() == 15
			and session.native_source_context.get(GameSession.REGION_LIFETIME) == {"active": 17, "known": {1: 1, 31: 17}} \
			and session.discovered_map_regions() == {1: true, 31: true},
			"real physical region31 enters script region17 and publishes all 15 bodies: " + str(arrival.get("error", ""))): return
	var ref := session.native_next_reference
	var same := session.enter_sector(Vector2i(16, 90), table, code)
	if not expect(same["ok"] and same["placed"].is_empty() and session.native_next_reference == ref,
			"changing sectors within the region cannot rerun its Init"): return
	var saved := session.snapshot()
	var resumed := _session(install)
	resumed.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	resumed.sim.walk.interior = resumed.sim.interior
	var error := resumed.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(error.is_empty() and resumed.snapshot() == saved, "cold restore retains the exact region and cast: " + error): return
	var legacy := saved.duplicate(true)
	var legacy_world: Dictionary = ActorState.decode_source_data(legacy["native_world"])
	legacy_world["context"].erase(GameSession.REGION_DISCOVERY)
	legacy["native_world"] = var_to_bytes(legacy_world).hex_encode()
	expect(resumed.restore(legacy).is_empty() and resumed.discovered_map_regions() == {1: true, 31: true},
		"legacy save once recovers its previously visible physical regions")
	legacy_world["context"][GameSession.REGION_DISCOVERY] = {256: true}
	legacy["native_world"] = var_to_bytes(legacy_world).hex_encode()
	expect(not resumed.restore(legacy).is_empty() and resumed.discovered_map_regions() == {1: true, 31: true},
		"invalid source-region flags do not replace live discovery")
	table = resumed.dialogue_runtime.table
	code = resumed.dialogue_runtime.code
	var leave := resumed.enter_sector(Vector2i(50, 39), table, code)
	if not expect(leave["ok"] and resumed.native_source_context[GameSession.REGION_LIFETIME]["active"] == 1,
			"returning to the opening changes the active region: " + str(leave.get("error", ""))): return
	ref = resumed.native_next_reference
	var again := resumed.enter_sector(Vector2i(16, 89), table, code)
	expect(again["ok"] and again["placed"].is_empty() and resumed.native_next_reference == ref
		and resumed.native_source_context[GameSession.REGION_LIFETIME]["active"] == 17,
		"reentering after a fresh load does not recreate the region17 bodies")
	var cohort := {5: Vector2i(4, 89), 9: Vector2i(7, 77), 10: Vector2i(13, 96), 16: Vector2i(4, 93),
		18: Vector2i(0, 55), 19: Vector2i(0, 59), 110: Vector2i(62, 4)}
	cohort[2] = Vector2i(0, 89)
	cohort[13] = Vector2i(12, 89)
	cohort[8] = Vector2i(16, 39)
	cohort[6] = Vector2i(8, 89)
	cohort[26] = Vector2i(7, 47)
	cohort[24] = Vector2i(6, 83)
	cohort[25] = Vector2i(20, 79)
	cohort[15] = Vector2i(76, 74)
	cohort[111] = Vector2i(24, 30)
	cohort[12] = Vector2i(0, 84)
	cohort[14] = Vector2i(33, 29)
	cohort[3] = Vector2i(38, 54)
	cohort[21] = Vector2i(56, 33)
	cohort[7] = Vector2i(63, 92)
	cohort[22] = Vector2i(65, 33)
	cohort[23] = Vector2i(66, 35)
	for script: int in cohort:
		if not expect(resumed.restore(saved).is_empty(), "restore the same initial region before each independent entry"): return
		var target: Vector2i = cohort[script]
		var crossing := resumed.enter_sector(target, table, code)
		var lifetime: Dictionary = resumed.native_source_context[GameSession.REGION_LIFETIME]
		var placed: Array = crossing.get("placed", [])
		if not expect(crossing["ok"] and placed.is_empty() == (script in [12, 14]) and lifetime["active"] == script \
				and lifetime["known"].get(resumed.map_region(target)) == script,
				"owned region %d publishes its full first-entry effects: %s" % [script, crossing.get("error", "")]): continue
		var captured := resumed.snapshot()
		expect(not captured.is_empty() and resumed.restore(JSON.parse_string(JSON.stringify(captured))).is_empty()
			and resumed.snapshot() == captured, "region %d actors and lifecycle survive the save wire" % script)
		if script in [12, 14]:
			var pools: Dictionary = resumed.native_source_context.get(QuestCast.REGION_POOLS, {})
			expect(pools.size() == 88 and pools["pool_rg1_eskorte4"] == [PackedInt32Array([3424, 2570, 3438, 2593, 3433, 2580])],
				"the actual escort initializer survives entry and restore in region %d" % script)
			var outbound := resumed.enter_sector(Vector2i(16, 90), table, code)
			expect(outbound["ok"] and (int(resumed.quest_log.named_variable("DQ_AktivRgn").get("value", 0)) & (1 << 13)) == 0,
				"region %d applies the authored Exit bit reset: %s" % [script, outbound.get("error", "")])
			var inbound := resumed.enter_sector(target, table, code)
			expect(inbound["ok"] and resumed.native_source_context[QuestCast.REGION_POOLS] == pools,
				"reentering region %d keeps escort members: %s" % [script, inbound.get("error", "")])
		if script == 15:
			var rectangles: Array = resumed.native_source_context.get("runtime_base_triggers", [])
			for name: String in ["hetz1_1502", "hetz2_1502"]:
				expect(rectangles.any(func(rectangle: Dictionary) -> bool: return rectangle["name"] == name),
					"region 15 retains the authored multi-sector rectangle " + name)
			expect(resumed.quest_log.script_defined_position("pos_teleport15031") == Vector2i(-2584, -2602),
				"region 15 retains the signed destination operand after reload")
		if script == 7:
			var chest := resumed.region_chest()
			if not expect(chest.get("cell") == Vector2i(5648, 354), "the native Region7 chest survives entry and cold restore"): return
			var outbound := resumed.enter_sector(Vector2i(16, 90), table, code)
			var inbound := resumed.enter_sector(target, table, code)
			expect(outbound["ok"] and inbound["ok"] and resumed.region_chest() == chest,
				"reentry does not recreate the chest or its trigger reference")
		if script == 22:
			var door := resumed.region22_door()
			expect(not door.is_empty() and resumed.sim.interior.state(door["trigger_id"]) == 0x8000,
				"ordinary Region22 arrival publishes the locked door and preserves it through restore")
			if door.is_empty(): continue
			var hero := resumed.registry.get_actor(resumed.player_id)
			hero.native_movement.bind_native_position(Movement.cell_center(Vector2i(4176, 2173)), Vector2.RIGHT)
			hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
			hero.support_ref = 0
			hero.support_layer = 0
			resumed._stamp_native_cell(hero)
			expect(not resumed.request_open_container(door).is_empty(), "an ordinary interaction cannot open the locked door")
			var unlocked: bool = resumed.dialogue_runtime.vm.run(code, 508861, 19, resumed.quest_log)
			if not expect(unlocked and resumed.request_open_container(door).is_empty(), "the original unlock allows the same door interaction"): return
			resumed._complete_container_open()
			expect(resumed.sim.interior.state(door["trigger_id"]) == 1,
				"the unlocked door opens through the ordinary approach consumer")
		if script == 21:
			var members: Array = resumed.native_source_context["groups29968"][5003]
			var outbound := resumed.enter_sector(Vector2i(16, 90), table, code)
			var inbound := resumed.enter_sector(target, table, code)
			expect(outbound["ok"] and inbound["ok"] and resumed.native_source_context["groups29968"][5003] == members,
				"Region21 reentry neither duplicates goblins nor reapplies the group name")
		if script == 26:
			var officer_id := int(resumed.quest_log.entry("res:17708").get("actor_id", 0))
			var outbound := resumed.enter_sector(Vector2i(16, 90), table, code)
			var inbound := resumed.enter_sector(target, table, code)
			expect(outbound["ok"] and inbound["ok"] and inbound["placed"].is_empty() \
				and resumed.quest_log.entry("res:17708").get("actor_id") == officer_id,
				"the original Region26 entry condition prevents another officer and outfit on reentry")
		if script == 13:
			var expected_reference := resumed.native_next_reference
			var alias := resumed.enter_sector(Vector2i(37, 26), table, code)
			expect(alias["ok"] and alias["placed"].is_empty() and resumed.native_next_reference == expected_reference
				and resumed.native_source_context[GameSession.REGION_LIFETIME]["known"].get(30) == 13,
				"a different physical region sharing script13 records discovery without replaying its births")


## Loading an already occupied sector is not a new boundary crossing.
## World creates and binds the source bodies; no view-side spawn/repair helper.
func _restart_lifecycle(install: String, vec: Sacred.Vectoren, code: PackedByteArray) -> void:
	var session := _session(install)
	var entered := session.enter_sector(Vector2i(50, 39), vec, code)
	if not expect(entered["ok"], "installed initial entry: %s" % entered.get("error", "")):
		return
	var born: Array = entered["placed"]
	expect(born.size() == 6, "initial Enter returns its six canonical native births")
	var original_offsets: Array[int] = []
	var enter_proc: Dictionary = vec.procedure("Sector50039Enter")
	for record: Dictionary in ScriptVM.new().decode(code, int(enter_proc["offset"]), int(enter_proc["length"])):
		if int(record["op"]) == ScriptVM.OP_CREATE_NPC:
			original_offsets.append(int(record["offset"]))
	var born_refs: Dictionary = {}
	for index in born.size():
		var entry: Dictionary = born[index]
		var actor := session.registry.get_actor(int(entry["actor_id"]))
		expect(actor != null and session.quest_log.entry(entry["handle"]) == entry,
			"sector placement is its durable canonical declaration/registry identity")
		if actor == null: continue
		expect(actor.native_reference > 16 and not born_refs.has(actor.native_reference)
			and actor.native_runtime["origin"] == "authored" and not actor.native_profile.is_empty()
			and actor.hp == actor.hp_max and actor.hp_max == int(actor.native_profile["hp_max"]),
			"sector body owns its unique native constructor/reference/profile/life")
		born_refs[actor.native_reference] = true
		expect(entry["creation"]["source_offset"] == original_offsets[index]
			and actor.native_runtime["source_offset"] == original_offsets[index],
			"combined Init/Enter preserves actual funkcode provenance")
	var before: Dictionary = session.snapshot()
	var saved_count := session.registry.count()
	expect(saved_count == 7, "installed first entry must create the six actual sector actors")
	var path := "user://_sector_scheduler_check/restart.json"
	expect(SaveStore.save(path, before) == "", "actual sector-populated session writes to disk")
	var restarted := _session(install)
	var reason := restarted.restore(SaveStore.load(path, GameSession.SCHEMA))
	if not expect(reason == "", "fresh session restores sector population: %s" % reason):
		return
	# The first environment frame asks about the player's same sector.
	var continued := restarted.enter_sector(Vector2i(50, 39), vec, code)
	expect(continued["ok"] and not continued["entered"] and continued["placed"].is_empty()
		and restarted.registry.count() == saved_count,
		"fresh load in the saved sector must not duplicate its six Enter actors")
	expect(restarted.registry.next_id() == session.registry.next_id()
		and restarted.native_next_reference == session.native_next_reference,
		"same-sector load must not consume actor/native allocator identities")
	var retained := restarted.snapshot()
	# Keep actual50,40 supported. A framed but semantically invalid authored
	# Fill appended to its Enter is the explicit negative control, after the
	# real Init's trigger declarations and both real Enter rolls.
	var invalid_vec := Sacred.Vectoren.new(install.path_join("bin/type_npc_seraphim"))
	var enter: Dictionary = invalid_vec.procedure("Sector50040Enter")
	var invalid_body := code.slice(int(enter["offset"]), int(enter["offset"]) + int(enter["length"]))
	invalid_body.append_array(_invalid_fill())
	enter["offset"] = code.size()
	enter["length"] = invalid_body.size()
	var invalid_code := code + invalid_body
	var refused := restarted.enter_sector(Vector2i(50, 40), invalid_vec, invalid_code)
	expect(not refused["ok"] and restarted.snapshot() == retained,
		"authored invalid hook refuses before real Init/Enter, Exit or lifecycle effects")
	var retained_hero := restarted.registry.get_actor(restarted.player_id)
	var invalid_states: Array = [null, {}, {"current": null, "visited": [[50, 39]]},
		{"current": [51, 39], "visited": [[50, 39]]},
		{"current": [50, 39], "visited": [[50, 39], [50, 39]]},
		{"current": [50, 39], "visited": [[50, 39], [50, 38]]},
		{"current": [true, 39], "visited": [[true, 39]]},
		{"current": [50.5, 39], "visited": [[50.5, 39]]},
		{"current": [100, 39], "visited": [[100, 39]]}]
	for state: Variant in invalid_states:
		var forged := before.duplicate(true)
		forged["sector_lifecycle"] = state
		expect(restarted.restore(forged) != ""
			and restarted.snapshot() == retained
			and restarted.registry.get_actor(restarted.player_id) == retained_hero,
			"malformed lifecycle refuses before actors/items/quest/world state mutation")
	var missing := before.duplicate(true)
	missing.erase("sector_lifecycle")
	expect(restarted.restore(missing) != "" and restarted.snapshot() == retained,
		"missing lifecycle cannot silently become an empty visit history")
	var old_schema := before.duplicate(true)
	old_schema["schema"] = GameSession.SCHEMA - 1
	expect(restarted.restore(old_schema) != "" and restarted.snapshot() == retained,
		"older saves without durable entry identity must refuse without migration guesses")
	# Installed0,15 has no Init/Enter procedures: absence is valid no-work,
	# unlike the refused hook above, and still represents a real boundary.
	var departure := restarted.enter_sector(Vector2i(0, 15), vec, code)
	expect(departure["ok"], "installed no-work sector is a legitimate departure")
	var after_leave := restarted.registry.count()
	expect(after_leave == saved_count - born.size() and born.all(func(row: Dictionary) -> bool:
		return restarted.registry.get_actor(int(row["actor_id"])) == null),
		"departing retires the six sector-owned actors without retiring the hero")
	var reentered := restarted.enter_sector(Vector2i(50, 39), vec, code)
	expect(reentered["ok"] and restarted.registry.count() == saved_count and reentered["placed"].size() == 6,
		"re-entry replaces the sector-owned population rather than piling it up")
	if not reentered["ok"]: return
	for index in reentered["placed"].size():
		var entry: Dictionary = reentered["placed"][index]
		var actor := restarted.registry.get_actor(int(entry["actor_id"]))
		expect(actor != null and not born_refs.has(actor.native_reference)
			and entry["creation"]["source_offset"] == original_offsets[index]
			and entry["handle"] != born[index]["handle"],
			"NON_UNIQUE reentry keeps provenance but allocates another real lifetime")
	var reentry_snapshot := restarted.snapshot()
	var cold := _session(install)
	expect(cold.restore(reentry_snapshot) == "",
		"replacement population restores into a fresh session")
	var cold_before := cold.snapshot()
	var cold_entered := cold.enter_sector(Vector2i(50, 39), vec, code)
	expect(cold_entered["ok"] and not cold_entered["entered"] and cold.snapshot() == cold_before,
		"cold continue preserves the replacement generation without replay")
	var bellevue := cold.enter_sector(QuestCast.BELLEVUE_SECTOR, vec, code)
	if not expect(bellevue["ok"], "inn door and later NPC births share the staged allocator: %s" % bellevue.get("error", "")):
		return
	var inn: Dictionary = cold.native_source_context.get(QuestCast.BELLEVUE_DOOR_KEY, {})
	if not expect(not inn.is_empty(), "the actual Sector50040Enter creates Door_Pub01"):
		return
	var store := cold.sim.interior.triggers
	expect(store.state(inn["trigger_id"]) == 0
		and store.record(inn["trigger_id"])["ref"] == inn["reference"],
		"birth binds the source trigger without opening it")
	var nav := Walkable.new(cold.sim.interior._world)
	nav.interior = cold.sim.interior
	var window := PathWindow.new(nav)
	var goal := QuestCast.BELLEVUE_THRESHOLD
	var approach := goal + Vector2i.DOWN
	window.track(approach, goal, Vector2i.ZERO)
	expect(window.current_path().is_empty(), "the initial closed doorway is not walkable")
	expect(store.toggle_bellevue_door(inn["trigger_id"], inn["reference"]), "the actual door can be opened")
	window.track(approach, goal, Vector2i.ZERO)
	expect(not window.current_path().is_empty(), "the same window sees the opened threshold without moving the hero")
	var at_inn := cold.snapshot()
	expect(restarted.restore(at_inn) == "" and restarted.native_source_context[QuestCast.BELLEVUE_DOOR_KEY] == inn,
		"cold restore keeps the same authored door identity")
	expect(cold.enter_sector(Vector2i(50, 39), vec, code)["ok"]
		and cold.enter_sector(QuestCast.BELLEVUE_SECTOR, vec, code)["ok"]
		and cold.native_source_context[QuestCast.BELLEVUE_DOOR_KEY] == inn,
		"the installed NON_UNIQUE record does not duplicate the live kind10 at that position")
	_porto_doors(install, restarted, vec, code)


func _porto_doors(install: String, session: GameSession, vec: Sacred.Vectoren, code: PackedByteArray) -> void:
	var north := Vector2i(53, 39)
	var south := Vector2i(53, 40)
	var store := session.sim.interior.triggers
	var refs: Array[int] = []
	var pending_actor := 0
	var pending_door := {}
	var pending_trigger := -1
	var door_word := {}
	for sector in [north, south]:
		var entry := session.enter_sector(sector, vec, code)
		if not expect(entry["ok"], "Porto sector entry: %s" % entry.get("error", "")):
			return
		for door: Array in QuestCast.PORTO_DOORS.values():
			var cell: Vector2i = door[2]
			if cell / Sacred.SECT != sector: continue
			var id := store.script_trigger_at(door[4], 0)
			if not expect(store.has_trigger(id), "authored Porto door has its installed patched trigger"):
				return
			var row := store.record(id)
			expect(row["ref"] > (16 if refs.is_empty() else refs.back()) and row["flags"] == 0x81 and row["state"] == 0,
				"executed Porto door retains a unique real reference without setting the candidate flag")
			refs.append(int(row["ref"]))
		if sector == north:
			# This check supplies a selector operand, not a campaign actor placement.
			var pursuer := ActorState.new()
			pursuer.native_type = 671
			pursuer.native_runtime["class"] = 14
			pursuer.native_movement.positioned = true
			pursuer.native_movement.world_position = Vector2i(183918, 137080)
			var result := session._porto_pursuit_door(pursuer)
			expect(result.get("reference", -1) == 0, "bound but untouched doors are not eligible pursuit targets: %s" % str(result))
			var id := store.script_trigger_at(Vector2i(3426, 2554), 0)
			var row: Dictionary = store._script_records[id - store.count()]
			row["flags"] |= 0x2000
			result = session._porto_pursuit_door(pursuer)
			expect(result.get("reference", 0) == row["ref"] and result.get("event") == 7,
				"eligible door selects its actual reference and event7, not the no-door branch")
			var authored: ActorState
			for id_in_sector: int in session.registry.ids():
				var candidate := session.registry.get_actor(id_in_sector)
				if candidate.native_type in [260, 671] and candidate.native_runtime.get("class") == 14 \
						and Movement.native_cell(candidate.native_movement.world_position) / Sacred.SECT == north:
					authored = candidate
					break
			if not expect(authored != null, "the real northern Porto sector owns a class14 pursuer"): return
			session.cancel_attack(authored.id)
			authored.native_movement.state252 = 4
			authored.native_target_id = session.player_id
			door_word = store.record(id).duplicate(true)
			pending_door = session._initial_pursuit_door(authored)
			if not expect(pending_door.get("reference", 0) == row["ref"] \
					and authored.native_runtime.get("door_target260") == row["ref"] \
					and authored.native_target_id == 0 and authored.native_movement.state252 == 4 \
					and store.record(id) == door_word,
					"event7 replaces the primary actor target with the real closed door reference only"): return
			pending_actor = authored.id
			pending_trigger = id
	expect(refs.size() == 7,
		"both authored Enter batches bind their seven doors")
	var cold := _session(install)
	var slot := "user://_sector_scheduler_check/porto.json"
	if not expect(SaveStore.save(slot, session.snapshot()).is_empty(), "bound Porto doors save to disk"):
		return
	var saved := SaveStore.load(slot, GameSession.SCHEMA)
	var invalid := saved.duplicate(true)
	for state: Dictionary in invalid["actors"]:
		if state["id"] != pending_actor: continue
		var runtime: Dictionary = ActorState.decode_source_data(state["native_source"]["runtime"])
		runtime["door_target260"] = session.native_next_reference
		state["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
		break
	expect(not cold.restore(invalid).is_empty(), "cold restore refuses an unbound door target")
	var error := cold.restore(saved)
	if not expect(error.is_empty(), "Porto door refs cold restore: " + error):
		return
	var retargeted := cold.registry.get_actor(pending_actor)
	if not expect(retargeted != null and retargeted.native_runtime.get("door_target260") == pending_door["reference"],
			"cold restore retains the next-tick source door target"): return
	cold._before_actor_tick(pending_actor)
	if not expect(not retargeted.native_runtime.has("door_target260") and retargeted.native_target_id == 0 \
			and retargeted.native_movement.state252 == 0 and retargeted.native_pursuit.target_xy == pending_door["position"] \
			and cold.sim.interior.triggers.record(pending_trigger) == door_word,
			"next primary consumes the noncreature target, copies XY and leaves the real door unchanged"): return
	expect(cold.enter_sector(north, vec, code)["ok"] and cold.enter_sector(south, vec, code)["ok"],
		"Porto doors survive genuine repeated Enter execution")
	var continued := cold.sim.interior.triggers
	var index := 0
	for door: Array in QuestCast.PORTO_DOORS.values():
		var cell: Vector2i = door[2]
		if cell / Sacred.SECT not in [north, south]: continue
		expect(continued.record(continued.script_trigger_at(door[4], 0))["ref"] == refs[index],
			"cold restore and return preserve the original NON_UNIQUE door binding")
		index += 1
	var road := ActorState.new()
	road.native_type = 76
	road.native_runtime["class"] = 8
	road.native_movement.positioned = true
	road.native_movement.world_position = Movement.cell_center(Vector2i(3426, 2654))
	expect(cold._porto_pursuit_door(road).has("error"), "unentered garrison road does not certify absence")
	if expect(cold.enter_sector(Vector2i(53, 41), vec, code)["ok"], "mounted garrison road enters"):
		expect(cold._porto_pursuit_door(road).get("reference", -1) == 0,
			"class8 query on the censused road admits the true no-door result")
	var vallum := ActorState.new()
	vallum.native_type = 691
	vallum.native_runtime["class"] = 14
	vallum.native_movement.positioned = true
	vallum.native_movement.world_position = Movement.cell_center(Vector2i(3271, 2754))
	expect(cold._porto_pursuit_door(vallum).has("error"), "unentered sector does not certify absence")
	expect(cold.enter_sector(Vector2i(51, 43), vec, code)["ok"]
		and cold._porto_pursuit_door(vallum).get("reference", -1) == 0,
		"the mounted Vallum sector admits its own no-door result after entry")
	var trader_sector := cold.enter_sector(Vector2i(49,43),vec,code)
	if not expect(trader_sector.ok, "the native Porto market sector enters: " + str(trader_sector.get("error"))): return
	var trader_door := cold.porto_door("735")
	var trader_trigger := cold.sim.interior.triggers.script_trigger_at(Vector2i(3198,2799),0)
	expect(not trader_door.is_empty() and trader_door["model"] == 5739
		and trader_door["trigger_id"] == trader_trigger and trader_door["reference"] > 16,
		"the Porto trader entrance has a clickable door bound to its authored threshold")
	var trader: ActorState
	for actor_id: int in cold.registry.ids():
		var actor := cold.registry.get_actor(actor_id)
		if actor.native_runtime.get("source_offset") == 2994004:
			trader = actor
			break
	expect(trader != null and trader.support_layer == 1 and cold._is_merchant(trader),
		"the authored Porto trader uses trade interaction on the authored upper support")
	var market_save := cold.snapshot()
	var market_reload := cold.restore(JSON.parse_string(JSON.stringify(market_save)))
	expect(market_reload.is_empty() and cold.porto_door("735") == trader_door,
		"cold load accepts the market's complete one-door index: " + market_reload)


func _porto_stopped_pursuit(install: String, vec: Sacred.Vectoren, code: PackedByteArray) -> void:
	var session := _session(install)
	if not expect(session.enter_sector(Vector2i(53, 39), vec, code).ok, "reenter northern Porto"): return
	session.sim.walk = Walkable.new(Sacred.World.new(install.path_join("world")))
	session.sim.walk.interior = session.sim.interior
	var binding := session._bind_source_adapters(true)
	if not expect(binding.is_empty(), binding): return
	var actor: ActorState
	for id in session.registry.ids():
		var candidate := session.registry.get_actor(id)
		if candidate.native_type == 260 and candidate.native_runtime.get("class") == 14:
			actor = candidate
			break
	if not expect(actor != null, "northern Porto's authored type260 is present"): return
	var hero := session.registry.get_actor(session.player_id)
	var store := session.sim.interior.triggers
	var trigger := store.script_trigger_at(Vector2i(3426, 2554), 0)
	if not expect(trigger >= store.count(), "Porto door has its authored script trigger"): return
	var door := store._script_records[trigger - store.count()]
	var picked := session.porto_door("771")
	if not expect(not picked.is_empty() and (int(door["flags"]) & 0x2000) == 0,
			"the rendered Porto door record names a live unvisited trigger"): return
	var contact := Movement.cell_center(Vector2i(3426, 2554))
	hero.native_movement.bind_native_position(contact, hero.facing)
	hero.cell = Movement.world_to_cell(contact)
	hero.support_ref = 0
	hero.support_layer = 0
	if not expect(not store.use_porto_door(trigger, door["ref"], actor.native_reference)
			and door["flags"] == 0x81, "a nonplayer cannot mark Porto door eligibility"): return
	for opened in [true, false]:
		var problem := session.request_open_container(picked)
		if not expect(problem.is_empty(), problem): return
		session._complete_container_open()
		if not expect((store.state(trigger) & 1) == int(opened) and door["flags"] == 0x2081,
				"the original player door action toggles state and marks its actual trigger eligible"): return
	for placement: Array in [[actor, Vector2i(3436, 2557)], [hero, Vector2i(3402, 2563)]]:
		var body: ActorState = placement[0]
		var raw := Movement.cell_center(placement[1])
		body.native_movement.bind_native_position(raw, body.facing)
		body.cell = Movement.world_to_cell(raw)
		body.support_ref = 0
		body.support_layer = 0
		session._stamp_native_cell(body)
	var radius := (GameSession.HandMode.body_radius(actor.native_type, actor.native_motion.weapon_mode) \
		+ GameSession.HandMode.body_radius(hero.native_type, hero.native_motion.weapon_mode)) / 2
	var context := session._melee_context(actor, hero)
	var route := NativeRoute.request(actor, hero.native_movement.world_position, session.sim.walk,
		false, session._native_navigation_admission)
	if not expect(not context.has("error") and not context["los"] and route.get("result") == -1
			and (route["endpoint"] - hero.native_movement.world_position).abs().x >= radius + 80,
			"mounted terrain rejects the stopped route's near-target continuation"): return
	# First branch uses eligibility produced by the two player interactions above.
	for eligible in [true, false]:
		if not eligible: door["flags"] = int(door["flags"]) & ~0x2000
		var before := store.record(trigger).duplicate(true)
		actor.native_target_id = hero.id
		actor.native_movement.state252 = 4
		actor.native_movement.substate254 = 2
		actor.native_runtime["secondary"] = 2
		session._tick_native_pursuit(actor, hero, radius, context)
		if not expect(session.error.is_empty() and store.record(trigger) == before
				and actor.native_runtime.get("door_target260", 0) == (door["ref"] if eligible else 0)
				and actor.native_movement.state252 == (4 if eligible else 0),
				"stopped pursuit dispatches event7 only for the eligible actual door: " + session.error): return
		if eligible:
			session._before_actor_tick(actor.id)
			if not expect(not actor.native_runtime.has("door_target260") and actor.native_movement.state252 == 0,
					"the next primary consumes the stopped-route door target"): return


## The Sector49043Enter shop door is the authored layer-1 threshold gating the
## registered trader on support741226/1. An old-writer control rewrites that
## one op8 as NOPs at its authored offsets, exactly the pre-fix drop: its save
## must cold-load unrepaired and acquire the door on an authored
## leave/reentry. --porto-legacy=<route save> repeats the ref0 proof on the
## genuine archived input when supplied.
func _porto_shop_door(install: String, vec: Sacred.Vectoren, code: PackedByteArray) -> void:
	var shop := Vector2i(49, 43)
	var outside := Vector2i(50, 43)
	var door: Array = QuestCast.PORTO_DOORS[2993952]
	var session := _session(install)
	var entry := session.enter_sector(shop, vec, code)
	if not expect(entry.get("ok", false), "Porto shop sector entry: %s" % entry.get("error", "")): return
	var store := session.sim.interior.triggers
	var trigger := store.script_trigger_at(door[4], 0)
	var row: Dictionary = store.record(trigger).duplicate(true)
	if not expect(store.has_trigger(trigger) and trigger >= store.count()
			and int(row["flags"]) == 0x81 and int(row["ref"]) > 16 and int(row["state"]) == 0
			and store.script_trigger_reference("735") == int(row["ref"]),
			"the shop door binds its authored threshold and a real reference"): return
	var reference := int(row["ref"])
	var picked: Dictionary = session.porto_door("735")
	if not expect(picked.get("model") == door[0] and picked.get("trigger_id") == trigger
			and picked.get("reference") == reference and picked.get("cell") == door[2],
			"the ordinary door lookup names the shop door exactly"): return
	# The player open exercises the trigger-name admission, not just the lookup.
	var hero := session.registry.get_actor(session.player_id)
	var contact := Movement.cell_center(door[4])
	hero.native_movement.bind_native_position(contact, hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = 0
	hero.support_layer = 0
	var problem := session.request_open_container(picked)
	if not expect(problem.is_empty(), "the shopper reaches the shop door: " + problem): return
	session._complete_container_open()
	if not expect((store.state(trigger) & 1) == 1 and int(store.record(trigger)["flags"]) == 0x2081,
			"the player open marks the actual shop trigger eligible and open"): return
	# A real leave and reentry keep the live binding, eligibility and open state.
	if not expect(session.enter_sector(outside, vec, code).get("ok", false)
			and session.enter_sector(shop, vec, code).get("ok", false)
			and int(store.record(trigger)["ref"]) == reference
			and int(store.record(trigger)["flags"]) == 0x2081 and (store.state(trigger) & 1) == 1,
			"real leave and reentry keep the live shop door binding and state"): return
	var slot := "user://_sector_scheduler_check/porto-shop.json"
	if not expect(SaveStore.save(slot, session.snapshot()).is_empty(), "the open shop door saves"): return
	var saved := SaveStore.load(slot, GameSession.SCHEMA)
	var cold := _session(install)
	var error := cold.restore(saved)
	if not expect(error.is_empty()
			and cold.porto_door("735").get("reference") == reference
			and int(cold.sim.interior.triggers.record(trigger)["flags"]) == 0x2081
			and (cold.sim.interior.triggers.state(trigger) & 1) == 1,
			"the open shop door cold-restores with its exact reference and state: " + error): return
	hero = cold.registry.get_actor(cold.player_id)
	hero.native_movement.bind_native_position(contact, hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = 0
	hero.support_layer = 0
	problem = cold.request_open_container(cold.porto_door("735"))
	if not expect(problem.is_empty(), "the restored shopper reaches the shop door: " + problem): return
	cold._complete_container_open()
	if not expect((cold.sim.interior.triggers.state(trigger) & 1) == 0
			and int(cold.sim.interior.triggers.record(trigger)["flags"]) == 0x2081,
			"the restored player use closes the shop door again"): return
	# Old-writer control: the pre-fix scheduler dropped the unowned shop op8.
	# Rewrite exactly that one record as 4-byte NOPs in an otherwise
	# byte-identical code, so the old writer runs the real Enter at its
	# authored offsets and no reference is ever allocated for the door.
	var old_code := code.duplicate()
	var old_span := ScriptVM.new().decode(code, 2992394, int(vec.procedure("Sector49043Enter")["length"]))
	var old_length := -1
	for r: Dictionary in old_span:
		if int(r.get("offset", -1)) == 2993952:
			old_length = int(r["length"])
			break
	if not expect(old_length >= 4 and old_length % 4 == 0,
			"the shop record cuts at its authored bounds"): return
	for i in old_length / 4:
		var at := 2993952 + i * 4
		old_code.encode_u16(at, ScriptVM.OP_NOP)
		old_code.encode_u16(at + 2, 4)
	var old_writer := _session(install)
	var old_entry: Dictionary = old_writer.enter_sector(shop, vec, old_code)
	if not expect(old_entry.get("ok", false),
			"the old-writer shop entry runs: %s" % old_entry.get("error", "")): return
	if not expect(old_writer.sim.interior.triggers.script_trigger_reference("735") == 0
			and old_writer.porto_door("735").is_empty(),
			"the old writer leaves the shop trigger installed and unbound"): return
	var old_cold := _session(install)
	error = old_cold.restore(old_writer.snapshot())
	if not expect(error.is_empty(), "an older ref0 shop save cold-loads without repair: " + error): return
	if not expect(old_cold.porto_door("735").is_empty()
			and old_cold.enter_sector(shop, vec, code)["entered"] == false,
			"the restored in-sector shopper does not acquire the door without leaving"): return
	if not expect(old_cold.enter_sector(outside, vec, code).get("ok", false)
			and old_cold.enter_sector(shop, vec, code).get("ok", false)
			and int(old_cold.sim.interior.triggers.script_trigger_reference("735")) > 16
			and not old_cold.porto_door("735").is_empty(),
			"authored leave and reentry after a ref0 restore acquires the door"): return
	var legacy_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--porto-legacy="):
			legacy_path = arg.trim_prefix("--porto-legacy=").simplify_path()
	if legacy_path.is_empty() or not FileAccess.file_exists(legacy_path):
		return # Optional extra proof on the genuine archived route save.
	var legacy: Variant = JSON.parse_string(FileAccess.get_file_as_string(legacy_path))
	# The route save carries a live path window; only the authored Gold mount
	# (walk + path window, as the merchant check cold session) can hold it.
	var legacy_cold := GameSession.new_game(install, Vector2(3191.5, 2800.5))
	legacy_cold.quest_log.bind_runtime(legacy_cold)
	legacy_cold._source_bootstrap = Sacred.Startcode.new(install.path_join("bin/type_npc_seraphim"))
	legacy_cold.dialogue_runtime = preload("res://world/dialogue.gd").new(
		install.path_join("bin/type_npc_seraphim"), legacy_cold.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(legacy is Dictionary
			and preload("res://checks/native_item_fixture.gd").bind(legacy_cold).is_empty()
			and legacy_cold.dialogue_runtime.bootstrap(legacy_cold._source_bootstrap),
			"the archived route save mounts"): return
	legacy_cold.sim.interior._items = legacy_cold._native_items
	legacy_cold.sim.interior._creatures = legacy_cold._native_creatures
	error = legacy_cold.restore(legacy)
	if not expect(error.is_empty(), "the genuine ref0 route save cold-loads unrepaired: " + error): return
	if not expect(legacy_cold.porto_door("735").is_empty()
			and int(legacy_cold.sim.interior.triggers.script_trigger_reference("735")) <= 16,
			"restore leaves the unbound shop door unbound"): return
	if not expect(legacy_cold.enter_sector(shop, legacy_cold.dialogue_runtime.table,
			legacy_cold.dialogue_runtime.code)["entered"] == false
			and legacy_cold.porto_door("735").is_empty(),
			"the restored in-sector shopper does not acquire the door without leaving"): return
	if not expect(legacy_cold.enter_sector(outside, legacy_cold.dialogue_runtime.table,
			legacy_cold.dialogue_runtime.code).get("ok", false)
			and legacy_cold.enter_sector(shop, legacy_cold.dialogue_runtime.table,
				legacy_cold.dialogue_runtime.code).get("ok", false)
			and not legacy_cold.porto_door("735").is_empty(),
			"authored leave and reentry after the genuine ref0 restore acquires the door"): return

func _session(install: String) -> GameSession:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	session.quest_log.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session._source_bootstrap = Sacred.Startcode.new(dir)
	expect(session.dialogue_runtime.bootstrap(session._source_bootstrap),
		"installed passive bootstrap declarations bind the canonical script owner")
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var definitions := Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	session.sim.interior = Interior.new(world, statics,
		Interior.Triggers.new(install.path_join("world/triggers.pak")), definitions, creatures)
	var hero := session.registry.get_actor(session.player_id)
	session.sim.interior.place_focus(hero.cell, 1, 1)
	hero.support_ref = session.sim.interior.support_ref()
	hero.support_layer = session.sim.interior.support_layer()
	return session

func _invalid_fill() -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(9)
	bytes.encode_u16(0, ScriptVM.OP_FILL_SECTOR)
	bytes.encode_u16(2, 9)
	bytes[4] = 2
	bytes.encode_s32(5, 511)
	return bytes
