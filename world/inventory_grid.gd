extends RefCounted
## Authored transcription: 8347044 grid, 81390F0 footprint, 834210C first fit,
## 83422B2 vacancy, 834645E retained cells and 8342FA6/83429F2 autosort.
## Occupancy is derived, never saved.
const SIZE := Vector2i(20, 8)
const KEY := "backpack_cell"
const KIND_FOOTPRINT := {5: Vector2i(1, 3), 6: Vector2i(2, 3), 13: Vector2i(2, 3),
	16: Vector2i(1, 2), 17: Vector2i(2, 2), 18: Vector2i(2, 2), 19: Vector2i(2, 1),
	21: Vector2i(2, 2), 22: Vector2i(2, 2), 23: Vector2i(2, 2), 24: Vector2i(2, 1)}
const LONG_KIND5 := [1715, 1716, 1717, 1736, 1763, 1766]
## 86F46D4: 8342FA6's category placement order. Kinds 32/34 are absent and
## kind 0 repeats; see autosort().
const SORT_ORDER := [28, 30, 31, 8, 20, 9, 15, 14, 16, 5, 17, 18, 19, 6, 13, 21,
	22, 23, 24, 25, 29, 33, 0, 10, 11, 12, 27, 1, 26, 7, 2, 3, 4, 0, 0]

const COSMETIC_HAIR := [4007, 4028]

static func footprint(definition: int, items: Sacred.Items, weapons: Sacred.Weapons) -> Vector2i:
	if definition == 4007:
		return Vector2i(2, 2)
	if weapons != null:
		var row := weapons.raw_row(items.weapon_row_of(definition))
		if row.size() > 29 and row[28] != 0 and row[29] != 0:
			return Vector2i(row[28], row[29])
	var kind := items.native_definition_kind(definition)
	if kind == 5 and definition in LONG_KIND5:
		return Vector2i(1, 4)
	return KIND_FOOTPRINT.get(kind, Vector2i.ONE)

static func in_bounds(cell: Vector2i, size: Vector2i, height := SIZE.y) -> bool:
	return cell.x >= 0 and cell.y >= 0 and size.x > 0 and size.y > 0 \
		and cell.x + size.x <= SIZE.x and cell.y + size.y <= height

static func vacant(used: PackedByteArray, cell: Vector2i, size: Vector2i) -> bool:
	if not in_bounds(cell, size, used.size() / SIZE.x):
		return false
	for y in size.y:
		for x in size.x:
			if used[(cell.y + y) * SIZE.x + cell.x + x] != 0:
				return false
	return true

static func mark(used: PackedByteArray, cell: Vector2i, size: Vector2i) -> void:
	for y in size.y:
		for x in size.x:
			used[(cell.y + y) * SIZE.x + cell.x + x] = 1

## 834210C: false scans columns (x outer), true scans the linear cell index.
static func first_fit(used: PackedByteArray, size: Vector2i, by_rows := false) -> Vector2i:
	if by_rows:
		for index in used.size():
			var cell := Vector2i(index % SIZE.x, index / SIZE.x)
			if vacant(used, cell, size):
				return cell
		return Vector2i(-1, -1)
	for x in SIZE.x - size.x + 1:
		for y in used.size() / SIZE.x - size.y + 1:
			if vacant(used, Vector2i(x, y), size):
				return Vector2i(x, y)
	return Vector2i(-1, -1)

## 8342FA6 autoSortItems: lift every anchored item in row-major anchor order
## (8346F6E), bucket by definition kind (81171DE), exchange-sort each bucket by
## area, then refit in SORT_ORDER. If that runs out of room, 83429F2's "dumb"
## pass refits the whole list with the reverse comparison; if that fails too the
## layout is unchanged. Only a complete success writes anchors.
## shortcut: a kind outside SORT_ORDER (32, 34, >=35) refuses -- retail would
## drop it from the grid. Kind 0 is placed once, not again at slots 33/34.
static func autosort(container: ItemInstances, owner: int, items: Sacred.Items,
		weapons: Sacred.Weapons, by_rows: bool) -> String:
	var lifted: Array[Dictionary] = []
	for item: ItemInstances.Instance in container.all_instances():
		if item.owner_id != owner or item.location != ItemInstances.Location.INVENTORY \
				or item.definition_id in COSMETIC_HAIR:
			continue
		var cell: Variant = item.native_state.get(KEY)
		if not cell is Vector2i:
			return "backpack anchor is missing"
		var kind := items.native_definition_kind(item.definition_id)
		if kind not in SORT_ORDER:
			return "autosort has no category slot for item kind %d" % kind
		lifted.append({"item": item, "kind": kind, "cell": cell,
			"size": footprint(item.definition_id, items, weapons)})
	lifted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["cell"].y < b["cell"].y or (a["cell"].y == b["cell"].y and a["cell"].x < b["cell"].x))
	var ordered: Array[Dictionary] = []
	var seen := {}
	for kind: int in SORT_ORDER:
		if seen.has(kind):
			continue
		seen[kind] = true
		ordered.append_array(_exchange_sort(lifted.filter(func(row: Dictionary) -> bool:
			return row["kind"] == kind), false))
	var cells := _refit(ordered, by_rows)
	if cells.is_empty() and not ordered.is_empty():
		ordered = _exchange_sort(lifted, true)
		cells = _refit(ordered, by_rows)
		if cells.is_empty():
			return "backpack has no room to sort"
	for i in ordered.size():
		(ordered[i]["item"] as ItemInstances.Instance).native_state[KEY] = cells[i]
	return ""

