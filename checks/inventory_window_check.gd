extends "res://checks/check.gd"
## inventory_window_check.gd -- issue #1: I opens retail's backpack grid and
## paper doll (view/inventory_panel.gd). Art resolves from the install; the
## windows, grid and doll slots sit at the transcribed rects; clicks through the
## window reach GameSession's equip/unequip owner without duplicating or losing
## an instance.
##
##   godot --headless --path . --script res://checks/inventory_window_check.gd
const ModManifest := preload("res://formats/mod_manifest.gd")
const Inv := preload("res://view/inventory_panel.gd")


func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var profile := ModManifest.new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(s.error.is_empty(), "selected native hero initializes: %s" % s.error):
		finish(1)
		return
	# Equip admission needs the selected-class source owners Main binds at boot
	# (the same mount container_open_check uses).
	if not expect(preload("res://checks/native_item_fixture.gd").bind(s).is_empty(),
			"real world/source owners bind"):
		finish(1)
		return
	var dir := install.path_join("bin/type_npc_seraphim")
	s.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, s.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	s._source_bootstrap = Sacred.Startcode.new(dir)
	var bound := s._bind_source_adapters(true)
	if not expect(bound == "", "session source adapters bind: " + bound):
		finish(1)
		return
	var inv := Inv.new()
	get_root().add_child(inv)
	inv.configure(install, Sacred.Pak.new(install.path_join("pak/texture.pak")))

	# ART AND RECTS: ctor rects, 20x8 grid of 32px UI_SLOT_32x32 at (0,392),
	# the 256px ornament doll background, ten 64px bottom statics spanning 640.
	expect(inv._chrome.missing.is_empty(), "inventory art missing: %s" % [inv._chrome.missing])
	expect(Rect2i(Rect2(inv._backpack.position, inv._backpack.size)) == Inv.BACKPACK_RECT.grow_side(SIDE_BOTTOM, 4)
		and Rect2i(Rect2(inv._equipment.position, inv._equipment.size)) == Inv.EQUIPMENT_RECT,
		"windows are not at the 8567736/855F4A0 rects")
	expect(inv._backpack.position + inv._cells.position == Vector2(Inv.GRID_ORIGIN)
		and inv._cells.size == Vector2(640, 256), "grid is not 20x8 cells of 32px at (0,392)")
	expect(inv._chrome.ui.name(Inv.CELL_ART) == "UI_SLOT_32x32" and inv._size(Inv.CELL_ART) == Vector2i(32, 32),
		"cell art is not the 32x32 UI_SLOT element")
	expect(inv._size(Inv.EQUIPMENT_ART) == Vector2i(256, 256), "doll background is not 256x256")
	var span := 0
	for id: int in [4, 16, 17, 18, 19, 20, 16, 17, 18, 14]:
		span += inv._size(id).x
	expect(span == 640, "bottom statics span %d, expected the 640px window" % span)

	# RETAIL PLACEMENT LAW: column-major first fit (sub_834210C a5=0).
	var used := PackedByteArray()
	used.resize(160)
	var expected := [[Vector2i(1, 3), Vector2i(0, 0)], [Vector2i(2, 2), Vector2i(0, 3)],
		[Vector2i(1, 1), Vector2i(0, 5)], [Vector2i(2, 3), Vector2i(1, 0)]]
	for pair: Array in expected:
		var at := GameSession.InventoryGrid.first_fit(used, pair[0])
		expect(at == pair[1], "first fit of %s at %s, expected %s" % [pair[0], at, pair[1]])
		for y in (pair[0] as Vector2i).y:
			for x in (pair[0] as Vector2i).x:
				used[(at.y + y) * 20 + at.x + x] = 1

	# THE AUTHORITATIVE OWNER: rows in, requests out, owner applies them.
	var hero := s.registry.get_actor(s.player_id)
	var garment := _carry_gear(s, 6)
	expect(garment > 0 and s.equip_item(garment).is_empty(), "a usable mounted garment fills a real doll slot")
	var refresh := func() -> void:
		inv.refresh(s.inventory_rows(), s.player_id, hero.native_type,
			s.native_models(), s.native_items(), s.native_weapons())
	var problems: Array = []
	inv.equip_requested.connect(func(id: int, target_slot: int) -> void:
		problems.append(s.equip_item(id, target_slot))
		refresh.call())
	inv.unequip_requested.connect(func(id: int) -> void:
		problems.append(s.unequip_item(id))
		refresh.call())
	inv.place_requested.connect(func(id: int, at: Vector2i) -> void:
		var problem := s.place_inventory_item(id, at)
		problems.append(problem)
		inv.show_error(problem)
		refresh.call())
	refresh.call()
	for slot: int in inv._layout:
		var spec: Array = inv._layout[slot]
		var art: TextureRect = inv._slot_art.get(slot)
		expect(art != null and art.position == Vector2(spec[0], spec[1])
			and art.size == Vector2(inv._size(int(spec[2]))), "doll slot %d art is off its layout rect" % slot)
	var worn := -1
	var slot := -1
	for row in inv._rows:
		if int(row["location"]) == Inv.LOCATION_EQUIPPED and inv._layout.has(int(row["slot"])):
			worn = int(row["instance_id"])
			slot = int(row["slot"])
	if not expect(worn == garment and worn > 0, "the usable garment appears on the paper doll"):
		finish(1)
		return
	expect(inv._doll_icons.get_child_count() > 0, "worn items drew no model on the doll")
	var owned := _owned(s)
	var spec: Array = inv._layout[slot]
	var on_slot := Vector2(spec[0], spec[1]) + Vector2(4, 4)

	# Right-click the worn slot -> unequip; the item lands on the grid.
	inv._equipment_input(_click(on_slot, MOUSE_BUTTON_RIGHT))
	expect(problems == [""], "unequip through the doll failed: %s" % [problems])
	expect(s.items.instance(worn).location == ItemInstances.Location.INVENTORY and inv._placed.has(worn),
		"unequipped item is not carried on the grid")
	# Right-click its grid cell -> equip; it returns to the same slot.
	var cell := inv._cells.position + Vector2((inv._placed[worn] as Rect2i).position * Inv.CELL) + Vector2(4, 4)
	inv._backpack_input(_click(cell, MOUSE_BUTTON_RIGHT))
	expect(problems == ["", ""], "equip through the grid failed: %s" % [problems])
	expect(s.items.instance(worn).location == ItemInstances.Location.EQUIPPED and s.items.instance(worn).slot == slot,
		"re-equipped item is not back in doll slot %d" % slot)
	# Left-click pick-up on the doll, place on the grid -> unequip; then pick it
	# up on the grid and place on the doll -> equip.
	inv._equipment_input(_click(on_slot, MOUSE_BUTTON_LEFT))
	expect(inv._held_id == worn, "left click did not pick up the worn item")
	var held_image := inv.held_cursor()
	var native_image := s.native_items().miniature_texture_of(s.items.instance(worn).definition_id)
	if native_image > 0:
		expect(held_image.get("id") == native_image and held_image["size"] == Vector2(64, 64)
			and held_image["offset"] == Vector2(-32, -32), "held bitmap uses its definition image and centred native quad")
	else:
		var render: SubViewport = inv._renders[worn]
		expect(held_image.get("texture") == render.get_texture()
			and held_image["offset"] == Vector2(render.draw_origin) - Vector2(inv._by_instance[worn]["footprint"] * 16),
			"textureless item uses its posed model at the pointer origin, not a guessed icon")
	var dropped_at := Vector2i(16, 5)
	inv._backpack_input(_click(inv._cells.position + Vector2(dropped_at * Inv.CELL) + Vector2(4, 4), MOUSE_BUTTON_LEFT))
	expect(s.items.instance(worn).native_state.get("backpack_cell") == dropped_at,
		"taking off onto the grid uses the clicked cell instead of first fit")
	cell = inv._cells.position + Vector2((inv._placed[worn] as Rect2i).position * Inv.CELL) + Vector2(4, 4)
	inv._backpack_input(_click(cell, MOUSE_BUTTON_LEFT))
	expect(inv._held_id == worn, "left click did not pick up the carried item")
	expect((inv._slot_art[slot] as TextureRect).modulate == Inv.TooltipFont.argb(Inv.SLOT_FITS),
		"its own slot does not show the accepting tint while held")
	inv._equipment_input(_click(on_slot, MOUSE_BUTTON_LEFT))
	expect(problems == ["", "", "", ""], "pick/place equip cycle failed: %s" % [problems])
	expect(s.items.instance(worn).location == ItemInstances.Location.EQUIPPED, "pick/place did not re-equip")
	expect(inv.held_cursor().is_empty(), "placing an item clears its replacement cursor")
	expect(_owned(s) == owned, "instances were duplicated or lost: %s -> %s" % [owned, _owned(s)])
	var carried := -1
	for row in inv._rows:
		if int(row["location"]) == ItemInstances.Location.INVENTORY:
			carried = int(row["instance_id"])
			break
	if expect(carried > 0, "the backpack has a movable carried instance"):
		cell = inv._cells.position + Vector2((inv._placed[carried] as Rect2i).position * Inv.CELL) + Vector2(4, 4)
		inv._backpack_input(_click(cell, MOUSE_BUTTON_LEFT))
		inv._backpack_input(_click(inv._cells.position + Vector2(17 * 32 + 4, 4), MOUSE_BUTTON_LEFT))
		expect((inv._placed[carried] as Rect2i).position == Vector2i(17, 0)
			and s.items.instance(carried).native_state.get("backpack_cell") == Vector2i(17, 0),
			"placing within the backpack updates the owner and rendered anchor together")
		inv.toggle()
		inv.toggle()
		expect((inv._placed[carried] as Rect2i).position == Vector2i(17, 0),
			"closing and reopening inventory does not repack a moved item")
	# A compatible ring belongs in the clicked slot, not the first empty one.
	var ring := _carry_gear(s, 8)
	if expect(ring > 0, "owned descriptors provide a usable ring fixture"):
		refresh.call()
		cell = inv._cells.position + Vector2((inv._placed[ring] as Rect2i).position * Inv.CELL) + Vector2(4, 4)
		inv._backpack_input(_click(cell, MOUSE_BUTTON_LEFT))
		var target: Array = inv._layout[9]
		inv._equipment_input(_click(Vector2(target[0], target[1]) + Vector2(4, 4), MOUSE_BUTTON_LEFT))
		expect(s.items.instance(ring).location == ItemInstances.Location.EQUIPPED
			and s.items.instance(ring).slot == 9, "dragging onto ring slot 9 must not choose empty slot 8")
		var before := s.items.snapshot()
		expect(not s.equip_item(ring, 0).is_empty() and s.items.snapshot() == before,
			"a ring cannot enter a helmet slot or mutate any item on refusal")
		expect(not s.equip_item(ring, 10).is_empty() and s.items.snapshot() == before,
			"an unavailable class slot cannot bypass the source slot-admission guard")
		expect(s.equip_item(ring, 8).is_empty() and s.items.instance(ring).slot == 8,
			"a worn ring can move into the explicitly selected compatible slot")
		var required := s.items.instance(ring).native_inline.duplicate()
		required[20] = 255
		expect(s.items.set_native_statistics(ring, required, []).is_empty(), "requirement control installs")
		before = s.items.snapshot()
		expect(not s.equip_item(ring, 9).is_empty() and s.items.snapshot() == before,
			"an explicit slot cannot bypass item level requirements")
	# Real viewport input needs the running tree, so the rest runs deferred.
	allow_frames(30000)
	_autosort_ui.call_deferred(inv, s, problems, refresh, _owned(s), worn, slot)


