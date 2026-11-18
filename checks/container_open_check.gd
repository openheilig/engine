extends "res://checks/check.gd"
## Authored containers: the installed Seraphim start chest (two FillChest item
## records), a value-budget chest and a book stand open once through the
## session, drop real ground instances the hero can pick up, and stay empty
## across a snapshot round trip.
const Dialogue := preload("res://world/dialogue.gd")
const Fixture := preload("res://checks/native_item_fixture.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(Fixture.bind(s).is_empty(), "real world/source owners bind"):
		finish(1)
		return
	var dir := install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(dir, s.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	s.dialogue_runtime = runtime
	var start := Sacred.Startcode.new(dir)
	s._source_bootstrap = start
	var bound := s._bind_source_adapters(true)
	if not expect(bound == "", "session source adapters bind: " + bound):
		finish(1)
		return
	var records := {}
	for object: Dictionary in start.objects:
		records[str(object["trigger"])] = object
	for trigger in ["chest_sera2", "chestR1_31", "buecher_01"]:
		if not expect(records.has(trigger), "installed startcode declares %s" % trigger):
			finish(1)
			return

	var ground_before := _ground(s).size()
	var opened := s.open_container(records["chest_sera2"])
	expect(opened == "", "start chest opens: " + opened)
	var dropped := _ground(s)
	var definitions := []
	for item: ItemInstances.Instance in dropped:
		definitions.append(item.definition_id)
	definitions.sort()
	expect(definitions == [2149, 5394], "start chest yields exactly its two FillChest items, got %s" % str(definitions))
	expect(dropped.size() == ground_before + 2, "no extra start-chest output")

	var count := s.items.count()
	expect(s.open_container(records["chest_sera2"]) == "" and s.items.count() == count,
		"an opened chest never refills")
	expect(s.request_open_container(records["chest_sera2"]) != "", "reopening is refused with a notice")

	# Opened at the hero's feet: ordinary pickup admits it without walking.
	var picked: ItemInstances.Instance = dropped[0]
	expect(s.pickup_item(picked.instance_id) == "", "chest item is a genuine pickup: " + s.error)

	var gold := s.hero_gold
	var revision := s.items.revision
	expect(s.open_container(records["chestR1_31"]) == "", "value chest opens: " + s.error)
	expect(s.items.revision != revision or s.hero_gold > gold, "value chest produces items or gold")
	var book := s.open_container(records["buecher_01"])
	expect(book == "", "book stand opens: " + book)

	var snap := s.snapshot()
	expect(snap.get("opened_containers", []).has("chest_sera2"), "snapshot records opened containers")
	s.opened_containers.clear()
	var problem := s.restore(snap)
	expect(problem == "", "snapshot restores: " + problem)
	expect(s.opened_containers.has("chest_sera2") and s.opened_containers.has("chestR1_31"),
		"opened containers persist through the session snapshot")
	finish()

func _ground(s: GameSession) -> Array:
	var out := []
	for item: ItemInstances.Instance in s.items.all_instances():
		if item.location == ItemInstances.Location.GROUND:
			out.append(item)
	return out
