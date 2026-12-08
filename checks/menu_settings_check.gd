extends SceneTree
const Menu := preload("res://view/persistence_panel.gd")
const Preferences := preload("res://view/player_settings.gd")

func _init() -> void:
	_run.call_deferred()

func click(control: Control) -> void:
	await process_frame
	var point := control.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame

func _run() -> void:
	root.size = Vector2i(1024, 768)
	var menu := Menu.new()
	root.add_child(menu)
	menu.open("pause", [], true, true)
	await process_frame
	await process_frame
	assert(menu._continue_button.is_visible_in_tree())
	assert(menu._browse_button.disabled)
	assert(not menu._slot_body.is_visible_in_tree())
	await click(menu._settings_button)
	assert(menu._settings.is_visible_in_tree())
	assert(not menu._menu_body.is_visible_in_tree())
	var settings = menu._settings
	settings._volume.value = 37
	settings._mute.button_pressed = true
	settings._fullscreen.button_pressed = false
	settings._resolution.select(0)
	settings._controls["diagnostics"].button_pressed = true
	settings.closed.emit()
	await process_frame
	assert(not settings.visible)
	assert(Preferences.read_saved()["volume"] == 0.37)
	assert(Preferences.read_saved()["diagnostics"], "Display options persist the diagnostics preference")
	assert(is_equal_approx(AudioServer.get_bus_volume_linear(0), 0.37))
	assert(AudioServer.is_bus_mute(0))
	await click(menu._settings_button)
	settings._volume.value = 99
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	await process_frame
	assert(not settings.visible and menu.visible)
	assert(Preferences.read_saved()["volume"] == 0.99)
	menu.open("pause", [], true, true)
	await process_frame
	await click(menu._save_page_button)
	assert(menu._slot_body.is_visible_in_tree() and menu._new_name.is_visible_in_tree())
	await click(menu._back_button)
	assert(not menu._slot_body.is_visible_in_tree())
	var returned := [false]
	menu.menu_returned.connect(func() -> void: returned[0] = true)
	menu.open_from_menu("settings", [])
	await process_frame
	assert(menu._settings.is_visible_in_tree() and not menu._menu_body.is_visible_in_tree())
	Input.parse_input_event(escape)
	await process_frame
	assert(returned[0] and not menu.visible, "Escape leaves the main menu's options window back to the menu")
	menu.open("pause", [], true, true)
	await click(menu._settings_button)
	await process_frame
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		assert(root.get_texture().get_image().save_png(OS.get_environment("CHECK_OUTPUT_ROOT").path_join("settings.png")) == OK)
	print("menu_settings_check: mouse navigation, save/apply, cancel, pause save navigation OK")
	quit()
