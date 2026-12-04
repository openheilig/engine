extends "res://checks/check.gd"
## One bounded live equipment consumer of opcode 115 (MakeGroup): reader B
## (827FC1E) resolves a sector-Enter's first weapon-pool declaration per birth
## type, ahead of the first placement. The production lane arms ONLY the
## mounted Sector12013 witness (fill@2093690, population 207/208 first-declared
## by record@2093440 with pair (pool 202, chance 80) and two zero-chance
## pairs); wea.bin pool 202 carries [3651,3655,3656,3657,3653,3654], whose
## shields (3653/3654) are replaced by one modulo-5 family draw
## (00018.c:2573-2602). The same armed lane also models the native
## leader/follower lifecycle this check pins: the zero-start group counters and
## their per-class size draws between equipment realization and the first
## placement (00018.c:891-893, 1066-1233), the 2000-cell leader separation and
## the zero-cell stranding of failed leaders (00018.c:1279-1295), the
## same-class follower attach with fresh 5000..10000 identities and
## collision redraw (00018.c:1338-1486), and the birth publication into the
## script group map (00018.c:1757-1763). Stream position is native-parity for
## this lane; a bounded scripted source still cannot fake libc.
## Remaining limits, deliberately not papered over: native's per-draw empty
## bucket creation and dead-member eviction are subsumed by the port's
## bucket invariant (death/retire erase first), native's cCreature+80 bit
## 0x10 is modeled as the registry's in-world ALIVE flag, and the +24>0 birth
## block's `v308 <= 0 -> 300` local is not modeled (no RNG or group effect).
## Limit: restore validates CONSISTENCY with the mounted tree (procedure,
## first record, fill, rectangle, pool, ownership) -- it is not
## authentication; a forger who constructs a whole alternative consistent
## reality cannot be distinguished by these rules.
## godot --headless --path . --script res://checks/makegroup_equip_check.gd
const Triggers := preload("res://formats/triggers.gd")
const Fill := preload("res://world/fill_sector.gd")
const Dialogue := preload("res://world/dialogue.gd")
const Fixture := preload("res://checks/native_item_fixture.gd")
const WITNESS := Vector2i(12, 13)
const POOL := 202
const SPAWN_VALUES := Vector3i(50, 36, 60)
const FAMILY_MAIN := [3651, 3652, 3655, 3656, 3657]

## A scripted nonnegative draw source: bounded control without faking libc.
class Draws:
	var values: Array[int] = []
	var used := 0

	func draw() -> int:
		used += 1
		if not values.is_empty():
			return values.pop_front()
		# A varied tail that can never pass an 80-percent chance gate: later
		# rows stay unarmed while a scripted row's realization still sees a
		# varied nonzero stream. A bounded source still cannot fake libc.
		return 80 + (used % 20)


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
	_bind(session, install)
	var sources := _mounted_sources(session, install)
	if not expect(not sources.is_empty(), "the mounted Enter decodes its declarations and fill"):
		finish(1)
		return
	expect(int(sources["first"][207]) == 2093440 and int(sources["fill"]["offset"]) == 2093690
		and int(sources["first"][208]) == int(sources["first"][207]),
		"the mounted witness is the pinned record/fill pair")
	sources["ctx"] = session._ambient_context(sources["fill"]["args"], WITNESS, SPAWN_VALUES, {}, session.ambient)
	sources["records"] = session._qualified_pool_records(sources["fill"]["args"], sources["groups"],
		WITNESS, int(sources["fill"]["offset"]))
	if not expect(not sources["ctx"].has("error") and not sources["records"].is_empty(),
			"the mounted witness fill qualifies for the equipment lane"):
		finish(1)
		return
	_controlled_draws(session, sources)
	_leader_lane(session, sources)
	_group_collision(session, sources)
	_first_record(session, sources)
	_atomic_refusals(session, sources)
	var unarmed := session.snapshot()
	expect(not unarmed.is_empty() and session.restore(JSON.parse_string(JSON.stringify(unarmed))) == "",
		"the older no-item save interpretation still restores before any pool birth")
	if not _witness_entry(session, sources):
		finish(1)
		return
	_cold_save(session, unarmed)
	finish()


func _bind(session: GameSession, install: String) -> void:
	session.quest_log.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	session.dialogue_runtime = Dialogue.new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	expect(session.dialogue_runtime.bootstrap(Sacred.Startcode.new(dir)),
		"the equip check binds actual bootstrap declarations/resources before live source births")
	var failure := Fixture.bind(session)
	expect(failure.is_empty(), "the equip check binds its native item fixture: " + failure)
	session.sim.interior = Interior.new(Sacred.World.new(install.path_join("world")),
		Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak"))),
		Triggers.new(install.path_join("world/triggers.pak")), session._native_items, session._native_creatures)


## The mounted witness procedure's opcode-115 declarations (in reached order),
## its owning Fill record, and the first record offset per population type.
func _mounted_sources(session: GameSession, install: String) -> Dictionary:
	var dir := install.path_join("bin/type_npc_seraphim")
	var vec := Sacred.Vectoren.new(dir)
	var code := FileAccess.get_file_as_bytes(dir.path_join("funkcode.bin"))
	var enter: Dictionary = vec.procedure(Sacred.SectorScheduler.proc_name(WITNESS.x, WITNESS.y, "Enter"))
	if enter.is_empty():
		return {}
	var records: Array[Dictionary] = session.dialogue_runtime.vm.decode(code, int(enter["offset"]), int(enter["length"]))
	var groups: Array[Dictionary] = []
	var fill := {}
	var first := {}
	for record: Dictionary in records:
		if int(record["op"]) == 115:
			var decl: Dictionary = ScriptVM.make_group_declaration(record["args"])
			if decl.is_empty() or ScriptVM.make_group_framed_bytes(record["args"]) != int(record["length"]):
				return {}
			decl["offset"] = int(record["offset"])
			groups.append(decl)
		elif int(record["op"]) == 51 and fill.is_empty():
			var population: Array[int] = Fill.population_types(record["args"])
			if population.has(207) and population.has(208):
				fill = {"args": record["args"], "offset": int(record["offset"]), "population": population}
	if groups.is_empty() or fill.is_empty():
		return {}
	for type: int in fill["population"]:
		for group: Dictionary in groups:
			if (group["types"] as PackedInt32Array).has(type):
				if not first.has(type):
					first[type] = int(group["offset"])
				break
	return {"groups": groups, "fill": fill, "first": first, "code": code}


