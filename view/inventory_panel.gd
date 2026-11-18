class_name InventoryPanel
extends CanvasLayer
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
## ponytail: the port's item instances store no backpack cell, so cells are
## re-derived on every refresh with retail's own pickup placement, column-major
## first fit (sub_834210C a5=0), in instance order; an item dropped onto the
## grid therefore returns to its derived cell. Upgrade: persist the cell on the
## instance once the session owns cInventoryEntry positions.
## ponytail: retail rand() picks the edge-ornament variants; this cycles them.
## ponytail: tab pages (items/spells/combos, 1155..1157), autosort button,
## worn-slot help text and socket overlays (393..398) are not drawn; weapons
## (slots 12/13) live in the taskbar weapon slot, not on this doll.
## ponytail: clicks: left picks up / places (doll slot only when it accepts the
## item, grid = take off, outside = drop); right-click equips or takes off at
## once -- a port shortcut that also reaches weapons, whose retail drop target
## (the taskbar slot) is not wired here. The session's _native_slot, not the
## clicked ring/amulet slot, decides which of two equal slots is used.

signal equip_requested(instance_id: int)
signal drop_requested(instance_id: int)
signal unequip_requested(instance_id: int)
signal closed
signal open_changed(is_open: bool)

const HudItemRender := preload("res://view/hud_item_render.gd")
const HudTooltip := preload("res://view/hud_tooltip.gd")
const TooltipFont := preload("res://view/tooltip_font.gd")
const LOCATION_INVENTORY := 1
const LOCATION_EQUIPPED := 2
const CANVAS := Vector2(1024, 768)
const BACKPACK_RECT := Rect2i(0, 388, 640, 256)
const EQUIPMENT_RECT := Rect2i(656, 388, 256, 256)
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
## Worn slot -> item kind it accepts (the layouts' +750+20*slot words).
const SLOT_KIND := {0: 17, 1: 6, 2: 19, 3: 18, 4: 24, 5: 22, 6: 20, 7: 20, 8: 8,
	9: 8, 10: 8, 11: 8, 14: 33, 15: 21, 16: 23, 17: 25}
## Worn slot -> [x, y, element] per layout, transcribed from each builder.
const LAYOUT_2 := {5: [16, 76, 153], 4: [16, 146, 152], 3: [16, 186, 151],
	0: [96, 6, 147], 1: [96, 80, 148], 16: [96, 186, 164], 15: [176, 6, 163],
	6: [192, 82, 154], 8: [176, 120, 156], 9: [208, 120, 156], 2: [176, 186, 149]}
const LAYOUT_3 := {5: [16, 76, 153], 4: [16, 146, 152], 3: [16, 186, 151],
	0: [96, 6, 147], 1: [96, 80, 148], 16: [96, 186, 164], 6: [176, 82, 154],
	7: [208, 82, 155], 8: [176, 120, 156], 9: [208, 120, 157], 10: [176, 158, 158],
	11: [208, 158, 159], 2: [176, 218, 150]}
const LAYOUT_4 := {5: [16, 76, 153], 4: [16, 146, 152], 3: [16, 186, 151],
	0: [96, 6, 147], 1: [96, 80, 148], 16: [96, 186, 164], 15: [176, 6, 163],
	6: [192, 82, 154], 8: [176, 120, 156], 9: [208, 120, 157], 10: [176, 158, 158],
	11: [208, 158, 159], 2: [176, 218, 150]}
const LAYOUT_1 := {5: [16, 186, 153], 0: [96, 6, 147], 1: [16, 80, 148],
	17: [96, 80, 165], 3: [96, 186, 151], 15: [176, 6, 163], 6: [208, 74, 154],
	8: [208, 112, 156], 9: [208, 148, 156], 2: [176, 186, 149]}
const LAYOUT_8 := {15: [16, 76, 163], 4: [16, 146, 152], 3: [16, 186, 151],
	0: [96, 6, 147], 1: [96, 80, 148], 2: [96, 186, 150], 14: [176, 6, 1612],
	6: [176, 138, 154], 7: [208, 138, 155], 8: [176, 172, 156], 9: [208, 172, 157],
	10: [176, 206, 158], 11: [208, 206, 159]}
## sub_8560D56's switch on the creature type (1 = Seraphim).
const LAYOUTS := {1: LAYOUT_1, 2: LAYOUT_2, 3: LAYOUT_3, 5: LAYOUT_3, 4: LAYOUT_4,
	6: LAYOUT_4, 7: LAYOUT_4, 8: LAYOUT_8, 9: LAYOUT_4}
