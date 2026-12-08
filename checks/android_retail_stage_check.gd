extends "res://checks/check.gd"


func _init() -> void:
	super()
	if not expect(_isolate_user_data(), "Android importer check requires a fresh private XDG_DATA_HOME"):
		finish()
		return
	var script := "res://formats/retail_stage.gd"
	if not expect(ResourceLoader.exists(script), "owned data staging is unavailable"): finish(); return
	var Stage: Script = load(script)
	var root := ProjectSettings.globalize_path("user://retail-stage-check")
	var source := root.path_join("source")
	var destination := root.path_join("installs")
	var previous := destination.path_join("prior-install/sacred")
	_write(previous, "retained prior data".to_utf8_buffer())
	var save := "user://saves/autosave-seraphim-ancaria.json"
	_write(ProjectSettings.globalize_path(save), "retained save".to_utf8_buffer())
	var names := ["sacred", "pak/tiles.pak", "world/sectors.wldx", "bin/questpoolcode.bin"]
	var initial := ["original engine", "terrain bytes", "world bytes", ""]
	var manifest := _fixture(source, names, initial)
	for invalid: String in ["../save.json", "pak/../tiles.pak", "pak\\tiles.pak", "world/a#b", "pak/tiles.pak/x", "PAK/TILES.PAK",
			"scripts/us/.other", "scripts/.cvsignore", "scripts/us/.cvsignore/nested"]:
		var entries: Array = manifest["files"].duplicate(true)
		entries.append([invalid, 0, "".sha256_text()])
		if not expect(not Stage.plan({"schema": 1, "files": entries}, 2_000_000_000)["ok"],
				"readable relative names must not escape, collide or shadow a file: " + invalid): finish(); return
	if not expect(not Stage.plan(manifest, 1)["ok"], "insufficient space is refused before staging"): finish(); return
	var installed: Dictionary = Stage.import_tree(source, destination)
	if not expect(installed["ok"] and installed["path"] != previous.get_base_dir() \
			and FileAccess.get_file_as_string(installed["path"].path_join(names[1])) == initial[1] \
			and FileAccess.file_exists(installed["path"].path_join(names[3])),
			"verified files, including the authentic zero-length table shape, publish one separate root: " + str(installed)): finish(); return
	var same: Dictionary = Stage.import_tree(source, destination)
	if not expect(same["ok"] and same["path"] == installed["path"], "same manifest reuses its already-published root"): finish(); return
	var revised := ["second engine", "new terrain bytes", "new world bytes", ""]
	_fixture(source, names, revised)
	var partial := destination.path_join(".incoming/pak/tiles.pak")
	_write(partial, "abandoned partial file".to_utf8_buffer())
	_write(source.path_join(names[2]), "bad world bytes".to_utf8_buffer())
	var rejected: Dictionary = Stage.import_tree(source, destination)
	if not expect(not rejected["ok"] and not FileAccess.file_exists(partial) \
			and FileAccess.get_file_as_string(previous) == "retained prior data" \
			and FileAccess.get_file_as_string(save) == "retained save" \
			and FileAccess.get_file_as_string(installed["path"].path_join(names[1])) == initial[1],
			"digest mismatch discards the candidate and interrupted copy, never the previous data"): finish(); return
	_fixture(source, names, revised)
	var turns := [0]
	var cancelled: Dictionary = Stage.import_tree(source, destination, func() -> bool:
		turns[0] += 1
		return turns[0] > 3)
	if not expect(not cancelled["ok"] and not DirAccess.dir_exists_absolute(partial.get_base_dir().get_base_dir()) \
			and FileAccess.get_file_as_string(previous) == "retained prior data" \
			and FileAccess.get_file_as_string(save) == "retained save",
			"cancellation after copying some bytes preserves the previous install and saves"): finish(); return
	var replacement: Dictionary = Stage.import_tree(source, destination)
	expect(replacement["ok"] and replacement["path"] != installed["path"] \
		and FileAccess.get_file_as_string(replacement["path"].path_join(names[2])) == revised[2] \
		and FileAccess.get_file_as_string(installed["path"].path_join(names[1])) == initial[1],
		"retry publishes verified replacement without overwriting either older install")
	var incomplete: Dictionary = Stage.import_tree(source, ProjectSettings.globalize_path(Stage.APP_INSTALLS))
	if expect(incomplete["ok"], "the copy can be intact without being a runnable profile"):
		_write(ProjectSettings.globalize_path(Stage.SELECTION), "prior independent selection".to_utf8_buffer())
		expect(not Stage.select_verified(incomplete["path"]).is_empty() \
			and FileAccess.get_file_as_string(Stage.SELECTION) == "prior independent selection",
			"activation rejects incomplete data without altering the previous selection")
	var owned := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--install="):
			owned = arg.trim_prefix("--install=").simplify_path()
			break
	expect(Stage.validate_runtime(owned).is_empty(), "the mounted Linux Gold profile admits")
	var metadata := "scripts/us/.cvsignore"
	var metadata_text := "fixture"
	_write(source.path_join(metadata), metadata_text.to_utf8_buffer())
	var with_metadata := _fixture(source, names, revised)
	with_metadata["files"].append([metadata, metadata_text.length(), metadata_text.sha256_text()])
	_write(source.path_join(Stage.MANIFEST), JSON.stringify(with_metadata).to_utf8_buffer())
	var portable: Dictionary = Stage.import_tree(source, destination)
	expect(portable["ok"] and FileAccess.get_file_as_string(portable["path"].path_join(metadata)) == metadata_text,
		"Android copies the same fingerprint input as desktop instead of silently changing profile identity")
	for starter: String in ["save/hero06.pax", "save/hero07.pax"]:
		var bytes := FileAccess.get_file_as_bytes(owned.path_join(starter))
		_write(source.path_join(starter), bytes)
		with_metadata["files"].append([starter, bytes.size(), FileAccess.get_sha256(source.path_join(starter))])
	_write(source.path_join(Stage.MANIFEST), JSON.stringify(with_metadata).to_utf8_buffer())
	var bundled: Dictionary = Stage.import_tree(source, destination)
	if expect(bundled["ok"], "both stock Underworld heroes import from the owned Gold disc"):
		for starter: String in ["save/hero06.pax", "save/hero07.pax"]:
			expect(FileAccess.get_sha256(bundled["path"].path_join(starter)) == FileAccess.get_sha256(owned.path_join(starter)),
				"the staged starter retains its original bytes: " + starter)
	for row: Array in [["save/hero06.pax", 1, "x".sha256_text()], ["save/player.pax", 1, "x".sha256_text()]]:
		var private_save := manifest.duplicate(true)
		private_save["files"].append(row)
		expect(not Stage.plan(private_save, 2_000_000_000)["ok"], "a modified starter or personal export is not game data")
	_check_activation(Stage, root.path_join("activation-source"), save)
	finish()


