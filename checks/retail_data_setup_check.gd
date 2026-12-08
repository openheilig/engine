extends "res://checks/check.gd"
## Game-data setup without openheilig-import.json, and the progress it shows:
## (a) a plain folder publishes the retail-<digest> root its generated manifest
##     names, with rising progress per phase, cancel in every phase and the
##     existing refusals; the real install lists and admits;
## (b) the desktop setup screen records a real install and refuses a non-install;
## (c) profile hashing progress reaches 100 % on a fresh cache.
##   ./run.sh --checks --install=<install> --output-root=<root> --only=retail_data_setup_check
const Stage := preload("res://formats/retail_stage.gd")
const Progress := preload("res://formats/progress.gd")
const Profile := preload("res://formats/mod_manifest.gd")
const Setup := preload("res://view/retail_data_setup.gd")
const StageCheck := preload("res://checks/android_retail_stage_check.gd")
const PHASES := ["scanning", "copying", "verifying"]


func _init() -> void:
	super()
	if not expect(StageCheck._isolate_user_data(), "setup check requires a fresh private XDG_DATA_HOME"):
		finish()
		return
	var install := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--install="):
			install = arg.trim_prefix("--install=").simplify_path()
	var scratch := ProjectSettings.globalize_path("user://retail-setup-check")
	_check_listed_import(scratch, install)
	_check_profile_progress(scratch.path_join("profile"))
	# The screen builds itself in _ready, which needs the running tree.
	allow_frames(10000)
	_check_desktop_screen.call_deferred(scratch, install)


