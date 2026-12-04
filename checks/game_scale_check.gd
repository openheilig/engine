extends "res://checks/check.gd"
const Preferences := preload("res://view/player_settings.gd")
func _init() -> void:
	super()
	allow_frames(10000)
	call_deferred("_run")

func _run() -> void:
	Preferences.active.clear()
	if not expect(Preferences.current().get("game_scale", -1) == 0, "whole-game scaling defaults to 1:1"):
		finish()
		return
	root.size = Vector2i(1536, 1152)
	var camera := IsoCamera.new()
	root.add_child(camera)
	camera.set_zoom_index(1)
	var values := Preferences.current()
	values["size"] = root.size
	values["fullscreen"] = false
	# The headless DisplayServer has no physical window size for the menu to read.
	expect(Preferences.save(values) == OK, "fixture supplies a valid saved window size")
	var panel := preload("res://view/settings_panel.gd").new()
	root.add_child(panel)
	panel.open()
	var compact: CheckButton = panel._controls.get("compact_hud")
	if not expect(compact != null and not compact.button_pressed, "Display offers Compact HUD but leaves Classic selected"):
		finish()
		return
	compact.button_pressed = true
	panel._save()
	expect(Preferences.read_saved().get("compact_hud") == true and Preferences.active["compact_hud"],
		"applying the menu option switches the live preference and saves it")
	panel.open()
	expect(compact.button_pressed, "the menu remembers the chosen layout")
	compact.button_pressed = false
	panel._save()
	expect(Preferences.read_saved().get("compact_hud") == false and not Preferences.active["compact_hud"],
		"the same control restores Classic immediately and persistently")
	panel.open()
	var option: OptionButton = panel._controls.get("game_scale")
	if not expect(option != null and option.item_count == 3 and option.selected == 0,
			"Display settings offer 1x, 1.5x and 2x with 1x selected"):
		panel.queue_free()
		finish()
		return
	for index in 3:
		values["game_scale"] = index
		expect(Preferences.save(values) == OK, "selected scale can be saved")
		Preferences.apply(values)
		await process_frame
		await process_frame
		var factor: float = [1.0, 1.5, 2.0][index]
		expect(is_equal_approx(root.content_scale_factor, factor), "scale reaches the whole root window")
		expect(root.get_visible_rect().size.distance_to(Vector2(root.size) / factor) < 2.0,
			"whole-frame magnification reduces the logical viewport, not only the 3D render resolution")
		expect(is_equal_approx(camera.size, 768.0 / factor),
			"game magnification changes world framing without changing the wheel stop")
		expect(Preferences.read_saved().get("game_scale", -1) == index, "selected scale survives preferences reload")
	root.size = Vector2i(1600, 1000)
	await process_frame
	await process_frame
	expect(root.get_visible_rect().size.distance_to(Vector2(800,500)) < 2.0, "resizing preserves 2x magnification without changing aspect ratio")
	values["game_scale"] = 3
	expect(Preferences.save(values) == ERR_INVALID_DATA and Preferences.read_saved().get("game_scale") == 2,
		"unsupported scale cannot replace the valid saved preference")
	values.erase("game_scale")
	values.erase("compact_hud")
	expect(Preferences.save(values) == OK, "profiles from before the layout setting remain valid")
	Preferences.active.clear()
	var restored := Preferences.current().merged(Preferences.read_saved(), true)
	Preferences.apply(restored)
	expect(root.content_scale_factor == 1.0, "older preferences restore the default 1:1 scale")
	expect(not Preferences.active["compact_hud"], "older profiles keep the Classic HUD")
	panel.queue_free()
	finish()
