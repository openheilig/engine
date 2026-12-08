extends CanvasLayer
## The one game-data setup screen. Desktop checks the chosen install in place
## and records it; Android copies the picked folder into app-private storage.

signal finished(path: String)
const Stage := preload("res://formats/retail_stage.gd")
const Progress := preload("res://formats/progress.gd")
## DocumentsContract.Document columns, read back by these indices.
const COLUMNS := ["document_id", "_display_name", "mime_type", "_size"]
const DIRECTORY_MIME := "vnd.android.document/directory"
var _android := OS.get_name() == "Android"
var _safe: Control
var _panel: PanelContainer
var _choose: Button
var _cancel: Button
var _status: Label
var _bar: ProgressBar
var _dialog: FileDialog
var _worker: Thread
var _progress: Progress
var _picking := false
var _busy := false
var _stop := false
var _lock := Mutex.new()


func _ready() -> void:
	layer = 245
	process_mode = Node.PROCESS_MODE_ALWAYS
	var overlay := ColorRect.new()
	overlay.color = Color("#11110f")
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_safe = Control.new()
	overlay.add_child(_safe)
	_safe.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var center := CenterContainer.new()
	if _android:
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		_safe.add_child(scroll)
		scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		center.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.add_child(center)
	else:
		_safe.add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	center.add_child(_panel)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#191916")
	style.border_color = Color("#a18a50")
	style.set_border_width_all(1)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]: style.set_content_margin(side, 18)
	_panel.add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	_panel.add_child(body)
	var title := Label.new()
	title.text = "OpenHeilig game data"
	title.add_theme_font_size_override("font_size", 24)
	if _android:
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(title)
	var instructions := Label.new()
	instructions.text = "Select your Sacred Gold folder for Linux or Windows. OpenHeilig copies and verifies its game data; existing saves stay unchanged." \
		if _android else "Select the folder where Sacred Gold is installed. OpenHeilig reads it there and remembers it; nothing is copied."
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(instructions)
	_bar = ProgressBar.new()
	_bar.show_percentage = true
	_bar.visible = false
	body.add_child(_bar)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.accessibility_live = AccessibilityServer.LIVE_POLITE
	body.add_child(_status)
	_choose = Button.new()
	_choose.text = "Choose game data folder"
	_choose.pressed.connect(_pick)
	body.add_child(_choose)
	_cancel = Button.new()
	_cancel.text = "Cancel"
	_cancel.pressed.connect(back)
	body.add_child(_cancel)
	get_viewport().size_changed.connect(_layout)
	_layout()
	_choose.grab_focus()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and is_node_ready(): _layout.call_deferred()


func _layout() -> void:
	var viewport := get_viewport()
	var visible_rect := viewport.get_visible_rect()
	var screen := viewport.get_screen_transform()
	if not visible_rect.has_area() or is_zero_approx(screen.determinant()): return
	var pixels := DisplayServer.get_display_safe_area() if _android else Rect2i()
	var safe := visible_rect.intersection(screen.affine_inverse() * Rect2(pixels)) if pixels.has_area() else visible_rect
	if not safe.has_area(): safe = visible_rect
	var density := maxf(1.0, DisplayServer.screen_get_dpi() / 160.0 / screen.y.length())
	_layout_safe(safe, density)


func _layout_safe(safe: Rect2, density: float) -> void:
	# Scale the whole prompt, not just the touch targets. Short windows scroll.
	var factor := minf(density, safe.size.x / 304.0) if _android else 1.0
	_safe.scale = Vector2.ONE * factor
	_safe.position = safe.position + Vector2(12, 12) * factor
	_safe.size = (safe.size / factor - Vector2(24, 24)).max(Vector2.ONE)
	_panel.custom_minimum_size.x = minf(440.0, _safe.size.x - 16.0 if _android else _safe.size.x)
	var target := maxf(48.0, 48.0 * density / factor)
	_choose.custom_minimum_size.y = target
	_cancel.custom_minimum_size.y = target


