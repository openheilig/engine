extends "res://checks/check.gd"
## Instance identity, transactional ownership and lossless native payload saves.

func _init() -> void:
	super()
	var fails := 0

	var items := ItemInstances.new()
	_check_native_payloads()
	_check_native_statistics_revision()

	# --- unique ids; two instances of ONE definition stay distinct ---
	var a := items.spawn(4748, Vector2i(3232, 2512))
	var b := items.spawn(4748, Vector2i(3233, 2512))
	if a == b:
		fails += 1
		printerr("two spawns of definition 4748 must get distinct instance ids")
	if items.instance(a).definition_id != 4748 or items.instance(b).definition_id != 4748:
		fails += 1
		printerr("definition id must survive the spawn")
	if items.instance(a).cell == items.instance(b).cell:
		fails += 1
		printerr("the two instances must keep their own cells")

	# --- ownership transfer; hero picks up a, then b ---
	var hero_id := 1
	var err := items.transfer(a, ItemInstances.Location.INVENTORY, hero_id, 42)
	if err != "" or items.instance(a).location != ItemInstances.Location.INVENTORY \
			or items.instance(a).owner_id != hero_id or items.instance(a).native_state["inventory_owner_ref"] != 42:
		fails += 1
		printerr("pickup failed: %s" % err)
	err = items.transfer(b, ItemInstances.Location.INVENTORY, hero_id, 42)
	if err != "":
		fails += 1
		printerr("second pickup of the same definition must be independent: %s" % err)

	# --- invalid transfer changes NOTHING ---
	var before: Dictionary = items.instance(a).duplicate()
	err = items.transfer(a, ItemInstances.Location.EQUIPPED, 999, 91) # missing worn slot
	if err == "" or items.instance(a).location != int(before["location"]) \
			or items.instance(a).owner_id != int(before["owner_id"]):
		fails += 1
		printerr("a failed transfer must be refused without mutation")

	# --- despawned instances are gone and their id is never reused ---
	items.despawn(b)
	if items.instance(b) != null:
		fails += 1
		printerr("despawned instance must be gone")
	var c := items.spawn(5000, Vector2i(1, 1))
	if c <= b:
		fails += 1
		printerr("instance ids are monotonic -- despawn must not reissue %d" % b)

	# --- snapshot roundtrip (schema v2 carries items) ---
	var snap := {"schema": SaveState.SCHEMA, "actors": [], "quest_states": {},
		"quest_entered": [], "cast": [], "items": items.snapshot(),
		"next_item_id": items.next_id(), "tick": 0, "tick_hz": 30,
		"player_id": 0, "next_actor_id": 1}
	var restored := ItemInstances.from_snapshot(snap["items"])
	if restored.count() != items.count() or restored.instance(a) == null \
			or restored.instance(a).owner_id != hero_id \
			or restored.instance(c).definition_id != 5000:
		fails += 1
		printerr("item snapshot roundtrip lost state")

	print("item_state_check\tOK\tinstances=%d" % items.count())
	finish(1 if fails > 0 else 0)

