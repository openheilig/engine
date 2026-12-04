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
		"sector exit retires the six original actors")
	var reentered := restarted.enter_sector(Vector2i(50, 39), vec, code)
	expect(reentered["ok"] and restarted.registry.count() == saved_count and reentered["placed"].size() == 6,
		"sector re-entry replaces rather than accumulates NPCs")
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
		"cold continue preserves one generation without replay")


func _session(install: String) -> GameSession:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	session.quest_log.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	expect(session.dialogue_runtime.bootstrap(Sacred.Startcode.new(dir)),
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