func _check_listed_import(scratch: String, install: String) -> void:
	var source := scratch.path_join("source")
	var destination := scratch.path_join("installs")
	var big := PackedByteArray()
	big.resize(3 * Stage.CHUNK + 17)
	big.fill(7)
	var data := {
		"sacred": "engine".to_utf8_buffer(), "pak/tiles.pak": "terrain".to_utf8_buffer(),
		"pak/texture.pak": big, "world/sectors.wldx": "world".to_utf8_buffer(),
		"bin/questpoolcode.bin": PackedByteArray(), Stage.PROFILE_METADATA: "fixture".to_utf8_buffer(),
		"save/hero07.pax": FileAccess.get_file_as_bytes(install.path_join("save/hero07.pax")),
	}
	var rows: Array = []
	var bytes := 0
	for path: String in data:
		_write(source.path_join(path), data[path])
		rows.append([path, data[path].size(), FileAccess.get_sha256(source.path_join(path))])
		bytes += data[path].size()
	# A real install also holds these; none of them is game data.
	var foreign := "not the stock starter".to_utf8_buffer()
	for path: String in ["lib/libSDL.so", "save/player.pax", "save/hero06.pax", "readme.txt", ".lgp/state", "pak/.hidden", "play.sh"]:
		_write(source.path_join(path), foreign)
	var progress := Progress.new()
	var samples: Array[Dictionary] = []
	var sample := func() -> bool:
		samples.append(progress.snapshot())
		return false
	var imported: Dictionary = Stage.import_tree(source, destination, sample, progress)
	var digest: String = Stage.plan({"schema": 1, "files": rows}, 2_000_000_000).get("digest", "")
	if not expect(imported["ok"] and imported["path"] == destination.path_join("retail-" + digest),
			"a folder without a manifest publishes the root its generated manifest names: %s" % imported): return
	var published: String = imported["path"]
	expect(FileAccess.get_sha256(published.path_join("save/hero07.pax")) == Stage.BUNDLED_HERO_DIGESTS["save/hero07.pax"] \
		and FileAccess.get_file_as_string(published.path_join(Stage.PROFILE_METADATA)) == "fixture" \
		and not FileAccess.file_exists(published.path_join("save/hero06.pax")) \
		and not FileAccess.file_exists(published.path_join("save/player.pax")) \
		and not DirAccess.dir_exists_absolute(published.path_join("lib")) \
		and not DirAccess.dir_exists_absolute(published.path_join(".lgp")),
		"the stock starter and fingerprint input copy; a changed starter, saves, lib/ and dot paths do not")
	_check_samples(samples, progress.snapshot(), rows.size(), bytes, foreign.size())
	_write(source.path_join(Stage.MANIFEST), JSON.stringify({"schema": 1, "files": rows}).to_utf8_buffer())
	var manifested: Dictionary = Stage.import_tree(source, destination)
	expect(manifested["ok"] and manifested["path"] == published, "the same tree with a manifest reuses that root")
	DirAccess.remove_absolute(source.path_join(Stage.MANIFEST))

	_write(source.path_join("pak/tiles.pak"), "revised terrain".to_utf8_buffer())
	for phase: String in PHASES:
		var watched := Progress.new()
		var stop := func() -> bool:
			var state := watched.snapshot()
			return state["phase"] == phase and (phase == "scanning" or int(state["bytes_done"]) > 0)
		var cancelled: Dictionary = Stage.import_tree(source, destination, stop, watched)
		expect(not cancelled["ok"] and cancelled["error"] == "Import cancelled" \
			and not DirAccess.dir_exists_absolute(destination.path_join(".incoming")) \
			and Array(DirAccess.get_directories_at(destination)) == [published.get_file()] \
			and FileAccess.get_file_as_string(published.path_join("pak/tiles.pak")) == "terrain",
			"cancel while %s leaves the previous data and no new root" % phase)
	var retried: Dictionary = Stage.import_tree(source, destination)
	expect(retried["ok"] and retried["path"] != published \
		and FileAccess.get_file_as_string(retried["path"].path_join("pak/tiles.pak")) == "revised terrain" \
		and FileAccess.get_file_as_string(published.path_join("pak/tiles.pak")) == "terrain",
		"a retry after cancelling publishes beside the previous root")
	# Android passes each listed file's document URI; copies must open those,
	# never resolve source#path. Here the source copy of every file is gone.
	var listing: Array = []
	expect(Stage._list_local(source, "", listing, Progress.new(), Callable()).is_empty(), "the source lists")
	var mirror := scratch.path_join("documents")
	var documents := {}
	for row: Array in listing:
		var moved := mirror.path_join(str(documents.size()))
		_write(moved, FileAccess.get_file_as_bytes(source.path_join(row[0])))
		documents[row[0]] = moved
	DirAccess.rename_absolute(source, source + "-moved")
	var direct: Dictionary = Stage.import_tree(source, destination, Callable(), null, listing, documents)
	expect(direct["ok"] and direct["path"] == retried["path"],
		"listed document URIs are copied directly and name the same root: %s" % direct)
	_write(mirror.path_join("manifest"), JSON.stringify({"schema": 1, "files": rows}).to_utf8_buffer())
	var by_manifest: Dictionary = Stage.import_tree(source, destination, Callable(), null, listing, {Stage.MANIFEST: mirror.path_join("manifest")})
	expect(by_manifest["ok"] and by_manifest["path"] == published, "a listed manifest document is read directly")
	DirAccess.rename_absolute(source + "-moved", source)

	var incomplete := scratch.path_join("no-engine")
	for path: String in ["pak/tiles.pak", "world/sectors.wldx"]:
		_write(incomplete.path_join(path), data[path])
	var refused: Dictionary = Stage.import_tree(incomplete, destination)
	expect(not refused["ok"] and refused["error"] == "The selected directory is not a complete retail import",
		"a folder without sacred keeps the existing refusal: %s" % refused)
	var missing: Dictionary = Stage.import_tree(scratch.path_join("absent"), destination)
	expect(not missing["ok"] and missing["error"] == "Cannot read the selected directory or its " + Stage.MANIFEST,
		"an unreadable folder keeps the existing refusal: %s" % missing)

	var real: Array = []
	expect(Stage._list_local(install, "", real, Progress.new(), Callable()).is_empty(), "the real install lists")
	var real_paths := real.map(func(row: Array) -> String: return row[0])
	var admitted: Dictionary = Stage._admit(real, 1 << 40, false)
	expect(admitted["ok"] and "sacred" in real_paths and Stage.PROFILE_METADATA in real_paths \
		and "save/hero06.pax" in real_paths and "save/hero07.pax" in real_paths \
		and real_paths.all(func(path: String) -> bool: return not path.begins_with("lib/") and not path.begins_with("save/game")),
		"the real install admits without a manifest: %d files, %s" % [real.size(), admitted.get("error", "ok")])


## Samples come from the cancel callable, which every directory and chunk polls.
func _check_samples(samples: Array[Dictionary], final: Dictionary, files: int, bytes: int, candidate: int) -> void:
	var rank := -1
	var previous := {}
	var copied := {}
	for state: Dictionary in samples:
		var order := PHASES.find(state["phase"])
		if not expect(order >= rank, "phases only move forward: %s" % state): return
		if order == rank and not expect(int(state["bytes_done"]) >= int(previous["bytes_done"]),
				"bytes only rise within %s" % state["phase"]): return
		rank = order
		previous = state
		if state["phase"] == "copying": copied = state
	expect(samples.size() > 8 and samples[0]["phase"] == "scanning", "scanning is observed before copying")
	expect(copied.get("files_total") == files + 1 and copied.get("bytes_total") == bytes + candidate \
		and copied.get("bytes_done") == copied.get("bytes_total"),
		"copying reaches every listed byte, starter candidate included: %s" % copied)
	expect(final["phase"] == "verifying" and final["files_done"] == files and final["files_total"] == files \
		and final["bytes_done"] == bytes and final["bytes_total"] == bytes,
		"verifying reaches every kept byte: %s" % final)


