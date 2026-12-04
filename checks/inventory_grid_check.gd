extends "res://checks/check.gd"
## Backpack anchors belong to the session, survive Save/Load, and cannot overlap.
const ModManifest := preload("res://formats/mod_manifest.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := ModManifest.new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), "owned install mounts"):
		finish()
		return
	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(s.error.is_empty(), "native starting inventory initializes: " + s.error):
		finish()
		return
	expect(preload("res://checks/native_item_fixture.gd").bind(s).is_empty(), "source owners bind")
	var carried: Array[Dictionary] = []
	for row in s.inventory_rows():
		if int(row["location"]) == ItemInstances.Location.INVENTORY:
			carried.append(row)
	if not expect(not carried.is_empty() and carried.all(func(row: Dictionary) -> bool:
		return row.get("backpack_cell") is Vector2i and row.get("footprint") is Vector2i),
		"every carried instance exposes an authoritative backpack anchor and footprint"):
		finish()
		return
	var id := int(carried[0]["instance_id"])
	var reason := s.place_inventory_item(id, Vector2i(17, 5))
	expect(reason.is_empty(), "carried item moves to the requested free cells: " + reason)
	var cell: Variant = s.items.instance(id).native_state.get("backpack_cell")
	expect(cell == Vector2i(17, 5), "placement records the selected anchor, not a new first fit")
	var before := s.items.snapshot()
	expect(not s.place_inventory_item(id, Vector2i(-1, 0)).is_empty()
		and s.items.snapshot() == before, "out-of-grid placement preserves every instance")
	var fresh := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	expect(preload("res://checks/native_item_fixture.gd").bind(fresh).is_empty(), "fresh source owners bind")
	var saved := s.snapshot()
	expect(fresh.restore(saved).is_empty(), "matching saved layout restores")
	expect(fresh.items.instance(id).native_state.get("backpack_cell") == Vector2i(17, 5),
		"fresh restore retains a deliberately non-first-fit anchor")
	# Tampered anchors refuse before replacing live actor or item owners.
	for bad: Variant in [Vector2i(20, 0), Vector2i(0, 8), "0,0", Vector2i(0, 1)]:
		var malformed := saved.duplicate(true)
		var raw: Dictionary = ItemInstances.decode_native_state(malformed["items"][id - 1]["native_state"])
		raw["backpack_cell"] = bad
		malformed["items"][id - 1]["native_state"] = var_to_bytes(raw).hex_encode()
		var owner := fresh.items
		var retained := owner.snapshot()
		expect(not fresh.restore(malformed).is_empty() and fresh.items == owner
			and fresh.items.snapshot() == retained, "invalid/overlapping saved anchor is transactional: %s" % [bad])
	# Overlapping the moving item's own old cells is legal; other items stay put.
	var worn := 0
	for item: ItemInstances.Instance in s.items.all_instances():
		if item.location == ItemInstances.Location.EQUIPPED and item.slot == 13:
			worn = item.instance_id
			break
	if expect(worn > 0, "hero has a genuinely usable worn weapon"):
		expect(s.place_inventory_item(worn, Vector2i(12, 4)).is_empty(), "take off into selected cells")
		expect(s.place_inventory_item(worn, Vector2i(12, 5)).is_empty(),
			"moving a multi-cell item may overlap its own former rectangle")
		expect(s.items.instance(id).native_state.get("backpack_cell") == Vector2i(17, 5),
			"another item's anchor is not compacted during a move")
	_autosort(s)
	var legacy := saved.duplicate(true)
	for row: Dictionary in legacy["items"]:
		var state: Dictionary = ItemInstances.decode_native_state(row["native_state"])
		state.erase("backpack_cell")
		row["native_state"] = var_to_bytes(state).hex_encode()
	expect(fresh.restore(legacy).is_empty(), "pre-anchor schema17 saves migrate without losing items")
	expect(fresh.inventory_rows().all(func(row: Dictionary) -> bool:
		return int(row["location"]) != ItemInstances.Location.INVENTORY or row["backpack_cell"].x >= 0),
		"legacy carried instances receive valid first-fit anchors")
	expect(fresh.restore(saved).is_empty(), "capacity fixture restores the original saved anchors")
	_capacity(fresh)
	_full_autosort(fresh)
	_two_hand_swap(s)
	print("inventory_grid_check: session anchors and fresh restore OK")
	finish()


func _two_hand_swap(s: GameSession) -> void:
	if not expect(_mount_equip_source(s).is_empty(), "hand swap mounts the equip source"): return
	var hero := s.registry.get_actor(s.player_id)
	var carried: Array[int] = []
	for definition in [1200, 2242]:
		var payload := s.native_weapons().native_payload(s.native_items().weapon_row_of(definition))
		carried.append(s.items.import_record({"definition_id": definition, "source_type": definition,
			"source_ref": s._allocate_native_reference(), "source_relation": hero.native_reference,
			"source_flags": 0x4000, "native_inline": payload, "native_modifiers": []},
			ItemInstances.Location.INVENTORY, hero.id))
	if not expect(carried.min() > 0 and GameSession.InventoryGrid.arrange(s.items, hero.id,
			s.native_items(), s.native_weapons()).is_empty(), "real shield and two-handed sword fit the pack"): return
	var shield := carried[0]
	var blade := carried[1]
	var reason := s.equip_item(shield)
	if not expect(reason.is_empty(), "a shield equips alongside the starter sword: " + reason): return
	expect(s.hud_state().get("shield", 0) == s.items.instance(shield).definition_id,
		"the equipped shield is included in the live HUD weapon slot")
	reason = s.equip_item(blade)
	expect(reason.is_empty() and s.items.instance(blade).slot == 13
		and s.items.instance(shield).location == ItemInstances.Location.INVENTORY,
		"equipping the two-handed sword stores the shield safely: " + reason)
	reason = s.equip_item(shield)
	expect(reason.is_empty() and s.items.instance(shield).slot == 12
		and s.items.instance(blade).location == ItemInstances.Location.INVENTORY,
		"equipping the shield stores the two-handed sword safely: " + reason)


func _mount_equip_source(s: GameSession) -> String:
	var dir := s.install.path_join("bin/type_npc_seraphim")
	s.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, s.quest_log,
		Sacred.Resources.new(s.install.path_join("scripts/us/global.res")))
	s._source_bootstrap = Sacred.Startcode.new(dir)
	return s._bind_source_adapters(true)


