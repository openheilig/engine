class_name NativeProjectileContacts
extends RefCounted
## cObjectManager (dword_8B89240) sector membership and order for the native
## contact query 8118420(..., a6=0): one ref table and one dense append-order
## vector per NATIVE sector id (World.native_id_at, never the keyx ordinal),
## with exactly the four native mutations plus the two history-free rebuilds.
## Never serialized: a native save load (811A9AE) and every sector data-load
## re-place (80EEDA8) discard warm order, so a persisted bucket would diverge
## from retail exactly where the engine renormalizes. Restore is register()
## per authoritative row plus rebuild(), never saved order, never distance.
##
## Units: rec+24 stores the RAW placed point (811577A copies the 80ED884
## normalized point verbatim), so 8118420's 80D62A2 candidate distance is in
## RAW units, strictly (<) against the raw radius sum 8139092(attack type) +
## 8139092(candidate def) (def+36, default 50; Items.shadow_radius_of).
##
## 80ED884 equivalence: the claimed-sector containment branch (80ECC62 ->
## 80D69B6 -> 80D69E0, 64-cell window on the sector cell origin) and the grid
## fallback (80ECD2A, world+640 table at gx=cx/64) are keyed by the same grid
## coordinates, so both resolve to World.native_id_at(cx/64, cy/64); one grid
## lookup per point is exact, and a point off every authored sector resolves
## to lane 0, which append refuses and the query walks empty.
##
## Membership reads the OUTER manager row only: an 887 row placed through
## 8113516 is a family12 member; the inner particle body registered by
## 84BB194 lives in the FX pool, is not a manager ref and never a bucket
## entry. Aging and sector deactivation (80DB16E clears the resident bit but
## never erases) are not synthetic erases: only destroy, a native sector-id
## change and the two rebuilds mutate buckets. 8118420's per-candidate
## vtable10(5,0) notify for creature families is a native side effect with no
## effect on the result vector and is not modeled.
##
## Explicit inputs a caller must supply, or stay not yet qualified on
## wood_elf_bow.flight's forbidden nearest-actor shortcut:
## - move()/renormalize_sector() need the live sector resident bit
##   (sectorRec+48 & 0x800, set by 80DB06C): a kind12 0x10000000 row only
##   enters through 8115618 while its lane is resident, and a sector data
##   load re-places BEFORE activation, so stream-in drops such rows.
## - rebuild()/renormalize_sector() are exact only for the COMPLETE
##   authoritative in-world roster in the port's own ref assignment; retail's
##   authored ref order is not in schema17 and is not reconstructed here.
## - set_point() takes the caller's 80ED3E8-resolved support layer; the raw
##   point itself stays authoritative exactly as rec+24 stores it.

const MEMBER_FAMILIES := [2, 3, 32, 12]
## 81389CA = 81369A2 (creature bodies 2/3/32) || 8138436 (manager FX 12).
const FLAG_PUSHED := 0x2                  ## 811543A sets and never erases; not a query filter.
const FLAG_QUERY_EXCLUDED := 0x4           ## 8118420's only flags20 filter.
const FLAG_FX_RESIDENT_GATE := 0x10000000  ## kind12 ctor 8373D70; gates 8115618, never 8117788/811A9AE.

var _world: Sacred.World
var _items: Sacred.Items
var _records: Dictionary[int, Dictionary] = {}     ## +4 ref table: ref -> row
var _buckets: Dictionary[int, PackedInt32Array] = {}  ## +16/+20 per native sector id


func _init(world: Sacred.World, items: Sacred.Items) -> void:
	_world = world
	_items = items


func _unusable() -> String:
	if _world == null or not _world.is_open() or _items == null:
		return "8118420 requires the mounted world and definition readers"
	return ""