func _pick() -> void:
	if _picking or _busy: return
	var native := DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)
	var bridge := Engine.get_singleton("OpenHeiligUpdater") if _android else null
	if _android and not native and bridge == null:
		_status.text = "The Android folder picker is unavailable."
		return
	_picking = true
	_choose.disabled = true
	_status.text = ""
	if bridge != null:
		bridge.call("chooseRetailFolder")
		while is_inside_tree() and _picking:
			await get_tree().process_frame
			var result: String = bridge.call("retailFolderResult")
			if result == "error":
				_retry("Read access was not granted. Choose the game data folder again.")
				return
			if not result.is_empty():
				_picked(result != "cancel", PackedStringArray([result]), 0, true)
				return
		return
	if native and DisplayServer.file_dialog_show("Choose game data", "", "", false,
			DisplayServer.FILE_DIALOG_MODE_OPEN_DIR, PackedStringArray(), _picked) == OK:
		return
	if _android:
		_retry("Could not open the folder picker.")
		return
	if _dialog == null:
		_dialog = FileDialog.new()
		_dialog.title = "Choose game data"
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		_dialog.current_dir = OS.get_environment("HOME")
		_dialog.dir_selected.connect(func(path: String) -> void: _picked(true, PackedStringArray([path]), 0))
		_dialog.canceled.connect(_picked.bind(false, PackedStringArray(), 0))
		add_child(_dialog)
	_dialog.popup_centered_clamped(Vector2i(744, 520), 0.92)


func _picked(ok: bool, paths: PackedStringArray, _filter: int, native_grant := false) -> void:
	_picking = false
	if not ok:
		_retry("")
		return
	if not _android:
		_use_install(paths[0] if paths.size() == 1 else "")
		return
	if paths.size() != 1 or not paths[0].begins_with("content://") or paths[0].contains("#") \
			or (not native_grant and not _take_read_grant(paths[0])):
		_retry("Read access was not granted. Choose the game data folder again.")
		return
	_busy = true
	lock_stop(false)
	_progress = Progress.new()
	_progress.begin("scanning")
	_bar.visible = true
	_cancel.text = "Cancel import"
	var listing: Dictionary = await _list_tree(paths[0])
	if not is_inside_tree(): return
	if _is_stopped():
		_retry("Import cancelled. The previous game data is unchanged.")
		return
	if not listing["ok"]:
		_retry(listing["error"])
		return
	_worker = Thread.new()
	var error := _worker.start(_copy.bind(paths[0], ProjectSettings.globalize_path(Stage.APP_INSTALLS), listing))
	if error != OK:
		_worker = null
		_retry("Could not start the import.")
		return
	while _worker.is_alive():
		await get_tree().process_frame
		if not is_inside_tree(): return
		_show()
	var result: Dictionary = _worker.wait_to_finish()
	_worker = null
	if _is_stopped():
		_retry("Import cancelled. The previous game data is unchanged.")
		return
	if not result["ok"]:
		_retry(result["error"])
		return
	var problem := Stage.select_verified(result["path"])
	if not problem.is_empty():
		_retry(problem)
		return
	finished.emit(result["path"])


## Desktop: the folder must already be a runnable install; it is recorded in
## user://openheilig.cfg and read in place.
func _use_install(path: String) -> void:
	var profile := InstallProfile.probe(path)
	if not profile.ok():
		_retry(profile.error_text())
		return
	Sacred.save_install(path)
	finished.emit(path)


func _copy(uri: String, destination: String, listing: Dictionary) -> Dictionary:
	return Stage.import_tree(uri, destination, _is_stopped, _progress, listing["rows"], listing["documents"])