func _check_native_payloads() -> void:
	var inline := PackedByteArray()
	inline.resize(130)
	inline.encode_u32(74, 812 | (3 << 16))
	inline.encode_s16(106, -23)
	var modifier := inline.duplicate()
	modifier.encode_s16(106, 41)
	var records: Array[Dictionary] = []
	for ref in [51, 52]:
		records.append({"definition_id": 75, "source_ref": ref,
			"source_type": 75, "source_flags": 0x400, "source_relation": 7,
			"native_inline": inline.duplicate(), "native_modifiers": [modifier.duplicate()]})
	var second_inline := inline.duplicate()
	second_inline.encode_s16(106, 19)
	records[1]["native_inline"] = second_inline
	var items := ItemInstances.new()
	var a := items.import_record(records[0], ItemInstances.Location.INVENTORY, 7)
	var b := items.import_record(records[1], ItemInstances.Location.INVENTORY, 7)
	expect(a > 0 and b > a, "import must allocate distinct monotonic identities")
	if a <= 0 or b <= 0:
		return
	expect(items.transfer(a, ItemInstances.Location.EQUIPPED, 7, 31, 13) == ""
		and items.instance(a).source_relation == 31 and items.instance(a).owner_id == 7,
		"an imported item must equip with the native actor reference, not the registry ID")
	expect(items.transfer(b, ItemInstances.Location.GROUND, 0, 0, -1, Vector2i(11, 12)) == "",
		"an imported item must drop ordinarily")
	var saved: Array = JSON.parse_string(JSON.stringify(items.snapshot()))
	expect(ItemInstances.validate_snapshot(saved) == "", "JSON payload snapshot must validate")
	var restored := ItemInstances.from_snapshot(saved)
	expect(restored != null, "JSON payload snapshot must restore")
	if restored == null:
		return
	expect(restored.instance(a).native_inline.decode_s16(106) == -23
		and restored.instance(a).native_inline[76] == 3,
		"negative attribute-selected inline slot must survive equip/save/restart")
	expect(restored.instance(a).native_modifiers[0].decode_s16(106) == 41,
		"vector modifier must survive equip/save/restart")
	expect(restored.instance(b).native_inline.decode_s16(106) == 19
		and restored.instance(b).cell == Vector2i(11, 12)
		and restored.instance(a).source_ref != restored.instance(b).source_ref,
		"same-definition instances must retain independent payload and dropped state")
	var before := items.snapshot()
	var watermark := items.next_id()
	expect(items.import_record(records[0], ItemInstances.Location.INVENTORY, 7) == 0,
		"duplicate native references must be refused")
	var malformed := records[1].duplicate(true)
	malformed["source_ref"] = 53
	malformed["native_inline"] = inline.slice(0, 129)
	expect(items.import_record(malformed, ItemInstances.Location.INVENTORY, 7) == 0,
		"truncated inline payload must be refused")
	malformed = records[1].duplicate(true)
	malformed["source_ref"] = 53
	malformed["native_modifiers"] = [PackedByteArray([1])]
	expect(items.import_record(malformed, ItemInstances.Location.INVENTORY, 7) == 0,
		"truncated vector payload must be refused")
	expect(items.import_record(records[1], ItemInstances.Location.GROUND, 7) == 0,
		"ground import cannot retain an actor owner")
	expect(items.transfer(a, ItemInstances.Location.GROUND, 7, 0) != "",
		"ground transfer cannot retain an actor owner")
	expect(items.transfer(a, ItemInstances.Location.INVENTORY, 7, 0) != "",
		"a missing native inventory ID refuses before moving the item")
	expect(items.snapshot() == before and items.next_id() == watermark,
		"refused imports/transfers must preserve items and identity watermark")
	var invalid := saved.duplicate(true)
	invalid[1]["source_ref"] = invalid[0]["source_ref"]
	expect(ItemInstances.validate_snapshot(invalid) != ""
		and ItemInstances.from_snapshot(invalid) == null,
		"duplicate snapshot references must reject the entire restore")
	invalid = saved.duplicate(true)
	invalid[0]["native_inline"] = "zz"
	expect(ItemInstances.validate_snapshot(invalid) != "",
		"malformed payload hex must not decode as absent or zero bonuses")
	for bad in [
			{"location": 99}, {"location": ItemInstances.Location.GROUND, "owner_id": 7},
			{"location": ItemInstances.Location.EQUIPPED, "owner_id": 0},
			{"slot": -1}, {"native_inline": ""},
			{"native_modifiers": ["00"]}, {"source_ref": 51.5}]:
		invalid = saved.duplicate(true)
		invalid[0].merge(bad, true)
		expect(ItemInstances.validate_snapshot(invalid) != ""
			and ItemInstances.from_snapshot(invalid) == null,
			"malformed snapshot must be refused before constructing any items: %s" % str(bad))
	invalid = saved.duplicate(true)
	invalid[1]["instance_id"] = invalid[0]["instance_id"]
	expect(ItemInstances.validate_snapshot(invalid) != ""
		and ItemInstances.from_snapshot(invalid) == null,
		"duplicate instance identities must not overwrite a restored item")
	expect(items.snapshot() == before, "snapshot refusals must not alter the live registry")
	var unknown := items.spawn(75, Vector2i.ZERO)
	expect(items.instance(unknown).native_inline.is_empty()
		and items.instance(unknown).native_modifiers.is_empty(),
		"an ungenerated spawn's payload must remain unknown")

func _check_native_statistics_revision() -> void:
	var items := ItemInstances.new()
	var revision := items.revision
	var id := items.spawn(75, Vector2i.ZERO)
	expect(items.revision > revision, "successful spawn must invalidate item consumers")
	revision = items.revision
	expect(items.transfer(id, ItemInstances.Location.EQUIPPED, 7, 31, 13) == ""
		and items.revision > revision, "successful equip must invalidate item consumers")
	revision = items.revision
	var before := items.snapshot()
	var modifiers: Array[PackedByteArray] = []
	var inline := PackedByteArray()
	inline.resize(130)
	inline.encode_s16(106, -17)
	expect(items.set_native_statistics(id, PackedByteArray(), modifiers) != "",
		"unknown statistics must not be accepted as zero bonuses")
	expect(items.set_native_statistics(id, inline.slice(0, 129), modifiers) != "",
		"partial inline statistics must be refused")
	modifiers.append(PackedByteArray([1]))
	expect(items.set_native_statistics(id, inline, modifiers) != "",
		"partial vector statistics must be refused")
	modifiers.clear()
	expect(items.set_native_statistics(id + 1, inline, modifiers) != "",
		"statistics of an unknown instance must be refused")
	expect(items.transfer(id, ItemInstances.Location.EQUIPPED, 0, 31, 13) != "",
		"failed equip must not invalidate consumers")
	items.despawn(id + 1)
	expect(items.revision == revision and items.snapshot() == before,
		"refused mutations must retain statistics, ownership and revision")
	var vector := inline.duplicate()
	vector.encode_s16(106, 33)
	modifiers.append(vector)
	expect(items.set_native_statistics(id, inline, modifiers) == ""
		and items.revision > revision, "actual statistics replacement must invalidate consumers")
	inline.encode_s16(106, 71)
	vector.encode_s16(106, 72)
	expect(items.instance(id).native_inline.decode_s16(106) == -17
		and items.instance(id).native_modifiers[0].decode_s16(106) == 33,
		"caller payload edits must not silently mutate installed statistics")
	var restored := ItemInstances.from_snapshot(JSON.parse_string(JSON.stringify(items.snapshot())))
	expect(restored != null and restored.instance(id).native_inline.decode_s16(106) == -17
		and restored.instance(id).slot == 13,
		"ordinary save/restart must retain changed equipped native statistics")
	revision = items.revision
	items.despawn(id)
	expect(items.revision > revision and items.instance(id) == null,
		"successful despawn must invalidate item consumers")
	revision = items.revision
	var imported := items.import_record({"definition_id": 75, "source_ref": 91,
		"source_type": 75, "source_flags": 0, "source_relation": 7,
		"native_inline": inline, "native_modifiers": modifiers},
		ItemInstances.Location.INVENTORY, 7)
	expect(imported > id and items.revision > revision,
		"successful native import must invalidate consumers and retain monotonic identity")
