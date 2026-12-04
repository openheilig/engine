## Backpack commands retain the clicked instance identity.
class_name InventoryPanel
extends CanvasLayer
signal use_requested(id: int)
## Retail's inventory surface: the backpack grid of UI_WND_INVENTORY and the
## paper doll of UI_WND_EQUIPMENT, both opened together by I (cUI_Inventory3
## vf10 sub_856795A shows UI_TB_INVENTORY with UI_WND_EQUIPMENT). Rows and
## eligibility come from the session owner; clicks only emit requests, the
## displayed state changes when the owner's rows do.
##
##  * Windows: createWindows (sub_84FA548) builds both; the ctors override the
##    rects -- inventory sub_8567736 {0,388,640,256}, equipment sub_855F4A0
##    {656,388,256,256}.
##  * Backpack: the hero cInventoryEntry is 20x8 (sub_8347044); 856BCB2 puts
##    its origin at (0,392) and cInventoryEntry::render (sub_834431A) draws
##    UI_SLOT_32x32 per 32px cell, a 0x40-alpha tint per occupied cell, and
##    the item through 8109CF8 at cell + 16*(w,h); footprints are sub_81390F0.
##  * Doll: sub_8560D56 picks one of six class layouts (8561DAE..85642E6) by
##    creature type; each places UI_EQ_* slot statics with their art and kind,
##    draws the worn item at slot + 16*(w,h), and tints slots green/red while
##    an item is held (0xAF00FF00 / 0xAFFF0000).
##  * Borders: inventory statics sub_8569566, equipment sub_8564AEC.
##
## Picking up an item is non-destructive; only a successful command changes
## the saved layout. The paper doll and HUD weapon target share equip admission.
## ponytail: tabs, socket overlays and the autosort click sound are not drawn.

signal equip_requested(instance_id: int, slot: int)
signal autosort_requested(by_rows: bool)
signal drop_requested(instance_id: int)
signal unequip_requested(instance_id: int)
signal place_requested(instance_id: int, cell: Vector2i)
signal closed
signal open_changed(is_open: bool)
var weapon_slot_bounds: Callable

const HudItemRender := preload("res://view/hud_item_render.gd")
const Resources := preload("res://formats/resources.gd")
const HudTooltip := preload("res://view/hud_tooltip.gd")
const TooltipFont := preload("res://view/tooltip_font.gd")
const LOCATION_INVENTORY := 1
const LOCATION_EQUIPPED := 2
const CANVAS := Vector2(1024, 768)
const BACKPACK_RECT := Rect2i(0, 388, 640, 256)
const EQUIPMENT_RECT := Rect2i(656, 388, 256, 256)
const STATS_RECT := Rect2i(568, 16, 344, 352)
const GRID_ORIGIN := Vector2i(0, 392)
const GRID_SIZE := Vector2i(20, 8)
const CELL := 32
const CELL_ART := 166        ## UI_SLOT_32x32 (render's unk_8811284)
const EQUIPMENT_ART := 377   ## GUI_main_ornament 256x256, tinted 0x9FFFFFFF
const TINT_USABLE := 0x403D59AB
const TINT_REFUSED := 0x40FF0000
const SLOT_TINT := 0xAFFFFFFF
const SLOT_FITS := 0xAF00FF00
const SLOT_REFUSED := 0xAFFF0000
## 8569566 autosort toggle at window (-2,254); 856923A's live faces: toggled
## on (rows) UI_AUTOSORT_RU, off (columns) UI_AUTOSORT_DU.
const AUTOSORT_AT := Vector2i(-2, 254)
const AUTOSORT_ROWS := 72
const AUTOSORT_COLUMNS := 74
## Worn slot -> item kind it accepts (the layouts' +750+20*slot words).
const SLOT_KIND := {0: 17, 1: 6, 2: 19, 3: 18, 4: 24, 5: 22, 6: 20, 7: 20, 8: 8,
	9: 8, 10: 8, 11: 8, 14: 33, 15: 21, 16: 23, 17: 25}
const EquipmentSlots := preload("res://world/equipment_slots.gd")

