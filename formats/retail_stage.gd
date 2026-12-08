extends RefCounted
## A single import worker owns the app-private destination. A crash can leave
## only .incoming; complete digest-addressed roots are never modified here.

const Progress := preload("res://formats/progress.gd")

const MANIFEST := "openheilig-import.json"
const READY := ".openheilig-import"
const APP_INSTALLS := "user://retail-imports"
const SELECTION := "user://retail-import-selected"
const CHUNK := 1024 * 1024
const RESERVE := 512 * CHUNK
const MAX_BYTES := 8 * 1024 * CHUNK
const MAX_MANIFEST := 512 * 1024
const MAX_FILES := 4096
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
	var windows := profile.family == InstallProfile.Family.WINDOWS_GOLD and profile.executable_format == "pe"
	if not windows and profile.family != InstallProfile.Family.LGP_LINUX:
		return "Choose an installed Sacred Gold folder for Linux or Windows"
	for file: String in [
		"sacred.exe" if windows else "sacred",
		"world/floor.pak", "world/static.pak", "world/triggers.pak", "world/sectors.keyx",
		"pak/items.pak", "pak/models.pak", "pak/texture.pak", "pak/mixed.pak",
		"pak/motions.pak", "pak/weapon.pak", "pak/creature.pak", "bin/balance.bin",
		"bin/type_npc_seraphim/startcode.bin",
		"bin/type_npc_seraphim/funkcode.bin", "bin/type_npc_seraphim/vectoren.bin",
	]:
		var found := not InstallProfile.resolve_case(path, file).is_empty() if windows \
			else FileAccess.file_exists(path.path_join(file))
		if not found:
			return "The retail import is missing " + file
	var settings := SettingsCfg.load_startup("", path)
	if settings.resource_path(path).is_empty():
		return "The retail import is missing its localized scripts/<language>/global.res"
	if windows:
		if not settings.values.get("DETAILLEVEL", "").is_valid_int():
			return "Windows Gold import needs its original Settings.cfg (in the game folder or __support/app)"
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
			or not document.get("files") is Array or document["files"].size() > MAX_FILES:
		return _error("Invalid import manifest")
	return _admit(document["files"], free_bytes, true)


## One validator for manifest rows [path, size, sha256] and listed rows
## [path, size], whose digests are known only once the copy has streamed them.
static func _admit(rows: Array, free_bytes: int, hashed: bool) -> Dictionary:
	if rows.size() > MAX_FILES: return _error("The selected directory holds too many files to import")
	var total := 0
	var files: Array[Array] = []
	var names := {}
	var directories := {}
	for row: Variant in rows:
		if not row is Array or row.size() != (3 if hashed else 2) or not row[0] is String \
				or not (row[1] is int or row[1] is float) or not is_finite(float(row[1])) \
				or row[1] < 0 or row[1] > MAX_BYTES \
				or row[1] != int(row[1]) or (hashed and (not row[2] is String or not _sha_text(row[2]))):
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
		# A listed starter is a candidate the copy drops unless its digest is the stock one.
		if (parts.size() == 1 and parts[0].to_lower() not in ROOT_FILES) \
				or (parts.size() > 1 and parts[0].to_lower() not in DIRECTORIES \
				and path.to_lower() != InstallProfile.WINDOWS_SETTINGS \
				and not (BUNDLED_HERO_DIGESTS.has(path) and (not hashed or BUNDLED_HERO_DIGESTS[path] == row[2]))):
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
		files.append([path, int(row[1]), row[2]] if hashed else [path, int(row[1])])
	if not names.has("pak/tiles.pak") or not names.has("world/sectors.wldx") \
			or names.has("sacred") == names.has("sacred.exe"):
		return _error("The selected directory is not a complete retail import")
	if free_bytes < total + RESERVE: return _error("Not enough app-private space for the selected retail data")
	files.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var admitted := {"ok": true, "files": files, "bytes": total}
	if hashed: admitted["digest"] = JSON.stringify(files).sha256_text()
	return admitted


## Which entries of a folder without a manifest are offered to _admit(): its
## rules as a filter, because a real install also holds lib/, tools and player
## saves. Directories nest at most 11 deep, the deepest whose files it admits.
static func listed(path: String, directory: bool) -> bool:
	var parts := path.split("/")
	if parts[-1].begins_with(".") and path != PROFILE_METADATA: return false
	if parts[0].to_lower() == "__support":
		var key := path.to_lower()
		return key in ["__support", "__support/app"] if directory else key == InstallProfile.WINDOWS_SETTINGS
	if parts.size() == 1:
		if directory: return parts[0].to_lower() in DIRECTORIES or parts[0] == "save"
		return parts[0].to_lower() in ROOT_FILES
	if parts[0] == "save": return not directory and BUNDLED_HERO_DIGESTS.has(path)
	return not directory or parts.size() < 12


