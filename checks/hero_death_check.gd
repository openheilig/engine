extends "res://checks/check.gd"
## Actual Main model/blood/position consumers, passive captured first death,
## repeated lethal control, and a fresh cold candidate. No VIOLENCE override,
## fake effect callback, substituted anchors or manufactured source clock.
const Store := preload("res://world/save_store.gd")
var host: Node
var input := ""

func _init() -> void:
	super()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--hero-death-input="):
			input = argument.trim_prefix("--hero-death-input=")
	if not expect(not input.is_empty(), "hero_death_check requires the actual captured before-request encounter snapshot"):
		finish()
		return
	allow_frames(180000)
	_run.call_deferred()

func _run() -> void:
	var captured := Store.load(input, GameSession.SCHEMA)
	if not expect(not captured.is_empty(), "before-request fixture has the actual composite save contract"):
		finish()
		return
	var loaded_at_boot := false
	host = load("res://main.tscn").instantiate()
	root.add_child(host)
	current_scene = host
	while not host._startup_ready:
		if not loaded_at_boot and host._main_menu != null \
				and host._main_menu.visible and host._session == null:
			var problem: String = host._load_session(input)
			if not expect(problem.is_empty(), "actual boot candidate admission: " + problem):
				finish()
				return
			host._restored_on_boot = true
			host.boot_choice_ready.emit()
			loaded_at_boot = true
		await process_frame
	if not expect(await host._await_settled(), "actual Main reaches settled mounted consumers"):
		finish()
		return
	if not loaded_at_boot:
		if not expect(host._load_session(input).is_empty(), "actual captured encounter loads through Main's cold candidate"):
			finish()
			return
		host._reconcile_restored_session()
	if host._persistence_panel.visible:
		await process_frame
		host._persistence_panel._continue_button.grab_focus()
		Drive._key("Enter", true)
		Input.flush_buffered_events()
		Drive._key("Enter", false)
		Input.flush_buffered_events()
		await process_frame
	if not expect(not host._ui_paused and not host._persistence_panel.visible,
			"real Continue resumes the cold candidate before source recovery is observed"):
		finish()
		return
	var session: GameSession = host._session
	var hero := session.registry.get_actor(session.player_id)
	var reference := hero.native_reference
	var existing_generation := 0
	for incoming: Dictionary in captured["actors"]:
		if int(incoming["id"]) == session.player_id:
			existing_generation = int(incoming["native_source"]["corpse"]["generation"])
	var gold := int(captured["hero_gold"])
	# The first death is passive ordinary combat from the actual captured save.
	if not await _wait_recovery(existing_generation + 1):
		finish()
		return
	session = host._session
	hero = session.registry.get_actor(session.player_id)
	_check_recovered(session, hero, reference, gold, existing_generation + 1)
	var first_history: Array = hero.native_runtime["corpse_history"].duplicate(true)
	var consequence: Array = []
	for row: Dictionary in session.native_transitions:
		if row["kind"] in ["callback", "reward", "generation"]:
			consequence.append(row.duplicate(true))
	var callbacks := session.native_callbacks.duplicate(true)
	# Keep the real robber's once-only source body until native retirement,
	# then require cold admission against its SAVED equipment revision history.
	while session.registry.get_actor(6) != null:
		await process_frame
		if not expect(session.error.is_empty(), "actual retired-body continuation: " + session.error):
			finish()
			return
	var retired_revision := -1
	for retired: Dictionary in session.native_retired_actors:
		if int(retired["id"]) == 6:
			retired_revision = int(retired["native_source"]["profile_revision"])
	expect(retired_revision == session.items.equipment_revision(6) and retired_revision > 0,
		"actual retired armed robber preserves its nonzero source equipment revision")
	var snapshot: Dictionary = session.snapshot()
	var saved_gold := session.hero_gold
	var next_reference := session.native_next_reference
	var path := "user://hero-death-check.json"
	if not expect(Store.save(path, snapshot).is_empty(), "completed recovery serializes its actual source owners"):
		finish()
		return
	var cold_reason: String = host._load_session(path)
	if not expect(cold_reason.is_empty(),
			"fresh cold candidate admits recovered actor and historical FX reservations: " + cold_reason):
		finish()
		return
	host._reconcile_restored_session()
	await process_frame
	session = host._session
	hero = session.registry.get_actor(session.player_id)
	expect(session.hero_gold == saved_gold and session.native_next_reference == next_reference
		and hero.native_runtime["corpse_history"] == first_history,
		"cold recovery cannot heal/charge again or reissue source reservations")
	# Repeated zero-life input is a lethal control, not a forced recovery packet.
	# Every following animation/position/gold/event edge uses actual Main owners.
	hero.hp = 0
	session.check_hero_death()
	if not await _wait_recovery(existing_generation + 2):
		finish()
		return
	session = host._session
	hero = session.registry.get_actor(session.player_id)
	_check_recovered(session, hero, reference, saved_gold, existing_generation + 2)
	expect(hero.native_runtime["corpse_history"][0] == first_history[0],
		"repeated death never replaces the first generation's source control/FX evidence")
	var after_consequence: Array = []
	for row: Dictionary in session.native_transitions:
		if row["kind"] in ["callback", "reward", "generation"]:
			after_consequence.append(row.duplicate(true))
	expect(after_consequence == consequence and session.native_callbacks == callbacks,
		"hero recovery preserves the actual encounter callback/reward/generation history")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	finish()