var _root: Control
var _catcher: Control
var _backpack: Control
var _equipment: Control
var _cells: Control
var _icons: Control
var _slots_layer: Control
var _doll_icons: Control
var _stats := RichTextLabel.new()
var _held_cursor: Dictionary = {}
var _tooltip: HudTooltip
var _error: Label
var _chrome: RetailChrome
var _cache: Dictionary = {}
var _extent := Rect2(BACKPACK_RECT).merge(Rect2(EQUIPMENT_RECT)).merge(Rect2(STATS_RECT))
var _rows: Array[Dictionary] = []
var _by_instance: Dictionary = {}
## instance_id -> Rect2i of grid cells it covers.
var _placed: Dictionary = {}
var _slot_art: Dictionary = {}
var _renders: Dictionary = {}
var _layout: Dictionary = EquipmentSlots.LAYOUTS[1]
var _hero_type := -1
var _player_id := -1
var _held_id := -1
var _grab_cell := Vector2i.ZERO
var _drop_cells := Rect2i()
var _autosort: TextureButton
var _models: Sacred.Models
var _items: Sacred.Items
var _weapons: Sacred.Weapons
enum PadArea { BACKPACK, EQUIPMENT, WEAPON }
var _pad_area := PadArea.BACKPACK
var _pad_cell := Vector2i.ZERO
var _pad_slot := -1
var _pad_focus := Control.new()


func _init() -> void:
	layer = 10
	visible = false
	_catcher = Control.new()
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_catcher.gui_input.connect(_outside_input)
	add_child(_catcher)
	_catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.size = CANVAS
	add_child(_root)
	_backpack = _window(BACKPACK_RECT, _backpack_input)
	_backpack.focus_mode = Control.FOCUS_ALL
	_cells = Control.new()
	_cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cells.position = Vector2(GRID_ORIGIN - BACKPACK_RECT.position)
	_cells.size = Vector2(GRID_SIZE * CELL)
	_backpack.size.y = maxf(_backpack.size.y, _cells.position.y + _cells.size.y)
	_cells.draw.connect(_draw_cells)
	_backpack.mouse_exited.connect(_clear_drop_preview)
	_backpack.add_child(_cells)
	_icons = _layer(_backpack)
	_icons.position = _cells.position
	_equipment = _window(EQUIPMENT_RECT, _equipment_input)
	_slots_layer = _layer(_equipment)
	_doll_icons = _layer(_equipment)
	var stats_background := ColorRect.new()
	stats_background.color = RetailChrome.BACKDROP
	stats_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(stats_background)
	RetailChrome.place_at(stats_background, STATS_RECT)
	_stats.mouse_filter = Control.MOUSE_FILTER_STOP
	stats_background.add_child(_stats)
	_stats.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	_error = Label.new()
	_error.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_error.position = Vector2(8, BACKPACK_RECT.position.y - 56)
	_error.add_theme_color_override("font_color", Color(1, 0.65, 0.55))
	_error.visible = false
	_root.add_child(_error)
	_pad_focus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad_focus.draw.connect(_draw_pad_focus)
	_pad_focus.hide()
	add_child(_pad_focus)
	_tooltip = HudTooltip.new()
	_root.add_child(_tooltip)
	visibility_changed.connect(_on_visibility_changed)


func _window(rect: Rect2i, handler: Callable) -> Control:
	var window := Control.new()
	window.position = Vector2(rect.position)
	window.size = Vector2(rect.size)
	window.mouse_filter = Control.MOUSE_FILTER_STOP
	window.gui_input.connect(handler)
	window.mouse_exited.connect(func() -> void: _tooltip.visible = false)
	_root.add_child(window)
	return window


func _layer(parent: Control) -> Control:
	var layer_control := Control.new()
	layer_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(layer_control)
	return layer_control


## Wire retail's art: cell and doll backgrounds, both windows' edge ornament,
## the owned face for refusals and the hover tooltip.
func configure(install: String, pak) -> void:
	_chrome = RetailChrome.new(install, pak)
	_tooltip.mount(install, pak, _chrome.ui)
	if not _chrome.ok:
		return
	if _chrome.theme != null:
		_error.theme = _chrome.theme
		_stats.theme = _chrome.theme
	_stats.add_theme_font_size_override(&"normal_font_size", 15)
	_chrome.decorate_corners(_stats.get_parent(), "stats")
	var bg := _art(EQUIPMENT_ART, Vector2.ZERO, _equipment)
	if bg != null:
		bg.modulate = TooltipFont.argb(0x9FFFFFFF)
		_equipment.move_child(bg, 0)
	_backpack_border()
	_equipment_border()
	_autosort_button(install)
	_cells.queue_redraw()
	_build_slots()


