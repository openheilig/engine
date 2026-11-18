class_name PersistencePanel
extends CanvasLayer
## A command-only save menu. The owner supplies slots and session capabilities,
## suspends gameplay input, and acknowledges requests with close/error/success.
## At boot it hosts the retail main menu's sub-windows (campaign, load,
## options); leaving one closes the panel and emits menu_returned.

signal save_requested(path: String)
signal load_requested(path: String)
signal continue_requested
signal new_game_requested
signal main_menu_requested
signal menu_returned
signal settings_applied(values: Dictionary)

const SAVE_DIRECTORY := "user://saves/"
const SettingsPanel := preload("res://view/settings_panel.gd")
const CampaignPanel := preload("res://view/campaign_panel.gd")
var install_path: String = ""
var start_selection: Dictionary = {}
var _campaign_setup: VBoxContainer
var _main_menu_button: Button
var _leave_confirmation: ConfirmationDialog
var _chrome: RetailChrome

var _settings: VBoxContainer
var _menu_body: VBoxContainer
var _slot_body: VBoxContainer
var _page: String = "home"
var _browse_button: Button
var _save_page_button: Button
var _back_button: Button
var _settings_button: Button

var _mode: String = "pause"
var _from_menu := false
var _slots: Array[Dictionary] = []
var _can_save: bool = false
var _can_continue: bool = false
var _busy: bool = false
var _overwrite_path: String = ""
var _root: Control
var _panel: PanelContainer
var _title: Label
var _empty: Label
var _slot_list: ItemList
var _selected_path: Label
var _new_slot_row: HBoxContainer
var _new_name: LineEdit
var _create_button: Button
var _save_button: Button
var _load_button: Button
var _continue_button: Button
var _confirmation: VBoxContainer
var _confirmation_text: Label
var _overwrite_button: Button
var _cancel_overwrite_button: Button
var _status: Label


func _init() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = ColorRect.new()
	(_root as ColorRect).color = Color(0.0, 0.0, 0.0, 0.8)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	var outer := MarginContainer.new()
	_root.add_child(outer)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		outer.add_theme_constant_override("margin_" + side, 24)
	var center := CenterContainer.new()
	outer.add_child(center)
	_panel = PanelContainer.new()
	center.add_child(_panel)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#191916")
	style.border_color = Color("#a18a50")
	style.set_border_width_all(1)
	_panel.add_theme_stylebox_override("panel", style)
	var padding := MarginContainer.new()
	_panel.add_child(padding)
	for side in ["left", "top", "right", "bottom"]:
		padding.add_theme_constant_override("margin_" + side, 16)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	padding.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(pages)
	pages.add_child(body)
	_menu_body = body
	_settings = SettingsPanel.new()
	pages.add_child(_settings)
	_settings.closed.connect(_close_settings)
	_settings.applied.connect(func(values: Dictionary) -> void: settings_applied.emit(values))
	_campaign_setup = CampaignPanel.new()
	pages.add_child(_campaign_setup)
	_campaign_setup.cancelled.connect(_close_campaign)
	_campaign_setup.selected.connect(func(selection: Dictionary) -> void:
		start_selection = selection
		_begin_request("Starting campaign…")
		new_game_requested.emit())
	_title = _add_label(body, "")
	_title.add_theme_font_size_override("font_size", 24)
	_slot_body = VBoxContainer.new()
	_slot_body.add_theme_constant_override("separation", 10)
	body.add_child(_slot_body)
	body = _slot_body
	_add_label(body, "Choose a saved game, or create a new save. Saves are stored in user://saves/.")
	_empty = _add_label(body, "No saved games found. Start a new game, or save the current game to a new slot.")
	_slot_list = ItemList.new()
	_slot_list.custom_minimum_size.y = 150
	_slot_list.select_mode = ItemList.SELECT_SINGLE
	_slot_list.item_selected.connect(_on_slot_selected)
	body.add_child(_slot_list)
	_selected_path = _add_label(body, "")
	_new_slot_row = HBoxContainer.new()
	body.add_child(_new_slot_row)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "New save name"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_name.text_submitted.connect(_on_name_submitted)
	_new_slot_row.add_child(_new_name)
	_create_button = _add_button(_new_slot_row, "Create save", _request_new_save)
	var actions := HBoxContainer.new()
	body.add_child(actions)
	_save_button = _add_button(actions, "Save selected", _request_selected_save)
	_load_button = _add_button(actions, "Load selected", _request_load)
	_confirmation = VBoxContainer.new()
	body.add_child(_confirmation)
	_confirmation_text = _add_label(_confirmation, "")
	var confirm_actions := HBoxContainer.new()
	_confirmation.add_child(confirm_actions)
	_overwrite_button = _add_button(confirm_actions, "Overwrite this save", _confirm_overwrite)
	_cancel_overwrite_button = _add_button(confirm_actions, "Cancel overwrite", _cancel_overwrite)
	body = _menu_body
	_status = _add_label(body, "")
	var navigation := VBoxContainer.new()
	body.add_child(navigation)
	_continue_button = _add_button(navigation, "Resume game", _request_continue)
	_browse_button = _add_button(navigation, "Load game", _browse_saves)
	_save_page_button = _add_button(navigation, "Save game", _browse_save)
	_settings_button = _add_button(navigation, "Settings", _open_settings)
	_back_button = _add_button(navigation, "Back", _go_home)
	_main_menu_button = _add_button(navigation, "Return to main menu", _request_main_menu)
	_leave_confirmation = ConfirmationDialog.new()
	_leave_confirmation.title = "Return to main menu?"
	_leave_confirmation.dialog_text = "Unsaved progress will be lost. Save your game before leaving."
	_leave_confirmation.ok_button_text = "Return to main menu"
	_leave_confirmation.confirmed.connect(func() -> void: main_menu_requested.emit())
	add_child(_leave_confirmation)
	_add_label(body, "Tab / Shift+Tab: focus. Arrow keys: choose a slot. Enter / Space: activate. Escape: cancel overwrite or continue.")
	visible = false
	_sync_controls()


