extends "res://checks/check.gd"
## Actual selected-class Init + Enter: owned content, real world admission,
## registry creation and JSON continuation, never a synthetic population pass.
const Triggers := preload("res://formats/triggers.gd")
const Fill := preload("res://world/fill_sector.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error == "", session.error):
		finish(1)
		return
	_bind_source_owner(session, install)
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var triggers := Triggers.new(install.path_join("world/triggers.pak"))
	session.sim.interior = Interior.new(world, statics, triggers, session._native_items, session._native_creatures)
	var dir := install.path_join("bin/type_npc_seraphim")
	var vec := Sacred.Vectoren.new(dir)
	var code := FileAccess.get_file_as_bytes(dir.path_join("funkcode.bin"))
	var proc := vec.procedure("Sector50040Enter")
	var vm := ScriptVM.new()
	var penalty := vec.proc_at(vec.dynamic_region(1)["penalty"][1])
	var penalties := vm.decode(code, penalty["offset"], penalty["length"]).filter(
		func(record: Dictionary) -> bool: return record["op"] == ScriptVM.OP_GOLD)
	if not expect(not penalties.is_empty(), "the mounted dynamic penalty includes a gold debit"):
		finish(1)
		return
	var original_gold := session.hero_gold
	session.hero_gold = 70
	var debit := vm.prepare_records([penalties[0]], session.quest_log)
	expect(debit["ok"] and session.hero_gold == 70 and vm.run_prepared(debit["records"], session.quest_log)
		and session.hero_gold == 0, "the mounted default-Hero penalty cannot overdraw the wallet")
	var credit: Dictionary = penalties[0].duplicate()
	credit["args"] = [[1, "HERO"], [11, 100]]
	session.hero_gold = 0x7ffffff0
	var award := vm.prepare_records([credit], session.quest_log)
	expect(award["ok"] and vm.run_prepared(award["records"], session.quest_log)
		and session.hero_gold == 0x7ffffffe, "explicit hero credits saturate at the retail wallet limit")
	session.hero_gold = original_gold
	var records := vm.decode(code, int(proc["offset"]), int(proc["length"]))
	var fills: Array[Dictionary] = []
	for record: Dictionary in records:
		if int(record["op"]) == ScriptVM.OP_FILL_SECTOR:
			fills.append(record)
	expect(fills.size() == 2, "actual Enter has two separately executed FillSector records")
	for record: Dictionary in fills:
		expect(Fill.validate(record["args"]) == "", "actual count/type triples decode without scalar loss")
	session.ambient.rng_state = 1
	var admission_host := QuestCast.new()
	admission_host.bind_runtime(session)
	admission_host.source_sector = Vector2i(50, 40)
	var initial: Dictionary = vec.procedure("Sector50040Init")
	var entry_code := code.slice(int(initial["offset"]), int(initial["offset"]) + int(initial["length"])) \
		+ code.slice(int(proc["offset"]), int(proc["offset"]) + int(proc["length"]))
	var prepared := vm.prepare(entry_code, 0, entry_code.size(), admission_host, Sacred.SectorScheduler.SKIP_OPS)
	if not expect(prepared.get("ok", false) and session.ambient.rng_state == 1, "combined hook admission consumes only its independent RNG shadow"):
		finish(1)
		return
	var expected_rng := 1
	for record: Dictionary in prepared["records"]:
		if record.has("ambient_plan"):
			expected_rng = int(record["ambient_plan"]["rng_state"])
	var result := session.enter_sector(Vector2i(50, 40), vec, code)
	if not expect(result.get("ok", false), str(result.get("error", "entry refused"))):
		finish(1)
		return
	# Authored CreateNPC births now also draw from the shared RNG (provisional, parity-ledger),
	# so the post-entry state is past the staged ambient plan, never before it.
	expect(expected_rng != 1 and session.ambient.rng_state != 1, "real entry commits the staged ambient rolls")
	var source_class := session._native_creatures.class_of(516)
	var multiplier := session._native_balance.f32(2432 if source_class in [3, 6, 4] else 2440)
	var settings: Array = records[0]["args"]
	var raw_count: Vector3i = fills[0]["args"][1][1]
	var count_low := mini(raw_count.x, raw_count.y)
	var percent := int(settings[0][1])
	count_low = int(count_low * (100 + int(percent / 2)) / 100)
	var requested := maxi(1, int(count_low * multiplier)) * 2
	var born: int = session.ambient.actors.size()
	expect(born == requested, "both actual source rolls retain their independently admitted population")
	var owned_placements: Array = result["placed"].filter(func(entry: Dictionary) -> bool:
		var placed := session.registry.get_actor(int(entry.get("actor_id", 0)))
		return placed != null and placed.native_runtime.get("origin", "") == "ambient")
	expect(owned_placements.size() == born, "entry exposes every owned ambient birth through existing actor identities")
	var cache: Dictionary = session.ambient.sectors[Vector2i(50, 40)]
	expect(cache["timestamp_ms"] == 0 and cache["retained"].is_empty(), "births never stamp or append exit cache; second roll is not deduplicated")
	expect(cache["spawn_count_percent"] == (int(settings[0][1]) & 0xffff) \
		and cache["spawn_level_low"] == (int(settings[1][1]) & 0xffff) \
		and cache["spawn_level_high"] == (int(settings[2][1]) & 0xffff), "actual SpawnValues updates durable native environment words")
	for source: Dictionary in session.ambient.actors:
		var actor: ActorState = session.registry.get_actor(int(source["actor_id"]))
		expect(actor != null and actor.native_type in [516, 592, 593], "actual birth owns its native species variant")
		if actor == null:
			continue
		expect(actor.hp > 0 and actor.hp == actor.hp_max, "born life is initialized from recomputed native maximum")
		expect(actor.native_movement.ready() and actor.native_motion != null, "born body binds actual ordinary movement and motion profile")
		expect(session.sim.interior.support_is_valid(actor.support_ref, actor.support_layer), "birth initializes real authored support identity")
		expect(source["level"] >= 1 and source["alert"] == 100 and source["membership"] == 0, "birth retains source level, alert and nonhostile membership")
	var saved := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(saved))) == "" and session.snapshot() == saved, "JSON restore preserves ambient actors, RNG, clocks and sector/cache source state")
	var before := session.snapshot()
	var invalid := saved.duplicate(true)
	invalid["ambient_source"]["rng_state"] = 0
	var hero := session.registry.get_actor(session.player_id)
	expect(session.restore(invalid) != "" and session.snapshot() == before and session.registry.get_actor(session.player_id) == hero, "invalid ambient restore refuses atomically before actor/world mutation")
	var host := QuestCast.new()
	host.bind_runtime(session)
	host.source_sector = Vector2i(50, 40)
	var init := vec.procedure("Sector50040Init")
	var unsupported := code.slice(int(init["offset"]), int(init["offset"]) + int(init["length"])) + _type_record(511)
	var raw_before := triggers.snapshot_script_triggers()
	var ambient_before: Dictionary = session.ambient.snapshot()
	expect(not vm.run(unsupported, 0, unsupported.size(), host, Sacred.SectorScheduler.SKIP_OPS) and vm.refused_op == 51 \
		and triggers.snapshot_script_triggers() == raw_before and session.ambient.snapshot() == ambient_before,
		"inapplicable leader form refuses combined hook before trigger/RNG/source mutation")
	var exit := session.enter_sector(Vector2i(50, 39), vec, code)
	expect(exit.get("ok", false), "genuine departure executes source exit snapshot lifecycle")
	var return_entry := session.enter_sector(Vector2i(50, 40), vec, code)
	expect(return_entry.get("ok", false) and not return_entry.get("first", true), "actual reentry executes Enter without replaying Init declarations")
	var continued := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(continued))) == "" and session.snapshot() == continued, "source exit/Enter continuation remains durable")
	_observational_age_boundary(session)
	_declaration_capacity_boundary(install, vec, code, world, statics)
	_entry_capacity_boundary(session, vec, code, int(requested / 2))
	_deer_sector(install, vec, code, world, statics)
	_life_skill_restore(install, world, statics)
	finish()

