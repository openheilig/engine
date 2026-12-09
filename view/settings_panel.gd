extends PanelContainer

signal closed
signal applied(values: Dictionary)
signal data_import_requested

const Preferences := preload("res://view/player_settings.gd")
const Choice := preload("res://view/settings_choice.gd")
const BuildInfo := preload("res://build_info.gd")
## Minimum touch target on every control (44 px, the phone guideline).
const TOUCH_TARGET := 44.0
const RAIL_WIDTH := 120.0
const FRAME_FILL := Color(0.055, 0.05, 0.045, 0.97)
const FRAME_EDGE := Color("#b8903f")
const HEADING := Color("#e7cf8c")
const INK := Color(0.93, 0.87, 0.70)

var _fullscreen: Button
var _resolution: Choice
var _vsync: Button
var _mute: Button
var _volume: HSlider
var _status: Label
var _sizes: Array = []
var _controls: Dictionary = {}
var _tabs: TabContainer
var _rail: VBoxContainer
var _rail_group := ButtonGroup.new()
var _rail_buttons: Array[Button] = []
var _data_import: Button
## Set while values are loaded into the controls, so loading never saves.
var _loading := false


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_stylebox_override("panel", _frame())
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	column.add_child(header)
	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", HEADING)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_button(header, "Reset to defaults", 180.0, _reset)
	_button(header, "Back", 100.0, func() -> void: closed.emit())
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 16)
	_status.add_theme_color_override("font_color", INK)
	_status.visible = false
	column.add_child(_status)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	column.add_child(body)
	_rail = VBoxContainer.new()
	_rail.custom_minimum_size.x = RAIL_WIDTH
	_rail.add_theme_constant_override("separation", 6)
	body.add_child(_rail)
	_tabs = TabContainer.new()
	_tabs.tabs_visible = false
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Pages fit without scrolling; the wrapper only keeps the header on screen
	# if a page is ever taller than the window.
	var page_scroll := ScrollContainer.new()
	page_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_scroll.follow_focus = true
	page_scroll.add_child(_tabs)
	body.add_child(page_scroll)
	_build_pages()
	_rail_buttons[0].button_pressed = true
	_tabs.tab_changed.connect(_sync_rail)
	visible = false


## Called by the host after it creates the retail chrome. Buttons get the
## retail button art and a gold focus ring; the frame gets retail's corners.
## The retail theme stays off the panel so Settings keeps its built look.
func configure(chrome: RetailChrome) -> void:
	if not chrome.ok:
		return
	for button: Button in find_children("*", "Button", true, false):
		# The rail keeps its own selected state; retail art would hide it.
		if button.get_parent() != _rail:
			chrome.style_button(button)
		button.add_theme_stylebox_override("focus", _focus_ring())
	chrome.decorate_corners(self, "inventory")