## sub_8569566: ten top/bottom statics stepped by the bottom piece's width,
## nine right-edge statics from y=4. Top-left/right 5/12, bottom 3/13, right
## 32/33 (decompiler indices, +1 here) at the ends.
func _backpack_border() -> void:
	var x := 0
	for i in 10:
		var top := 6 if i == 0 else (13 if i == 9 else 23 + i % 5)
		var bottom := 4 if i == 0 else (14 if i == 9 else 16 + i % 5)
		_art(top, Vector2(x, -_chrome.ui.anchor(top).y), _backpack)
		_art(bottom, Vector2(x, BACKPACK_RECT.size.y - _chrome.ui.anchor(bottom).y), _backpack)
		x += _size(bottom).x
	var y := 4
	for j in 9:
		var id := 33 if j == 0 else (34 if j == 8 else 29 + j % 3)
		_art(id, Vector2(BACKPACK_RECT.size.x + 1 - _chrome.ui.anchor(id).x, y), _backpack)
		y += _size(id).y


## sub_8564AEC: eight right-edge statics from y=10 (60% the plain one), then
## four top/bottom pairs from x=-1 with the corners nudged 3px inwards.
func _equipment_border() -> void:
	var y := 10
	for i in 8:
		var id := 36 if i % 3 == 1 else 35
		_art(id, Vector2(EQUIPMENT_RECT.size.x - _chrome.ui.anchor(id).x, y), _equipment)
		y += _size(id).y
	var x := -1
	for j in 4:
		var top := 51 if j == 0 else (52 if j == 3 else 8)
		var bottom := 61 if j == 0 else (62 if j == 3 else 16 + j % 5)
		if j == 3:
			x += 3
		_art(top, Vector2(x, -_chrome.ui.anchor(top).y), _equipment)
		if j == 3:
			x -= 3
		_art(bottom, Vector2(x, EQUIPMENT_RECT.size.y - _chrome.ui.anchor(bottom).y), _equipment)
		x += _size(bottom).x


## 856923A: a left press flips the toggle first, then sorts with the new state.
## 8569472 puts the tooltip at the button + (60,24).
func _autosort_button(install: String) -> void:
	if not _chrome.ui.has(AUTOSORT_ROWS) or not _chrome.ui.has(AUTOSORT_COLUMNS):
		_chrome.missing.append("autosort elements")
		return
	var button := TextureButton.new()
	_autosort = button
	for state: Array in [["texture_normal", AUTOSORT_COLUMNS], ["texture_pressed", AUTOSORT_ROWS]]:
		var atlas := AtlasTexture.new()
		atlas.atlas = _chrome.ui.sheet(int(state[1]), _chrome.tex_pak, _cache)
		atlas.region = Rect2(_chrome.ui.rect(int(state[1])).position, _size(int(state[1])))
		button.set(state[0], atlas)
	button.toggle_mode = true
	button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	button.focus_mode = Control.FOCUS_NONE
	button.position = Vector2(AUTOSORT_AT)
	button.toggled.connect(func(by_rows: bool) -> void:
		_set_held(-1)
		show_error("")
		autosort_requested.emit(by_rows))
	var text := Resources.new(install.path_join("scripts/us/global.res"))
	var hint := Resources.presentation_text(text.by_name("UI_TOOLTIP_AUTOSORT"))
	_tooltip.bind_hint(button, hint, Vector2(60, 24), false)
	_backpack.add_child(button)
	_extent = _extent.merge(Rect2(_backpack.position + button.position, Vector2(_size(AUTOSORT_ROWS))))


## Element size as the table loader computes it: inclusive texels, u1+1-u0.
func _size(id: int) -> Vector2i:
	if _chrome == null or not _chrome.ok:
		return Vector2i(CELL, CELL)
	return _chrome.ui.rect(id).size + Vector2i.ONE


func _art(id: int, at: Vector2, parent: Control) -> TextureRect:
	if _chrome == null or not _chrome.ui.has(id):
		if _chrome != null:
			_chrome.missing.append("element %d" % id)
		return null
	var tex := _chrome.ui.sheet(id, _chrome.tex_pak, _cache)
	if tex == null:
		_chrome.missing.append(_chrome.ui.sheet_name(id))
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = Rect2(_chrome.ui.rect(id).position, _size(id))
	var piece := TextureRect.new()
	piece.texture = atlas
	piece.position = at
	piece.size = Vector2(_size(id))
	piece.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(piece)
	if parent == _backpack or parent == _equipment:
		_extent = _extent.merge(Rect2(parent.position + at, piece.size))
	return piece


