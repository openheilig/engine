extends SceneTree
## Read-only effective configuration. Does not instantiate Main or play a game.

func _init() -> void:
	var output: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	var install: String = Sacred.find_install()
	if output.is_empty() or install.is_empty():
		quit(1)
		return
	var template_path: String = install.path_join("settings.cfg")
	var before: String = FileAccess.get_sha256(template_path)
	var settings: SettingsCfg = SettingsCfg.new(template_path)
	if not settings.found:
		quit(1)
		return
	var actions: Dictionary = {}
	for action: StringName in InputMap.get_actions():
		if not str(action).begins_with("iso_"):
			continue
		var events: Array[Dictionary] = []
		for event: InputEvent in InputMap.action_get_events(action):
			events.append({"event_class": event.get_class(), "description": event.as_text()})
		actions[str(action)] = events
	var locales: Array[String] = []
	for directory: String in DirAccess.get_directories_at(install.path_join("scripts")):
		locales.append(directory)
	locales.sort()
	var resource_path: String = install.path_join("scripts/us/global.res")
	var result: Dictionary = {"class": "measured", "scope": "headless config/API metadata, not rendered UI, physical input or audible output",
		"default_viewport": [ProjectSettings.get_setting("display/window/size/viewport_width"), ProjectSettings.get_setting("display/window/size/viewport_height")],
		"custom_iso_actions": actions, "installed_locale_directories": locales,
		"dialogue_source_selection": {"source": "main.gd:1441", "path": "scripts/us/global.res", "sha256": FileAccess.get_sha256(resource_path)},
		"template": {"selection": "direct owned install template, not active user configuration", "sha256": before,
			"fullscreen": settings.wants_fullscreen(), "sound": settings.wants_sound(), "native_sfx": settings.native_sfx_preferences()},
		"source_sha256": {"project.godot": FileAccess.get_sha256("res://project.godot"), "main.gd": FileAccess.get_sha256("res://main.gd"), "formats/settings_cfg.gd": FileAccess.get_sha256("res://formats/settings_cfg.gd")}}
	if before != FileAccess.get_sha256(template_path):
		quit(1)
		return
	var file: FileAccess = FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_string(JSON.stringify(result) + "\n")
	file.close()
	print("census-settings\tviewport=%s\tiso_actions=%d\tlocales=%s\ttemplate_unchanged=true" % [result["default_viewport"], actions.size(), locales])
	quit(0)