## Birth: the ref table row itself. Any family registers (doors, loot and
## arrows are table rows that never become members); eligibility is decided
## per operation exactly as 81389CA decides it.
func register(reference: int, definition: int, flags20: int,
		position: Vector2i, layer: int) -> Dictionary:
	var problem := _unusable()
	if not problem.is_empty():
		return {"error": problem}
	## Buckets are PackedInt32Array and the session allocator exhausts at
	## 0x7fffffff, so a wider u32 ref would silently truncate membership.
	if reference <= 0 or reference >= 0x7fffffff or _records.has(reference):
		return {"error": "cObject ref table requires a new reference inside the port's reachable signed bound"}
	if not _items.has_definition(definition):
		return {"error": "cObject ref table requires a mounted definition"}
	if flags20 < 0 or flags20 > 0xffffffff or layer < 0 or layer > 15:
		return {"error": "cObject ref table requires full flags20 and an actual support layer"}
	var cell := Movement.native_cell(position)
	_records[reference] = {"definition": definition, "family": _items.native_definition_kind(definition),
		"flags20": flags20, "position": position, "cell": cell, "layer": layer,
		"sector": _grid_sector(cell)}
	return {"ok": true}


## Destroy 8113DEE: erase from the last bucket first, then free the slot.
func unregister(reference: int) -> Dictionary:
	var record: Dictionary = _records.get(reference, {})
	if record.is_empty():
		return {"error": "cObject destroy requires the live ref table row for %d" % reference}
	erase(int(record["sector"]), reference)
	_records.erase(reference)
	return {"ok": true}


## The object's own rec+24/+36 write (811577A's verbatim copy of the
## normalized point). Intra-sector motion never touches bucket order; the
## stored lane follows the point so a caller that skips move() reproduces the
## native stale-key state exactly.
func set_point(reference: int, position: Vector2i, layer: int) -> Dictionary:
	var record: Dictionary = _records.get(reference, {})
	if record.is_empty():
		return {"error": "cObject point write requires the live ref table row for %d" % reference}
	if layer < 0 or layer > 15:
		return {"error": "cObject point write requires an actual support layer"}
	var cell := Movement.native_cell(position)
	record["position"] = position
	record["cell"] = cell
	record["sector"] = _grid_sector(cell)
	record["layer"] = layer
	return {"ok": true, "sector": record["sector"]}


## Shared flags20 storage for the 811543A push / 811577A pop-tail / destroy
## writers. A push never erases: the member stays in its bucket.
func set_flags20(reference: int, flags20: int) -> Dictionary:
	var record: Dictionary = _records.get(reference, {})
	if record.is_empty():
		return {"error": "cObject flags write requires the live ref table row for %d" % reference}
	if flags20 < 0 or flags20 > 0xffffffff:
		return {"error": "cObject flags write requires full flags20, not a partial mask"}
	record["flags20"] = flags20
	return {"ok": true}


## 8117788 append: flags20&2 clear, 81389CA family, sector != 0, linear
## dedupe, push_back. No resident gate here: the 0x10000000 gate lives only
## in 8115618, so the cold rebuild admits kind12 rows native warm birth
## would have refused.
func append(reference: int, sector: int) -> Dictionary:
	var record: Dictionary = _records.get(reference, {})
	if record.is_empty():
		return {"error": "8117788 append requires the live ref table row for %d" % reference}
	if (int(record["flags20"]) & FLAG_PUSHED) != 0:
		return {"ok": true, "appended": false, "reason": "pushed"}
	if int(record["family"]) not in MEMBER_FAMILIES:
		return {"ok": true, "appended": false, "reason": "family"}
	if sector == 0:
		return {"ok": true, "appended": false, "reason": "sector0"}
	var bucket: PackedInt32Array = _buckets.get(sector, PackedInt32Array())
	if bucket.find(reference) >= 0:
		push_warning("Try to add a sectorobject twice ref[%d]" % reference)
		_buckets[sector] = bucket
		return {"ok": true, "appended": false, "reason": "duplicate"}
	bucket.append(reference)
	_buckets[sector] = bucket
	return {"ok": true, "appended": true}