## The armed planner's exact native draw sequence on the real fill bytes:
## row 0 is the class-9 leader (its size draw sits between the equipment
## chances and the first cell draw), rows 1..size attach as same-class
## followers around the leader cell, the second leader strands at the zero
## cell because the 64x64 rectangle cannot separate two leaders by 2000
## cells, and the rows after the quota keep the uniform fallback.
func _leader_lane(session: GameSession, sources: Dictionary) -> void:
	var prefix := _pre_row_prefix(session, sources)
	if not expect(prefix >= 0, "the unarmed baseline measures the pre-row draw prefix"):
		return
	var values: Array[int] = []
	for _draw in prefix:
		values.append(99)
	values.append_array([0, 99, 99, 99, 7, 5, 9])
	for _row in 4:
		values.append_array([99, 99, 99, 99, 1, 1])
	values.append_array([99, 99, 99, 99, 7])
	for _attempt in 50:
		values.append_array([1, 1])
	values.append_array([99, 99, 99, 99, 1, 1])
	values.append_array([0, 0, 0])
	for _row in 3:
		values.append_array([1, 1])
	values.append_array([1, 1])
	# The birth loop draws one facing per born row (six born rows here).
	for _facing in 6:
		values.append(1)
	var draws := Draws.new()
	draws.values = values
	var births := session.source_birth_admission(session.ambient.copy())
	births["thresholds"] = []
	var equip := func(type_id: int, level: int) -> Dictionary:
		return session._ambient_pool_equip_row(type_id, level, sources["records"], births, draws)
	var plan: Dictionary = Fill.plan(sources["fill"]["args"], sources["ctx"], session._native_balance,
		session._ambient_class_of, func(_cell: Vector2i, _first: bool, _type: int) -> bool: return true,
		draws.draw, equip, func(_group: int) -> bool: return false)
	if not expect(plan["ok"], str(plan.get("error", "the armed leader-lane plan refused"))):
		return
	var born: Array = plan["births"]
	if not expect(draws.values.is_empty() and draws.used == prefix + 153 + 6,
			"the armed plan consumes exactly its scripted native draws"):
		return
	expect(born.size() == 6, "the stranded second leader is not born; every other row is")
	expect(int(born[0]["type"]) == 207 and born[0]["cell"] == Vector2i(773, 841)
		and int(born[0]["group"]) == 5000,
		"row 0 leads with its size draw between the chances and its cell draws")
	expect(int(born[1]["type"]) == 208 and born[1]["cell"] == Vector2i(771, 839)
		and int(born[1]["group"]) == 5000,
		"the first follower takes leader-relative offsets and the drawn identity")
	for index in [2, 3, 4]:
		expect(int(born[index]["group"]) == 5000 and born[index]["cell"] == Vector2i(772, 840),
			"the remaining quota followers reuse the leader's identity")
	expect(int(born[5]["group"]) == 0 and born[5]["cell"] == Vector2i(769, 833),
		"the row after the stranded leader keeps the uniform fallback without a group")
	var ids := {}
	for birth: Dictionary in born:
		if int(birth["group"]) > 0:
			ids[int(birth["group"])] = true
	expect(ids.keys().size() == 1 and ids.has(5000),
		"one drawn identity serves the whole leader and its followers")


## The planner's fixed pre-row level draws precede every row; the unarmed
## baseline measures that prefix on the same real context (its born rows
## consume type + two cell draws + two fallback draws + one facing each).
func _pre_row_prefix(session: GameSession, sources: Dictionary) -> int:
	var draws := Draws.new()
	var plan: Dictionary = Fill.plan(sources["fill"]["args"], sources["ctx"], session._native_balance,
		session._ambient_class_of, func(_cell: Vector2i, _first: bool, _type: int) -> bool: return true,
		draws.draw)
	if not expect(plan["ok"], str(plan.get("error", "the unarmed baseline plan refused"))):
		return -1
	return draws.used - 6 * (plan["births"] as Array).size()