func _capacity(s: GameSession) -> void:
	if not expect(_mount_equip_source(s).is_empty(), "full-pack equip uses the real script source bindings"):
		return
	var original_weapon := 0
	var incoming_weapon := 0
	var weapon_cell := Vector2i(16, 0)
	for item: ItemInstances.Instance in s.items.all_instances():
		if item.location == ItemInstances.Location.EQUIPPED and item.slot == 13:
			original_weapon = item.instance_id
			incoming_weapon = _copy_at(s, item, weapon_cell)
			break
	expect(incoming_weapon > 0, "full-pack fixture includes a compatible replacement weapon")
	var rows := s.inventory_rows()
	var sample: ItemInstances.Instance
	var rectangles: Array[Rect2i] = []
	for row in rows:
		if int(row["location"]) == ItemInstances.Location.INVENTORY:
			rectangles.append(Rect2i(row["backpack_cell"], row["footprint"]))
			if row["footprint"] == Vector2i.ONE:
				sample = s.items.instance(int(row["instance_id"]))
	if not expect(sample != null and original_weapon > 0, "capacity fixture has a 1x1 carried item and worn equipment"):
		return
	var last := 0
	for y in 8:
		for x in 20:
			var at := Vector2i(x, y)
			if rectangles.any(func(rect: Rect2i) -> bool: return rect.has_point(at)):
				continue
			last = _copy_at(s, sample, at)
			expect(last > 0, "synthetic copy of an owned descriptor imports")
	expect(GameSession.InventoryGrid.arrange(s.items, s.player_id,
		s.native_items(), s.native_weapons()).is_empty(), "exactly full grid is valid")
	var old_weapon_payload := s.items.instance(original_weapon).native_inline
	var equip_error := s.equip_item(incoming_weapon, 13)
	expect(equip_error.is_empty()
		and s.items.instance(incoming_weapon).slot == 13
		and s.items.instance(original_weapon).native_state.get("backpack_cell") == weapon_cell
		and s.items.instance(original_weapon).native_inline == old_weapon_payload,
		"full-pack weapon swap fits the displaced weapon into the newly freed cells: %s / %s / %s" % [
			equip_error, s.items.instance(incoming_weapon).slot,
			s.items.instance(original_weapon).native_state.get("backpack_cell")])
	var first := 0
	var second := 0
	for id in _anchors(s):
		var item := s.items.instance(id)
		if item.definition_id == sample.definition_id:
			if first == 0: first = id
			elif second == 0: second = id
	if expect(first > 0 and second > 0, "full pack has two distinct one-cell instances"):
		var anchors := _anchors(s)
		var a: Rect2i = anchors[first]
		var b: Rect2i = anchors[second]
		var first_payload := s.items.instance(first).native_inline
		var second_ref := s.items.instance(second).source_ref
		expect(s.place_inventory_item(first, b.position).is_empty(), "full pack accepts a one-item swap")
		anchors[first] = b
		anchors[second] = a
		expect(_anchors(s) == anchors and s.items.instance(first).native_inline == first_payload
			and s.items.instance(second).source_ref == second_ref, "swap exchanges only the two exact anchors")
		var snapshot := s.items.snapshot()
		var revision := s.items.revision
		expect(not s.place_inventory_item(incoming_weapon, b.position).is_empty() and s.items.snapshot() == snapshot
			and s.items.revision == revision, "failed full-pack displacement preserves all items and revision")
		var path := "user://inventory-swap-check.json"
		var fresh := GameSession.new_game(s.install, Vector2(3236.5, 2511.5))
		expect(preload("res://checks/native_item_fixture.gd").bind(fresh).is_empty(), "swap restore source mounts")
		expect(_mount_equip_source(fresh).is_empty(), "swap restore dialogue source mounts")
		var save_error := SaveStore.save(path, s.snapshot())
		var restore_error := fresh.restore(SaveStore.load(path, GameSession.SCHEMA)) if save_error.is_empty() else save_error
		expect(restore_error.is_empty() and fresh.items.snapshot() == snapshot,
			"full-pack swap preserves exact instances through disk Save/Load: " + restore_error)
	var owner := s.items
	var before := owner.snapshot()
	var refusal := s.unequip_item(incoming_weapon)
	expect(refusal == "backpack is full" and s.items == owner and owner.snapshot() == before,
		"full backpack refuses unequip without losing worn equipment: " + refusal)
	var hero := s.registry.get_actor(s.player_id)
	var at: Vector2i = s.items.instance(last).native_state["backpack_cell"]
	expect(s.drop_item(last, Movement.native_cell(hero.native_movement.world_position)).is_empty(),
		"dropping a genuine carried fixture frees one cell")
	expect(_copy_at(s, sample, at) > 0, "last free cell is filled again")
	owner = s.items
	before = owner.snapshot()
	refusal = s.pickup_item(last)
	expect(refusal == "backpack is full" and s.items == owner and owner.snapshot() == before,
		"full backpack refuses pickup and retains the ground item and every anchor: " + refusal)
	var gold_before := s.hero_gold
	var position := hero.native_movement.world_position
	var coin := {"definition": int(s._source_item_adapter._currency[0]), "quantity": 17,
		"reference": s.native_next_reference, "consumed": false,
		"position": Vector3i(position.x, position.y, 0),
		"support_layer": hero.support_layer, "support_ref": hero.support_ref}
	s.native_next_reference += 1
	s.native_currency.append(coin)
	var notifications: Array[Array] = []
	s.item_picked_up.connect(func(text: String, raw: Vector2i, layer: int, tint: Color, gold: bool) -> void:
		notifications.append([text, raw, layer, tint, gold]))
	s.pickup_animation_enabled = false
	var collected := s.collect_nearby(0)
	s.after_tick()
	s.after_tick()
	expect(s.hero_gold == gold_before + 17 and coin["consumed"],
		"a full backpack cannot starve nearby currency collection: %s" % [collected])
	expect(notifications == [["17 Gold", position, hero.support_layer, Color(0xffff80ff), true]],
		"one successful gold pickup uses the localized retail amount and hero anchor")
	expect(s.items == owner and owner.snapshot() == before,
		"automatic currency collection does not consume the refused ground item")