## 811788C erase: family guard, find, swap-with-last, pop, then a repeat
## pass that logs and removes every duplicate the same way. Never checks
## flags20: a pushed member's stale entry erases like any other.
func erase(sector: int, reference: int) -> Dictionary:
	var record: Dictionary = _records.get(reference, {})
	if record.is_empty():
		return {"error": "811788C erase requires the live ref table row for %d" % reference}
	if int(record["family"]) not in MEMBER_FAMILIES or not _buckets.has(sector):
		return {"ok": true, "erased": false}
	var bucket: PackedInt32Array = _buckets[sector]
	var index := bucket.find(reference)
	if index < 0:
		return {"ok": true, "erased": false}
	bucket[index] = bucket[bucket.size() - 1]
	bucket.resize(bucket.size() - 1)
	while bucket.find(reference) >= 0:
		push_warning("Found a sectorobject twice")
		var duplicate := bucket.find(reference)
		bucket[duplicate] = bucket[bucket.size() - 1]
		bucket.resize(bucket.size() - 1)
	return {"ok": true, "erased": true}


## 8115618 move: same lane returns immediately; the old entry erases
## (swap-with-last) even when the new append fails; a lane with no sector
## record (port: id 0) appends nothing; the kind12 0x10000000 row appends
## only while its new lane is resident. The event-78 hero branch belongs to
## the caller's session, not this owner.
func move(reference: int, old_sector: int, new_sector: int, sector_resident: bool) -> Dictionary:
	var record: Dictionary = _records.get(reference, {})
	if record.is_empty():
		return {"error": "8115618 move requires the live ref table row for %d" % reference}
	if old_sector == new_sector:
		return {"ok": true, "appended": false, "same_sector": true}
	erase(old_sector, reference)
	if new_sector == 0:
		return {"ok": true, "appended": false, "reason": "no sector record"}
	if (int(record["flags20"]) & FLAG_FX_RESIDENT_GATE) != 0 and not sector_resident:
		return {"ok": true, "appended": false, "reason": "fx lane not resident"}
	return append(reference, new_sector)


## 811A9AE cold world-load rebuild: clear every bucket, then append each
## non-null row with flags20&2 clear by ascending ref through 8117788, using
## each row's STORED lane. History-free and order-authoritative: after any
## native save load this is the only order that exists.
func rebuild() -> Dictionary:
	var problem := _unusable()
	if not problem.is_empty():
		return {"error": problem}
	_buckets.clear()
	for reference: int in _ascending_references():
		var record: Dictionary = _records[reference]
		if (int(record["flags20"]) & FLAG_PUSHED) == 0:
			append(reference, int(record["sector"]))
	return {"ok": true}


## 80EEDA8 sector data-load re-place: walk every ref ascending; for each
## in-world row still claiming this sector, erase it (swap-with-last), zero
## its lane, then pop with the saved original point through 8115618. Stale
## pushed entries are skipped and keep their bucket positions; a row whose
## point resolves to no sector is left lane 0 in no bucket; a kind12 row
## whose relocated lane is not resident is dropped until a world reload.
## `resident_lanes` maps native sector id -> live +48&0x800 state; an absent
## or false entry means the lane is not resident.
func renormalize_sector(sector: int, resident_lanes: Dictionary) -> Dictionary:
	var problem := _unusable()
	if not problem.is_empty():
		return {"error": problem}
	for reference: int in _ascending_references():
		var record: Dictionary = _records[reference]
		if int(record["sector"]) != sector or (int(record["flags20"]) & FLAG_PUSHED) != 0:
			continue
		erase(sector, reference)
		record["sector"] = 0
		var relocated := _grid_sector(record["cell"])
		if relocated == 0:
			continue
		record["sector"] = relocated
		if (int(record["flags20"]) & FLAG_FX_RESIDENT_GATE) != 0 \
				and not bool(resident_lanes.get(relocated, false)):
			continue
		append(reference, relocated)
	return {"ok": true}


