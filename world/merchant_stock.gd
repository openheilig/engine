extends RefCounted
const Grid := preload("res://world/inventory_grid.gd")
const Loot := preload("res://world/loot_roll.gd")
const Realization := preload("res://world/item_realization.gd")
const SourceItems := preload("res://world/source_item_metadata.gd")
## Ordered tabs from 8593D48, weights from 81599CA / LGP 086E08A0.
## 85902BA includes duplicate rows in the cumulative roll.
const TABS := [[5], [6, 13, 17, 19, 21, 25, 23, 18, 22, 24, 29, 33],
	[8, 16, 28, 20, 9, 9, 9, 8, 30]]
const WEIGHTS := {5: 100, 6: 100, 8: 50, 9: 80, 13: 60, 16: 30, 17: 60,
	18: 50, 19: 40, 20: 70, 21: 40, 22: 40, 23: 40, 24: 30, 25: 40,
	28: 50, 29: 20, 30: 20, 33: 75}
const TOTALS := [100, 595, 510]
const CURRENCY := [5132, 5133, 5134, 5135] # 8159936 / LGP 087930C8.
const RAND_UNIT := 1.0 / 2147483648.0

static func category(tab: int, draw: int) -> int:
	if tab < 0 or tab >= TABS.size() or draw < 0 or draw >= 0x80000000:
		return 0
	var cursor: int = draw * TOTALS[tab] >> 31 # 8646F36: rand() * 2^-31.
	for kind: int in TABS[tab]:
		cursor -= int(WEIGHTS[kind])
		if cursor < 0:
			return kind
	return 0

## 46/7 also offers categories 7, 28 and 15 to any tab that accepts kind 8.
static func sale_tab(kind: int) -> int:
	if kind in [7, 15]:
		return 2
	for tab in TABS.size():
		if kind in TABS[tab]:
			return tab
	return -1

## Shared by placement and save preflight; malformed stock cannot be treated
## as free space or as a full but otherwise valid tab.
static func occupy(used: PackedByteArray, item: ItemInstances.Instance,
		items: Sacred.Items, weapons: Sacred.Weapons) -> bool:
	var cell: Variant = item.native_state.get(Grid.KEY)
	if not cell is Vector2i or not items.has_definition(item.definition_id):
		return false
	var size := Grid.footprint(item.definition_id, items, weapons)
	if not Grid.vacant(used, cell, size):
		return false
	Grid.mark(used, cell, size)
	return true

## 8590F88 checks the destination grid before constructing a stock instance.
## A merchant's actor ID and its tab's native inventory ID are separate.
static func first_fit(stock: ItemInstances, merchant: int, inventory: int, definition: int,
		items: Sacred.Items, weapons: Sacred.Weapons) -> Vector2i:
	var absent := Vector2i(-1, -1)
	if stock == null or merchant <= 0 or inventory < 20 or inventory > 31 \
			or items == null or not items.has_definition(definition):
		return absent
	var occupied := PackedByteArray()
	occupied.resize(Grid.SIZE.x * Grid.SIZE.y)
	for item: ItemInstances.Instance in stock.all_instances():
		if item.location != ItemInstances.Location.INVENTORY or item.owner_id != merchant \
				or item.native_state.get("inventory_owner_ref") != inventory:
			continue
		if not occupy(occupied, item, items, weapons):
			return absent
	return Grid.first_fit(occupied, Grid.footprint(definition, items, weapons))

static func receive(stock: ItemInstances, merchant: int, inventory: int, record: Dictionary,
		items: Sacred.Items, weapons: Sacred.Weapons) -> Dictionary:
	var definition: Variant = record.get("definition_id")
	if not definition is int:
		return {"error": "Merchant stock requires a native definition."}
	var cell := first_fit(stock, merchant, inventory, definition, items, weapons)
	if cell.x < 0:
		return {"error": "Merchant stock has no valid space in this tab."}
	var native_state: Variant = record.get("native_state", {})
	if not native_state is Dictionary:
		return {"error": "Merchant stock requires a valid item state."}
	var stored := record.duplicate()
	stored["native_state"] = native_state.duplicate()
	stored["native_state"]["inventory_owner_ref"] = inventory
	stored["native_state"][Grid.KEY] = cell
	stored["source_relation"] = 0
	var id := stock.import_record(stored, ItemInstances.Location.INVENTORY, merchant)
	return {"id": id, "cell": cell} if id > 0 else {"error": stock.error}