## SAF trees have no DirAccess: DocumentsContract lists one directory per frame
## on the main thread, through Stage.listed(), with no per-file findFile. Each
## kept file (and a top-level manifest) also records its plain document URI,
## which import_tree() opens instead of resolving "treeUri#path".
func _list_tree(uri: String) -> Dictionary:
	var runtime := Engine.get_singleton("AndroidRuntime")
	var java := Engine.get_singleton("JavaClassWrapper")
	var failed := {"ok": false, "error": "Cannot read the selected game data folder."}
	if runtime == null or java == null: return failed
	var context: Object = runtime.call("getApplicationContext")
	var contract: Object = java.call("wrap", "android.provider.DocumentsContract")
	var uri_class: Object = java.call("wrap", "android.net.Uri")
	if context == null or contract == null or uri_class == null: return failed
	var resolver: Object = context.call("getContentResolver")
	var tree: Object = uri_class.call("parse", uri)
	if resolver == null or tree == null: return failed
	var pending: Array[Array] = [["", contract.call("getTreeDocumentId", tree)]]
	var rows: Array = []
	var documents := {}
	while not pending.is_empty() and rows.size() <= Stage.MAX_FILES:
		if _is_stopped(): return {"ok": false, "error": "Import cancelled"}
		var folder: Array = pending.pop_back()
		var children: Object = contract.call("buildChildDocumentsUriUsingTree", tree, folder[1])
		# JavaClassWrapper passes no null String, so selection and order are empty.
		var cursor: Object = resolver.call("query", children, PackedStringArray(COLUMNS), "", PackedStringArray(), "") \
			if children != null else null
		if cursor == null: return failed
		while cursor.call("moveToNext"):
			var name: String = cursor.call("getString", 1)
			var path: String = name if String(folder[0]).is_empty() else String(folder[0]) + "/" + name
			var directory: bool = cursor.call("getString", 2) == DIRECTORY_MIME
			var manifest := path == Stage.MANIFEST and not directory
			if not manifest and not Stage.listed(path, directory): continue
			var id: String = cursor.call("getString", 0)
			if directory:
				pending.append([path, id])
				continue
			var file: Object = contract.call("buildDocumentUriUsingTree", tree, id)
			if file != null: documents[path] = file.call("toString")
			if not manifest:
				rows.append([path, int(cursor.call("getLong", 3))])
				_progress.advance(1, 0, path)
		cursor.call("close")
		_show()
		await get_tree().process_frame
		if not is_inside_tree(): return failed
	return {"ok": true, "rows": rows, "documents": documents}


## Progress line, e.g. "Copying 812.0 MiB of 1.79 GiB (412/934) — pak/texture.pak".
func _show() -> void:
	if _is_stopped(): return
	var state := _progress.snapshot()
	var done: int = state["bytes_done"]
	var total: int = state["bytes_total"]
	_bar.value = 100.0 * done / total if total > 0 else 0.0
	_bar.indeterminate = state["phase"] == "scanning"
	if state["phase"] == "scanning":
		_status.text = "Scanning game data… %d files" % state["files_done"]
		return
	_status.text = "%s %s of %s (%d/%d) — %s" % ["Copying" if state["phase"] == "copying" else "Verifying",
		String.humanize_size(done), String.humanize_size(total), state["files_done"], state["files_total"], state["path"]]


static func _take_read_grant(path: String) -> bool:
	var runtime := Engine.get_singleton("AndroidRuntime")
	var java := Engine.get_singleton("JavaClassWrapper")
	if runtime == null or java == null: return false
	var context: Object = runtime.call("getApplicationContext")
	var uri_class: Object = java.call("wrap", "android.net.Uri")
	if context == null or uri_class == null: return false
	var uri: Object = uri_class.call("parse", path)
	var resolver: Object = context.call("getContentResolver")
	if uri == null or resolver == null: return false
	# Intent.FLAG_GRANT_READ_URI_PERMISSION; never persist a write grant.
	resolver.call("takePersistableUriPermission", uri, 1)
	var grants: Object = resolver.call("getPersistedUriPermissions")
	if grants == null: return false
	for i in int(grants.call("size")):
		var grant: Object = grants.call("get", i)
		if grant == null or not grant.call("isReadPermission"): continue
		var stored: Object = grant.call("getUri")
		if stored != null and stored.call("equals", uri): return true
	return false


func _retry(message: String) -> void:
	_picking = false
	_busy = false
	_bar.visible = false
	_status.text = message
	_cancel.text = "Cancel"
	_cancel.disabled = false
	_choose.disabled = false
	_choose.grab_focus()


func back() -> void:
	if _picking: return
	if _busy:
		lock_stop(true)
		_cancel.disabled = true
		_status.text = "Cancelling import…"
		return
	finished.emit("")


func lock_stop(value: bool) -> void:
	_lock.lock()
	_stop = value
	_lock.unlock()


func _is_stopped() -> bool:
	_lock.lock()
	var value := _stop
	_lock.unlock()
	return value


func _exit_tree() -> void:
	if _worker == null: return
	lock_stop(true)
	_worker.wait_to_finish()
	_worker = null
