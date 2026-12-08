extends SceneTree
const Menu := preload("res://view/persistence_panel.gd")

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var menu := Menu.new()
	root.add_child(menu)
	for dimensions: Vector2i in [Vector2i(1024, 768), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(640, 480), Vector2i(800, 1000)]:
		root.size = dimensions
		menu.open("pause", [], true, true)
		await process_frame
		await process_frame
		var expected_scale := RetailChrome.custom_ui_factor(root.get_window(), Vector2(560, 360))
		var button: Button = menu._settings_button
		var bounds := button.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, button.size)
		if not is_equal_approx(bounds.size.y, 40.0 * expected_scale):
			push_error("Menu controls do not scale with window: %s height=%s expected_scale=%s" % [dimensions, bounds.size.y, expected_scale])
			quit(1)
			return
		var viewport := Rect2(Vector2.ZERO, Vector2(dimensions))
		var panel_bounds := menu._panel.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, menu._panel.size)
		if not viewport.encloses(panel_bounds) or panel_bounds.get_center().distance_to(viewport.get_center()) > 1.0:
			push_error("Menu panel is not centered inside window: %s" % dimensions)
			quit(1)
			return
		if not viewport.encloses(bounds):
			push_error("Menu control outside window: %s" % dimensions)
			quit(1)
			return
		for pressed: bool in [true, false]:
			var click := InputEventMouseButton.new()
			click.position = bounds.get_center()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = pressed
			Input.parse_input_event(click)
			await process_frame
		await process_frame
		if not menu._settings.is_visible_in_tree():
			push_error("Scaled settings button is not clickable: %s" % dimensions)
			quit(1)
			return
		var settings_bounds := menu._settings.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, menu._settings.size)
		if not viewport.encloses(settings_bounds):
			push_error("Settings content outside window: %s viewport=%s bounds=%s" % [dimensions, viewport, settings_bounds])
			quit(1)
			return
		if DisplayServer.get_name() != "headless" and "--capture" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			var output := OS.get_environment("CHECK_OUTPUT_ROOT")
			root.get_texture().get_image().save_png(output.path_join("settings-%dx%d.png" % [dimensions.x, dimensions.y]))
		print("menu_scaling_check: %s scaled controls, bounds and mouse hit OK" % dimensions)
	menu.queue_free()
	quit()
