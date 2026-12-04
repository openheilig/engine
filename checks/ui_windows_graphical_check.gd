extends "res://checks/check.gd"
## ui_windows_graphical_check.gd -- actual framebuffer proof that the retail
## presentation copy DRAWS: the portrait ring with the hero bust, the experience
## bar and mount shoe, the items window and the pause menu. Headless/dummy
## rendering is refused; this is pixel evidence, not a resolve-only check.
##
## Run under Forward+/Vulkan (the runner's graphical group owns the Xvfb display).
var viewport: SubViewport
const Preferences := preload("res://view/player_settings.gd")

class LayoutHost extends "res://main.gd":
	func _ready() -> void:
		set_process(false)


func _init() -> void:
	super()
	allow_frames(30000)
	call_deferred("_exercise")


func _exercise() -> void:
	if not expect(RenderingServer.get_rendering_device() != null,
			"requires a real graphical renderer, not dummy headless framebuffer"):
		finish(1)
		return
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "requires owned retail install"):
		finish(1)
		return
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	expect(pak.is_open(), "texture.pak did not open")
	var out := OS.get_environment("CHECK_OUTPUT_ROOT")
	if out.is_empty():
		out = ProjectSettings.globalize_path("user://")

	viewport = SubViewport.new()
	viewport.size = Vector2i(1024, 768)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.transparent_bg = false
	root.add_child(viewport)
	var world := ColorRect.new()
	world.color = Color(0.18, 0.22, 0.16)
	world.size = Vector2(1024, 768)
	viewport.add_child(world)

	# THE HUD: ring + bust + experience + mount shoe.
	var hud := Hud.new(pak)
	viewport.add_child(hud)
	hud.set_health(0.6)
	hud.set_xp_fraction(0.4)
	hud.set_mounted(false)
	hud.set_portrait_type(1, install)
	await _drawn()
	var hud_img := viewport.get_texture().get_image()
	hud_img.save_png(out.path_join("ui-hud.png"))
	# The life ring drains red below the waterline; the bust fills the interior.
	expect(_region_has_color(hud_img, Rect2i(932, 70, 95, 50), Color(0.4, 0.05, 0.05), 0.2),
		"the life ring shows no red gauge pixels")
	expect(_region_varied(hud_img, Rect2i(940, 25, 80, 80)),
		"the ring interior is blank -- the hero bust did not draw")
	expect(_region_has_color(hud_img, Rect2i(942, 124, 40, 8), Color(0.1, 0.5, 0.0), 0.2),
		"the experience bar shows no vivid green fill")

	# Retail cursors are framebuffer images, not a cropped hardware pointer.
	var mouse_mode_before := Input.mouse_mode
	var cursor := RetailCursor.new()
	viewport.add_child(cursor)
	expect(cursor.configure(pak), "retail software cursor mounts")
	cursor.move_to(Vector2(320, 180))
	for spec: Array in [["MOUSE_MAIN.TGA", Vector2.ZERO], ["MOUSE_ACTION.TGA", Vector2.ZERO],
			["MOUSE_ATTACK.TGA", Vector2.ZERO], ["MOUSE_GUN.TGA", Vector2.ZERO],
			["MOUSE_DIALOG04.TGA", Vector2.ZERO], ["MOUSE_PUSHPIN.TGA", Vector2(-16, -16)],
			["MOUSE_DIRE.TGA", Vector2(-40, -16)]]:
		cursor.select(spec[0], false)
		await _drawn()
		var frame := viewport.get_texture().get_image()
		frame.save_png(out.path_join(str(spec[0]).get_basename().to_lower() + ".png"))
		var source := cursor.texture.get_image()
		var solid := _solid_pixel(source)
		var at: Vector2 = Vector2(320, 180) + spec[1] + (Vector2(solid) + Vector2(0.5, 0.5)) * Vector2(64, 64) / Vector2(source.get_size())
		expect(frame.get_pixelv(Vector2i(at)) != hud_img.get_pixelv(Vector2i(at)),
			"retail cursor draws at its own signed hotspot: " + str(spec[0]))
	cursor.select("MOUSE_ACTION.TGA", false)
	await _drawn()
	var plain_cursor := viewport.get_texture().get_image()
	cursor.select("MOUSE_ACTION.TGA", true)
	await _drawn()
	var glow_cursor := viewport.get_texture().get_image()
	glow_cursor.save_png(out.path_join("cursor-admitted-glow.png"))
	expect(plain_cursor.get_data() != glow_cursor.get_data(), "positive admission glow reaches the framebuffer")
	cursor.visible = false

	# THE ITEMS WINDOW over the world.
	var inv := Sacred.InventoryPanel.new()
	viewport.add_child(inv)
	inv.configure(install, pak)
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	var problem := Sacred.Pak.configure_profile(profile)
	if not expect(problem.is_empty(), problem):
		finish(1)
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error.is_empty(), session.error):
		finish(1)
		return
	var hud_state := session.hud_state()
	hud.set_weapon(session.native_models(), pak, session.native_items(), session.native_weapons(),
		hud_state["weapon"], hud_state["shield"], hud_state["weapon_damage"])
	await _drawn()
	await _drawn()
	var weapon := viewport.get_texture().get_image()
	var slot := Vector2i(Hud.SKILL_X0, Hud.SLOT_Y)
	weapon.get_region(Rect2i(slot - Vector2i(8, 10), Vector2i(80, 85))).save_png(out.path_join("ui-weapon.png"))
	expect(_changed_pixels(weapon, hud_img, Rect2i(slot + Vector2i(20, 63), Vector2i(23, 9))) >= 4,
		"the starting sword hilt must draw past the slot frame")
	expect(_changed_pixels(weapon, hud_img, Rect2i(slot + Vector2i(4, 57), Vector2i(13, 15))) >= 12,
		"the physical damage badge must draw at the foot of the weapon slot")
	var badge_area := Rect2i(slot + Vector2i(4, 57), Vector2i(13, 15))
	hud.set_weapon_damage_visible(false)
	await _drawn()
	var hidden_badges := viewport.get_texture().get_image()
	expect(_changed_pixels(weapon, hidden_badges, badge_area) >= 12,
		"turning off damage badges removes the visible glyph immediately")
	expect(_changed_pixels(weapon, hidden_badges, Rect2i(slot + Vector2i(20, 63), Vector2i(23, 9))) == 0,
		"turning off damage badges leaves the weapon rendered")
	hud.set_weapon_damage_visible(true)
	await _drawn()
	expect(_changed_pixels(weapon, viewport.get_texture().get_image(), badge_area) == 0,
		"turning badges back on restores the current weapon's glyph without re-equipping")
	inv.refresh(session.inventory_rows(), session.player_id, 1,
		session.native_models(), session.native_items(), session.native_weapons())
	inv.visible = true
	await _drawn()
	viewport.get_texture().get_image().save_png(out.path_join("ui-inventory.png"))
	expect(inv._chrome.missing.is_empty() and _region_varied(
		viewport.get_texture().get_image(), Rect2i(0, 392, 640, 256)),
		"the backpack grid did not draw retail art on screen")
	var animated_icon := preload("res://view/hud_item_render.gd").new()
	viewport.add_child(animated_icon)
	animated_icon.show_item(session.native_models(), pak, session.native_items(), session.native_weapons(), 4017)
	var animated_face := TextureRect.new()
	animated_face.texture = animated_icon.get_texture()
	animated_face.position = Vector2(32, 32)
	viewport.add_child(animated_face)
	RenderingServer.global_shader_parameter_set(&"native_gear_tick", 0)
	await _drawn()
	var gear_first := viewport.get_texture().get_image()
	RenderingServer.global_shader_parameter_set(&"native_gear_tick", 650)
	await _drawn()
	var gear_later := viewport.get_texture().get_image()
	var gear_area := Rect2i(Vector2i(animated_face.position), animated_icon.size)
	expect(_changed_pixels(gear_first, gear_later, gear_area) >= 8,
		"Golden Shield's inventory image did not redraw its scrolling texture")
	gear_later.get_region(gear_area).save_png(out.path_join("ui-animated-shield.png"))
	animated_face.free()
	animated_icon.free()
	var held := 0
	for row in inv._rows:
		if int(row["location"]) == 1:
			held = int(row["instance_id"])
			break
	inv._set_held(held)
	cursor.hold(inv.held_cursor())
	cursor.move_to(Vector2(320, 180))
	cursor.visible = true
	await _drawn()
	viewport.get_texture().get_image().save_png(out.path_join("cursor-held-item.png"))
	expect(cursor.held and not cursor.glowing, "carried item replaces the cursor without admission glow")
	inv._set_held(-1)
	cursor.select(RetailCursor.MAIN, false)
	await _drawn()
	expect(not cursor.held, "placing or cancelling a held item restores the base image")
	cursor.visible = false
	await _item_tooltip(inv, session, viewport, out)

	# THE PAUSE MENU.
	inv.visible = false
	var persist := PersistencePanel.new()
	viewport.add_child(persist)
	persist.configure(install, pak)
	persist.open("pause", [], true, true)
	await _drawn()
	viewport.get_texture().get_image().save_png(out.path_join("ui-pause.png"))
	expect((persist._root as ColorRect).color == RetailChrome.BACKDROP,
		"the pause backdrop is not retail's on screen")
	var departures: Array[bool] = []
	persist.main_menu_requested.connect(func() -> void: departures.append(true))
	var window_size := root.size
	var height := 0.0
	for canvas: Vector2i in [Vector2i(1280,720), Vector2i(1920,1440)]:
		root.size = canvas
		viewport.size = canvas
		await _drawn()
		persist._main_menu_button.pressed.emit()
		await _drawn()
		var cancel := viewport.gui_get_focus_owner() as Button
		if expect(cancel != null and cancel.text == "Cancel", "return dialog defaults to the safe action"):
			var bounds := cancel.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, cancel.size)
			expect(bounds.size.y >= 40.0 and Rect2(Vector2.ZERO, Vector2(canvas)).encloses(bounds),
				"confirmation controls are large and stay on screen")
			if height > 0.0:
				expect(bounds.size.y > height * 1.3, "the confirmation scales with a higher-resolution pause menu")
			height = bounds.size.y
			viewport.get_texture().get_image().save_png(out.path_join("ui-leave-%d.png" % canvas.y))
			var tab := InputEventKey.new()
			tab.keycode = KEY_TAB
			tab.pressed = true
			viewport.push_input(tab, true)
			var leave := viewport.gui_get_focus_owner() as Button
			expect(leave != null and leave.text == "Return to main menu", "Tab reaches the other modal action")
			viewport.push_input(tab, true)
			expect(viewport.gui_get_focus_owner() == cancel, "Tab does not escape behind the modal")
			if canvas.y == 1440 and leave != null:
				leave.pressed.emit()
			else:
				var escape := InputEventKey.new()
				escape.keycode = KEY_ESCAPE
				escape.pressed = true
				viewport.push_input(escape, true)
				expect(viewport.gui_get_focus_owner() == persist._main_menu_button and departures.is_empty(),
					"Escape cancels navigation and restores focus")
		else:
			persist._leave_confirmation.hide()
	expect(departures == [true], "only confirmation returns to the main menu")
	root.size = window_size
	viewport.size = Vector2i(1024,768)
	await _drawn()
	# Embedded quit/confirmation windows render on Godot's reserved layer1024.
	viewport.gui_embed_subwindows = true
	var popup := Window.new()
	popup.visible = false
	popup.position = Vector2i(280, 140)
	popup.size = Vector2i(160, 120)
	viewport.add_child(popup)
	var popup_face := ColorRect.new()
	popup_face.color = Color(0.5, 0.1, 0.1)
	popup_face.size = Vector2(160, 120)
	popup.add_child(popup_face)
	popup.show()
	await process_frame
	await _drawn()
	var without_pointer := viewport.get_texture().get_image()
	cursor.select("MOUSE_ACTION.TGA", false)
	cursor.visible = true
	await process_frame
	await _drawn()
	var over_popup := viewport.get_texture().get_image()
	over_popup.save_png(out.path_join("cursor-over-dialog.png"))
	var tip := _solid_pixel(cursor.texture.get_image())
	var at := Vector2(320, 180) + (Vector2(tip) + Vector2(0.5, 0.5)) * Vector2(64, 64) / Vector2(cursor.texture.get_size())
	expect(over_popup.get_pixelv(Vector2i(at)) != without_pointer.get_pixelv(Vector2i(at)),
		"software cursor must remain visible above embedded modal windows")
	cursor.hide()

	# Draw the same signed hotspot at a larger UI scale on the same viewport.
	viewport.size = Vector2i(1536, 1152)
	await _drawn()
	var wide_background := viewport.get_texture().get_image()
	cursor.show()
	var pointer := Vector2(710, 320)
	cursor.move_to(pointer)
	cursor.select("MOUSE_PUSHPIN.TGA", false)
	await _drawn()
	var scaled_frame := viewport.get_texture().get_image()
	var footprint := _diff_bounds(scaled_frame, wide_background, Rect2i(674, 284, 120, 120))
	# Compare the same artwork drawn at 1x, with a one-pixel raster tolerance.
	var native := Image.load_from_file(out.path_join("mouse_pushpin.png"))
	var original := _diff_bounds(native, hud_img, Rect2i(296, 156, 88, 88))
	var expected := Rect2(Vector2(original.position) - Vector2(320, 180), Vector2(original.size))
	expect(footprint.size.x > original.size.x and footprint.size.y > original.size.y
		and Vector2(footprint.position).distance_to(pointer + expected.position * 1.5) <= 2.0
		and Vector2(footprint.size).distance_to(expected.size * 1.5) <= 2.0,
		"1.5x UI scales the cursor footprint and signed offset about the unchanged hotspot")
	scaled_frame.get_region(Rect2i(674, 284, 120, 120)).save_png(out.path_join("cursor-scaled.png"))
	cursor.free()
	expect(Input.mouse_mode == mouse_mode_before, "cursor teardown restores the previous mouse mode")

	persist.close()
	await _exercise_compact(hud, session, pak, world, out)

	print("ui_windows_graphical_check\tOK\tscreenshots=%s" % out)
	finish(0)