func _build_pages() -> void:
	var display := _page("Display", 2)
	_fullscreen = _toggle(display[0], "Fullscreen")
	_fullscreen.toggled.connect(func(on: bool) -> void: _resolution.set_locked(on))
	_resolution = _choice(display[0], "Window size", [])
	_controls["game_scale"] = _choice(display[0], "Magnification", ["1x", "1.5x", "2x"])
	_controls["game_scale"].tooltip_text = "Enlarges the world and interface; shows less of the world."
	_controls["menu_art"] = _choice(display[0], "Menu graphics", ["Basic", "Gold"])
	_controls["menu_art"].tooltip_text = "Changes only the title and hero-selector backdrops."
	_controls["compact_hud"] = _toggle(display[1], "Compact HUD")
	_vsync = _toggle(display[1], "Vertical sync")
	_controls["antialiasing"] = _toggle(display[1], "Antialiasing")
	_controls["detail"] = _choice(display[1], "World detail", ["Low", "Medium", "High"])
	var audio := _page("Audio", 2)
	_mute = _toggle(audio[0], "Mute all audio")
	_volume = _slider(audio[0], "Master volume")
	_controls["effects"] = _slider(audio[0], "Effects")
	_controls["voice"] = _slider(audio[1], "Speech")
	_controls["music"] = _slider(audio[1], "Music")
	_controls["quality"] = _choice(audio[1], "Sound quality", ["2D (0)", "2D + FX (1)", "3D + FX (2)"])
	var gameplay := _page("Gameplay", 2)
	_controls["pickup"] = _choice(gameplay[0], "Collect All filter", ["Everything", "Gold / unique items", "Gold and combat runes"])
	_controls["pickup_animation"] = _toggle(gameplay[0], "Pickup animation")
	_controls["blood"] = _toggle(gameplay[0], "Blood and gore")
	_controls["track_enemy"] = _toggle(gameplay[1], "Track attacked enemy")
	_controls["taskbar_icons"] = _toggle(gameplay[1], "Weapon damage badges")
	_controls["autosave"] = _toggle(gameplay[1], "Autosave")
	_controls["autosave_interval"] = _spin(gameplay[1], "Autosave every (seconds)")
	var map_page := _page("Map", 1)
	_controls["explore"] = _toggle(map_page[0], "Reveal map as you explore")
	_controls["map_opacity"] = _slider(map_page[0], "Minimap opacity")
	if OS.get_name() == "Android" and Engine.has_singleton("OpenHeiligUpdater"):
		var updates := preload("res://view/app_updates_panel.gd")
		_page("App updates", 1)[0].add_child(updates.new(Engine.get_singleton("OpenHeiligUpdater")))
	var data := _page("Data", 2)
	_controls["diagnostics"] = _toggle(data[0], "Show diagnostics (F3)")
	_data_import = _action(data[1], "Choose game data folder", func() -> void: data_import_requested.emit())
	_action(data[1], "Save diagnostic log", _save_diagnostic_log)
	var about := _page("About", 1)[0]
	var app_title := Label.new()
	app_title.text = "OpenHeilig"
	app_title.add_theme_font_size_override("font_size", 24)
	app_title.add_theme_color_override("font_color", HEADING)
	about.add_child(app_title)
	var version_line := ""
	if OS.get_name() == "Android" and Engine.has_singleton("OpenHeiligUpdater"):
		var app_info: Variant = JSON.parse_string(Engine.get_singleton("OpenHeiligUpdater").appInfo())
		if app_info is Dictionary:
			version_line = "Version %s (%d)" % [str(app_info.get("versionName", "")), int(app_info.get("versionCode", 0))]
	if version_line == "":
		version_line = "Version %s" % str(ProjectSettings.get_setting("application/config/version", "dev"))
	_row(about, version_line)
	_row(about, "Commit %s" % BuildInfo.git_commit())
	var godot_info: Dictionary = Engine.get_version_info()
	_row(about, "Godot %s.%s.%s" % [godot_info.get("major"), godot_info.get("minor"), godot_info.get("patch")])
	_row(about, "by Roman Linev and the OpenHeilig contributors")
	_row(about, "MIT License")
	_action(about, "github.com/openheilig", func() -> void: OS.shell_open("https://github.com/openheilig"))


func set_data_import_available(available: bool) -> void:
	_data_import.visible = available


func open() -> void:
	var values := Preferences.current()
	values["size"] = Preferences.read_saved().get("size", values["size"])
	_load(values)
	_status.visible = false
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
	_rail_buttons[_tabs.current_tab].grab_focus()


## Every change applies and saves at once; there is no Apply step.
func _commit() -> void:
	if _loading:
		return
	var values := _values()
	var error := Preferences.save(values)
	if error != OK:
		_say("Settings could not be saved: " + error_string(error))
		return
	_status.visible = false
	Preferences.apply(values)
	applied.emit(values)


func _values() -> Dictionary:
	var values := {"fullscreen": _fullscreen.button_pressed,
		"size": _sizes[_resolution.selected], "vsync": _vsync.button_pressed,
		"muted": _mute.button_pressed, "volume": _volume.value / 100.0}
	for key: String in _controls:
		var control = _controls[key]
		if control is Button:
			values[key] = control.button_pressed
		elif control is Choice:
			values[key] = control.selected
		else:
			values[key] = control.value / 100.0 if control is HSlider else int(control.value)
	return values


func _load(values: Dictionary) -> void:
	_loading = true
	var dimensions: Vector2i = values["size"]
	_sizes = Preferences.SIZES.duplicate()
	if not _sizes.has(dimensions):
		_sizes.append(dimensions)
	var labels := PackedStringArray()
	for size: Vector2i in _sizes:
		labels.append("%d x %d" % [size.x, size.y])
	_resolution.set_items(labels)
	_resolution.select(_sizes.find(dimensions))
	_fullscreen.button_pressed = values["fullscreen"]
	_resolution.set_locked(_fullscreen.button_pressed)
	_vsync.button_pressed = values["vsync"]
	_mute.button_pressed = values["muted"]
	_volume.value = roundf(float(values["volume"]) * 100.0)
	for key: String in _controls:
		var control = _controls[key]
		if control is Button:
			control.button_pressed = values[key]
		elif control is Choice:
			control.select(int(values[key]))
		else:
			control.value = float(values[key]) * 100.0 if control is HSlider else values[key]
	_loading = false


func _reset() -> void:
	_load(Preferences.defaults())
	_commit()


## Android: the system save dialog receives a copy of the game log. Desktop:
## the folder holding the log opens. Both read the same file, GameLog.PATH.
func _save_diagnostic_log() -> void:
	var path := ProjectSettings.globalize_path(GameLog.PATH)
	if OS.get_name() == "Android" and Engine.has_singleton("OpenHeiligUpdater"):
		Engine.get_singleton("OpenHeiligUpdater").saveLog(path)
		_say("Choose where to save the diagnostic log.")
	else:
		OS.shell_show_in_file_manager(ProjectSettings.globalize_path(GameLog.DIR))
		_say("Opened the log folder.")


