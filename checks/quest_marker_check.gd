extends "res://checks/check.gd"
## Native dialogue state, not compass history or guessed quest progress, owns signs.
func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()):
		finish()
		return
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	session.quest_log = QuestCast.new()
	session.install = install
	session.player_id = session.registry.spawn(8, Vector2.ZERO, 100, 100)
	session.quest_log.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_zwerg")
	var runtime := preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = runtime
	if not expect(runtime.bootstrap(Sacred.Startcode.new(dir)) and runtime.start_quest(1), runtime.last_error):
		finish()
		return
	var entry := session.quest_log.entry("res:17085")
	var id := session.registry.spawn(297, Vector2(entry["cell"]), 100, 100)
	expect(session.quest_log.bind_actor("res:17085", id), "actual Romata dialogue binds its live actor")
	if not expect(session.has_method("quest_marker_states"), "NPC quest signs expose their source-owned dialogue states"):
		finish()
		return
	var index := int(entry["dialogue"])
	var name := str(runtime.definitions[index]["name"])
	for state in [0, 1, 4, 5, 8, 10, 11, 13, 14, 15]:
		expect(runtime.set_definition_state(name, state), "installed definition can change state")
		expect(session.quest_marker_states().get(id, -1) == state, "NPC sign follows SetDialogState %s" % state)
	var saved := JSON.parse_string(JSON.stringify(runtime.snapshot())) as Dictionary
	runtime.set_definition_state(name, 0)
	expect(runtime.restore(saved).is_empty() and session.quest_marker_states().get(id, -1) == 15,
		"Continue restores the saved marker variant without another marker save schema")
	var actor := session.registry.get_actor(id)
	actor.native_runtime["flags512"] = 0x1000 | 0x2000
	expect(session.quest_marker_states().get(id, -1) == 32, "smith takes native priority over trader")
	actor.native_runtime["flags512"] = 0x04000000
	expect(session.quest_marker_states().get(id, -1) == 35, "native fourth service flag selects service35")
	actor.native_runtime["flags512"] = 0
	actor.hp = 0
	expect(not session.quest_marker_states().has(id), "dead NPC cannot retain a floating sign")
	actor.hp = 100
	session.quest_log.quest_compass("res:17085")
	runtime.bind_dialogue("res:17085", 0)
	expect(not session.quest_marker_states().has(id), "old compass selection cannot resurrect a cleared dialogue marker")
	actor.native_runtime["flags512"] = 0x2000
	expect(session.quest_marker_states().get(id, -1) == 33, "native vendor service icon does not require a quest dialogue")
	actor.native_runtime["flags512"] = 0
	runtime.bind_dialogue("res:17085", index)
	expect(session.quest_marker_states().has(id), "rebinding a live dialogue restores its sign")
	session.registry.despawn(id)
	expect(not session.quest_marker_states().has(id), "retired actor cannot leave a stale marker")
	finish()
