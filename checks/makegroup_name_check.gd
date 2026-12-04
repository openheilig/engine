extends "res://checks/check.gd"
## One bounded live name consumer of opcode 115 (MakeGroup): do the reached
## Sector*Enter declarations name real ambient births through actor_label,
## scoped to one admission boundary, with cold-save provenance that refuses a
## forged name? Witness: mounted Sector66027Enter declares type 266 as
## res:17557 "Evil Magician"; its FillSector also births type 99, which no
## declaration reaches.
## Limit: restore validates CONSISTENCY with the mounted tree (procedure,
## record, first match, fill, rectangle, visited sector, ambient source
## membership) -- it is not authentication; a forger who constructs a whole
## alternative consistent reality cannot be distinguished by these rules.
## godot --headless --path . --script res://checks/makegroup_name_check.gd
const Triggers := preload("res://formats/triggers.gd")
const Fill := preload("res://world/fill_sector.gd")
const WITNESS := Vector2i(66, 27)
const NAMED_TYPES := [264, 265, 266, 267, 268, 269, 270, 271, 258]
const NAME_RES := 17557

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
	var vec := Sacred.Vectoren.new(install.path_join("bin/type_npc_seraphim"))
	var code := FileAccess.get_file_as_bytes(install.path_join("bin/type_npc_seraphim/funkcode.bin"))
	if not _witness_entry(session, vec, code):
		finish(1)
		return
	_cold_save(session, vec, code)
	_no_leakage(session, vec, code)
	_admission_scope(install, vec, code)
	_resident_batch(install, vec, code)
	finish()


func _bind_source_owner(session: GameSession, install: String) -> void:
	session.quest_log.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	expect(session.dialogue_runtime.bootstrap(Sacred.Startcode.new(dir)),
		"the name check binds actual bootstrap declarations/resources before live source births")
	session.sim.interior = Interior.new(Sacred.World.new(install.path_join("world")),
		Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak"))),
		Triggers.new(install.path_join("world/triggers.pak")), session._native_items, session._native_creatures)


## Real preparation/birth: the enter runs Init+Enter, the FillSector births,
## and actor_label -- the enemy-hover label -- resolves the name resource.
func _witness_entry(session: GameSession, vec: Sacred.Vectoren, code: PackedByteArray) -> bool:
	session.ambient.rng_state = 1
	var result := session.enter_sector(WITNESS, vec, code)
	if not expect(result.get("ok", false), str(result.get("error", "witness entry refused"))):
		return false
	var witness: Dictionary = {}
	var by_type := {}
	var magicians: Array[ActorState] = []
	var unscoped: Array[ActorState] = []
	for source: Dictionary in session.ambient.actors:
		var actor: ActorState = session.registry.get_actor(int(source["actor_id"]))
		if actor == null:
			continue
		by_type[int(actor.native_type)] = int(by_type.get(int(actor.native_type), 0)) + 1
		if int(actor.native_type) in NAMED_TYPES:
			magicians.append(actor)
			witness = actor.native_runtime
		else:
			unscoped.append(actor)
			if not expect(not actor.native_runtime.has("script_name_resource"),
					"undeclared type %d keeps the default label" % int(actor.native_type)):
				return false
	# Deterministic with rng_state 1: one type-266 birth, five type-99 births.
	expect(by_type == {266: 1, 99: 5, 515: 2, 590: 1, 514: 4, 513: 3},
		"name staging consumes no RNG: the source rolls are unchanged")
	if not expect(magicians.size() == 1, "the witness entry births exactly one declared type"):
		return false
	expect(session.actor_label(magicians[0]) == "Evil Magician",
		"actor_label resolves the mounted 266/17557 birth name")
	expect(int(witness["script_name_resource"]) == NAME_RES and witness["name_proc"] == "Sector66027Enter",
		"the named birth carries its exact source procedure")
	var enter: Dictionary = vec.procedure("Sector66027Enter")
	var records: Array[Dictionary] = ScriptVM.new().decode(code, int(enter["offset"]), int(enter["length"]))
	var fill_offset := -1
	var fill_bounds := Rect2i()
	for record: Dictionary in records:
		if int(record["op"]) != 51 or fill_offset >= 0:
			continue
		var population: Array[int] = []
		for type: int in Fill.population_types(record["args"]):
			population.append(type)
		if population.has(266):
			fill_offset = int(record["offset"])
			fill_bounds = Fill.bounds(record["args"], WITNESS)
	expect(int(witness["name_offset"]) == int(enter["offset"]) + 379,
		"the named birth carries its exact source record offset")
	expect(fill_offset >= 0 and int(witness["name_fill"]) == fill_offset,
		"the named birth carries its exact owning Fill record")
	expect((witness["name_cell"] is Vector2i) and fill_bounds.has_point(witness["name_cell"]),
		"the named birth carries its immutable birth cell inside the Fill rectangle")
	expect(session.group_name_text(NAME_RES) == "Evil Magician" and session.group_name_text(424242).is_empty(),
		"only resolvable numeric res ids become names")
	for actor: ActorState in unscoped:
		if int(actor.native_type) == 99:
			expect(session.actor_label(actor) == session.definition_label(99)
				and session.actor_label(actor) != "Evil Magician",
				"a birth type without a scoped definition keeps its default label")
	return true