## 46/8 fills the shared tabs after a changed reference resets their stock,
## or partially refreshes the tabs when the window owner still matches.
static func populate(stock: ItemInstances, merchant: int, merchant_level: int, next_ref: int,
		hero: Dictionary, readers: Dictionary, realization_readers: Callable, random_draw: Callable,
		reopening: bool) -> Dictionary:
	var source := Loot.Producer.new()
	source.hero = hero
	source.readers = readers
	source.difficulty = int(readers.difficulty)
	source.random_draw = random_draw
	source.factory_type = SourceItems.factory_type
	var parts: Dictionary = readers.parts
	var skills := parts.keys()
	skills.sort()
	var level := int(hero.level)
	var trading := float(int(hero.skill_ranks.get(21, 0)) & 0xff) / (level + 1.0) * 10.5
	var high := int(minf(trading, 10.0) + 2.0)
	var low := mini(high - 1, int((trading + 2.0) * 0.25))
	for tab in TABS.size():
		var inventory := 20 + tab
		var refill := 0
		if reopening and source.draw(2) != 0:
			var removed := _cull(stock, merchant, inventory, source)
			if removed > 0: refill = source.inclusive(1, 2 * removed)
		if not reopening or refill > 0:
			var limit := 20 + 10 * clampi(merchant_level / 20, 0, 5) + int(source.raw_draw() * RAND_UNIT * 10.0)
			var count := int(source.raw_draw() * RAND_UNIT * (limit - 10) + 10.0)
			if refill > 0: count = refill
			if category(tab, source.raw_draw()) == 5:
				var skill := 0
				var best := 0
				for candidate: int in skills:
					var rank := int(hero.skill_ranks.get(candidate, 0)) & 0xff
					if rank > best or (rank == best and source.draw(2) != 0):
						skill = candidate
						best = rank
				if skill != 0:
					var pool: PackedInt32Array = parts[skill]
					var favorite := pool[source.inclusive(0, pool.size() - 1)]
					next_ref += _offer(stock, merchant, inventory, favorite, source.inclusive(low, high),
						next_ref, source, realization_readers) & 1
			var misses := 0
			for attempt in count:
				if not source.error.is_empty() or misses > 4: break
				var kind := category(tab, source.raw_draw())
				if kind == 28: continue
				var rarity := source.inclusive(low, high)
				var preference := int(hero.type) if source.draw(2) == 0 else 0
				var chosen_level := int(level + source.raw_draw() * RAND_UNIT * (level / 3 + 6))
				var definition := source.picker(kind, preference, 0, rarity, chosen_level)
				next_ref += source.temporary_instances.size()
				source.temporary_instances.clear()
				source.allocation_events.clear()
				if definition in CURRENCY or _has_definition(stock, merchant, inventory, definition): continue
				var added := _offer(stock, merchant, inventory, definition, rarity, next_ref, source, realization_readers)
				next_ref += added & 1
				misses += 1 if added < 2 else 0
		if 9 in TABS[tab] and _potion_count(stock, merchant, inventory, readers.items) <= 7:
			var potion_count := int(source.raw_draw() * RAND_UNIT * 12.0 + 4.0)
			for index in potion_count:
				if not source.error.is_empty(): break
				next_ref += _offer(stock, merchant, inventory, source.potion(-1, 2), 0,
					next_ref, source, realization_readers) & 1
		if not source.error.is_empty(): return {"error": source.error}
	return {"next_reference": next_ref}