func _wait_recovery(generation: int) -> bool:
	while true:
		await process_frame
		var session: GameSession = host._session
		if not expect(session.error.is_empty(), "actual recovery consumer: " + session.error):
			return false
		var hero := session.registry.get_actor(session.player_id)
		if hero.native_corpse.generation == generation and hero.native_corpse.recovery_emitted:
			await process_frame
			hero = host._session.registry.get_actor(host._session.player_id)
			var raw := Vector2i(hero.native_runtime["recovery701"], hero.native_runtime["recovery705"])
			var layer := int(hero.native_runtime["recovery709"])
			var interior: Interior = host._session.sim.interior
			var parent := interior.parent_for_cell(Movement.native_cell(raw))
			if not expect(hero.support_layer == layer
					and hero.support_ref == interior.support_ref_at(Movement.native_cell(raw), layer),
					"completed source recovery retains admitted actor support through the next real Main tick"):
				return false
			if layer > 0 and not expect(not parent.is_empty()
					and interior.state(int(parent["trigger"])) == (2 if layer == 1 else 4 if layer == 2 else 1),
					"native recovered focus selects the destination cutaway trigger state"):
				return false
			return true
	return false

func _check_recovered(session: GameSession, hero: ActorState, reference: int, gold: int, generation: int) -> void:
	var penalty: int = gold >> 1 if int(session.ambient.difficulty) == 4 else gold / [20, 10, 7, 5][int(session.ambient.difficulty)]
	expect(hero.hp > 0 and hero.hp <= hero.hp_max and hero.native_runtime["hp_cache"] == hero.hp_max
		and (hero.flags & ActorState.FLAG_ALIVE) != 0 and not hero.native_death_consumed
		and not session.hero_dead, "current life/cache and alive dispatch consume native recovery")
	var raw := Vector2i(hero.native_runtime["recovery701"], hero.native_runtime["recovery705"])
	expect(hero.native_movement.positioned and hero.native_movement.world_position == Movement.cell_center(Movement.native_cell(raw)),
		"genuine loaded anchor uses actual admitted source cell-center position")
	expect(session.hero_gold == gold - penalty, "difficulty gold penalty occurs exactly once")
	expect(hero.native_reference == reference and hero.native_corpse.generation == generation
		and hero.native_runtime["corpse_history"].size() == generation,
		"actor identity survives monotonic completed corpse generations")