## The live collision probe (00018.c:1382-1411) through the session's real
## group map: a live member redraws the drawn identity, a removed object
## reference is skipped without eviction, and a refused planning pass leaves
## the live map untouched.
func _group_collision(session: GameSession, sources: Dictionary) -> void:
	var hero := session.registry.get_actor(session.player_id)
	if not expect(hero != null and hero.native_reference > 0, "the session has a live hero reference"):
		return
	var prefix := _pre_row_prefix(session, sources)
	if not expect(prefix >= 0, "the collision baseline measures the pre-row draw prefix"):
		return
	session._register_source_group(5000, hero.native_reference)
	var occupied: Dictionary = _collision_plan(session, sources, prefix, [0, 0, 0, 1])
	if not expect(not occupied.is_empty(), "the collision plan ran through the session probe"):
		session.native_source_context["groups29968"].erase(5000)
		return
	expect(int((occupied["births"] as Array)[0]["group"]) == 5001,
		"a live member redraws the taken identity exactly once")
	expect((session.native_source_context["groups29968"][5000] as Array) == [hero.native_reference]
		and int(hero.native_runtime.get("group", 0)) == 0,
		"the read-only probe leaves the live bucket and the hero's own group untouched")
	session.native_source_context["groups29968"][5000] = [424242]
	var removed: Dictionary = _collision_plan(session, sources, prefix, [0])
	if not expect(not removed.is_empty(), "the removed-object plan ran through the session probe"):
		session.native_source_context["groups29968"].erase(5000)
		return
	expect(int((removed["births"] as Array)[0]["group"]) == 5000,
		"a bucket member naming no live object is skipped, never evicted or blocking")
	expect((session.native_source_context["groups29968"][5000] as Array) == [424242],
		"the skipped stale member survives the read-only planning pass")
	session.native_source_context["groups29968"].erase(5000)
	expect(session._validate_live_source_groups() == "",
		"the collision probes leave the live group map consistent")


## One armed plan over the real fill with the given scripted follower-identity
## draws and the session's actual group probe.
func _collision_plan(session: GameSession, sources: Dictionary, prefix: int,
		identity: Array[int]) -> Dictionary:
	var values: Array[int] = []
	for _draw in prefix:
		values.append(99)
	values.append_array([0, 99, 99, 99, 7, 5, 9])
	for _row in 4:
		values.append_array([99, 99, 99, 99, 1, 1])
	values.append_array([99, 99, 99, 99, 7])
	for _attempt in 50:
		values.append_array([1, 1])
	values.append_array([99, 99, 99, 99, 1, 1])
	values.append_array([0, 0])
	values.append_array(identity)
	for _row in 3:
		values.append_array([1, 1])
	values.append_array([1, 1])
	# The birth loop draws one facing per born row (six born rows here).
	for _facing in 6:
		values.append(1)
	var draws := Draws.new()
	draws.values = values
	var births := session.source_birth_admission(session.ambient.copy())
	births["thresholds"] = []
	var equip := func(type_id: int, level: int) -> Dictionary:
		return session._ambient_pool_equip_row(type_id, level, sources["records"], births, draws)
	var plan: Dictionary = Fill.plan(sources["fill"]["args"], sources["ctx"], session._native_balance,
		session._ambient_class_of, func(_cell: Vector2i, _first: bool, _type: int) -> bool: return true,
		draws.draw, equip, session._fill_group_occupied)
	if not expect(plan["ok"], str(plan.get("error", "the collision plan refused"))):
		return {}
	return plan


## Real mounted entry: every 207/208 birth belongs to the witness population;
## a chance hit wears one pool-selected family weapon with owned payload,
## matching attack mode/stats/label, reserved item identities before every
## creature identity, and mount-derived first-record provenance; the leader
## and its quota followers share one drawn 5000..10000 identity in the live
## group map, follower cells sit within the native +-2 of their leader, and
## the rows past the quota stay ungrouped.
func _witness_entry(session: GameSession, sources: Dictionary) -> bool:
	var before_reference: int = session.native_next_reference
	var before_items: int = session.items.count()
	session.ambient.rng_state = 1
	var result := session.enter_sector(WITNESS, session.dialogue_runtime.table, session.dialogue_runtime.code)
	if not expect(result.get("ok", false), str(result.get("error", "witness entry refused"))):
		return false
	var equipped := 0
	var item_refs: Array[int] = []
	var actor_refs: Array[int] = []
	var leader_cell := Vector2i(-9999, -9999)
	var group := 0
	var grouped := 0
	for index in session.ambient.actors.size():
		var source: Dictionary = session.ambient.actors[index]
		var actor: ActorState = session.registry.get_actor(int(source["actor_id"]))
		if actor == null:
			continue
		if not expect(int(actor.native_type) in [207, 208], "the witness fill births only its declared population"):
			return false
		var runtime: Dictionary = actor.native_runtime
		var row_group := int(runtime.get("group", 0))
		if not expect(row_group == 0 or (row_group >= 5000 and row_group <= 10000),
				"a witness birth carries no group or one drawn 5000..10000 identity"):
			return false
		if index == 0:
			leader_cell = Movement.native_cell(actor.native_movement.world_position)
			group = row_group
			if row_group > 0:
				grouped += 1
		elif row_group > 0:
			if not expect(row_group == group
					and (Movement.native_cell(actor.native_movement.world_position) - leader_cell).abs() <= Vector2i(2, 2),
					"a grouped birth follows its leader's drawn identity and +-2 cell"):
				return false
			grouped += 1
		var worn: Array = session.items.equipped_by(actor.id)
		if worn.is_empty():
			continue
		if not expect(worn.size() == 1 and worn[0].slot == 13
				and int(worn[0].definition_id) in FAMILY_MAIN, "one family main-hand item per pool hit"):
			return false
		var item: ItemInstances.Instance = worn[0]
		equipped += 1
		item_refs.append(int(item.source_ref))
		actor_refs.append(int(actor.native_reference))
		expect(int(item.source_relation) == int(actor.native_reference)
			and (int(item.source_flags) & 0x402) == 0x402
			and item.native_inline.size() == ItemInstances.NATIVE_PAYLOAD_SIZE,
			"the pool item carries its owner's association and realized payload")
		expect(int(runtime["equip_offset"]) == int(sources["first"][int(actor.native_type)])
			and int(runtime["equip_pool"]) == POOL
			and str(runtime["equip_proc"]) == Sacred.SectorScheduler.proc_name(WITNESS.x, WITNESS.y, "Enter")
			and int(runtime["equip_fill"]) == int(sources["fill"]["offset"])
			and int(runtime["equip_level"]) == 35 and int(runtime["level"]) == 35,
			"the equipped birth carries its mount-derived first-record provenance")
		expect((runtime["equip_cell"] is Vector2i)
			and Fill.bounds(sources["fill"]["args"], WITNESS).has_point(runtime["equip_cell"]),
			"the equipped birth's provenance cell stays inside its fill rectangle")
		expect(int(actor.native_motion.weapon_mode) == 1 and int(runtime["weapon_mode"]) == 1
			and bool(runtime["ranged"]) == true,
			"the equipped birth's attack mode follows its worn weapon")
		expect(int(actor.native_profile["attack"]) == 140
			and float(actor.native_profile["damage_lower"][0]) > 0.0,
			"the equipped birth's stats use the weapon, not an unequipped rounding")
		var unarmed_stats: Dictionary = session._ambient_profile(int(actor.native_type), 35)
		expect(not unarmed_stats.has("attack") and int(actor.native_profile["hp_max"]) == int(unarmed_stats["hp_max"]),
			"the population owner's spawn life contract is kept")
		expect(not session.actor_label(actor).is_empty(), "the equipped birth keeps a hover label")
	item_refs.sort()
	actor_refs.sort()
	expect(equipped > 0 and equipped <= session.ambient.actors.size(),
		"pool hits are the stream's own; a chance miss births unarmed")
	expect(grouped in [0, 4, 5], "the leader plus its quota followers share one identity")
	var bucket: Array = session.native_source_context["groups29968"].get(group, []) if group > 0 else []
	if group > 0:
		expect(bucket.size() == grouped, "the live bucket holds exactly the grouped births")
		var ordered := bucket.duplicate()
		ordered.sort()
		expect(bucket == ordered, "group members publish in ascending reference order")
		for reference: int in bucket:
			var member: ActorState = session._actor_by_source_reference(reference)
			expect(member != null and int(member.native_runtime["group"]) == group,
				"every bucket member is a live actor carrying the identity")
	expect(session._validate_live_source_groups() == "",
		"the fill publication keeps the live group map consistent with the actors")
	var ascending := true
	for index in range(1, item_refs.size()):
		ascending = ascending and item_refs[index] > item_refs[index - 1]
	expect(item_refs.is_empty() or (item_refs[0] >= before_reference and ascending),
		"item identities are reserved from the pre-entry cursor without reuse")
	expect(actor_refs.is_empty() or actor_refs[0] > item_refs[-1],
		"every creature identity follows every item identity (native allocates items first)")
	expect(session.native_next_reference >= (item_refs[-1] + 1 if not item_refs.is_empty() else before_reference)
			+ session.ambient.actors.size()
		and session.items.count() == before_items + equipped,
		"the allocator advanced exactly over the reserved items and births")
	return true