func _ready() -> void:
	get_viewport().size_changed.connect(_resize_menu)
	_resize_menu()


func _resize_menu() -> void:
	if not is_inside_tree():
		return
	var window := get_viewport().get_visible_rect().size
	var factor := minf(window.x / 1024.0, window.y / 768.0) * get_window().content_scale_factor
	if factor <= 0.0:
		return
	# Magnification grows controls; the existing outer scroll keeps small windows usable.
	transform = Transform2D.IDENTITY.scaled(Vector2.ONE * factor)
	_root.size = window / factor
	var height := 660.0 if _campaign_setup.visible else (620.0 if _settings.visible else (640.0 if _page == "saves" else 440.0))
	_panel.custom_minimum_size = Vector2(minf(600.0, _root.size.x - 48.0),
		minf(height, _root.size.y - 48.0))



## Retail's own pause-menu surface: the owned AntiquaSSK face, retail backdrop
## colour and button art on the pause/save/load menus. The Settings and campaign
## pages keep their built appearance -- the retail theme is applied only to the
## menu bodies, never to _settings/_campaign_setup.
func configure(install: String, pak) -> void:
	_chrome = RetailChrome.new(install, pak)
	if not _chrome.ok:
		return
	(_root as ColorRect).color = RetailChrome.BACKDROP
	if _chrome.theme != null:
		_menu_body.theme = _chrome.theme
		_slot_body.theme = _chrome.theme
	for b in [_continue_button, _browse_button, _save_page_button,
			_settings_button, _back_button, _main_menu_button,
			_save_button, _load_button, _create_button, _overwrite_button,
			_cancel_overwrite_button]:
		_chrome.style_button(b)

func open(mode: String, slots: Array[Dictionary], can_save: bool, can_continue: bool) -> void:
	_mode = mode
	_from_menu = false
	_page = "saves" if mode in ["save", "load"] else "home"
	_settings.visible = false
	_campaign_setup.visible = false
	_menu_body.visible = true
	_slots = slots.duplicate(true)
	_can_save = can_save
	_can_continue = can_continue
	_busy = false
	_overwrite_path = ""
	_status.text = ""
	_slot_list.clear()
	for slot in _slots:
		var label := String(slot.get("label", String(slot.get("path", "")).get_file()))
		var modified := int(slot.get("modified", 0))
		if modified > 0:
			label += " — %s UTC" % Time.get_datetime_string_from_unix_time(modified, true)
		_slot_list.add_item(label)
		_slot_list.set_item_tooltip(_slot_list.item_count - 1, String(slot.get("path", "")))
	if not _slots.is_empty():
		_slot_list.select(0)
	_new_name.text = _suggest_name()
	visible = true
	_sync_controls()
	if not _valid_mode():
		show_error("Unknown persistence menu mode: %s" % mode)
	_focus_default.call_deferred()


