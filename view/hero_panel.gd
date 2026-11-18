extends CanvasLayer
## Read-only session presentation; every gameplay action returns to Main.
signal closed
signal art_selected(art_id: int)

var tabs := TabContainer.new()
var character := RichTextLabel.new()
var journal := RichTextLabel.new()
var arts := ItemList.new()
var _root := Control.new()
var _close := Button.new()
var _art_ids: Array[int] = []
var _chrome: RetailChrome
var _shade: ColorRect
var _panel: PanelContainer
var _assign: Button

func _init() -> void:
	layer = 111
	visible = false
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade = ColorRect.new()
	_shade.color = Color(0, 0, 0, 0.65)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_shade)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#191916")
	style.border_color = Color("#8d7554")
	style.set_border_width_all(1)
	_panel.add_theme_stylebox_override("panel", style)
	_root.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 24
	_panel.offset_top = 40
	_panel.offset_right = -24
	_panel.offset_bottom = -110
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	_panel.add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	margin.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	var heading := HBoxContainer.new()
	body.add_child(heading)
	var title := Label.new()
	title.text = "Hero and journey"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	_close.text = "Close (Esc)"
	_close.pressed.connect(close)
	heading.add_child(_close)
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(tabs)
	character.name = "Character"
	journal.name = "Journal"
	arts.name = "Combat arts"
	for page in [character, journal, arts]:
		tabs.add_child(page)
	for text in [character, journal]:
		text.selection_enabled = true
		text.add_theme_font_size_override("normal_font_size", 16)
	arts.item_activated.connect(func(index: int) -> void: art_selected.emit(_art_ids[index]))
	_assign = Button.new()
	_assign.text = "Select art"
	_assign.pressed.connect(func() -> void:
		var selected := arts.get_selected_items()
		if not selected.is_empty(): art_selected.emit(_art_ids[selected[0]]))
	body.add_child(_assign)
	tabs.tab_changed.connect(func(index: int) -> void: _assign.visible = index == 2)
	_assign.visible = false


## Retail's own surface: owned AntiquaSSK face, retail backdrop colour, the
## questbook window rect, and retail button art. Tabs and selection logic stay.
func configure(install: String, pak) -> void:
	_chrome = RetailChrome.new(install, pak)
	if not _chrome.ok:
		return
	if _chrome.theme != null:
		_root.theme = _chrome.theme
	_shade.color = RetailChrome.BACKDROP
	_chrome.decorate_corners(_panel, "stats")
	_chrome.style_button(_close)
	_close.text = ""
	_close.tooltip_text = "Close (Esc)"
	_chrome.style_button(_assign)

func open(page: int, state: Dictionary) -> void:
	refresh(state)
	tabs.current_tab = clampi(page, 0, 2)
	visible = true
	_close.grab_focus()

func close() -> void:
	visible = false
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and _root.is_ancestor_of(focus): focus.release_focus()
	closed.emit()

func refresh(state: Dictionary) -> void:
	character.text = str(state.get("character", "No active hero."))
	journal.text = str(state.get("journal", "No journal entries yet."))
	var rows: Array = state.get("arts", [])
	var ids: Array[int] = []
	for row: Dictionary in rows: ids.append(int(row["id"]))
	if ids != _art_ids:
		_art_ids = ids
		arts.clear()
		for row: Dictionary in rows: arts.add_item(str(row["name"]))
	var select_current := not visible or arts.get_selected_items().is_empty()
	for i in rows.size():
		var row: Dictionary = rows[i]
		arts.set_item_text(i, "%s  ·  rank %d  ·  %s" % [row["name"], row["level"],
			"Effect unavailable" if not row.get("cast_supported", false) else ("Ready" if float(row["remaining"]) <= 0.01 else "%.1fs" % float(row["remaining"]))])
		arts.set_item_tooltip(i, str(row.get("description", "")))
		if select_current and int(row["id"]) == int(state.get("selected_art", 0)): arts.select(i)

func _input(event: InputEvent) -> void:
	if not visible: return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode in [KEY_ESCAPE, KEY_L, KEY_M]:
		get_viewport().set_input_as_handled()
		close()

func _unhandled_input(_event: InputEvent) -> void:
	if visible: get_viewport().set_input_as_handled()