func _life_skill_restore(install: String, world: Sacred.World, statics: Sacred.Statics) -> void:
	# Actual FillSector constructor from authored operands, not forced actor HP.
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	_bind_source_owner(session, install)
	var interior := Interior.new(world, statics, Triggers.new(install.path_join("world/triggers.pak")),
		session._native_items, session._native_creatures)
	session.sim.interior = interior
	var sector := Vector2i(50, 40)
	var position := Vector2i(-1, 0)
	for y in range(2560, 2624):
		for x in range(3200, 3264):
			var cell := Vector2i(x, y)
			if interior.ambient_admit(cell, true, 224) and interior.ambient_admit(cell, false, 224):
				position = cell
				break
		if position.x >= 0: break
	if not expect(position.x >= 0 and session.set_spawn_values(sector, Vector3i(100, 0, 50)),
			"the owned sector has an admitted ambient cell and level capacity"):
		return
	session.ambient.rng_state = 1
	var filled := session.fill_ambient([[2, 224], [4, Vector3i(position.x, position.y, 0)]],
		sector, Vector3i(0, 6, 6))
	if not expect(filled.get("ok", false) and filled["placed"].size() == 1,
			"real FillSector creates the authored type224 control: " + str(filled.get("error", ""))):
		return
	var id := int(filled["placed"][0]["actor_id"])
	var actor := session.registry.get_actor(id)
	if not expect(actor != null and actor.hp == 239 and actor.hp_max == 239 \
			and actor.native_runtime["level"] == 7, "level7 type224 starts with the retained original 239 HP"):
		return
	var old := session.snapshot()
	var packet: Dictionary = old["actors"].filter(func(row: Dictionary) -> bool: return row["id"] == id)[0]
	packet["hp"] = 205
	packet["hp_max"] = 219
	var cached: Dictionary = ActorState.decode_source_data(packet["native_source"]["profile"])
	cached["hp_max"] = 219
	packet["native_source"]["profile"] = var_to_bytes(cached).hex_encode()
	var runtime: Dictionary = ActorState.decode_source_data(packet["native_source"]["runtime"])
	runtime["hp_cache"] = 206
	packet["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
	old["ambient_source"]["actors"][0]["life1232"] = 205
	var restored := session.restore(JSON.parse_string(JSON.stringify(old)))
	if not expect(restored.is_empty(), "the historical ambient cache roundtrips: " + restored): return
	actor = session.registry.get_actor(id)
	expect(actor.hp == 205 and actor.hp_max == 239 and actor.native_runtime["hp_cache"] == 206,
		"restore corrects only maximum life and keeps source-observed wounds")
	var canonical := session.snapshot()
	packet["hp_max"] = 220
	expect(not session.restore(old).is_empty() and session.snapshot() == canonical,
		"nonhistorical maximum still refuses before mutation")
	expect(session.restore(canonical).is_empty() and session.snapshot() == canonical,
		"corrected ambient life survives the next unchanged resave")


func _deer_sector(install: String, vec: RefCounted, code: PackedByteArray,
		world: RefCounted, statics: RefCounted) -> void:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error == "", session.error):
		return
	_bind_source_owner(session, install)
	session.sim.interior = Interior.new(world, statics,
		Triggers.new(install.path_join("world/triggers.pak")),
		session._native_items, session._native_creatures)
	session.ambient.rng_state = 1
	var result := session.enter_sector(Vector2i(54, 40), vec, code)
	if not expect(result.get("ok", false), "owned deer sector must execute both source rolls: " + str(result.get("error", ""))):
		return
	# Distinct source profiles: red deer has Armour; the two deer definitions
	# have no skills and different attributes. None inherits rabbit flags/rates.
	for type: int in [530, 531, 532]:
		var profile := session._ambient_profile(type, 1)
		if not expect(not profile.has("error"), str(profile.get("error", ""))):
			continue
		var skills: Array = profile["skills"]
		expect(skills.size() == (1 if type == 530 else 0),
			"deer profile keeps its own source skill ownership")
	for source: Dictionary in session.ambient.actors:
		var actor := session.registry.get_actor(int(source["actor_id"]))
		expect(actor != null and actor.hp == actor.hp_max and actor.hp > 0,
			"actual population commits initialized life to its authoritative body")
		if actor == null or actor.native_type not in [530, 531, 532]:
			continue
		var speeds := session._native_creatures.speed(actor.native_type)
		expect(actor.native_movement.walk_speed == speeds.x and actor.native_movement.run_speed == speeds.y,
			"deer uses its positive authored speeds rather than rabbit/default fallback")
		expect((int(source["flags500"]) & 0x01000040) == 0x40,
			"deer retains its source creator bit without rabbit constructor flags")
	var saved := session.snapshot()
	var identities := session.registry.ids()
	expect(session.restore(JSON.parse_string(JSON.stringify(saved))) == ""
		and session.snapshot() == saved and session.registry.ids() == identities,
		"real deer population survives JSON continuation without species refusal or rebirth")
	var exit := session.enter_sector(Vector2i(53, 40), vec, code)
	expect(exit.get("ok", false), "ordinary departure retains deer through the source exit lifecycle")
	var after_exit := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(after_exit))) == ""
		and session.snapshot() == after_exit,
		"dormant deer population preserves its unique sector ownership on restore")

