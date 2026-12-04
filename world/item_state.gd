class_name ItemInstances
extends RefCounted
## Authoritative item copies: definition identity, native instance payload,
## ownership and location. Missing native data is unknown, never zero bonuses.
## IDs are monotonic and transfers/imports/restores validate before mutation.

enum Location { GROUND, INVENTORY, EQUIPPED, GONE, SOURCE_UNPLACED, HERO_CHEST }

## One mutable item instance. `definition_id` indexes items.pak (the
## immutable half); everything else is this copy's own state.
class Instance extends RefCounted:
	var instance_id: int = 0
	var definition_id: int = 0
	var location: int = Location.GONE
	var owner_id: int = 0            ## actor id for INVENTORY/EQUIPPED, else 0
	var cell := Vector2i.ZERO        ## world cell for GROUND, else ZERO
	var slot: int = -1               ## equipped slot index for EQUIPPED, else -1
	var source_ref: int = 0
	var source_type: int = 0
	var source_flags: int = 0
	var source_relation: int = 0
	var native_inline := PackedByteArray()
	var native_modifiers: Array[PackedByteArray] = []
	var native_state: Dictionary = {}

	func to_dict() -> Dictionary:
		var modifiers: Array[String] = []
		for payload in native_modifiers:
			modifiers.append(payload.hex_encode())
		return {"instance_id": instance_id, "definition_id": definition_id,
			"location": location, "owner_id": owner_id,
			"cell_x": cell.x, "cell_y": cell.y, "slot": slot,
			"source_ref": source_ref, "source_type": source_type,
			"source_flags": source_flags, "source_relation": source_relation,
			"native_inline": native_inline.hex_encode(), "native_modifiers": modifiers,
			"native_state": var_to_bytes(native_state).hex_encode()}

	func duplicate() -> Dictionary:
		return to_dict()


var _next_id: int = 1
var _by_id: Dictionary[int, Instance] = {}
var error: String = ""
## Successful state changes invalidate consumers; refusals leave it unchanged.
var revision: int = 0
var equipment_revisions: Dictionary = {}
var ground_registration := 0

func register_ground(placement: Dictionary) -> void:
	ground_registration += 1
	placement["registration"] = ground_registration

func equipment_revision(owner: int) -> int:
	return int(equipment_revisions.get(owner, 0))

func _equipment_changed(owner: int) -> void:
	if owner > 0:
		equipment_revisions[owner] = equipment_revision(owner) + 1


const NATIVE_PAYLOAD_SIZE := 130
const NATIVE_WORN_SLOTS := 19


## Imports the actual full-save record. Returns0 on refusal, with `error`;
## neither the container nor its identity watermark changes on failure.
func import_record(record: Dictionary, location: int, owner: int, slot: int = -1) -> int:
	error = _validate_record(record)
	if error.is_empty():
		error = _validate_location(location, owner, slot, Vector2i.ZERO)
	if error.is_empty() and location == Location.SOURCE_UNPLACED:
		error = _validate_source_unplaced(record, record.get("native_state", {}))
	if error.is_empty():
		for existing: Instance in _by_id.values():
			if existing.source_ref == int(record["source_ref"]):
				error = "duplicate native source_ref %d" % int(record["source_ref"])
				break
	if not error.is_empty():
		return 0
	var i := Instance.new()
	i.instance_id = _next_id
	i.definition_id = int(record["definition_id"])
	i.source_ref = int(record["source_ref"])
	i.source_type = int(record["source_type"])
	i.source_flags = int(record["source_flags"])
	i.source_relation = int(record["source_relation"])
	i.native_inline = record["native_inline"].duplicate()
	for payload: PackedByteArray in record["native_modifiers"]:
		i.native_modifiers.append(payload.duplicate())
	i.location = location
	i.owner_id = owner
	i.slot = slot
	_by_id[_next_id] = i
	i.native_state = record.get("native_state", {}).duplicate(true)
	_next_id += 1
	if location == Location.EQUIPPED: _equipment_changed(owner)
	revision += 1
	return i.instance_id


