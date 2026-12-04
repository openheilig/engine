extends "res://checks/check.gd"
const Preferences := preload("res://view/player_settings.gd")
const Map := preload("res://view/exploration_map.gd")
class Host extends "res://main.gd":
	func _ready() -> void:
		set_process(false)

func _init() -> void:
	super()
	_run.call_deferred()

func _run() -> void:
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), "owned install mounts"):
		finish()
		return
	var session := GameSession.new_game(install, Vector2(3236.5,2511.5))
	if not expect(preload("res://checks/native_item_fixture.gd").bind(session).is_empty(), "actual source world/LOS owners bind"):
		finish()
		return
	var host := Host.new()
	root.add_child(host)
	host._install_ref = install
	host._session = session
	host._registry = session.registry
	host._player_id = session.player_id
	host._startup_ready = true
	host._retail_settings = Sacred.SettingsCfg.new(install.path_join("settings.cfg"))
	Preferences.initialize(host._retail_settings)
	var panel := preload("res://view/settings_panel.gd").new()
	host.add_child(panel)
	expect(panel._controls.has("taskbar_icons"), "Settings exposes the damage badge toggle")
	expect(panel._controls.has("menu_art"), "Settings offers Basic and Gold menu graphics")
	var values := Preferences.current()
	values["size"] = Vector2i(1024, 768) # Headless DisplayServer has no physical window size.
	values.merge({"detail": 0, "quality": 1, "blood": false, "effects": 0.25,
		"voice": 0.5, "music": 0.75, "pickup": 0, "pickup_animation": false, "autosave": true,
		"autosave_interval": 30, "antialiasing": true, "explore": true, "map_opacity": 0.5}, true)
	expect(Preferences.save(values) == OK, "expanded settings persist")
	Preferences.apply(values)
	host._apply_player_settings(values)
	var no_badges := values.duplicate()
	no_badges["taskbar_icons"] = false
	no_badges["menu_art"] = 0
	expect(Preferences.save(no_badges) == OK and Preferences.read_saved().get("taskbar_icons") == false,
		"turning off damage badges survives reading the saved preference")
	expect(Preferences.read_saved().get("menu_art") == 0, "Basic menu graphics survive restart")
	expect(session.ambient.detail_level == 0 and session.native_source_context["blood_enabled"] == false,
		"world detail and gore settings reach actual session consumers")
	expect(host._retail_settings.native_sfx_preferences()["quality"] == 1,
		"sound quality reaches native audio preferences")
	for pair: Array in [[Preferences.SFX_BUS, 0.25], [Preferences.VOICE_BUS, 0.5], [Preferences.MUSIC_BUS, 0.75]]:
		expect(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(pair[0])), pair[1]), "independent audio bus applies its own gain")
	expect(host.get_viewport().msaa_3d == Viewport.MSAA_4X, "antialiasing applies to the actual viewport")
	var hero := session.registry.get_actor(session.player_id)
	var dropped := preload("res://checks/native_item_fixture.gd").drop_carried(session, Movement.native_cell(hero.native_movement.world_position))
	if not expect(not dropped.has("error"), "genuine owned item drops on current ground"):
		host.queue_free()
		finish()
		return
	var item_id := int(dropped["id"])
	var center := Movement.native_cell(hero.native_movement.world_position)
	var other := preload("res://checks/native_item_fixture.gd").drop_carried(session, center)
	var behind := preload("res://checks/native_item_fixture.gd").drop_carried(session, center)
	var unseen := preload("res://checks/native_item_fixture.gd").drop_carried(session, center)
	for pair: Array in [[behind.id, center + Vector2i.RIGHT], [unseen.id, center + Vector2i(20, 0)]]:
		var raw := Movement.cell_center(pair[1])
		session.items.set_ground_source(pair[0], Vector3i(raw.x, raw.y, 0), hero.support_layer, hero.support_ref, {})
	session.collect_nearby(2)
	session.after_tick()
	expect(session.items.instance(item_id).location == ItemInstances.Location.GROUND, "gold filter leaves ordinary loot")
	session.collect_nearby(0)
	session.move_command(Vector2i(hero.cell))
	session.after_tick()
	expect(session.items.instance(item_id).location == ItemInstances.Location.GROUND and
		session.items.instance(other.id).location == ItemInstances.Location.GROUND, "redirect cancels the whole collection")
	session.pickup_animation_enabled = true
	session.collect_nearby(0)
	session.after_tick()
	expect(session.items.instance(other.id).location == ItemInstances.Location.GROUND
		and session.items.instance(behind.id).location == ItemInstances.Location.GROUND,
		"Collect All leaves every adjacent item on the ground until reach contact")
	var saved_collect := session.snapshot()
	var restore_reason := session.restore(JSON.parse_string(JSON.stringify(saved_collect)))
	if not expect(restore_reason.is_empty(), "reload during Collect All preserves the pending sweep: " + restore_reason):
		finish(1)
		return
	hero = session.registry.get_actor(session.player_id)
	if not expect(session.pickup_motion != null, "restored Collect All resumes its queued reach"):
		finish(1)
		return
	session.pickup_motion.advance(0.5)
	session.after_tick()
	expect(session.items.instance(other.id).owner_id == session.player_id
		and session.items.instance(behind.id).owner_id == session.player_id
		and session.items.instance(item_id).location == ItemInstances.Location.GROUND,
		"one reach takes the newest registration in each adjacent cell, including loot outside the view list")
	session.pickup_animation_enabled = false
	session.pickup_motion.advance(0.5)
	session.after_tick()
	expect(session.items.instance(item_id).owner_id == session.player_id
		and session.items.instance(unseen.id).location == ItemInstances.Location.GROUND,
		"the next sweep takes the next same-cell item and leaves loot beyond 19 cells")
	var weapon: ItemInstances.Instance
	for item in session.items.all_instances():
		if item.owner_id == session.player_id and session.native_items().category_of(item.definition_id) == 5:
			weapon = item
			break
	if not expect(weapon != null, "native weapon for the unique filter"): finish(1); return
	var wid := weapon.instance_id
	expect(session.drop_item(wid, Vector2i(hero.cell)).is_empty(), "weapon drops on the hero's support")
	var ground_weapon := session.items.instance(wid)
	ground_weapon.native_inline.encode_u32(4, ground_weapon.native_inline.decode_u32(4) | 0xf0000)
	expect(not session.pickup_item(wid).is_empty(), "direct pickup still honors the starter weapon's 0x1000 flag")
	expect(session.drop_item(item_id, center).is_empty(), "ordinary potion is on the same support for the filter")
	session.collect_nearby(1)
	session.after_tick()
	expect(session.items.instance(wid).location != ItemInstances.Location.GROUND and
		session.items.instance(item_id).location == ItemInstances.Location.GROUND, "middle filter takes rare equipment but not an ordinary potion")
	expect(session.drop_item(wid, center).is_empty(), "rare item is available for the ring comparison")
	for pair: Array in [[item_id, center + Vector2i(0, -19)], [wid, center + Vector2i(-19, -19)]]:
		var raw := Movement.cell_center(pair[1])
		session.items.set_ground_source(pair[0], Vector3i(raw.x, raw.y, 0), hero.support_layer, hero.support_ref, {})
	expect(session.collect_nearby(0).is_empty() and session.sim.pending_goal == center + Vector2i(-19, -19),
		"ring 19 qualifies and the earlier cell beats an item closer in raw distance")
	session.move_command(center)
	var map := Map.new()
	root.add_child(map)
	map.hide()
	map.configure(Sacred.World.new(install.path_join("world")), session)
	map.preferences(true, 0.5)
	expect(session.explored_map_cells.has(Vector2i(50,39)), "live hero position reveals its actual map sector")
	expect(map._tiles.is_empty() and map._fog.is_empty(), "hidden minimap tracks discovery without building render nodes")
	map.show()
	map.update_hero()
	expect(map._tiles.has(Vector2i(50,39)) and map._fog[Vector2i(50,39)].texture != null,
		"first open builds the current hero sector and its fog")
	host._autosave_elapsed = 29.9
	host._ui_paused = true
	host._update_player_preferences(1.0)
	expect(is_equal_approx(host._autosave_elapsed, 29.9), "paused menu does not consume autosave time")
	host._ui_paused = false
	host._update_player_preferences(0.2)
	var saved := SaveStore.load("user://saves/autosave-type_npc_seraphim-ancaria.json", GameSession.SCHEMA)
	expect(not saved.is_empty() and saved["hero_level"] == session.hero_level,
		"autosave writes an actual reloadable authoritative session")
	values["effects"] = -1.0
	expect(Preferences.save(values) == ERR_INVALID_DATA, "out-of-range audio settings cannot replace the valid config")
	expect(Preferences.read_saved()["effects"] == 0.25, "rejected settings preserve the previous file")
	map.queue_free()
	host.queue_free()
	finish()
