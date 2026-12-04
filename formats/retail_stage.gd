extends RefCounted
## A single import worker owns the app-private destination. A crash can leave
## only .incoming; complete digest-addressed roots are never modified here.

const MANIFEST := "openheilig-import.json"
const READY := ".openheilig-import"
const APP_INSTALLS := "user://retail-imports"
const SELECTION := "user://retail-import-selected"
const CHUNK := 1024 * 1024
const RESERVE := 512 * CHUNK
const MAX_BYTES := 8 * 1024 * CHUNK
const MAX_MANIFEST := 512 * 1024
const DIRECTORIES := ["bin", "pak", "world", "scripts", "templates", "movie", "mp3", "font", "resource"]
const ROOT_FILES := ["sacred", "sacred.exe", "settings.cfg", "credits.txt", "credits2.txt"]
# The vanilla Linux fingerprint includes this retail file; other dot paths are not importable.
const PROFILE_METADATA := "scripts/us/.cvsignore"
# Only the two stock exports from the Linux Gold disc, never a player's save directory.
const BUNDLED_HERO_DIGESTS := {
	"save/hero06.pax": "d66a82a06c1d935a5c83e0ff48b0e96cf6b7ddfae17adeb4b5b3cbbd408db392",
	"save/hero07.pax": "63a064c23a61c93579c946af7840a449e4126c9ef5d2469840e056258aaacd57",
}


static func validate_runtime(path: String) -> String:
	var profile := InstallProfile.probe(path)
	if not profile.ok(): return profile.error_text()
	if profile.family != InstallProfile.Family.LGP_LINUX:
		return "This Android build needs the prepared Linux Gold data"
	for file: String in [
		"sacred", "world/floor.pak", "world/static.pak", "world/triggers.pak", "world/sectors.keyx",
		"pak/items.pak", "pak/models.pak", "pak/texture.pak", "pak/mixed.pak",
		"pak/motions.pak", "pak/weapon.pak", "pak/creature.pak", "bin/balance.bin",
		"scripts/us/global.res", "bin/type_npc_seraphim/startcode.bin",
		"bin/type_npc_seraphim/funkcode.bin", "bin/type_npc_seraphim/vectoren.bin",
	]:
		if not FileAccess.file_exists(path.path_join(file)):
			return "The retail import is missing " + file
	return ""


static func selected_install() -> String:
	if not FileAccess.file_exists(SELECTION): return ""
	var name := FileAccess.get_file_as_string(SELECTION)
	if not name.begins_with("retail-") or not _sha_text(name.trim_prefix("retail-")):
		return ""
	var path := ProjectSettings.globalize_path(APP_INSTALLS).path_join(name)
	if FileAccess.get_file_as_string(path.path_join(READY)) != name.trim_prefix("retail-"):
		return ""
	return path


static func select_verified(path: String) -> String:
	var name := path.get_file()
	if path.get_base_dir() != ProjectSettings.globalize_path(APP_INSTALLS) \
			or not name.begins_with("retail-") or not _sha_text(name.trim_prefix("retail-")) \
			or FileAccess.get_file_as_string(path.path_join(READY)) != name.trim_prefix("retail-"):
		return "Imported data is not ready to select"
	var problem := validate_runtime(path)
	if not problem.is_empty(): return problem
	var temporary := SELECTION + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null: return "Cannot record the selected data folder"
	var stored := file.store_string(name)
	file.flush()
	file.close()
	if not stored or FileAccess.get_file_as_string(temporary) != name:
		return "Cannot verify the selected data folder"
	if DirAccess.rename_absolute(temporary, SELECTION) != OK:
		return "Could not select the new data; the previous selection is unchanged"
	return ""


static func plan(document: Variant, free_bytes: int) -> Dictionary:
	if not document is Dictionary or document.size() != 2 or document.get("schema") != 1 \
			or not document.get("files") is Array or document["files"].size() > 4096:
		return _error("Invalid import manifest")
	var total := 0
	var files: Array[Array] = []
	var names := {}
	var directories := {}
	for row: Variant in document["files"]:
		if not row is Array or row.size() != 3 or not row[0] is String \
				or not (row[1] is int or row[1] is float) or not is_finite(float(row[1])) \
				or row[1] < 0 or row[1] > MAX_BYTES \
				or row[1] != int(row[1]) or not row[2] is String or not _sha_text(row[2]):
			return _error("Invalid import file entry")
		var path: String = row[0]
		if path.length() > 240 or path.contains("\\") or path.contains(":") or path.contains("#"):
			return _error("Invalid import path: " + path)
		var parts := path.split("/")
		if parts.is_empty() or parts.size() > 12: return _error("Invalid import path: " + path)
		for part: String in parts:
			if part.is_empty() or (part.begins_with(".") and path != PROFILE_METADATA) or part != part.strip_edges():
				return _error("Invalid relative path: " + path)
			for i in part.length():
				if part.unicode_at(i) < 32: return _error("Invalid relative path")
		if (parts.size() == 1 and parts[0].to_lower() not in ROOT_FILES) \
				or (parts.size() > 1 and parts[0].to_lower() not in DIRECTORIES and BUNDLED_HERO_DIGESTS.get(path) != row[2]):
			return _error("Not a retail data path: " + path)
		var key := path.to_lower()
		if names.has(key) or directories.has(key): return _error("Colliding import path: " + path)
		var prefix := ""
		for i in parts.size() - 1:
			prefix = parts[i] if prefix.is_empty() else prefix + "/" + parts[i]
			var folded := prefix.to_lower()
			if names.has(folded) or directories.get(folded, prefix) != prefix:
				return _error("Colliding import directory: " + prefix)
			directories[folded] = prefix
		names[key] = true
		total += int(row[1])
		if total > MAX_BYTES: return _error("Retail data exceeds the import limit")
		files.append([path, int(row[1]), row[2]])
	if not names.has("pak/tiles.pak") or not names.has("world/sectors.wldx") \
			or names.has("sacred") == names.has("sacred.exe"):
		return _error("The selected directory is not a complete retail import")
	if free_bytes < total + RESERVE: return _error("Not enough app-private space for the selected retail data")
	files.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return {"ok": true, "files": files, "bytes": total, "digest": JSON.stringify(files).sha256_text()}