func _say(text: String) -> void:
	_status.text = text
	_status.visible = true


func _frame() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = FRAME_FILL
	style.set_border_width_all(2)
	style.border_color = FRAME_EDGE
	return style


func _focus_ring() -> StyleBoxFlat:
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = HEADING
	focus.set_border_width_all(2)
	return focus


## One page: a rail button and a tab share the same index. Returns the cards.
func _page(title: String, columns: int) -> Array[VBoxContainer]:
	var page := HBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 10)
	_register(page, title)
	var cards: Array[VBoxContainer] = []
	for i in columns:
		cards.append(_card(page))
	return cards


func _register(page: Control, title: String) -> void:
	page.name = title
	_tabs.add_child(page)
	var button := Button.new()
	button.text = title
	button.toggle_mode = true
	button.button_group = _rail_group
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(RAIL_WIDTH, TOUCH_TARGET + 6)
	var index := _rail_buttons.size()
	button.pressed.connect(func() -> void: _tabs.current_tab = index)
	_rail.add_child(button)
	_rail_buttons.append(button)
	_style_rail(button)


func _style_rail(button: Button) -> void:
	var idle := StyleBoxFlat.new()
	idle.bg_color = Color(0.0, 0.0, 0.0, 0.25)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1.0, 1.0, 1.0, 0.06)
	var selected := StyleBoxFlat.new()
	selected.bg_color = Color(1.0, 1.0, 1.0, 0.09)
	selected.border_width_left = 4
	selected.border_color = FRAME_EDGE
	button.add_theme_stylebox_override("normal", idle)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", selected)
	button.add_theme_stylebox_override("hover_pressed", selected)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_pressed_color", HEADING)
	button.add_theme_color_override("font_hover_pressed_color", HEADING)


func _sync_rail(index: int) -> void:
	for i in _rail_buttons.size():
		_rail_buttons[i].button_pressed = i == index


## A bordered group of rows; the card, not a bare list, is the unit of layout.
func _card(page: Control) -> VBoxContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 1.0, 1.0, 0.035)
	style.border_color = Color(FRAME_EDGE, 0.5)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	card.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 4)
	card.add_child(column)
	page.add_child(card)
	return column


func _row(parent: Node, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.custom_minimum_size.y = TOUCH_TARGET
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", INK)
	row.add_child(label)
	parent.add_child(row)
	return row


func _toggle(parent: Node, text: String) -> Button:
	var button := Button.new()
	button.toggle_mode = true
	button.text = "Off"
	button.custom_minimum_size = Vector2(96, TOUCH_TARGET)
	button.toggled.connect(func(on: bool) -> void:
		button.text = "On" if on else "Off"
		_commit())
	_row(parent, text).add_child(button)
	return button


func _choice(parent: Node, text: String, options: Array) -> Choice:
	var choice: Choice = Choice.new()
	choice.set_items(PackedStringArray(options))
	choice.item_selected.connect(func(_index: int) -> void: _commit())
	_row(parent, text).add_child(choice)
	return choice


func _slider(parent: Node, text: String) -> HSlider:
	var row := _row(parent, text)
	var slider := HSlider.new()
	slider.max_value = 100
	slider.step = 1
	slider.custom_minimum_size = Vector2(96, TOUCH_TARGET)
	_style_slider(slider)
	var readout := Label.new()
	readout.custom_minimum_size.x = 52
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.add_theme_color_override("font_color", INK)
	slider.value_changed.connect(func(value: float) -> void:
		readout.text = "%d%%" % int(value)
		_commit())
	row.add_child(slider)
	row.add_child(readout)
	return slider


func _spin(parent: Node, text: String) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = 30
	spin.max_value = 3600
	spin.step = 30
	spin.custom_minimum_size = Vector2(96, TOUCH_TARGET)
	spin.value_changed.connect(func(_value: float) -> void: _commit())
	_row(parent, text).add_child(spin)
	return spin


func _action(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 52
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _button(parent: Control, text: String, width: float, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(width, TOUCH_TARGET + 4)
	button.pressed.connect(action)
	parent.add_child(button)


## Gold fill on a dark track, with a round knob drawn from a radial gradient.
func _style_slider(slider: HSlider) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.2, 0.18, 0.14)
	track.set_corner_radius_all(4)
	track.content_margin_top = 5.0
	track.content_margin_bottom = 5.0
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = FRAME_EDGE
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	slider.add_theme_icon_override("grabber", _knob(HEADING))
	slider.add_theme_icon_override("grabber_highlight", _knob(Color.WHITE))


static func _knob(color: Color) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.7, 1.0])
	gradient.colors = PackedColorArray([color, color, Color(color, 0.0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 26
	texture.height = 26
	return texture