## 8118420 a6=0 plus the arrow consumer's pick (00020:685): walk the start
## lane's vector then the end lane's vector even when equal, filter flag
## bit4, layer equality against the START point only, and the strict
## 80D62A2 raw distance against the radius sum; append in walk order with no
## sort and no dedupe; then select the first preferred occurrence, else
## index 0. The consumer's creature/FX classification, hostility, alive and
## owner gates run on the ONE selected reference and are the caller's.
func range_contacts(start_position: Vector2i, start_layer: int, end_position: Vector2i,
		attack_type: int, preferred: int) -> Dictionary:
	var problem := _unusable()
	if not problem.is_empty():
		return {"error": problem}
	var start_lane := _grid_sector(Movement.native_cell(start_position))
	var end_lane := _grid_sector(Movement.native_cell(end_position))
	var contacts := PackedInt32Array()
	var attack_radius := _items.shadow_radius_of(attack_type)
	_walk_lane(start_lane, start_position, end_position, start_layer, attack_radius, contacts)
	_walk_lane(end_lane, start_position, end_position, start_layer, attack_radius, contacts)
	var pick := 0
	for index in contacts.size():
		if contacts[index] == preferred:
			pick = index
			break
	return {"ok": true, "contacts": contacts, "pick": pick,
		"reference": contacts[pick] if contacts.size() > 0 else 0,
		"start_lane": start_lane, "end_lane": end_lane}


func _walk_lane(lane: int, start_position: Vector2i, end_position: Vector2i,
		start_layer: int, attack_radius: float, contacts: PackedInt32Array) -> void:
	if not _buckets.has(lane):
		return  # lane id beyond the grown bucket array is skipped, not clamped
	var bucket: PackedInt32Array = _buckets[lane]
	for index in bucket.size():
		var reference := bucket[index]
		var record: Dictionary = _records.get(reference, {})
		if record.is_empty() or (int(record["flags20"]) & FLAG_QUERY_EXCLUDED) != 0 \
				or int(record["layer"]) != start_layer:
			continue
		if _segment_distance(record["position"], start_position, end_position) \
				>= attack_radius + _items.shadow_radius_of(int(record["definition"])):
			continue
		contacts.append(reference)


## 80ECD2A grid lookup with 80ED884's lane-0 fallback: negative or
## beyond-127 grid coordinates resolve to lane 0, which append refuses.
func _grid_sector(cell: Vector2i) -> int:
	if cell.x < 0 or cell.y < 0:
		return 0
	var gx := cell.x / 64
	var gy := cell.y / 64
	# Native's 128-wide table rejects only gx or gy above 127; the PORT
	# resolver flattens gy*100+gx, where gx == size.x silently aliases row
	# gy+1's x=0 sector, so the mounted world size bounds every lane first.
	if gx > 0x7F or gy > 0x7F or gx >= _world.size.x or gy >= _world.size.y:
		return 0
	return _world.native_id_at(gx, gy)


## 80D62A2 point-to-segment distance in raw units, including its zero-length
## behavior: a zero-length segment drives the projection through 0*inf and the
## NaN comparisons fall through to the end-point distance. Native computes in
## x87 float32/extended; this port's float64 agrees bit-for-bit only while
## every squared delta stays below 2^24, which covers the only source callers
## of this boundary -- the 887 rail extent (25 samples x 40 raw <= 1000) and
## the per-tick 3068/3079 advance. Do not reuse this strict comparison for
## arbitrary long segments without re-deriving the x87 rounding first.
static func _segment_distance(point: Vector2i, start: Vector2i, end: Vector2i) -> float:
	var dx := float(end.x - start.x)
	var dy := float(end.y - start.y)
	var length := sqrt(dx * dx + dy * dy)
	var ux := dx * (1.0 / length)
	var uy := dy * (1.0 / length)
	var vx := float(point.x - start.x)
	var vy := float(point.y - start.y)
	var reach := vx * ux + vy * uy
	if reach < 0.0:
		return sqrt(vy * vy + vx * vx)
	if reach <= length:
		var cx := ux * reach - vx
		var cy := uy * reach - vy
		return sqrt(cx * cx + cy * cy)
	var ex := float(point.x - end.x)
	var ey := float(point.y - end.y)
	return sqrt(ex * ex + ey * ey)


## The ref table's slot order: 811A9AE and 80EEDA8 both walk ref slots
## ascending, and no other order is ever reconstructed.
func _ascending_references() -> Array[int]:
	var references: Array[int] = []
	references.assign(_records.keys())
	references.sort()
	return references