static func _validate_source_unplaced(record: Dictionary, native: Variant) -> String:
	if not native is Dictionary: return "unplaced item lacks a native state record"
	var birth: Variant = native.get("unplaced_birth")
	if not birth is int or birth <= 16 or record["source_ref"] != birth + 2 \
			or record["source_flags"] != 0 or record["source_relation"] != 0 \
			or native.has("ground") or native.has("inventory_owner_ref"):
		return "unplaced item lacks its original unattached source binding"
	return ""


static func _validate_record(record: Dictionary) -> String:
	for key in ["definition_id", "source_ref", "source_type", "source_flags", "source_relation"]:
		if not record.has(key) or not _integer(record[key]):
			return "native item %s must be an integer" % key
		var value := int(record[key])
		var maximum := 0x7FFFFFFF if key == "source_ref" else 0xFFFFFFFF
		if value < 0 or value > maximum:
			return "native item %s outside serialized range" % key
	if int(record["definition_id"]) <= 0 or int(record["source_ref"]) <= 0 \
			or int(record["source_type"]) <= 0:
		return "native item needs positive definition, type and source reference"
	if int(record["source_type"]) != int(record["definition_id"]):
		return "native source type differs from outer definition"
	return _validate_native_statistics(record.get("native_inline"), record.get("native_modifiers"))


static func _validate_native_statistics(inline: Variant, modifiers: Variant) -> String:
	if not inline is PackedByteArray or inline.size() != NATIVE_PAYLOAD_SIZE:
		return "native inline payload must contain130 bytes"
	if not modifiers is Array:
		return "native modifiers must be an array"
	if modifiers.size() > 255:
		return "native modifier count exceeds serialized BYTE"
	for payload in modifiers:
		if not payload is PackedByteArray or payload.size() != NATIVE_PAYLOAD_SIZE:
			return "native vector payload must contain130 bytes"
	return ""


## Replaces actual statistics transactionally. Empty/malformed payload is not
## a zero-bonus item. Consumers must use this API, not mutate Instance fields.
func set_native_statistics(id: int, inline: PackedByteArray,
		modifiers: Array[PackedByteArray]) -> String:
	var i: Instance = _by_id.get(id, null)
	if i == null:
		return "unknown instance %d" % id
	var reason := _validate_native_statistics(inline, modifiers)
	if not reason.is_empty():
		return reason
	var retained: Array[PackedByteArray] = []
	for payload in modifiers:
		retained.append(payload.duplicate())
	i.native_inline = inline.duplicate()
	i.native_modifiers = retained
	if i.location == Location.EQUIPPED: _equipment_changed(i.owner_id)
	revision += 1
	return ""


static func _integer(value: Variant) -> bool:
	if value is int:
		return value >= -9007199254740991 and value <= 9007199254740991
	return value is float and is_finite(value) and value == floor(value) \
		and value >= -9007199254740991.0 and value <= 9007199254740991.0


static func _validate_location(location: int, owner: int, slot: int, cell: Vector2i) -> String:
	match location:
		Location.GROUND:
			if owner != 0 or slot != -1:
				return "GROUND needs zero owner and no slot"
		Location.INVENTORY, Location.HERO_CHEST:
			if owner <= 0 or slot != -1 or cell != Vector2i.ZERO:
				return "INVENTORY needs a positive owner, no slot and no ground cell"
		Location.EQUIPPED:
			if owner <= 0 or slot < 0 or slot >= NATIVE_WORN_SLOTS or cell != Vector2i.ZERO:
				return "EQUIPPED needs a positive owner and native slot, with no ground cell"
		Location.SOURCE_UNPLACED:
			if owner != 0 or slot != -1 or cell != Vector2i.ZERO:
				return "unplaced source item cannot have an owner, slot or position"
		_:
			return "unknown item location %d" % location
	return ""


## Spawns a fresh instance of `definition_id` at a world cell. Returns the
## new instance id (monotonic, never reused).
func spawn(definition_id: int, at: Vector2i) -> int:
	error = ""
	if definition_id <= 0:
		error = "spawn needs a positive definition"
		return 0
	var id := _next_id
	_next_id += 1
	assert(_by_id.is_empty() or id > _by_id.keys().max(),
		"ItemInstances: ids must stay strictly ascending")
	var i := Instance.new()
	i.instance_id = id
	i.definition_id = definition_id
	i.location = Location.GROUND
	i.cell = at
	_by_id[id] = i
	revision += 1
	return id