## Exact cold save: the provenance re-derives from the mounted tree, and a
## forged number -- including a REAL name copied from another origin --
## refuses atomically without partial change.
func _cold_save(session: GameSession, vec: Sacred.Vectoren, code: PackedByteArray) -> void:
	var saved := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(saved))) == "" and session.snapshot() == saved,
		"JSON continuation preserves the named ambient birth and its provenance")
	var named := _named_runtime(saved)
	var twin := _twin_sector(vec, code)
	if not expect(not named.is_empty() and not twin.is_empty(),
			"the save carries one named birth and the mount a same-shape unvisited twin sector"):
		return
	_reforge(session, saved, named,
		func(rt): rt["script_name_resource"] = 17554,
		"a wrong res id is refused without partial change")
	_reforge(session, saved, named,
		func(rt): rt["name_offset"] = int(vec.procedure("Sector66027Enter")["offset"]) + 19,
		"another sector record's offset is refused without partial change")
	_reforge(session, saved, named,
		func(rt): rt["name_proc"] = "Sector50039Enter",
		"another procedure is refused without partial change")
	_reforge(session, saved, named,
		func(rt): rt.erase("name_offset"),
		"an erased provenance half is refused without partial change")
	_reforge(session, saved, named,
		func(rt): rt.erase("script_name_resource"),
		"an erased name with provenance present is refused without partial change")
	_reforge(session, saved, named,
		func(rt): rt["script_name_resource"] = str(NAME_RES),
		"a coercible string name is refused without partial change")
	_reforge(session, saved, named,
		func(rt): rt["name_fill"] = int(named["name_fill"]) + 4,
		"a non-record fill offset is refused without partial change")
	_reforge(session, saved, named,
		func(rt): rt["name_cell"] = named["name_cell"] + Vector2i(64, 0),
		"a birth cell outside its fill rectangle is refused without partial change")
	# A type-99 actor relabeled with the named birth's complete, genuine quintet.
	var target := {}
	for actor: Dictionary in saved["actors"]:
		if int(actor.get("native_type", -1)) == 99:
			target = ActorState.decode_source_data(actor["native_source"]["runtime"])
			break
	var relabel := func(rt: Dictionary) -> void:
		for field in ["script_name_resource", "name_offset", "name_proc", "name_fill", "name_cell"]:
			rt[field] = named[field]
	if expect(not target.is_empty(), "the save carries an unnamed type-99 birth to relabel"):
		_reforge(session, saved, target, relabel,
			"a real name copied onto an unrelated live actor is refused without partial change")
	# A fully mount-consistent quintet from a same-shape sector the save never
	# entered: only the visited gate can refuse it.
	var detwin := func(rt: Dictionary) -> void:
		rt["name_proc"] = "Sector67027Enter"
		rt["name_offset"] = twin["decl"]
		rt["name_fill"] = twin["fill"]
		rt["name_cell"] = twin["bounds"].position + Vector2i.ONE
	_reforge(session, saved, named, detwin,
		"a real unvisited-sector name record is refused without partial change")
	var as_int := func(rt: Dictionary) -> void:
		rt["name_proc"] = 27
	_reforge(session, saved, named, as_int,
		"a coerced integer procedure name is refused without partial change")
	var as_string_name := func(rt: Dictionary) -> void:
		rt["name_proc"] = StringName("Sector66027Enter")
	_reforge(session, saved, named, as_string_name,
		"a StringName procedure name is refused as not the authored string")


## The single named birth's runtime in a save.
func _named_runtime(saved: Dictionary) -> Dictionary:
	for actor: Dictionary in saved["actors"]:
		var runtime: Variant = ActorState.decode_source_data(actor["native_source"]["runtime"])
		if runtime is Dictionary and runtime.has("script_name_resource"):
			return runtime
	return {}