func _build_slots() -> void:
	for node in _slots_layer.get_children():
		node.queue_free()
	_slot_art.clear()
	if _chrome == null or not _chrome.ok:
		return
	for slot: int in _layout:
		var spec: Array = _layout[slot]
		var piece := _art(int(spec[2]), Vector2(spec[0], spec[1]), _slots_layer)
		if piece != null:
			piece.modulate = TooltipFont.argb(SLOT_TINT)
			_slot_art[slot] = piece


func set_character_text(text: String) -> void:
	_stats.text = text


func toggle() -> void:
	visible = not visible


func _close_panel() -> void:
	visible = false


func _on_visibility_changed() -> void:
	_set_held(-1)
	show_error("")
	_pad_focus.hide()
	_pad_area = PadArea.BACKPACK
	_pad_cell = Vector2i.ZERO
	_pad_slot = -1
	_tooltip.visible = false
	if is_inside_tree():
		if visible:
			_fit()
			_backpack.grab_focus()
		else:
			var focus: Control = get_viewport().gui_get_focus_owner()
			if focus != null and _root.is_ancestor_of(focus):
				focus.release_focus()
	open_changed.emit(visible)
	if not visible:
		closed.emit()


## The HUD's letterboxed 1024x768 law (Hud._rescale); magnification is capped
## so both windows and their ornament stay inside the viewport, bottom-anchored.
func _fit() -> void:
	var win := Vector2(get_viewport().get_visible_rect().size)
	if win.x <= 0.0 or win.y <= 0.0:
		return
	var magnification := get_window().content_scale_factor
	var s := minf(minf(win.x / CANVAS.x, win.y / CANVAS.y) * magnification,
		minf(win.x / _extent.size.x, win.y / _extent.size.y))
	var at := (win - CANVAS * s) * 0.5
	if magnification != 1.0:
		at.y = win.y - CANVAS.y * s
	at.x = clampf(at.x, -_extent.position.x * s, win.x - _extent.end.x * s)
	at.y = clampf(at.y, -_extent.position.y * s, win.y - _extent.end.y * s)
	var moved := _root.scale != Vector2(s, s) or _root.position != at
	_root.scale = Vector2(s, s)
	_root.position = at
	if moved and _pad_focus.visible:
		_update_pad_focus()