## Bounded controlled draws through the actual session lane and planner:
## member/miss, zero-chance lanes that still consume, the rejected shield
## replacement, and a first-placement failure that keeps the cursor and the
## consumed draws while destroying the row's item.
func _controlled_draws(session: GameSession, sources: Dictionary) -> void:
	var args: Array = sources["fill"]["args"]
	var ctx := session._ambient_context(args, WITNESS, SPAWN_VALUES, {}, session.ambient)
	expect(not ctx.has("error"), "controlled fills build their real ambient context")
	if ctx.has("error"):
		return
	var records := session._qualified_pool_records(args, sources["groups"], WITNESS,
		int(sources["fill"]["offset"]))
	expect(not records.is_empty(), "the mounted witness fill qualifies for the equipment lane")
	var mixed: Array = args.duplicate(true)
	for field: Array in mixed:
		if field[0] == 0x19:
			field[1] = Vector3i(99, 50, 1)
			break
	expect(session._qualified_pool_records(mixed, sources["groups"], WITNESS, int(sources["fill"]["offset"])).is_empty(),
		"a mixed population keeps the unarmed stream (no partial apply)")
	var typed := func(mutate: Callable) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		var seen := false
		for group: Dictionary in sources["groups"]:
			var copy: Dictionary = group.duplicate(true)
			if not seen and int(copy["offset"]) == int(sources["first"][207]):
				seen = true
				mutate.call(copy)
			out.append(copy)
		return out
	expect(session._qualified_pool_records(args, typed.call(func(copy): copy["byte8b"] = 1),
			WITNESS, int(sources["fill"]["offset"])).is_empty(),
		"a 0x8b record is outside this lane and disqualifies the fill")
	expect(session._qualified_pool_records(args, typed.call(func(copy): copy["ecs"] = 1),
			WITNESS, int(sources["fill"]["offset"])).is_empty(),
		"an ECS record is outside this lane and disqualifies the fill")

	# The lane itself, driven directly: its draws are exactly three chances,
	# one pool draw on a hit, one replacement for a shield, then realization.
	var lane := func(values: Array) -> Dictionary:
		var draws := Draws.new()
		draws.values.assign(values)
		var births := session.source_birth_admission(session.ambient.copy())
		births["thresholds"] = []
		var row: Dictionary = session._ambient_pool_equip_row(207, 35, sources["records"], births, draws)
		return {"row": row, "draws": draws, "births": births}

	var miss: Dictionary = lane.call([80, 1, 1])
	expect(miss["row"].is_empty() and miss["draws"].used == 3
		and int(miss["births"]["next_reference"]) == int(session.native_next_reference),
		"a chance miss consumes all three lanes -- zero chances included -- and reserves nothing")
	var member: Dictionary = lane.call([79, 0, 1, 1])
	if expect(not member["row"].is_empty() and int(member["row"].get("definition", 0)) == 3651
			and int(member["row"].get("pool", 0)) == POOL and int(member["row"].get("level", 0)) == 35,
			"a member hit keeps the family pool pick at the pre-placement base level"):
		expect(member["draws"].used == 4 + int(member["row"]["realization"]["draw_count"])
			and not (member["births"]["thresholds"] as Array).is_empty(),
			"the three chances precede one pool draw and the realization draws")
	var shield: Dictionary = lane.call([0, 4, 1, 1, 2])
	if expect(int(shield["row"].get("definition", 0)) == 3655,
			"a shield pool result is rejected and replaced by one family draw"):
		expect(shield["draws"].used == 5 + int(shield["row"]["realization"]["draw_count"]),
			"the shield replacement consumes exactly one modulo-5 family draw")
	expect(session._ambient_pool_equip_row(99, 35, sources["records"],
		session.source_birth_admission(session.ambient.copy()), Draws.new()).is_empty(),
		"a type no declaration reaches consumes no draw")

	# Through the planner: the lane runs per row, ahead of the placement loop.
	var hits := _planned_equip(session, sources, [0, 79, 1, 1, 0], true)
	var planned: Dictionary = hits["plan"]["births"][0].get("equip", {})
	expect(not planned.is_empty() and int(planned.get("definition", 0)) == 3651,
		"the planner stages the lane's item for its row")
	var planned_rows := 0
	for birth: Dictionary in hits["plan"]["births"]:
		if birth.has("equip"):
			planned_rows += 1
	expect(planned_rows == 1 and int(hits["births"]["next_reference"]) == int(hits["start"]) + 1,
		"exactly the scripted row reserves an identity through the planner")

	# First-placement failure: the row's item is destroyed, cursor and draws kept.
	var failed := _planned_equip(session, sources, [0, 79, 1, 1, 0], false)
	expect((failed["plan"]["births"] as Array).all(func(birth: Dictionary) -> bool:
			return int(birth["type"]) == 0 and not birth.has("equip")),
		"a failed first placement destroys the row's item and retires the row")
	expect(int(failed["births"]["next_reference"]) == int(failed["start"]) + 1,
		"the failed row's reserved identity is consumed, never rolled back or reused")