## Apply one forged runtime and require an atomic refusal.
func _reforge(session: GameSession, saved: Dictionary, target: Dictionary,
		mutate: Callable, message: String) -> void:
	var bad := saved.duplicate(true)
	var touched := 0
	for actor: Dictionary in bad["actors"]:
		var runtime: Variant = ActorState.decode_source_data(actor["native_source"]["runtime"])
		if runtime is Dictionary and runtime == target:
			mutate.call(runtime)
			actor["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
			touched += 1
	if not expect(touched == 1, "the forge reaches exactly one actor"):
		return
	var before := session.snapshot()
	var hero := session.registry.get_actor(session.player_id)
	expect(session.restore(JSON.parse_string(JSON.stringify(bad))) != "" and session.snapshot() == before
		and session.registry.get_actor(session.player_id) == hero, message)


## A mounted sector with the witness's exact shape (266/17557 declaration plus
## a 266 fill) that this session never enters.
func _twin_sector(vec: Sacred.Vectoren, code: PackedByteArray) -> Dictionary:
	var enter: Dictionary = vec.procedure("Sector67027Enter")
	var records: Array[Dictionary] = ScriptVM.new().decode(code, int(enter["offset"]), int(enter["length"]))
	var decl := -1
	var fill := -1
	var bounds := Rect2i()
	for record: Dictionary in records:
		if int(record["op"]) == 115 and decl < 0:
			var parsed: Dictionary = ScriptVM.make_group_declaration(record["args"])
			if not parsed.is_empty() and (parsed["types"] as PackedInt32Array).has(266) \
					and int(parsed["name_res"]) == NAME_RES:
				decl = int(record["offset"])
		elif int(record["op"]) == 51 and fill < 0:
			var population: Array[int] = []
			for type: int in Fill.population_types(record["args"]):
				population.append(type)
			if population.has(266):
				fill = int(record["offset"])
				bounds = Fill.bounds(record["args"], Vector2i(67, 27))
	if decl < 0 or fill < 0:
		return {}
	return {"decl": decl, "fill": fill, "bounds": bounds}


## The declarations are scoped to one admission boundary: the next real enter
## starts with an empty group scratch, and its births stay unnamed.
func _no_leakage(session: GameSession, vec: Sacred.Vectoren, code: PackedByteArray) -> void:
	session.ambient.rng_state = 1
	var second := session.enter_sector(Vector2i(80, 68), vec, code)
	if not expect(second.get("ok", false), str(second.get("error", "second entry refused"))):
		return
	for entry: Dictionary in second.get("placed", []):
		var actor: ActorState = session.registry.get_actor(int(entry.get("actor_id", 0)))
		expect(actor == null or actor.native_runtime.get("origin", "") != "ambient"
			or not actor.native_runtime.has("script_name_resource"),
			"no declaration survives into the next sector entry's births")


func _resident_batch(install: String, vec: Sacred.Vectoren, code: PackedByteArray) -> void:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	_bind_source_owner(session, install)
	session.ambient.rng_state = 1
	# Both sectors name type 284 identically; only the second declaration can own its birth.
	var phases: Array[Dictionary] = [
		{"sector": Vector2i(47, 42), "name": "Enter"}, {"sector": Vector2i(47, 44), "name": "Enter"}]
	var result := session._run_sector_phases(phases, vec, code, session.quest_log, ScriptVM.new())
	if not expect(result["ok"], str(result.get("error", "resident Enter batch refused"))): return
	var witnessed := false
	for id in session.registry.ids():
		var actor := session.registry.get_actor(id)
		var rt := actor.native_runtime
		if actor.native_type == 284 and rt.get("name_proc") == "Sector47044Enter":
			witnessed = true
			expect(rt.get("name_offset") == 3025155 and rt.get("name_fill") == 3025206,
				"second Enter birth uses its own MakeGroup offset, not the first sector's")
	expect(witnessed, "the second Enter produced a named type-284 birth")


## The same seam at plan level, on real mounted records: a fresh admission
## pass stages no declarations, and the FIRST declaration containing the type
## shadows later named ones even when it carries no name.
func _admission_scope(install: String, vec: Sacred.Vectoren, code: PackedByteArray) -> void:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error == "", session.error):
		return
	_bind_source_owner(session, install)
	var enter: Dictionary = vec.procedure("Sector66027Enter")
	var records: Array[Dictionary] = ScriptVM.new().decode(code, int(enter["offset"]), int(enter["length"]))
	var decl := {}
	var fill := {}
	var spawn := {}
	for record: Dictionary in records:
		if int(record["op"]) == 100:
			spawn = record
		elif int(record["op"]) == 51 and fill.is_empty():
			fill = record
		elif int(record["op"]) == 115 and decl.is_empty():
			var parsed: Dictionary = ScriptVM.make_group_declaration(record["args"])
			if not parsed.is_empty() and (parsed["types"] as PackedInt32Array).has(266) \
					and int(parsed["name_res"]) == NAME_RES:
				decl = record
	if not expect(not decl.is_empty() and not fill.is_empty() and not spawn.is_empty(),
			"the mounted Enter supplies its SpawnValues, 266 declaration and fill"):
		return
	session.ambient.rng_state = 1
	var vm := ScriptVM.new()
	var cast := QuestCast.new()
	cast.bind_runtime(session)
	cast.source_sector = WITNESS
	var named := _plan_names(vm, cast, [spawn, decl, fill])
	expect(named.size() == 1 and int(named[0]["type"]) == 266 and int(named[0].get("name_res", 0)) == NAME_RES,
		"one admission pass names its own fill's 266 births")
	var leaked := _plan_names(vm, cast, [spawn, fill])
	expect(leaked.is_empty(), "a fresh admission pass stages no declarations for its fill")
	var shadow := _plan_names(vm, cast, [spawn, _group_record(266), decl, fill])
	expect(shadow.is_empty(), "a first declaration without a name shadows later named records for its type")
	# A complete name prefix whose trailing pair is truncated: the decoder
	# drops the field silently, so only the adapter's framed-size check sees it.
	var truncated: Array[Dictionary] = _framed_group_record(1)
	if not expect(truncated.size() == 1 and truncated[0]["args"].size() == 2,
			"the decoder silently drops the truncated trailing pair"):
		return
	var refused: Dictionary = vm.prepare_records(truncated, cast, PackedInt32Array(), Callable(),
		Sacred.SectorScheduler.NAME_ADMITTED)
	expect(not refused.get("ok", true) and vm.refused_op == ScriptVM.OP_MAKE_GROUP,
		"a complete name prefix with a truncated trailing field is refused")
	var whole: Array[Dictionary] = _framed_group_record(8)
	expect(_plan_names(vm, cast, whole).is_empty()
		and vm.prepare_records(whole, cast, PackedInt32Array(), Callable(),
			Sacred.SectorScheduler.NAME_ADMITTED).get("ok", false),
		"the same record with its complete pair admits")


