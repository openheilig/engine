extends VBoxContainer

signal closed
signal applied(values: Dictionary)
signal data_import_requested
const Preferences := preload("res://view/player_settings.gd")
var _fullscreen: CheckButton
var _resolution: OptionButton
var _vsync: CheckButton
var _mute: CheckButton
var _volume: HSlider
var _status: Label
var _sizes: Array = []
var _controls: Dictionary = {}
var _tabs: TabContainer
var _data_import: Button

func _init() -> void:
	add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", 28)
	add_child(title)
	_tabs = TabContainer.new()
	_tabs.custom_minimum_size.y = 430
	add_child(_tabs)
	var display := _tab("Display")
	_fullscreen = _toggle(display, "Fullscreen")
	_label(display, "Window resolution (windowed mode)")
	_resolution = OptionButton.new()
	_resolution.custom_minimum_size.y = 38
	display.add_child(_resolution)
	_fullscreen.toggled.connect(func(on: bool) -> void: _resolution.disabled = on)
	_controls["game_scale"] = _choice(display, "Whole-game magnification", ["1× (1:1)", "1.5×", "2×"])
	_controls["game_scale"].tooltip_text = "Makes the world and interface larger; shows less of the world. Menus fit the available window."
	_controls["menu_art"] = _choice(display, "Menu graphics", ["Basic", "Gold"])
	_controls["menu_art"].tooltip_text = "Changes the title and both hero-selector backdrops, not the campaign or hero."
	_controls["compact_hud"] = _toggle(display, "Compact HUD")
	_vsync = _toggle(display, "Vertical sync")
	_controls["antialiasing"] = _toggle(display, "Antialiasing")
	_controls["detail"] = _choice(display, "World detail", ["Low", "Medium", "High"])
	_controls["taskbar_icons"] = _toggle(display, "Weapon damage badges")
	_controls["diagnostics"] = _toggle(display, "Show diagnostics (F3)")
	var audio := _tab("Audio")
	_mute = _toggle(audio, "Mute all audio")
	_volume = _slider(audio, "Master volume")
	for entry: Array in [["effects", "Effects volume"], ["voice", "Speech volume"], ["music", "Music volume"]]:
		_controls[entry[0]] = _slider(audio, entry[1])
	_controls["quality"] = _choice(audio, "Sound quality", ["2D (0)", "2D · all effects (1)", "3D · all effects (2)"])
	var gameplay := _tab("Gameplay")
	_controls["pickup"] = _choice(gameplay, "Collect All filter", ["Everything", "Gold / unique items", "Gold and combat runes"])
	_controls["pickup_animation"] = _toggle(gameplay, "Play pickup animation")
	_controls["blood"] = _toggle(gameplay, "Blood and gore")
	_controls["track_enemy"] = _toggle(gameplay, "Track attacked enemy with cursor")
	_controls["autosave"] = _toggle(gameplay, "Autosave")
	_label(gameplay, "Autosave interval (seconds of active play)")
	var interval := SpinBox.new()
	interval.min_value = 30
	interval.max_value = 3600
	interval.step = 30
	gameplay.add_child(interval)
	_controls["autosave_interval"] = interval
	var map_page := _tab("Map")
	_controls["explore"] = _toggle(map_page, "Reveal map as you explore")
	_controls["map_opacity"] = _slider(map_page, "Minimap opacity")
	if OS.get_name() == "Android" and Engine.has_singleton("OpenHeiligUpdater"):
		var updates := preload("res://view/app_updates_panel.gd")
		_tab("App updates").add_child(updates.new(Engine.get_singleton("OpenHeiligUpdater")))
	_status = _label(self, "Changes apply only when saved. Escape cancels.")
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	add_child(actions)
	_button(actions, "Apply and save", _save)
	_button(actions, "Cancel", func() -> void: closed.emit())
	_data_import = Button.new()
	_data_import.text = "Choose game data folder"
	_data_import.custom_minimum_size.y = 52
	_data_import.pressed.connect(func() -> void: data_import_requested.emit())
	add_child(_data_import)
	var log_button := Button.new()
	log_button.text = "Save diagnostic log"
	log_button.custom_minimum_size.y = 52
	log_button.pressed.connect(_save_diagnostic_log)
	add_child(log_button)
	visible = false

