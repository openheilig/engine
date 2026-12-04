extends "res://checks/check.gd"

func _init() -> void:
	super()
	allow_frames(30000)
	_run.call_deferred()


func _run() -> void:
	if not expect(RenderingServer.get_rendering_device() != null, "requires Forward+ framebuffer"):
		finish()
		return
	var install := Sacred.find_install()
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	root.size = Vector2i(1024, 768)
	var menu := PersistencePanel.new()
	root.add_child(menu)
	menu.configure(install, pak)
	menu.install_path = install
	var preferences := preload("res://view/player_settings.gd")
	preferences.active["menu_art"] = 0
	menu.open_from_menu("campaign", [])
	var selector := menu._campaign_setup
	await _frame()
	await _frame()
	for hero: ModelView in selector._fresh_stage.get_children():
		hero.freeze_anim(0.0)
	await _frame()
	var viewport: SubViewport = selector._viewport
	await _frame()
	var before := viewport.get_texture().get_image()
	var seraphim := selector.find_child("Choose_type_npc_seraphim", true, false) as Button
	seraphim.pressed.emit()
	await _frame()
	var after := viewport.get_texture().get_image()
	var sera := Rect2i(185, 270, 72, 160)
	expect(_covered(after, Rect2i(646, 320, 12, 12)) >= 60,
		"the Wood Elf's bow extends in front of her at the retail station")
	var dwarf := Rect2i(495, 362, 70, 135)
	expect(_luminance(after, sera) > _luminance(before, sera) * 1.08,
		"selection lights the Seraphim herself")
	expect(absf(_luminance(after, dwarf) - _luminance(before, dwarf)) < 0.005,
		"changing selection does not brighten or dim the unrelated Dwarf")
	var basin := selector.find_child("SelectorBasin", true, false) as ColorRect
	if expect(basin != null, "selector renders the owned basin and reflection"):
		selector.set_process(false)
		await _frame()
		var material := basin.material as ShaderMaterial
		var reflected := root.get_texture().get_image()
		material.set_shader_parameter("reflection_enabled", false)
		await _frame()
		var plain := root.get_texture().get_image()
		var water := Rect2i(65, 745, 900, 20)
		expect(_difference(reflected, plain, water) > 0.003,
			"authored reflection changes visible basin pixels")
		expect(_difference(reflected, plain, Rect2i(0, 100, 150, 100)) < 0.001,
			"reflection stays off the cavern walls")
		material.set_shader_parameter("reflection_enabled", true)
		await _frame()
		root.get_texture().get_image().save_png(OS.get_environment("CHECK_OUTPUT_ROOT").path_join("ancaria.png"))
		preferences.active["menu_art"] = 1
		menu.open_from_menu("campaign", [])
		await _frame()
		var gold := root.get_texture().get_image()
		expect(_difference(reflected,gold,Rect2i(0,100,150,100)) > 0.06,
			"Gold replaces the backdrop without changing the Ancaria roster")
		gold.save_png(OS.get_environment("CHECK_OUTPUT_ROOT").path_join("ancaria-gold.png"))
		menu.open_from_menu("campaign", [], "underworld")
		await _frame()
		root.get_texture().get_image().save_png(OS.get_environment("CHECK_OUTPUT_ROOT").path_join("underworld.png"))
	for hero: ModelView in selector._export_stage.get_children():
		hero.freeze_anim(0.0)
	await _frame()
	var exports := viewport.get_texture().get_image()
	expect(_covered(exports, Rect2i(857, 283, 12, 12)) >= 55,
		"the bundled Dwarf's upright equipment follows the retail silhouette")
	selector._hover_hero("type_npc_daemonin")
	await _frame()
	expect(_luminance(viewport.get_texture().get_image(), Rect2i(934, 349, 10, 9)) > 0.115,
		"highlighting shows the Daemon's forward-lit face rather than the back of her head")
	root.get_texture().get_image().save_png(OS.get_environment("CHECK_OUTPUT_ROOT").path_join("underworld-daemon.png"))
	await _widescreen(install, pak, menu)
	menu.queue_free()
	finish()