func _process(_delta: float) -> void:
	if not visible:
		return
	_fit()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouse and _pad_focus.visible:
		_pad_focus.hide()
		_tooltip.hide()
	if event is InputEventMouseButton and (event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT) \
			and weapon_slot_bounds.is_valid() and (weapon_slot_bounds.call() as Rect2).has_point(event.position):
		get_viewport().set_input_as_handled()
		if event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT: _activate_weapon()
			else: _right_click_worn(_displayed_weapon())
		return
	if event is InputEventJoypadButton and event.pressed:
		if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pad_inventory"):
			get_viewport().set_input_as_handled()
			if event.is_action_pressed(&"ui_cancel") and _held_id >= 0:
				_cancel_held()
				if _pad_focus.visible: _update_pad_focus()
			else:
				_close_panel()
			return
		if event.button_index == JOY_BUTTON_Y:
			_toggle_autosort()
			return
		if _inventory_pad_input(event.button_index):
			get_viewport().set_input_as_handled()
			return
	var key := event as InputEventKey
	if key != null and (key.keycode == KEY_I or key.keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		if key.pressed and not key.echo:
			if key.keycode == KEY_ESCAPE and _held_id >= 0:
				_cancel_held()
				if _pad_focus.visible: _update_pad_focus()
			else:
				_close_panel()
	elif key != null and key.pressed and not key.ctrl_pressed and not key.alt_pressed and not key.meta_pressed:
		var button := -1
		match key.keycode:
			KEY_LEFT: button = JOY_BUTTON_DPAD_LEFT
			KEY_RIGHT: button = JOY_BUTTON_DPAD_RIGHT
			KEY_UP: button = JOY_BUTTON_DPAD_UP
			KEY_DOWN: button = JOY_BUTTON_DPAD_DOWN
			KEY_TAB:
				if not key.echo: button = JOY_BUTTON_LEFT_SHOULDER
			KEY_ENTER, KEY_KP_ENTER:
				if not key.echo: button = JOY_BUTTON_A
			KEY_X:
				if not key.echo: button = JOY_BUTTON_X
			KEY_S:
				if not key.echo: _toggle_autosort()
		if button >= 0 and _inventory_pad_input(button, -1 if key.shift_pressed else 1):
			get_viewport().set_input_as_handled()


func show_backpack_focus() -> void:
	if visible:
		_pad_focus.show()
		_update_pad_focus()


func _inventory_pad_input(button: JoyButton, area_step := 1) -> bool:
	var direction := Vector2i.ZERO
	match button:
		JOY_BUTTON_DPAD_LEFT: direction = Vector2i.LEFT
		JOY_BUTTON_DPAD_RIGHT: direction = Vector2i.RIGHT
		JOY_BUTTON_DPAD_UP: direction = Vector2i.UP
		JOY_BUTTON_DPAD_DOWN: direction = Vector2i.DOWN
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_A, JOY_BUTTON_X: pass
		_: return false
	_pad_focus.show()
	if button == JOY_BUTTON_LEFT_SHOULDER:
		for i in 3:
			_pad_area = wrapi(_pad_area + area_step, PadArea.BACKPACK, PadArea.WEAPON + 1) as PadArea
			if _pad_area == PadArea.EQUIPMENT:
				if _layout.is_empty(): continue
				if not _layout.has(_pad_slot): _pad_slot = int(_layout.keys().min())
			elif _pad_area == PadArea.WEAPON and not weapon_slot_bounds.is_valid():
				continue
			break
	elif direction != Vector2i.ZERO:
		if _pad_area == PadArea.BACKPACK:
			_pad_cell = (_pad_cell + direction).clamp(Vector2i.ZERO, GRID_SIZE - Vector2i.ONE)
		elif _pad_area == PadArea.EQUIPMENT:
			_step_pad_slot(direction)
	elif button == JOY_BUTTON_A:
		match _pad_area:
			PadArea.BACKPACK: _activate_cell(_pad_cell)
			PadArea.EQUIPMENT: _activate_slot(_pad_slot)
			PadArea.WEAPON: _activate_weapon()
	elif _held_id >= 0:
		_cancel_held()
	else:
		match _pad_area:
			PadArea.BACKPACK: _use_backpack_item(_item_at_grid(_pad_cell))
			PadArea.EQUIPMENT: _unequip_focused(_worn_in(_pad_slot))
			PadArea.WEAPON: _unequip_focused(_displayed_weapon())
	_update_pad_focus()
	return true


func _step_pad_slot(direction: Vector2i) -> void:
	var origin := _equipment_slot_rect(_pad_slot).get_center()
	var best := INF
	var next := _pad_slot
	for slot: int in _layout:
		var offset := _equipment_slot_rect(slot).get_center() - origin
		if offset.dot(Vector2(direction)) <= 0.0:
			continue
		var across := offset.cross(Vector2(direction))
		var score := offset.length_squared() + 3.0 * across * across
		if score < best:
			best = score
			next = slot
	_pad_slot = next


func _update_pad_focus() -> void:
	_pad_focus.queue_redraw()
	if _held_id >= 0:
		_tooltip.hide()
		return
	match _pad_area:
		PadArea.BACKPACK:
			_hover_backpack_item(_item_at_grid(_pad_cell))
		PadArea.EQUIPMENT:
			_hover_worn_item(_pad_slot, _worn_in(_pad_slot))
		PadArea.WEAPON:
			var id := _displayed_weapon()
			if id >= 0 and weapon_slot_bounds.is_valid():
				var bounds: Rect2 = _root.get_global_transform_with_canvas().affine_inverse() * (weapon_slot_bounds.call() as Rect2)
				_hover(id, Vector2(bounds.end.x + 8.0, bounds.position.y))
			else:
				_tooltip.hide()


func _draw_pad_focus() -> void:
	var bounds := Rect2()
	match _pad_area:
		PadArea.BACKPACK:
			bounds = _cells.get_global_transform_with_canvas() * Rect2(Vector2(_pad_cell * CELL), Vector2.ONE * CELL)
		PadArea.EQUIPMENT:
			bounds = _equipment.get_global_transform_with_canvas() * _equipment_slot_rect(_pad_slot)
		PadArea.WEAPON:
			if weapon_slot_bounds.is_valid(): bounds = weapon_slot_bounds.call()
	if bounds.has_area():
		_pad_focus.draw_rect(bounds.grow(-1.0), Color.BLACK, false, 4.0)
		_pad_focus.draw_rect(bounds.grow(-1.0), Color.GOLD if _held_id >= 0 else Color.WHITE, false, 2.0)


func _toggle_autosort() -> void:
	if _autosort != null and not _autosort.disabled:
		get_viewport().set_input_as_handled()
		_autosort.button_pressed = not _autosort.button_pressed


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_I:
		get_viewport().set_input_as_handled()
		toggle()
	elif visible:
		get_viewport().set_input_as_handled()


func _unhandled_input(_event: InputEvent) -> void:
	# Clicks outside both windows land on the catcher; anything left over must
	# not reach the world beneath an open inventory.
	if visible:
		get_viewport().set_input_as_handled()


## Each row describes one real instance; definition-identical copies remain
## separate. Neither caller rows nor authoritative instance state are mutated.
## The render sources draw item models; without them cells still show tints.
func refresh(rows: Array[Dictionary], player_id: int, hero_type: int = 1,
		models: Sacred.Models = null, items: Sacred.Items = null,
		weapons: Sacred.Weapons = null) -> void:
	if models != null:
		_models = models
		_items = items
		_weapons = weapons
	var filtered: Array[Dictionary] = []
	for row in rows:
		var location: int = row["location"]
		if int(row["owner_id"]) == player_id and (
				location == LOCATION_INVENTORY or location == LOCATION_EQUIPPED):
			filtered.append(row.duplicate())
	if player_id == _player_id and hero_type == _hero_type and filtered == _rows:
		return
	_player_id = player_id
	if hero_type != _hero_type:
		_hero_type = hero_type
		_layout = EquipmentSlots.LAYOUTS.get(hero_type, {})
		_build_slots()
	_rows = filtered
	_by_instance.clear()
	for row in _rows:
		_by_instance[int(row["instance_id"])] = row
	_place()
	_draw_items()
	# The renders were rebuilt; a still-carried held item re-binds its picture.
	_set_held(_held_id if _by_instance.has(_held_id) else -1)
	_cells.queue_redraw()
	if _pad_focus.visible: _update_pad_focus()


## Render committed session anchors; presentation never repacks the backpack.
func _place() -> void:
	_placed.clear()
	for row in _rows:
		if int(row["location"]) == LOCATION_INVENTORY:
			_placed[int(row["instance_id"])] = Rect2i(row["backpack_cell"], row["footprint"])


func _draw_items() -> void:
	for node in _icons.get_children() + _doll_icons.get_children():
		node.queue_free()
	for render: SubViewport in _renders.values():
		render.queue_free()
	_renders.clear()
	for row in _rows:
		var id := int(row["instance_id"])
		var size: Vector2i = row["footprint"]
		if _placed.has(id):
			_icon(id, Vector2((_placed[id] as Rect2i).position * CELL), size, _icons)
		elif _layout.has(int(row["slot"])):
			var spec: Array = _layout[int(row["slot"])]
			_icon(id, Vector2(spec[0], spec[1]), size, _doll_icons)


## One item model through the shared 8109CF8 transcription, its origin at the
## footprint centre.
func _icon(id: int, corner: Vector2, size: Vector2i, parent: Control) -> void:
	if _models == null or _items == null or _weapons == null or _chrome == null:
		return
	var render := HudItemRender.new()
	add_child(render)
	render.show_item(_models, _chrome.tex_pak, _items, _weapons,
		int(_by_instance[id]["definition_id"]), Vector2(size * 16))
	_renders[id] = render
	var rect := TextureRect.new()
	rect.texture = render.get_texture()
	rect.position = corner + Vector2(render.draw_origin)
	rect.size = Vector2(render.size)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rect)