## One of the retail main menu's sub-windows: "load", "settings" or
## "campaign" (preselecting `campaign`). Leaving it emits menu_returned.
func open_from_menu(page: String, slots: Array[Dictionary], campaign: String = "") -> void:
	open("load", slots, false, false)
	_from_menu = true
	if page == "settings":
		_open_settings()
	elif page == "campaign":
		_menu_body.visible = false
		_campaign_setup.open(install_path, campaign)
		_resize_menu()


func _return_to_menu() -> void:
	close()
	menu_returned.emit()


## Only the owner closes the menu, after applying the requested operation.
func close() -> void:
	visible = false
	_busy = false
	_overwrite_path = ""
	var focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus != null and _root.is_ancestor_of(focus):
		focus.release_focus()


func show_error(message: String) -> void:
	_busy = false
	_overwrite_path = ""
	if _campaign_setup.visible:
		_campaign_setup._status.text = message
		return
	_status.text = "Refused: " + message
	_status.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	_sync_controls()
	_focus_default.call_deferred()


## Explicit acknowledgement, e.g. if the owner keeps the save menu open.
func show_success(message: String) -> void:
	_busy = false
	_overwrite_path = ""
	_status.text = message
	_status.add_theme_color_override("font_color", Color(0.65, 1.0, 0.65))
	_sync_controls()
	_focus_default.call_deferred()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		if _leave_confirmation.visible:
			get_viewport().set_input_as_handled()
			_leave_confirmation.hide()
			return
		get_viewport().set_input_as_handled()
		if _busy:
			return
		if _campaign_setup.visible:
			_close_campaign()
			return
		if _settings.visible:
			_close_settings()
			return
		if _page == "saves" and _overwrite_path.is_empty():
			_go_home()
			return
		if not _overwrite_path.is_empty():
			_cancel_overwrite()
		elif _can_continue:
			_request_continue()


func _unhandled_input(_event: InputEvent) -> void:
	if visible:
		get_viewport().set_input_as_handled()


func _valid_mode() -> bool:
	return _mode in ["pause", "load", "save"]


func _sync_controls() -> void:
	var locked := _busy or not _overwrite_path.is_empty() or not _valid_mode()
	var save_mode := _mode in ["pause", "save"]
	var load_mode := _mode in ["pause", "load"]
	_title.text = "Paused"
	if _page == "saves":
		_title.text = "Save game" if _mode == "save" else "Load game"
	_slot_body.visible = _page == "saves"
	_browse_button.visible = _page == "home"
	_browse_button.disabled = locked or _slots.is_empty()
	_save_page_button.visible = _page == "home" and _can_save
	_save_page_button.disabled = locked
	_settings_button.visible = _page == "home"
	_settings_button.disabled = locked
	_back_button.visible = _page == "saves"
	_back_button.disabled = locked
	_empty.visible = _slots.is_empty()
	_slot_list.visible = not _slots.is_empty()
	_slot_list.mouse_filter = Control.MOUSE_FILTER_IGNORE if locked else Control.MOUSE_FILTER_STOP
	_slot_list.focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL
	_selected_path.text = _selected_slot_path()
	_new_slot_row.visible = save_mode
	_new_name.editable = not locked and _can_save
	_new_name.focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL
	_create_button.disabled = locked or not _can_save
	_save_button.visible = save_mode
	_save_button.disabled = locked or not _can_save or _selected_slot_path().is_empty()
	_load_button.visible = load_mode
	_load_button.disabled = locked or _selected_slot_path().is_empty()
	_continue_button.visible = _can_continue
	_main_menu_button.visible = _can_continue and _page == "home"
	_main_menu_button.disabled = locked
	_continue_button.disabled = locked
	_confirmation.visible = not _overwrite_path.is_empty()
	_overwrite_button.disabled = _busy
	_cancel_overwrite_button.disabled = _busy
	_resize_menu()


