extends "res://checks/check.gd"
## Actual scheduler+VM+session source constructor on an owned child surface.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish()
		return
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var definitions := Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")),
		definitions, creatures)
	var start := Vector2i(3236, 2511)
	interior.place_focus(Vector2(start) + Vector2(0.5, 0.5), 1, 1)
	var session := GameSession.new_game(install, Vector2(start) + Vector2(0.5, 0.5))
	session.quest_log.bind_runtime(session)
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(
		install.path_join("bin/type_npc_seraphim"), session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.sim.interior = interior
	session.sim.walk = Walkable.new(world)
	var hero := session.registry.get_actor(session.player_id)
	hero.support_ref = interior.support_ref()
	hero.support_layer = interior.support_layer()
	# Authored tagged record, not a copied retail fixture or mocked VM result.
	var args := PackedByteArray([1])
	args.append_array("support-fixture".to_ascii_buffer())
	args.append(0)
	args.append(2)
	var number := PackedByteArray()
	number.resize(4)
	number.encode_s32(0, 679)
	args.append_array(number)
	args.append(4)
	var position := PackedByteArray()
	position.resize(12)
	position.encode_s32(0, start.x)
	position.encode_s32(4, start.y)
	position.encode_s32(8, 0)
	args.append_array(position)
	var code := PackedByteArray()
	code.resize(4)
	code.encode_u16(0, ScriptVM.OP_CREATE_NPC)
	code.encode_u16(2, 4 + args.size())
	code.append_array(args)
	var vec := Sacred.Vectoren.new(install.path_join("bin/type_npc_seraphim"))
	# Only the authored procedure-table data is supplied; the scheduler,
	# decoder, host and actor-creation consumer are the production classes.
	vec._by_name = {"sector50039enter": {"name": "Sector50039Enter", "offset": 0,
		"length": code.size(), "quest": -1}}
	var result := session.enter_sector(Vector2i(50, 39), vec, code)
	expect(result["ok"], "source sector entry admits the owned child birth: %s" % result.get("error", ""))
	var actor := session.registry.get_actor(2)
	var expected := interior.initial_support_ref(start, 679, 0)
	if expect(actor != null, "actual sector scheduler must create its placed registry actor"):
		expect(expected != 0 and actor.support_ref == expected and actor.support_layer == 1,
			"sector creator must retain actual child identity on the actor, not only the view")
		var walk := Walkable.new(world)
		walk.interior = interior
		expect(walk.is_open_at_support(start.x, start.y, actor.support_ref, actor.support_layer),
			"created actor must use its own admitted child above the base wall")
		var saved := session.snapshot()
		expect(saved["actors"][1]["support_ref"] == expected and saved["actors"][1]["support_layer"] == 1,
			"sector actor occupied surface must be the identity saved for continuation")
	# Failure must be discovered by whole-hook admission, before a first birth
	# or any lifecycle/RNG/allocator write. The same real constructor handles
	# this authored second record; no view-side repair can make it pass.
	var rejected_session := GameSession.new_game(install, Vector2(start) + Vector2(0.5, 0.5))
	rejected_session.quest_log.bind_runtime(rejected_session)
	rejected_session.dialogue_runtime = preload("res://world/dialogue.gd").new(
		install.path_join("bin/type_npc_seraphim"), rejected_session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	rejected_session.sim.interior = interior
	rejected_session.sim.walk = Walkable.new(world)
	# The duplicate explicit handle is a second declared birth, not a no-op.
	var doubled := code + code
	vec._by_name["sector50039enter"]["length"] = doubled.size()
	var before := rejected_session.snapshot()
	var refused := rejected_session.enter_sector(Vector2i(50, 39), vec, doubled)
	expect(not refused["ok"] and rejected_session.snapshot() == before,
		"duplicate named creation refuses before admitted first-body live effects")
	finish()