func _draw_cells() -> void:
	if _chrome != null and _chrome.ok and _chrome.ui.has(CELL_ART):
		var tex := _chrome.ui.sheet(CELL_ART, _chrome.tex_pak, _cache)
		var region := Rect2(_chrome.ui.rect(CELL_ART).position, _size(CELL_ART))
		if tex != null:
			for y in GRID_SIZE.y:
				for x in GRID_SIZE.x:
					_cells.draw_texture_rect_region(tex, Rect2(Vector2(x, y) * CELL, Vector2(CELL, CELL)), region)
	for id: int in _placed:
		var cells: Rect2i = _placed[id]
		var colour := TooltipFont.argb(TINT_USABLE if bool(_by_instance[id].get("usable", true)) else TINT_REFUSED)
		_cells.draw_rect(Rect2(cells.position * CELL, cells.size * CELL), colour)
	if _drop_cells.has_area():
		_cells.draw_rect(Rect2(_drop_cells.position * CELL, _drop_cells.size * CELL),
			Color(1.0, 0.88, 0.58, 0.25))
		_cells.draw_rect(Rect2(_drop_cells.position * CELL, _drop_cells.size * CELL).grow(-1.0),
			Color(1.0, 0.88, 0.58, 0.9), false, 2.0)


func _item_at_grid(cell: Vector2i) -> int:
	for id: int in _placed:
		if (_placed[id] as Rect2i).has_point(cell):
			return id
	return -1