func _check_desktop_screen(scratch: String, install: String) -> void:
	var screen: Setup = Setup.new()
	root.add_child(screen)
	var emitted: Array[String] = []
	screen.finished.connect(func(path: String) -> void: emitted.append(path))
	var stranger := scratch.path_join("not-an-install")
	_write(stranger.path_join("readme.txt"), "x".to_utf8_buffer())
	screen._picked(true, PackedStringArray([stranger]), 0)
	expect(emitted.is_empty() and screen._status.text == InstallProfile.probe(stranger).error_text() \
		and not screen._status.text.is_empty() and not FileAccess.file_exists(Sacred.CFG),
		"a non-install folder shows the profile refusal and records nothing: %s" % screen._status.text)
	# Headless has no native picker, so the desktop branch falls back to FileDialog.
	screen._pick()
	var dialog := screen._dialog
	if expect(dialog != null and dialog.visible and dialog.file_mode == FileDialog.FILE_MODE_OPEN_DIR \
			and dialog.access == FileDialog.ACCESS_FILESYSTEM and screen._choose.disabled,
			"without a native picker the desktop screen opens a directory FileDialog"):
		dialog.canceled.emit()
		expect(emitted.is_empty() and not screen._choose.disabled, "cancelling the picker re-enables Choose")
		screen._pick()
		dialog.dir_selected.emit(install)
	var cfg := ConfigFile.new()
	expect(emitted.size() == 1 and emitted[0] == install and cfg.load(Sacred.CFG) == OK \
		and cfg.get_value("game", "install_path", "") == install,
		"the real install is recorded in user://openheilig.cfg and finishes the screen")
	var windows := scratch.path_join("windows-retail")
	_write(windows.path_join("Sacred.exe"), "MZ".to_utf8_buffer())
	_write(windows.path_join("PAK/tiles.pak"), "tiles".to_utf8_buffer())
	_write(windows.path_join("World/sectors.wldx"), "world".to_utf8_buffer())
	screen._picked(true, PackedStringArray([windows]), 0)
	expect(emitted.size() == 2 and emitted.back() == windows and cfg.load(Sacred.CFG) == OK \
		and cfg.get_value("game", "install_path", "") == windows,
		"the desktop picker accepts and remembers a mixed-case Windows Gold folder")
	screen.queue_free()
	var mobile := Setup.new()
	mobile._android = true
	root.add_child(mobile)
	if expect(mobile.has_method("_layout_safe"), "Android setup lays out the full panel in density-scaled safe space"):
		for bounds: Rect2 in [Rect2(141, 0, 2631, 1272), Rect2(0, 0, 850, 460)]:
			mobile.call("_layout_safe", bounds, 3.5)
			mobile._status.text = "Verifying 1.24 GiB of 2.61 GiB — scripts/us/global.res"
			mobile._bar.show()
			await process_frame
			await process_frame
			var panel := mobile._panel.get_global_rect()
			var button := mobile._choose.get_global_rect()
			expect(panel.position.x >= bounds.position.x - 0.01 and panel.end.x <= bounds.end.x + 0.01 \
				and button.size.y >= 48.0 * 3.5 - 0.01 and mobile._panel.get_global_transform().x.length() > 2.0,
				"Android panel fits and keeps 48 dp targets: safe=%s panel=%s button=%s" % [bounds, panel, button])
	mobile.queue_free()
	finish()


func _check_profile_progress(scratch: String) -> void:
	var sizes := {"sacred": 64, "pak/large.pak": Profile.CACHE_MIN_BYTES + 3, "pak/small.pak": 1000, "bin/a.bin": 0}
	var total := 0
	for path: String in sizes:
		var bytes := PackedByteArray()
		bytes.resize(sizes[path])
		bytes.fill(path.length())
		_write(scratch.path_join(path), bytes)
		total += sizes[path]
	OS.set_environment(Profile.CACHE_ENV, scratch + "-cache.json")
	OS.unset_environment(Profile.REFRESH_ENV)
	var fresh_progress := Progress.new()
	var fresh := Profile.new(scratch, [], fresh_progress)
	var state := fresh_progress.snapshot()
	expect(fresh.ok() and state["bytes_total"] == total and state["bytes_done"] == total,
		"profile progress reaches 100 %% on a fresh cache: %s" % state)
	var warm_progress := Progress.new()
	var warm := Profile.new(scratch, [], warm_progress)
	state = warm_progress.snapshot()
	var small := total - int(sizes["pak/large.pak"])
	expect(warm.identity() == fresh.identity() and state["bytes_total"] == small and state["bytes_done"] == small,
		"a memoised file is not counted again: %s" % state)
	expect(Profile.new(scratch).identity() == fresh.identity(), "progress does not change the identity")


func _write(path: String, bytes: PackedByteArray) -> void:
	assert(DirAccess.make_dir_recursive_absolute(path.get_base_dir()) == OK)
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert(file != null and file.store_buffer(bytes))
	file.close()
