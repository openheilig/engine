extends "res://checks/check.gd"
## settings_cfg_check.gd -- U1: the retail per-user settings file parses
## (LF, "KEY : VALUE"), FULLSCREEN/SOUND semantics hold, and a missing file
## falls back cleanly.

func _init() -> void:
	super()
	var fails := 0

	# Write a synthetic retail-format config (the real one is the user's).
	var dir := "user://_settings_cfg_test"
	DirAccess.make_dir_recursive_absolute(dir)
	var p := dir.path_join("settings.cfg")
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_line("SOUND : 0")
	f.store_line("FULLSCREEN : 1")
	f.store_line("SOUNDQUALITY : 1")
	f.store_line("AUTOSAVE : 0")
	f.store_line("LOG : 1")
	f.close()

	var cfg: Sacred.SettingsCfg = Sacred.SettingsCfg.new(p)
	expect(cfg.found, "the config must parse")
	expect(cfg.wants_fullscreen(), "FULLSCREEN : 1 -> fullscreen")
	expect(not cfg.wants_sound(), "SOUND : 0 -> muted")
	expect(cfg.int_value("SOUNDQUALITY", 0) == 1, "SOUNDQUALITY reads")

	# 809C010: empty defaults on; any nonzero canonical integer enables SOUND.
	for case: Array in [["", true], ["0", false], ["1", true], ["2", true], ["-1", true]]:
		cfg.values["SOUND"] = case[0]
		expect(cfg.wants_sound() == bool(case[1]), "startup SOUND '%s' follows source enable rule" % case[0])
		expect(cfg.native_sfx_preferences()["enabled"] == bool(case[1]),
			"native SOUND '%s' follows independent source expectation" % case[0])
	cfg.values["SOUND"] = "0"

	# The real one, if the user has it, must parse too (its VALUES are the
	# user's business and are not asserted).
	var real: Sacred.SettingsCfg = Sacred.SettingsCfg.new(
		OS.get_environment("HOME").path_join(".lgp/sacred/settings.cfg"))
	if real.found:
		expect(real.values.has("SOUND") or real.values.is_empty(),
			"the real config parses")

	# Missing file: clean fallback.
	var ghost: Sacred.SettingsCfg = Sacred.SettingsCfg.new(dir.path_join("nope.cfg"))
	expect(not ghost.found, "missing file not found")
	expect(ghost.wants_sound(), "missing file defaults sound ON")
	expect(not ghost.wants_fullscreen(), "missing file defaults windowed")

	# First run: no user file, so the install template supplies the keys and
	# the origin is reported as the template, never as the user's own config.
	var install_dir := "user://_settings_cfg_install"
	DirAccess.make_dir_recursive_absolute(install_dir)
	var tmpl := FileAccess.open(install_dir.path_join("settings.cfg"), FileAccess.WRITE)
	tmpl.store_string("SOUND : 1\r\nFULLSCREEN : 0\r\nDETAILLEVEL : 2\r\nLANGUAGE : RU\r\n")
	tmpl.close()
	var first := Sacred.SettingsCfg.load_startup(
		dir.path_join("absent.cfg"), install_dir)
	expect(first.found, "template is found on first run")
	expect(first.provenance == "install-template", "origin is the install template, not the user")
	expect(first.wants_sound(), "template SOUND : 1 -> sound on")
	expect(first.native_corpse_detail().get("corpse_detail", -1) == 2, "template DETAILLEVEL reads")
	var russian_path := install_dir.path_join("scripts/ru/global.res")
	DirAccess.make_dir_recursive_absolute(russian_path.get_base_dir())
	var russian := FileAccess.open(russian_path, FileAccess.WRITE)
	russian.close()
	var english_path := install_dir.path_join("scripts/us/global.res")
	DirAccess.make_dir_recursive_absolute(english_path.get_base_dir())
	var english := FileAccess.open(english_path, FileAccess.WRITE)
	english.close()
	expect(first.resource_path(install_dir) == russian_path, "RU selects Russian even when US exists")
	first.values["LANGUAGE"] = "FR"
	first.provenance = "user"
	expect(first.resource_path(install_dir) == russian_path, "unavailable user locale falls back to the retail locale")
	tmpl = FileAccess.open(install_dir.path_join("settings.cfg"), FileAccess.WRITE)
	tmpl.store_string("LANGUAGE : DE\n")
	tmpl.close()
	expect(first.resource_path(install_dir) == english_path, "absent user and retail resources fall back to US")
	DirAccess.remove_absolute(russian_path)
	DirAccess.remove_absolute(english_path)

	# User file wins over the template.
	var user_first := Sacred.SettingsCfg.load_startup(p, install_dir)
	expect(user_first.provenance == "user", "an existing user file keeps its own origin")
	expect(not user_first.wants_sound(), "user SOUND : 0 beats the template")

	# Neither: absent, defaults, and no invented values.
	var none := Sacred.SettingsCfg.load_startup(
		dir.path_join("absent.cfg"), "user://_settings_cfg_none")
	expect(not none.found and none.provenance == "absent", "absent reports absent")
	expect(none.wants_sound() and not none.wants_fullscreen(), "absent keeps defaults")

	print("settings_cfg_check\tOK")
	finish(1 if fails > 0 else 0)
