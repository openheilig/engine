extends RefCounted
const Pak := preload("res://formats/pak.gd")
## Raw WORLD/TRIGGERS.PAK, not a compressed Pak archive. LGP 0x080EF982 and
## Win 2.28 0x00638570 copy header.u32(+4) sixteen-byte records after 256+12
## bytes. Record +10 is the authored u16 state; zero-filled slots stay zero.

signal state_changed(trigger_id: int, previous: int, state: int)

const TABLE_OFF := 0x10c
const RECORD_SIZE := 16
## Authored Porto door triggers: the Sector53039/53040 batch plus the
## Sector49043 shop door. Only these hold a live door reference.
const PORTO_DOOR_NAMES := ["770", "771", "772", "773", "774", "775", "776", "735"]
const UNDERWORLD_DOOR_NAMES := ["83", "43", "38", "50", "51", "64", "65", "66", "67", "94", "95", "962"]
var _records := PackedByteArray()
## Script-created cTrigger records share the raw identity/state namespace.
## LGP 080EFC44/082A42B4 allocate type|0x80; 0825244E keys layer0/1 alike.
var _script_records: Array[Dictionary] = []
var _script_names: Dictionary = {}
var _script_patches: Dictionary = {}
var navigation_revision := 0

static func script_patch_key(cell: Vector2i, layer: int) -> int:
	return (cell.x << 18) | (cell.y << 4) | (layer if layer > 1 else 0)

func has_script_patches() -> bool:
	return not _script_patches.is_empty()

func script_trigger_at(cell: Vector2i, layer: int) -> int:
	return int(_script_patches.get(script_patch_key(cell, layer), -1))