## source is a local folder or an Android tree URI. Its openheilig-import.json
## rows are copied as declared; without one, a local folder is listed here and
## an Android tree by the caller (listed_rows, filtered by listed()). Identical
## content publishes the same retail-<digest> root either way. progress is
## written from this thread; cancelled is polled per directory and per chunk.
## documents maps relative paths to plain document URIs the caller listed:
## Godot resolves every "treeUri#rel" by walking the tree one findFile per
## segment (seconds per small file), so those are opened directly instead and
## "treeUri#rel" stays the fallback for a path without one.
static func import_tree(source: String, destination: String, cancelled := Callable(),
		progress: Progress = null, listed_rows: Array = [], documents: Dictionary = {}) -> Dictionary:
	if progress == null: progress = Progress.new()
	if source.is_empty() or source.contains("#"):
		return _error("Select a retail directory")
	var document: Variant = null
	var rows := listed_rows
	# A listing that saw no manifest needs no tree lookup to confirm it.
	var manifest: FileAccess = null
	if documents.is_empty() or documents.has(MANIFEST):
		manifest = FileAccess.open(documents.get(MANIFEST, _source_path(source, MANIFEST)), FileAccess.READ)
	var hashed := manifest != null
	if hashed:
		var length := manifest.get_length()
		if length <= 0 or length > MAX_MANIFEST: return _error("Invalid import manifest size")
		var json := JSON.new()
		if json.parse(manifest.get_buffer(length).get_string_from_utf8()) != OK:
			return _error("The selected import manifest is not valid JSON")
		manifest.close()
		document = json.data
	elif rows.is_empty() and not source.begins_with("content://"):
		rows = []
		progress.begin("scanning")
		var scanned := _list_local(source, "", rows, progress, cancelled)
		if not scanned.is_empty(): return _error(scanned)
	if DirAccess.make_dir_recursive_absolute(destination) != OK:
		return _error("Cannot open app-private retail storage")
	var disk := DirAccess.open(destination)
	if disk == null or disk.is_link(".incoming"):
		return _error("App-private import staging is unavailable")
	var admitted := plan(document, MAX_BYTES + RESERVE) if hashed else _admit(rows, MAX_BYTES + RESERVE, false)
	if not admitted["ok"]: return admitted
	# Inspect/reuse an already-published root before charging for a second copy.
	if hashed:
		var existing := _published(disk, destination, admitted["digest"])
		if not existing.is_empty(): return existing
	var incoming := destination.path_join(".incoming")
	if DirAccess.dir_exists_absolute(incoming) and not _clear(incoming):
		return _error("Cannot clean the interrupted import")
	if disk.get_space_left() < int(admitted["bytes"]) + RESERVE:
		return _error("Not enough app-private space for the selected retail data")
	if DirAccess.make_dir_absolute(incoming) != OK: return _error("Cannot start the data import")
	var problem := ""
	var kept: Array[Array] = []
	var kept_bytes := 0
	progress.begin("copying", admitted["files"].size(), admitted["bytes"])
	for row: Array in admitted["files"]:
		progress.advance(0, 0, row[0])
		var target := incoming.path_join(row[0])
		var copied := _copy(documents.get(row[0], _source_path(source, row[0])), target, row[1], cancelled, progress)
		progress.advance(1, 0)
		if not copied["ok"]:
			problem = copied["error"]
			break
		var sha: String = copied["sha"]
		if hashed and sha != row[2]:
			problem = "Retail file failed its checksum: " + target.get_file()
			break
		if BUNDLED_HERO_DIGESTS.get(row[0], sha) != sha:
			# A player's own export under a stock starter's name is not game data.
			if DirAccess.remove_absolute(target) != OK:
				problem = "Cannot copy into app-private storage"
				break
			DirAccess.remove_absolute(target.get_base_dir())  # only succeeds once empty
			continue
		kept.append([row[0], row[1], sha])
		kept_bytes += row[1]
	if problem.is_empty() and _cancelled(cancelled): problem = "Import cancelled"
	if problem.is_empty():
		progress.begin("verifying", kept.size(), kept_bytes)
		for row: Array in kept:
			progress.advance(0, 0, row[0])
			problem = _verify(incoming.path_join(row[0]), row[1], row[2], cancelled, progress)
			progress.advance(1, 0)
			if not problem.is_empty(): break
	if problem.is_empty() and _cancelled(cancelled): problem = "Import cancelled"
	# Same rows, same formula as plan(): a manifest import and a listed one agree.
	var digest := JSON.stringify(kept).sha256_text()
	if problem.is_empty():
		var existing := _published(disk, destination, digest)
		if not existing.is_empty():
			_clear(incoming)
			return existing
		var receipt := FileAccess.open(incoming.path_join(READY), FileAccess.WRITE)
		if receipt == null or not receipt.store_string(digest): problem = "Cannot write import receipt"
		if receipt != null:
			receipt.flush()
			receipt.close()
		if problem.is_empty() and FileAccess.get_file_as_string(incoming.path_join(READY)) != digest:
			problem = "Cannot verify import receipt"
	var published := destination.path_join("retail-" + digest)
	if problem.is_empty() and DirAccess.rename_absolute(incoming, published) != OK:
		problem = "Cannot publish the verified retail data"
	if not problem.is_empty():
		_clear(incoming)
		return _error(problem)
	return {"ok": true, "path": published}