## One bounded plan over the real witness fill with a scripted draw source.
func _planned_equip(session: GameSession, sources: Dictionary, values: Array[int],
		admit: bool) -> Dictionary:
	var draws := Draws.new()
	draws.values = values
	var births := session.source_birth_admission(session.ambient.copy())
	births["thresholds"] = []
	var start := int(births["next_reference"])
	var equip := func(type_id: int, level: int) -> Dictionary:
		return session._ambient_pool_equip_row(type_id, level, sources["records"], births, draws)
	var plan: Dictionary = Fill.plan(sources["fill"]["args"], sources["ctx"], session._native_balance,
		session._ambient_class_of,
		func(_cell: Vector2i, _first: bool, _type: int) -> bool: return admit, draws.draw, equip)
	expect(plan["ok"], str(plan.get("error", "the controlled plan refused")))
	return {"plan": plan, "draws": draws, "births": births, "start": start}


## First-record typing on real mounted bytes: the lane demands the ORIGINAL
## first matches, so an earlier shadowing declaration disarms the fill rather
## than redirecting the pool resolution.
func _first_record(session: GameSession, sources: Dictionary) -> void:
	var body := PackedByteArray()
	body.append(0x02)
	body.append_array(PackedInt32Array([207]).to_byte_array())
	body.append(0x87)
	body.append_array(PackedInt32Array([POOL]).to_byte_array())
	body.append_array(PackedInt32Array([80]).to_byte_array())
	body.append(0x88)
	body.append_array(PackedInt32Array([57]).to_byte_array())
	body.append_array(PackedInt32Array([0]).to_byte_array())
	body.append(0x89)
	body.append_array(PackedInt32Array([14]).to_byte_array())
	body.append_array(PackedInt32Array([0]).to_byte_array())
	var bytes := PackedByteArray()
	bytes.resize(4 + body.size())
	bytes.encode_u16(0, ScriptVM.OP_MAKE_GROUP)
	bytes.encode_u16(2, 4 + body.size())
	for index in body.size():
		bytes[4 + index] = body[index]
	var decoded: Array[Dictionary] = ScriptVM.new().decode(bytes, 0, bytes.size())
	if not expect(decoded.size() == 1 and int(decoded[0]["length"]) == 36
			and int(decoded[0]["length"]) == ScriptVM.make_group_framed_bytes(decoded[0]["args"]),
			"the synthetic earlier record decodes as the mounted pair contract"):
		return
	var shadow: Dictionary = ScriptVM.make_group_declaration(decoded[0]["args"])
	shadow["offset"] = int(decoded[0]["offset"])
	var groups: Array[Dictionary] = [shadow]
	groups.append_array(sources["groups"])
	expect(session._qualified_pool_records(sources["fill"]["args"], groups, WITNESS,
			int(sources["fill"]["offset"])).is_empty(),
		"an earlier shadowing declaration disarms the lane; only the original first match arms")