## A source-created item enters its authoritative worn slot without
## manufacturing a native save payload or inventory relation.
func spawn_equipped_definition(definition_id: int, owner: int, slot: int) -> int:
	error = _validate_location(Location.EQUIPPED, owner, slot, Vector2i.ZERO)
	if not error.is_empty(): return 0
	for id: int in _by_id:
		var worn: Instance = _by_id[id]
		if worn.location == Location.EQUIPPED and worn.owner_id == owner and worn.slot == slot:
			error = "equipped slot already has an item"
			return 0
	var id := spawn(definition_id, Vector2i.ZERO)
	if id == 0: return 0
	var item := instance(id)
	item.location = Location.EQUIPPED
	item.owner_id = owner
	item.slot = slot
	_equipment_changed(owner)
	return id


## Source constructors can commit a bagged definition without inventing a
## native save record or temporarily exposing it as ground loot.
func spawn_inventory_definition(definition_id: int, owner: int) -> int:
	error = _validate_location(Location.INVENTORY, owner, -1, Vector2i.ZERO)
	if not error.is_empty(): return 0
	var id := spawn(definition_id, Vector2i.ZERO)
	if id == 0: return 0
	var item := instance(id)
	item.location = Location.INVENTORY
	item.owner_id = owner
	return id


## The instance for `id`, or null for an unknown/despawned id.
func instance(id: int) -> Instance:
	return _by_id.get(id, null)


## Moves `id` to a new location/owner. Transactional: an invalid transfer
## (unknown instance, unequippable-to-nonexistent owner) returns a reason
## and mutates nothing. GROUND transfers take the world cell in `at`.
## Native binding is the worn actor's source reference or the destination
## inventory's ID, neither of which need equal the port's registry ID.
func transfer(id: int, to: int, owner_or_zero: int, native_binding: int,
		slot: int = -1, at: Vector2i = Vector2i.ZERO) -> String:
	var i: Instance = _by_id.get(id, null)
	if i == null:
		return "unknown instance %d" % id
	var reason := _validate_location(to, owner_or_zero, slot, at)
	if not reason.is_empty():
		return reason
	if i.location == Location.SOURCE_UNPLACED or to == Location.SOURCE_UNPLACED:
		return "unplaced source objects are not transferable"
	if (to == Location.GROUND and native_binding != 0) \
			or (to != Location.GROUND and (native_binding <= 0 or native_binding > 0xffffffff)):
		return "item transfer needs the destination's actual native binding"
	if to != Location.INVENTORY or i.location != to or i.owner_id != owner_or_zero:
		i.native_state.erase("backpack_cell")
	if i.location == Location.EQUIPPED: _equipment_changed(i.owner_id)
	if to == Location.EQUIPPED: _equipment_changed(owner_or_zero)
	i.location = to
	i.owner_id = owner_or_zero
	i.slot = slot if to == Location.EQUIPPED else -1
	i.cell = at if to == Location.GROUND else Vector2i.ZERO
	if to != Location.GROUND:
		i.source_relation = native_binding if to == Location.EQUIPPED else 0
		i.source_flags = (i.source_flags | 0x400 | 2) if to == Location.EQUIPPED else ((i.source_flags & ~0x400) | 2)
		i.native_state.erase("ground")
		i.native_state["inventory_owner_ref"] = 0 if to == Location.EQUIPPED else native_binding
	revision += 1
	return ""

func set_ground_source(id: int, position: Vector3i, layer: int,
		support: int, placement: Dictionary) -> String:
	var item := instance(id)
	if item == null or item.location != Location.GROUND or layer < 0 or layer > 15:
		return "ground source requires a ground instance and actual support layer"
	item.cell = Movement.native_cell(Vector2i(position.x, position.y))
	item.source_flags &= ~(2 | 0x400)
	item.source_relation = support
	item.native_state["inventory_owner_ref"] = 0
	item.native_state["ground"] = {"position": position, "layer": layer,
		"support": support, "placement": placement.duplicate(true)}
	register_ground(item.native_state["ground"]["placement"])
	revision += 1
	return ""