## The sorts' literal all-pairs swap loop: 8342FA6 swaps when area[k] < area[m]
## (smallest first), 83429F2 when area[m] < area[k] (largest first).
static func _exchange_sort(rows: Array[Dictionary], largest_first: bool) -> Array[Dictionary]:
	var out := rows.duplicate()
	for k in out.size():
		for m in out.size():
			if k == m:
				continue
			var area_k: int = out[k]["size"].x * out[k]["size"].y
			var area_m: int = out[m]["size"].x * out[m]["size"].y
			if (area_m < area_k) if largest_first else (area_k < area_m):
				var swap: Dictionary = out[k]
				out[k] = out[m]
				out[m] = swap
	return out

static func _refit(rows: Array[Dictionary], by_rows: bool) -> Array[Vector2i]:
	var used := PackedByteArray()
	used.resize(SIZE.x * SIZE.y)
	var cells: Array[Vector2i] = []
	for row in rows:
		var cell := first_fit(used, row["size"], by_rows)
		if cell.x < 0:
			return []
		mark(used, cell, row["size"])
		cells.append(cell)
	return cells

## Existing anchors are immutable here. Newly acquired/legacy items get first
## fit only after all retained anchors validate; a refusal changes no instance.
static func arrange(container: ItemInstances, owner: int, items: Sacred.Items,
		weapons: Sacred.Weapons, location := ItemInstances.Location.INVENTORY) -> String:
	var used := PackedByteArray()
	used.resize(SIZE.x * (10 if location == ItemInstances.Location.HERO_CHEST else SIZE.y))
	var pending: Array[ItemInstances.Instance] = []
	for item: ItemInstances.Instance in container.all_instances():
		if item.owner_id != owner or item.location != location \
				or item.definition_id in COSMETIC_HAIR:
			continue
		if not item.native_state.has(KEY):
			pending.append(item)
			continue
		var cell: Variant = item.native_state[KEY]
		var size := footprint(item.definition_id, items, weapons)
		if not cell is Vector2i or not vacant(used, cell, size):
			return "backpack anchor is invalid or overlaps another item"
		mark(used, cell, size)
	pending.sort_custom(func(a: ItemInstances.Instance, b: ItemInstances.Instance) -> bool:
		return a.instance_id < b.instance_id)
	var assignments: Array[Vector2i] = []
	for item in pending:
		var size := footprint(item.definition_id, items, weapons)
		var cell := first_fit(used, size)
		if cell.x < 0:
			return "chest is full" if location == ItemInstances.Location.HERO_CHEST else "backpack is full"
		assignments.append(cell)
		mark(used, cell, size)
	for i in pending.size():
		pending[i].native_state[KEY] = assignments[i]
	return ""

## Only the moving item and one displaced instance may change anchors.
static func plan_move(container: ItemInstances, owner: int, moving: ItemInstances.Instance,
		cell: Vector2i, items: Sacred.Items, weapons: Sacred.Weapons) -> Dictionary:
	var size := footprint(moving.definition_id, items, weapons)
	if not in_bounds(cell, size):
		return {"error": "Backpack placement is outside the grid."}
	var target := Rect2i(cell, size)
	var displaced := 0
	var displaced_size := Vector2i.ZERO
	var used := PackedByteArray()
	used.resize(SIZE.x * SIZE.y)
	for item: ItemInstances.Instance in container.all_instances():
		if item.instance_id == moving.instance_id or item.owner_id != owner \
				or item.location != ItemInstances.Location.INVENTORY or item.definition_id in COSMETIC_HAIR:
			continue
		var at: Variant = item.native_state.get(KEY)
		var item_size := footprint(item.definition_id, items, weapons)
		if not at is Vector2i or not in_bounds(at, item_size):
			return {"error": "Backpack anchor is invalid."}
		if target.intersects(Rect2i(at, item_size)):
			if displaced != 0:
				return {"error": "Placement would displace more than one item."}
			displaced = item.instance_id
			displaced_size = item_size
		else:
			mark(used, at, item_size)
	if displaced == 0:
		return {}
	mark(used, cell, size)
	var home: Vector2i = moving.native_state.get(KEY, Vector2i(-1, -1))
	if not vacant(used, home, displaced_size):
		home = first_fit(used, displaced_size)
	if home.x < 0:
		return {"error": "No room for the displaced item."}
	return {"displaced": displaced, "cell": home}