func _browse_saves() -> void:
	_page = "saves"
	_mode = "load"
	_sync_controls()
	_focus_default()


func _browse_save() -> void:
	_page = "saves"
	_mode = "save"
	_sync_controls()
	_new_name.grab_focus()


func _go_home() -> void:
	if _from_menu:
		_return_to_menu()
		return
	_page = "home"
	_mode = "pause"
	_sync_controls()
	_focus_default()


func _open_settings() -> void:
	_menu_body.visible = false
	_settings.open()
	_resize_menu()


func _close_settings() -> void:
	if _from_menu:
		_return_to_menu()
		return
	_settings.visible = false
	_menu_body.visible = true
	_settings_button.grab_focus()
	_resize_menu()


func _close_campaign() -> void:
	_return_to_menu()


func _request_main_menu() -> void:
	_leave_confirmation.popup_centered()


func _selected_slot_path() -> String:
	var selected := _slot_list.get_selected_items()
	if selected.is_empty() or selected[0] >= _slots.size():
		return ""
	return String(_slots[selected[0]].get("path", ""))


func _on_slot_selected(_index: int) -> void:
	_sync_controls()


func _suggest_name() -> String:
	var index := 1
	while _has_slot(SAVE_DIRECTORY + "save-%d.json" % index):
		index += 1
	return "save-%d" % index


func _has_slot(path: String) -> bool:
	for slot in _slots:
		if String(slot.get("path", "")) == path:
			return true
	return false


func _on_name_submitted(_text: String) -> void:
	_request_new_save()


func _request_new_save() -> void:
	if _create_button.disabled:
		return
	var name := _new_name.text.strip_edges()
	if name.ends_with(".json"):
		name = name.trim_suffix(".json")
	if name.is_empty() or not name.is_valid_filename() or name.begins_with("."):
		show_error("Enter a save name without directory separators or reserved filename characters.")
		_new_name.grab_focus()
		return
	var path := SAVE_DIRECTORY + name + ".json"
	if _has_slot(path):
		_ask_overwrite(path)
	else:
		_emit_save(path)


func _request_selected_save() -> void:
	if not _save_button.disabled:
		_ask_overwrite(_selected_slot_path())


func _ask_overwrite(path: String) -> void:
	_overwrite_path = path
	_confirmation_text.text = "Overwrite %s? The previous contents will be replaced only if saving succeeds." % path
	_sync_controls()
	_cancel_overwrite_button.grab_focus()


func _cancel_overwrite() -> void:
	_overwrite_path = ""
	_sync_controls()
	_focus_default()


func _confirm_overwrite() -> void:
	if _busy or _overwrite_path.is_empty():
		return
	var path := _overwrite_path
	_overwrite_path = ""
	_emit_save(path)


func _begin_request(message: String) -> void:
	_busy = true
	_status.text = message
	_status.add_theme_color_override("font_color", Color.WHITE)
	_sync_controls()


func _emit_save(path: String) -> void:
	_begin_request("Saving %s…" % path)
	save_requested.emit(path)


func _request_load() -> void:
	if _load_button.disabled:
		return
	var path := _selected_slot_path()
	_begin_request("Loading %s…" % path)
	load_requested.emit(path)


func _request_continue() -> void:
	if _continue_button.disabled or not _can_continue:
		return
	_begin_request("Continuing…")
	continue_requested.emit()


func _focus_default() -> void:
	if not visible or not is_inside_tree() or _busy:
		return
	if not _overwrite_path.is_empty():
		_cancel_overwrite_button.grab_focus()
	elif _page == "home":
		_continue_button.grab_focus()
	elif not _slots.is_empty():
		_slot_list.grab_focus()
	elif _mode in ["pause", "save"] and _can_save:
		_new_name.grab_focus()
	else:
		_back_button.grab_focus()


func _add_label(parent: Node, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label


func _add_button(parent: Node, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 40
	button.pressed.connect(callback)
	parent.add_child(button)
	return button
