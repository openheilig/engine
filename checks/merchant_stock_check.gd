extends "res://checks/check.gd"
const Stock := preload("res://world/merchant_stock.gd")
const Grid := preload("res://world/inventory_grid.gd")

func _init() -> void:
	super()
	const RAND_RANGE := 0x80000000
	for row: Array in [[0, 0, 5], [0, RAND_RANGE - 1, 5], [1, 0, 6], [1, RAND_RANGE - 1, 33],
			[2, 0, 8], [2, RAND_RANGE - 1, 30]]:
		expect(Stock.category(row[0], row[1]) == row[2], "each tab uses its authored first/last category")
	for slot: int in [200, 279, 280, 359, 360, 439]:
		var draw := (slot * RAND_RANGE + 509) / 510
		expect(Stock.category(2, draw) == 9, "three separate potion entries keep all 240 weight units")
	for row: Array in [[199, 20], [440, 8], [489, 8], [490, 30]]:
		var draw: int = (int(row[0]) * RAND_RANGE + 509) / 510
		expect(Stock.category(2, draw) == row[1], "cumulative rollover preserves the retail tab ordering")
	expect(Stock.category(3, 0) == 0 and Stock.category(0, RAND_RANGE) == 0,
		"unknown tabs and out-of-range draws cannot select stock")
	expect(Stock.sale_tab(9) == 2 and Stock.sale_tab(15) == 2 and Stock.sale_tab(5) == 0
		and Stock.sale_tab(6) == 1 and Stock.sale_tab(4) < 0,
		"sale routes stock by authored categories, including various-tab special cases")
	_check_storage()
	_check_favorite_pools()
	finish()

func _check_storage() -> void:
	var install := Sacred.find_install()
	var pak := install.path_join("pak")
	var definitions := Sacred.Items.new(Sacred.Pak.new(pak.path_join("items.pak")))
	var weapons := Sacred.Weapons.new(pak.path_join("weapon.pak"))
	var definition := 1242
	var descriptor := weapons.native_payload(definitions.weapon_row_of(definition))
	if not expect(descriptor.size() == 130, "owned early weapon has an actual descriptor"):
		return
	var items := ItemInstances.new()
	var row := {"definition_id": definition, "source_type": definition, "source_ref": 48,
		"source_flags": 2, "source_relation": 0, "native_inline": descriptor, "native_modifiers": []}
	var first := Stock.receive(items, 8, 20, row, definitions, weapons)
	if not expect(first.get("cell") == Vector2i.ZERO and first.get("id", 0) > 0,
			"the first stock item occupies the first native tab cell"):
		return
	var before := items.snapshot()
	expect(Stock.receive(items, 8, 20, row, definitions, weapons).has("error") and items.snapshot() == before,
		"duplicate stock references refuse without committing a slot")
	row["source_ref"] = 49
	var next := Stock.receive(items, 8, 20, row, definitions, weapons)
	expect(next.get("cell") == Vector2i(0, Grid.footprint(definition, definitions, weapons).y),
		"stock placement scans vertically first and skips the occupied footprint")
	var restored := ItemInstances.from_snapshot(JSON.parse_string(JSON.stringify(items.snapshot())))
	expect(restored != null and restored.instance(first["id"]).owner_id == 8
		and restored.instance(first["id"]).native_state["inventory_owner_ref"] == 20,
		"retained stock distinguishes trader identity from the destination tab inventory")
	var size := Grid.footprint(definition, definitions, weapons)
	for reference in range(50, 48 + (Grid.SIZE.x / size.x) * (Grid.SIZE.y / size.y)):
		row["source_ref"] = reference
		if not expect(Stock.receive(items, 8, 20, row, definitions, weapons).has("id"),
				"each fitting weapon can be placed in the tab"): return
	var full := items.snapshot()
	row["source_ref"] = 1000
	expect(Stock.receive(items, 8, 20, row, definitions, weapons).has("error") and items.snapshot() == full,
		"a full tab refuses the same incoming instance without consuming it")
	expect(Stock.receive(items, 8, 21, row, definitions, weapons).get("cell") == Vector2i.ZERO,
		"another tab owned by this merchant still has its own empty grid")

func _check_favorite_pools() -> void:
	var install := Sacred.find_install()
	var balance := Sacred.Balance.new(install)
	var result := balance.merchant_parts()
	if not expect(result.has("entries"), "collection6 decodes: " + str(result)): return
	var entries: Dictionary = result["entries"]
	expect(entries.keys() == [3, 4, 5, 7, 13, 24]
		and entries[7] == PackedInt32Array([1786, 1732, 1731, 1855, 1853, 1730, 1810, 1782])
		and entries[24] == PackedInt32Array([4067, 4071, 4070, 4068, 4072, 1773]),
		"installed pools preserve native skill IDs and weapon order")
	var truncated := Sacred.Balance.new(install)
	truncated._b = truncated._b.slice(0, 22275) # End of owned collection6 minus one byte.
	expect(truncated.merchant_parts().has("error"),
		"the reader cannot publish a partial favorite pool on truncation")
