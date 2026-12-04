extends "res://checks/check.gd"

const Source := preload("res://formats/armalion_source.gd")


func _init() -> void:
	super()
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 1, "pass the owned original December image"):
		finish(); return
	var source := Source.new(args[0])
	if not expect(source.error.is_empty(), source.error):
		finish(); return
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	session.items = ItemInstances.new()
	# The original flag word 3 uses bit2 to admit Gandhrak and bit4 to suppress him.
	session.native_source_context["armalion_quest_flags"] = {3: 0}
	for row: Array in [[Vector2i(38, 29), Vector3i.ZERO], [Vector2i(51, 34), Vector3i(1, 0, 0)],
			[Vector2i(50, 35), Vector3i(12, 10, 3)], [Vector2i(51, 35), Vector3i(2, 8, 1)],
			[Vector2i(50, 36), Vector3i(9, 7, 3)], [Vector2i(51, 36), Vector3i(8, 8, 1)],
			[Vector2i(50, 37), Vector3i.ZERO]]:
		var sector: Vector2i = row[0]
		var created := session.run_armalion_sector_hook(source, sector)
		if not expect(created["ok"], "source cohort %s: %s" % [sector, created.get("error", "")]):
			finish(); return
		var layers := Vector3i.ZERO
		for id: int in created["born"]:
			var actor := session.registry.get_actor(id)
			var cell := Movement.native_cell(actor.native_movement.world_position)
			layers[actor.support_layer] += 1
			expect(actor.native_runtime["occupancy_cell"] == cell
				and actor.native_runtime["occupancy_support"] == actor.support_ref,
				"authored actor owns its actual original occupancy chain")
		expect(layers == row[1], "source cohort %s has expected base, layer1 and layer2 counts" % sector)
		if sector == Vector2i(50, 35):
			var actor := session.registry.get_actor(created["born"][0])
			expect(actor.native_type == 655 and actor.support_ref == 243691
				and actor.native_runtime["occupancy_cell"] == Vector2i(3208, 2248), "actual original first indoor actor")
		var exited := session.run_armalion_sector_hook(source, sector, false)
		expect(exited["ok"] and exited["retired"] == created["born"]
			and session.registry.count() == 0 and session.items.count() == 0,
			"source exit retires exactly its actor and gear cohort: %s" % sector)
	session.native_source_context["armalion_quest_flags"][3] = 2
	var before := var_to_bytes(session.native_source_context)
	var invalid := session.run_armalion_sector_hook(source, Vector2i(51, 35))
	expect(not invalid["ok"] and invalid["error"].begins_with("ACS word 915:") \
		and var_to_bytes(session.native_source_context) == before and session.registry.count() == 0,
		"the reversed native horse lookup refuses the whole branch, not a partially published cohort")
	# Both original lookup-minus-one tests precede the malformed horse calls.
	session.native_source_context["armalion_lookup"][70] = -1
	session.native_source_context["armalion_lookup"][71] = -1
	var admitted := session.run_armalion_sector_hook(source, Vector2i(51, 35))
	if not expect(admitted["ok"] and admitted["born"].size() == 12,
			"real retired horse lookups leave only the authored Gandhrak branch: " + str(admitted.get("error", ""))):
		finish(); return
	var owner: int = session.native_source_context["armalion_lookup"][64]
	var gandhrak := session.registry.get_actor(owner)
	var equipped := session.items.equipped_by(owner)
	expect(gandhrak.native_type == 671 and gandhrak.native_runtime["level"] == 8 and gandhrak.support_ref == 253566 \
		and equipped.size() == 1 and equipped[0].definition_id == 1724 and equipped[0].slot == 10,
		"native flag word2 equips Gandhrak in the real hand register")
	var removed := session.run_armalion_sector_hook(source, Vector2i(51, 35), false)
	expect(removed["ok"] and removed["retired"] == admitted["born"] and session.items.count() == 0,
		"conditional actor and attached sword retire together")
	session.native_source_context["armalion_quest_flags"][3] = 6
	var suppressed := session.run_armalion_sector_hook(source, Vector2i(51, 35))
	expect(suppressed["ok"] and suppressed["born"].size() == 11 and session.items.count() == 0,
		"the original mask4 veto wins when bit2 is also set")
	session.run_armalion_sector_hook(source, Vector2i(51, 35), false)
	var absent := session.run_armalion_sector_hook(source, Vector2i(8, 69))
	expect(not absent["ok"] and session.registry.count() == 0, "unmounted sector008069 cannot fabricate its missing world")
	finish()