static func _isolate_user_data() -> bool:
	var data := OS.get_environment("XDG_DATA_HOME").simplify_path().trim_suffix("/")
	const OWNER_ONLY := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER
	if not data.is_absolute_path() or data == OS.get_environment("HOME").path_join(".local/share").simplify_path() \
			or FileAccess.get_unix_permissions(data) != OWNER_ONLY:
		return false
	var profile := DirAccess.open("user://")
	if profile == null: return false
	profile.include_hidden = true
	for entry: String in profile.get_directories():
		if entry != "logs" or profile.is_link(entry): return false
	if not profile.get_files().is_empty(): return false
	var nonce := Crypto.new().generate_random_bytes(16)
	if nonce.size() != 16: return false
	var scratch := data.path_join(".android-retail-stage-check-" + nonce.hex_encode())
	if DirAccess.make_dir_absolute(scratch) != OK: return false
	OS.set_environment("XDG_DATA_HOME", scratch)
	return OS.get_user_data_dir().begins_with(scratch + "/")


func _check_activation(Stage: Script, source: String, save: String) -> void:
	var names := [
		"sacred", "pak/tiles.pak", "world/sectors.wldx", "world/sectors.keyx",
		"world/floor.pak", "world/static.pak", "world/triggers.pak",
		"pak/items.pak", "pak/models.pak", "pak/texture.pak", "pak/mixed.pak",
		"pak/motions.pak", "pak/weapon.pak", "pak/creature.pak", "bin/balance.bin",
		"scripts/us/global.res", "bin/type_npc_seraphim/startcode.bin",
		"bin/type_npc_seraphim/funkcode.bin", "bin/type_npc_seraphim/vectoren.bin",
	]
	var contents := names.duplicate()
	contents[0] = "\u007fELF\u0001\u0001"
	var destination := ProjectSettings.globalize_path(Stage.APP_INSTALLS)
	_fixture(source, names, contents)
	var first: Dictionary = Stage.import_tree(source, destination)
	if not expect(first["ok"] and Stage.select_verified(first["path"]).is_empty(),
			"the complete lowercase profile activates"): return
	names[0] = "SACRED"
	expect(DirAccess.rename_absolute(source.path_join("sacred"), source.path_join("SACRED")) == OK,
		"fixture moves the executable to uppercase")
	_fixture(source, names, contents)
	var uppercase: Dictionary = Stage.import_tree(source, destination)
	if expect(uppercase["ok"], "the uppercase executable candidate can be copied"):
		expect(not Stage.select_verified(uppercase["path"]).is_empty(),
			"activation rejects SACRED because Linux Gold runtime readers open lowercase sacred")
	expect(DirAccess.rename_absolute(source, source + "-unavailable") == OK, "fixture removes the source path")
	expect(Stage.selected_install() == first["path"] \
		and FileAccess.get_file_as_string(first["path"].path_join("sacred")) == contents[0] \
		and FileAccess.get_file_as_string(save) == "retained save",
		"rejected activation preserves the app-private selection and save without the source")
	names[0] = "Sacred.exe"
	contents[0] = "MZ"
	for i in range(1, names.size()):
		var parts: PackedStringArray = names[i].split("/")
		parts[0] = parts[0].to_upper()
		names[i] = "/".join(parts)
	var windows := source + "-windows"
	_fixture(windows, names, contents)
	DirAccess.remove_absolute(windows.path_join("openheilig-import.json"))
	var settings := "__support/app/Settings.cfg"
	_write(windows.path_join(settings), "DETAILLEVEL : 2\n".to_utf8_buffer())
	_write(windows.path_join("__support/app/Other.cfg"), "Not game data".to_utf8_buffer())
	var win: Dictionary = Stage.import_tree(windows, destination)
	if expect(win["ok"], "a plain Windows Gold folder copies through the Android importer"):
		expect(FileAccess.file_exists(win["path"].path_join(settings)) \
			and not FileAccess.file_exists(win["path"].path_join("__support/app/Other.cfg")),
			"only the shipped Windows settings template is copied from installer support")
		expect(Stage.select_verified(win["path"]).is_empty() and Stage.selected_install() == win["path"],
			"mixed-case Windows Gold data can be selected without disturbing the prior import")
		expect(Stage.validate_runtime(first["path"]).is_empty() and FileAccess.get_file_as_string(save) == "retained save",
			"switching to Windows Gold preserves Linux Gold and the save")


func _fixture(root: String, names: Array, text: Array) -> Dictionary:
	var entries: Array = []
	for i in names.size():
		var bytes: PackedByteArray = text[i].to_utf8_buffer()
		_write(root.path_join(names[i]), bytes)
		entries.append([names[i], bytes.size(), text[i].sha256_text()])
	var result := {"schema": 1, "files": entries}
	_write(root.path_join("openheilig-import.json"), JSON.stringify(result).to_utf8_buffer())
	return result


func _write(path: String, bytes: PackedByteArray) -> void:
	assert(DirAccess.make_dir_recursive_absolute(path.get_base_dir()) == OK)
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert(file != null and file.store_buffer(bytes))
	file.close()