func _exercise_compact(hud: Hud, session: GameSession, pak: Sacred.Pak,
		background: ColorRect, output: String) -> void:
	viewport.size = Vector2i(1280, 720)
	background.size = Vector2(viewport.size)
	hud.set_live_state(session.hud_state())
	session._reveal_map()
	var host := LayoutHost.new()
	viewport.add_child(host)
	host._hud = hud
	host._session = session
	host._registry = session.registry
	host._world = Sacred.World.new(session.install.path_join("world"))
	host._install_ref = session.install
	host._player_id = session.player_id
	host._tex_pak_ref = pak
	host._startup_ready = true
	host._ui_paused = false
	var previous := Preferences.active
	Preferences.active = Preferences.DEFAULTS.duplicate()
	host._apply_player_settings({})
	await _drawn()
	var classic_weapon := hud.weapon_slot_bounds()
	var classic_portrait := hud._hero_button.get_global_rect()
	viewport.get_texture().get_image().save_png(output.path_join("hud-classic.png"))

	Preferences.active["compact_hud"] = true
	host._apply_player_settings({})
	await _drawn()
	var frame := viewport.get_texture().get_image()
	frame.save_png(output.path_join("hud-compact.png"))
	var map: Control = host._area_map
	var map_rect: Rect2 = map.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, map.size)
	var portrait: Rect2 = hud._hero_button.get_global_rect()
	var weapon: Rect2 = hud.weapon_slot_bounds()
	expect(portrait.get_center().x > 1120.0 and classic_portrait.get_center().x > 1120.0,
		"the compact portrait is on the right, like the classic portrait")
	expect(weapon.get_center().distance_to(Vector2(640, 670)) < 120.0 and weapon != classic_weapon,
		"the inventory weapon target follows the compact action bank")
	expect(map.visible and map_rect.get_center().x < 280.0 and map_rect.get_center().y < 200.0,
		"the live local map is visible in the upper left")
	expect((hud._dial.get_global_transform_with_canvas() * Hud.DayNightDial.CENTER).x > 1120.0,
		"the compact compass is grouped with the portrait, clear of the map")
	var empty := frame.get_pixel(640, 80)
	expect(frame.get_pixelv(Vector2i(map_rect.position.ceil()) + Vector2i(3, 3)).is_equal_approx(empty)
		and not frame.get_pixelv(Vector2i(map_rect.get_center())).is_equal_approx(empty),
		"the local map renders with transparent corners and live content in the circle")

	var potions: Array[int] = []
	hud.potion_requested.connect(func(index: int) -> void: potions.append(index))
	var potion: Button = hud._potion_buttons[0]
	var point: Vector2 = potion.get_global_transform_with_canvas() * (potion.size * 0.5)
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point
		click.global_position = point
		click.pressed = pressed
		viewport.push_input(click, true)
	expect(potions == [0], "the moved potion hit region triggers exactly the original potion action")

	host._set_overview_hold(LayoutHost.OVERVIEW_TAB, true)
	expect(map.size.x > 2.0 * map_rect.size.x, "holding the overview key still opens the original large map")
	await _drawn()
	var overview: Rect2 = map.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, map.size)
	expect(overview.get_center().distance_to(Vector2(640, 360)) < 2.0,
		"the held map is centered in the viewport independently of the taskbar")
	var with_fog := viewport.get_texture().get_image()
	with_fog.save_png(output.path_join("hud-overview.png"))
	var frame_band := Rect2i(Vector2i(overview.position) - Vector2i(18, 12),
		Vector2i(int(overview.size.x) + 35, 12))
	expect(_changed_pixels(with_fog, frame, frame_band.intersection(Rect2i(Vector2i.ZERO, viewport.size))) > 40,
		"the held map has visible ornament outside its terrain aperture")
	var near_hero := Rect2i(Vector2i(overview.get_center()) - Vector2i(16, 16), Vector2i(32, 32))
	expect(_region_varied(with_fog, near_hero), "the revealed patch remains visible beneath the hero")
	map.preferences(false, 1.0)
	await _drawn()
	expect(_changed_pixels(with_fog, viewport.get_texture().get_image(),
		Rect2i(overview.grow(-32.0)).intersection(Rect2i(Vector2i.ZERO, viewport.size))) > 100,
		"unexplored terrain uses opaque fog when exploration is enabled")
	map.preferences(true, 1.0)
	host._set_overview_hold(LayoutHost.OVERVIEW_TAB, false)
	expect(map.visible and map.size.x < 300.0, "releasing the overview restores the small live map")
	await _exercise_panel_clicks(host, output)
	Preferences.active["compact_hud"] = false
	host._apply_player_settings({})
	expect(not map.visible and hud.weapon_slot_bounds() == classic_weapon
		and hud._hero_button.get_global_rect() == classic_portrait,
		"the menu preference restores the original layout and hold-only map")
	Preferences.active = previous
	host.free()