## The fill record's staged plan after one bounded admission pass: the births
## that carry a staged name.
func _plan_names(vm: ScriptVM, cast: QuestCast, selected: Array) -> Array[Dictionary]:
	var prepared: Dictionary = vm.prepare_records(selected, cast, PackedInt32Array(), Callable(),
		Sacred.SectorScheduler.NAME_ADMITTED)
	if not expect(prepared.get("ok", false), "bounded MakeGroup admission prepares the real records"):
		return []
	var names: Array[Dictionary] = []
	for record: Dictionary in prepared["records"]:
		if record.has("ambient_plan"):
			for birth: Dictionary in record["ambient_plan"]["births"]:
				if birth.has("name_res"):
					names.append(birth)
	return names


## A minimal opcode-115 record with one type and no name, in the native
## framing (u16 opcode, u16 length, tag 0x02, i32 type).
func _group_record(type: int) -> Dictionary:
	var bytes := PackedByteArray()
	bytes.resize(9)
	bytes.encode_u16(0, ScriptVM.OP_MAKE_GROUP)
	bytes.encode_u16(2, 9)
	bytes[4] = 0x02
	bytes.encode_s32(5, type)
	var decoded: Array[Dictionary] = ScriptVM.new().decode(bytes, 0, 9)
	return decoded[0] if decoded.size() == 1 else {}


## [02 type][1d name][87 pair with `pair_tail` of its 8 payload bytes present]:
## a complete name prefix whose trailing pair is truncated when pair_tail < 8.
## The mounted corpus tiles every opcode-115 record exactly, so no end marker
## follows the pair.
func _framed_group_record(pair_tail: int) -> Array[Dictionary]:
	var body := PackedByteArray()
	body.append(0x02)
	body.append_array(PackedInt32Array([266]).to_byte_array())
	body.append(0x1d)
	body.append_array(PackedInt32Array([NAME_RES]).to_byte_array())
	body.append(0x87)
	body.resize(body.size() + pair_tail)
	var bytes := PackedByteArray()
	bytes.resize(4 + body.size())
	bytes.encode_u16(0, ScriptVM.OP_MAKE_GROUP)
	bytes.encode_u16(2, 4 + body.size())
	for index in body.size():
		bytes[4 + index] = body[index]
	return ScriptVM.new().decode(bytes, 0, bytes.size())