## AUTOSORT: 8569566's loader-sized toggle at window (-2,254), pressed through
## the real viewport; each press flips the scan, then the owner re-packs.
func _autosort_ui(inv: Inv, s: GameSession, problems: Array, refresh: Callable,
		owned: Array, worn: int, slot: int) -> void:
	var sorter: TextureButton = null
	for child in inv._backpack.get_children():
		if child is TextureButton:
			sorter = child
	if expect(sorter != null and sorter.position == Vector2(Inv.AUTOSORT_AT)
			and sorter.size == Vector2(inv._size(Inv.AUTOSORT_ROWS))
			and inv._chrome.ui.name(Inv.AUTOSORT_COLUMNS) == "UI_AUTOSORT_DU"
			and inv._chrome.ui.name(Inv.AUTOSORT_ROWS) == "UI_AUTOSORT_RU", "autosort toggle sits at its 8569566 rect"):
		var sorts: Array[bool] = []
		inv.autosort_requested.connect(func(by_rows: bool) -> void:
			sorts.append(by_rows)
			problems.append(s.autosort_inventory(by_rows))
			refresh.call())
		inv.visible = true
		await process_frame
		var centre := sorter.get_global_rect().get_center()
		for press in 2:
			var down := _click(centre, MOUSE_BUTTON_LEFT)
			get_root().push_input(down)
			var up := down.duplicate() as InputEventMouseButton
			up.pressed = false
			get_root().push_input(up)
			var rows_fill := press == 0
			var shown := s.inventory_rows().filter(func(row: Dictionary) -> bool:
				return int(row["location"]) == ItemInstances.Location.INVENTORY).all(func(row: Dictionary) -> bool:
					return inv._placed.get(int(row["instance_id"])) == Rect2i(row["backpack_cell"], row["footprint"]))
			expect(sorts.size() == press + 1 and sorts[press] == rows_fill and problems.back() == ""
				and sorter.button_pressed == rows_fill and shown,
				"autosort press %d sorts rows=%s and the window shows the owner's anchors: %s" % [press, rows_fill, sorts])
		expect(_owned(s) == owned, "autosort keeps every owned instance")
		var carried: int = inv._placed.keys()[0]
		inv._set_held(carried)
		var button := InputEventJoypadButton.new()
		button.pressed = true
		button.button_index = JOY_BUTTON_B
		root.push_input(button)
		expect(inv.visible and inv._held_id < 0 and _owned(s) == owned,
			"B cancels the carried item without closing or changing ownership")
		if not inv.visible: inv.show()
		button.button_index = JOY_BUTTON_Y
		root.push_input(button)
		expect(sorts == [true, false, true] and sorter.button_pressed and _owned(s) == owned,
			"Y uses the real autosort toggle and preserves every item")
		inv._set_held(carried)
		var key := InputEventKey.new()
		key.keycode = KEY_ESCAPE
		key.pressed = true
		root.push_input(key)
		expect(inv.visible and inv._held_id < 0 and _owned(s) == owned,
			"Escape cancels a carried item before closing")
		if not inv.visible: inv.show()
		key.keycode = KEY_S
		root.push_input(key)
		expect(sorts.size() == 4 and sorts.back() == false and not sorter.button_pressed and _owned(s) == owned,
			"S autosorts using the same toggle as the mouse and controller")
	_quick_fixes(inv, s)
	print("inventory_window_check\tOK\tworn=%d\tslot=%d\trows=%d\tplaced=%d" % [
		worn, slot, inv._rows.size(), inv._placed.size()])
	finish(0)