func _exercise_panel_clicks(host: LayoutHost, output: String) -> void:
	var hud := host._hud
	host._persistence_panel = PersistencePanel.new()
	host.add_child(host._persistence_panel)
	var inventory := InventoryPanel.new()
	host._inventory_panel = inventory
	host.add_child(inventory)
	inventory.layer = 110
	inventory.configure(host._install_ref, host._tex_pak_ref)
	inventory.open_changed.connect(host._on_inventory_open_changed)
	host._hero_panel = preload("res://view/hero_panel.gd").new()
	host.add_child(host._hero_panel)
	host._hero_panel.configure(host._install_ref, host._tex_pak_ref)
	host._hero_panel.closed.connect(host._on_hero_panel_closed)
	host._world_map = preload("res://view/world_map.gd").new()
	host.add_child(host._world_map)
	host._world_map.closed.connect(host._on_hero_panel_closed)
	hud.action_requested.connect(host._on_hud_action)
	await _drawn()
	for pair: Array in [[0, inventory], [3, host._hero_panel], [2, host._world_map]]:
		var button := hud._action_buttons[pair[0]]
		var at := button.get_global_transform_with_canvas() * (button.size * 0.5)
		var panel := pair[1] as CanvasLayer
		_mouse_click(at, at)
		await _drawn()
		if not expect(panel.visible, "clicking %s opens its panel" % Hud.TASKBAR_BUTTONS[pair[0]][0]): continue
		if panel == inventory:
			expect(inventory._stats.text.begins_with("Level 1") and "Attack:" in inventory._stats.text,
				"opening inventory shows this hero's level and combat stats")
			viewport.get_texture().get_image().save_png(output.path_join("inventory-stats.png"))
			_mouse_click(at, at + Vector2(0, -50))
			expect(panel.visible, "dragging off an active HUD button does not close its panel")
		if panel == host._hero_panel:
			var focused := viewport.get_texture().get_image()
			host._hero_panel.book._index.release_focus()
			await _drawn()
			expect(focused.get_data() == viewport.get_texture().get_image().get_data(),
				"journal focus never draws the square outline on the page")
			focused.save_png(output.path_join("journal.png"))
		_mouse_click(at, at)
		expect(not panel.visible and not host._ui_paused, "the opening button closes its panel and returns world input")


