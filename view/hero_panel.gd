extends CanvasLayer
## Read-only session presentation; every gameplay action returns to Main.
signal closed
signal art_selected(art_id: int)
signal attribute_requested(index: int)
signal skill_requested(id: int)
signal learn_requested(id: int)
signal page_changed

var tabs := TabContainer.new()
var character := RichTextLabel.new()
var journal := RichTextLabel.new()
var book := preload("res://view/quest_book.gd").new()
var _attributes := GridContainer.new()
var _attribute_buttons: Array[Button] = []
var _skills := GridContainer.new()
var _learn := MenuButton.new()
var arts := ItemList.new()
var _root := Control.new()
var _close := Button.new()
var _art_ids: Array[int] = []
var _chrome: RetailChrome
var _shade: ColorRect
var _panel: PanelContainer
var _assign: Button
const HudTooltip := preload("res://view/hud_tooltip.gd")
var _hint: HudTooltip
var _hover_row := -1
var _hover_age := 0.0

func _init() -> void:
	layer = 111
	visible = false
	add_child(_root)
	_root.size = Vector2(1024,768)
	_shade = ColorRect.new()
	_shade.color = Color(0, 0, 0, 0.65)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_shade)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = RetailChrome.BACKDROP
	_panel.add_theme_stylebox_override("panel", style)
	_root.add_child(_panel)
	RetailChrome.place_at(_panel, RetailChrome.RECT_QUESTBOOK)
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
	heading.alignment = BoxContainer.ALIGNMENT_END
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
	_attributes.columns = 3
	body.add_child(_attributes)
	for i in GameSession.ATTRIBUTE_NAMES.size():
		var button := Button.new()
		button.text = "+ " + str(GameSession.ATTRIBUTE_NAMES[i])
		button.pressed.connect(func(): attribute_requested.emit(i))
		_attributes.add_child(button)
		_attribute_buttons.append(button)
	_skills.columns = 2
	body.add_child(_skills)
	_learn.text = "Learn a new skill…"
	_learn.hide()
	_learn.get_popup().id_pressed.connect(func(id: int): learn_requested.emit(id))
	body.add_child(_learn)
	arts.item_activated.connect(func(index: int) -> void: art_selected.emit(_art_ids[index]))
	_assign = Button.new()
	_assign.text = "Select art"
	_assign.pressed.connect(func() -> void:
		var selected := arts.get_selected_items()
		if not selected.is_empty(): art_selected.emit(_art_ids[selected[0]]))
	body.add_child(_assign)
	book.hide()
	_root.add_child(book)
	book.closed.connect(close)
	tabs.tab_changed.connect(func(index: int):
		_assign.visible = index == 2
		_attributes.visible = index == 0
		_panel.visible = index != 1
		_skills.visible = index == 0
		if index != 0: _learn.hide()
		book.visible = index == 1
		if visible: page_changed.emit())
	_assign.visible = false


func _ready() -> void:
	get_viewport().size_changed.connect(_fit)
	_fit()

func _fit() -> void:
	var canvas := RetailChrome.reference_canvas(get_viewport().get_visible_rect().size)
	_root.position = canvas.origin
	_root.scale = canvas.get_scale()

## Retail's own surface: owned AntiquaSSK face, retail backdrop colour, the
## questbook window rect, and retail button art. Tabs and selection logic stay.
func configure(install: String, pak) -> void:
	_chrome = RetailChrome.new(install, pak)
	if not _chrome.ok:
		return
	if _chrome.theme != null:
		_root.theme = _chrome.theme
	_shade.color = Color.TRANSPARENT
	_chrome.decorate_corners(_panel, "stats")
	_chrome.style_button(_close)
	_close.text = ""
	_close.accessibility_name = "Close (Esc)"
	_hint = HudTooltip.new()
	_root.add_child(_hint)
	_hint.mount(install, pak, _chrome.ui)
	_hint.bind_hint(_close, "Close (Esc)", Vector2(0,-20), true)
	_chrome.style_button(_assign)
	book.configure(pak,_chrome.ui)
	_root.move_child(book,-1)