func _quick_fixes(inv: Inv, s: GameSession) -> void:
	var small := -1
	var large := -1
	for id: int in inv._placed:
		var cells: Rect2i = inv._placed[id]
		if cells.size == Vector2i.ONE: small = id
		elif cells.size.x > 1 or cells.size.y > 1: large = id
	if not expect(small > 0 and large > 0, "backpack has distinct one-cell and multi-cell fixtures"):
		return
	var grid := inv._cells.get_global_transform_with_canvas()
	var refused := grid * Vector2(19 * 32 + 16, 7 * 32 + 16)
	var before := s.items.snapshot()
	var footprint: Rect2i = inv._placed[large]
	var grabbed := grid * Vector2((footprint.end - Vector2i.ONE) * Inv.CELL + Vector2i(16, 16))
	_inventory_click(grabbed, MOUSE_BUTTON_LEFT)
	expect(inv._held_id == large, "the trailing cell picks up the whole item")
	_inventory_click(grabbed, MOUSE_BUTTON_LEFT)
	expect(inv._held_id < 0 and not inv._error.visible and s.items.snapshot() == before,
		"putting a multi-cell item back on the same grab point preserves every anchor")
	inv._cancel_held()
	inv._set_held(large)
	_inventory_click(refused, MOUSE_BUTTON_LEFT)
	expect(inv._held_id == large and inv._error.visible and s.items.snapshot() == before,
		"an out-of-bounds placement keeps the exact item held with its owner's refusal")
	inv._set_held(large)
	for button in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_MIDDLE]:
		_inventory_click(Vector2(512, 100), button)
		expect(inv._held_id == large and s.items.snapshot() == before, "unrelated mouse buttons do not cancel a held item")
	_pad(JOY_BUTTON_X)
	expect(inv._held_id < 0 and inv.visible and not inv._error.visible, "X cancels and dismisses the refusal")
	inv.show_error("previous refusal")
	inv.hide()
	inv.show()
	expect(not inv._error.visible, "reopening does not revive stale feedback")

	_pad(JOY_BUTTON_LEFT_SHOULDER)
	_pad(JOY_BUTTON_DPAD_RIGHT)
	expect(inv._pad_slot == 15, "right from the helmet selects the slot physically to its right")
	var selected := inv._pad_slot
	_pad(JOY_BUTTON_LEFT_SHOULDER)
	_pad(JOY_BUTTON_LEFT_SHOULDER)
	expect(inv._pad_area == Inv.PadArea.EQUIPMENT and inv._pad_slot == selected,
		"cycling areas returns to the same equipment slot")

	inv.hide()
	inv.show()
	var problem := s.place_inventory_item(small, Vector2i(19, 7))
	if not expect(problem.is_empty(), "one-cell fixture fits the bottom corner: " + problem):
		return
	inv.refresh(s.inventory_rows(), s.player_id)
	_inventory_click(grid * Vector2(19 * 32 + 16, 8 * 32 - 2), MOUSE_BUTTON_LEFT)
	expect(inv._held_id == small, "the final two visible pixels of the bottom row can pick up an item")
	inv.hide()
	inv.show()
	for step in 19: _inventory_key(KEY_RIGHT)
	for step in 7: _inventory_key(KEY_DOWN)
	expect(inv._tooltip.visible and inv._tooltip._text.begins_with(str(inv._by_instance[small]["name"])),
		"keyboard focus reveals the real item's tooltip without moving the mouse")
	_inventory_key(KEY_ENTER)
	expect(inv._held_id == small, "keyboard arrows and Enter select and pick up the exact item")
	_inventory_key(KEY_TAB)
	expect(inv._pad_area == Inv.PadArea.EQUIPMENT, "Tab moves keyboard focus to equipment")
	_inventory_key(KEY_TAB, true)
	expect(inv._pad_area == Inv.PadArea.BACKPACK, "Shift+Tab reverses focus traversal")