func _widescreen(install: String, pak: Sacred.Pak, menu: PersistencePanel) -> void:
	var prefs := preload("res://view/player_settings.gd")
	menu.close()
	menu.layer = 200
	root.size = Vector2i(1536, 864)
	await _frame()
	await _frame()
	# Real boot creates the title from the loading screen's frame-post-draw continuation.
	var title := preload("res://view/main_menu.gd").new(install, pak)
	root.add_child(title)
	await _frame()
	await _frame()
	expect(_luminance(root.get_texture().get_image(), Rect2i(82, 53, 65, 50)) > 0.018,
		"the initial title extends its art when boot already starts in widescreen")
	var output := OS.get_environment("CHECK_OUTPUT_ROOT")
	var selector := menu._campaign_setup
	for window: Vector2i in [Vector2i(1536, 864), Vector2i(2016, 864)]:
		root.size = window
		await _frame()
		var left := (window.x - 1152) >> 1
		for art in [0, 1]:
			prefs.active["menu_art"] = art
			title.set_menu_art(art)
			title.show_items()
			await _frame()
			await _frame()
			var image := root.get_texture().get_image()
			expect(_luminance(image, Rect2i(left - 110, 53, 65, 50)) > 0.018,
				"%d title extends into the side art at %s" % [art, window])
			if window.x == 2016:
				expect(image.get_pixel(10, 100) == Color.BLACK, "title keeps black beyond 16:9")
			image.save_png(output.path_join("wide-title-%d-%d.png" % [art, window.x]))
			title.show_items(false)
			for campaign in ["", "underworld"]:
				menu.open_from_menu("campaign", [], campaign)
				var stage := selector._fresh_stage if campaign.is_empty() else selector._export_stage
				for hero: ModelView in stage.get_children():
					hero.freeze_anim(0.0)
				await _frame()
				await _frame()
				image = root.get_texture().get_image()
				expect(_luminance(image, Rect2i(left - 75, 520, 45, 80)) > 0.026,
					"%d selector extends the %s cave at %s" % [art, campaign, window])
				if campaign.is_empty():
					var rigs := selector._viewport.get_texture().get_image()
					var pad := (rigs.get_width() - 1024) >> 1
					var min_x := rigs.get_used_rect().position.x
					expect(min_x > 0 and min_x < pad, "Gladiator's full silhouette extends beyond the 4:3 camera edge")
					var gladiator := stage.get_node("type_npc_gladiator") as ModelView
					gladiator.hide()
					await _frame()
					var empty := root.get_texture().get_image()
					gladiator.show()
					expect(_difference(image, empty, Rect2i(left - 50, 456, 50, 155)) > 0.001,
						"Gladiator is drawn over the new side art")
				var key := "type_npc_seraphim" if campaign.is_empty() else "type_npc_daemonin"
				var button: Button = (selector._heroes if campaign.is_empty() else selector._bundled_buttons)[key]
				await _click(button)
				expect(selector._class == key and not selector._begin.disabled, "widescreen preserves hero hitboxes")
				await _frame()
				root.get_texture().get_image().save_png(output.path_join("wide-%s-%d-%d.png" % [
					"ancaria" if campaign.is_empty() else campaign, art, window.x]))
				await _click(selector._back)
				expect(not menu.visible, "Back still closes the widescreen selector")
	title.free()


func _click(button: Button) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = button.get_global_transform_with_canvas() * (button.size * 0.5)
		event.global_position = event.position
		root.push_input(event, true)
		await process_frame


func _frame() -> void:
	await process_frame
	await RenderingServer.frame_post_draw


func _covered(frame: Image, rect: Rect2i) -> int:
	var total := 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			total += int(frame.get_pixel(x, y).a > 0.65)
	return total


func _luminance(frame: Image, rect: Rect2i) -> float:
	var total := 0.0
	var count := 0
	for y in range(rect.position.y, rect.end.y, 3):
		for x in range(rect.position.x, rect.end.x, 3):
			var pixel := frame.get_pixel(x, y)
			if pixel.a > 0.95:
				total += pixel.get_luminance()
				count += 1
	return total / maxi(1, count)


func _difference(a: Image, b: Image, rect: Rect2i) -> float:
	var total := 0.0
	var count := 0
	for y in range(rect.position.y, rect.end.y, 3):
		for x in range(rect.position.x, rect.end.x, 3):
			total += absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance())
			count += 1
	return total / count
