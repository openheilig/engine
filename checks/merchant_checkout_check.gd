extends "res://checks/check.gd"
const Dialogue := preload("res://world/dialogue.gd")
const Fixture := preload("res://checks/native_item_fixture.gd")
const Stock := preload("res://world/merchant_stock.gd")
const Realization := preload("res://world/item_realization.gd")
const Grid := preload("res://world/inventory_grid.gd")
const Quote := preload("res://world/merchant_quote.gd")
const Movement := preload("res://world/movement.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), "owned install mounts"):
		finish()
		return
	var session := GameSession.new_game(install, Vector2(3252.5,2573.5))
	var dir := install.path_join("bin/type_npc_seraphim")
	var dialogue := Dialogue.new(dir, session.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = dialogue
	session.quest_log.bind_runtime(session)
	if not expect(Fixture.bind(session).is_empty() and dialogue.bootstrap(Sacred.Startcode.new(dir)), "owned world mounts"):
		finish()
		return
	session.sim.interior._items = session._native_items
	session.sim.interior._creatures = session._native_creatures
	session.ambient.rng_state = 1
	var entered := session.enter_sector(Vector2i(50, 40), dialogue.table, dialogue.code)
	if not expect(entered["ok"], str(entered.get("error", ""))):
		finish()
		return
	var merchant: ActorState
	for id: int in session.registry.ids():
		var actor := session.registry.get_actor(id)
		if actor.native_type == 692:
			merchant = actor
			break
	if expect(merchant != null, "sector actually constructs its trader"):
		expect(session.quest_marker_states().get(merchant.id) == 33,
			"the live Bellevue trader advertises its service even without a quest dialogue")
		var runtime := merchant.native_runtime
		var offset: int = runtime["source_offset"]
		var flags: int = runtime["flags512"]
		runtime["source_offset"] = -1
		runtime["flags512"] = 0x2000
		expect(session._is_merchant(merchant), "the authored trade service works without a special-case script offset")
		runtime["flags512"] = 0x1000
		expect(not session._is_merchant(merchant), "a smith-only service does not open a trader")
		runtime["source_offset"] = offset
		runtime["flags512"] = flags
		_check_checkout(session, merchant)
		_check_first_open(session, merchant.id)
		_check_merchant_armour(session)
	finish()

func _check_merchant_armour(session: GameSession) -> void:
	var type := 1700
	var inline := session._native_weapons.native_payload(session._native_items.weapon_row_of(type))
	var readers := session._realization_readers(inline)
	if not expect(not readers.has("error"), "authored category33 has a wpmod: " + str(readers.get("error", ""))): return
	var random_state: RefCounted = session.ambient.copy()
	var built := Realization.realize(2, 2, inline.decode_u32(0), 0, inline, false, 2, false, 0, readers, random_state.draw)
	if not expect(not built.has("error"), "the authored category33 merchant item realizes: " + str(built.get("error", ""))): return
	var result: PackedByteArray = built["native_inline"]
	expect(result.decode_u32(0) == type and result.decode_u32(8) > 0 and result != inline,
		"the stock item keeps its native type and takes a real rolled price and payload")

func _check_first_open(session: GameSession, merchant_id: int) -> void:
	var hero := session.registry.get_actor(session.player_id)
	if not expect(hero.native_motion.enter_native_idle().is_empty(), "the travelling hero owns an idle control before trade"): return
	var before: int = session.ambient.rng_state
	var handoff: Array[String] = []
	session.merchant_interaction.connect(func(id: int, result: String) -> void:
		if id == merchant_id: handoff.append(result), CONNECT_ONE_SHOT)
	if not expect(session.request_talk(merchant_id).get("ok", false), "the authored trader admits normal interaction"): return
	session._before_talk_tick(session.player_id)
	if not expect(handoff == [""], "normal interaction populates stock: " + str(handoff)): return
	var count := 0
	var tabs := {}
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.owner_id != merchant_id: continue
		count += 1
		tabs[item.native_state.get("inventory_owner_ref")] = true
		expect(item.source_ref > 0 and item.native_state.get(Grid.KEY) is Vector2i,
			"generated stock has a native reference and a tab anchor")
		expect(session.merchant_price(merchant_id, item.instance_id, true) > 0,
			"generated stock definition %d gets a buy quote" % item.definition_id)
	expect(count > 3 and tabs.size() == 3 and session.ambient.rng_state != before,
		"one first open fills three tabs from the continued RNG")
	var saved := session.snapshot()
	var restored := session.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(restored.is_empty(), "generated stock reloads: " + restored): return
	expect(session.snapshot() == saved, "loading stock does not roll another shelf")
	hero = session.registry.get_actor(session.player_id)
	var guard := 0
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.owner_id != merchant_id or session.native_items().category_of(item.definition_id) != 13:
			continue
		if session._item_admission(hero, item).is_empty() and session._native_slot(hero, item) == 12:
			guard = item.instance_id
			break
	if not expect(guard != 0, "authored generated stock includes an admissible shield"): return
	var protection: float = hero.native_profile["armour"][0]
	var quote := session.merchant_price(merchant_id, guard, true)
	session.hero_gold = quote
	if not expect(session.merchant_checkout(merchant_id, guard, true, quote).is_empty(), "buy the shield from generated stock"): return
	var problem := session.equip_item(guard)
	if not expect(problem.is_empty(), "equip the actual bought shield: " + problem): return
	expect(session.items.instance(guard).slot == 12 and hero.native_runtime["shield"]
		and hero.native_profile["armour"][0] > protection, "worn shield contributes physical protection")
	var worn := session.snapshot()
	if not expect(session.restore(JSON.parse_string(JSON.stringify(worn))).is_empty(), "reload the equipped shield"): return
	hero = session.registry.get_actor(session.player_id)
	expect(session.items.instance(guard).slot == 12 and hero.native_profile["armour"][0] > protection,
		"reload retains the shield and its protection")
	expect(session.unequip_item(guard).is_empty() and is_equal_approx(hero.native_profile["armour"][0], protection),
		"unequip removes the protection and returns the same instance")
	if not expect(session.restore(saved).is_empty(), "restore the original unmodified stock fixture"): return
	if not expect(session.open_merchant(merchant_id).is_empty(), "a repeat visit refreshes stock"): return
	var refreshed := session.snapshot()
	expect(refreshed["ambient_source"] != saved["ambient_source"] and refreshed["hero_gold"] == saved["hero_gold"],
		"repeat visits consume refresh draws but do not touch the wallet")
	if not expect(session.restore(saved).is_empty(), "restore the shelf before refresh"): return
	expect(session.open_merchant(merchant_id).is_empty() and session.snapshot() == refreshed,
		"the same saved owner stock and RNG reproduce the repeat visit")

func _pacify_record(dialogue: RefCounted, region: int) -> Dictionary:
	var span: Dictionary = dialogue.table.procedure("befriedet_rg%d" % region)
	if not span.is_empty():
		for record: Dictionary in dialogue.vm.decode(dialogue.code, span["offset"], span["length"]):
			if record["op"] == 124 and record["args"] == [[11, region]]:
				return record
	return {}


func _check_regional_prices(session: GameSession, merchant: int, id: int, buy: int) -> void:
	var hero := session.registry.get_actor(session.player_id)
	var region := session.map_region(Movement.native_cell(hero.native_movement.world_position) / Sacred.SECT)
	var dialogue := session.dialogue_runtime
	var local := _pacify_record(dialogue, region)
	var remote := _pacify_record(dialogue, 2 if region == 1 else 1)
	if not expect(not local.is_empty() and not remote.is_empty(), "owned standing records for the hero and a different region (%d)" % region): return
	var before := session.snapshot()
	var effects := session.quest_log.effects
	var effect_count := effects.size()
	var cue := {"kind": "PlaySound", "name": "SOUND_FX_REGIONPACIFIED01_SERA"}
	var damaged: PackedByteArray = dialogue.code.slice(local["offset"], local["offset"] + local["length"])
	damaged.encode_u32(5, 256)
	expect(not dialogue.vm.run(damaged, 0, damaged.size(), session.quest_log) and session.snapshot() == before,
		"out-of-range regional standing aborts without changing live state or queuing a voice cue")
	expect(dialogue.vm.run(dialogue.code, remote["offset"], remote["length"], session.quest_log)
		and session.merchant_price(merchant, id, true) == buy, "pacifying another region does not reduce the local quote")
	expect(effects.size() == effect_count + 1 and effects.back() == cue,
		"the native forced cue uses the local hero voice even for a remote region")
	var expected := Quote.price(session.items.instance(id), session._native_balance, 2.27999997138977,
		session._skill_total(hero, 21), session.hero_level, int(hero.native_profile["attributes"][5]), true)
	var prepared: Dictionary = dialogue.vm.prepare(dialogue.code, local["offset"], local["length"], session.quest_log)
	expect(prepared["ok"] and session.merchant_price(merchant, id, true) == buy \
		and effects.size() == effect_count + 1, "admission alone cannot reduce the quote or queue the cue")
	if not expect(prepared["ok"] and dialogue.vm.run_prepared(prepared["records"], session.quest_log), "local retail opcode executes"): return
	expect(expected > 0 and expected < buy and session.merchant_price(merchant, id, true) == expected,
		"local standing reduces the source-backed quote to %d" % expected)
	expect(dialogue.vm.run_prepared(prepared["records"], session.quest_log)
		and session.merchant_price(merchant, id, true) == expected \
		and effects.size() == effect_count + 3 and effects.back() == cue,
		"the forced cue repeats on execution without compounding the price factor")
	var applied := session.snapshot()
	expect(session.merchant_checkout(merchant, id, true, buy) == "The item or merchant quote is no longer available."
		and session.snapshot() == applied, "an open confirmation cannot complete at its old price")
	var invalid := applied.duplicate(true)
	var native: Dictionary = ActorState.decode_source_data(invalid["native_world"])
	native["context"]["pacified_trade_regions"][256] = true
	invalid["native_world"] = var_to_bytes(native).hex_encode()
	expect(not session.restore(JSON.parse_string(JSON.stringify(invalid))).is_empty() and session.snapshot() == applied,
		"invalid saved standing refuses without changing the live quote")
	expect(session.restore(JSON.parse_string(JSON.stringify(applied))).is_empty()
		and session.merchant_price(merchant, id, true) == expected, "save/load preserves applied standing and the resulting quote")
	expect(session.quest_log.effects.size() == effect_count + 3 \
		and session.quest_log.effects.back() == cue, "pending authored voice survives the existing effect lifetime")
	expect(session.restore(before).is_empty() and session.merchant_price(merchant, id, true) == buy \
		and session.quest_log.effects.size() == effect_count,
		"restoring the prior save clears the standing changes")


func _check_checkout(session: GameSession, merchant: ActorState) -> void:
	var definition := 1242
	var inline := session._native_weapons.native_payload(session._native_items.weapon_row_of(definition))
	var readers := session._realization_readers(inline)
	if not expect(not readers.has("error"), str(readers.get("error", ""))): return
	var built := Realization.realize(2, 2, inline.decode_u32(0), 0, inline, false, 2, false, 0, readers, session.ambient.draw)
	if not expect(not built.has("error"), str(built.get("error", ""))): return
	var reference := session._allocate_native_reference()
	var received := Stock.receive(session.items, merchant.id, 20, {"definition_id": definition,
		"source_type": definition, "source_ref": reference, "source_flags": 2,
		"native_inline": built["native_inline"], "native_modifiers": built["native_modifiers"]},
		session._native_items, session._native_weapons)
	if not expect(received.has("id"), "stock fixture places the realized item"): return
	var id: int = received["id"]
	var before := session.items.snapshot()
	var original_gold := session.hero_gold
	var buy := session.merchant_price(merchant.id, id, true)
	if not expect(buy > 0, "the stock reference gets a source quote: %d" % buy): return
	expect(session.items.snapshot() == before and session.hero_gold == original_gold,
		"reading and discarding a quote cannot reserve an item or spend gold")
	_check_regional_prices(session, merchant.id, id, buy)
	session.hero_gold = buy - 1
	expect(not session.merchant_checkout(merchant.id, id, true, buy).is_empty()
		and session.items.snapshot() == before and session.hero_gold == buy - 1,
		"one gold short cannot change either wallet or inventory")
	session.hero_gold = buy
	expect(not session.merchant_checkout(merchant.id, id, true, buy - 1).is_empty()
		and session.items.snapshot() == before, "changed quotes cannot commit")
	_check_full_backpack(session, merchant.id, id, buy)
	var refusal := session.merchant_checkout(merchant.id, id, true, buy)
	if not expect(refusal.is_empty(), "exact gold admits a purchase: " + refusal): return
	var purchased := session.items.instance(id)
	expect(session.hero_gold == 0 and purchased.owner_id == session.player_id and purchased.source_ref == reference
		and purchased.native_state.get(Grid.KEY) is Vector2i, "purchase moves one real instance into the backpack")
	expect(not session.merchant_checkout(merchant.id, id, true, buy).is_empty() and session.hero_gold == 0,
		"duplicate buy cannot debit twice")
	var sell := session.merchant_price(merchant.id, id, false)
	if not expect(sell > 0 and sell < buy and session.merchant_checkout(merchant.id, id, false, sell).is_empty(),
		"the same instance can be sold using the lower source sell quote"): return
	expect(session.hero_gold == sell and session.items.instance(id).owner_id == merchant.id,
		"sale credits the quote and returns the same instance to stock")
	expect(not session.merchant_checkout(merchant.id, id, false, sell).is_empty() and session.hero_gold == sell,
		"duplicate sale cannot credit twice")
	var saved := session.snapshot()
	if not expect(not saved.is_empty() and session.restore(JSON.parse_string(JSON.stringify(saved))).is_empty(), "sale can be restored"): return
	expect(session.hero_gold == sell and session.items.instance(id).to_dict() in saved["items"]
		and session.merchant_price(merchant.id, id, true) == buy,
		"wallet, item, and buy-back quote survive reload")
	var corrupted := saved.duplicate(true)
	for row: Dictionary in corrupted["items"]:
		if int(row["instance_id"]) != id: continue
		var state: Dictionary = ItemInstances.decode_native_state(row["native_state"])
		state[Grid.KEY] = Vector2i(-1, 0)
		row["native_state"] = var_to_bytes(state).hex_encode()
		break
	expect(not session.restore(corrupted).is_empty() and session.snapshot() == saved,
		"corrupt merchant stock coordinates refuse before committing the loaded wallet or item state")

func _check_full_backpack(session: GameSession, merchant_id: int, stock_id: int, price: int) -> void:
	var original := session.items
	var filled := session._stage_items()
	var used := PackedByteArray()
	used.resize(Grid.SIZE.x * Grid.SIZE.y)
	for item: ItemInstances.Instance in filled.all_instances():
		if item.owner_id == session.player_id and item.location == ItemInstances.Location.INVENTORY:
			if item.definition_id in Grid.COSMETIC_HAIR:
				expect(session.merchant_price(merchant_id, item.instance_id, false) < 0,
					"the trader cannot quote cosmetic hair as a sellable item")
				continue
			Grid.mark(used, item.native_state[Grid.KEY],
				Grid.footprint(item.definition_id, session._native_items, session._native_weapons))
	var definition := 5171
	if not expect(Grid.footprint(definition, session._native_items, session._native_weapons) == Vector2i.ONE,
			"the mounted healing potion can fill the remaining single cells"): return
	var payload := session._native_weapons.native_payload(session._native_items.weapon_row_of(definition))
	for index in used.size():
		if used[index] != 0: continue
		var cell := Vector2i(index % Grid.SIZE.x, index / Grid.SIZE.x)
		var added := filled.import_record({"definition_id": definition, "source_type": definition,
			"source_ref": 1000 + index, "source_flags": 2, "source_relation": 0,
			"native_inline": payload, "native_modifiers": [],
			"native_state": {Grid.KEY: cell, "inventory_owner_ref": 1}},
			ItemInstances.Location.INVENTORY, session.player_id)
		if not expect(added > 0, "a real potion occupies the remaining cell"): return
	session.items = filled
	var before := filled.snapshot()
	expect(session.merchant_checkout(merchant_id, stock_id, true, price) == "backpack is full"
		and session.hero_gold == price and session.items.snapshot() == before,
		"a full backpack does not debit gold or remove the stock item")
	session.items = original
