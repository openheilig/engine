extends "res://checks/check.gd"

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()):
		finish(1)
		return
	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var problem := preload("res://checks/native_item_fixture.gd").bind(s)
	if not expect(problem.is_empty(), problem):
		finish(1)
		return
	s.quest_log.bind_runtime(s)
	s.sim.tick_once(s.registry, s.player_cell)
	var dir := install.path_join("bin/type_npc_seraphim")
	var dialogue := preload("res://world/dialogue.gd").new(dir, s.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	s.dialogue_runtime = dialogue
	if not expect(dialogue.bootstrap(s._source_bootstrap), dialogue.last_error):
		finish(1)
		return
	var hero := s.registry.get_actor(s.player_id)
	while not s.take_dialogue_request().is_empty(): pass
	for fixture: Array in [["res:17444", Vector2i(3360,2542)], ["res:17080", Vector2i(3442,2550)]]:
		var cell: Vector2i = fixture[1]
		var entry := s.quest_log.entry(fixture[0])
		var entered := s.enter_sector(cell / Sacred.SECT, dialogue.table, dialogue.code)
		if not expect(entered.get("ok", false), str(entered)):
			finish(1)
			return
		problem = s.materialize_source_actors(9)
		var actor := s.registry.get_actor(int(entry.get("actor_id", 0)))
		if not expect(problem.is_empty() and actor != null and Vector2i(actor.cell) == cell,
				"%s appears at its authored placement: %s" % [fixture[0], problem]):
			finish(1)
			return
		hero.native_movement.rebind_position(actor.cell + Vector2(0, 1))
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		hero.support_ref = actor.support_ref
		hero.support_layer = actor.support_layer
		s.game_active = true
		expect(s.request_talk(actor.id).get("ok", false), "the placed speaker accepts the talk command")
		s._before_talk_tick(s.player_id)
		var greeting := s.take_dialogue_request()
		if expect(greeting.get("owner_id") == actor.id, "talk approach opens the selected speaker's dialogue"):
			var page := dialogue.open(greeting["handle"])
			expect(page.get("ok", false) and not page.get("texts", []).is_empty(),
				"the speaker displays the installed dialogue: " + dialogue.last_error)
			dialogue.close()
		s.cancel_talk()
	var posts: Array = s._source_bootstrap.objects.filter(func(row: Dictionary) -> bool: return row["kind"] == "wegweiserF_55")
	if not expect(posts.size() == 1, "Bellevue waypoint sign has one authored object"):
		finish(1)
		return
	hero.native_movement.rebind_position(Vector2(posts[0]["cell"]) + Vector2(0.5,1.5))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = 0
	hero.support_layer = 0
	s.game_active = true
	while not s.take_dialogue_request().is_empty(): pass
	for use in 2:
		problem = s.request_open_container(posts[0])
		s._complete_container_open()
		var request := s.take_dialogue_request()
		if not expect(problem.is_empty() and request.get("definition") == "wegweiser_55", "sign requests its own dialogue on each use: %s %s" % [problem, s.error]):
			finish(1)
			return
		var page := dialogue.open_definition(request["definition"], request["owner_id"])
		expect(not page.get("texts", []).is_empty() and not page.get("choices", []).is_empty(), "the post opens a localized page with a dismissal choice")
		dialogue.close()
	var chests: Array = s._source_bootstrap.objects.filter(func(row: Dictionary) -> bool: return row["model"] == 5200)
	if not expect(not chests.is_empty(), "mounted game has a personal chest"):
		finish(1)
		return
	var chest: Dictionary = chests[0]
	hero.native_movement.rebind_position(Vector2(chest["cell"]) + Vector2(0.5, 1.5))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_layer = chest["layer"]
	s.game_active = true
	s._stamp_native_cell(hero)
	var carried: ItemInstances.Instance
	for item: ItemInstances.Instance in s.items.all_instances():
		if item.owner_id == hero.id and item.location == ItemInstances.Location.INVENTORY \
				and not item.definition_id in GameSession.InventoryGrid.COSMETIC_HAIR:
			carried = item
			break
	if not expect(carried != null, "hero starts with a depositable instance"):
		finish(1)
		return
	var id := carried.instance_id
	var ref := carried.source_ref
	var gold := s.hero_gold
	expect(s.request_open_container(chest).is_empty(), "personal chest accepts interaction")
	s._complete_container_open()
	problem = s.transfer_chest_item(id, false)
	if not expect(problem.is_empty() and s.items.instance(id).location == ItemInstances.Location.HERO_CHEST
			and s.hero_gold == gold and not s.opened_containers.has(chest["trigger"]),
			"deposit keeps the same item, does not cost gold or consume the chest: " + problem):
		finish(1)
		return
	problem = s.restore(JSON.parse_string(JSON.stringify(s.snapshot())))
	if not expect(problem.is_empty() and s.items.instance(id).source_ref == ref,
			"stored identity survives save and load: " + problem):
		finish(1)
		return
	expect(s.request_open_container(chest).is_empty(), "personal chest reopens after restore")
	s._complete_container_open()
	problem = s.transfer_chest_item(id, true)
	expect(problem.is_empty() and s.items.instance(id).location == ItemInstances.Location.INVENTORY
			and s.items.instance(id).source_ref == ref and s.hero_gold == gold,
			"withdraw returns the exact instance without changing gold: " + problem)
	_check_nobles(s, dialogue)
	finish()

func _check_nobles(s: GameSession, dialogue: RefCounted) -> void:
	for fixture: Vector3i in [Vector3i(53, 40, 671), Vector3i(52, 38, 668), Vector3i(53, 40, 671)]:
		var sector := Vector2i(fixture.x, fixture.y)
		var entry := s.enter_sector(sector, dialogue.table, dialogue.code)
		if not expect(entry.get("ok", false), "town Enter succeeds: " + str(entry)): return
		var found := false
		for row: Dictionary in entry.get("placed", []):
			if int(row["creature"]) != fixture.z: continue
			var noble := s.registry.get_actor(int(row["actor_id"]))
			found = noble != null and not s.is_hostile(noble.id) and noble.native_target_id == 0
		expect(found, "the town's authored nobleman is peaceful on entry and reentry")
		var count := s.registry.count()
		var same := s.enter_sector(sector, dialogue.table, dialogue.code)
		expect(same.get("ok", false) and not same["entered"] and s.registry.count() == count,
			"remaining in that sector cannot replay an authored birth")