func _equipment_slot_rect(slot: int) -> Rect2:
	if not _layout.has(slot):
		return Rect2()
	var spec: Array = _layout[slot]
	return Rect2(Vector2(spec[0], spec[1]), _size(int(spec[2])))


func _slot_at(local: Vector2) -> int:
	for slot: int in _layout:
		if _equipment_slot_rect(slot).has_point(local):
			return slot
	return -1


func _worn_in(slot: int) -> int:
	for row in _rows:
		if int(row["location"]) == LOCATION_EQUIPPED and int(row["slot"]) == slot:
			return int(row["instance_id"])
	return -1


func _backpack_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var cell := Vector2i(((mouse.position - _cells.position) / CELL).floor())
	var id := _item_at_grid(cell)
	if event is InputEventMouseMotion:
		_preview_drop(cell)
		_hover_backpack_item(id)
		return
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	_backpack.accept_event()
	if button.button_index == MOUSE_BUTTON_LEFT:
		_activate_cell(cell)
	elif button.button_index == MOUSE_BUTTON_RIGHT:
		_use_backpack_item(id)


func _activate_cell(cell: Vector2i) -> void:
	if _held_id < 0:
		var id := _item_at_grid(cell)
		_set_held(id)
		if id >= 0:
			_grab_cell = cell - (_placed[id] as Rect2i).position
			_preview_drop(cell)
	else:
		# The owner reports refusal synchronously; keep the item held for a retry.
		show_error("")
		place_requested.emit(_held_id, cell - _grab_cell)
		if not _error.visible: _set_held(-1)


func _preview_drop(cell: Vector2i) -> void:
	var next := Rect2i()
	if _held_id >= 0 and Rect2i(Vector2i.ZERO, GRID_SIZE).has_point(cell):
		next = Rect2i(cell - _grab_cell, _by_instance[_held_id]["footprint"])
		next = next.intersection(Rect2i(Vector2i.ZERO, GRID_SIZE))
	if next != _drop_cells:
		_drop_cells = next
		_cells.queue_redraw()


func _clear_drop_preview() -> void:
	if _drop_cells.has_area():
		_drop_cells = Rect2i()
		_cells.queue_redraw()


func _use_backpack_item(id: int) -> void:
	if _held_id >= 0:
		_cancel_held()
	elif id >= 0 and (_by_instance[id].get("consumable", false) or _by_instance[id].get("readable", false)):
		_tooltip.hide()
		use_requested.emit(id)
	elif id >= 0 and bool(_by_instance[id]["can_equip"]):
		_request(equip_requested, id)


func _equipment_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var slot := _slot_at(mouse.position)
	var worn := _worn_in(slot) if slot >= 0 else -1
	if event is InputEventMouseMotion:
		_hover_worn_item(slot, worn)
		return
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	_equipment.accept_event()
	if button.button_index == MOUSE_BUTTON_LEFT:
		_activate_slot(slot)
	elif button.button_index == MOUSE_BUTTON_RIGHT:
		_right_click_worn(worn)


func _right_click_worn(id: int) -> void:
	if _held_id >= 0:
		_cancel_held()
	else:
		_unequip_focused(id)


func _activate_slot(slot: int) -> void:
	if _held_id < 0:
		_set_held(_worn_in(slot))
	elif _accepts(slot, _held_id):
		_equip_held(slot)
	else:
		show_error("That item does not fit this slot.")


func _displayed_weapon() -> int:
	for slot in [12, 13]:
		var id := _worn_in(slot)
		if id >= 0 and _by_instance[id].get("weapon_slot", -1) == slot:
			return id
	return -1


