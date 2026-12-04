extends "res://checks/check.gd"
## save_state_check.gd -- the engine-owned session save (P1) must roundtrip
## the authoritative state through SaveStore's atomic write, refuse unknown
## schema versions and corrupt files explicitly, and restore transactionally
## (a failed load must leave the live state untouched).

func _init() -> void:
	super()
	var fails := 0

	# --- build a live state: registry with two actors + quest state ---
	var reg := ActorRegistry.new()
	var id1 := reg.spawn(101, Vector2(3236.5, 2511.5), 119, 119)
	var id2 := reg.spawn(102, Vector2(10.25, 20.75), 40, 40)
	var hero := reg.get_actor(id1)
	hero.facing = Vector2.from_angle(0.7)
	hero.support_layer = 2
	hero.support_ref = 77
	hero.native_type = 7
	hero.native_flags = 0x80
	hero.heading = Vector2(0.75, -0.25)
	hero.movement_phase = 2
	hero.direct_movement = true
	expect(hero.native_movement.configure(91, 137, 113, 1.0, 1.0, 2) == "",
		"authored movement configuration must be valid")
	expect(hero.native_movement.configure_steering(0, false, 0) == "",
		"authored steering configuration must be valid")
	hero.native_movement.bind_position(hero.cell, hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.native_movement.distance_q16 = 32123
	hero.native_movement.axis_q10 = Vector2i(613, -217)
	hero.native_movement.local_target = hero.cell + Vector2(4.0, 2.0)
	hero.native_movement.direct_active = true
	hero.native_movement.elapsed = 0.375
	hero.native_movement.last_update = 1234
	var npc := reg.get_actor(id2)
	npc.flags &= ~ActorState.FLAG_ALIVE
	var quest := QuestCast.new()
	quest.mark_entered(74)
	# set_var's argument is a BIT INDEX (it ORs 1 << bit) -- the state mask
	# for bit 2 is therefore 16, not 4.
	quest.set_var("74", 2)
	quest.create_npc("res:17095", 679, "novizin1", "auftrag10", "ECS_HEALING")
	quest.npc_goto("Res:17095", Vector2i(3237, 2514))

	var session := {
		"registry": reg, "quest_log": quest, "player_id": id1,
		"tick": 1234, "tick_hz": 30,
	}

	# --- snapshot, mutate everything, restore, compare ---
	var snap := SaveState.snapshot(session)
	var saved_cell := hero.cell
	var movement_before := hero.native_movement.snapshot()

	hero.cell = Vector2.ZERO
	hero.hp = 1
	hero.support_layer = 0
	hero.support_ref = 0
	npc.cell = Vector2(99, 99)
	reg.despawn(id2)
	quest.set_var("74", 3)

	var err: String = SaveState.restore(snap, session)
	if err != "":
		fails += 1
		printerr("restore failed: %s" % err)
	var h2 := reg.get_actor(id1)
	if h2 == null or h2.cell != saved_cell or h2.hp != 119 \
			or h2.hp_max != 119:
		fails += 1
		printerr("hero state not restored: %s" % [h2.dump_line() if h2 else "null"])
	expect(h2 != null and h2.support_layer == 2 and h2.support_ref == 77,
		"restored actor must retain its own support ordinal/reference, not current-world defaults")
	expect(h2.heading == Vector2(0.75, -0.25) and h2.movement_phase == 2
		and h2.direct_movement and h2.native_type == 7 and h2.native_flags == 0x80,
		"native identity and live command must roundtrip")
	expect(h2.native_movement.snapshot() == movement_before and h2.native_motion == null,
		"native fractional travel/local target must roundtrip without requiring motion models")
	var continued := Movement.new()
	expect(continued.restore(movement_before) == "", "saved movement must admit exact restore")
	for dt: float in [0.007, 0.013, 0.029]:
		var a_budget := h2.native_movement.begin_step(h2, dt, 1235)
		var b_budget := continued.begin_step(h2, dt, 1235)
		expect(a_budget == b_budget and h2.native_movement.snapshot() == continued.snapshot(),
			"restored native fractional integrator must continue exactly")
	# Retired identities are legal; restoring must not allocate a different id.
	var sparse: Dictionary = snap.duplicate(true)
	sparse["actors"][1]["id"] = 9
	sparse["next_actor_id"] = 13
	expect(SaveState.restore(sparse, session) == "" and reg.get_actor(9) != null
		and reg.next_id() == 13, "sparse actor ids and exact watermark must restore")
	expect(SaveState.restore(snap, session) == "", "original state must restore after sparse case")
	if reg.get_actor(id2) == null:
		fails += 1
		printerr("dead-actor record not restored")
	if reg.get_actor(id2) != null and reg.get_actor(id2).cell != Vector2(10.25, 20.75):
		fails += 1
		printerr("npc cell not restored")
	if reg.get_actor(id2) != null and (reg.get_actor(id2).flags & ActorState.FLAG_ALIVE) != 0:
		fails += 1
		printerr("npc dead flag not restored")
	if quest.state_of(74) != (1 << 2):
		fails += 1
		printerr("quest state not restored: %d" % quest.state_of(74))
	var cast: Array[Dictionary] = quest.cast
	if cast.is_empty() or cast[0]["cell"] != Vector2i(3237, 2514):
		fails += 1
		printerr("cast handle cell not restored")

	# Required support identity must validate before registry mutation.
	for bad_value: Variant in [-1, 1.5, true]:
		var malformed: Dictionary = snap.duplicate(true)
		malformed["actors"][0]["support_ref"] = bad_value
		var before := reg.get_actor(id1)
		expect(SaveState.restore(malformed, session) != "",
			"invalid static support reference must refuse restore")
		expect(reg.get_actor(id1) == before and before.support_ref == 77,
			"failed support validation must preserve the live registry")
	for field: String in ["id", "record_id", "hp", "hp_max", "flags", "ticks",
			"native_type", "native_flags", "movement_phase", "cell_x", "heading_x"]:
		for bad_value: Variant in [true, NAN]:
			var malformed: Dictionary = snap.duplicate(true)
			malformed["actors"][0][field] = bad_value
			var before := reg.get_actor(id1)
			expect(SaveState.restore(malformed, session) != "",
				"malformed actor %s must refuse" % field)
			expect(reg.get_actor(id1) == before, "refusal must retain live actor objects")
	var incoherent: Dictionary = snap.duplicate(true)
	incoherent["actors"][0]["cell_x"] += 0.5
	expect(SaveState.restore(incoherent, session) != "",
		"native integer/cell projection mismatch must refuse")
	var missing_factory: Dictionary = snap.duplicate(true)
	missing_factory["actors"][0]["native_motion"] = {}
	var retained := reg.get_actor(id1)
	expect(SaveState.restore(missing_factory, session) != ""
		and reg.get_actor(id1) == retained, "non-null motion without a factory must refuse transactionally")

	# --- store: atomic write + read-back parity ---
	var path := "user://_save_state_test/save.json"
	var err2: String = SaveStore.save(path, snap)
	if err2 != "":
		fails += 1
		printerr("store save failed: %s" % err2)
	var loaded := SaveStore.load(path)
	if loaded.is_empty():
		fails += 1
		printerr("store load returned empty")
	elif SaveState.restore(loaded, session) != "":
		fails += 1
		printerr("stored snapshot failed to restore")
	var before_refusal := FileAccess.get_sha256(path)
	var too_large := {"schema": GameSession.SCHEMA, "native_world": "00".repeat(8 * 1024 * 1024 + 1)}
	expect(not SaveStore.save(path, too_large).is_empty() and FileAccess.get_sha256(path) == before_refusal,
		"oversized native world cannot replace the last usable save")

	# --- negatives: corrupt file and wrong schema must refuse explicitly ---
	FileAccess.open(path, FileAccess.WRITE).store_string("{not json")
	if not SaveStore.load(path).is_empty():
		fails += 1
		printerr("corrupt JSON accepted")
	var wrong := {"schema": SaveState.SCHEMA + 99}
	SaveStore.save(path, wrong)
	if not SaveStore.load(path).is_empty():
		fails += 1
		printerr("unknown schema version accepted")
	for malformed_schema: Variant in [float(SaveState.SCHEMA) + 0.5, str(SaveState.SCHEMA)]:
		var malformed := {"schema": malformed_schema}
		var write_error := SaveStore.save(path, malformed)
		if not write_error.is_empty():
			fails += 1
			printerr("malformed-schema fixture write failed: %s" % write_error)
		elif not SaveStore.load(path).is_empty():
			fails += 1
			printerr("noninteger schema accepted: %s" % var_to_str(malformed_schema))
	# missing file
	if not SaveStore.load("user://_save_state_test/never-written.json").is_empty():
		fails += 1
		printerr("missing file accepted")

	finish(1 if fails > 0 else 0)