## Android: the system save dialog receives a copy of the game log. Desktop:
## the folder holding the log opens. Both read the same file, GameLog.PATH.
func _save_diagnostic_log() -> void:
	var path := ProjectSettings.globalize_path(GameLog.PATH)
	if OS.get_name() == "Android" and Engine.has_singleton("OpenHeiligUpdater"):
		Engine.get_singleton("OpenHeiligUpdater").saveLog(path)
		_status.text = "Choose where to save the diagnostic log."
	else:
		OS.shell_show_in_file_manager(ProjectSettings.globalize_path(GameLog.DIR))
		_status.text = "Opened the log folder."

func _tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_tabs.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)
	return body

func _label(parent: Node, text: String) -> Label:
	var control := Label.new()
	control.text = text
	control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(control)
	return control

func _toggle(parent: Node, text: String) -> CheckButton:
	var control := CheckButton.new()
	control.text = text
	control.custom_minimum_size.y = 38
	parent.add_child(control)
	return control

func _choice(parent: Node, text: String, options: Array) -> OptionButton:
	_label(parent, text)
	var control := OptionButton.new()
	for option: String in options:
		control.add_item(option)
	control.custom_minimum_size.y = 38
	parent.add_child(control)
	return control

func _slider(parent: Node, text: String) -> HSlider:
	var label := _label(parent, text)
	var control := HSlider.new()
	control.max_value = 100
	control.step = 1
	control.custom_minimum_size = Vector2(280, 28)
	control.value_changed.connect(func(value: float) -> void: label.text = "%s: %d%%" % [text, int(value)])
	parent.add_child(control)
	return control

func _button(parent: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(140, 40)
	button.pressed.connect(action)
	parent.add_child(button)


func set_data_import_available(available: bool) -> void:
	_data_import.visible = available

func open() -> void:
	var values := Preferences.current()
	var saved := Preferences.read_saved()
	var dimensions: Vector2i = saved.get("size", values["size"])
	_sizes = Preferences.SIZES.duplicate()
	if not _sizes.has(dimensions):
		_sizes.append(dimensions)
	_resolution.clear()
	for size: Vector2i in _sizes:
		_resolution.add_item("%d × %d" % [size.x, size.y])
	_resolution.select(_sizes.find(dimensions))
	_fullscreen.button_pressed = values["fullscreen"]
	_resolution.disabled = _fullscreen.button_pressed
	_vsync.button_pressed = values["vsync"]
	_mute.button_pressed = values["muted"]
	_volume.value = roundf(float(values["volume"]) * 100.0)
	for key: String in _controls:
		var control = _controls[key]
		if control is CheckButton:
			control.button_pressed = values[key]
		elif control is OptionButton:
			control.select(int(values[key]))
		else:
			control.value = float(values[key]) * 100.0 if control is HSlider else values[key]
	_status.text = "Changes apply only when saved. Escape cancels."
	_tabs.current_tab = 0
	visible = true
	_fullscreen.grab_focus.call_deferred()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventJoypadButton or not event.pressed:
		return
	if event.button_index not in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		return
	get_viewport().set_input_as_handled()
	var direction := -1 if event.button_index == JOY_BUTTON_LEFT_SHOULDER else 1
	_tabs.current_tab = wrapi(_tabs.current_tab + direction, 0, _tabs.get_tab_count())
	_tabs.get_tab_bar().grab_focus()

func _save() -> void:
	var values := {"fullscreen": _fullscreen.button_pressed,
		"size": _sizes[_resolution.selected], "vsync": _vsync.button_pressed,
		"muted": _mute.button_pressed, "volume": _volume.value / 100.0}
	for key: String in _controls:
		var control = _controls[key]
		if control is CheckButton:
			values[key] = control.button_pressed
		elif control is OptionButton:
			values[key] = control.selected
		else:
			values[key] = control.value / 100.0 if control is HSlider else int(control.value)
	var error := Preferences.save(values)
	if error != OK:
		_status.text = "Settings could not be saved: " + error_string(error)
		return
	Preferences.apply(values)
	applied.emit(values)
	closed.emit()