## Atomic refusals: a drifted admitted plan and a tampered Fill leave the
## session untouched.
func _atomic_refusals(session: GameSession, sources: Dictionary) -> void:
	var staged: RefCounted = session.ambient_admission()
	var births := session.source_birth_admission(staged)
	var plan := session.prepare_ambient(sources["fill"]["args"], WITNESS, SPAWN_VALUES, {}, staged,
		sources["groups"], births, int(sources["fill"]["offset"]))
	# The production Fill execution stamps the entered procedure and owning
	# record offset onto every equipped birth (quest_cast._stamp_group_equips);
	# mirror it so this plan carries the same provenance.
	var stampler := QuestCast.new()
	stampler.bind_runtime(session)
	stampler.source_sector = WITNESS
	stampler._stamp_group_equips(plan, int(sources["fill"]["offset"]))
	expect(plan.get("ok", false), str(plan.get("error", "the admitted witness plan refused")))
	if not plan.get("ok", false):
		return
	var before := func() -> Dictionary:
		return {"items": session.items.count(), "reference": session.native_next_reference,
			"actors": session.registry.count(), "rng": session.ambient.rng_state,
			"thresholds": session.native_rarity_thresholds.duplicate()}
	var snapshot_before: Dictionary = before.call()
	var drifted: Dictionary = plan.duplicate(true)
	drifted["equip_reference_start"] = int(drifted["equip_reference_start"]) + 1
	var refused := session.fill_ambient(sources["fill"]["args"], WITNESS, SPAWN_VALUES, drifted)
	expect(not refused.get("ok", true) and before.call() == snapshot_before,
		"a drifted allocator order refuses the fill without partial change")
	var drifted_rng: Dictionary = plan.duplicate(true)
	drifted_rng["equip_rng_start"] = int(drifted_rng["equip_rng_start"]) + 1
	expect(not session.fill_ambient(sources["fill"]["args"], WITNESS, SPAWN_VALUES, drifted_rng).get("ok", true)
		and before.call() == snapshot_before,
		"a drifted RNG start refuses the fill without partial change")
	var poisoned: Dictionary = plan.duplicate(true)
	var poisoned_index := -1
	for index in (poisoned["births"] as Array).size():
		if (poisoned["births"] as Array)[index].has("equip"):
			poisoned_index = index
			break
	if expect(poisoned_index >= 0, "the admitted plan stages at least one pool item"):
		(poisoned["births"] as Array)[poisoned_index]["equip"]["native_inline"] = PackedByteArray()
		expect(not session.fill_ambient(sources["fill"]["args"], WITNESS, SPAWN_VALUES, poisoned).get("ok", true)
			and before.call() == snapshot_before,
			"a poisoned staged item refuses the fill before any spawn or import")
	var forged_group: Dictionary = plan.duplicate(true)
	var member_index := -1
	for index in (forged_group["births"] as Array).size():
		if int((forged_group["births"] as Array)[index].get("group", 0)) > 0:
			member_index = index
			break
	if expect(member_index >= 0, "the admitted plan carries its drawn group identity"):
		(forged_group["births"] as Array)[member_index]["group"] = int((forged_group["births"] as Array)[member_index]["group"]) + 1
		expect(not session.fill_ambient(sources["fill"]["args"], WITNESS, SPAWN_VALUES, forged_group).get("ok", true)
			and before.call() == snapshot_before,
			"an unplanned group identity refuses the fill without partial change")
	var crowded: Dictionary = plan.duplicate(true)
	var padded: Array[ActorState] = (crowded["prepared"] as Array[ActorState]).duplicate()
	for _i in ActorRegistry.MAX_ACTORS:
		padded.append(ActorState.new())
	crowded["prepared"] = padded
	var padded_births: Array = (crowded["births"] as Array).duplicate()
	while padded_births.size() < padded.size():
		padded_births.append({})
	crowded["births"] = padded_births
	expect(not session.fill_ambient(sources["fill"]["args"], WITNESS, SPAWN_VALUES, crowded).get("ok", true)
		and before.call() == snapshot_before,
		"a late capacity refusal changes no allocator, RNG, item or actor")
	# A tampered Fill population refuses the whole admission pass.
	var cast := QuestCast.new()
	cast.bind_runtime(session)
	cast.source_sector = WITNESS
	cast.source_live_births = true
	var procedure: Dictionary = session.dialogue_runtime.table.procedure(
		Sacred.SectorScheduler.proc_name(WITNESS.x, WITNESS.y, "Enter"))
	var decoded: Array = session.dialogue_runtime.vm.decode(sources["code"],
		int(procedure["offset"]), int(procedure["length"]))
	var records: Array = []
	for index in decoded.size():
		var record: Dictionary = decoded[index]
		if int(record["op"]) == 51 and int(record["offset"]) == int(sources["fill"]["offset"]):
			var tampered: Array = (record["args"] as Array).duplicate(true)
			for field: Array in tampered:
				if field[0] == 0x19:
					field[1] = Vector3i(0, 50, 1)
					break
			record = {"op": 51, "args": tampered, "offset": int(record["offset"]),
				"length": int(record["length"])}
		records.append(record)
	var vm := ScriptVM.new()
	var prepared: Dictionary = vm.prepare_records(records, cast, PackedInt32Array(), Callable(),
		Sacred.SectorScheduler.NAME_ADMITTED)
	expect(not prepared.get("ok", true), "a tampered Fill population refuses the admission pass")