func _activate_weapon() -> void:
	if _held_id < 0:
		_set_held(_displayed_weapon())
		return
	var slot := int(_by_instance[_held_id].get("weapon_slot", -1))
	if slot < 0:
		show_error("Only weapons fit this slot.")
		return
	_equip_held(slot)


func _equip_held(slot: int) -> void:
	_request(equip_requested, _held_id, slot)
	if not _error.visible: _set_held(-1)


func _unequip_focused(id: int) -> void:
	if id >= 0:
		_request(unequip_requested, id)


## Only a left press outside the windows drops a held item.
func _outside_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed or _held_id < 0:
		return
	_catcher.accept_event()
	if button.button_index == MOUSE_BUTTON_RIGHT:
		_cancel_held()
	elif button.button_index == MOUSE_BUTTON_LEFT and bool(_by_instance[_held_id]["can_drop"]):
		_request(drop_requested, _held_id)
		if not _error.visible: _set_held(-1)


func _cancel_held() -> void:
	_set_held(-1)
	show_error("")


func _hover_backpack_item(id: int) -> void:
	if id < 0 or _held_id >= 0:
		_tooltip.hide()
		return
	var cells: Rect2i = _placed[id]
	# 856BCB2 places the hint to the right of the item's footprint.
	_hover(id, Vector2(GRID_ORIGIN + Vector2i(cells.end.x, cells.position.y) * CELL) + Vector2(16, 16))


func _hover_worn_item(slot: int, id: int) -> void:
	if id < 0 or _held_id >= 0:
		_tooltip.hide()
		return
	var bounds := _equipment_slot_rect(slot)
	# 8560D56 places the hint to the right of the worn slot.
	_hover(id, Vector2(EQUIPMENT_RECT.position) + Vector2(bounds.end.x + 8.0, bounds.position.y))


func _hover(id: int, at: Vector2) -> void:
	var row: Dictionary = _by_instance[id]
	_tooltip.show_text(str(row["tooltip_title"]) + ("\n" + str(row["details"]) if not str(row["details"]).is_empty() else ""), at)


func _request(request: Signal, id: int, slot: int = -1) -> void:
	_tooltip.visible = false
	show_error("")
	if request == equip_requested:
		request.emit(id, slot)
	else:
		request.emit(id)


## The held item follows the pointer; while held, each doll slot shows
## whether it accepts the item's kind.
func _set_held(id: int) -> void:
	_pad_focus.queue_redraw()
	if id != _held_id:
		_grab_cell = Vector2i.ZERO
		_clear_drop_preview()
	_held_id = id
	_tooltip.visible = false
	_held_cursor = {}
	if id >= 0 and _by_instance.has(id) and _items != null:
		var row: Dictionary = _by_instance[id]
		var image := _items.miniature_texture_of(int(row["definition_id"]))
		if image > 0:
			# 811724C -> 83C258A: explicit item image replaces the arrow.
			_held_cursor = {"id": image, "size": Vector2(64, 64), "offset": Vector2(-32, -32)}
		else:
			var render: SubViewport = _renders.get(id)
			if render != null:
				# 83C14C8's model path gives 8109CF8 the pointer as origin.
				_held_cursor = {"texture": render.get_texture(), "size": Vector2(render.size),
					"offset": Vector2(render.draw_origin) - Vector2(row["footprint"] * 16)}
	for slot: int in _slot_art:
		var tint := SLOT_TINT
		if id >= 0:
			tint = SLOT_FITS if _accepts(slot, id) else SLOT_REFUSED
		(_slot_art[slot] as TextureRect).modulate = TooltipFont.argb(tint)


func held_cursor() -> Dictionary:
	return {} if _pad_focus.visible else _held_cursor


## 8560D56's green test: the slot's kind word matches the item's kind and the
## hero may use it. Only such a slot takes a placed item.
func _accepts(slot: int, id: int) -> bool:
	if slot < 0 or id < 0 or _items == null:
		return false
	var row: Dictionary = _by_instance[id]
	return bool(row.get("usable", true)) \
		and SLOT_KIND.get(slot, -1) == _items.native_definition_kind(int(row["definition_id"]))


## ponytail: retail's refusal feedback is not transcribed; the owner's reason
## shows in the owned face above the backpack.
func show_error(message: String) -> void:
	_error.text = message
	_error.visible = not message.is_empty()
