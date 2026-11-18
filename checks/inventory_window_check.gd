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
	expect(Rect2i(Rect2(inv._backpack.position, inv._backpack.size)) == Inv.BACKPACK_RECT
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
		var at := Inv._first_fit(used, pair[0])
		expect(at == pair[1], "first fit of %s at %s, expected %s" % [pair[0], at, pair[1]])
		for y in (pair[0] as Vector2i).y:
			for x in (pair[0] as Vector2i).x:
				used[(at.y + y) * 20 + at.x + x] = 1

	# THE AUTHORITATIVE OWNER: rows in, requests out, owner applies them.
	var hero := s.registry.get_actor(s.player_id)
	var refresh := func() -> void:
		inv.refresh(s.inventory_rows(), s.player_id, hero.native_type,
			s.native_models(), s.native_items(), s.native_weapons())
	var problems: Array = []
	inv.equip_requested.connect(func(id: int) -> void:
		problems.append(s.equip_item(id))
		refresh.call())
	inv.unequip_requested.connect(func(id: int) -> void:
		problems.append(s.unequip_item(id))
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
	if not expect(worn > 0, "the new hero wears nothing on the paper doll: %s" % [inv._rows]):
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
	inv._backpack_input(_click(Vector2(600, 200), MOUSE_BUTTON_LEFT))
	cell = inv._cells.position + Vector2((inv._placed[worn] as Rect2i).position * Inv.CELL) + Vector2(4, 4)
	inv._backpack_input(_click(cell, MOUSE_BUTTON_LEFT))
	expect(inv._held_id == worn, "left click did not pick up the carried item")
	expect((inv._slot_art[slot] as TextureRect).modulate == Inv.TooltipFont.argb(Inv.SLOT_FITS),
		"its own slot does not show the accepting tint while held")
	inv._equipment_input(_click(on_slot, MOUSE_BUTTON_LEFT))
	expect(problems == ["", "", "", ""], "pick/place equip cycle failed: %s" % [problems])
	expect(s.items.instance(worn).location == ItemInstances.Location.EQUIPPED, "pick/place did not re-equip")
	expect(_owned(s) == owned, "instances were duplicated or lost: %s -> %s" % [owned, _owned(s)])
	print("inventory_window_check\tOK\tworn=%d\tslot=%d\trows=%d\tplaced=%d" % [
		worn, slot, inv._rows.size(), inv._placed.size()])
	finish(0)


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
