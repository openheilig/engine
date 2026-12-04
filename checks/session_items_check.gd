extends "res://checks/check.gd"
## session_items_check.gd -- C2 wiring: the session OWNS the item instances,
## pickup/drop go through the command door, and the save snapshot carries
## them with exact resolved profile identity. Ground items spawn at real cells; pickup moves the
## instance into the hero's inventory; drop puts it back on the ground at
## the hero's cell; the whole state roundtrips through SaveState.
const ModManifest := preload("res://formats/mod_manifest.gd")

func _init() -> void:
	super()
	var fails := 0
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var profile := ModManifest.new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return

	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(s.error.is_empty(), "selected native hero initializes: %s" % s.error):
		finish()
		return
	if not expect(preload("res://checks/native_item_fixture.gd").bind(s).is_empty(),
			"real world/source LOS owners bind for pickup"):
		finish()
		return

	var ground_cell: Vector2i = Movement.native_cell(s.registry.get_actor(s.player_id).native_movement.world_position)
	var dropped := preload("res://checks/native_item_fixture.gd").drop_carried(s, ground_cell)
	if not expect(not dropped.has("error"), str(dropped.get("error", ""))):
		finish()
		return
	var iid := int(dropped["id"])
	var err := ""
	if iid <= 0:
		fails += 1
		printerr("ground spawn failed")
	else:
		err = s.pickup_item(iid)
		if err != "":
			fails += 1
			printerr("pickup failed: %s" % err)
		var inst := s.items.instance(iid)
		if inst == null or inst.location != ItemInstances.Location.INVENTORY \
				or inst.owner_id != s.player_id:
			fails += 1
			printerr("instance not in hero inventory after pickup")

	# --- unequip: removal is never gated by a wear-permission rule ---
	# The item is worn, then removed. equip_item may refuse when the fixture's
	# definition has no compatible native slot; when it does wear, unequip must
	# return it to the inventory, clear the slot, and bump the owner revision
	# that keys the actor profile cache. If equip refused, that is reported
	# rather than silently skipped.
	if iid > 0:
		var equipped := s.equip_item(iid)
		if equipped == "":
			var revision_worn: int = s.items.equipment_revision(s.player_id)
			var removed := s.unequip_item(iid)
			if not expect(removed == "", "unequip of a worn item succeeds: %s" % removed):
				pass
			var after := s.items.instance(iid)
			if not expect(after != null and after.location == ItemInstances.Location.INVENTORY,
					"unequip returns the item to the inventory"):
				pass
			if not expect(after != null and after.slot == -1,
					"unequip clears the worn slot"):
				pass
			if not expect(s.items.equipment_revision(s.player_id) > revision_worn,
					"unequip bumps the owner equipment revision (profile cache key)"):
				pass
			if not expect(s.unequip_item(iid) == "",
					"unequipping an already-carried item is a no-op that succeeds"):
				pass
			# The ruling: removal must not consult _item_admission. Re-wearing and
			# removing again is what a wear-permission gate would break; here the
			# second removal must still succeed.
			if s.equip_item(iid) == "":
				if not expect(s.unequip_item(iid) == "",
						"a second wear/remove cycle still succeeds - removal is unguarded"):
					pass
		else:
			printerr("unequip not exercised: fixture item cannot be worn (%s)" % equipped)

	# --- pickup of an unknown/foreign instance is refused ---
	if s.pickup_item(999999) == "":
		fails += 1
		printerr("pickup of a nonexistent instance must fail")

	# --- drop puts it back on the ground at the hero's cell ---
	var hero := s.registry.get_actor(s.player_id)
	var drop_cell := Movement.native_cell(hero.native_movement.world_position)
	err = s.drop_item(iid, drop_cell)
	if err != "":
		fails += 1
		printerr("drop failed: %s" % err)
	var inst2 := s.items.instance(iid)
	if inst2 == null or inst2.location != ItemInstances.Location.GROUND \
			or inst2.cell != drop_cell or inst2.owner_id != 0:
		fails += 1
		printerr("instance not back on the ground after drop: %s" % str(inst2.to_dict() if inst2 else {}))
	var release: Vector3i = inst2.native_state["ground"]["position"]

	# Earn native residues and keep both authored start controls alive.
	s.steer_command(Vector2.RIGHT)
	hero.native_movement.local_target = Vector2(3239.5, 2511.5)
	for dt: float in [0.017, 0.011]:
		s.sim.tick_once(s.registry, hero.cell, dt)
	if not expect(hero.native_motion != null, "actual native body motion must be configured"):
		finish()
		return
	expect(hero.native_movement.positioned and hero.movement_phase == 2
		and hero.native_motion.queued != 0, "save control is mid-travel with dual authored controls")
	var native_before := hero.native_movement.snapshot()
	var motion_before := hero.native_motion.snapshot()
	# --- profile-bound snapshot carries items; roundtrip preserves location ---
	var snap := s.snapshot()
	var arr: Array = snap.get("items", [])
	if arr.size() != s.items.count():
		fails += 1
		printerr("snapshot items array size mismatch")
	var s2 := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	expect(preload("res://checks/native_item_fixture.gd").bind(s2).is_empty(),
		"fresh pickup continuation binds actual source owners")
	if s2.restore(snap) != "":
		fails += 1
		printerr("restore refused the matching-profile snapshot")
	var inst3 := s2.items.instance(iid)
	if inst3 == null or inst3.location != ItemInstances.Location.GROUND \
			or inst3.cell != drop_cell:
		fails += 1
		printerr("restored instance lost its ground state")
	var restored_hero := s2.registry.get_actor(s2.player_id)
	expect(restored_hero.native_movement.snapshot() == native_before
		and restored_hero.native_motion != null and restored_hero.native_motion.snapshot() == motion_before,
		"session restore preserves fractional travel and both control local clocks/rates")
	var malformed := snap.duplicate(true)
	malformed["actors"][0]["native_motion"]["queued"] = 0
	var retained_actor := s2.registry.get_actor(s2.player_id)
	var retained_items := s2.items
	var items_before := s2.items.snapshot()
	expect(s2.restore(malformed) != "" and s2.registry.get_actor(s2.player_id) == retained_actor
		and s2.items == retained_items and s2.items.snapshot() == items_before,
		"bad dual-control lifecycle leaves actor/items untouched")
	var bad_item := snap.duplicate(true)
	bad_item["items"][0]["native_inline"] = "00"
	expect(s2.restore(bad_item) != "" and s2.registry.get_actor(s2.player_id) == retained_actor
		and s2.items == retained_items, "bad native item leaves active actors/items untouched")
	var forged := snap.duplicate(true)
	var forged_movement: Dictionary = forged["actors"][0]["native_movement"]
	var consistent := Movement.new()
	expect(consistent.configure(int(forged_movement["walk_speed"]), int(forged_movement["run_speed"]),
		200, float(forged_movement["actor_multiplier"]), float(forged_movement["game_speed"]),
		int(forged_movement["mode"])) == "", "tamper control has internally consistent native arithmetic")
	forged_movement["percentage"] = consistent.percentage
	forged_movement["rate"] = consistent.rate
	expect(s2.restore(forged) != "" and s2.registry.get_actor(s2.player_id) == retained_actor
		and s2.items == retained_items, "mounted realized item inputs must reject a self-consistent forged speed")
	var forged_hand := snap.duplicate(true)
	forged_hand["actors"][0]["native_motion"]["weapon_mode"] = 0
	expect(s2.restore(forged_hand) != "" and s2.registry.get_actor(s2.player_id) == retained_actor
		and s2.items == retained_items, "restored authored weapon mode must match actual equipped slots")
	var forged_multiplier := snap.duplicate(true)
	var multiplier_movement: Dictionary = forged_multiplier["actors"][0]["native_movement"]
	expect(consistent.configure(int(multiplier_movement["walk_speed"]), int(multiplier_movement["run_speed"]),
		int(multiplier_movement["percentage"]), 2.0, float(multiplier_movement["game_speed"]),
		int(multiplier_movement["mode"])) == "", "multiplier forgery is internally consistent")
	multiplier_movement["actor_multiplier"] = 2.0
	multiplier_movement["rate"] = consistent.rate
	forged_multiplier["actors"][0]["native_motion"]["multiplier"] = preload("res://formats/common.gd").float64_hex(2.0)
	var no_control := snap.duplicate(true)
	no_control["actors"][0]["native_motion"] = null
	for bad: Dictionary in [forged_multiplier, no_control]:
		expect(s2.restore(bad) != "" and s2.registry.get_actor(s2.player_id) == retained_actor
			and s2.items == retained_items, "qualified native metadata/control cannot be forged or omitted")
	for dt: float in [0.007, 0.023, 0.019]:
		s.sim.tick_once(s.registry, s.registry.get_actor(s.player_id).cell, dt)
		s2.sim.tick_once(s2.registry, s2.registry.get_actor(s2.player_id).cell, dt)
		expect(s.snapshot() == s2.snapshot(), "restored native movement/motion continues exactly")
	s2._advance_ground_loot(0.1)
	var rising: Vector3i = inst3.native_state["ground"]["position"]
	expect(rising.z == release.z + 15 and Vector2i(rising.x, rising.y) != Vector2i(release.x, release.y),
		"a restored inventory throw advances both native position and height")
	for step in 90:
		s2._advance_ground_loot(1.0 / 60.0)
	expect(inst3.native_state["ground"]["position"].z < release.z
		and not inst3.native_state["ground"]["placement"]["flight"]["airborne"],
		"the physical throw hits the terrain and settles")

	print("session_items_check\tOK\tinstances=%d" % s.items.count())
	finish(1 if fails > 0 else 0)