func _inventory_click(point: Vector2, button: MouseButton) -> void:
	var event := _click(point, button)
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)


func _inventory_key(code: Key, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.shift_pressed = shift
	event.pressed = true
	root.push_input(event)


func _pad(button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	root.push_input(event)


func _carry_gear(s: GameSession, category: int) -> int:
	var hero := s.registry.get_actor(s.player_id)
	for definition in s.native_items().record_count():
		if s.native_items().category_of(definition) != category:
			continue
		var payload := s.native_weapons().native_payload(s.native_items().weapon_row_of(definition))
		if payload.size() != 130:
			continue
		var candidate := ItemInstances.Instance.new()
		candidate.definition_id = definition
		candidate.native_inline = payload
		if not s._item_admission(hero, candidate).is_empty():
			continue
		var reference := s.native_next_reference
		s.native_next_reference += 1
		var id := s.items.import_record({"definition_id": definition, "source_type": definition,
			"source_ref": reference, "source_flags": 2, "source_relation": 0,
			"native_inline": payload, "native_modifiers": [],
			"native_state": {"inventory_owner_ref": hero.native_reference}},
			ItemInstances.Location.INVENTORY, s.player_id)
		expect(GameSession.InventoryGrid.arrange(s.items, s.player_id,
			s.native_items(), s.native_weapons()).is_empty(), "equipment fixture fits the backpack")
		return id
	return 0


func _owned(s: GameSession) -> Array:
	var ids: Array = []
	for item: ItemInstances.Instance in s.items.all_instances():
		if item.owner_id == s.player_id:
			ids.append(item.instance_id)
	ids.sort()
	return ids


func _click(at: Vector2, button: MouseButton) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = button
	event.pressed = true
	return event