## sub_81390F0's kind fallback when the weapon.pak row has no cell size.
const KIND_FOOTPRINT := {5: Vector2i(1, 3), 6: Vector2i(2, 3), 13: Vector2i(2, 3),
	16: Vector2i(1, 2), 17: Vector2i(2, 2), 18: Vector2i(2, 2), 19: Vector2i(2, 1),
	21: Vector2i(2, 2), 22: Vector2i(2, 2), 23: Vector2i(2, 2), 24: Vector2i(2, 1)}
const LONG_KIND5 := [1715, 1716, 1717, 1736, 1763, 1766]

var _root: Control
var _catcher: Control
var _backpack: Control
var _equipment: Control
var _cells: Control
var _icons: Control
var _slots_layer: Control
var _doll_icons: Control
var _held_rect: TextureRect
var _tooltip: HudTooltip
var _error: Label
var _chrome: RetailChrome
var _cache: Dictionary = {}
var _extent := Rect2(BACKPACK_RECT).merge(Rect2(EQUIPMENT_RECT))
var _rows: Array[Dictionary] = []
var _by_instance: Dictionary = {}
## instance_id -> Rect2i of grid cells it covers.
var _placed: Dictionary = {}
var _slot_art: Dictionary = {}
var _renders: Dictionary = {}
var _layout: Dictionary = LAYOUT_1
var _hero_type := -1
var _player_id := -1
var _held_id := -1
var _models: Sacred.Models
var _items: Sacred.Items
var _weapons: Sacred.Weapons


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
	_cells.draw.connect(_draw_cells)
	_backpack.add_child(_cells)
	_icons = _layer(_backpack)
	_icons.position = _cells.position
	_equipment = _window(EQUIPMENT_RECT, _equipment_input)
	_slots_layer = _layer(_equipment)
	_doll_icons = _layer(_equipment)
	_held_rect = TextureRect.new()
	_held_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_held_rect.visible = false
	_root.add_child(_held_rect)
	_error = Label.new()
	_error.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_error.position = Vector2(8, BACKPACK_RECT.position.y - 56)
	_error.add_theme_color_override("font_color", Color(1, 0.65, 0.55))
	_error.visible = false
	_root.add_child(_error)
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
	_tooltip.mount(install)
	if not _chrome.ok:
		return
	if _chrome.theme != null:
		_error.theme = _chrome.theme
	var bg := _art(EQUIPMENT_ART, Vector2.ZERO, _equipment)
	if bg != null:
		bg.modulate = TooltipFont.argb(0x9FFFFFFF)
		_equipment.move_child(bg, 0)
	_backpack_border()
	_equipment_border()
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


func toggle() -> void:
	visible = not visible


func _close_panel() -> void:
	visible = false


func _on_visibility_changed() -> void:
	_set_held(-1)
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
	_root.scale = Vector2(s, s)
	_root.position = at