## 8590CB2 samples grid positions, not items; covered cells resolve to their anchor.
static func _cull(stock: ItemInstances, merchant: int, inventory: int, source: Loot.Producer) -> int:
	var removed := 0
	var attempts := int(source.raw_draw() * RAND_UNIT * 5.0)
	for attempt in attempts:
		var cell := Vector2i(int(source.raw_draw() * RAND_UNIT * Grid.SIZE.x),
			int(source.raw_draw() * RAND_UNIT * Grid.SIZE.y))
		for item: ItemInstances.Instance in stock.all_instances():
			if item.owner_id != merchant or item.location != ItemInstances.Location.INVENTORY \
					or item.native_state.get("inventory_owner_ref") != inventory:
				continue
			var size := Grid.footprint(item.definition_id, source.readers.items, source.readers.weapons)
			if Rect2i(item.native_state[Grid.KEY], size).has_point(cell):
				stock.despawn(item.instance_id)
				removed += 1
				break
	return removed

static func _has_definition(stock: ItemInstances, merchant: int, inventory: int, definition: int) -> bool:
	for item: ItemInstances.Instance in stock.all_instances():
		if item.owner_id == merchant and item.location == ItemInstances.Location.INVENTORY \
				and item.native_state.get("inventory_owner_ref") == inventory and item.definition_id == definition:
			return true
	return false

static func _potion_count(stock: ItemInstances, merchant: int, inventory: int, items: Sacred.Items) -> int:
	var count := 0
	for item: ItemInstances.Instance in stock.all_instances():
		if item.owner_id == merchant and item.location == ItemInstances.Location.INVENTORY \
				and item.native_state.get("inventory_owner_ref") == inventory and items.category_of(item.definition_id) == 9:
			count += 1
	return count

## Low bit: created one reference. 8590F88 reports success only for realization.
static func _offer(stock: ItemInstances, merchant: int, inventory: int, definition: int, rarity: int,
		reference: int, source: Loot.Producer, realization_readers: Callable) -> int:
	definition = SourceItems.factory_type(definition)
	var items: Sacred.Items = source.readers.items
	var weapons: Sacred.Weapons = source.readers.weapons
	if first_fit(stock, merchant, inventory, definition, items, weapons).x < 0:
		return 0
	var metadata := source.meta(definition)
	if not source.error.is_empty() or not bool(metadata.creation_admitted):
		return 0
	var descriptor := source.payload(definition).duplicate()
	if descriptor.size() != 130:
		source.fail("Merchant definition %d lacks its inline descriptor" % definition)
		return 0
	descriptor.encode_u32(4, descriptor.decode_u32(4) | 0x40200000)
	var modifiers: Array = []
	var name_roll: Dictionary = {}
	var realized := not bool(metadata.skip_realization)
	if realized:
		var variant := source.variant_draw()
		var level := int(source.hero.level)
		if source.draw(2) != 0:
			level = source.inclusive(int(level * 0.9800000190734863), int(level * 1.1))
		var stat_type := descriptor.decode_u32(0)
		var record := source.wp_record(stat_type)
		# 83711A6 leaves these already-placed base items unchanged; 8590F88
		# has still consumed its variant/level draws and returns success.
		if record >= 0 and source.field(record, 38) != 29 and items.category_of(stat_type) != 16:
			var tables: Dictionary = realization_readers.call(descriptor)
			if tables.has("error"):
				source.fail("Merchant item %d: %s" % [definition, tables.error])
				return 0
			var built := Realization.realize(maxi(1, level), rarity, stat_type, 0,
				descriptor, false, variant, false, 0, tables, source.raw_draw)
			if built.has("error"):
				source.fail("Merchant item %d (stat type %d, category %d): %s" % [
					definition, stat_type, items.category_of(stat_type), built.error])
				return 0
			descriptor = built.native_inline
			modifiers = built.native_modifiers
			name_roll = built.source_name_roll
	var received := receive(stock, merchant, inventory, {"definition_id": definition,
		"source_type": definition, "source_ref": reference, "source_flags": int(metadata.instance_flags),
		"native_inline": descriptor, "native_modifiers": modifiers,
		"native_state": {"realization": {"source_name_roll": name_roll}} if not name_roll.is_empty() else {}}, items, weapons)
	if received.has("error"):
		source.fail(str(received.error))
		return 0
	return 3 if realized else 1
