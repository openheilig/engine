extends CanvasLayer
## A command-only view. The session owns stock, quotes and checkout.
signal checkout_requested(actor_id: int, instance_id: int, buying: bool, price: int)
signal storage_requested(instance_id: int, withdraw: bool)
signal closed

const TABS := ["Weapons", "Armour", "Supplies", "Backpack"]
var merchant_id := 0
var _storage := false
var _title := Label.new()
var _rows: Array[Dictionary] = []
var _prior_focus: Control
var _shade := ColorRect.new()
var _panel := PanelContainer.new()
var _tabs := TabBar.new()
var _items := ItemList.new()
var _gold := Label.new()
var _status := Label.new()
var _confirm := Button.new()
var _close := Button.new()

func _ready() -> void:
	layer = 120
	_shade.color = RetailChrome.BACKDROP
	add_child(_shade)
	var center := CenterContainer.new()
	_shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := _panel
	center.add_child(panel)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#191916")
	style.border_color = Color("#a18a50")
	style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", style)
	var margin := MarginContainer.new()
	panel.add_child(margin)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	margin.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	_title.text = "Merchant"
	_title.add_theme_font_size_override("font_size", 24)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	header.add_child(_gold)
	body.add_child(_tabs)
	for text: String in TABS: _tabs.add_tab(text)
	_tabs.tab_changed.connect(_show_rows)
	_items.custom_minimum_size = Vector2(430, 240)
	_items.accessibility_name = "Trade items"
	_items.item_selected.connect(_select)
	_items.allow_reselect = true
	body.add_child(_items)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_status)
	var actions := HBoxContainer.new()
	body.add_child(actions)
	_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm.custom_minimum_size.y = 36
	_confirm.pressed.connect(_submit)
	actions.add_child(_confirm)
	_close.text = "Close"
	_close.custom_minimum_size.y = 36
	_close.pressed.connect(close)
	actions.add_child(_close)
	_tabs.focus_previous = _tabs.get_path_to(_close)
	_close.focus_next = _close.get_path_to(_tabs)
	get_viewport().size_changed.connect(_resize)
	get_window().dpi_changed.connect(_resize)
	panel.minimum_size_changed.connect(_resize, CONNECT_DEFERRED)
	_resize()
	hide()

func _resize() -> void:
	var factor := RetailChrome.custom_ui_factor(get_window(), _panel.get_combined_minimum_size() + Vector2(32,32))
	if factor <= 0.0: return
	transform = Transform2D.IDENTITY.scaled(Vector2.ONE * factor)
	_shade.size = get_viewport().get_visible_rect().size / factor

func open(actor_id: int, gold: int, rows: Array[Dictionary], storage := false) -> void:
	_storage = storage
	_title.text = "Hero chest" if storage else "Merchant"
	_gold.visible = not storage
	_items.accessibility_name = "Stored items and backpack" if storage else "Trade items"
	_tabs.set_tab_title(0, "Chest" if storage else TABS[0])
	for tab in [1, 2]: _tabs.set_tab_hidden(tab, storage)
	merchant_id = actor_id
	_prior_focus = get_viewport().gui_get_focus_owner()
	_tabs.current_tab = 0
	refresh(gold, rows)
	show()
	_items.grab_focus()

func refresh(gold: int, rows: Array[Dictionary], message: String = "") -> void:
	_gold.text = "%d gold" % gold
	_rows = rows
	_show_rows(_tabs.current_tab)
	if not message.is_empty(): _status.text = message

func _show_rows(tab: int) -> void:
	_items.clear()
	for row: Dictionary in _rows:
		if int(row.tab) != tab: continue
		var index := _items.add_item(str(row.label) if _storage else "%s   ·   %d gold" % [row.label, row.price])
		_items.set_item_metadata(index, row)
	_status.text = "No items on this tab." if _items.item_count == 0 else "Select an item."
	_confirm.text = ("Withdraw" if tab == 0 else "Deposit") if _storage else ("Buy" if tab < 3 else "Sell")
	if _confirm.has_focus(): _items.grab_focus()
	_confirm.disabled = true

func _select(index: int) -> void:
	var row: Dictionary = _items.get_item_metadata(index)
	var buying := _tabs.current_tab < 3
	if not _storage: _confirm.text = "%s for %d gold" % ["Buy" if buying else "Sell", row.price]
	_status.text = str(row.label)
	_confirm.disabled = false

func _submit() -> void:
	var selected := _items.get_selected_items()
	if selected.is_empty(): return
	var row: Dictionary = _items.get_item_metadata(selected[0])
	if _storage:
		storage_requested.emit(int(row.id), _tabs.current_tab == 0)
		return
	checkout_requested.emit(merchant_id, int(row.id), _tabs.current_tab < 3, int(row.price))

func close() -> void:
	if not visible: return
	hide()
	merchant_id = 0
	_rows.clear()
	if is_instance_valid(_prior_focus) and _prior_focus.is_visible_in_tree():
		_prior_focus.grab_focus()
	_prior_focus = null
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