func open(page: int, state: Dictionary) -> void:
	refresh(state)
	tabs.current_tab = clampi(page, 0, 2)
	visible = true
	book.visible = page == 1
	_panel.visible = page != 1
	_attributes.visible = page == 0
	_skills.visible = page == 0
	if page != 0: _learn.hide()
	if page == 1: book.focus_entries()
	else: _close.grab_focus()

func close() -> void:
	visible = false
	_hover_row = -1
	if _hint != null: _hint.hide()
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and _root.is_ancestor_of(focus): focus.release_focus()
	closed.emit()

func show_skills(session: GameSession) -> void:
	var choices := session.skill_choices()
	var menu := _learn.get_popup()
	menu.clear()
	for id in choices: menu.add_item(session.skill_name(id), id)
	_learn.visible = not choices.is_empty()
	for i in session.hero_skills.size():
		var skill := session.hero_skills[i]
		var button: Button
		if i == _skills.get_child_count():
			button = Button.new()
			button.pressed.connect(func(): skill_requested.emit(button.get_meta("skill_id")))
			_skills.add_child(button)
		else:
			button = _skills.get_child(i)
		button.set_meta("skill_id", skill.id)
		button.text = "+ %s  ·  %d" % [session.skill_name(skill.id), skill.level]
		button.disabled = session.hero_skill_points <= 0 or skill.level >= mini(session.hero_level, 255)
	while _skills.get_child_count() > session.hero_skills.size():
		var extra := _skills.get_child(-1)
		_skills.remove_child(extra)
		extra.queue_free()

func refresh(state: Dictionary) -> void:
	var available := int(state.get("free_attributes",0))
	for button in _attribute_buttons: button.disabled = available == 0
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
		arts.set_item_tooltip_enabled(i, false)
		if select_current and int(row["id"]) == int(state.get("selected_art", 0)): arts.select(i)

func _process(delta: float) -> void:
	if _hint == null or not visible: return
	var p := arts.get_local_mouse_position()
	var row := arts.get_item_at_position(p, true) if arts.is_visible_in_tree() and Rect2(Vector2.ZERO, arts.size).has_point(p) else -1
	if row != _hover_row:
		_hint.hide()
		_hover_row = row
		_hover_age = 0.0
	if row < 0: return
	_hover_age += delta
	if _hover_age < HudTooltip.DELAY: return
	var anchor := _root.get_global_transform_with_canvas().affine_inverse() * (arts.get_global_transform_with_canvas() * (p + Vector2(16,16)))
	_hint.show_text(arts.get_item_tooltip(row), anchor)

func _input(event: InputEvent) -> void:
	if not visible: return
	if tabs.current_tab == 1 and event is InputEventKey and event.pressed \
			and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN, KEY_HOME, KEY_END]:
		get_viewport().set_input_as_handled()
		if event.keycode in [KEY_HOME, KEY_END]:
			book.jump_page(event.keycode == KEY_END)
		else:
			book.turn_page(-1 if event.keycode == KEY_PAGEUP else 1)
		return
	if tabs.current_tab == 1 and event is InputEventJoypadButton and event.pressed:
		if event.is_action_pressed(&"pad_journal"):
			get_viewport().set_input_as_handled()
			close()
			return
		if event.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
			book.turn_page(-1 if event.button_index == JOY_BUTTON_LEFT_SHOULDER else 1)
			get_viewport().set_input_as_handled()
			return
	if (event is InputEventKey and event.pressed and not event.echo \
			and event.keycode in [KEY_ESCAPE, KEY_L, KEY_M]) \
			or (event is InputEventJoypadButton and event.is_action_pressed(&"ui_cancel")):
		get_viewport().set_input_as_handled()
		close()

func _unhandled_input(_event: InputEvent) -> void:
	if visible: get_viewport().set_input_as_handled()
