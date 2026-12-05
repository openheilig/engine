extends "res://checks/check.gd"

const Dialogue := preload("res://world/dialogue.gd")
const Fixture := preload("res://checks/native_item_fixture.gd")


func _init() -> void:
	super()
	_exercise()
	finish()


func _exercise() -> void:
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "owned Gold install required"): return
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()): return
	var session := GameSession.new_game(install, Vector2(3191.5, 2800.5))
	if not expect(session.error.is_empty(), session.error): return
	var tree := install.path_join("bin/type_npc_seraphim")
	session.quest_log.bind_runtime(session)
	session._source_bootstrap = Sacred.Startcode.new(tree)
	var dialogue := Dialogue.new(tree, session.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = dialogue
	if not expect(Fixture.bind(session).is_empty() and dialogue.bootstrap(session._source_bootstrap), "mount authored Gold world"): return
	session.sim.interior._items = session._native_items
	session.sim.interior._creatures = session._native_creatures
	var binding := session._bind_source_adapters(true)
	if not expect(binding.is_empty(), binding): return
	var entered := session.enter_sector(Vector2i(49, 43), dialogue.table, dialogue.code)
	if not expect(entered.get("ok", false), "Porto sector Enter: " + str(entered.get("error", ""))): return
	var porto := _merchant(session, 2994004)
	if not expect(porto != null, "Sector49043Enter births the mounted Porto trader"): return
	_place_at_merchant(session, porto)
	session.ambient.rng_state = 1
	var problem := session.open_merchant(porto.id)
	if not expect(problem.is_empty(), "the authored Porto trader opens stock: " + problem): return
	var tabs := {}
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.owner_id != porto.id: continue
		tabs[item.native_state["inventory_owner_ref"]] = true
		if not expect(session.merchant_price(porto.id, item.instance_id, true) > 0,
				"Porto's generated stock has a positive buy quote"): return
	if not expect(tabs.has_all([20, 21, 22]), "Porto fills all three authored merchant tabs"): return
	var hero_stock := _stock_ids(session, session.player_id)
	var hero_gold := session.hero_gold
	var first := _stock_ids(session, porto.id)
	problem = session.open_merchant(porto.id)
	if not expect(problem.is_empty() and not _stock_ids(session, porto.id).filter(
			func(id: int) -> bool: return first.has(id)).is_empty(), "same Porto reference partially refreshes: " + problem): return
	first = _stock_ids(session, porto.id)
	# Directed fixture: execute the original constructor from its owning Enter vector.
	var body: Dictionary = dialogue.table.procedure("Sector50040Enter")
	if not expect(body.get("offset") == 2878249 and body.get("length") == 901,
			"original second merchant vector is mounted"): return
	var records := dialogue.vm.decode(dialogue.code, body["offset"], body["length"])
	var birth := records.filter(func(record: Dictionary) -> bool: return record["offset"] == 2878536)
	session.quest_log.source_live_births = true
	var plan := dialogue.vm.prepare_records(birth, session.quest_log)
	if not expect(birth.size() == 1 and plan["ok"] and dialogue.vm.run_prepared(plan["records"], session.quest_log),
			"mounted second merchant constructor executes: " + session.quest_log.fill_error): return
	session.quest_log.source_live_births = false
	var other := _merchant(session, 2878536)
	if not expect(other != null and other.native_reference != porto.native_reference,
			"Sector50040Enter owns a distinct mounted type-692 trader"): return
	_place_at_merchant(session, other)
	var before_failure := session.snapshot()
	var metadata := session.native_definition_metadata
	session.native_definition_metadata = func(_definition: int) -> Dictionary:
		return {"error": "directed merchant constructor refusal"}
	problem = session.open_merchant(other.id)
	session.native_definition_metadata = metadata
	expect(problem == "directed merchant constructor refusal" and session.snapshot() == before_failure,
		"failed A-to-B stock generation preserves committed stock, reference watermark and RNG: " + problem)
	_place_at_merchant(session, porto)
	problem = session.open_merchant(porto.id)
	if not expect(problem.is_empty() and not _stock_ids(session, porto.id).filter(
			func(id: int) -> bool: return first.has(id)).is_empty(), "failed B open leaves A on its partial refresh path: " + problem): return
	first = _stock_ids(session, porto.id)
	_place_at_merchant(session, other)
	problem = session.open_merchant(other.id)
	var second := _stock_ids(session, other.id)
	if not expect(problem.is_empty() and not second.is_empty() and _stock_ids(session, porto.id).is_empty()
			and session.merchant_price(other.id, second[0], true) > 0,
			"A-to-B clears the old grid and generates buyable B stock with the normal quote: " + problem): return
	_place_at_merchant(session, porto)
	problem = session.open_merchant(porto.id)
	var returned := _stock_ids(session, porto.id)
	if not expect(problem.is_empty() and not returned.is_empty() and _stock_ids(session, other.id).is_empty()
			and not returned.any(func(id: int) -> bool: return first.has(id))
			and _stock_ids(session, session.player_id) == hero_stock and session.hero_gold == hero_gold,
			"B-to-A creates fresh A stock without touching the hero's inventory or gold: " + problem): return
	var saved := session.snapshot()
	var cold := GameSession.new_game(install, Vector2(3191.5, 2800.5))
	cold.quest_log.bind_runtime(cold)
	cold._source_bootstrap = session._source_bootstrap
	cold.dialogue_runtime = Dialogue.new(tree, cold.quest_log, dialogue.resources)
	if not expect(cold.error.is_empty() and Fixture.bind(cold).is_empty()
			and cold.dialogue_runtime.bootstrap(cold._source_bootstrap), "cold mount authored Gold world"): return
	cold.sim.interior._items = cold._native_items
	cold.sim.interior._creatures = cold._native_creatures
	problem = cold.restore(JSON.parse_string(JSON.stringify(saved, "", true, true)))
	if not expect(problem.is_empty() and cold.snapshot() == saved,
			"cold restore preserves checked stock and RNG before opening: " + problem): return
	problem = cold.open_merchant(porto.id)
	var reset := _stock_ids(cold, porto.id)
	if not expect(problem.is_empty() and not reset.is_empty() and not reset.any(func(id: int) -> bool: return returned.has(id)),
			"fresh merchant window starts unbound and fully refreshes on first open: " + problem): return
	var local_enter := cold.enter_sector(Vector2i(41,49), cold.dialogue_runtime.table, cold.dialogue_runtime.code)
	if not expect(local_enter.ok, "the route-side trader's original sector initializes: " + str(local_enter.get("error"))): return
	var roadside := _merchant(cold, 3180549)
	if not expect(roadside != null, "Sector41049Init creates the living trader shown in merc.bin"): return
	_place_at_merchant(cold, roadside)
	var before_unlisted := cold.snapshot()
	var placed_tags: Array = roadside.native_runtime["creation_tags"].duplicate(true)
	var foreign_tags := placed_tags.duplicate(true)
	foreign_tags[3][1] = Vector3i(2645,3165,0)
	roadside.native_runtime["creation_tags"] = foreign_tags
	var refused := cold.open_merchant(roadside.id)
	roadside.native_runtime["creation_tags"] = placed_tags
	if not expect(not refused.is_empty() and cold.snapshot() == before_unlisted,
			"the same actor type at an unlisted original placement cannot replace merchant stock"): return
	problem = cold.open_merchant(roadside.id)
	var roadside_stock := _stock_ids(cold, roadside.id)
	if not expect(problem.is_empty() and not roadside_stock.is_empty() and _stock_ids(cold, porto.id).is_empty()
			and cold.merchant_price(roadside.id, roadside_stock[0], true) > 0,
			"the original route-side trader serves normal stock without a dialogue flag: " + problem): return
	print("porto_merchant_check OK: mounted A → A, failed A → B, successful A → B → A, quotes and cold reset")


func _merchant(session: GameSession, offset: int) -> ActorState:
	for id: int in session.registry.ids():
		var actor := session.registry.get_actor(id)
		if actor.native_type == 692 and actor.native_runtime.get("source_offset") == offset:
			return actor
	return null


func _place_at_merchant(session: GameSession, merchant: ActorState) -> void:
	var hero := session.registry.get_actor(session.player_id)
	var floor_cell := Movement.native_cell(merchant.native_movement.world_position)
	session.sim.interior.place_focus(Vector2(floor_cell) + Vector2(0.5, 0.5), hero.native_type, merchant.support_layer)
	hero.support_ref = session.sim.interior.support_ref()
	hero.support_layer = session.sim.interior.support_layer()
	hero.native_movement.bind_native_position(Movement.cell_center(floor_cell), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	session._stamp_native_cell(hero)


func _stock_ids(session: GameSession, owner: int) -> Array[int]:
	var result: Array[int] = []
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.owner_id == owner and item.location == ItemInstances.Location.INVENTORY:
			result.append(item.instance_id)
	return result
