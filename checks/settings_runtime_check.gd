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
	var values := Preferences.current()
	values["size"] = Vector2i(1024, 768) # Headless DisplayServer has no physical window size.
	values.merge({"detail": 0, "quality": 1, "blood": false, "effects": 0.25,
		"voice": 0.5, "music": 0.75, "pickup": 0, "autosave": true,
		"autosave_interval": 30, "antialiasing": true, "explore": true, "map_opacity": 0.5}, true)
	expect(Preferences.save(values) == OK, "expanded settings persist")
	Preferences.apply(values)
	host._apply_player_settings(values)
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
	session.collect_nearby(0)
	expect(session.items.instance(item_id).location == ItemInstances.Location.GROUND, "pickup off leaves ground items")
	session.collect_nearby(2)
	expect(session.items.instance(item_id).location == ItemInstances.Location.GROUND, "gold-only mode leaves ordinary items")
	var collected := session.collect_nearby(1)
	expect(collected["ok"] and session.items.instance(item_id).location != ItemInstances.Location.GROUND,
		"automatic collection uses the actual native range and LOS pickup path")
	var map := Map.new()
	root.add_child(map)
	map.configure(Sacred.World.new(install.path_join("world")), session)
	map.preferences(true, 0.5)
	expect(session.explored_map_cells.has(Vector2i(50,39)), "live hero position reveals its actual map sector")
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