func _observational_age_boundary(session: GameSession) -> void:
	session._exit_ambient_sector(Vector2i(50, 40))
	var cache: Dictionary = session.ambient.sectors[Vector2i(50, 40)]
	if not expect(not cache["retained"].is_empty(), "owned departure provides a real retained population for age inspection"):
		return
	var respawn: float = session._native_balance.f32(1956, NAN)
	if not expect(is_finite(respawn) and respawn > 0, "age boundary uses owned Respawn"):
		return
	var original_clock: int = session.ambient.clock_ms
	var timestamp: int = cache["timestamp_ms"]
	var ids: Array = cache["retained"].duplicate()
	for age: int in [maxi(0, int(ceil(respawn * 1000.0)) - 1), int(ceil(respawn * 1000.0)), int(ceil(respawn * 1000.0)) + 1000]:
		session.ambient.clock_ms = (timestamp + age) & 0xffffffff
		var source_before: Dictionary = session.ambient.snapshot()
		var count_before := session.registry.count()
		var watermark := session.registry.next_id()
		var references: Array[ActorState] = []
		for id: int in ids:
			references.append(session.registry.get_actor(id))
		var first := session.snapshot()
		expect(session.snapshot() == first and session.ambient.snapshot() == source_before \
			and session.registry.count() == count_before and session.registry.next_id() == watermark,
			"snapshot inspection around owned Respawn is observational, not native writer expiry")
		for index in ids.size():
			expect(session.registry.get_actor(ids[index]) == references[index] \
				and not session.ambient_actor_active(ids[index]), "aged retained actor identity and dormancy survive inspection")
	session.ambient.clock_ms = original_clock
	session._restore_ambient_sector(Vector2i(50, 40))
	# Restored active bodies can leave their original V while wandering.
	# Their next source Exit must transfer, not duplicate, ownership.
	var moved := session.registry.get_actor(int(ids[0]))
	var original_cell := moved.cell
	moved.cell = Vector2(3236.5, 2511.5)
	moved.native_movement.bind_position(moved.cell, moved.facing)
	session._exit_ambient_sector(Vector2i(50, 39))
	var destination: Dictionary = session.ambient.sectors[Vector2i(50, 39)]
	expect(not cache["retained"].has(moved.id) and destination["retained"].has(moved.id) \
		and not session.ambient_actor_active(moved.id), "wandering source Exit gives a dormant actor exactly one cache owner")
	session._restore_ambient_sector(Vector2i(50, 39))
	moved.cell = original_cell
	moved.native_movement.bind_position(moved.cell, moved.facing)
	session._exit_ambient_sector(Vector2i(50, 40))
	session._restore_ambient_sector(Vector2i(50, 40))