func _process(_delta: float) -> void:
	if not visible:
		return
	_fit()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _held_id >= 0:
		_held_rect.position = (motion.position - _root.position) / _root.scale - _held_rect.size * 0.5
	var key := event as InputEventKey
	if key != null and (key.keycode == KEY_I or key.keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		if key.pressed and not key.echo:
			_close_panel()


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
		_layout = LAYOUTS.get(hero_type, LAYOUT_1)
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


## Retail's pickup placement (sub_834210C with a5=0): column by column, top to
## bottom, the first cell where the footprint fits wholly on free cells.
func _place() -> void:
	_placed.clear()
	var used := PackedByteArray()
	used.resize(GRID_SIZE.x * GRID_SIZE.y)
	var ids: Array = []
	for row in _rows:
		if int(row["location"]) == LOCATION_INVENTORY:
			ids.append(int(row["instance_id"]))
	ids.sort()
	for id: int in ids:
		var size := footprint(int(_by_instance[id]["definition_id"]), _items, _weapons)
		var cell := _first_fit(used, size)
		if cell.x < 0:
			push_warning("inventory: instance %d does not fit the 20x8 grid" % id)
			continue
		_placed[id] = Rect2i(cell, size)
		for y in size.y:
			for x in size.x:
				used[(cell.y + y) * GRID_SIZE.x + cell.x + x] = 1


static func _first_fit(used: PackedByteArray, size: Vector2i) -> Vector2i:
	for x in GRID_SIZE.x - size.x + 1:
		for y in GRID_SIZE.y - size.y + 1:
			var free := true
			for dy in size.y:
				for dx in size.x:
					if used[(y + dy) * GRID_SIZE.x + x + dx] != 0:
						free = false
			if free:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


## sub_81390F0: definition 4007 is 2x2; otherwise the weapon.pak row's cell
## size (+28,+29) when both are set, else a fixed size per definition kind.
static func footprint(definition: int, items: Sacred.Items, weapons: Sacred.Weapons) -> Vector2i:
	if definition == 4007:
		return Vector2i(2, 2)
	if items == null:
		return Vector2i.ONE
	if weapons != null:
		var row := weapons.raw_row(items.weapon_row_of(definition))
		if row.size() > 29 and row[28] != 0 and row[29] != 0:
			return Vector2i(row[28], row[29])
	var kind := items.native_definition_kind(definition)
	if kind == 5 and definition in LONG_KIND5:
		return Vector2i(1, 4)
	return KIND_FOOTPRINT.get(kind, Vector2i.ONE)


func _draw_items() -> void:
	for node in _icons.get_children() + _doll_icons.get_children():
		node.queue_free()
	for render: SubViewport in _renders.values():
		render.queue_free()
	_renders.clear()
	for row in _rows:
		var id := int(row["instance_id"])
		var size := footprint(int(row["definition_id"]), _items, _weapons)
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


func _item_at_cell(local: Vector2) -> int:
	var cell := Vector2i((local - _cells.position) / CELL)
	for id: int in _placed:
		if (_placed[id] as Rect2i).has_point(cell):
			return id
	return -1


func _slot_at(local: Vector2) -> int:
	for slot: int in _layout:
		var spec: Array = _layout[slot]
		var size := _size(int(spec[2]))
		if Rect2(Vector2(spec[0], spec[1]), size).has_point(local):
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
	var id := _item_at_cell(mouse.position)
	if event is InputEventMouseMotion:
		if id >= 0 and _held_id < 0:
			var cells: Rect2i = _placed[id]
			var corner := Vector2(GRID_ORIGIN + cells.position * CELL)
			# 856BCB2: tooltip at cell + (32*w + 16, 16).
			_hover(id, corner + Vector2(CELL * cells.size.x + 16, 16))
		else:
			_tooltip.visible = false
		return
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	_backpack.accept_event()
	if button.button_index == MOUSE_BUTTON_LEFT:
		if _held_id < 0:
			_set_held(id)
		else:
			var held := _held_id
			_set_held(-1)
			if int(_by_instance[held]["location"]) == LOCATION_EQUIPPED:
				_request(unequip_requested, held)
	elif button.button_index == MOUSE_BUTTON_RIGHT:
		if _held_id >= 0:
			_set_held(-1)
		elif id >= 0 and bool(_by_instance[id]["can_equip"]):
			_request(equip_requested, id)


func _equipment_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var slot := _slot_at(mouse.position)
	var worn := _worn_in(slot) if slot >= 0 else -1
	if event is InputEventMouseMotion:
		if worn >= 0 and _held_id < 0:
			var spec: Array = _layout[slot]
			# 8560D56: tooltip at slot + (width + 8, 0).
			_hover(worn, Vector2(EQUIPMENT_RECT.position) + Vector2(spec[0] + _size(int(spec[2])).x + 8, spec[1]))
		else:
			_tooltip.visible = false
		return
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	_equipment.accept_event()
	if button.button_index == MOUSE_BUTTON_LEFT:
		if _held_id < 0:
			_set_held(worn)
		elif _accepts(slot, _held_id):
			var held := _held_id
			_set_held(-1)
			_request(equip_requested, held)
		elif int(_by_instance[_held_id]["location"]) == LOCATION_EQUIPPED:
			_set_held(-1)
	elif button.button_index == MOUSE_BUTTON_RIGHT:
		if _held_id >= 0:
			_set_held(-1)
		elif worn >= 0:
			_request(unequip_requested, worn)


## A held item released outside both windows goes to the ground.
func _outside_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed or _held_id < 0:
		return
	_catcher.accept_event()
	var held := _held_id
	_set_held(-1)
	if button.button_index == MOUSE_BUTTON_LEFT and bool(_by_instance[held]["can_drop"]):
		_request(drop_requested, held)


func _hover(id: int, at: Vector2) -> void:
	var row: Dictionary = _by_instance[id]
	_tooltip.show_text("%s\n%s" % [row["name"], row["details"]], at)


func _request(request: Signal, id: int) -> void:
	_tooltip.visible = false
	show_error("")
	request.emit(id)


## The held item follows the pointer; while held, each doll slot shows
## whether it accepts the item's kind.
func _set_held(id: int) -> void:
	_held_id = id
	_tooltip.visible = false
	var render: SubViewport = _renders.get(id)
	_held_rect.visible = id >= 0 and render != null
	if _held_rect.visible:
		_held_rect.texture = render.get_texture()
		_held_rect.size = Vector2(render.size)
	for slot: int in _slot_art:
		var tint := SLOT_TINT
		if id >= 0:
			tint = SLOT_FITS if _accepts(slot, id) else SLOT_REFUSED
		(_slot_art[slot] as TextureRect).modulate = TooltipFont.argb(tint)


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
