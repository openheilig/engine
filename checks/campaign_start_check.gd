extends "res://checks/check.gd"
const Start := preload("res://view/campaign_start.gd")
const ArtProfile := preload("res://world/art_profile.gd")
const Menu := preload("res://view/persistence_panel.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), "owned install mounts"):
		finish()
		return
	var app = load("res://main.gd").new()
	for hero_class: String in Start.CLASSES:
		app._start_class = hero_class
		app._campaign = ""
		if not expect(app._apply_retail_start(install), "class resolves its own campaign start"):
			continue
		for difficulty: int in [0, 1]:
			var session := GameSession.new_game(install, app.start_cell, "", app._start_template, difficulty)
			expect(session.error.is_empty(), "%s difficulty %d: %s" % [hero_class, difficulty, session.error])
			expect(session.start_class == hero_class and session.ambient.difficulty == difficulty,
				"selected hero and difficulty reach authoritative session state")
			if hero_class == "type_npc_elve" and session.error.is_empty():
				var elf := session.registry.get_actor(session.player_id)
				var view_body := session.native_models().index_of(app._player_model)
				expect(view_body >= 0 and view_body == elf.native_motion.model_entry,
					"the Wood Elf gameplay rig must play the equipped bow controls on the same body")
			if hero_class == "type_npc_darkelve" and difficulty == 0 and session.error.is_empty():
				_check_dark_elf_crowd(session)
			expect(Start.validate({"campaign": "underworld", "class": hero_class,
				"difficulty": difficulty, "hero_path": ""}, install) != "", "Underworld never silently substitutes a level-one hero")
	app.free()
	for file: String in ["hero06.pax", "hero07.pax"]:
		var path := install.path_join("save").path_join(file)
		var hero := Sacred.Hero.new(path)
		var session := GameSession.new_game(install, Vector2(6265,3864), path, "", 1, "underworld")
		if not expect(session.error.is_empty(), "supplied Underworld hero imports: " + session.error):
			continue
		expect(session.hero_level == hero.level and session.hero_skills == hero.skills(), "exported level and permanent skills are retained")
		var actor := session.registry.get_actor(session.player_id)
		var arts_before: Array = actor.native_profile["combat_arts"].duplicate(true)
		actor.native_profile_revision = -1
		expect(session._refresh_actor_profile(actor).is_empty(), "art profile recomputes")
		expect(actor.native_profile["combat_arts"] == arts_before, "temporary art bonuses do not accumulate across recomputes")
		var template := ""
		for name: String in DirAccess.get_files_at(install.path_join("templates")):
			if name.ends_with(".ptx") and Sacred.Hero.new(install.path_join("templates").path_join(name)).class_dir() == hero.class_dir():
				template = name
		var restored := GameSession.restore_candidate(install, template, "underworld", 1)
		var saved := session.snapshot()
		var reason := restored.restore(JSON.parse_string(JSON.stringify(saved)))
		expect(reason.is_empty(), "Underworld save restores without needing the original export: " + reason)
		expect(restored.hero_level == hero.level and restored.campaign == "underworld", "restored campaign retains the exported hero")
	var arts: Array = [{"id": 1041, "kind": 2, "level": 2, "temp": 0}]
	expect(ArtProfile.bonus(arts, 1009, 3, 9).is_empty() and arts[0]["temp"] == 3, "class-specific art alias receives the generic bonus")
	expect(ArtProfile.rebuild(arts, {1041: {"kind": 2, "base": 5.0, "step": 2.0}}).is_empty(), "art coefficients compose")
	expect(arts[0]["total"] == 12.0, "temporary ranks add half the permanent regeneration cost")
	expect(ArtProfile.reduce_recovery(arts, [1041], 100.0).is_empty(), "valid art recovery reduction applies")
	expect(is_equal_approx(arts[0]["total"], 6.0), "concentration halves a 100-percent recovery cost")
	var menu := Menu.new()
	menu.install_path = install
	menu.open_from_menu("campaign", [], "underworld")
	expect(menu._campaign_setup.visible and menu._campaign_setup.campaign == "underworld"
		and not menu._main_menu_button.visible and not menu._save_page_button.visible,
		"the main menu's Underworld Campaign opens campaign setup on Underworld, without in-game commands")
	var panel = menu._campaign_setup
	var captured: Array[Dictionary] = []
	panel.selected.connect(func(request: Dictionary) -> void: captured.append(request))
	var picker := panel.get_node_or_null("ImportHeroFile") as FileDialog
	if expect(picker != null and panel._empty_slots[0].visible
			and not panel.get_node("ImportHero").visible, "Underworld exposes import through an empty roster slot"):
		var verified_export := install.path_join("save/hero07.pax")
		picker.file_selected.emit(verified_export)
		picker.file_selected.emit(install.path_join("save/no-such-hero.pax"))
		panel._begin.pressed.emit()
		expect(captured.size() == 1 and captured[0]["class"] == "type_npc_daemonin" \
			and captured[0]["hero_path"] == verified_export, "invalid imports do not replace the exact valid export handed to Start")
	var returned := [false]
	menu.menu_returned.connect(func() -> void: returned[0] = true)
	menu._campaign_setup.cancelled.emit()
	expect(returned[0] and not menu.visible, "leaving campaign setup returns to the main menu")
	menu.open("pause", [], true, true)
	expect(not menu._campaign_setup.visible and menu._main_menu_button.visible and menu._continue_button.visible,
		"pause menu exposes resume/save/return, not campaign creation")
	menu.free()
	finish()

func _check_dark_elf_crowd(session: GameSession) -> void:
	var reason: String = preload("res://checks/native_item_fixture.gd").bind(session)
	if not expect(reason.is_empty(),reason): return
	var hero := session.registry.get_actor(session.player_id)
	var geometry = session._source_event_adapter
	var ordinary: Dictionary = geometry._crowd_bypass(hero)
	if not expect(ordinary.get("bypass") == false,"stock Dark Elf does not bypass occupied cells or refuse ordinary navigation"): return
	session.ambient.hero_set_counts[26] = 6
	expect(geometry._crowd_bypass(hero).get("bypass") == false,"six set pieces do not bypass the crowd")
	session.ambient.hero_set_counts[26] = 7
	expect(geometry._crowd_bypass(hero).get("bypass") == true,"the seventh set piece activates the authored crowd bypass")
	hero.native_movement.state252 = 11
	expect(geometry._crowd_bypass(hero).get("bypass") == false,"the native primary11 exclusion still wins")