static func import_tree(source: String, destination: String, cancelled := Callable()) -> Dictionary:
	if source.is_empty() or source.contains("#"):
		return _error("Select a retail directory")
	var manifest := FileAccess.open(_source_path(source, MANIFEST), FileAccess.READ)
	if manifest == null: return _error("Cannot read the selected directory or its " + MANIFEST)
	var length := manifest.get_length()
	if length <= 0 or length > MAX_MANIFEST: return _error("Invalid import manifest size")
	var json := JSON.new()
	if json.parse(manifest.get_buffer(length).get_string_from_utf8()) != OK:
		return _error("The selected import manifest is not valid JSON")
	manifest.close()
	if DirAccess.make_dir_recursive_absolute(destination) != OK:
		return _error("Cannot open app-private retail storage")
	var disk := DirAccess.open(destination)
	if disk == null or disk.is_link(".incoming"):
		return _error("App-private import staging is unavailable")
	# Inspect/reuse an already-published root before charging for a second copy.
	var admitted := plan(json.data, MAX_BYTES + RESERVE)
	if not admitted["ok"]: return admitted
	var name := "retail-" + str(admitted["digest"])
	var published := destination.path_join(name)
	if disk.is_link(name): return _error("Linked retail import destination refused")
	if DirAccess.dir_exists_absolute(published):
		if FileAccess.get_file_as_string(published.path_join(READY)) == admitted["digest"]:
			return {"ok": true, "path": published}
		return _error("An incomplete retail destination already exists; left untouched")
	var incoming := destination.path_join(".incoming")
	if DirAccess.dir_exists_absolute(incoming) and not _clear(incoming):
		return _error("Cannot clean the interrupted import")
	if disk.get_space_left() < int(admitted["bytes"]) + RESERVE:
		return _error("Not enough app-private space for the selected retail data")
	if DirAccess.make_dir_absolute(incoming) != OK: return _error("Cannot start the data import")
	var problem := ""
	for row: Array in admitted["files"]:
		problem = _copy(_source_path(source, row[0]), incoming.path_join(row[0]), row[1], row[2], cancelled)
		if not problem.is_empty(): break
	if problem.is_empty() and _cancelled(cancelled): problem = "Import cancelled"
	if problem.is_empty():
		var receipt := FileAccess.open(incoming.path_join(READY), FileAccess.WRITE)
		if receipt == null or not receipt.store_string(admitted["digest"]): problem = "Cannot write import receipt"
		if receipt != null:
			receipt.flush()
			receipt.close()
		if problem.is_empty() and FileAccess.get_file_as_string(incoming.path_join(READY)) != admitted["digest"]:
			problem = "Cannot verify import receipt"
	if problem.is_empty() and DirAccess.rename_absolute(incoming, published) != OK:
		problem = "Cannot publish the verified retail data"
	if not problem.is_empty():
		_clear(incoming)
		return _error(problem)
	return {"ok": true, "path": published}


static func _copy(source: String, target: String, size: int, expected: String, cancelled: Callable) -> String:
	if _cancelled(cancelled): return "Import cancelled"
	var read := FileAccess.open(source, FileAccess.READ)
	if read == null or read.get_length() != size:
		return "Missing, moved or changed retail file: " + target.get_file()
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir()) != OK:
		return "Cannot create app-private directory"
	var write := FileAccess.open(target, FileAccess.WRITE)
	if write == null: return "Cannot copy into app-private storage"
	var remaining := size
	while remaining > 0:
		if _cancelled(cancelled): return "Import cancelled"
		var length := mini(remaining, CHUNK)
		var bytes := read.get_buffer(length)
		if bytes.size() != length or not write.store_buffer(bytes): return "Retail file copy interrupted"
		remaining -= length
	write.flush()
	write.close()
	if FileAccess.get_sha256(target) != expected: return "Retail file failed its checksum: " + target.get_file()
	return ""


static func _source_path(source: String, relative: String) -> String:
	return source + "#" + relative if source.begins_with("content://") else source.path_join(relative)


static func _clear(path: String) -> bool:
	var dir := DirAccess.open(path)
	if dir == null: return false
	dir.include_hidden = true
	for name: String in dir.get_directories():
		if dir.is_link(name):
			if dir.remove(name) != OK: return false
		elif not _clear(path.path_join(name)):
			return false
	for name: String in dir.get_files():
		if dir.remove(name) != OK: return false
	return DirAccess.remove_absolute(path) == OK


static func _sha_text(text: String) -> bool:
	if text.length() != 64: return false
	for ch: String in text:
		if ch not in "0123456789abcdef": return false
	return true


static func _cancelled(check: Callable) -> bool:
	return check.is_valid() and bool(check.call())


static func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}
