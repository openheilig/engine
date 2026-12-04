extends "res://checks/check.gd"
const Preferences := preload("res://view/player_settings.gd")
func _init() -> void:
	super()
	allow_frames(45000)
	call_deferred("_run")

func _bounds(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)

func _run() -> void:
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()):
		finish()
		return
	root.size = Vector2i(1024,768)
	var values := Preferences.current()
	values.merge({"size": root.size, "fullscreen": false, "game_scale": 0}, true)
	Preferences.apply(values)
	var hud := Hud.new(Sacred.Pak.new(install.path_join("pak/texture.pak")))
	root.add_child(hud)
	var menu := PersistencePanel.new()
	root.add_child(menu)
	menu.open("pause", [], true, true)
	var inventory := InventoryPanel.new()
	root.add_child(inventory)
	inventory.visible = true
	var hero := preload("res://view/hero_panel.gd").new()
	root.add_child(hero)
	hero.visible = true
	var merchant := preload("res://view/merchant_panel.gd").new()
	root.add_child(merchant)
	merchant.open(17, 200, [{"tab":0,"id":2,"price":50,"label":"Short Sword"}])
	await process_frame
	await process_frame
	var safe := Rect2(24, 16, 968, 728)
	hud.set_compact_hud(true)
	hud._layout_taskbar(safe)
	for potion: Button in hud._potion_buttons:
		expect(potion.position.x == safe.position.x + Hud.COMPACT_MARGIN,
			"Compact potions keep the left safe edge on Android")
	for action: Button in hud._action_buttons:
		expect(action.get_rect().end.x == safe.end.x - Hud.COMPACT_MARGIN,
			"Compact action icons keep the right safe edge on Android")
	hud.set_compact_hud(false)
	var base_width := _bounds(hud._action_buttons[0]).size.x
	for index in 3:
		values["game_scale"] = index
		Preferences.apply(values)
		await process_frame
		await process_frame
		var factor: float = [1.0,1.5,2.0][index]
		hud.set_health(0.5) # Real gameplay refresh must preserve the magnified corner anchor.
		var viewport := root.get_visible_rect()
		for button: Button in hud._action_buttons + hud._potion_buttons + [hud._cast_button]:
			expect(viewport.encloses(_bounds(button)), "magnified taskbar controls remain on screen at %sx" % factor)
		# Native 1x ornament bleeds three pixels past the original canvas edge.
		expect(viewport.grow(3.0 if index == 0 else 0.0).encloses(_bounds(hud._ring_full)), "magnified life gauge remains anchored at %sx" % factor)
		expect(is_equal_approx(_bounds(hud._action_buttons[0]).size.x, base_width),
			"HUD auto-fit does not cancel root-window magnification")
		expect(viewport.encloses(_bounds(menu._panel)), "magnified menu fits and scrolls inside the viewport")
		expect(viewport.encloses(_bounds(inventory._backpack)) and viewport.encloses(_bounds(inventory._equipment)),
			"magnified inventory windows remain inside the viewport")
		expect(viewport.encloses(_bounds(hero._root.get_child(1))), "magnified hero panel remains inside the viewport")
	values["game_scale"] = 0
	Preferences.apply(values)
	root.size = Vector2i(1024,768)
	await process_frame
	await process_frame
	var merchant_width := _bounds(merchant._items).size.x
	if OS.get_environment("OPENHEILIG_CHECK_HIGH_DPI") == "1":
		expect(DisplayServer.screen_get_dpi(root.current_screen) >= 160 and merchant_width > 580.0,
			"the trade list grows on a high-DPI screen at the same window size")
	root.size = Vector2i(1600,1200)
	await process_frame
	await process_frame
	if OS.get_environment("OPENHEILIG_CHECK_HIGH_DPI") != "1":
		expect(_bounds(merchant._items).size.x >= merchant_width * 1.3,
			"the custom trade list grows on a larger render surface")
	root.size = Vector2i(640,480)
	await process_frame
	await process_frame
	var close_bounds := _bounds(merchant._close)
	expect(root.get_visible_rect().encloses(close_bounds),
		"the scaled Close control remains usable in a small window: %s in %s" % [close_bounds, root.get_visible_rect()])
	merchant.queue_free()
	for node: Node in [hero,inventory,menu,hud]: node.queue_free()
	finish()
