extends "res://checks/check.gd"
## Explicit imports obey the current profile guard and publish no partial actors/items.
const ModManifest := preload("res://formats/mod_manifest.gd")

func _init() -> void:
	super()
	var install: String = Sacred.find_install()
	if not expect(not install.is_empty(), "retail install is required"):
		finish(1)
		return
	var profile: ModManifest = ModManifest.new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var baseline: GameSession = GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(baseline.error.is_empty(), "ordinary admitted hero initializes: %s" % baseline.error):
		finish(1)
		return
	var before: Dictionary = baseline.snapshot()
	var original_actor: ActorState = baseline.registry.get_actor(baseline.player_id)
	var hero_path: String = install.path_join("save/hero06.pax")
	var definitions: Sacred.Items = Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	var hero: Sacred.Hero = Sacred.Hero.new(hero_path, definitions)
	if not expect(hero.found and hero.level >= 25,
			"owned export supplies an eligible Underworld hero"):
		finish(1)
		return
	var imported: GameSession = GameSession.new_game(install, Vector2(6265, 3864), hero_path, "", 1, "underworld")
	expect(imported.error.is_empty(), "exported hero starts Underworld: %s" % imported.error)
	expect(imported.hero_level == hero.level and imported.hero_xp == hero.experience
		and imported.hero_gold == hero.gold and imported.start_class == hero.class_dir(),
		"exported hero retains its actual class, progression and gold")
	for row: Dictionary in hero.items():
		var matched := false
		for item: ItemInstances.Instance in imported.items.all_instances():
			if item.source_ref == int(row["source_ref"]) and item.definition_id == int(row["definition_id"]):
				matched = true
		expect(matched, "exported item retains its source identity")
	expect(baseline.registry.get_actor(baseline.player_id) == original_actor
		and baseline.snapshot() == before, "separate import leaves the existing live session unchanged")
	var missing: GameSession = GameSession.new_game(install, Vector2(3236.5, 2511.5),
		install.path_join("save/does_not_exist.pax"))
	expect(not missing.error.is_empty() and missing.player_id == ActorRegistry.INVALID_ID
		and missing.registry.ids().is_empty() and missing.items.count() == 0,
		"missing explicit import refuses without substituting default state")
	var restored: GameSession = GameSession.new_game(install, Vector2.ZERO)
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(before))
	var reason: String = restored.restore(decoded)
	expect(reason.is_empty(), "ordinary admitted session still restores: %s" % reason)
	expect(restored.hero_level == baseline.hero_level and restored.hero_xp == baseline.hero_xp
		and restored.hero_gold == baseline.hero_gold and restored.items.snapshot() == baseline.items.snapshot(),
		"ordinary continuation retains actual progression and native starting items")
	print("hero_import_check\texported Underworld hero retained; missing imports remain atomic")
	finish()