## 8342FA6 places the lowest (SORT_ORDER category, area) item first, so it
## lands at (0,0) in either scan; the toggle only changes the scan direction.
func _autosort(s: GameSession) -> void:
	var grid := GameSession.InventoryGrid
	var before := _anchors(s)
	var layouts: Array[Dictionary] = []
	for by_rows: bool in [false, true]:
		var revision := s.items.revision
		var reason := s.autosort_inventory(by_rows)
		var after := _anchors(s)
		layouts.append(after)
		expect(reason.is_empty() and s.items.revision == revision + 1, "autosort (rows=%s) commits: %s" % [by_rows, reason])
		expect(after.keys().size() == before.keys().size() and after.keys().all(func(id: int) -> bool: return before.has(id))
			and grid.arrange(s.items, s.player_id, s.native_items(), s.native_weapons()).is_empty(),
			"autosort (rows=%s) keeps every carried instance without overlap" % by_rows)
		var first := -1
		var best := Vector2i(1 << 30, 1 << 30)
		for id: int in after:
			var rect: Rect2i = after[id]
			var key := Vector2i(grid.SORT_ORDER.find(s.native_items().native_definition_kind(
				s.items.instance(id).definition_id)), rect.size.x * rect.size.y)
			if key.x < best.x or (key.x == best.x and key.y < best.y):
				best = key
			if rect.position == Vector2i.ZERO:
				first = id
		var rect0: Rect2i = after.get(first, Rect2i())
		expect(first > 0 and Vector2i(grid.SORT_ORDER.find(s.native_items().native_definition_kind(
			s.items.instance(first).definition_id)), rect0.size.x * rect0.size.y) == best,
			"autosort (rows=%s) starts with the earliest category's smallest item" % by_rows)
	expect(layouts[0] != layouts[1], "the toggle changes column fill to row fill")
	var kinds := {}
	for id: int in before:
		kinds[id] = s.native_items().native_definition_kind(s.items.instance(id).definition_id)
	print("autosort before=%s kinds=%s columns=%s rows=%s" % [before, kinds, layouts[0], layouts[1]])


