extends CanvasLayer

signal finished(path: String)
const Stage := preload("res://formats/retail_stage.gd")
var _safe: Control
var _panel: PanelContainer
var _choose: Button
var _cancel: Button
var _status: Label
var _worker: Thread
var _picking := false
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
	body.add_child(title)
	var instructions := Label.new()
	instructions.text = "Select the prepared Linux Gold folder. It must include openheilig-import.json. Existing saves stay unchanged."
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(instructions)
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
	var pixels := DisplayServer.get_display_safe_area() if OS.get_name() == "Android" else Rect2i()
	var safe := visible_rect.intersection(screen.affine_inverse() * Rect2(pixels)) if pixels.has_area() else visible_rect
	if not safe.has_area(): safe = visible_rect
	_safe.position = safe.position + Vector2(12, 12)
	_safe.size = (safe.size - Vector2(24, 24)).max(Vector2(1, 1))
	_panel.custom_minimum_size.x = minf(440.0, _safe.size.x)
	var dpi := DisplayServer.screen_get_dpi()
	var target := maxf(48.0, (float(dpi) / 160.0) * 48.0 / screen.y.length())
	_choose.custom_minimum_size.y = target
	_cancel.custom_minimum_size.y = target


func _pick() -> void:
	if _picking or _worker != null: return
	if OS.get_name() != "Android" or not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		_status.text = "The Android folder picker is unavailable."
		return
	_picking = true
	_choose.disabled = true
	_status.text = ""
	var error := DisplayServer.file_dialog_show("Choose game data", "", "", false,
		DisplayServer.FILE_DIALOG_MODE_OPEN_DIR, PackedStringArray(), _picked)
	if error != OK: _retry("Could not open the folder picker.")


func _picked(ok: bool, paths: PackedStringArray, _filter: int) -> void:
	_picking = false
	if not ok:
		_retry("")
		return
	if paths.size() != 1 or not paths[0].begins_with("content://") or paths[0].contains("#") \
			or not _take_read_grant(paths[0]):
		_retry("Read access was not granted. Choose the game data folder again.")
		return
	_worker = Thread.new()
	lock_stop(false)
	_status.text = "Copying and verifying game data…"
	_cancel.text = "Cancel import"
	var error := _worker.start(_copy.bind(paths[0], ProjectSettings.globalize_path(Stage.APP_INSTALLS)))
	if error != OK:
		_worker = null
		_retry("Could not start the import.")
		return
	while _worker.is_alive():
		await get_tree().process_frame
		if not is_inside_tree(): return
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


func _copy(uri: String, destination: String) -> Dictionary:
	return Stage.import_tree(uri, destination, _is_stopped)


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
	_status.text = message
	_cancel.text = "Cancel"
	_cancel.disabled = false
	_choose.disabled = false
	_choose.grab_focus()


func back() -> void:
	if _picking: return
	if _worker != null:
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