func _mouse_click(from: Vector2, to: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = from if pressed else to
		event.global_position = event.position
		event.pressed = pressed
		viewport.push_input(event, true)


func _diff_bounds(frame: Image, background: Image, region: Rect2i) -> Rect2i:
	var bounds := Rect2i()
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			if frame.get_pixel(x, y) != background.get_pixel(x, y):
				var pixel := Rect2i(x, y, 1, 1)
				bounds = bounds.merge(pixel) if bounds.has_area() else pixel
	return bounds


func _solid_pixel(image: Image) -> Vector2i:
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y).a > 0.9:
				return Vector2i(x, y)
	expect(false, "retail cursor has no opaque texel")
	return Vector2i.ZERO


func _item_tooltip(inv: InventoryPanel, session: GameSession, target: SubViewport, output: String) -> void:
	var source: ItemInstances.Instance
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.location == ItemInstances.Location.EQUIPPED and item.slot == 13:
			source = item
			break
	if not expect(source != null, "equipment tooltip has an installed starting weapon"):
		return
	var dir := session.install.path_join("bin/type_npc_seraphim")
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(session.install.path_join("scripts/us/global.res")))
	session._source_bootstrap = Sacred.Startcode.new(dir)
	var bound := session._bind_source_adapters(true)
	if not expect(bound.is_empty(), "equipment tooltip uses selected-class admission: " + bound):
		return
	var payload := source.native_inline.duplicate()
	payload.encode_u32(4, (payload.decode_u32(4) & ~0xf0000) | 0xf0000)
	payload.encode_u32(8, 137)
	payload[12] = 1
	payload[13] = 2
	payload[14] = 3
	payload[20] = 7
	payload[25] = 19
	for channel in 4:
		payload.encode_s16(28 + channel * 2, 2 + channel)
		payload.encode_s16(36 + channel * 2, 6 + channel)
	var inserted := session.native_weapons().native_payload(session.native_items().weapon_row_of(2149))
	if not expect(inserted.size() == 130, "owned rune payload resolves for the filled socket"):
		return
	var id := session.items.import_record({"definition_id": source.definition_id, "source_type": source.definition_id,
		"source_ref": session.native_next_reference, "source_flags": 2, "source_relation": 0,
		"native_inline": payload, "native_modifiers": [inserted],
		"native_state": {"backpack_cell": Vector2i(12, 0)}}, ItemInstances.Location.INVENTORY, session.player_id)
	if not expect(id > 0, "the real payload is admitted as a carried fixture"):
		return
	var before := session.items.snapshot()
	inv.refresh(session.inventory_rows(), session.player_id)
	inv._hover(id, Vector2(490, 350))
	expect(inv._tooltip.visible, "the inventory opens the weapon tooltip")
	var text: String = inv._tooltip._text
	expect(text.contains("(1/3)") and text.contains("Price: 137")
		and text.contains("Item level: 19") and text.contains("Required level: 7")
		and text.contains("Damage: 14–30"), "tooltip shows distinct level, value, total and socket count")
	var tokens := inv._tooltip._font.tokens(text)
	expect(tokens[0]["color"] != Color.WHITE, "rare equipment draws a nonwhite title")
	var icons: Array = tokens.filter(func(token: Dictionary) -> bool: return token.get("icon", -1) in [394, 395, 396])
	expect(icons.size() == 3, "bronze filled, silver empty, and gold empty sockets use individual owned glyphs")
	expect(session.items.snapshot() == before, "inspecting equipment does not mutate the item")
	await _drawn()
	var image := target.get_texture().get_image()
	var crop := Rect2i(inv._tooltip.get_global_rect().grow(14)).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	image.get_region(crop).save_png(output.path_join("ui-item-tooltip.png"))

	for set_id: int in session._native_sets.set_indices():
		for definition: int in session._native_sets.members_of(set_id):
			if session.native_items().category_of(definition) != 6: continue
			var armor := session.native_weapons().native_payload(session.native_items().weapon_row_of(definition))
			if armor.size() != 130: continue
			for channel in 4:
				armor.encode_s16(50 + channel * 2, 3 + channel)
			var armor_id := session.items.import_record({"definition_id": definition, "source_type": definition,
				"source_ref": session.native_next_reference + 1, "source_flags": 2, "source_relation": 0,
				"native_inline": armor, "native_modifiers": [],
				"native_state": {"backpack_cell": Vector2i(15, 0)}}, ItemInstances.Location.INVENTORY, session.player_id)
			if not expect(armor_id > 0, "a genuine set armor definition is carried"):
				return
			inv.refresh(session.inventory_rows(), session.player_id)
			inv._hover(armor_id, Vector2(490, 350))
			var armor_text: String = inv._tooltip._text
			var title_color: Color = inv._tooltip._font.tokens(armor_text)[0]["color"]
			var set_name := session._native_sets.name_of(set_id, session._hud_resources)
			expect(inv._tooltip.visible and armor_text.contains("Protection: 18")
				and armor_text.contains("Set: " + set_name) and title_color.g > title_color.r,
				"set armor shows its installed set name, green title, and total protection")
			await _drawn()
			image = target.get_texture().get_image()
			crop = Rect2i(inv._tooltip.get_global_rect().grow(14)).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
			image.get_region(crop).save_png(output.path_join("ui-armor-tooltip.png"))
			return
	expect(false, "the installed set catalog supplies an armor fixture")