func script_patch_cells(area: Rect2i, layer: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var key_layer := layer if layer > 1 else 0
	for key: int in _script_patches:
		if (key & 15) != key_layer: continue
		var cell := Vector2i(key >> 18, (key >> 4) & 0x3fff)
		if area.has_point(cell): cells.append(cell)
	return cells

func script_trigger_names() -> Dictionary:
	return _script_names.duplicate()

func script_trigger_reference(name: String) -> int:
	var id: int = _script_names.get(name, -1)
	return _script_records[id - count()]["ref"] if id >= count() else 0


func create_script_trigger(name: String, flags: int, value: int) -> int:
	if name.is_empty() or flags not in [0x81, 0x82] or value < 0 or value > 0xffff:
		return -1
	var id := count() + _script_records.size()
	_script_records.append({"self": id, "flags": flags, "ref": 0, "state": value, "prerequisite": 0})
	if not _script_names.has(name.to_lower()):
		_script_names[name.to_lower()] = id
	return id

func patch_script_trigger(name: String, cells: Array) -> bool:
	var id := int(_script_names.get(name.to_lower(), -1))
	if not has_trigger(id) or cells.is_empty() or cells.size() > 99:
		return false
	for cell: Variant in cells:
		if not cell is Vector3i or cell.x < 0 or cell.x >= 6400 or cell.y < 0 or cell.y >= 6400 or cell.z < 0 or cell.z > 15:
			return false
	for cell: Vector3i in cells:
		var key := script_patch_key(Vector2i(cell.x, cell.y), cell.z)
		# Native duplicate association ends this patch record, not merely a cell.
		if _script_patches.get(key, -1) == id:
			break
		_script_patches[key] = id
		navigation_revision += 1
	return true

func snapshot_script_triggers() -> Dictionary:
	var patches: Array = []
	var keys: Array = _script_patches.keys()
	keys.sort()
	for key: int in keys:
		patches.append([key >> 18, (key >> 4) & 0x3fff, key & 15, int(_script_patches[key])])
	return {"records": _script_records.duplicate(true), "names": _script_names.duplicate(), "patches": patches}

static func _script_integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value == int(value)

func validate_script_triggers(value: Variant) -> bool:
	if not value is Dictionary or value.size() != 3 or not value.get("records") is Array or not value.get("names") is Dictionary or not value.get("patches") is Array:
		return false
	for i in value["records"].size():
		var rec: Variant = value["records"][i]
		if not rec is Dictionary or rec.size() != 5:
			return false
		for field: String in ["self", "flags", "ref", "state", "prerequisite"]:
			if not _script_integer(rec.get(field)):
				return false
		if rec["self"] != count() + i or int(rec["flags"]) not in [0x81, 0x82, 0x2081] \
				or rec["ref"] < 0 or rec["ref"] > 0x7fffffff \
				or rec["prerequisite"] != 0 or rec["state"] < 0 or rec["state"] > 0xffff:
			return false
		if rec["ref"] != 0 or rec["flags"] == 0x2081:
			var porto := false
			for name: String in PORTO_DOOR_NAMES:
				if value["names"].get(name, -1) == rec["self"]:
					porto = true
					break
			if rec["ref"] <= 16 or rec["flags"] == 0x82 \
					or (not porto and value["names"].get("740", -1) != rec["self"] \
						and value["names"].get("chest701", -1) != rec["self"] \
						and value["names"].get("chest_demon4", -1) != rec["self"] \
						and value["names"].get("chest_demon2", -1) != rec["self"] \
						and value["names"].get("811", -1) != rec["self"] \
						and value["names"].get("860", -1) != rec["self"] \
						and not UNDERWORLD_DOOR_NAMES.any(func(name: String) -> bool:
							return value["names"].get(name, -1) == rec["self"])):
				return false
	for name: Variant in value["names"]:
		var id: Variant = value["names"][name]
		if not name is String or name.is_empty() or name != name.to_lower() or not _script_integer(id) or id < count() or id >= count() + value["records"].size():
			return false
	var seen := {}
	for patch: Variant in value["patches"]:
		if not patch is Array or patch.size() != 4 or not patch.all(_script_integer):
			return false
		if patch[0] < 0 or patch[0] >= 6400 or patch[1] < 0 or patch[1] >= 6400 or patch[2] < 0 or patch[2] > 15 or patch[2] == 1 or patch[3] < count() or patch[3] >= count() + value["records"].size():
			return false
		var key := script_patch_key(Vector2i(int(patch[0]), int(patch[1])), int(patch[2]))
		if seen.has(key):
			return false
		seen[key] = true
	return true

func restore_script_triggers(value: Variant) -> bool:
	if not validate_script_triggers(value):
		return false
	_script_records.clear()
	for source: Dictionary in value["records"]:
		var rec := {}
		for field: String in ["self", "flags", "ref", "state", "prerequisite"]:
			rec[field] = int(source[field])
		_script_records.append(rec)
	_script_names.clear()
	for name: String in value["names"]:
		_script_names[name] = int(value["names"][name])
	_script_patches.clear()
	for patch: Array in value["patches"]:
		_script_patches[script_patch_key(Vector2i(int(patch[0]), int(patch[1])), int(patch[2]))] = int(patch[3])
	navigation_revision += 1
	return true

func _init(path: String, member_offset: int = 0, member_length: int = -1) -> void:
	var embedded := member_length != -1
	var file := FileAccess.open(path if embedded else Pak.resolve(path), FileAccess.READ)
	if file == null:
		push_error("Triggers: cannot open %s" % path)
		return
	var length := member_length if embedded else file.get_length()
	if member_offset < 0 or length < TABLE_OFF or member_offset > file.get_length() - length:
		push_error("Triggers: invalid member bounds in %s" % path)
		return
	if member_offset != 0: file.seek(member_offset)
	var header := file.get_buffer(TABLE_OFF)
	if header.size() != TABLE_OFF or header.decode_u32(0) != 0x01475254:
		push_error("Triggers: invalid TRG v1 header in %s" % path)
		return
	var bytes := header.decode_u32(4) * RECORD_SIZE
	if bytes > length - TABLE_OFF or (embedded and bytes != length - TABLE_OFF):
		push_error("Triggers: truncated record table in %s" % path)
		return
	_records = file.get_buffer(bytes)

func count() -> int:
	return _records.size() / RECORD_SIZE

func has_trigger(trigger_id: int) -> bool:
	return trigger_id >= 0 and trigger_id < count() + _script_records.size()

func record(trigger_id: int) -> Dictionary:
	if not has_trigger(trigger_id):
		push_error("Triggers: missing record %d" % trigger_id)
		return {}
	if trigger_id >= count():
		return _script_records[trigger_id - count()].duplicate()
	var offset := trigger_id * RECORD_SIZE
	return {"self": _records.decode_u32(offset), "flags": _records.decode_u16(offset + 4),
		"ref": _records.decode_u32(offset + 6), "state": _records.decode_u16(offset + 10),
		"prerequisite": _records.decode_u32(offset + 12)}

func state(trigger_id: int) -> int:
	if not has_trigger(trigger_id):
		push_error("Triggers: missing state %d (not a null parent)" % trigger_id)
		return -1
	if trigger_id >= count():
		return int(_script_records[trigger_id - count()]["state"])
	return _records.decode_u16(trigger_id * RECORD_SIZE + 10)

## Whole-state assignment for authored/save/script/runtime snapshots. Unlike
## set_bits/reset_bits, this preserves the exact supplied state, including zero.
func replace_state(trigger_id: int, value: int) -> bool:
	if not has_trigger(trigger_id) or value < 0 or value > 0xffff:
		push_error("Triggers: invalid state assignment %d=%d" % [trigger_id, value])
		return false
	var previous := state(trigger_id)
	if previous != value:
		if trigger_id >= count():
			_script_records[trigger_id - count()]["state"] = value
			if ((previous ^ value) & 1) != 0 and not _script_patches.is_empty():
				navigation_revision += 1
		else:
			_records.encode_u16(trigger_id * RECORD_SIZE + 10, value)
		state_changed.emit(trigger_id, previous, value)
	return true


func bind_bellevue_door(trigger: int, reference: int) -> bool:
	if trigger != _script_names.get("740", -1) or trigger < count() \
			or not has_trigger(trigger) or reference <= 16:
		return false
	var row := _script_records[trigger - count()]
	if row["flags"] != 0x81 or row["ref"] != 0:
		return false
	row["ref"] = reference
	return true


func bind_porto_door(trigger: int, reference: int) -> bool:
	if trigger < count() or not has_trigger(trigger) or reference <= 16 \
			or not PORTO_DOOR_NAMES.any(
				func(name: String) -> bool: return _script_names.get(name, -1) == trigger):
		return false
	var row := _script_records[trigger - count()]
	if row["flags"] != 0x81 or row["ref"] != 0:
		return false
	row["ref"] = reference
	return true


func use_porto_door(trigger: int, reference: int, sender: int) -> bool:
	if sender < 1 or sender > 16 or reference <= 16 or trigger < count() or not has_trigger(trigger):
		return false
	if not PORTO_DOOR_NAMES.any(
			func(name: String) -> bool: return _script_names.get(name, -1) == trigger):
		return false
	var row := _script_records[trigger - count()]
	if row["ref"] != reference or row["flags"] not in [0x81, 0x2081]: return false
	# Linux 81629B6: class6/kind34/action33 marks player eligibility before toggling.
	row["flags"] |= 0x2000
	if (state(trigger) & 1) != 0: return close_door(trigger)
	if (state(trigger) & 0x8000) != 0: return false
	return open_door(trigger)

func bind_region16_door(trigger: int, reference: int) -> bool:
	if trigger < count() or not has_trigger(trigger) or reference <= 16 or _script_names.get("811", -1) != trigger:
		return false
	var row := _script_records[trigger - count()]
	if row["flags"] != 0x81 or row["ref"] != 0: return false
	row["ref"] = reference
	return true


func bind_script_chest(name: String, trigger: int, reference: int) -> bool:
	if name not in ["chest701","chest_demon4","chest_demon2"] or trigger != _script_names.get(name, -1) or trigger < count() \
			or not has_trigger(trigger) or reference <= 16:
		return false
	var row := _script_records[trigger - count()]
	if row["flags"] != 0x81 or row["ref"] != 0: return false
	row["ref"] = reference
	return true


func bind_region22_door(trigger: int, reference: int) -> bool:
	if trigger != _script_names.get("860", -1) or trigger < count() \
			or not has_trigger(trigger) or reference <= 16:
		return false
	var row := _script_records[trigger - count()]
	if row["flags"] != 0x81 or row["ref"] != 0: return false
	row["ref"] = reference
	return true

func bind_underworld_door(name: String, trigger: int, reference: int) -> bool:
	if name not in UNDERWORLD_DOOR_NAMES or trigger != _script_names.get(name, -1) \
			or trigger < count() or not has_trigger(trigger) or reference <= 16: return false
	var row := _script_records[trigger - count()]
	if row["flags"] != 0x81 or row["ref"] != 0: return false
	row["ref"] = reference
	return true


func toggle_bellevue_door(trigger: int, reference: int) -> bool:
	if trigger != _script_names.get("740", -1) or trigger < count() or not has_trigger(trigger):
		return false
	var row := _script_records[trigger - count()]
	if reference <= 16 or row["ref"] != reference or (row["state"] & 0xc000) != 0:
		return false
	row["flags"] |= 0x2000
	return close_door(trigger) if row["state"] & 1 else open_door(trigger)
## W2: the whole state array for save/snapshot. 2268 u16 states -- trivial
## to carry whole, and matching retail's own save-everything shape.
func snapshot_states() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(count())
	for i in count():
		out[i] = _records.decode_u16(i * RECORD_SIZE + 10)
	return out


## Counterpart: restores every state exactly (replace_state keeps zero and
## fires state_changed for the interior's bindings). False if the array is
## the wrong size -- a partial restore would be a silently different world.
func restore_states(states: PackedInt32Array) -> bool:
	if states.size() != count():
		push_error("Triggers: restore size %d != %d" % [states.size(), count()])
		return false
	for i in count():
		replace_state(i, states[i])
	return true


## W2: door open/close, transcribed from the use-object executors
## sub_82E2CF2 / sub_82BAE52: OPEN = setState(state | 1), CLOSE =
## resetState(1) on the door static's OWN trigger (object+52 <- static +39).
## Doors are item category 10; visibility follows free from the exact-mask
## interior admission. The interactive personality (flags & 0x44): a locked
## trigger (state 0x4000 set) refuses, and an unopened door with a nonzero
## prerequisite (+12) refuses too -- retail plays a locked sound there; the
## port has no prerequisite checker yet, so it just refuses (named gap).
## Returns true when the state changed (or was already open).
func open_door(trigger_id: int) -> bool:
	if not has_trigger(trigger_id):
		return false
	var st := state(trigger_id)
	if st & 1:
		return true
	if st & 0x4000:
		return false
	var rec := record(trigger_id)
	if (rec["flags"] & 0x44) != 0 and st == 0 and rec["prerequisite"] != 0:
		return false  # locked: retail plays sounds 331/332 here
	return set_bits(trigger_id, 1)


func close_door(trigger_id: int) -> bool:
	if not has_trigger(trigger_id):
		return false
	if state(trigger_id) & 1 == 0:
		return true
	return reset_bits(trigger_id, 1)


## Ordinary building setters: LGP 0x083A51DA / 0x083A5AC8, cross-build
## Win 0x00415F00 / 0x00416280. Interaction triggers (flags&0x44) additionally
## require the event/prerequisite/delayed-unlock systems, not implemented here.
func set_bits(trigger_id: int, mask: int) -> bool:
	if not _ordinary_update(trigger_id, mask):
		return false
	var value := state(trigger_id)
	if (mask & 0x8000) != 0:
		value |= 0x8000
	if ((value & 0x8000) == 0 or (mask & 1) == 0) and (value & 0x4000) == 0:
		value |= mask
	return replace_state(trigger_id, value)

func reset_bits(trigger_id: int, mask: int) -> bool:
	if not _ordinary_update(trigger_id, mask):
		return false
	var value := state(trigger_id) & ~(mask & 0xc000)
	if (value & 0xc000) == 0:
		value &= ~mask
	return replace_state(trigger_id, value)

func _ordinary_update(trigger_id: int, mask: int) -> bool:
	if not has_trigger(trigger_id) or mask < 0 or mask > 0xffff:
		push_error("Triggers: invalid bit update %d mask=%d" % [trigger_id, mask])
		return false
	if (int(record(trigger_id)["flags"]) & 0x44) != 0:
		push_error("Triggers: interaction events for record %d are not implemented" % trigger_id)
		return false
	return true