func remap_definition(id: int, definition: int) -> String:
	var item := instance(id)
	if item == null or definition <= 0:
		return "native remap requires an existing instance and admitted definition"
	item.definition_id = definition
	item.source_type = definition
	if item.location == Location.EQUIPPED: _equipment_changed(item.owner_id)
	revision += 1
	return ""

static func decode_native_state(encoded: Variant) -> Variant:
	if not encoded is String or encoded.length() % 2 != 0 or encoded.length() > 16777216:
		return null
	var bytes: PackedByteArray = encoded.hex_decode()
	if bytes.hex_encode() != encoded:
		return null
	var value: Variant = bytes_to_var(bytes)
	return value if value is Dictionary else null


## Removes an instance. The id is never reissued.
func despawn(id: int) -> void:
	if _by_id.erase(id):
		revision += 1


func count() -> int:
	return _by_id.size()


## Every live instance (any location), id order. Read-only use.
func all_instances() -> Array:
	return _by_id.values()


func equipped_by(owner: int) -> Array[Instance]:
	var result: Array[Instance] = []
	for id: int in _by_id:
		var item: Instance = _by_id[id]
		if item.owner_id == owner and item.location == Location.EQUIPPED:
			result.append(item)
	return result


func next_id() -> int:
	return _next_id

## The session saves the retired-id watermark separately from live instances.
## Raising it cannot reissue an id even when the highest item was despawned.
func restore_next_id(value: int) -> String:
	if value < _next_id or value >= 9007199254740991:
		return "item identity watermark is below live identities or outside exact range"
	_next_id = value
	return ""



## JSON-safe fragment: byte payloads are canonical hex, not lossy JSON arrays.
func snapshot() -> Array:
	var out: Array = []
	for id in _by_id.keys():
		out.append(_by_id[id].to_dict())
	return out


static func _valid_hex(value: Variant, allow_empty: bool) -> bool:
	if not value is String:
		return false
	if value.is_empty():
		return allow_empty
	if value.length() != NATIVE_PAYLOAD_SIZE * 2:
		return false
	for character in value:
		if not character in "0123456789abcdefABCDEF":
			return false
	return true