## Cold restored equipped refs/motion/ownership and group membership, plus
## forged owner, association, provenance and group rejections without partial
## change; then quiescent reentry (dormant membership survives Exit and
## revive) and retirement (buckets lose their members).
func _cold_save(session: GameSession, unarmed: Dictionary) -> void:
	var saved := session.snapshot()
	if not expect(not saved.is_empty(), "the equipped witness snapshots"):
		return
	var initial_restore := session.restore(JSON.parse_string(JSON.stringify(saved)))
	expect(initial_restore.is_empty() and session.snapshot() == saved,
		"JSON continuation preserves equipped ambient births and group map: " + initial_restore)
	var group := 0
	var members: Array[int] = []
	for actor_id: int in session.registry.ids():
		var actor := session.registry.get_actor(actor_id)
		var carried := int(actor.native_runtime.get("group", 0))
		if carried > 0:
			group = carried
			members.append(actor.id)
	if not expect(group >= 5000 and group <= 10000 and members.size() in [4, 5],
			"the restored witness keeps its leader and quota followers grouped"):
		return
	var bucket: Array = session.native_source_context["groups29968"].get(group, [])
	expect(bucket.size() == members.size(), "the restored bucket holds exactly the grouped births")
	for source: Dictionary in session.ambient.actors:
		var actor: ActorState = session.registry.get_actor(int(source["actor_id"]))
		var worn: Array = session.items.equipped_by(actor.id)
		if worn.is_empty():
			continue
		if not expect(actor != null and worn.size() == 1 and worn[0].slot == 13
				and int(worn[0].source_relation) == int(actor.native_reference)
				and int(actor.native_motion.weapon_mode) == 1
				and int(actor.native_profile["attack"]) == 140,
				"the restored birth keeps its equipped refs, motion, stats and ownership"):
			return
	var equipped_runtime := {}
	var grouped_runtime := {}
	var ungrouped_runtime := {}
	var equipped_item := {}
	for actor_row: Dictionary in saved["actors"]:
		var runtime: Variant = ActorState.decode_source_data(actor_row["native_source"]["runtime"])
		if runtime is Dictionary and runtime.has("equip_offset") and equipped_runtime.is_empty():
			equipped_runtime = runtime
		if runtime is Dictionary and int(runtime.get("group", 0)) > 0 and grouped_runtime.is_empty():
			grouped_runtime = runtime
		if runtime is Dictionary and runtime.get("origin") == "ambient" \
				and int(runtime.get("group", 0)) == 0 and ungrouped_runtime.is_empty():
			ungrouped_runtime = runtime
	for row: Dictionary in saved["items"]:
		if int(row.get("location", -1)) == ItemInstances.Location.EQUIPPED \
				and int(row.get("definition_id", 0)) in FAMILY_MAIN:
			equipped_item = row
			break
	if not expect(not equipped_runtime.is_empty() and not grouped_runtime.is_empty()
			and int(grouped_runtime.get("group", 0)) == group and not equipped_item.is_empty()
			and not ungrouped_runtime.is_empty(),
			"the save carries one equipped runtime, one grouped runtime, one ungrouped ambient row and one item row"):
		return
	_reforge(session, saved, equipped_runtime,
		func(rt): rt.erase("equip_offset"),
		"an erased provenance half is refused without partial change")
	_reforge(session, saved, equipped_runtime,
		func(rt):
			for field in ["equip_proc", "equip_offset", "equip_fill", "equip_pool", "equip_cell", "equip_level"]:
				rt.erase(field),
		"a fully erased provenance is refused without partial change")
	_reforge_item(session, saved, equipped_item,
		func(row): row["owner_id"] = int(saved["player_id"]),
		"a forged item owner is refused without partial change")
	_reforge_item(session, saved, equipped_item,
		func(row): row["source_relation"] = int(row["source_relation"]) + 1,
		"a forged item association is refused without partial change")
	_reforge_item(session, saved, equipped_item,
		func(row): row["source_flags"] = 0,
		"cleared live ownership flags are refused without partial change")
	_reforge_item(session, saved, equipped_item,
		func(row): row["source_ref"] = int(row["source_ref"]) - 10,
		"an out-of-order item reference is refused without partial change")
	_reforge(session, saved, equipped_runtime,
		func(rt): rt["equip_level"] = 34,
		"a level disagreeing with the realization is refused without partial change")
	_reforge_item(session, saved, equipped_item,
		func(row):
			var forged := PackedByteArray()
			forged.resize(130)
			row["native_inline"] = forged.hex_encode(),
		"a payload disagreeing with the realization is refused without partial change")
	_reforge(session, saved, equipped_runtime,
		func(rt): rt["equip_offset"] = int(rt["equip_offset"]) - 133,
		"another record's offset is refused without partial change")
	_reforge(session, saved, equipped_runtime,
		func(rt): rt["equip_pool"] = 204,
		"a pool the record does not own is refused without partial change")
	_reforge(session, saved, equipped_runtime,
		func(rt): rt["equip_fill"] = int(rt["equip_fill"]) + 4,
		"a non-record fill offset is refused without partial change")
	_reforge_world(session, saved, group,
		func(groups: Dictionary): (groups[group] as Array).pop_back(),
		"a bucket that lost a member is refused without partial change")
	_reforge_world(session, saved, group,
		func(groups: Dictionary): (groups[group] as Array).append(int(saved["player_id"])),
		"a forged bucket member is refused without partial change")
	_reforge(session, saved, grouped_runtime,
		func(rt): rt["group"] = int(rt["group"]) + 1,
		"a group disagreeing with the bucket is refused without partial change")
	_reforge(session, saved, grouped_runtime,
		func(rt): rt.erase("group_fill"),
		"an erased group provenance half is refused without partial change")
	_reforge(session, saved, grouped_runtime,
		func(rt): rt["group_fill"] = int(rt["group_fill"]) + 4,
		"a non-record group fill offset is refused without partial change")
	_reforge(session, saved, grouped_runtime,
		func(rt): rt["group_cell"] = Vector2i(rt["group_anchor"]) + Vector2i(1, 3),
		"a follower three cells away on the Y axis is refused")
	# A real unrelated ambient body cannot be moved into an invented group by
	# pairing a forged group field with a matching bucket: it never carried
	# the mounted fill provenance.
	var invented := saved.duplicate(true)
	var invented_ref := 0
	for actor: Dictionary in invented["actors"]:
		var rt: Variant = ActorState.decode_source_data(actor["native_source"]["runtime"])
		if rt is Dictionary and rt == ungrouped_runtime:
			rt["group"] = 5000
			actor["native_source"]["runtime"] = var_to_bytes(rt).hex_encode()
			invented_ref = int(rt["reference"])
	var invented_world: Variant = ActorState.decode_source_data(invented["native_world"])
	((invented_world as Dictionary)["context"]["groups29968"] as Dictionary)[5000] = [invented_ref]
	invented["native_world"] = var_to_bytes(invented_world).hex_encode()
	var before_invented := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(invented))) != ""
		and session.snapshot() == before_invented,
		"an unrelated ambient body with an invented group and bucket is refused without partial change")
	# Quiescent reentry: Exit retains the group dormant; revive restores it.
	session._exit_ambient_sector(WITNESS)
	var dormant := true
	for id in members:
		var actor := session.registry.get_actor(id)
		dormant = dormant and actor != null and (actor.flags & ActorState.FLAG_ALIVE) == 0
	expect(dormant and session._validate_live_source_groups() == "",
		"a retained dormant group keeps its bucket membership through Exit")
	var retained: int = session.ambient.actors.size()
	var revived: Array = session._restore_ambient_sector(WITNESS)
	expect(revived.size() == retained and session._validate_live_source_groups() == "",
		"reviving the retained sector restores the group alive with its membership")
	var dropped_id := 0
	for actor_id in members:
		var actor := session.registry.get_actor(actor_id)
		var equipped := session.items.equipped_by(actor_id)
		if equipped.is_empty():
			continue
		dropped_id = equipped[0].instance_id
		session._release_native_hand(actor, 13)
		expect(session.items.instance(dropped_id).location == ItemInstances.Location.GROUND
			and actor.native_motion.weapon_mode == 0
			and not actor.native_runtime.has("equip_offset"),
			"disarm drops the original instance and clears only equipment provenance")
		break
	if not expect(dropped_id > 0, "the native group has a real equipped member to disarm"):
		return
	var after_disarm := session.snapshot()
	var disarm_restore := session.restore(JSON.parse_string(JSON.stringify(after_disarm)))
	expect(disarm_restore.is_empty(),
		"a disarmed but still grouped member survives a cold load: " + disarm_restore)
	# Retirement: the bucket loses its members and their still-owned instances.
	var refs_before_retire := session.native_next_reference
	var items_before_retire := session.items.count()
	var hero_items: Array[int] = []
	for instance: ItemInstances.Instance in session.items.all_instances():
		if instance.owner_id == int(session.player_id):
			hero_items.append(instance.instance_id)
	session._retire_ambient_actors(members)
	# Production callers prune the ambient rows and retained cache of the
	# bodies they retire (fill_ambient's row sweep, _exit_ambient_sector).
	for index in range(session.ambient.actors.size() - 1, -1, -1):
		if session.registry.get_actor(int(session.ambient.actors[index]["actor_id"])) == null:
			session.ambient.actors.remove_at(index)
	var retained_cache: Array = session.ambient.sectors.get(WITNESS, {}).get("retained", [])
	for id in members:
		retained_cache.erase(id)
	session._rebuild_ambient_actor_ids()
	expect(not session.native_source_context["groups29968"].has(group)
		and session._validate_live_source_groups() == ""
		and session.native_next_reference == refs_before_retire,
		"retiring the members erases the bucket without residue or reissued identities")
	expect(session.items.count() < items_before_retire,
		"the retired members' still-owned instances leave with them")
	var retired_save := session.snapshot()
	var retired_items: int = session.items.count()
	var retire_restore := session.restore(JSON.parse_string(JSON.stringify(retired_save)))
	expect(retire_restore.is_empty() and session.items.count() == retired_items,
		"the post-retirement save excludes the retired members' identities: " + retire_restore)
	expect(session.items.instance(dropped_id) != null \
		and session.items.instance(dropped_id).location == ItemInstances.Location.GROUND,
		"retiring the old owner preserves its released ground item")
	var lingering := 0
	for instance: ItemInstances.Instance in session.items.all_instances():
		if members.has(instance.owner_id):
			lingering += 1
	expect(lingering == 0, "no item row still names a retired owner")
	for item_id: int in hero_items:
		expect(session.items.instance(item_id) != null, "unrelated owned gear survives retirement")
	expect(session.restore(JSON.parse_string(JSON.stringify(unarmed))) == "",
		"the older no-item control save still restores after the equipped era")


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
	if not expect(touched == 1, "the runtime forge reaches exactly one actor"):
		return
	var before := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(bad))) != "" and session.snapshot() == before,
		message)


## Apply one forged item row and require an atomic refusal.
func _reforge_item(session: GameSession, saved: Dictionary, target: Dictionary,
		mutate: Callable, message: String) -> void:
	var bad := saved.duplicate(true)
	var touched := 0
	for row: Dictionary in bad["items"]:
		if row == target:
			mutate.call(row)
			touched += 1
			break
	if not expect(touched == 1, "the item forge reaches exactly one item row"):
		return
	var before := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(bad))) != "" and session.snapshot() == before,
		message)


## Apply one forged script29968 bucket and require an atomic refusal.
func _reforge_world(session: GameSession, saved: Dictionary, group: int,
		mutate: Callable, message: String) -> void:
	var bad := saved.duplicate(true)
	var world: Variant = ActorState.decode_source_data(bad["native_world"])
	if not expect(world is Dictionary and (world as Dictionary)["context"].has("groups29968"),
			"the save carries its script group map"):
		return
	mutate.call((world as Dictionary)["context"]["groups29968"])
	bad["native_world"] = var_to_bytes(world).hex_encode()
	var before := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(bad))) != "" and session.snapshot() == before,
		message)