func _entry_capacity_boundary(session: GameSession, vec: Sacred.Vectoren, code: PackedByteArray, first_births: int) -> void:
	expect(session.enter_sector(Vector2i(50, 39), vec, code).get("ok", false), "capacity fixture leaves through actual source entry lifecycle")
	var cache: Dictionary = session.ambient.sectors[Vector2i(50, 40)]
	cache["timestamp_ms"] = 0
	cache["retained"].clear()
	session.ambient.last_region = 0xffffffff
	session.ambient.rng_state = 1
	var source: Dictionary = session.ambient.actors[0]
	var old_actor := session.registry.get_actor(int(source["actor_id"]))
	old_actor.cell = Vector2(3236.5, 2511.5)
	old_actor.native_movement.bind_position(old_actor.cell, old_actor.facing)
	old_actor.flags |= ActorState.FLAG_ALIVE
	var ceiling := ActorRegistry.MAX_ACTORS - first_births - 1
	while session.registry.count() < ceiling:
		session.registry.spawn(516, Vector2(3201.5, 2497.5), 10, 10)
	expect(session.registry.count() + first_births <= ActorRegistry.MAX_ACTORS \
		and session.registry.count() + first_births * 2 > ActorRegistry.MAX_ACTORS,
		"capacity fixture admits the first actual roll but not both")
	var references: Dictionary = {}
	for id: int in session.registry.ids():
		references[id] = session.registry.get_actor(id)
	var before := session.snapshot()
	var watermark := session.registry.next_id()
	var result := session.enter_sector(Vector2i(50, 40), vec, code)
	expect(not result.get("ok", false) and session.snapshot() == before \
		and session.registry.next_id() == watermark and session.ambient_actor_active(old_actor.id),
		"whole-entry capacity refusal leaves old activity, lifecycle, triggers, ENV, cache, quest state and RNG untouched")
	for id: int in references:
		expect(session.registry.get_actor(id) == references[id], "capacity refusal retains each ActorState object")