## The digest's already-published root: reused when its receipt is complete.
static func _published(disk: DirAccess, destination: String, digest: String) -> Dictionary:
	var name := "retail-" + digest
	if disk.is_link(name): return _error("Linked retail import destination refused")
	var published := destination.path_join(name)
	if not DirAccess.dir_exists_absolute(published): return {}
	if FileAccess.get_file_as_string(published.path_join(READY)) == digest:
		return {"ok": true, "path": published}
	return _error("An incomplete retail destination already exists; left untouched")


## Appends listed() rows [path, size] of a local folder; returns a refusal or "".
static func _list_local(root: String, relative: String, rows: Array, progress: Progress, cancelled: Callable) -> String:
	if _cancelled(cancelled): return "Import cancelled"
	var dir := DirAccess.open(root.path_join(relative))
	if dir == null: return "Cannot read the selected directory or its " + MANIFEST
	dir.include_hidden = true
	for name: String in dir.get_files():
		var path := relative.path_join(name)
		if listed(path, false):
			rows.append([path, FileAccess.get_size(root.path_join(path))])
			progress.advance(1, 0, path)
	for name: String in dir.get_directories():
		var path := relative.path_join(name)
		if rows.size() > MAX_FILES or not listed(path, true): continue
		var problem := _list_local(root, path, rows, progress, cancelled)
		if not problem.is_empty(): return problem
	return ""


## Streams one file into app-private storage, hashing as it goes: {ok, sha}.
static func _copy(source: String, target: String, size: int, cancelled: Callable, progress: Progress) -> Dictionary:
	if _cancelled(cancelled): return _error("Import cancelled")
	var read := FileAccess.open(source, FileAccess.READ)
	if read == null or read.get_length() != size:
		return _error("Missing, moved or changed retail file: " + target.get_file())
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir()) != OK:
		return _error("Cannot create app-private directory")
	var write := FileAccess.open(target, FileAccess.WRITE)
	if write == null: return _error("Cannot copy into app-private storage")
	var sha := _stream(read, write, size, cancelled, progress)
	write.flush()
	write.close()
	if not sha.is_empty(): return {"ok": true, "sha": sha}
	return _error("Import cancelled" if _cancelled(cancelled) else "Retail file copy interrupted")


## Rereads a written file in chunks (so cancel and progress keep working);
## its size and SHA-256 must equal the digest streamed while copying.
static func _verify(target: String, size: int, sha: String, cancelled: Callable, progress: Progress) -> String:
	var read := FileAccess.open(target, FileAccess.READ)
	var actual := _stream(read, null, size, cancelled, progress) if read != null and read.get_length() == size else ""
	if actual == sha: return ""
	return "Import cancelled" if _cancelled(cancelled) else "Retail file failed its checksum: " + target.get_file()


## SHA-256 of size bytes read in chunks, copied into write when given;
## "" when cancelled or short.
static func _stream(read: FileAccess, write: FileAccess, size: int, cancelled: Callable, progress: Progress) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	var remaining := size
	while remaining > 0:
		if _cancelled(cancelled): return ""
		var length := mini(remaining, CHUNK)
		var bytes := read.get_buffer(length)
		if bytes.size() != length or (write != null and not write.store_buffer(bytes)): return ""
		context.update(bytes)
		remaining -= length
		progress.advance(0, length)
	return context.finish().hex_encode()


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