func _drawn() -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw


func _changed_pixels(frame: Image, baseline: Image, rect: Rect2i) -> int:
	var changed := 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if not frame.get_pixel(x, y).is_equal_approx(baseline.get_pixel(x, y)):
				changed += 1
	return changed

## True when a region contains a pixel near `target` (per-channel tolerance).
func _region_has_color(img: Image, rect: Rect2i, target: Color, tol: float) -> bool:
	var x1 := mini(rect.end.x, img.get_width())
	var y1 := mini(rect.end.y, img.get_height())
	for y in range(rect.position.y, y1, 2):
		for x in range(rect.position.x, x1, 2):
			var c := img.get_pixel(x, y)
			if absf(c.r - target.r) < tol and absf(c.g - target.g) < tol and absf(c.b - target.b) < tol:
				return true
	return false


## True when a region is not a single flat colour (art, not blank).
func _region_varied(img: Image, rect: Rect2i) -> bool:
	var x1 := mini(rect.end.x, img.get_width())
	var y1 := mini(rect.end.y, img.get_height())
	var first := img.get_pixel(rect.position.x, rect.position.y)
	var varied := 0
	for y in range(rect.position.y, y1, 3):
		for x in range(rect.position.x, x1, 3):
			var c := img.get_pixel(x, y)
			if absf(c.r - first.r) + absf(c.g - first.g) + absf(c.b - first.b) > 0.15:
				varied += 1
	return varied > 8