func _declaration_capacity_boundary(install: String, vec: Sacred.Vectoren, code: PackedByteArray,
		world: Sacred.World, statics: Sacred.Statics) -> void:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	_bind_source_owner(session, install)
	session.sim.interior = Interior.new(world, statics, Triggers.new(install.path_join("world/triggers.pak")),
		session._native_items, session._native_creatures)
	var entry: Dictionary = vec.procedure("Sector50039Enter")
	var records := ScriptVM.new().decode(code, int(entry["offset"]), int(entry["length"]))
	var declarations := 0
	for record: Dictionary in records:
		if int(record["op"]) == ScriptVM.OP_CREATE_NPC:
			declarations += 1
	if not expect(declarations > 1, "owned initial Enter supplies its actual actor admissions"):
		return
	while session.registry.count() < ActorRegistry.MAX_ACTORS - declarations + 1:
		session.registry.spawn(516, Vector2(3201.5, 2497.5), 10, 10)
	var hero := session.registry.get_actor(session.player_id)
	var before := session.snapshot()
	var watermark := session.registry.next_id()
	var result := session.enter_sector(Vector2i(50, 39), vec, code)
	expect(not result.get("ok", false) and session.snapshot() == before \
		and session.registry.get_actor(session.player_id) == hero and session.registry.next_id() == watermark,
		"actual Init ENV and Enter declarations refuse together before exceeding the registry ceiling")

## A departure through the opening sector now executes its actual native
## CreateNPC births in the durable script owner, not a disposable local cast.
func _bind_source_owner(session: GameSession, install: String) -> void:
	session.quest_log.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	expect(session.dialogue_runtime.bootstrap(Sacred.Startcode.new(dir)),
		"sector checks bind actual bootstrap declarations/resources before live source births")

func _type_record(type: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(9)
	bytes.encode_u16(0, 51)
	bytes.encode_u16(2, 9)
	bytes[4] = 2
	bytes.encode_s32(5, type)
	return bytes
