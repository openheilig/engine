extends VBoxContainer
signal selected(selection: Dictionary)
signal cancelled
const Start := preload("res://view/campaign_start.gd")
var _install := ""
var _campaign: OptionButton
var _hero: OptionButton
var _difficulty: OptionButton
var _exports: OptionButton
var _export_row: VBoxContainer
var _status: Label
var _paths: Array[String] = []
var _files: FileDialog

func _init() -> void:
	add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = "New campaign"
	title.add_theme_font_size_override("font_size", 28)
	add_child(title)
	_campaign = _choice("Campaign", ["Ancaria", "Underworld"])
	_hero = _choice("Hero", Start.CLASSES.values())
	_difficulty = _choice("Difficulty", ["Bronze (very easy)", "Silver (easy)"])
	_difficulty.select(1)
	_export_row = VBoxContainer.new()
	add_child(_export_row)
	var label := Label.new()
	label.text = "Exported hero (level 25 or higher)"
	_export_row.add_child(label)
	_exports = OptionButton.new()
	_exports.custom_minimum_size.y = 40
	_export_row.add_child(_exports)
	var import_button := Button.new()
	import_button.text = "Choose exported hero…"
	import_button.custom_minimum_size.y = 40
	import_button.pressed.connect(func() -> void: _files.popup_centered_ratio(0.8))
	_export_row.add_child(import_button)
	_files = FileDialog.new()
	_files.access = FileDialog.ACCESS_FILESYSTEM
	_files.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_files.filters = PackedStringArray(["*.pax ; Sacred exported heroes", "*.ptx ; Sacred hero templates"])
	_files.file_selected.connect(_import)
	add_child(_files)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	var start := Button.new()
	start.text = "Start campaign"
	start.custom_minimum_size.y = 44
	start.pressed.connect(_start)
	add_child(start)
	var back := Button.new()
	back.text = "Back to main menu"
	back.custom_minimum_size.y = 40
	back.pressed.connect(func() -> void: cancelled.emit())
	add_child(back)
	_campaign.item_selected.connect(func(_index: int) -> void: _sync())
	_exports.item_selected.connect(func(_index: int) -> void: _sync())
	visible = false

func _choice(label: String, options: Array) -> OptionButton:
	var heading := Label.new()
	heading.text = label
	add_child(heading)
	var control := OptionButton.new()
	control.custom_minimum_size.y = 40
	for option: String in options:
		control.add_item(option)
	add_child(control)
	return control

## `campaign` is the main menu item chosen: "" Ancaria, "underworld".
func open(install: String, campaign: String = "") -> void:
	_install = install
	_campaign.select(1 if campaign == "underworld" else 0)
	_paths.clear()
	_exports.clear()
	for name: String in ["hero06.pax", "hero07.pax"]:
		var path := install.path_join("save").path_join(name)
		if FileAccess.file_exists(path):
			_add_export(path)
	_sync()
	visible = true
	_campaign.grab_focus.call_deferred()

func _add_export(path: String) -> void:
	var hero := Sacred.Hero.new(path)
	if not hero.found or not Start.CLASSES.has(hero.class_dir()) or hero.level < 25:
		_status.text = "Choose a readable level-25+ exported hero."
		return
	if _paths.has(path):
		_exports.select(_paths.find(path))
		return
	_paths.append(path)
	_exports.add_item("%s · level %d · %s" % [Start.CLASSES[hero.class_dir()], hero.level, path.get_file()])
	_exports.select(_paths.size() - 1)

func _import(path: String) -> void:
	_add_export(path)
	_sync()

func _sync() -> void:
	var underworld := _campaign.selected == 1
	_export_row.visible = underworld
	_hero.disabled = underworld
	_status.text = "New heroes can begin on Bronze or Silver. Higher tiers unlock through campaign completion."
	if underworld:
		_status.text = "Underworld keeps the exported hero's level, equipment and skills. Minimum level: 25."
		if _exports.selected >= 0 and _exports.selected < _paths.size():
			var hero := Sacred.Hero.new(_paths[_exports.selected])
			_hero.select(Start.CLASSES.keys().find(hero.class_dir()))

func _start() -> void:
	var selection := {"campaign": "underworld" if _campaign.selected == 1 else "",
		"class": Start.CLASSES.keys()[_hero.selected], "difficulty": _difficulty.selected,
		"hero_path": ""}
	if _campaign.selected == 1 and _exports.selected >= 0 and _exports.selected < _paths.size():
		selection["hero_path"] = _paths[_exports.selected]
	var error := Start.validate(selection, _install)
	if not error.is_empty():
		_status.text = error
		return
	selected.emit(selection)