## Returns a reason without mutating anything. JSON integral floats are valid;
## fractional/string/coerced ids, duplicate identities and malformed hex are not.
static func validate_snapshot(arr: Variant) -> String:
	if not arr is Array:
		return "item snapshot must be an array"
	var ids := {}
	var refs := {}
	var equipped_slots := {}
	for d in arr:
		if not d is Dictionary:
			return "item snapshot entry must be a dictionary"
		var native: Variant = decode_native_state(d.get("native_state"))
		if native == null:
			return "item snapshot lacks canonical native source state"
		if native.has("ground"):
			var ground: Variant = native["ground"]
			if not ground is Dictionary or ground.size() != 4 \
					or not ground.get("position") is Vector3i or not _integer(ground.get("layer")) \
					or ground["layer"] < 0 or ground["layer"] > 15 \
					or not _integer(ground.get("support")) or ground["support"] < 0 \
					or not ground.get("placement") is Dictionary:
				return "malformed item source ground/placement"
			if not preload("res://world/ground_loot_motion.gd").valid(ground["placement"], ground["position"]):
				return "malformed item ground flight"
		for key in ["instance_id", "definition_id", "location", "owner_id", "cell_x",
				"cell_y", "slot", "source_ref", "source_type", "source_flags", "source_relation"]:
			if not d.has(key) or not _integer(d[key]):
				return "item snapshot %s must be an integer" % key
		var id := int(d["instance_id"])
		if id <= 0 or id >= 9007199254740991 or ids.has(id) \
				or int(d["definition_id"]) <= 0 or int(d["definition_id"]) > 0xFFFFFFFF:
			return "invalid/duplicate item instance identity or definition"
		ids[id] = true
		for key in ["cell_x", "cell_y"]:
			if int(d[key]) < -0x80000000 or int(d[key]) > 0x7FFFFFFF:
				return "item ground cell outside integer range"
		var location_error := _validate_location(int(d["location"]), int(d["owner_id"]),
			int(d["slot"]), Vector2i(int(d["cell_x"]), int(d["cell_y"])))
		if not location_error.is_empty():
			return location_error
		if native.has("ground") and native["ground"]["placement"].has("flight"):
			var ground: Dictionary = native["ground"]
			var point: Vector3i = ground["position"]
			if int(d["location"]) != Location.GROUND or int(d["source_relation"]) != ground["support"] \
					or Vector2i(int(d["cell_x"]), int(d["cell_y"])) != Movement.native_cell(Vector2i(point.x, point.y)):
				return "item ground flight disagrees with placement"
		if int(d["location"]) == Location.SOURCE_UNPLACED:
			var reason := _validate_source_unplaced(d, native)
			if not reason.is_empty(): return reason
		elif native.has("unplaced_birth"):
			return "placed item carries an unplaced birth binding"
		if native.has("backpack_cell") and (not native["backpack_cell"] is Vector2i \
				or int(d["location"]) not in [Location.INVENTORY, Location.HERO_CHEST]):
			return "malformed item backpack anchor"
		if int(d["location"]) == Location.EQUIPPED:
			var owner := int(d["owner_id"])
			var slot := int(d["slot"])
			var occupied: Dictionary = equipped_slots.get(owner, {})
			if occupied.has(slot):
				return "duplicate equipped item owner/slot"
			occupied[slot] = true
			equipped_slots[owner] = occupied
		var ref := int(d["source_ref"])
		if ref < 0 or ref > 0x7FFFFFFF or (ref != 0 and refs.has(ref)):
			return "invalid/duplicate native source reference"
		if ref != 0:
			refs[ref] = true
		for key in ["source_type", "source_flags", "source_relation"]:
			if int(d[key]) < 0 or int(d[key]) > 0xFFFFFFFF:
				return "native snapshot %s outside serialized range" % key
		if ref != 0 and int(d["source_type"]) != int(d["definition_id"]):
			return "native snapshot source type differs from outer definition"
		if not _valid_hex(d.get("native_inline"), ref == 0):
			return "malformed native inline snapshot payload"
		if not d.get("native_modifiers") is Array:
			return "native modifier snapshot must be an array"
		if d["native_modifiers"].size() > 255:
			return "native modifier snapshot count exceeds serialized BYTE"
		for payload in d["native_modifiers"]:
			if not _valid_hex(payload, false):
				return "malformed native modifier snapshot payload"
	return ""


## Validation precedes allocation: malformed snapshots return null, never a
## partially restored container. The save owner's separate watermark preserves
## retired ids above the highest remaining live id.
static func from_snapshot(arr: Array) -> ItemInstances:
	var reason := validate_snapshot(arr)
	if not reason.is_empty():
		return null
	var items := ItemInstances.new()
	var highest := 0
	for d: Dictionary in arr:
		var i := Instance.new()
		i.instance_id = int(d["instance_id"])
		i.definition_id = int(d["definition_id"])
		i.location = int(d["location"])
		i.owner_id = int(d["owner_id"])
		i.cell = Vector2i(int(d["cell_x"]), int(d["cell_y"]))
		i.slot = int(d["slot"])
		i.source_ref = int(d["source_ref"])
		i.source_type = int(d["source_type"])
		i.source_flags = int(d["source_flags"])
		i.source_relation = int(d["source_relation"])
		i.native_inline = str(d["native_inline"]).hex_decode()
		i.native_state = decode_native_state(d["native_state"])
		items.ground_registration = maxi(items.ground_registration,
			int(i.native_state.get("ground", {}).get("placement", {}).get("registration", 0)))
		for payload: String in d["native_modifiers"]:
			i.native_modifiers.append(payload.hex_decode())
		items._by_id[i.instance_id] = i
		highest = maxi(highest, i.instance_id)
	items._next_id = highest + 1
	return items