## A full backpack either re-packs completely or refuses with no anchor changed.
func _full_autosort(s: GameSession) -> void:
	var owner := s.items
	var before := owner.snapshot()
	var reason := s.autosort_inventory(false)
	expect((reason.is_empty() and GameSession.InventoryGrid.arrange(s.items, s.player_id,
		s.native_items(), s.native_weapons()).is_empty())
		or (s.items == owner and owner.snapshot() == before), "full-grid autosort is transactional: " + reason)
	print("full-grid autosort: %s" % (reason if not reason.is_empty() else "repacked"))


func _anchors(s: GameSession) -> Dictionary:
	var out := {}
	for row in s.inventory_rows():
		if int(row["location"]) == ItemInstances.Location.INVENTORY:
			out[int(row["instance_id"])] = Rect2i(row["backpack_cell"], row["footprint"])
	return out


func _copy_at(s: GameSession, sample: ItemInstances.Instance, at: Vector2i) -> int:
	var reference := s.native_next_reference
	s.native_next_reference += 1
	return s.items.import_record({"definition_id": sample.definition_id, "source_type": sample.definition_id,
		"source_ref": reference, "source_flags": 2, "source_relation": 0,
		"native_inline": sample.native_inline, "native_modifiers": sample.native_modifiers,
		"native_state": {"inventory_owner_ref": s.registry.get_actor(s.player_id).native_reference,
			"backpack_cell": at}}, ItemInstances.Location.INVENTORY, s.player_id)
